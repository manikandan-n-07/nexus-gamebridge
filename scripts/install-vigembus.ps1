$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Installer = Join-Path $Root "drivers\vigembus\ViGEmBus_1.22.0_x64_x86_arm64.exe"
if (!(Test-Path $Installer)) {
    Write-Error "ViGEmBus offline installer not found at $Installer"
    exit 1
}
Write-Host "Launching ViGEmBus v1.22.0 installer (Windows UAC confirmation required)..." -ForegroundColor Cyan
Start-Process -FilePath $Installer -Verb RunAs -Wait
Write-Host "Checking ViGEmBus PnP status..." -ForegroundColor Cyan
Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match "ViGEm|Xbox 360" } | Format-Table Status, FriendlyName
