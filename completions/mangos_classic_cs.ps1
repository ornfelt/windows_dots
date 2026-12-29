# mangos-classic-cs ({code_root_dir}/dev/cs/mangos-classic-cs), the C# port of CMaNGOS Classic: its
# servers and contrib tools, each as its exe and through dotnet run:
#
#   mangosd / realmd   .\artifacts\bin\mangosd\release\mangosd.exe -c <Tab>
#                      dotnet run -c Release --project src\Mangosd -- --<Tab>
#   ad                 .\artifacts\bin\ad\release\ad.exe -i <Tab>
#   vmap_extractor     .\artifacts\bin\vmap_extractor\release\vmap_extractor.exe -d <Tab>
#   vmap_assembler     .\artifacts\bin\vmap_assembler\release\vmap_assembler.exe <Tab>
#   MoveMapGen         .\artifacts\bin\MoveMapGen\release\MoveMapGen.exe --workdir <Tab>
#   dotnet build       dotnet build mangos-classic-cs.slnx -p:BUILD_PLAYERBOTS<Tab>
#
# The C++ servers and their other ports have exes of the same names with other args, so all of it
# completes only inside this project (or with a path into it on the line). The -p: switches and the
# projects are read from the tree. --s takes run / install / uninstall here, run / stop on Linux.

$mangosClassicCsSolution = 'mangos-classic-cs.slnx'
$mangosClassicCsMarkers = @($mangosClassicCsSolution, 'src/Mangosd/mangosd.csproj')
$mangosClassicCsService = [ordered]@{ run = 'run as a service'; install = 'install the service'; uninstall = 'remove the service' }

# the maps of a 1.12 client worth a Tab
$mangosClassicCsMaps = [ordered]@{
    '0' = 'Eastern Kingdoms'; '1' = 'Kalimdor'; '30' = 'Alterac Valley'; '489' = 'Warsong Gulch'
    '529' = 'Arathi Basin'; '33' = 'Shadowfang Keep'; '34' = 'The Stockade'
    '36' = 'The Deadmines'; '43' = 'Wailing Caverns'; '47' = 'Razorfen Kraul'
    '48' = 'Blackfathom Deeps'; '70' = 'Uldaman'; '90' = 'Gnomeregan'; '109' = 'The Sunken Temple'
    '129' = 'Razorfen Downs'; '189' = 'Scarlet Monastery'; '209' = 'Zul''Farrak'
    '229' = 'Blackrock Spire'; '230' = 'Blackrock Depths'; '289' = 'Scholomance'
    '329' = 'Stratholme'; '349' = 'Maraudon'; '389' = 'Ragefire Chasm'; '429' = 'Dire Maul'
    '249' = 'Onyxia''s Lair'; '309' = 'Zul''Gurub'; '409' = 'Molten Core'
    '469' = 'Blackwing Lair'; '509' = 'Ruins of Ahn''Qiraj'; '531' = 'Temple of Ahn''Qiraj'
    '533' = 'Naxxramas'; '369' = 'Deeprun Tram'
}

