# The git scripts, by their my_scripts wrapper and alias (.gc) and by their own name in my_notes
# (python git_checkout.py): .gc, .gcp, .gd, .gp, .gr, .do_the_thing, .gs, .gb, .git_diff,
# .audit_diff_commit_info, .audit_diff_restore, .module_sync, .gen_commit_msg, .diff_shader_git, and
# .git_check, .git_commit, .git_ignore, .git_pull, .git_push, .git_status, .copy_git_msg.
# Their options are read from the scripts (_scripts.ps1); here are the values. The refs, commits and
# changed files are those of the repo of -C / --repo / -Dir on the line, else the cwd's; only reading
# git commands run.
#
#   .gc <Tab>                  the sources (local, remote, recent, ...) and the branches
#   .gp show -r <Tab>          HEAD, branches, tags, commits
#   .gs Blame -Files <Tab>     the files
#   .gb Ahead -Base <Tab>      the branches

$GitScriptsDir = '{my_notes_path}/scripts/files/git_scripts'
$GitRepoOptions = @('-C', '--repo', '--directory', '-Dir')
$GitRefCount = 300
$GitCommitCount = 60
$GitDates = [ordered]@{ '1 day ago' = ''; '1 week ago' = ''; '1 month ago' = ''; '3 months ago' = ''; '1 year ago' = '' }
$GitCounts = [ordered]@{ '5' = 'five'; '10' = 'ten'; '20' = 'twenty'; '50' = 'fifty'; '100' = 'a hundred' }
$GitExtensions = @('c', 'cpp', 'cs', 'go', 'h', 'java', 'js', 'json', 'lua', 'md', 'ps1', 'py', 'rs', 'sh', 'sql', 'ts', 'txt')

# git's output lines in the repo of the line
function Get-GitLines {
    param($Ctx, [string[]]$Arguments)
    $repo = $Ctx.Cwd
    for ($i = 0; $i -lt $Ctx.Words.Count; $i++) {
        foreach ($name in $GitRepoOptions) {
            if ($Ctx.Words[$i] -ceq $name -and $i + 1 -lt $Ctx.Words.Count) { $repo = $Ctx.Words[$i + 1] }
            elseif ($Ctx.Words[$i].StartsWith("$name=")) { $repo = $Ctx.Words[$i].Substring($name.Length + 1) }
        }
    }
    $encoding = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
        & git -C (Expand-CustomCompletionPath $repo.Trim('"', "'")) -c core.quotePath=false @Arguments 2>$null
    } catch { } finally { [Console]::OutputEncoding = $encoding }
}

function Get-GitRefs {
    param($Ctx, [string[]]$Kinds = @('heads', 'remotes'))
    $lines = Get-GitLines $Ctx (@('for-each-ref', '--sort=-committerdate', "--count=$GitRefCount",
        '--format=%(refname:short)%09%(committerdate:relative)  %(subject)') + @($Kinds | ForEach-Object { "refs/$_" }))
    foreach ($line in $lines) { $name, $about = $line -split "`t", 2; New-CompletionValue $name $about }
}

function Get-GitCommits {
    param($Ctx)
    foreach ($line in Get-GitLines $Ctx @('log', '-n', "$GitCommitCount", '--format=%h%x09%s (%cr)')) {
        $hash, $about = $line -split "`t", 2
        New-CompletionValue $hash $about
    }
}

function Get-GitChangedFiles {
    param($Ctx)
    foreach ($file in Get-GitLines $Ctx @('diff', '--name-only', '--relative', 'HEAD')) { New-CompletionValue $file 'changed' }
    foreach ($file in Get-GitLines $Ctx @('ls-files', '--others', '--directory', '--exclude-standard')) { New-CompletionValue $file 'untracked' }
}

