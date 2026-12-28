{ the menus of a cell and of "Add / delete", and what a cell says when the mouse rests on it.  Part of uDataMain }

procedure TDataMain.CellMenu(Sender: TObject; Area: TGridArea; const AtScreen: TPoint);
var
  l: TLink;
  key, told, shown: string;
  own: Boolean;
begin
  if (Area <> gaCell) or not FState.HasTable or (FState.Rows.Count = 0) then exit;
  FState.Row := Max(0, FGrid.Row - 1);
  FState.Col := FGrid.Col;
  FContextRef := FState.View.Columns[FState.Col];
  FContextValue := FState.Rows.Value(FState.Row, FState.Col);
  FContextLink := '';
  if FContextValue.State = dsPending then exit;
  shown := Cut(ShowValue(RefKind(FState.Source, FState.View.Table, FContextRef), FContextValue), 24);
  if FContextValue.State = dsNull then shown := 'NULL';
  FContext.Clear;
  FContext.AddItem('Only rows with ' + shown, CtxOnly);
  FContext.AddItem('Not ' + shown, CtxNot);
  FContext.AddSep;
  if FContextValue.State = dsFull then FContext.AddItem('Copy value', CtxCopy, 'Ctrl+C');
  if Length(shown) >= 24 then FContext.AddItem('Show the whole value', CtxWhole);
  own := (Length(FContextRef.Path) = 0) and (FContextRef.Formula = '') and (FContextRef.Summary = suNone)
    and (FState.Source.WhyNotWritable(FState.View.Table) = '') and (Copy(FContextValue.Text, 1, 9) <> '(binary, ');
  if own then
  begin
    FContext.AddItem('Change', CtxChange, 'F2');
    if FContextValue.State <> dsNull then FContext.AddItem('Set to NULL', CtxNull, 'Ctrl+0');
  end;
  if FState.LinkAt(FContextRef, l) and (FContextValue.State <> dsNull) and FState.FindTarget(l, FState.Row, key, told) then
  begin
    FContextLink := LinkKey(l);
    FContext.AddSep;
    FContext.AddItem('Open ' + TableLabel(FState.Source, l.ToTable) + ' ' + Cut(told, 30), CtxOpen);
  end;
  ShowSelection;
  FContext.Popup(Self, AtScreen);
end;

function TDataMain.CellHint(r, c: Integer): string;
var
  ref: TColRef;
  v, pending: TDbValue;
  kind: TDbKind;
  t: TTableInfo;
  l, l1: TLink;
  s, why: string;
  i, lines: Integer;
begin
  Result := '';
  if not FState.HasTable or (c > High(FState.View.Columns)) or (r >= FState.Rows.Count) then exit;
  ref := FState.View.Columns[c];
  v := FState.Rows.Value(r, c);
  if v.State = dsPending then exit;
  kind := RefKind(FState.Source, FState.View.Table, ref);
  Result := ColTitle(FState.Source, ref);
  t := FState.Source.Info(FState.View.Table);
  i := FState.Source.ColumnIndex(FState.View.Table, ref.Column);
  if (Length(ref.Path) = 0) and (ref.Formula = '') and (ref.Summary = suNone) and (i >= 0) then
    Result := Result + '   ' + t.Columns[i].TypeName;
  if v.State = dsNull then s := 'NULL (no value)' else s := ShowValue(kind, v);
  { a long value over several lines, and not without end }
  lines := 0;
  while (s <> '') and (lines < 8) do
  begin
    why := UTF8Encode(Copy(UTF8Decode(s), 1, 70));
    Result := Result + LineEnding + why;
    Delete(s, 1, Length(why));
    Inc(lines);
  end;
  if s <> '' then Result := Result + LineEnding + '… right-click for the whole value';
  if (FState.Edit <> nil) and (Length(ref.Path) = 0) and (ref.Formula = '') and (ref.Summary = suNone)
    and FState.Edit.IsKey(FState.Rows.RowKey(r)) and FState.Edit.Changed(i, pending) then
  begin
    if pending.State = dsNull then s := 'NULL' else s := Cut(ShowValue(kind, pending), 60);
    Result := Result + LineEnding + 'not saved: becomes ' + s;
  end;
  if FState.LinkAt(ref, l) then
  begin
    { short lines: the hint window cuts off what it has to wrap }
    if l.Origin = loDeclared then s := 'foreign key, points to:' else s := 'a link you accepted:';
    Result := Result + LineEnding + s + LineEnding + EndSaid(FState.Source, l.ToTable, l.ToCols);
  end
  else if (Length(ref.Path) > 0) and FState.Source.FindLink(ref.Path[0].Link, l1) then
    Result := Result + LineEnding + 'from ' + PathTable(FState.Source, FState.View.Table, ref.Path) + LineEnding + 'through ' +
      EndSaid(FState.Source, l1.FromTable, l1.FromCols);
