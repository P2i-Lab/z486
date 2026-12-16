#!/usr/bin/env python3
"""xsrand.py SEED NOPS MODE [LOOPS] > OUT.asm: a random program of x87 instructions and what follows each of them at once (bench tb_protected_mode, real mode
start at 1000:0000 as memrand.py's programs). 32-bit flat code at CPL 0 with paging and CR0.WP; pages made absent or read-only just before an x87 instruction or
before its successor: the page fault handler logs the EIP, the address and the error code, mends the page and returns, so an instruction run twice or skipped
shows; CR0.TS set (#NM: logged, CLTS), exceptions unmasked by FLDCW (#MF: the status word and the EIP logged, FNCLEX). Words to port E4: hashes of the
registers, of the log, of the memory; they must not depend on the memory's timing, on the slots nor on the interrupts (+fuzz_irq_period with IRQ defined).
MODE 0 any mix, every exception masked; 1 the same with FLDCW to words that unmask exceptions; 2 page faults often; 3 both, CR0.TS too; 4 x87 memory forms dense."""
import random, sys
seed, nops, mode = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
loops = int(sys.argv[4]) if len(sys.argv) > 4 else 3
rnd = random.Random(seed * 15485863 + mode)
NP = 8; FR0 = 0x40000; PD, PT0, PT1 = 0x30000, 0x31000, 0x32000; L0 = 0x00400000
R32 = ["eax", "ecx", "edx"]
out = []; nl = [0]; dep = [3]; nobase = [0]; hot = []          # hot: a page made absent or read-only, for the next operands
def emit(s): out.append("    " + s)
def lab(): nl[0] += 1; return "M%d" % nl[0]
def r(): return rnd.choice(R32)
def page(fault=True):
    if hot and fault and rnd.random() < 0.7: return hot.pop()
    return rnd.randrange(NP)
def faddr(n, p=None):                              # in the float area (0-7F), or across two pages
    p = page() if p is None else p
    if rnd.random() < (0.12 if mode in (2, 3) else 0.05): return L0 + p * 0x1000 + 0x1000 - rnd.randrange(1, n + 1)
    a = rnd.randrange(0, 0x80 - n + 1)
    if rnd.random() < 0.85: a &= ~(min(n, 8) - 1)
    return L0 + p * 0x1000 + a
def iaddr(n, p=None):                              # in the integer area (80-FF)
    p = page() if p is None else p; a = 0x80 + rnd.randrange(0, 0x80 - n + 1)
    if rnd.random() < 0.8: a &= ~(min(n, 4) - 1)
    return L0 + p * 0x1000 + a
def ref(a, load=True):
    k = rnd.random()
    if k < 0.45 or nobase[0]: return "[0x%08x]" % a
    b = rnd.choice(["esi", "edi", "ebx"]); d = rnd.choice([0, 0, 4, 0x40, 0x1234])
    if load and k > 0.85: emit("mov dword [0x10000 + ptrs], 0x%08x" % (a - d)); emit("mov %s, [0x10000 + ptrs]" % b)   # the base comes from a load
    else: emit("mov %s, 0x%08x" % (b, a - d))
    return "[%s + 0x%x]" % (b, d) if d else "[%s]" % b
def hsh(x=None): emit("xor ebp, %s" % (x or r())); emit("rol ebp, %d" % rnd.choice([1, 3, 5, 7]))
# ---- x87 instructions: (text needing an operand size or not, change of the depth)
def x_mem(force=None):
    """an m32 form (the overlay 9C5), sometimes an m16, m64 one"""
    k = rnd.random()
    if k < 0.75:
        ops = [("fadd dword", 0), ("fmul dword", 0), ("fsub dword", 0), ("fsubr dword", 0), ("fdiv dword", 0), ("fdivr dword", 0), ("fcom dword", 0)]
        iops = [("fiadd dword", 0), ("fimul dword", 0), ("fisub dword", 0), ("ficom dword", 0)]
        if dep[0] < 7: ops += [("fld dword", 1)] * 6; iops += [("fild dword", 1)] * 4
        if dep[0] > 2: ops += [("fcomp dword", -1)]; iops += [("ficomp dword", -1)]
        o, d = rnd.choice(ops + iops); a = iaddr(4) if o[1] == "i" else faddr(4)
    else:
        ops = [("fadd qword", 0), ("fmul qword", 0), ("fiadd word", 0)]
        if dep[0] < 7: ops += [("fld qword", 1), ("fild word", 1), ("fild qword", 1), ("fld tword", 1)]
        o, d = rnd.choice(ops); n = {"qword": 8, "word": 2, "tword": 10}[o.split()[1]]; a = iaddr(n) if o[1] == "i" else faddr(n)
    m = ref(a); emit("%s %s" % (o, m)); dep[0] += d
