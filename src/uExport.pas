unit uExport;
{$mode objfpc}{$H+}
{ Rows written to a CSV or TSV file.  It is written beside the file asked for, and takes its place only when every
  row is in: stopping or failing leaves no half file, and an older file of that name stays as it was.

  Text is always quoted, the titles too, so that a program reading the file can tell it from numbers.  Anything else is
  quoted only if it must be: it holds the separator, a quote or a line break, or is empty.  NULL is nothing at all, so
  it is told from an empty text (""). }

interface

uses
  Classes, SysUtils;

type
  TExportFile = class
  private
    FName: string;
    FStream: TFileStream;
    FSep: Char;
    FBuffer: RawByteString;
    FDone: Boolean;
    FStarted: Boolean;              { a cell is in the line that is being written }
    procedure Flush;
    procedure Put(const s: RawByteString);
  public
    constructor Create(const fileName: string; tab: Boolean);
    destructor Destroy; override;
    procedure Cell(const value: RawByteString; isNull, isText: Boolean);
    procedure EndLine;
    procedure Done;                 { the file takes its name }
  end;

{ '12,345' }
function ExportCount(n: Int64): string;

implementation

function ExportCount(n: Int64): string;
var
  fs: TFormatSettings;
begin
  fs := DefaultFormatSettings;
  fs.ThousandSeparator := ',';
  Result := FormatFloat('#,##0', n, fs);
end;

constructor TExportFile.Create(const fileName: string; tab: Boolean);
begin
  FName := fileName;
  if tab then FSep := #9 else FSep := ',';
  FStream := TFileStream.Create(FName + '.part', fmCreate);
  {$IFDEF WINDOWS}
  Put(#$EF#$BB#$BF);                { without it Excel does not take the file for UTF-8 }
  {$ENDIF}
end;

destructor TExportFile.Destroy;
begin
  FreeAndNil(FStream);
  if not FDone and (FName <> '') then DeleteFile(FName + '.part');
  inherited Destroy;
end;

procedure TExportFile.Flush;
begin
  if FBuffer <> '' then FStream.WriteBuffer(FBuffer[1], Length(FBuffer));
  FBuffer := '';
end;

procedure TExportFile.Put(const s: RawByteString);
var
  n: Integer;
begin
  if s = '' then exit;
  n := Length(FBuffer);
  SetLength(FBuffer, n + Length(s));             { bytes as they are: no conversion of text }
  Move(s[1], FBuffer[n + 1], Length(s));
  if Length(FBuffer) >= 65536 then Flush;
end;

procedure TExportFile.Cell(const value: RawByteString; isNull, isText: Boolean);
var
  i, from: Integer;
  quoted: Boolean;
begin
  if FStarted then Put(FSep);
  FStarted := True;
  if isNull then exit;
  quoted := isText or (value = '');
  for i := 1 to Length(value) do
    if (value[i] = FSep) or (value[i] in ['"', #10, #13]) then
    begin
      quoted := True;
      break;
    end;
  if not quoted then
  begin
    Put(value);
    exit;
  end;
  Put('"');
  from := 1;
  for i := 1 to Length(value) do
    if value[i] = '"' then
    begin
      Put(Copy(value, from, i - from + 1));
      Put('"');
      from := i + 1;
    end;
  Put(Copy(value, from, Length(value)));
  Put('"');
end;

procedure TExportFile.EndLine;
begin
  Put(LineEnding);
  FStarted := False;
end;

procedure TExportFile.Done;
begin
  Flush;
  FreeAndNil(FStream);
  {$IFDEF WINDOWS}
  if FileExists(FName) then DeleteFile(FName);
  {$ENDIF}
  if not RenameFile(FName + '.part', FName) then raise Exception.Create('the file could not be given its name');
  FDone := True;
end;

end.
