{ Ported from PZA's pas/pzareport.pas (itself from PJA by way of PMPA and
  POA).

  pta report: a bug report in plain text, and a link that opens a GitHub
  issue with it. No texture data, no file names, no folders and no
  metadata: versions, the system, the command (names replaced) and, for the
  file, its size, hash, geometry and what PTA does with it. The file itself
  goes only with --with-file. }
unit ptareport;

{$I pta.inc}
{$ifopt R-}{$fatal ptareport: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptareport: overflow checks ($Q+) are mandatory}{$endif}

interface

uses SysUtils, ptawrap;

const
  NEW_ISSUE_URL = 'https://github.com/YadeWira/PTA/issues/new?template=bug_report.yml';
  { a link GitHub and the browsers take whole }
  MAX_URL = 6000;

{ The report. fileName '' for one without a file; args: the command line,
  without the program. title: a one-line summary for the issue. }
function BuildReport(const fileName: string; const data: TBytes; const args: array of string; threads: Integer;
                     const raw: TRawInput; maxOutput: QWord; out title: string): string;

{ The link to a new issue with that title and the report as its body,
  kept under MAX_URL: a report too long for it keeps its start (PTA, the
  system, the command) and its end (the streams, the problems, what PTA
  does), with a note in their place to paste the whole
  report; cut says so. }
function IssueUrl(const title, report: string; out cut: Boolean): string;
{ percent-encoding of everything but A-Z a-z 0-9 - _ . ~ }
function UrlEncode(const s: string): string;
{ A copy of the file beside the report (dir: the report's folder, '' for
  the current one), named pta-report-NAME; never over an existing file.
  The path written, or '' and why in msg. }
function CopyBeside(const fileName: string; const data: TBytes; const dir: string; out msg: string): string;

implementation

uses Classes, ptablake3, ptainfo, ptasysinfo, ptafs;

function UrlEncode(const s: string): string;
var i: Integer; c: Char;
begin
  Result := '';
  for i := 1 to Length(s) do begin
    c := s[i];
    if c in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~'] then Result := Result + c
    else Result := Result + '%' + IntToHex(Ord(c), 2);
  end;
end;

{ an argument as it may be shown: options as they are, without the value of
  those that name a file or a folder; every name as FILE and its extension }
