{ Tabs: more than one table, or database, at a time.  Part of uSelfTest, on the made-up shop and an SQLite file. }

{ the place on the tab bar of tab i; -1 it is not there }
function TabItem(i: Integer): Integer;
var
  k: Integer;
begin
  for k := 0 to M.TabBar.Count - 1 do
    if (M.TabBar.Items[k].Kind = ikChip) and (M.TabBar.Items[k].N = i) then exit(k);
  Result := -1;
end;

procedure GoTab(i: Integer);
var
  k: Integer;
begin
  k := TabItem(i);
  Check('tab ' + IntToStr(i + 1) + ' is there to click, in view', (k >= 0) and M.TabBar.InView(k));
  if k < 0 then exit;
  M.TabBar.ClickWords(k);
  Application.ProcessMessages;
  Wait;
end;

procedure ShutTab(i: Integer);
begin
  if TabItem(i) < 0 then exit;
  M.TabBar.ClickItem(TabItem(i));
  Application.ProcessMessages;
end;

{ the sample shop in a server's database: another tab has a connection of its own, made with the password that was
  given, and what is saved in one is read again in the other }
procedure TabbedServer(const kind: string);
var
  was: string;
begin
  OpenShopTable('customers');
  M.OpenAgain(M.TabIndex, 'customers');
  Settle;
  Check(kind + ': the table again in a tab of its own, the password not asked for', (M.TabCount = 2) and (M.TabIndex = 1)
    and M.State.HasTable and (M.State.View.Table = 'customers') and (M.State.Source <> nil));
  if M.TabCount <> 2 then exit;
  Check(kind + ': changes allowed there too', M.State.Source.WhyNotWritable('customers') = '');
  was := M.State.Rows.Value(0, Column('phone')).Text;
  M.Grid.Model.SetCellText(1, Column('phone'), '555 other');
  GoTab(0);
  Settle;
  Check(kind + ': saved on leaving, and read again in the other tab', (M.TabIndex = 0) and (M.State.Rows.Value(0, Column('phone')).Text = '555 other'));
  M.Grid.Model.SetCellText(1, Column('phone'), was);
  GoTab(1);
  Settle;
  Check(kind + ': and back again', M.State.Rows.Value(0, Column('phone')).Text = was);
  ShutTab(1);
  Settle;
  Check(kind + ': one tab again', (M.TabCount = 1) and M.State.HasTable);
end;

procedure Tabbed;
var
  i, c: Integer;
  fileName, dir, title, first: string;
  conn: TDbConn;
  db: TDbSession;
  listed: TDbSaved;
