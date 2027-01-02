#!/bin/bash
# The command line's checks: commands, names, exit codes, refusals, damage,
# threads. Synthetic files only. PTA=path/to/pta pas/tests/cli.sh
# Linux, macOS, and Windows under Git Bash. The little-memory part needs
# `ulimit -v` and runs on Linux only.
set -u
PTA=$(realpath "${PTA:-build/pta}")
COMPAT=$(cd "$(dirname "$0")" && pwd)/compat
D=$(mktemp -d "${TMPDIR:-/tmp}/pta-cli.XXXXXX")
trap 'rm -rf "$D"' EXIT
cd "$D"
fails=0; checks=0
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) WINDOWS=1 ;; *) WINDOWS= ;; esac
ok() { checks=$((checks+1)); [ "$1" = 0 ] || { fails=$((fails+1)); echo "FAIL: $2"; }; }
# run WANTED_EXIT description args...
run() { local want=$1 what=$2; shift 2; "$PTA" "$@" > out.txt 2> err.txt; local got=$?
  # Windows ends lines with CR LF
  if [ -n "$WINDOWS" ]; then sed -i 's/\r$//' out.txt err.txt; fi
  [ "$got" = "$want" ]; ok $? "$what (exit $got, wanted $want: $(head -c 300 err.txt))"; }

