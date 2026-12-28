unit uDataMain;
{$mode objfpc}{$H+}
{ The main window: it lays the pages and the grid out, hands each click to the state and draws what follows. }

interface

uses
  Classes, SysUtils, Math, Types, Forms, Controls, Graphics, StdCtrls, ExtCtrls, LCLType, LMessages, Clipbrd,
  Dialogs, uTheme, uFlat, uGrid, uPage, uDataSource, uMemSource, uViews, uState, uRowModel, uScreens, uFaces, uVersion,
  uSaved, uSqlSource, uDbSession, uDbConnList, uKeyring, uConnDlg, uEdit, uEditPages, uHelp, uFuncs, uCalc, uCalcFuncs;

const
  mcQuit = 1;
  mcDark = 2;
  mcAddConn = 3;
  mcOpenFile = 4;
  mcClose = 5;
  mcNewRec = 6;
  mcSaveRec = 7;
  mcDelRec = 8;
  mcUndo = 9;
  mcRedo = 10;
  mcHelp = 11;
  mcAbout = 12;
  mcNewTab = 13;
  mcNextTab = 14;
  mcPrevTab = 15;
  mcExport = 16;
  mcRefresh = 17;
  mcLookOnly = 18;
  mcCopy = 19;
  mcChange = 20;
  mcNull = 21;
  DropPanes = [pnPickColumn, pnFilter, pnPickSort, pnSort, pnColumnMenu];    { these drop down over the rows }
  { the right-click menu of a cell and "Add / delete"; 1 and 2 are the table list's }
  CtxOnly = 11;
  CtxNot = 12;
  CtxCopy = 13;
  CtxChange = 14;
  CtxNull = 15;
  CtxOpen = 16;
  CtxWhole = 17;

  { done after the record has been saved }
  CmdNewTab = -2;
  CmdSelectTab = -3;
  CmdCloseTab = -4;

type
  { a tab while another is shown: see uTabs.inc }
  TDataTab = class
    State: TAppState;
    Model: TRowModel;
    Opening: TSqlSource;
    OpeningSaved, Saved: TDbSaved;       { being opened; the one that is open }
    OpeningPassword, Password: string;   { in memory only }
    KeepPassword, Resume, SeekEnd: Boolean;
    StartError, LinkStore, Where, Remembered, Pending, Seek, SideFind, PanelFind, DefFind: string;
    Writes: Integer;                     { how many saves there had been when it was left }
    destructor Destroy; override;
  end;

  TDataMain = class(TForm)
  private
    FState: TAppState;
    FModel: TRowModel;
    FMenu: TFlatMenuBar;
    FStatus: TFlatStatus;
    FStart, FSide, FTools, FLines, FPaneP, FValue, FSql, FPanelP, FShownP, FRecordP, FDefP, FGroupP, FSideHead, FPanelHead: TPage;
    FGrid: TFlatGrid;
    FSideFind, FFind, FPanelFind, FDefFind, FField, FTitleField: TEdit;
    FSelecting: Boolean;                 { the grid is being set up: its events mean nothing }
    FDownX: Integer;                     { where the grid was last pressed }
    FTimer: TTimer;                      { takes what the database has sent }
    FOpening: TSqlSource;                { a database not yet open }
    FOpeningSaved: TDbSaved;
    FOpeningPassword: string;
    FKeepPassword: Boolean;              { put it in the keyring once it has worked }
    FStartError: string;
    FGuessOp: Boolean;                   { the filter's way of choosing waits for the values }
    FWasBusy: Boolean;
    FSaved: TDbSavedList;
    FLinkStore: string;                  { the open database, in the settings file }
    FWhere, FRemembered: string;         { how the open database is opened again; what was last written of it }
    FResume: Boolean;                    { the database being opened is to show what was looked at last }
    FQuiet: Boolean;
    FMemo: TMemo;                        { a long value being typed }
    FHelp: THelpForm;                    { made when first asked for }
    FFuncs: TFuncForm;                   { the functions of a formula; made when first asked for }
    FCalcShown: TAppState;               { whose formula the boxes hold }
    FAfterCmd: Integer;                  { what waits for the record to be saved; 0 nothing }
    FAfterItem: TPageItem;
    FSeek: string;                       { the record to go to once the rows are read anew }
    FSeekEnd: Boolean;                   { and whether to look at the end for it }
    FTabs: array of TDataTab;
    FTab: Integer;                       { the one shown: its fields are the ones above }
    FTabBar: TPage;
    FOpened: TDbSaved;                   { the database that is open, to open it again in another tab }
    FOpenedPassword: string;
    FPendingTable: string;               { to be shown once the database is open }
    FWrites: Integer;
    FContext: TFlatContextMenu;
    FContextTable: string;
    FContextRef: TColRef;                { the cell the right-click menu is of }
    FContextValue: TDbValue;
    FContextLink: string;
    FUpX, FHintRow, FHintCol: Integer;
    FHintTimer: TTimer;                  { the mouse has rested on a cell }
    FDownY: Integer;
    FDismissed: Boolean;                 { this press shut a drop-down: it does nothing else }
    FGhost, FMark: TPage;                { a heading being dragged, and the arrow into the gap it would go to }
    FTipPage: TPage;                     { whose button that is }
    FTipFor: Integer;                    { the button the tip is about; 0 it is about a cell }
    FTip: TPage;                         { what is said about it: drawn here, as the system's hint cuts long lines off }
    FFillField: Boolean;
    procedure StoreTab;
    procedure ShowTab(i: Integer);
    procedure ApplyKept;
    function MayLeaveTab(cmd: Integer; const item: TPageItem): Boolean;
    function NewTabState: TDataTab;
    procedure BuildTabs;
    procedure MoveTab(from, into: Integer);
    procedure SideContext(Page: TPage; const Item: TPageItem);
    procedure ContextCommand(Cmd: Integer);
    function WhyCellNot(c: Integer): string;
    function CellTypeable(r, c: Integer): Boolean;
    function EditRow(r: Integer): Boolean;
    function TakeText(column: Integer; const typed: string): Boolean;
    function CellEdit(r, c: Integer; const typed: string): Boolean;
    function EditTextOf(const v: TDbValue): string;
    procedure GridEdited(Sender: TObject; r, c: Integer);
    procedure CloseEditPane;
    procedure LeftRow;
    function ReadyToLeave(cmd: Integer; const item: TPageItem): Boolean;
    procedure CheckReport;
    procedure Seek;
    procedure OpenField(column: Integer);
    procedure FillField;
    procedure ChooserFind(const typed: string);
    procedure Choose(row: Integer);
    procedure FieldOk;
    procedure NewRecord;
    procedure AskDelete;
    procedure Undo(redo: Boolean);
    procedure GiveUp;
    procedure SetAllowed(yes: Boolean);
    procedure NullCell;
    function EditAct(Cmd: Integer; const Item: TPageItem): Boolean;
    procedure BuildPaneNow;
    procedure GridEditorKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FieldChanged(Sender: TObject);
    procedure ShowFuncs;
    procedure FuncPicked(index: Integer);
    procedure PutInFormula(const what: string; wholeWord: Boolean);
    function CursorBytes: Integer;
    procedure FieldKeyUp(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure MayClose(Sender: TObject; var CanClose: Boolean);
    procedure Tick(Sender: TObject);
    function StartList: TStartList;
    procedure OpenOpened;
    function NewPage: TPage;
    function NewField(const what: string; onKey: TKeyEvent; onChange: TNotifyEvent): TEdit;
    procedure PageItem(Page: TPage; const Item: TPageItem);
    procedure MenuCommand(Cmd: Integer);
    procedure FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormResized(Sender: TObject);
    procedure GridSelected(Sender: TObject);
    procedure GridPicked(Sender: TObject);
    procedure GridDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure GridButton(Sender: TObject; r, c: Integer);
    procedure GridDouble(Sender: TObject; r, c: Integer);
    procedure GridKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FindKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FieldKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure ListFindChanged(Sender: TObject);
    procedure ApplyLook(ADark: Boolean);
    procedure OpenFilter(const ref: TColRef);
    procedure SaveLinks;
    procedure Remember;
    procedure Resume;
    procedure Continue_;
    procedure BuildBelow;
    function ViewsFile: string;
    procedure SaveNamedView;
    procedure KeepScroll;                { before anything that Back should undo }
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Command(Cmd: Integer);                      { a menu's command }
    procedure Act(Cmd: Integer; const Item: TPageItem);   { a page's }
    procedure ShowAll;                                    { lay out and draw again from the state }
    procedure ShowSelection;                              { only what follows the cell one is on }
    { Quiet: never ask and never touch the keyring (tests) }
    { a copy of saved, not a reference: it may come from the list, which the start screen reads anew while the
      database before is being closed }
    procedure StartOpen(saved: TDbSaved; const password: string);
    procedure OpenSaved(i: Integer);
    procedure ForgetConnection(i: Integer);
    procedure NewTab;
    procedure SelectTab(i: Integer);
    procedure CloseTab(i: Integer);
    procedure OpenAgain(i: Integer; const table: string);
    function TabName(i: Integer): string;
    function TabCount: Integer;
    procedure OpenFile(const fileName: string);
    procedure EditConnection(i: Integer);                 { -1 a new one }
    procedure CloseDatabase;
    function ConnectionsFile: string;
    procedure LoadSaved;
    procedure Relayout;
    procedure PlacePane(x, y, wide, tallest: Integer);
    procedure LetGo(c: TWinControl);
    procedure PlaceDrops(x0, bottom: Integer; dropped, onTable: Boolean);
    function UnderButton(cmd, wide: Integer): TPoint;
    procedure UserInput(Sender: TObject; Msg: Cardinal);
    procedure CellMenu(Sender: TObject; Area: TGridArea; const AtScreen: TPoint);
    procedure GridUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure GridMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    function CellHint(r, c: Integer): string;
    procedure HintDue(Sender: TObject);
    procedure HideTip;
    procedure ShowTip(const what: string);
    procedure LinesHover(Page: TPage; const Item: TPageItem);
    function DropSlot(x: Integer): Integer;       { the gap between headings nearest to x: before column number so and so }
    procedure OpenRowRecord(Data: PtrInt);
    procedure OnlyThatColumn(Data: PtrInt);
    procedure GridLeave(Sender: TObject);
    property Quiet: Boolean read FQuiet write FQuiet;
    property Opening: TSqlSource read FOpening;
    property StartError: string read FStartError;
    property Saved: TDbSavedList read FSaved;
    property State: TAppState read FState;
    property Menu_: TFlatMenuBar read FMenu;
    property Status: TFlatStatus read FStatus;
    property Grid: TFlatGrid read FGrid;
    property StartPage: TPage read FStart;
    property SidePage: TPage read FSide;
    property TabBar: TPage read FTabBar;
    { what is shown, to this file; a name ending .tsv or .tab gives tabs, else commas }
    procedure ExportTo(const fileName: string);
    procedure AskExport;
    property TabIndex: Integer read FTab;
    property Context: TFlatContextMenu read FContext;
    property SideFind: TEdit read FSideFind;
    procedure LoadLinks;        { what is kept for the open database: its views, links and shut schemas }
    property ToolsPage: TPage read FTools;
    property LinesPage: TPage read FLines;
    property PanePage: TPage read FPaneP;
    property ValuePage: TPage read FValue;
    property SqlPage: TPage read FSql;
    property GroupPage: TPage read FGroupP;
    property PanelPage: TPage read FPanelP;
    property ShownPage: TPage read FShownP;
    property TipPage: TPage read FTip;
    function HintOf(r, c: Integer): string;      { what the tip of a cell says; rows from 0 }
    property PanelHead: TPage read FPanelHead;
    property RecordPage: TPage read FRecordP;
    property DefPage: TPage read FDefP;
    property FindField: TEdit read FFind;
    procedure OpenCell;                  { what Enter does on a cell that leads somewhere }
    procedure EditCellNow;               { what F2 does }
    procedure ShowHelp;
    property Help: THelpForm read FHelp;
    property Funcs: TFuncForm read FFuncs;
    procedure SaveEdit;
    property LongField: TMemo read FMemo;
    property ValueField: TEdit read FField;
    property TitleField: TEdit read FTitleField;
    property PanelFind: TEdit read FPanelFind;
  end;

implementation

{$I uDataEdit.inc}
{$I uTabs.inc}
{$I uDrops.inc}

function TDataMain.HintOf(r, c: Integer): string;
begin
  Result := CellHint(r, c);
end;

destructor TDataTab.Destroy;
begin
  FreeAndNil(Opening);
  FreeAndNil(Model);
  FreeAndNil(State);
  inherited Destroy;
end;

function TDataMain.TabCount: Integer;
begin
  Result := Length(FTabs);
end;

function TDataMain.NewPage: TPage;
begin
  Result := TPage.Create(Self);
  Result.Parent := Self;
  Result.OnItem := @PageItem;
  Result.Visible := False;
end;

function TDataMain.NewField(const what: string; onKey: TKeyEvent; onChange: TNotifyEvent): TEdit;
begin
  { mkgui's field stands in a holder of its own: that is what is placed and shown }
  Result := FlatField(Self, 0, 0, S_(180));
  Result.TextHint := what;
  Result.OnKeyDown := onKey;
  Result.OnChange := onChange;
  Result.Parent.Visible := False;
end;

constructor TDataMain.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Scaled := False;
  InitScale;
  ApplyThemeColors(GetSetting('dark', '0') = '1');
  Caption := 'mkdata';
  { never larger than the screen has room for: a scaled laptop screen has less than one thinks }
  Width := Min(S_(1200), Screen.WorkAreaWidth - S_(16));
  Height := Min(S_(800), Screen.WorkAreaHeight - S_(48));      { the title bar is on top of this }
  Position := poScreenCenter;
  KeyPreview := True;
  OnKeyDown := @FormKey;
  FState := TAppState.Create;
  FHintRow := -1;
  FModel := TRowModel.Create(FState);

  FMenu := TFlatMenuBar.Create(Self);
  FMenu.Parent := Self;
  FMenu.OnCommand := @MenuCommand;
  FMenu.AddMenu('File', 'F');
  FMenu.AddItem('Add a database...', mcAddConn, VK_N, [ssCtrl, ssShift]);
  FMenu.AddItem('Open an SQLite file...', mcOpenFile, VK_O, [ssCtrl]);
  FMenu.AddItem('Export what is shown...', mcExport, VK_E, [ssCtrl]);
  FMenu.AddItem('New tab', mcNewTab, VK_T, [ssCtrl]);
  FMenu.AddItem('Next tab', mcNextTab, VK_NEXT, [ssCtrl]);
  FMenu.AddItem('Previous tab', mcPrevTab, VK_PRIOR, [ssCtrl]);
  FMenu.AddItem('Close the tab', mcClose, VK_W, [ssCtrl]);
  FMenu.AddItem('Quit', mcQuit, VK_Q, [ssCtrl]);
  FMenu.AddMenu('Edit', 'E');
  FMenu.AddItem('Undo', mcUndo, VK_Z, [ssCtrl]);
  FMenu.AddItem('Redo', mcRedo, VK_Y, [ssCtrl]);
  FMenu.AddItem('Copy value', mcCopy, VK_C, [ssCtrl]);
  FMenu.AddItem('Change value', mcChange, VK_F2, []);
  FMenu.AddItem('Set to NULL', mcNull, VK_0, [ssCtrl]);
  FMenu.AddMenu('Record', 'R');
  FMenu.AddItem('New record', mcNewRec, VK_N, [ssCtrl]);
  FMenu.AddItem('Save the record now', mcSaveRec, VK_S, [ssCtrl]);
  FMenu.AddItem('Delete records...', mcDelRec, VK_DELETE, [ssCtrl]);
  FMenu.AddMenu('View', 'V');
  FMenu.AddItem('Refresh', mcRefresh, VK_F5, []);
  FMenu.AddItem('Allow changes, or look only', mcLookOnly);
  FMenu.AddCheck('Dark', mcDark);
  FMenu.AddMenu('Help', 'H');
  FMenu.AddItem('How to use mkdata', mcHelp, VK_F1, []);
  FMenu.AddItem('About mkdata', mcAbout);
  FStatus := TFlatStatus.Create(Self);
  FStatus.Parent := Self;
  FStatus.RightText := 'mkdata ' + VERSION;

  FStart := NewPage;
  FSide := NewPage;
  FSide.OnPanel := True;
  FSide.OnContext := @SideContext;
  FTabBar := NewPage;
  FContext := TFlatContextMenu.Create(Self);
  FContext.Parent := Self;
  FContext.Visible := False;
  FContext.OnCommand := @ContextCommand;
  FTools := NewPage;
  FLines := NewPage;
  FPaneP := NewPage;
  FValue := NewPage;
  FSql := NewPage;
  FGroupP := NewPage;
  FPanelP := NewPage;
  FRecordP := NewPage;
  FDefP := NewPage;
  FSideHead := NewPage;
  FSideHead.OnPanel := True;
  FShownP := NewPage;
  FShownP.Visible := False;
  FTip := NewPage;
  FTip.Visible := False;
  FGhost := NewPage;
  FGhost.Visible := False;
  FMark := NewPage;
  FMark.Visible := False;
  FMark.Arrow := True;
  FPanelHead := NewPage;

  FGrid := TFlatGrid.Create(Self);
  FGrid.Parent := Self;
  FGrid.Visible := False;
  FGrid.ReadOnly := False;               { the model says which cells can be typed into }
  FGrid.ShowColTitles := False;          { the titles are a frozen row of the model, so that they can carry ▾ }
  FGrid.ShowRowTitles := False;
  FGrid.Model := FModel;
  FGrid.OnSelect := @GridSelected;
  FGrid.OnPicked := @GridPicked;
  FGrid.OnMouseDown := @GridDown;
  FGrid.OnMouseUp := @GridUp;
  FGrid.OnMouseMove := @GridMove;
  FGrid.OnContext := @CellMenu;
  FGrid.OnMouseLeave := @GridLeave;
  FLines.OnHover := @LinesHover;
  FTools.OnHover := @LinesHover;
  FHintTimer := TTimer.Create(Self);
  FHintTimer.Enabled := False;
  FHintTimer.Interval := 600;
  FHintTimer.OnTimer := @HintDue;
  Application.AddOnUserInputHandler(@UserInput);
  FGrid.OnCellButton := @GridButton;
  FGrid.OnCellDblClick := @GridDouble;
  FGrid.OnKeyDown := @GridKey;
  FGrid.OnEdited := @GridEdited;
  FGrid.OnEditorKey := @GridEditorKey;
  FModel.OnCanEdit := @CellTypeable;
  FModel.OnSetText := @CellEdit;

  FSideFind := NewField('find table', nil, @ListFindChanged);
  FPanelFind := NewField('find a column in any table', nil, @ListFindChanged);
  FDefFind := NewField('find a column', nil, @ListFindChanged);
  FFind := NewField('find in table', @FindKey, nil);
  FField := NewField('', @FieldKey, @FieldChanged);
  FField.OnKeyUp := @FieldKeyUp;
  { coming back to it must not mark the whole formula, or the next key would replace it; it is marked where wanted }
  FField.AutoSelect := False;
  FTitleField := NewField('its formula, if left empty', @FieldKey, @FieldChanged);
  FMemo := TMemo.Create(Self);
  FMemo.Parent := Self;
  FMemo.Visible := False;
  FMemo.ScrollBars := ssAutoVertical;
  OnCloseQuery := @MayClose;

  { the first tab is what was just made }
  SetLength(FTabs, 1);
  FTabs[0] := TDataTab.Create;
  FTabs[0].State := FState;
  FTabs[0].Model := FModel;

  LoadSaved;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 30;
  FTimer.OnTimer := @Tick;
  ApplyLook(Dark);
  OnResize := @FormResized;
end;

destructor TDataMain.Destroy;
var
  i: Integer;
begin
  Application.RemoveOnUserInputHandler(@UserInput);
  FTimer.Enabled := False;
  FGrid.Model := nil;
  StoreTab;
  for i := 0 to High(FTabs) do FTabs[i].Free;
  FTabs := nil;
  inherited Destroy;
end;

function TDataMain.ConnectionsFile: string;
begin
  { the list mkcalc shows too; a folder of one's own (the self test) has its own list }
  if SettingsDir <> '' then Result := ConnectionsFileFor(SettingsDir) else Result := SharedConnectionsFile;
end;

procedure TDataMain.LoadSaved;
begin
  FSaved := LoadConnections(ConnectionsFile);
end;

function TDataMain.StartList: TStartList;
var
  i, j, n: Integer;
  c: TDbConn;
begin
  Result := Default(TStartList);
  LoadSaved;                                    { as it is now: mkcalc may have changed it }
  if GetSetting('last.where', '') <> '' then Result.Last := GetSetting('last.title', '');
  SetLength(Result.Names, Length(FSaved));
  SetLength(Result.Kinds, Length(FSaved));
  for i := 0 to High(FSaved) do
  begin
    c := FSaved[i].Conn;
    Result.Names[i] := FSaved[i].Name;
    if c.Kind = skSqlite then Result.Kinds[i] := 'SQLite file  ' + c.Database
    else
    begin
      if c.Kind = skMysql then Result.Kinds[i] := 'MariaDB  ' else Result.Kinds[i] := 'PostgreSQL  ';
      if c.Host = '' then Result.Kinds[i] := Result.Kinds[i] + c.Database + ' on this computer'
      else Result.Kinds[i] := Result.Kinds[i] + c.Database + ' on ' + c.Host;
    end;
  end;
  { the databases of the other tabs, each once: another look at one is a click }
  for i := 0 to High(FTabs) do
    if (i <> FTab) and (FTabs[i].State.Source <> nil) then
    begin
      n := -1;
      for j := 0 to High(Result.Again) do
        if Result.Again[j] = FTabs[i].State.Source.Title then n := j;
      if n >= 0 then continue;
      n := Length(Result.Again);
      SetLength(Result.Again, n + 1);
      SetLength(Result.AgainTab, n + 1);
      Result.Again[n] := FTabs[i].State.Source.Title;
      Result.AgainTab[n] := i;
    end;
  Result.Error := FStartError;
  if FOpening <> nil then Result.Connecting := FOpeningSaved.Name;
end;

procedure TDataMain.FieldChanged(Sender: TObject);
var
  l: TLink;
begin
  if FState.Pane = pnCalc then
  begin
    if (FField.Text = FState.CalcFormula) and (FTitleField.Text = FState.CalcTitle) then exit;
    FState.CalcFormula := FField.Text;
    FState.CalcTitle := FTitleField.Text;
    FState.CalcCursor := CursorBytes;
    FState.Why := '';
    ShowAll;
    exit;
  end;
  if not FSelecting and not FFillField and (FState.Source <> nil) and FState.HasTable and (FState.Pane = pnField)
    and FField.Visible and ChoiceLink(FState, FState.PaneColumn, l) then ChooserFind(FField.Text);
end;

{ unsaved changes are not written to disk: closing asks first }
procedure TDataMain.MayClose(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := Quiet or (FState.Edit = nil) or FState.Edit.Empty or (QuestionDlg('mkdata',
    'A record has changes that are not saved. Close without them?', mtConfirmation, [mrYes, 'Close without them', mrNo, 'Stay'], 0) = mrYes);
end;

procedure TDataMain.ShowHelp;
begin
  { made anew, so that it has the look there is now }
  FreeAndNil(FHelp);
  FHelp := THelpForm.CreateHelp(Self);
  FHelp.Show;
end;

procedure TDataMain.CloseDatabase;
begin
  FAfterCmd := 0;
  FSeek := '';
  FPendingTable := '';
  FOpenedPassword := '';
  FState.CloseSource;
  Caption := 'mkdata';
  FSideFind.Text := '';
  ShowAll;
end;

procedure TDataMain.StartOpen(saved: TDbSaved; const password: string);
begin
  CloseDatabase;
  FreeAndNil(FOpening);
  FStartError := '';
  FOpeningSaved := saved;
  FOpeningSaved.Conn.AppName := 'mkdata';
  FOpeningPassword := password;
  FOpening := TSqlSource.Create(saved.Name, FOpeningSaved.Conn, password);
  ShowAll;
end;

procedure TDataMain.OpenSaved(i: Integer);
var
  password: string;
begin
  FResume := False;
  password := '';
  if not Quiet and not FSaved[i].AskPassword and (FSaved[i].Conn.Kind <> skSqlite) then
    password := SavedPassword(FSaved[i].Conn);
  FKeepPassword := False;
  StartOpen(FSaved[i], password);
end;

procedure TDataMain.OpenFile(const fileName: string);
var
  c: TDbSaved;
begin
  FResume := False;
  c := Default(TDbSaved);
  c.Name := ExtractFileName(fileName);
  c.Conn.Kind := skSqlite;
  c.Conn.Database := ExpandFileName(fileName);
  FKeepPassword := False;
  StartOpen(c, '');
end;

procedure TDataMain.EditConnection(i: Integer);
var
  d: TConnDialog;
  c: TDbSaved;
  was: string;
  k: Integer;
begin
  was := '';
  if i >= 0 then was := FSaved[i].Name;
  d := TConnDialog.Create(Self);
  try
    if i >= 0 then d.Fill(FSaved[i]);
    LoadSaved;                                  { mkcalc may have added one since }
    for k := 0 to High(FSaved) do
      if not SameText(FSaved[k].Name, was) then d.Taken.Add(FSaved[k].Name);
    if d.ShowModal <> mrOk then exit;
    c := d.Read;
    if (was <> '') and (c.Name <> was) and not SameText(c.Name, was) and not Quiet and
      (QuestionDlg('mkdata', 'Rename "' + was + '" to "' + c.Name + '"? mkcalc shows the same list: a query in a ' +
        'workbook that uses the old name will not find it.', mtConfirmation, [mrYes, 'Rename it', mrNo, 'Keep the old name'], 0) <> mrYes) then
      c.Name := was;
    PutConnection(ConnectionsFile, was, c);
    LoadSaved;
    i := ConnectionIndex(FSaved, c.Name);
    if d.Password = '' then OpenSaved(i)
    else
    begin
      FKeepPassword := not c.AskPassword;
      StartOpen(c, d.Password);
    end;
  finally
    d.Free;
  end;
  ShowAll;
end;

procedure TDataMain.ForgetConnection(i: Integer);
var
  gone: TDbSaved;
  k: Integer;
  used: Boolean;
begin
  gone := FSaved[i];
  if not Quiet and (QuestionDlg('mkdata', 'Forget "' + gone.Name + '"? It leaves mkcalc''s list too, and queries in ' +
    'workbooks that use this name will not find it. The database itself is not touched.',
    mtConfirmation, [mrYes, 'Forget it', mrNo, 'Keep it'], 0) <> mrYes) then exit;
  DropConnection(ConnectionsFile, gone.Name);
  LoadSaved;
  { a password another connection uses stays }
  used := False;
  for k := 0 to High(FSaved) do
    if AccountOf(FSaved[k].Conn) = AccountOf(gone.Conn) then used := True;
  if not used and not Quiet then ForgetPassword(gone.Conn);
end;

{ where the choices about links are kept: by database, not by the name it was given here }
function LinkStoreOf(const c: TDbConn): string;
var
  ch: Char;
begin
  if c.Kind = skSqlite then Result := 'sqlite ' + c.Database
  else if c.Kind = skMysql then Result := 'my ' + c.Host + ' ' + IntToStr(c.Port) + ' ' + c.Database
  else Result := 'pg ' + c.Host + ' ' + IntToStr(c.Port) + ' ' + c.Database;
  for ch in ['=', '[', ']', #10, #13] do Result := StringReplace(Result, ch, '_', [rfReplaceAll]);
end;

{ the database being opened has said how it went }
procedure TDataMain.OpenOpened;
var
  i: Integer;
  password, why: string;
  keep: Boolean;
  src: TSqlSource;
begin
  if FOpening.Ready then
  begin
    src := FOpening;
    FOpening := nil;
    if FKeepPassword and not Quiet then
      StorePassword(FOpeningSaved.Conn, 'mkdata: ' + FOpeningSaved.Name, FOpeningPassword, why);
    FOpened := FOpeningSaved;
    FOpenedPassword := FOpeningPassword;
    FOpeningPassword := '';
    FState.Open(src);
    FLinkStore := LinkStoreOf(FOpeningSaved.Conn);
    FWhere := '';
    for i := 0 to High(FSaved) do
      if FSaved[i].Name = FOpeningSaved.Name then FWhere := 'conn:' + FSaved[i].Name;
    if (FWhere = '') and (FOpeningSaved.Conn.Kind = skSqlite) then FWhere := 'file:' + FOpeningSaved.Conn.Database;
    LoadLinks;
    if FResume then Resume;
    if FPendingTable <> '' then
    begin
      if src.HasTable(FPendingTable) then FState.OpenTable(FPendingTable);
      FPendingTable := '';
    end;
    Caption := 'mkdata — ' + FOpeningSaved.Name;
    ShowAll;
  end
  else if FOpening.Failure <> '' then
  begin
    FStartError := FOpening.Failure;
    if FOpening.NeedPassword and (FOpeningPassword = '') then FStartError := FOpeningSaved.Name + ' needs a password.';
    keep := FOpening.NeedPassword and (FOpeningSaved.Conn.Kind <> skSqlite) and not Quiet;
    FreeAndNil(FOpening);
    ShowAll;
    if keep then
    begin
      FTimer.Enabled := False;
      try
        why := '';
        if FOpeningPassword <> '' then why := 'The server did not take the password.';
        if AskForPassword(FOpeningSaved.Name, why, KeyringAvailable and not FOpeningSaved.AskPassword, password, keep) then
        begin
          FKeepPassword := keep;
          StartOpen(FOpeningSaved, password);
        end;
      finally
        FTimer.Enabled := True;
      end;
    end;
  end;
end;

procedure TDataMain.Tick(Sender: TObject);
var
  what: TPumped;
  src: TSqlSource;
  busy: Boolean;
begin
  if FOpening <> nil then
  begin
    FOpening.Pump;
    OpenOpened;
    exit;
  end;
  if not (FState.Source is TSqlSource) then exit;
  src := TSqlSource(FState.Source);
  what := src.Pump;
  CheckReport;
  if FState.Source <> src then exit;
  busy := src.BusyMs > 500;
  if (what = puNothing) and (busy = FWasBusy) then exit;
  FWasBusy := busy;
  if what = puAll then
  begin
    KeepScroll;
    FState.Clamp;
    Seek;
    if FGuessOp and (FState.Pane = pnFilter) then OpenFilter(FState.PaneRef);
    ShowAll;
  end
  else
  begin
    FGrid.DiscardBitmap;
    if FState.HasTable then ShowSelection;
  end;
end;

procedure TDataMain.ApplyLook(ADark: Boolean);
var
  e: TEdit;
begin
  ApplyThemeColors(ADark);
  Color := Theme.Bg;
  { a field stands out from its ground: light on the bars, darker on the page }
  FMemo.Color := Theme.Panel;
  FMemo.Font.Color := Theme.Text;
  for e in [FSideFind, FPanelFind, FDefFind, FFind, FField, FTitleField] do
  begin
    if (e = FFind) or (e = FDefFind) then e.Color := Theme.Panel else e.Color := Theme.Bg;
    TPanel(e.Parent).Color := e.Color;
    e.Font.Color := Theme.Text;
  end;
  FMenu.SetChecked(mcDark, ADark);
  FMenu.ApplyTheme;
  FStatus.DiscardBitmap;        { it keeps its picture until told }
  FGrid.DiscardBitmap;
  ShowAll;
end;

procedure TDataMain.ShowAll;
var
  table: Boolean;
begin
  table := FState.HasTable;
  if table and (FFind.TextHint <> 'find in ' + TableLabel(FState.Source, FState.View.Table)) then
    FFind.TextHint := 'find in ' + TableLabel(FState.Source, FState.View.Table);
  { not while something is being typed there }
  if table and (FFind.Text <> FState.View.AnyText) and not FFind.Focused then FFind.Text := FState.View.AnyText;
  if not (FState.Pane in [pnFilter, pnSaveView, pnField, pnCalc]) then FField.Text := '';
  { what is being typed belongs to the tab: the boxes are filled when another tab comes.  Never while one types in
    the same tab: a key's effect can arrive after the next key, and writing back would undo it }
  if (FState.Pane = pnCalc) and (FCalcShown <> FState) then
  begin
    FCalcShown := FState;
    if FField.Text <> FState.CalcFormula then FField.Text := FState.CalcFormula;
    if FTitleField.Text <> FState.CalcTitle then FTitleField.Text := FState.CalcTitle;
  end;
  FSelecting := True;
  try
    FModel.Reload;
    Relayout;
    if table and (FState.Rows.Count > 0) then
    begin
      FGrid.TopRow := FState.TopRow;
      FGrid.LeftCol := FState.LeftCol;
      FGrid.SelectCell(FState.Row + 1, FState.Col);
      FGrid.ShowCell(FState.Row + 1, FState.Col);
    end;
  finally
    FSelecting := False;
  end;
  FGrid.DiscardBitmap;
  FillField;
  Remember;
end;

procedure TDataMain.ShowSelection;
begin
  BuildValue(FValue, FState);
  BuildSql(FSql, FState);
  FStatus.LeftText := StatusText(FState);
  { the line for messages comes and goes }
  if FGrid.Visible and ((FValue.Count > 0) <> FValue.Visible) and not FSelecting then Relayout;
end;

{ a box about to be put away gives up the keys first: on Windows they go on to another box otherwise, and
  Ctrl+Delete or Ctrl+Z then act on its text }
procedure TDataMain.LetGo(c: TWinControl);
begin
  if ActiveControl <> c then exit;
  { never to nobody: the first box would take them then.  The tool bar takes no typing }
  if (c <> FGrid) and FGrid.CanFocus then FGrid.SetFocus
  else if FTools.CanFocus then FTools.SetFocus
  else ActiveControl := nil;
end;

{ the pane, at a place: full width under the query lines, or narrow and dropped down over the rows }
procedure TDataMain.PlacePane(x, y, wide, tallest: Integer);
var
  field, memo, title: TRect;
  h: Integer;

  procedure PutField(e: TEdit; fx, fy, cw, ch: Integer; show: Boolean);
  begin
    if show then e.Parent.SetBounds(fx, fy, Max(1, cw), Max(1, ch))
    else LetGo(e);
    e.Parent.Visible := show;
    if show then e.SetBounds(S_(8), (ch - e.Height) div 2, Max(1, cw - S_(14)), e.Height);
    e.Visible := show;
  end;

begin
  FPaneP.Visible := FState.HasTable and (FState.Source <> nil) and (FState.Pane <> pnNone);
  field := Rect(0, 0, 0, 0);
  memo := Rect(0, 0, 0, 0);
  title := Rect(0, 0, 0, 0);
  if FPaneP.Visible then
  begin
    FPaneP.SetBounds(x, y, Max(1, wide), S_(30));
    if FState.Pane in [pnField, pnConflict, pnDelete, pnAllow] then BuildEditPane(FPaneP, FState, field, memo)
    else BuildPane(FPaneP, FState, field, title);
    { the panes of changing are the thing one is doing: they get more room }
    if FState.Pane in [pnField, pnConflict, pnDelete, pnAllow] then h := Min(FPaneP.ContentHeight + S_(4), tallest * 3 div 2)
    else h := Min(FPaneP.ContentHeight + S_(8), tallest);
    FPaneP.Height := h;
    FPaneP.Done;
    FPaneP.BringToFront;
  end;
  PutField(FField, x + field.Left, y + field.Top, field.Width, field.Height, FPaneP.Visible and (field.Width > 0));
  PutField(FTitleField, x + title.Left, y + title.Top, title.Width, title.Height, FPaneP.Visible and (title.Width > 0));
  if FPaneP.Visible and (memo.Width > 0) then FMemo.SetBounds(x + memo.Left, y + memo.Top, memo.Width, memo.Height);
  if not (FPaneP.Visible and (memo.Width > 0)) then LetGo(FMemo);
  FMemo.Visible := FPaneP.Visible and (memo.Width > 0);
  if FPaneP.Visible then
  begin
    FField.Parent.BringToFront;
    FTitleField.Parent.BringToFront;
    FMemo.BringToFront;
  end;
end;

{ where the button of a command stands on the query lines, in the window }
function TDataMain.UnderButton(cmd, wide: Integer): TPoint;
var
  i: Integer;
begin
  { below the lines, so that what is in effect stays in view; along, at its button }
  Result := Point(FLines.Left + S_(8), FLines.Top + FLines.Height);
  for i := 0 to FLines.Count - 1 do
    if (FLines.Items[i].Cmd = cmd) and (FLines.Items[i].Kind = ikButton) then
    begin
      Result.X := FLines.Left + FLines.Items[i].R.Left;
      break;
    end;
  Result.X := Max(0, Min(Result.X, ClientWidth - wide - S_(8)));
end;

{ the columns, the filter and the sort: dropped down under their buttons, over the rows, and there until shut }
procedure TDataMain.PlaceDrops(x0, bottom: Integer; dropped, onTable: Boolean);
var
  at: TPoint;
  wide, h, i, half: Integer;
  r: TRect;
  columns, split: Boolean;
begin
  columns := onTable and FState.PanelOpen;
  split := dropped and (FState.Pane in [pnPickColumn, pnFilter, pnPickSort, pnSort]);
  FPanelHead.Visible := columns or split;
  FPanelP.Visible := columns;
  FShownP.Visible := columns or split;
  FPanelFind.Parent.Visible := columns;
  FPanelFind.Visible := columns;
  if columns then
  begin
    wide := Min(S_(620), ClientWidth - x0 - S_(16));
    half := wide * 42 div 100;
    at := UnderButton(cmPanel, wide);
    FPanelHead.Framed := True;
    FPanelP.Framed := True;
    FShownP.Framed := True;
    FPanelHead.SetBounds(at.X, at.Y, wide, S_(66));
    BuildPanelHead(FPanelHead, 'COLUMNS');
    FShownP.SetBounds(at.X, at.Y + S_(66), half, S_(30));
    BuildShown(FShownP, FState, Trim(FPanelFind.Text));
    FPanelP.SetBounds(at.X + half, at.Y + S_(66), wide - half, S_(30));
    BuildPanel(FPanelP, FState, Trim(FPanelFind.Text));
    { both as long as the longer needs, as far as there is room; each scrolls by itself }
    h := Max(FPanelP.ContentHeight, FShownP.ContentHeight) + S_(10);
    h := Max(S_(60), Min(h, bottom - at.Y - S_(66) - S_(4)));
    FPanelP.Height := h;
    FShownP.Height := h;
    FPanelP.Done;
    FShownP.Done;
    FPanelFind.Parent.SetBounds(at.X + S_(10), at.Y + S_(32), wide - S_(20), S_(26));
    FPanelFind.SetBounds(S_(8), (S_(26) - FPanelFind.Height) div 2, wide - S_(34), FPanelFind.Height);
    FPanelHead.BringToFront;
    FPanelP.BringToFront;
    FShownP.BringToFront;
    FPanelFind.Parent.BringToFront;
  end;
  if not dropped then exit;
  FPaneP.Framed := True;
  wide := Min(S_(520), ClientWidth - x0 - S_(16));
  at := UnderButton(cmAddFilter, wide);
  if FState.Pane = pnColumnMenu then
  begin
    wide := S_(240);
    at := Point(FGrid.Left, FGrid.Top + S_(28));
    for i := 0 to High(FState.View.Columns) do
      if SameRef(FState.View.Columns[i], FState.PaneRef) and FGrid.CellRect(0, i, r) then
        at := Point(FGrid.Left + r.Left, FGrid.Top + r.Bottom);
    at.X := Max(0, Min(at.X, ClientWidth - wide - S_(8)));
  end;
  if not split then
  begin
    PlacePane(at.X, at.Y, wide, bottom - at.Y - S_(4));
    exit;
  end;
  { the filter and the sort are laid out as the columns are: a title with its ×, what is in effect, what to add }
  wide := Min(S_(620), ClientWidth - x0 - S_(16));
  half := wide * 42 div 100;
  if FState.Pane in [pnPickSort, pnSort] then at := UnderButton(cmAddSort, wide)
  else at := UnderButton(cmAddFilter, wide);
  FPanelHead.Framed := True;
  FShownP.Framed := True;
  FPanelHead.SetBounds(at.X, at.Y, wide, S_(40));
  if FState.Pane in [pnPickSort, pnSort] then BuildPanelHead(FPanelHead, 'SORT')
  else BuildPanelHead(FPanelHead, 'FILTER');
  FShownP.SetBounds(at.X, at.Y + S_(40), half, S_(30));
  BuildInEffect(FShownP, FState);
  PlacePane(at.X + half, at.Y + S_(40), wide - half, bottom - at.Y - S_(44));
  h := Max(FPaneP.ContentHeight, FShownP.ContentHeight) + S_(10);
  h := Max(S_(60), Min(h, bottom - at.Y - S_(44)));
  FPaneP.Height := h;
  FShownP.Height := h;
  FPaneP.Done;
  FShownP.Done;
  FPanelHead.BringToFront;
  FShownP.BringToFront;
end;

{ a press anywhere else shuts what is dropped down.  Only the controls are hidden: laying out anew now would move what
  is being pressed on }
procedure TDataMain.UserInput(Sender: TObject; Msg: Cardinal);
var
  c: TControl;
begin
  if (Msg = LM_LBUTTONDOWN) or (Msg = LM_RBUTTONDOWN) or (Msg = LM_MOUSEWHEEL) then HideTip;
  if (Msg <> LM_LBUTTONDOWN) and (Msg <> LM_RBUTTONDOWN) then exit;
  FDismissed := False;
  if not (FState.PanelOpen or (FState.Pane in DropPanes)) then exit;
  if not (Sender is TControl) or (GetParentForm(TControl(Sender)) <> Self) then exit;
  c := TControl(Sender);
  while c <> nil do
  begin
    if (c = FShownP) or (c = FPaneP) or (c = FPanelP) or (c = FPanelHead) or (c = FLines) or (c = FField.Parent) or (c = FPanelFind.Parent) then exit;
    c := c.Parent;
  end;
  if FState.PanelOpen then
  begin
    FState.PanelOpen := False;
    FPanelHead.Visible := False;
    FPanelP.Visible := False;
    FShownP.Visible := False;
    FPanelFind.Parent.Visible := False;
  end;
  { the button that dropped it down is no longer lit; the lines keep their height }
  if FState.Pane in DropPanes then
  begin
    FState.Pane := pnNone;
    FPaneP.Visible := False;
    FPanelHead.Visible := False;
    FShownP.Visible := False;
    LetGo(FField);
    FField.Parent.Visible := False;
  end;
  BuildLines(FLines, FState);
  FLines.Done;
  FDismissed := True;
end;

procedure TDataMain.Relayout;
var
  menuH, statusH, y0, bottom, x0, right, sideW, panelW, h, toolsH, sqlH, valueH, w, i, fieldY, fieldW, total: Integer;
  has, onTable, started, dropped: Boolean;

  procedure Place(c: TControl; x, y, cw, ch: Integer; show: Boolean);
  begin
    if show then c.SetBounds(x, y, Max(1, cw), Max(1, ch));
    c.Visible := show;
  end;

  procedure PutField(e: TEdit; x, y, cw, ch: Integer; show: Boolean);
  begin
    Place(e.Parent, x, y, cw, ch, show);
    if show then e.SetBounds(S_(8), (ch - e.Height) div 2, Max(1, cw - S_(14)), e.Height);
    e.Visible := show;
  end;

begin
  if FSql = nil then exit;
  w := ClientWidth;
  menuH := S_(28);
  statusH := S_(26);
  started := FState.Source <> nil;
  { the tabs stand beside the menu, so that the rows lose no height to them }
  if started or (Length(FTabs) > 1) then
  begin
    FMenu.SetBounds(0, 0, S_(330), menuH);
    FTabBar.SetBounds(S_(330), 0, Max(1, w - S_(330)), menuH);
    FTabBar.Visible := True;
    BuildTabs;
  end
  else
  begin
    FMenu.SetBounds(0, 0, w, menuH);
    FTabBar.Visible := False;
  end;
  FStatus.SetBounds(0, ClientHeight - statusH, w, statusH);
  FStatus.LeftText := StatusText(FState);
  y0 := menuH;
  bottom := ClientHeight - statusH;
  has := started and FState.HasTable;
  onTable := has and (FState.Face = faTable);

  Place(FStart, 0, y0, w, bottom - y0, not started);
  if not started then BuildStart(FStart, StartList);

  sideW := S_(196);
  Place(FSideHead, 0, y0, sideW, S_(62), started);
  Place(FSide, 0, y0 + S_(62), sideW, bottom - y0 - S_(62), started);
  PutField(FSideFind, S_(8), y0 + S_(32), sideW - S_(16), S_(26), started);
  x0 := sideW;

  right := w;
  if started then
  begin
    BuildSideHead(FSideHead, FState);
    BuildSide(FSide, FState, Trim(FSideFind.Text));
  end;

  toolsH := S_(42);
  Place(FTools, x0, y0, right - x0, toolsH, started);
  { the find field stands at the end of the tools, or on a line of its own when they fill it }
  h := 0;
  fieldY := y0 + S_(8);
  fieldW := 0;
  if started then
  begin
    BuildTools(FTools, FState);
    for i := 0 to FTools.Count - 1 do h := Max(h, FTools.Items[i].R.Right);
    toolsH := Max(toolsH, FTools.ContentHeight + S_(6));
    fieldW := Min(S_(340), right - x0 - h - S_(20));
    if onTable or (has and (FState.Face = faDefinition)) then
      if fieldW < S_(110) then           { "find in …" still fits }
      begin
        fieldW := S_(230);
        fieldY := y0 + toolsH;
        Inc(toolsH, S_(32));
      end;
    FTools.Height := toolsH;
    FTools.Done;
  end;
  PutField(FFind, right - fieldW - S_(8), fieldY, fieldW, S_(26), onTable);
  PutField(FDefFind, right - fieldW - S_(8), fieldY, fieldW, S_(26), has and (FState.Face = faDefinition));
  Inc(y0, toolsH);

  Place(FLines, x0, y0, right - x0, S_(30), started);
  if started then
  begin
    total := 0;
    if onTable then
      for i := 0 to FModel.ColCount - 1 do Inc(total, S_(FModel.ColWidth(i)));
    FState.MoreRight := total > right - x0 - S_(12);
    BuildLines(FLines, FState);
    h := FLines.ContentHeight;
    if not has then h := bottom - y0;
    FLines.Height := h;
    Inc(y0, h);
  end;

  dropped := has and (FState.Pane in DropPanes);
  if not dropped then
  begin
    FPaneP.Framed := False;
    PlacePane(x0, y0, right - x0, (bottom - y0) div 2);
    if FPaneP.Visible then Inc(y0, FPaneP.Height);
  end;

  if FState.SqlTall then sqlH := S_(130) else sqlH := S_(28);
  Place(FSql, x0, bottom - sqlH, right - x0, sqlH, has);
  if has then
  begin
    BuildSql(FSql, FState);
    Dec(bottom, sqlH);
  end;

  { a line for what must be seen, only when there is something }
  valueH := 0;
  if onTable then
  begin
    FValue.SetBounds(x0, bottom - S_(32), right - x0, S_(32));
    BuildValue(FValue, FState);
    if FValue.Count > 0 then valueH := S_(32);
  end;
  Place(FValue, x0, bottom - valueH, right - x0, valueH, valueH > 0);
  Dec(bottom, valueH);

  if not onTable then LetGo(FGrid);
  Place(FGrid, x0 + S_(8), y0, right - x0 - S_(12), bottom - y0, onTable);
  Place(FRecordP, x0, y0, right - x0, bottom - y0, has and (FState.Face = faRecord));
  Place(FDefP, x0, y0, right - x0, bottom - y0, has and (FState.Face in [faDefinition, faLinks]));
  Place(FGroupP, x0, y0, right - x0, bottom - y0, has and (FState.Face = faGroup));
  if FGroupP.Visible then BuildGroups(FGroupP, FState);
  if FRecordP.Visible then
    if (FState.Edit <> nil) and FState.Edit.IsNew then BuildNewRecord(FRecordP, FState)
    else BuildRecord(FRecordP, FState);
  if FDefP.Visible then BuildBelow;
  PlaceDrops(x0, bottom, dropped, onTable);
end;

procedure TDataMain.FormResized(Sender: TObject);
begin
  ShowAll;
end;

procedure TDataMain.ListFindChanged(Sender: TObject);
begin
  if Sender = FSideFind then
  begin
    if FState.Source <> nil then BuildSide(FSide, FState, Trim(FSideFind.Text));
  end
  else if Sender = FPanelFind then
  begin
    if FState.PanelOpen then BuildPanel(FPanelP, FState, Trim(FPanelFind.Text));
  end
  else if FDefP.Visible then BuildBelow;
end;

procedure TDataMain.GridSelected(Sender: TObject);
begin
  if FSelecting or not FState.HasTable then exit;
  if FState.Source <> nil then FState.Source.ExportSaid := '';
  FState.Why := '';
  if (FGrid.Row > 0) and (FGrid.Row <= FState.Rows.Count) then FState.Row := FGrid.Row - 1;
  if (FGrid.Col >= 0) and (FGrid.Col < Length(FState.View.Columns)) then FState.Col := FGrid.Col;
  LeftRow;
  ShowSelection;
end;

procedure TDataMain.GridDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDownX := X;
  FDownY := Y;
end;

{ a click on a title sorts: upwards, downwards, the usual order.  A click on the › of a cell opens what it leads to }
procedure TDataMain.GridPicked(Sender: TObject);
var
  r: TRect;
  s: string;
  i, n: Integer;
begin
  if FSelecting or not FState.HasTable then exit;
  { pressing on the rows to shut a drop-down does not also follow a link or sort }
  if FDismissed then
  begin
    FDismissed := False;
    exit;
  end;
  if FGrid.Row <> 0 then
  begin
    s := FModel.CellText(FGrid.Row, FGrid.Col);
    if (Length(s) >= Length('›')) and (Copy(s, Length(s) - Length('›') + 1, MaxInt) = '›') and FGrid.CellRect(FGrid.Row, FGrid.Col, r)
      and (FDownX >= r.Right - S_(20)) and (FDownX < r.Right) then OpenCell;
    exit;
  end;
  if (FState.Edit <> nil) and not FState.Edit.Empty then
  begin
    SaveEdit;
    if FState.Edit <> nil then exit;
  end;
  { a title dragged into a gap between others moves it; pressed and let go in place, it sorts }
  if Abs(FUpX - FDownX) > S_(6) then
  begin
    for n := 0 to High(FState.View.Columns) do
      if FGrid.CellRect(0, n, r) and (FDownX >= r.Left) and (FDownX < r.Right) then
      begin
        i := DropSlot(FUpX);
        if i > n then Dec(i);
        FState.Col := n;
        FState.MoveColumn(n, i);
        ShowAll;
        exit;
      end;
    exit;
  end;
  FState.Col := FGrid.Col;
  FState.CycleSort(FState.View.Columns[FGrid.Col]);
  ShowAll;
end;

procedure TDataMain.GridButton(Sender: TObject; r, c: Integer);
begin
  if r <> 0 then exit;
  FState.Pane := pnColumnMenu;
  FState.PaneRef := FState.View.Columns[c];
  FState.Why := '';
  ShowAll;
end;

procedure TDataMain.OpenCell;
var
  ref: TColRef;
  l: TLink;
begin
  if not FState.HasTable or (FState.Rows.Count = 0) then exit;
  KeepScroll;
  ref := FState.View.Columns[FState.Col];
  if (ref.Summary = suCount) and (FState.Rows.Value(FState.Row, FState.Col).Text <> '0') then
    FState.OpenRelated(FState.Row, ref.Path)
  else if FState.LinkAt(ref, l) and (FState.Rows.Value(FState.Row, FState.Col).State <> dsNull) then
    FState.OpenRecordAt(l, FState.Row)
  else exit;
  ShowAll;
end;

{ a double click opens the row as a record.  A value is changed by typing, F2 or the right-click menu, or in the record }
procedure TDataMain.GridDouble(Sender: TObject; r, c: Integer);
begin
  if (r <= 0) or FGrid.Editing then exit;
  { the grid goes on to edit the cell that was double-clicked: not now }
  FGrid.ReadOnly := True;
  Application.QueueAsyncCall(@OpenRowRecord, 0);
end;

procedure TDataMain.OpenRowRecord(Data: PtrInt);
var
  item: TPageItem;
begin
  FGrid.ReadOnly := False;
  item := Default(TPageItem);
  if FState.HasTable and (FState.Face = faTable) then Act(cmFaceRecord, item);
end;

procedure TDataMain.GridKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if (Key = VK_RETURN) and (Shift = []) then
  begin
    Key := 0;
    OpenCell;
  end
  else if (Key = VK_F2) and (Shift = []) and not FGrid.Editing then
  begin
    Key := 0;
    EditCellNow;
  end
  else if (Key = VK_DELETE) and (Shift = []) then Key := 0;
end;

procedure TDataMain.FindKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    Key := 0;
    if (FState.Edit <> nil) and not FState.Edit.Empty then
    begin
      SaveEdit;
      if FState.Edit <> nil then exit;
    end;
    FState.Pane := pnNone;
    FState.FindText(FFind.Text);
    ShowAll;
  end;
end;

procedure TDataMain.OpenFilter(const ref: TColRef);
var
  i: Integer;
  more, pending: Boolean;
begin
  FGuessOp := False;
  FState.PanelOpen := False;
  FState.Pane := pnFilter;
  FState.PaneRef := ref;
  FState.Why := '';
  i := FState.FilterOn(ref);
  if i >= 0 then
  begin
    FState.PaneOp := FState.View.Filter[i].Op;
    if FState.PaneOp = foIs then FState.PaneOp := foOneOf;
  end
  else
  begin
    { a list to tick when there are few values, else a field to type in }
    FState.Source.ValueList(FState.View, ref, 50, more, pending);
    FGuessOp := pending;
    if not more then FState.PaneOp := foOneOf
    else if RefKind(FState.Source, FState.View.Table, ref) = dkText then FState.PaneOp := foContains
    else FState.PaneOp := foIs;
  end;
end;

function TDataMain.CursorBytes: Integer;
begin
  Result := Length(UTF8Encode(Copy(UTF8Decode(FField.Text), 1, FField.SelStart)));
end;

{ the cursor moved without the text changing: the hint goes with it }
procedure TDataMain.FieldKeyUp(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if FState.Pane <> pnCalc then exit;
  if (FState.CalcCursor = CursorBytes) and (FState.CalcFormula = FField.Text) then exit;
  FState.CalcFormula := FField.Text;
  FState.CalcCursor := CursorBytes;
  ShowAll;
end;

{ at the cursor; wholeWord: in place of the word being typed }
procedure TDataMain.PutInFormula(const what: string; wholeWord: Boolean);
var
  s, word_: string;
  here, inside, from: Integer;
begin
  if FState.Pane <> pnCalc then exit;
  s := FState.CalcFormula;
  here := EnsureRange(FState.CalcCursor, 0, Length(s));
  from := here + 1;
  if wholeWord then CalcAt(s, here, inside, from, word_);
  Delete(s, from, here - from + 1);
  Insert(what, s, from);
  FState.CalcFormula := s;
  FState.CalcCursor := from - 1 + Length(what);
  FState.Why := '';
  FField.Text := s;
  FField.SelStart := Length(UTF8Decode(Copy(s, 1, FState.CalcCursor)));
end;

procedure TDataMain.ShowFuncs;
var
  inside, from: Integer;
  word_: string;
begin
  if FFuncs = nil then FFuncs := TFuncForm.CreateFuncs(Self, @FuncPicked);
  CalcAt(FState.CalcFormula, FState.CalcCursor, inside, from, word_);
  { a word already typed is what is looked for }
  if (Length(SearchFuncs(word_)) = 0) or (FState.Source.ColumnIndex(FState.View.Table, word_) >= 0) then word_ := '';
  FFuncs.Open(word_);
end;

procedure TDataMain.FuncPicked(index: Integer);
var
  inside, from: Integer;
  word_: string;
  found: TIntegerDynArray;
  replacing: Boolean;
  i: Integer;
begin
  if (FState.Pane <> pnCalc) or not FState.HasTable then exit;
  CalcAt(FState.CalcFormula, FState.CalcCursor, inside, from, word_);
  { the word typed so far was the search: the function takes its place }
  replacing := False;
  if word_ <> '' then
  begin
    found := SearchFuncs(word_);
    for i := 0 to High(found) do replacing := replacing or (found[i] = index);
  end;
  if Func(index).Most = 0 then PutInFormula(Func(index).Name + '()', replacing)
  else PutInFormula(Func(index).Name + '(', replacing);
  ShowAll;
  if FField.Visible and FField.CanFocus then
  begin
    FField.SetFocus;
    FField.SelStart := Length(UTF8Decode(Copy(FState.CalcFormula, 1, FState.CalcCursor)));
  end;
end;

procedure TDataMain.FieldKey(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  words: TStringArray;
  a, b: TDbValue;
begin
  if (FState.Pane = pnCalc) and (((Key = VK_F4) and (Shift = [])) or ((Key = VK_SPACE) and (Shift = [ssCtrl]))) then
  begin
    Key := 0;
    FState.CalcCursor := CursorBytes;
    ShowFuncs;
    exit;
  end;
  if Key <> VK_RETURN then exit;
  Key := 0;
  if FState.Pane = pnField then
  begin
    { in a list to choose from, Enter takes the first }
    if (FState.Chooser <> nil) then Choose(0) else FieldOk;
    ShowAll;
    exit;
  end;
  if FState.Pane = pnCalc then
  begin
    FState.SaveCalc;
    ShowAll;
    exit;
  end;
  if FState.Pane = pnSaveView then SaveNamedView
  else if Trim(FField.Text) = '' then FState.SetFilter(FState.PaneRef, FState.PaneOp, [])
  else if FState.PaneOp = foBetween then
  begin
    words := Trim(FField.Text).Split(' ', TStringSplitOptions.ExcludeEmpty);
    if Length(words) <> 2 then FState.Why := 'Between needs two values, a space between them'
    else if FState.CheckText(FState.PaneRef, words[0], a) and FState.CheckText(FState.PaneRef, words[1], b) then
      FState.SetFilter(FState.PaneRef, foBetween, [a, b]);
  end
  else if FState.PaneOp in [foContains, foNotContains, foStarts] then
    FState.SetFilter(FState.PaneRef, FState.PaneOp, [DbValue(FField.Text)])
  else if FState.CheckText(FState.PaneRef, FField.Text, a) then
    FState.SetFilter(FState.PaneRef, FState.PaneOp, [a]);
  ShowAll;
end;

function TDataMain.ViewsFile: string;
begin
  Result := ExtractFilePath(ConnectionsFile) + 'views.json';
end;

procedure TDataMain.SaveNamedView;
var
  wanted, known: string;
begin
  wanted := Trim(FField.Text);
  if wanted = '' then
  begin
    FState.Why := 'Give it a name';
    exit;
  end;
  { another view's wanted is not written over by accident }
  for known in FState.ViewNames do
    if (known = wanted) and (wanted <> FState.SavedName) then
    begin
      FState.Why := 'There is already a view called "' + wanted + '": open it to change it, or take another name';
      exit;
    end;
  FState.SavedName := wanted;
  FState.SavedBody := ViewText(FState.View);
  SaveView(ViewsFile, FLinkStore, wanted, FState.SavedBody);
  FState.ViewNames := SavedNames(ViewsFile, FLinkStore);
  FState.Pane := pnNone;
  FState.Why := '';
end;

{ the page under the tools when it is not the rows }
procedure TDataMain.BuildBelow;
begin
  if FState.Face = faLinks then BuildLinksPage(FDefP, FState)
  else BuildDefinition(FDefP, FState, Trim(FDefFind.Text));
end;

{ what is on the screen, kept so that the start screen can offer it again.  Rows reached from one record are not: the
  record may be gone }
procedure TDataMain.Remember;
var
  now, said: string;
begin
  if (FState.Source = nil) or not FState.HasTable or (FWhere = '') or (FState.View.FromTable <> '') then exit;
  if FWhere = 'shop' then said := 'the sample shop'
  else if Copy(FWhere, 1, 5) = 'file:' then said := ExtractFileName(Copy(FWhere, 6, MaxInt))
  else said := Copy(FWhere, 6, MaxInt);
  if FState.SavedName <> '' then said := FState.SavedName + ' in ' + said
  else said := TableLabel(FState.Source, FState.View.Table) + ' in ' + said;
  now := FWhere + #10 + said + #10 + FState.SavedName + #10 + ViewText(FState.View);
  if now = FRemembered then exit;
  FRemembered := now;
  PutSetting('last.where', FWhere);
  PutSetting('last.title', said);
  PutSetting('last.saved', FState.SavedName);
  PutSetting('last.view', ViewText(FState.View));
end;

{ the database is open: show the view that was on the screen }
procedure TDataMain.Resume;
var
  said, kept: string;
begin
  FResume := False;
  said := GetSetting('last.saved', '');
  FState.ShowSaved(said, GetSetting('last.view', ''));
  { it may have been changed and not saved: the dot says so, as it did }
  if said = '' then exit;
  kept := SavedText(ViewsFile, FLinkStore, said);
  if kept = '' then FState.SavedName := '' else FState.SavedBody := kept;
end;

procedure TDataMain.Continue_;
var
  where: string;
  i: Integer;
begin
  where := GetSetting('last.where', '');
  if where = 'shop' then
  begin
    FState.Open(TMemSource.Create);
    FLinkStore := 'sample';
    FWhere := 'shop';
    LoadLinks;
    Resume;
    exit;
  end;
  if Copy(where, 1, 5) = 'file:' then
  begin
    OpenFile(Copy(where, 6, MaxInt));
    FResume := True;
    exit;
  end;
  for i := 0 to High(FSaved) do
    if 'conn:' + FSaved[i].Name = where then
    begin
      OpenSaved(i);
      FResume := True;
      exit;
    end;
  FStartError := 'That database is no longer in your list.';
end;

procedure TDataMain.LoadLinks;
begin
  { a database is looked at only, until changes are allowed for it; the made-up shop can do no harm }
  if FLinkStore = 'sample' then FState.Source.AllowChanges(GetSetting(FLinkStore + '.write', '1') = '1')
  else FState.Source.AllowChanges(GetSetting(FLinkStore + '.write', '0') = '1');
  FState.ViewNames := SavedNames(ViewsFile, FLinkStore);
  FState.LoadLinkChoices(GetSetting(FLinkStore + '.links.used', ''), GetSetting(FLinkStore + '.links.refused', ''));
  FState.ShutSchemas.DelimitedText := GetSetting(FLinkStore + '.shut', '');
end;

procedure TDataMain.SaveLinks;
begin
  PutSetting(FLinkStore + '.links.used', FState.UsedLinkKeys);
  PutSetting(FLinkStore + '.links.refused', FState.RefusedKeys);
end;

procedure TDataMain.KeepScroll;
begin
  if not FGrid.Visible or FState.Rows.Loading then exit;
  FState.TopRow := FGrid.TopRow;
  FState.LeftCol := FGrid.LeftCol;
end;

procedure TDataMain.PageItem(Page: TPage; const Item: TPageItem);
begin
  if Item.WhyNot <> '' then
  begin
    { why it cannot be done, where one is looking }
    FState.Why := Item.WhyNot;
    if (FState.Source <> nil) and FState.HasTable then ShowAll
    else FStatus.LeftText := Item.WhyNot;
    exit;
  end;
  Act(Item.Cmd, Item);
end;

procedure TDataMain.Act(Cmd: Integer; const Item: TPageItem);
var
  l: TLink;
  v: TDbValue;
  path: TLinkPath;
  key: string;
  lines: TGroupLines;
  more, pending: Boolean;
  why: string;
  at: Integer;

  procedure Toggle(list: TStringList; const s: string; present: Boolean);
  var
    j: Integer;
  begin
    j := list.IndexOf(s);
    if present and (j < 0) then list.Add(s);
    if not present and (j >= 0) then list.Delete(j);
  end;

begin
  case Cmd of
    cmTab: begin SelectTab(Item.N); exit; end;
    cmTabClose: begin CloseTab(Item.N); exit; end;
    cmTabNew: begin NewTab; exit; end;
    cmTabMove: begin MoveTab(Item.N, Item.DropAt); exit; end;
    cmSameDb: begin OpenAgain(Item.N, ''); exit; end;
  end;
  KeepScroll;
  FState.Why := '';
  { a calculated column is typed into the pane: the list it was asked from makes way }
  if Cmd = cmCalc then FState.PanelOpen := False;
  if (FState.Source <> nil) and EditAct(Cmd, Item) then
  begin
    ShowAll;
    exit;
  end;
  { what looks elsewhere saves the record first, and is done when that has worked }
  if (FState.Source <> nil) and FState.HasTable and (Cmd in [cmTable, cmBack, cmRefresh, cmFaceDef, cmToggleRef, cmRemoveFilter,
    cmRemoveSort, cmFlipSort, cmClearSort, cmMoveSort, cmSortUp, cmSortDown, cmSortColumn, cmSortWay, cmTickValue, cmDateWords,
    cmOnly, cmNot, cmOnlyWith, cmOpenLink, cmOpenRows, cmOpenView, cmDefTable, cmLinks, cmLinkByHand, cmPrev, cmNext,
    cmUseLink, cmDropLink, cmOneRow, cmFaceGroup, cmExport, cmCalc, cmCalcSave]) then
    if not ReadyToLeave(Cmd, Item) then exit;
  { a pane of changing closes with anything else }
  if (FState.Source <> nil) and (FState.Pane in [pnField, pnDelete, pnAllow]) and (Cmd <> cmStop) and (Cmd <> cmSqlMore) then CloseEditPane;
  if Item.N = 1 then v := DbNull else v := DbValue(Item.S);
  if FState.Source <> nil then FState.Source.ExportSaid := '';     { it has been read }
  case Cmd of
    cmOpenShop:
      begin
        FResume := False;
        FState.Open(TMemSource.Create);
        FLinkStore := 'sample';
        FWhere := 'shop';
        LoadLinks;
      end;
    cmTable: FState.OpenTable(Item.S);
    cmBack: FState.Back;
    cmFaceTable: FState.ShowFace(faTable);
    cmFaceRecord: FState.ShowFace(faRecord);
    cmFaceDef: FState.ShowFace(faDefinition);
    cmFaceGroup: FState.ShowFace(faGroup);
    cmGroupAdd: FState.AddGroup(Item.Ref);
    cmGroupRemove: FState.RemoveGroup(Item.N);
    cmExport: AskExport;
    cmGroupPart: FState.SetGroupPart(Item.N, TDatePart(StrToIntDef(Item.S, 0)));
    cmTotalWay:
      if FState.TotalWay = TSummary(Item.N) then FState.TotalWay := suNone else FState.TotalWay := TSummary(Item.N);
    cmTotalAdd: FState.AddTotal(Item.Ref, TSummary(Item.N));
    cmTotalRemove: FState.RemoveTotal(Item.N);
    cmGroupSort: FState.SortGroups(Item.N);
    cmGroupRow:
      begin
        { as it was drawn: the source has remembered the answer }
        lines := FState.Source.Groups(FState.View, GroupsShown, more, pending, why);
        if not pending and (Item.N >= 0) and (Item.N <= High(lines)) then FState.OpenGroup(lines[Item.N]);
      end;
    cmRefresh:
      begin
        FState.Source.Forget;
        FState.Push;
        FState.Back;
      end;
    cmPanel:
      begin
        FState.PanelOpen := not FState.PanelOpen;
        FState.Pane := pnNone;
        if FState.Face <> faTable then FState.ShowFace(faTable);
      end;
    cmMoveCol: FState.MoveColumn(Item.N, Item.DropAt);
    cmReadOnly:
      begin
        why := FState.Source.WhyNotWritable(FState.View.Table);
        if why = 'this connection is set to look only' then
        begin
          Act(cmAllow, Item);
          exit;
        end;
        FState.Why := 'Read only: ' + why;
      end;
    cmHideAll: FState.KeepFirstColumn;
    cmShowAllCols: FState.ShowAllColumns;
    cmPanelClose:
      { the × of any of the three drop-downs }
      if FState.PanelOpen then FState.PanelOpen := False
      else
      begin
        CloseEditPane;
        FState.Pane := pnNone;
      end;
    cmToggleRef:
      begin
        FState.ToggleRef(Item.Ref);
        FState.Pane := pnNone;
      end;
    cmLinesMore: FState.LinesAll := not FState.LinesAll;
    cmAddFilter:
      { the button opens and shuts its list; "‹ Columns" goes back to it }
      if (FState.Pane = pnPickColumn) and not FState.PanelOpen then FState.Pane := pnNone
      else
      begin
        FState.PanelOpen := False;
        FState.Pane := pnPickColumn;
      end;
    cmRemoveFilter:
      begin
        { taken away from its drop-down, the drop-down stays, at its first page }
        if FState.Pane in [pnPickColumn, pnFilter] then
        begin
          FState.RemoveFilter(Item.N);
          FState.Pane := pnPickColumn;
        end
        else FState.RemoveFilter(Item.N);
      end;
    cmRemoveSort: FState.RemoveSort(Item.N);
    cmPickColumn, cmFilterColumn: OpenFilter(Item.Ref);
    cmEditFilter: OpenFilter(FState.View.Filter[Item.N].Ref);
    cmFlipSort: FState.FlipSort(Item.N);
    cmAddSort:
      if FState.Pane = pnPickSort then FState.Pane := pnNone
      else
      begin
        FState.PanelOpen := False;
        FState.Pane := pnPickSort;
      end;
    cmSortColumn:
      FState.AddSort(Item.Ref, False);            { the list stays: more can be chosen; the order is turned on the sort line }
    cmClearSort: FState.ClearSort;
    cmMoveSort: FState.MoveSort(Item.N, Item.DropAt);
    cmSortUp, cmSortDown:
      begin
        FState.AddSort(Item.Ref, Cmd = cmSortDown);
        FState.Pane := pnNone;
      end;
    cmPaneClose:
      begin
        CloseEditPane;
        FState.Pane := pnNone;
      end;
    cmOpenConn:
      begin
        OpenSaved(Item.N);
        exit;
      end;
    cmAddConn:
      begin
        EditConnection(-1);
        exit;
      end;
    cmEditConn:
      begin
        EditConnection(Item.N);
        exit;
      end;
    cmRemoveConn:
      ForgetConnection(Item.N);
    cmOpenFile:
      begin
        Command(mcOpenFile);
        exit;
      end;
    cmStopConnect: FreeAndNil(FOpening);
    cmStop: if FState.Source is TSqlSource then TSqlSource(FState.Source).CancelAll;
    cmRetry: if FState.Source is TSqlSource then TSqlSource(FState.Source).RetryNow;
    cmOp:
      begin
        FState.PaneOp := TFilterOp(Item.N);
        if FState.PaneOp in [foEmpty, foNotEmpty] then FState.SetFilter(FState.PaneRef, FState.PaneOp, []);
      end;
    cmTickValue: FState.ToggleValue(FState.PaneRef, v);
    cmDateWords: FState.DateWords(FState.PaneRef, Item.S);
    cmOnly:
      if Item.N = 1 then FState.SetFilter(Item.Ref, foEmpty, []) else FState.SetFilter(Item.Ref, foIs, [v]);
    cmNot:
      if Item.N = 1 then FState.SetFilter(Item.Ref, foNotEmpty, []) else FState.SetFilter(Item.Ref, foIsNot, [v]);
    cmOpenLink:
      if FState.Source.FindLink(Item.S, l) then FState.OpenRecordAt(l, FState.Row);
    cmOpenRows:
      begin
        path := Item.Ref.Path;
        { one relative opens as a record, several as rows }
        if (Length(path) = 1) and path[0].Forward and FState.Source.FindLink(path[0].Link, l) and l.ToUnique then
          FState.OpenRecordAt(l, FState.Row)
        else FState.OpenRelated(FState.Row, path);
      end;
    cmCopy: Clipboard.AsText := Item.S;
    cmShowAll:
      begin
        FState.Pane := pnText;
        FState.PaneText := Item.S;
      end;
    cmSqlMore: FState.SqlTall := not FState.SqlTall;
    cmNode:
      begin
        Toggle(FState.Expanded, Item.S, Item.N = 0);
        Toggle(FState.Shut, Item.S, Item.N = 1);
      end;
    cmSchema:
      begin
        Toggle(FState.ShutSchemas, Item.S, FState.ShutSchemas.IndexOf(Item.S) < 0);
        PutSetting(FLinkStore + '.shut', FState.ShutSchemas.DelimitedText);
      end;
    cmMoreColumns: FState.AllColumns.Add(Item.S);
    cmOneRow: FState.OneRowFor(Item.Ref.Path);
    cmUseLink:
      begin
        l := FState.Suggested[Item.N];
        FState.UseSuggestion(Item.N);
        { open where its columns now are }
        key := NodeKey(AddStep(nil, l, l.FromTable = FState.View.Table));
        Toggle(FState.Expanded, key, True);
        Toggle(FState.Shut, key, False);
        SaveLinks;
      end;
    cmSaveView:
      begin
        FState.Pane := pnSaveView;
        FState.Why := '';
        if FState.SavedName <> '' then FField.Text := FState.SavedName
        else FField.Text := TableLabel(FState.Source, FState.View.Table);
      end;
    cmSaveNow: SaveNamedView;
    cmCalc:
      begin
        FState.OpenCalc(Item.Ref);
        FCalcShown := FState;
        FField.Text := FState.CalcFormula;
        FTitleField.Text := FState.CalcTitle;
      end;
    cmCalcSave: FState.SaveCalc;
    cmCalcInsert: PutInFormula(Item.S, False);
    cmCalcWord:
      if Func(Item.N).Most = 0 then PutInFormula(Func(Item.N).Name + '()', True)
      else PutInFormula(Func(Item.N).Name + '(', True);
    cmCalcFuncs: ShowFuncs;
    cmForgetView:
      begin
        SaveView(ViewsFile, FLinkStore, FState.SavedName, '');
        FState.SavedName := '';
        FState.ViewNames := SavedNames(ViewsFile, FLinkStore);
        FState.Pane := pnNone;
      end;
    cmOpenView: FState.ShowSaved(Item.S, SavedText(ViewsFile, FLinkStore, Item.S));
    cmLinks, cmLinkByHand:
      begin
        if Cmd = cmLinkByHand then FState.HandStart else FState.Hand := Default(TLink);
        FState.ShowFace(faLinks);
      end;
    cmHandColumn: FState.HandColumn(Item.S);
    cmHandTable: FState.HandTable(Item.S);
    cmHandTarget: FState.HandTarget(Item.S);
    cmHandAlso: FState.HandAlso(Item.S, Item.S2);
    cmHandUse:
      begin
        FState.HandUse;
        SaveLinks;
      end;
    cmOfferAgain:
      begin
        FState.OfferAgain(Item.S);
        SaveLinks;
      end;
    cmOnlyWith: FState.OnlyWith(Item.Ref, Item.N = 1);
    cmContinue: Continue_;
    cmHelp: ShowHelp;
    cmDropLink:
      begin
        FState.DropLink(Item.S);
        SaveLinks;
      end;
    cmRefuseLink:
      begin
        FState.RefuseSuggestion(Item.N);
        SaveLinks;
      end;
    cmPrev: FState.SetRow(FState.Row - 1);
    cmNext: FState.SetRow(FState.Row + 1);
    cmLookLink:
      begin
        FState.ShowFace(faTable);
        FState.PanelOpen := True;
      end;
    cmDefTable:
      begin
        FState.ShowDefinition(Item.S);
        FDefFind.Text := '';
      end;
  end;
  if Cmd = cmOpenShop then
  begin
    FSideFind.Text := '';
    Caption := 'mkdata';
  end;
  if Cmd = cmTable then FDefFind.Text := '';
  ShowAll;
  { a box that was just opened for typing takes the keys; what is in it goes with the first one typed }
  if (Cmd in [cmCalcInsert, cmCalcWord]) and FField.Visible and FField.CanFocus then
  begin
    FField.SetFocus;
    { taking the focus would mark it all, and the next click would replace it }
    FField.SelStart := Length(UTF8Decode(Copy(FState.CalcFormula, 1, FState.CalcCursor)));
  end;
  if (Cmd = cmCalc) and FField.Visible and FField.CanFocus then
  begin
    FField.SetFocus;
    FField.SelStart := Length(UTF8Decode(FField.Text));
  end;
  if (Cmd in [cmSaveView, cmAddFilter, cmEditFilter, cmFilterColumn, cmPickColumn, cmOp]) and FField.Visible and FField.CanFocus then
  begin
    FField.SetFocus;
    FField.SelectAll;
  end;
end;

procedure TDataMain.Command(Cmd: Integer);
var
  d: TOpenDialog;
  item: TPageItem;
begin
  { these leave the database, and with it a record that is not saved: it is saved first }
  if (Cmd in [mcAddConn, mcOpenFile]) and (FState.Source <> nil) and (FState.Edit <> nil) and not FState.Edit.Empty then
  begin
    SaveEdit;
    if (FState.Edit <> nil) or FState.Source.Writing then
    begin
      if FState.Why = '' then FState.Why := 'Save the record or give up its changes first.';
      ShowAll;
      exit;
    end;
  end;
  case Cmd of
    mcHelp: ShowHelp;
    mcAbout: ShowAbout(Self);
    mcQuit: Close;
    mcAddConn: EditConnection(-1);
    mcExport:
      begin
        item := Default(TPageItem);
        Act(cmExport, item);
      end;
    mcClose: CloseTab(FTab);
    mcNewTab: NewTab;
    mcNextTab: SelectTab((FTab + 1) mod Length(FTabs));
    mcPrevTab: SelectTab((FTab + High(FTabs)) mod Length(FTabs));
    mcNewRec, mcSaveRec, mcDelRec, mcUndo, mcRedo:
      if (FState.Source <> nil) and FState.HasTable then
      begin
        item := Default(TPageItem);
        case Cmd of
          mcNewRec: Act(cmNewRec, item);
          mcSaveRec: Act(cmSaveRec, item);
          mcDelRec: Act(cmDelRec, item);
          mcUndo: Act(cmUndo, item);
        else
          Act(cmRedo, item);
        end;
      end;
    mcRefresh, mcLookOnly, mcCopy, mcChange, mcNull:
      if (FState.Source <> nil) and FState.HasTable then
      begin
        item := Default(TPageItem);
        case Cmd of
          mcRefresh: Act(cmRefresh, item);
          mcLookOnly:
            if FState.Source.WhyNotWritable(FState.View.Table) = 'this connection is set to look only' then Act(cmAllow, item)
            else Act(cmLookOnly, item);
          mcCopy:
            if (FState.Face = faTable) and (FState.Rows.Count > 0) and (FState.Rows.Value(FState.Row, FState.Col).State = dsFull) then
              Clipboard.AsText := FState.Rows.Value(FState.Row, FState.Col).Text;
          mcChange: Act(cmEditCell, item);
        else
          Act(cmNullCell, item);
        end;
      end;
    mcOpenFile:
      begin
        d := TOpenDialog.Create(Self);
        try
          d.Filter := 'SQLite files|*.sqlite;*.sqlite3;*.db;*.db3|All files|*';
          if d.Execute then OpenFile(d.FileName);
        finally
          d.Free;
        end;
      end;
    mcDark:
      begin
        ApplyLook(not Dark);
        PutSetting('dark', IntToStr(Ord(Dark)));
      end;
  end;
end;

procedure TDataMain.ExportTo(const fileName: string);
var
  spec: TExportSpec;
  i, n: Integer;

  procedure Add(const title: string; yesNo, text: Boolean);
  var
    k: Integer;
  begin
    k := Length(spec.Headers);
    SetLength(spec.Headers, k + 1);
    SetLength(spec.Bools, k + 1);
    spec.Headers[k] := title;
    spec.Bools[k] := yesNo;
    SetLength(spec.Texts, k + 1);
    spec.Texts[k] := text;
  end;

  procedure Column(const title: string; const ref: TColRef);
  begin
    Add(title, RefKind(FState.Source, FState.View.Table, ref) = dkBool, RefTextual(FState.Source, FState.View.Table, ref));
  end;

begin
  if (FState.Source = nil) or not FState.HasTable then exit;
  spec := Default(TExportSpec);
  spec.FileName := fileName;
  spec.Tab := SameText(ExtractFileExt(fileName), '.tsv') or SameText(ExtractFileExt(fileName), '.tab');
  spec.Grouped := (FState.Face = faGroup) and (Length(FState.View.Group) > 0);
  if spec.Grouped then
  begin
    for i := 0 to High(FState.View.Group) do
    begin
      Column(GroupTitle(FState.Source, FState.View, i), FState.View.Group[i]);
      { a year or a month is a text, whatever the column is }
      if GroupPart(FState.View, i) <> dpWhole then
      begin
        spec.Bools[High(spec.Bools)] := False;
        spec.Texts[High(spec.Texts)] := False;
      end;
    end;
    Add('rows', False, False);
    for i := 0 to High(FState.View.Totals) do
    begin
      n := Length(spec.Headers);
      Column(SummaryWords[FState.View.Totals[i].How] + ' of ' + ColTitle(FState.Source, FState.View.Totals[i].Ref),
        FState.View.Totals[i].Ref);
      if FState.View.Totals[i].How in [suSum, suAverage] then
      begin
        spec.Bools[n] := False;
        spec.Texts[n] := False;
      end;
    end;
  end
  else
    for i := 0 to High(FState.View.Columns) do
      Column(ColTitle(FState.Source, FState.View.Columns[i]), FState.View.Columns[i]);
  FState.Source.StartExport(FState.View, spec);
  ShowAll;
end;

procedure TDataMain.AskExport;
var
  d: TSaveDialog;
  chosen: string;
begin
  if (FState.Source = nil) or not FState.HasTable or (FState.Face in [faDefinition, faLinks]) or
    ((FState.Face = faGroup) and (Length(FState.View.Group) = 0)) then exit;
  if Quiet then exit;                        { nothing may wait to be answered in the self test }
  d := TSaveDialog.Create(Self);
  try
    d.Title := 'Export what is shown';
    d.Filter := 'CSV, separated by commas (*.csv)|*.csv|TSV, separated by tabs (*.tsv)|*.tsv';
    d.Options := d.Options + [ofOverwritePrompt];
    d.InitialDir := GetSetting('export.dir', GetUserDir);
    { without an ending, so that the kind chosen gives it }
    d.FileName := TableLabel(FState.Source, FState.View.Table);
    if not d.Execute then exit;
    chosen := d.FileName;
    if ExtractFileExt(chosen) = '' then
    begin
      if d.FilterIndex = 2 then chosen := chosen + '.tsv' else chosen := chosen + '.csv';
      { the dialog has asked about the name without the ending, not about this one }
      if FileExists(chosen) and (QuestionDlg('mkdata', 'Replace ' + ExtractFileName(chosen) + '?', mtConfirmation,
        [mrYes, 'Replace it', mrNo, 'Keep it'], 0) <> mrYes) then exit;
    end;
    PutSetting('export.dir', ExtractFilePath(chosen));
    ExportTo(chosen);
  finally
    d.Free;
  end;
end;

procedure TDataMain.MenuCommand(Cmd: Integer);
begin
  Command(Cmd);
end;

procedure TDataMain.FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  c: Integer;
  typing: Boolean;
begin
  typing := ActiveControl is TCustomEdit;
  { while a cell is typed into, the keys are the editor's, but Ctrl+S saves what has been typed }
  if FGrid.Editing then
  begin
    if (Key = VK_S) and (Shift = [ssCtrl]) then
    begin
      Key := 0;
      FGrid.CommitEdit;
      SaveEdit;
    end;
    exit;
  end;
  { in a field these are the field's own }
  if typing and (ssCtrl in Shift) and (Key in [VK_Z, VK_Y, VK_C, VK_DELETE]) then exit;
  if (Key = VK_0) and (Shift = [ssCtrl]) and FState.HasTable and (FState.Face = faTable) then
  begin
    Key := 0;
    KeepScroll;
    NullCell;
    ShowAll;
    exit;
  end;
  HideTip;
  if FContext.Visible and (Key = VK_ESCAPE) then
  begin
    FContext.Close;
    Key := 0;
  end
  else if FContext.Visible and FContext.HandleKey(Key) then Key := 0
  else if FMenu.HandleKey(Key, Shift) then Key := 0
  else if FMenu.FindShortcut(Key, Shift, c) then
  begin
    Key := 0;
    Command(c);
  end
  else if FState.HasTable then
  begin
    KeepScroll;
    if ((Key = VK_LEFT) and (Shift = [ssAlt])) or ((Key = VK_BACK) and (Shift = []) and not typing) then
    begin
      if not ReadyToLeave(cmBack, Default(TPageItem)) then
      begin
        Key := 0;
        exit;
      end;
      FState.Back;
    end
    else if (Key = VK_F8) and (Shift = []) then
    begin
      if FState.Face = faRecord then FState.ShowFace(faTable) else FState.ShowFace(faRecord);
    end
    else if (Key = VK_F5) and (Shift = []) then
    begin
      if not ReadyToLeave(cmRefresh, Default(TPageItem)) then
      begin
        Key := 0;
        exit;
      end;
      FState.Push;
      FState.Back;
    end
    else if (Key = VK_ESCAPE) and (FState.Source is TSqlSource) and (TSqlSource(FState.Source).BusyMs >= 0) then
      TSqlSource(FState.Source).CancelAll
    else if (Key = VK_ESCAPE) and FState.PanelOpen then FState.PanelOpen := False
    else if (Key = VK_ESCAPE) and (FState.Pane <> pnNone) then
    begin
      CloseEditPane;
      FState.Pane := pnNone;
    end
    else if (Key = VK_ESCAPE) and (FState.Edit <> nil) then GiveUp
    else if (Key = VK_F) and (Shift = [ssCtrl]) and FFind.Parent.Visible then
    begin
      Key := 0;
      FFind.SetFocus;
      exit;
    end
    else exit;
    Key := 0;
    ShowAll;
  end;
end;

end.
