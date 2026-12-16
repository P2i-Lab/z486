#!/usr/bin/env python3
"""gen_p2i_x87sp.py OUT_DIR: writes p2i_x87sp.asm / .json, the check of the Fast core's short x87 paths: sp24 (the
arithmetic on 24-bit numbers at 24-bit precision, fpu_sp24 in fpu_arith.v), fildx, fistx, regmv and fcomx (fpu_core.v).
Every expected value is worked out here with exact integers; the program compares and counts. It passes on every core; the
broken versions (+p2i_sp24_break=1..7, +p2i_fildx_break, +p2i_fistx_break=1..3, +p2i_regmv_break=2, +p2i_fcomx_break) fail
it. +p2i_regmv_break=1 does not: it takes a command in the clock right behind the move's, and x87_control sends one every
two clocks at most; only a bench of fpu_core alone sees it.

Part A, the arithmetic: FADD, FSUB, FSUBR, FMUL, FDIV, FDIVR on pairs of 24-bit numbers (equal and nearly equal ones,
exponents 0 to 27 apart, zeros of both signs, ones that round up to the next power of two, quotients next to a tie, and
random ones), m32, m64, ST,ST(1) and ST(1),ST popping forms, the four roundings. The result (FSTP m80) and PE; FNSTSW
right behind the operation: PE and C1 too; and FXCH right behind it.
Part B, FILD m16 and m32: zero, the powers of two and their neighbours, the extremes, random ones.
Part C, FIST and FISTP m16 and m32: ties, the edges of both ranges, tiny and huge numbers, zeros, infinities and a NaN in
the four roundings: the integer, IE, PE and C1.
Part D, moves between registers: random runs of FLD ST(i), FST ST(i), FSTP ST(i) and FXCH ST(i) on a stack that is often
too full or too empty (masked): the registers, the tags, TOP, IE, SF and C1 (FNSAVE).
Part E, the compares: FCOM, FCOMP m32, m64 and ST(i), FCOMPP, FUCOM, FUCOMP, FUCOMPP, FTST: C3, C2, C0, C1 and TOP.
Part F, chains as in a 3D transform: three products and two sums with FXCH between them, stored as floats.
Part G, numbers of more than 24 significant bits, which the short unit must leave alone: as ST(0), as ST(1), and right
behind an operation that it took (fpu_arith had started that one too).
Part H, the arithmetic on 24-bit numbers at 53-bit and 64-bit precision.

Port E4: the number of comparisons, the number of wrong ones; then, when one is wrong, its number (from 1), the part, the
96 bits found and the 96 bits expected of the first one. Port E0: 01 pass, FF fail."""
import os, random, struct, sys
from fractions import Fraction

R = random.Random(24)
JSON = """{
  "asm": "p2i_x87sp.asm",
  "requires_x87": true,
  "start_mode": "protected",
  "cr0": "0x80010011",
  "cr3": 0,
  "eip": "0x400",
  "initial_selectors": {
    "CS": "0x0008",
    "DS": "0x0010",
    "SS": "0x0010",
    "ES": "0x0010",
    "FS": "0x0010",
    "GS": "0x0010"
  },
  "d_init": 1,
  "cycles": 12000000,
  "seg_cache": {
    "CS": { "base": "0x00010000", "limit": "0xffffffff", "flags": "0xa9e0" },
    "DS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "SS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "ES": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "FS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "GS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" }
  },
  "page_tables": [
    ["0x00000000", "0x00000000", 128, "RWU"]
  ]
}
"""
BIAS = 0x3FFF
IE, ZE, PE, SF, C0, C1, C2, C3 = 0x01, 0x04, 0x20, 0x40, 0x100, 0x200, 0x400, 0x4000


def num(s, e, m):                       # (-1)^s * m * 2^(e - 23), m a 24-bit integer with its top bit set, or 0
    return (s, e, m)


def val(x):
    s, e, m = x
    return Fraction(-m if s else m) * Fraction(2) ** (e - 23)


def m32(x):
    s, e, m = x
    return (s << 31) | (((e + 127) << 23) | (m & 0x7FFFFF) if m else 0)


def m64(x):
    s, e, m = x
    return (s << 63) | (((e + 1023) << 52) | ((m & 0x7FFFFF) << 29) if m else 0)


