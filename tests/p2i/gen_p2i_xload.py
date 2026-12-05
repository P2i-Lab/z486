#!/usr/bin/env python3
"""gen_p2i_xload.py OUT_DIR: writes p2i_xload.asm / .json, the check of the direct crossing load (xload: a direct
load whose operand crosses a dword boundary inside its page, a dword at offsets 1 to 3 or a word at offset 3, reads
its two dwords through the L1's probe port and merges them, instead of paging's split access).

Places (offsets of the operand in a page of BUF): inside a 16-byte line (101h, 102h, 103h, 1F5h), across a line
(10Dh, 10Eh, 10Fh, 1FFh), across a page (FFDh, FFEh, FFFh: paging's path), and controls that do not cross (100h,
104h, 106h). Cache states before the instruction under test: "c" after WBINVD (both lines miss), "a" WBINVD then the
first line read, "b" WBINVD then the second line read, "h" both read (for a place inside a line, a and b read the
same line). Each check sets its registers, then runs the form once; its results are checked in the program:
  V (value) forms: MOV r32 / MOV r16 (the register's upper half kept) / MOVZX / MOVSX, displacement and scaled
    index addresses, a consumer of the register right after (ADD, an address: a pointer chase, a younger load at
    once, two younger loads, the same crossing load twice, the next offset at once), FS with base 3 (the linear
    address crosses, the offset is aligned), POP r32 / POP r16 with a misaligned ESP (CLI around), INVLPG of the
    operand's page first (a TLB miss); the expected values come from this generator (BUF's bytes are its own).
  D (differential) forms: ADD ADC SUB SBB AND OR XOR CMP r32,[m], ADD SUB CMP r16,[m], CMP [m],r32 / r16, TEST
    [m],r32 / r16, CMP [m],imm32 / imm16 / imm8 sign-extended, TEST [m],imm32, and readers of the flags and of
    the register right after (SBB ECX,ECX; ADC EDX,EAX; SETB CL): the same form is run again on an aligned copy
    of the operand (ALN) from the same registers and flags, and EAX, ECX, EDX and the flags (masked 8D5h) must
    be equal.
  S (store, then load) forms, in SCR (Python keeps its bytes): eight aligned dwords written and their lines read,
    then a store (a byte in the first or the second dword, a word or a dword that crosses, the second dword, an
    ADD to a byte), 0, 1 or 2 instructions, then a crossing MOV / MOVZX at offsets 1, 2, 3, 13, 14, 15.
  L (limit) forms: GS = a byte-granular data segment with limit 5F802h (inside a page): a dword at 5F7FFh and
    5F7FEh (crossing, inside the limit) and at 5F801h, a word at 5F803h (crossing, past the limit: #GP, the
    register unchanged), both lines read first.
Every check writes its result words to port E4 (the check is also the comparison of two runs word for word:
with and without +p2i_xload_off, on cores without xload, with +fuzz_irq_period: IF = 1 except around POP);
a failed self-check adds 1 to ERRS and writes EEEE0000h + the check's number. Status port E0: 01 at the end
when no check failed, FFh otherwise."""
import os, random, sys

out = sys.argv[1] if len(sys.argv) > 1 else "."
NAME = "p2i_xload"
rnd = random.Random(4860)          # fixed: the program is the same at every generation

BUF = 0x00050000                   # 3 pages, written from the image at start
PTRS = 0x00053000                  # pointer slots for the chase (one 64-byte slot per place)
SCR = 0x00058000                   # store-then-load scratch
ALN = 0x0005C000                   # the aligned copy of a differential check's operand
TGT = 0x0005C100                   # the pointer chase's target dword, and the younger loads' dwords
GSB = 0x0005F7F0                   # GS limit area: 32 bytes written at start
RES = 0x0006F000
ERRS = 0x0006F100
GPN = 0x0006F104
RESUME = 0x0006F108
SAVESP = 0x0006F10C
TGT_VAL = 0x5EC0DE01
YL1, YL2 = 0x13579BDF, 0x2468ACE0

