unit uDataMain;
{$mode objfpc}{$H+}
{ The main window.  In M0 it holds only what every later screen stands in: the menu bar and the status strip,
  in the look of mkgui. }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, LCLType, uTheme, uFlat, uVersion;

const
  cmQuit = 1;
  cmDark = 2;

type
  TDataMain = class(TForm)
  private
    FMenu: TFlatMenuBar;
    FStatus: TFlatStatus;
    procedure MenuCommand(Cmd: Integer);
    procedure FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure ApplyLook(ADark: Boolean);
  public
    constructor Create(AOwner: TComponent); override;
    procedure Command(Cmd: Integer);
    property Menu_: TFlatMenuBar read FMenu;
    property Status: TFlatStatus read FStatus;
  end;

implementation

constructor TDataMain.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Scaled := False;
  InitScale;
  Caption := 'mkdata';
  Width := S_(1200);
  Height := S_(800);
  Position := poScreenCenter;
  KeyPreview := True;
  OnKeyDown := @FormKey;

  FMenu := TFlatMenuBar.Create(Self);
  FMenu.Parent := Self;
  FMenu.Align := alTop;
  FMenu.Height := S_(28);
  FMenu.OnCommand := @MenuCommand;
  FMenu.AddMenu('File', 'F');
  FMenu.AddItem('Quit', cmQuit, VK_Q, [ssCtrl]);
  FMenu.AddMenu('View', 'V');
  FMenu.AddCheck('Dark', cmDark);

  FStatus := TFlatStatus.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.Height := S_(26);
  FStatus.LeftText := 'Nothing to show yet';
  FStatus.RightText := 'mkdata ' + VERSION;

  ApplyLook(GetSetting('dark', '0') = '1');
end;

procedure TDataMain.ApplyLook(ADark: Boolean);
begin
  ApplyThemeColors(ADark);
  Color := Theme.Bg;
  FMenu.SetChecked(cmDark, ADark);
  FMenu.ApplyTheme;
  FStatus.DiscardBitmap;        { it keeps its picture until told }
  Invalidate;
end;

procedure TDataMain.Command(Cmd: Integer);
begin
  case Cmd of
    cmQuit: Close;
    cmDark:
      begin
        ApplyLook(not Dark);
        PutSetting('dark', IntToStr(Ord(Dark)));
      end;
  end;
end;

procedure TDataMain.MenuCommand(Cmd: Integer);
begin
  Command(Cmd);
end;

procedure TDataMain.FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  c: Integer;
begin
  if FMenu.HandleKey(Key, Shift) then
    Key := 0
  else if FMenu.FindShortcut(Key, Shift, c) then
  begin
    Key := 0;
    Command(c);
  end;
end;

end.
