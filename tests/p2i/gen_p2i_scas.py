#!/usr/bin/env python3
"""gen_p2i_scas.py: writes the directed bench programs of edit_r1_scas (REP SCAS in six words
per element): p2i_scas_rm, _pm, _pf, _pflat, _intr (.asm + .json) beside this script.

Every program sends groups of four 32-bit words to port E4 and compares each word with the value
of the model below (REP SCAS as the Intel486 manual describes it: one element per iteration,
compare accumulator - ES:[eDI] with the CMP flags, eDI +/- size and eCX - 1 in the address size,
REPE stops on ZF = 0 and REPNE on ZF = 1; a #GP / #PF of an element's read leaves eCX, eDI and
the flags of the elements before; a data breakpoint traps after the element's iteration, EIP at
the instruction when it goes on, after it when it ends). Mismatches are counted, the last group
is {FFFF, mismatches, 0, 0}, then 01 (none) or FF goes to port E0. Words the model does not know
(RF in a pushed EFLAGS) are sent but not compared. The base core and the changed core must send
the same words; the total cycles show the saving.
Run: python3 -I gen_p2i_scas.py (writes the files; no simulation)."""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
FLM = 0x8D5                        # OF SF ZF AF PF CF
STATUS_PORT = 0xE0
DATA_PORT = 0xE4

# accumulator, equal value V, near miss W (top bit differs), W2 (bit 0 differs), per size
VALS = {
    1: (0x7E7E7E5A, 0x5A, 0xDA, 0x5B),
    2: (0x7E7E3C5A, 0x3C5A, 0xBC5A, 0x3C5B),
    4: (0x11223C5A, 0x11223C5A, 0x91223C5A, 0x11223C5B),
}
PRE = 0x897                        # CF PF AF SF OF set, ZF clear: the flags before each scan


# ---------------------------------------------------------------------------------------------
# model
# ---------------------------------------------------------------------------------------------
def cmp_flags(a, b, size):
    bits = 8 * size
    m = (1 << bits) - 1
    a &= m
    b &= m
    r = (a - b) & m
    cf = 1 if a < b else 0
    zf = 1 if r == 0 else 0
    sf = (r >> (bits - 1)) & 1
    of = (((a ^ b) & (a ^ r)) >> (bits - 1)) & 1
    af = ((a ^ b ^ r) >> 4) & 1
    pf = 1 if bin(r & 0xFF).count("1") % 2 == 0 else 0
    return cf | (pf << 2) | (af << 4) | (zf << 6) | (sf << 7) | (of << 11)


def bp_range(addr, length):
    """DR7 LEN 00 / 01 / 11 -> the covered linear bytes."""
    n = {0: 1, 1: 2, 3: 4}[length]
    lo = addr & ~(n - 1)
    return lo, lo + n - 1


def model(c, mem, seg, present=None, bp=None):
    """REP SCAS from c (acc, ecx, edi, flags, size, a32, df, repe) on mem (linear -> byte).
    seg: dict(base, limit, null). present: set of present page numbers (the #PF handler adds
    the page and the instruction restarts). bp: (lo, hi) linear range of an armed data
    breakpoint (the #DB handler disarms it). Returns the events in order:
    ('gp', ecx, edi, fl), ('pf', ecx, edi, fl, cr2), ('db', ecx, edi, fl, goes_on),
    ('end', ecx, edi, fl)."""
    am = 0xFFFFFFFF if c["a32"] else 0xFFFF
    size = c["size"]
    step = -size if c["df"] else size
    ecx, edi, fl = c["ecx"], c["edi"], c["flags"]
    ev = []
    armed = bp is not None
    while True:
        n = ecx & am
        if n == 0:
            ev.append(("end", ecx, edi, fl))
            return ev
        off = edi & am
        if seg.get("null") or off > seg["limit"] or off + size - 1 > seg["limit"]:
            ev.append(("gp", ecx, edi, fl))
            return ev
        lin = (seg["base"] + off) & 0xFFFFFFFF
        if present is not None:
            miss = [lin + i for i in range(size) if ((lin + i) >> 12) not in present]
            if miss:
                ev.append(("pf", ecx, edi, fl, miss[0]))
                present.add(miss[0] >> 12)
                continue
        val = 0
        for i in range(size):
            val |= mem.get((lin + i) & 0xFFFFFFFF, 0) << (8 * i)
        fl = (fl & ~FLM) | cmp_flags(c["acc"], val, size)
        edi = (edi & ~am) | ((off + step) & am)
        ecx = (ecx & ~am) | ((n - 1) & am)
        zf = (fl >> 6) & 1
        goes_on = ((ecx & am) != 0) and (zf == 1 if c["repe"] else zf == 0)
        if armed and lin <= bp[1] and lin + size - 1 >= bp[0]:
            armed = False
            ev.append(("db", ecx, edi, fl, goes_on))
        if not goes_on:
            ev.append(("end", ecx, edi, fl))
            return ev


def elements(start, count, size, a32, df, term, fill, tval, limit):
    """The element writes of a case: positions -1 .. count (guards hold the stopping value),
    as {offset: byte}; elements outside the segment (or wrapping inside an element) are left
    out. Offsets in the address size."""
    am = 0xFFFFFFFF if a32 else 0xFFFF
    step = -size if df else size
    out = {}
    for p in range(-1, count + 1):
        off = (start + p * step) & am
        if off > limit or off + size - 1 > limit or off + size - 1 > am:
            continue
        v = tval if (p == term or p in (-1, count)) else fill
        for i in range(size):
            out[off + i] = (v >> (8 * i)) & 0xFF
    return out


def runs(bytemap, split=None):
    """Consecutive runs [(start, [bytes])] of an {address: byte} map; split(a) True starts a run."""
    res = []
    for a in sorted(bytemap):
        if res and a == res[-1][0] + len(res[-1][1]) and not (split and split(a)):
            res[-1][1].append(bytemap[a])
        else:
            res.append((a, [bytemap[a]]))
    return res


# ---------------------------------------------------------------------------------------------
# assembly helpers
# ---------------------------------------------------------------------------------------------
class Prog:
    def __init__(self):
        self.code = []
        self.data = []
        self.n = 0

    def c(self, *lines):
        self.code.extend(lines)

    def d(self, *lines):
        self.data.extend(lines)

    def rec(self, label, words, mask=0xF):
        vals = ", ".join(w if isinstance(w, str) else "0x%08X" % (w & 0xFFFFFFFF) for w in words)
        self.d("%s: dd %s" % (label, vals), "    dw 0x%X" % mask)

    def blob(self, label, data):
        self.d("%s:" % label)
        for i in range(0, len(data), 16):
            self.d("    db " + ", ".join("0x%02X" % b for b in data[i:i + 16]))


def stub_bytes(rep, size, a32, code32):
    b = []
    if code32:
        if size == 2:
            b.append(0x66)
        if not a32:
            b.append(0x67)
    else:
        if size == 4:
            b.append(0x66)
        if a32:
            b.append(0x67)
    b.append(0xF3 if rep == "e" else 0xF2)
    b.append(0xAE if size == 1 else 0xAF)
    return b


