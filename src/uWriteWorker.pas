{ mkdata - a database browser and editor
  License: GPL-3.0-or-later

  The thread that writes, one job at a time, so that the window never waits for a slow or dead line.  It owns the
  writers (one for each table) and the undo list of the connection.  A save whose end is not known is asked about here
  until it is.  No LCL: the source asks for the answer. }
unit uWriteWorker;
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uDbTypes, uDbSession, uDbCatalog, uSqlWrite, uDataUndo;

type
  TWriteKind = (wkChange, wkAdd, wkDelete, wkUndo, wkRedo);

  TWriteJob = class
  public
    Kind: TWriteKind;
    Table: TCatTable;                  { wkUndo, wkRedo: filled in by the worker }
    Name: string;                      { the table as the source calls it }
    Shown: TDbRows;                    { wkChange: one; wkDelete: each }
    Changes: TChanges;
    { the answer }
    Done: TWriteResult;
    Refused: string;                   { one sentence; '' not refused }
    Detail: string;
    Column: Integer;
    Lost: Boolean;
    NoUndo: string;
  end;

  TWriteWorker = class(TThread)
  private
    FConn: TDbConn;
    FPassword: string;
    FWriters, FNames: TList;           { TSqlWriter, and TStringList of their names }
    FTables: TStringList;              { the source's name of each writer's table }
    FUndo: TUndoList;
    FLock: TRTLCriticalSection;
    FWake: PRTLEvent;
    FJob, FFinished: TWriteJob;
    FCanUndo, FCanRedo, FUncertain: Boolean;
    function Writer(job: TWriteJob): TSqlWriter;
    procedure Run(job: TWriteJob);
    procedure Settle(job: TWriteJob; w: TSqlWriter);
  protected
    procedure Execute; override;
  public
    constructor Create(const conn: TDbConn; const password: string);
    destructor Destroy; override;
    procedure Add(job: TWriteJob);              { only when not Busy; taken over }
    function Take: TWriteJob;                   { nil: none has ended; the caller frees it }
    function Busy: Boolean;                     { a job is waiting or running, or its answer not taken }
    function Uncertain: Boolean;                { the line went during COMMIT and it is being asked about }
    function CanUndo(redo: Boolean): Boolean;
    procedure Stop;                             { instead of Free: never waits for a dead line }
  end;

implementation

constructor TWriteWorker.Create(const conn: TDbConn; const password: string);
begin
  FConn := conn;
  FPassword := password;
  FWriters := TList.Create;
  FTables := TStringList.Create;
  FTables.CaseSensitive := True;
  FUndo := TUndoList.Create;
  InitCriticalSection(FLock);
  FWake := RTLEventCreate;
  inherited Create(False);
end;

destructor TWriteWorker.Destroy;
var
  i: Integer;
begin
  FUndo.Free;
  for i := 0 to FWriters.Count - 1 do TSqlWriter(FWriters[i]).Free;
  FWriters.Free;
  FTables.Free;
  FJob.Free;
  FFinished.Free;
  RTLEventDestroy(FWake);
  DoneCriticalSection(FLock);
  inherited Destroy;
end;

procedure TWriteWorker.Stop;
var
  busy_: Boolean;
begin
  EnterCriticalSection(FLock);
  busy_ := FJob <> nil;
  LeaveCriticalSection(FLock);
  { a statement on a dead line is left to end by itself; the program ending ends it too }
  if busy_ then FreeOnTerminate := True;
  Terminate;
  RTLEventSetEvent(FWake);
  if not busy_ then
  begin
    WaitFor;
    Free;
  end;
end;

procedure TWriteWorker.Add(job: TWriteJob);
begin
  EnterCriticalSection(FLock);
  FJob := job;
  LeaveCriticalSection(FLock);
  RTLEventSetEvent(FWake);
end;

function TWriteWorker.Take: TWriteJob;
begin
  EnterCriticalSection(FLock);
  Result := FFinished;
  FFinished := nil;
  LeaveCriticalSection(FLock);
