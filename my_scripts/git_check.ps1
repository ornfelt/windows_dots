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
#               dots         term + the dotfiles, dots and WindowsPowerShell repos
#                            (the latter is $env:ps_profile_path, skipped when not set)
#               other, x     everything that's in none of the categories above
#   DIR       where to look for repos, up to 4 levels deep
#   -NoFetch, -n   don't fetch first (offline); the ahead/behind counts are then
#             as of the last fetch, and pushing to a URL (like git_push.ps1 does)
#             doesn't update them, so pushed commits can still show as not pushed
#   -All, -a  also list the clean repos, with their branch (the default)
#   -Quiet, -q     list only the repos with something to commit, push or pull
#   -Pull, -p pull the repos that are only behind without asking (also when
#             the input is redirected, e.g. from a script or an agent); merged
#             branches are then not offered for deletion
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
# vmangos (dev\cpp\core) counts as clean when src/shared/Progression.h is its only
# modified file, and its line says so.
# At the end, every repo that has branches behind and nothing else to report (no
# changes, stashes or commits that aren't pushed) is offered for a pull: they're
# listed, then one [y/N] question (y or yes, case insensitive, pulls them all).
# -Pull pulls them without the question. A branch that isn't checked out (gfx in
# ioq3-rs while main is, or the other way round) is fast-forwarded to its remote
# branch, unless it has commits of its own or is checked out in another worktree.
# vmangos is offered too, its Progression.h stays modified (a pull that would
# overwrite it fails and is reported). Not asked when the input is redirected.
# Branches in $BEHIND_IGNORED (gfx-dll-backend and trimmed-bevy in benilla,
# benilla-gfx and benilla-trimmed, plus main in the latter two) aren't reported
# as behind their remote unless they are checked out. The same goes for net9-port
# in BloogBot and main in BloogBot_net9 (one branch per clone), and for master and
# main in the AzerothCore and TrinityCore NPCBots forks (npcbots_3.3.5 is used).
# Branches matching $PR_BRANCHES (fix/* and fix-*, in every repo: pull requests,
# pushed to my fork and often tracking upstream/master) aren't reported as
# behind or ahead of their upstream unless they are checked out; commits of
# theirs that are on no remote still are.
# Merged branches ($PR_BRANCHES too) are offered for deletion before the pull, one
# [y/N] question each. Merged: the default branch of a remote (origin/master,
# upstream/master) has all their changes, also cherry-picked or squashed. Never
# offered: master and main, whatever the default branch is, a branch with an open
# pull request from or into it (deleting it on the remote would close that; asked
# from GitHub, so only for repos with a token), one that is checked out, a default
# branch and those in $BEHIND_IGNORED. $DELETE_BRANCHES sets whether the local
# branch, the one on origin or both are deleted. Not asked with -NoFetch or -Pull,
# or when the input is redirected.
# A fetch that takes longer than $env:GIT_CHECK_TIMEOUT seconds (default 60) is
# stopped and warned about.
# Worktrees of one repo (benilla-trimmed is one of benilla's) share its refs, so
# they're fetched once, through the first of them.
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
$psProfilePath = $env:ps_profile_path

