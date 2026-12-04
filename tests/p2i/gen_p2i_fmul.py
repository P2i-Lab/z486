#!/usr/bin/env python3
"""gen_p2i_fmul.py OUT_DIR: writes p2i_fmul.asm / .json, the check of the Fast core's fast IMUL / MUL (P2I_CORE_FAST,
fmul): IMUL r,r/m (0F AF), IMUL r,r/m,imm (69 / 6B) and MUL / IMUL r/m (F6 / F7 /4 /5) enter routines (B10-B29) that
load both operands by their first word, start the DSP once and take the product and CF = OF from its partial sums.

Part A, the forms and sizes: every form (0F AF r,r and r,m; 69 r,r,imm and r,m,imm; 6B r,r,imm8 and r,m,imm8 with
the imm8 0, 1, 2, -1, 7F, -80, -2; F7 /5 and /4, r and m; F6 /5 and /4, r and m), 32 and 16 bits (66h) and 8 bits for
F6, with the edge pairs of each size (zero, one, -1, the largest and smallest values, the products at the overflow
edge, MIN x -1, FFFFFFFF x FFFFFFFF, 80000000 x 80000000, the pairs whose low product carries through the 16-bit
sum: FFFFFFFF x 00010001, 0001FFFF x FFFF0001, 80008000 x 80008000) and eight pseudo-random pairs, each from the
flags 8D7h and 002h (SF / ZF / AF / PF kept, CF / OF overwritten). The registers rotate: a destination other than the
source, the same register (IMUL EAX,EAX), F7 on EAX and EDX, F6 on AL, AH, BH; the 16- and 8-bit forms start with
known upper halves, which must stay (EDX untouched by F6).
Part E, the followers: for every form and size an overflowing and a non-overflowing pair (from 002h and 8D7h: the
old flags and the new ones disagree), then JO / JNO / JC / JNC / JL / JGE / JLE / JG (a mark on the fall-through
path), INTO (the #OF handler counts), ADC r,r, SBB r,imm8, ADC [m],r, RCL r,1, RCR r,CL, SETO / SETC to memory,
LAHF, CMC, SALC, PUSHFD; right behind the multiply and behind one LEA (distance 1).
Part F, an address built from the product: a load, a store, an ALU load and a PUSH through [destination + 8], LEA
[EDX + destination * 4]; for F7 [EDX + 60000h] and [EAX].
Part G, other successors: ADD / CMP of the destination, reads of EDX / AH after F6 / F7, AAD (its own IMUL3 repeat:
no stale DSP completion), AAM, DIV, IDIV (the #DE handler skips a quotient overflow), back-to-back multiplies of
32 / 8 bits, IMUL-DIV-IMUL, PUSHAD, XCHG.
Part H, predecessors that write an operand right before the multiply: ADD r,r, MOV r,[m], ADD r,[m], POP r, SHL r,1,
SHL r,CL, MOV r16, MOV AH, and a fast IMUL that wrote the register in its delay slot.
Part I, the memory operand, each run twice (the second from the code cache): cold (WBINVD) and warm, misaligned across
a cache line and across a page (both pages present), the FS override, 16-bit addressing (67h), SIB with a scale.
Part J, a page fault on the memory operand, each run twice: every memory form and size with its operand on an absent
page (the #PF handler maps it and returns, the multiply runs again), IMUL EAX,[EAX] and IMUL EBX,[EBX],5, a
misaligned operand whose second page is absent.
Part K: a REP prefix (ignored).

Every run: known values in EAX, EBX, ECX, EDX, ESI, the memory operand and [EDI+12], the flags by POPFD, the case,
then eight words to port E4: the flags (OF SF ZF AF PF CF), EAX, EBX, ECX, EDX, ESI, [EDI+12] and the counts
(#OF << 16 | #DE << 8 | #PF). The check is the comparison of two cores word for word: the core with the change
against the same core with +p2i_fmul_off. Status port E0: 01 at the end."""
import os, sys

JSON = """{
  "asm": "p2i_fmul.asm",
  "start_mode": "protected",
  "cr0": "0x80010011",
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
  "cycles": 30000000,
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
"""

CODE_LIMIT = 0x40000          # the code (linear 10000h up) must end below the data blocks at 50000h
DATA = 0x00050000             # the run's block (EDI): [EDI+8] the memory operand, [EDI+12] the emitted word
PROD = 0x00060000             # the address the products of part F point to
FAULT_PAGE = 0x0006E000       # absent in part J (PTE at 11B8h)
LOW16 = 0x0000A000            # the 16-bit addressing block (67h)

