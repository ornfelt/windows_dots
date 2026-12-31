# mangos-classic-go ({code_root_dir}/dev/go/mangos-classic-go), the Go port of CMaNGOS Classic: go
# build / run in the checkout and the exes in bin\:
#
#   go build -tags <Tab> -o bin/ ./cmd/...     the build tags of internal/buildopt (the CMake options)
#   go build <Tab>                             ./cmd/... and the programs in cmd/
#   go run ./cmd/ad -<Tab>                     that program's args
#   .\bin\mangosd.exe -c <Tab>
#
# The programs' own args are those of the C# port (mangos_classic_cs.ps1), the C++'s. Their names are
# those of the C++ servers and the other ports too, so all of it completes only inside this project (or
# with a path into it on the line). --s takes run / install / uninstall here, run / stop on Linux.

Import-CustomCompletionFile 'mangos_classic_cs'   # $mangosClassicCsApps

# mangos-tbc-go (mangos_tbc_go.ps1) has the same layout: the second one is a file that only Classic has
$mangosClassicGoMarkers = @('cmd/MoveMapGen/main.go', 'internal/game/globals_object_mgr_honor.go')

# -tags: a pair of files in internal/buildopt per CMake option, whose //go:build line has the tag, negated
# in the file without it. refused.go holds the tags that stop the build
$mangosClassicGoTagNames = {
    param($ctx)
    $dir = Join-Path $ctx.Root 'internal/buildopt'
    $files = @(Get-ChildItem -LiteralPath $dir -Filter '*.go' -File | Where-Object { $_.Name -ne 'refused.go' })
    Get-CustomCompletionCached "mangos-classic-go-tags|$dir" @(@($dir) + $files.FullName) {
        foreach ($file in $files) {
            $text = [IO.File]::ReadAllText($file.FullName)
            if ($text -notmatch '(?m)^//go:build ([a-z0-9_]+)') { continue }
            $tag = $Matches[1]
            $about = if ($text -match 'mirrors (?:the )?([^,.\r\n]*)') { $Matches[1] } else { 'build tag' }
            if ($tag -like 'no_*') { $about = "turns off the $about" }
            if ($tag -match '^client_build_(.+)') { $about = "client $($Matches[1].Replace('_', '.'))" }   # vmangos-go
            New-CompletionValue $tag $about
        }
    }
}
$mangosClassicGoTags = {
    param($ctx)
    Get-CommaListValues $ctx.Word @(& $mangosClassicGoTagNames $ctx)
}

$mangosClassicGoPrograms = {
    param($ctx)
    foreach ($dir in Get-ChildItem -LiteralPath (Join-Path $ctx.Root 'cmd') -Directory) {
        New-CompletionValue "./cmd/$($dir.Name)" $dir.Name
    }
}

$mangosClassicGoPackages = {
    param($ctx)
    New-CompletionValue './cmd/...' 'every program'
    & $mangosClassicGoPrograms $ctx
}

# go run's program is its package word: that one's args
$mangosClassicGoLoad = {
    param($spec, $ctx)
    $app = @{ Options = @(); Values = @{} }
    foreach ($word in $ctx.Words) {
        if ($word -notmatch '(?:^|[\\/])cmd[\\/](\w+)[\\/]?$') { continue }
        $name = $Matches[1]
        $known = $mangosClassicCsApps | Where-Object { $_.Name -eq $name }
        if ($known) { $app = @{ Options = $known.Options; Values = $known.Values; Positional = $known.Positional } }
        break
    }
    Set-CustomCompletionLoaded $spec $app
}

# go run / build (_runners.ps1) with this repo's tags and programs
$mangosClassicGoLaunchers = foreach ($launcher in New-GoLaunchers) {
    $launcher.Values = $launcher.Values.Clone()
    $launcher.Values.tags = $mangosClassicGoTags
    $launcher.Values.package = if ($launcher.Verb -eq 'build') { $mangosClassicGoPackages } else { $mangosClassicGoPrograms }
    $launcher
}

foreach ($app in $mangosClassicCsApps) {
    Register-CustomCompletion @{
        Title         = $app.Name
        Commands      = @($app.Name)
        ProjectMarker = $mangosClassicGoMarkers
        RequireRoot   = $true
        Options       = $app.Options
        Values        = $app.Values
        Positional    = $app.Positional
    }
}
Remove-Variable app

Register-CustomCompletion @{
    Title         = 'mangos-classic-go'
    Commands      = @()
    ProjectMarker = $mangosClassicGoMarkers
    RequireRoot   = $true
    Options       = @()
    Values        = @{}
    Load          = $mangosClassicGoLoad
    Launchers     = @($mangosClassicGoLaunchers)
}
