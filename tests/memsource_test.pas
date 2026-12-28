program memsource_test;
{$mode objfpc}{$H+}
{ The source in memory, views and suggested links, without a window. }
uses
  {$IFDEF UNIX}cwstring,{$ENDIF}      { capitals beyond ASCII, as the window has them }
  SysUtils, uDataSource, uMemSource, uViews;

{$I calccases.inc}

var
  src: TMemSource;
  fails, total: Integer;

procedure Check(const name: string; ok: Boolean);
begin
  Inc(total);
  if not ok then
  begin
    Inc(fails);
    WriteLn('FAIL: ', name);
  end;
end;

function Link(const ft, fc: string): TLink;
var
  l: TLink;
begin
  for l in src.Links do
    if (l.FromTable = ft) and (l.FromCols[0] = fc) then exit(l);
  for l in SuggestLinks(src) do
    if (l.FromTable = ft) and (l.FromCols[0] = fc) then exit(l);
  raise Exception.Create('no link ' + ft + '.' + fc);
end;

{ every column that can be added to the view of a table: the lines and their number must stay }
procedure SameLines;
var
  table: string;
  v: TView;
  before, after: TRowset;
  l: TLink;
  bad, tried: Integer;

  procedure Add(const ref: TColRef);
  var
    w: TView;
    i: Integer;
  begin
    w := CopyView(v);
    ToggleColumn(src, w, ref);
    after := src.Rows(w);
    Inc(tried);
    if after.Count <> before.Count then Inc(bad)
    else
      for i := 0 to before.Count - 1 do
        if after.RowKey(i) <> before.RowKey(i) then
        begin
          Inc(bad);
          break;
        end;
    if after.Count > 0 then after.ValueOf(0, ref);
    after.Free;
  end;

  procedure Offer(const l: TLink; forward: Boolean);
  var
    path: TLinkPath;
    c: TDbColumn;
    t: string;
  begin
    path := AddStep(nil, l, forward);
    t := PathTable(src, table, path);
    if PathIsOne(src, path) then
      for c in src.Info(t).Columns do Add(PathRef(path, c.Name))
    else
    begin
      Add(PathRef(path, '', suCount));
      for c in src.Info(t).Columns do
        if c.Kind in [dkInteger, dkDecimal] then Add(PathRef(path, c.Name, suSum));
    end;
  end;

begin
  bad := 0;
  tried := 0;
  for table in src.Tables do
  begin
    v := DefaultView(src, table);
    before := src.Rows(v);
    for l in src.Links do
    begin
      if l.FromTable = table then Offer(l, True);
      if l.ToTable = table then Offer(l, False);
    end;
    before.Free;
  end;
  Check('no added column changes the lines', (bad = 0) and (tried > 50));
end;

procedure Totals;
var
  v: TView;
  rows, lines: TRowset;
  sum, lc: TColRef;
  i, j, n: Integer;
  total2: Double;
  fs: TFormatSettings;
begin
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  v := DefaultView(src, 'orders');
  sum := PathRef(AddStep(nil, Link('order_lines', 'order_id'), False), 'quantity', suSum);
  lc := PathRef(sum.Path, '', suCount);
  rows := src.Rows(v);
  lines := src.Rows(DefaultView(src, 'order_lines'));
  for i := 0 to 9 do
  begin
    total2 := 0;
    n := 0;
    for j := 0 to lines.Count - 1 do
      if lines.ValueOf(j, ColRef('order_id')).Text = rows.RowKey(i) then
      begin
        total2 := total2 + StrToFloat(lines.ValueOf(j, ColRef('quantity')).Text, fs);
        Inc(n);
      end;
    Check('total of order ' + rows.RowKey(i), rows.ValueOf(i, sum).Text = IntToStr(Round(total2)));
    Check('count of order ' + rows.RowKey(i), rows.ValueOf(i, lc).Text = IntToStr(n));
  end;
  rows.Free;
  lines.Free;
end;

procedure Filters;
var
  v: TView;
  r: TRowset;
  f: TFilterItem;
  i, unpaid, all: Integer;
  ok, more: Boolean;
  values: TValueCounts;
  n: Integer;