def ext(v, sign0, rc, bits=24):
    """v (a Fraction) rounded to bits: the 80-bit image (an integer), inexact, rounded away from zero"""
    if v == 0:
        return sign0 << 79, 0, 0
    s = 1 if v < 0 else 0
    a = abs(v)
    e = a.numerator.bit_length() - a.denominator.bit_length()
    if Fraction(2) ** e > a:
        e -= 1
    q = a / Fraction(2) ** (e - bits + 1)
    m = q.numerator // q.denominator
    r = q - m
    up = 0
    if r:
        if rc == 0:
            up = r > Fraction(1, 2) or (r == Fraction(1, 2) and (m & 1))
        elif rc == 1:
            up = s
        elif rc == 2:
            up = not s
    m += 1 if up else 0
    if m == 1 << bits:
        m >>= 1
        e += 1
    return (s << 79) | ((e + BIAS) << 64) | (m << (64 - bits)), int(r != 0), int(bool(r != 0 and up))


def arith(op, a, b, rc):
    """a op b: the 80-bit result and the status bits PE, C1"""
    if op in ("fsubr", "fdivr"):
        a, b, op = b, a, op[:-1]
    if op == "fsub":
        b, op = (1 - b[0], b[1], b[2]), "fadd"
    x, y = val(a), val(b)
    if op == "fadd":
        v = x + y
        s0 = a[0] if (a[2] == 0 and b[2] == 0 and a[0] == b[0]) else int(rc == 1)
    else:
        v = x * y if op == "fmul" else x / y
        s0 = a[0] ^ b[0]
    r, pe, c1 = ext(v, s0, rc)
    return r, (PE if pe else 0) | (C1 if c1 else 0)


def rnd(e=None):
    return num(R.getrandbits(1), R.randint(-6, 6) if e is None else e, 0x800000 | R.getrandbits(23))


ONE, ZERO, MZERO = num(0, 0, 0x800000), num(0, 0, 0), num(1, 0, 0)
P = [(ONE, ONE), (ONE, num(1, 0, 0x800000)), (num(0, 0, 0xFFFFFF), num(0, 0, 0xFFFFFF)), (num(0, 0, 0xFFFFFF), num(0, -24, 0x800000)),
     (num(0, 0, 0xFFFFFF), num(0, -24, 0x800001)), (num(0, 0, 0x800000), num(1, -25, 0x800000)), (num(0, 0, 0x800000), num(1, -24, 0xC00000)),
     (num(0, 0, 0x800001), num(1, 0, 0x800000)), (num(1, 0, 0x800000), num(0, 0, 0x800001)), (num(0, 1, 0x800000), num(1, 0, 0xFFFFFF)),
     (num(0, 5, 0xABCDEF), num(0, 5, 0xABCDEF)), (num(1, 5, 0xABCDEF), num(0, 5, 0xABCDEF)), (num(0, 3, 0x800001), num(0, -2, 0xFFFFFF)),
     (num(1, 0, 0xFFFFFE), num(1, 0, 0x800001)), (num(0, 30, 0xFEDCBA), num(1, -30, 0x9ABCDE)), (num(1, -60, 0xC0FFEE), num(0, -61, 0xBADF00))]
P += [(rnd(0), rnd(-d)) for d in range(0, 28)]                          # the exponents 0 to 27 apart
for _ in range(12):                                                      # nearly equal: a close subtraction
    a = rnd()
    P.append((a, num(a[0] ^ R.getrandbits(1), a[1], min(0xFFFFFF, max(0x800000, a[2] + R.randint(-3, 3))))))
for _ in range(16):                                                      # a quotient next to a 25-bit one
    b, q = 0x800000 | R.getrandbits(23), 0x1000000 | R.getrandbits(24)
    p = q * b
    sh = p.bit_length() - 24
    P.append((num(R.getrandbits(1), R.randint(-3, 3), min(0xFFFFFF, (p >> sh) + R.getrandbits(1))), num(R.getrandbits(1), R.randint(-3, 3), b)))
P += [(rnd(), rnd()) for _ in range(20)]
Z = [(ZERO, ONE), (MZERO, ONE), (ZERO, rnd()), (MZERO, rnd()), (rnd(), ZERO), (rnd(), MZERO), (ZERO, ZERO), (ZERO, MZERO), (MZERO, ZERO), (MZERO, MZERO)]

code, data = [], []
C, D = code.append, data.append
OPS = ["fadd", "fsub", "fsubr", "fmul", "fdiv", "fdivr"]


def pairs(op):
    if op == "fdiv":
        return P + [z for z in Z if z[1][2]]
    if op == "fdivr":
        return P + [z for z in Z if z[0][2]]
    return P + Z


def t80(img, sw):                       # an expected record: 80 bits, the status bits, a spare word
    return "dd 0x%08X, 0x%08X, 0x%08X, 0" % (img & 0xFFFFFFFF, (img >> 32) & 0xFFFFFFFF, ((img >> 64) & 0xFFFF) | (sw << 16))


