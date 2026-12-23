#!/usr/bin/env python3
# trans_ref.py: high-precision reference values of the x87 transcendental functions and an
# exact model of the extended-precision operations of fpu_arith (P2i Lab FPU).
#
# Fixed point with PREC fractional bits on Python integers: pi, ln 2, sin, cos, atan, 2^x,
# log2. The extended values of fpu_arith are Fractions rounded to a 64-bit significand,
# round to nearest even (fpu_arith matches SoftFloat 3e, checked with TestFloat).
from fractions import Fraction
import math

PREC = 320                      # fractional bits of the reference
ONE = 1 << PREC

def isqrt_fix(a):               # sqrt of a fixed-point value
    return math.isqrt(a << PREC)

def _atan_small(t):             # atan(t), |t| < 2^-20, fixed point
    s, p, k, t2 = 0, t, 1, (t * t) >> PREC
    while p:
        s += p // k if k % 4 == 1 else -(p // k)
        p = (p * t2) >> PREC
        k += 2
    return s

def atan_fix(t):
    """atan of a fixed-point t (any sign, any size within reason)"""
    neg = t < 0
    t = abs(t)
    inv = t > ONE
    if inv:
        t = (ONE * ONE) // t
    # halve the angle until small: atan(t) = 2 atan(t / (1 + sqrt(1 + t^2)))
    n = 0
    while t > ONE >> 20:
        t = (t * ONE) // (ONE + isqrt_fix(ONE + ((t * t) >> PREC)))
        n += 1
    r = _atan_small(t) << n
    if inv:
        r = PI_FIX // 2 - r
    return -r if neg else r

def _pi():
    global PI_FIX
    PI_FIX = 0
    a = 16 * _atan_small_series(Fraction(1, 5)) - 4 * _atan_small_series(Fraction(1, 239))
    PI_FIX = a
    return a

def _atan_small_series(q):      # atan(1/n) as fixed point, by the series
    s, p, k = 0, (ONE * q.numerator) // q.denominator, 1
    q2 = Fraction(q.numerator ** 2, q.denominator ** 2)
    while p:
        s += p // k if k % 4 == 1 else -(p // k)
        p = (p * q2.numerator) // q2.denominator
        k += 2
    return s

PI_FIX = 0
_pi()

def _exp_small(x):              # e^x, |x| < 2^-20 (the series on |x|: no floor toward -inf)
    if x < 0:
        return (ONE * ONE) // _exp_small(-x)
    s, p, k = ONE, x, 1
    while p:
        s += p
        k += 1
        p = (p * x >> PREC) // k
    return s

def exp_fix(x):                 # e^x, fixed point
    n = 0
    while abs(x) > ONE >> 20:
        x = x >> 1 if x >= 0 else -((-x) >> 1)
        n += 1
    r = _exp_small(x)
    for _ in range(n):
        r = (r * r) >> PREC
    return r

def ln_fix(x):                  # ln x, x > 0 fixed point: 2 atanh((x - 1) / (x + 1)) after scaling
    e = x.bit_length() - 1 - PREC
    m = x >> e if e >= 0 else x << -e          # m in [1, 2)
    u = ((m - ONE) * ONE) // (m + ONE)
    s, p, k, u2 = 0, u, 1, (u * u) >> PREC
    while p:
        s += p // k
        p = (p * u2) >> PREC
        k += 2
    return 2 * s + e * LN2_FIX

LN2_FIX = 0
def _ln2():
    # ln 2 = 2 atanh(1/3)
    s, p, k = 0, ONE // 3, 1
    while p:
        s += p // k
        p //= 9
        k += 2
    return 2 * s
LN2_FIX = _ln2()

