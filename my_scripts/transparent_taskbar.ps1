<#
.SYNOPSIS
    The look of the Windows 11 taskbar: transparent or gruvbox dark, with the app icons, the tray and the
    clock left as they are.

.DESCRIPTION
    The switches are hard-coded below, under "settings": the whole thing on or off, my own DLL or
    TranslucentTB, and gruvbox or transparent. Run the script again after changing one. -Engine, -Background
    and -Color override them for one run.

    Explorer paints the Windows 11 taskbar's background itself (XAML), so SetWindowCompositionAttribute
    alone reports success and changes nothing. Both engines change it from inside Explorer:
      custom         taskbar_tap.dll, {code_root_dir}/dev/cpp/my_cplusplus/taskbar_tap. Explorer loads a copy
                     of it, and no process of its own keeps running. Built here when it is missing. When
                     Explorer restarts the taskbar is back to normal until this runs again
      translucenttb  TranslucentTB (winget, open source), a process with a tray icon. Its accent and colour
                     come from here; the rest of what its tray menu sets is kept

    Every start is checked against the desktop's own picture of what is behind the taskbar, which shows the
    ways this fails after a boot, and is repeated until it is right:
      - the taskbar stays as it was, because Explorer was not ready: start the engine again
      - the taskbar is black, because the window behind the background is not see-through: set its accent state

    -Install adds a shortcut in the Startup folder that runs this script hidden at logon, and turns off
    TranslucentTB's own "Open at boot", which starts too early. What the last logon run did is in
    %LOCALAPPDATA%\transparent_taskbar.log.

