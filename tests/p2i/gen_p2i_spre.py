#!/usr/bin/env python3
"""gen_p2i_spre.py OUT_DIR: writes p2i_spre.asm / .json, the check of spre (a direct store yields the
L1's RAM read port to the next load's D2 probe and reads its own dword a cycle later).

Each case is a store followed at once by loads (and other readers) of the same dword, another byte
of it, the next dword, another line, the same set with another tag, the same page offset in another
page, by the stack, string, x87, read-modify-write and crossing forms, and stores that take the slow
path (the page's dirty bit cleared, or its TLB entry flushed): the load right behind such a store
must wait for it. spre2 (the next load probes in S_SPRE's first cycle, the store prereads in a
second): a second and third load after the store, of its dword or not, other readers in that place
(ALU load, RMW, x87, string, POP, CMP), and loads of lines that are not in the cache (COLD, fresh
lines of each run, written before it, which does not allocate them, so their TLB entry is loaded):
the load beside the store missing while the next one issues, the next one missing, the store's own
line missing. It runs twice on the same inputs: back to back ("fast") and with two NOPs after
every store ("ref"). EAX, EBX, ECX, EDX, the arithmetic flags, ESP and fourteen scratch dwords are
compared; every word of both runs goes to port E4 (so that two cores can be compared word for word)
and a mismatch counts. Four input patterns. Status port E0: 01 when all runs agree, FFh otherwise.
Lines: '!' marks a store (the reference puts two NOPs after it), '#' a set-up line."""
import os, sys

