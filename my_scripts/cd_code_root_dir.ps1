$codeRootDir = $env:code_root_dir
$path1 = Join-Path $codeRootDir "dev"
$path2 = Join-Path $HOME "dev"
$path3 = "C:/dev"

function IsValidPath($path) {
    return (Test-Path $path -PathType Container)
}

if ($args.Count -gt 0) {
    if (IsValidPath "$path1") {
        lf -remote "send cd '$(($path1 -replace '\\', '/'))'"
    } elseif (IsValidPath "$path2") {
        lf -remote "send cd '$(($path2 -replace '\\', '/'))'"
    } elseif (IsValidPath "$path3") {
        lf -remote "send cd '$(($path3 -replace '\\', '/'))'"
    } else {
        Write-Host "No valid path found for dev."
    }
} else {
    if (IsValidPath "$path1") {
        ya emit-to 0 cd "$path1"
    } elseif (IsValidPath "$path2") {
        ya emit-to 0 cd "$path2"
    } elseif (IsValidPath "$path3") {
        ya emit-to 0 cd "$path3"
    } else {
        Write-Host "No valid path found for dev."
    }
}

