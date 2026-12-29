# The other scripts behind the aliases: building (.build, .cmake, .cmake_build, .clean, .sln, .pkg, .wc),
# searching files (.search, .find_files, .dir_sizes, .fr, .srclist, .proj_summarize, .dump_files), AI
# sessions (.ccs, .cos, .cci, .coi, .llama), help (.help), the PC (.proc, .space_*, .search_conf,
# .search_env, .keycast, .kill_nvim_servers, .ssms, .health_check) and the C# helpers (.cmake_helper,
# .db_helper, .script_helper). Their options are read from the scripts (_scripts.ps1), the words by hand.
#
#   .build <Tab>                    the source files of the project here (build_patterns.ini)
#   .cmake_build -t <Tab>           the targets of the build dir found here
#   .fr old new -e <Tab>            the extensions of the files here
#   .help git                       a topic of help_data.json, then a keyword
#   .search_conf <Tab>              the keys of the config file (never their values)

Import-CustomCompletionFile 'git_scripts'   # $GitCheckTargets
$ScriptsDir = '{my_notes_path}/scripts'
$ScriptLines = [ordered]@{ '2' = ''; '5' = ''; '10' = ''; '20' = '' }
$ScriptTop = [ordered]@{ '5' = ''; '10' = ''; '20' = ''; '50' = '' }

# --- building ------------------------------------------------------------------------------------

# the source files of the first build_patterns.ini section whose patterns are in the cwd, in order
$BuildFiles = {
    param($ctx)
    $file = Resolve-ScriptPath "$ScriptsDir/build_patterns.ini"
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "build-files|$($ctx.Cwd)" @($file) {
        $cwd = $ctx.Cwd.ToLower()
        foreach ($section in [regex]::Split([IO.File]::ReadAllText($file), '(?m)^\[.+\]\s*$')) {
            if ($section -notmatch '(?m)^patterns\s*=\s*(.+?)\s*$') { continue }
            $at = 0
            foreach ($word in $Matches[1].ToLower() -split '\s*,\s*') {
                if ($at -ge 0) { $at = $cwd.IndexOf($word, $at); if ($at -ge 0) { $at += $word.Length } }
            }
            if ($at -lt 0) { continue }
            foreach ($found in [regex]::Matches($section, '(?m)^(?:file\s*=\s*|\s+)([^\s#=][^=\r\n]*?)\s*$')) {
                New-CompletionValue (Split-Path $found.Groups[1].Value -Leaf) $found.Groups[1].Value
            }
            return
        }
    }
}
Register-ScriptCompletion -Name build -Values @{ FilterArgs = $BuildFiles }
Register-ScriptCompletion -Name build_old -Values @{ FilterArgs = $BuildFiles }
Register-WordCompletion -Name build_py -Words $BuildFiles

$CmakeTypes = [ordered]@{ r = 'Release (release)'; rd = 'RelWithDebInfo (rwdi)'; d = 'Debug (debug)'; onlyprint = 'print the commands only'; help = 'the help' }
$CmakeSecond = { param($ctx) if ($ctx.Words[0] -notin 'onlyprint', 'help') { New-CompletionValue 'x' 'any word: print the commands only' } }
foreach ($name in 'cmake', 'cmake_old') {
    Register-ScriptCompletion -Name $name -Values @{ Arg = $CmakeTypes; Arg2 = $CmakeSecond } -Help @{ Arg = 'the build type'; Arg2 = 'any value: print the commands only' }
}
Register-WordCompletion -Name cmake_py -First $CmakeTypes -Words $CmakeSecond

