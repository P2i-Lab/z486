#!/usr/bin/env python3
"""gen_p2i_flagfwd.py OUT_DIR: writes p2i_flagfwd.asm / .json, the check of the carry forwarding of the Fast
core (P2I_CORE_FAST): an ADC or SBB right behind an instruction that writes the flags.

Every run: known values in EAX (A), EBX (B), ECX, EDX, in memory ([EDI+8] = B, [EDI+12]) and in the carry
(STC or CLC by run), then a PRODUCER of the flags working on EAX (ALU forms register-register, with an
immediate, byte and word sizes, INC / DEC (they keep CF), NEG, shifts, ALU loads ADD / SUB / CMP / ADC /
SBB / AND with memory, CMP and TEST of memory with an immediate; MOV and a plain load, which write no flag,
for reference), then, right after it or one instruction later (LEA, which writes no flag), a READER: ADC /
SBB of every form (register-register both ways, SBB r,r of one register, with an immediate of 8 and 32 bits,
AL / EAX with an immediate, byte and word sizes, from memory, into memory, reading the producer's EAX), and
readers that keep their old rule (SETC, RCL, a JC, LAHF, CMC). Then six words: the flags, EAX, EBX, ECX,
EDX and [EDI+12].

The check is the comparison of two cores word for word (all_cmp2.sh words): the core with the change
against the same core without it. Status port E0: 01 at the end."""
import os, sys

PAIRS = [(0xFFFFFFFF, 0x00000001), (0x80000000, 0x80000000), (0x00000005, 0x00000007),
         (0x00000007, 0x00000005), (0x00000000, 0x00000000), (0x7FFFFFFF, 0x00000001),
         (0x000000FF, 0x00000001), (0x00008000, 0x00008000), (0x00000001, 0xFFFFFFFF),
         (0x12345678, 0x87654321)]

