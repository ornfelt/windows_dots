# pc_datasync ({my_notes_path}/scripts/bg/pc_datasync.py): its subcommands, options, items and
# locations. The shape is described in _lib.ps1; the options mirror pc_datasync.py's build_parser().
#
#   python pc_datasync.py <Tab>                            the subcommands (status, scan, fetch, sync, ...)
#   python pc_datasync.py sync <Tab>                       the items: local-config, wow-wtf:tbc, ...
#   python pc_datasync.py sync wow-wtf:tbc --from <Tab>    local, the PCs, hdd:<name>
#   python pc_datasync.py wow-<Tab>                        status's items (status is the default)
#   python "$env:my_notes_path\scripts\bg\pc_datasync.py" jobs --pc <Tab>   from any dir
#   .\pc_datasync.py jobs <Tab>                            this PC's job ids
#   python pc_datasync.py env push <Tab>                   the managed env var names (envvars.VARS)
#
# The values come from the tool's own files: datasync/items.json and extraction_stamp.py's data
# sets (the items), {my_notes_path}/env/pc_labels.txt (the PCs), the HDDs mounted here
# (.pc_datasync/hdd.json) and every HDD the tracking repo has a scan of (C:/local/datasync/repo,
# or PC_DATASYNC_DIR), jobs.json (the job ids), datasync/envvars.py's VARS table (the env var
# names only, never a value). The launcher is -Named: python's own completion
# stays for the other scripts of scripts/bg. The .zsh twin reads the same files on Linux.

Import-CustomCompletionFile 'check_connections'   # Get-CheckConnectionsNames
$pcDatasyncScript = 'pc_datasync.py'
$pcDatasyncMarkers = @($pcDatasyncScript, 'datasync/items.json')
$pcDatasyncHddFile = '.pc_datasync/hdd.json'

# The tool's dir: the root found (the cwd or a path on the line), else {my_notes_path}/scripts/bg
function Get-PcDatasyncRoot {
    param($ctx)
    if ($ctx.Root) { return $ctx.Root }
    if ($env:my_notes_path) {
        $dir = Join-Path $env:my_notes_path 'scripts/bg'
        if (Test-Path -LiteralPath (Join-Path $dir $pcDatasyncScript)) { return $dir }
    }
    return $null
}

# This PC's datasync dir, as env.datasync_dir(): PC_DATASYNC_DIR, else <local root>/datasync
function Get-PcDatasyncDir {
    if ($env:PC_DATASYNC_DIR) { return $env:PC_DATASYNC_DIR }
    $local = if ($env:PC_DATASYNC_LOCAL_ROOT) { $env:PC_DATASYNC_LOCAL_ROOT } else { 'C:/local' }
    Join-Path $local 'datasync'
}

