#!/usr/bin/env python3
"""gen_p2i_regform.py OUT_DIR: writes p2i_regform.asm / .json, the check of regform (the Fast core,
P2I_CORE_FAST: the D2 hold no longer reads the r/m register of a hardwired register form as an address
base, so such an instruction may follow a load of that register at once, its register read through the
load's write-back bypass).

Every run: known values in the registers, the memory and the carry (a subroutine; every third run then
WBINVD, so that the producer's load misses the cache), a PRODUCER of register R (a plain load of a dword,
a word, a low or a high byte, MOVZX / MOVSX from memory, POP, an ALU load ADD / ADC / XOR r,[m], XCHG and
IMUL with memory, LODSD, a byte ALU load; a MOV r,imm for reference), then, right after it or one
instruction later, a READER that
names R (or its word / byte) in its ModR/M r/m field with mod = 11: the two-operand ALU forms both ways
(01-type r/m = R as the destination, 03-type r/m = R as the source, raw bytes), TEST, CMP, INC / DEC /
NOT / NEG (FF /0 /1, F7 /2 /3), an immediate (83, 81, F7 /0, 80), MOV both ways, MOV r/m,imm (C7 C0),
shifts by an immediate, by 1 and by CL, SHLD / SHRD (immediate, CL), MOVZX / MOVSX of a register, some with a 67 prefix
(a 16-bit address size names BX / SI / DI / BP for that r/m), plus readers naming R in the reg field and
memory forms using R as their address base (these keep the hold). Then the eight words: the flags, EAX,
EBX, ECX, EDX, ESI, EDI, EBP.

The check is the comparison of two cores word for word (all_cmp2.sh words: the same core with
+p2i_regform_off, or one without the change, against the core with it). Status port E0: 01 at the end."""
import os, sys

REGS32 = ["eax", "ecx", "edx", "ebx", "esp", "ebp", "esi", "edi"]
REGS16 = ["ax", "cx", "dx", "bx", "sp", "bp", "si", "di"]
REGS8 = ["al", "cl", "dl", "bl", "ah", "ch", "dh", "bh"]
NUM = {r: i for i, r in enumerate(REGS32)}

VALUES = [0x80000001, 0x7FFFFFFF, 0x00000000, 0xFFFF8000, 0x12345678, 0x000000FF, 0xFFFFFFFF, 0x00010080]

