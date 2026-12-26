{ mkdata - a database browser and editor
  License: GPL-3.0-or-later

  Changing data: one record, one transaction.  Lock, look, compare, write, read back.  Every UPDATE and DELETE names one
  record by its whole key and must match exactly one row.  This is the only unit that opens a writing session, and it is
  mkdata's own, so that no other program can link it by accident.

  A refusal by the database is an EDbError, and nothing has changed.  What else can happen is in the result's Outcome. }
unit uSqlWrite;
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uDbTypes, uDbSession, uDbCatalog, uSqlText;

const
  MostAtOnce = 1000;                   { records deleted or put back in one transaction }

type
  TDbRows = array of TDbRow;           { each with every column of the table, in the catalogue's order }
  TColumnList = array of Integer;

  TChange = record
    Column: Integer;
    Value: TDbValue;                   { its Kind says how it is sent: TypedValue }
  end;
  TChanges = array of TChange;

  TWriteOp = (opChange, opAdd, opDelete);
  { wrSaved: done.  wrConflict: someone else changed the record; Theirs is what is there.  wrGone: it is not there any
    more.  wrNotSaved: the line was lost and nothing was saved.  wrUncertain: the line was lost and it is not known yet:
    Settle.  Only after wrSaved and wrUncertain may anything have changed }
  TWriteOutcome = (wrSaved, wrConflict, wrGone, wrNotSaved, wrUncertain);

  TWriteResult = record
    Outcome: TWriteOutcome;
    Op: TWriteOp;
    Before, After: TDbRows;            { as read under the lock, and as read back: what undo needs }
    Columns: TColumnList;              { opChange: which were written }
    Theirs: TDbRow;                    { wrConflict }
    Which: Integer;                    { of several records, the one a conflict or a refusal is about }
    TookOthers: string;                { a deletion also removed or emptied records of these tables }
  end;

  TSqlWriter = class
  private
    FConn: TDbConn;
    FPassword: string;
    FTable: TCatTable;
    FSession: TDbSession;
    FDialect: TSqlDialect;
    FName: string;                     { the table as it is written in SQL }
    FTransactions: Boolean;
    FSelected: TDbRows;                { what the last Select_ handed over }
    FPending: TWriteResult;            { an uncertain save }
    FPendingXid: string;
    FWaiting: Boolean;
    FIntended: Boolean;                { the pending "after" is what was sent, not what was read back }
    FWrote: Boolean;                   { a changing statement has been sent in this transaction }
    procedure Take(const row: TDbRow; var stop: Boolean);
    function Ask(const sql: string; const params: TDbValues): TDbRows;
    procedure Need;
    procedure Drop;
    function Mark(n: Integer): string;
    function Quoted(column: Integer): string;
    function ColumnList: string;
    function KeyWhere(var params: TDbValues; const key: TDbValues): string;
    function KeyOf(const row: TDbRow): TDbValues;
    function Fetch(const key: TDbValues; lock: Boolean; out row: TDbRow): Boolean;
    function Stands(const row: TDbRow): Boolean;
    procedure Check(column: Integer; const v: TDbValue);
    function Outcome_: string;
    procedure Start;
    procedure Abandon;
    function Failed(var r: TWriteResult; e: EDbError): Boolean;
    function Finish(var r: TWriteResult): TWriteResult;
    function Dependents(const row: TDbRow): string;
    function InsertRow(const values: TChanges; restoring: Boolean): TDbRow;
  public
    { allowed: the user has ticked "allow changes" for this connection.  t: from the catalogue }
    constructor Create(const conn: TDbConn; const password: string; const t: TCatTable; allowed: Boolean);
    destructor Destroy; override;

    { shown: the record as the user saw it, every column.  Only the changed columns are written }
    function Update(const shown: TDbRow; const changes: TChanges): TWriteResult;
    { columns not named are left to the database's defaults.  restoring: a deleted record put back, identity and all }
    function Insert(const values: array of TChanges; restoring: Boolean = False): TWriteResult;
    function Insert(const values: TChanges): TWriteResult;
    { all or none.  alone: refuse when other records would go with them }
    function Delete(const shown: TDbRows; alone: Boolean = False): TWriteResult;
    { after wrUncertain: ask how it ended.  wrUncertain again while that cannot be told }
    function Settle: TWriteResult;
    { stop asking: how it ended cannot be told (a new record without a known key), and the user has looked }
    procedure GiveUp;
    { a record read by its key, whole; False: there is none }
    function Load(const key: TDbValues; out row: TDbRow): Boolean;
    procedure Cancel;                  { from any thread; a COMMIT that is under way is not stopped }

    property Table: TCatTable read FTable;
    property Transactions: Boolean read FTransactions;    { False: a MyISAM or Aria table; known once connected }
    property Session: TDbSession read FSession;
  end;

{ why nothing in the table can be changed; '' it can }
function WhyNotWritable(const t: TCatTable): string;
{ why this column cannot be typed into; '' it can }
function WhyColumnNotWritable(const t: TCatTable; column: Integer): string;
{ a value for a column, as typed }
function TypedValue(const t: TCatTable; column: Integer; const text: RawByteString): TDbValue;
function Change(column: Integer; const value: TDbValue): TChange;
function SameValue(const a, b: TDbValue): Boolean;
{ one plain sentence about a refusal; the server's own words are in e.Message and e.Full }
function PlainError(const t: TCatTable; e: EDbError): string;

implementation

uses
  uDbPg, uDbMy, uDbLite;

const
  OwnRefusal = 'mkdata';               { in place of a server's code: the message is already the sentence }

function WhyNotWritable(const t: TCatTable): string;
begin
  if t.IsView then Result := 'A view cannot be changed here.'
  else if Length(t.Key) = 0 then Result := 'This table has no primary key, so a single record cannot be picked out.'
  else Result := '';
end;

function WhyColumnNotWritable(const t: TCatTable; column: Integer): string;
begin
  if t.Columns[column].Generated then Result := 'The database works this column out by itself.'
  else if t.Columns[column].NumberOnly then Result := 'The database numbers this column by itself.'
  else Result := '';
end;

function TypedValue(const t: TCatTable; column: Integer; const text: RawByteString): TDbValue;
begin
  Result := DbText(text, t.Columns[column].Kind);
end;

function Change(column: Integer; const value: TDbValue): TChange;
begin
  Result.Column := column;
  Result.Value := value;
end;

{ byte for byte: a database may call "Smith" and "SMITH" equal, the person looking does not }
function SameValue(const a, b: TDbValue): Boolean;
begin
  if (a.State = dsNull) or (b.State = dsNull) then exit(a.State = b.State);
  { only the start was shown: it and the size }
  if a.State = dsPreview then
    exit((Length(b.Text) = a.FullSize) and (CompareByte(Pointer(a.Text)^, Pointer(b.Text)^, Length(a.Text)) = 0));
  Result := (Length(a.Text) = Length(b.Text)) and (CompareByte(Pointer(a.Text)^, Pointer(b.Text)^, Length(a.Text)) = 0);
end;

function SameRow(const a, b: TDbRow): Boolean;
var
  i: Integer;
begin
  if Length(a) <> Length(b) then exit(False);
  for i := 0 to High(a) do
    if not SameValue(a[i], b[i]) then exit(False);
  Result := True;
end;

function Between(const s, a, b: string): string;
var
  i, j: Integer;
begin
  Result := '';
  i := Pos(a, s);
  if i = 0 then exit;
  Inc(i, Length(a));
  j := Pos(b, s, i);
  if j > 0 then Result := Copy(s, i, j - i);
end;

function PlainError(const t: TCatTable; e: EDbError): string;
var
  what: string;
  i: Integer;
begin
  if e.Code = OwnRefusal then exit(e.Message);
  what := e.Column;
  { PostgreSQL names the columns in its detail line; MariaDB the index, often called as its column }
  if what = '' then what := Between(e.Full, 'Key (', ')=(');
  if (what = '') and (e.Constraint = 'PRIMARY') and (Length(t.Key) = 1) then what := t.Columns[t.Key[0]].Name;
  if what = '' then
    for i := 0 to High(t.Columns) do
      if SameText(t.Columns[i].Name, e.Constraint) then what := t.Columns[i].Name;
  case e.ErrClass of
    ecUnique:
      if what <> '' then Result := 'Another record already has this ' + what + '.'
      else Result := 'Another record already has one of these values.';
    ecForeignKey:
      if Pos('still referenced', e.Full) + Pos('Cannot delete or update a parent', e.Message) > 0 then
        Result := 'Other records point at this one, so it has to stay as it is.'
      else if what <> '' then Result := 'There is no record that this ' + what + ' could point at.'
      else Result := 'A value points at a record that is not there, or records point at this one.';
    ecNotNull:
      if what <> '' then Result := what + ' cannot be left empty.' else Result := 'A value is missing.';
    ecCheck:
      if e.Constraint <> '' then Result := 'The database''s rule "' + e.Constraint + '" does not allow this.'
      else Result := 'A rule of the database does not allow this.';
    ecTooLong:
      if what <> '' then Result := 'This is too long for ' + what + '.' else Result := 'A value is too long for its column.';
    ecBadValue:
      if what <> '' then Result := 'This is not a value ' + what + ' can hold.' else Result := 'A value does not suit its column.';
    ecDenied: Result := 'You are not allowed to change this.';
    ecLocked: Result := 'Someone else is changing this record just now. Try again in a moment.';
    ecDeadlock: Result := 'Two changes got in each other''s way, and this one was given up. Try again.';
    ecCancelled: Result := 'Stopped. Nothing was saved.';
    ecLost: Result := 'The connection was lost. Nothing was saved.';
  else
    Result := e.Message;
  end;
end;

constructor TSqlWriter.Create(const conn: TDbConn; const password: string; const t: TCatTable; allowed: Boolean);
var
  why: string;
begin
  inherited Create;
  if not allowed then raise EDbError.CreateDb(ecDenied, 'Changes are not allowed on this connection.');
  why := WhyNotWritable(t);
  if why <> '' then raise EDbError.CreateDb(ecDenied, why);
  FConn := conn;
  FPassword := password;
  FTable := t;
  FTransactions := True;
  case conn.Kind of
    skPostgres: FSession := TPgSession.Create;
    skSqlite: FSession := TLiteSession.Create;
  else
    FSession := TMySession.Create;
  end;
  FDialect := FSession.Dialect;
  FName := TableRef(FDialect, t.Schema, t.Name, t.Current);
end;

destructor TSqlWriter.Destroy;
begin
  FSession.Free;
  inherited Destroy;
end;

procedure TSqlWriter.Take(const row: TDbRow; var stop: Boolean);
begin
  System.Insert(Copy(row), FSelected, Length(FSelected));
end;

function TSqlWriter.Ask(const sql: string; const params: TDbValues): TDbRows;
var
  cols: TDbResultColumns;
begin
  FSelected := nil;
  FSession.Run(sql, params, @Take, cols);
  Result := FSelected;
  FSelected := nil;
end;

procedure TSqlWriter.Need;
var
  one: TDbValues;
  rows: TDbRows;
begin
  if FSession.Connected then exit;
  try
    FSession.Connect(FConn, FPassword, False);
  except
    { short of being turned away, a server that cannot be reached is a lost line }
    on e: EDbError do
    begin
      if (e.ErrClass <> ecDenied) and not e.NeedPassword then e.ErrClass := ecLost;
      raise;
    end;
  end;
  if FDialect = sdMysql then
  begin
    { a typed 0 stays 0 in a numbered column, and a deleted record with it can be put back }
    FSession.Exec('set session sql_mode = concat(@@sql_mode, '',NO_AUTO_VALUE_ON_ZERO'')');
    one := nil;
    SetLength(one, 1);
    one[0] := DbText(FTable.Name);
    rows := Ask('select e.transactions from information_schema.tables t join information_schema.engines e on e.engine = t.engine ' +
      'where t.table_schema = database() and t.table_name = ?1', one);
    FTransactions := (Length(rows) = 0) or (rows[0][0].Text = 'YES');
  end;
end;

procedure TSqlWriter.Drop;
begin
  FSession.Disconnect;
end;

function TSqlWriter.Mark(n: Integer): string;
begin
  if FDialect = sdPostgres then Result := '$' + IntToStr(n) else Result := '?' + IntToStr(n);
end;

function TSqlWriter.Quoted(column: Integer): string;
begin
  Result := SqlName(FDialect, FTable.Columns[column].Name);
end;

function TSqlWriter.ColumnList: string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(FTable.Columns) do
  begin
    if i > 0 then Result := Result + ', ';
    Result := Result + Quoted(i);
  end;
end;

function TSqlWriter.KeyWhere(var params: TDbValues; const key: TDbValues): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(FTable.Key) do
  begin
    System.Insert(key[i], params, Length(params));
    if Result <> '' then Result := Result + ' and ';
    Result := Result + Quoted(FTable.Key[i]) + ' = ' + Mark(Length(params));
  end;
end;

function TSqlWriter.KeyOf(const row: TDbRow): TDbValues;
var
  i: Integer;
begin
  Result := nil;
  SetLength(Result, Length(FTable.Key));
  for i := 0 to High(Result) do
  begin
    Result[i] := row[FTable.Key[i]];
    { SQLite lets a key be empty, and then it names nothing }
    if Result[i].State <> dsFull then
      raise EDbError.CreateDb(ecDenied, 'This record has an empty key, so it cannot be picked out.');
  end;
end;

{ lock: hold the record until the transaction ends.  SQLite's write transaction holds the whole file already }
function TSqlWriter.Fetch(const key: TDbValues; lock: Boolean; out row: TDbRow): Boolean;
var
  params: TDbValues;
  rows: TDbRows;
  sql: string;
begin
  params := nil;
  sql := 'select ' + ColumnList + ' from ' + FName + ' where ' + KeyWhere(params, key);
  if lock and (FDialect <> sdSqlite) then sql := sql + ' for update';
  rows := Ask(sql, params);
  if Length(rows) > 1 then raise EDbError.CreateDb(ecOther, 'The key names more than one record. Nothing was changed.');
  Result := Length(rows) = 1;
  if Result then row := rows[0] else row := nil;
end;

function TSqlWriter.Load(const key: TDbValues; out row: TDbRow): Boolean;
begin
  Need;
  try
    Result := Fetch(key, False, row);
  except
    on e: EDbError do
    begin
      if e.ErrClass <> ecLost then raise;
      Drop;
      Need;
      Result := Fetch(key, False, row);
    end;
  end;
end;

{ after a statement that changed something: what can be said when the rest does not go as it should }
function TSqlWriter.Outcome_: string;
begin
  if FTransactions then Result := 'Nothing was saved.'
  else Result := 'This table has no transactions, so it may have been saved all the same: look again.';
end;

{ what was shown is what is there }
function TSqlWriter.Stands(const row: TDbRow): Boolean;
var
  now: TDbRow;
begin
  Result := Fetch(KeyOf(row), True, now) and SameRow(row, now);
end;

{ the database would round some of these without a word, or take them for something else }
procedure TSqlWriter.Check(column: Integer; const v: TDbValue);
var
  s, scale: string;
  i, n, places: Integer;
  whole, ok: Boolean;

  procedure Refuse(const why: string);
  var
    e: EDbError;
  begin
    e := EDbError.CreateDb(ecBadValue, why, OwnRefusal);
    e.Column := FTable.Columns[column].Name;
    raise e;
  end;

  function Digits: Boolean;
  var
    from: Integer;
  begin
    from := i;
    while (i <= n) and (s[i] in ['0'..'9']) do Inc(i);
    Result := i > from;
  end;

begin
  if (v.State <> dsFull) or not (v.Kind in [uDbTypes.dkInteger, uDbTypes.dkDecimal, uDbTypes.dkFloat]) then exit;
  s := v.Text;
  if (v.Kind <> uDbTypes.dkInteger) and ((s = 'NaN') or (s = 'Infinity') or (s = '-Infinity') or (s = 'Inf') or (s = '-Inf')) then exit;
  n := Length(s);
  i := 1;
  if (i <= n) and (s[i] = '-') then Inc(i);
  ok := Digits;
  whole := True;
  places := 0;
  if ok and (i <= n) and (s[i] = '.') then
  begin
    Inc(i);
    places := i;
    ok := Digits;
    { zeros at the end are no places lost }
    n := i - 1;
    while (n >= places) and (s[n] = '0') do Dec(n);
    places := n - places + 1;
    n := Length(s);
    whole := False;
  end;
  if ok and (v.Kind = uDbTypes.dkFloat) and (i <= n) and (s[i] in ['e', 'E']) then
  begin
    Inc(i);
    if (i <= n) and (s[i] in ['+', '-']) then Inc(i);
    ok := Digits;
  end;
  if not ok or (i <= n) then Refuse(FTable.Columns[column].Name + ' takes a number.');
  if (v.Kind = uDbTypes.dkInteger) and not whole then Refuse(FTable.Columns[column].Name + ' takes a whole number.');
  { numeric(12,2): PostgreSQL, and MariaDB too, would round further places away.  SQLite keeps what it is given }
  if (v.Kind = uDbTypes.dkDecimal) and (FDialect <> sdSqlite) then
  begin
    scale := Between(FTable.Columns[column].TypeName, ',', ')');
    if (scale <> '') and (places > StrToIntDef(scale, MaxInt)) then
      Refuse(FTable.Columns[column].Name + ' holds ' + scale + ' places after the point.');
  end;
end;

procedure TSqlWriter.Start;
begin
  if FWaiting then raise EDbError.CreateDb(ecOther, 'The last save is not certain yet.');
  Need;
  FWrote := False;
  try
    FSession.BeginWrite;
  except
    on e: EDbError do
    begin
      if e.ErrClass <> ecLost then raise;
      Drop;                            { it died while nothing was being said: nothing is at stake, connect anew }
      Need;
      FSession.BeginWrite;
    end;
  end;
end;

procedure TSqlWriter.Abandon;
begin
  try
    if FSession.Connected then FSession.Rollback;
  except
    on EDbError do Drop;              { a connection that cannot roll back ends, and the server does it }
  end;
end;

{ an error before COMMIT.  True: the result says what happened; False: nothing did, and the error goes on }
function TSqlWriter.Failed(var r: TWriteResult; e: EDbError): Boolean;
begin
  if e.ErrClass = ecLost then Drop else Abandon;
  { without transactions what was sent may have been done all the same }
  Result := (e.ErrClass = ecLost) and FWrote and not FTransactions;
  if not Result then exit;
  r.Outcome := wrUncertain;
  FPending := r;
  FPendingXid := '';
  FIntended := True;
  FWaiting := True;
  r := Settle;
end;

function TSqlWriter.Finish(var r: TWriteResult): TWriteResult;
var
  rows: TDbRows;
  xid: string;
begin
  xid := '';
  { PostgreSQL can be asked afterwards how a transaction ended, if its number is known }
  if FDialect = sdPostgres then
  begin
    if FSession.ServerVersion >= 130000 then rows := Ask('select pg_catalog.pg_current_xact_id_if_assigned()', nil)
    else rows := Ask('select pg_catalog.txid_current_if_assigned()', nil);
    if (Length(rows) = 1) and (rows[0][0].State = dsFull) then xid := rows[0][0].Text;
  end;
  r.Outcome := wrSaved;
  try
    FSession.Commit;
  except
    on e: EDbError do
    begin
      if e.ErrClass <> ecLost then
      begin
        Abandon;                       { a rule checked only now, a lock: not saved }
        raise;
      end;
      Drop;
      r.Outcome := wrUncertain;
      FPending := r;
      FPendingXid := xid;
      FIntended := False;
      FWaiting := True;
      r := Settle;
    end;
  end;
  Result := r;
end;

procedure TSqlWriter.GiveUp;
begin
  FWaiting := False;
  FPending := Default(TWriteResult);
end;

function TSqlWriter.Settle: TWriteResult;
var
  ended: TWriteResult;
  params: TDbValues;
  rows: TDbRows;
  now: TDbRow;
  state, sql: string;
  i, after, before, gone: Integer;
  there: Boolean;

  { what was only sent says nothing about the columns a trigger or a default fills in: the written ones are compared }
  function AsMeant(const found, meant: TDbRow): Boolean;
  var
    k: Integer;
  begin
    if not FIntended or (ended.Op <> opChange) then exit(SameRow(found, meant));
    for k in ended.Columns do
      if not SameValue(meant[k], found[k]) then exit(False);
    ended.After[0] := found;           { undo is checked against the record as it really is }
    AsMeant := True;
  end;

  procedure Done(outcome: TWriteOutcome);
  begin
    ended.Outcome := outcome;
    FWaiting := False;
    FPending := Default(TWriteResult);
  end;

begin
  if not FWaiting then raise EDbError.CreateDb(ecOther, 'There is nothing to settle.');
  ended := FPending;
  try try
    Need;
    if FDialect = sdPostgres then
    begin
      if FPendingXid = '' then
      begin
        Done(wrSaved);                   { no number: the transaction changed nothing }
        exit;
      end;
      params := nil;
      SetLength(params, 1);
      params[0] := DbText(FPendingXid);
      if FSession.ServerVersion >= 130000 then sql := 'select pg_catalog.pg_xact_status($1::xid8)'
      else sql := 'select pg_catalog.txid_status($1::bigint)';
      for i := 1 to 20 do
      begin
        rows := Ask(sql, params);
        if Length(rows) = 1 then state := rows[0][0].Text else state := '';
        if state <> 'in progress' then break;
        Sleep(100);
      end;
      if state = 'committed' then Done(wrSaved)
      else if state = 'aborted' then Done(wrNotSaved);
      exit;
    end;
    { a locking read waits for a COMMIT that is still on its way, so what it finds is how it ended }
    FSession.BeginWrite;
    try
      if ended.Op = opDelete then
      begin
        gone := 0;
        before := 0;
        for i := 0 to High(ended.Before) do
          if not Fetch(KeyOf(ended.Before[i]), True, now) then Inc(gone)
          else if SameRow(now, ended.Before[i]) then Inc(before);
        if gone = Length(ended.Before) then Done(wrSaved)
        else if before = Length(ended.Before) then Done(wrNotSaved)
        else Done(wrConflict);
      end
      else
      begin
        after := 0;
        before := 0;
        gone := 0;
        for i := 0 to High(ended.After) do
        begin
          { a new record whose key is not known cannot be looked for }
          if ended.After[i] = nil then exit;
          there := Fetch(KeyOf(ended.After[i]), True, now);
          if there and AsMeant(now, ended.After[i]) then Inc(after)
          else
          begin
            if not there then Inc(gone);
            if ended.Op = opAdd then
            begin
              if not there then Inc(before);
            end
            else
            begin
              { the key may have been what changed: the record as it was is under the old one }
              if not there then there := Fetch(KeyOf(ended.Before[i]), True, now);
              if there and SameRow(now, ended.Before[i]) then Inc(before);
            end;
          end;
        end;
        if after = Length(ended.After) then Done(wrSaved)
        else if before = Length(ended.After) then Done(wrNotSaved)
        else
        begin
          ended.Theirs := now;
          if (ended.Op = opChange) and (now = nil) then Done(wrGone) else Done(wrConflict);
        end;
      end;
    finally
      Abandon;
    end;
  except
    on e: EDbError do
    begin
      if e.ErrClass = ecLost then Drop;    { still no line: ask again later }
      ended.Outcome := wrUncertain;
    end;
  end;
  finally
    Result := ended;
  end;
end;

function TSqlWriter.Update(const shown: TDbRow; const changes: TChanges): TWriteResult;
var
  r: TWriteResult;
  params, key: TDbValues;
  now, after: TDbRow;
  cols: TDbResultColumns;
  sql, why: string;
  i, k: Integer;
begin
  r := Default(TWriteResult);
  r.Op := opChange;
  if Length(changes) = 0 then exit;
  key := KeyOf(shown);
  for i := 0 to High(changes) do
  begin
    why := WhyColumnNotWritable(FTable, changes[i].Column);
    if why <> '' then raise EDbError.CreateDb(ecDenied, why);
    Check(changes[i].Column, changes[i].Value);
  end;
  Start;
  try
    if not Fetch(key, True, now) then
    begin
      Abandon;
      r.Outcome := wrGone;
      exit(r);
    end;
    if not SameRow(shown, now) then
    begin
      Abandon;
      r.Outcome := wrConflict;
      r.Theirs := now;
      exit(r);
    end;
    params := nil;
    sql := '';
    for i := 0 to High(changes) do
    begin
      System.Insert(changes[i].Value, params, Length(params));
      if sql <> '' then sql := sql + ', ';
      { no cast: the column's type is taken, and a value too long for it is refused, where a cast would cut it }
      sql := sql + Quoted(changes[i].Column) + ' = ' + Mark(Length(params));
      System.Insert(changes[i].Column, r.Columns, Length(r.Columns));
      for k := 0 to High(FTable.Key) do
        if FTable.Key[k] = changes[i].Column then key[k] := changes[i].Value;
    end;
    sql := 'update ' + FName + ' set ' + sql + ' where ' + KeyWhere(params, KeyOf(now));
    { a trigger may have the last word on the key }
    if FDialect = sdPostgres then
    begin
      sql := sql + ' returning ';
      for k := 0 to High(FTable.Key) do
      begin
        if k > 0 then sql := sql + ', ';
        sql := sql + Quoted(FTable.Key[k]);
      end;
    end;
    r.Before := TDbRows.Create(now);
    { should the line go while this runs, this is what was meant }
    after := Copy(now);
    for i := 0 to High(changes) do after[changes[i].Column] := changes[i].Value;
    r.After := TDbRows.Create(after);
    FWrote := True;
    FSelected := nil;
    if FSession.Run(sql, params, @Take, cols) <> 1 then
      raise EDbError.CreateDb(ecOther, 'The change did not reach exactly one record. ' + Outcome_);
    if (FDialect = sdPostgres) and (Length(FSelected) = 1) then key := FSelected[0];
    if not Fetch(key, False, after) then
      raise EDbError.CreateDb(ecOther, 'The record could not be found again after the change. ' + Outcome_);
    r.After := TDbRows.Create(after);
    exit(Finish(r));
  except
    on e: EDbError do
    begin
      if Failed(r, e) then exit(r);
      raise;
    end;
  end;
end;

{ inside a transaction; the record as read back, nil when its key cannot be known }
function TSqlWriter.InsertRow(const values: TChanges; restoring: Boolean): TDbRow;
var
  params, key: TDbValues;
  cols: TDbResultColumns;
  sql, names, marks, returning: string;
  i, k: Integer;
  given, returns, overriding: Boolean;
begin
  params := nil;
  names := '';
  marks := '';
  overriding := False;
  for i := 0 to High(values) do
  begin
    System.Insert(values[i].Value, params, Length(params));
    if names <> '' then
    begin
      names := names + ', ';
      marks := marks + ', ';
    end;
    names := names + Quoted(values[i].Column);
    marks := marks + Mark(Length(params));
    if FTable.Columns[values[i].Column].NumberOnly then overriding := True;
  end;
  sql := 'insert into ' + FName;
  if names <> '' then
  begin
    sql := sql + ' (' + names + ')';
    if overriding and restoring and (FDialect = sdPostgres) then sql := sql + ' overriding system value';
    sql := sql + ' values (' + marks + ')';
  end
  else if FDialect = sdMysql then sql := sql + ' () values ()'
  else sql := sql + ' default values';

  returns := (FDialect = sdPostgres) or ((FDialect = sdMysql) and (FSession.ServerVersion >= 100500)) or
    ((FDialect = sdSqlite) and (FSession.ServerVersion >= 3035000));
  if returns then
  begin
    returning := '';
    for k := 0 to High(FTable.Key) do
    begin
      if k > 0 then returning := returning + ', ';
      returning := returning + Quoted(FTable.Key[k]);
    end;
    sql := sql + ' returning ' + returning;
  end;
  FWrote := True;
  FSelected := nil;
  if returns then
  begin
    FSession.Run(sql, params, @Take, cols);
    if Length(FSelected) <> 1 then raise EDbError.CreateDb(ecOther, 'The database did not add the record.');
    key := FSelected[0];
  end
  else
  begin
    if FSession.Run(sql, params, nil, cols) <> 1 then raise EDbError.CreateDb(ecOther, 'The database did not add the record.');
    key := nil;
    SetLength(key, Length(FTable.Key));
    for k := 0 to High(FTable.Key) do
    begin
      given := False;
      for i := 0 to High(values) do
        if values[i].Column = FTable.Key[k] then
        begin
          key[k] := values[i].Value;
          given := True;
        end;
      if given then continue;
      if not FTable.Columns[FTable.Key[k]].AutoNumber then exit(nil);    { an old server and a default such as uuid() }
      key[k] := DbText(FSession.LastInsertId, uDbTypes.dkInteger);
    end;
  end;
  if not Fetch(key, False, Result) then
    raise EDbError.CreateDb(ecOther, 'The new record could not be found again. ' + Outcome_);
end;

function TSqlWriter.Insert(const values: TChanges): TWriteResult;
var
  one: array of TChanges;
begin
  SetLength(one, 1);
  one[0] := values;
  Result := Insert(one, False);
end;

function TSqlWriter.Insert(const values: array of TChanges; restoring: Boolean): TWriteResult;
var
  r: TWriteResult;
  i, j: Integer;
  why: string;
begin
  r := Default(TWriteResult);
  r.Op := opAdd;
  if Length(values) > MostAtOnce then raise EDbError.CreateDb(ecOther, 'Too many records at once.');
  for i := 0 to High(values) do
    for j := 0 to High(values[i]) do
    begin
      why := WhyColumnNotWritable(FTable, values[i][j].Column);
      if (why <> '') and not (restoring and FTable.Columns[values[i][j].Column].NumberOnly) then
        raise EDbError.CreateDb(ecDenied, why);
      Check(values[i][j].Column, values[i][j].Value);
    end;
  Start;
  try
    SetLength(r.After, Length(values));
    for i := 0 to High(values) do
    begin
      r.Which := i;
      r.After[i] := InsertRow(values[i], restoring);
    end;
    r.Which := 0;
    exit(Finish(r));
  except
    on e: EDbError do
    begin
      if Failed(r, e) then exit(r);
      raise;
    end;
  end;
end;

{ the tables whose records a deletion of this one would take away or empty.  '' none }
function TSqlWriter.Dependents(const row: TDbRow): string;
var
  links: TDbRows;
  one, params: TDbValues;
  i, j, c: Integer;
  child, where, from, dest, id, list: string;

  procedure Count_;
  var
    rows: TDbRows;
    found: Boolean;
  begin
    if where = '' then exit;
    { a table that may not be read must count as touched, and the refusal must not spoil the transaction }
    FSession.Exec('savepoint mk_look');
    try
      rows := Ask('select 1 from ' + child + ' where ' + where + ' limit 1', params);
      found := Length(rows) > 0;
      FSession.Exec('release savepoint mk_look');
    except
      on e: EDbError do
      begin
        if e.ErrClass = ecLost then raise;
        FSession.Exec('rollback to savepoint mk_look');
        found := True;
      end;
    end;
    if found and (Pos(', ' + child + ',', ', ' + Result + ',') = 0) then
    begin
      if Result <> '' then Result := Result + ', ';
      Result := Result + child;
    end;
  end;

  procedure Pair(const childColumn, parentColumn: string);
  var
    k: Integer;
  begin
    for k := 0 to High(FTable.Columns) do
      if SameText(FTable.Columns[k].Name, parentColumn) or
        ((parentColumn = '') and (Length(FTable.Key) > 0) and (k = FTable.Key[Length(params)])) then
      begin
        System.Insert(row[k], params, Length(params));
        if where <> '' then where := where + ' and ';
        where := where + SqlName(FDialect, childColumn) + ' = ' + Mark(Length(params));
        exit;
      end;
  end;

begin
  Result := '';
  one := nil;
  SetLength(one, 1);
  case FDialect of
    { each line: which constraint, the child table, a column of it and the column of this table it points at }
    sdPostgres:
      begin
        one[0] := DbText(FName);
        links := Ask('select c.oid, c.conrelid::regclass, a.attname, b.attname from pg_catalog.pg_constraint c ' +
          'cross join lateral unnest(c.conkey, c.confkey) with ordinality k(child, parent, n) ' +
          'join pg_catalog.pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.child ' +
          'join pg_catalog.pg_attribute b on b.attrelid = c.confrelid and b.attnum = k.parent ' +
          'where c.contype = ''f'' and c.confdeltype in (''c'', ''n'', ''d'') and c.confrelid = $1::regclass order by c.oid, k.n', one);
      end;
    sdMysql:
      begin
        one[0] := DbText(FTable.Name);
        links := Ask('select concat(r.constraint_schema, ''.'', r.constraint_name, ''.'', r.table_name), ' +
          'concat(''`'', replace(k.table_schema, ''`'', ''``''), ''`.`'', replace(k.table_name, ''`'', ''``''), ''`''), ' +
          'k.column_name, k.referenced_column_name from information_schema.referential_constraints r ' +
          'join information_schema.key_column_usage k on k.constraint_schema = r.constraint_schema ' +
          'and k.constraint_name = r.constraint_name and k.table_name = r.table_name ' +
          'where r.unique_constraint_schema = database() and r.referenced_table_name = ?1 ' +
          'and r.delete_rule in (''CASCADE'', ''SET NULL'', ''SET DEFAULT'') order by 1, k.ordinal_position', one);
      end;
  else
    one[0] := DbText(FTable.Name);
    links := Ask('select m.name || ''.'' || f.id, m.name, f."from", f."to" from sqlite_master m ' +
      'join pragma_foreign_key_list(m.name) f where m.type = ''table'' and lower(f."table") = lower(?1) ' +
      'and f.on_delete in (''CASCADE'', ''SET NULL'', ''SET DEFAULT'') order by m.name, f.id, f.seq', one);
  end;
  id := '';
  where := '';
  child := '';
  params := nil;
  for i := 0 to High(links) do
  begin
    if links[i][0].Text <> id then
    begin
      Count_;
      id := links[i][0].Text;
      child := links[i][1].Text;
      if FDialect = sdSqlite then child := SqlName(FDialect, child);
      where := '';
      params := nil;
    end;
    if links[i][3].State = dsNull then Pair(links[i][2].Text, '') else Pair(links[i][2].Text, links[i][3].Text);
  end;
  Count_;
end;

function TSqlWriter.Delete(const shown: TDbRows; alone: Boolean): TWriteResult;
var
  r: TWriteResult;
  params: TDbValues;
  now: TDbRow;
  cols: TDbResultColumns;
  took, one: string;
  i: Integer;
begin
  r := Default(TWriteResult);
  r.Op := opDelete;
  if Length(shown) = 0 then exit(r);
  if Length(shown) > MostAtOnce then raise EDbError.CreateDb(ecOther, 'At most ' + IntToStr(MostAtOnce) + ' records at once.');
  Start;
  try
    if not FTransactions then
      for i := 0 to High(shown) do
      begin
        r.Which := i;
        if not Fetch(KeyOf(shown[i]), True, now) or not SameRow(shown[i], now) then
        begin
          Abandon;
          if now = nil then r.Outcome := wrGone else r.Outcome := wrConflict;
          r.Theirs := now;
          exit(r);
        end;
        { should the line go half way, all of them are asked about, not only those reached }
        System.Insert(now, r.Before, Length(r.Before));
      end;
    for i := 0 to High(shown) do
    begin
      r.Which := i;
      if not Fetch(KeyOf(shown[i]), True, now) then
      begin
        Abandon;
        r.Outcome := wrGone;
        r.Before := nil;
        exit(r);
      end;
      if not SameRow(shown[i], now) then
      begin
        Abandon;
        r.Outcome := wrConflict;
        r.Theirs := now;
        r.Before := nil;
        exit(r);
      end;
      took := Dependents(now);
      if took <> '' then
        for one in took.Split([', '], TStringSplitOptions.ExcludeEmpty) do
          if Pos(', ' + one + ',', ', ' + r.TookOthers + ',') = 0 then
          begin
            if r.TookOthers <> '' then r.TookOthers := r.TookOthers + ', ';
            r.TookOthers := r.TookOthers + one;
          end;
      if alone and (r.TookOthers <> '') then
        raise EDbError.CreateDb(ecForeignKey, 'Records of ' + r.TookOthers + ' belong to this one now and would go with it.');
      if FTransactions then System.Insert(now, r.Before, Length(r.Before));
      params := nil;
      FWrote := True;
      if FSession.Run('delete from ' + FName + ' where ' + KeyWhere(params, KeyOf(now)), params, nil, cols) <> 1 then
        raise EDbError.CreateDb(ecOther, 'The deletion did not reach exactly one record.');
    end;
    r.Which := 0;
    exit(Finish(r));
  except
    on e: EDbError do
    begin
      if Failed(r, e) then exit(r);
      if not FTransactions and (r.Which > 0) then
        e.Message := IntToStr(r.Which) + ' of the records were already deleted, and this table has no transactions to bring ' +
          'them back. ' + e.Message;
      raise;
    end;
  end;
end;

procedure TSqlWriter.Cancel;
begin
  FSession.Cancel;
end;

end.
