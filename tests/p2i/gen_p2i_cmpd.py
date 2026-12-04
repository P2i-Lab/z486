#!/usr/bin/env python3
"""gen_p2i_cmpd.py OUT_DIR: writes p2i_cmpd.asm / .json, the check of the direct CMP / TEST (cmpd: the
Fast core, P2I_CORE_FAST, takes CMP and TEST with a memory operand on the direct ALU-load path: flags
only, no register write; the other cores keep their ROM recipes).

Every form: CMP r,[m] / CMP [m],r / TEST [m],r with a dword, word, low-byte and high-byte register
(AH and AL too: AH has the ModR/M number of ESP); CMP [m],imm (81, 66 81, 80, 83 and 66 83: a
sign-extended imm8) and TEST [m],imm (F7, 66 F7, F6). Ten
input pairs chosen for the flags (equal, borrow, signed overflow both ways, the sign bit of each size,
auxiliary carry, TEST giving zero). The memory operand aligned, misaligned inside a line, across a
16-byte line and across a 4 KB page; each first after WBINVD (a miss: the slow path's capture), then
again (a hit). Right after the instruction (its dead slot) a Jcc on a condition that rotates through
B, L, O, Z, P, S, BE, LE, then SETL, PUSHFD, SBB ECX,ECX. Then readers in other orders (SBB, SETcc,
PUSHFD or LAHF first; a write of the register right after: its old value must be compared), producers
of the register right before (MOV, an ALU load, a plain load, POP, a rotate), the register also the
address base, segment overrides, a scaled index, the forms with SP / ESP and a REP prefix (ROM
recipes on every core).

Every run writes five words to port E4 (the flags, EAX, EDX, EBX = the Jcc and SETcc results, ECX = the
SBB result): the check is the comparison of two cores word for word (all_cmp2.sh words: a core without
P2I_CORE_FAST, ROM recipes, against one with it). Status port E0: 01 at the end."""
import os, sys

PAIRS = [   # (memory, register or immediate)
    (0x00000005, 0x00000005),
    (0x00000003, 0x00000007),
    (0x80000000, 0x00000001),
    (0x7FFFFFFF, 0xFFFFFFFF),
    (0x00008000, 0x00000001),
    (0x00000080, 0x00000081),
    (0x12345678, 0x9ABCDEF0),
    (0xFFFFFFFF, 0x00000000),
    (0x0F0F0F0F, 0xF0F0F0F0),
    (0x00000010, 0x0000000F),
]

# (text, register kind or None, immediate kind): register kinds e32 e16 dl dh, al, ah; immediates i32
# i16 i8 s8 (sign-extended imm8)
FORMS = [
    ("cmp edx, [esi]", "e32", None), ("cmp dx, [esi]", "e16", None),
    ("cmp dl, [esi]", "dl", None), ("cmp dh, [esi]", "dh", None),
    ("cmp [esi], edx", "e32", None), ("cmp [esi], dx", "e16", None),
    ("cmp [esi], dl", "dl", None), ("cmp [esi], dh", "dh", None),
    ("test [esi], edx", "e32", None), ("test [esi], dx", "e16", None),
    ("test [esi], dl", "dl", None), ("test [esi], dh", "dh", None),
    ("cmp ah, [esi]", "ah", None), ("cmp [esi], al", "al", None), ("test [esi], ah", "ah", None),
    ("cmp dword [esi], strict dword {imm}", None, "i32"), ("cmp word [esi], strict word {imm}", None, "i16"),
    ("cmp byte [esi], {imm}", None, "i8"), ("cmp dword [esi], byte {imm}", None, "s8"),
    ("cmp word [esi], byte {imm}", None, "s8"),
    ("test dword [esi], {imm}", None, "i32"), ("test word [esi], {imm}", None, "i16"),
    ("test byte [esi], {imm}", None, "i8"),
]
PLACES = [0x100, 0x201, 0x30E, 0xFFE]      # offsets in a page: aligned, in a line, across a line, a page
CONDS = ["b", "l", "o", "z", "p", "s", "be", "le"]

