$codeRootDir = $env:code_root_dir

# -- Color helpers -------------------------------------------------------------

function Write-Ok      ([string]$m) { Write-Host $m -ForegroundColor Green }
function Write-Err     ([string]$m) { Write-Host $m -ForegroundColor Red }
function Write-Warn    ([string]$m) { Write-Host $m -ForegroundColor DarkYellow }
function Write-Info    ([string]$m) { Write-Host $m -ForegroundColor Cyan }

# A dir installed here from dotfiles no longer comes from windows_dots: its revision stamp
# (my_scripts\dots_stamp.ps1) would name the wrong repo, so it goes and dots-sync goes by the diffs
$dotsRevisionFile = ".dots-revision"
function Remove-DotsStamp([string]$dir) {
    $stampFile = Join-Path -Path $dir -ChildPath $dotsRevisionFile
    if (Test-Path -LiteralPath $stampFile) {
        Remove-Item -LiteralPath $stampFile -Force
        Write-Info "Removed the revision stamp in ${dir}: it comes from dotfiles now"
    }
}

# Prompt for confirmation before proceeding
Write-Host "Do you want to proceed? " -ForegroundColor DarkYellow -NoNewline
$confirmation = Read-Host "(y/n)"
if ($confirmation -notmatch "^(?i)y(?:es)?$") {
    Write-Warn "Operation canceled by the user."
    exit 0
}

# Define source and target dirs
$dotfilesDir = Join-Path -Path $codeRootDir -ChildPath "dev/x/dotfiles/.config"
$nvimSourceDir = Join-Path -Path $dotfilesDir -ChildPath "nvim"
$localAppDataDir = [System.Environment]::GetFolderPath('LocalApplicationData')
$nvimTargetDir = Join-Path -Path $localAppDataDir -ChildPath "nvim"

# Check if Git is installed
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Err "Git is not installed. Please install Git and try again."
    exit 1
}

# Clone the repository if dotfilesDir doesn't exist
if (-Not (Test-Path -Path $dotfilesDir)) {
    Write-Info "dotfiles directory does not exist. Cloning repository..."
    $repoUrl = "https://github.com/archornf/dotfiles"
    $cloneTargetDir = Join-Path -Path $codeRootDir -ChildPath "dev/x/dotfiles"
    git clone $repoUrl $cloneTargetDir
}

# Perform a git pull in the repo
Write-Info "Updating dotfiles repository..."
Push-Location -Path $dotfilesDir
git pull
Pop-Location

if (Test-Path -Path $dotfilesDir) {
    # Create the target nvim directory if it doesn't exist
    if (-Not (Test-Path -Path $nvimTargetDir)) {
        New-Item -ItemType Directory -Path $nvimTargetDir | Out-Null
    }

    # Force copy the contents of the nvim directory to %localappdata%\nvim
    Get-ChildItem -Path $nvimSourceDir -Recurse | ForEach-Object {
        $targetPath = $_.FullName -replace [regex]::Escape($nvimSourceDir), $nvimTargetDir
        if ($_.PSIsContainer) {
            if (-Not (Test-Path -Path $targetPath)) {
                New-Item -ItemType Directory -Path $targetPath | Out-Null
            }
        } else {
            Copy-Item -Path $_.FullName -Destination $targetPath -Force
        }
    }
    Write-Ok "nvim directory has been copied to $nvimTargetDir."
    Remove-DotsStamp $nvimTargetDir
} else {
    Write-Err "dotfiles directory does not exist."
}

# Copy the wezterm config: its own files only, and ~/.wezterm.lua (which wezterm would read first) moved away
$weztermSourceDir = Join-Path -Path $dotfilesDir -ChildPath "wezterm"
$weztermTargetDir = Join-Path -Path ([System.Environment]::GetFolderPath('UserProfile')) -ChildPath ".config\wezterm"

& "$weztermSourceDir\tools\copy_config.ps1" $weztermSourceDir $weztermTargetDir
if ($LASTEXITCODE -eq 0) { & "$weztermTargetDir\tools\migrate_old_layout.ps1"; Remove-DotsStamp $weztermTargetDir }

