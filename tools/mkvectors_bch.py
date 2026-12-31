#!/usr/bin/env python3
# Synthetic BC6H test vectors (no game or third-party data): mkvectors_bch.py DIR
# writes kind_bc6_WxH_mips.bin (unsigned) and kind_bc6s_WxH_mips.bin (signed). Kinds: rand
# (every mode, the reserved ones included, random bits), flat (repeated and extreme blocks),
# ramp (smooth, explicit and delta modes). The .bch beside them in pas/tests/vectors are the
# streams of the C reference coder the codec was written in.
import os, sys

# mode index (0..17; 14..17 reserved) -> the value of the mode bits
MODE_VALUE = [0, 1, 2, 6, 10, 14, 18, 22, 26, 30, 3, 7, 11, 15, 19, 23, 27, 31]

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

def with_mode(block, mode):
    b = bytearray(block)
    b[0] = (b[0] & (0xFC if mode < 2 else 0xE0)) | MODE_VALUE[mode]
    return bytes(b)

def anybits(r):
    return bytes(next(r) & 255 for _ in range(16))

def ramp(r, l, x, y):
    # mode 11: six 10-bit endpoint values from the position, indices a gradient
    v = (x * 11 + y * 7 + l * 5) % 900
    ep = [v, v + 20, v // 2, v + 60, v + 90, v // 2 + 40]
    bits = 3
    at = 5
    for e in ep:
        bits |= (e & 1023) << at
        at += 10
    for p in range(16):
        i = min((p % 4 + p // 4) * 2 + (next(r) % 16 == 0), 15)
        width = 3 if p == 0 else 4
        bits |= (i & ((1 << width) - 1)) << at
        at += width
    assert at == 128
    return bits.to_bytes(16, 'little')

def make(kind, signed, w, h, m):
    r = rng(w * 7 + h + m * 131 + len(kind) * 17 + ord(kind[1]) + signed * 4099)
    pool = [with_mode(anybits(r), k) for k in range(18)]
    pool += [bytes(16), b'\xff' * 16, with_mode(bytes(16), 13), with_mode(b'\xff' * 16, 9)]
    out = bytearray()
    for n, (l, x, y) in enumerate(blocks(w, h, m)):
        if kind == 'rand':
            out += with_mode(anybits(r), (n + next(r) % 3) % 18)
        elif kind == 'flat':
            out += pool[(x // 3 + y // 2 + (next(r) % 8 == 0)) % len(pool)]
        else:
            b = ramp(r, l, x, y)
            if (x // 4 + y // 4) % 3 == 1:
                # delta and two-region modes over slowly changing bits
                b = with_mode(b, [0, 2, 6, 11, 13][(x // 4 + y // 4 + l) % 5])
            out += b
    return bytes(out)

SHAPES = [(64, 64, 7), (33, 17, 1), (5, 7, 3), (1, 1, 1), (256, 128, 9)]

if __name__ == '__main__':
    os.makedirs(sys.argv[1], exist_ok=True)
    for signed, tag in ((0, 'bc6'), (1, 'bc6s')):
        for kind in ('rand', 'flat', 'ramp'):
            for w, h, m in SHAPES:
                if kind != 'ramp' and (w, h) == (256, 128):
                    continue
                with open(os.path.join(sys.argv[1], f'{kind}_{tag}_{w}x{h}_{m}.bin'), 'wb') as out:
                    out.write(make(kind, signed, w, h, m))
