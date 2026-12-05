#!/usr/bin/env python3
"""gen_p2i_xrmw.py OUT_DIR: writes p2i_xrmw.asm / .json, the check of the crossing read-modify-write (xrmw: an
ALU instruction on a memory operand that crosses a dword boundary inside its page, a dword at offsets 1 to 3
or a word at offset 3, reads both dwords on the RMW fast path, one after the other while its first microcode
word waits, and writes its first dword's bytes then the next dword's, instead of taking the original routine
and paging's split accesses).

Places (offsets of the operand in a page of BUF): dwords inside a 16-byte line (101h, 102h, 103h, 1F5h), across
a line (10Dh, 10Eh, 10Fh, 1FFh), across a page (FFDh, FFEh, FFFh: the original routine), controls (100h, 108h);
words at offset 3 inside a line (103h, 1F7h), across a line (10Fh), across a page (FFFh), and controls (101h,
102h). Cache states before the instruction under test: "c" after WBINVD (both dwords miss: the original
routine), "a" WBINVD then the first line read, "b" WBINVD then the last line read (for an operand across a line
one dword misses), "h" every line read (both hit: the fast path). Every check first writes the dwords around
the operand (its window) with values of this generator, so that each byte of the window is known:
  R (model) forms: the result comes from this generator: ADD SUB AND OR XOR [m],r32, ADD [m],r16, ADC / SBB
    [m],r32 after STC, ADD [m],imm32, SUB [m],imm8, XOR [m],imm16, INC DEC NOT NEG [m] (dword, word), SHL [m],1,
    ROL [m],CL, BTS / BTC [m],imm (dword), BTR [m],imm (word), ADD [m+disp],r32, ADD [FS:m],r32 with FS base 3 (the
    offset aligned, the linear address crossing). Before the instruction: nothing, a load of the first or of the
    last line (its fill may still run), INVLPG of the page (the original routine), a dword store into the first
    or the next dword, a store of the operand itself (a crossing store), an RMW of the same operand, or of the
    operand + 1 (overlapping). After it: 0, 1 or 2 instructions, then one access: a load of the first dword, of
    the next dword, the crossing load of the operand, a byte load of the last byte, a byte store into the last
    byte's dword or a crossing dword store at the operand + 1 (then a load). Then every dword of the window is
    compared with the generator's model.
  D (differential) forms: ADD ADC SUB SBB AND OR XOR [m],r32, ADD [m],r16, ADD / SUB / AND / OR [m],imm, INC
    DEC NOT NEG [m] (dword, word), SHL / ROL / RCR / SHR / SAR [m], SHLD / SHRD [m], BTS / BTR / BTC [m], XCHG,
    CMPXCHG (equal and not), XADD (dword, word): the same form runs again on an aligned copy of the operand (ALN)
    from the same registers and flags; EAX, ECX, EDX, the flags (masked 8D5h) and the operand's bytes must be
    equal, and the window's other bytes unchanged.
  X (code) forms: ADD [m],ECX and INC [m] into the immediate of a MOV EAX,imm32 that ran just before (a routine
    in CODE2 called through ESI, the immediate at line offsets 1, 2, 3, 13, 14 and 15), then 0, 1 or 2
    instructions and the call again: EAX must be the new immediate; and the same in the running code (the RMW,
    a JMP, the MOV whose immediate it changed).
  L (limit) forms: GS = a byte-granular data segment with limit 7E802h: ADD [m],EAX (dword, word) that crosses
    inside the limit and past it (#GP: no byte written, the window unchanged), and at the limit without crossing.
Every check writes result words to port E4 (the check is also the comparison of two runs word for word: with
and without +p2i_xrmw_off, on cores without xrmw, with +fuzz_irq_period: IF = 1 except around the forms that
move ESP); a failed self-check adds 1 to ERRS and writes EEEE0000h + the check's number. Status port E0: 01 at
the end when no check failed, FFh otherwise."""
import os, random, struct, sys

out = sys.argv[1] if len(sys.argv) > 1 else "."
NAME = "p2i_xrmw"
rnd = random.Random(5903)          # fixed: the program is the same at every generation

