{ The .pta container, format 1 (doc/FORMAT.md): writing, reading with every
  limit checked before anything is allocated or decoded, the textures coded
  and decoded on threads, and the check of a result (size and BLAKE3-128).
  The blocks go through ptablock, the model's unit; nothing here looks into
  them. }
unit ptaformat;

{$I pta.inc}
{$ifopt R-}{$fatal ptaformat: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptaformat: overflow checks ($Q+) are mandatory}{$endif}

interface

uses SysUtils, ptablake3, ptalimits, ptablock;

const
  PTA_FORMAT = 1;
  PTA_FLAG_STORED = 1;
  PTA_HEADER = 32;        { the fixed part, before the extension }
  PTA_MAX_EXT = 15;

  PTA_SRC_RAW = 0; PTA_SRC_DDS = 1; PTA_SRC_KTX1 = 2; PTA_SRC_KTX2 = 3; PTA_SRC_PKM = 4;
  PTA_SOURCE_NAMES: array[0..4] of string = ('raw blocks', 'DDS', 'KTX 1', 'KTX 2', 'PKM');

  SEG_WRAP = 0;           { the next len wrapper bytes }
  SEG_LEVEL = 1;          { level `level` of texture `tex` }
  SEG_TEX = 2;            { all of texture `tex`, largest level first }

