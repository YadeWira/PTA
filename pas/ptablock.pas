{ The block model as the container and the library see it (doc/DESIGN.md):
  geometry, memory, encode and decode of one texture. The model itself is
  ptamodel. No exception leaves these functions, nothing is printed and
  nothing ends the process; they are reentrant. }
unit ptablock;

{$I pta.inc}
{$ifopt R-}{$fatal ptablock: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptablock: overflow checks ($Q+) are mandatory}{$endif}

interface

const
  PTA_BC1 = 1; PTA_BC2 = 2; PTA_BC3 = 3; PTA_BC7 = 7;   { as pta.h }
  PTA_CODEC_STORED = 0;        { the blocks as they are; the caller handles it }
  PTA_CODEC_PTA1   = 1;        { "pta1", BC7 }
  PTA_MAX_DIM  = 65536;
  PTA_MAX_MIPS = 17;

type
  TPtaGeom = record
    format: Byte;              { PTA_BCn }
    width, height: LongWord;   { pixels }
    mips: Byte;
  end;

  TPtaModelStatus = (msOK,
    msNotSmaller,    { encode: the output would not fit dstCap }
    msUnsupported,   { a format or codec this build does not code }
    msMemory,        { the workspace could not be had }
    msData,          { decode: the stream is visibly not a valid one }
    msInternal);     { encode: an inconsistency in the coder (a bug) }

{ dimensions in 1..PTA_MAX_DIM, mips from 1 to the 1x1 level, format BC1,
  BC2, BC3 or BC7 }
function PtaGeomValid(const g: TPtaGeom): Boolean;
{ bytes of one level, and of all of them; g must be valid }
function PtaLevelBytes(const g: TPtaGeom; level: Integer): QWord;
function PtaGeomBytes(const g: TPtaGeom): QWord;
{ the codec `a` uses for a format; PTA_CODEC_STORED if none }
function PtaModelCodec(format: Byte): Byte;
{ peak bytes one encode or decode of g allocates, src and dst not counted }
function PtaModelMemory(const g: TPtaGeom): QWord;

{ src: PtaGeomBytes(g) bytes, level 0 first, blocks in row order. dstLen is
  valid only with msOK and is at most dstCap. }
