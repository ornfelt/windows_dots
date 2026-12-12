param(
    [switch]$Diff,
    [switch]$OutputOnly,
    [Alias('h')]
    [switch]$Help
)

# Regenerate and commit the diff files for the repos listed below (dwm, dmenu,
# st, awsm, ...) before pushing. Off by default; turn on with -Diff.
$GenerateDiffs = $false

function Show-Usage {
    $scriptName = Split-Path -Leaf $PSCommandPath
    Write-Host @"
Usage: $scriptName [-Diff] [-OutputOnly]
       $scriptName help | --help | -h

Push the current branch to GitHub using a token from the environment
(GITHUB_TOKEN, or ALT_GITHUB_TOKEN for archornf repos). The token is never on
a command line: a one-off git credential helper reads it from the environment.

Options:
  -Diff (-d)        Regenerate and commit the diff files for repos that have
                    them (dwm, dmenu, st, dwmblocks, awsm, stk-code,
                    AzerothCore/TrinityCore NPCBots) before pushing.
                    Default: $GenerateDiffs
  -OutputOnly (-o)  Print the commands instead of running them.
  -Help, -h, help   Show this help.
"@
}

# `help` and `--help` are not parameter names, so they end up in $args
if ($Help -or ($args.Count -gt 0 -and $args[0] -in @('help', '--help'))) {
    Show-Usage
    exit 0
}

if ($args.Count -gt 0) {
    Write-Host "Unknown argument(s): $args" -ForegroundColor Red
    Show-Usage
    exit 1
}

if ($Diff) {
    $GenerateDiffs = $true
}

#if (-not (Test-Path ".git")) {
#    Write-Error "This is not a git repository."
#    exit 1
#}

#$currentBranch = git rev-parse --abbrev-ref HEAD
#$pushUrl = git config --get remote.origin.url
$currentBranch = git rev-parse --abbrev-ref HEAD 2>$null
$pushUrl = git remote get-url --push origin 2>$null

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

$commands = New-Object System.Collections.Generic.List[String]

function Add-UpstreamIfMissing {
    param(
        [string]$UpstreamUrl
    )

    $existingUpstream = git remote get-url upstream 2>$null
    if (-not $existingUpstream) {
        $commands.Add("git remote add upstream $UpstreamUrl")
        Write-Output "upstream url did NOT exist... Added: $UpstreamUrl"
    } else {
        Write-Output "upstream url already added: $UpstreamUrl"
    }
}

$cleanedRepoName = $repoName -replace '\.git$', ''

