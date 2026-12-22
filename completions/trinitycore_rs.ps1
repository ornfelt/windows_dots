# trinitycore-rs ({code_root_dir}/dev/rs/trinitycore-rs), the Rust port of TrinityCore 3.3.5 with
# NPCBots: a cargo workspace. Its servers have common names (the C++ builds and the other ports have
# an authserver too), so they complete only inside its tree (the typed exe or the cwd; RequireRoot):
#
#   .\target\release\authserver.exe -c <Tab>
#   cargo run --release -p <Tab>              the workspace's packages
#   cargo build -p authserver --features <Tab>   the features of the package on the line (else worldserver's)
#   cargo run -p authserver -- --<Tab>
#
# -s / --service exists on Windows only (trinitycore_rs.zsh has no such option). worldserver takes no
# args until it is ported; it gets the same ones then. The server args are in _trinitycore.ps1.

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
    $launcher.Values.bin = [ordered]@{ authserver = 'the auth server'; worldserver = 'the world server' }
}
# the aliases of .cargo/config.toml: worldserver with fixed features
$trinityCoreRsBuild = $trinityCoreRsCargo | Where-Object { $_.Verb -eq 'build' }
foreach ($verb in 'build-nobots', 'check-nobots', 'build-upstream', 'run-nobots') {
    $launcher = $trinityCoreRsBuild.Clone()
    $launcher.Verb = $verb
    if ($verb -eq 'run-nobots') { $launcher.Split = '--' }
    $trinityCoreRsCargo += $launcher
}

Register-CustomCompletion @{
    Title         = 'authserver (trinitycore-rs)'
    Commands      = @('authserver')
    ProjectDir    = 'dev/rs/trinitycore-rs'
    ProjectMarker = @('crates/authserver/Cargo.toml', 'crates/shared/src/realm/client_build_info.rs')
    RequireRoot   = $true
    Options       = $TrinityCoreServerOptions
    Values        = $TrinityCoreServerValues
    Launchers     = $trinityCoreRsCargo
}
Remove-Variable launcher, verb
