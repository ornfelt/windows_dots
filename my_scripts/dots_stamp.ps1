# Writes, prints and checks the revision stamps of the dirs this PC shares with the windows_dots repo: a
# small .dots-revision file at the top of each installed dir, naming the repo commit the dir was last
# deployed from (update.ps1) or synced into (the dots-sync skill, once it committed this PC's copy). The
# dots-sync skill reads them as guidance, never as proof: the diffs decide. The Linux twin is
# dots_stamp.sh in the dotfiles repo (bin/my_scripts), which stamps windows_dots' dirs on Linux too
# (update.sh).
#
#   item     installed dir            repo path   what -Check compares
#   claude   ~\.claude                .claude     the files and dirs the repo path has at its top
#   copilot  ~\.copilot               .copilot    the same
#   wezterm  ~\.config\wezterm        wezterm     the same (copy_config's lists)
#   nvim     %LOCALAPPDATA%\nvim      nvim        the whole dir
#   lf       %LOCALAPPDATA%\lf        lf          the whole dir
#   yazi     %APPDATA%\yazi\config    yazi        the whole dir
# alacritty has none: up.ps1 never collects it, and update.ps1 sets this PC's font in the installed copy.
#
# The stamp: a legend line, then repo, dir (the repo path), commit (HEAD), dir_commit (the last commit of
# the repo path), how (deploy / collect), dirty (yes: the repo path had uncommitted changes), date and pc.
# It is only written into a dir that is there, and only when a field other than date changes. The repo
# is the clone this script is in, or -Repo.
#
# -Check compares the installed files with HEAD as git add would see them (line endings aside) and
# leaves out what the repo ignores. A stamp from this repo whose commit is an ancestor of HEAD is
# usable: it then lists the commits of the repo path this PC never got and says who changed each file
# since the stamp:
#   repo changed, new in repo, deleted in repo   the repo did, this PC still has the stamp's version
#   pc changed, new on pc, deleted on pc         this PC did, the repo still has the stamp's version
#   both changed                                 both did (a 3-way merge with the stamp's version as base)
# Without a usable stamp a file only differs, is only on the PC or only in the repo.
#
# -Prune removes what the other side deleted since a usable stamp, by the same labels: deploy (after
# update.ps1's copy, before the new stamp) each file deleted in repo from the installed dir, collect
# (after up.ps1's copy into the repo) each file deleted on pc from the repo's working tree, as a plain
# delete that git status then shows. A file the other side changed is kept, with a warning; dirs it
# leaves empty go too. Without a usable stamp nothing is pruned.
#
# Usage examples:
# the stamps of this PC:
#   ./dots_stamp.ps1
#   ./dots_stamp.ps1 -Show
#
# stamp nvim after a deploy (update.ps1 does), a dir after dots-sync committed it:
#   ./dots_stamp.ps1 nvim -How deploy
#   ./dots_stamp.ps1 -Item claude -How collect
#   ./dots_stamp.ps1 all -How collect
#
# per dir: the stamp, the commits this PC never got and the files that differ from HEAD:
#   ./dots_stamp.ps1 -Check
#   ./dots_stamp.ps1 wezterm -Check -Limit 0
#
# remove what the other side deleted since the stamp (update.ps1 and up.ps1 do), or only list it:
#   ./dots_stamp.ps1 claude -Prune deploy
#   ./dots_stamp.ps1 nvim -Prune collect
#   ./dots_stamp.ps1 all -Prune deploy -DryRun
#
# against another clone of windows_dots (positional or named):
#   ./dots_stamp.ps1 nvim "$env:code_root_dir\dev\x\windows_dots" -Check
#   ./dots_stamp.ps1 -Check -Repo C:\scratch\windows_dots
#
# print the PowerShell commands of a run instead of running it:
#   ./dots_stamp.ps1 nvim -How deploy -ShowCmd
#   ./dots_stamp.ps1 -Check -ShowCmd
#   ./dots_stamp.ps1 lf -Prune collect -ShowCmd
param(
    # the dir: one item, or all of them
    [Parameter(Position = 0)][ValidateSet('all', 'claude', 'copilot', 'wezterm', 'nvim', 'lf', 'yazi')][string]$Item = 'all',
    # the windows_dots clone to stamp from and check against
    [Parameter(Position = 1)][string]$Repo = '',
    # write the stamp: deploy = the repo was copied to this PC, collect = dots-sync committed this PC's dir
    [ValidateSet('deploy', 'collect')][string]$How = '',
    # print the stamps
    [switch]$Show,
    # compare each dir with the repo
    [switch]$Check,
    # remove what the other side deleted since the stamp: deploy = from the installed dir, what the repo
    # deleted; collect = from the repo's working tree, what this PC deleted
    [ValidateSet('deploy', 'collect')][string]$Prune = '',
    # with -Prune: only list what would go
    [switch]$DryRun,
    # how many commits and files -Check lists per dir (0 = all)
    [int]$Limit = 20,
    # print the PowerShell commands instead of running them
    [switch]$ShowCmd,
    [switch]$Help
)

