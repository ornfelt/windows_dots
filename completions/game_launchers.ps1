# The scripts that start the games: .ioq3, .ioq3rs, .openjk, .openjk_rs, .stk, .benilla, .cenilla,
# .d2x (my_scripts\<name>.ps1). Nothing runs without run as the first word (.d2x aside); the words
# after it go in any order (_words.ps1), a + starts the id Tech games' own args.
#
#   .ioq3 run vk map=<Tab>          the Quake 3 maps
#   .stk run now track=<Tab>        the tracks in stk-assets
#   .benilla run capture=<Tab>      the capture scenarios (read from the client's source)
#   .d2x game:<Tab>                 the game's screens
#   .d2x tool <Tab>                 the repo's tools\*.ps1

$GameGfxWords = [ordered]@{
    gl4 = 'gfx device OpenGL 4'; gl3 = 'gfx device OpenGL 3.3'; gles3 = 'gfx device OpenGL ES 3'; vk = 'gfx device Vulkan (vulkan)'
    d3d11 = 'gfx device Direct3D 11 (dx11)'; d3d12 = 'gfx device Direct3D 12 (dx12)'
    win32 = 'gfx window win32'; glfw = 'gfx window GLFW'; sdl = 'gfx window SDL'
}
$GameCommonWords = [ordered]@{ print = 'print the PowerShell line of this run only (onlyprint, showcmd)'; help = 'the help' }
$GameSizes = [ordered]@{ '1280x720' = '720p'; '1600x900' = '900p'; '1920x1080' = '1080p'; '2560x1440' = '1440p' }
$GameServers = [ordered]@{ localhost = 'this PC'; '127.0.0.1' = 'this PC' }

function New-GameNames { param([string[]]$Names) $table = [ordered]@{}; foreach ($name in $Names) { $table[$name] = 'map' }; $table }

# --- id Tech: ioq3, OpenJK -----------------------------------------------------------------------

$Quake3Maps = New-GameNames (@(0..19 | ForEach-Object { "q3dm$_" }) + @(1..6 | ForEach-Object { "q3tourney$_" }) + @(1..4 | ForEach-Object { "q3ctf$_" }))
$Quake3Words = Join-WordTables $GameGfxWords ([ordered]@{
    gfx = 'the gfx renderer'; opengl1 = 'the OpenGL 1 renderer'; opengl2 = 'the OpenGL 2 renderer'
    dev = 'start on q3dm0'; 'dev=' = 'start on this map', $Quake3Maps; 'map=' = 'start on this map', $Quake3Maps
    bots = 'add bots to the map'; nobots = 'no bots'; 'connect=' = 'connect to this server', $GameServers
    bench = 'the timedemo benchmark'; win = 'windowed 800x600'; qvm = 'the QVMs, not the game libraries'
    ta = 'Team Arena'; fresh = 'an empty home dir'; log = 'write qconsole.log'
}) $GameCommonWords

# The words until a + is on the line: the rest is the game's
function New-IdTechWords {
    param($Table)
    { param($ctx) if (-not @($ctx.Words -like '+*').Count) { Get-WordValues $ctx $(if ($Table -is [scriptblock]) { & $Table $ctx } else { $Table }) } }.GetNewClosure()
}
foreach ($name in 'ioq3', 'ioq3rs') { Register-WordCompletion -Name $name -First $WordRunCommands -Words (New-IdTechWords $Quake3Words) }

$JediMpMaps = New-GameNames (@(1..5 | ForEach-Object { "mp/ffa$_" }) + @(1..10 | ForEach-Object { "mp/duel$_" }) + @(1..5 | ForEach-Object { "mp/ctf$_" }) +
    @('mp/siege_hoth', 'mp/siege_desert', 'mp/siege_korriban'))
$JediSpMaps = New-GameNames (@('yavin1', 'yavin1b', 'yavin2') + @(1..6 | ForEach-Object { "academy$_" }) +
    @('sour', 'danger', 'fatal', 'inter', 'rail', 'surprise' | ForEach-Object { "t1_$_" }) + @('dpred', 'rancor', 'rogue', 'trip', 'wedge' | ForEach-Object { "t2_$_" }) +
    @('bounty', 'byss', 'hevil', 'rift', 'stamp' | ForEach-Object { "t3_$_" }) + @('hoth2', 'hoth3', 'vjun1', 'vjun2', 'vjun3', 'taspir1', 'taspir2', 'kor1', 'kor2'))
