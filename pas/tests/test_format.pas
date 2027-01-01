{ The .pta container: stored, coded and hand-written files, limits, damage,
  and the same bytes on any number of threads. Synthetic data only. }
program test_format;
{$I ../pta.inc}
uses {$ifdef UNIX} cthreads, {$endif} SysUtils, ptablake3, ptalimits, ptablock, ptaformat, ptawrap, ptaselftest;
{$I testutil.inc}

procedure RoundTrip(const orig: TBytes; const lay: TPtaLayout; const what: string; out pta: TBytes);
var back: TBytes; c: TPtaContainer; ok: Boolean; n: Integer;
begin
  pta := PtaPack(orig, lay, 'bin', 1, True);
  for n := 2 to 8 do Check(Same(PtaPack(orig, lay, 'bin', n, True), pta), what + ': same bytes on ' + IntToStr(n) + ' threads');
  back := PtaUnpack(pta, High(QWord), 3, c, ok);
  Check(ok and Same(back, orig), what + ': round trip');
  Check(c.ext = 'bin', what + ': extension');
end;

var d, pta, hand, back: TBytes; lay: TPtaLayout; c: TPtaContainer; ok: Boolean; g: TPtaGeom;
    geoms: TGeomArray; why: string; i: Integer; raised: Boolean;
