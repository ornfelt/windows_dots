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
# (processArgv): each a whole word, -d's dir in the next one.

$trinityCoreCsSolution = 'trinitycore-cs.slnx'
$trinityCoreCsMarkers = @($trinityCoreCsSolution, 'src/Authserver/authserver.csproj')
# the projects with an exe: name -> dir
$trinityCoreCsApps = [ordered]@{ authserver = 'src/Authserver'; worldserver = 'src/Worldserver'; vmap4assembler = 'src/Tools/Vmap4Assembler'; mapextractor = 'src/Tools/MapExtractor'; vmap4extractor = 'src/Tools/Vmap4Extractor' }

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

# mapextractor as the exe (artifactsin\mapextractor\<configuration>) and through dotnet run in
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
