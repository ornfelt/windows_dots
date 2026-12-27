# Single tools of {my_notes_path}/scripts. For now env/shell_scripts_to_lf.py (Windows only, so
# not in the .zsh twin: LF line endings for the checked out shell scripts), env/move_env_to_user.ps1
# in {my_notes_path}/env (Windows only too: env.ps1's secrets into user env vars), vim/md_commit_check.py and
# md_commit_stamp.py: the commit stamp at the top of the nvim config's notes
# (scripts/vim/nvim_mds), one note per lua file of {ps_profile_path}/nvim, and their wrappers
# wes/wezterm_md_check.py and wezterm_md_stamp.py: the same for the wezterm config
# (scripts/wes/wezterm_mds, {ps_profile_path}/wezterm). The .zsh twin
# (notes_tools.zsh) covers more tools of scripts/; the completions-sweep adds them here.
# The shape is described in _lib.ps1; the options mirror the scripts' argparse (every switch
# has a --no- twin).
#
#   python md_commit_check.py <Tab>                  the options (the positional: the nvim dir)
#   python md_commit_check.py --file <Tab>           the lua files of {ps_profile_path}/nvim
#   python md_commit_check.py --rev <Tab>            the recent commits of the nvim config (frozen notes)
#   python "$env:my_notes_path\scripts\vim\md_commit_stamp.py" --file <Tab>   from any dir
#   python wezterm_md_check.py --file <Tab>         the lua files of {ps_profile_path}/wezterm
#   python shell_scripts_to_lf.py -<Tab>            the options (the positional: repos or dirs of them)
#   .\move_env_to_user.ps1 -Names <Tab>              the names env_vars_setup.txt manages (never a value)
#
# The launchers are -Named: python's own completion stays for the other scripts of scripts/vim and wes.

# <name>:<what it does>, for --<name> and --no-<name>
$mdCommitSwitches = @(
    'short-commit:the short commit id'
    'verbose:a line for every file'
    'color:colored output (on by default)'
    'debug:print what would be written only'
)
$mdCommitCheckSwitches = @(
    'only-outdated:only the outdated and missing notes'
    'force-update:stamp the outdated notes again'
    'create-missing:create the missing notes (on by default)'
)

# The scripts' default source: {ps_profile_path}/<config> or else the windows_dots clone under {code_root_dir}
function Get-MdCommitSourceDir {
    param([string]$Config)
    if ($env:ps_profile_path) { Join-Path $env:ps_profile_path $Config } else { Join-Path $env:code_root_dir "dev/x/windows_dots/$Config" }
}

# --file: the lua files of the scripts' default source, relative to it
function Get-MdCommitLuaFiles {
    param([string]$Config)
    $source = Get-MdCommitSourceDir $Config
    if (-not (Test-Path -LiteralPath $source)) { return }
    $dirs = @($source) + @(Get-ChildItem -LiteralPath $source -Directory -Recurse | ForEach-Object FullName)
    Get-CustomCompletionCached "md_commit|lua|$source" $dirs {
        $root = (Get-Item -LiteralPath $source).FullName
        Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.lua' | ForEach-Object {
            $relative = $_.FullName.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/'
            New-CompletionValue $relative "a lua file of the $Config config"
        }
    }
}

# --rev: the last commits of the config, newest first, with date and subject
function Get-MdCommitRevs {
    param([string]$Config)
    $source = Get-MdCommitSourceDir $Config
    if (-not (Test-Path -LiteralPath $source)) { return }
    git -C $source log -n 30 --format='%h%x09%ad %s' --date=short -- . 2>$null | ForEach-Object {
        $sha, $subject = $_ -split "`t", 2
        New-CompletionValue $sha $subject
    }
}

function New-MdCommitOptions {
    param([string[]]$Switches, [string]$Config)
    $options = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        @{ Long = 'nvim-dir'; Arg = 'dir'; Help = "the $Config config (named form of the positional)" }
        @{ Long = 'notes-dir'; Arg = 'dir'; Help = 'the dir of the notes' }
        @{ Long = 'file'; Arg = 'lua'; Help = 'only this lua file or its note'; Repeat = $true }
        @{ Long = 'rev'; Arg = 'rev'; Help = 'the lua files and their commits as of this commit (frozen notes)' }
    )
    foreach ($entry in $Switches) {
        $name, $help = $entry -split ':', 2
        $options += @{ Long = $name; Help = $help }
        $options += @{ Long = "no-$name"; Help = "off: $help" }
    }
    $options
}