$mangosClassicCsApps = @(
    @{
        Name = 'mangosd'; Dir = 'src/Mangosd'
        Options = @(
            @{ Short = 'a'; Long = 'ahbot'; Arg = 'conf'; Help = 'the ahbot configuration file' }
            @{ Short = 'c'; Long = 'config'; Arg = 'conf'; Help = 'the configuration file (default mangosd.conf)' }
            @{ Short = 'p'; Long = 'aiplayerbot'; Arg = 'conf'; Help = 'the aiplayerbot configuration file (BUILD_PLAYERBOTS=ON)' }
            @{ Short = 'h'; Long = 'help'; Help = 'print the usage' }
            @{ Short = 'v'; Long = 'version'; Help = 'print the version and exit' }
            @{ Long = 's'; Arg = 'service'; Help = 'the service command' }
        )
        Values = @{ conf = '<file>'; service = $mangosClassicCsService }
    }
    @{
        Name = 'realmd'; Dir = 'src/Realmd'
        Options = @(
            @{ Short = 'c'; Long = 'config'; Arg = 'conf'; Help = 'the configuration file (default realmd.conf)' }
            @{ Short = 'h'; Long = 'help'; Help = 'print the usage' }
            @{ Short = 'v'; Long = 'version'; Help = 'print the version and exit' }
            @{ Long = 's'; Arg = 'service'; Help = 'the service command' }
        )
        Values = @{ conf = '<file>'; service = $mangosClassicCsService }
    }
    @{
        Name = 'ad'; Dir = 'contrib/Extractor'
        Options = @(
            @{ Short = 'i'; Arg = 'dir'; Help = 'the client dir (default the cwd)' }
            @{ Short = 'o'; Arg = 'dir'; Help = 'the output dir (default the cwd)' }
            @{ Short = 'e'; Arg = 'what'; Help = 'what to extract, a sum of 1 maps, 2 dbc, 4 cameras' }
            @{ Short = 'f'; Arg = 'ints'; Help = 'store heights as integers' }
        )
        Values = @{
            dir  = '<dir>'
            what = [ordered]@{
                '7' = 'all (the default)'; '1' = 'maps'; '2' = 'dbc'; '4' = 'cameras'
                '3' = 'maps and dbc'; '5' = 'maps and cameras'; '6' = 'dbc and cameras'
            }
            ints = [ordered]@{ '1' = 'smaller maps, some accuracy lost (the default)'; '0' = 'floats' }
        }
    }
    @{
        Name = 'vmap_extractor'; Dir = 'contrib/VmapExtractor'
        Options = @(
            @{ Short = 's'; Help = 'small size, ~500MB less vmap data (the default)' }
            @{ Short = 'l'; Help = 'large size, ~500MB more vmap data' }
            @{ Short = 'd'; Arg = 'dir'; Help = 'the client Data dir' }
            @{ Short = 'o'; Arg = 'dir'; Help = 'the output dir, Buildings is made in it (default the cwd)' }
            @{ Name = '-?'; Help = 'print the usage' }
        )
        Values = @{ dir = '<dir>' }
    }
    @{
        Name = 'vmap_assembler'; Dir = 'contrib/VmapAssembler'
        Options = @()
        Values = @{ dir = '<dir>' }
        Positional = @{ Arg = 'dir'; Max = 2 }   # the raw data dir (Buildings), the vmap dest dir
    }
    @{
        Name = 'MoveMapGen'; Dir = 'contrib/Mmap'
        Options = @(
            @{ Name = '--tile'; Arg = 'tile'; Help = 'build only this tile of the one map given, x,y from 0,0 to 63,63' }
            @{ Name = '--skipLiquid'; Help = 'leave the liquids out' }
            @{ Name = '--skipContinents'; Help = 'skip the maps 0 and 1' }
            @{ Name = '--skipJunkMaps'; Help = 'skip the unused and test maps' }
            @{ Name = '--skipBattlegrounds'; Help = 'skip the battlegrounds' }
            @{ Name = '--debug'; Help = 'write debug files for RecastDemo into meshes' }
            @{ Name = '--silent'; Help = 'no questions and no closing message' }
            @{ Name = '--offMeshInput'; Arg = 'file'; Help = 'the off mesh connections file (default offmesh.txt)' }
            @{ Name = '--configInputPath'; Arg = 'file'; Help = 'the json configuration file (default config.json)' }
            @{ Name = '--buildGameObjects'; Help = 'build the transport models too' }
            @{ Name = '--threads'; Arg = 'threads'; Help = 'the number of tiles built at once (default every core)' }
            @{ Name = '--workdir'; Arg = 'dir'; Help = 'the dir of maps, vmaps and mmaps (default the cwd)' }
            @{ Name = '-?'; Help = 'print the usage' }
            @{ Name = '-h'; Help = 'print the usage' }
        )
        Values = @{
            map     = $mangosClassicCsMaps
            file    = '<file>'
            dir     = '<dir>'
            threads = [ordered]@{ '1' = 'one tile at a time'; '2' = 'two tiles'; '4' = 'four tiles'; '8' = 'eight tiles'; '16' = 'sixteen tiles' }
        }
        Positional = @{ Arg = 'map'; Max = 10 }   # map ids (default every map)
    }
)

# The repo root above a root the engine found (a project's dir, or the repo root itself)
function Get-MangosClassicCsRoot {
    param([string]$Dir)
    while ($Dir) {
        if (Test-Path -LiteralPath (Join-Path $Dir $mangosClassicCsSolution)) { return $Dir }
        $Dir = Split-Path -Parent $Dir
    }
}

