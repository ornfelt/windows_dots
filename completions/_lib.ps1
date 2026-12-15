# Custom tab completions: the shared part.
#
# The profile sets $CustomCompletionAuto and $CustomCompletionKey, then dot-sources this file,
# which loads every other *.ps1 in this dir (one file per project / exe, files starting with _
# are skipped). A new file of the same shape is picked up by the next shell, nothing else to edit.
#
# $CustomCompletionAuto = $true : Tab completes the registered commands
# $CustomCompletionAuto = $false: Tab falls back to the plain file completion; only the key
#                                 completes them
# $CustomCompletionKey (Alt+s)  : always completes the command line with its custom completion
#                                 (MenuComplete: a list with each value's help), whatever the
#                                 auto setting says; on any other command it is a plain MenuComplete
# $CustomCompletionTabMenu = $true : Tab on a registered command shows the list (MenuComplete),
#                                    as the key does; Tab elsewhere is unchanged
# $CustomCompletionTabMenu = $false: Tab completes in place as before (in Vi mode the next value
#                                    on each Tab, no list)
# All three can be changed in a running shell too: $CustomCompletionAuto = $false
#
# A completion file calls Register-CustomCompletion with a spec:
#
#   Commands      names the completion is for, matched on the base name of what is typed:
#                 'foo' covers foo, foo.exe, .\foo.exe, ./foo.exe, build\bin\Release\foo.exe
#   ProjectDir    the project dir relative to $env:code_root_dir: the root used when no
#                 project root is found above the typed exe or the cwd
#   ProjectMarker paths that all exist in the project root; the root is searched by walking up
#                 from the typed exe's dir, then from the cwd (any clone / build dir works,
#                 no exact path is checked)
#   RequireRoot   $true for an exe with a common name (client, explorer): completed only when
#                 the project root is found above the typed exe or the cwd, never through
#                 ProjectDir, so Windows' explorer and other projects' clients keep their Tab
#   Options       @{ Short = 'x'; Long = 'device'; Arg = 'device'; Help = '...' } per option;
#                 Short or Long may be left out, Arg left out for a flag
#   Positional    @{ Arg = 'movie'; Max = 1; ExcludedBy = @('m', 'all') } for bare arguments:
#                 offered until Max are given or an ExcludedBy option (short or long name) is
#                 on the line
#   Values        Arg name -> one of
#                   [ordered]@{ value = 'help'; ... }   a fixed list
#                   { param($ctx) ... }                  a helper returning New-CompletionValue
#                                                        items (or plain strings)
#                   '<file>' / '<dir>'                   the plain file completion
#                 $ctx holds Root (the project root, $null if none), Cwd, Word (the word being
#                 completed, without a --long= prefix or an opening quote), Words (the
#                 arguments before it) and Spec.
#
# Short options are case sensitive (-w and -W are different options), as getopt has them.
#
# Shared parts for several completion files (as _gfx.ps1: gfx's devices, windows and options)
# go in other _*.ps1 files: they are loaded first, before the completion files.
# Get-CustomCompletionCached keeps a helper's values until the files they come from change.

$global:CustomCompletionSpecs = @{}
$global:CustomCompletionCache = @{}
$global:CustomCompletionForce = $false
if ($null -eq $CustomCompletionAuto) { $CustomCompletionAuto = $true }
if ($null -eq $CustomCompletionKey) { $CustomCompletionKey = 'Alt+s' }
if ($null -eq $CustomCompletionTabMenu) { $CustomCompletionTabMenu = $true }
$global:CustomCompletionAuto = $CustomCompletionAuto
$global:CustomCompletionTabMenu = $CustomCompletionTabMenu

$CustomCompletionFileKinds = @('<file>', '<dir>')
# a completed value with one of these is quoted (PowerShell would split or expand it)
$CustomCompletionQuoteChars = '[\s''"`;,|&(){}@$#<>]'

function New-CompletionValue {
    param([string]$Value, [string]$Help)
    [pscustomobject]@{ Value = $Value; Help = $Help }
}

