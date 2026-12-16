#!/usr/bin/env python3
"""jcrand.py SEED NBLOCKS MODE [LOOPS] > OUT.asm: a random program of branches (bench tb_protected_mode, real mode start at 1000:0000 as memrand.py's
programs): blocks of a few instructions of any length, each ended by a conditional jump (near, short, with prefixes), a JMP, a CALL, an indirect jump or a
short counted loop, at any alignment. The path taken shows in the hash (each block mixes its number and the registers into EBP). Words to port E4: the hash
after every loop, the registers, the faults' log; they must not depend on the memory's timing, on the decoder's speed nor on the interrupts (IRQ defined).
MODE 0 any mix; 1 branches dense (no filler or one); 2 LOCK before some of the branches (#UD: the saved EIP logged, the branch skipped); 3 the body in a 16-bit
code segment; 4 with paging, the body's own pages made absent now and then (page faults of the fetch: the address logged, the page mended)."""
import random, sys
seed, nblk, mode = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
loops = int(sys.argv[4]) if len(sys.argv) > 4 else 3
rnd = random.Random(seed * 32452843 + mode)
CC = ["o", "no", "c", "nc", "z", "nz", "be", "a", "s", "ns", "pe", "po", "l", "ge", "le", "g"]
R = ["eax", "ecx", "edx", "esi", "edi"]; R16 = ["ax", "cx", "dx", "si", "di"]; R8 = ["al", "ah", "cl", "ch", "dl", "dh"]
B16 = mode == 3
A = "dword " if B16 else ""                                   # 32-bit addresses in the 16-bit body
PD, PT0 = 0x30000, 0x31000; DATA = 0x2A000
out = []; udn = [0]; sites = [0]
def emit(s): out.append("    " + s)
def r(): return rnd.choice(R)
def mem(n=4): return "[%s0x%x]" % (A, DATA + (rnd.randrange(0, 0x100) & ~(n - 1) if rnd.random() < 0.8 else rnd.randrange(0, 0x100)))
def imm(): return rnd.choice([rnd.randrange(0, 128), rnd.randrange(1 << 32), rnd.randrange(1 << 16)])
def filler():
    k = rnd.randrange(22)
    if k == 0: emit("nop")
    elif k == 1: emit("%s %s" % (rnd.choice(["inc", "dec", "not", "neg"]), r()))
    elif k == 2: emit("mov %s, 0x%x" % (r(), imm()))
    elif k in (3, 4, 5): emit("%s %s, 0x%x" % (rnd.choice(["add", "sub", "xor", "and", "or", "adc", "sbb", "cmp"]), r(), imm()))
    elif k in (6, 7, 8): emit("%s %s, %s" % (rnd.choice(["add", "sub", "xor", "mov", "cmp", "test", "adc"]), r(), r()))
    elif k == 9: emit("mov %s, %s" % (r(), mem()))
    elif k == 10: emit("mov %s, %s" % (mem(), r()))
    elif k == 11: emit("%s %s, %s" % (rnd.choice(["add", "xor", "cmp"]), r(), mem()))
    elif k == 12: emit("%s dword %s, 0x%x" % (rnd.choice(["add", "xor", "cmp", "mov"]), mem(), imm()))
    elif k == 13: emit("movzx %s, %s" % (r(), rnd.choice(R8)))
    elif k == 14: emit("movsx %s, word %s" % (r(), mem(2)))
    elif k == 15: emit("imul %s, %s" % (r(), r()))
    elif k == 16: emit("%s %s, %d" % (rnd.choice(["shl", "shr", "sar", "rol"]), r(), rnd.randrange(1, 20)))
    elif k == 17: emit("%s %s, 0x%x" % (rnd.choice(["add", "xor", "mov"]), rnd.choice(R16), rnd.randrange(1 << 16)))
    elif k == 18: emit("set%s %s" % (rnd.choice(CC), rnd.choice(R8)))
    elif k == 19: emit("push %s" % r()); emit(rnd.choice(["nop", "cdq", "xor eax, ecx"])); emit("pop %s" % r())
    elif k == 20: emit("lea %s, [%s + %s*4 + 0x%x]" % (r(), r(), r(), rnd.randrange(1 << 31)))
    else: emit("bswap %s" % r())
def flags():                                                  # what sets the flags just before a Jcc (or nothing: older ones)
    k = rnd.randrange(8)
    if k == 0: emit("cmp %s, %s" % (r(), r()))
    elif k == 1: emit("test %s, 0x%x" % (r(), 1 << rnd.randrange(32)))
    elif k == 2: emit("bt %s, %d" % (r(), rnd.randrange(32)))
    elif k == 3: emit("cmp dword %s, 0x%x" % (mem(), imm()))
    elif k == 4: emit("add %s, 0x%x" % (r(), imm()))
    elif k == 5: emit("test %s, %s" % (r(), r()))
    elif k == 6: emit("cmp %s, 0x%x" % (rnd.choice(R8), rnd.randrange(256)))
