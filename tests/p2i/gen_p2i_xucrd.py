#!/usr/bin/env python3
"""gen_p2i_xucrd.py OUT_DIR: writes p2i_xucrd.asm / .json, the check of the crossing microcode read (xucrd: a
data read of a microcode recipe whose operand crosses a dword boundary inside its page, a dword at offsets 1 to 3
or a word at offset 3, probes the L1 for its first dword, then for the next one while its next microcode word
waits, and gives the two merged, instead of taking paging's split accesses).

Places (offsets of the operand in BUF's first page): dwords inside a 16-byte line (101h, 102h, 103h, 1F5h), across
a line (10Dh, 10Eh, 10Fh, 1FFh), near the page's end (FF9h and FFBh: the next dword is the page's last one;
FEFh across a line), across a page (FFDh, FFEh, FFFh: paging's split accesses as before), controls (100h, 108h);
words at offset 3 inside a line (103h, 1F7h, FFBh), across a line (10Fh), across a page (FFFh), and controls
(101h, 102h: for the two-word forms the second word crosses there). Cache states before the instruction: "c"
after WBINVD (the first dword misses), "a" WBINVD then the first line read, "b" WBINVD then the last line read
(for an operand across a line one dword misses), "h" every line read (the fast path).

Each check writes the dwords around the operand with this generator's values (aligned stores), sets the state,
the registers, then one step before the instruction: nothing, a byte load of the first or of the last line (its
fill may still run), INVLPG of the page, or a step that writes the operand's first dword or word with the value
the form needs (the bytes there were others): a crossing store of it, the two dwords that hold it (in either
order), an ADD into it; or a crossing load of it, or a PUSH of it (another crossing microcode read). After the
instruction: 0, 1 or 2 NOPs, then one access: a load of the first dword, of the next dword, the crossing load of
the operand, a byte load of its last byte, a PUSH of the operand + 1 (a crossing microcode read), a byte store
into its last byte, a crossing dword store at the operand + 1, a store into its first dword. The results (the
registers, the flags, the value loaded after) are compared with this generator's model, then every dword around
the operand (and around a MOVS destination) with the model of memory.

Forms (a read of their microcode, or of a hardwired path for the controls):
  PUSH [m] (also [m + disp] and [FS:m] with FS base 3), CALL [m], JMP [m], CALL FAR [m], JMP FAR [m] (to
    routines in CODE2), LODSD, REP LODSD, FS: LODSD, MOVSD, REP MOVSD, CMPSD, REPE CMPSD, SCASD, REPNE SCASD,
    OUTSD, BOUND (in bounds and #BR), LFS LGS LES LDS LSS, LGDT and LIDT (the program's own tables, then SGDT /
    SIDT), POP r32, POP [m], POPFD, POPAD, LEAVE, RET, RET 8, IRETD, POP FS, ENTER 0,2 (ESP or EBP at the place,
    IF = 0), CMP / TEST [m] with an immediate or a register, CMP r,[m], ADD SUB ADC SBB AND OR XOR MOV r,[m],
    IMUL r,[m], IMUL r,[m],imm, MUL / IMUL / DIV / IDIV [m], BSF, BSR, BT [m],r and BT [m],imm, FLD m32 and
    FILD m32 (x87 reads: not taken by xucrd, controls);
  words: PUSH, LODSW, SCASW, CMPSW, MOVZX, MOVSX, ADD r16,[m], CMP [m],imm16, TEST [m],r16, MOV ES / FS,[m],
    LSL, LAR, POP r16, BOUND r16 (two words), LFS r16 (offset and selector words), MUL [m] (word), FILD m16,
    OUTSW.
  B (back to back): two crossing reads in a row (PUSH, PUSH; PUSH then a crossing load; LODSD then PUSH; PUSH then
    a crossing store elsewhere), both places hit, both missed, or the first hit and the second missed.
  L (limit): GS = a byte-granular data segment with limit 7E802h: PUSH [GS:m] and GS: LODS (dword, word) that
    cross inside the limit and past it (#GP: nothing pushed or loaded), and at the limit without crossing.
Every check writes result words to port E4 (the check is also the comparison of two runs word for word: with
and without +p2i_xucrd_off, on cores without xucrd, with +fuzz_irq_period: IF = 1 except around the forms that
move ESP and LIDT); a failed self-check adds 1 to ERRS and writes EEEE0000h + the check's number. Status port E0:
01 at the end when no check failed, FFh otherwise."""
import os, random, sys

out = sys.argv[1] if len(sys.argv) > 1 else "."
NAME = "p2i_xucrd"
rnd = random.Random(6121)          # fixed: the program is the same at every generation

BUF = 0x00070000                   # BUF's first page: the places
BB = 0x00070800                    # the B forms' second places
DSTB = 0x00071800                  # MOVS destinations, CMPS second operands
CODE2 = 0x00073000                 # routines reached through an operand (CALL, JMP, RET, IRETD)
ALN = 0x00074000                   # results the forms store (POP [m], FSTP, SGDT)
STK2 = 0x0007D000                  # ENTER's stack
STK = 0x0007E000                   # ESP at start
GS_LIMIT = 0x7E802                 # GS: base 0, byte-granular limit
RES = 0x0007F000
ERRS = 0x0007F100
GPN = 0x0007F104
RESUME = 0x0007F108
SAVESP = 0x0007F10C
BRN = 0x0007F110
CODE_END = BUF - 0x10000           # the image (at linear 10000h) ends below BUF
GDT_BASE, GDT_LIMIT = 0x00010000, 6 * 8 - 1      # the GDT at the image's offset 0
IDT_OFF = 0x40
IDT_BASE, IDT_LIMIT = 0x00010000 + IDT_OFF, 0x21 * 8 - 1

CROSS_IN = [0x101, 0x102, 0x103, 0x1F5]
CROSS_LINE = [0x10D, 0x10E, 0x10F, 0x1FF]
NEAR_END = [0xFF9, 0xFFB, 0xFEF]
CROSS_PAGE = [0xFFD, 0xFFE, 0xFFF]
CTRL = [0x100, 0x108]
WPLACES = [0x103, 0x1F7, 0xFFB, 0x10F, 0xFFF, 0x101, 0x102]

M32 = 0xFFFFFFFF
FULL = 0x8D5                       # CF PF AF ZF SF OF
LOGIC = 0x8C5                      # AF undefined
R16 = {"eax": "ax", "ebx": "bx", "ecx": "cx", "edx": "dx", "esi": "si", "edi": "di", "ebp": "bp"}

lines = []
w = lines.append
nchk = [0]
mem = {}                           # linear address -> byte (int), or None (unknown)


