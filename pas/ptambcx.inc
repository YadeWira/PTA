{ pta1's sibling for BC1 to BC5 ("bcx1"), included in ptamodel so that it
  uses the same coder, counters, mixers and kernels. doc/CODEC.md describes
  it; this file is the normative text. A block is one or two halves of 8
  bytes, each with its own kind:
    BC1 colour (with the three colour mode)   BC2 explicit alpha, colour
    BC3 scalar alpha, colour                  BC4 scalar   BC5 scalar R, G
  Any change of a context, a predictor, an update or their order is a
  different codec. }

const
  BK_COL = 0; BK_ALPHA = 1; BK_RED = 2; BK_GREEN = 3; BK_EXPL = 4;
  BK_DICT_LOG = 14;
  { palette in rank order (ascending from endpoint 0 to endpoint 1):
    rank -> stored index }
  ORD_C4: array[0..15] of Byte = (0, 2, 3, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  ORD_C3: array[0..15] of Byte = (0, 2, 1, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  ORD_A8: array[0..15] of Byte = (0, 2, 3, 4, 5, 6, 7, 1, 0, 0, 0, 0, 0, 0, 0, 0);
  ORD_A6: array[0..15] of Byte = (6, 0, 2, 3, 4, 5, 1, 7, 0, 0, 0, 0, 0, 0, 0, 0);
  ORD_ID: array[0..15] of Byte = (0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15);

type
  THalf = record
    raw: array[0..7] of Byte;
    ep: array[0..1, 0..2] of Byte;   { stored values: colour R5 G6 B5, scalar [0] }
    ix: array[0..15] of Byte;        { in palette order (rank); explicit: the nibble }
    mode: Byte;                      { colour: c0 <= c1; scalar: a0 <= a1 }
    rep: Byte;                       { 0 coded, 1 left, 2 top, 3 match }
  end;
  PHalf = ^THalf;

  TDictEntry = array[0..8] of Byte;  { [0]: filled; [1..8]: the half block }
  PDictEntry = ^TDictEntry;

  { what bcx1 adds to the state }
  TBcx = record
    se: array[0..4, 0..1, 0..71, 0..cNP - 1] of LongInt;   { pixel spread, Q8 }
    lms: array[0..4, 0..1, 0..3, 0..5, 0..3] of LongInt;   { [kind][mip][2x2][feature][chan] }
    { [half][left, top]: the half block seen after that one }
    dict: array[0..1, 0..1, 0..(1 shl BK_DICT_LOG) - 1] of TDictEntry;
  end;
  PBcx = ^TBcx;

  { the half block being coded: which channels of the picture it writes }
  TPlane = record
    kind, nch, ch0: LongInt;         { channels ch0 .. ch0 + nch - 1 }
    x, y, ytop: LongInt;             { pixel position; the segment's first row }
    hm, punch: Boolean;              { has a parent level; BC1's three colour mode }
    mp: array[0..15] of TFour;       { the parent's prediction }
    left, top, tl, tr: PHalf;        { the same half of the neighbour blocks, or nil }
    first: PHalf;                    { the block's first half, or nil }
  end;
  PPlane = ^TPlane;

  TBound = record bor, bmin, bmax, mmin, mmax: TFour; act: LongInt; end;

function BcxBlockBytes(fmt: LongInt): LongInt; inline;
begin
  if (fmt = 1) or (fmt = 4) then Result := 8 else Result := 16;
end;

function OrderOf(kind: LongInt; three: Boolean; mode: Byte): PByte; inline;
begin
  if kind = BK_COL then begin
    if three then Result := @ORD_C3[0] else Result := @ORD_C4[0];
  end else if kind = BK_EXPL then Result := @ORD_ID[0]
  else if mode <> 0 then Result := @ORD_A6[0]
  else Result := @ORD_A8[0];
end;

procedure ParseHalf(kind: LongInt; src: PByte; b: PHalf; punch: Boolean);
var
  raw: array[0..15] of Byte;
  i, e, n, r: LongInt;
  c: array[0..1] of LongWord;
  v: QWord;
  ord_: PByte;
begin
  Move(src^, b^.raw[0], 8);
  if kind = BK_EXPL then begin
    for i := 0 to 15 do b^.ix[i] := (b^.raw[i shr 1] shr (4 * (i and 1))) and 15;
    Exit;
  end;
  if kind = BK_COL then begin
    c[0] := LongWord(b^.raw[0]) or (LongWord(b^.raw[1]) shl 8);
    c[1] := LongWord(b^.raw[2]) or (LongWord(b^.raw[3]) shl 8);
    for e := 0 to 1 do begin
      b^.ep[e, 0] := c[e] shr 11;
      b^.ep[e, 1] := (c[e] shr 5) and 63;
      b^.ep[e, 2] := c[e] and 31;
    end;
    b^.mode := Ord(c[0] <= c[1]);
    for i := 0 to 15 do raw[i] := (b^.raw[4 + i div 4] shr (2 * (i and 3))) and 3;
    n := 4;
  end else begin
    b^.ep[0, 0] := b^.raw[0];
    b^.ep[1, 0] := b^.raw[1];
    b^.mode := Ord(b^.raw[0] <= b^.raw[1]);
    v := 0;
    for i := 0 to 5 do v := v or (QWord(b^.raw[2 + i]) shl (8 * i));
    for i := 0 to 15 do raw[i] := (v shr (3 * i)) and 7;
    n := 8;
  end;
  ord_ := OrderOf(kind, punch and (b^.mode <> 0), b^.mode);
  for i := 0 to 15 do
    for r := 0 to n - 1 do
      if ord_[r] = raw[i] then b^.ix[i] := r;
end;

procedure PackHalf(kind: LongInt; b: PHalf; punch: Boolean);
var
  i, e: LongInt;
  c: LongWord;
  v: QWord;
  ord_: PByte;
begin
  FillChar(b^.raw, 8, 0);
  if kind = BK_EXPL then begin
    for i := 0 to 15 do b^.raw[i shr 1] := b^.raw[i shr 1] or Byte(b^.ix[i] shl (4 * (i and 1)));
    Exit;
  end;
  ord_ := OrderOf(kind, punch and (b^.mode <> 0), b^.mode);
  if kind = BK_COL then begin
    for e := 0 to 1 do begin
      c := (LongWord(b^.ep[e, 0]) shl 11) or (LongWord(b^.ep[e, 1]) shl 5) or b^.ep[e, 2];
      b^.raw[2 * e] := Byte(c);
      b^.raw[2 * e + 1] := Byte(c shr 8);
    end;
    for i := 0 to 15 do b^.raw[4 + i div 4] := b^.raw[4 + i div 4] or Byte(ord_[b^.ix[i]] shl (2 * (i and 3)));
  end else begin
    b^.raw[0] := b^.ep[0, 0];
    b^.raw[1] := b^.ep[1, 0];
    v := 0;
    for i := 0 to 15 do v := v or (QWord(ord_[b^.ix[i]]) shl (3 * i));
    for i := 0 to 5 do b^.raw[2 + i] := Byte(v shr (8 * i));
  end;
end;

type
  TPal = array[0..15, 0..3] of SmallInt;   { picture channel order }

{ the palette by stored index; the number of its entries }
function HalfPalette(kind, ch: LongInt; three: Boolean; b: PHalf; out pal: TPal): LongInt;
var i, c, e: LongInt; a: array[0..1, 0..2] of LongInt; a0, a1: LongInt;
begin
  FillChar(pal, SizeOf(pal), 0);
  if kind = BK_EXPL then begin
    for i := 0 to 15 do pal[i, ch] := i * 17;
    Exit(16);
  end;
  if kind = BK_COL then begin
    for e := 0 to 1 do begin
      a[e, 0] := (b^.ep[e, 0] shl 3) or (b^.ep[e, 0] shr 2);
      a[e, 1] := (b^.ep[e, 1] shl 2) or (b^.ep[e, 1] shr 4);
      a[e, 2] := (b^.ep[e, 2] shl 3) or (b^.ep[e, 2] shr 2);
    end;
    for c := 0 to 2 do begin
      pal[0, c] := a[0, c];
      pal[1, c] := a[1, c];
      if three then pal[2, c] := (a[0, c] + a[1, c]) div 2
      else begin
        pal[2, c] := (2 * a[0, c] + a[1, c]) div 3;
        pal[3, c] := (a[0, c] + 2 * a[1, c]) div 3;
      end;
    end;
    Exit(4);
  end;
  a0 := b^.ep[0, 0];
  a1 := b^.ep[1, 0];
  pal[0, ch] := a0;
  pal[1, ch] := a1;
  if b^.mode = 0 then
    for i := 1 to 6 do pal[i + 1, ch] := ((7 - i) * a0 + i * a1 + 3) div 7
  else begin
    for i := 1 to 4 do pal[i + 1, ch] := ((5 - i) * a0 + i * a1 + 2) div 5;
    pal[6, ch] := 0;
    pal[7, ch] := 255;
  end;
  Result := 8;
end;

{ the sixteen pixels of a half block that is not coded pixel by pixel }
procedure PaintHalf(cur: PLevel; x, y, kind, nch, ch0: LongInt; punch: Boolean; b: PHalf);
var
  pal: TPal;
  i, c, raw: LongInt;
  three: Boolean;
  cp, ord_: PByte;
begin
  three := (kind = BK_COL) and punch and (b^.mode <> 0);
  ord_ := OrderOf(kind, three, b^.mode);
  HalfPalette(kind, ch0, three, b, pal);
  for i := 0 to 15 do begin
    cp := Pix(cur, x + (i and 3), y + (i shr 2));
    if kind = BK_EXPL then raw := b^.ix[i] else raw := ord_[b^.ix[i]];
    for c := ch0 to ch0 + nch - 1 do cp[c] := Byte(pal[raw, c]);
    if punch then
      if three and (raw = 3) then cp[3] := 0 else cp[3] := 255;
  end;
end;

{ kind and channels of half h of a block }
procedure HalfShape(fmt, h: LongInt; out kind, nch, ch0: LongInt);
begin
  nch := 1;
  ch0 := 0;
  case fmt of
    1: begin kind := BK_COL; nch := 3; end;
    2, 3: if h <> 0 then begin kind := BK_COL; nch := 3; end
          else begin
            if fmt = 2 then kind := BK_EXPL else kind := BK_ALPHA;
            ch0 := 3;
          end;
    4: kind := BK_RED;
  else
    begin
      if h <> 0 then kind := BK_GREEN else kind := BK_RED;
      ch0 := h;
    end;
  end;
end;

{ the decoded border (row above, column left); skip: ignore 0 and 255 (the
  six value scalar mode) }
procedure BcxSurround(s: PState; p: PPlane; skip: Boolean; out q: TBound);
var
  c, i, x, y, v, sum, cnt, mn, mx, d: LongInt;
begin
  for c := 0 to 3 do begin
    sum := 0;
    cnt := 0;
    mn := 255;
    mx := 0;
    for i := 0 to 8 do begin
      if i < 4 then begin x := p^.x + i; y := p^.y - 1; end
      else if i < 8 then begin x := p^.x - 1; y := p^.y + i - 4; end
      else begin x := p^.x - 1; y := p^.y - 1; end;
      if (x < 0) or (y < p^.ytop) then Continue;
      v := Pix(@s^.cur, x, y)[c];
      if skip and ((v = 0) or (v = 255)) then Continue;
      sum := sum + v;
      Inc(cnt);
      mn := imin(mn, v);
      mx := imax(mx, v);
    end;
    if p^.hm then d := p^.mp[5][c] else d := 128;
    if cnt <> 0 then begin
      q.bor[c] := sum * 16 div cnt;
      q.bmin[c] := mn;
      q.bmax[c] := mx;
    end else begin
      q.bor[c] := d * 16;
      q.bmin[c] := d;
      q.bmax[c] := d;
    end;
    q.mmin[c] := 255;
    q.mmax[c] := 0;
    for i := 0 to 15 do begin
      q.mmin[c] := imin(q.mmin[c], p^.mp[i][c]);
      q.mmax[c] := imax(q.mmax[c], p^.mp[i][c]);
    end;
  end;
  d := 0;
  for c := p^.ch0 to p^.ch0 + p^.nch - 1 do
    if p^.hm then d := imax(d, q.mmax[c] - q.mmin[c])
    else d := imax(d, q.bmax[c] - q.bmin[c]);
  q.act := imin(ilog(LongWord(d)), 7);
  if p^.hm then Inc(q.act, 8);
end;

{ principal axis of the parent prediction -> the expected extremes (Q4); e0
  is the one with the larger weighted value (green counts most) }
procedure BcxProjectMip(p: PPlane; var e0, e1: TFour);
var
  me, ax, a2: TFour;
  cv: array[0..3] of TFour;
  i, c, d, nc, ch, g, it, sh, big, l2, lo, hi, t: LongInt;
begin
  nc := p^.nch;
  ch := p^.ch0;
  FillChar(me, SizeOf(me), 0);
  FillChar(cv, SizeOf(cv), 0);
  FillChar(ax, SizeOf(ax), 0);
  { the sum of the 16 values is their mean in Q4 }
  for i := 0 to 15 do
    for c := 0 to nc - 1 do me[c] := me[c] + p^.mp[i][ch + c];
  for i := 0 to 15 do
    for c := 0 to nc - 1 do
      for d := 0 to nc - 1 do
        cv[c][d] := cv[c][d] + SarLongint((p^.mp[i][ch + c] * 16 - me[c]) * (p^.mp[i][ch + d] * 16 - me[d]), 10);
  g := 0;
  for c := 1 to nc - 1 do
    if cv[c][c] > cv[g][g] then g := c;
  for c := 0 to nc - 1 do ax[c] := cv[g][c];
  ax[g] := ax[g] + 1;
  for it := 0 to 4 do begin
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
  for i := 0 to 15 do begin
    t := 0;
    for c := 0 to nc - 1 do t := t + (p^.mp[i][ch + c] * 16 - me[c]) * ax[c];
    t := SarLongint(t, 4);
    lo := imin(lo, t);
    hi := imax(hi, t);
  end;
  if ax[Ord(nc > 1)] < 0 then begin
    t := lo;
    lo := hi;
    hi := t;
  end;
  for c := 0 to nc - 1 do begin
    e0[c] := me[c] + (hi * ax[c]) div l2;
    e1[c] := me[c] + (lo * ax[c]) div l2;
  end;
end;

{ an n-bit endpoint value known to be in lo..hi (the bits that follow from
  that are not coded); mu[j]: predictions in Q4 (0..4080), -1 = none }
function BcxEndpoint(s: PState; v: LongWord; n: LongInt; sc: PLongInt; const mu: TDirect;
                     ctxid: LongWord; e, c, act, lo, hi: LongInt): LongWord;
var
  ep: TEndp;
  tot, i, j, me, b, sd, r: LongInt;
  node, local, sn: LongWord;
  fresh: Boolean;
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
  fresh := True;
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
    if ((n - 1 - i) and 3) = 0 then fresh := True;
    if fresh then begin
      SetBuckets(s, 12, Hsh(2000 + ctxid, node), 16);
      local := 1;
      fresh := False;
    end;
    if hi < me then b := 0                    { implied: nothing is coded }
    else if lo >= me then b := 1
    else begin
      if node < 127 then sn := node else sn := 127;
      b := CodeBit(s, LongInt((v shr i) and 1), local,
                   256 + ctxid * 8 + LongWord(i),
                   512 + LongWord((c * 2 + e) * 128) + sn,
                   LongWord(1280 + act * 8 + i + c * 64 + e * 192),
                   LongWord(32 + i + e * 16));
    end;
    if b <> 0 then ep.lower := ep.middle else ep.upper := ep.middle;
    node := node * 2 + LongWord(b);
    local := local * 2 + LongWord(b);
  end;
  v := node - LongWord(tot);
  r := LongInt(((2 * v + 1) * 2048) shr n) - 8;
  for j := 0 to cNN - 1 do
    if mu[j] >= 0 then sc[j] := sc[j] + SarLongint(Abs(r - mu[j] - 8) * 16 - sc[j], 5);
  Result := v;
end;

{ stored value of n bits -> Q4 of 0..255 }
function Q4Of(v, n: LongInt): LongInt; inline;
begin
  Result := LongInt((LongWord(v) shl 12) shr n);
end;

procedure BcxEndpoints(s: PState; p: PPlane; b: PHalf);
const CORD: array[0..2] of LongInt = (1, 0, 2);     { green first }
var
  colour, hiFirst, hiRole, skip: Boolean;
  q: TBound;
  m0, m1: TFour;
  mu: TDirect;
  lf, tp, ul, ur: PHalf;
  e, k, c, pc, n, j, ncomp, err, err2, errm, bor, ext, mip, first, lo, hi, r: LongInt;
  pv, qb, q1, qm, prc, prc0, prc2, eL, eT, v, ctxid: LongWord;
  kk: PLongWord;
begin
  colour := p^.kind = BK_COL;
  hiFirst := b^.mode = 0;                     { is endpoint 0 the large one? }
  skip := not colour and (b^.mode <> 0);
  BcxSurround(s, p, skip, q);
  FillChar(m0, SizeOf(m0), 0);
  FillChar(m1, SizeOf(m1), 0);
  if p^.hm then BcxProjectMip(p, m0, m1);
  if colour then ncomp := 3 else ncomp := 1;
  lf := p^.left;
  tp := p^.top;
  ul := p^.tl;
  ur := p^.tr;
  kk := @s^.kk[0];
  for e := 0 to 1 do begin
    hiRole := (e = 0) = hiFirst;
    err := 0;
    err2 := 0;
    errm := 0;
    for k := 0 to ncomp - 1 do begin
      if colour then begin
        c := CORD[k];
        pc := c;
        if c = 1 then n := 6 else n := 5;
      end else begin
        c := 0;
        pc := p^.ch0;
        n := 8;
      end;
      for j := 0 to cNN - 1 do mu[j] := -1;
      bor := q.bor[pc];
      if hiRole then ext := q.bmax[pc] * 16 else ext := q.bmin[pc] * 16;
      mip := -1;
      if p^.hm then
        if hiRole then mip := iclamp(m0[c], 0, 4080) else mip := iclamp(m1[c], 0, 4080);
      if e <> 0 then first := Q4Of(b^.ep[0, c], n) else first := -1;
      mu[0] := iclamp(bor + err, 0, 4080);
      mu[1] := iclamp(ext + err2, 0, 4080);
      mu[2] := ext;
      if lf <> nil then mu[3] := Q4Of(lf^.ep[e, c], n);
      if tp <> nil then mu[4] := Q4Of(tp^.ep[e, c], n);
      if e <> 0 then mu[5] := first
      else if (lf <> nil) and (tp <> nil) and (ul <> nil) then
        mu[5] := iclamp(Q4Of(lf^.ep[e, c], n) + Q4Of(tp^.ep[e, c], n) - Q4Of(ul^.ep[e, c], n), 0, 4080);
      if p^.hm then begin
        mu[6] := mip;
        mu[7] := iclamp(mip + errm, 0, 4080);
        if hiRole then mu[8] := q.mmax[pc] * 16 else mu[8] := q.mmin[pc] * 16;
      end else if ur <> nil then mu[8] := Q4Of(ur^.ep[e, c], n);
      if e <> 0 then begin
        if lf <> nil then mu[9] := iclamp(first + Q4Of(lf^.ep[1, c], n) - Q4Of(lf^.ep[0, c], n), 0, 4080);
        if tp <> nil then mu[10] := iclamp(first + Q4Of(tp^.ep[1, c], n) - Q4Of(tp^.ep[0, c], n), 0, 4080);
      end else begin
        if lf <> nil then mu[9] := Q4Of(lf^.ep[1, c], n);
        if tp <> nil then mu[10] := Q4Of(tp^.ep[1, c], n);
      end;
      if e <> 0 then pv := b^.ep[0, c] else pv := 0;
      qb := LongWord(mu[0] shl n) shr 12;
      q1 := LongWord(mu[1] shl n) shr 12;
      if p^.hm then qm := (LongWord(mu[7] shl n) shr 12) + 1 else qm := 0;
      if k <> 0 then prc := b^.ep[e, CORD[k - 1]] else prc := 0;       { previous channel }
      if (k <> 0) and (e <> 0) then prc0 := b^.ep[0, CORD[k - 1]] else prc0 := 0;
      if k > 1 then prc2 := b^.ep[e, CORD[k - 2]] else prc2 := 0;
      if lf <> nil then eL := LongWord(lf^.ep[e, c]) + 1 else eL := 0;
      if tp <> nil then eT := LongWord(tp^.ep[e, c]) + 1 else eT := 0;
      kk[0] := Hsh(prc2, prc);
      kk[1] := q1;
      kk[2] := Hsh(eT, b^.mode);
      kk[3] := Hsh(Hsh(qb, prc), pv);
      kk[4] := Hsh(qm, pv);
      kk[5] := qb;
      kk[6] := Hsh(qm, eL);
      kk[7] := Hsh(eL, b^.mode);
      kk[8] := Hsh(prc, LongWord(k));
      kk[9] := Hsh(pv, LongWord(e));
      kk[10] := Hsh(pv, Hsh(prc, prc0));
      kk[11] := Hsh(eL, eT);
      lo := 0;
      hi := (1 shl n) - 1;
      if not colour then begin
        if e = 0 then begin
          if b^.mode = 0 then lo := 1;
        end else if b^.mode <> 0 then lo := b^.ep[0, 0]
        else hi := b^.ep[0, 0] - 1;
      end;
      ctxid := LongWord(p^.kind * 6 + e * 3 + k);
      v := BcxEndpoint(s, b^.ep[e, c], n, @s^.esc[p^.kind, b^.mode * 2 + e, c, 0], mu, ctxid, e, k, q.act, lo, hi);
      b^.ep[e, c] := Byte(v);
      r := LongInt(((2 * v + 1) * 2048) shr n) - 8;
      err := r - bor;
      err2 := r - ext;
      if p^.hm then errm := r - mip;
    end;
  end;
end;

procedure BcxIndices(s: PState; xs: PBcx; p: PPlane; b: PHalf);
var
  pal, rp: TPal;
  kind, nb, npal, np, c, i, j, r, t, d, rng, used, ix, iy, x, y, a, z, lo, me, hi, fb, pre, yb, target,
  sc, stride, width, l2, x1v, vl, vt, v: LongInt;
  three, hm, hl, ht, haveNE: Boolean;
  ord_, cp: PByte;
  bnd: TBound;
  px: PPix;
  got, ax: TFour;
  ok: array[0..cNP - 1] of Boolean;
  dist: array[0..cNP - 1, 0..15] of LongInt;
  pk: array[0..cNP - 1, 0..16] of LongInt;
  be, dm: array[0..cNP - 1] of LongInt;
  o_: array[0..cNP - 1] of LongWord;
  key: array[0..3] of SmallInt;
  found: array[0..1] of LongInt;
  sp: PLongInt;
  kk: PLongWord;
  wL, wT, wTL, wTR: LongWord;
  iL, iU, iD, bm, rr, LU, node, tt, h1, h2, xc1, xc2, tr, uq: LongWord;
begin
  kind := p^.kind;
  three := (kind = BK_COL) and p^.punch and (b^.mode <> 0);
  if kind = BK_COL then nb := 2 else if kind = BK_EXPL then nb := 4 else nb := 3;
  ord_ := OrderOf(kind, three, b^.mode);
  npal := HalfPalette(kind, p^.ch0, three, b, pal);
  FillChar(rp, SizeOf(rp), 0);
  for r := 0 to npal - 1 do
    for c := 0 to 3 do rp[r, c] := pal[ord_[r], c];
  { the entries the distances see: without the transparent one }
  if three then np := 3 else np := npal;
  px := @s^.pix;
  FillChar(px^.act, SizeOf(px^.act), 0);
  for c := p^.ch0 to p^.ch0 + p^.nch - 1 do px^.act[c] := -1;
  d := 0;
  if kind <> BK_COL then r := npal - 1
  else if three then r := 2
  else r := 3;
  for c := p^.ch0 to p^.ch0 + p^.nch - 1 do d := imax(d, Abs(rp[0, c] - rp[r, c]));
  if d = 0 then rng := 0 else rng := imin(ilog(LongWord(d) shr 1), 7) + 1;
  BcxSurround(s, p, False, bnd);
  stride := LongInt(s^.cur.bw) * 16;
  width := LongInt(s^.cur.bw) * 4;
  hm := p^.hm;
  px^.hm := Ord(hm);
  used := 0;
  kk := @s^.kk[0];
  tt := LongWord(kind);
  for i := 0 to 15 do begin
    ix := i and 3;
    iy := i shr 2;
    x := p^.x + ix;
    y := p^.y + iy;
    cp := Pix(@s^.cur, x, y);
    hl := x > 0;
    ht := y > p^.ytop;
    haveNE := ht and ((ix < 3) or (iy = 0)) and (x + 1 < width);
    if hl then wL := PLongWord(cp - 4)^
    else if ht then wL := PLongWord(cp - stride)^
    else if hm then wL := Pack4(p^.mp[i])
    else wL := $80808080;
    if ht then wT := PLongWord(cp - stride)^ else wT := wL;
    if hl and ht then wTL := PLongWord(cp - stride - 4)^ else wTL := wT;
    if haveNE then wTR := PLongWord(cp - stride + 4)^ else wTR := wT;
    px^.w1 := wL;
    px^.n1 := wT;
    px^.nw := wTL;
    px^.ne := wTR;
    if x > 1 then px^.ww := PLongWord(cp - 8)^ else px^.ww := wL;
    if y - p^.ytop > 1 then px^.nn := PLongWord(cp - 2 * stride)^ else px^.nn := wT;
    if hm then begin
      px^.mp := p^.mp[i];
      { f[2] and f[3] hold the masks until PredPix }
      if hl then begin
        MipAt(@s^.par, x - 1, y, px^.mw);
        FillChar(px^.f[2], 16, $FF);
      end else begin
        FillChar(px^.mw, 16, 0);
        FillChar(px^.f[2], 16, 0);
      end;
      if ht then begin
        MipAt(@s^.par, x, y - 1, px^.mnb);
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
        px^.mpl := p^.mp[i - 1];
        Inc(sc);
      end;
      if iy <> 0 then begin
        px^.ct := -1;
        px^.top := PLongWord(cp - stride)^;
        px^.mpt := p^.mp[i - 4];
        Inc(sc);
      end;
      if sc = 2 then px^.scale := 90
      else if sc <> 0 then px^.scale := 180
      else px^.scale := 0;
    end;
    px^.lw := @xs^.lms[kind, Ord(hm), (x and 1) + 2 * (y and 1), 0, 0];
    {$ifdef PTA_SSE2}
    if s^.avx2 then PredPixAvx2(px)
    else
    {$endif}
      PredPixPlain(px);
    sc := rng * 8 + imin(7, bnd.act and 7);
    sp := @xs^.se[kind, Ord(three), sc, 0];
    for j := 0 to cNP - 1 do begin
      ok[j] := hm or ((j <> 6) and (j <> 7));
      be[j] := 0;
      dm[j] := 0;
      FillChar(pk[j], SizeOf(pk[j]), 0);
      if not ok[j] then Continue;
      for c := 0 to 3 do key[c] := px^.pr[j][c];
      {$ifdef PTA_SSE2}
      if s^.simd then begin
        DistSse2(@rp[0, 0], npal, @key[0], @dist[j, 0]);
        SqrtMinAsm(@dist[j, 0], np, @found[0]);
      end else
      {$endif}
      begin
        DistPlain(@rp[0, 0], npal, @key[0], @dist[j, 0]);
        SqrtMinPlain(@dist[j, 0], np, @found[0]);
      end;
      dm[j] := found[0];
      be[j] := found[1];
      found[1] := LongInt(LongWord(450 shl 10) div LongWord(imax(sp[j], 64)));
      {$ifdef PTA_SSE2}
      if s^.simd then ExpSumAsm(@dist[j, 0], np, @found[0], @pk[j, 0])
      else
      {$endif}
        ExpSumPlain(@dist[j, 0], np, @found[0], @pk[j, 0]);
      for r := np to 15 do pk[j, r + 1] := pk[j, np];     { transparent: no mass }
    end;
    { index neighbours, 16 = none }
    if ix <> 0 then iL := b^.ix[i - 1] else if p^.left <> nil then iL := p^.left^.ix[i + 3] else iL := 16;
    if iy <> 0 then iU := b^.ix[i - 4] else if p^.top <> nil then iU := p^.top^.ix[i + 12] else iU := 16;
    if (ix <> 0) and (iy <> 0) then iD := b^.ix[i - 5] else iD := 16;
    if i > 1 then h1 := b^.ix[i - 2] else h1 := 16;
    if i > 2 then h2 := b^.ix[i - 3] else h2 := 16;
    if hm then bm := LongWord(be[7]) + 1 else bm := 0;
    rr := LongWord(rng);
    { what the block's first half says about this pixel }
    xc1 := 0;
    xc2 := 0;
    if p^.first <> nil then begin
      if kind = BK_COL then begin
        a := cp[3];
        if a = 0 then x1v := 1
        else if a < 128 then x1v := 2
        else if a < 255 then x1v := 3
        else x1v := 4;
      end else begin
        v := cp[0];
        if hl then vl := cp[-4] else vl := v;
        if ht then vt := cp[-stride] else vt := v;
        x1v := iclamp((v - vl) div 4, -3, 3) * 7 + iclamp((v - vt) div 4, -3, 3) + 40;
      end;
      xc1 := LongWord(x1v);
      xc2 := LongWord(p^.first^.ix[i]) + 1;
    end;
    { transparency of the neighbours (BC1 three colour mode) }
    tr := 0;
    if three then
      tr := LongWord(Ord((wL shr 24) = 0)) or (LongWord(Ord((wT shr 24) = 0)) shl 1)
        or (LongWord(Ord((wTL shr 24) = 0)) shl 2) or (LongWord(Ord((wTR shr 24) = 0)) shl 3);
    uq := LongWord((used and 1) or (((used shr (np - 1)) and 1) shl 1));
    { where each prediction falls on the palette axis, in quarter steps }
    l2 := 1;
    for c := 0 to 3 do begin
      if px^.act[c] <> 0 then ax[c] := rp[np - 1, c] - rp[0, c] else ax[c] := 0;
      l2 := l2 + ax[c] * ax[c];
    end;
    for j := 0 to cNP - 1 do begin
      t := 0;
      for c := p^.ch0 to p^.ch0 + p^.nch - 1 do t := t + (px^.pr[j][c] - rp[0, c]) * ax[c];
      o_[j] := LongWord(iclamp((t * (np - 1) * 4 + (l2 shr 1)) div l2, -4, (np - 1) * 4 + 4) + 8);
    end;
    LU := Hsh(iL, iU);
    kk[0] := Hsh(Hsh(o_[8], rr), xc1);
    kk[1] := Hsh(h1, Hsh(iL, h2));
    kk[2] := Hsh(Hsh(LU, uq), Hsh(iD, LongWord(i)));
    kk[3] := Hsh(Hsh(LongWord(be[8]), bm), Hsh(LU, tr));
    if bm <> 0 then h1 := o_[7] else h1 := 0;
    kk[4] := Hsh(Hsh(o_[0], o_[1]), Hsh(h1, rr));
    if p^.left <> nil then h1 := p^.left^.ix[i] else h1 := 16;
    if p^.top <> nil then h2 := p^.top^.ix[i] else h2 := 16;
    kk[5] := Hsh(h1, h2);
    kk[6] := Hsh(o_[3], Hsh(LU, xc2));
    kk[7] := Hsh(LU, tr);
    kk[8] := Hsh(Hsh(o_[4], rr), xc2);
    kk[9] := Hsh(Hsh(LongWord(be[8]), LongWord(be[0])), Hsh(LongWord(be[1]), rr));
    kk[10] := Hsh(Hsh(bm, xc1), rr * 8 + LongWord(imin(ilog(LongWord(dm[7]) shr 4), 7)) + 64 * xc2);
    kk[11] := Hsh(Hsh(o_[2], o_[5]), Hsh(uq, LongWord(i + 16 * Ord(i > 11))));
    node := 1;
    pre := 0;
    SetBuckets(s, 12, Hsh(3000 + tt, LongWord(nb + 8 * Ord(three))), 32);
    if three then begin                         { first: transparent (rank 3) or not }
      for j := 0 to cNN - 1 do s^.nu[j] := 0;
      yb := CodeBit(s, Ord(b^.ix[i] = 3), 0, tt * 32, 1664 + tr, LongWord(1680 + i), 64 + tt * 8 + 7);
      if yb <> 0 then pre := 3;
    end;
    if not (three and (pre = 3)) then
      for fb := nb - 1 downto 0 do begin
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
        if three and (me >= 3) then yb := 0     { rank 3 is excluded already }
        else
          yb := CodeBit(s, (b^.ix[i] shr fb) and 1, node,
                        tt * 32 + (node and 31),
                        1696 + rr * 32 + (node and 15) + LongWord(Ord(hm) * 16) + tt * 288,
                        LongWord(3072 + i * 16) + (node and 15) + LongWord(Ord(hm) * 256 + Ord(nb > 2) * 512),
                        64 + tt * 8 + LongWord(imin(fb, 3)));
        node := node * 2 + LongWord(yb);
        pre := pre + (yb shl fb);
      end;
    b^.ix[i] := Byte(pre);
    used := used or (1 shl pre);
    for c := 0 to 3 do got[c] := rp[pre, c];
    for c := p^.ch0 to p^.ch0 + p^.nch - 1 do cp[c] := Byte(got[c]);
    if p^.punch then
      if three and (pre = 3) then cp[3] := 0 else cp[3] := 255;
    { adapt the predictors to the decoded pixel }
    if three and (pre = 3) then Continue;
    for j := 0 to cNP - 1 do begin
      if not ok[j] then Continue;
      target := (dist[j, pre] - SarLongint(dm[j], 1)) * 16;
      sp[j] := sp[j] + SarLongint((target - sp[j]) * 5, 8);
    end;
    {$ifdef PTA_SSE2}
    if s^.avx2 then AdaptPixAvx2(px, @got[0])
    else
    {$endif}
      AdaptPixPlain(px, @got[0]);
  end;
end;

function HalfHash(b: PHalf): LongWord;
var a, z: LongWord;
begin
  a := LongWord(b^.raw[0]) or (LongWord(b^.raw[1]) shl 8) or (LongWord(b^.raw[2]) shl 16) or
       (LongWord(b^.raw[3]) shl 24);
  z := LongWord(b^.raw[4]) or (LongWord(b^.raw[5]) shl 8) or (LongWord(b^.raw[6]) shl 16) or
       (LongWord(b^.raw[7]) shl 24);
  Result := Hsh(a, z) shr (32 - BK_DICT_LOG);
end;

{ one half block; data: its 8 bytes (read when coding, written when decoding) }
procedure BcxHalf(s: PState; xs: PBcx; p: PPlane; plane: LongInt; b: PHalf; data: PByte);
var
  kind, r, rep: LongInt;
  lf, tp: PHalf;
  ml, mt: PDictEntry;
  cand: PByte;
  tries: array[0..2] of PByte;
  st, eqLT, pm, md, v: LongWord;
  kk: PLongWord;
  q: TBound;
begin
  kind := p^.kind;
  FillChar(b^, SizeOf(THalf), 0);
  if not s^.dec then ParseHalf(kind, data, b, p^.punch);
  lf := p^.left;
  tp := p^.top;
  ml := nil;
  mt := nil;
  cand := nil;
  if lf <> nil then ml := @xs^.dict[plane, 0, HalfHash(lf)];
  if tp <> nil then mt := @xs^.dict[plane, 1, HalfHash(tp)];
  if (ml <> nil) and (ml^[0] <> 0) then cand := @ml^[1]
  else if (mt <> nil) and (mt^[0] <> 0) then cand := @mt^[1];
  if lf <> nil then st := lf^.rep else st := 4;
  st := st * 8;
  if tp <> nil then st := st + tp^.rep else st := st + 4;
  eqLT := 2;
  if (lf <> nil) and (tp <> nil) then eqLT := Ord(CompareByte(lf^.raw[0], tp^.raw[0], 8) = 0);
  if p^.first <> nil then pm := LongWord(p^.first^.rep) + 1 else pm := 0;
  tries[0] := nil;
  tries[1] := nil;
  if lf <> nil then tries[0] := @lf^.raw[0];
  if (tp <> nil) and (eqLT <> 1) then tries[1] := @tp^.raw[0];
  tries[2] := cand;
  if cand <> nil then
    if ((lf <> nil) and (CompareByte(cand^, lf^.raw[0], 8) = 0)) or
       ((tp <> nil) and (CompareByte(cand^, tp^.raw[0], 8) = 0)) then tries[2] := nil;
  kk := @s^.kk[0];
  rep := 0;
  for r := 0 to 2 do begin
    if tries[r] = nil then Continue;
    kk[0] := Hsh(st, eqLT);
    kk[1] := Hsh(st, pm);
    kk[2] := Hsh(LongWord(kind), pm);
    if s^.dec then v := 0 else v := Ord(CompareByte(tries[r]^, b^.raw[0], 8) = 0);
    if CodeField(s, v, 1, LongWord(r), 3) <> 0 then begin
      rep := r + 1;
      ParseHalf(kind, tries[r], b, p^.punch);
      Break;
    end;
  end;
  if rep <> 0 then
    PaintHalf(@s^.cur, p^.x, p^.y, kind, p^.nch, p^.ch0, p^.punch, b)
  else if kind = BK_EXPL then
    BcxIndices(s, xs, p, b)
  else begin
    { mode: which endpoint is larger }
    if lf <> nil then st := lf^.mode else st := 2;
    if tp <> nil then pm := tp^.mode else pm := 2;
    kk[0] := Hsh(st, pm);
    kk[1] := LongWord(kind);
    BcxSurround(s, p, False, q);
    if kind = BK_COL then kk[2] := Ord(p^.punch)
    else kk[2] := LongWord(Ord(q.bmin[p^.ch0] = 0) + 2 * Ord(q.bmax[p^.ch0] = 255));
    md := CodeField(s, b^.mode, 1, 3, 3);
    if s^.dec then b^.mode := Byte(md);
    BcxEndpoints(s, p, b);
    BcxIndices(s, xs, p, b);
  end;
  b^.rep := Byte(rep);
  if s^.dec then begin
    PackHalf(kind, b, p^.punch);
    Move(b^.raw[0], data^, 8);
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

{ the parent window for block row `by`, as PaintParent does for BC7 }
procedure BcxPaintParent(s: PState; fmt: LongInt; data: PByte; by: LongInt);
var
  r, bx, h, nh, kind, nch, ch0: LongInt;
  par: PLevel;
  b: THalf;
begin
  par := @s^.par;
  par^.base := (2 * by - 1) * 4;
  nh := BcxBlockBytes(fmt) div 8;
  for r := imax(2 * by - 1, 2 * s^.top) to imin(2 * by + 1, LongInt(par^.bh) - 1) do
    for bx := 0 to LongInt(par^.bw) - 1 do
      for h := 0 to nh - 1 do begin
        HalfShape(fmt, h, kind, nch, ch0);
        FillChar(b, SizeOf(b), 0);
        ParseHalf(kind, data + (SizeInt(r) * par^.bw + bx) * nh * 8 + h * 8, @b, fmt = 1);
        PaintHalf(par, bx * 4, r * 4, kind, nch, ch0, fmt = 1, @b);
      end;
end;

{ block rows by0 .. by1 - 1 of a level. data: the level's blocks; pdata: its
  parent's, nil for level 0 }
procedure BcxLevel(s: PState; xs: PBcx; ring: PHalf; ringn: SizeUInt; fmt: LongInt; data, pdata: PByte;
                   by0, by1: LongInt);
var
  p: TPlane;
  bw, bx, by, h, nh, i: LongInt;
  n: SizeUInt;

  function At(k: SizeUInt): PHalf; inline;
  begin
    Result := ring + (k mod ringn);
  end;

begin
  s^.top := by0;
  bw := s^.cur.bw;
  nh := BcxBlockBytes(fmt) div 8;
  FillChar(p, SizeOf(p), 0);
  p.ytop := by0 * 4;
  p.hm := pdata <> nil;
  p.punch := fmt = 1;
  for by := by0 to by1 - 1 do begin
    if s^.full then Exit;
    if by > by0 then
      Move((s^.cur.img + SizeUInt(bw) * 64)^, s^.cur.img^, SizeUInt(bw) * 64);
    s^.cur.base := (by - 1) * 4;
    if p.hm then BcxPaintParent(s, fmt, pdata, by);
    for bx := 0 to bw - 1 do begin
      p.x := bx * 4;
      p.y := by * 4;
      if p.hm then
        for i := 0 to 15 do MipAt(@s^.par, p.x + (i and 3), p.y + (i shr 2), p.mp[i]);
      for h := 0 to nh - 1 do begin
        HalfShape(fmt, h, p.kind, p.nch, p.ch0);
        n := (SizeUInt(by) * SizeUInt(bw) + SizeUInt(bx)) * SizeUInt(nh) + SizeUInt(h);
        p.left := nil;
        p.top := nil;
        p.tl := nil;
        p.tr := nil;
        p.first := nil;
        if bx <> 0 then p.left := At(n - SizeUInt(nh));
        if by <> by0 then p.top := At(n - SizeUInt(nh) * SizeUInt(bw));
        if (bx <> 0) and (by <> by0) then p.tl := At(n - SizeUInt(nh) * SizeUInt(bw) - SizeUInt(nh));
        if (by <> by0) and (bx + 1 < bw) then p.tr := At(n - SizeUInt(nh) * SizeUInt(bw) + SizeUInt(nh));
        if h <> 0 then p.first := At(n - 1);
        BcxHalf(s, xs, @p, h, At(n), data + (SizeUInt(by) * SizeUInt(bw) + SizeUInt(bx)) * SizeUInt(nh) * 8 + h * 8);
      end;
    end;
  end;
end;

{ ---- one segment ---- }

function PtamxSegBytes(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt): QWord;
begin
  Result := SegBlocks(width, height, mips, BCX_SEG_BLOCKS, seg) * BcxBlockBytes(fmt);
end;

{ counters sized by the segment's half blocks }
function BcxTabLog(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt): LongWord;
begin
  Result := TabLog(SegBlocks(width, height, mips, BCX_SEG_BLOCKS, seg) * QWord(BcxBlockBytes(fmt) div 8));
end;

function PtamxSegWorkspace(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt): QWord;
var bw, pbw: LongWord;
begin
  SegWidths(width, height, mips, BCX_SEG_BLOCKS, seg, bw, pbw);
  Result := Align8(SizeOf(TState)) + Align8((QWord(cNC) shl BcxTabLog(fmt, width, height, mips, seg)) * 4)
    + Align8(SizeOf(TBcx)) + Align8((QWord(bw) + 2) * QWord(BcxBlockBytes(fmt) div 8) * SizeOf(THalf))
    + Align8(QWord(bw) * 16 * CUR_ROWS) + Align8(QWord(pbw) * 16 * PAR_ROWS);
end;

procedure BcxSegment(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt; data: PByte;
  ws: Pointer; kern: LongInt; dec: Boolean; src: PByte; srcLen: SizeUInt; dst: PByte; cap: SizeUInt;
  out len: SizeUInt);
var
  s: PState;
  xs: PBcx;
  ring: PHalf;
  ringn: SizeUInt;
  m: PByte;
  bw, pbw: LongWord;
  g: TSeg;
  l, r0, r1, a, b, c, d, i, bsz: LongInt;
  at, prev: SizeUInt;
  pdata: PByte;
begin
  FillChar(ws^, PtamxSegWorkspace(fmt, width, height, mips, seg), 0);
  SegWidths(width, height, mips, BCX_SEG_BLOCKS, seg, bw, pbw);
  bsz := BcxBlockBytes(fmt);
  s := PState(ws);
  m := PByte(ws) + Align8(SizeOf(TState));
  s^.simd := kern >= PTAM_SSE2;
  s^.avx2 := kern >= PTAM_AVX2;
  s^.nu[cNN] := 77;
  s^.tlog := BcxTabLog(fmt, width, height, mips, seg);
  s^.tab := PLongWord(m);
  m := m + Align8((QWord(cNC) shl s^.tlog) * 4);
  xs := PBcx(m);
  m := m + Align8(SizeOf(TBcx));
  ring := PHalf(m);
  ringn := SizeUInt(bw + 2) * SizeUInt(bsz div 8);
  m := m + Align8(QWord(ringn) * SizeOf(THalf));
  s^.cur.img := m;
  m := m + Align8(QWord(bw) * 16 * CUR_ROWS);
  s^.par.img := m;
  for a := 0 to cNS - 1 do
    for i := 0 to cNWSET * cNI - 1 do s^.w[a, i] := 7864;
  for i := 0 to cNSF - 1 do
    for a := 0 to cNS - 1 do s^.fw[i, a] := 65536 div cNS;
  for a := 0 to 8 do
    for b := 0 to 3 do
      for c := 0 to 3 do
        for d := 0 to cNN - 1 do s^.esc[a, b, c, d] := 24 * 256;
  for a := 0 to 4 do
    for b := 0 to 1 do
      for c := 0 to 71 do
        for d := 0 to cNP - 1 do xs^.se[a, b, c, d] := 12 * 256;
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
  SegOf(width, height, mips, BCX_SEG_BLOCKS, seg, g);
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
      if r1 > r0 then BcxLevel(s, xs, ring, ringn, fmt, data + at, pdata, r0, r1);
      if s^.full then Break;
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
    len := Ord(s^.full);       { decoding: 1 = the stream ended early }
end;

function PtamxEncodeSeg(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt; src, dst: PByte;
  cap: SizeUInt; out len: SizeUInt; ws: Pointer; kern: LongInt): Integer;
begin
  BcxSegment(fmt, width, height, mips, seg, src, ws, kern, False, nil, 0, dst, cap, len);
  { a stream is never empty: 0 says it did not fit }
  if len = 0 then Result := PTAM_NOT_SMALLER else Result := PTAM_OK;
end;

function PtamxDecodeSeg(fmt: LongInt; width, height: LongWord; mips: Integer; seg: LongInt; src: PByte;
  srcLen: SizeUInt; dst: PByte; ws: Pointer; kern: LongInt): Integer;
var len: SizeUInt;
begin
  BcxSegment(fmt, width, height, mips, seg, dst, ws, kern, True, src, srcLen, nil, 0, len);
  if len = 0 then Result := PTAM_OK else Result := PTAM_DATA;
end;
