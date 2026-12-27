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
  g.format := PTA_BC7; g.width := 8; g.height := 8; g.mips := 4;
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