type
  EPtaData = class(Exception);    { damaged, or not a .pta }
  EPtaNewer = class(Exception);   { written by a newer PTA }
  EPtaLimit = class(Exception);   { over the size limit }
  EPtaBug = class(Exception);     { a result that does not verify }

  TPtaSegment = record
    kind: Byte;
    len: LongWord;
    tex: LongWord;
    level: Byte;
  end;

  { How an original splits into textures and wrapper bytes. With no segments
    the original is the textures one after another. }
  TPtaLayout = record
    source: Byte;
    textures: array of TPtaGeom;
    segs: array of TPtaSegment;
    segCount: SizeInt;
  end;

  TPtaTexture = record
    geom: TPtaGeom;
    codec: Byte;
    codedLen: LongWord;
    codedAt: SizeInt;      { where its coded bytes are in the .pta }
  end;

  { a .pta's headers }
  TPtaContainer = record
    format, flags, source: Byte;
    ext: string;
    origSize: QWord;
    hash: THash16;
    stored: Boolean;
    payloadAt: SizeInt;
    textures: array of TPtaTexture;
    layout: TPtaLayout;
    wrapAt, wrapLen: SizeInt;
  end;

procedure LayoutInit(out lay: TPtaLayout; source: Byte);
procedure AddTexture(var lay: TPtaLayout; const g: TPtaGeom);
procedure AddWrap(var lay: TPtaLayout; len: SizeInt);      { nothing when len is 0 }
procedure AddLevel(var lay: TPtaLayout; tex, level: Integer);
procedure AddWhole(var lay: TPtaLayout; tex: Integer);

function PtaIsPta(const p: TBytes): Boolean;
{ Reads and checks the headers; nothing is decoded. maxOutput caps the
  original's size. Raises EPtaData, EPtaNewer or EPtaLimit. }
procedure PtaParse(const p: TBytes; maxOutput: QWord; out c: TPtaContainer);

{ orig kept whole }
function PtaStore(const orig: TBytes; source: Byte; const ext: string): TBytes;

{ orig, split as lay says, as a .pta. Stored when lay has no textures or the
  coded form would not be smaller. verify: the .pta is decoded back and
  compared before it is returned (EPtaBug if it differs). }
function PtaPack(const orig: TBytes; const lay: TPtaLayout; const ext: string;
                 threads: Integer; verify: Boolean): TBytes;

{ A .pta back to its original. hashOk False when the bytes do not have the
  size's BLAKE3-128 the header carries: the caller must not use them. }
function PtaUnpack(const p: TBytes; maxOutput: QWord; threads: Integer;
                   out c: TPtaContainer; out hashOk: Boolean): TBytes;

{ for textures coded on `threads` threads: the bytes of all the workspaces
  PtaPack and PtaUnpack take, the bytes of the coded buffers PtaPack takes,
  and the number of work items }
procedure PtaCodingMemory(const geoms: array of TPtaGeom; threads: Integer;
                          out workspaces, buffers: QWord; out items: SizeInt);

{ whether the stored flag is set in the header of p }
function PtaStoredBytes(const p: TBytes): Boolean;

implementation

uses ptapar, ptastage, ptathread;

procedure LayoutInit(out lay: TPtaLayout; source: Byte);
begin
  lay := Default(TPtaLayout);
  lay.source := source;
end;

procedure AddTexture(var lay: TPtaLayout; const g: TPtaGeom);
var n: SizeInt;
begin
  n := Length(lay.textures);
  SetLength(lay.textures, n + 1);
  lay.textures[n] := g;
end;

procedure AddSeg(var lay: TPtaLayout; kind: Byte; len, tex: LongWord; level: Byte);
begin
  if lay.segCount >= MAX_SEGMENTS then raise EPtaData.Create('too many segments');
  if lay.segCount = Length(lay.segs) then SetLength(lay.segs, 2 * lay.segCount + 16);
  lay.segs[lay.segCount].kind := kind;
  lay.segs[lay.segCount].len := len;
  lay.segs[lay.segCount].tex := tex;
  lay.segs[lay.segCount].level := level;
  Inc(lay.segCount);
end;

procedure AddWrap(var lay: TPtaLayout; len: SizeInt);
begin
  if len > 0 then AddSeg(lay, SEG_WRAP, len, 0, 0);
end;

procedure AddLevel(var lay: TPtaLayout; tex, level: Integer);
begin AddSeg(lay, SEG_LEVEL, 0, tex, level); end;

procedure AddWhole(var lay: TPtaLayout; tex: Integer);
begin AddSeg(lay, SEG_TEX, 0, tex, 0); end;

{ where each texture starts in the buffer of all blocks, and its length }
procedure TextureOffsets(const geoms: array of TPtaGeom; out at, len: array of SizeInt; out total: SizeInt);
var i: Integer;
begin
  total := 0;
  for i := 0 to High(geoms) do begin
    at[i] := total;
    len[i] := PtaGeomBytes(geoms[i]);
    total := total + len[i];
  end;
end;

{ Walks the segments over the original: toOrig False takes it apart into
  blocks and wrap, True puts it together. Every length was checked. }
procedure Walk(const lay: TPtaLayout; var orig, blocks, wrap: TBytes; toOrig: Boolean);
var at, len: array of SizeInt; total, pos, wpos, k, n, off: SizeInt; i, lv: Integer;

  procedure Span(var other: TBytes; otherAt, count: SizeInt);
  begin
    if (count < 0) or (pos + count > Length(orig)) or (otherAt + count > Length(other)) then
      raise EPtaData.Create('a segment past the end');
    if count > 0 then begin
      if toOrig then Move(other[otherAt], orig[pos], count)
      else Move(orig[pos], other[otherAt], count);
    end;
    Inc(pos, count);
  end;

begin
  at := nil; len := nil;
  SetLength(at, Length(lay.textures));
  SetLength(len, Length(lay.textures));
  TextureOffsets(lay.textures, at, len, total);
  pos := 0; wpos := 0;
  for k := 0 to lay.segCount - 1 do
    case lay.segs[k].kind of
      SEG_WRAP: begin
        n := lay.segs[k].len;
        Span(wrap, wpos, n);
        Inc(wpos, n);
      end;
      SEG_LEVEL: begin
        i := lay.segs[k].tex;
        off := at[i];
        for lv := 0 to lay.segs[k].level - 1 do off := off + SizeInt(PtaLevelBytes(lay.textures[i], lv));
        Span(blocks, off, PtaLevelBytes(lay.textures[i], lay.segs[k].level));
      end;
    else
      i := lay.segs[k].tex;
      Span(blocks, at[i], len[i]);
    end;
  if (pos <> Length(orig)) or (wpos <> Length(wrap)) then
    raise EPtaData.Create('the segments do not add up to the original');
end;

{ every level of every texture exactly once, the sizes adding up }
procedure CheckLayout(const lay: TPtaLayout; origSize, wrapLen: QWord);
var seen: array of LongWord; total, wraps: QWord; k: SizeInt; i, lv: Integer; bits, all: LongWord;
begin
  total := 0;
  for i := 0 to High(lay.textures) do begin
    total := total + PtaGeomBytes(lay.textures[i]);
    if total > origSize then raise EPtaData.Create('the textures are larger than the original');
  end;
  if lay.segCount = 0 then begin
    if (wrapLen <> 0) or (total <> origSize) then raise EPtaData.Create('the sizes do not add up');
    Exit;
  end;
  if total + wrapLen <> origSize then raise EPtaData.Create('the sizes do not add up');
  seen := nil;
  SetLength(seen, Length(lay.textures));
  wraps := 0;
  for k := 0 to lay.segCount - 1 do begin
    if lay.segs[k].kind = SEG_WRAP then begin
      wraps := wraps + lay.segs[k].len;
      if wraps > wrapLen then raise EPtaData.Create('the wrapper lengths do not add up');
      Continue;
    end;
    if lay.segs[k].tex >= LongWord(Length(lay.textures)) then raise EPtaData.Create('a segment of no texture');
    i := lay.segs[k].tex;
    all := (LongWord(1) shl lay.textures[i].mips) - 1;
    if lay.segs[k].kind = SEG_TEX then bits := all
    else begin
      lv := lay.segs[k].level;
      if lv >= lay.textures[i].mips then raise EPtaData.Create('a segment of no level');
      bits := LongWord(1) shl lv;
    end;
    if seen[i] and bits <> 0 then raise EPtaData.Create('a level placed twice');
    seen[i] := seen[i] or bits;
  end;
  if wraps <> wrapLen then raise EPtaData.Create('the wrapper lengths do not add up');
  for i := 0 to High(lay.textures) do
    if seen[i] <> (LongWord(1) shl lay.textures[i].mips) - 1 then raise EPtaData.Create('a level is not placed');
end;

function PtaIsPta(const p: TBytes): Boolean;
begin
  Result := (Length(p) >= 4) and (p[0] = Ord('P')) and (p[1] = Ord('T')) and (p[2] = Ord('A')) and (p[3] = $1A);
end;

function PtaStoredBytes(const p: TBytes): Boolean;
begin
  Result := (Length(p) > 5) and (p[5] and PTA_FLAG_STORED <> 0);
end;

function ExtChar(c: Char): Boolean;
begin
  Result := c in ['A'..'Z', 'a'..'z', '0'..'9', '_', '-'];
end;

procedure PtaParse(const p: TBytes; maxOutput: QWord; out c: TPtaContainer);
var pos: SizeInt;

  procedure Need(n: SizeInt);
  begin
    if (n < 0) or (n > Length(p) - pos) then raise EPtaData.Create('the .pta is cut short');
  end;

  function U8: Byte;
  begin Need(1); Result := p[pos]; Inc(pos); end;

  function U32: LongWord;
  begin
    Need(4);
    Result := LongWord(p[pos]) or (LongWord(p[pos + 1]) shl 8) or (LongWord(p[pos + 2]) shl 16) or
              (LongWord(p[pos + 3]) shl 24);
    Inc(pos, 4);
  end;

  function U64: QWord;
  var lo, hi: LongWord;
  begin
    lo := U32; hi := U32;
    Result := (QWord(hi) shl 32) or lo;
  end;

var n, i: Integer; nTex, nSeg, wrap, k: LongWord; t: TPtaTexture; bytes: QWord; z: Byte;
    kind, level: Byte; tex, len: LongWord; ch: Char;
begin
  c := Default(TPtaContainer);
  if not PtaIsPta(p) then raise EPtaData.Create('not a .pta file');
  pos := 4;
  c.format := U8;
  if c.format <> PTA_FORMAT then raise EPtaNewer.Create('written by a newer PTA (format ' + IntToStr(c.format) + ')');
  c.flags := U8;
  if c.flags and not PTA_FLAG_STORED <> 0 then raise EPtaNewer.Create('written by a newer PTA (unknown flag)');
  c.stored := c.flags and PTA_FLAG_STORED <> 0;
  c.source := U8;
  if c.source > PTA_SRC_PKM then raise EPtaNewer.Create('written by a newer PTA (unknown source)');
  n := U8;
  if n > PTA_MAX_EXT then raise EPtaData.Create('bad extension length');
  c.origSize := U64;
  Need(16);
  Move(p[pos], c.hash, 16); Inc(pos, 16);
  Need(n);
  for i := 1 to n do begin
    ch := Chr(U8);
    if not ExtChar(ch) then raise EPtaData.Create('bad extension');
    c.ext := c.ext + ch;
  end;
  if c.origSize > MAX_INPUT then raise EPtaData.Create('declared size over 2047 MiB');
  if c.origSize > maxOutput then
    raise EPtaLimit.Create('the original is ' + IntToStr(c.origSize) + ' B, over the limit (--max-output)');
  if c.origSize > QWord(Length(p)) * MAX_EXPANSION_RATIO then raise EPtaData.Create('declared size is not believable');
  c.payloadAt := pos;
  if c.stored then begin
    if c.origSize <> QWord(Length(p) - pos) then raise EPtaData.Create('the stored size does not match');
    Exit;
  end;

  nTex := U32; nSeg := U32; wrap := U32;
  if (nTex < 1) or (nTex > MAX_TEXTURES) then raise EPtaData.Create('bad texture count');
  if nSeg > MAX_SEGMENTS then raise EPtaData.Create('bad segment count');
  if wrap > c.origSize then raise EPtaData.Create('bad wrapper length');
  Need(SizeInt(nTex) * 16);
  SetLength(c.textures, nTex);
  SetLength(c.layout.textures, nTex);
  c.layout.source := c.source;
  for k := 0 to nTex - 1 do begin
    t := Default(TPtaTexture);
    t.geom.format := U8;
    t.codec := U8;
    t.geom.mips := U8;
    z := U8;              { the coding level }
    t.geom.width := U32;
    t.geom.height := U32;
    t.codedLen := U32;
    if not (t.geom.format in PTA_FORMATS) then
      raise EPtaNewer.Create('written by a newer PTA (unknown block format)');
    if t.codec > PTA_CODEC_ETX1 then raise EPtaNewer.Create('written by a newer PTA (unknown codec)');
    if z <> 0 then raise EPtaNewer.Create('written by a newer PTA (unknown coding level)');
    if not PtaGeomValid(t.geom) then raise EPtaData.Create('bad texture geometry');
    bytes := PtaGeomBytes(t.geom);
    if (bytes > c.origSize) or (t.codedLen > bytes) then raise EPtaData.Create('bad texture size');
    if (t.codec = PTA_CODEC_STORED) and (t.codedLen <> bytes) then raise EPtaData.Create('bad stored texture size');
    if (t.codec <> PTA_CODEC_STORED) and (t.codec <> PtaModelCodec(t.geom.format)) then raise EPtaData.Create('codec does not take the format');
    c.textures[k] := t;
    c.layout.textures[k] := t.geom;
  end;
  for k := 1 to nSeg do begin
    kind := U8;
    len := 0; tex := 0; level := 0;
    case kind of
      SEG_WRAP: len := U32;
      SEG_LEVEL: begin tex := U32; level := U8; end;
      SEG_TEX: tex := U32;
    else
      raise EPtaNewer.Create('written by a newer PTA (unknown segment)');
    end;
    AddSeg(c.layout, kind, len, tex, level);
  end;
  CheckLayout(c.layout, c.origSize, wrap);
  Need(wrap);
  c.wrapAt := pos; c.wrapLen := wrap;
  Inc(pos, wrap);
  for k := 0 to nTex - 1 do begin
    Need(c.textures[k].codedLen);
    c.textures[k].codedAt := pos;
    Inc(pos, c.textures[k].codedLen);
  end;
  if pos <> Length(p) then raise EPtaData.Create('bytes left over after the last texture');
end;

{ ---- writing ---- }

procedure Put32(var p: TBytes; var pos: SizeInt; v: LongWord);
var i: Integer;
begin
  for i := 0 to 3 do p[pos + i] := Byte(v shr (8 * i));
  Inc(pos, 4);
end;

procedure PutHeader(var p: TBytes; var pos: SizeInt; const orig: TBytes; flags, source: Byte; const ext: string);
var h: THash16; i: Integer; size: QWord;
begin
  p[0] := Ord('P'); p[1] := Ord('T'); p[2] := Ord('A'); p[3] := $1A;
  p[4] := PTA_FORMAT; p[5] := flags; p[6] := source; p[7] := Length(ext);
  size := Length(orig);
  for i := 0 to 7 do p[8 + i] := Byte(size shr (8 * i));
  StageEnter(stHash);
  h := Blake3_128(orig);
  Move(h, p[16], 16);
  for i := 1 to Length(ext) do p[PTA_HEADER + i - 1] := Ord(ext[i]);
  pos := PTA_HEADER + Length(ext);
end;

function CleanExt(const ext: string): string;
var i: Integer;
begin
  Result := ext;
  if Length(Result) > PTA_MAX_EXT then Exit('');
  for i := 1 to Length(Result) do
    if not ExtChar(Result[i]) then Exit('');
end;

function PtaStore(const orig: TBytes; source: Byte; const ext: string): TBytes;
var pos: SizeInt; e: string;
begin
  e := CleanExt(ext);
  Result := nil;
  SetLength(Result, PTA_HEADER + Length(e) + Length(orig));
  PutHeader(Result, pos, orig, PTA_FLAG_STORED, source, e);
  if Length(orig) > 0 then Move(orig[0], Result[pos], Length(orig));
end;

{ ---- the textures on threads ---- }

type
  { a segment of a texture: what one thread codes at a time }
  TItem = record
    tex, seg: Integer;
    late: Boolean;           { after all the others: it reads what they wrote }
    need, bytes: QWord;      { its workspace and its block bytes }
  end;

  { One run over the textures of a file, their segments as work items, the
    ones that need most memory first. Everything is taken before the threads
    start: each slot's workspace and, to encode, each item's output. }
  TCodeRun = class
    geoms: array of TPtaGeom;
    at, len: array of SizeInt;
    items: array of TItem;
    order: array of Integer;    { the early items, then the late ones }
    early: Integer;             { how many are early }
    first: Integer;             { the pass running starts here in order }
    firstItem: array of Integer;{ a texture's first item }
    ws: array of Pointer;       { a workspace a slot }
    slots: Integer;
    blocks: PByte;              { all the textures' blocks }
    codec: array of Byte;       { per texture }
    { encode: each item's coded bytes }
    coded: array of TBytes;
    codedSize: array of SizeInt;
    { decode: the .pta, and each item's stream in it }
    pta: PByte;
    codedAt, codedLen: array of SizeInt;
    status: array of TPtaModelStatus;   { per item }
    destructor Destroy; override;
    procedure Plan;
    procedure Sort;
    function SlotNeed(s: Integer): QWord;
    procedure TakeWorkspaces(threads: Integer);
    procedure RunAll(job: TSlotJob);
    procedure EncodeJob(k: SizeInt; slot: Integer);
    procedure DecodeJob(k: SizeInt; slot: Integer);
  end;

destructor TCodeRun.Destroy;
var i: Integer;
begin
  for i := 0 to High(ws) do
    if ws[i] <> nil then FreeMem(ws[i]);
  inherited Destroy;
end;

{ the items of the textures of geoms; codec per texture is set by the caller }
procedure TCodeRun.Plan;
var i, s, n, stripes, count: Integer;
begin
  count := 0;
  SetLength(firstItem, Length(geoms));
  for i := 0 to High(geoms) do begin
    firstItem[i] := count;
    if codec[i] = PTA_CODEC_STORED then Inc(count)
    else Inc(count, PtaModelSegments(geoms[i]));
  end;
  SetLength(items, count);
  early := 0;
  for i := 0 to High(geoms) do begin
    n := 1; stripes := 1;
    if codec[i] <> PTA_CODEC_STORED then begin
      n := PtaModelSegments(geoms[i]);
      stripes := PtaModelStripes(geoms[i]);
    end;
    for s := 0 to n - 1 do
      with items[firstItem[i] + s] do begin
        tex := i;
        seg := s;
        late := s >= stripes;
        if not late then Inc(early);
        if codec[i] = PTA_CODEC_STORED then begin
          need := 0;
          bytes := PtaGeomBytes(geoms[i]);
        end else begin
          need := PtaModelSegMemory(geoms[i], s);
          bytes := PtaModelSegBytes(geoms[i], s);
        end;
      end;
  end;
end;

{ early before late; then most memory first, then largest, then table order:
  the same order every run }
procedure TCodeRun.Sort;
var tmp: array of Integer;

  function Before(x, y: Integer): Boolean;
  begin
    if items[x].late <> items[y].late then Exit(items[y].late);
    if items[x].need <> items[y].need then Exit(items[x].need > items[y].need);
    Result := (items[x].bytes > items[y].bytes) or ((items[x].bytes = items[y].bytes) and (x < y));
  end;

  procedure Merge(lo, hi: Integer);
  var mid, i, j, k: Integer;
  begin
    if hi - lo < 2 then Exit;
    mid := (lo + hi) div 2;
    Merge(lo, mid);
    Merge(mid, hi);
    i := lo; j := mid;
    for k := lo to hi - 1 do
      if (i < mid) and ((j >= hi) or Before(order[i], order[j])) then begin tmp[k] := order[i]; Inc(i); end
      else begin tmp[k] := order[j]; Inc(j); end;
    for k := lo to hi - 1 do order[k] := tmp[k];
  end;

var i: Integer;
begin
  tmp := nil;
  SetLength(order, Length(items));
  SetLength(tmp, Length(items));
  for i := 0 to High(order) do order[i] := i;
  Merge(0, Length(order));
end;

{ what slot s's workspace has to hold: in each pass the s-th item of the
  order, which is at least as large as every one after it }
function TCodeRun.SlotNeed(s: Integer): QWord;
begin
  Result := 0;
  if s < early then Result := items[order[s]].need;
  if (s < Length(order) - early) and (items[order[early + s]].need > Result) then
    Result := items[order[early + s]].need;
end;

{ Workspaces for up to `threads` slots. Fewer slots when memory is short;
  out of memory when there is not even one. }
procedure TCodeRun.TakeWorkspaces(threads: Integer);
var s, n: Integer; want: QWord;
begin
  n := threads;
  if n > Length(order) then n := Length(order);
  if n < 1 then n := 1;
  SetLength(ws, n);
  slots := n;
  for s := 0 to n - 1 do begin
    want := SlotNeed(s);
    if want = 0 then Continue;
    MemLock;
    try
      if (s = 0) or ((want < QWord(High(PtrInt)) - MEM_MARGIN) and Room(PtrUInt(want) + MEM_MARGIN)) then
        ws[s] := PtaWorkspaceNew(want);
    finally
      MemUnlock;
    end;
    if ws[s] = nil then begin
      if s = 0 then OutOfMemoryError;
      slots := s;
      Break;
    end;
  end;
end;

procedure TCodeRun.RunAll(job: TSlotJob);
begin
  first := 0;
  ParallelFor(early, slots, job);
  first := early;
  if Length(order) > early then ParallelFor(Length(order) - early, slots, job);
end;

procedure TCodeRun.EncodeJob(k: SizeInt; slot: Integer);
var i, t: Integer; n: SizeUInt;
begin
  i := order[first + k];
  t := items[i].tex;
  if items[i].need = 0 then Exit;
  status[i] := PtaModelEncodeSegIn(ws[slot], geoms[t], items[i].seg, blocks + at[t], len[t],
                                   @coded[i][0], Length(coded[i]), n);
  if status[i] = msOK then begin
    if n > SizeUInt(Length(coded[i])) then status[i] := msInternal
    else codedSize[i] := n;
  end;
end;

procedure TCodeRun.DecodeJob(k: SizeInt; slot: Integer);
var i, t: Integer;
begin
  i := order[first + k];
  t := items[i].tex;
  if codec[t] = PTA_CODEC_STORED then begin
    Move(pta[codedAt[i]], blocks[at[t]], len[t]);
    status[i] := msOK;
  end else
    status[i] := PtaModelDecodeSegIn(ws[slot], codec[t], geoms[t], items[i].seg, pta + codedAt[i],
                                     codedLen[i], blocks + at[t], len[t]);
end;

{ room for an item's coded bytes: a texture of one segment stops as soon as
  it cannot be smaller; a segment of several may grow a little, the others
  making up for it }
function CodedRoom(const item: TItem; segments: Integer): SizeInt;
begin
  if segments = 1 then Result := item.bytes - 1
  else Result := item.bytes + item.bytes div 16 + 64;
end;

procedure PtaCodingMemory(const geoms: array of TPtaGeom; threads: Integer;
                          out workspaces, buffers: QWord; out items: SizeInt);
var run: TCodeRun; i, s, n: Integer;
begin
  workspaces := 0;
  buffers := 0;
  items := 0;
  if Length(geoms) = 0 then Exit;
  run := TCodeRun.Create;
  try
    SetLength(run.geoms, Length(geoms));
    SetLength(run.codec, Length(geoms));
    for i := 0 to High(geoms) do begin
      run.geoms[i] := geoms[i];
      run.codec[i] := PtaModelCodec(geoms[i].format);
    end;
    run.Plan;
    run.Sort;
    items := Length(run.items);
    n := threads;
    if n > Length(run.order) then n := Length(run.order);
    if n < 1 then n := 1;
    for s := 0 to n - 1 do workspaces := workspaces + run.SlotNeed(s);
    for i := 0 to High(run.items) do
      if run.items[i].need > 0 then
        buffers := buffers + QWord(CodedRoom(run.items[i], PtaModelSegments(geoms[run.items[i].tex])));
  finally
    run.Free;
  end;
end;

{ A .pta of the textures of lay, or nil when it would not be smaller than
  the original (or no texture was coded). }
function Assemble(const orig: TBytes; const lay: TPtaLayout; const ext: string; threads: Integer): TBytes;
var run: TCodeRun; blocks, wrap, dummy: TBytes; total, pos, size, segBytes, wrapLen, k: SizeInt;
    i, j, n: Integer; taken, small: Boolean; texSize: array of SizeInt; sum: QWord;
begin
  Result := nil;
  if (Length(lay.textures) = 0) or (Length(lay.textures) > MAX_TEXTURES) then Exit;
  run := TCodeRun.Create;
  try
    run.geoms := lay.textures;
    SetLength(run.at, Length(lay.textures));
    SetLength(run.len, Length(lay.textures));
    TextureOffsets(lay.textures, run.at, run.len, total);
    { with no segments the original is the blocks already }
    wrap := nil;
    wrapLen := 0;
    if lay.segCount = 0 then begin
      if total <> Length(orig) then raise EPtaBug.Create('the textures do not cover the input');
      blocks := orig;
    end else begin
      for k := 0 to lay.segCount - 1 do
        if lay.segs[k].kind = SEG_WRAP then wrapLen := wrapLen + SizeInt(lay.segs[k].len);
      blocks := nil;
      SetLength(blocks, total);
      SetLength(wrap, wrapLen);
      dummy := orig;
      Walk(lay, dummy, blocks, wrap, False);
    end;
    run.blocks := @blocks[0];
    SetLength(run.codec, Length(lay.textures));
    for i := 0 to High(lay.textures) do run.codec[i] := PtaModelCodec(lay.textures[i].format);
    run.Plan;
    SetLength(run.coded, Length(run.items));
    SetLength(run.codedSize, Length(run.items));
    SetLength(run.status, Length(run.items));
    for i := 0 to High(run.items) do begin
      run.status[i] := msOK;
      if run.items[i].need > 0 then
        SetLength(run.coded[i], CodedRoom(run.items[i], PtaModelSegments(lay.textures[run.items[i].tex])));
    end;
    run.Sort;
    StageEnter(stEncode);
    run.TakeWorkspaces(threads);
    run.RunAll(@run.EncodeJob);
    taken := False;
    segBytes := 0;
    for k := 0 to lay.segCount - 1 do
      if lay.segs[k].kind = SEG_LEVEL then Inc(segBytes, 6) else Inc(segBytes, 5);
    size := PTA_HEADER + Length(ext) + 12 + 16 * Length(lay.textures) + segBytes + wrapLen;
    for i := 0 to High(run.status) do
      if run.status[i] in [msInternal, msData, msMemory] then raise EPtaBug.Create('the coder failed on a texture');
    { a texture whose coded form would not be smaller is stored }
    texSize := nil;
    SetLength(texSize, Length(lay.textures));
    for i := 0 to High(lay.textures) do begin
      if run.codec[i] <> PTA_CODEC_STORED then begin
        n := PtaModelSegments(lay.textures[i]);
        sum := 0;
        if n > 1 then sum := QWord(n) * 4;
        small := True;
        for j := run.firstItem[i] to run.firstItem[i] + n - 1 do begin
          if run.status[j] <> msOK then small := False;
          sum := sum + QWord(run.codedSize[j]);
        end;
        if not small or (sum >= QWord(run.len[i])) then run.codec[i] := PTA_CODEC_STORED
        else texSize[i] := sum;
      end;
      if run.codec[i] = PTA_CODEC_STORED then texSize[i] := run.len[i]
      else taken := True;
      Inc(size, texSize[i]);
    end;
    if not taken or (size >= Length(orig)) or (QWord(Length(orig)) > QWord(size) * MAX_EXPANSION_RATIO) then Exit;

    SetLength(Result, size);
    PutHeader(Result, pos, orig, 0, lay.source, ext);
    Put32(Result, pos, Length(lay.textures));
    Put32(Result, pos, lay.segCount);
    Put32(Result, pos, wrapLen);
    for i := 0 to High(lay.textures) do begin
      Result[pos] := lay.textures[i].format;
      Result[pos + 1] := run.codec[i];
      Result[pos + 2] := lay.textures[i].mips;
      Result[pos + 3] := lay.textures[i].level;
      Inc(pos, 4);
      Put32(Result, pos, lay.textures[i].width);
      Put32(Result, pos, lay.textures[i].height);
      Put32(Result, pos, texSize[i]);
    end;
    for k := 0 to lay.segCount - 1 do begin
      Result[pos] := lay.segs[k].kind;
      Inc(pos);
      case lay.segs[k].kind of
        SEG_WRAP: Put32(Result, pos, lay.segs[k].len);
        SEG_LEVEL: begin
          Put32(Result, pos, lay.segs[k].tex);
          Result[pos] := lay.segs[k].level;
          Inc(pos);
        end;
      else
        Put32(Result, pos, lay.segs[k].tex);
      end;
    end;
    if wrapLen > 0 then begin Move(wrap[0], Result[pos], wrapLen); Inc(pos, wrapLen); end;
    for i := 0 to High(lay.textures) do begin
      if run.codec[i] = PTA_CODEC_STORED then begin
        Move(blocks[run.at[i]], Result[pos], run.len[i]);
        Inc(pos, run.len[i]);
      end else begin
        n := PtaModelSegments(lay.textures[i]);
        if n > 1 then
          for j := run.firstItem[i] to run.firstItem[i] + n - 1 do Put32(Result, pos, run.codedSize[j]);
        for j := run.firstItem[i] to run.firstItem[i] + n - 1 do begin
          Move(run.coded[j][0], Result[pos], run.codedSize[j]);
          Inc(pos, run.codedSize[j]);
        end;
      end;
    end;
    if pos <> size then raise EPtaBug.Create('the container''s size is not what was counted');
  finally
    run.Free;
  end;
end;

function Decode(const p: TBytes; const c: TPtaContainer; threads: Integer): TBytes;
var run: TCodeRun; blocks, wrap: TBytes; total: SizeInt; i, j, n: Integer; sAt, sLen: array of SizeInt;
begin
  Result := nil;
  if c.stored then begin
    SetLength(Result, c.origSize);
    if c.origSize > 0 then Move(p[c.payloadAt], Result[0], c.origSize);
    Exit;
  end;
  run := TCodeRun.Create;
  try
    run.geoms := c.layout.textures;
    SetLength(run.at, Length(run.geoms));
    SetLength(run.len, Length(run.geoms));
    TextureOffsets(c.layout.textures, run.at, run.len, total);
    blocks := nil;
    SetLength(blocks, total);
    run.blocks := @blocks[0];
    run.pta := @p[0];
    SetLength(run.codec, Length(run.geoms));
    for i := 0 to High(run.geoms) do run.codec[i] := c.textures[i].codec;
    run.Plan;
    SetLength(run.codedAt, Length(run.items));
    SetLength(run.codedLen, Length(run.items));
    SetLength(run.status, Length(run.items));
    for i := 0 to High(run.geoms) do begin
      j := run.firstItem[i];
      if run.codec[i] = PTA_CODEC_STORED then begin
        run.codedAt[j] := c.textures[i].codedAt;
        run.codedLen[j] := c.textures[i].codedLen;
        Continue;
      end;
      n := PtaModelSegments(run.geoms[i]);
      sAt := nil; sLen := nil;
      SetLength(sAt, n);
      SetLength(sLen, n);
      if not PtaSegSplit(run.geoms[i], run.pta + c.textures[i].codedAt, c.textures[i].codedLen, sAt, sLen) then
        raise EPtaData.Create('a texture''s coded data is damaged');
      for n := 0 to High(sAt) do begin
        run.codedAt[j + n] := c.textures[i].codedAt + sAt[n];
        run.codedLen[j + n] := sLen[n];
      end;
    end;
    run.Sort;
    run.TakeWorkspaces(threads);
    run.RunAll(@run.DecodeJob);
    for i := 0 to High(run.status) do
      case run.status[i] of
        msOK: ;
        msUnsupported: raise EPtaNewer.Create('written by a newer PTA (a codec this build does not have)');
        msMemory: OutOfMemoryError;
        msData: raise EPtaData.Create('a texture''s coded data is damaged');
      else
        raise EPtaBug.Create('the decoder failed on a texture');
      end;
    if c.layout.segCount = 0 then Result := blocks
    else begin
      SetLength(Result, c.origSize);
      wrap := nil;
      SetLength(wrap, c.wrapLen);
      if c.wrapLen > 0 then Move(p[c.wrapAt], wrap[0], c.wrapLen);
      Walk(c.layout, Result, blocks, wrap, True);
    end;
  finally
    run.Free;
  end;
end;

function PtaUnpack(const p: TBytes; maxOutput: QWord; threads: Integer;
                   out c: TPtaContainer; out hashOk: Boolean): TBytes;
var h: THash16;
begin
  hashOk := False;
  StageEnter(stParse);
  PtaParse(p, maxOutput, c);
  StageEnter(stDecode);
  Result := Decode(p, c, threads);
  StageEnter(stHash);
  h := Blake3_128(Result);
  hashOk := (QWord(Length(Result)) = c.origSize) and CompareMem(@h, @c.hash, 16);
  StageEnter(stNone);
end;

function PtaPack(const orig: TBytes; const lay: TPtaLayout; const ext: string;
                 threads: Integer; verify: Boolean): TBytes;
var c: TPtaContainer; back: TBytes; ok: Boolean;
begin
  if QWord(Length(orig)) > MAX_INPUT then raise EPtaLimit.Create('larger than the 2047 MiB limit');
  Result := Assemble(orig, lay, CleanExt(ext), threads);
  if Result = nil then Result := PtaStore(orig, lay.source, ext);
  if verify then begin
    StageEnter(stVerify);
    PtaParse(Result, High(QWord), c);
    back := Decode(Result, c, threads);
    ok := (Length(back) = Length(orig)) and ((Length(orig) = 0) or CompareMem(@back[0], @orig[0], Length(orig)));
    if not ok then raise EPtaBug.Create('the .pta does not decompress to the input');
  end;
  StageEnter(stNone);
end;

end.
