# What does not change

**A `.pta` written by 0.1.0, or by any later release, is read by every
release after it**, byte for byte: by the command and by the library.

Nothing is *frozen* yet: as in the whole family, the formats freeze in a
0.9.x release, once they are mature, and 1.0.0 comes with a 7-Zip method ID
of PTA's own. Until then a release may write something else, but only as a
new thing beside the old one, and the old one stays readable. The formats of
builds before 0.1.0 (0.0.1, never released) are not promised.

The other direction is not promised: a `.pta` written by a later release may
not open in an earlier one, which says "written by a newer PTA"
(`PTA_E_VERSION` in the library; damage that lands on a version field gives
the same answer) instead of reading it as something else.

## What 0.1.0 publishes

**The `.pta` container** ([FORMAT.md](FORMAT.md)): the magic, format 1, and
the meaning of every field and value it writes: the stored flag, the sources
0 to 4, the segment kinds 0 to 2, coding level 0.

**The codecs.** A codec is its byte in the texture table and its name, and
each name is fixed from the release that publishes it:

| byte | name | for |
|---|---|---|
| 0 | (stored) | the blocks as they are |
| 1 | `pta1` | BC7 |
| 2 | `bcx1` | BC1 to BC5 |
| 3 | `bch1` | BC6H, unsigned and signed |
| 4 | `etx1` | ETC1, ETC2, EAC |

Fixed with a codec: its stream, how a large texture is cut into segments, and
the model's contexts, counters, mixer and constants, bit for bit
([CODEC.md](CODEC.md)). A different model, even a slightly better one, is a
new codec with a new name and byte (`pta2`, ...); the decoder of the old one
stays. For the same original a later release may therefore write another
`.pta`.

**The block format numbers** of the container and of the library
(`PTA_BC1` ... `PTA_BC6HS` = 1 to 8, `PTA_ETC1` ... `PTA_EAC_RG11S` = 16 to
23) keep their meaning, and are the same in both. A new format gets a new
number.

**The library** (`pas/lib/pta.h`, [LIBRARY.md](LIBRARY.md)): the functions,
`pta_texture`, the error codes and coding level 0 keep their meaning. New
functions, formats, levels and error codes may come: a caller treats a code
it does not know as an error. This is not a promise about the shared
library's binary version or file name, which have none yet.

The `.pta` files in `pas/tests/compat/0.1.0/` are extracted by every build's
tests and are never made again.

## What may change at any time

Speed, memory use, the command's messages and `--json` fields, the encoder's
choices within what is published (what it stores as it is), and the files PTA
takes (more, never fewer).

The bytes a release writes do not depend on the number of threads, the
compiler, its options or the platform.
