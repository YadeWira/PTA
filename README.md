# PTA

**packTexture Algorithm**: lossless recompression of **GPU block-compressed
texture** files (BC1 to BC7, ETC1, ETC2 and EAC), in FreePascal, with a little
x86-64 assembly; no libraries. A new codec and format of its own.

| Component | Status |
|---|---|
| CI | [![CI][ciBadge]][ciLink] |
| Latest release | [![Release][relBadge]][relLink] |

```sh
pta a tex.dds     # -> tex.pta, 49% to 84% smaller on the sets below
pta x tex.pta     # -> tex.dds, the same file byte for byte
```

The original comes back **byte for byte**, and nothing is written under an
output's name unless it verified: compressing decompresses the result and
compares it with the input before writing, and extracting checks the size and
the BLAKE3-128 stored in the `.pta`.

The formats are not frozen yet, but every release reads what 0.1.0 and later
releases write ([doc/STABILITY.md](doc/STABILITY.md)).

PTA belongs to a family of recompressors that share that rule: the original
comes back byte for byte, and nothing is written unless it verified.

| Sibling | Formats | Successor of |
|---|---|---|
| [PJA](https://github.com/YadeWira/PJA) | JPEG, JPEG-LS and JPEG 2000 | [packJPG](https://github.com/YadeWira/packJPG) |
| [PMPA](https://github.com/YadeWira/PMPA) | MPEG audio (MP1, MP2, MP3) | [packMP3](https://github.com/YadeWira/packMP3), [packMP2](https://github.com/YadeWira/packMP2) |
| [PRA](https://github.com/YadeWira/PRA) | raster images (PNM, BMP, TIFF, PSD, HDR, ...) | [packPNM](https://github.com/packjpg/packPNM) |
| [PPA](https://github.com/YadeWira/PPA) | the PNG family (PNG, APNG, MNG, JNG) | [packPNG](https://github.com/YadeWira/packPNG) |
| [PAIA](https://github.com/YadeWira/PAIA) | animated images (GIF, WebP, FLI/FLC, ANI, ...) | (new) |
| [POA](https://github.com/YadeWira/POA) | Ogg (Vorbis, Opus, FLAC, Speex, Theora) | (new) |
| [PDA](https://github.com/YadeWira/PDA) | documents (PDF, Office, OpenDocument, EPUB, CHM, ...) | (new) |
| [PZA](https://github.com/YadeWira/PZA) | deflate streams: zip, gzip, zlib | packZIP |
| [PEA](https://github.com/YadeWira/PEA) | executables (PE, ELF, Mach-O), UPX-packed or not | (new) |
| **PTA** | GPU block-compressed textures (BC1 to BC7, ETC1, ETC2, EAC) | (new) |
| [PM4A](https://github.com/YadeWira/PM4A) | M4A/MP4 audio (ALAC; AAC planned) | (new) |

| Cousin | What it does | Why a cousin |
|---|---|---|
| [PLZO](https://github.com/YadeWira/plzo) | LZO: a compressor (LZO1X) and a recompressor of LZO streams (lzop, kernels and initramfs, squashfs, ...) | a clean-room LZO, byte for byte with LZO 2.10; not a pack* successor |

## What it handles

- **BC1 to BC7** (BC6H unsigned and signed) in DDS: 2D, arrays, cube maps,
  mip chains; named by a DX10 header or, for BC1 to BC5, by the old
  `DXT1`..`DXT5`, `ATI1`, `ATI2`, `BC4U`, `BC5U` and signed fourCC.
- **The same in KTX 1 and KTX 2** (no supercompression).
- **ETC1, ETC2** (RGB, RGBA1, RGBA) **and EAC** (R11 and RG11, unsigned and
  signed) in KTX 1, KTX 2 and PKM.
- **Headerless block data**, when its geometry is given (`--raw`, `--index`,
  `--format`).

Anything else (ASTC, PVRTC, ...) goes through as it is, and `pta a` says why
([details](doc/CLI.md#inputs)).

## Install

Download the command for your platform from the [latest release][relLink]:
Linux (x86-64, x86, arm64; glibc 2.34 or later), macOS (Apple silicon, not
signed) or Windows (x64, x86). CI builds and tests each of the six and checks
that they write the same bytes. On 32 bits a file of several hundred MiB may
not fit in the address space (pta says it is out of memory).

```sh
pta a *.dds --output-dir=packed          # compress many
pta x packed/*.pta --output-dir=back     # and back
pta a --raw=1024x1024,11 texture.bc7     # headerless blocks
```

The command's manual is [doc/CLI.md](doc/CLI.md).

## Against other compressors

Each compressor's whole output against its input, one file at a time. PTA's
sizes are 0.1.0's, measured again in January 2027; the other compressors' are
from December 2026.

| Set (BC7) | Input | PTA | zpaq -m5 | xz -9e | 7-Zip -mx9 | zstd -19 |
|---|---|---|---|---|---|---|
| game A, 12 textures, headerless | 44,040,512 | **8,893,737** | 13,155,511 | 14,915,808 | 14,921,305 | 16,193,311 |
| game A, 33 other textures, headerless | 44,037,984 | **7,253,509** | 11,560,712 | 13,272,172 | 13,280,026 | 14,830,542 |
| 12 CC0 DDS files | 20,973,520 | **8,256,873** | 10,575,137 | 11,506,104 | 11,511,546 | 12,015,451 |

PTA's output was 22% to 37% smaller than zpaq -m5's. The model was tuned on
the first set; the other two were not used for tuning.

BC1 to BC5 (headerless, each set as one file; zpaq 7.15; the CC0 sets are 12
DDS textures of each format, game B is another game's DXT textures, which are
not published):

| Set | Input | PTA | zpaq -m5 | xz -9e |
|---|---|---|---|---|
| CC0, BC1 | 10,573,248 | **3,281,478** | 3,885,886 | 4,424,044 |
| CC0, BC2 | 18,525,056 | **3,850,598** | 4,984,089 | 5,765,116 |
| CC0, BC3 | 22,282,464 | **3,513,212** | 4,458,225 | 5,126,668 |
| CC0, BC4 | 11,359,680 | **3,243,965** | 4,129,783 | 4,599,940 |
| CC0, BC5 | 19,573,632 | **7,653,809** | 9,862,063 | 9,368,348 |
| game B, BC1, 146 textures | 24,253,368 | **11,073,427** | 14,227,149 | 16,059,672 |
| game B, BC2, 85 textures | 24,897,344 | **4,150,983** | 4,854,506 | 5,255,304 |
| game B, BC3, 121 textures | 24,011,776 | **6,693,949** | 9,458,340 | 10,894,184 |

PTA's output was 14% to 29% smaller than zpaq -m5's on these. The BC1 to BC5
model was tuned on another split of the game textures and on textures made
here; it was not tuned on the sets above.

BC6H (unsigned, six CC0 HDRI DDS textures of one encoder that were not used
for tuning): input 3,496,216, PTA **2,140,872**, zpaq -m5 2,999,136, xz -9e
3,104,904, zstd -19 3,230,995 (the others' figures are over the blocks alone,
file by file). No BC6H textures of games or of other encoders were measured;
signed BC6H only on images encoded here. One 2048x1024 BC6H texture with mips
(2.8 MB) took 21 s to compress and 11 s to extract on one thread, 12 s and 6 s
with `-th 4` (load 2 to 4).

ETC1, ETC2 and EAC (headerless, all eight formats, encoded here from CC0
images with etc2comp, etcpack and etcpak at 1024x1024 with mips; each file by
itself, the others' figures over the blocks alone):

| Set | Input | PTA | zpaq -m5 | xz -9e | zstd -19 |
|---|---|---|---|---|---|
| 45 textures, used for tuning | 41,244,776 | **20,816,294** | 28,994,097 | 31,020,292 | 32,355,943 |
| 30 textures, not used for tuning | 28,661,624 | **14,700,739** | 21,434,918 | 23,439,920 | 24,632,286 |

On CC0 textures of other encoders (Compressonator, etc2comp, Basis Universal;
48 files, sharing images with the sets above) PTA's output was about 19%
smaller than zpaq -m5's. No textures of games were measured. One file of
repetitive data came out 19% larger than with zpaq -m5. A 699,064-byte ETC2
RGB texture with mips took 8.8 s to compress and 4.4 s to extract on one
thread (load 18 on 64 threads).

### Speed

PTA is slow. The 12 CC0 BC7 DDS files above (21 MB), one at a time on one
thread, whole-set wall times (Xeon E5-2697A v4, AVX2, shared, load 18 to 26):

| | PTA | zpaq -m5 | xz -9e | 7-Zip -mx9 | zstd -19 |
|---|---|---|---|---|---|
| compress | 111 s | 105 s | 7.6 s | 5.3 s | **4.5 s** |
| extract | 57 s | 106 s | 0.65 s | 0.72 s | **0.13 s** |

PTA's compress time includes decoding again to verify. It takes about zpaq
-m5's time to compress and half of it to extract; the others are many times
faster. Per CPU second on the first set (44 MB) it extracted 0.52 MB
(10^6 bytes) and compressed 0.26; with `-th 4` that took 45 s and 22 s (load
20 to 26). One 2048x2048 BC7 texture with mips took 20 s and 10 s on one
thread, 4.9 s and 2.5 s on four (load 23). A CPU without AVX2 is slower.

## Safe by design

| | PTA | xz 5.8.3 | zstd 1.5.7 | 7-Zip 25.01 | zpaq 7.15 |
|---|---|---|---|---|---|
| 300 single-bit flips in the compressed file: success reported without the file back | **0** | 0 | 0 | 0 | 1 |
| stored check of the original | BLAKE3-128 | CRC64 | 32 bits of XXH64 | CRC32 | SHA-1 |
| output decoded and compared before it is written, by default | **yes** | no | no | no | no |
| disk full: a truncated file left under the output's name | **no** | no | yes | yes | yes (and exit 0) |
| forced overwrite of a symbolic link: writes into its target | **no** | no | no | no | yes |

One 512x512 BC7 texture with mips, compressed by each; the disk-full and link
tests used a 200 KB file that does not compress. Without `-f`, `pta` refuses
any existing name, a link included, and it never writes over an input. Each
output goes to a temporary in the same folder, is flushed to the disk and only
then takes its name; Ctrl-C deletes the temporary. Out of memory is a message
and exit 1 (`PTA_E_MEMORY` in the library). It does not repair damaged files,
and it does not authenticate them. Power loss was not tested.

## Against archivers

The same 12 DDS files as one archive, 8 threads, everything extracted and
compared (load 17 to 27). Size, then the time to write / extract:

| | PTA | zpaq -m5 | tar + xz -9e | 7-Zip -mx9 | tar + zstd -19 |
|---|---|---|---|---|---|
| size | **39.37%** | 48.22% | 54.74% | 54.84% | 57.29% |
| time | 26 / 14 s | 125 / 130 s | 8.3 / 0.6 s | 2.6 / 0.5 s | 5.6 / **0.1 s** |

PTA (one `.pta` per file, no archive around them) is the smallest on this set;
7-Zip, xz and zstd are several times faster to write and far faster to
extract.

## In 7-Zip and zpaq-std

**There is no 7-Zip or zpaq-std plugin in this release.** For programs there
is a C library, `pta.so` / `pta.dll` / `pta.dylib`, in the release's `lib`
archives ([doc/LIBRARY.md](doc/LIBRARY.md)).

## Reporting a bug

```sh
pta report tex.dds -o report.txt   # what happened, on which machine
```

It writes a plain-text report (PTA's build, the system, the command line, and
the file's size, hash and texture geometry, but no texture data, file names or
metadata) and prints a link that opens a [new issue][issues] with it filled
in. `--with-file` puts a copy of the file beside it, to attach if you choose
to ([doc/CLI.md](doc/CLI.md#report)).

## More

The codecs are in [doc/CODEC.md](doc/CODEC.md), the file format in
[doc/FORMAT.md](doc/FORMAT.md), the library in
[doc/LIBRARY.md](doc/LIBRARY.md), what does not change in
[doc/STABILITY.md](doc/STABILITY.md).

## Building

FreePascal 3.2.4 (the releases' compiler on Linux and Windows;
`scripts/fpc.sh` installs it on Linux, and 3.2.2 also builds PTA), and a C
compiler only for the library's test:

```sh
./build.sh                  # build/pta and build/tests
sh .github/test.sh          # every test, as CI runs them
sh pas/lib/build.sh build/lib    # the library
```

## License

MIT; see [LICENSE](LICENSE) and [NOTICE](NOTICE).

[ciBadge]: https://github.com/YadeWira/PTA/actions/workflows/ci.yml/badge.svg "Continuous Integration"
[ciLink]: https://github.com/YadeWira/PTA/actions/workflows/ci.yml
[relBadge]: https://img.shields.io/github/v/release/YadeWira/PTA "Latest release"
[relLink]: https://github.com/YadeWira/PTA/releases/latest
[issues]: https://github.com/YadeWira/PTA/issues
