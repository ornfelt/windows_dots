# The TrinityCore (+ NPCBots) setup scripts of {my_notes_path}: tcore_db_setup.py
# (sql/wow/auto_create: the databases, the TDB world dump, characters_playermap),
# throwaway_mysql.py (there too: a private, empty mysql server to try them on),
# prepare_tcore_extraction.py and finish_tcore_extraction.py (scripts/wow/tcore: the extractors into
# the client dir, the extracted data out of it). The shape is described in _lib.ps1; the options
# mirror each script's argparse.
#
#   python tcore_db_setup.py <Tab>                      the options, the trinitycore checkouts
#   python prepare_tcore_extraction.py --wow-dir <Tab>  the client dirs
#   python "$env:my_notes_path\scripts\wow\tcore\finish_tcore_extraction.py" --apply   from any dir
#
# The checkouts are the dirs of {code_root_dir}/dev/cpp with sql/create/create_mysql.sql (the db
# script's marker), cached until that dir changes. The launchers are -Named: python's own completion
# stays for the other scripts of those dirs. The .zsh twins are tcore_db_setup's in wow_db_setup.zsh
# and the extraction scripts' in wow_data_scripts.zsh.

$tcoreDbSetupScript = 'tcore_db_setup.py'
$tcorePrepareScript = 'prepare_tcore_extraction.py'
$tcoreFinishScript = 'finish_tcore_extraction.py'
$throwawayMysqlScript = 'throwaway_mysql.py'
$tcoreCreateSql = 'sql/create/create_mysql.sql'

# The trinitycore checkouts under {code_root_dir}/dev/cpp
function Get-TcoreCheckouts {
    if (-not $env:code_root_dir) { return }
    $cpp = Join-Path $env:code_root_dir 'dev/cpp'
    Get-CustomCompletionCached "tcore_scripts|checkouts|$cpp" @($cpp) {
        if (-not (Test-Path -LiteralPath $cpp)) { return }
        foreach ($dir in Get-ChildItem -LiteralPath $cpp -Directory) {
            if (Test-Path -LiteralPath (Join-Path $dir.FullName $tcoreCreateSql)) {
                New-CompletionValue $dir.FullName "trinitycore checkout $($dir.Name)"
            }
        }
    }
}

# The wotlk client dir of the environment
function Get-TcoreClientDir {
    if ($env:wow_dir) { New-CompletionValue $env:wow_dir 'the 3.3.5a client ($env:wow_dir)' }
}

$tcoreShells = [ordered]@{ powershell = 'PowerShell (the default on Windows)'; bash = 'bash (the default elsewhere)' }
$tcoreCommonOptions = @(
    @{ Long = 'show-cmd'; Help = 'print the equivalent commands instead of running them' }
    @{ Long = 'cmd-shell'; Arg = 'shell'; Help = 'the shell for --show-cmd' }
    @{ Short = 'h'; Long = 'help'; Help = 'the help' }
)

Register-CustomCompletion @{
    Commands      = @('tcore_db_setup')
    ProjectMarker = @($tcoreDbSetupScript, 'acore_db_setup.py')
    Title         = 'tcore_db_setup'
    Launchers     = @(New-PythonLauncher -Script $tcoreDbSetupScript -Named)
    Options       = @(
        @{ Long = 'repo'; Arg = 'repo'; Help = 'trinitycore checkout holding sql/create (named form of the positional)' }
        @{ Long = 'path'; Arg = 'repo'; Help = 'same as --repo' }
        @{ Long = 'recreate'; Help = 'drop and recreate the databases (falls back to create when none exist)' }
        @{ Long = 'tdb'; Help = 'download the TDB world dump the checkout asks for and unpack it next to worldserver' }
        @{ Long = 'playermap'; Help = 'create characters_playermap after the first worldserver start' }
        @{ Long = 'move-sample-world'; Help = 'move the MySQL installer''s sample tables from world to world_sample' }
        @{ Long = 'tdb-dir'; Arg = 'dir'; Help = 'the dir for --tdb (default: the dir of the newest worldserver)' }
        @{ Long = 'config'; Arg = 'file'; Help = 'config.txt path (default: C:/local/config.txt)' }
        @{ Long = 'delay'; Arg = 'seconds'; Help = 'seconds to pause between steps (default 1.0)' }
        @{ Short = 'y'; Long = 'yes'; Help = 'answer every confirmation with yes' }
    ) + $tcoreCommonOptions
    Positional    = @{ Arg = 'repo'; Max = 1; ExcludedBy = @('repo', 'path') }
    Values        = @{
        repo    = { param($ctx) Get-TcoreCheckouts }
        dir     = '<dir>'
        file    = '<file>'
        seconds = [ordered]@{ '1.0' = 'the default'; '0' = 'no pause'; '3' = 'a longer pause' }
        shell   = $tcoreShells
    }
}

