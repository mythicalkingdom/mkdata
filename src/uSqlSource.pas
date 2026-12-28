unit uSqlSource;
{$mode objfpc}{$H+}
{ A PostgreSQL or SQLite database as a source of tables (DESIGN sections 7 to 11).  Nothing here waits for the server:
  what is not here yet is asked for on a worker's thread, and Pump, called now and then by the window, takes what has
  come back.  Rows are held a page at a time; a page is found by the row before or after it where one is known. }

interface

uses
  uExport,
  Classes, SysUtils, Math, uDbTypes, uDbSession, uDbCatalog, uSqlText, uDataSource, uViews, uSqlBrowse, uDataWorker,
  uSqlWrite, uWriteWorker;

const
  PageSize = 200;
  CachedPages = 100;
  { a table whose rows cannot be told apart is read in one go, this far }
  UnkeyedLimit = 100000;
  ValuesLimitMs = 3000;

type
  TPumped = (puNothing, puCells, puAll);     { redraw what is in the cells, or everything }

  TSqlTable = class
    Info: TTableInfo;
    Details: TTableDetails;
    Browse: TBrowse;
    Cat: TCatTable;
  end;

  TSqlSource = class(TDataSource)
  private
    FTitle: string;
    FDialect: TSqlDialect;
    FPageWorker, FSideWorker: TWorker;
    FTables: TStringList;              { name, with its TSqlTable }
    FRowsets: TFPList;
    FValues: TStringList;              { statement -> the values it found }
    FAsked: TStringList;               { statement -> its rows: single records and numbers looked up }
    FLinks: TLinks;                    { from the foreign keys of one column }
    FSerial: Integer;
    FPinged: Boolean;
    FChanged: TPumped;
    FStopped: Boolean;
    procedure BuildLinks;
    function Shape(t: TSqlTable; const view: TView; const extra: array of TColRef; shown: Boolean = False): TBrowse;
    function Ask(const sql: string; const params: uDbTypes.TDbValues; out pending: Boolean; grouped: Boolean = False): TObject;
    function Tbl(const name: string): TSqlTable;
    function Rowset(serial: Integer): TObject;
    procedure Changed(what: TPumped);
    procedure LineLost;
    procedure BuildTables(const cat: TCatalog);
    procedure Deliver(job: TJob);
    procedure ClearValues;
  private { changing }
    FConn: TDbConn;
    FPassword: string;
    FAllowed, FReported: Boolean;
    FWriter: TWriteWorker;              { made with the first write }
    FExportWorker: TWorker;             { while a file is written: a connection of its own, so browsing goes on }
    FExportJob: TJob;
    FExportShown: Int64;
    FReport: TWriteReport;
    function TableOfName(const name: string): TSqlTable;
    function ShotOf(t: TSqlTable; const row: TDbRow; const key: string): TRecordShot;
    procedure Send(job: TWriteJob);
    procedure ExportOver;
    procedure Written(job: TWriteJob);
  public
    Ready: Boolean;                    { the tables are known }
    Failure: string;                   { why it could not be opened }
    NeedPassword: Boolean;
    Lost: Boolean;                     { the line is gone; what is shown stays }
    LostSince: TDateTime;
    Tries: Integer;
    RetryAt: QWord;
    CountLimitMs: Integer;
    constructor Create(const aTitle: string; const conn: TDbConn; const password: string);
    destructor Destroy; override;
    function Pump: TPumped;
    function BusyMs: Int64;            { how long the longest running statement has run; -1 none }
    function Idle: Boolean;
    procedure CancelAll;               { Esc }
    procedure RetryNow;

    function Title: string; override;
    function Tables: TStringArray; override;
    function Info(const table: string): TTableInfo; override;
    function Details(const table: string): TTableDetails; override;
    function Links: TLinks; override;
    procedure UseLink(const link: TLink); override;
    procedure DropLink(const key: string); override;
    function Examples(const table, column: string; out pending: Boolean): string; override;
    function Rows(const view: TView): TRowset; override;
    procedure CheckLink(const link: TLink; limit: Integer; out found, tried: Integer); override;
    function SqlText(const view: TView): string; override;
    function Groups(const view: TView; limit: Integer; out more, pending: Boolean; out why: string): TGroupLines; override;
    function GroupSqlText(const view: TView): string; override;
    function CalcLacks(const func: string): string; override;
    procedure StartExport(const view: TView; const spec: TExportSpec); override;
    function Exporting(out got: Int64): Boolean; override;
    function Related: Boolean; override;
    function ValueList(const view: TView; const ref: TColRef; limit: Integer; out more, pending: Boolean): TValueCounts; override;
    procedure Forget; override;
    function Notice: string; override;
    procedure AllowChanges(yes: Boolean); override;
    function WhyNotWritable(const table: string): string; override;
    function WhyColumnNotWritable(const table: string; column: Integer): string; override;
    procedure StartChange(shot: TRecordShot; const changes: TEditChanges); override;
    procedure StartAdd(const table: string; const changes: TEditChanges); override;
    procedure StartDelete(const shots: TRecordShots); override;
    procedure StartUndo(redo: Boolean); override;
    function CanUndo(redo: Boolean): Boolean; override;
    function Writing: Boolean; override;
    function TakeReport(out r: TWriteReport): Boolean; override;
    function Deferred: Boolean; override;
    function Referrers(const shots: TRecordShots; out pending: Boolean): TReferrers; override;
    function LookUp(const link: TLink; const values: array of uDataSource.TDbValue; out key, name: string; out pending: Boolean): Boolean; override;
  end;

implementation

uses
  uCalc;

type
  TCatalogJob = class(TJob)
    Catalog: TCatalog;
    procedure Execute(s: TDbSession); override;
  end;

  TPingJob = class(TJob)
    procedure Execute(s: TDbSession); override;
  end;

  TQueryJob = class(TJob)
    Sql: string;
    Params: uDbTypes.TDbValues;
    Rows: array of TDbRow;
    N, Limit: Integer;
    procedure Take(const row: TDbRow; var stop: Boolean);
    procedure Execute(s: TDbSession); override;
  end;

  TPageJob = class(TQueryJob)
    Page: Integer;
    Reversed: Boolean;
  end;

  TCountJob = class(TQueryJob)
    Total: Boolean;                    { without the filters }
  end;

  TValuesJob = class(TQueryJob)         { the values to tick: given up when the table is too much to look through }
    Key: string;
  end;

  TAskJob = class(TQueryJob)
    Key: string;
  end;

  TCheckJob = class(TAskJob)           { a suggestion against the data: given up after two seconds }
  end;

  TGroupJob = class(TAskJob)           { a grouped view: kept when stopped, so that it does not start over }
  end;

  TExportJob = class(TJob)
    Sql: string;
    Params: uDbTypes.TDbValues;
    Spec: TExportSpec;
    N: Int64;                          { rows written so far }
    Stopping: Boolean;
    FFile: TExportFile;
    FWrong: string;
    procedure Take(const row: TDbRow; var stop: Boolean);
    procedure Execute(s: TDbSession); override;
  end;

  TSqlShot = class(TRecordShot)
    Raw: TDbRow;                       { as read; a binary column only with its size }
    function Copy_: TRecordShot; override;
  end;

  TAskEntry = class
    Pending: Boolean;
    Error: string;
    Rows: array of TDbRow;
  end;

  TValuesEntry = class
    Values: TValueCounts;
    Pending, More: Boolean;
  end;

  TPageData = record
    Have, Pending: Boolean;
    Rows: array of TDbRow;
    First, Last: uDbTypes.TDbValues;   { the sort values of its ends; nil unknown }
    Used: Int64;
  end;

  TSqlRowset = class(TRowset)
  private
    FSource: TSqlSource;
    FTable: TSqlTable;
    FBrowse: TBrowse;                  { the table, shaped to hold what the view needs }
    FView: TView;
    FSerial: Integer;
    FSort: TSort;
    FPageSize: Integer;
    FPages: array of TPageData;
    FCached: Integer;
    FClock: Int64;
    FExact, FTotal, FEstimate, FSeen: Int64;    { -1 unknown }
    FAnswered, FFiltered, FStopped: Boolean;
    FProblem: string;
    FRefused: Integer;
    procedure AskCount(total: Boolean);
    procedure Request(page: Integer; urgent: Boolean);
    procedure TakePage(job: TPageJob);
    function AnchorOf(const row: TDbRow): uDbTypes.TDbValues;
  public
    constructor Create(source: TSqlSource; table: TSqlTable; const view: TView);
    destructor Destroy; override;
    function Count: Integer; override;
    function TotalCount: Integer; override;
    function Loading: Boolean; override;
    function CountExact: Boolean; override;
    function Problem: string; override;
    function Value(row, col: Integer): uDataSource.TDbValue; override;
    function Shot(row: Integer): TRecordShot; override;
    procedure Patch(const oldKey: string; const after: TDbRow);
    function ValueOf(row: Integer; const ref: TColRef): uDataSource.TDbValue; override;
    function RowKey(row: Integer): string; override;
    function FindRow(const key: string): Integer; override;
    function RelatedCount(row: Integer; const path: TLinkPath): Integer; override;
    function Values(const ref: TColRef; limit: Integer; out more: Boolean): TValueCounts; override;
  end;

function SourceKind(k: uDbTypes.TDbKind): uDataSource.TDbKind;
begin
  case k of
    uDbTypes.dkInteger: Result := uDataSource.dkInteger;
    uDbTypes.dkDecimal, uDbTypes.dkFloat: Result := uDataSource.dkDecimal;
    uDbTypes.dkBool: Result := uDataSource.dkBool;
    uDbTypes.dkDate: Result := uDataSource.dkDate;
  else
    Result := uDataSource.dkText;
  end;
end;

