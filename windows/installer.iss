; Installs yfme for one person, without asking for administrator rights.
#ifndef Src
  #define Src "..\build\windows\x64\runner\Release"
#endif
#ifndef Out
  #define Out ".."
#endif

[Setup]
AppId={{7B0B1D7C-6B1E-4C55-9A3C-5F0C5B1E9F41}
AppName=yfme
AppVersion=1.0.0
AppPublisher=qa-p1
AppPublisherURL=https://github.com/qa-p1/yfme
DefaultDirName={autopf}\yfme
DefaultGroupName=yfme
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#Out}
OutputBaseFilename=yfme-windows-setup
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\yfme.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ChangesEnvironment=yes
MinVersion=10.0.19045
LicenseFile=..\LICENSE

[Tasks]
Name: desktop; Description: "Put yfme on the desktop"; Flags: unchecked
Name: start; Description: "Start yfme with Windows"
Name: rightclick; Description: "Add ""Send to yfme"" to the right-click menu"
Name: path; Description: "Make ""yfme"" work in a terminal"

[Files]
Source: "{#Src}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\yfme"; Filename: "{app}\yfme.exe"
Name: "{autodesktop}\yfme"; Filename: "{app}\yfme.exe"; Tasks: desktop

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "yfme"; ValueData: """{app}\yfme.exe"" --hidden"; Tasks: start; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\*\shell\yfme"; ValueType: string; ValueData: "Send to yfme"; Tasks: rightclick; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\*\shell\yfme"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\yfme.exe"; Tasks: rightclick
Root: HKCU; Subkey: "Software\Classes\*\shell\yfme\command"; ValueType: string; ValueData: """{app}\bin\yfme.exe"" send ""%1"""; Tasks: rightclick
Root: HKCU; Subkey: "Software\Classes\Directory\shell\yfme"; ValueType: string; ValueData: "Send to yfme"; Tasks: rightclick; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Directory\shell\yfme"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\yfme.exe"; Tasks: rightclick
Root: HKCU; Subkey: "Software\Classes\Directory\shell\yfme\command"; ValueType: string; ValueData: """{app}\bin\yfme.exe"" send ""%1"""; Tasks: rightclick
Root: HKCU; Subkey: "Software\Classes\yfme"; ValueType: string; ValueData: "URL:yfme"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\yfme"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\yfme\shell\open\command"; ValueType: string; ValueData: """{app}\yfme.exe"" ""%1"""
Root: HKCU; Subkey: "Environment"; ValueType: expandsz; ValueName: "Path"; ValueData: "{olddata};{app}\bin"; Tasks: path; Check: NeedsPath

[Run]
Filename: "{app}\yfme.exe"; Description: "Open yfme"; Flags: nowait postinstall skipifsilent

[Code]
function NeedsPath(): Boolean;
var
  Old: string;
begin
  if not RegQueryStringValue(HKCU, 'Environment', 'Path', Old) then
    Old := '';
  Result := Pos(';' + Lowercase(ExpandConstant('{app}\bin')) + ';', ';' + Lowercase(Old) + ';') = 0;
end;

procedure RemovePath();
var
  Old, Dir: string;
  At: Integer;
begin
  if not RegQueryStringValue(HKCU, 'Environment', 'Path', Old) then
    exit;
  Dir := ';' + Lowercase(ExpandConstant('{app}\bin'));
  At := Pos(Dir, Lowercase(Old));
  if At > 0 then
  begin
    Delete(Old, At, Length(Dir));
    RegWriteExpandStringValue(HKCU, 'Environment', 'Path', Old);
  end;
end;

procedure CurUninstallStepChanged(Step: TUninstallStep);
var
  Data: string;
begin
  if Step = usUninstall then
    RemovePath();
  if Step = usPostUninstall then
  begin
    Data := ExpandConstant('{userappdata}\io.github.qap1\yfme');
    if DirExists(Data) and not UninstallSilent then
      if MsgBox('Also remove everything in your chat from this computer? Your other devices keep it.' + #13#10 + Data,
        mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
        DelTree(Data, True, True, True);
  end;
end;
