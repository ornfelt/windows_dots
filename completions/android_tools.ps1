# The scripts of the Android apps in {code_root_dir}/dev/java/my_java/2026. For now geo-quiz-android's
# (GeoQuest, the phone half of the geo-quiz site): scripts\build_install.ps1, sync_data.py (the site's
# data bundle into the apk or onto the phone) and push_config.py (the target PCs, port and token onto
# the phone); md-reader-android's (Md Reader, the phone half of the md-reader site): scripts\build_install.ps1,
# sync_data.py (the note page into the apk, the notes onto the phone), push_config.py (the PCs, port and token onto
# the phone), scripts\playtest.py and scripts\sync_playtest.py (drive the app on the emulator, the second one with a
# PC of its own), scripts\bench.py (how smoothly it shows a note, the statistics and the graph); ClaudeHooks' push_config.py (its secret and ntfy topic onto the phone). Also, in the 2026
# dir itself, build_android_apps.py (builds, installs and briefly tests the gfx apps; --apps takes 'all'
# or the app dirs of its APPS table, comma separated), build_install_apps.py (builds every app, gfx or not,
# and installs it on the phone; --apps takes the app dirs), setup_android_build.py (the Gradle and SDK
# packages those builds need and this PC lacks; --install gets them), phone_ui.py (reads and taps the app in front on
# the phone, one step a run) and kill_adb.ps1 (lists the adb processes, kills
# them after a yes; Windows only, so no .zsh twin). The .zsh twin (android_tools.zsh) covers the other apps' scripts on Linux; the
# completions-sweep adds them here. The shape is described in _lib.ps1; the options are read from each
# script's own param() block / argparse (_scripts.ps1, cached until the script changes).
#
#   scripts\build_install.ps1 -<Tab>            the options (the positional: the project dir)
#   scripts\build_install.ps1 -Variant <Tab>    debug / release
#   scripts\build_install.ps1 -Serial <Tab>     the devices of a running adb
#   python sync_data.py --<Tab>                 --assets, --push, --fixtures, --check, ...
#   python sync_data.py --serial <Tab>          the devices of a running adb
#   python scripts\playtest.py --only <Tab>     md-reader-android's checks: library / place / bar / ... (a,b too);
#                                              geo-quiz-android's dialogs: gameover / leave / clear
#   python scripts\sync_playtest.py --only <Tab>  its checks with a PC: update / save / lost / ... (a,b too)
#   python scripts\bench.py --only <Tab>        reading / statistics / graph (a,b too); --slower: 1 / 4 / 6
#   python push_config.py --via <Tab>           auto / internal / external
#   python push_config.py --port <Tab>          pc_remote's port
#   python push_config.py --ntfy <Tab>          on / off / keep (in a ClaudeHooks clone)
#   python build_android_apps.py --<Tab>        --apps, --sync, --install, --smoke, --host, --backend, ...
#   python build_android_apps.py --apps <Tab>   all / gfx-android / blackhole-android / ... (a,b: comma list)
#   python build_android_apps.py --backend <Tab>  gles3 / vk / both
#   python build_install_apps.py --apps <Tab>   PcRemote / geo-quiz-android / wc-android / ... (a,b: comma list)
#   python build_install_apps.py --serial <Tab> the devices of a running adb
#   python setup_android_build.py --<Tab>       --apps, --install, --sdk, --java-home, ...; --apps as above
#   python phone_ui.py <Tab>                    nodes / tap / scroll-to / start / back / shot
#   python phone_ui.py start <Tab>              the applicationIds of the apps here
#   kill_adb -<Tab>                             -Adb, -Name, -Yes, -List, -NoKillServer, -Debug
#   kill_adb -Name <Tab>                        adb / fastboot
#
# PcRemote has a build_install.ps1 and a push_config.py too, with other args: these complete only in a
# clone of geo-quiz-android or md-reader-android (their markers), PcRemote's keep the plain file completion. No helper offers a
# host address, a PC name or the token.

