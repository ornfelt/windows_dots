# Scripts completed from their own source: the options are read from a .ps1's param() block or a
# .py's add_argument calls at the first Tab and kept until the script changes, so a new option needs
# no edit here. Nothing is ever run. (_scripts.zsh, _pyargs.zsh and _shargs.zsh do this in zsh.)
#
#   Register-ScriptCompletion -Name gc -Source '{my_notes_path}/scripts/files/git_scripts/git_checkout.py' `
#       -Values @{ source = { param($ctx) ... } } -Help @{ count = 'how many results' }
#
#   -Name     the my_scripts\<name>.ps1 that runs it, and so its alias (.gc). It completes only as that
#             script (or alias), so PowerShell's own gc, gp, help, ... keep their Tab. Left out for a
#             script without a wrapper
#   -Source   the script with the args, {ENV_VAR}/path (the default: my_scripts\<name>.ps1 itself). A
#             .py completes behind python / py too, a .ps1 also by its own name
#   -Values   arg name (a parameter's or a long option's name without its dashes, a positional's name)
#             -> a value source of _lib.ps1. With choices in the source (ValidateSet, choices=) a fixed
#             list only gives them their help, so a new choice is offered too
#   -Help     arg name -> help, for the args without a comment or a help text in the source
#   -Options  more options, for what the script reads by hand
#   -Function a function of the profile that runs it (run_health_check), and so its aliases
#   -WrapperOnly  only the my_scripts\<name>.ps1, when another line registers the source itself
#
# A project's script, found by the project's markers, gets a spec by hand with Load = $ScriptSpecLoad,
# Source = its path in the project root and SourceInRoot = $true (GivenValues / GivenHelp /
# GivenOptions as -Values / -Help / -Options): the args of the clone the line is in.
#
# A [string[]] parameter's values are completed as a comma separated list. Args whose name says so
# complete dirs / files. Subparsers are not read: such a script gets a spec by hand.
#
#   Get-PyTable <script> <NAME>    the entries of a table at the top of a .py script (NAME = [...],
#                                  (...) or {...}): the first string of each, the first text after it as the help
#   Resolve-ScriptPath '{ENV_VAR}/path'
#   Get-PathValues <word> [-Dirs] [-Filter '*.log'] [-Base <dir>]   the files and dirs a word may go on to, for a
#                                  helper that offers names and paths

$ScriptArgDirNames = '^RepoPath$|(^|[-_ ])(dirs?|directory|folder|root|repo)s?$|Dirs?$|Root$'
$ScriptArgFileNames = '(^|[-_ ])(files?|paths?|out|output|log|exe|csv|json|script|image)$|(File|Path|Files)$'
# args that mean the same in every script, for the ones whose choices are in another module
$ScriptArgDefaults = @{
    'cmd-shell' = [ordered]@{ powershell = 'PowerShell (the default on Windows)'; bash = 'bash' }
}
$ScriptArgHelpDefaults = @{
    help = 'the help'; version = 'the version'; picker = 'the picker'; limit = 'at most this many (0 = all)'
    CaseSensitive = 'case sensitive'; 'ignore-case' = 'ignore case'; sort = 'the order'; Dir = 'the dir'
}

function Resolve-ScriptPath {
    param([string]$Path)
    [regex]::Replace($Path, '^\{(\w+)\}', { param($m) [Environment]::GetEnvironmentVariable($m.Groups[1].Value) })
}

# The help of options as the source prints or tables it, for the args without a help of their own:
#   -NoRecurse   only the top dir | "--detach": "no branch" | @('-Follow', 'track renames') | ("  --reverse", "...")
$ScriptHelpLine = [regex]::new('(?m)(?:^[#\s]*|["''])[ \t]*(?<names>-{1,2}[A-Za-z][\w-]*(?:(?:[ \t]*[,|/][ \t]*|[ \t]+)-{1,2}[A-Za-z][\w-]*)*)' +
    '(?:[ =](?![ \t])[^"''\n]{0,28}?)?(?:["''][ \t]*[:,][ \t]*(?:"(?<text>[^"\n]+)"|''(?<text>[^''\n]+)'')|(?:[ \t]{2,}|[ \t]+- )(?<text>[A-Za-z(<][^\n]*))', 'Compiled')

