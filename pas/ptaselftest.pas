{ pta selftest (doc/CLI.md): synthetic samples made inside the binary, each
  compressed and extracted. Each .pta has to be the very bytes
  ptaselftest.inc names (its size and BLAKE3-128) and to come back as its
  sample. The sample makers are used by the unit tests too. No game data. }
unit ptaselftest;

{$I pta.inc}
{$ifopt R-}{$fatal ptaselftest: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptaselftest: overflow checks ($Q+) are mandatory}{$endif}

interface

uses SysUtils, ptablock, ptaformat, ptawrap, ptasysinfo;

{ deterministic block data: seed 0 gives random bytes; else BC7 mode 6
  blocks that repeat }
function SampleBlocks(n: SizeInt; seed: LongWord): TBytes;
{ a DDS (DX10 header) of `elements` textures (6 per cube), with `tail` extra bytes }
function SampleDds(w, h, mips, elements: LongWord; cube: Boolean; tail: Integer; seed: LongWord): TBytes;
{ BC7 blocks of every mode, repeating with small changes }
function SampleModes(n: SizeInt): TBytes;
function SampleKtx1(w, h, mips, layers, faces, seed: LongWord): TBytes;
{ levels smallest first, as usual, aligned to 16 }
function SampleKtx2(w, h, mips, layers, faces, seed: LongWord): TBytes;
{ n bytes of BC1 to BC5 blocks: a few, repeating with small changes }
function SampleHalves(n: SizeInt): TBytes;
{ a DDS with the old 128-byte header and a fourCC; cube: six faces }
function SampleFourCC(const fourcc: string; format: Byte; w, h, mips: LongWord; cube: Boolean): TBytes;
{ a PKM 2.0 file of the PKM type `kind` with `tail` extra bytes; format: the
  PTA format that type names }
function SamplePkm(kind, format: Byte; w, h: LongWord; tail: Integer): TBytes;

function RunSelftest(quiet: Boolean; onePath: Boolean = False; only: TCpuPath = cpPlain): Integer;

implementation

uses ptablake3, ptainfo;

{$I ptaselftest.inc}

function SampleBlocks(n: SizeInt; seed: LongWord): TBytes;
var i, k: SizeInt; x: LongWord;

  function Next: Byte;
  begin
    x := x xor LongWord(QWord(x) shl 13);
    x := x xor (x shr 17);
    x := x xor LongWord(QWord(x) shl 5);
    Result := Byte(x shr 11);
  end;

begin
  Result := nil;
  SetLength(Result, n);
  if seed = 0 then begin
    x := 2463534242;
    for i := 0 to n - 1 do Result[i] := Next;
  end else
    for i := 0 to n - 1 do begin
      k := i and 15;
      if k = 0 then Result[i] := $40
      else Result[i] := Byte(seed + LongWord(k) * 7 + LongWord(i shr 9));
    end;
end;

{ n bytes of BC7 blocks of every mode (the reserved one too) that repeat
  with small changes, so that the model both codes and predicts them }
function SampleModes(n: SizeInt): TBytes;
var pool: array[0..8, 0..15] of Byte; m, k: Integer; i: SizeInt; r: TBytes;
begin
  r := SampleBlocks(9 * 16, 0);
  for m := 0 to 8 do
    for k := 0 to 15 do pool[m, k] := r[m * 16 + k];
  for m := 0 to 7 do pool[m, 0] := Byte((pool[m, 0] and not ((2 shl m) - 1)) or (1 shl m));
  pool[8, 0] := 0;
  Result := nil;
  SetLength(Result, n);
  for i := 0 to n div 16 - 1 do begin
    m := (i div 5) mod 9;
    for k := 0 to 15 do Result[i * 16 + k] := pool[m, k];
    if i and 3 = 0 then Result[i * 16 + 15] := Byte(i shr 2);
  end;
end;

function SampleHalves(n: SizeInt): TBytes;
var pool: TBytes; i: SizeInt; m, k: Integer;
begin
  pool := SampleBlocks(7 * 8, 0);
  Result := nil;
  SetLength(Result, n);
  for i := 0 to n div 8 - 1 do begin
    m := (i div 3) mod 7;
    for k := 0 to 7 do Result[i * 8 + k] := pool[m * 8 + k];
    if i and 3 = 0 then Result[i * 8 + 6] := Byte(i shr 2);
  end;
