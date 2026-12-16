#!/usr/bin/env python3
"""pfrand.py SEED NOPS MODE [LOOPS] > OUT.asm: a random program under demand paging (bench tb_protected_mode, real mode start at 1000:0000
as pgrand.py's programs). Its body runs as Windows and the DOS extenders run theirs: pages not present, read-only or supervisor, a ring-0 page
fault handler that mends the entry and returns, the faulting instruction restarted. Each fault sends CR2, its error code, the saved EIP and the page
entry to port E4; the end sends the registers, a hash of every frame and every page entry with its Accessed and Dirty bits. The words must not
depend on the memory's timing, on the length of a page walk, nor on interrupts (vector 20h, with -DIRQ: the handler is an IRET).
MODE 0 CPL 3, any mix; 1 CPL 3, string and stack instructions; 2 virtual 8086 mode, any mix; 3 the same, string and stack instructions;
4 CPL 0 with CR0.WP set (read-only pages fault), any mix without the stack instructions."""
import random, sys
seed, nops, mode = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
loops = int(sys.argv[4]) if len(sys.argv) > 4 else 3
rnd = random.Random(seed * 130363 + mode)
V86 = mode in (2, 3); KRN = mode == 4
out = []
NFR = 10                                  # data frames 0x40000.. (identity mapped too)
FR0 = 0x40000
PD, PT0, PT = 0x30000, 0x31000, [0x32000, 0x33000, 0x34000, 0x35000]      # the directory, the identity table, four tables
ESP0 = 0x38000                            # the ring-0 stack
L0 = 0x00400000
if V86:                                   # one segment (8000h) of 16 pages; the last one holds the normal stack
    L0 = 0x80000
    pages = [(0, 0x80 + n) for n in range(14)]
    SEGB = 0x80000
    PT = [PT0]
else:
    low = rnd.sample(range(0, 0x100, 2), 5)
    if rnd.random() < 0.7: low = [low[0] & ~7 | (x & 0xF8) | (low[0] & 6) if rnd.random() < 0.8 else x for x in low]   # same TLB set
    pairs = []
    for d in range(4):
        for x in rnd.sample(low, min(len(low), 4)):
            hi = rnd.randrange(0, 3) * 0x100
            if (d, (hi + x) & ~1) not in pairs: pairs.append((d, (hi + x) & ~1))
    pages = [(d, n + k) for d, n in pairs for k in (0, 1)]
    SEGB = 0
fr = {p: rnd.randrange(NFR) for p in pages}
def lin(p): return (p[1] << 12) - SEGB if V86 else L0 + (p[0] << 22) + (p[1] << 12)      # the offset in the body's data segment
def pte(p): return PT[p[0]] + 4 * p[1]
def flags(): return 0x07 | rnd.choice([0, 0x20, 0x60, 0x40])
def broken():                             # the low bits of an entry that faults for some accesses at least
    f = rnd.choice([0, 0, 0x20, 0x60, 0x40])
    return f | rnd.choice([0x06, 0x06, 0x02, 0x04, 0x05, 0x05, 0x05, 0x03, 0x01] if not KRN else [0x06, 0x04, 0x05, 0x05, 0x01])
OFFS = [rnd.randrange(0, 0xFF0) & ~3 for _ in range(6)]
R32 = ["eax", "ecx", "edx"]; R16 = ["ax", "cx", "dx"]; R8 = ["al", "ah", "cl", "ch", "dl", "dh"]
nlab = [0]
def emit(s): out.append("    " + s)
def lab(): nlab[0] += 1; return "M%d" % nlab[0]
def reg(s): return rnd.choice({1: R8, 2: R16, 4: R32}[s])
def size(): return rnd.choice([1, 2, 4, 4, 4])
def absm(a): return "[dword 0x%x]" % a if V86 and rnd.random() < 0.5 else "[0x%x]" % a
def sysm(a): return "[fs:0x%x]" % (a - 0x30000) if V86 else "[0x%x]" % a      # the page tables (FS = 3000h in virtual 8086 mode)
def own(n): return "[cs:%s]" % n if V86 else "[0x10000 + %s]" % n
recent = [pages[0]]
def page():
    if rnd.random() < 0.35: return rnd.choice(recent)
    p = rnd.choice(pages); recent.append(p)
    if len(recent) > 4: recent.pop(0)
    return p