$TERM_REPOS = @(
    (Join-Path $codeRootDir 'dev\rs\wezterm')
    (Join-Path $codeRootDir 'dev\c\WecTerm')
)
# 'dots' is these plus TERM_REPOS
$DOTS_REPOS = @(
    (Join-Path $codeRootDir 'dev\x\dotfiles')
    (Join-Path $codeRootDir 'dev\x\dots')
)
# the WindowsPowerShell repo, only when ps_profile_path is set
if ($psProfilePath) { $DOTS_REPOS += $psProfilePath }
$WOW_REPOS = @(
    (Join-Path $codeRootDir 'dev\wow\my_wow')
    (Join-Path $codeRootDir 'dev\rs\azerothcore-wotlk-rs')
    (Join-Path $codeRootDir 'dev\rs\mangos-tbc-rs')
    (Join-Path $codeRootDir 'dev\rs\mangos-classic-rs')
    (Join-Path $codeRootDir 'dev\rs\trinitycore-rs')
    (Join-Path $codeRootDir 'dev\rs\vmangos-rs')
    (Join-Path $codeRootDir 'dev\rs\mangos-zero-rs')
    (Join-Path $codeRootDir 'dev\cs\mangos-tbc-cs')
    (Join-Path $codeRootDir 'dev\cs\mangos-classic-cs')
    (Join-Path $codeRootDir 'dev\go\mangos-classic-go')
    (Join-Path $codeRootDir 'dev\go\mangos-tbc-go')
    (Join-Path $codeRootDir 'dev\go\vmangos-go')
    (Join-Path $codeRootDir 'dev\cs\trinitycore-cs')
    (Join-Path $codeRootDir 'dev\cs\vmangos_cs')
    (Join-Path $codeRootDir 'dev\cs\azerothcore-wotlk-cs')
    (Join-Path $codeRootDir 'dev\cpp\AzerothCore-wotlk-with-NPCBots')
    (Join-Path $codeRootDir 'dev\cpp\TrinityCore-3.3.5-with-NPCBots')
    (Join-Path $codeRootDir 'dev\cpp\mangos-tbc')
    (Join-Path $codeRootDir 'dev\cpp\mangos-tbc\src\modules\PlayerBots')
    (Join-Path $codeRootDir 'dev\cpp\mangos-classic')
    (Join-Path $codeRootDir 'dev\cpp\mangos-classic\src\modules\PlayerBots')
    (Join-Path $codeRootDir 'dev\cpp\server')
    (Join-Path $codeRootDir 'dev\cpp\core')
    (Join-Path $codeRootDir 'dev\cpp\azerothcore-wotlk')
    (Join-Path $codeRootDir 'dev\cpp\azerothcore-wotlk-playerbots')
    (Join-Path $codeRootDir 'dev\cpp\azerothcore-wotlk-playerbots\modules\mod-playerbots')
    (Join-Path $codeRootDir 'dev\wow\benilla')
    (Join-Path $codeRootDir 'dev\wow\benilla-gfx')
    (Join-Path $codeRootDir 'dev\wow\benilla-trimmed')
    (Join-Path $codeRootDir 'dev\wow\cenilla')
    (Join-Path $codeRootDir 'dev\cs\mangos-zero-cs')
    (Join-Path $codeRootDir 'dev\cpp\mangoszero_database')
    (Join-Path $codeRootDir 'dev\cpp\classic-db')
    (Join-Path $codeRootDir 'dev\cpp\tbc-db')
    (Join-Path $codeRootDir 'dev\wow\my_wow_docs')
    (Join-Path $codeRootDir 'dev\wow\WebWoWViewer')
    (Join-Path $codeRootDir 'dev\wow\WebWowViewerCpp')
    (Join-Path $codeRootDir 'dev\wow\WoW-Spell-Editor')
    (Join-Path $codeRootDir 'dev\wow\wowmapview')
    (Join-Path $codeRootDir 'dev\wow\wowmapviewer')
    (Join-Path $codeRootDir 'dev\wow\wowser')
    (Join-Path $codeRootDir 'dev\cs\WowBot')
    (Join-Path $codeRootDir 'dev\cs\BloogBot')
    (Join-Path $codeRootDir 'dev\cs\BloogBot_net9')
    (Join-Path $codeRootDir 'dev\cs\AmeisenBotX')
    (Join-Path $codeRootDir 'dev\go\wotlk-sim')
    (Join-Path $codeRootDir 'dev\wow\azerothcore_lua_scripts')
    (Join-Path $codeRootDir 'dev\wow\wow_addons')
)
# vmangos has this file modified locally; when it's the only modified file the repo counts as clean
$VMANGOS_REPO       = Join-Path $codeRootDir 'dev\cpp\core'
$VMANGOS_LOCAL_FILE = 'src/shared/Progression.h'
# Never offered for deletion, in any repo, also when another branch is the default one
$MAIN_BRANCHES = @('master', 'main')
# Side branches that are left behind their remote on purpose: not reported as behind unless checked out
$BENILLA_SIDE_BRANCHES = @('gfx-dll-backend', 'trimmed-bevy')
# benilla-gfx and benilla-trimmed never check out main, it's followed in benilla
$BENILLA_COPY_SIDE_BRANCHES = $BENILLA_SIDE_BRANCHES + @('main')
$BEHIND_IGNORED = @{
    (Join-Path $codeRootDir 'dev\wow\benilla')         = $BENILLA_SIDE_BRANCHES
    (Join-Path $codeRootDir 'dev\wow\benilla-gfx')     = $BENILLA_COPY_SIDE_BRANCHES
    (Join-Path $codeRootDir 'dev\wow\benilla-trimmed') = $BENILLA_COPY_SIDE_BRANCHES
    (Join-Path $codeRootDir 'dev\cs\BloogBot')         = @('net9-port')
    (Join-Path $codeRootDir 'dev\cs\BloogBot_net9')    = @('main')
    (Join-Path $codeRootDir 'dev\cpp\AzerothCore-wotlk-with-NPCBots') = $MAIN_BRANCHES
    (Join-Path $codeRootDir 'dev\cpp\TrinityCore-3.3.5-with-NPCBots') = $MAIN_BRANCHES
}
# Pull request branches (-like patterns), in every repo: pushed to my fork, they track the upstream they're meant for
# and stay ahead of / behind it until merged; not reported against it unless checked out
$PR_BRANCHES = @('fix/*', 'fix-*')
# What a yes to the question about a merged branch deletes, a bitmask: $DELETE_LOCAL the local branch, $DELETE_REMOTE
# the one on $DELETE_FROM, both with -bor; 0 asks about none
$DELETE_LOCAL    = 1
$DELETE_REMOTE   = 2
$DELETE_BRANCHES = $DELETE_LOCAL -bor $DELETE_REMOTE
$DELETE_FROM     = 'origin'
# 'other' is these plus the repos in OTHER_DIRS that are in no other category
$OTHER_REPOS = @(
    (Join-Path $codeRootDir 'dev\x\utils')
    (Join-Path $codeRootDir 'dev\cs\my_cs')
    (Join-Path $codeRootDir 'dev\cs\my_csharp')
    (Join-Path $codeRootDir 'dev\py\my_py')
    (Join-Path $codeRootDir 'dev\rs\my_rust')
    (Join-Path $codeRootDir 'dev\x\gfx')
    (Join-Path $codeRootDir 'dev\x\anim')
    (Join-Path $codeRootDir 'dev\cpp\space')
    (Join-Path $codeRootDir 'dev\cpp\my_cplusplus')
    (Join-Path $codeRootDir 'dev\py\wander_nodes_util')
    (Join-Path $codeRootDir 'dev\cpp\stk-code')
    (Join-Path $codeRootDir 'dev\sql\my_sql')
    (Join-Path $codeRootDir 'dev\c\ioq3')
    (Join-Path $codeRootDir 'dev\rs\ioq3-rs')
    (Join-Path $codeRootDir 'dev\rs\openjk-rs')
    (Join-Path $codeRootDir 'dev\rs\rim')
    (Join-Path $codeRootDir 'dev\js\my_ts')
    (Join-Path $codeRootDir 'dev\js\my_js')
    (Join-Path $codeRootDir 'dev\c\my_c')
    (Join-Path $codeRootDir 'dev\c\d2x')
    (Join-Path $codeRootDir 'dev\c\neovim')
    (Join-Path $codeRootDir 'dev\java\my_java')
    (Join-Path $codeRootDir 'dev\cpp\KeyCastOW')
    (Join-Path $codeRootDir 'dev\cpp\OpenJK')
    (Join-Path $codeRootDir 'dev\go\my_go')
    (Join-Path $codeRootDir 'dev\go\OpenDiablo2')
    (Join-Path $codeRootDir 'dev\lua\my_lua')
    (Join-Path $codeRootDir 'code\ml\llama2.c')
    (Join-Path $codeRootDir 'code\ml\llama3.2.c')
    $myNotesPath
)
# git_check.sh scans ~/.config here; nothing to scan on Windows
$OTHER_DIRS = @()

