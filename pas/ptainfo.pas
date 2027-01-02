{ What a file is and what PTA does with it, for info, report and --json.
  The tree (TInfoNode: indented text or one line of JSON) is PZA's
  (pas/pzainfo.pas, from PJA by way of PMPA and POA).

  Nothing here prints what a file holds: no block data, no names, no
  metadata. Sizes, geometries, counts and codecs only. }
unit ptainfo;

{$I pta.inc}
{$ifopt R-}{$fatal ptainfo: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptainfo: overflow checks ($Q+) are mandatory}{$endif}

interface

uses SysUtils, Classes, ptawrap;

const
  { report does not code or extract originals larger than this }
  REPORT_MAX = 64 * 1024 * 1024;

{ how far a file is looked at: its headers (info), coded without the check
  (info --estimate), coded as `a` does it (report, up to REPORT_MAX). A .pta
  is extracted, in report up to REPORT_MAX too }
type
  TDepth = (edHeaders, edEstimate, edReport);

type
  TInfoKind = (ikObject, ikList, ikText, ikNumber, ikBool);

  TInfoNode = class
  public
    kind: TInfoKind;
    { its name in the object that holds it ('' in a list) }
    key: string;
    { text, a number written out, or true / false }
    value: string;
    { an object in a list: how it prints as text, on one line ('' prints
      its fields under a dash) }
    line: string;
    items: array of TInfoNode;
    constructor Create(k: TInfoKind; const name: string = '');
    destructor Destroy; override;
    function Add(n: TInfoNode): TInfoNode;
    { an object or a list under this object (or, with name '', an item of
      this list) }
    function Obj(const name: string = ''): TInfoNode;
    function List(const name: string): TInfoNode;
    procedure Str(const name, v: string);
    procedure Num(const name: string; v: Int64);
    procedure Fixed(const name: string; v: Double; digits: Integer = 2);
    procedure Bool(const name: string; v: Boolean);
    { the child of that name, or nil }
    function Find(const name: string): TInfoNode;
    { JSON, on one line }
    function Json: string;
    { indented text, one line per field }
    procedure Render(lines: TStrings; indent: Integer = 0);
  end;

