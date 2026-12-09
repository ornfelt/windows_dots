# space_repos.ps1 - the biggest dirs inside the repos that git_check.ps1 checks, with their size and
# whether they're tracked, untracked, gitignored (build / target dirs ...) or git data (.git).
#
# By default big dirs are split into their big subdirs, so the list shows where the space really
# is and no dir is counted twice (see space_lib.ps1); a gitignored dir or a .git dir is listed
# whole. -Nested lists plain biggest first, nested dirs included. Nested repos (PlayerBots in
# mangos-tbc ...) are read once and their dirs belong to the inner repo.
# Linux counterpart: ~/.local/bin/my_scripts/2025/space_repos.sh
#
#   space_repos.ps1 [-Top N] [-Nested] [-ShowCmd] [CATEGORY|DIR...] [-Path DIR]
#
#   -Top, -n N        how many dirs (default 10, or $env:SPACE_TOP)
#   -Nested, -a       plain biggest first: a dir and its subdirs can all be listed
#   CATEGORY          git_check.ps1's categories: all (default), wow, term, dots, other
#   DIR, -Path, -p    a dir to find repos in (up to 4 levels deep), like git_check.ps1 DIR
#   -ShowCmd, -c      print PowerShell commands giving the same info instead of running
#   -Help, -h         show this help
#
# Usage examples:
# top 10 dirs in all of git_check's repos:
#   space_repos.ps1
# top 25, only the wow repos:
#   space_repos.ps1 -n 25 wow
# repos under a dir, plain biggest first:
#   space_repos.ps1 -a ~\Code2\Rust
# the commands this run boils down to:
#   space_repos.ps1 -n 5 -c
#
# One-liners for the same info (plain biggest first, like -Nested; slow on big trees, Get-ChildItem
# makes an object of every file):
#   # the dirs right in every repo, biggest first (gitignored ones included):
#   git_check.ps1 -l 6>$null | % { gci $_ -Directory -Force | % { [pscustomobject]@{ GB = [math]::Round((gci $_.FullName -File -Recurse -Force -ea 0 | measure Length -Sum).Sum / 1GB, 2); Dir = $_.FullName } } } | sort GB -Desc | select -First 10
#   # all gitignored dirs of the repos:
#   git_check.ps1 -l 6>$null | % { $r = $_; git -C $r ls-files -oi --exclude-standard --directory | ? { $_ -like '*/' } | % { Join-Path $r $_ } }
#   # is a dir gitignored / tracked?
#   git -C $dir check-ignore -q $dir; $LASTEXITCODE        # 0: ignored
#   git -C $dir ls-files | select -First 1                  # a line: tracked

[CmdletBinding(PositionalBinding = $false)]
param(
    [Alias('n')]
    [string]$Top,
    [Alias('a')]
    [switch]$Nested,
    [Alias('c')]
    [switch]$ShowCmd,
    [Alias('p')]
    [string[]]$Path,
    [Alias('h')]
    [switch]$Help,
    # a tree already read (space_all.ps1), the repos in it aren't read again
    [Parameter(DontShow)]
    $Tree,
    # categories and/or dirs for git_check.ps1; unknown -options end up here as well
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
    [string[]]$Targets
)

. (Join-Path $PSScriptRoot 'space_lib.ps1')

if ($Help) { Show-SpaceUsage $PSCommandPath; exit 0 }
$checkArgs = @()
foreach ($arg in @($Targets) + @($Path)) {
    if (-not $arg) { continue }
    if ($arg.ToLower() -in 'help', '--help') { Show-SpaceUsage $PSCommandPath; exit 0 }
    if ($arg.StartsWith('-')) {
        Write-Err "unknown option: $arg"
        Show-SpaceUsage $PSCommandPath
        exit $ExitUsage
    }
    $checkArgs += $arg
}
$topCount = Get-SpaceTop $Top $env:SPACE_TOP $SpaceTopDefault

if ($ShowCmd) {
    $quoted = ($checkArgs | ForEach-Object { ' ' + (ConvertTo-PsQuoted $_) }) -join ''
    "# $(Split-Path $PSCommandPath -Leaf) -n $topCount$(if ($Nested) { ' -a' })$quoted"
    if (-not $Nested) { "# (the split into big subdirs isn't a one-liner: this lists plain biggest first, like -a)" }
    @"
`$sizes = @{}
& $(ConvertTo-PsQuoted $GitCheck) -List$quoted 6>`$null | ForEach-Object {
    `$repo = [IO.Path]::GetFullPath(`$_)
    Get-ChildItem -LiteralPath `$repo -File -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
        for (`$d = `$_.DirectoryName; `$d.Length -gt `$repo.Length; `$d = Split-Path `$d) { `$sizes[`$d] += `$_.Length }
    }
}
`$sizes.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First $topCount | ForEach-Object {
    `$dir = `$_.Key
    git -C `$dir check-ignore -q `$dir 2>`$null
    `$status = if (`$dir -match '\\\.git(\\|`$)') { 'git data' } elseif (`$LASTEXITCODE -eq 0) { 'ignored' }
        elseif (git -C `$dir ls-files 2>`$null | Select-Object -First 1) { 'tracked' } else { 'untracked' }
    '{0,10:N1}M  {1,-14} {2}' -f (`$_.Value / 1MB), `$status, `$dir
}
"@
    exit 0
}

Import-SpaceLib

# the repos git_check.ps1 checks (its skip warnings are dropped, they aren't dirs)
$out = @(& $GitCheck -List @checkArgs 6>&1)
if ($LASTEXITCODE -eq $ExitUsage) {
    $out | Where-Object { $_ -isnot [string] } | ForEach-Object { Write-Host $_ }
    exit $ExitUsage
}
$listed = @($out | Where-Object { $_ -is [string] -and (Test-Path -LiteralPath $_ -PathType Container) } |
    ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') } | Sort-Object -Unique)
if ($listed.Count -eq 0) {
    Write-Warn 'No repos found.'
    exit 0
}

# the outermost repos are the roots (Scan drops the inner ones); nested repos found in the tree
# (submodules, PlayerBots, ...) count as repos too
$what = if ($checkArgs.Count -gt 0) { ": $($checkArgs -join ' ')" } else { '' }
Invoke-SpaceReport -Roots $listed -ExtraRepos $listed -Top $topCount -Nested $Nested -Tree $Tree `
    -Header "Top $topCount dirs in git_check's repos ($($listed.Count) listed$what)"
