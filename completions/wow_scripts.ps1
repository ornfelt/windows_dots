# The WoW server and client scripts in my_scripts: .mangos, .mangos_update, .cmangos_update, .acore,
# .acore_update, .tcore, .wow, .wowbot, .mw, .wow_wtf_fix, .wow_wtf_update, .wow_wtf_sync, .playermap, .mpq_server,
# wow_autoplay's fps_summary.py and play_sample.py, and my_notes' cleanup_addons.py,
# generate_new_handynotes_coords.py, check_handynotes_in_game.py, export_wander_nodes.py, visual_map.py and
# check_visual_map_in_game.py.
#
#   .mangos <Tab>                   the vanilla and tbc servers
#   .wow_wtf_sync classic -f <Tab>  the accounts of that version
#   .playermap acore <Tab>          the languages

Register-WordCompletion -Name mangos -First ([ordered]@{
    vmangos = 'vmangos (v, vm)'; cmangos = 'mangos-classic (c, cm, classic)'; 'cmangos-tbc' = 'mangos-tbc (t, tbc)'; mangoszero = 'MangosZero (z, 0, zero, mz)'
})
Register-ScriptCompletion -Name mangos_update -Values @{
    server = [ordered]@{ z = 'MangosZero (0)'; c = 'mangos-classic, with its PlayerBots'; tbc = 'mangos-tbc, with its PlayerBots' }
} -Help @{ server = 'the server to pull' }
Register-WordCompletion -Name cmangos_update -First ([ordered]@{ tbc = 'mangos-tbc (any word), not mangos-classic' })

$AcoreVariants = [ordered]@{ n = 'npcbots (npc, npcbot, npcbots)'; p = 'playerbots (pbot, pbots, playerbot, playerbots)'; plain = 'no bots (vanilla, 0, classic)' }
Register-ScriptCompletion -Name acore -Values @{
    Variant   = Join-WordTables $AcoreVariants ([ordered]@{ cs = 'the C# port, then its variant (c#)'; help = 'the help' })
    CsVariant = { param($ctx) if (@($ctx.Words | Where-Object { $_ -in 'cs', 'c#' }).Count) { foreach ($name in $AcoreVariants.Keys) { New-CompletionValue $name $AcoreVariants[$name] } } }
} -Help @{ Variant = 'the build'; CsVariant = 'cs: the variant of the C# port' }
Register-WordCompletion -Name tcore -First ([ordered]@{ help = 'the help' })
Register-WordCompletion -Name acore_update -First ([ordered]@{ skip = 'any word: only pull, do not look for the matching mod-eluna commit' })

Register-WordCompletion -Name wow -First ([ordered]@{ classic = '1.12.1 (c)'; tbc = '2.4.3 (t)'; wotlk = '3.3.5a'; cata = '4.3.4' })
Register-WordCompletion -Name wowbot -First ([ordered]@{ remote = 'any word: start it without the check that the player is online' })
Register-ScriptCompletion -Name mw -Source '{code_root_dir}/dev/wow/my_wow/cd_and_print.ps1' -Values @{
    Language = [ordered]@{ c = 'C'; cpp = 'C++ (c++)'; cs = 'C# (c#)'; go = 'Go'; java = 'Java'; py = 'Python (python)'; rs = 'Rust (rust)' }
} -Help @{ Language = 'the language of the project' }

Register-ScriptCompletion -Source '{code_root_dir}/dev/wow/my_wow/c#/wow_autoplay/fps_summary.py' -Values @{
    journal = '<file>'; path = '<file>'; target = [ordered]@{ '60' = ''; '144' = ''; '240' = '' }
    runs    = [ordered]@{ last = 'the last run in the journal'; all = 'every run, a line each'; '1' = 'the first run' }
} -Help @{ journal = 'the fps journal (csv)' }

Register-ScriptCompletion -Source '{code_root_dir}/dev/wow/my_wow/c#/wow_autoplay/play_sample.py' -Values @{
    plays    = [ordered]@{ 'jonaz:arena:3v3' = ''; 'bluex:arena:2v2' = ''; 'whoa:bg:warsong' = ''; 'jaina:dungeon:574' = 'Utgarde Keep'; 'blues:dungeon:576' = 'The Nexus'; 'jonas:raid:249' = "Onyxia's Lair" }
    server   = [ordered]@{ vmangos = ''; mangoszero = ''; 'mangos-classic' = ''; 'mangos-tbc' = ''; azerothcore = ''; trinitycore = '' }
    interval = [ordered]@{ '15' = 'the default'; '5' = ''; '30' = '' }
} -Help @{ plays = 'an activity: character:mode[:what]' }

# --- {my_notes_path}/scripts/wow -------------------------------------------------------------------