CASES = [
    ("same dword", ["!mov [edi], eax", "mov ebx, [edi]"]),
    ("byte then dword", ["!mov [edi], al", "mov ebx, [edi]"]),
    ("byte lane 1", ["!mov [edi+1], al", "mov ebx, [edi]"]),
    ("word lane 2", ["!mov [edi+2], ax", "mov ebx, [edi]"]),
    ("dword then byte 3", ["!mov [edi], eax", "mov bl, [edi+3]"]),
    ("next dword", ["!mov [edi], eax", "mov ebx, [edi+4]"]),
    ("other line", ["!mov [edi], eax", "mov ebx, [edi+16]"]),
    ("same set other tag", ["!mov [edi], eax", "mov ebx, [edi+2048]"]),
    ("same set and word other tag", ["!mov [edi+4], eax", "mov ebx, [edi+2052]"]),
    ("other page same offset", ["!mov [edi], eax", "mov ebx, [edi+4096]"]),
    ("store other tag, load", ["!mov [edi+2048], eax", "mov ebx, [edi]", "mov ecx, [edi+2048]"]),
    ("alu load same", ["!mov [edi], eax", "add ebx, [edi]"]),
    ("alu loads", ["!mov [edi+4], ecx", "sub ebx, [edi+4]", "adc ecx, [edi]"]),
    ("byte copy", ["mov al, [esi]", "!mov [edi], al", "mov al, [esi+1]", "!mov [edi+1], al",
                   "mov al, [esi+2]", "!mov [edi+2], al", "mov al, [esi+3]", "!mov [edi+3], al",
                   "mov ebx, [edi]"]),
    ("dword copy", ["mov eax, [esi+4]", "!mov [edi+8], eax", "mov ebx, [esi+8]", "!mov [edi+12], ebx",
                    "mov ecx, [edi+8]", "mov edx, [edi+12]"]),
    ("store load store load", ["!mov [edi], eax", "mov ebx, [edi+4]", "!mov [edi+4], ecx",
                               "mov edx, [edi]"]),
    ("store load load", ["!mov [edi], eax", "mov ebx, [edi]", "mov ecx, [edi+4]"]),
    ("store store load", ["!mov [edi], eax", "!mov [edi+4], ebx", "mov ecx, [edi]", "mov edx, [edi+4]"]),
    ("store imm", ["!mov dword [edi], 0x12345678", "mov ebx, [edi]"]),
    ("store imm byte", ["!mov byte [edi+2], 0x5A", "mov ebx, [edi]"]),
    ("push load", ["!push eax", "mov ebx, [esp]", "pop ecx"]),
    ("push pop", ["!push eax", "pop ebx"]),
    ("push push load", ["!push eax", "!push ebx", "mov ecx, [esp+4]", "mov edx, [esp]", "add esp, 8"]),
    ("store then pop", ["#push ecx", "!mov [esp], eax", "pop ebx"]),
    ("store movzx", ["!mov [edi+3], al", "movzx ebx, byte [edi+3]"]),
    ("store movsx", ["!mov [edi+2], ax", "movsx ebx, word [edi+2]"]),
    ("store cmp m", ["!mov [edi], eax", "cmp [edi], ebx", "setz cl"]),
    ("store xchg", ["!mov [edi], eax", "xchg ebx, [edi]"]),
    ("store lodsd", ["#mov esi, edi", "!mov [edi], ecx", "lodsd"]),
    ("store movsd", ["#lea esi, [edi+8]", "#lea edi, [edi+16]", "!mov [esi], eax", "movsd", "#mov edi, SCR"]),
    ("push mem", ["!mov [edi], eax", "push dword [edi]", "pop ebx"]),
    ("two stores same dword", ["!mov [edi], eax", "!mov [edi+1], bl", "mov ecx, [edi]"]),
    ("store, other, same", ["!mov [edi], eax", "mov ebx, [edi+8]", "mov ecx, [edi]"]),
    ("crossing store", ["!mov [edi+2], eax", "mov ebx, [edi+4]", "mov ecx, [edi]"]),
    ("crossing store first", ["!mov [edi+3], eax", "mov ebx, [edi]"]),
    ("crossing load", ["!mov [edi], eax", "mov ebx, [edi+2]"]),
    ("stosd load", ["#push edi", "!stosd", "mov ebx, [edi-4]", "#pop edi"]),
    ("x87 store load", ["fild dword [esi]", "!fistp dword [edi]", "mov ebx, [edi]"]),
    ("fstp load", ["fld dword [esi+4]", "!fstp dword [edi+4]", "mov ebx, [edi+4]"]),
    ("store fld", ["!mov [edi], eax", "fld dword [edi]", "fistp dword [edi+8]", "mov ebx, [edi+8]"]),
    ("rmw then load", ["!add [edi], eax", "mov ebx, [edi]"]),
    ("store word then word", ["!mov [edi+2], bx", "mov cx, [edi+2]"]),
    ("store high byte", ["!mov [edi+1], ah", "mov bl, [edi+1]"]),
    ("store below esp", ["!mov [esp-4], eax", "mov ebx, [esp-4]"]),
    ("store, alu load other tag", ["!mov [edi], eax", "add ebx, [edi+2048]"]),
    ("loop copy", ["#mov ecx, 4", "%%l: mov al, [esi+ecx]", "!mov [edi+ecx], al", "dec ecx", "jnz %%l",
                   "mov ebx, [edi]", "mov edx, [edi+4]"]),
    ("slow dirty same", ["#and dword [PTE_FRESH], 0xFFFFFFBF", "#invlpg [ebp]", "!mov [ebp], eax",
                         "mov ebx, [ebp]"]),
    ("slow dirty other", ["#and dword [PTE_FRESH], 0xFFFFFFBF", "#invlpg [ebp]", "!mov [ebp], eax",
                          "mov ebx, [ebp+4]"]),
    ("slow dirty byte", ["#and dword [PTE_FRESH], 0xFFFFFFBF", "#invlpg [ebp]", "!mov [ebp+1], al",
                         "mov ebx, [ebp]"]),
    ("slow dirty, load other page", ["#and dword [PTE_FRESH], 0xFFFFFFBF", "#invlpg [ebp]",
                                     "!mov [ebp], eax", "mov ebx, [edi]", "mov ecx, [ebp]"]),
    ("slow tlb same", ["#invlpg [ebp]", "!mov [ebp], eax", "mov ebx, [ebp]"]),
    ("slow tlb then fast", ["#invlpg [ebp]", "!mov [ebp], eax", "mov ebx, [edi]", "!mov [edi], ecx",
                            "mov edx, [ebp]"]),
    ("slow tlb alu", ["#invlpg [ebp]", "!mov [ebp+4], ecx", "add ebx, [ebp+4]"]),
    ("slow tlb push", ["#invlpg [ebp]", "!mov [ebp], eax", "push dword [ebp]", "pop ecx"]),
    # a read loads the page's TLB entry with the dirty bit clear: the store goes to paging (to set
    # it) while the load behind it hits that entry and the cache
    ("slow dirty, entry loaded", ["#and dword [PTE_FRESH], 0xFFFFFFBF", "#invlpg [ebp]",
                                  "#mov ecx, [ebp+8]", "!mov [ebp], eax", "mov ebx, [ebp]"]),
    ("slow dirty, entry loaded, word", ["#and dword [PTE_FRESH], 0xFFFFFFBF", "#invlpg [ebp]",
                                        "#mov ecx, [ebp+8]", "!mov [ebp+2], ax", "mov ebx, [ebp]"]),
    ("slow dirty, entry loaded, alu", ["#and dword [PTE_FRESH], 0xFFFFFFBF", "#invlpg [ebp]",
                                       "#mov ecx, [ebp+8]", "!mov [ebp+4], edx", "add ebx, [ebp+4]"]),
    ("slow dirty, entry loaded, other", ["#and dword [PTE_FRESH], 0xFFFFFFBF", "#invlpg [ebp]",
                                         "#mov ecx, [ebp+8]", "!mov [ebp], eax", "mov ebx, [ebp+4]",
                                         "mov edx, [ebp]"]),
    # spre2: the load after the one beside the store probes in S_SPRE's first cycle, the store
    # prereads in a second one
    ("deferred byte lane", ["!mov [edi+1], al", "mov ebx, [edi+8]", "mov ecx, [edi]"]),
    ("deferred word lane", ["!mov [edi+2], ax", "mov ebx, [edi+4]", "mov ecx, [edi]"]),
    ("deferred byte of dword", ["!mov [edi], eax", "mov ebx, [edi+4]", "mov cl, [edi+3]"]),
    ("deferred other, then stored", ["!mov [edi+1], al", "mov ebx, [edi+8]", "mov ecx, [edi+4]",
                                     "mov edx, [edi]"]),
    ("store, three loads", ["!mov [edi], eax", "mov ebx, [edi+4]", "mov ecx, [edi]", "mov edx, [edi+8]"]),
    ("store, four loads", ["!mov [edi+4], eax", "mov ebx, [edi]", "mov ecx, [edi+4]", "mov edx, [edi+8]",
                           "mov eax, [edi+4]"]),
    ("load load add store loop", ["#mov ecx, 4", "%%l: mov eax, [esi+ecx*4]", "mov edx, [esi+ecx*4+4]",
                                  "add eax, edx", "!mov [edi+ecx*4], eax", "dec ecx", "jnz %%l",
                                  "mov ebx, [edi+4]", "mov edx, [edi+16]"]),
    ("store, load, alu same", ["!mov [edi], eax", "mov ebx, [edi+4]", "add ecx, [edi]"]),
    ("store, load, rmw", ["!mov [edi], eax", "mov ebx, [edi+4]", "add [edi], ecx", "mov edx, [edi]"]),
    ("store, load, fld", ["!mov [edi+8], eax", "mov ebx, [edi+4]", "fld dword [edi+8]",
                          "fistp dword [edi+12]", "mov ecx, [edi+12]"]),
    ("store, load, lodsd", ["#mov esi, edi", "!mov [edi], ecx", "mov ebx, [edi+4]", "lodsd"]),
    ("store, load, pop", ["#push ecx", "!mov [edi], eax", "mov ebx, [edi+4]", "pop edx"]),
    ("store, load, cmp m", ["!mov [edi], eax", "mov ebx, [edi+4]", "cmp [edi], ecx", "setz dl"]),
    # ... with lines that are not in the cache (COLD: two fresh lines of each run, written before it
    # without being read, so their TLB entry is loaded)
    ("beside miss, deferred hit", ["#mov ebp, COLD", "!mov [edi], eax", "mov ebx, [ebp]", "mov ecx, [edi]"]),
    ("beside miss, deferred same line", ["#mov ebp, COLD", "!mov [edi], eax", "mov ebx, [ebp]",
                                         "mov ecx, [ebp+4]"]),
    ("beside hit, deferred miss", ["#mov ebp, COLD", "!mov [edi], eax", "mov ebx, [edi+4]",
                                   "mov ecx, [ebp+16]"]),
    ("both miss", ["#mov ebp, COLD", "!mov [edi], eax", "mov ebx, [ebp]", "mov ecx, [ebp+16]",
                   "mov edx, [edi]"]),
    ("store cold, deferred reads it", ["#mov ebp, COLD", "!mov [ebp], eax", "mov ebx, [edi]",
                                       "mov ecx, [ebp]"]),
    ("store cold byte, deferred dword", ["#mov ebp, COLD", "!mov [ebp+2], al", "mov ebx, [edi]",
                                         "mov ecx, [ebp]"]),
    ("store cold, beside reads it", ["#mov ebp, COLD", "!mov [ebp+4], eax", "mov ebx, [ebp+4]",
                                     "mov ecx, [ebp]"]),
    ("deferred miss alu", ["#mov ebp, COLD", "!mov [edi], eax", "mov ebx, [edi+4]", "add ecx, [ebp+8]"]),
]
COLD_BASE = 0x6A000      # COLD of run k (two runs per case and pattern) = COLD_BASE + 64 k
COLD_INIT = [0, 4, 8, 12, 16, 20, 24, 28]