end;

function Elem(w, h, mips: LongWord): SizeInt;
var g: TPtaGeom;
begin
  g.format := PTA_BC7; g.level := 0; g.width := w; g.height := h; g.mips := mips;
  Result := PtaGeomBytes(g);
end;

function LevelSize(w, h: LongWord; lv: Integer): SizeInt;
var g: TPtaGeom;
begin
  g.format := PTA_BC7; g.level := 0; g.width := w; g.height := h; g.mips := 1;
  Result := PtaLevelBytes(g, lv);
end;

procedure Set32(var d: TBytes; at: SizeInt; v: LongWord);
var i: Integer;
begin
  for i := 0 to 3 do d[at + i] := Byte(v shr (8 * i));
end;

procedure Fill(var d: TBytes; at, n: SizeInt; seed: LongWord);
var b: TBytes;
begin
  b := SampleBlocks(n, seed);
  if n > 0 then Move(b[0], d[at], n);
end;

function SampleDds(w, h, mips, elements: LongWord; cube: Boolean; tail: Integer; seed: LongWord): TBytes;
var size: SizeInt; i: Integer;
begin
  size := Elem(w, h, mips) * elements;
  Result := nil;
  SetLength(Result, 148 + size + tail);
  Set32(Result, 0, $20534444);
  Set32(Result, 4, 124);
  Set32(Result, 8, $000A1007);
  Set32(Result, 12, h);
  Set32(Result, 16, w);
  Set32(Result, 28, mips);
  Set32(Result, 76, 32);
  Set32(Result, 80, 4);
  Set32(Result, 84, $30315844);
  Set32(Result, 128, 98);
  Set32(Result, 132, 3);
  if cube then begin
    Set32(Result, 136, 4);
    Set32(Result, 140, elements div 6);
  end else Set32(Result, 140, elements);
  Fill(Result, 148, size, seed);
  for i := 0 to tail - 1 do Result[148 + size + i] := Byte(i + 1);
end;

function SampleKtx1(w, h, mips, layers, faces, seed: LongWord): TBytes;
const ID: array[0..11] of Byte = ($AB, $4B, $54, $58, $20, $31, $31, $BB, $0D, $0A, $1A, $0A);
      KV = 8;
var elements: LongWord; lv: Integer; pos, one: SizeInt;
begin
  elements := faces;
  if layers > 0 then elements := layers * faces;
  Result := nil;
  SetLength(Result, 64 + KV);
  Move(ID, Result[0], 12);
  Set32(Result, 12, $04030201);
  Set32(Result, 20, 1);
  Set32(Result, 28, $8E8C);
  Set32(Result, 32, $1908);
  Set32(Result, 36, w);
  Set32(Result, 40, h);
  Set32(Result, 48, layers);
  Set32(Result, 52, faces);
  Set32(Result, 56, mips);
  Set32(Result, 60, KV);
  Set32(Result, 64, 4);
  Set32(Result, 68, $0076006B);
  pos := 64 + KV;
  for lv := 0 to mips - 1 do begin
    one := LevelSize(w, h, lv);
    SetLength(Result, pos + 4 + one * elements);
    if (layers = 0) and (faces = 6) then Set32(Result, pos, one)
    else Set32(Result, pos, one * elements);
    Fill(Result, pos + 4, one * elements, seed + LongWord(lv));
    pos := Length(Result);
  end;
end;

function SampleKtx2(w, h, mips, layers, faces, seed: LongWord): TBytes;
const ID: array[0..11] of Byte = ($AB, $4B, $54, $58, $20, $32, $30, $BB, $0D, $0A, $1A, $0A);
var elements: LongWord; lv: Integer; pos, size: SizeInt;
begin
  elements := faces;
  if layers > 0 then elements := layers * faces;
  pos := 80 + 24 * mips;
  Result := nil;
  SetLength(Result, pos);
  Move(ID, Result[0], 12);
  Set32(Result, 12, 145);
  Set32(Result, 16, 1);
  Set32(Result, 20, w);
  Set32(Result, 24, h);
  Set32(Result, 32, layers);
  Set32(Result, 36, faces);
  Set32(Result, 40, mips);
  for lv := mips - 1 downto 0 do begin
    size := LevelSize(w, h, lv) * elements;
    pos := (pos + 15) and not SizeInt(15);
    SetLength(Result, pos + size);
    Set32(Result, 80 + 24 * lv, pos);
    Set32(Result, 80 + 24 * lv + 8, size);
    Set32(Result, 80 + 24 * lv + 16, size);
    Fill(Result, pos, size, seed + LongWord(lv));
    pos := pos + size;
  end;
