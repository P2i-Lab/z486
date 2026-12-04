#!/usr/bin/env python3
"""gen_p2i_aluslot.py OUT_DIR: writes p2i_aluslot.asm / .json, the check of the Fast core's aluslot rule
(P2I_CORE_FAST): a hardwired successor that neither reads nor writes flags may take a direct ALU load's
first word (ADD r,[m], ADC r,[m], CMP [m],r and the like), as beside a plain load.

Part A: a PRODUCER (ALU loads of every operation, byte, high byte, word and dword sizes, a destination
other than EAX, CMP / TEST of memory, a cold run whose ALU load misses the cache; a plain load and a
register ALU operation for reference) then right after it a SUCCESSOR: the instructions the rule lets
through (MOV of every form, MOV r,imm, stores of a register, a byte and an immediate, a store to the
ALU load's own operand, PUSH, LEA, MOVZX / MOVSX, NOP, JMP and CALL rel, a plain load) with independent
registers, writing the ALU load's destination (whole, low byte, high byte) or reading it (the reader
keeps waiting for the retire word), and the flag users that keep waiting (ADD, INC, ADC, SBB, a JC,
SETC, PUSHFD, XCHG).
Part B: a producer, a successor that takes the slot, then a FOLLOWER that reads or writes the flags: RCL,
RCR, LAHF, SAHF, CMC, CLC, STC, STD, SETC, PUSHFD, ADC, SBB, a JC, INC (the follower sees the ALU load's
flags as behind a flag writer).
Part C: a producer then a store that faults: to an absent page (the #PF handler maps it and returns to
the store), to a read-only page whose translation is in the TLB (CR0.WP: the handler makes it writable),
past the limit of GS (the #GP handler skips the store).

Every run executes twice (the second time from the code cache), each time: known values in EAX, EBX, ECX,
EDX, ESI, [EDI+8], [EDI+12] and the carry (STC or CLC by run), the instructions, then nine words: the
flags, EAX, EBX, ECX, EDX, ESI, [EDI+8], [EDI+12] and the fault count. The check is the comparison of the
core with the rule against the same core with +p2i_aluslot_off, word for word; status port E0: 01 at the
end."""
import os, sys

PAIRS = [(0xFFFFFFFF, 0x00000001), (0x80000000, 0x80000000), (0x00000005, 0x00000007),
         (0x00000007, 0x00000005), (0x00000000, 0x00000000), (0x7FFFFFFF, 0x00000001),
         (0x000000FF, 0x00000001), (0x00008000, 0x00008000), (0x00000001, 0xFFFFFFFF),
         (0x12345678, 0x87654321), (0x0000FF80, 0x00008080)]

JSON = """{
  "asm": "p2i_aluslot.asm",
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

# successors (ECX = 10000001h, EDX = 2FFFFFFFh unless a producer wrote them)
SUCCESSORS = [
    ("mov ecx,edx", ["mov ecx, edx"]), ("mov eax,edx", ["mov eax, edx"]), ("mov al,dl", ["mov al, dl"]),
    ("mov ah,dl", ["mov ah, dl"]), ("mov ecx,eax", ["mov ecx, eax"]), ("mov ecx,imm", ["mov ecx, 0x55AA33CC"]),
    ("mov eax,imm", ["mov eax, 0x01234567"]), ("mov ah,imm", ["mov ah, 0x5A"]),
    ("mov esi,edx", ["mov esi, edx"]), ("mov ecx,esi", ["mov ecx, esi"]),
    ("store ecx", ["mov [edi+12], ecx"]), ("store eax", ["mov [edi+12], eax"]),
    ("store own operand", ["mov [edi+8], ecx"]), ("store byte", ["mov [edi+12], dl"]),
    ("store imm16", ["mov word [edi+12], 0x7788"]), ("push", ["push ecx", "pop ebx"]),
    ("push eax", ["push eax", "pop ebx"]), ("lea", ["lea ecx, [edx+4]"]), ("lea on eax", ["lea ecx, [eax+4]"]),
    ("lea on esi", ["lea ecx, [esi+ecx]"]), ("movzx dl", ["movzx ecx, dl"]), ("movzx al", ["movzx ecx, al"]),
    ("movsx dx", ["movsx ecx, dx"]), ("nop", ["nop"]), ("cwde", ["cwde"]), ("jmp", ["jmp short $+2"]),
    ("call", ["call sub_ret"]), ("load", ["mov ecx, [edi+12]"]),
    ("add", ["add ecx, edx"]), ("inc", ["inc ecx"]), ("adc", ["adc ecx, edx"]), ("sbb self", ["sbb ecx, ecx"]),
    ("jc", ["jc $+3", "inc ecx"]), ("setc", ["setc cl"]), ("pushfd", ["pushfd", "pop ecx"]),
    ("xchg", ["xchg ecx, edx"]),
]

PRODUCERS_B = [p for p in PRODUCERS if p[0] in
               ("add load", "adc load", "sub8 high load", "cmp load", "adc esi load", "and load", "cmp mem r")]
SUCCESSORS_B = [s for s in SUCCESSORS if s[0] in
                ("mov ecx,edx", "mov ecx,imm", "store ecx", "lea", "movzx dl", "nop", "push")]
FOLLOWERS = [
    ("rcl", ["rcl ecx, 1"]), ("rcr", ["rcr edx, 1"]), ("lahf", ["lahf"]), ("sahf", ["sahf"]), ("cmc", ["cmc"]),
    ("clc", ["clc"]), ("stc", ["stc"]), ("std", ["std"]), ("setc", ["setc dl"]), ("pushfd", ["pushfd", "pop edx"]),
    ("adc", ["adc edx, ebx"]), ("sbb", ["sbb edx, edx"]), ("jc", ["jc $+3", "inc edx"]), ("inc", ["inc edx"]),
]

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
    w("; p2i_aluslot.asm - generated by gen_p2i_aluslot.py (P2i Lab, the Fast core's aluslot rule): see the generator's text.")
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
        for f in FAULTS:
            st = {"pf absent": "mov [FAULT_PAGE + 0x10], ecx", "pf read-only": "mov [FAULT_PAGE + 0x14], ecx",
                  "gp limit": "mov [gs:0x00060010], ecx"}[f]
            g.run(k, "C %s then a store, %s" % (p[0], f), p[1] + [st], fault=f)
            k += 1
            g.run(k, "C %s then a store, %s, then INC" % (p[0], f), p[1] + [st], fault=f, post=["inc edx"])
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
    open(os.path.join(out, "p2i_aluslot.asm"), "w", newline="\n").write("\n".join(g.a) + "\n")
    open(os.path.join(out, "p2i_aluslot.json"), "w", newline="\n").write(JSON)
    print("p2i_aluslot: %d runs, %d words" % (g.n, 18 * g.n + 2))


if __name__ == "__main__":
    main()
