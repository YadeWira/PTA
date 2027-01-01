{ KTX 1 and KTX 2 with BC1 to BC7, ETC1, ETC2 or EAC blocks, 2D, array or cube map. The headers, the
  key/value data, the size fields, padding and any tail are wrapper bytes;
  only the block data is taken out, so nothing is rebuilt from parsed
  fields. A texture is one array layer or face with its mip chain. }
unit ptaktx;

{$I pta.inc}
{$ifopt R-}{$fatal ptaktx: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptaktx: overflow checks ($Q+) are mandatory}{$endif}

interface

uses SysUtils, ptablock, ptaformat;

function IsKtx1(const d: TBytes): Boolean;
function IsKtx2(const d: TBytes): Boolean;
function ParseKtx1(const d: TBytes; var lay: TPtaLayout; out why: string): Boolean;
function ParseKtx2(const d: TBytes; var lay: TPtaLayout; out why: string): Boolean;

implementation

uses ptalimits, ptadds;

const
  KTX1_ID: array[0..11] of Byte = ($AB, $4B, $54, $58, $20, $31, $31, $BB, $0D, $0A, $1A, $0A);
  KTX2_ID: array[0..11] of Byte = ($AB, $4B, $54, $58, $20, $32, $30, $BB, $0D, $0A, $1A, $0A);

function HasId(const d: TBytes; const id: array of Byte): Boolean;
var i: Integer;
begin
  if Length(d) < Length(id) then Exit(False);
  for i := 0 to High(id) do
    if d[i] <> id[i] then Exit(False);
  Result := True;
end;

function IsKtx1(const d: TBytes): Boolean;
begin Result := HasId(d, KTX1_ID); end;

function IsKtx2(const d: TBytes): Boolean;
begin Result := HasId(d, KTX2_ID); end;

{ the geometry and element count shared by both; '' or why not }
function Shape(format: Byte; w, h, depth, layers, faces, mips: LongWord; out g: TPtaGeom; out elements: LongWord): string;
begin
  g := Default(TPtaGeom);
  elements := 0;
  if depth <> 0 then Exit('3D textures are not taken');
  if (faces <> 1) and (faces <> 6) then Exit('bad face count');
  if layers = 0 then layers := 1;
  if layers > MAX_TEXTURES then Exit('too many layers');
  elements := layers * faces;
  if elements > MAX_TEXTURES then Exit('too many layers');
  if mips = 0 then mips := 1;
  if mips > PTA_MAX_MIPS then Exit('mip count past 1x1');
  g.format := format;
  g.width := w;
  g.height := h;
  g.mips := mips;
  if not PtaGeomValid(g) then Exit('bad size or mip count');
  Result := '';
end;

{ a GL internal format / a VkFormat -> PTA_BCn, 0 if not taken }
function GlFormat(v: LongWord): Byte;
begin
  case v of
    $83F0, $83F1, $8C4C, $8C4D: Result := PTA_BC1;
    $83F2, $8C4E: Result := PTA_BC2;
    $83F3, $8C4F: Result := PTA_BC3;
    $8DBB, $8DBC: Result := PTA_BC4;
    $8DBD, $8DBE: Result := PTA_BC5;
    $8E8C, $8E8D: Result := PTA_BC7;
    $8E8E: Result := PTA_BC6HS;
    $8E8F: Result := PTA_BC6H;
    $8D64: Result := PTA_ETC1;
    $9270: Result := PTA_EAC_R11;
    $9271: Result := PTA_EAC_R11S;
    $9272: Result := PTA_EAC_RG11;
    $9273: Result := PTA_EAC_RG11S;
    $9274, $9275: Result := PTA_ETC2_RGB;
    $9276, $9277: Result := PTA_ETC2_RGBA1;
    $9278, $9279: Result := PTA_ETC2_RGBA;
  else Result := 0;
  end;
end;

function VkFormat(v: LongWord): Byte;
begin
  case v of
    131..134: Result := PTA_BC1;
    135, 136: Result := PTA_BC2;
    137, 138: Result := PTA_BC3;
    139, 140: Result := PTA_BC4;
    141, 142: Result := PTA_BC5;
    143: Result := PTA_BC6H;
    144: Result := PTA_BC6HS;
    145, 146: Result := PTA_BC7;
    147, 148: Result := PTA_ETC2_RGB;
    149, 150: Result := PTA_ETC2_RGBA1;
    151, 152: Result := PTA_ETC2_RGBA;
    153: Result := PTA_EAC_R11;
    154: Result := PTA_EAC_R11S;
    155: Result := PTA_EAC_RG11;
    156: Result := PTA_EAC_RG11S;
  else Result := 0;
  end;
end;

function ParseKtx1(const d: TBytes; var lay: TPtaLayout; out why: string): Boolean;
var g: TPtaGeom; elements, e, kv, fmt, layers, faces, size: LongWord; lv: Integer; pos, mark: SizeInt;
    one, total: QWord; format: Byte;

  function No(const s: string): Boolean;
  begin why := 'KTX: ' + s; Result := False; end;

