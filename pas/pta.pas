{ pta: lossless recompression of GPU block-compressed textures. The
  commands are in ptacli; doc/CLI.md has the switches. }
program pta;

{$I pta.inc}

uses
  {$ifdef UNIX} cthreads, {$endif}
  SysUtils, ptasysinfo, ptacli;

begin
  { the commit, from PTA_COMMIT at build time ('' if not set): here, in the
    program, which is compiled every time }
  BuildCommit := {$I %PTA_COMMIT%};
  BuildDate := {$I %DATE%};
  RunCli;
end.
