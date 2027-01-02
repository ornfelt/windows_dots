# md-reader ({code_root_dir}/dev/x/utils/md/md-reader), the site that reads the md notes in
# {my_notes_path}: its command line (server\cli.ts), its server (server\main.ts), run.ps1 (builds, starts
# the server, opens the browser) and its scripts. The shape is described in _lib.ps1. The options of
# cli.ts mirror OPTIONS and HELP in server\commands.ts, those of run.ps1 scripts\run.mjs; the python
# scripts' are read from their argparse (_scripts.ps1). Every line completes in any clone of the project.
#
#   node server\cli.ts <Tab>                       the commands
#   node server\cli.ts list --sort <Tab>           SORT_KEYS; --group, --state, --lang the same way
#   node server\cli.ts list --tag <Tab>            the tags of {my_notes_path}\md_reader\tags.json, a,b too
#   node server\cli.ts verify --rule <Tab>         the rules of src\lint\rules.ts, a,b too
#   node server\cli.ts info <Tab>                  the notes, dir by dir
#   node server\cli.ts tags <Tab>                  list, find, set, merge
#   node server\cli.ts stats --category <Tab>      the groups of the same tags.json; --period
#   node server\cli.ts related <Tab>               the notes; without one, how all are connected
#   node server\cli.ts read-version <Tab>          the notes; export has only options
#   .\run.ps1 -<Tab>                               only in the project: run is a common name
#   python scripts\playtest.py --only <Tab>        the groups of checks; bench.py --only its parts, --note the notes
#   python scripts\test_pc_routes.py --<Tab>       --real, --bg, --port, ...
#
# The .zsh twin has run.sh, whose options are written --no-open; run.ps1 takes both styles.

$mdReaderMarker = @('server/cli.ts', 'server/main.ts', 'src/lint/rules.ts')
$mdReaderDir = 'dev/x/utils/md/md-reader'
$mdReaderNotes = @{ Long = 'notes'; Arg = 'dir'; Help = 'the notes repo (else $env:my_notes_path)' }
$mdReaderCache = @{ Long = 'cache'; Arg = 'dir'; Help = 'where md-reader keeps its cache' }
$mdReaderJson = @{ Long = 'json'; Help = 'the result as json' }
$mdReaderPhone = @{ Long = 'phone'; Help = 'only what a phone shows (its own ignore rules count too)' }
$mdReaderHelp = @{ Short = 'h'; Long = 'help'; Help = 'the help' }
$mdReaderPorts = [ordered]@{ '5070' = 'the default'; '5071' = 'one for a test'; '0' = 'any free one' }

function Get-MdReaderRoot {
    param($ctx)
    if ($ctx.Root) { return $ctx.Root }
    if ($env:code_root_dir) {
        $dir = Join-Path $env:code_root_dir $mdReaderDir
        if (Test-Path -LiteralPath $dir) { return $dir }
    }
}

# The words of 'export const <Name> = [...]' in a source file of the project
function Get-MdReaderWords {
    param($ctx, [string]$File, [string]$Name)
    $root = Get-MdReaderRoot $ctx
    if (-not $root) { return }
    $path = Join-Path $root $File
    if (-not (Test-Path -LiteralPath $path)) { return }
    Get-CustomCompletionCached "md-reader|$Name|$path" @($path) {
        if ([IO.File]::ReadAllText($path) -match "export const $Name = \[([^\]]*)\]") {
            foreach ($m in [regex]::Matches($Matches[1], "'(\w+)'")) { New-CompletionValue $m.Groups[1].Value }
        }
    }
}

# verify --rule: every rule with what it finds, and its severity
function Get-MdReaderRules {
    param($ctx)
    $root = Get-MdReaderRoot $ctx
    if (-not $root) { return }
    $path = Join-Path $root 'src/lint/rules.ts'
    if (-not (Test-Path -LiteralPath $path)) { return }
    Get-CustomCompletionCached "md-reader|rules|$path" @($path) {
        foreach ($m in [regex]::Matches([IO.File]::ReadAllText($path), "(?m)^  '([\w-]+)': \{ severity: '(\w+)', about: '(.*)' \},")) {
            New-CompletionValue $m.Groups[1].Value "$($m.Groups[2].Value): $($m.Groups[3].Value)"
        }
    }
}

