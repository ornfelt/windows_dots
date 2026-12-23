# Scripts that take words instead of options (.ioq3 run vk map=q3dm17): plain words and name=value
# in any order, read by the script from $args. (_words.zsh does this in zsh.)
#
#   Register-WordCompletion -Name ioq3 -First $WordRunCommands -Words ([ordered]@{
#       win = 'windowed'                                a word, offered until it is on the line
#       'map=' = 'start on this map', $values           name=, with a value source of _lib.ps1
#   })
#
#   -Name     the my_scripts\<name>.ps1 (its alias too), as in _scripts.ps1
#   -First    the first word's values (left out: -Words from the start); -Words: the ones after it. Both a
#             table as above or a { param($ctx) ... }
#   -Options  the script's options with dashes
#   -Values   the values of those options

function Get-WordValues {
    param($Ctx, $Words)
    if ($Words -is [scriptblock]) { return & $Words $Ctx }
    if ($Ctx.Word -match '^(-*([\w]+)=)(.*)$') {
        $head = $Matches[1]
        $rest = $Matches[3]
        $source = @($Words["$($Matches[2])="])[1]
        if ($null -eq $source) { return }
        $inner = $Ctx.Clone()
        $inner.Word = $rest
        $values = if ($source -is [string]) { Get-PathValues $rest -Dirs:($source -eq '<dir>') }
            else { Get-CustomCompletionValues @{ Values = @{ value = $source } } 'value' $inner }
        foreach ($value in $values) { New-CompletionValue "$head$($value.Value)" $value.Help }
        return
    }
    foreach ($entry in $Words.GetEnumerator()) {
        $used = if ($entry.Key.EndsWith('=')) { @($Ctx.Words | Where-Object { $_.TrimStart('-') -like "$($entry.Key)*" }) } else { $Ctx.Words -contains $entry.Key }
        if (-not $used) { New-CompletionValue $entry.Key @($entry.Value)[0] }
    }
}

function Register-WordCompletion {
    param([string]$Name, $First, $Words, $Options = @(), [hashtable]$Values = @{})
    $positional = @(if ($First) { @{ Arg = 'first'; Max = 1 } }
        if ($Words) { @{ Arg = 'words'; Max = [int]::MaxValue } })
    $sources = $Values.Clone()
    $sources.first = { param($ctx) Get-WordValues $ctx $First }.GetNewClosure()
    $sources.words = { param($ctx) Get-WordValues $ctx $Words }.GetNewClosure()
    Register-CustomCompletion @{
        Commands      = @($Name)
        ProjectMarker = @(Get-MyScriptMarker $Name)
        RequireRoot   = $true
        PathOnly      = $true
        IgnoreCase    = $true
        Options       = $Options
        Positional    = $positional
        Values        = $sources
    }
}

$WordHelpOption = @{ Name = '--help'; Aliases = @('-h', '-help'); Help = 'the help' }

# The first word of the launchers: nothing runs without it
$WordRunCommands = [ordered]@{ run = 'start it, with the options after it'; help = 'the help' }

# The programming languages the my_scripts take, as each of them spells them (its own aliases too)
$ScriptLanguages = [ordered]@{
    c = 'C'; cs = 'C# (c#, csharp)'; cpp = 'C++ (c++)'; go = 'Go (golang)'; java = 'Java'; js = 'JavaScript (javascript)'
    ts = 'TypeScript (typescript)'; py = 'Python (python)'; rust = 'Rust (rs)'
}

# Tables joined into one, in order
function Join-WordTables {
    $joined = [ordered]@{}
    foreach ($table in $args) { foreach ($key in $table.Keys) { $joined[$key] = $table[$key] } }
    $joined
}

# The child dirs of a dir, those with a file of that name in them when one is given
function Get-ChildDirValues {
    param([string]$Dir, [string]$Filter = '*', [string]$With, [string]$Help = '')
    if (-not (Test-Path -LiteralPath $Dir)) { return }
    foreach ($item in Get-ChildItem -LiteralPath $Dir -Directory -Filter $Filter) {
        if (-not $With -or (Test-Path -LiteralPath (Join-Path $item.FullName $With))) { New-CompletionValue $item.Name $Help }
    }
}
