#!/bin/sh
# libpta: PTA as a shared library (pta.h). From PZA's and POA's
# pas/lib/build.sh.
#
#   pas/lib/build.sh <out dir>     -> <out dir>/pta.so (pta.dll, pta.dylib)
#
# FPC picks the FreePascal compiler and its target options (-Twin64 builds
# the Windows DLL from Linux).
set -eu
OUT=${1:?usage: build.sh <out dir>}
apath() {
  p=$(cd "$1" && pwd)
  case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) p=$(echo "$p" | sed -E 's|^/([A-Za-z])/|\1:/|') ;; esac
  echo "$p"
}
HERE=$(apath "$(dirname "$0")"); PAS=$(dirname "$HERE")
FPC=${FPC:-fpc}
mkdir -p "$OUT/u"
OUT=$(apath "$OUT")
WIN=; case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) WIN=1 ;; esac
case "$FPC" in *-Twin*) WIN=1 ;; esac
if [ -n "$WIN" ]; then EXT=dll; CG=; else EXT=so; CG=-Cg; fi
LDN=
if [ -z "$WIN" ] && [ "$(uname -s)" = Darwin ]; then EXT=dylib; LDN="-k-install_name -k@rpath/pta.dylib"; fi
# shellcheck disable=SC2086
MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' $FPC -B -O3 $CG $LDN -Fu"$PAS" -Fi"$PAS" -FU"$OUT/u" \
  -o"$OUT/pta.$EXT" "$HERE/ptalib.pas" > "$OUT/fpc.log" 2>&1 || { cat "$OUT/fpc.log"; exit 1; }
echo "$OUT/pta.$EXT"