# The vocabulary of the notes: a tag's id, its label
function Get-MdReaderTags {
    if (-not $env:my_notes_path) { return }
    $path = Join-Path $env:my_notes_path 'md_reader/tags.json'
    if (-not (Test-Path -LiteralPath $path)) { return }
    Get-CustomCompletionCached "md-reader|tags|$path" @($path) {
        $vocabulary = ([IO.File]::ReadAllText($path) | ConvertFrom-Json).vocabulary
        foreach ($tag in $vocabulary.PSObject.Properties) { New-CompletionValue $tag.Name $tag.Value.label }
    }
}

# The groups of the vocabulary: a group's id, its label
function Get-MdReaderGroups {
    if (-not $env:my_notes_path) { return }
    $path = Join-Path $env:my_notes_path 'md_reader/tags.json'
    if (-not (Test-Path -LiteralPath $path)) { return }
    Get-CustomCompletionCached "md-reader|groups|$path" @($path) {
        $groups = ([IO.File]::ReadAllText($path) | ConvertFrom-Json).groups
        foreach ($group in $groups.PSObject.Properties) { New-CompletionValue $group.Name $group.Value.label }
    }
}

$mdReaderValues = @{
    dir     = '<dir>'
    file    = '<file>'
    port    = $mdReaderPorts
    sort    = { param($ctx) Get-MdReaderWords $ctx 'src/core/list.ts' 'SORT_KEYS' }
    group   = { param($ctx) Get-MdReaderWords $ctx 'src/core/list.ts' 'GROUP_KEYS' }
    states  = { param($ctx) Get-CommaListValues $ctx.Word @(Get-MdReaderWords $ctx 'src/core/list.ts' 'READ_STATES') }
    langs   = { param($ctx) Get-CommaListValues $ctx.Word @((New-CompletionValue 'en' 'in English'), (New-CompletionValue 'sv' 'in Swedish'), (New-CompletionValue 'both' 'in both')) }
    tag     = { Get-MdReaderTags }
    tags    = { param($ctx) Get-CommaListValues $ctx.Word @(Get-MdReaderTags) }
    filter  = { param($ctx) Get-CommaListValues $ctx.Word (@(Get-MdReaderTags) + @(New-CompletionValue 'untagged' 'the notes without tags')) }
    tagmode = [ordered]@{ any = 'one of the tags is enough'; all = 'every one of them'; main = 'as the main category' }
    period  = [ordered]@{ busy = 'since the notes got busy'; '90' = 'the last 90 days'; '30' = 'the last 30 days'; all = 'all time' }
    category = { Get-MdReaderGroups }
    lang    = [ordered]@{ en = 'in English'; sv = 'in Swedish'; both = 'in both' }
    rules   = { param($ctx) Get-CommaListValues $ctx.Word @(Get-MdReaderRules $ctx) }
    note    = { param($ctx) if ($env:my_notes_path) { Get-PathValues $ctx.Word -Filter '*.md' -Base $env:my_notes_path } }
    folder  = { param($ctx) if ($env:my_notes_path) { Get-PathValues $ctx.Word -Dirs -Base $env:my_notes_path } }
    version = [ordered]@{ en = 'read in English'; sv = 'read in Swedish' }
    verify  = {
        param($ctx)
        if ($env:my_notes_path) { Get-PathValues $ctx.Word -Filter '*.md' -Base $env:my_notes_path }
        New-CompletionValue 'rules' 'what is checked'
    }
    limit   = [ordered]@{ '10' = '10'; '20' = '20'; '50' = '50' }
    tagverb = [ordered]@{ list = 'the vocabulary'; find = 'the tag a text means'; set = 'a note''s tags, the main category first'; merge = 'one tag into another' }
    # tags set <note> <a,b>, tags merge <from> <into>, tags find <text>
    tagarg  = {
        param($ctx)
        $bare = @(Get-CustomCompletionBareWords $ctx.Spec $ctx.Words | ForEach-Object { $ctx.Words[$_] })
        if ($bare[0] -eq 'set' -and $bare.Count -eq 1 -and $env:my_notes_path) { Get-PathValues $ctx.Word -Filter '*.md' -Base $env:my_notes_path }
        elseif ($bare[0] -eq 'set') { Get-CommaListValues $ctx.Word @(Get-MdReaderTags) }
        elseif ($bare[0] -eq 'merge') { Get-MdReaderTags | Where-Object { $bare -notcontains $_.Value } }
    }
}