.EXAMPLE
    start at every logon, and now:
    .\transparent_taskbar.ps1 -Install

    apply the settings (or repair it) now:
    .\transparent_taskbar.ps1

    try the other engine or look, without changing the settings:
    .\transparent_taskbar.ps1 -Engine translucenttb -Background gruvbox

    another colour, half transparent (#RRGGBB or #RRGGBBAA):
    .\transparent_taskbar.ps1 -Color '#00000080'

    build the DLL again after changing it, and use the new one:
    .\transparent_taskbar.ps1 -Build

    the settings, what is running and what the taskbar shows:
    .\transparent_taskbar.ps1 -Status

    back to the normal taskbar until the next logon:
    .\transparent_taskbar.ps1 -Stop

    no longer at logon, and back to the normal taskbar:
    .\transparent_taskbar.ps1 -Remove

    print the commands instead of running them:
    .\transparent_taskbar.ps1 -Engine custom -ShowCmd
#>
param(
    # Start this script at logon (and install TranslucentTB if it is the engine and missing)
    [switch]$Install,
    # Take it out of the logon and go back to the normal taskbar
    [switch]$Remove,
    # Go back to the normal taskbar until the next logon
    [switch]$Stop,
    # Show the settings, what is running and what the taskbar shows
    [switch]$Status,

    # What paints the taskbar in this run: my own DLL or TranslucentTB
    [ValidateSet('custom', 'translucenttb')]
    [string]$Engine,
    # The look in this run
    [ValidateSet('transparent', 'gruvbox')]
    [string]$Background,
    # Another colour in this run, #RRGGBB or #RRGGBBAA (AA 00: fully transparent, FF: solid)
    [ValidatePattern('^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$')]
    [string]$Color,

    # Build the custom DLL first, also when there is one
    [switch]$Build,
    # How many times the engine is started before giving up
    [int]$Attempts = 4,
    # Seconds to let the desktop settle first; only used with -Startup
    [int]$Delay = 8,
    # Run by the logon shortcut: wait for the taskbar and -Delay, and write the log
    [switch]$Startup,

    # Print the commands instead of running them
    [switch]$ShowCmd
)

# ---------- settings ----------
# The whole thing. $false: the taskbar is left as Windows draws it, at logon too
$TaskbarStyleEnabled = $true
# $true: my own DLL paints it. $false: TranslucentTB does
$TaskbarUseCustomDll = $true
# $true: solid $GruvboxDark. $false: $Transparent
$TaskbarGruvbox = $false

# The colours, #RRGGBBAA (AA 00: fully transparent, FF: solid)
$Transparent = '#00000000'
$GruvboxDark = '#282828FF'                   # the background of wezterm's 'Gruvbox Dark (Gogh)'

# ---------- print helpers ----------
function Write-Ok   ([string]$m) { Write-Host "[ ok ] $m" -ForegroundColor Green }
function Write-Err  ([string]$m) { Write-Host "[err ] $m" -ForegroundColor Red }
function Write-Warn ([string]$m) { Write-Host "[warn] $m" -ForegroundColor DarkYellow }
function Write-Info ([string]$m) { Write-Host "[info] $m" -ForegroundColor Cyan }
function Write-Note ([string]$m) { Write-Host "[note] $m" -ForegroundColor Magenta }

# ---------- constants ----------
$EngineCustom = 'custom'
$EngineTranslucentTb = 'translucenttb'

# my own DLL
$TapName = 'taskbar_tap'
$TapProject = if ($env:code_root_dir) { Join-Path $env:code_root_dir "dev/cpp/my_cplusplus/$TapName" }
$TapBuildDir = if ($TapProject) { Join-Path $TapProject 'build' }
$TapBuilt = if ($TapProject) { Join-Path $TapBuildDir "Release/$TapName.dll" }
$TapCopyDir = Join-Path $env:LOCALAPPDATA $TapName   # Explorer locks what it loads, so it gets a copy
$TapClass = '6e3b0b52-6b0c-4b0e-9c57-2f5d1d0c7a41'   # CLSID_TaskbarTap in taskbar_tap.cpp

# TranslucentTB
$AppName = 'TranslucentTB'                   # process, window title, app id and startup task id
$WingetId = 'CharlesMilette.TranslucentTB'
$PackageName = '28017CharlesMilette.TranslucentTB'
$PackageFamily = "${PackageName}_v826wp6bftszj"
$AppShellPath = "shell:AppsFolder\$PackageFamily!$AppName"
$SettingsPath = "$env:LOCALAPPDATA\Packages\$PackageFamily\RoamingState\settings.json"
$StartupTaskKey = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\' +
    "AppModel\SystemAppData\$PackageFamily\$AppName"
$StartupTaskOff = 0                          # StartupTaskState.Disabled, what the app itself sets
$AppAccent = 'clear'                         # its accent that paints a plain colour, a see-through one too
$DefaultSettings = [ordered]@{
    '$schema'                   = 'https://TranslucentTB.github.io/settings.schema.json'
    desktop_appearance          = [ordered]@{ accent = $AppAccent; color = $Transparent; show_line = $false }
    task_view_opened_appearance = [ordered]@{ enabled = $false }
}

$ShortcutPath = Join-Path ([Environment]::GetFolderPath('Startup')) 'transparent_taskbar.lnk'
# conhost --headless runs a console program without any window, so nothing flashes at logon
$ShortcutTarget = "$env:SystemRoot\System32\conhost.exe"
$ShortcutArguments = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass ' +
    "-File `"$PSCommandPath`" -Startup"
$LogPath = "$env:LOCALAPPDATA\transparent_taskbar.log"

$TaskbarWaitSeconds = 120                    # for Explorer's taskbar to appear at logon
$StartSeconds = 10                           # for an engine to be up after its start
$ApplySeconds = 3                            # for the taskbar to show the colour after that
$StopSeconds = 5
$RetrySeconds = 2                            # between two attempts
$PollMs = 300

# ---------- windows api ----------
# what loads the DLL into Explorer and commands it (also printed by -ShowCmd)
$TapApi = @'
[DllImport("Windows.UI.Xaml.dll", CharSet = CharSet.Unicode)]
public static extern int InitializeXamlDiagnosticsEx(string connection, uint process, string diagnosticsDll, string tapDll, Guid tapClass, string data);
[DllImport("user32.dll", CharSet = CharSet.Unicode)]
public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string windowClass, string title);
[DllImport("user32.dll")]
public static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr w, IntPtr l, uint flags, uint milliseconds, out IntPtr result);
'@
if (-not ('TransparentTaskbar.Native' -as [type])) {
    Add-Type -Namespace TransparentTaskbar -Name Native -MemberDefinition ($TapApi + @'

public struct Rect { public int Left, Top, Right, Bottom; }
[StructLayout(LayoutKind.Sequential)] struct AccentPolicy { public int State, Flags; public uint Color; public int Animation; }
[StructLayout(LayoutKind.Sequential)] struct AttributeData { public int Attribute; public IntPtr Data; public int Size; }

[DllImport("user32.dll")] static extern int SetWindowCompositionAttribute(IntPtr window, ref AttributeData data);
[DllImport("user32.dll")] static extern bool PostMessage(IntPtr window, uint message, IntPtr w, IntPtr l);
[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern IntPtr GetShellWindow();
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
[DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr window, IntPtr dc, uint flags);

const int WCA_ACCENT_POLICY = 19;
const int ACCENT_TRANSPARENT = 6;
const uint WM_CLOSE = 0x0010;
const uint SMTO_ABORTIFHUNG = 2;
const int ERROR_NOT_FOUND = unchecked((int)0x80070490);   // the connection name is taken
const int MAX_CONNECTIONS = 64;
const uint COMMAND_MS = 3000;
static readonly IntPtr HWND_MESSAGE = new IntPtr(-3);
// taskbar_tap.cpp's window and commands
const string TAP_WINDOW = "TaskbarTapWindow";
public const uint TAP_PAINT = 0x8000, TAP_RESTORE = 0x8001, TAP_QUIT = 0x8002;

public static IntPtr Taskbar() { return FindWindowEx(IntPtr.Zero, IntPtr.Zero, "Shell_TrayWnd", null); }

// makes the window behind the taskbar's own background see-through, on every monitor
public static void SetTaskbarsSeeThrough() {
    foreach (string cls in new[] { "Shell_TrayWnd", "Shell_SecondaryTrayWnd" }) {
        IntPtr window = IntPtr.Zero;
        while ((window = FindWindowEx(IntPtr.Zero, window, cls, null)) != IntPtr.Zero) {
            var policy = new AccentPolicy { State = ACCENT_TRANSPARENT };
            int size = Marshal.SizeOf(policy);
            IntPtr memory = Marshal.AllocHGlobal(size);
            try {
                Marshal.StructureToPtr(policy, memory, false);
                var data = new AttributeData { Attribute = WCA_ACCENT_POLICY, Data = memory, Size = size };
                SetWindowCompositionAttribute(window, ref data);
            }
            finally { Marshal.FreeHGlobal(memory); }
        }
    }
}

public static bool CloseApp(string title) {
    IntPtr window = FindWindowEx(IntPtr.Zero, IntPtr.Zero, "TrayWindow", title);
    return window != IntPtr.Zero && PostMessage(window, WM_CLOSE, IntPtr.Zero, IntPtr.Zero);
}

// the tap in Explorer: of that DLL file, or of any when dll is empty (which is how PowerShell passes $null)
public static IntPtr FindTap(string dll) { return FindWindowEx(HWND_MESSAGE, IntPtr.Zero, TAP_WINDOW, string.IsNullOrEmpty(dll) ? null : dll); }

// its answer (for TAP_PAINT the number of rectangles painted), 0 when there was none
public static int CommandTap(IntPtr tap, uint command, uint argb) {
    IntPtr result;
    if (SendMessageTimeout(tap, command, IntPtr.Zero, new IntPtr((long)argb), SMTO_ABORTIFHUNG, COMMAND_MS, out result) == IntPtr.Zero) return 0;
    return result.ToInt32();
}

// a command without a colour, for every tap there is
public static void CommandTaps(uint command) {
    var taps = new System.Collections.Generic.List<IntPtr>();
    for (IntPtr tap = FindTap(null); tap != IntPtr.Zero; tap = FindWindowEx(HWND_MESSAGE, tap, TAP_WINDOW, null)) taps.Add(tap);
    foreach (IntPtr tap in taps) CommandTap(tap, command, 0);
}

// loads the DLL into the process of the taskbar; an HRESULT
public static int LoadTap(string dll, Guid tapClass, uint argb) {
    uint process;
    GetWindowThreadProcessId(Taskbar(), out process);
    int result = ERROR_NOT_FOUND;
    for (int i = 1; i <= MAX_CONNECTIONS && result == ERROR_NOT_FOUND; i++)
        result = InitializeXamlDiagnosticsEx("VisualDiagConnection" + i, process, "", dll, tapClass, argb.ToString("X8"));
    return result;
}
'@)
}
Add-Type -AssemblyName System.Drawing
[void][TransparentTaskbar.Native]::SetProcessDPIAware()   # real pixels, also with display scaling

# ---------- this run's engine and colour ----------
if (-not $Engine) { $Engine = if ($TaskbarUseCustomDll) { $EngineCustom } else { $EngineTranslucentTb } }
$UseCustom = $Engine -eq $EngineCustom
$Look = if ($Color) { $Color }
    elseif ($Background) { if ($Background -eq 'gruvbox') { $GruvboxDark } else { $Transparent } }
    elseif ($TaskbarGruvbox) { $GruvboxDark }
    else { $Transparent }
if ($Look.Length -eq 7) { $Look += 'FF' }
$Look = $Look.ToUpperInvariant()
$Rgba = [Convert]::ToUInt32($Look.Substring(1), 16)
$LookR = ($Rgba -shr 24) -band 0xFF; $LookG = ($Rgba -shr 16) -band 0xFF; $LookB = ($Rgba -shr 8) -band 0xFF; $LookA = $Rgba -band 0xFF
$Argb = [Convert]::ToUInt32(('{0:X2}{1:X2}{2:X2}{3:X2}' -f $LookA, $LookR, $LookG, $LookB), 16)

# ---------- checks ----------
function Get-App { Get-Process -Name $AppName -ErrorAction SilentlyContinue }

function Get-AppPackage { Get-AppxPackage -Name $PackageName }

# Whether the taskbar shows $Look: compares its lowest pixels, below the icons, with $Look over the desktop
# window's own picture of the same place. $null when the screen or that picture can't be read
function Test-Look {
    $samples = 24; $rowFromBottom = 4; $tolerance = 12; $enough = 0.8
    $PW_RENDERFULLCONTENT = 2

    $bar = New-Object TransparentTaskbar.Native+Rect
    $desk = New-Object TransparentTaskbar.Native+Rect
    $shell = [TransparentTaskbar.Native]::GetShellWindow()
    if (-not [TransparentTaskbar.Native]::GetWindowRect([TransparentTaskbar.Native]::Taskbar(), [ref]$bar)) { return $null }
    if (-not [TransparentTaskbar.Native]::GetWindowRect($shell, [ref]$desk)) { return $null }
    $width = $bar.Right - $bar.Left
    $row = $bar.Bottom - $rowFromBottom

    $screenImage = New-Object Drawing.Bitmap $width, 1
    $deskImage = New-Object Drawing.Bitmap ($desk.Right - $desk.Left), ($desk.Bottom - $desk.Top)
    try {
        $graphics = [Drawing.Graphics]::FromImage($screenImage)
        try { $graphics.CopyFromScreen($bar.Left, $row, 0, 0, $screenImage.Size) } finally { $graphics.Dispose() }

        $graphics = [Drawing.Graphics]::FromImage($deskImage)
        try {
            $dc = $graphics.GetHdc()
            try { $printed = [TransparentTaskbar.Native]::PrintWindow($shell, $dc, $PW_RENDERFULLCONTENT) }
            finally { $graphics.ReleaseHdc($dc) }
        }
        finally { $graphics.Dispose() }
        if (-not $printed) { return $null }

        $opacity = $LookA / 255
        $same = 0
        for ($i = 0; $i -lt $samples; $i++) {
            $x = [int](($i + 0.5) * $width / $samples)
            $seen = $screenImage.GetPixel($x, 0)
            $behind = $deskImage.GetPixel($bar.Left + $x - $desk.Left, $row - $desk.Top)
            $off = 0
            foreach ($channel in @($seen.R, $behind.R, $LookR), @($seen.G, $behind.G, $LookG), @($seen.B, $behind.B, $LookB)) {
                $expected = $opacity * $channel[2] + (1 - $opacity) * $channel[1]
                $off = [Math]::Max($off, [Math]::Abs($channel[0] - $expected))
            }
            if ($off -le $tolerance) { $same++ }
        }
        return ($same / $samples) -ge $enough
    }
    catch { return $null }   # e.g. the screen can't be read while it is locked
    finally { $screenImage.Dispose(); $deskImage.Dispose() }
}

function Wait-Until([scriptblock]$Condition, [double]$Seconds) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    do {
        if (& $Condition) { return $true }
        Start-Sleep -Milliseconds $PollMs
    } while ($watch.Elapsed.TotalSeconds -lt $Seconds)
    return $false
}

# ---------- my own DLL ----------
function Get-TapBuildCommands {
    , @('-S', $TapProject, '-B', $TapBuildDir, '-A', 'x64')
    , @('--build', $TapBuildDir, '--config', 'Release')
}

function Build-Tap {
    if (-not $TapProject -or -not (Test-Path -LiteralPath $TapProject)) {
        Write-Err "the project of $TapName.dll is not at '$TapProject' (code_root_dir)"
        return $false
    }
    if (-not (Get-Command cmake -ErrorAction SilentlyContinue)) {
        Write-Err "cmake is missing: winget install Kitware.CMake, and Visual Studio's C++ workload"
        return $false
    }
    foreach ($arguments in Get-TapBuildCommands) {
        Write-Info "cmake $($arguments -join ' ')"
        $output = & cmake @arguments
        if ($LASTEXITCODE -ne 0) {
            $output | Write-Host
            Write-Err "$TapName.dll was not built"
            return $false
        }
    }
    Write-Ok "built $TapBuilt"
    return $true
}

# The copy Explorer loads, named after its content: a new build never meets the locked file of the old one
function Get-TapCopyPath {
    $hash = (Get-FileHash -LiteralPath $TapBuilt -Algorithm SHA256).Hash.Substring(0, 8).ToLowerInvariant()
    Join-Path $TapCopyDir "${TapName}_$hash.dll"
}

function Copy-Tap {
    $copy = Get-TapCopyPath
    if (-not (Test-Path -LiteralPath $copy)) {
        [void](New-Item -ItemType Directory -Force -Path $TapCopyDir)
        # the copies of older builds; the ones still in Explorer can't be deleted and stay
        Get-ChildItem -LiteralPath $TapCopyDir -Filter "${TapName}_*.dll" | Remove-Item -Force -ErrorAction SilentlyContinue
        Copy-Item -LiteralPath $TapBuilt -Destination $copy
    }
    return $copy
}

# One attempt: whether the DLL painted something
function Start-Tap([string]$Dll) {
    $file = Split-Path -Leaf $Dll
    if ([TransparentTaskbar.Native]::FindTap($file) -eq [IntPtr]::Zero) {
        [TransparentTaskbar.Native]::CommandTaps([TransparentTaskbar.Native]::TAP_QUIT)   # of an older build
        Write-Info "loading $file into Explorer"
        $result = [TransparentTaskbar.Native]::LoadTap($Dll, [guid]$TapClass, $Argb)
        if ($result -lt 0) { Write-Warn ('Explorer did not load it: 0x{0:X8}' -f $result); return $false }
    }
    Wait-Until {
        $tap = [TransparentTaskbar.Native]::FindTap($file)
        $tap -ne [IntPtr]::Zero -and [TransparentTaskbar.Native]::CommandTap($tap, [TransparentTaskbar.Native]::TAP_PAINT, $Argb) -gt 0
    } $StartSeconds
}

# Back to Explorer's own background. The DLL stays loaded, idle
function Stop-Tap { [TransparentTaskbar.Native]::CommandTaps([TransparentTaskbar.Native]::TAP_RESTORE) }

# ---------- TranslucentTB ----------
function Install-App {
    if (Get-AppPackage) { return $true }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Err "winget is missing; install $AppName from the Microsoft Store and run this again"
        return $false
    }
    Write-Info "installing $AppName"
    winget install --id $WingetId --exact --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity | Write-Host
    if (Get-AppPackage) { return $true }
    Write-Err "winget could not install $AppName"
    return $false
}

function Read-Settings {
    # the app writes a // comment on the first line, which ConvertFrom-Json of PowerShell 5.1 rejects
    $lines = [IO.File]::ReadAllLines($SettingsPath) | Where-Object { $_ -notmatch '^\s*//' }
    ($lines -join "`n") | ConvertFrom-Json
}

