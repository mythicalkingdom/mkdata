unit uState;
{$mode objfpc}{$H+}
{ What is on the screen, and every step from there: the view, going to a record and to relatives, filters, sort, columns,
  and Back.  No LCL: the window only draws this and reports clicks. }

interface

uses
  Classes, SysUtils, Math, DateUtils, uDataSource, uViews, uSaved, uEdit;

type
  TFace = (faTable, faRecord, faDefinition, faLinks, faGroup);
  TPaneKind = (pnNone, pnPickColumn, pnColumnMenu, pnFilter, pnText, pnPickSort, pnSort, pnSaveView,
    pnField, pnConflict, pnDelete, pnAllow, pnCalc);

  { what Back returns to }
  TPlace = record
    Face: TFace;
    View: TView;
    Crumb: string;
    Row, Col: Integer;
    TopRow, LeftCol: Integer;
    SavedName, SavedBody: string;
  end;

  TAppState = class
  private
    FHistory: array of TPlace;
    procedure Refresh_;
    function Here: TPlace;
  public
    Source: TDataSource;                 { nil: the start screen }
    HasTable: Boolean;
    Face: TFace;
    View: TView;
    Rows: TRowset;
    Crumb: string;                       { the way here: "customers › 102 Birch Ltd › orders (12)" }
    Row, Col: Integer;                   { the cell or record one is on; Row from 0 }
    PanelOpen, LinesAll, SqlTall: Boolean;
    TopRow, LeftCol: Integer;            { how far the grid is scrolled: the window keeps them up to date }
    MoreRight: Boolean;                  { columns lie beyond the window's edge }
    Pane: TPaneKind;
    PaneRef: TColRef;                    { the column the pane is about }
    PaneOp: TFilterOp;
    PaneText: string;                    { a long value shown whole }
    { the calculated column being typed: the one it replaces ('' a new one), its name and formula }
    CalcOld, CalcTitle, CalcFormula: string;
    CalcCursor: Integer;                 { bytes of the formula before the cursor, for the hints }
    TotalWay: TSummary;                  { grouped view: a column is being chosen for this; suNone not }
    Why: string;                         { why the last thing asked for is not possible }
    Expanded, Shut, AllColumns: TStringList;   { nodes of the column panel, by path }
    ShutSchemas: TStringList;             { schemas closed in the list of tables; kept for each database }
    Suggested: TLinks;                   { offered, not yet used or refused }
    Refused: TStringList;
    Hand: TLink;                         { a link being made by hand; '' parts are not chosen yet }
    SavedName, SavedBody: string;        { the named view this one came from, and as it was saved }
    ViewNames: TStringArray;             { those of the open database }
    LookPending: Boolean;                { the last FindTarget has not been answered yet }
    { ---- changing ---- }
    Edit: TRecordEdit;                   { the record with unsaved changes; nil none }
    Theirs: TRecordShot;                 { what someone else made of it, while that is being decided }
    Doomed: TRecordShots;                { asked about: to be deleted }
    Chooser: TRowset;                    { the records a foreign key can point to, while one is chosen }
    PaneColumn: Integer;                 { pnField: the column of the table }
    ManyLines: Boolean;                  { pnField: the box of several lines was asked for }
    Detail: string;                      { the server's words about the last refusal }
    procedure DropEdit;
    procedure DropPaneData;              { what only an open pane needs }
    procedure Reload;                    { the rows are read anew; one stays where one is }
    constructor Create;
    destructor Destroy; override;
    procedure Open(src: TDataSource);    { takes it over }
    procedure CloseSource;
    procedure Clamp;
    function CanBack: Boolean;
    procedure Push;                      { before anything that changes what is looked at }
    procedure Back;
    procedure OpenTable(const table: string);
    procedure ShowSaved(const name, body: string);       { a named view, without what the database no longer has }
    function SavedChanged: Boolean;
    procedure ShowFace(f: TFace);
    procedure ShowDefinition(const table: string);
    procedure SetRow(r: Integer);

    function RowName(const table: string; const source_: TRowset; r: Integer): string;   { "102 Birch Ltd" }
    function LinkAt(const ref: TColRef; out link: TLink): Boolean;    { the link a column of the table itself is the start of }
    { the one record a foreign key in row r points to }
    function LinkValues(const link: TLink; r: Integer; out values: TDbValueList): Boolean;
    function FindTarget(const link: TLink; r: Integer; out key, name: string): Boolean;
    procedure OpenRecordAt(const link: TLink; r: Integer);
    procedure OpenRelated(r: Integer; const path: TLinkPath);
    procedure OneRowFor(const path: TLinkPath);

    procedure ToggleRef(const ref: TColRef);
    { the pane for a calculated column: an empty name is a new one }
    procedure OpenCalc(const ref: TColRef);
    { the column typed is taken into the view; False and Why when it cannot be }
    function SaveCalc: Boolean;
    { a click on a title: added after the others, upwards; then turned downwards; then taken out again }
    procedure CycleSort(const ref: TColRef);
    procedure ClearSort;
    procedure RemoveSort(i: Integer);
    procedure AddSort(const ref: TColRef; desc: Boolean);    { after the others; a column already there is turned }
    procedure FlipSort(i: Integer);
    procedure MoveColumn(from, to_: Integer);                { the columns as they are shown }
    procedure KeepFirstColumn;
    procedure ShowAllColumns;                                { the table's own that are not shown, after the rest }
    procedure MoveSort(from, to_: Integer);                  { to another place in the order of precedence }
    { ---- "Group by" ---- }
    procedure AddGroup(const ref: TColRef);          { a date is taken by month to begin with }
    procedure SetGroupPart(i: Integer; part: TDatePart);
    procedure RemoveGroup(i: Integer);
    procedure AddTotal(const ref: TColRef; how: TSummary);
    procedure RemoveTotal(i: Integer);
    procedure SortGroups(column: Integer);          { a click on a heading, columns from 1 }
    procedure OpenGroup(const line: TGroupLine);    { its rows, in the table }
    procedure RemoveFilter(i: Integer);
    function FilterOn(const ref: TColRef; part: TDatePart = dpWhole): Integer;
    { one filter for each column; values empty (where values are needed) takes it away }
    procedure SetFilter(const ref: TColRef; op: TFilterOp; const values: array of TDbValue; const words: string = '');
    procedure ToggleValue(const ref: TColRef; const v: TDbValue);
    function CheckText(const ref: TColRef; const text: string; out v: TDbValue): Boolean;    { False: Why says what is wrong }
    procedure DateWords(const ref: TColRef; const words: string);
    procedure FindText(const text: string);

    procedure UseSuggestion(i: Integer);
    procedure RefuseSuggestion(i: Integer);
    procedure HandStart;                 { from the table shown }
    procedure HandColumn(const column: string);
    procedure HandTable(const table: string);
    procedure HandTarget(const column: string);
    procedure HandAlso(const target, column: string);
    function HandReady: Boolean;
    procedure HandUse;
    procedure OnlyWith(const ref: TColRef; without: Boolean);   { has one / has none; again: all rows }
    procedure OfferAgain(const key: string);     { one that was "Not related" }
    function Refusals: TStringArray;
    function RefusedKeys: string;
    function LinkFromKey(const key: string; out l: TLink): Boolean;
    procedure DropLink(const key: string);       { stop using a link that was taken into use; it is suggested again }
    procedure LoadLinkChoices(const used, notRelated: string);
    procedure SyncLinkChoices(const used, notRelated: string);   { as kept now: another tab may have changed them }
    function UsedLinkKeys: string;
    function WhyReadOnly: string;
  end;

implementation

uses
  uCalc;

constructor TAppState.Create;
begin
  Expanded := TStringList.Create;
  ShutSchemas := TStringList.Create;
  ShutSchemas.CaseSensitive := True;
  ShutSchemas.Delimiter := ';';
  ShutSchemas.StrictDelimiter := True;
  Shut := TStringList.Create;
  AllColumns := TStringList.Create;
  Refused := TStringList.Create;
end;

destructor TAppState.Destroy;
begin
  CloseSource;
  Expanded.Free;
  ShutSchemas.Free;
  Shut.Free;
  AllColumns.Free;
  Refused.Free;
  inherited Destroy;
end;

procedure TAppState.CloseSource;
begin
  DropPaneData;
  DropEdit;
  FreeAndNil(Rows);
  FreeAndNil(Source);
  HasTable := False;
  FHistory := nil;
  Suggested := nil;
  SavedName := '';
  SavedBody := '';
  ViewNames := nil;
  Crumb := '';
  Face := faTable;
  PanelOpen := False;
  Pane := pnNone;
end;

procedure TAppState.DropEdit;
begin
  FreeAndNil(Edit);
  Detail := '';
end;

procedure TAppState.DropPaneData;
var
  i: Integer;
begin
  FreeAndNil(Chooser);
  FreeAndNil(Theirs);
  for i := 0 to High(Doomed) do Doomed[i].Free;
  Doomed := nil;
end;

procedure TAppState.Reload;
begin
  if Source <> nil then Source.Forget;
  Refresh_;
end;

procedure TAppState.Open(src: TDataSource);
begin
  CloseSource;
  Source := src;
  if src.Related then Suggested := SuggestLinks(src);
end;

{ the row one is on stays within the rows, once it is known how many there are }
procedure TAppState.Clamp;
begin
  if (Rows <> nil) and not Rows.Loading then Row := EnsureRange(Row, 0, Max(0, Rows.Count - 1));
end;

procedure TAppState.Refresh_;
begin
  FreeAndNil(Rows);
  if not HasTable then exit;
  Rows := Source.Rows(View);
  Clamp;
  Col := EnsureRange(Col, 0, Max(0, High(View.Columns)));
end;

function TAppState.Here: TPlace;
begin
  Result.Face := Face;
  Result.View := CopyView(View);
  Result.Crumb := Crumb;
  Result.Row := Row;
  Result.Col := Col;
  Result.TopRow := TopRow;
  Result.LeftCol := LeftCol;
  Result.SavedName := SavedName;
  Result.SavedBody := SavedBody;
end;

function TAppState.CanBack: Boolean;
begin
  Result := Length(FHistory) > 0;
end;

procedure TAppState.Push;
begin
  Why := '';
  if not HasTable then exit;
  if Length(FHistory) >= 100 then Delete(FHistory, 0, 1);
  Insert(Here, FHistory, Length(FHistory));
end;

procedure TAppState.Back;
var
  p: TPlace;
begin
  Why := '';
  if not CanBack then
  begin
    Why := 'Back: this is where you started';
    exit;
  end;
  p := FHistory[High(FHistory)];
  SetLength(FHistory, High(FHistory));
  Face := p.Face;
  View := p.View;
  Crumb := p.Crumb;
  Row := p.Row;
  Col := p.Col;
  TopRow := p.TopRow;
  LeftCol := p.LeftCol;
  SavedName := p.SavedName;
  SavedBody := p.SavedBody;
  Pane := pnNone;
  Refresh_;
end;

procedure TAppState.OpenTable(const table: string);
begin
  Push;
  HasTable := True;
  if Face in [faRecord, faGroup] then Face := faTable;
  TotalWay := suNone;
  View := DefaultView(Source, table);
  if Face = faLinks then Face := faTable;
  SavedName := '';
  Crumb := '';
  Row := 0;
  Col := 0;
  TopRow := 0;
  LeftCol := 0;
  Pane := pnNone;
  Refresh_;
end;

procedure TAppState.ShowSaved(const name, body: string);
var
  v: TView;
  gone: string;
  i: Integer;
begin
  Why := '';
  if not ViewFromText(body, v) then
  begin
    Why := '"' + name + '" cannot be read';
    exit;
  end;
  if not Source.HasTable(v.Table) then
  begin
    Why := '"' + name + '" is about the table ' + v.Table + ', which is not there';
    exit;
  end;
  gone := Prune(Source, v);
  if Length(v.Columns) = 0 then v.Columns := DefaultView(Source, v.Table).Columns;
  Push;
  HasTable := True;
  if Face in [faRecord, faLinks] then Face := faTable;
  View := v;
  SavedName := name;
  SavedBody := body;
  Crumb := '';
  Row := 0;
  Col := 0;
  TopRow := 0;
  LeftCol := 0;
  Pane := pnNone;
  { "this month" means the month it is now }
  for i := High(View.Filter) downto 0 do
    if View.Filter[i].Words <> '' then
    begin
      DateWords(View.Filter[i].Ref, View.Filter[i].Words);
      SetLength(FHistory, High(FHistory));            { not a step of its own }
    end;
  Refresh_;
  if gone <> '' then Why := 'Gone from the database, and left out: ' + gone;
end;

function TAppState.SavedChanged: Boolean;
var
  v: TView;
begin
  Result := False;
  if (SavedName = '') or not ViewFromText(SavedBody, v) then exit;
  Result := ViewText(v) <> ViewText(View);
end;

procedure TAppState.ShowFace(f: TFace);
begin
  if (f = Face) or not HasTable then exit;
  if (f = faRecord) and (Rows.Count = 0) then
  begin
    Why := 'Record: there is no row to show';
    exit;
  end;
  Push;
  Face := f;
  Pane := pnNone;
end;

procedure TAppState.ShowDefinition(const table: string);
begin
  if table <> View.Table then OpenTable(table) else Push;
  Face := faDefinition;
end;

procedure TAppState.SetRow(r: Integer);
begin
  Why := '';
  if r < 0 then Why := 'Previous: this is the first row'
  else if r >= Rows.Count then Why := 'Next: this is the last row'
  else Row := r;
end;

{ the whole key, then the name: "102 Birch Ltd", or "3/2 bolts" for a key of two }
function TAppState.RowName(const table: string; const source_: TRowset; r: Integer): string;
var
  t: TTableInfo;
  v: TDbValue;
  k: Integer;
  inKey: Boolean;
begin
  t := Source.Info(table);
  Result := '';
  inKey := False;
  for k := 0 to High(t.Key) do
  begin
    if k > 0 then Result := Result + '/';
    Result := Result + source_.ValueOf(r, ColRef(t.Columns[t.Key[k]].Name)).Text;
    inKey := inKey or (t.Key[k] = t.NameColumn);
  end;
  if (t.NameColumn >= 0) and not inKey then
  begin
    v := source_.ValueOf(r, ColRef(t.Columns[t.NameColumn].Name));
    if v.State <> dsNull then Result := Trim(Result + ' ' + v.Text);
  end;
end;

{ a link of one column first; else one of several that this column is part of }
function TAppState.LinkAt(const ref: TColRef; out link: TLink): Boolean;
var
  l: TLink;
  several: Boolean;
begin
  if (Length(ref.Path) = 0) and (ref.Formula = '') then
    for several in Boolean do
      for l in Source.Links do
        if (l.FromTable = View.Table) and (Length(l.FromCols) > 1 = several) and InCols(l.FromCols, ref.Column) and l.ToUnique then
        begin
          link := l;
          exit(True);
        end;
  link := Default(TLink);
  Result := False;
end;

{ what a row holds in a link's columns; False: one of them holds nothing, so there is no related row }
function TAppState.LinkValues(const link: TLink; r: Integer; out values: TDbValueList): Boolean;
var
  i: Integer;
begin
  values := nil;
  SetLength(values, Length(link.FromCols));
  Result := True;
  for i := 0 to High(values) do
  begin
    values[i] := Rows.ValueOf(r, ColRef(link.FromCols[i]));
    if values[i].State <> dsFull then Result := False;
  end;
end;

{ the other side of a link, as filters }
function TargetFilter(const link: TLink; const values: TDbValueList): TFilterItems;
var
  i: Integer;
  f: TFilterItem;
begin
  Result := nil;
  SetLength(Result, Length(values));
  for i := 0 to High(values) do
  begin
    f := Default(TFilterItem);
    f.Ref := ColRef(link.ToCols[i]);
    f.Op := foIs;
    f.Values := [values[i]];
    Result[i] := f;
  end;
end;

function TAppState.FindTarget(const link: TLink; r: Integer; out key, name: string): Boolean;
var
  values: TDbValueList;
  w: TView;
  target: TRowset;
  pending: Boolean;
begin
  key := '';
  name := '';
  LookPending := False;
  if not LinkValues(link, r, values) then exit(False);
  if Source.Deferred then
  begin
    Result := Source.LookUp(link, values, key, name, pending);
    LookPending := pending;
    exit;
  end;
  w := Default(TView);
  w.Table := link.ToTable;
  w.Filter := TargetFilter(link, values);
  target := Source.Rows(w);
  try
    Result := target.Count > 0;
    if Result then
    begin
      key := target.RowKey(0);
      name := RowName(link.ToTable, target, 0);
    end;
  finally
    target.Free;
  end;
end;

procedure TAppState.OpenRecordAt(const link: TLink; r: Integer);
var
  key, name: string;
  values: TDbValueList;
  i: Integer;
begin
  { a database is not waited for: the record is opened as the rows with that value, and the filter says so }
  if Source.Deferred then
  begin
    if not LinkValues(link, r, values) then exit;
    if not FindTarget(link, r, key, name) then
    begin
      name := values[0].Text;
      for i := 1 to High(values) do name := name + ' ' + values[i].Text;
    end;
    Push;
    SavedName := '';
    View := DefaultView(Source, link.ToTable);
    View.Filter := TargetFilter(link, values);
    Crumb := TableLabel(Source, link.ToTable) + ' › ' + name;
    Face := faRecord;
    Pane := pnNone;
    Col := 0;
    Row := 0;
    Refresh_;
    exit;
  end;
  if not FindTarget(link, r, key, name) then
  begin
    Why := 'There is no such row in ' + link.ToTable;
    exit;
  end;
  Push;
  SavedName := '';
  View := DefaultView(Source, link.ToTable);
  Crumb := link.ToTable + ' › ' + name;
  Face := faRecord;
  Pane := pnNone;
  Col := 0;
  Row := 0;
  Refresh_;
  Row := Max(0, Rows.FindRow(key));
end;

procedure TAppState.OpenRelated(r: Integer; const path: TLinkPath);
var
  from, name, key, table: string;
  n: Integer;
begin
  from := View.Table;
  name := RowName(from, Rows, r);
  key := Rows.RowKey(r);
  table := PathTable(Source, from, path);
  n := Rows.RelatedCount(r, path);        { what the cell that was clicked says, if it has said it }
  Push;
  SavedName := '';
  View := DefaultView(Source, table);
  View.FromTable := from;
  View.FromKey := key;
  View.FromPath := path;
  Face := faTable;
  Pane := pnNone;
  PanelOpen := False;
  Row := 0;
  Col := 0;
  Refresh_;
  Crumb := TableLabel(Source, from) + ' › ' + name + ' › ' + TableLabel(Source, table);
  if not Source.Deferred then n := Rows.TotalCount;
  if n >= 0 then Crumb := Crumb + ' (' + IntToStr(n) + ')';
end;

procedure TAppState.OneRowFor(const path: TLinkPath);
var
  table, parent: string;
  l: TLink;
  up: TLinkPath;
  t: TTableInfo;
  i, n: Integer;
  ref: TColRef;
begin
  if (Length(path) <> 1) or not Source.FindLink(path[0].Link, l) then exit;
  parent := View.Table;
  table := PathTable(Source, parent, path);
  Push;
  SavedName := '';
  View := DefaultView(Source, table);
  { the line's parent comes along: its first columns }
  up := AddStep(nil, l, True);
  t := Source.Info(parent);
  n := 0;
  for i := 0 to High(t.Columns) do
  begin
    ref := PathRef(up, t.Columns[i].Name);
    if (n < 3) and (FindColumn(View, ref) < 0) and ((Length(t.Key) = 0) or (t.Key[0] <> i)) then
    begin
      ToggleColumn(Source, View, ref);
      Inc(n);
    end;
  end;
  Crumb := 'one row for each ' + table + ' row';
  Face := faTable;
  PanelOpen := False;
  Row := 0;
  Col := 0;
  Refresh_;
end;

procedure TAppState.ToggleRef(const ref: TColRef);
begin
  if (FindColumn(View, ref) >= 0) and (Length(View.Columns) = 1) then
  begin
    Why := 'The last column stays: a table without columns shows nothing';
    exit;
  end;
  Push;
  ToggleColumn(Source, View, ref);
  Refresh_;
end;

procedure TAppState.OpenCalc(const ref: TColRef);
begin
  Why := '';
  CalcOld := '';
  if ref.Formula <> '' then CalcOld := ref.Column;
  CalcTitle := CalcOld;
  CalcFormula := ref.Formula;
  CalcCursor := Length(CalcFormula);
  Pane := pnCalc;
end;

function TAppState.SaveCalc: Boolean;
var
  calc: TCalc;
  name, formula, problem: string;
  t: TTableInfo;
  ref: TColRef;
  c: TDbColumn;
  i: Integer;
  kind: TDbKind;
  found: Boolean;

  function Old(const r: TColRef): Boolean;
  begin
    Result := (CalcOld <> '') and (r.Formula <> '') and SameText(r.Column, CalcOld);
  end;

  procedure Refuse(const why_: string);
  begin
    Why := why_;
  end;

begin
  Result := False;
  formula := Trim(CalcFormula);
  calc := CompileCalc(Source, View.Table, formula, problem);
  if calc = nil then
  begin
    Refuse(problem);
    exit;
  end;
  kind := calc.Kind;
  calc.Free;
  name := Trim(CalcTitle);
  if name = '' then
  begin
    name := formula;
    if Length(UTF8Decode(name)) > 40 then name := UTF8Encode(Copy(UTF8Decode(name), 1, 39)) + '…';
  end;
  t := Source.Info(View.Table);
  for c in t.Columns do
    if SameText(c.Name, name) then
    begin
      Refuse('The table has a column called ' + c.Name + ': give this one another name');
      exit;
    end;
  for ref in View.Columns do
    if not Old(ref) and SameText(ColTitle(Source, ref), name) then
    begin
      Refuse('There is a column called ' + name + ' already: give this one another name');
      exit;
    end;
  Push;
  ref := CalcRef(name, formula);
  found := False;
  for i := 0 to High(View.Columns) do
    if Old(View.Columns[i]) then
    begin
      View.Columns[i] := ref;
      Col := i;
      found := True;
    end;
  if not found then
  begin
    Insert(ref, View.Columns, Length(View.Columns));
    Col := High(View.Columns);
  end;
  { what was done with the old one goes on with the new one, where it still makes sense }
  for i := High(View.Order) downto 0 do
    if Old(View.Order[i].Ref) then View.Order[i].Ref := ref;
  for i := High(View.Filter) downto 0 do
    if Old(View.Filter[i].Ref) then
      if formula = View.Filter[i].Ref.Formula then View.Filter[i].Ref := ref
      else Delete(View.Filter, i, 1);                  { its value was chosen among the old results }
  for i := High(View.Group) downto 0 do
    if Old(View.Group[i]) then View.Group[i] := ref;
  for i := High(View.Totals) downto 0 do
    if Old(View.Totals[i].Ref) then
      if (View.Totals[i].How in [suSum, suAverage]) and not (kind in [dkInteger, dkDecimal]) then RemoveTotal(i)
      else View.Totals[i].Ref := ref;
  Pane := pnNone;
  Why := '';
  Refresh_;
  Result := True;
end;

procedure TAppState.CycleSort(const ref: TColRef);
var
  i: Integer;
begin
  for i := 0 to High(View.Order) do
    if SameRef(View.Order[i].Ref, ref) then
    begin
      if View.Order[i].Desc then RemoveSort(i) else FlipSort(i);
      exit;
    end;
  AddSort(ref, False);
end;

procedure TAppState.ClearSort;
begin
  if Length(View.Order) = 0 then exit;
  Push;
  View.Order := nil;
  Refresh_;
end;

procedure TAppState.RemoveSort(i: Integer);
begin
  Push;
  Delete(View.Order, i, 1);
  Refresh_;
end;

procedure TAppState.AddSort(const ref: TColRef; desc: Boolean);
var
  i, at: Integer;
begin
  at := Length(View.Order);
  for i := 0 to High(View.Order) do
    if SameRef(View.Order[i].Ref, ref) then at := i;
  if (at < Length(View.Order)) and (View.Order[at].Desc = desc) then exit;
  Push;
  if at = Length(View.Order) then SetLength(View.Order, at + 1);
  View.Order[at].Ref := ref;
  View.Order[at].Desc := desc;
  Refresh_;
end;

procedure TAppState.FlipSort(i: Integer);
begin
  Push;
  View.Order[i].Desc := not View.Order[i].Desc;
  Refresh_;
end;

procedure TAppState.MoveColumn(from, to_: Integer);
var
  ref, at: TColRef;
begin
  if (from = to_) or (from < 0) or (from > High(View.Columns)) or (to_ < 0) or (to_ > High(View.Columns)) then exit;
  Push;
  at := View.Columns[Col];
  ref := View.Columns[from];
  Delete(View.Columns, from, 1);
  Insert(ref, View.Columns, to_);
  { the cell one was on goes with its column }
  Col := FindColumn(View, at);
  Refresh_;
end;

procedure TAppState.KeepFirstColumn;
begin
  if Length(View.Columns) < 2 then exit;
  Push;
  SetLength(View.Columns, 1);
  Col := 0;
  Refresh_;
end;

procedure TAppState.ShowAllColumns;
var
  t: TTableInfo;
  c: TDbColumn;
begin
  Push;
  t := Source.Info(View.Table);
  for c in t.Columns do
    if FindColumn(View, ColRef(c.Name)) < 0 then ToggleColumn(Source, View, ColRef(c.Name));
  Refresh_;
end;

procedure TAppState.MoveSort(from, to_: Integer);
var
  keys: array of record Ref: TColRef; Desc: Boolean; end;
  i, k: Integer;
begin
  if (from = to_) or (from < 0) or (from > High(View.Order)) or (to_ < 0) or (to_ > High(View.Order)) then exit;
  Push;
  SetLength(keys, Length(View.Order));
  for i := 0 to High(keys) do
  begin
    { the place in the old order of what goes to place i }
    if i = to_ then k := from
    else
    begin
      k := i;
      if i > to_ then Dec(k);
      if k >= from then Inc(k);
    end;
    keys[i].Ref := View.Order[k].Ref;
    keys[i].Desc := View.Order[k].Desc;
  end;
  for i := 0 to High(keys) do
  begin
    View.Order[i].Ref := keys[i].Ref;
    View.Order[i].Desc := keys[i].Desc;
  end;
  Refresh_;
end;

{ another set of columns: the old place of the sort means nothing }
procedure TAppState.AddGroup(const ref: TColRef);
var
  x: TColRef;
  part: TDatePart;
  timed: Boolean;
begin
  Why := '';
  for x in View.Group do
    if SameRef(x, ref) then exit;
  if IsDated(Source, View.Table, ref, timed) then part := dpMonth else part := dpWhole;
  Insert(ref, View.Group, Length(View.Group));
  Insert(part, View.GroupParts, Length(View.GroupParts));
  View.GroupSort := 0;
  View.GroupDesc := False;
end;

procedure TAppState.RemoveGroup(i: Integer);
begin
  Why := '';
  if (i < 0) or (i > High(View.Group)) then exit;
  Delete(View.Group, i, 1);
  Delete(View.GroupParts, i, 1);
  View.GroupSort := 0;
  View.GroupDesc := False;
end;

procedure TAppState.SetGroupPart(i: Integer; part: TDatePart);
begin
  Why := '';
  if (i >= 0) and (i <= High(View.GroupParts)) then View.GroupParts[i] := part;
end;

procedure TAppState.AddTotal(const ref: TColRef; how: TSummary);
var
  t: TGroupTotal;
begin
  Why := '';
  TotalWay := suNone;
  for t in View.Totals do
    if (t.How = how) and SameRef(t.Ref, ref) then exit;
  t.Ref := ref;
  t.How := how;
  Insert(t, View.Totals, Length(View.Totals));
end;

procedure TAppState.RemoveTotal(i: Integer);
begin
  Why := '';
  if (i < 0) or (i > High(View.Totals)) then exit;
  Delete(View.Totals, i, 1);
  View.GroupSort := 0;
  View.GroupDesc := False;
end;

procedure TAppState.SortGroups(column: Integer);
begin
  Why := '';
  if View.GroupSort = column then View.GroupDesc := not View.GroupDesc
  else
  begin
    { a number is wanted largest first, a value from the start }
    View.GroupSort := column;
    View.GroupDesc := column > Length(View.Group);
  end;
end;

procedure TAppState.OpenGroup(const line: TGroupLine);
var
  i, k: Integer;
  f: TFilterItem;
begin
  Push;
  for i := 0 to High(View.Group) do
  begin
    f := Default(TFilterItem);
    f.Ref := View.Group[i];
    f.Part := GroupPart(View, i);        { a month narrows what an earlier filter on the column left }
    f.Op := foOneOf;                     { "is one of" can say NULL too }
    SetLength(f.Values, 1);
    f.Values[0] := line.Keys[i];
    k := FilterOn(f.Ref, f.Part);
    if k < 0 then Insert(f, View.Filter, Length(View.Filter)) else View.Filter[k] := f;
  end;
  Face := faTable;
  Pane := pnNone;
  Row := 0;
  TopRow := 0;
  Refresh_;
end;

procedure TAppState.RemoveFilter(i: Integer);
begin
  Push;
  if i < 0 then View.AnyText := '' else Delete(View.Filter, i, 1);
  Pane := pnNone;
  Refresh_;
end;

function TAppState.FilterOn(const ref: TColRef; part: TDatePart): Integer;
var
  i: Integer;
begin
  for i := 0 to High(View.Filter) do
    if SameRef(View.Filter[i].Ref, ref) and (View.Filter[i].Part = part) then exit(i);
  Result := -1;
end;

procedure TAppState.SetFilter(const ref: TColRef; op: TFilterOp; const values: array of TDbValue; const words: string);
var
  f: TFilterItem;
  i, k: Integer;
  drop: Boolean;
begin
  drop := (Length(values) = 0) and not (op in [foEmpty, foNotEmpty]);
  i := FilterOn(ref);
  if drop and (i < 0) then exit;
  Push;
  if drop then Delete(View.Filter, i, 1)
  else
  begin
    f := Default(TFilterItem);
    f.Ref := ref;
    f.Op := op;
    f.Words := words;
    SetLength(f.Values, Length(values));
    for k := 0 to High(values) do f.Values[k] := values[k];
    if i < 0 then Insert(f, View.Filter, Length(View.Filter)) else View.Filter[i] := f;
  end;
  Row := 0;
  Refresh_;
end;

procedure TAppState.OnlyWith(const ref: TColRef; without: Boolean);
var
  op: TFilterOp;
  i: Integer;
begin
  if ref.Summary = suCount then
  begin
    if without then op := foIs else op := foMore;
  end
  else if without then op := foEmpty
  else op := foNotEmpty;
  i := FilterOn(ref);
  if (i >= 0) and (View.Filter[i].Op = op) and ((ref.Summary <> suCount) or ((Length(View.Filter[i].Values) = 1) and (View.Filter[i].Values[0].Text = '0'))) then
    SetFilter(ref, foIs, [])
  else if ref.Summary = suCount then SetFilter(ref, op, [DbValue('0')])
  else SetFilter(ref, op, []);
end;

procedure TAppState.ToggleValue(const ref: TColRef; const v: TDbValue);
var
  list: array of TDbValue;
  i, k: Integer;
  found: Boolean;
begin
  list := nil;
  found := False;
  i := FilterOn(ref);
  if (i >= 0) and (View.Filter[i].Op in [foOneOf, foIs]) then
    for k := 0 to High(View.Filter[i].Values) do
      if (View.Filter[i].Values[k].State = v.State) and (View.Filter[i].Values[k].Text = v.Text) then found := True
      else Insert(View.Filter[i].Values[k], list, Length(list));
  if not found then Insert(v, list, Length(list));
  SetFilter(ref, foOneOf, list);
end;

function TAppState.CheckText(const ref: TColRef; const text: string; out v: TDbValue): Boolean;
var
  s: string;
  x: Double;
  d: TDateTime;
  fs: TFormatSettings;
begin
  s := Trim(text);
  v := DbValue(s);
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  Why := '';
  case RefKind(Source, View.Table, ref) of
    dkInteger, dkDecimal:
      if not TryStrToFloat(s, x, fs) then Why := '"' + s + '" is not a number';
    dkDate:
      if (Length(s) <> 10) or not TryISOStrToDate(s, d) then Why := '"' + s + '" is not a date; write it as 2026-12-31';
    dkBool:
      if SameText(s, 'yes') or (s = '1') then v := DbValue('1')
      else if SameText(s, 'no') or (s = '0') then v := DbValue('0')
      else Why := 'Write yes or no';
  else
    v := DbValue(text);
  end;
  Result := Why = '';
end;

procedure TAppState.DateWords(const ref: TColRef; const words: string);
var
  a, b: TDateTime;

  function D(x: TDateTime): TDbValue;
  begin
    Result := DbValue(FormatDateTime('yyyy"-"mm"-"dd', x));
  end;

begin
  case words of
    'today': begin a := Date; b := Date; end;
    'this week': begin a := StartOfTheWeek(Date); b := a + 6; end;
    'this month': begin a := StartOfTheMonth(Date); b := EndOfTheMonth(Date); end;
  else
    a := StartOfTheYear(Date);
    b := EndOfTheYear(Date);
  end;
  SetFilter(ref, foBetween, [D(a), D(b)], words);
end;

procedure TAppState.FindText(const text: string);
begin
  if text = View.AnyText then exit;
  Push;
  View.AnyText := text;
  Row := 0;
  Refresh_;
end;

procedure TAppState.UseSuggestion(i: Integer);
var
  l: TLink;
begin
  l := Suggested[i];
  Source.UseLink(l);
  Delete(Suggested, i, 1);
  Why := '';
end;

procedure TAppState.RefuseSuggestion(i: Integer);
begin
  Refused.Add(LinkKey(Suggested[i]));
  Delete(Suggested, i, 1);
  Why := '';
end;

procedure TAppState.DropLink(const key: string);

  function Through(const ref: TColRef): Boolean;
  var
    s: TLinkStep;
    calc: TCalc;
    reads: TColRefs;
    r: TColRef;
    why_: string;
  begin
    for s in ref.Path do
      if s.Link = key then exit(True);
    Result := False;
    if ref.Formula = '' then exit;
    calc := CompileCalc(Source, View.Table, ref.Formula, why_);
    if calc = nil then exit;
    reads := nil;
    CalcColumns(calc, reads);
    calc.Free;
    for r in reads do
      for s in r.Path do
        if s.Link = key then exit(True);
  end;

  function Uses_(const v: TView): Boolean;
  var
    k: Integer;
  begin
    Result := False;
    for k := 0 to High(v.Columns) do Result := Result or Through(v.Columns[k]);
    for k := 0 to High(v.Order) do Result := Result or Through(v.Order[k].Ref);
    for k := 0 to High(v.Filter) do Result := Result or Through(v.Filter[k].Ref);
    for k := 0 to High(v.FromPath) do Result := Result or (v.FromPath[k].Link = key);
    for k := 0 to High(v.Group) do Result := Result or Through(v.Group[k]);
    for k := 0 to High(v.Totals) do Result := Result or Through(v.Totals[k].Ref);
  end;

var
  i: Integer;
  offered: TLinks;
  l: TLink;
begin
  Why := '';
  { what was shown through it goes, and so does the way back to views that used it }
  for i := High(View.Columns) downto 0 do
    if Through(View.Columns[i]) then Delete(View.Columns, i, 1);
  for i := High(View.Order) downto 0 do
    if Through(View.Order[i].Ref) then Delete(View.Order, i, 1);
  for i := High(View.Filter) downto 0 do
    if Through(View.Filter[i].Ref) then Delete(View.Filter, i, 1);
  for i := High(View.Group) downto 0 do
    if Through(View.Group[i]) then RemoveGroup(i);
  for i := High(View.Totals) downto 0 do
    if Through(View.Totals[i].Ref) then RemoveTotal(i);
  { the earlier places stay, but those that showed something through it }
  for i := High(FHistory) downto 0 do
    if Uses_(FHistory[i].View) then Delete(FHistory, i, 1);
  Source.DropLink(key);
  offered := SuggestLinks(Source);
  for l in offered do
    if LinkKey(l) = key then Insert(l, Suggested, Length(Suggested));
  Refresh_;
end;

{ are rows of the table told apart by these columns: one that is unique, or the whole primary key among them }
function TellsApart(src: TDataSource; const table: string; const cols: TStringArray): Boolean;
var
  t: TTableInfo;
  k, i: Integer;
begin
  t := src.Info(table);
  if Length(cols) = 1 then
  begin
    i := src.ColumnIndex(table, cols[0]);
    if (i >= 0) and t.Columns[i].Unique then exit(True);
  end;
  Result := (Length(t.Key) > 0) and (Length(t.Key) = Length(cols));
  for k := 0 to High(t.Key) do
    Result := Result and InCols(cols, t.Columns[t.Key[k]].Name);
end;

{ 'table.column>table.column', or lists of columns with commas; a table's name may itself hold a dot }
function TAppState.LinkFromKey(const key: string; out l: TLink): Boolean;

  function Side(const s: string; out table: string; out cols: TStringArray; out unique: Boolean): Boolean;
  var
    name, rest, c: string;
    all: Boolean;
  begin
    unique := False;
    cols := nil;
    for name in Source.Tables do
      if Copy(s, 1, Length(name) + 1) = name + '.' then
      begin
        table := name;
        rest := Copy(s, Length(name) + 2, MaxInt);
        { a column's own name may hold a comma }
        if Source.ColumnIndex(name, rest) >= 0 then cols := [rest] else cols := rest.Split(',');
        all := Length(cols) > 0;
        for c in cols do all := all and (Source.ColumnIndex(name, c) >= 0);
        if not all then continue;
        unique := TellsApart(Source, name, cols);
        exit(True);
      end;
    Result := False;
  end;

var
  p: Integer;
begin
  l := Default(TLink);
  l.Origin := loUser;
  p := Pos('>', key);
  Result := (p > 0) and Side(Copy(key, 1, p - 1), l.FromTable, l.FromCols, l.FromUnique) and
    Side(Copy(key, p + 1, MaxInt), l.ToTable, l.ToCols, l.ToUnique) and (Length(l.FromCols) = Length(l.ToCols));
end;

{ used: keys, a '*' before those made by hand }
procedure TAppState.SyncLinkChoices(const used, notRelated: string);
var
  have, want: TStringList;
  key, added: string;

  function Listed(const s: string): TStringList;
  begin
    Result := TStringList.Create;
    Result.CaseSensitive := True;
    Result.Delimiter := ';';
    Result.StrictDelimiter := True;
    Result.DelimitedText := s;
  end;

begin
  have := Listed(UsedLinkKeys);
  want := Listed(used);
  try
    for key in have do
      if want.IndexOf(key) < 0 then DropLink(Copy(key, 1 + Ord(Copy(key, 1, 1) = '*'), MaxInt));
    added := '';
    for key in want do
      if have.IndexOf(key) < 0 then
      begin
        if added <> '' then added := added + ';';
        added := added + key;
      end;
    LoadLinkChoices(added, notRelated);
  finally
    have.Free;
    want.Free;
  end;
end;

procedure TAppState.LoadLinkChoices(const used, notRelated: string);
var
  i: Integer;
  u: TStringList;
  key: string;
  l: TLink;
  byHand: Boolean;
begin
  u := TStringList.Create;
  try
    u.Delimiter := ';';
    u.StrictDelimiter := True;
    u.DelimitedText := used;
    Refused.Delimiter := ';';
    Refused.StrictDelimiter := True;
    Refused.DelimitedText := notRelated;
    for key in u do
    begin
      byHand := Copy(key, 1, 1) = '*';
      if not LinkFromKey(Copy(key, 1 + Ord(byHand), MaxInt), l) then continue;   { its column is gone }
      if not byHand then l.Origin := loSuggested;
      Source.UseLink(l);
    end;
    for i := High(Suggested) downto 0 do
      if Source.FindLink(LinkKey(Suggested[i]), l) or (Refused.IndexOf(LinkKey(Suggested[i])) >= 0) then Delete(Suggested, i, 1);
  finally
    u.Free;
  end;
end;

function TAppState.UsedLinkKeys: string;
var
  l: TLink;
begin
  Result := '';
  for l in Source.Links do
    if l.Origin <> loDeclared then
    begin
      if Result <> '' then Result := Result + ';';
      if l.Origin = loUser then Result := Result + '*';
      Result := Result + LinkKey(l);
    end;
end;

function TAppState.RefusedKeys: string;
begin
  Refused.Delimiter := ';';
  Refused.StrictDelimiter := True;
  Result := Refused.DelimitedText;
end;

function TAppState.Refusals: TStringArray;
var
  i: Integer;
begin
  Result := nil;
  SetLength(Result, Refused.Count);
  for i := 0 to Refused.Count - 1 do Result[i] := Refused[i];
end;

procedure TAppState.OfferAgain(const key: string);
var
  offered: TLinks;
  l: TLink;
  i: Integer;
begin
  i := Refused.IndexOf(key);
  if i >= 0 then Refused.Delete(i);
  offered := SuggestLinks(Source);
  for l in offered do
    if LinkKey(l) = key then Insert(l, Suggested, Length(Suggested));
  Why := '';
end;

procedure TAppState.HandStart;
begin
  Hand := Default(TLink);
  Hand.Origin := loUser;
  if HasTable then Hand.FromTable := View.Table;
end;

procedure TAppState.HandColumn(const column: string);
begin
  Hand.FromCols := [column];
  Hand.ToTable := '';
  Hand.ToCols := nil;
  Why := '';
end;

procedure TAppState.HandTable(const table: string);
begin
  Hand.ToTable := table;
  Hand.ToCols := nil;
  if Length(Hand.FromCols) > 1 then Hand.FromCols := [Hand.FromCols[0]];
  Why := '';
end;

{ the column there that the first one matches; with a key of several, the rest of it is asked for after }
procedure TAppState.HandTarget(const column: string);
begin
  if Length(Hand.FromCols) = 0 then exit;
  Hand.FromCols := [Hand.FromCols[0]];
  Hand.ToCols := [column];
  Why := '';
end;

{ which column here holds another column of that key }
procedure TAppState.HandAlso(const target, column: string);
var
  from, to_: TStringArray;
  i: Integer;
begin
  from := Copy(Hand.FromCols);
  to_ := Copy(Hand.ToCols);
  i := 0;
  while (i <= High(to_)) and (to_[i] <> target) do Inc(i);
  if i > High(to_) then
  begin
    Insert(target, to_, Length(to_));
    Insert(column, from, Length(from));
  end
  else from[i] := column;
  Hand.FromCols := from;
  Hand.ToCols := to_;
  Why := '';
end;

function TAppState.HandReady: Boolean;
var
  l: TLink;
begin
  Result := (Length(Hand.ToCols) > 0) and (Length(Hand.ToCols) = Length(Hand.FromCols)) and (Hand.ToTable <> '') and
    TellsApart(Source, Hand.ToTable, Hand.ToCols) and not Source.FindLink(LinkKey(Hand), l);
end;

procedure TAppState.HandUse;
var
  i: Integer;
  l: TLink;
begin
  if not HandReady then exit;
  if LinkFromKey(LinkKey(Hand), l) then Hand := l;
  Source.UseLink(Hand);
  for i := High(Suggested) downto 0 do
    if LinkKey(Suggested[i]) = LinkKey(Hand) then Delete(Suggested, i, 1);
  i := Refused.IndexOf(LinkKey(Hand));
  if i >= 0 then Refused.Delete(i);
  HandStart;
  Why := '';
end;

function TAppState.WhyReadOnly: string;
var
  t: TTableInfo;
begin
  Result := 'this version only looks';
  if not HasTable then exit;
  t := Source.Info(View.Table);
  Result := Source.WhyNotWritable(View.Table);
end;

end.