$JediOutcastMaps = New-GameNames (@('kejim_post', 'kejim_base', 'artus_mine', 'artus_detention', 'artus_topside', 'valley') +
    @('temple', 'trial', 'swamp', 'canyon', 'courtyard', 'final' | ForEach-Object { "yavin_$_" }) + @('ns_streets', 'ns_hideout', 'ns_starpad') +
    @('bespin_undercity', 'bespin_streets', 'bespin_platform', 'cairn_bay', 'cairn_assembly', 'cairn_reactor', 'cairn_dock1') +
    @('doom_comm', 'doom_detention', 'doom_shields'))

# the maps of the game on the line
$JediMaps = {
    param($ctx)
    $maps = $JediMpMaps
    if (@($ctx.Words | Where-Object { $_ -in 'sp', 'jasp', 'singleplayer' }).Count) { $maps = $JediSpMaps }
    if (@($ctx.Words | Where-Object { $_ -in 'jo', 'jk2', 'josp', 'outcast' }).Count) { $maps = $JediOutcastMaps }
    foreach ($name in $maps.Keys) { New-CompletionValue $name 'map' }
}
# the mods: the dirs with a .pk3 next to base in the home dirs
$JediMods = {
    $games = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Games'
    $found = foreach ($dir in 'OpenJK', 'OpenJK-rs') {
        if (Test-Path -LiteralPath (Join-Path $games $dir)) { Get-ChildItem -LiteralPath (Join-Path $games $dir) -Directory }
    }
    foreach ($name in $found | Where-Object { $_.Name -ne 'base' -and (Get-ChildItem -LiteralPath $_.FullName -Filter '*.pk3') } | ForEach-Object Name | Sort-Object -Unique) {
        New-CompletionValue $name 'mod'
    }
}
$JediPlayerMods = { param($ctx) New-CompletionValue 'remove' 'remove the installed ones'; Get-PathValues $ctx.Word -Dirs }
$JediWords = [ordered]@{
    mp = 'Jedi Academy multiplayer (ja)'; sp = 'Jedi Academy single player (jasp)'; jo = 'Jedi Outcast single player (jk2)'
    ded = 'the dedicated server (server)'; build = 'build it first'; 'tree=' = 'this build dir', '<dir>'
    playermods = 'install the player model mods first (pmods, mods)'; 'playermods=' = 'remove them, or install from this dir', $JediPlayerMods
    noscale = 'the mods keep their own size'; rend2 = 'the rend2 renderer'; vanilla = 'the vanilla renderer'
    japp = 'the JA+ mod (japlus)'; 'mod=' = 'this mod', $JediMods; win = 'windowed'; full = 'fullscreen'
    'size=' = 'the window size', $GameSizes; nosound = 'no sound'; dev = 'start on the dev map'
    'dev=' = 'start on this map', $JediMaps; 'map=' = 'start on this map', $JediMaps; bots = 'add bots to the map'; nobots = 'no bots'
    'connect=' = 'connect to this server', $GameServers; fresh = 'an empty home dir'; log = 'write qconsole.log'
}
Register-WordCompletion -Name openjk -First $WordRunCommands -Words (New-IdTechWords (Join-WordTables $JediWords ([ordered]@{
    'config=' = 'this build config', ([ordered]@{ Debug = ''; Release = ''; RelWithDebInfo = ''; MinSizeRel = '' })
    install = 'install even when it is up to date'; noinstall = 'do not install a newer build'; yes = 'extract missing game data without asking'
}) $GameCommonWords))
Register-WordCompletion -Name openjk_rs -First $WordRunCommands -Words (New-IdTechWords (Join-WordTables $JediWords ([ordered]@{
    sharedhome = 'the home dir of the C build (sharehome, chome)'; 'home=' = 'this home dir', '<dir>'
}) $GameCommonWords))

# --- SuperTuxKart --------------------------------------------------------------------------------

