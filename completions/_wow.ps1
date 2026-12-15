# WoW (TBC) values that several completion files share (wow, wow_explorer, ...), and a helper for
# reading a field from the head of the projects' JSON files.

# wow's locales (client/app/locale.c)
$WowLocales = [ordered]@{
    enUS = 'English (US)'; enGB = 'English (GB)'; koKR = 'Korean'; frFR = 'French'; deDE = 'German'
    zhCN = 'Chinese (simplified)'; zhTW = 'Chinese (traditional)'; esES = 'Spanish (Spain)'
    esMX = 'Spanish (Mexico)'; ruRU = 'Russian'; jaJP = 'Japanese'
}

# Map.dbc ids worth a Tab: the continents, the battlegrounds and arenas, the raids
$WowMapIds = [ordered]@{
    '0' = 'Eastern Kingdoms'; '1' = 'Kalimdor'; '530' = 'Outland'
    '30' = 'Alterac Valley'; '489' = 'Warsong Gulch'; '529' = 'Arathi Basin'; '566' = 'Eye of the Storm'
    '559' = 'Nagrand Arena'; '562' = 'Blade''s Edge Arena'; '572' = 'Ruins of Lordaeron'
    '249' = 'Onyxia''s Lair'; '409' = 'Molten Core'; '469' = 'Blackwing Lair'; '509' = 'Ruins of Ahn''Qiraj'
    '531' = 'Temple of Ahn''Qiraj'; '309' = 'Zul''Gurub'; '532' = 'Karazhan'; '565' = 'Gruul''s Lair'
    '544' = 'Magtheridon''s Lair'; '548' = 'Serpentshrine Cavern'; '550' = 'Tempest Keep'
    '534' = 'The Battle for Mount Hyjal'; '564' = 'Black Temple'; '568' = 'Zul''Aman'; '580' = 'The Sunwell'
}

# The first "<field>": "<text>" in the first lines of a file ($null if none): the name / title of
# a data file without parsing all of it
function Get-WowJsonField {
    param([string]$Path, [string]$Field, [int]$Lines = 80)
    foreach ($line in [IO.File]::ReadLines($Path) | Select-Object -First $Lines) {
        if ($line -match ('"' + [regex]::Escape($Field) + '"\s*:\s*"([^"]*)"')) { return $Matches[1] }
    }
    return $null
}

# The files of a dir as values: the base name, the help from a JSON field (and a fallback)
function Get-WowJsonDirValues {
    param([string]$Dir, [string]$Field, [string]$Fallback = '', [scriptblock]$Help)
    if (-not (Test-Path -LiteralPath $Dir)) { return }
    Get-CustomCompletionCached "json-dir|$Dir|$Field" @($Dir) {
        foreach ($file in Get-ChildItem -LiteralPath $Dir -Filter '*.json' -File | Sort-Object Name) {
            $text = Get-WowJsonField $file.FullName $Field
            if ($Help) { $text = & $Help $file $text }
            if (-not $text) { $text = $Fallback }
            New-CompletionValue $file.BaseName $text
        }
    }
}