# ---------------------------------------------------------------- A
for op in OPS:
    D("a_%s:" % op)
    for a, b in pairs(op):
        D("    dd 0x%08X, 0x%08X, 0x%08X, 0x%08X" % (m32(a), m32(b), m64(b) & 0xFFFFFFFF, m64(b) >> 32))
    D("x_%s:" % op)
    for rc in range(4):
        for a, b in pairs(op):
            D("    " + t80(*arith(op, a, b, rc)))
n = 0
for op in OPS:
    for form in range(4):
        for var in range(3):
            n += 1
            C("    mov dword [part], 0x%X" % (0xA00 + OPS.index(op) * 16 + form * 4 + var))
            C("    mov edi, x_%s + CODEB" % op)
            C("    xor ebp, ebp")
            C(".a%d: call setrc" % n)
            C("    mov esi, a_%s + CODEB" % op)
            C("    mov ecx, %d" % len(pairs(op)))
            C(".b%d:" % n)
            if var == 2:
                C("    fld1")
            if form == 0:
                C("    fld dword [esi]\n    %s dword [esi + 4]" % op)
            elif form == 1:
                C("    fld dword [esi]\n    %s qword [esi + 8]" % op)
            elif form == 2:
                C("    fld dword [esi]\n    fld dword [esi + 4]\n    %sp st1, st0" % op)
            else:
                C("    fld dword [esi + 4]\n    fld dword [esi]\n    %s st0, st1" % op)
            if var == 0:
                C("    fstp tword [res]\n    fnstsw ax\n    mov edx, 0x0020FFFF")
            elif var == 1:
                C("    fnstsw ax\n    fstp tword [res]\n    mov edx, 0x0220FFFF")
            elif form == 3:
                C("    fxch st2\n    fstp st0\n    fxch st1\n    fstp tword [res]\n    fnstsw ax\n    mov edx, 0x0020FFFF")
            else:
                C("    fxch st1\n    fstp st0\n    fstp tword [res]\n    fnstsw ax\n    mov edx, 0x0020FFFF")
            if form == 3:
                C("    fstp st0")
            C("    fnclex\n    call chk\n    add esi, 16\n    dec ecx\n    jnz .b%d" % n)
            C("    inc ebp\n    cmp ebp, 4\n    jb .a%d" % n)

# ---------------------------------------------------------------- B
def iext(v):
    return ext(Fraction(v), 0, 0, 64)[0]


I32 = [0, 1, -1, 2, -2, 3, 0x7FFFFFFF, -0x80000000, -0x7FFFFFFF, 0x55555555, -0x55555556] + [s * ((1 << k) + d) for k in range(2, 31, 3) for d in (-1, 0, 1) for s in (1, -1)]
I32 += [R.getrandbits(32) - (1 << 31) for _ in range(24)]
I16 = [0, 1, -1, 2, -2, 0x7FFF, -0x8000, -0x7FFF, 0x5555] + [s * ((1 << k) + d) for k in range(2, 15, 2) for d in (-1, 0, 1) for s in (1, -1)] + [R.getrandbits(16) - 32768 for _ in range(16)]
for nm, L, w, sz in (("i32", I32, "dd", "dword"), ("i16", I16, "dw", "word")):
    D("b_%s:" % nm)
    for v in L:
        D("    %s %d" % (w, v))
    D("    align 4\ny_%s:" % nm)
    for v in L:
        D("    " + t80(iext(v), 0))
    for var in range(2):
        n += 1
        C("    mov dword [part], 0x%X" % (0xB00 + (nm == "i16") * 16 + var))
        C("    mov ebp, %d\n    call setrc\n    mov esi, b_%s + CODEB\n    mov edi, y_%s + CODEB\n    mov ecx, %d" % (var * 3, nm, nm, len(L)))
        C(".b%d:" % n)
        if var:
            C("    fld1\n    fild %s [esi]\n    fxch st1\n    fstp st0" % sz)
        else:
            C("    fild %s [esi]" % sz)
        C("    fstp tword [res]\n    fnstsw ax\n    fnclex\n    mov edx, 0x0221FFFF\n    call chk\n    add esi, %d\n    dec ecx\n    jnz .b%d" % (4 if sz == "dword" else 2, n))

# ---------------------------------------------------------------- C
def img64(v):                           # a Fraction that 64 bits hold, as an m80
    r, pe, _ = ext(v, 0, 0, 64)
    assert not pe
    return r


H = Fraction(1, 2)
F = [Fraction(0), H, -H, 1 + H, -1 - H, 2 + H, -2 - H, Fraction(1, 4), Fraction(-1, 4), Fraction(3, 4), Fraction(-3, 4), Fraction(1), Fraction(-1), Fraction(1, 1 << 40), Fraction(-1, 1 << 40),
     H + Fraction(1, 1 << 60), H - Fraction(1, 1 << 60), -H - Fraction(1, 1 << 60), -H + Fraction(1, 1 << 60)]
