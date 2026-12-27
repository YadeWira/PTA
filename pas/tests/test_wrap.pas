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

var d: TBytes; g: TPtaGeom; geoms: TGeomArray; why: string;
begin
  cells := 0; failures := 0;

  d := SampleDds(64, 32, 7, 1, False, 0, 3);
  Taken(d, 'DDS', PTA_SRC_DDS, 1);
  Fuzz(d, 'DDS');
  Refused(Copy(d, 0, Length(d) - 1), 'DDS cut by one byte');
  Refused(Patch(d, 84, $31545844), 'DDS DXT1');
  Refused(Patch(d, 128, 71), 'DDS DX10 BC1');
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
  Refused(Patch(d, 28, $83F0), 'KTX 1 BC1');
  Refused(Patch(d, 44, 1), 'KTX 1 3D');
  Refused(Patch(d, 12, $01020304), 'KTX 1 big endian');
  Taken(SampleKtx1(16, 16, 5, 0, 6, 9), 'KTX 1 cube', PTA_SRC_KTX1, 6);
  Taken(SampleKtx1(12, 7, 3, 3, 1, 9), 'KTX 1 array', PTA_SRC_KTX1, 3);
  Taken(SampleKtx1(8, 8, 4, 2, 6, 9), 'KTX 1 cube array', PTA_SRC_KTX1, 12);

  d := SampleKtx2(16, 8, 5, 2, 1, 11);
  Taken(d, 'KTX 2 array', PTA_SRC_KTX2, 2);
  Fuzz(d, 'KTX 2');
  Refused(Copy(d, 0, Length(d) - 1), 'KTX 2 cut by one byte');
  Refused(Patch(d, 12, 133), 'KTX 2 BC1');
  Refused(Patch(d, 44, 2), 'KTX 2 supercompressed');
  Refused(Patch(d, 80, Length(d)), 'KTX 2 level outside');
  Taken(SampleKtx2(64, 64, 7, 0, 6, 11), 'KTX 2 cube', PTA_SRC_KTX2, 6);

  Refused(SampleBlocks(4096, 0), 'noise');
  Refused(nil, 'empty');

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