$geoQuizAppMarker = @('sync_data.py', 'push_config.py', 'app/src/main/java/com/jonas/geoquiz')
$mdReaderAppMarker = @('sync_data.py', 'scripts/playtest.py', 'app/src/main/java/com/jonas/mdreader')
$geoQuizAppPort = [ordered]@{ '8799' = 'pc_remote''s port' }
$androidEmulatorSerial = 'emulator-5554'

# -Serial / --serial: the devices of an adb server that runs already (never started for a Tab), else the
# first emulator's serial
function Get-AndroidSerials {
    $adb = Get-Process adb -ErrorAction SilentlyContinue | Where-Object Path | Select-Object -First 1 -ExpandProperty Path
    $found = @(if ($adb) {
        & $adb devices -l 2>$null | Select-Object -Skip 1 | ForEach-Object {
            if ($_ -match '^(\S+)\s+(device|offline|unauthorized)\b(.*)$') {
                $serial, $state, $rest = $Matches[1], $Matches[2], $Matches[3]
                $about = if ($rest -match 'model:(\S+)') { "$($Matches[1]) ($state)" } else { $state }
                New-CompletionValue $serial $about
            }
        }
    })
    if ($found.Count) { $found } else { New-CompletionValue $androidEmulatorSerial 'the first emulator' }
}

# One spec per script, its args read from the script in the root found
function Register-GeoQuizAppScript {
    param([string]$Source, [hashtable]$Values, [switch]$Python, [string[]]$Marker = $geoQuizAppMarker, [string]$App = 'geo-quiz-android')
    $name = [IO.Path]::GetFileNameWithoutExtension($Source)
    $spec = @{
        Commands      = @($name)
        ProjectMarker = $Marker
        RequireRoot   = $true
        IgnoreCase    = -not $Python
        Title         = "$App $name"
        Source        = $Source
        SourceInRoot  = $true
        GivenValues   = $Values
        GivenHelp     = @{}
        GivenOptions  = @()
        Load          = $ScriptSpecLoad
    }
    if ($Python) { $spec.Launchers = @(New-PythonLauncher -Script (Split-Path $Source -Leaf) -Named) }
    Register-CustomCompletion $spec
}

$serialValues = { Get-AndroidSerials }
Register-GeoQuizAppScript 'scripts/build_install.ps1' @{
    Path    = '<dir>'
    Project = '<dir>'
    Gradle  = '<file>'
    Serial  = $serialValues
}
Register-GeoQuizAppScript 'sync_data.py' -Python @{
    site_pos = '<dir>'
    site     = '<dir>'
    serial   = $serialValues
}
Register-GeoQuizAppScript 'push_config.py' -Python @{
    pcremote_pos = '<dir>'
    pcremote     = '<dir>'
    serial       = $serialValues
    port         = $geoQuizAppPort
}

$geoQuizAppChecks = { param($ctx) if ($ctx.Root) { Get-PyTable (Join-Path $ctx.Root 'scripts/playtest.py') 'CHECKS' | ForEach-Object { New-CompletionValue $_.Value "the $($_.Value) dialog" } } }
Register-GeoQuizAppScript 'scripts/playtest.py' -Python @{
    emulator     = $serialValues
    serial       = $serialValues
    only         = New-CommaListSource $geoQuizAppChecks
    shots        = '<dir>'
    screen       = [ordered]@{ '640x1400@320' = 'a narrow phone'; '1080x2340@480' = 'the phone' }
    'font-scale' = [ordered]@{ '1.3' = 'large letters'; '2' = 'the largest' }
}

