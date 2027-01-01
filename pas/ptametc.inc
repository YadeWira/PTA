{ pta1's sibling for ETC1, ETC2 and EAC ("etx1"), included in ptamodel so
  that it uses the same coder, counters, mixers and kernels. doc/CODEC.md
  describes it; this file is the normative text. A block is one or two halves
  of 8 bytes:
    ETC1, ETC2 RGB, ETC2 RGBA1  colour   ETC2 RGBA  EAC alpha, colour
    EAC R11  scalar                      EAC RG11   scalar R, G
  Formats here are 0 to 7: ETC1, RGB, RGBA1, RGBA, R11, R11 signed, RG11,
  RG11 signed. Any change of a context, a predictor, an update or their order
  is a different codec. }

const
  EF_A1 = 2; EF_RGBA = 3; EF_R11 = 4; EF_R11S = 5; EF_RG11 = 6; EF_RG11S = 7;
  { colour modes }
  EM_IND = 0; EM_DIFF = 1; EM_T = 2; EM_H = 3; EM_PLANAR = 4;
  EK_ALPHA = 0; EK_R11 = 1; EK_R11S = 2;
  E_CUR_ROWS = 8;            { pixel rows held of the level: two block rows }
  E_PAR_ROWS = 16;           { and of its parent: four, as a ring }
  E_HIST = 65536;            { halves of each plane a match can reach back }
  ETC_SEG_BLOCKS = 262144;   { a stripe of etx1 has at least these blocks of level 0 }
  ETC_TLOG_MAX = 20;

  ETC_MOD: array[0..7, 0..1] of LongInt = ((2, 8), (5, 17), (9, 29), (13, 42), (18, 60), (24, 80), (33, 106), (47, 183));
  TH_DIST: array[0..7] of LongInt = (3, 6, 11, 16, 23, 32, 41, 64);
  EAC_MOD: array[0..15, 0..7] of ShortInt = (
    (-3, -6, -9, -15, 2, 5, 8, 14), (-3, -7, -10, -13, 2, 6, 9, 12), (-2, -5, -8, -13, 1, 4, 7, 12),
    (-2, -4, -6, -13, 1, 3, 5, 12), (-3, -6, -8, -12, 2, 5, 7, 11), (-3, -7, -9, -11, 2, 6, 8, 10),
    (-4, -7, -8, -11, 3, 6, 7, 10), (-3, -5, -8, -11, 2, 4, 7, 10), (-2, -6, -8, -10, 1, 5, 7, 9),
    (-2, -5, -8, -10, 1, 4, 7, 9), (-2, -4, -8, -10, 1, 3, 7, 9), (-2, -5, -7, -10, 1, 4, 6, 9),
    (-3, -4, -7, -10, 2, 3, 6, 9), (-1, -2, -3, -10, 0, 1, 2, 9), (-4, -6, -8, -9, 3, 5, 7, 8),
    (-3, -5, -7, -9, 2, 4, 6, 8));
  EAC_ORD: array[0..7] of Byte = (3, 2, 1, 0, 4, 5, 6, 7);   { rank -> stored: ascending modifiers }
  ETC_CORD: array[0..2] of LongInt = (1, 0, 2);              { green first }
  { the unused bits of the T, H and planar modes }
  FREE_T: array[0..3] of Byte = (63, 62, 61, 58);
  FREE_H: array[0..4] of Byte = (63, 55, 54, 53, 50);
  FREE_P: array[0..5] of Byte = (63, 55, 47, 46, 45, 42);

