{ pta1's sibling for BC6H ("bch1"), included in ptamodel so that it shares
  the segments and the small helpers. doc/CODEC.md describes it; this file is
  the normative text. It has a coder, counters and mixers of its own (as the
  C model it was written in). The format says whether the texture is signed
  (BC6HS): that only changes the predictions, never the bits that come back.
  Any change of a context, a predictor, an update or their order is a
  different codec.

  Decoded values are kept as "codes": the 16-bit half float the block
  decoder gives, negative values as minus the magnitude. }

const
  HC = 16;                 { hashed contexts per modelled bit }
  HD = 6;                  { direct inputs }
  HN = HC + 1 + HD;        { mixer inputs }
  HP = 24;                 { padded with a zero input, for the kernels }
  H_TLOG_MAX = 18;         { log2 of the slots per context }
  H_LIMIT = 60;            { counter confidence limit }
  { mode ids 0..13 = modes 1..14, 14..17 = the reserved values }
  H_MVAL: array[0..17] of Byte = (0, 1, 2, 6, 10, 14, 18, 22, 26, 30, 3, 7, 11, 15, 19, 23, 27, 31);
  H_EPB: array[0..13] of Byte = (10, 7, 11, 11, 11, 9, 8, 8, 8, 6, 10, 11, 12, 16);
  H_DB: array[0..13, 0..2] of Byte = ((5, 5, 5), (6, 6, 6), (5, 4, 4), (4, 5, 4), (4, 4, 5), (5, 5, 5),
    (6, 5, 5), (5, 6, 5), (5, 5, 6), (6, 6, 6), (10, 10, 10), (9, 9, 9), (8, 8, 8), (4, 4, 4));
  { the header fields after the mode bits, lowest bit first: channel, then
    endpoint w, x, y or z, then the bit or bit range of the field }
  H_LAYOUT: array[0..13] of string = (
    'gy4 by4 bz4 rw0:9 gw0:9 bw0:9 rx0:4 gz4 gy0:3 gx0:4 bz0 gz0:3 bx0:4 bz1 by0:3 ry0:4 bz2 rz0:4 bz3',
    'gy5 gz4 gz5 rw0:6 bz0 bz1 by4 gw0:6 by5 bz2 gy4 bw0:6 bz3 bz5 bz4 rx0:5 gy0:3 gx0:5 gz0:3 bx0:5 by0:3 ry0:5 rz0:5',
    'rw0:9 gw0:9 bw0:9 rx0:4 rw10 gy0:3 gx0:3 gw10 bz0 gz0:3 bx0:3 bw10 bz1 by0:3 ry0:4 bz2 rz0:4 bz3',
    'rw0:9 gw0:9 bw0:9 rx0:3 rw10 gz4 gy0:3 gx0:4 gw10 gz0:3 bx0:3 bw10 bz1 by0:3 ry0:3 bz0 bz2 rz0:3 gy4 bz3',
    'rw0:9 gw0:9 bw0:9 rx0:3 rw10 by4 gy0:3 gx0:3 gw10 bz0 gz0:3 bx0:4 bw10 by0:3 ry0:3 bz1 bz2 rz0:3 bz4 bz3',
    'rw0:8 by4 gw0:8 gy4 bw0:8 bz4 rx0:4 gz4 gy0:3 gx0:4 bz0 gz0:3 bx0:4 bz1 by0:3 ry0:4 bz2 rz0:4 bz3',
    'rw0:7 gz4 by4 gw0:7 bz2 gy4 bw0:7 bz3 bz4 rx0:5 gy0:3 gx0:4 bz0 gz0:3 bx0:4 bz1 by0:3 ry0:5 rz0:5',
    'rw0:7 bz0 by4 gw0:7 gy5 gy4 bw0:7 gz5 bz4 rx0:4 gz4 gy0:3 gx0:5 gz0:3 bx0:4 bz1 by0:3 ry0:4 bz2 rz0:4 bz3',
    'rw0:7 bz1 by4 gw0:7 by5 gy4 bw0:7 bz5 bz4 rx0:4 gz4 gy0:3 gx0:4 bz0 gz0:3 bx0:5 by0:3 ry0:4 bz2 rz0:4 bz3',
    'rw0:5 gz4 bz0 bz1 by4 gw0:5 gy5 by5 bz2 gy4 bw0:5 gz5 bz3 bz5 bz4 rx0:5 gy0:3 gx0:5 gz0:3 bx0:5 by0:3 ry0:5 rz0:5',
    'rw0:9 gw0:9 bw0:9 rx0:9 gx0:9 bx0:9',
    'rw0:9 gw0:9 bw0:9 rx0:8 rw10 gx0:8 gw10 bx0:8 bw10',
    'rw0:9 gw0:9 bw0:9 rx0:7 rw11:10 gx0:7 gw11:10 bx0:7 bw11:10',
    'rw0:9 gw0:9 bw0:9 rx0:3 rw15:10 gx0:3 gw15:10 bx0:3 bw15:10');
  { two-region shapes: bit p set = pixel p in region 1; and its anchor }
  H_PART: array[0..31] of Word = ($CCCC, $8888, $EEEE, $ECC8, $C880, $FEEC, $FEC8, $EC80, $C800, $FFEC, $FE80,
    $E800, $FFE8, $FF00, $FFF0, $F000, $F710, $008E, $7100, $08CE, $008C, $7310, $3100, $8CCE, $088C, $3110,
    $6666, $366C, $17E8, $0FF0, $718E, $399C);
  H_ANCHOR: array[0..31] of Byte = (15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 2, 8,
    2, 2, 8, 8, 15, 2, 8, 2, 2, 8, 8, 2, 2);
  H_W3: array[0..7] of LongInt = (0, 9, 18, 27, 37, 46, 55, 64);
  H_W4: array[0..15] of LongInt = (0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64);
  H_SQ: array[0..32] of LongInt = (1, 2, 3, 6, 10, 16, 27, 45, 73, 120, 194, 310, 488, 747, 1101, 1546, 2047,
    2549, 2994, 3348, 3607, 3785, 3901, 3975, 4022, 4050, 4068, 4079, 4085, 4089, 4092, 4093, 4094);

var
  { filled once at start, read only afterwards }
  H_LN: array[0..13] of LongInt;
  H_LF, H_LB: array[0..13, 0..79] of Byte;   { field index, its bit }
  H_STR: array[0..4095] of SmallInt;         { stretch, the inverse of HSquash }
  H_RATE: array[0..63] of LongInt;
  H_CONF: array[0..63] of LongInt;          { counter count -> confidence, Q8 }

