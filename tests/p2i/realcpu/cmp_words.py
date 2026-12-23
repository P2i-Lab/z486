# cmp_words.py OURS.w REAL.w PROGRAM.asm [MAX]: the two runs of a "verb" program of gen_sysrand.py, operation by operation; what a 386 / 486 is known
# (or documented) to do in another way than the later processor that is the reference is counted apart, the rest is printed:
#   cr2   a page fault on a descriptor: the 386's microcode reads the high dword first (CR2 + 4)
#   rmwW  the read of a read-modify-write: bit 1 of the page fault's error code (a later processor asks for the write at once)
#   rmwG  the same on a segment that cannot be written, or beyond its limit for the write: the later processor gives #GP before the page fault
#   pusha the 386's PUSHA writes the lowest register first: CR2 of a page fault, and the memory below the stack behind a fault
#   repfl REPE / REPNE CMPS / SCAS: the flags pushed by a fault are the last element's (the 386's microcode keeps no copy); later: those before
#   undfl flags that an earlier instruction of the operation leaves undefined, pushed by a fault
#   x87a  the address of a page fault of an x87 store: another double word of the same operand, on the same page
#   abit  the A bit of a page's table entry (a later processor also sets it for reads that are not used)
#   bound the 386's microcode reads both bounds before it compares; later: #BR behind the lower one alone
#   popa  the 386's POPA writes each register as it comes: a fault part way leaves the first ones written (the restarted one writes them again)
#   ssrpl SS and a selector whose RPL is not CPL: refused before the descriptor is read (the 486's manual, the 386's PLA); the later one reads it
import sys, re
END = ['op', 'edi', 'esi', 'ebp', 'ebx', 'edx', 'ecx', 'eax', 'flags', 'desp', 'es', 'ds', 'fs', 'gs', 'ss', 'fdig', 'hits', 'csseen', 'sum']
N = 19
if 'CHKA' in open(sys.argv[3]).read(): END.insert(18, 'mem'); N = 20
def split(fn):
    w = [int(x, 16) for x in open(fn).read().split()]; r = {}; i = 0; n = 0
    while i < len(w):
        j = i
        while j < len(w) and w[j] != 0xCA000000 + n: j += 1
        if j >= len(w): r[n] = (w[i:], []); break
        r[n] = (w[i:j], w[j:j + N]); i = j + N
        if n % 100 == 99: r['mem%d' % n] = (w[i:i + 3], []); i += 3
        n += 1
    return r
def recs(f):                    # the fault words -> records (vec, err, off, cs, flags, rest, cr2)
    r, i = [], 0
    while i < len(f):
        v = f[i]
        if v == 0x41: r.append(('irq',) + tuple(f[i + 1:i + 4])); i += 4; continue
        if i + 5 > len(f): r.append(('?',) + tuple(f[i:])); break
        fl = f[i + 4]; n = 11 if fl & 0x20000 else 7 if f[i + 3] & 3 else 6; b = f[i:i + n]; i += n; c = None
        if v == 14: c = f[i] if i < len(f) else None; i += 1
        r.append((v, b[1], b[2], b[3], b[4], tuple(b[5:]), c))
    return r
