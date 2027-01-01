{ DDS, KTX 1 and KTX 2: what is taken, that the segments rebuild the file
  byte for byte, what is refused, and damaged headers; --raw and --index.
  Synthetic files only. }
program test_wrap;
{$I ../pta.inc}
uses {$ifdef UNIX} cthreads, {$endif} SysUtils, ptablake3, ptablock, ptaformat, ptawrap, ptaselftest;
{$I testutil.inc}

procedure Taken(const d: TBytes; const what: string; source: Byte; textures: Integer);
var lay: TPtaLayout; why: string; back, pta: TBytes; c: TPtaContainer; ok: Boolean;
begin
  if WrapDetect(d, lay, why) <> wkTaken then begin Check(False, what + ': not taken: ' + why); Exit; end;
  Check((lay.source = source) and (Length(lay.textures) = textures), what + ': source and textures');
  back := PtaUnpack(HandPta(d, lay), High(QWord), 2, c, ok);
  Check(ok and Same(back, d), what + ': segments rebuild the file');
  pta := PtaPack(d, lay, 'x', 3, True);
  back := PtaUnpack(pta, High(QWord), 2, c, ok);
  Check(ok and Same(back, d), what + ': round trip');
end;

procedure Refused(const d: TBytes; const what: string);
var lay: TPtaLayout; why: string;
begin
  Check((WrapDetect(d, lay, why) <> wkTaken) and (why <> '') and (Length(lay.textures) = 0), what + ': refused');
end;

function Patch(const d: TBytes; at: Integer; v: LongWord): TBytes;
var i: Integer;
begin
  Result := Copy(d, 0, Length(d));
  for i := 0 to 3 do Result[at + i] := Byte(v shr (8 * i));
end;

{ every truncation and many header changes: refused, or a layout that still
  rebuilds exactly those bytes; never an exception }
procedure Fuzz(const d: TBytes; const what: string);
var i, k: Integer; q: TBytes; ok: Boolean;
const VALUES: array[0..7] of LongWord = (0, 1, 6, 17, $7FFF, $10000, $7FFFFFFF, $FFFFFFFF);

  procedure One(const q: TBytes);
  var lay: TPtaLayout; why: string; back: TBytes; c: TPtaContainer; good: Boolean;
  begin
    try
      if WrapDetect(q, lay, why) = wkTaken then begin
        back := PtaUnpack(HandPta(q, lay), High(QWord), 1, c, good);
        if not good or not Same(back, q) then ok := False;
      end;
    except
      on e: Exception do begin Writeln('  ', e.ClassName, ': ', e.Message); ok := False; end;
    end;
  end;

begin
  ok := True;
  for i := 0 to Length(d) - 1 do
    if (i < 256) or (i mod 37 = 0) then One(Copy(d, 0, i));
  i := 0;
  while (i < 200) and (i + 4 <= Length(d)) do begin
    for k := 0 to High(VALUES) do begin
      q := Patch(d, i, VALUES[k]);
      One(q);
    end;
    Inc(i, 4);
  end;
  Check(ok, what + ': fuzzed');
end;

{ the block format of the first texture, 0 when not taken }
function Fmt(const d: TBytes): Integer;
var lay: TPtaLayout; why: string;
begin
  LayoutInit(lay, PTA_SRC_RAW);
  if (WrapDetect(d, lay, why) <> wkTaken) or (Length(lay.textures) = 0) then Exit(0);
  Result := lay.textures[0].format;
end;

{ the width that gives 32 bytes of blocks over 8 rows of pixels }
function Side(format: Byte): LongWord;
begin
  if format in [PTA_ETC2_RGBA, PTA_EAC_RG11, PTA_EAC_RG11S] then Result := 4 else Result := 8;
end;

const CC: array[0..10] of string = ('DXT1', 'DXT2', 'DXT3', 'DXT4', 'DXT5', 'ATI1', 'BC4U', 'BC4S', 'ATI2', 'BC5U',
    'BC5S');
  CCF: array[0..10] of Byte = (1, 2, 2, 3, 3, 4, 4, 4, 5, 5, 5);
  PKM: array[0..8] of Byte = (16, 17, 0, 19, 18, 20, 22, 21, 23);
  GL: array[0..10] of LongWord = ($8D64, $9274, $9275, $9276, $9277, $9278, $9279, $9270, $9271, $9272, $9273);
  GLF: array[0..10] of Byte = (16, 17, 17, 18, 18, 19, 19, 20, 21, 22, 23);
  VKF: array[147..156] of Byte = (17, 17, 18, 18, 19, 19, 20, 21, 22, 23);
  ETCN: array[16..23] of string = ('etc1', 'ETC2RGB', 'etc2rgba1', 'etc2rgba', 'eacr11', 'eacr11s', 'eacrg11',
    'eacrg11s');