$CmakeConfigs = [ordered]@{ d = 'Debug (dbg, debug)'; r = 'Release (rel, release)'; rd = 'RelWithDebInfo (rwd, rwdi)'; mr = 'MinSizeRel' }
# the build dir of -B, else the first configured one here, then its projects (Visual Studio) or targets
$CmakeTargets = {
    param($ctx)
    $dirs = @()
    for ($i = 0; $i + 1 -lt $ctx.Words.Count; $i++) { if ($ctx.Words[$i] -cin '-B', '--build-dir') { $dirs = @($ctx.Words[$i + 1]) } }
    if (-not $dirs) { $dirs = @('.', 'build', 'out/build') + @(Get-ChildDirValues $ctx.Cwd -With 'CMakeCache.txt' | ForEach-Object Value) + '..' }
    foreach ($dir in $dirs) {
        $dir = Expand-CustomCompletionPath $dir
        if (-not [IO.Path]::IsPathRooted($dir)) { $dir = Join-Path $ctx.Cwd $dir }
        if (-not (Test-Path -LiteralPath (Join-Path $dir 'CMakeCache.txt'))) { continue }
        # Visual Studio: its projects; make and ninja: the list cmake writes
        $names = @(Get-ChildItem -LiteralPath $dir -Recurse -Depth 6 -Filter '*.vcxproj' -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '[\\/]CMakeFiles[\\/]' } | ForEach-Object BaseName)
        $list = Join-Path $dir 'CMakeFiles/TargetDirectories.txt'
        if (-not $names -and (Test-Path -LiteralPath $list)) {
            $names = @([IO.File]::ReadAllLines($list) | ForEach-Object { (Split-Path $_ -Leaf) -replace '\.dir$', '' } |
                Where-Object { $_ -notmatch '^(edit_cache|rebuild_cache|list_install_components|install)|_autogen' })
        }
        foreach ($name in $names | Sort-Object -Unique) { New-CompletionValue $name 'target' }
        return
    }
}
Register-ScriptCompletion -Name cmake_build -Source "$ScriptsDir/building/cmake_build.py" -Values @{
    positional = { param($ctx) foreach ($name in $CmakeConfigs.Keys) { New-CompletionValue $name $CmakeConfigs[$name] }; & $CmakeTargets $ctx; Get-PathValues $ctx.Word -Dirs }
    target     = $CmakeTargets
    config     = [ordered]@{ Debug = ''; Release = ''; RelWithDebInfo = ''; MinSizeRel = '' }
    jobs       = [ordered]@{ '1' = ''; '2' = ''; '4' = ''; '8' = ''; '16' = '' }
    'search-depth' = [ordered]@{ '1' = ''; '2' = ''; '3' = ''; '4' = '' }
}

Register-ScriptCompletion -Name clean -Values @{ Language = $ScriptLanguages; Path = '<dir>' } -Help @{ Language = 'the language whose build output is removed' }
Register-WordCompletion -Name sln -First ([ordered]@{ child = 'any word: look in the child dirs too'; help = 'the help' })
Register-ScriptCompletion -Name wc -Values @{ buildConfig = [ordered]@{ Debug = ''; Release = '' } } -Help @{
    buildConfig = 'the build config'; useCmake = 'build with cmake'
}

# pkg_helper.py's sections: the project kinds it knows
Register-WordCompletion -Name pkg -Words ([ordered]@{
    npm = 'package.json (node, yarn, pnpm, js, ts)'; cargo = 'Cargo.toml (rust)'; dotnet = '.csproj (csharp, cs, nuget)'; pip = 'requirements.txt (python, py)'
})

# go_flags.py and rs_flags.py read the same args by hand
$FlagsOptions = @(
    @{ Name = '--test'; Help = 'build with each flag alone' }
    @{ Name = '--all'; Help = '--test: also all flags together' }
    @{ Name = '--combos'; Help = '--test: every combination' }
    @{ Name = '--verbose'; Aliases = @('-v'); Help = 'the files of each flag, the build errors' }
    $WordHelpOption
)
foreach ($name in 'go_flags', 'rs_flags') {
    Register-WordCompletion -Name $name -First { param($ctx) Get-PathValues $ctx.Word -Dirs } -Options $FlagsOptions
}

Register-ScriptCompletion -Name arg_tests -Source "$ScriptsDir/files/arg_tests/client_arg_tests.py" -Values @{
    dir_pos  = '<dir>'
    'game-path' = '<dir>'
    map      = $WowMapIds
    category = { Get-PyTable (Resolve-ScriptPath "$ScriptsDir/files/arg_tests/client_arg_tests.py") 'CATEGORIES' }
} -Help @{ category = 'only this category (repeatable)' }

# --- searching, replacing, listing files ---------------------------------------------------------

# .ext of the files here and one dir down
$FileExtensions = {
    param($ctx)
    Get-ChildItem -Path (Join-Path $ctx.Cwd '*'), (Join-Path $ctx.Cwd '*\*') -File -ErrorAction SilentlyContinue |
        ForEach-Object { $_.Extension } | Where-Object { $_ } | Sort-Object -Unique | ForEach-Object { New-CompletionValue $_ "*$_" }
}
$SkippedDirs = { foreach ($name in '.git', 'bin', 'build', 'node_modules', 'obj', 'out', 'target') { New-CompletionValue $name 'dir' } }

