#!/usr/bin/env python3
"""x87irq_rand.py SEED NOPS MODE [log,nots] > OUT.asm: a random 16-bit real-mode program of x87 instructions
with memory operands, one behind the other (the FPU still busy with the one before), mixed
with CPU instructions that read what the FPU has just stored and store what it is about to
load, with status / control / environment instructions, FWAIT, transcendentals, and with
CR0.TS set now and then (vector 7: the handler clears it, every second time through an
FNSAVE / FRSTOR pair, the way an operating system switches the coprocessor lazily).

All x87 exceptions stay masked, so no result depends on when an interrupt is taken: a hardware
interrupt (vectors 20h / 21h, handler = a little stack traffic and IRET) may fall anywhere.
At the end the program sends its data area, its registers, the count of vector-7 traps and
the FNSAVE image of the coprocessor to port E4, word by word, then writes 01 to port E0.
The same program run with and without interrupts must send the same words, and must end.

MODE: 0 = any mix, 1 = memory operands back to back, 2 = control and transcendentals,
3 = CPU / FPU interplay on the same memory."""
import random
import sys

seed, nops, mode = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
rnd = random.Random(seed * 7919 + mode * 31 + 5)
DATA = 0x3000
REGS_AT, SAVE, SAVE2, SAVE3, ENV, CWTAB = 0x100, 0x130, 0x200, 0x280, 0x300, 0x320
NMCNT = REGS_AT + 30
CWS = [0x037F, 0x027F, 0x007F, 0x0F7F, 0x0B7F, 0x077F, 0x0C7F, 0x137F]
# optional fourth argument, words joined by commas:
#   log   the vector-7 handler also notes the address of each trapping instruction (96 words
#         at DATA + 0x400, sent to port E4 after the usual words)
#   nots  CR0.TS is never set (no vector-7 trap): for comparisons between speed settings while
#         the trap of an x87 instruction right behind LMSW still depends on the setting
FLAGS = sys.argv[4].split(",") if len(sys.argv) > 4 else []
use_ts = seed % 3 != 0 and "nots" not in FLAGS
use_mp = seed % 2 == 0
LOG = "log" in FLAGS
LOGP, LOGT, LOGN = 0x3F0, 0x400, 96
out = []
depth = [0]
label_n = [0]
SCR = ["ax", "cx", "dx", "di"]


def emit(s):
    out.append("    " + s)


def lab():
    label_n[0] += 1
    return "X%d" % label_n[0]


def bump(d):
    depth[0] = max(0, min(8, depth[0] + d))


def off(size, store=False):
    lo = 0x80 if (store and rnd.random() < 0.85) else 0
    o = rnd.randrange(lo, 0x100 - size + 1)
    if rnd.random() < 0.7:
        o &= ~(min(size, 4) - 1)
    return max(o, lo)


def mem(o, dense=False):
    k = rnd.choice([0, 1, 3] if (dense or mode == 1) else [0, 1, 2, 3])
    if k == 0:
        return "[0x%04x]" % (DATA + o)
    if k == 1:
        return "[bx + %d]" % o
    if k == 2:
        s = rnd.randrange(0, o + 1)
        emit("mov si, %d" % s)
        return "[bx + si + %d]" % (o - s)
    return "[bp %+d]" % (o - 0x40)


def op_load(dense=False):
    ins, t, sz = rnd.choice([("fld", "dword", 4)] * 4 + [("fld", "qword", 8)] * 2 + [("fld", "tword", 10),
                            ("fild", "word", 2), ("fild", "dword", 4), ("fild", "qword", 8)])
    emit("%s %s %s" % (ins, t, mem(off(sz), dense)))
    bump(1)


def op_store(dense=False):
    ins, t, sz, pop = rnd.choice([("fst", "dword", 4, 0), ("fst", "qword", 8, 0), ("fstp", "dword", 4, 1),
                                  ("fstp", "dword", 4, 1), ("fstp", "qword", 8, 1), ("fstp", "tword", 10, 1),
                                  ("fist", "word", 2, 0), ("fist", "dword", 4, 0), ("fistp", "word", 2, 1),
                                  ("fistp", "word", 2, 1), ("fistp", "dword", 4, 1), ("fistp", "qword", 8, 1)])
    emit("%s %s %s" % (ins, t, mem(off(sz, True), dense)))
    bump(-pop)


