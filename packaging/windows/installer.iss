; Inno Setup 6 script: per-user installer (no UAC prompt) for an app built by CI.
; See references/windows-packaging.md.
;
; CI (GitHub's windows-2022/2025 images ship Inno Setup 6):
;   & "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" `
;     /DAppVersion=1.2.0-beta.1 /DAppNumVersion=1.2.0.1 `
;     "/DSourceDir=$PWD\build\windows\x64\runner\Release" "/DOutputDir=$PWD\dist" `
;     /DOutputName=MyApp-1.2.0-beta.1-windows-x64-setup packaging\windows\installer.iss
;
; AppVersion: shown to users (full semver). AppNumVersion: numeric a.b.c.d for the
; file version resource, each field <= 65535: X.Y.Z.slot, slot = pre-release
; number, 99 for stable (references/versions.md).


#define AppName "Viewmux"
#define AppPublisher "Anis Abdellatif"
#define AppExe "viewmux.exe"
#define AppURL "https://github.com/AnisAbdellatif/Viewmux"

#ifndef AppVersion
  #error Pass /DAppVersion=<semver>
#endif
#ifndef AppNumVersion
  #error Pass /DAppNumVersion=<a.b.c.d>
#endif
#ifndef SourceDir
  #error Pass /DSourceDir=<folder with the built app>
#endif
#ifndef OutputDir
  #define OutputDir "dist"
#endif
#ifndef OutputName
  #define OutputName AppName + "-" + AppVersion + "-setup"
#endif

[Setup]

; this installer recognise an existing install (uninstall key "<AppId>_is1").
; The leading "{{" escapes the brace.
AppId={{22028D15-561E-47AC-A450-18E7AAE6C906}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}
VersionInfoVersion={#AppNumVersion}
; Per-user install into %LOCALAPPDATA%\Programs: no admin prompt, and the app's
; own updater can replace its files later without elevation.
PrivilegesRequired=lowest
DefaultDirName={autopf}\{#AppName}
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename={#OutputName}
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
; A running copy is closed before files are replaced; the [Run] entry below
; relaunches it, so don't let Restart Manager start a second one.
CloseApplications=yes
RestartApplications=no

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

; Never add [InstallDelete] "{app}\*": the user may have picked a folder that
; holds other files. Delete stale files by name if a release needs it.

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
; Interactive install: "Launch" checkbox on the last page.
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#StringChange(AppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
; Silent install (an auto-update run with /SILENT): start the app again.
; Also fires for /VERYSILENT (winget); drop it if that matters.
Filename: "{app}\{#AppExe}"; Flags: nowait; Check: WizardSilent
