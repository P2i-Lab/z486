#!/usr/bin/env python3
"""memrand.py SEED NOPS MODE [LOOPS] > OUT.asm: a random 16-bit real-mode program (bench tb_protected_mode, loaded at 1000:0000)
that keeps the caches missing: data in up to 12 pages x 4 consecutive sets (16 KB, 4 ways, 256 sets of 16 bytes), the stack in the same
sets, functions in lines that share the sets of the instruction cache, code written just before it runs (then jumped to or called),
uncached accesses (video window B8000-BFFFF, I/O ports), x87 operands, string instructions, far pointers.
The words sent to port E4 (a running hash every few operations, then the registers and every line used) must not depend on the memory's timing.
MODE: 0 any mix, 1 misses (a new line nearly every time), 2 bursts of stores then loads in few lines, 3 code (calls, modified code), 4 x87,
5 code modified just ahead of its execution, with more stores behind, 6 loads that miss with an instruction of any kind just behind them (flag readers, users
of the loaded register or address, microcode, branches)."""
import random, sys
seed, nops, mode = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
loops = int(sys.argv[4]) if len(sys.argv) > 4 else 3
rnd = random.Random(seed * 7919 + mode)
out = []
S0 = rnd.randrange(0, 0xF8)
NS = 4 if mode != 2 else 2
PAGES = rnd.sample(range(0, 15), 12 if mode != 2 else 7)
PTR = 0xF000 + S0 * 16                     # 16 far pointers, read only after the start
STKPAGE = rnd.randrange(1, 7)
SPTOP = STKPAGE * 0x1000 + (S0 + 4) * 16
nlab = [0]
stack = []
recent = [(PAGES[0], 0)]
NF = 12
CS0 = rnd.randrange(0, 0xF0)               # the functions' sets in the instruction cache
R8 = ["al", "ah", "cl", "ch", "dl", "dh"]; R16 = ["ax", "cx", "dx"]; R32 = ["eax", "ecx", "edx"]
def emit(s): out.append("    " + s)
def lab():
    nlab[0] += 1; return "M%d" % nlab[0]
def line():
    p = {0: 0.5, 1: 0.12, 2: 0.6, 3: 0.4, 4: 0.4, 5: 0.7, 6: 0.15}[mode]
    if rnd.random() < p: return rnd.choice(recent)
    l = (rnd.choice(PAGES), rnd.randrange(NS)); recent.append(l)
    if len(recent) > 3: recent.pop(0)
    return l
def addr(size=4, tail=0):
    """an offset in the data segment; tail: bytes after it that must stay in the used sets"""
    p, s = line()
    o = rnd.randrange(16)
    if rnd.random() < 0.72: o &= ~(min(size, 8) - 1)
    a = p * 0x1000 + (S0 + s) * 16 + o
    return min(a, p * 0x1000 + (S0 + NS) * 16 - max(size, tail))
ptr_val = []                               # (offset, segment) of the 16 far pointers
for k in range(16):
    a = 0x20000 + addr(4, 16); sg = rnd.choice([0x2000, 0x2000, 0x1F80, 0x2040, 0x1C00])
    if not 0 <= a - sg * 16 < 0xFFF0: sg = 0x2000
    ptr_val.append((a - sg * 16, sg))
regs = {"si": 0, "di": 0, "bx": 0}         # the pointers' values if known (else None: from the table)
def mem(size=4, tail=0):
    """an address expression: direct, or through a register"""
    k = rnd.random()
    a = addr(size, tail)
    if k < 0.45: return "[0x%04x]" % a
    r = rnd.choice(["si", "di", "bx"])
    if regs[r] is None or rnd.random() < 0.4:
        base = rnd.randrange(0, 0x40) if rnd.random() < 0.5 else a & 0xFFF0
        regs[r] = base; emit("mov %s, 0x%04x" % (r, base))
    d = (a - regs[r]) & 0xFFFF
    if d < 0x80: return "[%s + %d]" % (r, d)
    if d >= 0xFF80: return "[%s - %d]" % (r, 0x10000 - d)
    return "[%s + 0x%04x]" % (r, d)