function Get-SourceHelp {
    param([string]$Source)
    $help = New-Object System.Collections.Hashtable ([StringComparer]::Ordinal)
    foreach ($found in $ScriptHelpLine.Matches($Source)) {
        $text = $found.Groups['text'].Value.Trim().TrimEnd('"', "'").Trim()
        if (-not $text.Contains(' ')) { continue }
        foreach ($name in [regex]::Matches($found.Groups['names'].Value, '-{1,2}[A-Za-z][\w-]*')) {
            if (-not $help[$name.Value]) { $help[$name.Value] = $text }
        }
    }
    $help
}

# Fills in the missing help texts of a script's args
function Add-SourceHelp {
    param($Entries, [string]$Source)
    if (@($Entries | Where-Object { -not $_.Help }).Count) {
        $texts = Get-SourceHelp $Source
        foreach ($entry in $Entries) {
            # the long name first: a table of git's own flags has other meanings for -b, -C
            foreach ($name in $entry.Names | Sort-Object { -$_.Length }) { if (-not $entry.Help -and $texts[$name]) { $entry.Help = $texts[$name] } }
            if (-not $entry.Help -and $ScriptArgHelpDefaults[$entry.Arg]) { $entry.Help = $ScriptArgHelpDefaults[$entry.Arg] }
        }
    }
    $Entries
}

function Get-PathValues {
    param([string]$Word, [switch]$Dirs, [string]$Filter = '*', [string]$Base)
    $head = if ($Word -match '^(.*[\\/])') { $Matches[1] } else { '' }
    $dir = Expand-CustomCompletionPath $head
    if (-not [IO.Path]::IsPathRooted($dir)) { $dir = Join-Path $(if ($Base) { $Base } else { (Get-Location).ProviderPath }) $dir }
    foreach ($item in Get-ChildItem -LiteralPath $dir -ErrorAction SilentlyContinue) {
        if ($item.PSIsContainer) { New-CompletionValue "$head$($item.Name)" 'dir' }
        elseif (-not $Dirs -and $item.Name -like $Filter) { New-CompletionValue "$head$($item.Name)" 'file' }
    }
}

# --- .ps1: the param() block ---------------------------------------------------------------------

