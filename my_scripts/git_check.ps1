# Lists git repos with work that isn't saved upstream yet: modified or untracked
# files, staged but uncommitted changes, stashes, commits that aren't pushed
# (also ones made on a detached HEAD) and unfinished rebases, merges etc.
# Also lists branches that are behind their upstream (or, without one, the
# branch of the same name on the remote), i.e. that have something to pull.
#
#   git_check.ps1 [-NoFetch] [-All|-Quiet] [-List] [CATEGORY|DIR...]
#
#   CATEGORY  which of the known repos to check (case insensitive, can be combined)
#               all          everything (the default without CATEGORY and DIR)
#               wow          WoW servers, cores and tools
#               term         terminals (also: terminal)
#               dots         term + the dotfiles and WindowsPowerShell repos
#               other, x     everything that's in none of the categories above
#   DIR       where to look for repos, up to 4 levels deep
#   -NoFetch, -n   don't fetch first (offline); the ahead/behind counts are then
#             as of the last fetch, and pushing to a URL (like git_push.ps1 does)
#             doesn't update them, so pushed commits can still show as not pushed
#   -All, -a  also list the clean repos, with their branch (the default)
#   -Quiet, -q     list only the repos with something to commit, push or pull
#   -Pull, -p pull the repos that are only behind without asking (also when
#             the input is redirected, e.g. from a script or an agent)
#   -List, -l only print the repos that would be checked, one per line (no
#             fetch, no checks; the skip warnings still show up)
#   -h, help  show this help
#
# Examples:
#   git_check.ps1                    check every known repo
#   git_check.ps1 wow -n             the WoW repos, without fetching first
#   git_check.ps1 -q dots            the dotfiles repos, without the clean ones
#   git_check.ps1 wow other          two categories at once
#   git_check.ps1 C:\src             every repo under C:\src, 4 levels deep
#   git_check.ps1 -q -Pull           pull what is only behind, no question
#   git_check.ps1 -l wow             only list the WoW repos
#
# Known repos that don't exist (yet) or aren't git repos are skipped with a warning.
# vmangos (Code2\C++\core) counts as clean when src/shared/Progression.h is its only
# modified file, and its line says so.
# At the end, every repo whose checked-out branch is behind and that has nothing
# else to report (no changes, stashes or commits that aren't pushed) is offered
# for a pull: they're listed, then one [y/N] question (y or yes, case
# insensitive, pulls them all). -Pull pulls them without the question.
# vmangos is offered too, its Progression.h stays modified (a pull that would
# overwrite it fails and is reported). Not asked when the input is redirected.
# Branches in $BEHIND_IGNORED (gfx-dll-backend and trimmed-bevy in benilla,
# benilla-gfx and benilla-trimmed, plus main in the latter two) aren't reported
# as behind their remote unless they are checked out.
# A fetch that takes longer than $env:GIT_CHECK_TIMEOUT seconds (default 60) is
# stopped and warned about.
# Exits with 1 if any repo has something to commit, push or pull, and with 2 on
# an unknown option, category or directory.

param(
    [Alias('n')]
    [switch]$NoFetch,
    [Alias('a')]
    [switch]$All,
    [Alias('q')]
    [switch]$Quiet,
    # -Pull / -p; not $Pull, which the script uses (case-insensitively) for each branch's pull
    [Alias('Pull', 'p')]
    [switch]$AutoPull,
    # only print the repos (-List / -l)
    [Alias('l')]
    [switch]$List,
    [Alias('h')]
    [switch]$Help,
    # categories and/or directories; unknown -options end up here as well
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Targets
)

function Write-Ok   ([string]$m) { Write-Host $m -ForegroundColor Green }
function Write-Err  ([string]$m) { Write-Host $m -ForegroundColor Red }
function Write-Warn ([string]$m) { Write-Host "[warn] $m" -ForegroundColor DarkYellow }
function Write-Dim  ([string]$m) { Write-Host $m -ForegroundColor DarkGray }

# The comment block at the top of this file, up to the first empty line
function Show-Usage {
    foreach ($line in Get-Content -LiteralPath $PSCommandPath) {
        if ($line -notmatch '^#') { break }
        Write-Host ($line -replace '^# ?', '')
    }
}