for lim in (1 << 15, 1 << 31):
    for c in (lim, -lim, lim - 1, -lim - 1, lim - 2):
        F += [Fraction(c) + d for d in (0, H, -H, Fraction(1, 4), Fraction(-1, 4), H + Fraction(1, 1 << 20), -H - Fraction(1, 1 << 20))]
F += [Fraction(1 << 32), Fraction(-(1 << 32)), Fraction(1 << 62), Fraction(-(1 << 63)), Fraction(1 << 70), Fraction(12345678) + H, Fraction(-87654321) - Fraction(3, 4)]
F += [Fraction(R.getrandbits(40) - (1 << 39), 1 << R.randint(8, 30)) for _ in range(24)]
IMG = [(img64(v), v) for v in F] + [(1 << 79, Fraction(0)), ((0x7FFF << 64) | (1 << 63), None), ((0xFFFF << 64) | (1 << 63), None), ((0x7FFF << 64) | (3 << 62), None)]


def toint(v, rc, bits):
    bad = (1 << (bits - 1)), IE
    if v is None:
        return bad
    fl = v.numerator // v.denominator
    r = v - fl
    if r == 0:
        i = fl
    elif rc == 0:
        i = fl + 1 if (r > H or (r == H and (fl & 1))) else fl
    elif rc == 1:
        i = fl
    elif rc == 2:
        i = fl + 1
    else:
        i = fl if v > 0 else fl + 1
    if not -(1 << (bits - 1)) <= i < (1 << (bits - 1)):
        return bad
    return i & ((1 << bits) - 1), (PE if r else 0) | (C1 if (r and abs(i) > abs(v)) else 0)


D("c_val:")
for im, _ in IMG:
    D("    " + t80(im, 0))
for nm, bits, sz in (("w", 16, "word"), ("d", 32, "dword")):
    D("z_%s:" % nm)
    for rc in range(4):
        for _, v in IMG:
            i, f = toint(v, rc, bits)
            D("    dd 0x%08X, 0, 0x%08X, 0" % (i, f << 16))
    for pop in (0, 1):
        for var in range(2):
            n += 1
            C("    mov dword [part], 0x%X" % (0xC00 + (nm == "d") * 16 + pop * 4 + var))
            C("    mov edi, z_%s + CODEB\n    xor ebp, ebp" % nm)
            C(".a%d: call setrc\n    mov esi, c_val + CODEB\n    mov ecx, %d" % (n, len(IMG)))
            C(".b%d:\n    xor eax, eax\n    mov [res], eax\n    mov [res + 4], eax\n    mov [res + 8], eax" % n)
            C("    fld tword [esi]")
            if var:
                C("    nop\n    nop\n    nop\n    nop\n    nop\n    nop\n    nop\n    nop")
            C("    fist%s %s [res]\n    fnstsw ax" % ("p" if pop else "", sz))
            if not pop:
                C("    fstp st0")
            C("    fnclex\n    mov edx, 0x0221FFFF\n    call chk\n    add esi, 16\n    dec ecx\n    jnz .b%d" % n)
            C("    inc ebp\n    cmp ebp, 4\n    jb .a%d" % n)

# ---------------------------------------------------------------- D
IND = (0xFFFF << 64) | (3 << 62)
NSEQ, sw_mask = 60, 0x3A41
D("d_seed:")
SEEDV = [num(0, 0, 0x800000 + 0x1111 * (k + 1)) for k in range(8)]
for v in SEEDV:
    D("    dd 0x%08X" % m32(v))
