# Custom tab completions: the shared part.
#
# The profile sets $CustomCompletionAuto and $CustomCompletionKey, then dot-sources this file,
# which knows every other *.ps1 in this dir (one file per project / exe) by an index of the commands
# they complete and loads a file at the first Tab on one of its commands ("Loading" at the end). A
# new or changed file is picked up by the next shell, nothing else to edit.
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
#   PathOnly      $true for a script with the name of a PowerShell command (gc, help): completed only
#                 when typed as a path or through an alias of one, so gc itself keeps its Tab
#   Title         the app's name in help texts (else its first command)
#   Launchers     the commands that run the app without its exe (_runners.ps1 makes them:
#                 dotnet run, cargo run, go run, python main.py, a build script). Each is a spec
#                 of its own (Options, Values, Positional) with Commands, an optional Verb (the
#                 word after the command: run, build) and Split: '--' (the app's args after a
#                 --), 'Positional' (after the launcher's positional: go's package, python's
#                 script) or none (no app args: dotnet build); ExeInRoot = $true: only the
#                 project's own script (a build.ps1 under the root, not a my_scripts one of the
#                 same name). A launcher completes only inside
#                 its project (RequireRoot), and one command may launch several projects: the
#                 root found above the cwd (or a path on the line) picks the project.
#                 Script = 'foo.py': only a line whose positional is a script of that name
#                 (python foo.py, python $env:x\foo.py), and only once it is given, so the other
#                 scripts of its dir keep their completion; the root is then $null when no
#                 marker is found (the helpers fall back on their own)
#   Options       @{ Short = 'x'; Long = 'device'; Arg = 'device'; Help = '...' } per option;
#                 Short or Long may be left out, Arg left out for a flag. Name instead of them:
#                 a literal option ('-shaders', '-tags'); Prefix: the value in the same word
#                 ('-p:' for dotnet's -p:Name=value); Repeat = $true: offered again once given.
#                 Aliases = @('--dry-run', '-f'): other names of the option, recognized on the line and
#                 offered once more than their dashes is typed; Many = $true: takes every bare word
#                 up to the next option (argparse's nargs='+')
#   Positional    @{ Arg = 'movie'; Max = 1; ExcludedBy = @('m', 'all') } for bare arguments:
#                 offered until Max are given or an ExcludedBy option (short or long name) is
#                 on the line. A list of them for arguments that differ: each takes Max bare words
#                 (1 when left out) in turn, one with an ExcludedBy option on the line none
#   Values        Arg name -> one of
#                   [ordered]@{ value = 'help'; ... }   a fixed list
#                   { param($ctx) ... }                  a helper returning New-CompletionValue
#                                                        items (or plain strings)
#                   '<file>' / '<dir>'                   the plain file completion
#                 A value with Raw = $true goes on the line as it is, without quotes ($true, a,b)
#                 $ctx holds Root (the project root, $null if none), Cwd, Word (the word being
#                 completed, without a --long= prefix or an opening quote), Words (the
#                 arguments before it) and Spec.
#   Subcommands   [ordered]@{ name = @{ Help = '...'; Options = @(..); Positional = @{..};
#                 Values = @{..} }; ... } for an app with subcommands (argparse's subparsers):
#                 the first bare word picks one (the names offered with their Help); the words
#                 after it complete with the spec's Options (shared by every subcommand) plus
#                 its own, its Positional, and the spec's Values plus its own. $ctx.Words are
#                 then the subcommand's words (its name left out), $ctx.Spec its spec
#   IgnoreCase    $true for a .ps1 with a param() block: its literal names (Name, Aliases) are
#                 matched as PowerShell does, in any case and by an unambiguous start (-ext)
#   Load          { param($spec, $ctx) ... } run before each completion of the command: fills in the
#                 spec's Options, Values and Positional from the project's source (_ps1args.ps1,
#                 _pyargs.ps1), through Set-CustomCompletionLoaded and the cache; $false when it cannot
#                 (no such file): the plain file completion
#   DefaultSubcommand  the subcommand a line without one is: its options before a subcommand
#                 is given, its positional values when the first word names no subcommand
#
# Short options are case sensitive (-w and -W are different options), as getopt has them, but
# with IgnoreCase.
#
# Shared parts for several completion files (as _gfx.ps1: gfx's devices, windows and options)
# go in other _*.ps1 files: they are loaded first, before the completion files. A completion file
# that uses another one's function or variable starts with Import-CustomCompletionFile '<its name>'.
# The files' functions are global, their variables are not (they live in $CustomCompletionLoad.Module):
# a closure made in a function sees that function's variables and the global ones, not its file's, so
# copy a file's variable to a local one for it.
# Get-CustomCompletionCached keeps a helper's values until the files they come from change.