$DefaultFetchTimeout = 60
$MaxRepoDepth        = 4
$ExitUsage           = 2

$fetchTimeout = $DefaultFetchTimeout
if ($env:GIT_CHECK_TIMEOUT) { $fetchTimeout = [int]$env:GIT_CHECK_TIMEOUT }
$codeRootDir   = if ($env:code_root_dir) { $env:code_root_dir } else { $HOME }
$myNotesPath   = if ($env:my_notes_path) { $env:my_notes_path } else { Join-Path $HOME 'Documents\my_notes' }
$psProfilePath = if ($env:ps_profile_path) { $env:ps_profile_path } else { Split-Path $PSScriptRoot -Parent }

$TERM_REPOS = @(
    (Join-Path $codeRootDir 'Code2\Rust\wezterm')
    (Join-Path $codeRootDir 'Code2\C\WecTerm')
)
# 'dots' is these plus TERM_REPOS
$DOTS_REPOS = @(
    (Join-Path $codeRootDir 'Code2\General\dotfiles')
    $psProfilePath
)
$WOW_REPOS = @(
    (Join-Path $codeRootDir 'Code2\Wow\tools\my_wow')
    (Join-Path $codeRootDir 'Code2\Rust\azerothcore-wotlk-rs')
    (Join-Path $codeRootDir 'Code2\Rust\mangos-tbc-rs')
    (Join-Path $codeRootDir 'Code2\Rust\mangos-classic-rs')
    (Join-Path $codeRootDir 'Code2\Rust\trinitycore-rs')
    (Join-Path $codeRootDir 'Code2\Rust\vmangos-rs')
    (Join-Path $codeRootDir 'Code2\Rust\mangos-zero-rs')
    (Join-Path $codeRootDir 'Code2\C#\mangos-tbc-cs')
    (Join-Path $codeRootDir 'Code2\C#\mangos-classic-cs')
    (Join-Path $codeRootDir 'Code2\C#\trinitycore-cs')
    (Join-Path $codeRootDir 'Code2\C#\vmangos_cs')
    (Join-Path $codeRootDir 'Code2\C#\azerothcore-wotlk-cs')
    (Join-Path $codeRootDir 'Code2\C++\AzerothCore-wotlk-with-NPCBots')
    (Join-Path $codeRootDir 'Code2\C++\TrinityCore-3.3.5-with-NPCBots')
    (Join-Path $codeRootDir 'Code2\C++\mangos-tbc')
    (Join-Path $codeRootDir 'Code2\C++\mangos-tbc\src\modules\PlayerBots')
    (Join-Path $codeRootDir 'Code2\C++\mangos-classic')
    (Join-Path $codeRootDir 'Code2\C++\mangos-classic\src\modules\PlayerBots')
    (Join-Path $codeRootDir 'Code2\C++\server')
    (Join-Path $codeRootDir 'Code2\C++\core')
    (Join-Path $codeRootDir 'Code2\C++\azerothcore-wotlk')
    (Join-Path $codeRootDir 'Code2\C++\azerothcore-wotlk-playerbots')
    (Join-Path $codeRootDir 'Code2\C++\azerothcore-wotlk-playerbots\modules\mod-playerbots')
    (Join-Path $codeRootDir 'Code2\Wow\tools\benilla')
    (Join-Path $codeRootDir 'Code2\Wow\tools\benilla-gfx')
    (Join-Path $codeRootDir 'Code2\Wow\tools\benilla-trimmed')
    (Join-Path $codeRootDir 'Code2\Wow\tools\cenilla')
    (Join-Path $codeRootDir 'Code2\C#\mangos-zero-cs')
    (Join-Path $codeRootDir 'Code2\C++\mangoszero_database')
    (Join-Path $codeRootDir 'Code2\C++\classic-db')
    (Join-Path $codeRootDir 'Code2\C++\tbc-db')
    (Join-Path $codeRootDir 'Code2\Wow\tools\my_wow_docs')
    (Join-Path $codeRootDir 'Code2\Wow\tools\WebWoWViewer')
    (Join-Path $codeRootDir 'Code2\Wow\tools\WebWowViewerCpp')
    (Join-Path $codeRootDir 'Code2\Wow\tools\WoW-Spell-Editor')
    (Join-Path $codeRootDir 'Code2\Wow\tools\wowmapview')
    (Join-Path $codeRootDir 'Code2\Wow\tools\wowmapviewer')
    (Join-Path $codeRootDir 'Code2\Wow\tools\wowser')
    (Join-Path $codeRootDir 'Code2\C#\WowBot')
    (Join-Path $codeRootDir 'Code2\C#\BloogBot')
    (Join-Path $codeRootDir 'Code2\C#\AmeisenBotX')
    (Join-Path $codeRootDir 'Code2\Go\wotlk-sim')
    (Join-Path $codeRootDir 'Code2\Wow\lua\azerothcore_lua_scripts')
    (Join-Path $codeRootDir 'Code2\Wow\addons\wow_addons')
)
# vmangos has this file modified locally; when it's the only modified file the repo counts as clean
$VMANGOS_REPO       = Join-Path $codeRootDir 'Code2\C++\core'
$VMANGOS_LOCAL_FILE = 'src/shared/Progression.h'
# Side branches that are left behind their remote on purpose: not reported as behind unless checked out
$BENILLA_SIDE_BRANCHES = @('gfx-dll-backend', 'trimmed-bevy')
# benilla-gfx and benilla-trimmed never check out main, it's followed in benilla
$BENILLA_COPY_SIDE_BRANCHES = $BENILLA_SIDE_BRANCHES + @('main')
$BEHIND_IGNORED = @{
    (Join-Path $codeRootDir 'Code2\Wow\tools\benilla')         = $BENILLA_SIDE_BRANCHES
    (Join-Path $codeRootDir 'Code2\Wow\tools\benilla-gfx')     = $BENILLA_COPY_SIDE_BRANCHES
    (Join-Path $codeRootDir 'Code2\Wow\tools\benilla-trimmed') = $BENILLA_COPY_SIDE_BRANCHES
}
# 'other' is these plus the repos in OTHER_DIRS that are in no other category
$OTHER_REPOS = @(
    (Join-Path $codeRootDir 'Code2\General\utils')
    (Join-Path $codeRootDir 'Code2\C#\my_cs')
    (Join-Path $codeRootDir 'Code2\C#\my_csharp')
    (Join-Path $codeRootDir 'Code2\Python\my_py')
    (Join-Path $codeRootDir 'Code2\Rust\my_rust')
    (Join-Path $codeRootDir 'Code2\General\gfx')
    (Join-Path $codeRootDir 'Code2\General\anim')
    (Join-Path $codeRootDir 'Code2\C++\space')
    (Join-Path $codeRootDir 'Code2\C++\my_cplusplus')
    (Join-Path $codeRootDir 'Code2\Python\wander_nodes_util')
    (Join-Path $codeRootDir 'Code2\C++\stk-code')
    (Join-Path $codeRootDir 'Code2\Sql\my_sql')
    (Join-Path $codeRootDir 'Code2\C\ioq3')
    (Join-Path $codeRootDir 'Code2\Rust\ioq3-rs')
    (Join-Path $codeRootDir 'Code2\Rust\openjk-rs')
    (Join-Path $codeRootDir 'Code2\Rust\rim')
    (Join-Path $codeRootDir 'Code2\Javascript\my_ts')
    (Join-Path $codeRootDir 'Code2\Javascript\my_js')
    (Join-Path $codeRootDir 'Code2\C\my_c')
    (Join-Path $codeRootDir 'Code2\C\d2x')
    (Join-Path $codeRootDir 'Code2\C\neovim')
    (Join-Path $codeRootDir 'Code2\Java\my_java')
    (Join-Path $codeRootDir 'Code2\C++\KeyCastOW')
    (Join-Path $codeRootDir 'Code2\C++\OpenJK')
    (Join-Path $codeRootDir 'Code2\Go\my_go')
    (Join-Path $codeRootDir 'Code2\Go\OpenDiablo2')
    (Join-Path $codeRootDir 'Code2\Lua\my_lua')
    (Join-Path $codeRootDir 'Code\ml\llama2.c')
    (Join-Path $codeRootDir 'Code\ml\llama3.2.c')
    $myNotesPath
)
# git_check.sh scans ~/.config here; nothing to scan on Windows
$OTHER_DIRS = @()

