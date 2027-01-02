# PTA design

PTA recompresses GPU block-compressed textures losslessly, byte for byte.
Family rules (pack-algorithm: CLI.md, STABILITY.md, README template) apply.

## Scope and fixed decisions

- Takes BC1 to BC5 (`bcx1`), BC6H unsigned and signed (`bch1`), BC7
  (`pta1`), and ETC1, ETC2 and EAC (`etx1`).
- One interleaved arithmetic-coded stream per texture. There is no fast
  profile and no "split fields + zstd/LZ" mode (patent risk), now or as a
  hidden fallback.
- Integer arithmetic only. The same bytes on every compiler, platform,
  optimisation level, CPU path and thread count.
- FreePascal, with x86-64 assembly for the model's kernels (C only in the
  library's test), no external libraries, no GPL or LGPL code. MIT; code taken from
  sibling projects is credited in NOTICE.
- Codec names `pta1`, `bcx1`, `bch1` and `etx1` (no trailing z, o or 8; a new version gets a
  new name).
  7-Zip method IDs reserved for PTA: `03 7F Ax`. No plugins yet.

## Module layout

| file | what it does |
|---|---|
| `pas/ptablock.pas` | the interface below: geometry, memory, encode and decode of one texture |
| `pas/ptamodel.pas`, `pas/ptamtab.inc` | BC7 parse/pack (from `bcn`), the model and the coder; constant tables |
| `pas/ptambcx.inc` | BC1 to BC5 parse/pack and model, included in `ptamodel` |
| `pas/ptambch.inc` | BC6H parse/pack, model and coder, included in `ptamodel` |
| `pas/ptametc.inc` | ETC and EAC parse/pack and model, included in `ptamodel` |
| `pas/ptapkm.pas` | PKM files |
| `pas/tests/test_model.pas`, `pas/tests/vectors/`, `tools/`, `doc/CODEC.md` | the model's test, vectors, generators and description |
| `pas/pta.pas`, `pas/pta.inc` | program; shared compiler options (`{$R+}{$Q+}` as the family) |
| `pas/ptacli.pas` | commands, options, exit codes, output names |
| `pas/ptaformat.pas` | the `.pta` container, hash check, store fallbacks, verify |
| `pas/ptawrap.pas` | input detection, the segment layout, raw input (`--raw`, `--index`) |
| `pas/ptadds.pas`, `pas/ptaktx.pas` | DDS; KTX 1 and 2 |
| `pas/ptapar.pas`, `pas/ptathread.pas` | textures and files on threads |
| `pas/ptafs.pas`, `ptablake3.pas`, `ptalimits.pas`, `ptaconsole.pas`, `ptasysinfo.pas`, `ptacpu.pas`, `ptareserve.pas`, `ptaheap.pas` | ported from the siblings (PZA/PJA) |
| `pas/ptainfo.pas`, `ptareport.pas`, `ptabench.pas`, `ptaselftest.pas`, `ptaselftest.inc` | info, report, bench, selftest |
| `pas/lib/ptalib.pas`, `pas/lib/build.sh`, `pas/lib/test_lib.c` | the shared library (`pta.so`, `pta.dll`, `pta.dylib`) |
| `pas/tests/test_format.pas`, `test_wrap.pas`, `test_blake3.pas`, `cli.sh` | |
| `build.sh`, `.github/`, `README.md`, `LICENSE`, `NOTICE`, `doc/CLI.md`, `FORMAT.md`, `STABILITY.md`, `LIBRARY.md` | |

## Internal interface: `pas/ptablock.pas`

All that the container and the library use of the model.