# A helper's values, kept until one of the paths (files or dirs) changes: $Script runs again then.
# A dir's time changes when an entry is added or removed, a file's when it is written
function Get-CustomCompletionCached {
    param([string]$Key, [string[]]$Paths, [scriptblock]$Script)
    $stamp = ($Paths | ForEach-Object {
        if (Test-Path -LiteralPath $_) { (Get-Item -LiteralPath $_).LastWriteTimeUtc.Ticks } else { 0 }
    }) -join ','
    $cached = $global:CustomCompletionCache[$Key]
    if (-not $cached -or $cached.Stamp -ne $stamp) {
        $cached = @{ Stamp = $stamp; Values = @(& $Script) }
        $global:CustomCompletionCache[$Key] = $cached
    }
    $cached.Values
}

# Whether an arg's values come from the plain file completion
function Test-CustomCompletionFileKind {
    param($Spec, [string]$ArgName)
    $source = $Spec.Values[$ArgName]
    return ($source -is [string]) -and ($CustomCompletionFileKinds -contains $source)
}

# The value list of an option or the positional argument: a fixed list or a helper's
function Get-CustomCompletionValues {
    param($Spec, [string]$ArgName, $Ctx)
    $source = $Spec.Values[$ArgName]
    if ($null -eq $source -or $source -is [string]) { return @() }
    if ($source -is [scriptblock]) {
        return @(& $source $Ctx | ForEach-Object {
            if ($_ -is [string]) { New-CompletionValue $_ $_ } else { $_ }
        })
    }
    return @($source.GetEnumerator() | ForEach-Object { New-CompletionValue $_.Key $_.Value })
}

# The project root: walk up from the typed exe's dir, then the cwd, to a dir holding every marker;
# else $env:code_root_dir/ProjectDir
function Resolve-CustomCompletionRoot {
    param($Spec, [string]$ExeText, [string]$Cwd, [switch]$MarkersOnly)
    $starts = @()
    if ($ExeText -match '[\\/]') {
        $exePath = if ([IO.Path]::IsPathRooted($ExeText)) { $ExeText } else { Join-Path $Cwd $ExeText }
        $starts += Split-Path -Parent $exePath
    }
    $starts += $Cwd
    if ($Spec.ProjectMarker) {
        foreach ($start in $starts) {
            $dir = $start
            while ($dir) {
                $hasAll = $true
                foreach ($marker in $Spec.ProjectMarker) {
                    if (-not (Test-Path -LiteralPath (Join-Path $dir $marker))) { $hasAll = $false; break }
                }
                if ($hasAll) { return [IO.Path]::GetFullPath($dir) }
                $parent = Split-Path -Parent $dir
                if (-not $parent -or $parent -eq $dir) { break }
                $dir = $parent
            }
        }
    }
    if (-not $MarkersOnly -and $env:code_root_dir -and $Spec.ProjectDir) {
        $fallback = Join-Path $env:code_root_dir $Spec.ProjectDir
        if (Test-Path -LiteralPath $fallback) { return [IO.Path]::GetFullPath($fallback) }
    }
    return $null
}

function Register-CustomCompletion {
    param([Parameter(Mandatory)][hashtable]$Spec)
    # getopt's short options are case sensitive, so these lookups are ordinal
    $byShort = New-Object System.Collections.Hashtable ([StringComparer]::Ordinal)
    $byLong = New-Object System.Collections.Hashtable ([StringComparer]::Ordinal)
    foreach ($option in $Spec.Options) {
        if ($option.Short) { $byShort[$option.Short] = $option }
        if ($option.Long) { $byLong[$option.Long] = $option }
    }
    $Spec.ByShort = $byShort
    $Spec.ByLong = $byLong
    if (-not $Spec.Values) { $Spec.Values = @{} }
    foreach ($command in $Spec.Commands) {
        $global:CustomCompletionSpecs[$command] = $Spec
        Register-ArgumentCompleter -Native -CommandName $command -ScriptBlock {
            param($wordToComplete, $commandAst, $cursorPosition)
            Invoke-CustomCompletion $wordToComplete $commandAst $cursorPosition
        }
    }
}

# The option a word names: -x, --long or --long=value (HasValue: the value is in the word)
function Find-CustomCompletionOption {
    param($Spec, [string]$Word)
    if ($Word -match '^--([^=]+)(=.*)?$') {
        return @{ Option = $Spec.ByLong[$Matches[1]]; HasValue = [bool]$Matches[2] }
    }
    if ($Word -cmatch '^-([^-])$') {
        return @{ Option = $Spec.ByShort[$Matches[1]]; HasValue = $false }
    }
    return $null
}

