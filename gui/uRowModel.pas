unit uRowModel;
{$mode objfpc}{$H+}
{ The rows of the view as mkgui's grid wants them.  Row 0, frozen, holds the column titles with their ▾. }

interface

uses
  Classes, SysUtils, Graphics, Math, uGrid, uTheme, uDataSource, uViews, uState, uEdit;

const
  { in front of a value or a line that is not saved; Windows' usual fonts have no pencil }
  EditMark = {$IFDEF WINDOWS}'* '{$ELSE}'✎ '{$ENDIF};

type
  TCanEditCell = function(row, col: Integer): Boolean of object;        { row from 0, of the rows }
  TSetCellText = function(row, col: Integer; const text: string): Boolean of object;

  TRowModel = class(TGridModel)
  private
    FState: TAppState;
    FWidths: array of Integer;          { 96 dpi pixels }
    FMeasured: TRowset;                 { the rows the widths were taken from, once they had come }
    FColumns: string;                   { and the table and columns they are for }
    FOnCanEdit: TCanEditCell;
    FOnSetText: TSetCellText;
    function Pending(r, c: Integer; out v: TDbValue): Boolean;
  public
    constructor Create(state: TAppState);
    procedure Reload;                    { the view or its rows changed }
    function RowCount: Integer; override;
    function ColCount: Integer; override;
    function CellText(r, c: Integer): string; override;
    function CellIsFigure(r, c: Integer): Boolean; override;
    function CellButton(r, c: Integer): Integer; override;
    function ColWidth(c: Integer): Integer; override;
    function RowHeight(r: Integer): Integer; override;
    function FrozenRows: Integer; override;
    function CanEdit(r, c: Integer): Boolean; override;
    function EditText(r, c: Integer): string; override;
    function SetCellText(r, c: Integer; const text: string): Boolean; override;
    property OnCanEdit: TCanEditCell read FOnCanEdit write FOnCanEdit;
    property OnSetText: TSetCellText read FOnSetText write FOnSetText;
    procedure CellStyle(r, c: Integer; var st: TGridCellStyle); override;
  end;

{ a column's title with the arrow of its sort }
function TitleText(state: TAppState; c: Integer): string;
{ a value as a cell shows it: with › where it leads somewhere }
function CellShow(state: TAppState; r, c: Integer): string;

implementation

function TitleText(state: TAppState; c: Integer): string;
var
  i: Integer;
begin
  Result := ColTitle(state.Source, state.View.Columns[c]);
  for i := 0 to High(state.View.Order) do
    if SameRef(state.View.Order[i].Ref, state.View.Columns[c]) then
    begin
      if state.View.Order[i].Desc then Result := Result + ' ↓' else Result := Result + ' ↑';
      if Length(state.View.Order) > 1 then Result := Result + IntToStr(i + 1);
    end;
end;

function CellShow(state: TAppState; r, c: Integer): string;
var
  ref: TColRef;
  v: TDbValue;
  l: TLink;
  key, name: string;
begin
  ref := state.View.Columns[c];
  v := state.Rows.Value(r, c);
  Result := ShowValue(RefKind(state.Source, state.View.Table, ref), v);
  if v.State <> dsFull then exit;
  if (ref.Summary = suCount) and (v.Text <> '0') then Result := Result + ' ›'
  else if state.LinkAt(ref, l) then
  begin
    { nothing guarantees the other row of a link the database does not declare }
    { on a database this would be a question for every cell: it is said where one clicks instead }
    if (l.Origin = loSuggested) and not state.Source.Deferred and not state.FindTarget(l, r, key, name) then Result := Result + ' (not in ' + l.ToTable + ')'
    else Result := Result + ' ›';
  end;
end;

function Rgb24(c: TColor): Integer;
var
  v: LongInt;
begin
  v := ColorToRGB(c);
  Result := (Red(v) shl 16) or (Green(v) shl 8) or Blue(v);
end;

constructor TRowModel.Create(state: TAppState);
begin
  inherited Create;
  FState := state;
end;

procedure TRowModel.Reload;
var
  c, r, w, n: Integer;
  columns: string;

  { the title with its arrow and number, and the ▾ }
  function TitleWidth(c: Integer): Integer;
  begin
    Result := Length(UTF8Decode(TitleText(FState, c))) * 8 + 34;
  end;

begin
  n := 0;
  if FState.HasTable then n := Length(FState.View.Columns);
  columns := '';
  if FState.HasTable then columns := FState.View.Table;
  for c := 0 to n - 1 do columns := columns + #9 + uViews.ColTitle(FState.Source, FState.View.Columns[c]);
  { widths are taken once: they must not move as pages come and go.  A title that has grown still gets its room }
  if FState.HasTable and (columns = FColumns) and (FMeasured = FState.Rows) then
  begin
    for c := 0 to n - 1 do FWidths[c] := Max(FWidths[c], Min(TitleWidth(c), 260));
    Changed;
    exit;
  end;
  FColumns := columns;
  FMeasured := nil;
  if FState.HasTable and not FState.Rows.Loading and (FState.Rows.Count > 0)
    and (FState.Rows.Value(0, 0).State <> dsPending) then FMeasured := FState.Rows;
  SetLength(FWidths, n);
  for c := 0 to n - 1 do
  begin
    w := TitleWidth(c);
    for r := 0 to Min(FState.Rows.Count, 40) - 1 do
      w := Max(w, Length(UTF8Decode(CellShow(FState, r, c))) * 8 + 18);
    FWidths[c] := EnsureRange(w, 56, 260);
  end;
  Changed;
end;

function TRowModel.RowCount: Integer;
begin
  if FState.HasTable then Result := FState.Rows.Count + 1 else Result := 0;
end;

function TRowModel.ColCount: Integer;
begin
  Result := Length(FWidths);
end;

function TRowModel.CellText(r, c: Integer): string;
var
  v: TDbValue;
begin
  if (c >= Length(FWidths)) or (r >= RowCount) then exit('');
  if r = 0 then exit(TitleText(FState, c));
  if not Pending(r, c, v) then exit(CellShow(FState, r - 1, c));
  Result := EditMark + ShowValue(RefKind(FState.Source, FState.View.Table, FState.View.Columns[c]), v);
end;

function TRowModel.CellIsFigure(r, c: Integer): Boolean;
begin
  Result := (r > 0) and (c < Length(FWidths)) and (RefKind(FState.Source, FState.View.Table, FState.View.Columns[c]) in [dkInteger, dkDecimal, dkDate]);
end;

function TRowModel.CellButton(r, c: Integer): Integer;
var
  p: TDatePart;
  i: Integer;
begin
  if r <> 0 then exit(0);
  Result := 1;
  for p := Low(TDatePart) to High(TDatePart) do
      if FState.FilterOn(FState.View.Columns[c], p) >= 0 then exit(2);
  for i := 0 to High(FState.View.Order) do
    if SameRef(FState.View.Order[i].Ref, FState.View.Columns[c]) then exit(2);
end;

function TRowModel.ColWidth(c: Integer): Integer;
begin
  if c < Length(FWidths) then Result := FWidths[c] else Result := 80;
end;

function TRowModel.RowHeight(r: Integer): Integer;
begin
  if r = 0 then Result := 28 else Result := 24;
end;

function TRowModel.FrozenRows: Integer;
begin
  Result := 1;
end;

{ the value of a cell that has been changed and not saved }
function TRowModel.Pending(r, c: Integer; out v: TDbValue): Boolean;
var
  ref: TColRef;
begin
  Result := False;
  v := DbNull;
  if (FState.Edit = nil) or FState.Edit.IsNew or (FState.Edit.Table <> FState.View.Table) or (r < 1) or
    (c >= Length(FState.View.Columns)) then exit;
  ref := FState.View.Columns[c];
  if (Length(ref.Path) > 0) or (ref.Formula <> '') or (ref.Summary <> suNone) then exit;
  if not FState.Edit.IsKey(FState.Rows.RowKey(r - 1)) then exit;
  Result := FState.Edit.Changed(FState.Source.ColumnIndex(FState.View.Table, ref.Column), v);
end;

function TRowModel.CanEdit(r, c: Integer): Boolean;
begin
  Result := (r > 0) and (c < Length(FWidths)) and Assigned(FOnCanEdit) and FOnCanEdit(r - 1, c);
end;

function TRowModel.EditText(r, c: Integer): string;
var
  v: TDbValue;
begin
  if not Pending(r, c, v) then v := FState.Rows.Value(r - 1, c);
  if v.State = dsFull then Result := v.Text else Result := '';
end;

function TRowModel.SetCellText(r, c: Integer; const text: string): Boolean;
begin
  Result := Assigned(FOnSetText) and FOnSetText(r - 1, c, text);
end;

procedure TRowModel.CellStyle(r, c: Integer; var st: TGridCellStyle);
var
  ref: TColRef;
  v: TDbValue;
begin
  if c >= Length(FWidths) then exit;
  ref := FState.View.Columns[c];
  if r = 0 then
  begin
    st.BackColor := Rgb24(Theme.Panel);
    st.HAlign := ghLeft;
    exit;
  end;
  if RefKind(FState.Source, FState.View.Table, ref) in [dkInteger, dkDecimal] then st.HAlign := ghRight;
  if (Length(ref.Path) > 0) or (ref.Formula <> '') then st.BackColor := Rgb24(Theme.Hover);       { from elsewhere: a slightly different ground }
  if FState.Rows.Value(r - 1, c).State <> dsFull then st.FontColor := Rgb24(Theme.Muted);
  if Pending(r, c, v) then
  begin
    st.BackColor := Rgb24(Theme.Panel);
    st.FontColor := -1;
    st.HAlign := ghLeft;
  end;
end;

end.
