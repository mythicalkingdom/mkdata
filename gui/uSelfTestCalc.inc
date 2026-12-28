{ Calculated columns.  Part of uSelfTest: the same formulas typed on the made-up shop and on the shop in a database
  must give the same values. }

var
  MadeUpCalc: string;

{ the first rows of a column, numbers written one way }
function Cells(c: Integer): string;
var
  i: Integer;
  v: TDbValue;
  x: Double;
  fs: TFormatSettings;
begin
  Result := '';
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  for i := 0 to Min(5, M.State.Rows.Count) - 1 do
  begin
    v := M.State.Rows.Value(i, c);
    if v.State = dsNull then Result := Result + 'NULL|'
    else if TryStrToFloat(v.Text, x, fs) then Result := Result + FormatFloat('0.####', x, fs) + '|'
    else Result := Result + v.Text + '|';
  end;
end;

{ the lines of an order, from the order }
function LinesPath: TLinkPath;
var
  l: TLink;
begin
  Result := nil;
  for l in M.State.Source.Links do
    if (l.FromTable = 'order_lines') and (l.ToTable = 'orders') then Result := AddStep(nil, l, False);
end;

procedure Calculating;
var
  c, i, total: Integer;
  said: string;
  fs: TFormatSettings;

  procedure Open;
  begin
    Drop(cmPanel);
    Click(M.ShownPage, '+ Calculated');
    Settle;
  end;

  procedure Enter(const formula: string);
  begin
    TypeIn(M.ValueField, formula);
    Settle;
  end;