C("    mov dword [part], 0xD00\n    mov edi, d_exp + CODEB")
D("    align 4\nd_exp:")
for q in range(NSEQ):
    depth = R.choice([1, 2, 3, 5, 7, 8])
    regs, empty, top, sw, c1 = [0] * 8, [1] * 8, 0, 0, 0
    C("    fninit")
    for k in range(depth):
        C("    fld dword [d_seed + CODEB + %d]" % (4 * k))
        top = (top - 1) & 7
        regs[top], empty[top] = ext(val(SEEDV[k]), 0, 0)[0], 0
    for _ in range(R.randint(6, 14)):
        i = R.choice([0, 0, 1, 1, 1, 2, 2, 3, 4, 5, 6, 7])
        k = R.choice(["fld", "fld", "fst", "fstp", "fstp", "fxch"])
        C("    %s st%d" % (k, i))
        if R.randrange(4) == 0:
            C("    nop")
        j, c1 = (top + i) & 7, 0
        if k == "fld":
            t = (top - 1) & 7
            if empty[j]:                # C1 = 0, even when the push overflows too
                sw, v = sw | IE | SF, IND
            elif not empty[t]:
                sw, c1, v = sw | IE | SF, 1, IND
            else:
                v = regs[j]
            top = t
            regs[top], empty[top] = v, 0
        elif k == "fxch":
            for x in (top, j):
                if empty[x]:
                    sw, regs[x], empty[x] = sw | IE | SF, IND, 0
            regs[top], regs[j] = regs[j], regs[top]
        else:
            if empty[top]:
                sw, v = sw | IE | SF, IND
            else:
                v = regs[top]
            regs[j], empty[j] = v, 0
            if k == "fstp":
                empty[top] = 1
                top = (top + 1) & 7
    C("    fnsave [img]\n    call chkimg")
    tw = 0
    for x in range(8):
        e = (regs[x] >> 64) & 0x7FFF
        tw |= (3 if empty[x] else 2 if e == 0x7FFF else 0) << (2 * x)
    D("    dd 0x%08X, 0x%08X" % (sw | (top << 11) | (C1 if c1 else 0), tw))
    for x in range(8):
        r = regs[(top + x) & 7] if not empty[(top + x) & 7] else 0
        D("    dd 0x%08X, 0x%08X, 0x%08X" % (r & 0xFFFFFFFF, (r >> 32) & 0xFFFFFFFF, (r >> 64) | (0 if not empty[(top + x) & 7] else 0x80000000)))

# ---------------------------------------------------------------- E
E = [(ONE, ONE), (ONE, num(0, 0, 0x800001)), (num(0, 0, 0x800001), ONE), (num(1, 0, 0x800000), ONE), (ONE, num(1, 0, 0x800000)), (num(1, 0, 0x800000), num(1, 0, 0x800001)),
     (num(1, 0, 0x800001), num(1, 0, 0x800000)), (num(1, 0, 0x800000), num(1, 0, 0x800000)), (num(0, 1, 0x800000), num(0, 0, 0xFFFFFF)), (num(1, 1, 0x800000), num(1, 0, 0xFFFFFF)),
     (num(0, 60, 0x812345), num(0, -60, 0xFEDCBA)), (num(1, 60, 0x812345), num(1, -60, 0xFEDCBA)), (ZERO, ZERO), (ZERO, MZERO), (MZERO, ZERO), (ZERO, ONE), (ONE, MZERO), (num(1, 3, 0xC00000), ZERO),
     (MZERO, num(1, 3, 0xC00000))]
E += [(rnd(), rnd()) for _ in range(16)] + [(a, a) for a in [rnd(), rnd()]]


def cmpf(a, b):
    x, y = val(a), val(b)
    return C3 if x == y else C0 if x < y else 0


D("e_val:")
for a, b in E:
    D("    dd 0x%08X, 0x%08X, 0x%08X, 0x%08X" % (m32(a), m32(b), m64(b) & 0xFFFFFFFF, m64(b) >> 32))
D("w_ab:")
for a, b in E:
    D("    dd 0, 0, 0x%08X, 0" % (cmpf(a, b) << 16))
D("w_a0:")
for a, b in E:
    D("    dd 0, 0, 0x%08X, 0" % (cmpf(a, ZERO) << 16))
for k, (seq, left, exp) in enumerate([
        ("fld dword [esi]|fcom dword [esi + 4]", 1, "w_ab"), ("fld dword [esi]|fcomp dword [esi + 4]", 0, "w_ab"), ("fld dword [esi]|fcom qword [esi + 8]", 1, "w_ab"),
        ("fld dword [esi]|fcomp qword [esi + 8]", 0, "w_ab"), ("fld dword [esi + 4]|fld dword [esi]|fcom st1", 2, "w_ab"), ("fld dword [esi + 4]|fld dword [esi]|fcomp st1", 1, "w_ab"),
        ("fld dword [esi + 4]|fld dword [esi]|fcompp", 0, "w_ab"), ("fld dword [esi + 4]|fld dword [esi]|fucom st1", 2, "w_ab"), ("fld dword [esi + 4]|fld dword [esi]|fucomp st1", 1, "w_ab"),
        ("fld dword [esi + 4]|fld dword [esi]|fucompp", 0, "w_ab"), ("fld dword [esi]|ftst", 1, "w_a0")]):
    n += 1
    C("    mov dword [part], 0x%X" % (0xE00 + k))
    C("    fninit\n    mov esi, e_val + CODEB\n    mov edi, %s + CODEB\n    mov ecx, %d" % (exp, len(E)))
    C(".b%d:" % n)
    C("    " + "\n    ".join(seq.split("|")))
    C("    fnstsw ax\n    fnstsw bx_" .replace("fnstsw bx_", "mov ebx, eax"))
    for _ in range(left):
        C("    fstp st0")
    # TOP after the compare: 8 - left (an empty stack: 0)
    C("    shr ebx, 11\n    and ebx, 7\n    cmp ebx, %d\n    je .c%d\n    or ax, 0x200" % ((8 - left) & 7, n))
    C(".c%d:\n    xor ebx, ebx\n    mov [res], ebx\n    mov [res + 4], ebx\n    mov [res + 8], ebx\n    mov edx, 0x4700FFFF\n    call chk\n    add esi, 16\n    dec ecx\n    jnz .b%d" % (n, n))