{ ---- jobs, run on a worker's thread ---- }

procedure TCatalogJob.Execute(s: TDbSession);
begin
  Catalog := ReadCatalog(s);
end;

procedure TPingJob.Execute(s: TDbSession);
begin
  s.Exec('select 1');
end;

{ on the export worker's thread, one row after another: nothing is held }
procedure TExportJob.Take(const row: TDbRow; var stop: Boolean);
var
  i, k: Integer;
  value: RawByteString;
begin
  try
    for i := 0 to High(row) do
    begin
      value := row[i].Text;
      if (row[i].Kind = uDbTypes.dkBinary) and (row[i].State <> uDbTypes.dsNull) then
      begin
        value := '\x';
        for k := 1 to Length(row[i].Text) do value := value + LowerCase(IntToHex(Ord(row[i].Text[k]), 2));
      end;
      FFile.Cell(ExportText(value, (i <= High(Spec.Bools)) and Spec.Bools[i]), row[i].State = uDbTypes.dsNull,
        (i <= High(Spec.Texts)) and Spec.Texts[i]);
    end;
    FFile.EndLine;
    Inc(N);
  except
    on e: Exception do FWrong := e.Message;       { a full disk: not through the client library }
  end;
  stop := Stopping or (FWrong <> '');
end;

procedure TExportJob.Execute(s: TDbSession);
var
  cols: TDbResultColumns;
  h: string;
begin
  FFile := TExportFile.Create(Spec.FileName, Spec.Tab);
  try
    for h in Spec.Headers do FFile.Cell(h, False, True);
    FFile.EndLine;
    if not Stopping then s.Run(Sql, Params, @Take, cols);
    if FWrong <> '' then raise Exception.Create(FWrong);
    if Stopping then raise Exception.Create('stopped');
    FFile.Done;
  finally
    FreeAndNil(FFile);
  end;
end;

procedure TQueryJob.Take(const row: TDbRow; var stop: Boolean);
begin
  if N = Length(Rows) then SetLength(Rows, N * 2 + 64);
  Rows[N] := Copy(row);
  Inc(N);
  stop := (Limit > 0) and (N >= Limit);
end;

procedure TQueryJob.Execute(s: TDbSession);
var
  cols: TDbResultColumns;
begin
  N := 0;
  s.Run(Sql, Params, @Take, cols);
  SetLength(Rows, N);
end;

{ ---- the source ---- }

constructor TSqlSource.Create(const aTitle: string; const conn: TDbConn; const password: string);
var
  job: TCatalogJob;
begin
  FTitle := aTitle;
  FConn := conn;
  FPassword := password;
  case conn.Kind of
    skPostgres: FDialect := sdPostgres;
    skMysql: FDialect := sdMysql;
  else
    FDialect := sdSqlite;
  end;
  FTables := TStringList.Create;
  FTables.OwnsObjects := True;
  FTables.CaseSensitive := True;
  FRowsets := TFPList.Create;
  FValues := TStringList.Create;
  FValues.OwnsObjects := True;
  FValues.CaseSensitive := True;
  FValues.Sorted := True;
  FAsked := TStringList.Create;
  FAsked.OwnsObjects := True;
  FAsked.CaseSensitive := True;
  FAsked.Sorted := True;
  CountLimitMs := 10000;
  FPageWorker := TWorker.Create(conn, password);
  FSideWorker := TWorker.Create(conn, password);
  job := TCatalogJob.Create;
  FPageWorker.Add(job);
end;

destructor TSqlSource.Destroy;
begin
  if FPageWorker <> nil then FPageWorker.Stop;
  if FWriter <> nil then FWriter.Stop;
  if FExportWorker <> nil then
  begin
    TExportJob(FExportJob).Stopping := True;
    FExportWorker.Stop;
  end;
  if FSideWorker <> nil then FSideWorker.Stop;
  FValues.Free;
  FAsked.Free;
  FRowsets.Free;
  FTables.Free;
  FReport.Theirs.Free;
  inherited Destroy;
end;

procedure TSqlSource.Changed(what: TPumped);
begin
  if what > FChanged then FChanged := what;
end;

procedure TSqlSource.LineLost;
const
  Delays: array[0..4] of Integer = (1, 2, 5, 10, 30);
begin
  if Lost and (GetTickCount64 < RetryAt) then exit;    { already counted }
  if not Lost then
  begin
    Lost := True;
    Tries := 0;
    LostSince := Now;
  end;
  Inc(Tries);
  RetryAt := GetTickCount64 + 1000 * Delays[Min(Tries, 5) - 1];
  FPinged := False;
  Changed(puAll);
end;

procedure TSqlSource.RetryNow;
begin
  RetryAt := GetTickCount64;
end;

procedure TSqlSource.BuildTables(const cat: TCatalog);
var
  c: TCatTable;
  t: TSqlTable;
  i, k: Integer;
  name: string;
  col: uDataSource.TDbColumn;
  b: TBrowseColumn;
begin
  FTables.Clear;
  for c in cat do
  begin
    if c.Current then name := c.Name else name := c.Schema + '.' + c.Name;
    t := TSqlTable.Create;
    t.Info.Name := name;
    if not c.Current then
    begin
      t.Info.Schema := c.Schema;
      t.Info.Bare := c.Name;
    end;
    t.Info.Comment := c.Comment;
    if c.IsView then t.Info.Kind := tkView else t.Info.Kind := tkTable;
    t.Info.RowCount := Min(c.Estimate, High(Integer));
    t.Info.RowsAbout := c.Estimate >= 0;
    t.Browse.Dialect := FDialect;
    t.Browse.Table := TableRef(FDialect, c.Schema, c.Name, c.Current);
    t.Browse.Shown := Length(c.Columns);
    SetLength(t.Info.Columns, Length(c.Columns));
    SetLength(t.Browse.Columns, Length(c.Columns));
    for i := 0 to High(c.Columns) do
    begin
      col := Default(uDataSource.TDbColumn);
      col.Name := c.Columns[i].Name;
      col.TypeName := c.Columns[i].TypeName;
      col.Kind := SourceKind(c.Columns[i].Kind);
      col.Textual := c.Columns[i].Kind in [uDbTypes.dkText, uDbTypes.dkEnum, uDbTypes.dkSet, uDbTypes.dkJson, uDbTypes.dkUuid,
        uDbTypes.dkOther];
      col.NotNull := c.Columns[i].NotNull;
      col.AutoNumber := c.Columns[i].AutoNumber;
      col.Unique := c.Columns[i].Unique;
      col.DefaultText := c.Columns[i].DefaultText;
      col.Comment := c.Columns[i].Comment;
      t.Info.Columns[i] := col;
      b.Name := col.Name;
      b.Kind := col.Kind;
      b.NotNull := col.NotNull;
      b.Binary := c.Columns[i].Kind = uDbTypes.dkBinary;
      b.Raw := False;
      b.OffsetOnly := c.Columns[i].OffsetOnly;
      t.Browse.Columns[i] := b;
    end;
    SetLength(t.Info.Key, Length(c.Key));
    SetLength(t.Browse.Key, Length(c.Key));
    for i := 0 to High(c.Key) do
    begin
      t.Info.Key[i] := c.Key[i];
      t.Browse.Key[i] := c.Key[i];
    end;
    { SQLite's hidden number tells rows apart where no key was declared }
    if (Length(c.Key) = 0) and (c.Rowid <> '') then
    begin
      k := Length(t.Browse.Columns);
      SetLength(t.Browse.Columns, k + 1);
      b.Name := c.Rowid;
      b.Kind := uDataSource.dkInteger;
      b.NotNull := True;
      b.Binary := False;
      b.Raw := True;
      b.OffsetOnly := False;
      t.Browse.Columns[k] := b;
      SetLength(t.Browse.Key, 1);
      t.Browse.Key[0] := k;
    end;
    for i := 0 to High(c.Indexed) do Insert(c.Indexed[i], t.Info.Indexed, Length(t.Info.Indexed));
    t.Info.NameColumn := NameColumnOf(t.Info);
    t.Cat := c;
    for i := 0 to High(c.Checks) do Insert(c.Checks[i], t.Details.Checks, Length(t.Details.Checks));
    for i := 0 to High(c.Triggers) do Insert(c.Triggers[i], t.Details.Triggers, Length(t.Details.Triggers));
    for i := 0 to High(c.ForeignKeys) do Insert(c.ForeignKeys[i], t.Details.ForeignKeys, Length(t.Details.ForeignKeys));
    for i := 0 to High(c.IndexText) do Insert(c.IndexText[i], t.Details.Indexes, Length(t.Details.Indexes));
    t.Details.ViewText := c.ViewText;
    FTables.AddObject(name, t);
  end;
  BuildLinks;
end;

{ a list of names as a foreign key is written: PostgreSQL quotes where needed, MariaDB (by mkdb) always, in its own marks,
  SQLite (by mkdb) not at all }
function NamesIn(const s: string; var at: Integer; dialect: TSqlDialect; stop: TSysCharSet): TStringArray;
var
  one: string;
  q: Char;
begin
  Result := nil;
  one := '';
  if dialect = sdMysql then q := '`' else q := '"';
  while (at <= Length(s)) and not (s[at] in stop) do
  begin
    if (s[at] = q) and (dialect <> sdSqlite) then
    begin
      Inc(at);
      while at <= Length(s) do
      begin
        if s[at] = q then
        begin
          if (at < Length(s)) and (s[at + 1] = q) then Inc(at) else break;
        end;
        one := one + s[at];
        Inc(at);
      end;
    end
    else if s[at] = ',' then
    begin
      Insert(Trim(one), Result, Length(Result));
      one := '';
    end
    else one := one + s[at];
    Inc(at);
  end;
  if Trim(one) <> '' then Insert(Trim(one), Result, Length(Result));
end;

{ one link for each foreign key of one column to a unique one.  What cannot be a link stays a sentence }
procedure TSqlSource.BuildLinks;
const
  Head = 'FOREIGN KEY (';
  Mid = ') REFERENCES ';
var
  i, j, c, k, at: Integer;
  fit: Boolean;
  from, to_, x: TSqlTable;
  text, target: string;
  cols, refs: TStringArray;
  l: TLink;
  kept: array of string;

  function Column(t: TSqlTable; const name: string): Integer;
  var
    k: Integer;
  begin
    for k := 0 to High(t.Info.Columns) do
      if SameText(t.Info.Columns[k].Name, name) then exit(k);
    Result := -1;
  end;

  function Unique(t: TSqlTable; k: Integer): Boolean;
  begin
    Result := t.Info.Columns[k].Unique or (Length(t.Info.Key) = 1) and (t.Info.Key[0] = k);
  end;

  { are these columns the whole primary key? }
  function IsKey(t: TSqlTable; const names: TStringArray): Boolean;
  var
    k: Integer;
  begin
    Result := Length(t.Info.Key) = Length(names);
    for k := 0 to High(t.Info.Key) do
      Result := Result and InCols(names, t.Info.Columns[t.Info.Key[k]].Name);
  end;

begin
  FLinks := nil;
  for i := 0 to FTables.Count - 1 do
  begin
    from := TSqlTable(FTables.Objects[i]);
    kept := nil;
    for text in from.Details.ForeignKeys do
    begin
      l := Default(TLink);
      to_ := nil;
      at := Length(Head) + 1;
      cols := NamesIn(text, at, FDialect, [')']);
      target := '';
      if Copy(text, at, Length(Mid)) = Mid then
      begin
        Inc(at, Length(Mid));
        if FDialect <> sdSqlite then
          while (at <= Length(text)) and (text[at] <> '(') do
          begin
            if not (text[at] in ['"', '`']) then target := target + text[at];
            Inc(at);
          end
        else
          while (at <= Length(text)) and (Copy(text, at, 2) <> ' (') and (Copy(text, at, 4) <> ' ON ') do
          begin
            target := target + text[at];
            Inc(at);
          end;
      end;
      for j := 0 to FTables.Count - 1 do
      begin
        x := TSqlTable(FTables.Objects[j]);
        if SameText(x.Info.Name, Trim(target)) then to_ := x;
      end;
      refs := nil;
      while (at <= Length(text)) and (text[at] <> '(') do Inc(at);
      if at <= Length(text) then
      begin
        Inc(at);
        refs := NamesIn(text, at, FDialect, [')']);
      end;
      if (to_ <> nil) and (Length(refs) = 0) and (Length(to_.Info.Key) = 1) then
        refs := [to_.Info.Columns[to_.Info.Key[0]].Name];
      { the columns as the catalogue names them; a link of several needs no look at what is unique, the database has }
      fit := (to_ <> nil) and (Length(cols) > 0) and (Length(cols) = Length(refs));
      if fit then
        for k := 0 to High(cols) do
        begin
          c := Column(from, cols[k]);
          fit := fit and (c >= 0) and (Column(to_, refs[k]) >= 0);
          if not fit then break;
          cols[k] := from.Info.Columns[c].Name;
          refs[k] := to_.Info.Columns[Column(to_, refs[k])].Name;
        end;
      if fit and (Length(cols) = 1) then fit := Unique(to_, Column(to_, refs[0]));
      if fit then
      begin
        l.FromTable := from.Info.Name;
        l.FromCols := cols;
        l.ToTable := to_.Info.Name;
        l.ToCols := refs;
        l.ToUnique := True;
        if Length(cols) = 1 then l.FromUnique := Unique(from, Column(from, cols[0]))
        else l.FromUnique := IsKey(from, cols);
        l.Origin := loDeclared;
        if Pos(' ON DELETE CASCADE', text) > 0 then l.Fate := rfDeleted
        else if (Pos(' ON DELETE SET NULL', text) > 0) or (Pos(' ON DELETE SET DEFAULT', text) > 0) then l.Fate := rfEmptied
        else l.Fate := rfRefused;
        Insert(l, FLinks, Length(FLinks));
      end
      else
      begin
        Insert(text, kept, Length(kept));
        if (to_ <> nil) and (Pos(Mid, text) > 0) then
          Insert(from.Info.Name + #9 + Copy(text, 1, Pos(Mid, text)), to_.Details.ReferencedBy, Length(to_.Details.ReferencedBy));
      end;
    end;
    from.Details.ForeignKeys := kept;
  end;
end;

{ ---- related columns ----
  The table with what hangs on its rows, written as one sub-select: "one" relatives are left joined on unique columns,
  "several" are summed up in a sub-select of their own for each row.  Neither can change which rows there are, and
  everything else (where, order, paging, counting) is done to the result as to a table. }
function TSqlSource.Shape(t: TSqlTable; const view: TView; const extra: array of TColRef; shown: Boolean): TBrowse;
var
  refs: TColRefs;
  aliases: TStringList;              { the way there -> its alias }
  joins, list, where_, expr, heading, base: string;
  i, k, n, subs: Integer;
  ref: TColRef;
  col: TBrowseColumn;
  l: TLink;

  procedure Want(const r: TColRef);
  var
    x: TColRef;
  begin
    if (Length(r.Path) = 0) and (r.Formula = '') then exit;
    for x in refs do
      if SameRef(x, r) then exit;
    Insert(r, refs, Length(refs));
  end;

  function Named(const alias: string; const b: TBrowse; const name: string): string;
  var
    k: Integer;
  begin
    k := ColumnOf(b, name);
    if k < 0 then exit(alias + '.' + name);                  { rowid }
    Result := alias + '.' + SqlName(FDialect, name);
  end;

  { where a step leads: the table there, its column and the column here that match }
  function Step(const s: TLinkStep; out there: TSqlTable; out thereCols, hereCols: TStringArray): Boolean;
  var
    l: TLink;
  begin
    Result := FindLink(s.Link, l);
    if not Result then exit;
    if s.Forward then
    begin
      there := Tbl(l.ToTable);
      thereCols := l.ToCols;
      hereCols := l.FromCols;
    end
    else
    begin
      there := Tbl(l.FromTable);
      thereCols := l.FromCols;
      hereCols := l.ToCols;
    end;
  end;

  { each column there equal to its partner here }
  function Equal(const a: string; there: TSqlTable; const thereCols: TStringArray; const b: string; here: TSqlTable;
    const hereCols: TStringArray): string;
  var
    k: Integer;
  begin
    Result := '';
    for k := 0 to High(thereCols) do
    begin
      if k > 0 then Result := Result + ' and ';
      Result := Result + Named(a, there.Browse, thereCols[k]) + ' = ' + Named(b, here.Browse, hereCols[k]);
    end;
  end;

  { what tells one row of a table from another, as one value: its key, else the columns it was reached by }
  function Identity(const alias: string; s: TSqlTable; const reached: TStringArray): string;
  var
    cols: TStringArray;
    k: Integer;
  begin
    cols := nil;
    for k := 0 to High(s.Info.Key) do Insert(s.Info.Columns[s.Info.Key[k]].Name, cols, Length(cols));
    if Length(cols) = 0 then cols := reached;
    Result := Named(alias, s.Browse, cols[0]);
    { MariaDB counts distinct lists as they stand; in PostgreSQL they are made one row; SQLite takes one value only }
    for k := 1 to High(cols) do
      if FDialect <> sdSqlite then Result := Result + ', ' + Named(alias, s.Browse, cols[k])
      else Result := Result + ' || char(31) || ' + Named(alias, s.Browse, cols[k]);
    if (FDialect = sdPostgres) and (Length(cols) > 1) then Result := '(' + Result + ')';
  end;

  { can the rows with one value be found without reading the whole table? }
  function Indexed(s: TSqlTable; const column: string): Boolean;
  var
    c: Integer;
    x: string;
  begin
    c := ColumnIndex(s.Info.Name, column);
    if c < 0 then exit(True);                                { rowid }
    Result := s.Info.Columns[c].Unique or ((Length(s.Info.Key) > 0) and (s.Info.Key[0] = c));
    for x in s.Info.Indexed do
      if SameText(x, column) then Result := True;
  end;

  { the column of a related ref, as an expression; '' when the way is gone }
  function Expression(const r: TColRef; out kind: uDataSource.TDbKind; out binary, offsetOnly: Boolean): string;
  var
    i, k, c: Integer;
    here, there: TSqlTable;
    alias, key, from, on_, a, what, group, groupBy, match: string;
    thereCols, hereCols: TStringArray;
    byKey, twice: Boolean;
    m: TLink;
  begin
    Result := '';
    kind := uDataSource.dkInteger;
    binary := False;
    offsetOnly := False;
    here := t;
    alias := 't';
    key := '';
    i := 0;
    while (i <= High(r.Path)) and StepIsOne(Self, r.Path[i]) do
    begin
      if not Step(r.Path[i], there, thereCols, hereCols) then exit;
      key := key + r.Path[i].Link + IntToStr(Ord(r.Path[i].Forward)) + #1;
      k := aliases.IndexOfName(key);
      if k >= 0 then alias := aliases.ValueFromIndex[k]
      else
      begin
        a := 'j' + IntToStr(aliases.Count + 1);
        joins := joins + #10' left join ' + there.Browse.Table + ' ' + a + ' on ' +
          Equal(a, there, thereCols, alias, here, hereCols);
        aliases.Add(key + '=' + a);
        alias := a;
      end;
      here := there;
      Inc(i);
    end;
    if i > High(r.Path) then
    begin
      c := ColumnOf(here.Browse, r.Column);
      if (c < 0) or (r.Summary <> suNone) then exit;
      kind := here.Browse.Columns[c].Kind;
      binary := here.Browse.Columns[c].Binary;
      offsetOnly := here.Browse.Columns[c].OffsetOnly;
      exit(Named(alias, here.Browse, r.Column));
    end;
    if r.Summary = suNone then exit;
    { several: everything after this point is inside the sub-select }
    from := '';
    on_ := '';
    group := '';
    groupBy := '';
    match := '';
    byKey := False;
    twice := False;
    while i <= High(r.Path) do
    begin
      if not Step(r.Path[i], there, thereCols, hereCols) then exit('');
      Inc(subs);
      a := 's' + IntToStr(subs);
      if from = '' then
      begin
        from := there.Browse.Table + ' ' + a;
        on_ := Equal(a, there, thereCols, alias, here, hereCols);
        { for the other way of writing it: grouped by the columns there, joined on those here }
        for k := 0 to High(thereCols) do
        begin
          if k > 0 then
          begin
            group := group + ', ';
            groupBy := groupBy + ', ';
            match := match + ' and ';
          end;
          group := group + Named(a, there.Browse, thereCols[k]) + ' as k' + IntToStr(k + 1);
          groupBy := groupBy + Named(a, there.Browse, thereCols[k]);
          match := match + #1 + '.k' + IntToStr(k + 1) + ' = ' + Named(alias, here.Browse, hereCols[k]);
          byKey := byKey or Indexed(there, thereCols[k]);
        end;
      end
      else
      begin
        from := from + ' join ' + there.Browse.Table + ' ' + a + ' on ' + Equal(a, there, thereCols, alias, here, hereCols);
        { from several rows back to one each: the same one can be reached twice }
        if r.Path[i].Forward and FindLink(r.Path[i].Link, m) and not m.FromUnique then twice := True;
      end;
      here := there;
      alias := a;
      Inc(i);
    end;
    if (r.Summary = suCount) and twice then what := 'count(distinct ' + Identity(alias, here, thereCols) + ')'
    else if r.Summary = suCount then what := 'count(*)'
    else
    begin
      c := ColumnOf(here.Browse, r.Column);
      if c < 0 then exit('');
      what := Named(alias, here.Browse, r.Column);
      offsetOnly := here.Browse.Columns[c].OffsetOnly;
      case r.Summary of
        suSum: what := 'sum(' + what + ')';
        suAverage: what := AverageSql(FDialect, what);
        suSmallest: what := 'min(' + what + ')';
      else
        what := 'max(' + what + ')';
      end;
      if r.Summary in [suSum, suAverage] then kind := uDataSource.dkDecimal else kind := here.Browse.Columns[c].Kind;
    end;
    { With an index each line looks up its own, which is quick however large the other table is.  Without one that
      would read the whole table once for every line, so it is grouped once and joined: one row for each value,
      and so never a line more or less }
    if byKey then exit('(select ' + what + ' from ' + from + ' where ' + on_ + ')');
    Inc(subs);
    a := 'g' + IntToStr(subs);
    joins := joins + #10' left join (select ' + group + ', ' + what + ' as n from ' + from + ' group by ' + groupBy + ') ' + a +
      ' on ' + StringReplace(match, #1, a, [rfReplaceAll]);
    if r.Summary = suCount then Result := 'coalesce(' + a + '.n, 0)' else Result := a + '.n';
  end;

  { a calculated column; '' when it cannot be read any more }
  function Calculated(const r: TColRef; out kind: uDataSource.TDbKind): string;
  var
    calc: TCalc;
    reads: TColRefs;
    cols: TStringArray;
    k: Integer;
    why: string;
    k2: uDataSource.TDbKind;
    bin, far: Boolean;
  begin
    Result := '';
    kind := uDataSource.dkText;
    calc := CompileCalc(Self, t.Info.Name, r.Formula, why);
    if calc = nil then exit;
    try
      reads := nil;
      CalcColumns(calc, reads);
      cols := nil;
      SetLength(cols, Length(reads));
      for k := 0 to High(reads) do
      begin
        cols[k] := Expression(reads[k], k2, bin, far);
        if (cols[k] = '') or bin then exit;
      end;
      kind := calc.Kind;
      Result := CalcSql(calc, FDialect, cols);
      { a text alone has no type of its own in PostgreSQL }
      if (FDialect = sdPostgres) and (calc.Op = coText) then Result := 'cast(' + Result + ' as text)';
    finally
      calc.Free;
    end;
  end;

  { only the rows reached from one record: there is a way back to it }
  function Reached: string;
  var
    i, k, c: Integer;
    here, there: TSqlTable;
    s: TLinkStep;
    alias, a, from, on_, one: string;
    values, thereCols, hereCols: TStringArray;
  begin
    Result := '1 = 0';
    here := t;
    alias := 't';
    from := '';
    on_ := '';
    for i := High(view.FromPath) downto 0 do
    begin
      s := view.FromPath[i];
      s.Forward := not s.Forward;
      if not Step(s, there, thereCols, hereCols) then exit;
      a := 'f' + IntToStr(i + 1);
      one := Equal(a, there, thereCols, alias, here, hereCols);
      if from = '' then
      begin
        from := there.Browse.Table + ' ' + a;
        on_ := one;
      end
      else from := from + ' join ' + there.Browse.Table + ' ' + a + ' on ' + one;
      here := there;
      alias := a;
    end;
    values := view.FromKey.Split([#31]);
    if (from = '') or (Length(values) <> Length(here.Browse.Key)) then exit;
    for k := 0 to High(here.Browse.Key) do
    begin
      c := here.Browse.Key[k];
      if here.Browse.Columns[c].Raw then one := alias + '.' + here.Browse.Columns[c].Name
      else one := alias + '.' + SqlName(FDialect, here.Browse.Columns[c].Name);
      on_ := on_ + ' and ' + one + ' = ' + QuotedText(FDialect, values[k]);
    end;
    Result := 'exists (select 1 from ' + from + ' where ' + on_ + ')';
  end;

begin
  refs := nil;
  for ref in view.Columns do Want(ref);
  for i := 0 to High(view.Order) do Want(view.Order[i].Ref);
  for i := 0 to High(view.Filter) do Want(view.Filter[i].Ref);
  for ref in extra do Want(ref);
  Result := t.Browse;
  if (Length(refs) = 0) and (view.FromTable = '') then exit;
  SetLength(Result.Columns, Length(Result.Columns));
  aliases := TStringList.Create;
  try
    joins := '';
    subs := 0;
    list := '';
    for i := 0 to High(t.Browse.Columns) do
    begin
      if t.Browse.Columns[i].Raw then base := t.Browse.Columns[i].Name else base := SqlName(FDialect, t.Browse.Columns[i].Name);
      if list <> '' then list := list + ', ';
      list := list + 't.' + base;
      if t.Browse.Columns[i].Raw then list := list + ' as ' + base;
    end;
    for i := 0 to High(refs) do
    begin
      col := Default(TBrowseColumn);
      if refs[i].Formula <> '' then
      begin
        expr := Calculated(refs[i], col.Kind);
        { a worked-out number is not sent back to find the next page: it might not come out equal }
        col.OffsetOnly := True;
      end
      else expr := Expression(refs[i], col.Kind, col.Binary, col.OffsetOnly);
      if expr = '' then continue;
      { named as the screen names it, so that the statement can be read }
      heading := ColTitle(Self, refs[i]);
      if Length(heading) > 60 then heading := 'related ' + IntToStr(i + 1);
      n := 1;
      col.Name := heading;
      k := 0;
      while k <= High(Result.Columns) do
        if SameText(Result.Columns[k].Name, col.Name) then
        begin
          Inc(n);
          col.Name := heading + ' ' + IntToStr(n);
          k := 0;
        end
        else Inc(k);
      col.NotNull := refs[i].Summary = suCount;
      col.Ref := refs[i];
      Insert(col, Result.Columns, Length(Result.Columns));
      list := list + ', ' + expr + ' as ' + SqlName(FDialect, col.Name);
      if shown then
      begin
        k := High(Result.Columns);
        Result.Columns[k].Alias := col.Name;
        Result.Columns[k].Expr := expr;
      end;
    end;
    where_ := '';
    if view.FromTable <> '' then where_ := Reached;
    { to be read: written as the joins they are, with each expression where its column is named }
    if shown then
    begin
      for i := 0 to High(t.Browse.Columns) do
      begin
        if t.Browse.Columns[i].Raw then Result.Columns[i].Expr := 't.' + t.Browse.Columns[i].Name
        else Result.Columns[i].Expr := 't.' + SqlName(FDialect, t.Browse.Columns[i].Name);
      end;
      Result.Table := t.Browse.Table + ' t' + joins;
      Result.Always := where_;
    end
    else
    begin
      if where_ <> '' then where_ := #10' where ' + where_;
      Result.Table := '(select ' + list + #10' from ' + t.Browse.Table + ' t' + joins + where_ + ') as v';
    end;
  finally
    aliases.Free;
  end;
end;

{ a statement asked once and remembered: nil until the answer is here }
function TSqlSource.Ask(const sql: string; const params: uDbTypes.TDbValues; out pending: Boolean; grouped: Boolean): TObject;
var
  key: string;
  i: Integer;
  e: TAskEntry;
  job: TAskJob;
begin
  key := sql;
  for i := 0 to High(params) do key := key + #1 + params[i].Text;
  i := FAsked.IndexOf(key);
  if i < 0 then
  begin
    e := TAskEntry.Create;
    e.Pending := True;
    FAsked.AddObject(key, e);
    if grouped then job := TGroupJob.Create else job := TAskJob.Create;
    job.Key := key;
    job.Sql := sql;
    job.Params := params;
    job.Urgent := False;
    FSideWorker.Add(job);
  end
  else e := TAskEntry(FAsked.Objects[i]);
  pending := e.Pending;
  if pending then Result := nil else Result := e;
end;

{ counted on the server, on the side; each is asked once and remembered until Forget }
function TSqlSource.Referrers(const shots: TRecordShots; out pending: Boolean): TReferrers;
var
  l: TLink;
  t, from: TSqlTable;
  r: TReferrer;
  binder: TBinder;
  e: TAskEntry;
  sql, one, gone: string;
  k, i, c, col: Integer;
  whole, wait: Boolean;
begin
  Result := nil;
  pending := False;
  if Length(shots) = 0 then exit;
  t := Tbl(shots[0].Table);
  for l in Links do
  begin
    if (l.ToTable <> t.Info.Name) or (FTables.IndexOf(l.FromTable) < 0) then continue;
    from := Tbl(l.FromTable);
    r.Table := l.FromTable;
    r.Columns := string.Join(', ', l.FromCols);
    r.Fate := l.Fate;
    r.Count := 0;
    binder := TBinder.Create;
    try
      binder.Dialect := FDialect;
      sql := '';
      for k := 0 to High(shots) do
      begin
        one := '';
        whole := True;
        for i := 0 to High(l.FromCols) do
        begin
          c := ColumnIndex(l.ToTable, l.ToCols[i]);
          if TSqlShot(shots[k]).Raw[c].State <> uDbTypes.dsFull then
          begin
            whole := False;       { NULL: nothing can point at it }
            break;
          end;
          if one <> '' then one := one + ' and ';
          one := one + SqlName(FDialect, l.FromCols[i]) + ' = ' + binder.Put(TSqlShot(shots[k]).Raw[c]);
        end;
        if not whole then continue;
        if sql <> '' then sql := sql + ' or ';
        sql := sql + '(' + one + ')';
      end;
      if sql <> '' then
      begin
        sql := 'select count(*) from ' + from.Browse.Table + ' where (' + sql + ')';
        { a record that goes anyway is not counted }
        if from = t then
        begin
          gone := '';
          for k := 0 to High(shots) do
          begin
            one := '';
            for col in t.Info.Key do
            begin
              if one <> '' then one := one + ' and ';
              one := one + SqlName(FDialect, t.Info.Columns[col].Name) + ' = ' + binder.Put(TSqlShot(shots[k]).Raw[col]);
            end;
            if gone <> '' then gone := gone + ' or ';
            gone := gone + '(' + one + ')';
          end;
          if gone <> '' then sql := sql + ' and not (' + gone + ')';
        end;
        e := TAskEntry(Ask(sql, binder.Params, wait));
        if wait then pending := True
        else if (Length(e.Rows) > 0) then r.Count := StrToInt64Def(e.Rows[0][0].Text, -1)
        else r.Count := -1;
      end;
    finally
      binder.Free;
    end;
    Insert(r, Result, Length(Result));
  end;
end;

function TSqlSource.Deferred: Boolean;
begin
  Result := True;
end;

function TSqlSource.LookUp(const link: TLink; const values: array of uDataSource.TDbValue; out key, name: string; out pending: Boolean): Boolean;
var
  t: TSqlTable;
  e: TAskEntry;
  binder: TBinder;
  view: TView;
  f: TFilterItem;
  c, i: Integer;
  w: string;
  inKey: Boolean;
begin
  key := '';
  name := '';
  pending := False;
  Result := False;
  if Length(values) <> Length(link.ToCols) then exit;
  for i := 0 to High(values) do
    if values[i].State <> uDataSource.dsFull then exit;
  t := Tbl(link.ToTable);
  view := Default(TView);
  view.Table := link.ToTable;
  SetLength(view.Filter, Length(values));
  for i := 0 to High(values) do
  begin
    f := Default(TFilterItem);
    f.Ref := ColRef(link.ToCols[i]);
    f.Op := foIs;
    f.Values := [values[i]];
    view.Filter[i] := f;
  end;
  binder := TBinder.Create;
  try
    binder.Dialect := FDialect;
    w := PageSql(t.Browse, view, nil, False, 0, 1, binder);
    e := TAskEntry(Ask(w, binder.Params, pending));
  finally
    binder.Free;
  end;
  if (e = nil) or (Length(e.Rows) = 0) then exit;
  Result := True;
  for c in t.Browse.Key do
  begin
    if key <> '' then key := key + #31;
    key := key + e.Rows[0][c].Text;
  end;
  inKey := False;
  for c := 0 to High(t.Info.Key) do
  begin
    if c > 0 then name := name + '/';
    name := name + e.Rows[0][t.Info.Key[c]].Text;
    inKey := inKey or (t.Info.Key[c] = t.Info.NameColumn);
  end;
  i := t.Info.NameColumn;
  if (i >= 0) and not inKey and (e.Rows[0][i].State <> uDbTypes.dsNull) then
    name := Trim(name + ' ' + e.Rows[0][i].Text);
end;

function TSqlSource.Rowset(serial: Integer): TObject;
var
  i: Integer;
begin
  for i := 0 to FRowsets.Count - 1 do
    if TSqlRowset(FRowsets[i]).FSerial = serial then exit(TObject(FRowsets[i]));
  Result := nil;
end;

procedure TSqlSource.Deliver(job: TJob);
var
  r: TSqlRowset;
  e: TValuesEntry;
  i, k, n: Integer;
  v: TValueCount;
  nulls: Integer;
begin
  if job is TCatalogJob then
  begin
    if job.Error <> '' then
    begin
      Failure := job.Error;
      NeedPassword := job.NeedPassword or (job.ErrClass = ecDenied);
    end
    else
    begin
      BuildTables(TCatalogJob(job).Catalog);
      Ready := True;
    end;
    Changed(puAll);
    exit;
  end;

  if not job.Dropped and (job.ErrClass = ecLost) and (job.Error <> '') then LineLost
  else if not job.Dropped and (job.Error = '') and Lost then
  begin
    Lost := False;
    Changed(puAll);
  end;
  if job is TPingJob then exit;

  if job is TAskJob then
  begin
    i := FAsked.IndexOf(TAskJob(job).Key);
    if i < 0 then exit;
    { a check that was given up stays given up; else: asked again when wanted }
    if ((job.Dropped and not (job is TGroupJob)) or (job.ErrClass = ecLost)) and not (job is TCheckJob) then FAsked.Delete(i)
    else
    begin
      TAskEntry(FAsked.Objects[i]).Pending := False;          { a failed one is not asked again: no rows }
      if job.Dropped or (job.ErrClass = ecCancelled) then TAskEntry(FAsked.Objects[i]).Error := 'Stopped. Refresh (F5) asks again.'
      else TAskEntry(FAsked.Objects[i]).Error := job.Error;
      if TAskEntry(FAsked.Objects[i]).Error = '' then TAskEntry(FAsked.Objects[i]).Rows := TAskJob(job).Rows;
    end;
    Changed(puAll);
    exit;
  end;

  if job is TValuesJob then
  begin
    i := FValues.IndexOf(TValuesJob(job).Key);
    if i < 0 then exit;
    if job.Dropped or (job.ErrClass = ecLost) then
    begin
      FValues.Delete(i);              { asked again when wanted }
      if job.ErrClass <> ecLost then Changed(puAll);
      exit;
    end;
    e := TValuesEntry(FValues.Objects[i]);
    e.Pending := False;
    if job.Error <> '' then
    begin
      e.More := True;                 { no list: given up, or a kind that cannot be grouped.  Not asked again }
      Changed(puAll);
      exit;
    end;
    n := TValuesJob(job).N;
    e.More := n > TValuesJob(job).Limit - 1;
    if e.More then n := TValuesJob(job).Limit - 1;
    nulls := 0;
    SetLength(e.Values, 0);
    for k := 0 to n - 1 do
    begin
      if TValuesJob(job).Rows[k][0].State = uDbTypes.dsNull then v.Value := uDataSource.DbNull
      else v.Value := uDataSource.DbValue(TValuesJob(job).Rows[k][0].Text);
      if (TValuesJob(job).Rows[k][0].Kind = uDbTypes.dkBool) and (v.Value.State = uDataSource.dsFull) then
        v.Value.Text := IntToStr(Ord((v.Value.Text = 't') or (v.Value.Text = '1')));
      v.Count := StrToIntDef(TValuesJob(job).Rows[k][1].Text, 0);
      if v.Value.State = uDataSource.dsNull then
      begin
        nulls := v.Count;
        continue;
      end;
      Insert(v, e.Values, Length(e.Values));
    end;
    if nulls > 0 then                  { NULL goes last in the list }
    begin
      v.Value := uDataSource.DbNull;
      v.Count := nulls;
      Insert(v, e.Values, Length(e.Values));
    end;
    Changed(puAll);
    exit;
  end;

  r := TSqlRowset(Rowset(job.Owner));
  if r = nil then exit;                { rows nobody looks at any more }
  if (job is TPageJob) and (TPageJob(job).Page < Length(r.FPages)) then r.FPages[TPageJob(job).Page].Pending := False;
  if job.Dropped then exit;
  if job.Error <> '' then
  begin
    { a count that takes too long, or a stray cancel, is no fault; a page cancelled again and again is }
    if (job.ErrClass = ecLost) or (job is TCountJob) then exit;
    if job.ErrClass = ecCancelled then
    begin
      Inc(r.FRefused);
      if r.FRefused < 3 then
      begin
        Changed(puCells);
        exit;
      end;
    end;
    r.FProblem := job.Error;
    Changed(puAll);
    exit;
  end;
  if job is TPageJob then r.TakePage(TPageJob(job))
  else
  begin
    if TCountJob(job).Total then r.FTotal := StrToInt64Def(TCountJob(job).Rows[0][0].Text, -1)
    else
    begin
      r.FExact := StrToInt64Def(TCountJob(job).Rows[0][0].Text, -1);
      r.FAnswered := r.FAnswered or (r.FExact = 0);
    end;
    Changed(puAll);
  end;
end;

function TSqlSource.Pump: TPumped;
var
  job: TJob;
  w: TWorker;
  i: Integer;
begin
  for i := 0 to 1 do
  begin
    if i = 0 then w := FPageWorker else w := FSideWorker;
    repeat
      job := w.Take;
      if job = nil then break;
      Deliver(job);
      job.Free;
    until False;
  end;
  if FWriter <> nil then Written(FWriter.Take);
  ExportOver;
  if (FSideWorker.BusyMs > 2000) and (FSideWorker.CurrentJob is TCheckJob) then FSideWorker.Forget(FSideWorker.CurrentJob.Owner);
  if (FSideWorker.BusyMs > CountLimitMs) and (FSideWorker.CurrentJob is TCountJob) then FSideWorker.Forget(FSideWorker.CurrentJob.Owner);
  if (FSideWorker.BusyMs > ValuesLimitMs) and (FSideWorker.CurrentJob is TValuesJob) then FSideWorker.Forget(FSideWorker.CurrentJob.Owner);
  if Lost and not FPinged and (GetTickCount64 >= RetryAt) then
  begin
    FPinged := True;
    job := TPingJob.Create;
    job.Urgent := True;
    FPageWorker.Add(job);
  end;
  Result := FChanged;
  FChanged := puNothing;
end;

function TSqlSource.BusyMs: Int64;
begin
  Result := Max(FPageWorker.BusyMs, FSideWorker.BusyMs);
  if FExportWorker <> nil then Result := Max(Result, FExportWorker.BusyMs);
end;

function TSqlSource.Idle: Boolean;
begin
  Result := FPageWorker.Idle and FSideWorker.Idle and (FExportWorker = nil);
end;

procedure TSqlSource.CancelAll;
var
  i: Integer;
  r: TSqlRowset;
begin
  for i := 0 to FRowsets.Count - 1 do
  begin
    r := TSqlRowset(FRowsets[i]);
    if BusyMs >= 0 then
    begin
      r.FStopped := True;
      if not r.FAnswered then r.FProblem := 'Stopped. Refresh (F5) asks again.';
    end;
  end;
  FPageWorker.CancelAll;
  FSideWorker.CancelAll;
  if FExportWorker <> nil then
  begin
    TExportJob(FExportJob).Stopping := True;
    FExportWorker.CancelAll;
  end;
  Changed(puAll);
end;

function TSqlSource.Title: string;
begin
  Result := FTitle;
end;

function TSqlSource.Tables: TStringArray;
var
  i: Integer;
begin
  SetLength(Result, FTables.Count);
  for i := 0 to FTables.Count - 1 do Result[i] := FTables[i];
end;

function TSqlSource.Tbl(const name: string): TSqlTable;
var
  i: Integer;
begin
  i := FTables.IndexOf(name);
  if i < 0 then raise Exception.Create('no table ' + name);
  Result := TSqlTable(FTables.Objects[i]);
end;

function TSqlSource.Info(const table: string): TTableInfo;
begin
  Result := Tbl(table).Info;
end;

function TSqlSource.Details(const table: string): TTableDetails;
begin
  Result := Tbl(table).Details;
end;

function TSqlSource.Links: TLinks;
begin
  Result := FLinks;
end;

procedure TSqlSource.UseLink(const link: TLink);
var
  l, x: TLink;
begin
  l := link;
  if l.Origin = loDeclared then l.Origin := loSuggested;
  { a remembered choice about tables that are gone says nothing }
  if (FTables.IndexOf(l.FromTable) < 0) or (FTables.IndexOf(l.ToTable) < 0) then exit;
  for x in FLinks do
    if LinkKey(x) = LinkKey(l) then exit;
  Insert(l, FLinks, Length(FLinks));
end;

function TSqlSource.Examples(const table, column: string; out pending: Boolean): string;
var
  t: TSqlTable;
  c, sql: string;
  i: Integer;
  e: TAskEntry;
  job: TCheckJob;
begin
  pending := False;
  Result := '';
  if FTables.IndexOf(table) < 0 then exit;
  t := Tbl(table);
  c := SqlName(FDialect, column);
  { from the first few hundred rows only: a whole large table is not sorted for this }
  sql := 'select distinct v from (select ' + c + ' as v from ' + t.Browse.Table + ' where ' + c + ' is not null limit 200) x limit 3';
  i := FAsked.IndexOf(sql);
  if i < 0 then
  begin
    e := TAskEntry.Create;
    e.Pending := True;
    FAsked.AddObject(sql, e);
    job := TCheckJob.Create;
    job.Key := sql;
    job.Sql := sql;
    Inc(FSerial);
    job.Owner := FSerial;
    FSideWorker.Add(job);
    pending := True;
    exit;
  end;
  e := TAskEntry(FAsked.Objects[i]);
  pending := e.Pending;
  if not pending then
    for i := 0 to High(e.Rows) do
    begin
      if Result <> '' then Result := Result + ', ';
      Result := Result + e.Rows[i][0].Text;
    end;
end;

procedure TSqlSource.DropLink(const key: string);
var
  i: Integer;
begin
  for i := High(FLinks) downto 0 do
    if (FLinks[i].Origin <> loDeclared) and (LinkKey(FLinks[i]) = key) then Delete(FLinks, i, 1);
end;

procedure TSqlSource.CheckLink(const link: TLink; limit: Integer; out found, tried: Integer);
var
  from, to_: TSqlTable;
  a, v, on_, notNull, sql, key: string;
  i: Integer;
  e: TAskEntry;
  job: TCheckJob;
begin
  found := 0;
  tried := 0;
  if (FTables.IndexOf(link.FromTable) < 0) or (FTables.IndexOf(link.ToTable) < 0) then exit;
  from := Tbl(link.FromTable);
  to_ := Tbl(link.ToTable);
  a := '';
  on_ := '';
  notNull := '';
  for i := 0 to High(link.FromCols) do
  begin
    v := SqlName(FDialect, link.FromCols[i]);
    if i > 0 then
    begin
      a := a + ', ';
      on_ := on_ + ' and ';
      notNull := notNull + ' and ';
    end;
    a := a + v + ' as v' + IntToStr(i + 1);
    notNull := notNull + v + ' is not null';
    on_ := on_ + 'y.' + SqlName(FDialect, link.ToCols[i]) + ' = x.v' + IntToStr(i + 1);
  end;
  sql := 'select count(*), sum(case when exists (select 1 from ' + to_.Browse.Table + ' y where ' + on_ + ') then 1 else 0 end) ' +
    'from (select distinct ' + a + ' from ' + from.Browse.Table + ' where ' + notNull + ' limit ' + IntToStr(limit) + ') x';
  key := sql;
  i := FAsked.IndexOf(key);
  if i < 0 then
  begin
    e := TAskEntry.Create;
    e.Pending := True;
    FAsked.AddObject(key, e);
    job := TCheckJob.Create;
    job.Key := key;
    job.Sql := sql;
    { a number of its own, so that giving one up leaves the others }
    Inc(FSerial);
    job.Owner := FSerial;
    FSideWorker.Add(job);
    tried := -1;
    exit;
  end;
  e := TAskEntry(FAsked.Objects[i]);
  if e.Pending then tried := -1
  else if Length(e.Rows) > 0 then
  begin
    tried := StrToIntDef(e.Rows[0][0].Text, 0);
    found := StrToIntDef(e.Rows[0][1].Text, 0);
  end;
end;

function TSqlSource.Related: Boolean;
begin
  Result := True;
end;

function TSqlSource.Rows(const view: TView): TRowset;
begin
  Result := TSqlRowset.Create(Self, Tbl(view.Table), view);
end;

function TSqlSource.SqlText(const view: TView): string;
begin
  Result := ShownSql(Shape(Tbl(view.Table), view, [], True), view);
end;

{ the columns of the shaped table that a grouped view works on; False: one of them is gone }
function GroupColumns(const b: TBrowse; const view: TView; out keys, totals: array of Integer): Boolean;
var
  i: Integer;
begin
  Result := True;
  for i := 0 to High(view.Group) do
  begin
    keys[i] := RefColumn(b, view.Group[i]);
    if keys[i] < 0 then Result := False;
  end;
  for i := 0 to High(view.Totals) do
  begin
    totals[i] := RefColumn(b, view.Totals[i].Ref);
    if totals[i] < 0 then Result := False;
  end;
end;

function GroupRefs(const view: TView): TColRefs;
var
  i: Integer;
begin
  Result := Copy(view.Group);
  for i := 0 to High(view.Totals) do Insert(view.Totals[i].Ref, Result, Length(Result));
end;

function TSqlSource.GroupSqlText(const view: TView): string;
var
  shaped: TBrowse;
  binder: TBinder;
  keys, totals: array of Integer;
begin
  Result := '';
  if Length(view.Group) = 0 then exit;
  shaped := Shape(Tbl(view.Table), view, GroupRefs(view), True);
  SetLength(keys, Length(view.Group));
  SetLength(totals, Length(view.Totals));
  if not GroupColumns(shaped, view, keys, totals) then exit;
  binder := TBinder.Create;
  try
    binder.Literal := True;
    binder.Dialect := FDialect;
    Result := GroupSql(shaped, view, keys, totals, 0, binder) + ';';
  finally
    binder.Free;
  end;
end;

function TSqlSource.Groups(const view: TView; limit: Integer; out more, pending: Boolean; out why: string): TGroupLines;
var
  shaped: TBrowse;
  binder: TBinder;
  keys, totals: array of Integer;
  e: TAskEntry;
  sql: string;
  i, k, n: Integer;

  function Value(const c: TDbRow; i: Integer): uDataSource.TDbValue;
  begin
    if c[i].State = uDbTypes.dsNull then exit(uDataSource.DbNull);
    Result := uDataSource.DbValue(c[i].Text);
    if c[i].Kind = uDbTypes.dkBool then Result.Text := IntToStr(Ord((c[i].Text = 't') or (c[i].Text = '1')));
  end;

begin
  Result := nil;
  more := False;
  pending := False;
  why := '';
  shaped := Shape(Tbl(view.Table), view, GroupRefs(view));
  SetLength(keys, Length(view.Group));
  SetLength(totals, Length(view.Totals));
  if not GroupColumns(shaped, view, keys, totals) then
  begin
    why := 'a column of it is no longer there';
    exit;
  end;
  binder := TBinder.Create;
  try
    binder.Dialect := FDialect;
    sql := GroupSql(shaped, view, keys, totals, limit + 1, binder);
    e := TAskEntry(Ask(sql, binder.Params, pending, True));
  finally
    binder.Free;
  end;
  if pending then exit;
  why := e.Error;
  n := Length(e.Rows);
  more := n > limit;
  if more then n := limit;
  SetLength(Result, n);
  for i := 0 to n - 1 do
  begin
    SetLength(Result[i].Keys, Length(keys));
    for k := 0 to High(keys) do Result[i].Keys[k] := Value(e.Rows[i], k);
    Result[i].Count := StrToIntDef(e.Rows[i][Length(keys)].Text, 0);
    SetLength(Result[i].Totals, Length(totals));
    for k := 0 to High(totals) do Result[i].Totals[k] := Value(e.Rows[i], Length(keys) + 1 + k);
  end;
end;

function TSqlSource.CalcLacks(const func: string): string;
begin
  Result := '';
  if (func = 'split_part') and (FDialect = sdSqlite) then Result := 'SQLite has no split_part()';
end;

procedure TSqlSource.StartExport(const view: TView; const spec: TExportSpec);
var
  shaped: TBrowse;
  binder: TBinder;
  keys, totals, cols: array of Integer;
  job: TExportJob;
  sql: string;
  i: Integer;
begin
  if FExportWorker <> nil then
  begin
    FExportSaid := 'One export at a time: the last one is still being written';
    exit;
  end;
  binder := TBinder.Create;
  try
    binder.Dialect := FDialect;
    if spec.Grouped then
    begin
      shaped := Shape(Tbl(view.Table), view, GroupRefs(view));
      SetLength(keys, Length(view.Group));
      SetLength(totals, Length(view.Totals));
      if not GroupColumns(shaped, view, keys, totals) then
      begin
        FExportSaid := 'Export failed: a column of it is no longer there';
        exit;
      end;
      sql := GroupSql(shaped, view, keys, totals, 0, binder);
    end
    else
    begin
      shaped := Shape(Tbl(view.Table), view, []);
      SetLength(cols, Length(view.Columns));
      for i := 0 to High(view.Columns) do
      begin
        cols[i] := RefColumn(shaped, view.Columns[i]);
        if cols[i] < 0 then
        begin
          FExportSaid := 'Export failed: a column of it is no longer there';
          exit;
        end;
      end;
      sql := ExportSql(shaped, view, cols, binder);
    end;
    job := TExportJob.Create;
    job.Sql := sql;
    job.Params := binder.Params;
    job.Spec := spec;
  finally
    binder.Free;
  end;
  FExportSaid := '';
  FExportShown := 0;
  FExportJob := job;
  FExportWorker := TWorker.Create(FConn, FPassword);
  FExportWorker.Add(job);
end;

function TSqlSource.Exporting(out got: Int64): Boolean;
begin
  Result := FExportWorker <> nil;
  if Result then got := TExportJob(FExportJob).N else got := 0;
end;

{ has the export ended?  Else: has it got further? }
procedure TSqlSource.ExportOver;
var
  job: TExportJob;
begin
  if FExportWorker = nil then exit;
  job := TExportJob(FExportWorker.Take);
  if job = nil then
  begin
    if TExportJob(FExportJob).N <> FExportShown then
    begin
      FExportShown := TExportJob(FExportJob).N;
      Changed(puCells);
    end;
    exit;
  end;
  if job.Dropped or job.Stopping or (job.ErrClass = ecCancelled) then FExportSaid := 'Export stopped: no file was written'
  else if job.Error <> '' then FExportSaid := 'Export failed: ' + StringReplace(job.Error, #10, ' ', [rfReplaceAll])
  else FExportSaid := 'Exported ' + ExportCount(job.N) + ' rows to ' + job.Spec.FileName;
  job.Free;
  FExportJob := nil;
  FExportWorker.Stop;
  FExportWorker := nil;
  Changed(puAll);
end;

procedure TSqlSource.ClearValues;
begin
  FValues.Clear;
  FAsked.Clear;
end;

function TSqlSource.Notice: string;
begin
  if not Lost then exit('');
  Result := Format('No connection to %s. Trying again (%d). What you see is from %s.', [FTitle, Tries, FormatDateTime('hh:nn', LostSince)]);
end;

procedure TSqlSource.Forget;
begin
  ClearValues;
end;

function TSqlSource.ValueList(const view: TView; const ref: TColRef; limit: Integer; out more, pending: Boolean): TValueCounts;
var
  t: TSqlTable;
  shaped: TBrowse;
  binder: TBinder;
  job: TValuesJob;
  e: TValuesEntry;
  c, i: Integer;
  sql, key: string;
begin
  Result := nil;
  more := False;
  pending := False;
  t := Tbl(view.Table);
  shaped := Shape(t, view, [ref]);
  c := RefColumn(shaped, ref);
  if c < 0 then exit;
  if shaped.Columns[c].Binary then
  begin
    more := True;                      { bytes are not listed }
    exit;
  end;
  binder := TBinder.Create;
  try
    binder.Dialect := FDialect;
    sql := ValuesSql(shaped, view, c, limit + 1, binder);
    key := sql;
    for i := 0 to High(binder.Params) do key := key + #1 + binder.Params[i].Text;
    i := FValues.IndexOf(key);
    if i < 0 then
    begin
      e := TValuesEntry.Create;
      e.Pending := True;
      FValues.AddObject(key, e);
      job := TValuesJob.Create;
      job.Key := key;
      job.Sql := sql;
      job.Params := binder.Params;
      job.Limit := limit + 1;
      job.Urgent := True;
      Inc(FSerial);
      job.Owner := FSerial;
      FSideWorker.Add(job);
    end
    else e := TValuesEntry(FValues.Objects[i]);
    pending := e.Pending;
    more := e.More;
    Result := e.Values;
  finally
    binder.Free;
  end;
end;

{ ---- the rows of a view ---- }

constructor TSqlRowset.Create(source: TSqlSource; table: TSqlTable; const view: TView);
var
  i: Integer;
begin
  FSource := source;
  FTable := table;
  FView := view;
  FBrowse := source.Shape(table, view, []);
  Inc(source.FSerial);
  FSerial := source.FSerial;
  source.FRowsets.Add(Self);
  FSort := SortOf(FBrowse, view);
  FExact := -1;
  FTotal := -1;
  FEstimate := -1;
  FSeen := 0;
  FFiltered := (Length(view.Filter) > 0) or (view.AnyText <> '');
  if not FFiltered and table.Info.RowsAbout then FEstimate := table.Info.RowCount;
  if Length(table.Browse.Key) > 0 then FPageSize := PageSize else FPageSize := UnkeyedLimit;
  Request(0, True);
  if FPageSize = PageSize then
  begin
    AskCount(False);
    if FFiltered then AskCount(True);
  end;
  i := 0;
end;

destructor TSqlRowset.Destroy;
begin
  FSource.FRowsets.Remove(Self);
  FSource.FPageWorker.Forget(FSerial);
  FSource.FSideWorker.Forget(FSerial);
  inherited Destroy;
end;

procedure TSqlRowset.AskCount(total: Boolean);
var
  job: TCountJob;
  binder: TBinder;
  v: TView;
begin
  v := FView;
  if total then
  begin
    v.Filter := nil;
    v.AnyText := '';
  end;
  binder := TBinder.Create;
  try
    binder.Dialect := FTable.Browse.Dialect;
    job := TCountJob.Create;
    job.Owner := FSerial;
    job.Total := total;
    job.Sql := CountSql(FBrowse, v, binder);
    job.Params := binder.Params;
    FSource.FSideWorker.Add(job);
  finally
    binder.Free;
  end;
end;

procedure TSqlRowset.Request(page: Integer; urgent: Boolean);
var
  job: TPageJob;
  binder: TBinder;
  anchor: uDbTypes.TDbValues;
  reversed: Boolean;
  offset, d, limit: Int64;
  q: Integer;
begin
  if (page < 0) or FStopped or (FProblem <> '') or FSource.Lost then exit;
  if (page < Length(FPages)) and (FPages[page].Have or FPages[page].Pending) then exit;
  if page >= Length(FPages) then SetLength(FPages, page + 1);
  anchor := nil;
  reversed := False;
  limit := FPageSize;
  offset := Int64(page) * FPageSize;
  if (Length(FTable.Browse.Key) > 0) and (page > 0) then
  begin
    { from the nearest page whose end or start is known, or from the start, or from the far end }
    for q := page - 1 downto 0 do
      if FPages[q].Last <> nil then
      begin
        d := Int64(page - q - 1) * FPageSize;
        if d < offset then
        begin
          offset := d;
          anchor := FPages[q].Last;
        end;
        break;
      end;
    for q := page + 1 to High(FPages) do
      if FPages[q].First <> nil then
      begin
        d := Int64(q - page - 1) * FPageSize;
        if d < offset then
        begin
          offset := d;
          anchor := FPages[q].First;
          reversed := True;
        end;
        break;
      end;
    if (FExact >= 0) and (FExact > Int64(page) * FPageSize) then
    begin
      d := FExact - Int64(page + 1) * FPageSize;
      if Max(d, 0) < offset then
      begin
        offset := Max(d, 0);
        anchor := nil;
        reversed := True;
        if d < 0 then limit := FPageSize + d;
      end;
    end;
  end;
  FPages[page].Pending := True;
  binder := TBinder.Create;
  try
    binder.Dialect := FTable.Browse.Dialect;
    job := TPageJob.Create;
    job.Owner := FSerial;
    job.Urgent := urgent;
    job.Page := page;
    job.Reversed := reversed;
    { one more than a page where all is read at once, to know whether that was all }
    if FPageSize = UnkeyedLimit then job.Limit := UnkeyedLimit + 1 else job.Limit := limit;
    job.Sql := PageSql(FBrowse, FView, anchor, reversed, offset, job.Limit, binder);
    job.Params := binder.Params;
    FSource.FPageWorker.Add(job);
  finally
    binder.Free;
  end;
end;

function TSqlRowset.AnchorOf(const row: TDbRow): uDbTypes.TDbValues;
var
  i: Integer;
begin
  for i := 0 to High(FSort) do
    if FBrowse.Columns[FSort[i].Column].OffsetOnly then exit(nil);
  SetLength(Result, Length(FSort));
  for i := 0 to High(FSort) do
  begin
    Result[i] := row[FSort[i].Column];
    if Result[i].State = uDbTypes.dsBad then exit(nil);
  end;
end;

procedure TSqlRowset.TakePage(job: TPageJob);
var
  p, i, n, oldest: Integer;
  start: Int64;
begin
  p := job.Page;
  if p >= Length(FPages) then exit;
  n := job.N;
  FAnswered := True;
  FRefused := 0;
  start := Int64(p) * FPageSize;
  if FPageSize = UnkeyedLimit then
  begin
    if n > UnkeyedLimit then
    begin
      n := UnkeyedLimit;
      SetLength(job.Rows, n);
      FProblem := 'Only the first 100,000 rows: this table has no primary key.';
    end;
    FExact := n;
  end
  else if not job.Reversed then
  begin
    if n < job.Limit then
    begin
      if (n > 0) or (p = 0) then FExact := start + n
      else
      begin
        { there are fewer than thought }
        FExact := -1;
        FEstimate := start;
        FSeen := Min(FSeen, start);
        AskCount(False);
      end;
    end
    else
    begin
      FSeen := Max(FSeen, start + n);
      if (FExact >= 0) and (start + n > FExact) then
      begin
        FExact := -1;                  { rows were added meanwhile }
        AskCount(False);
      end;
      if (FExact < 0) and (FEstimate <= start + n) then FEstimate := start + n + 1;
    end;
  end;
  FPages[p].Have := True;
  SetLength(FPages[p].Rows, n);
  for i := 0 to n - 1 do
    if job.Reversed then FPages[p].Rows[i] := job.Rows[n - 1 - i] else FPages[p].Rows[i] := job.Rows[i];
  if n > 0 then
  begin
    FPages[p].First := AnchorOf(FPages[p].Rows[0]);
    FPages[p].Last := AnchorOf(FPages[p].Rows[n - 1]);
  end;
  Inc(FClock);
  FPages[p].Used := FClock;
  Inc(FCached);
  if FCached > CachedPages then
  begin
    oldest := -1;
    for i := 0 to High(FPages) do
      if FPages[i].Have and ((oldest < 0) or (FPages[i].Used < FPages[oldest].Used)) then oldest := i;
    { its ends stay known: they cost little and keep jumps short }
    FPages[oldest].Have := False;
    FPages[oldest].Rows := nil;
    Dec(FCached);
  end;
  FSource.Changed(puAll);
end;

function TSqlRowset.Count: Integer;
var
  n: Int64;
begin
  if FExact >= 0 then n := FExact else n := Max(FSeen, FEstimate);
  { leave room for the title row }
  Result := Max(0, Min(n, High(Integer) - 1));
end;

function TSqlRowset.TotalCount: Integer;
begin
  if not FFiltered then exit(Count);
  if FTotal >= 0 then exit(Min(FTotal, High(Integer)));
  Result := Count;
  if FTable.Info.RowsAbout then Result := Max(Result, FTable.Info.RowCount);
end;

function TSqlRowset.Loading: Boolean;
begin
  Result := not FAnswered and (FExact <> 0) and (FProblem = '');
end;

function TSqlRowset.CountExact: Boolean;
begin
  Result := FExact >= 0;
end;

function TSqlRowset.Problem: string;
begin
  Result := FProblem;
end;

function ShownValue(const column: TBrowseColumn; const v: uDbTypes.TDbValue): uDataSource.TDbValue;
begin
  if v.State = uDbTypes.dsNull then exit(uDataSource.DbNull);
  if column.Binary then
  begin
    { the size was fetched, or the bytes themselves where they serve to tell rows apart }
    if v.Kind = uDbTypes.dkInteger then exit(uDataSource.DbValue('(binary, ' + v.Text + ' bytes)'));
    exit(uDataSource.DbValue('(binary, ' + IntToStr(Length(v.Text)) + ' bytes)'));
  end;
  if v.Kind = uDbTypes.dkBinary then exit(uDataSource.DbValue('(binary, ' + IntToStr(Length(v.Text)) + ' bytes)'));
  if v.State = uDbTypes.dsBad then exit(uDataSource.DbValue('(not valid text)'));
  Result := uDataSource.DbValue(v.Text);
  if column.Kind = uDataSource.dkBool then
  begin
    if (v.Text = 't') or (v.Text = '1') then Result.Text := '1'
    else if (v.Text = 'f') or (v.Text = '0') then Result.Text := '0';
  end;
end;

function TSqlRowset.ValueOf(row: Integer; const ref: TColRef): uDataSource.TDbValue;
var
  c, p, i: Integer;
begin
  c := RefColumn(FBrowse, ref);
  if (c < 0) or (row < 0) then exit(uDataSource.DbNull);
  p := row div FPageSize;
  i := row - p * FPageSize;
  if (p < Length(FPages)) and FPages[p].Have then
  begin
    Inc(FClock);
    FPages[p].Used := FClock;
    { fetch ahead, in the direction one is near }
    if FPageSize = PageSize then
    begin
      if (i > PageSize - 60) and (Count > (p + 1) * PageSize) then Request(p + 1, False)
      else if (i < 60) and (p > 0) then Request(p - 1, False);
    end;
    if i < Length(FPages[p].Rows) then exit(ShownValue(FBrowse.Columns[c], FPages[p].Rows[i][c]));
    Result := uDataSource.DbValue('');
    exit;
  end;
  Request(p, True);
  Result.State := uDataSource.dsPending;
  Result.Text := '';
end;

function TSqlRowset.Value(row, col: Integer): uDataSource.TDbValue;
begin
  Result := ValueOf(row, FView.Columns[col]);
end;

function TSqlRowset.RowKey(row: Integer): string;
var
  p, i, c: Integer;
begin
  Result := '';
  p := row div FPageSize;
  i := row - p * FPageSize;
  if (row < 0) or (p >= Length(FPages)) or not FPages[p].Have or (i >= Length(FPages[p].Rows)) then exit;
  for c in FTable.Browse.Key do
  begin
    if Result <> '' then Result := Result + #31;
    Result := Result + FPages[p].Rows[i][c].Text;
  end;
end;

function TSqlRowset.FindRow(const key: string): Integer;
var
  p, i: Integer;
begin
  for p := 0 to High(FPages) do
    if FPages[p].Have then
      for i := 0 to High(FPages[p].Rows) do
        if RowKey(p * FPageSize + i) = key then exit(p * FPageSize + i);
  Result := -1;
end;

{ -1: not here yet }
function TSqlRowset.RelatedCount(row: Integer; const path: TLinkPath): Integer;
var
  r: TColRef;
  b: TBrowse;
  v: TView;
  c, p, i, k: Integer;
  binder: TBinder;
  e: TAskEntry;
  w, sql: string;
  pending: Boolean;
  found: uDataSource.TDbValue;
begin
  r := PathRef(path, '', suCount);
  if RefColumn(FBrowse, r) >= 0 then                 { a column of the view already }
  begin
    found := ValueOf(row, r);
    if found.State <> uDataSource.dsFull then exit(-1);
    exit(StrToIntDef(found.Text, 0));
  end;
  Result := -1;
  p := row div FPageSize;
  i := row - p * FPageSize;
  if (row < 0) or (p >= Length(FPages)) or not FPages[p].Have or (i >= Length(FPages[p].Rows)) then exit;
  v := Default(TView);
  v.Table := FView.Table;
  b := FSource.Shape(FTable, v, [r]);
  c := RefColumn(b, r);
  if (c < 0) or (Length(FTable.Browse.Key) = 0) then exit(0);
  binder := TBinder.Create;
  try
    binder.Dialect := b.Dialect;
    w := '';
    for k in FTable.Browse.Key do
    begin
      if w <> '' then w := w + ' and ';
      if b.Columns[k].Raw then w := w + b.Columns[k].Name else w := w + SqlName(b.Dialect, b.Columns[k].Name);
      w := w + ' = ' + binder.Put(FPages[p].Rows[i][k]);
    end;
    sql := 'select ' + SqlName(b.Dialect, b.Columns[c].Name) + ' from ' + b.Table + ' where ' + w;
    e := TAskEntry(FSource.Ask(sql, binder.Params, pending));
  finally
    binder.Free;
  end;
  if e = nil then exit;
  if Length(e.Rows) = 0 then exit(0);
  Result := StrToIntDef(e.Rows[0][0].Text, 0);
end;

function TSqlRowset.Values(const ref: TColRef; limit: Integer; out more: Boolean): TValueCounts;
var
  pending: Boolean;
begin
  Result := FSource.ValueList(FView, ref, limit, more, pending);
end;

{ ---- changing ---- }

function TSqlShot.Copy_: TRecordShot;
var
  s: TSqlShot;
begin
  s := TSqlShot.Create;
  s.Table := Table;
  s.Key := Key;
  s.Values := Copy(Values);
  s.Raw := Copy(Raw);
  Result := s;
end;

function TSqlSource.TableOfName(const name: string): TSqlTable;
begin
  Result := Tbl(name);
end;

function TSqlSource.ShotOf(t: TSqlTable; const row: TDbRow; const key: string): TRecordShot;
var
  s: TSqlShot;
  i: Integer;
begin
  s := TSqlShot.Create;
  s.Table := t.Info.Name;
  s.Key := key;
  SetLength(s.Raw, t.Browse.Shown);
  SetLength(s.Values, t.Browse.Shown);
  for i := 0 to t.Browse.Shown - 1 do
  begin
    s.Raw[i] := row[i];
    s.Values[i] := ShownValue(t.Browse.Columns[i], row[i]);
    { only the size of bytes was fetched: that is what is compared }
    if t.Browse.Columns[i].Binary and (row[i].State = uDbTypes.dsFull) and (row[i].Kind = uDbTypes.dkInteger) then
    begin
      s.Raw[i].State := uDbTypes.dsPreview;
      s.Raw[i].Kind := uDbTypes.dkBinary;
      s.Raw[i].FullSize := StrToInt64Def(row[i].Text, 0);
      s.Raw[i].Text := '';
    end;
  end;
  Result := s;
end;

function TSqlRowset.Shot(row: Integer): TRecordShot;
var
  p, i: Integer;
begin
  Result := nil;
  if (row < 0) or (FView.Table = '') then exit;
  p := row div FPageSize;
  i := row - p * FPageSize;
  if (p >= Length(FPages)) or not FPages[p].Have or (i >= Length(FPages[p].Rows)) then exit;
  Result := FSource.ShotOf(FTable, FPages[p].Rows[i], RowKey(row));
end;

{ the changed record in place, so that it does not move or vanish under one's hands.  Columns of related tables are
  asked again by the caller reading the rows anew }
procedure TSqlRowset.Patch(const oldKey: string; const after: TDbRow);
var
  p, i, c: Integer;
  v: uDbTypes.TDbValue;
begin
  for p := 0 to High(FPages) do
    if FPages[p].Have then
      for i := 0 to High(FPages[p].Rows) do
        if RowKey(p * FPageSize + i) = oldKey then
        begin
          for c := 0 to High(after) do
          begin
            v := after[c];
            { bytes are shown by their size, as when read }
            if FBrowse.Columns[c].Binary and (v.State = uDbTypes.dsFull) and (FPages[p].Rows[i][c].Kind = uDbTypes.dkInteger) then
              v := DbText(IntToStr(Length(v.Text)), uDbTypes.dkInteger);
            FPages[p].Rows[i][c] := v;
          end;
          exit;
        end;
end;

procedure TSqlSource.AllowChanges(yes: Boolean);
begin
  FAllowed := yes;
end;

function TSqlSource.WhyNotWritable(const table: string): string;
var
  t: TSqlTable;
begin
  t := Tbl(table);
  if t.Cat.IsView then Result := 'a view, made from other tables'
  else if Length(t.Cat.Key) = 0 then Result := 'no primary key: nothing tells two equal rows apart'
  else if not FAllowed then Result := 'this connection is set to look only'
  else Result := '';
end;

function TSqlSource.WhyColumnNotWritable(const table: string; column: Integer): string;
begin
  Result := uSqlWrite.WhyColumnNotWritable(Tbl(table).Cat, column);
end;

procedure TSqlSource.Send(job: TWriteJob);
begin
  if FWriter = nil then FWriter := TWriteWorker.Create(FConn, FPassword);
  FWriter.Add(job);
end;

function EditValue(const t: TCatTable; const c: TEditChange): TChange;
begin
  if c.Value.State = uDataSource.dsNull then Result := Change(c.Column, uDbTypes.DbNull)
  else Result := Change(c.Column, TypedValue(t, c.Column, c.Value.Text));
end;

procedure TSqlSource.StartChange(shot: TRecordShot; const changes: TEditChanges);
var
  job: TWriteJob;
  i: Integer;
begin
  if Writing or not FAllowed then exit;
  job := TWriteJob.Create;
  job.Kind := wkChange;
  job.Name := shot.Table;
  job.Table := Tbl(shot.Table).Cat;
  SetLength(job.Shown, 1);
  job.Shown[0] := Copy(TSqlShot(shot).Raw);
  SetLength(job.Changes, Length(changes));
  for i := 0 to High(changes) do job.Changes[i] := EditValue(job.Table, changes[i]);
  Send(job);
end;

procedure TSqlSource.StartAdd(const table: string; const changes: TEditChanges);
var
  job: TWriteJob;
  i: Integer;
begin
  if Writing or not FAllowed then exit;
  job := TWriteJob.Create;
  job.Kind := wkAdd;
  job.Name := table;
  job.Table := Tbl(table).Cat;
  SetLength(job.Changes, Length(changes));
  for i := 0 to High(changes) do job.Changes[i] := EditValue(job.Table, changes[i]);
  Send(job);
end;

procedure TSqlSource.StartDelete(const shots: TRecordShots);
var
  job: TWriteJob;
  i: Integer;
begin
  if Writing or not FAllowed or (Length(shots) = 0) then exit;
  job := TWriteJob.Create;
  job.Kind := wkDelete;
  job.Name := shots[0].Table;
  job.Table := Tbl(job.Name).Cat;
  SetLength(job.Shown, Length(shots));
  for i := 0 to High(shots) do job.Shown[i] := Copy(TSqlShot(shots[i]).Raw);
  Send(job);
end;

procedure TSqlSource.StartUndo(redo: Boolean);
var
  job: TWriteJob;
begin
  if Writing or not FAllowed or not CanUndo(redo) then exit;
  job := TWriteJob.Create;
  if redo then job.Kind := wkRedo else job.Kind := wkUndo;
  Send(job);
end;

function TSqlSource.CanUndo(redo: Boolean): Boolean;
begin
  Result := (FWriter <> nil) and FWriter.CanUndo(redo);
end;

function TSqlSource.Writing: Boolean;
begin
  Result := (FWriter <> nil) and FWriter.Busy;
end;

{ the answer of the writing thread, turned into what the window understands }
procedure TSqlSource.Written(job: TWriteJob);
var
  t: TSqlTable;
  r: TWriteReport;
  i, k: Integer;
  key, name: string;
  relinked: Boolean;
  l: TLink;
  change: TChange;

  function KeyOf(const row: TDbRow): string;
  var
    c: Integer;
  begin
    Result := '';
    if row = nil then exit;
    for c in t.Browse.Key do
    begin
      if Result <> '' then Result := Result + #31;
      Result := Result + row[c].Text;
    end;
  end;

begin
  if job = nil then exit;
  r := Default(TWriteReport);
  case job.Kind of
    wkChange: r.What := wwChange;
    wkAdd: r.What := wwAdd;
    wkDelete: r.What := wwDelete;
    wkUndo: r.What := wwUndo;
  else
    r.What := wwRedo;
  end;
  r.Table := job.Name;
  r.Column := job.Column;
  r.Detail := job.Detail;
  r.NoUndo := job.NoUndo;
  t := nil;
  if FTables.IndexOf(job.Name) >= 0 then t := TableOfName(job.Name);
  if job.Refused <> '' then
  begin
    if job.Lost then r.State := wsNotSaved else r.State := wsRefused;
    r.Said := job.Refused;
  end
  else
    case job.Done.Outcome of
      wrSaved:
        begin
          r.State := wsSaved;
          case job.Done.Op of
            opAdd: r.Said := 'Added.';
            opDelete: r.Said := 'Deleted.';
          else
            r.Said := 'Saved.';
          end;
          if (t <> nil) and (job.Done.Op <> opDelete) and (Length(job.Done.After) > 0) then r.Key := KeyOf(job.Done.After[0]);
          if (job.Kind = wkChange) and (t <> nil) then
          begin
            key := KeyOf(job.Shown[0]);
            { columns from elsewhere have to be read again only when what leads to them was changed }
            r.Patched := True;
            relinked := False;
            for l in Links do
              if l.FromTable = job.Name then
                for name in l.FromCols do
                  for change in job.Changes do
                    if SameText(job.Table.Columns[change.Column].Name, name) then relinked := True;
            for i := 0 to FRowsets.Count - 1 do
              if TSqlRowset(FRowsets[i]).FTable = t then
              begin
                for k := t.Browse.Shown to High(TSqlRowset(FRowsets[i]).FBrowse.Columns) do
                  if (relinked and (Length(TSqlRowset(FRowsets[i]).FBrowse.Columns[k].Ref.Path) > 0)) or
                    (TSqlRowset(FRowsets[i]).FBrowse.Columns[k].Ref.Formula <> '') then r.Patched := False;
                TSqlRowset(FRowsets[i]).Patch(key, job.Done.After[0]);
              end;
          end;
          { looked up before: may be different now }
          ClearValues;
          FAsked.Clear;
        end;
      wrConflict:
        begin
          r.State := wsConflict;
          r.Said := 'Someone else has changed this record.';
          if job.Kind in [wkUndo, wkRedo] then r.Said := 'The record has been changed since, so this cannot be undone.';
          if job.Kind = wkDelete then r.Said := 'Someone else has changed a record. Nothing was deleted.';
          if (t <> nil) and (job.Done.Theirs <> nil) then r.Theirs := ShotOf(t, job.Done.Theirs, KeyOf(job.Done.Theirs));
        end;
      wrGone:
        begin
          r.State := wsGone;
          r.Said := 'This record is not there any more.';
        end;
      wrNotSaved:
        begin
          r.State := wsNotSaved;
          r.Said := 'The connection was lost. Nothing was saved.';
        end;
    else
      r.State := wsUncertain;
      r.Said := 'The connection was lost while saving, and whether it was saved cannot be told. Refresh (F5) and look.';
    end;
  job.Free;
  FReport.Theirs.Free;
  FReport := r;
  FReported := True;
  Changed(puAll);
end;

function TSqlSource.TakeReport(out r: TWriteReport): Boolean;
begin
  Result := FReported;
  r := FReport;
  FReported := False;
  FReport := Default(TWriteReport);
end;

end.
