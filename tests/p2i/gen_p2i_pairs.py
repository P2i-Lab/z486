# gen_p2i_pairs.py BITS(32|16) SEED CASES OUT.asm SEENFILE : as gen_p2i_lduse.py (sequences of ten instructions, spaced out, back to back and half spaced), with more forms,
# and over several programs every pair of forms: SEENFILE holds the pairs that have followed one another so far
import sys, random
import os, json
BITS, SEED, NC, OUT, SEENF = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], sys.argv[5]      # SEENF: the pairs seen so far (read and written)
TGT = False; NAME = 'p2i_pairs' + ('16' if BITS == 16 else '')
rnd = random.Random(SEED * 1000003 + BITS + (7777 if TGT else 0)); M = 0xFFFFFFFF; W = BITS == 32; NS = 4 if W else 2; LEN = 2 if TGT else 10
ALL = ['eax', 'ebx', 'ecx', 'edx', 'esi', 'edi', 'ebp']; BYT = ['eax', 'ebx', 'ecx', 'edx']; SN = {1: 'byte', 2: 'word', 4: 'dword'}
def nm(r, s, hi=False): return r if s == 4 else r[1:] if s == 2 else r[1] + ('h' if hi else 'l')
# the data: a dword at a (32 bits: the linear address; 16 bits: the offset in the segment) holds a * 9E3779B1h, in the last part a pointer into the data
LO, PTR, END = (0x60000, 0x6F000, 0x70000) if W else (0x0000, 0xE000, 0xF000)
def dw(a): return (a * 0x9E3779B1) & M if a < PTR else (LO + ((a * 0x25) & 0x7FFC)) | (0 if W else 0x5A5A0000)
def mem(a, s): return sum(((dw((a + k) & ~3) >> (8 * ((a + k) & 3))) & 0xFF) << (8 * k) for k in range(s))
def sx(v, s): return v - (1 << (8 * s)) if v >> (8 * s - 1) & 1 else v
class No(Exception): pass
class St:
    def __init__(s): s.r = {}; s.cf = None; s.t = []; s.stk = []
    def get(s, r, sz, hi=False):
        v = s.r[r]; return None if v is None else (v >> 8) & 0xFF if hi else v & ((1 << (8 * sz)) - 1)
    def put(s, r, sz, v, hi=False):
        o = s.r[r]
        if sz == 4: s.r[r] = None if v is None else v & M
        elif v is None or o is None: s.r[r] = None
        elif hi: s.r[r] = (o & 0xFFFF00FF) | ((v & 0xFF) << 8)
        else: m = (1 << (8 * sz)) - 1; s.r[r] = (o & ~m & M) | (v & m)
    def free(s, x): return all(abs(x - t) > 12 for t in s.t)
def ok(st, x, store): return LO + 16 <= x < (PTR if store else END) - 16 and st.free(x)
def target(st, s, store):
    for _ in range(50):
        a = rnd.randrange(PTR, END - 16) if not store and rnd.random() < 0.4 else rnd.randrange(LO + 16, PTR - 16)
        a = a if rnd.random() < 0.2 else a & ~(s - 1)
        if ok(st, a, store): return a
    raise No
def ea(st, s, want=None, store=False, idx=False):              # an operand's text and its address, with the register WANT (as the index: IDX)
    if want is not None and st.r[want] is None: raise No
    t = target(st, s, store)
    if want is None and rnd.random() < 0.5: return '[0x%x]' % t, t
    if want is None:
        k = [r for r in ALL if st.r[r] is not None]
        if not k: return '[0x%x]' % t, t
        want = rnd.choice(k); idx = rnd.random() < 0.3
    if W:
        v = st.r[want]; k = [r for r in ALL if st.r[r] is not None]
        if idx:
            sc = rnd.choice([1, 2, 4, 8])
            if rnd.random() < 0.3 and sc > 1: return '[%s*%d+0x%x]' % (want, sc, (t - v * sc) & M), t
            b = rnd.choice(k); u = (st.r[b] + v * sc) & M; return '[%s+%s*%d+0x%x]' % (b, want, sc, (t - u) & M), t
        for d in (0, rnd.randrange(-128, 128)):
            if rnd.random() < 0.8 and ok(st, (v + d) & M, store): return '[%s%+d]' % (want, d) if d else '[%s]' % want, (v + d) & M
        if rnd.random() < 0.6: return '[%s+0x%x]' % (want, (t - v) & M), t
        i = rnd.choice(k); sc = rnd.choice([1, 2, 4, 8]); u = (v + st.r[i] * sc) & M; return '[%s+%s*%d+0x%x]' % (want, i, sc, (t - u) & M), t
    fm = [f for f in (('ebx', 'esi'), ('ebx', 'edi'), ('ebp', 'esi'), ('ebp', 'edi'), ('esi',), ('edi',), ('ebp',), ('ebx',)) if want in f and all(st.r[r] is not None for r in f)]
    if not fm: raise No
    f = rnd.choice(fm); v = sum(st.r[r] for r in f) & 0xFFFF; x = '+'.join(r[1:] for r in f)
    for d in (0, rnd.randrange(-128, 128)):
        if rnd.random() < 0.8 and ok(st, (v + d) & 0xFFFF, store): return '[%s%+d]' % (x, d) if d else '[%s]' % x, (v + d) & 0xFFFF
    return '[%s+0x%x]' % (x, (t - v) & 0xFFFF), t
def rg(like, p, b=False): return like if like is not None and rnd.random() < p and (not b or like in BYT) else rnd.choice(BYT if b else ALL)
ALU = {'add': lambda a, b, c: a + b, 'sub': lambda a, b, c: a - b, 'and': lambda a, b, c: a & b, 'or': lambda a, b, c: a | b, 'xor': lambda a, b, c: a ^ b,
       'adc': lambda a, b, c: None if c is None else a + b + c, 'sbb': lambda a, b, c: None if c is None else a - b - c, 'cmp': lambda a, b, c: a - b}