FORMS = [(rep, size, a32) for rep in ("ne", "e") for size in (1, 2, 4) for a32 in (False, True)]


def stub_name(rep, size, a32):
    return "f_%s%d_%s" % (rep, size, "a32" if a32 else "a16")


def stubs(p, code32):
    p.d("; the twelve REP SCAS forms (66 / 67 prefixes, then F2 / F3), each followed by RET")
    for rep, size, a32 in FORMS:
        nm = stub_name(rep, size, a32)
        p.d("%s:" % nm, "    db " + ", ".join("0x%02X" % b for b in stub_bytes(rep, size, a32, code32)),
            "%s_e:" % nm, "    ret")


EMIT16 = """
; emit_cmp: EBP, ECX, EDI, EBX to port E4; each compared with the record at SI (four dwords and
; a word whose bits 0-3 say which words are compared); a difference counts in [mism].
emit_cmp:
    push eax
    push dx
    mov dx, DATA_PORT
    mov eax, ebp
    out dx, eax
    test byte [si+16], 1
    jz .w1
    cmp eax, [si]
    je .w1
    inc word [mism]
.w1:
    mov eax, ecx
    out dx, eax
    test byte [si+16], 2
    jz .w2
    cmp eax, [si+4]
    je .w2
    inc word [mism]
.w2:
    mov eax, edi
    out dx, eax
    test byte [si+16], 4
    jz .w3
    cmp eax, [si+8]
    je .w3
    inc word [mism]
.w3:
    mov eax, ebx
    out dx, eax
    test byte [si+16], 8
    jz .w4
    cmp eax, [si+12]
    je .w4
    inc word [mism]
.w4:
    pop dx
    pop eax
    ret
"""

EMIT32 = """
; emit_cmp: EBP, ECX, EDI, EBX to port E4; each compared with the record at ESI (four dwords and
; a word whose bits 0-3 say which words are compared); a difference counts in [mism].
emit_cmp:
    push eax
    push edx
    mov dx, DATA_PORT
    mov eax, ebp
    out dx, eax
    test byte [esi+16], 1
    jz .w1
    cmp eax, [esi]
    je .w1
    inc dword [mism]
.w1:
    mov eax, ecx
    out dx, eax
    test byte [esi+16], 2
    jz .w2
    cmp eax, [esi+4]
    je .w2
    inc dword [mism]
.w2:
    mov eax, edi
    out dx, eax
    test byte [esi+16], 4
    jz .w3
    cmp eax, [esi+8]
    je .w3
    inc dword [mism]
.w3:
    mov eax, ebx
    out dx, eax
    test byte [esi+16], 8
    jz .w4
    cmp eax, [esi+12]
    je .w4
    inc dword [mism]
.w4:
    pop edx
    pop eax
    ret
"""

FINISH32 = """
; the end: {FFFF, mismatches, 0, 0}, then the status
finish:
    cli
    mov ebp, 0xFFFF
    mov ecx, [mism]
    xor edi, edi
    xor ebx, ebx
    mov esi, e_end
    call emit_cmp
    cmp dword [mism], 0
    jne .bad
    mov al, 0x01
    out STATUS_PORT, al
    hlt
.bad:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

; an unexpected exception or interrupt: DEAD00vv to port E4, then FF
unexp:
    mov dx, DATA_PORT
    or eax, 0xDEAD0000
    out dx, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
"""


def idt32(p, handlers, nvec):
    """IDT of nvec 32-bit interrupt gates (selector 08); vectors not in handlers go to ex_vv."""
    p.d("align 8", "idt:")
    for v in range(nvec):
        h = handlers.get(v, "ex_%02x" % v)
        p.d("    dw %s, 0x0008, 0x8E00, 0x0000   ; vector %02Xh" % (h, v))
    p.d("idt_end:", "idt_desc:", "    dw idt_end - idt - 1", "    dd idt + 0x00010000")
    for v in range(nvec):
        if v not in handlers:
            p.c("ex_%02x:" % v, "    mov eax, 0x%02X" % v, "    jmp unexp")


def header(name, lines):
    out = ["; %s.asm (written by gen_p2i_scas.py; edit_r1_scas, REP SCAS in six words per element)" % name]
    out += ["; " + l if l else ";" for l in lines]
    out += ["; Results: groups of four words to port E4 (compared with the model of the generator),",
            "; last {FFFF, mismatches, 0, 0}; then 01 (no mismatch) or FF to port E0.", ""]
    return out


def write(name, prog_lines, cfg):
    with open(os.path.join(HERE, name + ".asm"), "w", newline="\n") as f:
        f.write("\n".join(prog_lines) + "\n")
    with open(os.path.join(HERE, name + ".json"), "w", newline="\n") as f:
        f.write(json.dumps(cfg, indent=2) + "\n")


def desc(c):
    return "%s SCAS%s a%d DF=%d ECX=%08X EDI=%08X" % (
        "REPE" if c["repe"] else "REPNE", {1: "B", 2: "W", 4: "D"}[c["size"]],
        32 if c["a32"] else 16, c["df"], c["ecx"], c["edi"])


def make_case(rep, size, a32, df, start, count, term, upper=True, ecx=None, edi_hi=None):
    acc, v, w, w2 = VALS[size]
    repe = rep == "e"
    fill, tval = (v, w2) if repe else (w, v)
    if ecx is None:
        ecx = count | (0 if a32 or not upper else 0xA5A50000)
    hi = 0 if a32 else (0x5A5A0000 if edi_hi is None else edi_hi)
    return dict(rep=rep, repe=repe, size=size, a32=a32, df=df, acc=acc, ecx=ecx,
                edi=hi | start, flags=PRE | (df << 10), start=start, count=count, term=term,
                fill=fill, tval=tval)


# ---------------------------------------------------------------------------------------------
# p2i_scas_rm: real mode
# ---------------------------------------------------------------------------------------------
RM_SCEN = [  # name, count, stop position, misaligned start
    ("count 0", 0, None, 0), ("1, stops", 1, 0, 0), ("1, runs out", 1, None, 0),
    ("5, stops at 2", 5, 2, 0), ("6, runs out", 6, None, 0), ("7, stops at the last", 7, 6, 0),
    ("40, runs out", 40, None, 0), ("5 misaligned, stops at 3", 5, 3, 1)]