function PtaModelEncode(const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstCap: SizeUInt; out dstLen: SizeUInt): TPtaModelStatus;
{ dstLen must be PtaGeomBytes(g). The caller checks the result's hash. }
function PtaModelDecode(codec: Byte; const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstLen: SizeUInt): TPtaModelStatus;

{ The same with a workspace the caller took (PtaWorkspaceNew of at least
  PtaModelMemory(g) bytes), so that no memory is asked for while coding. }
function PtaWorkspaceNew(size: QWord): Pointer;     { nil when not to be had }
function PtaModelEncodeIn(ws: Pointer; const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstCap: SizeUInt; out dstLen: SizeUInt): TPtaModelStatus;
function PtaModelDecodeIn(ws: Pointer; codec: Byte; const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstLen: SizeUInt): TPtaModelStatus;

var
  { for the tests: decoding fails as a bug in the coder would }
  PtaTestDecodeBug: Boolean = False;

implementation

uses SysUtils, ptamodel, ptasysinfo;

function PtaGeomValid(const g: TPtaGeom): Boolean;
var side: LongWord; levels: Integer;
begin
  if not (g.format in [PTA_BC1, PTA_BC2, PTA_BC3, PTA_BC7]) then Exit(False);
  if (g.width < 1) or (g.width > PTA_MAX_DIM) or (g.height < 1) or (g.height > PTA_MAX_DIM) then Exit(False);
  if g.width > g.height then side := g.width else side := g.height;
  levels := 1;
  while side > 1 do begin
    side := side shr 1;
    Inc(levels);
  end;
  Result := (g.mips >= 1) and (g.mips <= levels);
end;

function PtaLevelBytes(const g: TPtaGeom; level: Integer): QWord;
var w, h: LongWord; block: QWord;
begin
  w := g.width shr level;
  if w = 0 then w := 1;
  h := g.height shr level;
  if h = 0 then h := 1;
  if g.format = PTA_BC1 then block := 8 else block := 16;
  Result := QWord((w + 3) div 4) * QWord((h + 3) div 4) * block;
end;

function PtaGeomBytes(const g: TPtaGeom): QWord;
var i: Integer;
begin
  Result := 0;
  for i := 0 to g.mips - 1 do Result := Result + PtaLevelBytes(g, i);
end;

function PtaModelCodec(format: Byte): Byte;
begin
  if format = PTA_BC7 then Result := PTA_CODEC_PTA1 else Result := PTA_CODEC_STORED;
end;

function PtaModelMemory(const g: TPtaGeom): QWord;
begin
  Result := 0;
  if PtaGeomValid(g) and (g.format = PTA_BC7) then Result := PtamWorkspace(g.width, g.height, g.mips);
end;

function PtaWorkspaceNew(size: QWord): Pointer;
begin
  Result := nil;
  if size > QWord(High(PtrInt)) then Exit;
  try
    GetMem(Result, PtrUInt(size));
  except
    on EOutOfMemory do Result := nil;
  end;
end;

function UseSimd: Boolean;
begin
  Result := PTAM_HAS_SSE2 and (CurrentCpuPath <> cpPlain);
end;

function PtaModelEncodeIn(ws: Pointer; const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstCap: SizeUInt; out dstLen: SizeUInt): TPtaModelStatus;
var n: SizeUInt; r: Integer;
begin
  dstLen := 0;
  if not PtaGeomValid(g) or (g.format <> PTA_BC7) then Exit(msUnsupported);
  if (src = nil) or (dst = nil) or (QWord(srcLen) <> PtaGeomBytes(g)) then Exit(msInternal);
  if ws = nil then Exit(msMemory);
  try
    r := PtamEncode(g.width, g.height, g.mips, src, dst, dstCap, n, ws, UseSimd);
    case r of
      PTAM_OK: begin
        dstLen := n;
        Result := msOK;
      end;
      PTAM_NOT_SMALLER: Result := msNotSmaller;
    else
      Result := msInternal;
    end;
  except
    on EOutOfMemory do Result := msMemory;
    on Exception do Result := msInternal;
  end;
end;

function PtaModelDecodeIn(ws: Pointer; codec: Byte; const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstLen: SizeUInt): TPtaModelStatus;
begin
  if (codec <> PTA_CODEC_PTA1) or not PtaGeomValid(g) or (g.format <> PTA_BC7) then Exit(msUnsupported);
  if ((src = nil) and (srcLen > 0)) or (dst = nil) or (QWord(dstLen) <> PtaGeomBytes(g)) then Exit(msData);
  if ws = nil then Exit(msMemory);
  try
    if PtaTestDecodeBug then raise ERangeError.Create('PtaTestDecodeBug');
    if PtamDecode(g.width, g.height, g.mips, src, srcLen, dst, ws, UseSimd) = PTAM_OK then Result := msOK
    else Result := msData;
  except
    on EOutOfMemory do Result := msMemory;
    on Exception do Result := msInternal;
  end;
end;

function PtaModelEncode(const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstCap: SizeUInt; out dstLen: SizeUInt): TPtaModelStatus;
var ws: Pointer;
begin
  dstLen := 0;
  if not PtaGeomValid(g) or (g.format <> PTA_BC7) then Exit(msUnsupported);
  ws := PtaWorkspaceNew(PtaModelMemory(g));
  Result := PtaModelEncodeIn(ws, g, src, srcLen, dst, dstCap, dstLen);
  if ws <> nil then FreeMem(ws);
end;

function PtaModelDecode(codec: Byte; const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstLen: SizeUInt): TPtaModelStatus;
var ws: Pointer;
begin
  if (codec <> PTA_CODEC_PTA1) or not PtaGeomValid(g) or (g.format <> PTA_BC7) then Exit(msUnsupported);
  ws := PtaWorkspaceNew(PtaModelMemory(g));
  Result := PtaModelDecodeIn(ws, codec, g, src, srcLen, dst, dstLen);
  if ws <> nil then FreeMem(ws);
end;

end.
