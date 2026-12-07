; NEXUS GAMEBRIDGE Windows Installer Script (Inno Setup 6)
#define MyAppName "NEXUS GAMEBRIDGE"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "NEXUS GAMEBRIDGE Contributors"
#define MyAppExeName "nexus-gamebridge.exe"
#define MyTesterExeName "nexus-controller-tester.exe"

[Setup]
AppId={{7A4B9C20-6F3D-4E1A-9B80-4E5847421000}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={localappdata}\Programs\NexusGameBridge
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
LicenseFile=..\LICENSE
OutputDir=..\releases
OutputBaseFilename=NexusGameBridge-Setup-{#MyAppVersion}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
UninstallDisplayIcon={app}\{#MyAppExeName}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional shortcuts:"
Name: "startup"; Description: "Launch minimized at Windows &startup"; GroupDescription: "Startup & Driver Options:"; Flags: unchecked
Name: "installvigem"; Description: "Install ViGEmBus v1.22.0 virtual gamepad driver (requires UAC admin confirmation)"; GroupDescription: "Startup & Driver Options:"

[Files]
Source: "..\windows\build\nexus-gamebridge.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\windows\build\nexus-controller-tester.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\drivers\vigembus\ViGEmBus_1.22.0_x64_x86_arm64.exe"; DestDir: "{app}\drivers\vigembus"; Flags: ignoreversion
Source: "..\drivers\vigembus\LICENSE"; DestDir: "{app}\drivers\vigembus"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}\documentation"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\CHANGELOG.md"; DestDir: "{app}\documentation"; Flags: ignoreversion
Source: "..\documentation\*"; DestDir: "{app}\documentation"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\NEXUS Controller Tester"; Filename: "{app}\{#MyTesterExeName}"
Name: "{group}\Install ViGEmBus Driver"; Filename: "{app}\drivers\vigembus\ViGEmBus_1.22.0_x64_x86_arm64.exe"
Name: "{group}\Uninstall {#MyAppName}"; Filename: "{uninstallexe}"
Name: "{userdesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "NexusGameBridge"; ValueData: """{app}\{#MyAppExeName}"" --minimized"; Flags: uninsdeletevalue; Tasks: startup

[Run]
Filename: "{app}\drivers\vigembus\ViGEmBus_1.22.0_x64_x86_arm64.exe"; StatusMsg: "Launching ViGEmBus driver installer (requires user consent)..."; Flags: shellexec waituntilterminated skipifsilent; Tasks: installvigem
Filename: "{app}\{#MyAppExeName}"; Description: "Launch {#MyAppName}"; Flags: nowait postinstall skipifsilent