def gen_rm():
    name = "p2i_scas_rm"
    p = Prog()
    mem = {}
    cases = []
    for rep, size, a32 in FORMS:
        for df in (0, 1):
            for si_, (sname, count, term, mis) in enumerate(RM_SCEN):
                block = 0x0400 + si_ * 0x100
                start = block + (0xE0 if df else 0x10) + mis
                c = make_case(rep, size, a32, df, start, count, term)
                c.update(seg=0x3000, gp=False, what=sname)
                cases.append(c)
    # DI wrapping at FFFF (16-bit addresses), ES = 4000h
    for rep in ("ne", "e"):
        for size, s0, s1, cnt, t in ((1, 0xFFFC, 0x0003, 8, 6), (2, 0xFFFA, 0x0004, 5, 4),
                                     (4, 0xFFF8, 0x0004, 4, 3)):
            for df in (0, 1):
                c = make_case(rep, size, False, df, s1 if df else s0, cnt, t)
                c.update(seg=0x4000, gp=False, what="DI wraps")
                cases.append(c)
    # #GP(13) of an element read (real mode: an operand past offset FFFFh)
    for rep, size, a32, df, start, cnt, what in (
            ("e", 2, False, 0, 0xFFFD, 3, "a word at FFFF, element 1"),
            ("ne", 4, False, 0, 0xFFFE, 2, "a dword at FFFE, element 0"),
            ("e", 2, False, 1, 0x0001, 3, "DF=1, DI 0001 -> FFFF, element 1"),
            ("ne", 1, True, 0, 0xFFFE, 4, "a32 past FFFF, element 2"),
            ("ne", 4, True, 1, 0x0004, 3, "a32 DF=1 below 0, element 2")):
        c = make_case(rep, size, a32, df, start, cnt, None)
        c.update(seg=0x4000, gp=True, what=what)
        cases.append(c)

    lines = header(name, [
        "Real mode, 16-bit code (CS = 1000h). The twelve REP SCAS forms (REPNE / REPE x SCASB /",
        "SCASW / SCASD x 16- / 32-bit address) with DF = 0 and 1 over eight scenarios each (count",
        "0, one element stopping or not, stop in the middle, at the last element, run out, 40",
        "elements, misaligned start); ECX / EDI upper halves set with 16-bit addresses (kept); DI",
        "wrapping FFFF -> 0 and 0 -> FFFF (ES = 4000h); #GP (vector 13) of an element read past",
        "offset FFFFh: the handler logs ECX / EDI / FLAGS / IP of the frame and skips the",
        "instruction. Each case: {0, ECX, EDI, FLAGS & 8D5h} after the scan, or for a #GP",
        "{0Dh, ECX, EDI, FLAGS} and {faults, frame IP, 0, 0}."])
    lines += ["BITS 16", "org 0", "", "STATUS_PORT equ 0x%02X" % STATUS_PORT,
              "DATA_PORT   equ 0x%02X" % DATA_PORT, ""]
    p.c("start:", "    cli", "    cld", "    mov ax, cs", "    mov ds, ax", "    mov ss, ax",
        "    mov sp, 0xFFF0", "    xor ax, ax", "    mov fs, ax",
        "    mov word [fs:13*4], gp_handler", "    mov [fs:13*4+2], cs",
        "    mov word [mism], 0")
    for k, c in enumerate(cases):
        seg_base = c["seg"] << 4
        bm = elements(c["start"], c["count"], c["size"], c["a32"], c["df"], c["term"],
                      c["fill"], c["tval"], 0xFFFF)
        for off, b in bm.items():
            mem[seg_base + off] = b
        ev = model(c, mem, dict(base=seg_base, limit=0xFFFF))
        stub = stub_name(c["rep"], c["size"], c["a32"])
        p.c("", "; case %d: %s, %s" % (k, desc(c), c["what"]), "c%d:" % k,
            "    mov ax, 0x%04X" % c["seg"], "    mov es, ax", "    cld")
        for j, (off, data) in enumerate(runs(bm)):
            p.blob("b%d_%d" % (k, j), data)
            p.c("    mov si, b%d_%d" % (k, j), "    mov di, 0x%04X" % off,
                "    mov cx, %d" % len(data), "    rep movsb")
        if c["gp"]:
            p.c("    mov word [gp_resume], %s_e" % stub, "    mov word [gp_count], 0")
        p.c("    mov eax, 0x%08X" % c["acc"], "    mov ecx, 0x%08X" % c["ecx"],
            "    mov edi, 0x%08X" % c["edi"], "    push dword 0x%08X" % c["flags"], "    popfd",
            "    call %s" % stub)
        e = ev[-1]
        if c["gp"]:
            assert e[0] == "gp", (k, ev)
            p.c("    mov ebp, 0x0D", "    mov ecx, [gp_ecx]", "    mov edi, [gp_edi]",
                "    movzx ebx, word [gp_flags]", "    and ebx, 0x%X" % FLM,
                "    mov si, e%d" % k, "    call emit_cmp",
                "    movzx ebp, word [gp_count]", "    movzx ecx, word [gp_ip]",
                "    xor edi, edi", "    xor ebx, ebx", "    mov si, e%d_h" % k, "    call emit_cmp")
            p.rec("e%d" % k, [0x0D, e[1], e[2], e[3] & FLM])
            p.rec("e%d_h" % k, [1, stub, 0, 0])
        else:
            assert e[0] == "end", (k, ev)
            p.c("    pushfd", "    pop ebx", "    and ebx, 0x%X" % FLM, "    xor ebp, ebp",
                "    mov si, e%d" % k, "    call emit_cmp")
            p.rec("e%d" % k, [0, e[1], e[2], e[3] & FLM])
    p.c("", "; the end: {FFFF, mismatches, 0, 0}, then the status", "finish:",
        "    mov ebp, 0xFFFF", "    movzx ecx, word [mism]", "    xor edi, edi", "    xor ebx, ebx",
        "    mov si, e_end", "    call emit_cmp", "    cmp word [mism], 0", "    jne .bad",
        "    mov al, 0x01", "    out STATUS_PORT, al", "    hlt", ".bad:", "    mov al, 0xFF",
        "    out STATUS_PORT, al", "    hlt")
    p.c(EMIT16, """
; #GP (vector 13, real mode: no error code): log ECX, EDI, the frame's FLAGS and IP, resume at
; [gp_resume] (the RET after the instruction)
gp_handler:
    mov [cs:gp_ecx], ecx
    mov [cs:gp_edi], edi
    push bp
    mov bp, sp
    push ax
    mov ax, [bp+2]
    mov [cs:gp_ip], ax
    mov ax, [bp+6]
    mov [cs:gp_flags], ax
    mov ax, [cs:gp_resume]
    mov [bp+2], ax
    inc word [cs:gp_count]
    pop ax
    pop bp
    iret
""")
    stubs(p, False)
    p.d("", "align 4", "mism:      dw 0", "gp_count:  dw 0", "gp_ip:     dw 0", "gp_flags:  dw 0",
        "gp_resume: dw 0", "align 4", "gp_ecx:    dd 0", "gp_edi:    dd 0")
    p.rec("e_end", [0xFFFF, 0, 0, 0], 0)
    lines += p.code + [""] + p.data
    cfg = {"asm": name + ".asm", "start_mode": "real", "cr0": "0x00000010", "cr3": 0, "eip": 0,
           "initial_selectors": {"DS": 0, "SS": 0, "ES": 0, "FS": 0, "GS": 0}, "d_init": 0,
           "cycles": 4000000, "page_tables": []}
    write(name, lines, cfg)
    return len(cases)