function Shown(const a: string): string;
var eq: Integer;
begin
  if (Length(a) > 1) and (a[1] = '-') and (LastDelimiter('/\', a) = 0) and (Pos('=', a) = 0) then Exit(a);
  eq := Pos('=', a);
  if (Copy(a, 1, 2) = '--') and (eq > 2) then begin
    if (Copy(a, 1, eq) = '--output-dir=') or (Copy(a, 1, eq) = '--index=') then Exit(Copy(a, 1, eq) + 'PATH');
    Exit(a);
  end;
  Result := 'FILE' + ExtractFileExt(a);
end;

{ s cut to at most n bytes, not inside a UTF-8 sequence }
function CutUtf8(const s: string; n: Integer): string;
begin
  if Length(s) <= n then Exit(s);
  { a byte 10xxxxxx continues the sequence before it: cut before its lead }
  while (n > 0) and (Ord(s[n + 1]) and $C0 = $80) do Dec(n);
  Result := Copy(s, 1, n);
end;

function BuildReport(const fileName: string; const data: TBytes; const args: array of string; threads: Integer;
                     const raw: TRawInput; maxOutput: QWord; out title: string): string;
const COMMANDS: array[0..0] of string = ('report');
var sl: TStringList; n, act: TInfoNode; cmd, ext: string; i: Integer; name, onlyFiles: Boolean;
begin
  sl := TStringList.Create;
  try
    sl.Add('PTA bug report');
    sl.Add('(made by pta report: no texture data, names or metadata; only sizes and the file''s structure)');
    sl.Add('');
    sl.Add('== PTA and the system');
    sl.Text := sl.Text + SystemText(True);
    sl.Add('threads: ' + IntToStr(threads));
    sl.Add('');
    sl.Add('== Command');
    cmd := 'pta';
    name := False;
    onlyFiles := False;
    for i := 0 to High(args) do begin
      { after --, every argument is a file, whatever it starts with }
      if onlyFiles then begin cmd := cmd + ' FILE' + ExtractFileExt(args[i]); Continue; end;
      if not name and (args[i] = '--') then begin cmd := cmd + ' --'; onlyFiles := True; Continue; end;
      if name then cmd := cmd + ' PATH'
      else if (i = 0) and (args[i] = COMMANDS[0]) then cmd := cmd + ' ' + args[i]
      else if (i > 0) and ((args[i - 1] = '-th') or (args[i - 1] = '-r')) then cmd := cmd + ' ' + args[i]
      else cmd := cmd + ' ' + Shown(args[i]);
      name := args[i] = '-o';
    end;
    sl.Add(cmd);
    title := 'pta ' + PTA_VERSION + ': ';
    sl.Add('');
    if fileName = '' then begin
      sl.Add('== No file');
      title := title + '(describe the problem)';
    end else begin
      sl.Add('== The file');
      sl.Add('extension: ' + ExtractFileExt(fileName));
      sl.Add('blake3_128: ' + HexBytes(Blake3_128(data)));
      ext := ExtractFileExt(fileName);
      if ext <> '' then Delete(ext, 1, 1);
      n := DescribeFile('', ext, data, raw, maxOutput, threads, edReport);
      try
        act := n.Find('pta');
        if act <> nil then title := title + act.line;
        n.Render(sl, 0);
      finally
        n.Free;
      end;
    end;
    Result := sl.Text;
  finally
    sl.Free;
  end;
  title := CutUtf8(title, 200);
end;

function IssueUrl(const title, report: string; out cut: Boolean): string;
const NOTE = '[%d lines cut here to fit the link: paste the whole report from pta report]';
var sl: TStringList; base, head, tail, line, mid: string; i, first, last, room, headRoom: Integer;
    enc: array of string; total: Int64;
begin
  base := NEW_ISSUE_URL + '&title=' + UrlEncode(title) + '&body=';
  cut := False;
  sl := TStringList.Create;
  try
    sl.Text := report;
    enc := nil;
    SetLength(enc, sl.Count);
    total := 0;
    for i := 0 to sl.Count - 1 do begin
      enc[i] := UrlEncode(sl[i] + LineEnding);
      Inc(total, Length(enc[i]));
    end;
    if Length(base) + total <= MAX_URL then begin
      head := '';
      for i := 0 to High(enc) do head := head + enc[i];
      Exit(base + head);
    end;
    cut := True;
    { the note at its longest (the count of lines it stands for) }
    room := MAX_URL - Length(base) - Length(UrlEncode(Format(NOTE, [sl.Count]) + LineEnding));
    { the start, up to half the room; then the end, as much as is left }
    headRoom := room div 2;
    head := ''; first := 0;
    while (first <= High(enc)) and (Length(head) + Length(enc[first]) <= headRoom) do begin
      head := head + enc[first];
      Inc(first);
    end;
    tail := ''; last := High(enc);
    while (last >= first) and (Length(head) + Length(tail) + Length(enc[last]) <= room) do begin
      tail := enc[last] + tail;
      Dec(last);
    end;
    mid := UrlEncode(Format(NOTE, [last - first + 1]) + LineEnding);
    line := head + mid + tail;
  finally
    sl.Free;
  end;
  Result := base + line;
end;

function CopyBeside(const fileName: string; const data: TBytes; const dir: string; out msg: string): string;
var path: string; r: TFsResult; o: TOutcome;
begin
  Result := '';
  msg := '';
  path := 'pta-report-' + ExtractFileName(fileName);
  if dir <> '' then path := IncludeTrailingPathDelimiter(dir) + path;
  r := WriteVerified(path, data, Blake3_128(data), omDelete, False, o);
  if r.error = feNotSynced then begin
    msg := path + ': written, but its directory could not be flushed to the disk: ' + SysErrorMessage(r.code) +
           ' (' + r.Text + ')';
    Exit;
  end;
  if not r.Ok then begin
    if r.code >= 0 then msg := path + ': could not write it: ' + SysErrorMessage(r.code) + ' (' + r.Text + ')'
    else msg := path + ': could not write it (' + r.Text + ')';
    Exit;
  end;
  if o.kind <> ocVerified then begin msg := path + ': did not verify'; Exit; end;
  Result := path;
end;

end.