# Every item key: the families (wow-data, wow-wtf, ...) and their variants (wow-wtf:tbc;
# wow-data:<set>_win / _linux from extraction_stamp.py's DATA_SETS and OS_COPY_SUFFIX, plus any_os)
function Get-PcDatasyncItems {
    param($ctx, [string[]]$Skip = @())
    $root = Get-PcDatasyncRoot $ctx
    if (-not $root) { return }
    $itemsFile = if ($env:PC_DATASYNC_ITEMS) { $env:PC_DATASYNC_ITEMS } else { Join-Path $root 'datasync/items.json' }
    $stampFile = Join-Path (Split-Path -Parent $root) 'wow/extraction_stamp.py'
    $values = Get-CustomCompletionCached "pc_datasync|items|$itemsFile" @($itemsFile, $stampFile) {
        if (-not (Test-Path -LiteralPath $itemsFile)) { return }
        $registry = [IO.File]::ReadAllText($itemsFile) | ConvertFrom-Json
        $sets = @()
        $suffixes = @('_win', '_linux')
        if (Test-Path -LiteralPath $stampFile) {
            $text = [IO.File]::ReadAllText($stampFile)
            if ($text -match '(?s)\nDATA_SETS = \((.*?)\n\)') {
                $sets = @([regex]::Matches($Matches[1], '\(\s*"(\w+)"') | ForEach-Object { $_.Groups[1].Value })
            }
            if ($text -match 'OS_COPY_SUFFIX = \{([^}]*)\}') {
                $suffixes = @([regex]::Matches($Matches[1], '"(_\w+)"') | ForEach-Object { $_.Groups[1].Value })
            }
        }
        foreach ($item in $registry.items) {
            $title = if ($item.title) { $item.title } else { $item.key }
            $variants = @()
            if ($item.variants) { $variants = @($item.variants.PSObject.Properties.Name) }
            if ($item.variants_from) {
                $variants = @(foreach ($set in $sets) { foreach ($suffix in $suffixes) { "$set$suffix" } }) +
                    @($item.any_os | Where-Object { $_ })
            }
            if ($variants.Count) {
                New-CompletionValue $item.key "every $title"
                foreach ($variant in $variants) { New-CompletionValue "$($item.key):$variant" "$($title): $variant" }
            } else {
                New-CompletionValue $item.key $title
            }
        }
    }
    $values | Where-Object { $Skip -notcontains $_.Value }
}

# The PCs of {my_notes_path}/env/pc_labels.txt (`<hash> -> <label> (<computer>)` under `windows:` /
# `linux:`): the label, and the computer name where it differs; lines without a computer name (old
# PCs) are left out
function Get-PcDatasyncPcs {
    param($ctx)
    $labelsFile = if ($env:my_notes_path) { Join-Path $env:my_notes_path 'env/pc_labels.txt' }
    if (-not $labelsFile -or -not (Test-Path -LiteralPath $labelsFile)) { return }
    Get-CustomCompletionCached "pc_datasync|pcs|$labelsFile" @($labelsFile) {
        $os = ''
        foreach ($line in [IO.File]::ReadLines($labelsFile)) {
            if ($line -match '^\s*(\w+):\s*$') { $os = $Matches[1]; continue }
            if ($line -notmatch '->\s*(.+?)\s*\(([^)]+)\)\s*$') { continue }
            $label = $Matches[1]
            $computer = $Matches[2]
            New-CompletionValue $label "$computer, $os"
            if ($computer -ne $label) { New-CompletionValue $computer "$label, $os" }
        }
    }
}

# The HDD names: the ones mounted here (hdd.json on a fixed / removable drive; network drives are
# never asked, they hang when offline) and every HDD the tracking repo holds a scan of
# (scans/hdd.<name>.tsv on any branch, cached until a ref moves)
function Get-PcDatasyncHdds {
    $names = [ordered]@{}
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.DriveType -ne 'Fixed' -and $drive.DriveType -ne 'Removable') { continue }
        $file = Join-Path $drive.RootDirectory.FullName $pcDatasyncHddFile
        if (-not (Test-Path -LiteralPath $file)) { continue }
        try { $name = ([IO.File]::ReadAllText($file) | ConvertFrom-Json).name } catch { continue }
        if ($name) { $names[$name] = "mounted at $($drive.Name)" }
    }
    $repo = Join-Path (Get-PcDatasyncDir) 'repo'
    if ((Test-Path -LiteralPath $repo) -and (Get-Command git -ErrorAction SilentlyContinue)) {
        $refs = @(Get-ChildItem -LiteralPath (Join-Path $repo 'refs') -Recurse -File -ErrorAction SilentlyContinue |
            ForEach-Object FullName) + @(Join-Path $repo 'packed-refs')
        $known = Get-CustomCompletionCached "pc_datasync|hdds|$repo" $refs {
            git --git-dir $repo log --all --format= --name-only -- scans/ 2>$null |
                ForEach-Object { if ($_ -match '^scans/hdd\.(.+)\.tsv$') { $Matches[1] } } | Sort-Object -Unique
        }
        foreach ($name in $known) { if (-not $names.Contains($name)) { $names[$name] = 'known to the tracking repo' } }
    }
    foreach ($name in $names.Keys) { New-CompletionValue "hdd:$name" $names[$name] }
}