# md-reader-android's: the same shape, found by its own markers. playtest.py --only: its CHECKS
$mdReaderApp = @{ Marker = $mdReaderAppMarker; App = 'md-reader-android' }
Register-GeoQuizAppScript 'scripts/build_install.ps1' @{
    Path    = '<dir>'
    Project = '<dir>'
    Gradle  = '<file>'
    Serial  = $serialValues
} @mdReaderApp
Register-GeoQuizAppScript 'sync_data.py' -Python @{
    site_dir = '<dir>'
    site     = '<dir>'
    notes    = '<dir>'
    serial   = $serialValues
} @mdReaderApp
Register-GeoQuizAppScript 'push_config.py' -Python @{
    pcremote_pos = '<dir>'
    pcremote     = '<dir>'
    serial       = $serialValues
    port         = $geoQuizAppPort
} @mdReaderApp
$mdReaderAppChecks = { param($ctx) if ($ctx.Root) { Get-PyTable (Join-Path $ctx.Root 'scripts/playtest.py') 'CHECKS' | ForEach-Object { New-CompletionValue $_.Value "the $($_.Value) checks" } } }
$mdReaderAppScreens = { New-CompletionValue '720x1280@320' 'a small phone'; New-CompletionValue '1600x2560@320' 'a tablet' }
$mdReaderAppThemes = { New-CompletionValue 'dark' 'gruvbox dark'; New-CompletionValue 'light' 'gruvbox light' }
Register-GeoQuizAppScript 'scripts/playtest.py' -Python @{
    emulator = $serialValues
    serial   = $serialValues
    site     = '<dir>'
    only     = New-CommaListSource $mdReaderAppChecks
    shots    = '<dir>'
    themes   = New-CommaListSource $mdReaderAppThemes
    notes    = '<dir>'
    screen   = $mdReaderAppScreens
    'font-scale' = [ordered]@{ '1.3' = 'large letters'; '2' = 'the largest' }
} @mdReaderApp
$mdReaderSyncChecks = { param($ctx) if ($ctx.Root) { Get-PyTable (Join-Path $ctx.Root 'scripts/sync_playtest.py') 'CHECKS' | ForEach-Object { New-CompletionValue $_.Value "the $($_.Value) checks" } } }
Register-GeoQuizAppScript 'scripts/sync_playtest.py' -Python @{
    emulator = $serialValues
    serial   = $serialValues
    site     = '<dir>'
    only     = New-CommaListSource $mdReaderSyncChecks
    shots    = '<dir>'
    theme    = $mdReaderAppThemes
} @mdReaderApp
$mdReaderBenchParts = { New-CompletionValue 'reading' 'the longest note'; New-CompletionValue 'statistics' 'the charts'; New-CompletionValue 'graph' 'the notes as a network' }
$mdReaderBenchSlower = { New-CompletionValue '1' 'the processor as it is'; New-CompletionValue '4' 'a phone in the middle of the range'; New-CompletionValue '6' 'a slow phone' }
Register-GeoQuizAppScript 'scripts/bench.py' -Python @{
    device = $serialValues
    serial = $serialValues
    site   = '<dir>'
    notes  = '<dir>'
    only   = New-CommaListSource $mdReaderBenchParts
    slower = New-CommaListSource $mdReaderBenchSlower
} @mdReaderApp

# ClaudeHooks' push_config.py: found by its own markers, so PcRemote's and geo-quiz-android's script of the
# same name keep theirs. --token / --topic get no helper (secrets).
Register-CustomCompletion @{
    Commands      = @('push_config')
    ProjectMarker = @('push_config.py', 'app/src/main/java/com/jonas/claudehooks')
    RequireRoot   = $true
    IgnoreCase    = $false
    Title         = 'ClaudeHooks push_config'
    Source        = 'push_config.py'
    SourceInRoot  = $true
    GivenValues   = @{ serial = $serialValues }
    GivenHelp     = @{}
    GivenOptions  = @()
    Load          = $ScriptSpecLoad
    Launchers     = @(New-PythonLauncher -Script 'push_config.py' -Named)
}