end;

function TWriteWorker.Busy: Boolean;
begin
  EnterCriticalSection(FLock);
  Result := (FJob <> nil) or (FFinished <> nil);
  LeaveCriticalSection(FLock);
end;

function TWriteWorker.Uncertain: Boolean;
begin
  Result := FUncertain;
end;

function TWriteWorker.CanUndo(redo: Boolean): Boolean;
begin
  if redo then Result := FCanRedo else Result := FCanUndo;
end;

procedure TWriteWorker.Execute;
var
  job: TWriteJob;
begin
  while not Terminated do
  begin
    EnterCriticalSection(FLock);
    job := FJob;
    LeaveCriticalSection(FLock);
    if job = nil then
    begin
      RTLEventWaitFor(FWake, 200);
      continue;
    end;
    Run(job);
    FCanUndo := FUndo.CanUndo;
    FCanRedo := FUndo.CanRedo;
    EnterCriticalSection(FLock);
    FFinished := job;
    FJob := nil;
    LeaveCriticalSection(FLock);
  end;
end;

function TWriteWorker.Writer(job: TWriteJob): TSqlWriter;
var
  i: Integer;
begin
  i := FTables.IndexOf(job.Name);
  if i >= 0 then exit(TSqlWriter(FWriters[i]));
  { the window has already seen to it that this connection allows changes }
  Result := TSqlWriter.Create(FConn, FPassword, job.Table, True);
  FWriters.Add(Result);
  FTables.Add(job.Name);
end;

procedure TWriteWorker.Settle(job: TWriteJob; w: TSqlWriter);
var
  tries, answered, i: Integer;
begin
  FUncertain := True;
  tries := 0;
  answered := 0;
  repeat
    Inc(tries);
    for i := 1 to 10 * (1 + 4 * Ord(tries > 3)) do
      if not Terminated then Sleep(100);
    if Terminated then break;
    job.Done := w.Settle;
    { the server answers, and still cannot tell }
    if (job.Done.Outcome = wrUncertain) and w.Session.Connected then Inc(answered);
  until (job.Done.Outcome <> wrUncertain) or (answered >= 5);
  if job.Done.Outcome = wrUncertain then w.GiveUp;
  FUncertain := False;
end;

procedure TWriteWorker.Run(job: TWriteJob);
var
  w: TSqlWriter;
  i: Integer;
  values: array of TChanges;
begin
  job.Column := -1;
  w := nil;
  try
    case job.Kind of
      wkUndo, wkRedo:
        begin
          if job.Kind = wkUndo then job.Done := FUndo.Undo else job.Done := FUndo.Redo;
          for i := 0 to FTables.Count - 1 do
            if FUndo.Last = TSqlWriter(FWriters[i]) then
            begin
              job.Name := FTables[i];
              job.Table := FUndo.Last.Table;
              w := FUndo.Last;
            end;
        end;
    else
      begin
        w := Writer(job);
        case job.Kind of
          wkChange: job.Done := w.Update(job.Shown[0], job.Changes);
          wkAdd:
            begin
              values := nil;
              SetLength(values, 1);
              values[0] := job.Changes;
              job.Done := w.Insert(values, False);
            end;
        else
          job.Done := w.Delete(job.Shown);
        end;
      end;
    end;
    if (job.Done.Outcome = wrUncertain) and (w <> nil) then Settle(job, w);
    if not (job.Kind in [wkUndo, wkRedo]) then job.NoUndo := FUndo.Add(w, job.Done);
  except
    on e: EDbError do
    begin
      job.Lost := e.ErrClass = ecLost;
      job.Detail := e.Message;
      if w <> nil then
      begin
        job.Refused := PlainError(w.Table, e);
        for i := 0 to High(w.Table.Columns) do
          if SameText(w.Table.Columns[i].Name, e.Column) then job.Column := i;
      end
      else job.Refused := e.Message;
    end;
    on e: Exception do job.Refused := e.Message;
  end;
end;

end.