PRE = [0x2E, 0x3E, 0x26, 0x36, 0x64, 0x65, 0xF2, 0xF3, 0x67]
def jcc(t, c=None, pre=None):
    c = rnd.choice(CC) if c is None else c; n = CC.index(c); k = rnd.random()
    if pre is None and k < 0.62: emit("j%s near %s" % (c, t))
    elif pre is None and k < 0.8: emit("j%s %s" % (c, t))                  # short when it reaches
    else:
        p = [rnd.choice(PRE) for _ in range(rnd.choice([1, 1, 1, 2, 3, 6]))]; w = rnd.random() < 0.35
        if pre is not None: p = p[:rnd.randrange(3)] + [pre]; rnd.shuffle(p)
        if w: p.append(0x66); rnd.shuffle(p)
        emit("db %s" % ", ".join("0x%02X" % x for x in p + [0x0F, 0x80 + n])); sz = 2 if w != B16 else 4
        emit("%s %s - ($ + %d)" % ("dw" if sz == 2 else "dd", t, sz))
def mark(i):                                                  # the block's number and a register or two into the hash (flags changed)
    k = rnd.randrange(4)
    if k == 0: emit("xor ebp, 0x%x" % (i * 0x01000193 & 0xFFFFFFFF))
    elif k == 1: emit("add ebp, %s" % r()); emit("rol ebp, %d" % rnd.choice([1, 3, 5]))
    elif k == 2: emit("rol ebp, 3"); emit("xor ebp, %d" % (i & 127))
    else: emit("lea ebp, [ebp + ebp*4 + %d]" % i)
def locked(f):                                                # a LOCK before the branch made by f
    udn[0] += 1; n = udn[0]; emit("mov dword [%s0x10000 + udnext], U%d" % (A, n)); f(); out.append("U%d:" % n)
W = lambda i: "B%d" % min(nblk, i + rnd.choice([1, 1, 2, 2, 3, 4, 7]))
for i in range(nblk):
    out.append("B%d:" % i)
    if rnd.random() < (0.5 if mode == 1 else 0.85): mark(i)
    if mode == 4 and rnd.random() < 0.25:                     # one of the body's pages away (the handler brings it back)
        emit("mov eax, body_s"); emit("add eax, 0x%x" % (rnd.randrange(0, 8) << 12)); emit("cmp eax, body_e"); emit("jae short N%d" % i)
        emit("call near away"); out.append("N%d:" % i)
    for _ in range(rnd.choice([0, 0, 1]) if mode == 1 else rnd.choice([0, 1, 1, 2, 3, 4, 6])): filler()
    k = rnd.random()
    if mode == 2 and k < 0.3:
        def f(t=W(i), k=rnd.randrange(4)):
            if k == 0: emit("db 0xF0"); emit("jmp near %s" % t)
            elif k == 1: emit("db 0xF0"); emit("call fn%d" % rnd.randrange(3))
            else: jcc(t, pre=0xF0)
        locked(f)
    elif k < 0.68:
        if rnd.random() < 0.75: flags()
        jcc(W(i))
        if rnd.random() < 0.35: jcc(W(i))                     # two in a row
    elif k < 0.76: emit("jmp %s%s" % (rnd.choice(["near ", ""]), W(i)))
    elif k < 0.84: emit("call fn%d" % rnd.randrange(3))
    elif k < 0.92:                                            # a counted loop: backward, taken n - 1 times
        out.append("    mov ebx, %d\nL%d:" % (rnd.randrange(2, 6), i)); [filler() for _ in range(rnd.randrange(0, 4))]
        if rnd.random() < 0.4: flags(); t = "L%da" % i; jcc(t); filler(); out.append(t + ":")
        emit("dec ebx"); jcc("L%d" % i, "nz")
    elif not B16:                                             # an indirect jump to one of the next blocks
        t = [W(i) for _ in range(4)]; emit("mov eax, %s" % r()); emit("and eax, 3"); emit("jmp [0x10000 + T%d + eax*4]" % i)
        out.append("align 4\nT%d dd %s" % (i, ", ".join(t)))
body = out
print("; jcrand.py seed %d, %d blocks, mode %d, %d loops" % (seed, nblk, mode, loops))
print("""BITS 16
org 0
    jmp near start
align 8
gdt dq 0
 dw 0xFFFF, 0, 0x9B01, 0x00CF
 dw 0xFFFF, 0, 0x9300, 0x00CF
 dw 0xFFFF, 0, 0x9B01, 0x0000
gdtr dw 31
 dd 0x10000 + gdt
idtr dw 33 * 8 - 1
 dd 0x10000 + idt
align 8
idt:""")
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
    mov eax, 0x%x
    mov ecx, 96
