# mangos-tbc-go ({code_root_dir}/dev/go/mangos-tbc-go), the Go port of CMaNGOS TBC: go build / run in the
# checkout and the exes in bin\:
#
#   go build -tags <Tab> -o bin/ ./cmd/...     the build tags of internal/buildopt (the CMake options)
#   go build <Tab>                             ./cmd/... and the programs in cmd/
#   go run ./cmd/ad -<Tab>                     that program's args
#   .\bin\MoveMapGen.exe <Tab>                 the maps of a 2.4.3 client
#
# The layout and the args are those of mangos-classic-go (mangos_classic_go.ps1), but for the maps, so all
# of it completes only inside this project (or with a path into it on the line). --s takes run / install /
# uninstall here, run / stop on Linux (mangos_classic_go.zsh has both ports).

Import-CustomCompletionFile 'mangos_classic_go'   # its tags, programs and packages; $mangosClassicCsApps

$mangosTbcGoMarkers = @('cmd/MoveMapGen/main.go', 'internal/scripts/outland')

# the maps of a 2.4.3 client worth a Tab: Classic's, then the ones of TBC
$mangosTbcGoMaps = [ordered]@{}
foreach ($id in $mangosClassicCsMaps.Keys) { $mangosTbcGoMaps[$id] = $mangosClassicCsMaps[$id] }
foreach ($id in $WowMapIds.Keys) { $mangosTbcGoMaps[$id] = $WowMapIds[$id] }
$mangosTbcGoDungeons = [ordered]@{
    '269' = 'The Black Morass'; '560' = 'Old Hillsbrad Foothills'; '543' = 'Hellfire Ramparts'
    '542' = 'The Blood Furnace'; '540' = 'The Shattered Halls'; '547' = 'The Slave Pens'
    '546' = 'The Underbog'; '545' = 'The Steamvault'; '557' = 'Mana-Tombs'; '558' = 'Auchenai Crypts'
    '556' = 'Sethekk Halls'; '555' = 'Shadow Labyrinth'; '554' = 'The Mechanar'; '553' = 'The Botanica'
    '552' = 'The Arcatraz'; '585' = 'Magisters'' Terrace'
}
foreach ($id in $mangosTbcGoDungeons.Keys) { $mangosTbcGoMaps[$id] = $mangosTbcGoDungeons[$id] }
Remove-Variable id

$mangosTbcGoApps = foreach ($app in $mangosClassicCsApps) {
    $copy = $app.Clone()
    $copy.Values = $app.Values.Clone()
    if ($copy.Values.ContainsKey('map')) { $copy.Values.map = $mangosTbcGoMaps }
    $copy
}

# go run's program is its package word: that one's args
$mangosTbcGoLoad = {
    param($spec, $ctx)
    $app = @{ Options = @(); Values = @{} }
    foreach ($word in $ctx.Words) {
        if ($word -notmatch '(?:^|[\\/])cmd[\\/](\w+)[\\/]?$') { continue }
        $name = $Matches[1]
        $known = $mangosTbcGoApps | Where-Object { $_.Name -eq $name }
        if ($known) { $app = @{ Options = $known.Options; Values = $known.Values; Positional = $known.Positional } }
        break
    }
    Set-CustomCompletionLoaded $spec $app
}

# go run / build (_runners.ps1) with this repo's tags and programs
$mangosTbcGoLaunchers = foreach ($launcher in New-GoLaunchers) {
    $launcher.Values = $launcher.Values.Clone()
    $launcher.Values.tags = $mangosClassicGoTags
    $launcher.Values.package = if ($launcher.Verb -eq 'build') { $mangosClassicGoPackages } else { $mangosClassicGoPrograms }
    $launcher
}

foreach ($app in $mangosTbcGoApps) {
    Register-CustomCompletion @{
        Title         = $app.Name
        Commands      = @($app.Name)
        ProjectMarker = $mangosTbcGoMarkers
        RequireRoot   = $true
        Options       = $app.Options
        Values        = $app.Values
        Positional    = $app.Positional
    }
}
Remove-Variable app

Register-CustomCompletion @{
    Title         = 'mangos-tbc-go'
    Commands      = @()
    ProjectMarker = $mangosTbcGoMarkers
    RequireRoot   = $true
    Options       = @()
    Values        = @{}
    Load          = $mangosTbcGoLoad
    Launchers     = @($mangosTbcGoLaunchers)
}
