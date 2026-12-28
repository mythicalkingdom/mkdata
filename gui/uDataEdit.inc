{ Changing data, part of TDataMain (DESIGN section 13).  The record with unsaved changes is in FState.Edit; it is saved
  when one leaves it, and stays when the save does not go through. }

function TDataMain.WhyCellNot(c: Integer): string;
var
  ref: TColRef;
  t: TTableInfo;
  i: Integer;
begin
  Result := '';
  if not FState.HasTable or (c < 0) or (c > High(FState.View.Columns)) then exit('there is no value here');
  Result := FState.Source.WhyNotWritable(FState.View.Table);
  if Result <> '' then exit('READ-ONLY · ' + Result);
  ref := FState.View.Columns[c];
  if ref.Formula <> '' then exit('This is calculated from a formula: it cannot be typed into.');
  if ref.Summary = suCount then exit('This is a count, worked out from other records: it cannot be typed into.');
  if ref.Summary <> suNone then exit('This is worked out from other records: it cannot be typed into.');
  if Length(ref.Path) > 0 then
    exit('This belongs to ' + PathTable(FState.Source, FState.View.Table, ref.Path) + ': open it there to change it.');
  t := FState.Source.Info(FState.View.Table);
  i := FState.Source.ColumnIndex(FState.View.Table, ref.Column);
  Result := FState.Source.WhyColumnNotWritable(FState.View.Table, i);
  if (Result = '') and (Copy(FState.Rows.Value(FState.Row, c).Text, 1, 9) = '(binary, ') then
    Result := 'These are bytes: they cannot be typed.';
end;

{ a value typed into the cell itself: not where it is chosen from a list, or is long }
function TDataMain.CellTypeable(r, c: Integer): Boolean;
var
  l: TLink;
  i: Integer;
begin
  Result := False;
  if (r < 0) or FState.Source.Writing or (WhyCellNot(c) <> '') then exit;
  i := FState.Source.ColumnIndex(FState.View.Table, FState.View.Columns[c].Column);
  if ChoiceLink(FState, i, l) then exit;
  if (FState.Edit <> nil) and FState.Edit.IsKey(FState.Rows.RowKey(r)) then Result := not IsLong(FState.Edit.Value(i))
  else Result := not IsLong(FState.Rows.Value(r, c));
end;

{ the edit is that of row r from now on.  False: it cannot be, just now }
function TDataMain.EditRow(r: Integer): Boolean;
var
  shot: TRecordShot;
begin
  Result := False;
  if FState.Source.Writing then
  begin
    FState.Why := 'Still saving: one moment.';
    exit;
  end;
  if FState.Edit <> nil then
  begin
    if FState.Edit.IsKey(FState.Rows.RowKey(r)) then exit(True);
    if not FState.Edit.Empty then
    begin
      SaveEdit;
      if FState.Edit <> nil then exit;
    end
    else FState.DropEdit;
  end;
  shot := FState.Rows.Shot(r);
  if shot = nil then
  begin
    FState.Why := 'This row has not arrived yet.';
    exit;
  end;
  FState.Edit := TRecordEdit.Create(FState.View.Table, shot);
  Result := True;
end;

{ takes what was typed for a column of the table; False: it is no such value, and Why says so }
function TDataMain.TakeText(column: Integer; const typed: string): Boolean;
var
  t: TTableInfo;
  c: TDbColumn;
  v: TDbValue;
begin
  Result := False;
  t := FState.Source.Info(FState.Edit.Table);
  c := t.Columns[column];
  FState.Why := '';
  { nothing typed: an empty text in a text column, no value in any other }
  if (typed = '') and (c.Kind <> dkText) then v := DbNull
  else if c.Kind = dkText then v := DbValue(typed)
  else if not FState.CheckText(ColRef(c.Name), typed, v) then exit;
  if (v.State = dsNull) and c.NotNull and not (FState.Edit.IsNew and c.AutoNumber) then
  begin
    FState.Why := c.Name + ' cannot be left empty';
    exit;
  end;
  FState.Edit.Put(column, v);
  Result := True;
