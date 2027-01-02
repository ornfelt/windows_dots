# Single tools of {my_notes_path}/scripts. For now env/shell_scripts_to_lf.py (Windows only, so
# not in the .zsh twin: LF line endings for the checked out shell scripts), env/move_env_to_user.ps1
# in {my_notes_path}/env (Windows only too: env.ps1's secrets into user env vars), vim/md_commit_check.py and
# md_commit_stamp.py: the commit stamp at the top of the nvim config's notes
# (scripts/vim/nvim_mds), one note per lua file of {ps_profile_path}/nvim, and their wrappers
# wes/wezterm_md_check.py and wezterm_md_stamp.py: the same for the wezterm config
# (scripts/wes/wezterm_mds, {ps_profile_path}/wezterm). The .zsh twin
# (notes_tools.zsh) covers more tools of scripts/; the completions-sweep adds them here.
# vim/test_nvim_branch.py: builds and tests a branch of the neovim checkout for a PR.
# disk/disk_cleanup.py: what can be deleted to free disk space, and why.
# {my_notes_path}/env/android/debug_keystore.py: the same Android debug key on every PC, and its test.
# The shape is described in _lib.ps1; the options mirror the scripts' argparse (every switch
# has a --no- twin).
#
#   python md_commit_check.py <Tab>                  the options (the positional: the nvim dir)
#   python md_commit_check.py --file <Tab>           the lua files of {ps_profile_path}/nvim
#   python md_commit_check.py --rev <Tab>            the recent commits of the nvim config (frozen notes)
#   python "$env:my_notes_path\scripts\vim\md_commit_stamp.py" --file <Tab>   from any dir
#   python wezterm_md_check.py --file <Tab>         the lua files of {ps_profile_path}/wezterm
#   python test_nvim_branch.py <Tab>                the branches of the neovim checkout, then its spec files
#   python test_nvim_branch.py --old <Tab>          Vim's own tests in the checkout
#   python shell_scripts_to_lf.py -<Tab>            the options (the positional: repos or dirs of them)
#   python disk_cleanup.py --cmds <Tab>             the groups whose delete commands it prints
#   python debug_keystore.py <Tab>                  status / save / install, then the keystore file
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

# The neovim checkout test_nvim_branch.py tests when it gets no --repo
function Get-NvimCheckout { Join-Path $env:code_root_dir 'dev/c/neovim' }

# The checkout's own branches, newest first, with their last commit
function Get-NvimCheckoutBranches {
    $repo = Get-NvimCheckout
    if (-not (Test-Path -LiteralPath "$repo/.git")) { return }
    Get-CustomCompletionCached "nvim_branch|heads|$repo" @("$repo/.git/refs/heads", "$repo/.git/packed-refs", "$repo/.git/logs/HEAD") {
        git -C $repo for-each-ref --sort=-committerdate '--format=%(refname:short)|%(contents:subject)' refs/heads | ForEach-Object {
            $name, $subject = $_ -split '\|', 2
            New-CompletionValue $name $subject
        }
    }
}

