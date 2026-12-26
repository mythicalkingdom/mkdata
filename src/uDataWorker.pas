unit uDataWorker;
{$mode objfpc}{$H+}
{ A thread with a session of its own, read-only for its whole life (DESIGN section 10).  Work is handed to it as jobs; each
  comes back through Take, done, failed or dropped.  No LCL: whoever owns the worker asks for the answers. }

interface

uses
  Classes, SysUtils, uDbTypes, uDbSession, uDbPg, uDbMy, uDbLite;

type
  TJob = class
  public
    Owner: Integer;                  { which rows it was asked for; 0 the source itself }
    Urgent: Boolean;                 { goes before what waits }
    Dropped: Boolean;                { never run }
    Error: string;                   { '' it worked }
    ErrClass: TDbErrorClass;
    NeedPassword: Boolean;
    procedure Execute(s: TDbSession); virtual; abstract;
  end;

  TWorker = class(TThread)
  private
    FConn: TDbConn;
    FPassword: string;
    FSession: TDbSession;
    FLock: TRTLCriticalSection;
    FWake: PRTLEvent;
    FWaiting, FDone: TFPList;
    FCurrent: TJob;
    FSince: QWord;
    FCancels: LongInt;               { helper threads still using the session }
    procedure CancelSession;
  protected
    procedure Execute; override;
  public
    constructor Create(const conn: TDbConn; const password: string);
    destructor Destroy; override;
    procedure Add(job: TJob);
    function Take: TJob;                        { nil: nothing has come back }
    procedure Forget(owner: Integer);           { drop what waits for it, stop what runs }
    procedure CancelAll;
    function BusyMs: Int64;                     { how long the running job has run; -1 none }
    function CurrentJob: TJob;                     { only to look at its class }
    function Idle: Boolean;                     { nothing waiting, running or to be taken }
    procedure Stop;                             { instead of Free: never waits for a dead line }
  end;

implementation