# -p:'s switches: the <NAME Condition="'$(NAME)' == ''">default</NAME> lines of
# src/Directory.Build.props, ON / OFF as in the CMake
$mangosClassicCsSwitches = {
    param($ctx)
    $root = Get-MangosClassicCsRoot $ctx.Root
    if (-not $root) { return }
    $props = Join-Path $root 'src/Directory.Build.props'
    if (-not (Test-Path -LiteralPath $props)) { return }
    Get-CustomCompletionCached "mangos-classic-cs-switches|$props" @($props) {
        foreach ($m in [regex]::Matches([IO.File]::ReadAllText($props), '<(\w+) Condition="''\$\(\1\)'' == ''''">(ON|OFF)</')) {
            foreach ($value in 'ON', 'OFF') {
                New-CompletionValue "$($m.Groups[1].Value)=$value" "build switch (default $($m.Groups[2].Value))"
            }
        }
    }
}

# A path of the repo, from the cwd when it is below it
function Get-MangosClassicCsPath {
    param([string]$Path, [string]$Cwd)
    $full = [IO.Path]::GetFullPath($Path)
    $below = $Cwd.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    if ($full.StartsWith($below, [StringComparison]::OrdinalIgnoreCase)) { $full.Substring($below.Length) } else { $full }
}

# The dirs of the projects with an exe (dotnet run)
$mangosClassicCsRunProjects = {
    param($ctx)
    $root = Get-MangosClassicCsRoot $ctx.Root
    if (-not $root) { return }
    foreach ($app in $mangosClassicCsApps) {
        New-CompletionValue (Get-MangosClassicCsPath (Join-Path $root $app.Dir) $ctx.Cwd) $app.Name
    }
}

# Every project dir and the solution (dotnet build)
$mangosClassicCsBuildProjects = {
    param($ctx)
    $root = Get-MangosClassicCsRoot $ctx.Root
    if (-not $root) { return }
    New-CompletionValue (Get-MangosClassicCsPath (Join-Path $root $mangosClassicCsSolution) $ctx.Cwd) 'every project'
    foreach ($file in Get-ChildItem -Path (Join-Path $root 'src/*/*.csproj'), (Join-Path $root 'contrib/*/*.csproj') -File) {
        New-CompletionValue (Get-MangosClassicCsPath $file.DirectoryName $ctx.Cwd) $file.BaseName
    }
}

# dotnet run / build (_runners.ps1) with this repo's switches and projects: build takes the project
# as a bare word
function New-MangosClassicCsLaunchers {
    foreach ($launcher in New-DotnetLaunchers) {
        $launcher.Values = $launcher.Values.Clone()
        $launcher.Values.property = $mangosClassicCsSwitches
        $launcher.Values.project = $mangosClassicCsRunProjects
        if ($launcher.Verb -eq 'build') {
            $launcher.Options = @($launcher.Options | Where-Object { $_.Long -ne 'project' })
            $launcher.Values.project = $mangosClassicCsBuildProjects
            $launcher.Positional = @{ Arg = 'project'; Max = 1 }
        }
        $launcher
    }
}

foreach ($app in $mangosClassicCsApps) {
    # the exe: the repo root is above it (artifacts\bin\<name>\<configuration>)
    Register-CustomCompletion @{
        Title         = $app.Name
        Commands      = @($app.Name)
        ProjectMarker = $mangosClassicCsMarkers
        RequireRoot   = $true
        Options       = $app.Options
        Values        = $app.Values
        Positional    = $app.Positional
    }
    # dotnet run in its dir or with --project <its dir>: the root found is the project's dir, which
    # tells the apps apart
    Register-CustomCompletion @{
        Title         = $app.Name
        Commands      = @()
        ProjectMarker = @("$($app.Name).csproj", "../../$mangosClassicCsSolution")
        RequireRoot   = $true
        Options       = $app.Options
        Values        = $app.Values
        Positional    = $app.Positional
        Launchers     = @(New-MangosClassicCsLaunchers)
    }
}
Remove-Variable app

# dotnet run / build elsewhere in the repo: no app yet, so no app args
Register-CustomCompletion @{
    Title         = 'mangos-classic-cs'
    Commands      = @()
    ProjectMarker = $mangosClassicCsMarkers
    RequireRoot   = $true
    Options       = @()
    Values        = @{}
    Launchers     = @(New-MangosClassicCsLaunchers)
}
