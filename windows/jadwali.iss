#define AppExe "iraqi_school_timetable.exe"
#define Version "1.31.16"
[Setup]
AppId=iq.school.timetable
AppName=جدولي
AppVersion={#Version}
VersionInfoVersion={#Version}.112
VersionInfoProductName=Jadwali
DefaultDirName={localappdata}\Programs\Jadwali
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
DisableWelcomePage=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
OutputDir=installer-output
OutputBaseFilename=Jadwali-School-v{#Version}-Windows-x64-Setup
Compression=lzma2/fast
SolidCompression=yes

[Languages]
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "*.pdb,*.lib,*.exp,*.ilk"
Source: "..\README-WINDOWS-AR.txt"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\جدولي"; Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"
Name: "{userdesktop}\جدولي"; Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"

[Run]
Filename: "{app}\{#AppExe}"; Description: "تشغيل جدولي"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent
