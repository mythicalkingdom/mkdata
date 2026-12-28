unit uSelfTest;
{$mode objfpc}{$H+}
{ mkdata --selftest [--shot file.png]: works the real controls and checks what they do (headless: xvfb-run).
  The tasks A and the visibility rules V are those of DESIGN section 2.  Before every click the thing to click must be
  in view and carry its words; only the lists of tables, columns and links may be scrolled.
  With --shot, pictures of the window are written beside file.png. }

interface

uses
  uDataMain;

{ the number of checks that failed }
function RunSelfTest(f: TDataMain; const shot: string): Integer;

implementation

uses
  Classes, SysUtils, Types, Forms, Controls, Graphics, StdCtrls, LCLType, uTheme, uSaved, uGrid, Process, ExtCtrls, Math, uPage, uSqlSource, uDbTypes, uDbSession, uDbPg, uDbLite, uDbMy, uDbConnList, uConnDlg,
  uDataSource, uViews, uState, uScreens, uRowModel, uVersion, uMemSource, uEdit;

type
  TGridPeek = class(TFlatGrid);      { to press the mouse on a cell as a user would }

var
  Fails, Total, Steps: Integer;
  M: TDataMain;
  Where, ShotBase: string;
  ShopDb: Boolean;                     { the shop is a database's, not the made-up one }
  ShopSaved: TDbSaved;
  ShopPassword: string;

procedure Check(const name: string; ok: Boolean);
begin
  Inc(Total);
  if not ok then
  begin
    Inc(Fails);
    WriteLn('FAIL: ', name, '   [', Where, ']');
    if (Pos('editing', Where) > 0) and (M.State.Source <> nil) then
    begin
      Write('  why="', M.State.Why, '" detail="', M.State.Detail, '" face=', Ord(M.State.Face), ' pane=', Ord(M.State.Pane));
      if M.State.Edit <> nil then Write(' edit of ', M.State.Edit.Table, ' new=', M.State.Edit.IsNew, ' changes=', Length(M.State.Edit.Changes));
      if M.State.HasTable then Write(' table=', M.State.View.Table, ' rows=', M.State.Rows.Count, ' row=', M.State.Row, ' col=', M.State.Col);
      WriteLn;
    end;
  end;
end;

procedure Snap(const name: string);
var
  b: TBitmap;
  p: TPicture;
begin
  if ShotBase = '' then exit;
  M.Invalidate;
  Application.ProcessMessages;
  b := TBitmap.Create;
  p := TPicture.Create;
  try
    b.SetSize(M.ClientWidth, M.ClientHeight);
    b.Canvas.CopyRect(Rect(0, 0, b.Width, b.Height), M.Canvas, Rect(0, 0, b.Width, b.Height));
    p.Assign(b);
    p.SaveToFile(ShotBase + '-' + name + '.png');
  finally
    p.Free;
    b.Free;
  end;
end;

{ the start screen, with nothing remembered }
procedure Settle; forward;
procedure Wait; forward;
function LinkStore: string; forward;

procedure Fresh;
begin
  PutSetting('sample.links.used', '');
  PutSetting('sample.links.refused', '');
  if ShopDb then
  begin
    PutSetting(LinkStore + '.links.used', '');
    PutSetting(LinkStore + '.links.refused', '');
  end;
  M.State.CloseSource;
  M.State.Expanded.Clear;
  M.State.Shut.Clear;
  M.State.AllColumns.Clear;
  M.State.Refused.Clear;
  M.State.SqlTall := False;
  M.State.LinesAll := False;
  M.PanelFind.Text := '';
  M.ShowAll;
  Wait;
  Application.ProcessMessages;
  Steps := 0;
end;

function ItemOf(p: TPage; const text: string; const after: string = ''): Integer;
var
  from: Integer;
begin
  from := 0;
  if after <> '' then
  begin
    from := p.Find(after);
    if from < 0 then exit(-1);
  end;
  Result := p.Find(text, from);
end;

{ nothing runs past the right edge of a list that only scrolls up and down }
procedure WholeAcross(p: TPage);
var
  i: Integer;
  ok: Boolean;
begin
  ok := True;
  for i := 0 to p.Count - 1 do
    if p.Items[i].R.Right > p.Width then
    begin
      ok := False;
      WriteLn('  past the edge: "', p.Items[i].Text, '"');
    end;
  Check('V1 nothing runs past the edge', ok);
end;

function CellPoint(r, c: Integer; out rc: TRect): Boolean;
begin
  Result := M.Grid.Visible and M.Grid.CellRect(r, c, rc) and (rc.Right <= M.Grid.Width) and (rc.Bottom <= M.Grid.Height);
  Check('the cell to click is in view', Result);
end;

{ a drop-down of the query lines, opened by its button; left as it is when it is open already }
procedure Drop(cmd: Integer);
var
  i: Integer;
begin
  if (cmd = cmPanel) and M.State.PanelOpen then exit;
  if (cmd = cmAddFilter) and (M.State.Pane = pnPickColumn) then exit;
  if (cmd = cmAddSort) and (M.State.Pane = pnPickSort) then exit;
  i := 0;
  while (i < M.LinesPage.Count) and not ((M.LinesPage.Items[i].Cmd = cmd) and (M.LinesPage.Items[i].Kind = ikButton)) do Inc(i);
  Check('the button of the drop-down is there', M.LinesPage.Visible and (i < M.LinesPage.Count));
  if i >= M.LinesPage.Count then exit;
  Check('the button of the drop-down is in view', M.LinesPage.InView(i));
  M.LinesPage.ClickItem(i);
  Application.ProcessMessages;
  Inc(Steps);
  Wait;
end;

{ what is in effect, in the words the drop-downs and the tips use }
function FilterSaid(const part: string): Boolean;
var
  i: Integer;
  all: string;
begin
  all := '';
  for i := 0 to High(M.State.View.Filter) do all := all + FilterText(M.State.Source, M.State.View.Table, M.State.View.Filter[i]) + #10;
  if M.State.View.AnyText <> '' then all := all + 'find "' + M.State.View.AnyText + '"';
  Result := Pos(part, all) > 0;
end;

function SortSaid(const part: string): Boolean;
var
  i: Integer;
  all: string;
begin
  all := '';
  for i := 0 to High(M.State.View.Order) do all := all + SortWords(M.State, i) + ' ';
  Result := Pos(part, all) > 0;
end;

{ a right click on a cell, and the entry so many down in its menu }
procedure CellChoice(r, c, down: Integer);
var
  rc: TRect;
  key: Word;
  i: Integer;
begin
  if not CellPoint(r, c, rc) then exit;
  TGridPeek(M.Grid).MouseDown(mbRight, [ssRight], rc.Left + S_(14), (rc.Top + rc.Bottom) div 2);
  Application.ProcessMessages;
  Inc(Steps);
  Check('a right click on a cell offers what can be done with it', M.Context.Visible);
  for i := 1 to down do
  begin
    key := VK_DOWN;
    M.Context.HandleKey(key);
  end;
  key := VK_RETURN;
  M.Context.HandleKey(key);
  Application.ProcessMessages;
  Inc(Steps);
  Wait;
end;

{ V1, V2: in view, with words.  lists: the thing is in a long list, where scrolling to it is allowed }
function Click(p: TPage; const text: string; const after: string = ''): Boolean;
var
  i: Integer;
  lists: Boolean;
begin
  i := -1;
  if p.Visible then i := ItemOf(p, text, after);
  Result := i >= 0;
  Check('there is "' + text + '" to click', Result);
  if not Result then exit;
  lists := (p = M.SidePage) or (p = M.PanelPage) or (p = M.ShownPage) or (p = M.DefPage) or (p = M.RecordPage);
  if lists then p.ScrollTo(i);
  Check('"' + text + '" is in view', p.InView(i) and (p.Left >= 0) and (p.Left + p.Width <= M.ClientWidth)
    and (p.Top + p.Height <= M.ClientHeight));
  p.ClickItem(i);
  Application.ProcessMessages;
  Inc(Steps);
  Wait;
end;


procedure PressGrid(x, y: Integer);
begin
  TGridPeek(M.Grid).MouseDown(mbLeft, [ssLeft], x, y);
  TGridPeek(M.Grid).MouseUp(mbLeft, [], x, y);
  Application.ProcessMessages;
  Inc(Steps);
end;

{ atMark: on the › at the right edge; else in the middle of the text }
procedure ClickCell(r, c: Integer; atMark: Boolean = False);
var
  rc: TRect;
begin
  if not CellPoint(r, c, rc) then exit;
  if atMark then PressGrid(rc.Right - S_(8), (rc.Top + rc.Bottom) div 2)
  else PressGrid(rc.Left + S_(14), (rc.Top + rc.Bottom) div 2);
  Wait;
end;

{ where a field really is on the window: below the menu, above the status strip }
function InWindow(e: TEdit): Boolean;
var
  p: TPoint;
begin
  p := M.ScreenToClient(e.ClientToScreen(Point(0, 0)));
  Result := e.Visible and e.Parent.Visible and (p.x >= 0) and (p.x + e.Width <= M.ClientWidth)
    and (p.y >= M.Menu_.Height) and (p.y + e.Height <= M.Status.Top);
end;

procedure TypeIn(e: TEdit; const text: string);
var
  key: Word;
begin
  Check('the field to type in is in view', InWindow(e));
  e.Text := text;
  key := VK_RETURN;
  e.OnKeyDown(e, key, []);
  Application.ProcessMessages;
  Inc(Steps);
  Wait;
end;

function Column(const title: string): Integer;
var
  c: Integer;
begin
  for c := 0 to High(M.State.View.Columns) do
    if ColTitle(M.State.Source, M.State.View.Columns[c]) = title then exit(c);
  Result := -1;
end;

{ is it said?  A sentence may be broken over lines }
function Has(p: TPage; const part: string): Boolean;
var
  all: string;
begin
  all := StringReplace(p.AllText, #10, ' ', [rfReplaceAll]);
  while Pos('  ', all) > 0 do all := StringReplace(all, '  ', ' ', [rfReplaceAll]);
  Result := p.Visible and (Pos(part, all) > 0);
end;

{ the same tasks are run on the made-up data and on the sample shop loaded into a real database }
procedure OpenShopTable(const table: string);
begin
  Fresh;
  if ShopDb then
  begin
    M.StartOpen(ShopSaved, ShopPassword);
    Settle;
    Inc(Steps);                              { the click on its name }
  end
  else Click(M.StartPage, 'Open the sample shop');
  Click(M.SidePage, table);
end;

{ a real database answers later }
procedure Wait;
begin
  if ShopDb then Settle;
end;

{ where the open shop keeps its choices about links }
function LinkStore: string;
begin
  if ShopDb and (ShopSaved.Conn.Kind = skMysql) then
    Result := 'my ' + ShopSaved.Conn.Host + ' ' + IntToStr(ShopSaved.Conn.Port) + ' ' + ShopSaved.Conn.Database
  else if ShopDb then Result := 'pg ' + ShopSaved.Conn.Host + ' ' + IntToStr(ShopSaved.Conn.Port) + ' ' + ShopSaved.Conn.Database
  else Result := 'sample';
end;

{ on a database a row is fetched when it is wanted }
procedure Arrive(row: Integer);
var
  until_: QWord;
begin
  until_ := GetTickCount64 + 10000;
  while ShopDb and (M.State.Rows.ValueOf(row, M.State.View.Columns[0]).State = dsPending) and (GetTickCount64 < until_) do
  begin
    Application.ProcessMessages;
    Sleep(2);
  end;
end;

function Keys: string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to M.State.Rows.Count - 1 do
  begin
    Arrive(i);
    Result := Result + M.State.Rows.RowKey(i) + ' ';
  end;
end;

procedure WholeAndWorded(const what: string); forward;

function Keys3: string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(M.State.View.Order) do Result := Result + ' ' + ColTitle(M.State.Source, M.State.View.Order[i].Ref);
  Result := Trim(Result);
end;

procedure Drag(const what, onto: string; after: Boolean);
var
  i, k: Integer;
begin
  Drop(cmAddSort);
  i := M.ShownPage.Find(what);
  k := M.ShownPage.Find(onto);
  Check('there is "' + what + '" to drag onto "' + onto + '"', (i >= 0) and (k >= 0));
  if (i < 0) or (k < 0) then exit;
  M.ShownPage.DragItem(i, k, after);
  Application.ProcessMessages;
  Wait;
end;

procedure Tasks;
var
  c, r, i, n: Integer;
  cust, lines: string;
begin
  { A1: the rows of a table, in 2 }
  OpenShopTable('orders');
  Check('A1 in 2 steps', Steps <= 2);
  Check('A1 the rows are there', M.Grid.Visible and (M.State.Rows.Count = 700) and (Pos('Row 1 of 700 in orders', M.Status.LeftText) > 0));
  Check('V3 one button each for columns, filter and sort, none of them in use', Has(M.LinesPage, 'Columns 11 ▾')
    and Has(M.LinesPage, 'Filter ▾') and Has(M.LinesPage, 'Sort ▾'));
  Check('V3 whether it can be changed, and why not', (Pos('READ-ONLY · this connection is set to look only', M.Status.LeftText) > 0) = ShopDb);
  Check('no line under the rows while there is nothing to say', not M.ValuePage.Visible);
  Check('the find field and the table filter field are on the window', InWindow(M.FindField) and (M.FindField.Parent.Top < M.LinesPage.Top + M.LinesPage.Height));
  Snap('table');

  { A3: only rows with the value one is looking at, in 2 }
  Steps := 0;
  c := Column('customer_id');
  ClickCell(1, c);
  cust := M.State.Rows.Value(0, c).Text;
  Check('the tip says what the value is', (Pos('customer_id', M.HintOf(0, c)) = 1) and (Pos(cust, M.HintOf(0, c)) > 0)
    and (Pos('customers.id', M.HintOf(0, c)) > 0));
  Steps := 0;
  CellChoice(1, c, 1);                        { "Only rows with …" is the first }
  Check('A3 in 2 steps', Steps <= 2);
  Check('A3 filtered', (M.State.Rows.Count < 700) and (M.State.Rows.Count > 0) and FilterSaid('customer_id = ' + cust)
    and Has(M.LinesPage, 'Filter (1) ▾'));
  for r := 0 to M.State.Rows.Count - 1 do
  begin
    Arrive(r);
    if M.State.Rows.Value(r, c).Text <> cust then
    begin
      Check('A3 every row has it', False);
      break;
    end;
  end;

  { A10: take it away with its ×, in 1 }
  Steps := 0;
  Drop(cmAddFilter);
  Click(M.ShownPage, 'customer_id = ' + cust);
  Check('A10 in 2 steps, and the drop-down stays', (Steps <= 2) and (M.State.Pane = pnPickColumn));
  Check('A10 the filter is gone', M.State.Rows.Count = 700);

  { a title sorts: upwards, downwards, the usual order; the × of the sort line too }
  c := Column('ordered');
  ClickCell(0, c);
  Check('sorted upwards', (Length(M.State.View.Order) = 1) and not M.State.View.Order[0].Desc and SortSaid('ordered, oldest first'));
  Check('a sort in use lights its button', Has(M.LinesPage, 'Sort (1) ▾'));
  ClickCell(0, c);
  Check('sorted downwards', (Length(M.State.View.Order) = 1) and M.State.View.Order[0].Desc and SortSaid('ordered, newest first'));
  M.State.Pane := pnNone;
  M.ShowAll;
  Wait;
  Drop(cmAddSort);
  Click(M.ShownPage, 'ordered, newest first');
  Check('A10 the sort is gone', Length(M.State.View.Order) = 0);

  { the sort from its drop-down, which stays for more; a click on a key's words turns it round }
  M.State.Pane := pnNone;
  M.ShowAll;
  Wait;
  Steps := 0;
  Drop(cmAddSort);
  Click(M.PanePage, 'paid');
  Check('the rows follow the column picked', (Length(M.State.View.Order) = 1) and SortSaid('paid, smallest first'));
  i := ItemOf(M.ShownPage, 'paid, smallest first');
  Check('the key stands at the head of the drop-down', i >= 0);
  if i >= 0 then M.ShownPage.ClickWords(i);
  Application.ProcessMessages;
  Wait;
  Inc(Steps);
  Check('sorted in 3 steps', (Steps <= 3) and M.State.View.Order[0].Desc);
  Click(M.PanePage, 'ordered');
  Check('a second column sorts within the first', (Length(M.State.View.Order) = 2) and SortSaid('then ordered, oldest first')
    and (M.State.Rows.ValueOf(0, ColRef('paid')).Text = '1')
    and (M.State.Rows.ValueOf(0, ColRef('ordered')).Text <= M.State.Rows.ValueOf(1, ColRef('ordered')).Text));
  Click(M.ShownPage, 'then ordered, oldest first');
  Click(M.ShownPage, 'paid, largest first');
  Check('each is taken away with its ×', Length(M.State.View.Order) = 0);
  Click(M.PanelHead, '×');

  { the same built by clicking titles: each adds, turns, then leaves the others }
  ClickCell(0, Column('paid'));
  Check('one column: no number, no Clear sort', (TitleText(M.State, Column('paid')) = 'paid ↑') and (ItemOf(M.ShownPage, 'Clear sort') < 0));
  ClickCell(0, Column('ordered'));
  Check('a second title adds to the sort', (Length(M.State.View.Order) = 2) and SortSaid('then ordered, oldest first'));
  Check('the titles are numbered', (TitleText(M.State, Column('paid')) = 'paid ↑1') and (TitleText(M.State, Column('ordered')) = 'ordered ↑2'));
  ClickCell(0, Column('paid'));
  Check('again turns it, in its place', (Length(M.State.View.Order) = 2) and M.State.View.Order[0].Desc and not M.State.View.Order[1].Desc);
  Snap('sorted');
  Check('a numbered title has its room', M.Grid.Model.ColWidth(Column('paid')) >= 7 * 8 + 34);
  ClickCell(0, Column('paid'));
  Check('a third time takes out that one only', (Length(M.State.View.Order) = 1) and SortSaid('ordered, oldest first'));
  ClickCell(0, Column('total'));
  { the order of precedence is changed by dragging on the Sort line }
  ClickCell(0, Column('paid'));
  Check('three to start with', Keys3 = 'ordered total paid');
  Drag('then paid, smallest first', 'ordered, oldest first', False);
  Check('dragged to the front', (Keys3 = 'paid ordered total') and SortSaid('paid, smallest first then ordered, oldest first'));
  Drag('paid, smallest first', 'then total, smallest first', True);
  Check('dragged to the end', Keys3 = 'ordered total paid');
  Drag('ordered, oldest first', 'then total, smallest first', True);
  Check('dragged one place on', Keys3 = 'total ordered paid');
  Drag('then ordered, oldest first', 'then ordered, oldest first', True);
  Check('let go where it was: nothing moves, nothing turns', (Keys3 = 'total ordered paid') and not M.State.View.Order[1].Desc);
  Click(M.ToolsPage, '‹ Back');
  Check('Back undoes a drag', Keys3 = 'ordered total paid');
  WholeAndWorded('three sorts');
  Snap('dragged');
  Drop(cmAddSort);
  Click(M.ShownPage, 'Clear sort');
  Check('Clear sort takes all away', (Length(M.State.View.Order) = 0) and Has(M.LinesPage, 'Sort ▾'));
  Click(M.ToolsPage, '‹ Back');
  Check('and Back brings them again', Length(M.State.View.Order) = 3);
  Drop(cmAddSort);
  Click(M.ShownPage, 'Clear sort');
  Click(M.PanelHead, '×');
  Drop(cmAddFilter);
  Check('the filter drop-down asks for a column', Has(M.PanePage, 'Filter by which column?'));
  Click(M.PanelHead, '×');
  Check('the SQL takes one line', (M.SqlPage.Height <= S_(28)) and (M.SqlPage.ContentHeight <= M.SqlPage.Height));

  { the ▾ of a column: its menu under the lines }
  Steps := 0;
  c := Column('paid');
  if M.Grid.Visible then
  begin
    ClickCell(0, c);       { sorts; take it away again }
    Drop(cmAddSort);
    Click(M.ShownPage, ColTitle(M.State.Source, M.State.View.Columns[c]) + ', smallest first');
    Click(M.PanelHead, '×');
  end;
  Drop(cmAddFilter);
  Click(M.PanePage, 'paid');
  i := ItemOf(M.PanePage, 'is one of');
  Check('a short list of values is offered to tick', (i >= 0) and (M.PanePage.AllText <> ''));
  for i := 0 to M.PanePage.Count - 1 do
    if Pos('no  ', M.PanePage.Items[i].Text) = 1 then
    begin
      Click(M.PanePage, M.PanePage.Items[i].Text);
      break;
    end;
  Check('the rows follow the tick', (M.State.Rows.Count < 700) and FilterSaid('paid = no'));
  Snap('filter');
  Click(M.PanelHead, '×');
  c := Column('total');
  M.State.Pane := pnPickColumn;
  M.ShowAll;
  Wait;
  Click(M.PanePage, 'total');
  Click(M.PanePage, 'more than (>)');
  Check('the field for a value is on the window', InWindow(M.ValueField));
  Snap('typed');
  TypeIn(M.ValueField, 'abc');
  Check('a wrong value is said so', Has(M.PanePage, '"abc" is not a number'));
  TypeIn(M.ValueField, '100');
  Check('the typed filter holds', FilterSaid('total > 100'));
  Click(M.PanelHead, '×');

  { A4: rows that contain a text, in 2 }
  OpenShopTable('orders');
  Steps := 1;                                  { the click into the field }
  TypeIn(M.FindField, 'birch ltd');
  Check('A4 in 2 steps', Steps <= 2);
  Check('A4 found', (M.State.Rows.Count > 0) and (M.State.Rows.Count < 700) and FilterSaid('find "birch ltd"'));

  { A5: the customer's phone beside the orders, in 3 }
  OpenShopTable('orders');
  lines := Keys;
  Steps := 0;
  Drop(cmPanel);
  Check('the panel shows the relative with this row as the example', Has(M.PanelPage, 'ONE for each row') and Has(M.PanelPage, 'many-to-one')
    and Has(M.PanelPage, 'order 4313 → ') and Has(M.PanelPage, 'foreign key orders.customer_id → customers.id'));
  Check('the panel''s find field is on the window', InWindow(M.PanelFind) and (M.PanelFind.Parent.Left >= M.ShownPage.Left));
  WholeAcross(M.PanelPage);
  Snap('panel');
  Click(M.PanelPage, '+ phone', '▾ customers');
  Check('A5 in 3 steps', Steps <= 3);
  Check('A5 the column is there', Column('customer › phone') >= 0);
  Check('A5 the lines are the same', Keys = lines);

  { A8: three tables away, in 5 }
  OpenShopTable('orders');
  Steps := 0;
  Drop(cmPanel);
  Click(M.PanelPage, '▸ regions, through customers.region_id');
  Click(M.PanelPage, '▸ employees, as manager');
  Click(M.PanelPage, '+ name', '▾ employees, as manager');
  Check('A8 in 5 steps', Steps <= 5);
  Check('A8 the region''s manager is there', Column('customer › region › manager › name') >= 0);
  Check('A8 the lines are the same', M.State.Rows.Count = 700);

  { A6: the number of orders beside the customers, in 3; A7: to those orders and back, 1 and 1 }
  OpenShopTable('customers');
  lines := Keys;
  Steps := 0;
  Drop(cmPanel);
  Click(M.PanelPage, '+ how many (COUNT)', '▾ orders');
  Check('A6 in 3 steps', Steps <= 3);
  c := Column('orders: how many');
  Check('A6 the number is there, the lines the same', (c >= 0) and (Keys = lines));
  Click(M.PanelHead, '×');
  if c >= 0 then
  begin
    M.Grid.ShowCell(2, c);
    Application.ProcessMessages;
    n := StrToIntDef(M.State.Rows.Value(1, c).Text, 0);
    Steps := 0;
    ClickCell(2, c, True);
    Check('A7 there in 1 step', Steps <= 1);
    Check('A7 the rows of that customer', (M.State.View.Table = 'orders') and (M.State.Rows.Count = n) and (n > 0)
      and Has(M.LinesPage, 'customers › 102 Birch Ltd › orders (' + IntToStr(n) + ')'));
    Snap('related');
    Steps := 0;
    Click(M.ToolsPage, '‹ Back');
    Check('A7 back in 1 step', Steps <= 1);
    Check('A7 the same place', (M.State.View.Table = 'customers') and (M.State.Row = 1) and (M.State.Col = c));
  end;

  { A11: a link the database does not declare, in 3 }
  OpenShopTable('orders');
  Steps := 0;
  Drop(cmPanel);
  Check('A11 it says how well it fits', Has(M.PanelPage, 'SUGGESTED') and Has(M.PanelPage, 'payments tried have such order row'));
  i := ItemOf(M.PanelPage, 'SUGGESTED');
  if i >= 0 then M.PanelPage.ScrollTo(i);
  Snap('suggested');
  Click(M.PanelPage, 'Use this link', 'SUGGESTED');
  Click(M.PanelPage, '+ how many (COUNT)', '▾ payments');
  Check('A11 in 3 steps', Steps <= 3);
  Check('A11 the column is there, the lines the same', (Column('payments: how many') >= 0) and (M.State.Rows.Count = 700));
  Check('A11 the link is remembered', Pos('payments.order_no', GetSetting(LinkStore + '.links.used', '')) > 0);

  { A13: the definition of a table, in 1 }
  OpenShopTable('orders');
  Steps := 0;
  Click(M.ToolsPage, 'Definition');
  Check('A13 in 1 step', Steps <= 1);
  Check('A13 columns, keys and links', Has(M.DefPage, 'customer_id') and Has(M.DefPage, 'may be NULL') and Has(M.DefPage, 'POINTS TO (foreign keys)')
    and Has(M.DefPage, 'customer_id → customers.id') and Has(M.DefPage, 'order_lines.order_id') and Has(M.DefPage, 'in row 4313')
    and (ShopDb or Has(M.DefPage, 'trigger orders_total')));     { the loaded copy has no trigger }
  WholeAcross(M.DefPage);
  Snap('definition');
  Click(M.DefPage, 'customer_id → customers.id');
  Check('a table named there opens its definition', (M.State.View.Table = 'customers') and (M.State.Face = faDefinition) and Has(M.DefPage, 'office number'));
  Click(M.ToolsPage, '‹ Back');
  Check('and Back returns', (M.State.View.Table = 'orders') and (M.State.Face = faDefinition));
end;

{ A2: what was looked at last is one click from the start }
procedure WhereYouWere;
var
  rows: Integer;
begin
  OpenShopTable('orders');
  M.State.SetFilter(ColRef('paid'), foIs, [DbValue('0')]);
  M.State.AddSort(ColRef('total'), True);
  M.ShowAll;
  rows := M.State.Rows.Count;
  Fresh;
  Snap('continue');
  Click(M.StartPage, 'Continue where you were: orders in the sample shop');
  Check('A2 in 1 step', Steps <= 1);
  Check('A2 the same table, filter and sort', (M.State.View.Table = 'orders') and (M.State.Rows.Count = rows)
    and (Length(M.State.View.Order) = 1) and (Length(M.State.View.Filter) = 1));
end;

{ products and orders are joined by the order lines: many to many, in one step }
procedure AcrossLines;
var
  c: Integer;
  first: string;
begin
  OpenShopTable('orders');
  Drop(cmPanel);
  Check('the other side of the lines is offered in one step', Has(M.PanelPage, 'products (through order_lines)')
    and Has(M.PanelPage, 'many-to-many') and Has(M.PanelPage, 'each counted once'));
  Click(M.PanelPage, '+ how many (COUNT)', '▾ products (through order_lines)');
  c := Column('products: how many');
  Check('its number stands as a column', c >= 0);
  if c < 0 then exit;
  first := M.State.Rows.Value(0, c).Text;
  M.State.Col := c;
  M.State.Row := 0;
  M.OpenCell;
  Application.ProcessMessages;
  Wait;
  Check('and opens those products', (M.State.View.Table = 'products') and (IntToStr(M.State.Rows.Count) = first));
end;

{ A2, A9: keep this list under a name, and find it again }
procedure NamedViews;
var
  rows, titles: Integer;
begin
  OpenShopTable('orders');
  Drop(cmAddFilter);
  Click(M.PanePage, 'paid');
  Click(M.PanelHead, '×');
  M.State.SetFilter(ColRef('paid'), foIs, [DbValue('0')]);
  M.State.AddSort(ColRef('total'), True);
  M.ShowAll;
  Wait;
  rows := M.State.Rows.Count;
  titles := Length(M.State.View.Columns);
  Steps := 0;
  Click(M.ToolsPage, 'Save view');
  Check('the name is asked for, with one filled in', InWindow(M.ValueField) and (M.ValueField.Text = 'orders'));
  Check('and the box has the keys at once', M.ActiveControl = M.ValueField);
  TypeIn(M.ValueField, 'To be paid');
  Check('A9 kept in 3 steps', (Steps <= 3) and Has(M.SidePage, 'To be paid') and not Has(M.SidePage, 'To be paid  •'));
  M.State.AddSort(ColRef('ordered'), False);
  M.ShowAll;
  Wait;
  Check('a changed view has a dot', ItemOf(M.SidePage, 'To be paid  •') >= 0);
  Click(M.SidePage, 'customers');
  Steps := 0;
  Click(M.SidePage, 'To be paid');
  Check('A2 opened again in 1 step, as it was saved', (Steps <= 1) and (M.State.View.Table = 'orders') and (M.State.Rows.Count = rows)
    and (Length(M.State.View.Order) = 1) and (Length(M.State.View.Filter) = 1) and (Length(M.State.View.Columns) = titles));
  Click(M.ToolsPage, '‹ Back');
  Check('Back leaves it', (M.State.View.Table = 'customers') and (M.State.SavedName = ''));
  { another view may not take its name by accident }
  Click(M.ToolsPage, 'Save view');
  TypeIn(M.ValueField, 'To be paid');
  Check('a name in use is not written over', Has(M.PanePage, 'There is already a view called'));
  Click(M.PanePage, 'Close');
  Snap('saved');
  Click(M.SidePage, 'To be paid');
  Click(M.ToolsPage, 'Save view');
  Click(M.PanePage, 'Forget "To be paid"');
  Check('forgotten', (ItemOf(M.SidePage, 'To be paid') < 0) and Has(M.SidePage, 'none yet'));
end;

procedure RecordAndRest;
var
  c, i: Integer;
begin
  OpenShopTable('customers');
  ClickCell(2, 0);
  Click(M.ToolsPage, 'Record');
  Check('the record', (M.State.Face = faRecord) and Has(M.RecordPage, 'Birch Ltd') and Has(M.RecordPage, 'NULL (no value)')
    and Has(M.RecordPage, 'primary key: tells the rows apart') and Has(M.RecordPage, 'RELATED TABLES') and Has(M.RecordPage, 'SEVERAL'));
  WholeAcross(M.RecordPage);
  Snap('record');
  Click(M.RecordPage, 'Next ›');
  Check('the next record', M.State.Row = 2);
  Click(M.RecordPage, '‹ Previous');
  Click(M.RecordPage, 'Show all');
  Check('a long text whole', Has(M.PanePage, 'Ring the side door') and Has(M.PanePage, 'person at the desk.'));
  Click(M.PanePage, 'Close');
  Click(M.RecordPage, 'Open ›', 'RELATED TABLES');
  Check('a relative from the record', M.State.Crumb <> '');

  { to the one record a foreign key points to }
  OpenShopTable('orders');
  c := Column('customer_id');
  ClickCell(1, c, True);
  Check('a click on › opens the record', (M.State.Face = faRecord) and (M.State.View.Table = 'customers') and Has(M.LinesPage, 'customers › '));
  Click(M.ToolsPage, '‹ Back');
  Check('back to the rows', (M.State.Face = faTable) and (M.State.View.Table = 'orders'));

  { V4: what cannot be done says why }
  Fresh;
  Click(M.StartPage, 'Open the sample shop');
  Click(M.ToolsPage, 'Record');
  Check('V4 record without a table', (M.State.Source <> nil) and not M.State.HasTable);
  Click(M.SidePage, 'customers');
  Click(M.ToolsPage, 'Record');
  Click(M.RecordPage, '‹ Previous');
  Check('V4 previous on the first row', Has(M.RecordPage, 'this is the first row'));
  Click(M.SidePage, 'log');
  Check('V4 read-only without a key', Pos('no primary key', M.Status.LeftText) > 0);
  Click(M.SidePage, 'stock_value');
  Check('V4 read-only view', Pos('a view, made from other tables', M.Status.LeftText) > 0);
  Click(M.ToolsPage, 'Table');
  Drop(cmPanel);
  Check('no links is said so', Has(M.PanelPage, 'No links from or to stock_value are declared'));

  { V6: terms with their plain words }
  OpenShopTable('orders');
  Drop(cmPanel);
  M.State.SetFilter(ColRef('paid'), foIs, [DbValue('0')]);
  M.State.AddSort(ColRef('total'), False);
  M.ShowAll;
  Wait;
  Drop(cmAddFilter);
  Check('V6 terms: WHERE', Has(M.ShownPage, 'IN EFFECT (WHERE)'));
  Drop(cmAddSort);
  Check('V6 terms: ORDER BY', Has(M.ShownPage, 'SORTED (ORDER BY)'));
  Drop(cmPanel);
  Check('V6 terms', Has(M.PanelPage, 'many-to-one')
    and Has(M.PanelPage, 'one-to-many') and Has(M.PanelPage, 'how many (COUNT)') and Has(M.PanelPage, '(SUM)'));

  { V7: what does not fit says so }
  OpenShopTable('orders');
  for i := 0 to High(M.State.View.Columns) do M.State.SetFilter(M.State.View.Columns[i], foNotEmpty, []);
  M.State.SetFilter(ColRef('id'), foNotEmpty, []);
  M.ShowAll;
  Wait;
  Drop(cmAddFilter);
  Check('V7 many filters: counted on the button, all listed in the drop-down', (Length(M.State.View.Filter) >= 8)
    and Has(M.LinesPage, 'Filter (' + IntToStr(Length(M.State.View.Filter)) + ') ▾') and Has(M.ShownPage, 'note has a value'));
  Check('V7 columns beyond the edge are marked', Has(M.LinesPage, 'more columns to the right'));
end;

procedure Press(k: Word; shift: TShiftState = []);
var
  key: Word;
begin
  key := k;
  M.OnKeyDown(M, key, shift);
  Application.ProcessMessages;
end;

procedure More;
var
  c, i, n, top: Integer;
  key: Word;
begin
  { one row for each of the several: the full join said the other way round }
  OpenShopTable('orders');
  Drop(cmPanel);
  Click(M.PanelPage, 'One row for each order_lines row');
  Check('one row for each line, with its order', (M.State.View.Table = 'order_lines') and (Column('order › ordered') >= 0)
    and Has(M.LinesPage, 'one row for each order_lines row'));

  { a suggestion refused stays away }
  OpenShopTable('orders');
  Drop(cmPanel);
  Click(M.PanelPage, 'Not related', 'SUGGESTED');
  Check('refused, and remembered', not Has(M.PanelPage, 'SUGGESTED') and (Pos('payments.order_no', GetSetting(LinkStore + '.links.refused', '')) > 0));

  { dates have words of their own }
  OpenShopTable('orders');
  c := Column('ordered');
  ClickCell(0, c);
  Drop(cmAddSort);
  Click(M.ShownPage, 'ordered, oldest first');
  Click(M.PanelHead, '×');
  Drop(cmAddFilter);
  Click(M.PanePage, 'ordered');
  Click(M.PanePage, 'this year');
  Check('this year', (FilterSaid('ordered this year')) and (M.State.Rows.Count < 700));

  { the keys repeat what is on the screen; Back returns to the same place }
  OpenShopTable('orders');
  c := Column('customer_id');
  M.Grid.SelectCell(200, c);
  M.Grid.ShowCell(200, c);
  Application.ProcessMessages;
  top := M.Grid.TopRow;
  key := VK_RETURN;
  M.Grid.OnKeyDown(M.Grid, key, []);
  Check('Enter opens what a foreign key points to', (M.State.Face = faRecord) and (M.State.View.Table = 'customers'));
  Press(VK_LEFT, [ssAlt]);
  Settle;                        { a database sends the rows again: under load that is not at once }
  Check('Alt+Left goes back to the same row and scroll place', (M.State.View.Table = 'orders') and (M.State.Row = 199) and (M.Grid.TopRow = top) and (top > 1));
  if (M.State.Row <> 199) or (M.Grid.TopRow <> top) then WriteLn('  row ', M.State.Row, ' top ', M.Grid.TopRow, ' was ', top);
  n := M.State.Row;
  Press(VK_F8);
  i := Ord(M.State.Face);
  Press(VK_F8);
  Check('F8 changes between table and record', (i = Ord(faRecord)) and (M.State.Face = faTable) and (M.State.Row = n));
end;

{ nothing that can be clicked is cut off, and each has words }
procedure WholeAndWorded(const what: string);
var
  p: TPage;
  i: Integer;
  it: TPageItem;
  ok, worded: Boolean;
begin
  ok := True;
  worded := True;
  for p in [M.ToolsPage, M.LinesPage, M.ValuePage, M.SqlPage] do
    if p.Visible then
      for i := 0 to p.Count - 1 do
      begin
        it := p.Items[i];
        if (it.R.Right > p.Width) or (it.R.Bottom > p.Height) then
        begin
          ok := False;
          WriteLn('  cut off: "', it.Text, '"');
        end;
        if (it.Cmd <> 0) and (Trim(it.Text) = '') then worded := False;
      end;
  Check('V1 nothing is cut off: ' + what, ok);
  Check('V2 everything has words: ' + what, worded);
end;

procedure Room;
var
  i, c, h, x, right: Integer;
begin
  OpenShopTable('orders');
  WholeAndWorded('a table');
  M.State.SetFilter(ColRef('paid'), foIs, [DbValue('0')]);
  M.State.SetFilter(ColRef('total'), foMore, [DbValue('10')]);
  M.ShowAll;
  Wait;
  WholeAndWorded('two filters');
  h := M.Grid.Height * 100 div M.ClientHeight;
  WriteLn('  rows take ', h, ' % of the height at ', M.ClientWidth, ' × ', M.ClientHeight);
  if M.ClientHeight = S_(800) then Check('V8 the rows keep 65 %', h >= 65);
  ClickCell(1, Column('customer › name'));
  WholeAndWorded('a related value');
  Drop(cmPanel);
  WholeAndWorded('the panel open');
  { the find field does not lie over a tool }
  right := 0;
  for c := 0 to M.ToolsPage.Count - 1 do
  begin
    x := M.ToolsPage.Left + M.ToolsPage.Items[c].R.Right;
    i := M.ToolsPage.Top + M.ToolsPage.Items[c].R.Top;
    if (i < M.FindField.Parent.Top + M.FindField.Parent.Height) and (M.ToolsPage.Top + M.ToolsPage.Items[c].R.Bottom > M.FindField.Parent.Top)
      and (x > right) then right := x;
  end;
  Check('the find field covers no tool', M.FindField.Parent.Left >= right);
  Check('the panel''s list starts below its find field', M.PanelPage.Top >= M.PanelFind.Parent.Top + M.PanelFind.Parent.Height);
  Check('the filter button says two are in use', Has(M.LinesPage, 'Filter (2) ▾'));
end;

{$I uSelfTestLayout.inc}

{$I uSelfTestDb.inc}

{ the list of databases is one with mkcalc: what the other writes shows here, and what is forgotten here goes }
procedure SharedList;
var
  c: TDbSaved;
  d: TConnDialog;
  i: Integer;
begin
  c := Default(TDbSaved);
  c.Name := 'From mkcalc';
  c.Conn.Kind := skPostgres;
  c.Conn.Database := 'books';
  PutConnection(M.ConnectionsFile, '', c);
  Fresh;
  Check('a database added by the other program is listed', Has(M.StartPage, 'From mkcalc') and
    Has(M.StartPage, 'mkcalc shows the same list'));
  Snap('shared');
  d := TConnDialog.Create(M);
  try
    d.Fill(c);
    d.Taken.Add('FROM MKCALC');
    Check('a name is not given twice', Pos('already a database', d.Wrong) > 0);
  finally
    d.Free;
  end;
  { another is written while the start screen is up: forgetting must not take it with it }
  c.Name := 'Added meanwhile';
  PutConnection(M.ConnectionsFile, '', c);
  Click(M.StartPage, 'Forget', 'From mkcalc');
  i := ConnectionIndex(LoadConnections(M.ConnectionsFile), 'From mkcalc');
  Check('Forget takes it from the shared list', (i < 0) and not Has(M.StartPage, 'From mkcalc'));
  Check('and leaves the one added meanwhile', Has(M.StartPage, 'Added meanwhile'));
  DropConnection(M.ConnectionsFile, 'Added meanwhile');
  Fresh;
end;

{$I uSelfTestEdit.inc}
{$I uSelfTestTabs.inc}
{$I uSelfTestGroup.inc}
{$I uSelfTestExport.inc}
{$I uSelfTestCalc.inc}

{ help is on the first screen and a key away, and fits }
procedure Helping;
var
  i: Integer;
  ok: Boolean;
  p: TPage;
  b: TBitmap;
  pic: TPicture;
begin
  Fresh;
  Click(M.StartPage, 'How to use mkdata');
  Check('help opens from the first screen', (M.Help <> nil) and M.Help.Visible);
  if M.Help = nil then exit;
  M.Help.Close;
  Press(VK_F1);
  Check('and with F1', M.Help.Visible);
  Application.ProcessMessages;
  p := M.Help.Page;
  ok := p.Count > 40;
  for i := 0 to p.Count - 1 do
  begin
    if (p.Items[i].R.Right > p.Width) or (p.Items[i].R.Bottom > p.Height) then
    begin
      ok := False;
      WriteLn('  cut off in help: "', p.Items[i].Text, '"');
    end;
    { the two columns do not run into one another }
    if (p.Items[i].R.Left < S_(515)) and (p.Items[i].R.Right > S_(515)) then
    begin
      ok := False;
      WriteLn('  across the columns: "', p.Items[i].Text, '"');
    end;
  end;
  Check('all of the help can be read', ok);
  Check('it says how changes are saved and the keys', Has(p, 'saved when you leave its row') and Has(p, 'Ctrl+Delete'));
  if ShotBase <> '' then
  begin
    b := TBitmap.Create;
    pic := TPicture.Create;
    try
      b.SetSize(M.Help.ClientWidth, M.Help.ClientHeight);
      p.Invalidate;
      Application.ProcessMessages;
      b.Canvas.CopyRect(Rect(0, 0, b.Width, b.Height), M.Help.Canvas, Rect(0, 0, b.Width, b.Height));
      pic.Assign(b);
      pic.SaveToFile(ShotBase + '-help.png');
    finally
      pic.Free;
      b.Free;
    end;
  end;
  M.Help.Close;
end;

{ A1 to A13 and V1 to V8 again, on the sample shop in a database of its own on a server }
procedure ShopOnServer(kind: TDbServerKind);
var
  p: TStringArray;
  db: TDbSession;
  conn: TDbConn;
  script, output: string;
  run: TProcess;
  d: TConnDialog;
  i, size: Integer;
  name, variable, database, dialect: string;
begin
  if kind = skPostgres then
  begin
    name := 'postgres';
    variable := 'MKDATA_PGTEST';
    database := 'shop';
  end
  else
  begin
    name := 'mariadb';
    variable := 'MKDATA_MYTEST';
    database := 'mkdata_shop';                 { the test user may make databases of such names only }
  end;
  p := GetEnvironmentVariable(variable).Split('|');
  if Length(p) <> 5 then
  begin
    WriteLn('  the tasks on ', name, ': skipped (', variable, ' is not set)');
    exit;
  end;
  Where := 'shop on ' + name;
  conn := Default(TDbConn);
  conn.Kind := kind;
  conn.Host := p[0];
  conn.Database := p[1];
  conn.User := p[2];
  conn.Port := StrToInt(p[4]);
  if kind = skPostgres then db := TPgSession.Create else db := TMySession.Create;
  db.Connect(conn, p[3], False);
  db.Exec('create database ' + database);
  db.Free;
  conn.Database := database;
  script := GetTempDir + 'mkdata-shop-' + IntToStr(GetProcessID) + '.sql';
  if kind = skPostgres then dialect := 'pg' else dialect := 'maria';
  Check('the shop is written for the server', RunCommand('python3', ['-I', 'tools/mkshop.py', '--sql', script, '--dialect', dialect], output));
  run := TProcess.Create(nil);
  try
    for i := 1 to GetEnvironmentVariableCount do run.Environment.Add(GetEnvironmentString(i));
    if kind = skPostgres then
    begin
      run.Executable := 'psql';
      run.Parameters.AddStrings(['-X', '-q', '-v', 'ON_ERROR_STOP=1', '-h', conn.Host, '-p', IntToStr(conn.Port), '-U', conn.User,
        '-d', conn.Database, '-f', script]);
      run.Environment.Add('PGPASSWORD=' + p[3]);
    end
    else
    begin
      run.Executable := 'mariadb';
      run.Parameters.AddStrings(['--no-defaults', '--skip-ssl', '--default-character-set=utf8mb4', '-h', conn.Host,
        '-P', IntToStr(conn.Port), '-u', conn.User, conn.Database, '-e', 'source ' + script]);
      run.Environment.Add('MYSQL_PWD=' + p[3]);
    end;
    run.Options := [poWaitOnExit];
    run.Execute;
    Check('and loaded', run.ExitStatus = 0);
    size := run.ExitStatus;
  finally
    run.Free;
  end;
  DeleteFile(script);
  if size <> 0 then exit;
  ShopSaved := Default(TDbSaved);
  ShopSaved.Name := 'Shop';
  ShopSaved.Conn := conn;
  ShopPassword := p[3];
  ShopDb := True;
  { the dialog keeps the kind of server }
  d := TConnDialog.Create(M);
  try
    d.Fill(ShopSaved);
    Check('the connection dialog keeps the kind', (d.Read.Conn.Kind = kind) and (d.Read.Conn.Port = conn.Port)
      and (d.Read.Conn.User = conn.User) and (d.Wrong = ''));
  finally
    d.Free;
  end;
  for size := 0 to 1 do
  begin
    if size = 0 then M.SetBounds(M.Left, M.Top, S_(1200), S_(800)) else M.SetBounds(M.Left, M.Top, S_(1000), S_(700));
    Application.ProcessMessages;
    Where := name + ' ' + IntToStr(M.ClientWidth) + ' × ' + IntToStr(M.ClientHeight);
    Tasks;
    RecordAndRest;
    NamedViews;
    AcrossLines;
    More;
    Room;
    Layout;
  end;
  { changing comes last: the shop is not as loaded afterwards }
  for size := 0 to 1 do
  begin
    if size = 0 then M.SetBounds(M.Left, M.Top, S_(1200), S_(800)) else M.SetBounds(M.Left, M.Top, S_(1000), S_(700));
    Application.ProcessMessages;
    Where := name + ' editing ' + IntToStr(M.ClientWidth) + ' × ' + IntToStr(M.ClientHeight);
    Editing;
  end;
  Where := name + ' grouped';
  Grouped;
  Where := name + ' export';
  Exporting;
  Where := name + ' calculated';
  Calculating;
  Where := name + ' tabs';
  TabbedServer(name);
  ShopDb := False;
  Fresh;
end;

function RunSelfTest(f: TDataMain; const shot: string): Integer;
var
  size: Integer;
begin
  Fails := 0;
  Total := 0;
  M := f;
  ShotBase := '';
  if shot <> '' then ShotBase := ChangeFileExt(shot, '');
  f.Show;
  Application.ProcessMessages;

  Where := 'start';
  Check('title', f.Caption = 'mkdata');
  Check('version shown', Pos(VERSION, f.Status.RightText) > 0);
  Check('starts light with empty settings', not Dark);
  Fresh;
  Snap('start');

  for size := 0 to 1 do
  begin
    if size = 0 then f.SetBounds(f.Left, f.Top, S_(1200), S_(800)) else f.SetBounds(f.Left, f.Top, S_(1000), S_(700));
    Application.ProcessMessages;
    Where := IntToStr(f.ClientWidth) + ' × ' + IntToStr(f.ClientHeight);
    Check('the window has its size', (f.ClientWidth <= S_(1200)) and ((size = 0) or (f.ClientWidth = S_(1000))));
    Tasks;
    RecordAndRest;
    NamedViews;
    AcrossLines;
    WhereYouWere;
    More;
    Room;
    Layout;
    Editing;
    if (size = 1) and (shot <> '') then
    begin
      ShotBase := ChangeFileExt(shot, '');
      Snap('small');
    end;
    ShotBase := '';                   { the pictures of the large window stay }
  end;

  if shot <> '' then ShotBase := ChangeFileExt(shot, '');
  f.SetBounds(f.Left, f.Top, S_(1200), S_(800));
  Where := 'dark';
  f.Command(mcDark);
  Check('dark is remembered', Dark and (GetSetting('dark', '') = '1'));
  OpenShopTable('orders');
  Drop(cmPanel);
  Snap('dark');
  f.Command(mcDark);
  Check('light again', (not Dark) and (GetSetting('dark', '') = '0'));

  if shot <> '' then ShotBase := ChangeFileExt(shot, '');
  SharedList;
  Helping;
  Tabbed;
  Where := 'grouped';
  Grouped;
  Where := 'export';
  Exporting;
  Where := 'calculated';
  Calculating;
  Databases;
  ShopOnServer(skPostgres);
  ShopOnServer(skMysql);

  WriteLn(Total - Fails, '/', Total, ' checks passed');
  Result := Fails;
end;

end.