Register-ScriptCompletion -Name search -Source "$ScriptsDir/search/search.ps1" -Values @{
    Tool          = [ordered]@{ rg = 'ripgrep'; gitgrep = 'git grep'; grep = 'grep' }
    Extensions    = $FileExtensions
    ExcludeDirs   = $SkippedDirs
    Context       = $ScriptLines; AfterContext = $ScriptLines; BeforeContext = $ScriptLines; ContextLines = $ScriptLines
    MaxCount      = [ordered]@{ '1' = ''; '3' = ''; '10' = '' }
    MaxDepth      = [ordered]@{ '1' = ''; '2' = ''; '3' = '' }
} -Help @{ SearchText = 'the text (a regex without -Literal)'; Dir = 'the dir to search' }
Register-ScriptCompletion -Name find_files -Source "$ScriptsDir/files/find_files.ps1" -Values @{
    Pattern    = $FileExtensions
    ExcludeDir = $SkippedDirs
    ExcludeExt = $FileExtensions
    ItemType   = [ordered]@{ File = 'files'; Dir = 'dirs'; All = 'both' }
} -Help @{ Pattern = 'the end of the names' }
Register-ScriptCompletion -Name dir_sizes -Source "$ScriptsDir/files/dir_sizes.ps1" -Values @{
    Unit   = [ordered]@{ auto = 'what fits each size'; bytes = ''; kb = ''; mb = ''; gb = ''; tb = '' }
    Top    = Join-WordTables ([ordered]@{ '0' = 'all' }) $ScriptTop
    SortBy = [ordered]@{ size = 'the biggest first'; files = 'by the number of files'; dirs = 'by the number of dirs'; name = 'by name' }
} -Help @{ Unit = 'the unit of the sizes'; ShowConversions = 'the size in the other units too' }

# find_replace.ps1 (.fr), find_replace.py (.fr_py) and FindReplace (C#, .fr_cs): the same args
$ReplaceTests = @{
    fr    = @("$ScriptsDir/replace/find_replace.ps1", '(?m)^function (test_\w+)')
    fr_py = @("$ScriptsDir/replace/py/find_replace.py", '(?m)^def (test_\w+)')
    fr_cs = @("$ScriptsDir/replace/cs/FindReplace/Tests.cs", '(?m)^\s+public static void (Test\w+)\(')
}
foreach ($name in $ReplaceTests.Keys) {
    $source, $pattern = $ReplaceTests[$name]
    $tests = {
        $file = Resolve-ScriptPath $source
        if (-not (Test-Path -LiteralPath $file)) { return }
        Get-CustomCompletionCached "replace-tests|$file" @($file) {
            foreach ($found in [regex]::Matches([IO.File]::ReadAllText($file), $pattern)) { New-CompletionValue $found.Groups[1].Value 'test' }
        }
    }.GetNewClosure()
    $replaceSpec = @{
        Commands      = @($name)
        ProjectMarker = @(Get-MyScriptMarker $name)
        RequireRoot   = $true
        PathOnly      = $true
        Options       = @(
            @{ Short = 'p'; Long = 'path'; Arg = 'path'; Help = 'the file or dir' }
            @{ Short = 'r'; Long = 'recursive'; Help = 'subdirs too' }
            @{ Short = 'i'; Long = 'case-insensitive'; Help = 'ignore case' }
            @{ Short = 'e'; Long = 'extensions'; Arg = 'extension'; Many = $true; Help = 'only files with these extensions' }
            @{ Short = 'l'; Long = 'literal'; Help = 'the pattern is plain text, no regex' }
            @{ Short = 'w'; Long = 'whole-word'; Help = 'whole words only' }
            @{ Short = 'x'; Long = 'exclude-dirs'; Arg = 'skipped'; Many = $true; Help = 'skip these dirs, not the default ones (alone: skip none)' }
            @{ Short = 'X'; Long = 'add-exclude-dirs'; Arg = 'skipped'; Many = $true; Help = 'skip these dirs too' }
            @{ Short = 'b'; Long = 'backup'; Help = 'keep a .bak of every changed file' }
            @{ Short = 'n'; Long = 'dry-run'; Help = 'show the changes only' }
            @{ Short = 'v'; Long = 'verbose'; Help = 'every file scanned' }
            @{ Short = 't'; Long = 'test'; Arg = 'test'; Many = $true; Help = 'run the built-in tests (all without names)' }
            @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        )
        Positional    = @(@{ Arg = 'pattern' }, @{ Arg = 'replacement' })
        Values        = @{ path = '<file>'; extension = $FileExtensions; skipped = '<dir>'; test = $tests }
    }
    Register-CustomCompletion $replaceSpec
    # the script itself, by its own name or behind python
    $leaf = Split-Path $source -Leaf
    if ($leaf -notlike 'find_replace.*') { continue }
    $ownSpec = $replaceSpec.Clone()
    $ownSpec.Commands = @([IO.Path]::GetFileNameWithoutExtension($leaf))
    $ownSpec.ProjectMarker = @("$(Split-Path (Split-Path $source -Parent) -Leaf)/$leaf")
    if ($leaf -like '*.py') {
        $launcher = $ScriptPythonLauncher.Clone()
        $launcher.Script = $leaf
        $ownSpec.Launchers = @($launcher)
    }
    Register-CustomCompletion $ownSpec
}

