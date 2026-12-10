# space_home.ps1 - the biggest dirs on the main disk, $HOME by default, with their size and, for
# dirs inside a git repo, whether they're tracked, untracked, gitignored or git data (.git).
#
# Stays on the volume of the dir it reads: other drives have their own letter, and junctions,
# symlinks and volumes mounted in a folder are skipped (like du -x). By default big dirs are split
# into their big subdirs, so the list shows where the space really is and no dir is counted twice
# (see space_lib.ps1); a gitignored dir or a .git dir is listed whole. -Nested lists plain biggest
# first, nested dirs included.
# Linux counterpart: ~/.local/bin/my_scripts/2025/space_home.sh
#
#   space_home.ps1 [-Top N] [-Nested] [-Root] [-ShowCmd] [DIR...] [-Path DIR]
#
#   DIR, -Path, -p    where to look (default $HOME); several can be given
#   -Root, -r         the whole system drive ($env:SystemDrive\) instead of $HOME (dirs you can't
#                     read are skipped and counted; run as admin for all of them)
#   -Top, -n N        how many dirs (default 10, or $env:SPACE_TOP)
#   -Nested, -a       plain biggest first: a dir and its subdirs can all be listed
#   -ShowCmd, -c      print PowerShell commands giving the same info instead of running
#   -Help, -h         show this help
#
# Usage examples:
# top 10 dirs in $HOME:
#   space_home.ps1
# top 20 on the whole system drive:
#   space_home.ps1 -r -n 20
# a single dir, plain biggest first:
#   space_home.ps1 -a ~\Downloads
# the commands this run boils down to:
#   space_home.ps1 -n 5 -c
#
# One-liners for the same info (plain biggest first, like -Nested; slow on big trees, Get-ChildItem
# makes an object of every file):
#   # the dirs right in ~, biggest first:
#   gci ~ -Directory -Force | % { [pscustomobject]@{ GB = [math]::Round((gci $_.FullName -File -Recurse -Force -ea 0 | measure Length -Sum).Sum / 1GB, 2); Dir = $_.FullName } } | sort GB -Desc | select -First 10
#   # the size of one dir (cmd's dir is faster than gci):
#   cmd /c dir /s /a /-c "$HOME\Downloads" | select -Last 3
#   # the biggest files under ~:
#   gci ~ -File -Recurse -Force -ea 0 | sort Length -Desc | select -First 20 Length, FullName
#   # in a repo? and gitignored / tracked?
#   git -C $dir rev-parse --show-toplevel; git -C $dir check-ignore -q $dir; $LASTEXITCODE   # 0: ignored
#   git -C $dir ls-files | select -First 1                                                    # a line: tracked

[CmdletBinding(PositionalBinding = $false)]
param(
    [Alias('n')]
    [string]$Top,
    [Alias('a')]
    [switch]$Nested,
    [Alias('r')]
    [switch]$Root,
    [Alias('c')]
    [switch]$ShowCmd,
    [Alias('p')]
    [string[]]$Path,
    [Alias('h')]
    [switch]$Help,
    # a tree already read (space_all.ps1), not read again
    [Parameter(DontShow)]
    $Tree,
    # dirs; unknown -options end up here as well
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
    [string[]]$Dirs
)

. (Join-Path $PSScriptRoot 'space_lib.ps1')

if ($Help) { Show-SpaceUsage $PSCommandPath; exit 0 }
$given = @()
foreach ($arg in @($Dirs) + @($Path)) {
    if (-not $arg) { continue }
    if ($arg.ToLower() -in 'help', '--help') { Show-SpaceUsage $PSCommandPath; exit 0 }
    if ($arg.StartsWith('-')) {
        Write-Err "unknown option: $arg"
        Show-SpaceUsage $PSCommandPath
        exit $ExitUsage
    }
    $given += $arg
}
if ($Root) { $given += "$env:SystemDrive\" }
if ($given.Count -eq 0) { $given = @($HOME) }
$roots = @($given | ForEach-Object { Resolve-SpaceDir $_ })
$topCount = Get-SpaceTop $Top $env:SPACE_TOP $SpaceTopDefault

if ($ShowCmd) {
    $quoted = ($roots | ForEach-Object { ConvertTo-PsQuoted $_ }) -join ', '
    "# $(Split-Path $PSCommandPath -Leaf) -n $topCount$(if ($Nested) { ' -a' }) $(($roots | ForEach-Object { ConvertTo-PsQuoted $_ }) -join ' ')"
    if (-not $Nested) { "# (the split into big subdirs isn't a one-liner: this lists plain biggest first, like -a)" }
    @"
`$sizes = @{}
foreach (`$root in @($quoted)) {
    Get-ChildItem -LiteralPath `$root -File -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
        for (`$d = `$_.DirectoryName; `$d.Length -gt `$root.TrimEnd('\').Length; `$d = Split-Path `$d) { `$sizes[`$d] += `$_.Length }
    }
}
`$sizes.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First $topCount | ForEach-Object {
    `$dir = `$_.Key
    if (`$dir -match '\\\.git(\\|`$)') { `$status = 'git data' }
    elseif (-not (git -C `$dir rev-parse --show-toplevel 2>`$null)) { `$status = 'no repo' }
    else {
        git -C `$dir check-ignore -q `$dir 2>`$null
        `$status = if (`$LASTEXITCODE -eq 0) { 'ignored' } elseif (git -C `$dir ls-files 2>`$null | Select-Object -First 1) { 'tracked' } else { 'untracked' }
    }
    '{0,10:N1}M  {1,-14} {2}' -f (`$_.Value / 1MB), `$status, `$dir
}
"@
    exit 0
}

Import-SpaceLib

# the repos in it are found by their .git, and only their gitignored dirs are asked from git
$names = ($roots | ForEach-Object { Get-Tilde $_ }) -join ' '
Invoke-SpaceReport -Roots $roots -ExtraRepos @() -Top $topCount -Nested $Nested -Tree $Tree `
    -Header "Top $topCount dirs in $names (one volume, other drives and junctions skipped)"