def hsh(r=None):
    r = r or rnd.choice(R32); emit("xor ebp, %s" % r)
    emit("rol ebp, %d" % rnd.choice([1, 3, 5, 7, 11]))
def imm(n=2):
    return rnd.choice([0, 1, 0x7F, 0x80, 0xFF, 0x1234, 0x8001, 0xFFFF, rnd.randrange(0x10000)]) if n == 2 else rnd.randrange(1 << 32)
def reg(size): return rnd.choice({1: R8, 2: R16, 4: R32}[size])
def size(): return rnd.choice([1, 2, 2, 4, 4, 4])
def op_load():
    s = size(); emit("mov %s, %s" % (reg(s), mem(s)))
    if rnd.random() < 0.5: hsh()
def op_store():
    s = size()
    if rnd.random() < 0.3: emit("mov %s %s, 0x%x" % ({1: "byte", 2: "word", 4: "dword"}[s], mem(s), {1: imm() & 0xFF, 2: imm(), 4: imm(4)}[s]))
    else: emit("mov %s, %s" % (mem(s), reg(s)))
def op_alu_rm():
    s = size(); emit("%s %s, %s" % (rnd.choice(["add", "sub", "xor", "and", "or", "cmp", "adc", "sbb", "test"]), reg(s), mem(s)))
def op_rmw():
    s = size(); t = {1: "byte", 2: "word", 4: "dword"}[s]; k = rnd.randrange(6)
    if k == 0: emit("%s %s, %s" % (rnd.choice(["add", "sub", "xor", "or", "and", "adc"]), mem(s), reg(s)))
    elif k == 1: emit("%s %s %s" % (rnd.choice(["inc", "dec", "not", "neg"]), t, mem(s)))
    elif k == 2: emit("%s %s %s, %d" % (rnd.choice(["shl", "shr", "rol", "sar"]), t, mem(s), rnd.choice([1, 1, 3])))
    elif k == 3: emit("xchg %s, %s" % (reg(s), mem(s)))
    elif k == 4: emit("%s %s %s, 0x%x" % (rnd.choice(["add", "or", "xor", "sub"]), t, mem(s), rnd.randrange(0x7F)))
    else:
        s = rnd.choice([2, 4]); emit("%s %s, %s" % (rnd.choice(["xadd", "cmpxchg", "bts"]), mem(s) if True else "", reg(s)) if rnd.random() < 0.6 else "bts %s %s, %d" % ({2: "word", 4: "dword"}[s], mem(s), rnd.randrange(8 * s)))
        if out[-1].strip().startswith("bts") and "word" not in out[-1]: out[-1] = out[-1].replace("bts", "xadd")
def op_movx(): emit("%s %s, %s %s" % ((lambda s: (rnd.choice(["movzx", "movsx"]), rnd.choice(R32 if s == 2 else R16 + R32), {1: "byte", 2: "word"}[s], mem(s)))(rnd.choice([1, 2]))))
def op_push():
    if len(stack) >= 12: return op_pop()
    k = rnd.randrange(4)
    if k == 0: emit("push word %s" % mem(2)); stack.append(2)
    elif k == 1: emit("push dword %s" % mem(4)); stack.append(4)
    elif k == 2: emit("push %s" % rnd.choice(R32)); stack.append(4)
    else: emit("push %s" % rnd.choice(R16)); stack.append(2)
def op_pop():
    if not stack: return op_push()
    s = stack.pop()
    if rnd.random() < 0.4: emit("pop %s %s" % ({2: "word", 4: "dword"}[s], mem(s)))
    else: emit("pop %s" % reg(s))
