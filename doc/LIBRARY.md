# libpta

`pas/lib/pta.h` is the contract. Build with `sh pas/lib/build.sh <dir>`
(`pta.so`, `pta.dll`, `pta.dylib`); `FPC="fpc -Twin64 -Px86_64"` builds the
Windows DLL from Linux. FreePascal is all it needs.

It takes raw block data (BC7), with format, width, height and mip count, and
writes the same `.pta` container as the command, with source "raw".
`pta_compress` returns `PTA_E_NOT_TAKEN` for what PTA does not take or cannot
make smaller: keep that data your own way. Every result is verified by
decoding it back.

No function prints or installs a signal handler. Running out of memory is
`PTA_E_MEMORY`: everything a call needs is taken before its threads start,
some address space is set aside so that the failure can be raised, and a
thread is only started when there is room for it (fewer threads, same
bytes). This was checked with memory limits on Linux x86-64 (`test_lib.c`)
and Windows 10 x64 (a job's memory limit). What cannot be ruled out: the
host's own threads taking the last memory between a check and the runtime's
use of it.

The largest original is 2047 MiB.

Compressing and extracting run at the same speed (context mixing), one
thread per texture; each busy thread holds one model ([CODEC.md](CODEC.md),
Memory).

`pta_decompress` also opens the `.pta` files of the command and gives back
the whole original file. The test is `pas/lib/test_lib.c`.