buf = bytearray(rnd.getrandbits(8) for _ in range(0x3000))
PLACES = [0x101, 0x102, 0x103, 0x1F5, 0x10D, 0x10E, 0x10F, 0x1FF, 0xFFD, 0xFFE, 0xFFF, 0x100, 0x104, 0x106]
IN_LINE = {0x101, 0x102, 0x103, 0x1F5, 0x100, 0x104, 0x106}
STATES = ["c", "a", "b", "h"]
gs_area = bytearray(rnd.getrandbits(8) for _ in range(32))


def dw(b, o):
    return int.from_bytes(b[o:o + 4], "little")


def ww(b, o):
    return int.from_bytes(b[o:o + 2], "little")


def sx16(v):
    return v | 0xFFFF0000 if v & 0x8000 else v


lines = []
w = lines.append
nchk = [0]


def new_check():
    nchk[0] += 1
    return nchk[0]


def chk(reg, value, n):
    w("    cmp %s, 0x%08X" % (reg, value & 0xFFFFFFFF))
    w("    je .ok%d_%s" % (n, reg.replace(" ", "")))
    w("    mov dword [RES], 0xEEEE0000 + %d" % n)
    w("    call fail")
    w(".ok%d_%s:" % (n, reg.replace(" ", "")))


def state_prep(place_lin, state):
    """the cache state before the instruction: lines of the operand's first and second dword"""
    if state == "h":
        return
    w("    wbinvd")
    la = place_lin & ~0xF
    lb = ((place_lin | 3) + 1) & ~0xF      # the line of the operand's second dword
    if state == "a":
        w("    mov cl, [0x%08X]" % la)
    elif state == "b":
        w("    mov cl, [0x%08X]" % lb)


# ---------------------------------------------------------------------------------------------------------------
w("; %s.asm - generated by gen_p2i_xload.py (P2i Lab, xload): see the generator's text." % NAME)
w("BITS 32")
w("ORG 0")
w("STATUS_PORT equ 0xE0")
w("DATA_PORT   equ 0xE4")
for k, v in (("BUF", BUF), ("PTRS", PTRS), ("SCR", SCR), ("ALN", ALN), ("TGT", TGT), ("GSB", GSB), ("RES", RES),
             ("ERRS", ERRS), ("GPN", GPN), ("RESUME", RESUME), ("SAVESP", SAVESP)):
    w("%-11s equ 0x%08X" % (k, v))
w("")
w("align 8")
w("gdt:")
w("    dq 0")
w("    dq 0x00cf9b010000ffff                 ; 08h: code, base 00010000h")
w("    dq 0x00cf93000000ffff                 ; 10h: data, base 0")
w("    dq 0")
w("    dq 0x004593000000F802                 ; 20h: data, base 0, byte-granular limit 5F802h (GS)")
w("    dq 0x00cf93000003ffff                 ; 28h: data, base 3 (FS)")
w("gdt_end:")
w("gdt_desc:")
w("    dw gdt_end - gdt - 1")
w("    dd 0x00010000 + gdt")
w("align 8")
w("idt:")
for v in range(0x21):
    h = {13: "gp_handler", 0x20: "irq_handler"}.get(v, "bad_handler")
    w("    dw %s, 0x0008" % h)
    w("    db 0, 0x8e")
    w("    dw 0")
w("idt_end:")
w("idt_desc:")
w("    dw idt_end - idt - 1")
w("    dd 0x00010000 + idt")
w("bad_handler:")
w("    mov eax, 0xBAD0BAD0")
w("    mov dx, DATA_PORT")
w("    out dx, eax")
w("    mov al, 0xFF")
w("    out STATUS_PORT, al")
w("    hlt")
w("irq_handler:")
w("    iretd")
w("; #GP (the limit checks): count it, go on at RESUME")
w("gp_handler:")
w("    add esp, 4")
w("    push eax")
w("    mov eax, [RESUME]")
w("    mov [esp + 4], eax")
w("    pop eax")
w("    inc dword [GPN]")
w("    iretd")
w("; fail: a self-check failed, its word in RES")
w("fail:")
w("    push eax")
w("    push edx")
w("    inc dword [ERRS]")
w("    mov eax, [RES]")
w("    mov dx, DATA_PORT")
w("    out dx, eax")
w("    pop edx")
w("    pop eax")
w("    ret")
w("    times 0x400 - ($ - $$) db 0")
w("start:")
w("    cli")
w("    lgdt [cs:gdt_desc]")
w("    lidt [cs:idt_desc]")
w("    mov ax, 0x20")
w("    mov gs, ax")
w("    mov ax, 0x28")
w("    mov fs, ax")
w("    mov esp, 0x00070000")
w("    cld")
w("    xor eax, eax")
w("    mov edi, RES")
w("    mov ecx, 0x100 / 4")
w("    rep stosd")
w("    mov esi, 0x00010000 + bufimg")
w("    mov edi, BUF")
w("    mov ecx, 0x3000 / 4")
w("    rep movsd")
w("    mov esi, 0x00010000 + gsimg")
w("    mov edi, GSB")
w("    mov ecx, 32 / 4")
w("    rep movsd")
w("    mov dword [TGT], 0x%08X" % TGT_VAL)
w("    mov dword [TGT + 4], 0x%08X" % YL1)
w("    mov dword [TGT + 8], 0x%08X" % YL2)
w("    sti")
w("    mov dx, DATA_PORT")