{ a block format's name, as info and list print it }
function FormatName(f: Byte): string;

{ A file for `pta info` and `pta report`: its structure, and what PTA does
  with it as "pta" (one line in its `line`). raw: how to read headerless
  data. maxOutput as --max-output. The caller frees it. }
function DescribeFile(const name, ext: string; const d: TBytes; const raw: TRawInput; maxOutput: QWord;
                      threads: Integer; depth: TDepth): TInfoNode;
function JsonString(const s: string): string;
function HexBytes(const b: array of Byte): string;
function HumanSize(n: QWord): string;
function DotNumber(v: Double; digits: Integer): string;

implementation

uses ptablock, ptaformat;

function DotNumber(v: Double; digits: Integer): string;
var fs: TFormatSettings;
begin
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  fs.ThousandSeparator := #0;
  Result := FloatToStrF(v, ffFixed, 18, digits, fs);
end;

function HumanSize(n: QWord): string;
begin
  if n >= 10 * 1024 * 1024 then Result := DotNumber(n / (1024 * 1024), 1) + ' MB'
  else if n >= 10 * 1024 then Result := DotNumber(n / 1024, 1) + ' KB'
  else Result := IntToStr(n) + ' B';
end;

function HexBytes(const b: array of Byte): string;
var i: Integer;
begin
  Result := '';
  for i := 0 to High(b) do Result := Result + LowerCase(IntToHex(b[i], 2));
end;

{ the length of the UTF-8 sequence at s[i], 0 if there is none }
function Utf8Len(const s: string; i: Integer): Integer;
var c: Byte; k, n: Integer;
begin
  c := Ord(s[i]);
  if c < $80 then Exit(1);
  if (c >= $C2) and (c <= $DF) then n := 2
  else if (c >= $E0) and (c <= $EF) then n := 3
  else if (c >= $F0) and (c <= $F4) then n := 4
  else Exit(0);
  if i + n - 1 > Length(s) then Exit(0);
  for k := 1 to n - 1 do
    if Ord(s[i + k]) and $C0 <> $80 then Exit(0);
  Result := n;
end;

function JsonString(const s: string): string;
var i, n: Integer; c: Char;
begin
  Result := '"';
  i := 1;
  while i <= Length(s) do begin
    c := s[i];
    case c of
      '"': Result := Result + '\"';
      '\': Result := Result + '\\';
      #8: Result := Result + '\b';
      #9: Result := Result + '\t';
      #10: Result := Result + '\n';
      #12: Result := Result + '\f';
      #13: Result := Result + '\r';
      #0..#7, #11, #14..#31, #127: Result := Result + '\u00' + LowerCase(IntToHex(Ord(c), 2));
    else
      n := Utf8Len(s, i);
      if n = 0 then Result := Result + '\u00' + LowerCase(IntToHex(Ord(c), 2))
      else begin
        Result := Result + Copy(s, i, n);
        Inc(i, n);
        Continue;
      end;
    end;
    Inc(i);
  end;
  Result := Result + '"';
end;

{ ---------- TInfoNode ---------- }

constructor TInfoNode.Create(k: TInfoKind; const name: string);
begin
  inherited Create;
  kind := k;
  key := name;
end;

destructor TInfoNode.Destroy;
var i: Integer;
begin
  for i := 0 to High(items) do items[i].Free;
  inherited Destroy;
end;

function TInfoNode.Add(n: TInfoNode): TInfoNode;
var k: Integer;
begin
  { a field given twice keeps the last value }
  if (kind = ikObject) and (n.key <> '') then
    for k := 0 to High(items) do
      if items[k].key = n.key then begin
        items[k].Free;
        items[k] := n;
        Exit(n);
      end;
  SetLength(items, Length(items) + 1);
  items[High(items)] := n;
  Result := n;
end;

function TInfoNode.Obj(const name: string): TInfoNode;
begin
  Result := Add(TInfoNode.Create(ikObject, name));
end;

function TInfoNode.List(const name: string): TInfoNode;
begin
  Result := Add(TInfoNode.Create(ikList, name));
end;

procedure TInfoNode.Str(const name, v: string);
begin
  Add(TInfoNode.Create(ikText, name)).value := v;
end;

procedure TInfoNode.Num(const name: string; v: Int64);
begin
  Add(TInfoNode.Create(ikNumber, name)).value := IntToStr(v);
end;

procedure TInfoNode.Fixed(const name: string; v: Double; digits: Integer);
begin
  Add(TInfoNode.Create(ikNumber, name)).value := DotNumber(v, digits);
end;

procedure TInfoNode.Bool(const name: string; v: Boolean);
begin
  if v then Add(TInfoNode.Create(ikBool, name)).value := 'true'
  else Add(TInfoNode.Create(ikBool, name)).value := 'false';
end;

function TInfoNode.Find(const name: string): TInfoNode;
var k: Integer;
begin
  Result := nil;
  for k := 0 to High(items) do
    if items[k].key = name then Exit(items[k]);
end;

function TInfoNode.Json: string;
var k: Integer;
begin
  case kind of
    ikText: Result := JsonString(value);
    ikNumber, ikBool: Result := value;
    ikList: begin
      Result := '[';
      for k := 0 to High(items) do begin
        if k > 0 then Result := Result + ',';
        Result := Result + items[k].Json;
      end;
      Result := Result + ']';
    end;
  else
    Result := '{';
    for k := 0 to High(items) do begin
      if k > 0 then Result := Result + ',';
      Result := Result + JsonString(items[k].key) + ':' + items[k].Json;
    end;
    Result := Result + '}';
  end;
end;

procedure TInfoNode.Render(lines: TStrings; indent: Integer);
var k: Integer; pad: string; it: TInfoNode;
begin
  pad := StringOfChar(' ', indent);
  for k := 0 to High(items) do begin
    it := items[k];
    if kind = ikList then begin
      if (it.kind = ikObject) and (it.line = '') then begin
        lines.Add(pad + '-');
        it.Render(lines, indent + 2);
      end else if it.kind = ikObject then lines.Add(pad + '- ' + it.line)
      else if it.kind in [ikObject, ikList] then begin
        lines.Add(pad + '-');
        it.Render(lines, indent + 2);
      end else lines.Add(pad + '- ' + it.value);
    end else if it.kind in [ikObject, ikList] then begin
      if (it.kind = ikObject) and (it.line <> '') then lines.Add(pad + it.key + ': ' + it.line)
      else if Length(it.items) = 0 then lines.Add(pad + it.key + ': (none)')
      else begin
        lines.Add(pad + it.key + ':');
        it.Render(lines, indent + 2);
      end;
    end else lines.Add(pad + it.key + ': ' + it.value);
  end;
end;

{ ---------- providers ---------- }

const
  { how many textures info lists one by one }
  LIST_MAX = 64;

function FormatName(f: Byte): string;
begin
  case f of
    PTA_BC1: Result := 'BC1';
    PTA_BC2: Result := 'BC2';
    PTA_BC3: Result := 'BC3';
    PTA_BC4: Result := 'BC4';
    PTA_BC5: Result := 'BC5';
    PTA_BC6H: Result := 'BC6H';
    PTA_BC6HS: Result := 'BC6H signed';
    PTA_BC7: Result := 'BC7';
    PTA_ETC1: Result := 'ETC1';
    PTA_ETC2_RGB: Result := 'ETC2 RGB';
    PTA_ETC2_RGBA1: Result := 'ETC2 RGBA1';
    PTA_ETC2_RGBA: Result := 'ETC2 RGBA';
    PTA_EAC_R11: Result := 'EAC R11';
    PTA_EAC_R11S: Result := 'EAC R11 signed';
    PTA_EAC_RG11: Result := 'EAC RG11';
    PTA_EAC_RG11S: Result := 'EAC RG11 signed';
  else Result := '?';
  end;
end;

procedure Textures(const geoms: array of TPtaGeom; n: TInfoNode);
var l, t: TInfoNode; i: Integer;
begin
  n.Num('textures', Length(geoms));
  l := n.List('texture_list');
  for i := 0 to High(geoms) do begin
    if i >= LIST_MAX then Break;
    t := l.Obj('');
    t.Str('format', FormatName(geoms[i].format));
    t.Num('width', geoms[i].width);
    t.Num('height', geoms[i].height);
    t.Num('mips', geoms[i].mips);
    t.Num('data_size', PtaGeomBytes(geoms[i]));
    t.line := Format('%s %ux%u, %u mip(s), %s', [FormatName(geoms[i].format), geoms[i].width, geoms[i].height,
      geoms[i].mips, HumanSize(PtaGeomBytes(geoms[i]))]);
  end;
  if Length(geoms) > LIST_MAX then n.Num('textures_not_listed', Length(geoms) - LIST_MAX);
end;

procedure DescribePta(const d: TBytes; maxOutput: QWord; threads: Integer; depth: TDepth; n: TInfoNode;
                      var line: string);
var c: TPtaContainer; ok: Boolean; i, coded: Integer; back: TBytes;
begin
  n.Str('container', 'PTA');
  try
    PtaParse(d, High(QWord), c);
    n.Num('format', c.format);
    n.Str('source', PTA_SOURCE_NAMES[c.source]);
    n.Str('extension', c.ext);
    n.Num('original_size', c.origSize);
    n.Bool('stored', c.stored);
    n.Str('blake3_128', HexBytes(c.hash));
    coded := 0;
    if not c.stored then begin
      Textures(c.layout.textures, n);
      for i := 0 to High(c.textures) do
        if c.textures[i].codec <> PTA_CODEC_STORED then Inc(coded);
      n.Num('textures_coded', coded);
      n.Num('wrapper_bytes', c.wrapLen);
    end;
    if (depth = edReport) and (c.origSize > REPORT_MAX) then begin
      line := 'not extracted: the original is larger than 64 MB';
      Exit;
    end;
    back := PtaUnpack(d, maxOutput, threads, c, ok);
    if ok then line := 'a .pta that extracts and verifies'
    else line := 'a .pta that does not verify';
  except
    on e: EPtaData do line := 'damaged: ' + e.Message;
    on e: EPtaNewer do line := e.Message;
    on e: EPtaLimit do line := 'not extracted: ' + e.Message;
  end;
end;

procedure DescribeInput(const d: TBytes; const ext: string; const raw: TRawInput; threads: Integer; depth: TDepth;
                        n: TInfoNode; var line: string);
var lay: TPtaLayout; note, err: string; pta: TBytes;
begin
  if not LayoutFor(d, raw, lay, note, err) then begin
    n.Str('container', 'raw blocks');
    line := 'refused: ' + err;
    Exit;
  end;
  if Length(lay.textures) = 0 then n.Str('container', 'unknown')
  else begin
    n.Str('container', PTA_SOURCE_NAMES[lay.source]);
    Textures(lay.textures, n);
  end;
  if Length(lay.textures) > 0 then begin
    if depth = edHeaders then begin
      line := 'takes it (not estimated: pta info --estimate codes it)';
      Exit;
    end;
    if (depth = edReport) and (Length(d) > REPORT_MAX) then begin
      line := 'takes it (not estimated: the file is larger than 64 MB)';
      Exit;
    end;
  end;
  pta := PtaPack(d, lay, ext, threads, depth = edReport);
  n.Num('pta_size', Length(pta));
  if PtaStoredBytes(pta) then begin
    if note = '' then note := 'it would not be smaller';
    line := 'stored as it is: ' + note;
  end else
    line := 'compressed to ' + HumanSize(Length(pta)) + ' (' + DotNumber(100 * Int64(Length(pta)) / Length(d), 2) + '%)';
end;

function DescribeFile(const name, ext: string; const d: TBytes; const raw: TRawInput; maxOutput: QWord;
                      threads: Integer; depth: TDepth): TInfoNode;
var act: TInfoNode; line: string;
begin
  Result := TInfoNode.Create(ikObject);
  line := '';
  try
    if name <> '' then Result.Str('file', name);
    Result.Num('size', Length(d));
    if PtaIsPta(d) then DescribePta(d, maxOutput, threads, depth, Result, line)
    else DescribeInput(d, ext, raw, threads, depth, Result, line);
  except
    { a `.pta`'s header over an original at the limit: a takes it no further }
    on e: EPtaLimit do line := 'refused: ' + e.Message;
    on e: EPtaBug do begin
      line := 'internal error';
      Result.Str('internal_error', e.Message);
    end;
    on e: ERangeError do begin
      line := 'internal error';
      Result.Str('internal_error', e.ClassName + ': ' + e.Message);
    end;
  end;
  act := Result.Obj('pta');
  act.Str('action', line);
  act.line := line;
end;

end.