def addr(s, span=0):
    p = page()
    if rnd.random() < 0.12:                                      # across two pages (or just before the end)
        p = (p[0], p[1] & ~1); return lin(p) + 0x1000 - rnd.randrange(1, s + 2)
    a = rnd.choice(OFFS) + rnd.choice([0, 0, 4, 8, rnd.randrange(16)])
    if rnd.random() < 0.7: a &= ~(min(s, 8) - 1)
    return lin(p) + min(a, 0x1000 - max(s, span))
def mem(s, span=0):
    a = addr(s, span); k = rnd.random()
    if k < 0.5: return absm(a)
    if V86 and k < 0.75:                                         # the 16-bit forms
        r = rnd.choice(["si", "di", "bx"]); d = rnd.choice([0, 4, 0x40, 0x1234])
        emit("mov %s, 0x%04x" % (r, (a - d) & 0xFFFF)); return "[%s + 0x%x]" % (r, d) if d else "[%s]" % r
    r = rnd.choice(["esi", "edi", "ebx"]); d = rnd.choice([0, 0, 4, 0x40, 0x1234])
    if V86 and d > a: d = 0
    emit("mov %s, 0x%08x" % (r, a - d))
    return "[%s + 0x%x]" % (r, d) if d else "[%s]" % r
def hsh(r=None): emit("xor ebp, %s" % (r or rnd.choice(R32))); emit("rol ebp, %d" % rnd.choice([1, 3, 5, 7]))
def op_load():
    s = size(); emit("mov %s, %s" % (reg(s), mem(s)))
    if rnd.random() < 0.5: hsh()
def op_loads():
    """loads behind each other, the first of which may fault: the second one's work must not stay"""
    for _ in range(rnd.randrange(2, 4)): s = size(); emit("mov %s, %s" % (reg(s), absm(addr(s))))
    hsh()
def op_store():
    s = size()
    if rnd.random() < 0.3: emit("mov %s %s, 0x%x" % ({1: "byte", 2: "word", 4: "dword"}[s], mem(s), rnd.randrange(1 << (8 * s))))
    else: emit("mov %s, %s" % (mem(s), reg(s)))
def op_stores():
    for _ in range(rnd.randrange(2, 5)): s = size(); emit("mov %s, %s" % (absm(addr(s)), reg(s)))
def op_alu(): s = size(); emit("%s %s, %s" % (rnd.choice(["add", "sub", "xor", "and", "or", "cmp", "adc"]), reg(s), mem(s)))
def op_rmw():
    s = size(); t = {1: "byte", 2: "word", 4: "dword"}[s]; k = rnd.randrange(4)
    if k == 0: emit("%s %s, %s" % (rnd.choice(["add", "xor", "or", "sub"]), mem(s), reg(s)))
    elif k == 1: emit("%s %s %s" % (rnd.choice(["inc", "dec", "not", "neg"]), t, mem(s)))
    elif k == 2: emit("xchg %s, %s" % (reg(s), mem(s)))
    else: emit("%s %s %s, %d" % (rnd.choice(["shl", "ror", "sar"]), t, mem(s), rnd.choice([1, 3])))
