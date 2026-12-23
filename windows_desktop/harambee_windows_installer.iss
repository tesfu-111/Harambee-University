; Inno Setup Script for Harambee University Desktop (Flutter Windows Runner)
; Build first with: flutter build windows --release

#define MyAppName "Harambee University"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "Harambee University"
#define MyAppExeName "harambee_university_app.exe"

[Setup]
AppId={{8F9D4A1C-41F5-4D28-A7E2-9B44C1E6D201}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\HarambeeUniversity
DefaultGroupName={#MyAppName}
OutputBaseFilename=Harambee-University-Windows-Setup
Compression=lzma
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\flutter_app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