$GITHUB_API = if ($env:GITHUB_API_URL) { $env:GITHUB_API_URL } else { 'https://api.github.com' }
# owner and name of a GitHub remote URL
$GITHUB_URL = 'github\.com[:/]([^/]+)/([^/]+)$'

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

# One colored line of a repo's report; behind lines say so, and also carry what to
# pull if the branch can be: for the checked-out one the remote and git pull's args,
# for another the branch and the ref to fast-forward it to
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

# The repo's entry in a table keyed by repo dir ($BEHIND_IGNORED), nothing if it has none
function Get-RepoEntry([hashtable]$Table, [string]$Repo) {
    $fullRepo = [IO.Path]::GetFullPath($Repo).TrimEnd('\')
    foreach ($key in $Table.Keys) {
        if ([IO.Path]::GetFullPath($key).TrimEnd('\') -eq $fullRepo) { return $Table[$key] }
    }
}

# The dir of the worktree the branch is checked out in, empty if there is none
function Get-BranchWorktree([string]$Repo, [string]$Branch) {
    return git -C $Repo for-each-ref --format='%(worktreepath)' "refs/heads/$Branch"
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
        $behindIgnored = @(Get-RepoEntry $BEHIND_IGNORED $Repo)
        $current = git -C $Repo symbolic-ref -q --short HEAD 2>$null
        $refs = @(git -C $Repo for-each-ref refs/heads --format='%(refname:short)%09%(upstream)%09%(upstream:short)')
        foreach ($line in $refs) {
            $branch, $upstreamRef, $upstream = $line -split "`t"
            $branchRef = "refs/heads/$branch"
            $isPrBranch = $branch -ne $current -and @($PR_BRANCHES | Where-Object { $branch -like $_ }).Count -gt 0
            $behind = 0
            $hasUpstream = $false
            if ($upstream) {
                git -C $Repo rev-parse -q --verify $upstreamRef 2>$null | Out-Null
                $hasUpstream = ($LASTEXITCODE -eq 0)
            }
            if ($hasUpstream) {
                $ahead, $behind = Get-AheadBehind $Repo $branchRef $upstreamRef
                if ($isPrBranch) {
                    # ahead of the upstream it's meant for: only commits that aren't on my fork either count
                    $ahead = [int](git -C $Repo rev-list --count $branchRef --not --remotes)
                    if ($ahead -gt 0) { $out.Add((New-Line "${branch}: $ahead commit(s) not on any remote (pull request branch)" Red)) }
                } elseif ($upstreamRef -like 'refs/remotes/*') {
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
                        $upstreamRef = "refs/remotes/$upstream"
                        $behind = [int](git -C $Repo rev-list --count "$branchRef..refs/remotes/$upstream")
                        break
                    }
                }
            }
            if (($branch -in $behindIgnored -and $branch -ne $current) -or $isPrBranch) { $behind = 0 }
            if ($behind -gt 0) {
                $pull = $null
                if ($branch -eq $current) {
                    # with an upstream a plain git pull, else the branch of the same name on the remote
                    if ($hasUpstream) {
                        $pull = [PSCustomObject]@{ Remote = (git -C $Repo config "branch.$branch.remote"); Args = @(); Ref = $null }
                    } else {
                        $pull = [PSCustomObject]@{ Remote = $remote; Args = @($remote, $branch); Ref = $null }
                    }
                } elseif (-not (Get-BranchWorktree $Repo $branch)) {
                    git -C $Repo merge-base --is-ancestor $branchRef $upstreamRef
                    if ($LASTEXITCODE -eq 0) { $pull = [PSCustomObject]@{ Branch = $branch; Ref = $upstreamRef } }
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

# The ref of every remote's default branch (refs/remotes/origin/master)
function Get-DefaultRefs([string]$Repo) {
    foreach ($remote in @(git -C $Repo remote)) {
        # HEAD isn't set for a remote that was added later, or by an older git
        $head = git -C $Repo symbolic-ref -q "refs/remotes/$remote/HEAD"
        foreach ($ref in @($head, "refs/remotes/$remote/main", "refs/remotes/$remote/master")) {
            if (-not $ref) { continue }
            git -C $Repo rev-parse -q --verify $ref 2>$null | Out-Null
            if ($LASTEXITCODE -eq 0) { $ref; break }
        }
    }
}

# The first of the default branches that has everything in the ref: its commits, the same
# changes as other commits (cherry-picked), or all it changes (squashed); nothing if none has
function Find-MergedInto([string]$Repo, [string]$Ref, [string[]]$DefaultRefs) {
    foreach ($default in $DefaultRefs) {
        git -C $Repo merge-base --is-ancestor $Ref $default
        if ($LASTEXITCODE -eq 0) { return $default }
    }
    foreach ($default in $DefaultRefs) {
        # git cherry leaves merge commits out, so with any of them only the merge below can tell
        if ((git -C $Repo rev-list --count --merges "$default..$Ref") -eq '0') {
            $cherry = @(git -C $Repo cherry $default $Ref 2>$null)
            if ($LASTEXITCODE -eq 0 -and @($cherry -like '+*').Count -eq 0) { return $default }
        }
        # merging it (in memory only) would change nothing
        $tree = git -C $Repo merge-tree --write-tree $default $Ref 2>$null
        if ($LASTEXITCODE -eq 0 -and $tree -eq (git -C $Repo rev-parse "$default^{tree}")) { return $default }
    }
}

# The merged branches of the repo that could be deleted, with the default branch each
# is in. Open pull requests aren't checked here
function Get-MergedBranches([string]$Repo) {
    $defaultRefs = @(Get-DefaultRefs $Repo)
    if ($defaultRefs.Count -eq 0) { return }
    $kept = $MAIN_BRANCHES + @(Get-RepoEntry $BEHIND_IGNORED $Repo) + @($defaultRefs -replace '^refs/remotes/[^/]+/', '')
    foreach ($branch in @(git -C $Repo for-each-ref refs/heads --format='%(refname:short)')) {
        if ($branch -in $kept -or (Get-BranchWorktree $Repo $branch)) { continue }
        $mergedInto = Find-MergedInto $Repo "refs/heads/$branch" $defaultRefs
        if (-not $mergedInto) { continue }
        # the remote one can have commits the local one doesn't
        $remoteRef = "refs/remotes/$DELETE_FROM/$branch"
        git -C $Repo rev-parse -q --verify $remoteRef 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0 -and -not (Find-MergedInto $Repo $remoteRef $defaultRefs)) { continue }
        [PSCustomObject]@{ Branch = $branch; Into = $mergedInto -replace '^refs/remotes/', '' }
    }
}

# The name of the env var holding the token for a GitHub remote URL, nothing
# if there isn't one (same mapping as git_push.ps1)
function Get-TokenVar([string]$Url) {
    if ($Url -notmatch $GITHUB_URL) { return $null }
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
# doesn't show up in the process list; nothing if the remote has no token. The
# empty helper first drops the configured ones (Git for Windows' credential
# manager, gh), so a stored login can't answer before it.
function Get-CredentialArgs([string]$Repo, [string]$Remote) {
    $var = Get-TokenVar (git -C $Repo remote get-url $Remote 2>$null)
    if ($var -and [System.Environment]::GetEnvironmentVariable($var)) {
        return @('-c', 'credential.helper=', '-c', "credential.https://github.com.helper=!f() { echo username=x-access-token; echo `"password=`$$var`"; }; f")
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

# Runs a git command that talks to the remote in the foreground, with git's output
# shown as is (the token like Start-Fetch); returns git's exit code
function Invoke-GitWithToken([string]$Repo, [string]$Remote, [string[]]$Command) {
    $gitArgs = @('-C', $Repo) + @(Get-CredentialArgs $Repo $Remote) + $Command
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

# Asks GitHub for the branch on the repo's $DELETE_FROM remote: the commit it's at (empty: it
# isn't there) and the number of open pull requests from it (to any repo, e.g. the upstream)
# and into it. Nothing if it can't tell
function Get-GitHubBranch([string]$Repo, [string]$Branch) {
    $url = git -C $Repo remote get-url $DELETE_FROM 2>$null
    $var = Get-TokenVar $url
    $token = if ($var) { [System.Environment]::GetEnvironmentVariable($var) }
    if (-not $token -or $url -notmatch $GITHUB_URL) { return $null }
    $query = 'query($owner:String!,$name:String!,$ref:String!,$branch:String!){repository(owner:$owner,name:$name){' +
        'ref(qualifiedName:$ref){target{oid} from:associatedPullRequests(states:OPEN){totalCount}} ' +
        'into:pullRequests(baseRefName:$branch,states:OPEN){totalCount}}}'
    $variables = @{ owner = $Matches[1]; name = ($Matches[2] -replace '\.git$', ''); ref = "refs/heads/$Branch"; branch = $Branch }
    $request = @{
        Method      = 'Post'
        Uri         = "$GITHUB_API/graphql"
        Headers     = @{ Authorization = "Bearer $token" }
        ContentType = 'application/json'
        Body        = (@{ query = $query; variables = $variables } | ConvertTo-Json -Compress)
        TimeoutSec  = $fetchTimeout
    }
    try { $reply = Invoke-RestMethod @request } catch { return $null }
    $found = $reply.data.repository
    # an error or anything unexpected counts as not known
    if ($reply.errors -or $null -eq $found.into.totalCount) { return $null }
    if ($found.ref -and (-not $found.ref.target.oid -or $null -eq $found.ref.from.totalCount)) { return $null }
    return [PSCustomObject]@{
        Commit  = [string]$found.ref.target.oid
        OpenPrs = [int]$found.ref.from.totalCount + [int]$found.into.totalCount
    }
}

# True for a yes to the question; anything else, also nothing, is a no
function Confirm-Yes([string]$Question) {
    $answer = "$(Read-Host "$Question [y/N]")".Trim().ToLower()
    return $answer -eq 'y' -or $answer -eq 'yes'
}

# Deletes the branch as $DELETE_BRANCHES says, on the remote only when it's still at the
# commit (empty: it isn't there). The remote one first: if that fails the local one stays,
# so the next run asks again
function Remove-MergedBranch([string]$Repo, [string]$Branch, [string]$Commit) {
    if (($DELETE_BRANCHES -band $DELETE_REMOTE) -and $Commit) {
        $push = @('push', '--quiet', "--force-with-lease=refs/heads/${Branch}:$Commit", $DELETE_FROM, ":refs/heads/$Branch")
        if ((Invoke-GitWithToken $Repo $DELETE_FROM $push) -ne 0) {
            Write-Err "    couldn't delete it on $DELETE_FROM"
            return
        }
        Write-Host "    deleted on $DELETE_FROM" -ForegroundColor Green -NoNewline
        Write-Dim " (was $Commit)"
    }
    if ($DELETE_BRANCHES -band $DELETE_LOCAL) {
        $localCommit = git -C $Repo rev-parse "refs/heads/$Branch"
        # -D: -d refuses a branch that was cherry-picked, or merged into another branch than the checked-out one
        git -C $Repo branch --quiet -D $Branch
        if ($LASTEXITCODE -ne 0) {
            Write-Err "    couldn't delete it locally"
            return
        }
        Write-Host "    deleted locally" -ForegroundColor Green -NoNewline
        Write-Dim " (was $localCommit)"
    }
}

# Asks for every merged branch without an open pull request if it should be deleted
function Invoke-DeleteOffer {
    # by git dir and branch: worktrees of one repo share their branches
    $asked = @{}
    foreach ($repo in $repos) {
        $name = Get-ShortName $repo
        $merged = @(Get-MergedBranches $repo)
        if ($merged.Count -eq 0) { continue }
        $commonDir = git -C $repo rev-parse --path-format=absolute --git-common-dir
        foreach ($m in $merged) {
            $branch = $m.Branch
            if ($asked.ContainsKey("$commonDir $branch")) { continue }
            $asked["$commonDir $branch"] = 1
            $onGitHub = Get-GitHubBranch $repo $branch
            if (-not $onGitHub) {
                Write-Warn "${name}: $branch is merged, but its pull requests couldn't be looked up, so it isn't offered for deletion"
                continue
            }
            if ($onGitHub.OpenPrs -gt 0) { continue }
            # changed since the fetch: what's there now may not be merged
            if ($onGitHub.Commit -and
                $onGitHub.Commit -ne (git -C $repo rev-parse -q --verify "refs/remotes/$DELETE_FROM/$branch" 2>$null)) { continue }
            $where = @(
                if ($DELETE_BRANCHES -band $DELETE_LOCAL) { 'locally' }
                if (($DELETE_BRANCHES -band $DELETE_REMOTE) -and $onGitHub.Commit) { "on $DELETE_FROM" }
            )
            if ($where.Count -eq 0) { continue }
            Write-Host
            Write-Host $name -ForegroundColor Blue -NoNewline
            Write-Host " $branch" -NoNewline
            Write-Dim " (merged into $($m.Into), no open pull request)"
            if (Confirm-Yes "    Delete it $($where -join ' and ')?") {
                Remove-MergedBranch $repo $branch $onGitHub.Commit
                Update-Repo $repo | Out-Null
            }
        }
    }
}

# Pulls what the repo's behind lines carry: the checked-out branch with git pull, the
# others by a fast-forward to what was fetched. False if one of them failed
function Invoke-Pulls([string]$Repo) {
    $ok = $true
    foreach ($line in $repoPulls[$Repo]) {
        $pull = $line.Pull
        if (-not $pull.Ref) {
            if ((Invoke-GitWithToken $Repo $pull.Remote (@('pull') + @($pull.Args))) -eq 0) { Write-Ok "    pulled" } else { $ok = $false }
            continue
        }
        # a fetch from the repo itself: refuses anything but a fast-forward, and a checked-out branch
        git -C $Repo fetch --quiet . "$($pull.Ref):refs/heads/$($pull.Branch)"
        if ($LASTEXITCODE -eq 0) {
            Write-Ok "    $($pull.Branch) fast-forwarded to $($pull.Ref -replace '^refs/[^/]+/', '')"
        } else {
            $ok = $false
        }
    }
    return $ok
}

# Offers the repos that are only behind for a pull, one question for all of them
function Invoke-PullOffer {
    $pullable = @($repos | Where-Object { $repoPulls[$_].Count -gt 0 })
    if ($pullable.Count -eq 0) { return }
    Write-Host
    Write-Host "$($pullable.Count) repo(s) only behind their remote, with nothing to commit or push:" -ForegroundColor Cyan
    foreach ($repo in $pullable) {
        $text = @($repoPulls[$repo] | ForEach-Object { $_.Text }) -join ', '
        if (Test-OnlyVmangosLocalFile $repo) { $text += ", $VMANGOS_LOCAL_FILE stays modified" }
        Write-Host "    $(Get-ShortName $repo)" -ForegroundColor Blue -NoNewline
        Write-Dim " ($text)"
    }
    if (-not $AutoPull -and -not (Confirm-Yes 'Pull them?')) {
        Write-Dim "Not pulled."
        return
    }
    $pulled = 0
    $failed = 0
    foreach ($repo in $pullable) {
        Write-Host (Get-ShortName $repo) -ForegroundColor Blue
        if (Invoke-Pulls $repo) {
            $pulled++
        } else {
            Write-Err "    pull failed for $(Get-ShortName $repo)"
            $failed++
        }
        Update-Repo $repo | Out-Null
    }
    Write-Host
    Write-Host "Pulled $pulled of $($pullable.Count) repo(s)" -ForegroundColor Cyan -NoNewline
    if ($failed -gt 0) { Write-Err ", $failed failed." } else { Write-Host "." -ForegroundColor Cyan }
}

# Fetch all repos in parallel (the remotes of one repo one after the other, as
# they share its refs), so the ahead/behind counts match the remotes
if ($fetch) {
    $PollIntervalMs = 200
    # worktrees of one repo share its refs, and two fetches into the same refs at
    # once fail ("cannot lock ref"), so each git dir is fetched once
    $fetchedGitDirs = @{}
    $jobs = foreach ($repo in $repos) {
        $commonDir = git -C $repo rev-parse --path-format=absolute --git-common-dir
        if ($fetchedGitDirs.ContainsKey($commonDir)) { continue }
        $fetchedGitDirs[$commonDir] = 1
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

# the repos with something to report, and the lines with something to pull of the ones that are only behind
$dirtyRepos = @{}
$repoPulls  = @{}

# Checks the repo, notes the result in $dirtyRepos and $repoPulls and returns the report
function Update-Repo([string]$Repo) {
    # @(): a one-line report comes back as a lone object, whose .Count is $null in PowerShell 5.1
    $report = @(Get-RepoReport $Repo)
    if ($report.Count -gt 0) { $dirtyRepos[$Repo] = 1 } else { $dirtyRepos.Remove($Repo) }
    $onlyBehind = @($report | Where-Object { -not $_.Behind }).Count -eq 0
    $repoPulls[$Repo] = @($report | Where-Object { $onlyBehind -and $_.Pull })
    return $report
}

$total = 0
foreach ($repo in $repos) {
    $total++
    $report = @(Update-Repo $repo)
    $name = Get-ShortName $repo
    if ($report.Count -gt 0) {
        $branch = git -C $repo rev-parse --abbrev-ref HEAD 2>$null
        Write-Host $name -ForegroundColor Blue -NoNewline
        Write-Host " ($branch)" -ForegroundColor DarkGray
        foreach ($line in $report) {
            Write-Host "    $($line.Text)" -ForegroundColor $line.Color
        }
        if (Test-OnlyVmangosLocalFile $repo) {
            Write-Dim "    only $VMANGOS_LOCAL_FILE modified, expected for vmangos (not counted)"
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
} elseif ($dirtyRepos.Count -eq 0) {
    Write-Ok "All $total repo(s) are clean and in sync."
} else {
    Write-Host
    Write-Host "$($dirtyRepos.Count) of $total repo(s) have changes to commit, push or pull." -ForegroundColor DarkYellow
    if (-not $fetch) { Write-Dim "Not fetched (-n), ahead/behind counts are as of the last fetch." }
}

$wasDirty = $dirtyRepos.Count
$canAsk   = -not [Console]::IsInputRedirected
if ($fetch -and -not $AutoPull -and $canAsk -and ($DELETE_BRANCHES -band ($DELETE_LOCAL -bor $DELETE_REMOTE))) { Invoke-DeleteOffer }
if ($AutoPull -or $canAsk) { Invoke-PullOffer }

if ($dirtyRepos.Count -gt 0) { exit 1 }
if ($wasDirty -gt 0) { Write-Ok "All $total repo(s) are now clean and in sync." }
exit 0