type
  { a block taken apart: f[endpoint * 3 + channel] as stored }
  THBlk = record
    mode, part: LongInt;
    f: array[0..11] of LongInt;
    idx: array[0..15] of LongInt;
    raw: array[0..15] of Byte;
  end;

  { what a coded block leaves for its neighbours }
  THInfo = record
    mode, part: Byte;
    same: Byte;                        { 0 coded, 1 the left block, 2 the top one }
    e0, e1: array[0..2] of SmallInt;   { region 0's endpoints, codes }
    res: array[0..11] of SmallInt;     { the coded endpoint residuals }
  end;
  PHInfo = ^THInfo;

  THPix = array[0..2] of SmallInt;
  PHPix = ^THPix;
  THThree = array[0..2] of LongInt;
  THPal = array[0..1, 0..15] of THThree;

  THState = record
    x1, x2, x: LongWord;
    src: PByte;
    slen, spos: SizeUInt;
    dst: PByte;
    cap, dpos: SizeUInt;
    dec, full, sgn, avx2: Boolean;
    tab: PLongWord;
    tlog: LongWord;
    w1, w2: array[0..4095, 0..HP - 1] of LongInt;
    w3: array[0..1023, 0..HP - 1] of LongInt;
    wf: array[0..1023, 0..3] of LongInt;
    apm: array[0..65535, 0..32] of Word;
    h: array[0..HC - 1] of LongWord;
    nh, ndir: LongInt;
    sel1, sel2, sel3, self: LongWord;
    dir: array[0..HD - 1] of LongInt;
    { for the index tree }
    dirn, nbits: LongInt;
    tt: array[0..5] of THThree;
    pl: ^THPal;
    plsub: LongInt;
    ring: PHInfo;              { the level's last blocks }
    ringn: SizeUInt;
    pinfo: PHInfo;             { the parent's block row above the one coded }
    cur, par: PHPix;           { pixel windows: two block rows each }
    bw, pbw, pbh: LongInt;     { in blocks }
    lw, lh, pw, ph: LongInt;   { in pixels: this level's and the parent's }
    top: LongInt;              { the segment's first block row of the level }
  end;
  PHState = ^THState;

{ ---- the block format ---- }

procedure InitBch;
var m, n, c, e, lo, hi, b, i, x, v, pi, d, w: LongInt; s: string;

  function Num: LongInt;
  begin
    Result := 0;
    while (i <= Length(s)) and (s[i] in ['0'..'9']) do begin
      Result := Result * 10 + Ord(s[i]) - Ord('0');
      Inc(i);
    end;
  end;

begin
  for m := 0 to 13 do begin
    s := H_LAYOUT[m];
    n := 0;
    i := 1;
    while i <= Length(s) do begin
      if s[i] = ' ' then begin Inc(i); Continue; end;
      case s[i] of 'r': c := 0; 'g': c := 1; else c := 2; end;
      e := Ord(s[i + 1]) - Ord('w');
      Inc(i, 2);
      lo := Num;
      hi := lo;
      if (i <= Length(s)) and (s[i] = ':') then begin Inc(i); hi := Num; end;
      b := lo;
      repeat
        H_LF[m, n] := e * 3 + c;
        H_LB[m, n] := b;
        Inc(n);
        if b = hi then Break;
        if hi > lo then Inc(b) else Dec(b);
      until False;
    end;
    H_LN[m] := n;
  end;
  pi := 0;
  for x := -2047 to 2047 do begin
    w := x and 127;
    d := SarLongint(x, 7) + 16;
    v := (H_SQ[d] * (128 - w) + H_SQ[d + 1] * w + 64) shr 7;
    for i := pi to v do H_STR[i] := x;
    pi := v + 1;
  end;
  for i := pi to 4095 do H_STR[i] := 2047;
  for i := 0 to 63 do begin
    H_RATE[i] := 655360 div (10 * i + 13);
    H_CONF[i] := (i * 512) div (2 * i + 3);
  end;
end;

function HSquash(d: LongInt): LongInt; inline;
var w, i: LongInt;
begin
  if d > 2047 then Exit(4095);
  if d < -2047 then Exit(1);
  w := d and 127;
  i := SarLongint(d, 7) + 16;
  Result := (H_SQ[i] * (128 - w) + H_SQ[i + 1] * w + 64) shr 7;
end;

function HGetBit(p: PByte; i: LongInt): LongInt; inline;
begin
  Result := (p[i shr 3] shr (i and 7)) and 1;
end;

procedure HPutBit(p: PByte; i, v: LongInt); inline;
begin
  p[i shr 3] := p[i shr 3] or Byte(v shl (i and 7));
end;

{ any 16 bytes <-> fields: HPack(HUnpack(x)) = x }
procedure HUnpack(src: PByte; out b: THBlk);
var v, m, pos, i, p, n, ib: LongInt;
begin
  FillChar(b, SizeOf(b), 0);
  Move(src^, b.raw[0], 16);
  v := src[0] and 31;
  if v and 3 < 2 then m := v and 3
  else begin
    m := 2;
    while (m < 18) and (H_MVAL[m] <> v) do Inc(m);
  end;
  b.mode := m;
  if m >= 14 then Exit;
  if m < 2 then pos := 2 else pos := 5;
  for i := 0 to H_LN[m] - 1 do begin
    b.f[H_LF[m, i]] := b.f[H_LF[m, i]] or (HGetBit(src, pos) shl H_LB[m, i]);
    Inc(pos);
  end;
  ib := 4;
  if m < 10 then begin
    for i := 0 to 4 do begin
      b.part := b.part or (HGetBit(src, pos) shl i);
      Inc(pos);
    end;
    ib := 3;
  end;
  for p := 0 to 15 do begin
    n := ib;
    if (p = 0) or ((m < 10) and (p = H_ANCHOR[b.part])) then Dec(n);
    for i := 0 to n - 1 do begin
      b.idx[p] := b.idx[p] or (HGetBit(src, pos) shl i);
      Inc(pos);
    end;
  end;
end;

procedure HPack(const b: THBlk; dst: PByte);
var m, pos, i, p, n, ib, k: LongInt;
begin
  m := b.mode;
  if m >= 14 then begin
    Move(b.raw[0], dst^, 16);
    Exit;
  end;
  FillChar(dst^, 16, 0);
  pos := 0;
  if m < 2 then k := 2 else k := 5;
  for i := 0 to k - 1 do begin
    HPutBit(dst, pos, (H_MVAL[m] shr i) and 1);
    Inc(pos);
  end;
  for i := 0 to H_LN[m] - 1 do begin
    HPutBit(dst, pos, (b.f[H_LF[m, i]] shr H_LB[m, i]) and 1);
    Inc(pos);
  end;
  ib := 4;
  if m < 10 then begin
    for i := 0 to 4 do begin
      HPutBit(dst, pos, (b.part shr i) and 1);
      Inc(pos);
    end;
    ib := 3;
  end;
  for p := 0 to 15 do begin
    n := ib;
    if (p = 0) or ((m < 10) and (p = H_ANCHOR[b.part])) then Dec(n);
    for i := 0 to n - 1 do begin
      HPutBit(dst, pos, (b.idx[p] shr i) and 1);
      Inc(pos);
    end;
  end;
end;

procedure PtamhRepack(src, dst: PByte);
var b: THBlk;
begin
  HUnpack(src, b);
  HPack(b, dst);
end;

{ the low n bits of v as a two's complement number }
function HSext(v, n: LongInt): LongInt; inline;
begin
  if v and (1 shl (n - 1)) <> 0 then Result := v - (1 shl n) else Result := v;
end;

function HUnq(v, bits: LongInt; sgn: Boolean): LongInt;
var neg: Boolean;
begin
  if not sgn then begin
    if bits >= 15 then Exit(v);
    if v = 0 then Exit(0);
    if v = (1 shl bits) - 1 then Exit($FFFF);
    Exit(((v shl 16) + $8000) shr bits);
  end;
  if bits >= 16 then Exit(v);
  neg := v < 0;
  if neg then v := -v;
  if v = 0 then Result := 0
  else if v >= (1 shl (bits - 1)) - 1 then Result := $7FFF
  else Result := ((v shl 15) + $4000) shr (bits - 1);
  if neg then Result := -Result;
end;

function HFinish(u: LongInt; sgn: Boolean): LongInt; inline;
begin
  if not sgn then Result := (u * 31) shr 6
  else if u < 0 then Result := -(((-u) * 31) shr 5)
  else Result := (u * 31) shr 5;
end;

{ quantized endpoints, signed ones as negative numbers. A delta is added to
  the first endpoint, cut to the endpoint's bits and, in a signed texture,
  sign extended again (Microsoft's BC6H format document). }
procedure HEndpoints(const b: THBlk; sgn: Boolean; var q: array of THThree);
var m, epb, ne, c, e, w, v: LongInt;
begin
  m := b.mode;
  epb := H_EPB[m];
  if m < 10 then ne := 4 else ne := 2;
  for c := 0 to 2 do begin
    w := b.f[c];
    if sgn then q[0][c] := HSext(w, epb) else q[0][c] := w;
    for e := 1 to ne - 1 do begin
      v := b.f[e * 3 + c];
      if (m <> 9) and (m <> 10) then v := (w + HSext(v, H_DB[m, c])) and ((1 shl epb) - 1);
      if sgn then q[e][c] := HSext(v, epb) else q[e][c] := v;
    end;
  end;
end;

procedure HPalette(const b: THBlk; sgn: Boolean; const q: array of THThree; var pal: THPal);
var u: array[0..3] of THThree; e, c, s, i, n, ns, w, epb: LongInt;
begin
  epb := H_EPB[b.mode];
  if b.mode < 10 then begin ns := 2; n := 8; end else begin ns := 1; n := 16; end;
  for e := 0 to ns * 2 - 1 do
    for c := 0 to 2 do u[e][c] := HUnq(q[e][c], epb, sgn);
  for s := 0 to ns - 1 do
    for i := 0 to n - 1 do begin
      if ns = 2 then w := H_W3[i] else w := H_W4[i];
      for c := 0 to 2 do
        pal[s, i][c] := HFinish(SarLongint(u[2 * s][c] * (64 - w) + u[2 * s + 1][c] * w + 32, 6), sgn);
    end;
end;

{ code -> quantized endpoint of epb bits }
function HCode2Q(c, epb: LongInt; sgn: Boolean): LongInt;
var u, m, q: LongInt;
begin
  if not sgn then begin
    c := iclamp(c, 0, 31743);
    u := (c * 64 + 30) div 31;
    if u > 65535 then u := 65535;
    if epb >= 16 then Exit(u);
    Exit(u shr (16 - epb));
  end;
  m := c;
  if m < 0 then m := -m;
  if m > 31743 then m := 31743;
  u := (m * 32 + 30) div 31;
  if u > 32767 then u := 32767;
  if epb >= 16 then q := u else q := u shr (16 - epb);
  if c < 0 then Result := -q else Result := q;
end;

function HQ2Code(q, epb: LongInt; sgn: Boolean): LongInt; inline;
begin
  Result := HFinish(HUnq(q, epb, sgn), sgn);
end;

function HMed(a, b, c: LongInt): LongInt; inline;
var mx, mn: LongInt;
begin
  if a > b then begin mx := a; mn := b; end else begin mx := b; mn := a; end;
  if c >= mx then Result := mn
  else if c <= mn then Result := mx
  else Result := a + b - c;
end;

{ ---- coder and model ---- }

function HMix(a, b: LongWord): LongWord; inline;
begin
  a := LongWord((a xor b) * LongWord($9E3779B1));
  Result := a xor (a shr 15);
end;

function H3(a, b, c: LongInt): LongInt; inline;
begin
  Result := LongInt(HMix(HMix(HMix($1234567, LongWord(a)), LongWord(b)), LongWord(c)));
end;

procedure HCtx(s: PHState; v: LongInt); inline;
begin
  s^.h[s^.nh] := HMix(LongWord(v), LongWord(s^.nh * 77 + 1));
  Inc(s^.nh);
end;

{ ---- the mixers' kernels: AVX2 or plain, the same results ---- }

{$ifdef PTA_SSE2}
{ the dot product of HP weights and inputs, in 64 bits }
function HDotAvx2(w, st: PLongInt): Int64; assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
{$endif}
  vpxor xmm0, xmm0, xmm0
  xor eax, eax
@loop:
  vmovdqu ymm1, [rdi + rax]
  vmovdqu ymm2, [rsi + rax]
  vpmuldq ymm3, ymm1, ymm2
  vpaddq ymm0, ymm0, ymm3
  vpsrlq ymm1, ymm1, 32
  vpsrlq ymm2, ymm2, 32
  vpmuldq ymm1, ymm1, ymm2
  vpaddq ymm0, ymm0, ymm1
  add eax, 32
  cmp eax, 96
  jl @loop
  vextracti128 xmm1, ymm0, 1
  vpaddq xmm0, xmm0, xmm1
  vpshufd xmm1, xmm0, $4E
  vpaddq xmm0, xmm0, xmm1
  vmovq rax, xmm0
  vzeroupper
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;

{ w := w + (st * e) >> 13, within +-2^20 }
procedure HUpdateAvx2(w, st: PLongInt; e: LongInt); assembler; nostackframe;
asm
{$ifdef WINDOWS}
  push rdi
  push rsi
  mov rdi, rcx
  mov rsi, rdx
  mov rdx, r8
{$endif}
  vmovd xmm5, edx
  vpbroadcastd ymm5, xmm5
  vpcmpeqd ymm4, ymm4, ymm4
  vpsrld ymm4, ymm4, 31
  vpslld ymm4, ymm4, 20
  vpxor xmm3, xmm3, xmm3
  vpsubd ymm3, ymm3, ymm4
  xor eax, eax
@loop:
  vpmulld ymm1, ymm5, [rsi + rax]
  vpsrad ymm1, ymm1, 13
  vpaddd ymm1, ymm1, [rdi + rax]
  vpminsd ymm1, ymm1, ymm4
  vpmaxsd ymm1, ymm1, ymm3
  vmovdqu [rdi + rax], ymm1
  add eax, 32
  cmp eax, 96
  jl @loop
  vzeroupper
{$ifdef WINDOWS}
  pop rsi
  pop rdi
{$endif}
end;
{$endif}

function HDot(s: PHState; w, st: PLongInt): Int64; inline;
var i: LongInt;
begin
  {$ifdef PTA_SSE2}
  if s^.avx2 then Exit(HDotAvx2(w, st));
  {$endif}
  Result := 0;
  for i := 0 to HN - 1 do Result := Result + Int64(w[i]) * st[i];
end;

procedure HUpdate(s: PHState; w, st: PLongInt; e: LongInt);
var i: LongInt;
begin
  {$ifdef PTA_SSE2}
  if s^.avx2 then begin
    HUpdateAvx2(w, st, e);
    Exit;
  end;
  {$endif}
  for i := 0 to HN - 1 do
    w[i] := iclamp(w[i] + SarLongint(st[i] * e, 13), -(1 shl 20), 1 shl 20);
end;

{ one bit with the contexts h[0..nh-1], the direct inputs and the weight sets
  chosen by sel1, sel2, sel3 and self; node tells the bits of a field apart }
function HBit(s: PHState; bit: LongInt; node: LongWord): LongInt;
var
  slot: array[0..HC - 1] of PLongWord;
  st, d, pr: array[0..HP - 1] of LongInt;
  w: array[0..2] of PLongInt;
  f: PLongInt;
  apm: PWord;
  a: Int64;
  i, k, n, p, c, v, z, zz, j, wt, pa, err, t: LongInt;
  h, slotv, p16, ai, x1, x2, mid, nm: LongWord;
begin
  n := s^.nh;
  nm := LongWord(node * $2F0F) + 5;
  for i := 0 to n - 1 do begin
    h := HMix(s^.h[i], nm);
    slot[i] := s^.tab + (LongWord(i) shl s^.tlog) + (h shr (32 - s^.tlog));
    Prefetch(slot[i]^);
  end;
  for i := 0 to n - 1 do begin
    slotv := slot[i]^;
    p := LongInt((slotv shr 16) xor $8000);
    c := slotv and 63;
    st[i] := SarLongint(LongInt(H_STR[p shr 4]) * H_CONF[c], 8);
  end;
  for i := n to HC - 1 do st[i] := 0;
  st[HC] := 256;
  st[HN] := 0;
  for i := 0 to HD - 1 do
    if i < s^.ndir then st[HC + 1 + i] := s^.dir[i] else st[HC + 1 + i] := 0;
  w[0] := @s^.w1[s^.sel1 and 4095, 0];
  w[1] := @s^.w2[s^.sel2 and 4095, 0];
  w[2] := @s^.w3[s^.sel3 and 1023, 0];
  for k := 0 to 2 do begin
    a := HDot(s, w[k], @st[0]);
    v := iclamp(LongInt(SarInt64(a, 16)), -2047, 2047);
    d[k] := v;
    pr[k] := HSquash(v);
  end;
  f := @s^.wf[s^.self and 1023, 0];
  a := Int64(f[0]) * d[0] + Int64(f[1]) * d[1] + Int64(f[2]) * d[2] + Int64(f[3]) * 256;
  z := iclamp(LongInt(SarInt64(a, 16)), -2047, 2047);
  p := HSquash(z);
  { one APM on the first context }
  ai := HMix(s^.h[0], node) shr 16;
  apm := @s^.apm[ai, 0];
  zz := z + 2048;
  j := zz shr 7;
  wt := zz and 127;
  if j > 31 then begin j := 31; wt := 127; end;
  pa := (LongInt(apm[j]) * (128 - wt) + LongInt(apm[j + 1]) * wt) shr 7;
  p16 := LongWord(p * 32 + pa * 2) shr 2;
  if p16 < 24 then p16 := 24;
  if p16 > 65512 then p16 := 65512;
  { the arithmetic coder }
  x1 := s^.x1;
  x2 := s^.x2;
  mid := x1 + LongWord((QWord(LongWord(x2 - x1)) * p16) shr 16);
  if s^.dec then bit := Ord(s^.x <= mid);
  if bit <> 0 then x2 := mid else x1 := mid + 1;
  while ((x1 xor x2) and LongWord($FF000000)) = 0 do begin
    if s^.dec then begin
      s^.x := LongWord(s^.x shl 8);
      if s^.spos < s^.slen then begin
        s^.x := s^.x or s^.src[s^.spos];
        Inc(s^.spos);
      end else
        s^.full := True;
    end else if s^.dpos < s^.cap then begin
      s^.dst[s^.dpos] := Byte(x2 shr 24);
      Inc(s^.dpos);
    end else
      s^.full := True;
    x1 := LongWord(x1 shl 8);
    x2 := LongWord(x2 shl 8) or 255;
  end;
  s^.x1 := x1;
  s^.x2 := x2;
  { adapt }
  t := bit * 65535;
  if wt < 64 then k := j else k := j + 1;
  apm[k] := Word(LongInt(apm[k]) + SarLongint(t - LongInt(apm[k]), 6));
  for k := 0 to 2 do begin
    err := (bit shl 12) - pr[k];
    HUpdate(s, w[k], @st[0], err * 3);
  end;
  err := (bit shl 12) - p;
  d[3] := 256;
  for i := 0 to 3 do
    f[i] := iclamp(f[i] + LongInt(SarInt64(Int64(d[i]) * err, 12)), -(1 shl 19), 1 shl 19);
  for i := 0 to n - 1 do begin
    slotv := slot[i]^;
    p := LongInt((slotv shr 16) xor $8000);
    c := slotv and 63;
    p := iclamp(p + LongInt(SarInt64(Int64(t - p) * H_RATE[c], 16)), 32, 65503);
    if c < H_LIMIT then Inc(c);
    slot[i]^ := (LongWord(p xor $8000) shl 16) or LongWord(c);
  end;
  Result := bit;
end;

function HTree(s: PHState; v, nbits: LongInt): LongInt;
var i, node: LongInt;
begin
  node := 1;
  for i := nbits - 1 downto 0 do
    node := node * 2 + HBit(s, (v shr i) and 1, node);
  Result := node - (1 shl nbits);
end;

{ an index, as a binary tree with direct inputs: how much closer the best
  entry of each half is to four of the pixel predictors }
function HIndex(s: PHState; v, nbits: LongInt): LongInt;
const J4: array[0..3] of LongInt = (0, 1, 4, 5);
var dist: array[0..3, 0..15] of LongInt;
    i, j, k, node, lo, half, a, b, bit: LongInt;
begin
  for j := 0 to 3 do
    for i := 0 to (1 shl nbits) - 1 do
      dist[j, i] := Abs(s^.pl^[s^.plsub, i][0] - s^.tt[J4[j]][0]) + Abs(s^.pl^[s^.plsub, i][1] - s^.tt[J4[j]][1])
        + Abs(s^.pl^[s^.plsub, i][2] - s^.tt[J4[j]][2]);
  node := 1;
  lo := 0;
  for i := nbits - 1 downto 0 do begin
    half := 1 shl i;
    for j := 0 to 3 do begin
      a := 1 shl 30;
      b := 1 shl 30;
      for k := 0 to half - 1 do begin
        a := imin(a, dist[j, lo + k]);
        b := imin(b, dist[j, lo + half + k]);
      end;
      s^.dir[j] := iclamp((a - b) * 300 div s^.dirn, -1024, 1024);
    end;
    s^.ndir := 4;
    bit := HBit(s, (v shr i) and 1, node);
    node := node * 2 + bit;
    if bit <> 0 then lo := lo + half;
  end;
  s^.ndir := 0;
  Result := node - (1 shl nbits);
end;

{ a residual in [-2^(n-1), 2^(n-1)): zero, sign, exponent (unary), mantissa }
function HResidual(s: PHState; r, n: LongInt): LongInt;
var neg, m, k, e, v, i, top: LongInt; node: LongWord;
begin
  if HBit(s, Ord(r = 0), 1) <> 0 then Exit(0);
  neg := HBit(s, Ord(r < 0), 2);
  m := Abs(r);
  k := 0;
  if not s^.dec then k := ilog(m) - 1;
  e := 0;
  while e < n - 1 do begin
    if HBit(s, Ord(e < k), LongWord((3 + e) or (neg shl 8))) = 0 then Break;
    Inc(e);
  end;
  k := e;
  v := 1;
  for i := k - 1 downto 0 do begin
    top := k - 1 - i;
    if top < 2 then node := 1000 + k * 64 + v else node := 2000 + k * 64 + i * 2;
    v := (v shl 1) or HBit(s, (m shr i) and 1, node);
  end;
  if neg <> 0 then Result := -v else Result := v;
end;

{ ---- one block ---- }

function HCur(s: PHState; x, y, by: LongInt): PHPix; inline;
begin
  Result := s^.cur + SizeInt(y - (by - 1) * 4) * (s^.bw * 4) + x;
end;

{ the block's pixels guessed before it is decoded. 2: the parent level's 2x2
  means; 1: from the row above and the column to the left; 0: nothing }
function HPredict(s: PHState; hm: Boolean; bx, by: LongInt; var pb: array of THThree; out dis: LongInt): LongInt;
var i, c, k, x, y, a, b, sum, px, py: LongInt; haveL, haveT: Boolean; lf, tp: array[0..3] of LongInt;
    w: SizeInt;
begin
  x := bx * 4;
  y := by * 4;
  dis := 0;
  haveL := bx > 0;
  haveT := by > s^.top;
  if haveL and haveT then begin
    a := 0;
    b := 0;
    for i := 0 to 3 do begin
      a := a + HCur(s, x - 1, y + i, by)^[1];
      b := b + HCur(s, x + i, y - 1, by)^[1];
    end;
    dis := Abs(a - b) div 4;
  end;
  if hm then begin
    w := SizeInt(s^.pbw) * 4;
    for i := 0 to 15 do
      for c := 0 to 2 do begin
        sum := 0;
        for k := 0 to 3 do begin
          px := iclamp(2 * (x + (i and 3)) + (k and 1), 0, s^.pw - 1);
          py := iclamp(2 * (y + (i shr 2)) + (k shr 1), 0, s^.ph - 1);
          sum := sum + (s^.par + SizeInt(py - by * 8) * w + px)^[c];
        end;
        pb[i][c] := SarLongint(sum + 2, 2);
      end;
    Exit(2);
  end;
  if not haveL and not haveT then begin
    for i := 0 to 15 do
      for c := 0 to 2 do pb[i][c] := 0;
    Exit(0);
  end;
  for c := 0 to 2 do begin
    for i := 0 to 3 do begin
      if haveL then lf[i] := HCur(s, x - 1, y + i, by)^[c] else lf[i] := 0;
      if haveT then tp[i] := HCur(s, x + i, y - 1, by)^[c] else tp[i] := 0;
    end;
    if not haveL then
      for i := 0 to 3 do lf[i] := tp[0];
    if not haveT then
      for i := 0 to 3 do tp[i] := lf[0];
    for i := 0 to 15 do pb[i][c] := SarLongint(lf[i shr 2] + tp[i and 3], 1);
  end;
  Result := 1;
end;

procedure HBlock(s: PHState; hm: Boolean; bx, by: LongInt; data: PByte);
const ORD_C: array[0..2] of LongInt = (1, 0, 2);     { green first }
var
  bi, nl, nt, np, o: PHInfo;
  cn: array[0..2] of PHInfo;
  b: THBlk;
  pb: array[0..15] of THThree;
  q, act, E: array[0..3] of THThree;
  sp, mean: THThree;
  pal: THPal;
  T: array[0..5] of THThree;
  kk: array[0..5] of LongInt;
  k3: array[0..2] of LongInt;
  Lp, Up, UL, UR, px: PHPix;
  zero: THPix;
  n: SizeUInt;
  other: PByte;
  lm, tm, pm, dis, same, src, m, part, i, c, k, j, p, two_, epb, ne, ns, ee, oi, ss, anchor, cnt, lo, hi, half, h,
  pred, pf, w, v, r, fi, sc, dc, prevG, lr, tr, sameMode, cls, dv, dif, cv, ib, ni, su, x, y, best, bd, dd,
  dist0, range, step, activ, off, il, iu, iul, ax, num, nbits, noise, ab: LongInt;
  isDelta, two, anch, low, hl, ht, hur: Boolean;
begin
  n := SizeUInt(by) * SizeUInt(s^.bw) + SizeUInt(bx);
  bi := s^.ring + n mod s^.ringn;
  nl := nil;
  nt := nil;
  np := nil;
  if bx > 0 then nl := s^.ring + (n - 1) mod s^.ringn;
  if by > s^.top then nt := s^.ring + (n - SizeUInt(s^.bw)) mod s^.ringn;
  if hm then np := s^.pinfo + imin(2 * bx, s^.pbw - 1);
  if nl <> nil then lm := nl^.mode else lm := 31;
  if nt <> nil then tm := nt^.mode else tm := 31;
  if np <> nil then pm := np^.mode else pm := 31;
  if s^.dec then FillChar(b, SizeOf(b), 0) else HUnpack(data, b);

  { the same 16 bytes as the block to the left, or above? }
  same := 0;
  for k := 0 to 1 do begin
    if same <> 0 then Break;
    if k = 0 then begin
      if nl = nil then Continue;
      other := data - 16;
    end else begin
      if nt = nil then Continue;
      other := data - SizeInt(s^.bw) * 16;
    end;
    s^.nh := 0;
    if nl <> nil then j := nl^.same else j := 2;
    if nt <> nil then i := nt^.same else i := 2;
    HCtx(s, H3(100 + k, j, i));
    HCtx(s, H3(102 + k, lm, tm));
    s^.sel1 := k;
    s^.sel2 := lm;
    s^.sel3 := tm;
    s^.self := k;
    if HBit(s, Ord(not s^.dec and (CompareByte(data^, other^, 16) = 0)), 1) <> 0 then begin
      same := k + 1;
      if s^.dec then Move(other^, data^, 16);
      HUnpack(data, b);
    end;
  end;
  src := HPredict(s, hm, bx, by, pb, dis);
  part := 0;

  { mode and partition }
  if same <> 0 then begin
    m := b.mode;
    part := b.part;
  end else begin
    s^.nh := 0;
    HCtx(s, H3(1, lm, tm));
    HCtx(s, H3(2, lm, 0));
    HCtx(s, H3(3, tm, 0));
    HCtx(s, H3(4, pm, src));
    HCtx(s, H3(5, ilog(LongWord(dis) shr 4), Ord(hm)));
    HCtx(s, H3(6, lm, pm));
    s^.sel1 := lm;
    s^.sel2 := tm;
    s^.sel3 := pm;
    s^.self := 0;
    m := HTree(s, b.mode, 5);
    if m > 17 then m := 17;
    b.mode := m;
    if m >= 14 then begin                        { reserved: the bits as they are }
      if s^.dec then b.raw[0] := H_MVAL[m];
      for i := 5 to 127 do begin
        s^.nh := 0;
        HCtx(s, H3(7, i, 0));
        HCtx(s, H3(8, i, HGetBit(@b.raw[0], i - 1)));
        s^.sel1 := 20;
        s^.sel2 := 20;
        s^.sel3 := 20;
        s^.self := 20;
        k := HBit(s, HGetBit(@b.raw[0], i), 1);
        if s^.dec and (k <> 0) then HPutBit(@b.raw[0], i, 1);
      end;
    end else if m < 10 then begin
      k := 32;
      j := 32;
      pred := 32;
      if (nl <> nil) and (nl^.mode < 10) then k := nl^.part;
      if (nt <> nil) and (nt^.mode < 10) then j := nt^.part;
      if (np <> nil) and (np^.mode < 10) then pred := np^.part;
      s^.nh := 0;
      HCtx(s, H3(9, k, j));
      HCtx(s, H3(10, k, 0));
      HCtx(s, H3(11, j, 0));
      HCtx(s, H3(12, pred, 0));
      HCtx(s, H3(13, 0, 0));
      s^.sel1 := k;
      s^.sel2 := j;
      s^.sel3 := 1;
      s^.self := 1;
      b.part := HTree(s, b.part, 5);
      part := b.part;
    end;
  end;

  bi^.same := same;
  bi^.mode := m;
  bi^.part := part;
  FillChar(bi^.res, SizeOf(bi^.res), 0);
  if m >= 14 then begin
    if s^.dec then HPack(b, data);
    FillChar(bi^.e0, SizeOf(bi^.e0), 0);
    FillChar(bi^.e1, SizeOf(bi^.e1), 0);
    for i := 0 to 15 do FillChar(HCur(s, bx * 4 + (i and 3), by * 4 + (i shr 2), by)^, SizeOf(THPix), 0);
    Exit;
  end;
  two := m < 10;
  epb := H_EPB[m];
  if two then begin ne := 4; two_ := 2; end else begin ne := 2; two_ := 1; end;

  { ---- endpoints: predicted in code space from the guessed pixels ---- }
  cn[0] := nl;
  cn[1] := nt;
  cn[2] := np;
  { the neighbours' spread per channel }
  FillChar(sp, SizeOf(sp), 0);
  ns := 0;
  for k := 0 to 2 do begin
    o := cn[k];
    if (o = nil) or (o^.mode >= 14) then Continue;
    if (k = 2) and (ns > 0) then Break;
    for c := 0 to 2 do sp[c] := sp[c] + Abs(o^.e1[c] - o^.e0[c]);
    Inc(ns);
  end;
  for c := 0 to 2 do
    if ns > 0 then sp[c] := sp[c] div ns else sp[c] := 200;
  FillChar(E, SizeOf(E), 0);
  for ss := 0 to two_ - 1 do begin
    if ss <> 0 then anchor := H_ANCHOR[part] else anchor := 0;
    cnt := 0;
    lo := -1;
    hi := -1;
    FillChar(mean, SizeOf(mean), 0);
    for p := 0 to 15 do begin
      if two then su := (H_PART[part] shr p) and 1 else su := 0;
      if su <> ss then Continue;
      for c := 0 to 2 do mean[c] := mean[c] + pb[p][c];
      Inc(cnt);
      if (lo < 0) or (pb[p][1] < pb[lo][1]) then lo := p;
      if (hi < 0) or (pb[p][1] > pb[hi][1]) then hi := p;
    end;
    for c := 0 to 2 do mean[c] := mean[c] div cnt;
    low := pb[anchor][1] <= mean[1];
    if src = 2 then begin
      if low then begin k := lo; j := hi; end else begin k := hi; j := lo; end;
      E[2 * ss] := pb[k];
      E[2 * ss + 1] := pb[j];
    end else begin
      if two then half := sp[1] div 3 else half := sp[1] div 2;
      if src = 0 then half := 0;
      if low then h := -half else h := half;
      for c := 0 to 2 do begin
        E[2 * ss][c] := mean[c] + h;
        E[2 * ss + 1][c] := mean[c] - h;
      end;
    end;
  end;
  FillChar(act, SizeOf(act), 0);
  FillChar(q, SizeOf(q), 0);
  if same <> 0 then begin                       { nothing to code }
    HEndpoints(b, s^.sgn, q);
    for ee := 0 to ne - 1 do
      for c := 0 to 2 do act[ee][c] := HQ2Code(q[ee][c], epb, s^.sgn);
  end else for ee := 0 to ne - 1 do
    for oi := 0 to 2 do begin
      c := ORD_C[oi];
      if ee and 1 = 0 then begin
        pred := E[ee][c];
        if c <> 1 then pred := pred + act[ee][1] - E[ee][1];
        if (ee = 2) and (src <> 2) then begin
          pred := act[0][c] + (E[2][1] - E[0][1]);
          if c <> 1 then pred := act[0][c] + (act[2][1] - act[0][1]);
        end;
      end else if c = 1 then begin
        if src = 2 then pred := E[ee][1] + (act[ee - 1][1] - E[ee - 1][1]) div 2
        else begin
          if E[ee][1] - E[ee - 1][1] >= 0 then h := sp[1] else h := -sp[1];
          pred := act[ee - 1][1] + h div two_;
        end;
      end else begin
        pred := act[ee - 1][c] + (act[ee][1] - act[ee - 1][1]);
        if src = 2 then pred := pred + (E[ee][c] - E[ee - 1][c]) - (E[ee][1] - E[ee - 1][1]);
      end;
      isDelta := (ee > 0) and (m <> 9) and (m <> 10);
      if isDelta then nbits := H_DB[m, c] else nbits := epb;
      pf := HCode2Q(pred, epb, s^.sgn);
      w := b.f[c];
      if isDelta then begin
        if s^.sgn then h := HSext(w, epb) else h := w;
        pf := iclamp(pf - h, -(1 shl (nbits - 1)), (1 shl (nbits - 1)) - 1);
      end;
      pf := pf and ((1 shl nbits) - 1);
      fi := ee * 3 + c;
      r := 0;
      if not s^.dec then r := HSext((b.f[fi] - pf) and ((1 shl nbits) - 1), nbits);
      { contexts }
      sc := ilog(Abs(HCode2Q(HQ2Code(0, epb, s^.sgn) + sp[c], epb, s^.sgn)));
      dc := ilog(Abs(HCode2Q(HQ2Code(0, epb, s^.sgn) + dis, epb, s^.sgn)));
      if c <> 1 then begin
        k := bi^.res[ee * 3 + 1];
        prevG := ilog(Abs(k));
        if k < 0 then prevG := -prevG;
        prevG := iclamp(prevG, -12, 12);
      end else begin
        prevG := 40;
        if ee > 0 then prevG := 40 + ilog(Abs(bi^.res[(ee - 1) * 3 + 1]));
      end;
      if (nl <> nil) and (nl^.mode < 14) then lr := ilog(Abs(nl^.res[fi])) else lr := 20;
      if (nt <> nil) and (nt^.mode < 14) then tr := ilog(Abs(nt^.res[fi])) else tr := 20;
      sameMode := Ord(lm = m) + 2 * Ord(tm = m);
      cls := ee * 3 + c;
      s^.nh := 0;
      HCtx(s, H3(20, cls, m));
      HCtx(s, H3(21, Ord(c = 1) * 4 + (ee and 1) + 2 * Ord(ee > 1), prevG + 100 * Ord(c <> 1)));
      HCtx(s, H3(22, cls, sc * 32 + nbits));
      HCtx(s, H3(23, cls, dc * 32 + src + 4 * nbits));
      HCtx(s, H3(24, cls, lr * 32 + tr));
      HCtx(s, H3(25, Ord(c = 1) + 2 * (ee and 1), H3(prevG, src, nbits)));
      HCtx(s, H3(26, cls, H3(m, part, 0)));
      HCtx(s, H3(27, cls, H3(sc, dc, sameMode)));
      HCtx(s, H3(28, cls, nbits));
      HCtx(s, H3(29, c, H3(ee and 1, prevG, sc)));
      for k := 0 to 2 do begin
        dv := 99;
        o := cn[k];
        if (o <> nil) and (o^.mode < 14) then begin
          if ee and 1 <> 0 then begin
            cv := o^.e1[c];
            if c <> 1 then cv := cv + act[ee][1] - o^.e1[1];
          end else begin
            cv := o^.e0[c];
            if c <> 1 then cv := cv + act[ee][1] - o^.e0[1];
          end;
          dif := HCode2Q(cv, epb, s^.sgn) - HCode2Q(pred, epb, s^.sgn);
          if dif < 0 then dv := -ilog(-dif) else dv := ilog(dif);
        end;
        HCtx(s, H3(30 + k, cls, dv * 32 + nbits));
      end;
      s^.sel1 := cls * 32 + m;
      s^.sel2 := (prevG + 50) + Ord(c = 1) * 128 + (ee and 1) * 256 + src * 512;
      s^.sel3 := cls * 16 + dc;
      s^.self := cls + 16 * src;
      r := HResidual(s, r, nbits);
      if s^.dec then b.f[fi] := (pf + r) and ((1 shl nbits) - 1);
      bi^.res[fi] := r;
      { the actual value }
      v := b.f[fi];
      if isDelta then v := (b.f[c] + HSext(v, nbits)) and ((1 shl epb) - 1);
      if s^.sgn then v := HSext(v, epb);
      q[ee][c] := v;
      act[ee][c] := HQ2Code(v, epb, s^.sgn);
    end;
  for c := 0 to 2 do begin
    bi^.e0[c] := act[0][c];
    bi^.e1[c] := act[1][c];
  end;

  { ---- indices ---- }
  HPalette(b, s^.sgn, q, pal);
  if two then ib := 3 else ib := 4;
  ni := 1 shl ib;
  zero := Default(THPix);
  for p := 0 to 15 do begin
    if two then su := (H_PART[part] shr p) and 1 else su := 0;
    x := bx * 4 + (p and 3);
    y := by * 4 + (p shr 2);
    anch := (p = 0) or (two and (p = H_ANCHOR[part]));
    ab := ib + 8 * Ord(anch);
    nbits := ib - Ord(anch);
    hl := x > 0;
    ht := y > s^.top * 4;
    hur := ht and (x + 1 < s^.bw * 4) and (((p and 3) < 3) or (p < 4));
    px := HCur(s, x, y, by);
    if same <> 0 then begin
      for c := 0 to 2 do px^[c] := pal[su, b.idx[p]][c];
      Continue;
    end;
    Lp := nil;
    Up := nil;
    if hl then Lp := px - 1;
    if ht then Up := px - s^.bw * 4;
    if Lp = nil then begin
      if Up <> nil then Lp := Up else Lp := @zero;
    end;
    if Up = nil then Up := Lp;
    if hl and ht then UL := px - s^.bw * 4 - 1 else UL := Up;
    if hur then UR := px - s^.bw * 4 + 1 else UR := Up;
    for c := 0 to 2 do begin
      T[0][c] := HMed(Lp^[c], Up^[c], UL^[c]);
      T[1][c] := Lp^[c] + Up^[c] - UL^[c];
      T[2][c] := Lp^[c];
      T[3][c] := Up^[c];
      T[4][c] := SarLongint(Lp^[c] + UR^[c], 1);
      if hm then T[5][c] := pb[p][c] else T[5][c] := T[0][c];
    end;
    dist0 := 0;
    for j := 0 to 5 do begin
      best := 0;
      bd := 1 shl 30;
      for i := 0 to ni - 1 do begin
        dd := Abs(pal[su, i][0] - T[j][0]) + Abs(pal[su, i][1] - T[j][1]) + Abs(pal[su, i][2] - T[j][2]);
        if dd < bd then begin
          bd := dd;
          best := i;
        end;
      end;
      kk[j] := best;
      if j = 0 then dist0 := bd;
    end;
    range := Abs(pal[su, ni - 1][1] - pal[su, 0][1]) + Abs(pal[su, ni - 1][0] - pal[su, 0][0])
      + Abs(pal[su, ni - 1][2] - pal[su, 0][2]);
    step := range div (ni - 1) + 1;
    h := Abs(Lp^[1] - UL^[1]) + Abs(Up^[1] - UL^[1]) + Abs(UR^[1] - Up^[1]);
    activ := ilog(h div step);
    off := iclamp(ilog(dist0 div step), 0, 7);
    if p and 3 <> 0 then il := b.idx[p - 1] else il := 16;
    if p >= 4 then iu := b.idx[p - 4] else iu := 16;
    if (p and 3 <> 0) and (p >= 4) then iul := b.idx[p - 5] else iul := 16;
    s^.nh := 0;
    HCtx(s, H3(40, ab, kk[0]));
    HCtx(s, H3(41, ab, H3(kk[0], kk[1], 0)));
    HCtx(s, H3(42, ab, H3(kk[2], kk[3], 0)));
    HCtx(s, H3(43, ab, H3(kk[4], kk[3], kk[0])));
    HCtx(s, H3(44, ab, H3(kk[0], activ, off)));
    HCtx(s, H3(45, ab, H3(il, iu, su)));
    HCtx(s, H3(46, ab, H3(kk[5], kk[0], src)));
    HCtx(s, H3(47, ab, H3(p, m, kk[0])));
    HCtx(s, H3(48, ab, H3(il, iu, iul)));
    HCtx(s, H3(49, ab, H3(kk[1], il, iu)));
    HCtx(s, H3(50, ab, H3(kk[5], ilog(step), activ)));
    if two then k := part else k := 40;
    HCtx(s, H3(51, ab, H3(k, p, il)));
    for j := 0 to 2 do begin
      case j of 0: i := 0; 1: i := 1; else i := 5; end;
      ax := pal[su, ni - 1][1] - pal[su, 0][1];
      num := (T[i][1] - pal[su, 0][1]) * 4 * (ni - 1);
      if ax < 0 then begin
        ax := -ax;
        num := -num;
      end;
      if ax <> 0 then k3[j] := iclamp((num + ax * 64) div ax - 64, -8, 4 * ni + 8) else k3[j] := 0;
    end;
    HCtx(s, H3(52, ab, k3[0]));
    HCtx(s, H3(53, ab, H3(k3[0], k3[1], 0)));
    HCtx(s, H3(54, ab, H3(k3[2], activ, 0)));
    HCtx(s, H3(55, ab, H3(kk[0], kk[1], H3(kk[2], kk[3], 0))));
    noise := h div 2 + step div 2 + 1;
    s^.dirn := noise;
    for j := 0 to 5 do s^.tt[j] := T[j];
    s^.pl := @pal;
    s^.plsub := su;
    s^.sel1 := Ord(ib = 4) * 256 + Ord(anch) * 512 + kk[0] * 16 + off;
    s^.sel2 := 1024 + Ord(ib = 4) * 512 + kk[1] * 16 + activ + Ord(anch) * 256;
    s^.sel3 := p + 16 * Ord(ib = 4) + 32 * activ;
    s^.self := 64 + kk[0] + 16 * Ord(ib = 4) + 32 * Ord(anch);
    v := HIndex(s, b.idx[p], nbits);
    if s^.dec then b.idx[p] := v;
    for c := 0 to 2 do px^[c] := pal[su, b.idx[p]][c];
  end;
  if s^.dec then HPack(b, data);
end;

{ the parent's window and block records for block row `by`: its block rows
  2 * by and 2 * by + 1, decoded from the blocks themselves }
procedure HPaintParent(s: PHState; data: PByte; by: LongInt);
var r, bx, i, c, x, y, su: LongInt; b: THBlk; q: array[0..3] of THThree; pal: THPal; px: PHPix; o: PHInfo;
begin
  for r := 2 * by to imin(2 * by + 1, s^.pbh - 1) do
    for bx := 0 to s^.pbw - 1 do begin
      HUnpack(data + (SizeInt(r) * s^.pbw + bx) * 16, b);
      if b.mode < 14 then begin
        HEndpoints(b, s^.sgn, q);
        HPalette(b, s^.sgn, q, pal);
      end;
      if r = 2 * by then begin
        o := s^.pinfo + bx;
        FillChar(o^, SizeOf(THInfo), 0);
        o^.mode := b.mode;
        if b.mode < 10 then o^.part := b.part;
        if b.mode < 14 then
          for c := 0 to 2 do begin
            o^.e0[c] := HQ2Code(q[0][c], H_EPB[b.mode], s^.sgn);
            o^.e1[c] := HQ2Code(q[1][c], H_EPB[b.mode], s^.sgn);
          end;
      end;
      for i := 0 to 15 do begin
        x := bx * 4 + (i and 3);
        y := (r - 2 * by) * 4 + (i shr 2);
        px := s^.par + SizeInt(y) * (s^.pbw * 4) + x;
        if b.mode >= 14 then
          px^ := Default(THPix)
        else begin
          if b.mode < 10 then su := (H_PART[b.part] shr i) and 1 else su := 0;
          for c := 0 to 2 do px^[c] := pal[su, b.idx[i]][c];
        end;
      end;
    end;
end;

{ ---- one segment ---- }

function PtamhSegBytes(width, height: LongWord; mips: Integer; seg: LongInt): QWord;
begin
  Result := SegBlocks(width, height, mips, BCH_SEG_BLOCKS, seg) * 16;
end;

function HTabLog(width, height: LongWord; mips: Integer; seg: LongInt): LongWord;
begin
  Result := TabLog(SegBlocks(width, height, mips, BCH_SEG_BLOCKS, seg));
  if Result > H_TLOG_MAX then Result := H_TLOG_MAX;
end;

function PtamhSegWorkspace(width, height: LongWord; mips: Integer; seg: LongInt): QWord;
var bw, pbw: LongWord;
begin
  SegWidths(width, height, mips, BCH_SEG_BLOCKS, seg, bw, pbw);
  Result := Align8(SizeOf(THState)) + Align8((QWord(HC) shl HTabLog(width, height, mips, seg)) * 4)
    + Align8((QWord(bw) + 2) * SizeOf(THInfo)) + Align8(QWord(pbw) * SizeOf(THInfo))
    + 2 * Align8(QWord(bw) * 4 * 8 * SizeOf(THPix)) + 2 * Align8(QWord(pbw) * 4 * 8 * SizeOf(THPix));
end;

procedure BchSegment(width, height: LongWord; mips: Integer; seg: LongInt; data: PByte; ws: Pointer;
  sgn, dec: Boolean; kern: LongInt; src: PByte; srcLen: SizeUInt; dst: PByte; cap: SizeUInt; out len: SizeUInt);
var
  s: PHState;
  m: PByte;
  bw, pbw: LongWord;
  g: TSeg;
  l, r0, r1, by, bx, i, j: LongInt;
  at, prev: SizeUInt;

  function Dim(d: LongWord; level: LongInt): LongInt;
  begin
    Result := imax(LongInt(d shr level), 1);
  end;

begin
  FillChar(ws^, PtamhSegWorkspace(width, height, mips, seg), 0);
  SegWidths(width, height, mips, BCH_SEG_BLOCKS, seg, bw, pbw);
  s := PHState(ws);
  m := PByte(ws) + Align8(SizeOf(THState));
  s^.sgn := sgn;
  s^.avx2 := kern >= PTAM_AVX2;
  s^.tlog := HTabLog(width, height, mips, seg);
  s^.tab := PLongWord(m);
  m := m + Align8((QWord(HC) shl s^.tlog) * 4);
  s^.ring := PHInfo(m);
  m := m + Align8((QWord(bw) + 2) * SizeOf(THInfo));
  s^.pinfo := PHInfo(m);
  m := m + Align8(QWord(pbw) * SizeOf(THInfo));
  s^.cur := PHPix(m);
  m := m + 2 * Align8(QWord(bw) * 4 * 8 * SizeOf(THPix));
  s^.par := PHPix(m);
  for i := 0 to 4095 do
    for j := 0 to HN - 1 do begin
      s^.w1[i, j] := 65536 div 6;
      s^.w2[i, j] := 65536 div 6;
    end;
  for i := 0 to 1023 do begin
    for j := 0 to HN - 1 do s^.w3[i, j] := 65536 div 6;
    for j := 0 to 2 do s^.wf[i, j] := 65536 div 3;
  end;
  for j := 0 to 32 do s^.apm[0, j] := HSquash((j - 16) * 128) * 16;
  for i := 1 to 65535 do s^.apm[i] := s^.apm[0];
  s^.x2 := LongWord($FFFFFFFF);
  s^.dec := dec;
  if dec then begin
    s^.src := src;
    s^.slen := srcLen;
    for i := 0 to 3 do begin
      s^.x := LongWord(s^.x shl 8);
      if s^.spos < s^.slen then begin
        s^.x := s^.x or s^.src[s^.spos];
        Inc(s^.spos);
      end else
        s^.full := True;
    end;
  end else begin
    s^.dst := dst;
    s^.cap := cap;
  end;
  SegOf(width, height, mips, BCH_SEG_BLOCKS, seg, g);
  at := 0;
  prev := 0;
  for l := 0 to g.hi do begin
    if l >= g.lo then begin
      SegRows(g, height, l, r0, r1);
      s^.bw := LevelBlocks(width, l);
      s^.ringn := SizeUInt(s^.bw) + 2;
      s^.lw := Dim(width, l);
      s^.lh := Dim(height, l);
      s^.top := r0;
      if l > 0 then begin
        s^.pbw := LevelBlocks(width, l - 1);
        s^.pbh := LevelBlocks(height, l - 1);
        s^.pw := Dim(width, l - 1);
        s^.ph := Dim(height, l - 1);
      end;
      for by := r0 to r1 - 1 do begin
        if s^.full then Break;
        { the window keeps the block row above }
        if by > r0 then
          Move((s^.cur + SizeInt(s^.bw) * 16)^, s^.cur^, SizeUInt(s^.bw) * 16 * SizeOf(THPix));
        if l > 0 then HPaintParent(s, data + prev, by);
        for bx := 0 to s^.bw - 1 do
          HBlock(s, l > 0, bx, by, data + at + (SizeUInt(by) * SizeUInt(s^.bw) + SizeUInt(bx)) * 16);
      end;
      if s^.full then Break;
    end;
    prev := at;
    at := at + SizeUInt(LevelBlocks(width, l)) * LevelBlocks(height, l) * 16;
  end;
  len := 0;
  if not dec then begin
    for i := 0 to 3 do begin
      if s^.dpos < s^.cap then begin
        s^.dst[s^.dpos] := Byte(s^.x1 shr 24);
        Inc(s^.dpos);
      end else
        s^.full := True;
      s^.x1 := LongWord(s^.x1 shl 8);
    end;
    if not s^.full then len := s^.dpos;
  end else
    len := Ord(s^.full);       { decoding: 1 = the stream ended early }
end;

function PtamhEncodeSeg(width, height: LongWord; mips: Integer; sgn: Boolean; seg: LongInt; src, dst: PByte;
  cap: SizeUInt; out len: SizeUInt; ws: Pointer; kern: LongInt): Integer;
begin
  { the encoder only reads the data }
  BchSegment(width, height, mips, seg, src, ws, sgn, False, kern, nil, 0, dst, cap, len);
  if len = 0 then Result := PTAM_NOT_SMALLER else Result := PTAM_OK;
end;

function PtamhDecodeSeg(width, height: LongWord; mips: Integer; sgn: Boolean; seg: LongInt; src: PByte;
  srcLen: SizeUInt; dst: PByte; ws: Pointer; kern: LongInt): Integer;
var len: SizeUInt;
begin
  BchSegment(width, height, mips, seg, dst, ws, sgn, True, kern, src, srcLen, nil, 0, len);
  if len = 0 then Result := PTAM_OK else Result := PTAM_DATA;
end;
