# nvim_start_bench.ps1 ({my_notes_path}/scripts/vim): how long nvim takes from the command to the
# first drawn screen. Windows only (no .sh), so there is no .zsh twin. The shape is described in
# _lib.ps1; the options mirror the script's param block.
#
#   .\nvim_start_bench.ps1 -Variants <Tab>    one variant; more by hand, with commas
#   .\nvim_start_bench.ps1 <Tab>              the file the -file variants open

Register-CustomCompletion @{
    Commands      = @('nvim_start_bench')
    ProjectMarker = @('nvim_start_bench.ps1', 'nvim_start_bench.lua')
    Title         = 'nvim_start_bench'
    Options       = @(
        @{ Name = '-Variants'; Arg = 'variant'; Help = 'what to measure, comma separated: <target>[-off][-clean][-file|-headless]' }
        @{ Name = '-Runs'; Arg = 'runs'; Help = 'measured runs per variant (one more is thrown away)' }
        @{ Name = '-HoldMs'; Arg = 'ms'; Help = 'how long a drawn screen stays' }
        @{ Name = '-File'; Arg = 'file'; Help = 'the file to open (named form of the positional)' }
        @{ Name = '-OutDir'; Arg = 'dir'; Help = 'where the results go (default: a new dir in TEMP)' }
        @{ Name = '-ShowCmd'; Help = 'print the commands that measure one start by hand' }
        @{ Name = '-Help'; Help = 'the help' }
    )
    Positional    = @{ Arg = 'file'; Max = 1; ExcludedBy = @('-File') }
    Values        = @{
        variant = [ordered]@{
            'vim'           = 'what vim is in the profile now: a server, the fork or nvim'
            'vim-file'      = 'the same with a file'
            'server'        = 'a warm server from the pool'
            'server-file'   = 'the same with a file'
            'fork'          = 'the fork'
            'fork-file'     = 'the fork with a file'
            'fork-off'      = 'the fork with NVIM_FAST_START=0'
            'fork-off-file' = 'the same with a file'
            'fork-clean'    = 'the fork without a config: the floor'
            'fork-headless' = "the fork's own --startuptime, no terminal"
            'nvim'          = 'the installed nvim'
            'nvim-file'     = 'the installed nvim with a file'
            'nvim-clean'    = 'the installed nvim without a config'
            'nvim-headless' = "the installed nvim's own --startuptime"
        }
        runs    = [ordered]@{ '10' = 'the default'; '20' = 'a closer look'; '3' = 'a quick try' }
        ms      = [ordered]@{ '100' = 'the default'; '1000' = 'to look at it or record it' }
        file    = '<file>'
        dir     = '<dir>'
    }
}