Register-CustomCompletion @{
    Commands      = @('md-reader-cli')
    ProjectMarker = $mdReaderMarker
    ProjectDir    = $mdReaderDir
    RequireRoot   = $true
    Title         = 'md-reader'
    Launchers     = @(New-NodeLauncher -Script 'cli.ts')
    Options       = @($mdReaderHelp, $mdReaderNotes, $mdReaderCache, $mdReaderPhone, $mdReaderJson)
    Values        = $mdReaderValues
    Subcommands   = [ordered]@{
        list    = @{
            Help       = 'the shown notes'
            Options    = @(
                @{ Short = 's'; Long = 'sort'; Arg = 'sort'; Help = 'by what' }
                @{ Long = 'asc'; Help = 'the first or oldest on top' }
                @{ Long = 'desc'; Help = 'the last or newest on top' }
                @{ Short = 'g'; Long = 'group'; Arg = 'group'; Help = 'in groups' }
                @{ Short = 't'; Long = 'tag'; Arg = 'filter'; Help = 'with these tags (a,b)' }
                @{ Long = 'tag-mode'; Arg = 'tagmode'; Help = 'any or all of them, or as the main one' }
                @{ Long = 'state'; Arg = 'states'; Help = 'the reading state (a,b)' }
                @{ Long = 'lang'; Arg = 'langs'; Help = 'the language of the text (a,b)' }
                @{ Long = 'uncommitted'; Help = 'only files with uncommitted changes' }
                @{ Long = 'hidden'; Help = 'what the ignore rules hide, and by which rule' }
            )
            Positional = @{ Arg = 'folder'; Max = 1 }
        }
        info    = @{
            Help       = 'everything about one note'
            Options    = @(@{ Long = 'show-cmd'; Help = 'print the git commands instead' })
            Positional = @{ Arg = 'note'; Max = 1 }
        }
        search  = @{
            Help       = 'titles, paths, tags and full text'
            Options    = @(@{ Short = 'n'; Long = 'limit'; Arg = 'limit'; Help = 'how many at most' })
            Positional = @{ Arg = 'words' }
        }
        verify  = @{
            Help       = 'markdown that renders wrong or badly'
            Options    = @(
                @{ Short = 'e'; Long = 'errors-only'; Help = 'no warnings' }
                @{ Short = 'r'; Long = 'rule'; Arg = 'rules'; Help = 'only these rules (a,b)' }
                @{ Long = 'summary'; Help = 'only the counts per rule' }
                @{ Long = 'external'; Help = 'also asks the web whether the linked addresses still exist' }
            )
            Positional = @{ Arg = 'verify'; Max = 1 }
        }
        pair    = @{ Help = 'how the two versions of a note differ'; Positional = @{ Arg = 'note'; Max = 1 } }
        stats   = @{
            Help       = 'the numbers of the statistics page'
            Options    = @(
                @{ Short = 'p'; Long = 'period'; Arg = 'period'; Help = 'which time' }
                @{ Short = 'c'; Long = 'category'; Arg = 'category'; Help = 'only one group of tags' }
                @{ Long = 'lang'; Arg = 'lang'; Help = 'the language of the text' }
                @{ Long = 'without-pass'; Help = 'without what the content pass changed' }
            )
            Positional = @{ Arg = 'folder'; Max = 1 }
        }
        related = @{
            Help       = 'the notes next to one, or how all are connected'
            Options    = @(@{ Short = 'n'; Long = 'limit'; Arg = 'limit'; Help = 'how many at most' })
            Positional = @{ Arg = 'note'; Max = 1 }
        }
        state   = @{ Help = 'the state files: counts and problems' }
        tags    = @{
            Help       = 'the vocabulary, and a note''s tags'
            Options    = @(@{ Short = 'w'; Long = 'write'; Help = 'write it to the checkout (else a dry run)' })
            Positional = @(@{ Arg = 'tagverb'; Max = 1 }, @{ Arg = 'tagarg'; Max = 2 })
        }
        preview = @{ Help = 'what waits on this PC and would be saved' }
        save    = @{
            Help    = 'commits what waits on top of upstream and pushes it'
            Options = @(
                @{ Long = 'ops'; Arg = 'file'; Help = 'these operations instead, a json list (- for stdin)' }
                @{ Long = 'device'; Arg = 'device'; Help = 'the phone they come from' }
                @{ Long = 'sync-id'; Arg = 'id'; Help = 'the same again for a retry' }
            )
        }
        export  = @{
            Help    = 'the notes as a phone takes them along: number, size and hash'
            Options = @(
                @{ Short = 'o'; Long = 'out'; Arg = 'dir'; Help = 'writes them there, a new or empty dir' }
                @{ Long = 'have'; Arg = 'hash'; Help = 'not when it is this one' }
                @{ Long = 'pull'; Help = 'git pull first, only forward' }
            )
        }
        'read-version' = @{
            Help       = 'what changed in a note since a version of it'
            Options    = @(
                @{ Long = 'from'; Arg = 'blob'; Help = 'that version, a blob id' }
                @{ Long = 'lang'; Arg = 'version'; Help = 'the language it was read in' }
            )
            Positional = @{ Arg = 'note'; Max = 1 }
        }
    }
}