begin
  cells := 0; failures := 0;

  { stored: nothing to take }
  d := SampleBlocks(1000, 0);
  LayoutInit(lay, PTA_SRC_RAW);
  RoundTrip(d, lay, 'stored', pta);
  Check(PtaStoredBytes(pta) and (Length(pta) = PTA_HEADER + 3 + 1000), 'stored: size');
  Damage(pta, d, 'stored');
  d := nil;
  RoundTrip(d, lay, 'empty', pta);

  { many textures of different sizes, with this build's model }
  SetLength(geoms, 40);
  for i := 0 to High(geoms) do begin
    geoms[i].format := PTA_BC7;
    geoms[i].width := 1 + (i * 7) mod 33;
    geoms[i].height := 1 + (i * 5) mod 29;
    geoms[i].mips := 1;
  end;
  d := nil;
  for i := 0 to High(geoms) do begin
    back := SampleBlocks(PtaGeomBytes(geoms[i]), 1 + i mod 3);
    if Odd(i) then FillChar(back[0], Length(back), 0);   { some that any model shrinks }
    AddBytes(d, back, 0, Length(back));
  end;
  Check(WrapRaw(Length(d), geoms, lay, why), 'raw layout: ' + why);
  RoundTrip(d, lay, '40 textures', pta);
  Writeln('  40 textures: ', Length(d), ' -> ', Length(pta), ' B');
  Damage(pta, d, '40 textures');

  { hand-written, codec 0, with segments of the three kinds }
  g.format := PTA_BC7; g.level := 0; g.width := 8; g.height := 8; g.mips := 4;
  LayoutInit(lay, PTA_SRC_DDS);
  AddTexture(lay, g);
  AddTexture(lay, g);
  AddWrap(lay, 7);
  AddLevel(lay, 0, 3); AddLevel(lay, 0, 2); AddLevel(lay, 0, 1); AddLevel(lay, 0, 0);
  AddWrap(lay, 1);
  AddWhole(lay, 1);
  AddWrap(lay, 3);
  d := SampleBlocks(2 * PtaGeomBytes(g) + 11, 0);
  hand := HandPta(d, lay);
  back := PtaUnpack(hand, High(QWord), 2, c, ok);
  Check(ok and Same(back, d), 'hand-written: round trip');
  Check((Length(c.textures) = 2) and (c.wrapLen = 11) and (c.ext = 'bin'), 'hand-written: headers');
  Damage(hand, d, 'hand-written');

  { a newer PTA's }
  pta := Copy(hand, 0, Length(hand));
  pta[4] := 2;
  raised := False;
  try PtaParse(pta, High(QWord), c); except on EPtaNewer do raised := True; end;
  Check(raised, 'format 2 says newer');
  raised := False;
  try PtaParse(hand, 10, c); except on EPtaLimit do raised := True; end;
  Check(raised, 'over --max-output');

  { textures of several segments: the same bytes on every thread count
    (RoundTrip does that) and damage refused }
  SetLength(geoms, 2);
  geoms[0].width := 4096; geoms[0].height := 264; geoms[0].mips := 13;
  geoms[1].width := 1024; geoms[1].height := 1032; geoms[1].mips := 1;
  geoms[0].format := PTA_BC7; geoms[1].format := PTA_BC7;
  Check((PtaModelSegments(geoms[0]) = 3) and (PtaModelStripes(geoms[0]) = 2), 'segments of 4096x264');
  Check((PtaModelSegments(geoms[1]) = 2) and (PtaModelStripes(geoms[1]) = 2), 'segments of 1024x1032');
  d := SampleBlocks(PtaGeomBytes(geoms[0]) + PtaGeomBytes(geoms[1]), 0);
  for i := 0 to High(d) do d[i] := 0;
  i := 0;
  while i < Length(d) do begin
    d[i] := $40;
    d[i + 9] := Byte(i div 4096);
    Inc(i, 16);
  end;
  Check(WrapRaw(Length(d), geoms, lay, why), 'raw layout: ' + why);
  RoundTrip(d, lay, 'segmented textures', pta);
  { a few changed bytes only: Damage would decode it thousands of times }
  for i := 1 to 12 do begin
    hand := Copy(pta);
    hand[Length(hand) * i div 13] := hand[Length(hand) * i div 13] xor $55;
    Check(Survives(hand, d), 'segmented textures: damage ' + IntToStr(i));
  end;

  { the same for bcx1, whose stripes are larger }
  geoms[0].width := 4096; geoms[0].height := 1032; geoms[0].mips := 13;
  geoms[1].width := 4096; geoms[1].height := 1032; geoms[1].mips := 1;
  geoms[0].format := PTA_BC1; geoms[1].format := PTA_BC5;
  Check((PtaModelSegments(geoms[0]) = 3) and (PtaModelStripes(geoms[0]) = 2), 'segments of a BC1 4096x1032');
  Check((PtaModelSegments(geoms[1]) = 2) and (PtaModelStripes(geoms[1]) = 2), 'segments of a BC5 4096x1032');
  d := nil;
  SetLength(d, PtaGeomBytes(geoms[0]) + PtaGeomBytes(geoms[1]));
  i := 0;
  while i < Length(d) do begin
    d[i] := Byte(i div 8192);
    Inc(i, 8);
  end;
  Check(WrapRaw(Length(d), geoms, lay, why), 'raw layout: ' + why);
  RoundTrip(d, lay, 'segmented BC1 and BC5', pta);
  for i := 1 to 12 do begin
    hand := Copy(pta);
    hand[Length(hand) * i div 13] := hand[Length(hand) * i div 13] xor $55;
    Check(Survives(hand, d), 'segmented BC1 and BC5: damage ' + IntToStr(i));
  end;

  { and for bch1, whose model is slower: one texture, fewer passes }
  geoms[0].width := 4096; geoms[0].height := 264; geoms[0].mips := 13; geoms[0].format := PTA_BC6HS;
  Check((PtaModelSegments(geoms[0]) = 3) and (PtaModelStripes(geoms[0]) = 2), 'segments of a BC6H 4096x264');
  d := nil;
  SetLength(d, PtaGeomBytes(geoms[0]));
  i := 0;
  while i < Length(d) do begin
    d[i] := Byte(i div 8192);
    Inc(i, 16);
  end;
  LayoutInit(lay, PTA_SRC_RAW);
  AddTexture(lay, geoms[0]);
  pta := PtaPack(d, lay, 'bin', 1, False);
  Check(Same(PtaPack(d, lay, 'bin', 4, False), pta), 'segmented BC6H: same bytes on 4 threads');
  back := PtaUnpack(pta, High(QWord), 3, c, ok);
  Check(ok and Same(back, d), 'segmented BC6H: round trip');
  for i := 1 to 3 do begin
    hand := Copy(pta);
    hand[Length(hand) * i div 4] := hand[Length(hand) * i div 4] xor $55;
    Check(Survives(hand, d), 'segmented BC6H: damage ' + IntToStr(i));
  end;

  { and etx1: two stripes and a tail on 4 threads }
  geoms[0].width := 4096; geoms[0].height := 1032; geoms[0].mips := 13; geoms[0].format := PTA_ETC2_RGB;
  Check((PtaModelSegments(geoms[0]) = 3) and (PtaModelStripes(geoms[0]) = 2), 'segments of an ETC2 4096x1032');
  d := nil;
  SetLength(d, PtaGeomBytes(geoms[0]));
  i := 0;
  while i < Length(d) do begin
    d[i] := Byte(i div 8192);
    Inc(i, 8);
  end;
  LayoutInit(lay, PTA_SRC_RAW);
  AddTexture(lay, geoms[0]);
  pta := PtaPack(d, lay, 'bin', 1, False);
  Check(Same(PtaPack(d, lay, 'bin', 4, False), pta), 'segmented ETC2: same bytes on 4 threads');
  back := PtaUnpack(pta, High(QWord), 3, c, ok);
  Check(ok and Same(back, d), 'segmented ETC2: round trip');

  { an exception inside the decoder is a bug, not damaged data }
  PtaTestDecodeBug := True;
  i := 0;
  try
    d := SampleBlocks(4096, 0);
    FillChar(d[0], Length(d), 0);
    SetLength(geoms, 1);
    geoms[0].format := PTA_BC7; geoms[0].width := 64; geoms[0].height := 64; geoms[0].mips := 1;
    Check(WrapRaw(Length(d), geoms, lay, why), 'bug layout');
    PtaTestDecodeBug := False;
    pta := PtaPack(d, lay, '', 1, True);
    Check(not PtaStoredBytes(pta), 'bug: a coded .pta');
    PtaTestDecodeBug := True;
    back := PtaUnpack(pta, High(QWord), 2, c, ok);
  except
    on EPtaBug do i := 1;
    on EPtaData do i := 2;
  end;
  PtaTestDecodeBug := False;
  Check(i = 1, 'a decoder exception is EPtaBug');

  Done;
end.
