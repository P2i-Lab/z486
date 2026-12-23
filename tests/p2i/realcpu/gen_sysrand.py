# gen_sysrand.py SEED DIR [NOPS] [verb] [only=CLASSES]: p2i_sr_SEED.asm and .json: random protected-mode operations on segments, one word on port E4 for each
# P2i Lab (2026-12-22). Every operation is some instructions between a start and an end label: loads of segment registers, accesses at the
# edges of the segments, LAR / LSL / VERR / VERW / ARPL, far JMP / CALL / RETF / IRETD (same level, gates, outer levels), code at level 3,
# virtual-8086 code, stacks in other segments (level 3), with a page missing now and then. A fault is noted (vector, error code, the place
# of the instruction, the frame, CR2) and the operation goes on (the page brought back) or ends. At the end of each operation the
# registers, the flags that are defined, and the segment registers enter a sum that is written on port E4. The same program runs on the
# bench of the core and, through KVM (kvmrun.c), on a real processor: the words must be the same. What a 486 and a later processor do not
# have in common is not used (32-bit stores of a segment register, undefined flags, 32-bit SLDT / STR).
import sys, json, random
seed, out = int(sys.argv[1]), sys.argv[2]
nops = int(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3].isdigit() else 700
verb = 'verb' in sys.argv
only = [a[5:].split(',') for a in sys.argv if a.startswith('only=')]
R = random.Random(seed * 7919 + 4)
CODEB = 0x10000
GDT = 0x60F00 + R.choice([0, 0, 0, 1, 2, 3, 5, 0xE])   # the runtime's descriptors in one page, the random ones in the next
LDT = 0x62000 + R.choice([0, 0, 0, 4, 1, 6, 0xF])
WP = R.random() < 0.3
SUPT = R.random() < 0.5         # the tables' pages are the system's
IDT = 0x63000
VARS = 0x64000
TSS = 0x64800
STK0 = 0x65F00                   # level 0, from the TSS: a level 3 or V86 operation's faults
STKR = 0x66F00                   # the runtime's own stack
STK3 = 0x67F00                   # level 3
STK1 = 0x65700
STK2 = 0x65400
DATA = 0x68000                   # four pages of data; the random descriptors point here
DEND = 0x6C000
SAREA = 0x6D000                  # stacks of the "S" operations: not part of the sum
PT = 0x1000
# ------------------------------------------------------------------ descriptors
def desc(base, limit, acc, fl): return (limit & 0xFFFF) | ((base & 0xFFFFFF) << 16) | (acc << 40) | (((limit >> 16) & 15) << 48) | (fl << 52) | ((base >> 24) << 56)
def gate(sel, off, acc, n=0): return (off & 0xFFFF) | (sel << 16) | (n << 32) | (acc << 40) | ((off >> 16) << 48)
D = {}                           # selector (index * 8 | TI) -> what it is
g = [0] * 100
g[1] = desc(CODEB, 0xFFFFF, 0x9B, 12); g[2] = desc(0, 0xFFFFF, 0x93, 12)
g[3] = desc(CODEB, 0xFFFFF, 0xFB, 12); g[4] = desc(0, 0xFFFFF, 0xF3, 12)
g[5] = desc(LDT, 0xFF, 0x82, 0); g[6] = desc(TSS, 0x67, 0x89, 0)
g[7] = desc(CODEB, 0xFFFFF, 0xBB, 12); g[8] = desc(0, 0xFFFFF, 0xB3, 12)       # level 1
g[9] = desc(CODEB, 0xFFFFF, 0xDB, 12); g[10] = desc(0, 0xFFFFF, 0xD3, 12)      # level 2
FIRST = 32                       # (GDT + 100h = the next page)
def newdata(i, ti):
    k = R.random(); dpl = R.choice([0, 0, 3, 3, 3, 1, 2]); p = R.random() > 0.08; a = R.random() < 0.5
    base = DATA + R.choice([0x10, 0x100, 0x7F0, 0xFF0, 0x1000, 0x1001, 0x1800, 0x2000, 0x2003, 0x2FF8]) + R.choice([0, 0, 0, 1, 4])
    if k < 0.45: ty, lim, gr = 2, R.choice([0, 1, 3, 7, 0xF, 0x3F, 0x7FF, 0xFFE, 0xFFF]), 0
    elif k < 0.60: ty, lim, gr = 0, R.choice([0, 3, 0xF, 0x7FF, 0xFFF]), 0
    elif k < 0.72: ty, lim, gr = 2, R.choice([0, 1, 0xFFFFF]), 1
    elif k < 0.80: ty, lim, gr = 6, R.choice([0xCFFF, 0xDFFB, 0xEFFF, 0xFFFB, 0xFFFF]), 0
    elif k < 0.84: ty, lim, gr = 4, R.choice([0xDFFF, 0xEFFD]), 0
    elif k < 0.88: ty, lim, gr = 6, R.choice([0xFFFFE, 0xFFFFF]), 1
    elif k < 0.94: ty, lim, gr = R.choice([10, 10, 14, 8, 12]), R.choice([0x3F, 0xFFF]), 0
    else: ty, lim, gr = -1, 0, 0
    db = R.random() < 0.7
    if ty in (4, 6) and not gr: base = 0x5C000 + R.choice([0, 4, 1]);
    if ty in (4, 6) and not gr and db: db = 0
    if ty == 6 and gr: db = 1
    if ty < 0: v = desc(base, 0xFF, 0x80 | (dpl << 5) | R.choice([0, 1, 2, 3, 5, 6, 8, 9, 10, 11, 13]), 0); D[i * 8 | ti] = dict(kind='sys', dpl=dpl); return v
    lin = (lim << 12) | 0xFFF if gr else lim
    D[i * 8 | ti] = dict(kind='data' if ty < 8 else 'code', ty=ty, base=base, lim=lin, dpl=dpl, p=p, db=db)
    return desc(base, lim, (0x80 if p else 0) | (dpl << 5) | 0x10 | ty | a, (8 if gr else 0) | (4 if db else 0))
for i in range(FIRST, 72): g[i] = newdata(i, 0)
l = [0] * 32
for i in range(0, 28): l[i] = newdata(i, 4)
# code descriptors for the far transfers: (base = CODEB - k: the stubs' offsets move by k)
CODES = []
for i in range(72, 88):
    k = R.choice([0, 0, 0x10, 0x1000, 0xFFF0]); dpl = R.choice([0, 0, 0, 3, 3, 1, 2]); conf = R.random() < 0.3; rd = R.random() < 0.7; p = R.random() > 0.1; a = R.random() < 0.5; db = R.random() < 0.75
    small = R.random() < 0.25
    g[i] = desc(CODEB - k, 0 if False else (0x1FFFF if small else 0xFFFFF), (0x80 if p else 0) | (dpl << 5) | 0x18 | (4 if conf else 0) | (2 if rd else 0) | a, (0 if small else 8) | (4 if db else 0))
    D[i * 8] = dict(kind='cs', k=k, dpl=dpl, conf=conf, p=p, db=db); CODES.append(i * 8)
GATES = []
DATASEL = [s for s, d in D.items() if d['kind'] == 'data']
ANYSEL = list(D); ANYFAR = [x for x in D if D[x]['kind'] != 'code']     # (no far transfer into the data: it would run them)
def sel_any(dpl3=False):
    r = R.random()
    if r < 0.70: s = R.choice(DATASEL)
    elif r < 0.80: s = R.choice(ANYSEL)
    elif r < 0.88: return R.choice([0, 1, 2, 3])
    elif r < 0.92: return R.choice([0x08, 0x1B, 0x28, 0x30])
    elif r < 0.96: return R.choice([0x7F8, 0xFFFC, 0x104, 0x100, 0x320, 0x31C, 0xFC]) | R.randrange(4)
    else: s = R.choice(CODES)
    return s | (R.choice([3, 3, 3, 0, 1, 2]) if dpl3 else R.choice([0, 0, 0, 0, 3, 1]))
# ------------------------------------------------------------------ the operations
ops, cur = [], {'es': None, 'ds': None, 'fs': None, 'gs': None}
SEGS = ['es', 'ds', 'fs', 'gs']
REG32 = ['eax', 'ecx', 'edx', 'ebx', 'esi', 'edi', 'ebp']
REG16 = ['ax', 'cx', 'dx', 'bx', 'si', 'di', 'bp']
def rnd32(): return R.choice([0, 1, 0xFFFFFFFF, 0x80000000, 0x12345678, R.getrandbits(32), R.getrandbits(32)])
def lin_ok(base, off, n):      # may the operation write there?
    a = (base + off) & 0xFFFFFFFF
    return (DATA - 32 <= a and a + n <= DEND + 32) or (a >= 0x80000 and a < 0xFFFFFF00)