Register-CustomCompletion @{
    Commands      = @('md-reader-server')
    ProjectMarker = $mdReaderMarker
    ProjectDir    = $mdReaderDir
    RequireRoot   = $true
    Title         = 'md-reader''s server'
    Launchers     = @(New-NodeLauncher -Script 'main.ts')
    Options       = @(
        $mdReaderHelp
        @{ Short = 'p'; Long = 'port'; Arg = 'port'; Help = 'the port on 127.0.0.1' }
        $mdReaderNotes
        $mdReaderCache
        @{ Long = 'log'; Arg = 'file'; Help = 'a log file as well' }
        @{ Long = 'read-only'; Help = 'only look: nothing is fetched or saved' }
    )
    Values        = $mdReaderValues
}

Register-CustomCompletion @{
    Commands      = @('run')
    ProjectMarker = $mdReaderMarker
    RequireRoot   = $true
    IgnoreCase    = $true
    Title         = 'md-reader''s run.ps1'
    Options       = @(
        @{ Name = '-Build'; Aliases = @('--build'); Help = 'build the site also when the build is up to date' }
        @{ Name = '-NoRun'; Aliases = @('--no-run'); Help = 'only install and build' }
        @{ Name = '-NoOpen'; Aliases = @('--no-open'); Help = 'no browser' }
        @{ Name = '-Port'; Aliases = @('--port'); Arg = 'port'; Help = 'the port of the server' }
        @{ Name = '-Notes'; Aliases = @('--notes'); Arg = 'dir'; Help = 'the notes to read (as the positional)' }
        @{ Name = '-ReadOnly'; Aliases = @('--read-only'); Help = 'only look: nothing is fetched or saved' }
        @{ Name = '-Log'; Aliases = @('--log'); Arg = 'file'; Help = 'a log file as well' }
        @{ Name = '-Path'; Aliases = @('--path'); Arg = 'dir'; Help = 'another checkout of md-reader' }
        @{ Name = '-ShowCmd'; Aliases = @('--show-cmd'); Help = 'print the commands instead of running them' }
        @{ Name = '-Help'; Aliases = @('--help', '-h'); Help = 'the help' }
    )
    Positional    = @{ Arg = 'dir'; Max = 1; ExcludedBy = @('Notes') }
    Values        = $mdReaderValues
}

