[Setup]
AppId={{32B6A658-113E-410A-9B9E-8D881AECAEFD}
AppName=QrOpen
AppVersion=1.2.0-preview.2
AppPublisher=Bafioo
AppPublisherURL=https://github.com/Bafioo/QrOpen
DefaultDirName={localappdata}\Programs\QrOpen
DefaultGroupName=QrOpen
DisableWelcomePage=no
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
SetupIconFile=..\..\images\file-folder.ico
UninstallDisplayIcon={app}\bin\QrOpen.exe
OutputBaseFilename=QrOpen-Setup-x64
Compression=lzma2
SolidCompression=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"; Flags: unchecked

[Files]
Source: "..\build\installer-payload\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\QrOpen"; Filename: "{app}\bin\QrOpen.exe"; WorkingDir: "{app}"; IconFilename: "{app}\bin\QrOpen.exe"
Name: "{autodesktop}\QrOpen"; Filename: "{app}\bin\QrOpen.exe"; WorkingDir: "{app}"; IconFilename: "{app}\bin\QrOpen.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\bin\QrOpen.exe"; Description: "Launch QrOpen"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent
