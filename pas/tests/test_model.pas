{ pta1, bcx1, bch1 and etx1 against the vectors in pas/tests/vectors: each .bc7 (named
  kind_WxH_mips) codes to the very bytes of its .pta1, and each .bin (named
  kind_bcN_WxH_mips) to those of its .bcx, on every CPU path, and decodes
  back; each kind_bc6_WxH_mips.bin (bc6s: signed) to those of its .bch; each
  kind_FORMAT_WxH_mips.bin of an ETC or EAC format (as --format names it) to
  those of its .etx. All synthetic. The .pta1, .bcx, .bch and .etx are the C
  reference coders'.
    test_model [vector folder]
    test_model c|d WxH,mips in out [format]
                                      one texture, coded stream only }
program test_model;

{$I pta.inc}

uses SysUtils, Classes, ptablock, ptablake3, ptamodel, ptasysinfo, ptawrap;

var fails, checks: Integer;

const
  { the coded form of Segmented's texture, its table of lengths included.
    Too large a texture to keep as a file: it is made here. These bytes are
    this coder's (the .pta1 files are the reference coder's). }
  SPLIT_SIZE = 133233;
  SPLIT_HASH = '86c1725e01950a7999e31ffddf184fa9';
  BCH_SPLIT_SIZE = 32374;
  BCH_SPLIT_HASH = 'e73de6d7b6ddf73b4e5a071e8f49788d';
  ETX_SPLIT_SIZE = 32470;
  ETX_SPLIT_HASH = 'ca77373da4c08cadd78f27c659561321';
  BCX_SPLIT_SIZE = 223103;
  BCX_SPLIT_HASH = '94105f1d3408df64cb3cf84657377643';

function Load(const f: string): TBytes;
var s: TFileStream;
begin
  Result := nil;
  s := TFileStream.Create(f, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, s.Size);
    if s.Size > 0 then s.ReadBuffer(Result[0], s.Size);
  finally
    s.Free;
  end;
end;

procedure Save(const f: string; const d: TBytes);
var s: TFileStream;
begin
  s := TFileStream.Create(f, fmCreate);
  try
    if Length(d) > 0 then s.WriteBuffer(d[0], Length(d));
  finally
    s.Free;
  end;
end;

procedure Check(ok: Boolean; const what: string);
begin
  Inc(checks);
  if not ok then begin
    Inc(fails);
    Writeln('FAIL: ', what);
  end;
end;

function Geometry(const s: string; out g: TPtaGeom): Boolean;
var x, c: Integer;
begin
  g := Default(TPtaGeom);
  g.format := PTA_BC7;
  x := Pos('x', s);
  c := Pos(',', s);
  if (x = 0) or (c < x) then Exit(False);
  g.width := StrToIntDef(Copy(s, 1, x - 1), 0);
  g.height := StrToIntDef(Copy(s, x + 1, c - x - 1), 0);
  g.mips := StrToIntDef(Copy(s, c + 1, 9), 0);
  Result := PtaGeomValid(g);
end;

{ the coded bytes, however long they are }
function Encode(const g: TPtaGeom; const d: TBytes; out z: TBytes): TPtaModelStatus;
var n: SizeUInt;
begin
  z := nil;
  SetLength(z, Length(d) + Length(d) div 8 + 1024);
  Result := PtaModelEncode(g, @d[0], Length(d), @z[0], Length(z), n);
  SetLength(z, n);
end;

function Same(const a, b: TBytes): Boolean;
begin
  Result := (Length(a) = Length(b)) and ((Length(a) = 0) or CompareMem(@a[0], @b[0], Length(a)));
end;