# The test files below a dir of the checkout, relative to -RelativeTo
function Get-NvimCheckoutTests {
    param([string]$Dir, [string]$Filter, [string]$RelativeTo, [string]$Help)
    $repo = Get-NvimCheckout
    $path = Join-Path $repo $Dir
    if (-not (Test-Path -LiteralPath $path)) { return }
    $dirs = @($path) + @(Get-ChildItem -LiteralPath $path -Directory | ForEach-Object FullName)
    Get-CustomCompletionCached "nvim_branch|tests|$path" $dirs {
        $root = (Get-Item -LiteralPath (Join-Path $repo $RelativeTo)).FullName
        Get-ChildItem -LiteralPath $path -Recurse -File -Filter $Filter | ForEach-Object {
            New-CompletionValue ($_.FullName.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/') $Help
        }
    }
}

Register-CustomCompletion @{
    Commands      = @('test_nvim_branch')
    ProjectMarker = @('test_nvim_branch.py')
    Title         = 'test_nvim_branch'
    Launchers     = @(New-PythonLauncher -Script 'test_nvim_branch.py' -Named)
    Options       = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        @{ Long = 'branch'; Arg = 'branch'; Help = 'the branch or commit (named form of the first positional)' }
        @{ Long = 'repo'; Arg = 'dir'; Help = 'another neovim checkout' }
        @{ Long = 'base'; Arg = 'base'; Help = 'what the branch is based on' }
        @{ Long = 'old'; Arg = 'old'; Help = "one of Vim's own tests, run with the fix"; Repeat = $true }
        @{ Long = 'filter'; Arg = 'pattern'; Help = 'only the tests whose name matches this Lua pattern' }
        @{ Long = 'no-base'; Help = 'skip the run without the fix' }
        @{ Long = 'no-lint'; Help = 'skip the linters' }
        @{ Long = 'stylua'; Arg = 'file'; Help = 'the stylua to check the Lua files with' }
        @{ Long = 'work-dir'; Arg = 'dir'; Help = 'where the clone and its build are kept' }
        @{ Long = 'jobs'; Arg = 'jobs'; Help = 'parallel build jobs' }
        @{ Long = 'show-cmd'; Help = 'print the shell commands instead of running them' }
        @{ Long = 'cmd-shell'; Arg = 'shell'; Help = 'the shell --show-cmd prints for' }
    )
    Positional    = @(
        @{ Arg = 'branch'; Max = 1; ExcludedBy = @('branch') }
        @{ Arg = 'spec'; Max = 99 }
    )
    Values        = @{
        branch = { param($ctx) Get-NvimCheckoutBranches }
        spec   = { param($ctx) Get-NvimCheckoutTests 'test/functional' '*_spec.lua' '.' 'a functional spec file' }
        old    = { param($ctx) Get-NvimCheckoutTests 'test/old/testdir' 'test_*.vim' 'test/old/testdir' "one of Vim's tests" }
        base   = [ordered]@{ 'upstream/master' = 'neovim master'; 'upstream/release-0.13' = 'the 0.13 branch'; 'origin/master' = 'the fork' }
        dir    = '<dir>'
        file   = '<file>'
        jobs   = [ordered]@{ '4' = 'leaves room for other work'; '8' = 'more at a time'; '12' = 'a whole 12-thread PC' }
        shell  = [ordered]@{ powershell = 'Windows'; bash = 'Linux, Git Bash' }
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

Register-CustomCompletion @{
    Commands      = @('disk_cleanup')
    ProjectMarker = @('disk_cleanup.py')
    Title         = 'disk_cleanup'
    Launchers     = @(New-PythonLauncher -Script 'disk_cleanup.py' -Named)
    Options       = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        @{ Long = 'path'; Arg = 'dir'; Help = 'where to look for build dirs (named form of the positional)'; Repeat = $true }
        @{ Long = 'only'; Arg = 'parts'; Help = 'only these parts, comma separated' }
        @{ Long = 'min-size'; Arg = 'mb'; Help = 'leave out smaller dirs' }
        @{ Long = 'stale-days'; Arg = 'days'; Help = 'a build is old from this age, with --stale-commits' }
        @{ Long = 'stale-commits'; Arg = 'commits'; Help = '... and this many commits since' }
        @{ Long = 'old-days'; Arg = 'days'; Help = 'old from this age with any commit since' }
        @{ Long = 'big'; Arg = 'count'; Help = 'also the biggest other dirs in the home dir' }
        @{ Long = 'cmds'; Arg = 'groups'; Help = 'print the delete commands of these groups instead' }
        @{ Long = 'json'; Help = 'print every row as json' }
        @{ Long = 'show-cmd'; Help = 'print shell commands for the raw sizes only' }
    )
    Positional    = @{ Arg = 'dir'; Max = 99 }
    Values        = @{
        dir     = '<dir>'
        parts   = [ordered]@{ caches = 'the known caches'; builds = 'build, log and capture dirs'; clones = 'second clones of a repo' }
        groups  = [ordered]@{ recommended = 'safe to delete'; 'recommended,more' = 'also what costs a rebuild or a download'; look = 'what to check first' }
        mb      = [ordered]@{ '20' = 'small ones too'; '100' = 'the default'; '500' = 'only the big ones'; '1000' = 'from about 1 GB' }
        days    = [ordered]@{ '7' = 'a week'; '14' = 'two weeks'; '30' = 'a month'; '45' = 'six weeks'; '90' = 'three months' }
        commits = [ordered]@{ '10' = 'stricter'; '20' = 'the default'; '50' = 'only what is far behind' }
        count   = [ordered]@{ '10' = 'the biggest few'; '20' = 'some more'; '40' = 'a long list' }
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

# env/android/debug_keystore.py and its test: the options are read from the scripts
Register-ScriptCompletion -Source '{my_notes_path}/env/android/debug_keystore.py' -Values @{
    action   = [ordered]@{ status = 'compare this PC''s key with the shared one'; save = 'this PC -> my_notes, while it is missing there'; install = 'my_notes -> this PC, the old key kept next to it' }
    keystore = '<file>'
}
Register-ScriptCompletion -Source '{my_notes_path}/env/android/test_debug_keystore.py'
