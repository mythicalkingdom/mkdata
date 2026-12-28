unit uScreens;
{$mode objfpc}{$H+}
{ What stands on each page around the grid: the start, the list of tables, the tools, the lines above the rows, the pane
  that opens under them, the line under the grid and the SQL (DESIGN section 3). }

interface

uses
  uExport,
  Classes, SysUtils, Math, Types, uPage, uTheme, uDataSource, uViews, uState, uRowModel, uEdit;

const
  cmOpenShop = 1;
  cmTable = 2;              { S: the table }
  cmBack = 3;
  cmFaceTable = 4;
  cmFaceRecord = 5;
  cmFaceDef = 6;
  cmRefresh = 7;
  cmPanel = 8;
  cmPanelClose = 9;
  cmToggleRef = 10;         { Ref }
  cmLinesMore = 11;
  cmAddFilter = 12;
  cmRemoveFilter = 13;      { N; -1 the find box }
  cmEditFilter = 14;        { N }
  cmRemoveSort = 15;        { N }
  cmPickColumn = 16;        { Ref }
  cmSortUp = 17;
  cmSortDown = 18;
  cmFilterColumn = 19;
  cmPaneClose = 20;
  cmOp = 21;                { N: the operator }
  cmTickValue = 22;         { S: the value; N = 1: NULL }
  cmDateWords = 23;         { S }
  cmOnly = 24;              { Ref, S, N = 1: NULL }
  cmNot = 25;
  cmOpenLink = 26;          { S: the link's key }
  cmOpenRows = 27;          { Ref.Path }
  cmCopy = 28;              { S }
  cmShowAll = 29;           { S }
  cmSqlMore = 30;
  cmNode = 31;              { S: the node; N = 1: it is open }
  cmMoreColumns = 32;       { S }
  cmOneRow = 33;            { Ref.Path }
  cmUseLink = 34;           { N }
  cmRefuseLink = 35;
  cmPrev = 36;
  cmNext = 37;
  cmLookLink = 38;          { S: the node }
  cmDefTable = 39;          { S }
  cmFlipSort = 40;          { N }
  cmAddSort = 41;
  cmSortColumn = 42;        { Ref }
  cmSortWay = 43;           { Ref, N = 1: downwards }
  cmOpenConn = 44;          { N }
  cmAddConn = 45;
  cmEditConn = 46;          { N }
  cmRemoveConn = 47;        { N }
  cmOpenFile = 48;
  cmStopConnect = 49;
  cmStop = 50;
  cmRetry = 51;
  cmClearSort = 52;
  cmSaveView = 55;          { the pane that asks for a name }
  cmSaveNow = 56;
  cmForgetView = 57;
  cmOpenView = 58;          { S: its name }
  cmLinks = 59;             { the page of all links }
  cmHandColumn = 60;        { S: the column here }
  cmHandTable = 61;         { S }
  cmHandTarget = 62;        { S: the column there }
  cmHandUse = 63;
  cmOfferAgain = 64;        { S: the link's key }
  cmLinkByHand = 66;
  cmOnlyWith = 67;          { a related table; ArgRef: the value that is there when there is one; N 1: the lines without }
  cmHandAlso = 68;          { S: a column of the key there; S2: the column here that holds it }
  cmContinue = 69;          { back to what was looked at last }
  cmSchema = 70;            { S: the schema whose list is to open or shut }
  cmAllow = 80;             { ask before changes are allowed }
  cmAllowYes = 81;
  cmLookOnly = 82;
  cmSaveRec = 83;
  cmGiveUp = 84;
  cmNewRec = 85;
  cmDelRec = 86;
  cmDelYes = 87;
  cmEditField = 88;         { N: the column of the table }
  cmFieldOk = 89;
  cmFieldNull = 90;
  cmChoose = 91;            { N: the row of the list }
  cmTakeTheirs = 92;
  cmSaveMine = 93;
  cmBackEdit = 94;
  cmUndo = 95;
  cmRedo = 96;
  cmEditCell = 97;
  cmNullCell = 98;
  cmFieldDefault = 99;
  cmAddAgain = 100;
  cmSeveralLines = 101;
  cmDetails = 102;          { what the server itself said about a refusal }
  cmHelp = 103;
  cmDropLink = 54;          { S: the link's key }
  cmFaceGroup = 160;
  cmGroupAdd = 161;         { Ref: the column }
  cmGroupRemove = 162;      { N }
  cmTotalWay = 163;         { N: Ord(TSummary), for which a column is to be chosen }
  cmTotalAdd = 164;         { Ref; N: Ord(TSummary) }
  cmTotalRemove = 165;      { N }
  cmGroupSort = 166;        { N: the column of the result, from 1 }
  cmGroupRow = 167;         { N: the line }

  cmCalc = 170;             { + Calculated, or an existing one to change (with its ref) }
  cmCalcSave = 171;
  cmCalcInsert = 172;       { S: what goes into the formula where the cursor is }
  cmCalcFuncs = 173;        { the list of all functions }
  cmCalcWord = 174;         { N: the function that takes the place of the word being typed }
  cmExport = 169;           { what is shown, to a CSV or TSV file }
  cmGroupPart = 168;        { N: which of the group columns; S: Ord(TDatePart) }

  GroupsShown = 1000;       { lines of a grouped view }

  cmTab = 150;              { N: the tab }
  cmTabClose = 151;
  cmTabNew = 152;
  cmTabMove = 154;          { a tab dragged: N its place, DropAt the new one }
  cmSameDb = 153;           { N: the tab whose database is wanted again }
  cmMoveSort = 53;          { a drag: N from, DropAt to }

  NotYet = 'comes with a later version';

{ the singular of a table's name, for "order 5012" }
function One(const table: string): string;
function Cut(const s: string; n: Integer): string;
function Thousands(n: Integer): string;
function Rows_(n: Integer): string;          { "1 row", "12 rows" }

type
  { what the start screen offers }
  TStartList = record
    Names, Kinds: array of string;
    Error: string;               { why the last one did not open }
    Connecting: string;          { the one being opened; '' none }
    Last: string;                { what was looked at last time: "orders in Office"; '' nothing }
    Again: array of string;             { databases open in other tabs, and in which }
    AgainTab: array of Integer;
  end;

procedure BuildStart(p: TPage; const list: TStartList);
procedure BuildSideHead(p: TPage; st: TAppState);
procedure BuildSide(p: TPage; st: TAppState; const find: string);
procedure BuildTools(p: TPage; st: TAppState);
procedure BuildLines(p: TPage; st: TAppState);
{ field: where a field for typing a value is wanted; empty: none }
procedure BuildPane(p: TPage; st: TAppState; out field, title: TRect);
procedure BuildValue(p: TPage; st: TAppState);
procedure BuildSql(p: TPage; st: TAppState);
{ the "Group by" view }
procedure BuildGroups(p: TPage; st: TAppState);
function StatusText(st: TAppState): string;

implementation

uses
  uCalc, uCalcFuncs;

function One(const table: string): string;
var
  n: Integer;
begin
  Result := table;
  n := Length(table);
  if (n > 3) and (Copy(table, n - 2, 3) = 'ies') then Result := Copy(table, 1, n - 3) + 'y'
  else if (n > 4) and (Copy(table, n - 3, 4) = 'sses') then Result := Copy(table, 1, n - 2)
  else if (n > 1) and (table[n] = 's') then Result := Copy(table, 1, n - 1);
end;

function Cut(const s: string; n: Integer): string;
var
  u: UnicodeString;
begin
  u := UTF8Decode(s);
  if Length(u) <= n then exit(s);
  Result := UTF8Encode(Copy(u, 1, n - 1)) + '…';
end;

function Thousands(n: Integer): string;
var
  fs: TFormatSettings;
begin
  fs := DefaultFormatSettings;
  fs.ThousandSeparator := ',';
  Result := FormatFloat('#,##0', n, fs);
end;

function Rows_(n: Integer): string;
begin
  if n = 1 then Result := '1 row' else Result := Thousands(n) + ' rows';
end;

procedure Heading(p: TPage; const s: string);
begin
  p.Add(ikText, s, 0, [isHeading]);
  p.NewLine(28);
end;

procedure BuildStart(p: TPage; const list: TStartList);
var
  i, k: Integer;
begin
  p.Clear;
  p.Left_ := S_(60);
  p.X := p.Left_;
  p.Y := S_(50);
  if list.Connecting <> '' then
  begin
    Heading(p, 'CONNECTING');
    p.Add(ikText, 'Connecting to ' + list.Connecting + '…', 0);
    p.Gap(16);
    p.Add(ikButton, 'Stop', cmStopConnect);
    p.NewLine(56);
  end;
  if list.Error <> '' then
  begin
    for k := 0 to High(list.Error.Split(#10)) do
    begin
      p.Add(ikText, Cut(list.Error.Split(#10)[k], 110), 0, [isAccent]);
      p.NewLine(22);
    end;
    p.NewLine(20);
  end;
  if (Length(list.Again) > 0) and (list.Connecting = '') then
  begin
    Heading(p, 'OPEN IN ANOTHER TAB');
    for i := 0 to High(list.Again) do
    begin
      k := p.Add(ikButton, 'Look at ' + Cut(list.Again[i], 50) + ' here too', cmSameDb, [isOn]);
      p.Arg(k, list.AgainTab[i]);
      p.NewLine(32);
    end;
    p.NewLine(24);
  end;
  if (list.Last <> '') and (list.Connecting = '') then
  begin
    p.Add(ikButton, 'Continue where you were: ' + Cut(list.Last, 70), cmContinue, [isOn]);
    p.NewLine(48);
  end;
  p.Add(ikText, 'YOUR DATABASES', 0, [isHeading]);
  p.Gap(16);
  p.Add(ikText, 'mkcalc shows the same list', 0, [isMuted, isSmall]);
  p.NewLine(28);
  if Length(list.Names) = 0 then
  begin
    p.Add(ikText, 'none yet', 0, [isMuted]);
    p.NewLine(34);
  end;
  for i := 0 to High(list.Names) do
  begin
    k := p.Add(ikButton, list.Names[i], cmOpenConn);
    p.Arg(k, i);
    p.Gap(10);
    p.Add(ikText, list.Kinds[i], 0, [isMuted]);
    p.Gap(16);
    k := p.Add(ikButton, 'Change', cmEditConn, [isSmall]);
    p.Arg(k, i);
    p.Gap(4);
    k := p.Add(ikButton, 'Forget', cmRemoveConn, [isSmall]);
    p.Arg(k, i);
    p.NewLine(32);
  end;
  p.Add(ikButton, '+ Add a database', cmAddConn);
  p.Gap;
  p.Add(ikButton, 'Open an SQLite file...', cmOpenFile);
  p.NewLine(56);
  Heading(p, 'NEW HERE?');
  p.Add(ikButton, 'Open the sample shop', cmOpenShop, [isOn]);
  p.Gap;
  p.Add(ikText, 'invented data; nothing you do there can harm anything', 0, [isMuted]);
  p.NewLine(36);
  p.Add(ikButton, 'How to use mkdata', cmHelp);
  p.Gap;
  p.Add(ikText, 'or press F1 at any time', 0, [isMuted]);
  p.Done;
end;

{ above the list: it does not scroll; the find field lies on it }
procedure BuildSideHead(p: TPage; st: TAppState);
begin
  p.Clear;
  p.Left_ := S_(6);
  p.X := p.Left_;
  p.Add(ikText, st.Source.Title, 0);
  p.Done;
end;

procedure BuildSide(p: TPage; st: TAppState; const find: string);
var
  name: string;
  schemas: array of string;
  i, k: Integer;
  kind: TTableKind;
  t: TTableInfo;
  known, shut: Boolean;
  title: string;

  function Wanted(const t: TTableInfo; const schema: string; kind: TTableKind): Boolean;
  begin
    Result := (t.Schema = schema) and (t.Kind = kind) and ((find = '') or (Pos(LowerCase(find), LowerCase(t.Name)) > 0));
  end;

  function Count(const schema: string; kind: TTableKind): Integer;
  var
    name: string;
  begin
    Result := 0;
    for name in st.Source.Tables do
      if Wanted(st.Source.Info(name), schema, kind) then Inc(Result);
  end;

  function Any(const schema: string; kind: TTableKind): Boolean;
  var
    name: string;
  begin
    for name in st.Source.Tables do
      if Wanted(st.Source.Info(name), schema, kind) then exit(True);
    Result := False;
  end;

  procedure List(const schema: string; kind: TTableKind);
  var
    name, shown: string;
    i: Integer;
    t: TTableInfo;
  begin
    for name in st.Source.Tables do
    begin
      t := st.Source.Info(name);
      if not Wanted(t, schema, kind) then continue;
      if schema = '' then shown := name else shown := t.Bare;       { the heading says the schema }
      if st.HasTable and (st.View.Table = name) and (st.SavedName = '') then i := p.Add(ikRow, shown, cmTable, [isOn])
      else i := p.Add(ikRow, shown, cmTable);
      p.Arg(i, 0, name);
      p.NewLine(23);
    end;
  end;

  procedure Head(const text: string; style: TItemStyle);
  begin
    p.Add(ikText, text, 0, style);
    p.NewLine(20);
  end;

begin
  p.Clear;
  p.Left_ := S_(6);
  p.X := p.Left_;
  Head('SAVED VIEWS', [isHeading, isSmall]);
  if Length(st.ViewNames) = 0 then
  begin
    p.Add(ikText, '  none yet', 0, [isMuted, isSmall]);
    p.NewLine(26);
  end
  else
  begin
    for name in st.ViewNames do
      if (find = '') or (Pos(LowerCase(find), LowerCase(name)) > 0) then
      begin
        { the dot: changed since it was saved }
        if (name = st.SavedName) and st.SavedChanged then i := p.Add(ikRow, name + '  •', cmOpenView, [isOn])
        else if name = st.SavedName then i := p.Add(ikRow, name, cmOpenView, [isOn])
        else i := p.Add(ikRow, name, cmOpenView);
        p.Arg(i, 0, name);
        p.NewLine(23);
      end;
    p.NewLine(8);
  end;
  schemas := nil;
  for name in st.Source.Tables do
  begin
    t := st.Source.Info(name);
    if t.Schema = '' then continue;
    known := False;
    for i := 0 to High(schemas) do
      if schemas[i] = t.Schema then known := True;
    if not known then Insert(t.Schema, schemas, Length(schemas));
  end;
  { the usual schema first; its empty headings go when everything is elsewhere }
  for kind := tkTable to tkView do
    if (Length(schemas) = 0) or Any('', kind) then
    begin
      if kind = tkTable then Head('TABLES', [isHeading, isSmall]) else Head('VIEWS', [isHeading, isSmall]);
      List('', kind);
      p.NewLine(8);
    end;
  for i := 0 to High(schemas) do
    if Any(schemas[i], tkTable) or Any(schemas[i], tkView) then
    begin
      { what is searched for shows whether its schema is shut or not }
      shut := (find = '') and (st.ShutSchemas.IndexOf(schemas[i]) >= 0);
      title := schemas[i] + '  (schema)';
      if shut then
      begin
        { shut: say what is inside, and mark it when the table one is looking at is }
        title := title + '  · ' + IntToStr(Count(schemas[i], tkTable) + Count(schemas[i], tkView));
        if st.HasTable and (st.SavedName = '') and (st.Source.Info(st.View.Table).Schema = schemas[i]) then
          k := p.Add(ikRow, title, cmSchema, [isHeading, isSmall, isShut, isOn])
        else k := p.Add(ikRow, title, cmSchema, [isHeading, isSmall, isShut]);
      end
      else if find = '' then k := p.Add(ikRow, title, cmSchema, [isHeading, isSmall, isOpen])
      else k := p.Add(ikRow, title, 0, [isHeading, isSmall, isOpen]);
      p.Arg(k, 0, schemas[i]);
      p.NewLine(22);
      if not shut then
      begin
        List(schemas[i], tkTable);
        if Any(schemas[i], tkView) then
        begin
          Head('  views', [isMuted, isSmall]);
          List(schemas[i], tkView);
        end;
      end;
      p.NewLine(8);
    end;
  p.Done;
end;

{ step 2: what changes data, or why one cannot yet }
procedure BuildEditTools(p: TPage; st: TAppState);
var
  why: string;
  i: Integer;

  procedure Tool(const s: string; cmd: Integer; const no: string; style: TItemStyle = []);
  begin
    if p.X + p.WidthOf(ikButton, s) + S_(12) > p.Width then p.NewLine(30);
    i := p.Add(ikButton, s, cmd, style);
    if no <> '' then p.Refuse(i, s + ': ' + no);
    p.Gap;
  end;

begin
  why := st.Source.WhyNotWritable(st.View.Table);
  p.Gap(16);
  if why = 'this connection is set to look only' then
  begin
    Tool('Allow changes…', cmAllow, '');
    exit;
  end;
  if why <> '' then exit;
  if st.Edit <> nil then
  begin
    Tool('Save record', cmSaveRec, '', [isOn]);
    Tool('Give up changes', cmGiveUp, '');
  end
  else
  begin
    Tool('New record', cmNewRec, '');
    if (st.Rows.Count = 0) or (st.Face in [faDefinition, faGroup]) then Tool('Delete record', cmDelRec, 'there is no record here')
    else Tool('Delete record', cmDelRec, '');
  end;
  if st.Source.CanUndo(False) then Tool('Undo', cmUndo, '');
  if st.Source.CanUndo(True) then Tool('Redo', cmRedo, '');
  Tool('Look only', cmLookOnly, '');
end;

procedure BuildTools(p: TPage; st: TAppState);
const
  Faces: array[faTable..faDefinition] of string = ('Table', 'Record', 'Definition');
var
  f: TFace;
  i: Integer;
begin
  p.Clear;
  p.Y := S_(8);
  i := p.Add(ikButton, '‹ Back', cmBack);
  if not st.CanBack then p.Refuse(i, 'Back: this is where you started');
  p.Gap(10);
  for f := Low(Faces) to High(Faces) do
  begin
    if st.HasTable and (st.Face = f) then i := p.Add(ikButton, Faces[f], cmFaceTable + Ord(f), [isOn])
    else i := p.Add(ikButton, Faces[f], cmFaceTable + Ord(f));
    if not st.HasTable then p.Refuse(i, Faces[f] + ': choose a table first');
    p.Gap(2);
  end;
  if st.HasTable and (st.Face = faGroup) then i := p.Add(ikButton, 'Group', cmFaceGroup, [isOn])
  else i := p.Add(ikButton, 'Group', cmFaceGroup);
  if not st.HasTable then p.Refuse(i, 'Group: choose a table first');
  p.Gap(10);
  if p.X + p.WidthOf(ikButton, 'Save view') + p.WidthOf(ikButton, 'Refresh') + S_(20) > p.Width then p.NewLine(30);
  i := p.Add(ikButton, 'Save view', cmSaveView);
  if not st.HasTable then p.Refuse(i, 'Save view: choose a table first')
  else if st.View.FromTable <> '' then p.Refuse(i, 'Save view: these are the rows behind one record; open the table itself to save a view');
  p.Gap;
  i := p.Add(ikButton, 'Refresh', cmRefresh);
  if not st.HasTable then p.Refuse(i, 'Refresh: choose a table first');
  if st.HasTable then BuildEditTools(p, st);
  p.Done;
end;

{ "oldest first", "A to Z": what upwards and downwards mean for this kind of value }
function WayWords(st: TAppState; const ref: TColRef; desc: Boolean): string;
begin
  case RefKind(st.Source, st.View.Table, ref) of
    dkDate: if desc then Result := 'newest first' else Result := 'oldest first';
    dkInteger, dkDecimal, dkBool: if desc then Result := 'largest first' else Result := 'smallest first';
  else
    if desc then Result := 'Z to A' else Result := 'A to Z';
  end;
end;

function SortWords(st: TAppState; i: Integer): string;
begin
  Result := ColTitle(st.Source, st.View.Order[i].Ref) + ', ' + WayWords(st, st.View.Order[i].Ref, st.View.Order[i].Desc);
  if i > 0 then Result := 'then ' + Result;
end;

function ColumnsWords(st: TAppState): string;
begin
  if st.Source.Related then Result := '+ Columns, related tables' else Result := '+ Columns';
end;

function About(st: TAppState): string;
begin
  if st.Rows.CountExact then Result := '' else Result := 'about ';
end;

procedure BuildLines(p: TPage; st: TAppState);
var
  pass: Integer;
  i, k, own, limit, hidden, shown: Integer;
  t: TTableInfo;
  ref: TColRef;
  text: string;

  { a removable item: on this line, or on the next when all are asked for; else it is counted as hidden }
  function Chip(const s: string; cmd, n: Integer; room: Integer): Integer;
  begin
    Result := -1;
    if p.X + p.WidthOf(ikChip, s) > p.Width - room then
    begin
      { the first one is always shown: "+2 more" alone says nothing }
      if not st.LinesAll and (shown > 0) then
      begin
        Inc(hidden);
        exit;
      end;
      p.NewLine(24);
      p.Gap(20);
    end;
    Result := p.Add(ikChip, s, cmd);
    p.Arg(Result, n);
    p.Gap(6);
    Inc(shown);
  end;

  procedure More(n: Integer);
  begin
    if n > 0 then
    begin
      p.Add(ikButton, '+' + IntToStr(n) + ' more', cmLinesMore);
      p.Gap(6);
    end;
  end;

begin
  p.Clear;
  if not st.HasTable then
  begin
    p.Y := S_(20);
    p.Add(ikText, 'Choose a table to see its rows', 0);
    p.Done;
    exit;
  end;
  if st.Source.Notice <> '' then
  begin
    p.Add(ikText, st.Source.Notice, 0, [isAccent]);
    p.Gap(12);
    p.Add(ikButton, 'Try now', cmRetry);
    p.NewLine(26);
  end;
  if (st.Rows <> nil) and (st.Rows.Problem <> '') then
  begin
    p.Add(ikText, Cut(StringReplace(st.Rows.Problem, #10, ' ', [rfReplaceAll]), 140), 0, [isAccent]);
    p.NewLine(24);
  end;
  if st.Crumb <> '' then
  begin
    p.Add(ikText, st.Crumb, 0, [isAccent]);
    if st.Face = faRecord then
    begin
      p.Gap(20);
      p.Add(ikText, 'row ' + Thousands(st.Row + 1) + ' of ' + Thousands(st.Rows.Count), 0, [isMuted]);
    end;
    p.NewLine(24);
  end;
  t := st.Source.Info(st.View.Table);
  if st.Face = faLinks then
  begin
    p.Add(ikText, 'Links between tables: which number here means which row there', 0);
    p.Done;
    exit;
  end;
  if st.Face = faDefinition then
  begin
    if t.Kind = tkView then text := 'view' else text := 'table';
    if t.Schema <> '' then text := text + ' in schema ' + t.Schema;
    text := TableLabel(st.Source, st.View.Table) + '    ' + text;
    if t.RowsAbout then text := text + '    about ' + Thousands(t.RowCount) + ' rows'
    else if t.RowCount >= 0 then text := text + '    ' + Thousands(t.RowCount) + ' rows';
    p.Add(ikText, text + '    ' + t.Comment, 0);
    if st.Why <> '' then
    begin
      p.NewLine(24);
      p.Add(ikText, st.Why, 0, [isAccent]);
    end;
    p.Done;
    exit;
  end;

  if st.Face = faTable then
  begin
    own := 0;
    for ref in st.View.Columns do
      if (Length(ref.Path) = 0) and (ref.Formula = '') then Inc(own);
    p.Add(ikText, 'Columns', cmPanel, [isMuted]);
    p.Gap;
    p.Add(ikText, TableLabel(st.Source, st.View.Table) + ': ' + IntToStr(own) + ' of ' + IntToStr(Length(t.Columns)), cmPanel);
    p.Gap(12);
    limit := p.WidthOf(ikButton, ColumnsWords(st)) + p.WidthOf(ikButton, '+99 more') + S_(24);
    hidden := 0;
    shown := 0;
    { calculated ones first: their chip is also the way to change them, so it should not be among the "more" }
    for pass := 0 to 1 do
    for i := 0 to High(st.View.Columns) do
    begin
      ref := st.View.Columns[i];
      if (ref.Formula <> '') <> (pass = 0) then continue;
      if (Length(ref.Path) = 0) and (ref.Formula = '') then continue;
      k := Chip(ColTitle(st.Source, ref), cmToggleRef, 0, limit);
      if k >= 0 then
      begin
        p.ArgRef(k, ref);
        { a calculated one is clicked to change its formula }
        if ref.Formula <> '' then p.Words(k, cmCalc) else p.Words(k, cmPanel);
      end;
    end;
    More(hidden);
    if p.X + p.WidthOf(ikButton, ColumnsWords(st)) > p.Width then p.NewLine(24);
    p.Add(ikButton, ColumnsWords(st), cmPanel);
    p.Gap(6);
    if p.X + p.WidthOf(ikButton, '+ Calculated') > p.Width then p.NewLine(24);
    k := p.Add(ikButton, '+ Calculated', cmCalc);
    p.ArgRef(k, ColRef(''));
    p.NewLine(26);
  end;

  p.Add(ikText, 'Filter (WHERE)', cmAddFilter, [isMuted]);
  p.Gap;
  limit := p.WidthOf(ikButton, '+ Filter') + p.WidthOf(ikButton, '+99 more') + p.Measure('99,999 of 99,999 rows') + S_(30);
  hidden := 0;
  shown := 0;
  for i := 0 to High(st.View.Filter) do
  begin
    k := Chip(FilterText(st.Source, st.View.Table, st.View.Filter[i]), cmRemoveFilter, i, limit);
    if k >= 0 then p.Words(k, cmEditFilter);
  end;
  if st.View.AnyText <> '' then
  begin
    Chip('find "' + st.View.AnyText + '"', cmRemoveFilter, -1, limit);
  end;
  More(hidden);
  if (Length(st.View.Filter) = 0) and (st.View.AnyText = '') then
  begin
    p.Add(ikText, 'none, all rows shown', 0);
    p.Gap;
  end;
  if p.X + p.WidthOf(ikButton, '+ Filter') + p.Measure('99,999 of 99,999 rows') + S_(12) > p.Width then p.NewLine(24);
  p.Add(ikButton, '+ Filter', cmAddFilter);
  if (Length(st.View.Filter) > 0) or (st.View.AnyText <> '') then
  begin
    p.Gap;
    if st.Rows.Loading then p.Add(ikText, 'counting…', 0, [isMuted])
    else p.Add(ikText, About(st) + Thousands(st.Rows.Count) + ' of ' + Thousands(st.Rows.TotalCount) + ' rows', 0, [isMuted]);
  end;

  { the sort shares the line when there is room }
  if st.Face = faTable then
  begin
    text := '';
    for i := 0 to High(st.View.Order) do text := text + SortWords(st, i);
    k := p.Measure('Sort (ORDER BY)  ' + text) + p.WidthOf(ikButton, '+ Sort') + S_(90);
    if p.X + k > p.Width then p.NewLine(26) else p.Gap(24);
    p.Add(ikText, 'Sort (ORDER BY)', cmAddSort, [isMuted]);
    p.Gap;
    if Length(st.View.Order) = 0 then
    begin
      p.Add(ikText, 'the order of the key', 0);
      p.Gap;
    end
    else
      for i := 0 to High(st.View.Order) do
      begin
        if p.X + p.WidthOf(ikChip, SortWords(st, i)) + p.GripWidth > p.Width then p.NewLine(26);
        k := p.Add(ikChip, SortWords(st, i), cmRemoveSort);
        p.Arg(k, i);
        p.Words(k, cmFlipSort);
        { with one column there is nothing to put in another order }
        if Length(st.View.Order) > 1 then p.Draggable(k, cmMoveSort);
        p.Gap(6);
      end;
    if p.X + p.WidthOf(ikButton, '+ Sort') > p.Width then p.NewLine(26);
    p.Add(ikButton, '+ Sort', cmAddSort);
    { one column alone has its × }
    if Length(st.View.Order) > 1 then
    begin
      p.Gap(6);
      if p.X + p.WidthOf(ikButton, 'Clear sort') > p.Width then p.NewLine(26);
      p.Add(ikButton, 'Clear sort', cmClearSort);
    end;
    if st.MoreRight then
    begin
      p.Gap(24);
      if p.X + p.Measure('more columns to the right →') > p.Width then p.NewLine(24);
      p.Add(ikText, 'more columns to the right →', 0, [isMuted]);
    end;
  end;
  p.Done;
end;

procedure BuildCalc(p: TPage; st: TAppState; out field, title: TRect); forward;

procedure BuildPane(p: TPage; st: TAppState; out field, title: TRect);
var
  t: TTableInfo;
  kind: TDbKind;
  values: TValueCounts;
  more: Boolean;
  i, k, f, x: Integer;
  op: TFilterOp;
  c: TDbColumn;
  ref: TColRef;
  v: TValueCount;
  s: string;
  w: TView;
  pending: Boolean;

  function Ticked(const value: TDbValue): Boolean;
  var
    j: Integer;
  begin
    Result := False;
    if (f >= 0) and (st.View.Filter[f].Op in [foOneOf, foIs]) then
      for j := 0 to High(st.View.Filter[f].Values) do
        if (st.View.Filter[f].Values[j].State = value.State) and (st.View.Filter[f].Values[j].Text = value.Text) then exit(True);
  end;

  procedure Choice(const text: string; cmd: Integer; const r: TColRef);
  var
    j: Integer;
  begin
    if p.X + p.WidthOf(ikButton, text) > p.Width - S_(12) then p.NewLine(26);
    j := p.Add(ikButton, text, cmd);
    p.ArgRef(j, r);
    p.Gap(4);
  end;

begin
  field := Rect(0, 0, 0, 0);
  title := Rect(0, 0, 0, 0);
  p.Clear;
  p.OnPanel := True;
  case st.Pane of
    pnCalc: BuildCalc(p, st, field, title);
    pnText:
      begin
        s := st.PaneText;
        while s <> '' do
        begin
          k := Length(s);
          while (k > 1) and (p.Measure(Copy(s, 1, k)) > p.Width - S_(30)) do Dec(k);
          if k < Length(s) then
          begin
            x := k;
            while (x > 1) and (s[x] <> ' ') do Dec(x);
            if x > 1 then k := x;
          end;
          p.Add(ikText, Copy(s, 1, k), 0);
          Delete(s, 1, k);
          p.NewLine(22);
        end;
        p.Add(ikButton, 'Close', cmPaneClose);
      end;
    pnSaveView:
      begin
        p.Add(ikText, 'Save this view as', 0, [isHeading]);
        p.Gap(12);
        field := Bounds(p.X, p.Y, S_(240), S_(28));
        p.X := p.X + S_(250);
        p.Add(ikButton, 'Save', cmSaveNow);
        p.Gap;
        if st.SavedName <> '' then
        begin
          p.Add(ikButton, 'Forget "' + Cut(st.SavedName, 24) + '"', cmForgetView);
          p.Gap;
        end;
        p.Add(ikButton, 'Close', cmPaneClose);
        p.NewLine(32);
        p.Add(ikText, 'its columns, filters and sort, kept on this computer; nothing is written into the database', 0, [isMuted]);
        if st.Why <> '' then
        begin
          p.NewLine(24);
          p.Add(ikText, st.Why, 0, [isAccent]);
        end;
      end;
    pnPickColumn:
      begin
        p.Add(ikText, 'Filter by which column?', 0);
        p.NewLine(26);
        t := st.Source.Info(st.View.Table);
        for c in t.Columns do Choice(c.Name, cmPickColumn, ColRef(c.Name));
        for ref in st.View.Columns do
          if (Length(ref.Path) > 0) or (ref.Formula <> '') then Choice(ColTitle(st.Source, ref), cmPickColumn, ref);
        Choice('Close', cmPaneClose, ColRef(''));
      end;
    pnPickSort:
      begin
        p.Add(ikText, 'Sort by which column?', 0);
        p.NewLine(26);
        t := st.Source.Info(st.View.Table);
        for c in t.Columns do Choice(c.Name, cmSortColumn, ColRef(c.Name));
        for ref in st.View.Columns do
          if (Length(ref.Path) > 0) or (ref.Formula <> '') then Choice(ColTitle(st.Source, ref), cmSortColumn, ref);
        Choice('Close', cmPaneClose, ColRef(''));
      end;
    pnSort:
      begin
        p.Add(ikText, 'Sort by ' + ColTitle(st.Source, st.PaneRef), 0, [isHeading]);
        p.Gap(16);
        f := 0;
        for i := 0 to High(st.View.Order) do
          if SameRef(st.View.Order[i].Ref, st.PaneRef) then f := Ord(st.View.Order[i].Desc);
        for i := 0 to 1 do
        begin
          if i = f then k := p.Add(ikButton, WayWords(st, st.PaneRef, i = 1), cmSortWay, [isOn])
          else k := p.Add(ikButton, WayWords(st, st.PaneRef, i = 1), cmSortWay);
          p.ArgRef(k, st.PaneRef);
          p.Arg(k, i);
          p.Gap(4);
        end;
        p.Gap(12);
        p.Add(ikButton, 'Close', cmPaneClose);
      end;
    pnColumnMenu:
      begin
        p.Add(ikText, ColTitle(st.Source, st.PaneRef), 0, [isHeading]);
        p.Gap(16);
        Choice('Sort upwards', cmSortUp, st.PaneRef);
        Choice('Sort downwards', cmSortDown, st.PaneRef);
        Choice('Filter by this column', cmFilterColumn, st.PaneRef);
        if st.PaneRef.Formula <> '' then Choice('Change the formula', cmCalc, st.PaneRef);
        Choice('Hide this column', cmToggleRef, st.PaneRef);
        Choice('Close', cmPaneClose, st.PaneRef);
      end;
    pnFilter:
      begin
        kind := RefKind(st.Source, st.View.Table, st.PaneRef);
        f := st.FilterOn(st.PaneRef);
        p.Add(ikText, ColTitle(st.Source, st.PaneRef), 0, [isHeading]);
        p.Gap(12);
        for op := Low(TFilterOp) to High(TFilterOp) do
        begin
          if (op in [foContains, foNotContains, foStarts]) and (kind <> dkText) then continue;
          if (op in [foLess, foAtMost, foMore, foAtLeast, foBetween]) and (kind in [dkText, dkBool]) then continue;
          if p.X + p.WidthOf(ikButton, OpWords[op], [isSmall]) > p.Width - S_(12) then p.NewLine(22);
          if op = st.PaneOp then k := p.Add(ikButton, OpWords[op], cmOp, [isSmall, isOn])
          else k := p.Add(ikButton, OpWords[op], cmOp, [isSmall]);
          p.Arg(k, Ord(op));
          p.Gap(3);
        end;
        p.NewLine(26);
        if kind = dkDate then
        begin
          for s in TStringArray.Create('today', 'this week', 'this month', 'this year') do
          begin
            k := p.Add(ikButton, s, cmDateWords);
            p.Arg(k, 0, s);
            p.Gap(4);
          end;
          p.NewLine(28);
        end;
        if st.PaneOp = foOneOf then
        begin
          { the values among the rows the other filters leave }
          w := CopyView(st.View);
          if f >= 0 then Delete(w.Filter, f, 1);
          values := st.Source.ValueList(w, st.PaneRef, 50, more, pending);
          if pending then p.Add(ikText, 'Looking for the values…', 0, [isMuted]);
          x := 0;
          for v in values do
          begin
            s := Cut(ShowValue(kind, v.Value), 24) + '  ' + Thousands(v.Count);
            if p.X + S_(190) > p.Width then p.NewLine(23);
            x := p.X;
            if Ticked(v.Value) then k := p.Add(ikCheck, s, cmTickValue, [isOn]) else k := p.Add(ikCheck, s, cmTickValue);
            p.Arg(k, Ord(v.Value.State = dsNull), v.Value.Text);
            p.X := Max(p.X + S_(12), x + S_(190));
          end;
          if more then
          begin
            p.NewLine(23);
            if Length(values) = 0 then
              p.Add(ikText, 'The values are not listed: too much to look through. Choose "is" and type one.', 0, [isMuted])
            else p.Add(ikText, 'the first 50 values; for others choose "is" and type one', 0, [isMuted]);
          end;
          p.NewLine(28);
        end
        else if not (st.PaneOp in [foEmpty, foNotEmpty]) then
        begin
          field := Bounds(p.X, p.Y, S_(240), S_(28));
          p.X := p.X + S_(250);
          if st.PaneOp = foBetween then s := 'type two values, a space between, and press Enter'
          else s := 'type a value and press Enter';
          p.Add(ikText, s, 0, [isMuted]);
          p.NewLine(36);
        end;
        if st.Why <> '' then
        begin
          p.Add(ikText, st.Why, 0, [isAccent]);
          p.NewLine(24);
        end;
        p.Add(ikButton, 'Close', cmPaneClose);
      end;
  end;
  p.Done;
end;

{ the pane of a calculated column: two boxes, what is wrong with what is typed, and what there is to type }
procedure BuildCalc(p: TPage; st: TAppState; out field, title: TRect);
var
  t, other: TTableInfo;
  c: TDbColumn;
  calc: TCalc;
  why, way, table, f: string;
  step: TLinkStep;
  steps: TLinkPath;
  path: TLinkPath;
  l: TLink;
  ref: TColRef;
  w, i, k, inside, from: Integer;
  word: string;
  near: TIntegerDynArray;

  procedure Insert_(const text, what: string);
  var
    k: Integer;
  begin
    if p.X + p.WidthOf(ikButton, text, [isSmall]) > p.Width - S_(12) then p.NewLine(22);
    k := p.Add(ikButton, text, cmCalcInsert, [isSmall]);
    p.Arg(k, 0, what);
    p.Gap(3);
  end;

  function Keyish(const table_, column: string; const info: TTableInfo): Boolean;
  var
    k: Integer;
    x: TLink;
  begin
    Result := False;
    for k := 0 to High(info.Key) do
      if info.Columns[info.Key[k]].Name = column then exit(True);
    for x in st.Source.Links do
      if (x.FromTable = table_) and InCols(x.FromCols, column) then exit(True);
  end;

begin
  field := Rect(0, 0, 0, 0);
  title := Rect(0, 0, 0, 0);
  if st.CalcOld = '' then p.Add(ikText, 'New calculated column', 0, [isHeading])
  else p.Add(ikText, 'Change ' + Cut(st.CalcOld, 30), 0, [isHeading]);
  p.NewLine(28);
  p.Add(ikText, 'Formula', 0);
  p.Gap;
  w := Min(S_(460), p.Width - p.X - S_(12));
  field := Bounds(p.X, p.Y, w, S_(28));
  p.NewLine(34);
  p.Add(ikText, 'Name', 0);
  p.Gap;
  title := Bounds(field.Left, p.Y, S_(200), S_(28));
  p.X := title.Right + S_(10);
  if st.CalcOld = '' then p.Add(ikButton, 'Add column', cmCalcSave) else p.Add(ikButton, 'Change', cmCalcSave);
  p.Gap;
  p.Add(ikButton, 'Close', cmPaneClose);
  p.NewLine(32);

  if st.Why <> '' then p.Add(ikText, st.Why, 0, [isAccent])
  else if Trim(st.CalcFormula) = '' then
    p.Add(ikText, 'for example total - sum(payments.amount), or upper(name); Enter adds it', 0, [isMuted])
  else
  begin
    calc := CompileCalc(st.Source, st.View.Table, st.CalcFormula, why);
    if calc = nil then p.Add(ikText, why, 0, [isAccent])
    else
    begin
      case calc.Kind of
        dkInteger, dkDecimal: why := 'a number';
        dkText: why := 'a text';
        dkBool: why := 'yes or no';
      else
        why := 'a date';
      end;
      p.Add(ikText, 'Good: it gives ' + why + '. Press Enter.', 0, [isMuted]);
      calc.Free;
    end;
  end;
  p.NewLine(24);
  { the function the cursor is in, or those that go with the word being typed }
  CalcAt(st.CalcFormula, st.CalcCursor, inside, from, word);
  near := nil;
  if (Length(word) > 1) and (st.Source.ColumnIndex(st.View.Table, word) < 0) then near := SearchFuncs(word);
  { a word that is a whole name, with its bracket to come, or a part of one }
  if Length(near) > 0 then
  begin
    p.Add(ikText, 'Functions like "' + Cut(word, 16) + '"', 0, [isMuted, isSmall]);
    p.Gap;
    for i := 0 to Min(3, High(near)) do
    begin
      f := FuncSignature(Func(near[i]));
      if p.X + p.WidthOf(ikButton, f, [isSmall]) > p.Width - S_(12) then p.NewLine(22);
      k := p.Add(ikButton, f, cmCalcWord, [isSmall]);
      p.Arg(k, near[i]);
      p.Gap(3);
    end;
    p.NewLine(24);
  end
  else if inside >= 0 then
  begin
    p.Add(ikText, FuncSignature(Func(inside)), 0, [isSmall, isMono]);
    p.Gap;
    p.Add(ikText, Func(inside).Does, 0, [isSmall, isMuted]);
    p.NewLine(24);
  end;

  { what can be typed, to be clicked }
  p.Add(ikText, 'Columns', 0, [isMuted, isSmall]);
  p.Gap;
  t := st.Source.Info(st.View.Table);
  for c in t.Columns do Insert_(c.Name, CalcName(c.Name));
  steps := CalcSteps(st.Source, st.View.Table);
  for step in steps do
  begin
    way := CalcStepName(st.Source, step);
    table := StepTable(st.Source, step);
    other := st.Source.Info(table);
    f := CalcName(way);
    if StepIsOne(st.Source, step) then
    begin
      { the name of the record, and what of it is in the table already }
      if other.NameColumn >= 0 then
        Insert_(way + '.' + other.Columns[other.NameColumn].Name, f + '.' + CalcName(other.Columns[other.NameColumn].Name));
      for ref in st.View.Columns do
        if (ref.Formula = '') and (ref.Summary = suNone) and (Length(ref.Path) = 1) and (ref.Path[0].Link = step.Link)
          and (ref.Path[0].Forward = step.Forward) and
          not ((other.NameColumn >= 0) and (other.Columns[other.NameColumn].Name = ref.Column)) then
          Insert_(way + '.' + ref.Column, f + '.' + CalcName(ref.Column));
    end
    else
    begin
      Insert_('count(' + way + ')', 'count(' + f + ')');
      for i := 0 to High(other.Columns) do
        if (other.Columns[i].Kind in [dkInteger, dkDecimal]) and not Keyish(table, other.Columns[i].Name, other) then
          Insert_('sum(' + way + '.' + other.Columns[i].Name + ')', 'sum(' + f + '.' + CalcName(other.Columns[i].Name) + ')');
    end;
  end;
  p.NewLine(26);
  p.Add(ikText, 'With', 0, [isMuted, isSmall]);
  p.Gap;
  for why in TStringArray.Create('+', '-', '*', '/') do Insert_(why, ' ' + why + ' ');
  Insert_('|| (join texts)', ' || ');
  for why in TStringArray.Create('upper(', 'length(', 'round(', 'if(', 'coalesce(', 'json(') do Insert_(why, why);
  p.Gap(8);
  if p.X + p.WidthOf(ikButton, 'All functions… (F4)', [isSmall]) > p.Width - S_(12) then p.NewLine(22);
  p.Add(ikButton, 'All functions… (F4)', cmCalcFuncs, [isSmall]);
end;

procedure BuildValue(p: TPage; st: TAppState);
var
  ref: TColRef;
  v, pending: TDbValue;
  kind: TDbKind;
  l, l1: TLink;
  s, shown, key, name, what: string;
  i: Integer;

  { on to the next line when it does not fit this one }
  procedure Room(w: Integer);
  begin
    if (p.X > p.Left_) and (p.X + w > p.Width - S_(6)) then p.NewLine(24);
  end;

  procedure Note(const text: string);
  begin
    Room(p.Measure(text));
    p.Add(ikText, text, 0, [isMuted]);
  end;

  procedure Put(const text: string; cmd, n: Integer; const str: string);
  var
    j: Integer;
  begin
    Room(p.WidthOf(ikButton, text));
    j := p.Add(ikButton, text, cmd);
    p.Arg(j, n, str);
    p.ArgRef(j, ref);
    p.Gap(6);
  end;

  procedure Waiting;
  begin
    p.Add(ikText, 'Loading…', 0, [isMuted]);
    p.Gap(16);
    p.Add(ikButton, 'Stop', cmStop);
  end;

begin
  p.Clear;
  if not st.HasTable or (st.Face <> faTable) or (st.Rows.Count = 0) or (Length(st.View.Columns) = 0) then
  begin
    if st.Why <> '' then p.Add(ikText, st.Why, 0, [isAccent])
    else if st.HasTable and (st.Face = faTable) then
    begin
      if st.Rows.Loading then Waiting
      else if st.Rows.Problem <> '' then p.Add(ikText, 'No rows: see above.', 0)
      else if (Length(st.View.Filter) = 0) and (st.View.AnyText = '') then p.Add(ikText, 'There are no rows.', 0)
      else p.Add(ikText, 'No rows match. Take a filter away with its ×.', 0);
    end;
    p.Done;
    exit;
  end;
  ref := st.View.Columns[st.Col];
  v := st.Rows.Value(st.Row, st.Col);
  if v.State = dsPending then
  begin
    Waiting;
    p.Done;
    exit;
  end;
  kind := RefKind(st.Source, st.View.Table, ref);
  shown := ShowValue(kind, v);
  what := ColTitle(st.Source, ref);
  if st.Why <> '' then
  begin
    p.Add(ikText, st.Why, 0, [isAccent]);
    if (st.Detail <> '') and (st.Why <> st.Detail) then
    begin
      p.Gap(12);
      Put('Details', cmDetails, 0, '');
    end;
  end
  else
  begin
    if v.State = dsNull then s := what + ' is NULL (no value)' else s := what + ' = ' + Cut(shown, 70);
    p.Add(ikText, s, 0);
    p.Gap(20);
    { a change waiting on this cell: what is before this is what the database holds }
    if (st.Edit <> nil) and (Length(ref.Path) = 0) and (ref.Formula = '') and (ref.Summary = suNone) and st.Edit.IsKey(st.Rows.RowKey(st.Row))
      and st.Edit.Changed(st.Source.ColumnIndex(st.View.Table, ref.Column), pending) then
    begin
      if pending.State = dsNull then s := 'NULL' else s := Cut(ShowValue(kind, pending), 40);
      Room(p.Measure(EditMark + 'not saved: becomes ' + s));
      p.Add(ikText, EditMark + 'not saved: becomes ' + s, 0, [isAccent]);
      p.Gap(20);
    end;
    if st.LinkAt(ref, l) then
    begin
      if l.Origin = loDeclared then s := 'foreign key: points to ' else s := 'a link you accepted, not declared: points to ';
      Note(s + EndSaid(st.Source, l.ToTable, l.ToCols));
    end
    else if (Length(ref.Path) > 0) and st.Source.FindLink(ref.Path[0].Link, l1) then
      Note('from ' + PathTable(st.Source, st.View.Table, ref.Path) + ', through ' + EndSaid(st.Source, l1.FromTable, l1.FromCols));
  end;
  p.NewLine(24);
  if (ref.Summary = suCount) and (v.Text <> '0') then
    Put('Open the ' + Rows_(StrToIntDef(v.Text, 0)) + ' ›', cmOpenRows, 0, '');
  if (Length(ref.Path) = 0) and (ref.Formula = '') and (ref.Summary = suNone) and (st.Source.WhyNotWritable(st.View.Table) = '')
    and (Copy(v.Text, 1, 9) <> '(binary, ') then
  begin
    Put('Change (F2)', cmEditCell, 0, '');
    if v.State <> dsNull then Put('Set NULL', cmNullCell, 0, '');
  end;
  if Copy(v.Text, 1, 9) = '(binary, ' then
  begin
    p.Done;                                   { bytes are not looked for }
    exit;
  end;
  if v.State = dsNull then
  begin
    Put('Only rows with NULL', cmOnly, 1, '');
    Put('Not NULL', cmNot, 1, '');
  end
  else
  begin
    Put('Only rows with ' + Cut(shown, 24), cmOnly, 0, v.Text);
    Put('Not ' + Cut(shown, 24), cmNot, 0, v.Text);
  end;
  if st.LinkAt(ref, l) and (v.State <> dsNull) and st.FindTarget(l, st.Row, key, name) then
    Put('Open ' + TableLabel(st.Source, l.ToTable) + ' ' + Cut(name, 30) + ' ›', cmOpenLink, 0, LinkKey(l))
  else if (Length(ref.Path) > 0) and (ref.Summary = suNone) and PathIsOne(st.Source, ref.Path) and
    (Length(ref.Path) = 1) and ref.Path[0].Forward and st.Source.FindLink(ref.Path[0].Link, l) and st.FindTarget(l, st.Row, key, name) then
  begin
    Room(p.WidthOf(ikButton, 'Open ' + TableLabel(st.Source, l.ToTable) + ' ' + Cut(name, 30) + ' ›'));
    i := p.Add(ikButton, 'Open ' + TableLabel(st.Source, l.ToTable) + ' ' + Cut(name, 30) + ' ›', cmOpenLink);
    p.Arg(i, 0, LinkKey(l));
    p.Gap(6);
  end;
  if v.State <> dsNull then
  begin
    Put('Copy', cmCopy, 0, v.Text);
    if Length(shown) > 40 then Put('Show all', cmShowAll, 0, v.Text);
  end;
  p.Done;
end;

{ one line; "More" only when there is more than fits it }
{ "Group by": what makes the groups, what is worked out for each, and the lines }
procedure BuildGroups(p: TPage; st: TAppState);
const
  PartButtons: array[dpYear..dpDay] of string = ('year', 'month', 'day');
  WholeWords: array[Boolean] of string = ('day', 'exact time');
var
  t: TTableInfo;
  refs: TColRefs;                 { what can be chosen: the table's columns and those shown beside them }
  ref, x: TColRef;
  lines: TGroupLines;
  more, pending, chosen: Boolean;
  why: string;
  heads: array of string;
  cells: array of array of string;
  figure: array of Boolean;
  widths, lefts: array of Integer;
  nk, n, i, c, k: Integer;
  way: TSummary;
  part: TDatePart;
  timed: Boolean;

  procedure Room(w: Integer);
  begin
    if (p.X > p.Left_) and (p.X + w > p.Width - S_(12)) then p.NewLine(26);
  end;

  function Button(const s: string; cmd: Integer; const style: TItemStyle = []): Integer;
  begin
    Room(p.WidthOf(ikButton, s, style));
    Result := p.Add(ikButton, s, cmd, style);
    p.Gap(4);
  end;

  procedure Chip(const s: string; cmd, at: Integer);
  var
    j: Integer;
  begin
    Room(p.WidthOf(ikChip, s));
    j := p.Add(ikChip, s, cmd);
    p.Arg(j, at);
    p.Gap(4);
  end;

  procedure Label_(const s: string);
  begin
    Room(p.Measure(s) + S_(60));
    p.Add(ikText, s, 0, [isMuted]);
    p.Gap;
  end;

  function Numbers(const r: TColRef; w: TSummary): Boolean;
  var
    kind: TDbKind;
  begin
    kind := RefKind(st.Source, st.View.Table, r);
    if w in [suSum, suAverage] then Result := kind in [dkInteger, dkDecimal]
    else Result := kind <> dkBool;
  end;

  function WayTitle(const t: TGroupTotal): string;
  begin
    Result := SummaryWords[t.How] + ' of ' + ColTitle(st.Source, t.Ref);
  end;

  { one line of the result, its cells under one another; figures stand to the right }
  procedure Line(const texts: array of string; cmd, at: Integer; const style: TItemStyle);
  var
    c, j: Integer;
    s: string;
  begin
    for c := 0 to High(texts) do
    begin
      s := texts[c];
      p.X := lefts[c];
      if figure[c] then p.X := lefts[c] + widths[c] - p.WidthOf(ikText, s, style);
      if (cmd = cmGroupRow) and (c = 0) then j := p.Add(ikLink, s, cmd, style) else j := p.Add(ikText, s, cmd, style);
      if cmd = cmGroupSort then p.Arg(j, c + 1) else p.Arg(j, at);
    end;
  end;

begin
  p.Clear;
  if not st.HasTable then
  begin
    p.Done;
    exit;
  end;
  t := st.Source.Info(st.View.Table);
  refs := nil;
  for i := 0 to High(t.Columns) do Insert(ColRef(t.Columns[i].Name), refs, Length(refs));
  for i := 0 to High(st.View.Columns) do
    if (Length(st.View.Columns[i].Path) > 0) or (st.View.Columns[i].Formula <> '') then
      Insert(st.View.Columns[i], refs, Length(refs));
  nk := Length(st.View.Group);

  p.Y := S_(8);
  Label_('Group by (GROUP BY)');
  for i := 0 to nk - 1 do Chip(GroupTitle(st.Source, st.View, i), cmGroupRemove, i);
  if nk < 3 then
  begin
    if nk > 0 then Label_('and by');
    for ref in refs do
    begin
      chosen := False;
      for x in st.View.Group do
        if SameRef(x, ref) then chosen := True;
      if chosen then continue;
      k := Button(ColTitle(st.Source, ref), cmGroupAdd, [isSmall]);
      p.ArgRef(k, ref);
    end;
  end;
  p.NewLine(30);

  { a date is taken by year, month or day: a line of choices for each }
  for i := 0 to nk - 1 do
    if IsDated(st.Source, st.View.Table, st.View.Group[i], timed) then
    begin
      Label_(ColTitle(st.Source, st.View.Group[i]) + ' by');
      for part := dpYear to dpDay do
      begin
        { a date without a time is already a day }
        if (part = dpDay) and not timed then continue;
        if GroupPart(st.View, i) = part then k := Button(PartButtons[part], cmGroupPart, [isSmall, isOn])
        else k := Button(PartButtons[part], cmGroupPart, [isSmall]);
        p.Arg(k, i, IntToStr(Ord(part)));
      end;
      if GroupPart(st.View, i) = dpWhole then k := Button(WholeWords[timed], cmGroupPart, [isSmall, isOn])
      else k := Button(WholeWords[timed], cmGroupPart, [isSmall]);
      p.Arg(k, i, IntToStr(Ord(dpWhole)));
      p.NewLine(28);
    end;

  if nk = 0 then
  begin
    p.Add(ikText, 'Choose a column: each of its values gets one line, with the number of rows that have it.', 0);
    p.Done;
    exit;
  end;

  Label_('With the number of rows, and');
  for i := 0 to High(st.View.Totals) do Chip(WayTitle(st.View.Totals[i]), cmTotalRemove, i);
  for way := suSum to suLargest do
  begin
    if st.TotalWay = way then k := Button('+ ' + SummaryWords[way], cmTotalWay, [isSmall, isOn])
    else k := Button('+ ' + SummaryWords[way], cmTotalWay, [isSmall]);
    p.Arg(k, Ord(way));
  end;
  p.NewLine(28);
  if st.TotalWay <> suNone then
  begin
    Label_(SummaryWords[st.TotalWay] + ' (' + SummaryTerms[st.TotalWay] + ') of which column?');
    for ref in refs do
      if Numbers(ref, st.TotalWay) then
      begin
        k := Button(ColTitle(st.Source, ref), cmTotalAdd, [isSmall]);
        p.ArgRef(k, ref);
        p.Arg(k, Ord(st.TotalWay));
      end;
    p.NewLine(28);
  end;

  lines := st.Source.Groups(st.View, GroupsShown, more, pending, why);
  if pending then
  begin
    p.Add(ikText, 'Counting the groups…  Esc stops.', 0, [isMuted]);
    p.Done;
    exit;
  end;
  if why <> '' then
  begin
    p.Add(ikText, Cut(StringReplace(why, #10, ' ', [rfReplaceAll]), 160), 0, [isAccent]);
    p.Done;
    exit;
  end;
  n := Length(lines);
  if n = 0 then
  begin
    p.Add(ikText, 'No rows match, so there are no groups.', 0);
    p.Done;
    exit;
  end;
  if more then p.Add(ikText, 'the first ' + Thousands(GroupsShown) + ' groups; a filter narrows them', 0, [isMuted])
  else if n = 1 then p.Add(ikText, '1 group.  Click it to see its rows.', 0, [isMuted])
  else p.Add(ikText, Thousands(n) + ' groups.  Click one to see its rows; click a heading to sort.', 0, [isMuted]);
  p.NewLine(28);

  SetLength(heads, nk + 1 + Length(st.View.Totals));
  SetLength(figure, Length(heads));
  SetLength(widths, Length(heads));
  SetLength(lefts, Length(heads));
  for c := 0 to High(heads) do
  begin
    if c < nk then
    begin
      heads[c] := GroupTitle(st.Source, st.View, c);
      figure[c] := (GroupPart(st.View, c) = dpWhole) and (RefKind(st.Source, st.View.Table, st.View.Group[c]) in [dkInteger, dkDecimal]);
    end
    else if c = nk then
    begin
      heads[c] := 'rows';
      figure[c] := True;
    end
    else
    begin
      heads[c] := WayTitle(st.View.Totals[c - nk - 1]);
      figure[c] := (st.View.Totals[c - nk - 1].How in [suSum, suAverage])
        or (RefKind(st.Source, st.View.Table, st.View.Totals[c - nk - 1].Ref) in [dkInteger, dkDecimal]);
    end;
    if st.View.GroupSort = c + 1 then
      if st.View.GroupDesc then heads[c] := heads[c] + ' ↓' else heads[c] := heads[c] + ' ↑';
  end;
  SetLength(cells, n);
  for i := 0 to n - 1 do
  begin
    SetLength(cells[i], Length(heads));
    for c := 0 to nk - 1 do
      cells[i][c] := Cut(ShowValue(RefKind(st.Source, st.View.Table, st.View.Group[c]), lines[i].Keys[c]), 40);
    for c := 0 to nk - 1 do
      if cells[i][c] = '' then cells[i][c] := '(empty)';        { something to click }
    cells[i][nk] := Thousands(lines[i].Count);
    for c := 0 to High(st.View.Totals) do
    begin
      if st.View.Totals[c].How in [suSum, suAverage] then
        cells[i][nk + 1 + c] := ShowValue(dkDecimal, lines[i].Totals[c])
      else cells[i][nk + 1 + c] := Cut(ShowValue(RefKind(st.Source, st.View.Table, st.View.Totals[c].Ref), lines[i].Totals[c]), 40);
    end;
  end;
  k := p.Left_;
  for c := 0 to High(heads) do
  begin
    widths[c] := p.Measure(heads[c]);
    for i := 0 to n - 1 do widths[c] := Max(widths[c], p.Measure(cells[i][c]));
    lefts[c] := k;
    Inc(k, widths[c] + S_(28));
  end;
  Line(heads, cmGroupSort, 0, [isHeading]);
  p.NewLine(26);
  for i := 0 to n - 1 do
  begin
    Line(cells[i], cmGroupRow, i, []);
    p.NewLine(23);
  end;
  p.Done;
end;

procedure BuildSql(p: TPage; st: TAppState);
var
  sql, line: string;
  room, i, right: Integer;
  long: Boolean;

  { at the right end of the first line, whatever the statement needs }
  procedure ExportButton;
  var
    k: Integer;
  begin
    if not st.HasTable or (st.Face in [faDefinition, faLinks]) then exit;
    p.X := right;
    p.Y := S_(4);
    k := p.Add(ikButton, 'Export…', cmExport, [isSmall]);
    if (st.Face = faGroup) and (Length(st.View.Group) = 0) then p.Refuse(k, 'Export: choose a column to group by first');
  end;

begin
  p.Clear;
  p.OnPanel := True;
  p.Add(ikText, 'SQL', 0, [isSmall, isHeading]);
  p.Gap;
  p.Left_ := p.X;
  right := p.Width - p.WidthOf(ikButton, 'Export…', [isSmall]) - S_(10);
  sql := '';
  if st.HasTable then
    if (st.Face = faGroup) and (Length(st.View.Group) > 0) then sql := st.Source.GroupSqlText(st.View)
    else sql := st.Source.SqlText(st.View);
  if sql = '' then p.Add(ikText, 'none: the made-up data has no database behind it', 0, [isSmall, isMuted])
  else
  begin
    line := StringReplace(sql, #10, ' ', [rfReplaceAll]);
    room := right - p.X - p.WidthOf(ikButton, 'More', [isSmall]) - S_(20);
    long := p.Measure(line, [isSmall, isMono]) > room;
    if st.SqlTall and long then
    begin
      i := 0;
      for line in sql.Split(#10) do
      begin
        if i > 0 then p.NewLine(17);
        p.Add(ikText, line, 0, [isSmall, isMuted, isMono]);
        Inc(i);
      end;
    end
    else
    begin
      while (Length(UTF8Decode(line)) > 8) and (p.Measure(line, [isSmall, isMono]) > room) do line := Cut(line, Length(UTF8Decode(line)) - 4);
      p.Add(ikText, line, 0, [isSmall, isMuted, isMono]);
    end;
    if long then
    begin
      p.X := right - p.WidthOf(ikButton, 'More', [isSmall]) - S_(6);
      p.Y := S_(4);
      if st.SqlTall then p.Add(ikButton, 'Less', cmSqlMore, [isSmall]) else p.Add(ikButton, 'More', cmSqlMore, [isSmall]);
    end;
  end;
  ExportButton;
  p.Done;
end;

function StatusText(st: TAppState): string;
var
  written: Int64;
begin
  if st.Source = nil then exit('Click a database to see its tables');
  if st.Source.Exporting(written) then exit('Exporting… ' + ExportCount(written) + ' rows · Esc stops');
  if st.Source.ExportSaid <> '' then exit(st.Source.ExportSaid);
  if not st.HasTable then exit('Choose a table to see its rows');
  if st.Rows.Loading then Result := 'Waiting for the database… Esc stops'
  else if st.Rows.Count = 0 then Result := 'No rows in ' + TableLabel(st.Source, st.View.Table)
  else if st.Face = faGroup then Result := Rows_(st.Rows.Count) + ' in ' + TableLabel(st.Source, st.View.Table)
  else
  begin
    Result := 'Row ' + Thousands(st.Row + 1) + ' of ' + About(st) + Thousands(st.Rows.Count) + ' in ' + TableLabel(st.Source, st.View.Table);
    if st.Rows.Count < st.Rows.TotalCount then Result := Result + ' (' + Thousands(st.Rows.TotalCount) + ' without the filter)';
  end;
  if st.WhyReadOnly <> '' then Result := Result + '     READ-ONLY · ' + st.WhyReadOnly
  else if st.Source.Writing then Result := Result + '     Saving…'
  else if st.Edit <> nil then Result := Result + '     ' + EditMark + 'Not saved yet · saved when you leave the row'
  else Result := Result + '     Changes allowed · saved when you leave the row';
end;

end.
