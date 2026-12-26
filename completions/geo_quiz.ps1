# The scripts of the GeoQuest site ({code_root_dir}/dev/js/my_js/geo-quiz) that the phone app
# (geo-quiz-android, android_tools.ps1) and pc_remote's /geoquiz routes run: scripts\export-app-data.js
# (the phone's data bundle and the app's test fixtures), scripts\stats-sync.js (played games into a
# "bump stats" commit) and scripts\playtest.py (Playwright plays every map in every mode). The shape is
# described in _lib.ps1. The node scripts' options mirror their parseArgs(); playtest.py's are read from
# its argparse (_scripts.ps1). They complete in any clone of the site (its markers), from any dir.
#
#   node scripts\export-app-data.js -<Tab>          the options (the positional: the out dir)
#   node scripts\stats-sync.js <Tab>                preview / sync / check (COMMANDS and the header)
#   node scripts\stats-sync.js sync --base-commit <Tab>   the last commits of stats.json
#   python scripts\playtest.py --map <Tab>          the regions of src/data/regions.js, all / random / none
#   python scripts\playtest.py --mode <Tab>         its MODES, all / random

$geoQuizSiteMarker = @('scripts/export-app-data.js', 'scripts/stats-sync.js', 'src/data/regions.js')
$geoQuizSiteDir = 'dev/js/my_js/geo-quiz'
$geoQuizSyncScript = 'scripts/stats-sync.js'
$geoQuizStatsFile = 'stats.json'
$geoQuizHelp = @{ Short = 'h'; Long = 'help'; Help = 'the script''s help' }
$geoQuizDryRun = @{ Short = 'n'; Long = 'dry-run'; Help = 'say what would be done, change nothing' }
$geoQuizShowCmd = @{ Short = 'd'; Long = 'show-cmd'; Aliases = @('--debug'); Help = 'print the equivalent shell command and stop' }
$geoQuizJson = @{ Long = 'json'; Help = 'the result as json on stdout (the progress on stderr)' }

# The site's root for a helper: the one found, else the checkout under {code_root_dir}
function Get-GeoQuizSiteRoot {
    param($ctx)
    if ($ctx.Root) { return $ctx.Root }
    if ($env:code_root_dir) {
        $dir = Join-Path $env:code_root_dir $geoQuizSiteDir
        if (Test-Path -LiteralPath $dir) { return $dir }
    }
}

# stats-sync.js's commands: its COMMANDS, the help from its header ("//   preview  what a sync ...")
function Get-GeoQuizSyncCommands {
    param($ctx)
    $root = Get-GeoQuizSiteRoot $ctx
    if (-not $root) { return }
    $file = Join-Path $root $geoQuizSyncScript
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "geo-quiz|commands|$file" @($file) {
        $text = [IO.File]::ReadAllText($file)
        $help = @{}
        foreach ($m in [regex]::Matches($text, '(?m)^//   (\w+)  +(.+?)\s*$')) { $help[$m.Groups[1].Value] = $m.Groups[2].Value }
        if ($text -match 'const COMMANDS = \[([^\]]*)\]') {
            foreach ($m in [regex]::Matches($Matches[1], '''(\w+)''')) { New-CompletionValue $m.Groups[1].Value $help[$m.Groups[1].Value] }
        }
    }
}

# --base-commit: the last commits that changed the checkout's stats.json, with date and subject
function Get-GeoQuizStatsCommits {
    param($ctx)
    $root = Get-GeoQuizSiteRoot $ctx
    if (-not $root) { return }
    git -C $root log -n 20 --format='%h%x09%ad %s' --date=short -- $geoQuizStatsFile 2>$null | ForEach-Object {
        $sha, $subject = $_ -split "`t", 2
        New-CompletionValue $sha $subject
    }
}

# playtest.py --map: the region ids of src/data/regions.js's CONTINENTS (their English names), then
# the script's words for several
function Get-GeoQuizRegions {
    param($ctx)
    $root = Get-GeoQuizSiteRoot $ctx
    if (-not $root) { return }
    $file = Join-Path $root 'src/data/regions.js'
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "geo-quiz|regions|$file" @($file) {
        foreach ($m in [regex]::Matches([IO.File]::ReadAllText($file), "\{ id: '(\w+)', name: \{ en: '([^']+)'")) {
            New-CompletionValue $m.Groups[1].Value $m.Groups[2].Value
        }
    }
    New-CompletionValue 'all' 'every region'
    New-CompletionValue 'random' 'one at random (the default)'
    New-CompletionValue 'none' 'no games (the --regions / --sync checks only)'
}

