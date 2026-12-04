#!/usr/bin/env python3
"""gen_p2i_sh1c.py OUT_DIR: writes p2i_sh1c.asm / .json, the check of the one-word shifts of the Fast core
(P2I_CORE_FAST, sh1c): a register shift or rotate by an immediate (C0 / C1) or by 1 (D0 / D1) enters at its
second microcode word (SHIFT2), the first word's state loaded when it issues.

Every run: known values in EAX (A), EBX (B), ECX, EDX, ESI, EBP and in the carry (STC or CLC by run), then
the SHIFT under test, coded byte by byte (so that the assembler cannot pick another form): every operation
(ROL, ROR, RCL, RCR, SHL, SHR, SAL, SAR: RCL / RCR / SAL keep the two-word path and are there for the mix),
the registers EAX, EBX, EBP, AX, BX, BP, AL, AH, BH, the by-1 form and the immediate counts 0, 1, 2, 7, 8, 9,
15, 16, 17, 31, 33, 255. Part A: the whole matrix, followed by an independent instruction (the slot taker) or by
the CALL of the report. Part B: the five one-word operations on EAX, AH, BX and EBP with five counts, each
followed by a reader of its result or of its flags: MOV / ADD of the shifted register, an address (base and
index) built from it, ADC, SBB, JC / JO / JZ / JS, SETC, LAHF, PUSHFD, a second shift of the same register by
1 and by CL, a shift of memory; and the same shifts behind a two-word shift of another size (RCR DL / DX /
EDX by 1). Part C: an older SHL of EDX (one word, or two by CL) whose Z / S at its own size differ from
those at another size, then an independent one-word shift (of another size, or of the same as a control)
that writes no Z / S (a rotate, a count of 0): the older shift's flags retire in the clock after the edge
that loads the younger shift's SHIFT1 state and must keep their own size (+p2i_sh1c_brksize breaks
that). Part D: a producer of the shifted register right before it (MOV, ADD, a byte MOV into AH, loads
warm and cold, an ALU load, POP, LEA, a two-word shift by CL, one-word shifts). Part E: an ALU
instruction's flags behind a one-word rotate or a count of 0. Part F: ESP rotated and restored by one-word
shifts, then PUSH / POP or the report. Part G: a prefixed shift (F3: two words; 26, 67, 66 26: one word)
before a one-word shift. Part H: two independent one-word shifts in a row. Then eight words: the flags,
EAX, EBX, ECX, EDX, ESI, EBP and [EDI+12].

The check is the comparison of two cores word for word (all_cmp2.sh words): the core with the change against
the same core with +p2i_sh1c_off. Status port E0: 01 at the end."""
import os, sys

VALUES = [0x80000001, 0x7FFFFFFF, 0x00000000, 0xFFFFFFFF, 0x12345678, 0x87654321, 0x00008000,
          0x00000080, 0x80808080, 0x01010101, 0xF00FF00F, 0x00F0000F]

