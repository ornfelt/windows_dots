# acore_db_setup ({my_notes_path}/sql/wow/auto_create/acore_db_setup.py): creates / recreates the
# AzerothCore databases from a checkout's create_mysql.sql, imports or registers mod-playerbots' sql,
# and with --lua makes the ac_eluna database of the WITH_LUA forks' custom world boss. The shape is
# described in _lib.ps1; the options mirror the script's argparse.
#
#   python acore_db_setup.py <Tab>                          the options, the azerothcore checkouts
#   python acore_db_setup.py --repo <Tab>                   the same checkouts
#   python acore_db_setup.py --playerbots-module <Tab>      the mod-playerbots clones
#   python "$env:my_notes_path\sql\wow\auto_create\acore_db_setup.py" --lua --show-cmd   from any dir
#
# The checkouts are the dirs of {code_root_dir}/dev/cpp with data/sql/create/create_mysql.sql (the
# script's marker), cached until that dir changes. The launcher is -Named: python's own completion
# stays for the other scripts of auto_create. The .zsh twin finds them the same way on Linux.

$acoreDbSetupScript = 'acore_db_setup.py'
$acoreDbSetupCreateSql = 'data/sql/create/create_mysql.sql'
$acoreDbSetupPlayerbots = 'modules/mod-playerbots'

# The azerothcore checkouts under {code_root_dir}/dev/cpp; -Sub: their dir of that name instead
function Get-AcoreDbSetupDirs {
    param([string]$Sub)
    if (-not $env:code_root_dir) { return }
    $cpp = Join-Path $env:code_root_dir 'dev/cpp'
    Get-CustomCompletionCached "acore_db_setup|dirs|$cpp|$Sub" @($cpp) {
        if (-not (Test-Path -LiteralPath $cpp)) { return }
        foreach ($dir in Get-ChildItem -LiteralPath $cpp -Directory) {
            if (-not (Test-Path -LiteralPath (Join-Path $dir.FullName $acoreDbSetupCreateSql))) { continue }
            if (-not $Sub) { New-CompletionValue $dir.FullName "azerothcore checkout $($dir.Name)"; continue }
            $path = Join-Path $dir.FullName $Sub
            if (Test-Path -LiteralPath $path) { New-CompletionValue $path "$Sub of $($dir.Name)" }
        }
    }
}

Register-CustomCompletion @{
    Commands      = @('acore_db_setup')
    ProjectMarker = @($acoreDbSetupScript, 'mangoszero_db_setup.py')
    Title         = 'acore_db_setup'
    Launchers     = @(New-PythonLauncher -Script $acoreDbSetupScript -Named)
    Options       = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        @{ Long = 'repo'; Arg = 'repo'; Help = 'azerothcore checkout holding data/sql/create (named form of the positional)' }
        @{ Long = 'path'; Arg = 'repo'; Help = 'same as --repo' }
        @{ Long = 'recreate'; Help = 'drop and recreate the databases (falls back to create when none exist)' }
        @{ Long = 'playerbot-updates'; Help = 'manually import the mod-playerbots base sql into acore_characters / acore_world' }
        @{ Long = 'playerbot-include'; Help = 'register the mod-playerbots sql dirs in updates_include (not for the C++ playerbots worldserver)' }
        @{ Long = 'playerbot-exclude'; Help = 'remove the updates_include rows --playerbot-include adds' }
        @{ Long = 'lua'; Help = 'create ac_eluna (the custom world boss''s scores, WITH_LUA builds) and grant the acore user on it' }
        @{ Long = 'playerbots-module'; Arg = 'module'; Help = 'the mod-playerbots checkout (default: probed next to the repo)' }
        @{ Long = 'as-root'; Help = 'import / register the playerbots sql as the root user instead of the acore user' }
        @{ Long = 'config'; Arg = 'file'; Help = 'config.txt path (default: C:/local/config.txt)' }
        @{ Long = 'delay'; Arg = 'seconds'; Help = 'seconds to pause between steps (default 1.0)' }
        @{ Short = 'y'; Long = 'yes'; Help = 'answer every confirmation with yes' }
        @{ Long = 'show-cmd'; Help = 'print the equivalent mysql commands instead of running them' }
        @{ Long = 'cmd-shell'; Arg = 'shell'; Help = 'the shell for --show-cmd' }
    )
    Positional    = @{ Arg = 'repo'; Max = 1; ExcludedBy = @('repo', 'path') }
    Values        = @{
        repo    = { param($ctx) Get-AcoreDbSetupDirs }
        module  = { param($ctx) Get-AcoreDbSetupDirs -Sub $acoreDbSetupPlayerbots }
        file    = '<file>'
        seconds = [ordered]@{ '1.0' = 'the default'; '0' = 'no pause'; '3' = 'a longer pause' }
        shell   = [ordered]@{ powershell = 'PowerShell (the default on Windows)'; bash = 'bash (the default elsewhere)' }
    }
}
