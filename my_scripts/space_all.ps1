# space_all.ps1 - space_disks.ps1, space_repos.ps1 and space_home.ps1 in a row: the disks with their
# size and free space, then the top 5 dirs in git_check.ps1's repos, then the top 5 dirs in $HOME
# (any dir, in a repo or not).
#
# $HOME is read once and the tree handed to the two dir scripts (-Tree), so the repos under it
# aren't read twice (git's answers are shared too).
# Linux counterpart: ~/.local/bin/my_scripts/2025/space_all.sh
#
#   space_all.ps1 [-Top N] [-Nested] [-Root] [-ShowCmd] [DIR] [-Path DIR]
#
#   -Top, -n N        how many dirs each dir list shows (default 5, or $env:SPACE_ALL_TOP)
#   -Nested, -a       plain biggest first in both dir lists (see space_repos.ps1 / space_home.ps1)
#   -Root, -r         the last list covers the whole system drive ($env:SystemDrive\) instead of $HOME
#   DIR, -Path, -p    the dir the last list covers instead of $HOME
#   -ShowCmd, -c      print the PowerShell commands of all three instead of running
#   -Help, -h         show this help
#
# Usage examples:
# disks, top 5 repo dirs, top 5 dirs in ~:
#   space_all.ps1
# top 10 in both lists:
#   space_all.ps1 -n 10
# the whole system drive for the last list:
#   space_all.ps1 -r
# all the commands it boils down to:
#   space_all.ps1 -c
#
# One-liners for the same info: see space_disks.ps1, space_repos.ps1 and space_home.ps1, in short
#   Get-Volume | Format-Table DriveLetter, FileSystemLabel, FileSystem, Size, SizeRemaining
#   git_check.ps1 -l 6>$null | % { gci $_ -Directory -Force | % { [pscustomobject]@{ GB = [math]::Round((gci $_.FullName -File -Recurse -Force -ea 0 | measure Length -Sum).Sum / 1GB, 2); Dir = $_.FullName } } } | sort GB -Desc | select -First 5
#   gci ~ -Directory -Force | % { [pscustomobject]@{ GB = [math]::Round((gci $_.FullName -File -Recurse -Force -ea 0 | measure Length -Sum).Sum / 1GB, 2); Dir = $_.FullName } } | sort GB -Desc | select -First 5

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
    # dirs; unknown -options end up here as well
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
    [string[]]$Dirs
)

. (Join-Path $PSScriptRoot 'space_lib.ps1')

$SpaceAllTopDefault = 5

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
$topCount = Get-SpaceTop $Top $env:SPACE_ALL_TOP $SpaceAllTopDefault

# the switches both dir scripts get
$pass = @{}
if ($Nested)  { $pass['Nested'] = $true }
if ($ShowCmd) { $pass['ShowCmd'] = $true }

$watch = [Diagnostics.Stopwatch]::StartNew()
& (Join-Path $PSScriptRoot 'space_disks.ps1') -ShowCmd:$ShowCmd
Write-Host

$tree = $null
if (-not $ShowCmd) {
    Import-SpaceLib
    Write-Dim "Reading the dir sizes of $(($roots | ForEach-Object { Get-Tilde $_ }) -join ' ')..."
    $tree = $Space::Scan($roots, $null, $SpaceJobs)
    Write-Host
}

& (Join-Path $PSScriptRoot 'space_repos.ps1') -Top $topCount -Tree $tree @pass
Write-Host
& (Join-Path $PSScriptRoot 'space_home.ps1') -Top $topCount -Tree $tree -Path $roots @pass
if (-not $ShowCmd) {
    Write-Host
    Write-Dim "All done in $(Format-Seconds $watch.Elapsed.TotalSeconds)."
}