function Test-CustomCompletionOptionUsed {
    param([string[]]$Words, $Option)
    foreach ($word in $Words) {
        if ($Option.Short -and $word -ceq "-$($Option.Short)") { return $true }
        if ($Option.Long -and ($word -ceq "--$($Option.Long)" -or $word -clike "--$($Option.Long)=*")) { return $true }
    }
    return $false
}

# The options not on the line yet that match the word: --long, and -x unless the word starts with --
function Get-CustomCompletionOptions {
    param($Spec, [string[]]$Words, [string]$Word)
    foreach ($option in $Spec.Options) {
        if (Test-CustomCompletionOptionUsed $Words $option) { continue }
        $names = @()
        if ($option.Short) { $names += "-$($option.Short)" }
        if ($option.Long) { $names += "--$($option.Long)" }
        $usage = $names -join ', '
        if ($option.Arg) { $usage += " <$($option.Arg)>" }
        $help = "$usage  $($option.Help)"
        if ($option.Long -and "--$($option.Long)" -like "$Word*") {
            New-CompletionValue "--$($option.Long)" $help
        }
        if ($option.Short -and -not $Word.StartsWith('--') -and "-$($option.Short)" -clike "$Word*") {
            New-CompletionValue "-$($option.Short)" $help
        }
    }
}

# Whether the positional argument is still open: fewer than Max bare arguments, no ExcludedBy option
function Test-CustomCompletionPositionalOpen {
    param($Spec, [string[]]$Words)
    $positional = $Spec.Positional
    foreach ($name in $positional.ExcludedBy) {
        $option = if ($Spec.ByShort[$name]) { $Spec.ByShort[$name] } else { $Spec.ByLong[$name] }
        if ($option -and (Test-CustomCompletionOptionUsed $Words $option)) { return $false }
    }
    $bare = 0
    $skipNext = $false
    foreach ($word in $Words) {
        if ($skipNext) { $skipNext = $false; continue }
        $found = Find-CustomCompletionOption $Spec $word
        if ($found) {
            $skipNext = [bool]($found.Option -and $found.Option.Arg -and -not $found.HasValue)
            continue
        }
        $bare++
    }
    $max = if ($positional.Max) { $positional.Max } else { [int]::MaxValue }
    return $bare -lt $max
}

# The custom completion of one command's text, from its exe up to the cursor: @{ Word; Results }
# (Word: the text the results replace), $null for a command without one or with it off.
# The text is split on whitespace (quotes kept together), not by PowerShell's parser, which
# splits -grain,-dof and the like
function Get-CustomCompletionMatches {
    param([string]$CommandText)

    $parts = @([regex]::Matches($CommandText, '"[^"]*"?|''[^'']*''?|\S+') | ForEach-Object { $_.Value })
    if (-not $parts.Count) { return $null }
    $exeText = $parts[0].Trim('"', "'")
    $spec = $global:CustomCompletionSpecs[[IO.Path]::GetFileNameWithoutExtension($exeText)]
    if (-not $spec) { $spec = $global:CustomCompletionSpecs[[IO.Path]::GetFileName($exeText)] }
    if (-not $spec -or -not ($global:CustomCompletionAuto -or $global:CustomCompletionForce)) { return $null }
    if ($parts.Count -eq 1 -and $CommandText -notmatch '\s$') { return $null }   # still on the exe

    $wordToComplete = ''
    if ($CommandText -notmatch '\s$') {
        $wordToComplete = $parts[-1]
        $parts = @($parts | Select-Object -First ($parts.Count - 1))
    }
    $words = @($parts | Select-Object -Skip 1 | ForEach-Object { $_.Trim('"', "'") })
    # an opening quote is kept for the results, the matching goes without it
    $quote = ''
    $word = $wordToComplete
    if ($word -match '^([''"])(.*)$') {
        $quote = $Matches[1]
        $word = $Matches[2].TrimEnd($quote)
    }
    $cwd = (Get-Location).ProviderPath
    $root = Resolve-CustomCompletionRoot $spec $exeText $cwd -MarkersOnly:([bool]$spec.RequireRoot)
    if ($spec.RequireRoot -and -not $root) { return $null }   # a common exe name outside its project
    $ctx = @{
        Root  = $root
        Cwd   = $cwd
        Word  = $word
        Words = $words
        Spec  = $spec
    }

    # what the word is: an option's value (after -x / --long, or in --long=...), an option or a bare argument
    $argName = $null
    $prefix = ''
    $previous = if ($words.Count) { Find-CustomCompletionOption $spec $words[-1] } else { $null }
    if ($previous -and $previous.Option -and $previous.Option.Arg -and -not $previous.HasValue) {
        $argName = $previous.Option.Arg
    } elseif ($word -match '^(--([^=]+)=)(.*)$' -and $spec.ByLong[$Matches[2]] -and $spec.ByLong[$Matches[2]].Arg) {
        $argName = $spec.ByLong[$Matches[2]].Arg
        $prefix = $Matches[1]
        $word = $Matches[3]
        $ctx.Word = $word
    } elseif (-not $word.StartsWith('-') -and $spec.Positional -and (Test-CustomCompletionPositionalOpen $spec $words)) {
        $argName = $spec.Positional.Arg
    }

    if ($argName) {
        if (Test-CustomCompletionFileKind $spec $argName) { return $null }
        $values = @(Get-CustomCompletionValues $spec $argName $ctx | Where-Object { $_.Value -like "$word*" })
    } else {
        $values = @(Get-CustomCompletionOptions $spec $words $word)
    }

    $results = foreach ($value in $values) {
        $text = "$prefix$($value.Value)"
        if ($quote) {
            $text = "$quote$text$quote"
        } elseif ($text -match $CustomCompletionQuoteChars) {
            $text = "'" + $text.Replace("'", "''") + "'"
        }
        $help = if ($value.Help) { $value.Help } else { $value.Value }
        [System.Management.Automation.CompletionResult]::new($text, $value.Value, 'ParameterValue', $help)
    }
    return @{ Word = $wordToComplete; Results = @($results) }
}