BUF = 0x00070000                   # 3 pages: the places
CODE2 = 0x00073000                 # the X forms' routines
ALN = 0x00074000                   # the aligned copy of a differential check's operand
SRC = 0x00074800                   # MOVS sources, x87 values, PUSH [m]'s dword
STK = 0x0007E000                   # ESP at start
GSB = 0x0007E7E0                   # GS limit area (GS: base 0, byte-granular limit GS_LIMIT)
GS_LIMIT = 0x7E802
RES = 0x0007F000
ERRS = 0x0007F100
GPN = 0x0007F104
RESUME = 0x0007F108
SAVESP = 0x0007F10C
CODE_END = BUF - 0x10000           # the image (at linear 10000h) ends below BUF

CROSS_IN = [0x101, 0x102, 0x103, 0x1F5]
CROSS_LINE = [0x10D, 0x10E, 0x10F, 0x1FF]
CROSS_PAGE = [0xFFD, 0xFFE, 0xFFF]
CTRL = [0x100, 0x108]
PLACES = CROSS_IN + CROSS_LINE + CROSS_PAGE + CTRL

lines = []
w = lines.append
nchk = [0]
mem = {}                           # linear address -> byte: an int, a NASM byte expression, or None (unknown)


def new_check():
    nchk[0] += 1
    return nchk[0]


def r32():
    return rnd.getrandbits(32)


def put(a, v, n):
    for k in range(n):
        mem[a + k] = (v >> (8 * k)) & 0xFF


def forget(a, n):
    for k in range(n):
        mem[a + k] = None


def get_int(a, n):
    v = 0
    for k in range(n):
        v |= mem[a + k] << (8 * k)
    return v


def val_expr(a, n):
    """the value of n known bytes at a: a number, or a NASM expression when a byte is a label's"""
    const, parts = 0, []
    for k in range(n):
        b = mem[a + k]
        if isinstance(b, int):
            const |= b << (8 * k)
        else:
            parts.append("((%s) << %d)" % (b, 8 * k))
    if not parts:
        return "0x%08X" % const
    return "(0x%08X | %s)" % (const, " | ".join(parts))


def window(lo, hi):
    return (lo & ~3) - 4, ((hi + 3) & ~3) + 4


def fill(w0, w1):
    for a in range(w0, w1, 4):
        v = r32()
        put(a, v, 4)
        w("    mov dword [0x%08X], 0x%08X" % (a, v))


def window_check(w0, w1, n):
    for a in range(w0, w1, 4):
        known = [mem.get(a + k) is not None for k in range(4)]
        if all(known):
            w("    cmp dword [0x%08X], %s" % (a, val_expr(a, 4)))
            w("    jne .bad%d" % n)
        elif any(known):
            mask = sum(0xFF << (8 * k) for k in range(4) if known[k])
            val = sum(mem[a + k] << (8 * k) for k in range(4) if known[k])   # (no label byte is unknown-adjacent)
            w("    mov edi, [0x%08X]" % a)
            w("    and edi, 0x%08X" % mask)
            w("    cmp edi, 0x%08X" % val)
            w("    jne .bad%d" % n)


def bad_ok(n):
    w("    jmp .ok%d" % n)
    w(".bad%d:" % n)
    w("    mov dword [RES], 0xEEEE0000 + %d" % n)
    w("    call fail")
    w(".ok%d:" % n)


def state_prep(lo, hi, st):
    la, lb = lo & ~0xF, (hi - 1) & ~0xF
    if st == "h":
        for l in range(la, lb + 1, 0x10):
            w("    mov cl, [0x%08X]" % l)
        return
    w("    wbinvd")
    if st == "a":
        w("    mov cl, [0x%08X]" % la)
    elif st == "b":
        w("    mov cl, [0x%08X]" % lb)


def out_reg(reg):
    if reg != "eax":
        w("    mov eax, %s" % reg)
    w("    mov dx, DATA_PORT")
    w("    out dx, eax")


# ---------------------------------------------------------------------------------------------------------------
w("; %s.asm - generated by gen_p2i_xrmw.py (P2i Lab, xrmw): see the generator's text." % NAME)
w("BITS 32")
w("ORG 0")
w("STATUS_PORT equ 0xE0")
w("DATA_PORT   equ 0xE4")
for k, v in (("BUF", BUF), ("CODE2", CODE2), ("ALN", ALN), ("SRC", SRC), ("GSB", GSB), ("RES", RES),
             ("ERRS", ERRS), ("GPN", GPN), ("RESUME", RESUME), ("SAVESP", SAVESP)):
    w("%-11s equ 0x%08X" % (k, v))