# A location: local, a PC, hdd:<name>; -Ref adds the wow_addons checkout (ref, ref@<pc>)
function Get-PcDatasyncLocations {
    param($ctx, [switch]$Ref, [switch]$NoLocal)
    if (-not $NoLocal) { New-CompletionValue 'local' 'this PC''s own copy' }
    $pcs = @(Get-PcDatasyncPcs $ctx)
    $pcs
    Get-PcDatasyncHdds
    if ($Ref) {
        New-CompletionValue 'ref' 'the wow_addons checkout on this PC (read only)'
        foreach ($pc in $pcs) { New-CompletionValue "ref@$($pc.Value)" "the wow_addons checkout on $($pc.Value)" }
    }
}

# This PC's jobs (jobs.json): id, state, what
function Get-PcDatasyncJobs {
    $file = Join-Path (Get-PcDatasyncDir) 'jobs.json'
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "pc_datasync|jobs|$file" @($file) {
        try { $jobs = ([IO.File]::ReadAllText($file) | ConvertFrom-Json).jobs } catch { return }
        foreach ($job in $jobs) { New-CompletionValue $job.id "$($job.state)  $($job.what)" }
    }
}

# The mounted drives `hdd name` can name (D: and up, fixed / removable): label and free space
function Get-PcDatasyncDrives {
    $system = $env:SystemDrive
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.DriveType -ne 'Fixed' -and $drive.DriveType -ne 'Removable') { continue }
        $letter = $drive.Name.TrimEnd('\')
        if ($letter -eq $system -or -not $drive.IsReady) { continue }
        New-CompletionValue $letter ("{0}, {1:N1} GB free" -f $drive.VolumeLabel, ($drive.AvailableFreeSpace / 1GB))
    }
}

# The managed env var names: datasync/envvars.py's VARS lines (`Var("NAME", ...)`, or a *_NAME
# constant of the file), each with what it is (pc_remote restarts, the phone's apps, derived)
function Get-PcDatasyncEnvNames {
    param($ctx)
    $root = Get-PcDatasyncRoot $ctx
    if (-not $root) { return }
    $file = Join-Path $root 'datasync/envvars.py'
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "pc_datasync|envnames|$file" @($file) {
        $text = [IO.File]::ReadAllText($file)
        $constants = @{}
        foreach ($m in [regex]::Matches($text, '(?m)^([A-Z_]+_NAME) = "([^"]+)"')) { $constants[$m.Groups[1].Value] = $m.Groups[2].Value }
        foreach ($m in [regex]::Matches($text, '(?m)^\s+Var\((?:"([^"]+)"|([A-Z_]+))([^\r\n]*)')) {
            $name = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $constants[$m.Groups[2].Value] }
            if (-not $name) { continue }
            $rest = $m.Groups[3].Value
            $what = @(if ($rest -match 'phone=True') { 'PCs and the phone''s apps' } else { 'PCs only' })
            if ($rest -match 'RESTART_PC_REMOTE') { $what += 'pc_remote restarts' }
            if ($rest -match 'derive=') { $what += 'derived when unset' }
            New-CompletionValue $name ($what -join ', ')
        }
    }
}

# How many bare words the subcommand's line has before the word, and whether an option is on it
function Get-PcDatasyncBareCount { param($ctx) @(Get-CustomCompletionBareWords $ctx.Spec $ctx.Words).Count }
function Test-PcDatasyncOption {
    param($ctx, [string]$Name)
    [bool](@($ctx.Words | Where-Object { $_ -ceq $Name -or $_ -clike "$Name=*" }).Count)
}

