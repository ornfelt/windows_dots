# run_all.ps1 in {my_notes_path}/repos/general: deletes the dirs of a repos.txt and clones them again. The
# shape is described in _lib.ps1. The .zsh twin (notes_repos.zsh) covers more scripts of repos/.
#
#   .\run_all.ps1 <Tab>    the script's own $defaultTargetDir lines (most commented out) that exist here

$notesReposRunAll = 'repos/general/run_all.ps1'

# The existing dirs of the $defaultTargetDir lines ($env:x expanded; nothing of the line is run)
function Get-NotesReposTargetDirs {
    param($Ctx)
    $script = @(
        Join-Path $Ctx.Cwd 'run_all.ps1'
        if ($Ctx.Root) { Join-Path $Ctx.Root 'repos/general/run_all.ps1' }
    ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $script) { return }
    foreach ($line in Get-Content -LiteralPath $script) {
        if ($line -notmatch '^[#\s]*\$defaultTargetDir\s*=\s*"([^"]+)"') { continue }
        $dir = [regex]::Replace($Matches[1], '\$env:(\w+)', { param($m) [Environment]::GetEnvironmentVariable($m.Groups[1].Value) })
        if (Test-Path -LiteralPath $dir -PathType Container) { New-CompletionValue $dir 'target dir of the script' }
    }
}

Register-CustomCompletion @{
    Commands      = @('run_all')
    ProjectMarker = @($notesReposRunAll)
    RequireRoot   = $true
    Title         = 'run_all'
    Positional    = @{ Arg = 'target'; Max = 1 }
    Values        = @{ target = { param($ctx) Get-NotesReposTargetDirs $ctx } }
}