function Write-Ok      ([string]$m) { Write-Host $m -ForegroundColor Green }
function Write-Err     ([string]$m) { Write-Host $m -ForegroundColor Red }
function Write-Warn    ([string]$m) { Write-Host $m -ForegroundColor DarkYellow }
function Write-Info    ([string]$m) { Write-Host $m -ForegroundColor Cyan }
function Write-InfoAlt ([string]$m) { Write-Host $m -ForegroundColor Magenta }
function Write-Dim     ([string]$m) { Write-Host $m -ForegroundColor DarkGray }

$StampFile = '.dots-revision'
$Legend = '# dots-revision: the dotfiles repo commit this dir was last deployed from or synced into. Guidance for the dots-sync skill, not proof: diffs decide.'
$RepoName = 'windows_dots'
$RepoMarkers = 'update.ps1', 'Microsoft.PowerShell_profile.ps1' # what a clone of windows_dots has at its top
$AllItems = 'all'
# -How's and -Prune's directions
$Deploy = 'deploy'
$Collect = 'collect'
$DateKey = 'date'
$DateFormat = 'yyyy-MM-ddTHH:mm:sszzz'
$Yes = 'yes'
$No = 'no'
$Unknown = '?'
$ShortLength = 9
$SkippedDirNames = @('.git')
$ExitError = 1
# git's end of options before the paths, quoted: PowerShell drops a bare -- when calling a function
$EndOfOptions = '--'
# how many paths go on one git command line (Windows allows about 32000 characters)
$ArgChunk = 100

# What -Check compares of an installed dir: every file in it, or only those inside the entries the repo
# path has at its top (the files and dirs the sync scripts copy by name)
$ScopeWhole = 'whole'
$ScopeTop = 'top'

# item -> the repo path, the env var of the installed dir's base, the installed dir below it, the scope
$Items = [ordered]@{
    claude  = @{ Path = '.claude';  Base = 'USERPROFILE';  Dir = '.claude';         Scope = $ScopeTop }
    copilot = @{ Path = '.copilot'; Base = 'USERPROFILE';  Dir = '.copilot';        Scope = $ScopeTop }
    wezterm = @{ Path = 'wezterm';  Base = 'USERPROFILE';  Dir = '.config\wezterm'; Scope = $ScopeTop }
    nvim    = @{ Path = 'nvim';     Base = 'LOCALAPPDATA'; Dir = 'nvim';            Scope = $ScopeWhole }
    lf      = @{ Path = 'lf';       Base = 'LOCALAPPDATA'; Dir = 'lf';              Scope = $ScopeWhole }
    yazi    = @{ Path = 'yazi';     Base = 'APPDATA';      Dir = 'yazi\config';     Scope = $ScopeWhole }
}

# -Check's words for a file that differs (see the header)
$Labels = @{
    Differs = 'differs'; PcOnly = 'only on pc'; RepoOnly = 'only in repo'
    RepoChanged = 'repo changed'; RepoNew = 'new in repo'; RepoDeleted = 'deleted in repo'
    PcChanged = 'pc changed'; PcNew = 'new on pc'; PcDeleted = 'deleted on pc'; BothChanged = 'both changed'
}

if ($Help) {
    foreach ($line in Get-Content -LiteralPath $PSCommandPath) {
        if ($line -notmatch '^#') { break }
        $line -replace '^# ?', ''
    }
    exit 0
}

# --- helpers -------------------------------------------------------------------------------------

function Invoke-Git {
    & git -C $script:RepoDir -c core.quotePath=false @args
}

function Get-Short([string]$Sha) {
    if ($Sha.Length -gt $ShortLength) { $Sha.Substring(0, $ShortLength) } else { $Sha }
}