# ---------------------------------------------------------------- F
NV = 48
VA = [rnd() for _ in range(3 * NV)]
VB = [rnd() for _ in range(3 * NV)]
D("f_val:")
for k in range(3 * NV):
    D("    dd 0x%08X, 0x%08X" % (m32(VA[k]), m32(VB[k])))


def fr(img):
    s, e, m = img >> 79, (img >> 64) & 0x7FFF, img & ((1 << 64) - 1)
    return (-1 if s else 1) * Fraction(m) * Fraction(2) ** (e - BIAS - 63)


D("f_exp:")
for rc in range(4):
    for k in range(NV):
        p = [fr(ext(val(VA[3 * k + j]) * val(VB[3 * k + j]), 0, rc)[0]) for j in range(3)]
        s1 = fr(ext(p[0] + p[1], 0, rc)[0]) if p[0] + p[1] else Fraction(0)
        t = ext(s1 + p[2], int(rc == 1), rc)[0]
        e, m = (t >> 64) & 0x7FFF, (t >> 40) & 0x7FFFFF
        D("    dd 0x%08X, 0, 0, 0" % (((t >> 79) << 31) | (((e - BIAS + 127) << 23) | m if e else 0)))
n += 1
C("    mov dword [part], 0xF00\n    mov edi, f_exp + CODEB\n    xor ebp, ebp")
C(".a%d: call setrc\n    mov esi, f_val + CODEB\n    mov ecx, %d" % (n, NV))
C(".b%d:\n    xor eax, eax\n    mov [res + 4], eax\n    mov [res + 8], eax" % n)
C("    fld dword [esi]\n    fmul dword [esi + 4]\n    fld dword [esi + 8]\n    fmul dword [esi + 12]\n    fld dword [esi + 16]\n    fmul dword [esi + 20]")
C("    fxch st2\n    faddp st1, st0\n    faddp st1, st0\n    fstp dword [res]\n    mov edx, 0x0000FFFF\n    call chk\n    add esi, 24\n    dec ecx\n    jnz .b%d" % n)
C("    inc ebp\n    cmp ebp, 4\n    jb .a%d" % n)

# ---------------------------------------------------------------- G
def calc(op, x, y, rc, bits=24):        # x op y, Fractions, none of them zero
    if op in ("fsubr", "fdivr"):
        x, y, op = y, x, op[:-1]
    v = x + y if op == "fadd" else x - y if op == "fsub" else x * y if op == "fmul" else x / y
    r, pe, c1 = ext(v, int(rc == 1), rc, bits)
    return r, pe, c1


G = []
for k in range(24):
    lo = [1, 1 << 39, (1 << 39) + 1, (1 << 40) - 1, (1 << 39) - 1][k] if k < 5 else (R.getrandbits(40) | (1 << R.randint(0, 39)))
    hi = [0x800000, 0x800000, 0x800001, 0xFFFFFF, 0xFFFFFE][k] if k < 5 else (0x800000 | R.getrandbits(23))
    G.append(((R.getrandbits(1), R.randint(-4, 4), (hi << 40) | lo), rnd(), rnd()))
D("    align 4\ng_val:")                # m80 (16 bytes), a, b as m32, b as m64
for (s, e, m), a, b in G:
    D("    dd 0x%08X, 0x%08X, 0x%08X, 0, 0x%08X, 0x%08X, 0x%08X, 0x%08X" % (m & 0xFFFFFFFF, m >> 32, (s << 15) | (e + BIAS), m32(a), m32(b), m64(b) & 0xFFFFFFFF, m64(b) >> 32))
