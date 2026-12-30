{ DDS: a 2D texture, texture array or cube map with a DX10 header and BC7
  blocks (DXGI 97, 98, 99). The header, and whatever follows the last level,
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
  HEADERS = 4 + 124 + 20;
var g: TPtaGeom; mips, fourcc, dxgi, dim, misc, arr, elements, e: LongWord; size, one: QWord; pos: SizeInt;

  function No(const s: string): Boolean;
  begin why := s; Result := False; end;

begin
  why := '';
  if (Length(d) < 128) or (Le32(d, 4) <> 124) or (Le32(d, 76) <> 32) then Exit(No('DDS: bad or cut header'));
  if Le32(d, 80) and DDPF_FOURCC = 0 then Exit(No('DDS: not block compressed'));
  fourcc := Le32(d, 84);
  if fourcc <> $30315844 then begin    { "DX10" }
    case fourcc of
      $31545844, $33545844, $35545844, $32545844, $34545844:
        Exit(No('DDS: BC1 to BC3 are not taken in this version'));
    end;
    Exit(No('DDS: not BC7'));
  end;
  if Length(d) < HEADERS then Exit(No('DDS: cut DX10 header'));
  dxgi := Le32(d, 128); dim := Le32(d, 132); misc := Le32(d, 136); arr := Le32(d, 140);
  case dxgi of
    97, 98, 99: ;
    70..78: Exit(No('DDS: BC1 to BC3 are not taken in this version'));
  else
    Exit(No('DDS: not BC7 (DXGI format ' + IntToStr(dxgi) + ')'));
  end;
  if (dim <> 3) or (Le32(d, 112) and CAPS2_VOLUME <> 0) then Exit(No('DDS: not a 2D texture (volume or 1D)'));
  g.format := PTA_BC7; g.level := 0;
  g.height := Le32(d, 12);
  g.width := Le32(d, 16);
  mips := Le32(d, 28);
  if mips = 0 then mips := 1;
  if mips > PTA_MAX_MIPS then Exit(No('DDS: mip count past 1x1'));
  g.mips := mips;
  if not PtaGeomValid(g) then Exit(No('DDS: bad size or mip count'));
  if (arr < 1) or (arr > MAX_TEXTURES) then Exit(No('DDS: bad array size'));
  if misc and 4 <> 0 then elements := arr * 6 else elements := arr;
  if elements > MAX_TEXTURES then Exit(No('DDS: too many array elements'));
  one := PtaGeomBytes(g);
  if one > (QWord(Length(d)) - HEADERS) div elements then Exit(No('DDS: cut short'));
  size := one * elements;
  lay.source := PTA_SRC_DDS;
  SetLength(lay.textures, elements);
  AddWrap(lay, HEADERS);
  for e := 0 to elements - 1 do begin
    lay.textures[e] := g;
    AddWhole(lay, e);
  end;
  pos := HEADERS + SizeInt(size);
  AddWrap(lay, Length(d) - pos);
  Result := True;
end;

end.