JSON = """{
  "asm": "p2i_flagfwd.asm",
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

# producers of the flags (EAX = A, EBX = B, [EDI+8] = B)
PRODUCERS = [
    ("add r,r", ["add eax, ebx"]), ("sub r,r", ["sub eax, ebx"]), ("cmp r,r", ["cmp eax, ebx"]),
    ("and r,r", ["and eax, ebx"]), ("or r,r", ["or eax, ebx"]), ("xor r,r", ["xor eax, ebx"]),
    ("test r,r", ["test eax, ebx"]), ("adc r,r", ["adc eax, ebx"]), ("sbb r,r", ["sbb eax, ebx"]),
    ("add 03", ["db 0x03, 0xC3"]), ("sub 2b", ["db 0x2B, 0xC3"]), ("cmp 3b", ["db 0x3B, 0xC3"]),
    ("add imm8", ["add eax, byte 0x7F"]), ("sub imm8", ["sub eax, byte 1"]), ("cmp imm8", ["cmp eax, byte -1"]),
    ("add ebx imm32", ["add ebx, dword 0x80000001"]), ("cmp eax imm32", ["cmp eax, dword 0x7FFFFFFF"]),
    ("sub eax imm32", ["sub eax, dword 0x00000006"]), ("and imm8", ["and eax, byte 0x0F"]),
    ("test eax imm32", ["test eax, dword 0x80000001"]),
    ("inc", ["inc eax"]), ("dec", ["dec eax"]), ("neg", ["neg eax"]), ("not", ["not eax"]),
    ("add8", ["add al, bl"]), ("sub16", ["sub ax, bx"]), ("cmp8 imm", ["cmp al, 0x80"]), ("sub8 high", ["sub ah, bl"]),
    ("shl 1", ["shl eax, 1"]), ("shr imm", ["shr eax, 3"]), ("sar cl", ["mov cl, 4", "sar eax, cl"]),
    ("add load", ["add eax, [edi+8]"]), ("sub load", ["sub eax, [edi+8]"]), ("cmp load", ["cmp eax, [edi+8]"]),
    ("cmp mem r", ["cmp [edi+8], eax"]), ("cmp mem imm8", ["cmp dword [edi+8], byte 5"]),
    ("test mem imm", ["test dword [edi+8], 0x80000000"]), ("adc load", ["adc eax, [edi+8]"]),
    ("sbb load", ["sbb eax, [edi+8]"]), ("and load", ["and eax, [edi+8]"]), ("add8 load", ["add al, [edi+8]"]),
    ("mov r,r", ["mov eax, ebx"]), ("load", ["mov eax, [edi+8]"]),
]

# readers (ECX, EDX are the reader's own operands unless the form names EAX)
READERS = [
    ("adc r,r", ["adc ecx, edx"]), ("sbb r,r", ["sbb ecx, edx"]), ("adc 13", ["db 0x13, 0xD1"]),
    ("sbb 1b", ["db 0x1B, 0xD1"]), ("sbb self", ["sbb ecx, ecx"]), ("adc imm8", ["adc ecx, byte 0"]),
    ("sbb imm8", ["sbb ecx, byte 1"]), ("adc imm32", ["adc ecx, dword 0x01020304"]),
    ("adc al imm", ["adc al, 0x7F"]), ("sbb eax imm32", ["sbb eax, dword 0x10"]), ("adc dep", ["adc eax, byte 0"]),
    ("sbb dep", ["sbb edx, eax"]), ("adc8", ["adc cl, dl"]), ("sbb16", ["sbb cx, dx"]),
    ("adc load", ["adc ecx, [edi+12]"]), ("sbb load", ["sbb ecx, [edi+12]"]), ("adc rmw", ["adc [edi+12], ecx"]),
    ("adc load dep", ["adc eax, [edi+12]"]),
    ("setc", ["setc cl"]), ("rcl", ["rcl ecx, 1"]), ("jc", ["jc $+3", "inc ecx"]), ("lahf", ["lahf"]),
    ("cmc", ["cmc"]),
]


class Gen:
    def __init__(self):
        self.a = []
        self.n = 0

    def w(self, s):
        self.a.append(s)

    def run(self, k, prod, reader, dist):
        w = self.w
        self.n += 1
        a, b = PAIRS[k % len(PAIRS)]
        addr = 0x00044000 + (k % 64) * 0x40
        w("; run %d: %s then %s, distance %d" % (self.n - 1, prod[0], reader[0], dist))
        w("    mov edi, 0x%08X" % addr)
        w("    mov eax, 0x%08X" % a)
        w("    mov ebx, 0x%08X" % b)
        w("    call setup")
        if k % 3 == 1:
            w("    wbinvd")                    # a cold run: an ALU load misses the cache
        w("    stc" if k % 2 else "clc")
        for l in prod[1]:
            w("    " + l)
        if dist:
            w("    lea esi, [esi+3]")
        for l in reader[1]:
            w("    " + l)
        w("    call emit")


def main():
    out = sys.argv[1]
    g = Gen()
    w = g.w
    w("; p2i_flagfwd.asm - generated by gen_p2i_flagfwd.py (P2i Lab, carry forwarding check): see the generator's text.")
    w("; Every run writes six words to port E4; status port E0: 01 at the end.")
    w("BITS 32")
    w("ORG 0")
    w("STATUS_PORT equ 0xE0")
    w("DATA_PORT   equ 0xE4")
    w("RES         equ 0x00043800")
    w("times 0x400 - ($ - $$) db 0xCC")
    w("start:")
    w("    mov esp, 0x00070000")
    k = 0
    for prod in PRODUCERS:
        for reader in READERS:
            for dist in (0, 1):
                for rep in range(2):
                    g.run(k, prod, reader, dist)
                    k += 1
    w("    mov al, 1")
    w("    out STATUS_PORT, al")
    w("    hlt")
    w("")
    w("; setup: [EDI+8] = EBX, [EDI+12] = EAX ^ 0F0F00FFh; ECX = 10000001h, EDX = 2FFFFFFFh, ESI = 0 (EAX, EBX kept)")
    w("setup:")
    w("    mov [edi+8], ebx")
    w("    mov ecx, eax")
    w("    xor ecx, 0x0F0F00FF")
    w("    mov [edi+12], ecx")
    w("    mov ecx, 0x10000001")
    w("    mov edx, 0x2FFFFFFF")
    w("    xor esi, esi")
    w("    ret")
    w("")
    w("; emit: the flags (pushed here), EAX, EBX, ECX, EDX, [EDI+12]")
    w("emit:")
    w("    pushfd")
    w("    mov [RES + 4], eax")
    w("    mov [RES + 8], ebx")
    w("    mov [RES + 12], ecx")
    w("    mov [RES + 16], edx")
    w("    mov eax, [edi+12]")
    w("    mov [RES + 20], eax")
    w("    pop eax")
    w("    and eax, 0x8D5")
    w("    mov [RES], eax")
    w("    mov dx, DATA_PORT")
    for i in range(6):
        w("    mov eax, [RES + %d]" % (4 * i))
        w("    out dx, eax")
    w("    ret")
    open(os.path.join(out, "p2i_flagfwd.asm"), "w", newline="\n").write("\n".join(g.a) + "\n")
    open(os.path.join(out, "p2i_flagfwd.json"), "w", newline="\n").write(JSON)
    print("p2i_flagfwd: %d runs, %d words" % (g.n, 6 * g.n))


if __name__ == "__main__":
    main()
