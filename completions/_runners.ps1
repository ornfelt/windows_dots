# Launchers: the commands that run an app without its exe, for a spec's Launchers (_lib.ps1).
# Each launcher reads what it offers from the project it is in (the root found above the cwd or
# a path on the line), so they work for any project of their kind:
#
#   New-DotnetLaunchers    dotnet run [-c ..] [-p:Prop=..] -- <app args>, dotnet build: the -p:
#                          properties the .csproj tests ('$(Name)' == 'true'), its frameworks
#   New-CargoLaunchers     cargo run [--release] [--features ..] -- <app args>, cargo build:
#                          Cargo.toml's [features] (comma separated) and [profile.*]
#   New-GoLaunchers        go run [-tags ..] . <app args>, go build: the //go:build tags
#   New-PythonLauncher -Script main.py   python main.py <app args> (python, python3, py)
#   New-PythonLauncher -Script foo.py -Named   only python ...foo.py <app args>: one script of a dir
#   New-NodeLauncher -Script foo.js   only node ...foo.js <app args>: one script of a dir
#   New-ScriptLauncher -Commands build -Options ...   a build script that runs the app after --
#
#   Register-CustomCompletion @{ ...; Launchers = @(New-DotnetLaunchers) }

# A comma separated list: the earlier parts kept, the last one completed from the names
function Get-CommaListValues {
    param([string]$Word, $Names)
    $head = ''
    if ($Word.Contains(',')) { $head = $Word.Substring(0, $Word.LastIndexOf(',') + 1) }
    $given = @($head.TrimEnd(',') -split ',' | Where-Object { $_ })
    foreach ($name in $Names) {
        if ($given -contains $name.Value) { continue }
        New-CompletionValue "$head$($name.Value)" $name.Help
    }
}

# --- dotnet --------------------------------------------------------------------------------------

# The .csproj of a root (the first one)
function Get-DotnetProjectFile {
    param([string]$Root)
    Get-ChildItem -LiteralPath $Root -Filter '*.csproj' -File -ErrorAction SilentlyContinue | Select-Object -First 1
}

