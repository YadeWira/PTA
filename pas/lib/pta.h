/* libpta: PTA as a library, for archivers and other programs.

   PTA recompresses GPU block-compressed textures losslessly: the blocks
   come back byte for byte. It takes BC1 to BC7 (BC6H unsigned and signed),
   ETC1, ETC2 and EAC. The C
   interface is shaped as the rest of the family's (libpoa, libpza).

   Input of the compress functions is raw block data, without any file
   header: for each mip level, largest first, ceil(w/4) * ceil(h/4) blocks
   of 8 bytes (BC1, BC4, ETC1, ETC2 RGB and RGBA1, EAC R11) or 16 (the others) in row order, with w = max(1, width >> level) and
   h = max(1, height >> level). pta_compress_many() takes several textures
   one after another in the same buffer. An array layer or a cube face is a
   texture of its own.

   Every buffer the library returns is freed with pta_free(), never with
   free(). On an error nothing is returned: *out is NULL and the size 0.

   Errors, never exits: no function ends the host process, installs a
   signal handler or prints. Running out of memory is PTA_E_MEMORY.

   Threads: every function may be called from several threads at once.
   `threads` (values below 1 count as 1, above 64 as 64) is the most the
   call uses, the caller's included; the work is shared by texture and, in
   large textures, by segment (independent stripes of level 0: about 65536
   blocks in BC6H and BC7, so a 2048x2048 texture has four; about 262144
   in BC1 to BC5, ETC and EAC, where that one is not cut). The bytes written do not depend
   on it. A
   thread the system refuses leaves its work to the others.

   Memory: besides the input and the output, each busy thread holds one
   model, about 50 MB for a large BC1 to BC5, BC7, ETC or EAC texture (about
   23 MB for BC6H), less for a small one; the calls
   also hold up to three copies of the data. pta_memory() says what a call
   may take. With little memory a call uses fewer threads.

   PTA's formats are not frozen before 0.9.0: what a published release
   wrote is read by every later one; what a later release wrote may not
   open in an earlier one, which says so with PTA_E_VERSION. */
#ifndef PTA_H
#define PTA_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32) && !defined(_WIN64)
#define PTA_CALL __cdecl
#else
#define PTA_CALL
#endif

enum {
  PTA_OK = 0,
  PTA_E_NOT_TAKEN = 1,  /* compress: a format PTA does not take, or the .pta
                           would not be smaller, or more than 2047 MiB of
                           data or 65536 textures: store the data as it is */
  PTA_E_DATA = 2,       /* the input is damaged or not PTA's */
  PTA_E_MEMORY = 3,     /* out of memory, or over a size limit */
  PTA_E_READ = 4,       /* reserved (a stream filter's read callback) */
  PTA_E_WRITE = 5,      /* reserved (a stream filter's write callback) */
  PTA_E_ARG = 6,        /* a null pointer, a count of 0, a width or height of
                           0 or over 65536, a mip count of 0 or past the 1x1
                           level, or a data size that is not what the
                           geometry gives */
  PTA_E_VERSION = 7,    /* written by a newer PTA; also damage that lands on
                           a version byte, which cannot be told apart */
  PTA_E_INTERNAL = 8    /* a bug in PTA (or a result that did not verify):
                           nothing is returned; please report it */
};

/* Error codes may be added; a caller treats one it does not know as an
   error. */

/* Block formats. sRGB and UNORM variants are the same here, and so are the
   UNORM and SNORM ones of BC4 and BC5. BC6H's signed and unsigned blocks
   mean different values, so the model is told which: two numbers. The wrong
   one still gives back the same bytes, usually from a larger .pta. The same
   goes for EAC's signed and unsigned ones. ETC and EAC start at 16. */
