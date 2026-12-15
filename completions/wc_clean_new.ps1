# The wc_clean_new ports ({code_root_dir}/dev/x/gfx/wc_clean_new_cs, _go, _java, _py, _rs): one
# client, the same args in every port (WowApp's arg loop: -h, -m, -p, -x, -w, -l, -s, -shaders,
# -debug-shaders), each with its exe (if it has one) and the launcher that runs it from source:
#
#   wc_clean_new_cs   .\bin\Debug\net9.0\wc_clean_new_cs.exe -x <Tab>
#                     dotnet run -c Release -p:UseLibWowCs<Tab> -- -m <Tab>
#   wc_clean_new_go   .\wc_clean_new_go.exe -w <Tab>     go run -tags <Tab> . -x <Tab>
#   wc_clean_new_rs   .\target\debug\wc_clean_new_rs.exe -m <Tab>
#                     cargo run --release --features <Tab> -- -x <Tab>
#   wc_clean_new_py   python main.py -x <Tab>
#   wc_clean_new_java .\build.ps1 --no-clean -- -x <Tab>  (./build.sh on Linux)
#
# The launchers complete only inside the port's dir (dotnet / cargo / go / python / build are
# common names); the exes anywhere, their dir found under $env:code_root_dir otherwise.

$wcCleanNewAppOptions = @(
    @{ Short = 'h'; Long = 'help'; Help = 'show the help' }
    @{ Short = 'm'; Arg = 'mapid';  Help = 'the map id to spawn in' }
    @{ Short = 'p'; Arg = 'path';   Help = 'the game path' }
    Get-GfxOptions device, window -ShortOnly
    @{ Short = 'l'; Arg = 'locale'; Help = 'the locale (4 letters)' }
    @{ Short = 's'; Arg = 'screen'; Help = 'the boot screen (FrameXML, GlueXML)' }
    @{ Name = '-shaders'; Arg = 'shaders'; Help = 'the base path of the compiled .gfx shader files' }
    @{ Name = '-debug-shaders'; Help = 'shader loading debug output' }
)

# the ports' device tables (WowApp's GfxDevices) have no jkg
$wcCleanNewAppValues = (Get-GfxValues -ExcludeDevices jkg) + @{
    mapid   = $WowMapIds
    path    = '<dir>'
    locale  = $WowLocales
    screen  = [ordered]@{ FrameXML = 'the game (the default)'; GlueXML = 'the login screen' }
    shaders = '<dir>'
}

# build.ps1 / build.sh's own options (wc_clean_new_java)
$wcCleanNewJavaBuildOptions = @(
    @{ Name = 'silent'; Help = 'reduce logging' }
    @{ Long = 'jar-dir'; Arg = 'dir'; Help = 'an extra dir to scan for jars (repeatable)'; Repeat = $true }
    @{ Long = 'source-dir'; Arg = 'dir'; Help = 'the Java source root (default src/main/java)' }
    @{ Long = 'output-dir'; Arg = 'dir'; Help = 'the compiled classes dir (default bin)' }
    @{ Long = 'libwow-java-dir'; Arg = 'dir'; Help = 'the libwow_java project, a second source root' }
    @{ Long = 'main-class'; Arg = 'class'; Help = 'the main class (default wow_data_reader.Program)' }
    @{ Long = 'java-home'; Arg = 'dir'; Help = 'the JDK (default JAVA_HOME or PATH)' }
    @{ Long = 'gfx-dll-dir'; Arg = 'dir'; Help = 'the dir holding gfx.dll / libgfx.so' }
    @{ Long = 'libwow-dll-dir'; Arg = 'dir'; Help = 'the dir holding libwow_interop.dll / .so' }
    @{ Long = 'nav-dll-dir'; Arg = 'dir'; Help = 'the dir holding Navigation.dll / libNavigation.so' }
    @{ Long = 'no-clean'; Help = 'keep the compiled .class files' }
    @{ Long = 'no-run'; Help = 'compile only' }
    @{ Long = 'dpi-aware'; Help = 'keep the JVM''s per-monitor DPI awareness' }
    @{ Long = 'debug'; Help = 'print the javac / java commands instead of running them' }
    @{ Long = 'help'; Help = 'the build script''s help' }
)

$wcCleanNewPorts = @(
    @{ Port = 'cs'; Commands = @('wc_clean_new_cs'); Markers = @('wc_clean_new_cs.csproj'); Launchers = @(New-DotnetLaunchers) }
    @{ Port = 'go'; Commands = @('wc_clean_new_go'); Markers = @('go.mod', 'wow_app.go'); Launchers = @(New-GoLaunchers) }
    @{ Port = 'rs'; Commands = @('wc_clean_new_rs'); Markers = @('Cargo.toml', 'src/wow_app.rs'); Launchers = @(New-CargoLaunchers) }
    @{ Port = 'py'; Commands = @(); Markers = @('main.py', 'wow_app.py', 'build_flags.py'); Launchers = @(New-PythonLauncher -Script 'main.py') }
    @{ Port = 'java'; Commands = @(); Markers = @('pom.xml', 'src/main/java/wow_data_reader')
       Launchers = @(New-ScriptLauncher -Commands 'build' -Options $wcCleanNewJavaBuildOptions -Values @{ dir = '<dir>'; class = [ordered]@{ 'wow_data_reader.Program' = 'the default' } }) }
)

foreach ($port in $wcCleanNewPorts) {
    Register-CustomCompletion @{
        Title         = "wc_clean_new_$($port.Port)"
        Commands      = $port.Commands
        ProjectDir    = "dev/x/gfx/wc_clean_new_$($port.Port)"
        ProjectMarker = $port.Markers
        Options       = $wcCleanNewAppOptions
        Values        = $wcCleanNewAppValues
        Launchers     = $port.Launchers
    }
}
Remove-Variable port