GF = [("fld tword [esi]|OP dword [esi + 20]", lambda op, c, a, b, rc: [(op, c, b)]),
      ("fld tword [esi]|OP qword [esi + 24]", lambda op, c, a, b, rc: [(op, c, b)]),
      ("fld tword [esi]|fld dword [esi + 20]|OPp st1, st0", lambda op, c, a, b, rc: [(op, c, b)]),
      ("fld dword [esi + 20]|fld tword [esi]|OP st0, st1|fxch st1|fstp st0", lambda op, c, a, b, rc: [(op, c, b)]),
      ("fld dword [esi + 20]|fld tword [esi]|OPp st1, st0", lambda op, c, a, b, rc: [(op, b, c)]),
      ("fld tword [esi]|fld dword [esi + 16]|fmul dword [esi + 20]|OPp st1, st0", lambda op, c, a, b, rc: [("fmul", a, b), (op, c, None)]),
      ("fld tword [esi]|fld dword [esi + 16]|fadd dword [esi + 20]|OPp st1, st0", lambda op, c, a, b, rc: [("fadd", a, b), (op, c, None)]),
      ("fld tword [esi]|fld dword [esi + 16]|fdiv dword [esi + 20]|OPp st1, st0", lambda op, c, a, b, rc: [("fdiv", a, b), (op, c, None)]),
      ("fld tword [esi]|fld dword [esi + 16]|fdiv dword [esi + 20]|OP st0, st1|fxch st1|fstp st0", lambda op, c, a, b, rc: [("fdiv", a, b), (op, None, c)])]
for op in OPS:
    D("g_%s:" % op)
    for form, (_, steps) in enumerate(GF):
        for rc in range(4):
            for (s, e, m), a, b in G:
                c = (-1 if s else 1) * Fraction(m) * Fraction(2) ** (e - 63)
                r, pe = None, 0
                for o, x, y in steps(op, c, val(a), val(b), rc):
                    x, y = r if x is None else x, r if y is None else y
                    im, p1, c1 = calc(o, x, y, rc)
                    r, pe = fr(im), pe | p1
                D("    " + t80(im, (PE if pe else 0) | (C1 if c1 else 0)))
    C("    mov edi, g_%s + CODEB" % op)
    for form, (seq, _) in enumerate(GF):
        n += 1
        C("    mov dword [part], 0x%X\n    xor ebp, ebp" % (0x1000 + OPS.index(op) * 16 + form))
        C(".a%d: call setrc\n    mov esi, g_val + CODEB\n    mov ecx, %d" % (n, len(G)))
        C(".b%d:\n    " % n + "\n    ".join(seq.replace("OP", op).split("|")))
        # FXCH clears C1
        C("    fstp tword [res]\n    fnstsw ax\n    fnclex\n    mov edx, 0x0020FFFF\n    call chk\n    add esi, 32\n    dec ecx\n    jnz .b%d" % n)
        C("    inc ebp\n    cmp ebp, 4\n    jb .a%d" % n)

# ---------------------------------------------------------------- H
HP = P[:16] + P[16:44:5] + P[44:56:4] + P[56:72:3] + P[-6:]
HP = [x for x in HP if val(x[0]) + val(x[1]) and val(x[0]) - val(x[1])]
D("h_val:")
for a, b in HP:
    D("    dd 0x%08X, 0x%08X" % (m32(a), m32(b)))
for op in OPS:
    D("h_%s:" % op)
    for bits in (53, 64):
        for rc in range(4):
            for a, b in HP:
                im, pe, c1 = calc(op, val(a), val(b), rc, bits)
                D("    " + t80(im, (PE if pe else 0) | (C1 if c1 else 0)))
    C("    mov edi, h_%s + CODEB" % op)
    for k, cwv in enumerate((0x027F, 0x037F)):
        n += 1
        C("    mov dword [part], 0x%X\n    mov dword [pcw], 0x%X\n    xor ebp, ebp" % (0x1100 + OPS.index(op) * 16 + k, cwv))
        C(".a%d: call setrc\n    mov esi, h_val + CODEB\n    mov ecx, %d" % (n, len(HP)))
        C(".b%d:\n    fld dword [esi]\n    %s dword [esi + 4]\n    fnstsw ax\n    fstp tword [res]\n    fnclex\n    mov edx, 0x0220FFFF\n    call chk\n    add esi, 8\n    dec ecx\n    jnz .b%d" % (n, op, n))
        C("    inc ebp\n    cmp ebp, 4\n    jb .a%d" % n)

