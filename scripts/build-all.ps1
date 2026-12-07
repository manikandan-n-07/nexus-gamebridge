$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot

$env:Path = "$env:USERPROFILE\.cargo\bin;$env:LOCALAPPDATA\Programs\WinLibs\mingw64\bin;$env:Path"
$env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"

Write-Host "=== [1/6] Building native-cpp Win32/ViGEm/Bluetooth C++ library ===" -ForegroundColor Cyan
cmake -S "$Root\native-cpp" -B "$Root\native-cpp\build" -G "MinGW Makefiles" -DCMAKE_CXX_COMPILER=g++
cmake --build "$Root\native-cpp\build"

Write-Host "=== [2/6] Configuring Cargo cross-linkers & building core-rust ===" -ForegroundColor Cyan
$NativeBuild = ($Root + "\native-cpp\build") -replace '\\','/'
$NdkBin = ($env:LOCALAPPDATA + "\Android\Sdk\ndk\28.2.13676358\toolchains\llvm\prebuilt\windows-x86_64\bin") -replace '\\','/'
$env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_RUSTFLAGS = "-L native=$NativeBuild"
$env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER = "$NdkBin/aarch64-linux-android26-clang.cmd"
$env:CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER = "$NdkBin/armv7a-linux-androideabi26-clang.cmd"
$env:CARGO_TARGET_X86_64_LINUX_ANDROID_LINKER = "$NdkBin/x86_64-linux-android26-clang.cmd"

Push-Location "$Root\core-rust"
cargo build --release -p nexus-engine
cargo test --no-run --workspace

Write-Host "=== [3/6] Cross-compiling Rust JNI libraries for Android (arm64-v8a, armeabi-v7a, x86_64) ===" -ForegroundColor Cyan
cargo build --release -p nexus-android-jni --target aarch64-linux-android
cargo build --release -p nexus-android-jni --target armv7-linux-androideabi
cargo build --release -p nexus-android-jni --target x86_64-linux-android
Pop-Location

$JniDir = "$Root\android\app\src\main\jniLibs"
New-Item -ItemType Directory -Force -Path "$JniDir\arm64-v8a","$JniDir\armeabi-v7a","$JniDir\x86_64" | Out-Null
Copy-Item "$Root\core-rust\target\aarch64-linux-android\release\libnexus_android_jni.so" "$JniDir\arm64-v8a\libnexus_android_jni.so" -Force
Copy-Item "$Root\core-rust\target\armv7-linux-androideabi\release\libnexus_android_jni.so" "$JniDir\armeabi-v7a\libnexus_android_jni.so" -Force
Copy-Item "$Root\core-rust\target\x86_64-linux-android\release\libnexus_android_jni.so" "$JniDir\x86_64\libnexus_android_jni.so" -Force

Write-Host "=== [4/6] Building Windows Desktop App & Controller Tester ===" -ForegroundColor Cyan
cmake -S "$Root\windows" -B "$Root\windows\build" -G "MinGW Makefiles" -DCMAKE_CXX_COMPILER=g++ -DCMAKE_RC_COMPILER=windres
cmake --build "$Root\windows\build"

Write-Host "=== [5/6] Building Android Unit Tests, Debug APK & Release APK ===" -ForegroundColor Cyan
Push-Location "$Root\android"
.\gradlew.bat testDebugUnitTest assembleDebug assembleRelease --no-daemon
Pop-Location

Write-Host "=== [6/6] Packaging Releases & Windows Installer ===" -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path "$Root\releases\offline-bundle\drivers\vigembus" | Out-Null
Copy-Item "$Root\windows\build\nexus-gamebridge.exe" "$Root\releases\nexus-gamebridge.exe" -Force
Copy-Item "$Root\windows\build\nexus-controller-tester.exe" "$Root\releases\nexus-controller-tester.exe" -Force
Copy-Item "$Root\android\app\build\outputs\apk\debug\app-debug.apk" "$Root\releases\NexusGameBridge-debug.apk" -Force
Copy-Item "$Root\android\app\build\outputs\apk\release\app-release.apk" "$Root\releases\NexusGameBridge-release.apk" -Force
Copy-Item "$Root\drivers\vigembus\*" "$Root\releases\offline-bundle\drivers\vigembus\" -Force
Copy-Item "$Root\releases\nexus-gamebridge.exe" "$Root\releases\offline-bundle\" -Force
Copy-Item "$Root\releases\nexus-controller-tester.exe" "$Root\releases\offline-bundle\" -Force
Copy-Item "$Root\releases\NexusGameBridge-release.apk" "$Root\releases\offline-bundle\" -Force

$iscc = "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
if (Test-Path $iscc) {
    & $iscc "$Root\installer\nexus-gamebridge.iss"
}

Compress-Archive -Path "$Root\releases\offline-bundle\*" -DestinationPath "$Root\releases\NexusGameBridge-Offline-Portable-1.0.0.zip" -Force
Get-ChildItem "$Root\releases" -File | Format-Table Name, Length