function Get-StkDir {
    param([string[]]$Names)
    foreach ($name in $Names) {
        $dir = Resolve-ScriptPath "{code_root_dir}/dev/cpp/$name"
        if (Test-Path -LiteralPath $dir) { return $dir }
    }
}
$StkAssetDirs = 'stk/stk-assets', 'stk-assets', 'stk/supertuxkart-assets', 'supertuxkart-assets'
$StkWords = Join-WordTables ([ordered]@{
    now = 'start a race right away'; race = 'the same, without ready-set-go and the music'
    'track=' = 'the track', { $dir = Get-StkDir $StkAssetDirs; if ($dir) { Get-ChildDirValues (Join-Path $dir 'tracks') -Help 'track' } }
    'kart=' = 'the kart', { $dir = Get-StkDir $StkAssetDirs; if ($dir) { Get-ChildDirValues (Join-Path $dir 'karts') -Help 'kart' } }
    'gp=' = 'a Grand Prix'; 'karts=' = 'how many karts', ([ordered]@{ '1' = 'alone'; '4' = ''; '8' = ''; '12' = '' })
    'laps=' = 'how many laps', ([ordered]@{ '1' = ''; '3' = ''; '5' = '' }); reverse = 'the track backwards'
    'mode=' = 'the race mode', ([ordered]@{ normal = 'a race'; tt = 'time trial'; battle = ''; soccer = ''; ftl = 'follow the leader'; ctf = 'capture the flag' })
    'difficulty=' = 'the difficulty', ([ordered]@{ beginner = ''; intermediate = ''; expert = ''; supertux = '' })
    unlock = 'unlock everything (saved)'; win = 'windowed (windowed)'; full = 'fullscreen (fullscreen)'
    'size=' = 'the window size', $GameSizes; 'preset=' = 'the graphics preset', ([ordered]@{ '1' = 'the lowest'; '4' = ''; '7' = 'the highest' })
    'tree=' = 'this build dir', { param($ctx) $dir = Get-StkDir 'stk/stk-code', 'stk-code'; if ($dir) { Get-ChildDirValues $dir 'build*' -Help 'build dir' } }
    build = 'build it first'; 'connect=' = 'connect to this server', $GameServers; 'lan=' = 'host a LAN server with this name'
    bench = 'the benchmark'; 'log=' = 'the log level', ([ordered]@{ '0' = 'debug'; '1' = ''; '2' = ''; '3' = ''; '4' = ''; '5' = 'only fatal' })
    version = 'the version'
}) $GameCommonWords
Register-WordCompletion -Name stk -First $WordRunCommands -Words {
    param($ctx)
    if ($ctx.Words -contains '--') { return }   # supertuxkart's own args
    Get-WordValues $ctx $StkWords
    if ($ctx.Word -notmatch '=') { [pscustomobject]@{ Value = "'--'"; Help = 'the rest goes to supertuxkart'; Raw = $true } }
}

# --- the vanilla WoW clients: benilla, cenilla ---------------------------------------------------