function ConvertTo-Quoted([string]$Text) { "'" + $Text.Replace("'", "''") + "'" }

function Get-InstalledDir($Spec) {
    $base = [Environment]::GetEnvironmentVariable($Spec.Base)
    if (-not $base) { return $null }
    Join-Path $base $Spec.Dir
}

# The stamp's fields, in their order
function Get-StampFields($Spec) {
    $dirCommit = Invoke-Git log -1 --format=%H $EndOfOptions $Spec.Path
    if (-not $dirCommit) { $dirCommit = $Unknown }
    [ordered]@{
        repo = $RepoName; dir = $Spec.Path; commit = (Invoke-Git rev-parse HEAD); dir_commit = $dirCommit; how = $How
        dirty = $(if (Invoke-Git status --porcelain $EndOfOptions $Spec.Path) { $Yes } else { $No })
        $DateKey = (Get-Date -Format $DateFormat); pc = [System.Net.Dns]::GetHostName()
    }
}

# The lines of a stamp file that count for a rewrite: every one but the date
function Get-StampBody([string[]]$Lines) {
    @($Lines | Where-Object { $_ -notmatch "^$DateKey=" }) -join "`n"
}

function Read-Stamp([string]$File) {
    if (-not [IO.File]::Exists($File)) { return $null }
    $stamp = @{}
    foreach ($line in [IO.File]::ReadAllLines($File)) {
        if ($line -match '^\s*#' -or $line -notmatch '^(\w+)=(.*)$') { continue }
        $stamp[$Matches[1]] = $Matches[2].Trim()
    }
    $stamp
}

# path below the repo path -> blob, of a commit
function Get-TreeBlobs([string]$Rev, [string]$Path) {
    $blobs = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase)
    $prefix = "$Path/"
    foreach ($line in Invoke-Git ls-tree -r --full-tree $Rev $EndOfOptions $Path) {
        if ($line -match '^\d+ blob ([0-9a-f]+)\t(.+)$' -and $Matches[2].StartsWith($prefix)) {
            $blobs[$Matches[2].Substring($prefix.Length)] = $Matches[1]
        }
    }
    , $blobs
}

