{ Out of memory as an exception that can be raised, for libpta and for the
  command.

  When the heap cannot grow, the runtime raises EOutOfMemory, and raising
  takes a little memory itself (and, on Windows, stack to be committed):
  with none left that fails too, and the process ends, the program that
  loaded the library with it. Here some memory is set aside when a call
  begins, in several pieces, and one is given back just before each
  exception is raised, so that it can be; the library's exports turn it into
  PTA_E_MEMORY. Nothing happens in a program that never calls ArmReserve. }
unit ptareserve;

{$mode objfpc}{$H+}

interface

{ Sets the reserve aside, what of it is not there. False: there is not the
  memory for it, or for a thread's variables: the caller returns
  out-of-memory without going further. Touches no thread variable, so a
  host's thread may call it first. }
function ArmReserve: Boolean;

implementation

uses SysUtils{$ifdef unix}, BaseUnix{$endif}{$ifdef windows}, Windows{$endif};

const
  PIECES = 8;
  PIECE = 1024 * 1024;   { the heap grows by 256 KiB at a time for small blocks }
  { what the runtime may take, unchecked, for the variables of a host's
    thread the first time it comes in }
  THREAD_VARS = 1024 * 1024;
  { stack committed ahead, on Windows, for what raising takes }
  STACK_AHEAD = 64 * 1024;

var
  blocks: array[0..PIECES - 1] of Pointer;
  hooked: LongInt = 0;
  old: TErrorProc = nil;

{$ifdef unix}
{ libc's: errno where the thread always has it (FreePascal's is one of the
  thread variables in question) }
function c_mmap(p: Pointer; size: SizeUInt; prot, flags, fd: LongInt; ofs: PtrInt): Pointer; cdecl;
  external 'c' name 'mmap';
function c_munmap(p: Pointer; size: SizeUInt): LongInt; cdecl; external 'c' name 'munmap';

function Map(size: SizeUInt): Pointer;
begin
  Result := c_mmap(nil, size, PROT_READ or PROT_WRITE, MAP_PRIVATE or MAP_ANONYMOUS, -1, 0);
  if Result = Pointer(-1) then Result := nil;
end;

procedure Unmap(p: Pointer; size: SizeUInt);
begin
  c_munmap(p, size);
end;

procedure CommitStack;
begin
end;
{$else}
function Map(size: SizeUInt): Pointer;
begin
  Result := VirtualAlloc(nil, size, MEM_COMMIT or MEM_RESERVE, PAGE_READWRITE);
end;

procedure Unmap(p: Pointer; size: SizeUInt);
begin
  VirtualFree(p, 0, MEM_RELEASE);
end;

{ the pages of the next STACK_AHEAD bytes of stack, committed while there is
  memory for it }
procedure CommitStack;
var room: array[0..STACK_AHEAD - 1] of Byte;
begin
  FillChar(room, SizeOf(room), 0);
end;
{$endif}

procedure Failing(errNo: LongInt; address: CodePointer; frame: Pointer);
var p: Pointer; i: Integer;
begin
  if errNo = 203 then
    for i := 0 to PIECES - 1 do begin
      p := System.InterlockedExchange(blocks[i], nil);
      if p <> nil then begin
        Unmap(p, PIECE);
        Break;
      end;
    end;
  if old <> nil then old(errNo, address, frame);
end;

function ArmReserve: Boolean;
var p: Pointer; i: Integer;
begin
  p := Map(THREAD_VARS);
  if p = nil then Exit(False);
  Unmap(p, THREAD_VARS);
  if System.InterlockedExchange(hooked, 1) = 0 then begin
    old := ErrorProc;
    ErrorProc := @Failing;
  end;
  for i := 0 to PIECES - 1 do begin
    if blocks[i] <> nil then Continue;
    p := Map(PIECE);
    if p = nil then Exit(False);
    if System.InterlockedCompareExchange(blocks[i], p, nil) <> nil then Unmap(p, PIECE);
  end;
  CommitStack;
  Result := True;
end;

end.