def x_reg():
    i = rnd.randrange(1, max(2, dep[0])); k = rnd.random()
    if k < 0.35: emit("fxch st%d" % i)
    elif k < 0.6: emit("%s st0, st%d" % (rnd.choice(["fadd", "fmul", "fsub", "fsubr", "fdiv"]), i))
    elif k < 0.7: emit("%s st%d, st0" % (rnd.choice(["fadd", "fmul", "fsub"]), i))
    elif k < 0.8 and dep[0] > 2: emit("%s st%d, st0" % (rnd.choice(["faddp", "fmulp", "fsubp", "fdivrp"]), i)); dep[0] -= 1
    elif k < 0.86 and dep[0] > 2: emit("fstp st%d" % i); dep[0] -= 1
    elif k < 0.92 and dep[0] < 7: emit(rnd.choice(["fld st%d" % rnd.randrange(dep[0]), "fld1", "fldz", "fldpi"])); dep[0] += 1
    else: emit(rnd.choice(["fchs", "fabs", "fcom st%d" % i, "ftst", "fxam", "fst st%d" % i]))
def x_store():
    k = rnd.random()
    if k < 0.45: emit("fst dword %s" % ref(faddr(4)))
    elif k < 0.7 and dep[0] > 2: emit("fstp dword %s" % ref(faddr(4))); dep[0] -= 1
    elif k < 0.85: emit("fist dword %s" % ref(iaddr(4)))
    elif dep[0] > 2:
        o, n = rnd.choice([("fstp qword", 8), ("fistp dword", 4), ("fistp qword", 8), ("fstp tword", 10), ("fistp word", 2)])
        emit("%s %s" % (o, ref(iaddr(n) if o[1] == "i" else faddr(n)))); dep[0] -= 1
CW = [0x037F, 0x027F, 0x0F7F] if mode in (0, 2, 4) else [0x037F, 0x133A, 0x1332, 0x037B, 0x0340, 0x0372, 0x133A]
def x_ctl():
    k = rnd.random()
    if k < 0.35: emit("fldcw word [0x10000 + cws + %d]" % (2 * rnd.randrange(len(CW))))
    elif k < 0.6: emit("fnstsw ax"); hsh("eax")
    elif k < 0.7: emit("fnstcw word %s" % ref(iaddr(2)))
    elif k < 0.8: emit("fnstsw word %s" % ref(iaddr(2)))
    elif k < 0.9: emit("fwait")
    elif k < 0.95: emit("fnclex")
    else:
        emit("fnstenv [0x10000 + env]")          # masks every exception: FLDCW brings the word back
        for j in (3, 5): emit("mov eax, [0x10000 + env + %d]" % (4 * j)); hsh("eax")
        emit("fldcw word [0x10000 + env]")
