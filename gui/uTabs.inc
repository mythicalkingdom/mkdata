{ Tabs, part of TDataMain.  A tab is a place of its own: a database, a table of it, and everything chosen about how
  it is shown.  The window works on one set of fields; going to another tab puts them away and takes out that tab's.
  Each tab has its own connection, so two tabs may be two databases, or two looks at the same one.  A record with
  changes is saved before its tab is left. }

procedure TDataMain.StoreTab;
var
  t: TDataTab;
begin
  t := FTabs[FTab];
  t.State := FState;
  t.Model := FModel;
  t.Opening := FOpening;
  t.OpeningSaved := FOpeningSaved;
  t.OpeningPassword := FOpeningPassword;
  t.Saved := FOpened;
  t.Password := FOpenedPassword;
  t.KeepPassword := FKeepPassword;
  t.StartError := FStartError;
  t.LinkStore := FLinkStore;
  t.Where := FWhere;
  t.Remembered := FRemembered;
  t.Resume := FResume;
  t.Pending := FPendingTable;
  t.Seek := FSeek;
  t.SeekEnd := FSeekEnd;
  t.SideFind := FSideFind.Text;
  t.PanelFind := FPanelFind.Text;
  t.DefFind := FDefFind.Text;
  t.Writes := FWrites;
end;

{ the fields become those of tab i, and the window shows them }
procedure TDataMain.ShowTab(i: Integer);
var
  t: TDataTab;
  stale: Boolean;
begin
  FTab := i;
  t := FTabs[i];
  FSelecting := True;
  try
    FState := t.State;
    FModel := t.Model;
    FGrid.Model := FModel;
    FOpening := t.Opening;
    FOpeningSaved := t.OpeningSaved;
    FOpeningPassword := t.OpeningPassword;
    FOpened := t.Saved;
    FOpenedPassword := t.Password;
    FKeepPassword := t.KeepPassword;
    FStartError := t.StartError;
    FLinkStore := t.LinkStore;
    FWhere := t.Where;
    FRemembered := '';                   { this tab is now the place to continue from }
    FResume := t.Resume;
    FPendingTable := t.Pending;
    FSeek := t.Seek;
    FSeekEnd := t.SeekEnd;
    FAfterCmd := 0;
    FGuessOp := False;
    FWasBusy := False;
    FSideFind.Text := t.SideFind;
    FPanelFind.Text := t.PanelFind;
    FDefFind.Text := t.DefFind;
    if FState.HasTable then FFind.Text := FState.View.AnyText else FFind.Text := '';
    FField.Text := '';
  finally
    FSelecting := False;
  end;
  stale := t.Writes <> FWrites;
  if FState.Source <> nil then
  begin
    Caption := 'mkdata — ' + FState.Source.Title;
    { what another tab has since chosen for this database, or saved in it }
    ApplyKept;
    if stale and FState.HasTable then FState.Reload;
  end
  else Caption := 'mkdata';
  ShowAll;
end;

{ changes allowed, saved views, links and shut schemas, as they are kept now }
procedure TDataMain.ApplyKept;
begin
  if FLinkStore = 'sample' then FState.Source.AllowChanges(GetSetting(FLinkStore + '.write', '1') = '1')
  else FState.Source.AllowChanges(GetSetting(FLinkStore + '.write', '0') = '1');
  FState.ViewNames := SavedNames(ViewsFile, FLinkStore);
  FState.SyncLinkChoices(GetSetting(FLinkStore + '.links.used', ''), GetSetting(FLinkStore + '.links.refused', ''));
  FState.ShutSchemas.DelimitedText := GetSetting(FLinkStore + '.shut', '');
end;

{ True: nothing of this tab is left half done, and another may be shown.  False: the record is being saved first,
  and cmd is done when that has worked; or it could not be saved, and the line at the bottom says why }
