unit uSelfTest;
{$mode objfpc}{$H+}
{ mkdata --selftest [--shot file.png]: works the window and checks what it does (headless: xvfb-run).
  With --shot, pictures of the window are written: file.png (light) and file-dark.png. }

interface

uses
  uDataMain;

{ the number of checks that failed }
function RunSelfTest(f: TDataMain; const shot: string): Integer;

implementation

uses
  Classes, SysUtils, Forms, Graphics, LCLType, uTheme, uVersion;

var
  Fails, Total: Integer;

procedure Check(const name: string; ok: Boolean);
begin
  Inc(Total);
  if not ok then
  begin
    Inc(Fails);
    WriteLn('FAIL: ', name);
  end;
end;

procedure Snap(f: TDataMain; const name: string);
var
  b: TBitmap;
  p: TPicture;
begin
  f.Invalidate;
  Application.ProcessMessages;
  b := TBitmap.Create;
  p := TPicture.Create;
  try
    b.SetSize(f.ClientWidth, f.ClientHeight);
    b.Canvas.CopyRect(Rect(0, 0, b.Width, b.Height), f.Canvas, Rect(0, 0, b.Width, b.Height));
    p.Assign(b);
    p.SaveToFile(name);        { the format is taken from the name }
  finally
    p.Free;
    b.Free;
  end;
end;

{ the status strip as drawn, at its left end, above the text }
function StripColour(f: TDataMain): TColor;
var
  b: TBitmap;
begin
  Application.ProcessMessages;
  b := TBitmap.Create;
  try
    b.SetSize(1, 1);
    b.Canvas.CopyRect(Rect(0, 0, 1, 1), f.Canvas, Bounds(S_(4), f.Status.Top + S_(3), 1, 1));
    Result := b.Canvas.Pixels[0, 0];
  finally
    b.Free;
  end;
end;

function RunSelfTest(f: TDataMain; const shot: string): Integer;
var
  wasDark: Boolean;
begin
  Fails := 0;
  Total := 0;
  f.Show;
  Application.ProcessMessages;

  Check('title', f.Caption = 'mkdata');
  Check('size', (f.Width = S_(1200)) and (f.Height = S_(800)));
  Check('menu bar at the top', f.Menu_.Visible and (f.Menu_.Top = 0) and (f.Menu_.Width = f.ClientWidth));
  Check('status strip at the bottom', f.Status.Visible and (f.Status.Top + f.Status.Height = f.ClientHeight));
  Check('version shown', Pos(VERSION, f.Status.RightText) > 0);

  wasDark := Dark;
  Check('starts light with empty settings', not wasDark);
  Check('the strip is drawn light', StripColour(f) = ColorToRGB(Theme.Panel));
  if shot <> '' then Snap(f, shot);
  f.Command(cmDark);
  Application.ProcessMessages;
  Check('dark', Dark and (f.Color = Theme.Bg));
  Check('the strip is drawn dark', StripColour(f) = ColorToRGB(Theme.Panel));
  Check('dark is remembered', GetSetting('dark', '') = '1');
  if shot <> '' then Snap(f, ChangeFileExt(shot, '') + '-dark' + ExtractFileExt(shot));
  f.Command(cmDark);
  Check('light again', (not Dark) and (GetSetting('dark', '') = '0'));

  WriteLn(Total - Fails, '/', Total, ' checks passed');
  Result := Fails;
end;

end.
