#!/usr/bin/env python3
"""mixrand.py SEED NOPS MODE > OUT.asm: a random 16-bit real-mode program that mixes the
instructions z486 runs as hardwired recipes (register moves and arithmetic, loads, stores,
PUSH / POP of registers) with instructions it runs from microcode (segment register moves,
pushes and pops, LES / LDS, XCHG, CBW / CWD, LAHF / SAHF, flag instructions, PUSHF / POPF,
string instructions, LOOP / JCXZ, MUL / DIV, XLAT, INT n / IRET, indirect and far calls,
ENTER / LEAVE, PUSHA / POPA, memory forms). Every operation is short, so that instructions
of both kinds follow each other in every order: the cycle in which an instruction starts
behind another kind must not change any result.

At the end the program sends its registers, FS, GS, its flags and its data area to port E4,
word by word, then writes 01 to port E0. An interrupt (vector 20h, handler = IRET) may be
taken anywhere: the program never reads stack memory below its stack pointer, and DS, ES
and SS always hold the program's segment. Two builds of the CPU must send the same words.

MODE: 0 = any mix, 1 = microcode-heavy, 2 = memory-heavy, 3 = 32-bit operands preferred."""
import random
import sys

seed, nops, mode = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
rnd = random.Random(seed * 104729 + mode)
DATA = 0x3000            # 0x100 bytes of data, then the pointer tables
TBL = 0x100
REGS = ["ax", "cx", "dx", "si", "di", "bp"]
R8 = ["al", "ah", "cl", "ch", "dl", "dh"]
out = []
stack = []               # model of the live stack: kinds "any", "seg" (the program's segment), "flags"
label_n = [0]
NFUN, NFAR = 4, 2


def emit(s):
    out.append("    " + s)


def lab():
    label_n[0] += 1
    return "M%d" % label_n[0]


def r16():
    return rnd.choice(REGS)


def off(step=2):
    return rnd.randrange(0, 0x80, step)


def imm():
    return rnd.choice([0, 1, 2, 0x7F, 0x80, 0xFF, 0x100, 0x7FFF, 0x8000, 0xFFFF, rnd.randrange(0x10000)])


def wide():
    return mode == 3 and rnd.random() < 0.5


def e(r):
    return "e" + r


# ---- instructions z486 runs as hardwired recipes
def h_op():
    k = rnd.randrange(14)
    r, s = r16(), r16()
    if k == 0:
        emit("mov %s, 0x%04x" % (r, imm()))
    elif k == 1:
        emit("mov %s, %s" % ((e(r), e(s)) if wide() else (r, s)))
    elif k == 2:
        emit("%s %s, %s" % (rnd.choice(["add", "sub", "xor", "and", "or", "adc", "sbb", "cmp", "test"]), r, s))
    elif k == 3:
        emit("%s %s, 0x%x" % (rnd.choice(["add", "sub", "xor", "and", "or", "cmp"]), r,
                              rnd.choice([1, 2, 4, 0x7F, 0x80, 0x1234])))
    elif k == 4:
        emit("%s %s" % (rnd.choice(["inc", "dec", "not", "neg"]), r))
    elif k == 5:
        emit("lea %s, [%s]" % (r, rnd.choice(["bx + %d" % off(1), "bx + si", "bx + di + %d" % off(1),
                                              "si + %d" % off(1), "bp + di"])))
    elif k == 6:
        emit("mov %s, [bx + %d]" % ((e(r), off(4)) if wide() else (r, off())))
    elif k == 7:
        emit("mov [bx + %d], %s" % ((off(4), e(r)) if wide() else (off(), r)))
    elif k == 8:
        emit("mov %s, [bx + %d]" % (rnd.choice(R8), off(1)))
    elif k == 9:
        emit("mov [bx + %d], %s" % (off(1), rnd.choice(R8)))
    elif k == 10:
        emit("%s %s, byte [bx + %d]" % (rnd.choice(["movzx", "movsx"]), r, off(1)))
    elif k == 11:
        emit("%s %s, 1" % (rnd.choice(["shl", "shr", "sar", "rol", "ror"]), r))
    elif k == 12:
        emit("%s %s, [bx + %d]" % (rnd.choice(["add", "sub", "xor", "and", "or", "cmp"]), r, off()))
    else:
        emit("mov word [bx + %d], 0x%04x" % (off(), imm()))


def push_reg():
    r = r16()
    emit("push %s" % (e(r) if wide() else r))
    stack.append(("any", 4 if out[-1].endswith(e(r)) else 2))


def pop_any():
    if not stack:
        return h_op()
    kind, size = stack.pop()
    if kind == "flags" and rnd.random() < 0.7:
        emit("popf")
    elif kind == "seg" and size == 2 and rnd.random() < 0.7:
        emit("pop %s" % rnd.choice(["es", "ds", "fs", "gs"]))
    elif size == 4:
        emit("pop %s" % e(r16()))
    else:
        k = rnd.randrange(4)
        if k == 0:
            emit("pop %s" % rnd.choice(["fs", "gs"]))
        elif k == 1:
            emit("pop word [bx + %d]" % off())
        else:
            emit("pop %s" % r16())


