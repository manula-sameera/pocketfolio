; Makes the Windows installer, which also installs updates. See docs/releases.md.
; iscc /DAppVersion=0.1.2 pocketfolio.iss

[Setup]
; Never change this value. It ties an update to the installed app.
AppId={{E804A59C-BCB6-4CC3-8A9A-C63133346C5C}
AppName=PocketFolio
AppVersion={#AppVersion}
AppPublisher=PocketFolio
AppPublisherURL=https://github.com/manula-sameera/pocketfolio
VersionInfoVersion={#AppVersion}
; Installs for the current user, so updates need no administrator.
PrivilegesRequired=lowest
DefaultDirName={autopf}\PocketFolio
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\pocketfolio.exe
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
; Closes the app if it is still open. The [Run] section opens it again.
CloseApplications=force
RestartApplications=no
OutputDir=..\..\build\windows\installer
OutputBaseFilename=PocketFolio-{#AppVersion}-windows-x64-setup

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\PocketFolio"; Filename: "{app}\pocketfolio.exe"
Name: "{autodesktop}\PocketFolio"; Filename: "{app}\pocketfolio.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\pocketfolio.exe"; Description: "{cm:LaunchProgram,PocketFolio}"; Flags: nowait postinstall
