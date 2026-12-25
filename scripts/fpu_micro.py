#!/usr/bin/env python3
# fpu_micro.py: microcode of the x87 transcendental instructions of the P2i Lab FPU
# (FSIN, FCOS, FSINCOS, FPTAN, FPATAN, F2XM1, FYL2X, FYL2XP1): constants, programs, an exact
# simulator of the micro-machine, and the ROM files for the RTL.
#
#   fpu_micro.py emit DIR          write DIR/fpu_ucode.vh (micro-ROM) and DIR/fpu_const.hex
#   fpu_micro.py test N [SEED]     error of the programs (ulps) against trans_ref.py
#   fpu_micro.py list              the program with addresses
#
# Micro-machine (in fpu_core): a RAM of 256 x 80 bits shared with the register stack
# (0-7: the stack, addressed in micro-instructions as ST(0)..ST(7); 8-15: temporaries T0-T7;
# 16-255: constants, never written). A micro-instruction starts one fpu_arith operation on
# two RAM operands and writes a temporary, or tests, branches, moves, sets flags or ends.
# Registers: J (16-bit index: TOI16 and XTRACT results), Q (quotient bits of TRED), CMPR
# (last compare), EXC (IE, DE, ZE of the instruction), RF (PE, UE of its final roundings),
# C1 (of the last final rounding), NEGF (the result will be negated: the final roundings
# use RC with up and down exchanged). Operations round to 64 bits, to nearest, except those
# marked RC (the control word's rounding: the final ones); PC never applies.
#
# Micro-instruction, 40 bits:
#   [39:35] op   [34:27] a   [26:19] b (a mask for BCL, BCMP, BQ)   [18:15] d
#   [14] a+J   [13] b+J   [12:11] flags (bit 0: IE DE ZE into EXC; bit 1: PE UE into RF, C1)
#   [10] RC   [9:0] imm (branch target, MOV mode, SETJ value, SETX bits, END pattern)
import sys
from fractions import Fraction as F
from math import factorial

import trans_ref as T
from trans_ref import rnd64

OPS = {'ADD': 0, 'SUB': 1, 'MUL': 2, 'DIV': 3, 'RNDINT': 5, 'TOI16': 6, 'CMP': 14, 'XTRACT': 19,
       'TRED': 20, 'MOV': 21, 'JMP': 22, 'BCL': 23, 'BCMP': 24, 'BQ': 25, 'SETJ': 26, 'SETX': 27,
       'END': 28, 'FROMJ': 29}
OPNAME = {v: k for k, v in OPS.items()}
# BCL class bits of a value
C_ZERO, C_DEN, C_NORM, C_INF, C_QNAN, C_SNAN, C_UNSUP, C_NEG = (1 << i for i in range(8))
C_NAN = C_QNAN | C_SNAN
# BCMP bits of the last compare
LT, EQ, GT, UN = 1, 2, 4, 8
# SETX bits
X_IE, X_DE, X_ZE, X_UE, X_PE, X_C2SET, X_NEGF = 1, 2, 4, 16, 32, 64, 256
# END patterns: [2:0] where the results go, [3] C2 = 0
E_ST0, E_ST1POP, E_SINCOS, E_PTAN, E_NONE = 0, 1, 2, 3, 4
E_C2CLR = 8
# MOV modes
M_COPY, M_NEG, M_ABS, M_SIGNB = 0, 1, 2, 4

# ------------------------------------------------------------------ constants

CONST = {}          # name -> (address, value)
ORDER = []
def const(name, value):
    assert name not in CONST, name
    CONST[name] = (16 + len(ORDER), value)
    ORDER.append(name)
def K(v): return rnd64(v)
def tab(base, values):
    for i, v in enumerate(values):
        const('%s%d' % (base, i), v)

const('ZERO', F(0))
const('ONE', F(1))
const('M1', F(-1))
const('HALF', F(1, 2))
const('EIGHT', F(8))
const('EIGHTH', F(1, 8))
const('SIXTEEN', F(16))
const('SIXTEENTH', F(1, 16))
const('SQRT2', K(T.from_fix(T.isqrt_fix(2 * T.ONE))))
const('TWO63', F(2) ** 63)
const('INDEF', 'INDEF')
const('PINF', 'PINF')
const('NINF', 'NINF')
const('TINY', F(2) ** -100)
const('MTINY', -F(2) ** -100)
const('TWOM32', F(2) ** -32)
const('TWOM64', F(2) ** -64)
const('KTN', -F(2) ** -70)                  # x (1 - 2^-70): below |x|, for sin, atan of a tiny x
const('KTP', F(2) ** -70)                   # x (1 + 2^-70): above |x|, for tan
const('LIMP1', K(F(29, 100)))
PI = T.PI
for nm, v in (('PIO2', PI / 2), ('PI', PI), ('PIO4', PI / 4), ('PI3O4', 3 * PI / 4)):
    const(nm, K(v)); const(nm + 'L', K(v - K(v)))