function Save-Settings($Settings) {
    [void](New-Item -ItemType Directory -Force -Path (Split-Path -Parent $SettingsPath))
    [IO.File]::WriteAllText($SettingsPath, ($Settings | ConvertTo-Json -Depth 10))
}

# Its accent and colour from $Look, the rest as it is. A running TranslucentTB reads the file again by itself
function Update-Settings {
    if (-not (Test-Path -LiteralPath $SettingsPath)) { Save-Settings $DefaultSettings }
    $settings = Read-Settings
    if (-not $settings.desktop_appearance) { $settings | Add-Member -Force desktop_appearance ([pscustomobject]@{}) }
    $appearance = $settings.desktop_appearance
    if ($appearance.accent -eq $AppAccent -and $appearance.color -eq $Look) { return }
    $appearance | Add-Member -Force accent $AppAccent
    $appearance | Add-Member -Force color $Look
    Save-Settings $settings
}

function Start-App {
    if (Get-App) { return $true }
    Write-Info "starting $AppName"
    Start-Process $AppShellPath
    Wait-Until { Get-App } $StartSeconds
}

function Stop-App {
    if (-not (Get-App)) { return }
    [void][TransparentTaskbar.Native]::CloseApp($AppName)   # a clean exit, which restores the taskbar
    if (-not (Wait-Until { -not (Get-App) } $StopSeconds)) { Get-App | Stop-Process -Force -Confirm:$false }
}