PATTERNS = [
    [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16],
    [0xFFFFFFFF, 0x80000000, 0x7FFFFFFF, 1, 0xFFFF0000, 0x0000FFFF, 0xFF00FF00, 0x00FF00FF,
     0xFFFFFFFE, 0x80000001, 0x00000000, 0x7FFF8000, 0x8000FFFF, 0xFFFF8000, 0x00008000, 0x3F800000],
    [0x12345678, 0x9ABCDEF0, 0x0F1E2D3C, 0x4B5A6978, 0x87968574, 0xA5A5A5A5, 0x5A5A5A5A,
     0xDEADBEEF, 0xCAFEBABE, 0x01020304, 0xF0E0D0C0, 0x13579BDF, 0x2468ACE0, 0x76543210, 0x3C3C3C3C,
     0x40490FDB],
    [0x00000000, 0xFFFFFFFF, 0x00000001, 0x80000000, 0x7FFFFFFF, 0x000000FF, 0x0000FF00,
     0x00FF0000, 0xFF000000, 0x55555555, 0xAAAAAAAA, 0x00000080, 0x00008000, 0x00800000, 0x80808080,
     0x00000003],
]
REGS = [
    [0x00000010, 0x00000020, 0x00000003, 0x00000040],
    [0xFFFFFFFF, 0x80000000, 0x0000001F, 0x7FFFFFFF],
    [0x89ABCDEF, 0x01234567, 0x00000005, 0xFEDCBA98],
    [0x00000000, 0x00000001, 0x00000021, 0x80000001],
]
# the scratch dwords of a run: their address and initial value
SCRATCH = [("SCR + %d" % (i * 4), 0x11111111 * (i + 1)) for i in range(8)] + [
    ("SCR + 2048", 0xA0A0A0A0), ("SCR + 2052", 0xA1A1A1A1),
    ("SCR + 4096", 0xB0B0B0B0), ("SCR + 4100", 0xB1B1B1B1),
    ("FRESH", 0xC0C0C0C0), ("FRESH + 4", 0xC1C1C1C1)]