JSON = """{
  "asm": "p2i_cmpd.asm",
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
  "cycles": 6000000,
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


def imm_text(kind, v):
    if kind == "i32":
        return "0x%08X" % v
    if kind == "i16":
        return "0x%04X" % (v & 0xFFFF)
    if kind == "i8":
        return "0x%02X" % (v & 0xFF)
    b = v & 0xFF                     # s8: a signed byte
    return "%d" % (b - 256 if b & 0x80 else b)


def reg_setup(kind, v):
    """the instruction that puts the operand value into its register (EDX, or EAX for AL / AH)"""
    if kind == "dh":
        return "mov edx, 0x%08X" % (0x5A5A00A5 | ((v & 0xFF) << 8))
    if kind in ("al", "ah"):
        return "mov eax, 0x%08X" % (v if kind == "al" else (0x5A5A00A5 | ((v & 0xFF) << 8)))
    return "mov edx, 0x%08X" % v


class Gen:
    def __init__(self):
        self.a = []
        self.n = 0

    def w(self, s):
        self.a.append(s)

    def run(self, mem_addr, mem_val, body, cond, cold, pre=()):
        """one run: the memory operand at mem_addr, then the body lines (the instruction under test and
        whatever must come right before it), the readers, the five words"""
        t = "r%d" % self.n
        self.n += 1
        w = self.w
        w("; run %d" % (self.n - 1))
        w("    mov esi, 0x%08X" % mem_addr)
        w("    mov dword [esi], 0x%08X" % mem_val)
        for l in pre:
            w("    " + l)
        if cold:
            w("    wbinvd")
        w("    mov eax, 0x5A5A5A5A")
        w("    xor ebx, ebx")
        w("    xor ecx, ecx")
        for l in body:
            w("    " + l.replace("%%", "." + t + "_"))
        w("    j%s .%s_j" % (cond, t))
        w("    mov bl, 1")
        w(".%s_j:" % t)
        w("    setl bh")
        w("    pushfd")
        w("    sbb ecx, ecx")
        w("    call emit")

    def run_readers(self, mem_addr, mem_val, body, order):
        """the instruction under test, then readers in another order (its dead slot: the first one)"""
        t = "r%d" % self.n
        self.n += 1
        w = self.w
        w("; run %d (readers %s)" % (self.n - 1, order))
        w("    mov esi, 0x%08X" % mem_addr)
        w("    mov dword [esi], 0x%08X" % mem_val)
        w("    mov eax, 0x5A5A5A5A")
        w("    xor ebx, ebx")
        w("    xor ecx, ecx")
        for l in body:
            w("    " + l)
        if order == "sbb":
            w("    sbb ecx, ecx")      # reads CF, then writes the flags: keep the CMP's in BL via SETcc
            w("    pushfd")
        elif order == "setcc":
            w("    setb bl")
            w("    setle bh")
            w("    pushfd")
            w("    sbb ecx, ecx")
        elif order == "pushfd":
            w("    pushfd")
            w("    setnz bl")
            w("    sbb ecx, ecx")
        elif order == "lahf":
            w("    mov ecx, eax")
            w("    lahf")
            w("    mov bl, ah")
            w("    mov eax, ecx")
            w("    pushfd")
            w("    xor ecx, ecx")
        elif order == "war":
            # the register written right after: the instruction must have compared its old value
            w("    mov edx, 0x77777777")
            w("    mov eax, 0x66666666")
            w("    pushfd")
            w("    sbb ecx, ecx")
        w("    call emit")


def main():
    out = sys.argv[1]
    g = Gen()
    w = g.w
    w("; p2i_cmpd.asm - generated by gen_p2i_cmpd.py (P2i Lab, cmpd check): see the generator's text.")
    w("; Every run writes five words to port E4; status port E0: 01 at the end.")
    w("BITS 32")
    w("ORG 0")
    w("STATUS_PORT equ 0xE0")
    w("DATA_PORT   equ 0xE4")
    w("RES         equ 0x00043800")
    w("times 0x400 - ($ - $$) db 0xCC")
    w("start:")
    w("    mov esp, 0x00070000")
    page = 0x00044000
    # the main sweep: every form, pair and place, cold then warm
    for f, (text, rkind, ikind) in enumerate(FORMS):
        for p, (mv, rv) in enumerate(PAIRS):
            for q, off in enumerate(PLACES):
                if ikind:
                    body = [text.replace("{imm}", imm_text(ikind, rv))]
                else:
                    body = [reg_setup(rkind, rv), text]
                cond = CONDS[(f + p + q) % len(CONDS)]
                addr = page + ((f * 10 + p) % 40) * 0x1000 + off
                for cold in (True, False):
                    g.run(addr, mv, body, cond, cold)
    # readers in other orders, two pairs, aligned and across a line, warm
    for f, (text, rkind, ikind) in enumerate(FORMS):
        for p in (2, 6):
            mv, rv = PAIRS[p]
            body = [text.replace("{imm}", imm_text(ikind, rv))] if ikind else [reg_setup(rkind, rv), text]
            for order in ("sbb", "setcc", "pushfd", "lahf", "war"):
                for off in (0x140, 0x34E):
                    g.run_readers(page + 0x1000 * ((f + p) % 40) + off, mv, body, order)
    # producers of the register right before the instruction (dword and byte register forms)
    for text in ("cmp edx, [esi]", "cmp [esi], edx", "test [esi], edx", "cmp dh, [esi]", "cmp [esi], dl",
                 "cmp [esi], dx"):
        for p in (1, 3, 6):
            mv, rv = PAIRS[p]
            prods = [
                ("mov", ["mov edx, 0x%08X" % rv]),
                ("alu load", ["mov edx, 0x%08X" % ((rv - 0x01010101) & 0xFFFFFFFF), "add edx, [esi+64]"]),
                ("plain load", ["mov edx, [esi+64]", "add edx, 0x%08X" % ((rv - 0x01010101) & 0xFFFFFFFF)]),
                ("plain load last", ["mov edx, [esi+68]"]),
                ("pop", ["push dword 0x%08X" % rv, "pop edx"]),
                ("rotate", ["mov edx, 0x%08X" % (((rv >> 1) | ((rv & 1) << 31)) & 0xFFFFFFFF), "rol edx, 1"]),
                ("byte alu load", ["mov edx, 0x%08X" % rv, "add dh, [esi+64]"]),
            ]
            for name, lines in prods:
                pre = ["mov dword [esi+64], 0x01010101", "mov dword [esi+68], 0x%08X" % rv]
                g.run(page + 0x1000 * (p + 8) + 0x180, mv, lines + [text], CONDS[p % 8], False, pre)
                g.run(page + 0x1000 * (p + 8) + 0x1C0, mv, lines + [text], CONDS[(p + 3) % 8], True, pre)
    # the register is also the address; segment overrides; a scaled index; ESP / SP and REP (ROM recipes)
    specials = [
        ["cmp [esi], esi"], ["cmp esi, [esi]"], ["test [esi], esi"], ["cmp si, [esi]"],
        ["mov edx, 0x00000123", "cmp [es:esi], edx"], ["mov edx, 0x00008001", "cmp [fs:esi], dx"],
        ["mov edx, 0x00000081", "cmp [ss:esi], dl"], ["cmp dword [gs:esi], 0x00000123"],
        ["mov ebx, 2", "mov edx, 0x80000000", "cmp [esi+ebx*4-8], edx"],
        ["mov edi, esi", "cmp byte [edi+1], 0x56"], ["cmp [esi], esp"], ["cmp [esi], sp"],
        ["cmp esp, [esi]"], ["mov edx, 7", "db 0xF3", "cmp [esi], edx"],
        ["mov edx, 7", "db 0xF2", "test [esi], edx"],
        ["mov edx, 0x80000000", "cmp [esi], edx", "cmp [esi+4], edx"],
        ["mov edx, 1", "cmp [esi], edx", "test byte [esi+1], 0x34", "cmp dword [esi], byte -1"],
        ["mov edx, 1", "cmp [esi], edx", "adc edx, [esi]"],
        ["mov edx, 3", "test [esi], edx", "jnz %%nz", "mov edx, 0x1111", "%%nz:"],
    ]
    for k, body in enumerate(specials):
        for p in (0, 2, 6, 7):
            mv, rv = PAIRS[p]
            for cold in (True, False):
                g.run(page + 0x1000 * (20 + k) + 0x200 + 4 * p, mv, body, CONDS[(k + p) % 8], cold,
                      ["mov dword [esi+4], 0x%08X" % rv])
    w("    mov al, 1")
    w("    out STATUS_PORT, al")
    w("    hlt")
    w("")
    w("; emit: the flags pushed by the run (on the stack under the return address), EAX, EDX, EBX, ECX")
    w("emit:")
    w("    mov [RES + 4], eax")
    w("    mov [RES + 8], edx")
    w("    mov [RES + 12], ebx")
    w("    mov [RES + 16], ecx")
    w("    mov eax, [esp + 4]")
    w("    and eax, 0x8D5")
    w("    mov [RES], eax")
    w("    mov dx, DATA_PORT")
    for i in range(5):
        w("    mov eax, [RES + %d]" % (4 * i))
        w("    out dx, eax")
    w("    ret 4")
    open(os.path.join(out, "p2i_cmpd.asm"), "w", newline="\n").write("\n".join(g.a) + "\n")
    open(os.path.join(out, "p2i_cmpd.json"), "w", newline="\n").write(JSON)
    print("p2i_cmpd: %d runs, %d words" % (g.n, 5 * g.n))


if __name__ == "__main__":
    main()