begin
  why := '';
  if Length(d) < 64 then Exit(No('cut header'));
  if Le32(d, 12) <> $04030201 then Exit(No('big endian is not taken'));
  fmt := Le32(d, 28);
  format := GlFormat(fmt);
  if (Le32(d, 16) <> 0) or (format = 0) then Exit(No('not a block format PTA takes (BC, ETC or EAC)'));
  layers := Le32(d, 48);
  faces := Le32(d, 52);
  why := Shape(format, Le32(d, 36), Le32(d, 40), Le32(d, 44), layers, faces, Le32(d, 56), g, elements);
  if why <> '' then Exit(No(why));
  kv := Le32(d, 60);
  if (kv > LongWord(Length(d) - 64)) then Exit(No('key/value data past the end'));
  lay.source := PTA_SRC_KTX1;
  SetLength(lay.textures, elements);
  for e := 0 to elements - 1 do lay.textures[e] := g;
  pos := 64 + SizeInt(kv);
  mark := 0;                { where the wrapper bytes not yet added start }
  for lv := 0 to g.mips - 1 do begin
    if Length(d) - pos < 4 then Exit(No('cut short'));
    size := Le32(d, pos);
    Inc(pos, 4);
    one := PtaLevelBytes(g, lv);
    total := one * elements;
    if total > QWord(Length(d) - pos) then Exit(No('cut short'));
    { a cube map that is not an array gives the size of one face }
    if (layers = 0) and (faces = 6) then begin
      if size <> one then Exit(No('unexpected imageSize'));
    end else if size <> total then Exit(No('unexpected imageSize'));
    AddWrap(lay, pos - mark);
    for e := 0 to elements - 1 do AddLevel(lay, e, lv);
    { blocks are 8 or 16 bytes: no cube nor mip padding }
    Inc(pos, SizeInt(total));
    mark := pos;
  end;
  AddWrap(lay, Length(d) - mark);
  Result := True;
end;

function ParseKtx2(const d: TBytes; var lay: TPtaLayout; out why: string): Boolean;
var g: TPtaGeom; format: Byte; elements, e, vk: LongWord; lv, i, j, t: Integer; pos: SizeInt; one: QWord;
    ofs: array[0..PTA_MAX_MIPS - 1] of QWord;
    order: array[0..PTA_MAX_MIPS - 1] of Integer;

  function No(const s: string): Boolean;
  begin why := 'KTX2: ' + s; Result := False; end;

  function Le64(at: SizeInt): QWord;
  begin Result := QWord(Le32(d, at)) or (QWord(Le32(d, at + 4)) shl 32); end;

begin
  why := '';
  if Length(d) < 80 then Exit(No('cut header'));
  vk := Le32(d, 12);
  format := VkFormat(vk);
  if format = 0 then Exit(No('not a block format PTA takes (BC, ETC or EAC)'));
  if Le32(d, 44) <> 0 then Exit(No('supercompressed data is not taken'));
  why := Shape(format, Le32(d, 20), Le32(d, 24), Le32(d, 28), Le32(d, 32), Le32(d, 36), Le32(d, 40), g, elements);
  if why <> '' then Exit(No(why));
  if Length(d) < 80 + 24 * g.mips then Exit(No('cut level index'));
  for lv := 0 to g.mips - 1 do begin
    ofs[lv] := Le64(80 + 24 * lv);
    one := PtaLevelBytes(g, lv) * elements;
    if Le64(80 + 24 * lv + 8) <> one then Exit(No('unexpected level size'));
    if (ofs[lv] < QWord(80 + 24 * g.mips)) or (ofs[lv] > QWord(Length(d))) or
       (one > QWord(Length(d)) - ofs[lv]) then Exit(No('a level outside the file'));
    order[lv] := lv;
  end;
  { in file order (usually the smallest first) }
  for i := 1 to g.mips - 1 do begin
    t := order[i]; j := i - 1;
    while (j >= 0) and (ofs[order[j]] > ofs[t]) do begin order[j + 1] := order[j]; Dec(j); end;
    order[j + 1] := t;
  end;
  lay.source := PTA_SRC_KTX2;
  SetLength(lay.textures, elements);
  for e := 0 to elements - 1 do lay.textures[e] := g;
  pos := 0;
  for i := 0 to g.mips - 1 do begin
    lv := order[i];
    if ofs[lv] < QWord(pos) then Exit(No('levels overlap'));
    AddWrap(lay, SizeInt(ofs[lv]) - pos);
    for e := 0 to elements - 1 do AddLevel(lay, e, lv);
    pos := SizeInt(ofs[lv] + PtaLevelBytes(g, lv) * elements);
  end;
  AddWrap(lay, Length(d) - pos);
  Result := True;
end;

end.
