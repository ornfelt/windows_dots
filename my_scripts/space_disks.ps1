# space_disks.ps1 - the disks of this PC (internal, USB, ...) with their partitions, and for every
# volume its total size, free space and how full it is; network / subst drives, the page file
# and the other big system files (hiberfil.sys, ...) too.
# Partitions without a volume Windows reports on (EFI, reserved) are listed with their size only.
# Linux counterpart: ~/.local/bin/my_scripts/2025/space_disks.sh
#
#   space_disks.ps1 [-ShowCmd]
#
#   -ShowCmd, -c   print PowerShell commands giving the same info instead of running
#   -Help, -h      show this help
#
# Usage examples:
# all disks and drives:
#   space_disks.ps1
# the plain commands giving the same info:
#   space_disks.ps1 -c
#
# One-liners for the same info:
#   Get-Disk | Format-Table Number, FriendlyName, BusType, PartitionStyle, Size     # the disks
#   Get-PhysicalDisk | Format-Table DeviceId, FriendlyName, MediaType, BusType      # SSD / HDD, NVMe / USB / SATA
#   Get-Partition | Format-Table DiskNumber, PartitionNumber, DriveLetter, Type, Size  # partitions and their letters
#   Get-Volume | Format-Table DriveLetter, FileSystemLabel, FileSystem, Size, SizeRemaining  # size / free per volume
#   Get-PSDrive -PSProvider FileSystem                                              # used / free per drive letter, network drives too
#   Get-CimInstance Win32_LogicalDisk | Format-Table DeviceID, DriveType, ProviderName, Size, FreeSpace  # DriveType 4 = network
#   Get-CimInstance Win32_PageFileUsage | Format-Table Name, AllocatedBaseSize, CurrentUsage  # page file, in MB
#   Get-ChildItem C:\ -Force -File -Filter *.sys | Format-Table Name, Length          # pagefile / hiberfil / swapfile
#   fsutil volume diskfree C:                                                       # one drive (needs admin)

[CmdletBinding(PositionalBinding = $false)]
param(
    [Alias('c')]
    [switch]$ShowCmd,
    [Alias('h')]
    [switch]$Help,
    # unknown args end up here
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Rest
)

. (Join-Path $PSScriptRoot 'space_lib.ps1')

$BarWidth = 20
$WarnPct  = 75
$FullPct  = 90
$StorageNs = 'root/Microsoft/Windows/Storage'
$PartitionTypes = @{
    '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}' = 'EFI'
    '{e3c9e316-0b5c-4db8-817d-f92df00215ae}' = 'reserved'
    '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}' = 'recovery'
}
# MSFT_PhysicalDisk.MediaType and MSFT_Disk.BusType
$MediaTypes = @{ 3 = 'HDD'; 4 = 'SSD'; 5 = 'SCM' }
$BusTypes = @{
    1 = 'SCSI'; 2 = 'ATAPI'; 3 = 'ATA'; 4 = '1394'; 6 = 'Fibre Channel'; 7 = 'USB'; 8 = 'RAID'
    9 = 'iSCSI'; 10 = 'SAS'; 11 = 'SATA'; 12 = 'SD'; 13 = 'MMC'; 14 = 'virtual'; 15 = 'VHD'
    17 = 'NVMe'; 18 = 'SCM'; 19 = 'UFS'
}
$NetworkDriveType = 4
$MB = 1MB

if ($Help) { Show-SpaceUsage $PSCommandPath; exit 0 }
foreach ($arg in $Rest) {
    if ($arg.ToLower() -in 'help', '--help') { Show-SpaceUsage $PSCommandPath; exit 0 }
    Write-Err "unknown option: $arg"
    Show-SpaceUsage $PSCommandPath
    exit $ExitUsage
}

if ($ShowCmd) {
    $gb = "@{n='Size';e={'{0:N1}G' -f (`$_.Size / 1GB)}}"
    "# $(Split-Path $PSCommandPath -Leaf)"
    "Get-Disk | Format-Table Number, FriendlyName, BusType, PartitionStyle, $gb"
    "Get-PhysicalDisk | Format-Table DeviceId, FriendlyName, MediaType, BusType"
    "Get-Partition | Format-Table DiskNumber, PartitionNumber, DriveLetter, Type, $gb"
    "Get-Volume | Format-Table DriveLetter, FileSystemLabel, FileSystem, $gb, @{n='Free';e={'{0:N1}G' -f (`$_.SizeRemaining / 1GB)}}"
    "Get-PSDrive -PSProvider FileSystem"
    "Get-CimInstance Win32_PageFileUsage | Format-Table Name, AllocatedBaseSize, CurrentUsage"
    "Get-ChildItem $env:SystemDrive\ -Force -File -Filter *.sys | Format-Table Name, @{n='Size';e={'{0:N1}G' -f (`$_.Length / 1GB)}}"
    exit 0
}

