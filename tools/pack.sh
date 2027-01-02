#!/bin/sh
# One platform's release files, from what .github/test.sh built in build/ci:
# the pta command and libpta, each with the licence, in dist/.
#   tools/pack.sh <version> <platform>     e.g. 0.1.0 linux-x86_64
set -eu
V=${1:?usage: pack.sh <version> <platform>}
P=${2:?usage: pack.sh <version> <platform>}
cd "$(dirname "$0")/.."
case $P in
  windows-*) EXE=.exe; LIB=pta.dll ;;
  macos-*) EXE=; LIB=pta.dylib ;;
  *) EXE=; LIB=pta.so ;;
esac
CLI=pta-$V-$P; LIBP=pta-$V-lib-$P
rm -rf dist "$CLI" "$LIBP"
mkdir -p dist "$CLI" "$LIBP"
cp build/ci/pta$EXE README.md doc/CLI.md doc/STABILITY.md LICENSE NOTICE "$CLI/"
cp build/ci/lib/$LIB pas/lib/pta.h doc/LIBRARY.md LICENSE NOTICE "$LIBP/"
for d in "$CLI" "$LIBP"; do
  case $P in
    windows-*) 7z a -tzip -bso0 "dist/$d.zip" "$d" ;;
    # (bsdtar, macOS's, and GNU tar both take --numeric-owner)
    *) tar --numeric-owner -czf "dist/$d.tar.gz" "$d" ;;
  esac
done
rm -rf "$CLI" "$LIBP"
ls -l dist