def op_arith(dense=False):
    if rnd.random() < 0.7:
        ins = rnd.choice(["fadd", "fsub", "fsubr", "fmul", "fmul", "fdiv", "fdivr", "fcom", "fcomp"])
        t, sz = rnd.choice([("dword", 4), ("qword", 8)])
    else:
        ins = rnd.choice(["fiadd", "fisub", "fisubr", "fimul", "fidiv", "fidivr", "ficom", "ficomp"])
        t, sz = rnd.choice([("word", 2), ("dword", 4)])
    emit("%s %s %s" % (ins, t, mem(off(sz), dense)))
    if ins in ("fcomp", "ficomp"):
        bump(-1)


def op_reg():
    i = rnd.randrange(1, 8)
    c, d = rnd.choice([("fxch st%d" % i, 0), ("fld st%d" % i, 1), ("fadd st0, st%d" % i, 0),
                       ("fadd st%d, st0" % i, 0), ("faddp st%d, st0" % i, -1), ("fmulp st%d, st0" % i, -1),
                       ("fsubp st%d, st0" % i, -1), ("fdivrp st%d, st0" % i, -1), ("fchs", 0), ("fabs", 0),
                       ("fsqrt", 0), ("frndint", 0), ("ftst", 0), ("fxam", 0), ("fld1", 1), ("fldz", 1),
                       ("fldpi", 1), ("fldl2e", 1), ("fincstp", 0), ("fdecstp", 0), ("ffree st%d" % i, 0),
                       ("fcompp", -2), ("fnop", 0), ("fucomp st%d" % i, -1)])
    emit(c)
    bump(d)


def op_ctl():
    k = rnd.randrange(8)
    if k == 0:
        emit("fnstsw ax")
        emit("xor di, ax")
    elif k == 1:
        emit("fnstsw %s" % mem(off(2, True)))
    elif k == 2:
        emit("fnstcw %s" % mem(off(2, True)))
    elif k == 3:
        emit("fldcw [0x%04x]" % (DATA + CWTAB + 2 * rnd.randrange(len(CWS))))
    elif k == 4:
        emit("fnclex")
    elif k == 5:
        emit("fwait")
    elif k == 6:
        emit("fnstsw ax")
        emit("sahf")
        l = lab()
        emit("%s %s" % (rnd.choice(["jc", "jz", "jp", "jnc", "jnz", "jnp"]), l))
        emit("%s dword [bx + %d]" % (rnd.choice(["fadd", "fmul", "fsub"]), off(4)))
        out.append("%s:" % l)
    else:
        emit("fwait")
        emit("fnstsw ax")
        emit("add dx, ax")


def op_env():
    k = rnd.randrange(3)
    if k == 0:
        emit("fnstenv [0x%04x]" % (DATA + ENV))
        emit("fldenv [0x%04x]" % (DATA + ENV))
    elif k == 1:
        emit("fnsave [0x%04x]" % (DATA + SAVE3))
        emit("frstor [0x%04x]" % (DATA + SAVE3))
    else:
        emit("fnsave [0x%04x]" % (DATA + SAVE3))
        emit("fwait")
        emit("frstor [0x%04x]" % (DATA + SAVE3))


def op_trans():
    c, d = rnd.choice([("fsin", 0), ("fcos", 0), ("fptan", 1), ("fpatan", -1), ("f2xm1", 0), ("fyl2x", -1),
                       ("fyl2xp1", -1), ("fsincos", 1), ("fscale", 0), ("fxtract", 1), ("fprem", 0),
                       ("fprem1", 0)])
    emit(c)
    bump(d)


def op_cpu():
    k = rnd.randrange(10)
    r = rnd.choice(SCR)
    if k == 0:
        emit("mov %s, %s" % (r, mem(off(2))))
    elif k == 1:
        emit("mov %s, %s" % (mem(off(2, True)), r))
    elif k == 2:
        emit("add %s, %s" % (r, mem(off(2))))
    elif k == 3:
        emit("add %s, %s" % (mem(off(2, True)), r))
    elif k == 4:
        emit("push %s" % r)
        emit("pop %s" % rnd.choice(SCR))
    elif k == 5:
        emit("mov e%s, %s" % (r, mem(off(4))))
    elif k == 6:
        emit("mov %s, e%s" % (mem(off(4, True)), r))
    elif k == 7:
        emit("inc %s" % r)
    elif k == 8:
        emit("lea %s, [bx + %d]" % (r, rnd.randrange(256)))
    else:
        emit("xchg %s, %s" % (r, rnd.choice(SCR)))


