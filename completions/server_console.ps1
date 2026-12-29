# server_console.py of {my_notes_path}/scripts/wow/server_console: starts, watches, commands and
# cleanly stops a wow server from a script. The shape is described in _lib.ps1; the options mirror
# the script's argparse, the targets are read from its TARGETS table. Differs from the .zsh twin:
# stop --break is Ctrl+Break on Windows and SIGTERM on Linux, start --show-cmd prints a PowerShell
# or a bash command.
#
#   python server_console.py <Tab>                      the actions
#   python server_console.py start <Tab>                the servers
#   python server_console.py watch <Tab>                the servers, and running: any server on the ports
#   python server_console.py cmd trinitycore-rs <Tab>   typical console commands
#   python "$env:my_notes_path\scripts\wow\server_console\server_console.py" stop <Tab>   from any dir

$serverConsoleScript = 'server_console.py'
$serverConsoleTargets = {
    param($ctx)
    $dir = if ($ctx.Root) { $ctx.Root } else { Join-Path $env:my_notes_path 'scripts/wow/server_console' }
    Get-PyTable (Join-Path $dir 'server_console.py') 'TARGETS'
}

$serverConsoleAnyTarget = { param($ctx) @(& $serverConsoleTargets $ctx) + 'running' }

$serverConsoleTarget = @{ Arg = 'target'; Max = 1 }
$serverConsoleAny = @{ Arg = 'any_target'; Max = 1 }
$serverConsoleOnly = @{ Long = 'only'; Arg = 'role'; Help = 'only this one of the two servers' }

Register-CustomCompletion @{
    Title         = 'server_console'
    Commands      = @('server_console')
    ProjectMarker = @($serverConsoleScript)
    Launchers     = @(New-PythonLauncher -Script $serverConsoleScript -Named)
    Options       = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
    )
    Subcommands   = [ordered]@{
        start  = @{
            Help = 'start the servers and wait until they are ready'; Positional = $serverConsoleTarget
            Options = @(
                $serverConsoleOnly
                @{ Long = 'timeout'; Arg = 'timeout'; Help = 'seconds to wait for it' }
                @{ Long = 'show-cmd'; Help = 'print the equivalent PowerShell command instead' }
            )
        }
        stop   = @{
            Help = 'Ctrl+C and wait until they are gone'; Positional = $serverConsoleTarget
            Options = @($serverConsoleOnly, @{ Long = 'break'; Help = 'Ctrl+Break instead of Ctrl+C (a server that ignores Ctrl+C)' })
        }
        status = @{ Help = 'process, update time diff and log errors'; Positional = $serverConsoleAny; Options = @($serverConsoleOnly) }
        cmd    = @{
            Help = 'type a command into the world server''s console'
            Positional = @($serverConsoleAny, @{ Arg = 'command'; Max = 1 })
            Options = @(@{ Long = 'wait'; Arg = 'seconds'; Help = 'seconds to wait for the answer' })
        }
        screen = @{
            Help = 'print the end of a console'; Positional = $serverConsoleAny
            Options = @($serverConsoleOnly, @{ Long = 'lines'; Arg = 'lines'; Help = 'how many lines' })
        }
        watch  = @{
            Help = 'sample the update time diff, the cpu and the memory'; Positional = $serverConsoleAny
            Options = @(
                @{ Long = 'interval'; Arg = 'seconds'; Help = 'seconds between two samples' }
                @{ Long = 'count'; Arg = 'count'; Help = 'how many samples' }
                @{ Long = 'until-exit'; Arg = 'pid'; Help = 'sample until this process ends instead' }
            )
        }
    }
    Values        = @{
        target  = $serverConsoleTargets
        any_target = $serverConsoleAnyTarget
        role    = [ordered]@{ world = 'the world server'; auth = 'the auth server' }
        timeout = [ordered]@{ '60' = ''; '300' = 'a slow start'; '900' = 'a debug build' }
        command = [ordered]@{
            'server info' = 'version, players, uptime, update time diff'; 'account onlinelist' = 'who is online'
            'saveall' = 'save every player'; 'server debug' = 'the build and its settings'
        }
        seconds = [ordered]@{ '1.5' = ''; '3' = ''; '5' = ''; '10' = '' }
        lines   = [ordered]@{ '30' = ''; '100' = ''; '200' = '' }
        count   = [ordered]@{ '6' = ''; '12' = ''; '60' = '' }
        pid     = '<pid>'
    }
}