end;

function TDataMain.CellEdit(r, c: Integer; const typed: string): Boolean;
var
  i: Integer;
  was: TDbValue;
begin
  Result := False;
  if not FState.HasTable or (r < 0) then exit;
  i := FState.Source.ColumnIndex(FState.View.Table, FState.View.Columns[c].Column);
  was := FState.Rows.Value(r, c);
  if (FState.Edit <> nil) and FState.Edit.IsKey(FState.Rows.RowKey(r)) then was := FState.Edit.Value(i);
  { opened and left as it was: nothing has been typed, and NULL stays NULL }
  if typed = EditTextOf(was) then exit;
  if not EditRow(r) then exit;
  Result := TakeText(i, typed);
  if (FState.Edit <> nil) and FState.Edit.Empty then FState.DropEdit;
end;

function TDataMain.EditTextOf(const v: TDbValue): string;
begin
  if v.State = dsFull then Result := v.Text else Result := '';
end;

{ what is not a value of the column stays in the editor, to be put right; Esc gives it up }
procedure TDataMain.GridEditorKey(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  t: TTableInfo;
  c: TDbColumn;
  v: TDbValue;
  typed: string;
begin
  if not (Key in [VK_RETURN, VK_TAB]) or (FGrid.Col >= Length(FState.View.Columns)) then exit;
  t := FState.Source.Info(FState.View.Table);
  c := t.Columns[FState.Source.ColumnIndex(FState.View.Table, FState.View.Columns[FGrid.Col].Column)];
  typed := FGrid.Editor.Text;
  FState.Why := '';
  if (typed = '') and (c.Kind <> dkText) then
  begin
    if c.NotNull then FState.Why := c.Name + ' cannot be left empty';
  end
  else if c.Kind <> dkText then FState.CheckText(ColRef(c.Name), typed, v);
  if FState.Why = '' then exit;
  Key := 0;
  BuildValue(FValue, FState);
  FStatus.LeftText := FState.Why;
end;

procedure TDataMain.GridEdited(Sender: TObject; r, c: Integer);
begin
  FGrid.DiscardBitmap;
  Relayout;
end;

procedure TDataMain.CloseEditPane;
begin
  if FState.Pane in [pnField, pnConflict, pnDelete, pnAllow] then FState.Pane := pnNone;
  FState.DropPaneData;
  if (FState.Edit <> nil) and FState.Edit.Empty then FState.DropEdit;
end;

{ sends the edit.  With the sample the answer is there at once; a database answers later, through Tick }
procedure TDataMain.SaveEdit;
begin
  if (FState.Edit = nil) or FState.Source.Writing then exit;
  CloseEditPane;
  if FState.Edit = nil then exit;
  FState.Why := '';
  FState.Detail := '';
  if FState.Edit.IsNew then FState.Source.StartAdd(FState.Edit.Table, FState.Edit.Changes)
  else FState.Source.StartChange(FState.Edit.Shot, FState.Edit.Changes);
  CheckReport;
end;

{ one has moved to another record: the one left is saved }
procedure TDataMain.LeftRow;
begin
  if (FState.Edit = nil) or FState.Edit.IsNew or (FState.Rows.Count = 0) then exit;
  if FState.Edit.IsKey(FState.Rows.RowKey(FState.Row)) or (FState.Rows.RowKey(FState.Row) = '') then exit;
  if FState.Pane = pnConflict then exit;
  if FState.Edit.Empty then CloseEditPane else SaveEdit;
end;

{ something that changes what is looked at was asked for.  False: not yet, the record has to be saved first; it is
  done afterwards when that works }
function TDataMain.ReadyToLeave(cmd: Integer; const item: TPageItem): Boolean;
begin
  Result := True;
  if FState.Edit = nil then exit;
  if FState.Edit.Empty then
  begin
    CloseEditPane;
    exit;
  end;
  if FState.Source.Writing then
  begin
    FState.Why := 'Still saving: one moment.';
    exit(False);
  end;
  FAfterCmd := cmd;
  FAfterItem := item;
  SaveEdit;
  { saved at once: CheckReport has done it already }
  Result := False;
end;

procedure TDataMain.CheckReport;
var
  r: TWriteReport;
  i, cmd: Integer;
  item: TPageItem;
  said: string;

  { the row of the record that was not saved, and the column complained about }
  procedure BackToEdit;
  var
    k: Integer;
  begin
    if (FState.Edit = nil) or FState.Edit.IsNew then exit;
    k := FState.Rows.FindRow(FState.Edit.Shot.Key);
    if k >= 0 then FState.Row := k;
    if r.Column < 0 then exit;
    for k := 0 to High(FState.View.Columns) do
      if (Length(FState.View.Columns[k].Path) = 0) and (FState.View.Columns[k].Formula = '') and
        (FState.View.Columns[k].Summary = suNone) and
        (FState.Source.ColumnIndex(FState.View.Table, FState.View.Columns[k].Column) = r.Column) then FState.Col := k;
  end;

begin
  if (FState.Source = nil) or not FState.Source.TakeReport(r) then exit;
  cmd := FAfterCmd;
  item := FAfterItem;
  FAfterCmd := 0;
  FState.Detail := r.Detail;
  KeepScroll;
  case r.State of
    wsSaved:
      begin
        Inc(FWrites);
        said := r.Said;
        if r.NoUndo <> '' then said := said + ' ' + r.NoUndo
        else if (r.What <> wwUndo) and FState.Source.CanUndo(False) then said := said + ' Ctrl+Z takes it back.';
        if r.What in [wwChange, wwAdd] then FState.DropEdit;
        if not r.Patched then
        begin
          { one stays where one is; only a new record, or one brought back, is gone to }
          if (r.What = wwChange) and (FState.Rows.Count > 0) then FSeek := FState.Rows.RowKey(FState.Row) else FSeek := r.Key;
          FSeekEnd := r.What = wwAdd;
          FState.Reload;
          Seek;
        end;
        FState.Why := said;
      end;
    wsConflict, wsGone:
      if (r.What = wwChange) and (FState.Edit <> nil) then
      begin
        cmd := 0;
        BackToEdit;
        FState.DropPaneData;
        FState.Theirs := r.Theirs;
        r.Theirs := nil;
        FState.Pane := pnConflict;
        FState.Why := r.Said;
      end
      else
      begin
        cmd := 0;
        FState.Reload;
        FState.Why := r.Said;
      end;
    wsRefused, wsNotSaved:
      begin
        cmd := 0;
        BackToEdit;
        FState.Why := r.Said;
        if FState.Edit <> nil then FState.Why := r.Said + ' Your changes are kept.';
      end;
  else
    begin
      cmd := 0;
      FState.DropEdit;
      FState.Reload;
      FState.Why := r.Said;
    end;
  end;
  r.Theirs.Free;
  ShowAll;
  if cmd > 0 then
  begin
    said := FState.Why;
    Act(cmd, item);
    FState.Why := said;
  end
  else if cmd = CmdNewTab then NewTab
  else if cmd = CmdSelectTab then SelectTab(item.N)
  else if cmd = CmdCloseTab then CloseTab(item.N);
end;

{ the row of a record, once the rows have come.  Rows are fetched as they are looked at, so a new record that is not
  among them is looked for at the end, where the next number puts it }
procedure TDataMain.Seek;
var
  i: Integer;
begin
  if (FSeek = '') or not FState.HasTable or FState.Rows.Loading or (FState.Rows.Count = 0) then exit;
  if FState.Rows.Value(FState.Row, 0).State = dsPending then exit;
  i := FState.Rows.FindRow(FSeek);
  if i >= 0 then FState.Row := i
  else if FSeekEnd then
  begin
    FSeekEnd := False;
    FState.Row := FState.Rows.Count - 1;
    FState.Rows.Value(FState.Row, 0);
    exit;
  end;
  FSeek := '';
end;

procedure TDataMain.OpenField(column: Integer);
var
  why: string;
  l: TLink;
  v: TView;
  t: TTableInfo;
  i: Integer;
begin
  FState.Why := '';
  why := FState.Source.WhyNotWritable(FState.View.Table);
  if why <> '' then
  begin
    FState.Why := 'READ-ONLY · ' + why;
    exit;
  end;
  why := FState.Source.WhyColumnNotWritable(FState.View.Table, column);
  if why <> '' then
  begin
    FState.Why := why;
    exit;
  end;
  if (FState.Edit = nil) or not FState.Edit.IsNew then
    if not EditRow(FState.Row) then exit;
  FState.DropPaneData;
  FState.Pane := pnField;
  FState.PaneColumn := column;
  FState.ManyLines := False;
  if ChoiceLink(FState, column, l) then
  begin
    v := Default(TView);
    v.Table := l.ToTable;
    t := FState.Source.Info(l.ToTable);
    SetLength(v.Columns, Length(t.Columns));
    for i := 0 to High(t.Columns) do v.Columns[i] := ColRef(t.Columns[i].Name);
    FState.Chooser := FState.Source.Rows(v);
  end;
  FFillField := True;
end;

{ the field has just been shown: it gets the value there is, and the keys }
procedure TDataMain.FillField;
var
  v: TDbValue;
  l: TLink;
  e: TCustomEdit;
  t: TTableInfo;
begin
  if not FFillField or (FState.Pane <> pnField) then exit;
  if FMemo.Visible then e := FMemo else e := FField;
  if not e.Visible then exit;
  FFillField := False;
  v := DbNull;
  t := FState.Source.Info(FState.View.Table);
  if FState.Edit <> nil then v := FState.Edit.Value(FState.PaneColumn);
  if ChoiceLink(FState, FState.PaneColumn, l) then e.Text := ''
  else if t.Columns[FState.PaneColumn].Kind = dkBool then
  begin
    if v.State = dsFull then e.Text := ShowValue(dkBool, v) else e.Text := '';
  end
  else e.Text := EditTextOf(v);
  if e.CanFocus then e.SetFocus;
  e.SelectAll;
end;

procedure TDataMain.ChooserFind(const typed: string);
var
  l: TLink;
  v: TView;
  t: TTableInfo;
  i: Integer;
begin
  if not ChoiceLink(FState, FState.PaneColumn, l) then exit;
  v := Default(TView);
  v.Table := l.ToTable;
  t := FState.Source.Info(l.ToTable);
  SetLength(v.Columns, Length(t.Columns));
  for i := 0 to High(t.Columns) do v.Columns[i] := ColRef(t.Columns[i].Name);
  v.AnyText := Trim(typed);
  FreeAndNil(FState.Chooser);
  FState.Chooser := FState.Source.Rows(v);
  BuildPaneNow;
end;

procedure TDataMain.Choose(row: Integer);
var
  l: TLink;
  i: Integer;
  v: TDbValue;
begin
  if (FState.Edit = nil) or (FState.Chooser = nil) or not ChoiceLink(FState, FState.PaneColumn, l) then exit;
  if (row < 0) or (row >= FState.Chooser.Count) then exit;
  for i := 0 to High(l.FromCols) do
  begin
    v := FState.Chooser.ValueOf(row, ColRef(l.ToCols[i]));
    if v.State = dsPending then exit;
    FState.Edit.Put(FState.Source.ColumnIndex(FState.Edit.Table, l.FromCols[i]), v);
  end;
  CloseEditPane;
end;

procedure TDataMain.FieldOk;
var
  typed: string;
begin
  if (FState.Edit = nil) or (FState.Pane <> pnField) then exit;
  if FMemo.Visible then typed := StringReplace(FMemo.Lines.Text, LineEnding, #10, [rfReplaceAll]) else typed := FField.Text;
  { a memo ends what it gives with a line break of its own }
  if FMemo.Visible and (Length(typed) > 0) and (typed[Length(typed)] = #10) then SetLength(typed, Length(typed) - 1);
  if TakeText(FState.PaneColumn, typed) then CloseEditPane;
end;

procedure TDataMain.NewRecord;
var
  why: string;
begin
  if not FState.HasTable or FState.Source.Writing then exit;
  why := FState.Source.WhyNotWritable(FState.View.Table);
  if why <> '' then
  begin
    FState.Why := 'READ-ONLY · ' + why;
    exit;
  end;
  CloseEditPane;
  FState.DropEdit;
  FState.Edit := TRecordEdit.Create(FState.View.Table, nil);
  FState.Face := faRecord;
  FState.Why := '';
end;

{ the rows marked in the grid, or the record one is on }
procedure TDataMain.AskDelete;
var
  from, to_, i: Integer;
  shot: TRecordShot;
  why: string;
begin
  if not FState.HasTable or FState.Source.Writing or (FState.Face in [faDefinition, faGroup]) then exit;
  why := FState.Source.WhyNotWritable(FState.View.Table);
  if why <> '' then
  begin
    FState.Why := 'READ-ONLY · ' + why;
    exit;
  end;
  if (FState.Edit <> nil) and not FState.Edit.Empty then
  begin
    FState.Why := 'Save the record or give up its changes first.';
    exit;
  end;
  CloseEditPane;
  FState.DropEdit;
  if FState.Rows.Count = 0 then exit;
  from := FState.Row;
  to_ := FState.Row;
  if FState.Face = faTable then
  begin
    from := Max(0, FGrid.Selection.Top - 1);
    to_ := Max(from, FGrid.Selection.Bottom - 1);
  end;
  if to_ - from >= 1000 then
  begin
    FState.Why := 'At most 1,000 records at once.';
    exit;
  end;
  for i := from to to_ do
  begin
    shot := FState.Rows.Shot(i);
    if shot = nil then
    begin
      FState.DropPaneData;
      FState.Why := 'Not all of the marked rows are here: mark fewer.';
      exit;
    end;
    Insert(shot, FState.Doomed, Length(FState.Doomed));
  end;
  FState.Source.Forget;             { the counts are taken anew }
  FState.Pane := pnDelete;
  FState.Why := '';
end;

procedure TDataMain.Undo(redo: Boolean);
begin
  if (FState.Source = nil) or FState.Source.Writing or not FState.Source.CanUndo(redo) then exit;
  if (FState.Edit <> nil) and not FState.Edit.Empty then
  begin
    FState.Why := 'Save the record or give up its changes first.';
    exit;
  end;
  CloseEditPane;
  FState.DropEdit;
  FState.Source.StartUndo(redo);
  CheckReport;
end;

procedure TDataMain.GiveUp;
begin
  if FState.Edit = nil then exit;
  FState.DropEdit;
  CloseEditPane;
  FState.Why := '';
  if (FState.Face = faRecord) and (FState.Rows.Count = 0) then FState.Face := faTable;
end;

procedure TDataMain.SetAllowed(yes: Boolean);
begin
  FState.Source.AllowChanges(yes);
  PutSetting(FLinkStore + '.write', IntToStr(Ord(yes)));
  CloseEditPane;
  FState.Why := '';
end;

{ NULL into the cell one is on }
procedure TDataMain.NullCell;
var
  why: string;
  i: Integer;
  t: TTableInfo;
begin
  why := WhyCellNot(FState.Col);
  if why <> '' then
  begin
    FState.Why := why;
    exit;
  end;
  t := FState.Source.Info(FState.View.Table);
  i := FState.Source.ColumnIndex(FState.View.Table, FState.View.Columns[FState.Col].Column);
  if t.Columns[i].NotNull then
  begin
    FState.Why := t.Columns[i].Name + ' cannot be left empty';
    exit;
  end;
  if not EditRow(FState.Row) then exit;
  FState.Why := '';
  FState.Edit.Put(i, DbNull);
  if FState.Edit.Empty then FState.DropEdit;
end;

{ F2, or a double click: type into the cell, or choose, or the larger box }
procedure TDataMain.EditCellNow;
var
  why: string;
begin
  if not FState.HasTable or (FState.Rows.Count = 0) then exit;
  why := WhyCellNot(FState.Col);
  if why <> '' then
  begin
    FState.Why := why;
    ShowAll;
    exit;
  end;
  if CellTypeable(FState.Row, FState.Col) then
  begin
    FGrid.BeginEdit;
    exit;
  end;
  KeepScroll;
  OpenField(FState.Source.ColumnIndex(FState.View.Table, FState.View.Columns[FState.Col].Column));
  ShowAll;
end;

{ the buttons of changing.  False: not one of them }
function TDataMain.EditAct(Cmd: Integer; const Item: TPageItem): Boolean;
var
  t: TTableInfo;
  i: Integer;
  e: TRecordEdit;
  v: TDbValue;
  typed: string;
begin
  Result := True;
  case Cmd of
    cmAllow:
      begin
        CloseEditPane;
        FState.Pane := pnAllow;
      end;
    cmAllowYes: SetAllowed(True);
    cmLookOnly: if ReadyToLeave(Cmd, Item) then SetAllowed(False);
    cmSaveRec: SaveEdit;
    cmGiveUp: GiveUp;
    cmNewRec: if ReadyToLeave(Cmd, Item) then NewRecord;
    cmDelRec: AskDelete;
    cmDelYes:
      if Length(FState.Doomed) > 0 then
      begin
        FState.Pane := pnNone;
        FState.Source.StartDelete(FState.Doomed);
        FState.DropPaneData;
        CheckReport;
      end;
    cmEditField: OpenField(Item.N);
    cmDetails: FState.Why := FState.Detail;
    cmSeveralLines:
      begin
        typed := FField.Text;
        FState.ManyLines := True;
        ShowAll;
        FMemo.Lines.Text := typed;
        if FMemo.CanFocus then FMemo.SetFocus;
      end;
    cmFieldOk: FieldOk;
    cmFieldNull:
      if FState.Edit <> nil then
      begin
        FState.Edit.Put(FState.PaneColumn, DbNull);
        CloseEditPane;
      end;
    cmFieldDefault:
      if FState.Edit <> nil then
      begin
        FState.Edit.Unput(FState.PaneColumn);
        CloseEditPane;
      end;
    cmChoose: Choose(Item.N);
    cmTakeTheirs:
      if FState.Edit <> nil then
      begin
        FState.Pane := pnNone;
        FState.DropPaneData;
        FState.DropEdit;
        FState.Reload;
        FState.Why := '';
      end;
    cmSaveMine:
      if (FState.Edit <> nil) and (FState.Theirs <> nil) then
      begin
        { only the changed columns are written, checked against the version now shown }
        FState.Edit.Shot.Free;
        FState.Edit.Shot := FState.Theirs;
        FState.Theirs := nil;
        SaveEdit;
      end;
    cmBackEdit:
      begin
        FState.Pane := pnNone;
        FState.DropPaneData;
        FState.Why := '';
      end;
    cmAddAgain:
      if (FState.Edit <> nil) and not FState.Edit.IsNew then
      begin
        t := FState.Source.Info(FState.Edit.Table);
        e := TRecordEdit.Create(FState.Edit.Table, nil);
        for i := 0 to High(t.Columns) do
          if (FState.Source.WhyColumnNotWritable(e.Table, i) = '') and (Copy(FState.Edit.Value(i).Text, 1, 9) <> '(binary, ') then
          begin
            v := FState.Edit.Value(i);
            e.Put(i, v);
          end;
        FState.DropEdit;
        FState.Edit := e;
        SaveEdit;
      end;
    cmUndo: Undo(False);
    cmRedo: Undo(True);
    cmEditCell:
      begin
        EditCellNow;
        exit;
      end;
    cmNullCell: NullCell;
  else
    Result := False;
  end;
end;

procedure TDataMain.BuildPaneNow;
var
  field, memo: TRect;
begin
  if FState.Pane in [pnField, pnConflict, pnDelete, pnAllow] then
  begin
    BuildEditPane(FPaneP, FState, field, memo);
    FPaneP.Done;
  end;
end;
