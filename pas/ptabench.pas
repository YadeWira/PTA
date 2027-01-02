{ Ported from PZA's pas/pzabench.pas (itself from PJA by way of PMPA and
  POA).

  pta bench: the best of N runs of a, a --no-verify, the write and x for
  each file, in ms and MB/s of the original. A .pta is only extracted. The
  writes go to a folder of the bench's own in the temporary folder. }
unit ptabench;

{$I pta.inc}
{$ifopt R-}{$fatal ptabench: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptabench: overflow checks ($Q+) are mandatory}{$endif}

interface

uses Classes, ptawrap;

{ 0 when every file went through, 1 if any failed, 3 if one met a bug }
function RunBench(files: TStrings; runs, threads: Integer; const raw: TRawInput): Integer;

implementation

uses SysUtils, {$ifdef unix}BaseUnix,{$endif} ptablake3, ptaformat, ptafs, ptastage, ptasysinfo, ptainfo, ptalimits, ptaselftest;

function Ms(t: Double): string;
begin
  Result := DotNumber(t * 1000, 2) + ' ms';
end;

function Rate(bytes: Int64; t: Double): string;
begin
  if t <= 0 then Exit('-');
  Result := DotNumber(bytes / (1024 * 1024) / t, 2) + ' MB/s';
end;

{ the stages that took time, "parse 1.20 ms, encode 3.40 ms" }
function StageText(const t: TStageTimes): string;
var s: TStage;
begin
  Result := '';
  for s := Succ(stNone) to High(TStage) do
    if t[s] > 0 then begin
      if Result <> '' then Result := Result + ', ';
      Result := Result + STAGE_NAMES[s] + ' ' + Ms(t[s]);
    end;
end;

function ReadFile(const f: string; out d: TBytes; out msg: string): Boolean;
var s: TFileStream;
begin
  d := nil; msg := '';
  Result := False;
  try
    s := TFileStream.Create(f, fmOpenRead or fmShareDenyNone);
    try
      if QWord(s.Size) > MAX_INPUT then begin msg := 'larger than 2 GiB'; Exit; end;
      SetLength(d, s.Size);
      if s.Size > 0 then s.ReadBuffer(d[0], s.Size);
    finally
      s.Free;
    end;
    Result := True;
  except
    on e: Exception do msg := e.Message;
  end;
end;

{ A new folder of bench's own in the temporary folder, this user's alone.
  Never one that was there already (a link planted under a guessed name
  included): making it fails, and another name is tried. }
function NewTempDir(const prefix: string; out path: string): Boolean;
var i: Integer;
begin
  Randomize;
  for i := 1 to 100 do begin
    path := IncludeTrailingPathDelimiter(GetTempDir(False)) + prefix + IntToStr(GetProcessID) + '-' +
            IntToHex(Random($7FFFFFFF), 8);
    {$ifdef unix}
    if fpMkdir(path, &700) = 0 then Exit(True);
    {$else}
    if CreateDir(path) then Exit(True);
    {$endif}
  end;
  Result := False;
end;

function BenchFiles(files: TStrings; runs, threads: Integer; const raw: TRawInput): Integer;
var k, run: Integer; d, pta, back: TBytes; c: TPtaContainer; ok: Boolean; lay: TPtaLayout; note, err, msg, tmp, path: string;
    t0, best, bestNv, bestX, bestW, tw: Double; st, stBest, stX, stXBest: TStageTimes;
    totalIn, totalInA: Int64; totalA, totalNv, totalX: Double; fr: TFsResult; o: TOutcome; isPda: Boolean;
    fails, bugs: Integer;