JSON = """{
  "asm": "p2i_sh1c.asm",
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

OPS = ["rol", "ror", "rcl", "rcr", "shl", "shr", "sal", "sar"]      # modrm.reg 0..7
ONE_WORD = ["rol", "ror", "shl", "shr", "sar"]
# (name, size, modrm.rm, the 32-bit register that holds it)
REGS = [("eax", 32, 0, "eax"), ("ebx", 32, 3, "ebx"), ("ebp", 32, 5, "ebp"), ("ax", 16, 0, "eax"),
        ("bx", 16, 3, "ebx"), ("al", 8, 0, "eax"), ("ah", 8, 4, "eax"), ("bh", 8, 7, "ebx"),
        ("bp", 16, 5, "ebp")]          # REGS[8]: a word register with bit 2 set (the high view)
COUNTS = ["one", 0, 1, 2, 7, 8, 9, 15, 16, 17, 31, 33, 255]


def shift_bytes(op, size, rm, count):
    """The shift as bytes: C0 / C1 ib or D0 / D1, 66 for a word."""
    modrm = 0xC0 | (OPS.index(op) << 3) | rm
    b = [0x66] if size == 16 else []
    if count == "one":
        b += [0xD0 if size == 8 else 0xD1, modrm]
    else:
        b += [0xC0 if size == 8 else 0xC1, modrm, count]
    return "db " + ", ".join("0x%02X" % x for x in b)


def readers(r32):
    """Part B: the instructions after the shift (r32: the 32-bit register that holds the shifted one)."""
    other = "ecx" if r32 != "ecx" else "edx"
    return [
        ("mov dep", ["mov esi, %s" % r32]),
        ("add dep", ["add esi, %s" % r32]),
        ("lea base", ["lea esi, [%s + %s]" % (r32, other)]),
        ("lea index", ["lea esi, [%s + %s*4]" % (other, r32)]),
        ("adc", ["adc esi, ecx"]),
        ("sbb self", ["sbb esi, esi"]),
        ("jc", ["jc $+3", "inc esi"]),
        ("jo", ["jo $+3", "inc esi"]),
        ("jz", ["jz $+3", "inc esi"]),
        ("js", ["js $+3", "inc esi"]),
        ("setc", ["setc cl"]),
        ("lahf", ["lahf"]),
        ("pushfd", ["pushfd", "pop esi"]),
        ("shift dep 1", ["shr %s, 1" % r32]),
        ("shift dep cl", ["rol %s, cl" % r32]),
        ("shift mem", ["shl dword [edi+12], 3"]),
        ("mov indep", ["mov esi, ecx"]),
    ]


PRE = [None, ("rcr dl 1", ["rcr dl, 1"]), ("rcr dx 1", ["rcr dx, 1"]), ("rcr edx 1", ["rcr edx, 1"])]

# Part C: (older shift, its size, EDX before it). SHL DL,4 of F0h is 0 at byte size, not at word / dword
# size (the value register holds F00h); of 08h it is negative at byte size only; and so on for DX and EDX.
OLDER = [("shl dl, 4", 8, 0x000000F0), ("shl dl, 4", 8, 0x00000008), ("shl dl, 1", 8, 0x00000080),
         ("shl dx, 4", 16, 0x0000F000), ("shl dx, 4", 16, 0x00000800), ("shl dx, 1", 16, 0x00008000),
         ("shl edx, 4", 32, 0x00001000), ("shl edx, 4", 32, 0x00000800),
         ("shl dl, cl", 8, 0x000000F0), ("shl dl, cl", 8, 0x00000008),
         ("shl dx, cl", 16, 0x0000F000), ("shl dx, cl", 16, 0x00000800),
         ("shl edx, cl", 32, 0x00001000), ("shl edx, cl", 32, 0x00000800)]
# the younger shift (op, register, count): no Z / S written (a rotate, or a count of 0)
YOUNGER = [("rol", REGS[1], 8), ("ror", REGS[4], 4), ("rol", REGS[7], "one"),
           ("shl", REGS[1], 0), ("shl", REGS[4], 0), ("shl", REGS[7], 0)]
# Part D: producers of EAX / AX / AH right before the one-word shift
PRODUCERS = [("mov imm", ["mov eax, 0x87654321"]), ("add rr", ["add eax, ebx"]),
             ("mov ah bl", ["mov ah, bl"]), ("load", ["mov eax, [edi+8]"]),
             ("load cold", ["wbinvd", "mov eax, [edi+8]"]), ("alu load", ["add eax, [edi+8]"]),
             ("alu load cold", ["wbinvd", "add eax, [edi+8]"]), ("pop", ["push ebx", "pop eax"]),
             ("lea", ["lea eax, [ebx + ecx*2]"]), ("shl cl", ["shl eax, cl"]),
             ("rol 4", ["rol eax, 4"]), ("sar ah 1", ["sar ah, 1"])]
# Part E: flag writers, then (op, register, count) that write no Z / S
FLAGPROD = [("add", ["add esi, eax"]), ("sub", ["sub esi, ebx"]), ("cmp", ["cmp eax, ebx"]),
            ("inc", ["inc ebx"]), ("neg", ["neg eax"])]
QUIET = [("rol", REGS[2], 4), ("ror", REGS[8], "one"), ("shl", REGS[2], 0), ("sar", REGS[8], 0)]
# Part G: prefixed shifts, coded byte by byte: REP (no hardwired recipe: two words), ES, address size, and
# operand size with ES (one word)
PREFIXED = [("rep rol eax 4", ["db 0xF3, 0xC1, 0xC0, 0x04"]), ("rep sar bh 1", ["db 0xF3, 0xD0, 0xFF"]),
            ("es rol eax 4", ["db 0x26, 0xC1, 0xC0, 0x04"]), ("a32 shl eax 1", ["db 0x67, 0xD1, 0xE0"]),
            ("o16 es shr ax 3", ["db 0x66, 0x26, 0xC1, 0xE8, 0x03"])]
# Part H: a first one-word shift, then another of an independent register
FIRST = [("sar eax 3", ["sar eax, 3"]), ("ror ax 5", ["ror ax, 5"]), ("shr al 1", ["shr al, 1"])]


class Gen:
    def __init__(self):
        self.a = []
        self.n = 0

    def w(self, s):
        self.a.append(s)

    def run(self, k, op, reg, count, pre, after):
        w = self.w
        self.n += 1
        a = VALUES[k % len(VALUES)]
        b = VALUES[(k * 5 + 3) % len(VALUES)]
        addr = 0x00044000 + (k % 64) * 0x40
        w("; run %d: %s%s %s, %s then %s" % (self.n - 1, (pre[0] + ", ") if pre else "", op, reg[0], count,
                                              after[0] if after else "the report"))
        w("    mov edi, 0x%08X" % addr)
        w("    mov eax, 0x%08X" % a)
        w("    mov ebx, 0x%08X" % b)
        w("    call setup")
        w("    stc" if k % 2 else "clc")
        if pre:
            for l in pre[1]:
                w("    " + l)
        w("    " + shift_bytes(op, reg[1], reg[2], count))
        if after:
            for l in after[1]:
                w("    " + l)
        w("    call emit")


def main():
    out = sys.argv[1]
    g = Gen()
    w = g.w
    w("; p2i_sh1c.asm - generated by gen_p2i_sh1c.py (P2i Lab, one-word shifts check): see the generator's text.")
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
    # part A: every operation, register and count; an independent successor or the report's CALL
    for op in OPS:
        for reg in REGS:
            for count in COUNTS:
                after = ("mov indep", ["mov esi, ecx"]) if k % 2 == 0 else None
                g.run(k, op, reg, count, None, after)
                k += 1
    # part B: the one-word operations followed by readers; behind a two-word shift of another size
    for op in ONE_WORD:
        for reg in (REGS[0], REGS[6], REGS[4], REGS[2]):
            for count in ("one", 0, 4, 8, 31):
                for after in readers(reg[3]):
                    g.run(k, op, reg, count, None, after)
                    k += 1
                for pre in PRE[1:]:
                    g.run(k, op, reg, count, pre, None)
                    k += 1
                    g.run(k, op, reg, count, pre, ("jz", ["jz $+3", "inc esi"]))
                    k += 1
    # part C: an older SHL of EDX, then an independent one-word shift that writes no Z / S
    for (older, size, edx) in OLDER:
        for (op, reg, count) in YOUNGER:
            g.run(k, op, reg, count, ("%s (edx %08x)" % (older, edx), ["mov edx, 0x%08X" % edx, older]),
                  None)
            k += 1
    # part D: a producer of the shifted register right before the one-word shift
    for prod in PRODUCERS:
        for op in ONE_WORD:
            for reg in (REGS[0], REGS[3], REGS[6]):
                for count in ("one", 4):
                    g.run(k, op, reg, count, prod, None)
                    k += 1
    # part E: an ALU instruction's flags behind a one-word rotate or a count of 0
    for prod in FLAGPROD:
        for (op, reg, count) in QUIET:
            g.run(k, op, reg, count, prod, None)
            k += 1
    # part F: ESP rotated by a one-word shift and restored by the next, then PUSH / POP or the report
    esp = ("esp", 32, 4, "esp")
    for (first, op, count) in (("ror esp, 4", "rol", 4), ("rol esp, 8", "ror", 8),
                               ("ror esp, 1", "rol", "one")):
        for after in (("push pop", ["push eax", "pop esi"]), None):
            g.run(k, op, esp, count, (first, [first]), after)
            k += 1
    # part G: a prefixed shift, then a one-word shift
    for pre in PREFIXED:
        for (op, reg, count) in (("shl", REGS[1], 0), ("ror", REGS[2], 4), ("rol", REGS[0], "one")):
            g.run(k, op, reg, count, pre, None)
            k += 1
    # part H: two one-word shifts of independent registers in a row
    for pre in FIRST:
        for op in ONE_WORD:
            for reg in (REGS[1], REGS[4], REGS[7]):
                for count in ("one", 7):
                    g.run(k, op, reg, count, pre, None)
                    k += 1
    w("    mov al, 1")
    w("    out STATUS_PORT, al")
    w("    hlt")
    w("")
    w("; setup: [EDI+8] = EBX, [EDI+12] = EAX ^ 0F0F00FFh; ECX = 10000004h (CL = 4), EDX = 2FFFFF81h,")
    w(";        ESI = 0, EBP = EAX ^ 5A5A5A5Ah (EAX, EBX kept)")
    w("setup:")
    w("    mov [edi+8], ebx")
    w("    mov ecx, eax")
    w("    xor ecx, 0x0F0F00FF")
    w("    mov [edi+12], ecx")
    w("    mov ebp, eax")
    w("    xor ebp, 0x5A5A5A5A")
    w("    mov ecx, 0x10000004")
    w("    mov edx, 0x2FFFFF81")
    w("    xor esi, esi")
    w("    ret")
    w("")
    w("; emit: the flags (pushed here), EAX, EBX, ECX, EDX, ESI, EBP, [EDI+12]")
    w("emit:")
    w("    pushfd")
    w("    mov [RES + 4], eax")
    w("    mov [RES + 8], ebx")
    w("    mov [RES + 12], ecx")
    w("    mov [RES + 16], edx")
    w("    mov [RES + 20], esi")
    w("    mov [RES + 24], ebp")
    w("    mov eax, [edi+12]")
    w("    mov [RES + 28], eax")
    w("    pop eax")
    w("    and eax, 0x8D5")
    w("    mov [RES], eax")
    w("    mov dx, DATA_PORT")
    for i in range(8):
        w("    mov eax, [RES + %d]" % (4 * i))
        w("    out dx, eax")
    w("    ret")
    open(os.path.join(out, "p2i_sh1c.asm"), "w", newline="\n").write("\n".join(g.a) + "\n")
    open(os.path.join(out, "p2i_sh1c.json"), "w", newline="\n").write(JSON)
    print("p2i_sh1c: %d runs, %d words" % (g.n, 8 * g.n))


if __name__ == "__main__":
    main()
