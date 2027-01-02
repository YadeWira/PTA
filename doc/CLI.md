# The `pta` command

It follows the family's CLI (the same commands, switches, output rules and
exit codes).

```
pta a [options] FILE...     compress:  tex.dds / .ktx / .ktx2 / .pkm -> tex.pta
pta x [options] FILE...     extract:   tex.pta -> tex.dds (the original's extension)
pta list FILE...            textures, original and stored size, hash
pta t FILE...               extract and verify in memory, write nothing
pta info FILE... [--estimate]  structure, and what PTA does with it
pta report [FILE]           a bug report and a link to open an issue
pta bench [FILE...]         time a, a --no-verify and x; with no FILE, on the samples inside the binary
pta selftest                synthetic samples inside the binary
pta --version, -V           the build and the system
pta --help, -h              the commands and switches
```

| switch | what it does |
|---|---|
| `--raw=WxH[,mips]` | `a`, `info`, `report`, `bench`: each input is one headerless texture of that geometry (mips: 1) |
| `--index=FILE.csv` | the same commands, one input: a header line, then `width,height,mips,offset,name` rows; contiguous from 0, covering the file. Names are not stored |
| `--format=NAME` | the block format of `--raw` and `--index`, one for all the textures: `bc1` to `bc5`, `bc6h` (unsigned), `bc6hs` (signed), `bc7`, `etc1`, `etc2rgb`, `etc2rgba1`, `etc2rgba`, `eacr11`, `eacr11s` (signed), `eacrg11` or `eacrg11s` (bc7) |
| `-o PATH` | `a`, `x`, `report`: output name with one input; a directory if it exists or ends in `/` |
| `--output-dir=DIR` | `a`, `x`: output directory |
| `-f`, `--force` | `a`, `x`: replace an existing output, only with something that verified; never an input |
| `-th N`, `--threads=N` | threads, 1 to 64 (default: the processors, up to 8): files first, the largest first, then a file's textures and the segments of large ones. The bytes written do not depend on N |
| `--max-output=SIZE` | `x`, `t`, `info`: refuse a declared original above SIZE (`256M`; `K`/`M`/`G`; `0` = no limit) |
| `--keep-corrupt` | `x`: an output that does not verify stays as `NAME.corrupt` |
| `--no-verify` | `a`: do not decompress the `.pta` to check it before writing |
| `--no-sync` | `a`, `x`, `bench`, `report`: do not wait for each output to reach the disk |
| `--clean-temps` | `a`, `x`: delete the temporaries an interrupted run left |
| `-n`, `--dry-run` | `a`, `x`: do everything but write |
| `-q`, `--quiet` | only errors |
| `--stats` | `a`, `x`, `t`: where each file's time went |
| `--json` | `a`, `x`, `t`, `info`, `list`: a JSON object per file, then a summary |
| `-r N` | `bench`: runs of each, the best counts (3) |
| `--estimate` | `info`: code each input (without the check) to give the `.pta`'s size |
| `--with-file` | `report`: copy FILE beside the report, to attach if you wish |
| `--cpu=PATH` | `plain`, `sse2` (x86-64) or `avx2` (x86-64 with AVX2); default: the best this processor has. The bytes written are the same; `selftest` without it runs every path this processor has |
| `--` | the rest are files |

`--cpu=PATH` may also come before the command. Warnings and errors go to
stderr. On Windows `pta` expands `*` and `?` in file names itself.

A switch given to a command it is not for is a usage error (exit 2).

## info and report

`info` reads headers only for an input it would code (`takes it (not
estimated: ...)`); `--estimate` codes it, which takes about as long as `a
--no-verify`. A `.pta` given to `info` is extracted and checked. `report`
codes the file with `a`'s check, or extracts a `.pta`, only up to 64 MB of
original; above that it gives the structure alone.

## bench and selftest

`bench` prints the system, then for each file the best of `-r` runs of `a`,
`a --no-verify` and `x`, in ms and MB/s (2^20 bytes) of the original, and
the write alone, into a folder of its own in the temporary folder, deleted
afterwards. With no FILE it measures two synthetic textures.

`selftest` compresses and extracts the synthetic samples inside the binary
(every codec) on each SIMD path the processor has, on one thread, and
compares each `.pta` byte for byte (size and BLAKE3-128) with the expected
one. `--cpu=PATH` checks that path alone. Exit 0 only if every check passed.

## report

Versions, the system, the command line with file and folder names replaced,
and, for FILE, its extension, size, BLAKE3-128, structure and what PTA does
with it; then a link that opens an issue with the report in it (cut in the
middle if too long for a link). No texture data, file names or metadata.
`-o` writes the report to a file; `--with-file` copies FILE beside it as
`pta-report-NAME`, which goes nowhere unless you attach it.

## Limits and memory

The largest original is 2047 MiB. Running out of memory is a message and
exit 1; with little memory fewer threads are used. A 32-bit pta has only
its 2 to 4 GiB of address space for the file, the result and the copy that
verifies it: a file of several hundred MiB may already not fit (a stored
900 MiB file did on Linux x86, 1500 MiB did not).

## Inputs

Detection is by content, never by name. DDS (DX10 header, or the old fourCC
`DXT1`..`DXT5`, `ATI1`, `ATI2`, `BC4U`, `BC4S`, `BC5U`, `BC5S`), KTX 1 and
KTX 2 with BC1 to BC7 blocks are taken (BC6H: DXGI 94 to 96, GL `0x8E8E`/`0x8E8F`, `vkFormat` 143/144), KTX 1 and KTX 2 with ETC1, ETC2 and EAC blocks (GL `0x8D64` and `0x9270` to `0x9279`, `vkFormat` 147 to 156), and PKM; anything else is stored as it is, and `a` says why.
Without `--raw` or `--index` a headerless file is stored. With them, a size
that does not match the geometry is an error, and nothing is written. `x`
gives back the file as it was.

## Output names

`a`: the input's name with its extension replaced by `.pta`. `x`: the
`.pta`'s name without `.pta`, with the original's extension (kept in the
`.pta` if it is 1 to 15 letters, digits, `_` or `-`; any other is dropped, and
`x` then adds none). Nothing is written over an existing file without `-f`, and an input
is never written over.

## Exit status

| status | when |
|---|---|
| 0 | every file went through |
| 1 | a file failed (not what the command takes, damaged, not read or written); a `selftest` check failed |
| 2 | usage error |
| 3 | a bug in PTA (`bench` included): `pta report FILE`, then open an issue |
| 130, 143, 129, 141 | ended by SIGINT, SIGTERM, SIGHUP or SIGPIPE, after deleting the temporaries (on Windows `STATUS_CONTROL_C_EXIT`) |

## Writing

Each output is written to a temporary in the same folder, flushed to the
disk, then given its name without replacing anything (unless `-f`), and the
folder flushed. With flushing on, `a` and `x` do each write on a thread of
its own beside the next file's work; the lines still come out in the order of
the inputs.

A run killed without a chance to clean up (`kill -9`, a crash, a power cut)
may leave a `.pta-tmp-PID-N` file. The next run that writes in that folder
names it, and `--clean-temps` deletes it if it is over an hour old and its
process is gone.