# ---------------------------------------------------------------------------------------------
# protected mode programs: common start (real mode -> PE, flat-ish GDT)
# ---------------------------------------------------------------------------------------------
GDT_PM = [
    ("0x0000000000000000", "00: null"),
    ("0x00CF9B010000FFFF", "08: ring-0 code, base 10000h, 4 GB"),
    ("0x00CF93010000FFFF", "10: ring-0 data, base 10000h, 4 GB"),
    ("0x00CF93000000FFFF", "18: flat data, base 0, 4 GB"),
    ("0x004093070000FFFF", "20: data, base 70000h, limit FFFFh (bytes)"),
    ("0x0040930620000FFF", "28: data, base 62000h, limit 0FFFh (bytes)"),
]


def gdt(p, entries):
    p.d("align 8", "gdt:")
    for v, cmt in entries:
        p.d("    dq %s   ; %s" % (v, cmt))
    p.d("gdt_end:", "gdt_desc:", "    dw gdt_end - gdt - 1", "    dd gdt + 0x00010000")


def pm_entry(p, lines):
    lines += ["BITS 16", "org 0", "", "STATUS_PORT equ 0x%02X" % STATUS_PORT,
              "DATA_PORT   equ 0x%02X" % DATA_PORT, "SIGNAL_PORT equ 0xE8",
              "SIGNAL_CYCLES_PORT equ 0xEC", "SIGNAL_INSTR_PORT equ 0xF0",
              "SIGNAL_VECTOR_PORT equ 0xF4", "",
              "start:", "    cli", "    cld", "    lgdt [cs:gdt_desc]", "    lidt [cs:idt_desc]",
              "    mov eax, cr0", "    or eax, 1", "    mov cr0, eax", "    db 0x66, 0xEA",
              "    dd pm32", "    dw 0x0008", "", "BITS 32", "pm32:", "    mov ax, 0x10",
              "    mov ds, ax", "    mov ss, ax", "    mov esp, 0xF000", "    mov ax, 0x18",
              "    mov es, ax", "    mov fs, ax", "    mov gs, ax", "    mov dword [mism], 0"]


SEGS_PM = {0x18: dict(base=0, limit=0xFFFFFFFF), 0x20: dict(base=0x70000, limit=0xFFFF),
           0x28: dict(base=0x62000, limit=0xFFF), 0x00: dict(base=0, limit=0, null=True)}

PM_SCEN = [("count 0", 0, None, 0), ("1, stops", 1, 0, 0), ("5, stops at 2", 5, 2, 0),
           ("7, stops at the last", 7, 6, 0), ("count above 16 bits", None, None, 0),
           ("5 misaligned, stops at 3", 5, 3, 1)]


