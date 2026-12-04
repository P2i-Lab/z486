#!/usr/bin/env python3
"""gen_p2i_aluslot2.py OUT_DIR: writes p2i_aluslot2.asm / .json, the check of the Fast core's aluslot2 rule
(P2I_CORE_FAST): a register or immediate ALU FLAG WRITER that does not read flags (ADD / OR / AND / SUB /
XOR / CMP / TEST / NEG / INC / DEC) may take a direct ALU load's first word too; its flags win over the
load's in the clock both commit, the load's carry stays behind INC / DEC. Built from gen_p2i_aluslot.py.

Part A: a PRODUCER (ALU loads of every operation, byte, high byte, word and dword sizes, a destination
other than EAX, CMP / TEST of memory, a cold run whose ALU load misses the cache; a plain load and a
register ALU operation for reference) then right after it a SUCCESSOR: the flag writers the rule lets
through, on independent registers (every operation, the 01 / 03 and 39 / 3B directions, 80 / 81 / 83
immediates, a high byte, a word with 66h, TEST of a register and an immediate, NEG, INC / DEC of a dword,
a byte and a word, FF /1), the readers of the ALU load's destination (they keep waiting for the retire
word), the accumulator forms 05 / 3C / A8 / A9 / 25 and INC / DEC 46 / 48 (the register not in a ModR/M
byte: readers behind an EAX / AL / ESI destination, slot takers behind the others), ADC / SBB (flag
readers keep waiting) and a MOV for reference.
Part B: a producer, a flag writer that takes the slot, then a FOLLOWER that reads the flags: Jcc on each
flag (JC, JZ, JO, JS, JP, JA, JL), SETC / SETZ / SETO, LAHF, PUSHFD, ADC, SBB, RCL, CMC (the follower must
see the slot taker's flags, with the ALU load's carry behind INC / DEC).
Part C: a producer, a flag writer in the slot, then a store that faults: to an absent page (the #PF handler
maps it and returns to the store), to a read-only page whose translation is in the TLB (CR0.WP: the handler
makes it writable), past the limit of GS (the #GP handler skips the store).

Every run executes twice (the second time from the code cache), each time: known values in EAX, EBX, ECX,
EDX, ESI, [EDI+8], [EDI+12] and the carry (STC or CLC by run), the instructions, then nine words: the
flags, EAX, EBX, ECX, EDX, ESI, [EDI+8], [EDI+12] and the fault count. The check is the comparison of the
core with the rule against the same core with +p2i_aluslot2_off, word for word; status port E0: 01 at the
end."""
import os, sys

PAIRS = [(0xFFFFFFFF, 0x00000001), (0x80000000, 0x80000000), (0x00000005, 0x00000007),
         (0x00000007, 0x00000005), (0x00000000, 0x00000000), (0x7FFFFFFF, 0x00000001),
         (0x000000FF, 0x00000001), (0x00008000, 0x00008000), (0x00000001, 0xFFFFFFFF),
         (0x12345678, 0x87654321), (0x0000FF80, 0x00008080)]

JSON = """{
  "asm": "p2i_aluslot2.asm",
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
  "cycles": 20000000,
  "seg_cache": {
    "CS": { "base": "0x00010000", "limit": "0xffffffff", "flags": "0xa9e0" },
    "DS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "SS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "ES": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "FS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" },
    "GS": { "base": "0x00000000", "limit": "0x0005ffff", "flags": "0x29e0" }
  },
  "page_tables": [
    ["0x00000000", "0x00000000", 128, "RWU"]
  ]
}
"""

# producers (EAX = A, EBX = B, ESI = 3, [EDI+8] = B); a cold one runs WBINVD first
PRODUCERS = [
    ("add load", ["add eax, [edi+8]"]), ("adc load", ["adc eax, [edi+8]"]),
    ("sub load", ["sub eax, [edi+8]"]), ("sbb load", ["sbb eax, [edi+8]"]),
    ("and load", ["and eax, [edi+8]"]), ("or load", ["or eax, [edi+8]"]),
    ("xor load", ["xor eax, [edi+8]"]), ("cmp load", ["cmp eax, [edi+8]"]),
    ("add8 load", ["add al, [edi+8]"]), ("sub8 high load", ["sub ah, [edi+9]"]),
    ("add16 load", ["add ax, [edi+8]"]), ("adc esi load", ["adc esi, [edi+8]"]),
    ("cmp mem r", ["cmp [edi+8], eax"]), ("test mem r", ["test [edi+8], eax"]),
    ("cmp mem imm8", ["cmp dword [edi+8], byte 5"]), ("add load cold", ["wbinvd", "add eax, [edi+8]"]),
    ("plain load", ["mov eax, [edi+8]"]), ("add r,r", ["add eax, ebx"]),
]

