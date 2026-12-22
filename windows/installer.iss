; Installs yfme for one person, without asking for administrator rights.
#ifndef Src
  #define Src "..\build\windows\x64\runner\Release"
#endif
#ifndef Out
  #define Out ".."
#endif
#ifndef Version
  #define Version "1.0.0"
#endif

[Setup]
AppId={{7B0B1D7C-6B1E-4C55-9A3C-5F0C5B1E9F41}
AppName=yfme
AppVersion={#Version}
AppPublisher=qa-p1
AppPublisherURL=https://github.com/qa-p1/yfme
VersionInfoVersion={#Version}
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
ChangesAssociations=yes
; Closing the window only puts yfme away, so a newer one would never get to its files.
CloseApplications=force
RestartApplications=no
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

[UninstallDelete]
; What the pages of the web view left.
Type: filesandordirs; Name: "{app}\yfme.exe.WebView2"

; Taken away in RemoveEntries, together with what yfme writes itself.
[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "yfme"; ValueData: """{app}\yfme.exe"" --hidden"; Tasks: start
Root: HKCU; Subkey: "Software\Classes\*\shell\yfme"; ValueType: string; ValueData: "Send to yfme"; Tasks: rightclick
Root: HKCU; Subkey: "Software\Classes\*\shell\yfme"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\yfme.exe"; Tasks: rightclick
Root: HKCU; Subkey: "Software\Classes\*\shell\yfme\command"; ValueType: string; ValueData: """{app}\bin\yfme.exe"" send ""%1"""; Tasks: rightclick
Root: HKCU; Subkey: "Software\Classes\Directory\shell\yfme"; ValueType: string; ValueData: "Send to yfme"; Tasks: rightclick
Root: HKCU; Subkey: "Software\Classes\Directory\shell\yfme"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\yfme.exe"; Tasks: rightclick
Root: HKCU; Subkey: "Software\Classes\Directory\shell\yfme\command"; ValueType: string; ValueData: """{app}\bin\yfme.exe"" send ""%1"""; Tasks: rightclick
Root: HKCU; Subkey: "Software\Classes\yfme"; ValueType: string; ValueData: "URL:yfme"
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

// What yfme wrote into Windows itself, when somebody switched it on in More and not here. An entry that starts another copy of
// yfme, one that was only unpacked, stays.
function Ours(Key, Name: string): Boolean;
var
  Value: string;
begin
  Result := RegQueryStringValue(HKCU, Key, Name, Value)
    and (Pos(Lowercase(ExpandConstant('{app}\')), Lowercase(Value)) > 0);
end;

procedure RemoveEntries();
var
  Run: string;
begin
  Run := 'Software\Microsoft\Windows\CurrentVersion\';
  if Ours(Run + 'Run', 'yfme') then
  begin
    RegDeleteValue(HKCU, Run + 'Run', 'yfme');
    RegDeleteValue(HKCU, Run + 'Explorer\StartupApproved\Run', 'yfme');
  end;
  if Ours('Software\Classes\*\shell\yfme\command', '') then
    RegDeleteKeyIncludingSubkeys(HKCU, 'Software\Classes\*\shell\yfme');
  if Ours('Software\Classes\Directory\shell\yfme\command', '') then
    RegDeleteKeyIncludingSubkeys(HKCU, 'Software\Classes\Directory\shell\yfme');
  if Ours('Software\Classes\yfme\shell\open\command', '') then
    RegDeleteKeyIncludingSubkeys(HKCU, 'Software\Classes\yfme');
end;

procedure CurUninstallStepChanged(Step: TUninstallStep);
var
  Data: string;
  Code: Integer;
begin
  if Step = usUninstall then
  begin
    // It may be there without a window. Whatever is in the chat is already written.
    Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM yfme.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
    RemovePath();
    RemoveEntries();
  end;
  if Step = usPostUninstall then
  begin
    // The same folder as in lib/app/boot.dart.
    Data := ExpandConstant('{userappdata}\yfme');
    if DirExists(Data) and not UninstallSilent then
      if MsgBox('Also remove everything in your chat from this computer? Your other devices keep it.' + #13#10 + Data,
        mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
        DelTree(Data, True, True, True);
  end;
end;