begin
  v := DefaultView(src, 'orders');
  r := src.Rows(v);
  all := r.Count;
  values := r.Values(ColRef('paid'), 50, more);
  r.Free;
  n := 0;
  for i := 0 to High(values) do n := n + values[i].Count;
  Check('the values of a column add up', (n = all) and (Length(values) = 2) and not more);

  f := Default(TFilterItem);
  f.Ref := ColRef('paid');
  f.Op := foIs;
  f.Values := [DbValue('0')];
  v.Filter := [f];
  SetLength(v.Order, 1);
  v.Order[0].Ref := ColRef('ordered');
  v.Order[0].Desc := True;
  r := src.Rows(v);
  unpaid := r.Count;
  ok := (unpaid > 0) and (unpaid < all) and (r.TotalCount = all);
  for i := 0 to r.Count - 1 do
    ok := ok and (r.ValueOf(i, ColRef('paid')).Text = '0')
      and ((i = 0) or (r.ValueOf(i, ColRef('ordered')).Text <= r.ValueOf(i - 1, ColRef('ordered')).Text));
  Check('filtered and sorted', ok);
  r.Free;
  v.Filter[0].Op := foIsNot;
  r := src.Rows(v);
  Check('is and is not make the whole', r.Count + unpaid = all);
  r.Free;
end;

procedure Suggestions;
var
  s: TLinks;
  l: TLink;
  found, tried: Integer;

  function Has(const ft, fc, tt: string): Boolean;
  var
    x: TLink;
  begin
    for x in s do
      if (x.FromTable = ft) and (x.FromCols[0] = fc) and (x.ToTable = tt) then exit(True);
    Result := False;
  end;

begin
  s := SuggestLinks(src);
  Check('payments.order_no', Has('payments', 'order_no', 'orders'));
  Check('products.supplier_code', Has('products', 'supplier_code', 'suppliers'));
  Check('returns.code', Has('returns', 'code', 'suppliers'));
  Check('nothing else', Length(s) = 3);
  for l in s do
  begin
    src.CheckLink(l, 1000, found, tried);
    if l.FromTable = 'returns' then Check('returns.code does not fit the data', found * 2 < tried)
    else if l.FromTable = 'payments' then Check('two payments point at no order', (tried - found >= 2) and (found > tried * 0.9))
    else Check('every supplier code is known', (found = tried) and (tried > 0));
  end;
end;

procedure Views;
var
  v: TView;
begin
  v := DefaultView(src, 'orders');
  Check('a table opens with three names from its relatives', Length(v.Columns) = 8 + 3);
  Check('the name stands beside its key', ColTitle(src, v.Columns[3]) = 'customer › name');
  Check('two links to one table', ColTitle(src, v.Columns[7]) = 'billing_address › street');
  ToggleColumn(src, v, PathRef(v.Columns[3].Path, 'phone'));
  Check('a related column goes beside the others from there', ColTitle(src, v.Columns[4]) = 'customer › phone');
end;

{ every function of a formula, worked out here }
procedure Calculations;
var
  i: Integer;
  v: TView;
  r: TRowset;
  x: TDbValue;
  ok: Boolean;
  a, b: Double;
  fs: TFormatSettings;
begin
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  for i := 0 to High(CalcCases) do
  begin
    v := DefaultView(src, 'orders');
    Insert(CalcRef('calc', CalcCases[i][0]), v.Columns, Length(v.Columns));
    r := src.Rows(v);
    x := r.Value(0, High(v.Columns));
    if CalcCases[i][1] = '-' then ok := x.State = dsNull
    else if x.State = dsNull then ok := False
    else if CalcCases[i][2] = 'n' then
      ok := TryStrToFloat(x.Text, a, fs) and TryStrToFloat(CalcCases[i][1], b, fs) and (Abs(a - b) < 1E-6)
    else ok := x.Text = CalcCases[i][1];
    if x.State = dsNull then x.Text := '-';
    Check(CalcCases[i][0] + ' gives [' + x.Text + ']', ok);
    r.Free;
  end;
end;

begin
  src := TMemSource.Create;
  Check('the tables', src.HasTable('orders') and src.HasTable('log') and src.HasTable('stock_value'));
  Check('rows', (src.Info('customers').RowCount = 160) and (src.Info('orders').RowCount = 700));
  Views;
  SameLines;
  Totals;
  Filters;
  Suggestions;
  Calculations;
  src.Free;
  WriteLn('memsource: ', total - fails, '/', total, ' checks passed');
  if fails > 0 then Halt(1);
end.