def op_interplay():
    k = rnd.randrange(6)
    if k == 0 and depth[0] >= 1:          # the FPU stores, the CPU reads it at once
        o = off(2, True)
        emit("fistp word %s" % mem(o, True))
        emit("mov ax, [0x%04x]" % (DATA + o))
        emit("add di, ax")
        bump(-1)
    elif k == 1:                          # the CPU stores, the FPU loads it at once
        o = off(2, True)
        emit("mov [0x%04x], cx" % (DATA + o))
        emit("fild word %s" % mem(o, True))
        bump(1)
    elif k == 2 and depth[0] >= 1:
        o = off(4, True)
        emit("fstp dword %s" % mem(o, True))
        emit("mov eax, [0x%04x]" % (DATA + o))
        emit("xor edx, eax")
        bump(-1)
    elif k == 3:
        o = off(4, True)
        emit("mov [0x%04x], edx" % (DATA + o))
        emit("fld dword %s" % mem(o, True))
        bump(1)
    elif k == 4:
        o = off(2, True)
        emit("fnstsw %s" % mem(o, True))
        emit("mov ax, [0x%04x]" % (DATA + o))
        emit("xor di, ax")
    elif depth[0] >= 1:                   # the FPU stores, then loads the same place
        o = off(8, True)
        emit("fst qword %s" % mem(o, True))
        emit("fld qword [0x%04x]" % (DATA + o))
        bump(1)
    else:
        op_load()


def op_loop():
    l = lab()
    emit("mov cx, %d" % rnd.randrange(2, 5))
    out.append("%s:" % l)
    k = rnd.randrange(3)
    if k == 0:                            # the inner step of a filter
        emit("fld dword [bx + %d]" % off(4))
        emit("fmul dword [bx + %d]" % off(4))
        emit("fadd dword [bx + %d]" % off(4))
        emit("fstp dword [bx + %d]" % off(4, True))
    elif k == 1:                          # samples in and out as integers
        emit("fild word [bx + %d]" % off(2))
        emit("fmul qword [bx + %d]" % off(8))
        emit("fistp word [bx + %d]" % off(2, True))
    else:
        emit("fld qword [bx + %d]" % off(8))
        emit("fld dword [bx + %d]" % off(4))
        emit("fmulp st1, st0")
        emit("fadd qword [bx + %d]" % off(8))
        emit("fstp qword [bx + %d]" % off(8, True))
    emit("loop %s" % l)


def op_ts():
    emit("smsw ax")
    emit("or al, 8")
    emit("lmsw ax")


W = {0: [14, 14, 18, 14, 8, 2, 4, 10, 8, 4, 4],
     1: [20, 20, 30, 6, 4, 1, 0, 3, 8, 6, 2],
     2: [12, 12, 10, 14, 14, 8, 14, 6, 4, 2, 4],
     3: [10, 12, 12, 6, 8, 2, 2, 16, 24, 4, 4]}[mode]
OPS = [op_load, op_store, op_arith, op_reg, op_ctl, op_env, op_trans, op_cpu, op_interplay, op_loop, op_ts]
if not use_ts:
    W[10] = 0
for _ in range(nops):
    if depth[0] == 0 and rnd.random() < 0.8:
        op_load()
    elif depth[0] >= 7 and rnd.random() < 0.8:
        emit("fstp %s" % rnd.choice(["dword [bx + %d]" % off(4, True), "qword [bx + %d]" % off(8, True)]))
        bump(-1)
    else:
        rnd.choices(OPS, weights=W)[0]()