$fetch   = -not $NoFetch
# list the clean repos too (-All), -Quiet turns it off
$showAll = -not $Quiet
$want    = @{}
$dirs    = New-Object System.Collections.Generic.List[String]

if ($Help) { Show-Usage; exit 0 }

foreach ($arg in $Targets) {
    switch ($arg.ToLower()) {
        { $_ -in 'help', '--help' } { Show-Usage; exit 0 }
        '--list'   { $List = $true; break }
        'all'      { $want['term'] = 1; $want['dots'] = 1; $want['wow'] = 1; $want['other'] = 1; break }
        { $_ -in 'wow', 'dots', 'other' } { $want[$_] = 1; break }
        { $_ -in 'term', 'terminal' } { $want['term'] = 1; break }
        'x'        { $want['other'] = 1; break }
        { $_.StartsWith('-') } {
            # combined single-letter options like -na, as in git_check.sh
            foreach ($opt in $arg.Substring(1).ToCharArray()) {
                switch ($opt) {
                    'n' { $fetch = $false }
                    'a' { $showAll = $true }
                    'q' { $showAll = $false }
                    'p' { $AutoPull = $true }
                    'l' { $List = $true }
                    'h' { Show-Usage; exit 0 }
                    default {
                        Write-Host "unknown option: $arg`n"
                        Show-Usage
                        exit $ExitUsage
                    }
                }
            }
            break
        }
        default {
            # absolute, so a repo reached through a relative path isn't listed twice
            $dir = Resolve-Path -LiteralPath $arg -ErrorAction SilentlyContinue
            if (-not $dir -or -not (Test-Path -LiteralPath $dir -PathType Container)) {
                Write-Host "unknown category or directory: $arg (see -h)"
                exit $ExitUsage
            }
            $dirs.Add($dir.ProviderPath)
        }
    }
}
if ($want.Count -eq 0 -and $dirs.Count -eq 0) {
    $want['term'] = 1; $want['dots'] = 1; $want['wow'] = 1; $want['other'] = 1
}
if ($want['dots']) { $want['term'] = 1 }