def i_after():
    """an integer instruction"""
    k = rnd.randrange(34)
    if k < 3: emit("%s %s, %s" % (rnd.choice(["add", "sub", "xor", "and", "or", "adc", "sbb"]), r(), rnd.choice([r(), "0x%x" % rnd.randrange(1 << 31)])))
    elif k < 7: emit("mov %s, %s" % (r(), ref(iaddr(4))))
    elif k < 10: emit("mov %s, %s" % (ref(iaddr(4)), r()))
    elif k < 12: emit("%s %s, %s" % (rnd.choice(["add", "xor", "cmp", "adc", "sub"]), r(), ref(iaddr(4))))
    elif k < 14: emit("%s %s, %s" % (rnd.choice(["add", "xor", "or"]), ref(iaddr(4)), r()))
    elif k == 14: a = r(); emit("push %s" % a); emit("pop %s" % r())
    elif k == 15: emit("push dword %s" % ref(iaddr(4))); emit("pop %s" % r())
    elif k == 16: emit("lea %s, [%s + %s*4 + 5]" % (r(), r(), r()))
    elif k == 17: emit("%s %s, %s" % (rnd.choice(["shl", "shr", "ror", "sar"]), r(), rnd.choice(["1", "7", "cl"])))
    elif k == 18: emit("%s %s" % (rnd.choice(["inc", "dec", "neg", "not"]), r()))
    elif k == 19: emit("xchg %s, %s" % (r(), r()))
    elif k == 20: emit("cdq")
    elif k == 21: emit("imul %s, %s" % (r(), rnd.choice([r(), ref(iaddr(4))])))
    elif k == 22: emit("pushfd"); emit("pop eax"); emit("and eax, 0x0CD5"); hsh("eax")
    elif k < 26: l = lab(); emit("%s %s" % (rnd.choice(["jz", "jc", "js", "jle", "jnz", "jo", "jp"]), l)); emit(rnd.choice(["inc ebp", "not ecx", "add edx, 3"])); out.append("%s:" % l)
    elif k == 26: emit("call fn%d" % rnd.randrange(3))
    elif k == 27: emit("set%s %s" % (rnd.choice(["z", "c", "s", "le"]), rnd.choice(["al", "cl", "dh"])))
    elif k == 28: emit("movzx %s, %s %s" % (r(), rnd.choice(["byte", "word"]), ref(iaddr(2))))
    elif k == 29: l = lab(); emit("jmp short %s" % l); emit("not ebp"); out.append("%s:" % l)
    elif k == 30: emit("mov esi, 0x%08x" % iaddr(4)); emit("mov edi, 0x%08x" % iaddr(4)); emit("cld"); nobase[0] = 1; x_one(); nobase[0] = 0; emit(rnd.choice(["movsd", "stosd", "lodsd", "movsb"]))
    elif k == 31: emit("%s dword %s" % (rnd.choice(["inc", "neg", "not", "dec"]), ref(iaddr(4))))
    elif k == 32: emit("mov %s, %s" % (rnd.choice(["al", "ch", "dl", "dx", "cx"]), "0x%x" % rnd.randrange(256)))
    else: emit(rnd.choice(["nop", "cmc", "stc", "cwde", "test eax, ecx", "cmp edx, eax"]))
def x_one(): rnd.choices([x_mem, x_reg, x_store], [6, 4, 2])[0]()
def op_seq():
    """1 to 4 x87 instructions, each followed at once by 0 to 2 integer ones"""
    for _ in range(rnd.randrange(1, 5)):
        x_one()
        for _ in range(rnd.choice([0, 1, 1, 2])): i_after()
    if rnd.random() < 0.3: hsh()
def op_dense():
    for _ in range(rnd.randrange(3, 9)): rnd.choices([x_mem, x_reg, x_store, i_after], [8, 3, 1, 2])[0]()
def op_int(): i_after(); hsh() if rnd.random() < 0.5 else None
def op_page():
    """a page made absent, read-only, or its Accessed / Dirty bits cleared, then x87 and integer instructions on it"""
    p = rnd.randrange(NP); emit("and dword [0x%08x], ~0x%x" % (PT1 + 4 * p, rnd.choice([1, 1, 2, 0x60, 0x20, 0x40]))); emit("invlpg [0x%08x]" % (L0 + p * 0x1000))
    hot.append(p); op_seq(); hot.clear()
def op_ts(): emit("mov eax, cr0"); emit("or al, 8"); emit("mov cr0, eax"); op_seq()
def op_mark(): emit("mov eax, ebp"); emit("out 0xE4, eax")
W = {0: [(op_seq, 60), (op_dense, 10), (op_int, 6), (x_ctl, 6), (op_page, 2), (op_mark, 2)], 1: [(op_seq, 60), (op_dense, 8), (op_int, 6), (x_ctl, 16), (op_page, 2), (op_mark, 2)],
     2: [(op_seq, 30), (op_int, 4), (x_ctl, 4), (op_page, 40), (op_mark, 2)], 3: [(op_seq, 30), (op_int, 4), (x_ctl, 14), (op_page, 24), (op_ts, 8), (op_mark, 2)],
     4: [(op_dense, 60), (op_seq, 10), (x_ctl, 3), (op_page, 4), (op_mark, 2)]}[mode]
