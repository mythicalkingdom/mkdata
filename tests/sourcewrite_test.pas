{ Changing through a source, as the window does it: the same questions to the made-up shop and, with the same tables, to
  SQLite and to the throwaway PostgreSQL and MariaDB servers (tools/testdb.sh). }
program sourcewrite_test;
{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, uDbTypes, uDbSession, uDbPg, uDbMy, uDbLite, uDataSource, uViews, uMemSource, uSqlSource;

var
  Checks, Passed: Integer;
  Label_: string;
  Source: TDataSource;
  Rows: TRowset;
  Other: TDbSession;                 { someone else; nil for the made-up shop }

procedure Check(ok: Boolean; const what: string);
begin
  Inc(Checks);
  if ok then Inc(Passed) else WriteLn('  FAIL (', Label_, '): ', what);
end;

procedure Pump;
begin
  if Source is TSqlSource then TSqlSource(Source).Pump;
  Sleep(2);
end;

procedure Ready;
var
  i: Integer;
  src: TSqlSource;
begin
  if not (Source is TSqlSource) then exit;
  src := TSqlSource(Source);
  for i := 1 to 5000 do
  begin
    Pump;
    if src.Ready and src.Idle then break;
  end;
end;

{ all columns of customers, in the order of their numbers }
function View: TView;
var
  t: TTableInfo;
  i: Integer;
begin
  Result := Default(TView);
  Result.Table := 'customers';
  t := Source.Info('customers');
  SetLength(Result.Columns, Length(t.Columns));
  for i := 0 to High(t.Columns) do Result.Columns[i] := ColRef(t.Columns[i].Name);
end;

procedure Read_;
var
  i: Integer;
begin
  FreeAndNil(Rows);
  Rows := Source.Rows(View);
  for i := 1 to 5000 do
  begin
    if (Rows.Count > 0) and (Rows.Value(0, 0).State <> dsPending) then break;
    Pump;
  end;
  Ready;
end;

function Column(const name: string): Integer;
begin
  Result := Source.ColumnIndex('customers', name);
end;

function Change(const name, value: string): TEditChange;
begin
  Result.Column := Column(name);
  if value = #0 then Result.Value := DbNull else Result.Value := DbValue(value);
end;

function Report: TWriteReport;
var
  i: Integer;
begin
  for i := 1 to 10000 do
  begin
    Pump;
    if Source.TakeReport(Result) then exit;
  end;
  Check(False, 'no report');
  Result := Default(TWriteReport);
  Result.State := wsUncertain;
end;

function RowOf(const key: string): Integer;
var
  i, n: Integer;
begin
  n := Rows.Count;
  for i := 0 to n - 1 do
  begin
    while Rows.Value(i, 0).State = dsPending do Pump;
    if Rows.RowKey(i) = key then exit(i);
  end;
  Result := -1;
end;

function Text_(const key, field: string): string;
var
  r: Integer;
begin
  r := RowOf(key);
  if r < 0 then exit('(none)');
  if Rows.Value(r, Column(field)).State = dsNull then Result := 'NULL' else Result := Rows.Value(r, Column(field)).Text;
end;

procedure Meddle(const key, field, value: string);
begin
  if Other = nil then TMemSource(Source).Meddle('customers', key, field, value)
  else Other.Exec('update customers set ' + field + ' = ''' + value + ''' where id = ' + key);
end;

procedure CheckReferrers(shot: TRecordShot);
var
  all: TReferrers;
  x: TReferrer;
  pending: Boolean;
  i, orders: Integer;
begin
  for i := 1 to 5000 do
  begin
    all := Source.Referrers([shot], pending);
    if not pending then break;
    Pump;
  end;
  orders := 0;
  for x in all do
    if x.Table = 'orders' then
    begin
      orders := x.Count;
      Check(x.Fate = rfRefused, 'and that the database will refuse');
    end;
  Check(not pending and (orders > 0), 'the orders pointing at it are counted: ' + IntToStr(orders));
end;

{ cascading and emptying links, on the databases }
procedure Fates(kind: TDbServerKind);
var
  tail: string;
begin
  tail := '';
  if kind = skMysql then tail := ' engine=InnoDB';
  Other.Exec('create table folder (id integer primary key, parent integer, foreign key (parent) references folder (id) on delete cascade)' + tail);
  Other.Exec('create table paper (id integer primary key, folder_id integer, other_id integer, ' +
    'foreign key (folder_id) references folder (id) on delete cascade, foreign key (other_id) references folder (id) on delete set null)' + tail);
  Other.Exec('insert into folder values (1, null), (2, 1), (3, 1), (4, null)');
  Other.Exec('insert into paper values (1, 1, null), (2, 1, 1), (3, 4, 1), (4, 4, null)');
end;

procedure CheckFates;
var
  shot, second_: TRecordShot;
  all: TReferrers;
  x: TReferrer;
  pending: Boolean;
  i, seen: Integer;
  v: TView;
  r: TRowset;

  procedure Count_(const shots: TRecordShots);
  var
    i: Integer;
  begin
    for i := 1 to 5000 do
    begin
      all := Source.Referrers(shots, pending);
      if not pending then break;
      Pump;
    end;
  end;

begin
  v := Default(TView);
  v.Table := 'folder';
  v.Columns := [ColRef('id'), ColRef('parent')];
  r := Source.Rows(v);
  try
    for i := 1 to 5000 do
    begin
      if (r.Count = 4) and (r.Value(0, 0).State <> dsPending) then break;
      Pump;
    end;
    shot := r.Shot(0);
    second_ := r.Shot(1);
    Count_([shot]);
    seen := 0;
    for x in all do
    begin
      if (x.Table = 'folder') and (x.Fate = rfDeleted) and (x.Count = 2) then Inc(seen);
      if (x.Table = 'paper') and (x.Columns = 'folder_id') and (x.Fate = rfDeleted) and (x.Count = 2) then Inc(seen);
      if (x.Table = 'paper') and (x.Columns = 'other_id') and (x.Fate = rfEmptied) and (x.Count = 2) then Inc(seen);
    end;
    Check((seen = 3) and (Length(all) = 3), 'what goes and what is emptied: ' + IntToStr(seen) + ' of ' + IntToStr(Length(all)));
    Count_([shot, second_]);
    for x in all do
      if x.Table = 'folder' then Check(x.Count = 1, 'one that is deleted anyway is not counted: ' + IntToStr(x.Count));
    shot.Free;
    second_.Free;
  finally
    r.Free;
  end;
end;

procedure Scenario;
var
  r: TWriteReport;
  shot: TRecordShot;
  key, was: string;
  n: Integer;
begin
  Read_;
  key := Rows.RowKey(0);
  Check(Source.WhyNotWritable('customers') = 'this connection is set to look only', 'off to begin with: ' +
    Source.WhyNotWritable('customers'));
  Source.AllowChanges(True);
  Check(Source.WhyNotWritable('customers') = '', 'allowed');

  shot := Rows.Shot(0);
  Check((shot <> nil) and (shot.Key = key) and (Length(shot.Values) = Length(Source.Info('customers').Columns)), 'a record as shown');
  Source.StartChange(shot, [Change('phone', '555 0100')]);
  r := Report;
  Check((r.State = wsSaved) and (r.Key = key), 'saved: ' + r.Said);
  Check(r.Patched and (Text_(key, 'phone') = '555 0100'), 'and seen on the rows already there');
  Check(Source.CanUndo(False), 'it can be taken back');

  { the record as shown before is out of date now }
  was := Text_(key, 'name');
  Source.StartChange(shot, [Change('phone', '1')]);
  r := Report;
  Check((r.State = wsConflict) and (r.Theirs <> nil) and (r.Theirs.Values[Column('phone')].Text = '555 0100'),
    'a change by someone else is noticed: ' + r.Said);
  r.Theirs.Free;
  shot.Free;

  shot := Rows.Shot(RowOf(key));
  Source.StartChange(shot, [Change('name', #0)]);
  r := Report;
  Check((r.State = wsRefused) and (Pos('name', r.Said) > 0), 'empty name refused: ' + r.Said);
  Source.StartChange(shot, [Change('region_id', '999')]);
  r := Report;
  Check(r.State = wsRefused, 'a region that is not there: ' + r.Said);
  Source.StartChange(shot, [Change('region_id', 'north')]);
  r := Report;
  Check(r.State = wsRefused, 'a word for a number: ' + r.Said);
  shot.Free;

  { undo and redo of the change }
  Source.StartUndo(False);
  r := Report;
  Read_;
  Check((r.State = wsSaved) and (Text_(key, 'phone') <> '555 0100'), 'undo: ' + r.Said);
  Source.StartUndo(True);
  r := Report;
  Read_;
  Check((r.State = wsSaved) and (Text_(key, 'phone') = '555 0100'), 'redo: ' + r.Said);
  Meddle(key, 'notes', 'meanwhile');
  Source.StartUndo(False);
  r := Report;
  Read_;
  Check((r.State = wsConflict) and (Text_(key, 'phone') = '555 0100'), 'undo refuses after another change: ' + r.Said);
  r.Theirs.Free;

  n := Rows.Count;
  Source.StartAdd('customers', [Change('name', 'Zed & Co'), Change('region_id', '1')]);
  r := Report;
  Check((r.State = wsSaved) and (r.Key <> ''), 'added: ' + r.Said);
  key := r.Key;
  Read_;
  Check((Rows.Count = n + 1) and (Text_(key, 'name') = 'Zed & Co') and (Text_(key, 'phone') = 'NULL'), 'and read');

  shot := Rows.Shot(RowOf(key));
  Source.StartDelete([shot]);
  r := Report;
  Read_;
  Check((r.State = wsSaved) and (Rows.Count = n), 'deleted: ' + r.Said);
  shot.Free;
  Source.StartUndo(False);
  r := Report;
  Read_;
  Check((r.State = wsSaved) and (Text_(key, 'name') = 'Zed & Co'), 'a deletion undone, with its number: ' + r.Said);

  { one that orders point at has to stay, and it is said beforehand how many }
  shot := Rows.Shot(0);
  CheckReferrers(shot);
  Source.StartDelete([shot]);
  r := Report;
  Check(r.State = wsRefused, 'a customer with orders: ' + r.Said);
  shot.Free;
end;

procedure MakeTables(kind: TDbServerKind);
var
  tail: string;
begin
  tail := '';
  if kind = skMysql then tail := ' engine=InnoDB default charset=utf8mb4';
  Other.Exec('drop table if exists orders');
  Other.Exec('drop table if exists customers');
  Other.Exec('drop table if exists regions');
  Other.Exec('create table regions (id integer primary key, name varchar(20) unique)' + tail);
  if kind = skSqlite then
    Other.Exec('create table customers (id integer primary key, name varchar(40) not null, region_id integer references regions (id), ' +
      'phone varchar(30), since date, notes text)')
  else if kind = skPostgres then
    Other.Exec('create table customers (id integer generated by default as identity (start with 100) primary key, name varchar(40) not null, ' +
      'region_id integer references regions (id), phone varchar(30), since date, notes text)')
  else
    Other.Exec('create table customers (id integer auto_increment primary key, name varchar(40) not null, region_id integer, ' +
      'phone varchar(30), since date, notes text, foreign key (region_id) references regions (id))' + tail);
  if kind = skMysql then
    Other.Exec('create table orders (id integer primary key, customer_id integer, foreign key (customer_id) references customers (id))' + tail)
  else
    Other.Exec('create table orders (id integer primary key, customer_id integer references customers (id))');
  Other.Exec('insert into regions values (1, ''north''), (2, ''south'')');
  Other.Exec('insert into customers (id, name, region_id, phone) values (1, ''Ames'', 1, ''1''), (2, ''Birch'', 2, null)');
  Other.Exec('insert into orders values (10, 1)');
end;

procedure RunSql(const conn: TDbConn; const password, aLabel: string);
begin
  Label_ := aLabel;
  case conn.Kind of
    skPostgres: Other := TPgSession.Create;
    skSqlite: Other := TLiteSession.Create;
  else
    Other := TMySession.Create;
  end;
  try
    Other.Connect(conn, password, False);
    MakeTables(conn.Kind);
    Other.Exec('drop table if exists paper');
    Other.Exec('drop table if exists folder');
    Fates(conn.Kind);
    Source := TSqlSource.Create(aLabel, conn, password);
    Ready;
    Check(TSqlSource(Source).Ready, 'opened: ' + TSqlSource(Source).Failure);
    Scenario;
    CheckFates;
  except
    on e: Exception do Check(False, e.ClassName + ': ' + e.Message);
  end;
  FreeAndNil(Rows);
  FreeAndNil(Source);
  FreeAndNil(Other);
end;

procedure Server(const variable: string; kind: TDbServerKind; const aLabel: string);
var
  p: TStringArray;
  conn: TDbConn;
begin
  p := GetEnvironmentVariable(variable).Split('|');
  if Length(p) <> 5 then
  begin
    WriteLn('  ', aLabel, ': skipped');
    exit;
  end;
  conn := Default(TDbConn);
  conn.Kind := kind;
  conn.Host := p[0];
  conn.Database := p[1];
  conn.User := p[2];
  conn.Port := StrToInt(p[4]);
  RunSql(conn, p[3], aLabel);
end;

var
  conn: TDbConn;
  file_: string;
  f: TFileStream;
begin
  Label_ := 'sample';
  Source := TMemSource.Create;
  Scenario;
  FreeAndNil(Rows);
  FreeAndNil(Source);
  file_ := GetTempDir + 'mkdata-srcw-' + IntToStr(GetProcessID) + '.db';
  f := TFileStream.Create(file_, fmCreate);
  f.Free;
  conn := Default(TDbConn);
  conn.Kind := skSqlite;
  conn.Database := file_;
  RunSql(conn, '', 'sqlite');
  DeleteFile(file_);
  Server('MKDATA_PGTEST', skPostgres, 'postgresql');
  Server('MKDATA_MYTEST', skMysql, 'mariadb');
  WriteLn('sourcewrite: ', Passed, '/', Checks, ' checks passed');
  if Passed <> Checks then Halt(1);
end.
