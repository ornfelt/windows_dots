# wow ({code_root_dir}/dev/wow/my_wow/c/wow), the revamped client: its exe is client(.exe), so it
# completes only inside a wow tree (the typed exe or the cwd under it; RequireRoot).
# The options mirror client/app/args.c (client -h); plain getopt, short options only.
#
#   .\build\bin\Release\client.exe -x <Tab>   the devices gfx builds on this OS (_gfx.ps1)
#   .\client.exe -C <Tab>                     the capture scenes, read from client/app/capture_scenes.c
#   .\client.exe -V <Tab>                     the viewer kinds (m2:, char:, spell:, ...)

# -V's kinds and their specs (client/viewer/viewer_spec.c)
$wowViewerKinds = [ordered]@{
    'm2:'       = '<mpq path>: any M2 - creature, doodad, skybox, spell effect (.mdx accepted)'
    'creature:' = '<CreatureDisplayInfo id>: a creature with its display''s textures'
    'char:'     = 'race,gender[,skin,face,hair,haircolor,facial][;items=<slot>:<id>,...][;mount=<id>][;anim=<name|id>]'
    'spell:'    = '<[v]<SpellVisual id> | k<SpellVisualKit id> | s<Spell id> | mpq path>[@char:<char spec>]'
    'wmo:'      = '<mpq path>: root + groups, doodad sets, portals, liquids, lights'
    'adt:'      = '<Map_X_Y or mpq path>: one tile - terrain, liquids, doodads and WMOs'
    'wdt:'      = '<map name or id>: tile presence grid shaded by the WDL''s heights'
    'wdl:'      = '<map name or id>: low resolution world'
    'blp:'      = '<mpq path>: a texture with its mips, alpha and format'
    'dbc:'      = '<name>: the records (a browser in imgui builds)'
    'list:'     = '<glob>: print the matching MPQ file names (no window)'
}

# -C's scenes: name and description from client/app/capture_scenes.c, and "list"
$wowCaptureScenes = {
    param($ctx)
    New-CompletionValue 'list' 'list the scenes'
    if (-not $ctx.Root) { return }
    $source = Join-Path $ctx.Root 'client/app/capture_scenes.c'
    if (-not (Test-Path -LiteralPath $source)) { return }
    Get-CustomCompletionCached "wow-scenes|$source" @($source) {
        $name = $null
        foreach ($line in [IO.File]::ReadLines($source)) {
            if ($line -match '\.name\s*=\s*"([^"]+)"') {
                if ($name) { New-CompletionValue $name '' }
                $name = $Matches[1]
            } elseif ($name -and $line -match '\.description\s*=\s*"(.*)",?\s*$') {
                New-CompletionValue $name ($Matches[1] -replace '\\"', '"')
                $name = $null
            }
        }
        if ($name) { New-CompletionValue $name '' }
    }
}

Register-CustomCompletion @{
    Commands      = @('client')
    ProjectDir    = 'dev/wow/my_wow/c/wow'
    ProjectMarker = @('client/app/args.c', 'REVAMP_CHANGES.md')
    RequireRoot   = $true
    Options       = @(
        @{ Short = 'h'; Help = 'show the help' }
        @{ Short = 'm'; Arg = 'mapid';   Help = 'the map id to spawn in (default 529, Arathi Basin)' }
        @{ Short = 'p'; Arg = 'path';    Help = 'the game path (default: WOW_DATA, else wow''s per OS)' }
        Get-GfxOptions device, window -ShortOnly
        @{ Short = 'l'; Arg = 'locale';  Help = 'the locale' }
        @{ Short = 's'; Arg = 'screen';  Help = 'the boot screen (FrameXML, GlueXML)' }
        @{ Short = 'H'; Arg = 'host';    Help = 'the realm server: "myawesome.server:3724"' }
        @{ Short = 'G'; Arg = 'server';  Help = 'game server builds: the wc_server address "host[:port]"' }
        @{ Short = 'T'; Arg = 'transport'; Help = 'game server builds: the wc_server transport' }
        @{ Short = 'V'; Arg = 'viewer';  Help = 'viewer mode, open one file: <kind>:<spec> (repeatable)' }
        @{ Short = 'E'; Arg = 'dir';     Help = 'with -V, export what is loaded to <dir> and exit (ENABLE_EXPORT builds)' }
        @{ Short = 'C'; Arg = 'scene';   Help = 'render a capture scene and hold it ("-C list" lists them)' }
        @{ Short = 'F'; Arg = 'frames';  Help = 'render <frames> frames, print frame statistics and exit' }
        @{ Short = 'A'; Arg = 'level';   Help = 'the texture anisotropic filtering, 1 (off) to 16 (default 16)' }
    )
    Values        = (Get-GfxValues) + @{
        mapid     = $WowMapIds
        path      = '<dir>'
        locale    = $WowLocales
        screen    = [ordered]@{ FrameXML = 'the game (the default)'; GlueXML = 'the login screen' }
        host      = [ordered]@{ '127.0.0.1:3724' = 'a local realm server' }
        server    = [ordered]@{ '127.0.0.1' = 'a local wc_server (the transport''s port)' }
        transport = [ordered]@{ tcp_protobuf = 'TCP + protobuf'; tcp_json = 'TCP + newline JSON'; litenetlib = 'LiteNetLib (UDP)' }
        viewer    = $wowViewerKinds
        dir       = '<dir>'
        scene     = $wowCaptureScenes
        frames    = [ordered]@{ '300' = '300 frames'; '1000' = '1000 frames'; '3000' = '3000 frames' }
        level     = [ordered]@{ '1' = 'off'; '2' = '2x'; '4' = '4x'; '8' = '8x'; '16' = '16x (the default)' }
    }
}
