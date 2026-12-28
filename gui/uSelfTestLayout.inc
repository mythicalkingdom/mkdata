{ the drop-downs, what is done with the mouse on the headings and rows, and what stands where only while wanted.
  Part of uSelfTest }

procedure Layout;
var
  i, k, c: Integer;
  rc, to_: TRect;
  titles: string;

  function Titles_: string;
  var
    j: Integer;
  begin
    Result := '';
    for j := 0 to High(M.State.View.Columns) do Result := Result + ColTitle(M.State.Source, M.State.View.Columns[j]) + ' ';
  end;

begin
  { columns: put in another order by dragging, in the list and on the headings }
  OpenShopTable('orders');
  Drop(cmPanel);
  titles := Titles_;
  i := M.ShownPage.Find('total');
  k := M.ShownPage.Find('id');
  Check('the shown columns are listed', (i >= 0) and (k >= 0) and M.ShownPage.Visible);
  if (i >= 0) and (k >= 0) then M.ShownPage.DragItem(i, k, False);
  Application.ProcessMessages;
  Wait;
  Check('dragged to the front in the list', Column('total') = 0);
  Click(M.ShownPage, 'Keep only the first');
  Check('keep only the first', Length(M.State.View.Columns) = 1);
  Click(M.PanelPage, 'Add all 7');
  Check('add all of this table', Length(M.State.View.Columns) = 8);
  Click(M.PanelHead, '×');
  Check('shut with its ×', not M.ShownPage.Visible and not M.PanelPage.Visible);

  OpenShopTable('orders');
  c := Column('total');
  if CellPoint(0, c, rc) and CellPoint(0, 1, to_) then
  begin
    TGridPeek(M.Grid).MouseDown(mbLeft, [ssLeft], rc.Left + S_(14), (rc.Top + rc.Bottom) div 2);
    TGridPeek(M.Grid).MouseMove([ssLeft], to_.Left + S_(4), (to_.Top + to_.Bottom) div 2);
    Application.ProcessMessages;
    TGridPeek(M.Grid).MouseUp(mbLeft, [], to_.Left + S_(4), (to_.Top + to_.Bottom) div 2);
    Application.ProcessMessages;
    Wait;
    Check('a heading dragged into a gap moves its column there', Column('total') = 1);
    Check('and does not sort', Length(M.State.View.Order) = 0);
  end;

  { a double click opens the row as a record, and edits nothing }
  OpenShopTable('orders');
  M.Grid.SelectCell(3, Column('total'));
  M.Grid.OnCellDblClick(M.Grid, 3, Column('total'));
  Application.ProcessMessages;
  Application.ProcessMessages;
  Wait;
  Check('a double click opens the record', (M.State.Face = faRecord) and (M.State.Row = 2) and not M.Grid.Editing);

  { a filter and a sort in use light their buttons, and take no lines of their own }
  OpenShopTable('orders');
  k := M.LinesPage.Height;
  M.State.SetFilter(ColRef('paid'), foIs, [DbValue('0')]);
  M.State.AddSort(ColRef('total'), False);
  M.ShowAll;
  Wait;
  Check('the lines are no taller for them', M.LinesPage.Height = k);
  i := M.LinesPage.Find('Filter (1) ▾');
  Check('the filter button is lit', (i >= 0) and (isActive in M.LinesPage.Items[i].Style));
  i := M.LinesPage.Find('Sort (1) ▾');
  Check('the sort button is lit', (i >= 0) and (isActive in M.LinesPage.Items[i].Style));

  { the filter and the sort are laid out as the columns are: in effect on the left, what to add on the right }
  M.State.AddSort(ColRef('ordered'), True);
  M.ShowAll;
  Wait;
  for c in [cmAddFilter, cmAddSort] do
  begin
    Drop(c);
    if c = cmAddSort then Snap('drop-sort') else Snap('drop-filter');
    Check('the title bar has nothing to scroll', M.PanelHead.ContentHeight <= M.PanelHead.Height);
    Check('two sides under one title', M.PanelHead.Visible and M.ShownPage.Visible and M.PanePage.Visible
      and (M.ShownPage.Left + M.ShownPage.Width = M.PanePage.Left) and (M.ShownPage.Height = M.PanePage.Height)
      and (M.ShownPage.Top = M.PanePage.Top) and Has(M.PanePage, 'ADD'));
    Click(M.PanelHead, '×');
    Check('both shut with the ×', not M.PanelHead.Visible and not M.ShownPage.Visible and not M.PanePage.Visible);
  end;

  { a warning is not to be missed }
  M.State.Why := 'something was refused';
  M.ShowAll;
  Wait;
  i := M.ValuePage.Find('something was refused');
  Check('a warning stands under the rows, strongly', M.ValuePage.Visible and (i >= 0) and (isAlert in M.ValuePage.Items[i].Style));
  M.State.Why := '';
  M.ShowAll;
  Wait;
  Check('and goes with what it said', not M.ValuePage.Visible);
  Check('the made-up shop can be changed: no Read only button', ShopDb or (M.ToolsPage.Find('Read only') < 0));
  Fresh;
end;