# pointer slots: in the image's page 3 (PTRS), a pointer to TGT at the place's offset in its 64-byte slot
ptr_slot = {}
for i, p in enumerate(PLACES):
    if p >= 0xFF0:
        continue
    ptr_slot[p] = PTRS + i * 0x40 + (p & 0xF)
    # written by the program at start (PTRS is outside the image's 3 pages)
    w("    mov dword [0x%08X], 0x%08X" % (ptr_slot[p], TGT))

# ---------------------------------------------------------------------------------------------------------------
# V forms: (text with {m}, size 'd'/'w', kind, result register)
VFORMS = [
    ("mov eax, {m}", "d", "mov", "eax"),
    ("mov edx, {m}", "d", "mov", "edx"),
    ("mov ax, {m}", "w", "mov16", "eax"),
    ("movzx eax, word {m}", "w", "movzx", "eax"),
    ("movsx eax, word {m}", "w", "movsx", "eax"),
    ("mov eax, {m}\n    add eax, 0x01010101", "d", "add1", "eax"),
    ("mov eax, {m}\n    mov ecx, [TGT + 4]", "d", "young1", "eax"),
    ("mov eax, {m}\n    mov ecx, [TGT + 4]\n    mov ebx, [TGT + 8]", "d", "young2", "eax"),
    ("mov eax, {m}\n    mov ecx, {m}", "d", "twice", "eax"),
    ("mov eax, {m}\n    mov ecx, {m1}", "d", "next", "eax"),
]


def mem_operand(variant, lin):
    """the operand text and the ESI / EBX setup for an address variant"""
    if variant == 0:
        return "[esi]", ["    mov esi, 0x%08X" % lin]
    if variant == 1:
        return "[esi + 0x40]", ["    mov esi, 0x%08X" % (lin - 0x40)]
    return "[esi + ebx*2]", ["    mov ebx, 0x30", "    mov esi, 0x%08X" % (lin - 0x60)]


def value_of(lin, size):
    o = lin - BUF
    return dw(buf, o) if size == "d" else ww(buf, o)