Register-ScriptCompletion -Name srclist -Source "$ScriptsDir/files/srclist/srclist.py" -Values @{
    path = '<dir>'
    lang = Join-WordTables $ScriptLanguages ([ordered]@{ ruby = 'Ruby (rb)'; swift = 'Swift'; kotlin = 'Kotlin'; php = 'PHP'; dart = 'Dart'; elixir = 'Elixir'; scala = 'Scala' })
    top  = Join-WordTables ([ordered]@{ '0' = 'none' }) $ScriptTop
    'warn-lines' = [ordered]@{ '500' = ''; '700' = '' }
    'high-lines' = [ordered]@{ '1000' = ''; '1200' = '' }
}

# proj_summarize <language>, then the args of scripts/files/proj_summarize/<language>/proj_summarize.ps1
$SummaryLangs = @{ 'c#' = 'cs'; csharp = 'cs'; 'c++' = 'cpp'; golang = 'go'; javascript = 'js'; typescript = 'ts'; python = 'py'; rust = 'rs' }
Register-CustomCompletion @{
    Commands      = @('proj_summarize')
    ProjectMarker = @(Get-MyScriptMarker 'proj_summarize')
    RequireRoot   = $true
    PathOnly      = $true
    IgnoreCase    = $true
    Title         = 'proj_summarize'
    Load          = {
        param($spec, $ctx)
        $loaded = @{ Options = @(); Values = @{ language = $ScriptLanguages }; Positional = @(@{ Arg = 'language' }) }
        $language = @($ctx.Words)[0]
        if ($language) {
            if ($SummaryLangs[$language]) { $language = $SummaryLangs[$language] }
            $file = Resolve-ScriptPath "$ScriptsDir/files/proj_summarize/$language/proj_summarize.ps1"
            if (Test-Path -LiteralPath $file) {
                $own = ConvertTo-ScriptSpec @(Read-Ps1Args $file) @{ Path = '<dir>' } @{} $null
                $loaded.Options = $own.Options
                foreach ($key in $own.Values.Keys) { $loaded.Values[$key] = $own.Values[$key] }
                $loaded.Positional += @($own.Positional | Where-Object { $_ })
            }
        }
        Set-CustomCompletionLoaded $spec $loaded
    }
}
Register-ScriptCompletion -Name dump_files -Values @{ Extensions = $FileExtensions; ExcludeDirs = $SkippedDirs }
Register-ScriptCompletion -Name gen_merm -Values @{ InputFile = '<file>' }
Register-ScriptCompletion -Name gen_plant -Values @{ InputFile = '<file>' }
Register-ScriptCompletion -Name copy_path -Values @{ InputLine = '<file>' }

# --- AI ------------------------------------------------------------------------------------------

# the last part of the dir names in .claude/projects (the cwd with - for \)
$ClaudeProjects = {
    $config = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
    Get-ChildDirValues (Join-Path $config 'projects') | ForEach-Object { ($_.Value -split '-')[-1] } | Where-Object { $_ } | Sort-Object -Unique |
        ForEach-Object { New-CompletionValue $_ 'part of a project dir' }
}
$SessionValues = @{
    scope         = [ordered]@{ raw = 'the whole session'; text = 'message text, no tool output'; meta = 'titles and prompts (fast)' }
    days          = [ordered]@{ '1' = 'since yesterday'; '7' = 'a week'; '30' = 'a month' }
    limit         = Join-WordTables ([ordered]@{ '0' = 'all' }) $ScriptTop
    'max-files'   = [ordered]@{ '0' = 'all'; '200' = ''; '1000' = '' }
    'min-prompts' = [ordered]@{ '1' = ''; '2' = ''; '5' = ''; '10' = '' }
    picker        = [ordered]@{ fzf = 'fzf'; python = 'the built-in one'; auto = 'fzf when it is installed' }
}
$SessionHelp = @{ 'max-files' = 'read the newest files only'; live = 'the fzf search box searches the conversations'; preview = 'the fzf window''s own' }
Register-ScriptCompletion -Name ccs -Source "$ScriptsDir/ai/claude_sessions.py" -Values ($SessionValues + @{
    project = $ClaudeProjects
    model   = [ordered]@{ opus = ''; sonnet = ''; haiku = ''; fable = '' }
}) -Help ($SessionHelp + @{ 'keep-api-key' = 'keep ANTHROPIC_API_KEY set'; 'clear-api-key' = 'unset ANTHROPIC_API_KEY first' })
Register-ScriptCompletion -Name cos -Source "$ScriptsDir/ai/copilot_sessions.py" -Values ($SessionValues + @{
    effort = [ordered]@{ low = ''; medium = ''; high = '' }
}) -Help ($SessionHelp + @{ 'clear-token' = 'unset GH_TOKEN / GITHUB_TOKEN first' })

