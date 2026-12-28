unit uFuncs;
{$mode objfpc}{$H+}
{ The list of the functions a formula may use, with a box to search it: by the name here, the name in another language,
  or what it does.  A click, or Enter for the first one, puts it into the formula. }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, StdCtrls, Graphics, LCLType, uTheme, uPage, uCalcFuncs;

type
  TPickFunc = procedure(index: Integer) of object;

  TFuncForm = class(TForm)
  private
    FSearch: TEdit;
    FPage: TPage;
    FFound: TIntegerDynArray;
    FOnPick: TPickFunc;
    procedure Typed(Sender: TObject);
    procedure Keys(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure Picked(Page: TPage; const Item: TPageItem);
    procedure Choose(index: Integer);
    procedure Build;
    procedure Sized(Sender: TObject);
  public
    constructor CreateFuncs(AOwner: TComponent; pick: TPickFunc);
    procedure Open(const first: string);
    property Search: TEdit read FSearch;
    property Page: TPage read FPage;
  end;

implementation

uses
  uFlat;

const
  CmPick = 1;

constructor TFuncForm.CreateFuncs(AOwner: TComponent; pick: TPickFunc);
begin
  inherited CreateNew(AOwner);
  Scaled := False;
  FOnPick := pick;
  Caption := 'Functions for a formula';
  Position := poOwnerFormCenter;
  ClientWidth := Min(S_(720), Screen.WorkAreaWidth - S_(40));
  ClientHeight := Min(S_(600), Screen.WorkAreaHeight - S_(80));
  Color := Theme.Bg;
  KeyPreview := True;
  OnKeyDown := @Keys;
  FSearch := FlatField(Self, S_(12), S_(10), ClientWidth - S_(24));
  FSearch.TextHint := 'search: a name from any language, or what it does';
  FSearch.OnChange := @Typed;
  FPage := TPage.Create(Self);
  FPage.Parent := Self;
  FPage.SetBounds(0, S_(46), ClientWidth, ClientHeight - S_(46));
  FPage.Anchors := [akLeft, akTop, akRight, akBottom];
  FPage.OnItem := @Picked;
  OnResize := @Sized;
end;

procedure TFuncForm.Sized(Sender: TObject);
begin
  Build;
end;

procedure TFuncForm.Open(const first: string);
begin
  FSearch.Text := first;
  Build;
  Show;
  if FSearch.CanFocus then
  begin
    FSearch.SetFocus;
    FSearch.SelectAll;
  end;
end;

procedure TFuncForm.Build;
var
  i, k: Integer;
  f: TCalcFunc;
  group, more, s: string;

  { a line that may be longer than the window }
  procedure Said(const text: string; const style: TItemStyle);
  var
    rest, line: string;
    n: Integer;
  begin
    rest := text;
    repeat
      line := rest;
      while (FPage.Measure(line, style) > FPage.Width - S_(48)) and (Pos(' ', line) > 0) do
      begin
        n := Length(line);
        while line[n] <> ' ' do Dec(n);
        SetLength(line, n - 1);
      end;
      FPage.X := S_(28);
      FPage.Add(ikText, line, 0, style);
      FPage.NewLine(20);
      Delete(rest, 1, Length(line) + 1);
    until rest = '';
  end;

begin
  if FPage = nil then exit;
  FFound := SearchFuncs(FSearch.Text);
  FPage.Clear;
  FPage.Y := S_(4);
  group := '';
  for i := 0 to High(FFound) do
  begin
    f := Func(FFound[i]);
    if (Trim(FSearch.Text) = '') and (f.Group <> group) then
    begin
      group := f.Group;
      FPage.X := S_(12);
      FPage.Add(ikText, group, 0, [isHeading]);
      FPage.NewLine(26);
    end;
    FPage.X := S_(12);
    k := FPage.Add(ikButton, FuncSignature(f), CmPick);
    FPage.Arg(k, FFound[i]);
    FPage.Gap(10);
    if FPage.X + FPage.Measure(f.Does) > FPage.Width - S_(16) then
    begin
      FPage.NewLine(24);
      Said(f.Does, []);
    end
    else
    begin
      FPage.Add(ikText, f.Does);
      FPage.NewLine(24);
    end;
    more := '';
    if f.Also <> '' then more := 'also: ' + StringReplace(f.Also, ' ', ', ', [rfReplaceAll]);
    if more <> '' then Said(more, [isSmall, isMuted]);
    s := FuncExample(f.Name);
    if s <> '' then Said('e.g.  ' + s, [isSmall, isMuted]);
    FPage.NewLine(6);
  end;
  if Length(FFound) = 0 then Said('Nothing goes with that. Try a word for what it should do.', [isMuted]);
  if Trim(FSearch.Text) = '' then
  begin
    FPage.X := S_(12);
    FPage.Add(ikText, 'Signs and words', 0, [isHeading]);
    FPage.NewLine(26);
    Said('+  -  *  /  %        numbers; a date - a date gives days, a date + a number a later date', []);
    Said('||        join texts: first || '' '' || last', []);
    Said('=  <>  <  <=  >  >=  and  or  not  is null  is not null  true  false', []);
    Said('->  ->>        a value inside JSON, as PostgreSQL writes it: data->''address''->>''city''', []);
    Said('sum  avg  min  max  count        over linked records: sum(payments.amount), count(payments)', []);
    Said('customer.name        a column of a linked record;  [a name with spaces]', []);
  end;
  FPage.Done;
end;

procedure TFuncForm.Typed(Sender: TObject);
begin
  Build;
end;

procedure TFuncForm.Choose(index: Integer);
begin
  Close;
  if Assigned(FOnPick) then FOnPick(index);
end;

procedure TFuncForm.Picked(Page: TPage; const Item: TPageItem);
begin
  if Item.Cmd = CmPick then Choose(Item.N);
end;

procedure TFuncForm.Keys(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    Key := 0;
    Close;
  end
  else if Key = VK_RETURN then
  begin
    Key := 0;
    if Length(FFound) > 0 then Choose(FFound[0]);
  end;
end;

end.
