# Usage:
# .tcore              -> trinitycore + npcbots
# .tcore help         -> show usage (also: --help, -h)

param(
    [Parameter(Position = 0)][string]$Variant = ''
)

function Write-Err  ([string]$m) { Write-Host $m -ForegroundColor Red }
function Write-Warn ([string]$m) { Write-Host $m -ForegroundColor DarkYellow }
function Write-Info ([string]$m) { Write-Host $m -ForegroundColor Cyan }

# Copied next to worldserver.exe by update_conf.py.
$UpdateConfScript = Join-Path -Path $env:my_notes_path -ChildPath "scripts\wow\update_conf.py"
$OverwriteScript = "overwrite.py"
$RequiredFiles = @("worldserver.conf", "libmysql.dll", "libcrypto-3-x64.dll", "libssl-3-x64.dll", "legacy.dll", $OverwriteScript)
$Repo = "TrinityCore-3.3.5-with-NPCBots"

function Show-Help {
    Write-Info "Usage: .tcore"
    Write-Host "  help, --help, -h                        show this help"
    Write-Host "cd's to the dir of the newest worldserver.exe build of $Repo and prints the run command."
}

# -match is case insensitive.
if ($Variant -match '^(help|--help|-h)$') {
    Show-Help
    return
} elseif ($Variant) {
    Write-Err "Unknown argument '$Variant'."
    Show-Help
    return
}

$repoPath = Join-Path -Path $env:code_root_dir -ChildPath "dev\cpp\$Repo"

# The newest worldserver.exe under <repo>/build*, the same one update_conf.py picks.
$basePath = $null
if (Test-Path $repoPath) {
    $newestExe = Get-ChildItem -Path $repoPath -Directory -Filter "build*" |
        ForEach-Object { Get-ChildItem -Path $_.FullName -Recurse -Depth 3 -Filter "worldserver.exe" -File -ErrorAction SilentlyContinue } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($newestExe) { $basePath = $newestExe.DirectoryName }
}

if ($basePath) {
    $path = $basePath
} elseif (Test-Path "D:\My files\svea_laptop\tcore\TrinityCore\build\bin\RelWithDebInfo") {
    $path = "D:\My files\svea_laptop\tcore\TrinityCore\build\bin\RelWithDebInfo"
} elseif (Test-Path "~/tcore/bin") {
    $path = "~/tcore/bin"
} else {
    Write-Warn "No worldserver.exe build found under $repoPath (and no ~/tcore/bin fallback) - build it first."
    return
}

cd $path
Write-Info "Using $Repo build: $path"

$missing = @($RequiredFiles | Where-Object { -not (Test-Path (Join-Path $path $_)) })
if ($missing.Count -gt 0) {
    Write-Warn "Warning: missing in ${path}: $($missing -join ', ')"
    Write-Warn "Tip: run 'python $UpdateConfScript tcore' - it copies them there."
}

echo "python $path\$OverwriteScript; $path\worldserver.exe"