# build_android_apps.py in the 2026 dir: found by its own file walking up, else at its place under
# code_root_dir. --apps: 'all' or the keys of the script's APPS table, as a comma separated list
$androidAppsDir = 'dev/java/my_java/2026'
$androidAppsScript = 'build_android_apps.py'
function Get-GfxAndroidApps {
    param($ctx, [string]$Dir, [string]$Script)
    $root = if ($ctx.Root) { $ctx.Root } else { Join-Path $env:code_root_dir $Dir }
    New-CompletionValue 'all' 'every gfx app'
    Get-PyTable (Join-Path $root $Script) 'APPS' | ForEach-Object { New-CompletionValue $_.Value $_.Help }
}
$gfxAndroidAppValues = { param($ctx) Get-GfxAndroidApps $ctx $androidAppsDir $androidAppsScript }.GetNewClosure()
Register-CustomCompletion @{
    Commands      = @('build_android_apps')
    ProjectMarker = @($androidAppsScript)
    ProjectDir    = $androidAppsDir
    IgnoreCase    = $false
    Title         = 'build_android_apps'
    Source        = $androidAppsScript
    SourceInRoot  = $true
    GivenValues   = @{
        apps        = New-CommaListSource $gfxAndroidAppValues
        serial      = $serialValues
        'log-dir'   = '<dir>'
        'java-home' = '<dir>'
        adb         = '<file>'
        gradle      = '<file>'
        'gradle-prop' = [ordered]@{
            'vkProfile=true' = "wc-android: gfx's vulkan frame profile in the app's log"
            'vkDebug=true'   = "wc-android: gfx's vulkan tracing (very loud)"
        }
        keys        = [ordered]@{
            KEYCODE_B     = 'key B (a comma list sends several)'
            KEYCODE_SPACE = 'the space bar'
            KEYCODE_F     = 'key F'
            KEYCODE_P     = 'key P'
        }
        tap         = '<text>'
    }
    GivenHelp     = @{}
    GivenOptions  = @()
    Load          = $ScriptSpecLoad
    Launchers     = @(New-PythonLauncher -Script $androidAppsScript -Named)
}

# build_install_apps.py in the 2026 dir. --apps: every dir there with an app/ (or android/app/) gradle
# module, as a comma separated list
$allAppsScript = 'build_install_apps.py'
function Get-MyJavaAppDirs {
    param($ctx, [string]$Dir)
    $root = if ($ctx.Root) { $ctx.Root } else { Join-Path $env:code_root_dir $Dir }
    Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $gradle = 'app/build.gradle.kts'
        if (Test-Path -LiteralPath (Join-Path $_.FullName $gradle)) { New-CompletionValue $_.Name 'an app' }
        elseif (Test-Path -LiteralPath (Join-Path $_.FullName "android/$gradle")) { New-CompletionValue $_.Name 'a gfx app' }
    }
}
$myJavaAppValues = { param($ctx) Get-MyJavaAppDirs $ctx $androidAppsDir }.GetNewClosure()
Register-CustomCompletion @{
    Commands      = @('build_install_apps')
    ProjectMarker = @($allAppsScript)
    ProjectDir    = $androidAppsDir
    IgnoreCase    = $false
    Title         = 'build_install_apps'
    Source        = $allAppsScript
    SourceInRoot  = $true
    GivenValues   = @{
        apps        = New-CommaListSource $myJavaAppValues
        serial      = $serialValues
        'java-home' = '<dir>'
        dir         = '<dir>'
    }
    GivenHelp     = @{}
    GivenOptions  = @()
    Load          = $ScriptSpecLoad
    Launchers     = @(New-PythonLauncher -Script $allAppsScript -Named)
}

# setup_android_build.py in the 2026 dir: the same --apps
$setupBuildScript = 'setup_android_build.py'
Register-CustomCompletion @{
    Commands      = @('setup_android_build')
    ProjectMarker = @($setupBuildScript)
    ProjectDir    = $androidAppsDir
    IgnoreCase    = $false
    Title         = 'setup_android_build'
    Source        = $setupBuildScript
    SourceInRoot  = $true
    GivenValues   = @{
        apps        = New-CommaListSource $myJavaAppValues
        sdk         = '<dir>'
        'java-home' = '<dir>'
        dir         = '<dir>'
    }
    GivenHelp     = @{}
    GivenOptions  = @()
    Load          = $ScriptSpecLoad
    Launchers     = @(New-PythonLauncher -Script $setupBuildScript -Named)
}