# the addons in --wow-dir's client, else in the --expansion's one; Blizzard's own are protected by the script
function Get-CleanupAddonNames {
    param($Ctx)
    $words = @($Ctx.Words)
    $dir = $null; $expansion = 'wotlk'
    for ($i = 0; $i -lt $words.Count; $i++) {
        $name, $value = "$($words[$i])" -split '=', 2
        if ($null -eq $value -and $i + 1 -lt $words.Count) { $value = "$($words[$i + 1])" }
        if ($name -eq '--wow-dir') { $dir = $value } elseif ($name -in '-x', '--expansion') { $expansion = $value }
    }
    if (-not $dir) { $dir = switch ($expansion) { 'tbc' { $env:wow_tbc_dir } 'classic' { $env:wow_classic_dir } default { $env:wow_dir } } }
    if ($dir) { Get-ChildDirValues (Join-Path $dir 'Interface/AddOns') -Help 'addon' | Where-Object { $_.Value -notlike 'Blizzard_*' } }
}
$CleanupAddonNames = { param($ctx) Get-CleanupAddonNames $ctx }
Register-ScriptCompletion -Source '{my_notes_path}/scripts/wow/cleanup_addons.py' -Values @{
    names         = $CleanupAddonNames
    keep          = $CleanupAddonNames
    expansion     = [ordered]@{ wotlk = '3.3.5a'; tbc = '2.4.3'; classic = '1.12.1' }
    'wow-dir'     = '<dir>'
    'repo-addons' = '<dir>'
} -Help @{ names = 'an addon to remove (or a wildcard)' }

# the HandyNotes notes and the npcbots' wander nodes they are made from
$HandyNotesFiles = {
    if ($env:wow_dir) {
        Get-ChildItem -Path (Join-Path $env:wow_dir 'WTF/Account/*/SavedVariables/HandyNotes.lua') -ErrorAction Ignore |
            ForEach-Object { New-CompletionValue $_.FullName "account $($_.Directory.Parent.Name)" }
    }
}
$NodeScriptShells = [ordered]@{ powershell = 'PowerShell (the default on Windows)'; bash = 'bash (the default elsewhere)' }
Register-ScriptCompletion -Source '{my_notes_path}/scripts/wow/handy_notes_coords/generate_new_handynotes_coords.py' -Values @{
    file_positional = $HandyNotesFiles
    file            = $HandyNotesFiles
    'wow-dir'       = '<dir>'
    dump            = '<file>'
    'cmd-shell'     = $NodeScriptShells
} -Help @{ file_positional = 'the HandyNotes.lua to sync' }
Register-ScriptCompletion -Source '{my_notes_path}/scripts/wow/handy_notes_coords/check_handynotes_in_game.py' -Values @{
    server    = [ordered]@{ trinitycore = ''; azerothcore = '' }
    'wow-dir' = '<dir>'
}
Register-ScriptCompletion -Source '{my_notes_path}/sql/wow/auto_create/export_wander_nodes.py' -Values @{
    out_positional = '<file>'
    out            = '<file>'
    flavor         = [ordered]@{ acore = 'acore_world'; tcore = 'world' }
    'cmd-shell'    = $NodeScriptShells
} -Help @{ out_positional = 'the dump to write' }

# the spell visual map
Register-ScriptCompletion -Source '{my_notes_path}/sql/wow/visual_map/visual_map.py' -Values @{
    action      = [ordered]@{ status = 'is it in the database'; up = 'add it'; down = 'remove it'; test = 'try both on a copy' }
    out         = '<file>'
    'data-dir'  = '<dir>'
    'wow-dir'   = '<dir>'
    config      = '<file>'
    'cmd-shell' = $NodeScriptShells
}
Register-ScriptCompletion -Source '{my_notes_path}/sql/wow/visual_map/check_visual_map_in_game.py' -Values @{
    server    = [ordered]@{ trinitycore = ''; azerothcore = '' }
    'wow-dir' = '<dir>'
    config    = '<file>'
}

# --- WTF -----------------------------------------------------------------------------------------

# the account dirs of a WTF dir
function Get-WtfAccounts {
    param([string]$WtfDir)
    if (-not $WtfDir) { return }
    Get-ChildDirValues (Join-Path $WtfDir 'Account') -Help 'account' | Where-Object { $_.Value -ne 'SavedVariables' }
}
$WtfHelp = [ordered]@{ help = 'the help' }
$WtfDebugOption = @{ Name = '--debug'; Help = 'print the commands only' }

function Test-WtfClientLine { param($Ctx) [bool]@($Ctx.Words | Where-Object { $_ -in 'benilla', 'cenilla' }).Count }

$WtfFixClients = [ordered]@{
    benilla = 'into the benilla checkouts'; cenilla = 'into cenilla'
    'account=' = 'the account of the account-wide files', { if ($env:wow_classic_dir) { Get-WtfAccounts (Join-Path $env:wow_classic_dir 'WTF') } }
}
Register-WordCompletion -Name wow_wtf_fix -First (Join-WordTables ([ordered]@{
    wotlk = 'the 3.3.5a install'; tbc = 'the 2.4.3 install'; classic = 'the 1.12.1 install'
    benilla = 'from the classic install into benilla'; cenilla = 'from the classic install into cenilla'
}) $WtfHelp) -Words { param($ctx) if (Test-WtfClientLine $ctx) { Get-WordValues $ctx $WtfFixClients } } -Options @($WtfDebugOption, $WordHelpOption)