procedure Vector(const dir, name, inExt, outExt: string; codec: Byte);
var g: TPtaGeom; d, want, z, back: TBytes; parts: TStringList; p: TCpuPath; n: SizeUInt; path: string;
begin
  parts := TStringList.Create;
  try
    parts.Delimiter := '_';
    parts.DelimitedText := name;
    if parts.Count = 4 then begin
      Check(Geometry(parts[2] + ',' + parts[3], g), name + ': the name');
      if parts[1] = 'bc6s' then g.format := PTA_BC6HS
      else if Copy(parts[1], 1, 2) = 'bc' then g.format := StrToIntDef(Copy(parts[1], 3, 1), 0)
      else Check(ParseFormat(parts[1], g.format), name + ': the format');
    end else
      Check((parts.Count = 3) and Geometry(parts[1] + ',' + parts[2], g), name + ': the name');
  finally
    parts.Free;
  end;
  d := Load(dir + name + inExt);
  want := Load(dir + name + outExt);
  for p := Low(TCpuPath) to High(TCpuPath) do begin
    if not SetCpuPath(p) then Continue;
    path := name + ' on ' + CPU_PATH_NAMES[p];
    Check((Encode(g, d, z) = msOK) and Same(z, want), path + ': encode');
    back := nil;
    SetLength(back, Length(d));
    Check((PtaModelDecode(codec, g, @want[0], Length(want), @back[0], Length(back)) = msOK)
      and Same(back, d), path + ': decode');
    { an output that does not fit is refused, with nothing written past it }
    if Length(want) > 1 then begin
      SetLength(z, Length(want));
      z[High(z)] := $5A;
      Check((PtaModelEncode(g, @d[0], Length(d), @z[0], Length(want) - 1, n) = msNotSmaller)
        and (z[High(z)] = $5A), path + ': does not fit');
    end;
  end;
end;

{ cut, flipped and random streams: any answer but a crash }
procedure Damage(const dir, name, inExt, outExt: string; const g: TPtaGeom; times: Integer = 300);
var d, z, q, back: TBytes; i, k: Integer; r: TPtaModelStatus;
begin
  d := Load(dir + name + inExt);
  z := Load(dir + name + outExt);
  back := nil;
  SetLength(back, Length(d));
  for k := 0 to times - 1 do begin
    q := Copy(z);
    case k mod 3 of
      0: SetLength(q, Random(Length(z)));
      1: q[Random(Length(q))] := q[Random(Length(q))] xor (1 shl Random(8));
    else
      for i := 0 to High(q) do q[i] := Random(256);
    end;
    if Length(q) = 0 then
      r := PtaModelDecode(PtaModelCodec(g.format), g, nil, 0, @back[0], Length(back))
    else
      r := PtaModelDecode(PtaModelCodec(g.format), g, @q[0], Length(q), @back[0], Length(back));
    { a cut stream ends early, and the decoder says so instead of going on }
    if k mod 3 = 0 then Check(r = msData, name + ': cut stream ' + IntToStr(k))
    else Check(r in [msOK, msData], name + ': damaged stream ' + IntToStr(k));
  end;
end;

{ a texture of two stripes and a tail: the pinned bytes on every CPU path,
  and back }
procedure Segmented;
var g: TPtaGeom; d, z, back: TBytes; p: TCpuPath; i: SizeInt; k: Integer; seed: LongWord; path, hex: string; h: THash16;
begin
  g := Default(TPtaGeom);
  g.format := PTA_BC7;
  g.width := 4096; g.height := 264; g.mips := 13;
  Check((PtaModelSegments(g) = 3) and (PtaModelStripes(g) = 2), 'split: the segments');
  d := nil;
  SetLength(d, PtaGeomBytes(g));      { zeros, and every 7th block a mode 6 one }
  seed := 1;
  i := 0;
  while i < Length(d) do begin
    d[i] := $40;
    for k := 1 to 15 do begin
      seed := (seed * 75 + 74) mod 65537;
      if (k < 8) or (i mod 448 = 0) then d[i + k] := Byte(seed shr 8) else d[i + k] := Byte(i shr 12);
    end;
    Inc(i, 112);
  end;
  for p := Low(TCpuPath) to High(TCpuPath) do begin
    if not SetCpuPath(p) then Continue;
    path := 'split on ' + CPU_PATH_NAMES[p];
    Check(Encode(g, d, z) = msOK, path + ': encode');
    h := Blake3_128(z);
    hex := '';
    for k := 0 to High(h) do hex := hex + LowerCase(IntToHex(h[k], 2));
    Check((Length(z) = SPLIT_SIZE) and (hex = SPLIT_HASH), path + ': ' + IntToStr(Length(z)) + ' B, ' + hex);
    back := nil;
    SetLength(back, Length(d));
    Check((PtaModelDecode(PTA_CODEC_PTA1, g, @z[0], Length(z), @back[0], Length(back)) = msOK)
      and Same(back, d), path + ': decode');
  end;
end;

{ bcx1 cuts larger stripes than pta1: the counts for every format, and the
  pinned bytes of a BC1 texture of two stripes and a tail on every CPU path }
