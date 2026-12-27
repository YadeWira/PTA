{ Shared by test_format and test_wrap: checks, and a .pta written by hand
  with every texture stored (codec 0), which any build reads, so that the
  container's table and segment paths are exercised whatever the model. }
var cells, failures: Integer;

procedure Check(ok: Boolean; const what: string);
begin
  Inc(cells);
  if not ok then begin Inc(failures); Writeln('FAIL: ', what); end;
end;

function Same(const a, b: TBytes): Boolean;
begin
  Result := (Length(a) = Length(b)) and ((Length(a) = 0) or CompareMem(@a[0], @b[0], Length(a)));
end;

procedure Done;
begin
  Writeln(cells, ' checks, ', failures, ' failures');
  if failures > 0 then Halt(1);
end;

procedure Add8(var p: TBytes; v: Byte);
begin
  SetLength(p, Length(p) + 1);
  p[High(p)] := v;
end;

procedure Add32(var p: TBytes; v: LongWord);
var i: Integer;
begin
  for i := 0 to 3 do Add8(p, Byte(v shr (8 * i)));
end;

procedure AddBytes(var p: TBytes; const d: TBytes; at, n: SizeInt);
var k: SizeInt;
begin
  k := Length(p);
  SetLength(p, k + n);
  if n > 0 then Move(d[at], p[k], n);
end;

function HandPta(const orig: TBytes; const lay: TPtaLayout): TBytes;
var i, k, lv: Integer; pos, size: QWord; data: array of TBytes; wrap: TBytes; h: THash16; off, n: SizeInt;

  procedure Take(t: Integer; level: Integer);
  var l: Integer; at: SizeInt;
  begin
    at := 0;
    for l := 0 to level - 1 do at := at + PtaLevelBytes(lay.textures[t], l);
    n := PtaLevelBytes(lay.textures[t], level);
    if n > 0 then Move(orig[pos], data[t][at], n);
    pos := pos + n;
  end;

begin
  data := nil; wrap := nil; pos := 0;
  SetLength(data, Length(lay.textures));
  for i := 0 to High(data) do SetLength(data[i], PtaGeomBytes(lay.textures[i]));
  if lay.segCount = 0 then
    for i := 0 to High(data) do begin
      Move(orig[pos], data[i][0], Length(data[i]));
      pos := pos + Length(data[i]);
    end;
  for k := 0 to lay.segCount - 1 do
    case lay.segs[k].kind of
      SEG_WRAP: begin AddBytes(wrap, orig, pos, lay.segs[k].len); pos := pos + lay.segs[k].len; end;
      SEG_LEVEL: Take(lay.segs[k].tex, lay.segs[k].level);
    else
      for lv := 0 to lay.textures[lay.segs[k].tex].mips - 1 do Take(lay.segs[k].tex, lv);
    end;
  Result := nil;
  Add8(Result, Ord('P')); Add8(Result, Ord('T')); Add8(Result, Ord('A')); Add8(Result, $1A);
  Add8(Result, PTA_FORMAT); Add8(Result, 0); Add8(Result, lay.source); Add8(Result, 3);
  size := Length(orig);
  Add32(Result, LongWord(size)); Add32(Result, LongWord(size shr 32));
  h := Blake3_128(orig);
  for i := 0 to 15 do Add8(Result, h[i]);
  Add8(Result, Ord('b')); Add8(Result, Ord('i')); Add8(Result, Ord('n'));
  Add32(Result, Length(lay.textures)); Add32(Result, lay.segCount); Add32(Result, Length(wrap));
  for i := 0 to High(lay.textures) do begin
    Add8(Result, lay.textures[i].format); Add8(Result, 0); Add8(Result, lay.textures[i].mips); Add8(Result, 0);
    Add32(Result, lay.textures[i].width); Add32(Result, lay.textures[i].height);
    Add32(Result, Length(data[i]));
  end;
  for k := 0 to lay.segCount - 1 do begin
    Add8(Result, lay.segs[k].kind);
    case lay.segs[k].kind of
      SEG_WRAP: Add32(Result, lay.segs[k].len);
      SEG_LEVEL: begin Add32(Result, lay.segs[k].tex); Add8(Result, lay.segs[k].level); end;
    else
      Add32(Result, lay.segs[k].tex);
    end;
  end;
  off := Length(wrap);
  AddBytes(Result, wrap, 0, off);
  for i := 0 to High(data) do AddBytes(Result, data[i], 0, Length(data[i]));
end;

{ a .pta that may be damaged: a clean refusal, a hash that does not match,
  or the original. Anything else (a range error, other bytes accepted) is a
  failure. }
function Survives(const p, orig: TBytes): Boolean;
var back: TBytes; c: TPtaContainer; ok: Boolean;
begin
  try
    back := PtaUnpack(p, 64 * 1024 * 1024, 2, c, ok);
    Result := not ok or Same(back, orig);
  except
    on EPtaData do Result := True;
    on EPtaNewer do Result := True;
    on EPtaLimit do Result := True;
    on e: Exception do begin Writeln('  ', e.ClassName, ': ', e.Message); Result := False; end;
  end;
end;

{ every truncation, and every byte changed (the headers) or a sample of them }
procedure Damage(const p, orig: TBytes; const what: string);
var i, k, step: Integer; q: TBytes; ok: Boolean;
const FLIP: array[0..2] of Byte = (1, $80, $FF);
begin
  ok := True;
  step := Length(p) div 1500 + 1;
  i := 0;
  while i < Length(p) do begin
    q := Copy(p, 0, i);
    ok := ok and Survives(q, orig);
    if i < 200 then Inc(i) else Inc(i, step);
  end;
  Check(ok, what + ': truncated');
  ok := True;
  i := 0;
  while i < Length(p) do begin
    for k := 0 to 2 do begin
      q := Copy(p, 0, Length(p));
      q[i] := q[i] xor FLIP[k];
      ok := ok and Survives(q, orig);
    end;
    if i < 300 then Inc(i) else Inc(i, step);
  end;
  Check(ok, what + ': bytes changed');
  q := Copy(p, 0, Length(p));
  Add8(q, 0);
  Check(Survives(q, orig), what + ': one byte more');
end;
