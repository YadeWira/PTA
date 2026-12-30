{ Ported from PJA's pas/pjathread.pas via PMPA and POA.

  Threads the main thread can wait for without a nap, started only when
  there is room for them.

  FreePascal's TThread.WaitFor, on Unix and called from the main thread,
  polls: CheckSynchronize(100) until the thread is finished, and nothing
  wakes that wait when a thread merely ends. So it returned up to 100 ms
  after the thread did. The command works on the main thread too (one file,
  or the last of several) and waits there for the other workers and the
  committer: in PJA, `pja a -th 2` on a 15 KB photo took 110 ms instead of
  33 because of it. TJoinThread sets an event once the thread is done, and
  Join waits for it before WaitFor, which then joins at once.

  Memory: on Unix a new thread's variables are taken by the thread itself
  as it starts, and the runtime does not check that it got them: with no
  memory left the process dies there. So a thread is created only with room
  to spare (RoomForThread), and the creator waits for it to be running
  (Launch) before anything else is taken; it then waits for Release, so
  that the threads already there take nothing while the next ones start.
  MemLock keeps other calls' large requests out of that moment. A program
  that loads the library can still take the room itself: very unlikely, not
  impossible. }
unit ptathread;

{$I pta.inc}
{$ifopt R-}{$fatal ptathread: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptathread: overflow checks ($Q+) are mandatory}{$endif}

interface

uses Classes;

const
  THREAD_STACK = 1024 * 1024;
  { what must be left beside a new thread's stack, or beside a workspace
    taken for one more thread }
  MEM_MARGIN = 16 * 1024 * 1024;

type
  TJoinThread = class(TThread)
  private
    doneEvent, startedEvent, gateEvent: PRTLEvent;
    room: Pointer;           { for the thread to start (ptareserve: Windows) }
  protected
    procedure DoTerminate; override;
    procedure Execute; override;
    { the thread's work }
    procedure Run; virtual; abstract;
  public
    { EThread when there is no memory for a thread (ptareserve): here, before
      there is an object, since FreePascal 3.2.2's TThread.Destroy breaks
      every later thread if TThread.Create did not run }
    class function NewInstance: TObject; override;
    constructor Create;
    destructor Destroy; override;
    { starts the thread and returns once it is running (it then waits) }
    procedure Launch;
    { lets a launched thread do its work }
    procedure Release;
    { WaitFor without its 100 ms naps; only for a thread that was released }
    procedure Join;
  end;

{ one at a time: starting a thread, or taking a large block }
procedure MemLock;
procedure MemUnlock;
{ whether `bytes` of memory can be had now (asked for and given back) }
function Room(bytes: PtrUInt): Boolean;
{ Room for one more thread, and what its end will need is there }
function RoomForThread: Boolean;

implementation

uses SysUtils, ptareserve
  {$ifdef unix}, BaseUnix{$endif}
  {$ifdef linux}, dynlibs{$endif}
  {$ifdef windows}, Windows{$endif};

var
  memGate: LongInt = 0;
  {$ifdef linux}
  unwinder: LongInt = 0;    { 0 not looked at, 1 there, 2 not }
  {$endif}

procedure MemLock;
begin
  while InterlockedExchange(memGate, 1) <> 0 do Sleep(1);
end;

procedure MemUnlock;
begin
  InterlockedExchange(memGate, 0);
end;

function Room(bytes: PtrUInt): Boolean;
var p: Pointer;
begin
  {$ifdef unix}
  p := fpMmap(nil, bytes, PROT_READ or PROT_WRITE, MAP_PRIVATE or MAP_ANONYMOUS, -1, 0);
  Result := p <> Pointer(-1);
  if Result then fpMunmap(p, bytes);
  {$else}
  p := VirtualAlloc(nil, bytes, MEM_COMMIT or MEM_RESERVE, PAGE_READWRITE);
  Result := p <> nil;
  if Result then VirtualFree(p, 0, MEM_RELEASE);
  {$endif}
end;

function RoomForThread: Boolean;
begin
  {$ifdef linux}
  { glibc loads libgcc_s when a thread first ends, and aborts the process if
    there is no memory for it then: loaded here, before there is a thread }
  if unwinder = 0 then
    if (LoadLibrary('libgcc_s.so.1') <> NilHandle) or Room(64 * 1024 * 1024) then unwinder := 1
    else unwinder := 2;
  if unwinder = 2 then Exit(False);
  {$endif}
  Result := Room(THREAD_STACK + MEM_MARGIN);
end;

class function TJoinThread.NewInstance: TObject;
var held: Pointer;
begin
  if not HoldRoom(held) then raise EThread.Create('no memory for a thread');
  try
    Result := inherited NewInstance;
  except
    if held <> nil then ThreadStarting(held);
    raise;
  end;
  TJoinThread(Result).room := held;
end;

constructor TJoinThread.Create;
begin
  { before the thread exists: started at once, it may end before the
    inherited constructor returns }
  doneEvent := RTLEventCreate;
  startedEvent := RTLEventCreate;
  gateEvent := RTLEventCreate;
  OurThread(True);
  try
    inherited Create(True, THREAD_STACK);
  finally
    OurThread(False);
  end;
  ThreadBegun;
end;

destructor TJoinThread.Destroy;
begin
  { one never launched, or not created }
  if room <> nil then ThreadStarting(room);
  inherited Destroy;
  if doneEvent <> nil then RTLEventDestroy(doneEvent);
  if startedEvent <> nil then RTLEventDestroy(startedEvent);
  if gateEvent <> nil then RTLEventDestroy(gateEvent);
  doneEvent := nil; startedEvent := nil; gateEvent := nil;
end;

procedure TJoinThread.Execute;
begin
  RTLEventSetEvent(startedEvent);
  RTLEventWaitFor(gateEvent);
  Run;
end;

procedure TJoinThread.Launch;
begin
  ThreadStarting(room);
  Start;
  ThreadStarted;
  RTLEventWaitFor(startedEvent);
end;

procedure TJoinThread.Release;
begin
  RTLEventSetEvent(gateEvent);
end;

procedure TJoinThread.DoTerminate;
begin
  inherited DoTerminate;
  RTLEventSetEvent(doneEvent);
end;

procedure TJoinThread.Join;
begin
  { the event stays set once set: a thread already done does not wait }
  if GetCurrentThreadID = MainThreadID then RTLEventWaitFor(doneEvent);
  WaitFor;
end;

end.
