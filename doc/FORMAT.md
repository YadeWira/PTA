# The `.pta` container, format 1

Little endian. Not frozen before 0.9.0; what 0.1.0 writes is read by every
later release ([STABILITY.md](STABILITY.md)).

| offset | size | field |
|---|---|---|
| 0 | 4 | magic `P T A $1A` |
| 4 | 1 | format = 1 |
| 5 | 1 | flags: bit 0 = stored (the payload is the original) |
| 6 | 1 | source: 0 raw blocks, 1 DDS, 2 KTX 1, 3 KTX 2, 4 PKM |
| 7 | 1 | length n of the original's extension, 0 to 15 (letters, digits, `_`, `-`) |
| 8 | 8 | original size |
| 16 | 16 | BLAKE3-128 of the original |
| 32 | n | extension |

Stored: the original follows. Otherwise:

1. `u32` textures (1 to 65536), `u32` segments, `u32` wrapper length.
2. Texture table, 16 bytes each: `u8` format (1 to 7 = BC1 to BC7, 8 =
   BC6H signed; 6 is BC6H unsigned; 16 ETC1, 17 ETC2 RGB, 18 ETC2 RGBA1,
   19 ETC2 RGBA, 20 EAC R11, 21 R11 signed, 22 RG11, 23 RG11 signed), `u8` codec (0 stored, 1 `pta1` for BC7, 2
   `bcx1` for BC1 to BC5, 3 `bch1` for BC6H, 4 `etx1` for ETC and EAC), `u8` mips, `u8` coding level (0; anything
   else means "written by a newer PTA"), `u32` width,
   `u32` height, `u32` coded length.
3. Segment table: `u8` kind, then for 0: `u32` length (the next wrapper
   bytes); 1: `u32` texture, `u8` level; 2: `u32` texture (all its levels,
   largest first). With no segments, all textures in table order and no
   wrapper.
4. The wrapper bytes: headers, metadata, padding and trailing bytes of the
   original, as they are.
5. The coded textures, in table order. The file ends there. A coded texture
   of one segment is its stream; one of n segments ([CODEC.md](CODEC.md),
   Segments) is n `u32` stream lengths, which with the 4n bytes of the table
   add up to the coded length, and then the streams in segment order.

A texture is one 2D surface with its mip chain (an array layer or cube face
is one). The original is rebuilt by following the segments.

A reader checks, before allocating or decoding: the original at most 2047 MiB and
the caller's limit; at most 65,536 textures and 2,000,000 segments; valid
geometry; a coded length not above the texture's bytes (equal for codec 0);
every level of every texture placed exactly once; wrapper lengths and textures
adding up to the original size; no bytes left over; a declared size at most
65,536 times the `.pta`'s. An unknown format, flag, source, codec, block
format or segment kind means "written by a newer PTA"; anything else that
fails is damage.

The codec streams are described in `doc/CODEC.md`.
