param(
    [switch]$InstallApk
)
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
if (!(Test-Path $adb)) {
    Write-Error "adb.exe not found at $adb"
    exit 1
}
& $adb devices -l
& $adb reverse tcp:48722 tcp:48722
Write-Host "Configured ADB reverse tcp:48722 -> tcp:48722 for offline USB wired controller mode." -ForegroundColor Green
if ($InstallApk) {
    $apk = "$Root\releases\NexusGameBridge-release.apk"
    if (!(Test-Path $apk)) {
        Write-Error "Release APK not found at $apk"
        exit 1
    }
    & $adb install -r $apk
}
