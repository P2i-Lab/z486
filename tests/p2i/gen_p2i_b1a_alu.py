#!/usr/bin/env python3
"""gen_p2i_b1a_alu.py OUT_DIR: writes p2i_b1a_alu.asm / .json, the check of B1a (a hardwired successor that
reads the destination of a direct ALU load issues at the load's retire word).

Each case is a direct ALU load (ADD / OR / ADC / SBB / AND / SUB / XOR / CMP r,[m]) followed at once
by instructions that read its destination (register, byte or word part, as data, address, store
data, merge base, flags...). It runs twice on the same inputs: back to back ("fast": the successor
may take the load's retire word) and with two NOPs after every ALU load ("ref": each reader comes after
the write). EAX, EBX, ECX, EDX, the arithmetic flags and four scratch dwords are compared; every
word of both runs goes to port E4 (so that two cores can be compared word for word) and a mismatch
counts. Four input patterns. Status port E0: 01 when all runs agree, FFh otherwise."""
import os, re, sys

ALU_LOAD = re.compile(r"^(add|or|adc|sbb|and|sub|xor|cmp) (e?[abcd]x|[abcd][lh]|e?[sd]i|e?bp), \[")

CASES = [
    # (name, lines; the NOPs of the reference go after the first line)
    ("add chain", ["add edx, [esi]", "add edx, [esi+4]"]),
    ("mov copy", ["add eax, [esi+8]", "mov ebx, eax"]),
    ("store data", ["sub ecx, [esi+12]", "mov [edi], ecx"]),
    ("alu reg", ["and edx, [esi+16]", "add eax, edx"]),
    ("alu load same dst", ["or ebx, [esi+20]", "sub ebx, [esi+24]"]),
    ("byte merge", ["xor eax, [esi+28]", "mov al, [esi+1]"]),
    ("byte alu, byte read", ["add al, [esi+2]", "mov bl, al"]),
    ("high byte", ["add ah, [esi+3]", "mov bl, ah"]),
    ("word", ["add ax, [esi+6]", "mov bx, ax"]),
    ("adc flag reader", ["adc edx, [esi+4]", "adc ebx, edx"]),
    ("cmp then read", ["cmp eax, [esi]", "mov ebx, eax"]),
    ("address", ["#mov ebx, esi", "add ebx, [esi+60]", "mov eax, [ebx]"]),
    ("shift", ["add edx, [esi]", "shl edx, 1"]),
    ("push pop", ["add edx, [esi+8]", "push edx", "pop ecx"]),
    ("inc", ["add edx, [esi+12]", "inc edx"]),
    ("lea", ["add edx, [esi+16]", "lea eax, [edx+edx*2]"]),
    ("jcc", ["sub eax, [esi+20]", "jz %%z", "mov ebx, 1", "jmp %%d", "%%z: mov ebx, 2", "%%d:"]),
    ("xchg", ["add ecx, [esi+24]", "xchg ecx, eax"]),
    ("imul", ["add edx, [esi+28]", "mov ecx, edx", "imul ecx, edx"]),
    ("movzx", ["add edx, [esi+32]", "movzx eax, dl"]),
    ("test setz", ["add edx, [esi+36]", "test edx, edx", "setz bl"]),
    ("cmp reg", ["add edx, [esi+40]", "cmp edx, ecx", "setb bl"]),
    ("byte store", ["add edx, [esi+44]", "mov [edi+4], dl"]),
    ("word store", ["add dx, [esi+46]", "mov [edi+8], dx"]),
    ("neg", ["add edx, [esi+4]", "neg edx"]),
    ("not", ["add edx, [esi+4]", "not edx"]),
    ("bswap", ["add edx, [esi+4]", "bswap edx"]),
    ("rol cl", ["add edx, [esi+4]", "rol edx, cl"]),
    ("two chains", ["add edx, [esi+4]", "mov ecx, edx", "add ecx, [esi+8]", "mov eax, ecx"]),
    ("cmp m,r", ["add edx, [esi+4]", "cmp [esi+8], edx", "setl bl"]),
    ("rmw source", ["add edx, [esi+4]", "add [edi+12], edx"]),
    ("xor self", ["add edx, [esi+4]", "xor edx, edx"]),
    ("four ops", ["and eax, [esi+4]", "or eax, [esi+8]", "xor eax, [esi+12]", "sub eax, [esi+16]"]),
    ("cdq", ["add eax, [esi+4]", "cdq"]),
    ("cwde", ["add ax, [esi+6]", "cwde"]),
    ("dec jnz", ["add edx, [esi+4]", "dec edx", "jnz %%n", "mov ebx, 3", "%%n:"]),
    ("byte merge dh", ["add dl, [esi+5]", "mov dh, [esi+6]"]),
    ("word merge", ["add dx, [esi+6]", "mov dl, [esi+7]"]),
    ("movsx", ["add edx, [esi+4]", "movsx eax, dx"]),
    ("sbb", ["sbb ecx, [esi+8]", "mov eax, ecx", "sbb eax, edx"]),
    ("alu load then index", ["and ebx, [esi+60]", "mov eax, [esi+ebx]", "add eax, ebx"]),
    ("byte xor then add", ["xor cl, [esi+9]", "add cl, cl"]),
    ("sub then mov ah", ["sub ah, [esi+10]", "mov bl, ah", "add bl, ah"]),
    ("add then test byte", ["add edx, [esi+12]", "test dl, 1", "setnz bh"]),
    ("chain of three", ["add eax, [esi]", "add eax, [esi+4]", "add eax, [esi+8]", "mov ebx, eax"]),
]