$GitBranches = { param($ctx) Get-GitRefs $ctx }
$GitRefs = { param($ctx) Get-GitRefs $ctx @('heads', 'remotes', 'tags') }
$GitRevs = {
    param($ctx)
    New-CompletionValue 'HEAD' 'the current commit'
    New-CompletionValue 'HEAD~1' 'the commit before it'
    Get-GitRefs $ctx @('heads', 'remotes', 'tags')
    Get-GitCommits $ctx
}
$GitRemotes = { param($ctx) foreach ($name in Get-GitLines $ctx @('remote')) { New-CompletionValue $name 'remote' } }
$GitExtensionValues = { foreach ($name in $GitExtensions) { New-CompletionValue $name "*.$name" } }

# A script's table of modes / sources, once: not when one of them is on the line
function New-GitTableSource {
    param([string]$Script, [string]$Table)
    $source = "$GitScriptsDir/$Script"
    { Get-PyTable (Resolve-ScriptPath $source) $Table }.GetNewClosure()
}
function Get-GitBareWords { param($Ctx) @(Get-CustomCompletionBareWords $Ctx.Spec $Ctx.Words | ForEach-Object { $Ctx.Words[$_] }) }

$GitPicker = [ordered]@{ fzf = 'fzf'; python = 'the built-in one'; auto = 'fzf when it is installed' }
$GitCheckoutSources = New-GitTableSource 'git_checkout.py' 'SOURCES'
$GitCherryPickSources = New-GitTableSource 'git_cherry_pick.py' 'SOURCES'
$GitDiffModes = New-GitTableSource 'git_diff.py' 'MODES'
$GitPickModes = New-GitTableSource 'git_pick.py' 'MODES'

# --- pick with fzf: git_checkout, git_cherry_pick, git_diff, git_pick ----------------------------

Register-ScriptCompletion -Name gc -Source "$GitScriptsDir/git_checkout.py" -Values @{
    rest           = {
        param($ctx)
        if (-not (Get-GitBareWords $ctx).Count) {
            & $GitCheckoutSources
            New-CompletionValue '-' 'the branch you came from'
        }
        Get-GitRefs $ctx
    }
    source         = $GitCheckoutSources
    branch         = $GitRefs
    create         = $GitBranches
    picker         = $GitPicker
    tool           = [ordered]@{ auto = 'switch when git has it'; switch = 'git switch'; checkout = 'git checkout' }
    'preview-mode' = [ordered]@{ full = 'the commits and the files'; log = 'the commits'; diff = 'the files that differ from HEAD' }
    'preview-log'  = $GitCounts
    limit          = $GitCounts
    sort           = [ordered]@{ date = 'newest first'; name = 'by name' }
} -Help @{
    source = 'the branches to offer'; tool = 'the git command'; sort = 'the order of the branches'
    'preview-mode' = 'what the preview shows'; 'preview-log' = 'commits in the preview'; 'preview-ref' = 'the ref of the fzf preview'
}

Register-ScriptCompletion -Name gcp -Source "$GitScriptsDir/git_cherry_pick.py" -Values @{
    rest              = {
        param($ctx)
        if ((Get-GitBareWords $ctx).Count) { & $GitRevs $ctx } else { & $GitCherryPickSources; Get-GitRefs $ctx @('heads', 'remotes', 'tags') }
    }
    source            = $GitCherryPickSources
    rev               = $GitRevs
    branch            = $GitBranches
    limit             = $GitCounts
    picker            = $GitPicker
    mainline          = [ordered]@{ '1' = 'the branch merged into'; '2' = 'the merged branch' }
    'preview-mode'    = [ordered]@{ full = 'the diffstat and the patch'; stat = 'the diffstat'; patch = 'the patch' }
    'strategy-option' = [ordered]@{
        ours = 'this branch wins'; theirs = 'the picked commit wins'; 'ignore-space-change' = 'whitespace changes ignored'
        'ignore-all-space' = 'all whitespace ignored'; patience = 'the patience diff'
    }
} -Help @{ 'preview-mode' = 'what the preview shows'; limit = 'offer at most this many commits' }

