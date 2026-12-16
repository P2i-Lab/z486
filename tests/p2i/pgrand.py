#!/usr/bin/env python3
"""pgrand.py SEED NOPS MODE [LOOPS] > OUT.asm: a random program with paging on (bench tb_protected_mode, real mode start at 1000:0000 as memrand.py's programs).
It builds a GDT, page tables and switches to flat 32-bit code at CPL 0, then works in linear pages chosen to miss the TLBs: 4 directory entries, page numbers
that share the sets of the 32-entry TLB and the indexes of the 256-entry sidecar, several pages on one frame. Between the accesses it clears Accessed and
Dirty bits, moves pages to other frames and back, with INVLPG or a CR3 reload. The words sent to port E4 (a running hash, the registers, the frames, every page
entry used with its Accessed and Dirty bits) must not depend on the memory's timing nor on the length of a page walk.
MODE 0 any mix, 1 one access per page (a walk nearly every time), 2 page entries changed often, 3 code in the same pages (calls, the fetch's walks), 4 accesses across two pages,
5 string copies (REP MOVS, MOVS alone, both directions, overlapping, across a page's end, page entries changed in between)."""
import random, sys
seed, nops, mode = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
loops = int(sys.argv[4]) if len(sys.argv) > 4 else 3
rnd = random.Random(seed * 104729 + mode)
out = []
NFR = 10                                  # data frames 0x40000.. (identity mapped too)
FR0 = 0x40000
PD, PT0, PT = 0x30000, 0x31000, [0x32000, 0x33000, 0x34000, 0x35000]      # the directory, the identity table, four tables
CODEF = [0x50000, 0x51000, 0x52000]       # frames of the functions called through linear pages
L0 = 0x00400000
# page pairs: (directory slot, page number in the table); page n + 1 is mapped too
low = rnd.sample(range(0, 0x100, 2), 5)
if rnd.random() < 0.7: low = [low[0] & ~7 | (x & 0xF8) | (low[0] & 6) if rnd.random() < 0.8 else x for x in low]   # same TLB set
pairs = []
for d in range(4):
    for x in rnd.sample(low, min(len(low), 4)):
        hi = rnd.randrange(0, 3) * 0x100
        if (d, (hi + x) & ~1) not in pairs: pairs.append((d, (hi + x) & ~1))
pages = [(d, n + k) for d, n in pairs for k in (0, 1)]
fr = {p: rnd.randrange(NFR) for p in pages}
def lin(p): return L0 + (p[0] << 22) + (p[1] << 12)
def pte(p): return PT[p[0]] + 4 * p[1]
def flags(): return 0x07 | rnd.choice([0, 0x20, 0x60, 0x40])
cdir = 4                                  # the functions' directory slot: entries' bits set from the start, never read back
cpages = [(cdir, rnd.randrange(0, 0x300)) for _ in range(6)]
CPT = 0x36000
OFFS = [rnd.randrange(0, 0xFF0) & ~3 for _ in range(6)]
R32 = ["eax", "ecx", "edx"]; R16 = ["ax", "cx", "dx"]; R8 = ["al", "ah", "cl", "ch", "dl", "dh"]
nlab = [0]
def emit(s): out.append("    " + s)
def lab(): nlab[0] += 1; return "M%d" % nlab[0]
def reg(s): return rnd.choice({1: R8, 2: R16, 4: R32}[s])
def size(): return rnd.choice([1, 2, 4, 4, 4])
recent = [pages[0]]
def page():
    if mode != 1 and rnd.random() < 0.35: return rnd.choice(recent)
    p = rnd.choice(pages); recent.append(p)
    if len(recent) > 4: recent.pop(0)
    return p
def addr(s, span=0):
    p = page()
    if (mode == 4 and rnd.random() < 0.6) or rnd.random() < 0.06:          # across two pages (or just before the end)
        p = (p[0], p[1] & ~1); return lin(p) + 0x1000 - rnd.randrange(1, s + 2)
    a = rnd.choice(OFFS) + rnd.choice([0, 0, 4, 8, rnd.randrange(16)])
    if rnd.random() < 0.7: a &= ~(min(s, 8) - 1)
    return lin(p) + min(a, 0x1000 - max(s, span))