w("")
w("align 8")
w("gdt:")
w("    dq 0")
w("    dq 0x00cf9b010000ffff                 ; 08h: code, base 00010000h")
w("    dq 0x00cf93000000ffff                 ; 10h: data, base 0")
w("    dq 0")
w("    dq 0x0047930000%06X                 ; 20h: data, base 0, byte-granular limit %Xh (GS)"
  % (GS_LIMIT & 0xFFFF, GS_LIMIT))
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
w("    mov esp, 0x%08X" % STK)
w("    cld")
w("    fninit")
w("    xor eax, eax")
w("    mov edi, RES")
w("    mov ecx, 0x120 / 4")
w("    rep stosd")
w("    sti")
w("    mov dx, DATA_PORT")




# ---------------------------------------------------------------------------------------------------------------
# R forms: f(lin, n) -> dict(size, lo, hi, setup, body, eff); the result from the model at eff() time (after the
# "pre" step's own effect)
WPLACES = [0x103, 0x1F7, 0x10F, 0xFFF, 0x101, 0x102]


def rf(lin, size, setup, body, fn, addr=None):
    m = (1 << (8 * size)) - 1
    return dict(size=size, lo=lin, hi=lin + size,
                setup=(addr if addr is not None else ["mov esi, 0x%08X" % lin]) + setup,
                body=[body], eff=lambda: put(lin, fn(get_int(lin, size)) & m, size))


def R_add_r32(lin, n):
    v = r32()
    return rf(lin, 4, ["mov eax, 0x%08X" % v], "add [esi], eax", lambda o: o + v)


def R_sub_r32(lin, n):
    v = r32()
    return rf(lin, 4, ["mov ecx, 0x%08X" % v], "sub [esi], ecx", lambda o: o - v)


def R_and_r32(lin, n):
    v = r32()
    return rf(lin, 4, ["mov edx, 0x%08X" % v], "and [esi], edx", lambda o: o & v)


def R_or_r32(lin, n):
    v = r32()
    return rf(lin, 4, ["mov eax, 0x%08X" % v], "or [esi], eax", lambda o: o | v)


def R_xor_r32(lin, n):
    v = r32()
    return rf(lin, 4, ["mov ecx, 0x%08X" % v], "xor [esi], ecx", lambda o: o ^ v)


def R_add_r16(lin, n):
    v = r32()
    return rf(lin, 2, ["mov eax, 0x%08X" % v], "add [esi], ax", lambda o: o + (v & 0xFFFF))


def R_adc_r32(lin, n):
    v = r32()
    return rf(lin, 4, ["mov edx, 0x%08X" % v, "stc"], "adc [esi], edx", lambda o: o + v + 1)


def R_sbb_r32(lin, n):
    v = r32()
    return rf(lin, 4, ["mov eax, 0x%08X" % v, "stc"], "sbb [esi], eax", lambda o: o - v - 1)


def R_add_imm32(lin, n):
    v = r32()
    return rf(lin, 4, [], "add dword [esi], strict dword 0x%08X" % v, lambda o: o + v)


def R_sub_imm8(lin, n):
    k = rnd.randint(-128, 127)
    return rf(lin, 4, [], "sub dword [esi], byte %d" % k, lambda o: o - k)


def R_xor_imm16(lin, n):
    v = rnd.getrandbits(16)
    return rf(lin, 2, [], "xor word [esi], strict word 0x%04X" % v, lambda o: o ^ v)


def R_inc32(lin, n):
    return rf(lin, 4, [], "inc dword [esi]", lambda o: o + 1)


def R_dec32(lin, n):
    return rf(lin, 4, [], "dec dword [esi]", lambda o: o - 1)


def R_not32(lin, n):
    return rf(lin, 4, [], "not dword [esi]", lambda o: ~o)


def R_neg32(lin, n):
    return rf(lin, 4, [], "neg dword [esi]", lambda o: -o)


