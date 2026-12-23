# The launch scripts of the terminals and editors built here: run-custom-wezterm.ps1 (wez),
# run-custom-wecterm.ps1 (wec), run-rim.ps1 (rim), .wezswitch, .nvcs.
#
#   wez -<Tab>                      the script's own options (read from its param() block)
#   rim --<Tab>                     the script's, then nvim's: what it does not take goes to rim

$TerminalValues = @{ RepoPath = '<dir>'; Config = '<file>'; Cwd = '<dir>' }
Register-ScriptCompletion -Source '{code_root_dir}/dev/rs/wezterm/run-custom-wezterm.ps1' -Values $TerminalValues
Register-ScriptCompletion -Source '{code_root_dir}/dev/c/WecTerm/run-custom-wecterm.ps1' -Values $TerminalValues

$EditorConfigs = { param($ctx) New-CompletionValue 'NONE' 'no config, no plugins'; New-CompletionValue 'NORC' 'no config'; Get-PathValues $ctx.Word }

Register-CustomCompletion @{
    Commands      = @('run-rim')
    ProjectMarker = @('run-rim.ps1')
    RequireRoot   = $true
    Options       = @(
        @{ Name = '--path'; Aliases = @('-path'); Arg = 'dir'; Help = 'the checkout' }
        @{ Name = '--build'; Aliases = @('-build'); Help = 'build first' }
        @{ Name = '--no-pgo'; Aliases = @('-nopgo'); Help = 'a normal release build' }
        @{ Name = '--no-run'; Aliases = @('-norun'); Help = 'build only' }
        @{ Name = '--show-cmd'; Aliases = @('-showcmd'); Help = 'print the commands only' }
        @{ Name = '--rim-help'; Aliases = @('-rimhelp'); Help = 'the help of the script' }
        @{ Name = '--clean'; Help = 'rim: no config, no plugins' }
        @{ Name = '-u'; Arg = 'config'; Help = 'rim: another config' }
        @{ Name = '-d'; Help = 'rim: diff mode' }
        @{ Name = '-R'; Help = 'rim: read only' }
        @{ Name = '-c'; Arg = 'command'; Repeat = $true; Help = 'rim: run a command after loading' }
        @{ Name = '-S'; Arg = 'file'; Repeat = $true; Help = 'rim: source a file' }
        @{ Name = '-p'; Help = 'rim: a tab page per file' }
        @{ Name = '-O'; Help = 'rim: a vertical split per file' }
        @{ Name = '-o'; Help = 'rim: a split per file' }
        @{ Name = '--headless'; Help = 'rim: no UI' }
        @{ Name = '--listen'; Arg = 'address'; Help = 'rim: serve on this address' }
    )
    Positional    = @{ Arg = 'file'; Max = [int]::MaxValue }
    Values        = @{ dir = '<dir>'; file = '<file>'; config = $EditorConfigs; address = [ordered]@{ '127.0.0.1:6666' = 'a TCP port on loopback' } }
}

Register-ScriptCompletion -Name wezswitch -Values @{
    Command = [ordered]@{ status = 'what the taskbar pin runs'; system = 'the installed WezTerm'; fork = 'the WezTerm fork'; wecterm = 'WecTerm'; help = 'the help' }
} -Help @{ Command = 'what the taskbar pin runs' }

# nvcs, the Neovim-like editor in C#: its options mirror {code_root_dir}/dev/cs/my_cs/nvcs/src/nvcs/Cli.cs
$NvcsOptions = @(
    @{ Name = '-u'; Arg = 'config'; Help = 'use this config file' }
    @{ Name = '--clean'; Help = 'no config (-u NONE)' }
    @{ Name = '-c'; Aliases = @('--cmd'); Arg = 'command'; Repeat = $true; Help = 'run a command after loading the first file' }
    @{ Name = '--headless'; Help = 'no UI' }
    @{ Name = '--verbose'; Aliases = @('-V'); Help = 'verbose log' }
    @{ Name = '--version'; Aliases = @('-v'); Help = 'the version' }
    @{ Name = '--help'; Aliases = @('-h'); Help = 'the help' }
)
Register-CustomCompletion @{
    Commands      = @('nvcs')
    ProjectMarker = @(Get-MyScriptMarker 'nvcs')
    RequireRoot   = $true
    PathOnly      = $true
    Options       = $NvcsOptions
    Positional    = @{ Arg = 'file'; Max = [int]::MaxValue }
    Values        = @{ file = '<file>'; config = $EditorConfigs }
}
