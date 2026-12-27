#!/bin/sh
# What CI runs: build, unit tests, the command line's checks, the selftest
# and the library's test.
set -eu
cd "$(dirname "$0")/.."
./build.sh build/ci
T=build/ci/tests
$T/test_blake3 pas/tests/kat.txt
$T/test_model
$T/test_format
$T/test_wrap
PTA=build/ci/pta pas/tests/cli.sh
build/ci/pta selftest
sh pas/lib/build.sh build/ci/lib
${CC:-cc} -O1 -Wall -Wextra -Ipas/lib pas/lib/test_lib.c build/ci/lib/pta.so -o build/ci/lib/test_lib -lpthread
LD_LIBRARY_PATH=build/ci/lib build/ci/lib/test_lib
