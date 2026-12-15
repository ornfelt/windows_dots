# gfx ({code_root_dir}/dev/x/gfx/gfx_dll/gfx and its copies in the apps' lib/gfx): what every gfx
# app takes, for the completion files of gfx apps (wow, wow_brawl, wow_cinema, wow_explorer, ...).
#
#   Get-GfxOptions device, window, resolution, windowed, no-vsync, fullscreen [-ShortOnly]
#       the option specs (-x / --device <device>, -w / --window <window>, -r / --resolution <WxH>,
#       -W / --windowed, --no-vsync, --fullscreen); -ShortOnly for a plain getopt app (no long
#       options: wow, wow_explorer), which drops the long-only ones
#   Get-GfxValues [-ExcludeDevices jkg] [-ExcludeWindows ...]
#       the values of those options (device, window, WxH), to add to the spec's Values
#
# Only what gfx builds on this OS (its CMakeLists): no d3d / win32 on Linux, no x11 / jkg on Windows.
# d3d9 and wayland (wl) are commented out of gfx's builds, so they are not offered.

$GfxOnLinux = [bool](Get-Variable IsLinux -ValueOnly -ErrorAction SilentlyContinue)

# gfx's devices and windows in wow's order (client/app/gfx_backends.c: the first built is the default)
$GfxDevices = [ordered]@{ gl4 = 'OpenGL 4'; gl3 = 'OpenGL 3' }
if (-not $GfxOnLinux) { $GfxDevices['d3d11'] = 'Direct3D 11' }
$GfxDevices['gles3'] = 'OpenGL ES 3'
$GfxDevices['vk'] = 'Vulkan'
if ($GfxOnLinux) { $GfxDevices['jkg'] = 'JKG (custom device)' } else { $GfxDevices['d3d12'] = 'Direct3D 12' }

$GfxWindows = [ordered]@{}
if ($GfxOnLinux) { $GfxWindows['x11'] = 'Native X.org' } else { $GfxWindows['win32'] = 'Native windows' }
$GfxWindows['glfw'] = 'GLFW library'
$GfxWindows['sdl'] = 'SDL library'

$GfxResolutions = [ordered]@{
    '1920x1080' = '1080p'; '2560x1440' = '1440p'; '3840x2160' = '4k'; '1600x900' = '900p'
    '1280x720' = '720p'; '960x540' = 'quarter 1080p'
}

$GfxOptionSpecs = [ordered]@{
    'device'     = @{ Short = 'x'; Long = 'device';     Arg = 'device'; Help = 'the gfx device backend (default: the build''s first)' }
    'window'     = @{ Short = 'w'; Long = 'window';     Arg = 'window'; Help = 'the gfx window backend (default: the build''s first)' }
    'resolution' = @{ Short = 'r'; Long = 'resolution'; Arg = 'WxH';    Help = 'the window size' }
    'windowed'   = @{ Short = 'W'; Long = 'windowed';                   Help = 'a window instead of borderless fullscreen' }
    'no-vsync'   = @{              Long = 'no-vsync';                   Help = 'no vsync' }
    'fullscreen' = @{              Long = 'fullscreen';                 Help = 'borderless fullscreen' }
}

function Get-GfxOptions {
    param([string[]]$Names, [switch]$ShortOnly)
    foreach ($name in $Names) {
        $option = $GfxOptionSpecs[$name]
        if (-not $option) { throw "_gfx.ps1: no gfx option '$name'" }
        $option = $option.Clone()
        if ($ShortOnly) {
            if (-not $option.Short) { continue }
            $option.Remove('Long')
        }
        $option
    }
}

function Get-GfxValues {
    param([string[]]$ExcludeDevices, [string[]]$ExcludeWindows)
    $devices = [ordered]@{}
    foreach ($entry in $GfxDevices.GetEnumerator()) {
        if ($ExcludeDevices -notcontains $entry.Key) { $devices[$entry.Key] = $entry.Value }
    }
    $windows = [ordered]@{}
    foreach ($entry in $GfxWindows.GetEnumerator()) {
        if ($ExcludeWindows -notcontains $entry.Key) { $windows[$entry.Key] = $entry.Value }
    }
    @{ device = $devices; window = $windows; WxH = $GfxResolutions }
}