# "18.1G free of 453.8G  [####----]  96%", colored by how full it is
function Write-Usage([double]$Size, [double]$Free) {
    $used = $Size - $Free
    # like df: rounded up
    $pct = if ($Size -gt 0) { [int][math]::Ceiling(100 * $used / $Size) } else { 0 }
    $color = if ($pct -ge $FullPct) { 'Red' } elseif ($pct -ge $WarnPct) { 'DarkYellow' } else { 'Green' }
    $filled = [int][math]::Floor($pct * $BarWidth / 100)
    Write-Host ('{0,8}' -f (Format-Size $Free)) -ForegroundColor White -NoNewline
    Write-Host (' free of {0,8}  ' -f (Format-Size $Size)) -NoNewline
    Write-Host ('[{0}{1}] {2,3}%' -f ('#' * $filled), ('-' * ($BarWidth - $filled)), $pct) -ForegroundColor $color
}

$disks      = @(Get-CimInstance -Namespace $StorageNs -ClassName MSFT_Disk -ErrorAction SilentlyContinue | Sort-Object Number)
$partitions = @(Get-CimInstance -Namespace $StorageNs -ClassName MSFT_Partition -ErrorAction SilentlyContinue | Sort-Object DiskNumber, Offset)
$physical = @{}
foreach ($pd in Get-CimInstance -Namespace $StorageNs -ClassName MSFT_PhysicalDisk -ErrorAction SilentlyContinue) { $physical["$($pd.DeviceId)"] = $pd }
$volumes = @{}
foreach ($v in Get-CimInstance -Namespace $StorageNs -ClassName MSFT_Volume -ErrorAction SilentlyContinue) { $volumes[$v.Path] = $v }
# drive letter (C:) -> DriveInfo
$drives = [ordered]@{}
foreach ($d in [IO.DriveInfo]::GetDrives()) { $drives[$d.Name.Substring(0, 2).ToUpper()] = $d }

# what counts towards the total, each volume once: key -> size, free
$counted = @{}
$onPartition = @{}

Write-Host 'Disks' -ForegroundColor Blue
foreach ($disk in $disks) {
    $pd = $physical["$($disk.Number)"]
    $bus = $BusTypes[[int]$disk.BusType]
    $media = if ($pd) { $MediaTypes[[int]$pd.MediaType] }
    $kind = (@($bus, $media) | Where-Object { $_ }) -join ' '
    $flags = @()
    if ($disk.IsBoot -or $disk.IsSystem) { $flags += 'boot' }
    if ($disk.IsOffline) { $flags += 'offline' }
    if ($disk.IsReadOnly) { $flags += 'read-only' }
    Write-Host
    Write-Host ('  {0,-14} ' -f "disk $($disk.Number)") -ForegroundColor Cyan -NoNewline
    Write-Host ('{0,8}  ' -f (Format-Size $disk.Size)) -ForegroundColor White -NoNewline
    Write-Host "$kind  " -ForegroundColor Magenta -NoNewline
    Write-Host $disk.FriendlyName -NoNewline
    if ($flags.Count -gt 0) { Write-Host "  ($($flags -join ', '))" -ForegroundColor DarkGray -NoNewline }
    Write-Host

    $parts = @($partitions | Where-Object { $_.DiskNumber -eq $disk.Number })
    if ($parts.Count -eq 0) {
        $why = if ([int]$disk.PartitionStyle -eq 0) { 'not initialized' } else { 'no partitions' }
        Write-Dim "    $why"
        continue
    }
    foreach ($p in $parts) {
        $paths  = @($p.AccessPaths | Where-Object { $_ })
        $volume = $null
        foreach ($ap in $paths) { if ($volumes.Contains($ap)) { $volume = $volumes[$ap] } }
        $letter = if ([int][char]$p.DriveLetter -ne 0) { "$([char]$p.DriveLetter):" } else { '' }
        $label = $letter
        if (-not $label) {
            $label = $PartitionTypes["$($p.GptType)".ToLower()]
            if (-not $label) { $label = "partition $($p.PartitionNumber)" }
            $label = "($label)"
        }
        if ($volume -and $volume.FileSystemLabel) { $label += " ($($volume.FileSystemLabel))" }
        $fs = if ($volume -and $volume.FileSystem) { $volume.FileSystem } else { '-' }
        $mounts = @($paths | Where-Object { $_ -notlike '\\?\Volume*' })
        foreach ($m in $mounts) { if ($m.Length -eq 3) { $onPartition[$m.Substring(0, 2).ToUpper()] = $true } }
        Write-Host ('    {0,-14} {1,-6} {2,8}  ' -f $label, $fs, (Format-Size $p.Size)) -NoNewline
        $mount = if ($mounts.Count -gt 0) { $mounts -join ' ' } else { 'no letter' }
        Write-Host ('{0,-14} ' -f $mount) -ForegroundColor $(if ($mounts.Count -gt 0) { 'Gray' } else { 'DarkGray' }) -NoNewline
        if ($volume -and $volume.Size -gt 0) {
            Write-Usage $volume.Size $volume.SizeRemaining
            if ($mounts.Count -gt 0) { $counted[$volume.Path] = @($volume.Size, $volume.SizeRemaining) }
        } elseif ($letter -and $drives.Contains($letter) -and $drives[$letter].IsReady) {
            Write-Usage $drives[$letter].TotalSize $drives[$letter].AvailableFreeSpace
            $counted[$letter] = @($drives[$letter].TotalSize, $drives[$letter].AvailableFreeSpace)
        } else {
            Write-Host
        }
    }
}
if ($disks.Count -eq 0) { Write-Warn '  no disks found (MSFT_Disk)' }