HEAD = """; p2i_x87sp.asm - P2i Lab (2026-12-16): the check of the Fast core's short x87 paths (sp24, fildx, fistx, regmv, fcomx).
; Written by tests/p2i/gen_p2i_x87sp.py, which says what each part does. Port E4: the number of comparisons, the number of
; wrong ones; then the first wrong one: its number, the part, 96 bits found, 96 bits expected. Port E0: 01 pass, FF fail.
BITS 32
org 0
CODEB       equ 0x10000         ; the code segment's base: data addresses are linear
VARS        equ 0x00070000
res         equ VARS            ; the value found (12 bytes)
part        equ VARS + 0x10
ncase       equ VARS + 0x14
nbad        equ VARS + 0x18
first       equ VARS + 0x20     ; number, part, 96 bits found, 96 bits expected
cw          equ VARS + 0x40
pcw         equ VARS + 0x44     ; the control word without the rounding
img         equ VARS + 0x80     ; FNSAVE
times 0x400 - ($ - $$) db 0
start:
    mov esp, 0x7F000
    xor eax, eax
    mov [ncase], eax
    mov [nbad], eax
    mov dword [pcw], 0x007F
    fninit
"""
TAIL = """    mov eax, [ncase]
    out 0xE4, eax
    mov eax, [nbad]
    out 0xE4, eax
    test eax, eax
    jz .ok
    mov esi, first
    mov ecx, 8
.w: lodsd
    out 0xE4, eax
    dec ecx
    jnz .w
    mov al, 0xFF
    out 0xE0, al
    hlt
.ok:
    mov al, 1
    out 0xE0, al
    hlt

; the control word: [pcw] (24 bits, every exception masked; part H: 53 and 64 bits), rounding EBP
setrc:
    mov eax, ebp
    shl eax, 10
    or eax, [pcw]
    mov [cw], eax
    fldcw [cw]
    ret

; [res] (80 bits) and the status word AX against the record at EDI, under the mask EDX (its high half: the status bits)
chk:
    mov [res + 10], ax
    inc dword [ncase]
    mov eax, [res]
    cmp eax, [edi]
    jne .bad
    mov eax, [res + 4]
    cmp eax, [edi + 4]
    jne .bad
    mov eax, [res + 8]
    mov ebx, [edi + 8]
    and eax, edx
    and ebx, edx
    cmp eax, ebx
    jne .bad
    add edi, 16
    ret
.bad:
    inc dword [nbad]
    cmp dword [nbad], 1
    jne .not1st
    mov eax, [ncase]
    mov [first], eax
    mov eax, [part]
    mov [first + 4], eax
    mov eax, [res]
    mov [first + 8], eax
    mov eax, [res + 4]
    mov [first + 12], eax
    mov eax, [res + 8]
    and eax, edx
    mov [first + 16], eax
    mov eax, [edi]
    mov [first + 20], eax
    mov eax, [edi + 4]
    mov [first + 24], eax
    mov eax, [edi + 8]
    and eax, edx
    mov [first + 28], eax
.not1st:
    add edi, 16
    ret

; the FNSAVE image against the record at EDI: the status word (TOP, C1, SF, IE) and the tag word, then ST(0) to ST(7) (an empty
; one is not looked at)
chkimg:
    xor eax, eax
    mov [res + 4], eax
    mov ax, [img + 4]
    and eax, 0x3A41
    mov [res], eax
    mov eax, [img + 8]
    and eax, 0xFFFF
    mov [res + 4], eax
    mov dword [res + 8], 0
    inc dword [part]
    mov eax, [res]
    cmp eax, [edi]
    jne .b0
    mov eax, [res + 4]
    cmp eax, [edi + 4]
    jne .b0
    jmp .regs
.b0:
    call imgbad
.regs:
    inc dword [ncase]
    add edi, 8
    mov esi, img + 28
    mov ecx, 8
.r: test dword [edi + 8], 0x80000000
    jnz .skip
    inc dword [ncase]
    mov eax, [esi]
    mov [res], eax
    mov eax, [esi + 4]
    mov [res + 4], eax
    movzx eax, word [esi + 8]
    mov [res + 8], eax
    cmp eax, [edi + 8]
    jne .b1
    mov eax, [res]
    cmp eax, [edi]
    jne .b1
    mov eax, [res + 4]
    cmp eax, [edi + 4]
    je .skip
.b1:
    call imgbad
.skip:
    add esi, 10
    add edi, 12
    dec ecx
    jnz .r
    ret
imgbad:
    inc dword [nbad]
    cmp dword [nbad], 1
    jne .n
    mov eax, [ncase]
    mov [first], eax
    mov eax, [part]
    mov [first + 4], eax
    mov eax, [res]
    mov [first + 8], eax
    mov eax, [res + 4]
    mov [first + 12], eax
    mov eax, [res + 8]
    mov [first + 16], eax
    mov eax, [edi]
    mov [first + 20], eax
    mov eax, [edi + 4]
    mov [first + 24], eax
    mov eax, [edi + 8]
    mov [first + 28], eax
.n: ret

    align 4
"""
out = sys.argv[1]
open(os.path.join(out, "p2i_x87sp.asm"), "w", newline="\n").write(HEAD + "\n".join(code) + "\n" + TAIL + "\n".join(data) + "\n")
open(os.path.join(out, "p2i_x87sp.json"), "w", newline="\n").write(JSON)
print("%d pairs, %d lines of code, %d of data" % (len(P), len(code), len(data)))