```pascal
unit ptablock;
{$I pta.inc}
interface

const
  PTA_BC1 = 1; PTA_BC2 = 2; PTA_BC3 = 3; PTA_BC4 = 4; PTA_BC5 = 5; PTA_BC6H = 6; PTA_BC7 = 7;   { as pta.h }
  PTA_BC6HS = 8;               { BC6H signed }
  PTA_ETC1 = 16; PTA_ETC2_RGB = 17; PTA_ETC2_RGBA1 = 18; PTA_ETC2_RGBA = 19;
  PTA_EAC_R11 = 20; PTA_EAC_R11S = 21; PTA_EAC_RG11 = 22; PTA_EAC_RG11S = 23;
  PTA_CODEC_STORED = 0;        { the blocks as they are; C handles it }
  PTA_CODEC_PTA1   = 1;        { "pta1", BC7 }
  PTA_CODEC_BCX1   = 2;        { "bcx1", BC1 to BC5 }
  PTA_CODEC_BCH1   = 3;        { "bch1", BC6H }
  PTA_CODEC_ETX1   = 4;        { "etx1", ETC1, ETC2 and EAC }
  PTA_MAX_DIM  = 65536;
  PTA_MAX_MIPS = 17;

type
  TPtaGeom = record
    format: Byte;              { PTA_BCn }
    width, height: LongWord;   { pixels }
    mips: Byte;
  end;

  TPtaModelStatus = (msOK,
    msNotSmaller,    { encode: the output would not fit dstCap }
    msUnsupported,   { a format or codec this build does not code }
    msMemory,        { the workspace could not be had }
    msData,          { decode: the stream is visibly not a valid one }
    msInternal);     { encode: an inconsistency in the coder (a bug) }

{ dimensions in 1..PTA_MAX_DIM, mips from 1 to the 1x1 level, format
  one of the above }
function PtaGeomValid(const g: TPtaGeom): Boolean;
{ bytes of one level, and of all of them; g must be valid }
function PtaLevelBytes(const g: TPtaGeom; level: Integer): QWord;
function PtaGeomBytes(const g: TPtaGeom): QWord;
{ the codec `a` uses for a format; PTA_CODEC_STORED if none }
function PtaModelCodec(format: Byte): Byte;
{ peak bytes one encode or decode of g allocates, src and dst not counted }
function PtaModelMemory(const g: TPtaGeom): QWord;

{ src: PtaGeomBytes(g) bytes, level 0 first, blocks in row order.
  dstLen is valid only with msOK and is at most dstCap. }
function PtaModelEncode(const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstCap: SizeUInt; out dstLen: SizeUInt): TPtaModelStatus;
{ dstLen must be PtaGeomBytes(g). The caller checks the result's hash. }
function PtaModelDecode(codec: Byte; const g: TPtaGeom; src: PByte; srcLen: SizeUInt;
  dst: PByte; dstLen: SizeUInt): TPtaModelStatus;
```

Contract:

- No exception leaves these functions, nothing is printed, nothing ends the
  process. Reentrant: no mutable globals or threadvars; constant tables are
  `const` (nothing built at start-up with floating point).
- The workspace is one block, allocated by `ptablock` for each call.
- Decode on any input, truncated or damaged, stays inside `src`, `dst` and
  the workspace and ends in time proportional to the block count. Reading
  past `src` gives zeros.
- Table sizes depend only on the geometry, never on threads or free memory.
  Budget: 128 MB plus 128 bytes per block (the figure in `pta.h`); smaller
  tables for small textures are welcome (thousands of them).
- Bit-exactness covers every block: all 8 modes and the reserved one.

The order of coding inside a texture (which mip first, the contexts) is fixed
in `doc/CODEC.md`. The container always hands over level 0 first, whatever the
file's order.

## The `.pta` container (format 1)

Little endian. Not frozen before 0.9.0.

| offset | size | field |
|---|---|---|
| 0 | 4 | magic `P T A $1A` |
| 4 | 1 | format = 1 |
| 5 | 1 | flags: bit 0 = stored (the payload is the original as it is) |
| 6 | 1 | source: 0 raw blocks, 1 DDS, 2 KTX 1, 3 KTX 2, 4 PKM |
| 7 | 1 | length n of the original's extension, 0 to 15 (letters, digits, `_`, `-`) |
| 8 | 8 | original size |
| 16 | 16 | BLAKE3-128 of the original |
| 32 | n | extension |

