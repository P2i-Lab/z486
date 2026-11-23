#!/usr/bin/env python3
"""xr_cmp.py MAP REF OUT: compare a random x87 program's results on the z486 bench (OUT: the
words it sent to port E4, one hex word per line) with those of a real x86 CPU (REF: binary,
the result area then a 108-byte FNSAVE image). Prints nothing but a summary line when all is
equal; else the first differences with the operation that produced them."""
import sys

mp, ref, out = sys.argv[1:4]
slots, ops, nres = [], {}, None
for line in open(mp):
    if line.startswith("# results"):
        nres = int(line.split()[2])
    elif line.startswith("# op"):
        k, _, v = line[5:].partition(":")
        ops[int(k)] = v.strip()
    elif line.strip():
        a = line.split()
        slots.append((int(a[0]), int(a[1]), a[2], int(a[3])))
r = open(ref, "rb").read()
words = [int(x, 16) for x in open(out).read().split()]
o = bytearray()
for w in words:
    o += bytes([w & 0xFF, (w >> 8) & 0xFF])
if len(r) != nres + 108:
    print("REFERENCE SIZE %d, expected %d" % (len(r), nres + 108)); sys.exit(2)
if len(o) < nres + 94:
    print("BENCH OUTPUT TOO SHORT: %d bytes, expected %d" % (len(o), nres + 94)); sys.exit(2)
bad = []
for off, size, kind, idx in slots:
    if r[off:off + size] != o[off:off + size]:
        bad.append("result +%d (%s) of op %d [%s]: real %s, z486 %s" % (
            off, kind, idx, ops.get(idx, "?"), r[off:off + size].hex(), bytes(o[off:off + size]).hex()))
ri, oi = r[nres:], o[nres:]
for name, a, b in (("control word", ri[0:2], oi[0:2]), ("status word", ri[4:6], oi[2:4]), ("tag word", ri[8:10], oi[4:6])):
    if a != bytes(b):
        bad.append("final %s: real %s, z486 %s" % (name, a[::-1].hex(), bytes(b[::-1]).hex()))
for i in range(8):
    a, b = ri[28 + 10 * i:38 + 10 * i], oi[14 + 10 * i:24 + 10 * i]
    if a != bytes(b):
        bad.append("final ST(%d): real %s, z486 %s" % (i, a[::-1].hex(), bytes(b[::-1]).hex()))
if bad:
    print("DIFFERENT (%d): " % len(bad) + " | ".join(bad[:4]))
    sys.exit(1)
print("equal: %d results, control, status and tag words, 8 registers" % len(slots))