# Every file below an installed dir, relative with /: not the stamp, .git dirs or linked dirs (the
# sync scripts skip those), and with $Tops only inside those top entries
function Get-InstalledFiles([string]$Dir, $Tops) {
    $files = New-Object System.Collections.Generic.List[string]
    $pending = New-Object System.Collections.Stack
    $pending.Push(@((New-Object IO.DirectoryInfo $Dir), ''))
    while ($pending.Count) {
        $at, $rel = $pending.Pop()
        foreach ($entry in $at.EnumerateFileSystemInfos()) {
            $name = $entry.Name
            if (-not $rel -and ($name -eq $StampFile -or ($null -ne $Tops -and -not $Tops.Contains($name)))) { continue }
            $path = if ($rel) { "$rel/$name" } else { $name }
            if ($entry -is [IO.DirectoryInfo]) {
                if ($SkippedDirNames -contains $name -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
                $pending.Push(@($entry, $path))
            } else {
                $files.Add($path)
            }
        }
    }
    , $files
}

# The blobs git add would make of the files: with the filters (line endings) and without them
# The paths go to git as arguments, in chunks under Windows' command line limit: piped into
# hash-object --stdin-paths, Windows PowerShell 5.1 put a BOM before the first one ("could not open
# '<BOM>C:\...'") whatever $OutputEncoding said
$HashChunk = 100
function Get-FileBlobs([string[]]$Files, [switch]$NoFilters) {
    if (-not $Files.Count) { return @() }
    $flags = @()
    if ($NoFilters) { $flags += '--no-filters' }
    $blobs = @()
    for ($i = 0; $i -lt $Files.Count; $i += $HashChunk) {
        $chunk = @($Files[$i..([Math]::Min($i + $HashChunk, $Files.Count) - 1)])
        $blobs += @(& git -C $script:RepoDir hash-object @flags -- @chunk)
    }
    $blobs
}

# --- the actions ---------------------------------------------------------------------------------

function Write-ItemStamp([string]$Name, $Spec, [string]$Installed) {
    $file = Join-Path $Installed $StampFile
    $fields = Get-StampFields $Spec
    $lines = @($Legend) + @($fields.Keys | ForEach-Object { "$_=$($fields[$_])" })
    $old = if ([IO.File]::Exists($file)) { Get-StampBody ([IO.File]::ReadAllLines($file)) } else { $null }
    $summary = "$(Get-Short $fields.commit) ($How, dirty=$($fields.dirty))"
    if ($old -ceq (Get-StampBody $lines)) {
        Write-Dim "${Name}: stamp unchanged, $summary"
        return
    }
    [IO.File]::WriteAllText($file, ($lines -join "`n") + "`n")
    Write-Ok "${Name}: stamped $summary in $Installed"
}

function Show-ItemStamp([string]$Name, [string]$Installed) {
    $file = Join-Path $Installed $StampFile
    if (-not [IO.File]::Exists($file)) {
        Write-Warn "${Name}: no stamp in $Installed"
        return
    }
    Write-Info "${Name}: $file"
    foreach ($line in [IO.File]::ReadAllLines($file)) {
        if ($line -notmatch '^\s*#') { Write-Host "  $line" }
    }
}

function Write-Limited([string[]]$Lines, [string]$What) {
    $shown = if ($Limit -gt 0) { @($Lines | Select-Object -First $Limit) } else { $Lines }
    foreach ($line in $shown) { Write-Host "    $line" }
    if ($shown.Count -lt $Lines.Count) { Write-Dim "    ... $($Lines.Count - $shown.Count) more $What (-Limit 0 lists all)" }
}

# The stamp of an installed dir and whether it is usable: @{ Stamp; Usable; Why }
function Get-StampState($Spec, [string]$Installed) {
    $stamp = Read-Stamp (Join-Path $Installed $StampFile)
    $why = ''
    if (-not $stamp) {
        $why = 'no stamp'
    } elseif ($stamp.repo -ne $RepoName) {
        $why = "stamped from $($stamp.repo), not $RepoName"
    } elseif ($stamp.dir -ne $Spec.Path) {
        $why = "a stamp of $($stamp.dir), not $($Spec.Path)"
    } else {
        Invoke-Git cat-file -e "$($stamp.commit)^{commit}" 2>$null
        if ($LASTEXITCODE -ne 0) {
            $why = "$($stamp.commit) is not in this clone (not fetched yet?)"
        } else {
            Invoke-Git merge-base --is-ancestor $stamp.commit HEAD
            if ($LASTEXITCODE -ne 0) { $why = "$(Get-Short $stamp.commit) is not an ancestor of HEAD (rebased or dropped)" }
        }
    }
    @{ Stamp = $stamp; Usable = -not $why; Why = $why }
}

# The files of an installed dir that differ from HEAD, each @{ Label; Rel; OnPc; InHead; InBase }: who
# changed it since the stamp commit, or without one only how it differs. $null when there is nothing to
# compare (said why)
function Get-ItemDiff($Spec, [string]$Installed, [string]$StampCommit) {
    $usable = [bool]$StampCommit
    $baseBlobs = $null
    if ($usable) { $baseBlobs = Get-TreeBlobs $StampCommit $Spec.Path }
    $headBlobs = Get-TreeBlobs HEAD $Spec.Path
    $tops = $null
    if ($Spec.Scope -eq $ScopeTop) {
        # the entries at the top of the repo path, at HEAD and at the stamp (one the repo dropped since too)
        $tops = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($blobs in @($headBlobs, $baseBlobs)) {
            if ($null -eq $blobs) { continue }
            foreach ($rel in $blobs.Keys) { [void]$tops.Add(($rel -split '/')[0]) }
        }
        if (-not $tops.Count) {
            Write-Warn "  the repo has no $($Spec.Path) at HEAD: nothing to compare"
            return $null
        }
    }
    $installedFiles = Get-InstalledFiles $Installed $tops
    $onPc = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($rel in $installedFiles) { [void]$onPc.Add($rel) }

    # the PC's own files that the repo ignores are no difference (as arguments: check-ignore --stdin
    # would keep the CR that PowerShell ends each piped line with)
    $pcOnly = @($installedFiles | Where-Object { -not $headBlobs.ContainsKey($_) })
    if ($pcOnly.Count) {
        $ignored = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        for ($at = 0; $at -lt $pcOnly.Count; $at += $ArgChunk) {
            $chunk = @($pcOnly[$at..([Math]::Min($at + $ArgChunk, $pcOnly.Count) - 1)] | ForEach-Object { "$($Spec.Path)/$_" })
            foreach ($path in @(Invoke-Git check-ignore $EndOfOptions @chunk)) { [void]$ignored.Add($path.Substring($Spec.Path.Length + 1)) }
        }
        $pcOnly = @($pcOnly | Where-Object { -not $ignored.Contains($_) })
    }

    # a PC file's blobs, both ways: it is a blob when either one is
    $hashed = @(@($installedFiles | Where-Object { $headBlobs.ContainsKey($_) }) + $pcOnly)
    $fullPaths = @($hashed | ForEach-Object { Join-Path $Installed ($_ -replace '/', '\') })
    $filtered = Get-FileBlobs $fullPaths
    $raw = Get-FileBlobs $fullPaths -NoFilters
    if ($filtered.Count -ne $hashed.Count -or $raw.Count -ne $hashed.Count) {
        Write-Err "  git hash-object could not read every file of $Installed"
        return $null
    }
    $pcBlobs = @{}
    for ($i = 0; $i -lt $hashed.Count; $i++) { $pcBlobs[$hashed[$i]] = @($filtered[$i], $raw[$i]) }

    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($rel in $hashed) {
        $pc = $pcBlobs[$rel]
        $inHead = $headBlobs.ContainsKey($rel)
        $inBase = $usable -and $baseBlobs.ContainsKey($rel)
        if ($inHead -and $pc -contains $headBlobs[$rel]) { continue }
        if (-not $usable) {
            $label = if ($inHead) { $Labels.Differs } else { $Labels.PcOnly }
        } elseif (-not $inBase) {
            $label = if ($inHead) { $Labels.BothChanged } else { $Labels.PcNew }
        } else {
            $pcSame = $pc -contains $baseBlobs[$rel]
            $repoSame = $inHead -and $headBlobs[$rel] -eq $baseBlobs[$rel]
            $label = if ($repoSame) { $Labels.PcChanged } elseif ($pcSame) { if ($inHead) { $Labels.RepoChanged } else { $Labels.RepoDeleted } } else { $Labels.BothChanged }
        }
        $entries.Add(@{ Label = $label; Rel = $rel; OnPc = $true; InHead = $inHead; InBase = $inBase })
    }
    foreach ($rel in $headBlobs.Keys) {
        if ($onPc.Contains($rel)) { continue }
        $inBase = $usable -and $baseBlobs.ContainsKey($rel)
        if (-not $usable) {
            $label = $Labels.RepoOnly
        } elseif (-not $inBase) {
            $label = $Labels.RepoNew
        } else {
            $label = if ($headBlobs[$rel] -eq $baseBlobs[$rel]) { $Labels.PcDeleted } else { $Labels.BothChanged }
        }
        $entries.Add(@{ Label = $label; Rel = $rel; OnPc = $false; InHead = $true; InBase = $inBase })
    }
    , $entries
}

function Test-ItemStamp([string]$Name, $Spec, [string]$Installed, [string]$HeadCommit) {
    $state = Get-StampState $Spec $Installed
    $stamp = $state.Stamp
    if ($stamp) {
        Write-Host "  stamp   $(Get-Short $stamp.commit) ($($stamp.how) $($stamp.date) on $($stamp.pc), dirty=$($stamp.dirty))"
    }
    $headDir = Invoke-Git log -1 --format=%H $EndOfOptions $Spec.Path
    Write-Host "  HEAD    $(Get-Short $HeadCommit) ($($Spec.Path) last changed in $(if ($headDir) { Get-Short $headDir } else { $Unknown }))"
    if (Invoke-Git status --porcelain $EndOfOptions $Spec.Path) { Write-Warn "  $($Spec.Path) has uncommitted changes in the repo (compared with HEAD)" }

    $stampCommit = ''
    if ($state.Usable) {
        $missed = @(Invoke-Git log --oneline "$($stamp.commit)..HEAD" $EndOfOptions $Spec.Path)
        if ($missed.Count) {
            Write-Warn "  behind  $($missed.Count) commit(s) of $($Spec.Path) this PC never got:"
            Write-Limited $missed 'commit(s)'
        } else {
            Write-Ok "  usable  no commit of $($Spec.Path) since the stamp"
        }
        if ($stamp.dirty -eq $Yes) { Write-Warn "  the stamp was written with uncommitted changes in $($Spec.Path): who changed what may be off" }
        $stampCommit = $stamp.commit
    } else {
        Write-Warn "  no usable stamp, only the diffs below: $($state.Why)"
    }

    $entries = Get-ItemDiff $Spec $Installed $stampCommit
    if ($null -eq $entries) { return }
    if ($entries.Count) {
        Write-Warn "  differ  $($entries.Count) file(s) from HEAD:"
        Write-Limited @($entries | ForEach-Object { '{0,-16} {1}' -f $_.Label, $_.Rel } | Sort-Object) 'file(s)'
    } else {
        Write-Ok "  same    as HEAD"
    }
}

# The dirs a removed file leaves empty, up to the root (which stays)
function Remove-EmptyParents([string]$File, [string]$Root) {
    $parent = Split-Path $File
    while ($parent.Length -gt $Root.Length -and [IO.Directory]::Exists($parent) -and -not [IO.Directory]::GetFileSystemEntries($parent)) {
        [IO.Directory]::Delete($parent)
        $parent = Split-Path $parent
    }
}

# -Prune: what the other side deleted since a usable stamp, by -Check's labels. deploy: deleted in repo,
# from the installed dir; collect: deleted on pc, from the repo's working tree (only while the working
# tree has HEAD's version). Both deleted files are in git's history, at the stamp's commit
function Invoke-ItemPrune([string]$Name, $Spec, [string]$Installed) {
    $state = Get-StampState $Spec $Installed
    if (-not $state.Usable) {
        Write-Warn "${Name}: no usable stamp ($($state.Why)), nothing pruned"
        return
    }
    $entries = Get-ItemDiff $Spec $Installed $state.Stamp.commit
    if ($null -eq $entries) { return }
    $isDeploy = $Prune -eq $Deploy
    $root = if ($isDeploy) { $Installed } else { Join-Path $script:RepoDir $Spec.Path }
    $verb = if ($DryRun) { 'would remove' } else { 'removed' }
    $count = 0
    foreach ($entry in @($entries | Sort-Object { $_.Rel })) {
        $rel = $entry.Rel
        $target = Join-Path $root ($rel -replace '/', '\')
        if ($isDeploy) {
            if ($entry.Label -ne $Labels.RepoDeleted) {
                if ($entry.OnPc -and $entry.InBase -and -not $entry.InHead) { Write-Warn "  kept ${rel}: deleted in the repo, changed on this PC" }
                continue
            }
        } else {
            if ($entry.Label -ne $Labels.PcDeleted) {
                if (-not $entry.OnPc -and $entry.InBase) { Write-Warn "  kept ${rel}: deleted on this PC, changed in the repo since the stamp" }
                continue
            }
            # gone from the repo already, there on the PC after all (through a linked dir), or changed in
            # the working tree: nothing of this PC's to collect
            if (-not [IO.File]::Exists($target) -or (Test-Path -LiteralPath (Join-Path $Installed ($rel -replace '/', '\')))) { continue }
            Invoke-Git diff --quiet HEAD $EndOfOptions "$($Spec.Path)/$rel"
            if ($LASTEXITCODE -ne 0) {
                Write-Warn "  kept ${rel}: deleted on this PC, changed in the repo's working tree"
                continue
            }
        }
        if (-not $DryRun) {
            Remove-Item -LiteralPath $target -Force
            Remove-EmptyParents $target $root
        }
        Write-Host "  $verb $rel ($($entry.Label))"
        $count++
    }
    $where = if ($isDeploy) { $Installed } else { "$($Spec.Path) in $($script:RepoDir)" }
    if ($count) { Write-Ok "${Name}: $verb $count file(s) from $where" } else { Write-Dim "${Name}: nothing to prune in $where" }
}

# --- -ShowCmd ------------------------------------------------------------------------------------

function Show-Commands([string[]]$Names) {
    $invocation = "# dots_stamp.ps1 $($script:MyArgs -join ' ')".TrimEnd()
    Write-Host $invocation
    Write-Host "`$repo = $(ConvertTo-Quoted $script:RepoDir)"
    foreach ($name in $Names) {
        $spec = $Items[$name]
        $installed = Get-InstalledDir $spec
        if (-not $installed -or -not [IO.Directory]::Exists($installed)) {
            Write-Host "# ${name}: not on this PC"
            continue
        }
        $path = ConvertTo-Quoted $spec.Path
        $file = ConvertTo-Quoted (Join-Path $installed $StampFile)
        Write-Host "# ${name}: $installed"
        if ($How) {
            Write-Host "`$dirCommit = git -C `$repo log -1 --format=%H -- $path; if (-not `$dirCommit) { `$dirCommit = '$Unknown' }"
            Write-Host "`$dirty = if (git -C `$repo status --porcelain -- $path) { '$Yes' } else { '$No' }"
            Write-Host "`$lines = $(ConvertTo-Quoted $Legend), 'repo=$RepoName', 'dir=$($spec.Path)', `"commit=`$(git -C `$repo rev-parse HEAD)`", `"dir_commit=`$dirCommit`", 'how=$How', `"dirty=`$dirty`", `"$DateKey=`$(Get-Date -Format '$DateFormat')`", `"pc=`$([System.Net.Dns]::GetHostName())`""
            Write-Host "`$old = if (Test-Path -LiteralPath $file) { (@(Get-Content -LiteralPath $file) -notmatch '^$DateKey=') -join `"``n`" }"
            Write-Host "if (`$old -cne (@(`$lines -notmatch '^$DateKey=') -join `"``n`")) { [IO.File]::WriteAllText($file, (`$lines -join `"``n`") + `"``n`") }"
        } elseif ($Check) {
            $tmpDir = Join-Path $env:TEMP "dots_stamp_head"
            $logLimit = if ($Limit -gt 0) { " -n $Limit" } else { '' }
            Write-Host "Get-Content -LiteralPath $file"
            Write-Host "`$commit = (@(Get-Content -LiteralPath $file) -match '^commit=') -replace '^commit='"
            Write-Host "git -C `$repo rev-parse HEAD; git -C `$repo status --porcelain -- $path"
            Write-Host "git -C `$repo merge-base --is-ancestor `$commit HEAD; `"an ancestor of HEAD: `$(`$LASTEXITCODE -eq 0)`""
            Write-Host "git -C `$repo log --oneline$logLimit `"`$commit..HEAD`" -- $path"
            Write-Host "git -C `$repo diff --name-status `$commit HEAD -- $path   # what the repo changed since the stamp"
            Write-Host "Remove-Item -LiteralPath $(ConvertTo-Quoted $tmpDir) -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory $(ConvertTo-Quoted $tmpDir) | Out-Null"
            # Windows' own tar: Git's GNU tar, first on the PATH in a shell started from Git Bash, reads C: as a host
            $tar = ConvertTo-Quoted (Join-Path $env:SystemRoot 'System32\tar.exe')
            Write-Host "git -C `$repo archive --output $(ConvertTo-Quoted "$tmpDir\head.tar") HEAD $path; & $tar -xf $(ConvertTo-Quoted "$tmpDir\head.tar") -C $(ConvertTo-Quoted $tmpDir)"
            $pairs = New-Object System.Collections.Generic.List[object]
            if ($spec.Scope -eq $ScopeTop) {
                foreach ($top in @(Invoke-Git ls-tree --name-only HEAD "$($spec.Path)/")) {
                    $rel = $top.Substring($spec.Path.Length + 1)
                    $pairs.Add(@("$tmpDir\$($spec.Path)\$rel", "$installed\$rel"))
                }
            } else {
                $pairs.Add(@("$tmpDir\$($spec.Path)", $installed))
            }
            foreach ($pair in $pairs) {
                Write-Host "git diff --no-index --name-status $(ConvertTo-Quoted $pair[0]) $(ConvertTo-Quoted $pair[1])   # the stamp and what the repo ignores are left out by the script"
            }
        } elseif ($Prune) {
            $prefix = "$($spec.Path)/"
            $remove = if ($DryRun) { '"would remove $path"' } else { 'Remove-Item -LiteralPath $file; "removed $path"' }
            Write-Host "`$commit = (@(Get-Content -LiteralPath $file) -match '^commit=') -replace '^commit='"
            Write-Host "git -C `$repo merge-base --is-ancestor `$commit HEAD   # a usable stamp (the script also checks repo= and dir=)"
            Write-Host "if (`$LASTEXITCODE -eq 0) {"
            if ($Prune -eq $Deploy) {
                Write-Host "    foreach (`$path in @(git -C `$repo -c core.quotePath=false diff --name-only --no-renames --diff-filter=D `$commit HEAD -- $path)) {"
                Write-Host "        `$file = Join-Path $(ConvertTo-Quoted $installed) (`$path.Substring($($prefix.Length)) -replace '/', '\')"
                Write-Host "        if ((Test-Path -LiteralPath `$file) -and (git -C `$repo hash-object `$file) -eq (git -C `$repo rev-parse `"`${commit}:`$path`")) { $remove }"
            } else {
                Write-Host "    `$changed = @(git -C `$repo -c core.quotePath=false diff --name-only --no-renames `$commit HEAD -- $path)"
                Write-Host "    foreach (`$path in @(git -C `$repo -c core.quotePath=false ls-tree -r --name-only `$commit -- $path)) {"
                Write-Host "        `$file = Join-Path `$repo (`$path -replace '/', '\')"
                Write-Host "        if (`$changed -contains `$path -or (Test-Path -LiteralPath (Join-Path $(ConvertTo-Quoted $installed) (`$path.Substring($($prefix.Length)) -replace '/', '\'))) -or -not (Test-Path -LiteralPath `$file)) { continue }"
                Write-Host "        git -C `$repo diff --quiet HEAD -- `$path; if (`$LASTEXITCODE -eq 0) { $remove }"
            }
            Write-Host "    }   # the script also leaves out what the repo ignores, warns of what it keeps and removes the dirs this empties"
            Write-Host "}"
        } else {
            Write-Host "Get-Content -LiteralPath $file"
        }
    }
}

# --- main ----------------------------------------------------------------------------------------

$script:MyArgs = @()
foreach ($key in $PSBoundParameters.Keys) {
    $value = $PSBoundParameters[$key]
    $script:MyArgs += if ($value -is [switch]) { "-$key" } else { "-$key $(ConvertTo-Quoted "$value")" }
}

$actions = @(@($How, $Show, $Check, $Prune) | Where-Object { $_ }).Count
if ($actions -gt 1) {
    Write-Err "Give one of -How, -Show, -Check and -Prune (see -Help)"
    exit $ExitError
}
if ($DryRun -and -not $Prune) {
    Write-Err "-DryRun goes with -Prune (see -Help)"
    exit $ExitError
}
if (-not $actions) { $Show = [switch]$true }

if (-not $Repo) { $Repo = Split-Path -Parent $PSScriptRoot }
$Repo = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Repo)
$script:RepoDir = (& git -C $Repo rev-parse --show-toplevel 2>$null)
if ($LASTEXITCODE -ne 0 -or -not $script:RepoDir) {
    Write-Err "$Repo is not a git repo"
    exit $ExitError
}
$script:RepoDir = $script:RepoDir -replace '/', '\'
foreach ($marker in $RepoMarkers) {
    if (-not (Test-Path -LiteralPath (Join-Path $script:RepoDir $marker))) {
        Write-Err "$($script:RepoDir) has no $marker, so it isn't a clone of $RepoName"
        exit $ExitError
    }
}

$names = if ($Item -eq $AllItems) { @($Items.Keys) } else { @($Items.Keys | Where-Object { $_ -eq $Item }) }

if ($ShowCmd) {
    Show-Commands $names
    exit 0
}

$utf8 = New-Object System.Text.UTF8Encoding $false
$savedConsole = [Console]::OutputEncoding
$savedPipe = $OutputEncoding
try {
    try { [Console]::OutputEncoding = $utf8 } catch { }
    $OutputEncoding = $utf8
    $headCommit = Invoke-Git rev-parse HEAD
    if ($LASTEXITCODE -ne 0) {
        Write-Err "$($script:RepoDir) has no HEAD"
        exit $ExitError
    }
    foreach ($name in $names) {
        $spec = $Items[$name]
        $installed = Get-InstalledDir $spec
        if (-not $installed -or -not [IO.Directory]::Exists($installed)) {
            Write-Dim "${name}: not on this PC ($(if ($installed) { $installed } else { "no `$env:$($spec.Base)" }))"
            continue
        }
        if ($How) {
            Write-ItemStamp $name $spec $installed
        } elseif ($Check) {
            Write-InfoAlt "${name}: $installed <-> $($spec.Path) in $($script:RepoDir)"
            Test-ItemStamp $name $spec $installed $headCommit
        } elseif ($Prune) {
            Invoke-ItemPrune $name $spec $installed
        } else {
            Show-ItemStamp $name $installed
        }
    }
} finally {
    try { [Console]::OutputEncoding = $savedConsole } catch { }
    $OutputEncoding = $savedPipe
}
exit 0
