#!/usr/bin/env python3
"""stkrand.py SEED NOPS SPMODE OUT.asm: a random 16-bit real-mode program made of stack
traffic (PUSH, POP, CALL, RET, RET n, frames, PUSHA/POPA, PUSHF/POPF), register and memory
moves and short jumps. At the end it sends its registers, its data area and the live part
of its stack to port E4, word by word, then writes 01 to port E0.

The program never reads stack memory it has not written since the stack pointer last moved
below it, so its result does not depend on when an interrupt (vector 20h, handler = IRET)
is taken: two builds of the CPU must send exactly the same words.

SPMODE: 0 = stack in the middle of the segment (1FF0h), 1 = at the top (FFFEh: the first
pushes and pops are within 16 bytes of the limit), 2 = near the bottom (0030h: pushes wrap
below 0000h), 3 = as 0 with 32-bit pushes and pops preferred."""
import random
import sys

seed, nops, spmode = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
rnd = random.Random(seed * 7919 + spmode)
DATA = 0x3000
REGS = ["ax", "cx", "dx", "si", "di", "bp"]
SP0 = {0: 0x1FF0, 1: 0xFFFE, 2: 0x0030, 3: 0x1FF0}[spmode]
out = []
stack = []          # model: (size, kind) of every live item, top last
nfun = 6
label_n = [0]


def emit(s):
    out.append("    " + s)


def lab():
    label_n[0] += 1
    return "L%d" % label_n[0]


def r16():
    return rnd.choice(REGS)


def off():
    return rnd.randrange(0, 60, 2)


def simple_op(regs=REGS):
    k = rnd.randrange(9)
    r = rnd.choice(regs)
    if k == 0:
        emit("mov %s, 0x%04x" % (r, rnd.randrange(65536)))
    elif k == 1:
        emit("add %s, 0x%04x" % (r, rnd.randrange(65536)))
    elif k == 2:
        emit("xor %s, %s" % (r, rnd.choice(regs)))
    elif k == 3:
        emit("inc %s" % r)
    elif k == 4:
        emit("add %s, [bx + %d]" % (r, off()))
    elif k == 5:
        emit("mov [bx + %d], %s" % (off(), r))
    elif k == 6:
        emit("mov %s, [bx + %d]" % (r, off()))
    elif k == 7:
        emit("mov ax, [0x%04x]" % (DATA + off()))
    else:
        emit("mov [0x%04x], ax" % (DATA + off()))


def push_op():
    k = rnd.randrange(10 if spmode != 3 else 14)
    if spmode == 2 and k >= 7:
        k = 0           # near the bottom the stack wraps: words only (a dword or PUSHA would
                        # cross the end of the segment and fault)
    if k < 3:
        emit("push %s" % r16()); stack.append((2, "data"))
    elif k == 3:
        emit("push 0x%04x" % rnd.randrange(65536)); stack.append((2, "data"))
    elif k == 4:
        emit("push word [bx + %d]" % off()); stack.append((2, "data"))
    elif k == 5:
        emit("push %s" % rnd.choice(["ds", "es"])); stack.append((2, "seg"))
    elif k == 6:
        emit("pushf"); stack.append((2, "flags"))
    elif k == 7:
        emit("pusha")
        for _ in range(8):
            stack.append((2, "data"))
    else:
        emit("push e%s" % r16()); stack.append((4, "data"))


def pop_op():
    if not stack:
        return push_op()
    size, kind = stack.pop()
    if size == 4:
        if rnd.randrange(3):
            emit("pop e%s" % r16())
        else:
            emit("pop %s" % r16()); emit("pop %s" % r16())
        return
    if kind == "seg":
        emit("pop %s" % rnd.choice(["ds", "es"]))
    elif kind == "flags":
        emit("popf")
    else:
        k = rnd.randrange(8)
        if k < 5:
            emit("pop %s" % r16())
        elif k == 5:
            emit("pop word [bx + %d]" % off())
        elif k == 6:
            emit("add sp, 2")
        else:
            # eight plain words on top: POPA (then the data pointer again)
            if len(stack) >= 7 and all(s == (2, "data") for s in stack[-7:]):
                del stack[-7:]
                emit("popa"); emit("mov bx, 0x%04x" % DATA)
            else:
                emit("pop %s" % r16())


def call_op():
    f = rnd.randrange(nfun)
    k = rnd.randrange(5)
    nargs = FUN_ARGS[f]
    for _ in range(nargs):
        emit("push %s" % r16())
    if k == 0:
        emit("mov si, f%d" % f); emit("call si")
    elif k == 1:
        emit("call [fptr + %d]" % (2 * f))
    else:
        emit("call f%d" % f)


def frame_op():
    emit("push bp"); emit("mov bp, sp")
    n = rnd.randrange(1, 4)
    for _ in range(n):
        emit("push %s" % rnd.choice(["ax", "cx", "dx", "si", "di"]))
    for _ in range(rnd.randrange(1, 4)):
        emit("mov %s, [bp - %d]" % (rnd.choice(["ax", "cx", "dx", "si", "di"]), 2 * rnd.randrange(1, n + 1)))
    if rnd.randrange(2):
        emit("mov sp, bp"); emit("pop bp")
    else:
        emit("leave")