if ($GenerateDiffs) {
    if ($repoOwner -eq "ornfelt") {
        switch ($cleanedRepoName) {
            "dwm" {
                Add-UpstreamIfMissing -UpstreamUrl "https://git.suckless.org/dwm"
                $commands.Add('git fetch --all')
                $commands.Add('git diff upstream/master..HEAD -- . ":(exclude)*.diff" | Set-Content -Encoding utf8 ./diff_upstream.diff')
                $commands.Add('git diff origin/bkp -- . ":(exclude)*.diff" ":(exclude)config.def.h" ":(exclude).gitignore" ":(exclude)patches/**" ":(exclude)patches_git/**" | Set-Content -Encoding utf8 ./diff_bkp.diff')
                $commands.Add('git diff origin/new -- . ":(exclude)*.diff" ":(exclude)config.def.h" ":(exclude).gitignore" ":(exclude)patches/**" ":(exclude)patches_git/**" | Set-Content -Encoding utf8 ./diff_new.diff')
                $commands.Add('git add -- diff_upstream.diff diff_bkp.diff diff_new.diff')
                $commands.Add('git commit -m "update diff files"')
            }
            "dmenu" {
                Add-UpstreamIfMissing -UpstreamUrl "https://git.suckless.org/dmenu"
                $commands.Add('git fetch --all')
                $commands.Add('git diff upstream/master..HEAD -- . ":(exclude)*.diff" | Set-Content -Encoding utf8 ./diff_upstream.diff')
                $commands.Add('git diff origin/bkp -- . ":(exclude)*.diff" ":(exclude)config.def.h" ":(exclude).gitignore" ":(exclude)patches/**" ":(exclude)patches_git/**" | Set-Content -Encoding utf8 ./diff_bkp.diff')
                $commands.Add('git add -- diff_upstream.diff diff_bkp.diff')
                $commands.Add('git commit -m "update diff files"')
            }
            "st" {
                Add-UpstreamIfMissing -UpstreamUrl "https://git.suckless.org/st"
                $commands.Add('git fetch --all')
                $commands.Add('git diff upstream/master..HEAD -- . ":(exclude)*.diff" | Set-Content -Encoding utf8 ./diff_upstream.diff')
                $commands.Add('git diff bkp -- . ":(exclude)*.diff" ":(exclude)config.def.h" ":(exclude).gitignore" ":(exclude)patches/**" ":(exclude)patches_git/**" | Set-Content -Encoding utf8 ./diff_bkp.diff')
                $commands.Add('git add -- diff_upstream.diff diff_bkp.diff')
                $commands.Add('git commit -m "update diff files"')
            }
            "dwmblocks" {
                Add-UpstreamIfMissing -UpstreamUrl "https://github.com/torrinfail/dwmblocks"
                $commands.Add('git fetch --all')
                $commands.Add('git diff upstream/master..HEAD -- . ":(exclude)*.diff" | Set-Content -Encoding utf8 ./diff_upstream.diff')
                $commands.Add('git add -- diff_upstream.diff')
                $commands.Add('git commit -m "update diff files"')
            }
            # git_push.sh delegates to the repo's own gen_diffs.sh (which also covers
            # the vendored claude_usage/ tree); that is a bash script, so the diffs
            # are generated inline here
            "awsm" {
                Add-UpstreamIfMissing -UpstreamUrl "https://github.com/lcpz/awesome-copycats"
                $commands.Add('git fetch --all')
                $commands.Add('git diff upstream/master..HEAD -- . ":(exclude)*.diff" | Set-Content -Encoding utf8 ./diff_upstream.diff')
                $commands.Add('git diff origin/bkp -- . ":(exclude)*.diff" ":(exclude).gitignore" ":(exclude)patches/**" ":(exclude)patches_git/**" | Set-Content -Encoding utf8 ./diff_bkp.diff')
                $commands.Add('git diff origin/tarneaux -- . ":(exclude)*.diff" ":(exclude).gitignore" ":(exclude)patches/**" ":(exclude)patches_git/**" | Set-Content -Encoding utf8 ./diff_tarneaux.diff')
                $commands.Add('git add -- diff_upstream.diff diff_bkp.diff diff_tarneaux.diff')
                $commands.Add('git commit -m "update diff files"')
            }
            # git writes the diff files itself (--output): piping through Set-Content
            # would turn LF into CRLF (and add a BOM in PowerShell 5.1), so the files
            # would differ from the ones git_push.sh writes on Linux
            "stk-code" {
                Add-UpstreamIfMissing -UpstreamUrl "https://github.com/supertuxkart/stk-code"
                $commands.Add('git fetch upstream')
                $commands.Add('git diff --output=diff_upstream.diffx upstream/master..HEAD -- . ":(exclude)*.diff"')
                $commands.Add('git diff --output=changes.diffx 3f125f6^!')
                $commands.Add('git add -- diff_upstream.diffx changes.diffx')
                $commands.Add('git commit -m "update diff files"')
            }
        }
    }

    if ($cleanedRepoName -eq 'AzerothCore-wotlk-with-NPCBots') {
        Add-UpstreamIfMissing -UpstreamUrl "https://github.com/trickerer/AzerothCore-wotlk-with-NPCBots"
        $commands.Add('git fetch upstream')

        if ($currentBranch -eq "linux") {
            $commands.Add('git diff --output=acore.diffx upstream/npcbots_3.3.5...linux -- . ":(exclude)*.conf" ":(exclude)*.patch" ":(exclude)*.diffx"')
        } else {
            $commands.Add('git diff --output=acore.diffx upstream/npcbots_3.3.5...npcbots_3.3.5 -- . ":(exclude)*.conf" ":(exclude)*.patch" ":(exclude)*.diffx"')
        }
        $commands.Add('git add -- acore.diffx')
        $commands.Add('git commit -m "update diff files"')
    }

    if ($cleanedRepoName -eq 'TrinityCore-3.3.5-with-NPCBots') {
        Add-UpstreamIfMissing -UpstreamUrl "https://github.com/trickerer/TrinityCore-3.3.5-with-NPCBots"
        $commands.Add('git fetch upstream')
        $commands.Add('git diff --output=tcore.diffx upstream/npcbots_3.3.5...npcbots_3.3.5 -- . ":(exclude)*.conf" ":(exclude)*.patch" ":(exclude)*.diffx"')
        $commands.Add('git add -- tcore.diffx')
        $commands.Add('git commit -m "update diff files"')
    }
}