$GitDiffRevs = {
    param($ctx)
    if (@($ctx.Words | Where-Object { $_ -in 'branch', 'branches', 'b', 'compare' }).Count) { Get-GitRefs $ctx @('heads', 'remotes', 'tags') }
    else { & $GitRevs $ctx }
}
Register-ScriptCompletion -Name gd -Source "$GitScriptsDir/git_diff.py" -Values @{
    rest           = { param($ctx) if ((Get-GitBareWords $ctx).Count) { & $GitDiffRevs $ctx } else { & $GitDiffModes } }
    start          = $GitDiffRevs
    end            = $GitDiffRevs
    branch         = $GitBranches
    source         = [ordered]@{ all = 'local and remote branches'; local = 'local branches'; remote = 'remote-tracking branches'; tag = 'tags' }
    limit          = $GitCounts
    picker         = $GitPicker
    'preview-mode' = [ordered]@{ full = 'the diffstat and the patch'; stat = 'the diffstat'; patch = 'the patch' }
} -Help @{
    start = 'the first commit (or branch)'; end = 'the last commit (or branch)'; source = 'the refs of the branch picker'
    limit = 'offer at most this many commits'; 'preview-mode' = 'what the preview shows'
}

# the modes that read the history take any file, the others a changed one
$GitPickHistoryModes = @('log', 'l', 'log-patch', 'lp', 'logp', 'blame', 'b', 'annotate', 'show', 'cat', 'ls-files', 'ls', 'restore-source')
Register-ScriptCompletion -Name gp -Source "$GitScriptsDir/git_pick.py" -Values @{
    rest           = {
        param($ctx)
        $bare = Get-GitBareWords $ctx
        if (-not $bare.Count) { & $GitPickModes }
        if ($bare.Count -and $GitPickHistoryModes -contains $bare[0]) { Get-PathValues $ctx.Word } else { Get-GitChangedFiles $ctx }
    }
    rev            = $GitRevs
    picker         = $GitPicker
    limit          = $GitCounts
    'restore-mode' = [ordered]@{ auto = 'decided from the files'; worktree = 'the working tree'; staged = 'the index'; both = 'both' }
}

Register-ScriptCompletion -Name gr -Source "$GitScriptsDir/restore_ws_only.py" -Values @{
    paths  = { param($ctx) Get-GitChangedFiles $ctx }
    path   = { param($ctx) Get-GitChangedFiles $ctx }
    source = $GitRevs
    level  = [ordered]@{ eol = 'line endings and trailing space'; space = 'also runs of spaces'; all = 'every whitespace character' }
}

Register-ScriptCompletion -Name do_the_thing -Source "$GitScriptsDir/do_the_thing.py" -Help @{ file = 'the commit message file' }

# --- search the history, the branches, a filtered diff -------------------------------------------

Register-ScriptCompletion -Name gs -Source '{my_notes_path}/scripts/git_helper/gs.ps1' -Values @{
    Action = [ordered]@{
        Latest = 'the newest commits of the files'; First = 'the oldest commits of the files'; Created = 'when the files were added'
        Dump = 'commits with their patches, to a file'; SearchCode = 'commits whose diff matches -Pattern'
        SearchMsg = 'commits whose message matches -Pattern'; Blame = 'who wrote each line'; Authors = 'who changed the files'
        Stats = 'insertions and deletions per commit'; Refs = 'the branches and tags with changes to the files'; Help = 'the help'
    }
    Ext    = $GitExtensionValues
    Count  = $GitCounts
    Branch = $GitRefs
    Since  = $GitDates
    Until  = $GitDates
} -Help @{ Action = 'what to show' }

Register-ScriptCompletion -Name gb -Source '{my_notes_path}/scripts/git_branches/gb.ps1' -Values @{
    Pattern   = $GitBranches
    Branch    = $GitBranches
    Base      = $GitRefs
    Count     = $GitCounts
    Since     = $GitDates
    Until     = $GitDates
    StaleDays = [ordered]@{ '30' = 'a month'; '60' = 'two months'; '90' = 'three months'; '180' = 'half a year' }
}