def gen_pm():
    name = "p2i_scas_pm"
    p = Prog()
    mem = {}
    cases = []
    for rep, size, a32 in FORMS:
        for df in (0, 1):
            for si_, (sname, count, term, mis) in enumerate(PM_SCEN):
                block = (0x60000 if a32 else 0x0400) + si_ * 0x100
                start = block + (0xE0 if df else 0x10) + mis
                if sname == "count 0":
                    c = make_case(rep, size, a32, df, start, 0, None,
                                  ecx=0 if a32 else 0x00010000)
                elif count is None:
                    if a32:
                        c = make_case(rep, size, a32, df, start, 7, 5, ecx=0x00010000)
                    else:
                        c = make_case(rep, size, a32, df, start, 3, None, ecx=0x00010003)
                else:
                    c = make_case(rep, size, a32, df, start, count, term)
                c.update(sel=0x18 if a32 else 0x20, kind="n", what=sname)
                cases.append(c)
    for rep in ("ne", "e"):
        for size, s0, s1, cnt, t in ((1, 0xFFFC, 0x0003, 8, 6), (2, 0xFFFA, 0x0004, 5, 4),
                                     (4, 0xFFF8, 0x0004, 4, 3)):
            for df in (0, 1):
                c = make_case(rep, size, False, df, s1 if df else s0, cnt, t)
                c.update(sel=0x20, kind="n", what="DI wraps in a 64 KB segment")
                cases.append(c)
    # #GP(0) of an element read, and null ES
    for rep, size, a32, df, start, cnt, sel, kind, what in (
            ("e", 4, True, 0, 0x0FF0, 8, 0x28, "gp", "limit 0FFFh, element 4"),
            ("ne", 2, True, 0, 0x0FFD, 3, 0x28, "gp", "limit 0FFFh, misaligned element 1"),
            ("e", 2, False, 0, 0xFFFD, 3, 0x20, "gp", "a16, a word at FFFF, limit FFFFh"),
            ("ne", 1, True, 0, 0x0100, 0, 0x00, "n", "null ES, ECX = 0: no access"),
            ("ne", 1, True, 0, 0x0100, 2, 0x00, "gp", "null ES, ECX = 2"),
            ("e", 1, True, 1, 0x0003, 6, 0x28, "gp", "DF=1, EDI 0 -> FFFFFFFF, element 4")):
        c = make_case(rep, size, a32, df, start, cnt, None)
        c.update(sel=sel, kind=kind, what=what)
        cases.append(c)
    # data breakpoints (R/W 11), each on one DRn
    for rep, size, a32, df, start, cnt, term, sel, drn, bpa, blen, what in (
            ("ne", 1, True, 0, 0x61000, 20, None, 0x18, 0, 0x61009, 0, "byte, element 9"),
            ("e", 2, True, 1, 0x61120, 12, None, 0x18, 1, 0x61110, 3, "dword range, DF=1, element 7"),
            ("ne", 4, True, 0, 0x61200, 6, None, 0x18, 2, 0x61214, 3, "the last element"),
            ("ne", 1, True, 0, 0x61300, 10, 4, 0x18, 3, 0x61304, 0, "the stopping element"),
            ("e", 1, False, 0, 0x0100, 8, None, 0x20, 0, 0x70103, 0, "a16, element 3"),
            # misaligned words, the hit inside one dword (z486 compares a word that crosses a
            # dword with the first dword only: not exercised here)
            ("e", 2, True, 0, 0x61401, 6, None, 0x18, 1, 0x6140A, 1, "word range, misaligned words, element 4")):
        c = make_case(rep, size, a32, df, start, cnt, term)
        c.update(sel=sel, kind="db", what="data breakpoint DR%d: %s" % (drn, what), drn=drn,
                 bpa=bpa, blen=blen)
        cases.append(c)

    lines = header(name, [
        "Protected mode, 32-bit code (CS / DS / SS base 10000h). The twelve forms (16-bit address",
        "via 67) with DF = 0 and 1 over six scenarios (count 0 -- with a16 ECX = 10000h, CX = 0 --,",
        "one element, stop in the middle, at the last element, a count above 16 bits: ECX =",
        "10000h with a32, ECX = 10003h with a16, a misaligned start); ES flat (a32) or base 70000h",
        "limit FFFFh (a16, DI wrapping); #GP(0) at a byte-granular limit (later element,",
        "misaligned, a16 word at FFFF, EDI wrapping below 0), null ES with ECX = 0 (no access) and",
        "ECX = 2 (#GP); data breakpoints (R/W 11, LEN 1 / 2 / 4) on an element in the middle (the",
        "#DB comes after its iteration, frame EIP = the instruction, which resumes), on the last",
        "element and on the stopping element (normal end, frame EIP = the next instruction).",
        "Records: {0, ECX, EDI, FLAGS}; #GP {0Dh, ECX, EDI, FLAGS}, {faults, frame EIP, error",
        "code, 0}; #DB {1, ECX, EDI, DR6 & 0Fh}, {traps, frame EIP, FLAGS, RF (not compared)}."])
    pm_entry(p, lines)
    for k, c in enumerate(cases):
        seg = SEGS_PM[c["sel"]]
        bm = {}
        if not seg.get("null"):
            el = elements(c["start"], c["count"], c["size"], c["a32"], c["df"], c["term"],
                          c["fill"], c["tval"], seg["limit"])
            for off, b in el.items():
                bm[(seg["base"] + off) & 0xFFFFFFFF] = b
        for a, b in bm.items():
            mem[a] = b
        bp = None
        if c["kind"] == "db":
            bp = bp_range(c["bpa"], c["blen"])
        ev = model(c, mem, seg, bp=bp)
        stub = stub_name(c["rep"], c["size"], c["a32"])
        p.c("", "; case %d: %s, ES %02Xh, %s" % (k, desc(c), c["sel"], c["what"]), "c%d:" % k,
            "    mov ax, 0x18", "    mov es, ax", "    cld")
        for j, (a, data) in enumerate(runs(bm)):
            p.blob("b%d_%d" % (k, j), data)
            p.c("    mov esi, b%d_%d" % (k, j), "    mov edi, 0x%08X" % a,
                "    mov ecx, %d" % len(data), "    rep movsb")
        p.c("    mov ax, 0x%02X" % c["sel"], "    mov es, ax")
        if c["kind"] == "gp":
            p.c("    mov dword [gp_resume], %s_e" % stub, "    mov dword [gp_count], 0")
        if c["kind"] == "db":
            dr7 = (1 << (2 * c["drn"])) | (3 << (16 + 4 * c["drn"])) | (c["blen"] << (18 + 4 * c["drn"]))
            p.c("    xor eax, eax", "    mov dr0, eax", "    mov dr1, eax", "    mov dr2, eax",
                "    mov dr3, eax", "    mov dr6, eax", "    mov dword [db_count], 0",
                "    mov eax, 0x%08X" % c["bpa"], "    mov dr%d, eax" % c["drn"],
                "    mov eax, 0x%08X" % dr7, "    mov dr7, eax")
        p.c("    mov eax, 0x%08X" % c["acc"], "    mov ecx, 0x%08X" % c["ecx"],
            "    mov edi, 0x%08X" % c["edi"], "    push dword 0x%08X" % c["flags"], "    popfd",
            "    call %s" % stub)
        if c["kind"] == "gp":
            e = ev[-1]
            assert e[0] == "gp", (k, ev)
            p.c("    mov ebp, 0x0D", "    mov ecx, [gp_ecx]", "    mov edi, [gp_edi]",
                "    mov ebx, [gp_flags]", "    and ebx, 0x%X" % FLM, "    mov esi, e%d" % k,
                "    call emit_cmp", "    mov ebp, [gp_count]", "    mov ecx, [gp_eip]",
                "    mov edi, [gp_err]", "    xor ebx, ebx", "    mov esi, e%d_h" % k,
                "    call emit_cmp")
            p.rec("e%d" % k, [0x0D, e[1], e[2], e[3] & FLM])
            p.rec("e%d_h" % k, [1, stub, 0, 0])
            continue
        p.c("    pushfd", "    pop ebx", "    and ebx, 0x%X" % FLM)
        if c["kind"] == "db":
            d = [x for x in ev if x[0] == "db"]
            assert len(d) == 1 and ev[-1][0] == "end", (k, ev)
            d = d[0]
            p.c("    push ebx", "    push ecx", "    push edi", "    xor eax, eax", "    mov dr7, eax",
                "    mov ebp, 1", "    mov ecx, [db_ecx]", "    mov edi, [db_edi]",
                "    mov ebx, [db_dr6]", "    and ebx, 0x0F", "    mov esi, e%d_d" % k,
                "    call emit_cmp", "    mov ebp, [db_count]", "    mov ecx, [db_eip]",
                "    mov edi, [db_flags]", "    and edi, 0x%X" % FLM, "    mov ebx, [db_flags]",
                "    and ebx, 0x10000", "    mov esi, e%d_t" % k, "    call emit_cmp",
                "    pop edi", "    pop ecx", "    pop ebx")
            p.rec("e%d_d" % k, [1, d[1], d[2], 1 << c["drn"]])
            p.rec("e%d_t" % k, [1, stub if d[4] else stub + "_e", d[3] & FLM, 0], 0x7)
        e = ev[-1]
        assert e[0] == "end", (k, ev)
        p.c("    xor ebp, ebp", "    mov esi, e%d" % k, "    call emit_cmp")
        p.rec("e%d" % k, [0, e[1], e[2], e[3] & FLM])
    p.c("    jmp finish", EMIT32, FINISH32, """
; #GP (vector 13, error code): log ECX, EDI, the error code, the frame's EIP and EFLAGS;
; resume at [gp_resume] (the RET after the instruction)
gp_handler:
    mov [gp_ecx], ecx
    mov [gp_edi], edi
    push eax
    mov eax, [esp+4]
    mov [gp_err], eax
    mov eax, [esp+8]
    mov [gp_eip], eax
    mov eax, [esp+16]
    mov [gp_flags], eax
    mov eax, [gp_resume]
    mov [esp+8], eax
    inc dword [gp_count]
    pop eax
    add esp, 4
    iretd

; #DB (vector 1): log ECX, EDI, DR6, the frame's EIP and EFLAGS; clear DR6, disarm DR7, resume
db_handler:
    mov [db_ecx], ecx
    mov [db_edi], edi
    push eax
    mov eax, dr6
    mov [db_dr6], eax
    mov eax, [esp+4]
    mov [db_eip], eax
    mov eax, [esp+12]
    mov [db_flags], eax
    inc dword [db_count]
    xor eax, eax
    mov dr6, eax
    mov dr7, eax
    pop eax
    iretd
""")
    stubs(p, True)
    idt32(p, {1: "db_handler", 13: "gp_handler"}, 32)
    gdt(p, GDT_PM)
    p.d("", "align 4", "mism:      dd 0", "gp_count:  dd 0", "gp_eip:    dd 0", "gp_err:    dd 0",
        "gp_flags:  dd 0", "gp_resume: dd 0", "gp_ecx:    dd 0", "gp_edi:    dd 0",
        "db_count:  dd 0", "db_eip:    dd 0", "db_flags:  dd 0", "db_dr6:    dd 0",
        "db_ecx:    dd 0", "db_edi:    dd 0")
    p.rec("e_end", [0xFFFF, 0, 0, 0], 0)
    lines += p.code + [""] + p.data
    cfg = {"asm": name + ".asm", "start_mode": "real", "cr0": "0x00000010", "cr3": 0, "eip": 0,
           "initial_selectors": {"DS": 0, "SS": 0, "ES": 0, "FS": 0, "GS": 0}, "d_init": 0,
           "cycles": 4000000, "page_tables": []}
    write(name, lines, cfg)
    return len(cases)


