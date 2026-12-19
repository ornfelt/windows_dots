param(
    [string]$OutputOnly,
    [Alias('h')]
    [switch]$Help
)

function Show-Usage {
    $scriptName = Split-Path -Leaf $PSCommandPath
    Write-Host @"
Usage: $scriptName [anything]
       $scriptName help | --help | -h

Pull the current branch from GitHub using a token from the environment
(GITHUB_TOKEN, or ALT_GITHUB_TOKEN for archornf repos). The token is never on
a command line: a one-off git credential helper reads it from the environment.

Arguments:
  (none)            Run the git pull.
  anything else     Print the git pull command instead of running it.
  -Help, -h, help   Show this help.
"@
}

# `help` / `--help` bind to $OutputOnly (first positional argument).
# -in and parameter names are case-insensitive, so HELP / -H also work.
if ($Help -or $OutputOnly -in @('help', '--help')) {
    Show-Usage
    exit 0
}

$currentBranch = git rev-parse --abbrev-ref HEAD 2>$null
$pushUrl       = git remote get-url --push origin 2>$null

if (-not $currentBranch -or -not $pushUrl) {
    Write-Error "Unable to determine current branch or remote URL."
    exit 1
}

if ($pushUrl -match "github.com[:/](?<owner>[^/]+)/(?<repo>[^/]+)(\.git)?$") {
    $repoOwner = $Matches['owner']
    $repoName  = $Matches['repo']
} else {
    Write-Error "Could not extract owner/organization from remote URL."
    exit 1
}

switch ($repoOwner) {
    "ornfelt"    { $tokenEnvVarName = "GITHUB_TOKEN" }
    "sveawebpay" { $tokenEnvVarName = "GITHUB_TOKEN" }
    "rewow"      { $tokenEnvVarName = "GITHUB_TOKEN" }
    "archornf"   { $tokenEnvVarName = "ALT_GITHUB_TOKEN" }
    default {
        Write-Error "Unsupported repository owner: $repoOwner"
        exit 1
    }
}

$cleanedRepoName = $repoName -replace '\.git$', ''

if ($cleanedRepoName -eq 'my_notes') {
    $tokenEnvVarName = "GITHUB_TOKEN" 
}

$tokenValue = [System.Environment]::GetEnvironmentVariable($tokenEnvVarName)
if (-not $tokenValue) {
    Write-Error "No token found for repository owner: $repoOwner"
    exit 1
}

# The token stays off the command line, as in git_push.ps1: git asks this
# one-off credential helper for it, and the helper reads it from the
# environment. The empty helper first drops the configured ones (Git for
# Windows' credential manager, gh), so they don't answer with another account's
# login. Single quotes keep $1 and the token variable for git's sh; no double
# quotes in the helper, as PowerShell 5.1 drops them from native arguments.
$credentialHelper = "!f() { test `$1 = get && echo username=x-access-token && echo password=`$$tokenEnvVarName; }; f"
$gitWithToken = "git -c credential.helper= -c 'credential.helper=$credentialHelper'"
$pullUrlNoToken = "https://github.com/$repoOwner/$repoName"

# No token in these, so the displayed command is the one that runs
$pullCommandActual  = "$gitWithToken pull $pullUrlNoToken $currentBranch"
$pullCommandDisplay = $pullCommandActual
$rebaseCommandActual  = "$gitWithToken pull --rebase $pullUrlNoToken $currentBranch"
$rebaseCommandDisplay = $rebaseCommandActual

# Pulling from a URL instead of from origin doesn't update origin/<branch>, so
# git would say the branch is ahead by the pulled commits. Point it at what was
# fetched (FETCH_HEAD) after a successful pull, like pulling from origin does.
$syncCommand = "git update-ref refs/remotes/origin/$currentBranch FETCH_HEAD"
# A URL pull never sets an upstream either, and without one git status doesn't
# compare the branch with origin at all. Set it once origin/<branch> exists.
git rev-parse -q --verify '@{u}' 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    $syncCommand += "; git branch --set-upstream-to=origin/$currentBranch"
}

# no && in Windows PowerShell 5.1
$pullCommandDisplay = "$pullCommandDisplay; if (`$LASTEXITCODE -eq 0) { $syncCommand }"
$rebaseCommandDisplay = "$rebaseCommandDisplay; if (`$LASTEXITCODE -eq 0) { $syncCommand }"

if ($OutputOnly) {
    Write-Output $pullCommandDisplay
} else {
    Write-Host "Executing: $pullCommandDisplay"
    # git's stderr is shown as usual and also kept in $pullOutput, so a
    # divergent-branches failure can be told apart from other failures.
    # 2>&1 turns native stderr into error records in Windows PowerShell 5.1,
    # which would stop the script under ErrorActionPreference = Stop.
    $ErrorActionPreference = 'Continue'
    $pullOutput = Invoke-Expression "$pullCommandActual 2>&1" | ForEach-Object {
        $line = "$_"
        Write-Host $line
        $line
    }
    if ($LASTEXITCODE -ne 0 -and ($pullOutput -join "`n") -match 'reconcile divergent branches') {
        $answer = Read-Host "Branches have diverged. Pull via rebase? [y/N]"
        # -in is case-insensitive, so Y / YES also work
        if ("$answer".Trim() -in @('y', 'yes')) {
            Write-Host "Executing: $rebaseCommandDisplay"
            Invoke-Expression $rebaseCommandActual
        } else {
            Write-Host "Rebase declined, nothing pulled."
        }
    }
    if ($LASTEXITCODE -eq 0) {
        Invoke-Expression $syncCommand
    }
}

