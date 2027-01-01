{ What an input is, by its content and never by its name, and how it splits
  into textures and wrapper bytes; and headerless block data, whose geometry
  the caller gives (--raw, --index, the library's calls). }
unit ptawrap;

{$I pta.inc}
{$ifopt R-}{$fatal ptawrap: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptawrap: overflow checks ($Q+) are mandatory}{$endif}

interface

uses SysUtils, Classes, ptablock, ptaformat;

type
  TGeomArray = array of TPtaGeom;
  { how headerless data is to be read (--raw, --index) }
  TRawKind = (riNone, riRaw, riIndex);
  TRawInput = record
    kind: TRawKind;
    geom: TPtaGeom;       { riRaw }
    format: Byte;         { --format: PTA_BCn of headerless data; 0 = BC7 }
    csv: string;          { riIndex: the file's text }
  end;
  TWrapKind = (wkUnknown,     { not a container PTA knows }
               wkTaken,       { lay describes it }
               wkNotTaken);   { a known container PTA does not take: why }

function WrapDetect(const d: TBytes; out lay: TPtaLayout; out why: string): TWrapKind;

{ How to take d apart. True with no textures in lay: store it, `note` says
  why. False: the caller's geometry does not fit the data, `err` says so. }
function LayoutFor(const d: TBytes; const raw: TRawInput; out lay: TPtaLayout; out note, err: string): Boolean;

{ "bc1" to "bc7", "bc6h" and "bc6hs" (signed), "etc1", "etc2rgb",
  "etc2rgba1", "etc2rgba", "eacr11", "eacr11s", "eacrg11", "eacrg11s"
  (--format) }
function ParseFormat(const s: string; out f: Byte): Boolean;
{ "WxH" or "WxH,mips" (BC7 until the caller sets the format) }
function ParseRawSpec(const s: string; out g: TPtaGeom): Boolean;
{ A CSV of textures: a header line, then width,height,mips,offset,name rows,
  contiguous from 0 and covering dataSize. Names are not kept. }
function ParseIndexCsv(const csv: string; dataSize: QWord; out geoms: TGeomArray; out why: string;
  format: Byte = PTA_BC7): Boolean;
{ the layout of headerless data of those textures; False with why when the
  size is not what they give }
function WrapRaw(dataSize: QWord; const geoms: array of TPtaGeom; out lay: TPtaLayout; out why: string): Boolean;

implementation

uses ptalimits, ptadds, ptaktx, ptapkm;

function WrapDetect(const d: TBytes; out lay: TPtaLayout; out why: string): TWrapKind;
var ok: Boolean;
begin
  LayoutInit(lay, PTA_SRC_RAW);
  why := '';
  if IsDds(d) then ok := ParseDds(d, lay, why)
  else if IsKtx1(d) then ok := ParseKtx1(d, lay, why)
  else if IsKtx2(d) then ok := ParseKtx2(d, lay, why)
  else if IsPkm(d) then ok := ParsePkm(d, lay, why)
  else begin
    why := 'not a DDS, KTX or PKM file (headerless block data needs --raw or --index)';
    Exit(wkUnknown);
  end;
  if ok then Exit(wkTaken);
  LayoutInit(lay, PTA_SRC_RAW);
  Result := wkNotTaken;
end;

function LayoutFor(const d: TBytes; const raw: TRawInput; out lay: TPtaLayout; out note, err: string): Boolean;
var geoms: TGeomArray; why: string; f: Byte;
begin
  note := ''; err := '';
  LayoutInit(lay, PTA_SRC_RAW);
  f := raw.format;
  if f = 0 then f := PTA_BC7;
  case raw.kind of
    riNone: begin
      if WrapDetect(d, lay, why) <> wkTaken then note := why;
      Exit(True);
    end;
    riRaw: begin
      SetLength(geoms, 1);
      geoms[0] := raw.geom;
      geoms[0].format := f;
    end;
  else
    if not ParseIndexCsv(raw.csv, Length(d), geoms, why, f) then begin
      err := '--index: ' + why;
      Exit(False);
    end;
  end;
  Result := WrapRaw(Length(d), geoms, lay, err);
end;

function Number(const s: string; out v: QWord): Boolean;
var i: Integer;
begin
  v := 0;
  if (s = '') or (Length(s) > 18) then Exit(False);
  for i := 1 to Length(s) do begin
    if not (s[i] in ['0'..'9']) then Exit(False);
    v := v * 10 + QWord(Ord(s[i]) - Ord('0'));
  end;
  Result := True;
end;

function ParseFormat(const s: string; out f: Byte): Boolean;
const ETC: array[PTA_ETC1..PTA_EAC_RG11S] of string =
  ('etc1', 'etc2rgb', 'etc2rgba1', 'etc2rgba', 'eacr11', 'eacr11s', 'eacrg11', 'eacrg11s');
var v: string; i: Byte;
begin
  v := LowerCase(s);
  f := 0;
  if (Length(v) = 3) and (Copy(v, 1, 2) = 'bc') and (v[3] in ['1'..'5', '7']) then f := Ord(v[3]) - Ord('0')
  else if v = 'bc6h' then f := PTA_BC6H
  else if v = 'bc6hs' then f := PTA_BC6HS;
  for i := Low(ETC) to High(ETC) do
    if v = ETC[i] then f := i;
  Result := f <> 0;
end;

function Geom(w, h, mips: QWord; out g: TPtaGeom): Boolean;
begin
  g := Default(TPtaGeom);
  if (w < 1) or (w > PTA_MAX_DIM) or (h < 1) or (h > PTA_MAX_DIM) or (mips < 1) or (mips > PTA_MAX_MIPS) then
    Exit(False);
  g.format := PTA_BC7;
  g.width := w;
  g.height := h;
  g.mips := mips;
  Result := PtaGeomValid(g);
end;

function ParseRawSpec(const s: string; out g: TPtaGeom): Boolean;
var x, c: Integer; rest, hs: string; w, h, m: QWord;
begin
  g := Default(TPtaGeom);
  x := Pos('x', LowerCase(s));
  if x = 0 then Exit(False);
  rest := Copy(s, x + 1, MaxInt);
  c := Pos(',', rest);
  m := 1;
  if c > 0 then begin
    hs := Copy(rest, 1, c - 1);
    if not Number(Copy(rest, c + 1, MaxInt), m) then Exit(False);
  end else hs := rest;
  Result := Number(Copy(s, 1, x - 1), w) and Number(hs, h) and Geom(w, h, m, g);
end;

function ParseIndexCsv(const csv: string; dataSize: QWord; out geoms: TGeomArray; out why: string;
  format: Byte): Boolean;
var lines: TStringList; i, k, c, n: Integer; line: string; v: array[0..3] of QWord; at: QWord; g: TPtaGeom;
begin
  Result := False;
  geoms := nil; why := '';
  n := 0; at := 0;
  lines := TStringList.Create;
  try
    lines.Text := csv;
    for i := 1 to lines.Count - 1 do begin
      line := Trim(lines[i]);
      if line = '' then Continue;
      why := 'line ' + IntToStr(i + 1) + ': not width,height,mips,offset,name';
      for k := 0 to 3 do begin
        c := Pos(',', line);
        if c = 0 then begin
          if k < 3 then Exit;
          c := Length(line) + 1;
        end;
        if not Number(Trim(Copy(line, 1, c - 1)), v[k]) then Exit;
        Delete(line, 1, c);
      end;
      if not Geom(v[0], v[1], v[2], g) then begin why := 'line ' + IntToStr(i + 1) + ': bad geometry'; Exit; end;
      g.format := format;
      if v[3] <> at then begin why := 'line ' + IntToStr(i + 1) + ': textures are not contiguous from 0'; Exit; end;
      at := at + PtaGeomBytes(g);
      if at > dataSize then begin why := 'the index describes more data than the file has'; Exit; end;
      if n >= MAX_TEXTURES then begin why := 'more than 65536 textures'; Exit; end;
      if n = Length(geoms) then SetLength(geoms, 2 * n + 16);
      geoms[n] := g;
      Inc(n);
    end;
  finally
    lines.Free;
  end;
  SetLength(geoms, n);
  if n = 0 then begin why := 'the index has no textures'; Exit; end;
  if at <> dataSize then begin why := 'the index describes less data than the file has'; Exit; end;
  why := '';
  Result := True;
end;

function WrapRaw(dataSize: QWord; const geoms: array of TPtaGeom; out lay: TPtaLayout; out why: string): Boolean;
var i: Integer; total: QWord;
begin
  LayoutInit(lay, PTA_SRC_RAW);
  why := '';
  total := 0;
  if (Length(geoms) < 1) or (Length(geoms) > MAX_TEXTURES) then begin why := 'bad texture count'; Exit(False); end;
  SetLength(lay.textures, Length(geoms));
  for i := 0 to High(geoms) do begin
    total := total + PtaGeomBytes(geoms[i]);
    lay.textures[i] := geoms[i];
    if total > dataSize then Break;
  end;
  if total <> dataSize then begin
    why := 'the geometry gives ' + IntToStr(total) + ' bytes and the input has ' + IntToStr(dataSize);
    Exit(False);
  end;
  Result := True;
end;

end.
