{ libpta: PTA as a shared library with a C interface (pta.h). Shaped as the
  family's (pzalib, poalib). Raw block data in, the same .pta container the
  command writes, with source "raw" and no extension.

  No exception leaves the library: every export catches them and returns an
  error code. Nothing is printed and nothing ends the host process. }
library pta;

{$mode objfpc}{$H+}

uses
  {$ifdef unix}cthreads,{$endif}{$ifdef windows}ptaheap,{$endif}
  SysUtils, ptablock, ptaformat, ptawrap, ptalimits, ptasysinfo, ptareserve;

const
  PTA_OK = 0;
  PTA_E_NOT_TAKEN = 1;
  PTA_E_DATA = 2;
  PTA_E_MEMORY = 3;
  PTA_E_ARG = 6;
  PTA_E_VERSION = 7;
  PTA_E_INTERNAL = 8;
  VERSION_TEXT: PChar = 'pta ' + PTA_VERSION;

type
  TCTexture = record format, width, height, mips: LongWord; end;
  PCTexture = ^TCTexture;

function Threads1to64(threads: LongInt): Integer;
begin
  if threads < 1 then Result := 1
  else if threads > 64 then Result := 64
  else Result := threads;
end;

{ one byte more, so that an empty result is not a null pointer }
function Hand(const b: TBytes; output: PPointer; outSize: PSizeUInt): LongInt;
var p: PByte;
begin
  p := GetMem(Length(b) + 1);
  if Length(b) > 0 then Move(b[0], p^, Length(b));
  output^ := p;
  outSize^ := Length(b);
  Result := PTA_OK;
end;

function CodeOf(e: Exception): LongInt;
begin
  if (e is EOutOfMemory) or (e is EPtaLimit) then Result := PTA_E_MEMORY
  else if e is EPtaNewer then Result := PTA_E_VERSION
  else if e is EPtaData then Result := PTA_E_DATA
  else Result := PTA_E_INTERNAL;
end;