def new_check():
    nchk[0] += 1
    return nchk[0]


def r32():
    return rnd.getrandbits(32)


def r16():
    return rnd.getrandbits(16)


def le(v, n):
    return [(v >> (8 * k)) & 0xFF for k in range(n)]


def val(bs):
    return sum(b << (8 * k) for k, b in enumerate(bs))


def sx(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


def put(a, v, n):
    for k in range(n):
        mem[a + k] = (v >> (8 * k)) & 0xFF


def get_int(a, n):
    v = 0
    for k in range(n):
        v |= mem[a + k] << (8 * k)
    return v


def val_expr(a, n):
    return "0x%08X" % get_int(a, n)


def parity(r):
    return 1 if bin(r & 0xFF).count("1") % 2 == 0 else 0


def fl(cf, pf, af, zf, sf, of):
    return cf | (pf << 2) | (af << 4) | (zf << 6) | (sf << 7) | (of << 11)


def sub_f(a, b, bits=32, c=0):
    m = (1 << bits) - 1
    a &= m
    b &= m
    r = (a - b - c) & m
    return fl(int(a < b + c), parity(r), int(bool((a ^ b ^ r) & 0x10)), int(r == 0), r >> (bits - 1),
              (((a ^ b) & (a ^ r)) >> (bits - 1)) & 1), r


def add_f(a, b, bits=32, c=0):
    m = (1 << bits) - 1
    a &= m
    b &= m
    s = a + b + c
    r = s & m
    return fl(int(s > m), parity(r), int(bool((a ^ b ^ r) & 0x10)), int(r == 0), r >> (bits - 1),
              ((~(a ^ b) & (a ^ r)) >> (bits - 1)) & 1), r


def logic_f(r, bits=32):
    r &= (1 << bits) - 1
    return fl(0, parity(r), 0, int(r == 0), r >> (bits - 1), 0)


def fill_cover(a0, a1, want):
    """writes the dwords covering [a0, a1) with aligned stores: the bytes of want, random others"""
    w0, w1 = a0 & ~3, (a1 + 3) & ~3
    for a in range(w0, w1, 4):
        v = 0
        for k in range(4):
            b = want.get(a + k)
            if b is None:
                b = rnd.getrandbits(8)
            v |= b << (8 * k)
        put(a, v, 4)
        w("    mov dword [0x%08X], 0x%08X" % (a, v))
    return w0, w1


def window_check(w0, w1, n):
    for a in range(w0, w1, 4):
        w("    cmp dword [0x%08X], %s" % (a, val_expr(a, 4)))
        w("    jne .bad%d" % n)


def bad_ok(n):
    w("    jmp .ok%d" % n)
    w(".bad%d:" % n)
    w("    mov dword [RES], 0xEEEE0000 + %d" % n)
    w("    call fail")
    w(".ok%d:" % n)


def state_prep(lin, cs, span, st):
    la, lb = lin & ~0xF, (lin + cs - 1) & ~0xF
    if st == "h":
        for l in range(la, ((lin + max(span, 5) - 1) & ~0xF) + 1, 0x10):
            w("    mov cl, [0x%08X]" % l)
        return
    w("    wbinvd")
    if st == "a":
        w("    mov cl, [0x%08X]" % la)
    elif st == "b":
        w("    mov cl, [0x%08X]" % lb)


def emit_results(n, res, flags, pchk):
    slots = []
    for i, r in enumerate(res):
        if r[0].startswith("["):
            slots.append(r[0])
        else:
            w("    mov [RES + 0x%X], %s" % (4 + 4 * i, r[0]))
            slots.append("[RES + 0x%X]" % (4 + 4 * i))
    w("    mov dx, DATA_PORT")
    for r, s in zip(res, slots):
        mask = r[2] if len(r) > 2 else M32
        w("    mov eax, %s" % s)
        if mask != M32:
            w("    and eax, 0x%08X" % mask)
        w("    out dx, eax")
        w("    cmp eax, 0x%08X" % (r[1] & mask))
        w("    jne .bad%d" % n)
    if pchk is not None:
        w("    mov eax, [RES + 0x44]")
        w("    out dx, eax")
        w("    cmp eax, %s" % pchk)
        w("    jne .bad%d" % n)
    if flags is not None:
        w("    mov eax, [RES + 0x40]")
        w("    and eax, 0x%X" % flags[0])
        w("    out dx, eax")
        w("    cmp eax, 0x%X" % (flags[1] & flags[0]))
        w("    jne .bad%d" % n)


# ---------------------------------------------------------------------------------------------------------------
# routines in CODE2, 16 bytes each: 0-7 MOV EAX,imm32 / RET, 8-15 MOV EAX,imm32 / JMP EBX, 16-23 MOV EAX,imm32 /
# RETF (INT3 after them)
slot_imm = [r32() for _ in range(24)]


def slot_off(k):
    return CODE2 - 0x10000 + 16 * k


def mk(span, req, setup, body, fin=(), res=(), flags=None, cs=4, pre_free=("edi", "ebp"),
       post_free=("edi", "ebp"), esp=False, xwin=(), eff=None):
    assert len(req) == span
    return dict(span=span, req=list(req), setup=list(setup), body=list(body), fin=list(fin), res=list(res),
                flags=flags, cs=cs, pre_free=list(pre_free), post_free=list(post_free), esp=esp, xwin=list(xwin),
                eff=eff)


def esp_setup(lin, extra=()):
    return ["cli", "mov [SAVESP], esp"] + list(extra) + ["mov esp, 0x%08X" % lin]


ESP_FIN = ["mov esp, [SAVESP]", "sti"]
MOVS_FREE = ("ebp", "eax")


def dst():
    return DSTB + 0x20 + rnd.randrange(4)


# --- dword forms ------------------------------------------------------------------------------------------------
def f_push(lin, n):
    v = r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin], ["push dword [esi]"], ["pop eax"], [("eax", v)])


def f_push_disp(lin, n):
    v = r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % (lin - 0x40)], ["push dword [esi + 0x40]"], ["pop eax"],
              [("eax", v)])


def f_push_fs(lin, n):
    v = r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % (lin - 3)], ["push dword [fs:esi]"], ["pop eax"], [("eax", v)])


def f_call(lin, n):
    k = rnd.randrange(8)
    return mk(4, le(slot_off(k), 4), ["mov esi, 0x%08X" % lin, "xor eax, eax"], ["call dword [esi]"], [],
              [("eax", slot_imm[k])])