$UsageValues = @{ Command = [ordered]@{ help = 'the help' }; MaxAge = [ordered]@{ '0' = 'always fetch'; '300' = 'five minutes'; '3600' = 'an hour' } }
$UsageHelp = @{
    MaxAge = 'use the last result when it is younger than this (seconds)'; NoNetwork = 'the cache files only'
    Wezterm = 'as the wezterm status line prints it'; Detail = 'every quota, the reset date and the open sessions'
}
Register-ScriptCompletion -Name cci -Values $UsageValues -Help $UsageHelp
Register-ScriptCompletion -Name coi -Values $UsageValues -Help $UsageHelp

# a model's index is its place among the $modelPaths that exist
$LlamaModels = {
    $script = Resolve-ScriptPath '{ps_profile_path}/my_scripts/llama.ps1'
    $bin = Resolve-ScriptPath '{code_root_dir}/code/ml/llama.cpp/build/bin/Release'
    $index = 0
    foreach ($found in [regex]::Matches([IO.File]::ReadAllText($script), '(?m)^\s+"([^"\n]+\.gguf)"')) {
        $path = $found.Groups[1].Value
        if (-not [IO.Path]::IsPathRooted($path)) { $path = Join-Path $bin $path }
        if (Test-Path -LiteralPath $path) { New-CompletionValue "$index" ([IO.Path]::GetFileNameWithoutExtension($path)); $index++ }
    }
}
Register-ScriptCompletion -Name llama -Values @{
    Command    = [ordered]@{ cli = 'chat in the terminal (chat)'; server = 'a server on the network'; local = 'a server on this PC'; list = 'the models found'; help = 'the help' }
    ModelIndex = $LlamaModels
} -Help @{ Command = 'what to start'; ModelIndex = 'the model' }

# --- help, config, the PC ------------------------------------------------------------------------

# the "alias": "topic" lines of help_data.json's aliases
$HelpTopics = {
    $file = Resolve-ScriptPath "$ScriptsDir/help_data.json"
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "help-topics|$file" @($file) {
        if ([IO.File]::ReadAllText($file) -match '"aliases"\s*:\s*\{([^}]*)\}') {
            foreach ($found in [regex]::Matches($Matches[1], '"([^"]+)"\s*:\s*"([^"]+)"')) { New-CompletionValue $found.Groups[1].Value $found.Groups[2].Value }
        }
    }
}
$HelpKeywords = [ordered]@{ build = 'only the sections with it'; clean = ''; run = ''; test = ''; install = '' }
foreach ($name in 'help', 'help_old') {
    Register-ScriptCompletion -Name $name -Values @{ Language = $HelpTopics; Keyword = $HelpKeywords } -Help @{ Language = 'the topic'; Keyword = 'only the sections with this' }
}
$ScriptBooleans = [ordered]@{ true = 'yes (1)'; false = 'no (0)' }
Register-ScriptCompletion -Function run_health_check -Source "$ScriptsDir/health_check.ps1" -Values @{
    PrintDotCommands = $ScriptBooleans; WithUsagePrints = $ScriptBooleans
} -Help @{
    PrintDotCommands = 'print the dot commands'; WithUsagePrints = 'usage prints too'
}

# the keys of the "key: value" lines of the file search_conf.ps1 reads
$ConfigKeys = {
    $script = Resolve-ScriptPath '{ps_profile_path}/my_scripts/search_conf.ps1'
    if ([IO.File]::ReadAllText($script) -notmatch '(?m)^\$configPath\s*=\s*"([^"]+)"') { return }
    $file = $Matches[1]
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "config-keys|$file" @($file) {
        foreach ($line in [IO.File]::ReadLines($file)) { if ($line -match '^\s*([A-Za-z_][\w.-]*)\s*[:=]') { New-CompletionValue $Matches[1] 'key' } }
    }
}
Register-ScriptCompletion -Name search_conf -Values @{ Key = $ConfigKeys }
Register-ScriptCompletion -Name search_env -Values @{ Key = { foreach ($name in [Environment]::GetEnvironmentVariables().Keys | Sort-Object) { New-CompletionValue $name 'env var' } } }