Stored: the original follows. Otherwise:

1. `u32` textures (1..65536), `u32` segments, `u32` wrapper length.
2. Texture table, 16 bytes each: `u8` format, `u8` codec, `u8` mips,
   `u8` 0, `u32` width, `u32` height, `u32` coded length.
3. Segment table: `u8` kind, then 0: `u32` length (next wrapper bytes);
   1: `u32` texture, `u8` level; 2: `u32` texture (all its levels, largest
   first). No segments (count 0): all textures in table order, no wrapper.
4. The wrapper bytes (headers, metadata, padding, trailing bytes), as they
   are.
5. The coded textures, in table order. The file ends there.

A **texture** is one independent unit: one 2D surface with its mip chain (an
array layer or cube face is one). `pta1` cuts a large texture into independent
stripes ([CODEC.md](CODEC.md), Segments). Codec 0 (stored) is used for a texture whose coded form
would not be smaller. If the whole `.pta` would not be smaller than the
original, or nothing in the file is taken, the file is written stored.

Reader limits, all checked before allocating or decoding: original at most
2047 MiB and `--max-output`; at most 65,536 textures; at most 2,000,000 segments;
valid geometry; coded length not above the texture's bytes (equal for codec
0); every level of every texture placed exactly once; wrapper lengths and
surfaces adding up to the original size; no bytes left over; declared size at
most 65,536 times the `.pta`'s. An unknown format, flag, source, codec, block
format or segment kind is "written by a newer PTA"; anything else that fails
is damage.

## Inputs, and rebuilding them byte for byte

Detection is by content, never by name. The container keeps every byte that
is not block data as wrapper, so nothing is regenerated from parsed fields:
extraction is concatenation in segment order.

| input | taken when | layout |
|---|---|---|
| DDS | `DDS `, header 124; fourCC `DXT1`..`DXT5`, `ATI1`, `ATI2`, `BC4U`, `BC4S`, `BC5U`, `BC5S`, or a DX10 header with DXGI 70..84 or 94..99; 2D, array or cube; not a volume | header; each element's chain (kind 2); any tail |
| KTX 1 | little endian, `glType` = 0, internal format `0x83F0..0x83F3`, `0x8C4C..0x8C4F`, `0x8DBB..0x8DBE`, `0x8E8C..0x8E8F`, `0x8D64`, `0x9270..0x9279`; no 3D | header and key/values; per level its `imageSize` as wrapper, then each layer/face (kind 1) |
| KTX 2 | `vkFormat` 131..156, no supercompression, no 3D | levels placed by the level index, in file order (usually smallest first), split per layer/face (kind 1); the rest is wrapper |
| PKM | `PKM ` 1.0 (ETC1) or 2.0 (types 0, 1, 3 to 8); one level; the block size must be the picture's rounded up to 4 | the 16-byte header; the blocks (kind 2); any tail |
| raw blocks | only with `--raw` or `--index` (`--format`, BC7 by default) | no segments |

A mip count of 0 in a header means 1 level. Truncated data, offsets outside
the file or overlapping, sizes that overflow, a mip count past 1x1: not
taken, with the reason; the file is stored. Other formats (ASTC, PVRTC, ...)
are stored and `a` says so.

## Method

`a`: read; parse; code each texture (`PtaModelEncode`, `dstCap` = its size -
1, else stored); assemble; then **decompress the assembled `.pta` and compare
it with the input** (skipped only with `--no-verify`); write to a temporary,
fsync, rename without replacing, fsync the folder. A mismatch writes nothing
and is a bug (exit 3).

`x`, `t`: check the headers and limits; decode; check size and BLAKE3-128;
only then write (`x`).

The BC7 model starts from the phase 0 prototypes (context mixing over pixels
decoded so far and the other mip levels), rewritten in integers.

## Command line