Register-CustomCompletion @{
    Commands      = @('make_test_notes')
    ProjectMarker = $mdReaderMarker
    ProjectDir    = $mdReaderDir
    RequireRoot   = $true
    Title         = 'make_test_notes.ts'
    Launchers     = @(New-NodeLauncher -Script 'make_test_notes.ts')
    Options       = @(
        $mdReaderHelp
        @{ Long = 'dir'; Arg = 'dir'; Help = 'where to make it (as the positional)' }
        @{ Long = 'force'; Help = 'replace the test repo an earlier run made there' }
        @{ Long = 'show-cmd'; Help = 'print the git commands instead' }
    )
    Positional    = @{ Arg = 'dir'; Max = 1; ExcludedBy = @('dir') }
    Values        = $mdReaderValues
}

Register-CustomCompletion @{
    Commands      = @('spell_notes')
    ProjectMarker = $mdReaderMarker
    ProjectDir    = $mdReaderDir
    RequireRoot   = $true
    Title         = 'spell_notes.ts'
    Launchers     = @(New-NodeLauncher -Script 'spell_notes.ts')
    Options       = @(
        $mdReaderHelp
        @{ Long = 'note'; Arg = 'note'; Help = 'a note or a dir of notes (as the positional)' }
        $mdReaderNotes
        @{ Short = 'q'; Long = 'quotes'; Help = 'also the words in quotes' }
        @{ Short = 'a'; Long = 'all'; Help = 'also the words that other notes use too' }
        @{ Long = 'show-cmd'; Help = 'print the command that asks the dictionary' }
    )
    Positional    = @{ Arg = 'note' }
    Values        = $mdReaderValues
}

# What the phone app is made with (its sync_data.py runs them): the icons as drawables, the test fixtures
$mdReaderOut = @{ Long = 'out'; Arg = 'dir'; Help = 'the dir to write to (as the positional)' }
$mdReaderPhoneScripts = [ordered]@{
    phone_icons    = @($mdReaderHelp, $mdReaderOut, @{ Long = 'list'; Help = 'the names of the icons, nothing written' })
    phone_fixtures = @($mdReaderHelp, $mdReaderOut)
}
foreach ($name in $mdReaderPhoneScripts.Keys) {
    Register-CustomCompletion @{
        Commands      = @($name)
        ProjectMarker = $mdReaderMarker
        ProjectDir    = $mdReaderDir
        RequireRoot   = $true
        Title         = "$name.ts"
        Launchers     = @(New-NodeLauncher -Script "$name.ts")
        Options       = $mdReaderPhoneScripts[$name]
        Positional    = @{ Arg = 'dir'; Max = 1; ExcludedBy = @('out') }
        Values        = $mdReaderValues
    }
}

# playtest.py --only: the check_<name> functions of the modules next to it
function Get-MdReaderChecks {
    param($ctx)
    $root = Get-MdReaderRoot $ctx
    if (-not $root) { return }
    $files = @(Get-ChildItem -LiteralPath (Join-Path $root 'scripts') -Filter 'playtest_*.py' | ForEach-Object FullName)
    Get-CustomCompletionCached "md-reader|checks|$root" $files {
        foreach ($file in $files) {
            foreach ($m in [regex]::Matches([IO.File]::ReadAllText($file), '(?m)^async def check_(\w+)')) { New-CompletionValue $m.Groups[1].Value ([IO.Path]::GetFileName($file)) }
        }
    }
}

Register-CustomCompletion @{
    Commands      = @('test_pc_routes')
    ProjectMarker = $mdReaderMarker
    RequireRoot   = $true
    Title         = 'md-reader''s test_pc_routes.py'
    Launchers     = @(New-PythonLauncher -Script 'test_pc_routes.py' -Named)
    Source        = 'scripts/test_pc_routes.py'
    SourceInRoot  = $true
    GivenValues   = @{
        port = [ordered]@{ '8814' = 'the default'; '8815' = 'another one' }
        bg   = '<dir>'
        dir  = '<dir>'
    }
    GivenHelp     = @{}
    GivenOptions  = @()
    Load          = $ScriptSpecLoad
}