def enter_op():
    if spmode == 2:
        return simple_op()
    emit("enter %d, 0" % (2 * rnd.randrange(0, 4)))
    simple_op(["ax", "cx", "dx", "si", "di"])
    emit("leave")


def jump_op():
    l = lab()
    k = rnd.randrange(4)
    if k == 0:
        emit("jmp short %s" % l)
        emit("mov ax, 0xdead")
    elif k == 1:
        emit("cmp %s, 0x%04x" % (r16(), rnd.randrange(65536)))
        emit("jb %s" % l)
        simple_op()
    elif k == 2:
        emit("test %s, 1" % rnd.choice(["ax", "cx", "dx"]))
        emit("jnz near %s" % l)
        emit("push ax"); emit("pop dx")
    else:
        emit("push cx"); emit("mov cx, %d" % rnd.randrange(1, 5))
        out.append("%s_l:" % l)
        emit("push ax"); emit("pop dx"); emit("inc ax")
        emit("loop %s_l" % l)
        emit("pop cx")
    out.append("%s:" % l)


# functions: f0..f5; a function may call a higher one
FUN_ARGS = [rnd.choice([0, 0, 1, 2]) for _ in range(nfun)]
body = []
for _ in range(nops):
    k = rnd.randrange(100)
    if k < 22:
        push_op()
    elif k < 46:
        pop_op()
    elif k < 60:
        call_op()
    elif k < 68:
        frame_op()
    elif k < 71:
        enter_op()
    elif k < 79:
        jump_op()
    else:
        simple_op()
    if len(stack) > 40:
        for _ in range(8):
            pop_op()
while stack:
    pop_op()
body, out = out, []

funs = []
for f in range(nfun):
    out.append("f%d:" % f)
    saved = stack
    stack = []
    for _ in range(rnd.randrange(1, 7)):
        k = rnd.randrange(10)
        if k < 3:
            push_op()
        elif k < 6:
            pop_op()
        elif k == 6 and f + 1 < nfun:
            g = rnd.randrange(f + 1, nfun)
            for _ in range(FUN_ARGS[g]):
                emit("push %s" % rnd.choice(["ax", "cx", "dx"]))
            emit("call f%d" % g)
        elif k == 7 and FUN_ARGS[f] and not stack:
            emit("mov bp, sp")          # read an argument, above the return address
            emit("mov dx, [bp + %d]" % (2 + 2 * rnd.randrange(FUN_ARGS[f])))
        else:
            simple_op(["ax", "cx", "dx", "si", "di"])
    while stack:
        pop_op()
    stack = saved
    emit("ret %d" % (2 * FUN_ARGS[f]) if FUN_ARGS[f] else "ret")
funs, out = out, []

print("; stkrand.py seed %d, %d operations, stack mode %d" % (seed, nops, spmode))
print("BITS 16")
print("org 0")
print("    jmp near start")
print("times 0x100 - ($ - $$) db 0")
print("start:")
for s in ["cli", "cld", "xor eax, eax", "xor ebx, ebx", "xor ecx, ecx", "xor edx, edx", "xor esi, esi",
          "xor edi, edi", "xor ebp, ebp", "mov bx, cs", "mov ds, bx", "mov es, bx", "mov ss, bx",
          "mov esp, 0x%04x" % SP0, "xor bx, bx", "mov fs, bx", "mov word [fs:0x20*4], irq20",
          "mov [fs:0x20*4 + 2], cs", "mov bx, 0x%04x" % DATA,
          "mov ax, 0x1111", "mov cx, 0x2222", "mov dx, 0x3333", "mov si, 0x4444", "mov di, 0x5555",
          "mov bp, 0x6666", "%ifdef IRQ", "sti", "%endif"]:
    print("    " + s if not s.startswith("%") else s)
print("\n".join(body))
print("    cli")
# dump: registers, flags, the data area, then the live stack (none: the model stack is empty)
for i, r in enumerate(["eax", "ecx", "edx", "esi", "edi", "ebp", "esp"]):
    print("    mov [0x%04x], %s" % (DATA + 0x80 + 4 * i, r))
print("    pushf")
print("    pop word [0x%04x]" % (DATA + 0x80 + 28))
print("    mov si, 0x%04x" % DATA)
print("    mov cx, %d" % ((0x80 + 32) // 2))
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
print("align 2")
print("fptr: dw " + ", ".join("f%d" % f for f in range(nfun)))
print("times 0x%04x - ($ - $$) db 0" % DATA)
rd = random.Random(seed)
print("    dw " + ", ".join("0x%04x" % rd.randrange(65536) for _ in range(64)))
print("times 0x%04x - ($ - $$) db 0" % (DATA + 0x100))
