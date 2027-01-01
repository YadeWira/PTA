{ pta1: the integer context-mixing model of BC7 textures. doc/CODEC.md
  describes it; this unit is the normative text. Coder and decoder are one
  code path. Integers only: nothing in the stream depends on the compiler,
  the target, the CPU path or the threads.

  The structure follows a prototype by a team member ("b7": context mixing
  over the pixels decoded so far and the previous mip level), redone in
  integers. Any change of a context, a predictor, an update or their order
  is a different codec.

  A texture is coded as one or more segments, each a stream of its own with
  a model of its own. A segment is a horizontal stripe through the mip
  chain (rows r >> l of level l), so that the parent of every row it codes
  is in the same stripe; the levels too short to be striped make one last
  segment, which reads the parent level the stripes wrote. The stripes are
  independent of each other; the last one needs all of them. The split
  depends on the geometry alone.

  Range and overflow checks are off here, and only here: the hashes and the
  arithmetic coder wrap on purpose and the inner loops run some hundred
  times a byte. Memory safety does not depend on the input: the number of
  blocks comes from the geometry, and every index is built from fields of a
  fixed width (a mode above 8 is the one value checked). The caller
  validates the geometry and allocates the workspace.

  Right shifts of signed values go through SarLongint and SarInt64: shr
  would not keep the sign. div truncates toward zero. }
unit ptamodel;

{$mode objfpc}{$H+}
{$R-}{$Q-}
{$POINTERMATH ON}

{$ifdef CPUX86_64}{$define PTA_SSE2}{$endif}

interface

const
  PTAM_OK = 0;
  PTAM_NOT_SMALLER = 1;
  PTAM_DATA = 4;
  PTAM_INTERNAL = 5;
  { the deepest mip chain: 65536 -> 1 }
  PTAM_MAX_LEVELS = 17;
  PTAM_HAS_SSE2 = {$ifdef PTA_SSE2}True{$else}False{$endif};
  { the kernels to run, the same results with each. PTAM_AVX2 is for a
    processor that has it: the caller checks }
  PTAM_PLAIN = 0;
  PTAM_SSE2 = 1;
  PTAM_AVX2 = 2;

{ bytes of all levels }
function PtamDataSize(width, height: LongWord; mips: Integer): QWord;
{ the segments of a texture, and how many of them are stripes: segment
  numbers 0 .. stripes - 1 are independent, the others (at most one) come
  after all of those }
function PtamSegments(width, height: LongWord; mips: Integer): LongInt;
function PtamStripes(width, height: LongWord; mips: Integer): LongInt;
{ the block bytes a segment codes, and the workspace it takes (8-byte
  aligned) }
function PtamSegBytes(width, height: LongWord; mips: Integer; seg: LongInt): QWord;
function PtamSegWorkspace(width, height: LongWord; mips: Integer; seg: LongInt): QWord;

{ src: the whole texture's blocks, level 0 first, each level in row order.
  Writes at most cap bytes. ws: PtamSegWorkspace bytes. kern: PTAM_PLAIN,
  PTAM_SSE2 or PTAM_AVX2 (same output). }
function PtamEncodeSeg(width, height: LongWord; mips: Integer; seg: LongInt; src, dst: PByte; cap: SizeUInt;
  out len: SizeUInt; ws: Pointer; kern: LongInt): Integer;
{ dst: the whole texture (PtamDataSize bytes), of which the segment's blocks
  are written; for a segment past the stripes, the stripes' blocks must be
  there. A stream that ends early is PTAM_DATA. }
function PtamDecodeSeg(width, height: LongWord; mips: Integer; seg: LongInt; src: PByte; srcLen: SizeUInt;
  dst: PByte; ws: Pointer; kern: LongInt): Integer;

{ The same for BC1 to BC5 (fmt 1 to 5, ptambcx.inc). The segments are cut
  by PtamSegments' rule with larger stripes; a block has 8 bytes (BC1, BC4)
  or 16. }
function PtamxSegments(width, height: LongWord; mips: Integer): LongInt;
function PtamxStripes(width, height: LongWord; mips: Integer): LongInt;
function PtamxSegBytes(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt): QWord;
function PtamxSegWorkspace(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt): QWord;
function PtamxEncodeSeg(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt; src, dst: PByte;
  cap: SizeUInt; out len: SizeUInt; ws: Pointer; kern: LongInt): Integer;
function PtamxDecodeSeg(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt; src: PByte;
  srcLen: SizeUInt; dst: PByte; ws: Pointer; kern: LongInt): Integer;

{ The same for BC6H (ptambch.inc), unsigned or signed (sgn: the model's
  predictions only). 16 bytes a block; stripes of its own size. }
function PtamhSegments(width, height: LongWord; mips: Integer): LongInt;
function PtamhStripes(width, height: LongWord; mips: Integer): LongInt;
function PtamhSegBytes(width, height: LongWord; mips: Integer; seg: LongInt): QWord;
function PtamhSegWorkspace(width, height: LongWord; mips: Integer; seg: LongInt): QWord;
function PtamhEncodeSeg(width, height: LongWord; mips: Integer; sgn: Boolean; seg: LongInt; src, dst: PByte;
  cap: SizeUInt; out len: SizeUInt; ws: Pointer; kern: LongInt): Integer;
function PtamhDecodeSeg(width, height: LongWord; mips: Integer; sgn: Boolean; seg: LongInt; src: PByte;
  srcLen: SizeUInt; dst: PByte; ws: Pointer; kern: LongInt): Integer;
{ for the tests: a BC6H block taken apart and put back (dst = src always) }
procedure PtamhRepack(src, dst: PByte);

{ The same for ETC1, ETC2 and EAC (ptametc.inc). fmt: 0 ETC1, 1 RGB,
  2 RGBA1, 3 RGBA, 4 R11, 5 R11 signed, 6 RG11, 7 RG11 signed; 8 bytes a
  block, 16 for 3, 6 and 7; stripes of its own size. }
function PtameSegments(width, height: LongWord; mips: Integer): LongInt;
function PtameStripes(width, height: LongWord; mips: Integer): LongInt;
function PtameSegBytes(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt): QWord;
function PtameSegWorkspace(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt): QWord;
function PtameEncodeSeg(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt; src, dst: PByte;
  cap: SizeUInt; out len: SizeUInt; ws: Pointer; kern: LongInt): Integer;
function PtameDecodeSeg(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt; src: PByte;
  srcLen: SizeUInt; dst: PByte; ws: Pointer; kern: LongInt): Integer;
{ for the tests: a colour half block (punch: of RGBA1) or an EAC one taken
  apart and put back (dst = src always) }
procedure PtameRepack(eac, punch: Boolean; src, dst: PByte);

implementation

{$I ptamtab.inc}

const
  cNC = 12;                 { hashed contexts per modelled bit }
  cNN = 11;                 { direct probability inputs }
  cNI = cNC + cNN + 1;      { mixer inputs: 24, a multiple of 8 }
  cNS = 3;                  { first layer mixers }
  cNWSET = 4096;            { weight sets per mixer }
  cNSF = 256;               { weight sets of the final mixer }
  cNP = 9;                  { pixel predictors }
  TLOG_MAX = 20;            { log2 of the slots per context }
  SEG_BLOCKS = 65536;       { a stripe of pta1 has at least these blocks of level 0 }
  BCX_SEG_BLOCKS = 262144;  { and one of bcx1 these }
  BCH_SEG_BLOCKS = 65536;   { and one of bch1 these }
  CUR_ROWS = 8;             { pixel rows held of the level: two block rows }
  PAR_ROWS = 12;            { and of its parent: three block rows }
  TLOG_ADD = 3;
  LR_BASE = 256;            { mixer rate (Q16 of 1), plus a boost that fades }
  LR_BOOST = 1536;
  NLIM = 60;                { counter confidence limit }
  WMAX = 524287;            { mixer weight limit (2^19 - 1, as the asm has it) }