# ---- instructions z486 runs from microcode
def m_op():
    k = rnd.randrange(36)
    r, s = r16(), r16()
    if k >= 30:
        return w_op(k, r, s)
    if k == 0:
        emit("mov %s, %s" % (r, rnd.choice(["ds", "es", "cs", "ss", "fs", "gs"])))
    elif k == 1:
        emit("mov %s, %s" % (rnd.choice(["fs", "gs"]), r))
    elif k == 2:
        emit("mov %s, cs" % r)
        emit("mov %s, %s" % (rnd.choice(["es", "ds", "fs"]), r))
    elif k == 3:
        emit("mov %s, [bx + %d]" % (rnd.choice(["es", "ds", "gs"]), TBL + 0x1E))   # the program's segment
    elif k == 4:
        emit("push %s" % rnd.choice(["es", "ds", "cs", "ss"]))
        stack.append(("seg", 2))
    elif k == 5:
        emit("push %s" % rnd.choice(["fs", "gs"]))
        stack.append(("any", 2))
    elif k == 6:
        emit("%s %s, [bx + %d]" % (rnd.choice(["les", "lds"]), r, TBL + 0x10 + 4 * rnd.randrange(2)))
    elif k == 7:
        emit("xchg %s, %s" % (r, s))
    elif k == 8:
        emit("xchg %s, [bx + %d]" % (r, off()))
    elif k == 9:
        emit(rnd.choice(["cbw", "cwd", "lahf", "sahf", "clc", "stc", "cmc", "cld", "cwde", "cdq"]))
    elif k == 10:
        emit("pushf")
        stack.append(("flags", 2))
    elif k == 11:
        emit("mov si, 0x%04x" % (DATA + off(1)))
        emit(rnd.choice(["lodsb", "lodsw"]))
    elif k == 12:
        emit("mov di, 0x%04x" % (DATA + off(1)))
        emit(rnd.choice(["stosb", "stosw"]))
    elif k == 13:
        emit("mov si, 0x%04x" % (DATA + off(1)))
        emit("mov di, 0x%04x" % (DATA + off(1)))
        emit(rnd.choice(["movsb", "movsw", "cmpsb", "cmpsw"]))
    elif k == 14:
        emit("mov di, 0x%04x" % (DATA + off(1)))
        emit(rnd.choice(["scasb", "scasw"]))
    elif k == 15:
        l = lab()
        emit("mov cx, %d" % rnd.randrange(1, 4))
        out.append("%s:" % l)
        for _ in range(rnd.randrange(1, 3)):
            emit("%s %s" % (rnd.choice(["inc", "dec"]), rnd.choice(["ax", "dx", "si", "di", "bp"])))
        emit("%s %s" % (rnd.choice(["loop", "loop", "loope", "loopne"]), l))
    elif k == 16:
        l = lab()
        emit("jcxz %s" % l)
        emit("mov %s, 0x%04x" % (rnd.choice(["ax", "dx", "si"]), imm()))
        out.append("%s:" % l)
    elif k == 17:
        emit("%s %s" % (rnd.choice(["mul", "imul"]), r))
    elif k == 18:
        emit("xor dx, dx")
        emit("mov cx, 0x%04x" % (rnd.randrange(0x10000) | 1))
        emit("div cx")
    elif k == 19:
        emit("xlat")
    elif k == 20:
        emit("int 0x21")
    elif k == 21:
        emit("call [bx + %d]" % (TBL + 2 * rnd.randrange(NFUN)))
    elif k == 22:
        emit("call far [bx + %d]" % (TBL + 8 + 4 * rnd.randrange(NFAR)))
    elif k == 23:
        emit("push cs")
        emit("call fnf%d" % rnd.randrange(NFAR))
    elif k == 24:
        emit("enter %d, 0" % rnd.choice([0, 2, 4, 8]))
        emit(rnd.choice(["mov ax, [bx + %d]" % off(), "inc dx", "mov si, di", "xchg ax, cx", "cbw"]))   # BP must stay
        emit("leave")
    elif k == 25:
        emit("pusha")
        emit("mov %s, 0x%04x" % (r, imm()))
        emit("popa")
    elif k == 26:
        o = rnd.choice(["inc", "dec", "not", "neg", "shl", "shr"])
        emit("%s word [bx + %d]%s" % (o, off(), ", 1" if o in ("shl", "shr") else ""))
    elif k == 27:
        emit("push word [bx + %d]" % off())
        stack.append(("any", 2))
    elif k == 28:
        emit(rnd.choice(["aam", "aad", "daa", "das", "aaa", "aas"]))
    else:
        emit("pushf")
        emit("cli")
        emit("popf")


