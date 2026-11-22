#!/usr/bin/env python3
"""x87_trans_poly without its comparisons: every result of the 200 cases is read from the
bench's memory-write log and compared with (a) the values z486's test expects and (b) the
mathematical result of a reduction by the 486's 66-bit pi, rounded to double.
  trans_486.py gen  SRC.asm OUT.asm     the program without its comparisons
  trans_486.py cmp  SRC.asm LOG         every result of that program against both references
  trans_486.py g486 SRC.asm OUT.asm     the program with the 486 results as expected values
"""
import math, re, struct, sys
from fractions import Fraction as F
PI66 = F(0xC90FDAA22168C234C, 1 << 66)

def taylor(r, fn, terms=45):
    s = F(0); t = F(1) if fn == "cos" else r; n = 0 if fn == "cos" else 1
    for _ in range(terms):
        s += t; t = -t * r * r / ((n + 1) * (n + 2)); n += 2
    return s

def sincos(x):
    q = round(x / (PI66 / 2)); r = x - q * (PI66 / 2)
    s, c = taylor(r, "sin"), taylor(r, "cos")
    q &= 3
    return [(s, c), (c, -s), (-s, -c), (-c, s)][q]

def d(h):
    return struct.unpack(">d", h.to_bytes(8, "big"))[0]

def h(v):
    return struct.unpack(">Q", struct.pack(">d", float(v)))[0]

def cases(src):
    out = []; kind = None
    for line in open(src):
        m = re.match(r"\s*dd (\d), 0", line)
        if m:
            kind = int(m.group(1)); continue
        m = re.match(r"\s*dq (0x[0-9a-f]+), (0x[0-9a-f]+), (0x[0-9a-f]+), (0x[0-9a-f]+)", line)
        if m and kind is not None:
            out.append((kind,) + tuple(int(g, 16) for g in m.groups())); kind = None
    return out

def model(kind, a, b):
    """results in store order, as doubles (hex)"""
    x = F(d(a))
    if kind == 4:
        return [h(math.atan2(d(b), d(a)))]          # true value: no pi reduction involved
    s, c = sincos(x)
    if kind == 0: return [h(s)]
    if kind == 1: return [h(c)]
    if kind == 2: return [h(c), h(s)]               # FSINCOS: ST0 = cos, ST1 = sin
    return [h(F(1)), h(s / c)]                      # FPTAN: ST0 = 1.0, ST1 = tan

if sys.argv[1] == "gen":
    t = open(sys.argv[2]).read().replace("\r", "")
    head, tail = t.split("advance:", 1)
    head = head.replace("    jne fail\n", "")
    open(sys.argv[3], "w", newline="\n").write(head + "advance:" + tail)
elif sys.argv[1] == "g486":
    out = []; kind = None
    for line in open(sys.argv[2]).read().replace("\r", "").split("\n"):
        m = re.match(r"\s*dd (\d), 0", line)
        if m:
            kind = int(m.group(1))
        m = re.match(r"(\s*dq )(0x[0-9a-f]+), (0x[0-9a-f]+), (0x[0-9a-f]+), (0x[0-9a-f]+)", line)
        if m and kind is not None:
            a, b = int(m.group(2), 16), int(m.group(3), 16)
            mod = model(kind, a, b) + [0]
            line = "%s0x%016x, 0x%016x, 0x%016x, 0x%016x" % (m.group(1), a, b, mod[0], mod[1])
            kind = None
        out.append(line)
    text = "\n".join(out).replace("against the program's emulation, bit",
                                  "against a reduction by the 486's 66-bit pi, bit")
    open(sys.argv[3], "w", newline="\n").write(text)
else:
    cs = cases(sys.argv[2])
    wr = [(int(m.group(1), 16), int(m.group(2), 16)) for m in
          re.finditer(r"MEM WR @([0-9a-f]+) be=1111 data=([0-9a-f]+)", open(sys.argv[3], errors="replace").read())]
    # result qwords: pairs (A, A+4)
    res = []; i = 0
    while i + 1 < len(wr):
        if wr[i + 1][0] == wr[i][0] + 4:
            res.append((wr[i + 1][1] << 32) | wr[i][1]); i += 2
        else:
            i += 1
    names = ["FSIN", "FCOS", "FSINCOS", "FPTAN", "FPATAN"]
    k = 0; st = {}
    for n, (kind, a, b, e1, e2) in enumerate(cs):
        mod = model(kind, a, b); exp = [e1, e2][:len(mod)]
        got = res[k:k + len(mod)]; k += len(mod)
        s = st.setdefault(names[kind], dict(n=0, got_exp=0, got_mod=0, exp_mod=0, far=0, maxd=0))
        for g, e, m in zip(got, exp, mod):
            s["n"] += 1; s["got_exp"] += g == e; s["got_mod"] += g == m; s["exp_mod"] += e == m
            dd = abs(g - m); s["maxd"] = max(s["maxd"], dd)
            if dd > 1:
                s["far"] += 1
                if s["far"] <= 3:
                    print("  case %d %s arg %016x: got %016x, 66-bit-pi model %016x, z486 expects %016x" % (n, names[kind], a, g, m, e))
    print("results read: %d of %d" % (len(res), k))
    for nm, s in st.items():
        print("%-8s results %3d | ours = z486's expected: %3d | ours = 486 model: %3d | z486's expected = 486 model: %3d | ours beyond 1 ulp of the model: %d (max %d ulp)"
              % (nm, s["n"], s["got_exp"], s["got_mod"], s["exp_mod"], s["far"], s["maxd"]))
