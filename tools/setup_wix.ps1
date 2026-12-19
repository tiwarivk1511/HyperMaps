# Downloads standalone WiX v3 binaries for generating Windows .msi packages without admin rights

$ErrorActionPreference = "Stop"
$wixDir = Join-Path $PSScriptRoot "wix"

if (-not (Test-Path $wixDir)) {
    New-Item -ItemType Directory -Path $wixDir | Out-Null
}

$candle = Join-Path $wixDir "candle.exe"

if (-not (Test-Path $candle)) {
    Write-Host "Downloading WiX Toolset standalone binaries..." -ForegroundColor Yellow
    $zipPath = Join-Path $PSScriptRoot "wix.zip"
    $url = "https://github.com/wixtoolset/wix3/releases/download/wix3112rtm/wix311-binaries.zip"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri $url -OutFile $zipPath
    Write-Host "Extracting WiX Toolset..." -ForegroundColor Yellow
    Expand-Archive -Path $zipPath -DestinationPath $wixDir -Force
    Remove-Item $zipPath -Force
    Write-Host "WiX Toolset ready at: $wixDir" -ForegroundColor Green
} else {
    Write-Host "WiX Toolset is already present at: $wixDir" -ForegroundColor Green
}