# successors (ECX = 10000001h, EDX = 2FFFFFFFh unless a producer wrote them): the flag writers of the rule
# on independent registers, then the readers of the ALU load's destination (EAX, AL, ESI) that keep waiting,
# the flag readers that keep waiting and a MOV for reference
SUCCESSORS = [
    ("add ecx,edx", ["add ecx, edx"]), ("add ecx,edx 03", ["db 0x03, 0xCA"]), ("sub ecx,edx", ["sub ecx, edx"]),
    ("and ecx,edx", ["and ecx, edx"]), ("or ecx,edx", ["or ecx, edx"]), ("xor ecx,edx", ["xor ecx, edx"]),
    ("xor ecx,ecx", ["xor ecx, ecx"]), ("cmp ecx,edx", ["cmp ecx, edx"]), ("cmp edx,ecx 3b", ["db 0x3B, 0xD1"]),
    ("test ecx,edx", ["test ecx, edx"]), ("test edx,edx", ["test edx, edx"]), ("add ecx,imm8", ["add ecx, byte 5"]),
    ("sub ecx,imm32", ["sub ecx, 0x12345678"]), ("and cl,imm", ["and cl, 0x0F"]), ("or dh,imm", ["or dh, 0x81"]),
    ("cmp dl,imm", ["cmp dl, 0x7F"]), ("cmp ecx,0", ["cmp ecx, byte 0"]), ("test cl,imm", ["test cl, 1"]),
    ("test edx,imm", ["test edx, 0x80000001"]), ("neg ecx", ["neg ecx"]), ("neg dl", ["neg dl"]),
    ("inc ecx", ["inc ecx"]), ("dec edx", ["dec edx"]), ("inc cl", ["inc cl"]), ("dec dx", ["dec dx"]),
    ("dec ecx ff", ["db 0xFF, 0xC9"]), ("add bx,dx", ["add bx, dx"]), ("add bh,dl", ["add bh, dl"]),
    ("add eax,1", ["add eax, 1"]), ("cmp eax,edx", ["cmp eax, edx"]), ("inc eax", ["inc eax"]),
    ("test al,al", ["test al, al"]), ("add esi,ecx", ["add esi, ecx"]),
    # the accumulator forms (the register is not in a ModR/M byte) and INC / DEC with the register in the
    # opcode: readers of an EAX / AL / ESI destination, independent slot takers behind the other loads
    ("add eax,imm32 05", ["db 0x05, 0x78, 0x56, 0x34, 0x12"]), ("cmp al,imm 3c", ["db 0x3C, 0x7F"]),
    ("test al,imm a8", ["db 0xA8, 0x81"]), ("test eax,imm a9", ["db 0xA9, 0x01, 0x00, 0x00, 0x80"]),
    ("and ax,imm 25", ["db 0x66, 0x25, 0xF0, 0x0F"]), ("dec eax 48", ["db 0x48"]), ("inc esi 46", ["db 0x46"]),
    ("adc ecx,edx", ["adc ecx, edx"]), ("sbb ecx,ecx", ["sbb ecx, ecx"]), ("mov ecx,edx", ["mov ecx, edx"]),
]

PRODUCERS_B = [p for p in PRODUCERS if p[0] in
               ("add load", "adc load", "sub8 high load", "cmp load", "adc esi load", "and load", "cmp mem r")]
SUCCESSORS_B = [s for s in SUCCESSORS if s[0] in
                ("add ecx,edx", "sub ecx,imm32", "xor ecx,ecx", "cmp ecx,edx", "test cl,imm", "neg ecx",
                 "inc ecx", "dec dx", "test al,imm a8", "add eax,imm32 05")]