$BenillaKinds = [ordered]@{ plain = 'the checkout without gfx'; gfxdll = 'the checkout with gfx behind a feature'; trimmed = 'the checkout with gfx always' }
$BenillaCheckouts = {
    Get-ChildDirValues (Resolve-ScriptPath '{code_root_dir}/dev/wow') 'benilla*' 'crates/benilla/Cargo.toml' 'checkout'
    foreach ($name in $BenillaKinds.Keys) { New-CompletionValue $name $BenillaKinds[$name] }
}
# name: "water-noon" (Rust), WORLD("water-noon" and .name = "glue-login" (C)
function New-NillaScenarios {
    param([string]$Source)
    {
        New-CompletionValue 'list' 'print them'
        $file = Resolve-ScriptPath $Source
        if (-not (Test-Path -LiteralPath $file)) { return }
        Get-CustomCompletionCached "nilla-scenarios|$file" @($file) {
            foreach ($found in [regex]::Matches([IO.File]::ReadAllText($file), '(?m)(?:name: |name = |^\s+[A-Z_]+\()"([a-z0-9-]+)"')) { New-CompletionValue $found.Groups[1].Value 'scenario' }
        }
    }.GetNewClosure()
}
function New-NillaWords {
    param($Own, [string]$Scenarios)
    Join-WordTables $Own $GameGfxWords ([ordered]@{
        build = 'build it first'; q3 = 'Quake 3 movement (q3_movement)'; win = 'windowed at 1600x900 (windowed)'
        'size=' = 'windowed at this size', $GameSizes; panel = 'the debug panel open'; hud = 'the perf HUD on'; worldview = 'the engine viewer'
        'at=' = 'the engine viewer at <x>,<y>[,<z>]'; 'host=' = 'the server', $GameServers; 'realm=' = 'the realm'; 'char=' = 'the character'
        probe = 'log in as the .probe-identity'; nosound = 'no sound'; unattended = 'reconnect on its own'
        'capture=' = 'capture a scenario', (New-NillaScenarios $Scenarios); 'out=' = 'the capture png', '<file>'
        'fps=' = 'sample this many frames, report, exit', ([ordered]@{ '300' = ''; '600' = ''; '1200' = '' })
        'exit=' = 'exit after this many seconds', ([ordered]@{ '10' = ''; '30' = ''; '60' = '' })
        validate = 'the Vulkan validation layer'; 'data=' = 'the Data dir of the install', '<dir>'
    }) $GameCommonWords
}
$BenillaWords = New-NillaWords ([ordered]@{
    release = 'the optimized build (rel)'; debug = 'the dev profile (dev)'; play = 'release, built incrementally'
    ship = 'fat LTO, the shipped build (lto)'; player = 'release without the dev tools'; 'dir=' = 'this checkout', $BenillaCheckouts
    nogfx = 'a gfxdll checkout without gfx'
}) '{code_root_dir}/dev/wow/benilla/crates/benilla-app/src/capture/scenarios.rs'
Register-WordCompletion -Name benilla -First { param($ctx) Get-WordValues $ctx $WordRunCommands; & $BenillaCheckouts } -Words {
    param($ctx)
    if ($ctx.Words -contains 'run') { Get-WordValues $ctx $BenillaWords } else { Get-WordValues $ctx $WordRunCommands }
}
Register-WordCompletion -Name cenilla -First $WordRunCommands -Words (New-NillaWords ([ordered]@{
    rel = 'RelWithDebInfo (release)'; debug = 'Debug (dev)'; pgo = 'Release from a PGO profile (ship)'; player = 'no dev tools'; clang = 'Debug, clang'
    'tree=' = 'this build dir', { Get-ChildDirValues (Resolve-ScriptPath '{code_root_dir}/dev/wow/cenilla') 'build*' -Help 'build dir' }
}) '{code_root_dir}/dev/wow/cenilla/src/game/capture/scenarios.c')

# --- d2x (Diablo II in C) ------------------------------------------------------------------------