enum {
  PTA_BC1 = 1,          /* DXT1; 8-byte blocks */
  PTA_BC2 = 2,          /* DXT3 */
  PTA_BC3 = 3,          /* DXT5 */
  PTA_BC4 = 4,          /* RGTC1, ATI1; 8-byte blocks; UNORM and SNORM */
  PTA_BC5 = 5,          /* RGTC2, ATI2; UNORM and SNORM */
  PTA_BC6H = 6,         /* unsigned half floats (BC6H_UF16) */
  PTA_BC7 = 7,
  PTA_BC6HS = 8,        /* signed half floats (BC6H_SF16) */
  PTA_ETC1 = 16,        /* ETC1 RGB8; 8-byte blocks */
  PTA_ETC2_RGB = 17,    /* ETC2 RGB8; 8-byte blocks */
  PTA_ETC2_RGBA1 = 18,  /* ETC2 RGB8 with punch-through alpha; 8-byte blocks */
  PTA_ETC2_RGBA = 19,   /* ETC2 RGBA8 (EAC alpha, then colour) */
  PTA_EAC_R11 = 20,     /* 8-byte blocks */
  PTA_EAC_R11S = 21,    /* signed; 8-byte blocks */
  PTA_EAC_RG11 = 22,
  PTA_EAC_RG11S = 23
};

typedef struct {
  uint32_t format;      /* one of the block formats above */
  uint32_t width;       /* in pixels, 1 to 65536 */
  uint32_t height;
  uint32_t mips;        /* levels, at least 1 */
} pta_texture;

/* "pta 0.0.1" */
const char *PTA_CALL pta_version(void);

/* The bytes of block data of a texture, all levels; 0 for a bad geometry or
   an unknown format. */
uint64_t PTA_CALL pta_data_size(const pta_texture *tex);

/* The most memory a call on these textures with these threads takes, the
   caller's own buffers not counted: for pta_compress/_many (compress != 0)
   or for pta_decompress of what they wrote (compress == 0). The models'
   workspaces in it are exact; the buffers are an upper bound.

   It is memory in use, not address space: thread stacks (1 MB each) and the
   8 MB the library sets aside to report running out of memory are not in
   it, so do not set a limit such as `ulimit -v` from it.

   0 means there is no figure, never that nothing is needed: a null `tex`, a
   count of 0, a bad geometry, a format not taken or an unknown level; more
   than 65536 textures or more than 2047 MiB of block data in all (which the
   compress functions answer with PTA_E_NOT_TAKEN, though pta_data_size()
   still gives their size); or not enough memory to work it out. */
uint64_t PTA_CALL pta_memory(const pta_texture *tex, size_t count, int level, int compress,
                             int threads);

/* One texture's blocks -> a .pta, verified by decoding it back. `level` is
   the coding level, kept in the .pta: only 0 (normal) exists, others are
   PTA_E_ARG. On PTA_OK,
   *out holds *out_size bytes (fewer than data_size). */
int PTA_CALL pta_compress(const pta_texture *tex, const void *data, size_t data_size,
                          void **out, size_t *out_size, int level, int threads);

/* The same for `count` textures, their data one after another in that
   order. One .pta, one hash, each texture coded on its own. */
int PTA_CALL pta_compress_many(const pta_texture *tex, size_t count,
                               const void *data, size_t data_size,
                               void **out, size_t *out_size, int level, int threads);

/* What a .pta holds, from its headers alone (nothing is decoded):
   *original_size, and *tex / *count, the textures in order (free *tex with
   pta_free). Any of the three output pointers may be NULL (tex and count
   together). A .pta that stores its original whole has count 0. */
int PTA_CALL pta_list(const void *in, size_t in_size, uint64_t *original_size,
                      pta_texture **tex, size_t *count);

/* A .pta -> the original, checked against its size and BLAKE3-128: the
   block data for a .pta of the compress functions; the whole file (DDS,
   KTX, ... headers included) for one written by the `pta` command.
   max_size caps the original's size (0: no cap but the library's own, 2047 MiB;
   above the cap: PTA_E_MEMORY, before decoding). */
int PTA_CALL pta_decompress(const void *in, size_t in_size, void **out, size_t *out_size,
                            size_t max_size, int threads);

void PTA_CALL pta_free(void *p);

#ifdef __cplusplus
}
#endif
#endif