NWORDS = 6 + len(SCRATCH)       # EAX EBX ECX EDX flags ESP + the scratch dwords

# 32-bit flat protected mode with paging (code segment base 10000h, the first 512 KB identity mapped;
# the page directory at 0, the page table at 1000h; the PTEs have no dirty bit)
JSON = """{
  "asm": "p2i_spre.asm",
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
    w("; p2i_spre.asm - generated by gen_p2i_spre.py (P2i Lab, spre check): see the generator's text.")
    w("; Status port E0: 01 when the back-to-back and the NOP-separated runs of every case agree.")
    w("BITS 32")
    w("ORG 0")
    w("STATUS_PORT equ 0xE0")
    w("DATA_PORT   equ 0xE4")
    w("MEM         equ 0x00060000      ; the patterns (64 bytes each); the code (from 10000h) ends below")
    w("REGV        equ 0x00061000      ; the registers of each pattern (16 bytes each)")
    w("RES         equ 0x00062000      ; the words of one run")
    w("ERRS        equ 0x00062800")
    w("SCR         equ 0x00064000      ; the scratch line (+2048: the same set; +4096: another page)")
    w("FRESH       equ 0x00068000      ; the page whose dirty bit the slow cases clear")
    w("PTE_FRESH   equ 0x00001000 + (FRESH >> 12) * 4")
    w("times 0x400 - ($ - $$) db 0xCC")
    w("start:")
    w("    mov esp, 0x0007F000")
    w("    mov dword [ERRS], 0")
    w("    fninit")
    for p, pat in enumerate(PATTERNS):
        for i, v in enumerate(pat):
            w("    mov dword [MEM + %d], 0x%08X" % (p * 64 + i * 4, v))
        for i, v in enumerate(REGS[p]):
            w("    mov dword [REGV + %d], 0x%08X" % (p * 16 + i * 4, v))
    for c, (name, lines) in enumerate(CASES):
        for p in range(len(PATTERNS)):
            w("; case %d (%s), pattern %d" % (c, name, p))
            for f, form in enumerate(("fast", "ref")):
                for addr, v in SCRATCH:
                    w("    mov dword [%s], 0x%08X" % (addr, v))
                cold = COLD_BASE + 64 * ((c * len(PATTERNS) + p) * 2 + f)
                if any("COLD" in l for l in lines):
                    # the same values in both runs; stores do not allocate a line
                    for o in COLD_INIT:
                        w("    mov dword [0x%X], 0x%08X" % (cold + o, 0xC0D00000 + o * 0x1111 + p))
                # the lines the cases read, in the cache
                w("    mov eax, [SCR + 2048]")
                w("    mov eax, [SCR + 4096]")
                w("    mov eax, [SCR + 16]")
                w("    cmp esp, esp                ; the same flags before both runs")
                w("    mov esi, MEM + %d" % (p * 64))
                w("    mov edi, SCR")
                w("    mov ebp, FRESH")
                w("    mov eax, [REGV + %d]" % (p * 16))
                w("    mov ebx, [REGV + %d]" % (p * 16 + 4))
                w("    mov ecx, [REGV + %d]" % (p * 16 + 8))
                w("    mov edx, [REGV + %d]" % (p * 16 + 12))
                w("    cld")
                w("    %s" % ("stc" if p & 1 else "clc"))
                w("    align 16")
                tag = "c%d_p%d_%s" % (c, p, form)
                for l in lines:
                    store = l.startswith("!")
                    l = l.lstrip("#!").replace("COLD", "0x%X" % cold)
                    w("    " + l.replace("%%", "." + tag + "_"))
                    if form == "ref" and store:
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
                w("    mov [RES + 20], esp")
                for i, (addr, v) in enumerate(SCRATCH):
                    w("    mov eax, [%s]" % addr)
                    w("    mov [RES + %d], eax" % (24 + i * 4))
                w("    mov esi, RES")
                w("    mov ebx, RES + %d" % (128 if form == "fast" else 256))
                w("    mov ecx, %d" % NWORDS)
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
            w("    mov esi, RES + 128")
            w("    mov ecx, %d" % NWORDS)
            w(".c%d_p%d_cmp:" % (c, p))
            w("    mov eax, [esi]")
            w("    cmp eax, [esi + 128]")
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
    # the code (linear 10000h up) must end below the data: an assembly error (negative TIMES) if not
    w("    times 0 - (($ - $$) > (MEM - 0x10000)) db 0")
    open(os.path.join(out, "p2i_spre.asm"), "w").write("\n".join(a) + "\n")
    open(os.path.join(out, "p2i_spre.json"), "w").write(JSON)
    print("p2i_spre: %d cases x %d patterns" % (len(CASES), len(PATTERNS)))


main()
