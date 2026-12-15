# wow_brawl ({code_root_dir}/dev/wow/my_wow/c/wow_brawl): its options, and values read from its
# data/ (maps, gear, kits, weapons, abilities) and wow_brawl.conf.example (--set's keys).
# The options mirror src/app/brawl_args.c (wow_brawl -h).
#
#   .\wow_brawl.exe --map <Tab>         the maps of data/maps.json (key, name and type)
#   .\wow_brawl.exe -m bow --kit <Tab>  the kits of data/kits (their mode in the help)
#   .\wow_brawl.exe --set <Tab>         the wow_brawl.conf keys (key=)

$wowBrawlMaps = {
    param($ctx)
    if (-not $ctx.Root) { return }
    $file = Join-Path $ctx.Root 'data/maps.json'
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "wow_brawl-maps|$file" @($file) {
        foreach ($map in (Get-Content -Raw -LiteralPath $file | ConvertFrom-Json).maps) {
            New-CompletionValue $map.key "$($map.name) ($($map.type), $($map.id))"
        }
    }
}

# data/weapons.json: the staves (magic) and bows (bow) by id, their names in the help
$wowBrawlWeapons = {
    param($ctx)
    if (-not $ctx.Root) { return }
    $file = Join-Path $ctx.Root 'data/weapons.json'
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "wow_brawl-weapons|$file" @($file) {
        $weapons = Get-Content -Raw -LiteralPath $file | ConvertFrom-Json
        foreach ($kind in @(@('staves', 'staff, magic'), @('bows', 'bow'))) {
            foreach ($item in $weapons.($kind[0]).items) {
                New-CompletionValue "$($item.id)" "$($item.name) ($($kind[1]))"
            }
        }
    }
}

$wowBrawlGear = {
    param($ctx)
    if ($ctx.Root) {
        Get-WowJsonDirValues (Join-Path $ctx.Root 'data/gear') 'name' -Help {
            param($file, $name) "$name ($(Get-WowJsonField $file.FullName 'mode'))"
        }
    }
}

$wowBrawlKits = {
    param($ctx)
    if ($ctx.Root) {
        Get-WowJsonDirValues (Join-Path $ctx.Root 'data/kits') 'name' -Help {
            param($file, $name) "$name ($(Get-WowJsonField $file.FullName 'mode'))"
        }
    }
}

$wowBrawlAbilities = {
    param($ctx)
    New-CompletionValue 'none' 'no attack (the default)'
    if ($ctx.Root) {
        Get-WowJsonDirValues (Join-Path $ctx.Root 'data/abilities') 'name' -Help {
            param($file, $name) "$name ($(Get-WowJsonField $file.FullName 'mode'))"
        }
    }
}

# --set's keys: every "key = value" line of wow_brawl.conf.example, its comment line above as the help
$wowBrawlSettings = {
    param($ctx)
    if (-not $ctx.Root) { return }
    $file = Join-Path $ctx.Root 'wow_brawl.conf.example'
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "wow_brawl-settings|$file" @($file) {
        $comment = ''
        foreach ($line in [IO.File]::ReadLines($file)) {
            if ($line -match '^\s*#\s?(.*)$') {
                $comment = $Matches[1]
            } elseif ($line -match '^\s*([A-Za-z0-9_]+)\s*=') {
                New-CompletionValue "$($Matches[1])=" $comment
                $comment = ''
            } else {
                $comment = ''
            }
        }
    }
}