# TranslucentTB registers its own logon start the first time it runs
function Disable-AppStartupTask {
    if (-not (Test-Path -LiteralPath $StartupTaskKey)) { return }
    if ((Get-ItemProperty -LiteralPath $StartupTaskKey).State -eq $StartupTaskOff) { return }
    Set-ItemProperty -LiteralPath $StartupTaskKey -Name State -Value $StartupTaskOff -Type DWord
    Write-Ok "turned off $AppName's own start at boot"
}

# ---------- both ----------
# Whether the taskbar shows $Look, after setting its accent state when it needs that
function Confirm-Look {
    if (Wait-Until { (Test-Look) -ne $false } $ApplySeconds) { return $true }
    Write-Info 'the taskbar does not show the colour yet, setting its accent state'
    [TransparentTaskbar.Native]::SetTaskbarsSeeThrough()
    Wait-Until { (Test-Look) -ne $false } $ApplySeconds
}

function Start-Look {
    if ($UseCustom) {
        if ($Build -or -not $TapBuilt -or -not (Test-Path -LiteralPath $TapBuilt)) {
            if (-not (Build-Tap)) { return $false }
        }
        $dll = Copy-Tap
        Stop-App
    }
    else {
        if (-not (Install-App)) { return $false }
        Update-Settings
        Stop-Tap
    }
    for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
        $started = if ($UseCustom) { Start-Tap $dll } else { Start-App }
        if ($started -and (Confirm-Look)) { return $true }
        if ($attempt -lt $Attempts) {
            Write-Warn "no effect, trying again ($attempt of $Attempts)"
            if ($UseCustom) { [TransparentTaskbar.Native]::CommandTaps([TransparentTaskbar.Native]::TAP_QUIT) } else { Stop-App }
            Start-Sleep -Seconds $RetrySeconds
        }
    }
    return $false
}

