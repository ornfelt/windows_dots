# trinitycore-cs ({code_root_dir}/dev/cs/trinitycore-cs), the C# port of TrinityCore 3.3.5 with
# NPCBots: its servers and tools as their exes and through dotnet run / build:
#
#   .\artifacts\bin\authserver\release\authserver.exe -c <Tab>
#   .\artifacts\bin\worldserver\release\worldserver.exe --<Tab>
#   .\artifacts\bin\vmap4assembler\release\vmap4assembler.exe <Tab>   <raw data dir> <vmap dest dir>
#   dotnet run -c Release --project src\Authserver -- --<Tab>
#   dotnet run -c Release --project src\Worldserver -- -s <Tab>
#   dotnet run -c Release --project src\Tools\Vmap4Assembler -- <Tab>
#   dotnet run -c Release --project src\Tools\MapExtractor -- -<Tab>
#   dotnet run -c Release --project src\Tools\Vmap4Extractor -- -d <Tab>
#   .\artifacts\bin\mmaps_generator\release\mmaps_generator.exe --skipLiquid <Tab>
#   dotnet run -c Release --project src\Tools\MmapsGenerator -- <Tab>        the map ids
#   dotnet build trinitycore-cs.slnx -p:ENABLE_NPCBOTS<Tab>     the build switches (CMake options)
#   dotnet build <Tab>                                         the projects and the solution
#
# The C++ builds and the other ports have an authserver and a worldserver too, so all of it
# completes only inside this tree (RequireRoot). The server args are in _trinitycore.ps1 (-s /
# --service is Windows only); worldserver takes the same ones as authserver (run 107 of the port,
# its Main.cpp), with worldserver.conf / worldserver.conf.d as the defaults. vmap4assembler (the
# tools, group 19 of the port) takes two optional dirs, the raw data from vmap4extractor
# (default Buildings) and the output (default vmaps), as its C++ VMapAssembler.cpp does.
# mapextractor takes the -i / -o / -e / -f / -h of its C++ System.cpp (HandleArgs), as the
# trinitycore-rs one does. vmap4extractor takes the -s / -l / -d / -? of its C++ vmapexport.cpp
# (processArgv): each a whole word, -d's dir in the next one. mmaps_generator takes the --options of
# its C++ PathGenerator.cpp (handleArgs, a value in the next word) and a map id, as the
# trinitycore-rs one does.

$trinityCoreCsSolution = 'trinitycore-cs.slnx'
$trinityCoreCsMarkers = @($trinityCoreCsSolution, 'src/Authserver/authserver.csproj')
# the projects with an exe: name -> dir
$trinityCoreCsApps = [ordered]@{ authserver = 'src/Authserver'; worldserver = 'src/Worldserver'; vmap4assembler = 'src/Tools/Vmap4Assembler'; mapextractor = 'src/Tools/MapExtractor'; vmap4extractor = 'src/Tools/Vmap4Extractor'; mmaps_generator = 'src/Tools/MmapsGenerator' }

# vmap4assembler's args: [<raw data dir> [<vmap dest dir>]]
$trinityCoreCsAssemblerPositional = @(@{ Arg = 'src'; Max = 1 }, @{ Arg = 'dest'; Max = 1 })
$trinityCoreCsAssemblerValues = @{ src = '<dir>'; dest = '<dir>' }

# mapextractor's args: System.cpp's HandleArgs (a value in the next word)
$trinityCoreCsMapExtractorOptions = @(
    @{ Short = 'i'; Arg = 'dir'; Help = 'the client dir (default the cwd)' }
    @{ Short = 'o'; Arg = 'dir'; Help = 'the output dir (default the cwd)' }
    @{ Short = 'e'; Arg = 'what'; Help = 'what to extract, a sum of 1 maps, 2 dbc, 4 cameras' }
    @{ Short = 'f'; Arg = 'ints'; Help = 'store heights as integers' }
    @{ Short = 'h'; Help = 'print the usage' }
)
$trinityCoreCsMapExtractorValues = @{
    dir  = '<dir>'
    what = [ordered]@{
        '7' = 'all (the default)'; '1' = 'maps'; '2' = 'dbc'; '4' = 'cameras'
        '3' = 'maps and dbc'; '5' = 'maps and cameras'; '6' = 'dbc and cameras'
    }
    ints = [ordered]@{ '1' = 'smaller maps, some accuracy lost (the default)'; '0' = 'floats' }
}

# vmap4extractor's args: vmapexport.cpp's processArgv (literal words, -d's value in the next word)
$trinityCoreCsVmapExtractorOptions = @(
    @{ Name = '-s'; Help = 'small size, ~500MB less vmap data (the default)' }
    @{ Name = '-l'; Help = 'large size, ~500MB more vmap data (might contain more details)' }
    @{ Name = '-d'; Arg = 'dir'; Help = 'the client dir (the vector data source)' }
    @{ Name = '-?'; Help = 'print the usage' }
)
$trinityCoreCsVmapExtractorValues = @{ dir = '<dir>' }