for p in PLACES:
    lin = BUF + p
    for st in STATES:
        if p in IN_LINE and st in ("a", "b") and p != 0x1F5:
            continue
        for fi, (text, size, kind, reg) in enumerate(VFORMS):
            variant = (fi + PLACES.index(p) + STATES.index(st)) % 3
            n = new_check()
            m, setup = mem_operand(variant, lin)
            m1 = m[:-1] + " + 1]"                     # the next byte's operand, same registers
            w("; V %d: %s at %Xh, state %s" % (n, kind, p, st))
            w("    mov eax, 0xC3C3C3C3")
            w("    mov ecx, 0x5A5A5A5A")
            w("    mov edx, 0xC3C3C3C3")
            state_prep(lin, st)
            for s in setup:
                w(s)
            w("    " + text.format(m=m, m1=m1))
            v = value_of(lin, size)
            if kind == "mov16":
                exp = 0xC3C30000 | v
            elif kind == "movsx":
                exp = sx16(v)
            elif kind == "add1":
                exp = (v + 0x01010101) & 0xFFFFFFFF
            else:
                exp = v
            w("    push eax")
            w("    push ecx")
            w("    push edx")
            w("    mov dx, DATA_PORT")
            w("    out dx, eax")
            w("    mov eax, ecx")
            w("    out dx, eax")
            w("    pop edx")
            w("    pop ecx")
            w("    pop eax")
            chk(reg, exp, n)
            if kind in ("young1", "young2"):
                chk("ecx", YL1, n)
            if kind == "young2":
                chk("ebx", YL2, n)
            if kind == "twice":
                chk("ecx", v, n)
            if kind == "next":
                chk("ecx", value_of(lin + 1, "d"), n)
            w("    mov dx, DATA_PORT")
        # the pointer chase (in-page places)
        if p in ptr_slot:
            n = new_check()
            pl = ptr_slot[p]
            w("; V %d: pointer chase at %Xh, state %s" % (n, p, st))
            state_prep(pl, st)
            w("    mov esi, 0x%08X" % pl)
            w("    mov eax, [esi]")
            w("    mov ecx, [eax]")
            w("    out dx, eax")
            chk("eax", TGT, n)
            chk("ecx", TGT_VAL, n)
        # FS base 3: the offset aligned, the linear address crossing (lin = offset + 3)
        if p - 3 >= 0 and (p - 3) % 4 == 0:
            n = new_check()
            w("; V %d: FS base 3, offset %Xh, linear %Xh, state %s" % (n, BUF + p - 3, lin, st))
            state_prep(lin, st)
            w("    mov esi, 0x%08X" % (BUF + p - 3))
            w("    mov eax, [fs:esi]")
            w("    out dx, eax")
            chk("eax", value_of(lin, "d"), n)
        # POP r32 and POP r16 with ESP = the place
        for pop in ("pop eax", "pop ax"):
            n = new_check()
            size = "d" if pop == "pop eax" else "w"
            w("; V %d: %s with ESP %Xh, state %s" % (n, pop, lin, st))
            w("    cli")
            w("    mov [SAVESP], esp")
            w("    mov eax, 0xC3C3C3C3")
            state_prep(lin, st)
            w("    mov esp, 0x%08X" % lin)
            w("    " + pop)
            w("    mov ecx, esp")
            w("    mov esp, [SAVESP]")
            w("    sti")
            w("    out dx, eax")
            v = value_of(lin, size)
            chk("eax", v if size == "d" else (0xC3C30000 | v), n)
            chk("ecx", lin + (4 if size == "d" else 2), n)
        # INVLPG first: the first dword's translation is not in the TLB
        n = new_check()
        w("; V %d: invlpg then mov at %Xh, state %s" % (n, p, st))
        state_prep(lin, st)
        w("    mov esi, 0x%08X" % lin)
        w("    invlpg [esi]")
        w("    mov eax, [esi]")
        w("    out dx, eax")
        chk("eax", value_of(lin, "d"), n)