procedure SegmentedBcx;
var g: TPtaGeom; d, z, back: TBytes; p: TCpuPath; i: SizeInt; k, f: Integer; seed: LongWord; path, hex: string; h: THash16;

  procedure Cut(w, hh: LongWord; mips, segments, stripes: Integer);
  begin
    g.width := w; g.height := hh; g.mips := mips;
    Check((PtaModelSegments(g) = segments) and (PtaModelStripes(g) = stripes),
      Format('bc%d %dx%d,%d: %d segments, %d stripes', [g.format, w, hh, mips,
        PtaModelSegments(g), PtaModelStripes(g)]));
  end;

begin
  g := Default(TPtaGeom);
  for f := PTA_BC1 to PTA_BC5 do begin
    g.format := f;
    Cut(2048, 2048, 12, 1, 1);
    Cut(4096, 1024, 13, 1, 1);
    Cut(4096, 1032, 13, 3, 2);
    Cut(4096, 1032, 1, 2, 2);
    Cut(4096, 4096, 13, 5, 4);
  end;
  g.format := PTA_BC7;
  Cut(2048, 2048, 12, 5, 4);

  g.format := PTA_BC1;
  g.width := 4096; g.height := 1032; g.mips := 13;
  d := nil;
  SetLength(d, PtaGeomBytes(g));      { zeros, and every 7th block an uneven one }
  seed := 1;
  i := 0;
  while i < Length(d) do begin
    for k := 0 to 7 do begin
      seed := (seed * 75 + 74) mod 65537;
      if (k < 4) or (i mod 448 = 0) then d[i + k] := Byte(seed shr 8) else d[i + k] := Byte(i shr 12);
    end;
    Inc(i, 56);
  end;
  for p := Low(TCpuPath) to High(TCpuPath) do begin
    if not SetCpuPath(p) then Continue;
    path := 'bcx split on ' + CPU_PATH_NAMES[p];
    Check(Encode(g, d, z) = msOK, path + ': encode');
    h := Blake3_128(z);
    hex := '';
    for k := 0 to High(h) do hex := hex + LowerCase(IntToHex(h[k], 2));
    Check((Length(z) = BCX_SPLIT_SIZE) and (hex = BCX_SPLIT_HASH), path + ': ' + IntToStr(Length(z)) + ' B, ' + hex);
    back := nil;
    SetLength(back, Length(d));
    Check((PtaModelDecode(PTA_CODEC_BCX1, g, @z[0], Length(z), @back[0], Length(back)) = msOK)
      and Same(back, d), path + ': decode');
  end;
end;

{ bch1: the counts of its stripes, and the pinned bytes of a signed BC6H
  texture of two stripes and a tail on every CPU path }
procedure SegmentedBch;
var g: TPtaGeom; d, z, back: TBytes; p: TCpuPath; i: SizeInt; k: Integer; path, hex: string; h: THash16;

  procedure Cut(w, hh: LongWord; mips, segments, stripes: Integer);
  begin
    g.width := w; g.height := hh; g.mips := mips;
    Check((PtaModelSegments(g) = segments) and (PtaModelStripes(g) = stripes),
      Format('bc6 %dx%d,%d: %d segments, %d stripes', [w, hh, mips, PtaModelSegments(g), PtaModelStripes(g)]));
  end;

begin
  g := Default(TPtaGeom);
  g.format := PTA_BC6H;
  Cut(1024, 1024, 11, 1, 1);
  Cut(1024, 1032, 11, 3, 2);
  Cut(1024, 1032, 1, 2, 2);
  Cut(2048, 2048, 12, 5, 4);

  g.format := PTA_BC6HS;
  g.width := 1024; g.height := 1032; g.mips := 11;
  d := nil;
  SetLength(d, PtaGeomBytes(g));      { zeros, and every 16th block an uneven one }
  i := 0;
  while i < Length(d) do begin
    for k := 0 to 15 do d[i + k] := Byte((i shr 8) * (2 * k + 1) + k * 37);
    Inc(i, 256);
  end;
  for p := Low(TCpuPath) to High(TCpuPath) do begin
    if not SetCpuPath(p) then Continue;
    path := 'bch split on ' + CPU_PATH_NAMES[p];
    Check(Encode(g, d, z) = msOK, path + ': encode');
    h := Blake3_128(z);
    hex := '';
    for k := 0 to High(h) do hex := hex + LowerCase(IntToHex(h[k], 2));
    Check((Length(z) = BCH_SPLIT_SIZE) and (hex = BCH_SPLIT_HASH), path + ': ' + IntToStr(Length(z)) + ' B, ' + hex);
    back := nil;
    SetLength(back, Length(d));
    Check((PtaModelDecode(PTA_CODEC_BCH1, g, @z[0], Length(z), @back[0], Length(back)) = msOK)
      and Same(back, d), path + ': decode');
  end;