ops, wts = [w[0] for w in W], [w[1] for w in W]
for _ in range(nops): rnd.choices(ops, wts)[0]()
body = out
print("; xsrand.py seed %d, %d operations, mode %d, %d loops" % (seed, nops, mode, loops))
print("BITS 16\norg 0\n    jmp near start\nalign 8\ngdt dq 0\n dw 0xFFFF, 0, 0x9B01, 0x00CF\n dw 0xFFFF, 0, 0x9300, 0x00CF\ngdtr dw 23\n dd 0x10000 + gdt\nidtr dw 33 * 8 - 1\n dd 0x10000 + idt\nalign 8\nidt:")
for v in range(33): print(" dw vec%d, 0x08, 0x8E00, 0" % (v if v <= 16 or v == 32 else 0))
print("""start:
    cli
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
    mov edi, 0x%x
    xor eax, eax
    mov ecx, 0xC00
    rep stosd
    mov edi, 0x%x
    mov eax, 0x67
    mov ecx, 128
I0:
    stosd
    add eax, 0x1000
    loop I0
    mov dword [0x%x], 0x%x
    mov dword [0x%x], 0x%x
    mov edi, 0x%x
    mov eax, 0x%x
    mov ecx, %d
I1:
    stosd
    add eax, 0x1000
    loop I1""" % (PD, PT0, PD, PT0 + 0x67, PD + 4, PT1 + 0x67, PT1, FR0 + 0x67, NP + 1))
# memory: floats in 0-7F and at the page ends (F80-FFF), integers in 80-FF
print("    mov edx, 0x%08x" % rnd.randrange(1 << 32))
print("""    mov esi, 0x%x
    mov ecx, %d
I2:
    push ecx
    mov edi, esi
    mov ecx, 32
I3:
    imul edx, edx, 0x0019660D
    add edx, 0x3C6EF35F
    mov eax, edx
    shr eax, 9
    mov ebx, edx
    and ebx, 7
    add ebx, 124
    shl ebx, 23
    or eax, ebx
    mov ebx, edx
    and ebx, 0x80000000
    or eax, ebx
    mov [edi], eax
    mov [edi + 0xF80], eax
    mov eax, edx
    sar eax, 12
    mov [edi + 0x80], eax
    add edi, 4
    loop I3
    add esi, 0x1000
    pop ecx
    loop I2""" % (FR0, NP + 1))
print("    mov eax, 0x%x\n    mov cr3, eax\n    mov eax, cr0\n    and eax, ~0x0E\n    or eax, 0x80010022\n    mov cr0, eax\n    jmp short P1\nP1:" % PD)
for s in ["mov eax, 0x11223344", "mov ecx, 0x55667788", "mov edx, 0x99AABBCC", "xor ebp, ebp", "xor esi, esi", "xor edi, edi", "xor ebx, ebx"]: print("    " + s)
print("%ifdef IRQ\n    sti\n%endif\nagain:\n    fninit\n    fld1\n    fldpi\n    fldl2e")
print("\n".join(body))
print("""    clts
    fnclex
    fnstenv [0x10000 + env]
    mov eax, [0x10004 + env]
    xor ebp, eax
    mov edi, 0x10000 + regs
    fldcw word [0x10000 + cws]""")
