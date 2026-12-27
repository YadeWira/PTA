{ The limits the command and the library apply, in one place. }
unit ptalimits;

{$I pta.inc}
{$ifopt R-}{$fatal ptalimits: range checks ($R+) are mandatory}{$endif}
{$ifopt Q-}{$fatal ptalimits: overflow checks ($Q+) are mandatory}{$endif}

interface

const
  { x's --max-output by default: the largest original it extracts }
  DEFAULT_MAX_OUTPUT = 256 * 1024 * 1024;
  { the largest original: a file is held whole in memory, and what reads and
    writes it counts in 31 bits. 2047 MiB leaves room for the .pta's header
    over an original stored whole }
  MAX_INPUT = (QWord(1) shl 31) - (QWord(1) shl 20);
  { the largest .pta read: the largest original stored, with its header }
  MAX_PTA = MAX_INPUT + 64;
  { how many times the .pta's size a declared original may be }
  MAX_EXPANSION_RATIO = 65536;
  MAX_TEXTURES = 65536;
  MAX_SEGMENTS = 2000000;

implementation

end.
