# PTA

**packTexture Algorithm**: lossless recompression of **GPU block-compressed
texture** files (BC1 to BC7, ETC1, ETC2 and EAC), in FreePascal, with a little x86-64 assembly; no
libraries.

| Component | Status |
|---|---|
| CI | [![CI](https://github.com/YadeWira/PTA/actions/workflows/ci.yml/badge.svg)](https://github.com/YadeWira/PTA/actions/workflows/ci.yml) (Linux x64, x86 and ARM64, macOS ARM64, Windows x64 and x86) |
| Latest release | none yet (in development) |

    pta a tex.dds     # -> tex.pta, 54% to 84% smaller on the sets below
    pta x tex.pta     # -> tex.dds, the same file byte for byte

The original comes back byte for byte, or nothing is written: compressing
decompresses and compares before writing, extracting checks the size and the
BLAKE3-128.

The formats may change until they freeze ([doc/STABILITY.md](doc/STABILITY.md)).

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

- DDS with BC1 to BC7 blocks, BC6H unsigned and signed: 2D, arrays, cube
  maps, mip chains; named by a DX10 header or, for BC1 to BC5, by the old
  `DXT1`..`DXT5`, `ATI1`, `ATI2`, `BC4U`, `BC5U` and signed fourCC.
- KTX 1 and KTX 2 (no supercompression) with the same blocks and shapes.
- KTX 1, KTX 2 and PKM with ETC1, ETC2 (RGB, RGBA1, RGBA) or EAC (R11 and
  RG11, unsigned and signed) blocks.
- Headerless block data, when its geometry is given (`--raw`, `--index`,
  `--format`).

Anything else (ASTC, PVRTC, ...) is stored as it is, and `pta a` says why.

## Install

There is no release yet: build from source (below). CI builds and tests Linux x64,
x86 and ARM64, macOS ARM64 and Windows x64 and x86, and checks that they
write the same bytes. On 32 bits a large file may not fit in the address
space (pta says it is out of memory).

    pta a *.dds --output-dir=packed
    pta a --raw=1024x1024,11 texture.bc7
    pta x packed/*.pta --output-dir=back

All commands and switches: [doc/CLI.md](doc/CLI.md).

## Against other compressors

Each compressor's whole output against its input, one file at a time, PTA
0.0.1 (development), December 2026.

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
| CC0, BC1 | 10,573,248 | **3,298,568** | 3,885,886 | 4,424,044 |
| CC0, BC2 | 18,525,056 | **3,857,577** | 4,984,089 | 5,765,116 |
| CC0, BC3 | 22,282,464 | **3,531,718** | 4,458,225 | 5,126,668 |
| CC0, BC4 | 11,359,680 | **3,306,930** | 4,129,783 | 4,599,940 |
| CC0, BC5 | 19,573,632 | **7,681,204** | 9,862,063 | 9,368,348 |
| game B, BC1, 146 textures | 24,253,368 | **11,073,427** | 14,227,149 | 16,059,672 |
| game B, BC2, 85 textures | 24,897,344 | **4,150,983** | 4,854,506 | 5,255,304 |
| game B, BC3, 121 textures | 24,011,776 | **6,693,949** | 9,458,340 | 10,894,184 |

PTA's output was 14% to 29% smaller than zpaq -m5's on these. The BC1 to BC5
model was tuned on another split of the game textures and on textures made
here; it was not tuned on the sets above. Its speed has not been measured.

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

PTA is slow: on the first set, about 0.53 MB (10^6 bytes) per CPU second to
extract and 0.27 to compress (which decodes again to verify). With `-th 4` it
took 43 s to compress and 22 s to extract (Xeon E5-2697A v4, AVX2, shared,
load 11 to 14). Threads share the textures and, in large ones, their stripes:
one 2048x2048 BC7 texture took 8.7 s and 4.3 s with 4 threads, 34 s and 17 s with
one. A CPU without AVX2 is slower. The speed of the others was not compared.

## Safe by design

| What | PTA |
|---|---|
| Result checked before it is written | yes, decoded and compared (unless `--no-verify`) |
| Size and hash checked on extracting | yes, BLAKE3-128 of the original |
| Existing files | never replaced without `-f`; an input never |
| Writing | a temporary, flushed, then renamed |
| Damaged `.pta` files | 300 random mutants of a striped texture: each exit 0 or 1 |
| Out of memory | exit 1 with a message; `PTA_E_MEMORY` in the library |

It does not repair damaged files, and it does not authenticate them. Disk
full and power loss were not tested.

## Against archivers

Not measured yet.

## In 7-Zip and zpaq-std

No plugins yet. For programs there is a C library, `pta.so` / `pta.dll`
([doc/LIBRARY.md](doc/LIBRARY.md)).

## Reporting a bug

`pta report FILE -o report.txt` writes the versions, the system and the
file's size, hash and texture geometry, with a link to open an issue. It holds
no texture data, file names or metadata.

## More

[doc/CODEC.md](doc/CODEC.md) (the model), [doc/FORMAT.md](doc/FORMAT.md) (the
`.pta` container), [doc/STABILITY.md](doc/STABILITY.md).

## Building

FreePascal 3.2.2 (a C compiler only for the library's test):

    ./build.sh                       # build/pta and build/tests
    build/tests/test_model && build/tests/test_format && build/tests/test_wrap
    build/tests/test_blake3 pas/tests/kat.txt
    PTA=build/pta pas/tests/cli.sh
    sh pas/lib/build.sh build/lib    # pta.so
    FPC="fpc -Twin64 -Px86_64" sh pas/lib/build.sh build/win64    # pta.dll, from Linux

## License

MIT; see [LICENSE](LICENSE) and [NOTICE](NOTICE).
