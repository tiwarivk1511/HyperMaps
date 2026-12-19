# PowerShell script to build HyperMaps Windows Release and generate WiX .msi Installer Package

$ErrorActionPreference = "Stop"

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host " Building HyperMaps Windows MSI Package" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan

# Step 1: Ensure Flutter release build is compiled
Write-Host "`n[1/4] Checking/Building Flutter Windows Release..." -ForegroundColor Yellow
$releaseExe = Join-Path $PSScriptRoot "..\build\windows\x64\runner\Release\hyper_maps.exe"
if (-not (Test-Path $releaseExe)) {
    Write-Host "Running flutter build windows --release..." -ForegroundColor Yellow
    flutter build windows --release
} else {
    Write-Host "Found existing Windows release build." -ForegroundColor Green
}

# Step 2: Ensure WiX Toolset is present
Write-Host "`n[2/4] Ensuring WiX Toolset binaries..." -ForegroundColor Yellow
$setupWixScript = Join-Path $PSScriptRoot "setup_wix.ps1"
& powershell -ExecutionPolicy Bypass -File "$setupWixScript"

$wixDir = Join-Path $PSScriptRoot "wix"
$heat = Join-Path $wixDir "heat.exe"
$candle = Join-Path $wixDir "candle.exe"
$light = Join-Path $wixDir "light.exe"

# Step 3: Harvest App Release Files using heat.exe
Write-Host "`n[3/4] Harvesting application release files into WiX components..." -ForegroundColor Yellow
$releaseDir = Resolve-Path (Join-Path $PSScriptRoot "..\build\windows\x64\runner\Release")
$appFilesWxs = Join-Path $PSScriptRoot "app_files.wxs"

& "$heat" dir "$releaseDir" -cg AppFilesGroup -dr INSTALLFOLDER -scom -sreg -sfrag -srd -gg -out "$appFilesWxs"

# Step 4: Compile (.wxs -> .wixobj) and Link (.wixobj -> .msi)
Write-Host "`n[4/4] Compiling and linking Windows MSI Installer..." -ForegroundColor Yellow
$mainWxs = Join-Path $PSScriptRoot "hyper_maps.wxs"
$hyperObj = Join-Path $PSScriptRoot "hyper_maps.wixobj"
$appFilesObj = Join-Path $PSScriptRoot "app_files.wixobj"

$distDir = Join-Path $PSScriptRoot "..\dist"
if (-not (Test-Path $distDir)) {
    New-Item -ItemType Directory -Path $distDir | Out-Null
}
$msiPath = Join-Path $distDir "HyperMaps-v1.0.0.msi"
$outDirArg = "$PSScriptRoot\\"

& "$candle" -arch x64 -out "$outDirArg" "$mainWxs" "$appFilesWxs"
& "$light" -b "$releaseDir" -out "$msiPath" "$hyperObj" "$appFilesObj"

if ($LASTEXITCODE -eq 0 -and (Test-Path $msiPath)) {
    Write-Host "`n==========================================" -ForegroundColor Green
    Write-Host " SUCCESS! MSI Package generated in dist directory" -ForegroundColor Green
    Get-Item $msiPath | Select-Object Name, Length, LastWriteTime | Format-Table -AutoSize
    Write-Host "==========================================" -ForegroundColor Green
} else {
    Write-Host "MSI Package compilation failed." -ForegroundColor Red
    exit 1
}
