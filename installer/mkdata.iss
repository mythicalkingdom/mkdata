; Inno Setup 6 or 7 script for mkdata.
; Build it with `make installer` on Linux (cross compiler and wine, see installer/README.md).

#ifndef MyVersion
  #define MyVersion "0.0.0"
#endif
#define MyName "mkdata"
#define MyExe "mkdata.exe"

#if !FileExists(SourcePath + "..\build\" + MyExe)
  #error "..\build\mkdata.exe is missing: build the 64 bit exe first (make win)."
#endif
#if !FileExists(SourcePath + "..\build\win64-dlls\libpq.dll")
  #error "..\build\win64-dlls is missing: run tools/get-win64-dlls.sh first."
#endif

[Setup]
; the id marks this program for upgrades and the uninstaller: never change it
AppId={{DE098F84-0393-499C-AA24-DA18F127D057}
AppName={#MyName}
AppVersion={#MyVersion}
AppVerName={#MyName} {#MyVersion}
AppPublisher=mythicalkingdom
AppPublisherURL=https://github.com/mythicalkingdom/mkdata
AppSupportURL=https://github.com/mythicalkingdom/mkdata/issues
AppUpdatesURL=https://github.com/mythicalkingdom/mkdata/releases
DefaultDirName={autopf}\{#MyName}
DefaultGroupName={#MyName}
DisableProgramGroupPage=yes
LicenseFile=..\LICENSE
OutputDir=Output
OutputBaseFilename=mkdata-{#MyVersion}-setup
SetupIconFile=..\gui\mkdata.ico
UninstallDisplayIcon={app}\{#MyExe}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; a per user install by default (no administrator needed); the dialog lets the user choose all users
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ChangesAssociations=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; Flags: unchecked
Name: "sqliteassoc"; Description: "Offer {#MyName} under Open with for &SQLite files (.sqlite, .sqlite3, .db)"; Flags: unchecked

[Files]
Source: "..\build\{#MyExe}"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\build\win64-dlls\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyName}"; Filename: "{app}\{#MyExe}"
Name: "{autodesktop}\{#MyName}"; Filename: "{app}\{#MyExe}"; Tasks: desktopicon

; an extra way to open the files (listed under Open with), not the default program
[Registry]
Root: HKA; Subkey: "Software\Classes\Applications\{#MyExe}\shell\open\command"; ValueType: string; ValueData: """{app}\{#MyExe}"" ""%1"""; Tasks: sqliteassoc; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\.sqlite\OpenWithList\{#MyExe}"; ValueType: none; Tasks: sqliteassoc; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\.sqlite3\OpenWithList\{#MyExe}"; ValueType: none; Tasks: sqliteassoc; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\.db\OpenWithList\{#MyExe}"; ValueType: none; Tasks: sqliteassoc; Flags: uninsdeletekey

[Run]
Filename: "{app}\{#MyExe}"; Description: "Start {#MyName}"; Flags: nowait postinstall skipifsilent