# mmaps_generator's args: PathGenerator.cpp's handleArgs (literal words, a value in the next word;
# every true / false option takes the word) and the map id (default every map)
$trinityCoreCsMmapsGeneratorOptions = @(
    @{ Name = '--maxAngle'; Arg = 'degrees'; Help = 'the steepest walkable slope, 0 to 90 degrees (default 55)' }
    @{ Name = '--maxAngleNotSteep'; Arg = 'degrees'; Help = 'the steepest slope that is not steep, 0 to 90 degrees (default 55)' }
    @{ Name = '--threads'; Arg = 'threads'; Help = 'the number of tiles built at once (default the CPU cores)' }
    @{ Name = '--file'; Arg = 'file'; Help = 'build the tile of this mesh file' }
    @{ Name = '--tile'; Arg = 'tile'; Help = 'build only this tile of the map given, x,y from 0,0 to 63,63' }
    @{ Name = '--skipLiquid'; Arg = 'bool'; Help = 'leave the liquids out (default false)' }
    @{ Name = '--skipContinents'; Arg = 'bool'; Help = 'skip the maps 0, 1, 530 and 571 (default false)' }
    @{ Name = '--skipJunkMaps'; Arg = 'bool'; Help = 'skip the unused and test maps (default true)' }
    @{ Name = '--skipBattlegrounds'; Arg = 'bool'; Help = 'skip the battlegrounds (default false)' }
    @{ Name = '--debugOutput'; Arg = 'bool'; Help = 'write debug files for RecastDemo into meshes (default false)' }
    @{ Name = '--bigBaseUnit'; Arg = 'bool'; Help = 'a bigger base unit, for a smaller mesh (default false)' }
    @{ Name = '--silent'; Help = 'no questions and no closing message' }
    @{ Name = '--offMeshInput'; Arg = 'file'; Help = 'the off mesh connections file' }
    @{ Name = '--allowDebug'; Help = 'run a Debug build anyway (hours)' }
    @{ Name = '--help'; Help = 'print the readme' }
    @{ Name = '-?'; Help = 'print the readme' }
)
# _wow.ps1's maps are the TBC ones
$trinityCoreCsMaps = [ordered]@{ '571' = 'Northrend' }
foreach ($id in $WowMapIds.Keys) { $trinityCoreCsMaps[[string]$id] = $WowMapIds[[string]$id] }
$trinityCoreCsMaps += [ordered]@{
    '607' = 'Strand of the Ancients'; '628' = 'Isle of Conquest'; '617' = 'Dalaran Arena'; '618' = 'The Ring of Valor'
    '533' = 'Naxxramas'; '603' = 'Ulduar'; '615' = 'The Obsidian Sanctum'; '616' = 'The Eye of Eternity'
    '624' = 'Vault of Archavon'; '631' = 'Icecrown Citadel'; '649' = 'Trial of the Crusader'; '724' = 'The Ruby Sanctum'
}
Remove-Variable id
$trinityCoreCsMmapsGeneratorValues = @{
    degrees = [ordered]@{ '45' = ''; '50' = ''; '55' = 'the default'; '60' = ''; '70' = '' }
    threads = [ordered]@{ '1' = ''; '2' = ''; '4' = ''; '8' = ''; '16' = '' }
    file    = '<file>'
    bool    = [ordered]@{ 'true' = ''; 'false' = '' }
    map     = $trinityCoreCsMaps
}
$trinityCoreCsMmapsGeneratorPositional = @{ Arg = 'map'; Max = 1 }

# The repo root above a root the engine found (a project's dir, or the repo root itself)
function Get-TrinityCoreCsRoot {
    param([string]$Dir)
    while ($Dir) {
        if (Test-Path -LiteralPath (Join-Path $Dir $trinityCoreCsSolution)) { return $Dir }
        $Dir = Split-Path -Parent $Dir
    }
}

# A path of the repo, from the cwd when it is below it
function Get-TrinityCoreCsPath {
    param([string]$Path, [string]$Cwd)
    $full = [IO.Path]::GetFullPath($Path)
    $below = $Cwd.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    if ($full.StartsWith($below, [StringComparison]::OrdinalIgnoreCase)) { $full.Substring($below.Length) } else { $full }
}

