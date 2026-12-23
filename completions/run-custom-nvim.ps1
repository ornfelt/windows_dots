# run-custom-nvim.ps1: builds, installs and starts my nvim fork ({code_root_dir}/dev/c/neovim, its
# master). The .zsh twin completes run-custom-nvim.sh, which does not install it; the options are the
# same ones. The shape is described in _lib.ps1; the options mirror the script's param block.
#
#   .\run-custom-nvim.ps1 <Tab>         files for nvim (or, first, the neovim checkout to build)
#   .\run-custom-nvim.ps1 -<Tab>        the options

Register-CustomCompletion @{
    Commands      = @('run-custom-nvim')
    ProjectDir    = 'dev/c/neovim'
    ProjectMarker = @('run-custom-nvim.ps1', 'cmake.deps')
    Title         = 'run-custom-nvim'
    Options       = @(
        @{ Name = '-Build'; Help = 'build the dependencies (when needed) and nvim, and install it' }
        @{ Name = '-Deps'; Help = 'with -Build: build the dependencies again' }
        @{ Name = '-NoRun'; Help = 'build only, do not start nvim afterwards' }
        @{ Name = '-Path'; Arg = 'dir'; Help = 'the neovim checkout to build (named form of the first argument)' }
        @{ Name = '-ShowCmd'; Help = 'print the commands instead of running them' }
        @{ Name = '-Help'; Help = 'the help' }
    )
    Positional    = @{ Arg = 'file'; Max = 99 }
    Values        = @{ dir = '<dir>'; file = '<file>' }
}
