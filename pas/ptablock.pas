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
  PTA_BC1 = 1; PTA_BC2 = 2; PTA_BC3 = 3; PTA_BC4 = 4; PTA_BC5 = 5; PTA_BC6H = 6; PTA_BC7 = 7;   { as pta.h }
  PTA_BC6HS = 8;               { BC6H, signed (SF16) }
  { ETC and EAC, in the order of the model's formats }
  PTA_ETC1 = 16; PTA_ETC2_RGB = 17; PTA_ETC2_RGBA1 = 18; PTA_ETC2_RGBA = 19;
  PTA_EAC_R11 = 20; PTA_EAC_R11S = 21; PTA_EAC_RG11 = 22; PTA_EAC_RG11S = 23;
  PTA_FORMATS = [PTA_BC1, PTA_BC2, PTA_BC3, PTA_BC4, PTA_BC5, PTA_BC6H, PTA_BC7, PTA_BC6HS,
    PTA_ETC1..PTA_EAC_RG11S];
  PTA_CODEC_STORED = 0;        { the blocks as they are; the caller handles it }
  PTA_CODEC_PTA1   = 1;        { "pta1", BC7 }
  PTA_CODEC_BCX1   = 2;        { "bcx1", BC1 to BC5 }
  PTA_CODEC_BCH1   = 3;        { "bch1", BC6H and signed BC6H }
  PTA_CODEC_ETX1   = 4;        { "etx1", ETC1, ETC2 and EAC }
  PTA_MAX_DIM  = 65536;
  PTA_MAX_MIPS = 17;

type
  TPtaGeom = record
    format: Byte;              { PTA_BCn }
    width, height: LongWord;   { pixels }
    mips: Byte;
    level: Byte;               { coding level: only 0 (normal) exists }
  end;

  TPtaModelStatus = (msOK,
    msNotSmaller,    { encode: the output would not fit dstCap }
    msUnsupported,   { a format or codec this build does not code }
    msMemory,        { the workspace could not be had }
    msData,          { decode: the stream is visibly not a valid one }
    msInternal);     { encode: an inconsistency in the coder (a bug) }

{ dimensions in 1..PTA_MAX_DIM, mips from 1 to the 1x1 level, format in
  PTA_FORMATS }
function PtaGeomValid(const g: TPtaGeom): Boolean;
{ bytes of one level, and of all of them; g must be valid }
function PtaLevelBytes(const g: TPtaGeom; level: Integer): QWord;
function PtaGeomBytes(const g: TPtaGeom): QWord;
{ the codec `a` uses for a format; PTA_CODEC_STORED if none }
function PtaModelCodec(format: Byte): Byte;
{ A coded texture is made of PtaModelSegments(g) streams (doc/CODEC.md):
  segments 0 .. PtaModelStripes(g) - 1 may be coded or decoded in any order
  and at once; a later one only after all of those. With one segment the
  coded bytes are its stream; with more, a u32 length each (little endian)
  and then the streams. }
function PtaModelSegments(const g: TPtaGeom): Integer;
function PtaModelStripes(const g: TPtaGeom): Integer;
{ the block bytes of a segment, and the workspace it takes }
function PtaModelSegBytes(const g: TPtaGeom; seg: Integer): QWord;
function PtaModelSegMemory(const g: TPtaGeom; seg: Integer): QWord;
{ peak bytes one encode or decode of g on one thread allocates, src and dst
  not counted (the largest segment's workspace) }
function PtaModelMemory(const g: TPtaGeom): QWord;
{ the stream lengths of a coded texture, and where each begins; False when
  the lengths do not add up to codedLen }
function PtaSegSplit(const g: TPtaGeom; coded: PByte; codedLen: SizeUInt;
  var at, len: array of SizeInt): Boolean;

{ src: PtaGeomBytes(g) bytes, level 0 first, blocks in row order. dstLen is
  valid only with msOK and is at most dstCap. }
function PtaModelEncode(const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstCap: SizeUInt; out dstLen: SizeUInt): TPtaModelStatus;
{ dstLen must be PtaGeomBytes(g). The caller checks the result's hash. }
function PtaModelDecode(codec: Byte; const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstLen: SizeUInt): TPtaModelStatus;

{ A workspace comes from the system, not from the heap, and goes back to it
  when freed. }
function PtaWorkspaceNew(size: QWord): Pointer;     { nil when not to be had }
procedure PtaWorkspaceFree(ws: Pointer);            { nil: nothing }

{ One segment, with a workspace the caller took (PtaWorkspaceNew of at least
  PtaModelSegMemory(g, seg) bytes), so that no memory is asked for while
  coding. src and dst of the blocks: the whole texture. }
function PtaModelEncodeSegIn(ws: Pointer; const g: TPtaGeom; seg: Integer; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstCap: SizeUInt; out dstLen: SizeUInt): TPtaModelStatus;
function PtaModelDecodeSegIn(ws: Pointer; codec: Byte; const g: TPtaGeom; seg: Integer; src: PByte;
  srcLen: SizeUInt; dst: PByte; dstLen: SizeUInt): TPtaModelStatus;

var
  { for the tests: decoding fails as a bug in the coder would }
  PtaTestDecodeBug: Boolean = False;

implementation

uses SysUtils, ptamodel, ptasysinfo{$ifdef unix}, BaseUnix{$endif};

{$ifdef windows}
function VirtualAlloc(p: Pointer; size: PtrUInt; kind, protect: LongWord): Pointer; stdcall; external 'kernel32' name 'VirtualAlloc';
function VirtualFree(p: Pointer; size: PtrUInt; kind: LongWord): LongBool; stdcall; external 'kernel32' name 'VirtualFree';
{$endif}

const
  { before a workspace its mapping's size, after it room nothing writes (as
    ptaheap leaves after a block), both kept to a multiple of 16 }
  WS_HEAD = 16;
  WS_TAIL = 16;

function PtaGeomValid(const g: TPtaGeom): Boolean;
var side: LongWord; levels: Integer;
begin
  if not (g.format in PTA_FORMATS) then Exit(False);
  if (g.width < 1) or (g.width > PTA_MAX_DIM) or (g.height < 1) or (g.height > PTA_MAX_DIM) then Exit(False);
  if g.width > g.height then side := g.width else side := g.height;
  levels := 1;
  while side > 1 do begin
    side := side shr 1;
    Inc(levels);
  end;
  Result := (g.mips >= 1) and (g.mips <= levels) and (g.level = 0);
end;

function PtaLevelBytes(const g: TPtaGeom; level: Integer): QWord;
var w, h: LongWord; block: QWord;
begin
  w := g.width shr level;
  if w = 0 then w := 1;
  h := g.height shr level;
  if h = 0 then h := 1;
  if g.format in [PTA_BC1, PTA_BC4, PTA_ETC1, PTA_ETC2_RGB, PTA_ETC2_RGBA1, PTA_EAC_R11, PTA_EAC_R11S] then
    block := 8
  else block := 16;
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
  if format = PTA_BC7 then Result := PTA_CODEC_PTA1
  else if (format = PTA_BC6H) or (format = PTA_BC6HS) then Result := PTA_CODEC_BCH1
  else if format in [PTA_ETC1..PTA_EAC_RG11S] then Result := PTA_CODEC_ETX1
  else if format in PTA_FORMATS then Result := PTA_CODEC_BCX1
  else Result := PTA_CODEC_STORED;
end;

function Coded(const g: TPtaGeom): Boolean;
begin
  Result := PtaGeomValid(g);
end;

function IsBc6(format: Byte): Boolean; inline;
begin
  Result := (format = PTA_BC6H) or (format = PTA_BC6HS);
end;

function IsEtc(format: Byte): Boolean; inline;
begin
  Result := (format >= PTA_ETC1) and (format <= PTA_EAC_RG11S);
end;

function PtaModelSegments(const g: TPtaGeom): Integer;
begin
  if not Coded(g) then Result := 1
  else if g.format = PTA_BC7 then Result := PtamSegments(g.width, g.height, g.mips)
  else if IsBc6(g.format) then Result := PtamhSegments(g.width, g.height, g.mips)
  else if IsEtc(g.format) then Result := PtameSegments(g.width, g.height, g.mips)
  else Result := PtamxSegments(g.width, g.height, g.mips);
end;

function PtaModelStripes(const g: TPtaGeom): Integer;
begin
  if not Coded(g) then Result := 1
  else if g.format = PTA_BC7 then Result := PtamStripes(g.width, g.height, g.mips)
  else if IsBc6(g.format) then Result := PtamhStripes(g.width, g.height, g.mips)
  else if IsEtc(g.format) then Result := PtameStripes(g.width, g.height, g.mips)
  else Result := PtamxStripes(g.width, g.height, g.mips);
end;

function PtaModelSegBytes(const g: TPtaGeom; seg: Integer): QWord;
begin
  if not Coded(g) then Result := PtaGeomBytes(g)
  else if g.format = PTA_BC7 then Result := PtamSegBytes(g.width, g.height, g.mips, seg)
  else if IsBc6(g.format) then Result := PtamhSegBytes(g.width, g.height, g.mips, seg)
  else if IsEtc(g.format) then Result := PtameSegBytes(g.format - PTA_ETC1, g.width, g.height, g.mips, seg)
  else Result := PtamxSegBytes(g.format, g.width, g.height, g.mips, seg);
end;

function PtaModelSegMemory(const g: TPtaGeom; seg: Integer): QWord;
begin
  if not Coded(g) then Result := 0
  else if g.format = PTA_BC7 then Result := PtamSegWorkspace(g.width, g.height, g.mips, seg)
  else if IsBc6(g.format) then Result := PtamhSegWorkspace(g.width, g.height, g.mips, seg)
  else if IsEtc(g.format) then Result := PtameSegWorkspace(g.format - PTA_ETC1, g.width, g.height, g.mips, seg)
  else Result := PtamxSegWorkspace(g.format, g.width, g.height, g.mips, seg);
end;

function PtaModelMemory(const g: TPtaGeom): QWord;
var i: Integer; m: QWord;
begin
  Result := 0;
  for i := 0 to PtaModelSegments(g) - 1 do begin
    m := PtaModelSegMemory(g, i);
    if m > Result then Result := m;
  end;
end;

function PtaSegSplit(const g: TPtaGeom; coded: PByte; codedLen: SizeUInt;
  var at, len: array of SizeInt): Boolean;
var i, k, n: Integer; pos: QWord; v: LongWord;
begin
  n := PtaModelSegments(g);
  if (Length(at) < n) or (Length(len) < n) then Exit(False);
  if n = 1 then begin
    at[0] := 0;
    len[0] := codedLen;
    Exit(True);
  end;
  pos := QWord(n) * 4;
  if pos > codedLen then Exit(False);
  for i := 0 to n - 1 do begin
    v := 0;
    for k := 0 to 3 do v := v or (LongWord(coded[i * 4 + k]) shl (8 * k));
    if QWord(v) > QWord(codedLen) - pos then Exit(False);
    at[i] := SizeInt(pos);
    len[i] := SizeInt(v);
    pos := pos + v;
  end;
  Result := pos = codedLen;
end;

{ Not GetMem: FreePascal's heap gives a large block's chunk back to the
  system only once all of it is free. A small block placed in the chunk's
  spare room kept a freed workspace mapped, and the next one was mapped
  beside it: compressing then took a workspace more than pta_memory says. }
function PtaWorkspaceNew(size: QWord): Pointer;
var p: PByte; all: PtrUInt;
begin
  Result := nil;
  if size > QWord(High(PtrInt) - WS_HEAD - WS_TAIL) then Exit;
  all := PtrUInt(size) + WS_HEAD + WS_TAIL;
  {$ifdef unix}
  p := PByte(fpMmap(nil, all, PROT_READ or PROT_WRITE, MAP_PRIVATE or MAP_ANONYMOUS, -1, 0));
  if p = PByte(-1) then Exit;
  {$else}
  p := VirtualAlloc(nil, all, $3000 { MEM_COMMIT or MEM_RESERVE }, 4 { PAGE_READWRITE });
  if p = nil then Exit;
  {$endif}
  PPtrUInt(p)^ := all;
  Result := p + WS_HEAD;
end;

procedure PtaWorkspaceFree(ws: Pointer);
var p: PByte;
begin
  if ws = nil then Exit;
  p := PByte(ws) - WS_HEAD;
  {$ifdef unix}
  fpMunmap(p, PPtrUInt(p)^);
  {$else}
  VirtualFree(p, 0, $8000 { MEM_RELEASE });
  {$endif}
end;

function Kernels: LongInt;
begin
  case CurrentCpuPath of
    cpSse2: Result := PTAM_SSE2;
    cpAvx2: Result := PTAM_AVX2;
  else
    Result := PTAM_PLAIN;
  end;
end;

function PtaModelEncodeSegIn(ws: Pointer; const g: TPtaGeom; seg: Integer; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstCap: SizeUInt; out dstLen: SizeUInt): TPtaModelStatus;
var n: SizeUInt; r: Integer;
begin
  dstLen := 0;
  if not Coded(g) then Exit(msUnsupported);
  if (src = nil) or (dst = nil) or (QWord(srcLen) <> PtaGeomBytes(g)) then Exit(msInternal);
  if (seg < 0) or (seg >= PtaModelSegments(g)) then Exit(msInternal);
  if ws = nil then Exit(msMemory);
  try
    if g.format = PTA_BC7 then r := PtamEncodeSeg(g.width, g.height, g.mips, seg, src, dst, dstCap, n, ws, Kernels)
    else if IsBc6(g.format) then
      r := PtamhEncodeSeg(g.width, g.height, g.mips, g.format = PTA_BC6HS, seg, src, dst, dstCap, n, ws, Kernels)
    else if IsEtc(g.format) then
      r := PtameEncodeSeg(g.format - PTA_ETC1, g.width, g.height, g.mips, seg, src, dst, dstCap, n, ws, Kernels)
    else r := PtamxEncodeSeg(g.format, g.width, g.height, g.mips, seg, src, dst, dstCap, n, ws, Kernels);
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

function PtaModelDecodeSegIn(ws: Pointer; codec: Byte; const g: TPtaGeom; seg: Integer; src: PByte;
  srcLen: SizeUInt; dst: PByte; dstLen: SizeUInt): TPtaModelStatus;
var r: Integer;
begin
  if not Coded(g) or (codec <> PtaModelCodec(g.format)) then Exit(msUnsupported);
  if ((src = nil) and (srcLen > 0)) or (dst = nil) or (QWord(dstLen) <> PtaGeomBytes(g)) then Exit(msData);
  if (seg < 0) or (seg >= PtaModelSegments(g)) then Exit(msData);
  if ws = nil then Exit(msMemory);
  try
    if PtaTestDecodeBug then raise ERangeError.Create('PtaTestDecodeBug');
    if g.format = PTA_BC7 then r := PtamDecodeSeg(g.width, g.height, g.mips, seg, src, srcLen, dst, ws, Kernels)
    else if IsBc6(g.format) then
      r := PtamhDecodeSeg(g.width, g.height, g.mips, g.format = PTA_BC6HS, seg, src, srcLen, dst, ws, Kernels)
    else if IsEtc(g.format) then
      r := PtameDecodeSeg(g.format - PTA_ETC1, g.width, g.height, g.mips, seg, src, srcLen, dst, ws, Kernels)
    else r := PtamxDecodeSeg(g.format, g.width, g.height, g.mips, seg, src, srcLen, dst, ws, Kernels);
    if r = PTAM_OK then Result := msOK else Result := msData;
  except
    on EOutOfMemory do Result := msMemory;
    on Exception do Result := msInternal;
  end;
end;

{ the segments one after another }
function PtaModelEncode(const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstCap: SizeUInt; out dstLen: SizeUInt): TPtaModelStatus;
var ws: Pointer; i, k, n: Integer; pos, got: SizeUInt;
begin
  dstLen := 0;
  if not Coded(g) then Exit(msUnsupported);
  n := PtaModelSegments(g);
  pos := 0;
  if n > 1 then pos := SizeUInt(n) * 4;
  if pos >= dstCap then Exit(msNotSmaller);
  ws := PtaWorkspaceNew(PtaModelMemory(g));
  Result := msOK;
  for i := 0 to n - 1 do begin
    Result := PtaModelEncodeSegIn(ws, g, i, src, srcLen, dst + pos, dstCap - pos, got);
    if Result <> msOK then Break;
    if n > 1 then
      for k := 0 to 3 do dst[i * 4 + k] := Byte(got shr (8 * k));
    pos := pos + got;
  end;
  PtaWorkspaceFree(ws);
  if Result = msOK then dstLen := pos;
end;

function PtaModelDecode(codec: Byte; const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstLen: SizeUInt): TPtaModelStatus;
var ws: Pointer; i, n: Integer; at, len: array of SizeInt;
begin
  if not Coded(g) or (codec <> PtaModelCodec(g.format)) then Exit(msUnsupported);
  if ((src = nil) and (srcLen > 0)) or (dst = nil) or (QWord(dstLen) <> PtaGeomBytes(g)) then Exit(msData);
  n := PtaModelSegments(g);
  at := nil;
  len := nil;
  ws := nil;
  try
    SetLength(at, n);
    SetLength(len, n);
    if not PtaSegSplit(g, src, srcLen, at, len) then Exit(msData);
    ws := PtaWorkspaceNew(PtaModelMemory(g));
    Result := msOK;
    for i := 0 to n - 1 do begin
      Result := PtaModelDecodeSegIn(ws, codec, g, i, src + at[i], len[i], dst, dstLen);
      if Result <> msOK then Break;
    end;
  except
    on EOutOfMemory do Result := msMemory;
  end;
  PtaWorkspaceFree(ws);
end;

end.
