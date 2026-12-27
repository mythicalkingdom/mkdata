{ "Group by".  Part of uSelfTest: the same clicks on the made-up shop and on the shop in a database, and what they
  give must be the same. }

var
  MadeUpGroups: string;       { what the made-up shop said, to hold the databases to }

{ the lines as they stand, as text }
function GroupsNow: string;
var
  lines: TGroupLines;
  more, pending: Boolean;
  why, s: string;
  l: TGroupLine;
  v: TDbValue;
begin
  lines := M.State.Source.Groups(M.State.View, GroupsShown, more, pending, why);
  s := why;
  for l in lines do
  begin
    for v in l.Keys do
      if v.State = dsNull then s := s + 'NULL|' else s := s + v.Text + '|';
    s := s + IntToStr(l.Count);
    for v in l.Totals do
      if v.State = dsNull then s := s + '|NULL' else s := s + '|' + v.Text;
    s := s + #10;
  end;
  Result := s;
end;

procedure Grouped;
var
  all, i, n: Integer;
  said, now, sql, month: string;
  part: Integer;
  more, pending: Boolean;
  why: string;
  lines: TGroupLines;

  { click a button of the grouped view and wait for the lines }
  procedure Press(const text: string);
  begin
    Click(M.GroupPage, text);
    Settle;
  end;

  { how many lines the database itself gives for a statement }
  function RowsOf(const statement: string): Integer;
  var
    db: TDbSession;
    cols: TDbResultColumns;
    text: string;
  begin
    if ShopSaved.Conn.Kind = skMysql then db := TMySession.Create else db := TPgSession.Create;
    try
      db.Connect(ShopSaved.Conn, ShopPassword, True);
      text := Trim(statement);
      Delete(text, Length(text), 1);
      Result := db.Run(text, nil, nil, cols);
    finally
      db.Free;
    end;
  end;

  { the statement shown gives a line for each group }
  procedure Shown(const what: string);
  begin
    if not ShopDb then exit;
    sql := M.State.Source.GroupSqlText(M.State.View);
    lines := M.State.Source.Groups(M.State.View, GroupsShown, more, pending, why);
    Check(what + ': the statement shown is the grouped one, and gives those lines',
      (Pos('group by', sql) > 0) and (RowsOf(sql) = Length(lines)) and Has(M.SqlPage, 'count(*)'));
  end;