end;

{ the BC6H parser and packer: any 16 bytes come back, in every mode }
procedure Repack;
var a, b: array[0..15] of Byte; n, k, mode: Integer; bad: Integer;
const MV: array[0..17] of Byte = (0, 1, 2, 6, 10, 14, 18, 22, 26, 30, 3, 7, 11, 15, 19, 23, 27, 31);
begin
  RandSeed := 6;
  bad := 0;
  for n := 0 to 180000 - 1 do begin
    mode := n mod 18;
    for k := 0 to 15 do a[k] := Random(256);
    if mode < 2 then a[0] := (a[0] and $FC) or MV[mode] else a[0] := (a[0] and $E0) or MV[mode];
    PtamhRepack(@a[0], @b[0]);
    if not CompareMem(@a[0], @b[0], 16) then Inc(bad);
  end;
  Check(bad = 0, 'BC6H blocks that do not come back: ' + IntToStr(bad));
end;

{ the ETC and EAC parsers and packers: any 8 bytes come back }
procedure RepackEtc;
var a, b: array[0..7] of Byte; n, k, kind, bad: Integer;
begin
  RandSeed := 8;
  bad := 0;
  for n := 0 to 300000 - 1 do begin
    kind := n mod 3;                       { colour, RGBA1 colour, EAC }
    for k := 0 to 7 do a[k] := Random(256);
    PtameRepack(kind = 2, kind = 1, @a[0], @b[0]);
    if not CompareMem(@a[0], @b[0], 8) then Inc(bad);
  end;
  Check(bad = 0, 'ETC and EAC half blocks that do not come back: ' + IntToStr(bad));
end;

{ etx1: the counts of its stripes, and the pinned bytes of an ETC2 RGBA1
  texture of two stripes and a tail on every CPU path }
procedure SegmentedEtx;
var g: TPtaGeom; d, z, back: TBytes; p: TCpuPath; i: SizeInt; k, f: Integer; seed: LongWord; path, hex: string; h: THash16;

  procedure Cut(w, hh: LongWord; mips, segments, stripes: Integer);
  begin
    g.width := w; g.height := hh; g.mips := mips;
    Check((PtaModelSegments(g) = segments) and (PtaModelStripes(g) = stripes),
      Format('format %d %dx%d,%d: %d segments, %d stripes', [g.format, w, hh, mips,
        PtaModelSegments(g), PtaModelStripes(g)]));
  end;

begin
  g := Default(TPtaGeom);
  for f := PTA_ETC1 to PTA_EAC_RG11S do begin
    g.format := f;
    Cut(2048, 2048, 12, 1, 1);
    Cut(4096, 1032, 13, 3, 2);
    Cut(4096, 4096, 13, 5, 4);
  end;

  g.format := PTA_ETC2_RGBA1;
  g.width := 4096; g.height := 1032; g.mips := 13;
  d := nil;
  SetLength(d, PtaGeomBytes(g));      { zeros, and every 64th block an uneven one }
  seed := 1;
  i := 0;
  while i < Length(d) do begin
    for k := 0 to 7 do begin
      seed := (seed * 75 + 74) mod 65537;
      if (k < 4) or (i mod 4096 = 0) then d[i + k] := Byte(seed shr 8) else d[i + k] := Byte(i shr 12);
    end;
    Inc(i, 512);
  end;
  for p := Low(TCpuPath) to High(TCpuPath) do begin
    if not SetCpuPath(p) then Continue;
    path := 'etx split on ' + CPU_PATH_NAMES[p];
    Check(Encode(g, d, z) = msOK, path + ': encode');
    h := Blake3_128(z);
    hex := '';
    for k := 0 to High(h) do hex := hex + LowerCase(IntToHex(h[k], 2));
    Check((Length(z) = ETX_SPLIT_SIZE) and (hex = ETX_SPLIT_HASH), path + ': ' + IntToStr(Length(z)) + ' B, ' + hex);
    back := nil;
    SetLength(back, Length(d));
    Check((PtaModelDecode(PTA_CODEC_ETX1, g, @z[0], Length(z), @back[0], Length(back)) = msOK)
      and Same(back, d), path + ': decode');
  end;
end;

