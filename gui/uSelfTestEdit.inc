{ M8: changing data through the keyboard and the buttons (included in uSelfTest.pas) }

{ someone else, on a connection of their own }
function OtherSession: TDbSession;
begin
  if ShopSaved.Conn.Kind = skPostgres then Result := TPgSession.Create else Result := TMySession.Create;
  Result.Connect(ShopSaved.Conn, ShopPassword, False);
end;

{ until a save has been answered }
procedure Answered;
var
  until_: QWord;
begin
  if not ShopDb then exit;
  until_ := GetTickCount64 + 30000;
  repeat
    Settle;
  until (M.State.Source = nil) or not M.State.Source.Writing or (GetTickCount64 > until_);
  Settle;
end;

procedure Key_(k: Word; shift: TShiftState = []);
var
  key: Word;
begin
  key := k;
  if M.Grid.Editing then M.Grid.Editor.OnKeyDown(M.Grid.Editor, key, shift)
  else TGridPeek(M.Grid).KeyDown(key, shift);
  Application.ProcessMessages;
  Inc(Steps);
  Answered;
end;

procedure Menu(k: Word; shift: TShiftState);
begin
  Press(k, shift);
  Inc(Steps);
  Answered;
end;

procedure Put_(p: TPage; const text: string; const after: string = '');
begin
  Click(p, text, after);
  Answered;
end;

procedure Goto_(r, c: Integer);
begin
  M.Grid.SelectCell(r + 1, c);
  M.Grid.ShowCell(r + 1, c);
  Application.ProcessMessages;
  if M.Grid.CanFocus then M.Grid.SetFocus;
  Answered;
end;

{ F2, the text, and the key that ends it }
procedure TypeCell(r, c: Integer; const text: string; ending: Word = VK_RETURN);
begin
  Goto_(r, c);
  Key_(VK_F2);
  Check('F2 opens the cell', M.Grid.Editing);
  if not M.Grid.Editing then exit;
  M.Grid.Editor.Text := text;
  Key_(ending);
end;

{ the value as read, whatever is shown over it }
function Stored(r, c: Integer): string;
var
  v: uDataSource.TDbValue;
begin
  Arrive(r);
  v := M.State.Rows.Value(r, c);
  if v.State = uDataSource.dsNull then Result := 'NULL' else Result := v.Text;
end;

function Said(const part: string): Boolean;
begin
  Result := Pos(part, M.State.Why) > 0;
end;

{ the value of a column in the record shown, clicked }
procedure ClickValue(column: Integer);
var
  i: Integer;
begin
  for i := 0 to M.RecordPage.Count - 1 do
    if (M.RecordPage.Items[i].Cmd = cmEditField) and (M.RecordPage.Items[i].N = column) then
    begin
      M.RecordPage.ScrollTo(i);
      Check('the value to click is in view', M.RecordPage.InView(i));
      M.RecordPage.ClickItem(i);
      Application.ProcessMessages;
      Inc(Steps);
      Answered;
      exit;
    end;
  Check('there is a value of column ' + IntToStr(column) + ' to click', False);
end;

type
  TIds = class
    List: string;
    procedure Row(const row: TDbRow; var stop: Boolean);
  end;

procedure TIds.Row(const row: TDbRow; var stop: Boolean);
begin
  List := List + row[0].Text + ' ';
end;

{ every other connection to this database, of this user }
procedure KillOthers(db: TDbSession);
var
  ids: TIds;
  cols: TDbResultColumns;
  id: string;
begin
  ids := TIds.Create;
  try
    db.Run('select id from information_schema.processlist where db = database() and id <> connection_id()', nil, @ids.Row, cols);
    for id in Trim(ids.List).Split(' ') do
    try
      db.Exec('kill ' + id);
    except
    end;
  finally
    ids.Free;
  end;
end;