python3 - <<'PY'
import struct, random
random.seed(7)
def size(w, h, m): return sum(((max(1,w>>l)+3)//4)*((max(1,h>>l)+3)//4)*16 for l in range(m))
def dds(w, h, m, data, dxgi=98):
    head = bytearray(148); head[0:4] = b'DDS '
    for at, v in ((4,124),(8,0xA1007),(12,h),(16,w),(28,m),(76,32),(80,4),(84,0x30315844),(128,dxgi),(132,3),(140,1)):
        struct.pack_into('<I', head, at, v)
    return bytes(head) + data
open('zero.dds','wb').write(dds(256, 256, 9, bytes(size(256,256,9))))
open('noise.dds','wb').write(dds(32, 32, 6, random.randbytes(size(32,32,6))))
open('bc1.dds','wb').write(dds(32, 32, 1, bytes(512), 71))
open('bc6.dds','wb').write(dds(32, 32, 1, bytes(1024), 95))
open('other.dds','wb').write(dds(32, 32, 1, bytes(1024), 10))
open('raw.bc6','wb').write(bytes(range(256)) * 16)
open('raw.bc4','wb').write(bytes(64 * 64 // 2))
open('etc.pkm','wb').write(b'PKM 20' + struct.pack('>HHHHH', 3, 64, 64, 64, 62) + bytes(16 * 16 * 16))
open('raw.etc','wb').write(bytes(range(256)) * 16)
open('raw.bc7','wb').write(bytes(size(64,64,1)))
open('two.bc7','wb').write(bytes(size(64,64,1) + size(16,8,2)))
open('two.csv','w').write('width,height,mips,offset,name\n64,64,1,0,secretname\n16,8,2,%d,other\n' % size(64,64,1))
open('junk.txt','wb').write(b'not a texture\n' * 20)
open('empty','wb')
PY

run 0 version --version
run 0 help --help
run 2 'no arguments'
run 2 'unknown command' frob x
run 2 'unknown option' a --frob zero.dds
run 2 'no input' a
run 2 'bad threads' a -th 0 zero.dds
run 2 'bad raw' a --raw=0x4 raw.bc7
run 2 'raw and index' a --raw=64x64 --index=two.csv raw.bc7
run 2 '--raw for x' x --raw=64x64 zero.dds
run 2 'index with two inputs' a --index=two.csv two.bc7 raw.bc7

for f in zero.dds noise.dds bc1.dds bc6.dds other.dds etc.pkm junk.txt empty; do
  cp "$f" keep
  run 0 "a $f" a "$f"
  p=${f%.*}.pta
  [ -f "$p" ]; ok $? "$p written"
  cmp -s "$f" keep; ok $? "$f untouched"
  mkdir -p x; run 0 "x $p" x -f "$p" --output-dir=x
  cmp -s "$f" "x/$f"; ok $? "$f comes back"
  run 0 "t $p" t "$p"
  run 0 "list $p" list "$p"
  run 0 "info $p" info "$p"
  run 0 "info $f" info "$f"
done
run 0 'a other again' a -f other.dds
grep -q 'not a block format' out.txt; ok $? 'another format says why it is stored'
"$PTA" info bc6.pta | grep -q BC6H; ok $? 'bc6h is coded as bc6h'
for f in bc6h bc6hs; do
  run 0 "raw $f" a -f --format=$f --raw=64x64 raw.bc6
  run 0 "raw $f x" x -f raw.pta --output-dir=x
  cmp -s raw.bc6 x/raw.bc6; ok $? "raw $f comes back"
  name=BC6H; if [ $f = bc6hs ]; then name='BC6H signed'; fi
  run 0 "list raw $f" list raw.pta
  grep -q "0: $name 64x64" out.txt; ok $? "list names $f"
  rm -f raw.pta
done
"$PTA" info etc.pta | grep -q 'ETC2 RGBA'; ok $? 'pkm is coded as etc2'
for f in etc1:128x64:ETC1 etc2rgb:128x64:'ETC2 RGB' etc2rgba1:128x64:'ETC2 RGBA1' etc2rgba:64x64:'ETC2 RGBA' \
         eacr11:128x64:'EAC R11' eacr11s:128x64:'EAC R11 signed' eacrg11:64x64:'EAC RG11' eacrg11s:64x64:'EAC RG11 signed'; do
  IFS=: read -r format size name <<< "$f"
  run 0 "raw $format" a -f --format=$format --raw=$size raw.etc
  run 0 "raw $format x" x -f raw.pta --output-dir=x
  cmp -s raw.etc x/raw.etc; ok $? "raw $format comes back"
  run 0 "list raw $format" list raw.pta
  grep -q "0: $name $size" out.txt; ok $? "list names $format"
  rm -f raw.pta
done
run 0 'list bc1' list bc1.pta
grep -q 'BC1' out.txt || { "$PTA" info bc1.pta | grep -q BC1; }; ok $? 'bc1 is coded as bc1'
run 2 'bad format' a --format=bc6 --raw=64x64 raw.bc4
run 2 'format without raw' a --format=bc4 zero.dds
run 0 'raw bc4' a --format=bc4 --raw=64x64 raw.bc4
run 0 'raw bc4 x' x raw.pta --output-dir=x
cmp -s raw.bc4 x/raw.bc4; ok $? 'raw bc4 comes back'
run 1 'raw bc3 size' a -f --format=bc3 --raw=64x64 raw.bc4
rm -f raw.pta
run 1 'no overwrite' a zero.dds
run 0 'overwrite' a -f zero.dds
run 1 'input is the output' a -f zero.pta -o zero.pta
run 1 'already a pta' a -f zero.pta -o other.pta
run 1 'missing' a nothing.dds
run 1 'directory' a x
run 1 'raw size' a --raw=32x32 raw.bc7
[ ! -e raw.pta ]; ok $? 'nothing written for a wrong size'
run 0 'raw' a --raw=64x64 raw.bc7
run 0 'raw x' x raw.pta --output-dir=x
cmp -s raw.bc7 x/raw.bc7; ok $? 'raw comes back'
run 0 'index' a --index=two.csv two.bc7
run 0 'index x' x two.pta --output-dir=x
cmp -s two.bc7 x/two.bc7; ok $? 'index comes back'
grep -aq secretname two.pta; [ $? != 0 ]; ok $? 'names are not stored'
run 1 'index missing' a -f --index=none.csv two.bc7
run 1 'max-output' x -f zero.pta --output-dir=x --max-output=1K
run 0 'json' list --json zero.pta
python3 -c 'import json,sys; [json.loads(l) for l in open("out.txt")]'; ok $? 'json parses'
run 0 'json a' a -f --json zero.dds noise.dds
python3 -c 'import json,sys; [json.loads(l) for l in open("out.txt")]'; ok $? 'json a parses'
run 0 'stats' a -f --stats zero.dds
run 0 'dry run' a -n junk.txt -o dry.pta
[ ! -e dry.pta ]; ok $? 'dry run writes nothing'

# the same bytes with any number of threads
for n in 1 2 8; do run 0 "th $n" a -f -th $n --index=two.csv two.bc7 -o th$n.pta; done
cmp -s th1.pta th2.pta && cmp -s th1.pta th8.pta; ok $? 'threads change no byte'

# a texture of several segments (2048x1032: two stripes and a tail), written
# and extracted by separate runs: the same bytes with any threads and path
python3 -c 'b = bytes([0x40]) + bytes(15); open("big.bc7","wb").write(b * sum((max(1,2048>>l)+3)//4 * ((max(1,1032>>l)+3)//4) for l in range(12)))'
for n in 1 4; do run 0 "split a th $n" a -f -th $n --raw=2048x1032,12 big.bc7 -o big$n.pta; done
cmp -s big1.pta big4.pta; ok $? 'split: threads change no byte'
for c in plain sse2 avx2; do
  "$PTA" --cpu=$c --version > /dev/null 2>&1 || continue
  run 0 "split a $c" a -f --cpu=$c --raw=2048x1032,12 big.bc7 -o big-$c.pta
  cmp -s big1.pta big-$c.pta; ok $? "split: $c writes the same bytes"
  run 0 "split x $c" x -f --cpu=$c -th 3 big1.pta -o back.bc7
  cmp -s big.bc7 back.bc7; ok $? "split: $c gives it back"
done
run 2 'unknown path' --cpu=mmx selftest

# damage: nothing is written, exit 1, never a bug (3)
python3 - <<'PY'
d = bytearray(open('zero.pta','rb').read())
open('cut.pta','wb').write(d[:len(d)//2])
e = bytearray(d); e[-1] ^= 1; open('flip.pta','wb').write(e)
e = bytearray(d); e[4] = 9; open('newer.pta','wb').write(e)
e = bytearray(d); e[20] ^= 1; open('hash.pta','wb').write(e)
PY
for f in cut flip newer hash junk.txt; do
  p=$f; [ -f $f.pta ] && p=$f.pta
  rm -rf y; mkdir y
  run 1 "x $p" x $p --output-dir=y
  [ -z "$(ls -A y)" ]; ok $? "$p writes nothing"
  run 1 "t $p" t $p
done
run 1 'keep corrupt' x --keep-corrupt hash.pta --output-dir=y
ls y | grep -q corrupt; ok $? 'kept as .corrupt'

run 0 report report zero.dds -o rep.txt
grep -q 'zero' rep.txt; [ $? != 0 ]; ok $? 'report has no file name'
run 0 'report without file' report
# report: after --, a name that starts with a dash is a file, not an option
cp zero.dds ./-secretname.bc7; cp zero.dds ./--secretkey=secretval.bc7
run 0 'report dash name' report -o rep2.txt -- -secretname.bc7
grep -q secret rep2.txt out.txt; [ $? != 0 ]; ok $? 'report hides a dash name (text and link)'
run 0 'report --x= name' report -- --secretkey=secretval.bc7
grep -q secret out.txt; [ $? != 0 ]; ok $? 'report hides a --x=y name'
rm -f -- -secretname.bc7 --secretkey=secretval.bc7

# an option of another command is a usage error
for o in 'list -f' 'list -n' 'list --max-output=1' 'list --keep-corrupt' 'a --keep-corrupt' 'a --max-output=1' \
         'x --estimate' 'a --estimate' 't -f' 'info -n'; do
  set -- $o
  run 2 "$o" $o zero.pta
done

# info codes only with --estimate; its size, and report's, is the .pta's
run 0 'a for sizes' a -f zero.dds
size=$(($(wc -c < zero.pta)))
run 0 'info no estimate' info zero.dds
grep -q 'not estimated' out.txt && ! grep -q pta_size out.txt; ok $? 'info does not code without --estimate'
run 0 'info estimate' info --estimate zero.dds
grep -q "pta_size: $size$" out.txt; ok $? "info --estimate gives the .pta's size ($size)"
run 0 'report size' report zero.dds
grep -q "^pta_size: $size$" out.txt; ok $? "report gives the .pta's size ($size)"
run 0 'help' --help
grep -q 'a, info, report, bench: each input' out.txt; ok $? 'help lists the commands of --raw'

# over the limit: refused by name, before anything is read
truncate -s 2147483648 big.bin
run 1 '2 GiB' a big.bin
grep -q '2047 MiB' err.txt; ok $? '2 GiB says the limit'
[ ! -e big.pta ]; ok $? 'nothing written over the limit'
rm -f big.bin

# a stored file past 2^31 / 100 bytes: the ratio must not overflow on 32 bits
truncate -s 24M mid.bin
for c in 'a -f' 'info --estimate' 'bench -r 1'; do run 0 "24 MB: $c" $c mid.bin; done
run 0 '24 MB: list' list mid.pta
run 0 '24 MB: x' x -f mid.pta --output-dir=x
cmp -s mid.bin x/mid.bin; ok $? '24 MB comes back'
rm -f mid.bin mid.pta x/mid.bin

# little memory: exit 0, or 1 with a message; never a silent end (217) or a
# crash. Linux only: macOS refuses `ulimit -v`, and Windows has none
# (libpta is checked there by pas/lib/low_memory_win.c)
if [ "$(uname -s)" = Linux ]; then
for i in 1 2 3 4; do cp zero.dds m$i.dds; done
for v in 6000 9000 12000 14000 16000 20000 30000 46000 90000 200000; do
  for a in 'a -f -th 8 m1.dds' 'a -f -th 8 m1.dds m2.dds m3.dds m4.dds' 'x -f -th 8 zero.pta -o m.out'; do
    ( ulimit -c 0; ulimit -v $v; exec "$PTA" $a ) > out.txt 2> err.txt; got=$?
    # 127: the loader could not even start the program
    { [ $got = 0 ] || [ $got = 127 ] || { [ $got = 1 ] && grep -q '^pta: ' err.txt; }; }
    ok $? "ulimit -v $v: $a (exit $got: $(head -c 200 err.txt))"
  done
done
else
  echo "cli: little-memory checks skipped (they need Linux's ulimit -v)"
fi

run 0 'bench' bench zero.dds zero.pta -r 1
run 0 'selftest' selftest
# .pta files a release wrote (compat/VERSION/NAME.pta beside its original,
# NAME.EXT) are read by every later one (doc/STABILITY.md). Never remade.
n=0
for p in "$COMPAT"/*/*.pta; do
  for o in "${p%.pta}".*; do [ "$o" = "$p" ] || break; done
  rm -f compat.out
  run 0 "compat: x ${p#"$COMPAT"/}" x -o compat.out "$p"
  cmp -s compat.out "$o"; ok $? "compat: ${p#"$COMPAT"/} gives its original"
  n=$((n+1))
done
[ $n -ge 7 ]; ok $? "compat: the files are there ($n)"

PTA_TEST_CRASH=range "$PTA" a -f zero.dds > out.txt 2> err.txt; [ $? = 3 ]; ok $? 'a bug exits 3'
[ -z "$(ls -A | grep pta-tmp)" ]; ok $? 'no temporaries left'

echo "cli: $checks checks, $fails failures"
[ $fails = 0 ]