I1:
    imul eax, eax, 0x0019660D
    add eax, 0x3C6EF35F
    mov [edi], eax
    add edi, 4
    dec ecx
    jnz short I1""" % (DATA, rnd.randrange(1 << 32)))
if mode == 4:
    print("    mov edi, 0x%x\n    xor eax, eax\n    mov ecx, 1024\n    rep stosd\n    mov edi, 0x%x\n    mov eax, 0x67\n    mov ecx, 1024\nI0:\n    stosd\n    add eax, 0x1000\n    dec ecx\n    jnz short I0" % (PD, PT0))
    print("    mov dword [0x%x], 0x%x\n    mov eax, 0x%x\n    mov cr3, eax\n    mov eax, cr0\n    or eax, 0x80000000\n    mov cr0, eax\n    jmp short P1\nP1:" % (PD, PT0 + 0x67, PD))
for s in ["mov eax, 0x11223344", "mov ecx, 0x55667788", "mov edx, 0x99AABBCC", "xor ebp, ebp", "mov esi, 0x13579BDF", "mov edi, 0x02468ACE", "mov ebx, 1"]: print("    " + s)
print("%ifdef IRQ\n    sti\n%endif\nagain:")
if B16: print("    jmp 0x18:c16\nBITS 16\nc16:")
else: print("    jmp near body_s\nalign 4096")                # (the body's pages hold nothing else)
print("body_s:")
print("\n".join(body))
print("B%d:" % nblk)
if B16: print("    jmp dword 0x08:c32\nBITS 32\nc32:")
else: print("    jmp near c32\nalign 4096\nbody_e:\nc32:")
if B16: print("body_e:")
print("""    push eax
    mov eax, ebp
    out 0xE4, eax
    pop eax
    dec dword [0x10000 + loopn]
    jnz near again
    cli
    push edi
    push esi
    push edx
    push ecx
    push eax
    mov ecx, 5
E1:
    pop eax
    out 0xE4, eax
    dec ecx
    jnz short E1
    mov eax, [0x10000 + trh]
    out 0xE4, eax
    mov eax, [0x10000 + nud]
    out 0xE4, eax
    mov al, 0x01
    out 0xE0, al
    hlt""")
print("align 4\nloopn dd %d\ntrh dd 0\nnud dd 0\nnpf dd 0\nudnext dd 0" % loops)
print("""%macro LOG 1
    push ebx
    mov ebx, [0x10000 + trh]
    rol ebx, 5
    xor ebx, %1
    add ebx, 0x9E3779B9
    mov [0x10000 + trh], ebx
    pop ebx
%endmacro
; away: the page of the code offset EAX is absent from now on (its linear address is 10000h higher); EAX lost
away:
    add eax, 0x10000
    shr eax, 12""")
print("    and dword [0x%x + eax*4], ~1\n    shl eax, 12\n    invlpg [eax]\n    ret" % PT0)
for f in range(3):
    if B16: print("BITS 16")
    print("align 4\nfn%d:" % f)
    for _ in range(rnd.randrange(1, 4)): print("    " + rnd.choice(["add eax, 0x%x" % rnd.randrange(1 << 31), "xor ecx, eax", "rol edx, 3", "inc ebp", "lea eax, [eax + ecx*2 + 7]"]))
    print("    ret")
    if B16: print("BITS 32")
print("""vec6:                                   ; #UD of a LOCKed branch: its EIP, then behind it
    push eax
    inc dword [0x10000 + nud]
    mov eax, [esp + 4]
    LOG eax
    mov eax, [0x10000 + udnext]
    mov [esp + 4], eax
    pop eax
    iretd
vec14:                                  ; the body's page: its address and the EIP, then mended
    push eax
    inc dword [0x10000 + nud]
    inc dword [0x10000 + npf]
    cmp dword [0x10000 + npf], 4000
    ja near vec0
    mov eax, [esp + 8]
    LOG eax                             ; (the saved EIP; the fetch's own address depends on nothing else)
    mov eax, cr2
    LOG eax
    shr eax, 12""")
print("    or dword [0x%x + eax*4], 1\n    mov eax, cr2\n    invlpg [eax]\n    pop eax\n    add esp, 4\n    iretd\nvec32:\n    iretd" % PT0)
for v in range(17):
    if v not in (6, 14): print("vec%d:\n    mov eax, 0xFA%06x\n    jmp near vecx" % (v, v))
print("vecx:\n    out 0xE4, eax\n    mov eax, [esp]\n    out 0xE4, eax\n    mov eax, [esp + 4]\n    out 0xE4, eax\n    mov eax, cr2\n    out 0xE4, eax\n    mov al, 0xFF\n    out 0xE0, al\n    hlt")
print("%if ($ - $$) > 0xFF00\n%error \"too long\"\n%endif")