# -p:'s properties: every '$(Name)' == 'true' / 'false' test of the .csproj, its default from a
# <Name Condition="'$(Name)' == ''">default</Name> line; Name=true and Name=false offered
$DotnetSkippedProperties = @('OS', 'Configuration', 'Platform', 'TargetFramework', 'RuntimeIdentifier')
$DotnetPropertyValues = {
    param($ctx)
    if (-not $ctx.Root) { return }
    $project = Get-DotnetProjectFile $ctx.Root
    if (-not $project) { return }
    $properties = Get-CustomCompletionCached "dotnet-props|$($project.FullName)" @($project.FullName) {
        $text = [IO.File]::ReadAllText($project.FullName)
        $defaults = @{}
        foreach ($m in [regex]::Matches($text, '<(\w+)\s+Condition="''\$\(\1\)''\s*==\s*''''">([^<]*)</\1>')) {
            $defaults[$m.Groups[1].Value] = $m.Groups[2].Value
        }
        $seen = @{}
        foreach ($m in [regex]::Matches($text, '''\$\((\w+)\)''\s*[!=]=\s*''(true|false)''')) {
            $name = $m.Groups[1].Value
            if ($seen[$name] -or $DotnetSkippedProperties -contains $name) { continue }
            $seen[$name] = $true
            $default = if ($defaults.ContainsKey($name)) { " (default $($defaults[$name]))" } else { '' }
            New-CompletionValue $name "csproj property$default"
        }
    }
    foreach ($property in $properties) {
        foreach ($value in 'true', 'false') {
            New-CompletionValue "$($property.Value)=$value" $property.Help
        }
    }
}

$DotnetFrameworks = {
    param($ctx)
    if (-not $ctx.Root) { return }
    $project = Get-DotnetProjectFile $ctx.Root
    if (-not $project) { return }
    $text = [IO.File]::ReadAllText($project.FullName)
    if ($text -match '<TargetFrameworks?>([^<]+)</TargetFrameworks?>') {
        foreach ($framework in $Matches[1] -split ';') { New-CompletionValue $framework.Trim() 'the csproj''s' }
    }
}

function New-DotnetLaunchers {
    $options = @(
        @{ Short = 'c'; Long = 'configuration'; Arg = 'configuration'; Help = 'the build configuration' }
        @{ Prefix = '-p:'; Arg = 'property'; Help = 'a csproj property, -p:Name=value'; Repeat = $true }
        @{ Short = 'f'; Long = 'framework'; Arg = 'framework'; Help = 'the target framework' }
        @{ Short = 'r'; Long = 'runtime'; Arg = 'runtime'; Help = 'the runtime identifier' }
        @{ Long = 'project'; Arg = 'project'; Help = 'the project file or dir (default: the cwd''s)' }
        @{ Long = 'no-build'; Help = 'no build before running' }
        @{ Long = 'no-restore'; Help = 'no restore before building' }
        @{ Short = 'v'; Long = 'verbosity'; Arg = 'verbosity'; Help = 'the MSBuild verbosity' }
    )
    $values = @{
        configuration = [ordered]@{ Debug = 'the default'; Release = 'optimized' }
        property      = $DotnetPropertyValues
        framework     = $DotnetFrameworks
        runtime       = [ordered]@{ 'win-x64' = 'Windows x64'; 'linux-x64' = 'Linux x64'; 'win-arm64' = 'Windows ARM64'; 'linux-arm64' = 'Linux ARM64' }
        project       = '<file>'
        verbosity     = [ordered]@{ q = 'quiet'; m = 'minimal'; n = 'normal'; d = 'detailed'; diag = 'diagnostic' }
    }
    @{ Commands = @('dotnet'); Verb = 'run'; Split = '--'; Options = $options; Values = $values }
    @{ Commands = @('dotnet'); Verb = 'build'; Options = @($options | Where-Object { $_.Long -ne 'no-build' }); Values = $values }
}

# --- cargo ---------------------------------------------------------------------------------------

# Cargo.toml's [features]: each name, its comment line above (else its list) as the help
$CargoFeatureNames = {
    param($ctx)
    if (-not $ctx.Root) { return }
    $toml = Join-Path $ctx.Root 'Cargo.toml'
    if (-not (Test-Path -LiteralPath $toml)) { return }
    Get-CustomCompletionCached "cargo-features|$toml" @($toml) {
        $inFeatures = $false
        $comment = ''
        foreach ($line in [IO.File]::ReadLines($toml)) {
            if ($line -match '^\s*\[(.+)\]\s*$') { $inFeatures = $Matches[1] -eq 'features'; continue }
            if (-not $inFeatures) { continue }
            if ($line -match '^\s*#\s?(.*)$') { $comment = $Matches[1]; continue }
            if ($line -match '^\s*([A-Za-z0-9_-]+)\s*=\s*(.*)$') {
                $name = $Matches[1]
                $help = if ($comment) { $comment } elseif ($Matches[2] -ne '[]') { $Matches[2] } else { 'feature' }
                if ($name -ne 'default') { New-CompletionValue $name $help }
                $comment = ''
            } else {
                $comment = ''
            }
        }
    }
}

$CargoFeatures = {
    param($ctx)
    Get-CommaListValues $ctx.Word @(& $CargoFeatureNames $ctx)
}

$CargoProfiles = {
    param($ctx)
    New-CompletionValue 'dev' 'the default (debug)'
    New-CompletionValue 'release' 'optimized'
    if (-not $ctx.Root) { return }
    $toml = Join-Path $ctx.Root 'Cargo.toml'
    if (-not (Test-Path -LiteralPath $toml)) { return }
    foreach ($line in [IO.File]::ReadLines($toml)) {
        if ($line -match '^\s*\[profile\.([A-Za-z0-9_-]+)\]' -and $Matches[1] -notin 'dev', 'release') {
            New-CompletionValue $Matches[1] 'Cargo.toml profile'
        }
    }
}

function New-CargoLaunchers {
    $options = @(
        @{ Short = 'r'; Long = 'release'; Help = 'the release profile' }
        @{ Long = 'profile'; Arg = 'profile'; Help = 'a build profile' }
        @{ Short = 'F'; Long = 'features'; Arg = 'features'; Help = 'Cargo.toml features, comma separated' }
        @{ Long = 'no-default-features'; Help = 'without the default features' }
        @{ Long = 'all-features'; Help = 'every feature' }
        @{ Long = 'bin'; Arg = 'bin'; Help = 'the binary target' }
        @{ Long = 'example'; Arg = 'example'; Help = 'an example target' }
        @{ Long = 'target'; Arg = 'triple'; Help = 'the target triple' }
        @{ Short = 'j'; Long = 'jobs'; Arg = 'jobs'; Help = 'parallel jobs' }
        @{ Long = 'manifest-path'; Arg = 'manifest'; Help = 'the Cargo.toml (default: the cwd''s)' }
        @{ Short = 'q'; Long = 'quiet'; Help = 'no cargo output' }
        @{ Short = 'v'; Long = 'verbose'; Help = 'more cargo output'; Repeat = $true }
        @{ Long = 'locked'; Help = 'Cargo.lock as it is' }
        @{ Long = 'offline'; Help = 'no network' }
    )
    $values = @{
        profile  = $CargoProfiles
        features = $CargoFeatures
        triple   = [ordered]@{ 'x86_64-pc-windows-msvc' = 'Windows x64'; 'x86_64-unknown-linux-gnu' = 'Linux x64' }
        jobs     = [ordered]@{ '1' = 'one'; '4' = 'four'; '8' = 'eight' }
        manifest = '<file>'
    }
    @{ Commands = @('cargo'); Verb = 'run'; Split = '--'; Options = $options; Values = $values }
    @{ Commands = @('cargo'); Verb = 'build'; Options = $options; Values = $values }
}

# --- go ------------------------------------------------------------------------------------------

# the GOOS / GOARCH / toolchain names of //go:build lines, not tags a build passes
$GoImplicitTags = @('windows', 'linux', 'darwin', 'freebsd', 'unix', 'amd64', 'arm64', '386', 'arm', 'cgo', 'ignore', 'gc', 'gccgo')

# The tags of the root's //go:build lines (and its subdirs' one level down)
$GoTagNames = {
    param($ctx)
    if (-not $ctx.Root) { return }
    Get-CustomCompletionCached "go-tags|$($ctx.Root)" @($ctx.Root) {
        $counts = @{}
        $files = @(Get-ChildItem -LiteralPath $ctx.Root -Filter '*.go' -File) +
            @(Get-ChildItem -LiteralPath $ctx.Root -Directory | ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Filter '*.go' -File })
        foreach ($file in $files) {
            foreach ($line in [IO.File]::ReadLines($file.FullName) | Select-Object -First 5) {
                if ($line -notmatch '^//go:build (.*)$') { continue }
                foreach ($tag in [regex]::Matches($Matches[1], '[A-Za-z_][A-Za-z0-9_.]*')) {
                    if ($GoImplicitTags -notcontains $tag.Value) { $counts[$tag.Value] = 1 + [int]$counts[$tag.Value] }
                }
            }
        }
        foreach ($tag in $counts.Keys | Sort-Object) { New-CompletionValue $tag "build tag ($($counts[$tag]) files)" }
    }
}

$GoTags = {
    param($ctx)
    Get-CommaListValues $ctx.Word @(& $GoTagNames $ctx)
}

function New-GoLaunchers {
    $options = @(
        @{ Name = '-tags'; Arg = 'tags'; Help = 'build tags, comma separated' }
        @{ Name = '-race'; Help = 'the race detector' }
        @{ Name = '-v'; Help = 'print the packages built' }
        @{ Name = '-a'; Help = 'rebuild everything' }
        @{ Name = '-trimpath'; Help = 'no file system paths in the binary' }
        @{ Name = '-ldflags'; Arg = 'flags'; Help = 'the linker flags' }
        @{ Name = '-gcflags'; Arg = 'flags'; Help = 'the compiler flags' }
        @{ Name = '-mod'; Arg = 'mod'; Help = 'the module download mode' }
    )
    $values = @{
        tags    = $GoTags
        flags   = [ordered]@{ '-s -w' = 'strip the symbols'; 'all=-N -l' = 'no optimizations (gcflags, for a debugger)' }
        mod     = [ordered]@{ readonly = 'readonly'; vendor = 'vendor'; mod = 'mod' }
        package = [ordered]@{ '.' = 'the package in the cwd' }
    }
    @{ Commands = @('go'); Verb = 'run'; Split = 'Positional'; Options = $options; Values = $values
       Positional = @{ Arg = 'package'; Max = 1 } }
    @{ Commands = @('go'); Verb = 'build'; Values = $values; Positional = @{ Arg = 'package'; Max = 1 }
       Options = @($options) + @(@{ Name = '-o'; Arg = 'output'; Help = 'the output file' }) }
}

# --- python --------------------------------------------------------------------------------------

# -Named: only a line that runs a script of that name (one of several scripts in a dir, run from
# anywhere): python's own completion stays for the script word and every other script
function New-PythonLauncher {
    param([string]$Script = 'main.py', [switch]$Named)
    if ($Named) {
        $launcher = New-PythonLauncher -Script $Script
        $launcher.Script = $Script
        return $launcher
    }
    $scriptValues = {
        param($ctx)
        if (-not $ctx.Root) { return }
        $path = Join-Path $ctx.Root $Script
        $relative = if ($ctx.Root -eq $ctx.Cwd) { $Script } else { Resolve-Path -LiteralPath $path -Relative }
        New-CompletionValue $relative 'the app''s script'
    }.GetNewClosure()
    @{
        Commands   = @('python', 'python3', 'py')
        Split      = 'Positional'
        Positional = @{ Arg = 'script'; Max = 1 }
        Options    = @(
            @{ Name = '-u'; Help = 'unbuffered output' }
            @{ Name = '-O'; Help = 'no asserts' }
            @{ Name = '-B'; Help = 'no .pyc files' }
            @{ Name = '-X'; Arg = 'xoption'; Help = 'an implementation option'; Repeat = $true }
        )
        Values     = @{
            script  = $scriptValues
            xoption = [ordered]@{ dev = 'the development mode'; utf8 = 'UTF-8 mode'; importtime = 'print import times' }
        }
    }
}

# --- node ----------------------------------------------------------------------------------------

# Only a line that runs a script of that name (node scripts\foo.js): node's own completion stays
# for the script word and every other script
function New-NodeLauncher {
    param([Parameter(Mandatory)][string]$Script)
    @{
        Commands   = @('node')
        Split      = 'Positional'
        Positional = @{ Arg = 'script'; Max = 1 }
        Options    = @()
        Values     = @{}
        Script     = $Script
    }
}

# --- a build script ------------------------------------------------------------------------------

# A script that builds and runs the app, its args after --: its own options and values given.
# Only the script under the project root completes so (not a my_scripts one of the same name)
function New-ScriptLauncher {
    param([string[]]$Commands, $Options, [hashtable]$Values = @{})
    @{ Commands = $Commands; Split = '--'; Options = $Options; Values = $Values; ExeInRoot = $true }
}
