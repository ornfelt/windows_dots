# trinitycore-rs ({code_root_dir}/dev/rs/trinitycore-rs), the Rust port of TrinityCore 3.3.5 with
# NPCBots: a cargo workspace. Its servers and tools have common names (the C++ builds and the other
# ports have an authserver too), so they complete only inside its tree (the typed exe or the cwd;
# RequireRoot):
#
#   .\target\release\authserver.exe -c <Tab>
#   .\target\release\mapextractor.exe -e <Tab>
#   .\target\release\vmap4assembler.exe <Tab>
#   cargo run --release -p <Tab>              the workspace's packages
#   cargo build -p authserver --features <Tab>   the features of the package on the line (else worldserver's)
#   cargo run -p authserver -- --<Tab>
#
# -s / --service exists on Windows only (trinitycore_rs.zsh has no such option). worldserver takes no
# args until it is ported; it gets the same ones then. The server args are in _trinitycore.ps1. After
# cargo run's -- the args are always the servers' ones (the engine does not look at -p);
# trinitycore_rs.zsh has the tools' there too.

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
        mapextractor = 'maps, dbc and cameras from the client'; vmap4assembler = 'vmaps from the raw vmap data'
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