Register-ScriptCompletion -Name git_diff -Source '{my_notes_path}/scripts/git_diff/git_diff.ps1' -WrapperOnly -Values @{
    Commits    = [ordered]@{ '1' = 'HEAD~1'; '2' = 'HEAD~2'; '3' = 'HEAD~3'; '5' = 'HEAD~5'; '10' = 'HEAD~10' }
    Branch     = $GitBranches
    Ref        = $GitRevs
    Since      = $GitDates
    Remote     = $GitRemotes
    Extensions = $GitExtensionValues
    Source     = [ordered]@{ working = 'the working tree'; head = 'the committed state'; staged = 'the index' }
    Context    = [ordered]@{ '0' = 'no context'; '3' = 'as git has it'; '10' = 'ten lines'; '50' = 'fifty lines' }
    Format     = [ordered]@{
        patch = 'the diff'; stat = 'a summary per file'; nameonly = 'the file names'; namestatus = 'the names and their status'
        shortstat = 'one line'; numstat = 'numbers per file'
    }
} -Help @{ Dir = 'the repository' }

# --- audits, commit messages ---------------------------------------------------------------------

Register-ScriptCompletion -Name audit_diff_commit_info -Source '{my_notes_path}/scripts/git_audit/audit_diff_commit_info.py' -Values @{ diff = '<file>' }
Register-ScriptCompletion -Name audit_diff_restore -Source '{my_notes_path}/scripts/git_audit/audit_diff_restore.py' -Values @{ diff = '<file>' }
Register-ScriptCompletion -Name module_sync -Source '{my_notes_path}/scripts/git_audit/module_sync_audit.py' -Values @{
    path_positional = '<dir>'; path = '<dir>'; 'base-ref' = $GitRevs; ref = $GitRevs
}

# the providers of git_commit_msg's package, by the name of their module
$GitMessageProviders = {
    $file = Resolve-ScriptPath '{code_root_dir}/dev/x/utils/ai/git_commit_msg/provider_defaults.py'
    if (-not (Test-Path -LiteralPath $file)) { return }
    Get-CustomCompletionCached "git-message-providers|$file" @($file) {
        foreach ($found in [regex]::Matches([IO.File]::ReadAllText($file), '(?m)^\s+Name: str = "([^"]+)"\s+DisplayName: str = "([^"]+)"')) {
            New-CompletionValue $found.Groups[1].Value $found.Groups[2].Value
        }
    }
}
Register-ScriptCompletion -Name gen_commit_msg -Source '{code_root_dir}/dev/x/utils/ai/git_commit_msg/gen_commit_msg.py' -Values @{
    provider = $GitMessageProviders
} -Help @{ provider = 'the AI provider'; 'dump-dir' = 'the dir of the diff, request and response files' }

Register-ScriptCompletion -Name diff_shader_git -Source '{code_root_dir}/dev/x/gfx/wc_compiler_test/diff_shader_git.py' -Values @{
    files = { param($ctx) New-CompletionValue '*' 'all of them'; Get-PathValues $ctx.Word -Filter '*.gfx*' }
}

# --- the repos ---------------------------------------------------------------------------------

$GitCheckTargets = {
    param($ctx)
    New-CompletionValue 'all' 'every repo'
    New-CompletionValue 'wow' 'the wow repos'
    New-CompletionValue 'term' 'terminals and editors (terminal)'
    New-CompletionValue 'dots' 'the dotfiles, with the term ones'
    New-CompletionValue 'other' 'the other repos (x)'
    New-CompletionValue 'help' 'the help'
    Get-PathValues $ctx.Word -Dirs
}
Register-ScriptCompletion -Name git_check -Values @{ Targets = $GitCheckTargets }
Register-ScriptCompletion -Name git_commit -Values @{ Path = { param($ctx) Get-GitChangedFiles $ctx } }
Register-ScriptCompletion -Name git_ignore -Values @{ Language = $ScriptLanguages } -Help @{ Language = 'the language' }
Register-ScriptCompletion -Name git_pull -Values @{ OutputOnly = [ordered]@{ true = 'print the commands only'; help = 'the help' } } `
    -Help @{ OutputOnly = 'any value: print the commands only' }
Register-ScriptCompletion -Name git_push -Help @{ OutputOnly = 'print the commands only' }
Register-ScriptCompletion -Name git_status
Register-WordCompletion -Name copy_git_msg -First { New-CompletionValue 'print' 'any word: print the command only' }