# The registered native completer: PowerShell 5.1 calls it for most words, but not for one that
# looks like a parameter (-, --, -W, -grain,-dof); the TabExpansion2 wrapper below covers those
function Invoke-CustomCompletion {
    param([string]$wordToComplete, $commandAst, [int]$cursorPosition)
    $length = $cursorPosition - $commandAst.Extent.StartOffset
    $text = $commandAst.Extent.Text
    $text = if ($length -le $text.Length) { $text.Substring(0, $length) } else { $text.PadRight($length) }
    $found = Get-CustomCompletionMatches $text
    if ($found) { $found.Results }   # none: PowerShell falls back to the file completion
}

# The command the cursor is in (or right after, with only whitespace between): its start offset, else -1
function Find-CustomCompletionCommandStart {
    param([string]$InputScript, [int]$CursorColumn)
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($InputScript, [ref]$tokens, [ref]$errors)
    $command = $ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.CommandAst] -and $node.Extent.StartOffset -le $CursorColumn
    }, $true) | Sort-Object { $_.Extent.StartOffset } | Select-Object -Last 1
    if (-not $command) { return -1 }
    $end = $command.Extent.EndOffset
    if ($end -lt $CursorColumn -and $InputScript.Substring($end, $CursorColumn - $end).Trim()) { return -1 }
    return $command.Extent.StartOffset
}

# PSReadLine completes through the TabExpansion2 function: the registered commands are completed
# here first (every word, the parameter-like ones too), all else by the original function
if (-not $global:CustomCompletionTabExpansion2) {
    $global:CustomCompletionTabExpansion2 = (Get-Command TabExpansion2 -CommandType Function).ScriptBlock
}
function global:TabExpansion2 {
    [CmdletBinding(DefaultParameterSetName = 'ScriptInputSet')]
    param(
        [Parameter(ParameterSetName = 'ScriptInputSet', Mandatory = $true, Position = 0)]
        [string]$inputScript,
        [Parameter(ParameterSetName = 'ScriptInputSet', Position = 1)]
        [int]$cursorColumn = $inputScript.Length,
        [Parameter(ParameterSetName = 'AstInputSet', Mandatory = $true, Position = 0)]
        [System.Management.Automation.Language.Ast]$ast,
        [Parameter(ParameterSetName = 'AstInputSet', Mandatory = $true, Position = 1)]
        [System.Management.Automation.Language.Token[]]$tokens,
        [Parameter(ParameterSetName = 'AstInputSet', Mandatory = $true, Position = 2)]
        [System.Management.Automation.Language.IScriptPosition]$positionOfCursor,
        [Parameter(ParameterSetName = 'ScriptInputSet', Position = 2)]
        [Parameter(ParameterSetName = 'AstInputSet', Position = 3)]
        [Hashtable]$options = $null
    )
    if ($PSCmdlet.ParameterSetName -eq 'ScriptInputSet') {
        $found = Get-CustomCompletionAtCursor $inputScript $cursorColumn
        if ($found) {
            $completionMatches = New-Object 'System.Collections.ObjectModel.Collection[System.Management.Automation.CompletionResult]'
            foreach ($result in $found.Results) { $completionMatches.Add($result) }
            return [System.Management.Automation.CommandCompletion]::new(
                $completionMatches, -1, $cursorColumn - $found.Word.Length, $found.Word.Length)
        }
    }
    & $global:CustomCompletionTabExpansion2 @PSBoundParameters
}

