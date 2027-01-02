#!/bin/sh
# What CI runs on every platform: build (FPC from $FPC, the C compiler from
# $CC), the unit tests with the pinned vectors, the command line's checks,
# the selftest and libpta's C test; on Windows also libpta with little
# memory. hash.txt: the hashes of the selftest's .pta files, which CI checks
# are the same on every platform.
set -eu
LC_ALL=C; export LC_ALL
cd "$(dirname "$0")/.."
OUT=build/ci
T=$OUT/tests
# a C compiler given by its full path (MSYS2's MinGW-w64 gcc on Windows)
# needs its own folder on PATH for its DLLs and its cc1/as
case ${CC:-} in /*) PATH=$(dirname "$CC"):$PATH; export PATH ;; esac
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) EXE=.exe ;; *) EXE= ;; esac
./build.sh $OUT
$T/test_blake3$EXE pas/tests/kat.txt
$T/test_model$EXE
$T/test_format$EXE
$T/test_wrap$EXE
PTA=$OUT/pta$EXE pas/tests/cli.sh
$OUT/pta$EXE selftest > $OUT/selftest.txt || { cat $OUT/selftest.txt; exit 1; }
cat $OUT/selftest.txt
tr -d '\r' < $OUT/selftest.txt | grep 'blake3-128' | sed 's/^ *//' | sort -u > hash.txt
[ -s hash.txt ] || { echo "FAIL: no hashes"; exit 1; }
echo "== libpta"
sh pas/lib/build.sh $OUT/lib > $OUT/lib.log 2>&1 || { cat $OUT/lib.log; echo "FAIL: libpta did not build"; exit 1; }
LIBF=$(tail -1 $OUT/lib.log)
# the test finds the library by its rpath alone
RP=; case "$(uname -s)" in
  Linux) RP="-pthread -Wl,-rpath,$(dirname "$LIBF")" ;;
  Darwin) RP="-Wl,-rpath,$(dirname "$LIBF")" ;;
esac
# shellcheck disable=SC2086
${CC:-cc} -O1 -Wall -Wextra -Ipas/lib pas/lib/test_lib.c -o $OUT/lib/test_lib$EXE "$LIBF" $RP
$OUT/lib/test_lib$EXE
# Windows, with little memory left: an error, never the end of the host nor
# a damaged heap (test_lib.c's own low-memory part is Linux's)
if [ -n "$EXE" ]; then
  L=$OUT/lowmem; rm -rf $L; mkdir -p $L
  ${CC:-cc} -O1 -static -Ipas/lib pas/lib/low_memory_win.c -o $L/low_memory.exe -lpsapi
  cp "$LIBF" $L/pta.dll
  (cd $L && ./low_memory.exe pta.dll 4 0 0 60000 2000 && ./low_memory.exe pta.dll 4 4 0 60000 2000 \
    && ./low_memory.exe pta.dll 4 1 0 60000 2000 1)
fi