$ProcessNames = { Get-Process | Sort-Object ProcessName -Unique | ForEach-Object { New-CompletionValue $_.ProcessName 'process' } }
$ProcNameActions = 'search', 'kill', 'info', 'count', 'monitor'
Register-ScriptCompletion -Name proc -Values @{
    Action     = [ordered]@{
        list = 'every process'; search = 'processes by name'; kill = 'kill by name or -Id'; info = 'one process'; top = 'the heaviest processes'
        count = 'how many of a name'; export = 'to a .csv or .json file'; stats = 'a chart of now'; monitor = 'chart named processes over time'
        tree = 'a resource tree'; live = 'a live bar chart'; livetop = 'a live timeline of the heaviest'; help = 'the help'
    }
    NameArgs   = { param($ctx) if ($ProcNameActions -contains @($ctx.Words)[0]) { & $ProcessNames } }
    Id         = { Get-Process | ForEach-Object { New-CompletionValue "$($_.Id)" $_.ProcessName } }
    Top        = $ScriptTop
    Interval   = [ordered]@{ '1' = ''; '2' = ''; '5' = ''; '10' = '' }
    Duration   = [ordered]@{ '0' = 'no end'; '60' = 'a minute'; '300' = 'five minutes' }
    PlotWidth  = [ordered]@{ '80' = ''; '100' = ''; '120' = '' }
    PlotHeight = [ordered]@{ '25' = ''; '30' = ''; '40' = '' }
} -Help @{ Action = 'what to do'; Id = 'these pids'; SortBy = 'the order'; OutFile = 'export: the .csv or .json file'; PlotHeight = 'the chart height' }

foreach ($name in 'space_all', 'space_home') {
    Register-ScriptCompletion -Name $name -Values @{ Top = $ScriptTop; Path = '<dir>'; Dirs = '<dir>' } -Help @{ Path = 'the dir' }
}
Register-ScriptCompletion -Name space_disks
Register-ScriptCompletion -Name space_repos -Values @{ Top = $ScriptTop; Path = '<dir>'; Targets = $GitCheckTargets } -Help @{ Path = 'the dir' }

$KeycastBuilds = [ordered]@{
    r = 'the Release build (release)'; rd = 'the RelWithDebInfo build (rwdi)'; d = 'the Debug build (debug)'; onlyprint = 'print the command only'
    kill = 'stop the running one'; help = 'the help'
}
Register-ScriptCompletion -Name keycast -Values @{
    Arg  = $KeycastBuilds
    Arg2 = { param($ctx) if ($ctx.Words[0] -notin 'onlyprint', 'kill', 'help') { New-CompletionValue 'x' 'any word: print the command only' } }
} -Help @{ Arg = 'the build'; Arg2 = 'any value: print the command only' }
Register-ScriptCompletion -Name kill_nvim_servers
Register-ScriptCompletion -Name transparent_taskbar -Values @{
    Engine     = [ordered]@{ custom = 'my own DLL (my_cplusplus/taskbar_tap)'; translucenttb = 'TranslucentTB' }
    Background = [ordered]@{ transparent = 'the desktop shows through'; gruvbox = "wezterm's background" }
    Color      = [ordered]@{ '#00000000' = 'fully transparent'; '#00000080' = 'half dark'; '#28282880' = 'half gruvbox dark'; '#1D2021FF' = 'gruvbox dark hard, solid' }
}

Register-ScriptCompletion -Name ssms -Source "$ScriptsDir/files/open_ssms_as_user.py" -Values @{
    config_pos = '<file>'; config = '<file>'; ssms = '<file>'
    verb       = [ordered]@{ runasuser = 'as a different user'; runas = 'elevated' }
}

# --- the C# helpers in {code_root_dir}/dev/cs/my_csharp ------------------------------------------