$pcDatasyncItemOption = @{ Long = 'item'; Arg = 'item'; Help = 'an item (as the positional)'; Repeat = $true }
$pcDatasyncCounts = [ordered]@{ '0' = 'all'; '20' = '20'; '100' = '100' }

Register-CustomCompletion @{
    Commands          = @('pc_datasync')
    ProjectMarker     = $pcDatasyncMarkers
    Title             = 'pc_datasync'
    Launchers         = @(New-PythonLauncher -Script $pcDatasyncScript -Named)
    DefaultSubcommand = 'status'
    # add_common: every subcommand has them
    Options           = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the subcommand''s help' }
        @{ Long = 'show-cmd'; Help = 'print the equivalent shell commands instead of running anything' }
        @{ Long = 'cmd-shell'; Arg = 'shell'; Help = 'the shell for --show-cmd' }
        @{ Short = 'y'; Long = 'yes'; Help = 'answer yes to the confirmation (unattended runs)' }
        @{ Short = 'v'; Long = 'verbose'; Help = 'also list what is skipped and why' }
        @{ Short = 'q'; Long = 'quiet'; Help = 'no progress line while scanning' }
    )
    Values            = @{
        item     = { param($ctx) Get-PcDatasyncItems $ctx }
        location = { param($ctx) Get-PcDatasyncLocations $ctx }
        pc       = { param($ctx) Get-PcDatasyncPcs $ctx }
        shell    = [ordered]@{ powershell = 'PowerShell (the default on Windows)'; bash = 'bash (the default elsewhere)' }
        count    = $pcDatasyncCounts
    }
    Subcommands       = [ordered]@{
        status = @{
            Help       = 'every item at every location known, grouped and compared (the default)'
            Options    = @(
                $pcDatasyncItemOption
                @{ Long = 'json'; Help = 'the status as json (what /datasync/status answers the app)' }
            )
            Positional = @{ Arg = 'item' }
        }
        scan   = @{
            Help       = 'scan this PC''s copies, the mounted HDDs and the wow_addons checkout (--pc: another PC)'
            Options    = @(
                $pcDatasyncItemOption
                @{ Long = 'loc'; Arg = 'scanloc'; Help = 'only this location (a PC or an HDD elsewhere: a job there)'; Repeat = $true }
                @{ Long = 'no-hdd'; Help = 'leave the HDDs out' }
                @{ Long = 'no-ref'; Help = 'leave the wow_addons checkout out' }
                @{ Long = 'pc'; Arg = 'otherpc'; Help = 'scan on another PC, then fetch its branch'; Repeat = $true }
            )
            Positional = @{ Arg = 'item' }
            Values     = @{
                scanloc = { param($ctx) Get-PcDatasyncLocations $ctx; New-CompletionValue 'ref' 'the wow_addons checkout' }
                otherpc = { param($ctx) Get-PcDatasyncPcs $ctx }
            }
        }
        fetch  = @{
            Help       = 'the other PCs'' tracking branches into refs/peers/* (their scans)'
            Options    = @(
                $pcDatasyncItemOption
                @{ Long = 'rescan'; Help = 'ask every PC that answers to scan first' }
                @{ Long = 'pc'; Arg = 'pc'; Help = 'only this PC'; Repeat = $true }
            )
            Positional = @{ Arg = 'item' }
        }
        diff   = @{
            Help       = 'two copies of an item compared file by file: <item> [<location> [<location>]]'
            Options    = @(
                $pcDatasyncItemOption
                @{ Long = 'loc'; Arg = 'refloc'; Help = 'a location (as the positionals)'; Repeat = $true }
                @{ Long = 'content'; Help = 'the text changes of the differing files' }
                @{ Short = 'n'; Long = 'limit'; Arg = 'count'; Help = 'files listed per kind (0 = all)' }
                @{ Long = 'with'; Arg = 'item'; Help = 'compare with another item (wow-data:mangos_tbc_linux)' }
                @{ Long = 'by-dir'; Help = 'counts per top-level dir' }
                @{ Long = 'all'; Help = 'every file, and whole content diffs' }
                @{ Short = 'U'; Long = 'context'; Arg = 'lines'; Help = '--content: lines of context' }
                @{ Long = 'secrets'; Help = '--content: print keys, tokens and passwords as they are (default <hidden N>)' }
                @{ Long = 'json'; Help = 'the comparisons as json, -n files per kind (what /datasync/diff answers the app)' }
            )
            Positional = @{ Arg = 'diffarg'; Max = 3 }
            Values     = @{
                refloc  = { param($ctx) Get-PcDatasyncLocations $ctx -Ref }
                diffarg = {
                    param($ctx)
                    if ((Get-PcDatasyncBareCount $ctx) -eq 0 -and -not (Test-PcDatasyncOption $ctx '--item')) { Get-PcDatasyncItems $ctx }
                    else { Get-PcDatasyncLocations $ctx -Ref }
                }
                lines   = [ordered]@{ '3' = '3 (the default)'; '10' = '10'; '0' = 'none' }
            }
        }
        sync   = @{
            Help       = 'one item (or a file / dir of it) from one location to another: <item> [<from> [<to>]]'
            Options    = @(
                $pcDatasyncItemOption
                @{ Long = 'from'; Arg = 'location'; Help = 'the source: a PC (local: this one), hdd:<name>' }
                @{ Long = 'to'; Arg = 'location'; Help = 'the destination, the same way' }
                @{ Long = 'path'; Arg = 'path'; Help = 'only this file or subdir of the item' }
                @{ Long = 'into'; Arg = 'into'; Help = 'collections: into this subdir at the destination (. = the top)' }
                @{ Long = 'replace'; Help = 'add / config: replace the differing files too (the old to the trash)' }
                @{ Long = 'source-pc'; Arg = 'pc'; Help = 'local-config HDD -> this PC: whose files' }
                @{ Long = 'in-place'; Help = 'wow-data: change only what differs, no staged copy' }
                @{ Short = 'n'; Long = 'dry-run'; Help = 'print the plan only, write nothing' }
                @{ Long = 'all'; Help = 'list every file of the plan' }
            )
            Positional = @{ Arg = 'syncarg'; Max = 3 }
            Values     = @{
                syncarg = {
                    param($ctx)
                    if ((Get-PcDatasyncBareCount $ctx) -eq 0 -and -not (Test-PcDatasyncOption $ctx '--item')) { Get-PcDatasyncItems $ctx }
                    else { Get-PcDatasyncLocations $ctx }
                }
                into    = [ordered]@{ '.' = 'the top level' }
            }
        }
        trash  = @{
            Help       = 'what the syncs moved to the trash: trash [list], trash purge'
            Options    = @(
                @{ Long = 'item'; Arg = 'item'; Help = 'only this item''s batches'; Repeat = $true }
                @{ Long = 'loc'; Arg = 'location'; Help = 'only this location''s'; Repeat = $true }
                @{ Long = 'older'; Arg = 'age'; Help = 'only batches older than this' }
                @{ Long = 'all'; Help = 'with -v: every file of a batch' }
                @{ Long = 'pc'; Arg = 'pc'; Help = 'another PC: its trash and its HDDs'' (a job there; purge asks here)' }
            )
            Positional = @{ Arg = 'trasharg' }
            Values     = @{
                trasharg = {
                    param($ctx)
                    if ((Get-PcDatasyncBareCount $ctx) -eq 0) {
                        New-CompletionValue 'list' 'the batches (the default)'
                        New-CompletionValue 'purge' 'delete batches (asks first)'
                    }
                    Get-PcDatasyncItems $ctx
                }
                age      = [ordered]@{ '30d' = '30 days'; '2w' = '2 weeks'; '12h' = '12 hours'; '90m' = '90 minutes' }
            }
        }
        hdd    = @{
            Help       = 'the HDDs mounted here; hdd name <drive> [<name>] names one (--pc: on another PC)'
            Options    = @(
                @{ Long = 'pc'; Arg = 'pc'; Help = 'another PC: its mounted HDDs, or name one there (a job there)' }
                @{ Long = 'mount'; Arg = 'drive'; Help = 'name: the drive or mount (as the positional)' }
                @{ Long = 'name'; Arg = 'hddname'; Help = 'name: the HDD''s name (as the positional)' }
            )
            Positional = @{ Arg = 'hddarg'; Max = 3 }
            Values     = @{
                drive   = { Get-PcDatasyncDrives }
                hddname = '<name>'
                hddarg = {
                    param($ctx)
                    $bare = @(Get-CustomCompletionBareWords $ctx.Spec $ctx.Words)
                    if ($bare.Count -eq 0) { New-CompletionValue 'name' 'name an HDD (writes <drive>/.pc_datasync/hdd.json)' }
                    elseif ($bare.Count -eq 1) { Get-PcDatasyncDrives }
                    elseif ($bare.Count -eq 2) {
                        # the proposed name: the drive's own, else its volume label as a name
                        $root = $ctx.Words[$bare[1]].TrimEnd('\', '/') + '\'
                        $file = Join-Path $root $pcDatasyncHddFile
                        $name = ''
                        if (Test-Path -LiteralPath $file) { try { $name = ([IO.File]::ReadAllText($file) | ConvertFrom-Json).name } catch { } }
                        if (-not $name) {
                            try { $name = (([IO.DriveInfo]::new($root)).VolumeLabel.ToLower() -replace '[^a-z0-9.]+', '_').Trim('_') } catch { }
                        }
                        if ($name) { New-CompletionValue $name 'the proposed name' }
                    }
                }
            }
        }
        config = @{
            Help       = 'this PC''s settings; config <item> <dir> sets an item''s dir'
            Options    = @(
                @{ Long = 'dir'; Arg = 'dir'; Help = 'the dir (as the positional)' }
                @{ Long = 'unset'; Help = 'forget the item''s dir on this PC' }
            )
            Positional = @{ Arg = 'configarg'; Max = 2 }
            Values     = @{
                # the item, then its dir (none: the shell's own path completion)
                configarg = { param($ctx) if ((Get-PcDatasyncBareCount $ctx) -eq 0) { Get-PcDatasyncItems $ctx -Skip 'local-config' } }
                dir       = '<dir>'
            }
        }
        items  = @{
            Help       = 'where each item is on this PC and the mounted HDDs'
            Options    = @($pcDatasyncItemOption)
            Positional = @{ Arg = 'item' }
        }
        log    = @{
            Help       = 'an item''s history in the tracking repo: every version, what changed'
            Options    = @(
                $pcDatasyncItemOption
                @{ Long = 'loc'; Arg = 'refloc'; Help = 'only this location'; Repeat = $true }
                @{ Short = 'n'; Long = 'max-count'; Arg = 'count'; Help = 'versions per location (0 = all)' }
                @{ Short = 'p'; Long = 'paths'; Help = 'list the changed paths' }
                @{ Long = 'all-paths'; Help = 'with --paths: every changed path' }
            )
            Positional = @{ Arg = 'item' }
            Values     = @{ refloc = { param($ctx) Get-PcDatasyncLocations $ctx -Ref } }
        }
        repo   = @{
            Help       = 'the tracking repo: path, size, commits, peers; repo gc packs it'
            Positional = @{ Arg = 'repoaction'; Max = 1 }
            Values     = @{ repoaction = [ordered]@{ gc = 'pack the tracking repo' } }
        }
        jobs   = @{
            Help       = 'the scans / syncs pc_remote ran here as jobs; jobs <id> shows one (--pc: another PC''s)'
            Options    = @(
                @{ Long = 'pc'; Arg = 'pc'; Help = 'another PC''s jobs' }
                @{ Short = 'n'; Long = 'lines'; Arg = 'count'; Help = 'with an id: the last lines of its output (0 = all kept)' }
            )
            Positional = @{ Arg = 'job'; Max = 1 }
            Values     = @{ job = { param($ctx) if (-not (Test-PcDatasyncOption $ctx '--pc')) { Get-PcDatasyncJobs } } }
        }
        peers  = @{
            Help = 'every PC on the tailnet and what its pc_remote answers'
        }
        'check-config' = @{
            Help    = 'test every connection string in config.txt / sqls_config.txt (check_connections.py): here, --pc / --all elsewhere'
            Options = @(
                @{ Long = 'pc'; Arg = 'otherpc'; Help = 'on another PC (a job there, its own files)'; Repeat = $true }
                @{ Long = 'all'; Help = 'this PC and every PC that answers' }
                @{ Long = 'remote'; Help = 'also log in to servers that aren''t the PC itself' }
                @{ Long = 'only'; Arg = 'entry'; Help = 'only entries whose name, database or file name matches (glob)'; Repeat = $true }
                @{ Short = 'p'; Long = 'problems'; Help = 'this PC alone: only what isn''t ok' }
                @{ Long = 'json'; Help = 'as json' }
            )
            Values  = @{
                otherpc = { param($ctx) Get-PcDatasyncPcs $ctx }
                entry   = { param($ctx) if (Get-Command Get-CheckConnectionsNames -ErrorAction SilentlyContinue) { Get-CheckConnectionsNames } }
            }
        }
        env    = @{
            Help       = 'the managed env vars (tokens, ntfy topics) across the PCs and the phone''s apps: env [status], env push <name>..., env phone'
            Options    = @(
                @{ Long = 'name'; Arg = 'envname'; Help = 'push: a name (as the positionals)'; Repeat = $true }
                @{ Long = 'pcs'; Arg = 'pc'; Help = 'status: only these PCs (repeatable, or comma separated)'; Repeat = $true }
                @{ Long = 'phone'; Help = 'status / push: the phone''s apps too, through the PC it is plugged into' }
                @{ Long = 'phone-pc'; Arg = 'pc'; Help = 'the PC the phone is plugged into (default this PC)' }
                @{ Long = 'serial'; Arg = 'serial'; Help = 'the phone''s adb serial (default the one phone connected)' }
                @{ Long = 'from'; Arg = 'pc'; Help = 'push: the PC whose value is right' }
                @{ Long = 'to'; Arg = 'envtarget'; Help = 'push: the PCs to fix (repeatable, or comma separated), or all'; Repeat = $true }
                @{ Short = 'n'; Long = 'dry-run'; Help = 'push: what would change on each target, nothing written' }
                @{ Long = 'json'; Help = 'status / phone: as json (fingerprints, never values)' }
            )
            Positional = @{ Arg = 'envarg' }
            Values     = @{
                # the action first, then (push) the names
                envarg    = {
                    param($ctx)
                    $bare = @(Get-CustomCompletionBareWords $ctx.Spec $ctx.Words)
                    if ($bare.Count -eq 0) {
                        New-CompletionValue 'status' 'every name on every PC (the default)'
                        New-CompletionValue 'push' 'a PC''s value to other PCs and the phone (asks first)'
                        New-CompletionValue 'phone' 'the phone plugged in here: its apps against this PC'
                    }
                    elseif ($ctx.Words[$bare[0]] -eq 'push') { Get-PcDatasyncEnvNames $ctx }
                }
                envname   = { param($ctx) Get-PcDatasyncEnvNames $ctx }
                envtarget = { param($ctx) New-CompletionValue 'all' 'every PC that answers'; Get-PcDatasyncPcs $ctx }
                serial    = '<serial>'
            }
        }
    }
}