$mdCommitNvimValues = @{
    dir = '<dir>'
    lua = { param($ctx) Get-MdCommitLuaFiles 'nvim' }
    rev = { param($ctx) Get-MdCommitRevs 'nvim' }
}
$mdCommitWeztermValues = @{
    dir = '<dir>'
    lua = { param($ctx) Get-MdCommitLuaFiles 'wezterm' }
    rev = { param($ctx) Get-MdCommitRevs 'wezterm' }
}

foreach ($mdCommitTool in @(
        @{ Name = 'md_commit_check'; Config = 'nvim' }
        @{ Name = 'md_commit_stamp'; Config = 'nvim' }
        @{ Name = 'wezterm_md_check'; Config = 'wezterm' }
        @{ Name = 'wezterm_md_stamp'; Config = 'wezterm' }
    )) {
    $mdCommitName = $mdCommitTool.Name
    $mdCommitSwitchList = if ($mdCommitName -like '*_check') { $mdCommitSwitches + $mdCommitCheckSwitches } else { $mdCommitSwitches }
    Register-CustomCompletion @{
        Commands      = @($mdCommitName)
        ProjectMarker = @("$mdCommitName.py")
        Title         = $mdCommitName
        Launchers     = @(New-PythonLauncher -Script "$mdCommitName.py" -Named)
        Options       = @(New-MdCommitOptions $mdCommitSwitchList $mdCommitTool.Config)
        Positional    = @{ Arg = 'dir'; Max = 1; ExcludedBy = @('nvim-dir') }
        Values        = $(if ($mdCommitTool.Config -eq 'wezterm') { $mdCommitWeztermValues } else { $mdCommitNvimValues })
    }
}

Register-CustomCompletion @{
    Commands      = @('shell_scripts_to_lf')
    ProjectMarker = @('shell_scripts_to_lf.py')
    Title         = 'shell_scripts_to_lf'
    Launchers     = @(New-PythonLauncher -Script 'shell_scripts_to_lf.py' -Named)
    Options       = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        @{ Short = 'p'; Long = 'path'; Arg = 'dir'; Help = 'a repo or a dir with repos (named form of the positional)'; Repeat = $true }
        @{ Short = 'n'; Long = 'dry-run'; Help = 'only show what would be converted' }
        @{ Short = 'v'; Long = 'verbose'; Help = 'list the files, and the repos with nothing to do' }
        @{ Short = 'j'; Long = 'jobs'; Arg = 'jobs'; Help = 'repos at a time (6 by default)' }
        @{ Long = 'show-cmd'; Help = 'print the shell commands instead of running them' }
        @{ Long = 'cmd-shell'; Arg = 'shell'; Help = 'the shell --show-cmd prints for' }
    )
    Positional    = @{ Arg = 'dir'; Max = 99 }
    Values        = @{
        dir   = '<dir>'
        jobs  = [ordered]@{ '1' = 'one repo at a time'; '6' = 'the default'; '12' = 'more at a time' }
        shell = [ordered]@{ powershell = 'the default on Windows'; bash = 'Git Bash' }
    }
}

# env/move_env_to_user.ps1: its param() block; -Names offers the names env_vars_setup.txt manages
Register-ScriptCompletion -Source '{my_notes_path}/env/move_env_to_user.ps1' -Values @{
    Path        = '<file>'
    Names       = [ordered]@{
        GITHUB_TOKEN               = 'GitHub: ornfelt, rewow, ...'
        ALT_GITHUB_TOKEN           = 'GitHub: archornf'
        pc_remote_token            = "pc_remote's shared secret"
        pc_remote_ntfy_topic       = "pc_remote's ntfy command topic"
        pc_remote_ntfy_reply_topic = "pc_remote's ntfy reply topic"
        pc_remote_ntfy_tasks_topic = 'the task-claim topic'
        claude_ntfy_topic          = "ClaudeHooks' ntfy topic"
    }
    RegistryKey = [ordered]@{ 'HKCU:\Environment' = 'the user env vars' }
}
