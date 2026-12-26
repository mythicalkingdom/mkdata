{ mkdata - a database browser and editor
  License: GPL-3.0-or-later

  Undo on a database is a new change that puts the old values back, made only if the record is still as it was left.
  The steps of one connection, in memory, gone when it closes. }
unit uDataUndo;
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uDbTypes, uSqlWrite;

const
  UndoSteps = 500;
  UndoBytes = 16 * 1024 * 1024;        { a record larger than this cannot be put back }

type
  TUndoStep = record
    Writer: TSqlWriter;                { the table's; it must live as long as the list }
    Done: TWriteResult;
  end;

  TUndoList = class
  private
    FUndo, FRedo: array of TUndoStep;
    FLast: TSqlWriter;
    function Turn(undoing: Boolean): TWriteResult;
  public
    { after every write.  Only wrSaved is kept.  The result: '' can be undone, else why not }
    function Add(writer: TSqlWriter; const done: TWriteResult): string;
    { a refusal is an EDbError, or an outcome that is not wrSaved; the step then stays where it is }
    function Undo: TWriteResult;
    function Redo: TWriteResult;
    function CanUndo: Boolean;
    function CanRedo: Boolean;
    procedure Clear;
    procedure Forget(writer: TSqlWriter);
    property Last: TSqlWriter read FLast;     { the table the last Undo or Redo wrote to }
  end;

{ '' when this can be taken back }
function WhyNoUndo(const done: TWriteResult): string;

implementation

function WhyNoUndo(const done: TWriteResult): string;
var
  i, j: Integer;
  size: Int64;
begin
  Result := '';
  if done.TookOthers <> '' then
    exit('Records of ' + done.TookOthers + ' were deleted or emptied along with it; those cannot be brought back.');
  for i := 0 to High(done.After) do
    if done.After[i] = nil then exit('The key of the new record is not known.');
  for i := 0 to High(done.Before) do
  begin
    size := 0;
    for j := 0 to High(done.Before[i]) do Inc(size, Length(done.Before[i][j].Text));
    if size > UndoBytes then exit('The record is too large to be kept for undo.');
  end;
end;

{ what puts a step back, as a write of its own; its result is the step that takes this one back again }
function Invert(const step: TUndoStep): TWriteResult;
var
  w: TSqlWriter;
  changes: TChanges;
  rows: array of TChanges;
  i, j, k: Integer;
begin
  w := step.Writer;
  case step.Done.Op of
    opChange:
      begin
        changes := nil;
        SetLength(changes, Length(step.Done.Columns));
        for i := 0 to High(changes) do
          changes[i] := Change(step.Done.Columns[i], step.Done.Before[0][step.Done.Columns[i]]);
        Result := w.Update(step.Done.After[0], changes);
      end;
    opAdd:
      Result := w.Delete(step.Done.After, True);
  else
    rows := nil;
    SetLength(rows, Length(step.Done.Before));
    { backwards: what was deleted last may be what the others point at }
    for i := 0 to High(rows) do
    begin
      k := High(rows) - i;
      for j := 0 to High(w.Table.Columns) do
        if not w.Table.Columns[j].Generated then
          Insert(Change(j, step.Done.Before[k][j]), rows[i], Length(rows[i]));
    end;
    Result := w.Insert(rows, True);
  end;
end;

function TUndoList.Turn(undoing: Boolean): TWriteResult;
var
  step, again: TUndoStep;
begin
  if undoing then
  begin
    if not CanUndo then raise EDbError.CreateDb(ecOther, 'There is nothing to undo.');
    step := FUndo[High(FUndo)];
  end
  else
  begin
    if not CanRedo then raise EDbError.CreateDb(ecOther, 'There is nothing to do again.');
    step := FRedo[High(FRedo)];
  end;
  FLast := step.Writer;
  Result := Invert(step);
  if Result.Outcome <> wrSaved then exit;
  if undoing then SetLength(FUndo, High(FUndo)) else SetLength(FRedo, High(FRedo));
  again.Writer := step.Writer;
  again.Done := Result;
  if WhyNoUndo(Result) <> '' then exit;
  if undoing then Insert(again, FRedo, Length(FRedo)) else Insert(again, FUndo, Length(FUndo));
end;

function TUndoList.Add(writer: TSqlWriter; const done: TWriteResult): string;
var
  step: TUndoStep;
begin
  Result := '';
  if (done.Outcome <> wrSaved) or ((Length(done.Before) = 0) and (Length(done.After) = 0)) then exit;
  FRedo := nil;                        { a new change: what was undone is left behind }
  Result := WhyNoUndo(done);
  { earlier steps stay: each is checked against its record when it is undone }
  if Result <> '' then exit;
  step.Writer := writer;
  step.Done := done;
  Insert(step, FUndo, Length(FUndo));
  if Length(FUndo) > UndoSteps then Delete(FUndo, 0, 1);
end;

function TUndoList.Undo: TWriteResult;
begin
  Result := Turn(True);
end;

function TUndoList.Redo: TWriteResult;
begin
  Result := Turn(False);
end;

function TUndoList.CanUndo: Boolean;
begin
  Result := Length(FUndo) > 0;
end;

function TUndoList.CanRedo: Boolean;
begin
  Result := Length(FRedo) > 0;
end;

procedure TUndoList.Clear;
begin
  FUndo := nil;
  FRedo := nil;
end;

procedure TUndoList.Forget(writer: TSqlWriter);
var
  i: Integer;
begin
  for i := High(FUndo) downto 0 do
    if FUndo[i].Writer = writer then Delete(FUndo, i, 1);
  for i := High(FRedo) downto 0 do
    if FRedo[i].Writer = writer then Delete(FRedo, i, 1);
end;

end.