$WtfUpdateClient = [ordered]@{
    'account=' = 'the account of the account-wide files', { Get-WtfAccounts (Resolve-ScriptPath '{code_root_dir}/dev/wow/wow_addons/classic/WTF') }
    'dir=' = 'benilla: this checkout', { Get-ChildDirValues (Resolve-ScriptPath '{code_root_dir}/dev/wow') 'benilla*' 'benilla-config' 'checkout' }
}
Register-WordCompletion -Name wow_wtf_update -First (Join-WordTables ([ordered]@{
    wotlk = 'from the 3.3.5a install'; tbc = 'from the 2.4.3 install'; classic = 'from the 1.12.1 install'
    benilla = 'from a benilla checkout into classic'; cenilla = 'from cenilla into classic'
}) $WtfHelp) -Words { param($ctx) if (Test-WtfClientLine $ctx) { Get-WordValues $ctx $WtfUpdateClient } } -Options @($WtfDebugOption, $WordHelpOption)

$WtfAccounts = {
    param($ctx)
    $accounts = if ($ctx.Words -contains 'wotlk') { [ordered]@{ acore = 'azerothcore (ac)'; tcore = 'trinitycore (tc)' } }
        else { [ordered]@{ vmangos = 'vmangos (vm)'; cmangos = 'mangos-classic (cm)'; mangoszero = 'MangosZero (zero, mz)' } }
    foreach ($name in $accounts.Keys) { New-CompletionValue $name $accounts[$name] }
}
Register-WordCompletion -Name wow_wtf_sync -First ([ordered]@{ classic = 'the 1.12.1 install (vanilla)'; wotlk = 'the 3.3.5a install'; help = 'the help' }) -Words {
    param($ctx)
    if (-not @($ctx.Words | Where-Object { $_ -in '-f', '--from', '-from' }).Count) { & $WtfAccounts $ctx }
    Get-PathValues $ctx.Word -Dirs
} -Options @(
    @{ Name = '--from'; Aliases = @('-f', '-from'); Arg = 'from'; Help = 'copy from this account' }
    @{ Name = '--to'; Aliases = @('-t', '-to'); Arg = 'to'; Help = 'copy to these accounts only' }
    @{ Name = '--wow-dir'; Aliases = @('-d', '-wowdir'); Arg = 'dir'; Help = 'another install' }
    @{ Name = '--debug'; Aliases = @('--dry-run', '-debug'); Help = 'print the commands only' }
    $WordHelpOption
) -Values @{ from = $WtfAccounts; to = $WtfAccounts; dir = '<dir>' }

# --- servers of files and maps -------------------------------------------------------------------

Register-ScriptCompletion -Name playermap -Values @{
    Server = [ordered]@{
        acore = 'azerothcore'; tcore = 'trinitycore'; cmangos = 'mangos-classic'; 'cmangos-tbc' = 'mangos-tbc'; vmangos = 'vmangos'; mangoszero = 'MangosZero'
        help = 'the help'
    }
    Lang   = {
        param($ctx)
        New-CompletionValue 'py' 'Python'
        New-CompletionValue 'js' 'JavaScript'
        New-CompletionValue 'ts' 'TypeScript'
        if (@($ctx.Words | Where-Object { $_ -in 'acore', 'tcore' }).Count) { New-CompletionValue 'php' 'PHP (acore and tcore only)' }
    }
} -Help @{ Server = 'the server'; Lang = 'the language of the map server' } -Options @(@{ Name = '--show-cmd'; Help = 'print the command only' })

# the expansion and the language go in any order
$MpqWords = {
    param($ctx)
    $given = { param($names) [bool]@($ctx.Words | Where-Object { $_ -in $names }).Count }
    if (-not (& $given 'classic', 'vanilla', 'tbc', 'wotlk')) {
        New-CompletionValue 'classic' '1.12.1'
        New-CompletionValue 'tbc' '2.4.3'
        New-CompletionValue 'wotlk' '3.3.5a'
    }
    if (-not (& $given 'py', 'js')) {
        New-CompletionValue 'py' 'the Python server'
        New-CompletionValue 'js' 'the JavaScript server'
    }
    if (-not $ctx.Words.Count) { New-CompletionValue 'help' 'the help' }
}
Register-ScriptCompletion -Name mpq_server -Values @{ Expansion = $MpqWords; Lang = $MpqWords } -Help @{
    Expansion = 'the extracted data to serve'; Lang = 'the language of the file server'
} -Options @(@{ Name = '--localhost'; Help = 'listen on localhost only' })