def f_jmp(lin, n):
    k = 8 + rnd.randrange(8)
    return mk(4, le(slot_off(k), 4), ["mov esi, 0x%08X" % lin, "mov ebx, .r%d" % n, "xor eax, eax"],
              ["jmp dword [esi]", ".r%d:" % n], [], [("eax", slot_imm[k])])


def f_callfar(lin, n):
    k = 16 + rnd.randrange(8)
    return mk(6, le(slot_off(k), 4) + le(0x0008, 2), ["mov esi, 0x%08X" % lin, "xor eax, eax"],
              ["call far [esi]"], [], [("eax", slot_imm[k])])


def f_jmpfar(lin, n):
    k = 8 + rnd.randrange(8)
    return mk(6, le(slot_off(k), 4) + le(0x0008, 2), ["mov esi, 0x%08X" % lin, "mov ebx, .r%d" % n,
                                                      "xor eax, eax"],
              ["jmp far [esi]", ".r%d:" % n], [], [("eax", slot_imm[k])])


def f_lodsd(lin, n):
    v = r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin], ["lodsd"], [], [("eax", v), ("esi", lin + 4)])


def f_rep_lodsd(lin, n):
    c = rnd.choice([2, 3])
    vs = [r32() for _ in range(c)]
    return mk(4 * c, sum((le(v, 4) for v in vs), []), ["mov esi, 0x%08X" % lin, "mov ecx, %d" % c],
              ["rep lodsd"], [], [("eax", vs[-1]), ("esi", lin + 4 * c), ("ecx", 0)])


def f_lods_fs(lin, n):
    v = r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % (lin - 3)], ["fs lodsd"], [], [("eax", v), ("esi", lin + 1)])


def f_movsd(lin, n):
    v = r32()
    d = dst()

    def eff():
        put(d, v, 4)
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov edi, 0x%08X" % d], ["movsd"], [],
              [("esi", lin + 4), ("edi", d + 4)], xwin=[(d, None, 4)], eff=eff, pre_free=MOVS_FREE,
              post_free=MOVS_FREE)


def f_rep_movsd(lin, n):
    c = rnd.choice([2, 3, 4, 5])
    bs = [rnd.getrandbits(8) for _ in range(4 * c)]
    d = dst()

    def eff():
        for k, b in enumerate(bs):
            mem[d + k] = b
    return mk(4 * c, bs, ["mov esi, 0x%08X" % lin, "mov edi, 0x%08X" % d, "mov ecx, %d" % c], ["rep movsd"], [],
              [("esi", lin + 4 * c), ("edi", d + 4 * c), ("ecx", 0)], xwin=[(d, None, 4 * c)], eff=eff,
              pre_free=MOVS_FREE, post_free=MOVS_FREE)


def f_cmpsd(lin, n):
    a = r32()
    b = a if rnd.random() < 0.3 else r32()
    d = dst()
    return mk(4, le(a, 4), ["mov esi, 0x%08X" % lin, "mov edi, 0x%08X" % d], ["cmpsd"], [],
              [("esi", lin + 4), ("edi", d + 4)], flags=(FULL, sub_f(a, b)[0]), xwin=[(d, le(b, 4), 4)],
              pre_free=MOVS_FREE, post_free=MOVS_FREE)


def f_repe_cmpsd(lin, n):
    c = rnd.choice([3, 4])
    k = rnd.randrange(c + 1)                       # the first different element (c: none)
    s = [r32() for _ in range(c)]
    t = list(s)
    if k < c:
        t[k] = s[k] ^ (r32() | (1 << rnd.randrange(32)))
        for j in range(k + 1, c):
            t[j] = r32()
    stop = min(k, c - 1)
    done = stop + 1
    d = dst()
    return mk(4 * c, sum((le(v, 4) for v in s), []),
              ["mov esi, 0x%08X" % lin, "mov edi, 0x%08X" % d, "mov ecx, %d" % c], ["repe cmpsd"], [],
              [("ecx", c - done), ("esi", lin + 4 * done), ("edi", d + 4 * done)],
              flags=(FULL, sub_f(s[stop], t[stop])[0]), xwin=[(d, sum((le(v, 4) for v in t), []), 4 * c)],
              pre_free=MOVS_FREE, post_free=MOVS_FREE)


def f_scasd(lin, n):
    v = r32()
    a = v if rnd.random() < 0.3 else r32()
    return mk(4, le(v, 4), ["mov edi, 0x%08X" % lin, "mov eax, 0x%08X" % a], ["scasd"], [], [("edi", lin + 4)],
              flags=(FULL, sub_f(a, v)[0]), pre_free=("ebp", "ecx"), post_free=("ebp", "ecx"))


def f_repne_scasd(lin, n):
    c = rnd.choice([3, 4])
    k = rnd.randrange(c + 1)                       # the element equal to EAX (c: none)
    a = r32()
    e = [r32() for _ in range(c)]
    for j in range(c):
        if e[j] == a:
            e[j] ^= 1
    if k < c:
        e[k] = a
    stop = min(k, c - 1)
    done = stop + 1
    return mk(4 * c, sum((le(v, 4) for v in e), []),
              ["mov edi, 0x%08X" % lin, "mov eax, 0x%08X" % a, "mov ecx, %d" % c], ["repne scasd"], [],
              [("ecx", c - done), ("edi", lin + 4 * done)], flags=(FULL, sub_f(a, e[stop])[0]),
              pre_free=("ebp", "edx"), post_free=("ebp", "edx"))


def f_outsd(lin, n):
    v = r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov dx, DATA_PORT"], ["outsd"], [], [("esi", lin + 4)])


def f_bound(lin, n):
    lo = rnd.randint(-(1 << 30), 1 << 30)
    hi = lo + rnd.randint(0, 1 << 20)
    inside = rnd.random() < 0.5
    x = rnd.randint(lo, hi) if inside else rnd.choice([lo - 1 - rnd.randint(0, 999), hi + 1 + rnd.randint(0, 999)])
    return mk(8, le(lo & M32, 4) + le(hi & M32, 4),
              ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % (x & M32), "mov dword [RESUME], .r%d" % n,
               "mov ebx, [BRN]"], ["bound eax, [esi]", ".r%d:" % n], ["mov ecx, [BRN]", "sub ecx, ebx"],
              [("ecx", 0 if inside else 1), ("eax", x & M32)])


def lxs(op, sels, restore, fixreg=None):
    def f(lin, n):
        off = r32()
        sel = rnd.choice(sels)
        sreg = op[1:]
        fin = ["mov ax, %s" % sreg, "movzx eax, ax"]
        if restore is not None:
            fin += ["mov cx, 0x%X" % restore, "mov %s, cx" % sreg]
        return mk(6, le(off, 4) + le(sel, 2), ["mov esi, 0x%08X" % lin], ["%s ebx, [esi]" % op], fin,
                  [("ebx", off), ("eax", sel)])
    f.__name__ = "f_" + op
    return f