R32 = ["eax", "ebx", "ecx", "edx", "esi"]
R16 = {"eax": "ax", "ebx": "bx", "ecx": "cx", "edx": "dx", "esi": "si"}
R8 = {"al": ("eax", 0), "ah": ("eax", 8), "bl": ("ebx", 0), "bh": ("ebx", 8), "cl": ("ecx", 0),
      "ch": ("ecx", 8), "dl": ("edx", 0), "dh": ("edx", 8)}
# the registers' starting values (the upper halves stay under 16- and 8-bit forms)
BASE = {"eax": 0xA5A51111, "ebx": 0x5A5A2222, "ecx": 0x10000004, "edx": 0x2FFF0081, "esi": 0x00000000}
MASK = {8: 0xFF, 16: 0xFFFF, 32: 0xFFFFFFFF}
SZ = {8: "byte", 16: "word", 32: "dword"}

EDGE = {
    32: [(0, 0x12345678), (1, 0xFFFFFFFF), (2, 0x7FFFFFFF), (0xFFFFFFFF, 0xFFFFFFFF), (0x7FFFFFFF, 0x7FFFFFFF),
         (0x80000000, 0xFFFFFFFF), (0x80000000, 1), (0x40000000, 2), (0x00010000, 0x00010000),
         (0x80000000, 0x80000000), (0xFFFFFFFF, 0x00010001), (0x0001FFFF, 0xFFFF0001), (0x80008000, 0x80008000),
         (0x3FFFFFFF, 2), (0xC0000000, 2), (0xFFFF8000, 0x00010000)],
    16: [(0, 0x1234), (1, 0xFFFF), (2, 0x7FFF), (0xFFFF, 0xFFFF), (0x7FFF, 0x7FFF), (0x8000, 0xFFFF), (0x8000, 1),
         (0x4000, 2), (0x0100, 0x0100), (0x8000, 0x8000), (0xFFFF, 0x0101), (0x01FF, 0xFF01), (0x8080, 0x8080),
         (0x3FFF, 2), (0xC000, 2), (0xFF80, 0x0100)],
    8: [(0, 0x12), (1, 0xFF), (2, 0x7F), (0xFF, 0xFF), (0x7F, 0x7F), (0x80, 0xFF), (0x80, 1), (0x40, 2),
        (0x10, 0x10), (0x80, 0x80), (0xFF, 0x11), (0x3F, 2), (0xC0, 2), (0xF8, 0x10)],
}
IMM8 = [0, 1, 2, -1, 0x7F, -0x80, -2]


def lcg_pairs(size, n, seed):
    x, out = seed, []
    for _ in range(n):
        x = (x * 1103515245 + 12345) & 0xFFFFFFFF
        a = x
        x = (x * 1103515245 + 12345) & 0xFFFFFFFF
        out.append(((a ^ (a >> 13)) & MASK[size], (x ^ (x >> 11)) & MASK[size]))
    return out


PAIRS = {s: EDGE[s] + lcg_pairs(s, 8, 0x2486 + s) for s in (8, 16, 32)}


def sext(v, size):
    v &= MASK[size]
    return v - (1 << size) if v >> (size - 1) else v


def overflows(a, b, size, signed):
    if signed:
        p = sext(a, size) * sext(b, size)
        return not (-(1 << (size - 1)) <= p < (1 << (size - 1)))
    return (a & MASK[size]) * (b & MASK[size]) >= (1 << size)


# the forms: (name, kind, sizes, memory); kind af = 0F AF, i69 = 69, i6b = 6B, m5 / m4 = F6 / F7 /5 / /4
FORMS = [("0F AF r,r", "af", (32, 16), False), ("0F AF r,m", "af", (32, 16), True),
         ("69 r,r,imm", "i69", (32, 16), False), ("69 r,m,imm", "i69", (32, 16), True),
         ("6B r,r,imm8", "i6b", (32, 16), False), ("6B r,m,imm8", "i6b", (32, 16), True),
         ("F7 /5 r", "m5", (32, 16), False), ("F7 /5 m", "m5", (32, 16), True),
         ("F7 /4 r", "m4", (32, 16), False), ("F7 /4 m", "m4", (32, 16), True),
         ("F6 /5 r", "m5", (8,), False), ("F6 /5 m", "m5", (8,), True),
         ("F6 /4 r", "m4", (8,), False), ("F6 /4 m", "m4", (8,), True)]
