{ pta1 against the vectors in pas/tests/vectors: each .bc7 (synthetic,
  named kind_WxH_mips) codes to the very bytes of its .pta1, on every CPU
  path, and decodes back. The .pta1 are the reference coder's.
    test_model [vector folder]
    test_model c|d WxH,mips in out    one texture, coded stream only }
program test_model;

{$I pta.inc}

uses SysUtils, Classes, ptablock, ptablake3, ptamodel, ptasysinfo;

var fails, checks: Integer;

const
  { the coded form of Segmented's texture, its table of lengths included.
    Too large a texture to keep as a file: it is made here. These bytes are
    this coder's (the .pta1 files are the reference coder's). }
  SPLIT_SIZE = 133233;
  SPLIT_HASH = '86c1725e01950a7999e31ffddf184fa9';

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

procedure Vector(const dir, name: string);
var g: TPtaGeom; d, want, z, back: TBytes; parts: TStringList; p: TCpuPath; n: SizeUInt; path: string;
begin
  parts := TStringList.Create;
  try
    parts.Delimiter := '_';
    parts.DelimitedText := name;
    Check((parts.Count = 3) and Geometry(parts[1] + ',' + parts[2], g), name + ': the name');
  finally
    parts.Free;
  end;
  d := Load(dir + name + '.bc7');
  want := Load(dir + name + '.pta1');
  for p := Low(TCpuPath) to High(TCpuPath) do begin
    if not SetCpuPath(p) then Continue;
    path := name + ' on ' + CPU_PATH_NAMES[p];
    Check((Encode(g, d, z) = msOK) and Same(z, want), path + ': encode');
    back := nil;
    SetLength(back, Length(d));
    Check((PtaModelDecode(PTA_CODEC_PTA1, g, @want[0], Length(want), @back[0], Length(back)) = msOK)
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
procedure Damage(const dir, name: string; const g: TPtaGeom);
var d, z, q, back: TBytes; i, k: Integer; r: TPtaModelStatus;
begin
  d := Load(dir + name + '.bc7');
  z := Load(dir + name + '.pta1');
  back := nil;
  SetLength(back, Length(d));
  for k := 0 to 299 do begin
    q := Copy(z);
    case k mod 3 of
      0: SetLength(q, Random(Length(z)));
      1: q[Random(Length(q))] := q[Random(Length(q))] xor (1 shl Random(8));
    else
      for i := 0 to High(q) do q[i] := Random(256);
    end;
    if Length(q) = 0 then
      r := PtaModelDecode(PTA_CODEC_PTA1, g, nil, 0, @back[0], Length(back))
    else
      r := PtaModelDecode(PTA_CODEC_PTA1, g, @q[0], Length(q), @back[0], Length(back));
    Check(r in [msOK, msData], name + ': damaged stream ' + IntToStr(k));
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

procedure One;
var g: TPtaGeom; d, z: TBytes;
begin
  if (ParamCount <> 4) or not Geometry(ParamStr(2), g) then begin
    Writeln(StdErr, 'test_model c|d WxH,mips in out');
    Halt(2);
  end;
  d := Load(ParamStr(3));
  if ParamStr(1) = 'c' then begin
    if (QWord(Length(d)) <> PtaGeomBytes(g)) or (Encode(g, d, z) <> msOK) then Halt(1);
  end else begin
    z := nil;
    SetLength(z, PtaGeomBytes(g));
    if PtaModelDecode(PTA_CODEC_PTA1, g, @d[0], Length(d), @z[0], Length(z)) <> msOK then Halt(1);
  end;
  Save(ParamStr(4), z);
end;

var dir: string; r: TSearchRec; g: TPtaGeom;
begin
  if (ParamStr(1) = 'c') or (ParamStr(1) = 'd') then begin
    One;
    Halt(0);
  end;
  if ParamCount > 0 then dir := IncludeTrailingPathDelimiter(ParamStr(1))
  else dir := 'pas/tests/vectors/';
  if FindFirst(dir + '*.bc7', faAnyFile, r) = 0 then begin
    repeat
      Vector(dir, ChangeFileExt(r.Name, ''));
    until FindNext(r) <> 0;
    FindClose(r);
  end;
  Check(checks > 0, 'no vectors in ' + dir);
  Segmented;
  RandSeed := 12345;
  g := Default(TPtaGeom);
  g.format := PTA_BC7;
  g.width := 52; g.height := 20; g.mips := 6;
  Damage(dir, 'mixed_52x20_6', g);
  g.width := 64; g.height := 64; g.mips := 7;
  Damage(dir, 'repeat_64x64_7', g);
  Writeln('test_model: ', checks - fails, ' of ', checks, ' checks passed');
  if fails > 0 then Halt(1);
end.