function TDataMain.MayLeaveTab(cmd: Integer; const item: TPageItem): Boolean;
begin
  if FGrid.Editing then FGrid.CommitEdit;
  Result := (FState.Source = nil) or not FState.HasTable or ReadyToLeave(cmd, item);
  if not Result then
  begin
    ShowAll;
    exit;
  end;
  if FState.Source <> nil then CloseEditPane;
  KeepScroll;
end;

function TDataMain.NewTabState: TDataTab;
begin
  Result := TDataTab.Create;
  Result.State := TAppState.Create;
  Result.Model := TRowModel.Create(Result.State);
  Result.Model.OnCanEdit := @CellTypeable;
  Result.Model.OnSetText := @CellEdit;
  Result.Writes := FWrites;
end;

procedure TDataMain.NewTab;
begin
  if not MayLeaveTab(CmdNewTab, Default(TPageItem)) then exit;
  StoreTab;
  Insert(NewTabState, FTabs, FTab + 1);
  ShowTab(FTab + 1);
end;

procedure TDataMain.SelectTab(i: Integer);
var
  item: TPageItem;
begin
  if (i = FTab) or (i < 0) or (i > High(FTabs)) then exit;
  item := Default(TPageItem);
  item.N := i;
  if not MayLeaveTab(CmdSelectTab, item) then exit;
  StoreTab;
  ShowTab(i);
end;

{ closing the only tab closes its database }
procedure TDataMain.CloseTab(i: Integer);
var
  item: TPageItem;
  gone: TDataTab;
  after: Integer;
begin
  if (i < 0) or (i > High(FTabs)) then exit;
  item := Default(TPageItem);
  item.N := i;
  if i = FTab then
  begin
    if not MayLeaveTab(CmdCloseTab, item) then exit;
    FreeAndNil(FOpening);
    if Length(FTabs) = 1 then
    begin
      CloseDatabase;
      exit;
    end;
    StoreTab;
  end;
  { a tab not shown was saved when it was left }
  gone := FTabs[i];
  Delete(FTabs, i, 1);
  if i = FTab then after := Min(i, High(FTabs)) else after := FTab - Ord(i < FTab);
  FTab := after;
  if gone.State = FState then
  begin
    FGrid.Model := nil;
    ShowTab(after);
  end
  else ShowAll;
  gone.Free;
end;

{ a tab dragged to another place.  Nothing of it is left or taken up, so nothing has to be saved }
procedure TDataMain.MoveTab(from, into: Integer);
var
  t: TDataTab;
begin
  if (from < 0) or (from > High(FTabs)) or (into < 0) or (into > High(FTabs)) or (from = into) then exit;
  if FAfterCmd <> 0 then exit;       { what waits for a save may name a tab by its place }
  t := FTabs[from];
  Delete(FTabs, from, 1);
  Insert(t, FTabs, into);
  if FTab = from then FTab := into
  else
  begin
    if from < FTab then Dec(FTab);
    if into <= FTab then Inc(FTab);
  end;
  BuildTabs;
  if FState.Source = nil then ShowAll;       { the start screen names the other tabs by their places }
end;

{ in a new tab: another look at the database of tab i, at one of its tables when named }
procedure TDataMain.OpenAgain(i: Integer; const table: string);
var
  db: TDbSaved;
  password, store, where: string;
  shop: Boolean;
begin
  if (i < 0) or (i > High(FTabs)) then exit;
  if i = FTab then StoreTab;
  db := FTabs[i].Saved;
  password := FTabs[i].Password;
  store := FTabs[i].LinkStore;
  where := FTabs[i].Where;
  shop := FTabs[i].State.Source is TMemSource;
  { a tab still on its start screen is used; else a new one is made }
  if (FState.Source <> nil) or (FOpening <> nil) then
  begin
    NewTab;
    if FState.Source <> nil then exit;       { the record could not be db }
  end;
  if shop then
  begin
    FState.Open(TMemSource.Create);
    FLinkStore := store;
    FWhere := where;
    FOpened := Default(TDbSaved);
    LoadLinks;
    if table <> '' then FState.OpenTable(table);
    ShowAll;
  end
  else
  begin
    FResume := False;
    FKeepPassword := False;
    StartOpen(db, password);
    FPendingTable := table;
  end;
