{ Export.  Part of uSelfTest: the same view written from the made-up shop and from the shop in a database must be the
  same file. }

var
  MadeUpExport: string;

function FileText(const fileName: string): string;
var
  list: TStringList;
begin
  Result := '';
  if not FileExists(fileName) then exit;
  list := TStringList.Create;
  try
    list.LoadFromFile(fileName);
    Result := list.Text;
  finally
    list.Free;
  end;
end;

procedure Exporting;
var
  fileName, rows, groups, first: string;
  lines: TStringList;
begin
  fileName := GetTempDir + 'mkdata-shot-export-' + IntToStr(GetProcessID) + '.csv';
  OpenShopTable('orders');
  Settle;
  Check('Export is on the window', (ItemOf(M.SqlPage, 'Export…') >= 0) and M.SqlPage.InView(ItemOf(M.SqlPage, 'Export…')));
  Click(M.LinesPage, '+ Sort');
  Click(M.PanePage, 'total');
  Click(M.LinesPage, '+ Filter');
  Click(M.PanePage, 'paid');
  Settle;
  Click(M.PanePage, 'is one of');
  Settle;
  M.State.ToggleValue(ColRef('paid'), DbValue('0'));
  M.ShowAll;
  Settle;
  M.ExportTo(fileName);
  Settle;
  Check('it is said what was written', Pos('Exported ' + IntToStr(M.State.Rows.Count) + ' rows to ', M.Status.LeftText) = 1);
  rows := FileText(fileName);
  lines := TStringList.Create;
  try
    lines.Text := rows;
    Check('a line of titles, then every row that matches', (lines.Count = M.State.Rows.Count + 1) and (Pos('"id","ordered",', lines[0]) = 1)
      and (Pos('customer › name', lines[0]) > 0) and (Pos(',false,', lines[1]) > 0));
    first := M.State.Rows.Value(0, 0).Text;
    Check('in the order of the screen', Pos(first + ',', lines[1]) = 1);
    Check('text is quoted, numbers and dates are not', (Pos(',"' + M.State.Rows.Value(0, 3).Text + '",', lines[1]) > 0) and
      (Pos(first + ',' + M.State.Rows.Value(0, 1).Text + ',', lines[1]) = 1));
  finally
    lines.Free;
  end;

  Click(M.ToolsPage, 'Group');
  Click(M.GroupPage, 'ordered');
  Settle;
  Click(M.GroupPage, '+ total');
  Click(M.GroupPage, 'total', 'total (SUM) of which column?');
  Settle;
  M.ExportTo(fileName);
  Settle;
  groups := FileText(fileName);
  Check('the groups, with their titles', Pos('"ordered by month","rows","total of total"', groups) = 1);
  DeleteFile(fileName);

  if not ShopDb then MadeUpExport := rows + groups
  else
  begin
    Check('the database writes the file the made-up shop does', rows + groups = MadeUpExport);
    if rows + groups <> MadeUpExport then WriteLn(Copy(rows, 1, 300), #10'--- made up:'#10, Copy(MadeUpExport, 1, 300));
  end;
  Fresh;
end;