a, b = split(sys.argv[1]), split(sys.argv[2]); src = open(sys.argv[3]).read(); mx = int(sys.argv[4]) if len(sys.argv) > 4 else 6
sel = dict(re.findall(r'\n; SEL (\w+) ([^\n]*)', src)); prev = {}; nd = 0; pa = 0; known = dict(cr2=0, rmwW=0, rmwG=0, ssrpl=0, pusha=0, repfl=0, undfl=0, x87a=0, abit=0, bound=0, popa=0); classes = {}
RMW = re.compile(r'^(o16 |lock )?((add|adc|sub|sbb|xchg|inc|dec|not|neg|xadd|cmpxchg|and|or|xor|shl|shr|sar|rol|ror|rcl|rcr|bts|btr|btc) (byte |word |dword )?\[|xchg \w+, \[)')
for k in b:
    if k not in a: print('op', k, 'not reached by ours'); break
    fa, ea = a[k]; fb, eb = b[k]
    if N == 20 and not isinstance(k, str) and len(ea) == N == len(eb):
        if (ea[17] ^ eb[17]) & 0x550000 & ~pa: known['abit'] += 1
        pa = (ea[17] ^ eb[17]) & 0x550000; ea = ea[:17] + [ea[17] & 0xAAFFFF] + ea[18:]; eb = eb[:17] + [eb[17] & 0xAAFFFF] + eb[18:]
    if isinstance(k, str):
        if fa != fb: print(k, 'data, GDT, LDT (sums, one behind the other): ours', ' '.join('%08x' % x for x in fa), '| real', ' '.join('%08x' % x for x in fb))
        continue
    d = [(END[i], x, y) for i, (x, y) in enumerate(zip(ea, eb)) if x != y and END[i] not in ('fdig', 'sum')]
    new = [z for z in d if prev.get(z[0]) != (z[1], z[2])]; prev = {z[0]: (z[1], z[2]) for z in d}
    if fa == fb and not new and len(ea) == len(eb): continue
    m = re.search(r'\nop%d: +; (\w+)(.*?)\nope%d:' % (k, k), src, re.S); cl = m.group(1) if m else '?'; txt = m.group(2) if m else ''
    t = [x.strip() for x in txt.split('\n') if x.strip() and 'OPSTART' not in x and 'OPENDV' not in x and 'BACK]' not in x and 'OPNUM' not in x]
    v86 = ''.join(re.findall(r'\n%s:\n(.*?)\n(?=v86c_|BITS)' % x, src, re.S)[0] for x in re.findall(r'v86c_\d+', ' '.join(t).replace('v86_', 'v86c_').replace('_ip', ''))[:1]) if cl == 'v86' else ''
    if cl == 'v86': q = re.search(r'v86_(\d+)_ip', ' '.join(t)); q = q and re.search(r'\nv86c_%s:\n(.*?)\n(?:v86c_|BITS)' % q.group(1), src, re.S); v86 = q.group(1) if q else ''
    rmw = any(RMW.match(x.strip()) for x in t + v86.split('\n')); ssl = any(re.match(r'(o16 )?(mov ss,|pop ss|lss)', x) for x in t)
    if fa == fb and fa and new and any(re.match(r'popad?w?$', z) for z in t) and all(z[0] in ('edi', 'esi', 'ebp', 'ebx', 'edx', 'ecx', 'eax') for z in new): known['popa'] += 1; continue
    ra, rb = recs(fa), recs(fb); why = set(); i = j = 0; ok = not new and len(ea) == len(eb)
    while ok and (i < len(ra) or j < len(rb)):
        x = ra[i] if i < len(ra) else None; y = rb[j] if j < len(rb) else None
        if x == y: i += 1; j += 1; continue
        if x and y and x[0] == 14 and y[0] == 5 and x[2:4] == y[2:4] and any(z.startswith('bound') for z in t): i += 1; why.add('bound'); continue
        if x and y and x[:4] == y[:4] and x[5] == y[5] and x[4] != y[4] and (x[4] ^ y[4]) & ~0x8D5 == 0:         # only the arithmetic flags differ
            q = ' '.join(t) + ' ' + v86
            if re.search(r'rep(n?e|n?z)? *(cmps|scas)', q): x = x[:4] + (y[4],) + x[5:]; why.add('repfl')
            else:
                u = 0
                for z, mk in ((r'\bi?mul\b', 0xD4), (r'\bi?div\b', 0x8D5), (r'\b(sh[lr]d?|sar|ro[lr]|rc[lr])\b', 0x810), (r'\bbs[fr]\b', 0x895), (r'\b(and|or|xor|test)\b', 0x10), (r'\bbt[src]?\b', 0x894), (r'\b(aa[adms]|da[as])\b', 0x8D5)):
                    if re.search(z, q): u |= mk
                if (x[4] ^ y[4]) & ~u == 0: x = x[:4] + (y[4],) + x[5:]; why.add('undfl')
            if x == y: i += 1; j += 1; continue
        if x and y and x[0] == y[0] == 14 and x[2:6] == y[2:6]:
            c = x[6] == y[6]; e = x[1] == y[1]
            if not c and 0x60000 <= y[6] < 0x64000 and x[6] - y[6] in (4,): c = True; why.add('cr2')
            if not c and x[6] >> 12 == y[6] >> 12 and any(re.match(r'pushad?w?$', z) for z in t): c = True; why.add('pusha')
            if not c and x[6] >> 12 == y[6] >> 12 and 0 < abs(x[6] - y[6]) < 10 and any(re.match(r'(fst|fist|fbst|fnst|fnsave)', z) for z in t): c = True; why.add('x87a')
            if not e and rmw and x[1] | 2 == y[1]: e = True; why.add('rmwW')
            if c and e: i += 1; j += 1; continue
        if x and x[0] == 14 and rmw and y and y[0] in (13, 12) and i + 1 < len(ra) and ra[i + 1] == y: why.add('rmwG'); i += 1; continue
        if y and y[0] == 14 and ssl and x and x[0] == 13 and j + 1 < len(rb) and rb[j + 1] == x: why.add('ssrpl'); j += 1; continue
        ok = False
    if ok:
        for x in why: known[x] += 1
        continue
    nd += 1; classes[cl] = classes.get(cl, 0) + 1
    if nd <= mx:
        print('    before: ' + ' '.join('%s=%x' % (n, eb0) + (' [%s]' % sel.get('%03x' % (eb0 & 0xFFFC), '')) for n, eb0 in zip(('es', 'ds', 'fs', 'gs'), (b.get(k - 1, ([], [0] * N))[1][10:14]))))
        print('--- op %d %s: %s%s' % (k, cl, ' | '.join(t), ' || V86: ' + ' | '.join(x.strip() for x in v86.split('\n')) if v86 else '')); print('    faults ours', ' '.join('%x' % x for x in fa)); print('    faults real', ' '.join('%x' % x for x in fb)); print('    end   ', ', '.join('%s %x/%x' % z for z in d))
print('operations', sum(1 for k in b if not isinstance(k, str)), 'different', nd, classes, '| known', known)