end;

function SampleFourCC(const fourcc: string; format: Byte; w, h, mips: LongWord; cube: Boolean): TBytes;
var g: TPtaGeom; size: SizeInt; i: Integer; blocks: TBytes;
begin
  g.format := format; g.level := 0; g.width := w; g.height := h; g.mips := mips;
  size := PtaGeomBytes(g);
  if cube then size := size * 6;
  Result := nil;
  SetLength(Result, 128 + size);
  Set32(Result, 0, $20534444);
  Set32(Result, 4, 124);
  Set32(Result, 8, $000A1007);
  Set32(Result, 12, h);
  Set32(Result, 16, w);
  Set32(Result, 28, mips);
  Set32(Result, 76, 32);
  Set32(Result, 80, 4);
  for i := 0 to 3 do Result[84 + i] := Ord(fourcc[i + 1]);
  if cube then Set32(Result, 112, $FE00);
  blocks := SampleHalves(size);
  Move(blocks[0], Result[128], size);
end;

function SamplePkm(kind, format: Byte; w, h: LongWord; tail: Integer): TBytes;
var g: TPtaGeom; size: SizeInt; i: Integer; blocks: TBytes;

  procedure Be16(at: SizeInt; v: LongWord);
  begin
    Result[at] := Byte(v shr 8);
    Result[at + 1] := Byte(v);
  end;

begin
  g.format := format; g.level := 0; g.width := w; g.height := h; g.mips := 1;
  size := PtaGeomBytes(g);
  Result := nil;
  SetLength(Result, 16 + size + tail);
  Set32(Result, 0, $204D4B50);
  Result[4] := Ord('2');
  Result[5] := Ord('0');
  Be16(6, kind);
  Be16(8, (w + 3) and not LongWord(3));
  Be16(10, (h + 3) and not LongWord(3));
  Be16(12, w);
  Be16(14, h);
  blocks := SampleHalves(size);
  Move(blocks[0], Result[16], size);
  for i := 0 to tail - 1 do Result[16 + size + i] := Byte(i + 1);
end;

{ the sample blocks after `head` bytes replaced by BC1 to BC5 ones }
procedure Halves(var d: TBytes; head: SizeInt);
var b: TBytes;
begin
  b := SampleHalves(Length(d) - head);
  Move(b[0], d[head], Length(b));
end;

