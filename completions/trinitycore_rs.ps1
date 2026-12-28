# trinitycore-rs ({code_root_dir}/dev/rs/trinitycore-rs), the Rust port of TrinityCore 3.3.5 with
# NPCBots: a cargo workspace. Its servers and tools have common names (the C++ builds and the other
# ports have an authserver too), so they complete only inside its tree (the typed exe or the cwd;
# RequireRoot):
#
#   .\target\release\authserver.exe -c <Tab>
#   .\target\release\worldserver.exe -c <Tab>
#   .\target\release\mapextractor.exe -e <Tab>
#   .\target\release\vmap4assembler.exe <Tab>
#   .\target\release\mmaps_generator.exe --skipLiquid <Tab>
#   cargo run --release -p <Tab>              the workspace's packages
#   cargo build -p authserver --features <Tab>   the features of the package on the line (else worldserver's)
#   cargo run -p authserver -- --<Tab>
#
# -s / --service exists on Windows only (trinitycore_rs.zsh has no such option). The server args are
# in _trinitycore.ps1. After cargo run's -- the args are always the servers' ones (the engine does not
# look at -p); trinitycore_rs.zsh has the tools' there too. copy_runtime_data.ps1 completes the
# workspace's copy_runtime_data.py.

# The workspace's packages: the name in each crates/* and tools/* Cargo.toml
$trinityCoreRsPackages = {
    param($ctx)
    if (-not $ctx.Root) { return }
    $dirs = @('crates', 'tools' | ForEach-Object { Join-Path $ctx.Root $_ } | Where-Object { Test-Path -LiteralPath $_ })
    Get-CustomCompletionCached "trinitycore-rs-packages|$($ctx.Root)" $dirs {
        foreach ($toml in Get-ChildItem -Path ($dirs | ForEach-Object { Join-Path $_ '*/Cargo.toml' })) {
            $name = [IO.File]::ReadLines($toml.FullName) | Where-Object { $_ -match '^name\s*=\s*"' } | Select-Object -First 1
            if ($name -match '"([^"]+)"') { New-CompletionValue $Matches[1] "$($toml.Directory.Parent.Name)/$($toml.Directory.Name)" }
        }
    }
}

# The workspace's root has no [features], the servers have
$trinityCoreRsFeatures = {
    param($ctx)
    if (-not $ctx.Root) { return }
    $package = if ("$($ctx.Words)" -match '\bauthserver\b') { 'authserver' } else { 'worldserver' }
    Get-CommaListValues $ctx.Word @(& $CargoFeatureNames @{ Root = Join-Path $ctx.Root "crates/$package" })
}

$trinityCoreRsCargo = @(New-CargoLaunchers)
foreach ($launcher in $trinityCoreRsCargo) {
    $launcher.Options = @($launcher.Options) + @{ Short = 'p'; Long = 'package'; Arg = 'package'; Help = 'the package (the servers: authserver, worldserver)' }
    $launcher.Values = $launcher.Values.Clone()
    $launcher.Values.package = $trinityCoreRsPackages
    $launcher.Values.features = $trinityCoreRsFeatures
    $launcher.Values.bin = [ordered]@{
        authserver = 'the auth server'; worldserver = 'the world server'
        mapextractor = 'maps, dbc and cameras from the client'; vmap4extractor = 'the raw vmap data from the client'
        vmap4assembler = 'vmaps from the raw vmap data'; mmaps_generator = 'mmaps from the maps and vmaps'
    }
}
# the aliases of .cargo/config.toml: worldserver with fixed features
$trinityCoreRsBuild = $trinityCoreRsCargo | Where-Object { $_.Verb -eq 'build' }
foreach ($verb in 'build-nobots', 'check-nobots', 'build-upstream', 'run-nobots') {
    $launcher = $trinityCoreRsBuild.Clone()
    $launcher.Verb = $verb
    if ($verb -eq 'run-nobots') { $launcher.Split = '--' }
    $trinityCoreRsCargo += $launcher
}

$trinityCoreRsMarkers = @('crates/authserver/Cargo.toml', 'crates/shared/src/realm/client_build_info.rs')

Register-CustomCompletion @{
    Title         = 'authserver (trinitycore-rs)'
    Commands      = @('authserver')
    ProjectDir    = 'dev/rs/trinitycore-rs'
    ProjectMarker = $trinityCoreRsMarkers
    RequireRoot   = $true
    Options       = $TrinityCoreServerOptions
    Values        = $TrinityCoreServerValues
    Launchers     = $trinityCoreRsCargo
}
Remove-Variable launcher, verb

Register-CustomCompletion @{
    Title         = 'worldserver (trinitycore-rs)'
    Commands      = @('worldserver')
    ProjectMarker = $trinityCoreRsMarkers
    RequireRoot   = $true
    Options       = $TrinityCoreWorldServerOptions
    Values        = $TrinityCoreServerValues
}