function Install-AtLogon {
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut($ShortcutPath)
    $link.TargetPath = $ShortcutTarget
    $link.Arguments = $ShortcutArguments
    $link.WorkingDirectory = $PSScriptRoot
    $link.Description = 'The look of the taskbar'
    $link.Save()
    Write-Ok "starts at logon: $ShortcutPath"
}

function Show-Status {
    if ($TaskbarStyleEnabled) { Write-Ok "settings   : on, $Engine, $Look" }
    else { Write-Warn 'settings   : off ($TaskbarStyleEnabled in the script)' }
    if (Test-Path -LiteralPath $ShortcutPath) { Write-Ok "at logon   : $ShortcutPath" }
    else { Write-Warn 'at logon   : no, run with -Install' }
    if ($TapBuilt -and (Test-Path -LiteralPath $TapBuilt)) { Write-Ok "custom DLL : $TapBuilt ($((Get-Item -LiteralPath $TapBuilt).LastWriteTime))" }
    else { Write-Warn 'custom DLL : not built' }
    Write-Info "             in Explorer: $(if ([TransparentTaskbar.Native]::FindTap($null) -ne [IntPtr]::Zero) { 'yes' } else { 'no' })"
    $package = Get-AppPackage
    if ($package) { Write-Ok "$AppName : $($package.Version), $(if (Get-App) { "running, pid $((Get-App).Id -join ', ')" } else { 'not running' })" }
    else { Write-Warn "$AppName : not installed" }
    switch (Test-Look) {
        $true { Write-Ok "taskbar    : shows $Look" }
        $false { Write-Warn "taskbar    : does not show $Look" }
        default { Write-Warn 'taskbar    : could not be checked' }
    }
    if (Test-Path -LiteralPath $LogPath) { Write-Info "last logon : $((Get-Item -LiteralPath $LogPath).LastWriteTime), $LogPath" }
}

