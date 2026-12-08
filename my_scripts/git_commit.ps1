param(
    [Alias('f')]
    [switch]$Force,
    [Alias('o')]
    [switch]$OutputOnly,
    [Alias('h')]
    [switch]$Help,
    # Only these files, directories or git pathspec patterns are staged and committed
    [Alias('p')]
    [ValidateNotNullOrEmpty()]
    [string[]]$Path,
    # Everything else is the commit message, so quoting it is optional
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
    [string[]]$Message
)

# Identity for the commit, passed with git -c so no config file is changed
$CommitName = 'ornfelt'
$CommitEmail = 'jonasornfelt@outlook.com'
# GitHub owners whose repos this identity belongs in
$AllowedOwners = @('ornfelt', 'archornf')

function Show-Usage {
    $scriptName = Split-Path -Leaf $PSCommandPath
    Write-Host @"
Usage: $scriptName [-Force] [-OutputOnly] [-Path <path>[,<path>...]] <commit message>
       $scriptName help | --help | -h

Stage everything (git add -A), or only the -Path paths, and commit it as
$CommitName <$CommitEmail>, whatever user.name / user.email the git config
says. Refuses to run when origin is not a GitHub repo of
$($AllowedOwners -join ' / ').

Options:
  -Force (-f)       Commit anyway when origin is not one of those repos (warns).
  -OutputOnly (-o)  Print the commands instead of running them.
  -Path (-p)        Stage and commit only these files, directories or git
                    pathspec patterns, comma separated and relative to the
                    current directory. Other changes stay out of the commit,
                    also ones that are already staged.
  -Help, -h, help   Show this help.

Examples:
  $scriptName "Fix the thing"
  $scriptName fix the thing
  $scriptName -Path scripts/foo "Add the foo script"
  $scriptName -p notes,'*.md' Update the notes
  $scriptName -p ':!notes' Commit everything but the notes
"@
}

$commitMessage = (@($Message) -join ' ').Trim()

# -in is case-insensitive, so HELP / --HELP also work
if ($Help -or $commitMessage -in @('help', '--help')) {
    Show-Usage
    exit 0
}

if (-not $commitMessage) {
    Write-Host "No commit message given." -ForegroundColor Red
    Show-Usage
    exit 1
}

$repoRoot = git rev-parse --show-toplevel 2>$null
if (-not $repoRoot) {
    Write-Host "Error: Not inside a git repository." -ForegroundColor Red
    exit 1
}

# github.com:owner/repo(.git), github.com/owner/repo(.git), also through an ssh
# host alias such as github.com-archornf
function Get-GitHubOwner {
    param([string]$Url)
    if ($Url -match 'github[^:/]*[:/]+(?<owner>[^/]+)/[^/]+?(\.git)?/?$') {
        return $Matches['owner']
    }
    return $null
}

# Tokens in https remotes stay out of the output
function Hide-Credentials {
    param([string]$Url)
    return $Url -replace '://[^/@]+@', '://'
}

# Every fetch and push url of origin has to be one of the allowed owners' repos
$originUrls = @(git remote get-url --all origin 2>$null) + @(git remote get-url --push --all origin 2>$null) |
    Where-Object { $_ } | Select-Object -Unique

$problems = New-Object System.Collections.Generic.List[string]
if (-not $originUrls) {
    $problems.Add("the repo has no 'origin' remote")
}
foreach ($url in $originUrls) {
    $owner = Get-GitHubOwner $url
    if (-not $owner) {
        $problems.Add("origin $(Hide-Credentials $url) is not a GitHub repo")
    } elseif ($owner -notin $AllowedOwners) {
        $problems.Add("origin $(Hide-Credentials $url) belongs to '$owner'")
    }
}

if ($problems.Count -gt 0) {
    $text = "Not one of your repos ($($AllowedOwners -join ' / ')): $($problems -join '; ')"
    if (-not $Force) {
        Write-Host "Error: $text" -ForegroundColor Red
        Write-Host "Nothing was staged or committed. Use -Force to commit as $CommitName <$CommitEmail> anyway." -ForegroundColor Red
        exit 1
    }
    Write-Warning "$text. Committing anyway (-Force)."
}

# author.* / committer.* from any config file would win over user.*, so they
# are set too. The GIT_AUTHOR_* / GIT_COMMITTER_* environment variables win
# over all of it; those are only warned about.
$identity = @(
    '-c', "user.name=$CommitName", '-c', "user.email=$CommitEmail",
    '-c', "author.name=$CommitName", '-c', "author.email=$CommitEmail",
    '-c', "committer.name=$CommitName", '-c', "committer.email=$CommitEmail"
)
$overridingEnvVars = @('GIT_AUTHOR_NAME', 'GIT_AUTHOR_EMAIL', 'GIT_COMMITTER_NAME', 'GIT_COMMITTER_EMAIL') |
    Where-Object { [System.Environment]::GetEnvironmentVariable($_) }
if ($overridingEnvVars) {
    Write-Warning "$($overridingEnvVars -join ', ') set in the environment; git uses those instead of $CommitName <$CommitEmail>."
}

# Quotes an argument in the printed commands when a shell would need it
function Format-Argument {
    param([string]$Text)
    if ($Text -match '^[\w./\\:+=-]+$') {
        return $Text
    }
    return "'" + ($Text -replace "'", "''") + "'"
}

# With -Path, git commit gets the paths too, so it leaves out whatever else
# is staged. A trailing \ is dropped: Windows PowerShell quotes paths with
# spaces when passing them to git, and "dir\" would escape the closing quote.
$pathArgs = @()
if ($PSBoundParameters.ContainsKey('Path')) {
    $pathArgs = @('--') + @($Path | ForEach-Object { $_ -replace '(?<=[^\\/:])[\\/]+$', '' })
}
$addArgs = @('add', '-A') + $pathArgs

$addCommand = 'git ' + (($addArgs | ForEach-Object { Format-Argument $_ }) -join ' ')
$commitDisplay = "git $($identity -join ' ') commit -m `"$($commitMessage -replace '"', '\"')`""
if ($pathArgs.Count -gt 0) {
    $commitDisplay += ' ' + (($pathArgs | ForEach-Object { Format-Argument $_ }) -join ' ')
}

if ($OutputOnly) {
    Write-Output $addCommand
    Write-Output $commitDisplay
    exit 0
}

Write-Host "Executing: $addCommand"
git @addArgs
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

# git commit's own "nothing to commit" would list the changes outside -Path,
# as if those were the problem
if ($pathArgs.Count -gt 0) {
    git diff --cached --quiet @pathArgs
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Nothing to commit in $($Path -join ', ')." -ForegroundColor Red
        exit 1
    }
    if ($LASTEXITCODE -ne 1) {
        exit $LASTEXITCODE
    }
}

# The message goes through a UTF-8 file (-F) rather than -m: Windows
# PowerShell 5.1 drops embedded double quotes from native arguments and can
# mangle non-ASCII characters
$messageFile = [System.IO.Path]::GetTempFileName()
try {
    [System.IO.File]::WriteAllText($messageFile, $commitMessage, (New-Object System.Text.UTF8Encoding $false))
    Write-Host "Executing: $commitDisplay"
    git @identity commit -F $messageFile @pathArgs
    $commitExitCode = $LASTEXITCODE
} finally {
    Remove-Item -LiteralPath $messageFile -Force -ErrorAction SilentlyContinue
}

if ($commitExitCode -ne 0) {
    exit $commitExitCode
}

git --no-pager log -1 --format='Committed %h as %an <%ae> (committer %cn <%ce>)'