def op_string():
    k = rnd.randrange(7); n = rnd.choice([1, 1, 2, 3, 5, 8, 12]); w, sz = rnd.choice([("b", 1), ("w", 2), ("d", 4)])
    n = min(n, 32 // sz if NS == 4 else 16 // sz); t = n * sz
    if rnd.random() < 0.35:
        e = rnd.randrange(16); emit("les di, [0x%04x]" % (PTR + 4 * e)); regs["di"] = None
        n = min(n, 16 // sz); t = n * sz
    else: emit("mov di, 0x%04x" % addr(sz, t)); emit("push ds"); emit("pop es"); regs["di"] = None
    if k <= 2 or k == 5: emit("mov si, 0x%04x" % addr(sz, t)); regs["si"] = None
    if k <= 2: emit("mov cx, %d" % n); emit("rep movs" + w)
    elif k == 3: emit("mov cx, %d" % n); emit("rep stos" + w)
    elif k == 4: emit("mov cx, %d" % n); emit(rnd.choice(["repne", "repe"]) + " scas" + w)
    elif k == 5: emit("mov cx, %d" % n); emit(rnd.choice(["repe", "repne"]) + " cmps" + w)
    else: emit("mov si, 0x%04x" % addr(sz, t)); regs["si"] = None; emit("lods" + w); hsh("eax")
def op_ptr():
    e = rnd.randrange(16); r = rnd.choice(["si", "di", "bx"]); k = rnd.randrange(3); s = size()
    if k == 0:
        emit("l%s %s, [0x%04x]" % (rnd.choice(["es", "fs"]), r, PTR + 4 * e)); sg = out[-1].split()[0][1:]
    else:
        emit("mov %s, [0x%04x]" % (r, PTR + 4 * e)); emit("mov fs, [0x%04x]" % (PTR + 4 * e + 2)); sg = "fs"
    emit("mov %s, [%s:%s + %d]" % (reg(s), sg, r, rnd.randrange(0, 13))); regs[r] = None
    if rnd.random() < 0.5: emit("add [%s:%s + %d], %s" % (sg, r, rnd.randrange(0, 13), reg(s)))
def op_vga():
    k = rnd.randrange(4); s = rnd.choice([1, 2, 4]); o = rnd.randrange(0, 0x40) & ~(s - 1)
    if k <= 1:
        for _ in range(rnd.randrange(1, 4)): emit("mov [gs:%d], %s" % (rnd.randrange(0, 0x40) & ~(s - 1), reg(s)))
    elif k == 2: emit("mov %s, [gs:%d]" % (reg(s), o)); hsh()
    else: emit("mov [gs:%d], %s" % (o, reg(s))); emit("mov %s, [gs:%d]" % (reg(s), o))
def op_io():
    k = rnd.randrange(3)
    if k == 0: emit("out 0x80, al")
    elif k == 1: emit("in al, 0x80")
    else: emit("mov %s, ebp" % mem(4)); emit("out 0x80, al")
def op_x87():
    k = rnd.randrange(8)
    if k == 0: emit("fld dword %s" % mem(4)); emit("fstp dword %s" % mem(4))
    elif k == 1: emit("fld qword %s" % mem(8)); emit("fstp qword %s" % mem(8))
    elif k == 2: emit("fild qword %s" % mem(8)); emit("fistp qword %s" % mem(8))
    elif k == 3: emit("fild %s" % ("word " + mem(2) if rnd.random() < 0.5 else "dword " + mem(4))); emit("fistp %s" % ("word " + mem(2) if rnd.random() < 0.5 else "dword " + mem(4)))
    elif k == 4:
        emit("fld dword %s" % mem(4))
        for _ in range(rnd.randrange(1, 4)): emit("%s %s" % (rnd.choice(["fadd", "fmul", "fsub"]), "dword " + mem(4) if rnd.random() < 0.6 else "qword " + mem(8)))
        emit("fst dword %s" % mem(4)); emit("fstp qword %s" % mem(8))
    elif k == 5: emit("fild dword %s" % mem(4)); emit("fild dword %s" % mem(4)); emit("faddp st1, st0"); emit("fistp dword %s" % mem(4))
    elif k == 6: emit("fld tword %s" % mem(10)); emit("fstp tword %s" % mem(10))
    else: emit("fild word %s" % mem(2)); emit("ficom word %s" % mem(2)); emit("fnstsw ax"); emit("fistp word %s" % mem(2)); hsh("eax")
fields = {f: [] for f in range(NF)}        # modifiable fields of the functions: (label, size)
def op_call(): emit("call fn%d" % rnd.randrange(NF))
def op_smc_call():
    f = rnd.randrange(NF // 2)             # the first half of the functions have fields
    for _ in range(rnd.randrange(1, 6)):
        i, s = rnd.choice(FSET); s2 = rnd.choice([1, 2, 2]) if s == 2 else rnd.choice([1, 2, 4])
        emit("mov [cs:fn%d_%d + %d], %s" % (f, i, rnd.randrange(0, s - s2 + 1), reg(s2)))
    emit("call fn%d" % f); hsh()
def op_smc_next():
    """stores to the code just ahead (often being fetched), then a jump to it"""
    l = lab(); n = rnd.randrange(1, 7); flds = []
    kinds = [rnd.choice([2, 4]) for _ in range(rnd.randrange(2, 7))]
    for _ in range(n):
        j = rnd.randrange(len(kinds)); s = kinds[j]; s2 = rnd.choice([x for x in (1, 2, 4) if x <= s])
        emit("mov [cs:%s_%d + %d], %s" % (l, j, rnd.randrange(0, s - s2 + 1), reg(s2)))
        if mode == 5 and rnd.random() < 0.5: op_store()
    if mode == 5:
        for _ in range(rnd.randrange(0, 6)): op_store()
    if rnd.random() < 0.4: op_load()
    emit("jmp %s" % l)
    out.append("times %d db 0xCC" % rnd.choice([0, 1, 3, 7, 13, 18, 30]))
    out.append("%s:" % l)
    for j, s in enumerate(kinds):
        r = reg(s); emit("mov %s, 0x%x" % (r, imm() if s == 2 else imm(4)) if s == 2 else "mov %s, dword 0x%x" % (r, imm(4)))
        out.append("%s_%d equ $ - %d" % (l, j, s)); hsh(r if s == 4 else "e" + r)
def op_branch():
    l = lab(); s = size(); emit("cmp %s, %s" % (reg(s), mem(s))); sv = dict(regs)
    emit("%s %s" % (rnd.choice(["jz", "jnz", "jc", "jnc", "js", "jle"]), l))
    n0 = len(stack); rnd.choice([op_load, op_store, op_alu_rm, op_rmw])()
    for r in regs: regs[r] = regs[r] if regs[r] == sv[r] else None
    out.append("%s:" % l)
def op_burst():
    """stores to one or two lines, then loads from them"""
    for _ in range(rnd.randrange(3, 10)): op_store()
    for _ in range(rnd.randrange(1, 4)): op_load()
def op_mark(): emit("mov ax, bp"); emit("out 0xE4, ax")
def op_after():
    """a load, then what follows it at once"""
    s = size(); d = reg(s); k = rnd.randrange(12)
    if k < 4: emit("mov %s, %s" % (d, mem(s)))
    elif k < 8: emit("%s %s, %s" % (rnd.choice(["add", "sub", "xor", "and", "or", "cmp", "adc", "sbb", "test"]), d, mem(s)))
    elif k == 8: op_movx(); d = out[-1].split()[1].rstrip(",")
    elif k == 9 and stack: s = stack.pop(); d = reg(s); emit("pop %s" % d)
    else:
        near = [e for e in range(16) if ptr_val[e][1] == 0x2000]
        r = rnd.choice(["si", "di", "bx"]); emit("mov %s, [0x%04x]" % (r, PTR + 4 * rnd.choice(near))); regs[r] = None
        emit(rnd.choice(["mov %s, [%s + %d]" % (reg(s), r, rnd.randrange(12)), "add %s, [%s]" % (reg(s), r), "mov [%s + 4], %s" % (r, reg(s)), "lea ax, [%s + 3]" % r, "add %s, %d" % (r, rnd.randrange(8))]))
        return
    n = {1: 8, 2: 16, 4: 32}[s] if d in R8 + R16 + R32 else 32
    for _ in range(rnd.choice([1, 1, 1, 2, 3])):
        e = rnd.randrange(34); z = rnd.choice(["c", "nc", "z", "nz", "s", "ns", "o", "no", "le", "g", "be", "a"]); r2 = {8: R8, 16: R16, 32: R32}[8 if d in R8 else 16 if d in R16 else 32]
        if e < 3: emit("%s %s, %s" % (rnd.choice(["adc", "sbb"]), rnd.choice(r2), rnd.choice([d, rnd.choice(r2)])))
        elif e < 5: emit("set%s %s" % (z, rnd.choice(R8)))
        elif e == 5: emit("lahf"); hsh("eax")
        elif e == 6: emit("pushf"); emit("pop ax"); hsh("eax")
        elif e < 9: l = lab(); emit("j%s %s" % (z, l)); emit(rnd.choice(["inc ebp", "xor ebp, %s" % rnd.choice(R32), "not eax"])); out.append("%s:" % l)
        elif e == 9: emit("%s %s, %s" % (rnd.choice(["rcl", "rcr"]), rnd.choice([d, rnd.choice(r2)]), rnd.choice(["1", "cl", "3"])))
        elif e < 12: emit("%s %s" % (rnd.choice(["inc", "dec", "neg", "not"]), rnd.choice([d, rnd.choice(r2)])))
        elif e == 12: emit(rnd.choice(["cmc", "stc", "clc", "sahf", "cbw", "cwd", "cwde", "cdq"]))
        elif e < 15: emit("%s %s, %s" % (rnd.choice(["mov", "add", "xor", "cmp", "test", "xchg"]), rnd.choice(r2), d))
        elif e == 15: emit("%s %s" % (rnd.choice(["mul", "imul"]), d))
        elif e == 16: emit("xor dx, dx"); emit("or cx, 1"); emit("div cx")
        elif e == 17: emit(rnd.choice(["daa", "das", "aaa", "aas", "aam", "aad", "xlatb"]))
        elif e == 18: emit("%s %s, %s, %s" % (rnd.choice(["shld", "shrd"]), rnd.choice(R32), rnd.choice(R32), rnd.choice(["cl", "5"])))
        elif e < 21: emit("%s %s, %s" % (rnd.choice(["shl", "shr", "sar", "rol", "ror"]), rnd.choice([d, rnd.choice(r2)]), rnd.choice(["1", "cl", "4"])))
        elif e == 21: emit(rnd.choice(["bswap %s" % rnd.choice(R32), "bsf ecx, eax", "bsr edx, ecx", "bt eax, 5", "bts ecx, 3", "btr edx, 7"]))
        elif e == 22: emit(rnd.choice(["movzx eax, cl", "movsx edx, ax", "movzx ecx, dh", "movsx cx, al"]))
        elif e == 23: emit("lea %s, [%s + %s*2 + 3]" % (rnd.choice(R32), rnd.choice(R32), rnd.choice(R32)))
        elif e == 24: emit("pusha"); emit("popa")
        elif e == 25: emit("enter 4, 0"); emit("leave")
        elif e == 26 and len(stack) < 12: emit("push %s" % rnd.choice(R16)); stack.append(2)
        elif e == 27: emit("mov %s, %s" % (mem(s), reg(s)))
        elif e == 28: emit("mov %s, %s" % (rnd.choice(r2), mem({8: 1, 16: 2, 32: 4}[8 if d in R8 else 16 if d in R16 else 32])))
        elif e == 29: emit("call fn%d" % rnd.randrange(NF))
        elif e == 30: l = lab(); emit("jmp short %s" % l); emit("not ebp"); out.append("%s:" % l)
        elif e == 31: emit("fild word %s" % mem(2)); emit("fistp dword %s" % mem(4))
        elif e == 32: emit("push ds"); emit("pop es")
        else: emit("nop")
    if rnd.random() < 0.4: hsh()
W = {0: [(op_load, 20), (op_store, 16), (op_alu_rm, 8), (op_rmw, 9), (op_movx, 4), (op_push, 6), (op_pop, 6), (op_string, 5), (op_ptr, 4), (op_vga, 3), (op_io, 2), (op_x87, 5), (op_call, 3), (op_smc_call, 1), (op_smc_next, 1), (op_branch, 5), (op_burst, 1), (op_mark, 1)],
     1: [(op_load, 34), (op_store, 16), (op_alu_rm, 12), (op_rmw, 12), (op_movx, 5), (op_push, 4), (op_pop, 4), (op_string, 4), (op_ptr, 5), (op_branch, 4), (op_mark, 1), (op_x87, 2), (op_vga, 1), (op_call, 2)],
     2: [(op_load, 16), (op_store, 26), (op_alu_rm, 6), (op_rmw, 10), (op_movx, 4), (op_push, 8), (op_pop, 8), (op_string, 8), (op_burst, 6), (op_vga, 3), (op_io, 2), (op_branch, 3), (op_mark, 1), (op_x87, 3), (op_ptr, 2)],
     3: [(op_load, 10), (op_store, 10), (op_alu_rm, 4), (op_rmw, 4), (op_push, 3), (op_pop, 3), (op_call, 14), (op_smc_call, 10), (op_smc_next, 10), (op_branch, 5), (op_vga, 2), (op_io, 1), (op_mark, 1), (op_string, 2), (op_burst, 1)],
     4: [(op_load, 10), (op_store, 10), (op_x87, 40), (op_rmw, 4), (op_call, 2), (op_branch, 2), (op_mark, 1), (op_vga, 1), (op_push, 2), (op_pop, 2), (op_string, 2)],
     5: [(op_smc_next, 30), (op_store, 10), (op_load, 8), (op_call, 4), (op_smc_call, 6), (op_alu_rm, 3), (op_mark, 1)],
     6: [(op_after, 60), (op_store, 8), (op_load, 4), (op_push, 3), (op_pop, 2), (op_call, 1), (op_mark, 1)]}[mode]
FSET = [(0, 2), (1, 2), (2, 4), (3, 2), (4, 4), (5, 2)]
ops, wts = [w[0] for w in W], [w[1] for w in W]
for _ in range(nops):
    if len(stack) > 10: op_pop()
    else: rnd.choices(ops, wts)[0]()
while stack: op_pop()
body, out = out, []
for f in range(NF):                        # functions: the stack is left as it was; the pointers are kept or reloaded by the caller's known values
    out.append("times 0x%04x - ($ - $$) db 0xCC" % (0x3000 + f * 0x1000 + (CS0 + rnd.randrange(3)) * 16 + rnd.randrange(0, 16)))
    out.append("fn%d:" % f)
    if f < NF // 2:
        for i, s in FSET:
            r = reg(s); emit("%s %s, %s0x%x" % ("mov", r, "dword " if s == 4 else "", imm() if s == 2 else imm(4)))
            out.append("fn%d_%d equ $ - %d" % (f, i, s)); emit("xor ebp, %s" % (r if s == 4 else "e" + r))
            if rnd.random() < 0.4: emit("rol ebp, 3")
    else:
        for _ in range(rnd.randrange(2, 9)):
            s = size(); a = "[0x%04x]" % addr(s)
            emit(rnd.choice(["mov %s, %s" % (reg(s), a), "mov %s, %s" % (a, reg(s)), "add %s, %s" % (reg(s), a), "xor %s, %s" % (a, reg(s)), "xor ebp, eax", "inc edx", "lea ecx, [ecx + eax*4 + 1]"]))
    emit("ret")
funs = out
print("; memrand.py seed %d, %d operations, mode %d, %d loops: data sets %02x-%02x, pages %s, code sets %02x" % (seed, nops, mode, loops, S0, S0 + NS - 1, PAGES, CS0))
print("BITS 16\norg 0\n    jmp near start\nloopn dw %d\nstart:" % loops)
for s in ["cli", "cld", "xor eax, eax", "mov ss, ax", "mov sp, 0x7000", "mov ax, 0x2000", "mov ds, ax", "mov es, ax", "xor ax, ax", "mov fs, ax",
          "mov word [fs:0x20*4], irq20", "mov [fs:0x20*4 + 2], cs", "mov ax, 0xB800", "mov gs, ax", "fninit", "mov eax, 0x%08x" % rnd.randrange(1 << 32)]:
    print("    " + s)
n = [0]
def fill(seg, first, count):
    n[0] += 1; k = n[0]
    print("    mov bx, 0x%04x\n    mov cx, %d\nI%d:\n    mov %s[bx], eax\n    imul eax, eax, 0x0019660D\n    add eax, 0x3C6EF35F\n    add bx, 4\n    loop I%d" % (first, count, k, seg, k))
for p in PAGES: fill("", p * 0x1000 + S0 * 16, NS * 4)
fill("gs:", 0, 16)
print("    push word 0x3000\n    pop ss\n    mov esp, 0x%04x" % SPTOP)
fill("ss:", SPTOP - 64, 16)
for k, (o, sg) in enumerate(ptr_val): print("    mov dword [0x%04x], 0x%04x%04x" % (PTR + 4 * k, sg, o))
for s in ["mov eax, 0x11223344", "mov ecx, 0x55667788", "mov edx, 0x99AABBCC", "xor ebp, ebp", "xor esi, esi", "xor edi, edi", "xor ebx, ebx"]: print("    " + s)
print("%ifdef IRQ\n    sti\n%endif\nagain:\n    mov si, 0\n    mov di, 0\n    mov bx, 0")
print("\n".join(body))
print("    push ds\n    pop es\n    dec word [cs:loopn]\n    jnz near again\n    cli\n    cld")
print("    mov [cs:svr], eax\n    mov [cs:svr + 4], ecx\n    mov [cs:svr + 8], edx\n    mov [cs:svr + 12], ebp\n    mov [cs:svr + 16], esp")
def dump(seg, first, count):
    n[0] += 1; k = n[0]
    print("    mov bx, 0x%04x\n    mov cx, %d\nI%d:\n    mov eax, %s[bx]\n    out dx, eax\n    add bx, 4\n    loop I%d" % (first, count, k, seg, k))
print("    mov dx, 0xE4\n    mov bx, svr\n    mov cx, 5\nD0:\n    mov eax, [cs:bx]\n    out dx, eax\n    add bx, 4\n    loop D0")
for p in PAGES: dump("", p * 0x1000 + S0 * 16, NS * 4)
dump("", PTR, 16); dump("gs:", 0, 16)
print("%ifndef IRQ")                       # interrupts leave their frames there
dump("ss:", SPTOP - 64, 16)
print("%endif")
print("    mov al, 0x01\n    out 0xE0, al\n    hlt\nirq20:\n    iret\nalign 4\nsvr times 8 dd 0")
print("%if ($ - $$) > 0x3000\n%error \"the body is too long\"\n%endif")
print("\n".join(funs))