FOLLOWERS = [
    ("jc", ["jc $+3", "inc edx"]), ("jz", ["jz $+3", "inc edx"]), ("jo", ["jo $+3", "inc edx"]),
    ("js", ["js $+3", "inc edx"]), ("jp", ["jp $+3", "inc edx"]), ("ja", ["ja $+3", "inc edx"]),
    ("jl", ["jl $+3", "inc edx"]), ("setc", ["setc dl"]), ("setz", ["setz dl"]), ("seto", ["seto dl"]),
    ("lahf", ["lahf"]), ("pushfd", ["pushfd", "pop edx"]), ("adc", ["adc edx, ebx"]), ("sbb", ["sbb edx, edx"]),
    ("rcl", ["rcl edx, 1"]), ("cmc", ["cmc"]),
]
SUCCESSORS_C = [s for s in SUCCESSORS if s[0] in ("add ecx,edx", "inc ecx")]

PRODUCERS_C = [p for p in PRODUCERS if p[0] in
               ("add load", "adc esi load", "sub8 high load", "cmp load", "and load", "cmp mem r")]
FAULTS = ["pf absent", "pf read-only", "gp limit"]


class Gen:
    def __init__(self):
        self.a = []
        self.n = 0
        self.lab = 0

    def w(self, s):
        self.a.append(s)

    def run(self, k, title, body, fault=None, post=()):
        w = self.w
        self.n += 1
        self.lab += 1
        a, b = PAIRS[k % len(PAIRS)]
        addr = 0x0005C000 + (k % 64) * 0x40
        w("; run %d: %s" % (self.n - 1, title))
        w("    mov ebp, 2")
        w("L%d:" % self.lab)
        if fault == "pf absent":
            w("    mov dword [PTE_FAULT], 0            ; the page absent")
            w("    mov eax, cr3")
            w("    mov cr3, eax")
        elif fault == "pf read-only":
            w("    mov dword [PTE_FAULT], PTE_RO       ; the page read-only, its translation in the TLB")
            w("    mov eax, cr3")
            w("    mov cr3, eax")
            w("    mov eax, [FAULT_PAGE]")
        elif fault == "gp limit":
            w("    mov dword [RESUME], R%d" % self.lab)
        w("    mov edi, 0x%08X" % addr)
        w("    mov eax, 0x%08X" % a)
        w("    mov ebx, 0x%08X" % b)
        w("    call setup")
        w("    stc" if k % 2 else "    clc")
        for l in body:
            w("    " + l)
        if fault == "gp limit":
            w("R%d:" % self.lab)
        for l in post:
            w("    " + l)
        w("    call emit")
        w("    dec ebp")
        w("    jnz L%d" % self.lab)


