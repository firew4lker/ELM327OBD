; Inno Setup script for the ELM327 OBD Windows installer.
; Built by tool\windows\build_windows.ps1, which passes:
;   /DAppVersion=0.10.0  /DSourceDir=<Release folder>  /DOutputDir=<dist>  /DIconFile=<app_icon.ico>

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppId={{97022D5C-E304-4F32-AEDF-F0729461E9A6}
AppName=ELM327 OBD
AppVersion={#AppVersion}
AppVerName=ELM327 OBD {#AppVersion}
DefaultDirName={autopf}\ELM327 OBD
DefaultGroupName=ELM327 OBD
DisableProgramGroupPage=yes
; Per-user install by default (no admin prompt); can switch to all users.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=elm327obd-{#AppVersion}-windows-x64-setup
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\elm327obd.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\ELM327 OBD"; Filename: "{app}\elm327obd.exe"
Name: "{autodesktop}\ELM327 OBD"; Filename: "{app}\elm327obd.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\elm327obd.exe"; Description: "{cm:LaunchProgram,ELM327 OBD}"; Flags: nowait postinstall skipifsilent
