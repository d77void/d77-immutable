#!/bin/bash
# shellcheck disable=SC2034 # T_NAME is read by lib.sh
# immutable/tools/ppm2png.py: a PPM becomes a PNG with the same pixels.
. "$(dirname "$0")/lib.sh"
T_NAME=ppm2png
command -v python3 >/dev/null || { t_fail "python3 is not installed"; t_done; }

python3 -I - "$T_TMP/t.ppm" <<'PY'
import sys
w, h = 64, 32
open(sys.argv[1], 'wb').write(b'P6\n%d %d\n255\n' % (w, h) + b''.join(bytes([(x * 4) % 256, (y * 8) % 256, 128]) for y in range(h) for x in range(w)))
PY
t_ok "a PPM is converted" python3 -I "$REPO/immutable/tools/ppm2png.py" "$T_TMP/t.ppm" "$T_TMP/t.png"
t_eq "the output is a PNG" "89504e470d0a1a0a" "$(head -c 8 "$T_TMP/t.png" | od -An -tx1 | tr -d ' \n')"
same=$(python3 -I - "$T_TMP/t.ppm" "$T_TMP/t.png" <<'PY'
import struct, sys, zlib
ppm, png = open(sys.argv[1], 'rb').read(), open(sys.argv[2], 'rb').read()
i, idat = 8, b''
while i < len(png):
    n, = struct.unpack('>I', png[i:i + 4])
    if png[i + 4:i + 8] == b'IDAT':
        idat += png[i + 8:i + 8 + n]
    i += 12 + n
w, h = 64, 32
raw = zlib.decompress(idat)
print(b''.join(raw[y * (w * 3 + 1) + 1:(y + 1) * (w * 3 + 1)] for y in range(h)) == ppm[-w * h * 3:])
PY
)
t_eq "with the same pixels" True "$same"
# QEMU's screendump pads rows to 4 bytes: 738 pixels * 3 = 2214, written as 2216.
python3 -I - "$T_TMP/pad.ppm" <<'PY'
import sys
w, h = 738, 4
open(sys.argv[1], 'wb').write(b'P6\n%d %d\n255\n' % (w, h) + b''.join(b''.join(bytes([y * 60, x % 256, 7]) for x in range(w)) + b'\xff\xff' for y in range(h)))
PY
t_ok "a PPM with padded rows is converted" python3 -I "$REPO/immutable/tools/ppm2png.py" "$T_TMP/pad.ppm" "$T_TMP/pad.png"
padok=$(python3 -I - "$T_TMP/pad.png" <<'PY'
import struct, sys, zlib
png = open(sys.argv[1], 'rb').read()
i, idat = 8, b''
while i < len(png):
    n, = struct.unpack('>I', png[i:i + 4])
    if png[i + 4:i + 8] == b'IDAT':
        idat += png[i + 8:i + 8 + n]
    i += 12 + n
w, h = 738, 4
raw = zlib.decompress(idat)
want = b''.join(b'\x00' + b''.join(bytes([y * 60, x % 256, 7]) for x in range(w)) for y in range(h))
print(raw == want)
PY
)
t_eq "without the padding (no slanted image)" True "$padok"
echo 'not a ppm' >"$T_TMP/bad.ppm"
t_no "something that is not a PPM is refused" python3 -I "$REPO/immutable/tools/ppm2png.py" "$T_TMP/bad.ppm" "$T_TMP/bad.png"
t_done
