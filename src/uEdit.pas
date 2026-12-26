{ mkdata - a database browser and editor
  License: GPL-3.0-or-later

  The record with changes that are not saved yet.  It lives in the program, not in the connection: it stays when the
  line goes, and when a save is refused.  No LCL. }
unit uEdit;
{$mode objfpc}{$H+}

interface

uses
  SysUtils, uDataSource;

type
  TRecordEdit = class
  public
    Table: string;
    Shot: TRecordShot;               { as it was shown; nil: a new record }
    Changes: TEditChanges;
    constructor Create(const aTable: string; aShot: TRecordShot);    { takes the shot over }
    destructor Destroy; override;
    function IsNew: Boolean;
    function IsKey(const key: string): Boolean;
    function Changed(column: Integer; out v: TDbValue): Boolean;
    { what the column holds now, changed or not; NULL in a new record that was not given a value }
    function Value(column: Integer): TDbValue;
    { a value that is what was there is no change }
    procedure Put(column: Integer; const v: TDbValue);
    procedure Unput(column: Integer);              { a new record: back to the database's default }
    function Empty: Boolean;                       { nothing would be written }
  end;

function SameDbValue(const a, b: TDbValue): Boolean;

implementation

function SameDbValue(const a, b: TDbValue): Boolean;
begin
  Result := (a.State = b.State) and ((a.State = dsNull) or (a.Text = b.Text));
end;

constructor TRecordEdit.Create(const aTable: string; aShot: TRecordShot);
begin
  Table := aTable;
  Shot := aShot;
end;

destructor TRecordEdit.Destroy;
begin
  Shot.Free;
  inherited Destroy;
end;

function TRecordEdit.IsNew: Boolean;
begin
  Result := Shot = nil;
end;

function TRecordEdit.IsKey(const key: string): Boolean;
begin
  Result := (Shot <> nil) and (key <> '') and (Shot.Key = key);
end;

function TRecordEdit.Changed(column: Integer; out v: TDbValue): Boolean;
var
  c: TEditChange;
begin
  for c in Changes do
    if c.Column = column then
    begin
      v := c.Value;
      exit(True);
    end;
  v := DbNull;
  Result := False;
end;

function TRecordEdit.Value(column: Integer): TDbValue;
begin
  if Changed(column, Result) then exit;
  if (Shot <> nil) and (column < Length(Shot.Values)) then Result := Shot.Values[column] else Result := DbNull;
end;

procedure TRecordEdit.Put(column: Integer; const v: TDbValue);
var
  c: TEditChange;
begin
  Unput(column);
  if (Shot <> nil) and SameDbValue(Shot.Values[column], v) then exit;
  c.Column := column;
  c.Value := v;
  Insert(c, Changes, Length(Changes));
end;

procedure TRecordEdit.Unput(column: Integer);
var
  i: Integer;
begin
  for i := High(Changes) downto 0 do
    if Changes[i].Column = column then Delete(Changes, i, 1);
end;

function TRecordEdit.Empty: Boolean;
begin
  { a new record may be all defaults }
  Result := (Shot <> nil) and (Length(Changes) = 0);
end;

end.