# The applicationIds of the apps in the 2026 dir (their gradle files), the app dir as the help, and
# a debug build's id when it has a suffix (the journal apps install as <id>.debug): phone_ui.py
# start, and apps_remote.py --package (pc_remote.ps1)
function Get-MyJavaAppPackages {
    if (-not $env:code_root_dir) { return }
    $dir = Join-Path $env:code_root_dir $androidAppsDir
    $files = @(Get-ChildItem -Path (Join-Path $dir '*/app/build.gradle.kts'), (Join-Path $dir '*/android/app/build.gradle.kts') -ErrorAction SilentlyContinue |
        ForEach-Object FullName)
    if (-not $files.Count) { return }
    Get-CustomCompletionCached "android_tools|packages|$dir" $files {
        foreach ($file in $files) {
            $text = [IO.File]::ReadAllText($file)
            $m = [regex]::Match($text, 'applicationId\s*=?\s*"([^"]+)"')
            if (-not $m.Success) { continue }
            $app = ($file.Substring($dir.Length).TrimStart('\', '/') -split '[\\/]')[0]
            $suffix = [regex]::Match($text, '(?s)\bdebug\s*\{[^}]*?applicationIdSuffix\s*=?\s*"([^"]+)"')
            if ($suffix.Success) { New-CompletionValue ($m.Groups[1].Value + $suffix.Groups[1].Value) "$app (its debug build)" }
            New-CompletionValue $m.Groups[1].Value $app
        }
    }
}

# phone_ui.py in the 2026 dir: its step first (and start's package), then the step's options
$phoneUiSteps = [ordered]@{
    nodes       = 'the focused app''s text nodes'
    tap         = 'tap the first node with this text'
    'scroll-to' = 'swipe up until a node with this exact text shows'
    start       = 'launch an app'
    back        = 'press Back'
    shot        = 'a screenshot into a png'
}
function Get-PhoneUiWords {
    param($ctx)
    $step = $ctx.Words | Where-Object { $phoneUiSteps.Contains($_) } | Select-Object -First 1
    if (-not $step) { foreach ($name in $phoneUiSteps.Keys) { New-CompletionValue $name $phoneUiSteps[$name] } }
    elseif ($step -eq 'start') { Get-MyJavaAppPackages }
    elseif ($step -eq 'shot') { Get-PathValues $ctx.Word }
}
Register-CustomCompletion @{
    Commands      = @('phone_ui')
    ProjectMarker = @('phone_ui.py')
    ProjectDir    = $androidAppsDir
    Title         = 'phone_ui'
    Launchers     = @(New-PythonLauncher -Script 'phone_ui.py' -Named)
    Options       = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the script''s (or the step''s) help' }
        @{ Short = 's'; Long = 'serial'; Arg = 'serial'; Help = 'the adb device' }
        @{ Short = 'd'; Long = 'debug'; Aliases = @('--show-cmd'); Help = 'print the adb commands, run nothing' }
        @{ Long = 'any-app'; Help = 'also read / tap an app in front that is not one of mine' }
        @{ Short = 'f'; Long = 'filter'; Arg = 'text'; Help = 'nodes: only nodes containing this (repeatable)' }
        @{ Long = 'desc'; Help = 'tap / scroll-to: match the content description' }
        @{ Long = 'exact'; Help = 'tap: the whole text, case-sensitive' }
        @{ Long = 'tap'; Help = 'scroll-to: then tap it' }
        @{ Long = 'tries'; Arg = 'count'; Help = 'scroll-to: swipes at most' }
        @{ Long = 'crop'; Arg = 'rows'; Help = 'shot: y0:y1, only those rows' }
    )
    Positional    = @{ Arg = 'word'; Max = 2 }
    Values        = @{
        word   = { param($ctx) Get-PhoneUiWords $ctx }
        serial = $serialValues
        text   = '<text>'
        count  = [ordered]@{ '8' = '8 (the default)'; '40' = 'a long list' }
        rows   = '<y0:y1>'
    }
}

# kill_adb.ps1 in the 2026 dir: found by its own file walking up, else at its place under code_root_dir
Register-CustomCompletion @{
    Commands      = @('kill_adb')
    ProjectMarker = @('kill_adb.ps1')
    ProjectDir    = 'dev/java/my_java/2026'
    IgnoreCase    = $true
    Title         = 'kill_adb'
    Source        = 'kill_adb.ps1'
    SourceInRoot  = $true
    GivenValues   = @{
        Adb  = '<file>'
        Name = [ordered]@{ adb = 'the adb server and clients'; fastboot = 'fastboot (the bootloader tool)' }
    }
    GivenHelp     = @{}
    GivenOptions  = @()
    Load          = $ScriptSpecLoad
}
