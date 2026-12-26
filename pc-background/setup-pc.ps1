param(
    [switch]$ConfigureFirewall,
    [switch]$IncludePublicHotspot,
    [switch]$EnableAutostart,
    [switch]$DisableAutostart,
    [switch]$InstallApk,
    [switch]$StartNow
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot

function Get-RealPythonInfo {
    $pyCmd = Get-Command python -ErrorAction SilentlyContinue
    if (-not $pyCmd) { return $null }
    $realPy = (& $pyCmd.Source -c "import sys; print(sys.executable)" 2>$null).Trim()
    if (-not $realPy -or -not (Test-Path $realPy)) { return $null }
    $realPyw = Join-Path (Split-Path $realPy) "pythonw.exe"
    return @{
        Python = $realPy
        Pythonw = if (Test-Path $realPyw) { $realPyw } else { $null }
    }
}

Write-Host "=== NEXUS GAMEBRIDGE PC Setup Check (Zero-.exe Background Mode) ===" -ForegroundColor Cyan

# 1. Python check
$py = Get-RealPythonInfo
if (-not $py -or -not $py.Pythonw) {
    Write-Error "Python 3 with pythonw.exe is required. Install Python 3 from python.org."
    exit 1
}
Write-Host "[OK] Python  : $($py.Python)" -ForegroundColor Green
Write-Host "[OK] Pythonw : $($py.Pythonw)" -ForegroundColor Green

# 2. ViGEmBus driver check
$vigemOk = (& $py.Python -c "import sys; sys.path.insert(0, r'$PSScriptRoot'); from vigem_ctypes import probe_vigem_installed; print('1' if probe_vigem_installed() else '0')").Trim()
if ($vigemOk -eq "1") {
    Write-Host "[OK] ViGEmBus kernel virtual gamepad driver is installed and active." -ForegroundColor Green
} else {
    Write-Host "[MISSING] ViGEmBus driver is not installed." -ForegroundColor Yellow
    $drv = Join-Path $Root "drivers\vigembus\ViGEmBus_1.22.0_x64_x86_arm64.exe"
    if (Test-Path $drv) {
        Write-Host "Launching official signed ViGEmBus v1.22.0 installer (accept UAC prompt)..." -ForegroundColor Cyan
        Start-Process -FilePath $drv -Verb RunAs -Wait
    } else {
        Write-Warning "ViGEmBus installer not found at $drv"
    }
}

# 3. Network profile & Firewall check
$netProfiles = Get-NetConnectionProfile -ErrorAction SilentlyContinue
foreach ($np in $netProfiles) {
    $color = if ($np.NetworkCategory -eq "Public") { "Yellow" } else { "Green" }
    Write-Host "[NET] $($np.InterfaceAlias) '$($np.Name)' -> Category: $($np.NetworkCategory)" -ForegroundColor $color
}

$fwRuleName = "NEXUS GAMEBRIDGE Background UDP (48720-48721)"
$existingRule = Get-NetFirewallRule -DisplayName $fwRuleName -ErrorAction SilentlyContinue
if ($existingRule) {
    Write-Host "[OK] Firewall rule '$fwRuleName' is present." -ForegroundColor Green
} else {
    Write-Host "[INFO] Firewall rule '$fwRuleName' is not created yet." -ForegroundColor Yellow
}

if ($ConfigureFirewall) {
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $profiles = if ($IncludePublicHotspot) { "Private,Public" } else { "Private" }
    $ruleCmd = @"
New-NetFirewallRule -DisplayName '$fwRuleName' -Direction Inbound -Action Allow -Protocol UDP -LocalPort 48720,48721 -Profile $profiles -ErrorAction Stop | Out-Null
New-NetFirewallRule -DisplayName 'NEXUS GAMEBRIDGE Pythonw UDP' -Direction Inbound -Action Allow -Protocol UDP -Program '$($py.Pythonw)' -Profile $profiles -ErrorAction SilentlyContinue | Out-Null
"@
    if ($isAdmin) {
        Remove-NetFirewallRule -DisplayName $fwRuleName -ErrorAction SilentlyContinue
        Invoke-Expression $ruleCmd
        Write-Host "[OK] Added Windows Firewall inbound rule for UDP 48720,48721 ($profiles)." -ForegroundColor Green
    } else {
        Write-Host "Requesting UAC Administrator approval to add Windows Firewall rules ($profiles)..." -ForegroundColor Cyan
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($ruleCmd))
        Start-Process powershell.exe -Verb RunAs -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
        Write-Host "[OK] Firewall configuration step completed." -ForegroundColor Green
    }
}

# 4. Windows Startup autostart toggle (HKCU Run, zero admin, zero custom exe)
$runKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$runName = "NexusGameBridgeBackground"
$pywScript = Join-Path $PSScriptRoot "nexus_bg_host.pyw"
if ($EnableAutostart) {
    $cmdVal = "`"$($py.Pythonw)`" `"$pywScript`" --ensure"
    Set-ItemProperty -Path $runKey -Name $runName -Value $cmdVal
    Write-Host "[OK] Enabled silent background auto-start at Windows sign-in." -ForegroundColor Green
} elseif ($DisableAutostart) {
    Remove-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
    Write-Host "[OK] Removed background auto-start entry." -ForegroundColor Green
}

# 5. Optional ADB reverse & APK install
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
if (Test-Path $adb) {
    $devOut = & $adb devices
    Write-Host "[ADB] $adb" -ForegroundColor Cyan
    $devLines = $devOut | Select-String "\tdevice$"
    if ($devLines) {
        & $adb reverse tcp:48722 tcp:48722 | Out-Null
        Write-Host "[OK] Configured USB ADB reverse tcp:48722 -> tcp:48722." -ForegroundColor Green
        if ($InstallApk) {
            $apk = Join-Path $Root "releases\NexusGameBridge-release.apk"
            if (Test-Path $apk) {
                Write-Host "Installing $apk onto connected Android device..." -ForegroundColor Cyan
                & $adb install -r $apk
            }
        }
    } else {
        Write-Host "[ADB] No phone connected via USB Debugging right now." -ForegroundColor Gray
    }
} else {
    Write-Host "[ADB] adb.exe not found at $adb (Wi-Fi and USB Tethering still work)." -ForegroundColor Yellow
}

if ($StartNow) {
    & (Join-Path $PSScriptRoot "start-background.ps1")
}
