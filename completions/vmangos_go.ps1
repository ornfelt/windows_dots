# vmangos-go ({code_root_dir}/dev/go/vmangos-go), the Go port of vmangos: go build / run in the checkout
# and the exes in bin\:
#
#   go build -tags <Tab> -o bin/ ./cmd/...       the build tags of internal/buildopt: the client builds
#                                                (client_build_1_8_4, ...) and the CMake options
#   go build <Tab>                               ./cmd/... and the programs in cmd/
#   go run ./cmd/VMapExtractor -<Tab>            that program's args
#   .\bin\mangosd.exe -c <Tab>
#   .\bin\MoveMapGenerator.exe <Tab>             the maps of a 1.12 client
#
# The programs take the C++'s args. The C++ servers and the other ports have exes of the same names, so
# all of it completes only inside this project (or with a path into it on the line). -s takes run /
# install / uninstall here, run / stop on Linux (vmangos.zsh has every port of vmangos).

Import-CustomCompletionFile 'mangos_classic_go'   # its tags, programs and packages; $mangosClassicCsMaps

$vmangosGoMarkers = @('cmd/MoveMapGenerator/main.go', 'internal/scripts/script_loader.go')

# the two servers (internal/shared/argparser)
$vmangosGoServers = foreach ($server in 'mangosd', 'realmd') {
    @{
        Name = $server
        Options = @(
            @{ Short = 'c'; Long = 'config'; Arg = 'conf'; Help = "the configuration file (default $server.conf)" }
            @{ Short = 's'; Arg = 'service'; Help = 'the service command' }
            @{ Short = 'h'; Long = 'help'; Help = 'print the usage' }
            @{ Short = 'v'; Long = 'version'; Help = 'print the version and exit' }
        )
        Values = @{
            conf    = '<file>'
            service = [ordered]@{ run = 'run as a service'; install = 'install the service'; uninstall = 'remove the service' }
        }
    }
}
Remove-Variable server

$vmangosGoSilent = @{ Name = '--silent'; Help = 'no questions and no closing message' }

$vmangosGoTools = @(
    @{
        Name = 'MapExtractor'
        Options = @(
            @{ Name = '-i'; Arg = 'dir'; Help = 'the client dir (default the cwd)' }
            @{ Name = '-o'; Arg = 'dir'; Help = 'the output dir (default the cwd)' }
            @{ Name = '-e'; Arg = 'what'; Help = 'what to extract, a sum of 1 maps, 2 dbc, 4 cameras' }
            @{ Name = '-f'; Arg = 'ints'; Help = 'store heights as integers' }
            @{ Name = '-h'; Arg = 'limit'; Help = 'limit the minimum height' }
            $vmangosGoSilent
        )
        Values = @{
            dir   = '<dir>'
            what  = [ordered]@{
                '7' = 'all (the default)'; '1' = 'maps'; '2' = 'dbc'; '4' = 'cameras'
                '3' = 'maps and dbc'; '5' = 'maps and cameras'; '6' = 'dbc and cameras'
            }
            ints  = [ordered]@{ '1' = 'smaller maps, some accuracy lost'; '0' = 'floats (the default)' }
            limit = [ordered]@{ '1' = 'smaller maps (the default)'; '0' = 'no limit' }
        }
    }
    @{
        Name = 'VMapExtractor'
        Options = @(
            @{ Name = '-s'; Help = 'small size, ~500MB less vmap data' }
            @{ Name = '-l'; Help = 'large size, ~500MB more vmap data (the default)' }
            @{ Name = '-d'; Arg = 'dir'; Help = 'the client Data dir' }
            $vmangosGoSilent
            @{ Name = '-?'; Help = 'print the usage' }
        )
        Values = @{ dir = '<dir>' }
    }
    @{
        Name = 'VMapAssembler'
        Options = @($vmangosGoSilent)
        Values = @{ dir = '<dir>' }
        Positional = @{ Arg = 'dir'; Max = 2 }   # the raw data dir (Buildings), the vmap dest dir
    }
    @{
        Name = 'MoveMapGenerator'
        Options = @(
            @{ Name = '--tile'; Arg = 'tile'; Help = 'build only this tile of the map given, x,y from 0,0 to 63,63' }
            @{ Name = '--threads'; Arg = 'threads'; Help = 'the number of tiles built at once (default every core)' }
            @{ Name = '--skipLiquid'; Help = 'leave the liquids out' }
            @{ Name = '--skipContinents'; Help = 'skip the maps 0 and 1' }
            @{ Name = '--skipJunkMaps'; Help = 'skip the unused and test maps' }
            @{ Name = '--skipBattlegrounds'; Help = 'skip the battlegrounds' }
            @{ Name = '--debug'; Help = 'write debug files for RecastDemo into meshes' }
            @{ Name = '--quick'; Help = 'keep the positions under the map, much faster' }
            $vmangosGoSilent
            @{ Name = '--onlyGO'; Help = 'build the transport models only' }
            @{ Name = '--offMeshInput'; Arg = 'file'; Help = 'the off mesh connections file (default offmesh.txt)' }
            @{ Name = '--configInputPath'; Arg = 'file'; Help = 'the json configuration file (default config.json)' }
            @{ Name = '-?'; Aliases = @('-h'); Help = 'print the usage' }
        )
        Values = @{
            map     = $mangosClassicCsMaps
            file    = '<file>'
            threads = [ordered]@{ '1' = 'one tile at a time'; '2' = 'two tiles'; '4' = 'four tiles'; '8' = 'eight tiles'; '16' = 'sixteen tiles' }
        }
        Positional = @{ Arg = 'map'; Max = 1 }   # the map id (default every map)
    }
)

$vmangosGoApps = @($vmangosGoServers) + $vmangosGoTools

# go run's program is its package word: that one's args
$vmangosGoLoad = {
    param($spec, $ctx)
    $app = @{ Options = @(); Values = @{} }
    foreach ($word in $ctx.Words) {
        if ($word -notmatch '(?:^|[\\/])cmd[\\/](\w+)[\\/]?$') { continue }
        $name = $Matches[1]
        $known = $vmangosGoApps | Where-Object { $_.Name -eq $name }
        if ($known) { $app = @{ Options = $known.Options; Values = $known.Values; Positional = $known.Positional } }
        break
    }
    Set-CustomCompletionLoaded $spec $app
}

# go run / build (_runners.ps1) with this repo's tags and programs
$vmangosGoLaunchers = foreach ($launcher in New-GoLaunchers) {
    $launcher.Values = $launcher.Values.Clone()
    $launcher.Values.tags = $mangosClassicGoTags
    $launcher.Values.package = if ($launcher.Verb -eq 'build') { $mangosClassicGoPackages } else { $mangosClassicGoPrograms }
    $launcher
}

foreach ($app in $vmangosGoApps) {
    Register-CustomCompletion @{
        Title         = $app.Name
        Commands      = @($app.Name)
        ProjectMarker = $vmangosGoMarkers
        RequireRoot   = $true
        Options       = $app.Options
        Values        = $app.Values
        Positional    = $app.Positional
    }
}
Remove-Variable app

Register-CustomCompletion @{
    Title         = 'vmangos-go'
    Commands      = @()
    ProjectMarker = $vmangosGoMarkers
    RequireRoot   = $true
    Options       = @()
    Values        = @{}
    Load          = $vmangosGoLoad
    Launchers     = @($vmangosGoLaunchers)
}
