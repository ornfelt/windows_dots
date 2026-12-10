# space_lib.ps1 - shared code of space_disks.ps1, space_repos.ps1, space_home.ps1 and space_all.ps1.
# Dot-sourced, not run.
# Linux counterpart: ~/.local/bin/my_scripts/2025/space_lib.sh
#
# How the dir sizes are found fast:
# - a small C# helper (below, compiled once by Add-Type and cached as a dll in
#   $env:LOCALAPPDATA\space_scripts) walks the dirs on $SpaceJobs threads with FindFirstFileEx
#   (basic info, large fetch), which hands out every file's size with the dir listing: no call per
#   file. Get-ChildItem -Recurse is 10-50x slower
# - junctions, symlinks and volumes mounted in a folder (reparse points that point elsewhere) are
#   skipped, so like du -x the walk stays on the volume it starts on; other drives have their own
#   letter on Windows anyway
# - sizes are the files' lengths (Explorer's "Size", not "Size on disk"); OneDrive files that are
#   only in the cloud (offline / recall on access) count 0, hard links count once per link
# - space_all.ps1 walks $HOME once and hands the tree to space_repos.ps1 / space_home.ps1 (-Tree),
#   so the repos (which live under $HOME) aren't read again; git's answers are shared the same way
#
# How the top dirs are picked (default, "split" mode):
# the biggest dirs that don't overlap, where a dir is split into its big subdirs: a threshold is
# lowered until there are enough dirs of at least that size which have no subdir that big (a
# build dir, a cache, ...), plus the dirs whose other content (files and smaller subdirs) still
# reaches it, listed as "(rest)". A gitignored dir and a .git dir are listed whole, never split.
# -Nested ("nested" mode) lists plain biggest first instead, so a dir and its subdirs can all show up.

$SpaceTopDefault = 10
# threads walking the dirs and running git (twice the cores: a listing mostly waits on the disk)
$SpaceJobs = [Environment]::ProcessorCount * 2
# each round of the split search lowers the threshold to this fraction
$SpaceRatio = 0.8
$GitCheck = if ($env:GIT_CHECK) { $env:GIT_CHECK } else { Join-Path $PSScriptRoot 'git_check.ps1' }
$SpaceCacheDir = Join-Path $env:LOCALAPPDATA 'space_scripts'
$ExitUsage = 2

function Write-Ok     ([string]$m) { Write-Host $m -ForegroundColor Green }
function Write-Err    ([string]$m) { Write-Host $m -ForegroundColor Red }
function Write-Warn   ([string]$m) { Write-Host $m -ForegroundColor DarkYellow }
function Write-Info   ([string]$m) { Write-Host $m -ForegroundColor Cyan }
function Write-InfoAlt([string]$m) { Write-Host $m -ForegroundColor Magenta }
function Write-Dim    ([string]$m) { Write-Host $m -ForegroundColor DarkGray }

# The comment block at the top of a script, up to the first line that isn't a comment
function Show-SpaceUsage([string]$ScriptPath) {
    foreach ($line in Get-Content -LiteralPath $ScriptPath) {
        if ($line -notmatch '^#') { break }
        Write-Host ($line -replace '^# ?', '')
    }
}

# Bytes as 1.5G / 300.0M / 12K (1024 based, like du -h and df -h; always a dot)
function Format-Size([double]$Bytes) {
    $units = 'B', 'K', 'M', 'G', 'T', 'P'
    $i = 0
    while ($Bytes -ge 1024 -and $i -lt $units.Count - 1) { $Bytes /= 1024; $i++ }
    if ($i -eq 0) { return '{0}B' -f [long]$Bytes }
    return [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0:0.0}{1}', $Bytes, $units[$i])
}

# Seconds as 2.3s
function Format-Seconds([double]$Seconds) {
    return [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0:0.0}s', $Seconds)
}