end;

{ what a tab is called: its table and database }
function TDataMain.TabName(i: Integer): string;
var
  st: TAppState;
  coming: TSqlSource;
  said: string;
begin
  if i = FTab then
  begin
    st := FState;
    coming := FOpening;
    said := FOpeningSaved.Name;
  end
  else
  begin
    st := FTabs[i].State;
    coming := FTabs[i].Opening;
    said := FTabs[i].OpeningSaved.Name;
  end;
  if st.Source <> nil then
  begin
    Result := st.Source.Title;
    if st.HasTable then Result := TableLabel(st.Source, st.View.Table) + ' · ' + Result;
  end
  else if coming <> nil then Result := 'connecting to ' + said
  else Result := 'new tab';
end;

{ the tabs, beside the menu; names are cut so that all of them fit }
procedure TDataMain.BuildTabs;
var
  i, k, room, longest: Integer;
  plus: string;
  style: TItemStyle;

  function Short(const s: string; n: Integer): string;
  begin
    Result := Cut(s, n);
  end;

  function Needed(n: Integer): Integer;
  var
    j: Integer;
  begin
    Result := 0;
    for j := 0 to High(FTabs) do Inc(Result, FTabBar.WidthOf(ikChip, Short(TabName(j), n)) + S_(4));
    if Length(FTabs) > 1 then Inc(Result, Length(FTabs) * FTabBar.GripWidth);
  end;

begin
  FTabBar.Clear;
  FTabBar.Left_ := S_(4);
  FTabBar.X := FTabBar.Left_;
  FTabBar.Y := S_(2);                 { low enough not to earn a scroll bar }
  plus := '+ New tab';
  room := FTabBar.Width - FTabBar.WidthOf(ikButton, plus) - S_(16);
  longest := 40;
  while (longest > 3) and (Needed(longest) > room) do Dec(longest);
  for i := 0 to High(FTabs) do
  begin
    style := [];
    if i = FTab then style := [isOn];
    k := FTabBar.Add(ikChip, Short(TabName(i), longest), cmTabClose, style);
    FTabBar.Arg(k, i);
    FTabBar.Words(k, cmTab);
    if Length(FTabs) > 1 then FTabBar.Draggable(k, cmTabMove);
    FTabBar.Gap(4);
  end;
  FTabBar.Add(ikButton, plus, cmTabNew);
  FTabBar.Done;
end;

{ a right click on a table in the list }
procedure TDataMain.SideContext(Page: TPage; const Item: TPageItem);
begin
  if Item.Cmd <> cmTable then exit;
  FContextTable := Item.S;
  FContext.Clear;
  FContext.AddItem('Open', 1);
  FContext.AddItem('Open in a new tab', 2);
  FContext.Popup(Self, Mouse.CursorPos);
end;

procedure TDataMain.ContextCommand(Cmd: Integer);
var
  item: TPageItem;
begin
  FContext.Close;
  item := Default(TPageItem);
  if Cmd >= CtxOnly then
  begin
    item.Ref := FContextRef;
    item.S := FContextValue.Text;
    item.N := Ord(FContextValue.State = dsNull);
    case Cmd of
      CtxOnly: Act(cmOnly, item);
      CtxNot: Act(cmNot, item);
      CtxCopy: Act(cmCopy, item);
      CtxChange: Act(cmEditCell, item);
      CtxNull: Act(cmNullCell, item);
      CtxWhole: Act(cmShowAll, item);
      CtxOpen:
        begin
          item.S := FContextLink;
          Act(cmOpenLink, item);
        end;
    end;
    exit;
  end;
  item.S := FContextTable;
  if Cmd = 1 then Act(cmTable, item) else OpenAgain(FTab, FContextTable);
end;