def main():
    out = sys.argv[1]
    g = Gen()
    w = g.w
    w("; p2i_aluslot2.asm - generated by gen_p2i_aluslot2.py (P2i Lab, the Fast core's aluslot2 rule): see the generator's text.")
    w("; Every run writes nine words to port E4 twice; status port E0: 01 at the end.")
    w("BITS 32")
    w("ORG 0")
    w("STATUS_PORT equ 0xE0")
    w("DATA_PORT   equ 0xE4")
    w("RES         equ 0x00058000")
    w("RESUME      equ 0x00057FF0")
    w("FAULT_COUNT equ 0x00057FF4")
    w("FAULT_PAGE  equ 0x0006E000")
    w("PTE_FAULT   equ 0x000011B8             ; PTE of page 6Eh (page directory at 0, first table at 1000h)")
    w("PTE_RW      equ 0x0006E027             ; present, writable, user, accessed")
    w("PTE_RO      equ 0x0006E025             ; present, read-only, user, accessed")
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
    w("    times 13 dq 0")
    w("    dw gp_handler, 0x0008")
    w("    db 0, 0x8e")
    w("    dw 0")
    w("    dw pf_handler, 0x0008")
    w("    db 0, 0x8e")
    w("    dw 0")
    w("idt_end:")
    w("idt_desc:")
    w("    dw idt_end - idt - 1")
    w("    dd 0x00010000 + idt")
    w("")
    w("; #PF: count it, make the page present and writable, return to the store")
    w("pf_handler:")
    w("    push eax")
    w("    inc dword [FAULT_COUNT]")
    w("    mov dword [PTE_FAULT], PTE_RW")
    w("    mov eax, cr3")
    w("    mov cr3, eax")
    w("    pop eax")
    w("    add esp, 4")
    w("    iretd")
    w("; #GP: count it, skip the store (the run's resume address in RESUME)")
    w("gp_handler:")
    w("    push eax")
    w("    inc dword [FAULT_COUNT]")
    w("    mov eax, [RESUME]")
    w("    mov [esp + 8], eax")
    w("    pop eax")
    w("    add esp, 4")
    w("    iretd")
    w("sub_ret:")
    w("    ret")
    w("")
    w("times 0x400 - ($ - $$) db 0xCC")
    w("start:")
    w("    cli")
    w("    lgdt [cs:gdt_desc]")
    w("    lidt [cs:idt_desc]")
    w("    mov esp, 0x00070000")
    w("    mov dword [FAULT_COUNT], 0")
    w("    mov dword [PTE_FAULT], PTE_RW")
    w("    mov eax, cr3")
    w("    mov cr3, eax")
    k = 0
    for p in PRODUCERS:
        for s in SUCCESSORS:
            g.run(k, "A %s then %s" % (p[0], s[0]), p[1] + s[1])
            k += 1
    for p in PRODUCERS_B:
        for s in SUCCESSORS_B:
            for f in FOLLOWERS:
                g.run(k, "B %s then %s then %s" % (p[0], s[0], f[0]), p[1] + s[1] + f[1])
                k += 1
    for p in PRODUCERS_C:
        for s in SUCCESSORS_C:
            for f in FAULTS:
                st = {"pf absent": "mov [FAULT_PAGE + 0x10], ecx", "pf read-only": "mov [FAULT_PAGE + 0x14], ecx",
                      "gp limit": "mov [gs:0x00060010], ecx"}[f]
                g.run(k, "C %s then %s then a store, %s" % (p[0], s[0], f), p[1] + s[1] + [st], fault=f,
                      post=["jc $+3", "inc edx"])
                k += 1
    w("    mov eax, [FAULT_PAGE + 0x10]")
    w("    mov dx, DATA_PORT")
    w("    out dx, eax")
    w("    mov eax, [FAULT_PAGE + 0x14]")
    w("    out dx, eax")
    w("    mov al, 1")
    w("    out STATUS_PORT, al")
    w("    hlt")
    w("")
    w("; setup: [EDI+8] = EBX, [EDI+12] = EAX ^ 0F0F00FFh, both read back (in the cache); ECX = 10000001h,")
    w("; EDX = 2FFFFFFFh, ESI = 3 (EAX, EBX, EBP kept)")
    w("setup:")
    w("    mov [edi+8], ebx")
    w("    mov ecx, eax")
    w("    xor ecx, 0x0F0F00FF")
    w("    mov [edi+12], ecx")
    w("    mov ecx, [edi+8]")
    w("    mov ecx, [edi+12]")
    w("    mov ecx, 0x10000001")
    w("    mov edx, 0x2FFFFFFF")
    w("    mov esi, 3")
    w("    ret")
    w("")
    w("; emit: the flags (pushed here: OF DF SF ZF AF PF CF), EAX, EBX, ECX, EDX, ESI, [EDI+8], [EDI+12], the fault count")
    w("emit:")
    w("    pushfd")
    w("    cld")
    w("    mov [RES + 4], eax")
    w("    mov [RES + 8], ebx")
    w("    mov [RES + 12], ecx")
    w("    mov [RES + 16], edx")
    w("    mov [RES + 20], esi")
    w("    mov eax, [edi+8]")
    w("    mov [RES + 24], eax")
    w("    mov eax, [edi+12]")
    w("    mov [RES + 28], eax")
    w("    mov eax, [FAULT_COUNT]")
    w("    mov [RES + 32], eax")
    w("    pop eax")
    w("    and eax, 0xCD5")
    w("    mov [RES], eax")
    w("    mov dx, DATA_PORT")
    for i in range(9):
        w("    mov eax, [RES + %d]" % (4 * i))
        w("    out dx, eax")
    w("    ret")
    open(os.path.join(out, "p2i_aluslot2.asm"), "w", newline="\n").write("\n".join(g.a) + "\n")
    open(os.path.join(out, "p2i_aluslot2.json"), "w", newline="\n").write(JSON)
    print("p2i_aluslot2: %d runs, %d words" % (g.n, 18 * g.n + 2))


if __name__ == "__main__":
    main()