$mdReaderThemes = @((New-CompletionValue 'dark' 'gruvbox dark'), (New-CompletionValue 'light' 'gruvbox light'))
Register-CustomCompletion @{
    Commands      = @('playtest')
    ProjectMarker = $mdReaderMarker
    RequireRoot   = $true
    Title         = 'md-reader''s playtest.py'
    Launchers     = @(New-PythonLauncher -Script 'playtest.py' -Named)
    Source        = 'scripts/playtest.py'
    SourceInRoot  = $true
    GivenValues   = @{
        only   = { param($ctx) Get-CommaListValues $ctx.Word @(Get-MdReaderChecks $ctx) }
        themes = { param($ctx) Get-CommaListValues $ctx.Word $mdReaderThemes }.GetNewClosure()
        lanes  = [ordered]@{ '1' = 'one after the other'; '2' = '2'; '4' = '4' }
        font   = [ordered]@{ inter = 'Inter'; atkinson = 'Atkinson Hyperlegible'; literata = 'Literata'; 'source-serif' = 'Source Serif' }
        widths = [ordered]@{ '1440,1024,390' = 'wide, middle, a phone'; '360' = 'the narrowest'; '1440' = 'wide' }
        shots  = '<dir>'
        notes  = '<dir>'
    }
    GivenHelp     = @{}
    GivenOptions  = @()
    Load          = $ScriptSpecLoad
}

Register-CustomCompletion @{
    Commands      = @('bench')
    ProjectMarker = $mdReaderMarker
    RequireRoot   = $true
    Title         = 'md-reader''s bench.py'
    Launchers     = @(New-PythonLauncher -Script 'bench.py' -Named)
    Source        = 'scripts/bench.py'
    SourceInRoot  = $true
    GivenValues   = @{
        note   = { param($ctx) if ($env:my_notes_path) { Get-PathValues $ctx.Word -Filter '*.md' -Base $env:my_notes_path } }
        only   = { param($ctx) Get-CommaListValues $ctx.Word @((New-CompletionValue 'notes' 'opening and scrolling a note'), (New-CompletionValue 'list' 'filters and the search'), (New-CompletionValue 'statistics' 'the charts'), (New-CompletionValue 'graph' 'opening the graph and dragging in it')) }
        rounds = [ordered]@{ '3' = 'quick'; '7' = '7'; '15' = 'steadier' }
        notes  = '<dir>'
        dir    = '<dir>'
    }
    GivenHelp     = @{}
    GivenOptions  = @()
    Load          = $ScriptSpecLoad
}

Register-CustomCompletion @{
    Commands      = @('look_note')
    ProjectMarker = $mdReaderMarker
    RequireRoot   = $true
    Title         = 'md-reader''s look_note.py'
    Launchers     = @(New-PythonLauncher -Script 'look_note.py' -Named)
    Source        = 'scripts/look_note.py'
    SourceInRoot  = $true
    GivenValues   = @{
        note     = { param($ctx) if ($env:my_notes_path) { Get-PathValues $ctx.Word -Filter '*.md' -Base $env:my_notes_path } }
        paths    = { param($ctx) if ($env:my_notes_path) { Get-PathValues $ctx.Word -Filter '*.md' -Base $env:my_notes_path } }
        themes   = { param($ctx) Get-CommaListValues $ctx.Word @((New-CompletionValue 'dark' 'gruvbox dark'), (New-CompletionValue 'light' 'gruvbox light')) }
        widths   = [ordered]@{ '1280' = 'a window on a PC'; '390' = 'a phone'; '1280,390' = 'both' }
        headings = '<begins with,...>'
        notes    = '<dir>'
        out      = '<dir>'
    }
    GivenHelp     = @{}
    GivenOptions  = @()
    Load          = $ScriptSpecLoad
}