def f_lss(lin, n):
    off = r32()
    return mk(6, le(off, 4) + le(0x10, 2), ["cli", "mov [SAVESP], esp", "mov esi, 0x%08X" % lin],
              ["lss esp, [esi]"], ["mov ebx, esp", "mov ax, ss", "movzx eax, ax"] + ESP_FIN,
              [("ebx", off), ("eax", 0x10)], esp=True)


def f_lgdt(lin, n):
    return mk(6, le(GDT_LIMIT, 2) + le(GDT_BASE, 4), ["mov esi, 0x%08X" % lin], ["lgdt [esi]"],
              ["sgdt [ALN]", "lgdt [cs:gdt_desc]", "movzx eax, word [ALN]", "mov ebx, [ALN + 2]"],
              [("eax", GDT_LIMIT), ("ebx", GDT_BASE)])


def f_lidt(lin, n):
    return mk(6, le(IDT_LIMIT, 2) + le(IDT_BASE, 4), ["cli", "mov esi, 0x%08X" % lin], ["lidt [esi]"],
              ["sidt [ALN]", "lidt [cs:idt_desc]", "sti", "movzx eax, word [ALN]", "mov ebx, [ALN + 2]"],
              [("eax", IDT_LIMIT), ("ebx", IDT_BASE)])


def f_pop(lin, n):
    v = r32()
    return mk(4, le(v, 4), esp_setup(lin), ["pop eax"], ["mov ebx, esp"] + ESP_FIN,
              [("eax", v), ("ebx", lin + 4)], esp=True)


def f_pop_m(lin, n):
    v = r32()
    return mk(4, le(v, 4), esp_setup(lin), ["pop dword [ALN]"], ["mov ebx, esp"] + ESP_FIN + ["mov eax, [ALN]"],
              [("eax", v), ("ebx", lin + 4)], esp=True)


def f_popfd(lin, n):
    v = 0x2 | (rnd.getrandbits(12) & FULL)
    return mk(4, le(v, 4), esp_setup(lin), ["popfd"], ["mov ebx, esp", "mov esp, [SAVESP]", "pushfd", "pop ecx",
                                                         "sti"],
              [("ecx", v, 0xFD5), ("ebx", lin + 4)], esp=True)


def f_popad(lin, n):
    vs = [r32() for _ in range(8)]                 # EDI ESI EBP (ESP) EBX EDX ECX EAX
    regs = ["edi", "esi", "ebp", None, "ebx", "edx", "ecx", "eax"]
    return mk(32, sum((le(v, 4) for v in vs), []), esp_setup(lin), ["popad"],
              ["mov [RES + 0x3C], esp"] + ESP_FIN,
              [(r, v) for r, v in zip(regs, vs) if r] + [("[RES + 0x3C]", lin + 32)], esp=True, pre_free=("edi",),
              post_free=())


def f_leave(lin, n):
    v = r32()
    return mk(4, le(v, 4), ["cli", "mov [SAVESP], esp", "mov ebp, 0x%08X" % lin], ["leave"],
              ["mov ebx, esp"] + ESP_FIN, [("ebp", v), ("ebx", lin + 4)], esp=True, pre_free=("edi",),
              post_free=("edi",))


def f_ret(lin, n):
    k = 8 + rnd.randrange(8)
    return mk(4, le(slot_off(k), 4), esp_setup(lin, ["mov ebx, .r%d" % n, "xor eax, eax"]), ["ret", ".r%d:" % n],
              ["mov ecx, esp"] + ESP_FIN, [("eax", slot_imm[k]), ("ecx", lin + 4)], esp=True)


def f_ret_imm(lin, n):
    k = 8 + rnd.randrange(8)
    return mk(4, le(slot_off(k), 4), esp_setup(lin, ["mov ebx, .r%d" % n, "xor eax, eax"]),
              ["ret 8", ".r%d:" % n], ["mov ecx, esp"] + ESP_FIN, [("eax", slot_imm[k]), ("ecx", lin + 12)],
              esp=True)


def f_iretd(lin, n):
    k = 8 + rnd.randrange(8)
    f0 = 0x2 | (rnd.getrandbits(12) & FULL)
    return mk(12, le(slot_off(k), 4) + le(0x0008, 4) + le(f0, 4),
              esp_setup(lin, ["mov ebx, .r%d" % n, "xor eax, eax"]), ["iretd", ".r%d:" % n],
              ["mov ecx, esp", "mov esp, [SAVESP]", "pushfd", "pop edx", "sti"],
              [("eax", slot_imm[k]), ("ecx", lin + 12), ("edx", f0, 0xFD5)], esp=True)


def f_pop_fs(lin, n):
    sel = rnd.choice([0x10, 0x28])
    return mk(4, le(sel | (r16() << 16), 4), esp_setup(lin), ["pop fs"],
              ["mov ebx, esp"] + ESP_FIN + ["mov ax, fs", "movzx eax, ax", "mov cx, 0x28", "mov fs, cx"],
              [("eax", sel), ("ebx", lin + 4)], esp=True)


def f_enter(lin, n):
    v = r32()
    return mk(4, le(v, 4), ["cli", "mov [SAVESP], esp", "mov esp, 0x%08X" % STK2, "mov ebp, 0x%08X" % (lin + 4)],
              ["enter 0, 2"], ["mov eax, [0x%08X]" % (STK2 - 8), "mov ebx, ebp", "mov ecx, esp"] + ESP_FIN,
              [("eax", v), ("ebx", STK2 - 4), ("ecx", STK2 - 12)], esp=True, pre_free=("edi",), post_free=("edi",))


def f_cmp_mi32(lin, n):
    v = r32()
    i = v if rnd.random() < 0.25 else r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin], ["cmp dword [esi], strict dword 0x%08X" % i],
              flags=(FULL, sub_f(v, i)[0]))


def f_cmp_mi8(lin, n):
    k = rnd.randint(-128, 127)
    v = (k & M32) if rnd.random() < 0.25 else r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin], ["cmp dword [esi], byte %d" % k],
              flags=(FULL, sub_f(v, k & M32)[0]))


def f_cmp_mr(lin, n):
    v = r32()
    x = v if rnd.random() < 0.25 else r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x], ["cmp [esi], eax"],
              flags=(FULL, sub_f(v, x)[0]))


