# libpta

`pas/lib/pta.h` is the contract. Build with `sh pas/lib/build.sh <dir>`
(`pta.so`, `pta.dll`, `pta.dylib`); `FPC="fpc -Twin64 -Px86_64"` builds the
Windows DLL from Linux. FreePascal is all it needs.

It takes raw block data (BC1 to BC7, BC6H unsigned `PTA_BC6H` or signed
`PTA_BC6HS`; ETC1, ETC2 and EAC, `PTA_ETC1` to `PTA_EAC_RG11S`, 16 to 23),
with format, width, height and mip count, and
writes the same `.pta` container as the command, with source "raw".
`pta_compress` returns `PTA_E_NOT_TAKEN` for what PTA does not take or cannot
make smaller: keep that data your own way. Every result is verified by
decoding it back.

No function prints or installs a signal handler. Running out of memory is
`PTA_E_MEMORY`: everything a call needs is taken before its threads start,
some address space is set aside so that the failure can be raised, and a
thread is only started when there is room for it (fewer threads, same
bytes). This was checked with memory limits on Linux x86-64 (`test_lib.c`)
and, before the textures were cut
into segments, Windows 10 x64 (a job's memory limit). CI runs
`low_memory_win.c` (small textures) on Windows x64 and x86. What cannot be ruled out: the
host's own threads taking the last memory between a check and the runtime's
use of it.

The largest original is 2047 MiB; in a 32-bit program, much less fits in
the address space, and the call then returns `PTA_E_MEMORY`.

Compressing and extracting run at the same speed (context mixing). Threads
share the textures and the segments of large ones ([CODEC.md](CODEC.md)); each
busy thread holds one model. `pta_memory(tex, count, level, compress,
threads)` says what a call may take: the models exactly, plus `2 * data +
max(data, coded pieces)` to compress and `2 * data + max(0, data - models)` to
extract (`data`: the block bytes). `level` is 0; others are refused.

The figure is memory in use, not address space: thread stacks and the 8 MB
set aside are not in it, so it does not size a `ulimit -v`. A result of 0
means there is no figure: bad arguments, more than 65536 textures or 2047 MiB
of data, or not enough memory to work it out (`pta.h`).

`pta_decompress` also opens the `.pta` files of the command and gives back
the whole original file. The test is `pas/lib/test_lib.c`.