end;

procedure TDataMain.GridUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FUpX := X;
  FGhost.Visible := False;
  FMark.Visible := False;
end;

procedure TDataMain.OnlyThatColumn(Data: PtrInt);
begin
  if not FMark.Visible then exit;               { let go of meanwhile }
  FSelecting := True;
  try
    FGrid.SelectCols(Data, Data);
  finally
    FSelecting := False;
  end;
end;

function TDataMain.DropSlot(x: Integer): Integer;
var
  c: Integer;
  r: TRect;
begin
  Result := 0;
  for c := 0 to High(FState.View.Columns) do
    if FGrid.CellRect(0, c, r) then
      if x > (r.Left + r.Right) div 2 then Result := c + 1
      else if (Result = 0) and (c > 0) then Result := c;     { the ones before are scrolled away }
end;

procedure TDataMain.GridMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  r, c, n, slot, at: Integer;
  from, gap: TRect;
begin
  { a heading in hand: it follows the mouse, and an arrow points into the gap it would go to }
  if (ssLeft in Shift) and FState.HasTable and (Abs(X - FDownX) > S_(6)) then
    for n := 0 to High(FState.View.Columns) do
      if FGrid.CellRect(0, n, from) and (FDownY < from.Bottom) and (FDownX >= from.Left) and (FDownX < from.Right) then
      begin
        FHintTimer.Enabled := False;
        HideTip;
        slot := DropSlot(X);
        if FGrid.CellRect(0, slot, gap) then at := gap.Left
        else if FGrid.CellRect(0, slot - 1, gap) then at := gap.Right
        else exit;
        FMark.SetBounds(FGrid.Left + at - S_(7), FGrid.Top - S_(9), S_(14), S_(11));
        FMark.Visible := True;
        FMark.BringToFront;
        FGhost.Framed := True;
        FGhost.Clear;
        FGhost.OnPanel := True;
        FGhost.Left_ := S_(10);
        FGhost.X := FGhost.Left_;
        FGhost.Y := S_(4);
        FGhost.Add(ikText, ColTitle(FState.Source, FState.View.Columns[n]), 0, [isHeading]);
        FGhost.SetBounds(FGrid.Left + X - (FDownX - from.Left), FGrid.Top + Y + S_(6),
          FGhost.Measure(ColTitle(FState.Source, FState.View.Columns[n])) + S_(24), S_(30));
        FGhost.Done;
        FGhost.Visible := True;
        FGhost.BringToFront;
        { the grid widens its selection to every heading passed over, after this: back to the one in hand }
        Application.QueueAsyncCall(@OnlyThatColumn, n);
        exit;
      end;
  if not FGrid.CellAt(X, Y, r, c) or (r <= 0) or (Shift * [ssLeft, ssRight] <> []) then
  begin
    r := -1;
    c := -1;
  end;
  if (r = FHintRow) and (c = FHintCol) and (FTipFor = 0) then exit;
  FTipFor := 0;
  FHintRow := r;
  FHintCol := c;
  HideTip;
  FHintTimer.Enabled := False;
  FHintTimer.Enabled := r > 0;
end;

procedure TDataMain.HideTip;
begin
  if FTip <> nil then FTip.Visible := False;