def f_cmp_rm(lin, n):
    v = r32()
    x = v if rnd.random() < 0.25 else r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x], ["cmp eax, [esi]"],
              flags=(FULL, sub_f(x, v)[0]))


def f_test_mr(lin, n):
    v = r32()
    x = r32() if rnd.random() < 0.75 else (~v & M32)
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x], ["test [esi], eax"],
              flags=(LOGIC, logic_f(v & x)))


def f_test_mi(lin, n):
    v = r32()
    i = r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin], ["test dword [esi], 0x%08X" % i],
              flags=(LOGIC, logic_f(v & i)))


def alu(op):
    def f(lin, n):
        v, x = r32(), r32()
        body = ["%s eax, [esi]" % op]
        flags = None
        if op == "add":
            f0, r = add_f(x, v)
            flags = (FULL, f0)
        elif op == "sub":
            f0, r = sub_f(x, v)
            flags = (FULL, f0)
        elif op == "adc":
            f0, r = add_f(x, v, 32, 1)
            flags = (FULL, f0)
            body = ["stc"] + body
        elif op == "sbb":
            f0, r = sub_f(x, v, 32, 1)
            flags = (FULL, f0)
            body = ["stc"] + body
        elif op == "mov":
            r = v
        else:
            r = {"and": x & v, "or": x | v, "xor": x ^ v}[op]
            flags = (LOGIC, logic_f(r))
        return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x], body, [], [("eax", r)],
                  flags=flags)
    f.__name__ = "f_%s_rm" % op
    return f


def f_imul_rm(lin, n):
    v, x = r32(), r32()
    p = sx(x, 32) * sx(v, 32)
    lo = p & M32
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x], ["imul eax, [esi]"], [],
              [("eax", lo)], flags=(0x801, 0x801 if p != sx(lo, 32) else 0))


def f_imul_rmi(lin, n):
    v = r32()
    if rnd.random() < 0.5:
        i = r32()
        body = ["imul ecx, [esi], strict dword 0x%08X" % i]
    else:
        k = rnd.randint(-128, 127)
        i = k & M32
        body = ["imul ecx, [esi], byte %d" % k]
    p = sx(v, 32) * sx(i, 32)
    lo = p & M32
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin], body, [], [("ecx", lo)],
              flags=(0x801, 0x801 if p != sx(lo, 32) else 0))


def f_mul_m(lin, n):
    v, x = r32(), r32()
    p = x * v
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x], ["mul dword [esi]"], [],
              [("eax", p & M32), ("edx", p >> 32)], flags=(0x801, 0x801 if p >> 32 else 0))


def f_imul_m(lin, n):
    v, x = r32(), r32()
    p = sx(x, 32) * sx(v, 32)
    lo = p & M32
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x], ["imul dword [esi]"], [],
              [("eax", lo), ("edx", (p >> 32) & M32)], flags=(0x801, 0x801 if p != sx(lo, 32) else 0))


def f_div_m(lin, n):
    v = r32() or 1
    x = r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x, "xor edx, edx"],
              ["div dword [esi]"], [], [("eax", x // v), ("edx", x % v)])


def f_idiv_m(lin, n):
    v, x = r32(), r32()
    if sx(v, 32) == 0:
        v = 3
    if sx(x, 32) == -(1 << 31) and sx(v, 32) == -1:
        x = 5
    a, b = sx(x, 32), sx(v, 32)
    q = abs(a) // abs(b)
    if (a < 0) != (b < 0):
        q = -q
    r = a - q * b
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x, "cdq"], ["idiv dword [esi]"], [],
              [("eax", q & M32), ("edx", r & M32)])


def f_bsf(lin, n):
    v = r32() or 0x80
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin], ["bsf ecx, [esi]"], [],
              [("ecx", (v & -v).bit_length() - 1)], flags=(0x40, 0))


def f_bsr(lin, n):
    v = r32() or 0x80
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin], ["bsr ecx, [esi]"], [], [("ecx", v.bit_length() - 1)],
              flags=(0x40, 0))


def f_bt_mr(lin, n):
    v = r32()
    b = rnd.randrange(32)
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin, "mov eax, %d" % b], ["bt [esi], eax"],
              flags=(0x1, (v >> b) & 1))


def f_bt_mi(lin, n):
    v = r32()
    b = rnd.randrange(32)
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin], ["bt dword [esi], %d" % b], flags=(0x1, (v >> b) & 1))


def f_fld32(lin, n):
    v = (rnd.getrandbits(1) << 31) | (rnd.randint(1, 254) << 23) | rnd.getrandbits(23)
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin], ["fld dword [esi]"], ["fstp dword [ALN]", "mov eax, [ALN]"],
              [("eax", v)])


def f_fild32(lin, n):
    v = r32()
    return mk(4, le(v, 4), ["mov esi, 0x%08X" % lin], ["fild dword [esi]"],
              ["fistp dword [ALN]", "mov eax, [ALN]"], [("eax", v)])


FORMS = [f_push, f_push_disp, f_push_fs, f_call, f_jmp, f_callfar, f_jmpfar, f_lodsd, f_rep_lodsd, f_lods_fs,
         f_movsd, f_rep_movsd, f_cmpsd, f_repe_cmpsd, f_scasd, f_repne_scasd, f_outsd, f_bound,
         lxs("lfs", [0x10, 0x28], 0x28), lxs("lgs", [0x10, 0x20, 0x28], 0x20), lxs("les", [0x10, 0x28], 0x10),
         lxs("lds", [0x10], None), f_lss, f_lgdt, f_lidt, f_pop, f_pop_m, f_popfd, f_popad, f_leave, f_ret,
         f_ret_imm, f_iretd, f_pop_fs, f_enter, f_cmp_mi32, f_cmp_mi8, f_cmp_mr, f_cmp_rm, f_test_mr, f_test_mi,
         alu("add"), alu("sub"), alu("adc"), alu("sbb"), alu("and"), alu("or"), alu("xor"), alu("mov"),
         f_imul_rm, f_imul_rmi, f_mul_m, f_imul_m, f_div_m, f_idiv_m, f_bsf, f_bsr, f_bt_mr, f_bt_mi, f_fld32,
         f_fild32]


# --- word forms -------------------------------------------------------------------------------------------------
def g_push(lin, n):
    v = r16()
    return mk(2, le(v, 2), ["mov esi, 0x%08X" % lin, "xor eax, eax"], ["push word [esi]"], ["pop ax"],
              [("eax", v)], cs=2)


def g_lodsw(lin, n):
    v = r16()
    return mk(2, le(v, 2), ["mov esi, 0x%08X" % lin, "xor eax, eax"], ["lodsw"], [],
              [("eax", v), ("esi", lin + 2)], cs=2)