type
  { every one of the 64 bits of a block is a field: unpack then pack is the
    identity for any 8 bytes }
  TEtcCol = record
    mode, opq, flip, da, db, fr: LongInt;    { opq: bit 33; fr: unused bits xor their usual value }
    table: array[0..1] of LongInt;
    col: array[0..2, 0..2] of LongInt;       { stored fields; planar O, H, V }
    idx: array[0..15] of Byte;               { stored index, raster order }
  end;

  TEtcEac = record
    base, mult, table: LongInt;
    idx: array[0..15] of Byte;
  end;

  TEtHalf = record
    raw: array[0..7] of Byte;
    rep: LongInt;
    col: TEtcCol;
    eac: TEtcEac;
    rank: array[0..15] of Byte;              { colour: index rank; scalar: modifier rank }
    e: array[0..2, 0..2] of LongInt;         { base colours, Q4 }
  end;
  PEtHalf = ^TEtHalf;

  TEtPix = record
    rgb: array[0..3] of Byte;                { R G B opaque }
    sc: array[0..1] of SmallInt;             { scalar planes, 0..2047 }
  end;
  PEtPix = ^TEtPix;

  { a ring of pixel rows of a level; rows are counted from the segment's top }
  TEtLevel = record
    bw, mask: LongInt;
    xm, ym: LongInt;                         { the last column and row there are }
    img: PEtPix;
  end;
  PEtLevel = ^TEtLevel;

  { what etx1 adds to the state }
  TEtx = record
    esc: array[0..23, 0..1, 0..2, 0..cNN - 1] of LongInt;   { value spread, Q8 }
    se: array[0..7, 0..95, 0..cNP - 1] of LongInt;          { pixel spread, Q8 }
    lms: array[0..3, 0..1, 0..3, 0..2, 0..5] of LongInt;    { [kind][mip][2x2][chan][feature] }
    dict: array[0..1, 0..1, 0..(1 shl BK_DICT_LOG) - 1] of TDictEntry;
    pair: array[0..1, 0..(1 shl BK_DICT_LOG) - 1] of TDictEntry;
    { the match model, per plane: the halves seen, where each context occurred
      last, the running distance }
    hist: array[0..1, 0..E_HIST - 1, 0..7] of Byte;
    lzp: array[0..1, 0..65535] of LongWord;
    count, dist, streak: array[0..1] of LongWord;
  end;
  PEtx = ^TEtx;

  { the half block being coded }
  TEtPlane = record
    scalar, punch, hm: Boolean;
    ekind, chan, nch: LongInt;
    x, y: LongInt;                           { pixel position, y from the segment's top }
    cur, par: PEtLevel;
    left, top, tl, tr, first: PEtHalf;
    pp: array[0..15, 0..2] of LongInt;       { predicted pixels: parent mean, or from the border }
  end;
  PEtPlane = ^TEtPlane;

  TEtPal = record
    rp: array[0..1, 0..15, 0..3] of SmallInt;   { palette by rank, per subblock }
    ord_: array[0..1, 0..15] of Byte;           { rank -> stored }
    np, npal, nb: LongInt;                      { entries the distances see, all, index bits }
    three: Boolean;                             { punch-through, not opaque: rank 3 = transparent }
  end;

  TEtCol3 = array[0..2] of LongInt;

function EtcBlockBytes(fmt: LongInt): LongInt; inline;
begin
  if (fmt = EF_RGBA) or (fmt = EF_RG11) or (fmt = EF_RG11S) then Result := 16 else Result := 8;
end;

{ ---- the block formats ---- }

function EtBe64(p: PByte): QWord;
var i: LongInt;
begin
  Result := 0;
  for i := 0 to 7 do Result := (Result shl 8) or p[i];
end;

procedure EtPutBe64(p: PByte; v: QWord);
var i: LongInt;
begin
  for i := 0 to 7 do p[i] := Byte(v shr (56 - 8 * i));
end;

function Bt(w: QWord; hi, lo: LongInt): LongInt; inline;
begin
  Result := LongInt((w shr lo) and ((QWord(1) shl (hi - lo + 1)) - 1));
end;

procedure Pt(var w: QWord; v, hi, lo: LongInt); inline;
begin
  w := w or (QWord(LongWord(v) and LongWord((1 shl (hi - lo + 1)) - 1)) shl lo);
end;

function Sext3(v: LongInt): LongInt; inline;
begin
  if v >= 4 then Result := v - 8 else Result := v;
end;

function EtcFree(mode: LongInt): LongInt; inline;
begin
  if mode = EM_T then Result := 4
  else if mode = EM_H then Result := 5
  else if mode = EM_PLANAR then Result := 6
  else Result := 0;
end;

function EtcFreeBit(mode, i: LongInt): LongInt; inline;
begin
  if mode = EM_T then Result := FREE_T[i]
  else if mode = EM_H then Result := FREE_H[i]
  else Result := FREE_P[i];
end;

{ what an encoder normally puts in the unused bits so that the mode's
  overflow happens }
function EtcCanon(w: QWord; mode: LongInt): QWord;
var c: QWord;
begin
  c := 0;
  if mode = EM_T then begin
    if Bt(w, 60, 59) + Bt(w, 57, 56) >= 4 then c := c or (QWord(7) shl 61) else c := c or (QWord(1) shl 58);
  end else if mode = EM_H then begin
    c := c or (QWord(Bt(w, 58, 58)) shl 63);
    if Bt(w, 52, 51) + Bt(w, 49, 48) >= 4 then c := c or (QWord(7) shl 53) else c := c or (QWord(1) shl 50);
  end else if mode = EM_PLANAR then begin
    c := c or (QWord(Bt(w, 58, 58)) shl 63);
    c := c or (QWord(Bt(w, 50, 50)) shl 55);
    if Bt(w, 44, 43) + Bt(w, 41, 40) >= 4 then c := c or (QWord(7) shl 45) else c := c or (QWord(1) shl 42);
  end;
  Result := c;
end;

function EtcOverflows(base, d: LongInt): Boolean; inline;
var v: LongInt;
begin
  v := base + Sext3(d);
  Result := (v < 0) or (v > 31);
end;

procedure EtcColUnpack(src: PByte; punch: Boolean; var b: TEtcCol);
var w, x: QWord; k, p, i, px, py: LongInt;
begin
  w := EtBe64(src);
  FillChar(b, SizeOf(b), 0);
  b.opq := Bt(w, 33, 33);
  if not punch and (b.opq = 0) then b.mode := EM_IND
  else if EtcOverflows(Bt(w, 63, 59), Bt(w, 58, 56)) then b.mode := EM_T
  else if EtcOverflows(Bt(w, 55, 51), Bt(w, 50, 48)) then b.mode := EM_H
  else if EtcOverflows(Bt(w, 47, 43), Bt(w, 42, 40)) then b.mode := EM_PLANAR
  else b.mode := EM_DIFF;
  case b.mode of
    EM_IND:
      for k := 0 to 2 do begin
        b.col[0, k] := Bt(w, 63 - 8 * k, 60 - 8 * k);
        b.col[1, k] := Bt(w, 59 - 8 * k, 56 - 8 * k);
      end;
    EM_DIFF:
      for k := 0 to 2 do begin
        b.col[0, k] := Bt(w, 63 - 8 * k, 59 - 8 * k);
        b.col[1, k] := (b.col[0, k] + Sext3(Bt(w, 58 - 8 * k, 56 - 8 * k))) and 255;
      end;
    EM_T: begin
      b.col[0, 0] := (Bt(w, 60, 59) shl 2) or Bt(w, 57, 56);
      b.col[0, 1] := Bt(w, 55, 52);
      b.col[0, 2] := Bt(w, 51, 48);
      b.col[1, 0] := Bt(w, 47, 44);
      b.col[1, 1] := Bt(w, 43, 40);
      b.col[1, 2] := Bt(w, 39, 36);
      b.da := Bt(w, 35, 34);
      b.db := Bt(w, 32, 32);
    end;
    EM_H: begin
      b.col[0, 0] := Bt(w, 62, 59);
      b.col[0, 1] := (Bt(w, 58, 56) shl 1) or Bt(w, 52, 52);
      b.col[0, 2] := (Bt(w, 51, 51) shl 3) or Bt(w, 49, 47);
      b.col[1, 0] := Bt(w, 46, 43);
      b.col[1, 1] := Bt(w, 42, 39);
      b.col[1, 2] := Bt(w, 38, 35);
      b.da := Bt(w, 34, 34);
      b.db := Bt(w, 32, 32);
    end;
  else
    b.col[0, 0] := Bt(w, 62, 57);
    b.col[0, 1] := (Bt(w, 56, 56) shl 6) or Bt(w, 54, 49);
    b.col[0, 2] := (Bt(w, 48, 48) shl 5) or (Bt(w, 44, 43) shl 3) or Bt(w, 41, 39);
    b.col[1, 0] := (Bt(w, 38, 34) shl 1) or Bt(w, 32, 32);
    b.col[1, 1] := Bt(w, 31, 25);
    b.col[1, 2] := Bt(w, 24, 19);
    b.col[2, 0] := Bt(w, 18, 13);
    b.col[2, 1] := Bt(w, 12, 6);
    b.col[2, 2] := Bt(w, 5, 0);
  end;
  if (b.mode = EM_IND) or (b.mode = EM_DIFF) then begin
    b.table[0] := Bt(w, 39, 37);
    b.table[1] := Bt(w, 36, 34);
    b.flip := Bt(w, 32, 32);
  end;
  if EtcFree(b.mode) > 0 then begin
    x := w xor EtcCanon(w, b.mode);
    for i := 0 to EtcFree(b.mode) - 1 do b.fr := b.fr or (LongInt((x shr EtcFreeBit(b.mode, i)) and 1) shl i);
  end;
  if b.mode <> EM_PLANAR then
    for py := 0 to 3 do
      for px := 0 to 3 do begin
        p := px * 4 + py;
        b.idx[py * 4 + px] := Byte((((w shr (16 + p)) and 1) shl 1) or ((w shr p) and 1));
      end;
end;

procedure EtcColPack(const b: TEtcCol; dst: PByte);
var w, x: QWord; k, p, i, px, py: LongInt;
begin
  w := 0;
  case b.mode of
    EM_IND:
      for k := 0 to 2 do begin
        Pt(w, b.col[0, k], 63 - 8 * k, 60 - 8 * k);
        Pt(w, b.col[1, k], 59 - 8 * k, 56 - 8 * k);
      end;
    EM_DIFF:
      for k := 0 to 2 do begin
        Pt(w, b.col[0, k], 63 - 8 * k, 59 - 8 * k);
        Pt(w, b.col[1, k] - b.col[0, k], 58 - 8 * k, 56 - 8 * k);
      end;
    EM_T: begin
      Pt(w, b.col[0, 0] shr 2, 60, 59);
      Pt(w, b.col[0, 0], 57, 56);
      Pt(w, b.col[0, 1], 55, 52);
      Pt(w, b.col[0, 2], 51, 48);
      Pt(w, b.col[1, 0], 47, 44);
      Pt(w, b.col[1, 1], 43, 40);
      Pt(w, b.col[1, 2], 39, 36);
      Pt(w, b.da, 35, 34);
      Pt(w, b.db, 32, 32);
    end;
    EM_H: begin
      Pt(w, b.col[0, 0], 62, 59);
      Pt(w, b.col[0, 1] shr 1, 58, 56);
      Pt(w, b.col[0, 1], 52, 52);
      Pt(w, b.col[0, 2] shr 3, 51, 51);
      Pt(w, b.col[0, 2], 49, 47);
      Pt(w, b.col[1, 0], 46, 43);
      Pt(w, b.col[1, 1], 42, 39);
      Pt(w, b.col[1, 2], 38, 35);
      Pt(w, b.da, 34, 34);
      Pt(w, b.db, 32, 32);
    end;
  else
    Pt(w, b.col[0, 0], 62, 57);
    Pt(w, b.col[0, 1] shr 6, 56, 56);
    Pt(w, b.col[0, 1], 54, 49);
    Pt(w, b.col[0, 2] shr 5, 48, 48);
    Pt(w, b.col[0, 2] shr 3, 44, 43);
    Pt(w, b.col[0, 2], 41, 39);
    Pt(w, b.col[1, 0] shr 1, 38, 34);
    Pt(w, b.col[1, 0], 32, 32);
    Pt(w, b.col[1, 1], 31, 25);
    Pt(w, b.col[1, 2], 24, 19);
    Pt(w, b.col[2, 0], 18, 13);
    Pt(w, b.col[2, 1], 12, 6);
    Pt(w, b.col[2, 2], 5, 0);
  end;
  Pt(w, b.opq, 33, 33);
  if (b.mode = EM_IND) or (b.mode = EM_DIFF) then begin
    Pt(w, b.table[0], 39, 37);
    Pt(w, b.table[1], 36, 34);
    Pt(w, b.flip, 32, 32);
  end;
  if EtcFree(b.mode) > 0 then begin
    x := EtcCanon(w, b.mode);
    for i := 0 to EtcFree(b.mode) - 1 do x := x xor (QWord((b.fr shr i) and 1) shl EtcFreeBit(b.mode, i));
    w := w or x;
  end;
  if b.mode <> EM_PLANAR then
    for py := 0 to 3 do
      for px := 0 to 3 do begin
        p := px * 4 + py;
        w := w or (QWord(b.idx[py * 4 + px] shr 1) shl (16 + p)) or (QWord(b.idx[py * 4 + px] and 1) shl p);
      end;
  EtPutBe64(dst, w);
end;

procedure EtcEacUnpack(src: PByte; var b: TEtcEac);
var w: QWord; x, y: LongInt;
begin
  w := EtBe64(src);
  b.base := Bt(w, 63, 56);
  b.mult := Bt(w, 55, 52);
  b.table := Bt(w, 51, 48);
  for y := 0 to 3 do
    for x := 0 to 3 do b.idx[y * 4 + x] := Byte((w shr (45 - 3 * (x * 4 + y))) and 7);
end;

procedure EtcEacPack(const b: TEtcEac; dst: PByte);
var w: QWord; x, y: LongInt;
begin
  w := (QWord(b.base and 255) shl 56) or (QWord(b.mult and 15) shl 52) or (QWord(b.table and 15) shl 48);
  for y := 0 to 3 do
    for x := 0 to 3 do w := w or (QWord(b.idx[y * 4 + x] and 7) shl (45 - 3 * (x * 4 + y)));
  EtPutBe64(dst, w);
end;

procedure PtameRepack(eac, punch: Boolean; src, dst: PByte);
var c: TEtcCol; e: TEtcEac;
begin
  if eac then begin
    EtcEacUnpack(src, e);
    EtcEacPack(e, dst);
  end else begin
    EtcColUnpack(src, punch, c);
    EtcColPack(c, dst);
  end;
end;

{ ---- the pixels of a block ---- }

function Clamp255(v: LongInt): LongInt; inline;
begin
  if v < 0 then Result := 0 else if v > 255 then Result := 255 else Result := v;
end;

function Ext4(v: LongInt): LongInt; inline; begin Result := v * 17; end;
function Ext5(v: LongInt): LongInt; inline; begin Result := (v shl 3) or (v shr 2); end;
function Ext6(v: LongInt): LongInt; inline; begin Result := (v shl 2) or (v shr 4); end;
function Ext7(v: LongInt): LongInt; inline; begin Result := (v shl 1) or (v shr 6); end;

{ 8-bit base colour i of the block as stored (planar: O, H, V) }
procedure EtcColBase(const b: TEtcCol; i: LongInt; out res: TEtCol3);
var k, v: LongInt;
begin
  for k := 0 to 2 do begin
    v := b.col[i, k];
    if b.mode = EM_DIFF then res[k] := Ext5(v and 31)
    else if b.mode = EM_PLANAR then begin
      if k = 1 then res[k] := Ext7(v) else res[k] := Ext6(v);
    end else
      res[k] := Ext4(v);
  end;
end;

function EtcSub(const b: TEtcCol; x, y: LongInt): LongInt; inline;
begin
  if (b.mode = EM_IND) or (b.mode = EM_DIFF) then begin
    if b.flip <> 0 then Result := y shr 1 else Result := x shr 1;
  end else
    Result := 0;
end;

type
  TEtPaint = array[0..3, 0..3] of LongInt;

{ the four paint colours by stored index, RGBA, for subblock sub (not planar) }
procedure EtcPaint(const b: TEtcCol; punch: Boolean; sub: LongInt; out pal: TEtPaint);
var a, z: TEtCol3; k, i, lo, hi, d, va, vz: LongInt; m: array[0..3] of LongInt; transp: Boolean;
begin
  transp := punch and (b.opq = 0);
  if (b.mode = EM_IND) or (b.mode = EM_DIFF) then begin
    EtcColBase(b, sub, a);
    lo := ETC_MOD[b.table[sub], 0];
    hi := ETC_MOD[b.table[sub], 1];
    if transp then m[0] := 0 else m[0] := lo;
    m[1] := hi;
    m[2] := -lo;
    m[3] := -hi;
    for i := 0 to 3 do
      for k := 0 to 2 do pal[i, k] := Clamp255(a[k] + m[i]);
  end else begin
    EtcColBase(b, 0, a);
    EtcColBase(b, 1, z);
    if b.mode = EM_T then begin
      d := TH_DIST[(b.da shl 1) or b.db];
      for k := 0 to 2 do begin
        pal[0, k] := a[k];
        pal[1, k] := Clamp255(z[k] + d);
        pal[2, k] := z[k];
        pal[3, k] := Clamp255(z[k] - d);
      end;
    end else begin
      va := (a[0] shl 16) or (a[1] shl 8) or a[2];
      vz := (z[0] shl 16) or (z[1] shl 8) or z[2];
      d := TH_DIST[((b.da shl 2) or (b.db shl 1) or Ord(va >= vz)) and 7];
      for k := 0 to 2 do begin
        pal[0, k] := Clamp255(a[k] + d);
        pal[1, k] := Clamp255(a[k] - d);
        pal[2, k] := Clamp255(z[k] + d);
        pal[3, k] := Clamp255(z[k] - d);
      end;
    end;
  end;
  for i := 0 to 3 do pal[i, 3] := 255;
  if transp then
    for k := 0 to 3 do pal[2, k] := 0;
end;

{ EAC value of modifier i: alpha 0..255; R11 0..2047; signed R11 -1023..1023 }
function EtcEacValue(const b: TEtcEac; kind, i: LongInt): LongInt;
var m, step, sv: LongInt;
begin
  m := EAC_MOD[b.table, i];
  if kind = EK_ALPHA then Exit(Clamp255(b.base + m * b.mult));
  if b.mult <> 0 then step := m * b.mult * 8 else step := m;
  if kind = EK_R11 then Exit(iclamp(b.base * 8 + 4 + step, 0, 2047));
  if b.base >= 128 then sv := b.base - 256 else sv := b.base;
  if sv = -128 then sv := -127;
  Result := iclamp(sv * 8 + step, -1023, 1023);
end;

{ the value in the plane's scale, 0..2047 }
function EtcPlaneValue(const b: TEtcEac; kind, i: LongInt): LongInt; inline;
var v: LongInt;
begin
  v := EtcEacValue(b, kind, i);
  if kind = EK_ALPHA then Result := v * 2047 div 255
  else if kind = EK_R11 then Result := v
  else Result := v + 1024;
end;

function EtPixAt(l: PEtLevel; x, y: LongInt): PEtPix; inline;
begin
  Result := l^.img + (SizeInt(y and l^.mask) * l^.bw * 4 + x);
end;

procedure EtcPaintHalf(p: PEtPlane; l: PEtLevel; x, y: LongInt; b: PEtHalf);
var i, k, px, py, t, v: LongInt; o, h, ve: TEtCol3; pal: array[0..1] of TEtPaint; q: PEtPix;
begin
  if p^.scalar then begin
    for i := 0 to 15 do
      EtPixAt(l, x + (i and 3), y + (i shr 2))^.sc[p^.chan] := EtcPlaneValue(b^.eac, p^.ekind, b^.eac.idx[i]);
    Exit;
  end;
  if b^.col.mode = EM_PLANAR then begin
    EtcColBase(b^.col, 0, o);
    EtcColBase(b^.col, 1, h);
    EtcColBase(b^.col, 2, ve);
    for py := 0 to 3 do
      for px := 0 to 3 do begin
        q := EtPixAt(l, x + px, y + py);
        for k := 0 to 2 do begin
          t := px * (h[k] - o[k]) + py * (ve[k] - o[k]) + 4 * o[k] + 2;
          if t < 0 then v := 0 else v := Clamp255(t shr 2);
          q^.rgb[k] := Byte(v);
        end;
        q^.rgb[3] := 255;
      end;
    Exit;
  end;
  EtcPaint(b^.col, p^.punch, 0, pal[0]);
  EtcPaint(b^.col, p^.punch, 1, pal[1]);
  for py := 0 to 3 do
    for px := 0 to 3 do begin
      q := EtPixAt(l, x + px, y + py);
      for k := 0 to 3 do q^.rgb[k] := Byte(pal[EtcSub(b^.col, px, py), b^.col.idx[py * 4 + px], k]);
    end;
end;

{ ---- predictions from around the block ---- }

function EtGet(p: PEtPlane; l: PEtLevel; x, y, c: LongInt): LongInt; inline;
begin
  if p^.scalar then Result := EtPixAt(l, x, y)^.sc[p^.chan]
  else Result := EtPixAt(l, x, y)^.rgb[c];
end;

{ the 2x2 average of the larger level at pixel (x, y) of this one }
procedure EtMipAt(p: PEtPlane; x, y: LongInt; out res: TEtCol3);
var g: PEtLevel; x0, x1, y0, y1, c: LongInt;
begin
  g := p^.par;
  x0 := imin(2 * x, g^.xm);
  x1 := imin(2 * x + 1, g^.xm);
  y0 := imin(2 * y, g^.ym);
  y1 := imin(2 * y + 1, g^.ym);
  res[1] := 0;
  res[2] := 0;
  for c := 0 to p^.nch - 1 do
    res[c] := SarLongint(EtGet(p, g, x0, y0, c) + EtGet(p, g, x1, y0, c) + EtGet(p, g, x0, y1, c)
      + EtGet(p, g, x1, y1, c) + 2, 2);
end;

procedure EtPredictPixels(p: PEtPlane);
var i, x, y, c, l, t, v: LongInt; hl, ht: Boolean; m: TEtCol3;
begin
  if p^.hm then begin
    for i := 0 to 15 do begin
      EtMipAt(p, p^.x + (i and 3), p^.y + (i shr 2), m);
      for c := 0 to 2 do p^.pp[i, c] := m[c];
    end;
    Exit;
  end;
  hl := p^.x > 0;
  ht := p^.y > 0;
  for i := 0 to 15 do begin
    x := i and 3;
    y := i shr 2;
    for c := 0 to p^.nch - 1 do begin
      l := 0;
      t := 0;
      if hl then l := EtGet(p, p^.cur, p^.x - 1, p^.y + y, c);
      if ht then t := EtGet(p, p^.cur, p^.x + x, p^.y - 1, c);
      if hl and ht then v := (l * (y + 1) + t * (x + 1)) div (x + y + 2)
      else if hl then v := l
      else if ht then v := t
      else if p^.scalar then v := 1024
      else v := 128;
      p^.pp[i, c] := v;
    end;
  end;
end;

{ ---- fields and values ---- }

procedure EtK(s: PState; const a: array of LongWord);
var i: LongInt;
begin
  for i := 0 to 11 do
    if i <= High(a) then s^.kk[i] := a[i] else s^.kk[i] := LongWord(i) * $1003;
end;

{ a small field of n <= 8 bits with the contexts kk[0..11]; id < 64 }
function EtcField(s: PState; v: LongInt; n, id: LongInt): LongInt;
var i, j, b: LongInt; node, local, sm: LongWord;
begin
  node := 1;
  local := 1;
  for j := 0 to cNN - 1 do s^.nu[j] := 0;
  for i := n - 1 downto 0 do begin
    if ((n - 1 - i) and 3) = 0 then begin
      SetBuckets(s, 12, Hsh(LongWord(1000 + id), node), 16);
      local := 1;
    end;
    if node < 15 then sm := node else sm := 15;
    sm := LongWord(2600 + id * 16) + sm;
    b := CodeBit(s, (v shr i) and 1, local, sm, Hsh(LongWord(id), Hsh(s^.kk[0], node)) and 4095,
      Hsh(LongWord(id + 77), Hsh(s^.kk[1], node)) and 4095, LongWord(128 + id));
    node := node * 2 + LongWord(b);
    local := local * 2 + LongWord(b);
  end;
  Result := LongInt(node) - (1 shl n);
end;

{ an n-bit value known to be in lo..hi (the bits that follow from that are
  not coded); mu[j]: predictions in Q4 (0..4080), -1 = none. ctxid < 24 }
function EtcValue(s: PState; v, n: LongInt; sc: PLongInt; const mu: TDirect;
                  ctxid, c, act, lo, hi: LongInt): LongInt;
var
  ep: TEndp;
  tot, i, j, me, b, sd, r: LongInt;
  node, local, sn: LongWord;
  {$ifndef PTA_SSE2}
  m: LongWord;
  {$endif}
begin
  tot := 1 shl n;
  FillChar(ep, SizeOf(ep), 0);
  for j := 0 to cNN - 1 do begin
    ep.mu[j] := mu[j];
    ep.upper[j] := 1 shl 20;
    if mu[j] < 0 then Continue;
    ep.ctr[j] := ((mu[j] + 8) * tot) shr 4;
    sd := imax((((sc[j] * tot) shr 8) * 154) shr 8, 31);
    ep.inv[j] := LongInt(LongWord(1 shl 22) div LongWord(sd));
  end;
  node := 1;
  local := 1;
  for i := n - 1 downto 0 do begin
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
      SetBuckets(s, 12, Hsh(LongWord(2000 + ctxid), node), 16);
      local := 1;
    end;
    if hi < me then b := 0                    { implied: nothing is coded }
    else if lo >= me then b := 1
    else begin
      if node < 127 then sn := node else sn := 127;
      b := CodeBit(s, (v shr i) and 1, local, LongWord(ctxid * 8 + i), LongWord(512 + ctxid * 128) + sn,
                   LongWord(3584 + act * 16 + i + c * 128), LongWord(32 + ctxid));
    end;
    if b <> 0 then ep.lower := ep.middle else ep.upper := ep.middle;
    node := node * 2 + LongWord(b);
    local := local * 2 + LongWord(b);
  end;
  v := LongInt(node) - tot;
  r := LongInt(((2 * v + 1) * 2048) shr n) - 8;
  for j := 0 to cNN - 1 do
    if mu[j] >= 0 then sc[j] := sc[j] + SarLongint(Abs(r - mu[j] - 8) * 16 - sc[j], 5);
  Result := v;
end;

{ ---- indices ---- }

procedure EtMakePalette(p: PEtPlane; b: PEtHalf; out q: TEtPal);
var sub, r, i, j, c, v: LongInt; pal: TEtPaint; key: array[0..3] of LongInt; t: Byte;
begin
  FillChar(q, SizeOf(q), 0);
  if p^.scalar then begin
    q.np := 8;
    q.npal := 8;
    q.nb := 3;
    for r := 0 to 7 do begin
      v := EtcPlaneValue(b^.eac, p^.ekind, EAC_ORD[r]);
      for sub := 0 to 1 do begin
        q.rp[sub, r, 0] := v;
        q.ord_[sub, r] := EAC_ORD[r];
      end;
    end;
    Exit;
  end;
  q.three := p^.punch and (b^.col.opq = 0);
  q.nb := 2;
  q.npal := 4;
  if q.three then q.np := 3 else q.np := 4;
  for sub := 0 to 1 do begin
    EtcPaint(b^.col, p^.punch, sub, pal);
    for i := 0 to 3 do begin
      key[i] := (2 * pal[i, 1] + pal[i, 0] + pal[i, 2]) * 4 + i;
      if q.three and (i = 2) then key[i] := 1 shl 30;
      q.ord_[sub, i] := i;
    end;
    for i := 1 to 3 do begin
      j := i;
      while (j > 0) and (key[q.ord_[sub, j]] < key[q.ord_[sub, j - 1]]) do begin
        t := q.ord_[sub, j];
        q.ord_[sub, j] := q.ord_[sub, j - 1];
        q.ord_[sub, j - 1] := t;
        Dec(j);
      end;
    end;
    for r := 0 to 3 do
      for c := 0 to 2 do q.rp[sub, r, c] := pal[q.ord_[sub, r], c];
  end;
end;

procedure EtCodeIndices(s: PState; xs: PEtx; p: PEtPlane; b: PEtHalf);
var
  q: TEtPal;
  kind, nch, sh, full, width, used, np, i, ix, iy, x, y, sub, d, rng, c, j, r, m, acc, cnt, act, mind, t, l2,
  x1v, v, vl, vt, fb, pre, lo, me, hi, a, z, yb, coded, stored, node, norm, shf, er, target, o1: LongInt;
  hm, hl, ht, haveNE: Boolean;
  bL, bT: PEtHalf;
  cw, cn, cnw, cne, cw2, cn2, mw, mnb, ax: TEtCol3;
  bal, seen: array[0..1] of LongInt;
  pr: array[0..cNP - 1, 0..3] of LongInt;
  f: array[0..2, 0..5] of LongInt;
  lw, sp: PLongInt;
  ok: array[0..cNP - 1] of Boolean;
  dist: array[0..cNP - 1, 0..15] of LongInt;
  pk: array[0..cNP - 1, 0..16] of LongInt;
  be, dm: array[0..cNP - 1] of LongInt;
  o_: array[0..cNP - 1] of LongWord;
  key: array[0..3] of SmallInt;
  found: array[0..1] of LongInt;
  kk: PLongWord;
  L1, U1, D1, h1, h2, bm, rr, xc1, xc2, tr, uq, LU, shape, tt, ob: LongWord;
  cp: PEtPix;

  procedure Get(out res: TEtCol3; gx, gy: LongInt);
  var k: LongInt;
  begin
    res[1] := 0;
    res[2] := 0;
    for k := 0 to nch - 1 do res[k] := EtGet(p, p^.cur, gx, gy, k);
  end;

  function Clear(gx, gy: LongInt): LongInt;
  begin
    Result := Ord(EtPixAt(p^.cur, gx, gy)^.rgb[3] = 0);
  end;

begin
  EtMakePalette(p, b, q);
  if p^.scalar then kind := 1 + Ord(p^.ekind <> EK_ALPHA)
  else if b^.col.mode >= EM_T then kind := 3
  else kind := 0;
  nch := p^.nch;
  if p^.scalar then begin sh := 3; full := 2047; end else begin sh := 0; full := 255; end;
  width := p^.cur^.bw * 4;
  hm := p^.hm;
  used := 0;
  np := q.np;
  bL := p^.left;
  bT := p^.top;
  bal[0] := 0;
  bal[1] := 0;
  seen[0] := 0;
  seen[1] := 0;
  kk := @s^.kk[0];
  tt := LongWord(kind);
  for i := 0 to 15 do begin
    ix := i and 3;
    iy := i shr 2;
    x := p^.x + ix;
    y := p^.y + iy;
    if p^.scalar then sub := 0 else sub := EtcSub(b^.col, ix, iy);
    d := 0;
    for c := 0 to nch - 1 do d := imax(d, Abs(q.rp[sub, np - 1, c] - q.rp[sub, 0, c]) shr sh);
    if d = 0 then rng := 0 else rng := imin(ilog(LongWord(d) shr 1), 7) + 1;
    hl := x > 0;
    ht := y > 0;
    haveNE := ht and ((ix < 3) or (iy = 0)) and (x + 1 < width);
    if hl then Get(cw, x - 1, y)
    else if ht then Get(cw, x, y - 1)
    else
      for c := 0 to 2 do cw[c] := p^.pp[i, c];
    if ht then Get(cn, x, y - 1) else cn := cw;
    if hl and ht then Get(cnw, x - 1, y - 1) else cnw := cn;
    if haveNE then Get(cne, x + 1, y - 1) else cne := cn;
    if x > 1 then Get(cw2, x - 2, y) else cw2 := cw;
    if y > 1 then Get(cn2, x, y - 2) else cn2 := cn;
    FillChar(mw, SizeOf(mw), 0);
    FillChar(mnb, SizeOf(mnb), 0);
    if hm then begin
      if hl then EtMipAt(p, x - 1, y, mw);
      if ht then EtMipAt(p, x, y - 1, mnb);
    end;
    lw := @xs^.lms[kind, Ord(hm), (x and 1) + 2 * (y and 1), 0, 0];
    FillChar(pr, SizeOf(pr), 0);
    for c := 0 to nch - 1 do begin
      pr[0, c] := cw[c];
      pr[1, c] := cn[c];
      pr[2, c] := SarLongint(cw[c] + cn[c] + 1, 1);
      pr[3, c] := iclamp(cw[c] + cn[c] - cnw[c], imin(cw[c], cn[c]), imax(cw[c], cn[c]));
      pr[4, c] := SarLongint(cw[c] * 3 + cn[c] * 2 + cnw[c] + cne[c] * 2 + 4, 3);
      pr[5, c] := iclamp(SarLongint(cw[c] * 2 - cw2[c] + cn[c] * 2 - cn2[c] + 1, 1), 0, full);
      if hm then begin
        m := p^.pp[i, c];
        pr[6, c] := m;
        acc := 0;
        cnt := 0;
        if ix <> 0 then begin
          Inc(acc, EtGet(p, p^.cur, x - 1, y, c) - p^.pp[i - 1, c]);
          Inc(cnt);
        end;
        if iy <> 0 then begin
          Inc(acc, EtGet(p, p^.cur, x, y - 1, c) - p^.pp[i - 4, c]);
          Inc(cnt);
        end;
        if cnt = 2 then acc := acc * 90 else if cnt <> 0 then acc := acc * 180 else acc := 0;
        pr[7, c] := iclamp(m + acc div 256, 0, full);
        f[c, 0] := cw[c] - m;
        f[c, 1] := cn[c] - m;
        if hl then f[c, 2] := cw[c] - mw[c] else f[c, 2] := 0;
        if ht then f[c, 3] := cn[c] - mnb[c] else f[c, 3] := 0;
        f[c, 4] := cnw[c] - m;
        f[c, 5] := cne[c] - m;
      end else begin
        m := pr[2, c];
        f[c, 0] := cw[c] - m;
        f[c, 1] := cn[c] - m;
        f[c, 2] := cnw[c] - m;
        f[c, 3] := cne[c] - m;
        f[c, 4] := cw2[c] - m;
        f[c, 5] := cn2[c] - m;
      end;
      acc := 0;
      for j := 0 to 5 do begin
        f[c, j] := SarLongint(f[c, j], sh);
        Inc(acc, lw[c * 6 + j] * f[c, j]);
      end;
      pr[8, c] := iclamp(m + SarLongint(acc + (32768 shr sh), 16 - sh), 0, full);
    end;
    act := 0;
    for c := 0 to nch - 1 do
      act := imax(act, (Abs(cw[c] - cnw[c]) + Abs(cn[c] - cnw[c]) + Abs(cne[c] - cn[c])) shr sh);
    act := imin(ilog(LongWord(act) shr 1), 7);
    sp := @xs^.se[kind + 4 * Ord(hm), rng * 8 + act, 0];
    for j := 0 to cNP - 1 do begin
      ok[j] := hm or ((j <> 6) and (j <> 7));
      be[j] := 0;
      dm[j] := 0;
      FillChar(pk[j], SizeOf(pk[j]), 0);
      if not ok[j] then Continue;
      if p^.scalar then begin
        mind := 1 shl 30;
        for r := 0 to np - 1 do begin
          dist[j, r] := Abs(q.rp[sub, r, 0] - pr[j, 0]) * 2;
          if dist[j, r] < mind then begin
            mind := dist[j, r];
            be[j] := r;
          end;
        end;
        dm[j] := mind;
      end else begin
        for c := 0 to 3 do key[c] := pr[j, c];
        {$ifdef PTA_SSE2}
        if s^.simd then begin
          DistSse2(@q.rp[sub, 0, 0], q.npal, @key[0], @dist[j, 0]);
          SqrtMinAsm(@dist[j, 0], np, @found[0]);
        end else
        {$endif}
        begin
          DistPlain(@q.rp[sub, 0, 0], q.npal, @key[0], @dist[j, 0]);
          SqrtMinPlain(@dist[j, 0], np, @found[0]);
        end;
        dm[j] := found[0];
        be[j] := found[1];
      end;
      found[0] := dm[j];
      found[1] := LongInt(LongWord(450 shl 10) div LongWord(imax(sp[j], 64)));
      {$ifdef PTA_SSE2}
      if s^.simd then ExpSumAsm(@dist[j, 0], np, @found[0], @pk[j, 0])
      else
      {$endif}
        ExpSumPlain(@dist[j, 0], np, @found[0], @pk[j, 0]);
      for r := np to 15 do pk[j, r + 1] := pk[j, np];     { transparent: no mass }
    end;
    { index neighbours, 16 = none }
    if ix <> 0 then L1 := b^.rank[i - 1] else if bL <> nil then L1 := bL^.rank[i + 3] else L1 := 16;
    if iy <> 0 then U1 := b^.rank[i - 4] else if bT <> nil then U1 := bT^.rank[i + 12] else U1 := 16;
    if (ix <> 0) and (iy <> 0) then D1 := b^.rank[i - 5] else D1 := 16;
    if i > 1 then h1 := b^.rank[i - 2] else h1 := 16;
    if i > 2 then h2 := b^.rank[i - 3] else h2 := 16;
    if hm then bm := LongWord(be[7]) + 1 else bm := 0;
    rr := LongWord(rng);
    { what the block's first half says about this pixel }
    xc1 := 0;
    xc2 := 0;
    if p^.first <> nil then begin
      v := SarLongint(EtPixAt(p^.cur, x, y)^.sc[0], 3);
      if hl then vl := SarLongint(EtPixAt(p^.cur, x - 1, y)^.sc[0], 3) else vl := v;
      if ht then vt := SarLongint(EtPixAt(p^.cur, x, y - 1)^.sc[0], 3) else vt := v;
      if not p^.scalar then begin
        if v = 0 then x1v := 1
        else if v < 128 then x1v := 2
        else if v < 255 then x1v := 3
        else x1v := 4;
      end else
        x1v := iclamp((v - vl) div 4, -3, 3) * 7 + iclamp((v - vt) div 4, -3, 3) + 40;
      xc1 := LongWord(x1v);
      xc2 := LongWord(p^.first^.rank[i]) + 1;
    end;
    tr := 0;
    if q.three then begin
      if hl then tr := tr or LongWord(Clear(x - 1, y));
      if ht then tr := tr or (LongWord(Clear(x, y - 1)) shl 1);
      if hl and ht then tr := tr or (LongWord(Clear(x - 1, y - 1)) shl 2);
      if haveNE then tr := tr or (LongWord(Clear(x + 1, y - 1)) shl 3);
    end;
    uq := LongWord((used and 1) or (((used shr (np - 1)) and 1) shl 1));
    { where each prediction falls on the palette axis, in quarter steps }
    FillChar(ax, SizeOf(ax), 0);
    l2 := 1;
    for c := 0 to nch - 1 do begin
      ax[c] := q.rp[sub, np - 1, c] - q.rp[sub, 0, c];
      Inc(l2, ax[c] * ax[c]);
    end;
    for j := 0 to cNP - 1 do begin
      t := 0;
      for c := 0 to nch - 1 do Inc(t, (pr[j, c] - q.rp[sub, 0, c]) * ax[c]);
      if ok[j] then o_[j] := LongWord(iclamp((t * (np - 1) * 4 + (l2 shr 1)) div l2, -4, (np - 1) * 4 + 4) + 8)
      else o_[j] := 0;
    end;
    LU := Hsh(L1, U1);
    if p^.scalar then shape := LongWord(b^.eac.table + 16 * imin(b^.eac.mult, 15))
    else shape := LongWord(b^.col.mode + 8 * b^.col.table[sub]);
    kk[0] := Hsh(Hsh(o_[8], rr), xc1);
    kk[1] := Hsh(h1, Hsh(L1, h2));
    kk[2] := Hsh(Hsh(LU, uq), Hsh(D1, LongWord(i)));
    kk[3] := Hsh(Hsh(LongWord(be[8]), bm), Hsh(LU, tr));
    if bm <> 0 then ob := o_[7] else ob := 0;
    kk[4] := Hsh(Hsh(o_[0], o_[1]), Hsh(ob, rr));
    { the base colour is near the mean of the pixels, so the ranks so far say what is left }
    if p^.scalar then ob := LongWord(b^.eac.table) else ob := LongWord(b^.col.mode);
    kk[5] := Hsh(Hsh(Hsh(LongWord(iclamp(bal[sub], -12, 12) + 16), LongWord(seen[sub] + 32 * q.nb)), o_[8]), ob);
    kk[6] := Hsh(o_[3], Hsh(LU, xc2));
    if p^.scalar then ob := o_[8] else ob := LongWord(be[8] * 16 + be[0]);
    kk[7] := Hsh(shape, ob);
    kk[8] := Hsh(Hsh(o_[4], rr), xc2);
    kk[9] := Hsh(Hsh(LongWord(be[8]), LongWord(be[0])), Hsh(LongWord(be[1]), rr));
    kk[10] := Hsh(Hsh(bm, xc1), rr * 8 + LongWord(imin(ilog(LongWord(dm[7]) shr 4), 7)) + 64 * xc2);
    kk[11] := Hsh(Hsh(o_[2], o_[5]), Hsh(uq, LongWord(i + 16 * Ord(i > 11))));
    if p^.scalar then stored := b^.eac.idx[i] else stored := b^.col.idx[i];
    coded := 0;
    pre := 0;
    node := 1;
    if not s^.dec then
      for r := 0 to q.npal - 1 do
        if q.ord_[sub, r] = stored then coded := r;
    SetBuckets(s, 12, Hsh(3000 + tt, LongWord(q.nb + 8 * Ord(q.three))), 32);
    if q.three then begin                       { first: transparent (rank 3) or not }
      for j := 0 to cNN - 1 do s^.nu[j] := 0;
      yb := CodeBit(s, Ord(coded = 3), 0, 2048 + tr, 2070 + tr, LongWord(2090 + i), 120);
      if yb <> 0 then pre := 3;
    end;
    if not (q.three and (pre = 3)) then
      for fb := q.nb - 1 downto 0 do begin
        lo := pre;
        me := lo + (1 shl fb);
        hi := lo + (2 shl fb);
        for j := 0 to cNN - 1 do s^.nu[j] := 0;
        for j := 0 to cNP - 1 do begin
          if not ok[j] then Continue;
          a := pk[j, me] - pk[j, lo];
          z := pk[j, hi] - pk[j, me];
          s^.nu[j] := iclamp(lnq8(LongWord(z) + 1) - lnq8(LongWord(a) + 1), -2047, 2047);
        end;
        if q.three and (me >= 3) then yb := 0   { rank 3 is excluded already }
        else
          yb := CodeBit(s, (coded shr fb) and 1, LongWord(node),
                        tt * 32 + LongWord(node and 31),
                        128 + rr * 32 + LongWord(node and 15) + LongWord(Ord(hm) * 16) + tt * 288,
                        LongWord(1280 + i * 16 + (node and 15) + Ord(hm) * 256 + Ord(q.nb > 2) * 512),
                        64 + tt * 8 + LongWord(imin(fb, 3)));
        node := node * 2 + yb;
        Inc(pre, yb shl fb);
      end;
    b^.rank[i] := pre;
    if not (q.three and (pre = 3)) then Inc(bal[sub], 2 * pre - (q.np - 1));
    Inc(seen[sub]);
    used := used or (1 shl pre);
    cp := EtPixAt(p^.cur, x, y);
    if p^.scalar then begin
      b^.eac.idx[i] := q.ord_[sub, pre];
      cp^.sc[p^.chan] := q.rp[sub, pre, 0];
    end else begin
      b^.col.idx[i] := q.ord_[sub, pre];
      for c := 0 to 2 do cp^.rgb[c] := Byte(q.rp[sub, pre, c]);
      if q.three and (pre = 3) then cp^.rgb[3] := 0 else cp^.rgb[3] := 255;
    end;
    { adapt the predictors to the decoded pixel }
    if q.three and (pre = 3) then Continue;
    for j := 0 to cNP - 1 do begin
      if not ok[j] then Continue;
      target := (dist[j, pre] - SarLongint(dm[j], 1)) * 16;
      sp[j] := sp[j] + SarLongint((target - sp[j]) * 5, 8);
    end;
    for c := 0 to nch - 1 do begin
      er := SarLongint(q.rp[sub, pre, c] - pr[8, c], sh);
      norm := 64;
      for j := 0 to 5 do Inc(norm, f[c, j] * f[c, j]);
      shf := ilog(LongWord(norm));
      for j := 0 to 5 do begin
        o1 := c * 6 + j;
        lw[o1] := iclamp(lw[o1] + SarLongint(er * f[c, j] * 1024, shf), -262144, 262144);
      end;
    end;
  end;
end;

{ ---- colour parameters ---- }

{ the ranks of a half block that was not coded pixel by pixel }
procedure EtSetRanks(p: PEtPlane; b: PEtHalf);
var q: TEtPal; i, r, sub, st: LongInt;
begin
  EtMakePalette(p, b, q);
  for i := 0 to 15 do begin
    if p^.scalar then begin
      sub := 0;
      st := b^.eac.idx[i];
    end else begin
      sub := EtcSub(b^.col, i and 3, i shr 2);
      st := b^.col.idx[i];
      if b^.col.mode = EM_PLANAR then begin
        b^.rank[i] := 16;
        Continue;
      end;
    end;
    for r := 0 to q.npal - 1 do
      if q.ord_[sub, r] = st then b^.rank[i] := r;
  end;
end;

procedure EtSetBases(b: PEtHalf);
var e, c: LongInt; v: TEtCol3;
begin
  for e := 0 to 2 do begin
    EtcColBase(b^.col, e, v);
    for c := 0 to 2 do b^.e[e, c] := v[c] * 16;
  end;
end;

{ mean of the predicted pixels of a subblock, Q4 }
procedure EtSubMean(p: PEtPlane; flip, sub: LongInt; out m: TEtCol3);
var x, y, c, h: LongInt;
begin
  FillChar(m, SizeOf(m), 0);
  for y := 0 to 3 do
    for x := 0 to 3 do begin
      if flip <> 0 then h := y shr 1 else h := x shr 1;
      if h = sub then
        for c := 0 to 2 do Inc(m[c], p^.pp[y * 4 + x, c]);
    end;
  for c := 0 to 2 do m[c] := m[c] * 2;       { 8 pixels, Q4 }
end;

{ mean of the decoded border pixels next to a subblock; -1 if there is none }
function EtBorderMean(p: PEtPlane; flip, sub: LongInt; above: Boolean; c: LongInt): LongInt;
var sum, n, x, y: LongInt;
begin
  sum := 0;
  n := 0;
  if above then begin
    if p^.y = 0 then Exit(-1);
    for x := 0 to 3 do
      if (flip <> 0) or ((x shr 1) = sub) then begin
        Inc(sum, EtGet(p, p^.cur, p^.x + x, p^.y - 1, c));
        Inc(n);
      end;
  end else begin
    if p^.x = 0 then Exit(-1);
    for y := 0 to 3 do
      if (flip = 0) or ((y shr 1) = sub) then begin
        Inc(sum, EtGet(p, p^.cur, p^.x - 1, p^.y + y, c));
        Inc(n);
      end;
  end;
  Result := sum * 16 div n;
end;

function EtLuma(const v: TEtCol3): LongInt; inline;
begin
  Result := SarLongint(v[0] + 2 * v[1] + v[2], 2);
end;

function EtPixLuma(p: PEtPlane; i: LongInt): LongInt; inline;
begin
  Result := SarLongint(p^.pp[i, 0] + 2 * p^.pp[i, 1] + p^.pp[i, 2], 2);
end;

function EtSpread(p: PEtPlane; flip, sub: LongInt): LongInt;
var x, y, h, mn, mx, l: LongInt;
begin
  mn := 255;
  mx := 0;
  for y := 0 to 3 do
    for x := 0 to 3 do begin
      if flip <> 0 then h := y shr 1 else h := x shr 1;
      if (sub < 0) or (h = sub) then begin
        l := EtPixLuma(p, y * 4 + x);
        mn := imin(mn, l);
        mx := imax(mx, l);
      end;
    end;
  Result := mx - mn;
end;

function Q8Of(q4: LongInt): LongInt; inline;
begin
  Result := iclamp(q4, 0, 4080);
end;

function EtAct(p: PEtPlane): LongInt;
begin
  Result := imin(ilog(LongWord(EtSpread(p, 0, -1))), 7) + 8 * Ord(p^.hm);
end;

procedure EtNoMu(out mu: TDirect);
var j: LongInt;
begin
  for j := 0 to cNN - 1 do mu[j] := -1;
end;

{ one stored colour channel with the usual contexts }
procedure EtChannel(s: PState; xs: PEtx; var v: LongInt; n, kind, e, k, act: LongInt; var mu: TDirect;
                    lo, hi: LongInt; extra: LongWord);
const PICK: array[0..3] of LongInt = (0, 4, 7, 9);
var c, j, i, id: LongInt; qv: array[0..3] of LongWord; ctx: LongWord;
begin
  c := ETC_CORD[k];
  for j := 0 to cNN - 1 do
    if mu[j] >= 0 then mu[j] := Q8Of(mu[j]);
  for i := 0 to 3 do
    if mu[PICK[i]] < 0 then qv[i] := 99 else qv[i] := LongWord(mu[PICK[i]] shl n) shr 12;
  id := kind * 9 + e * 3 + k;
  ctx := LongWord(kind * 16 + e * 4 + k);
  EtK(s, [Hsh(ctx, extra), Hsh(ctx, qv[0]), Hsh(ctx, qv[1]), Hsh(ctx, Hsh(qv[0], qv[2])), Hsh(ctx, qv[2]),
    Hsh(ctx, Hsh(qv[3], extra)), Hsh(ctx, Hsh(qv[0], qv[1])), Hsh(ctx, Hsh(qv[1], qv[2])),
    Hsh(ctx, Hsh(qv[0], extra)), Hsh(LongWord(c), qv[0]), Hsh(LongWord(c), qv[2] + 256 * qv[3]),
    Hsh(ctx, Hsh(qv[3], qv[1]))]);
  v := EtcValue(s, v, n, @xs^.esc[id mod 24, e and 1, k, 0], mu, id mod 24, k, act, lo, hi);
end;

{ individual and differential: predictions for each channel of a base colour
  from the block's predicted mean and its surroundings }
procedure EtBasesSub(s: PState; xs: PEtx; p: PEtPlane; b: PEtHalf);
var
  diff: Boolean;
  flip, n, act, e, k, c, c0, err, corr, bl, bt, lo, hi, g: LongInt;
  sm, got: array[0..1] of TEtCol3;
  mu: TDirect;
  TLf: PEtHalf;
  prev, extra, first: LongWord;
begin
  diff := b^.col.mode = EM_DIFF;
  flip := b^.col.flip;
  if diff then n := 5 else n := 4;
  EtSubMean(p, flip, 0, sm[0]);
  EtSubMean(p, flip, 1, sm[1]);
  FillChar(got, SizeOf(got), 0);
  act := EtAct(p);
  TLf := p^.tl;
  g := ETC_CORD[0];
  for e := 0 to 1 do begin
    err := 0;                                   { actual minus predicted, previous channel }
    for k := 0 to 2 do begin
      c := ETC_CORD[k];
      corr := err;
      EtNoMu(mu);
      bl := EtBorderMean(p, flip, e, False, c);
      bt := EtBorderMean(p, flip, e, True, c);
      mu[0] := Q8Of(sm[e, c] + corr);
      mu[1] := sm[e, c];
      if bl >= 0 then mu[2] := Q8Of(bl + corr);
      if bt >= 0 then mu[3] := Q8Of(bt + corr);
      if p^.left <> nil then mu[4] := p^.left^.e[Ord(p^.left^.col.mode <= EM_DIFF), c];
      if p^.top <> nil then mu[5] := p^.top^.e[Ord(p^.top^.col.mode <= EM_DIFF), c];
      if e <> 0 then begin
        mu[6] := got[0, c];
        mu[7] := Q8Of(got[0, c] + sm[1, c] - sm[0, c]);
        if k <> 0 then
          mu[9] := Q8Of(got[0, c] + sm[1, c] - sm[0, c] + ((got[1, g] - got[0, g]) - (sm[1, g] - sm[0, g])))
        else
          mu[9] := Q8Of(got[0, c] + sm[1, c] - sm[0, c]);
        if k <> 0 then mu[10] := Q8Of(got[0, c] + got[1, g] - got[0, g]);
      end else begin
        if (p^.left <> nil) and (p^.top <> nil) and (TLf <> nil) then
          mu[6] := Q8Of(p^.left^.e[0, c] + p^.top^.e[0, c] - TLf^.e[0, c]);
        if p^.left <> nil then mu[7] := Q8Of(p^.left^.e[0, c] + corr);
        if p^.top <> nil then mu[9] := Q8Of(p^.top^.e[0, c] + corr);
        if p^.tr <> nil then mu[10] := p^.tr^.e[0, c];
      end;
      if (p^.left <> nil) and (p^.top <> nil) then mu[8] := (p^.left^.e[0, c] + p^.top^.e[0, c]) div 2;
      lo := 0;
      hi := (1 shl n) - 1;
      if diff and (e <> 0) then begin
        c0 := b^.col.col[0, c];
        lo := imax(0, c0 - 4);
        hi := imin(31, c0 + 3);
      end;
      if k <> 0 then begin
        prev := LongWord(b^.col.col[e, ETC_CORD[k - 1]]);
        if e <> 0 then prev := prev - LongWord(b^.col.col[0, ETC_CORD[k - 1]]);
        prev := prev + 64;
      end else if e <> 0 then
        prev := LongWord(b^.col.col[0, c] + 1)
      else
        prev := 0;
      if e <> 0 then first := LongWord(b^.col.col[0, c] + 100) else first := 0;
      extra := Hsh(prev, first);
      EtChannel(s, xs, b^.col.col[e, c], n, Ord(diff), e, k, act, mu, lo, hi, extra);
      if diff then got[e, c] := Ext5(b^.col.col[e, c]) * 16 else got[e, c] := Ext4(b^.col.col[e, c]) * 16;
      err := got[e, c] - sm[e, c];
    end;
  end;
end;

{ T and H: two colours, from two clusters of the predicted pixels split at
  their mean luma }
procedure EtBasesTH(s: PState; xs: PEtx; p: PEtPlane; b: PEtHalf);
var
  cl: array[0..1] of TEtCol3;
  got: array[0..1] of TEtCol3;
  cnt: array[0..1] of LongInt;
  mean, i, h, c, act, e, k, g, err, err2, bl, bt: LongInt;
  hMode: Boolean;
  Lf, Tp: PEtHalf;
  mu: TDirect;
  prev, extra, first: LongWord;
begin
  FillChar(cl, SizeOf(cl), 0);
  FillChar(got, SizeOf(got), 0);
  cnt[0] := 0;
  cnt[1] := 0;
  mean := 0;
  for i := 0 to 15 do Inc(mean, EtPixLuma(p, i));
  for i := 0 to 15 do begin
    h := Ord(EtPixLuma(p, i) * 16 > mean);
    Inc(cnt[h]);
    for c := 0 to 2 do Inc(cl[h, c], p^.pp[i, c]);
  end;
  for h := 0 to 1 do
    for c := 0 to 2 do
      if cnt[h] <> 0 then cl[h, c] := cl[h, c] * 16 div cnt[h]
      else cl[h, c] := (cl[1 - h, c] * 16) div imax(cnt[1 - h], 1);
  act := EtAct(p);
  hMode := b^.col.mode = EM_H;
  Lf := p^.left;
  Tp := p^.top;
  g := ETC_CORD[0];
  for e := 0 to 1 do begin
    err := 0;
    err2 := 0;
    for k := 0 to 2 do begin
      c := ETC_CORD[k];
      EtNoMu(mu);
      bl := EtBorderMean(p, 0, 0, False, c);
      bt := EtBorderMean(p, 1, 0, True, c);
      mu[0] := Q8Of(cl[e, c] + err);
      mu[1] := Q8Of(cl[1 - e, c] + err2);
      mu[2] := cl[e, c];
      mu[3] := cl[1 - e, c];
      if Lf <> nil then mu[4] := Lf^.e[e, c];
      if Tp <> nil then mu[5] := Tp^.e[e, c];
      if Lf <> nil then mu[6] := Lf^.e[1 - e, c];
      if bl >= 0 then mu[7] := bl;
      if bt >= 0 then mu[8] := bt;
      if e <> 0 then begin
        mu[9] := got[0, c];
        if k <> 0 then mu[10] := Q8Of(got[0, c] + got[1, g] - got[0, g]);
      end else if Tp <> nil then
        mu[9] := Tp^.e[1, c];
      if k <> 0 then prev := LongWord(b^.col.col[e, ETC_CORD[k - 1]] + 1) else prev := 0;
      if e <> 0 then first := LongWord(b^.col.col[0, c] + 100) else first := 0;
      extra := Hsh(prev, first);
      EtChannel(s, xs, b^.col.col[e, c], 4, 2 + Ord(hMode), e, k, act, mu, 0, 15, extra);
      got[e, c] := Ext4(b^.col.col[e, c]) * 16;
      err := got[e, c] - cl[e, c];
      err2 := got[e, c] - cl[1 - e, c];
    end;
  end;
end;

{ planar: a plane fitted to the predicted pixels gives O, H and V }
procedure EtBasesPlanar(s: PState; xs: PEtx; p: PEtPlane; b: PEtHalf);
var
  fit, got: array[0..2] of TEtCol3;
  c, sum, gx, gy, x, y, v, act, e, k, n, g, err, corr, a, z: LongInt;
  Lf, Tp: PEtHalf;
  mu: TDirect;
  prev, extra, first: LongWord;
begin
  FillChar(got, SizeOf(got), 0);
  for c := 0 to 2 do begin
    sum := 0;
    gx := 0;
    gy := 0;
    for y := 0 to 3 do
      for x := 0 to 3 do begin
        v := p^.pp[y * 4 + x, c];
        Inc(sum, v);
        Inc(gx, (2 * x - 3) * v);
        Inc(gy, (2 * y - 3) * v);
      end;
    { slopes per pixel are gx/40 and gy/40 }
    fit[0, c] := sum - (gx * 3) div 5 - (gy * 3) div 5;
    fit[1, c] := fit[0, c] + (gx * 8) div 5;
    fit[2, c] := fit[0, c] + (gy * 8) div 5;
  end;
  act := EtAct(p);
  Lf := p^.left;
  Tp := p^.top;
  g := ETC_CORD[0];
  for e := 0 to 2 do begin
    err := 0;
    for k := 0 to 2 do begin
      c := ETC_CORD[k];
      if c = 1 then n := 7 else n := 6;
      corr := err;
      EtNoMu(mu);
      mu[0] := Q8Of(fit[e, c] + corr);
      mu[1] := Q8Of(fit[e, c]);
      { the decoded neighbours of the corner the colour stands for }
      if e = 0 then begin
        if p^.x <> 0 then mu[2] := Q8Of(EtGet(p, p^.cur, p^.x - 1, p^.y, c) * 16 + corr);
        if p^.y <> 0 then mu[3] := Q8Of(EtGet(p, p^.cur, p^.x, p^.y - 1, c) * 16 + corr);
        if (Lf <> nil) and (Lf^.col.mode = EM_PLANAR) then mu[4] := Lf^.e[1, c];
        if (Tp <> nil) and (Tp^.col.mode = EM_PLANAR) then mu[5] := Tp^.e[2, c];
      end else if e = 1 then begin
        if p^.y <> 0 then begin
          a := EtGet(p, p^.cur, p^.x + 3, p^.y - 1, c);
          z := EtGet(p, p^.cur, p^.x, p^.y - 1, c);
          mu[2] := Q8Of((a + (a - z) div 3) * 16 + corr);
          mu[3] := Q8Of(got[0, c] + (a - z) * 64 div 3);
        end;
        if (Tp <> nil) and (Tp^.col.mode = EM_PLANAR) then mu[4] := Q8Of(got[0, c] + Tp^.e[1, c] - Tp^.e[0, c]);
        mu[5] := got[0, c];
      end else begin
        if p^.x <> 0 then begin
          a := EtGet(p, p^.cur, p^.x - 1, p^.y + 3, c);
          z := EtGet(p, p^.cur, p^.x - 1, p^.y, c);
          mu[2] := Q8Of((a + (a - z) div 3) * 16 + corr);
          mu[3] := Q8Of(got[0, c] + (a - z) * 64 div 3);
        end;
        if (Lf <> nil) and (Lf^.col.mode = EM_PLANAR) then mu[4] := Q8Of(got[0, c] + Lf^.e[2, c] - Lf^.e[0, c]);
        mu[5] := got[0, c];
        mu[10] := Q8Of(got[0, c] + got[1, c] - got[0, c]);
      end;
      if e <> 0 then begin
        v := got[0, c] + fit[e, c] - fit[0, c];
        if k <> 0 then Inc(v, (got[e, g] - got[0, g]) - (fit[e, g] - fit[0, g]));
        mu[6] := Q8Of(v);
      end;
      if Lf <> nil then begin
        if Lf^.col.mode = EM_PLANAR then mu[7] := Lf^.e[1, c] else mu[7] := Lf^.e[Ord(Lf^.col.mode <= EM_DIFF), c];
      end;
      if Tp <> nil then begin
        if Tp^.col.mode = EM_PLANAR then mu[8] := Tp^.e[2, c] else mu[8] := Tp^.e[Ord(Tp^.col.mode <= EM_DIFF), c];
      end;
      if k <> 0 then mu[9] := Q8Of(fit[e, c] + (got[e, ETC_CORD[k - 1]] - fit[e, ETC_CORD[k - 1]]));
      if k <> 0 then prev := LongWord(b^.col.col[e, ETC_CORD[k - 1]] + 1) else prev := 0;
      if e <> 0 then first := LongWord(b^.col.col[0, c] + 200) else first := 0;
      extra := Hsh(prev, first);
      EtChannel(s, xs, b^.col.col[e, c], n, 4, e, k, act, mu, 0, (1 shl n) - 1, extra);
      if c = 1 then got[e, c] := Ext7(b^.col.col[e, c]) * 16 else got[e, c] := Ext6(b^.col.col[e, c]) * 16;
      err := got[e, c] - fit[e, c];
    end;
  end;
end;

procedure EtColour(s: PState; xs: PEtx; p: PEtPlane; b: PEtHalf);
var
  Lf, Tp: PEtHalf;
  lm, tm, hm, sp, fl, na, pa, a, bb, c_, d_, mode, e, i, s0, s1, sg, spr, off, dv, n: LongInt;
  qs, lt, tt, prev, dl, qo, ld, ord_: LongWord;
  c0, c1, sm, vv: TEtCol3;
  g: PEtLevel;

  function Flat(x: LongInt): LongInt;
  begin
    Result := iclamp(ilog(LongWord(x)), 0, 6);
  end;

begin
  Lf := p^.left;
  Tp := p^.top;
  if Lf <> nil then lm := Lf^.col.mode else lm := 5;
  if Tp <> nil then tm := Tp^.col.mode else tm := 5;
  hm := Ord(p^.hm);
  sp := imin(ilog(LongWord(EtSpread(p, 0, -1))), 8);
  { flatness of the two orientations, from the predicted pixels }
  s0 := EtSpread(p, 0, 0) + EtSpread(p, 0, 1);
  s1 := EtSpread(p, 1, 0) + EtSpread(p, 1, 1);
  if s0 < s1 then sg := -1 else sg := 1;
  fl := Flat(Abs(s0 - s1)) * sg + 8;
  if p^.punch then begin
    na := 0;
    for i := 0 to 3 do begin
      if (p^.x <> 0) and (EtPixAt(p^.cur, p^.x - 1, p^.y + i)^.rgb[3] = 0) then na := na or 1;
      if (p^.y <> 0) and (EtPixAt(p^.cur, p^.x + i, p^.y - 1)^.rgb[3] = 0) then na := na or 2;
    end;
    pa := 2;
    if p^.hm then begin
      pa := 0;
      g := p^.par;
      for i := 0 to 15 do
        if EtPixAt(g, imin(2 * (p^.x + (i and 3)), g^.xm), imin(2 * (p^.y + i div 4), g^.ym))^.rgb[3] = 0 then pa := 1;
    end;
    if Lf <> nil then a := Lf^.col.opq else a := 2;
    if Tp <> nil then bb := Tp^.col.opq else bb := 2;
    EtK(s, [Hsh(na, pa), Hsh(a, bb), Hsh(na, lm)]);
    b^.col.opq := EtcField(s, b^.col.opq, 1, 4);
  end;
  if p^.punch then a := b^.col.opq else a := 2;
  if p^.tl <> nil then c_ := p^.tl^.col.mode else c_ := 5;
  if p^.tr <> nil then d_ := p^.tr^.col.mode else d_ := 5;
  EtK(s, [Hsh(lm, tm), Hsh(sp, hm), Hsh(lm, sp), Hsh(tm, sp), Hsh(a, lm), Hsh(c_, d_)]);
  b^.col.mode := EtcField(s, b^.col.mode, 3, 5);
  if b^.col.mode > 4 then begin
    s^.bad := True;
    b^.col.mode := EM_DIFF;
  end;
  if not p^.punch then b^.col.opq := Ord(b^.col.mode <> EM_IND);
  if p^.punch and (b^.col.mode = EM_IND) then begin
    s^.bad := True;
    b^.col.mode := EM_DIFF;
  end;
  mode := b^.col.mode;
  if mode <= EM_DIFF then begin
    if Lf <> nil then a := Lf^.col.flip else a := 2;
    if Tp <> nil then bb := Tp^.col.flip else bb := 2;
    EtK(s, [Hsh(fl, hm), Hsh(a, bb), Hsh(fl, a), Hsh(fl, bb), Hsh(mode, fl)]);
    b^.col.flip := EtcField(s, b^.col.flip, 1, 6);
    EtBasesSub(s, xs, p, b);
    EtcColBase(b^.col, 0, c0);
    EtcColBase(b^.col, 1, c1);
    for e := 0 to 1 do begin
      spr := EtSpread(p, b^.col.flip, e);
      if spr < 8 then qs := spr
      else qs := 4 * ilog(LongWord(spr)) + ((spr shr (ilog(LongWord(spr)) - 3)) and 3);
      lt := 8;
      tt := 8;
      if (Lf <> nil) and (Lf^.col.mode <= EM_DIFF) then lt := Lf^.col.table[1];
      if (Tp <> nil) and (Tp^.col.mode <= EM_DIFF) then tt := Tp^.col.table[1];
      if e <> 0 then prev := b^.col.table[0] else prev := 8;
      dl := imin(ilog(LongWord(Abs(EtLuma(c0) - EtLuma(c1)))), 8);
      EtSubMean(p, b^.col.flip, e, sm);
      if e <> 0 then vv := c1 else vv := c0;
      off := EtLuma(vv) - SarLongint(EtLuma(sm), 4);
      if off < 0 then sg := -1 else sg := 1;
      qo := LongWord(imin(ilog(LongWord(Abs(off))), 7) * sg + 8);
      EtK(s, [Hsh(qs, hm), Hsh(prev, qs), Hsh(lt, tt), Hsh(qs, lt), Hsh(qs, tt), Hsh(prev, dl), Hsh(qs, qo),
        Hsh(prev, Hsh(lt, tt)), Hsh(mode, qs), Hsh(dl, qo), Hsh(LongWord(SarLongint(EtLuma(vv), 4)), prev),
        Hsh(qs, dl)]);
      b^.col.table[e] := EtcField(s, b^.col.table[e], 3, 7);
    end;
  end else if (mode = EM_T) or (mode = EM_H) then begin
    EtBasesTH(s, xs, p, b);
    EtcColBase(b^.col, 0, c0);
    EtcColBase(b^.col, 1, c1);
    dl := imin(ilog(LongWord(Abs(EtLuma(c0) - EtLuma(c1)))), 8);
    ord_ := Ord(((c0[0] shl 16) or (c0[1] shl 8) or c0[2]) >= ((c1[0] shl 16) or (c1[1] shl 8) or c1[2]));
    ld := 16;
    if (Lf <> nil) and ((Lf^.col.mode = EM_T) or (Lf^.col.mode = EM_H)) then ld := Lf^.col.da * 4 + Lf^.col.db;
    EtK(s, [Hsh(mode, sp), Hsh(dl, ord_), Hsh(sp, ord_), Hsh(ld, mode), Hsh(sp, dl)]);
    dv := EtcField(s, b^.col.da * 2 + b^.col.db, 3, 8);
    if mode = EM_T then b^.col.da := dv shr 1 else b^.col.da := (dv shr 1) and 1;
    b^.col.db := dv and 1;
    if (mode = EM_H) and (dv > 3) then s^.bad := True;
  end else
    EtBasesPlanar(s, xs, p, b);
  n := EtcFree(mode);
  if n <> 0 then begin
    a := 64;
    bb := 64;
    if (Lf <> nil) and (Lf^.col.mode = mode) then a := Lf^.col.fr;
    if (Tp <> nil) and (Tp^.col.mode = mode) then bb := Tp^.col.fr;
    EtK(s, [LongWord(mode), Hsh(mode, a), Hsh(mode, bb)]);
    b^.col.fr := EtcField(s, b^.col.fr, n, 9);
  end;
  EtSetBases(b);
end;

{ ---- EAC parameters ---- }

procedure EtEac(s: PState; xs: PEtx; p: PEtPlane; b: PEtHalf);
var
  Lf, Tp, TLf: PEtHalf;
  mn, mx, sum, i, v, rng, flip, loM, hiM, step, mid, mean, act, bs: LongInt;
  qs, lmu, tmu, lt, tt, hm, ek, fm, ft, mu_, q0, q2, q3, tm: LongWord;
  mu: TDirect;
begin
  Lf := p^.left;
  Tp := p^.top;
  TLf := p^.tl;
  mn := 2047;
  mx := 0;
  sum := 0;
  for i := 0 to 15 do begin
    v := p^.pp[i, 0];
    mn := imin(mn, v);
    mx := imax(mx, v);
    Inc(sum, v);
  end;
  rng := SarLongint(mx - mn, 3);                 { predicted range, 8-bit units }
  if rng < 0 then rng := 0;
  if rng < 8 then qs := rng
  else qs := 4 * ilog(LongWord(rng)) + ((rng shr (ilog(LongWord(rng)) - 3)) and 3);
  lmu := 16;
  tmu := 16;
  lt := 16;
  tt := 16;
  fm := 16;
  ft := 16;
  if Lf <> nil then begin lmu := Lf^.eac.mult; lt := Lf^.eac.table; end;
  if Tp <> nil then begin tmu := Tp^.eac.mult; tt := Tp^.eac.table; end;
  if p^.first <> nil then begin fm := p^.first^.eac.mult; ft := p^.first^.eac.table; end;
  hm := Ord(p^.hm);
  ek := p^.ekind;
  EtK(s, [Hsh(qs, hm), Hsh(lmu, tmu), Hsh(qs, lmu), Hsh(qs, tmu), Hsh(ek, qs), Hsh(fm, qs), Hsh(lt, lmu),
    Hsh(tt, tmu)]);
  b^.eac.mult := EtcField(s, b^.eac.mult, 4, 10);
  mu_ := b^.eac.mult;
  EtK(s, [Hsh(mu_, qs), Hsh(lt, tt), Hsh(mu_, lt), Hsh(mu_, tt), Hsh(qs, ek), Hsh(ft, mu_), Hsh(lt, Hsh(mu_, qs)),
    Hsh(qs, lmu * 17 + mu_), Hsh(mu_, hm)]);
  b^.eac.table := EtcField(s, b^.eac.table, 4, 11);
  { base: in the 8-bit domain of the stored field (signed: offset by 128) }
  if p^.ekind = EK_R11S then flip := 128 else flip := 0;
  loM := EAC_MOD[b^.eac.table, 3];
  hiM := EAC_MOD[b^.eac.table, 7];
  step := b^.eac.mult;                           { modifier units in 8-bit values }
  mid := (mx + mn) - (loM + hiM) * step * 8;     { Q4 of an 8-bit value }
  mean := sum div 8;                             { Q4 }
  EtNoMu(mu);
  mu[0] := Q8Of(mid);
  mu[1] := Q8Of(mean);
  if Lf <> nil then mu[2] := (Lf^.eac.base xor flip) * 16;
  if Tp <> nil then mu[3] := (Tp^.eac.base xor flip) * 16;
  if (Lf <> nil) and (Tp <> nil) and (TLf <> nil) then
    mu[4] := Q8Of(((Lf^.eac.base xor flip) + (Tp^.eac.base xor flip) - (TLf^.eac.base xor flip)) * 16);
  if p^.tr <> nil then mu[5] := (p^.tr^.eac.base xor flip) * 16;
  mu[6] := Q8Of(mn * 2 - loM * step * 16);
  mu[7] := Q8Of(mx * 2 - hiM * step * 16);
  if p^.first <> nil then mu[8] := (p^.first^.eac.base xor flip) * 16;
  q0 := mu[0] shr 4;
  q2 := 999;
  q3 := 999;
  if mu[2] >= 0 then q2 := mu[2] shr 4;
  if mu[3] >= 0 then q3 := mu[3] shr 4;
  tm := b^.eac.table + 16 * b^.eac.mult;
  EtK(s, [Hsh(q0, ek), Hsh(tm, hm), Hsh(q0, tm), Hsh(q2, q3), Hsh(q2, tm), Hsh(q3, tm), Hsh(q0, q2), Hsh(q0, q3),
    Hsh(LongWord(SarLongint(mn, 3)), LongWord(SarLongint(mx, 3))), Hsh(qs, tm), Hsh(q0 shr 2, tm), Hsh(q2, q0 shr 3)]);
  act := imin(ilog(LongWord(rng)), 7) + 8 * Ord(p^.hm);
  bs := b^.eac.base xor flip;
  bs := EtcValue(s, bs, 8, @xs^.esc[20 + p^.ekind, 0, 0, 0], mu, 20 + p^.ekind, 0, act, 0, 255);
  b^.eac.base := bs xor flip;
end;

{ ---- half blocks ---- }

procedure EtParseHalf(p: PEtPlane; src: PByte; b: PEtHalf);
begin
  Move(src^, b^.raw[0], 8);
  if p^.scalar then EtcEacUnpack(src, b^.eac)
  else begin
    EtcColUnpack(src, p^.punch, b^.col);
    EtSetBases(b);
  end;
end;

function EtLe32(p: PByte): LongWord; inline;
begin
  Result := (LongWord(p[0]) shl 24) or (LongWord(p[1]) shl 16) or (LongWord(p[2]) shl 8) or p[3];
end;

{ the hash of eight bytes: of the low and the high half of their big endian value }
function EtHash8(p: PByte): LongWord; inline;
begin
  Result := Hsh(EtLe32(p + 4), EtLe32(p));
end;

function EtSame(a, b: PByte): Boolean; inline;
begin
  Result := CompareByte(a^, b^, 8) = 0;
end;

{ one half block; data: its 8 bytes (read when coding, written when decoding) }
procedure EtcHalf(s: PState; xs: PEtx; p: PEtPlane; plane: LongInt; b: PEtHalf; data: PByte);
var
  Lf, Tp: PEtHalf;
  ml, mt, mp: PDictEntry;
  cand, far, both: PByte;
  tries: array[0..4] of PByte;
  st, eqLT, pm, tk, cnt, hkey, md, ss, agree, v: LongWord;
  r, u, rep, i: LongInt;
  dup: Boolean;
begin
  FillChar(b^, SizeOf(TEtHalf), 0);
  if not s^.dec then EtParseHalf(p, data, b);
  Lf := p^.left;
  Tp := p^.top;
  ml := nil;
  mt := nil;
  mp := nil;
  cand := nil;
  far := nil;
  both := nil;
  if Lf <> nil then ml := @xs^.dict[plane, 0, EtHash8(@Lf^.raw[0]) shr (32 - BK_DICT_LOG)];
  if Tp <> nil then mt := @xs^.dict[plane, 1, EtHash8(@Tp^.raw[0]) shr (32 - BK_DICT_LOG)];
  if (ml <> nil) and (ml^[0] <> 0) then cand := @ml^[1]
  else if (mt <> nil) and (mt^[0] <> 0) then cand := @mt^[1];
  st := 4;
  if Lf <> nil then st := Lf^.rep;
  st := st * 8;
  if Tp <> nil then st := st + LongWord(Tp^.rep) else st := st + 4;
  eqLT := 2;
  if (Lf <> nil) and (Tp <> nil) then eqLT := Ord(EtSame(@Lf^.raw[0], @Tp^.raw[0]));
  pm := 0;
  if p^.first <> nil then pm := p^.first^.rep + 1;
  tk := LongWord(Ord(p^.scalar) + 2 * Ord(p^.punch));
  rep := 0;
  EtPredictPixels(p);
  { match candidates: the block at the running distance (or after the last
    occurrence of the two preceding blocks), and the block seen last between
    this left and this top block }
  cnt := xs^.count[plane];
  hkey := 0;
  if cnt > 1 then
    hkey := Hsh(EtHash8(@xs^.hist[plane, (cnt - 1) and (E_HIST - 1), 0]),
                EtHash8(@xs^.hist[plane, (cnt - 2) and (E_HIST - 1), 0])) shr 16;
  if xs^.streak[plane] <> 0 then md := xs^.dist[plane]
  else if xs^.lzp[plane, hkey] <> 0 then md := cnt - (xs^.lzp[plane, hkey] - 1)
  else md := 0;
  if (md <> 0) and (md <= cnt) and (md < E_HIST) then far := @xs^.hist[plane, (cnt - md) and (E_HIST - 1), 0];
  if (Lf <> nil) and (Tp <> nil) then
    mp := @xs^.pair[plane, Hsh(EtHash8(@Lf^.raw[0]) shr (32 - BK_DICT_LOG),
      (EtHash8(@Tp^.raw[0]) shr (32 - BK_DICT_LOG)) * $10001) shr (32 - BK_DICT_LOG)];
  if (mp <> nil) and (mp^[0] <> 0) then both := @mp^[1];
  for i := 0 to 4 do tries[i] := nil;
  if Lf <> nil then tries[0] := @Lf^.raw[0];
  if Tp <> nil then tries[1] := @Tp^.raw[0];
  tries[2] := far;
  tries[3] := both;
  tries[4] := cand;
  ss := xs^.streak[plane];
  if ss > 15 then ss := 15;
  for r := 0 to 4 do begin
    if tries[r] = nil then Continue;
    dup := False;                                { already refused under another name }
    for u := 0 to r - 1 do
      if (tries[u] <> nil) and EtSame(tries[u], tries[r]) then dup := True;
    if dup then Continue;
    agree := 0;
    for u := 0 to 4 do
      if (u <> r) and (tries[u] <> nil) and EtSame(tries[u], tries[r]) then agree := agree or (LongWord(1) shl u);
    EtK(s, [Hsh(st, eqLT), Hsh(st, pm), Hsh(tk, pm), Hsh(ss, agree), Hsh(agree, st), Hsh(ss, pm), Hsh(ss, eqLT)]);
    if s^.dec then v := 0 else v := Ord(EtSame(tries[r], @b^.raw[0]));
    if EtcField(s, v, 1, r) <> 0 then begin
      rep := r + 1;
      EtParseHalf(p, tries[r], b);
      Break;
    end;
  end;
  if rep <> 0 then begin
    EtcPaintHalf(p, p^.cur, p^.x, p^.y, b);
    EtSetRanks(p, b);
  end else if p^.scalar then begin
    EtEac(s, xs, p, b);
    EtCodeIndices(s, xs, p, b);
  end else begin
    EtColour(s, xs, p, b);
    if b^.col.mode = EM_PLANAR then begin
      EtcPaintHalf(p, p^.cur, p^.x, p^.y, b);
      for i := 0 to 15 do b^.rank[i] := 16;
    end else
      EtCodeIndices(s, xs, p, b);
  end;
  b^.rep := rep;
  if s^.dec then begin
    if rep = 0 then begin
      if p^.scalar then EtcEacPack(b^.eac, @b^.raw[0]) else EtcColPack(b^.col, @b^.raw[0]);
    end;
    Move(b^.raw[0], data^, 8);
  end;
  if (far <> nil) and EtSame(far, @b^.raw[0]) then begin
    xs^.dist[plane] := md;
    if xs^.streak[plane] < 1000 then Inc(xs^.streak[plane]);
  end else begin
    xs^.streak[plane] := xs^.streak[plane] shr 2;
    if xs^.streak[plane] = 0 then xs^.dist[plane] := 0;
  end;
  if cnt > 1 then xs^.lzp[plane, hkey] := cnt + 1;
  Move(b^.raw[0], xs^.hist[plane, cnt and (E_HIST - 1), 0], 8);
  xs^.count[plane] := cnt + 1;
  if mp <> nil then begin
    mp^[0] := 1;
    Move(b^.raw[0], mp^[1], 8);
  end;
  if ml <> nil then begin
    ml^[0] := 1;
    Move(b^.raw[0], ml^[1], 8);
  end;
  if mt <> nil then begin
    mt^[0] := 1;
    Move(b^.raw[0], mt^[1], 8);
  end;
end;

{ which plane half h of a block of format fmt is }
procedure EtShape(fmt, h: LongInt; var p: TEtPlane);
begin
  p.scalar := (fmt >= EF_R11) or ((fmt = EF_RGBA) and (h = 0));
  if fmt = EF_RGBA then p.ekind := EK_ALPHA
  else if (fmt = EF_R11S) or (fmt = EF_RG11S) then p.ekind := EK_R11S
  else p.ekind := EK_R11;
  if fmt >= EF_RG11 then p.chan := h else p.chan := 0;
  p.punch := fmt = EF_A1;
  if p.scalar then p.nch := 1 else p.nch := 3;
end;

{ block row r of the parent level, its pixels taken from its blocks; data:
  the parent's blocks, y: the row's place in the window }
procedure EtcPaintParent(fmt: LongInt; data: PByte; par: PEtLevel; r, y: LongInt);
var bx, h, nh: LongInt; p: TEtPlane; b: TEtHalf;
begin
  nh := EtcBlockBytes(fmt) div 8;
  FillChar(p, SizeOf(p), 0);
  for bx := 0 to par^.bw - 1 do
    for h := 0 to nh - 1 do begin
      EtShape(fmt, h, p);
      FillChar(b, SizeOf(b), 0);
      EtParseHalf(@p, data + (SizeInt(r) * par^.bw + bx) * nh * 8 + h * 8, @b);
      EtcPaintHalf(@p, par, bx * 4, y * 4, @b);
    end;
end;

{ ---- one segment ---- }

function PtameSegBytes(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt): QWord;
begin
  Result := SegBlocks(width, height, mips, ETC_SEG_BLOCKS, seg) * EtcBlockBytes(fmt);
end;

{ counters sized by the segment's half blocks }
function EtcTabLog(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt): LongWord;
begin
  Result := TabLog(SegBlocks(width, height, mips, ETC_SEG_BLOCKS, seg) * QWord(EtcBlockBytes(fmt) div 8));
  if Result > ETC_TLOG_MAX then Result := ETC_TLOG_MAX;
end;

function PtameSegWorkspace(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt): QWord;
var bw, pbw: LongWord;
begin
  SegWidths(width, height, mips, ETC_SEG_BLOCKS, seg, bw, pbw);
  Result := Align8(SizeOf(TState)) + Align8((QWord(cNC) shl EtcTabLog(fmt, width, height, mips, seg)) * 4)
    + Align8(SizeOf(TEtx)) + Align8((QWord(bw) + 2) * QWord(EtcBlockBytes(fmt) div 8) * SizeOf(TEtHalf))
    + Align8(QWord(bw) * 4 * E_CUR_ROWS * SizeOf(TEtPix)) + Align8(QWord(pbw) * 4 * E_PAR_ROWS * SizeOf(TEtPix));
end;

procedure EtcSegment(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt; data: PByte;
  ws: Pointer; kern: LongInt; dec: Boolean; src: PByte; srcLen: SizeUInt; dst: PByte; cap: SizeUInt;
  out len: SizeUInt);
var
  s: PState;
  xs: PEtx;
  ring, hb: PEtHalf;
  ringn, n: SizeUInt;
  m: PByte;
  bw, pbw: LongWord;
  g: TSeg;
  cur, par: TEtLevel;
  p: TEtPlane;
  l, r0, r1, by, bx, h, nh, r, pbh, a, b, c, d, i, bsz: LongInt;
  at, prev: SizeUInt;

  function Slot(k: SizeUInt): PEtHalf; inline;
  begin
    Result := ring + (k mod ringn);
  end;

begin
  FillChar(ws^, PtameSegWorkspace(fmt, width, height, mips, seg), 0);
  SegWidths(width, height, mips, ETC_SEG_BLOCKS, seg, bw, pbw);
  bsz := EtcBlockBytes(fmt);
  nh := bsz div 8;
  s := PState(ws);
  m := PByte(ws) + Align8(SizeOf(TState));
  s^.simd := kern >= PTAM_SSE2;
  s^.avx2 := kern >= PTAM_AVX2;
  s^.nu[cNN] := 77;
  s^.tlog := EtcTabLog(fmt, width, height, mips, seg);
  s^.tab := PLongWord(m);
  m := m + Align8((QWord(cNC) shl s^.tlog) * 4);
  xs := PEtx(m);
  m := m + Align8(SizeOf(TEtx));
  ring := PEtHalf(m);
  ringn := SizeUInt(bw + 2) * SizeUInt(nh);
  m := m + Align8(QWord(ringn) * SizeOf(TEtHalf));
  FillChar(cur, SizeOf(cur), 0);
  FillChar(par, SizeOf(par), 0);
  cur.img := PEtPix(m);
  cur.mask := E_CUR_ROWS - 1;
  m := m + Align8(QWord(bw) * 4 * E_CUR_ROWS * SizeOf(TEtPix));
  par.img := PEtPix(m);
  par.mask := E_PAR_ROWS - 1;
  for a := 0 to cNS - 1 do
    for i := 0 to cNWSET * cNI - 1 do s^.w[a, i] := 7864;
  for i := 0 to cNSF - 1 do
    for a := 0 to cNS - 1 do s^.fw[i, a] := 65536 div cNS;
  for a := 0 to 23 do
    for b := 0 to 1 do
      for c := 0 to 2 do
        for d := 0 to cNN - 1 do xs^.esc[a, b, c, d] := 450;
  for a := 0 to 7 do
    for b := 0 to 95 do
      for c := 0 to cNP - 1 do xs^.se[a, b, c] := 4000;
  s^.x2 := LongWord($FFFFFFFF);
  s^.dec := dec;
  if dec then begin
    s^.src := src;
    s^.slen := srcLen;
    for i := 0 to 3 do s^.x := LongWord(s^.x shl 8) or AcGet(s);
  end else begin
    s^.dst := dst;
    s^.cap := cap;
  end;
  SegOf(width, height, mips, ETC_SEG_BLOCKS, seg, g);
  at := 0;
  prev := 0;
  for l := 0 to g.hi do begin
    if l >= g.lo then begin
      SegRows(g, height, l, r0, r1);
      cur.bw := LevelBlocks(width, l);
      cur.xm := cur.bw * 4 - 1;
      cur.ym := (LongInt(LevelBlocks(height, l)) - r0) * 4 - 1;
      pbh := 0;
      if l > 0 then begin
        par.bw := LevelBlocks(width, l - 1);
        pbh := LevelBlocks(height, l - 1);
        par.xm := par.bw * 4 - 1;
        par.ym := (pbh - 2 * r0) * 4 - 1;
      end;
      for by := 0 to r1 - r0 - 1 do begin
        { as soon as the stream has ended, or is not a valid one, stop }
        if s^.full or s^.bad then Break;
        if l > 0 then
          for r := 2 * by to imin(2 * by + 1, pbh - 2 * r0 - 1) do
            EtcPaintParent(fmt, data + prev, @par, 2 * r0 + r, r);
        for bx := 0 to cur.bw - 1 do begin
          if s^.full or s^.bad then Break;
          for h := 0 to nh - 1 do begin
            FillChar(p, SizeOf(p), 0);
            EtShape(fmt, h, p);
            p.x := bx * 4;
            p.y := by * 4;
            p.hm := l > 0;
            p.cur := @cur;
            p.par := @par;
            n := (SizeUInt(by) * SizeUInt(cur.bw) + SizeUInt(bx)) * SizeUInt(nh) + SizeUInt(h);
            hb := Slot(n);
            if bx <> 0 then p.left := Slot(n - SizeUInt(nh));
            if by <> 0 then p.top := Slot(n - SizeUInt(nh) * SizeUInt(cur.bw));
            if (bx <> 0) and (by <> 0) then p.tl := Slot(n - SizeUInt(nh) * SizeUInt(cur.bw) - SizeUInt(nh));
            if (by <> 0) and (bx + 1 < cur.bw) then p.tr := Slot(n - SizeUInt(nh) * SizeUInt(cur.bw) + SizeUInt(nh));
            if h <> 0 then p.first := Slot(n - 1);
            EtcHalf(s, xs, @p, h, hb, data + at
              + (SizeUInt(r0 + by) * SizeUInt(cur.bw) + SizeUInt(bx)) * SizeUInt(bsz) + h * 8);
          end;
        end;
      end;
      if s^.full or s^.bad then Break;
    end;
    prev := at;
    at := at + SizeUInt(LevelBlocks(width, l)) * LevelBlocks(height, l) * SizeUInt(bsz);
  end;
  len := 0;
  if not dec then begin
    for i := 0 to 3 do begin
      AcPut(s, s^.x1 shr 24);
      s^.x1 := LongWord(s^.x1 shl 8);
    end;
    if not s^.full then len := s^.dpos;
  end else
    len := Ord(s^.full or s^.bad);      { decoding: 1 = not a valid stream }
end;

function PtameEncodeSeg(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt; src, dst: PByte;
  cap: SizeUInt; out len: SizeUInt; ws: Pointer; kern: LongInt): Integer;
begin
  EtcSegment(fmt, width, height, mips, seg, src, ws, kern, False, nil, 0, dst, cap, len);
  { a stream is never empty: 0 says it did not fit }
  if len = 0 then Result := PTAM_NOT_SMALLER else Result := PTAM_OK;
end;

function PtameDecodeSeg(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt; src: PByte;
  srcLen: SizeUInt; dst: PByte; ws: Pointer; kern: LongInt): Integer;
var len: SizeUInt;
begin
  EtcSegment(fmt, width, height, mips, seg, dst, ws, kern, True, src, srcLen, nil, 0, len);
  if len = 0 then Result := PTAM_OK else Result := PTAM_DATA;
end;
