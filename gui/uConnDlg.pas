unit uConnDlg;
{$mode objfpc}{$H+}
{ The window that describes one database, and the one that asks for a password. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, uTheme, uDbSession, uDbConnList, uKeyring;

type
  TConnDialog = class(TForm)
  private
    FName, FHost, FPort, FDatabase, FUser, FPassword: TEdit;
    FKind, FSsl: TComboBox;
    FKeep: TCheckBox;
    FBrowse: TButton;
    FWhy: TLabel;
    FLabels: array[0..4] of TLabel;
    FTaken: TStringList;
    procedure KindChanged(Sender: TObject);
    procedure BrowseClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    property Taken: TStringList read FTaken;      { the names other connections have }
    procedure Fill(const saved: TDbSaved);
    function Read: TDbSaved;
    function Password: string;
    { '' when what is filled in can be tried }
    function Wrong: string;
  end;

{ False: the user gave up.  keep: put it in the keyring }
function AskForPassword(const database, why: string; canKeep: Boolean; out password: string; out keep: Boolean): Boolean;

implementation

const
  { in the order of the list }
  KindNames: array[0..2] of string = ('PostgreSQL server', 'MariaDB or MySQL server', 'SQLite file');
  Kinds: array[0..2] of TDbServerKind = (skPostgres, skMysql, skSqlite);
  SslModes: array[0..4] of string = ('prefer', 'require', 'verify-ca', 'verify-full', 'disable');

function NewLabel(owner: TWinControl; const s: string; y: Integer): TLabel;
begin
  Result := TLabel.Create(owner);
  Result.Parent := owner;
  Result.Caption := s;
  Result.SetBounds(S_(16), y + S_(6), S_(100), S_(22));
  Result.Font.Color := Theme.Text;
end;

function NewEdit(owner: TWinControl; y: Integer): TEdit;
begin
  Result := TEdit.Create(owner);
  Result.Parent := owner;
  Result.SetBounds(S_(124), y, S_(300), S_(30));
end;

constructor TConnDialog.Create(AOwner: TComponent);
var
  i, y: Integer;
  ok, cancel: TButton;
  s: string;

  function Row: Integer;
  begin
    Result := y;
    Inc(y, S_(36));
  end;

begin
  inherited CreateNew(AOwner);
  FTaken := TStringList.Create;          { its search does not mind the case of letters }
  Scaled := False;
  Caption := 'A database';
  Color := Theme.Bg;
  Position := poOwnerFormCenter;
  BorderStyle := bsDialog;
  y := S_(14);
  NewLabel(Self, 'Name', y);
  FName := NewEdit(Self, Row);
  NewLabel(Self, 'Kind', y);
  FKind := TComboBox.Create(Self);
  FKind.Parent := Self;
  FKind.Style := csDropDownList;
  FKind.SetBounds(S_(124), Row, S_(300), S_(30));
  for s in KindNames do FKind.Items.Add(s);
  FKind.ItemIndex := 0;
  FKind.OnChange := @KindChanged;
  FLabels[0] := NewLabel(Self, 'Server', y);
  FHost := NewEdit(Self, Row);
  FHost.TextHint := 'empty: this computer';
  FLabels[1] := NewLabel(Self, 'Port', y);
  FPort := NewEdit(Self, Row);
  FPort.TextHint := '5432';
  NewLabel(Self, 'Database', y);
  FDatabase := NewEdit(Self, Row);
  FBrowse := TButton.Create(Self);
  FBrowse.Parent := Self;
  FBrowse.Caption := '...';
  FBrowse.SetBounds(S_(432), FDatabase.Top, S_(34), S_(30));
  FBrowse.OnClick := @BrowseClick;
  FLabels[2] := NewLabel(Self, 'User', y);
  FUser := NewEdit(Self, Row);
  FLabels[3] := NewLabel(Self, 'Password', y);
  FPassword := NewEdit(Self, Row);
  FPassword.EchoMode := emPassword;
  FKeep := TCheckBox.Create(Self);
  FKeep.Parent := Self;
  FKeep.Caption := 'Keep the password in ' + KeyringName;
  FKeep.Checked := True;
  FKeep.Font.Color := Theme.Text;
  FKeep.SetBounds(S_(124), Row, S_(300), S_(28));
  FLabels[4] := NewLabel(Self, 'Encryption', y);
  FSsl := TComboBox.Create(Self);
  FSsl.Parent := Self;
  FSsl.Style := csDropDownList;
  FSsl.SetBounds(S_(124), Row, S_(300), S_(30));
  for s in SslModes do FSsl.Items.Add(s);
  FSsl.ItemIndex := 0;
  FWhy := NewLabel(Self, '', y);
  FWhy.Width := S_(440);
  Inc(y, S_(30));
  ok := TButton.Create(Self);
  ok.Parent := Self;
  ok.Caption := 'Save and open';
  ok.Default := True;
  ok.SetBounds(S_(214), y, S_(130), S_(32));
  ok.OnClick := @OkClick;
  cancel := TButton.Create(Self);
  cancel.Parent := Self;
  cancel.Caption := 'Cancel';
  cancel.Cancel := True;
  cancel.ModalResult := mrCancel;
  cancel.SetBounds(S_(352), y, S_(100), S_(32));
  ClientWidth := S_(478);
  ClientHeight := y + S_(46);
  for i := 0 to ControlCount - 1 do Controls[i].Font.Height := -S_(14);
  KindChanged(nil);
end;

destructor TConnDialog.Destroy;
begin
  FTaken.Free;
  inherited Destroy;
end;

procedure TConnDialog.KindChanged(Sender: TObject);
var
  server: Boolean;
  i: Integer;
begin
  server := Kinds[FKind.ItemIndex] <> skSqlite;
  if Kinds[FKind.ItemIndex] = skMysql then FPort.TextHint := '3306' else FPort.TextHint := '5432';
  for i := 0 to High(FLabels) do FLabels[i].Enabled := server;
  FHost.Enabled := server;
  FPort.Enabled := server;
  FUser.Enabled := server;
  FPassword.Enabled := server;
  FKeep.Enabled := server;
  FSsl.Enabled := server;
  FBrowse.Visible := not server;
end;

procedure TConnDialog.BrowseClick(Sender: TObject);
var
  d: TOpenDialog;
begin
  d := TOpenDialog.Create(Self);
  try
    d.Filter := 'SQLite files|*.sqlite;*.sqlite3;*.db;*.db3|All files|*';
    if d.Execute then FDatabase.Text := d.FileName;
  finally
    d.Free;
  end;
end;

procedure TConnDialog.Fill(const saved: TDbSaved);
var
  i: Integer;
begin
  FName.Text := saved.Name;
  for i := 0 to High(Kinds) do
    if Kinds[i] = saved.Conn.Kind then FKind.ItemIndex := i;
  FHost.Text := saved.Conn.Host;
  if saved.Conn.Port > 0 then FPort.Text := IntToStr(saved.Conn.Port);
  FDatabase.Text := saved.Conn.Database;
  FUser.Text := saved.Conn.User;
  FKeep.Checked := not saved.AskPassword;
  for i := 0 to High(SslModes) do
    if SslModes[i] = saved.Conn.SslMode then FSsl.ItemIndex := i;
  KindChanged(nil);
end;

function TConnDialog.Read: TDbSaved;
begin
  Result := Default(TDbSaved);
  Result.Name := Trim(FName.Text);
  Result.Conn.Kind := Kinds[FKind.ItemIndex];
  Result.Conn.Database := Trim(FDatabase.Text);
  if Result.Conn.Kind <> skSqlite then
  begin
    Result.Conn.Host := Trim(FHost.Text);
    Result.Conn.Port := StrToIntDef(Trim(FPort.Text), 0);
    Result.Conn.User := Trim(FUser.Text);
    if FSsl.ItemIndex > 0 then Result.Conn.SslMode := SslModes[FSsl.ItemIndex];
    Result.AskPassword := not FKeep.Checked;
  end;
  Result.Conn.AppName := 'mkdata';
  if Result.Name = '' then Result.Name := ExtractFileName(Result.Conn.Database);
end;

function TConnDialog.Password: string;
begin
  Result := FPassword.Text;
end;

function TConnDialog.Wrong: string;
begin
  Result := '';
  if Trim(FDatabase.Text) = '' then Result := 'Which database? Fill in "Database".'
  else if (Kinds[FKind.ItemIndex] <> skSqlite) and (Trim(FPort.Text) <> '') and (StrToIntDef(Trim(FPort.Text), 0) <= 0) then
    Result := 'The port is a number.'
  else if (Kinds[FKind.ItemIndex] = skSqlite) and not FileExists(Trim(FDatabase.Text)) then Result := 'There is no such file.'
  else if FTaken.IndexOf(Read.Name) >= 0 then Result := 'There is already a database of that name.';
end;

procedure TConnDialog.OkClick(Sender: TObject);
begin
  FWhy.Caption := Wrong;
  FWhy.Font.Color := Theme.Accent;
  if FWhy.Caption = '' then ModalResult := mrOk;
end;

function AskForPassword(const database, why: string; canKeep: Boolean; out password: string; out keep: Boolean): Boolean;
var
  f: TForm;
  l: TLabel;
  e: TEdit;
  c: TCheckBox;
  ok, cancel: TButton;
  i: Integer;
begin
  f := TForm.CreateNew(nil);
  try
    f.Scaled := False;
    f.Caption := 'Password';
    f.Color := Theme.Bg;
    f.Position := poScreenCenter;
    f.BorderStyle := bsDialog;
    l := NewLabel(f, 'Password for ' + database, S_(8));
    l.AutoSize := False;
    l.Width := S_(380);
    l := NewLabel(f, Copy(why, 1, 60), S_(34));
    l.Width := S_(380);
    l.Font.Color := Theme.Muted;
    e := NewEdit(f, S_(68));
    e.SetBounds(S_(16), S_(68), S_(380), S_(30));
    e.EchoMode := emPassword;
    c := TCheckBox.Create(f);
    c.Parent := f;
    c.Caption := 'Keep it in ' + KeyringName;
    c.Checked := canKeep;
    c.Enabled := canKeep;
    c.Font.Color := Theme.Text;
    c.SetBounds(S_(16), S_(104), S_(300), S_(28));
    ok := TButton.Create(f);
    ok.Parent := f;
    ok.Caption := 'Connect';
    ok.Default := True;
    ok.ModalResult := mrOk;
    ok.SetBounds(S_(184), S_(142), S_(104), S_(32));
    cancel := TButton.Create(f);
    cancel.Parent := f;
    cancel.Caption := 'Cancel';
    cancel.Cancel := True;
    cancel.ModalResult := mrCancel;
    cancel.SetBounds(S_(296), S_(142), S_(100), S_(32));
    f.ClientWidth := S_(412);
    f.ClientHeight := S_(188);
    for i := 0 to f.ControlCount - 1 do f.Controls[i].Font.Height := -S_(14);
    f.ActiveControl := e;
    Result := f.ShowModal = mrOk;
    password := e.Text;
    keep := c.Checked;
  finally
    f.Free;
  end;
end;

end.