# The path with $HOME shown as ~
function Get-Tilde([string]$Path) {
    $h = $HOME.TrimEnd('\')
    if ($Path -ieq $h) { return '~' }
    if ($Path.StartsWith("$h\", [StringComparison]::OrdinalIgnoreCase)) { return '~' + $Path.Substring($h.Length) }
    return $Path
}

# The count to show: the arg, else the env var, else the default; exits on anything but a whole
# number above 0
function Get-SpaceTop([string]$Arg, [string]$EnvValue, [int]$Default) {
    $value = if ($Arg) { $Arg } elseif ($EnvValue) { $EnvValue } else { "$Default" }
    if ($value -notmatch '^\d+$' -or [long]$value -lt 1 -or [long]$value -gt [int]::MaxValue) {
        Write-Err "not a count above 0: $value"
        exit $ExitUsage
    }
    return [int]$value
}

# A dir given by the user as an absolute path (relative to the current location, ~ expanded),
# exits if it isn't a dir
function Resolve-SpaceDir([string]$Dir) {
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Dir)
    if (-not (Test-Path -LiteralPath $full -PathType Container)) {
        Write-Err "not a dir: $Dir"
        exit $ExitUsage
    }
    $full = [IO.Path]::GetFullPath($full)
    if ($full.Length -gt 3) { $full = $full.TrimEnd('\') }
    return $full
}

# A value quoted for a PowerShell command line (single quotes)
function ConvertTo-PsQuoted([string]$Value) { return "'" + ($Value -replace "'", "''") + "'" }

$SpaceSource = @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security;
using System.Text;
using System.Threading;

namespace __NS__
{
    // A dir tree: a parent always comes before its subdirs, and each dir's subdirs are one block
    public sealed class Tree
    {
        public const byte GitDir = 1;      // the dir is a .git dir
        public const byte HasGit = 2;      // the dir holds a .git dir or file: a repo
        public const byte Unreadable = 4;  // the dir couldn't be listed (no access)

        public int Count;
        public string[] Name;      // a root's name is its full path
        public int[] Parent;       // -1 for a root
        public long[] Own;         // bytes of the files right in the dir
        public long[] Size;        // bytes of everything under it
        public int[] ChildStart;
        public int[] ChildCount;
        public byte[] Flags;
        public int[] Roots;
        public double Seconds;
        // repo -> its gitignored dirs, shared by the trees cut from this one
        public Dictionary<string, string[]> GitIgnored = new Dictionary<string, string[]>(StringComparer.OrdinalIgnoreCase);

        public int UnreadableCount
        {
            get { int c = 0; for (int i = 0; i < Count; i++) if ((Flags[i] & Unreadable) != 0) c++; return c; }
        }

        public string PathOf(int i)
        {
            var parts = new List<string>();
            for (int q = i; q >= 0; q = Parent[q]) parts.Add(Name[q]);
            var sb = new StringBuilder(parts[parts.Count - 1]);
            for (int k = parts.Count - 2; k >= 0; k--)
            {
                if (sb[sb.Length - 1] != '\\') sb.Append('\\');
                sb.Append(parts[k]);
            }
            return sb.ToString();
        }

        // The node of a path (case insensitive), -1 if it isn't in the tree
        public int Find(string path)
        {
            path = Space.Normalize(path);
            foreach (int r in Roots)
            {
                string rp = Name[r];
                if (string.Equals(path, rp, StringComparison.OrdinalIgnoreCase)) return r;
                string prefix = rp.EndsWith("\\") ? rp : rp + "\\";
                if (!path.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) continue;
                int node = r;
                foreach (string part in path.Substring(prefix.Length).Split('\\'))
                {
                    int found = -1, start = ChildStart[node], end = start + ChildCount[node];
                    for (int c = start; c < end; c++)
                        if (string.Equals(Name[c], part, StringComparison.OrdinalIgnoreCase)) { found = c; break; }
                    if (found < 0) return -1;
                    node = found;
                }
                return node;
            }
            return -1;
        }
    }

    public sealed class Row
    {
        public long Size;
        public bool Rest;           // the dir's files and smaller subdirs, its big subdirs are listed apart
        public string Path;
        public string Class;        // git, repo, ignored, inrepo, none
        public string Repo;         // the repo it's in, null if none
        public long IgnoredInside;
        public int ReposInside;
        public bool Tracked;        // inrepo only: git has files under it
    }

    public sealed class Selection
    {
        public long Total, Ignored, GitData, Threshold;
        public int Dirs, Repos, Unreadable;
        public Row[] Rows;
    }

    internal static class Native
    {
        public const int FindDataSize = 592;     // WIN32_FIND_DATAW
        public const int OffAttributes = 0, OffSizeHigh = 28, OffSizeLow = 32, OffReparseTag = 36, OffName = 44;
        public const int FindExInfoBasic = 1, FindExSearchNameMatch = 0, FindFirstExLargeFetch = 2;
        public const int AttrDirectory = 0x10, AttrReparsePoint = 0x400;
        // not on this disk: OneDrive's cloud-only files
        public const int AttrOffline = 0x1000, AttrRecallOnDataAccess = 0x400000;
        // reparse tags that point elsewhere: junctions, symlinks, folder mount points
        public const int TagNameSurrogate = 0x20000000;
        public static readonly IntPtr Invalid = new IntPtr(-1);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true), SuppressUnmanagedCodeSecurity]
        public static extern IntPtr FindFirstFileExW(string name, int infoLevel, IntPtr data, int searchOp, IntPtr filter, int flags);

        [DllImport("kernel32.dll", ExactSpelling = true), SuppressUnmanagedCodeSecurity]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool FindNextFileW(IntPtr find, IntPtr data);

        [DllImport("kernel32.dll", ExactSpelling = true), SuppressUnmanagedCodeSecurity]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool FindClose(IntPtr find);
    }

    internal sealed class Builder
    {
        public readonly object Lock = new object();
        public readonly List<string> Name = new List<string>();
        public readonly List<int> Parent = new List<int>();
        public readonly List<long> Own = new List<long>();
        public readonly List<int> ChildStart = new List<int>();
        public readonly List<int> ChildCount = new List<int>();
        public readonly List<byte> Flags = new List<byte>();
        public readonly List<int> Roots = new List<int>();

        public int Add(string name, int parent, long own, byte flags)
        {
            int i = Name.Count;
            Name.Add(name); Parent.Add(parent); Own.Add(own); ChildStart.Add(0); ChildCount.Add(0); Flags.Add(flags);
            return i;
        }

        public Tree ToTree()
        {
            var t = new Tree();
            t.Count = Name.Count;
            t.Name = Name.ToArray(); t.Parent = Parent.ToArray(); t.Own = Own.ToArray();
            t.ChildStart = ChildStart.ToArray(); t.ChildCount = ChildCount.ToArray(); t.Flags = Flags.ToArray();
            t.Roots = Roots.ToArray();
            t.Size = (long[])t.Own.Clone();
            // subdirs come after their parent: walking backwards adds every dir up before its parent
            for (int i = t.Count - 1; i >= 0; i--)
                if (t.Parent[i] >= 0) t.Size[t.Parent[i]] += t.Size[i];
            return t;
        }
    }

    // Lists the dirs on several threads; a dir's subdirs go on a shared stack (depth first keeps
    // it small) for whichever thread is free
    internal sealed class Walker
    {
        struct Item { public int Index; public string Path; }

        readonly Builder b;
        readonly int jobs;
        readonly ConcurrentStack<Item> stack = new ConcurrentStack<Item>();
        readonly SemaphoreSlim ready = new SemaphoreSlim(0);
        int pending;
        volatile bool done;

        public Walker(Builder b, int jobs) { this.b = b; this.jobs = Math.Max(1, jobs); }

        public void Run(List<int> starts, List<string> paths)
        {
            if (starts.Count == 0) return;
            pending = starts.Count;
            for (int k = 0; k < starts.Count; k++) stack.Push(new Item { Index = starts[k], Path = paths[k] });
            ready.Release(starts.Count);
            var threads = new Thread[jobs];
            for (int t = 0; t < jobs; t++) { threads[t] = new Thread(Work); threads[t].IsBackground = true; threads[t].Start(); }
            foreach (Thread th in threads) th.Join();
        }

        void Work()
        {
            IntPtr buf = Marshal.AllocHGlobal(Native.FindDataSize);
            var subs = new List<string>();
            try
            {
                while (true)
                {
                    ready.Wait();
                    if (done) break;
                    Item item;
                    if (stack.TryPop(out item)) List(item, buf, subs);
                }
            }
            finally { Marshal.FreeHGlobal(buf); }
        }

        static string LongPath(string p)
        {
            if (p.StartsWith(@"\\?\")) return p;
            if (p.StartsWith(@"\\")) return @"\\?\UNC\" + p.Substring(2);
            return @"\\?\" + p;
        }

        static bool IsGitName(string s) { return string.Equals(s, ".git", StringComparison.OrdinalIgnoreCase); }

        // ".git" at the name in the find data, without making a string of every file name
        static bool IsGitName(IntPtr buf)
        {
            int o = Native.OffName;
            return Marshal.ReadInt16(buf, o) == '.' && (Marshal.ReadInt16(buf, o + 2) | 0x20) == 'g' &&
                (Marshal.ReadInt16(buf, o + 4) | 0x20) == 'i' && (Marshal.ReadInt16(buf, o + 6) | 0x20) == 't' &&
                Marshal.ReadInt16(buf, o + 8) == 0;
        }

        void List(Item item, IntPtr buf, List<string> subs)
        {
            subs.Clear();
            long own = 0;
            byte flags = 0;
            string sep = item.Path.EndsWith("\\") ? "" : "\\";
            IntPtr find = Native.FindFirstFileExW(LongPath(item.Path) + sep + "*", Native.FindExInfoBasic, buf,
                Native.FindExSearchNameMatch, IntPtr.Zero, Native.FindFirstExLargeFetch);
            if (find == Native.Invalid) flags |= Tree.Unreadable;
            else
            {
                do
                {
                    int attr = Marshal.ReadInt32(buf, Native.OffAttributes);
                    if ((attr & Native.AttrDirectory) != 0)
                    {
                        if (Marshal.ReadInt16(buf, Native.OffName) == '.')
                        {
                            short c1 = Marshal.ReadInt16(buf, Native.OffName + 2);
                            if (c1 == 0 || (c1 == '.' && Marshal.ReadInt16(buf, Native.OffName + 4) == 0)) continue;
                        }
                        if ((attr & Native.AttrReparsePoint) != 0 &&
                            (Marshal.ReadInt32(buf, Native.OffReparseTag) & Native.TagNameSurrogate) != 0) continue;
                        subs.Add(Marshal.PtrToStringUni(IntPtr.Add(buf, Native.OffName)));
                    }
                    else
                    {
                        if ((attr & (Native.AttrOffline | Native.AttrRecallOnDataAccess)) == 0)
                            own += ((long)(uint)Marshal.ReadInt32(buf, Native.OffSizeHigh) << 32) |
                                (uint)Marshal.ReadInt32(buf, Native.OffSizeLow);
                        if (IsGitName(buf)) flags |= Tree.HasGit;
                    }
                } while (Native.FindNextFileW(find, buf));
                Native.FindClose(find);
            }
            int count = subs.Count, start;
            lock (b.Lock)
            {
                b.Own[item.Index] = own;
                start = b.Name.Count;
                b.ChildStart[item.Index] = start;
                b.ChildCount[item.Index] = count;
                for (int k = 0; k < count; k++)
                {
                    bool git = IsGitName(subs[k]);
                    if (git) flags |= Tree.HasGit;
                    b.Add(subs[k], item.Index, 0, git ? Tree.GitDir : (byte)0);
                }
                b.Flags[item.Index] = (byte)(b.Flags[item.Index] | flags);
            }
            if (count > 0)
            {
                Interlocked.Add(ref pending, count);
                var items = new Item[count];
                for (int k = 0; k < count; k++) items[k] = new Item { Index = start + k, Path = item.Path + sep + subs[k] };
                stack.PushRange(items);
                ready.Release(count);
            }
            if (Interlocked.Decrement(ref pending) == 0) { done = true; ready.Release(jobs); }
        }
    }

    public static class Space
    {
        public static string Normalize(string p)
        {
            string f;
            try { f = Path.GetFullPath(p); }
            catch (Exception) { f = p.Replace('/', '\\'); }
            if (f.Length > 3) f = f.TrimEnd('\\');
            return f;
        }

        // The tree of the roots (a root inside another is dropped); roots covered by the cached
        // tree (equal to or under one of its roots) are cut from it instead of walked again
        public static Tree Scan(string[] roots, Tree cached, int jobs)
        {
            var sw = Stopwatch.StartNew();
            var list = new List<string>();
            foreach (string r in roots) list.Add(Normalize(r));
            list.Sort(delegate(string x, string y) { return x.Length.CompareTo(y.Length); });
            var outer = new List<string>();
            foreach (string r in list)
            {
                bool inner = false;
                foreach (string o in outer)
                {
                    string prefix = o.EndsWith("\\") ? o : o + "\\";
                    if (string.Equals(r, o, StringComparison.OrdinalIgnoreCase) || r.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) { inner = true; break; }
                }
                if (!inner) outer.Add(r);
            }
            if (cached != null && outer.Count == cached.Roots.Length)
            {
                bool same = true;
                foreach (string r in outer) { int i = cached.Find(r); if (i < 0 || cached.Parent[i] >= 0) { same = false; break; } }
                if (same) return cached;
            }
            var b = new Builder();
            var starts = new List<int>();
            var paths = new List<string>();
            foreach (string r in outer)
            {
                int c = cached == null ? -1 : cached.Find(r);
                if (c >= 0) b.Roots.Add(Copy(cached, c, b, r));
                else
                {
                    int i = b.Add(r, -1, 0, 0);
                    b.Roots.Add(i);
                    starts.Add(i);
                    paths.Add(r);
                }
            }
            new Walker(b, jobs).Run(starts, paths);
            Tree t = b.ToTree();
            if (cached != null) t.GitIgnored = cached.GitIgnored;
            t.Seconds = sw.Elapsed.TotalSeconds;
            return t;
        }

        // Copies the subtree of node s of src into b as a new root named name
        static int Copy(Tree src, int s, Builder b, string name)
        {
            int root = b.Add(name, -1, src.Own[s], src.Flags[s]);
            var queue = new Queue<KeyValuePair<int, int>>();
            queue.Enqueue(new KeyValuePair<int, int>(s, root));
            while (queue.Count > 0)
            {
                var p = queue.Dequeue();
                int from = src.ChildStart[p.Key], n = src.ChildCount[p.Key], start = b.Name.Count;
                b.ChildStart[p.Value] = start;
                b.ChildCount[p.Value] = n;
                for (int k = 0; k < n; k++)
                {
                    int c = from + k;
                    b.Add(src.Name[c], p.Value, src.Own[c], src.Flags[c]);
                    queue.Enqueue(new KeyValuePair<int, int>(c, start + k));
                }
            }
            return root;
        }

        // The repos in the tree (dirs with a .git) plus the extra ones that are in it, the ones
        // with the most dirs first (git takes longest on them: started first, they don't end last)
        public static string[] RepoPaths(Tree t, string[] extra)
        {
            var dirs = new int[t.Count];
            for (int i = t.Count - 1; i >= 0; i--) { dirs[i]++; if (t.Parent[i] >= 0) dirs[t.Parent[i]] += dirs[i]; }
            var nodes = new List<int>();
            for (int i = 0; i < t.Count; i++) if ((t.Flags[i] & Tree.HasGit) != 0) nodes.Add(i);
            if (extra != null) foreach (string e in extra) { int i = t.Find(e); if (i >= 0) nodes.Add(i); }
            nodes.Sort(delegate(int x, int y) { return dirs[y].CompareTo(dirs[x]); });
            var seen = new HashSet<int>();
            var result = new List<string>();
            foreach (int i in nodes) if (seen.Add(i)) result.Add(t.PathOf(i));
            return result.ToArray();
        }

        // The top-most gitignored dirs of the repos, asked from git in parallel (and remembered in
        // the tree, which shares them with the trees cut from it)
        public static string[] IgnoredDirs(string git, Tree t, string[] repos, int jobs)
        {
            var todo = new List<string>();
            lock (t.GitIgnored) foreach (string r in repos) if (!t.GitIgnored.ContainsKey(r)) todo.Add(r);
            if (git != null && todo.Count > 0)
            {
                Each(todo, jobs, delegate(string repo)
                {
                    var dirs = new List<string>();
                    string output = RunGit(git, repo, "ls-files -z --others --ignored --exclude-standard --directory", false);
                    foreach (string e in output.Split('\0'))
                        if (e.EndsWith("/")) dirs.Add(repo + "\\" + e.TrimEnd('/').Replace('/', '\\'));
                    lock (t.GitIgnored) t.GitIgnored[repo] = dirs.ToArray();
                });
            }
            var result = new List<string>();
            lock (t.GitIgnored)
                foreach (string r in repos) { string[] d; if (t.GitIgnored.TryGetValue(r, out d)) result.AddRange(d); }
            return result.ToArray();
        }

        // Marks the rows inside a repo (class inrepo) that git has files under as tracked
        public static void FillTracked(string git, Row[] rows, int jobs)
        {
            if (git == null) return;
            Each(rows, jobs, delegate(Row row)
            {
                if (row.Class != "inrepo" || row.Repo == null) return;
                string rel = row.Path.Substring(row.Repo.TrimEnd('\\').Length + 1).Replace('\\', '/');
                row.Tracked = RunGit(git, row.Repo, "--literal-pathspecs ls-files -z -- " + Quote(rel), true).Length > 0;
            });
        }

        // Runs body for every item on up to jobs threads, each taking the next item when it's free
        // (Parallel.ForEach hands out fixed ranges of a list: one slow repo holds up its range)
        static void Each<T>(IList<T> items, int jobs, Action<T> body)
        {
            int next = -1;
            var threads = new Thread[Math.Max(1, Math.Min(jobs, items.Count))];
            for (int k = 0; k < threads.Length; k++)
            {
                threads[k] = new Thread(delegate()
                {
                    int i;
                    while ((i = Interlocked.Increment(ref next)) < items.Count) body(items[i]);
                });
                threads[k].IsBackground = true;
                threads[k].Start();
            }
            foreach (Thread th in threads) th.Join();
        }

        // One argument for a Win32 command line: quoted, with inner quotes escaped
        static string Quote(string arg)
        {
            var sb = new StringBuilder("\"");
            int slashes = 0;
            foreach (char c in arg)
            {
                if (c == '\\') { slashes++; continue; }
                sb.Append('\\', c == '"' ? slashes * 2 + 1 : slashes);
                slashes = 0;
                sb.Append(c);
            }
            sb.Append('\\', slashes * 2);
            return sb.Append('"').ToString();
        }

        // git's output in the repo; firstOnly: stops at the first character (all that's needed
        // to know there is output)
        static string RunGit(string git, string repo, string args, bool firstOnly)
        {
            try
            {
                var psi = new ProcessStartInfo(git, "-C " + Quote(repo) + " " + args);
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.RedirectStandardOutput = true;
                psi.RedirectStandardError = true;
                psi.StandardOutputEncoding = new UTF8Encoding(false);
                using (Process p = Process.Start(psi))
                {
                    p.ErrorDataReceived += delegate { };
                    p.BeginErrorReadLine();
                    string s;
                    if (firstOnly)
                    {
                        // closing the pipe ends git (a write to it fails); not Kill: git.exe in
                        // Git\cmd is a launcher, the git it starts would live on, blocked on the pipe
                        s = p.StandardOutput.Read() >= 0 ? "x" : "";
                        p.StandardOutput.Close();
                    }
                    else s = p.StandardOutput.ReadToEnd();
                    p.WaitForExit();
                    return s;
                }
            }
            catch (Exception) { return ""; }
        }

        // Picks the top dirs, see the top of space_lib.ps1. extraRepos: repos beside the ones the
        // tree found by their .git; ignored: the gitignored dirs of all repos
        public static Selection Select(Tree t, string[] extraRepos, string[] ignored, int top, bool nested, double ratio)
        {
            return new Selector(t, extraRepos, ignored, nested).Run(top, ratio);
        }
    }

    internal sealed class Selector
    {
        readonly Tree t;
        readonly bool nested;
        readonly int n;
        readonly bool[] isRoot, isRepo, ign, atom, gitd, included;
        readonly long[] ignIn;
        readonly int[] repIn;
        int[] order;
        long[] bs, bi;
        int[] br;
        readonly Selection sel = new Selection();

        public Selector(Tree t, string[] extraRepos, string[] ignored, bool nested)
        {
            this.t = t;
            this.nested = nested;
            n = t.Count;
            isRoot = new bool[n]; isRepo = new bool[n]; ign = new bool[n]; atom = new bool[n];
            gitd = new bool[n]; included = new bool[n];
            ignIn = new long[n]; repIn = new int[n];
            var keep = new bool[n];
            var stop = new bool[n];
            foreach (int r in t.Roots) { isRoot[r] = true; stop[r] = true; }
            for (int i = 0; i < n; i++)
            {
                if ((t.Flags[i] & Tree.HasGit) != 0) isRepo[i] = true;
                if ((t.Flags[i] & Tree.GitDir) != 0) gitd[i] = true;
            }
            if (extraRepos != null) foreach (string p in extraRepos) { int i = t.Find(p); if (i >= 0) isRepo[i] = true; }
            if (ignored != null) foreach (string p in ignored) { int i = t.Find(p); if (i >= 0) ign[i] = true; }
            // a dir holding a repo (or being one) is never listed whole, so its repo can be split
            for (int i = 0; i < n; i++)
                if (isRepo[i]) { stop[i] = true; for (int q = i; q >= 0 && !keep[q]; q = t.Parent[q]) keep[q] = true; }
            for (int i = 0; i < n; i++) atom[i] = gitd[i] || (ign[i] && !keep[i]);
            // inAtom: the dir is (inside) a dir that is listed whole; parents come first
            var inAtom = new bool[n];
            for (int i = 0; i < n; i++)
            {
                int p = t.Parent[i];
                inAtom[i] = atom[i] || (!stop[i] && p >= 0 && inAtom[p]);
                included[i] = nested || isRoot[i] || !inAtom[p];
            }
            for (int i = n - 1; i >= 0; i--)
            {
                if (!included[i]) continue;
                sel.Dirs++;
                if (isRoot[i]) sel.Total += t.Size[i];
                if (gitd[i]) sel.GitData += t.Size[i];
                if (atom[i] && !gitd[i]) sel.Ignored += t.Size[i];
                if (isRepo[i]) sel.Repos++;
                int p = t.Parent[i];
                if (p >= 0 && !isRoot[i])
                {
                    ignIn[p] += ignIn[i] + (atom[i] && !gitd[i] ? t.Size[i] : 0);
                    repIn[p] += repIn[i] + (isRepo[i] ? 1 : 0);
                }
            }
            sel.Unreadable = t.UnreadableCount;
        }

        public Selection Run(int top, double ratio)
        {
            var ids = new List<int>();
            for (int i = 0; i < n; i++) if (included[i]) ids.Add(i);
            order = ids.ToArray();
            var keys = new long[order.Length];
            for (int k = 0; k < order.Length; k++) keys[k] = -t.Size[order[k]];
            Array.Sort(keys, order);
            var rows = new List<Row>();
            if (nested)
            {
                foreach (int i in order)
                {
                    if (rows.Count >= top) break;
                    if (!isRoot[i]) rows.Add(MakeRow(i, t.Size[i], false, ignIn[i], repIn[i]));
                }
            }
            else
            {
                bs = new long[n]; bi = new long[n]; br = new int[n];
                long s = order.Length > 0 ? t.Size[order[0]] : 0;
                while (s > 1 && Pass(s, null) < top) s = (long)(s * ratio);
                sel.Threshold = s;
                Pass(s, rows);
                rows.Sort(delegate(Row x, Row y) { return y.Size.CompareTo(x.Size); });
                if (rows.Count > top) rows.RemoveRange(top, rows.Count - top);
            }
            sel.Rows = rows.ToArray();
            return sel;
        }

        // One round of the split search: the dirs of at least s whose size without their subdirs
        // of at least s still reaches s; rows: where to put them (null: only count)
        int Pass(long s, List<Row> rows)
        {
            int m = 0;
            while (m < order.Length && t.Size[order[m]] >= s) m++;
            // a parent is at least as big as its subdir, so it's among the first m too
            for (int k = 0; k < m; k++) { int i = order[k]; bs[i] = 0; bi[i] = 0; br[i] = 0; }
            for (int k = 0; k < m; k++)
            {
                int i = order[k], p = t.Parent[i];
                if (isRoot[i] || p < 0) continue;
                bs[p] += t.Size[i];
                bi[p] += ignIn[i] + (atom[i] && !gitd[i] ? t.Size[i] : 0);
                br[p] += repIn[i] + (isRepo[i] ? 1 : 0);
            }
            int c = 0;
            for (int k = 0; k < m; k++)
            {
                int i = order[k];
                long rem = t.Size[i] - bs[i];
                // the rest of a root that is not a repo is just "everything else": left out
                if (bs[i] > 0 && isRoot[i] && !isRepo[i]) continue;
                if (rem < s) continue;
                c++;
                if (rows != null) rows.Add(MakeRow(i, rem, bs[i] > 0, ignIn[i] - bi[i], repIn[i] - br[i]));
            }
            return c;
        }

        Row MakeRow(int i, long size, bool rest, long ignInside, int repInside)
        {
            var row = new Row { Size = size, Rest = rest, Path = t.PathOf(i), IgnoredInside = ignInside, ReposInside = repInside };
            row.Class = "none";
            for (int q = i; q >= 0; q = t.Parent[q])
            {
                if (gitd[q]) { row.Class = "git"; return row; }
                if (isRoot[q]) break;
            }
            if (isRepo[i]) { row.Class = "repo"; row.Repo = row.Path; return row; }
            bool inIgnored = false;
            for (int q = i; q >= 0; q = t.Parent[q])
            {
                if (ign[q]) inIgnored = true;
                if (isRepo[q]) { row.Class = inIgnored ? "ignored" : "inrepo"; row.Repo = t.PathOf(q); break; }
                if (isRoot[q]) break;
            }
            return row;
        }
    }
}
'@

# Compiles the C# above once (cached as a dll named by its hash, so an edit compiles anew) and
# loads it: $Space is then its Space class
function Import-SpaceLib {
    $sha = [Security.Cryptography.SHA256]::Create()
    $hash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($SpaceSource))[0..5] | ForEach-Object { $_.ToString('x2') })
    $ns = "SpaceLib_$hash"
    if (-not ("$ns.Space" -as [type])) {
        $dll = Join-Path $SpaceCacheDir "${ns}_$($PSVersionTable.PSEdition).dll"
        $src = $SpaceSource.Replace('__NS__', $ns)
        if (-not (Test-Path -LiteralPath $dll)) {
            New-Item -ItemType Directory -Force -Path $SpaceCacheDir | Out-Null
            try {
                Add-Type -TypeDefinition $src -OutputAssembly $dll -OutputType Library -ErrorAction Stop
                # the dlls of older versions (one still loaded by a running shell is locked: kept)
                Get-ChildItem -LiteralPath $SpaceCacheDir -Filter "SpaceLib_*_$($PSVersionTable.PSEdition).dll" |
                    Where-Object { $_.FullName -ne $dll } |
                    ForEach-Object { Remove-Item -LiteralPath $_.FullName -ErrorAction SilentlyContinue }
            } catch {
                # another run compiling at the same time, a read-only cache dir, ...: in memory then
                if (-not ("$ns.Space" -as [type])) { Add-Type -TypeDefinition $src }
            }
        }
        if (-not ("$ns.Space" -as [type])) { Add-Type -LiteralPath $dll }
    }
    $script:Space = "$ns.Space" -as [type]
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $script:GitExe = if ($git) { $git.Source } else { $null }
    if (-not $script:GitExe) { Write-Warn 'git not found: no gitignored / tracked info' }
}

# Walks the roots (or cuts them from -Tree), asks git for the gitignored dirs, picks the top dirs
# and prints them. Returns nothing.
function Invoke-SpaceReport {
    param([string[]]$Roots, [string[]]$ExtraRepos, [int]$Top, [bool]$Nested, $Tree, [string]$Header)
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $t = $Space::Scan($Roots, $Tree, $SpaceJobs)
    $repos = $Space::RepoPaths($t, $ExtraRepos)
    $ignored = $Space::IgnoredDirs($GitExe, $t, $repos, $SpaceJobs)
    $sel = $Space::Select($t, $ExtraRepos, $ignored, $Top, $Nested, $SpaceRatio)
    $Space::FillTracked($GitExe, $sel.Rows, $SpaceJobs)
    Write-SpaceTable $sel $Header
    Write-Dim "  ($(Format-Seconds $watch.Elapsed.TotalSeconds))"
}

# Prints the table of a selection
function Write-SpaceTable($Sel, [string]$Header) {
    Write-Host $Header -ForegroundColor Blue
    $summary = "total $(Format-Size $Sel.Total)"
    if ($Sel.Ignored -gt 0) { $summary += ", $(Format-Size $Sel.Ignored) gitignored" }
    if ($Sel.GitData -gt 0) { $summary += ", $(Format-Size $Sel.GitData) in .git dirs" }
    if ($Sel.Repos -gt 0) { $summary += ", $($Sel.Repos) repos" }
    Write-Dim "  $summary"
    if ($Sel.Threshold -gt 0) { Write-Dim "  (big dirs split into their subdirs of $(Format-Size $Sel.Threshold) or more)" }
    $i = 0
    $listed = 0
    foreach ($row in $Sel.Rows) {
        $i++
        $listed += $row.Size
        switch ($row.Class) {
            'git'     { $status = 'git data'; $color = 'Cyan' }
            'repo'    { $status = 'repo';     $color = 'Blue' }
            'ignored' { $status = 'ignored';  $color = 'DarkYellow' }
            'none'    { $status = 'no repo';  $color = 'DarkGray' }
            default   {
                if ($row.Tracked) { $status = 'tracked'; $color = 'Green' } else { $status = 'untracked'; $color = 'Magenta' }
            }
        }
        $label = Get-Tilde $row.Path
        if ($row.Rest) { $label += ' (rest: files + smaller subdirs)' }
        $notes = @()
        if ($row.IgnoredInside -gt 0 -and $row.Class -ne 'ignored') { $notes += "$(Format-Size $row.IgnoredInside) gitignored inside" }
        if ($row.ReposInside -gt 0) { $notes += "$($row.ReposInside) repo$(if ($row.ReposInside -gt 1) { 's' }) inside" }
        Write-Host ('  {0,2}  ' -f $i) -NoNewline
        Write-Host ('{0,8}' -f (Format-Size $row.Size)) -ForegroundColor White -NoNewline
        Write-Host '  ' -NoNewline
        Write-Host ('{0,-10}' -f $status) -ForegroundColor $color -NoNewline
        Write-Host " $label" -NoNewline
        if ($notes.Count -gt 0) { Write-Host "  ($($notes -join ', '))" -ForegroundColor DarkGray -NoNewline }
        Write-Host
    }
    if ($i -eq 0) {
        Write-Warn '  no dirs found'
    } elseif ($Sel.Threshold -gt 0 -and $Sel.Total -gt $listed) {
        Write-Dim "  listed: $(Format-Size $listed) of $(Format-Size $Sel.Total), the other $(Format-Size ($Sel.Total - $listed)) is in smaller dirs and files"
    }
    if ($Sel.Unreadable -gt 0) { Write-Dim "  $($Sel.Unreadable) dir(s) could not be read (no access), not counted" }
}
