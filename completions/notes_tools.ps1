# Single tools of {my_notes_path}/scripts. For now only vim/md_commit_check.py and
# md_commit_stamp.py: the commit stamp at the top of the nvim config's notes
# (scripts/vim/nvim_mds), one note per lua file of {ps_profile_path}/nvim. The .zsh twin
# (notes_tools.zsh) covers more tools of scripts/; the completions-sweep adds them here.
# The shape is described in _lib.ps1; the options mirror the scripts' argparse (every switch
# has a --no- twin).
#
#   python md_commit_check.py <Tab>                  the options (the positional: the nvim dir)
#   python md_commit_check.py --file <Tab>           the lua files of {ps_profile_path}/nvim
#   python md_commit_check.py --rev <Tab>            the recent commits of the nvim config (frozen notes)
#   python "$env:my_notes_path\scripts\vim\md_commit_stamp.py" --file <Tab>   from any dir
#
# The launchers are -Named: python's own completion stays for the other scripts of scripts/vim.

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

# The scripts' default source: {ps_profile_path}/nvim or else the windows_dots clone under {code_root_dir}
function Get-MdCommitNvimDir {
    if ($env:ps_profile_path) { Join-Path $env:ps_profile_path 'nvim' } else { Join-Path $env:code_root_dir 'dev/x/windows_dots/nvim' }
}

# --file: the lua files of the scripts' default source, relative to it
function Get-MdCommitLuaFiles {
    $nvim = Get-MdCommitNvimDir
    if (-not (Test-Path -LiteralPath $nvim)) { return }
    $dirs = @($nvim) + @(Get-ChildItem -LiteralPath $nvim -Directory -Recurse | ForEach-Object FullName)
    Get-CustomCompletionCached "md_commit|lua|$nvim" $dirs {
        $root = (Get-Item -LiteralPath $nvim).FullName
        Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.lua' | ForEach-Object {
            $relative = $_.FullName.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/'
            New-CompletionValue $relative 'a lua file of the nvim config'
        }
    }
}

# --rev: the last commits of the nvim config, newest first, with date and subject
function Get-MdCommitRevs {
    $nvim = Get-MdCommitNvimDir
    if (-not (Test-Path -LiteralPath $nvim)) { return }
    git -C $nvim log -n 30 --format='%h%x09%ad %s' --date=short -- . 2>$null | ForEach-Object {
        $sha, $subject = $_ -split "`t", 2
        New-CompletionValue $sha $subject
    }
}

function New-MdCommitOptions {
    param([string[]]$Switches)
    $options = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        @{ Long = 'nvim-dir'; Arg = 'dir'; Help = 'the nvim config (named form of the positional)' }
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

$mdCommitValues = @{
    dir = '<dir>'
    lua = { param($ctx) Get-MdCommitLuaFiles }
    rev = { param($ctx) Get-MdCommitRevs }
}

foreach ($mdCommitName in 'md_commit_check', 'md_commit_stamp') {
    $mdCommitSwitchList = if ($mdCommitName -eq 'md_commit_check') { $mdCommitSwitches + $mdCommitCheckSwitches } else { $mdCommitSwitches }
    Register-CustomCompletion @{
        Commands      = @($mdCommitName)
        ProjectMarker = @('md_commit_check.py', 'md_commit_stamp.py')
        Title         = $mdCommitName
        Launchers     = @(New-PythonLauncher -Script "$mdCommitName.py" -Named)
        Options       = @(New-MdCommitOptions $mdCommitSwitchList)
        Positional    = @{ Arg = 'dir'; Max = 1; ExcludedBy = @('nvim-dir') }
        Values        = $mdCommitValues
    }
}