F7_RM = ["ebx", "ecx", "esi", "eax", "edx"]
F6_RM = ["bl", "cl", "bh", "al", "ah", "ch", "dl"]


def put(regs, r32, size, v, shift=0):
    """the low `size` bits (at `shift`) of r32 get v, the rest keeps its value"""
    m = MASK[size] << shift
    regs[r32] = (regs[r32] & ~m & 0xFFFFFFFF) | ((v & MASK[size]) << shift)


class Case:
    """one multiply: the registers' and the memory operand's starting values, its line, the register it writes"""

    def __init__(self, kind, size, mem, a, b, k, dest=None, src=None, rm=None, opnd=None):
        self.regs = dict(BASE)
        self.memval = None                       # (size, value) at [EDI+8] (or at opnd)
        self.signed = kind != "m4"
        self.size = size
        self.a, self.b = a & MASK[size], b & MASK[size]
        o = opnd or "[edi+8]"
        if kind in ("af", "i69", "i6b"):
            dest = dest or R32[k % 5]
            src = src or R32[(k * 3 + 1) % 5]
            d = dest if size == 32 else R16[dest]
            s = src if size == 32 else R16[src]
            self.dest = dest
            if kind == "af":
                put(self.regs, dest, size, a)
                if mem:
                    self.memval = (size, b)
                    self.line = "imul %s, %s %s" % (d, SZ[size], o)
                else:
                    if src == dest:              # one register: a x a
                        self.b = self.a
                    else:
                        put(self.regs, src, size, b)
                    self.line = "imul %s, %s" % (d, s)
            else:
                if kind == "i6b":
                    imm = b if -0x80 <= b < 0x80 else sext(b, 8)
                    self.b = imm & MASK[size]
                    immtxt = "byte %d" % imm
                else:
                    immtxt = "strict %s 0x%X" % (SZ[size], b & MASK[size])
                if mem:
                    self.memval = (size, a)
                    self.line = "imul %s, %s %s, %s" % (d, SZ[size], o, immtxt)
                else:
                    put(self.regs, src, size, a)
                    self.line = "imul %s, %s, %s" % (d, s, immtxt)
        else:
            op = "imul" if kind == "m5" else "mul"
            self.dest = "eax"
            put(self.regs, "eax", size, a)
            if mem:
                self.memval = (size, b)
                self.line = "%s %s %s" % (op, SZ[size], o)
            elif size == 8:
                rm = rm or F6_RM[k % len(F6_RM)]
                r32, sh = R8[rm]
                if rm == "al":
                    self.b = self.a
                else:
                    put(self.regs, r32, 8, b, sh)
                self.line = "%s %s" % (op, rm)
            else:
                rm = rm or F7_RM[k % len(F7_RM)]
                if rm == "eax":
                    self.b = self.a
                else:
                    put(self.regs, rm, size, b)
                self.line = "%s %s" % (op, rm if size == 32 else R16[rm])

    def ovf(self):
        return overflows(self.a, self.b, self.size, self.signed)


class Gen:
    def __init__(self):
        self.a = []
        self.n = 0
        self.lab = 0
        self.words = 0

    def w(self, s):
        self.a.append(s)

    def run(self, title, case, flags, pre=(), post=(), twice=False, fault=False, resume=False, extra_mem=(),
            regs=None, memaddr=None):
        """one run: case (a Case, or None with regs given), the lines before (pre) and after (post) the multiply"""
        w = self.w
        self.n += 1
        self.lab += 1
        k = self.n - 1
        blk = DATA + (k % 64) * 0x40
        w("; run %d: %s" % (k, title))
        if twice:
            w("    mov ebp, 2")
            w("L%d:" % self.lab)
        w("    mov edi, 0x%08X" % blk)
        if case is not None and case.memval is not None:
            size, v = case.memval
            junk = 0xCDCDCDCD & ~MASK[size] & 0xFFFFFFFF
            if memaddr is None:
                w("    mov dword [edi+8], 0x%08X" % (junk | v))
            else:
                w("    mov %s [0x%08X], 0x%X" % (SZ[size], memaddr, v))
        for addr, size, v in extra_mem:
            w("    mov %s [0x%08X], 0x%X" % (SZ[size], addr, v))
        w("    mov dword [edi+12], 0x%08X" % ((0x0F0F00FF ^ (k * 0x01010101)) & 0xFFFFFFFF))
        if fault:
            w("    mov dword [PTE_FAULT], 0            ; the page absent")
            w("    mov eax, cr3")
            w("    mov cr3, eax")
        r = dict(case.regs) if case is not None else dict(BASE)
        if regs:
            r.update(regs)
        for name in R32:
            w("    mov %s, 0x%08X" % (name, r[name]))
        if resume:
            w("    mov dword [RESUME], R%d" % self.lab)
        w("    push dword 0x%X" % flags)
        w("    popfd")
        for l in pre:
            w("    " + l)
        if case is not None:
            w("    " + case.line)
        for l in post:
            w("    " + l)
        if resume:
            w("R%d:" % self.lab)
        w("    call emit")
        self.words += 8 * (2 if twice else 1)
        if twice:
            w("    dec ebp")
            w("    jnz L%d" % self.lab)