tab('KS', [K(F((-1) ** k, factorial(2 * k + 1))) for k in range(1, 10)])        # sin: -1/6, ...
tab('KC', [K(F((-1) ** k, factorial(2 * k))) for k in range(1, 11)])            # cos: -1/2, ...
tab('KA', [K(F((-1) ** k, 2 * k + 1)) for k in range(1, 10)])                   # atan: -1/3, ...
tab('KE', [K(T.from_fix(T.LN2_FIX ** k // (T.ONE ** (k - 1))) / factorial(k)) for k in range(1, 12)])
tab('KL', [K(F((-1) ** (k + 1), k) / T.LN2) for k in range(1, 14)])             # log2(1 + d)
tab('TAT', [K(T.from_fix(T.atan_fix(T.to_fix(F(j, 8))))) for j in range(9)])   # atan(j/8)
def exp2_fix(v): return T.exp_fix((T.to_fix(v) * T.LN2_FIX) >> T.PREC)
tab('TEX', [K(T.from_fix(exp2_fix(F(j, 8)))) for j in range(-8, 9)])           # 2^(j/8), j + 8
tab('TEM', [K(T.from_fix(exp2_fix(F(j, 8)) - T.ONE)) for j in range(-8, 9)])   # 2^(j/8) - 1
tab('TLG', [K(T.ref_log2(1 + F(j, 16))) for j in range(-6, 8)])                # log2(1 + j/16), j + 6
# FPTAN: tan(j/32), j = 0..25, and the series tan d = d + d^3 (1/3 + 2/15 d^2 + ...)
const('THIRTYTWO', F(32))
const('THIRTYSECOND', F(1, 32))
def tan_fix(x):
    s, c = T.sin_cos_fix(x)
    return (s << T.PREC) // c
tab('TTN', [K(T.from_fix(tan_fix(T.to_fix(F(j, 32))))) for j in range(26)])
tab('TSC', [K(1 + T.from_fix(tan_fix(T.to_fix(F(j, 32)))) ** 2) for j in range(26)])   # 1 + tan^2 a
tab('KT', [K(F(1, 3)), K(F(2, 15)), K(F(17, 315)), K(F(62, 2835)), K(F(1382, 155925))])
const('KL0H', K(F(1, 2) / T.LN2))                                            # log2(1 + x) / 2x of a tiny x
assert len(ORDER) <= 240

def cval(name): return CONST[name][1]

# ------------------------------------------------------------------ assembler

REG = {'ST0': 0, 'ST1': 1, 'T0': 8, 'T1': 9, 'T2': 10, 'T3': 11, 'T4': 12, 'T5': 13, 'T6': 14, 'T7': 15}
DST = {'T0': 0, 'T1': 1, 'T2': 2, 'T3': 3, 'T4': 4, 'T5': 5, 'T6': 6, 'T7': 7, 'J': 8, '-': 9}
CODE = []           # [op, a, b, d, aj, bj, fl, rc, imm]
LABELS = {}
ENTRY = {}

def lab(name):
    assert name not in LABELS, name
    LABELS[name] = len(CODE)
def ins(o, d='-', a='ZERO', b='ZERO', aj=0, bj=0, fl=0, rc=0, imm=0):
    CODE.append([o, a, b, d, aj, bj, fl, rc, imm])
def op(o, d, a, b='ZERO', fl=0, rc=0, aj=0, bj=0): ins(o, d, a, b, aj, bj, fl, rc, 0)
def fin(o, d, a, b='ZERO', aj=0, bj=0): ins(o, d, a, b, aj, bj, 2, 1, 0)       # final rounding (RC, RF)
def mov(d, a, mode=M_COPY, b='ZERO'): ins('MOV', d, a, b, 0, 0, 0, 0, mode)
def jmp(l): ins('JMP', imm=('L', l))
def bcl(a, mask, l): ins('BCL', '-', a, mask, imm=('L', l))
def bcmp(mask, l): ins('BCMP', '-', 'ZERO', mask, imm=('L', l))
def bq(mask, val, l): ins('BQ', '-', 'ZERO', mask | (val << 4), imm=('L', l))
def setj_add(v): ins('SETJ', imm=(1 << 9) | (v & 0x1FF))
def setx(bits): ins('SETX', imm=bits)
def end(pattern): ins('END', imm=pattern)
def tiny_ue(p, pattern):
    """END; first UE when the computed result T7 is a denormal or an underflow to 0 (a real x87,
    whether or not the last operation rounded)"""
    tag = '%s%d_ue' % (p, len(CODE))
    bcl('T7', C_DEN | C_ZERO, tag)
    end(pattern)
    lab(tag)
    setx(X_UE)
    end(pattern)

def horner(d, coef, n, x2):
    """d = coef[n-1] x2 + coef[n-2] ... + coef[0]"""
    op('MUL', d, '%s%d' % (coef, n - 1), x2)
    for k in range(n - 2, 0, -1):
        op('ADD', d, d, '%s%d' % (coef, k))
        op('MUL', d, d, x2)
    op('ADD', d, d, '%s0' % coef)

# ---- FSIN, FCOS, FSINCOS, FPTAN ------------------------------------------------------------
# x = q pi/2 + r with the 486's 66-bit pi/2 (TRED: q to nearest, |r| <= pi/4, r rounded to 64
# bits), sin r = r + r^3 S(r^2) and cos r = 1 + r^2 C(r^2) by their Taylor coefficients, then
# the quadrant: sin x = [s, c, -s, -c][q mod 4], cos x = [c, -s, -c, s][q mod 4].
def trig(name, kind):
    ENTRY[name] = len(CODE)
    p = name + '_'
    wr = {'sin': E_ST0, 'cos': E_ST0, 'sincos': E_SINCOS, 'tan': E_PTAN}[kind]
    bcl('ST0', C_NAN, p + 'nan')
    bcl('ST0', C_INF | C_UNSUP, p + 'inv')
    bcl('ST0', C_ZERO, p + 'zero')
    bcl('ST0', C_DEN, p + 'den')
    mov('T0', 'ST0', M_ABS)
    op('CMP', '-', 'T0', 'TWO63')
    bcmp(GT | EQ, p + 'big')
    # the results are inexact (PE), whether or not the last operation rounds
    setx(X_PE)
    op('CMP', '-', 'T0', 'TWOM32')
    bcmp(LT, p + 'tiny')
    op('TRED', 'T0', 'ST0')
    op('MUL', 'T1', 'T0', 'T0')
    def sin_part(d):                # d = r^3 S(r^2) (T0 = r, T1 = r^2)
        horner(d, 'KS', 9, 'T1'); op('MUL', d, d, 'T1'); op('MUL', d, d, 'T0')
    def cos_part(d):                # d = r^2 C(r^2)
        horner(d, 'KC', 10, 'T1'); op('MUL', d, d, 'T1')
    if kind in ('sin', 'cos'):
        # negative results: sin for q mod 4 = 2, 3; cos for q mod 4 = 1, 2
        if kind == 'sin':
            bq(2, 0, p + 'pos')
        else:
            bq(3, 0, p + 'pos'); bq(3, 3, p + 'pos')
        setx(X_NEGF)
        lab(p + 'pos')
        bq(1, 1 if kind == 'sin' else 0, p + 'c')
        sin_part('T2'); fin('ADD', 'T7', 'T0', 'T2'); jmp(p + 'sgn')
        lab(p + 'c')
        cos_part('T2'); fin('ADD', 'T7', 'ONE', 'T2')
        lab(p + 'sgn')
        ins('MOV', 'T7', 'T7', 'ZERO', 0, 0, 0, 0, M_NEG | 8)      # mode 8: only when NEGF
        end(wr | E_C2CLR)
    elif kind == 'tan':
        # On |r|, by a table (fewer operations than sin / cos, to keep the 486's duration):
        # a = j/32 = floor(32 |r|) / 32 (TTN: tan a, TSC: 1 + tan^2 a), d = |r| - a in [0, 1/32]
        # (exact), t = tan d = d + d^3 T(d^2) (5 terms), and
        #   tan |r| = tan a + t (1 + tan^2 a) / (1 - t tan a)
        # (= (tan a + t) / (1 - t tan a)): the correction is small next to tan a, its roundings
        # weigh little. q odd: cot |r| = 1 / tan |r|. The result is negative when exactly one of
        # r < 0 and q odd holds: NEGF, the final rounding mirrored, then negated.
        bcl('T0', C_NEG, p + 'rneg')
        bq(1, 1, p + 'neg')
        jmp(p + 'sgn0')
        lab(p + 'rneg')
        bq(1, 1, p + 'sgn0')
        lab(p + 'neg')
        setx(X_NEGF)
        lab(p + 'sgn0')
        mov('T1', 'T0', M_ABS)                                      # |r|
        op('MUL', 'T2', 'T1', 'THIRTYTWO')
        op('SUB', 'T2', 'T2', 'HALF')
        op('RNDINT', 'T2', 'T2')                                    # j (j - 1 at an integer: d = 1/32)
        op('TOI16', 'J', 'T2')
        op('MUL', 'T2', 'T2', 'THIRTYSECOND')                       # a = j/32
        op('SUB', 'T3', 'T1', 'T2')                                 # d
        op('MUL', 'T4', 'T3', 'T3')                                 # d^2
        horner('T5', 'KT', 5, 'T4'); op('MUL', 'T5', 'T5', 'T4'); op('MUL', 'T5', 'T5', 'T3')   # d^3 T(d^2)
        bcl('T2', C_ZERO, p + 'j0')
        op('ADD', 'T6', 'T3', 'T5')                                 # t = tan d
        op('MUL', 'T4', 'TTN0', 'T6', aj=1)
        op('SUB', 'T4', 'ONE', 'T4')                                # 1 - t tan a
        op('MUL', 'T5', 'TSC0', 'T6', aj=1)                         # t (1 + tan^2 a)
        op('DIV', 'T5', 'T5', 'T4')
        bq(1, 1, p + 'cot')
        fin('ADD', 'T7', 'TTN0', 'T5', aj=1); jmp(p + 'one')        # tan |r|
        lab(p + 'cot')
        op('ADD', 'T7', 'TTN0', 'T5', aj=1)
        fin('DIV', 'T7', 'ONE', 'T7'); jmp(p + 'one')               # cot |r|
        lab(p + 'j0')
        bq(1, 1, p + 'cot0')
        fin('ADD', 'T7', 'T3', 'T5'); jmp(p + 'one')                # j = 0: tan d
        lab(p + 'cot0')
        op('ADD', 'T6', 'T3', 'T5')
        fin('DIV', 'T7', 'ONE', 'T6')                               # j = 0: cot d
        lab(p + 'one')
        ins('MOV', 'T7', 'T7', 'ZERO', 0, 0, 0, 0, M_NEG | 8)       # negated when NEGF
        mov('T6', 'ONE')
        end(wr | E_C2CLR)
    else:
        # sin to T7, cos to T6, each with its own final rounding (C1: the last, cos)
        bq(2, 0, p + 's1')
        setx(X_NEGF)                                                # sin < 0 for q mod 4 = 2, 3
        lab(p + 's1')
        bq(1, 1, p + 'sodd')
        sin_part('T2'); fin('ADD', 'T7', 'T0', 'T2'); jmp(p + 's2')
        lab(p + 'sodd')
        cos_part('T2'); fin('ADD', 'T7', 'ONE', 'T2')
        lab(p + 's2')
        ins('MOV', 'T7', 'T7', 'ZERO', 0, 0, 0, 0, M_NEG | 8)
        setx(X_NEGF | 512)                                          # NEGF = 0
        bq(3, 0, p + 'c1'); bq(3, 3, p + 'c1')
        setx(X_NEGF)                                                # cos < 0 for q mod 4 = 1, 2
        lab(p + 'c1')
        bq(1, 1, p + 'codd')
        cos_part('T2'); fin('ADD', 'T6', 'ONE', 'T2'); jmp(p + 'c2')
        lab(p + 'codd')
        sin_part('T2'); fin('ADD', 'T6', 'T0', 'T2')
        lab(p + 'c2')
        ins('MOV', 'T6', 'T6', 'ZERO', 0, 0, 0, 0, M_NEG | 8)
        end(wr | E_C2CLR)
    lab(p + 'nan')
    op('ADD', 'T7', 'ST0', 'ZERO', fl=1)                            # quiets, IE for a signaling NaN
    mov('T6', 'T7')
    end((E_ST0 if kind in ('sin', 'cos') else E_SINCOS) | E_C2CLR)
    lab(p + 'inv')
    setx(X_IE); mov('T7', 'INDEF'); mov('T6', 'INDEF')
    end((E_ST0 if kind in ('sin', 'cos') else E_SINCOS) | E_C2CLR)
    lab(p + 'zero')
    mov('T7', 'ONE' if kind == 'cos' else 'ST0')
    mov('T6', 'ONE')
    end(wr | E_C2CLR)
    lab(p + 'den')
    setx(X_DE)
    if kind == 'cos':
        fin('SUB', 'T7', 'ONE', 'TINY')                             # cos = 1 - tiny, rounded with RC
    else:
        # sin, tan of a denormal: itself (a pseudo-denormal comes out normalized, exponent 1);
        # PE, and UE when the result is a denormal; UE unmasked: the wrapped value (a real x87)
        fin('ADD', 'T7', 'ST0', 'ZERO')
        setx(X_PE)
        bcl('T7', C_NORM, p + 'dn')
        setx(X_UE)
        lab(p + 'dn')
    if kind == 'sincos':
        fin('SUB', 'T6', 'ONE', 'TINY')
    else:
        mov('T6', 'ONE')
    end(wr | E_C2CLR)
    lab(p + 'big')
    setx(X_C2SET)
    end(E_NONE)
    lab(p + 'tiny')
    # |x| < 2^-32: sin x = x (1 - 2^-70), tan x = x (1 + 2^-70), cos x = 1 - 2^-100, rounded
    # with RC (the same rounding as the true values: their next terms are below 2^-64)
    if kind in ('sin', 'sincos'):
        op('MUL', 'T2', 'ST0', 'KTN'); fin('ADD', 'T7', 'ST0', 'T2')
    elif kind == 'tan':
        op('MUL', 'T2', 'ST0', 'KTP'); fin('ADD', 'T7', 'ST0', 'T2')
    else:
        fin('ADD', 'T7', 'ONE', 'MTINY')
    if kind == 'sincos':
        fin('ADD', 'T6', 'ONE', 'MTINY')
    else:
        mov('T6', 'ONE')
    end(wr | E_C2CLR)

trig('FSIN', 'sin')
trig('FCOS', 'cos')
trig('FSINCOS', 'sincos')
trig('FPTAN', 'tan')

# ---- FPATAN: ST(1) = atan(ST(1) / ST(0)) in the quadrant of (x, y), pop ----------------------
def atan_t(p):
    """atan(T2), T2 in [0, 1]: j = round(8 t) (T3 = j/8), d = (t - j/8) / (1 + t j/8) (T4),
    the correction d^3 A(d^2) (T6); the caller adds d and atan(j/8)"""
    op('MUL', 'T3', 'T2', 'EIGHT')
    op('RNDINT', 'T3', 'T3')
    op('TOI16', 'J', 'T3')
    op('MUL', 'T3', 'T3', 'EIGHTH')
    op('SUB', 'T4', 'T2', 'T3')
    op('MUL', 'T5', 'T2', 'T3')
    op('ADD', 'T5', 'T5', 'ONE')
    op('DIV', 'T4', 'T4', 'T5')
    op('MUL', 'T5', 'T4', 'T4')
    horner('T6', 'KA', 9, 'T5'); op('MUL', 'T6', 'T6', 'T5'); op('MUL', 'T6', 'T6', 'T4')

ENTRY['FPATAN'] = len(CODE)
p = 'PATAN_'
bcl('ST0', C_NAN, p + 'nan')
bcl('ST1', C_NAN, p + 'nan')
bcl('ST0', C_UNSUP, p + 'inv')
bcl('ST1', C_UNSUP, p + 'inv')
bcl('ST0', C_DEN, p + 'dx')
lab(p + 'dx2')
bcl('ST1', C_DEN, p + 'dy')
lab(p + 'dy2')
bcl('ST1', C_NEG, p + 'yn')
lab(p + 'yn2')
bcl('ST1', C_INF, p + 'yinf')
bcl('ST0', C_INF, p + 'xinf')
bcl('ST1', C_ZERO, p + 'yzero')
bcl('ST0', C_ZERO, p + 'pio2')
mov('T0', 'ST1', M_ABS)
mov('T1', 'ST0', M_ABS)
setx(X_PE)                                                          # inexact
op('CMP', '-', 'T0', 'T1')
bcmp(GT, p + 'swap')
op('DIV', 'T2', 'T0', 'T1')                                         # t = |y| / |x| <= 1
bcl('ST0', C_NEG, p + 'q2')
op('CMP', '-', 'T2', 'TWOM32')
bcmp(LT, p + 'ttiny')
atan_t(p)
bcl('T3', C_ZERO, p + 'j0')
op('ADD', 'T6', 'T4', 'T6')
fin('ADD', 'T7', 'TAT0', 'T6', aj=1)                                # atan(j/8) + d + ..., RC
jmp(p + 'sgn')
lab(p + 'j0')
fin('ADD', 'T7', 'T4', 'T6')                                        # j = 0: d + ..., RC
jmp(p + 'sgn')
lab(p + 'ttiny')
# t < 2^-32: atan t = t (the next term is below 2^-64), so the quotient itself, rounded
# once with RC and the masks of the control word (UE unmasked: wrapped, full precision)
fin('DIV', 'T7', 'T0', 'T1')
bcl('T7', C_DEN | C_ZERO, p + 'tue')                                # a tiny result: UE
jmp(p + 'sgn')
lab(p + 'tue')
setx(X_UE)
jmp(p + 'sgn')
lab(p + 'q2')
atan_t(p)
op('ADD', 'T6', 'T4', 'T6')
ins('ADD', 'T7', 'TAT0', 'T6', 1, 0, 0, 0, 0)
op('SUB', 'T7', 'PI', 'T7')
fin('ADD', 'T7', 'T7', 'PIL')                                       # pi - a
jmp(p + 'sgn')
lab(p + 'swap')
op('DIV', 'T2', 'T1', 'T0')                                         # t = |x| / |y| < 1
atan_t(p)
op('ADD', 'T6', 'T4', 'T6')
ins('ADD', 'T7', 'TAT0', 'T6', 1, 0, 0, 0, 0)
bcl('ST0', C_NEG, p + 'q3')
op('SUB', 'T7', 'PIO2', 'T7')
fin('ADD', 'T7', 'T7', 'PIO2L')                                     # pi/2 - a
jmp(p + 'sgn')
lab(p + 'q3')
op('ADD', 'T7', 'PIO2', 'T7')
fin('ADD', 'T7', 'T7', 'PIO2L')                                     # pi/2 + a
lab(p + 'sgn')
ins('MOV', 'T7', 'T7', 'ZERO', 0, 0, 0, 0, M_NEG | 8)
end(E_ST1POP)
lab(p + 'nan')
op('ADD', 'T7', 'ST1', 'ST0', fl=1)                                 # the x87 NaN rules
end(E_ST1POP)
lab(p + 'inv')
setx(X_IE); mov('T7', 'INDEF')
end(E_ST1POP)
lab(p + 'dx')
setx(X_DE); jmp(p + 'dx2')
lab(p + 'dy')
setx(X_DE); jmp(p + 'dy2')
lab(p + 'yn')
setx(X_NEGF); jmp(p + 'yn2')
lab(p + 'yinf')
bcl('ST0', C_INF, p + 'yx')
lab(p + 'pio2')
fin('ADD', 'T7', 'PIO2', 'PIO2L')                                   # x finite, y infinite; x = 0
jmp(p + 'sgn')
lab(p + 'yx')
bcl('ST0', C_NEG, p + 'y3')
fin('ADD', 'T7', 'PIO4', 'PIO4L')
jmp(p + 'sgn')
lab(p + 'y3')
fin('ADD', 'T7', 'PI3O4', 'PI3O4L')
jmp(p + 'sgn')
lab(p + 'xinf')
lab(p + 'yzero')
# x infinite (y finite), or y = 0: x positive (+0 included): 0, x negative (-0 included): pi
bcl('ST0', C_NEG, p + 'pi')
mov('T7', 'ZERO')
jmp(p + 'sgn')
lab(p + 'pi')
fin('ADD', 'T7', 'PI', 'PIL')
jmp(p + 'sgn')

# ---- F2XM1: ST(0) = 2^ST(0) - 1 --------------------------------------------------------------
ENTRY['F2XM1'] = len(CODE)
p = 'F2XM1_'
bcl('ST0', C_NAN, p + 'nan')
bcl('ST0', C_UNSUP, p + 'inv')
bcl('ST0', C_ZERO, p + 'same')
bcl('ST0', C_INF, p + 'inf')
bcl('ST0', C_DEN, p + 'den')
lab(p + 'go')
mov('T0', 'ST0', M_ABS)
op('CMP', '-', 'T0', 'ONE')
bcmp(GT, p + 'out')
setx(X_PE)                                                          # always (a real x87: even 2^1 - 1)
# j = round(8x), f = x - j/8; 2^f - 1 = f E(f); 2^(j/8) (2^f - 1) + (2^(j/8) - 1)
op('MUL', 'T1', 'ST0', 'EIGHT')
op('RNDINT', 'T1', 'T1')
op('TOI16', 'J', 'T1')
op('MUL', 'T1', 'T1', 'EIGHTH')
op('SUB', 'T2', 'ST0', 'T1')
horner('T3', 'KE', 11, 'T2')
bcl('T1', C_ZERO, p + 'j0')
setj_add(8)
op('MUL', 'T3', 'T3', 'T2')
op('MUL', 'T4', 'TEX0', 'T3', aj=1)
fin('ADD', 'T7', 'T4', 'TEM0', bj=1)
end(E_ST0)
lab(p + 'j0')
fin('MUL', 'T7', 'T3', 'T2')                                        # j = 0: f E(f), RC
tiny_ue(p, E_ST0)
lab(p + 'out')
setx(X_PE)                                                          # |x| > 1: unchanged, PE (real x87)
end(E_NONE)
lab(p + 'nan')
op('ADD', 'T7', 'ST0', 'ZERO', fl=1)
end(E_ST0)
lab(p + 'inv')
setx(X_IE); mov('T7', 'INDEF')
end(E_ST0)
lab(p + 'same')
mov('T7', 'ST0')
end(E_ST0)
lab(p + 'inf')
bcl('ST0', C_NEG, p + 'm1')
mov('T7', 'ST0')
end(E_ST0)
lab(p + 'm1')
mov('T7', 'M1')
end(E_ST0)
lab(p + 'den')
setx(X_DE)
jmp(p + 'go')

# ---- FYL2X, FYL2XP1 ----------------------------------------------------------------------------
def log2_of_m(m, e):
    """T7 = log2(m) + e, m (T-register) in [0.70, 1.42], e (T-register) or None: c = 1 + j/16,
    j = round(16 (m - 1)), d = (m - c) / c, log2(c) + d L(d)"""
    op('SUB', 'T2', m, 'ONE')
    op('MUL', 'T3', 'T2', 'SIXTEEN')
    op('RNDINT', 'T3', 'T3')
    op('TOI16', 'J', 'T3')
    op('MUL', 'T3', 'T3', 'SIXTEENTH')
    op('SUB', 'T4', 'T2', 'T3')
    op('ADD', 'T5', 'T3', 'ONE')
    op('DIV', 'T4', 'T4', 'T5')
    horner('T6', 'KL', 13, 'T4')
    op('MUL', 'T6', 'T6', 'T4')
    setj_add(6)
    op('ADD', 'T7', 'TLG0', 'T6', aj=1)
    if e:
        op('ADD', 'T7', e, 'T7')

def log2_x(src):
    """T7 = log2(src), src positive finite: XTRACT, m <= sqrt 2. PE always (a real x87 sets it
    even for a power of 2)"""
    tag = '%s_%d' % (src, len(CODE))
    op('XTRACT', 'T0', src)
    setx(X_PE)
    op('CMP', '-', 'T0', 'SQRT2')
    bcmp(LT | EQ, tag + 'ok')
    op('MUL', 'T0', 'T0', 'HALF')
    setj_add(1)
    lab(tag + 'ok')
    ins('FROMJ', 'T1')
    log2_of_m('T0', 'T1')

ENTRY['FYL2X'] = len(CODE)
p = 'YL2X_'
bcl('ST0', C_NAN, p + 'nan')
bcl('ST1', C_NAN, p + 'nan')
bcl('ST0', C_UNSUP, p + 'inv')
bcl('ST1', C_UNSUP, p + 'inv')
bcl('ST0', C_ZERO, p + 'xzero')                                     # +-0, not a negative operand; ZE goes before DE (y a denormal)
bcl('ST0', C_NEG, p + 'inv')                                        # log of a negative: IE, no DE
bcl('ST0', C_DEN, p + 'dx')
lab(p + 'dx2')
bcl('ST1', C_DEN, p + 'dy')
lab(p + 'dy2')
bcl('ST0', C_INF, p + 'xinf')
bcl('ST1', C_INF, p + 'yinf')
bcl('ST1', C_ZERO, p + 'yzero')
op('CMP', '-', 'ST0', 'ONE')
bcmp(EQ, p + 'one')                                                 # y log2(1): exact, no PE
log2_x('ST0')
fin('MUL', 'T7', 'ST1', 'T7')
tiny_ue(p, E_ST1POP)
lab(p + 'one')
op('MUL', 'T7', 'ST1', 'ZERO')                                      # +-0, the sign of y
end(E_ST1POP)
lab(p + 'nan')
op('ADD', 'T7', 'ST1', 'ST0', fl=1)
end(E_ST1POP)
lab(p + 'inv')
setx(X_IE); mov('T7', 'INDEF')
end(E_ST1POP)
lab(p + 'dx')
setx(X_DE); jmp(p + 'dx2')
lab(p + 'dy')
setx(X_DE); jmp(p + 'dy2')
lab(p + 'xzero')
bcl('ST1', C_ZERO, p + 'inv')                                       # 0 x log2(0)
bcl('ST1', C_INF, p + 'xzi')                                        # inf x log2(0): exact, no ZE (that is for a finite y)
setx(X_ZE)
lab(p + 'xzi')
mov('T7', 'NINF', M_SIGNB | 16, 'ST1')                              # -inf, sign flipped by y < 0
end(E_ST1POP)
lab(p + 'xinf')
bcl('ST1', C_ZERO, p + 'inv')                                       # 0 x log2(inf)
mov('T7', 'PINF', M_SIGNB, 'ST1')
end(E_ST1POP)
lab(p + 'yinf')
op('CMP', '-', 'ST0', 'ONE')
bcmp(EQ, p + 'inv')                                                 # inf x log2(1)
bcmp(GT, p + 'ypos')
mov('T7', 'ST1', M_NEG)
end(E_ST1POP)
lab(p + 'ypos')
mov('T7', 'ST1')
end(E_ST1POP)
lab(p + 'yzero')
op('CMP', '-', 'ST0', 'ONE')
bcmp(LT, p + 'yzn')
mov('T7', 'ST1')
end(E_ST1POP)
lab(p + 'yzn')
mov('T7', 'ST1', M_NEG)
end(E_ST1POP)

ENTRY['FYL2XP1'] = len(CODE)
p = 'YL2XP1_'
bcl('ST0', C_NAN, p + 'nan')
bcl('ST1', C_NAN, p + 'nan')
bcl('ST0', C_UNSUP, p + 'inv')
bcl('ST1', C_UNSUP, p + 'inv')
bcl('ST0', C_DEN, p + 'dx')
lab(p + 'dx2')
bcl('ST1', C_DEN, p + 'dy')
lab(p + 'dy2')
bcl('ST0', C_ZERO, p + 'xzero')
bcl('ST0', C_INF, p + 'xinf')
bcl('ST1', C_INF, p + 'yinf')
bcl('ST1', C_ZERO, p + 'yzero')                                     # 0 x log2(1 + x): exact, any x
mov('T0', 'ST0', M_ABS)
op('CMP', '-', 'T0', 'LIMP1')
bcmp(GT, p + 'wide')
setx(X_PE)                                                          # log2(1 + x) irrational here
op('CMP', '-', 'T0', 'TWOM64')
bcmp(LT, p + 'vtiny')
# 1 + x = c (1 + d): j = round(16 x), d = (x - j/16) / (1 + j/16)
op('MUL', 'T3', 'ST0', 'SIXTEEN')
op('RNDINT', 'T3', 'T3')
op('TOI16', 'J', 'T3')
op('MUL', 'T3', 'T3', 'SIXTEENTH')
op('SUB', 'T4', 'ST0', 'T3')
op('ADD', 'T5', 'T3', 'ONE')
op('DIV', 'T4', 'T4', 'T5')
horner('T6', 'KL', 13, 'T4')
op('MUL', 'T6', 'T6', 'T4')
setj_add(6)
op('ADD', 'T7', 'TLG0', 'T6', aj=1)
lab(p + 'mul')
fin('MUL', 'T7', 'ST1', 'T7')
tiny_ue(p, E_ST1POP)
lab(p + 'yzero')
op('MUL', 'T7', 'ST0', 'ST1')                                       # +-0: the sign of x xor y
end(E_ST1POP)
lab(p + 'vtiny')
# |x| < 2^-64: log2(1 + x) = x / ln 2 (the next term is below 2^-64): (x / ln 2) y, the last
# product with y exact (UE unmasked: wrapped, full precision); x / ln 2 of a normal x is normal.
# A denormal x would lose bits there: (y / (2 ln 2)) (2 x), with 2 x exact.
bcl('ST0', C_DEN, p + 'vden')
op('MUL', 'T6', 'ST0', 'KL0')
fin('MUL', 'T7', 'T6', 'ST1')
jmp(p + 'vend')
lab(p + 'vden')
bcl('ST1', C_DEN, p + 'vdd')
op('MUL', 'T6', 'ST1', 'KL0H')                                      # (P2i Lab, fylbig) y / (2 ln 2): y / ln 2 goes beyond the largest number for |y| >= 2^16384 ln 2
op('ADD', 'T5', 'ST0', 'ST0')                                       # 2 x, exact
fin('MUL', 'T7', 'T6', 'T5')
lab(p + 'vend')
tiny_ue(p + 'v', E_ST1POP)
lab(p + 'vdd')                                                      # both denormal: 2^64 x is exact and normal; the scale goes out of a wrapped result again
op('DIV', 'T6', 'ST0', 'TWOM64')
op('MUL', 'T6', 'T6', 'KL0')
fin('MUL', 'T7', 'T6', 'ST1')
bcl('T7', C_DEN | C_ZERO, p + 'vend')                               # UE masked: 0 or one unit, right as it is
op('MUL', 'T7', 'T7', 'TWOM64')
jmp(p + 'vend')
lab(p + 'wide')
# outside the documented range (a real x87 still computes): log2 of the rounded 1 + x; for
# x <= -1 a real x87 returns x itself, with PE (no IE)
op('ADD', 'T1', 'ST0', 'ONE', fl=2)                                 # PE when 1 + x rounds
bcl('T1', C_ZERO | C_NEG, p + 'out')
log2_x('T1')
jmp(p + 'mul')
lab(p + 'out')
setx(X_PE)
mov('T7', 'ST0')
end(E_ST1POP)
lab(p + 'nan')
op('ADD', 'T7', 'ST1', 'ST0', fl=1)
end(E_ST1POP)
lab(p + 'inv')
setx(X_IE); mov('T7', 'INDEF')
end(E_ST1POP)
lab(p + 'dx')
setx(X_DE); jmp(p + 'dx2')
lab(p + 'dy')
setx(X_DE); jmp(p + 'dy2')
lab(p + 'xzero')
bcl('ST1', C_INF, p + 'inv')
op('MUL', 'T7', 'ST0', 'ST1')                                       # +-0 x y: the sign rule, exact
end(E_ST1POP)
lab(p + 'xinf')
bcl('ST0', C_NEG, p + 'inv')
bcl('ST1', C_ZERO, p + 'inv')
mov('T7', 'PINF', M_SIGNB, 'ST1')
end(E_ST1POP)
lab(p + 'yinf')
bcl('ST0', C_NEG, p + 'yneg')
mov('T7', 'ST1')
end(E_ST1POP)
lab(p + 'yneg')
mov('T7', 'ST1', M_NEG)
end(E_ST1POP)

# ------------------------------------------------------------------ resolve and encode

def addr(x):
    if isinstance(x, int): return x
    if x in REG: return REG[x]
    return CONST[x][0]

def resolve():
    words = []
    for (o, a, b, d, aj, bj, fl, rc, imm) in CODE:
        immv = LABELS[imm[1]] if isinstance(imm, tuple) else imm
        bv = b if o in ('BCL', 'BCMP', 'BQ') else addr(b)
        words.append((OPS[o] << 35) | (addr(a) << 27) | ((bv & 0xFF) << 19) | (DST[d] << 15) | (aj << 14) |
                     (bj << 13) | (fl << 11) | (rc << 10) | (immv & 0x3FF))
    return words

def enc80(v):
    if v == 'INDEF': return (0xFFFF, 0xC000000000000000)
    if v == 'PINF': return (0x7FFF, 0x8000000000000000)
    if v == 'NINF': return (0xFFFF, 0x8000000000000000)
    return T.to80(v) if v != 0 else (0, 0)

def emit(outdir):
    words = resolve()
    with open(outdir + '/fpu_ucode.vh', 'w', newline='\n') as f:
        f.write('// generated by fpu_micro.py: micro-ROM of the transcendental instructions\n')
        for k, v in ENTRY.items():
            f.write('localparam [9:0] UC_%s = 10\'d%d;\n' % (k, v))
        f.write('always @(posedge clk) begin\n    case (upc)\n')
        for i, w in enumerate(words):
            f.write('    10\'d%d: uw <= 40\'h%010X;\n' % (i, w))
        f.write('    default: uw <= 40\'h%010X;\n    endcase\nend\n' % ((OPS['END'] << 35) | E_NONE))
    # the constants, from address 16 of the register file: an include with an initial block
    # (no file path to resolve, in Quartus or Verilator)
    with open(outdir + '/fpu_const.vh', 'w', newline='\n') as f:
        f.write('// generated by fpu_micro.py: constants of the microcode, register file addresses 16 and up\n')
        f.write('initial begin\n')
        for k, name in enumerate(ORDER):
            se, m = enc80(cval(name))
            f.write('    regs[%d] = 80\'h%04X%016X;   // %s\n' % (16 + k, se, m, name))
        f.write('end\n')
    print('micro-words %d, constants %d, entries %s' % (len(words), len(ORDER), ENTRY))

def listing():
    inv = {}
    for k, v in LABELS.items(): inv.setdefault(v, []).append(k)
    for i, c in enumerate(CODE):
        for l in inv.get(i, []): print('%s:' % l)
        print('  %4d  %s' % (i, c))

# ------------------------------------------------------------------ simulator (exact)

class V:
    """an 80-bit encoding (se, m)"""
    def __init__(self, se, m): self.se, self.m = se & 0xFFFF, m
    def kind(self):
        e = self.se & 0x7FFF
        if e == 0x7FFF:
            if not self.m >> 63: return C_UNSUP
            if (self.m & ((1 << 63) - 1)) == 0: return C_INF
            return C_QNAN if (self.m >> 62) & 1 else C_SNAN
        if e and not self.m >> 63: return C_UNSUP
        if self.m == 0: return C_ZERO
        if e == 0: return C_DEN
        return C_NORM
    def cls(self): return self.kind() | (C_NEG if self.se & 0x8000 else 0)
    def val(self): return T.from80(self.se, self.m)
    def __repr__(self): return '%04X:%016X' % (self.se, self.m)

def vof(x, neg_zero=False):
    if x == 0: return V(0x8000 if neg_zero else 0, 0)
    return V(*T.to80(x))

MIRROR = {0: 0, 1: 2, 2: 1, 3: 3}

def sim(name, st0, st1, rc=0):
    """the program of name on ST(0) = st0, ST(1) = st1 (V) with the control word's RC;
    returns dict(pattern, t7, t6, exc, rf, c1, c2)"""
    ram = {ad: V(*enc80(v)) for nm, (ad, v) in CONST.items()}
    ram[0], ram[1] = st0, st1
    words = resolve()
    pc = ENTRY[name]
    J = Q = cmpr = exc = rf = c1 = negf = 0
    c2 = None
    for _ in range(5000):
        w = words[pc]
        o = OPNAME[w >> 35]; a = (w >> 27) & 0xFF; b = (w >> 19) & 0xFF; d = (w >> 15) & 0xF
        aj = (w >> 14) & 1; bj = (w >> 13) & 1; fl = (w >> 11) & 3; rcb = (w >> 10) & 1; imm = w & 0x3FF
        if aj: a = (a + J) & 0xFF
        if bj: b = (b + J) & 0xFF
        pc += 1
        r = (MIRROR[rc] if negf else rc) if rcb else 0
        A, B = ram.get(a), ram.get(b)
        if o in ('ADD', 'SUB', 'MUL', 'DIV'):
            ka, kb = A.kind(), B.kind()
            fh = 0
            if (ka | kb) & C_NAN:
                fh |= X_IE if (ka | kb) & C_SNAN else 0
                if ka & C_NAN and kb & C_NAN:
                    ma, mb = A.m | (1 << 62), B.m | (1 << 62)
                    if ka & C_SNAN != kb & C_SNAN:
                        pick = B if ka & C_SNAN else A
                    else:
                        pick = A if ma > mb or (ma == mb and not A.se & 0x8000) else B
                else:
                    pick = A if ka & C_NAN else B
                res = V(pick.se, pick.m | (1 << 62))
            else:
                assert not (ka | kb) & (C_INF | C_UNSUP), (name, pc - 1, o, A, B)
                av, bv = A.val(), B.val()
                x = {'ADD': av + bv, 'SUB': av - bv, 'MUL': av * bv, 'DIV': av / bv if bv else None}[o]
                xr = rnd64(x, r)
                if xr != x: fh |= X_PE
                if x == 0:
                    if o == 'MUL': neg = bool((A.se ^ B.se) & 0x8000)
                    elif o == 'ADD': neg = bool(A.se & B.se & 0x8000) if (av == 0 and bv == 0) else (r == 1)
                    elif o == 'SUB': neg = bool(A.se & ~B.se & 0x8000) if (av == 0 and bv == 0) else (r == 1)
                    else: neg = bool((A.se ^ B.se) & 0x8000)
                    res = V(0x8000 if neg else 0, 0)
                else:
                    res = vof(xr)
                if fl & 2:
                    c1 = 1 if abs(xr) > abs(x) else 0
            if fl & 1: exc |= fh & (X_IE | X_DE | X_ZE)
            if fl & 2: rf |= fh & (X_PE | X_UE)
            if d < 8: ram[8 + d] = res
        elif o == 'CMP':
            av, bv = A.val(), B.val()
            cmpr = LT if av < bv else EQ if av == bv else GT
        elif o == 'RNDINT':
            av = A.val()
            n = round(av) if r == 0 else (av.__floor__() if r == 1 else av.__ceil__() if r == 2 else int(av))
            ram[8 + d] = vof(F(n), bool(A.se & 0x8000))
        elif o == 'TOI16':
            J = int(A.val())
        elif o == 'XTRACT':
            av = A.val()
            e = av.numerator.bit_length() - av.denominator.bit_length()
            if F(2) ** e > abs(av): e -= 1
            J = e
            ram[8 + d] = vof(rnd64(av / F(2) ** e))
        elif o == 'FROMJ':
            ram[8 + d] = vof(F(J))
        elif o == 'TRED':
            M = F(int('C90FDAA22168C234C', 16), 1 << 67)
            av = A.val()
            q = round(av / M)
            Q = q % 8
            ram[8 + d] = vof(rnd64(av - q * M), bool(A.se & 0x8000))
        elif o == 'MOV':
            mode = imm
            if mode & 8 and not negf:
                res = A
            elif mode & 7 == M_COPY: res = A
            elif mode & 7 == M_NEG: res = V(A.se ^ 0x8000, A.m)
            elif mode & 7 == M_ABS: res = V(A.se & 0x7FFF, A.m)
            else:
                s = B.se & 0x8000
                if mode & 16: s ^= 0x8000
                res = V((A.se & 0x7FFF) | s, A.m)
            ram[8 + d] = res
        elif o == 'JMP':
            pc = imm
        elif o == 'BCL':
            if A.cls() & b: pc = imm
        elif o == 'BCMP':
            if cmpr & b: pc = imm
        elif o == 'BQ':
            if (Q & b & 0xF) == (b >> 4): pc = imm
        elif o == 'SETJ':
            v = imm & 0x1FF
            v = v - 0x200 if v & 0x100 else v
            J = J + v if imm & 0x200 else v
        elif o == 'SETX':
            exc |= imm & (X_IE | X_DE | X_ZE)
            rf |= imm & (X_PE | X_UE)
            if imm & X_C2SET: c2 = 1
            if imm & X_NEGF: negf = 0 if imm & 512 else 1
        elif o == 'END':
            if imm & E_C2CLR: c2 = 0
            return dict(pattern=imm & 7, t7=ram.get(15), t6=ram.get(14), exc=exc, rf=rf, c1=c1, c2=c2)
    raise RuntimeError('no END')

def test(n, seed):
    import random
    R = random.Random(seed)
    def v(x):
        x = rnd64(x)
        return vof(x)
    worst = {}
    def rec(k, got, ref, *arg):
        u = T.ulps(got, ref)
        if k not in worst or u > worst[k][0]:
            worst[k] = (u,) + tuple(float(a) for a in arg)
    M = F(int('C90FDAA22168C234C', 16), 1 << 67)
    for i in range(n):
        rc = R.randint(0, 3) if R.random() < 0.3 else 0
        x = rnd64(F(R.randint(-10 ** 9, 10 ** 9), 10 ** 8))
        if R.random() < 0.2:
            x = rnd64(x * F(2) ** R.randint(-60, 40))
        if x:
            q = round(x / M); xr = x - q * M + (q % 4) * (T.PI / 2)
            s, c = T.ref_sin(xr), T.ref_cos(xr)
            rec('FSIN', sim('FSIN', v(x), v(1), rc)['t7'].val(), s, x)
            rec('FCOS', sim('FCOS', v(x), v(1), rc)['t7'].val(), c, x)
            o = sim('FSINCOS', v(x), v(1), rc)
            rec('FSINCOS.s', o['t7'].val(), s, x); rec('FSINCOS.c', o['t6'].val(), c, x)
            if c:
                rec('FPTAN', sim('FPTAN', v(x), v(1), rc)['t7'].val(), s / c, x)
        y = rnd64(F(R.randint(-10 ** 9, 10 ** 9), 10 ** 8))
        if R.random() < 0.2:
            y = rnd64(y * F(2) ** R.randint(-60, 40))
        if y and x:
            ref = T.ref_atan(F(y) / F(x))
            if x < 0: ref = ref + T.PI if y > 0 else ref - T.PI
            rec('FPATAN', sim('FPATAN', v(x), v(y), rc)['t7'].val(), ref, y, x)
        t = rnd64(F(R.randint(-10 ** 9, 10 ** 9), 10 ** 9))
        if R.random() < 0.2:
            t = rnd64(t * F(2) ** -R.randint(1, 60))
        if t:
            rec('F2XM1', sim('F2XM1', v(t), v(1), rc)['t7'].val(), T.ref_exp2m1(t), t)
        xl = rnd64(F(R.randint(1, 10 ** 12), 10 ** R.randint(1, 12)))
        if R.random() < 0.2:
            xl = rnd64(1 + F(R.randint(-10 ** 6, 10 ** 6), 10 ** R.randint(8, 18)))
        yy = y or F(1)
        if xl != 1:
            rec('FYL2X', sim('FYL2X', v(xl), v(yy), rc)['t7'].val(), yy * T.ref_log2(xl), xl)
        xp = rnd64(F(R.randint(-29 * 10 ** 7, 29 * 10 ** 7), 10 ** 9))
        if R.random() < 0.2:
            xp = rnd64(xp * F(2) ** -R.randint(1, 60))
        if R.random() < 0.1:
            xp = rnd64(F(R.randint(-9 * 10 ** 8, 3 * 10 ** 9), 10 ** 9))
        if xp and xp > -1:
            rec('FYL2XP1', sim('FYL2XP1', v(xp), v(yy), rc)['t7'].val(), yy * T.ref_log2(1 + xp), xp)
    for k, w in sorted(worst.items()):
        print('%-10s worst %.3f ulp at %s' % (k, w[0], w[1:]))

if __name__ == '__main__':
    if sys.argv[1] == 'emit':
        emit(sys.argv[2])
    elif sys.argv[1] == 'list':
        listing()
    else:
        test(int(sys.argv[2]), int(sys.argv[3]) if len(sys.argv) > 3 else 1)