var d: TBytes; g: TPtaGeom; geoms: TGeomArray; why: string; i: Integer; f: Byte;
begin
  cells := 0; failures := 0;

  d := SampleDds(64, 32, 7, 1, False, 0, 3);
  Taken(d, 'DDS', PTA_SRC_DDS, 1);
  Fuzz(d, 'DDS');
  Refused(Copy(d, 0, Length(d) - 1), 'DDS cut by one byte');
  Taken(Patch(d, 84, $31545844), 'DDS old header, the rest as a tail', PTA_SRC_DDS, 1);
  Taken(Patch(d, 128, 94), 'DDS DX10 BC6H typeless', PTA_SRC_DDS, 1);
  Taken(Patch(d, 128, 95), 'DDS DX10 BC6H', PTA_SRC_DDS, 1);
  Taken(Patch(d, 128, 96), 'DDS DX10 BC6H signed', PTA_SRC_DDS, 1);
  Check(Fmt(Patch(d, 128, 95)) = PTA_BC6H, 'DDS UF16 is BC6H');
  Check(Fmt(Patch(d, 128, 96)) = PTA_BC6HS, 'DDS SF16 is BC6H signed');
  Refused(Patch(d, 128, 10), 'DDS DX10 not a block format');
  Taken(Patch(d, 128, 77), 'DDS DX10 BC3', PTA_SRC_DDS, 1);
  Refused(Patch(d, 132, 4), 'DDS volume');
  Refused(Patch(d, 28, 8), 'DDS mips past 1x1');
  Refused(Patch(d, 140, $FFFFFFFF), 'DDS huge array');
  Refused(Patch(d, 16, $FFFFFFFF), 'DDS huge width');
  Taken(SampleDds(5, 3, 3, 4, False, 9, 5), 'DDS array, odd size, tail', PTA_SRC_DDS, 4);
  Taken(SampleDds(16, 16, 5, 12, True, 0, 7), 'DDS cube array', PTA_SRC_DDS, 12);
  Taken(Patch(SampleDds(8, 8, 1, 1, False, 0, 7), 28, 0), 'DDS mip count 0', PTA_SRC_DDS, 1);

  d := SampleKtx1(32, 16, 6, 0, 1, 3);
  Taken(d, 'KTX 1', PTA_SRC_KTX1, 1);
  Fuzz(d, 'KTX 1');
  Refused(Copy(d, 0, Length(d) - 1), 'KTX 1 cut by one byte');
  Check(Fmt(Patch(d, 28, $8E8F)) = PTA_BC6H, 'KTX 1 BC6H');
  Check(Fmt(Patch(d, 28, $8E8E)) = PTA_BC6HS, 'KTX 1 BC6H signed');
  Refused(Patch(d, 28, $93B0), 'KTX 1 ASTC');
  Taken(Patch(d, 28, $83F3), 'KTX 1 BC3', PTA_SRC_KTX1, 1);
  Taken(Patch(d, 28, $8DBE), 'KTX 1 BC5 signed', PTA_SRC_KTX1, 1);
  Refused(Patch(d, 44, 1), 'KTX 1 3D');
  Refused(Patch(d, 12, $01020304), 'KTX 1 big endian');
  Taken(SampleKtx1(16, 16, 5, 0, 6, 9), 'KTX 1 cube', PTA_SRC_KTX1, 6);
  Taken(SampleKtx1(12, 7, 3, 3, 1, 9), 'KTX 1 array', PTA_SRC_KTX1, 3);
  Taken(SampleKtx1(8, 8, 4, 2, 6, 9), 'KTX 1 cube array', PTA_SRC_KTX1, 12);

  d := SampleKtx2(16, 8, 5, 2, 1, 11);
  Taken(d, 'KTX 2 array', PTA_SRC_KTX2, 2);
  Fuzz(d, 'KTX 2');
  Refused(Copy(d, 0, Length(d) - 1), 'KTX 2 cut by one byte');
  Check(Fmt(Patch(d, 12, 143)) = PTA_BC6H, 'KTX 2 BC6H');
  Check(Fmt(Patch(d, 12, 144)) = PTA_BC6HS, 'KTX 2 BC6H signed');
  Refused(Patch(d, 12, 157), 'KTX 2 ASTC');
  Taken(Patch(d, 12, 138), 'KTX 2 BC3', PTA_SRC_KTX2, 2);
  Taken(Patch(d, 12, 142), 'KTX 2 BC5 signed', PTA_SRC_KTX2, 2);
  Refused(Patch(d, 44, 2), 'KTX 2 supercompressed');
  Refused(Patch(d, 80, Length(d)), 'KTX 2 level outside');
  Taken(SampleKtx2(64, 64, 7, 0, 6, 11), 'KTX 2 cube', PTA_SRC_KTX2, 6);

  { the old DDS header: every fourCC, both block sizes, cube maps }
  d := SampleFourCC('DXT1', PTA_BC1, 64, 32, 7, False);
  Taken(d, 'DDS DXT1', PTA_SRC_DDS, 1);
  Fuzz(d, 'DDS DXT1');
  Refused(Copy(d, 0, Length(d) - 1), 'DDS DXT1 cut by one byte');
  Refused(Patch(d, 112, $200000), 'DDS DXT1 volume');
  Refused(Patch(d, 112, $200), 'DDS cube without faces');
  for i := 0 to High(CC) do
    Taken(SampleFourCC(CC[i], CCF[i], 20, 12, 5, False), 'DDS ' + CC[i], PTA_SRC_DDS, 1);
  Taken(SampleFourCC('DXT5', PTA_BC3, 16, 16, 5, True), 'DDS DXT5 cube', PTA_SRC_DDS, 6);
  Check(ParseFormat('bc4', f) and (f = 4) and ParseFormat('BC7', f) and (f = 7) and ParseFormat('bc6h', f) and (f = PTA_BC6H) and ParseFormat('BC6HS', f) and (f = PTA_BC6HS)
        and not ParseFormat('bc6', f) and not ParseFormat('bc8', f)
        and not ParseFormat('bc', f) and not ParseFormat('bc10', f), '--format');
  Check(ParseIndexCsv('h'#10'4,4,1,0,a'#10'8,8,1,8,b'#10, 40, geoms, why, PTA_BC1)
        and (geoms[1].format = PTA_BC1), '--index BC1: ' + why);

  Refused(SampleBlocks(4096, 0), 'noise');
  Refused(nil, 'empty');

  { PKM and the ETC and EAC numbers of KTX 1 and 2 }
  d := SamplePkm(3, PTA_ETC2_RGBA, 30, 18, 0);
  Taken(d, 'PKM', PTA_SRC_PKM, 1);
  Fuzz(d, 'PKM');
  Check(Fmt(d) = PTA_ETC2_RGBA, 'PKM type 3 is ETC2 RGBA');
  Refused(Copy(d, 0, Length(d) - 1), 'PKM cut by one byte');
  Taken(SamplePkm(0, PTA_ETC1, 16, 16, 9), 'PKM ETC1 with a tail', PTA_SRC_PKM, 1);
  for i := 0 to 8 do
    if i <> 2 then
      Check(Fmt(SamplePkm(i, PKM[i], 12, 8, 0)) = PKM[i], 'PKM type ' + IntToStr(i));
  Refused(SamplePkm(2, PTA_ETC2_RGBA, 8, 8, 0), 'PKM type 2');
  d := SamplePkm(1, PTA_ETC2_RGB, 8, 8, 0);
  d[4] := Ord('1');
  Refused(d, 'PKM 1.0 with an ETC2 type');
  d[4] := Ord('3');
  Refused(d, 'PKM 3.0');
  d := SamplePkm(1, PTA_ETC2_RGB, 8, 8, 0);
  d[9] := 12;
  Refused(d, 'PKM with another block size');

  { one level of 32 bytes: 4x8 in 16-byte blocks, 8x8 in 8-byte ones }
  d := SampleKtx1(4, 8, 1, 0, 1, 3);
  for i := 0 to High(GL) do
    Check(Fmt(Patch(Patch(d, 28, GL[i]), 36, Side(GLF[i]))) = GLF[i], 'KTX 1 format ' + IntToHex(GL[i], 4));
  d := SampleKtx2(4, 8, 1, 0, 1, 11);
  for i := 147 to 156 do
    Check(Fmt(Patch(Patch(d, 12, i), 20, Side(VKF[i]))) = VKF[i], 'KTX 2 format ' + IntToStr(i));
  for i := PTA_ETC1 to PTA_EAC_RG11S do
    Check(ParseFormat(ETCN[i], f) and (f = i), '--format ' + ETCN[i]);

  Check(ParseRawSpec('256x128', g) and (g.width = 256) and (g.height = 128) and (g.mips = 1), '--raw WxH');
  Check(ParseRawSpec('4x4,3', g) and (g.mips = 3), '--raw WxH,mips');
  Check(not ParseRawSpec('4x4,4', g), '--raw mips past 1x1');
  Check(not ParseRawSpec('0x4', g) and not ParseRawSpec('65537x1', g) and not ParseRawSpec('4', g) and
        not ParseRawSpec('4x4,', g) and not ParseRawSpec('$10x4', g) and not ParseRawSpec('-4x4', g), '--raw bad');
  Check(ParseIndexCsv('width,height,mips,offset,name'#10'4,4,1,0,a'#10'8,8,1,16,b,c'#10, 80, geoms, why)
        and (Length(geoms) = 2), '--index: ' + why);
  Check(not ParseIndexCsv('h'#10'4,4,1,16,a', 32, geoms, why), '--index gap');
  Check(not ParseIndexCsv('h'#10'4,4,1,0,a', 32, geoms, why), '--index short');
  Check(not ParseIndexCsv('h'#10'8,8,1,0,a', 32, geoms, why), '--index long');
  Check(not ParseIndexCsv('h'#10, 0, geoms, why), '--index empty');
  Check(not ParseIndexCsv('h'#10'x,4,1,0', 16, geoms, why), '--index not a number');

  Done;
end.