FOLLOWERS = [
    ("jo", ["jo $+3", "inc esi"]), ("jno", ["jno $+3", "inc esi"]), ("jc", ["jc $+3", "inc esi"]),
    ("jnc", ["jnc $+3", "inc esi"]), ("jl", ["jl $+3", "inc esi"]), ("jge", ["jge $+3", "inc esi"]),
    ("jle", ["jle $+3", "inc esi"]), ("jg", ["jg $+3", "inc esi"]), ("into", ["into"]),
    ("adc r,r", ["adc esi, edi"]), ("sbb r,imm8", ["sbb esi, byte 3"]), ("adc m,r", ["adc [edi+12], edi"]),
    ("rcl r,1", ["rcl esi, 1"]), ("rcr r,cl", ["rcr esi, cl"]), ("seto m", ["seto byte [edi+12]"]),
    ("setc m", ["setc byte [edi+13]"]), ("lahf", ["lahf"]), ("cmc", ["cmc"]), ("salc", ["db 0xD6"]),
    ("pushfd", ["pushfd", "pop esi"]),
]
FAR_FOLLOWERS = ["jo", "jnc", "jg", "into", "seto m", "lahf", "salc"]

# part E: an overflowing and a non-overflowing pair per kind and size
E_PAIRS = {
    ("s", 32): [(0x40000000, 2), (0x00001234, 0x10)], ("u", 32): [(0x80000000, 2), (5, 7)],
    ("s", 16): [(0x4000, 2), (0x12, 0x34)], ("u", 16): [(0x8000, 2), (5, 7)],
    ("s", 8): [(0x40, 2), (5, 7)], ("u", 8): [(0x80, 2), (5, 7)],
}