# ---------- the commands of this run, for -ShowCmd ----------
function Show-Commands {
    Write-Host "# transparent_taskbar.ps1 $GivenArgs" -ForegroundColor DarkGray
    $tapApiCommand = "Add-Type -Namespace TaskbarTap -Name Api -MemberDefinition @'`n$TapApi`n'@"
    $restore = @(
        $tapApiCommand
        "`$tap = [TaskbarTap.Api]::FindWindowEx([IntPtr]-3, [IntPtr]::Zero, 'TaskbarTapWindow', [NullString]::Value)"
        "`$answer = [IntPtr]::Zero; [TaskbarTap.Api]::SendMessageTimeout(`$tap, $([TransparentTaskbar.Native]::TAP_RESTORE), [IntPtr]::Zero, [IntPtr]::Zero, 2, 3000, [ref]`$answer)"
    )
    $close = "Stop-Process -Name $AppName -ErrorAction SilentlyContinue   # the taskbar is restored when it exits"
    if ($Status) {
        "Test-Path '$ShortcutPath'; Test-Path '$TapBuilt'; Get-AppxPackage -Name $PackageName; Get-Process -Name $AppName"
        return
    }
    if ($Remove) { "Remove-Item -LiteralPath '$ShortcutPath'" }
    if ($Stop -or $Remove -or -not $TaskbarStyleEnabled) { $restore; $close; return }
    if ($Install) {
        "`$link = (New-Object -ComObject WScript.Shell).CreateShortcut('$ShortcutPath')"
        "`$link.TargetPath = '$ShortcutTarget'"
        "`$link.Arguments = '$ShortcutArguments'"
        '$link.Save()'
    }
    if ($UseCustom) {
        $built = $TapBuilt -and (Test-Path -LiteralPath $TapBuilt)
        if ($Build -or -not $built) { foreach ($arguments in Get-TapBuildCommands) { "cmake $($arguments -join ' ')" } }
        $close
        $dll = if ($built -and -not $Build) { Get-TapCopyPath } else { "$TapCopyDir\$TapName.dll" }
        if (-not (Test-Path -LiteralPath $dll)) { "New-Item -ItemType Directory -Force '$TapCopyDir'; Copy-Item '$TapBuilt' '$dll'" }
        $tapApiCommand
        '# loads it once per Explorer; the result is an HRESULT, 0 is fine'
        "[TaskbarTap.Api]::InitializeXamlDiagnosticsEx('VisualDiagConnection1', (Get-Process explorer)[0].Id, '', '$dll', '$TapClass', '$('{0:X8}' -f $Argb)')"
        return
    }
    if (-not (Get-AppPackage)) { "winget install --id $WingetId --exact --source winget" }
    $restore
    "# in $SettingsPath"
    "#   `"desktop_appearance`": { `"accent`": `"$AppAccent`", `"color`": `"$Look`" }"
    "Start-Process '$AppShellPath'"
    if ($Install) { "Set-ItemProperty -LiteralPath '$StartupTaskKey' -Name State -Value $StartupTaskOff -Type DWord" }
}