JSON = """{
  "asm": "p2i_regform.asm",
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
  "cycles": 8000000,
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


def modrm(reg, rm):
    return 0xC0 | (reg << 3) | rm


def db(*b):
    return "db " + ", ".join("0x%02X" % x for x in b)


def producers(r):
    """(name, lines) writing register r (a dword register name); EDI is the memory base"""
    n = NUM[r]
    p = [
        ("mov imm", ["mov %s, 0x%08X" % (r, 0x0BADF00D)]),
        ("load32", ["mov %s, [edi+8]" % r]),
        ("load16", ["mov %s, [edi+12]" % REGS16[n]]),
        ("pop", ["push dword [edi+8]", "pop %s" % r]),
        ("movzx", ["movzx %s, byte [edi+9]" % r]),
        ("movsx", ["movsx %s, word [edi+10]" % r]),
        ("alu load", ["add %s, [edi+8]" % r]),
        ("adc load", ["adc %s, [edi+12]" % r]),
        ("xor load", ["xor %s, [edi+8]" % r]),
        ("xchg load", ["xchg %s, [edi+8]" % r]),
        ("imul load", ["imul %s, [edi+12]" % r]),
    ]
    if r == "eax":
        p.append(("lodsd", ["lodsd"]))
    if n < 4:
        p.append(("load8 low", ["mov %s, [edi+13]" % REGS8[n]]))
        p.append(("load8 high", ["mov %s, [edi+14]" % REGS8[n + 4]]))
        p.append(("byte alu load", ["sub %s, [edi+15]" % REGS8[n]]))
    return p


def readers(r):
    """register-form readers of r (r/m = r, mod = 11), a few reg-field ones and memory forms using r"""
    n = NUM[r]
    o = (n + 3) % 8 if (n + 3) % 8 not in (4, 7) else 3          # the other operand: not ESP, not EDI
    if o == n:
        o = 1 if n != 1 else 2
    rd = []
    for op01, op03, name in ((0x01, 0x03, "add"), (0x29, 0x2B, "sub"), (0x21, 0x23, "and"),
                             (0x09, 0x0B, "or"), (0x31, 0x33, "xor"), (0x11, 0x13, "adc"),
                             (0x19, 0x1B, "sbb"), (0x39, 0x3B, "cmp")):
        rd.append((name + " r/m dst", [db(op01, modrm(o, n))]))
        rd.append((name + " r/m src", [db(op03, modrm(o, n))]))
    rd += [
        ("add16 r/m dst", [db(0x66, 0x01, modrm(o, n))]),
        ("cmp16 r/m src", [db(0x66, 0x3B, modrm(o, n))]),
        ("test r/m", [db(0x85, modrm(o, n))]),
        ("test self", [db(0x85, modrm(n, n))]),
        ("inc ff", [db(0xFF, modrm(0, n))]),
        ("dec ff", [db(0xFF, modrm(1, n))]),
        ("not", [db(0xF7, modrm(2, n))]),
        ("neg", [db(0xF7, modrm(3, n))]),
        ("add imm8", [db(0x83, modrm(0, n), 0x7F)]),
        ("cmp imm8", [db(0x83, modrm(7, n), 0x80)]),
        ("and imm8", [db(0x83, modrm(4, n), 0xF0)]),
        ("add imm32", [db(0x81, modrm(0, n), 0x01, 0x00, 0x00, 0x80)]),
        ("cmp imm32", [db(0x81, modrm(7, n), 0xFF, 0xFF, 0xFF, 0x7F)]),
        ("test imm32", [db(0xF7, modrm(0, n), 0x00, 0x80, 0x00, 0x80)]),
        ("sub16 imm8", [db(0x66, 0x83, modrm(5, n), 0x01)]),
        ("mov r/m dst", [db(0x89, modrm(o, n))]),
        ("mov r/m src", [db(0x8B, modrm(o, n))]),
        ("mov imm c7", [db(0xC7, modrm(0, n), 0x44, 0x33, 0x22, 0x11)]),
        ("shl imm", [db(0xC1, modrm(4, n), 0x03)]),
        ("sar imm", [db(0xC1, modrm(7, n), 0x05)]),
        ("rol 1", [db(0xD1, modrm(0, n))]),
        ("shr cl", [db(0xD3, modrm(5, n))]),                         # CL = 5
        ("shld", [db(0x0F, 0xA4, modrm(o, n), 0x04)]),
        ("shrd src", [db(0x0F, 0xAC, modrm(n, o), 0x0C)]),
        ("shld cl", [db(0x0F, 0xA5, modrm(o, n))]),
        ("movzx r16", [db(0x0F, 0xB7, modrm(o, n))]),
        ("movsx r16", [db(0x0F, 0xBF, modrm(o, n))]),
        ("a16 add", [db(0x67, 0x01, modrm(o, n))]),
        ("a16 cmp imm8", [db(0x67, 0x83, modrm(7, n), 0x01)]),
        ("a16 test", [db(0x67, 0x85, modrm(n, n))]),
        ("reg add", [db(0x03, modrm(n, o))]),
        ("reg mov", [db(0x89, modrm(n, o))]),
        ("base lea", ["lea ebp, [%s+%s*2+5]" % (r, r)]),
    ]
    if n < 4:
        rd += [
            ("add8 r/m dst", [db(0x00, modrm(o if o < 4 else 3, n))]),
            ("cmp8 high", [db(0x80, modrm(7, n + 4), 0x34)]),
            ("add8 high dst", [db(0x00, modrm(o if o < 4 else 3, n + 4))]),
            ("test8 low/high", [db(0x84, modrm(n + 4, n))]),
            ("movzx r8", [db(0x0F, 0xB6, modrm(o, n + 4))]),
            ("inc8 fe", [db(0xFE, modrm(0, n))]),
        ]
    return rd


class Gen:
    def __init__(self):
        self.a = []
        self.n = 0

    def w(self, s):
        self.a.append(s)

    def run(self, k, r, prod, reader, dist):
        w = self.w
        self.n += 1
        v = VALUES[k % len(VALUES)]
        addr = 0x00044000 + (k % 64) * 0x40
        w("; run %d: %s then %s of %s, distance %d" % (self.n - 1, prod[0], reader[0], r, dist))
        w("    mov edi, 0x%08X" % addr)
        w("    mov eax, 0x%08X" % v)
        w("    call setup")
        if k % 3 == 1:
            w("    wbinvd")                    # a cold run: the producer's load misses the cache
        w("    stc" if k % 2 else "clc")
        for l in prod[1]:
            w("    " + l)
        if dist:
            w("    lea ebp, [ebp+3]" if reader[0] not in ("base load", "base lea") else "nop")
        for l in reader[1]:
            w("    " + l)
        w("    call emit")


def main():
    out = sys.argv[1]
    g = Gen()
    w = g.w
    w("; p2i_regform.asm - generated by gen_p2i_regform.py (P2i Lab, regform check): see the generator's text.")
    w("; Every run writes eight words to port E4; status port E0: 01 at the end.")
    w("BITS 32")
    w("ORG 0")
    w("STATUS_PORT equ 0xE0")
    w("DATA_PORT   equ 0xE4")
    w("RES         equ 0x00043800")
    w("times 0x400 - ($ - $$) db 0xCC")
    w("start:")
    w("    mov esp, 0x00070000")
    k = 0
    for r in ("eax", "ebx", "edx", "esi"):
        for prod in producers(r):
            for reader in readers(r):
                for dist in ((0, 1) if prod[0] in ("load32", "alu load", "pop") else (0,)):
                    g.run(k, r, prod, reader, dist)
                    k += 1
    # memory forms using R as their address base right after its load (these keep the hold): R gets an
    # address (the dword at [EDI], EDI + 30h, where R held EDI + 20h), then a load, an ALU load or a store
    # through it: a stale base would read EDI + 20h, or store to EDI + 24h, not to EDI + 34h
    for r in ("eax", "ebx", "edx", "esi"):
        n = NUM[r]
        for prod in (("load addr", ["mov %s, [edi]" % r]), ("pop addr", ["push dword [edi]", "pop %s" % r]),
                     ("alu load addr", ["mov %s, 0" % r, "add %s, [edi]" % r])):
            for reader in (("base load", ["mov ebp, [%s+0]" % r]), ("base alu load", ["add ebp, [%s+0]" % r]),
                           ("base store", ["mov [%s+4], ecx" % r, "mov ebp, [edi+0x34]"])):
                for dist in (0, 1):
                    g.run(k, r, prod, reader, dist)
                    k += 1
    w("    mov al, 1")
    w("    out STATUS_PORT, al")
    w("    hlt")
    w("")
    w("; setup: [EDI+8] = EAX, [EDI+12] = EAX ^ 5A5AA5A5h, [EDI] = EDI + 30h, [EDI+20h] = EDI + 13579BDFh,")
    w("; [EDI+30h] = EDI + 2468ACE0h, [EDI+24h] = [EDI+34h] = 0; EAX, EBX, EDX, ESI = EDI + 20h, ECX = 5, EBP = 0")
    w("setup:")
    w("    mov [edi+8], eax")
    w("    xor eax, 0x5A5AA5A5")
    w("    mov [edi+12], eax")
    w("    lea eax, [edi+0x13579BDF]")
    w("    mov [edi+0x20], eax")
    w("    lea eax, [edi+0x2468ACE0]")
    w("    mov [edi+0x30], eax")
    w("    xor eax, eax")
    w("    mov [edi+0x24], eax")
    w("    mov [edi+0x34], eax")
    w("    lea eax, [edi+0x30]")
    w("    mov [edi], eax")
    w("    lea eax, [edi+0x20]")
    w("    mov ebx, eax")
    w("    mov edx, eax")
    w("    mov esi, eax")
    w("    mov ecx, 5")
    w("    xor ebp, ebp")
    w("    ret")
    w("")
    w("; emit: the flags (pushed here), EAX, EBX, ECX, EDX, ESI, EDI, EBP")
    w("emit:")
    w("    pushfd")
    w("    mov [RES + 4], eax")
    w("    mov [RES + 8], ebx")
    w("    mov [RES + 12], ecx")
    w("    mov [RES + 16], edx")
    w("    mov [RES + 20], esi")
    w("    mov [RES + 24], edi")
    w("    mov [RES + 28], ebp")
    w("    pop eax")
    w("    and eax, 0x8D5")
    w("    mov [RES], eax")
    w("    mov dx, DATA_PORT")
    for i in range(8):
        w("    mov eax, [RES + %d]" % (4 * i))
        w("    out dx, eax")
    w("    ret")
    open(os.path.join(out, "p2i_regform.asm"), "w", newline="\n").write("\n".join(g.a) + "\n")
    open(os.path.join(out, "p2i_regform.json"), "w", newline="\n").write(JSON)
    print("p2i_regform: %d runs, %d words" % (g.n, 8 * g.n))


if __name__ == "__main__":
    main()
