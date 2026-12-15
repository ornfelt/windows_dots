# wow_cinema ({code_root_dir}/dev/wow/my_wow/c/wow_cinema): its options and movies.
# The shape is described in _lib.ps1; the options mirror src/app/cinema_args.c (wow_cinema -h).
#
#   .\wow_cinema.exe <Tab>              the movies (titles from their movie.json), tests last
#   .\wow_cinema.exe 16_mage_vs_shaman_v -<Tab>   the options not given yet
#   ./wow_cinema.exe -x <Tab>           the devices this OS has (d3d11 / d3d12 on Windows only)
#   wow_cinema --post "-grain,-<Tab>    the post passes, comma separated

# Only what this OS has: no d3d / win32 on Linux, no x11 on Windows (pwsh on Linux included)
$wowCinemaOnLinux = [bool](Get-Variable IsLinux -ValueOnly -ErrorAction SilentlyContinue)

$wowCinemaDevices = [ordered]@{
    gl4   = 'OpenGL 4'
    gl3   = 'OpenGL 3'
    gles3 = 'OpenGL ES 3'
    vk    = 'Vulkan'
}
$wowCinemaWindows = [ordered]@{}
if ($wowCinemaOnLinux) {
    $wowCinemaWindows['x11'] = 'X11'
} else {
    $wowCinemaDevices['d3d11'] = 'Direct3D 11'
    $wowCinemaDevices['d3d12'] = 'Direct3D 12'
    $wowCinemaWindows['win32'] = 'Win32'
}
$wowCinemaWindows['glfw'] = 'GLFW'
$wowCinemaWindows['sdl'] = 'SDL'

# --post's passes (post/post_params.c) and --gx-opt's render options (wow's client/gx/gx_opt.c)
$wowCinemaPostPasses = @(
    'dof', 'motion_blur', 'bloom', 'grade', 'vignette', 'grain', 'aberration', 'radial', 'flash', 'letterbox',
    'haze', 'shafts', 'heat', 'clouds', 'lens', 'blaze', 'clouds_upsample', 'key', 'blaze_upsample',
    'blaze_depth', 'neutral', 'shake', 'blaze_ease', 'solid'
)
$wowCinemaGxOptions = @(
    'fog', 'wdl', 'wdl_aabb', 'mesh', 'adt_aabb', 'mcnk', 'mcnk_aabb', 'mclq', 'mclq_aabb', 'm2', 'm2_aabb',
    'm2_bones', 'm2_lights', 'm2_instanced', 'm2_particles', 'm2_collisions', 'm2_ribbons', 'wmo', 'wmo_aabb',
    'wmo_lights', 'wmo_portals', 'wmo_liquids', 'wmo_collisions', 'skybox', 'collisions', 'taxi', 'dyn_water',
    'ground_effect', 'dyn_shadow'
)

# The movies under <root>/movies: id and title, the films first and the 00_ test scenes last.
# Cached per root until the movies dir changes (a movie added / removed)
$wowCinemaMovies = {
    param($ctx)
    if (-not $ctx.Root) { return }
    $moviesDir = Join-Path $ctx.Root 'movies'
    if (-not (Test-Path -LiteralPath $moviesDir)) { return }
    $stamp = (Get-Item -LiteralPath $moviesDir).LastWriteTimeUtc
    $key = "wow_cinema|$moviesDir"
    $cached = $global:CustomCompletionCache[$key]
    if (-not $cached -or $cached.Stamp -ne $stamp) {
        $titleLinesMax = 80
        $movies = foreach ($dir in Get-ChildItem -LiteralPath $moviesDir -Directory) {
            $json = Join-Path $dir.FullName 'movie.json'
            if (-not (Test-Path -LiteralPath $json)) { continue }
            $title = ''
            foreach ($line in [IO.File]::ReadLines($json) | Select-Object -First $titleLinesMax) {
                if ($line -match '"title"\s*:\s*"([^"]*)"') { $title = $Matches[1]; break }
            }
            $isTest = $dir.Name.StartsWith('00_')
            if (-not $title) { $title = if ($isTest) { 'test scene' } else { 'movie' } }
            [pscustomobject]@{ Value = $dir.Name; Help = $title; IsTest = $isTest }
        }
        $cached = @{ Stamp = $stamp; Movies = @($movies | Sort-Object IsTest, Value) }
        $global:CustomCompletionCache[$key] = $cached
    }
    $cached.Movies | ForEach-Object { New-CompletionValue $_.Value $_.Help }
}

# A comma separated +name / -name list (--post, --gx-opt): the last part completed, the earlier kept
function Get-WowCinemaToggleList {
    param([string]$Word, [string[]]$Names, [string[]]$Extra)
    $head = ''
    if ($Word.Contains(',')) { $head = $Word.Substring(0, $Word.LastIndexOf(',') + 1) }
    if (-not $head) { foreach ($value in $Extra) { New-CompletionValue $value $value } }
    foreach ($name in $Names) {
        New-CompletionValue "$head-$name" "$name off"
        New-CompletionValue "$head+$name" "$name on"
    }
}