As the family's CLI.md, including output naming, exit codes (0, 1, 2, 3 and
signals), durable writes, `--json` and wildcard expansion on Windows.

    pta a [options] FILE...     tex.dds / .ktx / .ktx2 / .pkm -> tex.pta
    pta x [options] FILE...     tex.pta -> tex.dds (the original's extension)
    pta list FILE...            textures, original and stored size, hash
    pta t FILE...               extract and verify in memory
    pta info FILE...            structure, and what PTA does with it
    pta report [FILE]           bug report: no texture data, no names, no metadata contents
    pta bench FILE...
    pta selftest                synthetic samples only, with their expected .pta
    pta --version, -V

Options: `-o`, `--output-dir`, `-f`, `-th N` (default: processors, up to 8),
`--max-output` (256M), `--keep-corrupt`, `--no-verify`, `--no-sync`,
`--clean-temps`, `-n`, `-q`, `--stats`, `--json`, `--cpu=PATH` (`plain`; `sse2` and `avx2` on x86-64), `-r`, `--with-file`, `--`.

PTA's own, for headerless block data (`a`, `info`, `report`, `bench`):

- `--raw=WxH[,mips]`: each input is one texture of that geometry.
- `--format=NAME`: the block format of `--raw` and `--index` (bc7;
  [CLI.md](CLI.md) lists the names).
- `--index=FILE.csv`: one input; header line, then
  `width,height,mips,offset,name` rows, contiguous from 0 and covering
  the file. Names are not stored.

Without either, a headerless file is stored. A size that does not match is an
error (exit 1), not a stored file. `x` gives back the concatenated file.

Threads go to files first, then to a file's textures, largest first, as in
the family.

## Library

`pas/lib/pta.h` is the contract: raw blocks in (`pta_compress`,
`pta_compress_many`), `pta_memory`, `pta_list`, `pta_decompress`, `pta_free`.
It writes the
same container with source 0 and no extension. No exception leaves an
export. Memory: the workspaces (`PtaModelSegMemory`, one per thread) and the
output buffers are taken before the threads start, so a job takes no memory;
the workspaces come from the system itself (`PtaWorkspaceNew`: `mmap`,
`VirtualAlloc`) and return to it when freed, not from FreePascal's heap, which
could keep one mapped and map the next beside it;
a thread there is no room for is not started (`ptathread.RoomForThread`), and
the call goes on with fewer. `ptareserve` (from PJA, installed over the
memory manager by the library and the command) serves a small block the
system has no memory for from slots that always exist, so that
`EOutOfMemory` can be raised, and a larger one raises it; an export asks
`RoomForCall` first, and every thread of ours `HoldRoom`. `ptaheap` (Windows
library) reports a failed request as nil, which `ptareserve` takes.
On Unix, with less than 256 MB to be had, a call into the library waits
until no other one is running (`RoomForCall`, `CallDone`): a running call's
allocation could otherwise take the room the next one's threadvars need, and
FreePascal 3.2.2 then recurses until the stack overflows. The host's own
threads can still take it.
On Windows `RoomForCall` also commits 128 KB of the caller's stack with
`VirtualAlloc`, which fails where growing the stack would end the process
(x86 and x86-64; not done on other processors). Not closed there: a thread's
threadvars are taken by the runtime after the room for them was given back,
and another thread can take it in between (exit code 226, `0xE2`; a few in a
thousand processes of `pas/lib/low_memory_win.c` with four host threads).

## Tests and traps

- Test the binary built with release flags: FPC 3.2.2 can miscompile nested
  inline bit readers at -O2/-O3.
- Determinism: encode with one build, decode with another (-O0, -O3, clang,
  32-bit, MinGW, ARM64); `selftest` carries the expected bytes.
- Fuzz the container and the model's decoder with truncated and flipped input.
- Family traps: `Windows` before `SysUtils`; count CPUs yourself on Unix;
  join threads by event, not `WaitFor`; no `LongWord(...)` around an `Int64`
  expression.
- Game textures never enter the repo, the tests or a binary. Tune on dev;
  report holdout and CC0 separately, with the load beside any timing.