begin
  Where := 'tabs';
  Fresh;
  M.CloseDatabase;
  Check('one tab, on the start screen: no tab bar', (M.TabCount = 1) and not M.TabBar.Visible);
  Click(M.StartPage, 'Open the sample shop');
  Check('with a database open, a new tab is one visible click away', M.TabBar.Visible and (ItemOf(M.TabBar, '+ New tab') >= 0));
  Check('the tabs stand beside the menu', (M.TabBar.Top = M.Menu_.Top) and (M.TabBar.Left >= M.Menu_.Width));
  Click(M.SidePage, 'orders');
  Click(M.LinesPage, '+ Sort');
  Click(M.PanePage, 'total');
  first := M.State.View.Table;
  Check('a sorted table in the first tab', (first = 'orders') and (Length(M.State.View.Order) = 1));
  title := M.TabName(0);
  Check('the tab says the table and the database', (Pos('orders', title) = 1) and (Pos('·', title) > 0));

  Click(M.TabBar, '+ New tab');
  Check('a new tab, on the start screen', (M.TabCount = 2) and (M.TabIndex = 1) and (M.State.Source = nil) and M.StartPage.Visible);
  Check('which offers the database of the other tab again', Has(M.StartPage, 'OPEN IN ANOTHER TAB') and (ItemOf(M.StartPage, 'Look at Sample shop here too') >= 0));
  Click(M.StartPage, 'Look at Sample shop here too');
  Check('the same database, no table chosen yet', (M.State.Source <> nil) and (M.TabCount = 2) and not M.State.HasTable);
  Click(M.SidePage, 'customers');
  Check('another table in the second tab', M.State.View.Table = 'customers');
  Snap('tabs');

  GoTab(0);
  Check('the first tab is as it was left', (M.TabIndex = 0) and (M.State.View.Table = 'orders') and (Length(M.State.View.Order) = 1) and M.Grid.Visible);
  GoTab(1);
  Check('and so is the second', (M.State.View.Table = 'customers') and (Length(M.State.View.Order) = 0));

  { an unsaved change is saved when its tab is left }
  M.State.Row := 0;
  M.State.Col := Column('phone');
  M.ShowAll;
  M.Grid.Model.SetCellText(1, Column('phone'), '555 tab');
  Check('a change not yet saved', M.State.Edit <> nil);
  GoTab(0);
  Check('leaving the tab saves it', M.TabIndex = 0);
  GoTab(1);
  Check('and it is there on coming back', (M.State.Edit = nil) and (M.State.Rows.Value(0, Column('phone')).Text = '555 tab'));

  { a right click on a table }
  i := ItemOf(M.SidePage, 'products');
  M.SidePage.ScrollTo(i);
  M.SidePage.RightClick(i);
  Application.ProcessMessages;
  Check('a right click on a table offers a new tab', M.Context.Visible and (M.Context.Count = 2) and (M.Context.Caption(1) = 'Open in a new tab'));
  M.Context.HandleKey(VK_DOWN);
  M.Context.HandleKey(VK_DOWN);
  M.Context.HandleKey(VK_RETURN);
  Application.ProcessMessages;
  Check('the table opens in a third tab', (M.TabCount = 3) and (M.TabIndex = 2) and M.State.HasTable and (M.State.View.Table = 'products') and not M.Context.Visible);
  GoTab(1);
  Check('the tab it came from is unchanged', M.State.View.Table = 'customers');

  Menu(VK_NEXT, [ssCtrl]);
  Check('Ctrl+PageDown: the next tab', M.TabIndex = 2);
  Menu(VK_PRIOR, [ssCtrl]);
  Check('Ctrl+PageUp: the one before', M.TabIndex = 1);
  Menu(VK_W, [ssCtrl]);
  Check('Ctrl+W closes the tab', (M.TabCount = 2) and (M.State.HasTable));
  ShutTab(0);
  Check('the × of a tab not shown closes that one', (M.TabCount = 1) and (M.State.View.Table = 'products'));

  { an SQLite file beside the shop: another database, with its own connection }
  dir := GetTempDir + 'mkdata-tabs-' + IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(dir);
  fileName := dir + 'two.sqlite';
  FileClose(FileCreate(fileName));
  conn := Default(TDbConn);
  conn.Kind := skSqlite;
  conn.Database := fileName;
  db := TLiteSession.Create;
  try
    db.Connect(conn, '', False);
    db.Exec('create table authors(id integer primary key, name text)');
    db.Exec('insert into authors values (1, ''A'')');
  finally
    db.Free;
  end;
  Menu(VK_T, [ssCtrl]);
  M.OpenFile(fileName);
  Settle;
  Click(M.SidePage, 'authors');
  Settle;
  Check('a file in a second tab', (M.TabCount = 2) and (M.State.View.Table = 'authors') and (Pos('two.sqlite', M.TabName(1)) > 0));
  GoTab(0);
  Check('the shop beside it', M.State.View.Table = 'products');
  GoTab(1);
  Settle;
  Check('and the file again', (M.State.View.Table = 'authors') and (M.State.Rows.Count = 1));
  M.OpenAgain(1, 'authors');
  Settle;
  Check('the file''s table in a tab of its own', (M.TabCount = 3) and M.State.HasTable and (M.State.View.Table = 'authors'));
  Snap('tabs-three');

  { dragging a tab }
  title := M.TabName(0) + '|' + M.TabName(1) + '|' + M.TabName(2);
  first := M.TabName(2);
  M.TabBar.DragItem(TabItem(2), TabItem(0), False);
  Application.ProcessMessages;
  Check('the tab shown, dragged to the front, is still shown', (M.TabName(0) = first) and (M.TabIndex = 0) and (M.State.View.Table = 'authors'));
  GoTab(1);
  Check('the others moved along', M.State.View.Table = 'products');
  M.TabBar.DragItem(TabItem(0), TabItem(2), True);
  Application.ProcessMessages;
  Check('a tab not shown, dragged to the end: the one shown stays', (M.TabIndex = 0) and (M.State.View.Table = 'products') and (M.TabName(2) = first));
  M.TabBar.DragItem(TabItem(2), TabItem(0), False);
  Application.ProcessMessages;
  GoTab(1);
  GoTab(2);
  M.TabBar.DragItem(TabItem(0), TabItem(2), True);
  Application.ProcessMessages;
  Check('and the tabs can be put back as they were', (M.TabName(0) + '|' + M.TabName(1) + '|' + M.TabName(2) = title) and (M.TabIndex = 1));
  Snap('tabs-moved');

  { many tabs: all of them stay in view }
  for c := 1 to 5 do M.NewTab;
  Application.ProcessMessages;
  for i := 0 to M.TabCount - 1 do Check('eight tabs, each in view', (TabItem(i) >= 0) and M.TabBar.InView(TabItem(i)));
  Check('and the new one still to be had', M.TabBar.InView(ItemOf(M.TabBar, '+ New tab')));
  while M.TabCount > 1 do ShutTab(M.TabCount - 1);
  ShutTab(0);
  Check('closing the only tab closes its database', (M.TabCount = 1) and (M.State.Source = nil) and not M.TabBar.Visible);
  { a database of the list, clicked on the start screen: what is opened is what the list says }
  listed := Default(TDbSaved);
  listed.Name := 'Saved file';
  listed.Conn := conn;
  PutConnection(M.ConnectionsFile, '', listed);
  M.ShowAll;
  Click(M.StartPage, 'Saved file');
  Settle;
  Check('a database of the list opens', (M.State.Source <> nil) and (M.State.Source.Title = 'Saved file'));
  if M.State.Source <> nil then
  begin
    Click(M.SidePage, 'authors');
    Settle;
    Check('with its own tables', M.State.HasTable and (M.State.Rows.Count = 1));
  end;
  M.CloseDatabase;
  DropConnection(M.ConnectionsFile, 'Saved file');
  DeleteFile(fileName);
  RemoveDir(dir);
end;