# ---------------------------------------------------------------------------------------------------------------
# D forms: (text with {m}, operand size, uses an immediate)
DFORMS = [
    ("add eax, {m}", "d"), ("adc eax, {m}", "d"), ("sub eax, {m}", "d"), ("sbb eax, {m}", "d"),
    ("and eax, {m}", "d"), ("or eax, {m}", "d"), ("xor eax, {m}", "d"), ("cmp eax, {m}", "d"),
    ("add ax, {m}", "w"), ("sub ax, {m}", "w"), ("cmp ax, {m}", "w"),
    ("cmp {m}, eax", "d"), ("cmp {m}, ax", "w"), ("test {m}, eax", "d"), ("test {m}, ax", "w"),
    ("cmp dword {m}, strict dword {i32}", "d"), ("cmp word {m}, strict word {i16}", "w"),
    ("cmp dword {m}, byte {i8}", "d"), ("test dword {m}, strict dword {i32}", "d"),
    ("add eax, {m}\n    adc edx, eax", "d"), ("cmp eax, {m}\n    sbb ecx, ecx", "d"),
    ("cmp eax, {m}\n    setb cl", "d"), ("sub eax, {m}\n    mov ecx, eax", "d"),
]
for p in PLACES:
    lin = BUF + p
    for st in ("c", "h") + (("a", "b") if p not in IN_LINE else ()):
        for fi, (text, size) in enumerate(DFORMS):
            n = new_check()
            v = value_of(lin, size)
            sel = (n * 7) % 5
            a0 = [0, v, (v + 1) & 0xFFFFFFFF, 0x80000000, 0xFFFFFFFF][sel]
            if size == "w":
                a0 = (0x7E7E0000 | (a0 & 0xFFFF))
            f0 = 0x202 | (1 if n & 1 else 0) | (0x800 if n & 2 else 0) | (0x40 if n & 4 else 0)
            i32 = [v, (v + 1) & 0xFFFFFFFF, (v - 1) & 0xFFFFFFFF][n % 3]
            i16 = [v & 0xFFFF, (v + 1) & 0xFFFF, 0x8000][n % 3]
            i8 = [0x7F, -0x80, -1][n % 3]
            body = text.format(m="[esi]", i32="0x%08X" % i32, i16="0x%04X" % i16, i8="%d" % i8)
            w("; D %d: %s at %Xh, state %s" % (n, text.split("\n")[0].format(m="[m]", i32="i", i16="i", i8="i"), p, st))
            for run in (0, 1):
                if run == 0:
                    state_prep(lin, st)
                    w("    mov esi, 0x%08X" % lin)
                else:
                    w("    mov %s [ALN], 0x%X" % ("dword" if size == "d" else "word", v))
                    w("    mov esi, ALN")
                w("    mov eax, 0x%08X" % a0)
                w("    mov ecx, 0x3C3C3C3C")
                w("    mov edx, 0x11111111")
                w("    push dword 0x%X" % f0)
                w("    popfd")
                w("    " + body)
                w("    pushfd")
                w("    pop ebx")
                w("    and ebx, 0x8D5")
                if run == 0:
                    w("    mov [RES + 4], eax")
                    w("    mov [RES + 8], ecx")
                    w("    mov [RES + 12], edx")
                    w("    mov [RES + 16], ebx")
                    w("    mov dx, DATA_PORT")
                    w("    out dx, eax")
                    w("    mov eax, ebx")
                    w("    out dx, eax")
                else:
                    w("    cmp eax, [RES + 4]")
                    w("    jne .bad%d" % n)
                    w("    cmp ecx, [RES + 8]")
                    w("    jne .bad%d" % n)
                    w("    cmp edx, [RES + 12]")
                    w("    jne .bad%d" % n)
                    w("    cmp ebx, [RES + 16]")
                    w("    je .ok%d" % n)
                    w(".bad%d:" % n)
                    w("    mov dword [RES], 0xEEEE0000 + %d" % n)
                    w("    call fail")
                    w(".ok%d:" % n)
            w("    mov dx, DATA_PORT")

# ---------------------------------------------------------------------------------------------------------------
# S forms: stores then a crossing load in SCR
scr = bytearray(rnd.getrandbits(8) for _ in range(32))
STORES = [   # (text with {a}, address offset from the load's dword, bytes written, (value, size))
    ("mov byte [{a}], 0x%02X", 0, 1), ("mov byte [{a}], 0x%02X", 4, 1), ("mov byte [{a}], 0x%02X", 5, 1),
    ("mov word [{a}], 0x%04X", 3, 2), ("mov dword [{a}], 0x%08X", 4, 4), ("mov dword [{a}], 0x%08X", 2, 4),
    ("mov dword [{a}], 0x%08X", 1, 4), ("add byte [{a}], 0x%02X", 4, 1),
]
LOADS = [(1, "d"), (2, "d"), (3, "d"), (13, "d"), (14, "d"), (15, "d"), (3, "w"), (15, "w")]
for lo, size in LOADS:
    for si, (stext, soff, sbytes) in enumerate(STORES):
        for gap in (0, 1, 2):
            n = new_check()
            mem = bytearray(scr)
            w("; S %d: store %s at SCR+%d, gap %d, load %s at SCR+%d" % (n, stext.split()[0], (lo & ~3) + soff, gap,
                                                                     size, lo))
            for k in range(0, 32, 4):
                w("    mov dword [SCR + %d], 0x%08X" % (k, dw(mem, k)))
            w("    mov cl, [SCR]")
            w("    mov cl, [SCR + 16]")
            a = (lo & ~3) + soff
            val = rnd.getrandbits(8 * sbytes)
            if stext.startswith("add"):
                mem[a] = (mem[a] + val) & 0xFF
            else:
                mem[a:a + sbytes] = val.to_bytes(sbytes, "little")
            w("    " + (stext % val).format(a="SCR + %d" % a))
            for g in range(gap):
                w("    add ebx, 1" if g == 0 else "    nop")
            if size == "d":
                w("    mov eax, [SCR + %d]" % lo)
                exp = dw(mem, lo)
            else:
                w("    movzx eax, word [SCR + %d]" % lo)
                exp = ww(mem, lo)
            w("    out dx, eax")
            chk("eax", exp, n)