PATTERNS = [
    [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
    [0xFFFFFFFF, 0x80000000, 0x7FFFFFFF, 1, 0xFFFF0000, 0x0000FFFF, 0xFF00FF00, 0x00FF00FF,
     0xFFFFFFFE, 0x80000001, 0x00000000, 0x7FFF8000, 0x8000FFFF, 0xFFFF8000, 0x00008000],
    [0x12345678, 0x9ABCDEF0, 0x0F1E2D3C, 0x4B5A6978, 0x87968574, 0xA5A5A5A5, 0x5A5A5A5A,
     0xDEADBEEF, 0xCAFEBABE, 0x01020304, 0xF0E0D0C0, 0x13579BDF, 0x2468ACE0, 0x76543210, 0x3C3C3C3C],
    [0x00000000, 0xFFFFFFFF, 0x00000001, 0x80000000, 0x7FFFFFFF, 0x000000FF, 0x0000FF00,
     0x00FF0000, 0xFF000000, 0x55555555, 0xAAAAAAAA, 0x00000080, 0x00008000, 0x00800000, 0x80808080],
]
REGS = [
    [0x00000010, 0x00000020, 0x00000003, 0x00000040],
    [0xFFFFFFFF, 0x80000000, 0x0000001F, 0x7FFFFFFF],
    [0x89ABCDEF, 0x01234567, 0x00000005, 0xFEDCBA98],
    [0x00000000, 0x00000001, 0x00000021, 0x80000001],
]


# 32-bit flat protected mode with paging (code segment base 10000h, the first 512 KB identity mapped)
JSON = """{
  "asm": "p2i_b1a_alu.asm",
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
  "cycles": 3000000,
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


def main():
    out = sys.argv[1]
    a = []
    w = a.append
    w("; p2i_b1a_alu.asm - generated by gen_p2i_b1a_alu.py (P2i Lab, B1a check): see the generator's text.")
    w("; Status port E0: 01 when the back-to-back and the NOP-separated runs of every case agree.")
    w("BITS 32")
    w("ORG 0")
    w("STATUS_PORT equ 0xE0")
    w("DATA_PORT   equ 0xE4")
    w("MEM         equ 0x00040000      ; the patterns (64 bytes each)")
    w("REGV        equ 0x00041000      ; the registers of each pattern (16 bytes each)")
    w("SCR         equ 0x00042000      ; the scratch dwords of a run")
    w("RES         equ 0x00043000      ; the words of one run")
    w("ERRS        equ 0x00043800")
    w("times 0x400 - ($ - $$) db 0xCC")
    w("start:")
    w("    mov esp, 0x00070000")
    w("    mov dword [ERRS], 0")
    for p, pat in enumerate(PATTERNS):
        for i, v in enumerate(pat):
            w("    mov dword [MEM + %d], 0x%08X" % (p * 64 + i * 4, v))
        w("    mov dword [MEM + %d], 8          ; dword 15: the offset of case 'address'" % (p * 64 + 60))
        for i, v in enumerate(REGS[p]):
            w("    mov dword [REGV + %d], 0x%08X" % (p * 16 + i * 4, v))
    for c, (name, lines) in enumerate(CASES):
        for p in range(len(PATTERNS)):
            w("; case %d (%s), pattern %d" % (c, name, p))
            for form in ("fast", "ref"):
                w("    mov esi, MEM + %d" % (p * 64))
                w("    mov edi, SCR")
                w("    mov dword [SCR], 0x11111111")
                w("    mov dword [SCR + 4], 0x22222222")
                w("    mov dword [SCR + 8], 0x33333333")
                w("    mov dword [SCR + 12], 0x44444444")
                w("    mov eax, [REGV + %d]" % (p * 16))
                w("    mov ebx, [REGV + %d]" % (p * 16 + 4))
                w("    mov ecx, [REGV + %d]" % (p * 16 + 8))
                w("    mov edx, [REGV + %d]" % (p * 16 + 12))
                # a known carry in: CF = pattern bit 0
                w("    %s" % ("stc" if p & 1 else "clc"))
                w("    align 16")
                tag = "c%d_p%d_%s" % (c, p, form)
                for l in lines:
                    pre = l.startswith("#")     # a set-up line before the ALU load
                    l = l.lstrip("#")
                    w("    " + l.replace("%%", "." + tag + "_"))
                    # the reference: two NOPs after every ALU load, so that its reader follows the write
                    if form == "ref" and not pre and ALU_LOAD.match(l):
                        w("    nop")
                        w("    nop")
                w("    pushfd")
                w("    mov [RES + 0], eax")
                w("    mov [RES + 4], ebx")
                w("    mov [RES + 8], ecx")
                w("    mov [RES + 12], edx")
                w("    pop eax")
                w("    and eax, 0x8D5")
                w("    mov [RES + 16], eax")
                for i in range(4):
                    w("    mov eax, [SCR + %d]" % (i * 4))
                    w("    mov [RES + %d], eax" % (20 + i * 4))
                w("    mov eax, esp")
                w("    mov [RES + 36], eax")
                w("    mov esi, RES")
                w("    mov ebx, RES + %d" % (64 if form == "fast" else 128))
                w("    mov ecx, 10")
                w(".%s_cp:" % tag)
                w("    mov eax, [esi]")
                w("    mov [ebx], eax")
                w("    mov dx, DATA_PORT")
                w("    out dx, eax")
                w("    add esi, 4")
                w("    add ebx, 4")
                w("    dec ecx")
                w("    jnz .%s_cp" % tag)
            # compare the two runs
            w("    mov esi, RES + 64")
            w("    mov ecx, 10")
            w(".c%d_p%d_cmp:" % (c, p))
            w("    mov eax, [esi]")
            w("    cmp eax, [esi + 64]")
            w("    je .c%d_p%d_ok" % (c, p))
            w("    inc dword [ERRS]")
            w("    mov eax, 0xEEEE0000 + %d" % (c * 16 + p))
            w("    mov dx, DATA_PORT")
            w("    out dx, eax")
            w(".c%d_p%d_ok:" % (c, p))
            w("    add esi, 4")
            w("    dec ecx")
            w("    jnz .c%d_p%d_cmp" % (c, p))
    w("    mov eax, [ERRS]")
    w("    mov dx, DATA_PORT")
    w("    out dx, eax")
    w("    mov al, 1")
    w("    cmp dword [ERRS], 0")
    w("    je .done")
    w("    mov al, 0xFF")
    w(".done:")
    w("    out STATUS_PORT, al")
    w("    hlt")
    open(os.path.join(out, "p2i_b1a_alu.asm"), "w").write("\n".join(a) + "\n")
    open(os.path.join(out, "p2i_b1a_alu.json"), "w").write(JSON)
    print("p2i_b1a_alu: %d cases x %d patterns" % (len(CASES), len(PATTERNS)))


main()
