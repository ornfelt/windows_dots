# The TrinityCore 3.3.5 (with NPCBots) servers' args, shared by the ports' files: trinitycore_rs.ps1
# (the Rust port) and trinitycore_cs.ps1 (the C# port). They are the C++ GetConsoleArguments'
# options of authserver (worldserver takes the same ones once it is ported); -s / --service exists
# on Windows only:
#
#   $TrinityCoreServerOptions   a spec's Options
#   $TrinityCoreServerValues    a spec's Values for them

$TrinityCoreServerOptions = @(
    @{ Short = 'h'; Long = 'help'; Help = 'print usage message' }
    @{ Short = 'v'; Long = 'version'; Help = 'print version build info' }
    @{ Short = 'c'; Long = 'config'; Arg = 'config'; Help = 'the configuration file (default authserver.conf)' }
    @{ Long = 'config-dir'; Arg = 'configdir'; Help = 'the directory with additional config files (default authserver.conf.d)' }
    @{ Long = 'cd'; Arg = 'configdir'; Help = 'the same as --config-dir' }
    @{ Short = 'u'; Long = 'update-databases-only'; Help = 'update the databases and stop' }
    @{ Short = 's'; Long = 'service'; Arg = 'service'; Help = 'Windows service options' }
)

$TrinityCoreServerValues = @{
    config    = '<file>'
    configdir = '<dir>'
    service   = [ordered]@{ install = 'install the service'; uninstall = 'remove the service'; run = 'run as a service (used by the installed service itself)' }
}
