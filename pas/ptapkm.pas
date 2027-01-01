{ PKM, the small container of etcpack: a 16-byte header (magic, version, a
  type, the size rounded up to blocks and the true size, big endian) and the
  blocks of one level. The header and whatever follows the blocks are wrapper
  bytes. }
unit ptapkm;

{$I pta.inc}
{$ifopt R-}{$fatal ptapkm: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptapkm: overflow checks ($Q+) are mandatory}{$endif}

interface

uses SysUtils, ptablock, ptaformat;

function IsPkm(const d: TBytes): Boolean;
function ParsePkm(const d: TBytes; var lay: TPtaLayout; out why: string): Boolean;

implementation

const
  PKM_HEADER = 16;

function IsPkm(const d: TBytes): Boolean;
begin
  Result := (Length(d) >= 4) and (d[0] = Ord('P')) and (d[1] = Ord('K')) and (d[2] = Ord('M')) and (d[3] = Ord(' '));
end;

function Be16(const d: TBytes; at: SizeInt): LongWord;
begin
  Result := (LongWord(d[at]) shl 8) or d[at + 1];
end;

function ParsePkm(const d: TBytes; var lay: TPtaLayout; out why: string): Boolean;
var g: TPtaGeom; kind, xw, xh: LongWord; old: Boolean; size: QWord;

  function No(const s: string): Boolean;
  begin why := 'PKM: ' + s; Result := False; end;

begin
  why := '';
  if Length(d) < PKM_HEADER then Exit(No('cut header'));
  old := (d[4] = Ord('1')) and (d[5] = Ord('0'));
  if not old and not ((d[4] = Ord('2')) and (d[5] = Ord('0'))) then Exit(No('unknown version'));
  kind := Be16(d, 6);
  g := Default(TPtaGeom);
  case kind of
    0: g.format := PTA_ETC1;
    1: g.format := PTA_ETC2_RGB;
    3: g.format := PTA_ETC2_RGBA;
    4: g.format := PTA_ETC2_RGBA1;
    5: g.format := PTA_EAC_R11;
    6: g.format := PTA_EAC_RG11;
    7: g.format := PTA_EAC_R11S;
    8: g.format := PTA_EAC_RG11S;
  else
    Exit(No('unknown format ' + IntToStr(kind)));
  end;
  if old and (kind <> 0) then Exit(No('version 1.0 has ETC1 only'));
  xw := Be16(d, 8);
  xh := Be16(d, 10);
  g.width := Be16(d, 12);
  g.height := Be16(d, 14);
  g.mips := 1;
  if not PtaGeomValid(g) then Exit(No('bad size'));
  if (xw <> ((g.width + 3) and not LongWord(3))) or (xh <> ((g.height + 3) and not LongWord(3))) then
    Exit(No('the block size does not match the picture size'));
  size := PtaGeomBytes(g);
  if size > QWord(Length(d) - PKM_HEADER) then Exit(No('cut short'));
  lay.source := PTA_SRC_PKM;
  SetLength(lay.textures, 1);
  lay.textures[0] := g;
  AddWrap(lay, PKM_HEADER);
  AddWhole(lay, 0);
  AddWrap(lay, Length(d) - PKM_HEADER - SizeInt(size));
  Result := True;
end;

end.
