#!/usr/bin/env python3
# Synthetic BC1 to BC5 test vectors (no game or third-party data): mkvectors_bcx.py DIR
# writes kind_bcN_WxH_mips.bin. Kinds: rand (every unusual encoding), flat (repeated and
# degenerate blocks), ramp (smooth, with punch-through and six-value blocks). The .bcx beside
# them in pas/tests/vectors are the streams of the C reference coder the codec was written in.
import struct, sys, os
def rng(seed):
    x = seed
    while True:
        x = (x * 6364136223846793005 + 1442695040888963407) % 2**64
        yield x >> 33
def blocks(w, h, m, size):
    for l in range(m):
        bw, bh = (max(1, w >> l) + 3) // 4, (max(1, h >> l) + 3) // 4
        for y in range(bh):
            for x in range(bw):
                yield l, x, y
def make(kind, f, w, h, m):
    halves = {1: 'c', 2: 'ec', 3: 'ac', 4: 'a', 5: 'aa'}[f]
    r = rng(f * 1000 + w * 7 + h + m * 131 + len(kind) * 17 + ord(kind[1]))
    out = bytearray()
    pal = [bytes(next(r) & 255 for _ in range(8)) for _ in range(3)] + [bytes(8), b'\xff' * 8,
          bytes([0x34, 0x12, 0x34, 0x12, 0xe4, 0x1b, 0xff, 0x00])]
    for l, x, y in blocks(w, h, m, 0):
        for k in halves:
            if kind == 'rand':
                out += bytes(next(r) & 255 for _ in range(8))
            elif kind == 'flat':
                out += pal[(x // 3 + y // 2 + (next(r) % 8 == 0)) % len(pal)]
            else:
                v = (x * 9 + y * 5 + l * 3) & 255
                if k == 'c':
                    c0 = ((v >> 3) << 11) | ((v >> 2) << 5) | (v >> 3)
                    c1 = (((v + 40) & 255) >> 3 << 11) | (((v + 40) & 255) >> 2 << 5) | (((v + 40) & 255) >> 3)
                    if (x + y) % 3:
                        c0, c1 = max(c0, c1), min(c0, c1)
                    else:
                        c0, c1 = min(c0, c1), max(c0, c1)
                    idx = 0
                    for i in range(16):
                        idx |= (((i % 4 + i // 4) // 2 + (next(r) % 16 == 0)) % 4) << (2 * i)
                    out += struct.pack('<HHI', c0, c1, idx)
                elif k == 'e':
                    out += bytes((((v + i) >> 4) & 15) | ((((v + i + 1) >> 4) & 15) << 4) for i in range(0, 16, 2))
                else:
                    a0, a1 = (v + 30) & 255, v
                    if (x + 2 * y) % 5 == 0:
                        a0, a1 = a1, a0
                    idx = 0
                    for i in range(16):
                        idx |= ((i % 4 + i // 4 + (next(r) % 9 == 0)) % 8) << (3 * i)
                    out += bytes([a0, a1]) + idx.to_bytes(6, 'little')
    return bytes(out)
SHAPES = [(64, 64, 7), (33, 17, 1), (5, 7, 3), (1, 1, 1), (256, 128, 9)]
if __name__ == '__main__':
    os.makedirs(sys.argv[1], exist_ok=True)
    for f in range(1, 6):
        for kind in ('rand', 'flat', 'ramp'):
            for w, h, m in SHAPES:
                if kind != 'ramp' and (w, h) == (256, 128):
                    continue
                with open(os.path.join(sys.argv[1], f'{kind}_bc{f}_{w}x{h}_{m}.bin'), 'wb') as out:
                    out.write(make(kind, f, w, h, m))