Register-CustomCompletion @{
    Title         = 'mapextractor (trinitycore-rs)'
    Commands      = @('mapextractor')
    ProjectMarker = $trinityCoreRsMarkers
    RequireRoot   = $true
    Options       = @(
        @{ Short = 'i'; Arg = 'dir'; Help = 'the client dir (default the cwd)' }
        @{ Short = 'o'; Arg = 'dir'; Help = 'the output dir (default the cwd)' }
        @{ Short = 'e'; Arg = 'what'; Help = 'what to extract, a sum of 1 maps, 2 dbc, 4 cameras' }
        @{ Short = 'f'; Arg = 'ints'; Help = 'store heights as integers' }
        @{ Short = 'h'; Help = 'print the usage' }
    )
    Values        = @{
        dir  = '<dir>'
        what = [ordered]@{
            '7' = 'all (the default)'; '1' = 'maps'; '2' = 'dbc'; '4' = 'cameras'
            '3' = 'maps and dbc'; '5' = 'maps and cameras'; '6' = 'dbc and cameras'
        }
        ints = [ordered]@{ '1' = 'smaller maps, some accuracy lost (the default)'; '0' = 'floats' }
    }
}

Register-CustomCompletion @{
    Title         = 'vmap4assembler (trinitycore-rs)'
    Commands      = @('vmap4assembler')
    ProjectMarker = $trinityCoreRsMarkers
    RequireRoot   = $true
    Options       = @()
    Values        = @{ dir = '<dir>' }
    Positional    = @{ Arg = 'dir'; Max = 2 }   # the raw data dir (Buildings), the vmap dest dir (vmaps)
}

Register-CustomCompletion @{
    Title         = 'vmap4extractor (trinitycore-rs)'
    Commands      = @('vmap4extractor')
    ProjectMarker = $trinityCoreRsMarkers
    RequireRoot   = $true
    Options       = @(
        @{ Name = '-s'; Help = 'small size, ~500MB less vmap data (the default)' }
        @{ Name = '-l'; Help = 'large size, ~500MB more vmap data' }
        @{ Name = '-d'; Arg = 'dir'; Help = 'the client Data dir' }
        @{ Name = '-?'; Help = 'print the usage' }
    )
    Values        = @{ dir = '<dir>' }
}

# _wow.ps1's maps are the TBC ones
$trinityCoreRsMaps = [ordered]@{ '571' = 'Northrend' }
foreach ($id in $WowMapIds.Keys) { $trinityCoreRsMaps[[string]$id] = $WowMapIds[[string]$id] }
$trinityCoreRsMaps += [ordered]@{
    '607' = 'Strand of the Ancients'; '628' = 'Isle of Conquest'; '617' = 'Dalaran Arena'; '618' = 'The Ring of Valor'
    '533' = 'Naxxramas'; '603' = 'Ulduar'; '615' = 'The Obsidian Sanctum'; '616' = 'The Eye of Eternity'
    '624' = 'Vault of Archavon'; '631' = 'Icecrown Citadel'; '649' = 'Trial of the Crusader'; '724' = 'The Ruby Sanctum'
}
Remove-Variable id

# every true / false option takes the word
Register-CustomCompletion @{
    Title         = 'mmaps_generator (trinitycore-rs)'
    Commands      = @('mmaps_generator')
    ProjectMarker = $trinityCoreRsMarkers
    RequireRoot   = $true
    Options       = @(
        @{ Name = '--maxAngle'; Arg = 'degrees'; Help = 'the steepest walkable slope, 0 to 90 degrees (default 55)' }
        @{ Name = '--maxAngleNotSteep'; Arg = 'degrees'; Help = 'the steepest slope that is not steep, 0 to 90 degrees (default 55)' }
        @{ Name = '--threads'; Arg = 'threads'; Help = 'the number of tiles built at once (default the CPU cores)' }
        @{ Name = '--file'; Arg = 'file'; Help = 'build the tile of this mesh file' }
        @{ Name = '--tile'; Arg = 'tile'; Help = 'build only this tile of the map given, x,y from 0,0 to 63,63' }
        @{ Name = '--skipLiquid'; Arg = 'bool'; Help = 'leave the liquids out (default false)' }
        @{ Name = '--skipContinents'; Arg = 'bool'; Help = 'skip the maps 0, 1, 530 and 571 (default false)' }
        @{ Name = '--skipJunkMaps'; Arg = 'bool'; Help = 'skip the unused and test maps (default true)' }
        @{ Name = '--skipBattlegrounds'; Arg = 'bool'; Help = 'skip the battlegrounds (default false)' }
        @{ Name = '--debugOutput'; Arg = 'bool'; Help = 'write debug files for RecastDemo into meshes (default false)' }
        @{ Name = '--bigBaseUnit'; Arg = 'bool'; Help = 'a bigger base unit, for a smaller mesh (default false)' }
        @{ Name = '--silent'; Help = 'no questions and no closing message' }
        @{ Name = '--offMeshInput'; Arg = 'file'; Help = 'the off mesh connections file' }
        @{ Name = '--allowDebug'; Help = 'run a debug build anyway (hours)' }
        @{ Name = '--help'; Help = 'print the readme' }
        @{ Name = '-?'; Help = 'print the readme' }
    )
    Values        = @{
        degrees = [ordered]@{ '45' = ''; '50' = ''; '55' = 'the default'; '60' = ''; '70' = '' }
        threads = [ordered]@{ '1' = ''; '2' = ''; '4' = ''; '8' = ''; '16' = '' }
        file    = '<file>'
        bool    = [ordered]@{ 'true' = ''; 'false' = '' }
        map     = $trinityCoreRsMaps
    }
    Positional    = @{ Arg = 'map'; Max = 1 }   # the map id (default every map)
}