# Never hang on a username/password prompt, fail instead
$env:GIT_TERMINAL_PROMPT = '0'

$homePattern = '^' + [regex]::Escape($HOME.TrimEnd('\'))
function Get-ShortName([string]$Path) { return $Path -replace $homePattern, '~' }

# Prints the repos in the dir, up to 4 levels deep (so their .git up to 5)
function Find-Repos {
    param([string]$Dir, [int]$Depth = 0)
    if (Test-Path -LiteralPath (Join-Path $Dir '.git')) { $Dir }
    if ($Depth -ge $MaxRepoDepth) { return }
    foreach ($sub in Get-ChildItem -LiteralPath $Dir -Directory -Force -ErrorAction SilentlyContinue) {
        # .git holds no repos, and links could loop
        if ($sub.Name -eq '.git' -or ($sub.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        Find-Repos $sub.FullName ($Depth + 1)
    }
}

function Find-ReposSorted([string]$Dir) {
    $found = @(Find-Repos $Dir)
    [Array]::Sort($found, [StringComparer]::Ordinal)
    return $found
}

$repos = New-Object System.Collections.Generic.List[String]
$seen  = @{}
function Add-Repo([string]$Repo) {
    $Repo = $Repo.TrimEnd('\', '/')
    if ($seen.ContainsKey($Repo)) { return }
    $seen[$Repo] = 1
    if (-not (Test-Path -LiteralPath $Repo -PathType Container)) {
        Write-Warn "$(Get-ShortName $Repo) doesn't exist, skipping"
    } elseif (-not (Test-Path -LiteralPath (Join-Path $Repo '.git'))) {
        Write-Warn "$(Get-ShortName $Repo) is not a git repo, skipping"
    } else {
        $repos.Add($Repo)
    }
}

foreach ($dir in $dirs) {
    foreach ($repo in Find-ReposSorted $dir) { Add-Repo $repo }
}
if ($want['term']) { foreach ($repo in $TERM_REPOS) { Add-Repo $repo } }
if ($want['dots']) { foreach ($repo in $DOTS_REPOS) { Add-Repo $repo } }
if ($want['wow'])  { foreach ($repo in $WOW_REPOS)  { Add-Repo $repo } }
if ($want['other']) {
    foreach ($repo in $OTHER_REPOS) { Add-Repo $repo }
    # repos of the other categories found in OTHER_DIRS aren't 'other', so mark them as seen
    foreach ($repo in ($TERM_REPOS + $DOTS_REPOS + $WOW_REPOS)) { $seen[$repo.TrimEnd('\', '/')] = 1 }
    foreach ($dir in $OTHER_DIRS) {
        foreach ($repo in Find-ReposSorted $dir) { Add-Repo $repo }
    }
}

if ($List) {
    $repos
    exit 0
}

# One colored line of a repo's report; behind lines say so, and the one of the
# checked-out branch also carries what to pull (the remote and git pull's args)
function New-Line([string]$Text, [string]$Color, [switch]$Behind, $Pull = $null) {
    return [PSCustomObject]@{ Text = $Text; Color = $Color; Behind = [bool]$Behind; Pull = $Pull }
}

# "<ahead>\t<behind>" from git rev-list --left-right --count, as two ints
function Get-AheadBehind([string]$Repo, [string]$Left, [string]$Right) {
    $counts = (git -C $Repo rev-list --left-right --count "$Left...$Right") -split '\s+'
    return @([int]$counts[0], [int]$counts[1])
}

# True if the repo is vmangos and $VMANGOS_LOCAL_FILE is its only modified (not staged) file
function Test-OnlyVmangosLocalFile([string]$Repo) {
    $fullRepo    = [IO.Path]::GetFullPath($Repo).TrimEnd('\')
    $fullVmangos = [IO.Path]::GetFullPath($VMANGOS_REPO).TrimEnd('\')
    if ($fullRepo -ne $fullVmangos) { return $false }
    $modified = @(git -C $Repo diff --name-only 2>$null)
    return $modified.Count -eq 1 -and $modified[0] -eq $VMANGOS_LOCAL_FILE
}

# The branches of the repo in $BEHIND_IGNORED, nothing if it has none
function Get-BehindIgnored([string]$Repo) {
    $fullRepo = [IO.Path]::GetFullPath($Repo).TrimEnd('\')
    foreach ($key in $BEHIND_IGNORED.Keys) {
        if ([IO.Path]::GetFullPath($key).TrimEnd('\') -eq $fullRepo) { return $BEHIND_IGNORED[$key] }
    }
}

# Returns one line per problem in the repo, nothing if it is clean
function Get-RepoReport([string]$Repo) {
    $out = New-Object System.Collections.Generic.List[Object]

    # 2>$null: git's "LF will be replaced by CRLF" warnings would show up as errors
    $n = @(git -C $Repo diff --name-only 2>$null).Count
    if ($n -gt 0 -and -not (Test-OnlyVmangosLocalFile $Repo)) {
        $out.Add((New-Line "$n modified file(s) not staged" DarkYellow))
    }
    $n = @(git -C $Repo ls-files --others --exclude-standard).Count
    if ($n -gt 0) { $out.Add((New-Line "$n untracked file(s)" DarkYellow)) }
    $n = @(git -C $Repo diff --cached --name-only 2>$null).Count
    if ($n -gt 0) { $out.Add((New-Line "$n staged file(s) not committed" DarkYellow)) }
    $n = @(git -C $Repo stash list).Count
    if ($n -gt 0) { $out.Add((New-Line "$n stash(es)" DarkYellow)) }
    $gitDir = git -C $Repo rev-parse --absolute-git-dir
    $inProgress = @(
        @('rebase-merge', 'rebase'), @('rebase-apply', 'rebase/am'), @('MERGE_HEAD', 'merge'),
        @('CHERRY_PICK_HEAD', 'cherry-pick'), @('REVERT_HEAD', 'revert'), @('BISECT_LOG', 'bisect')
    )
    foreach ($op in $inProgress) {
        if (Test-Path -LiteralPath (Join-Path $gitDir $op[0])) { $out.Add((New-Line "$($op[1]) in progress" DarkYellow)) }
    }

    $remotes = @(git -C $Repo remote)
    if ($remotes.Count -eq 0) {
        $out.Add((New-Line "no remote, nothing is pushed anywhere" Red))
    } else {
        $behindIgnored = @(Get-BehindIgnored $Repo)
        $current = git -C $Repo symbolic-ref -q --short HEAD 2>$null
        $refs = @(git -C $Repo for-each-ref refs/heads --format='%(refname:short)%09%(upstream)%09%(upstream:short)')
        foreach ($line in $refs) {
            $branch, $upstreamRef, $upstream = $line -split "`t"
            $branchRef = "refs/heads/$branch"
            $behind = 0
            $hasUpstream = $false
            if ($upstream) {
                git -C $Repo rev-parse -q --verify $upstreamRef 2>$null | Out-Null
                $hasUpstream = ($LASTEXITCODE -eq 0)
            }
            if ($hasUpstream) {
                $ahead, $behind = Get-AheadBehind $Repo $branchRef $upstreamRef
                if ($upstreamRef -like 'refs/remotes/*') {
                    if ($ahead -gt 0) { $out.Add((New-Line "${branch}: $ahead commit(s) not pushed to $upstream" Red)) }
                } else {
                    # tracks a local branch, so being ahead of it says nothing about the remotes
                    $ahead = [int](git -C $Repo rev-list --count $branchRef --not --remotes)
                    if ($ahead -gt 0) { $out.Add((New-Line "${branch}: $ahead commit(s) not on any remote (tracks local $upstream)" Red)) }
                }
            } else {
                # no upstream: commits that aren't on any remote branch
                $ahead = [int](git -C $Repo rev-list --count $branchRef --not --remotes)
                if ($ahead -gt 0) { $out.Add((New-Line "${branch}: $ahead commit(s) not on any remote (no upstream)" Red)) }
                # and whether the branch of the same name on the remote (origin first) has moved on
                $upstream = ''
                foreach ($remote in (@('origin') + $remotes)) {
                    git -C $Repo rev-parse -q --verify "refs/remotes/$remote/$branch" 2>$null | Out-Null
                    if ($LASTEXITCODE -eq 0) {
                        $upstream = "$remote/$branch"
                        $behind = [int](git -C $Repo rev-list --count "$branchRef..refs/remotes/$upstream")
                        break
                    }
                }
            }
            if ($branch -in $behindIgnored -and $branch -ne $current) { $behind = 0 }
            if ($behind -gt 0) {
                $pull = $null
                if ($branch -eq $current) {
                    # with an upstream a plain git pull, else the branch of the same name on the remote
                    if ($hasUpstream) {
                        $pull = [PSCustomObject]@{ Remote = (git -C $Repo config "branch.$branch.remote"); Args = @() }
                    } else {
                        $pull = [PSCustomObject]@{ Remote = $remote; Args = @($remote, $branch) }
                    }
                }
                $out.Add((New-Line "${branch}: $behind commit(s) behind $upstream" Magenta -Behind -Pull $pull))
            }
        }
        # commits made on a detached HEAD are on no branch, so the loop above misses them
        git -C $Repo symbolic-ref -q HEAD 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) {
            $ahead = [int](git -C $Repo rev-list --count HEAD --not --branches --remotes)
            if ($ahead -gt 0) { $out.Add((New-Line "detached HEAD: $ahead commit(s) on no branch or remote" Red)) }
        }
    }

    return $out
}

# The name of the env var holding the token for a GitHub remote URL, nothing
# if there isn't one (same mapping as git_push.ps1)
function Get-TokenVar([string]$Url) {
    if ($Url -notmatch 'github\.com[:/]([^/]+)/([^/]+)$') { return $null }
    if (($Matches[2] -replace '\.git$', '') -eq 'my_notes') { return 'GITHUB_TOKEN' }
    switch ($Matches[1]) {
        { $_ -in 'ornfelt', 'sveawebpay', 'rewow' } { return 'GITHUB_TOKEN' }
        'archornf' { return 'ALT_GITHUB_TOKEN' }
    }
    return $null
}

# One argument for a Win32 command line: quoted, with inner quotes escaped
function ConvertTo-CommandLineArg([string]$Arg) {
    return '"' + (($Arg -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"'
}

$gitExe = (Get-Command git).Source

# The -c option giving git the owner's token for a private GitHub remote of the
# repo, through a credential helper that reads it from the environment so it
# doesn't show up in the process list; nothing if the remote has no token
function Get-CredentialArgs([string]$Repo, [string]$Remote) {
    $var = Get-TokenVar (git -C $Repo remote get-url $Remote 2>$null)
    if ($var -and [System.Environment]::GetEnvironmentVariable($var)) {
        return @('-c', "credential.https://github.com.helper=!f() { echo username=x-access-token; echo `"password=`$$var`"; }; f")
    }
}

# Starts fetching one remote of the repo in the background, never prompting for
# credentials (private GitHub repos get the owner's token)
function Start-Fetch([string]$Repo, [string]$Remote) {
    $gitArgs = @('-C', $Repo) + @(Get-CredentialArgs $Repo $Remote) + @('fetch', '--quiet', $Remote)

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName               = $gitExe
    $psi.Arguments              = ($gitArgs | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' '
    $psi.UseShellExecute        = $false
    $psi.CreateNoWindow         = $true
    $psi.RedirectStandardInput  = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    $process = [System.Diagnostics.Process]::Start($psi)
    # drain both streams so a chatty git can't block on a full pipe
    $process.BeginOutputReadLine()
    $process.BeginErrorReadLine()
    $process.StandardInput.Close()
    return $process
}

# Pulls the repo in the foreground, with git's output shown as is (the token
# like Start-Fetch); returns git's exit code
function Invoke-Pull([string]$Repo, $Pull) {
    $gitArgs = @('-C', $Repo) + @(Get-CredentialArgs $Repo $Pull.Remote) + @('pull') + @($Pull.Args)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName        = $gitExe
    $psi.Arguments       = ($gitArgs | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' '
    $psi.UseShellExecute = $false
    $process = [System.Diagnostics.Process]::Start($psi)
    $process.WaitForExit()
    $exitCode = $process.ExitCode
    $process.Dispose()
    return $exitCode
}

# Fetch all repos in parallel (the remotes of one repo one after the other, as
# they share its refs), so the ahead/behind counts match the remotes
if ($fetch) {
    $PollIntervalMs = 200
    $jobs = foreach ($repo in $repos) {
        [PSCustomObject]@{
            Repo     = $repo
            Remotes  = New-Object System.Collections.Generic.Queue[String] (,[string[]]@(git -C $repo remote))
            Process  = $null
            Started  = $null
            Failed   = $false
            TimedOut = $false
        }
    }
    do {
        $running = 0
        foreach ($job in $jobs) {
            if ($job.Process) {
                if ($job.Process.HasExited) {
                    if ($job.Process.ExitCode -ne 0) { $job.Failed = $true }
                    $job.Process.Dispose()
                    $job.Process = $null
                } elseif (((Get-Date) - $job.Started).TotalSeconds -gt $fetchTimeout) {
                    # git spawns helpers (git-remote-https), so stop the whole tree
                    taskkill /PID $job.Process.Id /T /F 2>$null | Out-Null
                    $job.Process.WaitForExit()
                    $job.Process.Dispose()
                    $job.Process = $null
                    $job.TimedOut = $true
                    $job.Failed = $true
                }
            }
            if (-not $job.Process -and $job.Remotes.Count -gt 0) {
                $job.Process = Start-Fetch $job.Repo $job.Remotes.Dequeue()
                $job.Started = Get-Date
            }
            if ($job.Process) { $running++ }
        }
        if ($running -gt 0) { Start-Sleep -Milliseconds $PollIntervalMs }
    } while ($running -gt 0)
    foreach ($job in $jobs) {
        if ($job.TimedOut) {
            Write-Warn "fetch timed out after ${fetchTimeout}s for $(Get-ShortName $job.Repo)"
        } elseif ($job.Failed) {
            Write-Warn "fetch failed for $(Get-ShortName $job.Repo)"
        }
    }
}

$dirty = 0
$total = 0
# the repos that are only behind, offered for a pull at the end
$pullable = New-Object System.Collections.Generic.List[Object]
foreach ($repo in $repos) {
    $total++
    # @(): a one-line report comes back as a lone object, whose .Count is $null in PowerShell 5.1
    $report = @(Get-RepoReport $repo)
    $name = Get-ShortName $repo
    if ($report.Count -gt 0) {
        $dirty++
        $branch = git -C $repo rev-parse --abbrev-ref HEAD 2>$null
        Write-Host $name -ForegroundColor Blue -NoNewline
        Write-Host " ($branch)" -ForegroundColor DarkGray
        foreach ($line in $report) {
            Write-Host "    $($line.Text)" -ForegroundColor $line.Color
        }
        if (Test-OnlyVmangosLocalFile $repo) {
            Write-Dim "    only $VMANGOS_LOCAL_FILE modified, expected for vmangos (not counted)"
        }
        $pullLine = $report | Where-Object { $_.Pull } | Select-Object -First 1
        if ($pullLine -and @($report | Where-Object { $_.Behind }).Count -eq $report.Count) {
            $text = $pullLine.Text
            if (Test-OnlyVmangosLocalFile $repo) { $text += ", $VMANGOS_LOCAL_FILE stays modified" }
            $pullable.Add([PSCustomObject]@{ Repo = $repo; Name = $name; Text = $text; Pull = $pullLine.Pull })
        }
    } elseif ($showAll) {
        $branch = git -C $repo rev-parse --abbrev-ref HEAD 2>$null
        Write-Host $name -ForegroundColor Blue -NoNewline
        Write-Host " ($branch)" -ForegroundColor DarkGray -NoNewline
        if (Test-OnlyVmangosLocalFile $repo) {
            Write-Host " ok, in sync" -ForegroundColor Green -NoNewline
            Write-Dim " (only $VMANGOS_LOCAL_FILE modified, expected for vmangos)"
        } else {
            Write-Host " ok, clean and in sync" -ForegroundColor Green
        }
    }
}

if ($total -eq 0) {
    Write-Host "No git repos found." -ForegroundColor DarkYellow
} elseif ($dirty -eq 0) {
    Write-Ok "All $total repo(s) are clean and in sync."
} else {
    Write-Host
    Write-Host "$dirty of $total repo(s) have changes to commit, push or pull." -ForegroundColor DarkYellow
    if (-not $fetch) { Write-Dim "Not fetched (-n), ahead/behind counts are as of the last fetch." }
    # offer the repos that are only behind for a pull, one question for all of them
    if ($pullable.Count -gt 0 -and ($AutoPull -or -not [Console]::IsInputRedirected)) {
        Write-Host
        Write-Host "$($pullable.Count) repo(s) only behind their remote, with nothing to commit or push:" -ForegroundColor Cyan
        foreach ($p in $pullable) {
            Write-Host "    $($p.Name)" -ForegroundColor Blue -NoNewline
            Write-Dim " ($($p.Text))"
        }
        $answer = if ($AutoPull) { 'y' } else { (Read-Host "Pull them? [y/N]").Trim().ToLower() }
        if ($answer -ne 'y' -and $answer -ne 'yes') {
            Write-Dim "Not pulled."
            exit 1
        }
        $pulled = 0
        $failed = 0
        foreach ($p in $pullable) {
            Write-Host $p.Name -ForegroundColor Blue
            if ((Invoke-Pull $p.Repo $p.Pull) -eq 0) {
                Write-Ok "    pulled"
                $pulled++
            } else {
                Write-Err "    pull failed for $($p.Name)"
                $failed++
            }
        }
        Write-Host
        Write-Host "Pulled $pulled of $($pullable.Count) repo(s)" -ForegroundColor Cyan -NoNewline
        if ($failed -gt 0) { Write-Err ", $failed failed." } else { Write-Host "." -ForegroundColor Cyan }
        if ($pulled -eq $dirty) { Write-Ok "All $total repo(s) are now clean and in sync."; exit 0 }
    }
    exit 1
}
