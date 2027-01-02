# The codecs

`pta1` codes BC7; [`bcx1`](#bcx1-bc1-to-bc5) codes BC1 to BC5;
[`bch1`](#bch1-bc6h) codes BC6H; [`etx1`](#etx1-etc1-etc2-and-eac) codes ETC1,
ETC2 and EAC.

## pta1: BC7

`pas/ptamodel.pas` (with `pas/ptamtab.inc`) is the normative text; this file
explains it. Coder and decoder are one code path. Integers only, no library
calls, no 64-bit division. Nothing in the stream depends on the build, the
CPU, the code path or the number of threads. What 0.1.0
publishes is read by every later release: a different model is a new codec
([STABILITY.md](STABILITY.md)).

The structure follows a prototype by a team member ("b7": context mixing over
the pixels decoded so far and the previous mip level), redone in integers and
reduced. The model was first written in C; the Pascal unit writes the same
bytes on the synthetic vectors (`pas/tests/vectors`, checked by
`pas/tests/test_model.pas`). Those are single segments; the bytes of a split
texture are pinned by a hash in `test_model`, from the Pascal coder.

## Segments

A texture is coded as one or more segments, each a stream with a model of its
own. With `bw x bh` blocks in level 0, a stripe is `H` block rows of it, `H`
the smallest power of two from 8 up with `H * bw >= 65536` for pta1 and bch1,
`H * bw >= 262144` for bcx1 and etx1. If `bh <= H` the
texture is one segment. Otherwise there are `ceil(bh / H)` stripes; stripe `k`
holds, of each level `l <= min(log2 H, mips - 1)`, block rows `k * (H >> l)`
up to `(k + 1) * (H >> l)` (as far as the level goes), largest level first.
The remaining levels, if any, make one more segment. Within a segment nothing
above its first row of a level is used (no top block, no pixels above).
Stripes are independent; the last segment reads the parent level they wrote.
2048x2048: pta1 4 stripes and the tail, bcx1 one segment; 4096x4096: bcx1 4 stripes and
the tail; 1024x1024 and smaller: one segment. bch1 is cut as pta1, etx1 as bcx1.

## Interface

    PtamSegments, PtamStripes      how many segments, how many independent (PtamxSegments,
                                   PtamxStripes: BC1 to BC5; Ptamh...: BC6H;
                                   Ptame...: ETC and EAC)
    PtamSegBytes, PtamSegWorkspace a segment's block bytes and workspace
    PtamEncodeSeg(..., kern)       PTAM_OK | PTAM_NOT_SMALLER (more than cap) | PTAM_INTERNAL
    PtamDecodeSeg(..., kern)       PTAM_OK | PTAM_DATA

`kern` is `PTAM_PLAIN`, `PTAM_SSE2` or `PTAM_AVX2` (Code paths).

The caller (`ptablock`) validates the geometry (dimensions 1 to 65536, mips
from 1 to the 1x1 level). A stream has no header and no checksum. Reading
past its end gives zeros. Damaged input ends after the fixed number of
blocks; only an impossible mode value (9 to 15) is reported, the container's
hash catches the rest.

## Coder

32-bit carryless binary arithmetic coder (`x1`,`x2`), probability of a 1 in 16 bits:
`mid = x1 + ((x2-x1) * p >> 16)`; 1 takes `[x1,mid]`. Bytes leave while `x1` and `x2` share the top byte.
The encoder ends with the 4 bytes of `x1`. Probability is clamped to 24..65512.

## Modelled bit (`CodeBit`)

- 12 hashed contexts. Each selects a *bucket* in its own region of `2^tlog` 32-bit slots
  (`tlog = clamp(ceil(log2(blocks of the segment)) + 3, 12, 20)`); the tree node picks the slot inside it. No check bytes.
- Slot: high 16 bits `p XOR 0x8000` (so zeroed memory is 1/2), low 16 bits use count `n` (limit 60).
  Update `p += (target - p) * T_RATE[n] >> 16`, `T_RATE[n] = 65536/(n+0.6)`, clamp 16..65519.
- Mixer input of a context: `stretch(p) * conf(n) >> 8` (logit in Q8; `conf = n/(n+1.5)`, 1 from n=30).
- Then 11 direct inputs `nu[]` (logits from the pixel/endpoint predictors), and a bias 77. 24 inputs.
- 3 mixers, each with its weight set chosen by its own selector `s0,s1,s2` (4096 sets each, weights init 7864).
  Output `sum((w>>6) * x) >> 10`, clamped to +-3071.
  Weight update `e = clamp(((bit<<16) - q) * lr + 2048 >> 12, +-32767)`, `w += (x*e + 2048) >> 12`,
  clamp +-524287; `lr = 256 + 1536*64 / ((uses>>2) + 64)`.
- Final mixer over the 3 outputs (256 sets by `sf`, init 1/3 in Q16); `fw += (d*err + 65536) >> 17`,
  `err = (bit<<16) - p`, clamp +-131072. No APM stage (measured: it did not help).

## Code paths

All three write the same bytes. `plain` is Pascal only. `sse2` (x86-64) has
assembly kernels for the mixer's dot product and update, the gathering and
update of the twelve counters, the palette distances, their square roots, the
probability sums and the two computations of direct inputs. `avx2` (the
default on a CPU that has it, found at run time) adds AVX2 kernels for one
modelled bit (counters, mixers), the bucket hashes and the pixel predictors.
`--cpu=` picks one; a build with `-dPTA_NOAVX2` has no `avx2`. Predictors
whose pixel values agree share one set of distances; this changes no result.
The buckets of a field are prefetched.

## Order

Texture = level 0, 1, 2, ...; level = blocks in row order. Per block:

1. `same as left?` (if there is a left block); if not, `same as top?` (if there is a top block that differs
   from the left one). A hit copies block and pixels; nothing else is coded.
2. mode, 4 bits (8 = reserved block: its 16 bytes follow as 8-bit fields and end the block).
3. partition, rotation, index selector (when the mode has them).
4. Endpoints: for subset, endpoint 0/1, stored channel 0..3: the value MSB first.
5. p-bits.
6. Indices: colour plane, then (modes 4, 5) the scalar plane; pixel 0..15; each index MSB first
   (anchors have one bit less).

`CodeField` codes the small fields: binary tree, bucket renewed every 4 levels, no direct inputs.
Contexts of every field are the `k[]` lists in `CodeLevel`, `CodeEndpoints`, `CodeIndices`. Their ORDER
matters: only the first 12 entries are used (`nk` shorter lists are padded with 0).

## Pixels and the mipmap

Decoded RGBA pixels are kept per level, block-padded (`bw*4 x bh*4`), real channel order (rotation applied).
From level 1 on, the mip prediction of a pixel is the rounded mean of 2x2 pixels of the previous (larger) level,
coordinates clamped to its padded size.

## Endpoints

Up to 11 predictions in Q4 (0..4080): border mean + previous channel's residual; near/far border value +
residual; near/far value; left and top block endpoint; the other endpoint; the principal axis of the mip
prediction inside the subset (`ProjectMip`, 4 integer power iterations) with and without residual; mip
min/max; subset 0's endpoint. Each has an adaptive spread `esc[mode][end][channel][j]` (Q8). For each tree bit
the logistic CDF around the prediction gives the probability of the upper half:
`nu = ln(d-b+10) - ln(b-a+10)` with `a,b,d` = CDF (Q20) at the low, middle and high limit of the node.

## Indices

9 pixel predictors: W, N, mean(W,N), clamped gradient, (3W+2N+NW+2NE)/8, linear extrapolation (2W-WW, 2N-NN),
mip, mip + neighbour error in the block, and an adaptive linear predictor (6 features, weights per
[mip present][channel][x&1,y&1], step normalised by a power of two of the feature energy).
For each: distance (sqrt, Q4) to every palette entry, then `exp(-(D - Dmin) / (0.75 * spread))` from
`T_EXP`, spread = `se[mode][class][j]` adapted to the true distance. The direct input of a tree bit is
`ln(mass of upper half) - ln(mass of lower half)`. `be[j]` (nearest entry per predictor) feeds the contexts.

## Changing the model

Do not reorder contexts, predictors or updates: any change is a different
codec and needs a new name. Range and overflow checks are off in
`ptamodel` alone (hashes and the arithmetic coder wrap); signed right shifts
are `SarLongint` / `SarInt64`, never `shr`. Constants that would be folded
and wrap (`Hsh(qm, 1)`) are passed through a variable. Test the binary built
with release flags.

## Memory

For each segment being coded: `48 * 2^tlog` bytes of counters, about 1.2 MB of
mixer and adaptive state, and O(width) of rows: two block rows of pixels of
the level and three of its parent, painted again from the parent's blocks.
Largest segment of a square texture with mips: 256: 4.4 MB, 512: 14 MB, 1024
and up: 52 to 53 MB.

## bcx1: BC1 to BC5

`pas/ptambcx.inc`, part of `ptamodel`, is the normative text. It was written
first as a C model; the Pascal code writes the same streams on the 65
synthetic vectors (`pas/tests/vectors/*.bin` and `*.bcx`). Coder, counters,
mixers, final mixer, direct inputs and kernels are pta1's. Segments are cut by
pta1's rule with stripes of 262144 blocks, of 8 or 16 bytes (Segments). The
dictionary below and all adaptive state belong to a segment's model; a stripe's
top edge is treated as the picture's edge.

Stripes cost some size, which is why bcx1's are large. With pta1's 65536 blocks
the 2048x2048 textures came out, against one segment a texture, +0.5% to +1.4%
larger on CC0 BC1 to BC3, +41% on two CC0 BC4 and +24% on one CC0 BC5 (small
outputs), +20% and +0.6% on generated BC5 and BC4 ones. A 2048x2048 texture is
now one segment, coded on one thread; what stripes cost on a 4096x4096 one was
not measured.

A block is one or two halves of 8 bytes, coded one after the other:

| format | half 1 | half 2 |
|---|---|---|
| BC1 | colour (with the three colour mode) | |
| BC2 | explicit alpha | colour (always four) |
| BC3 | scalar alpha | colour (always four) |
| BC4 | scalar (R) | |
| BC5 | scalar (R) | scalar (G) |

For a half:

1. `same as left?`, `same as top?`, `same as the candidate?` (the 8 bytes
   exactly). The candidate is the half that followed the last time after the
   left (else the top) neighbour: a dictionary of 2^14 entries per half and
   neighbour, not checked for collisions (the candidate is a real half anyway).
2. Unless explicit: the mode bit (`c0 <= c1` or `a0 <= a1`).
3. Unless explicit: the endpoints. Channels G, R, B; endpoint 0 whole, then 1;
   each value MSB first with up to 11 predictions, as pta1's. A scalar's order
   is known from the mode, and the bits that follow from it are not coded.
4. The 16 indices, coded as the rank in the palette (from endpoint 0 to
   endpoint 1), with the nine pixel predictors of pta1. BC1's three colour
   mode codes `transparent?` first.

Every bit of the half is coded or implied, so any 8 bytes come back: `c0 ==
c1`, the three colour order in BC2 and BC3, `a0 == a1`. SNORM blocks (BC4S,
BC5S) come back exactly too; the model reads them as unsigned (their ratio was
not measured).

Contexts, their order and the mixer selectors are in `BcxHalf`,
`BcxEndpoints` and `BcxIndices`. Counters per context: `2^tlog`, `tlog =
clamp(ceil(log2(halves of the segment)) + 3, 12, 20)`. A segment's model also
holds the dictionary (590 KB) and two block rows of pixels of the level and
three of its parent.

## bch1: BC6H

`pas/ptambch.inc`, part of `ptamodel`, is the normative text. It was written
first as a C model; the Pascal code writes the same streams on the 26
synthetic vectors (`pas/tests/vectors/*_bc6*.bin` and `*.bch`), which are
single segments. It has its own coder, counters and mixers; segments are cut
by pta1's rule (stripes of 65536 blocks). The format (`BC6H` or `BC6H
signed`) is the only thing outside the blocks that the model reads.

**Blocks.** All 14 modes are parsed into their header fields, partition and
indices and packed back; a block of one of the 4 reserved modes keeps its 128
bits (the 123 after the mode are coded one by one). `pack(unpack(x)) == x` for
any 16 bytes.

**Decoded values** are the block decoder's 16-bit half floats, a negative one
as minus its magnitude. A delta endpoint is added to the first one, cut to the
endpoint's bits and, in a signed texture, sign extended again, as Microsoft's
BC6H format document says ("the results of the delta calculation must be sign
extended as well"). Pillow 12.2.0 omits that step for signed textures. It only
changes predictions: the bits come back either way.

**Order**, per block: `same as left?`, `same as top?` (the 16 bytes; a hit
ends the block); mode (18 values); partition; endpoints (each endpoint in turn,
channels G, R, B); the 16 indices.

**Pixel guess.** Before a block is decoded its pixels are guessed: from level 1
on, the rounded mean of 2x2 pixels of the larger level; in level 0, the mean of
the pixel to the left of the row and the one above the column.

**Endpoints.** From the guessed pixels of each region a predicted pair is
made: G first, R and B corrected by G's error, the second endpoint from the
first. The stored field (absolute or delta) is coded as a residual from the
prediction, modulo its size: zero, sign, exponent (unary), mantissa. The
errors of the left, top and larger level's blocks are contexts.

**Indices.** A binary tree. Contexts: the palette entry nearest to each of six
predictors (MED, gradient, left, top, mean of left and top-right, the guess),
their positions along the palette's axis, the neighbouring indices and the
activity. Four direct inputs say how much closer the best entry of each half
of the node is to four of the predictors.

**Modelled bit.** 16 hashed contexts, each a slot of its own table of `2^tlog`
32-bit slots (`tlog = clamp(ceil(log2(blocks of the segment)) + 3, 12, 18)`):
p (16 bits, XOR 0x8000) and a use count (limit 60), update `p += (target - p)
* (655360 div (10 n + 13)) >> 16`; input `stretch(p) * conf(n) >> 8`, `conf =
(n * 512 div (2 n + 3)) / 256`. With 6 direct inputs and a bias, 23 inputs; 3
weight sets (weights in 16 bits of fraction, within +-2^20), a final mixer
over their outputs and one APM on the first context. `plain` and `sse2` do the
mixers in Pascal, `avx2` in assembly; the bytes are the same.

**Memory** of a segment: up to 16 MB of counters, about 5.2 MB of weights and
APM, and two block rows of pixels of the level and of the larger one: about
10 MB for a 256x256 texture, 23 MB from 512x512 up.

## etx1: ETC1, ETC2 and EAC

`pas/ptametc.inc`, part of `ptamodel`, is the normative text. It was written
first as a C model; the Pascal code writes the same streams on the 42 synthetic
vectors (`pas/tests/vectors/*_etc*` and `*_eac*`, `.bin` and `.etx`), which are
single segments. The coder, the modelled bit and its kernels are pta1's. A
block is one or two halves of 8 bytes: colour (ETC1, ETC2 RGB and RGBA1), EAC
alpha then colour (ETC2 RGBA), one or two EAC planes (R11, RG11). ETC1 and
ETC2 RGB are coded alike. Segments are cut by bcx1's rule (stripes of 262144
blocks).

**Blocks.** All five colour modes (individual, differential, T, H, planar) and
the EAC half are parsed into fields and packed back, so that
`pack(unpack(x)) == x` for any 8 bytes; the unused bits of T, H and planar are
kept as their difference from the value an encoder normally puts there.

**Pixels** are kept as RGBA (colour) and as 11-bit values (EAC planes; alpha is
scaled up, signed values offset by 1024). From level 1 on each pixel is guessed
as the mean of 2x2 pixels of the larger level; in level 0, from the row above
and the column to the left.

**Order**, per half block: up to five "the same as" flags (the left half, the
one above, one at a running distance or after the last two halves, the one
last seen between this left and this top one, the one that last followed one of
them); a hit ends the half. Otherwise, colour: the opaque bit (RGBA1), mode,
flip, base colours (G, R, B, each predicted from the guessed mean of its
subblock, R and B corrected by G's error) and tables; T and H: two colours from
two clusters of the guessed pixels; planar: a plane fitted to them; the unused
bits. EAC: multiplier, table, base. Then the 16 indices, as ranks along the
palette (by luminance, or by modifier), with 9 pixel predictors as in bcx1 and
the sum of the ranks of the subblock so far.

**Memory** of a segment: `48 * 2^tlog` bytes of counters, `tlog` by the
segment's half blocks up to 20 (capping it at 18 cost 0.3% on a sample, at 19
0.1%), about 3.7 MB of mixer, predictor and repetition state, and two block
rows of pixels of the level and four of the larger one: about 7 MB (10 MB with
two halves) for a 256x256 texture, 54 MB from 1024x1024 up.

## Files

`pas/ptametc.inc`; `tools/mkvectors_etc.py`; `pas/ptambch.inc`; `tools/mkvectors_bch.py`; `pas/ptamodel.pas`; `pas/ptambcx.inc`; `tools/mkvectors_bcx.py`; `pas/ptamtab.inc`, written by `tools/gentab.py`;
`pas/ptablock.pas` (what the container sees); `pas/tests/test_model.pas`;
`pas/tests/vectors/` (input `.bc7`, expected `.pta1`, name
`kind_WxH_mips`), synthetic, made by `tools/mkvectors.py`.