def R_inc16(lin, n):
    return rf(lin, 2, [], "inc word [esi]", lambda o: o + 1)


def R_dec16(lin, n):
    return rf(lin, 2, [], "dec word [esi]", lambda o: o - 1)


def R_not16(lin, n):
    return rf(lin, 2, [], "not word [esi]", lambda o: ~o)


def R_neg16(lin, n):
    return rf(lin, 2, [], "neg word [esi]", lambda o: -o)


def R_shl1(lin, n):
    return rf(lin, 4, [], "shl dword [esi], 1", lambda o: o << 1)


def R_rol_cl(lin, n):
    k = rnd.randint(1, 31)
    return rf(lin, 4, ["mov ecx, %d" % k], "rol dword [esi], cl", lambda o: (o << k) | (o >> (32 - k)))


def R_bts(lin, n):
    k = rnd.randint(0, 31)
    return rf(lin, 4, [], "bts dword [esi], %d" % k, lambda o: o | (1 << k))


def R_btc(lin, n):
    k = rnd.randint(0, 31)
    return rf(lin, 4, [], "btc dword [esi], %d" % k, lambda o: o ^ (1 << k))


def R_btr16(lin, n):
    k = rnd.randint(0, 15)
    return rf(lin, 2, [], "btr word [esi], %d" % k, lambda o: o & ~(1 << k))


def R_add_disp(lin, n):
    v = r32()
    return rf(lin, 4, ["mov edx, 0x%08X" % v], "add [esi + 0x40], edx", lambda o: o + v,
              addr=["mov esi, 0x%08X" % (lin - 0x40)])


def R_add_fs(lin, n):
    v = r32()
    return rf(lin, 4, ["mov eax, 0x%08X" % v], "add [fs:esi], eax", lambda o: o + v,
              addr=["mov esi, 0x%08X" % (lin - 3)])


R_FORMS = [R_add_r32, R_sub_r32, R_and_r32, R_or_r32, R_xor_r32, R_add_r16, R_adc_r32, R_sbb_r32, R_add_imm32,
           R_sub_imm8, R_xor_imm16, R_inc32, R_dec32, R_not32, R_neg32, R_inc16, R_dec16, R_not16, R_neg16,
           R_shl1, R_rol_cl, R_bts, R_btc, R_btr16, R_add_disp, R_add_fs]
R16 = [R_add_r16, R_xor_imm16, R_inc16, R_dec16, R_not16, R_neg16, R_btr16]
READS = ["first", "next", "cross", "lastb", "storeb", "store1"]
PRES = ["none", "line1", "line2", "invlpg", "stA", "stB", "stOp", "rmw", "rmw1"]