print("; x87irq_rand.py seed %d, %d operations, mode %d" % (seed, nops, mode))
print("BITS 16")
print("org 0")
print("    jmp near start")
print("times 0x100 - ($ - $$) db 0")
print("start:")
for s in ["cli", "cld", "xor eax, eax", "xor ebx, ebx", "xor ecx, ecx", "xor edx, edx", "xor esi, esi",
          "xor edi, edi", "xor ebp, ebp", "mov bx, cs", "mov ds, bx", "mov es, bx", "mov ss, bx",
          "mov esp, 0x2FF0", "xor bx, bx", "mov fs, bx", "mov gs, bx",
          "mov word [fs:0x20*4], irq20", "mov [fs:0x20*4 + 2], cs",
          "mov word [fs:0x21*4], irq20", "mov [fs:0x21*4 + 2], cs",
          "mov word [fs:7*4], nm7", "mov [fs:7*4 + 2], cs",
          "mov bx, 0x%04x" % DATA, "mov bp, 0x%04x" % (DATA + 0x40), "fninit"] + \
         (["smsw ax", "or al, 2", "lmsw ax"] if use_mp else []) + \
         ["mov ax, 0x1111", "mov cx, 0x2222", "mov dx, 0x3333", "mov di, 0x5555", "%ifdef IRQ", "sti", "%endif"]:
    print("    " + s if not s.startswith("%") else s)
print("\n".join(out))
print("    cli")
print("    cld")
print("    clts")
print("    fnsave [0x%04x]" % (DATA + SAVE))
print("    fwait")
print("    mov bx, 0x%04x" % DATA)
for i, r in enumerate(["eax", "ecx", "edx", "esi", "edi", "ebp", "esp"]):
    print("    mov [bx + %d], %s" % (REGS_AT + 4 * i, r))
print("    pushf")
print("    pop word [bx + %d]" % (REGS_AT + 28))
print("    mov si, bx")
print("    mov cx, %d" % ((SAVE + 94) // 2))
print("    mov dx, 0xE4")
print("outl:")
print("    lodsw")
print("    out dx, ax")
print("    loop outl")
if LOG:
    print("    mov si, 0x%04x" % (DATA + LOGT))
    print("    mov cx, %d" % LOGN)
    print("outl2:")
    print("    lodsw")
    print("    out dx, ax")
    print("    loop outl2")
print("    mov al, 0x01")
print("    out 0xE0, al")
print("    hlt")
print("irq20:")
print("    push ax")
print("    push bx")
print("    mov bx, sp")
print("    mov ax, [ss:bx + 2]")
print("    pop bx")
print("    pop ax")
print("    iret")
print("nm7:")
print("    clts")
print("    inc word [cs:0x%04x]" % (DATA + NMCNT))
if LOG:
    print("    push bx")
    print("    push ax")
    print("    mov bx, sp")
    print("    mov ax, [ss:bx + 4]")
    print("    mov bx, [cs:0x%04x]" % (DATA + LOGP))
    print("    cmp bx, 0x%04x" % (DATA + LOGT + 2 * LOGN))
    print("    jae nm7l")
    print("    mov [cs:bx], ax")
    print("    add word [cs:0x%04x], 2" % (DATA + LOGP))
    print("nm7l:")
    print("    pop ax")
    print("    pop bx")
print("    test byte [cs:0x%04x], 1" % (DATA + NMCNT))
print("    jz nm7x")
print("    fnsave [cs:0x%04x]" % (DATA + SAVE2))
print("    frstor [cs:0x%04x]" % (DATA + SAVE2))
print("nm7x:")
print("    iret")
print("%if ($ - $$) > 0x2800")
print('%error "the program reaches its stack"')
print("%endif")
print("times 0x%04x - ($ - $$) db 0" % DATA)
print("    dd 1.0, -1.0, 0.5, 2.0, 3.14159, -0.001, 1.0e10, 1.0e-10")
print("    dd 123456.789, -7.25, 0.0, 65536.0, 1.0e38, 1.0e-38, 0.33333, -100.0")
print("    dq 1.0, -2.5, 1.0e100, 1.0e-100, 0.1, 3.0, -1234567.875, 1.0e-300")
print("%assign i 0")
print("%rep 0x80")
print("    db (i * 37 + 11) & 0xFF")
print("%assign i i + 1")
print("%endrep")
print("times 0x%04x - ($ - $$) db 0" % (DATA + CWTAB))
print("    dw " + ", ".join("0x%04x" % c for c in CWS))
if LOG:
    print("times 0x%04x - ($ - $$) db 0" % (DATA + LOGP))
    print("    dw 0x%04x" % (DATA + LOGT))
    print("times 0x%04x - ($ - $$) db 0" % (DATA + LOGT + 2 * LOGN + 0x10))
else:
    print("times 0x40 db 0")