$global:CustomCompletionSpecs = @{}      # command -> its entries, of the loaded files
# every command -> the files (base names) that complete it; python:foo.py for a launcher's Script
$global:CustomCompletionCommands = @{}
$global:CustomCompletionLoad = @{
    Files        = [ordered]@{}          # base name -> @{ Name; Path; Order; Shared; Commands; Loaded }
    Module       = [System.Management.Automation.PSModuleInfo]::new($true)
    Native       = @{}                   # the commands PowerShell calls the completer for
    Current      = $null                 # the file being loaded
    Depth        = 0
    SharedLoaded = $false
    Failed       = $false
}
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

# The project root: walk up from each start (Get-CustomCompletionStarts) to a dir holding every
# marker; else $env:code_root_dir/ProjectDir (not with -MarkersOnly)
function Resolve-CustomCompletionRoot {
    param($Spec, [string[]]$Starts, [switch]$MarkersOnly)
    if ($Spec.ProjectMarker) {
        foreach ($start in $Starts) {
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

# The lookups of a spec (an app's or a launcher's): its options by short, long and literal name.
# getopt's short options are case sensitive, so these lookups are ordinal
function Initialize-CustomCompletionSpec {
    param([hashtable]$Spec)
    $comparer = if ($Spec.IgnoreCase) { [StringComparer]::OrdinalIgnoreCase } else { [StringComparer]::Ordinal }
    $byShort = New-Object System.Collections.Hashtable ($comparer)
    $byLong = New-Object System.Collections.Hashtable ($comparer)
    $byName = New-Object System.Collections.Hashtable ($comparer)
    foreach ($option in $Spec.Options) {
        if ($option.Short) { $byShort[$option.Short] = $option }
        if ($option.Long) { $byLong[$option.Long] = $option }
        if ($option.Name) { $byName[$option.Name] = $option }
        foreach ($alias in $option.Aliases) {
            $byName[$alias] = $option
            if ($alias.StartsWith('--')) { $byLong[$alias.Substring(2)] = $option }
        }
    }
    $Spec.ByShort = $byShort
    $Spec.ByLong = $byLong
    $Spec.ByName = $byName
    if (-not $Spec.Values) { $Spec.Values = @{} }
}

# A Load block's result put in the spec (a hashtable with Options, Values, Positional): the lookups
# are built once per result, which the cache keeps until the source changes
function Set-CustomCompletionLoaded {
    param([hashtable]$Spec, [hashtable]$Loaded)
    if (-not $Loaded.ByName) {
        $Loaded.IgnoreCase = $Spec.IgnoreCase
        Initialize-CustomCompletionSpec $Loaded
    }
    foreach ($key in 'Options', 'Values', 'Positional', 'ByShort', 'ByLong', 'ByName') { $Spec[$key] = $Loaded[$key] }
}

function Register-CustomCompletion {
    param([Parameter(Mandatory)][hashtable]$Spec)
    Initialize-CustomCompletionSpec $Spec
    if ($Spec.Subcommands) {
        # each subcommand as a spec of its own: the shared options and values plus its own
        $Spec.SubSpecs = [ordered]@{}
        foreach ($name in $Spec.Subcommands.Keys) {
            $sub = $Spec.Subcommands[$name]
            $values = @{}
            foreach ($key in $Spec.Values.Keys) { $values[$key] = $Spec.Values[$key] }
            if ($sub.Values) { foreach ($key in $sub.Values.Keys) { $values[$key] = $sub.Values[$key] } }
            $subSpec = @{
                Options    = @(@($Spec.Options) + @($sub.Options) | Where-Object { $_ })
                Positional = $sub.Positional
                Values     = $values
                Help       = $sub.Help
            }
            Initialize-CustomCompletionSpec $subSpec
            $Spec.SubSpecs[$name] = $subSpec
        }
    }
    $entries = @()
    foreach ($command in $Spec.Commands) { $entries += @{ Command = $command; Spec = $Spec; Launcher = $null } }
    foreach ($launcher in $Spec.Launchers) {
        Initialize-CustomCompletionSpec $launcher
        foreach ($command in $launcher.Commands) { $entries += @{ Command = $command; Spec = $Spec; Launcher = $launcher } }
    }
    $file = $global:CustomCompletionLoad.Current
    $order = if ($file) { $file.Order } else { [int]::MaxValue }
    foreach ($entry in $entries) {
        # one command, several projects (dotnet, cargo, build, ...): the root found decides
        if (-not $global:CustomCompletionSpecs[$entry.Command]) {
            $global:CustomCompletionSpecs[$entry.Command] = New-Object System.Collections.ArrayList
        }
        $key = $entry.Command
        if ($entry.Launcher -and $entry.Launcher.Script) { $key += ":$($entry.Launcher.Script)" }
        if ($file) { $file.Commands[$key] = $true }
        Add-CustomCompletionCommands @($key) $(if ($file) { $file.Name })
        # in the order of the files, whichever was loaded first
        $entry.Order = $order
        $list = $global:CustomCompletionSpecs[$entry.Command]
        $at = $list.Count
        while ($at -and $list[$at - 1].Order -gt $order) { $at-- }
        $list.Insert($at, $entry)
    }
}

# Commands (or python:foo.py) of a file, none for one registered by hand in the shell. PowerShell
# calls the completer for them from here on
function Add-CustomCompletionCommands {
    param([string[]]$Commands, [string]$FileName)
    $byCommand = $global:CustomCompletionCommands
    $native = $global:CustomCompletionLoad.Native
    $new = @(foreach ($key in $Commands) {
        if (-not $byCommand.ContainsKey($key)) { $byCommand[$key] = New-Object System.Collections.ArrayList }
        if ($FileName -and -not $byCommand[$key].Contains($FileName)) { [void]$byCommand[$key].Add($FileName) }
        $command = $key.Split(':')[0]
        if (-not $native.ContainsKey($command)) { $native[$command] = $true; $command }
    })
    if ($new.Count) { Register-CustomCompletionNative $new }
}

function Register-CustomCompletionNative {
    param([string[]]$Commands)
    Register-ArgumentCompleter -Native -CommandName $Commands -ScriptBlock {
        param($wordToComplete, $commandAst, $cursorPosition)
        Invoke-CustomCompletion $wordToComplete $commandAst $cursorPosition
    }
}

# The option a word names: a literal Name, -x, --long or --long=value (HasValue: the value is in the word)
function Find-CustomCompletionOption {
    param($Spec, [string]$Word)
    if ($Spec.ByName[$Word]) {
        return @{ Option = $Spec.ByName[$Word]; HasValue = $false }
    }
    foreach ($option in $Spec.Options) {
        if ($option.Prefix -and $Word.StartsWith($option.Prefix)) { return @{ Option = $option; HasValue = $true } }
    }
    if ($Word -match '^--([^=]+)(=.*)?$') {
        return @{ Option = $Spec.ByLong[$Matches[1]]; HasValue = [bool]$Matches[2] }
    }
    if ($Word -cmatch '^-([^-])$') {
        return @{ Option = $Spec.ByShort[$Matches[1]]; HasValue = $false }
    }
    if ($Spec.IgnoreCase -and $Word -match '^-[A-Za-z]') {
        # a param() script: the start of one parameter's name is enough
        $starts = @($Spec.Options | Where-Object { $_.Name -and $_.Name.StartsWith($Word, [StringComparison]::OrdinalIgnoreCase) })
        if ($starts.Count -eq 1) { return @{ Option = $starts[0]; HasValue = $false } }
    }
    return $null
}

# The option whose value the next word is: the last word's, or a Many option before the bare words
function Find-CustomCompletionPending {
    param($Spec, [string[]]$Words)
    for ($i = $Words.Count - 1; $i -ge 0; $i--) {
        $found = Find-CustomCompletionOption $Spec $Words[$i]
        if ($found) {
            $pending = $found.Option -and $found.Option.Arg -and -not $found.HasValue
            if ($pending -and ($i -eq $Words.Count - 1 -or $found.Option.Many)) { return $found.Option }
            return $null
        }
        if ($Words[$i].StartsWith('-')) { return $null }
    }
    return $null
}

function Test-CustomCompletionOptionUsed {
    param([string[]]$Words, $Option, [bool]$IgnoreCase)
    if ($Option.Repeat) { return $false }
    foreach ($word in $Words) {
        if ($Option.Name -and $word -ceq $Option.Name) { return $true }
        if ($Option.Name -and $IgnoreCase -and $word -eq $Option.Name) { return $true }
        foreach ($alias in $Option.Aliases) {
            if ($word -ceq $alias -or $word -clike "$alias=*" -or ($IgnoreCase -and $word -eq $alias)) { return $true }
        }
        if ($Option.Prefix -and $word.StartsWith($Option.Prefix)) { return $true }
        if ($Option.Short -and $word -ceq "-$($Option.Short)") { return $true }
        if ($Option.Long -and ($word -ceq "--$($Option.Long)" -or $word -clike "--$($Option.Long)=*")) { return $true }
    }
    return $false
}

# The options not on the line yet that match the word: literal names and --long, and -x unless the
# word starts with --
function Get-CustomCompletionOptions {
    param($Spec, [string[]]$Words, [string]$Word)
    foreach ($option in $Spec.Options) {
        if (Test-CustomCompletionOptionUsed $Words $option ([bool]$Spec.IgnoreCase)) { continue }
        $names = @()
        if ($option.Name) { $names += $option.Name }
        if ($option.Short) { $names += "-$($option.Short)" }
        if ($option.Long) { $names += "--$($option.Long)" }
        if ($option.Aliases) { $names += $option.Aliases }
        $usage = $names -join ', '
        if ($option.Arg) { $usage += " <$($option.Arg)>" }
        $help = "$usage  $($option.Help)"
        if ($option.Name -and ($option.Name -clike "$Word*" -or ($Spec.IgnoreCase -and $option.Name -like "$Word*"))) {
            New-CompletionValue $option.Name $help
        }
        if ($option.Aliases -and $Word.TrimStart('-')) {
            foreach ($alias in $option.Aliases) {
                if ($alias -clike "$Word*") { New-CompletionValue $alias $help }
            }
        }
        if ($option.Prefix -and $option.Prefix -clike "$Word*") {
            New-CompletionValue $option.Prefix "$($option.Prefix)<$($option.Arg)>  $($option.Help)"
        }
        if ($option.Long -and "--$($option.Long)" -like "$Word*") {
            New-CompletionValue "--$($option.Long)" $help
        }
        if ($option.Short -and -not $Word.StartsWith('--') -and "-$($option.Short)" -clike "$Word*") {
            New-CompletionValue "-$($option.Short)" $help
        }
    }
}

# The bare words of a spec's words (option values skipped), in order
function Get-CustomCompletionBareWords {
    param($Spec, [string[]]$Words)
    $skipNext = $false
    for ($i = 0; $i -lt $Words.Count; $i++) {
        if ($skipNext) { $skipNext = $false; continue }
        $found = Find-CustomCompletionOption $Spec $Words[$i]
        if ($found) {
            $skipNext = [bool]($found.Option -and $found.Option.Arg -and -not $found.HasValue)
            if ($skipNext -and $found.Option.Many) {
                while ($i + 1 -lt $Words.Count -and -not $Words[$i + 1].StartsWith('-')) { $i++ }
                $skipNext = $false
            }
            continue
        }
        if ($Words[$i].StartsWith('-') -and $Words[$i] -ne '-') { continue }   # an option it does not know
        $i
    }
}

# Whether one of a positional argument's ExcludedBy options is on the line
function Test-CustomCompletionPositionalExcluded {
    param($Spec, $Positional, [string[]]$Words)
    foreach ($name in $Positional.ExcludedBy) {
        $option = if ($Spec.ByShort[$name]) { $Spec.ByShort[$name] } elseif ($Spec.ByLong[$name]) { $Spec.ByLong[$name] } else { $Spec.ByName[$name] }
        if ($option -and (Test-CustomCompletionOptionUsed $Words $option ([bool]$Spec.IgnoreCase))) { return $true }
    }
    return $false
}

# The Arg name of the positional argument the next bare word is, $null when there is none left
function Get-CustomCompletionPositionalArg {
    param($Spec, [string[]]$Words)
    if ($Spec.Positional -isnot [array]) {
        if (Test-CustomCompletionPositionalOpen $Spec $Words) { return $Spec.Positional.Arg }
        return $null
    }
    $bare = @(Get-CustomCompletionBareWords $Spec $Words).Count
    foreach ($positional in $Spec.Positional) {
        if (Test-CustomCompletionPositionalExcluded $Spec $positional $Words) { continue }
        $bare -= if ($positional.Max) { $positional.Max } else { 1 }
        if ($bare -lt 0) { return $positional.Arg }
    }
    return $null
}

# Whether the positional argument is still open: fewer than Max bare arguments, no ExcludedBy option
function Test-CustomCompletionPositionalOpen {
    param($Spec, [string[]]$Words)
    $positional = $Spec.Positional
    if (Test-CustomCompletionPositionalExcluded $Spec $positional $Words) { return $false }
    $bare = @(Get-CustomCompletionBareWords $Spec $Words).Count
    $max = if ($positional.Max) { $positional.Max } else { [int]::MaxValue }
    return $bare -lt $max
}

# One spec's values for the word: @{ Values; Prefix }, $null for the plain file completion.
# $Extra: values offered with the options (a launcher's --)
function Get-CustomCompletionSpecValues {
    param($Spec, [string[]]$Words, [string]$Word, $Ctx, $Extra)
    $ctx.Words = $Words
    $ctx.Word = $Word
    $ctx.Spec = $Spec
    # what the word is: an option's value (after -x / --long, or in --long=...), an option or a bare argument
    $argName = $null
    $prefix = ''
    $pending = if ($Words.Count) { Find-CustomCompletionPending $Spec $Words } else { $null }
    if ($pending -and -not ($pending.Many -and $Word.StartsWith('-'))) {
        $argName = $pending.Arg
    } elseif ($Word -match '^(--([^=]+)=)(.*)$' -and $Spec.ByLong[$Matches[2]] -and $Spec.ByLong[$Matches[2]].Arg) {
        $argName = $Spec.ByLong[$Matches[2]].Arg
        $prefix = $Matches[1]
        $Word = $Matches[3]
        $ctx.Word = $Word
    } elseif (($prefixOption = @($Spec.Options | Where-Object { $_.Prefix -and $Word.StartsWith($_.Prefix) })[0])) {
        $argName = $prefixOption.Arg
        $prefix = $prefixOption.Prefix
        $Word = $Word.Substring($prefix.Length)
        $ctx.Word = $Word
    } elseif (-not $Word.StartsWith('-') -and $Spec.Positional) {
        $argName = Get-CustomCompletionPositionalArg $Spec $Words
    }

    if ($argName) {
        if (Test-CustomCompletionFileKind $Spec $argName) { return $null }
        $values = @(Get-CustomCompletionValues $Spec $argName $Ctx | Where-Object { $_.Value -like "$Word*" })
    } else {
        $values = @(Get-CustomCompletionOptions $Spec $Words $Word)
        if ($Extra) { $values += @($Extra | Where-Object { $_.Value -like "$Word*" }) }
    }
    return @{ Values = $values; Prefix = $prefix }
}

# The app's values for the word: a subcommand's (Subcommands: the first bare word picks it; none yet:
# the subcommand names, the default subcommand's options), else the spec's own
function Get-CustomCompletionAppValues {
    param($Spec, [string[]]$Words, [string]$Word, $Ctx)
    if (-not $Spec.SubSpecs) { return Get-CustomCompletionSpecValues $Spec $Words $Word $Ctx }
    $default = if ($Spec.DefaultSubcommand) { $Spec.SubSpecs[$Spec.DefaultSubcommand] } else { $null }
    $bare = @(Get-CustomCompletionBareWords $Spec $Words)
    if ($bare.Count) {
        $sub = $Spec.SubSpecs[$Words[$bare[0]]]
        if ($sub) {
            $rest = @(for ($i = 0; $i -lt $Words.Count; $i++) { if ($i -ne $bare[0]) { $Words[$i] } })
            return Get-CustomCompletionSpecValues $sub $rest $Word $Ctx
        }
        if ($default) { return Get-CustomCompletionSpecValues $default $Words $Word $Ctx }
        return @{ Values = @(); Prefix = '' }
    }
    # no subcommand yet: an option or its value (the default subcommand's), else the subcommand names
    $optionSpec = if ($default) { $default } else { $Spec }
    $previous = if ($Words.Count) { Find-CustomCompletionOption $optionSpec $Words[-1] } else { $null }
    $wantsValue = $previous -and $previous.Option -and $previous.Option.Arg -and -not $previous.HasValue
    if ($Word.StartsWith('-') -or $wantsValue) { return Get-CustomCompletionSpecValues $optionSpec $Words $Word $Ctx }
    $values = @($Spec.SubSpecs.GetEnumerator() | Where-Object { $_.Key -like "$Word*" } |
        ForEach-Object { New-CompletionValue $_.Key $_.Value.Help })
    if (-not $values.Count -and $default) { return Get-CustomCompletionSpecValues $default $Words $Word $Ctx }
    return @{ Values = $values; Prefix = '' }
}

# A path word with $env:NAME / ${env:NAME} and a leading ~ expanded, as the shell will run it
function Expand-CustomCompletionPath {
    param([string]$Text)
    $Text = [regex]::Replace($Text, '\$\{?env:(\w+)\}?', { param($m) [Environment]::GetEnvironmentVariable($m.Groups[1].Value) })
    if ($Text -match '^~(?=[\\/]|$)') { $Text = $HOME + $Text.Substring(1) }
    $Text
}

# Where a project root is looked for: the typed exe's dir, the words that are paths (a launcher's
# script, --project, ...), then the cwd
function Get-CustomCompletionStarts {
    param([string]$ExeText, [string[]]$Words, [string]$Cwd)
    foreach ($text in @($ExeText) + $Words) {
        if ($text -notmatch '[\\/]' -or $text -match '^-') { continue }
        $text = Expand-CustomCompletionPath $text
        if (-not $text) { continue }
        $path = if ([IO.Path]::IsPathRooted($text)) { $text } else { Join-Path $Cwd $text }
        if (Test-Path -LiteralPath $path -PathType Container) { $path } else { Split-Path -Parent $path }
    }
    $Cwd
}

# The entries registered for a typed command: by its file name without, then with its extension.
# Loads their files first, a launcher's Script only when it is one of the line's words
function Find-CustomCompletionEntries {
    param([string]$ExeText, [string[]]$Words)
    foreach ($command in [IO.Path]::GetFileNameWithoutExtension($ExeText), [IO.Path]::GetFileName($ExeText)) {
        $keys = @($command) + @($Words | Where-Object { $_ -like '*.*' } | ForEach-Object { "$command`:$(($_ -split '[\\/]')[-1])" })
        $files = @(foreach ($key in $keys) { if ($global:CustomCompletionCommands.ContainsKey($key)) { $global:CustomCompletionCommands[$key] } })
        if ($files.Count) { Import-CustomCompletionFile $files }
        $entries = $global:CustomCompletionSpecs[$command]
        if ($entries) { return $entries }
    }
}

# The entry of a command for this line: the first whose project root is found above a start
# (launchers and RequireRoot specs need that), else the first that falls back to its ProjectDir.
# @{ Entry; Root } or $null
function Find-CustomCompletionEntry {
    param($Entries, [string]$ExeText, [string[]]$Words, [string]$Cwd)
    $starts = @(Get-CustomCompletionStarts $ExeText $Words $Cwd)
    foreach ($markersOnly in @($true, $false)) {
        foreach ($entry in $Entries) {
            $launcher = $entry.Launcher
            if ($launcher -and $launcher.Verb -and -not ($Words.Count -and $Words[0] -ceq $launcher.Verb)) { continue }
            if ($launcher -and $launcher.Script) {
                # only a line that runs that script (the name decides; the root when a marker is found)
                if (-not $markersOnly) { continue }
                $launcherWords = @($Words | Select-Object -Skip $(if ($launcher.Verb) { 1 } else { 0 }))
                $bare = @(Get-CustomCompletionBareWords $launcher $launcherWords)
                if (-not $bare.Count -or ($launcherWords[$bare[0]] -split '[\\/]')[-1] -ne $launcher.Script) { continue }
                $root = Resolve-CustomCompletionRoot $entry.Spec $starts -MarkersOnly
                # another project's script of the same name (its markers not found): the next entry may own it
                if (-not $root -and $entry.Spec.RequireRoot) { continue }
                return @{ Entry = $entry; Root = $root }
            }
            if (-not $markersOnly -and ($launcher -or $entry.Spec.RequireRoot)) { continue }
            if (-not $launcher -and $entry.Spec.PathOnly -and $ExeText -notmatch '[\\/]') { continue }
            $root = Resolve-CustomCompletionRoot $entry.Spec $starts -MarkersOnly:$markersOnly
            if ($root -and $launcher -and $launcher.ExeInRoot) {
                # a project's own script (build.ps1): not another one of the same name
                $exePath = if ([IO.Path]::IsPathRooted($ExeText)) { $ExeText } else { Join-Path $Cwd $ExeText }
                if (-not ([IO.Path]::GetFullPath($exePath)).StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { continue }
            }
            if ($root) { return @{ Entry = $entry; Root = $root } }
        }
    }
    return $null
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
    $words = @($parts | Select-Object -Skip 1 | ForEach-Object { $_.Trim('"', "'") })
    $entries = Find-CustomCompletionEntries $exeText $words
    # an alias (.ioq3 -> my_scripts\ioq3.ps1) runs its target: that one's completion, when it has one
    $alias = Get-Alias -Name $exeText -ErrorAction Ignore
    if ($alias -and $alias.Definition) {
        $targetEntries = Find-CustomCompletionEntries $alias.Definition $words
        if ($targetEntries) {
            $exeText = $alias.Definition
            $entries = $targetEntries
        }
    }
    if (-not $entries -or -not ($global:CustomCompletionAuto -or $global:CustomCompletionForce)) { return $null }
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
    $found = Find-CustomCompletionEntry $entries $exeText $words $cwd
    if (-not $found) { return $null }   # a common name outside its project, a launcher's other verb
    $spec = $found.Entry.Spec
    $launcher = $found.Entry.Launcher
    $ctx = @{ Root = $found.Root; Cwd = $cwd; Word = $word; Words = $words; Spec = $spec }
    if ($spec.Load -and (& $spec.Load $spec $ctx) -eq $false) { return $null }

    if ($launcher) {
        # the launcher's own words, then the app's: after a -- or after the launcher's positional
        # (go run's package, python's script); a launcher without a Split takes no app words
        $launcherWords = @($words | Select-Object -Skip $(if ($launcher.Verb) { 1 } else { 0 }))
        $split = -1
        if ($launcher.Split -eq '--') {
            $split = [array]::IndexOf($launcherWords, '--')
        } elseif ($launcher.Split -eq 'Positional') {
            $bare = @(Get-CustomCompletionBareWords $launcher $launcherWords)
            if ($bare.Count) { $split = $bare[0] }
        }
        if ($split -ge 0) {
            $appWords = @($launcherWords | Select-Object -Skip ($split + 1))
            $result = Get-CustomCompletionAppValues $spec $appWords $word $ctx
        } else {
            $extra = @()
            if ($launcher.Split -eq '--') {
                $appName = if ($spec.Title) { $spec.Title } elseif ($spec.Commands) { $spec.Commands[0] } else { 'the app' }
                $extra += New-CompletionValue '--' "then $appName's own args"
            }
            $result = Get-CustomCompletionSpecValues $launcher $launcherWords $word $ctx $extra
        }
    } else {
        $result = Get-CustomCompletionAppValues $spec $words $word $ctx
    }
    if (-not $result) { return $null }

    $results = foreach ($value in $result.Values) {
        $text = "$($result.Prefix)$($value.Value)"
        if ($quote) {
            $text = "$quote$text$quote"
        } elseif (-not $value.Raw -and $text -match $CustomCompletionQuoteChars) {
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

# --- Loading ---------------------------------------------------------------------------------------
# A file takes ~8 ms or more to load, so a shell only reads the index: a stamp of the files in this
# dir, then a line per file with the commands it completes. With another stamp (a file added, changed
# or removed) every file is loaded once and the index written again. So the commands a file registers
# may depend on nothing but the files here (no Test-Path around a Register-CustomCompletion).

$CustomCompletionLibFile = '_lib.ps1'
$CustomCompletionIndexFile = 'completions_index.txt'   # in %LOCALAPPDATA%\WindowsPowerShell

# Loads completion files (by base name) that are not loaded yet, the shared parts before the first one
function Import-CustomCompletionFile {
    param([Parameter(Mandatory)][string[]]$Name)
    $load = $global:CustomCompletionLoad
    $files = @(foreach ($one in $Name) { if ($load.Files[$one] -and -not $load.Files[$one].Loaded) { $load.Files[$one] } })
    if (-not $files.Count) { return }
    $load.Depth++
    try {
        if (-not $load.SharedLoaded) {
            $load.SharedLoaded = $true
            Import-CustomCompletionFile @($load.Files.Values | Where-Object { $_.Shared } | ForEach-Object { $_.Name })
        }
        foreach ($file in $files) {
            if ($file.Loaded) { continue }   # by another one of them
            $file.Loaded = $true
            $previous = $load.Current
            $load.Current = $file
            # in a module, so a Tab never changes the variables of the shell
            try { . $load.Module { param($CustomCompletionPath) . $CustomCompletionPath } $file.Path }
            catch {
                $load.Failed = $true
                Write-Warning "completions: $($file.Name) failed to load: $_"
            } finally { $load.Current = $previous }
        }
    } finally { $load.Depth-- }
    if ($load.Depth) { return }
    # their functions go global: a closure (GetNewClosure) only sees those
    foreach ($function in & $load.Module { Get-ChildItem -Path function: }) {
        if ($function.ScriptBlock.Module -eq $load.Module) { Set-Item -Path "function:global:$($function.Name)" -Value $function.ScriptBlock }
    }
}

function Initialize-CustomCompletionFiles {
    param([string]$Dir)
    $load = $global:CustomCompletionLoad
    $found = ([IO.DirectoryInfo]$Dir).GetFiles('*.ps1')
    [array]::Sort([string[]]@(foreach ($item in $found) { $item.Name }), $found, [StringComparer]::OrdinalIgnoreCase)
    $stamp = $Dir
    # the shared parts (_*.ps1 but this file) first, then the completion files
    foreach ($isShared in $true, $false) {
        foreach ($item in $found) {
            if ($item.Name.StartsWith('_') -ne $isShared) { continue }
            $stamp += "|$($item.Name),$($item.Length),$($item.LastWriteTimeUtc.Ticks)"
            if ($item.Name -eq $CustomCompletionLibFile) { continue }
            $name = $item.BaseName
            $load.Files[$name] = @{
                Name = $name; Path = $item.FullName; Order = $load.Files.Count; Shared = $isShared; Commands = @{}; Loaded = $false
            }
        }
    }

    $indexDir = [IO.Path]::Combine([Environment]::GetFolderPath('LocalApplicationData'), 'WindowsPowerShell')
    $indexPath = [IO.Path]::Combine($indexDir, $CustomCompletionIndexFile)
    $lines = if ([IO.File]::Exists($indexPath)) { try { [IO.File]::ReadAllLines($indexPath) } catch { } }
    if ($lines -and $lines[0] -ceq $stamp) {
        $byCommand = $global:CustomCompletionCommands
        for ($i = 1; $i -lt $lines.Count; $i++) {
            $name, $keys = $lines[$i].Split("`t")
            foreach ($key in $keys) {
                if (-not $byCommand.ContainsKey($key)) { $byCommand[$key] = New-Object System.Collections.ArrayList }
                [void]$byCommand[$key].Add($name)
                $load.Native[$key.Split(':')[0]] = $true
            }
        }
        Register-CustomCompletionNative @($load.Native.Keys)
        return
    }

    Import-CustomCompletionFile @($load.Files.Keys)
    if ($load.Failed) { return }   # no index, so the next shell warns again
    $lines = @($stamp) + @($load.Files.Values | ForEach-Object { (@($_.Name) + @($_.Commands.Keys | Sort-Object)) -join "`t" })
    $temp = "$indexPath.$PID.tmp"
    try {
        # via a temp file, so a shell starting meanwhile never reads a half-written one
        [void][IO.Directory]::CreateDirectory($indexDir)
        [IO.File]::WriteAllLines($temp, [string[]]$lines)
        if ([IO.File]::Exists($indexPath)) { [IO.File]::Replace($temp, $indexPath, [NullString]::Value) } else { [IO.File]::Move($temp, $indexPath) }
    } catch {
        try { [IO.File]::Delete($temp) } catch { }
    }
}
Initialize-CustomCompletionFiles $PSScriptRoot