Register-CustomCompletion @{
    Commands      = @('throwaway_mysql')
    ProjectMarker = @($throwawayMysqlScript, $tcoreDbSetupScript)
    Title         = 'throwaway_mysql'
    Launchers     = @(New-PythonLauncher -Script $throwawayMysqlScript -Named)
    Options       = @(
        @{ Long = 'dir'; Arg = 'dir'; Help = 'its dir (named form of the second positional)' }
        @{ Long = 'port'; Arg = 'port'; Help = 'its port, for start' }
        @{ Long = 'delete'; Help = 'stop: delete its dir too (asks first)' }
        @{ Short = 'y'; Long = 'yes'; Help = 'answer the confirmation with yes' }
        @{ Long = 'show-cmd'; Help = 'start: print the commands instead of running them' }
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
    )
    Positional    = @(
        @{ Arg = 'action'; Max = 1 }
        @{ Arg = 'dir'; Max = 1; ExcludedBy = @('dir') }
    )
    Values        = @{
        action = [ordered]@{ start = 'make and start it'; stop = 'stop it'; status = 'is it running'; env = 'the variables that point the scripts at it' }
        dir    = '<dir>'
        port   = [ordered]@{ '3399' = 'the default' }
    }
}

Register-CustomCompletion @{
    Commands      = @('prepare_tcore_extraction')
    ProjectMarker = @($tcorePrepareScript, $tcoreFinishScript)
    Title         = 'prepare_tcore_extraction'
    Launchers     = @(New-PythonLauncher -Script $tcorePrepareScript -Named)
    Options       = @(
        @{ Long = 'wow-dir'; Arg = 'client'; Help = 'the client dir (named form of the positional)' }
        @{ Long = 'repo-dir'; Arg = 'repo'; Help = 'only search this trinitycore source tree' }
        @{ Long = 'source-dir'; Arg = 'dir'; Help = 'copy the extractors from this dir' }
        @{ Long = 'allow-non-release'; Help = 'Debug and RelWithDebInfo extractors too' }
        @{ Long = 'with-custom-patches'; Help = 'the custom patches (Data/patch-a.mpq, ...) too' }
        @{ Long = 'case-sensitive'; Help = 'match names exactly' }
        @{ Long = 'no-recursive'; Help = 'the default build layout only' }
        @{ Short = 'n'; Long = 'dry-run'; Help = 'report what would be copied' }
    ) + $tcoreCommonOptions
    Positional    = @{ Arg = 'client'; Max = 1; ExcludedBy = @('wow-dir') }
    Values        = @{
        client = { param($ctx) Get-TcoreClientDir }
        repo   = { param($ctx) Get-TcoreCheckouts }
        dir    = '<dir>'
        shell  = $tcoreShells
    }
}

Register-CustomCompletion @{
    Commands      = @('finish_tcore_extraction')
    ProjectMarker = @($tcoreFinishScript, $tcorePrepareScript)
    Title         = 'finish_tcore_extraction'
    Launchers     = @(New-PythonLauncher -Script $tcoreFinishScript -Named)
    Options       = @(
        @{ Long = 'wow-dir'; Arg = 'client'; Help = 'the client dir (named form of the positional)' }
        @{ Long = 'dest-dir'; Arg = 'dir'; Help = 'the new data dir, must not exist yet (default: C:/local/tcore_win)' }
        @{ Long = 'case-sensitive'; Help = 'match names exactly' }
        @{ Long = 'apply'; Aliases = @('--wet'); Help = 'really move and delete' }
        @{ Short = 'n'; Long = 'dry-run'; Help = 'report only (the default)' }
        @{ Short = 'y'; Long = 'yes'; Help = 'no confirmation' }
    ) + $tcoreCommonOptions
    Positional    = @{ Arg = 'client'; Max = 1; ExcludedBy = @('wow-dir') }
    Values        = @{
        client = { param($ctx) Get-TcoreClientDir }
        dir    = '<dir>'
        shell  = $tcoreShells
    }
}
