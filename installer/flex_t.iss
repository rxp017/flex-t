#ifndef MyAppVersion
  #define MyAppVersion "0.4.0"
#endif

[Setup]
AppId={{8E7B3C2A-5F1D-4A9E-B6C3-F1E2D3A4B5C6}
AppName=Flex T.
AppVersion={#MyAppVersion}
AppPublisher=Flex T. contributors
DefaultDirName={localappdata}\Programs\Flex T
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
OutputDir=..\dist
OutputBaseFilename=FlexT-Setup-x64
SetupIconFile=..\app\windows\runner\resources\app_icon.ico
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=force
CloseApplicationsFilter=*.exe,*.dll
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Flex T."; Filename: "{app}\FlexT.exe"
Name: "{autodesktop}\Flex T."; Filename: "{app}\FlexT.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\FlexT.exe"; Description: "{cm:LaunchProgram,Flex T.}"; Flags: nowait postinstall skipifsilent

; User token index and settings in %APPDATA%\Flex T are intentionally preserved on uninstall.