def r_check(form, p, st, gap, rd, pre):
    n = new_check()
    lin = BUF + p
    f = form(lin, n)
    size, lo, hi = f["size"], f["lo"], f["hi"]
    m = (1 << (8 * size)) - 1
    sz = "dword" if size == 4 else "word"
    rdreg = "ebp"
    w0, w1 = window(lo, hi + 1)
    w("; R %d: %s at %Xh, state %s, pre %s, gap %d, then %s" % (n, form.__name__[2:], p, st, pre, gap, rd))
    fill(w0, w1)
    state_prep(lo, hi, st)
    d1 = lin & ~3
    if pre == "line1":
        w("    mov ebx, [0x%08X]" % (lin & ~0xF))
    elif pre == "line2":
        w("    mov ebx, [0x%08X]" % ((d1 + 4) & ~0xF))
    elif pre == "invlpg":
        w("    invlpg [0x%08X]" % lin)
    elif pre == "stA":
        v = r32()
        w("    mov dword [0x%08X], 0x%08X" % (d1, v))
        put(d1, v, 4)
    elif pre == "stB":
        v = r32()
        w("    mov dword [0x%08X], 0x%08X" % (d1 + 4, v))
        put(d1 + 4, v, 4)
    elif pre == "stOp":
        v = r32() & m
        w("    mov %s [0x%08X], 0x%X" % (sz, lin, v))
        put(lin, v, size)
    elif pre in ("rmw", "rmw1"):
        a = lin if pre == "rmw" else lin + 1
        v = r32() & m
        w("    mov ecx, 0x%08X" % v)
        w("    add %s [0x%08X], %s" % (sz, a, "ecx" if size == 4 else "cx"))
        put(a, (get_int(a, size) + v) & m, size)
    for s in f["setup"]:
        w("    " + s)
    for s in f["body"]:
        w("    " + s)
    f["eff"]()
    for g in range(gap):
        w("    add ebx, 1" if g == 0 else "    nop")
    last = lin + size - 1
    if rd == "first":
        w("    mov %s, [0x%08X]" % (rdreg, d1))
        exp = val_expr(d1, 4)
    elif rd == "next":
        w("    mov %s, [0x%08X]" % (rdreg, d1 + 4))
        exp = val_expr(d1 + 4, 4)
    elif rd == "cross":
        if size == 2:
            w("    movzx %s, word [0x%08X]" % (rdreg, lin))
            exp = val_expr(lin, 2)
        else:
            w("    mov %s, [0x%08X]" % (rdreg, lin))
            exp = val_expr(lin, 4)
    elif rd == "lastb":
        w("    movzx %s, byte [0x%08X]" % (rdreg, last))
        exp = val_expr(last, 1)
    elif rd == "storeb":
        v = rnd.getrandbits(8)
        w("    mov byte [0x%08X], 0x%02X" % (last, v))
        put(last, v, 1)
        w("    mov %s, [0x%08X]" % (rdreg, last & ~3))
        exp = val_expr(last & ~3, 4)
    else:   # store1: a crossing dword store at the operand + 1
        v = r32()
        w("    mov dword [0x%08X], 0x%08X" % (lin + 1, v))
        put(lin + 1, v, 4)
        w("    mov %s, [0x%08X]" % (rdreg, d1))
        exp = val_expr(d1, 4)
    out_reg(rdreg)
    w("    cmp %s, %s" % (rdreg, exp))
    w("    jne .bad%d" % n)
    window_check(w0, max(w1, ((lin + 5 + 3) & ~3)), n)
    bad_ok(n)


