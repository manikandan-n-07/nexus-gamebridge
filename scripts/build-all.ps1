$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot

$env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"

Write-Host "=== [1/3] Running Flutter analyze, unit tests, and widget tests ===" -ForegroundColor Cyan
Push-Location "$Root\flutter_app"
flutter analyze
flutter test

Write-Host "=== [2/3] Building Flutter Release APK (zero C/C++/Rust) ===" -ForegroundColor Cyan
flutter build apk --release
Pop-Location

Write-Host "=== [3/3] Packaging Releases & Running PC Background Host Tests ===" -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path "$Root\releases" | Out-Null
Copy-Item "$Root\flutter_app\build\app\outputs\flutter-apk\app-release.apk" "$Root\releases\NexusGameBridge-release.apk" -Force

python "$Root\pc-background\test_bg_host.py"
python "$Root\tests\protocol_cross_verify.py"

Get-ChildItem "$Root\releases" -File | Format-Table Name, Length
