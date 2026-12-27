{ The window on real databases: an SQLite file made here, and a PostgreSQL server when MKDATA_PGTEST names one
  (tools/testdb.sh).  Part of uSelfTest. }

type
  { a clock of the window's own: the longest time between two of its ticks is how long the window stood still }
  TClock = class
    Last, Worst: QWord;
    procedure Tick(Sender: TObject);
  end;

procedure TClock.Tick(Sender: TObject);
var
  now_: QWord;
begin
  now_ := GetTickCount64;
  if (Last > 0) and (now_ - Last > Worst) then Worst := now_ - Last;
  Last := now_;
end;

procedure Idle(ms: Integer);
var
  until_: QWord;
begin
  until_ := GetTickCount64 + ms;
  repeat
    Application.ProcessMessages;
    Sleep(5);
  until GetTickCount64 >= until_;
end;

function Source: TSqlSource;
begin
  if M.State.Source is TSqlSource then Result := TSqlSource(M.State.Source) else Result := nil;
end;

{ until everything asked of the database has come and been drawn }
procedure Settle;
var
  until_: QWord;
begin
  until_ := GetTickCount64 + 20000;
  repeat
    Idle(60);
  until ((M.Opening = nil) and ((Source = nil) or Source.Idle)) or (GetTickCount64 > until_);
  Idle(80);
end;

function CellAt(r, c: Integer): string;
begin
  Result := M.Grid.Model.CellText(r, c);
end;

procedure MakeShop(s: TDbSession; pg: Boolean);
var
  i: Integer;
begin
  s.Exec('create table customers(id integer primary key, name text not null unique, phone text)');
  s.Exec('create table orders(id integer primary key, customer_id integer not null references customers(id), ordered date, ' +
    'total numeric(10,2) constraint total_not_negative check (total >= 0), paid boolean, note text)');
  s.Exec('create index orders_customer on orders(customer_id, ordered)');
  for i := 1 to 40 do s.Exec(Format('insert into customers values (%d, ''Customer %d'', %s)', [i, i, BoolToStr(i mod 9 = 0, 'null', '''555-' + IntToStr(1000 + i) + '''')]));
  if pg then
    s.Exec('insert into orders select i, 1 + i % 40, date ''2026-01-01'' + i % 300, (i % 500) + 0.50, i % 3 = 0, null from generate_series(1, 5000) i')
  else
    s.Exec('insert into orders with recursive n(i) as (select 1 union all select i + 1 from n where i < 5000) ' +
      'select i, 1 + i % 40, date(''2026-01-01'', ''+'' || (i % 300) || '' days''), (i % 500) + 0.5, i % 3 = 0, null from n');
  if pg then
  begin
    { a second schema, with one name of its own and one that the first has too }
    s.Exec('create schema extra');
    s.Exec('create table extra.parts(id integer primary key, label text)');
    s.Exec('create table extra.orders(id integer primary key)');
    s.Exec('insert into extra.parts values (1, ''bolt'')');
    s.Exec('create table extra.bins(id integer primary key, part_id integer)');
  end;
  { no foreign key declared: two of the ten have no order }
  s.Exec('create table payments(id integer primary key, order_id integer, amount integer)');
  for i := 1 to 10 do s.Exec(Format('insert into payments values (%d, %d, %d)', [i, IfThen(i > 8, 999000 + i, i), 10 * i]));
  { a name that tells nothing: only linking by hand finds it }
  s.Exec('create table shipments(id integer primary key, ref integer, note text)');
  for i := 1 to 6 do s.Exec(Format('insert into shipments values (%d, %d, ''x'')', [i, 7 * i]));
  s.Exec('create view big_orders as select * from orders where total > 400');
  if pg then s.Exec('create view slow as select pg_sleep(30)::text as waited')
  else s.Exec('create view slow as with recursive n(i) as (select 1 union all select i + 1 from n where i < 2000000000) select count(*) as waited from n');
end;

procedure Dialogs_;
var
  d: TConnDialog;
  c: TDbSaved;
  i: Integer;
begin
  d := TConnDialog.Create(M);
  try
    Check('an empty description is not tried', d.Wrong <> '');
    for i := 0 to d.ControlCount - 1 do
      if (d.Controls[i] is TButton) and (TButton(d.Controls[i]).Caption = '...') then
        Check('a server has no file to browse for', not d.Controls[i].Visible);
    c := Default(TDbSaved);
    c.Name := 'Shop';
    c.Conn.Host := 'db.invalid';
    c.Conn.Port := 5433;
    c.Conn.Database := 'shop';
    c.Conn.User := 'ann';
    c.Conn.SslMode := 'require';
    c.AskPassword := True;
    d.Fill(c);
    c := d.Read;
    Check('a description comes back as filled in', (d.Wrong = '') and (c.Name = 'Shop') and (c.Conn.Port = 5433) and (c.Conn.User = 'ann')
      and (c.Conn.SslMode = 'require') and c.AskPassword and (c.Conn.Kind = skPostgres));
  finally
    d.Free;
  end;
end;

{ the database's own program: one line for each row, the fields apart with | }
function Program_(const conn: TDbConn; const password, statement: string): TStringArray;
var
  run: TProcess;
  text, chunk: string;
  i, got: Integer;
begin
  run := TProcess.Create(nil);
  try
    if conn.Kind = skSqlite then
    begin
      run.Executable := 'sqlite3';
      run.Parameters.Add('-readonly');
      run.Parameters.Add(conn.Database);
      run.Parameters.Add(statement);
    end
    else
    begin
      run.Executable := 'psql';
      run.Parameters.AddStrings(['-X', '-A', '-t', '-h', conn.Host, '-p', IntToStr(conn.Port), '-U', conn.User,
        '-d', conn.Database, '-c', statement]);
      for i := 1 to GetEnvironmentVariableCount do run.Environment.Add(GetEnvironmentString(i));
      run.Environment.Add('PGPASSWORD=' + password);
    end;
    run.Options := [poUsePipes];
    run.Execute;
    text := '';
    repeat
      chunk := '';
      SetLength(chunk, 65536);
      got := run.Output.Read(chunk[1], Length(chunk));
      text := text + Copy(chunk, 1, got);
    until got <= 0;
    run.WaitOnExit;
  finally
    run.Free;
  end;
  Result := Trim(text).Split(#10);
end;

{ columns from related tables: the lines stay as they are; sorting and filtering by them; going there and back.
  Orders: 5000 of them, 125 for each of 40 customers }
procedure Related(const conn: TDbConn; const password, kind: string);
var
  lines: TStringArray;
  c, i: Integer;
  total: string;
begin
  Click(M.SidePage, 'customers');
  Settle;
  Click(M.LinesPage, '+ Columns, related tables');
  Settle;
  Check(kind + ': several are offered as numbers', Has(M.PanelPage, 'SEVERAL for each row') and Has(M.PanelPage, '125 rows'));
  Click(M.PanelPage, 'how many (COUNT)', '▾ orders');
  Settle;
  Click(M.PanelPage, 'total of total (SUM)', '▾ orders');
  Settle;
  c := Column('orders: how many');
  Check(kind + ': the number is there, the lines the same', (c >= 0) and (M.State.Rows.Count = 40) and (CellAt(1, c) = '125 ›')
    and (CellAt(40, c) = '125 ›'));
  Click(M.PanelHead, '×');
  c := Column('orders: total of total');
  { sorted by a total: every customer once, and the database''s own program agrees }
  ClickCell(0, c);
  ClickCell(0, c);
  Settle;
  total := CellAt(1, c);
  lines := Program_(conn, password, Source.SqlText(M.State.View));
  Check(kind + ': sorted by a total', (M.State.Rows.Count = 40) and (Length(lines) = 40)
    and (lines[0].Split('|')[0] = CellAt(1, Column('id'))) and (lines[39].Split('|')[0] <> lines[0].Split('|')[0]));
  M.State.SetFilter(M.State.View.Columns[c], foAtLeast, [DbValue(total)]);
  M.ShowAll;
  Settle;
  Check(kind + ': filtered by a total', (M.State.Rows.Count >= 1) and (M.State.Rows.Count < 40) and Has(M.LinesPage, 'of 40 rows'));
  lines := Program_(conn, password, Source.SqlText(M.State.View));
  Check(kind + ': A12 with related columns, the same rows', Length(lines) = M.State.Rows.Count);
  M.State.RemoveFilter(0);
  M.ShowAll;
  Settle;

  { to the rows behind a number, and back }
  c := Column('orders: how many');
  i := StrToIntDef(CellAt(1, Column('id')), 0);
  if c >= 0 then
  begin
    M.Grid.ShowCell(1, c);
    Application.ProcessMessages;
    ClickCell(1, c, True);
    Settle;
    Check(kind + ': the rows behind the number', (M.State.View.Table = 'orders') and (M.State.Rows.Count = 125)
      and (CellAt(1, Column('customer_id')) = IntToStr(i) + ' ›') and Has(M.LinesPage, 'customers › '));
    Click(M.ToolsPage, '‹ Back');
    Settle;
    Check(kind + ': and back', (M.State.View.Table = 'customers') and (M.State.Rows.Count = 40));
  end;

  { the record, with its relatives; then from an order to its customer }
  Click(M.ToolsPage, 'Record');
  Settle;
  Check(kind + ': a record shows its relatives', Has(M.RecordPage, 'RELATED TABLES') and Has(M.RecordPage, 'SEVERAL') and Has(M.RecordPage, '125'));
  Click(M.ToolsPage, 'Table');
  Click(M.SidePage, 'orders');
  Settle;
  c := Column('customer_id');
  ClickCell(1, c);
  Settle;
  Check(kind + ': the line says where a key leads', Has(M.ValuePage, 'customers Customer 2') or Has(M.ValuePage, 'customers 2 Customer 2'));
  ClickCell(1, c, True);
  Settle;
  Check(kind + ': a click on › opens the record', (M.State.Face = faRecord) and (M.State.View.Table = 'customers')
    and Has(M.RecordPage, 'Customer 2') and Has(M.LinesPage, 'id = 2'));
  Click(M.ToolsPage, '‹ Back');
  Settle;
  Check(kind + ': back to the orders', (M.State.View.Table = 'orders') and (M.State.Face = faTable));
end;

{ a link the database does not declare: offered, checked against the data, used on a click, and given up again }
procedure Suggestions(const kind: string);
var
  c: Integer;
begin
  Click(M.SidePage, 'orders');
  Settle;
  Check(kind + ': nothing guessed is used unasked', Column('payments: how many') < 0);
  Click(M.LinesPage, '+ Columns, related tables');
  Settle;
  Check(kind + ': suggested, and checked against the data', Has(M.PanelPage, 'SUGGESTED') and Has(M.PanelPage, 'payments.order_id = orders.id')
    and Has(M.PanelPage, '8 of 10 payments tried have such order row'));
  Click(M.PanelPage, 'Use this link', 'SUGGESTED');
  Settle;
  Check(kind + ': taken into use', Has(M.PanelPage, 'your link: payments.order_id → orders.id'));
  Check(kind + ': no word about missing keys where one is declared', not Has(M.PanelPage, 'declares no foreign keys'));
  Click(M.PanelPage, 'how many (COUNT)', '▾ payments');
  Settle;
  c := Column('payments: how many');
  Check(kind + ': its numbers', (c >= 0) and (CellAt(1, c) = '1 ›') and (CellAt(9, c) = '0') and (M.State.Rows.Count = 5000));
  Check(kind + ': remembered', Pos('payments.order_id', M.State.UsedLinkKeys) > 0);
  { 8 orders have a payment, the other 4,992 have none }
  Click(M.PanelPage, 'with some', '▾ payments');
  Settle;
  Check(kind + ': only rows with some', (M.State.Rows.Count = 8) and Has(M.LinesPage, 'payments: at least one'));
  Click(M.PanelPage, 'with none', '▾ payments');
  Settle;
  Check(kind + ': only rows with none', (M.State.Rows.Count = 4992) and Has(M.LinesPage, 'payments: none'));
  Click(M.PanelPage, 'with none', '▾ payments');
  Settle;
  Check(kind + ': the same button again shows all', (M.State.Rows.Count = 5000) and (Length(M.State.View.Filter) = 0));
  Click(M.PanelPage, 'Stop using this link');
  Settle;
  Check(kind + ': given up: the column goes and it is suggested again', (Column('payments: how many') < 0) and Has(M.PanelPage, 'SUGGESTED')
    and (M.State.UsedLinkKeys = ''));
  Click(M.PanelHead, '×');
end;

{ a saved view outlives a column that is dropped from the database }
procedure KeptView(db: TDbSession; const kind: string);
var
  body: string;
  v: TView;
begin
  Click(M.SidePage, 'payments');
  Settle;
  M.State.AddSort(ColRef('amount'), True);
  M.State.SetFilter(ColRef('amount'), foMore, [DbValue('15')]);
  M.ShowAll;
  Settle;
  Click(M.ToolsPage, 'Save view');
  TypeIn(M.ValueField, 'Large payments');
  Settle;
  body := M.State.SavedBody;
  Check(kind + ': saved', ViewFromText(body, v) and (Length(v.Filter) = 1) and (M.State.Rows.Count = 9));
  { as though the database had lost a column since }
  body := StringReplace(body, '"amount"', '"gone_column"', [rfReplaceAll]);
  Click(M.SidePage, 'orders');
  Settle;
  M.State.ShowSaved('Large payments', body);
  M.ShowAll;
  Settle;
  Check(kind + ': opens without what is gone, and says so', (M.State.View.Table = 'payments') and (M.State.Rows.Count = 10)
    and Has(M.ValuePage, 'left out: gone_column'));
  Click(M.SidePage, 'Large payments  •');     { it differs from what was kept, so it has its dot }
  Settle;
  Check(kind + ': and from the file as it was', (M.State.Rows.Count = 9) and (CellAt(1, Column('amount')) = '100'));
end;

{ linking by hand, and the page of all links }
procedure ByHand(const kind: string);
var
  c: Integer;
begin
  Click(M.SidePage, 'shipments');
  Settle;
  Click(M.LinesPage, '+ Columns, related tables');
  Settle;
  Click(M.PanelPage, 'Link another table...');
  Settle;
  Check(kind + ': linking by hand is one click from the panel', Has(M.DefPage, 'LINK BY HAND') and Has(M.DefPage, 'Which column of shipments'));
  Click(M.DefPage, 'ref');
  Click(M.DefPage, 'orders', '2. A row of which table does it mean?');
  Settle;
  Check(kind + ': what cannot match is refused with its reason', Has(M.DefPage, 'for example shipments.ref holds'));
  Click(M.DefPage, 'id', '3. Which column there holds the same?');
  Settle;
  Check(kind + ': examples of both and the check', Has(M.DefPage, 'for example orders.id holds') and Has(M.DefPage, 'all of 6 values tried are there'));
  Snap('byhand-' + kind);
  Click(M.DefPage, 'Use this link');
  Settle;
  Check(kind + ': listed as your own', Has(M.DefPage, 'shipments.ref → orders.id') and Has(M.DefPage, 'your own')
    and (Pos('*', M.State.UsedLinkKeys) = 1));
  Click(M.ToolsPage, '‹ Back');
  Settle;
  Click(M.LinesPage, '+ Columns, related tables');
  Settle;
  Check(kind + ': and offered as a relative', Has(M.PanelPage, 'your link: shipments.ref → orders.id'));
  { the "one" side: all six shipments have their order }
  Click(M.PanelPage, 'without', '▾ orders');
  Settle;
  Check(kind + ': only rows without one', M.State.Rows.Count = 0);
  Click(M.PanelPage, 'with one', '▾ orders');
  Settle;
  Check(kind + ': only rows with one', M.State.Rows.Count = 6);
  Click(M.PanelPage, 'with one', '▾ orders');
  Settle;
  { as at the next start }
  M.State.Source.DropLink('shipments.ref>orders.id');
  M.State.LoadLinkChoices('*shipments.ref>orders.id;*shipments.gone>orders.id', 'payments.order_id>orders.id');
  M.ShowAll;
  Settle;
  Check(kind + ': a kept link comes back, one with a column that is gone is passed over',
    M.State.UsedLinkKeys = '*shipments.ref>orders.id');
  Click(M.PanelPage, 'All links...');
  Settle;
  Check(kind + ': the list of all', Has(M.DefPage, 'IN USE') and Has(M.DefPage, 'declared in the database') and Has(M.DefPage, 'NOT RELATED, you said'));
  Click(M.DefPage, 'Suggest again');
  Settle;
  Check(kind + ': a refusal can be taken back', Has(M.DefPage, 'SUGGESTED') and (M.State.RefusedKeys = ''));
  Click(M.DefPage, 'Stop using');
  Settle;
  Check(kind + ': and a used link given up', M.State.UsedLinkKeys = '');
  Click(M.ToolsPage, '‹ Back');
  Settle;
  c := Column('ref');
  Check(kind + ': back at the rows', (M.State.Face = faTable) and (c >= 0));
  Click(M.LinesPage, '+ Columns, related tables');
  Settle;
  Click(M.PanelPage, 'All links...');
  Click(M.SidePage, 'orders');
  Settle;
  Check(kind + ': a table chosen on that page shows its rows', (M.State.Face = faTable) and (M.State.View.Table = 'orders'));
  Click(M.PanelHead, '×');
end;

{ what both databases must do in the window.  The database is open }
procedure Browse(db: TDbSession; const conn: TDbConn; const password, kind: string);
var
  lines: TStringArray;
  c, n: Integer;
  sql, shown: string;
  clock: TClock;
  timer: TTimer;
  start: QWord;

  procedure Count_(const row: TDbRow; var stop: Boolean);
  begin
  end;

  { what the database itself says of the statement in the strip }
  function RowsOf(const statement: string): Integer;
  var
    cols: TDbResultColumns;
    s: string;
  begin
    s := Trim(statement);
    Delete(s, Length(s), 1);
    Result := db.Run(s, nil, nil, cols);
  end;

begin
  Check(kind + ': opened', (Source <> nil) and Source.Ready and (M.Caption <> 'mkdata'));
  if Source = nil then exit;
  Click(M.SidePage, 'orders');
  Settle;
  Check(kind + ': the rows are there', M.Grid.Visible and (M.State.Rows.Count = 5000) and M.State.Rows.CountExact
    and (CellAt(1, Column('id')) = '1') and (Pos('Row 1 of 5,000 in orders', M.Status.LeftText) > 0));
  Check(kind + ': the customer''s name comes with the orders', (Length(M.State.View.Columns) = 7)
    and (CellAt(1, Column('customer › name')) = 'Customer 2'));
  Check(kind + ': A12 the statement is on the screen', Has(M.SqlPage, 'select t.id, t.customer_id, j1.name'));
  Check(kind + ': it is written as a join', (Pos('left join customers j1 on j1.id = t.customer_id', Source.SqlText(M.State.View)) > 0)
    and (Pos('(select', Source.SqlText(M.State.View)) = 0));

  { to the far end and back }
  M.Grid.SelectCell(5000, 0);
  M.Grid.ShowCell(5000, 0);
  Settle;
  Check(kind + ': the last row', CellAt(5000, 0) = '5000');
  M.Grid.SelectCell(1, 0);
  M.Grid.ShowCell(1, 0);
  Settle;

  { only the rows with the value one is looking at; the statement gives the same }
  c := Column('customer_id');
  ClickCell(1, c);
  Click(M.ValuePage, 'Only rows with 2');
  Settle;
  Check(kind + ': filtered', (M.State.Rows.Count = 125) and Has(M.LinesPage, '125 of 5,000 rows'));
  sql := Source.SqlText(M.State.View);
  Check(kind + ': A12 the statement gives those rows', RowsOf(sql) = 125);
  Click(M.LinesPage, 'customer_id = 2');
  Settle;

  Click(M.LinesPage, '+ Filter');
  Click(M.PanePage, 'paid');
  Settle;
  Check(kind + ': the values to tick arrive', Has(M.PanePage, 'no 3,334') and Has(M.PanePage, 'yes 1,666'));
  Click(M.PanePage, 'yes  1,666');
  Settle;
  Check(kind + ': ticked', (M.State.Rows.Count = 1666) and (CellAt(1, Column('paid')) = 'yes'));
  Click(M.PanePage, 'Close');
  Click(M.LinesPage, '+ Sort');
  Click(M.PanePage, 'total');
  Click(M.PanePage, 'largest first');
  Settle;
  Check(kind + ': sorted and filtered', Pos('499', CellAt(1, Column('total'))) = 1);
  shown := CellAt(1, Column('id'));
  lines := Program_(conn, password, Source.SqlText(M.State.View));
  Check(kind + ': A12 psql or sqlite3 gives the same rows', (Length(lines) = 1666) and (lines[0].Split('|')[0] = shown)
    and (lines[1].Split('|')[0] = CellAt(2, Column('id'))) and (lines[29].Split('|')[0] = CellAt(30, Column('id'))));
  Click(M.ToolsPage, 'Refresh');
  Settle;
  Check(kind + ': the same after asking again', CellAt(1, Column('id')) = shown);
  Snap('db-' + kind);

  Click(M.LinesPage, '+ Columns, related tables');
  Settle;
  Check(kind + ': the panel shows the relative', Has(M.PanelPage, 'ONE for each row') and Has(M.PanelPage, 'foreign key orders.customer_id → customers.id'));
  Click(M.PanelPage, 'note');
  Settle;
  Check(kind + ': a column taken away', Column('note') < 0);
  Click(M.PanelHead, '×');

  Click(M.ToolsPage, 'Definition');
  Settle;
  Check(kind + ': A13 the columns', Has(M.DefPage, 'customer_id') and Has(M.DefPage, 'not NULL') and Has(M.DefPage, 'primary key'));
  Check(kind + ': A13 the keys and indexes', Has(M.DefPage, 'primary key (id)') and Has(M.DefPage, 'orders_customer') and Has(M.DefPage, '(customer_id, ordered)'));
  Check(kind + ': A13 the foreign key', Has(M.DefPage, 'customer_id → customers.id'));
  Check(kind + ': A13 the check', Has(M.DefPage, 'total_not_negative'));
  Snap('def-' + kind);
  Click(M.SidePage, 'customers');
  Settle;
  Click(M.ToolsPage, 'Definition');
  Settle;
  Check(kind + ': A13 who points here', Has(M.DefPage, 'orders.customer_id'));
  Click(M.ToolsPage, 'Table');
  Settle;

  { a record }
  Click(M.ToolsPage, 'Record');
  Settle;
  Check(kind + ': the record', (M.State.Face = faRecord) and Has(M.RecordPage, 'Customer 1'));
  Click(M.RecordPage, 'Next ›');
  Settle;
  Check(kind + ': the next one', Has(M.RecordPage, 'Customer 2'));
  Click(M.ToolsPage, 'Table');

  Related(conn, password, kind);
  Suggestions(kind);
  KeptView(db, kind);
  ByHand(kind);

  { a view: read in one go }
  Click(M.SidePage, 'big_orders');
  Settle;
  n := M.State.Rows.Count;
  Check(kind + ': a view', (n > 500) and M.State.Rows.CountExact and (Pos('a view', M.Status.LeftText) > 0));

  { a statement that takes long: the window does not stand still, and Esc stops it }
  clock := TClock.Create;
  timer := TTimer.Create(nil);
  timer.Interval := 10;
  timer.OnTimer := @clock.Tick;
  Click(M.SidePage, 'slow');
  clock.Last := 0;
  clock.Worst := 0;
  Idle(1500);
  Check(kind + ': waiting is said, with a way to stop', (Source.BusyMs > 1000) and Has(M.ValuePage, 'Loading') and Has(M.ValuePage, 'Stop'));
  WriteLn('  ', kind, ': the window stood still for at most ', clock.Worst, ' ms while waiting');
  Check(kind + ': the window never stops for 100 ms', clock.Worst <= 100);
  start := GetTickCount64;
  Press(VK_ESCAPE);
  while (Source.BusyMs >= 0) and (GetTickCount64 - start < 5000) do Idle(20);
  Idle(100);
  Check(kind + ': Esc stops it within a second', (GetTickCount64 - start < 1000) and Has(M.LinesPage, 'Stopped'));
  timer.Free;
  clock.Free;
  Click(M.SidePage, 'orders');
  Settle;
  Check(kind + ': and browsing goes on', M.State.Rows.Count = 5000);
end;

procedure SlowLine(const conn: TDbConn; const password: string);
var
  line: TProcess;
  saved: TDbSaved;
  port, answer: string;
  start: QWord;
  c: Char;

  function Say(const command: string): string;
  var
    s: string;
  begin
    if command <> '' then
    begin
      s := command + #10;
      line.Input.Write(s[1], Length(s));
    end;
    Result := '';
    while line.Output.Read(c, 1) = 1 do
      if c = #10 then break else Result := Result + c;
  end;

begin
  line := TProcess.Create(nil);
  try
    line.Executable := 'python3';
    line.Parameters.Add('-I');
    line.Parameters.Add(ExtractFilePath(ParamStr(0)) + '..' + PathDelim + 'tools' + PathDelim + 'slowline');
    line.Parameters.Add('--to');
    line.Parameters.Add(conn.Host + ':' + IntToStr(conn.Port));
    line.Options := [poUsePipes];
    line.Execute;
    answer := Say('');
    port := Copy(answer, Pos(' ', answer) + 1, MaxInt);
    Check('the slow line is up', StrToIntDef(port, 0) > 0);
    if StrToIntDef(port, 0) = 0 then exit;
    Say('delay 50');
    saved := Default(TDbSaved);
    saved.Name := 'Far shop';
    saved.Conn := conn;
    saved.Conn.Port := StrToInt(port);
    Fresh;
    M.StartOpen(saved, password);
    Settle;
    Check('over a slow line: opened', Source <> nil);
    if Source = nil then exit;
    start := GetTickCount64;
    Click(M.SidePage, 'orders');
    while (M.State.Rows.Loading or (CellAt(1, 0) <> '1')) and (GetTickCount64 - start < 5000) do Idle(10);
    WriteLn('  first rows after ', GetTickCount64 - start, ' ms at 50 ms delay');
    Check('at 50 ms the first rows show within a second', GetTickCount64 - start < 1000);
    Settle;

    Say('cut');
    M.Grid.SelectCell(3000, 0);
    M.Grid.ShowCell(3000, 0);
    start := GetTickCount64;
    while not Has(M.LinesPage, 'No connection to Far shop') and (GetTickCount64 - start < 8000) do Idle(50);
    Check('the cut is said', Has(M.LinesPage, 'No connection to Far shop') and Has(M.LinesPage, 'Try now'));
    M.Grid.SelectCell(1, 0);
    M.Grid.ShowCell(1, 0);
    Idle(200);
    Check('what was on the screen is still there', (CellAt(1, 0) = '1') and (CellAt(20, 0) = '20'));
    Snap('db-lost');
    Say('restore');
    Click(M.LinesPage, 'Try now');
    start := GetTickCount64;
    while Has(M.LinesPage, 'No connection') and (GetTickCount64 - start < 15000) do Idle(100);
    Check('the line comes back', not Has(M.LinesPage, 'No connection'));
    M.Grid.SelectCell(3000, 0);
    M.Grid.ShowCell(3000, 0);
    Settle;
    Check('and the rows come', CellAt(3000, 0) = '3000');

    { a server that says nothing: the window is not held, and one can give up }
    Say('silent');
    Fresh;
    M.StartOpen(saved, password);
    Idle(400);
    Check('connecting is said, with a way to stop', Has(M.StartPage, 'Connecting to Far shop'));
    start := GetTickCount64;
    Click(M.StartPage, 'Stop');
    Check('Stop gives up at once', (GetTickCount64 - start < 200) and (M.Opening = nil) and not Has(M.StartPage, 'Connecting'));
  finally
    M.CloseDatabase;
    if line.Running then line.Terminate(0);
    line.Free;
  end;
end;

function Suggested_: string;
var
  l: TLink;
begin
  Result := '';
  for l in SuggestLinks(M.State.Source) do Result := Result + LinkKey(l) + ';';
end;

{ tables of another schema are under its name, and go without it elsewhere unless that would be unclear }
procedure Schemas;
var
  i: Integer;
begin
  Check('the other schema has its heading', Has(M.SidePage, 'extra (schema)') and (ItemOf(M.SidePage, 'extra.parts') < 0));
  Click(M.SidePage, 'parts', 'extra  (schema)');
  Settle;
  Check('a table there goes by its own name', Has(M.LinesPage, 'parts: 2 of 2') and not Has(M.LinesPage, 'extra.parts')
    and (Pos('Row 1 of 1 in parts', M.Status.LeftText) > 0));
  Check('the statement keeps the schema', Has(M.SqlPage, 'from extra.parts'));
  Click(M.ToolsPage, 'Definition');
  Settle;
  Check('the definition names the schema', Has(M.LinesPage, 'table in schema extra'));
  Snap('db-schemas');
  Click(M.ToolsPage, 'Table');
  Click(M.SidePage, 'orders', 'extra  (schema)');
  Settle;
  Check('a name in another schema is still recognised', Pos('extra.bins.part_id>extra.parts.id', Suggested_) > 0);
  Check('a name that two have keeps its schema', Has(M.LinesPage, 'extra.orders: 1 of 1'));
  Click(M.SidePage, 'orders');
  Settle;
  { a schema shuts and opens }
  Click(M.SidePage, 'extra  (schema)');
  i := ItemOf(M.SidePage, 'extra  (schema)  · 3');
  Check('a shut schema says how much is in it', (i >= 0) and (isShut in M.SidePage.Items[i].Style)
    and (ItemOf(M.SidePage, 'parts', 'extra  (schema)  · 3') < 0) and (ItemOf(M.SidePage, 'bins') < 0));
  Check('the other tables stay', ItemOf(M.SidePage, 'orders') >= 0);
  Snap('db-schema-shut');
  M.SideFind.Text := 'bins';          { it searches as one types }
  Application.ProcessMessages;
  Check('a search finds what is in a shut schema', ItemOf(M.SidePage, 'bins', 'extra  (schema)') >= 0);
  M.SideFind.Text := '';          { it searches as one types }
  Application.ProcessMessages;
  Check('and it is shut again afterwards', ItemOf(M.SidePage, 'bins') < 0);
  M.LoadLinks;
  Check('it is remembered for this database', M.State.ShutSchemas.IndexOf('extra') >= 0);
  Click(M.SidePage, 'extra  (schema)  · 3');
  Check('a second click opens it', (ItemOf(M.SidePage, 'bins', 'extra  (schema)') >= 0) and (M.State.ShutSchemas.Count = 0));
end;

{ links made of two columns: declared, opened from a row, and made by hand }
procedure SeveralColumns(const dir: string);
var
  fileName: string;
  conn: TDbConn;
  db: TDbSession;
  c, i: Integer;
begin
  fileName := dir + 'pairs.sqlite';
  FileClose(FileCreate(fileName));
  conn := Default(TDbConn);
  conn.Kind := skSqlite;
  conn.Database := fileName;
  db := TLiteSession.Create;
  db.Connect(conn, '', False);
  db.Exec('create table lines(order_id integer not null, line integer not null, name text, primary key (order_id, line))');
  db.Exec('create table checks(id integer primary key, order_id integer, line integer, foreign key (order_id, line) references lines(order_id, line))');
  db.Exec('create table stock(id integer primary key, o integer, l integer)');
  for i := 1 to 4 do db.Exec(Format('insert into lines values (%d, %d, ''item %d'')', [(i + 1) div 2, 2 - i mod 2, i]));
  db.Exec('insert into checks values (1, 1, 2), (2, 2, 1), (3, 2, null)');
  db.Exec('insert into stock values (1, 1, 1), (2, 2, 2)');
  db.Free;
  Fresh;
  M.OpenFile(fileName);
  Settle;

  Click(M.SidePage, 'checks');
  Settle;
  Check('two columns: both show that they lead on', (CellAt(1, Column('order_id')) = '1 ›') and (CellAt(1, Column('line')) = '2 ›')
    and (CellAt(3, Column('order_id')) = '2 ›'));
  Click(M.LinesPage, '+ Columns, related tables');
  Settle;
  Check('the panel names both', Has(M.PanelPage, 'checks (order_id, line) → lines (order_id, line)'));
  { declared, and the other table has a name column: it is there from the start }
  Settle;
  c := Column('lines › name');
  Check('it follows both of the columns it comes by', (c > Column('order_id')) and (c > Column('line')));
  Check('the related column, matched on both', (c >= 0) and (CellAt(1, c) = 'item 2') and (CellAt(2, c) = 'item 3') and (CellAt(3, c) = 'NULL'));
  Check('a row with a key of two is named by both', Has(M.PanelPage, '1/2 item 2'));
  Snap('pairs');
  M.State.Col := Column('line');
  M.ShowAll;
  Settle;
  Check('the value pane says where it leads', Has(M.ValuePage, 'points to lines (order_id, line)'));
  M.OpenCell;
  Settle;
  Check('and opens that one line', (M.State.View.Table = 'lines') and (M.State.Rows.Count = 1) and Has(M.RecordPage, 'item 2'));

  { by hand: the first column does not tell a row apart, so the other is asked for }
  Click(M.SidePage, 'stock');
  Settle;
  Click(M.LinesPage, '+ Columns, related tables');
  Settle;
  Click(M.PanelPage, 'Link another table...');
  Settle;
  Click(M.DefPage, 'o');
  Click(M.DefPage, 'lines', '2. A row of which table does it mean?');
  Click(M.DefPage, 'order_id', '3. Which column there holds the same?');
  Settle;
  Check('by hand: one of two is not enough, and the other is asked for', Has(M.DefPage, 'order_id alone can mean several rows of lines')
    and Has(M.DefPage, 'holds lines.line?') and (ItemOf(M.DefPage, 'Use this link') < 0));
  Click(M.DefPage, 'l', 'And which column of stock holds lines.line?');
  Settle;
  Check('then it can be checked and used', Has(M.DefPage, 'stock (o, l) → lines (order_id, line): all of 2 values tried are there'));
  Snap('pairs-byhand');
  Click(M.DefPage, 'Use this link');
  Settle;
  Check('it is kept as one link', M.State.UsedLinkKeys = '*stock.o,l>lines.order_id,line');
  M.State.Source.DropLink('stock.o,l>lines.order_id,line');
  M.State.LoadLinkChoices('*stock.o,l>lines.order_id,line', '');
  Check('and read back', M.State.UsedLinkKeys = '*stock.o,l>lines.order_id,line');
  { where you were, in a database that answers later }
  Click(M.ToolsPage, '‹ Back');
  Click(M.SidePage, 'lines');
  Settle;
  M.State.AddSort(ColRef('name'), True);
  M.ShowAll;
  Settle;
  Fresh;
  Click(M.StartPage, 'Continue where you were: lines in pairs.sqlite');
  Settle;
  Check('a database file is continued too', (M.State.View.Table = 'lines') and (Length(M.State.View.Order) = 1)
    and (CellAt(1, Column('name')) = 'item 4'));
  Fresh;
  DeleteFile(fileName);
end;

procedure Databases;
var
  dir, fileName: string;
  conn: TDbConn;
  p: TStringArray;
  db: TDbSession;
  saved: TDbSaved;
begin
  Where := 'database';
  Fresh;
  M.SetBounds(M.Left, M.Top, S_(1200), S_(800));
  Application.ProcessMessages;
  Check('the start screen offers both ways in', (ItemOf(M.StartPage, '+ Add a database') >= 0) and (ItemOf(M.StartPage, 'Open an SQLite file...') >= 0));
  Dialogs_;
  {$IFDEF WINDOWS}
  { the rest compares with psql, sqlite3 and the python tools, which are the Linux ones }
  WriteLn('  databases in the window: skipped on Windows');
  exit;
  {$ENDIF}

  dir := GetTempDir + 'mkdata-self-' + IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(dir);
  fileName := dir + 'shop.sqlite';
  FileClose(FileCreate(fileName));
  conn := Default(TDbConn);
  conn.Kind := skSqlite;
  conn.Database := fileName;
  db := TLiteSession.Create;
  db.Connect(conn, '', False);
  MakeShop(db, False);
  M.OpenFile(fileName);
  Settle;
  Browse(db, conn, '', 'sqlite');
  Fresh;
  M.OpenFile(dir + 'none.sqlite');
  Settle;
  Check('a file that is not there is said so', (M.State.Source = nil) and Has(M.StartPage, 'There is no database file'));
  db.Free;
  DeleteFile(fileName);

  { a database that declares nothing says so, where the columns are chosen }
  fileName := dir + 'bare.sqlite';
  FileClose(FileCreate(fileName));
  conn.Database := fileName;
  db := TLiteSession.Create;
  db.Connect(conn, '', False);
  db.Exec('create table authors(id integer primary key, name text)');
  db.Exec('create table books(id integer primary key, author_id integer)');
  db.Exec('insert into authors values (1, ''A'')');
  db.Exec('insert into books values (1, 1)');
  db.Free;
  Fresh;
  M.OpenFile(fileName);
  Settle;
  Click(M.SidePage, 'books');
  Settle;
  Click(M.LinesPage, '+ Columns, related tables');
  Settle;
  Check('no declared keys: said, with what is done instead', Has(M.PanelPage, 'declares no foreign keys') and Has(M.PanelPage, 'SUGGESTED'));
  Fresh;
  DeleteFile(fileName);
  SeveralColumns(dir);
  RemoveDir(dir);

  p := GetEnvironmentVariable('MKDATA_PGTEST').Split('|');
  if Length(p) <> 5 then
  begin
    WriteLn('  PostgreSQL in the window: skipped (MKDATA_PGTEST is not set)');
    exit;
  end;
  conn := Default(TDbConn);
  conn.Host := p[0];
  conn.Database := p[1];
  conn.User := p[2];
  conn.Port := StrToInt(p[4]);
  db := TPgSession.Create;
  db.Connect(conn, p[3], False);
  MakeShop(db, True);
  db.Exec('analyze');
  saved := Default(TDbSaved);
  saved.Name := 'Test shop';
  saved.Conn := conn;
  Fresh;
  M.StartOpen(saved, p[3] + 'x');
  Settle;
  Check('a wrong password is said so', (M.State.Source = nil) and Has(M.StartPage, 'password'));
  M.StartOpen(saved, p[3]);
  Settle;
  Browse(db, conn, p[3], 'postgres');
  Schemas;
  SlowLine(conn, p[3]);
  db.Free;
end;