def mem(s, span=0):
    a = addr(s, span); k = rnd.random()
    if k < 0.5: return "[0x%08x]" % a
    r = rnd.choice(["esi", "edi", "ebx"]); d = rnd.choice([0, 0, 4, 0x40, 0x1234])
    emit("mov %s, 0x%08x" % (r, a - d))
    return "[%s + 0x%x]" % (r, d) if d else "[%s]" % r
def hsh(r=None): emit("xor ebp, %s" % (r or rnd.choice(R32))); emit("rol ebp, %d" % rnd.choice([1, 3, 5, 7]))
def op_load():
    s = size(); emit("mov %s, %s" % (reg(s), mem(s)))
    if rnd.random() < 0.5: hsh()
def op_store():
    s = size()
    if rnd.random() < 0.3: emit("mov %s %s, 0x%x" % ({1: "byte", 2: "word", 4: "dword"}[s], mem(s), rnd.randrange(1 << (8 * s))))
    else: emit("mov %s, %s" % (mem(s), reg(s)))
def op_alu(): s = size(); emit("%s %s, %s" % (rnd.choice(["add", "sub", "xor", "and", "or", "cmp", "adc"]), reg(s), mem(s)))
def op_rmw():
    s = size(); t = {1: "byte", 2: "word", 4: "dword"}[s]; k = rnd.randrange(4)
    if k == 0: emit("%s %s, %s" % (rnd.choice(["add", "xor", "or", "sub"]), mem(s), reg(s)))
    elif k == 1: emit("%s %s %s" % (rnd.choice(["inc", "dec", "not", "neg"]), t, mem(s)))
    elif k == 2: emit("xchg %s, %s" % (reg(s), mem(s)))
    else: emit("%s %s %s, %d" % (rnd.choice(["shl", "ror", "sar"]), t, mem(s), rnd.choice([1, 3])))
def op_string():
    k = rnd.randrange(4); w, sz = rnd.choice([("b", 1), ("w", 2), ("d", 4)]); n = rnd.choice([1, 2, 5, 9]); d = addr(sz, n * sz)
    if rnd.random() < 0.3: p = (page()[0], page()[1] & ~1); p = p if p in fr else pages[0]; d = lin(p) + 0x1000 - rnd.randrange(0, n * sz + 1)
    emit("mov edi, 0x%08x" % d)
    if k < 2: emit("mov esi, 0x%08x" % addr(sz, n * sz)); emit("mov ecx, %d" % n); emit("rep movs" + w)
    elif k == 2: emit("mov ecx, %d" % n); emit("rep stos" + w)
    else: emit("mov esi, 0x%08x" % addr(sz, n * sz)); emit("mov ecx, %d" % n); emit(rnd.choice(["repe", "repne"]) + " cmps" + w)