# The args of a script: @{ Names; Arg (its key); Takes ('', 'one', 'many'); Repeat; List; Choices; Help; Position }
function Read-Ps1Args {
    param([string]$File)
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($File, [ref]$tokens, [ref]$errors)
    if (-not $ast.ParamBlock) { return }
    $about = @{}
    try { $about = $ast.GetHelpContent().Parameters } catch { }
    # a comment's text by the line it ends on, for the ones right above a parameter
    $comments = @{}
    # and the usage lines of the header: -Top, -n N    how many dirs
    $usage = @{}
    foreach ($token in $tokens) {
        if ($token.Kind -ne 'Comment' -or $token.Text.StartsWith('<#')) { continue }
        if ($token.Extent.StartOffset -gt $ast.ParamBlock.Extent.EndOffset) { break }
        $text = $token.Text.TrimStart('#').Trim()
        if ($text -cmatch '^-(\w+)(?:,? (?:-\w+|[A-Z]+))*\s{2,}(\S.*)$') { $usage[$Matches[1]] = $Matches[2] }
        if ($text -notmatch '-{3,}|={3,}') { $comments[$token.Extent.StartLineNumber] = $text }
    }
    $order = 0
    $positions = @($ast.ParamBlock.Parameters | Where-Object { $_.Extent.Text -match '\bPosition\s*=|ValueFromRemainingArguments' }).Count
    foreach ($parameter in $ast.ParamBlock.Parameters) {
        $name = $parameter.Name.VariablePath.UserPath
        $type = $parameter.StaticType
        $entry = @{ Names = @("-$name"); Arg = $name; Takes = 'one'; List = $type.IsArray; Choices = @(); Help = ''; Position = -1 }
        $hidden = $false
        foreach ($attribute in $parameter.Attributes) {
            if ($attribute -isnot [System.Management.Automation.Language.AttributeAst]) { continue }
            switch ($attribute.TypeName.Name) {
                'Alias' { foreach ($value in $attribute.PositionalArguments) { $entry.Names += "-$($value.Value)" } }
                'ValidateSet' { $entry.Choices = @($attribute.PositionalArguments | ForEach-Object { New-CompletionValue "$($_.Value)" '' }) }
                'Parameter' {
                    foreach ($argument in $attribute.NamedArguments) {
                        if ($argument.ArgumentName -eq 'Position') { $entry.Position = [int]$argument.Argument.Value }
                        if ($argument.ArgumentName -eq 'ValueFromRemainingArguments') { $entry.Remaining = $true }
                        if ($argument.ArgumentName -eq 'DontShow') { $hidden = $true }
                    }
                }
            }
        }
        if ($hidden) { continue }
        if ($type -eq [switch]) { $entry.Takes = '' }
        if ($type -eq [bool]) {
            $entry.Choices = @('$true', '$false' | ForEach-Object { [pscustomobject]@{ Value = $_; Help = $_; Raw = $true } })
        }
        if ($entry.Remaining) { $entry.Position = [int]::MaxValue }
        elseif (-not $positions -and $entry.Takes) { $entry.Position = $order++ }
        $line = $parameter.Extent.StartLineNumber - 1
        $lines = @(while ($comments[$line]) { $comments[$line]; $line-- })
        [array]::Reverse($lines)
        $entry.Help = $lines -join ' '
        if ($usage[$name]) { $entry.Help = $usage[$name] }
        if (-not $entry.Help -and $about -and $about[$name.ToUpper()]) { $entry.Help = $about[$name.ToUpper()].Trim() }
        # the choices explained there (Recent   the newest first), then its first line only
        foreach ($choice in $entry.Choices) {
            if (-not $choice.Help -and $entry.Help -match ('(?m)^\s*' + [regex]::Escape($choice.Value) + '(?:\s{2,}|\s+--?\s+)(\S.*?)\s*$')) { $choice.Help = $Matches[1] }
        }
        $entry.Help = ($entry.Help -split '\r?\n')[0].Trim()
        $entry
    }
}

# --- .py: the add_argument calls -----------------------------------------------------------------

