#!/usr/bin/env python3
# Synthetic BC7 test vectors (no game or third-party data). Deterministic: own xorshift generator.
import sys, os
outdir = sys.argv[1]
state = 0x9E3779B9

def rnd(n):
    global state
    state ^= (state << 13) & 0xffffffff
    state ^= state >> 17
    state ^= (state << 5) & 0xffffffff
    return state % n

def size(w, h, m):
    return sum(((max(1, w >> l) + 3) // 4) * ((max(1, h >> l) + 3) // 4) * 16 for l in range(m))

def mode_block(mode):
    b = bytearray(rnd(256) for _ in range(16))
    if mode == 8:
        b[0] = 0
    else:
        b[0] = (b[0] & ~((2 << mode) - 1) & 255) | (1 << mode)
    return bytes(b)

def mode6(r0, r1, g0, g1, b0, b1, idx):
    v, p = 0, 0
    for val, n in [(64, 7), (r0, 7), (r1, 7), (g0, 7), (g1, 7), (b0, 7), (b1, 7), (127, 7), (127, 7), (1, 1), (1, 1)]:
        v |= val << p
        p += n
    for i, x in enumerate(idx):
        n = 3 if i == 0 else 4
        v |= (x & ((1 << n) - 1)) << p
        p += n
    assert p == 128
    return v.to_bytes(16, 'little')

def smooth(w, h, m):
    out = bytearray()
    for l in range(m):
        bw, bh = (max(1, w >> l) + 3) // 4, (max(1, h >> l) + 3) // 4
        for y in range(bh):
            for x in range(bw):
                base = (x * 2 * (1 << l) + y * (1 << l)) % 90
                out += mode6(base, base + 12, 100 - base, 110 - base, 30, 40 + (x & 3),
                             [min(15, ((i & 3) + (i >> 2)) * 2 + rnd(2)) for i in range(16)])
    return bytes(out)

def write(name, geom, data):
    w, h, m = geom
    assert len(data) == size(w, h, m), name
    with open(os.path.join(outdir, '%s_%dx%d_%d.bc7' % (name, w, h, m)), 'wb') as f:
        f.write(data)

os.makedirs(outdir, exist_ok=True)
write('one', (1, 1, 1), mode_block(6))
for m in range(9):
    write('mode%d' % m, (16, 16, 3), b''.join(mode_block(m) for _ in range(size(16, 16, 3) // 16)))
write('mixed', (52, 20, 6), b''.join(mode_block(rnd(9)) for _ in range(size(52, 20, 6) // 16)))
pool = [mode_block(rnd(8)) for _ in range(3)]
write('repeat', (64, 64, 7), b''.join(pool[rnd(3) if rnd(4) == 0 else 0] for _ in range(size(64, 64, 7) // 16)))
write('flat', (128, 32, 1), mode_block(5) * (size(128, 32, 1) // 16))
write('zeros', (32, 32, 6), bytes(size(32, 32, 6)))
write('smooth', (128, 128, 8), smooth(128, 128, 8))
write('tall', (3, 257, 9), smooth(3, 257, 9))
