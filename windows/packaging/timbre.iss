; Inno Setup 6 installer script for Timbre (Windows x64)
; Build from CI or locally via:
;   ISCC.exe /DMyAppVersion=1.0.0 /DMyVersionInfo=1.0.0.0 ^
;     /DBuildDir=..\..\build\windows\x64\runner\Release ^
;     /DOutputDir=..\..\dist ^
;     /DOutputBaseFilename=timbre-v1.0.0-windows-x64-setup ^
;     windows\packaging\timbre.iss

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#ifndef MyVersionInfo
  #define MyVersionInfo "1.0.0.0"
#endif
#ifndef BuildDir
  #define BuildDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\dist"
#endif
#ifndef OutputBaseFilename
  #define OutputBaseFilename "timbre-v" + MyAppVersion + "-windows-x64-setup"
#endif

[Setup]
AppId={{8F6E2A1B-4C7D-4E9A-9B2F-1D3E5C7A9F10}
AppName=Timbre
AppVersion={#MyAppVersion}
AppVerName=Timbre {#MyAppVersion}
AppPublisher=Ming
AppPublisherURL=https://github.com/ximmmi/timbre
AppSupportURL=https://github.com/ximmmi/timbre/issues
AppUpdatesURL=https://github.com/ximmmi/timbre/releases
DefaultDirName={autopf}\Timbre
DefaultGroupName=Timbre
AllowNoIcons=yes
DisableProgramGroupPage=yes
LicenseFile=..\..\LICENSE
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseFilename}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayName=Timbre
UninstallDisplayIcon={app}\timbre.exe
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
CloseApplicationsFilter=*.exe,*.dll
RestartApplications=yes
VersionInfoVersion={#MyVersionInfo}
VersionInfoTextVersion={#MyAppVersion}
VersionInfoCompany=Ming
VersionInfoDescription=Timbre Installer
VersionInfoProductName=Timbre
VersionInfoProductVersion={#MyVersionInfo}
VersionInfoProductTextVersion={#MyAppVersion}

[Languages]
#ifdef HasChineseIsl
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"
#endif
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Timbre"; Filename: "{app}\timbre.exe"
Name: "{autodesktop}\Timbre"; Filename: "{app}\timbre.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\timbre.exe"; Description: "{cm:LaunchProgram,Timbre}"; Flags: nowait postinstall skipifsilent
