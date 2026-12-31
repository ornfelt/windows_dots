# copy_runtime_data.py of the server ports in {code_root_dir}/dev/cs, dev/rs and dev/go (vmangos, MangosZero,
# CMaNGOS Classic and TBC, AzerothCore, TrinityCore): copies the confs and the extracted data from a
# C++ build. One completion for all of them, each script's options and sets read from its own source:
#
#   python copy_runtime_data.py --<Tab>
#   python copy_runtime_data.py --sets conf,<Tab>      the sets, and the groups conf / data
#   python copy_runtime_data.py --profile <Tab>        core, npcbots, playerbots (azerothcore-wotlk-rs;
#                                                      --profiles, a list, in azerothcore-wotlk-cs)
#   python "$env:code_root_dir\dev\rs\trinitycore-rs\copy_runtime_data.py" --<Tab>   from any dir
#
# The .zsh twin is copy_runtime_data.zsh.

$copyRuntimeDataScript = 'copy_runtime_data.py'

# The names of the script's sets or profiles: its SET_X = "x" / PROFILE_X = "x" constants, which every
# one of the scripts has (their ALL_SETS and ALL_PROFILES are expressions of several shapes)
function New-CopyRuntimeDataNames {
    param([string]$Script, [string]$Prefix, [switch]$List)
    {
        param($ctx)
        if (-not $ctx.Root) { return }
        $file = Join-Path $ctx.Root $Script
        $names = @(Get-CustomCompletionCached "copy_runtime_data|$file|$Prefix" @($file) {
            foreach ($found in [regex]::Matches([IO.File]::ReadAllText($file), "(?m)^$Prefix(?<name>\w+)\s*=\s*[""'](?<value>[^""']+)[""']")) {
                $help = if ($found.Groups['name'].Value -like 'GROUP_*') { 'every set of this group' } else { '' }
                New-CompletionValue $found.Groups['value'].Value $help
            }
        })
        if ($List) { Get-CommaListValues $ctx.Word $names } else { $names }
    }.GetNewClosure()
}

$copyRuntimeDataSets = New-CopyRuntimeDataNames $copyRuntimeDataScript 'SET_' -List

Register-CustomCompletion @{
    Title         = 'copy_runtime_data'
    Commands      = @('copy_runtime_data')
    ProjectMarker = @($copyRuntimeDataScript)
    RequireRoot   = $true
    Launchers     = @(New-PythonLauncher -Script $copyRuntimeDataScript -Named)
    Source        = $copyRuntimeDataScript
    SourceInRoot  = $true
    Load          = $ScriptSpecLoad
    GivenHelp     = @{}
    GivenValues   = @{
        source_positional = '<dir>'
        sets              = $copyRuntimeDataSets
        skip              = $copyRuntimeDataSets
        profiles          = New-CopyRuntimeDataNames $copyRuntimeDataScript 'PROFILE_' -List
        profile           = New-CopyRuntimeDataNames $copyRuntimeDataScript 'PROFILE_'
        # the dirs under dbc/ that vmangos' extractors write, by their client build
        'client-build'    = [ordered]@{
            '5875' = '1.12.1 (the default)'; '5464' = '1.11.2'; '5302' = '1.10.2'; '5086' = '1.9.4'
            '4878' = '1.8.4'; '4695' = '1.7.1'; '4544' = '1.6.1'; '4449' = '1.5.1'; '4375' = '1.4.2'
            '4297' = '1.3.1'; '4222' = '1.2.4'
        }
    }
}
