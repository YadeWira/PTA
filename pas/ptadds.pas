{ DDS: a 2D texture, texture array or cube map with BC1 to BC7 blocks,
  named by a DX10 header (DXGI 70..84, 94..99) or, for BC1 to BC5, by
  the old fourCC (DXT1..DXT5, ATI1, ATI2, BC4U, BC4S, BC5U, BC5S). UNORM,
  sRGB and SNORM are the same to the coder. The header, and whatever follows the last level,
  are wrapper bytes: nothing is rebuilt from parsed fields. }
unit ptadds;

{$I pta.inc}
{$ifopt R-}{$fatal ptadds: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptadds: overflow checks ($Q+) are mandatory}{$endif}

interface

uses SysUtils, ptablock, ptaformat;

function IsDds(const d: TBytes): Boolean;
{ False with why when PTA does not take it }
function ParseDds(const d: TBytes; var lay: TPtaLayout; out why: string): Boolean;

function Le32(const d: TBytes; at: SizeInt): LongWord;

implementation

uses ptalimits;

function Le32(const d: TBytes; at: SizeInt): LongWord;
begin
  Result := LongWord(d[at]) or (LongWord(d[at + 1]) shl 8) or (LongWord(d[at + 2]) shl 16) or
            (LongWord(d[at + 3]) shl 24);
end;

function IsDds(const d: TBytes): Boolean;
begin
  Result := (Length(d) >= 4) and (Le32(d, 0) = $20534444);
end;

function ParseDds(const d: TBytes; var lay: TPtaLayout; out why: string): Boolean;
const
  DDPF_FOURCC = 4;
  CAPS2_VOLUME = $200000;
  CAPS2_CUBEMAP = $200;
var g: TPtaGeom; mips, fourcc, dxgi, dim, misc, arr, elements, e, faces, caps2: LongWord; headers: SizeInt;
    legacy: Boolean; format: Byte; size, one: QWord; pos: SizeInt;

  function No(const s: string): Boolean;
  begin why := s; Result := False; end;

begin
  why := '';
  if (Length(d) < 128) or (Le32(d, 4) <> 124) or (Le32(d, 76) <> 32) then Exit(No('DDS: bad or cut header'));
  if Le32(d, 80) and DDPF_FOURCC = 0 then Exit(No('DDS: not block compressed'));
  fourcc := Le32(d, 84);
  legacy := fourcc <> $30315844;       { not "DX10" }
  arr := 1;
  faces := 1;
  if legacy then begin
    headers := 4 + 124;
    case fourcc of
      $31545844: format := PTA_BC1;                                   { DXT1 }
      $32545844, $33545844: format := PTA_BC2;                        { DXT2, DXT3 }
      $34545844, $35545844: format := PTA_BC3;                        { DXT4, DXT5 }
      $31495441, $55344342, $53344342: format := PTA_BC4;             { ATI1, BC4U, BC4S }
      $32495441, $55354342, $53354342: format := PTA_BC5;             { ATI2, BC5U, BC5S }
    else
      Exit(No('DDS: not a block format PTA takes (BC1 to BC7)'));
    end;
    caps2 := Le32(d, 112);
    if caps2 and CAPS2_VOLUME <> 0 then Exit(No('DDS: not a 2D texture (volume)'));
    if caps2 and CAPS2_CUBEMAP <> 0 then begin
      faces := 0;
      for e := 10 to 15 do
        if caps2 and (LongWord(1) shl e) <> 0 then Inc(faces);
      if faces = 0 then Exit(No('DDS: a cube map without faces'));
    end;
  end else begin
    headers := 4 + 124 + 20;
    if Length(d) < headers then Exit(No('DDS: cut DX10 header'));
    dxgi := Le32(d, 128); dim := Le32(d, 132); misc := Le32(d, 136); arr := Le32(d, 140);
    case dxgi of
      70..72: format := PTA_BC1;
      73..75: format := PTA_BC2;
      76..78: format := PTA_BC3;
      79..81: format := PTA_BC4;
      82..84: format := PTA_BC5;
      94, 95: format := PTA_BC6H;       { typeless and UF16 }
      96: format := PTA_BC6HS;          { SF16 }
      97..99: format := PTA_BC7;
    else
      Exit(No('DDS: not a block format PTA takes (DXGI format ' + IntToStr(dxgi) + ')'));
    end;
    if (dim <> 3) or (Le32(d, 112) and CAPS2_VOLUME <> 0) then Exit(No('DDS: not a 2D texture (volume or 1D)'));
    if misc and 4 <> 0 then faces := 6;
  end;
  g.format := format; g.level := 0;
  g.height := Le32(d, 12);
  g.width := Le32(d, 16);
  mips := Le32(d, 28);
  if mips = 0 then mips := 1;
  if mips > PTA_MAX_MIPS then Exit(No('DDS: mip count past 1x1'));
  g.mips := mips;
  if not PtaGeomValid(g) then Exit(No('DDS: bad size or mip count'));
  if (arr < 1) or (arr > MAX_TEXTURES) then Exit(No('DDS: bad array size'));
  elements := arr * faces;
  if elements > MAX_TEXTURES then Exit(No('DDS: too many array elements'));
  one := PtaGeomBytes(g);
  if one > (QWord(Length(d)) - headers) div elements then Exit(No('DDS: cut short'));
  size := one * elements;
  lay.source := PTA_SRC_DDS;
  SetLength(lay.textures, elements);
  AddWrap(lay, headers);
  for e := 0 to elements - 1 do begin
    lay.textures[e] := g;
    AddWhole(lay, e);
  end;
  pos := headers + SizeInt(size);
  AddWrap(lay, Length(d) - pos);
  Result := True;
end;

end.