# ---------------------------------------------------------------------------------------------
# p2i_scas_pf: paging
# ---------------------------------------------------------------------------------------------
PAGES = [0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x40, 0x4F]
DEFAULT_P = {0x20, 0x22, 0x24, 0x26, 0x4F}
SEGS_PF = {0x18: dict(base=0, limit=0xFFFFFFFF), 0x20: dict(base=0x40000, limit=0xFFFFFFFF)}


def gen_pf(name="p2i_scas_pf", latency=None):
    p = Prog()
    mem = {}
    cases = []
    for rep, size, a32, df, sel, start, cnt, term, pres, what in (
            ("ne", 1, True, 0, 0x18, 0x20FF8, 32, None, DEFAULT_P, "into the missing page 21000h"),
            ("e", 2, True, 0, 0x18, 0x22FF9, 8, 6, DEFAULT_P, "misaligned word crossing into 23000h, stops at 6"),
            ("ne", 4, True, 1, 0x18, 0x26004, 6, 4, DEFAULT_P, "DF=1 down into 25000h, stops at 4"),
            ("e", 4, True, 0, 0x18, 0x27000, 3, None, DEFAULT_P, "the first element faults"),
            ("ne", 4, True, 1, 0x18, 0x24002, 4, None, DEFAULT_P, "DF=1 dword crossing down into 23000h"),
            ("ne", 1, False, 0, 0x20, 0xFFFC, 10, None, DEFAULT_P, "a16, DI wraps into the missing page 40000h"),
            ("e", 2, False, 1, 0x20, 0x0004, 5, None, (DEFAULT_P - {0x4F}) | {0x40}, "a16 DF=1, DI wraps into the missing page 4F000h"),
            ("ne", 1, True, 0, 0x18, 0x20FFE, 0x1010, None, DEFAULT_P - {0x22}, "two faults: 21000h and 22000h"),
            ("e", 1, True, 0, 0x18, 0x24FFC, 8, 4, DEFAULT_P, "the stopping element is on the missing page"),
            ("ne", 2, True, 0, 0x18, 0x20100, 9, 5, DEFAULT_P, "no fault"),
            ("e", 4, True, 0, 0x18, 0x21000, 0, None, DEFAULT_P, "ECX = 0 on a missing page: no access"),
            ("ne", 1, True, 0, 0x18, 0x20FFF, 1, None, DEFAULT_P, "the last element ends a present page"),
            ("ne", 2, True, 0, 0x18, 0x20FFE, 3, None, DEFAULT_P, "a word at the start of the missing page"),
            ("e", 4, False, 0, 0x20, 0xFFF8, 4, 3, DEFAULT_P, "a16 dwords wrapping into 40000h, stops at 3"),
            ("ne", 2, True, 0, 0x18, 0x21FFF, 2, None, DEFAULT_P - {0x21} | {0x22}, "a word whose first byte is missing"),
            ("ne", 4, True, 0, 0x18, 0x23FFE, 2, None, DEFAULT_P - {0x24}, "both pages of a dword missing: two faults")):
        c = make_case(rep, size, a32, df, start, cnt, term)
        c.update(sel=sel, pres=set(pres), what=what)
        cases.append(c)

    lines = header(name, [
        "Protected mode with paging (started by the bench: CR0 = 80000011h, CS / DS / SS base",
        "10000h, ES / FS / GS flat; page directory at 0, page table at 1000h, both mapped at",
        "their own address). Scan pages 20000h-27000h, 40000h and 4F000h; each case sets which",
        "are present (PTEs through FS, INVLPG) and fills them through aliases at +10000h. The",
        "#PF handler logs CR2, the error code, ECX, EDI, the frame's EIP and EFLAGS, maps the",
        "page and returns: the instruction restarts. Records per fault {0Eh, CR2, ECX, EDI},",
        "{error code, frame EIP, FLAGS, RF (not compared)}; then {0, ECX, EDI, FLAGS} and",
        "{faults, 0, 0, 0}. A core that moves EDI or ECX before an element's read is known good",
        "fails here (edit_r1_scas BAD=2, BAD=6)."])
    lines += ["BITS 32", "org 0", "", "STATUS_PORT equ 0x%02X" % STATUS_PORT,
              "DATA_PORT   equ 0x%02X" % DATA_PORT, "",
              "    jmp start", "", "start:", "    cli", "    cld", "    lgdt [gdt_desc]",
              "    lidt [idt_desc]", "    mov esp, 0xF000", "    mov dword [mism], 0"]
    for k, c in enumerate(cases):
        seg = SEGS_PF[c["sel"]]
        el = elements(c["start"], c["count"], c["size"], c["a32"], c["df"], c["term"],
                      c["fill"], c["tval"], 0xFFFFFFFF if c["a32"] else 0xFFFF)
        bm = {}
        for off, b in el.items():
            bm[(seg["base"] + off) & 0xFFFFFFFF] = b
        for a, b in bm.items():
            mem[a] = b
        ev = model(c, mem, seg, present=set(c["pres"]))
        mask = sum(1 << i for i, pg in enumerate(PAGES) if pg in c["pres"])
        stub = stub_name(c["rep"], c["size"], c["a32"])
        p.c("", "; case %d: %s, ES %02Xh, %s" % (k, desc(c), c["sel"], c["what"]), "c%d:" % k,
            "    mov eax, 0x%03X" % mask, "    call set_pages", "    mov ax, 0x18",
            "    mov es, ax", "    cld")
        # fill through the aliases (+10000h), runs split at the page / wrap boundaries
        for j, (a, data) in enumerate(runs(bm, split=lambda x: (x & 0xFFF) == 0)):
            alias = a + 0x10000
            if len(set(data)) == 1 and len(data) > 64:
                p.c("    mov edi, 0x%08X" % alias, "    mov ecx, %d" % len(data),
                    "    mov al, 0x%02X" % data[0], "    rep stosb")
            else:
                p.blob("b%d_%d" % (k, j), data)
                p.c("    mov esi, b%d_%d" % (k, j), "    mov edi, 0x%08X" % alias,
                    "    mov ecx, %d" % len(data), "    rep movsb")
        p.c("    mov ax, 0x%02X" % c["sel"], "    mov es, ax", "    mov dword [pf_n], 0",
            "    mov eax, 0x%08X" % c["acc"], "    mov ecx, 0x%08X" % c["ecx"],
            "    mov edi, 0x%08X" % c["edi"], "    push dword 0x%08X" % c["flags"], "    popfd",
            "    call %s" % stub, "    pushfd", "    pop ebx", "    and ebx, 0x%X" % FLM,
            "    push ebx", "    push ecx", "    push edi")
        faults = [x for x in ev if x[0] == "pf"]
        for i, f in enumerate(faults):
            p.c("    mov ebp, 0x0E", "    mov ecx, [pf_log + %d]" % (32 * i + 8),
                "    mov edi, [pf_log + %d]" % (32 * i + 12),
                "    mov ebx, [pf_log + %d]" % (32 * i + 0), "    xchg ecx, ebx",
                "    xchg edi, ebx", "    mov esi, e%d_f%d" % (k, i), "    call emit_cmp")
            # words: 0E, CR2, ECX, EDI  (ECX <- CR2, EDI <- ECX, EBX <- EDI after the xchgs)
            p.rec("e%d_f%d" % (k, i), [0x0E, f[4], f[1], f[2]])
            p.c("    mov ebp, [pf_log + %d]" % (32 * i + 4), "    mov ecx, [pf_log + %d]" % (32 * i + 16),
                "    mov edi, [pf_log + %d]" % (32 * i + 20), "    and edi, 0x%X" % FLM,
                "    mov ebx, [pf_log + %d]" % (32 * i + 20), "    and ebx, 0x10000",
                "    mov esi, e%d_g%d" % (k, i), "    call emit_cmp")
            p.rec("e%d_g%d" % (k, i), [0, stub, f[3] & FLM, 0], 0x7)
        e = ev[-1]
        assert e[0] == "end", (k, ev)
        p.c("    pop edi", "    pop ecx", "    pop ebx", "    xor ebp, ebp", "    mov esi, e%d" % k,
            "    call emit_cmp", "    mov ebp, [pf_n]", "    xor ecx, ecx", "    xor edi, edi",
            "    xor ebx, ebx", "    mov esi, e%d_n" % k, "    call emit_cmp")
        p.rec("e%d" % k, [0, e[1], e[2], e[3] & FLM])
        p.rec("e%d_n" % k, [len(faults), 0, 0, 0])
    p.c("    jmp finish", EMIT32, FINISH32, """
; set_pages: EAX = the present mask of the ten scan pages (page_list order): their PTEs (page
; table at linear 1000h through FS) and INVLPG of each
set_pages:
    push ebx
    push ecx
    push edx
    push esi
    xor esi, esi
.l:
    movzx ebx, word [page_list + esi*2]
    mov edx, ebx
    shl edx, 12
    xor ecx, ecx
    bt eax, esi
    jnc .np
    lea ecx, [edx + 0x23]
.np:
    mov [fs:0x1000 + ebx*4], ecx
    invlpg [fs:edx]
    inc esi
    cmp esi, 10
    jb .l
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret

; #PF (vector 14): log {CR2, error code, ECX, EDI, frame EIP, frame EFLAGS} (32 bytes each),
; map the page (identity, P RW A) and return; a fault outside the scan pages or a ninth fault
; in one case fails the test
pf_handler:
    push eax
    push ebx
    mov ebx, [pf_n]
    cmp ebx, 8
    jae .bad
    shl ebx, 5
    mov eax, cr2
    mov [pf_log + ebx], eax
    mov eax, [esp+8]
    mov [pf_log + ebx + 4], eax
    mov [pf_log + ebx + 8], ecx
    mov [pf_log + ebx + 12], edi
    mov eax, [esp+12]
    mov [pf_log + ebx + 16], eax
    mov eax, [esp+20]
    mov [pf_log + ebx + 20], eax
    inc dword [pf_n]
    mov eax, cr2
    shr eax, 12
    cmp eax, 0x20
    jb .bad
    cmp eax, 0x28
    jb .ok
    cmp eax, 0x40
    je .ok
    cmp eax, 0x4F
    jne .bad
.ok:
    mov ebx, eax
    shl eax, 12
    or eax, 0x23
    mov [fs:0x1000 + ebx*4], eax
    and eax, 0xFFFFF000
    invlpg [fs:eax]
    pop ebx
    pop eax
    add esp, 4
    iretd
.bad:
    mov eax, 0x0E
    jmp unexp
""")
    stubs(p, True)
    idt32(p, {14: "pf_handler"}, 32)
    gdt(p, [("0x0000000000000000", "00: null"),
            ("0x00CF9B010000FFFF", "08: ring-0 code, base 10000h, 4 GB"),
            ("0x00CF93010000FFFF", "10: ring-0 data, base 10000h, 4 GB"),
            ("0x00CF93000000FFFF", "18: flat data, base 0, 4 GB"),
            ("0x00CF93040000FFFF", "20: data, base 40000h, 4 GB (16-bit address wrap)")])
    p.d("", "align 4", "page_list: dw " + ", ".join("0x%02X" % x for x in PAGES), "align 4",
        "mism:      dd 0", "pf_n:      dd 0", "pf_log:    times 8*8 dd 0")
    p.rec("e_end", [0xFFFF, 0, 0, 0], 0)
    lines += p.code + [""] + p.data
    pt = [["0x00000000", "0x00000000", 2, "RW"], ["0x00010000", "0x00010000", 16, "RW"]]
    pt += [["0x%08X" % (pg << 12), "0x%08X" % (pg << 12), 1, "RW"] for pg in sorted(DEFAULT_P)]
    pt += [["0x00030000", "0x00020000", 8, "RW"], ["0x00050000", "0x00040000", 16, "RW"]]
    flat = {"base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0"}
    dat = {"base": "0x00010000", "limit": "0xffffffff", "flags": "0x29e0"}
    cfg = {"asm": name + ".asm", "start_mode": "protected", "cr0": "0x80000011", "cr3": 0,
           "eip": 0, "initial_selectors": {"CS": "0x0008", "DS": "0x0010", "SS": "0x0010",
                                           "ES": "0x0018", "FS": "0x0018", "GS": "0x0018"},
           "d_init": 1, "cycles": 3000000,
           "seg_cache": {"CS": {"base": "0x00010000", "limit": "0xffffffff", "flags": "0xa9e0"},
                         "DS": dat, "SS": dat, "ES": flat, "FS": flat, "GS": flat},
           "page_tables": pt}
    if latency:
        cfg["mem_latency"] = latency
    write(name, lines, cfg)
    return len(cases)