Register-CustomCompletion @{
    Commands      = @('wow_brawl')
    ProjectDir    = 'dev/wow/my_wow/c/wow_brawl'
    ProjectMarker = @('data/maps.json', 'wow_brawl.conf.example')
    Options       = @(
        @{ Short = 'm'; Long = 'mode';        Arg = 'mode';       Help = 'the game mode (default magic)' }
        @{              Long = 'name';        Arg = 'name';       Help = 'the player''s name (up to 24 characters, no |; default Brawler)' }
        @{              Long = 'map';         Arg = 'map';        Help = 'a Map.dbc id or a data/maps.json key / name (default outland)' }
        @{              Long = 'pos';         Arg = 'x,y[,z]';    Help = 'spawn point in WoW world coordinates (default: the map''s)' }
        @{              Long = 'facing';      Arg = 'degrees';    Help = 'the spawn''s facing, 0 west, 90 south (default: the spawn''s)' }
        @{              Long = 'map-overlay';                     Help = 'the world map over the spawn screen''s picture (the default)' }
        @{              Long = 'no-map-overlay';                  Help = 'no world map over the spawn screen''s picture' }
        @{              Long = 'race';        Arg = 'race';       Help = 'the race (default undead)' }
        @{              Long = 'gender';      Arg = 'gender';     Help = 'male or female' }
        @{              Long = 'appearance';  Arg = 's,f,h,c,fh'; Help = 'skin, face, hair style, hair colour, facial hair (0-255 each)' }
        @{              Long = 'helm';                            Help = 'the helm drawn (the default)' }
        @{              Long = 'no-helm';                         Help = 'the helm hidden, the hair showing' }
        @{              Long = 'gear';        Arg = 'gear';       Help = 'a data/gear preset (default: the mode''s first)' }
        @{              Long = 'weapon';      Arg = 'weapon';     Help = 'a staff (magic) or bow (bow) of data/weapons.json, by id or name' }
        @{              Long = 'kit';         Arg = 'kit';        Help = 'a data/kits preset of the mode (default fire / archer)' }
        @{              Long = 'bots';        Arg = 'bots';       Help = 'monsters, players, dummy or none (default monsters)' }
        @{              Long = 'monsters';    Arg = 'count';      Help = 'monsters alive at once (default 8)' }
        @{              Long = 'boss-chance'; Arg = 'chance';     Help = 'a boss per spawn, 0..1 or 0%..100% (default 0.1)' }
        @{              Long = 'playerbots';  Arg = 'count';      Help = 'free-for-all bots (default 5)' }
        @{              Long = 'bot-names';                       Help = 'the playerbots'' names over their heads (the default)' }
        @{              Long = 'no-bot-names';                    Help = 'no names over the playerbots' }
        @{              Long = 'bot-combos';                      Help = 'the playerbots reach for the element combos (the default)' }
        @{              Long = 'no-bot-combos';                   Help = 'the playerbots without the element combos' }
        @{              Long = 'nav';                             Help = 'the bots move along the map''s nav paths (the default)' }
        @{              Long = 'no-nav';                          Help = 'the bots move straight' }
        @{              Long = 'nav-data';    Arg = 'dir';        Help = 'the nav data dir (default cache/nav, else the TbcNav dll''s own)' }
        @{              Long = 'difficulty';  Arg = 'difficulty'; Help = 'easy, normal or hard (default normal)' }
        @{              Long = 'respawn';     Arg = 'seconds';    Help = 'seconds before the dead come back (1 - 120, default 5)' }
        @{              Long = 'god';                             Help = 'god mode: every hit taken, never dying' }
        @{              Long = 'no-god';                          Help = 'no god mode (the default)' }
        @{              Long = 'speed';       Arg = 'factor';     Help = 'your and the playerbots'' speed over WoW''s, 0.5..3 (default 1.5)' }
        @{              Long = 'monster-speed'; Arg = 'factor';   Help = 'the monsters'' speed over their kinds'', 0.5..3 (default 1)' }
        @{              Long = 'dummies';     Arg = 'count';      Help = 'target dummies at the start, 1..16 (default 1; G adds one)' }
        @{              Long = 'dummy-attack'; Arg = 'ability';   Help = 'the dummies fire it at the player (a data/abilities key; default none)' }
        Get-GfxOptions window, device, resolution, windowed, fullscreen, no-vsync
        @{              Long = 'music';                           Help = 'the zone music on' }
        @{              Long = 'no-music';                        Help = 'no zone music (the default)' }
        @{              Long = 'view';        Arg = 'view';       Help = 'the camera at the start (default: third for magic, first for the bow)' }
        @{              Long = 'fov';         Arg = 'degrees';    Help = 'horizontal field of view at 16:9, 60..120 (default 90)' }
        @{              Long = 'boom';        Arg = 'yards';      Help = 'the third person camera''s distance, 1.5..12 (default 6.5)' }
        @{              Long = 'shoulder';    Arg = 'yards';      Help = 'the third person camera right of the head, -2..2 (default 0.94)' }
        @{              Long = 'sensitivity'; Arg = 'factor';     Help = 'mouse sensitivity, 0.05..20 (default 1)' }
        @{              Long = 'invert';                          Help = 'the mouse''s up looks down' }
        @{              Long = 'no-invert';                       Help = 'the mouse''s up looks up (the default)' }
        @{              Long = 'crosshair';   Arg = 'crosshair';  Help = 'the crosshair of both modes' }
        @{              Long = 'speedometer';                     Help = 'wow''s Quake 3 movement speedometer' }
        @{              Long = 'camera-kick'; Arg = 'scale';      Help = 'the view''s kick at a release and a hard hit, 0 (off) .. 3 (default 1)' }
        @{              Long = 'screen-shake'; Arg = 'scale';     Help = 'the camera''s shake from big impacts, 0 (off) .. 3 (default 1)' }
        @{              Long = 'no-feel';                         Help = 'the game feel off: no hit marker, confirm sounds, kick, shake, damage indicator' }
        @{              Long = 'set';         Arg = 'key=value';  Help = 'any wow_brawl.conf key' }
        @{ Short = 'p'; Long = 'path';        Arg = 'dir';        Help = 'the TBC install (else WOW_DATA, wow_tbc_dir, wow''s default)' }
        @{ Short = 'c'; Long = 'config';      Arg = 'file';       Help = 'another config file' }
        @{              Long = 'no-config';                       Help = 'neither read nor write the config file' }
        @{ Short = 'C'; Long = 'capture';     Arg = 'times';      Help = 'PNGs at these seconds after the world is ready, then quit' }
        @{ Short = 'o'; Long = 'out';         Arg = 'dir';        Help = 'where the captures go (default captures/run)' }
        @{ Short = 'b'; Long = 'benchmark';   Arg = 'seconds';    Help = 'measure that many seconds of frames, print min / avg / 1% low fps, quit' }
        @{ Short = 'e'; Long = 'exit-after';  Arg = 'seconds';    Help = 'quit after that many seconds' }
        @{              Long = 'check-data';                      Help = 'check the data files against the install''s DBCs, no window' }
        @{              Long = 'extract';     Arg = 'files';      Help = 'write files of the install''s archives into --out, no window' }
        @{              Long = 'show-cmd';                        Help = 'print the command that reproduces this run, run nothing' }
        @{              Long = 'script';      Arg = 'file';       Help = 'play timed inputs as the player''s (docs/controls.md)' }
        @{              Long = 'menu';                            Help = 'the start flow''s screens even in a scripted, capture, benchmark or timed run' }
        @{              Long = 'no-menu';                         Help = 'no start flow: play at once with the last choices' }
        @{              Long = 'capture-camera'; Arg = 'x,y,z,facing,pitch'; Help = 'the camera fixed at x,y,z looking along facing and pitch' }
        @{ Short = 'h'; Long = 'help';                            Help = 'the help' }
    )
    Values        = (Get-GfxValues) + @{
        mode        = [ordered]@{ magic = 'third person, staves (the default)'; bow = 'first person, bows' }
        map         = $wowBrawlMaps
        race        = [ordered]@{
            human = 'Alliance'; dwarf = 'Alliance'; nightelf = 'Alliance'; gnome = 'Alliance'; draenei = 'Alliance'
            orc = 'Horde'; undead = 'Horde (the default)'; tauren = 'Horde'; troll = 'Horde'; bloodelf = 'Horde'
        }
        gender      = [ordered]@{ male = 'male'; female = 'female' }
        gear        = $wowBrawlGear
        weapon      = $wowBrawlWeapons
        kit         = $wowBrawlKits
        bots        = [ordered]@{ monsters = 'mostly melee mobs (the default)'; players = 'free-for-all playerbots'; dummy = 'target dummies that never die'; none = 'no bots' }
        count       = [ordered]@{ '1' = '1'; '5' = '5'; '8' = '8'; '16' = '16' }
        chance      = [ordered]@{ '0' = 'no bosses'; '0.1' = 'the default'; '0.5' = 'every other spawn'; '1' = 'bosses only' }
        difficulty  = [ordered]@{ easy = 'easy'; normal = 'normal (the default)'; hard = 'hard' }
        seconds     = [ordered]@{ '5' = '5 s'; '10' = '10 s'; '20' = '20 s'; '60' = '1 min' }
        factor      = [ordered]@{ '0.5' = 'half'; '1' = 'normal'; '1.5' = '1.5x'; '2' = 'double' }
        ability     = $wowBrawlAbilities
        view        = [ordered]@{ default = 'the mode''s'; third = 'third person'; first = 'first person' }
        degrees     = [ordered]@{ '0' = 'west'; '90' = 'south (fov: 90 is the default)'; '100' = 'a wider fov'; '180' = 'east' }
        yards       = [ordered]@{ '0' = 'centred'; '0.94' = 'the shoulder''s default'; '3' = 'close'; '6.5' = 'the boom''s default' }
        crosshair   = [ordered]@{ cross = 'magic''s default'; dot = 'a dot'; circle = 'a circle'; ranging = 'the bow''s default: drop ticks at 20, 40, 60 yards'; none = 'no crosshair' }
        scale       = [ordered]@{ '0' = 'off'; '1' = 'the default'; '2' = 'double'; '3' = 'the most' }
        'key=value' = $wowBrawlSettings
        dir         = '<dir>'
        file        = '<file>'
        times       = [ordered]@{ '3,6' = 'two PNGs'; '1:6:1' = 'a PNG every second from 1 to 6 s'; '1,2.5,4:10:2' = 'a list and a range' }
    }
}