# playtest.py --mode: its MODES, then all / random
function Get-GeoQuizModes {
    param($ctx)
    $root = Get-GeoQuizSiteRoot $ctx
    if ($root) {
        $file = Join-Path $root 'scripts/playtest.py'
        Get-PyTable $file 'MODES' | ForEach-Object { New-CompletionValue $_.Value "$($_.Value) mode" }
    }
    New-CompletionValue 'all' 'every mode'
    New-CompletionValue 'random' 'one at random (the default)'
}

Register-CustomCompletion @{
    Commands      = @('export-app-data')
    ProjectMarker = $geoQuizSiteMarker
    ProjectDir    = $geoQuizSiteDir
    RequireRoot   = $true
    Title         = 'export-app-data.js'
    Launchers     = @(New-NodeLauncher -Script 'export-app-data.js')
    Options       = @(
        $geoQuizHelp
        @{ Short = 'o'; Long = 'out'; Arg = 'out'; Help = 'the bundle dir (as the positional; default .cache/app-data/geoquest-data)' }
        @{ Short = 'f'; Long = 'fixtures'; Arg = 'fixtures'; Help = 'also write the app''s JVM test fixtures into this dir' }
        @{ Long = 'refresh-flags'; Help = 'download every flag again' }
        @{ Long = 'offline'; Help = 'no downloads: uncached flags are listed as missing' }
        @{ Long = 'force'; Help = 'export even when the inputs are unchanged' }
        @{ Short = 'c'; Long = 'check'; Help = 'is the export current? (exit 0 yes, 3 no; nothing written)' }
        $geoQuizDryRun
        $geoQuizShowCmd
        $geoQuizJson
    )
    Positional    = @{ Arg = 'out'; Max = 1; ExcludedBy = @('o', 'out') }
    Values        = @{ out = '<dir>'; fixtures = '<dir>' }
}

Register-CustomCompletion @{
    Commands      = @('stats-sync')
    ProjectMarker = $geoQuizSiteMarker
    ProjectDir    = $geoQuizSiteDir
    RequireRoot   = $true
    Title         = 'stats-sync.js'
    Launchers     = @(New-NodeLauncher -Script 'stats-sync.js')
    Options       = @(
        $geoQuizHelp
        @{ Short = 'r'; Long = 'repo'; Arg = 'repo'; Help = 'the geo-quiz dir of the checkout to sync (as the positional)' }
        @{ Short = 'g'; Long = 'games'; Arg = 'games'; Help = 'a json file of the phone''s games to apply' }
        @{ Short = 's'; Long = 'source'; Arg = 'source'; Help = 'whose games --games are, for the commit body: phone (<model>)' }
        @{ Long = 'sync-id'; Arg = 'id'; Help = 'the phone''s sync id (a retry with it applies the games once)' }
        @{ Long = 'base-commit'; Arg = 'commit'; Help = 'the commit the phone''s stats came from' }
        @{ Long = 'no-push'; Help = 'commit, do not push' }
        @{ Long = 'allow-down'; Help = 'commit totals that went down (a clear) on purpose' }
        $geoQuizDryRun
        $geoQuizShowCmd
        $geoQuizJson
    )
    Positional    = @(
        @{ Arg = 'command'; Max = 1 }
        @{ Arg = 'repo'; Max = 1; ExcludedBy = @('r', 'repo') }
    )
    Values        = @{
        command = { param($ctx) Get-GeoQuizSyncCommands $ctx }
        repo    = '<dir>'
        games   = '<file>'
        commit  = { param($ctx) Get-GeoQuizStatsCommits $ctx }
    }
}

Register-CustomCompletion @{
    Commands      = @('playtest')
    ProjectMarker = $geoQuizSiteMarker
    RequireRoot   = $true
    Title         = 'playtest.py'
    Launchers     = @(New-PythonLauncher -Script 'playtest.py' -Named)
    Source        = 'scripts/playtest.py'
    SourceInRoot  = $true
    GivenValues   = @{
        map  = { param($ctx) Get-GeoQuizRegions $ctx }
        mode = { param($ctx) Get-GeoQuizModes $ctx }
        url  = [ordered]@{ 'http://localhost:3000' = 'the dev server (the default)'; 'http://127.0.0.1:5173' = 'vite''s own default port' }
    }
    GivenHelp     = @{}
    GivenOptions  = @()
    Load          = $ScriptSpecLoad
}