if ($OutputOnly) {
    foreach ($cmd in $commands) {
        Write-Output $cmd
    }
}
else {
    foreach ($cmd in $commands) {
        Write-Host "Executing: $cmd"
        Invoke-Expression $cmd
    }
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

if ($cleanedRepoName -eq 'my_notes') {
    $tokenEnvVarName = "GITHUB_TOKEN" 
}

#$tokenValue = $env:$tokenEnvVarName
$tokenValue = [System.Environment]::GetEnvironmentVariable($tokenEnvVarName)
if (-not $tokenValue) {
    Write-Error "No token found for repository owner: $repoOwner"
    exit 1
}

# The token stays off the command line: git asks this one-off credential
# helper for it, and the helper reads it from the environment. A token in the
# push URL shows up wherever the command line does: in the process list, and in
# the error record Windows PowerShell 5.1 makes of git's stderr (its progress
# and "To https://..." lines), which echoes the command it ran. The empty helper
# first drops the configured ones (Git for Windows' credential manager), so they
# neither answer with another account's login (a 403) nor store the token.
# No double quotes in the helper: PowerShell 5.1 drops them from the arguments
# of a native command.
$credentialHelper = "!f() { test `$1 = get && echo username=x-access-token && echo password=`$$tokenEnvVarName; }; f"
$pushUrlNoToken = "https://github.com/$repoOwner/$repoName"
$pushArgs = @('-c', 'credential.helper=', '-c', "credential.helper=$credentialHelper",
              'push', $pushUrlNoToken, $currentBranch)
$pushCommandDisplay = "git -c credential.helper= -c 'credential.helper=$credentialHelper' push $pushUrlNoToken $currentBranch"

# Pushing to a URL instead of to origin doesn't update origin/<branch>, so git
# would keep saying the branch is ahead. Update it after a successful push,
# like pushing to origin does.
$syncCommand = "git update-ref refs/remotes/origin/$currentBranch refs/heads/$currentBranch"
# A URL push never sets an upstream either, and without one git status doesn't
# compare the branch with origin at all. Set it once origin/<branch> exists.
git rev-parse -q --verify '@{u}' 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    $syncCommand += "; git branch --set-upstream-to=origin/$currentBranch"
}

# no && in Windows PowerShell 5.1
$pushCommandDisplay = "$pushCommandDisplay; if (`$LASTEXITCODE -eq 0) { $syncCommand }"

if ($OutputOnly) {
    Write-Output $pushCommandDisplay
} else {
    Write-Host "Executing: $pushCommandDisplay"
    & git @pushArgs
    if ($LASTEXITCODE -eq 0) {
        Invoke-Expression $syncCommand
    }
}