def main():
    out = sys.argv[1]
    g = Gen()
    w = g.w
    w("; p2i_fmul.asm - generated by gen_p2i_fmul.py (P2i Lab, the Fast core's fast IMUL / MUL): see the generator's text.")
    w("; Every run writes eight words to port E4 (twice for parts I and J); status port E0: 01 at the end.")
    w("BITS 32")
    w("ORG 0")
    w("STATUS_PORT equ 0xE0")
    w("DATA_PORT   equ 0xE4")
    w("RES         equ 0x0005F000")
    w("RESUME      equ 0x0005F0F0")
    w("PF_COUNT    equ 0x0005F0F4")
    w("OF_COUNT    equ 0x0005F0F8")
    w("DE_COUNT    equ 0x0005F0FC")
    w("FAULT_PAGE  equ 0x%08X" % FAULT_PAGE)
    w("PTE_FAULT   equ 0x000011B8             ; PTE of page 6Eh (page directory at 0, first table at 1000h)")
    w("PTE_RW      equ 0x0006E027             ; present, writable, user, accessed")
    w("")
    w("align 8")
    w("gdt:")
    w("    dq 0")
    w("    dq 0x00cf9b010000ffff                 ; 08h: code, base 00010000h")
    w("    dq 0x00cf93000000ffff                 ; 10h: data, base 0")
    w("gdt_end:")
    w("gdt_desc:")
    w("    dw gdt_end - gdt - 1")
    w("    dd 0x00010000 + gdt")
    w("align 8")
    w("idt:")
    gates = {0: "de_handler", 4: "of_handler", 6: "bad_handler", 13: "bad_handler", 14: "pf_handler"}
    for v in range(15):
        if v in gates:
            w("    dw %s, 0x0008" % gates[v])
            w("    db 0, 0x8e")
            w("    dw 0")
        else:
            w("    dq 0")
    w("idt_end:")
    w("idt_desc:")
    w("    dw idt_end - idt - 1")
    w("    dd 0x00010000 + idt")
    w("")
    w("; #PF: count it, make the page present, return to the instruction")
    w("pf_handler:")
    w("    push eax")
    w("    inc dword [PF_COUNT]")
    w("    mov dword [PTE_FAULT], PTE_RW")
    w("    mov eax, cr3")
    w("    mov cr3, eax")
    w("    pop eax")
    w("    add esp, 4")
    w("    iretd")
    w("; #OF (INTO, a trap): count it")
    w("of_handler:")
    w("    inc dword [OF_COUNT]")
    w("    iretd")
    w("; #DE: count it, skip the division (the run's resume address in RESUME)")
    w("de_handler:")
    w("    push eax")
    w("    inc dword [DE_COUNT]")
    w("    mov eax, [RESUME]")
    w("    mov [esp + 4], eax")
    w("    pop eax")
    w("    iretd")
    w("; #UD, #GP: never expected, status EE")
    w("bad_handler:")
    w("    mov al, 0xEE")
    w("    out STATUS_PORT, al")
    w("    hlt")
    w("")
    w("times 0x400 - ($ - $$) db 0xCC")
    w("start:")
    w("    cli")
    w("    lgdt [cs:gdt_desc]")
    w("    lidt [cs:idt_desc]")
    w("    mov esp, 0x00070000")
    w("    mov dword [PF_COUNT], 0")
    w("    mov dword [OF_COUNT], 0")
    w("    mov dword [DE_COUNT], 0")
    w("    mov dword [PTE_FAULT], PTE_RW")
    w("    mov eax, cr3")
    w("    mov cr3, eax")

    k = 0
    # part A: every form, size and pair, from both flag sets
    for name, kind, sizes, mem in FORMS:
        for size in sizes:
            if kind == "i6b":
                avals = [p[0] for p in PAIRS[size]]
                pairs = [(avals[(i * 5 + j) % len(avals)], imm) for i, imm in enumerate(IMM8) for j in range(3)]
            else:
                pairs = PAIRS[size]
            for a, b in pairs:
                for fl in (0x8D7, 0x002):
                    c = Case(kind, size, mem, a, b, k)
                    g.run("A %s %d %08X x %08X%s, flags %03X: %s" % (name, size, a & MASK[size], b & MASK[size],
                          " (overflow)" if c.ovf() else "", fl, c.line), c, fl)
                    k += 1
    # part E: the followers at distance 0 (all) and 1 (some)
    for name, kind, sizes, mem in FORMS:
        for size in sizes:
            sg = "u" if kind == "m4" else "s"
            for (a, b), fl in zip(E_PAIRS[(sg, size)], (0x002, 0x8D7)):
                for dist in (0, 1):
                    for fname, flines in FOLLOWERS:
                        if dist == 1 and fname not in FAR_FOLLOWERS:
                            continue
                        dest = R32[k % 4]          # never ESI, the followers' register
                        src = R32[(k + 1) % 4]
                        rm = ["ebx", "ecx", "edx"][k % 3] if size != 8 else ["bl", "bh", "cl", "ah"][k % 4]
                        c = Case(kind, size, mem, a, b, k, dest=dest, src=src, rm=rm)
                        post = (["lea esi, [esi+3]"] if dist else []) + flines
                        g.run("E %s %d%s then %s, distance %d: %s" % (name, size, " (overflow)" if c.ovf() else "",
                              fname, dist, c.line), c, fl, post=post)
                        k += 1
    # part F: an address built from the product (PROD = 60000h)
    f_cases = [
        (Case("af", 32, False, 0x00018000, 4, 0, dest="eax", src="ebx"), "eax"),
        (Case("af", 32, False, 0xFFFE8000, 0xFFFFFFFC, 0, dest="ecx", src="edx"), "ecx"),   # -18000h x -4
        (Case("i6b", 32, False, 0x00018000, 4, 0, dest="ebx", src="esi"), "ebx"),
        (Case("i69", 32, False, 0x00006000, 0x10, 0, dest="edx", src="eax"), "edx"),
        (Case("af", 32, True, 0x00030000, 2, 0, dest="esi"), "esi"),
        (Case("i6b", 32, True, 0x00018000, 4, 0, dest="eax"), "eax"),
    ]
    for c, d in f_cases:
        other = "esi" if d != "esi" else "ecx"
        for fname, flines in [("load", ["mov %s, [%s+8]" % (other, d)]),
                              ("store", ["mov [%s+12], edi" % d, "mov %s, [0x%08X]" % (other, PROD + 12)]),
                              ("alu load", ["add %s, [%s+8]" % (other, d)]),
                              ("push", ["push dword [%s+8]" % d, "pop %s" % other]),
                              ("lea", ["lea %s, [edi+%s*4]" % (other, d)])]:
            g.run("F %s then %s" % (c.line, fname), c, 0x002, post=flines,
                  extra_mem=[(PROD + 8, 32, 0x600D0000 + k), (PROD + 12, 32, 0x0)])
            k += 1
    for size, kind in ((32, "m4"), (32, "m5")):
        c = Case(kind, size, False, 0x00006000, 0x10, 0, rm="ebx")             # EDX:EAX = 60000h
        for fname, flines in [("load [edx+60000h]", ["mov esi, [edx+0x60008]"]), ("load [eax]", ["mov esi, [eax+8]"]),
                              ("store [eax]", ["mov [eax+12], edi", "mov esi, [0x%08X]" % (PROD + 12)]),
                              ("lea", ["lea esi, [eax+edx*4]"])]:
            g.run("F %s then %s" % (c.line, fname), c, 0x002, post=flines,
                  extra_mem=[(PROD + 8, 32, 0x600D0000 + k), (PROD + 12, 32, 0x0)])
            k += 1
    # part G: other successors
    g_forms = [("0F AF r,r", "af", 32, False), ("0F AF r,m", "af", 32, True), ("69 r,r,imm", "i69", 16, False),
               ("6B r,m,imm8", "i6b", 32, True), ("F7 /5 r", "m5", 32, False), ("F7 /4 m", "m4", 32, True),
               ("F7 /4 r", "m4", 16, False), ("F6 /4 r", "m4", 8, False), ("F6 /5 m", "m5", 8, True)]
    for name, kind, size, mem in g_forms:
        for a, b in ((0x12345678 & MASK[size], 0x9ABC & MASK[size]), (0x40000000 & MASK[size], 2)):
            succ = [("add dest", ["add esi, %s"]), ("cmp dest", ["cmp %s, edi"]), ("mov edx", ["mov esi, edx"]),
                    ("mov ah", ["mov cl, ah"]), ("aad", ["aad"]), ("aam", ["aam"]),
                    ("div", ["div esi"]), ("idiv", ["idiv esi"]),
                    ("mul 32", ["imul ecx, edi"]), ("mul 8", ["mul bl"]), ("pushad", ["pushad", "mov esi, [esp+28]",
                    "add esi, [esp+20]", "add esi, [esp+16]", "add esp, 32"]), ("xchg", ["xchg %s, esi"]),
                    # the product shifted right behind (one-word shifts in the Fast core: sh1c)
                    ("shl dest imm", ["shl %s, 3"]), ("ror dest 1", ["ror %s, 1"]), ("sar edx imm", ["sar edx, 7"]),
                    ("rol eax 1", ["rol eax, 1"])]
            for sname, slines in succ:
                c = Case(kind, size, mem, a, b, k, dest="ebx" if kind != "m4" and kind != "m5" else None,
                         src="ecx", rm="ecx" if size != 8 else "ch")
                d = c.dest
                lines = [l % ((d,) * l.count("%s")) if "%s" in l else l for l in slines]
                # DIV / IDIV ESI: EDX (not an operand here) small, so that most quotients fit
                regs = {"esi": 0x00010007, "edx": 0x00000005} if sname in ("div", "idiv") else None
                g.run("G %s %d then %s: %s" % (name, size, sname, c.line), c, 0x8D7, post=lines,
                      resume=sname in ("div", "idiv"), regs=regs)
                k += 1
    # back to back: 32-32, 32-8, 8-32, IMUL-DIV-IMUL
    for title, lines in [("32 then 32", ["imul eax, ebx", "imul ecx, edx"]), ("32 then 8", ["imul eax, ebx", "mul bl"]),
                         ("8 then 32", ["mul bl", "imul ecx, edx"]), ("F7 then F7", ["mul ebx", "imul edx"]),
                         ("8 then 8", ["mul bl", "imul ah"]), ("16 then 32", ["imul ax, bx", "imul eax, ecx"]),
                         ("imul div imul", ["imul eax, ebx", "div esi", "imul eax, ebx"]),
                         ("mul m then imul m", ["mov dword [edi+8], 0x87654321", "mul dword [edi+8]",
                                                "imul eax, [edi+8]"])]:
        for regs in ({"eax": 0x00012345, "ebx": 0x00000123, "ecx": 0xFFFFFFFD, "edx": 0x00000003, "esi": 0x00000007},
                     {"eax": 0x80000001, "ebx": 0xFFFFFFFF, "ecx": 0x40000000, "edx": 0x00000004, "esi": 0x7FFFFFFF}):
            g.run("G back to back %s" % title, None, 0x002, post=lines, regs=regs, resume="div" in title,
                  extra_mem=[])
            k += 1
    # part H: predecessors that write an operand
    h_forms = [("0F AF r,r", "af", 32), ("69 r,r,imm", "i69", 32), ("6B r,r,imm8", "i6b", 32), ("F7 /5 r", "m5", 32),
               ("F7 /4 r", "m4", 32), ("F6 /4 r", "m4", 8), ("0F AF r,r", "af", 16)]
    for name, kind, size in h_forms:
        c0 = Case(kind, size, False, 0x00012345 & MASK[size], 0x00000ABC & MASK[size], 0, dest="eax", src="ebx",
                  rm="ebx" if size != 8 else "bh")
        for target in ("src", "dest"):
            if kind in ("af",):
                r = "ebx" if target == "src" else "eax"
            elif kind in ("i69", "i6b"):
                r = "ebx" if target == "src" else "eax"   # the source is EBX, the destination EAX
            else:
                r = "ebx" if target == "src" else "eax"   # F7 / F6: the r/m register EBX / BH, the implicit EAX / AL
            r16 = R16[r]
            r8 = "bh" if r == "ebx" else "ah"
            preds = [("add r,r", ["add %s, ecx" % r]), ("mov r,m", ["mov %s, [edi+12]" % r]),
                     ("add r,m", ["add %s, [edi+12]" % r]), ("pop r", ["push ecx", "pop %s" % r]),
                     ("shl r,1", ["shl %s, 1" % r]), ("shl r,cl", ["shl %s, cl" % r]),
                     ("mov r16", ["mov %s, 0x8001" % r16]), ("mov r8 high", ["mov %s, 0x81" % r8]),
                     ("fast imul", ["imul %s, ecx" % r])]
            for pname, plines in preds:
                g.run("H %s %d, %s writes the %s: %s" % (name, size, pname, target, c0.line), c0, 0x002, pre=plines)
                k += 1
    # part I: the memory operand, twice each
    i_forms = [("0F AF r,m", "af", 32), ("0F AF r,m", "af", 16), ("69 r,m,imm", "i69", 32), ("69 r,m,imm", "i69", 16),
               ("6B r,m,imm8", "i6b", 32), ("6B r,m,imm8", "i6b", 16), ("F7 /5 m", "m5", 32), ("F7 /5 m", "m5", 16),
               ("F7 /4 m", "m4", 32), ("F7 /4 m", "m4", 16), ("F6 /5 m", "m5", 8), ("F6 /4 m", "m4", 8)]
    for name, kind, size in i_forms:
        a, b = (0xFFFF8001 & MASK[size], 0x00017FFF & MASK[size])
        for var in ("warm", "cold", "line", "page", "fs", "a16", "sib"):
            opnd = {"line": "[edi+0x0F]", "page": "[0x0005FFFE]", "fs": "[fs:edi+8]", "a16": "[bx+di]",
                    "sib": "[edi+ecx*4-8]"}.get(var)
            c = Case(kind, size, True, a, b, k, dest="edx" if var == "a16" else "esi", opnd=opnd)
            v = c.memval[1]                 # the memory operand's value
            pre, post, regs, maddr = [], [], None, None
            if var == "cold":
                pre = ["wbinvd"]
            elif var == "line":
                # across a cache line: written through EDI by the run's own line (no [EDI+8] write)
                c.memval = None
                pre = ["mov %s [edi+0x0F], 0x%X" % (SZ[size], v)]
            elif var == "page":
                maddr = 0x0005FFFE          # across the page at 60000h, both present
            elif var == "a16":
                # 67h: [BX+DI] with BX = A000h, DI = 8 (EDI, the run's block pointer, saved around it)
                c.memval = None
                regs = {"ebx": LOW16}
                pre = ["mov %s [0x%08X], 0x%X" % (SZ[size], LOW16 + 8, v), "push edi", "mov edi, 8"]
                post = ["pop edi"]
            elif var == "sib":
                regs = {"ecx": 0x00000004}  # [EDI + 4 * 4 - 8] = [EDI + 8]
            g.run("I %s %d %s: %s" % (name, size, var, c.line), c, 0x002 if var in ("warm", "line", "fs") else 0x8D7,
                  pre=pre, post=post, twice=True, regs=regs, memaddr=maddr)
            k += 1
    # part J: a page fault on the memory operand, twice each
    for name, kind, size in i_forms:
        a, b = (0x80000003 & MASK[size], 0x00000101 & MASK[size])
        c = Case(kind, size, True, a, b, k, dest="ecx", opnd="[FAULT_PAGE+0x10]")
        g.run("J %s %d on the absent page: %s" % (name, size, c.line), c, 0x002, twice=True, fault=True,
              memaddr=FAULT_PAGE + 0x10)
        k += 1
    for title, lines, regs, mem in [
            ("imul eax,[eax]", ["imul eax, [eax]"], {"eax": FAULT_PAGE + 0x20}, [(FAULT_PAGE + 0x20, 32, 0x00000003)]),
            ("imul ebx,[ebx],5", ["imul ebx, [ebx], 5"], {"ebx": FAULT_PAGE + 0x24}, [(FAULT_PAGE + 0x24, 32, 0x40000001)]),
            ("mul dword misaligned, second page absent", ["mul dword [FAULT_PAGE-2]"], {"eax": 0x00000007},
             [(FAULT_PAGE - 4, 32, 0x12345678), (FAULT_PAGE, 32, 0x9ABCDEF0)]),
            ("imul ax word misaligned, second page absent", ["imul ax, [FAULT_PAGE-1]"], {"eax": 0xA5A50003},
             [(FAULT_PAGE - 4, 32, 0x80FFFFFF), (FAULT_PAGE, 32, 0x00000001)]),
            ("imul esi,[edi] 6B, second page absent", ["imul esi, [FAULT_PAGE-3], byte -2"], {},
             [(FAULT_PAGE - 4, 32, 0x44332211), (FAULT_PAGE, 32, 0x88776655)])]:
        # the values are written while the page is present, then it is made absent
        g.run("J %s" % title, None, 0x8D7, post=lines, regs=regs, twice=True, fault=True, extra_mem=mem)
        k += 1
    # part K: a REP prefix (ignored)
    for line in ("imul eax, ebx", "imul ecx, [edi+8], byte 3", "mul ebx", "imul bl"):
        g.run("K rep %s" % line, None, 0x002, post=["mov dword [edi+8], 0x00000123", "db 0xF3", line],
              regs={"eax": 0x00012345, "ebx": 0x80054321, "ecx": 0x00000007})
        k += 1

    w("    mov al, 1")
    w("    out STATUS_PORT, al")
    w("    hlt")
    w("")
    w("; emit: the flags (pushed here), EAX, EBX, ECX, EDX, ESI, [EDI+12], the counts (#OF << 16 | #DE << 8 | #PF)")
    w("emit:")
    w("    pushfd")
    w("    mov [RES + 4], eax")
    w("    mov [RES + 8], ebx")
    w("    mov [RES + 12], ecx")
    w("    mov [RES + 16], edx")
    w("    mov [RES + 20], esi")
    w("    mov eax, [edi+12]")
    w("    mov [RES + 24], eax")
    w("    mov eax, [OF_COUNT]")
    w("    shl eax, 8")
    w("    or eax, [DE_COUNT]")
    w("    shl eax, 8")
    w("    or eax, [PF_COUNT]")
    w("    mov [RES + 28], eax")
    w("    pop eax")
    w("    and eax, 0x8D5")
    w("    mov [RES], eax")
    w("    mov dx, DATA_PORT")
    for i in range(8):
        w("    mov eax, [RES + %d]" % (4 * i))
        w("    out dx, eax")
    w("    ret")
    open(os.path.join(out, "p2i_fmul.asm"), "w", newline="\n").write("\n".join(g.a) + "\n")
    open(os.path.join(out, "p2i_fmul.json"), "w", newline="\n").write(JSON)
    print("p2i_fmul: %d runs, %d words" % (g.n, g.words))


if __name__ == "__main__":
    main()
