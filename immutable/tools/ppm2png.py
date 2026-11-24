#!/usr/bin/env python3
# ppm2png.py <in.ppm> <out.png>: turns a QEMU screendump (binary PPM, P6) into a
# PNG, with no dependencies, so that a screen of a VM can be read as an image.
import struct
import sys
import zlib

data = open(sys.argv[1], 'rb').read()
tok, pos = [], 0
while len(tok) < 4:                      # P6, width, height, maxval
    while pos < len(data) and data[pos:pos + 1].isspace():
        pos += 1
    start = pos
    while pos < len(data) and not data[pos:pos + 1].isspace():
        pos += 1
    if pos == start:
        sys.exit('ppm2png: not a PPM file')
    tok.append(data[start:pos])
pos += 1
if tok[0] != b'P6' or tok[3] != b'255':
    sys.exit('ppm2png: not an 8-bit P6 PPM')
w, h = int(tok[1]), int(tok[2])
# QEMU pads each row to a multiple of 4 bytes when w * 3 is not one (seen with
# a 738-pixel-wide screen: 2 extra bytes per row), so take the row length from
# the data size and drop the padding.
stride = max(w * 3, (len(data) - pos) // h) if h else w * 3
rows = b''.join(b'\x00' + data[pos + y * stride:pos + y * stride + w * 3] for y in range(h))


def chunk(kind, body):
    return struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body) & 0xffffffff)


open(sys.argv[2], 'wb').write(
    b'\x89PNG\r\n\x1a\n'
    + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
    + chunk(b'IDAT', zlib.compress(rows, 6))
    + chunk(b'IEND', b''))