# drive letters that aren't on a listed partition: network drives, subst, RAM disks, ...
$others = @($drives.Keys | Where-Object { -not $onPartition[$_] })
if ($others.Count -gt 0) {
    $network = @{}
    foreach ($ld in Get-CimInstance Win32_LogicalDisk -ErrorAction SilentlyContinue) {
        if ([int]$ld.DriveType -eq $NetworkDriveType) { $network[$ld.DeviceID.ToUpper()] = $ld.ProviderName }
    }
    $substs = @{}
    foreach ($line in @(subst 2>$null)) {
        if ($line -match '^([A-Za-z]:)\\: => (.+)$') { $substs[$Matches[1].ToUpper()] = $Matches[2] }
    }
    Write-Host
    Write-Host 'Other drives' -ForegroundColor Blue
    foreach ($letter in $others) {
        $d = $drives[$letter]
        if ($substs.Contains($letter)) {
            $what = "subst of $($substs[$letter])"
        } elseif ($network.Contains($letter)) {
            $what = $network[$letter]
        } else {
            $what = "$($d.DriveType)".ToLower()
        }
        Write-Host ('    {0,-4} {1,-30} ' -f $letter, $what) -NoNewline
        if (-not $d.IsReady) {
            Write-Dim 'not available'
        } elseif ($substs.Contains($letter)) {
            # a folder of another drive: its space is that drive's, not counted again
            Write-Dim "(the space of $($substs[$letter].Substring(0, 2)))"
        } else {
            Write-Usage $d.TotalSize $d.AvailableFreeSpace
            $key = if ($network.Contains($letter)) { $network[$letter] } else { $letter }
            $counted[$key] = @($d.TotalSize, $d.AvailableFreeSpace)
        }
    }
}

# the page file and the other big files Windows keeps in the root of the system drive
$sysFiles = @(Get-ChildItem -LiteralPath "$env:SystemDrive\" -Force -File -Filter '*.sys' -ErrorAction SilentlyContinue)
$pageUse = @{}
foreach ($pf in Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue) { $pageUse[$pf.Name.ToLower()] = $pf }
foreach ($name in $pageUse.Keys) {
    if (-not ($sysFiles | Where-Object { $_.FullName -ieq $name })) { $sysFiles += Get-Item -LiteralPath $name -Force -ErrorAction SilentlyContinue }
}
if ($sysFiles.Count -gt 0) {
    Write-Host
    Write-Host 'System files' -ForegroundColor Blue
    foreach ($f in $sysFiles | Sort-Object Length -Descending) {
        Write-Host ('    {0,-28} ' -f $f.FullName) -NoNewline
        Write-Host ('{0,8}' -f (Format-Size $f.Length)) -ForegroundColor White -NoNewline
        $pf = $pageUse[$f.FullName.ToLower()]
        if ($pf) {
            Write-Dim "  page file, $(Format-Size ($pf.CurrentUsage * $MB)) in use (peak $(Format-Size ($pf.PeakUsage * $MB)))"
        } elseif ($f.Name -ieq 'hiberfil.sys') {
            Write-Dim '  hibernation (powercfg /h off removes it)'
        } elseif ($f.Name -ieq 'swapfile.sys') {
            Write-Dim '  swap of the store apps'
        } else {
            Write-Host
        }
    }
}

# totals over the volumes with a letter or folder (and network drives), each counted once
$tsize = 0
$tfree = 0
foreach ($v in $counted.Values) { $tsize += $v[0]; $tfree += $v[1] }
if ($tsize -gt 0) {
    $tused = $tsize - $tfree
    $pct = [int][math]::Ceiling(100 * $tused / $tsize)
    Write-Host
    Write-Host ("All drives: $(Format-Size $tfree) free of $(Format-Size $tsize), $(Format-Size $tused) used ($pct%)") -ForegroundColor White
}