def g_scasw(lin, n):
    v = r16()
    a = v if rnd.random() < 0.3 else r16()
    return mk(2, le(v, 2), ["mov edi, 0x%08X" % lin, "mov eax, 0x%08X" % (a | (r16() << 16))], ["scasw"], [],
              [("edi", lin + 2)], flags=(FULL, sub_f(a, v, 16)[0]), cs=2, pre_free=("ebp", "ecx"),
              post_free=("ebp", "ecx"))


def g_cmpsw(lin, n):
    a = r16()
    b = a if rnd.random() < 0.3 else r16()
    d = dst()
    return mk(2, le(a, 2), ["mov esi, 0x%08X" % lin, "mov edi, 0x%08X" % d], ["cmpsw"], [],
              [("esi", lin + 2), ("edi", d + 2)], flags=(FULL, sub_f(a, b, 16)[0]), cs=2, xwin=[(d, le(b, 2), 2)],
              pre_free=MOVS_FREE, post_free=MOVS_FREE)


def g_movzx(lin, n):
    v = r16()
    return mk(2, le(v, 2), ["mov esi, 0x%08X" % lin], ["movzx eax, word [esi]"], [], [("eax", v)], cs=2)


def g_movsx(lin, n):
    v = r16()
    return mk(2, le(v, 2), ["mov esi, 0x%08X" % lin], ["movsx eax, word [esi]"], [], [("eax", sx(v, 16) & M32)],
              cs=2)


def g_add(lin, n):
    v, x = r16(), r32()
    f0, r = add_f(x & 0xFFFF, v, 16)
    return mk(2, le(v, 2), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x], ["add ax, [esi]"], [],
              [("eax", (x & 0xFFFF0000) | r)], flags=(FULL, f0), cs=2)


def g_cmp_mi(lin, n):
    v = r16()
    i = v if rnd.random() < 0.25 else r16()
    return mk(2, le(v, 2), ["mov esi, 0x%08X" % lin], ["cmp word [esi], strict word 0x%04X" % i],
              flags=(FULL, sub_f(v, i, 16)[0]), cs=2)


def g_test_mr(lin, n):
    v, x = r16(), r32()
    return mk(2, le(v, 2), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x], ["test [esi], ax"],
              flags=(LOGIC, logic_f(v & x, 16)), cs=2)


def movseg(sreg, sels, restore):
    def f(lin, n):
        sel = rnd.choice(sels)
        return mk(2, le(sel, 2), ["mov esi, 0x%08X" % lin], ["mov %s, [esi]" % sreg],
                  ["mov ax, %s" % sreg, "movzx eax, ax", "mov cx, 0x%X" % restore, "mov %s, cx" % sreg],
                  [("eax", sel)], cs=2)
    f.__name__ = "g_mov_" + sreg
    return f


LSLV = {0x08: 0xFFFFFFFF, 0x10: 0xFFFFFFFF, 0x20: 0x0007E802, 0x28: 0xFFFFFFFF}
LARV = {0x08: 0x00C09B00, 0x10: 0x00C09300, 0x20: 0x00409300, 0x28: 0x00C09300}


def g_lsl(lin, n):
    sel = rnd.choice(sorted(LSLV))
    return mk(2, le(sel, 2), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % r32()], ["lsl eax, [esi]"], [],
              [("eax", LSLV[sel])], flags=(0x40, 0x40), cs=2)


def g_lar(lin, n):
    sel = rnd.choice(sorted(LARV))
    return mk(2, le(sel, 2), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % r32()], ["lar eax, [esi]"], [],
              [("eax", LARV[sel], 0x00F0FF00)], flags=(0x40, 0x40), cs=2)


def g_pop(lin, n):
    v = r16()
    return mk(2, le(v, 2), esp_setup(lin, ["xor eax, eax"]), ["pop ax"], ["mov ebx, esp"] + ESP_FIN,
              [("eax", v), ("ebx", lin + 2)], cs=2, esp=True)


def g_bound(lin, n):
    lo = rnd.randint(-20000, 20000)
    hi = lo + rnd.randint(0, 10000)
    inside = rnd.random() < 0.5
    x = rnd.randint(lo, hi) if inside else rnd.choice([lo - 1 - rnd.randint(0, 99), hi + 1 + rnd.randint(0, 99)])
    xx = (x & 0xFFFF) | (r16() << 16)
    return mk(4, le(lo & 0xFFFF, 2) + le(hi & 0xFFFF, 2),
              ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % xx, "mov dword [RESUME], .r%d" % n, "mov ebx, [BRN]"],
              ["bound ax, [esi]", ".r%d:" % n], ["mov ecx, [BRN]", "sub ecx, ebx"],
              [("ecx", 0 if inside else 1), ("eax", xx)], cs=2)


def g_lfs(lin, n):
    off, y = r16(), r32()
    sel = rnd.choice([0x10, 0x28])
    return mk(4, le(off, 2) + le(sel, 2), ["mov esi, 0x%08X" % lin, "mov ebx, 0x%08X" % y], ["lfs bx, [esi]"],
              ["mov ax, fs", "movzx eax, ax", "mov cx, 0x28", "mov fs, cx"],
              [("ebx", (y & 0xFFFF0000) | off), ("eax", sel)], cs=2)


def g_mul(lin, n):
    v, x, y = r16(), r32(), r32()
    p = (x & 0xFFFF) * v
    return mk(2, le(v, 2), ["mov esi, 0x%08X" % lin, "mov eax, 0x%08X" % x, "mov edx, 0x%08X" % y],
              ["mul word [esi]"], [], [("eax", (x & 0xFFFF0000) | (p & 0xFFFF)), ("edx", (y & 0xFFFF0000) | (p >> 16))],
              flags=(0x801, 0x801 if p >> 16 else 0), cs=2)


def g_fild(lin, n):
    v = r16()
    return mk(2, le(v, 2), ["mov esi, 0x%08X" % lin], ["fild word [esi]"],
              ["fistp word [ALN]", "movzx eax, word [ALN]"], [("eax", v)], cs=2)


def g_outsw(lin, n):
    v = r16()
    return mk(2, le(v, 2), ["mov esi, 0x%08X" % lin, "mov dx, DATA_PORT"], ["outsw"], [], [("esi", lin + 2)], cs=2)


WFORMS = [g_push, g_lodsw, g_scasw, g_cmpsw, g_movzx, g_movsx, g_add, g_cmp_mi, g_test_mr,
          movseg("es", [0x10, 0x28], 0x10), movseg("fs", [0x10, 0x28], 0x28), g_lsl, g_lar, g_pop, g_bound, g_lfs,
          g_mul, g_fild, g_outsw]