procedure Editing;
var
  ch: TUTF8Char;
  cName, cPhone, cRegion, cNotes, n, r, i: Integer;
  was, was2, key, long_, sz, other_: string;
  other: TDbSession;

  procedure Meddle(const table, key_, column, value: string);
  begin
    if ShopDb then other.Exec('update ' + table + ' set ' + column + ' = ''' + value + ''' where id = ' + key_)
    else TMemSource(M.State.Source).Meddle(table, key_, column, value);
  end;

  function Col_(const name: string): Integer;
  begin
    Result := M.State.Source.ColumnIndex(M.State.View.Table, name);
  end;

begin
  other := nil;
  { each run of these writes values of its own, so that writing them is a change }
  sz := ' ' + IntToStr(M.ClientWidth);
  if ShopDb then other := OtherSession;
  try
    OpenShopTable('customers');
    cName := Column('name');
    cPhone := Column('phone');
    cRegion := Column('region_id');
    cNotes := Col_('notes');

    if ShopDb then
    begin
      PutSetting(LinkStore + '.write', '0');
      OpenShopTable('customers');
      Check('a database is looked at only, to begin with', Pos('set to look only', M.Status.LeftText) > 0);
      Goto_(0, cPhone);
      Key_(VK_F2);
      Check('nothing can be typed then, and why is said', not M.Grid.Editing and Said('look only'));
      Put_(M.ToolsPage, 'Allow changes…');
      Check('it asks first', Has(M.PanePage, 'Allow changes to'));
      WholeAndWorded('asking to allow changes');
      Put_(M.PanePage, 'Allow changes');
    end;
    Check('changes allowed, and how they are saved', Pos('Changes allowed · saved when you leave the row', M.Status.LeftText) > 0);
    Check('the tools for changing are there', (M.ToolsPage.Find('New record') >= 0) and (M.ToolsPage.Find('Delete record') >= 0));
    WholeAndWorded('a table that can be changed');

    { a cell, saved by leaving the row }
    was := Stored(0, cPhone);
    TypeCell(0, cPhone, '555 0199' + sz);
    Check('saved on leaving the row', (M.State.Edit = nil) and (Stored(0, cPhone) = '555 0199' + sz) and Said('Saved'));
    Check('and Enter has moved down', M.State.Row = 1);

    { typing without F2; the same row: not saved yet }
    was2 := Stored(2, cPhone);
    Goto_(2, cPhone);
    ch := '5';
    TGridPeek(M.Grid).UTF8KeyPress(ch);
    Check('typing opens the cell', M.Grid.Editing);
    if M.Grid.Editing then
    begin
      M.Grid.Editor.Text := '999' + sz;
      Key_(VK_TAB);
    end;
    Check('not saved while on the row, and said so', (M.State.Edit <> nil) and (Pos('Not saved yet', M.Status.LeftText) > 0)
      and (M.ToolsPage.Find('Save record') >= 0) and (Stored(2, cPhone) = was2));
    Check('the typed value is shown, marked', M.Grid.Model.CellText(3, cPhone) = EditMark + '999' + sz);
    WholeAndWorded('an unsaved change');
    Snap('editing');
    Menu(VK_S, [ssCtrl]);
    Check('Ctrl+S saves', (M.State.Edit = nil) and (Stored(2, cPhone) = '999' + sz));
    Menu(VK_Z, [ssCtrl]);
    Check('Ctrl+Z takes it back', Stored(2, cPhone) = was2);
    Menu(VK_Y, [ssCtrl]);
    Check('Ctrl+Y does it again', Stored(2, cPhone) = '999' + sz);
    Put_(M.ToolsPage, 'Undo');
    Check('the Undo tool too', Stored(2, cPhone) = was2);

    { Esc gives up }
    TypeCell(3, cPhone, '123', VK_TAB);
    Menu(VK_ESCAPE, []);
    Check('Esc gives the change up', (M.State.Edit = nil) and (M.Grid.Model.CellText(4, cPhone) <> EditMark + '123'));

    { what is no value stays in the editor }
    Goto_(0, Column('since'));
    Key_(VK_F2);
    if M.Grid.Editing then
    begin
      M.Grid.Editor.Text := 'soon';
      Key_(VK_RETURN);
      Check('a word is no date: still typing, and told', M.Grid.Editing and (M.State.Why <> ''));
      Key_(VK_ESCAPE);
    end;
    Goto_(0, cName);
    Menu(VK_0, [ssCtrl]);
    Check('a name cannot be NULL', Said('cannot be left empty') and (M.State.Edit = nil));
    Goto_(3, cPhone);
    Menu(VK_0, [ssCtrl]);
    Menu(VK_S, [ssCtrl]);
    Check('Ctrl+0 writes NULL', Stored(3, cPhone) = 'NULL');

    { a foreign key is chosen, not typed }
    Goto_(1, cRegion);
    Key_(VK_F2);
    Check('the records to choose from', (M.State.Pane = pnField) and (M.PanePage.Find('3  west') >= 0));
    WholeAndWorded('choosing a relative');
    Snap('choose');
    if Stored(1, cRegion) = '3' then other_ := '4' else other_ := '3';
    if other_ = '3' then Put_(M.PanePage, '3  west') else Put_(M.PanePage, '4  east');
    Check('chosen, and marked as not saved', (M.State.Pane = pnNone) and (M.Grid.Model.CellText(2, cRegion) <> '') and (M.State.Edit <> nil));
    Menu(VK_S, [ssCtrl]);
    Check('and saved', Stored(1, cRegion) = other_);

    { a long text, from the record }
    Goto_(0, cName);
    Put_(M.ToolsPage, 'Record');
    long_ := 'first line' + sz + LineEnding + StringOfChar('x', 150);
    ClickValue(cNotes);
    if not M.LongField.Visible then Put_(M.PanePage, 'Several lines…');
    Check('a box of several lines when asked for', M.LongField.Visible);
    M.LongField.Lines.Text := long_;
    Put_(M.PanePage, 'OK');
    Menu(VK_S, [ssCtrl]);
    Check('a long text in its box', (M.State.Edit = nil) and (M.State.Why <> ''));
    ClickValue(cNotes);
    Check('a long text gets a box of several lines', M.LongField.Visible);
    WholeAndWorded('a long text');
    Snap('long');
    Put_(M.PanePage, 'Cancel');
    Put_(M.ToolsPage, 'Table');

    { a new record }
    n := M.State.Rows.Count;
    Put_(M.ToolsPage, 'New record');
    Check('a form for a new record', (M.State.Face = faRecord) and Has(M.RecordPage, 'NEW RECORD') and Has(M.RecordPage, 'needs a value'));
    Put_(M.ToolsPage, 'Save record');
    Check('refused without what it needs, and the form kept', (M.State.Edit <> nil) and M.State.Edit.IsNew and Said('cannot be left empty'));
    { not every database numbers its records by itself }
    if not M.State.Source.Info('customers').Columns[0].AutoNumber then
    begin
      ClickValue(0);
      TypeIn(M.ValueField, IntToStr(9000 + M.ClientWidth));
    end;
    ClickValue(cName);
    TypeIn(M.ValueField, 'Zed & Co');
    ClickValue(cRegion);
    Put_(M.PanePage, '2  south');
    WholeAndWorded('a new record');
    Snap('new');
    Put_(M.ToolsPage, 'Save record');
    Check('added, and gone to', (M.State.Edit = nil) and (M.State.Rows.Count = n + 1) and (Stored(M.State.Row, cName) = 'Zed & Co'));

    { deleting it: asked first, and Enter does not say yes }
    Put_(M.ToolsPage, 'Delete record');
    Check('it names what goes', (M.State.Pane = pnDelete) and Has(M.PanePage, 'Zed & Co'));
    Check('nothing points at a new one', Has(M.PanePage, 'No other records point here.'));
    WholeAndWorded('asking to delete');
    Menu(VK_RETURN, []);
    Check('Enter does not delete', M.State.Rows.Count = n + 1);
    Put_(M.PanePage, 'Delete it');
    Check('deleted', (M.State.Rows.Count = n) and Said('Deleted'));
    Put_(M.ToolsPage, 'Undo');
    Check('and back again', M.State.Rows.Count = n + 1);
    Put_(M.ToolsPage, 'Redo');
    Check('and gone again', M.State.Rows.Count = n);
    Put_(M.ToolsPage, 'Table');

    { one that is pointed at stays }
    Goto_(0, cName);
    Menu(VK_DELETE, [ssCtrl]);
    Check('it says how many point here, and what that means', Has(M.PanePage, 'records of orders') and
      Has(M.PanePage, 'will not delete it'));
    WholeAndWorded('asking to delete one that is pointed at');
    Snap('delete');
    Put_(M.PanePage, 'Delete it');
    Check('a customer with orders is not deleted', (M.State.Rows.Count = n) and (M.State.Why <> ''));

    { someone else changes the same record }
    Goto_(5, cPhone);
    key := M.State.Rows.RowKey(5);
    TypeCell(5, cPhone, '111' + sz, VK_TAB);
    Meddle('customers', key, 'phone', '000' + sz);
    Menu(VK_S, [ssCtrl]);
    Check('both versions are shown', (M.State.Pane = pnConflict) and Has(M.PanePage, '000' + sz) and Has(M.PanePage, '111' + sz)
      and Has(M.PanePage, 'theirs'));
    Check('and the change is kept', M.State.Edit <> nil);
    WholeAndWorded('someone else has changed it');
    Snap('conflict');
    Put_(M.PanePage, 'Back to editing');
    Check('back to it', (M.State.Pane = pnNone) and (M.State.Edit <> nil));
    Menu(VK_S, [ssCtrl]);
    Put_(M.PanePage, 'Save mine anyway');
    Check('mine saved over theirs, when said', (M.State.Edit = nil) and (Stored(5, cPhone) = '111' + sz));
    Goto_(5, cPhone);
    TypeCell(5, cPhone, '222' + sz, VK_TAB);
    Meddle('customers', key, 'phone', '333' + sz);
    Menu(VK_S, [ssCtrl]);
    Put_(M.PanePage, 'Take theirs');
    Check('or theirs taken', (M.State.Edit = nil) and (Stored(5, cPhone) = '333' + sz));

    { a failed save keeps the change and the cursor }
    OpenShopTable('regions');
    i := Column('name');
    was := Stored(0, i);
    was2 := Stored(1, i);
    TypeCell(1, i, was);
    Check('a name twice is refused', (M.State.Edit <> nil) and (Stored(1, i) = was2) and Said('kept'));
    Check('the cursor is on it', (M.State.Row = 1) and (M.State.Col = i));
    if ShopDb then
    begin
      Put_(M.ValuePage, 'Details');
      Check('the server''s own words when asked for', M.State.Why = M.State.Detail);
    end;
    Menu(VK_ESCAPE, []);
    Check('Esc gives it up', M.State.Edit = nil);

    { a value of another table is changed there }
    OpenShopTable('orders');
    r := Column('customer › name');
    Goto_(0, r);
    Key_(VK_F2);
    Check('a related value is not typed into', not M.Grid.Editing and Said('open it there'));

    { looking only again }
    OpenShopTable('customers');
    Put_(M.ToolsPage, 'Look only');
    Goto_(0, cPhone);
    Key_(VK_F2);
    Check('look only: nothing can be typed', not M.Grid.Editing and (Pos('READ-ONLY', M.Status.LeftText) > 0));
    Put_(M.ToolsPage, 'Allow changes…');
    Put_(M.PanePage, 'Allow changes');

    { the line goes while a change waits }
    if ShopDb then
    begin
      cPhone := Column('phone');
      Goto_(6, cPhone);
      TypeCell(6, cPhone, '777' + sz, VK_TAB);
      if ShopSaved.Conn.Kind = skPostgres then
        other.Exec('select pg_terminate_backend(pid) from pg_stat_activity where datname = current_database() and pid <> pg_backend_pid()')
      else
        KillOthers(other);
      for i := 1 to 20 do
      begin
        Sleep(50);
        Application.ProcessMessages;
      end;
      Check('the change is still there when the line has gone', (M.State.Edit <> nil) and (M.Grid.Model.CellText(7, cPhone) = EditMark + '777' + sz));
      Menu(VK_S, [ssCtrl]);
      for i := 1 to 100 do
      begin
        if M.State.Edit = nil then break;
        Sleep(100);
        Answered;
        if (M.State.Edit <> nil) and not M.State.Source.Writing and (i mod 10 = 0) then Menu(VK_S, [ssCtrl]);
      end;
      Check('and saved once the line is back', (M.State.Edit = nil) and (Stored(6, cPhone) = '777' + sz));
    end;
  finally
    other.Free;
  end;
  Fresh;
end;