type
  TBlk = record
    mode, part, rot, isel, rep: Byte;
    pb: array[0..5] of Byte;
    ep: array[0..5, 0..3] of Byte;   { stored values, stored channel order }
    ec: array[0..5, 0..3] of Byte;   { 8-bit endpoints, REAL channel order }
    i1, i2: array[0..15] of Byte;
    raw: array[0..15] of Byte;
  end;
  PBlk = ^TBlk;

  { a window on a level's pixels: img holds rows from `base` on; mr, one
    byte a block, from block row base / 4 (parent window only) }
  TLevel = record
    bw, bh: LongWord;
    base: LongInt;
    img, mr: PByte;
  end;
  PLevel = ^TLevel;

  TWeights = array[0..cNWSET * cNI - 1] of LongInt;
  TFour = array[0..3] of LongInt;
  TDirect = array[0..cNN - 1] of LongInt;

  { what one modelled bit needs, laid out for the kernels }
  TBit = record
    wp: array[0..cNS - 1] of PLongInt;
    slot: array[0..cNC - 1] of Pointer;
    inp: array[0..cNI - 1] of SmallInt;   { every input is within +-3071 }
    d: TFour;                             { the mixers' outputs; d[3] = 0 }
    fw: PLongInt;
    ue: array[0..cNS - 1] of LongInt;
    p: LongInt;
  end;
  PBit = ^TBit;

  { the pixel being coded; every vector has one lane per REAL channel }
  TPix = record
    pr: array[0..cNP - 1] of TFour;
    f: array[0..5] of TFour;              { features of the linear predictor }
    act: TFour;                           { -1 for the channels of the plane }
    mp, mw, mnb: TFour;
    w1, n1, nw, ne, ww, nn: LongWord;     { neighbour pixels, four bytes each }
    left, top: LongWord;                  { W and N inside the block, or 0 }
    scale: LongInt;                       { of the neighbour error: 0, 90, 180 }
    cl, ct: LongInt;                      { -1 if left / top is in the block }
    hm: LongInt;
    lw: PLongInt;                         { [feature][channel] }
    pad: array[0..1] of LongInt;
    mpl, mpt: TFour;                      { mip pixels of left and top }
  end;
  PPix = ^TPix;

  { the endpoint value being coded: its predictions }
  TEndp = record
    ctr, inv, lower, upper, middle: array[0..11] of LongInt;
    mu: array[0..11] of LongInt;
  end;
  PEndp = ^TEndp;

  TState = record
    { arithmetic coder }
    x1, x2, x: LongWord;
    src: PByte;
    slen, spos: SizeUInt;
    dst: PByte;
    cap, dpos: SizeUInt;
    dec, full, bad, simd: Boolean;
    { tables }
    tab: PLongWord;                  { slot: p(16) shl 16 or n }
    tlog: LongWord;
    w: array[0..cNS - 1] of TWeights;
    wn: array[0..cNS - 1, 0..cNWSET - 1] of Word;
    fw: array[0..cNSF - 1, 0..3] of LongInt;   { the fourth stays 0 }
    esc: array[0..8, 0..3, 0..3, 0..cNN - 1] of LongInt;  { endpoint spread, Q8 }
    se: array[0..7, 0..79, 0..cNP - 1] of LongInt;        { pixel spread, Q8 }
    lms: array[0..1, 0..3, 0..5, 0..3] of LongInt;        { [mip][2x2][feature][chan], Q16 }
    avx2: Boolean;
    bit: TBit;
    pix: TPix;
    { per bit }
    kk: array[0..15] of LongWord;    { context values being prepared }
    base: array[0..15] of LongWord;  { bucket start of each context }
    nu: array[0..cNN] of LongInt;    { direct inputs, Q8 logit; then the bias }
    ring: PBlk;
    ringn: LongWord;
    top: LongInt;                { the segment's first block row of the level }
    cur, par: TLevel;
  end;
  PState = ^TState;

  TModeInfo = record ns, pbits, rb, isb, cb, ab, epb, spb, ib, ib2: Byte; end;

  TAround = record
    mp: array[0..15] of TFour;       { mip prediction, real channel order }
    mmin, mmax: TFour;
    bor: TFour;                      { mean of the decoded border, Q4 }
    bmin, bmax: TFour;
    hm: Boolean;
    act: LongInt;
    opa: Boolean;
    px, py: LongInt;                 { pixel position of the block }
  end;

const
  MD: array[0..7] of TModeInfo = (
    (ns: 3; pbits: 4; rb: 0; isb: 0; cb: 4; ab: 0; epb: 1; spb: 0; ib: 3; ib2: 0),
    (ns: 2; pbits: 6; rb: 0; isb: 0; cb: 6; ab: 0; epb: 0; spb: 1; ib: 3; ib2: 0),
    (ns: 3; pbits: 6; rb: 0; isb: 0; cb: 5; ab: 0; epb: 0; spb: 0; ib: 2; ib2: 0),
    (ns: 2; pbits: 6; rb: 0; isb: 0; cb: 7; ab: 0; epb: 1; spb: 0; ib: 2; ib2: 0),
    (ns: 1; pbits: 0; rb: 2; isb: 1; cb: 5; ab: 6; epb: 0; spb: 0; ib: 2; ib2: 3),
    (ns: 1; pbits: 0; rb: 2; isb: 0; cb: 7; ab: 8; epb: 0; spb: 0; ib: 2; ib2: 2),
    (ns: 1; pbits: 0; rb: 0; isb: 0; cb: 7; ab: 7; epb: 1; spb: 0; ib: 4; ib2: 0),
    (ns: 2; pbits: 6; rb: 0; isb: 0; cb: 5; ab: 5; epb: 1; spb: 0; ib: 2; ib2: 0));
  WT2: array[0..3] of Byte = (0, 21, 43, 64);
  WT3: array[0..7] of Byte = (0, 9, 18, 27, 37, 46, 55, 64);
  WT4: array[0..15] of Byte = (0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64);

{ ---- small helpers ---- }

function Hsh(a, b: LongWord): LongWord; inline;
var h: LongWord;
begin
  h := LongWord(a * LongWord($9E3779B1)) xor LongWord(LongWord(b + LongWord($7F4A7C15)) * LongWord($85EBCA6B));
  Result := h xor (h shr 15);
end;

function imin(a, b: LongInt): LongInt; inline;
begin
  if a < b then Result := a else Result := b;
end;

function imax(a, b: LongInt): LongInt; inline;
begin
  if a > b then Result := a else Result := b;
end;

function iclamp(v, lo, hi: LongInt): LongInt; inline;
begin
  if v < lo then Result := lo
  else if v > hi then Result := hi
  else Result := v;
end;

{ bit length }
function ilog(v: LongWord): LongInt; inline;
begin
  if v = 0 then Result := 0 else Result := LongInt(BsrDWord(v)) + 1;
end;

{ natural logarithm of v >= 1, Q8 }
function lnq8(v: LongWord): LongInt; inline;
var k: LongInt; m: LongWord;
begin
  k := LongInt(BsrDWord(v));
  m := v shl (31 - k);
  Result := LongInt((k * 45426) shr 8) + T_LN[(m shr 23) and 255];
end;

{ sqrt of 0..260100, Q4 }
function sqrtq4(d: LongInt): LongInt; inline;
begin
  if d < 4096 then Result := T_SQRT[d] else Result := T_SQRT[d shr 6] * 8;
end;

function squash20(d: LongInt): LongWord; inline;
begin
  if d < -3072 then d := -3072
  else if d > 3071 then d := 3071;
  Result := T_SQ[d + 3072];
end;

var
  T_LR: array[0..16383] of Word;    { mixer rate by use count shr 2 }

procedure InitRates;
var i: LongInt;
begin
  for i := 0 to High(T_LR) do T_LR[i] := Word(LR_BASE + LR_BOOST * 64 div (i + 64));
end;

{ ---- the kernels: plain, SSE2 and AVX2, the same results ---- }

function MixDotPlain(w: PLongInt; inp: PSmallInt): LongInt;
var i, dot: LongInt;
begin
  dot := 0;
  for i := 0 to cNI - 1 do dot := dot + SarLongint(w[i], 6) * inp[i];
  Result := dot;
end;

{ |e| < 32768 }
procedure MixUpdatePlain(w: PLongInt; inp: PSmallInt; e: LongInt);
var i: LongInt;
begin
  for i := 0 to cNI - 1 do w[i] := iclamp(w[i] + SarLongint(inp[i] * e + 2048, 12), -WMAX, WMAX);
end;

{ squared distance of v to every palette entry (n = 4, 8 or 16) }
procedure DistPlain(pal: PSmallInt; n: LongInt; v: PSmallInt; res: PLongInt);
var k, c, d, z: LongInt;
begin
  for k := 0 to n - 1 do begin
    d := 0;
    for c := 0 to 3 do begin
      z := pal[4 * k + c] - v[c];
      d := d + z * z;
    end;
    res[k] := d;
  end;
end;

{ the gathering of the hashed contexts: slot i is slot0 + base[i]; its
  mixer input goes to inp[i] and its address to slots[i] }
procedure CtrGatherPlain(slot0, base: PLongWord; inp: PSmallInt; slots: PPointer);
var i: LongInt; sp: PLongWord; v: LongWord;
begin
  for i := 0 to cNC - 1 do begin
    sp := slot0 + base[i];
    slots[i] := sp;
    v := sp^;
    { an empty slot has n = 0, confidence 0: no branch needed }
    inp[i] := SmallInt(SarLongint(LongInt(T_ST[((v shr 16) xor $8000) shr 4]) * T_CONF[v and $FFFF], 8));
  end;
end;

{ the counters of the twelve slots after the bit y }
procedure CtrUpdatePlain(slots: PPointer; y: LongInt);
var i, pv, target: LongInt; v, n: LongWord; sp: PLongWord;
begin
  target := y * 65535;
  for i := 0 to cNC - 1 do begin
    sp := slots[i];
    v := sp^;
    n := v and $FFFF;
    pv := LongInt((v shr 16) xor $8000);     { zeroed memory means 1/2 }
    if n < NLIM then Inc(n);
    pv := pv + LongInt(SarInt64(Int64(target - pv) * T_RATE[n], 16));
    pv := iclamp(pv, 16, 65519);
    sp^ := ((LongWord(pv) xor $8000) shl 16) or n;
  end;
end;

{ squared distances to distances in Q4; res: the smallest and its (first)
  place }
procedure SqrtMinPlain(dist: PLongInt; n: LongInt; res: PLongInt);
var f, d, mind, bn: LongInt;
begin
  mind := 1 shl 30;
  bn := 0;
  for f := 0 to n - 1 do begin
    d := sqrtq4(dist[f]);
    dist[f] := d;
    if d < mind then begin
      mind := d;
      bn := f;
    end;
  end;
  res[0] := mind;
  res[1] := bn;
end;

{ par: the smallest distance, the inverse spread. pk[0..n]: prefix sums of
  the palette entries' probabilities }
procedure ExpSumPlain(dist: PLongInt; n: LongInt; par, pk: PLongInt);
var f, d, mind, inv, acc: LongInt;
begin
  mind := par[0];
  inv := par[1];
  acc := 0;
  pk[0] := 0;
  for f := 0 to n - 1 do begin
    d := LongInt(LongWord((dist[f] - mind) * inv) shr 10);
    if d > 320 then d := 320;
    acc := acc + T_EXP[d];
    pk[f + 1] := acc;
  end;
end;

{$ifdef PTA_SSE2}
{$asmmode intel}
{ The kernels are written for the System V registers (rdi, rsi, rdx, rcx).
  On Windows each moves its arguments there first and puts back rdi and rsi,
  which that convention has the callee keep, as xmm6 and xmm7. They call
  nothing and touch no memory outside their arguments. }

function MixDotSse2(w: PLongInt; inp: PSmallInt): LongInt; assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
  mov rcx, r9
{$endif}
  movdqu xmm0, [rdi]
  movdqu xmm1, [rdi + 16]
  psrad xmm0, 6
  psrad xmm1, 6
  packssdw xmm0, xmm1
  movdqu xmm1, [rsi]
  pmaddwd xmm0, xmm1

  movdqu xmm1, [rdi + 32]
  movdqu xmm2, [rdi + 48]
  psrad xmm1, 6
  psrad xmm2, 6
  packssdw xmm1, xmm2
  movdqu xmm2, [rsi + 16]
  pmaddwd xmm1, xmm2
  paddd xmm0, xmm1

  movdqu xmm1, [rdi + 64]
  movdqu xmm2, [rdi + 80]
  psrad xmm1, 6
  psrad xmm2, 6
  packssdw xmm1, xmm2
  movdqu xmm2, [rsi + 32]
  pmaddwd xmm1, xmm2
  paddd xmm0, xmm1

  pshufd xmm1, xmm0, $4E
  paddd xmm0, xmm1
  pshufd xmm1, xmm0, $B1
  paddd xmm0, xmm1
  movd eax, xmm0
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

procedure MixUpdateSse2(w: PLongInt; inp: PSmallInt; e: LongInt); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
  mov rcx, r9
{$endif}
{$ifdef WINDOWS}
  sub rsp, 32
  movdqu [rsp], xmm6
  movdqu [rsp + 16], xmm7
{$endif}
  movzx eax, dx
  movd xmm5, eax
  pshufd xmm5, xmm5, 0          { (e, 0) in every pair of words }
  pcmpeqd xmm4, xmm4
  psrld xmm4, 31
  pslld xmm4, 11                { 2048 }
  pcmpeqd xmm6, xmm6
  psrld xmm6, 13                { WMAX }
  pcmpeqd xmm7, xmm7
  pslld xmm7, 19
  pcmpeqd xmm3, xmm3
  psubd xmm7, xmm3              { -WMAX }
  mov eax, 3
@loop:
  movdqu xmm0, [rsi]
  movdqa xmm1, xmm0
  punpcklwd xmm1, xmm1
  pmaddwd xmm1, xmm5
  paddd xmm1, xmm4
  psrad xmm1, 12
  movdqu xmm2, [rdi]
  paddd xmm2, xmm1
  { above WMAX: v := WMAX }
  movdqa xmm3, xmm2
  pcmpgtd xmm3, xmm6
  movdqa xmm1, xmm2
  pxor xmm1, xmm6
  pand xmm1, xmm3
  pxor xmm2, xmm1
  { below -WMAX: v := -WMAX }
  movdqa xmm3, xmm7
  pcmpgtd xmm3, xmm2
  movdqa xmm1, xmm2
  pxor xmm1, xmm7
  pand xmm1, xmm3
  pxor xmm2, xmm1
  movdqu [rdi], xmm2

  punpckhwd xmm0, xmm0
  pmaddwd xmm0, xmm5
  paddd xmm0, xmm4
  psrad xmm0, 12
  movdqu xmm2, [rdi + 16]
  paddd xmm2, xmm0
  movdqa xmm3, xmm2
  pcmpgtd xmm3, xmm6
  movdqa xmm1, xmm2
  pxor xmm1, xmm6
  pand xmm1, xmm3
  pxor xmm2, xmm1
  movdqa xmm3, xmm7
  pcmpgtd xmm3, xmm2
  movdqa xmm1, xmm2
  pxor xmm1, xmm7
  pand xmm1, xmm3
  pxor xmm2, xmm1
  movdqu [rdi + 16], xmm2

  add rdi, 32
  add rsi, 16
  dec eax
  jnz @loop
{$ifdef WINDOWS}
  movdqu xmm6, [rsp]
  movdqu xmm7, [rsp + 16]
  add rsp, 32
{$endif}
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

procedure DistSse2(pal: PSmallInt; n: LongInt; v: PSmallInt; res: PLongInt); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
  mov rcx, r9
{$endif}
  movq xmm0, qword ptr [rdx]
  punpcklqdq xmm0, xmm0
  mov eax, esi
@loop:
  movdqu xmm1, [rdi]
  movdqu xmm2, [rdi + 16]
  psubw xmm1, xmm0
  psubw xmm2, xmm0
  pmaddwd xmm1, xmm1
  pmaddwd xmm2, xmm2
  movdqa xmm3, xmm1
  psrlq xmm3, 32
  paddd xmm1, xmm3
  movdqa xmm3, xmm2
  psrlq xmm3, 32
  paddd xmm2, xmm3
  pshufd xmm1, xmm1, $88
  pshufd xmm2, xmm2, $88
  punpcklqdq xmm1, xmm2
  movdqu [rcx], xmm1
  add rdi, 32
  add rcx, 16
  sub eax, 4
  jg @loop
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

procedure CtrGatherAsm(slot0, base: PLongWord; inp: PSmallInt; slots: PPointer); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
  mov rcx, r9
{$endif}
  lea r10, [rip + T_ST]
  lea r11, [rip + T_CONF]
  xor r9d, r9d
@loop:
  mov eax, [rsi + r9 * 4]
  lea rax, [rdi + rax * 4]
  mov [rcx + r9 * 8], rax
  mov eax, [rax]
  movzx r8d, ax
  shr eax, 16
  xor eax, $8000
  shr eax, 4
  movsx eax, word ptr [r10 + rax * 2]
  movzx r8d, word ptr [r11 + r8 * 2]
  imul eax, r8d
  sar eax, 8
  mov [rdx + r9 * 2], ax
  inc r9d
  cmp r9d, 12
  jl @loop
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

procedure CtrUpdateAsm(slots: PPointer; y: LongInt); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
  mov rcx, r9
{$endif}
  imul r10d, esi, 65535         { the target }
  lea r11, [rip + T_RATE]
  xor r9d, r9d
@loop:
  mov rcx, [rdi + r9 * 8]
  mov eax, [rcx]
  movzx edx, ax                 { n }
  shr eax, 16
  xor eax, $8000                { p }
  cmp edx, 60                   { NLIM }
  adc edx, 0
  movzx r8d, word ptr [r11 + rdx * 2]
  mov esi, r10d
  sub esi, eax
  movsxd rsi, esi
  imul rsi, r8
  sar rsi, 16
  add eax, esi
  mov esi, 16
  cmp eax, esi
  cmovl eax, esi
  mov esi, 65519
  cmp eax, esi
  cmovg eax, esi
  xor eax, $8000
  shl eax, 16
  or eax, edx
  mov [rcx], eax
  inc r9d
  cmp r9d, 12
  jl @loop
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

procedure SqrtMinAsm(dist: PLongInt; n: LongInt; res: PLongInt); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
  mov rcx, r9
{$endif}
  mov r11, rdx                  { res }
  lea r10, [rip + T_SQRT]
  xor ecx, ecx
  mov r8d, $40000000            { smallest }
  xor r9d, r9d                  { its place }
@loop:
  mov eax, [rdi + rcx * 4]
  mov edx, eax
  shr edx, 6
  cmp eax, 4096
  cmovae eax, edx
  movzx eax, word ptr [r10 + rax * 2]
  lea edx, [rax * 8]
  cmovae eax, edx               { the flags of the cmp are still there }
  mov [rdi + rcx * 4], eax
  cmp eax, r8d
  cmovl r8d, eax
  cmovl r9d, ecx
  inc ecx
  cmp ecx, esi
  jl @loop
  mov [r11], r8d
  mov [r11 + 4], r9d
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

procedure ExpSumAsm(dist: PLongInt; n: LongInt; par, pk: PLongInt); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
  mov rcx, r9
{$endif}
  lea r10, [rip + T_EXP]
  mov r8d, [rdx]                { smallest }
  mov r9d, [rdx + 4]            { inverse spread }
  mov edx, 320
  xor r11d, r11d
  mov dword ptr [rcx], 0
  push rbx
  xor ebx, ebx
@loop:
  mov eax, [rdi + rbx * 4]
  sub eax, r8d
  imul eax, r9d
  shr eax, 10
  cmp eax, edx
  cmovg eax, edx
  movzx eax, word ptr [r10 + rax * 2]
  add r11d, eax
  mov [rcx + rbx * 4 + 4], r11d
  inc ebx
  cmp ebx, esi
  jl @loop
  pop rbx
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

const
  V_2048: array[0..7] of LongInt = (2048, 2048, 2048, 2048, 2048, 2048, 2048, 2048);
  V_WMAX: array[0..7] of LongInt = (524287, 524287, 524287, 524287, 524287, 524287, 524287, 524287);
  V_WMIN: array[0..7] of LongInt = (-524287, -524287, -524287, -524287, -524287, -524287, -524287, -524287);

{ ---- AVX2 kernels: the same results. Only xmm0..xmm5, which both calling
  conventions leave to the callee ---- }

{ the twelve counters into inp, the direct inputs after them, the three
  mixers and the final one. Returns p (also in b^.p). }
function PredictAvx2(b: PBit; slot0, base: PLongWord; nu: PLongInt): LongInt; assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
  mov rcx, r9
{$endif}
  push rbx
  push rbp
  lea r10, [rip + T_ST]
  lea r11, [rip + T_CONF]
  { slot addresses }
  xor r9d, r9d
@ctr:
  mov eax, [rdx + r9 * 4]
  lea rax, [rsi + rax * 4]
  mov [rdi + r9 * 8 + 24], rax          { TBit.slot }
  mov eax, [rax]
  movzx r8d, ax
  shr eax, 20
  xor eax, $800
  movsx eax, word ptr [r10 + rax * 2]
  movzx r8d, word ptr [r11 + r8 * 2]
  imul eax, r8d
  sar eax, 8
  mov [rdi + r9 * 2 + 120], ax          { TBit.inp }
  inc r9d
  cmp r9d, 12
  jl @ctr
  vmovdqu xmm0, [rcx]
  vpackssdw xmm0, xmm0, [rcx + 16]
  vmovdqu xmm1, [rcx + 32]
  vpackssdw xmm1, xmm1, xmm1
  vmovdqu [rdi + 144], xmm0             { inp 12..19 }
  vmovq qword ptr [rdi + 160], xmm1     { inp 20..23 }

  vmovdqu ymm0, [rdi + 120]
  vpermq ymm0, ymm0, $D8                { the order packssdw gives }
  vmovdqu xmm5, [rdi + 152]             { inp 16..23 }
  mov rax, [rdi]
  vmovdqu ymm1, [rax]
  vmovdqu ymm2, [rax + 32]
  vpsrad ymm1, ymm1, 6
  vpsrad ymm2, ymm2, 6
  vpackssdw ymm1, ymm1, ymm2
  vpmaddwd ymm1, ymm1, ymm0
  vmovdqu xmm2, [rax + 64]
  vmovdqu xmm3, [rax + 80]
  vpsrad xmm2, xmm2, 6
  vpsrad xmm3, xmm3, 6
  vpackssdw xmm2, xmm2, xmm3
  vpmaddwd xmm2, xmm2, xmm5
  vextracti128 xmm3, ymm1, 1
  vpaddd xmm1, xmm1, xmm3
  vpaddd xmm1, xmm1, xmm2               { mixer 0, four partial sums }

  mov rax, [rdi + 8]
  vmovdqu ymm2, [rax]
  vmovdqu ymm3, [rax + 32]
  vpsrad ymm2, ymm2, 6
  vpsrad ymm3, ymm3, 6
  vpackssdw ymm2, ymm2, ymm3
  vpmaddwd ymm2, ymm2, ymm0
  vmovdqu xmm3, [rax + 64]
  vmovdqu xmm4, [rax + 80]
  vpsrad xmm3, xmm3, 6
  vpsrad xmm4, xmm4, 6
  vpackssdw xmm3, xmm3, xmm4
  vpmaddwd xmm3, xmm3, xmm5
  vextracti128 xmm4, ymm2, 1
  vpaddd xmm2, xmm2, xmm4
  vpaddd xmm2, xmm2, xmm3               { mixer 1 }
  vphaddd xmm1, xmm1, xmm2

  mov rax, [rdi + 16]
  vmovdqu ymm2, [rax]
  vmovdqu ymm3, [rax + 32]
  vpsrad ymm2, ymm2, 6
  vpsrad ymm3, ymm3, 6
  vpackssdw ymm2, ymm2, ymm3
  vpmaddwd ymm2, ymm2, ymm0
  vmovdqu xmm3, [rax + 64]
  vmovdqu xmm4, [rax + 80]
  vpsrad xmm3, xmm3, 6
  vpsrad xmm4, xmm4, 6
  vpackssdw xmm3, xmm3, xmm4
  vpmaddwd xmm3, xmm3, xmm5
  vextracti128 xmm4, ymm2, 1
  vpaddd xmm2, xmm2, xmm4
  vpaddd xmm2, xmm2, xmm3               { mixer 2 }
  vpxor xmm3, xmm3, xmm3
  vphaddd xmm2, xmm2, xmm3
  vphaddd xmm1, xmm1, xmm2              { d0 d1 d2 0 }
  vpsrad xmm1, xmm1, 10
  mov eax, -3071
  vmovd xmm2, eax
  vpbroadcastd xmm2, xmm2
  vpmaxsd xmm1, xmm1, xmm2
  mov eax, 3071
  vmovd xmm2, eax
  vpbroadcastd xmm2, xmm2
  vpminsd xmm1, xmm1, xmm2
  vmovdqu [rdi + 168], xmm1             { TBit.d }
  mov rax, [rdi + 184]                  { TBit.fw }
  vpmulld xmm1, xmm1, [rax]
  vpshufd xmm2, xmm1, $4E
  vpaddd xmm1, xmm1, xmm2
  vpshufd xmm2, xmm1, $B1
  vpaddd xmm1, xmm1, xmm2
  vmovd eax, xmm1
  sar eax, 16
  mov ecx, -3071
  cmp eax, ecx
  cmovl eax, ecx
  mov ecx, 3071
  cmp eax, ecx
  cmovg eax, ecx
  lea r10, [rip + T_SQ]
  movsxd rax, eax
  mov eax, [r10 + rax * 4 + 12288]
  shr eax, 4
  mov [rdi + 204], eax                  { TBit.p }
  vzeroupper
  pop rbp
  pop rbx
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

{ the three weight sets (errors in b^.ue) and the twelve counters }
procedure UpdateAvx2(b: PBit; y: LongInt); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
{$endif}
  imul r10d, esi, 65535         { the target }
  vpmovzxwd ymm0, [rdi + 120]
  vpmovzxwd ymm1, [rdi + 136]
  vpmovzxwd ymm2, [rdi + 152]
  xor r9d, r9d
@mix:
  mov rax, [rdi + r9 * 8]               { TBit.wp }
  movzx ecx, word ptr [rdi + r9 * 4 + 192]   { TBit.ue }
  vmovd xmm3, ecx
  vpbroadcastd ymm3, xmm3
  vpmaddwd ymm5, ymm0, ymm3
  vpaddd ymm5, ymm5, [rip + V_2048]
  vpsrad ymm5, ymm5, 12
  vpaddd ymm5, ymm5, [rax + 0]
  vpminsd ymm5, ymm5, [rip + V_WMAX]
  vpmaxsd ymm5, ymm5, [rip + V_WMIN]
  vmovdqu [rax + 0], ymm5
  vpmaddwd ymm5, ymm1, ymm3
  vpaddd ymm5, ymm5, [rip + V_2048]
  vpsrad ymm5, ymm5, 12
  vpaddd ymm5, ymm5, [rax + 32]
  vpminsd ymm5, ymm5, [rip + V_WMAX]
  vpmaxsd ymm5, ymm5, [rip + V_WMIN]
  vmovdqu [rax + 32], ymm5
  vpmaddwd ymm5, ymm2, ymm3
  vpaddd ymm5, ymm5, [rip + V_2048]
  vpsrad ymm5, ymm5, 12
  vpaddd ymm5, ymm5, [rax + 64]
  vpminsd ymm5, ymm5, [rip + V_WMAX]
  vpmaxsd ymm5, ymm5, [rip + V_WMIN]
  vmovdqu [rax + 64], ymm5
  inc r9d
  cmp r9d, 3
  jl @mix
  vzeroupper

  lea r11, [rip + T_RATE]
  xor r9d, r9d
@loop:
  mov rcx, [rdi + r9 * 8 + 24]          { TBit.slot }
  mov eax, [rcx]
  movzx edx, ax                 { n }
  shr eax, 16
  xor eax, $8000                { p }
  cmp edx, 60                   { NLIM }
  adc edx, 0
  movzx r8d, word ptr [r11 + rdx * 2]
  mov esi, r10d
  sub esi, eax
  movsxd rsi, esi
  imul rsi, r8
  sar rsi, 16
  add eax, esi
  mov esi, 16
  cmp eax, esi
  cmovl eax, esi
  mov esi, 65519
  cmp eax, esi
  cmovg eax, esi
  xor eax, $8000
  shl eax, 16
  or eax, edx
  mov [rcx], eax
  inc r9d
  cmp r9d, 12
  jl @loop
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

{ the nine predictions and the features; TPix offsets: pr 0, f 144, act 240,
  mp 256, mw 272, mnb 288, w1 304, n1 308, nw 312, ne 316, ww 320, nn 324,
  left 328, top 332, scale 336, cl 340, ct 344, hm 348, lw 352 }
procedure PredPixAvx2(x: PPix); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  mov rdi, rcx
{$endif}
  vpmovzxbd xmm0, [rdi + 304]           { w1 }
  vpmovzxbd xmm1, [rdi + 308]           { n1 }
  vpmovzxbd xmm2, [rdi + 312]           { nw }
  vpmovzxbd xmm3, [rdi + 316]           { ne }
  vmovdqu [rdi], xmm0                   { pr0 }
  vmovdqu [rdi + 16], xmm1              { pr1 }
  vpaddd xmm4, xmm0, xmm1
  vpcmpeqd xmm5, xmm5, xmm5
  vpsubd xmm4, xmm4, xmm5               { w1 + n1 + 1 }
  vpsrld xmm4, xmm4, 1
  vmovdqu [rdi + 32], xmm4              { pr2 }
  vpaddd xmm4, xmm0, xmm1
  vpsubd xmm4, xmm4, xmm2
  vpminsd xmm5, xmm0, xmm1
  vpmaxsd xmm4, xmm4, xmm5
  vpmaxsd xmm5, xmm0, xmm1
  vpminsd xmm4, xmm4, xmm5
  vmovdqu [rdi + 48], xmm4              { pr3 }
  vpaddd xmm4, xmm0, xmm1
  vpaddd xmm4, xmm4, xmm3
  vpaddd xmm4, xmm4, xmm4               { 2 (w + n + ne) }
  vpaddd xmm4, xmm4, xmm0
  vpaddd xmm4, xmm4, xmm2
  mov eax, 4
  vmovd xmm5, eax
  vpbroadcastd xmm5, xmm5
  vpaddd xmm4, xmm4, xmm5
  vpsrad xmm4, xmm4, 3
  vmovdqu [rdi + 64], xmm4              { pr4 }
  vpmovzxbd xmm4, [rdi + 320]           { ww }
  vpmovzxbd xmm5, [rdi + 324]           { nn }
  vpaddd xmm4, xmm4, xmm5
  vpaddd xmm5, xmm0, xmm1
  vpaddd xmm5, xmm5, xmm5
  vpsubd xmm5, xmm5, xmm4
  vpcmpeqd xmm4, xmm4, xmm4
  vpsubd xmm5, xmm5, xmm4
  vpsrad xmm5, xmm5, 1
  vpxor xmm4, xmm4, xmm4
  vpmaxsd xmm5, xmm5, xmm4
  mov eax, 255
  vmovd xmm4, eax
  vpbroadcastd xmm4, xmm4
  vpminsd xmm5, xmm5, xmm4
  vmovdqu [rdi + 80], xmm5              { pr5 }
  mov rax, [rdi + 352]                  { lw }
  cmp dword ptr [rdi + 348], 0
  je @nomip
  vmovdqu xmm4, [rdi + 256]             { m }
  vmovdqu [rdi + 96], xmm4              { pr6 }
  { features }
  vpsubd xmm5, xmm0, xmm4
  vmovdqu [rdi + 144], xmm5
  vpsubd xmm5, xmm1, xmm4
  vmovdqu [rdi + 160], xmm5
  vpsubd xmm5, xmm0, [rdi + 272]        { w1 - mw }
  vpand xmm5, xmm5, [rdi + 176]
  vmovdqu [rdi + 176], xmm5
  vpsubd xmm5, xmm1, [rdi + 288]        { n1 - mnb }
  vpand xmm5, xmm5, [rdi + 192]
  vmovdqu [rdi + 192], xmm5
  vpsubd xmm5, xmm2, xmm4
  vmovdqu [rdi + 208], xmm5
  vpsubd xmm5, xmm3, xmm4
  vmovdqu [rdi + 224], xmm5
  { pr7: mip plus the neighbours' error }
  vpmovzxbd xmm0, [rdi + 328]           { left }
  vpsubd xmm0, xmm0, [rdi + 368]
  vpmovzxbd xmm1, [rdi + 332]           { top }
  vpsubd xmm1, xmm1, [rdi + 384]
  vmovd xmm2, dword ptr [rdi + 340]
  vpbroadcastd xmm2, xmm2
  vpand xmm0, xmm0, xmm2
  vmovd xmm2, dword ptr [rdi + 344]
  vpbroadcastd xmm2, xmm2
  vpand xmm1, xmm1, xmm2
  vpaddd xmm0, xmm0, xmm1
  vmovd xmm2, dword ptr [rdi + 336]
  vpbroadcastd xmm2, xmm2
  vpmulld xmm0, xmm0, xmm2
  vpsrad xmm1, xmm0, 31                 { div 256 toward zero }
  vpsrld xmm1, xmm1, 24
  vpaddd xmm0, xmm0, xmm1
  vpsrad xmm0, xmm0, 8
  vpaddd xmm0, xmm0, xmm4
  vpxor xmm1, xmm1, xmm1
  vpmaxsd xmm0, xmm0, xmm1
  mov ecx, 255
  vmovd xmm1, ecx
  vpbroadcastd xmm1, xmm1
  vpminsd xmm0, xmm0, xmm1
  vmovdqu [rdi + 112], xmm0             { pr7 }
  vmovdqa xmm5, xmm4                    { base of pr8 = m }
  jmp @lms
@nomip:
  vpxor xmm4, xmm4, xmm4
  vmovdqu [rdi + 96], xmm4
  vmovdqu [rdi + 112], xmm4
  vmovdqu xmm4, [rdi + 32]              { m = pr2 }
  vpsubd xmm5, xmm0, xmm4
  vmovdqu [rdi + 144], xmm5
  vpsubd xmm5, xmm1, xmm4
  vmovdqu [rdi + 160], xmm5
  vpsubd xmm5, xmm2, xmm4
  vmovdqu [rdi + 176], xmm5
  vpsubd xmm5, xmm3, xmm4
  vmovdqu [rdi + 192], xmm5
  vpmovzxbd xmm5, [rdi + 320]
  vpsubd xmm5, xmm5, xmm4
  vmovdqu [rdi + 208], xmm5
  vpmovzxbd xmm5, [rdi + 324]
  vpsubd xmm5, xmm5, xmm4
  vmovdqu [rdi + 224], xmm5
  vmovdqa xmm5, xmm4
@lms:
  vmovdqu xmm0, [rdi + 144]
  vpmulld xmm0, xmm0, [rax]
  vmovdqu xmm1, [rdi + 160]
  vpmulld xmm1, xmm1, [rax + 16]
  vpaddd xmm0, xmm0, xmm1
  vmovdqu xmm1, [rdi + 176]
  vpmulld xmm1, xmm1, [rax + 32]
  vpaddd xmm0, xmm0, xmm1
  vmovdqu xmm1, [rdi + 192]
  vpmulld xmm1, xmm1, [rax + 48]
  vpaddd xmm0, xmm0, xmm1
  vmovdqu xmm1, [rdi + 208]
  vpmulld xmm1, xmm1, [rax + 64]
  vpaddd xmm0, xmm0, xmm1
  vmovdqu xmm1, [rdi + 224]
  vpmulld xmm1, xmm1, [rax + 80]
  vpaddd xmm0, xmm0, xmm1
  mov ecx, 32768
  vmovd xmm1, ecx
  vpbroadcastd xmm1, xmm1
  vpaddd xmm0, xmm0, xmm1
  vpsrad xmm0, xmm0, 16
  vpaddd xmm0, xmm0, xmm5
  vpxor xmm1, xmm1, xmm1
  vpmaxsd xmm0, xmm0, xmm1
  mov ecx, 255
  vmovd xmm1, ecx
  vpbroadcastd xmm1, xmm1
  vpminsd xmm0, xmm0, xmm1
  vmovdqu [rdi + 128], xmm0             { pr8 }
  { only the channels of the plane }
  vmovdqu xmm0, [rdi + 240]
  xor eax, eax
@mask:
  vpand xmm1, xmm0, [rdi + rax]
  vmovdqu [rdi + rax], xmm1
  add eax, 16
  cmp eax, 144
  jl @mask
  vzeroupper
{$ifdef WINDOWS}
  pop rdi
{$endif}
end;

{ the linear predictor's weights after the pixel `got` (masked like pr) }
procedure AdaptPixAvx2(x: PPix; got: PLongInt); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
{$endif}
  vmovdqu xmm0, [rsi]
  vpsubd xmm0, xmm0, [rdi + 128]        { er }
  vpslld xmm0, xmm0, 10
  { norm = 64 + sum f^2, then its bit length per channel }
  vmovdqu xmm1, [rdi + 144]
  vpmulld xmm1, xmm1, xmm1
  xor eax, eax
@sq:
  vmovdqu xmm2, [rdi + rax + 160]
  vpmulld xmm2, xmm2, xmm2
  vpaddd xmm1, xmm1, xmm2
  add eax, 16
  cmp eax, 80
  jl @sq
  mov eax, 64
  vmovd xmm2, eax
  vpbroadcastd xmm2, xmm2
  vpaddd xmm1, xmm1, xmm2
  vmovd eax, xmm1
  bsr eax, eax
  inc eax
  vmovd xmm2, eax
  vpextrd eax, xmm1, 1
  bsr eax, eax
  inc eax
  vpinsrd xmm2, xmm2, eax, 1
  vpextrd eax, xmm1, 2
  bsr eax, eax
  inc eax
  vpinsrd xmm2, xmm2, eax, 2
  vpextrd eax, xmm1, 3
  bsr eax, eax
  inc eax
  vpinsrd xmm2, xmm2, eax, 3
  mov eax, 262144
  vmovd xmm3, eax
  vpbroadcastd xmm3, xmm3
  mov eax, -262144
  vmovd xmm4, eax
  vpbroadcastd xmm4, xmm4
  mov rax, [rdi + 352]
  xor ecx, ecx
@up:
  vpmulld xmm1, xmm0, [rdi + rcx + 144]
  vpsravd xmm1, xmm1, xmm2
  vpaddd xmm1, xmm1, [rax + rcx]
  vpmaxsd xmm1, xmm1, xmm4
  vpminsd xmm1, xmm1, xmm3
  vmovdqu [rax + rcx], xmm1
  add ecx, 16
  cmp ecx, 96
  jl @up
  vzeroupper
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

const
  V_HSALT: array[0..15] of LongWord = ($CA516EC7, $503D3932, $D629039D, $5C14CE08, $E2009873, $67EC62DE, $EDD82D49, $73C3F7B4, $F9AFC21F, $7F9B8C8A, $058756F5, $8B732160, $115EEBCB, $974AB636, $1D3680A1, $A3224B0C);
  V_HADD: array[0..7] of LongWord = ($7F4A7C15, $7F4A7C15, $7F4A7C15, $7F4A7C15, $7F4A7C15, $7F4A7C15, $7F4A7C15, $7F4A7C15);
  V_HMUL1: array[0..7] of LongWord = ($9E3779B1, $9E3779B1, $9E3779B1, $9E3779B1, $9E3779B1, $9E3779B1, $9E3779B1, $9E3779B1);
  V_HMUL2: array[0..7] of LongWord = ($85EBCA6B, $85EBCA6B, $85EBCA6B, $85EBCA6B, $85EBCA6B, $85EBCA6B, $85EBCA6B, $85EBCA6B);
  V_HMUL3: array[0..7] of LongWord = ($2545F491, $2545F491, $2545F491, $2545F491, $2545F491, $2545F491, $2545F491, $2545F491);
  V_LANE: array[0..15] of LongWord = ($00000000, $00000001, $00000002, $00000003, $00000004, $00000005, $00000006, $00000007, $00000008, $00000009, $0000000A, $0000000B, $0000000C, $0000000D, $0000000E, $0000000F);


{ nu[j] := ln(upper half) - ln(lower half) for the nine pixel predictions;
  pk: 17 prefix sums each. Baseline x86-64 only. }
procedure NuSplitAsm(pk: PLongInt; lo, me, hi: LongInt; nu: PLongInt); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rax, [rsp + 56]           { nu, the fifth argument }
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
  mov rcx, r9
  mov r8, rax
{$endif}
  push rbx
  push rbp
  lea r10, [rip + T_LN]
  movsxd rsi, esi
  movsxd rdx, edx
  movsxd r11, ecx
  mov ebp, 9
@loop:
  mov eax, [rdi + r11 * 4]
  mov r9d, [rdi + rdx * 4]
  sub eax, r9d                  { upper mass }
  sub r9d, [rdi + rsi * 4]      { lower mass }
  { lnq8 of eax and r9d; a mass of 0 cannot happen (every T_EXP is >= 1) }
  bsr ebx, eax
  mov ecx, 31
  sub ecx, ebx
  shl eax, cl
  shr eax, 23
  and eax, 255
  imul ebx, ebx, 45426
  shr ebx, 8
  movzx eax, word ptr [r10 + rax * 2]
  add eax, ebx
  bsr ebx, r9d
  mov ecx, 31
  sub ecx, ebx
  shl r9d, cl
  shr r9d, 23
  and r9d, 255
  imul ebx, ebx, 45426
  shr ebx, 8
  movzx r9d, word ptr [r10 + r9 * 2]
  add r9d, ebx
  sub eax, r9d
  mov ecx, -2047
  cmp eax, ecx
  cmovl eax, ecx
  mov ecx, 2047
  cmp eax, ecx
  cmovg eax, ecx
  mov [r8], eax
  add r8, 4
  add rdi, 68
  dec ebp
  jnz @loop
  pop rbp
  pop rbx
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

{ the middle limit of an endpoint's tree node, for the predictions in use
  (mu >= 0). e: ctr 0, inv 48, lower 96, upper 144, middle 192 (CDF, Q20),
  mu 240 }
procedure NuMidAsm(e: PEndp; me: LongInt; nu: PLongInt); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
{$endif}
  push rbx
  push rbp
  lea r10, [rip + T_LN]
  lea r11, [rip + T_SQ]
  shl esi, 8                    { me * 256 }
  xor r9d, r9d
@loop:
  xor eax, eax
  cmp dword ptr [rdi + r9 * 4 + 240], 0
  jl @store
  mov eax, esi
  sub eax, [rdi + r9 * 4]
  movsxd rax, eax
  movsxd rcx, dword ptr [rdi + r9 * 4 + 48]
  imul rax, rcx
  sar rax, 14
  mov rcx, -3072
  cmp rax, rcx
  cmovl rax, rcx
  mov rcx, 3071
  cmp rax, rcx
  cmovg rax, rcx
  { squash20 takes a 32-bit value: the shifted product fits it }
  mov r8d, [r11 + rax * 4 + 12288]
  mov [rdi + r9 * 4 + 192], r8d
  mov eax, [rdi + r9 * 4 + 144]
  sub eax, r8d
  add eax, 10                   { upper }
  sub r8d, [rdi + r9 * 4 + 96]
  add r8d, 10                   { lower }
  bsr ebx, eax
  mov ecx, 31
  sub ecx, ebx
  shl eax, cl
  shr eax, 23
  and eax, 255
  imul ebx, ebx, 45426
  shr ebx, 8
  movzx eax, word ptr [r10 + rax * 2]
  add eax, ebx
  bsr ebx, r8d
  mov ecx, 31
  sub ecx, ebx
  shl r8d, cl
  shr r8d, 23
  and r8d, 255
  imul ebx, ebx, 45426
  shr ebx, 8
  movzx r8d, word ptr [r10 + r8 * 2]
  add r8d, ebx
  sub eax, r8d
  mov ecx, -1946
  cmp eax, ecx
  cmovl eax, ecx
  mov ecx, 1946
  cmp eax, ecx
  cmovg eax, ecx
@store:
  mov [rdx + r9 * 4], eax
  inc r9d
  cmp r9d, 11
  jl @loop
  pop rbp
  pop rbx
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

{ the twelve buckets of a field: base[i] = i shl tlog + ((Hsh(kk[i],
  Hsh(salt, i)) * M) shr (32 - tlog)) and mask. sk = salt * $9E3779B1.
  kk[0..15] are read; base gets 16 entries, the first 12 used }
procedure BucketsAvx2(kk, base: PLongWord; sk, tlog, mask: LongWord); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov eax, [rsp + 56]
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
  mov rcx, r9
  mov r8d, eax
{$endif}
  vmovd xmm0, edx
  vpbroadcastd ymm0, xmm0       { salt part }
  vmovd xmm1, r8d
  vpbroadcastd ymm1, xmm1       { mask }
  vmovd xmm2, ecx               { tlog }
  mov eax, 32
  sub eax, ecx
  vmovd xmm3, eax               { 32 - tlog }
  xor eax, eax
@loop:
  lea r10, [rip + V_HSALT]
  vpxor ymm4, ymm0, [r10 + rax]
  vpsrld ymm5, ymm4, 15
  vpxor ymm4, ymm4, ymm5        { Hsh(salt, i) }
  vpaddd ymm4, ymm4, [rip + V_HADD]
  vpmulld ymm4, ymm4, [rip + V_HMUL2]
  vmovdqu ymm5, [rdi + rax]
  vpmulld ymm5, ymm5, [rip + V_HMUL1]
  vpxor ymm4, ymm4, ymm5
  vpsrld ymm5, ymm4, 15
  vpxor ymm4, ymm4, ymm5
  vpmulld ymm4, ymm4, [rip + V_HMUL3]
  vpsrld ymm4, ymm4, xmm3
  vpand ymm4, ymm4, ymm1
  lea r10, [rip + V_LANE]
  vmovdqu ymm5, [r10 + rax]
  vpslld ymm5, ymm5, xmm2
  vpaddd ymm4, ymm4, ymm5
  vmovdqu [rsi + rax], ymm4
  add eax, 32
  cmp eax, 64
  jl @loop
  vzeroupper
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

{$endif}

{ ---- arithmetic coder ---- }

function AcGet(s: PState): LongWord; inline;
begin
  if s^.spos < s^.slen then begin
    Result := s^.src[s^.spos];
    Inc(s^.spos);
  end else begin
    { a valid stream is read exactly to its end: stop at the next row }
    Result := 0;
    s^.full := True;
  end;
end;

procedure AcPut(s: PState; c: LongWord); inline;
begin
  if s^.dpos < s^.cap then begin
    s^.dst[s^.dpos] := Byte(c);
    Inc(s^.dpos);
  end else
    s^.full := True;
end;

{ p: P(1), 16 bits, 1..65535 }
function AcCode(s: PState; y: LongInt; p: LongWord): LongInt;
var x1, x2, m: LongWord;
begin
  x1 := s^.x1;
  x2 := s^.x2;
  m := x1 + LongWord((QWord(LongWord(x2 - x1)) * p) shr 16);
  if s^.dec then y := Ord(s^.x <= m);
  if y <> 0 then x2 := m else x1 := m + 1;
  while ((x1 xor x2) and LongWord($FF000000)) = 0 do begin
    if s^.dec then s^.x := LongWord(s^.x shl 8) or AcGet(s)
    else AcPut(s, x2 shr 24);
    x1 := LongWord(x1 shl 8);
    x2 := LongWord(x2 shl 8) or 255;
  end;
  s^.x1 := x1;
  s^.x2 := x2;
  Result := y;
end;

{ ---- one modelled bit ---- }

{ the bucket of every context: size slots (a power of two); salt mixes the
  field and the tree node }
procedure SetBuckets(s: PState; nk: LongInt; salt, size: LongWord);
var i: LongInt; h, o, k: LongWord;
begin
  {$ifdef PTA_SSE2}
  if s^.avx2 then begin
    for i := nk to 15 do s^.kk[i] := 0;
    BucketsAvx2(@s^.kk[0], @s^.base[0], LongWord(salt * LongWord($9E3779B1)), s^.tlog, not (size - 1));
    for i := 0 to cNC - 1 do Prefetch(s^.tab[s^.base[i]]);
    Exit;
  end;
  {$endif}
  for i := 0 to cNC - 1 do begin
    if i < nk then k := s^.kk[i] else k := 0;
    h := LongWord(Hsh(k, Hsh(salt, LongWord(i))) * LongWord($2545F491));
    o := (h shr (32 - s^.tlog)) and not (size - 1);
    s^.base[i] := (LongWord(i) shl s^.tlog) + o;
    { the tables do not fit the caches: ask for the bucket early }
    Prefetch(s^.tab[s^.base[i]]);
  end;
end;

function CodeBit(s: PState; y: LongInt; node, s0, s1, s2, sf: LongWord): LongInt;
var
  b: PBit;
  q: array[0..cNS - 1] of LongInt;
  fw: PLongInt;
  wn: PWord;
  k, p, dot, z, t, err: LongInt;
  n, lr, pr: LongWord;
begin
  b := @s^.bit;
  b^.wp[0] := @s^.w[0][s0 * cNI];
  b^.wp[1] := @s^.w[1][s1 * cNI];
  b^.wp[2] := @s^.w[2][s2 * cNI];
  fw := @s^.fw[sf, 0];
  b^.fw := fw;
  {$ifdef PTA_SSE2}
  if s^.avx2 then
    p := PredictAvx2(b, s^.tab + node, @s^.base[0], @s^.nu[0])
  else
  {$endif}
  begin
    for k := 0 to cNN do b^.inp[cNC + k] := SmallInt(s^.nu[k]);
    {$ifdef PTA_SSE2}
    if s^.simd then begin
      CtrGatherAsm(s^.tab + node, @s^.base[0], @b^.inp[0], @b^.slot[0]);
      for k := 0 to cNS - 1 do b^.d[k] := MixDotSse2(b^.wp[k], @b^.inp[0]);
    end else
    {$endif}
    begin
      CtrGatherPlain(s^.tab + node, @s^.base[0], @b^.inp[0], @b^.slot[0]);
      for k := 0 to cNS - 1 do b^.d[k] := MixDotPlain(b^.wp[k], @b^.inp[0]);
    end;
    for k := 0 to cNS - 1 do b^.d[k] := iclamp(SarLongint(b^.d[k], 10), -3071, 3071);
    dot := fw[0] * b^.d[0] + fw[1] * b^.d[1] + fw[2] * b^.d[2];
    z := iclamp(SarLongint(dot, 16), -3071, 3071);
    p := LongInt(T_SQ[z + 3072] shr 4);
  end;
  for k := 0 to cNS - 1 do q[k] := LongInt(T_SQ[b^.d[k] + 3072] shr 4);
  pr := LongWord(iclamp(p, 24, 65512));
  y := AcCode(s, y, pr);
  t := y shl 16;
  { mixers }
  err := t - p;
  for k := 0 to cNS - 1 do fw[k] := iclamp(fw[k] + SarLongint(b^.d[k] * err + 65536, 17), -131072, 131072);
  wn := @s^.wn[0, s0];
  for k := 0 to cNS - 1 do begin
    case k of
      1: wn := @s^.wn[1, s1];
      2: wn := @s^.wn[2, s2];
    end;
    n := wn^;
    if n < 65535 then wn^ := Word(n + 1);
    lr := T_LR[n shr 2];
    b^.ue[k] := iclamp(SarLongint((t - q[k]) * LongInt(lr) + 2048, 12), -32767, 32767);
  end;
  {$ifdef PTA_SSE2}
  if s^.avx2 then
    UpdateAvx2(b, y)
  else if s^.simd then begin
    for k := 0 to cNS - 1 do MixUpdateSse2(b^.wp[k], @b^.inp[0], b^.ue[k]);
    CtrUpdateAsm(@b^.slot[0], y);
  end else
  {$endif}
  begin
    for k := 0 to cNS - 1 do MixUpdatePlain(b^.wp[k], @b^.inp[0], b^.ue[k]);
    CtrUpdatePlain(@b^.slot[0], y);
  end;
  Result := y;
end;

{ a small field of n bits (mode, partition, rotation, ...): contexts
  kk[0..nk-1] }
function CodeField(s: PState; v: LongWord; n: LongInt; id: LongWord; nk: LongInt): LongWord;
var i, j, b: LongInt; node, local, sm: LongWord;
begin
  for j := 0 to cNN - 1 do s^.nu[j] := 0;
  node := 1;
  local := 1;
  for i := n - 1 downto 0 do begin
    if ((n - 1 - i) and 3) = 0 then begin
      SetBuckets(s, nk, Hsh(1000 + id, node), 16);
      local := 1;
    end;
    if node < 63 then sm := node else sm := 63;
    sm := 3000 + id * 64 + sm;
    b := CodeBit(s, LongInt((v shr i) and 1), local, sm, sm, sm, 200 + id);
    node := node * 2 + LongWord(b);
    local := local * 2 + LongWord(b);
  end;
  Result := node - (LongWord(1) shl n);
end;

{ ---- BC7 blocks ---- }

function SubsetOf(ns, part, i: LongInt): LongInt; inline;
begin
  if ns = 1 then Result := 0
  else if ns = 2 then Result := T_P2[part * 16 + i]
  else Result := T_P3[part * 16 + i];
end;

function IsAnchor(ns, part, i: LongInt): LongInt;
begin
  if i = 0 then Exit(1);
  if ns = 2 then Exit(Ord(i = T_A2[part]));
  if ns = 3 then Exit(Ord((i = T_A3A[part]) or (i = T_A3B[part])));
  Result := 0;
end;

function GetBits(p: PByte; var pos: LongInt; n: LongInt): LongWord;
var i, k: LongInt; v: LongWord;
begin
  v := 0;
  k := pos;
  for i := 0 to n - 1 do begin
    v := v or (LongWord((p[k shr 3] shr (k and 7)) and 1) shl i);
    Inc(k);
  end;
  pos := k;
  Result := v;
end;

procedure PutBits(p: PByte; var pos: LongInt; v: LongWord; n: LongInt);
var i, k: LongInt;
begin
  k := pos;
  for i := 0 to n - 1 do begin
    p[k shr 3] := Byte(p[k shr 3] or (((v shr i) and 1) shl (k and 7)));
    Inc(k);
  end;
  pos := k;
end;

procedure ParseBlk(src: PByte; b: PBlk);
var i, m, pos, ne, np, c, e: LongInt; o: TModeInfo;
begin
  FillChar(b^, SizeOf(TBlk), 0);
  Move(src^, b^.raw[0], 16);
  m := 0;
  while (m < 8) and ((src[0] shr m) and 1 = 0) do Inc(m);
  b^.mode := Byte(m);
  if m = 8 then Exit;
  o := MD[m];
  pos := m + 1;
  b^.part := Byte(GetBits(src, pos, o.pbits));
  b^.rot := Byte(GetBits(src, pos, o.rb));
  b^.isel := Byte(GetBits(src, pos, o.isb));
  ne := 2 * o.ns;
  for c := 0 to 2 do
    for e := 0 to ne - 1 do b^.ep[e, c] := Byte(GetBits(src, pos, o.cb));
  for e := 0 to ne - 1 do b^.ep[e, 3] := Byte(GetBits(src, pos, o.ab));
  if o.epb <> 0 then np := ne
  else if o.spb <> 0 then np := o.ns
  else np := 0;
  for e := 0 to np - 1 do b^.pb[e] := Byte(GetBits(src, pos, 1));
  for i := 0 to 15 do b^.i1[i] := Byte(GetBits(src, pos, o.ib - IsAnchor(o.ns, b^.part, i)));
  if o.ib2 <> 0 then
    for i := 0 to 15 do b^.i2[i] := Byte(GetBits(src, pos, o.ib2 - Ord(i = 0)));
end;

procedure PackBlk(dst: PByte; b: PBlk);
var i, m, pos, ne, np, c, e: LongInt; o: TModeInfo;
begin
  if b^.mode = 8 then begin
    Move(b^.raw[0], dst^, 16);
    Exit;
  end;
  FillChar(dst^, 16, 0);
  m := b^.mode;
  o := MD[m];
  pos := 0;
  PutBits(dst, pos, LongWord(1) shl m, m + 1);
  PutBits(dst, pos, b^.part, o.pbits);
  PutBits(dst, pos, b^.rot, o.rb);
  PutBits(dst, pos, b^.isel, o.isb);
  ne := 2 * o.ns;
  for c := 0 to 2 do
    for e := 0 to ne - 1 do PutBits(dst, pos, b^.ep[e, c], o.cb);
  for e := 0 to ne - 1 do PutBits(dst, pos, b^.ep[e, 3], o.ab);
  if o.epb <> 0 then np := ne
  else if o.spb <> 0 then np := o.ns
  else np := 0;
  for e := 0 to np - 1 do PutBits(dst, pos, b^.pb[e], 1);
  for i := 0 to 15 do PutBits(dst, pos, b^.i1[i], o.ib - IsAnchor(o.ns, b^.part, i));
  if o.ib2 <> 0 then
    for i := 0 to 15 do PutBits(dst, pos, b^.i2[i], o.ib2 - Ord(i = 0));
end;

{ 8-bit endpoints in real channel order }
procedure ExpandBlk(b: PBlk);
var e, c, rc, n, v: LongInt; hasp: Boolean; o: TModeInfo;
begin
  o := MD[b^.mode];
  hasp := (o.epb <> 0) or (o.spb <> 0);
  for e := 0 to 2 * o.ns - 1 do
    for c := 0 to 3 do begin
      rc := c;
      if b^.rot <> 0 then begin
        if c = 3 then rc := b^.rot - 1
        else if c = b^.rot - 1 then rc := 3;
      end;
      if c < 3 then n := o.cb else n := o.ab;
      if n = 0 then begin
        b^.ec[e, rc] := 255;
        Continue;
      end;
      v := b^.ep[e, c];
      if hasp then begin
        if o.epb <> 0 then v := v * 2 + b^.pb[e]
        else v := v * 2 + b^.pb[e div 2];
        Inc(n);
      end;
      v := v shl (8 - n);
      b^.ec[e, rc] := Byte(v or (v shr n));
    end;
end;

{ ---- pictures ---- }

function Pix(l: PLevel; x, y: LongInt): PByte; inline;
begin
  Result := l^.img + (SizeInt(y - l^.base) * l^.bw * 4 + x) * 4;
end;

{ the 2x2 average of the larger level at pixel (x, y) of this one }
procedure MipAt(g: PLevel; x, y: LongInt; var res: TFour);
var xm, ym, x0, x1, y0, y1, k: LongInt; a, b, c, d: PByte;
begin
  xm := LongInt(g^.bw) * 4 - 1;
  ym := LongInt(g^.bh) * 4 - 1;
  x0 := imin(2 * x, xm);
  x1 := imin(2 * x + 1, xm);
  y0 := imin(2 * y, ym);
  y1 := imin(2 * y + 1, ym);
  a := Pix(g, x0, y0);
  b := Pix(g, x1, y0);
  c := Pix(g, x0, y1);
  d := Pix(g, x1, y1);
  for k := 0 to 3 do res[k] := (a[k] + b[k] + c[k] + d[k] + 2) shr 2;
end;

{ ---- endpoints ---- }

{ an n-bit endpoint value; mu[j]: predictions in Q4 (0..4080), -1 = none }
function CodeEndpoint(s: PState; v: LongWord; n, mode, ch, e01: LongInt; const mu: TDirect;
                      nk, act: LongInt): LongWord;
var
  ep: TEndp;
  sc: PLongInt;
  tot, i, j, id, me, b, sd, r: LongInt;
  node, local, sn: LongWord;
  {$ifndef PTA_SSE2}
  m: LongWord;
  {$endif}
begin
  tot := 1 shl n;
  sc := @s^.esc[mode, e01, ch, 0];
  for j := 0 to cNN - 1 do begin
    ep.mu[j] := mu[j];
    { the root's limits are 0 and tot: probabilities 0 and 1 }
    ep.lower[j] := 0;
    ep.upper[j] := 1 shl 20;
    ep.middle[j] := 0;
    if mu[j] < 0 then Continue;
    ep.ctr[j] := ((mu[j] + 8) * tot) shr 4;                  { Q8 value units }
    sd := imax((((sc[j] * tot) shr 8) * 154) shr 8, 31);     { 0.6 * spread }
    ep.inv[j] := LongInt(LongWord(1 shl 22) div LongWord(sd));
  end;
  id := mode * 8 + e01 * 4 + ch;
  node := 1;
  local := 1;
  for i := n - 1 downto 0 do begin
    { only the middle limit is new: the outer two are an ancestor's middle }
    me := LongInt(node shl (i + 1)) - tot + (1 shl i);
    {$ifdef PTA_SSE2}
    NuMidAsm(@ep, me, @s^.nu[0]);
    {$else}
    for j := 0 to cNN - 1 do begin
      s^.nu[j] := 0;
      if ep.mu[j] < 0 then Continue;
      m := squash20(LongInt(SarInt64(Int64(me * 256 - ep.ctr[j]) * ep.inv[j], 14)));
      ep.middle[j] := LongInt(m);
      s^.nu[j] := iclamp(lnq8(LongWord(ep.upper[j]) - m + 10) - lnq8(m - LongWord(ep.lower[j]) + 10), -1946, 1946);
    end;
    {$endif}
    if ((n - 1 - i) and 3) = 0 then begin
      SetBuckets(s, nk, Hsh(2000 + LongWord((mode * 64 + e01 * 8 + ch) * 8 + (e01 and 1)), node), 16);
      local := 1;
    end;
    if node < 127 then sn := node else sn := 127;
    b := CodeBit(s, LongInt((v shr i) and 1), local,
                 LongWord(id * 8 + i),
                 LongWord((ch * 2 + e01) * 128) + sn,
                 LongWord(1024 + act * 8 + i + ch * 128 + e01 * 512),
                 LongWord(i + Ord(ch = 3) * 8 + e01 * 16));
    if b <> 0 then ep.lower := ep.middle else ep.upper := ep.middle;
    node := node * 2 + LongWord(b);
    local := local * 2 + LongWord(b);
  end;
  v := node - LongWord(tot);
  r := LongInt(((2 * v + 1) * 2048) shr n) - 8;              { Q4 }
  for j := 0 to cNN - 1 do
    if mu[j] >= 0 then sc[j] := sc[j] + SarLongint(Abs(r - mu[j] - 8) * 16 - sc[j], 5);
  Result := v;
end;

{ the principal axis of the mip prediction inside one subset -> the expected
  endpoints (Q4) }
procedure ProjectMip(const q: TAround; ns, part, sub: LongInt; const ca: TFour; nc: LongInt;
                     var e0, e1: TFour);
var
  me, ax, a2: TFour;
  cv: array[0..3] of TFour;
  i, c, d, n, g, it, sh, big, l2, lo, hi, an, t, xx: LongInt;
  first: Boolean;
begin
  FillChar(me, SizeOf(me), 0);
  n := 0;
  for i := 0 to 15 do
    if SubsetOf(ns, part, i) = sub then begin
      Inc(n);
      for c := 0 to 3 do me[c] := me[c] + q.mp[i][ca[c]];
    end;
  if n = 0 then n := 1;
  for c := 0 to 3 do me[c] := me[c] * 16 div n;
  FillChar(cv, SizeOf(cv), 0);
  for i := 0 to 15 do
    if SubsetOf(ns, part, i) = sub then
      for c := 0 to nc - 1 do
        for d := 0 to nc - 1 do
          cv[c][d] := cv[c][d] + SarLongint((q.mp[i][ca[c]] * 16 - me[c]) * (q.mp[i][ca[d]] * 16 - me[d]), 10);
  g := 0;
  for c := 1 to nc - 1 do
    if cv[c][c] > cv[g][g] then g := c;
  FillChar(ax, SizeOf(ax), 0);
  for c := 0 to nc - 1 do ax[c] := cv[g][c];
  ax[g] := ax[g] + 1;
  for it := 0 to 4 do begin
    { scale the axis so that its largest component is in 512..1023 }
    big := 0;
    for c := 0 to nc - 1 do big := imax(big, Abs(ax[c]));
    if big = 0 then Break;
    sh := ilog(LongWord(big)) - 10;
    for c := 0 to nc - 1 do
      if sh >= 0 then ax[c] := ax[c] div (1 shl sh)
      else ax[c] := ax[c] * (1 shl (-sh));
    if it = 4 then Break;
    FillChar(a2, SizeOf(a2), 0);
    for c := 0 to nc - 1 do
      for d := 0 to nc - 1 do a2[c] := a2[c] + SarLongint(cv[c][d], 4) * ax[d];
    for c := 0 to nc - 1 do ax[c] := a2[c];
  end;
  l2 := 0;
  for c := 0 to nc - 1 do l2 := l2 + ax[c] * ax[c];
  l2 := (l2 shr 4) + 1;
  lo := 0;
  hi := 0;
  an := 0;
  first := True;
  for i := 0 to 15 do
    if SubsetOf(ns, part, i) = sub then begin
      t := 0;
      for c := 0 to nc - 1 do t := t + (q.mp[i][ca[c]] * 16 - me[c]) * ax[c];
      t := SarLongint(t, 4);
      lo := imin(lo, t);
      hi := imax(hi, t);
      if first then begin
        an := t;
        first := False;
      end;
    end;
  if an - lo > hi - an then begin
    t := lo;
    lo := hi;
    hi := t;
  end;
  for c := 0 to nc - 1 do begin
    xx := ax[c];
    { |t| <= 2^20 and |ax| < 2^10: the products fit 32 bits }
    e0[c] := me[c] + (lo * xx) div l2;
    e1[c] := me[c] + (hi * xx) div l2;
  end;
end;

procedure CodeEndpoints(s: PState; b, bl, bt: PBlk; const q: TAround; cur: PLevel);
var
  ca, e0m, e1m: TFour;
  mu: TDirect;
  o: TModeInfo;
  q0: PByte;
  k: PLongWord;
  mo, stride, sub, e, ei, c, cc, n, j, t, a, z, h, err, err2, errm, bor, near, far, p0, o0, n0, base, r: LongInt;
  repL, repT, bx, by, ph: Boolean;
  one, v, pv, qb, q1, qm, pc, pc0, pc2, hL, hT, epL, epT: LongWord;
begin
  one := 1;       { a variable, so that FPC does not fold a wrapping constant }
  mo := b^.mode;
  o := MD[mo];
  ca[0] := 0;
  ca[1] := 1;
  ca[2] := 2;
  ca[3] := 3;                                     { stored channel -> real channel }
  if b^.rot <> 0 then begin
    ca[b^.rot - 1] := 3;
    ca[3] := b^.rot - 1;
  end;
  repL := (bl <> nil) and (bl^.mode = mo) and (bl^.rot = b^.rot) and (bl^.part = b^.part);
  repT := (bt <> nil) and (bt^.mode = mo) and (bt^.rot = b^.rot) and (bt^.part = b^.part);
  bx := q.px > 0;
  by := q.py > s^.top * 4;
  q0 := Pix(cur, q.px, q.py);
  stride := LongInt(cur^.bw) * 16;
  k := @s^.kk[0];
  for sub := 0 to o.ns - 1 do begin
    FillChar(e0m, SizeOf(e0m), 0);
    FillChar(e1m, SizeOf(e1m), 0);
    ph := q.hm;
    if ph then begin
      if o.ib2 <> 0 then ProjectMip(q, o.ns, b^.part, sub, ca, 3, e0m, e1m)
      else ProjectMip(q, o.ns, b^.part, sub, ca, 4, e0m, e1m);
      if o.ib2 <> 0 then begin
        a := q.mmin[ca[3]] * 16;
        z := q.mmax[ca[3]] * 16;
        t := q.mp[0][ca[3]] * 16;
        if t - a > z - t then begin
          h := a;
          a := z;
          z := h;
        end;
        e0m[3] := a;
        e1m[3] := z;
      end;
    end;
    for e := 0 to 1 do begin
      ei := sub * 2 + e;
      err := 0;
      err2 := 0;
      errm := 0;
      for c := 0 to 3 do begin
        if c < 3 then n := o.cb else n := o.ab;
        if n = 0 then Continue;
        cc := ca[c];
        if (c = 3) and (o.ib2 <> 0) then begin
          err := 0;
          err2 := 0;
          errm := 0;
        end;
        for j := 0 to cNN - 1 do mu[j] := -1;
        bor := q.bor[cc];
        near := bor;
        if bx and by then near := (q0[-4 + cc] + q0[-stride + cc]) * 8
        else if bx then near := q0[-4 + cc] * 16
        else if by then near := q0[-stride + cc] * 16;
        far := bor;
        if e <> 0 then begin
          p0 := LongInt((LongInt(b^.ep[ei - 1, c]) shl 12) shr n);
          if Abs(q.bmax[cc] * 16 - p0) > Abs(q.bmin[cc] * 16 - p0) then far := q.bmax[cc] * 16
          else far := q.bmin[cc] * 16;
        end;
        o0 := bor;
        n0 := bor;
        if (bl <> nil) and (bl^.mode < 8) then begin
          if repL then o0 := bl^.ec[ei, cc] * 16 else o0 := bl^.ec[e, cc] * 16;
        end;
        if (bt <> nil) and (bt^.mode < 8) then begin
          if repT then n0 := bt^.ec[ei, cc] * 16 else n0 := bt^.ec[e, cc] * 16;
        end;
        if e <> 0 then base := far else base := near;
        mu[0] := iclamp(bor + err, 0, 4080);
        mu[1] := iclamp(base + err2, 0, 4080);
        mu[2] := base;
        mu[3] := o0;
        mu[4] := n0;
        if e <> 0 then mu[5] := LongInt((LongInt(b^.ep[ei - 1, c]) shl 12) shr n);
        if ph then begin
          if e <> 0 then t := e1m[c] else t := e0m[c];
          mu[6] := iclamp(t, 0, 4080);
          mu[7] := iclamp(t + errm, 0, 4080);
          if e <> 0 then mu[8] := q.mmax[cc] * 16 else mu[8] := q.mmin[cc] * 16;
          if e <> 0 then mu[9] := q.mmin[cc] * 16 else mu[9] := q.mmax[cc] * 16;
        end;
        if sub <> 0 then mu[10] := LongInt((LongInt(b^.ep[e, c]) shl 12) shr n);
        if e <> 0 then pv := b^.ep[ei - 1, c] else pv := 0;
        qb := LongWord((mu[0] shl n) shr 12);
        q1 := LongWord((mu[1] shl n) shr 12);
        if ph then qm := LongWord((mu[7] shl n) shr 12) + 1 else qm := 0;
        if c <> 0 then pc := b^.ep[ei, c - 1] else pc := 0;
        if (c <> 0) and (e <> 0) then pc0 := b^.ep[ei - 1, c - 1] else pc0 := 0;
        if c > 1 then pc2 := b^.ep[ei, c - 2] else pc2 := 0;
        if bl <> nil then epL := bl^.ep[e, c] else epL := 0;
        if bt <> nil then epT := bt^.ep[e, c] else epT := 0;
        hL := Hsh(LongWord(Ord(repL)), epL);
        hT := Hsh(LongWord(Ord(repT)), epT);
        k[0] := Hsh(pc2, pc);
        k[1] := q1;
        k[2] := hT;
        k[3] := Hsh(Hsh(qb, pc), pv);
        k[4] := Hsh(qm, pv);
        k[5] := qb;
        k[6] := Hsh(qm, one);
        k[7] := hL;
        k[8] := Hsh(pc, LongWord(c));
        k[9] := Hsh(pv, LongWord(e));
        k[10] := Hsh(pv, Hsh(pc, pc0));
        { mip min/max; with no mip mu is -1, taken as unsigned }
        k[11] := Hsh(LongWord(mu[8]) shr (12 - n), LongWord(mu[9]) shr (12 - n));
        v := CodeEndpoint(s, b^.ep[ei, c], n, mo, c, e, mu, 15, q.act);
        b^.ep[ei, c] := Byte(v);
        r := LongInt(((2 * v + 1) * 2048) shr n) - 8;
        err := r - bor;
        err2 := r - base;
        if ph then begin
          if e <> 0 then errm := r - e1m[c] else errm := r - e0m[c];
        end;
      end;
    end;
  end;
end;

{ ---- indices ---- }

{ a pixel as four bytes in a word }
function Pack4(const v: TFour): LongWord; inline;
begin
  Result := LongWord(v[0]) or (LongWord(v[1]) shl 8) or (LongWord(v[2]) shl 16) or (LongWord(v[3]) shl 24);
end;

{ the nine predictions of every channel, and the linear predictor's features }
procedure PredPixPlain(x: PPix);
var
  c, w1, n1, nw, vNE, ww, nn, m, acc: LongInt;
  j: LongInt;
begin
  for c := 0 to 3 do begin
    w1 := (x^.w1 shr (8 * c)) and 255;
    n1 := (x^.n1 shr (8 * c)) and 255;
    nw := (x^.nw shr (8 * c)) and 255;
    vNE := (x^.ne shr (8 * c)) and 255;
    ww := (x^.ww shr (8 * c)) and 255;
    nn := (x^.nn shr (8 * c)) and 255;
    x^.pr[0][c] := w1;
    x^.pr[1][c] := n1;
    x^.pr[2][c] := (w1 + n1 + 1) shr 1;
    x^.pr[3][c] := iclamp(w1 + n1 - nw, imin(w1, n1), imax(w1, n1));
    x^.pr[4][c] := (w1 * 3 + n1 * 2 + nw + vNE * 2 + 4) shr 3;
    x^.pr[5][c] := iclamp(SarLongint(w1 * 2 - ww + n1 * 2 - nn + 1, 1), 0, 255);
    if x^.hm <> 0 then begin
      m := x^.mp[c];
      x^.pr[6][c] := m;
      acc := 0;
      if x^.cl <> 0 then acc := acc + LongInt((x^.left shr (8 * c)) and 255);
      if x^.cl <> 0 then acc := acc - PLongInt(PByte(x) + 368)[c];
      if x^.ct <> 0 then acc := acc + LongInt((x^.top shr (8 * c)) and 255);
      if x^.ct <> 0 then acc := acc - PLongInt(PByte(x) + 384)[c];
      x^.pr[7][c] := iclamp(m + (acc * x^.scale) div 256, 0, 255);
      x^.f[0][c] := w1 - m;
      x^.f[1][c] := n1 - m;
      x^.f[2][c] := (w1 - x^.mw[c]) and x^.f[2][c];
      x^.f[3][c] := (n1 - x^.mnb[c]) and x^.f[3][c];
      x^.f[4][c] := nw - m;
      x^.f[5][c] := vNE - m;
    end else begin
      x^.pr[6][c] := 0;
      x^.pr[7][c] := 0;
      m := x^.pr[2][c];
      x^.f[0][c] := w1 - m;
      x^.f[1][c] := n1 - m;
      x^.f[2][c] := nw - m;
      x^.f[3][c] := vNE - m;
      x^.f[4][c] := ww - m;
      x^.f[5][c] := nn - m;
    end;
    acc := 0;
    for j := 0 to 5 do acc := acc + x^.lw[4 * j + c] * x^.f[j][c];
    x^.pr[8][c] := iclamp(m + SarLongint(acc + 32768, 16), 0, 255);
  end;
  for j := 0 to cNP - 1 do
    for c := 0 to 3 do x^.pr[j][c] := x^.pr[j][c] and x^.act[c];
end;

procedure AdaptPixPlain(x: PPix; got: PLongInt);
var c, f, er, norm, sh: LongInt;
begin
  for c := 0 to 3 do begin
    er := got[c] - x^.pr[8][c];
    norm := 64;
    for f := 0 to 5 do norm := norm + x^.f[f][c] * x^.f[f][c];
    sh := ilog(LongWord(norm));
    for f := 0 to 5 do
      x^.lw[4 * f + c] := iclamp(x^.lw[4 * f + c] + SarLongint(er * x^.f[f][c] * 1024, sh), -262144, 262144);
  end;
end;

procedure CodeIndices(s: PState; b, bl, bt: PBlk; const q: TAround; cur, par: PLevel);
var
  o: TModeInfo;
  ca, chl, got: TFour;
  pal: array[0..2, 0..15, 0..3] of SmallInt;   { real channel order }
  rng: array[0..2] of LongInt;
  ok: array[0..cNP - 1] of Boolean;
  pk: array[0..cNP - 1, 0..16] of LongInt;
  be, dm: array[0..cNP - 1] of LongInt;
  dist: array[0..cNP - 1, 0..15] of LongInt;
  dof: array[0..cNP - 1] of PLongInt;
  key: array[0..cNP - 1] of Int64;
  found: array[0..1] of LongInt;
  dp: PLongInt;
  wt: PByte;
  id, idL, idT: PByte;
  cp: PByte;
  sp: PLongInt;
  k: PLongWord;
  px: PPix;
  mo, stride, width, pl, nb, npal, nch, sub, d, t, c, j, i, ix, iy, x, y, nbits,
  sc, f, pre, lo, me, hi, a, yb, target, pn: LongInt;
  L1, U1, D1, bm, R, LU, node, tt, nd, h1, h2: LongWord;
  hm, use2, hl, ht, haveNE, anchored: Boolean;
begin
  mo := b^.mode;
  o := MD[mo];
  hm := q.hm;
  stride := LongInt(cur^.bw) * 16;
  width := LongInt(cur^.bw) * 4;
  k := @s^.kk[0];
  px := @s^.pix;
  px^.hm := Ord(hm);
  FillChar(pk, SizeOf(pk), 0);
  { the block's mip pixel to the left of / above pixel i }
  ca[0] := 0;
  ca[1] := 1;
  ca[2] := 2;
  ca[3] := 3;
  if b^.rot <> 0 then begin
    ca[b^.rot - 1] := 3;
    ca[3] := b^.rot - 1;
  end;
  if o.ib2 <> 0 then pn := 2 else pn := 1;
  for pl := 0 to pn - 1 do begin                  { plane 0 = colour }
    nb := o.ib;
    if o.ib2 <> 0 then begin
      if pl = 0 then begin
        if b^.isel <> 0 then nb := o.ib2 else nb := o.ib;
      end else begin
        if b^.isel <> 0 then nb := o.ib else nb := o.ib2;
      end;
    end;
    use2 := (o.ib2 <> 0) and ((pl = 0) = (b^.isel = 1));
    if use2 then id := @b^.i2[0] else id := @b^.i1[0];
    npal := 1 shl nb;
    nch := 0;
    FillChar(chl, SizeOf(chl), 0);
    if (o.ib2 <> 0) and (pl <> 0) then begin
      chl[0] := ca[3];
      nch := 1;
    end else begin
      if o.ib2 <> 0 then nch := 3 else nch := 4;
      for c := 0 to nch - 1 do chl[c] := ca[c];
    end;
    if nb = 2 then wt := @WT2[0]
    else if nb = 3 then wt := @WT3[0]
    else wt := @WT4[0];
    rng[0] := 0;
    rng[1] := 0;
    rng[2] := 0;
    FillChar(px^.act, SizeOf(px^.act), 0);
    for t := 0 to nch - 1 do px^.act[chl[t]] := -1;
    for sub := 0 to o.ns - 1 do begin
      d := 0;
      for t := 0 to 3 do
        for j := 0 to npal - 1 do pal[sub, j, t] := 0;
      for t := 0 to nch - 1 do begin
        c := chl[t];
        for j := 0 to npal - 1 do
          pal[sub, j, c] := SmallInt(((64 - wt[j]) * b^.ec[sub * 2, c] + wt[j] * b^.ec[sub * 2 + 1, c] + 32) shr 6);
        d := imax(d, Abs(LongInt(b^.ec[sub * 2, c]) - b^.ec[sub * 2 + 1, c]));
      end;
      if d = 0 then rng[sub] := 0 else rng[sub] := imin(ilog(LongWord(d) shr 1), 7) + 1;
    end;
    idL := nil;
    idT := nil;
    if (bl <> nil) and (bl^.mode = mo) then begin
      if use2 then idL := @bl^.i2[0] else idL := @bl^.i1[0];
    end;
    if (bt <> nil) and (bt^.mode = mo) then begin
      if use2 then idT := @bt^.i2[0] else idT := @bt^.i1[0];
    end;
    for i := 0 to 15 do begin
      sub := SubsetOf(o.ns, b^.part, i);
      ix := i and 3;
      iy := i shr 2;
      x := q.px + ix;
      y := q.py + iy;
      if o.ib2 <> 0 then nbits := nb - Ord(i = 0) else nbits := nb - IsAnchor(o.ns, b^.part, i);
      cp := Pix(cur, x, y);
      hl := x > 0;
      ht := y > s^.top * 4;
      haveNE := ht and ((ix < 3) or (iy = 0)) and (x + 1 < width);
      if hl then px^.w1 := PLongWord(cp - 4)^
      else if ht then px^.w1 := PLongWord(cp - stride)^
      else if hm then px^.w1 := Pack4(q.mp[i])
      else px^.w1 := $80808080;
      if ht then px^.n1 := PLongWord(cp - stride)^ else px^.n1 := px^.w1;
      if hl and ht then px^.nw := PLongWord(cp - stride - 4)^ else px^.nw := px^.n1;
      if haveNE then px^.ne := PLongWord(cp - stride + 4)^ else px^.ne := px^.n1;
      if x > 1 then px^.ww := PLongWord(cp - 8)^ else px^.ww := px^.w1;
      if y - s^.top * 4 > 1 then px^.nn := PLongWord(cp - 2 * stride)^ else px^.nn := px^.n1;
      if hm then begin
        px^.mp := q.mp[i];
        { f[2] and f[3] hold the masks until PredPix }
        if hl then begin
          MipAt(par, x - 1, y, px^.mw);
          FillChar(px^.f[2], 16, $FF);
        end else begin
          FillChar(px^.mw, 16, 0);
          FillChar(px^.f[2], 16, 0);
        end;
        if ht then begin
          MipAt(par, x, y - 1, px^.mnb);
          FillChar(px^.f[3], 16, $FF);
        end else begin
          FillChar(px^.mnb, 16, 0);
          FillChar(px^.f[3], 16, 0);
        end;
        sc := 0;
        px^.cl := 0;
        px^.ct := 0;
        if ix <> 0 then begin
          px^.cl := -1;
          px^.left := PLongWord(cp - 4)^;
          px^.mpl := q.mp[i - 1];
          Inc(sc);
        end;
        if iy <> 0 then begin
          px^.ct := -1;
          px^.top := PLongWord(cp - stride)^;
          px^.mpt := q.mp[i - 4];
          Inc(sc);
        end;
        if sc = 2 then px^.scale := 90
        else if sc <> 0 then px^.scale := 180
        else px^.scale := 0;
      end;
      px^.lw := @s^.lms[Ord(hm), (x and 1) + 2 * (y and 1), 0, 0];
      {$ifdef PTA_SSE2}
      if s^.avx2 then PredPixAvx2(px)
      else
      {$endif}
        PredPixPlain(px);
      for j := 0 to cNP - 1 do ok[j] := True;
      if not hm then begin
        ok[6] := False;
        ok[7] := False;
      end;
      sc := rng[sub] * 8 + imin(7, q.act and 7);
      sp := @s^.se[mo, sc, 0];
      for j := 0 to cNP - 1 do begin
        be[j] := 0;
        dm[j] := 0;
        if not ok[j] then Continue;
        key[j] := Int64(QWord(LongWord(px^.pr[j][0]) or (LongWord(px^.pr[j][1]) shl 16))
          or (QWord(LongWord(px^.pr[j][2]) or (LongWord(px^.pr[j][3]) shl 16)) shl 32));
        { predictors that agree have the same distances: do them once }
        f := 0;
        while (f < j) and not (ok[f] and (key[f] = key[j])) do Inc(f);
        if f < j then begin
          dp := @dist[f, 0];
          dm[j] := dm[f];
          be[j] := be[f];
        end else begin
          dp := @dist[j, 0];
          {$ifdef PTA_SSE2}
          if s^.simd then begin
            DistSse2(@pal[sub, 0, 0], npal, @key[j], dp);
            SqrtMinAsm(dp, npal, @found[0]);
          end else
          {$endif}
          begin
            DistPlain(@pal[sub, 0, 0], npal, @key[j], dp);
            SqrtMinPlain(dp, npal, @found[0]);
          end;
          dm[j] := found[0];
          be[j] := found[1];
        end;
        dof[j] := dp;
        found[0] := dm[j];
        found[1] := LongInt(LongWord(683 shl 10) div LongWord(imax(sp[j], 64)));
        {$ifdef PTA_SSE2}
        if s^.simd then ExpSumAsm(dp, npal, @found[0], @pk[j, 0])
        else
        {$endif}
          ExpSumPlain(dp, npal, @found[0], @pk[j, 0]);
      end;
      if ix <> 0 then L1 := id[i - 1]
      else if idL <> nil then L1 := idL[i + 3]
      else L1 := 16;
      if iy <> 0 then U1 := id[i - 4]
      else if idT <> nil then U1 := idT[i + 12]
      else U1 := 16;
      if (ix <> 0) and (iy <> 0) then D1 := id[i - 5] else D1 := 16;
      if hm then bm := LongWord(be[7]) + 1 else bm := 0;
      R := LongWord(rng[sub]);
      LU := Hsh(L1, U1);
      k[0] := Hsh(be[8], R);
      if i > 1 then h1 := id[i - 2] else h1 := 16;
      if i > 2 then h2 := id[i - 3] else h2 := 16;
      k[1] := Hsh(h1, Hsh(L1, h2));
      k[2] := Hsh(LU, Hsh(D1, LongWord(i)));
      k[3] := Hsh(Hsh(be[8], bm), LU);
      k[4] := Hsh(Hsh(be[0], be[1]), Hsh(bm, be[5]));
      if idL <> nil then h1 := idL[i] else h1 := 16;
      if idT <> nil then h2 := idT[i] else h2 := 16;
      k[5] := Hsh(h1, h2);
      k[6] := Hsh(be[3], LU);
      k[7] := LU;
      k[8] := Hsh(be[4], R);
      k[9] := Hsh(Hsh(be[8], be[0]), Hsh(be[1], R));
      k[10] := Hsh(bm, R * 8 + LongWord(imin(ilog(LongWord(dm[7]) shr 4), 7)));
      k[11] := Hsh(be[2], be[3]);
      node := 1;
      pre := 0;
      tt := LongWord((mo and 7) * 2 + pl);
      anchored := nbits < nb;
      SetBuckets(s, 16, Hsh(3000 + tt, LongWord(Ord(anchored) * 16 + nb)), LongWord(1) shl nb);
      for f := nbits - 1 downto 0 do begin
        lo := pre;
        me := lo + (1 shl f);
        hi := lo + (2 shl f);
        for j := cNP to cNN - 1 do s^.nu[j] := 0;
        {$ifdef PTA_SSE2}
        NuSplitAsm(@pk[0, 0], lo, me, hi, @s^.nu[0]);
        if not hm then begin
          s^.nu[6] := 0;
          s^.nu[7] := 0;
        end;
        {$else}
        for j := 0 to cNP - 1 do begin
          s^.nu[j] := 0;
          if not ok[j] then Continue;
          a := pk[j, me] - pk[j, lo];
          d := pk[j, hi] - pk[j, me];
          s^.nu[j] := iclamp(lnq8(LongWord(d)) - lnq8(LongWord(a)), -2047, 2047);
        end;
        {$endif}
        if anchored then nd := node + 16 else nd := node;
        yb := CodeBit(s, (id[i] shr f) and 1, node,
                      tt * 32 + (nd and 31),
                      512 + R * 32 + (nd and 15) + LongWord(Ord(hm) * 16 + Ord(o.ib2 <> 0) * 512 + Ord(pl <> 0) * 1024),
                      1600 + LongWord(i) * 16 + (nd and 15) + LongWord(Ord(hm) * 256 + Ord(nb = 4) * 512),
                      32 + tt * 4 + LongWord(imin(f, 3)));
        node := node * 2 + LongWord(yb);
        pre := pre + (yb shl f);
      end;
      id[i] := Byte(pre);
      for t := 0 to 3 do got[t] := pal[sub, pre, t];
      for t := 0 to nch - 1 do cp[chl[t]] := Byte(got[chl[t]]);
      { adapt the predictors to the decoded pixel; dof[j][pre] is already the
        distance of prediction j to it }
      for j := 0 to cNP - 1 do begin
        if not ok[j] then Continue;
        target := (dof[j][pre] - SarLongint(dm[j], 1)) * 16;
        sp := @s^.se[mo, rng[sub] * 8 + imin(7, q.act and 7), j];
        sp^ := sp^ + SarLongint((target - sp^) * 5, 8);
      end;
      {$ifdef PTA_SSE2}
      if s^.avx2 then AdaptPixAvx2(px, @got[0])
      else
      {$endif}
        AdaptPixPlain(px, @got[0]);
    end;
  end;
end;

{ ---- the pixels of a coded block ---- }

{ the sixteen pixels of the block `src` at (x, y) of l, as coding it leaves
  them; its mode byte (mode * 4 + rotation, 32 for the reserved one) }
function PaintBlock(l: PLevel; src: PByte; x, y: LongInt): Byte;
var
  b: TBlk;
  o: TModeInfo;
  ca: TFour;
  wt: PByte;
  p: PByte;
  i, pl, pn, nb, sub, t, c, nch, first, w, ix: LongInt;
  use2: Boolean;
begin
  ParseBlk(src, @b);
  if b.mode = 8 then begin
    for i := 0 to 3 do FillChar(Pix(l, x, y + i)^, 16, 0);
    Exit(32);
  end;
  o := MD[b.mode];
  ExpandBlk(@b);
  ca[0] := 0; ca[1] := 1; ca[2] := 2; ca[3] := 3;
  if b.rot <> 0 then begin
    ca[b.rot - 1] := 3;
    ca[3] := b.rot - 1;
  end;
  if o.ib2 <> 0 then pn := 2 else pn := 1;
  for pl := 0 to pn - 1 do begin
    nb := o.ib;
    if o.ib2 <> 0 then begin
      if (pl = 0) = (b.isel <> 0) then nb := o.ib2;
    end;
    use2 := (o.ib2 <> 0) and ((pl = 0) = (b.isel = 1));
    if nb = 2 then wt := @WT2[0]
    else if nb = 3 then wt := @WT3[0]
    else wt := @WT4[0];
    first := 0;
    if o.ib2 = 0 then nch := 4
    else if pl = 0 then nch := 3
    else begin
      first := 3;
      nch := 1;
    end;
    for i := 0 to 15 do begin
      sub := SubsetOf(o.ns, b.part, i);
      if use2 then ix := b.i2[i] else ix := b.i1[i];
      w := wt[ix];
      p := Pix(l, x + (i and 3), y + (i shr 2));
      for t := first to first + nch - 1 do begin
        c := ca[t];
        p[c] := Byte(((64 - w) * b.ec[sub * 2, c] + w * b.ec[sub * 2 + 1, c] + 32) shr 6);
      end;
    end;
  end;
  Result := Byte(b.mode * 4 + b.rot);
end;

{ the parent window for block row `by`: parent block rows 2by-1 .. 2by+1,
  none before 2 * top (another stripe's) }
procedure PaintParent(s: PState; data: PByte; by: LongInt);
var r, bx: LongInt; par: PLevel;
begin
  par := @s^.par;
  par^.base := (2 * by - 1) * 4;
  for r := imax(2 * by - 1, 2 * s^.top) to imin(2 * by + 1, LongInt(par^.bh) - 1) do
    for bx := 0 to LongInt(par^.bw) - 1 do
      par^.mr[SizeInt(r - (2 * by - 1)) * par^.bw + bx] :=
        PaintBlock(par, data + (SizeInt(r) * par^.bw + bx) * 16, bx * 4, r * 4);
end;

{ ---- one level ---- }

function RingAt(s: PState; n: SizeUInt): PBlk; inline;
begin
  Result := s^.ring + (n mod s^.ringn);
end;

{ the sixteen pixels of a block set to the sixteen of the one at src rows }
procedure CopyPixels(cur: PLevel; fromX, fromY, x, y: LongInt);
var j: LongInt;
begin
  for j := 0 to 3 do Move(Pix(cur, fromX, fromY + j)^, Pix(cur, x, y + j)^, 16);
end;

procedure Surroundings(cur, par: PLevel; x, y, ytop: LongInt; var q: TAround);
var
  sum: TFour;
  p: PByte;
  i, c, cnt, d, v: LongInt;
begin
  q.hm := par <> nil;
  q.px := x;
  q.py := y;
  if par <> nil then begin
    for i := 0 to 15 do MipAt(par, x + (i and 3), y + (i shr 2), q.mp[i]);
  end else
    FillChar(q.mp, SizeOf(q.mp), 0);
  FillChar(sum, SizeOf(sum), 0);
  cnt := 0;
  for c := 0 to 3 do begin
    q.bmin[c] := 255;
    q.bmax[c] := 0;
  end;
  for i := 0 to 7 do begin
    if i < 4 then begin
      if y = ytop then Continue;
      p := Pix(cur, x + i, y - 1);
    end else begin
      if x = 0 then Continue;
      p := Pix(cur, x - 1, y + i - 4);
    end;
    Inc(cnt);
    for c := 0 to 3 do begin
      sum[c] := sum[c] + p[c];
      q.bmin[c] := imin(q.bmin[c], p[c]);
      q.bmax[c] := imax(q.bmax[c], p[c]);
    end;
  end;
  for c := 0 to 3 do
    if cnt <> 0 then q.bor[c] := sum[c] * 16 div cnt
    else begin
      if par <> nil then v := q.mp[0][c] else v := 128;
      q.bor[c] := v * 16;
      q.bmin[c] := v;
      q.bmax[c] := v;
    end;
  for c := 0 to 3 do begin
    q.mmin[c] := 255;
    q.mmax[c] := 0;
    for i := 0 to 15 do begin
      q.mmin[c] := imin(q.mmin[c], q.mp[i][c]);
      q.mmax[c] := imax(q.mmax[c], q.mp[i][c]);
    end;
  end;
  d := 0;
  for c := 0 to 2 do
    if par <> nil then d := imax(d, q.mmax[c] - q.mmin[c])
    else d := imax(d, q.bmax[c] - q.bmin[c]);
  q.act := imin(ilog(LongWord(d)), 7);
  if par <> nil then Inc(q.act, 8);
  if par <> nil then q.opa := q.mmin[3] = 255 else q.opa := q.bmin[3] = 255;
end;

{ block rows by0 .. by1 - 1 of a level. data: the level's blocks; pdata: its
  parent's, nil for level 0 }
function CodeLevel(s: PState; data, pdata: PByte; by0, by1: LongInt): Boolean;
var
  cur, par: PLevel;
  b, bl, bt, btl, btr, bll, same: PBlk;
  dat, dp: PByte;
  o: TModeInfo;
  q: TAround;
  k: PLongWord;
  ex: array[0..3] of LongWord;
  bw, bh, bx, by, i, e, c, px, py, x, y, eqL, eqT, eqLT, np, f0: LongInt;
  n: SizeUInt;
  pmr, st, mm, ao, mL, mT, mLT, m, mo, pLeft, pTop, rL, rT, me, prev, opb, npb, h1, h2: LongWord;
begin
  cur := @s^.cur;
  par := nil;
  if pdata <> nil then par := @s^.par;
  s^.top := by0;
  bw := cur^.bw;
  bh := cur^.bh;
  k := @s^.kk[0];
  for by := by0 to by1 - 1 do begin
    { an encoder that no longer fits stops here; the output is dropped }
    if s^.full then Exit(True);
    { the block row above moves to the top half of the window }
    if by > by0 then
      Move((cur^.img + SizeUInt(bw) * 64)^, cur^.img^, SizeUInt(bw) * 64);
    cur^.base := (by - 1) * 4;
    if par <> nil then PaintParent(s, pdata, by);
    for bx := 0 to bw - 1 do begin
      n := SizeUInt(by) * SizeUInt(bw) + SizeUInt(bx);
      b := RingAt(s, n);
      bl := nil;
      bt := nil;
      btl := nil;
      btr := nil;
      bll := nil;
      if bx <> 0 then bl := RingAt(s, n - 1);
      if by <> by0 then bt := RingAt(s, n - SizeUInt(bw));
      if (bx <> 0) and (by <> by0) then btl := RingAt(s, n - SizeUInt(bw) - 1);
      if (by <> by0) and (bx + 1 < bw) then btr := RingAt(s, n - SizeUInt(bw) + 1);
      if bx > 1 then bll := RingAt(s, n - 2);
      dat := data + n * 16;
      if s^.dec then FillChar(b^, SizeOf(TBlk), 0) else ParseBlk(dat, b);
      x := bx * 4;
      y := by * 4;
      pmr := 0;                                    { parent block: mode*4+rot+1 }
      if par <> nil then begin
        px := imin(bx * 2, LongInt(par^.bw) - 1);
        py := imin(by * 2, LongInt(par^.bh) - 1);
        pmr := LongWord(par^.mr[SizeInt(py - (2 * by - 1)) * par^.bw + px]) + 1;
      end;
      { the whole block equal to the left or the top one }
      same := nil;
      eqL := 0;
      eqT := 0;
      eqLT := 2;
      if (bl <> nil) and not s^.dec then eqL := Ord(CompareByte(bl^.raw[0], b^.raw[0], 16) = 0);
      if (bt <> nil) and not s^.dec then eqT := Ord(CompareByte(bt^.raw[0], b^.raw[0], 16) = 0);
      if (bl <> nil) and (bt <> nil) then eqLT := Ord(CompareByte(bl^.raw[0], bt^.raw[0], 16) = 0);
      if bl <> nil then h1 := bl^.rep else h1 := 3;
      if bt <> nil then h2 := bt^.rep else h2 := 3;
      st := h1 * 16 + h2;
      if bl <> nil then h1 := bl^.mode else h1 := 9;
      if bt <> nil then h2 := bt^.mode else h2 := 9;
      mm := h1 * 10 + h2;
      if bl <> nil then begin
        k[0] := Hsh(st, LongWord(eqLT));
        k[1] := Hsh(mm, LongWord(eqLT));
        k[2] := Hsh(st, pmr);
        if CodeField(s, LongWord(eqL), 1, 8, 3) <> 0 then same := bl;
      end;
      if (same = nil) and (bt <> nil) and (eqLT <> 1) then begin
        k[0] := Hsh(st, LongWord(eqLT));
        k[1] := Hsh(mm, LongWord(eqLT));
        k[2] := Hsh(st, pmr);
        if CodeField(s, LongWord(eqT), 1, 9, 3) <> 0 then same := bt;
      end;
      if same <> nil then begin
        b^ := same^;
        if same = bl then begin
          b^.rep := 1;
          CopyPixels(cur, x - 4, y, x, y);
        end else begin
          b^.rep := 2;
          CopyPixels(cur, x, y - 4, x, y);
        end;
        if s^.dec then PackBlk(dat, b);
        Continue;
      end;
      Surroundings(cur, par, x, y, by0 * 4, q);
      ao := Hsh(LongWord(q.act), LongWord(Ord(q.opa)));
      if bl <> nil then mL := bl^.mode else mL := 8;
      if bt <> nil then mT := bt^.mode else mT := 8;
      mLT := Hsh(mL, mT);
      if btr <> nil then h1 := btr^.mode else h1 := 8;
      if btl <> nil then h2 := btl^.mode else h2 := 8;
      k[0] := 0;
      k[1] := mL;
      k[2] := mT;
      k[3] := mLT;
      k[4] := Hsh(mLT, Hsh(h1, h2));
      k[5] := ao;
      k[6] := Hsh(ao, mLT);
      if bll <> nil then h1 := bll^.mode else h1 := 8;
      k[7] := Hsh(mL, h1);
      k[8] := pmr shr 2;
      k[9] := Hsh(pmr shr 2, ao);
      m := CodeField(s, b^.mode, 4, 0, 10);
      if m > 8 then begin
        s^.bad := True;
        Exit(False);
      end;
      b^.mode := Byte(m);
      if b^.mode = 8 then begin
        for i := 0 to 15 do begin
          k[0] := 0;
          k[1] := LongWord(i);
          if (bl <> nil) and (bl^.mode = 8) then k[2] := bl^.raw[i] else k[2] := 0;
          b^.raw[i] := Byte(CodeField(s, b^.raw[i], 8, 1, 3));
        end;
        for i := 0 to 3 do begin
          dp := Pix(cur, x, y + i);
          FillChar(dp^, 16, 0);
        end;
        if s^.dec then PackBlk(dat, b);
        Continue;
      end;
      o := MD[b^.mode];
      mo := b^.mode;
      if bl <> nil then pLeft := Hsh(bl^.mode, bl^.part) else pLeft := 8;
      if bt <> nil then pTop := Hsh(bt^.mode, bt^.part) else pTop := 8;
      if o.pbits <> 0 then begin
        k[0] := mo;
        k[1] := pLeft;
        k[2] := pTop;
        k[3] := Hsh(pLeft, pTop);
        k[4] := LongWord(q.act);
        b^.part := Byte(CodeField(s, b^.part, o.pbits, 2, 5));
      end;
      if o.rb <> 0 then begin
        if bl <> nil then rL := Hsh(bl^.mode, bl^.rot) else rL := 8;
        if bt <> nil then rT := Hsh(bt^.mode, bt^.rot) else rT := 8;
        k[0] := mo;
        k[1] := Hsh(mo, rL);
        k[2] := Hsh(mo, rT);
        k[3] := Hsh(mo, Hsh(rL, rT));
        k[4] := Hsh(mo, ao);
        k[5] := Hsh(mo, pmr);
        b^.rot := Byte(CodeField(s, b^.rot, 2, 3, 6));
      end;
      if o.isb <> 0 then begin
        if bl <> nil then h1 := Hsh(bl^.mode, bl^.isel) else h1 := 8;
        if bt <> nil then h2 := Hsh(bt^.mode, bt^.isel) else h2 := 8;
        k[0] := 0;
        k[1] := b^.rot;
        k[2] := h1;
        k[3] := h2;
        k[4] := Hsh(LongWord(q.act), b^.rot);
        b^.isel := Byte(CodeField(s, b^.isel, 1, 4, 5));
      end;
      CodeEndpoints(s, b, bl, bt, q, cur);
      if o.epb <> 0 then np := 2 * o.ns
      else if o.spb <> 0 then np := o.ns
      else np := 0;
      for e := 0 to np - 1 do begin
        if o.epb <> 0 then f0 := e else f0 := e * 2;
        for c := 0 to 3 do ex[c] := b^.ep[f0, c];
        me := Hsh(mo, LongWord(e));
        if e <> 0 then prev := b^.pb[e - 1] else prev := 2;
        if bl <> nil then opb := bl^.pb[e] else opb := 0;
        if bt <> nil then npb := bt^.pb[e] else npb := 0;
        k[0] := me;
        k[1] := Hsh(me, mL * 4 + opb);
        k[2] := Hsh(me, mT * 4 + npb);
        k[3] := Hsh(me, ex[3]);
        k[4] := Hsh(me, prev);
        k[5] := Hsh(Hsh(ex[0], ex[1]), Hsh(ex[2], ex[3]));
        k[6] := Hsh(me, ex[1]);
        k[7] := Hsh(me, Hsh(Hsh(opb, npb), prev));
        b^.pb[e] := Byte(CodeField(s, b^.pb[e], 1, 5 + LongWord(imin(e, 1)), 8));
      end;
      ExpandBlk(b);
      CodeIndices(s, b, bl, bt, q, cur, par);
      if s^.dec then begin
        PackBlk(dat, b);
        Move(dat^, b^.raw[0], 16);
      end;
    end;
  end;
  Result := True;
end;

{ ---- one texture ---- }

function LevelBlocks(dim: LongWord; l: LongInt): LongWord;
var d: LongWord;
begin
  d := dim shr l;
  if d = 0 then d := 1;
  Result := (d + 3) div 4;
end;

function TotalBlocks(width, height: LongWord; mips: Integer): QWord;
var l: Integer;
begin
  Result := 0;
  for l := 0 to mips - 1 do Result := Result + QWord(LevelBlocks(width, l)) * LevelBlocks(height, l);
end;

function TabLog(blocks: QWord): LongWord;
var t: LongWord;
begin
  t := 0;
  while (QWord(1) shl t) < blocks do Inc(t);
  Inc(t, TLOG_ADD);
  if t < 12 then t := 12;
  if t > TLOG_MAX then t := TLOG_MAX;
  Result := t;
end;

function Align8(n: QWord): QWord; inline;
begin
  Result := (n + 7) and not QWord(7);
end;

function PtamDataSize(width, height: LongWord; mips: Integer): QWord;
begin
  Result := TotalBlocks(width, height, mips) * 16;
end;

{ ---- the segments ---- }

type
  TSeg = record
    stripes: LongInt;      { stripes of the texture }
    h: LongInt;            { block rows of level 0 a stripe has }
    lo, hi: LongInt;       { the levels of the segment }
    stripe: LongInt;       { which stripe; -1: all the rows of its levels }
  end;

procedure SegOf(width, height: LongWord; mips: Integer; minBlocks: LongWord; seg: LongInt; out g: TSeg);
var bw, bh: LongWord; last: LongInt;
begin
  bw := LevelBlocks(width, 0);
  bh := LevelBlocks(height, 0);
  g.h := 8;
  while QWord(g.h) * bw < minBlocks do g.h := g.h * 2;
  g.stripes := LongInt((bh + LongWord(g.h) - 1) div LongWord(g.h));
  g.lo := 0;
  g.hi := mips - 1;
  g.stripe := -1;
  if g.stripes <= 1 then Exit;
  { the last level a stripe has a row of }
  last := 0;
  while ((g.h shr (last + 1)) > 0) and (last + 1 < mips) do Inc(last);
  if seg < g.stripes then begin
    g.stripe := seg;
    g.hi := last;
  end else
    g.lo := last + 1;
end;

{ block rows of level l in the segment }
procedure SegRows(const g: TSeg; height: LongWord; l: LongInt; out r0, r1: LongInt);
var bh, step: LongInt;
begin
  bh := LongInt(LevelBlocks(height, l));
  r0 := 0;
  r1 := bh;
  if g.stripe < 0 then Exit;
  step := g.h shr l;
  r0 := imin(g.stripe * step, bh);
  r1 := imin((g.stripe + 1) * step, bh);
end;

function StripesAt(width, height: LongWord; mips: Integer; minBlocks: LongWord): LongInt;
var g: TSeg;
begin
  SegOf(width, height, mips, minBlocks, 0, g);
  Result := imax(g.stripes, 1);
end;

function SegmentsAt(width, height: LongWord; mips: Integer; minBlocks: LongWord): LongInt;
var g: TSeg;
begin
  SegOf(width, height, mips, minBlocks, 0, g);
  if g.stripes <= 1 then Exit(1);
  Result := g.stripes;
  if g.hi < mips - 1 then Inc(Result);
end;

function PtamStripes(width, height: LongWord; mips: Integer): LongInt;
begin
  Result := StripesAt(width, height, mips, SEG_BLOCKS);
end;

function PtamSegments(width, height: LongWord; mips: Integer): LongInt;
begin
  Result := SegmentsAt(width, height, mips, SEG_BLOCKS);
end;

function PtamxStripes(width, height: LongWord; mips: Integer): LongInt;
begin
  Result := StripesAt(width, height, mips, BCX_SEG_BLOCKS);
end;

function PtamxSegments(width, height: LongWord; mips: Integer): LongInt;
begin
  Result := SegmentsAt(width, height, mips, BCX_SEG_BLOCKS);
end;

function PtamhStripes(width, height: LongWord; mips: Integer): LongInt;
begin
  Result := StripesAt(width, height, mips, BCH_SEG_BLOCKS);
end;

function PtamhSegments(width, height: LongWord; mips: Integer): LongInt;
begin
  Result := SegmentsAt(width, height, mips, BCH_SEG_BLOCKS);
end;

function SegBlocks(width, height: LongWord; mips: Integer; minBlocks: LongWord; seg: LongInt): QWord;
var g: TSeg; l, r0, r1: LongInt;
begin
  SegOf(width, height, mips, minBlocks, seg, g);
  Result := 0;
  for l := g.lo to g.hi do begin
    SegRows(g, height, l, r0, r1);
    Result := Result + QWord(r1 - r0) * LevelBlocks(width, l);
  end;
end;

function PtamSegBytes(width, height: LongWord; mips: Integer; seg: LongInt): QWord;
begin
  Result := SegBlocks(width, height, mips, SEG_BLOCKS, seg) * 16;
end;

{ the widths, in blocks, of the segment's two windows }
procedure SegWidths(width, height: LongWord; mips: Integer; minBlocks: LongWord; seg: LongInt; out bw, pbw: LongWord);
var g: TSeg;
begin
  SegOf(width, height, mips, minBlocks, seg, g);
  bw := LevelBlocks(width, g.lo);
  if g.lo > 0 then pbw := LevelBlocks(width, g.lo - 1) else pbw := bw;
end;

function PtamSegWorkspace(width, height: LongWord; mips: Integer; seg: LongInt): QWord;
var bw, pbw: LongWord;
begin
  SegWidths(width, height, mips, SEG_BLOCKS, seg, bw, pbw);
  Result := Align8(SizeOf(TState)) + Align8((QWord(cNC) shl TabLog(SegBlocks(width, height, mips, SEG_BLOCKS, seg))) * 4)
    + Align8((QWord(bw) + 2) * SizeOf(TBlk)) + Align8(QWord(bw) * 16 * CUR_ROWS)
    + Align8(QWord(pbw) * 16 * PAR_ROWS) + Align8(QWord(pbw) * (PAR_ROWS div 4));
end;

function InitState(width, height: LongWord; mips: Integer; seg: LongInt; ws: Pointer; kern: LongInt): PState;
var
  s: PState;
  m: PByte;
  bw, pbw: LongWord;
  a, b, c, d, i: LongInt;
begin
  FillChar(ws^, PtamSegWorkspace(width, height, mips, seg), 0);
  SegWidths(width, height, mips, SEG_BLOCKS, seg, bw, pbw);
  s := PState(ws);
  m := PByte(ws) + Align8(SizeOf(TState));
  s^.simd := kern >= PTAM_SSE2;
  s^.avx2 := kern >= PTAM_AVX2;
  s^.nu[cNN] := 77;
  s^.tlog := TabLog(SegBlocks(width, height, mips, SEG_BLOCKS, seg));
  s^.tab := PLongWord(m);
  m := m + Align8((QWord(cNC) shl s^.tlog) * 4);
  s^.ring := PBlk(m);
  s^.ringn := bw + 2;
  m := m + Align8(QWord(s^.ringn) * SizeOf(TBlk));
  s^.cur.img := m;
  m := m + Align8(QWord(bw) * 16 * CUR_ROWS);
  s^.par.img := m;
  m := m + Align8(QWord(pbw) * 16 * PAR_ROWS);
  s^.par.mr := m;
  for a := 0 to cNS - 1 do
    for i := 0 to cNWSET * cNI - 1 do s^.w[a, i] := 7864;
  for i := 0 to cNSF - 1 do
    for a := 0 to cNS - 1 do s^.fw[i, a] := 65536 div cNS;
  for a := 0 to 8 do
    for b := 0 to 3 do
      for c := 0 to 3 do
        for d := 0 to cNN - 1 do s^.esc[a, b, c, d] := 12 * 256;
  for a := 0 to 7 do
    for b := 0 to 79 do
      for c := 0 to cNP - 1 do s^.se[a, b, c] := 10 * 256;
  s^.x1 := 0;
  s^.x2 := LongWord($FFFFFFFF);
  Result := s;
end;

procedure Run(s: PState; width, height: LongWord; mips: Integer; seg: LongInt; data: PByte);
var g: TSeg; l, r0, r1: LongInt; at, prev: SizeUInt; pdata: PByte;
begin
  SegOf(width, height, mips, SEG_BLOCKS, seg, g);
  at := 0;
  prev := 0;
  for l := 0 to g.hi do begin
    if l >= g.lo then begin
      SegRows(g, height, l, r0, r1);
      s^.cur.bw := LevelBlocks(width, l);
      s^.cur.bh := LevelBlocks(height, l);
      pdata := nil;
      if l > 0 then begin
        s^.par.bw := LevelBlocks(width, l - 1);
        s^.par.bh := LevelBlocks(height, l - 1);
        pdata := data + prev;
      end;
      if r1 > r0 then
        if not CodeLevel(s, data + at, pdata, r0, r1) then Exit;
      if s^.full then Exit;
    end;
    prev := at;
    at := at + SizeUInt(LevelBlocks(width, l)) * LevelBlocks(height, l) * 16;
  end;
end;

function PtamEncodeSeg(width, height: LongWord; mips: Integer; seg: LongInt; src, dst: PByte; cap: SizeUInt;
  out len: SizeUInt; ws: Pointer; kern: LongInt): Integer;
var s: PState; i: Integer;
begin
  len := 0;
  s := InitState(width, height, mips, seg, ws, kern);
  s^.dst := dst;
  s^.cap := cap;
  Run(s, width, height, mips, seg, src);      { the encoder only reads the data }
  for i := 0 to 3 do begin
    AcPut(s, s^.x1 shr 24);
    s^.x1 := LongWord(s^.x1 shl 8);
  end;
  if s^.bad then Exit(PTAM_INTERNAL);
  if s^.full then Exit(PTAM_NOT_SMALLER);
  len := s^.dpos;
  Result := PTAM_OK;
end;

function PtamDecodeSeg(width, height: LongWord; mips: Integer; seg: LongInt; src: PByte; srcLen: SizeUInt;
  dst: PByte; ws: Pointer; kern: LongInt): Integer;
var s: PState; i: Integer;
begin
  s := InitState(width, height, mips, seg, ws, kern);
  s^.dec := True;
  s^.src := src;
  s^.slen := srcLen;
  for i := 0 to 3 do s^.x := LongWord(s^.x shl 8) or AcGet(s);
  Run(s, width, height, mips, seg, dst);
  if s^.bad or s^.full then Result := PTAM_DATA else Result := PTAM_OK;
end;

{$I ptambcx.inc}
{$I ptambch.inc}
{$I ptametc.inc}

function PtameStripes(width, height: LongWord; mips: Integer): LongInt;
begin
  Result := StripesAt(width, height, mips, ETC_SEG_BLOCKS);
end;

function PtameSegments(width, height: LongWord; mips: Integer): LongInt;
begin
  Result := SegmentsAt(width, height, mips, ETC_SEG_BLOCKS);
end;

initialization
  InitRates;
  InitBch;
end.