procedure SelftestSample(k: Integer; out data: TBytes; out raw: TRawInput);
begin
  raw := Default(TRawInput);
  case k of
    0: begin
      data := SampleBlocks(Elem(64, 48, 7), 3);
      raw.kind := riRaw;
      raw.geom.format := PTA_BC7; raw.geom.width := 64; raw.geom.height := 48; raw.geom.mips := 7;
    end;
    1: data := SampleDds(32, 32, 6, 3, False, 5, 5);
    2: data := SampleKtx1(16, 16, 5, 0, 6, 9);
    3: data := SampleKtx2(16, 8, 5, 2, 1, 11);
    4: begin
      data := SampleModes(Elem(96, 64, 7));
      raw.kind := riRaw;
      raw.geom.format := PTA_BC7; raw.geom.width := 96; raw.geom.height := 64; raw.geom.mips := 7;
    end;
    5: data := SampleDds(16, 16, 5, 1, False, 0, 0);
    6: data := SampleFourCC('DXT1', PTA_BC1, 64, 48, 7, False);
    7: data := SampleFourCC('DXT3', PTA_BC2, 32, 32, 6, True);
    8: begin                                                    { KTX 1, BC3 }
      data := SampleKtx1(64, 32, 1, 0, 1, 9);
      Set32(data, 28, $83F3);
      Halves(data, 64 + 8 + 4);
    end;
    9: begin                                                    { raw BC4 }
      data := SampleHalves(64 * 64 div 2);
      raw.kind := riRaw;
      raw.format := PTA_BC4;
      raw.geom.width := 64; raw.geom.height := 64; raw.geom.mips := 1;
    end;
    11: begin                                                   { DX10, BC6H unsigned }
      data := SampleDds(32, 32, 6, 2, False, 3, 5);
      Set32(data, 128, 95);
      Halves(data, 148);
    end;
    12: begin                                                   { raw BC6H signed }
      data := SampleHalves(64 * 64);
      raw.kind := riRaw;
      raw.format := PTA_BC6HS;
      raw.geom.width := 64; raw.geom.height := 64; raw.geom.mips := 1;
    end;
    13: begin                                                   { KTX 1, ETC2 RGBA }
      data := SampleKtx1(64, 32, 1, 0, 1, 9);
      Set32(data, 28, $9278);
      Halves(data, 64 + 8 + 4);
    end;
    14: begin                                                   { raw ETC2 RGBA1 with mips }
      data := SampleHalves(1384);
      raw.kind := riRaw;
      raw.format := PTA_ETC2_RGBA1;
      raw.geom.width := 64; raw.geom.height := 32; raw.geom.mips := 7;
    end;
    15: data := SamplePkm(8, PTA_EAC_RG11S, 62, 30, 3);         { PKM, EAC RG11 signed }
  else
    begin                                                       { DX10, BC5 signed }
      data := SampleDds(32, 32, 6, 2, False, 3, 5);
      Set32(data, 128, 84);
      Halves(data, 148);
    end;
  end;
end;

function RunSelftest(quiet: Boolean; onePath: Boolean; only: TCpuPath): Integer;
var k, failed, total: Integer; data, got, back: TBytes; raw: TRawInput; lay: TPtaLayout; c: TPtaContainer;
    ok: Boolean; why, hex, note, err: string; p, before: TCpuPath;
begin
  failed := 0;
  total := 0;
  before := CurrentCpuPath;
  got := nil;
  hex := '';
  for p := Low(TCpuPath) to High(TCpuPath) do begin
    if onePath and (p <> only) then Continue;
    if not SetCpuPath(p) then Continue;
    if not quiet then Writeln('pta selftest: ', SELFTEST_COUNT, ' synthetic samples, on the path ', CPU_PATH_NAMES[p]);
    for k := 0 to SELFTEST_COUNT - 1 do begin
      SelftestSample(k, data, raw);
      why := '';
      Inc(total);
      try
        if not LayoutFor(data, raw, lay, note, err) then why := err
        else if Length(lay.textures) = 0 then why := 'not taken: ' + note
        else begin
          got := PtaPack(data, lay, '', 1, True);
          hex := HexBytes(Blake3_128(got));
          if (Length(got) <> SELFTEST_PTA_SIZE[k]) or (hex <> SELFTEST_HASH[k]) then
            why := 'a different .pta: ' + IntToStr(Length(got)) + ' B, blake3-128 ' + hex;
          if why = '' then begin
            back := PtaUnpack(got, QWord(Length(data)), 1, c, ok);
            if not ok or (Length(back) <> Length(data)) or not CompareMem(@back[0], @data[0], Length(data)) then
              why := 'extracted to other bytes';
          end;
        end;
      except
        on e: Exception do why := 'internal error: ' + e.ClassName + ': ' + e.Message;
      end;
      if why <> '' then begin
        Inc(failed);
        Writeln(StdErr, 'pta: selftest: ', SELFTEST_NAMES[k], ' on ', CPU_PATH_NAMES[p], ': ', why);
      end else if not quiet then
        Writeln('  ', SELFTEST_NAMES[k], ': ', Length(data), ' B -> ', Length(got), ' B, .pta blake3-128 ', hex, ': ok');
    end;
  end;
  SetCpuPath(before);
  if (failed = 0) and (total > 0) then begin
    Writeln('selftest: ', total, ' of ', total, ' checks passed');
    Result := 0;
  end else begin
    Writeln(StdErr, 'pta: selftest: ', failed, ' of ', total, ' checks FAILED. This is a bug in PTA: please run',
            ' pta report and open an issue at ', ISSUES_URL);
    Result := 1;
  end;
end;

end.