# ---------- main ----------
$GivenArgs = ($PSBoundParameters.GetEnumerator() | ForEach-Object {
    if ($_.Value -is [switch]) { "-$($_.Key)" } else { "-$($_.Key) '$($_.Value)'" }
}) -join ' '

if ($ShowCmd) { Show-Commands; exit 0 }
if ($Status) { Show-Status; exit 0 }

if ($Stop -or $Remove) {
    if ($Remove) {
        if (Test-Path -LiteralPath $ShortcutPath) {
            Remove-Item -LiteralPath $ShortcutPath -Force -Confirm:$false
            Write-Ok 'no longer starts at logon'
        }
        else { Write-Warn 'it was not set to start at logon' }
    }
    Stop-Tap
    Stop-App
    Write-Ok 'the taskbar is back to normal'
    if ($Remove -and (Get-AppPackage)) { Write-Note "$AppName is still installed; remove it with: winget uninstall --id $WingetId" }
    exit 0
}

if ($Startup) {
    [void](Start-Transcript -LiteralPath $LogPath -Force)
    if (-not (Wait-Until { [TransparentTaskbar.Native]::Taskbar() -ne [IntPtr]::Zero } $TaskbarWaitSeconds)) {
        Write-Err 'no taskbar appeared'
        [void](Stop-Transcript)
        exit 1
    }
    Start-Sleep -Seconds $Delay
}

if ($Install) { Install-AtLogon }
if ($TaskbarStyleEnabled) {
    $applied = Start-Look
    if ($Install) { Disable-AppStartupTask }
    if ($applied) { Write-Ok "the taskbar shows $Look ($Engine)" }
    else { Write-Err "the taskbar does not show $Look ($Engine); -Status shows more, and -Engine tries the other one" }
}
else {
    Stop-Tap
    Stop-App
    $applied = $true
    Write-Note 'switched off ($TaskbarStyleEnabled in the script): the taskbar is as Windows draws it'
}

if ($Startup) { [void](Stop-Transcript) }
if (-not $applied) { exit 1 }