PRES = ["none", "line1", "line2", "invlpg", "stOp", "stAB", "stBA", "rmw", "ld", "ucrd"]
POSTS = ["none", "first", "next", "cross", "lastb", "ucrd", "storeb", "store1", "stA"]


def check(form, p, st, pre, gap, post):
    n = new_check()
    lin = BUF + p
    f = form(lin, n)
    span, cs, req = f["span"], f["cs"], f["req"]
    sz = "dword" if cs == 4 else "word"
    m = (1 << (8 * cs)) - 1
    R = f["pre_free"][0] if f["pre_free"] else None
    if pre in ("line1", "line2", "ld", "ucrd") and R is None:
        pre = "invlpg"
    if pre == "ucrd" and f["esp"]:
        pre = "ld"
    P = f["post_free"][0] if f["post_free"] else None
    if post in ("first", "next", "cross", "lastb", "ucrd") and P is None:
        post = {"first": "storeb", "next": "store1", "cross": "stA", "lastb": "storeb", "ucrd": "store1"}[post]
    if post == "ucrd" and f["esp"]:
        post = "cross"
    w("; %d: %s at %Xh, state %s, before %s, gap %d, after %s" % (n, form.__name__[2:], p, st, pre, gap, post))
    want = {lin + k: req[k] for k in range(span)}
    if pre in ("stOp", "stAB", "stBA", "rmw"):
        for k in range(cs):
            want[lin + k] = rnd.getrandbits(8)
        if all(want[lin + k] == req[k] for k in range(cs)):
            want[lin] = req[0] ^ 0x5A
    covers = [fill_cover(lin, max(lin + span, lin + 5), want)]
    for a0, bs, nb in f["xwin"]:
        covers.append(fill_cover(a0, a0 + nb, {a0 + k: bs[k] for k in range(nb)} if bs else {}))
    state_prep(lin, cs, span, st)
    for s in f["setup"]:
        w("    " + s)
    new = val(req[:cs])
    if pre == "line1":
        w("    movzx %s, byte [0x%08X]" % (R, lin & ~0xF))
    elif pre == "line2":
        w("    movzx %s, byte [0x%08X]" % (R, (lin + cs - 1) & ~0xF))
    elif pre == "invlpg":
        w("    invlpg [0x%08X]" % lin)
    elif pre == "ld":
        if cs == 4:
            w("    mov %s, [0x%08X]" % (R, lin))
        else:
            w("    movzx %s, word [0x%08X]" % (R, lin))
    elif pre == "ucrd":
        w("    push %s [0x%08X]" % (sz, lin))
        w("    pop %s" % (R if cs == 4 else R16[R]))
    elif pre == "stOp":
        w("    mov %s [0x%08X], 0x%X" % (sz, lin, new))
        put(lin, new, cs)
    elif pre in ("stAB", "stBA"):
        ds = sorted({lin & ~3, (lin + cs - 1) & ~3})
        if pre == "stBA":
            ds.reverse()
        for d in ds:
            v = 0
            for k in range(4):
                a = d + k
                v |= (req[a - lin] if lin <= a < lin + cs else mem[a]) << (8 * k)
            w("    mov dword [0x%08X], 0x%08X" % (d, v))
            put(d, v, 4)
    elif pre == "rmw":
        old = get_int(lin, cs)
        w("    add %s [0x%08X], 0x%X" % (sz, lin, (new - old) & m))
        put(lin, new, cs)
    for s in f["body"]:
        w("    " + s)
    if f["eff"]:
        f["eff"]()
    for g in range(gap):
        w("    nop")
    d0 = lin & ~3
    pchk = None
    if post == "first":
        w("    mov %s, [0x%08X]" % (P, d0))
        pchk = val_expr(d0, 4)
    elif post == "next":
        w("    mov %s, [0x%08X]" % (P, d0 + 4))
        pchk = val_expr(d0 + 4, 4)
    elif post == "cross":
        if cs == 4:
            w("    mov %s, [0x%08X]" % (P, lin))
            pchk = val_expr(lin, 4)
        else:
            w("    movzx %s, word [0x%08X]" % (P, lin))
            pchk = val_expr(lin, 2)
    elif post == "lastb":
        w("    movzx %s, byte [0x%08X]" % (P, lin + cs - 1))
        pchk = val_expr(lin + cs - 1, 1)
    elif post == "ucrd":
        w("    push dword [0x%08X]" % (lin + 1))
        w("    pop %s" % P)
        pchk = val_expr(lin + 1, 4)
    elif post == "storeb":
        v = rnd.getrandbits(8)
        w("    mov byte [0x%08X], 0x%02X" % (lin + cs - 1, v))
        put(lin + cs - 1, v, 1)
    elif post == "store1":
        v = r32()
        w("    mov dword [0x%08X], 0x%08X" % (lin + 1, v))
        put(lin + 1, v, 4)
    elif post == "stA":
        v = r32()
        w("    mov dword [0x%08X], 0x%08X" % (d0, v))
        put(d0, v, 4)
    if pchk is not None:
        w("    mov [RES + 0x44], %s" % P)
    if f["flags"] is not None:
        w("    pushfd")
        w("    pop dword [RES + 0x40]")
    for s in f["fin"]:
        w("    " + s)
    emit_results(n, f["res"], f["flags"], pchk)
    for c0, c1 in covers:
        window_check(c0, c1, n)
    bad_ok(n)


def states_for(p, cs):
    lin = BUF + p
    return ("c", "a", "b", "h") if (lin & ~0xF) != ((lin + cs - 1) & ~0xF) else ("c", "h")


def b_check(kind, p1, p2, st):
    n = new_check()
    l1, l2 = BUF + p1, BB + p2
    v1, v2 = r32(), r32()
    w("; B %d: %s at %Xh and %Xh, state %s" % (n, kind, l1, l2, st))
    covers = [fill_cover(l1, l1 + 5, {l1 + k: b for k, b in enumerate(le(v1, 4))}),
              fill_cover(l2, l2 + 5, {l2 + k: b for k, b in enumerate(le(v2, 4))})]
    if st == "h":
        for l in sorted({l1 & ~0xF, (l1 + 3) & ~0xF, l2 & ~0xF, (l2 + 3) & ~0xF}):
            w("    mov cl, [0x%08X]" % l)
    else:
        w("    wbinvd")
        if st == "m":
            for l in sorted({l1 & ~0xF, (l1 + 3) & ~0xF}):
                w("    mov cl, [0x%08X]" % l)
    w("    mov esi, 0x%08X" % l1)
    w("    mov edi, 0x%08X" % l2)
    if kind == "push-push":
        body = ["push dword [esi]", "push dword [edi]", "pop ecx", "pop ebx"]
        res = [("ebx", v1), ("ecx", v2)]
    elif kind == "push-load":
        body = ["push dword [esi]", "mov ecx, [edi]", "pop ebx"]
        res = [("ebx", v1), ("ecx", v2)]
    elif kind == "lods-push":
        body = ["lodsd", "push dword [edi]", "pop ecx"]
        res = [("eax", v1), ("ecx", v2)]
    else:                                          # push-store
        v = r32()
        body = ["push dword [esi]", "mov dword [edi], 0x%08X" % v, "pop ebx"]
        put(l2, v, 4)
        res = [("ebx", v1)]
    for s in body:
        w("    " + s)
    emit_results(n, res, None, None)
    for c0, c1 in covers:
        window_check(c0, c1, n)
    bad_ok(n)


