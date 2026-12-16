# check_custom_world_boss ({my_notes_path}/sql/wow/check_custom_world_boss.py): checks the custom
# world boss sql (the copies, the up / down pair in a scratch schema, the live acore world db, in game
# with --in-game). The shape is described in _lib.ps1; the options mirror the script's argparse.
#
#   python check_custom_world_boss.py <Tab>                     the options (the positional: an up sql)
#   python check_custom_world_boss.py --in-game --char <Tab>    the wotlk characters
#   python "$env:my_notes_path\sql\wow\check_custom_world_boss.py" --cmd-shell <Tab>   from any dir
#
# The characters are the `# <Name> (...)` headings of {my_notes_path}/scripts/wow/char_setup_notes.txt
# (wow_char_setup's wotlk notes), cached until it changes. The launcher is -Named: python's own
# completion stays for the other scripts of sql/wow. The .zsh twin reads the same file on Linux.

$checkCustomWorldBossScript = 'check_custom_world_boss.py'
$checkCustomWorldBossNotes = 'scripts/wow/char_setup_notes.txt'

# The wotlk characters of wow_char_setup's notes, lowercase as the script's default (jonas)
function Get-CheckCustomWorldBossChars {
    if (-not $env:my_notes_path) { return }
    $notes = Join-Path $env:my_notes_path $checkCustomWorldBossNotes
    Get-CustomCompletionCached "check_custom_world_boss|chars|$notes" @($notes) {
        if (-not (Test-Path -LiteralPath $notes)) { return }
        foreach ($line in [IO.File]::ReadAllLines($notes)) {
            if ($line -match '^# (\w+) \(([^)]*)\)') { New-CompletionValue $Matches[1].ToLower() $Matches[2] }
        }
    }
}

Register-CustomCompletion @{
    Commands      = @('check_custom_world_boss')
    ProjectMarker = @($checkCustomWorldBossScript, 'customWorldBoss.sql')
    Title         = 'check_custom_world_boss'
    Launchers     = @(New-PythonLauncher -Script $checkCustomWorldBossScript -Named)
    Options       = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        @{ Long = 'sql'; Arg = 'sql'; Help = 'the up script (named form of the positional)' }
        @{ Long = 'down'; Arg = 'sql'; Help = 'the down script (default customWorldBoss-down.sql next to the up script)' }
        @{ Long = 'world-db'; Arg = 'db'; Help = 'the world database (default acore_world)' }
        @{ Long = 'no-live'; Help = 'skip the live world db and the server logs' }
        @{ Long = 'in-game'; Help = 'also spawn the creatures and run .startevent / .stopevent in game (wow_char_setup; a WITH_LUA build)' }
        @{ Long = 'char'; Arg = 'char'; Help = 'the character for --in-game (default jonas)' }
        @{ Long = 'log-dir'; Arg = 'dir'; Help = 'the worldserver''s log dir (default: the newest Server.log of the acore builds)' }
        @{ Long = 'config'; Arg = 'file'; Help = 'config.txt with the mysql root user' }
        @{ Long = 'host'; Arg = 'host'; Help = 'the mysql host' }
        @{ Long = 'port'; Arg = 'port'; Help = 'the mysql port' }
        @{ Long = 'show-cmd'; Help = 'print the equivalent commands instead of running' }
        @{ Long = 'cmd-shell'; Arg = 'shell'; Help = 'the shell for --show-cmd' }
    )
    Positional    = @{ Arg = 'sql'; Max = 1; ExcludedBy = @('sql') }
    Values        = @{
        sql   = '<file>'
        file  = '<file>'
        dir   = '<dir>'
        db    = [ordered]@{ acore_world = 'the acore world db (the default)' }
        char  = { param($ctx) Get-CheckCustomWorldBossChars }
        host  = [ordered]@{ '127.0.0.1' = 'this PC'; localhost = 'this PC (socket on Linux)' }
        port  = [ordered]@{ '3306' = 'the mysql default' }
        shell = [ordered]@{ powershell = 'PowerShell (the default on Windows)'; bash = 'bash (the default elsewhere)' }
    }
}