# the patterns of cmake_patterns.json, by their context_name
$CmakePatterns = {
    $file = Resolve-ScriptPath "$ScriptsDir/cmake_patterns.json"
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "cmake-patterns|$file" @($file) {
        [regex]::Matches([IO.File]::ReadAllText($file), '"context_name"\s*:\s*"([^"]+)"') | ForEach-Object { $_.Groups[1].Value } |
            Where-Object { -not $_.Contains('. ') } | Sort-Object -Unique | ForEach-Object { New-CompletionValue $_ 'pattern' }
    }
}
# the option() lines of the project's cmake files; --set takes one with its value
$CmakeFlags = {
    param($ctx)
    $files = @(Get-ChildItem -Path (Join-Path $ctx.Cwd 'CMakeLists.txt'), (Join-Path $ctx.Cwd '*.cmake'), (Join-Path $ctx.Cwd 'cmake\*.cmake') -File -ErrorAction SilentlyContinue | ForEach-Object FullName)
    if (-not $files) { return }
    Get-CustomCompletionCached "cmake-flags|$($ctx.Cwd)" $files {
        $files | ForEach-Object { [regex]::Matches([IO.File]::ReadAllText($_), '(?im)^\s*option\s*\(\s*(\w+)\s*(?:"([^"]*)")?') } |
            ForEach-Object { New-CompletionValue $_.Groups[1].Value $_.Groups[2].Value }
    }
}
Register-WordCompletion -Name cmake_helper -First { param($ctx) Get-PathValues $ctx.Word -Dirs } -Options @(
    @{ Name = '--gui'; Aliases = @('-g'); Help = 'the ImGui window' }
    @{ Name = '--tui'; Aliases = @('-t'); Help = 'the terminal UI' }
    @{ Name = '--avalonia'; Aliases = @('-a'); Help = 'the Avalonia window' }
    @{ Name = '--list'; Aliases = @('-l'); Help = 'list the patterns' }
    @{ Name = '--list-options'; Help = 'list the cmake options of the project' }
    @{ Name = '--print'; Aliases = @('-p'); Help = 'print the commands' }
    @{ Name = '--copy'; Aliases = @('-c'); Help = 'copy the commands' }
    @{ Name = '--run'; Help = 'run the commands' }
    @{ Name = '--debug-cmd'; Help = 'print the command line of this run' }
    @{ Long = 'dir'; Short = 'd'; Arg = 'dir'; Help = 'the project dir' }
    @{ Long = 'patterns'; Arg = 'file'; Help = 'another patterns file' }
    @{ Long = 'pattern'; Arg = 'pattern'; Help = 'this pattern, not the matching one' }
    @{ Long = 'build-type'; Arg = 'config'; Help = 'the build type' }
    @{ Name = '--release'; Aliases = @('-r'); Help = 'Release' }
    @{ Name = '--rd'; Aliases = @('--rwdi', '--relwithdebinfo'); Help = 'RelWithDebInfo' }
    @{ Name = '--dbg'; Aliases = @('--debug-build'); Help = 'Debug' }
    @{ Name = '--minsizerel'; Help = 'MinSizeRel' }
    @{ Long = 'build-dir'; Arg = 'dir'; Help = 'the build dir' }
    @{ Long = 'generator'; Arg = 'generator'; Help = 'the cmake generator' }
    @{ Long = 'arch'; Arg = 'arch'; Help = 'the platform' }
    @{ Long = 'extra-args'; Arg = 'text'; Help = 'extra cmake args' }
    @{ Long = 'jobs'; Short = 'j'; Arg = 'jobs'; Help = 'parallel jobs' }
    @{ Long = 'variant'; Arg = 'text'; Help = 'a variant of the pattern' }
    @{ Name = '--fresh'; Help = 'a fresh configure' }
    @{ Name = '--vcpkg'; Help = 'the vcpkg toolchain' }
    @{ Name = '--no-sync-build-type'; Help = 'do not sync the build type' }
    @{ Name = '--alternatives'; Help = 'show the other variants' }
    @{ Name = '--build'; Help = 'the build command too' }
    @{ Long = 'set'; Arg = 'setting'; Repeat = $true; Help = 'set a flag: FLAG=VALUE' }
    @{ Long = 'on'; Arg = 'flag'; Repeat = $true; Help = 'turn a flag on' }
    @{ Long = 'off'; Arg = 'flag'; Repeat = $true; Help = 'turn a flag off' }
    @{ Long = 'enable'; Arg = 'flag'; Repeat = $true; Help = 'use a flag' }
    @{ Long = 'disable'; Arg = 'flag'; Repeat = $true; Help = 'leave a flag out' }
    $WordHelpOption
) -Values @{
    dir       = '<dir>'; file = '<file>'; pattern = $CmakePatterns; flag = $CmakeFlags
    setting   = { param($ctx) foreach ($flag in & $CmakeFlags $ctx) { foreach ($value in 'ON', 'OFF') { New-CompletionValue "$($flag.Value)=$value" $flag.Help } } }
    config    = [ordered]@{ Debug = ''; Release = ''; RelWithDebInfo = ''; MinSizeRel = '' }
    generator = [ordered]@{ 'Visual Studio 18 2026' = ''; 'Visual Studio 17 2022' = ''; Ninja = ''; 'Ninja Multi-Config' = '' }
    arch      = [ordered]@{ x64 = ''; Win32 = ''; ARM64 = '' }
    jobs      = [ordered]@{ '1' = ''; '2' = ''; '4' = ''; '8' = ''; '16' = '' }
}