Register-CustomCompletion @{
    Commands      = @('wow_cinema')
    ProjectDir    = 'dev/wow/my_wow/c/wow_cinema'
    ProjectMarker = @('movies', 'wow_cinema.conf.example')
    Positional    = @{ Arg = 'movie'; Max = 1; ExcludedBy = @('m', 'a') }
    Options       = @(
        @{ Short = 'm'; Long = 'movie';       Arg = 'movie';      Help = 'the movie (as the positional argument)' }
        @{ Short = 'a'; Long = 'all';                             Help = 'every movie in a row' }
        @{ Short = 'l'; Long = 'loop';                            Help = 'start over at the end instead of exiting' }
        @{ Short = 's'; Long = 'start';       Arg = 'seconds';    Help = 'start at that screen time' }
        @{ Short = 'c'; Long = 'clean';                           Help = 'recording run: no overlay, no authoring keys (Escape quits)' }
        @{              Long = 'music';                           Help = 'the music on (off by default)' }
        @{ Short = 'n'; Long = 'no-music';                        Help = 'no music, every other sound plays (the default)' }
        @{              Long = 'no-sound';                        Help = 'no sound at all (no audio device is opened)' }
        @{              Long = 'volume';      Arg = 'volume';     Help = 'the master volume, 0..4 (default: wow_cinema.conf''s, else 1)' }
        @{              Long = 'av-offset';   Arg = 'ms';         Help = 'the sound''s delay after the picture (an OBS sync fix; default 0)' }
        @{              Long = 'audio-out';   Arg = 'wav';        Help = 'the movie''s sound mixed into a .wav as it plays' }
        @{              Long = 'trace';       Arg = 'file';       Help = 'every played frame''s cast into a text file' }
        @{ Short = 'q'; Long = 'quality';     Arg = 'quality';    Help = 'low, medium, high (default), ultra' }
        @{              Long = 'post';        Arg = 'passes';     Help = 'the post passes: all (default), none, +name / -name, comma separated' }
        @{ Short = 'x'; Long = 'device';      Arg = 'device';     Help = 'the gfx device (wow''s default per OS)' }
        @{              Long = 'gx-opt';      Arg = 'spec';       Help = 'wow''s render options on / off: +name / -name, comma separated' }
        @{ Short = 'w'; Long = 'window';      Arg = 'window';     Help = 'the window backend (wow''s default per OS)' }
        @{ Short = 'r'; Long = 'resolution';  Arg = 'WxH';        Help = 'the window size (default 1920x1080)' }
        @{ Short = 'W'; Long = 'windowed';                        Help = 'a window instead of borderless fullscreen' }
        @{ Short = 'p'; Long = 'path';        Arg = 'dir';        Help = 'the TBC game install (default: WOW_DATA, else wow''s per OS)' }
        @{ Short = 'f'; Long = 'fps';         Arg = 'rate';       Help = 'a fixed step rate, one step a frame (default: the display''s rate)' }
        @{ Short = 'R'; Long = 'realtime';                        Help = 'real elapsed time instead of the fixed step (a preview)' }
        @{              Long = 'no-vsync';                        Help = 'no vsync (with -b: the frame cost, not the display''s rate)' }
        @{ Short = 'C'; Long = 'capture';     Arg = 'times';      Help = 'step to each screen time and save a PNG: "1,2.5" or "from:to:step"' }
        @{              Long = 'out';         Arg = 'capture-dir'; Help = 'the capture dir (default captures/<movie id>)' }
        @{ Short = 'b'; Long = 'benchmark';                       Help = 'play once, print min / avg / 1% low fps per shot' }
        @{              Long = 'profile';                         Help = 'time the frame''s phases, printed at the end' }
        @{              Long = 'profile-gpu';                     Help = '--profile with the GPU''s work in each phase' }
        @{              Long = 'check';                           Help = 'validate the movie file(s) and exit (no window, no game data)' }
        @{              Long = 'seeds';                           Help = 'print every random event''s effective seed and exit' }
        @{ Short = 'h'; Long = 'help';                            Help = 'the help' }
    )
    Values        = @{
        movie         = $wowCinemaMovies
        device        = $wowCinemaDevices
        window        = $wowCinemaWindows
        quality       = [ordered]@{ low = 'low'; medium = 'medium'; high = 'high (the default)'; ultra = 'ultra' }
        WxH           = [ordered]@{
            '1920x1080' = 'the default'; '2560x1440' = '1440p'; '3840x2160' = '4k'; '1280x720' = '720p'; '960x540' = 'quarter 1080p'
        }
        seconds       = [ordered]@{ '0' = 'the start'; '10' = '10 s'; '30' = '30 s'; '60' = '1 min' }
        volume        = [ordered]@{ '0.5' = 'half'; '1' = 'the default (~-21 LUFS)'; '2' = 'double'; '4' = 'the most' }
        ms            = [ordered]@{ '0' = 'the default'; '50' = 'the sound 50 ms later'; '100' = 'the sound 100 ms later'; '-50' = 'the sound 50 ms earlier' }
        rate          = [ordered]@{ '30' = '30 fps'; '60' = '60 fps'; '120' = '120 fps'; '144' = '144 fps' }
        times         = [ordered]@{ '0:60:2' = 'a PNG every 2 s of the first minute'; '1,2.5' = 'PNGs at 1 s and 2.5 s'; '0:10:0.5' = 'a PNG every 0.5 s of the first 10 s' }
        passes        = { param($ctx) Get-WowCinemaToggleList $ctx.Word $wowCinemaPostPasses @('all', 'none') }
        spec          = { param($ctx) Get-WowCinemaToggleList $ctx.Word $wowCinemaGxOptions @() }
        wav           = '<file>'
        file          = '<file>'
        dir           = '<dir>'
        'capture-dir' = '<dir>'
    }
}