begin
  OpenShopTable('orders');
  Settle;
  all := M.State.Rows.Count;
  Click(M.ToolsPage, 'Group');
  Check('the grouped view asks for a column', M.GroupPage.Visible and not M.Grid.Visible and Has(M.GroupPage, 'Choose a column'));
  Press('paid');
  said := GroupsNow;
  Check('two groups, yes and no', Has(M.GroupPage, '2 groups') and Has(M.GroupPage, 'yes') and Has(M.GroupPage, 'no') and Has(M.GroupPage, 'rows'));
  lines := M.State.Source.Groups(M.State.View, GroupsShown, more, pending, why);
  Check('which hold every row', (Length(lines) = 2) and (lines[0].Count + lines[1].Count = all));
  Shown('one column');

  Press('+ total');
  Check('which column to add up is asked', Has(M.GroupPage, 'total (SUM) of which column?'));
  Click(M.GroupPage, 'total', 'total (SUM) of which column?');
  Settle;
  Press('+ largest');
  Click(M.GroupPage, 'ordered', 'largest (MAX) of which column?');
  Settle;
  Check('a total and a largest beside the counts', (Length(M.State.View.Totals) = 2) and Has(M.GroupPage, 'total of total') and Has(M.GroupPage, 'largest of ordered'));
  said := said + GroupsNow;
  Snap('grouped');
  Shown('with totals');

  Press('customer › name');
  Check('a related column groups too', Length(M.State.View.Group) = 2);
  Press('paid');                                  { its × }
  Press('rows');
  Check('the most rows first', (M.State.View.GroupSort = 2) and M.State.View.GroupDesc and Has(M.GroupPage, 'rows ↓'));
  lines := M.State.Source.Groups(M.State.View, GroupsShown, more, pending, why);
  Check('in that order', (Length(lines) > 2) and (lines[0].Count >= lines[1].Count) and (lines[1].Count >= lines[High(lines)].Count));
  said := said + GroupsNow;
  Shown('a related column');

  { a click on a line: its rows }
  n := lines[0].Count;
  for i := 0 to M.GroupPage.Count - 1 do
    if (M.GroupPage.Items[i].Cmd = cmGroupRow) and (M.GroupPage.Items[i].N = 0) then
    begin
      M.GroupPage.ClickItem(i);
      break;
    end;
  Application.ProcessMessages;
  Settle;
  Check('the rows of the line, in the table', (M.State.Face = faTable) and M.Grid.Visible and (M.State.Rows.Count = n));
  Click(M.ToolsPage, '‹ Back');
  Settle;
  Check('and back to the groups', (M.State.Face = faGroup) and (Length(M.State.View.Filter) = 0) and M.GroupPage.Visible);

  { a date is taken by month to begin with; a click on a month shows that month }
  Press('customer › name');                       { its × }
  Press('ordered');
  Check('a date is grouped by month', (M.State.View.GroupParts[0] = dpMonth) and Has(M.GroupPage, 'ordered by month') and Has(M.GroupPage, 'ordered by'));
  said := said + GroupsNow;
  Snap('by-month');
  Shown('by month');
  lines := M.State.Source.Groups(M.State.View, GroupsShown, more, pending, why);
  n := 0;
  for i := 0 to High(lines) do Inc(n, lines[i].Count);
  Check('months hold every row', (why = '') and (n = all) and (Length(lines[0].Keys[0].Text) = 7));
  Press('year');
  said := said + GroupsNow;
  Shown('by year');
  Press('month');
  lines := M.State.Source.Groups(M.State.View, GroupsShown, more, pending, why);
  for part := 0 to 1 do
  begin
    n := lines[part].Count;
    month := lines[part].Keys[0].Text;
    for i := 0 to M.GroupPage.Count - 1 do
      if (M.GroupPage.Items[i].Cmd = cmGroupRow) and (M.GroupPage.Items[i].N = part) then
      begin
        M.GroupPage.ClickItem(i);
        break;
      end;
    Application.ProcessMessages;
    Settle;
    Check('the rows of ' + month + ', said as that', (M.State.Rows.Count = n) and Has(M.LinesPage, 'ordered in ' + month));
    Click(M.ToolsPage, '‹ Back');
    Settle;
  end;
  Press('ordered by month');                      { its × }
  Press('customer › name');

  { a filter narrows the groups }
  Click(M.LinesPage, '+ Filter');
  Click(M.PanePage, 'paid');
  Settle;
  for i := 0 to M.PanePage.Count - 1 do
    if Pos('yes  ', M.PanePage.Items[i].Text) = 1 then
    begin
      Click(M.PanePage, M.PanePage.Items[i].Text);
      break;
    end;
  Click(M.PanePage, 'Close');
  Settle;
  said := said + GroupsNow;
  lines := M.State.Source.Groups(M.State.View, GroupsShown, more, pending, why);
  now := '';
  n := 0;
  for i := 0 to High(lines) do Inc(n, lines[i].Count);
  Check('the filter is applied before grouping', (n = M.State.Rows.Count) and (n < all));
  Shown('filtered');

  if not ShopDb then MadeUpGroups := said
  else
  begin
    Check('the database groups as the made-up shop does', said = MadeUpGroups);
    if said <> MadeUpGroups then WriteLn(Copy(said, 1, 400), #10'--- made up:'#10, Copy(MadeUpGroups, 1, 400));
  end;
  Fresh;
end;
