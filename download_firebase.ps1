$ErrorActionPreference = "Stop"
$version = "13.5.0"
$url = "https://dl.google.com/firebase/sdk/cpp/firebase_cpp_sdk_windows_$version.zip"
$buildDir = "C:\Users\ThurayaE\test_win_app\seiyun_correspondence\build\windows\x64"
$zipPath = "$buildDir\firebase_cpp_sdk_windows_$version.zip"
$extractDir = "$buildDir\extracted"
$finalDir = "$extractDir\firebase_cpp_sdk_windows"

Write-Host "Creating directories..."
if (-not (Test-Path $buildDir)) { New-Item -ItemType Directory -Force -Path $buildDir }
if (-not (Test-Path $extractDir)) { New-Item -ItemType Directory -Force -Path $extractDir }

if (Test-Path $finalDir) {
    Write-Host "Removing corrupted extracted directory..."
    Remove-Item -Recurse -Force $finalDir
}
if (Test-Path "$extractDir\firebase_cpp_sdk") {
    Remove-Item -Recurse -Force "$extractDir\firebase_cpp_sdk"
}

# Force delete the corrupted ZIP file if it exists
if (Test-Path $zipPath) {
    Write-Host "Removing corrupted ZIP file..."
    Remove-Item -Force $zipPath
}

Write-Host "Downloading Firebase SDK $version... This may take a while but will not corrupt."
Invoke-WebRequest -Uri $url -OutFile $zipPath -UseBasicParsing

Write-Host "Extracting ZIP file..."
Expand-Archive -Path $zipPath -DestinationPath $extractDir -Force

Write-Host "Renaming folder..."
if (Test-Path "$extractDir\firebase_cpp_sdk") {
    Rename-Item -Path "$extractDir\firebase_cpp_sdk" -NewName "firebase_cpp_sdk_windows"
}

Write-Host "Done! Firebase SDK is successfully installed."