type
  { PostgreSQL's cancel makes a connection of its own, which can hang too: nobody waits for it }
  TCancelThread = class(TThread)
    Worker: TWorker;
    procedure Execute; override;
  end;

procedure TCancelThread.Execute;
begin
  try
    Worker.FSession.Cancel;
  finally
    InterlockedDecrement(Worker.FCancels);
  end;
end;

constructor TWorker.Create(const conn: TDbConn; const password: string);
begin
  FConn := conn;
  FPassword := password;
  case conn.Kind of
    skPostgres: FSession := TPgSession.Create;
    skMysql: FSession := TMySession.Create;
  else
    FSession := TLiteSession.Create;
  end;
  InitCriticalSection(FLock);
  FWake := RTLEventCreate;
  FWaiting := TFPList.Create;
  FDone := TFPList.Create;
  inherited Create(False);
end;

destructor TWorker.Destroy;
var
  i: Integer;
begin
  while FCancels > 0 do Sleep(5);
  for i := 0 to FWaiting.Count - 1 do TJob(FWaiting[i]).Free;
  for i := 0 to FDone.Count - 1 do TJob(FDone[i]).Free;
  FWaiting.Free;
  FDone.Free;
  FSession.Free;
  RTLEventDestroy(FWake);
  DoneCriticalSection(FLock);
  inherited Destroy;
end;

procedure TWorker.Execute;
var
  job: TJob;
begin
  while not Terminated do
  begin
    EnterCriticalSection(FLock);
    job := nil;
    if FWaiting.Count > 0 then
    begin
      job := TJob(FWaiting[0]);
      FWaiting.Delete(0);
      FCurrent := job;
      FSince := GetTickCount64;
    end;
    LeaveCriticalSection(FLock);
    if job = nil then
    begin
      RTLEventWaitFor(FWake, 200);
      continue;
    end;
    try
      if not FSession.Connected then
      try
        FSession.Connect(FConn, FPassword, True);
      except
        on e: EDbError do
        begin
          { whatever kept it from connecting, there is no connection }
          job.NeedPassword := e.NeedPassword;
          if e.ErrClass <> ecDenied then e.ErrClass := ecLost;
          raise;
        end;
      end;
      job.Execute(FSession);
    except
      on e: EDbError do
      begin
        job.Error := e.Message;
        job.ErrClass := e.ErrClass;
      end;
      on e: Exception do
      begin
        job.Error := e.Message;
        job.ErrClass := ecOther;
      end;
    end;
    EnterCriticalSection(FLock);
    FCurrent := nil;
    FDone.Add(job);
    LeaveCriticalSection(FLock);
  end;
end;

procedure TWorker.Add(job: TJob);
var
  i, urgent: Integer;
begin
  EnterCriticalSection(FLock);
  if job.Urgent then
  begin
    FWaiting.Insert(0, job);
    { a scroll bar dragged about asks for much that is no longer looked at: the newest three are enough }
    urgent := 0;
    i := 0;
    while i < FWaiting.Count do
    begin
      if TJob(FWaiting[i]).Urgent then Inc(urgent);
      if TJob(FWaiting[i]).Urgent and (urgent > 3) then
      begin
        TJob(FWaiting[i]).Dropped := True;
        FDone.Add(FWaiting[i]);
        FWaiting.Delete(i);
      end
      else Inc(i);
    end;
  end
  else FWaiting.Add(job);
  LeaveCriticalSection(FLock);
  RTLEventSetEvent(FWake);
end;

function TWorker.Take: TJob;
begin
  Result := nil;
  EnterCriticalSection(FLock);
  if FDone.Count > 0 then
  begin
    Result := TJob(FDone[0]);
    FDone.Delete(0);
  end;
  LeaveCriticalSection(FLock);
end;

procedure TWorker.CancelSession;
var
  t: TCancelThread;
begin
  InterlockedIncrement(FCancels);
  t := TCancelThread.Create(True);
  t.Worker := Self;
  t.FreeOnTerminate := True;
  t.Start;
end;

procedure TWorker.Forget(owner: Integer);
var
  i: Integer;
  running: Boolean;
begin
  EnterCriticalSection(FLock);
  for i := FWaiting.Count - 1 downto 0 do
    if TJob(FWaiting[i]).Owner = owner then
    begin
      TJob(FWaiting[i]).Free;
      FWaiting.Delete(i);
    end;
  running := (FCurrent <> nil) and (FCurrent.Owner = owner);
  LeaveCriticalSection(FLock);
  if running then CancelSession;
end;

procedure TWorker.CancelAll;
var
  i: Integer;
  running: Boolean;
begin
  EnterCriticalSection(FLock);
  for i := 0 to FWaiting.Count - 1 do
  begin
    TJob(FWaiting[i]).Dropped := True;
    FDone.Add(FWaiting[i]);
  end;
  FWaiting.Clear;
  running := FCurrent <> nil;
  LeaveCriticalSection(FLock);
  if running then CancelSession;
end;

function TWorker.BusyMs: Int64;
begin
  EnterCriticalSection(FLock);
  if FCurrent = nil then Result := -1 else Result := GetTickCount64 - FSince;
  LeaveCriticalSection(FLock);
end;

function TWorker.CurrentJob: TJob;
begin
  Result := FCurrent;
end;

function TWorker.Idle: Boolean;
begin
  EnterCriticalSection(FLock);
  Result := (FCurrent = nil) and (FWaiting.Count = 0) and (FDone.Count = 0);
  LeaveCriticalSection(FLock);
end;

procedure TWorker.Stop;
var
  busy: Boolean;
begin
  EnterCriticalSection(FLock);
  busy := FCurrent <> nil;
  LeaveCriticalSection(FLock);
  if busy then
  begin
    { it frees itself when the statement ends; the program ending ends it too }
    CancelSession;
    FreeOnTerminate := True;
    Terminate;
    RTLEventSetEvent(FWake);
  end
  else
  begin
    Terminate;
    RTLEventSetEvent(FWake);
    WaitFor;
    Free;
  end;
end;

end.