begin
  Result := 0;
  fails := 0;
  bugs := 0;
  Writeln('pta bench: the best of ', runs, ' run(s) of each; ', threads, ' thread(s) a file; path ',
          CPU_PATH_NAMES[CurrentCpuPath], '; MB = 2^20 bytes');
  if threads < 1 then Exit(2);
  Write(SystemText(True));
  Writeln;
  if not NewTempDir('pta-bench-', tmp) then begin
    Writeln(StdErr, 'pta: bench: cannot make ', tmp);
    Exit(1);
  end;
  StagesOn := True;
  totalIn := 0; totalInA := 0; totalA := 0; totalNv := 0; totalX := 0;
  try
    for k := 0 to files.Count - 1 do begin
      if not ReadFile(files[k], d, msg) then begin
        Writeln(StdErr, 'pta: ', files[k], ': ', msg); Inc(fails); Continue;
      end;
      isPda := PtaIsPta(d);
      best := -1; bestNv := -1; bestX := -1; bestW := -1;
      stBest := Default(TStageTimes); stXBest := Default(TStageTimes);
      try
        if isPda then pta := d
        else begin
          if not LayoutFor(d, raw, lay, note, err) then raise EPtaData.Create(err);
          for run := 1 to runs do begin
            StageReset;
            t0 := Seconds;
            pta := PtaPack(d, lay, '', threads, True);
            t0 := Seconds - t0;
            st := StageTimes;
            if (best < 0) or (t0 < best) then begin best := t0; stBest := st; end;
            StageReset;
            t0 := Seconds;
            pta := PtaPack(d, lay, '', threads, False);
            t0 := Seconds - t0;
            if (bestNv < 0) or (t0 < bestNv) then bestNv := t0;
            { the write, as a's: a temporary, verified, renamed }
            path := IncludeTrailingPathDelimiter(tmp) + 'bench.pta';
            tw := Seconds;
            fr := WriteVerified(path, pta, Blake3_128(pta), omDelete, True, o);
            tw := Seconds - tw;
            DeleteFile(path);
            if fr.Ok and ((bestW < 0) or (tw < bestW)) then bestW := tw;
          end;
        end;
        for run := 1 to runs do begin
          StageReset;
          t0 := Seconds;
          back := PtaUnpack(pta, High(QWord), threads, c, ok);
          t0 := Seconds - t0;
          stX := StageTimes;
          if not ok then raise EPtaData.Create('does not verify');
          if (bestX < 0) or (t0 < bestX) then begin bestX := t0; stXBest := stX; end;
        end;
      except
        on e: Exception do begin
          Writeln(StdErr, 'pta: ', files[k], ': ', e.Message); Inc(fails);
          if not ((e is EPtaData) or (e is EPtaNewer) or (e is EPtaLimit) or (e is EInOutError) or
                  (e is EStreamError) or (e is EOSError) or (e is EOutOfMemory)) then Inc(bugs);
          Continue;
        end;
      end;
      Write(ExtractFileName(files[k]), ': ', Length(back), ' B -> ', Length(pta), ' B');
      if Length(back) > 0 then Write(' (', DotNumber(100 * Int64(Length(pta)) / Length(back), 2), '%)');
      Writeln;
      if not isPda then begin
        Writeln('  a              ', Ms(best), '  ', Rate(Length(back), best), '  (', StageText(stBest), ')');
        Writeln('  a --no-verify  ', Ms(bestNv), '  ', Rate(Length(back), bestNv));
        { as a's: flushed to the disk before the rename, unless --no-sync
          (in the temporary directory's file system, often a tmpfs) }
        if bestW >= 0 then begin
          if SyncToDisk then Writeln('  write          ', Ms(bestW))
          else Writeln('  write          ', Ms(bestW), '  (--no-sync)');
        end;
        totalA := totalA + best; totalNv := totalNv + bestNv;
        Inc(totalInA, Length(back));
      end;
      Writeln('  x              ', Ms(bestX), '  ', Rate(Length(back), bestX), '  (', StageText(stXBest), ')');
      totalX := totalX + bestX;
      Inc(totalIn, Length(back));
    end;
  finally
    StagesOn := False;
    RemoveDir(tmp);
  end;
  if files.Count > 1 then begin
    Writeln('all: ', totalIn, ' B');
    if totalA > 0 then begin
      Writeln('  a              ', Ms(totalA), '  ', Rate(totalInA, totalA));
      Writeln('  a --no-verify  ', Ms(totalNv), '  ', Rate(totalInA, totalNv));
    end;
    Writeln('  x              ', Ms(totalX), '  ', Rate(totalIn, totalX));
  end;
  if fails > 0 then Result := 1;
  if bugs > 0 then begin
    Writeln(StdErr, 'pta: This is a bug in PTA. Please run pta report on the file and open an issue.');
    Result := 3;
  end;
end;

{ the samples inside the binary, as files of bench's own folder: what bench
  measures when it is given no file }
procedure WriteSamples(const dir: string; list: TStrings);

  procedure One(const name: string; const d: TBytes);
  var s: TFileStream;
  begin
    s := TFileStream.Create(IncludeTrailingPathDelimiter(dir) + name, fmCreate);
    try
      s.WriteBuffer(d[0], Length(d));
    finally
      s.Free;
    end;
    list.Add(IncludeTrailingPathDelimiter(dir) + name);
  end;

var d, blocks: TBytes;
begin
  One('synthetic-mode6.dds', SampleDds(512, 512, 10, 1, False, 0, 3));
  { the same header, the blocks of every mode }
  d := SampleDds(256, 256, 9, 1, False, 0, 3);
  blocks := SampleModes(Length(d) - 148);
  Move(blocks[0], d[148], Length(blocks));
  One('synthetic-modes.dds', d);
end;

function RunBench(files: TStrings; runs, threads: Integer; const raw: TRawInput): Integer;
var samples: TStringList; i: Integer; dir: string;
begin
  if files.Count > 0 then Exit(BenchFiles(files, runs, threads, raw));
  if not NewTempDir('pta-samples-', dir) then begin
    Writeln(StdErr, 'pta: bench: cannot make ', dir);
    Exit(1);
  end;
  samples := TStringList.Create;
  try
    WriteSamples(dir, samples);
    Result := BenchFiles(samples, runs, threads, raw);
  finally
    for i := 0 to samples.Count - 1 do DeleteFile(samples[i]);
    samples.Free;
    RemoveDir(dir);
  end;
end;

end.