# ---------------------------------------------------------------------------------------------------------------
# L forms: GS limit 5F802h
LIMS = [(0x5F7FF, "d", False), (0x5F7FE, "d", False), (0x5F801, "d", True), (0x5F803, "w", True),
        (0x5F800, "d", True), (0x5F801, "w", False)]
for rep in range(2):
    for off, size, faults in LIMS:
        n = new_check()
        w("; L %d: %s at GS:%Xh, %s" % (n, size, off, "#GP" if faults else "no fault"))
        w("    mov cl, [0x%08X]" % (off & ~0xF))
        w("    mov cl, [0x%08X]" % ((off + 3) & ~0xF))
        w("    mov dword [RESUME], .r%d" % n)
        w("    mov ebx, [GPN]")
        w("    mov eax, 0xC3C3C3C3")
        if size == "d":
            w("    mov eax, [gs:0x%X]" % off)
        else:
            w("    mov ax, [gs:0x%X]" % off)
        w(".r%d:" % n)
        w("    out dx, eax")
        w("    sub ebx, [GPN]")
        w("    neg ebx")
        o = off - GSB
        if faults:
            chk("eax", 0xC3C3C3C3, n)
            chk("ebx", 1, n)
        else:
            v = dw(gs_area, o) if size == "d" else (0xC3C30000 | ww(gs_area, o))
            chk("eax", v, n)
            chk("ebx", 0, n)

w("; the end: the error count, the status")
w("    mov eax, [ERRS]")
w("    mov dx, DATA_PORT")
w("    out dx, eax")
w("    mov eax, [GPN]")
w("    out dx, eax")
w("    cmp dword [ERRS], 0")
w("    jne .failed")
w("    mov al, 0x01")
w("    out STATUS_PORT, al")
w("    hlt")
w(".failed:")
w("    mov al, 0xFF")
w("    out STATUS_PORT, al")
w("    hlt")
w("align 4")
w("bufimg:")
for i in range(0, len(buf), 16):
    w("    db " + ", ".join("0x%02X" % b for b in buf[i:i + 16]))
w("gsimg:")
for i in range(0, 32, 16):
    w("    db " + ", ".join("0x%02X" % b for b in gs_area[i:i + 16]))
w("    times -((0x%X - ($ - $$)) >> 63) db 0      ; assert: the image ends below BUF" % (BUF - 0x10000))

# NASM local labels (.okN) need a non-local label before them: the program is one routine after start
text = "\n".join(lines) + "\n"
open(os.path.join(out, NAME + ".asm"), "w").write(text)
JSON = """{
  "asm": "%s.asm",
  "start_mode": "protected",
  "cr0": "0x80000011",
  "cr3": 0,
  "eip": "0x400",
  "initial_selectors": {
    "CS": "0x0008",
    "DS": "0x0010",
    "SS": "0x0010",
    "ES": "0x0010",
    "FS": "0x0010",
    "GS": "0x0010"
  },
  "d_init": 1,
  "cycles": %d,
  "seg_cache": {
    "CS": { "base": "0x00010000", "limit": "0xffffffff", "flags": "0xa9e0" },
    "DS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "SS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "ES": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "FS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "GS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" }
  },
  "page_tables": [
    ["0x00000000", "0x00000000", 128, "RWU"]
  ]
}
""" % (NAME, 40000000)
open(os.path.join(out, NAME + ".json"), "w").write(JSON)
print("%s: %d checks, %d lines" % (NAME, nchk[0], len(lines)))
