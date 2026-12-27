{ Work items run on several threads: a file's textures (ptaformat).

  ParallelFor(n, slots, job) calls job(i, slot) once for each i in 0 .. n-1,
  on up to `slots` threads, the caller's one of them (slot 0). Slot s does
  item s first and then takes the next index until none is left, so what a
  caller sets up for slot s has to fit item s and every item after it (the
  caller orders the items by what they need). Which thread does which index
  changes nothing a job writes, so the outputs do not depend on the threads.

  A thread there is no room for, or the system refuses, leaves the work to
  the others. A job should take no memory: everything is set up before. The
  first exception a job raises (by index) is raised again on the caller once
  every thread is done; the indexes not yet taken are then skipped. }
unit ptapar;

{$I pta.inc}
{$ifopt R-}{$fatal ptapar: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptapar: overflow checks ($Q+) are mandatory}{$endif}

interface

uses Classes, SysUtils, ptathread;

type
  TSlotJob = procedure(i: SizeInt; slot: Integer) of object;

procedure ParallelFor(n: SizeInt; slots: Integer; job: TSlotJob);

implementation

type
  TRun = class
    n: SizeInt;
    next: LongInt;
    failed: LongInt;
    job: TSlotJob;
    errs: array of TObject;
    procedure One(k: SizeInt; slot: Integer);
    procedure Work(slot: Integer);
  end;

  TRunThread = class(TJoinThread)
    work: TRun;
    slot: Integer;
    procedure Run; override;
  end;

procedure TRun.One(k: SizeInt; slot: Integer);
begin
  try
    job(k, slot);
  except
    errs[k] := TObject(AcquireExceptionObject);
    InterLockedExchange(failed, 1);
  end;
end;

procedure TRun.Work(slot: Integer);
var k: LongInt;
begin
  if failed = 0 then One(slot, slot);
  repeat
    k := InterLockedIncrement(next) - 1;
    if (k >= n) or (failed <> 0) then Break;
    One(k, slot);
  until False;
end;

procedure TRunThread.Run;
begin
  work.Work(slot);
end;

procedure ParallelFor(n: SizeInt; slots: Integer; job: TSlotJob);
var r: TRun; pool: array of TRunThread; i, made: SizeInt; e: TObject; t: TRunThread;
begin
  if n <= 0 then Exit;
  if n > High(LongInt) then raise Exception.Create('ParallelFor: too many items');
  if slots > n then slots := n;
  if slots < 1 then slots := 1;
  r := TRun.Create;
  pool := nil;
  made := 0;
  try
    r.n := n; r.failed := 0; r.job := job;
    SetLength(r.errs, n);
    SetLength(pool, slots - 1);
    while made < Length(pool) do begin
      t := nil;
      MemLock;
      try
        if RoomForThread then
          try
            t := TRunThread.Create;
          except
            { no thread or no memory for one: the others do the work }
            on Exception do t := nil;
          end;
        if t <> nil then begin
          t.work := r;
          t.slot := made + 1;
          pool[made] := t;
          Inc(made);
          t.Launch;
        end;
      finally
        MemUnlock;
      end;
      if t = nil then Break;
    end;
    { the first `made + 1` items are the slots' own }
    r.next := made + 1;
    for i := 0 to made - 1 do pool[i].Release;
    r.Work(0);
  finally
    { a thread that was launched is always released and joined before r goes }
    if (made > 0) and (r.next = 0) then begin
      r.failed := 1;
      r.next := n;
      for i := 0 to made - 1 do pool[i].Release;
    end;
    for i := 0 to made - 1 do begin pool[i].Join; pool[i].Free; end;
    e := nil;
    for i := 0 to High(r.errs) do
      if r.errs[i] <> nil then begin
        if e = nil then e := r.errs[i] else r.errs[i].Free;
      end;
    r.Free;
    if e <> nil then raise e;
  end;
end;

end.
