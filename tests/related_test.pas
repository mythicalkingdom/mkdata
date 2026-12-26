{ Related columns on a real database, against PLAN's M4: whatever is added, the lines and their number stay; totals from
  two relatives are what counting one by one gives; sorting and filtering by related columns reaches every line once;
  the statement that is shown gives the same rows; and links the database does not declare are suggested.
  SQLite always; PostgreSQL with MKDATA_PGTEST, MariaDB with MKDATA_MYTEST (tools/testdb.sh). }
program related_test;
{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, Math, process, uDbTypes, uDbSession, uSqlText, uDbPg, uDbLite, uDbMy, uDataSource, uViews, uSqlSource;

const
  Orders = 900;                        { more than a few pages }

type
  TLines = class
    List: TStringList;
    procedure Take(const row: TDbRow; var stop: Boolean);
  end;

var
  Checks, Passed: Integer;
  Db: TDbSession;

procedure Check(ok: Boolean; const what: string);
begin
  Inc(Checks);
  if ok then Inc(Passed) else WriteLn('FAILED: ', what);
end;

procedure TLines.Take(const row: TDbRow; var stop: Boolean);
var
  i: Integer;
  s: string;
begin
  s := '';
  for i := 0 to High(row) do
  begin
    if i > 0 then s := s + '|';
    if row[i].State <> uDbTypes.dsNull then s := s + row[i].Text;
  end;
  List.Add(s);
end;

function Ask(const sql: string): TStringList;
var
  t: TLines;
  cols: TDbResultColumns;
  s: string;
begin
  t := TLines.Create;
  t.List := TStringList.Create;
  s := Trim(sql);
  if (s <> '') and (s[Length(s)] = ';') then Delete(s, Length(s), 1);
  Db.Run(s, nil, @t.Take, cols);
  Result := t.List;
  t.Free;
end;

procedure Settle(src: TSqlSource);
var
  until_: QWord;
begin
  until_ := GetTickCount64 + 60000;
  repeat
    src.Pump;
    if src.Idle then break;
    Sleep(1);
  until GetTickCount64 > until_;
  src.Pump;
end;

function At(src: TSqlSource; rows: TRowset; row: Integer; const ref: TColRef): string;
var
  v: uDataSource.TDbValue;
  until_: QWord;
begin
  until_ := GetTickCount64 + 60000;
  repeat
    v := rows.ValueOf(row, ref);
    if v.State <> uDataSource.dsPending then break;
    src.Pump;
    Sleep(0);
  until (GetTickCount64 > until_) or (rows.Problem <> '');
  if v.State = uDataSource.dsPending then raise Exception.Create('a row never came: ' + rows.Problem);
  if v.State = uDataSource.dsNull then Result := '' else Result := v.Text;
end;

{ all rows of a view, the key and then the refs asked for }
function Walk(src: TSqlSource; const view: TView; const key: array of string; const refs: array of TColRef): TStringList;
var
  rows: TRowset;
  i, k: Integer;
  s: string;
begin
  Result := TStringList.Create;
  rows := src.Rows(view);
  Settle(src);
  i := 0;
  while i < rows.Count do
  begin
    s := '';
    for k := 0 to High(key) do
    begin
      if k > 0 then s := s + '/';
      s := s + At(src, rows, i, ColRef(key[k]));
    end;
    for k := 0 to High(refs) do s := s + '|' + At(src, rows, i, refs[k]);
    Result.Add(s);
    Inc(i);
  end;
  rows.Free;
end;

function Once(list: TStringList): Boolean;
var
  s: TStringList;
begin
  s := TStringList.Create;
  s.Assign(list);
  s.Sorted := False;
  s.Sort;
  Result := True;
  while s.Count > 1 do
  begin
    if s[0] = s[1] then Result := False;
    s.Delete(0);
  end;
  s.Free;
end;

{ every column that the panel could add to a table: "one" steps, then "several" steps ending in a number }
procedure Offered(src: TSqlSource; const table: string; const way: TLinkPath; several: Boolean; var refs: TColRefs);
var
  l: TLink;
  info: TTableInfo;
  c: TDbColumn;

  procedure Go(const l: TLink; forward, one: Boolean);
  var
    next: TLinkPath;
    target: string;
    s: TSummary;
  begin
    { not straight back }
    if (Length(way) > 0) and (way[High(way)].Link = LinkKey(l)) and (way[High(way)].Forward <> forward) then exit;
    if several and one then exit;
    next := AddStep(way, l, forward);
    if forward then target := l.ToTable else target := l.FromTable;
    info := src.Info(target);
    if one and not several then
    begin
      for c in info.Columns do Insert(PathRef(next, c.Name), refs, Length(refs));
    end
    else
    begin
      Insert(PathRef(next, '', suCount), refs, Length(refs));
      for c in info.Columns do
        if c.Kind in [uDataSource.dkInteger, uDataSource.dkDecimal] then
          for s := suSum to suLargest do Insert(PathRef(next, c.Name, s), refs, Length(refs));
    end;
    if Length(next) < 3 then Offered(src, target, next, several or not one, refs);
  end;

begin
  for l in src.Links do
  begin
    if l.FromTable = table then Go(l, True, l.ToUnique);
    if l.ToTable = table then Go(l, False, l.FromUnique);
  end;
end;

function LinkFrom(src: TSqlSource; const table, column: string): TLink;
var
  l: TLink;
begin
  for l in src.Links do
    if (l.FromTable = table) and (l.FromCols[0] = column) then exit(l);
  raise Exception.Create('no link from ' + table + '.' + column);
end;

function Session(const conn: TDbConn): TDbSession;
begin
  case conn.Kind of
    skPostgres: Result := TPgSession.Create;
    skMysql: Result := TMySession.Create;
  else
    Result := TLiteSession.Create;
  end;
end;

{ two texts with a mark between them, as each database writes it }
function Joined(const a, mark, b: string): string;
begin
  if Db.Dialect = sdMysql then Result := 'concat(' + a + ', ''' + mark + ''', ' + b + ')'
  else Result := a + ' || ''' + mark + ''' || ' + b;
end;

procedure Make(pg: Boolean);
var
  i, k: Integer;
  t: string;                           { MariaDB pages a text by counting; a varchar by value, as the others do }

  function N(v: Integer; missing: Boolean): string;
  begin
    if missing then Result := 'null' else Result := IntToStr(v);
  end;

begin
  if Db.Dialect = sdMysql then t := 'varchar(100)' else t := 'text';
  { the foreign keys after the columns: MariaDB reads a REFERENCES beside a column and does nothing with it }
  Db.Exec('create table regions(id integer primary key, name ' + t + ')');
  Db.Exec('create table people(id integer primary key, name ' + t + ', manager_id integer, region_id integer, ' +
    'foreign key (manager_id) references people(id), foreign key (region_id) references regions(id))');
  Db.Exec('create table orders(id integer primary key, buyer integer, seller integer, day date, ' +
    'foreign key (buyer) references people(id), foreign key (seller) references people(id))');
  { "lines" is a word MariaDB keeps for itself }
  if Db.Dialect = sdMysql then Db.Exec('set session sql_mode = concat(@@sql_mode, '',ANSI_QUOTES'')');
  Db.Exec('create table "lines"(order_id integer not null, line integer not null, qty integer, price numeric(8,2), ' +
    'primary key (order_id, line), foreign key (order_id) references orders(id))');
  Db.Exec('create table pays(id integer primary key, order_id integer, amount numeric(8,2), foreign key (order_id) references orders(id))');
  Db.Exec('create table tags(id integer primary key, name ' + t + ')');
  Db.Exec('create table order_tags(order_id integer not null, tag_id integer not null, primary key (order_id, tag_id), ' +
    'foreign key (order_id) references orders(id), foreign key (tag_id) references tags(id))');
  { a second go-between to the tags, with an id of its own: the same tag can be picked twice for one order }
  Db.Exec('create table picks(id integer primary key, order_id integer, tag_id integer, qty integer, ' +
    'foreign key (order_id) references orders(id), foreign key (tag_id) references tags(id))');
  { a link of two columns, declared; some rows point nowhere and some hold only half }
  Db.Exec('create table checks(id integer primary key, order_id integer, line integer, grade integer, foreign key (order_id, line) references "lines"(order_id, line))');
  { the same two names and no declaration: to be suggested }
  Db.Exec('create table parcels(id integer primary key, order_id integer, line integer)');
  Db.BeginWrite;
  for i := 1 to 4 do Db.Exec(Format('insert into regions values (%d, ''region %d'')', [i, i]));
  for i := 1 to 30 do Db.Exec(Format('insert into people values (%d, ''person %d'', %s, %s)', [i, i, N(1 + i div 7, i < 7), N(1 + i mod 4, i mod 11 = 0)]));
  for i := 1 to 3 do Db.Exec(Format('insert into tags values (%d, ''tag %d'')', [i, i]));
  for i := 1 to Orders do
  begin
    Db.Exec(Format('insert into orders values (%d, %s, %s, ''2026-%.2d-%.2d'')', [i, N(1 + i mod 30, i mod 13 = 0), N(1 + i mod 7, i mod 17 = 0), 1 + i mod 12, 1 + i mod 28]));
    for k := 1 to i mod 4 do Db.Exec(Format('insert into "lines" values (%d, %d, %d, %d.25)', [i, k, i mod 5 + k, i mod 9]));
    for k := 1 to i mod 3 do Db.Exec(Format('insert into pays values (%d, %d, %d.50)', [i * 10 + k, i, k * 3 + i mod 4]));
    if i mod 2 = 0 then Db.Exec(Format('insert into order_tags values (%d, %d)', [i, 1 + i mod 3]));
  end;
  k := 0;
  for i := 1 to Orders do
    if i mod 5 <> 0 then
    begin
      Inc(k);
      Db.Exec(Format('insert into picks values (%d, %d, %d, 1)', [k, i, 1 + i mod 3]));
      Inc(k);
      Db.Exec(Format('insert into picks values (%d, %d, %d, 1)', [k, i, 1 + i mod 3]));
      if i mod 4 = 0 then
      begin
        Inc(k);
        Db.Exec(Format('insert into picks values (%d, %d, %d, 1)', [k, i, 1 + (i + 1) mod 3]));
      end;
    end;
  k := 0;
  for i := 1 to Orders do
    if i mod 4 >= 2 then
    begin
      Inc(k);
      Db.Exec(Format('insert into checks values (%d, %d, 2, %d)', [k, i, i mod 5]));
      if i mod 3 = 0 then
      begin
        Inc(k);
        Db.Exec(Format('insert into checks values (%d, %d, 2, %d)', [k, i, 9]));
      end;
    end;
  Db.Exec(Format('insert into checks values (%d, 1, null, 1)', [k + 1]));
  Db.Exec(Format('insert into checks values (%d, null, 1, 1)', [k + 2]));
  for i := 1 to 40 do Db.Exec(Format('insert into parcels values (%d, %d, %d)', [i, i, 1 + Ord(i > 30) * 8]));
  Db.Commit;
  if pg then Db.Exec('analyze');
end;

{ a link of two columns: both are matched together, everywhere }
procedure Compound(src: TSqlSource; const name: string);
var
  two, l: TLink;
  links: TLinks;
  view: TView;
  got, truth, shown: TStringList;
  grades, count_, buyerOfLine: TColRef;
  i, wrong, found_, tried: Integer;
  key, rowName: string;
  pending: Boolean;
  until_: QWord;
  values: TDbValueList;
begin
  two := LinkFrom(src, 'checks', 'order_id');
  Check((ColList(two.FromCols) = 'order_id,line') and (ColList(two.ToCols) = 'order_id,line') and two.ToUnique and not two.FromUnique,
    name + ': a foreign key of two columns is one link: ' + LinkKey(two));

  { from the two-column side: the line's quantity, and from there the order's buyer }
  view := DefaultView(src, 'checks');
  buyerOfLine := PathRef(AddStep(AddStep(AddStep(nil, two, True), LinkFrom(src, 'lines', 'order_id'), True), LinkFrom(src, 'orders', 'buyer'), True), 'name');
  Insert(PathRef(AddStep(nil, two, True), 'qty'), view.Columns, Length(view.Columns));
  Insert(buyerOfLine, view.Columns, Length(view.Columns));
  got := Walk(src, view, ['id'], [view.Columns[High(view.Columns) - 1], buyerOfLine]);
  truth := Ask('select c.id, l.qty, p.name from checks c left join "lines" l on l.order_id = c.order_id and l.line = c.line ' +
    'left join orders o on o.id = l.order_id left join people p on p.id = o.buyer order by c.id');
  Check(got.Text = truth.Text, name + ': one relative by two columns, and on from it; none where a half is NULL');
  shown := Ask(src.SqlText(view));
  Check(shown.Count = got.Count, name + ': and the statement shown gives those rows');
  got.Free;
  truth.Free;
  shown.Free;

  { from the key's side: how many, and their total; checks has no index on the pair }
  view := DefaultView(src, 'lines');
  count_ := PathRef(AddStep(nil, two, False), '', suCount);
  grades := PathRef(AddStep(nil, two, False), 'grade', suSum);
  Insert(count_, view.Columns, Length(view.Columns));
  Insert(grades, view.Columns, Length(view.Columns));
  got := Walk(src, view, ['order_id', 'line'], [count_, grades]);
  truth := Ask('select ' + Joined('l.order_id', '/', 'l.line') + ', (select count(*) from checks c where c.order_id = l.order_id and c.line = l.line), ' +
    '(select sum(grade) from checks c where c.order_id = l.order_id and c.line = l.line) from "lines" l order by l.order_id, l.line');
  Check(got.Text = truth.Text, name + ': how many and their total, matched on both columns');
  got.Free;
  truth.Free;

  { going there from one line }
  view := DefaultView(src, 'checks');
  view.FromTable := 'lines';
  view.FromKey := '6' + #31 + '2';
  view.FromPath := AddStep(nil, two, False);
  got := Walk(src, view, ['order_id', 'line'], []);
  Check((got.Count = 2) and (got[0] = '6/2') and (Ask(src.SqlText(view)).Count = 2), name + ': the rows behind one line');
  got.Free;

  { looking up one record by both values, and not by half }
  values := [uDataSource.DbValue('6'), uDataSource.DbValue('2')];
  until_ := GetTickCount64 + 10000;
  repeat
    src.Pump;
    pending := False;
    if src.LookUp(two, values, key, rowName, pending) then break;
    Sleep(1);
  until not pending and (GetTickCount64 > until_);
  Check(key = '6' + #31 + '2', name + ': the record is found by both');
  values[1] := uDataSource.DbNull;
  Check(not src.LookUp(two, values, key, rowName, pending) and not pending, name + ': and nothing for a NULL half');

  { suggested by the names of the whole key, and checked on both columns together }
  links := SuggestLinks(src);
  l := Default(TLink);
  for i := 0 to High(links) do
    if (links[i].FromTable = 'parcels') and (links[i].ToTable = 'lines') then l := links[i];
  Check(ColList(l.FromCols) = 'order_id,line', name + ': two columns named as another table''s key are suggested');
  if l.FromTable = '' then exit;
  wrong := 0;
  repeat
    src.CheckLink(l, 1000, found_, tried);
    src.Pump;
    Sleep(1);
    Inc(wrong);
  until (tried >= 0) or (wrong > 10000);
  truth := Ask('select count(*) from parcels p where exists (select 1 from "lines" l where l.order_id = p.order_id and l.line = p.line)');
  Check((tried = 40) and (found_ = StrToInt(truth[0])) and (found_ < 40), Format('%s: checked on the pair: %d of %d, truly %s', [name, found_, tried, truth[0]]));
  truth.Free;
end;

{ many to many: what is on the other side of a table of two links, each counted once }
procedure GoBetween(src: TSqlSource; const name: string);
var
  picks, pickTag, l: TLink;
  one, two: TLink;
  view: TView;
  tags_: TColRef;
  path: TLinkPath;
  got, truth: TStringList;
  f: TFilterItem;
begin
  Check(IsGoBetween(src, 'picks', one, two) and IsGoBetween(src, 'order_tags', one, two) and not IsGoBetween(src, 'orders', one, two)
    and not IsGoBetween(src, 'lines', one, two), name + ': which tables only join two others');
  picks := LinkFrom(src, 'picks', 'order_id');
  pickTag := LinkFrom(src, 'picks', 'tag_id');
  path := AddStep(AddStep(nil, picks, False), pickTag, True);
  tags_ := PathRef(path, '', suCount);
  Check(ColTitle(src, tags_) = 'tags through picks: how many', name + ': named by the way, there being two: ' + ColTitle(src, tags_));
  view := DefaultView(src, 'orders');
  Insert(tags_, view.Columns, Length(view.Columns));
  got := Walk(src, view, ['id'], [tags_]);
  truth := Ask('select o.id, (select count(distinct tag_id) from picks p where p.order_id = o.id) from orders o order by o.id');
  Check((got.Text = truth.Text) and (truth[3] = '4|2'), name + ': each tag counted once for an order, however often picked');
  truth.Free;
  truth := Ask(src.SqlText(view));
  Check(truth.Count = got.Count, name + ': the statement shown gives those lines');
  truth.Free;
  got.Free;

  f := Default(TFilterItem);
  f.Ref := tags_;
  f.Op := foIs;
  f.Values := [uDataSource.DbValue('2')];
  view.Filter := [f];
  got := Walk(src, view, ['id'], []);
  truth := Ask('select o.id from orders o where (select count(distinct tag_id) from picks p where p.order_id = o.id) = 2 order by o.id');
  Check((got.Count > 0) and (got.Text = truth.Text), name + ': and filtered by that number');
  got.Free;
  truth.Free;

  { going there: the tags themselves, each once }
  view := DefaultView(src, 'tags');
  view.FromTable := 'orders';
  view.FromKey := '4';
  view.FromPath := path;
  got := Walk(src, view, ['id'], []);
  Check((got.Count = 2) and Once(got) and (Ask(src.SqlText(view)).Count = 2), name + ': the tags of one order');
  got.Free;
end;

procedure Run(const conn: TDbConn; const password, name: string);
var
  src: TSqlSource;
  view, v: TView;
  refs: TColRefs;
  plain, got, truth: TStringList;
  i, k, wrong, n: Integer;
  buyer, seller, lines_, pays_, tags_: TLink;
  count_, sum_, paid, managerRegion, buyerName: TColRef;
  f: TFilterItem;
  table: string;

  procedure Load_(const sql: string);
  begin
    FreeAndNil(truth);
    truth := Ask(sql);
  end;

begin
  Db := Session(conn);
  Db.Connect(conn, password, False);
  Make(conn.Kind = skPostgres);
  src := TSqlSource.Create(name, conn, password);
  Settle(src);
  Check(src.Ready and (Length(src.Links) = 11), Format('%s: the eleven foreign keys are links (%d)', [name, Length(src.Links)]));
  truth := nil;

  { 1: whatever is added, the same lines }
  for table in TStringArray.Create('orders', 'people') do
  begin
    view := DefaultView(src, table);
    view.Columns := nil;
    for i := 0 to High(src.Info(table).Columns) do
      Insert(ColRef(src.Info(table).Columns[i].Name), view.Columns, Length(view.Columns));
    plain := Walk(src, view, ['id'], []);
    refs := nil;
    Offered(src, table, nil, False, refs);
    wrong := 0;
    for i := 0 to High(refs) do
    begin
      v := CopyView(view);
      Insert(refs[i], v.Columns, Length(v.Columns));
      got := Walk(src, v, ['id'], []);
      if (got.Text <> plain.Text) or (Ask(src.SqlText(v)).Count <> plain.Count) then
      begin
        if wrong < 3 then WriteLn('  ', name, ' ', table, ': "', ColTitle(src, refs[i]), '" changes the lines: ', got.Count, ' of ', plain.Count);
        Inc(wrong);
      end;
      got.Free;
    end;
    Check((wrong = 0) and (Length(refs) > 30), Format('%s: %d columns added to %s, each leaves the lines as they were', [name, Length(refs), table]));
    plain.Free;
  end;

  { 2: two relatives side by side are each right }
  buyer := LinkFrom(src, 'orders', 'buyer');
  seller := LinkFrom(src, 'orders', 'seller');
  lines_ := LinkFrom(src, 'lines', 'order_id');
  pays_ := LinkFrom(src, 'pays', 'order_id');
  tags_ := LinkFrom(src, 'order_tags', 'order_id');
  count_ := PathRef(AddStep(nil, lines_, False), '', suCount);
  sum_ := PathRef(AddStep(nil, lines_, False), 'qty', suSum);
  paid := PathRef(AddStep(nil, pays_, False), 'amount', suSum);
  buyerName := PathRef(AddStep(nil, buyer, True), 'name');
  view := DefaultView(src, 'orders');
  Insert(count_, view.Columns, Length(view.Columns));
  Insert(sum_, view.Columns, Length(view.Columns));
  Insert(paid, view.Columns, Length(view.Columns));
  got := Walk(src, view, ['id'], [count_, sum_, paid]);
  Load_('select o.id, (select count(*) from "lines" where order_id = o.id), (select sum(qty) from "lines" where order_id = o.id), ' +
    '(select sum(amount) from pays where order_id = o.id) from orders o order by o.id');
  wrong := Abs(got.Count - truth.Count);
  for i := 0 to Min(got.Count, truth.Count) - 1 do
  begin
    { numbers compared as numbers: 3.5 and 3.50 are one }
    n := 0;
    for k := 0 to 3 do
      if StrToFloatDef(StringReplace(got[i].Split('|')[k], '.', DefaultFormatSettings.DecimalSeparator, []), -1) <>
        StrToFloatDef(StringReplace(truth[i].Split('|')[k], '.', DefaultFormatSettings.DecimalSeparator, []), -1) then n := 1;
    Inc(wrong, n);
  end;
  Check(wrong = 0, Format('%s: two totals side by side equal those counted apart (%d differ)', [name, wrong]));
  got.Free;

  { the manager's region: two "one" steps beyond the buyer, the table pointing at itself }
  managerRegion := PathRef(AddStep(AddStep(AddStep(nil, buyer, True), LinkFrom(src, 'people', 'manager_id'), True),
    LinkFrom(src, 'people', 'region_id'), True), 'name');
  v := DefaultView(src, 'orders');
  Insert(managerRegion, v.Columns, Length(v.Columns));
  got := Walk(src, v, ['id'], [managerRegion]);
  Load_('select o.id, r.name from orders o left join people p on p.id = o.buyer left join people m on m.id = p.manager_id ' +
    'left join regions r on r.id = m.region_id order by o.id');
  Check(got.Text = truth.Text, name + ': three steps, through a table that points at itself');
  got.Free;

  { 3: sorted and filtered by related columns, every line once, in the database's own order }
  v := CopyView(view);
  SetLength(v.Order, 3);
  v.Order[0].Ref := buyerName;
  v.Order[0].Desc := False;
  v.Order[1].Ref := paid;
  v.Order[1].Desc := True;
  v.Order[2].Ref := count_;
  v.Order[2].Desc := False;
  got := Walk(src, v, ['id'], []);
  Load_('select o.id from orders o left join people p on p.id = o.buyer order by p.name, (select sum(amount) from pays where order_id = o.id) desc, ' +
    '(select count(*) from "lines" where order_id = o.id), o.id');
  Check((got.Count = Orders) and Once(got) and (got.Text = truth.Text), Format('%s: sorted by a name and two numbers, every line once (%d)', [name, got.Count]));
  plain := Ask(src.SqlText(v));
  wrong := Abs(plain.Count - got.Count);
  for i := 0 to Min(plain.Count, got.Count) - 1 do
    if plain[i].Split('|')[0] <> got[i] then Inc(wrong);
  Check(wrong = 0, name + ': the statement shown gives the same rows in the same order');
  plain.Free;
  got.Free;

  f := Default(TFilterItem);
  f.Ref := sum_;
  f.Op := foAtLeast;
  f.Values := [uDataSource.DbValue('6')];
  v.Filter := [f];
  got := Walk(src, v, ['id'], []);
  Load_('select o.id from orders o left join people p on p.id = o.buyer where (select sum(qty) from "lines" where order_id = o.id) >= 6 ' +
    'order by p.name, (select sum(amount) from pays where order_id = o.id) desc, (select count(*) from "lines" where order_id = o.id), o.id');
  Check((got.Count > 200) and (got.Text = truth.Text), Format('%s: filtered by a total (%d)', [name, got.Count]));
  got.Free;
  f.Ref := buyerName;
  f.Op := foEmpty;
  f.Values := nil;
  v.Filter := [f];
  got := Walk(src, v, ['id'], []);
  Load_('select count(*) from orders where buyer is null');
  Check(got.Count = StrToInt(truth[0]), name + ': "has no buyer" by the related name');
  got.Free;

  Compound(src, name);
  GoBetween(src, name);

  { going there: only the rows reached from one record }
  v := DefaultView(src, 'lines');
  v.FromTable := 'orders';
  v.FromKey := '7';
  v.FromPath := AddStep(nil, lines_, False);
  got := Walk(src, v, ['order_id', 'line'], []);
  Check((got.Count = 3) and (got[0] = '7/1') and (Ask(src.SqlText(v)).Count = 3), name + ': the rows behind one order');
  got.Free;
  { through the go-between, from one step further }
  v := DefaultView(src, 'order_tags');
  v.FromTable := 'orders';
  v.FromKey := '8';
  v.FromPath := AddStep(nil, tags_, False);
  got := Walk(src, v, ['order_id', 'tag_id'], []);
  Check((got.Count = 1) and (got[0] = '8/3'), name + ': the go-between rows of one order');
  got.Free;

  FreeAndNil(truth);
  src.Free;
  Db.Free;
end;

{ a large related table with no index on the linking column: still one reading of it, not one for every line }
procedure Speed(const conn: TDbConn; const password, name: string);
const
  Big = 100000;
var
  db_: TDbSession;
  src: TSqlSource;
  view: TView;
  l, big_: TLink;
  t: QWord;
  got: string;
  rows: TRowset;
begin
  db_ := Session(conn);
  db_.Connect(conn, password, False);
  db_.Exec('create table bigs(id integer primary key)');
  db_.Exec('create table bits(id integer primary key, big_id integer, foreign key (big_id) references bigs(id))');
  db_.BeginWrite;
  if conn.Kind = skMysql then
  begin
    db_.Exec(Format('insert into bigs select seq from seq_1_to_%d', [Big div 10]));
    db_.Exec(Format('insert into bits select seq, 1 + seq %% %d from seq_1_to_%d', [Big div 10 - 1, Big]));
  end
  else
  begin
    db_.Exec(Format('insert into bigs with recursive n(i) as (select 1 union all select i + 1 from n where i < %d) select i from n', [Big div 10]));
    db_.Exec(Format('insert into bits with recursive n(i) as (select 1 union all select i + 1 from n where i < %d) select i, 1 + i %% %d from n', [Big, Big div 10 - 1]));
  end;
  db_.Commit;
  if conn.Kind = skPostgres then db_.Exec('analyze');
  src := TSqlSource.Create(name, conn, password);
  Settle(src);
  big_ := Default(TLink);
  for l in src.Links do
    if l.FromTable = 'bits' then big_ := l;
  view := DefaultView(src, 'bigs');
  Insert(PathRef(AddStep(nil, big_, False), '', suCount), view.Columns, Length(view.Columns));
  SetLength(view.Order, 1);
  view.Order[0].Ref := view.Columns[High(view.Columns)];
  view.Order[0].Desc := False;
  t := GetTickCount64;
  rows := src.Rows(view);
  got := At(src, rows, 0, view.Order[0].Ref);
  t := GetTickCount64 - t;
  { the last of the ten thousand has no bits: the fewest, and shown as 0 rather than nothing }
  Check((got = '0') and (t < 3000), Format('%s: sorted by a count of %d unindexed rows in %d ms (%s)', [name, Big, t, got]));
  rows.Free;
  src.Free;
  db_.Free;
end;

{ a shop without one declared foreign key: what names can give is suggested, and the false one is shown up }
procedure Suggested(const conn: TDbConn; const password, name: string);
var
  src: TSqlSource;
  links: TLinks;
  l: TLink;
  found_, tried, i: Integer;
  s, keys: string;
  one: TStringList;
begin
  src := TSqlSource.Create('open shop', conn, password);
  Settle(src);
  Check(src.Ready and (Length(src.Links) = 0), name + ': nothing is declared, and nothing is used by itself');
  links := SuggestLinks(src);
  keys := '';
  for l in links do keys := keys + LinkKey(l) + ' ';
  for s in TStringArray.Create('orders.customer_id>customers.id', 'order_lines.order_id>orders.id', 'customers.region_id>regions.id') do
    Check(Pos(s, keys) > 0, name + ': suggested ' + s);
  one := TStringList.Create;
  for l in links do
  begin
    src.CheckLink(l, 1000, found_, tried);
    Settle(src);
    src.CheckLink(l, 1000, found_, tried);
    one.Add(Format('%s %d/%d', [LinkKey(l), found_, tried]));
  end;
  found_ := 0;
  for i := 0 to one.Count - 1 do
    if Pos('returns.code>', one[i]) = 1 then
    begin
      s := Copy(one[i], Pos(' ', one[i]) + 1, 99);
      if StrToInt(Copy(s, 1, Pos('/', s) - 1)) * 2 < StrToInt(Copy(s, Pos('/', s) + 1, 99)) then Inc(found_);
    end;
  Check(found_ > 0, name + ': the false suggestion on returns.code does not fit its data: ' + one.CommaText);
  one.Free;
  src.Free;
end;

{ MariaDB: the same shop in a database of its own, in tables that cannot declare a foreign key }
procedure UndeclaredMy(const conn: TDbConn; const password, dir: string);
var
  script: TStringList;
  run_: TProcess;
  i: Integer;
  output: string;
  there: TDbConn;
  s: TDbSession;
begin
  s := Session(conn);
  s.Connect(conn, password, False);
  s.Exec('create database mkdata_open');
  s.Free;
  there := conn;
  there.Database := 'mkdata_open';
  if not RunCommand('python3', ['-I', 'tools/mkshop.py', '--sql', dir + 'my.sql', '--dialect', 'maria'], output) then
  begin
    Check(False, 'mariadb: the sample shop could be written');
    exit;
  end;
  script := TStringList.Create;
  script.LoadFromFile(dir + 'my.sql');
  for i := script.Count - 1 downto 0 do
    if Pos(' add foreign key ', script[i]) > 0 then script.Delete(i);
  script.Insert(0, 'set default_storage_engine = Aria;');
  script.SaveToFile(dir + 'my.sql');
  script.Free;
  run_ := TProcess.Create(nil);
  try
    run_.Executable := 'mariadb';
    run_.Parameters.AddStrings(['--no-defaults', '--skip-ssl', '--default-character-set=utf8mb4', '-h', there.Host,
      '-P', IntToStr(there.Port), '-u', there.User, there.Database, '-e', 'source ' + dir + 'my.sql']);
    for i := 1 to GetEnvironmentVariableCount do run_.Environment.Add(GetEnvironmentString(i));
    run_.Environment.Add('MYSQL_PWD=' + password);
    run_.Options := [poWaitOnExit];
    run_.Execute;
    Check(run_.ExitStatus = 0, 'mariadb: the shop without foreign keys is made');
  finally
    run_.Free;
  end;
  DeleteFile(dir + 'my.sql');
  Suggested(there, password, 'mariadb, Aria');
end;

{ the sample shop with every foreign key taken away: what names can give is suggested, and the false one is shown up }
procedure Undeclared(const dir: string);
var
  script, one: TStringList;
  conn: TDbConn;
  src: TSqlSource;
  links: TLinks;
  l: TLink;
  found_, tried, i, a, b: Integer;
  s, output, keys: string;
begin
  if not RunCommand('python3', ['-I', 'tools/mkshop.py', '--sql', dir + 'shop.sql'], output) then
  begin
    Check(False, 'the sample shop could be written');
    exit;
  end;
  script := TStringList.Create;
  script.LoadFromFile(dir + 'shop.sql');
  s := script.Text;
  { take out: references "table"("column") }
  repeat
    a := Pos(' references "', s);
    if a = 0 then break;
    b := Pos('")', Copy(s, a, 200));
    if b = 0 then break;
    Delete(s, a, b + 1);
  until False;
  script.Text := s;
  script.SaveToFile(dir + 'open.sql');
  Check((Pos(' references ', s) = 0) and RunCommand('sqlite3', [dir + 'open.sqlite', '.read ' + dir + 'open.sql'], output), 'the shop without foreign keys is made');
  script.Free;
  DeleteFile(dir + 'open.sql');
  conn := Default(TDbConn);
  conn.Kind := skSqlite;
  conn.Database := dir + 'open.sqlite';
  Suggested(conn, '', 'sqlite');
end;

var
  dir: string;
  conn: TDbConn;
  p: TStringArray;
begin
  dir := GetTempDir + 'mkdata-related-' + IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(dir);
  conn := Default(TDbConn);
  conn.Kind := skSqlite;
  conn.Database := dir + 'related.sqlite';
  FileClose(FileCreate(conn.Database));
  Run(conn, '', 'sqlite');
  Speed(conn, '', 'sqlite');
  Undeclared(dir);
  begin
    DeleteFile(dir + 'related.sqlite');
    DeleteFile(dir + 'open.sqlite');
    DeleteFile(dir + 'shop.sql');
    RemoveDir(dir);
  end;
  p := GetEnvironmentVariable('MKDATA_PGTEST').Split('|');
  if Length(p) = 5 then
  begin
    conn := Default(TDbConn);
    conn.Host := p[0];
    conn.Database := p[1];
    conn.User := p[2];
    conn.Port := StrToInt(p[4]);
    Run(conn, p[3], 'postgres');
    Speed(conn, p[3], 'postgres');
  end
  else WriteLn('PostgreSQL: skipped (MKDATA_PGTEST is not set)');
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
    Speed(conn, p[3], 'mariadb');
    dir := GetTempDir + 'mkdata-related-my-' + IntToStr(GetProcessID) + PathDelim;
    ForceDirectories(dir);
    UndeclaredMy(conn, p[3], dir);
    RemoveDir(dir);
  end
  else WriteLn('MariaDB: skipped (MKDATA_MYTEST is not set)');
  WriteLn('related: ', Passed, '/', Checks, ' checks passed');
  if Passed <> Checks then Halt(1);
end.
