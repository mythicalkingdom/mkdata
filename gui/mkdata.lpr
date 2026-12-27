program mkdata;
{$mode objfpc}{$H+}
{ mkdata - looking at and changing the data in databases (Lazarus / LCL), with the look of mkwrite and mkcalc.
  mkdata [file.sqlite]
  mkdata --selftest [--shot file.png]  checks the window (headless: xvfb-run). }
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, SysUtils, uTheme, uDataMain, uSelfTest, uVersion;

{$R *.res}

var
  MainForm: TDataMain;
  Shot, TestDir: string;
  Failed: Integer;

begin
  AppName := 'mkdata';
  Application.Title := 'mkdata';
  if ParamStr(1) = '--version' then
  begin
    WriteLn('mkdata ', VERSION);
    Exit;
  end;
  if (ParamStr(1) = '--help') or (ParamStr(1) = '-h') then
  begin
    WriteLn('mkdata ', VERSION, ': look at and change the data in databases');
    WriteLn('  mkdata              the start screen');
    WriteLn('  mkdata file         open an SQLite database');
    WriteLn('  mkdata --version');
    WriteLn('In the program, F1 shows how it is used.');
    Exit;
  end;
  if ParamStr(1) = '--selftest' then
  begin
    { never the user's own settings: a fresh folder for each run }
    TestDir := GetTempFileName(GetTempDir(False), 'mkdata-test');
    SettingsDir := TestDir;
  end;
  Application.Initialize;
  Application.CreateForm(TDataMain, MainForm);
  if ParamStr(1) = '--selftest' then
  begin
    Shot := '';
    if ParamStr(2) = '--shot' then Shot := ParamStr(3);
    MainForm.Quiet := True;          { the keyring is the user's own, and nothing may wait to be answered }
    Failed := RunSelfTest(MainForm, Shot);
    MainForm.Free;
    DeleteFile(IncludeTrailingPathDelimiter(TestDir) + 'mkdata.ini');
    RemoveDir(TestDir);
    if Failed > 0 then Halt(1);
    Exit;
  end;
  { "mkdata file.sqlite" opens the file at once }
  if (ParamStr(1) <> '') and (Copy(ParamStr(1), 1, 2) <> '--') then MainForm.OpenFile(ParamStr(1));
  Application.Run;
end.
