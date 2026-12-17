; Installer of the Windows program, for Inno Setup 6:   iscc packaging\installer.iss
#define Version "0.1.5"

[Setup]
AppId={{6B0E5C1E-5B0C-4C39-9B6B-6D7C2B0B7A41}
AppName=PlaneHVEM
AppVersion={#Version}
AppPublisher=Francesco S. Liguori and Antonio Madeo
AppPublisherURL=https://github.com/francescoliguori/hvem-gnl-plane
LicenseFile=build\PlaneHVEM\licences\NOTICE.txt
DefaultDirName={autopf}\PlaneHVEM
DefaultGroupName=PlaneHVEM
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
Compression=lzma2/max
SolidCompression=yes
LZMAUseSeparateProcess=yes
LZMANumBlockThreads=8
OutputDir=build
OutputBaseFilename=PlaneHVEM-{#Version}-windows-setup
SetupIconFile=PlaneHVEM.ico
UninstallDisplayIcon={app}\PlaneHVEM.ico
DisableProgramGroupPage=yes
WizardStyle=modern

[Tasks]
Name: desktopicon; Description: "Create a desktop shortcut"

; the files of the version installed before
[InstallDelete]
Type: filesandordirs; Name: "{app}\bin"
Type: filesandordirs; Name: "{app}\lib"
Type: filesandordirs; Name: "{app}\licences"
Type: filesandordirs; Name: "{app}\share\julia"

[Files]
Source: "build\PlaneHVEM\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion overwritereadonly uninsremovereadonly

[Icons]
Name: "{autoprograms}\PlaneHVEM"; Filename: "{app}\bin\PlaneHVEM.exe"; Parameters: "--julia-args -t 4,1"; IconFilename: "{app}\PlaneHVEM.ico"; WorkingDir: "{userdocs}"
Name: "{autodesktop}\PlaneHVEM"; Filename: "{app}\bin\PlaneHVEM.exe"; Parameters: "--julia-args -t 4,1"; IconFilename: "{app}\PlaneHVEM.ico"; WorkingDir: "{userdocs}"; Tasks: desktopicon

[Run]
Filename: "{app}\bin\PlaneHVEM.exe"; Parameters: "--julia-args -t 4,1"; Description: "Open PlaneHVEM"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
Type: filesandordirs; Name: "{app}\share\julia"
Type: filesandordirs; Name: "{localappdata}\PlaneHVEM"