# ---------------------------------------------------------------------------------------------
# p2i_scas_intr: interrupts between elements
# ---------------------------------------------------------------------------------------------
def gen_intr():
    name = "p2i_scas_intr"
    p = Prog()
    K = 3
    scans = [  # rep, size, a32, df, sel, ecx, edi, acc
        ("ne", 1, True, 0, 0x18, 8192, 0x40000, 0x5A),
        ("e", 4, True, 1, 0x18, 3000, 0x4FFFC, 0),
        ("e", 2, False, 0, 0x20, 0xA5A50000 | 6000, 0x5A5A1000, 0),
        ("ne", 1, False, 1, 0x20, 0xA5A50000 | 0x3000, 0x5A5AFFF0, 0x5A)]
    lines = header(name, [
        "Protected mode, 32-bit code. Four long scans over zero memory (REPNE SCASB 8192 bytes;",
        "REPE SCASD DF=1 3000 dwords; REPE SCASW a16 CX = 6000 with ECX / EDI upper halves set;",
        "REPNE SCASB a16 DF=1 CX = 3000h), each interrupted %d times by INTR (vector 20h, the" % K,
        "bench's signal port, %d cycles after each arming; the handler re-arms). The handler" % 1500,
        "checks: frame EIP = the instruction (cut between elements), 0 < ECX < ECX0, EDI moved by",
        "exactly the elements done (address size), the upper halves kept, ZF = the value that",
        "goes on; it ANDs these five bits into a mask. Records (timing-independent): {0, ECX,",
        "EDI, FLAGS} after the scan, {20h, interrupts, mask (1Fh), 0}. Run it at the pacer rates",
        "0, 51401 and 102802 too: the interrupts then also come while the pacer holds the loop."])
    pm_entry(p, lines)
    p.c("    mov dx, SIGNAL_VECTOR_PORT", "    mov al, 0x20", "    out dx, al",
        "    mov dx, SIGNAL_INSTR_PORT", "    xor ax, ax", "    out dx, ax",
        "    mov dx, SIGNAL_CYCLES_PORT", "    mov ax, 1500", "    out dx, ax")
    for k, (rep, size, a32, df, sel, ecx, edi, accv) in enumerate(scans):
        acc = accv
        repe = rep == "e"
        am = 0xFFFFFFFF if a32 else 0xFFFF
        c = dict(rep=rep, repe=repe, size=size, a32=a32, df=df, acc=acc, ecx=ecx, edi=edi,
                 flags=(0x40 if repe else 0) | (df << 10))
        seg = dict(base=0 if sel == 0x18 else 0x70000, limit=0xFFFFFFFF if sel == 0x18 else 0xFFFF)
        ev = model(c, {}, seg)
        e = ev[-1]
        assert e[0] == "end" and (e[1] & am) == 0, (k, ev)
        step = (-size if df else size) & 0xFFFFFFFF
        stub = stub_name(rep, size, a32)
        fl = c["flags"] | 0x200
        p.c("", "; scan %d: %s, ES %02Xh" % (k, desc(c), sel), "c%d:" % k,
            "    mov dword [irq_n], 0", "    mov dword [irq_ok], 0x1F",
            "    mov dword [irq_k], %d" % K, "    mov dword [cur_insn], %s" % stub,
            "    mov dword [cur_ecx0], 0x%08X" % ecx, "    mov dword [cur_edi0], 0x%08X" % edi,
            "    mov dword [cur_step], 0x%08X" % step, "    mov dword [cur_am], 0x%08X" % am,
            "    mov dword [cur_zfc], 0x%02X" % (0x40 if repe else 0),
            "    mov ax, 0x%02X" % sel, "    mov es, ax", "    mov dx, SIGNAL_PORT",
            "    mov al, 1", "    out dx, al", "    mov eax, 0x%08X" % acc,
            "    mov ecx, 0x%08X" % ecx, "    mov edi, 0x%08X" % edi,
            "    push dword 0x%08X" % fl, "    popfd", "    call %s" % stub, "    cli",
            "    pushfd", "    pop ebx", "    and ebx, 0x%X" % FLM, "    xor ebp, ebp",
            "    mov esi, e%d" % k, "    call emit_cmp", "    mov ebp, 0x20",
            "    mov ecx, [irq_n]", "    mov edi, [irq_ok]", "    xor ebx, ebx",
            "    mov esi, e%d_i" % k, "    call emit_cmp")
        p.rec("e%d" % k, [0, e[1], e[2], e[3] & FLM])
        p.rec("e%d_i" % k, [0x20, K, 0x1F, 0])
    p.c("    jmp finish", EMIT32, FINISH32, """
; INTR (vector 20h): the instruction must have been cut between two elements; AND the five
; checks into [irq_ok]; re-arm the bench's INTR until [irq_k] interrupts
irq_handler:
    push eax
    push ebx
    push edx
    inc dword [irq_n]
    xor ebx, ebx
    mov eax, [esp+12]
    cmp eax, [cur_insn]
    jne .n1
    or ebx, 1
.n1:
    mov eax, ecx
    and eax, [cur_am]
    jz .n2
    mov edx, [cur_ecx0]
    and edx, [cur_am]
    cmp eax, edx
    je .n2
    or ebx, 2
.n2:
    mov eax, [cur_ecx0]
    sub eax, ecx
    imul eax, [cur_step]
    and eax, [cur_am]
    mov edx, edi
    sub edx, [cur_edi0]
    and edx, [cur_am]
    cmp eax, edx
    jne .n3
    or ebx, 4
.n3:
    mov eax, ecx
    xor eax, [cur_ecx0]
    mov edx, edi
    xor edx, [cur_edi0]
    or eax, edx
    mov edx, [cur_am]
    not edx
    test eax, edx
    jnz .n4
    or ebx, 8
.n4:
    mov eax, [esp+20]
    and eax, 0x40
    cmp eax, [cur_zfc]
    jne .n5
    or ebx, 16
.n5:
    and [irq_ok], ebx
    mov eax, [irq_n]
    cmp eax, [irq_k]
    jae .done
    mov dx, SIGNAL_PORT
    mov al, 1
    out dx, al
.done:
    pop edx
    pop ebx
    pop eax
    iretd
""")
    stubs(p, True)
    idt32(p, {0x20: "irq_handler"}, 0x21)
    gdt(p, GDT_PM[:5])
    p.d("", "align 4", "mism:      dd 0", "irq_n:     dd 0", "irq_ok:    dd 0", "irq_k:     dd 0",
        "cur_insn:  dd 0", "cur_ecx0:  dd 0", "cur_edi0:  dd 0", "cur_step:  dd 0",
        "cur_am:    dd 0", "cur_zfc:   dd 0")
    p.rec("e_end", [0xFFFF, 0, 0, 0], 0)
    lines += p.code + [""] + p.data
    cfg = {"asm": name + ".asm", "start_mode": "real", "cr0": "0x00000010", "cr3": 0, "eip": 0,
           "initial_selectors": {"DS": 0, "SS": 0, "ES": 0, "FS": 0, "GS": 0}, "d_init": 0,
           "cycles": 6000000, "page_tables": []}
    write(name, lines, cfg)
    return len(scans)


if __name__ == "__main__":
    print("p2i_scas_rm:", gen_rm(), "cases")
    print("p2i_scas_pm:", gen_pm(), "cases")
    print("p2i_scas_pf:", gen_pf(), "cases")
    print("p2i_scas_pflat:", gen_pf("p2i_scas_pflat", 7), "cases")
    print("p2i_scas_intr:", gen_intr(), "scans")