def sin_cos_fix(x):             # (sin x, cos x), the series on |x|
    if x < 0:
        s, c = sin_cos_fix(-x)
        return -s, c
    n = 0
    while abs(x) > ONE >> 24:
        x = x // 2 if x >= 0 else -((-x) // 2)
        n += 1
    x2 = (x * x) >> PREC
    s, c, p, k = 0, 0, x, 1
    while p:                    # sin
        s += p if (k // 2) % 2 == 0 else -p
        p = (p * x2 >> PREC) // ((k + 1) * (k + 2))
        k += 2
    p, k = ONE, 0
    while p:                    # cos
        c += p if (k // 2) % 2 == 0 else -p
        p = (p * x2 >> PREC) // ((k + 1) * (k + 2))
        k += 2
    for _ in range(n):          # double angle
        s, c = (2 * s * c) >> PREC, ((c * c - s * s) >> PREC)
    return s, c

# ------------------------------------------------------------------ Fractions <-> fixed point

def to_fix(v):
    v = Fraction(v)
    return (v.numerator << PREC) // v.denominator if v >= 0 else -(((-v.numerator) << PREC) // v.denominator)

def from_fix(a):
    return Fraction(a, ONE)

# reference functions on Fractions (exact inputs), returning Fractions with PREC bits
def ref_sin(x): return from_fix(sin_cos_fix(to_fix(x))[0])
def ref_cos(x): return from_fix(sin_cos_fix(to_fix(x))[1])
def ref_atan(t): return from_fix(atan_fix(to_fix(t)))
def ref_exp2m1(x): return from_fix(exp_fix((to_fix(x) * LN2_FIX) >> PREC) - ONE)
def ref_log2(x):
    # x = 2^e m, m in [1, 2): e + log2(m) (no fixed-point underflow for a tiny or huge x)
    x = Fraction(x)
    e = x.numerator.bit_length() - x.denominator.bit_length()
    if Fraction(2) ** e > x:
        e -= 1
    m = x / Fraction(2) ** e
    return e + from_fix((ln_fix(to_fix(m)) * ONE) // LN2_FIX)
PI = from_fix(PI_FIX)
LN2 = from_fix(LN2_FIX)

# ------------------------------------------------------------------ extended precision model

def rnd64(v, rc=0):
    """v rounded to a 64-bit significand (unbounded exponent), RC 0 nearest even, 1 down, 2 up, 3 chop"""
    v = Fraction(v)
    if v == 0:
        return Fraction(0)
    s = -1 if v < 0 else 1
    a = abs(v)
    e = a.numerator.bit_length() - a.denominator.bit_length()
    if Fraction(2) ** e > a:
        e -= 1
    # a in [2^e, 2^(e+1)): significand bits 2^(e-63)
    q = a / Fraction(2) ** (e - 63)
    n = q.numerator // q.denominator
    rem = q - n
    if rc == 0:
        if rem > Fraction(1, 2) or (rem == Fraction(1, 2) and n % 2):
            n += 1
    elif rc == 3 or (rc == 1 and s > 0) or (rc == 2 and s < 0):
        pass
    elif rem:
        n += 1
    return s * n * Fraction(2) ** (e - 63)

def ulps(x, ref):
    """|x - ref| in units of the last place of ref at 64 bits"""
    if ref == 0:
        return 0.0 if x == 0 else float('inf')
    a = abs(ref)
    e = a.numerator.bit_length() - a.denominator.bit_length()
    if Fraction(2) ** e > a:
        e -= 1
    u = abs(x - ref) / Fraction(2) ** (e - 63)
    return float(min(u, Fraction(10) ** 30))

def to80(v):
    """an exactly representable Fraction as (se, m)"""
    v = Fraction(v)
    if v == 0:
        return (0, 0)
    s = 0x8000 if v < 0 else 0
    a = abs(v)
    e = a.numerator.bit_length() - a.denominator.bit_length()
    if Fraction(2) ** e > a:
        e -= 1
    m = a / Fraction(2) ** (e - 63)
    assert m.denominator == 1, 'not representable'
    return (s | (e + 16383), m.numerator)

def from80(se, m):
    e = se & 0x7FFF
    v = Fraction(m) * Fraction(2) ** ((e if e else 1) - 16383 - 63)
    return -v if se & 0x8000 else v

if __name__ == '__main__':
    print('pi  ', hex(to_fix(PI) >> (PREC - 66)))          # 66 bits: C90FDAA22168C234C...
    print('ln2 ', float(LN2))
    import random
    r = random.Random(1)
    for _ in range(3):
        x = Fraction(r.randint(1, 10 ** 6), 10 ** 6)
        print(float(x), float(ref_sin(x)), math.sin(float(x)), float(ref_atan(x)), math.atan(float(x)),
              float(ref_exp2m1(x)), 2 ** float(x) - 1, float(ref_log2(x + 1)), math.log2(float(x) + 1))