def a32(): return rnd.choice(["a32 ", "", ""]) if V86 else ""    # ESI, EDI, ECX or SI, DI, CX
def op_string():
    k = rnd.randrange(5); w, sz = rnd.choice([("b", 1), ("w", 2), ("d", 4)]); n = rnd.choice([1, 2, 5, 9]); d = addr(sz, n * sz); a = a32()
    if rnd.random() < 0.3: p = page(); d = lin((p[0], p[1] & ~1)) + 0x1000 - rnd.randrange(0, n * sz + 1)
    emit("mov edi, 0x%08x" % d)
    if k < 2: emit("mov esi, 0x%08x" % addr(sz, n * sz)); emit("mov ecx, %d" % n); emit(a + "rep movs" + w)
    elif k == 2: emit("mov ecx, %d" % n); emit(a + "rep stos" + w)
    elif k == 3: emit("mov ecx, %d" % n); emit(a + rnd.choice(["repe", "repne"]) + " scas" + w)
    else: emit("mov esi, 0x%08x" % addr(sz, n * sz)); emit("mov ecx, %d" % n); emit(a + rnd.choice(["repe", "repne"]) + " cmps" + w)
    if rnd.random() < 0.6: emit("add ebp, esi"); emit("xor ebp, edi"); emit("rol ebp, 3"); emit("add ebp, ecx")
