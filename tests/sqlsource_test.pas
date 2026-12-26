{ The source on a real database: every row seen exactly once, the SQL shown gives the same rows, and what the
  definition says.  SQLite always; PostgreSQL with MKDATA_PGTEST, MariaDB with MKDATA_MYTEST (tools/testdb.sh).  BIG sets the large table's rows. }
program sqlsource_test;
{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, Math, uDbTypes, uDbSession, uSqlText, uDbPg, uDbLite, uDbMy, uDataSource, uViews, uSqlSource;

type
  TIds = array of Integer;

  TTruth = class
    Ids: TIds;
    N: Integer;
    procedure Take(const row: TDbRow; var stop: Boolean);
  end;

var
  Checks, Passed, Big: Integer;
  Db: TDbSession;                     { a second way in, to ask the database itself }

procedure Check(ok: Boolean; const what: string);
begin
  Inc(Checks);
  if ok then Inc(Passed) else WriteLn('FAILED: ', what);
end;

procedure TTruth.Take(const row: TDbRow; var stop: Boolean);
begin
  if N = Length(Ids) then SetLength(Ids, N * 2 + 1024);
  Ids[N] := StrToInt(row[0].Text);
  Inc(N);
end;

function Truth(const sql: string): TIds;
var
  t: TTruth;
  cols: TDbResultColumns;
begin
  t := TTruth.Create;
  Db.Run(sql, nil, @t.Take, cols);
  SetLength(t.Ids, t.N);
  Result := t.Ids;
  t.Free;
end;

procedure Settle(src: TSqlSource);
var
  until_: QWord;
begin
  until_ := GetTickCount64 + 120000;
  repeat
    src.Pump;
    if src.Idle then break;
    Sleep(1);
  until GetTickCount64 > until_;
  src.Pump;
end;

{ the value of a cell, waiting for its page }
function At(src: TSqlSource; rows: TRowset; row: Integer; const column: string): uDataSource.TDbValue;
var
  until_: QWord;
begin
  until_ := GetTickCount64 + 60000;
  repeat
    Result := rows.ValueOf(row, ColRef(column));
    if Result.State <> uDataSource.dsPending then exit;
    src.Pump;
    Sleep(0);
  until (GetTickCount64 > until_) or (rows.Problem <> '');
  raise Exception.Create(Format('row %d never came: %s', [row, rows.Problem]));
end;

function Id(src: TSqlSource; rows: TRowset; row: Integer): Integer;
begin
  Result := StrToIntDef(At(src, rows, row, 'id').Text, -1);
end;

function Sorted(const view: TView; const columns: array of string; const down: array of Boolean): TView;
var
  i: Integer;
begin
  Result := CopyView(view);
  SetLength(Result.Order, Length(columns));
  for i := 0 to High(columns) do
  begin
    Result.Order[i].Ref := ColRef(columns[i]);
    Result.Order[i].Desc := down[i];
  end;
end;

{ forwards, backwards and by jumps, against the database's own order }
procedure Walk(src: TSqlSource; const view: TView; const want: TIds; const what: string; jumps: Integer);
var
  rows: TRowset;
  i, r, wrong: Integer;
  seen: array of Boolean;
  start: QWord;
begin
  start := GetTickCount64;
  wrong := 0;
  rows := src.Rows(view);
  seen := nil;
  SetLength(seen, Length(want) + 1);
  for i := 0 to High(want) do
  begin
    r := Id(src, rows, i);
    if (r <> want[i]) or (r < 0) or (r > High(seen)) or seen[r] then Inc(wrong) else seen[r] := True;
    if wrong > 0 then break;
  end;
  Settle(src);
  Check((wrong = 0) and (rows.Count = Length(want)) and rows.CountExact, Format('%s: forwards, every row once (%d, count %d)', [what, Length(want), rows.Count]));
  rows.Free;

  rows := src.Rows(view);
  Settle(src);
  wrong := 0;
  for i := High(want) downto 0 do
    if Id(src, rows, i) <> want[i] then
    begin
      Inc(wrong);
      break;
    end;
  Check(wrong = 0, what + ': backwards');
  rows.Free;

  rows := src.Rows(view);
  Settle(src);
  wrong := 0;
  RandSeed := 1225;
  for i := 1 to jumps do
  begin
    r := Random(Length(want));
    if Id(src, rows, r) <> want[r] then
    begin
      if wrong = 0 then WriteLn('  ', what, ': row ', r, ' gave ', Id(src, rows, r), ' not ', want[r]);
      Inc(wrong);
    end;
  end;
  Check(wrong = 0, Format('%s: %d random jumps', [what, jumps]));
  rows.Free;
  WriteLn('  ', what, ': ', (GetTickCount64 - start) div 1000, ' s');
end;

function Item(const column: string; op: TFilterOp; const values: array of string): TFilterItem;
var
  i: Integer;
begin
  Result := Default(TFilterItem);
  Result.Ref := ColRef(column);
  Result.Op := op;
  SetLength(Result.Values, Length(values));
  for i := 0 to High(values) do
    if values[i] = 'NULL' then Result.Values[i] := uDataSource.DbNull else Result.Values[i] := uDataSource.DbValue(values[i]);
end;

{ the rows on the screen, the SQL shown under them, and a count written by hand must agree }
procedure Filtered(src: TSqlSource; const items: array of TFilterItem; const any, byHand, what: string);
var
  v: TView;
  rows: TRowset;
  sql: string;
  want: TIds;
  i, wrong: Integer;
begin
  v := DefaultView(src, 'small');
  SetLength(v.Filter, Length(items));
  for i := 0 to High(items) do v.Filter[i] := items[i];
  v.AnyText := any;
  rows := src.Rows(v);
  Settle(src);
  { the statement as shown, asked of the database itself }
  sql := src.SqlText(v);
  Delete(sql, Length(sql), 1);
  want := Truth('select id from (' + sql + ') q');
  Check(Length(want) = Length(Truth('select id from small where ' + byHand)), what + ': the SQL shown is right');
  Check((rows.Count = Length(want)) and (rows.TotalCount >= rows.Count), Format('%s: count %d, the SQL shown gives %d', [what, rows.Count, Length(want)]));
  wrong := 0;
  for i := 0 to High(want) do
    if Id(src, rows, i) <> want[i] then Inc(wrong);
  Check(wrong = 0, what + ': the same rows in the same order');
  rows.Free;
end;

procedure Run(const conn: TDbConn; const password, name: string);
var
  src: TSqlSource;
  t: TTableInfo;
  d: TTableDetails;
  v: TView;
  rows: TRowset;
  list: TValueCounts;
  more, pending, pg, my: Boolean;
  n, i: Integer;

  procedure Fill(const table: string; count: Integer);
  begin
    { MariaDB sorts a text by its start only, which is paged by counting: varchar is paged by value, as the others }
    if my then
    begin
      Db.Exec('create table ' + table + '(id integer primary key, a integer not null, b integer, c varchar(100), d date, e boolean)');
      Db.Exec(Format('insert into %s select seq, seq %% 1000, case when seq %% 7 = 0 then null else (seq * 37) %% 101 end, ' +
        'case when seq %% 11 = 0 then null else concat(''n'', seq %% 500, case when seq %% 13 = 0 then '' o''''Brien %%_'' else '''' end) end, ' +
        'date_add(''2025-01-01'', interval (seq %% 700) day), seq %% 3 = 0 from seq_1_to_%d', [table, count]));
      exit;
    end;
    Db.Exec('create table ' + table + '(id integer primary key, a integer not null, b integer, c text, d date, e boolean)');
    if pg then
      Db.Exec(Format('insert into %s select i, i %% 1000, case when i %% 7 = 0 then null else (i * 37) %% 101 end, ' +
        'case when i %% 11 = 0 then null else ''n'' || (i %% 500) || case when i %% 13 = 0 then '' o''''Brien %%_'' else '''' end end, ' +
        'date ''2025-01-01'' + (i %% 700), i %% 3 = 0 from generate_series(1, %d) i', [table, count]))
    else
      Db.Exec(Format('with recursive s(i) as (select 1 union all select i + 1 from s where i < %d) ' +
        'insert into %s select i, i %% 1000, case when i %% 7 = 0 then null else (i * 37) %% 101 end, ' +
        'case when i %% 11 = 0 then null else ''n'' || (i %% 500) || case when i %% 13 = 0 then '' o''''Brien %%_'' else '''' end end, ' +
        'date(''2025-01-01'', ''+'' || (i %% 700) || '' days''), i %% 3 = 0 from s', [count, table]));
  end;

begin
  case conn.Kind of
    skPostgres: Db := TPgSession.Create;
    skMysql: Db := TMySession.Create;
  else
    Db := TLiteSession.Create;
  end;
  Db.Connect(conn, password, False);
  pg := Db.Dialect = sdPostgres;
  my := Db.Dialect = sdMysql;
  if my then Db.Exec('set session sql_mode = concat(@@sql_mode, '',ANSI_QUOTES'')');
  Fill('big', Big);
  Db.Exec('create index big_a on big(a, id)');
  Fill('small', 3001);
  Db.Exec('create table "select"("a""b" integer primary key, "x; drop table small" text, blob1 ' + BoolToStr(pg, 'bytea', 'blob') +
    ' check (length(blob1) < 100))');
  Db.Exec('insert into "select" values (1, ''y'', ' + BoolToStr(pg, '''\x000102''', 'x''000102''') + ')');
  Db.Exec('create table loose(id integer, t text)');
  Db.Exec('insert into loose values (1, ''a''), (1, ''a''), (2, null)');
  Db.Exec('create view some_small as select id, c from small where id <= 10');
  if pg then Db.Exec('analyze');

  src := TSqlSource.Create(name, conn, password);
  Settle(src);
  Check(src.Ready and (src.Failure = ''), name + ': opened ' + src.Failure);
  if not src.Ready then halt(1);
  Check(Length(src.Tables) = 5, name + ': its tables');
  t := src.Info('small');
  Check((Length(t.Columns) = 6) and (t.Columns[2].Kind = uDataSource.dkInteger) and (t.Columns[4].Kind = uDataSource.dkDate)
    and (t.Columns[5].Kind = uDataSource.dkBool) and (Length(t.Key) = 1) and (t.Kind = tkTable), name + ': columns, kinds, key');
  d := src.Details('select');
  Check(Length(d.Checks) = 1, name + ': a check in the definition');
  Check(src.Info('some_small').Kind = tkView, name + ': a view');
  Check(src.Details('some_small').ViewText <> '', name + ': the text of the view');

  v := DefaultView(src, 'big');
  Walk(src, Sorted(v, ['a'], [False]), Truth('select id from big order by a, id'), name + ' ' + IntToStr(Big) + ' rows by a column with duplicates', 200);

  v := DefaultView(src, 'small');
  Walk(src, v, Truth('select id from small order by id'), name + ' by key', 100);
  Walk(src, Sorted(v, ['b'], [False]), Truth('select id from small order by b, id'), name + ' NULLs upwards', 100);
  Walk(src, Sorted(v, ['b'], [True]), Truth('select id from small order by b desc, id'), name + ' NULLs downwards', 100);
  Walk(src, Sorted(v, ['c', 'b'], [True, False]), Truth('select id from small order by c desc, b, id'), name + ' mixed directions', 100);
  Walk(src, Sorted(v, ['e', 'a', 'd'], [False, True, True]), Truth('select id from small order by e, a desc, d desc, id'), name + ' three columns', 100);
  Walk(src, Sorted(v, ['id'], [True]), Truth('select id from small order by id desc'), name + ' key downwards', 50);

  Filtered(src, [Item('b', foIsNot, ['5'])], '', 'b <> 5 or b is null', name + ' is not');
  Filtered(src, [Item('b', foBetween, ['10', '20']), Item('e', foIs, ['1'])], '',
    'b >= 10 and b <= 20 and e = ' + BoolToStr(pg, 'true', '1'), name + ' between and yes/no');
  Filtered(src, [Item('b', foOneOf, ['1', '2', 'NULL'])], '', 'b in (1, 2) or b is null', name + ' one of, with NULL');
  if my then Filtered(src, [Item('c', foContains, ['O''BRIEN %_'])], '', 'c like ''%Brien \%\_''', name + ' contains')
  else Filtered(src, [Item('c', foContains, ['O''BRIEN %_'])], '', 'c like ''%Brien \%\_'' escape ''\''', name + ' contains');
  Filtered(src, [Item('c', foNotContains, ['brien'])], '', 'c is not null and lower(c) not like ''%brien%''', name + ' does not contain');
  Filtered(src, [Item('c', foStarts, ['N1'])], '', 'c like ''n1%''', name + ' starts with');
  Filtered(src, [Item('c', foEmpty, [])], '', 'c is null', name + ' is empty');
  Filtered(src, [Item('d', foAtLeast, ['2026-06-01'])], '', 'd >= ''2026-06-01''', name + ' a date');
  Filtered(src, [], 'n42', 'lower(c) like ''%n42%''', name + ' the find box');

  { MariaDB: a FLOAT, an ENUM or a long text cannot continue a page from its value; the rows are the same all the same }
  if my then
  begin
    Db.Exec('create table odd(id integer primary key, f float, e enum(''zebra'', ''ant'', ''mole''), t text)');
    Db.Exec('insert into odd select seq, case when seq % 9 = 0 then null else (seq % 17) / 3 end, 1 + seq % 3, ' +
      'repeat(char(97 + seq % 5), 1 + seq % 3) from seq_1_to_1500');
    src.Free;
    src := TSqlSource.Create(name, conn, password);
    Settle(src);
    v := DefaultView(src, 'odd');
    Walk(src, Sorted(v, ['f'], [False]), Truth('select id from odd order by f, id'), name + ' by a float', 100);
    Walk(src, Sorted(v, ['e'], [True]), Truth('select id from odd order by e desc, id'), name + ' by an enum', 100);
    Walk(src, Sorted(v, ['t', 'f'], [False, True]), Truth('select id from odd order by t, f desc, id'), name + ' by a long text', 100);
  end;

  { the values of a filter's list }
  v := DefaultView(src, 'small');
  list := src.ValueList(v, ColRef('e'), 50, more, pending);
  Check(pending and (list = nil), name + ': the values are asked for');
  Settle(src);
  list := src.ValueList(v, ColRef('e'), 50, more, pending);
  Check(not pending and not more and (Length(list) = 2) and (list[1].Value.Text = '1') and (list[1].Count = 1000), name + ': yes and no, counted');
  list := src.ValueList(v, ColRef('b'), 50, more, pending);
  Settle(src);
  list := src.ValueList(v, ColRef('b'), 50, more, pending);
  Check(more and (Length(list) = 50) and (list[High(list)].Value.State = uDataSource.dsNull), name + ': fifty values, NULL last');

  { hostile names; bytes are shown by their size }
  v := DefaultView(src, 'select');
  rows := src.Rows(Sorted(v, ['x; drop table small'], [False]));
  Check(At(src, rows, 0, 'x; drop table small').Text = 'y', name + ': hostile names');
  Check(At(src, rows, 0, 'blob1').Text = '(binary, 3 bytes)', name + ': bytes ' + At(src, rows, 0, 'blob1').Text);
  rows.Free;

  rows := src.Rows(DefaultView(src, 'loose'));
  Settle(src);
  Check((rows.Count = 3) and rows.CountExact, name + ': a table without a key is read whole');
  rows.Free;
  rows := src.Rows(DefaultView(src, 'some_small'));
  Settle(src);
  Check((rows.Count = 10) and (At(src, rows, 9, 'id').Text = '10'), name + ': the rows of a view');
  rows.Free;
  Check(Pos('order by', src.SqlText(DefaultView(src, 'small'))) > 0, name + ': the statement ends in the key');
  Check(Pos('select *', src.SqlText(DefaultView(src, 'small'))) = 1, name + ': all columns are a star');

  { rows added and taken away while one looks: the count follows and nothing breaks }
  rows := src.Rows(DefaultView(src, 'small'));
  Settle(src);
  At(src, rows, 0, 'id');
  Db.Exec('delete from small where id > 1000');
  At(src, rows, 2900, 'id');
  Settle(src);
  Check(rows.Problem = '', name + ': rows taken away meanwhile break nothing');
  rows.Free;
  rows := src.Rows(DefaultView(src, 'small'));       { as F5 does }
  Settle(src);
  Check(rows.Count = 1000, name + ': and asking again counts anew ' + IntToStr(rows.Count));
  rows.Free;

  src.Free;
  Db.Free;
end;

var
  conn: TDbConn;
  p: TStringArray;
  dir: string;
begin
  Big := StrToIntDef(GetEnvironmentVariable('BIG'), 1000000);
  dir := GetTempDir + 'mkdata-src-' + IntToStr(GetProcessID);
  ForceDirectories(dir);
  conn := Default(TDbConn);
  conn.Kind := skSqlite;
  conn.Database := dir + PathDelim + 'a.sqlite';
  FileClose(FileCreate(conn.Database));
  Run(conn, '', 'sqlite');
  DeleteFile(conn.Database);
  RemoveDir(dir);

  p := GetEnvironmentVariable('MKDATA_PGTEST').Split('|');
  if Length(p) = 5 then
  begin
    conn := Default(TDbConn);
    conn.Host := p[0];
    conn.Database := p[1];
    conn.User := p[2];
    conn.Port := StrToInt(p[4]);
    Run(conn, p[3], 'postgres');
  end
  else WriteLn('  PostgreSQL: skipped');
  p := GetEnvironmentVariable('MKDATA_MYTEST').Split('|');
  if Length(p) = 5 then
  begin
    conn := Default(TDbConn);
    conn.Kind := skMysql;
    conn.Host := p[0];
    conn.Database := p[1];
    conn.User := p[2];
    conn.Port := StrToInt(p[4]);
    Run(conn, p[3], 'mariadb');
  end
  else WriteLn('  MariaDB: skipped');
  WriteLn('sqlsource: ', Passed, '/', Checks, ' checks passed');
  if Passed <> Checks then Halt(1);
end.
