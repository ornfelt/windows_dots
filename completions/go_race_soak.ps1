# go_race_soak.py of {my_notes_path}/scripts/wow/server_console: runs a Go server port with Go's race
# detector and lists the data races. The shape is described in _lib.ps1; the options mirror the
# script's argparse. The same options as the .zsh twin; --memory has no effect on Windows.
#
#   python go_race_soak.py <Tab>                          the Go ports with a world server
#   python go_race_soak.py mangos-tbc-go --minutes <Tab>

$goRaceSoakScript = 'go_race_soak.py'

Register-CustomCompletion @{
    Title         = 'go_race_soak'
    Commands      = @('go_race_soak')
    ProjectMarker = @($goRaceSoakScript)
    Launchers     = @(New-PythonLauncher -Script $goRaceSoakScript -Named)
    Positional    = @{ Arg = 'port'; Max = 1 }
    Options       = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        @{ Long = 'minutes'; Arg = 'minutes'; Help = 'how long after the start (0 = only build)' }
        @{ Long = 'memory'; Arg = 'memory'; Help = 'the memory limit on Linux' }
        @{ Long = 'tags'; Arg = 'tags'; Help = 'the build tags' }
        @{ Long = 'no-build'; Help = 'run the exe of the last time' }
        @{ Long = 'show-cmd'; Help = 'print the equivalent PowerShell commands instead' }
    )
    Values        = @{
        port    = {
            param($ctx)
            Get-ChildItem (Join-Path $env:code_root_dir 'dev/go') -Directory |
                Where-Object { Test-Path (Join-Path $_.FullName 'cmd/mangosd') } | ForEach-Object Name
        }
        minutes = [ordered]@{ '0' = 'only build'; '5' = ''; '15' = '' }
        memory  = [ordered]@{ '7G' = ''; '8G' = ''; '9G' = '' }
        tags    = [ordered]@{ 'enable_playerbots' = 'the bots' }
    }
}