# -p:'s switches: the <NAME Condition="'$(NAME)' == ''">default</NAME> lines of src/Directory.Build.props
# (the CMake options and ENABLE_NPCBOTS), each with the values the checks of src/Directory.Build.targets
# allow: an IsMatch('$(NAME)', '^(a|b)$') list, or the '$(NAME)' != 'a' And ... values
$trinityCoreCsSwitches = {
    param($ctx)
    $root = Get-TrinityCoreCsRoot $ctx.Root
    if (-not $root) { return }
    $props = Join-Path $root 'src/Directory.Build.props'
    $targets = Join-Path $root 'src/Directory.Build.targets'
    if (-not (Test-Path -LiteralPath $props)) { return }
    $files = @($props, $targets | Where-Object { Test-Path -LiteralPath $_ })
    Get-CustomCompletionCached "trinitycore-cs-switches|$props" $files {
        $checks = if (Test-Path -LiteralPath $targets) { [IO.File]::ReadAllText($targets) } else { '' }
        foreach ($m in [regex]::Matches([IO.File]::ReadAllText($props), '<(\w+) Condition="''\$\(\1\)'' == ''''">([^<$]*)</')) {
            $name = $m.Groups[1].Value
            $default = $m.Groups[2].Value
            $escaped = [regex]::Escape($name)
            $list = [regex]::Match($checks, 'IsMatch\(''\$\(' + $escaped + '\)'', ''\^\(([^)]*)\)\$''\)')
            $values = if ($list.Success) { $list.Groups[1].Value -split '\|' }
                      else { @([regex]::Matches($checks, '''\$\(' + $escaped + '\)'' != ''([^'']*)''') | ForEach-Object { $_.Groups[1].Value }) }
            if (-not $values) { $values = @($default) }
            foreach ($value in $values) {
                New-CompletionValue "$name=$value" "build switch (default $default)"
            }
        }
    }
}

# The dirs of the projects with an exe (dotnet run)
$trinityCoreCsRunProjects = {
    param($ctx)
    $root = Get-TrinityCoreCsRoot $ctx.Root
    if (-not $root) { return }
    foreach ($app in $trinityCoreCsApps.GetEnumerator()) {
        New-CompletionValue (Get-TrinityCoreCsPath (Join-Path $root $app.Value) $ctx.Cwd) $app.Key
    }
}

# Every project dir and the solution (dotnet build)
$trinityCoreCsBuildProjects = {
    param($ctx)
    $root = Get-TrinityCoreCsRoot $ctx.Root
    if (-not $root) { return }
    New-CompletionValue (Get-TrinityCoreCsPath (Join-Path $root $trinityCoreCsSolution) $ctx.Cwd) 'every project'
    foreach ($file in Get-ChildItem -Path (Join-Path $root 'src/*/*.csproj'), (Join-Path $root 'src/Tools/*/*.csproj') -File -ErrorAction SilentlyContinue) {
        New-CompletionValue (Get-TrinityCoreCsPath $file.DirectoryName $ctx.Cwd) $file.BaseName
    }
}

# dotnet run / build (_runners.ps1) with this repo's switches and projects: build takes the project
# as a bare word
function New-TrinityCoreCsLaunchers {
    foreach ($launcher in New-DotnetLaunchers) {
        $launcher.Values = $launcher.Values.Clone()
        $launcher.Values.property = $trinityCoreCsSwitches
        $launcher.Values.project = $trinityCoreCsRunProjects
        if ($launcher.Verb -eq 'build') {
            $launcher.Options = @($launcher.Options | Where-Object { $_.Long -ne 'project' })
            $launcher.Values.project = $trinityCoreCsBuildProjects
            $launcher.Positional = @{ Arg = 'project'; Max = 1 }
        }
        $launcher
    }
}

# the exe: the repo root is above it (artifacts\bin\authserver\<configuration>)
Register-CustomCompletion @{
    Title         = 'authserver (trinitycore-cs)'
    Commands      = @('authserver')
    ProjectMarker = $trinityCoreCsMarkers
    RequireRoot   = $true
    Options       = $TrinityCoreServerOptions
    Values        = $TrinityCoreServerValues
}

# dotnet run in src\Authserver or with --project src\Authserver: the root found is the project's dir
Register-CustomCompletion @{
    Title         = 'authserver (trinitycore-cs)'
    Commands      = @()
    ProjectMarker = @('authserver.csproj', "../../$trinityCoreCsSolution")
    RequireRoot   = $true
    Options       = $TrinityCoreServerOptions
    Values        = $TrinityCoreServerValues
    Launchers     = @(New-TrinityCoreCsLaunchers)
}

# the same two for worldserver (artifacts\bin\worldserver\<configuration>, src\Worldserver)
Register-CustomCompletion @{
    Title         = 'worldserver (trinitycore-cs)'
    Commands      = @('worldserver')
    ProjectMarker = $trinityCoreCsMarkers
    RequireRoot   = $true
    Options       = $TrinityCoreWorldServerOptions
    Values        = $TrinityCoreServerValues
}

Register-CustomCompletion @{
    Title         = 'worldserver (trinitycore-cs)'
    Commands      = @()
    ProjectMarker = @('worldserver.csproj', "../../$trinityCoreCsSolution")
    RequireRoot   = $true
    Options       = $TrinityCoreWorldServerOptions
    Values        = $TrinityCoreServerValues
    Launchers     = @(New-TrinityCoreCsLaunchers)
}

# vmap4assembler as the exe (artifacts\bin\vmap4assembler\<configuration>) and through dotnet run in
# src\Tools\Vmap4Assembler
Register-CustomCompletion @{
    Title         = 'vmap4assembler (trinitycore-cs)'
    Commands      = @('vmap4assembler')
    ProjectMarker = $trinityCoreCsMarkers
    RequireRoot   = $true
    Options       = @()
    Values        = $trinityCoreCsAssemblerValues
    Positional    = $trinityCoreCsAssemblerPositional
}

Register-CustomCompletion @{
    Title         = 'vmap4assembler (trinitycore-cs)'
    Commands      = @()
    ProjectMarker = @('vmap4assembler.csproj', "../../../$trinityCoreCsSolution")
    RequireRoot   = $true
    Options       = @()
    Values        = $trinityCoreCsAssemblerValues
    Positional    = $trinityCoreCsAssemblerPositional
    Launchers     = @(New-TrinityCoreCsLaunchers)
}

# mapextractor as the exe (artifacts\bin\mapextractor\<configuration>) and through dotnet run in
# src\Tools\MapExtractor
Register-CustomCompletion @{
    Title         = 'mapextractor (trinitycore-cs)'
    Commands      = @('mapextractor')
    ProjectMarker = $trinityCoreCsMarkers
    RequireRoot   = $true
    Options       = $trinityCoreCsMapExtractorOptions
    Values        = $trinityCoreCsMapExtractorValues
}

Register-CustomCompletion @{
    Title         = 'mapextractor (trinitycore-cs)'
    Commands      = @()
    ProjectMarker = @('mapextractor.csproj', "../../../$trinityCoreCsSolution")
    RequireRoot   = $true
    Options       = $trinityCoreCsMapExtractorOptions
    Values        = $trinityCoreCsMapExtractorValues
    Launchers     = @(New-TrinityCoreCsLaunchers)
}

# vmap4extractor as the exe (artifacts\bin\vmap4extractor\<configuration>) and through dotnet run in
# src\Tools\Vmap4Extractor
Register-CustomCompletion @{
    Title         = 'vmap4extractor (trinitycore-cs)'
    Commands      = @('vmap4extractor')
    ProjectMarker = $trinityCoreCsMarkers
    RequireRoot   = $true
    Options       = $trinityCoreCsVmapExtractorOptions
    Values        = $trinityCoreCsVmapExtractorValues
}

Register-CustomCompletion @{
    Title         = 'vmap4extractor (trinitycore-cs)'
    Commands      = @()
    ProjectMarker = @('vmap4extractor.csproj', "../../../$trinityCoreCsSolution")
    RequireRoot   = $true
    Options       = $trinityCoreCsVmapExtractorOptions
    Values        = $trinityCoreCsVmapExtractorValues
    Launchers     = @(New-TrinityCoreCsLaunchers)
}

# mmaps_generator as the exe (artifacts\bin\mmaps_generator\<configuration>) and through dotnet run in
# src\Tools\MmapsGenerator
Register-CustomCompletion @{
    Title         = 'mmaps_generator (trinitycore-cs)'
    Commands      = @('mmaps_generator')
    ProjectMarker = $trinityCoreCsMarkers
    RequireRoot   = $true
    Options       = $trinityCoreCsMmapsGeneratorOptions
    Values        = $trinityCoreCsMmapsGeneratorValues
    Positional    = $trinityCoreCsMmapsGeneratorPositional
}

Register-CustomCompletion @{
    Title         = 'mmaps_generator (trinitycore-cs)'
    Commands      = @()
    ProjectMarker = @('mmaps_generator.csproj', "../../../$trinityCoreCsSolution")
    RequireRoot   = $true
    Options       = $trinityCoreCsMmapsGeneratorOptions
    Values        = $trinityCoreCsMmapsGeneratorValues
    Positional    = $trinityCoreCsMmapsGeneratorPositional
    Launchers     = @(New-TrinityCoreCsLaunchers)
}

# dotnet run / build elsewhere in the repo: no app, so no app args
Register-CustomCompletion @{
    Title         = 'trinitycore-cs'
    Commands      = @()
    ProjectMarker = $trinityCoreCsMarkers
    RequireRoot   = $true
    Options       = @()
    Values        = @{}
    Launchers     = @(New-TrinityCoreCsLaunchers)
}