$DbEnvironments = [ordered]@{ local = ''; localhost = ''; dev = ''; test = ''; uat = ''; stage = ''; prod = '' }
Register-WordCompletion -Name db_helper -First { param($ctx) Get-PathValues $ctx.Word -Filter '*.txt' } -Options @(
    @{ Name = '--list-envs'; Help = 'list the environments' }
    @{ Name = '--list'; Aliases = @('-l'); Help = 'list the rows' }
    @{ Name = '--compare'; Aliases = @('--diff'); Help = 'compare two environments' }
    @{ Name = '--sync'; Help = 'sync the target with the source' }
    @{ Name = '--create-db'; Help = 'create a local database' }
    @{ Name = '--seed'; Aliases = @('--seed-sqlite'); Help = 'fill a local test database' }
    @{ Name = '--retarget'; Arg = 'root'; Help = 'point routes at another environment' }
    @{ Name = '--gui'; Arg = 'gui'; Help = 'the UI' }
    @{ Name = '--imgui'; Help = 'the ImGui window' }
    @{ Name = '--avalonia'; Help = 'the Avalonia window' }
    @{ Name = '--tui'; Help = 'the terminal UI' }
    @{ Name = '--db'; Arg = 'db'; Help = 'the database' }
    @{ Name = '--source'; Aliases = @('-s'); Arg = 'environment'; Help = 'the source environment' }
    @{ Name = '--target'; Aliases = @('-t'); Arg = 'environment'; Help = 'the target environment' }
    @{ Name = '--to'; Arg = 'environment'; Help = 'retarget: to this environment' }
    @{ Name = '--from'; Arg = 'environment'; Help = 'create-db: from this environment' }
    @{ Name = '--config'; Aliases = @('-c'); Arg = 'file'; Help = 'the config.txt' }
    @{ Name = '--table'; Arg = 'table'; Help = 'the table' }
    @{ Name = '--yes'; Aliases = @('-y'); Help = 'no confirmation' }
    @{ Name = '--show-cmd'; Help = 'print the command line of this run' }
    @{ Name = '--force'; Help = 'also when the checks object' }
    @{ Name = '--no-data'; Help = 'create-db: the tables only' }
    @{ Name = '--verbose'; Aliases = @('-v'); Help = 'more output' }
    @{ Name = '--all-rows'; Help = 'identical rows too' }
    @{ Name = '--case-sensitive'; Help = 'compare case sensitively' }
    @{ Name = '--case-insensitive'; Help = 'ignore case' }
    @{ Name = '--log-file'; Arg = 'file'; Help = 'the log file' }
    @{ Name = '--max-rows'; Arg = 'rows'; Help = 'at most this many rows' }
    @{ Name = '--cmd-shell'; Arg = 'shell'; Help = 'the shell of --show-cmd' }
    $WordHelpOption
) -Values @{
    environment = $DbEnvironments; file = '<file>'; root = [ordered]@{ all = 'every PathRoot' }
    gui         = [ordered]@{ imgui = ''; avalonia = ''; tui = '' }
    db          = [ordered]@{ sqlserver = 'SQL Server (mssql)'; sqlite = 'SQLite'; mysql = 'MySQL (mariadb)' }
    table       = [ordered]@{ reverseproxy = ''; routes = '' }
    rows        = [ordered]@{ '50' = ''; '200' = ''; '1000' = '' }
    shell       = $ScriptArgDefaults['cmd-shell']
}

# script_helper --script <name>, then that script's --<Name> args: both from its Definitions\*.cs
$HelperScripts = {
    $dir = Resolve-ScriptPath '{code_root_dir}/dev/cs/my_csharp/ScriptHelper/Scripts/Definitions'
    if (-not (Test-Path -LiteralPath $dir)) { return }
    $files = @(Get-ChildItem -LiteralPath $dir -Filter '*.cs' | ForEach-Object FullName)
    Get-CustomCompletionCached 'script-helper-scripts' $files {
        foreach ($file in $files) {
            $text = [IO.File]::ReadAllText($file)
            if ($text -notmatch 'DotCommand[^"]*"\.?([^"]+)"') { continue }
            $script = New-CompletionValue $Matches[1] $(if ($text -match 'DisplayName[^"]*"([^"]+)"') { $Matches[1] } else { '' })
            $names = @([regex]::Matches($text, '\bName\s*=\s*"([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
            $script | Add-Member -NotePropertyName Arguments -NotePropertyValue $names -PassThru
        }
    }
}
Register-CustomCompletion @{
    Commands      = @('script_helper')
    ProjectMarker = @(Get-MyScriptMarker 'script_helper')
    RequireRoot   = $true
    PathOnly      = $true
    Load          = {
        param($spec, $ctx)
        $options = @(@{ Short = 's'; Long = 'script'; Arg = 'script'; Help = 'run a script without the window' })
        $script = $null
        for ($i = 0; $i + 1 -lt $ctx.Words.Count; $i++) { if ($ctx.Words[$i] -cin '-s', '--script') { $script = $ctx.Words[$i + 1].TrimStart('.') } }
        if ($script) {
            $options += @{ Long = 'print'; Help = 'print the command' }, @{ Long = 'copy'; Help = 'copy the command' }
            foreach ($name in @(& $HelperScripts | Where-Object { $_.Value -eq $script })[0].Arguments) { $options += @{ Long = $name; Help = "an arg of $script" } }
        } else {
            $options += @{ Short = 'l'; Long = 'list'; Help = 'list the scripts' }, @{ Short = 't'; Long = 'tui'; Help = 'the terminal UI' },
                @{ Long = 'avalonia'; Help = 'the Avalonia window' }, @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        }
        Set-CustomCompletionLoaded $spec @{ Options = $options; Values = @{ script = $HelperScripts } }
    }
}