for _ in range(8): print("    fstp tword [edi]\n    add edi, 12")
print("    mov esi, 0x10000 + regs\n    mov ecx, 24\nD1:\n    lodsd\n    xor ebp, eax\n    rol ebp, 5\n    loop D1\n    mov eax, ebp\n    out 0xE4, eax")
print("    dec dword [0x10000 + loopn]\n    jnz near again\n    cli")
for s in ["eax", "ecx", "edx", "ebp"]: print("    push %s" % s)
print("    mov dx, 0xE4")
for s in range(4): print("    pop eax\n    out dx, eax")
print("    mov esi, 0x10000 + trh\n    mov ecx, 6\nD0:\n    lodsd\n    out dx, eax\n    loop D0")
print("    mov edi, 0x%x\n    mov ebp, %d\nD2:" % (FR0, NP + 1))
for a, n in ((0, 64), (0xF80, 32)):
    print("    lea esi, [edi + 0x%x]\n    xor ebx, ebx\n    mov ecx, %d\nD3_%x:\n    lodsd\n    xor ebx, eax\n    rol ebx, 5\n    add ebx, ecx\n    dec ecx\n    jnz D3_%x\n    mov eax, ebx\n    out dx, eax" % (a, n, a, a))
print("    add edi, 0x1000\n    dec ebp\n    jnz D2")
print("    mov esi, 0x%x\n    mov ecx, %d\nD4:\n    lodsd\n    out dx, eax\n    loop D4" % (PT1, NP + 1))
print("    mov al, 0x01\n    out 0xE0, al\n    hlt\nalign 4\nloopn dd %d\nptrs dd 0\ntrh dd 0, 0, 0\nnpf dd 0\nnnm dd 0\nnmf dd 0\nenv times 8 dd 0\nregs times 24 dd 0\ncws dw %s" % (loops, ", ".join("0x%04X" % c for c in CW)))
for f in range(3):
    print("align 4\nfn%d:" % f)
    for _ in range(rnd.randrange(1, 4)): print("    " + rnd.choice(["add eax, 0x%x" % rnd.randrange(1 << 31), "xor ecx, eax", "rol edx, 3", "inc ebp", "lea eax, [eax + ecx*2 + 7]", "fxch st1", "fld1\n    fstp st0"]))
    print("    ret")
# the log: LOG N, VALUE mixes a value into trh[N] (EBX used). One word per kind of fault (0 #PF, 1 #NM, 2 #MF): a load that misses its page behind a
# running instruction that raises an unmasked exception may take its page fault before or after the #MF, as the FPU's time has it
print("""%macro LOG 2
    mov ebx, [0x10000 + trh + 4 * %1]
    rol ebx, 5
    xor ebx, %2
    add ebx, 0x9E3779B9
    mov [0x10000 + trh + 4 * %1], ebx
%endmacro
vec14:                                  ; error code, EIP, CS, EFLAGS
    push eax
    push ebx
    mov eax, cr2                        ; its page: an x87 store that falls back to the 386's routine
    and eax, 0xFFFFF000                 ; probes its last byte first, so CR2's low bits depend on timing
    LOG 0, eax
    LOG 0, [esp + 8]
    LOG 0, [esp + 12]
    inc dword [0x10000 + npf]
    cmp dword [0x10000 + npf], 5000
    ja near vec0
    mov eax, cr2
    shr eax, 22
    cmp eax, 1
    jne near vec0
    mov eax, cr2
    shr eax, 12
    and eax, 0x3FF""")
print("    or dword [0x%x + eax*4], 3\n    mov eax, cr2\n    invlpg [eax]\n    pop ebx\n    pop eax\n    add esp, 4\n    iretd" % PT1)
print("""vec7:
    push eax
    push ebx
    LOG 1, [esp + 8]
    inc dword [0x10000 + nnm]
    clts
    pop ebx
    pop eax
    iretd
vec16:
    push eax
    push ebx
    LOG 2, [esp + 8]
    fnstsw ax
    and eax, 0xFFFF
    LOG 2, eax
    inc dword [0x10000 + nmf]
    fnclex
    pop ebx
    pop eax
    iretd
vec32:
    iretd""")
for v in range(17):
    if v not in (7, 14, 16): print("vec%d:\n    mov eax, 0xFA%06x\n    jmp near vecx" % (v, v))
print("vecx:\n    out 0xE4, eax\n    mov eax, [esp]\n    out 0xE4, eax\n    mov eax, [esp + 4]\n    out 0xE4, eax\n    mov eax, cr2\n    out 0xE4, eax\n    mov al, 0xFF\n    out 0xE0, al\n    hlt")
print("%if ($ - $$) > 0x1F000\n%error \"too long\"\n%endif")