# ---- a store or a push, then at once a microcode instruction that reads the same memory
def w_op(k, r, s):
    o = off()
    if k == 30:
        emit("mov [bx + %d], %s" % (o, r))
        emit("push word [bx + %d]" % o)
        stack.append(("any", 2))
    elif k == 31:
        emit("mov [bx + %d], %s" % (o, r))
        emit("%s word [bx + %d]" % (rnd.choice(["mul", "imul"]), o))
    elif k == 32:
        emit("push %s" % r)
        emit("pop %s" % rnd.choice(["fs", "gs"]))
    elif k == 33:
        emit("push %s" % r)
        emit("pop word [bx + %d]" % o)
    elif k == 34:
        emit("mov word [bx + %d], 0x%04x" % (o, imm()))
        emit("xchg %s, [bx + %d]" % (s, o))
    else:
        emit("mov [bx + %d], %s" % (o, rnd.choice(R8)))
        emit("mov si, 0x%04x" % (DATA + o))
        emit("lodsb")


def one():
    pm = {0: 0.45, 1: 0.65, 2: 0.35, 3: 0.4}[mode]
    x = rnd.random()
    if x < pm:
        m_op()
    elif x < pm + 0.12:
        push_reg()
    elif x < pm + 0.26:
        pop_any()
    elif x < pm + 0.30:
        emit("call fn%d" % rnd.randrange(NFUN))
    elif x < pm + 0.33:
        l = lab()
        emit("%s %s" % (rnd.choice(["jz", "jnz", "jc", "jnc", "js", "jmp short"]), l))
        h_op()
        out.append("%s:" % l)
    else:
        h_op()


for _ in range(nops):
    if len(stack) > 12:
        pop_any()
    else:
        one()
while stack:
    pop_any()
body, out = out, []

# functions: a few operations that keep the stack balanced
for f in range(NFUN + NFAR):
    out.append("%s%d:" % (("fn", f) if f < NFUN else ("fnf", f - NFUN)))
    for _ in range(rnd.randrange(1, 4)):
        if rnd.random() < 0.5:
            h_op()
        else:
            emit(rnd.choice(["cbw", "cwd", "lahf", "xchg ax, dx", "mov dx, es", "clc", "stc"]))
    emit("ret" if f < NFUN else "retf")
funs, out = out, []

print("; mixrand.py seed %d, %d operations, mode %d" % (seed, nops, mode))
print("BITS 16")
print("org 0")
print("    jmp near start")
print("times 0x100 - ($ - $$) db 0")
print("start:")
for s in ["cli", "cld", "xor eax, eax", "xor ebx, ebx", "xor ecx, ecx", "xor edx, edx", "xor esi, esi",
          "xor edi, edi", "xor ebp, ebp", "mov bx, cs", "mov ds, bx", "mov es, bx", "mov ss, bx",
          "mov esp, 0x1FF0", "xor bx, bx", "mov fs, bx", "mov gs, bx",
          "mov word [fs:0x20*4], irq20", "mov [fs:0x20*4 + 2], cs",
          "mov word [fs:0x21*4], irq20", "mov [fs:0x21*4 + 2], cs",
          "mov bx, 0x%04x" % DATA] + \
         ["mov word [bx + %d], fn%d" % (TBL + 2 * f, f) for f in range(NFUN)] + \
         [x for f in range(NFAR) for x in ("mov word [bx + %d], fnf%d" % (TBL + 8 + 4 * f, f),
                                             "mov [bx + %d], cs" % (TBL + 10 + 4 * f))] + \
         [x for f in range(2) for x in ("mov word [bx + %d], 0x%04x" % (TBL + 0x10 + 4 * f, 0x1234 + 0x1111 * f),
                                        "mov [bx + %d], cs" % (TBL + 0x12 + 4 * f))] + \
         ["mov [bx + %d], cs" % (TBL + 0x1E),
          "mov ax, 0x1111", "mov cx, 0x2222", "mov dx, 0x3333", "mov si, 0x4444", "mov di, 0x5555",
          "mov bp, 0x6666", "%ifdef IRQ", "sti", "%endif"]:
    print("    " + s if not s.startswith("%") else s)
print("\n".join(body))
print("    cli")
print("    cld")
print("    mov bx, 0x%04x" % DATA)
for i, r in enumerate(["eax", "ecx", "edx", "esi", "edi", "ebp", "esp"]):
    print("    mov [bx + %d], %s" % (0xC0 + 4 * i, r))
print("    mov [bx + %d], fs" % (0xC0 + 28))
print("    mov [bx + %d], gs" % (0xC0 + 30))
print("    pushf")
print("    pop word [bx + %d]" % (0xC0 + 32))
print("    mov si, bx")
print("    mov cx, %d" % ((0xC0 + 34) // 2))
print("    mov dx, 0xE4")
print("outl:")
print("    lodsw")
print("    out dx, ax")
print("    loop outl")
print("    mov al, 0x01")
print("    out 0xE0, al")
print("    hlt")
print("irq20:")
print("    iret")
print("\n".join(funs))
print("%if ($ - $$) > 0x1800")
print('%error "the program reaches its stack"')
print("%endif")
print("times 0x%04x - ($ - $$) db 0" % DATA)
print("%assign i 0")
print("%rep 0x100")
print("    db (i * 37 + 11) & 0xFF")
print("%assign i i + 1")
print("%endrep")
print("times 0x40 db 0")