def op_copy():
    """a string copy that often crosses a page's end (a fault in the middle: the registers hold the elements left); up or down; overlapping or not"""
    w, sz = rnd.choice([("b", 1), ("w", 2), ("d", 4), ("d", 4), ("d", 4)]); n = rnd.choice([1, 2, 3, 5, 8, 13, 21, 34, 48]); n = min(n, 192 // sz); L = n * sz
    bases = sorted({lin((q[0], q[1] & ~1)) for q in pages})
    def place():
        b = rnd.choice(bases)
        if rnd.random() < 0.6: return b, b + 0x1000 - rnd.randrange(0, 64)
        return b, b + rnd.choice([0, 0x1000]) + rnd.choice([0, 4, 0x10, 0x33, 0x40, 0x7c])
    bd, d = place(); k = rnd.random()
    if k < 0.25: bs, s_ = bd, d + rnd.choice([-8, -4, -1, 1, 2, 4, 8, 16])
    elif k < 0.45: bs = rnd.choice(bases); s_ = bs + (d - bd) + rnd.choice([0, 0, 4, -4])
    else: bs, s_ = place()
    d = max(bd, min(d, bd + 0x2000 - L - 8)); s_ = max(bs, min(s_, bs + 0x2000 - L - 8)); down = rnd.random() < 0.3
    if down: d += L - sz; s_ += L - sz; emit("std")
    emit("mov edi, 0x%08x" % d); emit("mov esi, 0x%08x" % s_); emit("mov ecx, %d" % n)
    if rnd.random() < 0.1: emit("movs" + w)
    else: emit(a32() + "rep movs" + w)
    if down: emit("cld")
    if rnd.random() < 0.6: emit("add ebp, esi"); emit("xor ebp, edi"); emit("rol ebp, 3")
def op_stack():
    """the stack in a data page, a few pushes and pops (PUSHA and ENTER too), back: a push that faults leaves ESP as it was"""
    p = page(); emit("mov %s, esp" % own("svsp")); emit("mov esp, 0x%08x" % (lin((p[0], p[1] | 1)) + rnd.choice([0x10, 4, 8, 0x20, 0x100, 2])))
    n = rnd.randrange(1, 5); k = rnd.random()
    if k < 0.2: emit("pushad"); emit("popad")
    elif k < 0.3: emit("push ebp"); emit("%s 8, %d" % ("enterd" if V86 else "enter", rnd.choice([0, 1]))); emit("leaved" if V86 else "leave"); emit("pop ebp")
    else:
        for _ in range(n): emit(rnd.choice(["push eax", "push edx", "push ecx", "push dword %s" % absm(addr(4)), "push dx", "pushfd"]) if rnd.random() < 0.85 else "push dword 0x1234")
        emit("mov ebx, esp"); emit("add ebp, ebx")
    emit("mov esp, %s" % own("svsp")); hsh()
def op_pops():
    p = page(); emit("mov %s, esp" % own("svsp")); emit("mov esp, 0x%08x" % (lin((p[0], p[1] & ~1)) + 0x1000 - rnd.choice([4, 8, 2, 12, 6])))
    for _ in range(rnd.randrange(1, 5)): emit(rnd.choice(["pop eax", "pop edx", "pop ecx", "pop dword %s" % absm(addr(4)), "pop dx"]))
    emit("mov ebx, esp"); emit("add ebp, ebx"); emit("mov esp, %s" % own("svsp")); hsh()
def op_x87():
    k = rnd.randrange(5)
    if k == 0: emit("fild dword %s" % mem(4)); emit("fistp dword %s" % mem(4))
    elif k == 1: emit("fld qword %s" % mem(8)); emit("fstp qword %s" % mem(8))
    elif k == 2: emit("fild dword %s" % mem(4)); emit("fiadd dword %s" % mem(4)); emit("fistp qword %s" % mem(8))
    elif k == 3: emit("fild word %s" % mem(2)); emit("fst dword %s" % mem(4)); emit("fstp dword %s" % mem(4))
    else: emit("fild qword %s" % mem(8)); emit("fistp qword %s" % mem(8))
def flush(p):
    if rnd.random() < 0.6: emit("mov ebx, 0x%08x" % (lin(p) + SEGB + rnd.randrange(0x1000)))
    else: emit("xor ebx, ebx")
    emit("int 0x30")
def op_break():
    """one to three entries that fault: not present, read-only, supervisor; then the flush"""
    for _ in range(rnd.choice([1, 2, 2, 3])):
        p = page() if rnd.random() < 0.6 else rnd.choice(pages)
        if rnd.random() < 0.6: emit("and dword %s, 0xFFFFF000" % sysm(pte(p))); emit("or dword %s, 0x%x" % (sysm(pte(p)), broken()))
        else: emit("mov dword %s, 0x%08x" % (sysm(pte(p)), FR0 + rnd.randrange(NFR) * 0x1000 + broken()))
        flush(p)
def op_clear():
    for _ in range(rnd.choice([1, 1, 2])):
        p = page(); k = rnd.choice([0x20, 0x40, 0x60]); emit("and dword %s, ~0x%x" % (sysm(pte(p)), k)); flush(p)
def op_cleard():
    if V86: return op_break()
    d = rnd.randrange(4); emit("and dword %s, ~0x%x" % (sysm(PD + 4 * ((L0 >> 22) + d)), rnd.choice([0x20, 1, 2, 4, 0x21]))); emit("xor ebx, ebx"); emit("int 0x30")
def op_branch():
    l = lab(); s = size(); emit("cmp %s, %s" % (reg(s), mem(s))); emit("%s near %s" % (rnd.choice(["jz", "jc", "js", "jle", "jnz"]), l))
    rnd.choice([op_load, op_store, op_rmw])(); out.append("%s:" % l)
def op_mark(): emit("mov eax, ebp"); emit("int 0x31")
MIX = [(op_load, 18), (op_loads, 6), (op_store, 14), (op_stores, 6), (op_alu, 8), (op_rmw, 10), (op_string, 6), (op_copy, 4), (op_stack, 4), (op_pops, 3), (op_x87, 6), (op_break, 12), (op_clear, 3), (op_cleard, 2), (op_branch, 5), (op_mark, 1)]
STR = [(op_load, 6), (op_store, 6), (op_rmw, 4), (op_string, 14), (op_copy, 26), (op_stack, 10), (op_pops, 8), (op_x87, 4), (op_break, 16), (op_clear, 3), (op_cleard, 2), (op_mark, 1)]
W = STR if mode in (1, 3) else [w for w in MIX if not (KRN and w[0] in (op_stack, op_pops))]
used = set()
for o in OFFS: used |= set(range(max(0, (o & ~0xF) - 16), min(0x1000, (o & ~0xF) + 80), 4))
used |= set(range(0, 0x180, 4)) | set(range(0xF00, 0x1000, 4))
areas = []
for o in sorted(used):
    if areas and areas[-1][0] + areas[-1][1] == o: areas[-1][1] += 4
    else: areas.append([o, 4])
ops, wts = [w[0] for w in W], [w[1] for w in W]
for _ in range(nops): rnd.choices(ops, wts)[0]()
body = out
NV = 0x33
print("; pfrand.py seed %d, %d operations, mode %d, %d loops" % (seed, nops, mode, loops))
print("BITS 16\norg 0\n    jmp near start\nalign 8\ngdt dq 0\n dw 0xFFFF, 0, 0x9B00, 0x00CF\n dw 0xFFFF, 0, 0x9300, 0x00CF\n dw 0xFFFF, 0, 0xFB00, 0x00CF\n dw 0xFFFF, 0, 0xF300, 0x00CF\n dw 0x67, tss, 0x8901, 0\ngdtr dw 47\n dd 0x10000 + gdt\nidtr dw %d * 8 - 1\n dd 0x10000 + idt\nalign 8\nidt:" % NV)
for v in range(NV): print(" dw vec%d, 0x08, 0x%s00, 1" % (v if v < 17 or v in (0x20, 0x30, 0x31, 0x32) else 0, "EE" if v >= 0x30 else "8E"))
print("align 4\ntss: dd 0, 0x%x, 0x10\n times 22 dd 0\n dw 0, 0x68" % ESP0)
# The handlers' code is below 20000h: their selector is 08 (flat), their offsets 10000h + label (the gates' high words: 1).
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
    jmp dword 0x08:0x10000 + pm
BITS 32
pm:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov fs, ax
    mov gs, ax
    mov esp, 0x%x
    mov ax, 0x28
    ltr ax
    fninit
    mov edi, 0x%x
    xor eax, eax
    mov ecx, 0x1C00
    rep stosd""" % (ESP0, PD))
print("    mov edi, 0x%x\n    mov eax, 0x67\n    mov ecx, 128\nI0:\n    stosd\n    add eax, 0x1000\n    dec ecx\n    jnz I0" % PT0)
print("    mov dword [0x%x], 0x%x" % (PD, PT0 + 0x67))
if V86: print("    mov dword [0x%x], 0x%x" % (PT0 + 4 * 0x8F, FR0 + NFR * 0x1000 + 0x67))          # the normal stack's page
else:
    for d in range(4): print("    mov dword [0x%x], 0x%x" % (PD + 4 * ((L0 >> 22) + d), PT[d] + 7 + rnd.choice([0, 0x20])))
for p in pages: print("    mov dword [0x%x], 0x%x" % (pte(p), FR0 + fr[p] * 0x1000 + (broken() if rnd.random() < 0.4 else flags())))
print("    mov eax, 0x%08x" % rnd.randrange(1 << 32))
for f in range(NFR):
    for o, n in areas:
        print("    mov edi, 0x%x\n    mov ecx, %d\nIF%d_%x:\n    stosd\n    imul eax, eax, 0x0019660D\n    add eax, 0x3C6EF35F\n    dec ecx\n    jnz IF%d_%x" % (FR0 + f * 0x1000 + o, n // 4, f, o, f, o))
print("    mov eax, 0x%x\n    mov cr3, eax\n    mov eax, cr0\n    or eax, 0x%x\n    mov cr0, eax\n    jmp short P1\nP1:" % (PD, 0x80010000 if KRN else 0x80000000))
EFL = "0x3002 | IFL"                      # IOPL 3
print("%ifdef IRQ\n%define IFL 0x200\n%else\n%define IFL 0\n%endif")
if V86:
    print("    push dword 0\n    push dword 0x3000\n    push dword 0x8000\n    push dword 0x8000\n    push dword 0x8000\n    push dword 0xFF00\n    push dword 0x20000 | %s\n    push dword 0x1000\n    push dword body" % EFL)
elif not KRN:
    print("    mov ax, 0x23\n    mov ds, ax\n    mov es, ax\n    mov fs, ax\n    mov gs, ax\n    push dword 0x23\n    push dword 0x2FF00\n    push dword %s\n    push dword 0x1B\n    push dword 0x10000 + body" % EFL)
else: print("    push dword %s\n    push dword 0x08\n    push dword 0x10000 + body" % EFL)
print("    iretd")
if V86: print("BITS 16")
print("body:")
for s in ["mov eax, 0x11223344", "mov ecx, 0x55667788", "mov edx, 0x99AABBCC", "xor ebp, ebp", "xor esi, esi", "xor edi, edi", "xor ebx, ebx"]: print("    " + s)
print("again:")
print("\n".join(body))
print("    dec dword %s\n    jnz near again\n    int 0x32" % own("loopn"))
print("BITS 32\nalign 4\nloopn dd %d\nsvsp dd 0\nsvr times 8 dd 0\nnflt dd 0" % loops)
print("""vec48:                                   ; INT 30h: a flush, of the page at EBX or of everything
    test ebx, ebx
    jz F0
    invlpg [cs:ebx]
    iretd
F0: mov ebx, cr3
    mov cr3, ebx
    xor ebx, ebx
    iretd
vec49:                                   ; INT 31h: EAX to port E4
    out 0xE4, eax
    iretd
vec32:
    iretd
vec14:                                   ; a page fault: what it is, then the entry mended
    pushad
    push ds
    push es
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    cld
    mov eax, cr2
    out 0xE4, eax
    mov eax, [esp + 40]
    or eax, 0xF0000000
    out 0xE4, eax
    mov eax, [esp + 44]
    out 0xE4, eax
    inc dword [0x10000 + nflt]
    cmp dword [0x10000 + nflt], 3000
    ja near vec0
    mov esi, cr2
    mov edx, esi
    shr edx, 22
    mov ecx, [0x%x + edx*4]
    mov eax, ecx
    out 0xE4, eax
    and ecx, 7
    cmp ecx, 7
    je PF1
    or dword [0x%x + edx*4], 7             ; the directory's entry first
    mov ebx, cr3
    mov cr3, ebx
    jmp short PF2
PF1:
    mov ecx, [0x%x + edx*4]
    and ecx, 0xFFFFF000
    mov edx, esi
    shr edx, 12
    and edx, 0x3FF
    mov eax, [ecx + edx*4]
    out 0xE4, eax
    and eax, 7
    cmp eax, 7
    je near vec0
    or dword [ecx + edx*4], 7
    invlpg [esi]
PF2:
    pop es
    pop ds
    popad
    add esp, 4
    iretd""" % (PD, PD, PD))
for v in range(17):
    if v != 14: print("vec%d:\n    mov eax, 0xFA%06x\n    jmp near vecx" % (v, v))
print("vecx:\n    mov bx, 0x10\n    mov ds, bx\n    out 0xE4, eax\n    mov eax, [esp]\n    out 0xE4, eax\n    mov eax, [esp + 4]\n    out 0xE4, eax\n    mov eax, cr2\n    out 0xE4, eax\n    mov al, 0xFF\n    out 0xE0, al\n    hlt")
print("""vec50:                                   ; INT 32h: the end
    mov bx, 0x10
    mov ds, bx
    mov es, bx
    mov [0x10000 + svr], eax
    mov [0x10004 + svr], ecx
    mov [0x10008 + svr], edx
    mov [0x1000C + svr], ebp
    mov [0x10010 + svr], esi
    mov [0x10014 + svr], edi
    mov eax, [0x10000 + nflt]
    mov [0x10018 + svr], eax
    mov esi, 0x10000 + svr
    mov ecx, 7
D0: lodsd
    out 0xE4, eax
    dec ecx
    jnz D0""")
for f in range(NFR):
    for o, n in areas:
        print("    mov esi, 0x%x\n    xor ebx, ebx\n    mov ecx, %d\nDF%d_%x:\n    lodsd\n    xor ebx, eax\n    rol ebx, 5\n    add ebx, ecx\n    dec ecx\n    jnz DF%d_%x\n    mov eax, ebx\n    out 0xE4, eax" % (FR0 + f * 0x1000 + o, n // 4, f, o, f, o))
if not V86:
    for d in range(4): print("    mov eax, [0x%x]\n    out 0xE4, eax" % (PD + 4 * ((L0 >> 22) + d)))
for p in pages: print("    mov eax, [0x%x]\n    out 0xE4, eax" % pte(p))
print("    mov al, 0x01\n    out 0xE0, al\n    hlt")
print("%if ($ - $$) > 0xFF00\n%error \"too long\"\n%endif")
