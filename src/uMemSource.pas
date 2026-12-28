unit uMemSource;
{$mode objfpc}{$H+}
{ A source held in memory, without SQL and without a server: a small part of the sample shop (tools/mkshop.py).
  It keeps the interface honest and makes the window's checks quick and repeatable. }

interface

uses
  Classes, SysUtils, Math, DateUtils, contnrs, uDataSource;

type
  TMemRow = array of TDbValue;

  TMemTable = class
  public
    Info: TTableInfo;
    Details: TTableDetails;
    Rows: array of TMemRow;
  end;

  TIntList = class
    N: Integer;
    Items: array of Integer;
    procedure Add(v: Integer);
  end;

  TMemSource = class(TDataSource)
  private
    FTables: TFPObjectList;
    FLinks: TLinks;
    FIndexes: TFPHashObjectList;      { 'table.column' -> the rows of each value }
    function Tbl(const name: string): TMemTable;
    function Matches(const table: string; const there: TStringArray; const row: TMemRow; const here: array of Integer): TIntList;
    function IndexOf(const table, column: string): TFPHashObjectList;
    procedure Load;
  private { changing }
    FAllowed, FReported: Boolean;
    FReport: TWriteReport;
    FUndo, FRedo: array of TObject;
    function RowOfKey(t: TMemTable; const key: string): Integer;
    function Refusal(t: TMemTable; row: Integer; const values: TMemRow): string;
    function Referenced(t: TMemTable; row: Integer): string;
    procedure Keep(step: TObject; undoing, redoing: Boolean);
    function KeyOfRow(t: TMemTable; row: Integer): string;
    procedure Ended(what: TWriteWhat; const table, key: string; state: TWriteState; const said: string);
  public
    function WhyNotWritable(const table: string): string; override;
    procedure StartChange(shot: TRecordShot; const changes: TEditChanges); override;
    procedure StartAdd(const table: string; const changes: TEditChanges); override;
    procedure StartDelete(const shots: TRecordShots); override;
    procedure StartUndo(redo: Boolean); override;
    function CanUndo(redo: Boolean): Boolean; override;
    function TakeReport(out r: TWriteReport): Boolean; override;
    function Referrers(const shots: TRecordShots; out pending: Boolean): TReferrers; override;
    procedure AllowChanges(yes: Boolean); override;
    { for the tests: someone else changes a value behind one's back }
    procedure Meddle(const table, key, column, text: string);
    constructor Create;
    destructor Destroy; override;
    function Title: string; override;
    function Tables: TStringArray; override;
    function Info(const table: string): TTableInfo; override;
    function Details(const table: string): TTableDetails; override;
    function Links: TLinks; override;
    procedure UseLink(const link: TLink); override;
    procedure DropLink(const key: string); override;
    function Examples(const table, column: string; out pending: Boolean): string; override;
    function Rows(const view: TView): TRowset; override;
    function Groups(const view: TView; limit: Integer; out more, pending: Boolean; out why: string): TGroupLines; override;
    procedure CheckLink(const link: TLink; limit: Integer; out found, tried: Integer); override;
  end;

{ the order of two values of a column, NULL last }
function CompareValues(const a, b: TDbValue; kind: TDbKind): Integer;

implementation

uses
  uCalc, uCalcFuncs, uViews;

{$I shopdata.inc}

type
  { a step of undo: the records before (nil: it was not there) and after (nil: it was deleted), by their row's place }
  TMemStep = class
    Table: string;
    At: array of Integer;
    Before, After: array of TMemRow;
  end;

type
  TIntArray = array of Integer;

  TMemRowset = class(TRowset)
  private
    FSource: TMemSource;
    FView: TView;
    FBase: TMemTable;
    FAll, FRows: TIntArray;          { row numbers of the base table: before the filters, and shown }
    FCalcs: TStringList;             { the formulas read so far, each with its tree }
    { the rows of the last table of the path that the base row leads to }
    function Reach(baseRow: Integer; const path: TLinkPath; const from: TMemTable; out last: TMemTable): TIntArray;
    function Eval(baseRow: Integer; const ref: TColRef): TDbValue;
    function EvalCalc(baseRow: Integer; const formula: string): TDbValue;
    function KindOf(const ref: TColRef): TDbKind;
    function Passes(baseRow: Integer; const f: TFilterItem): Boolean;
    function PassesText(baseRow: Integer): Boolean;
    function KeyOf(baseRow: Integer): string;
    procedure Sort;
  public
    function Shot(row: Integer): TRecordShot; override;
    destructor Destroy; override;
    constructor Create(source: TMemSource; const view: TView);
    function Count: Integer; override;
    function TotalCount: Integer; override;
    function Value(row, col: Integer): TDbValue; override;
    function ValueOf(row: Integer; const ref: TColRef): TDbValue; override;
    function RowKey(row: Integer): string; override;
    function FindRow(const key: string): Integer; override;
    function RelatedCount(row: Integer; const path: TLinkPath): Integer; override;
    function Values(const ref: TColRef; limit: Integer; out more: Boolean): TValueCounts; override;
  end;

procedure TIntList.Add(v: Integer);
begin
  if N = Length(Items) then SetLength(Items, N * 2 + 2);
  Items[N] := v;
  Inc(N);
end;

function CompareValues(const a, b: TDbValue; kind: TDbKind): Integer;
var
  x, y: Double;
  fs: TFormatSettings;
begin
  { NULL counts as larger than everything, as in PostgreSQL }
  if (a.State = dsNull) or (b.State = dsNull) then
    exit(Ord(a.State = dsNull) - Ord(b.State = dsNull));
  if kind in [dkInteger, dkDecimal, dkBool] then
  begin
    fs := DefaultFormatSettings;
    fs.DecimalSeparator := '.';
    x := StrToFloatDef(a.Text, 0, fs);
    y := StrToFloatDef(b.Text, 0, fs);
    Result := CompareValue(x, y);
  end
  else
    Result := CompareText(a.Text, b.Text);
end;

{ ---- the source ---- }

constructor TMemSource.Create;
begin
  FTables := TFPObjectList.Create(True);
  FIndexes := TFPHashObjectList.Create(True);
  Load;
end;

destructor TMemSource.Destroy;
var
  i: Integer;
begin
  for i := 0 to High(FUndo) do FUndo[i].Free;
  for i := 0 to High(FRedo) do FRedo[i].Free;
  FIndexes.Free;
  FTables.Free;
  inherited Destroy;
end;

procedure TMemSource.Load;
const
  TypeNames: array[TDbKind] of string = ('text', 'integer', 'numeric(12,2)', 'boolean', 'date');
var
  line, flags, ref: string;
  p: TStringArray;
  t: TMemTable;
  c: TDbColumn;
  i, n, nrows: Integer;
  l: TLink;

  procedure Finish;
  begin
    if t = nil then exit;
    SetLength(t.Rows, nrows);
    t.Info.RowCount := nrows;
    t.Info.NameColumn := NameColumnOf(t.Info);
  end;

  procedure NewTable(const name: string; kind: TTableKind);
  begin
    Finish;
    t := TMemTable.Create;
    t.Info.Name := name;
    t.Info.Kind := kind;
    FTables.Add(t);
    nrows := 0;
  end;

begin
  t := nil;
  nrows := 0;
  for line in ShopLines do
  begin
    p := line.Split(#9);
    case p[0] of
      'T':
        begin
          NewTable(p[1], tkTable);
          t.Info.Comment := p[2];
        end;
      'V':
        begin
          NewTable(p[1], tkView);
          t.Details.ViewText := p[2];
        end;
      'C':
        begin
          c := Default(TDbColumn);
          c.Name := p[1];
          case p[2] of
            'i': c.Kind := dkInteger;
            'm': c.Kind := dkDecimal;
            'b': c.Kind := dkBool;
            'd': c.Kind := dkDate;
          else
            c.Kind := dkText;
          end;
          c.Textual := c.Kind = dkText;
          c.TypeName := TypeNames[c.Kind];
          flags := p[3];
          ref := '';
          i := Pos('>', flags);
          if i > 0 then
          begin
            ref := Copy(flags, i + 1, MaxInt);
            flags := Copy(flags, 1, i - 1);
          end;
          c.NotNull := Pos('n', flags) > 0;
          c.Unique := Pos('u', flags) > 0;
          c.Comment := p[4];
          n := Length(t.Info.Columns);
          if Pos('k', flags) > 0 then
          begin
            c.AutoNumber := True;
            SetLength(t.Info.Key, 1);
            t.Info.Key[0] := n;
          end;
          SetLength(t.Info.Columns, n + 1);
          t.Info.Columns[n] := c;
          if ref <> '' then
          begin
            l := Default(TLink);
            l.FromTable := t.Info.Name;
            l.FromCols := [c.Name];
            l.ToTable := Copy(ref, 1, Pos('.', ref) - 1);
            l.ToCols := [Copy(ref, Pos('.', ref) + 1, MaxInt)];
            l.ToUnique := True;           { the sample's foreign keys point at primary keys }
            l.FromUnique := c.Unique;
            l.Origin := loDeclared;
            if l.Origin = loDeclared then l.Fate := rfRefused;
            Insert(l, FLinks, Length(FLinks));
          end;
        end;
      'I': Insert(p[1], t.Info.Indexed, Length(t.Info.Indexed));
      'K': Insert(p[1], t.Details.Checks, Length(t.Details.Checks));
      'G': Insert(p[1], t.Details.Triggers, Length(t.Details.Triggers));
      'R':
        begin
          if nrows = Length(t.Rows) then SetLength(t.Rows, nrows * 2 + 16);
          SetLength(t.Rows[nrows], Length(t.Info.Columns));
          for i := 0 to High(t.Info.Columns) do
            if p[i + 1] = '\N' then t.Rows[nrows][i] := DbNull
            else t.Rows[nrows][i] := DbValue(p[i + 1]);
          Inc(nrows);
        end;
    end;
  end;
  Finish;
end;

function TMemSource.Tbl(const name: string): TMemTable;
var
  i: Integer;
begin
  for i := 0 to FTables.Count - 1 do
    if TMemTable(FTables[i]).Info.Name = name then exit(TMemTable(FTables[i]));
  raise Exception.Create('no table ' + name);
end;

function TMemSource.IndexOf(const table, column: string): TFPHashObjectList;
var
  t: TMemTable;
  i, c: Integer;
  list: TIntList;
begin
  Result := TFPHashObjectList(FIndexes.Find(table + '.' + column));
  if Result <> nil then exit;
  Result := TFPHashObjectList.Create(True);
  FIndexes.Add(table + '.' + column, Result);
  t := Tbl(table);
  c := ColumnIndex(table, column);
  for i := 0 to High(t.Rows) do
    if t.Rows[i][c].State <> dsNull then
    begin
      list := TIntList(Result.Find(t.Rows[i][c].Text));
      if list = nil then
      begin
        list := TIntList.Create;
        Result.Add(t.Rows[i][c].Text, list);
      end;
      list.Add(i);
    end;
end;

function TMemSource.Title: string;
begin
  Result := 'Sample shop';
end;

function TMemSource.Tables: TStringArray;
var
  i: Integer;
begin
  SetLength(Result, FTables.Count);
  for i := 0 to FTables.Count - 1 do Result[i] := TMemTable(FTables[i]).Info.Name;
end;

function TMemSource.Info(const table: string): TTableInfo;
begin
  Result := Tbl(table).Info;
end;

function TMemSource.Details(const table: string): TTableDetails;
begin
  Result := Tbl(table).Details;
end;

function TMemSource.Links: TLinks;
begin
  Result := FLinks;
end;

procedure TMemSource.DropLink(const key: string);
var
  i: Integer;
begin
  for i := High(FLinks) downto 0 do
    if (FLinks[i].Origin <> loDeclared) and (LinkKey(FLinks[i]) = key) then Delete(FLinks, i, 1);
end;

function TMemSource.Examples(const table, column: string; out pending: Boolean): string;
var
  view: TView;
  ref: TColRef;
  values: TValueCounts;
  v: TValueCount;
  more, p: Boolean;
begin
  pending := False;
  Result := '';
  view := Default(TView);
  view.Table := table;
  ref := Default(TColRef);
  ref.Column := column;
  values := ValueList(view, ref, 3, more, p);
  for v in values do
  begin
    if v.Value.State <> dsFull then continue;
    if Result <> '' then Result := Result + ', ';
    Result := Result + v.Value.Text;
  end;
end;

procedure TMemSource.UseLink(const link: TLink);
var
  l: TLink;
begin
  if FindLink(LinkKey(link), l) then exit;
  Insert(link, FLinks, Length(FLinks));
end;

function TMemSource.Rows(const view: TView): TRowset;
begin
  Result := TMemRowset.Create(Self, view);
end;

procedure TMemSource.CheckLink(const link: TLink; limit: Integer; out found, tried: Integer);
var
  from, target: TFPHashObjectList;
  t: TMemTable;
  hits: TIntList;
  seen: TStringList;
  i, k, row: Integer;
  cols: array of Integer;
  values: string;
begin
  found := 0;
  if Length(link.FromCols) = 1 then
  begin
    from := IndexOf(link.FromTable, link.FromCols[0]);
    target := IndexOf(link.ToTable, link.ToCols[0]);
    tried := Min(limit, from.Count);
    for i := 0 to tried - 1 do
      if target.Find(from.NameOfIndex(i)) <> nil then Inc(found);
    exit;
  end;
  { several columns: the different combinations, none with a NULL }
  t := Tbl(link.FromTable);
  cols := nil;
  SetLength(cols, Length(link.FromCols));
  for k := 0 to High(cols) do cols[k] := ColumnIndex(link.FromTable, link.FromCols[k]);
  seen := TStringList.Create;
  try
    seen.Sorted := True;
    seen.Duplicates := dupIgnore;
    for row := 0 to High(t.Rows) do
    begin
      if seen.Count >= limit then break;
      values := '';
      for k := 0 to High(cols) do
      begin
        if t.Rows[row][cols[k]].State <> dsFull then break;
        values := values + t.Rows[row][cols[k]].Text + #31;
        if (k = High(cols)) and (seen.IndexOf(values) < 0) then
        begin
          seen.Add(values);
          hits := Matches(link.ToTable, link.ToCols, t.Rows[row], cols);
          if hits.N > 0 then Inc(found);
          hits.Free;
        end;
      end;
    end;
    tried := seen.Count;
  finally
    seen.Free;
  end;
end;

{ the rows of a table whose columns hold what these cells of a row hold; the caller frees it }
function TMemSource.Matches(const table: string; const there: TStringArray; const row: TMemRow; const here: array of Integer): TIntList;
var
  first: TIntList;
  target: TMemTable;
  i, k, r, c: Integer;
  ok: Boolean;
begin
  Result := TIntList.Create;
  if row[here[0]].State = dsNull then exit;
  first := TIntList(IndexOf(table, there[0]).Find(row[here[0]].Text));
  if first = nil then exit;
  target := Tbl(table);
  for i := 0 to first.N - 1 do
  begin
    r := first.Items[i];
    ok := True;
    for k := 1 to High(there) do
    begin
      c := ColumnIndex(table, there[k]);
      ok := ok and (row[here[k]].State = dsFull) and (target.Rows[r][c].State = dsFull) and (target.Rows[r][c].Text = row[here[k]].Text);
    end;
    if ok then Result.Add(r);
  end;
end;

{ ---- the rows of a view ---- }

function Once(const rows: TIntArray): TIntArray; forward;

{ the grouped view of the made-up data, worked out here as a database would }
function TMemSource.Groups(const view: TView; limit: Integer; out more, pending: Boolean; out why: string): TGroupLines;
type
  TSum = record
    Sum: Double;
    N: Integer;
    Best: TDbValue;
  end;
var
  r: TMemRowset;
  index: TStringList;
  lines: TGroupLines;
  sums: array of array of TSum;
  order: array of Integer;
  keys: TDbValueList;
  fs: TFormatSettings;
  i, k, g, c, x: Integer;
  key: string;
  v: TDbValue;

  function Compare(a, b: Integer): Integer;
  var
    k, col, nk: Integer;

    function Cell(line, col: Integer; out kind: TDbKind): TDbValue;
    begin
      if col < nk then
      begin
        if GroupPart(view, col) = dpWhole then kind := r.KindOf(view.Group[col]) else kind := dkText;
        exit(lines[line].Keys[col]);
      end;
      if col = nk then
      begin
        kind := dkInteger;
        exit(DbValue(IntToStr(lines[line].Count)));
      end;
      kind := r.KindOf(view.Totals[col - nk - 1].Ref);
      if view.Totals[col - nk - 1].How in [suSum, suAverage] then kind := dkDecimal;
      Result := lines[line].Totals[col - nk - 1];
    end;

    function One(col: Integer; desc: Boolean): Integer;
    var
      va, vb: TDbValue;
      kind: TDbKind;
    begin
      va := Cell(a, col, kind);
      vb := Cell(b, col, kind);
      if (va.State = dsNull) or (vb.State = dsNull) then exit(Ord(va.State = dsNull) - Ord(vb.State = dsNull));
      Result := CompareValues(va, vb, kind);
      if desc then Result := -Result;
    end;

  begin
    nk := Length(view.Group);
    Result := 0;
    if view.GroupSort > 0 then Result := One(view.GroupSort - 1, view.GroupDesc);
    for k := 0 to nk - 1 do
    begin
      if Result <> 0 then exit;
      Result := One(k, view.GroupDesc and (view.GroupSort = 0));
    end;
  end;

begin
  Result := nil;
  more := False;
  pending := False;
  why := '';
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  lines := nil;
  sums := nil;
  r := TMemRowset(Rows(view));
  index := TStringList.Create;
  try
    index.Sorted := True;
    index.CaseSensitive := True;
    index.UseLocale := False;
    for i := 0 to r.Count - 1 do
    begin
      SetLength(keys, Length(view.Group));
      key := '';
      for k := 0 to High(view.Group) do
      begin
        keys[k] := r.ValueOf(i, view.Group[k]);
        if (keys[k].State = dsFull) and (GroupPart(view, k) <> dpWhole) then keys[k].Text := PartOf(GroupPart(view, k), keys[k].Text);
        key := key + IntToStr(Ord(keys[k].State)) + keys[k].Text + #1;
      end;
      x := index.IndexOf(key);
      if x >= 0 then g := PtrInt(index.Objects[x])
      else
      begin
        g := Length(lines);
        SetLength(lines, g + 1);
        SetLength(sums, g + 1);
        lines[g].Keys := Copy(keys);
        SetLength(sums[g], Length(view.Totals));
        for k := 0 to High(view.Totals) do sums[g][k].Best := DbNull;
        index.AddObject(key, TObject(PtrInt(g)));
      end;
      Inc(lines[g].Count);
      for k := 0 to High(view.Totals) do
      begin
        v := r.ValueOf(i, view.Totals[k].Ref);
        if v.State <> dsFull then continue;
        Inc(sums[g][k].N);
        case view.Totals[k].How of
          suSum, suAverage: sums[g][k].Sum := sums[g][k].Sum + StrToFloatDef(v.Text, 0, fs);
        else
          if sums[g][k].Best.State = dsNull then sums[g][k].Best := v
          else
          begin
            c := CompareValues(v, sums[g][k].Best, r.KindOf(view.Totals[k].Ref));
            if ((view.Totals[k].How = suSmallest) and (c < 0)) or ((view.Totals[k].How = suLargest) and (c > 0)) then sums[g][k].Best := v;
          end;
        end;
      end;
    end;
    for g := 0 to High(lines) do
    begin
      SetLength(lines[g].Totals, Length(view.Totals));
      for k := 0 to High(view.Totals) do
        if sums[g][k].N = 0 then lines[g].Totals[k] := DbNull
        else if view.Totals[k].How = suAverage then lines[g].Totals[k] := DbValue(FormatFloat('0.00', sums[g][k].Sum / sums[g][k].N, fs))
        else if view.Totals[k].How <> suSum then lines[g].Totals[k] := sums[g][k].Best
        else if r.KindOf(view.Totals[k].Ref) = dkInteger then lines[g].Totals[k] := DbValue(IntToStr(Round(sums[g][k].Sum)))
        else lines[g].Totals[k] := DbValue(FormatFloat('0.00', sums[g][k].Sum, fs));
    end;
    { few lines: put in order one by one }
    SetLength(order, Length(lines));
    for g := 0 to High(lines) do
    begin
      x := g;
      while (x > 0) and (Compare(order[x - 1], g) > 0) do
      begin
        order[x] := order[x - 1];
        Dec(x);
      end;
      order[x] := g;
    end;
    more := Length(lines) > limit;
    if more then SetLength(order, limit);
    SetLength(Result, Length(order));
    for g := 0 to High(order) do Result[g] := lines[order[g]];
  finally
    index.Free;
    r.Free;
  end;
end;

destructor TMemRowset.Destroy;
begin
  FCalcs.Free;
  inherited Destroy;
end;

constructor TMemRowset.Create(source: TMemSource; const view: TView);
var
  i, j, n, origin: Integer;
  from, last: TMemTable;
  ok: Boolean;
  f: TFilterItem;
begin
  FCalcs := TStringList.Create;
  FCalcs.OwnsObjects := True;
  FCalcs.CaseSensitive := True;
  FSource := source;
  FView := view;
  FBase := source.Tbl(view.Table);
  if view.FromTable <> '' then
  begin
    from := source.Tbl(view.FromTable);
    origin := -1;
    for i := 0 to High(from.Rows) do
      if from.Rows[i][from.Info.Key[0]].Text = view.FromKey then origin := i;
    if origin >= 0 then FAll := Once(Reach(origin, view.FromPath, from, last));
  end
  else
  begin
    SetLength(FAll, Length(FBase.Rows));
    for i := 0 to High(FAll) do FAll[i] := i;
  end;
  SetLength(FRows, Length(FAll));
  n := 0;
  for i := 0 to High(FAll) do
  begin
    ok := True;
    for j := 0 to High(view.Filter) do
    begin
      f := view.Filter[j];
      if ok and not Passes(FAll[i], f) then ok := False;
    end;
    if ok and (view.AnyText <> '') then ok := PassesText(FAll[i]);
    if ok then
    begin
      FRows[n] := FAll[i];
      Inc(n);
    end;
  end;
  SetLength(FRows, n);
  Sort;
end;

function TMemRowset.Reach(baseRow: Integer; const path: TLinkPath; const from: TMemTable; out last: TMemTable): TIntArray;
var
  cur, next: TIntList;
  step: TLinkStep;
  link: TLink;
  i, j, k: Integer;
  here, there: TStringArray;
  cols: array of Integer;
  hits: TIntList;
  target: TMemTable;
begin
  last := from;
  cur := TIntList.Create;
  next := TIntList.Create;
  try
    cur.Add(baseRow);
    for step in path do
    begin
      if not FSource.FindLink(step.Link, link) then
      begin
        cur.N := 0;
        break;
      end;
      if step.Forward then
      begin
        here := link.FromCols;
        there := link.ToCols;
        target := FSource.Tbl(link.ToTable);
      end
      else
      begin
        here := link.ToCols;
        there := link.FromCols;
        target := FSource.Tbl(link.FromTable);
      end;
      cols := nil;
      SetLength(cols, Length(here));
      for k := 0 to High(here) do cols[k] := FSource.ColumnIndex(last.Info.Name, here[k]);
      next.N := 0;
      for i := 0 to cur.N - 1 do
      begin
        hits := FSource.Matches(target.Info.Name, there, last.Rows[cur.Items[i]], cols);
        for j := 0 to hits.N - 1 do next.Add(hits.Items[j]);
        hits.Free;
      end;
      cur.N := 0;
      for i := 0 to next.N - 1 do cur.Add(next.Items[i]);
      last := target;
    end;
    SetLength(Result, cur.N);
    for i := 0 to cur.N - 1 do Result[i] := cur.Items[i];
  finally
    cur.Free;
    next.Free;
  end;
end;

{ each row once, in the order first met: through a go-between the same one can be reached twice }
function Once(const rows: TIntArray): TIntArray;
var
  i, j, n: Integer;
  seen: Boolean;
begin
  Result := nil;
  SetLength(Result, Length(rows));
  n := 0;
  for i := 0 to High(rows) do
  begin
    seen := False;
    for j := 0 to n - 1 do seen := seen or (Result[j] = rows[i]);
    if not seen then
    begin
      Result[n] := rows[i];
      Inc(n);
    end;
  end;
  SetLength(Result, n);
end;

function TMemRowset.EvalCalc(baseRow: Integer; const formula: string): TDbValue;
var
  calc: TObject;
  i: Integer;
  why: string;
  fs: TFormatSettings;

  function Number(const v: TDbValue): Double;
  begin
    Result := StrToFloatDef(v.Text, 0, fs);
  end;

  function Said(x: Double; kind: TDbKind; places: Integer = 2): TDbValue;
  begin
    if kind = dkInteger then Result := DbValue(IntToStr(Round(x)))
    else if places = 0 then Result := DbValue(FormatFloat('0', x, fs))
    else Result := DbValue(FormatFloat('0.' + StringOfChar('0', places), x, fs));
  end;

  function YesNo(b: Boolean): TDbValue;
  begin
    if b then Result := DbValue('1') else Result := DbValue('0');
  end;

  function Work(c: TCalc): TDbValue;
  var
    a, b: TDbValue;
    k: Integer;
    x, y: Double;
    cmp: Integer;
    kind: TDbKind;
    values: array of TDbValue;
    kinds: array of TDbKind;
  begin
    Result := DbNull;
    case c.Op of
      coColumn: exit(Eval(baseRow, c.Ref));
      coNumber, coText, coYesNo: exit(DbValue(c.Text));
      coFunction:
        begin
          values := nil;
          kinds := nil;
          SetLength(values, Length(c.Args));
          SetLength(kinds, Length(c.Args));
          for k := 0 to High(c.Args) do
          begin
            values[k] := Work(c.Args[k]);
            kinds[k] := c.Args[k].Kind;
          end;
          exit(FuncValue(c.Name, values, kinds, c.Parts, c.Kind));
        end;
    end;
    a := Work(c.Args[0]);
    if c.Op = coIsNull then exit(YesNo((a.State = dsNull) = (c.Name = 'is')));
    if (c.Name = 'and') or (c.Name = 'or') then
    begin
      { as SQL has it: one side can settle it, even when the other is not known }
      b := Work(c.Args[1]);
      k := Ord(c.Name = 'or');
      if ((a.State <> dsNull) and (a.Text = IntToStr(k))) or ((b.State <> dsNull) and (b.Text = IntToStr(k))) then exit(YesNo(k = 1));
      if (a.State = dsNull) or (b.State = dsNull) then exit;
      exit(YesNo(k = 0));
    end;
    if a.State = dsNull then exit;
    if c.Op = coMinus then exit(Said(-Number(a), c.Kind));
    if c.Op = coNot then exit(YesNo(a.Text <> '1'));
    b := Work(c.Args[1]);
    if b.State = dsNull then exit;
    if c.Name = '||' then exit(DbValue(a.Text + b.Text));
    if (c.Name = '+') or (c.Name = '-') or (c.Name = '*') or (c.Name = '/') then
    begin
      x := Number(a);
      y := Number(b);
      case c.Name[1] of
        '+': Result := Said(x + y, c.Kind);
        '-': Result := Said(x - y, c.Kind);
        '*': Result := Said(x * y, c.Kind);
      else
        if y <> 0 then Result := Said(x / y, dkDecimal, 4);
      end;
      exit;
    end;
    kind := c.Args[0].Kind;
    if kind = dkInteger then kind := c.Args[1].Kind;
    cmp := CompareValues(a, b, kind);
    case c.Name of
      '=': Result := YesNo(cmp = 0);
      '<>': Result := YesNo(cmp <> 0);
      '<': Result := YesNo(cmp < 0);
      '<=': Result := YesNo(cmp <= 0);
      '>': Result := YesNo(cmp > 0);
      '>=': Result := YesNo(cmp >= 0);
    end;
  end;

begin
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  i := FCalcs.IndexOf(formula);
  if i < 0 then
  begin
    calc := CompileCalc(FSource, FBase.Info.Name, formula, why);
    i := FCalcs.AddObject(formula, calc);
  end;
  if FCalcs.Objects[i] = nil then exit(DbNull);
  Result := Work(TCalc(FCalcs.Objects[i]));
end;

function TMemRowset.Eval(baseRow: Integer; const ref: TColRef): TDbValue;
var
  rows: TIntArray;
  last: TMemTable;
  c, i, n: Integer;
  v, best: TDbValue;
  sum: Double;
  fs: TFormatSettings;
  kind: TDbKind;
begin
  if ref.Formula <> '' then exit(EvalCalc(baseRow, ref.Formula));
  if Length(ref.Path) = 0 then
  begin
    c := FSource.ColumnIndex(FBase.Info.Name, ref.Column);
    if c < 0 then exit(DbNull);
    exit(FBase.Rows[baseRow][c]);
  end;
  rows := Reach(baseRow, ref.Path, FBase, last);
  if ref.Summary = suCount then exit(DbValue(IntToStr(Length(Once(rows)))));
  c := FSource.ColumnIndex(last.Info.Name, ref.Column);
  if (c < 0) or (Length(rows) = 0) then exit(DbNull);
  if ref.Summary = suNone then exit(last.Rows[rows[0]][c]);
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  kind := last.Info.Columns[c].Kind;
  sum := 0;
  n := 0;
  best := DbNull;
  for i := 0 to High(rows) do
  begin
    v := last.Rows[rows[i]][c];
    if v.State = dsNull then continue;
    Inc(n);
    if ref.Summary in [suSum, suAverage] then sum := sum + StrToFloatDef(v.Text, 0, fs)
    else if (best.State = dsNull) or ((ref.Summary = suSmallest) and (CompareValues(v, best, kind) < 0))
      or ((ref.Summary = suLargest) and (CompareValues(v, best, kind) > 0)) then best := v;
  end;
  if n = 0 then exit(DbNull);
  case ref.Summary of
    suSum:
      if kind = dkInteger then Result := DbValue(IntToStr(Round(sum)))
      else Result := DbValue(FormatFloat('0.00', sum, fs));
    suAverage: Result := DbValue(FormatFloat('0.00', sum / n, fs));
  else
    Result := best;
  end;
end;

function TMemRowset.KindOf(const ref: TColRef): TDbKind;
var
  table: string;
  step: TLinkStep;
  link: TLink;
  c: Integer;
begin
  if ref.Formula <> '' then exit(RefKind(FSource, FBase.Info.Name, ref));
  if ref.Summary = suCount then exit(dkInteger);
  if ref.Summary in [suSum, suAverage] then exit(dkDecimal);
  table := FBase.Info.Name;
  for step in ref.Path do
    if FSource.FindLink(step.Link, link) then
      if step.Forward then table := link.ToTable else table := link.FromTable;
  c := FSource.ColumnIndex(table, ref.Column);
  if c < 0 then Result := dkText else Result := FSource.Info(table).Columns[c].Kind;
end;

function TMemRowset.Passes(baseRow: Integer; const f: TFilterItem): Boolean;
var
  v, w: TDbValue;
  kind: TDbKind;
  s, t: string;

  function Cmp(i: Integer): Integer;
  begin
    Result := CompareValues(v, f.Values[i], kind);
  end;

begin
  if (f.Part <> dpWhole) and (Length(f.Values) = 1) then
  begin
    v := Eval(baseRow, f.Ref);
    if f.Values[0].State = dsNull then exit(v.State = dsNull);
    exit((v.State = dsFull) and (PartOf(f.Part, v.Text) = f.Values[0].Text));
  end;
  v := Eval(baseRow, f.Ref);
  kind := KindOf(f.Ref);
  case f.Op of
    foEmpty: exit((v.State = dsNull) or (v.Text = ''));
    foNotEmpty: exit((v.State <> dsNull) and (v.Text <> ''));
    foOneOf:
      begin
        for w in f.Values do
          if (w.State = v.State) and ((v.State = dsNull) or (CompareValues(v, w, kind) = 0)) then exit(True);
        exit(False);
      end;
    foIsNot:                                   { NULL is "not it" too: people mean that }
      exit((v.State = dsNull) or (Cmp(0) <> 0));
  end;
  if v.State = dsNull then exit(False);
  case f.Op of
    foIs: Result := Cmp(0) = 0;
    foLess: Result := Cmp(0) < 0;
    foAtMost: Result := Cmp(0) <= 0;
    foMore: Result := Cmp(0) > 0;
    foAtLeast: Result := Cmp(0) >= 0;
    foBetween: Result := (Cmp(0) >= 0) and (Cmp(1) <= 0);
  else
    s := LowerCase(v.Text);
    t := LowerCase(f.Values[0].Text);
    case f.Op of
      foContains: Result := Pos(t, s) > 0;
      foNotContains: Result := Pos(t, s) = 0;
    else
      Result := Copy(s, 1, Length(t)) = t;
    end;
  end;
end;

function TMemRowset.PassesText(baseRow: Integer): Boolean;
var
  ref: TColRef;
  v: TDbValue;
begin
  for ref in FView.Columns do
    if KindOf(ref) = dkText then
    begin
      v := Eval(baseRow, ref);
      if (v.State <> dsNull) and (Pos(LowerCase(FView.AnyText), LowerCase(v.Text)) > 0) then exit(True);
    end;
  Result := False;
end;

function TMemRowset.KeyOf(baseRow: Integer): string;
begin
  if Length(FBase.Info.Key) > 0 then Result := FBase.Rows[baseRow][FBase.Info.Key[0]].Text
  else Result := '#' + IntToStr(baseRow);
end;

procedure TMemRowset.Sort;
var
  keys: array of array of TDbValue;       { per shown row, per sort column }
  kinds: array of TDbKind;
  order, temp: TIntArray;
  i, k: Integer;

  function Before(a, b: Integer): Boolean;
  var
    j, c: Integer;
  begin
    for j := 0 to High(kinds) do
    begin
      c := CompareValues(keys[a][j], keys[b][j], kinds[j]);
      if FView.Order[j].Desc then c := -c;
      if c <> 0 then exit(c < 0);
    end;
    Result := a < b;           { the rows come in the order of their key: that settles ties }
  end;

  procedure Merge(lo, hi: Integer);
  var
    mid, x, y, z: Integer;
  begin
    if hi - lo < 2 then exit;
    mid := (lo + hi) div 2;
    Merge(lo, mid);
    Merge(mid, hi);
    x := lo;
    y := mid;
    for z := lo to hi - 1 do
      if (x < mid) and ((y >= hi) or Before(order[x], order[y])) then
      begin
        temp[z] := order[x];
        Inc(x);
      end
      else
      begin
        temp[z] := order[y];
        Inc(y);
      end;
    for z := lo to hi - 1 do order[z] := temp[z];
  end;

var
  sorted: TIntArray;
begin
  if Length(FView.Order) = 0 then exit;
  SetLength(kinds, Length(FView.Order));
  for k := 0 to High(kinds) do kinds[k] := KindOf(FView.Order[k].Ref);
  SetLength(keys, Length(FRows), Length(kinds));
  SetLength(order, Length(FRows));
  SetLength(temp, Length(FRows));
  for i := 0 to High(FRows) do
  begin
    order[i] := i;
    for k := 0 to High(kinds) do keys[i][k] := Eval(FRows[i], FView.Order[k].Ref);
  end;
  Merge(0, Length(order));
  SetLength(sorted, Length(FRows));
  for i := 0 to High(order) do sorted[i] := FRows[order[i]];
  FRows := sorted;
end;

function TMemRowset.Count: Integer;
begin
  Result := Length(FRows);
end;

function TMemRowset.TotalCount: Integer;
begin
  Result := Length(FAll);
end;

function TMemRowset.Value(row, col: Integer): TDbValue;
begin
  Result := Eval(FRows[row], FView.Columns[col]);
end;

function TMemRowset.ValueOf(row: Integer; const ref: TColRef): TDbValue;
begin
  Result := Eval(FRows[row], ref);
end;

function TMemRowset.RowKey(row: Integer): string;
begin
  Result := KeyOf(FRows[row]);
end;

function TMemRowset.FindRow(const key: string): Integer;
var
  i: Integer;
begin
  for i := 0 to High(FRows) do
    if KeyOf(FRows[i]) = key then exit(i);
  Result := -1;
end;

function TMemRowset.RelatedCount(row: Integer; const path: TLinkPath): Integer;
var
  last: TMemTable;
begin
  Result := Length(Once(Reach(FRows[row], path, FBase, last)));
end;

function TMemRowset.Values(const ref: TColRef; limit: Integer; out more: Boolean): TValueCounts;
var
  seen: TFPHashList;
  list: array of TValueCount;
  i, n, nulls, j: Integer;
  v: TDbValue;
  kind: TDbKind;
  x: TValueCount;
begin
  seen := TFPHashList.Create;
  try
    list := nil;
    n := 0;
    nulls := 0;
    more := False;
    for i := 0 to High(FRows) do
    begin
      v := Eval(FRows[i], ref);
      if v.State = dsNull then
      begin
        Inc(nulls);
        continue;
      end;
      j := PtrInt(seen.Find(v.Text)) - 1;       { stored one up, so that 0 means absent }
      if j < 0 then
      begin
        if n >= limit then
        begin
          more := True;
          continue;
        end;
        if n = Length(list) then SetLength(list, n * 2 + 8);
        list[n].Value := v;
        list[n].Count := 0;
        seen.Add(v.Text, Pointer(PtrInt(n + 1)));
        j := n;
        Inc(n);
      end;
      Inc(list[j].Count);
    end;
    SetLength(list, n);
    kind := KindOf(ref);
    for i := 1 to n - 1 do
    begin
      x := list[i];
      j := i - 1;
      while (j >= 0) and (CompareValues(list[j].Value, x.Value, kind) > 0) do
      begin
        list[j + 1] := list[j];
        Dec(j);
      end;
      list[j + 1] := x;
    end;
    if nulls > 0 then
    begin
      x.Value := DbNull;
      x.Count := nulls;
      Insert(x, list, Length(list));
    end;
    Result := list;
  finally
    seen.Free;
  end;
end;

{ ---- changing: the sample is real enough to try everything on; it is gone when it is closed ---- }

function TMemRowset.Shot(row: Integer): TRecordShot;
var
  i: Integer;
begin
  Result := nil;
  if (row < 0) or (row > High(FRows)) then exit;
  Result := TRecordShot.Create;
  Result.Table := FBase.Info.Name;
  Result.Key := KeyOf(FRows[row]);
  SetLength(Result.Values, Length(FBase.Info.Columns));
  for i := 0 to High(Result.Values) do Result.Values[i] := FBase.Rows[FRows[row]][i];
end;

procedure TMemSource.AllowChanges(yes: Boolean);
begin
  FAllowed := yes;
end;

function TMemSource.WhyNotWritable(const table: string): string;
var
  t: TMemTable;
begin
  t := Tbl(table);
  if t.Info.Kind = tkView then Result := 'a view, made from other tables'
  else if Length(t.Info.Key) = 0 then Result := 'no primary key: nothing tells two equal rows apart'
  else if not FAllowed then Result := 'this connection is set to look only'
  else Result := '';
end;

function TMemSource.RowOfKey(t: TMemTable; const key: string): Integer;
var
  i, c: Integer;
  k: string;
begin
  for i := 0 to High(t.Rows) do
  begin
    k := '';
    for c := 0 to High(t.Info.Key) do
    begin
      if c > 0 then k := k + #31;
      k := k + t.Rows[i][t.Info.Key[c]].Text;
    end;
    if k = key then exit(i);
  end;
  Result := -1;
end;

function Same_(const a, b: TDbValue): Boolean;
begin
  Result := (a.State = b.State) and ((a.State = dsNull) or (a.Text = b.Text));
end;

{ what a database would say about these values; row -1: a new record }
function TMemSource.Refusal(t: TMemTable; row: Integer; const values: TMemRow): string;
var
  i, j: Integer;
  l: TLink;
  list: TIntList;
  x: Double;
  fs: TFormatSettings;
begin
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  for i := 0 to High(t.Info.Columns) do
  begin
    if values[i].State = dsNull then
    begin
      if t.Info.Columns[i].NotNull then exit(t.Info.Columns[i].Name + ' cannot be left empty.');
      continue;
    end;
    if (t.Info.Columns[i].Kind in [dkInteger, dkDecimal]) and not TryStrToFloat(values[i].Text, x, fs) then
      exit(t.Info.Columns[i].Name + ' takes a number.');
    if t.Info.Columns[i].Unique or ((Length(t.Info.Key) = 1) and (t.Info.Key[0] = i)) then
      for j := 0 to High(t.Rows) do
        if (j <> row) and Same_(t.Rows[j][i], values[i]) then exit('Another record already has this ' + t.Info.Columns[i].Name + '.');
  end;
  for l in FLinks do
  begin
    if (l.Origin <> loDeclared) or (l.FromTable <> t.Info.Name) then continue;
    i := ColumnIndex(t.Info.Name, l.FromCols[0]);
    if values[i].State = dsNull then continue;
    list := TIntList(IndexOf(l.ToTable, l.ToCols[0]).Find(values[i].Text));
    if list = nil then exit('There is no record that this ' + l.FromCols[0] + ' could point at.');
  end;
  Result := '';
end;

{ the table that points at this record; '' none }
function TMemSource.Referenced(t: TMemTable; row: Integer): string;
var
  l: TLink;
  v: TDbValue;
begin
  Result := '';
  for l in FLinks do
  begin
    if (l.Origin <> loDeclared) or (l.ToTable <> t.Info.Name) then continue;
    v := t.Rows[row][ColumnIndex(t.Info.Name, l.ToCols[0])];
    if (v.State <> dsNull) and (IndexOf(l.FromTable, l.FromCols[0]).Find(v.Text) <> nil) then exit(l.FromTable);
  end;
end;

function TMemSource.Referrers(const shots: TRecordShots; out pending: Boolean): TReferrers;
var
  l: TLink;
  from: TMemTable;
  r: TReferrer;
  row, k, i, fc, tc: Integer;
  points, doomed, same: Boolean;
begin
  Result := nil;
  pending := False;
  if Length(shots) = 0 then exit;
  for l in FLinks do
  begin
    if l.ToTable <> shots[0].Table then continue;
    from := Tbl(l.FromTable);
    r.Table := l.FromTable;
    r.Columns := string.Join(', ', l.FromCols);
    r.Fate := l.Fate;
    r.Count := 0;
    for row := 0 to High(from.Rows) do
    begin
      points := False;
      doomed := False;
      for k := 0 to High(shots) do
      begin
        same := True;
        for i := 0 to High(l.FromCols) do
        begin
          fc := ColumnIndex(l.FromTable, l.FromCols[i]);
          tc := ColumnIndex(l.ToTable, l.ToCols[i]);
          same := same and (from.Rows[row][fc].State <> dsNull) and (shots[k].Values[tc].State <> dsNull)
            and (from.Rows[row][fc].Text = shots[k].Values[tc].Text);
        end;
        points := points or same;
        { a record that goes anyway is not counted }
        if (l.FromTable = l.ToTable) and (KeyOfRow(from, row) = shots[k].Key) then doomed := True;
      end;
      if points and not doomed then Inc(r.Count);
    end;
    Insert(r, Result, Length(Result));
  end;
end;

procedure TMemSource.Ended(what: TWriteWhat; const table, key: string; state: TWriteState; const said: string);
begin
  FReport := Default(TWriteReport);
  FReport.What := what;
  FReport.Table := table;
  FReport.Key := key;
  FReport.State := state;
  FReport.Said := said;
  FReport.Column := -1;
  FReported := True;
  { what the links are found by has changed }
  if state = wsSaved then FIndexes.Clear;
end;

function TMemSource.TakeReport(out r: TWriteReport): Boolean;
begin
  Result := FReported;
  r := FReport;
  FReported := False;
  FReport := Default(TWriteReport);
end;

procedure TMemSource.Keep(step: TObject; undoing, redoing: Boolean);
var
  i: Integer;
begin
  if undoing then Insert(step, FRedo, Length(FRedo))
  else
  begin
    Insert(step, FUndo, Length(FUndo));
    if not redoing then
    begin
      for i := 0 to High(FRedo) do FRedo[i].Free;
      FRedo := nil;
    end;
  end;
end;

procedure TMemSource.StartChange(shot: TRecordShot; const changes: TEditChanges);
var
  t: TMemTable;
  row, i: Integer;
  now, after: TMemRow;
  why: string;
  step: TMemStep;
begin
  t := Tbl(shot.Table);
  if WhyNotWritable(shot.Table) <> '' then
  begin
    Ended(wwChange, shot.Table, shot.Key, wsRefused, 'This cannot be changed: ' + WhyNotWritable(shot.Table) + '.');
    exit;
  end;
  row := RowOfKey(t, shot.Key);
  if row < 0 then
  begin
    Ended(wwChange, shot.Table, shot.Key, wsGone, 'This record is not there any more.');
    exit;
  end;
  now := t.Rows[row];
  for i := 0 to High(now) do
    if not Same_(now[i], shot.Values[i]) then
    begin
      Ended(wwChange, shot.Table, shot.Key, wsConflict, 'Someone else has changed this record.');
      FReport.Theirs := TRecordShot.Create;
      FReport.Theirs.Table := shot.Table;
      FReport.Theirs.Key := shot.Key;
      FReport.Theirs.Values := Copy(TDbValueList(now));
      exit;
    end;
  after := Copy(now);
  for i := 0 to High(changes) do after[changes[i].Column] := changes[i].Value;
  why := Refusal(t, row, after);
  if why <> '' then
  begin
    Ended(wwChange, shot.Table, shot.Key, wsRefused, why);
    exit;
  end;
  step := TMemStep.Create;
  step.Table := shot.Table;
  step.At := [row];
  step.Before := [Copy(now)];
  step.After := [after];
  t.Rows[row] := Copy(after);
  Keep(step, False, False);
  Ended(wwChange, shot.Table, KeyOfRow(t, row), wsSaved, 'Saved.');
  FReport.Patched := True;
end;

procedure TMemSource.StartAdd(const table: string; const changes: TEditChanges);
var
  t: TMemTable;
  row, i, j: Integer;
  values: TMemRow;
  why: string;
  step: TMemStep;
  most: Int64;
begin
  t := Tbl(table);
  if WhyNotWritable(table) <> '' then
  begin
    Ended(wwAdd, table, '', wsRefused, 'This cannot be changed: ' + WhyNotWritable(table) + '.');
    exit;
  end;
  SetLength(values, Length(t.Info.Columns));
  for i := 0 to High(values) do values[i] := DbNull;
  for i := 0 to High(changes) do values[changes[i].Column] := changes[i].Value;
  for i := 0 to High(t.Info.Columns) do
    if t.Info.Columns[i].AutoNumber and (values[i].State = dsNull) then
    begin
      most := 0;
      for j := 0 to High(t.Rows) do most := Max(most, StrToInt64Def(t.Rows[j][i].Text, 0));
      values[i] := DbValue(IntToStr(most + 1));
    end;
  why := Refusal(t, -1, values);
  if why <> '' then
  begin
    Ended(wwAdd, table, '', wsRefused, why);
    exit;
  end;
  row := Length(t.Rows);
  SetLength(t.Rows, row + 1);
  t.Rows[row] := values;
  t.Info.RowCount := row + 1;
  step := TMemStep.Create;
  step.Table := table;
  step.At := [row];
  step.Before := [nil];
  step.After := [Copy(values)];
  Keep(step, False, False);
  Ended(wwAdd, table, KeyOfRow(t, row), wsSaved, 'Added.');
end;

procedure TMemSource.StartDelete(const shots: TRecordShots);
var
  t: TMemTable;
  i, k, row: Integer;
  who: string;
  step: TMemStep;
begin
  if Length(shots) = 0 then exit;
  t := Tbl(shots[0].Table);
  if WhyNotWritable(shots[0].Table) <> '' then
  begin
    Ended(wwDelete, shots[0].Table, '', wsRefused, 'This cannot be changed: ' + WhyNotWritable(shots[0].Table) + '.');
    exit;
  end;
  step := TMemStep.Create;
  step.Table := shots[0].Table;
  { all or none: each is looked at first }
  for k := 0 to High(shots) do
  begin
    row := RowOfKey(t, shots[k].Key);
    who := '';
    if row >= 0 then
    begin
      who := Referenced(t, row);
      for i := 0 to High(t.Rows[row]) do
        if not Same_(t.Rows[row][i], shots[k].Values[i]) then
        begin
          step.Free;
          Ended(wwDelete, shots[0].Table, shots[k].Key, wsConflict, 'Someone else has changed a record. Nothing was deleted.');
          exit;
        end;
    end;
    if (row < 0) or (who <> '') then
    begin
      step.Free;
      if row < 0 then Ended(wwDelete, shots[0].Table, '', wsGone, 'A record is not there any more. Nothing was deleted.')
      else Ended(wwDelete, shots[0].Table, '', wsRefused, 'Records of ' + who + ' point at this one, so it has to stay. Nothing was deleted.');
      exit;
    end;
    { kept in order of their places, so that they go back where they were }
    i := 0;
    while (i < Length(step.At)) and (step.At[i] < row) do Inc(i);
    Insert(row, step.At, i);
    Insert(Copy(t.Rows[row]), step.Before, i);
  end;
  SetLength(step.After, Length(step.At));
  for i := High(step.At) downto 0 do Delete(t.Rows, step.At[i], 1);
  t.Info.RowCount := Length(t.Rows);
  Keep(step, False, False);
  Ended(wwDelete, step.Table, '', wsSaved, 'Deleted.');
end;

function TMemSource.CanUndo(redo: Boolean): Boolean;
begin
  if redo then Result := Length(FRedo) > 0 else Result := Length(FUndo) > 0;
end;

procedure TMemSource.StartUndo(redo: Boolean);
var
  step: TMemStep;
  t: TMemTable;
  i, j, row: Integer;
  from, to_: array of TMemRow;
  what: TWriteWhat;
  key: string;
begin
  if redo then what := wwRedo else what := wwUndo;
  if not CanUndo(redo) then exit;
  if redo then step := TMemStep(FRedo[High(FRedo)]) else step := TMemStep(FUndo[High(FUndo)]);
  t := Tbl(step.Table);
  if redo then
  begin
    from := step.Before;
    to_ := step.After;
  end
  else
  begin
    from := step.After;
    to_ := step.Before;
  end;
  { only if the records are still as they were left }
  for i := 0 to High(step.At) do
    if from[i] <> nil then
    begin
      row := step.At[i];
      if row > High(t.Rows) then row := -1;
      if row >= 0 then
        for j := 0 to High(from[i]) do
          if not Same_(t.Rows[step.At[i]][j], from[i][j]) then row := -1;
      if row < 0 then
      begin
        Ended(what, step.Table, '', wsConflict, 'The record has been changed since, so this cannot be undone.');
        exit;
      end;
    end;
  key := '';
  for i := High(step.At) downto 0 do
    if (from[i] <> nil) and (to_[i] = nil) then Delete(t.Rows, step.At[i], 1);
  for i := 0 to High(step.At) do
    if from[i] = nil then Insert(Copy(to_[i]), t.Rows, step.At[i])
    else if to_[i] <> nil then t.Rows[step.At[i]] := Copy(to_[i]);
  for i := 0 to High(step.At) do
    if to_[i] <> nil then key := KeyOfRow(t, step.At[i]);
  t.Info.RowCount := Length(t.Rows);
  if redo then
  begin
    SetLength(FRedo, High(FRedo));
    Keep(step, False, True);
  end
  else
  begin
    SetLength(FUndo, High(FUndo));
    Keep(step, True, False);
  end;
  Ended(what, step.Table, key, wsSaved, 'Done.');
end;

function TMemSource.KeyOfRow(t: TMemTable; row: Integer): string;
var
  c: Integer;
begin
  Result := '';
  for c := 0 to High(t.Info.Key) do
  begin
    if c > 0 then Result := Result + #31;
    Result := Result + t.Rows[row][t.Info.Key[c]].Text;
  end;
end;

procedure TMemSource.Meddle(const table, key, column, text: string);
var
  t: TMemTable;
  row: Integer;
begin
  t := Tbl(table);
  row := RowOfKey(t, key);
  if row >= 0 then t.Rows[row][ColumnIndex(table, column)] := DbValue(text);
  FIndexes.Clear;
end;

end.