procedure One;
var g: TPtaGeom; d, z: TBytes;
begin
  if (ParamCount < 4) or not Geometry(ParamStr(2), g) then begin
    Writeln(StdErr, 'test_model c|d WxH,mips in out');
    Halt(2);
  end;
  if ParamCount >= 5 then g.format := StrToIntDef(ParamStr(5), 0);
  d := Load(ParamStr(3));
  if ParamStr(1) = 'c' then begin
    if (QWord(Length(d)) <> PtaGeomBytes(g)) or (Encode(g, d, z) <> msOK) then Halt(1);
  end else begin
    z := nil;
    SetLength(z, PtaGeomBytes(g));
    if PtaModelDecode(PtaModelCodec(g.format), g, @d[0], Length(d), @z[0], Length(z)) <> msOK then Halt(1);
  end;
  Save(ParamStr(4), z);
end;

var dir, path: string; r: TSearchRec; g: TPtaGeom; k: Integer;
begin
  if (ParamStr(1) = 'c') or (ParamStr(1) = 'd') then begin
    One;
    Halt(0);
  end;
  if ParamCount > 0 then dir := IncludeTrailingPathDelimiter(ParamStr(1))
  else dir := 'pas/tests/vectors/';
  if FindFirst(dir + '*.bc7', faAnyFile, r) = 0 then begin
    repeat
      Vector(dir, ChangeFileExt(r.Name, ''), '.bc7', '.pta1', PTA_CODEC_PTA1);
    until FindNext(r) <> 0;
    FindClose(r);
  end;
  if FindFirst(dir + '*.bin', faAnyFile, r) = 0 then begin
    repeat
      if Pos('_bc6', r.Name) > 0 then
        Vector(dir, ChangeFileExt(r.Name, ''), '.bin', '.bch', PTA_CODEC_BCH1)
      else if Pos('_bc', r.Name) > 0 then
        Vector(dir, ChangeFileExt(r.Name, ''), '.bin', '.bcx', PTA_CODEC_BCX1)
      else
        Vector(dir, ChangeFileExt(r.Name, ''), '.bin', '.etx', PTA_CODEC_ETX1);
    until FindNext(r) <> 0;
    FindClose(r);
  end;
  Check(checks > 0, 'no vectors in ' + dir);
  Segmented;
  SegmentedBcx;
  SegmentedBch;
  SegmentedEtx;
  Repack;
  RepackEtc;
  RandSeed := 12345;
  g := Default(TPtaGeom);
  g.format := PTA_BC7;
  g.width := 52; g.height := 20; g.mips := 6;
  Damage(dir, 'mixed_52x20_6', '.bc7', '.pta1', g);
  g.width := 64; g.height := 64; g.mips := 7;
  Damage(dir, 'repeat_64x64_7', '.bc7', '.pta1', g);
  for k := 1 to 5 do begin
    g.format := k;
    g.width := 33; g.height := 17; g.mips := 1;
    Damage(dir, 'rand_bc' + IntToStr(k) + '_33x17_1', '.bin', '.bcx', g);
    g.width := 64; g.height := 64; g.mips := 7;
    Damage(dir, 'ramp_bc' + IntToStr(k) + '_64x64_7', '.bin', '.bcx', g);
  end;
  for k := 0 to 1 do begin
    if k = 0 then g.format := PTA_BC6H else g.format := PTA_BC6HS;
    g.width := 33; g.height := 17; g.mips := 1;
    Damage(dir, 'rand_bc6' + Copy('s', 1, k) + '_33x17_1', '.bin', '.bch', g);
    g.width := 64; g.height := 64; g.mips := 7;
    Damage(dir, 'ramp_bc6' + Copy('s', 1, k) + '_64x64_7', '.bin', '.bch', g);
  end;
  for k := 0 to 3 do begin
    case k of
      0: path := 'etc2rgb';
      1: path := 'etc2rgba1';
      2: path := 'etc2rgba';
    else path := 'eacrg11s';
    end;
    ParseFormat(path, g.format);
    g.width := 33; g.height := 17; g.mips := 1;
    Damage(dir, 'rand_' + path + '_33x17_1', '.bin', '.etx', g, 90);
    g.width := 64; g.height := 64; g.mips := 7;
    Damage(dir, 'ramp_' + path + '_64x64_7', '.bin', '.etx', g, 90);
  end;
  Writeln('test_model: ', checks - fails, ' of ', checks, ' checks passed');
  if fails > 0 then Halt(1);
end.
