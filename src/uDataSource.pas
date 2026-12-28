unit uDataSource;
{$mode objfpc}{$H+}
{ What a source of tables looks like to the program (DESIGN section 7), and what a view of a table is (section 4).
  Nothing here knows SQL or the window.  The value types move to mkdb in M2. }

interface

uses
  Classes, SysUtils;

type
  TDbKind = (dkText, dkInteger, dkDecimal, dkBool, dkDate);
  TDbState = (dsNull, dsFull, dsPending);      { dsPending: asked for, not here yet }

  TDbValue = record
    State: TDbState;
    Text: string;                { the database's own notation }
  end;

  TDbColumn = record
    Name, TypeName: string;
    Kind: TDbKind;
    NotNull, AutoNumber, Unique: Boolean;
    Textual: Boolean;            { holds text, which an exported file quotes; dates and times are not }
    DefaultText, Comment: string;
  end;

  TTableKind = (tkTable, tkView);

  TTableInfo = record
    Name, Comment: string;       { Name is what the table is asked for by: "schema.table" outside the usual schema }
    Schema, Bare: string;        { '' and '' in the usual schema; else the two halves of Name }
    Kind: TTableKind;
    Columns: array of TDbColumn;
    Key: array of Integer;       { columns of the primary key; empty: none }
    Indexed: array of string;    { other indexed columns }
    NameColumn: Integer;         { "the name" of a record; -1 none }
    RowCount: Integer;           { -1 unknown }
    RowsAbout: Boolean;          { RowCount is the server's estimate }
  end;

  TTableDetails = record
    Checks, Triggers: array of string;
    ViewText: string;
    ForeignKeys: array of string;    { in the database's words, where Links does not show them }
    ReferencedBy, Indexes: array of string;
  end;

  TLinkOrigin = (loDeclared, loUser, loSuggested);
  { what becomes of the records that point at one that is deleted.  rfLeft: nothing is declared, they stay as they are }
  TFate = (rfLeft, rfRefused, rfDeleted, rfEmptied);
  TLink = record
    FromTable, ToTable: string;
    FromCols, ToCols: TStringArray;              { pair by pair: orders.customer_id -> customers.id; more for a compound key }
    ToUnique, FromUnique: Boolean;
    Origin: TLinkOrigin;
    Fate: TFate;                                 { of FromTable's records when ToTable's is deleted }
  end;
  TLinks = array of TLink;

  TLinkStep = record
    Link: string;                { LinkKey }
    Forward: Boolean;            { from FromTable to ToTable }
  end;
  TLinkPath = array of TLinkStep;

  TSummary = (suNone, suCount, suSum, suAverage, suSmallest, suLargest);

  { a column as a view sees it: the way there, the column, and how "several" are summed up }
  TColRef = record
    Path: TLinkPath;             { empty: a column of the table itself }
    Column: string;              { '' with suCount }
    Summary: TSummary;
    Formula: string;             { not '': a calculated column (uCalc), and Column is its name }
  end;
  TColRefs = array of TColRef;

  TFilterOp = (foIs, foIsNot, foLess, foAtMost, foMore, foAtLeast, foBetween, foOneOf,
    foContains, foNotContains, foStarts, foEmpty, foNotEmpty);
  TDbValueList = array of TDbValue;
  { a date or time column can be looked at by a part of it: dpWhole the value as it is }
  TDatePart = (dpWhole, dpYear, dpMonth, dpDay);

  TFilterItem = record
    Part: TDatePart;             { not dpWhole: the one value is '2026', '2026-03' or '2026-03-14' }
    Ref: TColRef;
    Op: TFilterOp;
    Values: TDbValueList;
    Words: string;               { 'this month': said in place of the values }
  end;
  TFilterItems = array of TFilterItem;

  TOrderItem = record
    Ref: TColRef;
    Desc: Boolean;
  end;

  { in a grouped view: a number worked out for each group, over one column }
  TGroupTotal = record
    Ref: TColRef;
    How: TSummary;               { suSum, suAverage, suSmallest or suLargest }
  end;

  TView = record
    Table: string;               { what a line is about }
    Columns: TColRefs;
    Order: array of TOrderItem;
    Filter: TFilterItems;
    AnyText: string;             { the find box }
    { set by the program when going there: only the rows reached from one record }
    FromTable, FromKey: string;
    FromPath: TLinkPath;
    { "Group by": the columns whose values make the groups, what is worked out for each, and the order.
      The rows of the view are not changed by it }
    Group: TColRefs;
    GroupParts: array of TDatePart;       { one for each of Group }
    Totals: array of TGroupTotal;
    GroupSort: Integer;          { 0: by the groups' values; else the column of the result, from 1 }
    GroupDesc: Boolean;
  end;

  { one line of a grouped view }
  TGroupLine = record
    Keys: TDbValueList;          { one for each of Group }
    Count: Integer;
    Totals: TDbValueList;        { one for each of Totals }
  end;
  TGroupLines = array of TGroupLine;

  TValueCount = record
    Value: TDbValue;
    Count: Integer;
  end;
  TValueCounts = array of TValueCount;

  TDataSource = class;

  { ---- changing (step 2) ---- }

  TEditChange = record
    Column: Integer;             { of the table, not of the view }
    Value: TDbValue;             { dsNull, or dsFull: the text in the database's own notation }
  end;
  TEditChanges = array of TEditChange;

  { one record as it was shown, with every column of its table.  A source hangs on to what else it needs to tell
    later whether anyone has changed it }
  TRecordShot = class
  public
    Table: string;
    Key: string;                 { as TRowset.RowKey says it; '' for a new one }
    Values: TDbValueList;        { in the order of the table's columns }
    function Copy_: TRecordShot; virtual;
  end;
  TRecordShots = array of TRecordShot;

  TWriteState = (wsSaved, wsConflict, wsGone, wsRefused, wsNotSaved, wsUncertain);
  TWriteWhat = (wwChange, wwAdd, wwDelete, wwUndo, wwRedo);

  { how a write ended }
  TWriteReport = record
    State: TWriteState;
    What: TWriteWhat;
    Table: string;
    Said: string;                { one plain sentence }
    Detail: string;              { the server's own words }
    Column: Integer;             { the one that was refused; -1 not one }
    Theirs: TRecordShot;         { wsConflict: what is there now.  Whoever takes the report frees it }
    Key: string;                 { wsSaved: the record's, '' unknown or deleted }
    NoUndo: string;              { wsSaved: why it cannot be taken back; '' it can }
    Patched: Boolean;            { wsSaved, a change: the rows on the screen already show it }
  end;

  { the rows of a view, in order }
  TRowset = class
  public
    function Count: Integer; virtual; abstract;
    function Loading: Boolean; virtual;                  { nothing has arrived yet: Count says nothing }
    function CountExact: Boolean; virtual;
    { a row as it is now, for changing or deleting it; nil while it is not here, or the source cannot write.
      The caller frees it }
    function Shot(row: Integer): TRecordShot; virtual;
    function Problem: string; virtual;                   { why rows are missing; '' }
    function TotalCount: Integer; virtual; abstract;            { without the filters and the find box }
    function Value(row, col: Integer): TDbValue; virtual; abstract;              { col: of the view's columns }
    function ValueOf(row: Integer; const ref: TColRef): TDbValue; virtual; abstract;
    function RowKey(row: Integer): string; virtual; abstract;
    function FindRow(const key: string): Integer; virtual; abstract;             { -1 not among them }
    { how many relatives the line has along a path that ends in "several" }
    function RelatedCount(row: Integer; const path: TLinkPath): Integer; virtual; abstract;
    { the values of a column among the rows all other filters leave, with their numbers, NULL last }
    function Values(const ref: TColRef; limit: Integer; out more: Boolean): TValueCounts; virtual; abstract;
  end;

  { the records that point, through one link, at those about to be deleted }
  TReferrer = record
    Table, Columns: string;          { the table that points, and by which of its columns }
    Fate: TFate;
    Count: Int64;                    { -1: could not be counted }
  end;
  TReferrers = array of TReferrer;

  { what is written to a file: the rows of the view, or its groups }
  TExportSpec = record
    FileName: string;
    Tab: Boolean;                    { TSV; else CSV }
    Grouped: Boolean;
    Headers: TStringArray;           { one for each column of the file }
    Bools: array of Boolean;         { and whether it holds yes and no, written true and false }
    Texts: array of Boolean;         { or text, which is always quoted }
  end;

  TDataSource = class
  protected
    FExportSaid: string;
  public
    { why a formula function cannot be used with this database; '' it can }
    function CalcLacks(const func: string): string; virtual;
    function Title: string; virtual; abstract;
    function Tables: TStringArray; virtual; abstract;
    function Info(const table: string): TTableInfo; virtual; abstract;
    function Details(const table: string): TTableDetails; virtual; abstract;
    function Links: TLinks; virtual; abstract;                  { declared, and those the user has taken into use }
    procedure UseLink(const link: TLink); virtual; abstract;
    { a few different values of a column, to see what is in it; pending: not known yet }
    function Examples(const table, column: string; out pending: Boolean): string; virtual; abstract;
    procedure DropLink(const key: string); virtual; abstract;   { one that was taken into use; a declared one stays }
    function Rows(const view: TView): TRowset; virtual; abstract;
    { of up to limit different values of the link's column: how many have their row on the other side.
      tried -1: not known yet; 0: could not be tried }
    procedure CheckLink(const link: TLink; limit: Integer; out found, tried: Integer); virtual; abstract;
    { the SQL for what a view shows; '' when the source has none }
    function SqlText(const view: TView): string; virtual;
    { the rows of the view grouped by view.Group, at most limit of them.  pending: not here yet; why: could not be done }
    function Groups(const view: TView; limit: Integer; out more, pending: Boolean; out why: string): TGroupLines; virtual;
    function GroupSqlText(const view: TView): string; virtual;       { '' as SqlText }
    { writes the file, at once or in the background; how it went is then in ExportSaid }
    procedure StartExport(const view: TView; const spec: TExportSpec); virtual;
    function Exporting(out got: Int64): Boolean; virtual;
    property ExportSaid: string read FExportSaid write FExportSaid;
    { links, related columns and suggestions work on this source }
    function Related: Boolean; virtual;
    { the values for a filter's list.  pending: asked for, not here yet }
    function ValueList(const view: TView; const ref: TColRef; limit: Integer; out more, pending: Boolean): TValueCounts; virtual;
    procedure Forget; virtual;                           { what was remembered may have changed }
    function Notice: string; virtual;                    { '' or what is wrong with the connection }
    { answers come later: nothing may be concluded from what is not here yet }
    function Deferred: Boolean; virtual;
    { one for each link that leads to the table of these records (all of one table).  pending: not all counted yet }
    function Referrers(const shots: TRecordShots; out pending: Boolean): TReferrers; virtual;

    { '' the table's records can be changed; else why not, to follow "READ-ONLY ·" }
    function WhyNotWritable(const table: string): string; virtual;
    function WhyColumnNotWritable(const table: string; column: Integer): string; virtual;
    { one write at a time: only when not Writing.  Each ends with a report, at once or later }
    procedure StartChange(shot: TRecordShot; const changes: TEditChanges); virtual;
    procedure StartAdd(const table: string; const changes: TEditChanges); virtual;
    procedure StartDelete(const shots: TRecordShots); virtual;
    procedure StartUndo(redo: Boolean); virtual;
    function CanUndo(redo: Boolean): Boolean; virtual;
    function Writing: Boolean; virtual;
    function TakeReport(out r: TWriteReport): Boolean; virtual;
    procedure AllowChanges(yes: Boolean); virtual;     { the setting of the connection; off to begin with }
    { the record a link leads to from these values, one for each of its columns.  Only for a Deferred source }
    function LookUp(const link: TLink; const values: array of TDbValue; out key, name: string; out pending: Boolean): Boolean; virtual;

    function ColumnIndex(const table, column: string): Integer;
    function FindLink(const key: string; out link: TLink): Boolean;
    function HasTable(const table: string): Boolean;
  end;

{ the part the i'th group column is taken by; none said: as it is }
function GroupPart(const view: TView; i: Integer): TDatePart;
{ '2026-03' of '2026-03-14 10:30'; '' when it is no date written that way }
function PartOf(part: TDatePart; const value: string): string;
{ the first day of it, and the first day after it; False: not such a value }
function PartRange(part: TDatePart; const value: string; out first, after: string): Boolean;

function LinkKey(const l: TLink): string;
function ColList(const cols: TStringArray): string;              { 'order_id,line' }
function InCols(const cols: TStringArray; const column: string): Boolean;
function DbValue(const s: string): TDbValue;
function DbNull: TDbValue;
{ which column is "the name" of a record; -1 none }
function NameColumnOf(const t: TTableInfo): Integer;

{ a value as it goes into a file }
function ExportText(const s: RawByteString; isBool: Boolean): RawByteString;

implementation

uses
  uExport;

function ExportText(const s: RawByteString; isBool: Boolean): RawByteString;
begin
  if not isBool then exit(s);
  if (s = '1') or (s = 't') or (s = 'true') then Result := 'true'
  else if (s = '0') or (s = 'f') or (s = 'false') then Result := 'false'
  else Result := s;
end;

function TDataSource.CalcLacks(const func: string): string;
begin
  Result := '';
end;

procedure TDataSource.StartExport(const view: TView; const spec: TExportSpec);
var
  f: TExportFile;
  r: TRowset;
  lines: TGroupLines;
  more, pending: Boolean;
  why: string;
  i, c, n: Integer;
  h: string;

  procedure Put(const v: TDbValue; col: Integer);
  begin
    f.Cell(ExportText(v.Text, spec.Bools[col]), v.State = dsNull, (col <= High(spec.Texts)) and spec.Texts[col]);
  end;

begin
  try
    f := TExportFile.Create(spec.FileName, spec.Tab);
    try
      for h in spec.Headers do f.Cell(h, False, True);
      f.EndLine;
      if spec.Grouped then
      begin
        lines := Groups(view, MaxInt - 1, more, pending, why);
        if why <> '' then raise Exception.Create(why);
        n := Length(lines);
        for i := 0 to High(lines) do
        begin
          for c := 0 to High(lines[i].Keys) do Put(lines[i].Keys[c], c);
          f.Cell(IntToStr(lines[i].Count), False, False);
          for c := 0 to High(lines[i].Totals) do Put(lines[i].Totals[c], Length(lines[i].Keys) + 1 + c);
          f.EndLine;
        end;
      end
      else
      begin
        r := Rows(view);
        try
          n := r.Count;
          for i := 0 to n - 1 do
          begin
            for c := 0 to High(view.Columns) do Put(r.Value(i, c), c);
            f.EndLine;
          end;
        finally
          r.Free;
        end;
      end;
      f.Done;
      FExportSaid := 'Exported ' + ExportCount(n) + ' rows to ' + spec.FileName;
    finally
      f.Free;
    end;
  except
    on e: Exception do FExportSaid := 'Export failed: ' + e.Message;
  end;
end;

function TDataSource.Exporting(out got: Int64): Boolean;
begin
  got := 0;
  Result := False;
end;

function TRecordShot.Copy_: TRecordShot;
begin
  Result := TRecordShot.Create;
  Result.Table := Table;
  Result.Key := Key;
  Result.Values := Copy(Values);
end;

function TRowset.Shot(row: Integer): TRecordShot;
begin
  Result := nil;
end;

function TDataSource.WhyNotWritable(const table: string): string;
begin
  Result := 'this version only looks';
end;

function TDataSource.WhyColumnNotWritable(const table: string; column: Integer): string;
begin
  Result := '';
end;

procedure TDataSource.StartChange(shot: TRecordShot; const changes: TEditChanges);
begin
end;

procedure TDataSource.StartAdd(const table: string; const changes: TEditChanges);
begin
end;

procedure TDataSource.StartDelete(const shots: TRecordShots);
begin
end;

procedure TDataSource.StartUndo(redo: Boolean);
begin
end;

function TDataSource.CanUndo(redo: Boolean): Boolean;
begin
  Result := False;
end;

function TDataSource.Writing: Boolean;
begin
  Result := False;
end;

function TDataSource.TakeReport(out r: TWriteReport): Boolean;
begin
  r := Default(TWriteReport);
  Result := False;
end;

procedure TDataSource.AllowChanges(yes: Boolean);
begin
end;

function GroupPart(const view: TView; i: Integer): TDatePart;
begin
  if i <= High(view.GroupParts) then Result := view.GroupParts[i] else Result := dpWhole;
end;

function PartOf(part: TDatePart; const value: string): string;
const
  Long_: array[TDatePart] of Integer = (0, 4, 7, 10);
begin
  if part = dpWhole then exit(value);
  if (Length(value) < Long_[part]) then exit('');
  Result := Copy(value, 1, Long_[part]);
end;

function PartRange(part: TDatePart; const value: string; out first, after: string): Boolean;
var
  y, m, d: Integer;
  date: TDateTime;

  function Said(x: TDateTime): string;
  var
    yy, mm, dd: Word;
  begin
    DecodeDate(x, yy, mm, dd);
    Result := Format('%.4d-%.2d-%.2d', [yy, mm, dd]);
  end;

begin
  first := '';
  after := '';
  y := StrToIntDef(Copy(value, 1, 4), 0);
  m := 1;
  d := 1;
  if part in [dpMonth, dpDay] then m := StrToIntDef(Copy(value, 6, 2), 0);
  if part = dpDay then d := StrToIntDef(Copy(value, 9, 2), 0);
  Result := (part <> dpWhole) and (y >= 1) and (y < 9999) and TryEncodeDate(y, m, d, date);
  if not Result then exit;
  first := Said(date);
  case part of
    dpYear: after := Format('%.4d-01-01', [y + 1]);
    dpMonth: if m = 12 then after := Format('%.4d-01-01', [y + 1]) else after := Format('%.4d-%.2d-01', [y, m + 1]);
  else
    after := Said(date + 1);
  end;
end;

function LinkKey(const l: TLink): string;
begin
  Result := l.FromTable + '.' + ColList(l.FromCols) + '>' + l.ToTable + '.' + ColList(l.ToCols);
end;

function ColList(const cols: TStringArray): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(cols) do
  begin
    if i > 0 then Result := Result + ',';
    Result := Result + cols[i];
  end;
end;

function InCols(const cols: TStringArray; const column: string): Boolean;
var
  s: string;
begin
  for s in cols do
    if s = column then exit(True);
  Result := False;
end;

function DbValue(const s: string): TDbValue;
begin
  Result.State := dsFull;
  Result.Text := s;
end;

function DbNull: TDbValue;
begin
  Result.State := dsNull;
  Result.Text := '';
end;

function NameColumnOf(const t: TTableInfo): Integer;
var
  s: string;
  j: Integer;
begin
  for s in TStringArray.Create('name', 'title', 'label', 'description', 'code') do
    for j := 0 to High(t.Columns) do
      if t.Columns[j].Name = s then exit(j);
  for j := 0 to High(t.Columns) do
    if t.Columns[j].Kind = dkText then exit(j);
  Result := -1;
end;

function TRowset.Loading: Boolean;
begin
  Result := False;
end;

function TRowset.CountExact: Boolean;
begin
  Result := True;
end;

function TRowset.Problem: string;
begin
  Result := '';
end;

function TDataSource.SqlText(const view: TView): string;
begin
  Result := '';
end;

function TDataSource.Groups(const view: TView; limit: Integer; out more, pending: Boolean; out why: string): TGroupLines;
begin
  Result := nil;
  more := False;
  pending := False;
  why := 'not possible here';
end;

function TDataSource.GroupSqlText(const view: TView): string;
begin
  Result := '';
end;

function TDataSource.Related: Boolean;
begin
  Result := True;
end;

function TDataSource.ValueList(const view: TView; const ref: TColRef; limit: Integer; out more, pending: Boolean): TValueCounts;
var
  r: TRowset;
begin
  pending := False;
  r := Self.Rows(view);
  try
    Result := r.Values(ref, limit, more);
  finally
    r.Free;
  end;
end;

procedure TDataSource.Forget;
begin
end;

function TDataSource.Notice: string;
begin
  Result := '';
end;

function TDataSource.Referrers(const shots: TRecordShots; out pending: Boolean): TReferrers;
begin
  Result := nil;
  pending := False;
end;

function TDataSource.Deferred: Boolean;
begin
  Result := False;
end;

function TDataSource.LookUp(const link: TLink; const values: array of TDbValue; out key, name: string; out pending: Boolean): Boolean;
begin
  key := '';
  name := '';
  pending := False;
  Result := False;
end;

function TDataSource.ColumnIndex(const table, column: string): Integer;
var
  t: TTableInfo;
  i: Integer;
begin
  t := Info(table);
  for i := 0 to High(t.Columns) do
    if t.Columns[i].Name = column then exit(i);
  Result := -1;
end;

function TDataSource.FindLink(const key: string; out link: TLink): Boolean;
var
  l: TLink;
begin
  for l in Links do
    if LinkKey(l) = key then
    begin
      link := l;
      exit(True);
    end;
  link := Default(TLink);
  Result := False;
end;

function TDataSource.HasTable(const table: string): Boolean;
var
  s: string;
begin
  for s in Tables do
    if s = table then exit(True);
  Result := False;
end;

end.