begin
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  OpenShopTable('orders');
  Settle;
  Check('the way to a calculated column is on the window', ItemOf(M.LinesPage, 'Columns ' + IntToStr(Length(M.State.View.Columns)) + ' ▾') >= 0);
  Open;
  Check('a box for the formula, one for its name', InWindow(M.ValueField) and InWindow(M.TitleField));
  Check('what to type is shown', Has(M.PanePage, 'upper(name)') and (ItemOf(M.PanePage, 'count(order_lines)') >= 0)
    and (ItemOf(M.PanePage, 'customer.name') >= 0));
  Click(M.PanePage, 'upper(');
  Click(M.PanePage, 'customer.name');
  M.ValueField.SelText := ')';
  Application.ProcessMessages;
  Check('clicks write the formula', M.ValueField.Text = 'upper(customer.name)');
  Check('and it is judged as it stands', Has(M.PanePage, 'it gives a text'));
  Enter(M.ValueField.Text);
  c := Column('upper(customer.name)');
  Check('the column is there, last', (c >= 0) and (c = High(M.State.View.Columns)) and (M.State.Pane = pnNone));
  Check('with the names in capitals', M.State.Rows.Value(0, c).Text =
    UpperCase(M.State.Rows.ValueOf(0, M.State.View.Columns[Column('customer › name')]).Text));
  Check('a cell of it is not for typing into', not M.State.Rows.Loading);
  said := Cells(c);

  { help while typing: the parameters of the function one is in, and names known from elsewhere }
  Open;
  M.ValueField.Text := 'substr(customer.name, ';
  M.ValueField.SelStart := Length(M.ValueField.Text);
  M.State.CalcCursor := Length(M.ValueField.Text);
  M.ShowAll;
  Check('the parameters of the function being typed', Has(M.PanePage, 'substr(text, start[, length])'));
  M.ValueField.Text := 'strle';
  M.State.CalcCursor := 5;
  M.ShowAll;
  Check('a name from another language finds the function', Has(M.PanePage, 'length(text)'));
  Click(M.PanePage, 'length(text)');
  Check('and a click puts the name here in its place', M.ValueField.Text = 'length(');
  Enter('dateadd(ordered, 1)');
  Check('a name that is not taken says which to use', Has(M.PanePage, 'did you mean add_days(date, days)'));

  { the list of all of them }
  M.ValueField.Text := '';
  Application.ProcessMessages;
  Click(M.PanePage, 'All functions… (F4)');
  Check('the list of functions opens', (M.Funcs <> nil) and M.Funcs.Visible);
  if (M.Funcs <> nil) and M.Funcs.Visible then
  begin
    Check('with their parameters, by sort', Has(M.Funcs.Page, 'split_part(text, separator, n)') and Has(M.Funcs.Page, 'JSON')
      and Has(M.Funcs.Page, 'over linked records'));
    M.Funcs.Search.Text := 'indexof';
    Application.ProcessMessages;
    Check('searched by a name from elsewhere', Has(M.Funcs.Page, 'position(text, find)') and not Has(M.Funcs.Page, 'upper(text)'));
    M.Funcs.Search.Text := 'capitals';
    Application.ProcessMessages;
    Check('or by what it does', Has(M.Funcs.Page, 'upper(text)'));
    Click(M.Funcs.Page, 'upper(text)');
    Check('a click puts it into the formula', not M.Funcs.Visible and (M.ValueField.Text = 'upper('));
  end;
  Enter('if(paid, ''done'', ''open'') || '' '' || text(year(ordered))');
  c := High(M.State.View.Columns);
  Check('a choice and a part of a date', (M.State.Pane = pnNone) and (Copy(M.State.Rows.Value(0, c).Text, 1, 5) = 'done '));
  said := said + Cells(c);

  { what cannot be read says why, and nothing changes }
  Open;
  Enter('total - nothing');
  Check('a wrong name is said', (M.State.Pane = pnCalc) and Has(M.PanePage, 'There is no column called nothing'));
  Enter('customer.name + 1');
  Check('a sum of a text is said', Has(M.PanePage, 'to join texts use ||'));
  Enter('order_lines.price');
  Check('several records want a summary', Has(M.PanePage, 'use sum, avg, min, max or count'));

  M.TitleField.Text := 'unsold';
  Application.ProcessMessages;
  Enter('total - coalesce(sum(order_lines.price), 0)');
  c := Column('unsold');
  Check('one over the lines of each order, under its name', c >= 0);
  if c < 0 then exit;
  said := said + Cells(c);
  total := Column('total');
  { a database is asked for it: wait }
  M.State.Rows.ValueOf(0, PathRef(LinesPath, 'price', suSum));
  Settle;
  if not ShopDb then Check('it is the one less the other', Abs(StrToFloatDef(M.State.Rows.Value(0, c).Text, 1e9, fs) -
    (StrToFloatDef(M.State.Rows.Value(0, total).Text, 0, fs) -
     StrToFloatDef(M.State.Rows.ValueOf(0, PathRef(LinesPath, 'price', suSum)).Text, 0, fs)))
    < 0.005);
  if ShopDb then Check('the statement shows the sum being worked out', Pos('coalesce(', M.State.Source.SqlText(M.State.View)) > 0);

  { it sorts and filters like any other }
  M.State.CycleSort(M.State.View.Columns[c]);
  M.State.CycleSort(M.State.View.Columns[c]);
  M.ShowAll;
  Settle;
  Check('sorted by it, the largest first', StrToFloatDef(M.State.Rows.Value(0, c).Text, 0, fs) >=
    StrToFloatDef(M.State.Rows.Value(1, c).Text, 0, fs));
  said := said + Cells(c);
  Drop(cmAddFilter);
  Click(M.PanePage, 'unsold');
  Settle;
  Click(M.PanePage, 'more than (>)');
  Settle;
  Enter('100');
  M.State.Rows.Value(M.State.Rows.Count - 1, c);         { the last page, asked for and waited for }
  Settle;
  Check('and filtered by it', (M.State.Rows.Count > 0) and (M.State.Rows.Count < M.State.Rows.TotalCount)
    and (StrToFloatDef(M.State.Rows.Value(M.State.Rows.Count - 1, c).Text, 0, fs) > 100));
  said := said + IntToStr(M.State.Rows.Count) + '|' + Cells(c);

  { the record shows it, the groups total it }
  Click(M.ToolsPage, 'Record');
  Settle;
  Check('the record shows what is calculated', Has(M.RecordPage, 'unsold') and Has(M.RecordPage, 'calculated'));
  Click(M.ToolsPage, 'Group');
  Click(M.GroupPage, 'paid');
  Settle;
  Click(M.GroupPage, '+ total');
  Click(M.GroupPage, 'unsold', 'total (SUM) of which column?');
  Settle;
  Check('a total of it for each group', Has(M.GroupPage, 'total of unsold'));
  Click(M.ToolsPage, 'Table');
  Settle;

  { its chip opens it to be changed, and what was done with it goes on }
  M.State.Pane := pnNone;
  M.ShowAll;
  Settle;
  Drop(cmPanel);
  i := ItemOf(M.ShownPage, 'unsold');
  Check('it is listed among the columns shown', i >= 0);
  if i >= 0 then
  begin
    M.ShownPage.ClickWords(i);
    Application.ProcessMessages;
    Wait;
    Check('the formula is there to change', (M.State.Pane = pnCalc) and (M.TitleField.Text = 'unsold') and
      (Pos('sum(order_lines.price)', M.ValueField.Text) > 0));
    Enter('total * 2');
    c := Column('unsold');
    Check('changed in its place, still sorted by it', (c >= 0) and (Length(M.State.View.Order) = 1) and
      (M.State.View.Order[0].Ref.Formula = 'total * 2') and (Length(M.State.View.Filter) = 0));
    said := said + Cells(c);
  end;

  if not ShopDb then MadeUpCalc := said
  else
  begin
    Check('the database works out what the made-up shop does', said = MadeUpCalc);
    if said <> MadeUpCalc then WriteLn(said, #10'--- made up:'#10, MadeUpCalc);
  end;
  Fresh;
end;