def offs(d):
    if d is None or d['kind'] in ('sys', 'cs'): return R.choice([0, 4, 0x20, 0xFFC])
    L = d['lim']
    if d['ty'] in (4, 6): c = [L - 3, L - 1, L, L + 1, L + 2, L + 4, 0xFFFF, 0xFFFE, 0xFFFC, 0xFFFD, 0xE800, 0x10000, 0xFFFFFFFC, 0xFFFFFFFE]
    else: c = [0, 1, 3, 4, L - 4, L - 3, L - 2, L - 1, L, L + 1, L + 2, L // 2, 0xFFFF, 0xFFFFFFFE, 0xFFFFFFFF, 0x1000]
    return R.choice(c) & 0xFFFFFFFF
CHK = {}
def chk(a):
    if DATA <= a < DEND: CHK[len(ops)] = a
ALUS = ['add', 'adc', 'sbb', 'sub', 'and', 'or', 'xor']
def access(seg, write_ok=True):
    if cur.get(seg) and cur[seg].get('flat'): return [], 'nop'
    d = cur[seg] if seg in cur else None; b = d['base'] if d and 'base' in d else DATA; o = offs(d); n = R.choice([1, 2, 4, 4, 4]); sz = {1: 'byte', 2: 'word', 4: 'dword'}[n]
    reg = {1: R.choice(['al', 'cl', 'dh', 'bl', 'ch']), 2: R.choice(REG16[:4]), 4: R.choice(REG32[:4])}[n]
    pre = []
    m = '[%s:0x%X]' % (seg, o)
    if R.random() < 0.7:
        ix = R.choice(['esi', 'edi', 'ebx', 'ebp']); dd = R.choice([0, 0, 4, -4, 0x20, 0x1000]); pre.append('mov %s, 0x%X' % (ix, (o - dd) & 0xFFFFFFFF)); m = '[%s:%s%+d]' % (seg, ix, dd) if dd else '[%s:%s]' % (seg, ix)
    w = write_ok and lin_ok(b, o, 4) and (d is None or d['kind'] not in ('sys', 'cs')); chk((b + o) & 0xFFFFFFFF)
    k = R.random()
    if k < 0.40 or not w: t = R.choice(['mov %s, %s' % (reg, m), 'mov %s, %s' % (reg, m), 'add %s, %s' % (reg, m), 'cmp %s, %s' % (reg, m), 'cmp %s %s, 0x5A' % (sz, m), 'push dword %s\n    pop ecx' % m,
        'movzx ecx, byte %s' % m, 'movsx edx, word %s' % m, 'xor %s, %s' % (reg, m), 'mov eax, [%s:0x%X]' % (seg, o), 'mov al, [%s:0x%X]' % (seg, o),
        'fild dword %s\n    fistp dword [ss:MTMP]\n    mov ecx, [ss:MTMP]' % m, 'fild word %s\n    fistp word [ss:MTMP]\n    mov cx, [ss:MTMP]' % m, 'fld dword %s\n    fstp st0' % m, 'fld qword %s\n    fstp st0' % m])
    elif k < 0.70: t = R.choice(['mov %s, %s' % (m, reg), 'mov %s, %s' % (m, reg), 'mov %s %s, 0x%X' % (sz, m, R.getrandbits(7)), 'mov [%s:0x%X], eax' % (seg, o), 'push dword 0x%X\n    pop dword %s' % (R.getrandbits(31), m), 'mov %s, %s' % (m.replace('[', 'word [', 1), R.choice(SEGS)), 'fild dword [ss:MTMP]\n    fistp dword %s' % m, 'fild word [ss:MTMP]\n    fistp word %s' % m])
    else: t = R.choice(['add %s, %s' % (m, reg), 'sub %s, %s' % (m, reg), 'xchg %s, %s' % (m, reg), 'inc %s %s' % (sz, m), 'not %s %s' % (sz, m), '%s %s %s, 3' % (R.choice(ALUS), sz, m), '%s %s %s, 3' % (R.choice(ALUS), sz, m), 'xadd %s, %s' % (m, reg), 'neg %s %s' % (sz, m)])
    if o == 0xFFFFFFFF: t = t.replace('fistp word ' + m, 'fistp dword ' + m)
    if seg == 'ds' and R.random() < 0.6 and 'ebp' not in m: t = t.replace('[ds:', '[')
    return pre, t
def strop(seg):
    d = cur[seg]; b = d['base'] if d and 'base' in d else DATA; o = offs(d); n = R.choice([1, 2, 4]); s = {1: 'b', 2: 'w', 4: 'd'}[n]
    pre = ['mov esi, 0x%X' % o, 'mov edi, 0x%X' % (DATA + 0x3800 + R.randrange(64)), 'mov ecx, %d' % R.choice([1, 2, 3, 5, 9])]
    if seg == 'ds' and R.random() < 0.6: return pre, R.choice(['lods%s' % s, 'rep lods%s' % s])
    return pre, R.choice(['%s lods%s' % (seg, s), 'rep %s lods%s' % (seg, s)])
def load(seg, sel, ways=('r', 'm', 'pop', 'pop16', 'lxs', 'lxs16')):
    w = R.choice(ways); pre = []
    if w == 'r': pre, t = ['mov eax, 0x%X' % (sel | (R.getrandbits(16) << 16))], 'mov %s, ax' % seg
    elif w == 'm': pre, t = ['mov word [ss:MSEL], 0x%X' % sel], 'mov %s, [ss:MSEL]' % seg
    elif w == 'pop': pre, t = ['push dword 0x%X' % (sel | (R.getrandbits(15) << 16))], 'pop %s' % seg
    elif w == 'pop16': pre, t = ['push word 0x%X' % (sel if sel < 0x8000 else sel - 0x10000)], 'o16 pop %s' % seg
    elif w == 'lxs': pre, t = ['mov dword [ss:MPTR], 0x%X' % rnd32(), 'mov word [ss:MPTR + 4], 0x%X' % sel], 'l%s %s, [ss:MPTR]' % (seg, R.choice(REG32[:6]))
    else: pre, t = ['mov dword [ss:MPTR], 0x%X' % (R.getrandbits(16) | (sel << 16))], 'l%s %s, [ss:MPTR]' % (seg, R.choice(REG16[:6]))
    return pre, t
def settle(seg, sel):
    s = sel & ~3
    cur[seg] = D.get(sel & 0xFFFC) if s in D else (dict(kind='flat', ty=2, base=0, lim=0xFFFFFFFF, dpl=0) if s in (0x10, 0x20) else None)
    if cur[seg] and cur[seg]['kind'] == 'flat': cur[seg] = dict(kind='data', ty=2, base=0, lim=0xFFFFFFFF, dpl=0, p=1, db=1, flat=1)
def body(level):                # some instructions under test; returns (setup, instructions)
    pre, t = [], []; seg = R.choice(SEGS); k = R.random()
    if k < 0.55:
        sel = sel_any(level == 3); p, i = load(seg, sel); pre += p; t.append(i); old = dict(cur); settle(seg, sel)
        if R.random() < 0.75:
            s2 = seg if R.random() < 0.8 else R.choice(SEGS)
            if cur[s2] and cur[s2].get('flat'): return pre, t
            if i.startswith('l') or ' ax' in i or 1:
                p, i = access(s2); p = [x for x in p]
                # the address of the access is set up before the load, unless the load overwrites that register
                pre += p; t.append(i)
        r4 = R.random()
        if r4 < 0.06: pre.append('push dword 0x%X' % sel); t[0:1] = ['pop eax', 'mov %s, ax' % seg]
        elif r4 < 0.12: rg = R.choice(['ebx', 'esi', 'edi']); pre += ['mov dword [ss:MPTR], 0x%X' % offs(cur[seg]), 'mov word [ss:MPTR + 4], 0x%X' % sel]; t[0:1] = ['l%s %s, [ss:MPTR]' % (seg, rg)]; t.append('mov ecx, [%s:%s]' % (seg, rg))
        elif r4 < 0.20 and level == 0 and (sel & 0xFFF8) >= 0x100 and (sel & 0xFFFC) in D: t.insert(0, 'xor byte [ss:0x%X], 0x%X' % ((LDT if sel & 4 else GDT) + (sel & 0xFFF8) + 5, R.choice([0x80, 0x02, 0x60, 0x01, 0x10, 0x08])))
        elif r4 < 0.23 and level == 0: pre.append('wbinvd')
        if R.random() < 0.25:
            s3 = R.choice(SEGS); sel = sel_any(level == 3); p, i = load(s3, sel, ('m',)); pre += [x.replace('MSEL', 'MSEL2') for x in p]; t.append(i.replace('MSEL', 'MSEL2')); settle(s3, sel)
    elif k < 0.85:
        if cur[seg] and cur[seg].get('flat'): return ['mov eax, 0x%X' % rnd32()], ['nop']
        for _ in range(R.choice([1, 1, 2])): p, i = access(seg) if R.random() < 0.85 or not cur[seg] else strop(seg); pre += p; t.append(i)
        if len(t) == 2: pre = pre[:];
    else:
        sel = sel_any(level == 3); r = R.choice(['ecx', 'edx', 'ebx', 'esi']); q = R.random(); w = {'ecx': 'cx', 'edx': 'dx', 'ebx': 'bx', 'esi': 'si'}[r]
        pre += ['mov %s, 0x%X' % (r, sel), 'mov word [ss:MSEL], 0x%X' % sel, 'mov eax, 0x%X' % rnd32(), 'mov edi, 0x%X' % rnd32()]
        src = r if R.random() < 0.6 else 'word [ss:MSEL]'; s16 = w if src == r else src
        t.append(R.choice(['lar edi, %s\n    and edi, 0x00F0FF00' % src, 'lar di, %s' % s16, 'lsl edi, %s' % src, 'lsl di, %s' % s16, 'verr %s' % s16, 'verw %s' % s16, 'arpl %s, ax' % s16]))
        if R.random() < 0.4:   # a null or other pointer right behind the test of a descriptor
            s2 = R.choice(SEGS); sel2 = R.choice([0, 0, sel_any(level == 3)]); p, i = load(s2, sel2, ('lxs', 'pop', 'm')); pre += [x.replace('MSEL', 'MSEL2') for x in p]; t.append(i.replace('MSEL', 'MSEL2')); settle(s2, sel2)
    return pre, t
def pagemod():
    r = R.random()
    if r > 0.16: return []
    p = R.choice([0x61, 0x61, 0x62, 0x68, 0x69, 0x6A, 0x6B, 0x67])
    return pmod(p)
def pmod(p, bit=None):
    bit = R.choice([1, 1, 1, 4, 2]) if bit is None else bit
    a = 'PT0 + 0x%X' % (p * 4) if isinstance(p, int) else 'PT0 + %s * 4' % p; q = '0x%X' % (p << 12) if isinstance(p, int) else '%s << 12' % p
    return ['push dword [ss:%s]' % a, 'pop dword [ss:PGOLD]', 'mov dword [ss:PGFIX], ' + q, 'and dword [ss:%s], ~%d' % (a, bit), 'invlpg [ss:%s]' % q]
stubs32, stubs16 = [], []
def op_r0():
    pre, t = body(0); return pre + pagemod(), t, 0
def op_r3():
    pre, t = body(3); return pre + pagemod(), t, 3
def farsel(level):
    r = R.random()
    if r < 0.55: s = R.choice(CODES)
    elif r < 0.75: s = R.choice(GATES + GATES2)
    elif r < 0.90: s = R.choice([0x08, 0x18, 0x38, 0x48])
    elif r < 0.95: s = R.choice(ANYFAR)
    else: return R.choice([0, 3, 0x7F8, 0x314, 0xFFFC])
    return s | R.choice([0, 0, 0, 3, 3, level, 1, 2] if level == 0 else [3, 3, 3, 0, 1, 2])
def faroff(sel, name):
    d = D.get(sel & 0xFFFC)
    if d and d['kind'] == 'cs': return '%s%s + 0x%X' % (name, '32' if d['db'] else '16', d['k'])
    return name + '32'
def op_far(level=None):
    level = R.choice([0, 0, 3]) if level is None else level
    k = R.random(); pre, t = [], []
    if k < 0.35:                # CALL
        s = farsel(level); o = faroff(s, 'sretf')
        pre += ['mov dword [ss:FPTR], ' + o, 'mov word [ss:FPTR + 4], 0x%X' % s]
        for _ in range(3): pre.append('push dword 0x%X' % R.getrandbits(31))
        t.append('call dword 0x%X:%s' % (s, o) if R.random() < 0.5 else 'call dword far [ss:FPTR]')
        t.append('mov eax, esp\n    sub eax, [ss:%s]' % ('OPESP' if level == 0 else 'OPESP3'))
        if level == 0: t.append('mov esp, [ss:OPESP]')
    elif k < 0.60:              # JMP
        s = farsel(level); o = faroff(s, 'sback' if level == 0 else 'sint')
        pre += ['mov dword [ss:FPTR], ' + o, 'mov word [ss:FPTR + 4], 0x%X' % s]
        t.append('jmp dword 0x%X:%s' % (s, o) if R.random() < 0.5 else 'jmp dword far [ss:FPTR]')
    elif k < 0.80:              # RETF: the same level, an outer level
        s = farsel(level) if R.random() < 0.5 else R.choice([0x08, 0x1B, 0x1B, 0x39, 0x4A] if level == 0 else [0x1B, 0x18])
        o = faroff(s, 'sback' if (s & 3) == 0 else 'sint'); n = R.choice([0, 0, 4, 8]); ss = R.choice([0x23, 0x23, 0x41, 0x52, 0x10, 0, sel_any(True)])
        if (s & 3) == level and level == 3: o = faroff(s, 'sint')
        if level == 0 and (s & 3) and ss == 0x23: ss = {1: 0x41, 2: 0x52, 3: 0x23}[s & 3] if R.random() < 0.8 else ss
        pre += ['push dword 0x%X' % ss, 'push dword STK3 - 0x40'] + ['push dword %d' % i for i in range(n // 4)]
        pre += ['push dword 0x%X' % s, 'push dword ' + o]; t.append('retf' if n == 0 else 'retf %d' % n)
    else:                       # IRETD
        s = farsel(level) if R.random() < 0.4 else R.choice([0x08, 0x1B, 0x1B, 0x39, 0x4A] if level == 0 else [0x1B]); o = faroff(s, 'sback' if (s & 3) == 0 else 'sint')
        ss = {0: 0x23, 1: 0x41, 2: 0x52, 3: 0x23}[s & 3] if R.random() < 0.8 else sel_any(True)
        pre += ['push dword 0x%X' % ss, 'push dword STK3 - 0x40', 'push dword 0x%X' % (0x3002 | R.choice([0, 1, 0x40, 0x80, 0x400, 0x800, 0x8D5])), 'push dword 0x%X' % s, 'push dword ' + o]; t.append('iretd')
    if R.random() < 0.3:        # right behind a load of a data segment
        seg = R.choice(SEGS); sel = sel_any(level == 3); p, i = load(seg, sel, ('m',)); pre = p + pre; t.insert(0, i); settle(seg, sel)
    if R.random() < 0.12: pre += pagemod()
    return pre, t, level
def op_ss():                    # level 3: another stack segment, stack instructions in it
    c = [s for s in DATASEL if D[s]['ty'] == 2 and D[s]['dpl'] == 3 and D[s]['p']]
    s = (R.choice(c) | 3) if c and R.random() < 0.3 else 0x300 + 8 * R.randrange(6) | 3; pre, t = [], []
    if R.random() < 0.30: s = sel_any(True)
    e = R.choice([0x40, 0x40, 0x100, 0xF00, 0x3E, 0x41, 4, 2, 0, 0x10002, 0x10004, 0x10040, 0xFFFFFFFC])
    hi = R.getrandbits(16) << 16 if R.random() < 0.3 else 0
    w = R.choice(['mov', 'mov', 'lss', 'popss'])
    pre += ['mov dword [ss:MPTR], 0x%X' % (e ^ hi), 'mov word [ss:MPTR + 4], 0x%X' % s, 'mov ebp, 0x%X' % R.choice([0x20, 0x80, 0x10020]), 'mov edx, 0x%X' % rnd32()]
    if w == 'mov': pre += ['mov eax, 0x%X' % s, 'mov ecx, 0x%X' % (e ^ hi)]; t += ['mov ss, ax', 'mov esp, ecx']
    elif w == 'lss': t += ['lss esp, [ss:MPTR]']
    else: pre += ['push dword 0x%X' % s, 'mov ecx, 0x%X' % (e ^ hi)]; t += ['pop ss', 'mov esp, ecx']
    for _ in range(R.choice([1, 1, 2, 3])):
        t.append(R.choice(['push edx', 'push edx\n    pop ebx', 'push dx\n    pop bx', 'pushad\n    popad', 'call near sret', 'push dword 0x1234\n    pop dword [ss:esp]', 'pushfd\n    popfd', 'enter 8, 0\n    leave', 'mov [ebp], edx', 'mov ebx, [esp]',
                           'mov ebx, [ebp + 4]', 'pop ebx', 'push edx\n    ret 0x1234' if 0 else 'push word 0x11\n    pop bx', 'add [ebp], edx', 'xchg [esp], edx', 'push es\n    pop es' if 0 else 'inc edx']))
    t.append('mov ecx, esp\n    mov ax, 0x23\n    mov ss, ax\n    mov esp, STK3 - 0x100')
    return pre, t, 3
def op_ss0():                   # level 0: SS from any selector; no stack instruction before the old one is back
    pre, t = [], []; s = R.choice([0x10, 0x10, 0x20, 0x40, 0]) | R.choice([0, 0, 0, 3]) if R.random() < 0.35 else sel_any(); w = R.choice(['mov', 'mem', 'lss', 'pop'])
    if w == 'mov': pre += ['mov eax, 0x%X' % s]; t += ['mov ss, ax']
    elif w == 'mem': pre += ['mov word [ss:MSEL], 0x%X' % s]; t += ['mov ss, [ss:MSEL]']
    elif w == 'lss': pre += ['mov dword [ss:MPTR], STKR0 - 0x40', 'mov word [ss:MPTR + 4], 0x%X' % s]; t += ['lss esp, [ss:MPTR]']
    else: pre += ['push dword 0x%X' % s]; t += ['pop ss']
    t += ['mov ecx, ss\n    mov dx, 0x10\n    mov ss, dx']
    if R.random() < 0.5: t += ['push ecx\n    pop ebx']
    if R.random() < 0.3: seg = R.choice(SEGS); sel = sel_any(); p, i = load(seg, sel, ('m',)); pre += p; t.append(i); settle(seg, sel)
    return pre + pagemod(), t, 0
def op_sys():                   # LLDT, LTR, SLDT, STR, SMSW, LMSW, TS with x87, then a load through the LDT
    level = R.choice([0, 0, 0, 3]); pre, t = [], []; seg = R.choice(SEGS); k = R.random()
    if k < 0.55:
        s = R.choice([0x28, 0x28, 0, 3, 0x2B, sel_any()]); pre += ['mov ecx, 0x%X' % s, 'mov word [ss:MSEL], 0x%X' % s]; t.append(R.choice(['lldt cx', 'lldt [ss:MSEL]']))
        if R.random() < 0.8:
            sel = R.choice([x for x in DATASEL if x & 4]) | (3 if level else 0); p, i = load(seg, sel, ('m', 'r', 'pop')); pre += [x.replace('MSEL', 'MSEL2') for x in p]; t.append(i.replace('MSEL', 'MSEL2')); settle(seg, sel)
            if R.random() < 0.6: p, i = access(seg); pre += p; t.append(i)
        t.append('sldt dx')
        POST[len(ops)] = ['push eax', 'mov ax, 0x28', 'lldt ax', 'pop eax']
    elif k < 0.75:
        s = R.choice([0x330, 0x330, 0x330, 0x30, 0, sel_any()]); pre += ['and byte [ss:0x%X], ~2' % (GDT + 0x335)] if level == 0 and R.random() < 0.7 else []
        pre += ['mov ecx, 0x%X' % s]; t += ['ltr cx', 'str dx']
        POST[len(ops)] = ['push eax', 'and byte [ss:0x%X], ~2' % (GDT + 0x35), 'mov ax, 0x30', 'ltr ax', 'pop eax']
    elif k < 0.90 and level == 0:
        p, i = access(seg, False); pre += p + ['mov eax, cr0', 'or al, 8', 'mov cr0, eax']; t += [R.choice(['fld dword [ss:MTMP]\n    fstp st0', 'fwait', 'fnstsw ax', 'fild word [%s:4]' % seg]), 'smsw dx', 'clts']
        POST[len(ops)] = ['clts']
    else: t += [R.choice(['sldt cx', 'str cx', 'sldt [ss:MTMP]\n    mov cx, [ss:MTMP]', 'str [ss:MTMP]\n    mov cx, [ss:MTMP]', 'smsw cx', 'clts', 'sgdt [ss:MTMP]\n    mov ecx, [ss:MTMP + 2]', 'sidt [ss:MTMP]\n    mov ecx, [ss:MTMP + 2]'])]
    return pre, t, level
def op_irq():                   # an interrupt that waits while IF = 0: the place where it is taken
    level = R.choice([0, 0, 3]); pre = ['mov ebx, 0x%X' % rnd32(), 'mov edx, 0x%X' % rnd32()]; t = []; seg = R.choice(SEGS)
    ss = 0x10 if level == 0 else 0x23
    t.append(R.choice(['sti', 'sti', 'sti', 'push dword 0x3202\n    popfd', 'push dword 0x%X\n    push dword 0x%X\n    push dword .n%d\n    iretd\n.n%d:' % (0x3202, 0x08 if level == 0 else 0x1B, len(ops), len(ops))]))
    for _ in range(R.choice([1, 2, 3])):
        t.append(R.choice(['mov eax, ss\n    mov ss, ax\n    mov esp, esp\n    inc edx', 'push ss\n    pop ss\n    mov ebx, esp\n    dec ebx', 'inc edx', 'nop', 'push edx\n    pop ecx', 'cli\n    sti\n    nop', 'mov eax, ss\n    mov ss, ax\n    push ebx\n    pop ecx',
            'push ds\n    pop ds', 'mov ecx, [ss:MTMP]', 'pushfd\n    pop ecx\n    and ecx, 0x200', 'mov [ss:MTMP], esp\n    mov word [ss:MTMP + 4], ss\n    lss esp, [ss:MTMP]\n    inc ebx', 'mov eax, %s\n    mov %s, ax' % (seg, seg)]))
    t.append('cli')
    pre += ['mov al, 1', 'out 0xE8, al', 'mov ecx, 60', '.w%d: loop .w%d' % (len(ops), len(ops))]
    POST[len(ops)] = ['sti', 'nop', 'nop', 'cli']
    return pre, t, level
def op_pe0():                   # PE cleared and set again without a jump: real-mode loads of the data segments
    big = 0x338; pre = ['mov eax, 0x%X' % big] + ['mov %s, ax' % s for s in SEGS] + ['mov eax, cr0', 'mov [ss:CR0OLD], eax']; t = ['and eax, 0x7FFFFFFE', 'mov cr0, eax']
    for _ in range(R.choice([1, 2, 3])):
        s = R.choice(SEGS); v = (DATA >> 4) + R.randrange(0x280); o = R.choice([0, 1, 4, 0x3E, 0x7FE])
        t.append(R.choice(['mov cx, 0x%X\n    mov %s, cx' % (v, s), 'push word 0x%X\n    o16 pop %s' % (v, s), 'mov dword [ss:MPTR], 0x%X\n    l%s bx, [ss:MPTR]' % ((v << 16) | R.getrandbits(8), s)]))
        t.append(R.choice(['mov edx, [%s:0x%X]' % (s, o), 'add [%s:0x%X], dx' % (s, o), 'mov dl, [%s:0x%X]' % (s, o), 'mov cx, %s' % s, 'nop']))
    t += ['mov eax, [ss:CR0OLD]', 'mov cr0, eax']
    s = R.choice(SEGS); t.append(R.choice(['mov edx, [%s:0x10]' % s, 'inc dword [%s:0x20]' % s, 'mov cx, %s' % s]))
    sel = sel_any(); p, i = load(s, sel, ('r', 'm')); pre += [x for x in p if 'ss:' in x]; t += [x for x in p if 'ss:' not in x] + [i]
    for x in SEGS: cur[x] = None
    settle(s, sel); q, i = access(s, False); t += q + [i]
    POST[len(ops)] = ['push eax', 'xor eax, eax'] + ['mov %s, ax' % x for x in SEGS] + ['pop eax']
    for x in SEGS: cur[x] = None
    return pre, t, 0
def op_end():                   # a load as the last instruction of a page; the next page may be absent
    n = len(ops)
    if ENDS[0] <= 0: return op_r0()
    ENDS[0] -= 1; seg = R.choice(SEGS); sel = sel_any(); pre = ['mov eax, 0x%X' % sel, 'mov word [ss:MSEL], ax', 'mov dword [ss:MPTR], 0x%X' % rnd32(), 'mov word [ss:MPTR + 4], ax', 'push eax', 'mov ecx, 0x10']
    i, ln = R.choice([('mov %s, ax' % seg, 2), ('pop %s' % seg, 1 if seg in ('es', 'ds') else 2), ('mov %s, [ss:MSEL]' % seg, 7), ('l%s edx, [ss:MPTR]' % seg, 7 if seg in ('es', 'ds') else 8), ('mov ss, cx', 2), ('mov [ss:MTMP], edx', 7), ('add ecx, [ss:MPTR]', 7)])
    if R.random() < 0.6: pre += pmod('((opz%d - $$ + CODEB0) >> 12)' % n, 1)
    if 'ss, cx' not in i: settle(seg, sel) if seg in i else None
    ENDL[n] = (i, ln); q, j = access(seg); pre += [x for x in q if 'ss:' not in x]
    return pre + ['jmp near opy%d' % n, 'align 4096', 'times 4032 nop', 'opy%d: times %d nop' % (n, 64 - ln)], [i, 'opz%d: nop' % n, R.choice(['inc ebx', j, j])], 0
C16 = {0: 0x348, 3: 0x350}
def enter16(level):             # the descriptor of this operation's 16-bit code, the jump into it
    n = len(ops); s = C16[level]; a = 0x9A if level == 0 else 0xFA; b = '(opb%d - $$ + CODEB0)' % n; lim = 0xFFFF
    return ['mov dword [ss:GDT0 + 0x%X], ((%s & 0xFFFF) << 16) | 0x%X ;L0' % (s, b, lim), 'mov dword [ss:GDT0 + 0x%X], ((%s >> 16) & 0xFF) | 0x%X00 ;L0' % (s + 4, b, a | R.choice([0, 1])), 'mov dword [ss:OPSTART], 0'], ['jmp dword 0x%X:0' % (s | level), 'BITS 16', 'opb%d:' % n]
def leave16(level): return ['mov ecx, esp', 'mov esp, [dword ss:OPESP]', 'jmp dword 0x08:ope%d' % len(ops), 'BITS 32'] if level == 0 else ['mov ecx, esp', 'int 0x40', 'BITS 32']
def a16(seg, write_ok=True):    # an access with 16-bit addressing
    if cur.get(seg) and cur[seg].get('flat'): return [], 'nop'
    d = cur[seg] if seg in cur else None; b = d['base'] if d and 'base' in d else DATA; o = offs(d) & 0xFFFF; n = R.choice([1, 2, 2, 2, 4, 4]); sz = {1: 'byte', 2: 'word', 4: 'dword'}[n]
    reg = {1: R.choice(['al', 'cl', 'dh', 'bh', 'ch']), 2: R.choice(['ax', 'cx', 'dx']), 4: R.choice(['eax', 'ecx', 'edx'])}[n]; pre = []; k = R.random(); hi = R.getrandbits(16) << 16
    if k < 0.3: m = '0x%X' % o
    elif k < 0.75: ix = R.choice(['si', 'di', 'bx']); dd = R.choice([0, 0, 2, -2, 0x10, 0x1000]); pre = ['mov e%s, 0x%X' % (ix, hi | ((o - dd) & 0xFFFF))]; m = '%s%+d' % (ix, dd) if dd else ix
    else: x, y = R.choice([('bx', 'si'), ('bx', 'di'), ('bp', 'si'), ('bp', 'di')]); v = R.getrandbits(16); pre = ['mov e%s, 0x%X' % (x, hi | v), 'mov e%s, 0x%X' % (y, hi | ((o - v) & 0xFFFF))]; m = '%s+%s' % (x, y)
    p = '' if seg == 'ds' and 'bp' not in m and R.random() < 0.7 else seg + ':'; m = '[%s%s]' % (p, m); w = write_ok and lin_ok(b, o, 4) and (d is None or d['kind'] not in ('sys', 'cs')); k = R.random(); chk((b + o) & 0xFFFFFFFF)
    if k < 0.45 or not w: t = R.choice(['mov %s, %s' % (reg, m), 'mov %s, %s' % (reg, m), 'add %s, %s' % (reg, m), 'cmp %s %s, 0x5A' % (sz, m), 'push word %s\n    pop cx' % m, 'push dword %s\n    pop ecx' % m, 'movzx ecx, byte %s' % m, 'xor %s, %s' % (reg, m)])
    elif k < 0.75: t = R.choice(['mov %s, %s' % (m, reg), 'mov %s, %s' % (m, reg), 'mov %s %s, 0x%X' % (sz, m, R.getrandbits(7)), 'push word 0x%X\n    pop word %s' % (R.getrandbits(15), m), 'mov %s, %s' % (m.replace('[', 'word [', 1), R.choice(SEGS))])
    else: t = R.choice(['add %s, %s' % (m, reg), 'xchg %s, %s' % (m, reg), 'inc %s %s' % (sz, m), '%s %s %s, 3' % (R.choice(ALUS), sz, m), 'not %s %s' % (sz, m)])
    return pre, t
def fix16(x): return x.replace('[ss:', '[dword ss:')
def op_c16():                   # loads and accesses in 16-bit code; at level 3 the stack may be a 16-bit one
    level = R.choice([0, 3, 3]); pre, t = [], []; st16 = level == 3 and R.random() < 0.5; d0, go = enter16(level)
    if st16:
        s = 0x300 + 8 * R.randrange(6) | 3; sp = R.choice([0x40, 0x3E, 0x20, 0x100, 0xF00, 0x41, 0x10]); hi = R.choice([0, 0, R.getrandbits(16) << 16])
        for _ in range(R.choice([1, 2, 3, 4])):
            seg = R.choice(SEGS); sel = sel_any(True); k = R.random(); psel = 'push word 0x%X' % (sel if sel < 0x8000 else sel - 0x10000)
            if k < 0.35: t += [psel, 'pop %s' % seg]; settle(seg, sel)
            elif k < 0.45: t += ['push cs', 'pop %s' % seg]; cur[seg] = None
            elif k < 0.55: t += ['push ss', 'pop %s' % seg]; cur[seg] = None
            elif k < 0.75: t += [psel, 'push word 0x%X' % (R.getrandbits(12)), 'mov bp, sp', 'l%s %s, [bp]' % (seg, R.choice(['bx', 'si', 'di', 'dx'])), 'add sp, 4']; settle(seg, sel)
            elif k < 0.85: s2 = R.choice(SEGS); t += ['push %s' % s2, 'push %s' % seg, 'pop %s' % s2, 'pop %s' % seg]; cur[seg], cur[s2] = cur[s2], cur[seg]
            else: t.append(R.choice(['pusha\n    popa', 'enter 4, 0\n    leave', 'pushf\n    popf', 'push edx\n    pop ebx', 'call near .c%d_%d\n    jmp short .d%d_%d\n.c%d_%d: ret\n.d%d_%d:' % ((len(ops), len(t)) * 4), 'push dx\n    pop word [bp - 2]', 'pushad\n    popad', 'mov bp, sp\n    mov [bp - 2], dx\n    mov bx, [bp - 2]']))
            if R.random() < 0.6 and not (cur[seg] and cur[seg].get('flat')): p, i = a16(seg); pre += [x for x in p]; t.append(i)
        return d0 + pre + ['mov edx, 0x%X' % rnd32(), 'mov ebp, 0x%X' % (hi | 0x30), 'mov ax, 0x%X' % s, 'mov ss, ax', 'mov esp, 0x%X' % (hi | sp)] + go, t + leave16(3), 3
    for _ in range(R.choice([1, 1, 2])):
        seg = R.choice(SEGS); sel = sel_any(level == 3); p, i = load(seg, sel) if R.random() < 0.8 else ([], 'nop')
        if i != 'nop': settle(seg, sel)
        pre += [x.replace('MSEL', 'MSEL2') if t else x for x in p]; t.append(fix16(i.replace('MSEL', 'MSEL2') if t else i).replace('o16 pop', 'pop'))
        if t[-1].startswith('pop') and 'push dword' in ' '.join(p) and R.random() < 0.5: t[-1] = 'o32 ' + t[-1]
        if not (cur[seg] and cur[seg].get('flat')): p, i = a16(seg); pre += p; t.append(i)
        if len(t) > 2 and any(x.startswith('mov eax') for x in pre[1:]): break
    pre = [x for x in pre if not x.startswith('push')] + [x for x in pre if x.startswith('push')][:1]
    return d0 + pre + pagemod() + go, t + leave16(level), level
def op_f16():                   # far transfers with 16-bit frames
    level = R.choice([0, 0, 3]); c16 = R.random() < 0.6; o = 'o16 ' if not c16 else ''; pre, t = [], []; k = R.random(); S16 = [0x08, 0x18, 0x38, 0x48] + [c for c in CODES if D[c]['k'] <= 0x1000]
    def far16(): 
        r = R.random(); s = R.choice(S16) if r < 0.7 else R.choice(GATES + GATES2) if r < 0.92 else R.choice([0, 3, 0x7F8, 0x3BC]) if r < 0.95 else R.choice(ANYFAR)
        return s | R.choice([0, 0, 0, 3, 3, level, 1, 2] if level == 0 else [3, 3, 3, 0, 1, 2]) if s > 3 else s
    if k < 0.40:
        s = far16(); q = faroff(s, 'sretw'); pre += ['mov dword [ss:FPTR], ((%s - $$) & 0xFFFF) | 0x%X0000' % (q, s)] + ['push word 0x%X' % R.getrandbits(15) for _ in range(3)]
        t += [('call word 0x%X:%s' % (s, q)) if R.random() < 0.5 else 'call word far [ss:FPTR]', 'mov eax, esp', 'sub eax, [ss:%s]' % ('OPESP' if level == 0 else 'OPESP3')]
        if level == 0 and not c16: t.append('mov esp, [ss:OPESP]')
    elif k < 0.60:
        s = far16(); q = faroff(s, 'sback' if level == 0 else 'sint'); pre += ['mov dword [ss:FPTR], ((%s - $$) & 0xFFFF) | 0x%X0000' % (q, s)]; t.append(('jmp word 0x%X:%s' % (s, q)) if R.random() < 0.5 else 'jmp word far [ss:FPTR]')
    else:
        s = far16() if R.random() < 0.5 else R.choice([0x08, 0x1B, 0x1B, 0x39, 0x4A] if level == 0 else [0x1B, 0x1B, 0x18]); q = faroff(s, 'sback' if (s & 3) == 0 else 'sint')
        ss = {0: 0x23, 1: 0x41, 2: 0x52, 3: 0x23}[s & 3] if R.random() < 0.7 else R.choice([0x303, 0x30B, 0x313, sel_any(True)]); n = R.choice([0, 0, 2, 4]) if k < 0.8 else 0
        w = lambda v: 'push word 0x%X' % (v if v < 0x8000 else v - 0x10000)
        pre += [w(ss), w(R.choice([0x7EC0, 0x40, 0x30]))] + ['push word %d' % i for i in range(n // 2)]
        if k >= 0.8: pre.append(w(0x3002 | R.choice([0, 1, 0x40, 0x80, 0x400, 0x800, 0x8D5])))
        pre += [w(s), 'push word (%s - $$) & 0xFFFF' % q]; t.append(('iretw' if k >= 0.8 else o + ('retf' if n == 0 else 'retf %d' % n)))
    if R.random() < 0.3: seg = R.choice(SEGS); sel = sel_any(level == 3); p, i = load(seg, sel, ('m',)); pre = p + pre; t.insert(0, i); settle(seg, sel)
    if R.random() < 0.10: pre += pagemod()
    if not c16: return pre, t, level
    d0, go = enter16(level); return d0 + pre + go, [fix16(x) for x in t] + leave16(level), level
FLAT = dict(kind='data', ty=2, base=0, lim=0xFFFFFFFF, dpl=0, p=1, db=1, flat=1)
def unflat(L):
    POST[len(ops)] = ['push eax', 'xor eax, eax'] + ['mov %s, ax' % x for x in L] + ['pop eax']
    for x in L: cur[x] = None
def cleanp():
    if R.random() < 0.4: return []
    z = []
    for i in range(4):
        if R.random() < 0.7: z += ['and dword [ss:PT0 + 0x%X], ~0x60' % (0x1A0 + 4 * i), 'invlpg [ss:0x%X]' % (0x68000 + 0x1000 * i)]
    return z
def edge(p, n=4):              # an address near the start or the end of page p
    a = (p << 12) + R.choice([-4, -3, -2, -1, -1, -2, -8, -9, -5, 0, 1, 2, 0xFF6, 0xFF8, 0xFFA, 0xFFC, 0xFFD, 0xFFE, 0xFFF, R.randrange(4096), R.randrange(4096)]); return max(DATA, min(DEND - 16, a))
def flat(level): return 0x23 if level == 3 else R.choice([0x10, 0x23, 0x20])
def anyins(m, seg, a):          # one instruction on memory
    r8, r16, r32 = R.choice(['al', 'dl', 'ch', 'bh']), R.choice(['ax', 'cx', 'dx', 'bp']), R.choice(['eax', 'ecx', 'edx', 'ebp']); k = R.random()
    reg, sz = R.choice([(r8, 'byte'), (r16, 'word'), (r32, 'dword'), (r32, 'dword')]); u = R.choice(['word', 'dword']); v = r16 if u == 'word' else r32
    if k < 0.30: return R.choice(['mov %s, %s' % (reg, m), 'movzx ebp, byte %s' % m, 'movzx edx, word %s' % m, 'movsx ecx, word %s' % m, '%s %s, %s' % (R.choice(['add', 'adc', 'sub', 'and', 'or', 'xor', 'cmp']), reg, m), 'test %s, %s' % (m, reg),
        'cmp %s %s, 0x35' % (sz, m), 'push %s %s\n    pop %s' % (u, m, v), 'imul %s, %s, 0x11' % (v, m), 'bt %s %s, 13' % (u, m), 'mul %s %s' % (sz, m), 'bsf ebp, dword %s\n    cmp eax, eax' % m, 'cmp %s, %s' % (m, reg)])
    if k < 0.55: return R.choice(['mov %s, %s' % (m, reg), 'mov %s, %s' % (m, reg), 'mov %s, %s' % (m, reg), 'mov %s %s, 0x%X' % (sz, m, R.getrandbits(7)), 'push %s 0x%X\n    pop %s %s' % (u, R.getrandbits(15), u, m), 'setc byte %s' % m, 'mov word %s, %s' % (m, seg), 'push %s\n    pop %s %s' % (v, u, m)])
    if k < 0.80: return R.choice(['%s %s, %s' % (R.choice(['add', 'adc', 'sub', 'sbb', 'and', 'or', 'xor', 'xchg', 'xadd', 'cmpxchg']), m, reg), '%s %s %s' % (R.choice(['inc', 'dec', 'neg', 'not']), sz, m), '%s %s %s, 0x%X' % (R.choice(ALUS), sz, m, R.getrandbits(7)), '%s %s %s, 0x%X' % (R.choice(ALUS), sz, m, R.getrandbits(7)),
        '%s %s %s, 1' % (R.choice(['shl', 'shr', 'sar', 'rol', 'ror', 'rcl', 'rcr']), sz, m), '%s %s %s, 13' % (R.choice(['bts', 'btr', 'btc']), u, m), 'xchg %s, %s' % (m, reg), 'lock add %s %s, 1' % (sz, m)])
    if k < 0.94: return R.choice(['fild %s %s\n    fistp dword [ss:MTMP]\n    mov ecx, [ss:MTMP]' % (R.choice(['word', 'dword', 'qword']), m), 'fld %s %s\n    fstp st0' % (R.choice(['dword', 'qword', 'tword']), m), 'fild dword [ss:MTMP]\n    fistp %s %s' % (R.choice(['word', 'dword', 'qword']), m),
        'fld1\n    fstp %s %s' % (R.choice(['dword', 'qword', 'tword']), m), 'fldpi\n    fst %s %s\n    fstp st0' % (R.choice(['dword', 'qword']), m), 'fld tword %s\n    fstp tword [ss:MTMP2]\n    mov ecx, [ss:MTMP2 + 6]' % m, 'fnstcw %s\n    fldcw %s' % (m, m), 'fld1\n    fadd qword [ss:MTMP2]\n    fstp st0\n    fnstsw %s\n    fnclex' % m])
    return R.choice(['l%s %s, %s' % (R.choice([x for x in SEGS if x != 'ds' or 1]), r32, m), 'sgdt %s' % m, 'sidt %s' % m, 'lgs dx, %s' % m, 'bound eax, %s' % m, 'verr word %s' % m])
def op_pg():
    level = R.choice([0, 3, 3]); seg = R.choice(SEGS); s = flat(level); p = R.randrange(0x68, 0x6C); pre = ['mov eax, 0x%X' % s, 'mov %s, ax' % seg]; t = []; regs = ['esi', 'edi', 'ebx']; R.shuffle(regs)
    unflat([seg])
    for j in range(R.choice([1, 1, 2, 3])):
        a = edge(R.choice([p, p, p + 1 if p < 0x6B else p])); ix = regs[j]; dd = R.choice([0, 0, 4, -0x80, 0x1234]); pre.append('mov %s, 0x%X' % (ix, a - dd)); chk(a); q = '' if seg == 'ds' and R.random() < 0.8 else seg + ':'
        i = anyins('[%s%s%+d]' % (q, ix, dd) if dd else '[%s%s]' % (q, ix), seg, a); t.append(i)
        if re.match(r'(l[a-z]s|bound|verr)', i): break
    pre += ['mov eax, 0x%X' % rnd32(), 'mov ecx, 0x%X' % rnd32(), 'mov edx, 0x%X' % rnd32(), 'mov ebp, 0x%X' % rnd32()]
    return pre + cleanp() + (pmod(p, R.choice([1, 1, 1, 2, 2, 4])) if R.random() < 0.65 else []), t, level
def op_rep():
    level = R.choice([0, 3]); p = R.randrange(0x68, 0x6C); s = R.choice(['b', 'w', 'd', 'd']); w = {'b': 1, 'w': 2, 'd': 4}[s]; df = R.random() < 0.25; n = R.choice([0, 1, 2, 3, 4, 5, 7, 8, 9, 12, 16, 17, 33]); L = n * w
    def ad():
        a = (R.choice([p, p, p + 1 if p < 0x6B else p]) << 12) + R.choice([-L, -L + w, -w, -1, 0, 0, 1, 2, 3, -L // 2, 0xFF0, R.randrange(4096)]); a = max(DATA, min(DEND - L - 8, a)); return a + (L - w if df else 0)
    x, y = ad(), ad(); ins = R.choice(['movs', 'movs', 'movs', 'stos', 'stos', 'lods', 'scas', 'cmps']); rp = {'movs': 'rep ', 'stos': 'rep ', 'lods': 'rep '}.get(ins) or R.choice(['repe ', 'repne ']); rp = rp if R.random() < 0.9 else ''
    k = R.random(); pre = []
    if k < 0.7:
        for g0 in ('ds', 'es'): pre += ['mov eax, 0x%X' % flat(level), 'mov %s, ax' % g0]; unflat(['ds', 'es', 'fs'])
    else:
        for g0, a in (('ds', x), ('es', y)):
            c = [z for z in DATASEL if D[z]['ty'] in (0, 2) and D[z]['p'] and D[z]['dpl'] >= level]; z = R.choice(c) | (3 if level else 0); pre += ['mov eax, 0x%X' % z, 'mov %s, ax' % g0]; cur[g0] = D[z & ~3]
        x = (R.choice([D[c0 & ~3]['lim'] - L, D[c0 & ~3]['lim'] - L + 1, D[c0 & ~3]['lim'] - w, 0, 1]) if (c0 := R.choice(c)) else 0) & 0xFFFFF; y = max(0, min(cur['es']['lim'], 0xFFF) - R.choice([L, L - 1, L + w, 0])); y = y if lin_ok(cur['es']['base'], y, L + 4) else 0
        x += L - w if df else 0; y += L - w if df else 0
    eb = 0 if k < 0.7 else cur['es']['base']; chk(eb + y); ov = ''
    if ins in ('movs', 'cmps', 'lods') and R.random() < 0.3: g0 = R.choice(['es', 'ss', 'fs']); ov = g0 + ' '; pre += ['mov eax, 0x%X' % flat(level), 'mov fs, ax'] if g0 == 'fs' else []; unflat(['ds', 'es', 'fs']) if g0 == 'fs' else None
    if ov == 'ss ' and k >= 0.7: x = 0x68000 + (x & 0xFFF)
    if ins in ('scas', 'cmps') and R.random() < 0.6: pre += ['mov dword [ss:0x%X], 0x%X' % ((eb + y) & ~3, rnd32())]
    pre += ['mov esi, 0x%X' % (x & 0xFFFFFFFF), 'mov edi, 0x%X' % (y & 0xFFFFFFFF), 'mov ecx, %d' % n, 'mov eax, 0x%X' % rnd32()]
    pre += (pmod(p, R.choice([1, 1, 2, 4])) if R.random() < 0.6 else []) + (['std'] if df else [])
    return cleanp() + pre, ['%s%s%s%s' % (ov, rp, ins, s), 'mov ebx, esi'], level
def op_stk():                   # level 3: stack instructions with the stack at a page's edge
    p = R.randrange(0x69, 0x6C); a = (p << 12) + R.choice([0, 1, 2, 3, 4, 6, 8, 0x10, 0x1C, 0x20, -2, -4]); pre = ['mov eax, 0x%X' % rnd32(), 'mov ebx, 0x%X' % rnd32(), 'mov ebp, 0x%X' % (a + R.choice([0, 4, 8, -4])), 'mov edx, sret', 'mov dword [ss:MTMP], sret']; t = ['mov esp, 0x%X' % a]
    if R.random() < 0.3: s = R.choice([0x303, 0x30B, 0x313, 0x31B, 0x323, 0x32B]); a = R.choice([4, 2, 6, 8, 0x10, 0x20, 0x12, 0x22]); pre += ['mov ecx, 0x%X' % s]; t = ['mov ss, cx', 'mov esp, 0x%X' % (a | (R.getrandbits(16) << 16 if R.random() < 0.4 else 0))]; t.append(R.choice(['pushad', 'pusha', 'push ebx', 'push bx', 'enter 8, 0', 'enter 4, 1', 'enter 6, 3', 'call near sret', 'pop ebx', 'popad', 'popa', 'leave', 'push dword 1\n    push word 2\n    push ebx', 'pushfd', 'o16 enter 4, 2']))
    else: t.append(R.choice(['pushad', 'pusha', 'push ebx', 'push bx', 'enter 8, 0', 'enter 4, 1', 'enter 6, 3', 'call near sret', 'call near edx', 'call near [ss:MTMP]' if 0 else 'call edx', 'pop ebx', 'popad', 'popa', 'leave', 'push dword 1\n    push word 2\n    push ebx', 'pushfd\n    popfd', 'push dword [esp]', 'pop dword [esp]', 'pop dword [esp + 4]', 'push es\n    pop fs' if 0 else 'push word 3\n    o16 pop fs', 'o16 enter 4, 2', 'push esp', 'pop esp', 'xchg [esp - 2], ebx', 'mov [esp - 3], ebx']))
    for x in SEGS: cur[x] = None if x == 'fs' else cur[x]
    chk(a if a > 0x1000 else SAREA); t.append('mov ecx, esp'); t.append('mov ax, 0x23\n    mov ss, ax\n    mov esp, STK3 - 0x100')
    return pre + cleanp() + (pmod(R.choice([p, p, p - 1]), R.choice([1, 1, 2, 4])) if R.random() < 0.6 else []), t, 3
def op_int():                   # software interrupts and I/O by level and IOPL
    level = R.choice([0, 3, 3, 3]); pre = ['mov eax, 0x%X' % rnd32(), 'mov edx, 0xF8']; t = [R.choice(['int3', 'int 3', 'into', 'mov al, 0x7F\n    add al, 1\n    into', 'int 0x20', 'int 0x42', 'bound eax, [ss:0x%X]' % (DATA + 0x100), 'int 0x4F', 'cli', 'sti', 'cli\n    sti\n    cli', 'in al, dx', 'out dx, al', 'in eax, 0xF0', 'hlt' if level else 'nop', 'pushfd\n    pop ecx',
        'push dword 0x4ED7\n    popfd\n    pushfd\n    pop ecx\n    and ecx, 0x7FFFF', 'push word 0x4ED7\n    popf\n    pushfd\n    pop ecx\n    and ecx, 0x7FFFF', 'mov eax, cr0', 'mov cr3, eax' if level else 'nop', 'lgdt [ss:0x68000]' if level else 'nop', 'invd', 'mov ecx, dr7\n    xor ecx, ecx', 'ud2', 'db 0xF1' if 0 else 'aam 0', 'div byte [ss:0x%X]' % (DATA + 0x40), 'xor ecx, ecx\n    div ecx', 'mov ecx, 0x80000000\n    cdq\n    idiv ecx'])]
    t.append('cli' if level == 0 else 'nop'); POST[len(ops)] = ['push dword 2', 'popfd']; return pre, t, level
import re
POST, ENDL, ENDS = {}, {}, [6]
def op_v86():
    n = len(V86); V86.append(None); t = []; sg = {}
    for _ in range(R.choice([1, 2, 3, 4])):
        s = R.choice(SEGS); v = R.choice([DATA >> 4, (DATA >> 4) + R.randrange(0x300), 0x6800, 0x6900]); k = R.random()
        t.append(R.choice(['mov ax, 0x%X\n    mov %s, ax' % (v, s), 'push word 0x%X\n    pop %s' % (v, s), 'mov dword [ss:bp], 0x%X\n    l%s bx, [ss:bp]' % ((v << 16) | (R.getrandbits(8) & ~3), s)])); sg[s] = v
        o = R.choice([0, 1, 4, 0x10, 0x3F, 0x800, 0xFFC, 0x1000]) if v < 0x6C00 else 0
        acc = ['mov cx, [%s:0x%X]' % (s, o), 'mov edx, [%s:0x%X]' % (s, o), 'add dl, [%s:0x%X]' % (s, o), 'mov ax, %s' % s, 'mov al, [%s:0x%X]' % (s, o)]
        if (v << 4) + o + 4 < DEND: acc += ['mov [%s:0x%X], dx' % (s, o), 'inc word [%s:0x%X]' % (s, o), 'add [%s:0x%X], cl' % (s, o)]
        if R.random() < 0.15: acc = ['mov cx, [%s:0xFFFF]' % s, 'mov edx, [%s:0xFFFE]' % s]
        t.append(R.choice(acc))
    t.append(R.choice(['int 0x40', 'hlt', 'int 0x40', 'cli', 'mov eax, cr0', 'call 0x%X:0' % ((CODEB + 0) >> 4) if 0 else 'int 0x40', 'lar ax, bx', 'pushf\n    int 0x40']))
    V86[n] = t; iopl = R.choice([0x3000, 0x3000, 0])
    pre = ['mov ecx, 0x%X' % rnd32(), 'mov edx, 0x%X' % rnd32(), 'mov ebx, 0x%X' % rnd32(), 'mov ebp, 0x40']
    pre += ['push dword 0x%X' % (DATA >> 4)] * 4 + ['push dword 0x%X' % (SAREA >> 4), 'push dword 0x800', 'push dword 0x%X' % (0x20002 | iopl), 'push dword v86_%d_seg' % n, 'push dword v86_%d_ip' % n]
    for s in SEGS: cur[s] = None
    if R.random() < 0.10: pre = pagemod() + pre
    return pre, ['iretd'], 0
V86 = []
g += [0] * (106 - len(g))
g[102] = desc(TSS, 0x67, 0x89, 0); g[103] = desc(DATA, 0xFFFFF, 0x93, 12)
# SS descriptors of the S operations, call gates
for i in range(6):
    small = R.random() < 0.5; db = R.random() < 0.6
    g[96 + i:96 + i + 1] = [desc(SAREA + 0x100 * R.randrange(4), R.choice([0x3F, 0x7F, 0xFFF, 0x13]) if small else R.choice([0xFFFF, 0xFFF]), 0xF2 | (R.random() < 0.5), 4 if db else 0)]
for i in range(8):
    tgt = R.choice(CODES + [0x08, 0x38, 0x48, 0x18] + ([R.choice(ANYSEL)] if R.random() < 0.2 else []))
    GATES.append((88 + i) * 8); D[(88 + i) * 8] = dict(kind='gate', tgt=tgt, dpl=R.choice([0, 3, 3, 3]), n=R.choice([0, 0, 1, 3]), p=R.random() > 0.1, t286=False)
g += [0] * (120 - len(g)); GATES2 = []
for i in range(8):
    tgt = R.choice([c for c in CODES if D[c]['k'] <= 0x1000] + [0x08, 0x38, 0x48, 0x18]); GATES2.append((107 + i) * 8)
    D[(107 + i) * 8] = dict(kind='gate', tgt=tgt, dpl=R.choice([0, 3, 3, 3]), n=R.choice([0, 0, 1, 3]), p=R.random() > 0.1, t286=True)
CL = [('r0', op_r0, 34), ('r3', op_r3, 20), ('far', op_far, 16), ('ss', op_ss, 7), ('v86', op_v86, 5), ('ss0', op_ss0, 4), ('sys', op_sys, 6), ('irq', op_irq, 5), ('pe0', op_pe0, 2), ('end', op_end, 2), ('c16', op_c16, 22), ('f16', op_f16, 14), ('pg', op_pg, 34), ('rep', op_rep, 22), ('stk', op_stk, 10), ('int', op_int, 5)]
if only: CL = [c for c in CL if c[0] in only[0]]
T = []
for n in range(nops):
    name, f, _ = R.choices(CL, [c[2] for c in CL])[0]
    pre, t, level = f(); ops.append((name, t))
    a = ['', 'op%d:                                    ; %s' % (n, name), '    mov dword [ss:OPSTART], opi%d' % n, '    mov dword [ss:OPENDV], ope%d' % n, '    mov dword [ss:OPNUM], %d' % n]
    if level == 3:              # the setup runs at level 3 too: its pushes belong to that stack
        a += ['    push dword 0x23', '    push dword STK3 - 0x100', '    push dword 0x%X' % (0x3002 if name == 'irq' else R.choice([0x3002, 0x0002, 0x3002])), '    push dword 0x1B', '    push dword opp%d' % n, '    mov dword [ss:OPESP3], STK3 - 0x100', '    iretd', 'opp%d:' % n]
        # (the page table and INVLPG are level 0's: the page is taken away before)
        z = [x for x in pre if 'PGFIX' in x or 'invlpg' in x or 'and dword [ss' in x or 'PGOLD' in x or 'PT0' in x or x.endswith(';L0')]; pre = [x for x in pre if x not in z]; a[5:5] = ['    ' + x for x in z]
    if n in CHK: a.append('    mov dword [ss:CHKA], 0x%X' % max(DATA, min(DEND - 80, (CHK[n] & ~3) - 32)))
    a += ['    ' + x for x in pre]; a.append('opi%d:' % n); a += ['    ' + x for x in t]
    if level == 3: a.append('    int 0x40')
    a += ['ope%d:' % n] + ['    ' + x for x in POST.get(n, [])] + ['    call opend']
    if n % 100 == 99: a.append('    call memsum')
    T += a
for i, s in enumerate(GATES2):
    d = D[s]; g[107 + i] = ('gate', d['tgt'], faroff(d['tgt'], 'sretw'), (0x80 if d['p'] else 0) | (d['dpl'] << 5) | 0x04, d['n'])
for i, s in enumerate(GATES):
    d = D[s]; g[88 + i] = ('gate', d['tgt'], faroff(d['tgt'], 'sretf'), (0x80 if d['p'] else 0) | (d['dpl'] << 5) | 0x0C, d['n'])
def words(tab, name):
    r = [name + ':']
    for x in tab:
        if isinstance(x, tuple): r.append('    dw (%s - $$) & 0xFFFF, 0x%X, 0x%X, 0' % (x[2], x[1] | R.choice([0, 3]), x[4] | (x[3] << 8)))
        else: r.append('    dd 0x%08X, 0x%08X' % (x & 0xFFFFFFFF, x >> 32))
    return r
A = '''; p2i_sv_%d.asm - written by gen_sysrand.py %d (P2i Lab): %d random operations on segments; see gen_sysrand.py. One word on port E4 for each.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
STK3    equ 0x%X
OPSTART equ 0x%X
OPENDV  equ OPSTART + 4
OPNUM   equ OPSTART + 8
OPESP   equ OPSTART + 12
OPESP3  equ OPSTART + 16
PGFIX   equ OPSTART + 20
FDIG    equ OPSTART + 24
HITS    equ OPSTART + 28
MSEL    equ OPSTART + 32
MSEL2   equ OPSTART + 36
MPTR    equ OPSTART + 40
FPTR    equ OPSTART + 48
BACK    equ OPSTART + 56
CSSEEN  equ OPSTART + 64
FCNT    equ OPSTART + 68
MTMP    equ OPSTART + 72
PGOLD   equ OPSTART + 80
MTMP2   equ OPSTART + 96
CR0OLD  equ OPSTART + 84
CHKA    equ OPSTART + 88
PT0     equ 0x1000
%%macro MIX 1
%%if VERB
    push eax
    mov eax, %%1
    out DATA_PORT, eax
    pop eax
%%endif
    xor ebx, %%1
    rol ebx, 7
    lea ebx, [ebx + ebx * 4 + 0x35]
%%endmacro
''' % (seed, seed, nops, STK3, VARS)
A += 'VERB equ %d\n%%define SUPT %d\n%%define FORCE %s\n' % (verb, SUPT, ([x[6:] for x in sys.argv if x.startswith('force=')] + ['0'])[0])
A += '''    jmp near start
; ---- where the far transfers go: offsets below 64 KB, the same instructions in 32-bit and in 16-bit code
%macro HIT 0
    inc dword [ss:HITS]
    mov [ss:CSSEEN], cs
%endmacro
align 16
sretf32: HIT
    retf
align 16
sback32: HIT
    jmp dword far [ss:BACK]
align 16
sint32: HIT
    int 0x40
align 16
sret: ret
align 16
sretw32: HIT
    o16 retf
align 16
sret16: o16 ret
BITS 16
%macro HIT16 0
    a32 inc dword [dword ss:HITS]
    a32 mov [dword ss:CSSEEN], cs
%endmacro
align 16
sretf16: HIT16
    o32 retf
align 16
sback16: HIT16
    a32 jmp dword far [dword ss:BACK]
align 16
sint16: HIT16
    int 0x40
align 16
sretw16: HIT16
    retf
BITS 32
; ---- faults and INT 40h: stubs of 16 bytes
align 16
hv:
%assign v 0
%rep 0x48
    align 16
%if !((v == 8) || ((v >= 10) && (v <= 14)) || (v == 17))
    push dword 0
%endif
    push dword v
    jmp near hcommon
%assign v v + 1
%endrep
align 16
hcommon:
    pushad
    mov ebp, esp
    cmp dword [ebp + 32], 0x40
    je near .skip
    mov ebx, [ss:FDIG]
    cmp dword [ebp + 32], 0x41
    jne short .z
    MIX [ebp + 32]                          ; the interrupt: where it was taken, then on
    mov eax, [ebp + 40]
    sub eax, [ss:OPSTART]
    MIX eax
    movzx eax, word [ebp + 44]
    MIX eax
    mov eax, [ebp + 48]
    and eax, 0x37FC5
    MIX eax
    mov [ss:FDIG], ebx
    popad
    add esp, 8
    iretd
.z:
    MIX [ebp + 32]
    MIX [ebp + 36]
    mov eax, [ebp + 40]
    sub eax, [ss:OPSTART]
    test dword [ebp + 48], 0x20000
    jz .a
    movzx eax, word [ebp + 40]              ; V86: IP as it is
.a: MIX eax
    movzx eax, word [ebp + 44]
    MIX eax
    mov eax, [ebp + 48]
    and eax, 0x37DC5                        ; (without AF, bit 1 and RF)
    mov ecx, eax
    MIX eax
    test ecx, 0x20000
    jnz .o
    test byte [ebp + 44], 3
    jnz .o
    lea eax, [ebp + 52]                     ; the same level: where the frame stands
    sub eax, [ss:OPESP]
    MIX eax
    jmp short .p
.o: mov eax, [ebp + 52]
    MIX eax
    movzx eax, word [ebp + 56]
    MIX eax
    test ecx, 0x20000
    jz .p
    movzx eax, word [ebp + 60]
    MIX eax
    movzx eax, word [ebp + 64]
    MIX eax
    movzx eax, word [ebp + 68]
    MIX eax
    movzx eax, word [ebp + 72]
    MIX eax
.p: cmp dword [ebp + 32], 14
    jne .f
    mov eax, cr2
    mov ecx, eax
    shr ecx, 14
    cmp eax, 0x60000
    jae .c
    and al, 0xF0
.c: MIX eax
.f: mov [ss:FDIG], ebx
    inc dword [ss:FCNT]
    cmp dword [ebp + 32], 14
    jne .skip
    mov eax, [ss:PGFIX]
    test eax, eax
    jz .skip
    call pageback
    popad                                   ; the page is there again: the instruction starts anew
    add esp, 8
    iretd
.skip:
    popad
    mov esp, [ss:OPESP]
    jmp dword [ss:OPENDV]
pageback:                                   ; EAX = the page's address
    push ecx
    mov ecx, eax
    shr ecx, 12
    push dword [ss:PGOLD]
    pop dword [ss:0x1000 + ecx * 4]
    invlpg [ss:eax]
    mov dword [ss:PGFIX], 0
    pop ecx
    ret
; ---- the end of an operation
opend:
    pushfd
    pushad
    mov ebp, esp
    mov ax, 0x10
    mov eax, [ss:PGFIX]
    test eax, eax
    jz .n
    call pageback
.n: mov ebx, [ss:OPNUM]
%if VERB
    lea eax, [ebx + 0xCA000000]
    out DATA_PORT, eax
%endif
    MIX [ebp]
    MIX [ebp + 4]
    MIX [ebp + 8]
    MIX [ebp + 16]
    MIX [ebp + 20]
    MIX [ebp + 24]
    MIX [ebp + 28]
    mov eax, [ebp + 32]
    and eax, 0xCC5
    MIX eax
    lea eax, [ebp + 40]
    sub eax, [ss:OPESP]
    MIX eax
    xor eax, eax
    mov ax, es
    MIX eax
    mov ax, ds
    MIX eax
    mov ax, fs
    MIX eax
    mov ax, gs
    MIX eax
    mov ax, ss
    MIX eax
    MIX [ss:FDIG]
    MIX [ss:HITS]
    movzx eax, word [ss:CSSEEN]
%if VERB
    xor esi, esi
    mov ecx, 3
.d0: mov edx, [ss:PT0 + 0x1A0 + ecx * 4]
    shr edx, 5
    and edx, 3
    lea esi, [esi * 4 + edx]
    dec ecx
    jns .d0
    shl esi, 16
    or eax, esi
%endif
    MIX eax
    xor eax, eax
%if FORCE
    mov esi, FORCE
%else
    mov esi, [ss:CHKA]
%endif
    test esi, esi
    jz short .m1
    mov ecx, 20
.m0: xor eax, [ss:esi]
    rol eax, 5
    lea eax, [eax + eax * 2 + 1]
    add esi, 4
    dec ecx
    jnz .m0
.m1: MIX eax
    mov dword [ss:CHKA], 0
    mov eax, ebx
    out DATA_PORT, eax
    mov dword [ss:FDIG], 0
    mov dword [ss:HITS], 0
    mov dword [ss:CSSEEN], 0
    popad
    popfd
    cld
    mov eax, [ss:OPNUM]
    imul eax, eax, 0x01010101
    lea ecx, [eax + 0x22222222]
    lea edx, [eax + 0x33333333]
    lea ebx, [eax + 0x44444444]
    lea ebp, [eax + 0x55555555]
    lea esi, [eax + 0x66666666]
    lea edi, [eax + 0x77777777]
    add eax, 0x10
    ret
memsum:                                     ; the data and the descriptors (their Accessed bits)
    pushfd
    pushad
    xor ebx, ebx
    mov esi, DATA0
.l: xor ebx, [ss:esi]
    rol ebx, 5
    lea ebx, [ebx + ebx * 2 + 1]
    add esi, 4
    cmp esi, DATA0 + 0x4000
    jb .l
%if VERB
    mov eax, ebx
    out DATA_PORT, eax
%endif
    mov esi, GDT0
.g: xor ebx, [ss:esi]
    rol ebx, 5
    lea ebx, [ebx + ebx * 2 + 1]
    add esi, 4
    cmp esi, GDT0 + 0x3C0
    jb .g
%if VERB
    mov eax, ebx
    out DATA_PORT, eax
%endif
    mov esi, LDT0
.d: xor ebx, [ss:esi]
    rol ebx, 5
    lea ebx, [ebx + ebx * 2 + 1]
    add esi, 4
    cmp esi, LDT0 + 0x100
    jb .d
    mov eax, ebx
    out DATA_PORT, eax
    popad
    popfd
    ret
start:
    cli
    cld
    mov esp, STKR0
    mov edi, GDT0
    mov esi, CODEB0 + gdt0
    mov ecx, (gdt0_end - gdt0) / 4
    rep movsd
    mov edi, LDT0
    mov esi, CODEB0 + ldt0
    mov ecx, 64
    rep movsd
    lgdt [CODEB0 + gdtr]
    jmp dword 0x08:.r
.r: mov ax, 0x10
    mov ss, ax
    mov ds, ax
    mov es, ax
    mov ax, 0x28
    lldt ax
    xor eax, eax
    mov edi, TSS0
    mov ecx, 26
    rep stosd
    mov dword [TSS0 + 4], STK00
    mov dword [TSS0 + 8], 0x10
    mov dword [TSS0 + 12], STK10
    mov dword [TSS0 + 16], 0x41
    mov dword [TSS0 + 20], STK20
    mov dword [TSS0 + 24], 0x52
    mov word [TSS0 + 102], 0x68
    mov ax, 0x30
    ltr ax
    xor ecx, ecx
.i: mov eax, ecx
    shl eax, 4
    add eax, hv
    mov edx, eax
    and eax, 0xFFFF
    or eax, 0x00080000
    mov [IDT0 + ecx * 8], eax
    mov eax, edx
    and eax, 0xFFFF0000
    mov ax, 0x8E00
    cmp ecx, 0x40
    jne .j
    mov ax, 0xEE00
.j: mov [IDT0 + ecx * 8 + 4], eax
    inc ecx
    cmp ecx, 0x48
    jb .i
    lidt [CODEB0 + idtr]
    mov edi, DATA0 - 0x100                  ; the data: a pattern
    mov eax, 0x9E3779B9
.w: mov [edi], eax
    imul eax, eax, 1664525
    add eax, 1013904223
    add edi, 4
    cmp edi, 0x6F000
    jb .w
    xor eax, eax
    mov edi, OPSTART
    mov ecx, 32
    rep stosd
    mov word [BACK + 4], 0x08
    xor eax, eax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ds, ax
    mov al, 0x41
    out 0xF4, al
%if SUPT
    and dword [ss:PT0 + 0x61 * 4], ~4
    and dword [ss:PT0 + 0x62 * 4], ~4
    and dword [ss:PT0 + 0x63 * 4], ~4
    invlpg [ss:0x61000]
    invlpg [ss:0x62000]
    invlpg [ss:0x63000]
%endif
    mov dword [ss:OPESP], STKR0
    mov eax, 1
    mov ecx, 2
    mov edx, 3
    mov ebx, 4
    mov ebp, 5
    mov esi, 6
    mov edi, 7
'''
for k, v in dict(DATA0=DATA, GDT0=GDT, LDT0=LDT, IDT0=IDT, TSS0=TSS, STK00=STK0, STK10=STK1, STK20=STK2, STKR0=STKR, CODEB0=CODEB).items(): A = A.replace('ORG 0\n', 'ORG 0\n%-7s equ 0x%X\n' % (k, v), 1)
B = '\n'.join(T).replace('    mov dword [ss:OPENDV], ', '    mov dword [ss:BACK], ')   # BACK = the end's address, for the far jumps back; OPENDV the same
B = '\n'.join(x if '[ss:BACK], ope' not in x else x + '\n' + x.replace('[ss:BACK]', '[ss:OPENDV]') for x in B.split('\n'))
A += B + '''
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $
BITS 16
'''
for n, t in enumerate(V86):
    A += 'align 16\nv86_%d:\nv86_%d_seg equ (CODEB0 + 0) >> 4\nv86_%d_ip equ v86c_%d - 0\n' % (n, n, n, n)
A = A.replace('v86_', 'v86_')
A += 'BITS 32\nalign 8\ngdtr: dw 0x%X\n    dd GDT0\nidtr: dw 0x47 * 8 + 7\n    dd IDT0\nalign 8\n' % (len(g) * 8 - 1)
A += '\n'.join(words(g, 'gdt0')) + '\ngdt0_end:\n' + '\n'.join(words(l, 'ldt0')) + '\n'
# the V86 code must lie in the first 64 KB of the code: it goes in front of the operations
v = ['BITS 16']
for n, t in enumerate(V86): v += ['v86c_%d:' % n] + ['    ' + x for x in t]
v += ['BITS 32']
A = A.replace('start:\n    cli\n    cld\n', '\n'.join(v) + '\nstart:\n    cli\n    cld\n', 1)
for k in sorted(D): A += '; SEL %03x %s\n' % (k, ' '.join('%s=%s' % (a, ('%x' % b if a in ('base', 'lim', 'tgt', 'k', 'ty') else b)) for a, b in D[k].items()))
for i in range(6): A += '; SEL %03x S-stack %016x\n' % ((96 + i) * 8, g[96 + i])
name = 'p2i_sv_%d' % seed + ('v' if verb else '') + ([x[4:] for x in sys.argv if x.startswith('tag=')] + [''])[0]
open('%s/%s.asm' % (out, name), 'w', newline='\n').write(A)
flat = {'base': '0x00000000', 'limit': '0xffffffff', 'flags': '0x29e0'}
json.dump({'asm': name + '.asm', 'requires_x87': True, 'start_mode': 'protected', 'cr0': '0x80010011' if WP else '0x80000011', 'cr3': 0, 'eip': 0,
           'initial_selectors': {'CS': '0x0008', 'DS': '0x0010', 'SS': '0x0010', 'ES': '0x0010', 'FS': '0x0010', 'GS': '0x0010'}, 'd_init': 1, 'cycles': 20000000,
           'seg_cache': dict(CS={'base': '0x00010000', 'limit': '0xffffffff', 'flags': '0xa9e0'}, **{s: flat for s in ('DS', 'SS', 'ES', 'FS', 'GS')}),
           'page_tables': [['0x00000000', '0x00000000', 128, 'RWU']]}, open('%s/%s.json' % (out, name), 'w'), indent=1)
print(name, 'operations', nops, {k: sum(1 for o in ops if o[0] == k) for k, _, _ in CL}, 'V86', len(V86))
