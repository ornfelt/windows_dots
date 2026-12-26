# User modules from a local copy when Documents is on a network share (work PCs:
# \\seusers...\homedir$). Otherwise every module lookup searches the share - the
# "Searching for available modules ... Searching UNC share" progress - and
# PSReadLine / PSFzf load from it, which made a new shell take 6-12 s.
# Install-Module -Scope CurrentUser still installs onto the share, so a module or
# version there that the local copy lacks is copied over on the next start.
# .NET calls only up to the PSModulePath change: the first cmdlet call from a
# module that isn't loaded yet would search the share too.
function Test-ProfileNetworkPath([string]$Path) {
    $Path.StartsWith('\\') -or ([IO.Path]::IsPathRooted($Path) -and
        [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).DriveType -eq [IO.DriveType]::Network)
}
$UserModulePath = [IO.Path]::Combine([Environment]::GetFolderPath('MyDocuments'), 'WindowsPowerShell\Modules')
$UserModulePathIsRemote = Test-ProfileNetworkPath $UserModulePath
if ($UserModulePathIsRemote -and [IO.Directory]::Exists($UserModulePath)) {
    $LocalModulePath = [IO.Path]::Combine($env:LOCALAPPDATA, 'WindowsPowerShell\Modules')
    $LocalModuleCopyFailed = $false
    foreach ($module in [IO.Directory]::GetDirectories($UserModulePath)) {
        $localModule = [IO.Path]::Combine($LocalModulePath, [IO.Path]::GetFileName($module))
        $missing = -not [IO.Directory]::Exists($localModule) -or
            @([IO.Directory]::GetDirectories($module) | Where-Object {
                -not [IO.Directory]::Exists([IO.Path]::Combine($localModule, [IO.Path]::GetFileName($_))) }).Count -gt 0
        if (-not $missing) { continue }
        if (-not [Console]::IsOutputRedirected) {
            $Host.UI.WriteLine("profile: copying module $([IO.Path]::GetFileName($module)) from the network share to $LocalModulePath")
        }
        & "$env:SystemRoot\System32\robocopy.exe" $module $localModule /E /NFL /NDL /NJH /NJS /NP > $null
        if ($LASTEXITCODE -ge 8) { $LocalModuleCopyFailed = $true }  # robocopy: 0-7 is success
    }
    if (-not $LocalModuleCopyFailed -and [IO.Directory]::Exists($LocalModulePath)) {
        $env:PSModulePath = (@($LocalModulePath) + @($env:PSModulePath -split ';' | Where-Object {
            $_ -and $_.TrimEnd('\') -ne $UserModulePath -and $_.TrimEnd('\') -ne $LocalModulePath })) -join ';'
    }
}

Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

# Note: to reload profile, run:
# . $PROFILE

# Setup hints: parts of this profile that need something installed or set are
# skipped when it is missing, and a hint says what to install/set to enable
# them. Set to $false to silence the hints on a machine that lacks them on purpose
$ProfileShowSetupHints = $true

function Write-ProfileSetupHint([string]$Message) {
    # Not when stdout is redirected (`powershell -Command ...` from scripts or
    # wezterm), where the hint would end up in the output of the command
    if (-not $ProfileShowSetupHints -or [Console]::IsOutputRedirected) { return }
    Write-Host "profile: $Message" -ForegroundColor Magenta
}

# Oh-My-Posh
#oh-my-posh init pwsh | Invoke-Expression
#$omp_config = Join-Path $PSScriptRoot ".\custom_cobalt.omp.json"
#oh-my-posh --init --shell pwsh --config $omp_config | Invoke-Expression

# PSReadLine
#Install-Module -Name PSReadLine -Force -Scope CurrentUser
Import-Module PSReadLine
Set-PSReadLineOption -BellStyle None
# PredictionSource/PredictionViewStyle and the NextSuggestion/PreviousSuggestion
# functions need PSReadLine 2.2.0+, while Windows PowerShell 5.1 ships with 2.0.0
$PSReadLineVersion = (Get-Module PSReadLine | Sort-Object Version -Descending | Select-Object -First 1).Version
$PSReadLineHasPrediction = $PSReadLineVersion -ge [version]'2.2.0'
if (-not $PSReadLineHasPrediction) {
    Write-ProfileSetupHint ("PSReadLine $PSReadLineVersion is too old for predictions and Ctrl+n/Ctrl+p (needs 2.2.0+). " +
        "Install a newer one with: Install-Module PSReadLine -Scope CurrentUser -Force -SkipPublisherCheck (then restart the shell)")
}
# Both of these throw when stdout is redirected - which is the case for every
# `powershell -Command ...` started from a script or from wezterm - printing
# two errors and paying for the exceptions on each such run
if ($PSReadLineHasPrediction -and -not [Console]::IsOutputRedirected) {
    Set-PSReadLineOption -PredictionSource History
    Set-PSReadLineOption -PredictionViewStyle ListView
}
Set-PSReadLineOption -EditMode Vi
#Set-PSReadLineOption -EditMode Windows

if ($PSReadLineHasPrediction) {
    Set-PSReadLineKeyHandler -Chord 'Ctrl+n' -Function NextSuggestion
    Set-PSReadLineKeyHandler -Chord 'Ctrl+p' -Function PreviousSuggestion
}

# Fzf
# fzf.exe is needed by PSFzf and by the Ctrl+t and Alt+d handlers below
$HasFzf = [bool](Get-Command fzf -ErrorAction SilentlyContinue)
if (-not $HasFzf) {
    Write-ProfileSetupHint "fzf not found on PATH - Ctrl+t, Alt+d and the PSFzf bindings are disabled. Install it with: winget install junegunn.fzf"
}
#Install-Module -Name PSFzf -Force -Scope CurrentUser
# PSFzf is imported once the shell sits idle at its first prompt (PowerShell.OnIdle), not
# here: the import took ~0.5 s of every start. Alt+t and Ctrl+r pressed before that import
# it first; its exported commands (Invoke-FuzzySetLocation, ...) load it when first used
$HasPSFzfModule = @($env:PSModulePath -split ';' | Where-Object {
    $_ -and [IO.Directory]::Exists([IO.Path]::Combine($_, 'PSFzf')) }).Count -gt 0
if (-not $HasPSFzfModule) {
    Write-ProfileSetupHint "PSFzf module not installed - Alt+t, Ctrl+r, Alt+c, Ctrl+f, Ctrl+g and Ctrl+k are disabled. Install it with: Install-Module -Name PSFzf -Scope CurrentUser -Force"
}
$HasPSFzf = $HasFzf -and $HasPSFzfModule
# Make FZF be case insensitive
$env:_PSFZF_FZF_DEFAULT_OPTS = '-i'
#Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+f' -PSReadlineChordReverseHistory 'Ctrl+r'

# alt 1: PSFzf with built-in provider
#Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordReverseHistory 'Ctrl+r'
if ($HasPSFzf) {
    function Import-ProfilePSFzf {
        if ($global:ProfilePSFzfLoaded) { return }
        Import-Module PSFzf -Global -ErrorAction Stop
        Set-PsFzfOption -PSReadlineChordProvider 'Alt+t'
        Set-PsFzfOption -PSReadlineChordReverseHistory 'Ctrl+r'
        $global:ProfilePSFzfLoaded = $true
    }
    # Alt+c in Vi command mode only: the import used to bind it there while Alt+c was still
    # free, the profile binds its own Alt+c (insert mode) further down
    $psfzfStubs = @(
        @{ Chord = 'Alt+t'; Modes = 'Insert', 'Command'; Brief = 'Fzf Provider Select'
            Description = 'Imports PSFzf (not loaded yet), then runs its handler'
            Run = { Import-ProfilePSFzf; & (Get-Module PSFzf) Invoke-FzfPsReadlineHandlerProvider } }
        @{ Chord = 'Ctrl+r'; Modes = 'Insert', 'Command'; Brief = 'Fzf Reverse History Select'
            Description = 'Imports PSFzf (not loaded yet), then runs its handler'
            Run = { Import-ProfilePSFzf; & (Get-Module PSFzf) Invoke-FzfPsReadlineHandlerHistory } }
        @{ Chord = 'Alt+c'; Modes = 'Command'; Brief = 'Fzf Set Location'
            Description = 'Run fzf to select directory to set current location'
            Run = { Import-ProfilePSFzf; & (Get-Module PSFzf) Invoke-FzfPsReadlineHandlerSetLocation } }
    )
    foreach ($stub in $psfzfStubs) {
        foreach ($mode in $stub.Modes) {
            Set-PSReadLineKeyHandler -Chord $stub.Chord -ViMode $mode -BriefDescription $stub.Brief `
                -Description $stub.Description -ScriptBlock $stub.Run
        }
    }
    Remove-Variable stub, mode, psfzfStubs
    $null = Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -MaxTriggerCount 1 -SupportEvent -Action { Import-ProfilePSFzf }
}

# alt 2: custom normalizing, but slow due to Get-ChildItem recursion 
function Test-IsHomeDirPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    return $Path -match 'se-.*-01'
}

function Convert-DisplayPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    # Remove PowerShell provider prefix if present
    $Path = $Path -replace '^Microsoft\.PowerShell\.Core\\FileSystem::', ''

    # Normalize mapped home-directory path to H:
    $Path = $Path -replace '^.*se-.*-01', 'H:'

    # Replace backslashes with forward slashes
    $Path = $Path -replace '\\', '/'

    # Collapse duplicate forward slashes
    $Path = $Path -replace '/+', '/'

    return $Path
}

function Get-FuzzyFileCandidates {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Root
    )

    $ignoredDirs = @('.git', 'bin', 'obj', 'build')

    Get-ChildItem -LiteralPath $Root -Force -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.PSIsContainer) {
            if ($ignoredDirs -contains $_.Name) {
                return
            }

            $_.FullName
            Get-FuzzyFileCandidates -Root $_.FullName
        }
        else {
            $_.FullName
        }
    }
}

function Invoke-FuzzyProviderNormalized {
    $currentPath = (Get-Location).ProviderPath
    $isHomeDir = Test-IsHomeDirPath $currentPath

    $selected = Get-FuzzyFileCandidates -Root $currentPath |
        ForEach-Object {
            if ($isHomeDir) {
                Convert-DisplayPath $_
            }
            else {
                $_
            }
        } |
        fzf --prompt "Files> "

    if ([string]::IsNullOrWhiteSpace($selected)) {
        return
    }

    # Quote paths with spaces
    if ($selected -match '\s') {
        $selected = '"' + $selected.Replace('"', '\"') + '"'
    }

    [Microsoft.PowerShell.PSConsoleReadLine]::Insert($selected)
}

#Set-PSReadLineKeyHandler -Chord 'Ctrl+t' -ScriptBlock {
#    Invoke-FuzzyProviderNormalized
#}

# alt 3: plain fzf
if ($HasFzf) {
    Set-PSReadLineKeyHandler -Chord 'Ctrl+t' -ScriptBlock {
        $selected = fzf --prompt "Files> "

        if ([string]::IsNullOrWhiteSpace($selected)) {
            return
        }

        # Quote paths with spaces
        if ($selected -match '\s') {
            $selected = '"' + $selected.Replace('"', '\"') + '"'
        }

        [Microsoft.PowerShell.PSConsoleReadLine]::Insert($selected)
    }
}

# These all call PSFzf functions, so they are only bound when PSFzf is loaded
if ($HasPSFzf) {
    Set-PSReadLineKeyHandler -Chord 'Alt+c' -ScriptBlock {
        Invoke-FuzzySetLocation
        # Set-Location inside a key handler doesn't redraw the prompt, so it kept
        # showing the old dir until Enter was pressed. InvokePrompt re-runs prompt
        # in place, which also sends the new cwd to wezterm via OSC 7
        [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
    }

    Set-PSReadLineKeyHandler -Chord 'Ctrl+f' -ScriptBlock {
        Invoke-PsFzfRipgrep
    }

    Set-PSReadLineKeyHandler -Chord 'Ctrl+g' -ScriptBlock {
        Invoke-FuzzyGitStatus
        #Invoke-FuzzyEdit
        #Invoke-FuzzyFasd
        #Invoke-FuzzyZLocation
        #Invoke-FuzzyHistory
        #Invoke-FuzzyScoop
        #Set-LocationFuzzyEverything
    }

    Set-PSReadLineKeyHandler -Chord 'Ctrl+k' -ScriptBlock {
        Invoke-FuzzyKillProcess
    }
}

# disable v -> vim
Set-PSReadLineKeyHandler -ViMode Command -Key 'v' -ScriptBlock { }

# Vi mode yank -> Windows clipboard
Set-PSReadLineKeyHandler -ViMode Command -Chord 'y','y' -ScriptBlock {
    [Microsoft.PowerShell.PSConsoleReadLine]::ViYankLine()
    #Copy-PSReadLineYankToClipboard
    try {
        # debug test
        #Set-Clipboard -Value "test"

        # copy from PS:
        $buffer = $null
        $cursor = 0
        # Get full current command line buffer + cursor position
        [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$buffer, [ref]$cursor)
        if ([string]::IsNullOrEmpty($buffer)) { return }

        # Copy only the line the cursor is on (works even for multi-line)
        $before = if ($cursor -gt 0) { $buffer.Substring(0, $cursor) } else { "" }

        $start = $before.LastIndexOf("`n")
        if ($start -lt 0) { $start = 0 } else { $start += 1 }

        $end = $buffer.IndexOf("`n", $cursor)
        if ($end -lt 0) { $end = $buffer.Length }

        $line = $buffer.Substring($start, $end - $start).TrimEnd("`r")
        Set-Clipboard -Value $line
    } catch { }
}

# Note:
# scripts in my_scripts without "dot-commands":
# Note, the three cd scripts below are used through yazi
# {ps_profile_path}/my_scripts/cd_code_root_dir.ps1
# {ps_profile_path}/my_scripts/cd_my_notes_path.ps1
# {ps_profile_path}/my_scripts/cd_ps_profile_path.ps1
# {ps_profile_path}/my_scripts/chrome_s.ps1
# {ps_profile_path}/my_scripts/closeApplication.ps1
# {ps_profile_path}/my_scripts/copy_path.ps1
# {ps_profile_path}/my_scripts/get_fonts.ps1
# {ps_profile_path}/my_scripts/llama_old.ps1
# {ps_profile_path}/my_scripts/map_util.ps1
# {ps_profile_path}/my_scripts/network_names.ps1
# {ps_profile_path}/my_scripts/playermap_old.ps1
# {ps_profile_path}/my_scripts/task_commands.ps1
# {ps_profile_path}/my_scripts/trust_dirs.ps1
# {ps_profile_path}/my_scripts/unblock_files.ps1
$aliases = @(
    ".cdn", ".cdc", ".cdp", ".ioq3", ".show_wifi", ".list_files", ".list_files_gui",
    ".list_p", ".list_pm", ".acore", ".tcore", ".wcell", ".playermap", ".mpq_server", ".openmw",
    ".stk", ".wow", ".wowbot", ".network_devices", ".network_devices_ping",
	".mangos", ".llama", ".sync_dots", ".docs", ".down", ".cdh", ".clean_shada",
    ".acore_update", ".tcore_update", ".gen_plant", ".gen_merm", ".git_push", ".git_pull", ".git_commit",
    ".cava", ".wc", ".list_mapped_drives", ".wow_wtf_update", ".wow_wtf_fix", ".wow_wtf_sync",
    ".mangos_update", ".cmake", ".cmangos_update", ".mw", ".mww", ".mwr", ".list_colors",
    ".list_std_colors", ".list_all_colors", ".git_ignore", ".help", ".mwd", ".search_conf",
    ".dump_files", ".diff_shader_git", ".build", ".build_py", ".pkg", ".proc", ".copy_git_msg",
    ".sln", ".cmake_old", ".cmake_py", ".fr", ".fr_py", ".fr_cs", ".dots", ".search_env", ".gs",
    ".clean", ".proj_summarize", ".find_files", ".dir_sizes", ".gb", ".go_flags", ".rs_flags",
    ".geo", ".map", ".trans", ".mov", ".mov_py", ".book", ".gfx", ".utils", ".git_diff",
    ".search", ".help_old", ".srclist", ".arg_tests", ".gr", ".gp", "nvcs", ".cmake_build",
    ".audit_diff_commit_info", ".audit_diff_restore", ".gen_commit_msg", ".kill_nvim_servers",
    ".gc", ".gcp", ".gd", ".do_the_thing", ".keycast", ".sql", ".ssms", ".ccs", ".cci",
    ".cos", ".coi", ".pc_info", ".display_info", ".cmake_helper", ".module_sync", ".db_helper", ".git_status",
    ".git_check", ".hash_pc", ".ioq3rs", ".benilla", ".cenilla", ".script_helper", "wezswitch",
    ".opend2", ".d2x", ".openjk", ".openjk_rs", ".space_disks", ".space_repos", ".space_home", ".space_all"
)

foreach ($alias in $aliases) {
    $scriptName = $alias.TrimStart(".")
    Set-Alias -Name $alias -Value "$PSScriptRoot\my_scripts\$scriptName.ps1"
}

# Tab completion for the categories of git_check.ps1 (also through the
# .git_check alias), like the zsh _git_check_repos completion on Linux.
# Directories complete as usual since the script also takes them.
$GitCheckReposCategories = @(
    @('all',      'everything (the default)'),
    @('wow',      'WoW servers, cores and tools'),
    @('term',     'terminals'),
    @('terminal', 'terminals'),
    @('dots',     'term + the dotfiles, dots and WindowsPowerShell repos'),
    @('other',    'everything in no other category'),
    @('x',        'everything in no other category'),
    @('help',     'show help')
)
Register-ArgumentCompleter -CommandName '.git_check', 'git_check.ps1' -ParameterName Targets -ScriptBlock {
    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
    foreach ($category in $GitCheckReposCategories) {
        if ($category[0] -like "$wordToComplete*") {
            [System.Management.Automation.CompletionResult]::new($category[0], $category[0], 'ParameterValue', $category[1])
        }
    }
    Get-ChildItem -Directory -Path "$wordToComplete*" -ErrorAction SilentlyContinue | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_.Name, $_.Name, 'ProviderContainer', $_.FullName)
    }
}

# Custom tab completions per project / exe: every completions\*.ps1 (completions\_lib.ps1
# describes the shape; a new file there is loaded by the next shell). $CustomCompletionAuto off:
# Tab completes files as usual and only the key ($CustomCompletionKey) uses them. The key is
# always on. $CustomCompletionTabMenu off: Tab cycles their values in place instead of a list
$CustomCompletionAuto = $true
$CustomCompletionTabMenu = $true
$CustomCompletionKey = 'Alt+s'

# A local copy of the *.ps1 files in $Source, a folder on a network share: copies the new and
# changed ones and deletes the ones gone from $Source. Returns $Destination, or $Source when
# the copy fails (e.g. another shell starting at the same time)
function Sync-ProfileLocalCopy([string]$Source, [string]$Destination) {
    $temp = $null
    try {
        $names = @{}
        [void][IO.Directory]::CreateDirectory($Destination)
        foreach ($file in ([IO.DirectoryInfo]$Source).GetFiles('*.ps1')) {
            $names[$file.Name] = $true
            $target = [IO.FileInfo][IO.Path]::Combine($Destination, $file.Name)
            if ($target.Exists -and $target.Length -eq $file.Length -and $target.LastWriteTimeUtc -eq $file.LastWriteTimeUtc) { continue }
            # via a temp file, so a shell starting meanwhile never loads a half-written one
            $temp = "$($target.FullName).$PID.tmp"
            [void]$file.CopyTo($temp, $true)
            [IO.File]::SetLastWriteTimeUtc($temp, $file.LastWriteTimeUtc)
            if ($target.Exists) { [IO.File]::Replace($temp, $target.FullName, [NullString]::Value) } else { [IO.File]::Move($temp, $target.FullName) }
            $temp = $null
        }
        foreach ($file in ([IO.DirectoryInfo]$Destination).GetFiles('*.ps1')) {
            if (-not $names.ContainsKey($file.Name)) { $file.Delete() }
        }
        return $Destination
    } catch {
        if ($temp) { try { [IO.File]::Delete($temp) } catch { } }
        return $Source
    }
}

# On a network share (work PCs) the completion files load from a local copy in
# %LOCALAPPDATA%\WindowsPowerShell\completions, refreshed from completions\ on every start:
# ~0.9 s against ~2.3 s from the share. Edit the files in completions\, not the copy
$CompletionsPath = Join-Path $PSScriptRoot 'completions'
if ((Test-ProfileNetworkPath $CompletionsPath) -and [IO.Directory]::Exists($CompletionsPath)) {
    $CompletionsPath = Sync-ProfileLocalCopy $CompletionsPath ([IO.Path]::Combine($env:LOCALAPPDATA, 'WindowsPowerShell\completions'))
}
if (Test-Path -LiteralPath "$CompletionsPath\_lib.ps1") {
    . "$CompletionsPath\_lib.ps1"
}

# wez, wec, rim and keepawake build their paths from $env:code_root_dir
if (-not $env:code_root_dir) {
    Write-ProfileSetupHint "env var code_root_dir is not set - wez, wec and rim are disabled and keepawake will not work. Set it with: setx code_root_dir <dir holding dev> (then restart the shell)"
}

# `wez` runs the custom wezterm launcher from the wezterm checkout, the same way
# `nvcs` runs its script. It lives outside my_scripts, so it gets its own alias.
# `wez help` prints its usage.
$WeztermRunScript = if ($env:code_root_dir) { Join-Path $env:code_root_dir 'dev\rs\wezterm\run-custom-wezterm.ps1' }
if ($WeztermRunScript -and (Test-Path $WeztermRunScript)) {
    Set-Alias -Name wez -Value $WeztermRunScript
}

# `wec` does the same for WecTerm, the C port of wezterm, from its checkout.
# `wec help` prints its usage.
$WectermRunScript = if ($env:code_root_dir) { Join-Path $env:code_root_dir 'dev\c\WecTerm\run-custom-wecterm.ps1' }
if ($WectermRunScript -and (Test-Path $WectermRunScript)) {
    Set-Alias -Name wec -Value $WectermRunScript
}

# `rim` runs rim, the Rust port of Neovim, from its checkout, building the
# release layout first when there is none. Other arguments go to rim;
# `rim help` prints the launcher's usage.
$RimRunScript = if ($env:code_root_dir) { Join-Path $env:code_root_dir 'dev\rs\rim\run-rim.ps1' }
if ($RimRunScript -and (Test-Path $RimRunScript)) {
    Set-Alias -Name rim -Value $RimRunScript
}

function RunChatGPT {
	# python -m revChatGPT.V3 --api_key $env:OPENAI_API_KEY --submit_key enter
    python -m revChatGPT.V3 --api_key $env:OPENAI_API_KEY
}
Set-Alias -Name chatgpt -Value RunChatGPT

$nvimPath = (Get-Command nvim -ErrorAction SilentlyContinue).Source
if ($nvimPath) {
    Set-Alias -Name vim -Value $nvimPath
    Set-Alias -Name vi -Value $nvimPath
}
else {
    Write-ProfileSetupHint "nvim not found on PATH - the vim/vi aliases are disabled and vimu/EDITOR will not work. Install it with: winget install Neovim.Neovim"
}

function run_vimu {
    nvim -u NONE $args
}
Set-Alias -Name vimu -Value run_vimu

# ---------------------------------------------------------------------------
# Which nvim `vim` / `vi` run: my fork or the installed one, with or without
# the servers further down
#
# The fork ({code_root_dir}/dev/c/neovim, its master) starts fast by itself: it
# keeps the compiled config in one file, and finds the language servers on PATH
# with far fewer file lookups. Build and install it with its
#   run-custom-nvim.ps1 -Build -NoRun
# `nvim` stays the installed nvim.
#
# Three switches, user environment variables; 0/off/false/no (any case) means
# off, anything else on. ~/.config/wezterm/lua/wezconf/nvim reads them too:
#   NVIM_USE_FORK     on: the fork, or the installed nvim when there is no fork;
#                     off: the installed nvim. Unset: the same as NVIM_FAST_START
#   WEZ_NVIM_SERVERS  on: attach to a warm server, which runs that same nvim;
#                     off: start it directly. Unset: no servers for the fork with
#                     its fast start, else the hard-coded switch further down
#   NVIM_FAST_START   the faster start of the fork; the fork itself and the nvim
#                     config read it. Unset means on
#
#   setx NVIM_USE_FORK 1      (then restart wezterm and the shells)
#   setx WEZ_NVIM_SERVERS 1
# ---------------------------------------------------------------------------
# A shell in nvim's :terminal inherits that nvim's VIMRUNTIME, which breaks the
# other nvim (the fork and the installed one are different versions)
if ($env:NVIM) { $env:VIMRUNTIME = $null }

# $null when the variable is unset or blank
function Get-EnvSwitch([string]$Name) {
    $value = "$([Environment]::GetEnvironmentVariable($Name))".Trim()
    if (-not $value) { return $null }
    return $value -notmatch '^(0|off|false|no)$'
}

$NvimForkExe = "$env:LOCALAPPDATA\nvim-fork\bin\nvim.exe"
$NvimFastStart = (Get-EnvSwitch 'NVIM_FAST_START') -ne $false
$VimUseFork = Get-EnvSwitch 'NVIM_USE_FORK'
if ($null -eq $VimUseFork) { $VimUseFork = $NvimFastStart }
$VimUseFork = $VimUseFork -and $env:LOCALAPPDATA -and (Test-Path -LiteralPath $NvimForkExe)

# What `vim` / `vi` start, and the servers and their clients run
$VimExe = if ($VimUseFork) { $NvimForkExe } else { $nvimPath }

# ---------------------------------------------------------------------------
# Headless nvim servers (wezterm)
#
# ~/.config/wezterm/lua/wezconf/nvim keeps `nvim --headless --listen ...` servers warm
# and tells every pane about them through WEZ_NVIM_*, so nothing has to be
# configured twice here. Attaching a UI to a warm server costs ~60ms instead of
# the ~2.4s a cold nvim costs with this config.
#
#   vim                 attach to a free server, started first when there is none
#   vim file1 file2     the same, opening those files first
#   nvim                always a plain nvim, never a server
#
# Falls back to a plain nvim whenever no server can be reached.
#
# The fork and the installed nvim have servers of their own, as a client should
# not attach to another version. After a new build of the fork, kill_nvim_servers
# ends the ones that still run the old build.
# ---------------------------------------------------------------------------

# Hard-coded switch: let `vim` attach to a headless server. With this off,
# `vim` starts $VimExe itself.
$VimUseNvimServer = $true

# One switch for all three sides: WEZ_NVIM_SERVERS overrides the switch above,
# and ~/.config/wezterm/lua/wezconf/nvim and .zshrc read the same variable. Unset means
# "use the switch above", but no servers for the fork with its fast start: they
# would hardly be faster. 0/off/false/no (any case) means off, anything else
# means on. Set it as a user environment variable so wezterm sees it too:
#   setx WEZ_NVIM_SERVERS 0   (then restart wezterm and the shells)
$NvimServersSwitch = Get-EnvSwitch 'WEZ_NVIM_SERVERS'
if ($null -ne $NvimServersSwitch) {
    $VimUseNvimServer = $NvimServersSwitch
}
elseif ($VimUseFork -and $NvimFastStart) {
    $VimUseNvimServer = $false
}

# Ask the server to :cd here before attaching. Off, so a reused pool server is
# left exactly as its previous user left it; file arguments are passed as
# absolute paths either way.
#$NvimServerSyncCwd = $false
$NvimServerSyncCwd = $true

# How long to wait for a server that is still starting up
$NvimServerWaitMs = 8000

# How the servers' names begin; what looks for servers of either nvim (wezterm,
# kill_nvim_servers, the background worker) finds both by the first
$NvimPoolPrefix = 'nvim-wez-pool-'
$NvimForkPoolPrefix = "${NvimPoolPrefix}fork-"

function Get-NvimServerAddress([string]$Name) {
    if ($env:OS -eq 'Windows_NT') { return "\\.\pipe\$Name" }
    return (Join-Path $env:WEZ_NVIM_DIR "$Name.sock")
}

function Get-NvimServerNames([string]$Prefix) {
    if ($env:OS -eq 'Windows_NT') {
        return @([System.IO.Directory]::GetFiles('\\.\pipe\') |
            ForEach-Object { $_.Substring($_.LastIndexOf('\') + 1) } |
            Where-Object { $_.StartsWith($Prefix) })
    }
    return @(Get-ChildItem -LiteralPath $env:WEZ_NVIM_DIR -Filter "$Prefix*.sock" -ErrorAction SilentlyContinue |
        ForEach-Object { $_.BaseName })
}

# The servers that run the nvim `vim` uses
function Get-NvimPoolNames {
    if ($VimUseFork) { return @(Get-NvimServerNames $NvimForkPoolPrefix) }
    return @(Get-NvimServerNames $NvimPoolPrefix |
        Where-Object { -not $_.StartsWith($NvimForkPoolPrefix) })
}

function Test-NvimServerReady([string]$Name) {
    if ($env:OS -eq 'Windows_NT') {
        return ([System.IO.Directory]::GetFiles('\\.\pipe\') -contains "\\.\pipe\$Name")
    }
    return (Test-Path -LiteralPath (Get-NvimServerAddress $Name))
}

function Wait-NvimServer([string]$Name, [int]$TimeoutMs) {
    $deadline = (Get-Date).AddMilliseconds($TimeoutMs)
    while ((Get-Date) -lt $deadline) {
        if (Test-NvimServerReady $Name) { return $true }
        Start-Sleep -Milliseconds 50
    }
    return $false
}

function New-NvimServerName {
    $prefix = if ($VimUseFork) { $NvimForkPoolPrefix } else { $NvimPoolPrefix }
    return $prefix + [guid]::NewGuid().ToString('N').Substring(0, 12)
}

function Start-NvimServerProcess([string]$Name) {
    $dir = $env:WEZ_NVIM_DIR
    $addr = Get-NvimServerAddress $Name
    $pidFile = "$dir/$Name.pid"
    # Same bootstrap as in ~/.config/wezterm/lua/wezconf/nvim/servers.lua: the server records its
    # own pid so wezterm can find and kill it later, and removes it on exit
    $boot = "lua local d=[[$dir]] local p=[[$pidFile]] vim.fn.mkdir(d,[[p]]) " +
            "vim.fn.writefile({tostring(vim.fn.getpid())},p) " +
            "vim.api.nvim_create_autocmd('VimLeavePre',{callback=function() vim.fn.delete(p) end})"
    $argLine = '--headless --listen "{0}" --cmd "{1}"' -f $addr, $boot
    Start-Process -FilePath $VimExe -ArgumentList $argLine -WindowStyle Hidden
}

function Get-NvimServerUiCount([string]$Name) {
    # --headless matters here: without it the client starts a whole TUI
    $out = & $VimExe --headless --server (Get-NvimServerAddress $Name) --remote-expr 'len(nvim_list_uis())' 2>$null
    if ($LASTEXITCODE -ne 0) { return -1 }
    $count = 0
    if ([int]::TryParse((($out | Out-String).Trim()), [ref]$count)) { return $count }
    return -1
}

function New-NvimServerLease([string]$Path) {
    # CreateNew is atomic, so two panes cannot claim the same server
    try {
        $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew,
            [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        $bytes = [System.Text.Encoding]::UTF8.GetBytes("pid=$PID pane=$env:WEZTERM_PANE")
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Dispose()
        return $true
    }
    catch { return $false }
}

function Request-NvimServerFromPool {
    $dir = $env:WEZ_NVIM_DIR
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }

    $names = @(Get-NvimPoolNames)
    $claim = $null

    # A server with no lease file is free without having to ask it
    foreach ($name in $names) {
        $lease = Join-Path $dir "$name.lease"
        if (Test-Path -LiteralPath $lease) { continue }
        if (New-NvimServerLease $lease) { $claim = @{ Name = $name; Lease = $lease }; break }
    }

    # Otherwise look for a lease left behind by a pane that was killed: the
    # server is still running but nothing is attached to it any more
    if (-not $claim) {
        foreach ($name in $names) {
            if ((Get-NvimServerUiCount $name) -ne 0) { continue }
            $lease = Join-Path $dir "$name.lease"
            Remove-Item -LiteralPath $lease -Force -ErrorAction SilentlyContinue
            if (New-NvimServerLease $lease) { $claim = @{ Name = $name; Lease = $lease }; break }
        }
    }

    # Pool exhausted, so grow it
    if (-not $claim) {
        $name = New-NvimServerName
        Start-NvimServerProcess $name
        if (Wait-NvimServer $name $NvimServerWaitMs) {
            $lease = Join-Path $dir "$name.lease"
            if (New-NvimServerLease $lease) { $claim = @{ Name = $name; Lease = $lease } }
        }
    }

    # Keep a spare ready, but only start one once the pool is nearly empty.
    # Topping straight back up to the prefill size would mean starting an nvim
    # on every single edit and holding that many idle servers forever.
    # One at a time, so a burst of edits does not start a swarm of them.
    $minFree = 1
    if ($env:WEZ_NVIM_POOL_MIN_FREE) { $minFree = [int]$env:WEZ_NVIM_POOL_MIN_FREE }
    $free = @(Get-NvimPoolNames |
        Where-Object { -not (Test-Path -LiteralPath (Join-Path $dir "$_.lease")) })
    if ($free.Count -le $minFree) { Start-NvimServerProcess (New-NvimServerName) }

    return $claim
}

function Invoke-NvimServer {
    $files = @($args)

    # wezterm keeps no servers
    if (-not $env:WEZ_NVIM_DIR) {
        & $VimExe @files
        return
    }

    $name = $null
    $lease = $null

    $claim = Request-NvimServerFromPool
    if ($claim) { $name = $claim.Name; $lease = $claim.Lease }

    if (-not $name) {
        Write-Host 'vim: no nvim server available, starting a normal nvim' -ForegroundColor Yellow
        & $VimExe @files
        return
    }

    $addr = Get-NvimServerAddress $name
    try {
        if ($NvimServerSyncCwd) {
            $cwd = ((Get-Location).ProviderPath -replace '\\', '/').Replace("'", "''")
            & $VimExe --headless --server $addr --remote-expr "chdir('$cwd')" 2>$null | Out-Null
        }
        if ($files.Count -gt 0) {
            # Made absolute here so they do not depend on the server's own cwd
            $paths = @($files | ForEach-Object {
                $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($_)
            })
            & $VimExe --headless --server $addr --remote @paths 2>$null | Out-Null
        }
        & $VimExe --server $addr --remote-ui
    }
    finally {
        if ($lease) { Remove-Item -LiteralPath $lease -Force -ErrorAction SilentlyContinue }
    }
}

# Overrides the plain `vim` / `vi` aliases set further up; `nvim` is left
# alone, so there is always a way to start an editor without a server
# (only when an nvim is installed, see the hint printed further up otherwise)
if ($VimUseNvimServer -and $VimExe) {
    Set-Alias -Name vim -Value Invoke-NvimServer
    Set-Alias -Name vi -Value Invoke-NvimServer
}
elseif ($VimUseFork) {
    Set-Alias -Name vim -Value $NvimForkExe
    Set-Alias -Name vi -Value $NvimForkExe
}

function Go-Up {
    Set-Location ..
}
Set-Alias .. Go-Up

function Go-Up-Twice {
    Set-Location ../..
}
Set-Alias ... Go-Up-Twice

# mkdir, bash `mkdir -p` style: creates any missing parent dirs and succeeds when the dir
# already exists. -p is accepted (it's always on) so `mkdir -p a/b/c` works as on Linux.
function New-DirRecursive {
    param([switch]$p, [Parameter(Mandatory, ValueFromRemainingArguments)][string[]]$Path)
    foreach ($dir in $Path) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
}
Set-Alias mkdir New-DirRecursive -Option AllScope -Force

# ---------------------------------------------------------------------------
# Directory stack, bash/zsh style
#
#   cd <dir>      change dir; the dir you left goes on the stack
#   cd            go home
#   cd -          back to the previous dir (again: further back)
#   cd +          forward again, undoing a `cd -`
#   cd +N         jump to entry N of `dirs -v`
#   d             list the stack numbered (dirs -v); `d N` / `d +N` is `cd +N`
#   Alt+d         pick a dir from the stack with fzf
#   dirs [-v|-c]  print the stack / numbered / clear it
#   popd          back to the previous dir, like `cd -` but not undoable
#
# Every dir change is recorded, not only those made with cd: the prompt notices
# when the cwd moved (Alt+c, .., scripts) and pushes the dir that was left.
# The stack never holds duplicates or the current dir (entry 0 of `dirs -v`).
# ---------------------------------------------------------------------------

# How many dirs the stack keeps besides the current one; the oldest are dropped
# first. 0 means no limit. Change it live with e.g. `$DirStackMax = 50`
$global:DirStackMax = 20

$global:DirStack = @()    # [0] is the most recently left dir
$global:DirForward = @()  # dirs left by `cd -`, for `cd +`
$global:DirLast = $null   # cwd as last recorded

function Push-DirStack([string]$Left) {
    $seen = @{ $PWD.Path = 1 }  # hashtable keys are case-insensitive, like paths
    $stack = @(@($Left) + $global:DirStack |
        Where-Object { $_ -and -not $seen[$_] } | ForEach-Object { $seen[$_] = 1; $_ })
    if ($global:DirStackMax -gt 0) { $stack = @($stack | Select-Object -First $global:DirStackMax) }
    $global:DirStack = $stack
    $global:DirLast = $PWD.Path
}

# Records a cwd change that did not go through the functions below
function Update-DirStack {
    if ($global:DirLast -and $global:DirLast -ne $PWD.Path) {
        $global:DirForward = @()
        Push-DirStack $global:DirLast
    }
    $global:DirLast = $PWD.Path
}

function Set-LocationWithStack([string]$Path = '~') {
    Update-DirStack
    $here = $PWD.Path
    if ($Path -eq '-') {
        if (-not $global:DirStack) { Write-Error 'cd: directory stack is empty'; return }
        Set-Location -LiteralPath $global:DirStack[0]; if (-not $?) { return }
        $global:DirForward = @($here) + $global:DirForward
        Push-DirStack $null
    }
    elseif ($Path -eq '+') {
        if (-not $global:DirForward) { Write-Error 'cd: nothing to go forward to'; return }
        Set-Location -LiteralPath $global:DirForward[0]; if (-not $?) { return }
        $global:DirForward = @($global:DirForward | Select-Object -Skip 1)
        Push-DirStack $here
    }
    elseif ($Path -match '^\+(\d+)$') {
        $i = [int]$Matches[1]
        if ($i -eq 0) { return }
        if ($i -gt $global:DirStack.Count) { Write-Error "cd: no entry $i in dirs -v"; return }
        Set-Location -LiteralPath $global:DirStack[$i - 1]; if (-not $?) { return }
        $global:DirForward = @()
        Push-DirStack $here
    }
    else {
        Set-Location $Path; if (-not $?) { return }
        $global:DirForward = @()
        Push-DirStack $here
    }
}

function Pop-DirStack {
    if (-not $global:DirStack) { Write-Error 'popd: directory stack is empty'; return }
    Update-DirStack
    Set-Location -LiteralPath $global:DirStack[0]; if (-not $?) { return }
    Push-DirStack $null
}

function dirs([switch]$v, [switch]$c) {
    if ($c) { $global:DirStack = @(); $global:DirForward = @(); return }
    $all = @($PWD.Path) + $global:DirStack | ForEach-Object { $_ -replace "^$([regex]::Escape($HOME))", '~' }
    if (-not $v) { return $all -join '  ' }
    for ($i = 0; $i -lt $all.Count; $i++) { '{0,2}  {1}' -f $i, $all[$i] }
}

function d { if ($args) { Set-LocationWithStack "+$("$($args[0])".TrimStart('+'))" } else { dirs -v } }

# Picks a dir from the stack with fzf, most recent first
function Invoke-FuzzyDirStack {
    $selected = dirs -v | Select-Object -Skip 1 | fzf --prompt "Dirs> " --no-sort
    if ($selected -match '^\s*(\d+)') { Set-LocationWithStack "+$($Matches[1])" }
}

if ($HasFzf) {
    Set-PSReadLineKeyHandler -Chord 'Alt+d' -ScriptBlock {
        Invoke-FuzzyDirStack
        # Redraw the prompt for the new cwd, as for Alt+c
        [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
    }
}

Set-Alias cd Set-LocationWithStack -Option AllScope -Force
Set-Alias pushd Set-LocationWithStack -Option AllScope -Force
Set-Alias popd Pop-DirStack -Option AllScope -Force

function run_keepawake {
    python "$env:code_root_dir\dev\cs\wowbot\keep_awake.py" @args
}
Set-Alias -Name keepawake -Value run_keepawake -Scope Global

function run_health_check {
    & "$env:MY_NOTES_PATH\scripts\health_check.ps1" @args
}

Set-Alias -Name health_check -Value run_health_check -Scope Global
Set-Alias -Name '.health_check' -Value run_health_check -Scope Global

if (-not (Get-Command pwsh.exe -ErrorAction SilentlyContinue)) {
    Set-Alias -Name pwsh -Value powershell.exe
}

function .cc {
    if (Test-Path Env:ANTHROPIC_API_KEY) {
        Remove-Item Env:ANTHROPIC_API_KEY
    }

    $env:CLAUDE_CODE_DISABLE_BG_SHELL_PRESSURE_REAP = "1"
    claude --permission-mode auto @args
}

# The Copilot CLI takes GH_TOKEN/GITHUB_TOKEN over your own login, and env.ps1 puts a
# classic PAT (which it rejects) in GITHUB_TOKEN, so start it without those two.
function copilot {
    $saved = @{}
    foreach ($name in 'GH_TOKEN', 'GITHUB_TOKEN') {
        $value = [Environment]::GetEnvironmentVariable($name, 'Process')
        if ($null -ne $value) {
            $saved[$name] = $value
            [Environment]::SetEnvironmentVariable($name, $null, 'Process')
        }
    }
    try {
        $exe = Get-Command copilot -CommandType ExternalScript, Application -ErrorAction Stop | Select-Object -First 1
        if ($MyInvocation.ExpectingInput) { $input | & $exe @args } else { & $exe @args }
    } finally {
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process') }
    }
}

# Model, effort and theme come from ~/.copilot/settings.json
function .co {
    copilot --allow-all @args
}

# .co with the other context tier than contextTier in the Copilot settings (default <-> long_context),
# for this session only; the settings file is not changed
function .cox {
    $defaultTier = 'default'
    $longTier = 'long_context'
    $copilotHome = if ($env:COPILOT_HOME) { $env:COPILOT_HOME } else { Join-Path $env:USERPROFILE '.copilot' }
    $settingsPath = Join-Path $copilotHome 'settings.json'

    $tier = $null
    if (Test-Path $settingsPath) {
        try {
            $tier = (Get-Content $settingsPath -Raw | ConvertFrom-Json).contextTier
        } catch {
            Write-Error "Could not read contextTier from ${settingsPath}: $_"
            return
        }
    }
    if (-not $tier) { $tier = $defaultTier }

    $otherTier = if ($tier -eq $longTier) { $defaultTier } else { $longTier }
    Write-Host "contextTier in settings: $tier, starting with --context $otherTier"
    .co --context $otherTier @args
}

# For wezterm cwd
# https://wezfurlong.org/wezterm/shell-integration.html#osc-7-on-windows-with-powershell
function prompt {
    Update-DirStack  # record dir changes made without cd (see Directory stack)
    $p = $executionContext.SessionState.Path.CurrentLocation
    $osc7 = ""
    if ($p.Provider.Name -eq "FileSystem") {
        $ansi_escape = [char]27
        $provider_path = $p.ProviderPath -Replace "\\", "/"
        # WezTerm parses this payload as a URI, so a raw '#' (dev/cs/...) would
        # start a fragment and cut the path short - new panes/tabs then failed to
        # inherit the cwd. Percent-encode all but unreserved chars, '/' and ':'
        $provider_path = [regex]::Replace($provider_path, '[^A-Za-z0-9\-._~/:]', {
            param($match)
            ([Text.Encoding]::UTF8.GetBytes($match.Value) | ForEach-Object { '%{0:X2}' -f $_ }) -join ''
        })
        $osc7 = "$ansi_escape]7;file://${env:COMPUTERNAME}/${provider_path}${ansi_escape}\"
    }

    #"${osc7}PS $p$('>' * ($nestedPromptLevel + 1)) ";

    # with color:
    $esc = [char]27
    $psColor = "$esc[38;2;255;140;0m"
    #$pathColor  = "$esc[36m" # cyan
    #$pathColor  = "$esc[34m" # blue
    $pathColor  = "$esc[94m" # bright blue
    $reset = "$esc[0m"

    # Color only the prompt text, keep OSC7 as-is
    # with psColor, pathColor for rest
    #return "${osc7}${psColor}PS ${pathColor}$p$('>' * ($nestedPromptLevel + 1))${reset} "
    # psColor, pathColor and reset for '>'
    #return "${osc7}${psColor}PS ${pathColor}$p${reset}$(' >' * ($nestedPromptLevel + 1)) "
    # username + pathColor
    #return "${osc7}$($env:USERNAME) @ ${pathColor}$p$('>' * ($nestedPromptLevel + 1))${reset} "
    # only use pathColor
    #return "${osc7}${pathColor}PS $p$('>' * ($nestedPromptLevel + 1))${reset} "

    # Only show the leaf directory name, not the full path
    $cwdName = Split-Path -Path $p.ProviderPath -Leaf
    #$cwdName = $cwdName -replace '\\', '/'
    #$cwdName += "/"
    #$cwdName = $cwdName -replace '/+', '/'
    # one-liner:
    $cwdName = ($cwdName -replace '\\', '/') + "/" -replace '/+', '/'
    $user = $env:USERNAME
    $user = $user.Replace('se-', '').Replace('-01', '')
    #return "${osc7}${pathColor}PS $cwdName$('>' * ($nestedPromptLevel + 1))${reset} "
    #return "${osc7}${user} @ ${pathColor}${cwdName}/${reset}> "
    return "${osc7}${user}:${pathColor}${cwdName}${reset} > "
}

# Load all scripts
#Get-ChildItem (Join-Path ('$PSScriptRoot') \my_scripts\) | Where `
#    { $_.Name -notlike '__*' -and $_.Name -like '*.ps1'} | ForEach `
#    { . $_.FullName }

# Source env vars
$Env:EDITOR = "nvim"
$Env:YAZI_FILE_ONE = "C:\Program Files\Git\usr\bin\file.exe"

if (Test-Path -LiteralPath "$PSScriptRoot\env.ps1") {
    . "$PSScriptRoot\env.ps1"
}
else {
    Write-ProfileSetupHint "$PSScriptRoot\env.ps1 not found - create it for this machine's env vars (an empty file is fine)"
}