end;

procedure TDataMain.GridLeave(Sender: TObject);
begin
  FHintRow := -1;
  { the mouse may already be on a button whose tip is on its way: that one is left alone }
  if FTipFor <> 0 then exit;
  FHintTimer.Enabled := False;
  HideTip;
end;

procedure TDataMain.ShowTip(const what: string);
var
  at: TPoint;
  lines: TStringList;
  i, wide, high: Integer;
begin
  lines := TStringList.Create;
  try
    lines.Text := what;
    if lines.Count = 0 then exit;
    wide := 0;
    for i := 0 to lines.Count - 1 do wide := Max(wide, FTip.Measure(lines[i]));
    wide := Min(wide + S_(28), ClientWidth - S_(16));
    high := lines.Count * S_(20) + S_(14);
    at := ScreenToClient(Mouse.CursorPos);
    { below and right of the pointer, and inside the window }
    Inc(at.X, S_(12));
    Inc(at.Y, S_(18));
    at.X := Max(0, Min(at.X, ClientWidth - wide - S_(4)));
    if at.Y + high > ClientHeight then at.Y := Max(0, at.Y - high - S_(30));
    FTip.Framed := True;
    FTip.SetBounds(at.X, at.Y, wide, high);
    FTip.Clear;
    FTip.OnPanel := True;
    FTip.Left_ := S_(12);
    FTip.X := FTip.Left_;
    FTip.Y := S_(6);
    for i := 0 to lines.Count - 1 do
    begin
      if i = 0 then FTip.Add(ikText, lines[i], 0, [isHeading]) else FTip.Add(ikText, lines[i], 0);
      FTip.NewLine(20);
    end;
    FTip.Done;
    FTip.Visible := True;
    FTip.BringToFront;
  finally
    lines.Free;
  end;
end;

{ over a lit Filter or Sort button: what is in effect }
procedure TDataMain.LinesHover(Page: TPage; const Item: TPageItem);
begin
  HideTip;
  FHintTimer.Enabled := False;
  FHintRow := -1;
  FTipFor := 0;
  FTipPage := Page;
  if (Item.Kind = ikButton) and ([isActive, isCaution] * Item.Style <> []) then FTipFor := Item.Cmd;
  FHintTimer.Enabled := FTipFor <> 0;
end;

procedure TDataMain.HintDue(Sender: TObject);
var
  said: string;
  i: Integer;
begin
  FHintTimer.Enabled := False;
  if FContext.Visible or (FState.Source = nil) or not FState.HasTable then exit;
  if FTipFor <> 0 then
  begin
    if FState.PanelOpen or (FState.Pane <> pnNone) then exit;
    if not PtInRect(FTipPage.ClientRect, FTipPage.ScreenToClient(Mouse.CursorPos)) then exit;
    said := '';
    if FTipFor = cmAddFilter then
    begin
      said := 'Filtered (WHERE)';
      for i := 0 to High(FState.View.Filter) do
        said := said + LineEnding + FilterText(FState.Source, FState.View.Table, FState.View.Filter[i]);
      if FState.View.AnyText <> '' then said := said + LineEnding + 'find "' + FState.View.AnyText + '"';
    end
    else if FTipFor = cmAddSort then
    begin
      said := 'Sorted (ORDER BY)';
      for i := 0 to High(FState.View.Order) do said := said + LineEnding + SortWords(FState, i);
    end
    else if FTipFor = cmReadOnly then
    begin
      said := FState.Source.WhyNotWritable(FState.View.Table);
      if said = 'this connection is set to look only' then
        said := 'Read only' + LineEnding + 'this connection is set to look only' + LineEnding + 'click to allow changes'
      else said := 'Read only' + LineEnding + said;
    end;
    ShowTip(said);
    exit;
  end;
  { only when the mouse is still over the rows }
  if (FHintRow <= 0) or not PtInRect(FGrid.ClientRect, FGrid.ScreenToClient(Mouse.CursorPos)) then exit;
  ShowTip(CellHint(FHintRow - 1, FHintCol));
end;

