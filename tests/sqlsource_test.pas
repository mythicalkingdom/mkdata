{ The source on a real database: every row seen exactly once, the SQL shown gives the same rows, and what the
  definition says.  SQLite always; PostgreSQL with MKDATA_PGTEST, MariaDB with MKDATA_MYTEST (tools/testdb.sh).  BIG sets the large table's rows. }
program sqlsource_test;
{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, Math, uDbTypes, uDbSession, uSqlText, uDbPg, uDbLite, uDbMy, uDataSource, uViews, uSqlSource, uExport;

type
  TIds = array of Integer;

  TTruth = class
    Ids: TIds;
    N: Integer;
    procedure Take(const row: TDbRow; var stop: Boolean);
  end;

{$I calccases.inc}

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

function Contents(const fileName: string): RawByteString;
var
  f: TFileStream;
begin
  Result := '';
  if not FileExists(fileName) then exit;
  f := TFileStream.Create(fileName, fmOpenRead);
  try
    SetLength(Result, f.Size);
    if f.Size > 0 then f.ReadBuffer(Result[1], f.Size);
  finally
    f.Free;
  end;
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
  groups: TGroupLines;
  why, column, file_: string;
  was: RawByteString;
  spec: TExportSpec;
  calc: TColRef;
  n_: Integer;
  view: TView;
  ids: TIds;
  part: TDatePart;
  expect: Integer;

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


  { one row each of bills; '-' for NULL }
  procedure CalcCheck(const formula: string; const want: array of string; const sort_: string);
  var
    v: TView;
    r: TRowset;
    x: uDataSource.TDbValue;
    n: Integer;
    got: string;
    ok: Boolean;
    fs: TFormatSettings;
  begin
    fs := DefaultFormatSettings;
    fs.DecimalSeparator := '.';
    v := DefaultView(src, 'bills');
    Insert(CalcRef('calc', formula), v.Columns, Length(v.Columns));
    r := src.Rows(v);
    Settle(src);
    ok := r.Count = 3;
    got := '';
    if ok then
      for n := 0 to 2 do
      begin
        At(src, r, n, 'id');
        x := r.Value(n, High(v.Columns));
        if x.State = uDataSource.dsNull then
        begin
          got := got + ' -';
          ok := ok and (want[n] = '-');
        end
        else
        begin
          got := got + ' [' + x.Text + ']';
          if want[n] = '-' then ok := False
          else if sort_ = 'number' then ok := ok and SameValue(StrToFloatDef(x.Text, -1E9, fs), StrToFloat(want[n], fs), 1E-6)
          else if sort_ = 'bool' then ok := ok and (((x.Text = '1') or (x.Text = 't')) = (want[n] = '1'))
          else ok := ok and (x.Text = want[n]);
        end;
      end;
    Check(ok, name + ': ' + formula + ' gives' + got + ' ' + r.Problem);
    r.Free;
  end;

  { the same over docs }
  procedure DocCheck(const formula: string; const want: array of string; const sort_: string);
  var
    v: TView;
    r: TRowset;
    x: uDataSource.TDbValue;
    n: Integer;
    got: string;
    ok: Boolean;
    fs: TFormatSettings;
  begin
    fs := DefaultFormatSettings;
    fs.DecimalSeparator := '.';
    v := DefaultView(src, 'docs');
    Insert(CalcRef('calc', formula), v.Columns, Length(v.Columns));
    r := src.Rows(v);
    Settle(src);
    ok := r.Count = 3;
    got := '';
    if ok then
      for n := 0 to 2 do
      begin
        At(src, r, n, 'id');
        x := r.Value(n, High(v.Columns));
        if x.State = uDataSource.dsNull then
        begin
          got := got + ' -';
          ok := ok and (want[n] = '-');
        end
        else
        begin
          got := got + ' [' + x.Text + ']';
          if want[n] = '-' then ok := False
          else if sort_ = 'number' then ok := ok and SameValue(StrToFloatDef(x.Text, -1E9, fs), StrToFloat(want[n], fs), 1E-6)
          else if sort_ = 'bool' then ok := ok and (((x.Text = '1') or (x.Text = 't')) = (want[n] = '1'))
          else ok := ok and (x.Text = want[n]);
        end;
      end;
    Check(ok, name + ': ' + formula + ' gives' + got + ' ' + r.Problem);
    r.Free;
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

  { a kind that cannot be grouped: no values to tick, said once and not asked over and over; grouping says why }
  if pg then
  begin
    Db.Exec('create table odd(id integer primary key, j json)');
    Db.Exec('insert into odd values (1, ''{}''), (2, ''{}'')');
    src.Free;
    src := TSqlSource.Create(name, conn, password);
    Settle(src);
    v := DefaultView(src, 'odd');
    src.ValueList(v, ColRef('j'), 50, more, pending);
    Settle(src);
    list := src.ValueList(v, ColRef('j'), 50, more, pending);
    Check(more and not pending and (Length(list) = 0) and src.Idle, name + ': json has no list of values, and is not asked again');
    Insert(ColRef('j'), v.Group, 0);
    src.Groups(v, 10, more, pending, why);
    Settle(src);
    src.Groups(v, 10, more, pending, why);
    Check(not pending and (why <> '') and src.Idle, name + ': nor grouped by, with the reason: ' + why);
  end;

  { by month: the groups hold every row, and the rows of a month are those the group counted, also one with a time on
    its last day }
  Db.Exec('create table moments(id integer primary key, at ' + BoolToStr(my, 'datetime', 'timestamp') + ', on_day date)');
  Db.Exec('insert into moments values (1, ''2025-12-31 23:59:59'', ''2025-12-31''), (2, ''2026-01-01 00:00:00'', ''2026-01-01''), ' +
    '(3, ''2026-01-31 23:59:59'', ''2026-01-31''), (4, ''2026-02-01 00:00:00'', ''2026-02-01''), (5, null, null)');
  src.Free;
  src := TSqlSource.Create(name, conn, password);
  Settle(src);
  for column in TStringArray.Create('at', 'on_day') do
    for part in [dpYear, dpMonth, dpDay] do
    begin
      v := DefaultView(src, 'moments');
      Check(IsDated(src, 'moments', ColRef(column), pending), name + ': ' + column + ' is seen to hold dates');
      Insert(ColRef(column), v.Group, 0);
      Insert(part, v.GroupParts, 0);
      src.Groups(v, 10, more, pending, why);
      Settle(src);
      groups := src.Groups(v, 10, more, pending, why);
      n := 0;
      for i := 0 to High(groups) do
      begin
        Inc(n, groups[i].Count);
        v.Filter := nil;
        SetLength(v.Filter, 1);
        v.Filter[0].Ref := ColRef(column);
        v.Filter[0].Part := part;
        v.Filter[0].Op := foOneOf;
        v.Filter[0].Values := [groups[i].Keys[0]];
        rows := src.Rows(v);
        Settle(src);
        if rows.Count <> groups[i].Count then
          Check(False, name + ': ' + column + ' rows of ' + groups[i].Keys[0].Text + ' ' + IntToStr(rows.Count) + ' ' + rows.Problem);
        rows.Free;
      end;
      v.Filter := nil;
      case part of
        dpYear: expect := 3;
        dpMonth: expect := 4;
      else
        expect := 5;
      end;
      Check((why = '') and (n = 5) and (Length(groups) = expect), name + ': ' + column + ' grouped by part ' + IntToStr(Ord(part)) +
        ': ' + IntToStr(Length(groups)) + ' ' + why);
    end;

  { calculated columns: the same results from every database }
  Db.Exec('create table who(id integer primary key, name ' + BoolToStr(my, 'varchar(50)', 'text') + ')');
  Db.Exec('create table bills(id integer primary key, who_id integer, billed decimal(10,2), qty integer, note ' +
    BoolToStr(my, 'varchar(50)', 'text') + ', foreign key (who_id) references who(id))');
  Db.Exec('create table pays(id integer primary key, bill_id integer not null, amount decimal(10,2), foreign key (bill_id) references bills(id))');
  Db.Exec('insert into who values (1, ''Ann''), (2, ''bob'')');
  Db.Exec('insert into bills values (1, 1, 100.30, 7, ''a?1 $1 it''''s''), (2, 2, 50.00, 0, null), (3, null, null, 2, ''  x  '')');
  Db.Exec('insert into pays values (1, 1, 40.10), (2, 1, 0.20), (3, 2, 50.00)');
  src.Free;
  src := TSqlSource.Create(name, conn, password);
  Settle(src);
  CalcCheck('billed - sum(pays.amount)', ['60', '0', '-'], 'number');
  CalcCheck('billed - coalesce(sum(pays.amount), 0)', ['60', '0', '-'], 'number');
  CalcCheck('count(pays) * 10', ['20', '10', '0'], 'number');
  CalcCheck('max(pays.amount) + min(pays.amount)', ['40.3', '100', '-'], 'number');
  CalcCheck('upper(who.name)', ['ANN', 'BOB', '-'], 'text');
  CalcCheck('concat(who.name, '':'', qty)', ['Ann:7', 'bob:0', ':2'], 'text');
  CalcCheck('who.name || ''!''', ['Ann!', 'bob!', '-'], 'text');
  CalcCheck('qty / 2', ['3.5', '0', '1'], 'number');
  CalcCheck('billed / qty', ['14.3286', '-', '-'], 'number');
  CalcCheck('-(qty + 1) * 2', ['-16', '-2', '-6'], 'number');
  CalcCheck('round(billed / 3, 1)', ['33.4', '16.7', '-'], 'number');
  CalcCheck('round(billed)', ['100', '50', '-'], 'number');
  CalcCheck('abs(qty - billed)', ['93.3', '50', '-'], 'number');
  CalcCheck('length(trim(note))', [IntToStr(Length('a?1 $1 it''s')), '-', '1'], 'number');
  CalcCheck('coalesce(note, ''none ?1 $2'')', ['a?1 $1 it''s', 'none ?1 $2', '  x  '], 'text');
  CalcCheck('billed > 60', ['1', '0', '-'], 'bool');
  CalcCheck('lower(who.name) = ''ann''', ['1', '0', '-'], 'bool');
  CalcCheck('''it''''s''', ['it''s', 'it''s', 'it''s'], 'text');

  { every function, the same everywhere }
  for n_ := 0 to High(CalcCases) do
    if (Pos('split_part', CalcCases[n_][0]) = 0) then
      CalcCheck(CalcCases[n_][0], [CalcCases[n_][1], CalcCases[n_][1], CalcCases[n_][1]],
        BoolToStr(CalcCases[n_][2] = 'n', 'number', BoolToStr(CalcCases[n_][2] = 'b', 'bool', 'text')));
  { and over columns: dates with and without a time, JSON as the database keeps it }
  Db.Exec('create table docs(id integer primary key, d date, at_ ' + BoolToStr(my, 'datetime', 'timestamp') + ', data ' +
    BoolToStr(pg, 'jsonb', BoolToStr(my, 'json', 'text')) + ', t ' + BoolToStr(my, 'varchar(100)', 'text') + ')');
  Db.Exec('insert into docs values (1, ''2026-03-09'', ''2026-03-10 08:30:00'', ''{"city":"Oslo","items":[{"p":2.5},{"p":1}]}'', ''a,b,c''), ' +
    '(2, ''2024-02-28'', ''2024-02-28 23:59:00'', ''{"items":[]}'', ''plain''), (3, null, null, null, null)');
  src.Free;
  src := TSqlSource.Create(name, conn, password);
  Settle(src);
  DocCheck('data->>''city''', ['Oslo', '-', '-'], 'text');
  DocCheck('json(data, ''items[0].p'')', ['2.5', '-', '-'], 'number');
  DocCheck('number(data->''items''->1->>''p'') * 10', ['10', '-', '-'], 'number');
  DocCheck('json_length(data, ''items'')', ['2', '0', '-'], 'number');
  DocCheck('json_has(data, ''city'')', ['1', '0', '-'], 'bool');
  DocCheck('year(d) * 100 + month(d)', ['202603', '202402', '-'], 'number');
  DocCheck('hour(at_)', ['8', '23', '-'], 'number');
  DocCheck('date(at_) - d', ['1', '0', '-'], 'number');
  DocCheck('at_ - d', ['1', '0', '-'], 'number');
  DocCheck('d + 1', ['2026-03-10', '2024-02-29', '-'], 'text');
  DocCheck('d - 9', ['2026-02-28', '2024-02-19', '-'], 'text');
  DocCheck('d > ''2025-01-01''', ['1', '0', '-'], 'bool');
  DocCheck('if(d is null, ''none'', text(year(d)))', ['2026', '2024', 'none'], 'text');
  DocCheck('substr(t, position(t, '','') + 1, id)', ['b', 'pl', '-'], 'text');
  DocCheck('left(t, id) || right(t, id)', ['ac', 'plin', '-'], 'text');
  DocCheck('lpad(text(id), 3, ''0'')', ['001', '002', '003'], 'text');
  DocCheck('greatest(id, 2)', ['2', '2', '3'], 'number');
  DocCheck('coalesce(t, ''?'')', ['a,b,c', 'plain', '?'], 'text');
  if src.CalcLacks('split_part') = '' then
  begin
    DocCheck('split_part(t, '','', 2)', ['b', '', '-'], 'text');
    DocCheck('split_part(t, '','', 9)', ['', '', '-'], 'text');
  end;

  { sorted, filtered, grouped and totalled like any other column; the SQL shown says the same }
  view := DefaultView(src, 'bills');
  calc := CalcRef('due', 'billed - coalesce(sum(pays.amount), 0)');
  Insert(calc, view.Columns, Length(view.Columns));
  SetLength(view.Order, 1);
  view.Order[0].Ref := calc;
  view.Order[0].Desc := True;
  SetLength(view.Filter, 1);
  view.Filter[0] := Default(TFilterItem);
  view.Filter[0].Ref := calc;
  view.Filter[0].Op := foAtLeast;
  SetLength(view.Filter[0].Values, 1);
  view.Filter[0].Values[0] := uDataSource.DbValue('0');
  rows := src.Rows(view);
  Settle(src);
  Check((rows.Count = 2) and (At(src, rows, 0, 'id').Text = '1') and (At(src, rows, 1, 'id').Text = '2'),
    name + ': sorted and filtered by a calculated column: ' + IntToStr(rows.Count) + ' ' + rows.Problem);
  rows.Free;
  ids := Truth(src.SqlText(view));
  Check((Length(ids) = 2) and (ids[0] = 1), name + ': and the SQL shown runs');
  view.Filter := nil;
  view.Order := nil;
  SetLength(view.Group, 1);
  view.Group[0] := CalcRef('owed', 'billed > coalesce(sum(pays.amount), 0)');
  SetLength(view.Totals, 1);
  view.Totals[0].Ref := calc;
  view.Totals[0].How := suSum;
  repeat
    groups := src.Groups(view, 100, more, pending, why);
    Settle(src);
  until not pending;
  Check((why = '') and (Length(groups) = 3), name + ': grouped by one and totalled by another: ' + why);

  { to a file: every row, not only those that were loaded; quotes, line breaks, empty and NULL told apart }
  Db.Exec('create table outs(id integer primary key, t ' + BoolToStr(my, 'varchar(100)', 'text') + ', flag boolean, raw ' +
    BoolToStr(pg, 'bytea', 'blob') + ')');
  Db.Exec('insert into outs values (1, ''a,b'', true, ' + BoolToStr(pg, '''\x00ff''', 'x''00ff''') + '), ' +
    '(2, ''say "hi"'', false, null), (3, '''', null, null), (4, null, null, null), (5, ''two' + #10 + 'lines é'', null, null), ' +
    '(6, ''tab' + #9 + 'here'', null, null)');
  src.Free;
  src := TSqlSource.Create(name, conn, password);
  Settle(src);
  file_ := GetTempDir + 'mkdata-export-' + IntToStr(GetProcessID) + '.csv';
  spec := Default(TExportSpec);
  spec.FileName := file_;
  spec.Headers := TStringArray.Create('id', 't', 'flag', 'raw');
  SetLength(spec.Bools, 4);
  spec.Bools[2] := True;
  SetLength(spec.Texts, 4);
  spec.Texts[1] := True;
  with src.Info('outs') do
    Check(not Columns[0].Textual and Columns[1].Textual and not Columns[2].Textual and not Columns[3].Textual,
      name + ': which columns hold text');
  src.StartExport(DefaultView(src, 'outs'), spec);
  Settle(src);
  was := '"id","t","flag","raw"' + LineEnding
    + '1,"a,b",true,\x00ff' + LineEnding
    + '2,"say ""hi""",false,' + LineEnding
    + '3,"",,' + LineEnding
    + '4,,,' + LineEnding
    + '5,"two' + #10 + 'lines é",,' + LineEnding
    + '6,"tab' + #9 + 'here",,' + LineEnding;
  Check(Contents(file_) = was, name + ': the CSV file: ' + Contents(file_));
  Check(src.ExportSaid = 'Exported 6 rows to ' + file_, name + ': and it is said: ' + src.ExportSaid);
  spec.Tab := True;
  src.StartExport(DefaultView(src, 'outs'), spec);
  Settle(src);
  Check((Pos('1' + #9 + '"a,b"' + #9 + 'true', Contents(file_)) > 0) and (Pos('"tab' + #9 + 'here"', Contents(file_)) > 0),
    name + ': with tabs too, text is quoted');
  spec.Tab := False;
  { all of a large table }
  spec.Headers := TStringArray.Create('id', 'a', 'b', 'c', 'd', 'e');
  SetLength(spec.Bools, 6);
  SetLength(spec.Texts, 0);
  spec.Bools[2] := False;
  spec.Bools[5] := True;
  src.StartExport(DefaultView(src, 'big'), spec);
  Settle(src);
  Check(src.ExportSaid = 'Exported ' + ExportCount(Big) + ' rows to ' + file_, name + ': the large table: ' + src.ExportSaid);
  { stopped: the file of before is still there, whole, and nothing else }
  was := Contents(file_);
  src.StartExport(DefaultView(src, 'big'), spec);
  src.CancelAll;
  Settle(src);
  Check((Pos('Export stopped', src.ExportSaid) = 1) and (Contents(file_) = was) and not FileExists(file_ + '.part'),
    name + ': stopped, nothing written: ' + src.ExportSaid);
  spec.FileName := file_ + PathDelim + 'no' + PathDelim + 'such.csv';
  src.StartExport(DefaultView(src, 'outs'), spec);
  Settle(src);
  Check(Pos('Export failed', src.ExportSaid) = 1, name + ': a place that cannot be written to: ' + src.ExportSaid);
  DeleteFile(file_);

  { grouped: the numbers the database gives when asked directly, NULL last }
  v := DefaultView(src, 'loose');
  Insert(ColRef('t'), v.Group, 0);
  src.Groups(v, 10, more, pending, why);
  Settle(src);
  groups := src.Groups(v, 10, more, pending, why);
  Check((why = '') and (Length(groups) = 2) and (groups[0].Keys[0].Text = 'a') and (groups[0].Count = 2)
    and (groups[1].Keys[0].State = uDataSource.dsNull) and (groups[1].Count = 1), name + ': grouped, NULL last ' + why);
  src.Groups(v, 1, more, pending, why);
  Settle(src);
  groups := src.Groups(v, 1, more, pending, why);
  Check(more and (Length(groups) = 1), name + ': no more groups than asked for, and it is said');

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