def op_copy():
    """a string copy whose destination or source often crosses a page's end; up or down; sometimes overlapping or the same frame through another page"""
    w, sz = rnd.choice([("b", 1), ("w", 2), ("d", 4), ("d", 4), ("d", 4)]); n = rnd.choice([0, 1, 2, 3, 5, 8, 13, 21, 34, 48]); n = min(n, 192 // sz); L = n * sz
    def place():
        k = rnd.random()
        if k < 0.55:                                   # across the end of the pair's first page
            p = page(); return lin((p[0], p[1] & ~1)) + 0x1000 - rnd.randrange(0, 64) + (0 if L > 64 else rnd.randrange(0, 3))
        return lin(page()) + rnd.choice([0, 4, 0x10, 0x33, 0x40, 0x7c])
    d = place(); k = rnd.random()
    if k < 0.25: s_ = d + rnd.choice([-8, -4, -1, 1, 2, 4, 8, 16])        # overlapping
    elif k < 0.45:                                     # the same offset in another page pair (often the same frame)
        p = page(); s_ = lin((p[0], p[1] & ~1)) + (d & 0xFFF) + rnd.choice([0, 0, 4, -4]); s_ += 0x1000 if rnd.random() < 0.2 and (d & 0xFFF) < 0x800 else 0
    else: s_ = place()
    down = rnd.random() < 0.3
    lo = lin((((d - L0) >> 22), ((d >> 12) & 0x3FF) & ~1)); d = max(lo, min(d, lo + 0x2000 - L - 8))
    if not any(lo == lin((q[0], q[1] & ~1)) for q in pages): return
    q0 = lin((((s_ - L0) >> 22), ((s_ >> 12) & 0x3FF) & ~1))
    if not any(q0 == lin((q[0], q[1] & ~1)) for q in pages): s_ = lo + 0x40
    q0 = lin((((s_ - L0) >> 22), ((s_ >> 12) & 0x3FF) & ~1)); s_ = max(q0, min(s_, q0 + 0x2000 - L - 8))
    if down and L: d += L - sz; s_ += L - sz; emit("std")
    emit("mov edi, 0x%08x" % d); emit("mov esi, 0x%08x" % s_); emit("mov ecx, %d" % n)
    if rnd.random() < 0.1: emit("movs" + w)
    else: emit("rep movs" + w)
    if down and L: emit("cld")
    r = rnd.random()
    if r < 0.5: emit("add ebp, esi"); emit("xor ebp, edi"); emit("rol ebp, 3")
    elif r < 0.7: emit("mov eax, [0x%08x]" % (d & ~3)); hsh("eax")
    elif r < 0.8: emit("mov edi, 0x%08x" % d); emit("mov ecx, %d" % min(n, 9)); emit("mov eax, ebp"); emit("rep stos" + w)
def op_stack():
    """the stack in a linear page, a few pushes and pops, back"""
    p = page(); emit("mov [svsp], esp"); emit("mov esp, 0x%08x" % (lin((p[0], p[1] | 1)) + rnd.choice([0x10, 4, 8, 0x20, 0x100])))
    n = rnd.randrange(1, 5)
    for _ in range(n): emit(rnd.choice(["push eax", "push edx", "push ecx", "push dword %s" % mem(4)]))
    for _ in range(n): emit(rnd.choice(["pop eax", "pop edx", "pop ecx", "pop dword %s" % mem(4)]))
    emit("mov esp, [svsp]"); hsh()
def op_x87():
    k = rnd.randrange(4)
    if k == 0: emit("fild dword %s" % mem(4)); emit("fistp dword %s" % mem(4))
    elif k == 1: emit("fld qword %s" % mem(8)); emit("fstp qword %s" % mem(8))
    elif k == 2: emit("fild dword %s" % mem(4)); emit("fiadd dword %s" % mem(4)); emit("fistp qword %s" % mem(8))
    else: emit("fild qword %s" % mem(8)); emit("fistp qword %s" % mem(8))
def flush(p):
    if rnd.random() < 0.6: emit("invlpg [0x%08x]" % (lin(p) + rnd.randrange(0x1000)))
    else: emit("mov ebx, cr3"); emit("mov cr3, ebx")
def op_clear():
    """clear Accessed / Dirty bits of one or two entries, then flush them"""
    for _ in range(rnd.choice([1, 1, 2])):
        p = page(); k = rnd.choice([0x20, 0x40, 0x60]); emit("and dword [0x%08x], ~0x%x" % (pte(p), k)); flush(p)
def op_cleard():
    d = rnd.randrange(4); emit("and dword [0x%08x], ~0x20" % (PD + 4 * ((L0 >> 22) + d))); emit("mov ebx, cr3"); emit("mov cr3, ebx")
def op_remap():
    p = page(); f = rnd.randrange(NFR)
    emit("mov dword [0x%08x], 0x%08x" % (pte(p), FR0 + f * 0x1000 + flags())); flush(p)
    if rnd.random() < 0.5: s = size(); emit("mov %s, [0x%08x]" % (reg(s), lin(p) + (rnd.choice(OFFS) & ~3))); hsh()
def op_call():
    p = rnd.choice(cpages); emit("mov ebx, 0x%08x" % (0x003F0000 + (p[0] << 22) + (p[1] << 12) + rnd.choice(FOFF))); emit("call ebx"); hsh()
def op_remapcode():
    p = rnd.choice(cpages); emit("mov dword [0x%08x], 0x%08x" % (CPT + 4 * p[1], rnd.choice(CODEF) + 0x67)); emit("mov ebx, cr3"); emit("mov cr3, ebx")
def op_branch():
    l = lab(); s = size(); emit("cmp %s, %s" % (reg(s), mem(s))); emit("%s %s" % (rnd.choice(["jz", "jc", "js", "jle", "jnz"]), l))
    rnd.choice([op_load, op_store, op_rmw])(); out.append("%s:" % l)
def op_mark(): emit("mov eax, ebp"); emit("out 0xE4, eax")
W = {0: [(op_load, 24), (op_store, 18), (op_alu, 8), (op_rmw, 10), (op_string, 6), (op_stack, 4), (op_x87, 5), (op_clear, 6), (op_cleard, 2), (op_remap, 4), (op_call, 3), (op_branch, 4), (op_mark, 1)],
     1: [(op_load, 34), (op_store, 20), (op_alu, 12), (op_rmw, 12), (op_x87, 4), (op_clear, 3), (op_branch, 3), (op_mark, 1)],
     2: [(op_load, 14), (op_store, 14), (op_rmw, 8), (op_clear, 16), (op_cleard, 6), (op_remap, 14), (op_string, 4), (op_stack, 3), (op_mark, 1)],
     3: [(op_call, 30), (op_remapcode, 5), (op_load, 12), (op_store, 10), (op_rmw, 4), (op_clear, 4), (op_branch, 4), (op_mark, 1)],
     4: [(op_load, 22), (op_store, 20), (op_alu, 8), (op_rmw, 14), (op_x87, 10), (op_string, 6), (op_clear, 8), (op_cleard, 2), (op_remap, 3), (op_mark, 1)],
     5: [(op_copy, 44), (op_load, 8), (op_store, 8), (op_rmw, 4), (op_string, 4), (op_stack, 2), (op_clear, 8), (op_cleard, 2), (op_remap, 8), (op_call, 2), (op_mark, 1)]}[mode]
FOFF = [0x100, 0x7F0, 0xFC4]
used = set()
for o in OFFS: used |= set(range(max(0, (o & ~0xF) - 16), min(0x1000, (o & ~0xF) + 80), 4))
used |= set(range(0, 0x180 if mode == 5 else 0x130, 4)) | set(range(0xF00 if mode == 5 else 0xFC0, 0x1000, 4))
areas = []
for o in sorted(used):
    if areas and areas[-1][0] + areas[-1][1] == o: areas[-1][1] += 4
    else: areas.append([o, 4])
ops, wts = [w[0] for w in W], [w[1] for w in W]
for _ in range(nops): rnd.choices(ops, wts)[0]()
body, out = out, []
print("; pgrand.py seed %d, %d operations, mode %d, %d loops" % (seed, nops, mode, loops))
print("BITS 16\norg 0\n    jmp near start\nalign 8\ngdt dq 0\n dw 0xFFFF, 0, 0x9B01, 0x00CF\n dw 0xFFFF, 0, 0x9300, 0x00CF\n dw 0xFFFF, 0, 0x9B01, 0x00CF\ngdtr dw 31\n dd 0x10000 + gdt\nidtr dw 15 * 8 - 1\n dd 0x10000 + idt\nalign 8\nidt:")
for v in range(15): print(" dw vec%d, 0x08, 0x8E00, 0" % v)
print("start:")
print("""    cli
    cld
    mov ax, cs
    mov ds, ax
    lgdt [cs:gdtr]
    lidt [cs:idtr]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp dword 0x08:pm
BITS 32
pm:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov fs, ax
    mov gs, ax
    mov esp, 0x2FF00
    fninit
    mov edi, 0x%x
    xor eax, eax
    mov ecx, 0x1C00
    rep stosd""" % PD)
print("    mov edi, 0x%x\n    mov eax, 0x67\n    mov ecx, 128\nI0:\n    stosd\n    add eax, 0x1000\n    loop I0" % PT0)
print("    mov dword [0x%x], 0x%x" % (PD, PT0 + 0x67))
for d in range(4): print("    mov dword [0x%x], 0x%x" % (PD + 4 * ((L0 >> 22) + d), PT[d] + 7 + rnd.choice([0, 0x20])))
print("    mov dword [0x%x], 0x%x" % (PD + 4 * ((L0 >> 22) + cdir), CPT + 0x67))
for p in pages: print("    mov dword [0x%x], 0x%x" % (pte(p), FR0 + fr[p] * 0x1000 + flags()))
for p in cpages: print("    mov dword [0x%x], 0x%x\n    mov dword [0x%x], 0x%x" % (CPT + 4 * p[1], rnd.choice(CODEF) + 0x67, CPT + 4 * p[1] + 4, rnd.choice(CODEF) + 0x67))
print("    mov eax, 0x%08x" % rnd.randrange(1 << 32))
for f in range(NFR):
    for o, n in areas:
        print("    mov edi, 0x%x\n    mov ecx, %d\nIF%d_%x:\n    stosd\n    imul eax, eax, 0x0019660D\n    add eax, 0x3C6EF35F\n    dec ecx\n    jnz IF%d_%x" % (FR0 + f * 0x1000 + o, n // 4, f, o, f, o))
for k, f in enumerate(CODEF): print("    mov esi, 0x10000 + fns%d\n    mov edi, 0x%x\n    mov ecx, 1024\n    rep movsd" % (k, f))
print("    mov eax, 0x%x\n    mov cr3, eax\n    mov eax, cr0\n    or eax, 0x80000000\n    mov cr0, eax\n    jmp short P1\nP1:" % PD)
for s in ["mov eax, 0x11223344", "mov ecx, 0x55667788", "mov edx, 0x99AABBCC", "xor ebp, ebp", "xor esi, esi", "xor edi, edi", "xor ebx, ebx"]: print("    " + s)
print("again:")
print("\n".join(x.replace("[svsp]", "[0x10000 + svsp]") for x in body))
print("    dec dword [0x10000 + loopn]\n    jnz near again")
print("    mov [0x10000 + svr], eax\n    mov [0x10004 + svr], ecx\n    mov [0x10008 + svr], edx\n    mov [0x1000C + svr], ebp\n    mov dx, 0xE4")
print("    mov esi, 0x10000 + svr\n    mov ecx, 4\nD0:\n    lodsd\n    out dx, eax\n    loop D0")
# every frame: a hash per used area; then the entries
for f in range(NFR):
    for o, n in areas:
        print("    mov esi, 0x%x\n    xor ebx, ebx\n    mov ecx, %d\nDF%d_%x:\n    lodsd\n    xor ebx, eax\n    rol ebx, 5\n    add ebx, ecx\n    dec ecx\n    jnz DF%d_%x\n    mov eax, ebx\n    out dx, eax" % (FR0 + f * 0x1000 + o, n // 4, f, o, f, o))
for d in range(4): print("    mov eax, [0x%x]\n    out dx, eax" % (PD + 4 * ((L0 >> 22) + d)))
for p in pages: print("    mov eax, [0x%x]\n    out dx, eax" % pte(p))
print("    mov al, 0x01\n    out 0xE0, al\n    hlt\nalign 4\nloopn dd %d\nsvsp dd 0\nsvr times 8 dd 0" % loops)
for v in range(15): print("vec%d:\n%s    mov al, %d\n    jmp near vecx" % (v, "" if v in (8, 10, 11, 12, 13, 14) else "    push eax\n", v))
print("vecx:\n    movzx eax, al\n    or eax, 0xFA000000\n    out 0xE4, eax\n    mov eax, [esp + 4]\n    out 0xE4, eax\n    mov eax, cr2\n    out 0xE4, eax\n    mov al, 0xFF\n    out 0xE0, al\n    hlt")
for k in range(len(CODEF)):                 # the functions' frames: the same entry offsets, other work
    print("align 16\nfns%d:" % k)
    for j, o in enumerate(FOFF):
        print("    times 0x%x - ($ - fns%d) db 0xCC" % (o, k))
        for _ in range(rnd.randrange(2, 7) if o != 0xFC4 else 3):
            print("    " + rnd.choice(["add eax, 0x%x" % rnd.randrange(1 << 31), "xor ecx, eax", "rol edx, 3", "inc ebp", "lea eax, [eax + ecx*2 + %d]" % (k * 4 + j), "not ecx", "sub edx, eax"]))
        if o == 0xFC4 and rnd.random() < 0.7:  # runs into the next page? no: it ends just before it, the fetch goes on
            print("    times 0xFFE - ($ - fns%d) nop" % k)
        print("    ret")
    print("    times 0x1000 - ($ - fns%d) db 0x90" % k)
print("%if ($ - $$) > 0x1F000\n%error \"too long\"\n%endif")
