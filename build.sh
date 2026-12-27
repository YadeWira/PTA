#!/bin/bash
# Builds pta (release: -O3) and the tests (-O1 with every check on) into
# build/ (or $1).
#   ./build.sh            -> build/pta, build/tests/*
#   FPC="fpc -Pi386" ./build.sh build32
# PTA_COMMIT is taken from git when not set.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
export PTA_COMMIT=${PTA_COMMIT:-$(git -C "$HERE" describe --always --dirty --abbrev=7 2> /dev/null || true)}
OUT=${1:-build}
FPC=${FPC:-fpc}
# FPC gets paths relative to the repository (MSYS would mangle absolute ones)
cd "$HERE"
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) EXE=.exe ;; *) EXE= ;; esac
mkdir -p "$OUT/rel" "$OUT/tests/u"
V=(-Fu"pas" -Fi"pas")
fpc_run() { $FPC "$@" > "$OUT/fpc.log" 2>&1 || { cat "$OUT/fpc.log"; exit 1; }; }
fpc_run -B -O3 "${V[@]}" -FU"$OUT/rel" -o"$OUT/pta$EXE" pas/pta.pas
cp "$OUT/fpc.log" "$OUT/fpc-pta.log"
for t in test_blake3 test_model test_format test_wrap; do
  fpc_run -B -O1 "${V[@]}" -FU"$OUT/tests/u" -o"$OUT/tests/$t$EXE" "pas/tests/$t.pas"
done
echo "built $OUT/pta and $OUT/tests"
