# PowerShell script to build HyperMaps Windows Release and generate Inno Setup Installer

$ErrorActionPreference = "Stop"

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host " 🗺️  Building HyperMaps Windows Desktop..." -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan

# Step 1: Flutter Build Windows Release
Write-Host "`n[1/3] Running flutter build windows --release..." -ForegroundColor Yellow
flutter build windows --release
if ($LASTEXITCODE -ne 0) {
    Write-Error "Flutter Windows build failed!"
    exit $LASTEXITCODE
}

# Step 2: Locate Inno Setup Compiler (ISCC.exe)
Write-Host "`n[2/3] Locating Inno Setup Compiler (ISCC.exe)..." -ForegroundColor Yellow
$isccPaths = @(
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
    "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
    "C:\Program Files\Inno Setup 6\ISCC.exe"
)

$iscc = $null
foreach ($path in $isccPaths) {
    if (Test-Path $path) {
        $iscc = $path
        break
    }
}

if (-not $iscc) {
    $cmdIscc = Get-Command iscc -ErrorAction SilentlyContinue
    if ($cmdIscc) {
        $iscc = $cmdIscc.Path
    }
}

if (-not $iscc) {
    Write-Error "ISCC.exe not found! Please install Inno Setup 6."
    exit 1
}

Write-Host "Found ISCC compiler at: $iscc" -ForegroundColor Green

# Step 3: Compile Inno Setup Installer
Write-Host "`n[3/3] Generating Windows Installer Setup Executable..." -ForegroundColor Yellow
$scriptPath = Join-Path $PSScriptRoot "inno_setup.iss"
& "$iscc" "$scriptPath"

if ($LASTEXITCODE -eq 0) {
    Write-Host "`n==========================================" -ForegroundColor Green
    Write-Host " SUCCESS! Installer generated in 'dist/' folder:" -ForegroundColor Green
    Get-ChildItem -Path (Join-Path $PSScriptRoot "..\dist") | Select-Object Name, Length, LastWriteTime | Format-Table -AutoSize
    Write-Host "==========================================" -ForegroundColor Green
} else {
    Write-Error "Installer compilation failed."
    exit $LASTEXITCODE
}