$D2xRepo = '{code_root_dir}/dev/c/d2x'
$D2xScreens = [ordered]@{
    game = 'the first saved hero'; charselect = 'the saved heroes'; selecthero = 'a new hero'; mainmenu = 'the main menu'
    gamelist = 'the TCP/IP games'; credits = 'the credits'; cinematics = 'the cinematics'; mapengine = 'the map engine test'
    guitest = 'the GUI playground'; monsters = 'the spawned monsters'; blizzardintro = 'the intro'
    'game:inventory' = 'a game with this panel open'; 'game:character' = 'the character panel'; 'game:skilltree' = 'the skill tree'
    'game:questlog' = 'the quest log'; 'game:party' = 'the party panel'; 'game:escape' = 'the escape menu'; 'game:showcase' = 'every skill of a class'
}
$D2xCommands = [ordered]@{ menu = 'the menu: play, tools, build'; tools = 'list the tools'; tool = 'run a tool (t)'; build = 'build d2x'; help = 'the help' }
$D2xBuildDirs = { param($ctx) Get-ChildDirValues (Resolve-ScriptPath $D2xRepo) 'build*' -Help 'build dir'; Get-PathValues $ctx.Word -Dirs }
$D2xTools = {
    foreach ($file in Get-ChildItem -Path (Join-Path (Resolve-ScriptPath $D2xRepo) 'tools') -Filter '*.ps1' -ErrorAction SilentlyContinue) {
        New-CompletionValue $file.BaseName ((Get-Content -LiteralPath $file.FullName -TotalCount 1) -replace '^# *(d2x: *)?', '')
    }
}
# after a command its own words, else the screen and the window:device pair
$D2xWords = {
    param($ctx)
    $bare = @(Get-CustomCompletionBareWords $ctx.Spec $ctx.Words | ForEach-Object { $ctx.Words[$_] })
    if (-not $bare.Count) { Get-WordValues $ctx $D2xCommands }
    elseif ($bare[0] -in 'tool', 't') { if ($bare.Count -eq 1) { & $D2xTools }; return }
    elseif ($bare[0] -eq 'build') {
        New-CompletionValue 'release' 'the Release build'
        New-CompletionValue 'debug' 'the Debug build'
        & $D2xBuildDirs $ctx
        return
    } elseif ($D2xCommands.Contains($bare[0])) { return }
    if ($ctx.Word -match '^(win32|glfw|sdl):') {
        foreach ($device in $GfxDevices.Keys) { New-CompletionValue "$($Matches[1]):$device" $GfxDevices[$device] }
        return
    }
    foreach ($screen in $D2xScreens.Keys) { New-CompletionValue $screen $D2xScreens[$screen] }
    foreach ($window in $GfxWindows.Keys) { New-CompletionValue "${window}:" 'the gfx window, then the device' }
}
Register-CustomCompletion @{
    Commands      = @('d2x')
    ProjectMarker = @(Get-MyScriptMarker 'd2x')
    RequireRoot   = $true
    PathOnly      = $true
    Options       = @(
        @{ Short = 'r'; Long = 'release'; Help = 'the newest Release build' }
        @{ Short = 'D'; Long = 'debug'; Help = 'the newest Debug build' }
        @{ Short = 'b'; Long = 'build-dir'; Arg = 'build'; Help = 'this build dir (or bin dir)' }
        @{ Short = 's'; Long = 'screen'; Arg = 'screen'; Help = 'the screen to start on' }
        @{ Short = 'w'; Long = 'window'; Arg = 'window'; Help = 'the gfx window backend' }
        @{ Short = 'x'; Long = 'device'; Arg = 'device'; Help = 'the gfx device backend' }
        @{ Short = 'd'; Long = 'data'; Arg = 'dir'; Help = 'the MPQ dir' }
        @{ Short = 'S'; Long = 'saves'; Arg = 'dir'; Help = 'heroes saved in / read from this dir' }
        @{ Short = 'j'; Long = 'join'; Arg = 'host'; Help = 'join a TCP/IP host with the first hero' }
        @{ Short = 'l'; Long = 'log-level'; Arg = 'level'; Help = 'the log level' }
        @{ Short = 'n'; Long = 'show-cmd'; Help = 'print the command only' }
        @{ Short = 'm'; Long = 'menu'; Help = 'the menu' }
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        # d2x's own (src/app/args.c), passed on
        @{ Name = '-C'; Arg = 'scene'; Help = 'd2x: capture a scene, save a PNG, exit (list: their names)' }
        @{ Name = '-F'; Arg = 'frames'; Help = 'd2x: frame statistics after this many frames, exit' }
        @{ Name = '-dedicated'; Help = 'd2x: a dedicated server' }
        @{ Name = '-players'; Arg = 'players'; Help = 'd2x: the dedicated server''s max players' }
        @{ Name = '-games'; Arg = 'games'; Help = 'd2x: how many games heroes may make on it' }
        @{ Name = '-difficulty'; Arg = 'difficulty'; Help = 'd2x: the dedicated server''s difficulty' }
        @{ Name = '-classic'; Help = 'd2x: the server''s game is for Classic characters' }
        @{ Name = '-hardcore'; Help = 'd2x: the server''s game is for hardcore characters' }
        @{ Name = '-cheats'; Help = 'd2x: the server''s games take the game master commands' }
        @{ Name = '-convert'; Arg = 'file'; Help = 'd2x: turn a hero file into another format, with -to' }
        @{ Name = '-to'; Arg = 'file'; Help = 'd2x: where -convert writes (.od2, .d2s)' }
        @{ Name = '-v'; Help = 'd2x: the version' }
    )
    Positional    = @{ Arg = 'words'; Max = [int]::MaxValue }
    Values        = (Get-GfxValues) + @{
        words      = $D2xWords
        screen     = $D2xScreens
        build      = $D2xBuildDirs
        dir        = '<dir>'
        file       = '<file>'
        host       = $GameServers
        level      = [ordered]@{ '0' = 'none'; '1' = 'fatal'; '2' = 'error'; '3' = 'warning'; '4' = 'info'; '5' = 'debug' }
        frames     = [ordered]@{ '300' = ''; '600' = ''; '1200' = '' }
        scene      = [ordered]@{ list = 'print them' }
        players    = [ordered]@{ '1' = ''; '4' = ''; '8' = '' }
        difficulty = [ordered]@{ '0' = 'Normal'; '1' = 'Nightmare'; '2' = 'Hell' }
    }
}