def alu(st, o, a, b, m):
    v = None if a is None or b is None else ALU[o](a, b, st.cf)
    st.cf = None if v is None else (v > m) if o in ('add', 'adc') else (v < 0) if o in ('sub', 'sbb', 'cmp') else False
    return None if v is None else v & m
def shift(o, a, c, s):
    if a is None or c is None: return None
    c &= 31; z = 8 * s; m = (1 << z) - 1
    return (a << c if o == 'shl' else a >> c if o == 'shr' else sx(a, s) >> c if o == 'sar' else (a << (c % z)) | (a >> (z - c % z)) if o == 'rol' else (a >> (c % z)) | (a << (z - c % z))) & m
SH = ['shl', 'shr', 'sar', 'rol', 'ror']
def step(st, f, like):                                         # one instruction of the form F: its text, the register that it writes (or None)
    k, s, hi = f; m = (1 << (8 * s)) - 1 if s else 0; by = s == 1
    if k in ('ld', 'rr', 'ri', 'rm', 'sh', 'sc', 'mv', 'mi', 'id', 'nn', 'xc', 'sb', 'adc', 'xm', 'rmr'):
        r = rg(like, 0.85 if k not in ('rm', 'ld') else 0.6, by)
        if k == 'sc' and r == 'ecx': r = rnd.choice(['eax', 'edx', 'ebx'])
        n = nm(r, s, hi); a = st.get(r, s, hi)
        if k == 'ld': t, x = ea(st, s); st.put(r, s, mem(x, s), hi); return 'mov %s, %s' % (n, t), r
        if k == 'rm': t, x = ea(st, s, like if rnd.random() < 0.5 else None); o = rnd.choice(list(ALU)); v = alu(st, o, a, mem(x, s), m); (o != 'cmp') and st.put(r, s, v, hi); return '%s %s, %s' % (o, n, t), r
        if k in ('rr', 'adc'):
            h2 = by and rnd.random() < 0.5; q = rg(like, 0.5, by); o = rnd.choice(['adc', 'sbb']) if k == 'adc' else rnd.choice(list(ALU)); b = st.get(q, s, h2)
            if rnd.random() < 0.5: r, q, hi, h2, a, b = q, r, h2, hi, b, a
            v = alu(st, o, a, b, m); (o != 'cmp') and st.put(r, s, v, hi); return '%s %s, %s' % (o, nm(r, s, hi), nm(q, s, h2)), r
        if k == 'ri': o = rnd.choice(list(ALU)); b = rnd.choice([1, 0x7F, rnd.getrandbits(8 * s), rnd.getrandbits(7)]) & m; v = alu(st, o, a, b, m); (o != 'cmp') and st.put(r, s, v, hi); return '%s %s, 0x%x' % (o, n, b), r
        if k == 'sh': o = rnd.choice(SH); c = rnd.choice([1, 2, 3, 8, rnd.randrange(1, 32)]); st.put(r, s, shift(o, a, c, s), hi); st.cf = None; return '%s %s, %d' % (o, n, c), r
        if k == 'sc': o = rnd.choice(SH); c = st.get('ecx', 1); st.put(r, s, shift(o, a, c, s), hi); st.cf = None; return '%s %s, cl' % (o, n), r
        if k == 'mv':
            h2 = by and rnd.random() < 0.5; q = rg(None, 0, by)
            if rnd.random() < 0.6: r, q, hi, h2 = q, r, h2, hi                                # mostly: what was written is moved on
            st.put(r, s, st.get(q, s, h2), hi); return 'mov %s, %s' % (nm(r, s, hi), nm(q, s, h2)), r
        if k == 'mi': v = rnd.getrandbits(8 * s); st.put(r, s, v, hi); return 'mov %s, 0x%x' % (n, v), r
        if k == 'id': i = rnd.random() < 0.5; st.put(r, s, None if a is None else (a + (1 if i else -1)) & m, hi); return '%s %s' % ('inc' if i else 'dec', n), r
        if k == 'nn':
            i = rnd.random() < 0.5; st.put(r, s, None if a is None else (~a if i else -a) & m, hi)
            if not i: st.cf = None if a is None else a != 0
            return '%s %s' % ('not' if i else 'neg', n), r
        if k == 'xc':
            h2 = by and rnd.random() < 0.5; q = rg(None, 0, by); b = st.get(q, s, h2); st.put(r, s, b, hi)
            if q != r or (by and hi != h2): st.put(q, s, a, h2)
            return 'xchg %s, %s' % (n, nm(q, s, h2)), r
        if k == 'sb': st.put(r, s, None if st.cf is None else m if st.cf else 0, hi); return 'sbb %s, %s' % (n, n), r
        t, x = ea(st, s, like if rnd.random() < 0.5 else None, True)
        if len(st.t) >= 2: raise No
        st.t.append(x)
        if k == 'xm': st.put(r, s, mem(x, s), hi); return 'xchg %s, %s' % (n, t), r
        o = rnd.choice([q for q in ALU if q != 'cmp']); alu(st, o, mem(x, s), a, m); return '%s %s, %s' % (o, t, n), None
    if k in ('ab', 'ai'):                                      # a load through the register
        if like is None: raise No
        t, x = ea(st, s, like, False, k == 'ai'); r = rg(None, 0, by); st.put(r, s, mem(x, s), hi); return 'mov %s, %s' % (nm(r, s, hi), t), r
    if k in ('ext', 'exa'):
        d = 2 if s == 1 and rnd.random() < 0.3 else 4; r = rg(like, 0.6); z = rnd.random() < 0.5; t, x = ea(st, s, like if k == 'exa' else None); v = mem(x, s)
        st.put(r, d, v if z else sx(v, s)); return 'mov%sx %s, %s %s' % ('z' if z else 's', nm(r, d), SN[s], t), r
    if k == 'xr':
        d = 2 if s == 1 and rnd.random() < 0.3 else 4; q = rg(like, 0.9, by); r = rg(None, 0); z = rnd.random() < 0.5; v = st.get(q, s, hi)
        st.put(r, d, None if v is None else v if z else sx(v, s)); return 'mov%sx %s, %s' % ('z' if z else 's', nm(r, d), nm(q, s, hi)), r
    if k == 'sd':
        r = rg(like, 0.6); q = rg(like, 0.5); a, b = st.get(r, s), st.get(q, s); l = rnd.random() < 0.5; z = 8 * s; c = rnd.randrange(1, z); u = 'cl' if s == 4 and rnd.random() < 0.3 else str(c)
        if u == 'cl': c = st.get('ecx', 1); c = None if c is None else c & 31
        st.put(r, s, None if a is None or b is None or c is None else a if c == 0 else (a << c) | (b >> (z - c)) if l else (a >> c) | (b << (z - c))); st.cf = None
        return 'sh%sd %s, %s, %s' % ('l' if l else 'r', nm(r, s), nm(q, s), u), r
    if k == 'lea': t, x = ea(st, 1, like if like and (W or like in ('ebx', 'ebp', 'esi', 'edi')) else None, False, rnd.random() < 0.5); r = rg(like, 0.4); st.put(r, NS, x); return 'lea %s, %s' % (nm(r, NS), t), r
    if k == 'bsw': r = rg(like, 0.9); a = st.r[r]; st.r[r] = None if a is None else int.from_bytes(a.to_bytes(4, 'little'), 'big'); return 'bswap %s' % r, r
    if k == 'im':
        r = rg(like, 0.5); q = rg(like, 0.6); a, b = st.get(r, s), st.get(q, s); st.cf = None; st.put(r, s, None if a is None or b is None else a * b); return 'imul %s, %s' % (nm(r, s), nm(q, s)), r
    if k == 'mul':
        q = rg(like, 0.8, by); a, b = st.get('eax', s), st.get(q, s, hi); st.cf = None; g = rnd.random() < 0.5
        v = None if a is None or b is None else (sx(a, s) * sx(b, s) if g else a * b)
        if by: st.put('eax', 2, v)
        else: st.put('eax', s, v); st.put('edx', s, None if v is None else v >> (8 * s))
        return '%s %s' % ('imul' if g else 'mul', nm(q, s, hi)), 'eax'
    if k == 'cnv':
        i = rnd.randrange(4); a = st.get('eax', [1, 2, 2, 4][i]); v = None if a is None else sx(a, [1, 2, 2, 4][i])
        if i < 2: st.put('eax', 2 + 2 * i, v); return ['cbw', 'cwde'][i], 'eax'
        st.put('edx', 2 * i - 2, None if v is None else v >> 31); return ['cwd', 'cdq'][i - 2], 'edx'
    if k == 'set':
        r = rg(like, 0.6, True); c = rnd.choice(['c', 'nc', 'z', 's', 'l', 'be']); st.put(r, 1, None if c not in ('c', 'nc') or st.cf is None else int(st.cf == (c == 'c')), hi); return 'set%s %s' % (c, nm(r, 1, hi)), r
    if k == 'jcc':
        r = rg(None, 0); c = rnd.choice(['c', 'nc', 'z', 's', 'l', 'be', 'o', 'p']); a = st.get(r, NS); known = c in ('c', 'nc') and st.cf is not None and a is not None
        st.put(r, NS, None if not known else a if st.cf == (c == 'c') else a + 1); return 'j%s short $+3\n    inc %s' % (c, nm(r, NS)), r
    if k == 'push':
        if len(st.stk) > 3: raise No
        r = rg(like, 0.9); st.stk.append(st.get(r, NS)); return 'push %s' % nm(r, NS), None
    if k == 'pushm':
        if len(st.stk) > 3: raise No
        t, x = ea(st, NS, like); st.stk.append(mem(x, NS)); return 'push %s %s' % (SN[NS], t), None
    if k == 'pop':
        if not st.stk: raise No
        r = rg(like, 0.4); st.put(r, NS, st.stk.pop()); return 'pop %s' % nm(r, NS), r
    if k in ('st', 'sa', 'si', 'ra', 'rs', 'ria'):             # stores and operations in memory: the register as the data (st) or in the address
        if len(st.t) >= 2: raise No
        t, x = ea(st, s, None if k == 'st' else like, True, rnd.random() < 0.3); r = rg(like if k == 'st' else None, 0.9, by); n = nm(r, s, hi); st.t.append(x); a = st.get(r, s, hi); b = mem(x, s)
        if k in ('st', 'sa'): return 'mov %s, %s' % (t, n), None
        if k == 'si': return 'mov %s %s, 0x%x' % (SN[s], t, rnd.getrandbits(8 * s)), None
        o = rnd.choice(list(ALU))
        if k == 'ra': alu(st, o, b, a, m); return '%s %s, %s' % (o, t, n), None
        if k == 'ria': c = rnd.getrandbits(7); alu(st, o, b, c, m); return '%s %s %s, 0x%x' % (o, SN[s], t, c), None
        st.cf = None; return '%s %s %s, %s' % (rnd.choice(SH), SN[s], t, rnd.choice(['cl', str(rnd.randrange(1, 8))])), None
    if k == 'bt':
        r = rg(like, 0.6); q = rg(like, 0.6); a, b = st.get(r, s), st.get(q, s); o = rnd.choice(['bt', 'bts', 'btr', 'btc'])
        if a is None or b is None: v = None; st.cf = None
        else: b = 1 << (b & (8 * s - 1)); st.cf = bool(a & b); v = a if o == 'bt' else a | b if o == 'bts' else a & ~b if o == 'btr' else a ^ b
        if o != 'bt': st.put(r, s, v)
        return '%s %s, %s' % (o, nm(r, s), nm(q, s)), r
    if k == 'bs': q = rg(like, 0.9); r = rg(None, 0); st.r[r] = None; st.cf = None; return '%s %s, %s' % (rnd.choice(['bsf', 'bsr']), nm(r, s), nm(q, s)), r
    if k == 'salc': st.put('eax', 1, None if st.cf is None else 255 if st.cf else 0); return 'salc', 'eax'
    if k == 'aam': c = rnd.choice([10, 10, rnd.randrange(2, 100)]); a = st.get('eax', 1); st.cf = None; st.put('eax', 2, None if a is None else (a // c) << 8 | a % c); return 'aam' + ('' if c == 10 else ' %d' % c), 'eax'
    if k == 'aad': c = rnd.choice([10, 10, rnd.randrange(2, 100)]); a = st.get('eax', 2); st.cf = None; st.put('eax', 2, None if a is None else ((a >> 8) * c + a) & 0xFF); return 'aad' + ('' if c == 10 else ' %d' % c), 'eax'
    if k == 'lahf': st.r['eax'] = None; return 'lahf', 'eax'
    if k == 'sahf': a = st.get('eax', 1, True); st.cf = None if a is None else bool(a & 1); return 'sahf', None
    if k == 'bcd': st.r['eax'] = None; st.cf = None; return rnd.choice(['daa', 'das', 'aaa', 'aas']), 'eax'
    if k == 'flg': o = rnd.choice(['stc', 'stc', 'clc', 'cmc']); st.cf = True if o == 'stc' else False if o == 'clc' else None if st.cf is None else not st.cf; return o, None
    if k == 'xadd':
        r = rg(like, 0.6, by); q = rg(like, 0.6, by); h2 = by and rnd.random() < 0.5; a, b = st.get(r, s, hi), st.get(q, s, h2); v = alu(st, 'add', a, b, m)
        st.put(q, s, a, h2); st.put(r, s, v, hi); return 'xadd %s, %s' % (nm(r, s, hi), nm(q, s, h2)), rnd.choice([r, q])
    if k == 'cmpx':
        r = rg(like, 0.6, by); q = rg(None, 0, by); h2 = by and rnd.random() < 0.5; x, a, b = st.get('eax', s), st.get(r, s, hi), st.get(q, s, h2); alu(st, 'sub', x, a, m)
        if x is None or a is None: st.r[r] = None; st.r['eax'] = None
        elif x == a: st.put(r, s, b, hi)
        else: st.put('eax', s, a)
        return 'cmpxchg %s, %s' % (nm(r, s, hi), nm(q, s, h2)), rnd.choice([r, 'eax'])
    if k == 'rc': r = rg(like, 0.8, by); st.r[r] = None; st.cf = None; return '%s %s, %s' % (rnd.choice(['rcl', 'rcr']), nm(r, s, hi), rnd.choice(['1', 'cl', '3'])), r
    def at(q, w=False):
        v = st.r[q]; v = None if v is None else v if W else v & 0xFFFF
        if v is None or not ok(st, v, w): raise No
        return v
    l = {1: 'b', 2: 'w', 4: 'd'}.get(s)
    if k == 'lods': x = at('esi'); st.put('eax', s, mem(x, s)); st.put('esi', NS, x + s); return 'lods' + l, 'eax'
    if k == 'stos':
        if len(st.t) >= 2: raise No
        x = at('edi', True); st.t.append(x); st.put('edi', NS, x + s); return 'stos' + l, 'edi'
    if k == 'movs':
        if len(st.t) >= 2: raise No
        x, y = at('edi', True), at('esi')
        if abs(x - y) < 16: raise No
        st.t.append(x); st.put('edi', NS, x + s); st.put('esi', NS, y + s); return 'movs' + l, 'esi'
    if k == 'xlat':
        if st.r['ebx'] is None or st.r['eax'] is None: raise No
        x = (st.r['ebx'] + (st.r['eax'] & 0xFF)) & (M if W else 0xFFFF)
        if not ok(st, x, False): raise No
        st.put('eax', 1, mem(x, 1)); return 'xlatb', 'eax'
    # the forms of gen_p2i_pairs.py
    def cxn(n):                                                # the count, written in several ways right before the string instruction
        c = nm('ecx', NS)
        f = ['mov %s, %d' % (c, n), 'push %s %d\n    pop %s' % (SN[NS], n, c), 'xor %s, %s\n    mov cl, %d' % (c, c, n), 'mov %s, %d\n    dec %s' % (c, n + 1, c), 'xor ecx, ecx\n    lea %s, [%d]' % (c, n),
                           'mov %s, %d\n    sub %s, 7' % (c, n + 7, c), 'mov %s, %d\n    shr %s, 4' % (c, n * 16 + 5, c), 'mov cl, %d\n    movzx %s, cl' % (n, c)]
        i = rnd.randrange(len(f))
        if i in (2, 4, 5, 6): st.cf = False                    # these ways change the carry
        if i == 4 and st.r['ecx'] is not None: st.r['ecx'] &= 0xFFFF
        return f[i]
    L = '.L%d' % rnd.getrandbits(40)                        # local to the copy of the sequence
    if k == 'jmp': return 'jmp %s%s\n%s:' % (rnd.choice(['short ', 'near ']), L, L), None
    if k == 'jback': return 'jmp short %sa\n%sb: jmp short %sc\n%sa: jmp short %sb\n%sc:' % (L, L, L, L, L, L), None
    if k == 'jtk': return 'j%s %s%s\n%s:' % (rnd.choice(['c', 'nc', 'z', 'nz', 's', 'ns', 'o', 'no', 'p', 'l', 'le', 'be', 'a']), rnd.choice(['short ', 'near ']), L, L), None
    if k == 'loop': st.put('ecx', NS, None if st.get('ecx', NS) is None else st.get('ecx', NS) - 1 & (M if W else 0xFFFF)); return '%s %s\n%s:' % (rnd.choice(['loop', 'loope', 'loopne']), L, L), 'ecx'
    if k == 'jcxz': return '%s %s\n%s:' % ('jecxz' if W else 'jcxz', L, L), None
    if k == 'call': return 'call %s\n    nop\n%s:\n    lea %s, [esp+%d]' % (L, L, 'esp' if W else 'sp', NS), None
    if k == 'cret': return 'call %sa\n    jmp short %sb\n%sa:\n    ret\n%sb:' % (L, L, L, L), None
    if k == 'cret1': return 'jmp short %sb\n%sa:\n    ret\n%sb:\n    call %sa' % (L, L, L, L), None
    if k == 'cretn': return 'jmp short %sb\n%sa:\n    ret %d\n%sb:\n    push %s\n    call %sa' % (L, L, NS, L, nm('eax', NS), L), None
    if k == 'pret': return 'push %s %s\n    ret\n%s:' % (SN[NS], L, L), None
    if k == 'jmpr': r = rg(like, 0.5); v = rnd.getrandbits(30); st.put(r, 4, v); return 'mov %s, %s\n    jmp %s\n%s:\n    mov %s, %d' % (nm(r, NS), L, nm(r, NS), L, r, v), r      # the address of a label is not the same in each copy
    if k == 'jmpm': return 'jmp %s [%s%st]\n[SECTION .data]\n%st: d%s %s\n__SECT__\n%s:' % (SN[NS], 'CODEB + ' if W else 'cs:', L, L, 'd' if W else 'w', L, L), None
    if k == 'pf': return 'pushf%s\n    popf%s' % (('d', 'd') if W else ('', '')), None
    if k == 'pa': return rnd.choice(['pushad\n    popad', 'pusha%s\n    popa%s' % (('d', 'd') if W else ('', ''))]), None
    if k == 'enl': return 'enter %d, 0\n    leave' % rnd.choice([0, 4, 8]), None
    if k == 'enl1': return 'enter 4, 1\n    leave', None
    if k == 'misc': return rnd.choice(['cld', 'cli', 'nop', 'xchg eax, eax', 'mov ebx, ebx', 'out 0xEC, al', 'wait', 'cmc\n    cmc']), None
    if k == 'fsw': st.r['eax'] = (st.r['eax'] & 0xFFFF0000) if st.r['eax'] is not None else None; return 'fninit\n    fnstsw ax', 'eax'
    if k == 'msr': r = rg(like, 0.5); st.r[r] = None; return rnd.choice(['mov %s, es' % nm(r, NS), 'mov %s, cr0' % r, 'smsw %s' % nm(r, 2), 'mov %s, ss' % nm(r, 2)]), r
    if k in ('sreg', 'msr2') and W: raise No                   # no descriptor table in these programs
    if k == 'sreg': return rnd.choice(['push es\n    pop es', 'push ds\n    pop es', 'push es\n    pop ds', 'push fs\n    pop fs']), None
    if k == 'msr2': r = rg(like, 0.5); st.r[r] = None; return 'mov %s, ds\n    mov es, %s' % (nm(r, 2), nm(r, 2)), r
    if k == 'div':
        q = rg(like, 0.7); d = st.get(q, s); a = st.get('eax', s)
        if q in ('edx', 'eax') or not d or a is None: raise No
        st.cf = None; st.put('eax', s, a // d); st.put('edx', s, a % d); return 'mov %s, 0\n    div %s' % (nm('edx', s), nm(q, s)), rnd.choice(['eax', 'edx'])
    if k == 'idiv':
        q = rg(like, 0.7); d = st.get(q, s); a = st.get('eax', s)
        if q in ('edx', 'eax') or not d or a is None or (d == m and a == 1 << (8 * s - 1)): raise No
        x, y = sx(a, s), sx(d, s); u = abs(x) // abs(y) * (1 if (x < 0) == (y < 0) else -1)
        st.cf = None; st.put('eax', s, u & m); st.put('edx', s, (x - u * y) & m); return '%s\n    idiv %s' % ('cdq' if s == 4 else 'cwd', nm(q, s)), rnd.choice(['eax', 'edx'])
    if k == 'imi': r = rg(like, 0.5); q = rg(like, 0.6); a = st.get(q, s); c = rnd.choice([3, 0x1234, 100]); st.cf = None; st.put(r, s, None if a is None else a * c); return 'imul %s, %s, %d' % (nm(r, s), nm(q, s), c), r
    if k == 'imm': r = rg(like, 0.5); t, x = ea(st, s, like if rnd.random() < 0.5 else None); a = st.get(r, s); st.cf = None; st.put(r, s, None if a is None else a * mem(x, s)); return 'imul %s, %s' % (nm(r, s), t), r
    if k == 'tst': r = rg(like, 0.7, by); q = rg(None, 0, by); st.cf = False; return 'test %s, %s' % (nm(r, s, hi), nm(q, s)), None
    if k == 'cmm': t, x = ea(st, s, like); a = rnd.getrandbits(7); alu(st, 'cmp', mem(x, s), a, m); return 'cmp %s %s, %d' % (SN[s], t, a), None
    if k == 'tsm': t, x = ea(st, s, like); r = rg(None, 0, by); st.cf = False; return 'test %s, %s' % (t, nm(r, s)), None
    if k == 'cml': t, x = ea(st, s, like); r = rg(None, 0, by); alu(st, 'cmp', mem(x, s), st.get(r, s), m); return 'cmp %s, %s' % (t, nm(r, s)), None
    if k in ('incm', 'lkm', 'xam', 'cxm', 'btm', 'setm', 'popm', 'shdm', 'rstos', 'rmovs'):     # operations in memory
        if len(st.t) >= 2: raise No
        if k in ('rstos', 'rmovs'):
            if not W and st.r['edi'] is None or st.r['ecx'] is None: raise No
            x = at('edi', True); n = (8 - (x & 3)) // s                # within the two double words that are put back
            if not n: raise No
            n = rnd.randrange(1, n + 1)
            if k == 'rmovs':
                y = at('esi')
                if abs(x - y) < 24: raise No
                st.put('esi', NS, y + n * s)
            st.t.append(x); st.put('edi', NS, x + n * s); st.put('ecx', NS, 0); return cxn(n) + '\n    rep %s%s' % ('stos' if k == 'rstos' else 'movs', {1: 'b', 2: 'w', 4: 'd'}[s]), 'edi'
        if k == 'popm' and len(st.stk) > 3: raise No
        t, x = ea(st, NS if k == 'popm' else s, like if k != 'popm' else None, True); r = rg(None, 0, by); st.t.append(x); b = mem(x, s) if s else 0
        if k == 'incm':
            o = rnd.choice(['inc', 'dec', 'neg', 'not'])
            if o == 'neg': st.cf = b != 0
            return '%s %s %s' % (o, SN[s], t), None
        if k == 'lkm': a = st.get(r, s); o = rnd.choice(['add', 'sub', 'or', 'xor', 'adc']); alu(st, o, b, a, m); return 'lock %s %s, %s' % (o, t, nm(r, s)), None
        if k == 'xam': a = st.get(r, s); alu(st, 'add', b, a, m); st.put(r, s, b); return 'xadd %s, %s' % (t, nm(r, s)), r
        if k == 'cxm':
            a = st.get('eax', s); alu(st, 'sub', a, b, m)
            if a is None: st.r['eax'] = None
            else: st.put('eax', s, b if a != b else a)
            return 'cmpxchg %s, %s' % (t, nm(r, s)), 'eax'
        if k == 'btm': c = rnd.randrange(8 * s); st.cf = bool(b >> c & 1); return '%s %s %s, %d' % (rnd.choice(['bt', 'bts', 'btr', 'btc']), SN[s], t, c), None
        if k == 'setm': return 'set%s %s' % (rnd.choice(['c', 'z', 's', 'o', 'l']), t), None
        if k == 'shdm': st.cf = None; return 'sh%sd %s, %s, %d' % (rnd.choice('lr'), t, nm(r, s), rnd.randrange(1, 8 * s)), None
        r = rg(None, 0); return 'push %s\n    pop %s %s' % (nm(r, NS), SN[NS], t), None
    if k == 'scas': x = at('edi'); alu(st, 'cmp', st.get('eax', s), mem(x, s), m); st.put('edi', NS, x + s); return 'scas' + l, 'edi'
    if k == 'cmps': x, y = at('edi'), at('esi'); alu(st, 'cmp', mem(y, s), mem(x, s), m); st.put('edi', NS, x + s); st.put('esi', NS, y + s); return 'cmps' + l, 'esi'
    if k == 'rlods':
        x = at('esi'); n = rnd.randrange(1, 5)
        if st.r['ecx'] is None: raise No
        st.put('eax', s, mem(x + (n - 1) * s, s)); st.put('esi', NS, x + n * s); st.put('ecx', NS, 0); return cxn(n) + '\n    rep lods%s' % l, 'eax'
    if k == 'rscas':
        x = at('edi'); n = rnd.randrange(1, 4); a = st.get('eax', s)
        if st.r['ecx'] is None or a is None: raise No
        u = 0; e = rnd.random() < 0.5; c = cxn(n)
        while u < n:
            z = mem(x + u * s, s); u += 1; alu(st, 'cmp', a, z, m)
            if (a == z) != e: break
        st.put('edi', NS, x + u * s); st.put('ecx', NS, n - u); return c + '\n    rep%se scas%s' % ('' if e else 'n', l), 'edi'
    if k == 'prot':
        if not W: raise No
        r = rg(like, 0.5); q = rg(like, 0.5); o = rnd.choice(['verr', 'verw', 'lar', 'lsl', 'sldt', 'str', 'arpl'])
        if o in ('verr', 'verw'): return '%s %s' % (o, nm(q, 2)), None
        st.r[r] = None
        return ('%s %s' % (o, nm(r, 2)) if o in ('sldt', 'str') else 'arpl %s, %s' % (nm(r, 2), nm(q, 2)) if o == 'arpl' else '%s %s, %s' % (o, r, q)), r
    raise No
P4 = [(1, False), (1, True), (2, False), (4, False)]; P3 = [(1, False), (2, False), (4, False)]
FORMS = [(k, s, h) for k in ('ld', 'rr', 'ri', 'rm', 'sh', 'sc', 'mv', 'mi', 'id', 'nn', 'sb', 'ab', 'st') for s, h in P4] + [(k, s, h) for k in ('xc', 'adc', 'xm', 'rmr', 'sa', 'si', 'ra', 'ria', 'rs', 'ai', 'mul', 'rc') for s, h in P3] + \
        [(k, s, False) for k in ('ext', 'exa', 'xr') for s in (1, 2)] + [('xr', 1, True), ('sd', 2, False), ('sd', 4, False), ('im', 2, False), ('im', 4, False), ('bt', 2, False), ('bt', 4, False), ('bs', 4, False), ('set', 1, False), ('set', 1, True)] + \
        [(k, 0, False) for k in ('lea', 'bsw', 'cnv', 'jcc', 'push', 'pushm', 'pop', 'xlat', 'salc', 'aam', 'aad', 'lahf', 'sahf', 'bcd', 'flg')] + [(k, s, h) for k in ('xadd', 'cmpx') for s, h in P4] + [(k, s, False) for k in ('lods', 'stos', 'movs') for s in (1, 4)]
FORMS += [(k, 0, False) for k in ('jmp', 'jback', 'jtk', 'loop', 'jcxz', 'call', 'cret', 'cret1', 'cretn', 'pret', 'jmpr', 'jmpm', 'pf', 'pa', 'enl', 'enl1', 'misc', 'fsw', 'msr', 'sreg', 'msr2', 'popm')] + ([('prot', 0, False)] if W else []) + \
         [(k, s, False) for k in ('incm', 'lkm', 'xam', 'cxm', 'scas', 'cmps', 'rstos', 'rmovs', 'rlods', 'rscas', 'cmm', 'tsm', 'cml') for s in (1, 2, 4)] + [('tst', s, h) for s, h in P4] + [('setm', 1, False)] + \
         [(k, s, False) for k in ('div', 'idiv', 'imi', 'imm', 'btm', 'shdm') for s in (2, 4)]
seen = {}
if os.path.exists(SEENF): seen = {(tuple(a), tuple(b)): 1 for a, b in json.load(open(SEENF))}
left = {p: sum((p, f) not in seen for f in FORMS) for p in FORMS}
def pick(prev):                                                # the next form: one that has not yet followed PREV, if there is any
    if prev is None: c = sorted(FORMS, key=lambda f: -left[f])[:12]; return rnd.choice(c)
    c = [f for f in FORMS if (prev, f) not in seen]
    if c and rnd.random() < 0.95: d = sorted(c, key=lambda f: -left[f]); return rnd.choice(d[:max(4, len(d) // 3)])       # forms with the most pairs left
    return rnd.choice(sorted(FORMS, key=lambda f: -left[f])[:20]) if rnd.random() < 0.7 else rnd.choice(FORMS)
import copy
body, tab, npair = [], [], 0
for c in range(NC):
    st = St(); st.stk = [LO + (rnd.randrange(0, 0x7F00) & ~3)]; top = st.stk[0]
    if not W: st.stk[0] &= 0xFFFF
    for r in ALL: st.r[r] = (LO + rnd.randrange(0x100, 0xDF00)) if W and rnd.random() < 0.7 else (rnd.getrandbits(16) << 16) | rnd.randrange(0x100, 0xDF00) if not W else rnd.getrandbits(32)
    ah = rnd.getrandbits(8) & 0xD5 | 2; st.cf = first_cf = bool(ah & 1); first = dict(st.r); seq = []; prev = None; like = None; l2 = None
    while len(seq) < LEN:
        for _ in range(60):
            f = FORMS[c % len(FORMS)] if TGT and not seq and _ < 50 else pick(prev); s2 = copy.deepcopy(st); w = like if like is not None and rnd.random() < 0.85 else l2
            try: t, r = step(s2, f, w)
            except No: continue
            break
        else: t, r, f, s2 = 'nop', None, None, st
        st = s2
        if prev is not None and f is not None and (prev, f) not in seen: seen[(prev, f)] = 1; left[prev] -= 1
        seq.append('    ' + t + '\n'); prev = f
        if r is not None: l2, like = like, r
    x = [q & ~3 for q in st.t]
    while len(x) < 2: x.append(LO + 0x40)
    tab.append('    dd ' + ', '.join('0x%x' % v for v in [first[r] for r in ALL] + [top, ah, x[0], dw(x[0]), dw(x[0] + 4), x[1], dw(x[1]), dw(x[1] + 4), 0]))
    if TGT:
        cf = first_cf; j = rnd.choice(['jmp', 'jc' if cf else 'jnc', 'jbe' if cf else 'jnc'])
        g = '    times 4 nop\n'
        body.append('; case %d\n    mov %s [CUR], %s\n    mov byte [PASS], 4\n    call setup\n' % (c, 'dword' if W else 'word', ('CODEB + T + %d' if W else 'T + %d') % (c * 64)) + g + g.join(seq) + g + '    call save0\n    call setup\n    jmp L%d\n    times %d nop\nL%d:\n' % (c, rnd.randrange(16), c) +
                    ''.join(seq) + '    call save1\n    dec byte [PASS]\n    jz Q%d\n    call setup\n    %s L%d\nQ%d:' % (c, j, c, c)); continue
    gap = '    nop\n    jmp short $+2\n    times 2 nop\n'; pad = '    align 16, nop\n    times %d nop\n' % (11 if W else 13)
    s = ['; case %d\n    mov %s [CUR], %s\n    mov byte [PASS], 2\n%sC%d:' % (c, 'dword' if W else 'word', ('CODEB + T + %d' if W else 'T + %d') % (c * 64), '    mov eax, %d\n    out DATA_PORT, eax\n' % c if 'CASES' in os.environ else '', c)]
    s.append('X%d_0:\n    call setup\n' % c + gap + gap.join(seq) + gap + '    call save0')
    s.append(pad + 'X%d_1:\n    call setup\n' % c + ''.join(seq) + '    call save1')
    s.append(pad + 'X%d_2:\n    call setup\n' % c + ''.join(q + ('    nop\n' if n % 2 == 0 else '') for n, q in enumerate(seq)) + '    call save1')
    s.append(pad + 'X%d_3:\n    call setup\n' % c + ''.join(q + ('    nop\n' if n % 2 == 1 else '') for n, q in enumerate(seq)) + '    call save1')
    s.append('    dec byte [PASS]\n    jnz C%d' % c); body.append('\n'.join(s))
HT = '''; %s.asm (P2i Lab): the target of a jump that is taken again and again (the Fast core keeps it decoded).
;
; %d cases (gen_p2i_pairs.py, seed %d): each of %d forms (loads, operations, shifts, moves of 8, 16 and 32 bits with the low and the high
; byte registers apart, MOVZX, LEA, MUL, SETcc, stores, operations in memory, PUSH, POP, string instructions..., with every kind of
; address, displacement and immediate) stands at the target of a JMP or a Jcc, at any place in its line, and an instruction that takes up
; the register it wrote follows. The two run once straight on (the reference), then four times from the jump, and must leave the same
; seven registers, flags, stack pointer, top of the stack and memory.
; Port E4: a checksum and the number of cases; or the case, the item (0-6 EAX EBX ECX EDX ESI EDI EBP, 7 flags, 8 ESP, 9 the
; top of the stack, 10 to 13 the memory) and both values. Status port E0: 01, F1 at the first difference.
''' % (NAME, NC, SEED, len(FORMS))
H = '''; p2i_pairs%s (P2i Lab): instructions in a row that hand each other whole registers or parts of them.
;
; %d sequences of ten instructions (gen_p2i_pairs.py, seed %d) out of %d forms (loads, operations, shifts, moves of 8, 16 and 32 bits
; with the low and the high byte registers apart, MOVZX, SBB r,r, LEA, BSWAP, MUL, SETcc, stores, operations in memory, PUSH, POP,
; string instructions...), so chosen that %d of the %d pairs of forms follow one another, the second one taking up the register
; that the first one wrote: as its operand, its address, its count, or in part. Each sequence runs spaced out (the reference), back
; to back, and with a NOP behind every other instruction, twice (the second time from the caches), and must leave the same seven
; registers, flags, stack pointer, top of the stack and memory.
; Port E4: a checksum and the number of sequences; or the sequence, the item (0-6 EAX EBX ECX EDX ESI EDI EBP, 7 flags, 8 ESP, 9 the
; top of the stack, 10 to 13 the memory) and both values. Status port E0: 01, F1 at the first difference.
''' % ('' if W else '16', NC, SEED, len(FORMS), len(seen), len(FORMS) ** 2)
if TGT: H = HT
eq = lambda l: ''.join('%-11s equ %s\n' % q for q in l)
COMMON = [('CUR', 'VAR'), ('PASS', 'VAR + 4'), ('RETA', 'VAR + 8'), ('SUM', 'VAR + 12'), ('R0', 'VAR + 0x100'), ('R1', 'VAR + 0x140')]
if W: H += 'BITS 32\nORG 0\n' + eq([('STATUS_PORT', '0xE0'), ('DATA_PORT', '0xE4'), ('CODEB', '0x00010000              ; this program\'s base'), ('VAR', '0x0005E000'), ('STK', '0x0005FF00')] + COMMON) + '''
start:
    mov esp, STK
    cld
    mov edi, 0x%x
fill1:
    mov eax, edi
    imul eax, eax, 0x9E3779B1
    mov [edi], eax
    add edi, 4
    cmp edi, 0x%x
    jb fill1
fill2:
    mov eax, edi
    imul eax, eax, 0x25
    and eax, 0x7FFC
    add eax, 0x%x
    mov [edi], eax
    add edi, 4
    cmp edi, 0x%x
    jb fill2
    mov dword [SUM], 0

''' % (LO, PTR, LO, END)
else: H += 'BITS 16\nORG 0\n' + eq([('STATUS_PORT', '0xE0'), ('DATA_PORT', '0xE4'), ('VAR', '0xF000'), ('STK', '0xFE00')] + COMMON) + '''
start:
    cli
    mov ax, 0x6000
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, STK
    cld
    xor edi, edi
fill1:
    mov eax, edi
    imul eax, eax, 0x9E3779B1
    mov [di], eax
    add di, 4
    cmp di, 0x%x
    jb fill1
fill2:
    mov eax, edi
    imul eax, eax, 0x25
    and eax, 0x7FFC
    or eax, 0x5A5A0000
    mov [di], eax
    add di, 4
    cmp di, 0x%x
    jb fill2
    mov dword [SUM], 0

''' % (PTR, END)
E = '''
    mov eax, [SUM]
    out DATA_PORT, eax
    mov eax, %d
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

''' % NC
E += '''; the case's registers and flags, the top of the stack
setup:
    pop @P [RETA]
    mov @SP, STK
    mov @SI, [CUR]
    mov eax, [@CS@SI + 28]
    mov [STK], eax
    mov ah, [@CS@SI + 32]
    sahf
    mov eax, [@CS@SI]
    mov ebx, [@CS@SI + 4]
    mov ecx, [@CS@SI + 8]
    mov edx, [@CS@SI + 12]
    mov edi, [@CS@SI + 20]
    mov ebp, [@CS@SI + 24]
    mov esi, [@CS@SI + 16]
    jmp @P [RETA]

; what the case left: registers, flags, the stack, the memory (put back)
%macro LEFT 0
    mov [R1], eax
    mov [R1 + 4], ebx
    mov [R1 + 8], ecx
    mov [R1 + 12], edx
    mov [R1 + 16], esi
    mov [R1 + 20], edi
    mov [R1 + 24], ebp
    pushfd
    pop eax
    and eax, 0x8D5
    mov [R1 + 28], eax
    pop @P [RETA]
    mov [R1 + 32], esp
    mov ebp, esp
    mov eax, [@BP]
    mov [R1 + 36], eax
    mov @SI, [CUR]
%assign k 0
%rep 2
    mov @DI, [@CS@SI + 36 + k * 12]
    mov eax, [@DI]
    mov [R1 + 40 + k * 8], eax
    mov eax, [@DI + 4]
    mov [R1 + 44 + k * 8], eax
%assign k k + 1
%endrep
%assign k 0
%rep 2
    mov @DI, [@CS@SI + 36 + k * 12]
    mov eax, [@CS@SI + 40 + k * 12]
    mov [@DI], eax
    mov eax, [@CS@SI + 44 + k * 12]
    mov [@DI + 4], eax
%assign k k + 1
%endrep
%endmacro
save0:
    LEFT
    xor @DI, @DI
    mov edx, [SUM]
.n: mov eax, [R1 + @DI]
    mov [R0 + @DI], eax
    rol edx, 1
    add edx, eax
    add @DI, 4
    cmp @DI, 56
    jb .n
    mov [SUM], edx
    jmp @P [RETA]
save1:
    LEFT
    xor @DI, @DI
.n: mov eax, [R1 + @DI]
    cmp eax, [R0 + @DI]
    jne fail
    add @DI, 4
    cmp @DI, 56
    jb .n
    jmp @P [RETA]
fail:
    xor eax, eax
    mov @AX, [CUR]
    sub @AX, @BT
    shr eax, 6
    out DATA_PORT, eax
    xor eax, eax
    mov @AX, @DI
    shr eax, 2
    out DATA_PORT, eax
    mov eax, [R0 + @DI]
    out DATA_PORT, eax
    mov eax, [R1 + @DI]
    out DATA_PORT, eax
    mov al, 0xF1
    out STATUS_PORT, al
    hlt

align 4, db 0
T:
'''
for a, b in (('@P', 'dword' if W else 'word'), ('@SP', 'esp' if W else 'sp'), ('@SI', 'esi' if W else 'si'), ('@DI', 'edi' if W else 'di'), ('@BP', 'ebp' if W else 'bp'), ('@AX', 'eax' if W else 'ax'),
             ('@BT', 'CODEB + T' if W else 'T'), ('@CS', '' if W else 'cs:')): E = E.replace(a, b)
open(OUT, 'w', newline='\n').write(H + '\n'.join(body) + '\n' + E + '\n'.join(tab) + '\n')
json.dump(sorted(map(list, seen)), open(SEENF, 'w'))
print(NC, 'cases,', len(FORMS), 'forms,', len(seen), 'pairs of', len(FORMS) ** 2)