# The custom completion at the cursor of a whole input line: @{ Word; Results } with at least one
# result, else $null (no registered command there, the auto completion off, no match, a file kind)
function Get-CustomCompletionAtCursor {
    param([string]$InputScript, [int]$CursorColumn)
    try {
        $start = Find-CustomCompletionCommandStart $InputScript $CursorColumn
        if ($start -lt 0) { return $null }
        $found = Get-CustomCompletionMatches $InputScript.Substring($start, $CursorColumn - $start)
        if ($found -and $found.Results.Count) { return $found }
    } catch {
        # a broken completion file must not break Tab: the original completion goes on
    }
    return $null
}

# Tab: the list (MenuComplete) where the custom completion has values, else what Tab did before
# (in Vi mode ViTabCompleteNext: the next value in place, no list). $CustomCompletionTabMenu off:
# Tab always does what it did before
$customCompletionTabName = 'CustomTab'
$previousTab = Get-PSReadLineKeyHandler -Bound | Where-Object { $_.Key -eq 'Tab' } | Select-Object -First 1
if ($previousTab -and $previousTab.Function -ne $customCompletionTabName -and $previousTab.Function -ne 'CustomAction') {
    $global:CustomCompletionPreviousTab = $previousTab.Function
} elseif (-not $global:CustomCompletionPreviousTab) {
    $global:CustomCompletionPreviousTab = if ((Get-PSReadLineOption).EditMode -eq 'Vi') { 'ViTabCompleteNext' } else { 'TabCompleteNext' }
}
Remove-Variable previousTab
Set-PSReadLineKeyHandler -Chord 'Tab' -BriefDescription $customCompletionTabName `
    -Description "A list for the custom completions (completions\*.ps1), else $global:CustomCompletionPreviousTab" `
    -ScriptBlock {
        param($key, $arg)
        $line = $null
        $cursor = $null
        [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
        if ($global:CustomCompletionTabMenu -and (Get-CustomCompletionAtCursor $line $cursor)) {
            [Microsoft.PowerShell.PSConsoleReadLine]::MenuComplete($key, $arg)
        } else {
            [Microsoft.PowerShell.PSConsoleReadLine]::($global:CustomCompletionPreviousTab).Invoke($key, $arg)
        }
    }

# The key: the custom completion of the line whatever $CustomCompletionAuto says
Set-PSReadLineKeyHandler -Chord $CustomCompletionKey -BriefDescription 'CustomComplete' `
    -Description 'Complete the line with its custom completion (completions\*.ps1), even with the auto completion off' `
    -ScriptBlock {
        $global:CustomCompletionForce = $true
        try { [Microsoft.PowerShell.PSConsoleReadLine]::MenuComplete() }
        finally { $global:CustomCompletionForce = $false }
    }

# the shared parts (_*.ps1 but this file) first, then the completion files
$completionFiles = @(Get-ChildItem -Path $PSScriptRoot -Filter '*.ps1' -File | Sort-Object Name)
$completionFiles = @($completionFiles | Where-Object { $_.Name -like '_*' -and $_.Name -ne '_lib.ps1' }) +
    @($completionFiles | Where-Object { $_.Name -notlike '_*' })
foreach ($completionFile in $completionFiles) {
    try { . $completionFile.FullName }
    catch { Write-Warning "completions: $($completionFile.Name) failed to load: $_" }
}
Remove-Variable completionFile, completionFiles -ErrorAction SilentlyContinue