{ a caller's geometry: PTA_OK, or why not }
function Geometry(const t: TCTexture; out g: TPtaGeom): LongInt;
begin
  g := Default(TPtaGeom);
  if (t.width < 1) or (t.width > PTA_MAX_DIM) or (t.height < 1) or (t.height > PTA_MAX_DIM) or
     (t.mips < 1) or (t.mips > PTA_MAX_MIPS) then Exit(PTA_E_ARG);
  if not (t.format in [PTA_BC1, PTA_BC2, PTA_BC3, PTA_BC7]) then Exit(PTA_E_NOT_TAKEN);
  g.format := t.format;
  g.width := t.width;
  g.height := t.height;
  g.mips := t.mips;
  if not PtaGeomValid(g) then Exit(PTA_E_ARG);
  Result := PTA_OK;
end;

function pta_version: PChar; cdecl;
begin
  Result := VERSION_TEXT;
end;

function pta_data_size(tex: PCTexture): QWord; cdecl;
var g: TPtaGeom;
begin
  Result := 0;
  if tex = nil then Exit;
  if Geometry(tex^, g) = PTA_OK then Result := PtaGeomBytes(g);
end;

function DoCompress(tex: PCTexture; count: SizeUInt; data: PByte; dataSize: SizeUInt;
                    output: PPointer; outSize: PSizeUInt; level, threads: LongInt): LongInt;
var geoms: array of TPtaGeom; g: TPtaGeom; lay: TPtaLayout; orig, pta: TBytes; why: string;
    i: SizeUInt; total: QWord; notTaken: Boolean;
begin
  if (tex = nil) or (count = 0) or (data = nil) or (level <> 0) then Exit(PTA_E_ARG);
  try
    if count > MAX_TEXTURES then Exit(PTA_E_NOT_TAKEN);
    geoms := nil;
    SetLength(geoms, count);
    total := 0;
    notTaken := False;
    for i := 0 to count - 1 do begin
      Result := Geometry(tex[i], g);
      if Result <> PTA_OK then Exit;
      if g.format <> PTA_BC7 then notTaken := True;
      g.level := level;
      geoms[i] := g;
      total := total + PtaGeomBytes(g);
    end;
    if total <> dataSize then Exit(PTA_E_ARG);
    if notTaken or (total > MAX_INPUT) then Exit(PTA_E_NOT_TAKEN);
    orig := nil;
    SetLength(orig, dataSize);
    Move(data^, orig[0], dataSize);
    if not WrapRaw(dataSize, geoms, lay, why) then Exit(PTA_E_ARG);
    pta := PtaPack(orig, lay, '', Threads1to64(threads), True);
    if PtaStoredBytes(pta) then Exit(PTA_E_NOT_TAKEN);
    Result := Hand(pta, output, outSize);
  except
    on e: Exception do Result := CodeOf(e);
  end;
end;

function pta_compress_many(tex: PCTexture; count: SizeUInt; data: PByte; dataSize: SizeUInt;
                           output: PPointer; outSize: PSizeUInt; level, threads: LongInt): LongInt; cdecl;
begin
  if output <> nil then output^ := nil;
  if outSize <> nil then outSize^ := 0;
  if (output = nil) or (outSize = nil) then Exit(PTA_E_ARG);
  if not RoomForCall then Exit(PTA_E_MEMORY);
  Result := DoCompress(tex, count, data, dataSize, output, outSize, level, threads);
  CallDone;
end;

function pta_compress(tex: PCTexture; data: PByte; dataSize: SizeUInt;
                      output: PPointer; outSize: PSizeUInt; level, threads: LongInt): LongInt; cdecl;
begin
  Result := pta_compress_many(tex, 1, data, dataSize, output, outSize, level, threads);
end;

{ the most a call takes, the caller's own buffers not counted (pta.h) }
function DoMemory(tex: PCTexture; count: SizeUInt; level, compress, threads: LongInt): QWord;
var geoms: array of TPtaGeom; g: TPtaGeom; i: SizeUInt; data, w, buffers, fixed: QWord; items: SizeInt;
begin
  Result := 0;
  if (tex = nil) or (count = 0) or (count > MAX_TEXTURES) or (level <> 0) then Exit;
  try
    geoms := nil;
    SetLength(geoms, count);
    data := 0;
    for i := 0 to count - 1 do begin
      if (Geometry(tex[i], g) <> PTA_OK) or (g.format <> PTA_BC7) then Exit;
      g.level := level;
      geoms[i] := g;
      data := data + PtaGeomBytes(g);
      if data > MAX_INPUT then Exit;
    end;
    PtaCodingMemory(geoms, Threads1to64(threads), w, buffers, items);
    fixed := 65536 + QWord(count) * 128 + QWord(items) * 128;
    if compress <> 0 then begin
      { the copy of the input, the .pta, and the coded pieces or the check's
        copy of the data; the workspaces serve both passes }
      if buffers < data then buffers := data;
      Result := 2 * data + buffers + w + fixed;
    end else begin
      { the copy of the .pta, the data twice; the workspaces are freed before
        the second }
      if w < data then w := data;
      Result := 2 * data + w + fixed;
    end;
  except
    on e: Exception do Result := 0;
  end;
end;

{ apart from DoMemory, whose array would use thread variables before
  RoomForCall (ptareserve); the other exports likewise }
function pta_memory(tex: PCTexture; count: SizeUInt; level, compress, threads: LongInt): QWord; cdecl;
begin
  if not RoomForCall then Exit(0);
  Result := DoMemory(tex, count, level, compress, threads);
  CallDone;
end;

function InBytes(input: PByte; size: SizeUInt): TBytes;
begin
  Result := nil;
  SetLength(Result, size);
  if size > 0 then Move(input^, Result[0], size);
end;

function DoList(input: PByte; size: SizeUInt; originalSize: PQWord; tex: PPointer; count: PSizeUInt): LongInt;
var c: TPtaContainer; p: TBytes; t: PCTexture; i, n: Integer;
begin
  try
    if size > MAX_PTA then Exit(PTA_E_DATA);
    p := InBytes(input, size);
    PtaParse(p, High(QWord), c);
    n := Length(c.textures);
    if (tex <> nil) and (n > 0) then begin
      t := GetMem(SizeUInt(n) * SizeOf(TCTexture));
      for i := 0 to n - 1 do begin
        t[i].format := c.textures[i].geom.format;
        t[i].width := c.textures[i].geom.width;
        t[i].height := c.textures[i].geom.height;
        t[i].mips := c.textures[i].geom.mips;
      end;
      tex^ := t;
    end;
    if count <> nil then count^ := n;
    if originalSize <> nil then originalSize^ := c.origSize;
    Result := PTA_OK;
  except
    on e: Exception do Result := CodeOf(e);
  end;
end;

function pta_list(input: PByte; size: SizeUInt; originalSize: PQWord; tex: PPointer; count: PSizeUInt): LongInt; cdecl;
begin
  if originalSize <> nil then originalSize^ := 0;
  if tex <> nil then tex^ := nil;
  if count <> nil then count^ := 0;
  if ((input = nil) and (size > 0)) or ((tex = nil) <> (count = nil)) then Exit(PTA_E_ARG);
  if not RoomForCall then Exit(PTA_E_MEMORY);
  Result := DoList(input, size, originalSize, tex, count);
  CallDone;
end;

function DoDecompress(input: PByte; size: SizeUInt; output: PPointer; outSize: PSizeUInt;
                      maxSize: SizeUInt; threads: LongInt): LongInt;
var p, orig: TBytes; c: TPtaContainer; ok: Boolean; cap: QWord;
begin
  cap := MAX_INPUT;
  if (maxSize > 0) and (maxSize < cap) then cap := maxSize;
  try
    if size > MAX_PTA then Exit(PTA_E_DATA);
    p := InBytes(input, size);
    orig := PtaUnpack(p, cap, Threads1to64(threads), c, ok);
    if not ok then Exit(PTA_E_DATA);
    Result := Hand(orig, output, outSize);
  except
    on e: Exception do Result := CodeOf(e);
  end;
end;

function pta_decompress(input: PByte; size: SizeUInt; output: PPointer; outSize: PSizeUInt;
                        maxSize: SizeUInt; threads: LongInt): LongInt; cdecl;
begin
  if output <> nil then output^ := nil;
  if outSize <> nil then outSize^ := 0;
  if (output = nil) or (outSize = nil) or ((input = nil) and (size > 0)) then Exit(PTA_E_ARG);
  if not RoomForCall then Exit(PTA_E_MEMORY);
  Result := DoDecompress(input, size, output, outSize, maxSize, threads);
  CallDone;
end;

procedure pta_free(p: Pointer); cdecl;
begin
  FreeOrLater(p);
end;

exports
  pta_version, pta_data_size, pta_memory, pta_compress, pta_compress_many, pta_list, pta_decompress, pta_free;

begin
  InstallReserve({$ifdef windows}True{$endif});
  IsMultiThread := True;
end.