ci = 0
for fi, form in enumerate(R_FORMS):
    places = WPLACES if form in R16 else PLACES
    for pi, p in enumerate(places):
        across = ((p & 0xF) + (2 if form in R16 else 4)) > 0x10
        for st in (("c", "a", "b", "h") if across else ("c", "h")):
            ci += 1
            r_check(form, p, st, [0, 0, 1, 2][ci % 4], READS[(ci // 4) % 6], PRES[(ci // 3) % 9])

# the read-after-write block: plain forms at the crossing places, every state and gap, the reads and the steps
# before in turn
for form in (R_add_r32, R_inc32, R_add_r16, R_neg16):
    for p in ([0x103, 0x1F7, 0x10F] if form in R16 else CROSS_IN + CROSS_LINE):
        for st in ("c", "a", "b", "h"):
            for gap in (0, 1, 2):
                ci += 1
                r_check(form, p, st, gap, READS[ci % 6], PRES[(ci // 6) % 9])


# ---------------------------------------------------------------------------------------------------------------
# D forms: (text with {m}, operand bytes, kind): kind "" plain, "eq" CMPXCHG with EAX = the operand
DFORMS = [
    ("add {m}, eax", 4, ""), ("adc {m}, eax", 4, ""), ("sub {m}, eax", 4, ""), ("sbb {m}, eax", 4, ""),
    ("and {m}, eax", 4, ""), ("or {m}, eax", 4, ""), ("xor {m}, eax", 4, ""), ("add {m}, ax", 2, ""),
    ("add dword {m}, strict dword 0x%08X" % r32(), 4, ""), ("sub dword {m}, byte -5", 4, ""),
    ("and word {m}, strict word 0x%04X" % rnd.getrandbits(16), 2, ""), ("or dword {m}, byte 0x41", 4, ""),
    ("inc dword {m}", 4, ""), ("dec dword {m}", 4, ""), ("not dword {m}", 4, ""), ("neg dword {m}", 4, ""),
    ("inc word {m}", 2, ""), ("neg word {m}", 2, ""),
    ("shl dword {m}, 1", 4, ""), ("rol dword {m}, cl", 4, ""), ("rcr dword {m}, 1", 4, ""),
    ("sar word {m}, cl", 2, ""), ("shr dword {m}, 7", 4, ""),
    ("shld {m}, edx, 5", 4, ""), ("shrd {m}, edx, cl", 4, ""),
    ("bts dword {m}, 7", 4, ""), ("mov ecx, 13\n    btr dword {m}, ecx", 4, ""), ("btc word {m}, 3", 2, ""),
    ("xchg {m}, eax", 4, ""), ("xchg {m}, ax", 2, ""), ("cmpxchg {m}, ecx", 4, "eq"), ("cmpxchg {m}, ecx", 4, ""),
    ("xadd {m}, eax", 4, ""), ("xadd {m}, ax", 2, ""),
]
D_PLACES = CROSS_IN + CROSS_LINE + [0xFFE, 0x100]


def cmp_bytes(a, b_addr, s, n):
    """the s bytes at a against those at b_addr"""
    k = 0
    while k < s:
        r = s - k
        if r >= 4:
            w("    mov edi, [0x%08X]" % (a + k))
            w("    cmp edi, [0x%08X]" % (b_addr + k))
            k += 4
        else:
            w("    movzx edi, word [0x%08X]" % (a + k))
            w("    cmp di, [0x%08X]" % (b_addr + k))
            k += 2
        w("    jne .bad%d" % n)


def store_bytes(a, b):
    """stores the byte list b at a (dwords, then a word)"""
    k = 0
    while k < len(b):
        if len(b) - k >= 4:
            w("    mov dword [0x%08X], 0x%08X" % (a + k, int.from_bytes(bytes(b[k:k + 4]), "little")))
            k += 4
        else:
            w("    mov word [0x%08X], 0x%04X" % (a + k, int.from_bytes(bytes(b[k:k + 2]), "little")))
            k += 2


for fi, (text, s, kind) in enumerate(DFORMS):
    for pi, p in enumerate(D_PLACES):
        for st in (("c", "h"), ("a", "b"))[(fi + pi) % 2] if p in CROSS_LINE else (("h",), ("c",))[(fi + pi) % 2]:
            n = new_check()
            lin = BUF + p
            w0, w1 = window(lin, lin + s)
            w("; D %d: %s at %Xh, state %s" % (n, text.split("\n")[-1].strip().format(m="[m]"), p, st))
            fill(w0, w1)
            orig = [mem[lin + k] for k in range(s)]
            store_bytes(ALN, orig)
            a0 = get_int(lin, 4) if kind == "eq" else r32()
            c0, d0 = r32(), r32()
            f0 = 0x202 | rnd.choice([0, 1]) | rnd.choice([0, 0x800]) | rnd.choice([0, 0x40]) | rnd.choice([0, 0x80])
            for run in (0, 1):
                base = lin if run == 0 else ALN
                if run == 0:
                    state_prep(lin, lin + s, st)
                w("    mov esi, 0x%08X" % base)
                w("    mov eax, 0x%08X" % a0)
                w("    mov ecx, 0x%08X" % c0)
                w("    mov edx, 0x%08X" % d0)
                w("    push dword 0x%X" % f0)
                w("    popfd")
                w("    " + text.format(m="[esi]"))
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
                    w("    jne .bad%d" % n)
            cmp_bytes(lin, ALN, s, n)
            forget(lin, s)
            window_check(w0, w1, n)
            bad_ok(n)


# ---------------------------------------------------------------------------------------------------------------
# X forms: RMWs into code. Routines in CODE2: MOV EAX,imm32; RET, each in its own 64-byte slot, the immediate at a
# line offset of IMM_OFFS
IMM_OFFS = [1, 2, 3, 13, 14, 15]
slot_imm = {}
for i, k in enumerate(IMM_OFFS):
    off = 0x40 * i + k - 1                 # the MOV's opcode byte
    old = r32()
    slot_imm[k] = [off, old]
    w("    mov byte [0x%08X], 0xB8" % (CODE2 + off))
    w("    mov dword [0x%08X], 0x%08X" % (CODE2 + off + 1, old))
    w("    mov byte [0x%08X], 0xC3" % (CODE2 + off + 5))
for k in IMM_OFFS:
    for gap in (0, 1, 2):
        for st in ("c", "h"):
            for wordop in (False, True):
                n = new_check()
                off, old = slot_imm[k]
                a = CODE2 + off + 1
                w("; X %d: %s into a routine's immediate at line offset %d, gap %d, state %s"
                  % (n, "INC word" if wordop else "ADD dword", k, gap, st))
                if st == "c":
                    w("    wbinvd")
                w("    mov esi, 0x%08X" % (CODE2 + off - 0x10000))
                w("    call esi")
                w("    cmp eax, 0x%08X" % old)
                w("    jne .bad%d" % n)
                if wordop:                       # the word at the immediate's byte 2 (crossing at offsets 13, 1)
                    w("    inc word [0x%08X]" % (a + 2))
                    new = (old & 0xFFFF) | ((((old >> 16) + 1) & 0xFFFF) << 16)
                else:
                    v = r32()
                    w("    mov ecx, 0x%08X" % v)
                    w("    add [0x%08X], ecx" % a)
                    new = (old + v) & 0xFFFFFFFF
                for g in range(gap):
                    w("    add ebx, 1" if g == 0 else "    nop")
                w("    call esi")
                w("    mov dx, DATA_PORT")
                w("    out dx, eax")
                w("    cmp eax, 0x%08X" % new)
                w("    jne .bad%d" % n)
                slot_imm[k][1] = new
                bad_ok(n)
# the running code: the RMW, a JMP, then the MOV whose immediate it changed
for k in IMM_OFFS:
    for rep in range(2):
        n = new_check()
        v = r32()
        w("; X %d: ADD into the running code's immediate at line offset %d" % (n, k))
        w("    mov ecx, 0x%08X" % v)
        w("    add [0x00010000 + .p%d + 1], ecx" % n)
        w("    jmp .j%d" % n)
        w("    align 16, nop")
        w(".j%d:" % n)
        w("    times %d nop" % ((k - 1) % 16))          # .j is line-aligned: the MOV opcode at k - 1
        w(".p%d:" % n)
        w("    mov eax, 0x11111111")
        w("    mov dx, DATA_PORT")
        w("    out dx, eax")
        w("    cmp eax, 0x%08X" % ((0x11111111 + v) & 0xFFFFFFFF))
        w("    jne .bad%d" % n)
        bad_ok(n)


# ---------------------------------------------------------------------------------------------------------------
# L forms: GS limit GS_LIMIT (byte-granular): (offset, bytes, faults)
LIMS = [(GS_LIMIT - 3, 4, False), (GS_LIMIT - 4, 4, False), (GS_LIMIT - 1, 4, True), (GS_LIMIT + 1, 2, True),
        (GS_LIMIT - 2, 4, True), (GS_LIMIT - 1, 2, False), (GS_LIMIT - 3, 2, False), (GS_LIMIT - 5, 2, False)]
for st in ("c", "h"):
    for off, s, faults in LIMS:
        n = new_check()
        w0, w1 = window(off, off + s)
        w("; L %d: ADD %s at GS:%Xh, state %s, %s" % (n, "dword" if s == 4 else "word", off, st,
                                                        "#GP" if faults else "no fault"))
        fill(w0, w1)
        state_prep(off, off + s, st)
        v = r32() & ((1 << (8 * s)) - 1)
        w("    mov dword [RESUME], .r%d" % n)
        w("    mov ebx, [GPN]")
        w("    mov eax, 0x%08X" % v)
        w("    add %s [gs:0x%X], %s" % ("dword" if s == 4 else "word", off, "eax" if s == 4 else "ax"))
        w(".r%d:" % n)
        w("    sub ebx, [GPN]")
        w("    neg ebx")
        out_reg("ebx")
        w("    cmp ebx, %d" % (1 if faults else 0))
        w("    jne .bad%d" % n)
        if not faults:
            put(off, (get_int(off, s) + v) & ((1 << (8 * s)) - 1), s)
        window_check(w0, w1, n)
        bad_ok(n)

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
w("    times -((0x%X - ($ - $$)) >> 63) db 0      ; assert: the image ends below BUF" % CODE_END)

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
""" % (NAME, 60000000)
open(os.path.join(out, NAME + ".json"), "w").write(JSON)
