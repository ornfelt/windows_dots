# check_connections ({my_notes_path}/scripts/bg/check_connections.py): tests every connection string
# of config.txt / sqls_config.txt (MySQL server, login and database; sqlite files, or whether their
# path is right). The shape is described in _lib.ps1; the options mirror the script's argparse.
#
#   python check_connections.py <Tab>                    the options (the positional: a config file or dir)
#   python check_connections.py --only <Tab>             the entries of this PC's config.txt / sqls_config.txt
#   python "$env:my_notes_path\scripts\bg\check_connections.py" --cmd-shell <Tab>   from any dir
#
# The entry names are config.txt's keys and sqls_config.txt's databases in C:/local (or
# $env:PC_DATASYNC_LOCAL_ROOT), cached until a file changes. pc_datasync's check-config uses them
# too. The launcher is -Named: python's own completion stays for the other scripts of scripts/bg.
# The .zsh twin reads ~/Documents/local on Linux.

$checkConnectionsScript = 'check_connections.py'
$checkConnectionsFiles = @('config.txt', 'sqls_config.txt')

# config.txt's keys (a mysql_ / sqlite_ / ... entry) and sqls_config.txt's databases
function Get-CheckConnectionsNames {
    $root = if ($env:PC_DATASYNC_LOCAL_ROOT) { $env:PC_DATASYNC_LOCAL_ROOT } else { 'C:/local' }
    $files = @($checkConnectionsFiles | ForEach-Object { Join-Path $root $_ })
    Get-CustomCompletionCached "check_connections|names|$root" $files {
        $seen = @{}
        foreach ($file in $files) {
            if (-not (Test-Path -LiteralPath $file)) { continue }
            $base = Split-Path $file -Leaf
            foreach ($line in [IO.File]::ReadAllLines($file)) {
                $name = $null
                if ($line -match '^([A-Za-z][\w.-]*)"?\s*:\s*(Server|Data Source)=') { $name = $Matches[1] }
                elseif ($line -match '^\w+:\s*\S*@\w+\([^)]*\)/([\w.-]+)') { $name = $Matches[1] }
                if ($name -and -not $seen.ContainsKey($name)) {
                    $seen[$name] = $true
                    New-CompletionValue $name $base
                }
            }
        }
    }
}

Register-CustomCompletion @{
    Commands      = @('check_connections')
    ProjectMarker = @($checkConnectionsScript, 'pc_datasync.py')
    Title         = 'check_connections'
    Launchers     = @(New-PythonLauncher -Script $checkConnectionsScript -Named)
    Options       = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        @{ Long = 'path'; Arg = 'path'; Help = 'a config file or a dir with config.txt / sqls_config.txt (named form of the positional)' }
        @{ Long = 'remote'; Help = 'also log in to servers that aren''t this PC' }
        @{ Long = 'only'; Arg = 'entry'; Help = 'only entries whose name, database or file name matches (glob)'; Repeat = $true }
        @{ Short = 's'; Long = 'case-sensitive'; Help = '--only matches case-sensitively' }
        @{ Short = 'p'; Long = 'problems'; Help = 'list only what isn''t ok' }
        @{ Long = 'timeout'; Arg = 'seconds'; Help = 'seconds per server / login' }
        @{ Long = 'json'; Help = 'json lines (##conncheck ...) and a summary line' }
        @{ Long = 'no-color'; Help = 'no colours' }
        @{ Long = 'show-cmd'; Help = 'print the equivalent commands (mysql with MYSQL_PWD, the probes) instead of running' }
        @{ Long = 'cmd-shell'; Arg = 'shell'; Help = 'the shell for --show-cmd' }
    )
    Positional    = @{ Arg = 'path'; Max = 1; ExcludedBy = @('path') }
    Values        = @{
        path    = '<file>'
        entry   = { param($ctx) Get-CheckConnectionsNames }
        seconds = [ordered]@{ '5' = 'the default'; '2' = 'quick'; '15' = 'slow servers' }
        shell   = [ordered]@{ powershell = 'PowerShell (the default on Windows)'; bash = 'bash (the default elsewhere)' }
    }
}
