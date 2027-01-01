#!/usr/bin/env python3
# Synthetic ETC1, ETC2 and EAC test vectors (no game or third-party data):
# mkvectors_etc.py DIR writes kind_FORMAT_WxH_mips.bin, FORMAT as --format
# names it. Kinds: rand (random bytes: every mode), flat (repeated and extreme
# blocks), ramp (smooth, with patches in the T, H and planar modes). The .etx
# beside them in pas/tests/vectors are the streams of the C reference coder the
# codec was written in.
import os, sys

# name -> the halves of a block: 'c' colour, 'e' EAC
FORMATS = {'etc1': 'c', 'etc2rgb': 'c', 'etc2rgba1': 'c', 'etc2rgba': 'ec', 'eacr11': 'e', 'eacr11s': 'e',
           'eacrg11': 'ee', 'eacrg11s': 'ee'}

def rng(seed):
    x = seed
    while True:
        x = (x * 6364136223846793005 + 1442695040888963407) % 2**64
        yield x >> 33

def blocks(w, h, m):
    for l in range(m):
        bw, bh = (max(1, w >> l) + 3) // 4, (max(1, h >> l) + 3) // 4
        for y in range(bh):
            for x in range(bw):
                yield l, x, y

def anybytes(r, n=8):
    return bytes(next(r) & 255 for _ in range(n))

def colour_ramp(r, fmt, l, x, y):
    # differential mode (etc1: always a legal block), indices a gradient
    red, green, blue = (x + l) % 24 + 3, (y + 2 * l) % 24 + 3, (x + y) // 2 % 24 + 3
    delta = ((x + y) % 3 - 1) & 7
    b = bytearray(8)
    b[0], b[1], b[2] = red << 3 | delta, green << 3 | delta, blue << 3 | delta
    opaque = 0 if fmt == 'etc2rgba1' and (x // 3 + y // 3) % 2 else 1
    b[3] = (x % 8) << 5 | (y % 8) << 2 | opaque << 1 | (x // 2 + y // 3) % 2
    msb = lsb = 0
    for px in range(4):
        for py in range(4):
            i = min((px + py) // 2 + (next(r) % 16 == 0), 3)
            stored = (3, 2, 0, 1)[i]
            msb |= (stored >> 1) << (px * 4 + py)
            lsb |= (stored & 1) << (px * 4 + py)
    b[4:] = (msb << 16 | lsb).to_bytes(4, 'big')
    patch = (x // 4 + y // 4 + l) % 5
    if fmt != 'etc1' and patch in (1, 2, 3):
        b[patch - 1] = 0x04          # red, green or blue overflows: T, H or planar
    return bytes(b)

def eac_ramp(r, l, x, y):
    bits = ((x * 3 + y * 2 + l * 7) % 200 + 20) << 56 | (1 + (x // 8) % 3) << 52 | (y // 8 % 16) << 48
    for px in range(4):
        for py in range(4):
            i = min((px + py) + (next(r) % 16 == 0), 7)
            bits |= (3, 2, 1, 0, 4, 5, 6, 7)[i] << (45 - 3 * (px * 4 + py))
    return bits.to_bytes(8, 'big')

def make(kind, fmt, w, h, m):
    halves = FORMATS[fmt]
    r = rng(w * 7 + h + m * 131 + len(kind) * 17 + ord(kind[1]) + sum(map(ord, fmt)) * 4099)
    pool = [anybytes(r) for _ in range(12)] + [bytes(8), b'\xff' * 8]
    out = bytearray()
    for n, (l, x, y) in enumerate(blocks(w, h, m)):
        for k, half in enumerate(halves):
            if kind == 'rand':
                out += anybytes(r)
            elif kind == 'flat':
                out += pool[(x // 3 + y // 2 + k * 5 + (next(r) % 8 == 0)) % len(pool)]
            elif half == 'c':
                out += colour_ramp(r, fmt, l, x, y)
            else:
                out += eac_ramp(r, l, x + k * 9, y)
    return bytes(out)

SHAPES = {'rand': [(33, 17, 1), (5, 7, 3)], 'flat': [(64, 64, 7), (1, 1, 1)], 'ramp': [(64, 64, 7)]}
LARGE = ('etc2rgb', 'etc2rgba')          # one larger ramp for these

if __name__ == '__main__':
    os.makedirs(sys.argv[1], exist_ok=True)
    for fmt in FORMATS:
        for kind, shapes in SHAPES.items():
            if kind == 'ramp' and fmt in LARGE:
                shapes = shapes + [(256, 128, 9)]
            for w, h, m in shapes:
                with open(os.path.join(sys.argv[1], f'{kind}_{fmt}_{w}x{h}_{m}.bin'), 'wb') as out:
                    out.write(make(kind, fmt, w, h, m))