def l_check(kind, off, s, faults, st):
    n = new_check()
    v = rnd.getrandbits(8 * s)
    w("; L %d: %s %s at GS:%Xh, state %s, %s" % (n, kind, "dword" if s == 4 else "word", off, st,
                                                  "#GP" if faults else "no fault"))
    covers = [fill_cover(off, off + s, {off + k: b for k, b in enumerate(le(v, s))})]
    state_prep(off, s, s, st)
    w("    mov dword [RESUME], .r%d" % n)
    w("    mov ebx, [GPN]")
    if kind == "push":
        w("    mov ecx, esp")
        w("    push %s [gs:0x%X]" % ("dword" if s == 4 else "word", off))
        w(".r%d:" % n)
        w("    mov edx, ecx")
        w("    sub edx, esp")
        w("    mov edi, [esp]")
        w("    mov esp, ecx")
        w("    mov eax, [GPN]")
        w("    sub eax, ebx")
        res = [("eax", int(faults)), ("edx", 0 if faults else s)]
        if not faults:
            res.append(("edi", v, (1 << (8 * s)) - 1))
    else:
        x = r32()
        w("    mov esi, 0x%X" % off)
        w("    mov eax, 0x%08X" % x)
        w("    gs %s" % ("lodsd" if s == 4 else "lodsw"))
        w(".r%d:" % n)
        w("    mov ecx, [GPN]")
        w("    sub ecx, ebx")
        got = x if faults else (v if s == 4 else (x & 0xFFFF0000) | v)
        res = [("ecx", int(faults)), ("eax", got), ("esi", off if faults else off + s)]
    emit_results(n, res, None, None)
    for c0, c1 in covers:
        window_check(c0, c1, n)
    bad_ok(n)


# ---------------------------------------------------------------------------------------------------------------
w("; %s.asm - generated by gen_p2i_xucrd.py (P2i Lab, xucrd): see the generator's text." % NAME)
w("BITS 32")
w("ORG 0")
w("STATUS_PORT equ 0xE0")
w("DATA_PORT   equ 0xE4")
for k, v in (("BUF", BUF), ("CODE2", CODE2), ("ALN", ALN), ("RES", RES), ("ERRS", ERRS), ("GPN", GPN),
             ("RESUME", RESUME), ("SAVESP", SAVESP), ("BRN", BRN)):
    w("%-11s equ 0x%08X" % (k, v))
w("")
w("gdt:                                      ; at the image's offset 0 (LGDT's operand: base 00010000h)")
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
w("    times 0x%X - ($ - $$) db 0           ; the IDT at offset %Xh (LIDT's operand)" % (IDT_OFF, IDT_OFF))
w("idt:")
for v in range(0x21):
    h = {5: "br_handler", 13: "gp_handler", 0x20: "irq_handler"}.get(v, "bad_handler")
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
w("; #BR (BOUND): count it, go on at RESUME")
w("br_handler:")
w("    push eax")
w("    mov eax, [RESUME]")
w("    mov [esp + 4], eax")
w("    pop eax")
w("    inc dword [BRN]")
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
w("; the routines in CODE2")
for k in range(24):
    tail = [0xC3] if k < 8 else ([0xFF, 0xE3] if k < 16 else [0xCB])
    bs = [0xB8] + le(slot_imm[k], 4) + tail
    bs += [0xCC] * (16 - len(bs))
    for j in range(4):
        w("    mov dword [0x%08X], 0x%08X" % (CODE2 + 16 * k + 4 * j, val(bs[4 * j:4 * j + 4])))
w("    sti")

ci = 0
for fi, form in enumerate(FORMS):
    places = ([CROSS_IN[(fi + j) % 4] for j in range(3)] + [CROSS_LINE[(fi + j) % 4] for j in range(3)] +
              [NEAR_END[fi % 3], CROSS_PAGE[fi % 3], CTRL[fi % 2]])
    for p in places:
        for st in states_for(p, 4):
            ci += 1
            check(form, p, st, PRES[ci % len(PRES)], [0, 0, 1, 2][(ci // 5) % 4], POSTS[(ci // 3) % len(POSTS)])
for fi, form in enumerate(WFORMS):
    for p in WPLACES:
        for st in states_for(p, 2):
            ci += 1
            check(form, p, st, PRES[ci % len(PRES)], [0, 0, 1, 2][(ci // 5) % 4], POSTS[(ci // 3) % len(POSTS)])
BKINDS = ["push-push", "push-load", "lods-push", "push-store"]
for i, p1 in enumerate(CROSS_IN + CROSS_LINE):
    p2 = (CROSS_LINE + CROSS_IN)[(3 * i + 1) % 8]
    for si, st in enumerate(("h", "c", "m")):
        for kind in BKINDS:
            b_check(kind, p1, p2, st)
LIMS = [(GS_LIMIT - 3, 4, False), (GS_LIMIT - 4, 4, False), (GS_LIMIT - 1, 4, True), (GS_LIMIT + 1, 2, True),
        (GS_LIMIT - 2, 4, True), (GS_LIMIT - 1, 2, False), (GS_LIMIT - 3, 2, False), (GS_LIMIT - 5, 2, False)]
for st in ("c", "h"):
    for off, s, faults in LIMS:
        for kind in ("push", "lods"):
            l_check(kind, off, s, faults, st)

w("; the end: the error count, the #GP and #BR counts, the status")
w("    mov eax, [ERRS]")
w("    mov dx, DATA_PORT")
w("    out dx, eax")
w("    mov eax, [GPN]")
w("    out dx, eax")
w("    mov eax, [BRN]")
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
print("%s: %d checks, %d lines" % (NAME, nchk[0], len(lines)))