$PyString = '(?:\b[rRbBuUfF]{1,2})?(?:"""(?:\\.|[^\\])*?"""|''''''(?:\\.|[^\\])*?''''''|"(?:\\.|[^"\\\n])*"|''(?:\\.|[^''\\\n])*'')'
# text up to a bracket that closes one opened before it
$PyBalanced = '(?>' + $PyString + '|\#[^\n]*|[^"''#()\[\]{}]+|(?<d>[(\[{])|(?<-d>[)\]}]))*'
$PyToken = [regex]::new($PyString + '|\#[^\n]*|[(\[{]|[)\]}]|,|[^"''#()\[\]{},]+', 'Singleline, Compiled')
$PyCall = [regex]::new('(?m)^[^#\n]*?\.add_argument\((?<body>(?s:' + $PyBalanced + '))\)')

# The comma separated parts of an expression's text, brackets and strings kept together
function Split-PyItems {
    param([string]$Text)
    $depth = 0
    $item = New-Object System.Text.StringBuilder
    foreach ($token in $PyToken.Matches($Text)) {
        $value = $token.Value
        $first = $value[0]
        if ($first -eq '#') { continue }
        if ($value.Length -eq 1) {
            if ('([{'.Contains($value)) { $depth++ }
            elseif (')]}'.Contains($value)) { $depth-- }
            elseif ($first -eq ',' -and $depth -eq 0) {
                $item.ToString().Trim()
                [void]$item.Clear()
                continue
            }
        }
        [void]$item.Append($value)
    }
    $last = $item.ToString().Trim()
    if ($last) { $last }
}

# The expression of NAME = ... at the top level of the source, '' when there is none
function Get-PyConstant {
    param([string]$Source, [string]$Name)
    $found = [regex]::Match($Source, '(?m)^' + [regex]::Escape($Name) + '[ \t]*(?::[^=\n]+)?=[ \t]*(?<value>[(\[{](?s:' + $PyBalanced + ')[)\]}]|[^\n]*)')
    if ($found.Success) { return ($found.Groups['value'].Value -replace '^([^"''#]*?)\s*#.*$', '$1').Trim() }
    # A, B = "a", "b"
    $found = [regex]::Match($Source, '(?m)^(?<names>\w+(?:,[ \t]*\w+)*,[ \t]*\w+)[ \t]*=[ \t]*(?<values>[^\n]*)(?<=^[^=\n]*\b' + [regex]::Escape($Name) + '\b[^=\n]*=[^\n]*)')
    if (-not $found.Success) { return '' }
    $at = [array]::IndexOf(@($found.Groups['names'].Value -split ',\s*'), $Name)
    $values = @(Split-PyItems $found.Groups['values'].Value)
    if ($at -ge 0 -and $at -lt $values.Count) { $values[$at] } else { '' }
}

# A text expression: its strings joined, constants of the source in {NAME} and % put in
function Get-PyText {
    param([string]$Source, [string]$Text, [int]$Depth = 0)
    if ($Text -match '^\w+$' -and $Text -notmatch '^\d') {
        $constant = if ($Depth -lt 4) { Get-PyConstant $Source $Text } else { '' }
        return $(if ($constant) { Get-PyText $Source $constant ($Depth + 1) } else { '' })
    }
    $strings = [regex]::Matches($Text, $PyString, 'Singleline')
    if (-not $strings.Count) { return $Text }
    $parts = foreach ($string in $strings) {
        $value = $string.Value
        $isFormat = $value -match '^[rRbBuU]*[fF]'
        $value = $value -replace '^[rRbBuUfF]+', ''
        $quotes = if ($value -match '^("""|'''''')') { 3 } else { 1 }
        $value = $value.Substring($quotes, $value.Length - 2 * $quotes)
        if ($isFormat) {
            $value = [regex]::Replace($value, '\{([A-Za-z_]\w*)[^{}]*\}', { param($m) Get-PyText $Source $m.Groups[1].Value ($Depth + 1) })
        }
        $value
    }
    $joined = -join $parts
    if ($Text -match '["'')]\s*%\s*\(?\s*([\w, ]+?)\s*,?\s*\)?$') {
        foreach ($name in $Matches[1] -split '\s*,\s*') {
            $value = Get-PyText $Source $name ($Depth + 1)
            $joined = [regex]::new('%[-0-9.]*[sdgfr]').Replace($joined, $value.Replace('$', '$$'), 1)
        }
    }
    ($joined -replace '\\n', ' ' -replace '\\(["''\\])', '$1').Trim()
}

# The strings (or numbers) of a list, tuple, set, dict (its keys), or of a name of one, as values: an
# entry with more than one string (a table's row) has the first text of the others as the help
function Get-PyWords {
    param([string]$Source, [string]$Text, [int]$Depth = 0)
    $Text = $Text.Trim()
    if ($Depth -gt 6 -or -not $Text) { return }
    if ($Text -match '^\*?(\w+)(?:\.keys\(\))?$' -and $Text -notmatch '^\d') { Get-PyWords $Source (Get-PyConstant $Source $Matches[1]) ($Depth + 1); return }
    if ($Text -match '(?s)^(?:sorted|list|tuple|set|frozenset)\((.*)\)$') { Get-PyWords $Source $Matches[1] ($Depth + 1); return }
    if ($Text -match '(?s)^[(\[{]?\s*\w+(?:\[\d\]|\.\w+)?(?:\s*:\s*\w+)?\s+for\s+.*?\s+in\s+(\w+)') { Get-PyWords $Source $Matches[1] ($Depth + 1); return }
    if ($Text -match '(?s)^\s*[(\[{].*[)\]}]\s*\+|^\w+\s*\+') {
        foreach ($part in $Text -split '\s+\+\s+') { Get-PyWords $Source $part ($Depth + 1) }
        return
    }
    if ($Text -notmatch '(?s)^[(\[{](.*)[)\]}]$') { return }
    foreach ($item in Split-PyItems $Matches[1]) {
        $strings = [regex]::Matches($item, $PyString, 'Singleline')
        if ($strings.Count) {
            $value = Get-PyText $Source $strings[0].Value
            # the first of the others that is a text, not one more name
            $help = ''
            for ($i = 1; $i -lt $strings.Count -and -not $help.Contains(' '); $i++) { $help = Get-PyText $Source $strings[$i].Value }
            New-CompletionValue $value $(if ($help.Contains(' ')) { $help } else { '' })
        } elseif ($item -match '^-?[\d.]+$') { New-CompletionValue $item '' }
        elseif ($item -match '^\*?\w+$') {
            $constant = Get-PyConstant $Source $item.TrimStart('*')
            if ($constant -match '^[(\[{]') { Get-PyWords $Source $constant ($Depth + 1) }
            elseif ($constant -match '["'']|^-?[\d.]+$') { New-CompletionValue (Get-PyText $Source $constant) '' }
        }
    }
}

function Get-PyTable {
    param([string]$File, [string]$Name)
    if (-not (Test-Path -LiteralPath $File)) { return }
    Get-CustomCompletionCached "py-table|$File|$Name" @($File) { Get-PyWords ([IO.File]::ReadAllText($File)) $Name }
}

# The args of a script, as Read-Ps1Args gives them
function Read-PyArgs {
    param([string]$File)
    $source = [IO.File]::ReadAllText($File) -replace "`r`n", "`n"
    $flags = 'store_true', 'store_false', 'store_const', 'append_const', 'count', 'version', 'help'
    $order = 0
    $seen = New-Object System.Collections.Hashtable ([StringComparer]::Ordinal)   # -q and -Q differ
    foreach ($call in $PyCall.Matches($source)) {
        $names = @()
        $keywords = @{}
        foreach ($item in Split-PyItems $call.Groups['body'].Value) {
            if ($item -match '(?s)^(\w+)\s*=\s*(.*)$') { $keywords[$Matches[1]] = $Matches[2] }
            elseif ($item -match '^["'']') { $names += Get-PyText $source $item }
        }
        if (-not $names.Count -or $seen[$names[0]] -or "$($keywords.help)" -match 'SUPPRESS') { continue }
        foreach ($name in $names) { $seen[$name] = $true }
        $isOption = $names[0].StartsWith('-')
        $long = @($names | Where-Object { $_.StartsWith('--') })
        $entry = @{ Names = $names; Arg = $(if ($long) { $long[0] } else { $names[0] }).TrimStart('-'); Takes = 'one'; Choices = @(); Position = -1 }
        $action = if ($keywords.action) { (Get-PyText $source $keywords.action) } else { '' }
        $nargs = if ($keywords.nargs) { Get-PyText $source $keywords.nargs } else { '' }
        if ($keywords.action -match 'BooleanOptionalAction') { $entry.Takes = ''; $entry.Negated = $true }
        elseif ($flags -contains $action) { $entry.Takes = '' }
        elseif ($nargs -in '+', '*' -or $nargs -match '^[2-9]$' -or $nargs -match 'REMAINDER') { $entry.Takes = 'many' }
        $entry.Repeat = $action -in 'append', 'count', 'append_const'
        $entry.Numeric = $keywords.type -match '^(int|float)$'
        $entry.Help = if ($keywords.help) { (Get-PyText $source $keywords.help) -replace '\s+', ' ' } else { '' }
        if ($entry.Help.Contains('%')) {
            $default = if ($keywords.default) { Get-PyText $source $keywords.default } else { 'none' }
            $entry.Help = $entry.Help.Replace('%(default)s', $default).Replace('%%', '%')
        }
        if ($keywords.choices) { $entry.Choices = @(Get-PyWords $source $keywords.choices) }
        if (-not $isOption) { $entry.Position = $order++ }
        $entry
    }
    if (-not $seen['--help'] -and $order + $seen.Count) { @{ Names = @('-h', '--help'); Arg = 'help'; Takes = ''; Choices = @(); Help = 'the help'; Position = -1 } }
}

# --- the args as a spec --------------------------------------------------------------------------

# An arg's value source: the one given for it, its choices (with the help of a given list), dirs or files by its name
function Get-ScriptArgValues {
    param($Entry, $Given)
    if ($Entry.Choices.Count) {
        if ($Given -and $Given -isnot [System.Collections.IDictionary]) { return $Given }
        $choices = @($Entry.Choices | ForEach-Object {
            $help = if ($Given) { $Given[$_.Value] } else { $null }
            if (-not $help) { $_ } else { New-CompletionValue $_.Value $help }
        })
        return { $choices }.GetNewClosure()
    }
    if ($Given) { return $Given }
    if ($ScriptArgDefaults[$Entry.Arg]) { return $ScriptArgDefaults[$Entry.Arg] }
    if ($Entry.Numeric) { return $null }
    foreach ($name in @($Entry.Arg) + $Entry.Names) {
        if ($name -cmatch $ScriptArgDirNames) { return '<dir>' }
        if ($name -cmatch $ScriptArgFileNames) { return '<file>' }
    }
    return $null
}

# A comma separated list of a value source's values, unquoted (PowerShell's array)
function New-CommaListSource {
    param($Source)
    if ($null -eq $Source -or $Source -is [string]) { return $Source }
    return {
        param($ctx)
        $values = @(Get-CustomCompletionValues @{ Values = @{ list = $Source } } 'list' $ctx)
        foreach ($value in Get-CommaListValues $ctx.Word $values) {
            [pscustomobject]@{ Value = $value.Value; Help = $value.Help; Raw = $true }
        }
    }.GetNewClosure()
}

function ConvertTo-ScriptSpec {
    param($Entries, [hashtable]$Values, [hashtable]$Help, $MoreOptions)
    $loaded = @{ Options = @($MoreOptions | Where-Object { $_ }); Values = @{}; Positional = $null }
    foreach ($key in $Values.Keys) { $loaded.Values[$key] = $Values[$key] }
    $positionals = @()
    foreach ($entry in $Entries) {
        $about = if ($Help[$entry.Arg]) { $Help[$entry.Arg] } else { $entry.Help }
        if ($entry.Takes) {
            $source = Get-ScriptArgValues $entry $Values[$entry.Arg]
            if ($entry.List) { $source = New-CommaListSource $source }
            $loaded.Values[$entry.Arg] = $source
        }
        if ($entry.Position -ge 0) {
            $max = if ($entry.Remaining -or $entry.Takes -eq 'many') { [int]::MaxValue } else { 1 }
            $positionals += @{ Arg = $entry.Arg; Max = $max; Position = $entry.Position; ExcludedBy = @($entry.Names | Where-Object { $_.StartsWith('-') }) }
        }
        if (-not $entry.Names[0].StartsWith('-')) { continue }
        $option = @{ Help = $about; Repeat = [bool]$entry.Repeat; Many = $entry.Takes -eq 'many' }
        if ($entry.Takes) { $option.Arg = $entry.Arg }
        $aliases = @()
        foreach ($name in $entry.Names) {
            if ($name.StartsWith('--') -and -not $option.Long) { $option.Long = $name.Substring(2) }
            elseif ($name -match '^-[^-]$' -and -not $option.Short -and -not $option.Name) { $option.Short = $name.Substring(1) }
            elseif (-not $name.StartsWith('--') -and -not $option.Name -and -not $option.Long -and -not $option.Short) { $option.Name = $name }
            else { $aliases += $name }
        }
        if ($aliases) { $option.Aliases = $aliases }
        $loaded.Options += $option
        if ($entry.Negated) {
            foreach ($name in $entry.Names | Where-Object { $_.StartsWith('--') }) {
                $loaded.Options += @{ Long = "no-$($name.Substring(2))"; Help = "off: $about" }
            }
        }
    }
    if ($positionals) { $loaded.Positional = @($positionals | Sort-Object { $_.Position }) }
    $loaded
}

# The Load of every script spec: its args, from the cache or read again when the script has changed
$ScriptSpecLoad = {
    param($spec, $ctx)
    $file = if (-not $spec.SourceInRoot) { Resolve-ScriptPath $spec.Source } elseif ($ctx.Root) { Join-Path $ctx.Root $spec.Source }
    if (-not $file -or -not (Test-Path -LiteralPath $file)) { return $false }
    $loaded = Get-CustomCompletionCached "script-args|$file|$($spec.Title)" @($file) {
        $entries = @(Add-SourceHelp @(if ($file -like '*.py') { Read-PyArgs $file } else { Read-Ps1Args $file }) ([IO.File]::ReadAllText($file)))
        ConvertTo-ScriptSpec $entries $spec.GivenValues $spec.GivenHelp $spec.GivenOptions
    }
    Set-CustomCompletionLoaded $spec $loaded
}

$ScriptPythonLauncher = New-PythonLauncher
$ScriptPythonLauncher.Values.Remove('script')

# The project marker of a my_scripts script: its dir too, so another project's script of that name is not it
function Get-MyScriptMarker { param([string]$Name) "my_scripts/$Name.ps1" }

function Register-ScriptCompletion {
    param([string]$Name, [string]$Source, [string]$Function, [hashtable]$Values = @{}, [hashtable]$Help = @{}, $Options, [switch]$WrapperOnly)
    if (-not $Source) { $Source = "{ps_profile_path}/my_scripts/$Name.ps1" }
    $leaf = Split-Path $Source -Leaf
    $base = [IO.Path]::GetFileNameWithoutExtension($leaf)
    $isPython = $leaf -like '*.py'
    $ownMarker = "$(Split-Path (Split-Path $Source -Parent) -Leaf)/$leaf"
    $names = @(if ($Name) { @{ Command = $Name; Marker = (Get-MyScriptMarker $Name) } }
        if ($Function) { @{ Command = $Function } }
        if ($ownMarker -ne (Get-MyScriptMarker $Name) -and -not $WrapperOnly) { @{ Command = $base; Marker = $ownMarker } })
    foreach ($entry in $names) {
        $spec = @{
            Commands      = @($entry.Command)
            IgnoreCase    = -not $isPython
            Title         = $entry.Command
            Source        = $Source
            GivenValues   = $Values
            GivenHelp     = $Help
            GivenOptions  = $Options
            Load          = $ScriptSpecLoad
        }
        if ($entry.Marker) {
            $spec.ProjectMarker = @($entry.Marker)
            $spec.RequireRoot = $true
            $spec.PathOnly = $true
        } else {
            $spec.ProjectDir = '.'   # a function runs it from anywhere
        }
        if ($isPython -and $entry.Marker -eq $ownMarker) {
            $launcher = $ScriptPythonLauncher.Clone()
            $launcher.Script = $leaf
            $spec.Launchers = @($launcher)
        }
        Register-CustomCompletion $spec
    }
}
