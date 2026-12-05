#!/usr/bin/env python3
"""gen_p2i_qcap.py OUT_DIR: writes p2i_qcap.asm / .json and p2i_qcap_wrap.asm / .json, the check of the Fast
core's queue copy (P2I_CORE_FAST, qcap): a relative branch (Jcc, JMP, CALL rel) whose target is still in the
prefetch queue (the last 8 dwords fetched since the last flush) takes its target's 16-byte line from the queue
instead of fetching it. Test plan: the qcap design study, section 4 (parts A to F).

p2i_qcap (CS base 10000h, data segments flat, paging on, IF = 1 so that a +fuzz_irq_period run takes interrupts):
Part A, forward targets: JZ rel8 taken, JNZ rel8 not taken, JZ rel32, JMP rel8, JMP rel32, CALL rel32 (call T /
jmp short after / T: add ebx,k / ret), 66h JZ rel16 and 66h JMP rel8 (at EIP < 64K), each with the branch at line
offset 0, 6, 11, 14 (NOPs before it) and d = 0, 1, 3, 7, 12, 13, 15, 16, 17, 24, 29, 31, 32, 33, 40 (32, 33, 40:
out of range, controls). The skipped bytes are "mov eax, BAD+case" (5 bytes) then INC EAX for the rest; the target
is "add ebx, k". CALL needs d >= 2 (its JMP SHORT); CALL with d 0 and 1 is left out. Extras: two branches into one
line (JZ into the next line, then a JZ to a later byte of that line), and a JZ rel8 at offset 14 of a line
entered at its offset 8 (the window starts at word 2), d = 1, 9, 17, 25 (25: past the window).
Part B, backward targets. B1: loops of 5 turns with d = -3, -8, -16, -17, -24, -31, -32, -33, -40 as JNZ rel8,
JNZ rel32, 66h JNZ rel8 (66 75) and JMP rel8 back (exit by JZ in the body); the body is INC ESI (when it fits),
NOPs, DEC ECX; a d too short for the form (the target inside the branch, or no room for DEC ECX / the exit) is
left out. B2: top: inc esi / cmp ecx,ecx / jmp short mid (or jz mid) / mov eax,BAD / mid: dec ecx / jnz top,
with top in the line of mid and in the line before. B3, the deterministic catch of +p2i_qcap_breakwin: ffar at a
line start Y, back at Y-21 ("back: add esi,1 / jmp near ffar"), entered by "jmp near ffar"; "ffar: dec ecx /
jnz back" with JNZ rel8 (d = -24) and with 0F 85 (d = -28). The jnz's target position is -21 = 43 (half 0,
which holds line Y): with the switch the copy of line Y is used for Y-21.
Part C, self-modifying code: before each pass a store writes the value of that pass into the target T, then
k = 0, 1, 2, 3, 5, 8 NOPs, then the branch to T. Store forms, with EBX the address: MOV [EBX],DL into the imm8
of "T: mov al, imm8"; MOV [EBX],DX and MOV [EBX],EDX into the imm32 of "T: mov eax, imm32"; ADD [EBX],DL (an
RMW) into the imm8; PUSH EDX with ESP = T+5 (CLI around it); REP STOSB of 4 bytes (EDI = T+1); FST m32 into the
imm32 (an FPU check at the start: without an FPU the store does nothing and the old value is expected); a MOV
[EBX],DL through the alias page (linear 80000h maps the code page at EIP 16000h, ALIAS_EIP, where those cases
sit, after the other part C cases); and the
crossing forms with T at a line start: MOV [EBX],EDX at line offset 13 and MOV [EBX],DX and XOR [EBX],DX at
offset 15, whose last byte is T's opcode (one of MOV / ADD / OR / AND / SUB / XOR AL,imm8 by pass; the other
stored bytes are the bytes already there). Directions: forward in the same line (JMP SHORT at a line start,
the store in the line before), forward into the next line (JMP SHORT at offset 14, rel8 0: T at the next line
start), and a backward loop of 3 turns back to T (MOV byte / word / dword and ADD only: their store's first
byte is in T's line). The crossing forms run forward into the next line only, the alias, PUSH, STOSB and FST
forms both forward directions. Controls: a byte store at offset 14 and a dword store at offset 12 (the last
offset that does not cross) of the line before T's, both into skipped bytes: a copy may be taken, T keeps its
value. After every pass two taken CALLs to two lines far away (with their RETs) leave neither branch-target
entry holding T's line. They do not keep out the branch's own fetch of T's line, launched before a slow store
has written it: run 636 (XOR [EBX],DX at offset 15) found that way that the fetched lines' store compare missed
crossing stores (fixed by speckill, which compares the in-page line and covers linear aliases too).
Part D, kills: MOV CR3 and MOV CR0 with their own value, INVLPG of an unrelated page, each right before a JZ
into the queue and with 3 NOPs between; the remap: code page P copied to the spare page 60000h with T's
"mov al, 0A0h" changed to 0B0h, P's PTE pointed there, INVLPG, then JZ to T (T in the queue, fetched from P
before; T at P+400h, whose line bits 11:4 are not the PTE's): AL = 0B0h; the absent page: P2's PTE cleared,
INVLPG, JZ to T at P2+0 (in the queue): a #PF with CR2 = T, the handler restores the PTE.
Part F: TF over a taken JZ into the queue (target in the JZ's line, and in the next line): the #DB handler logs
each EIP and ends the stepping at a stop address; the log must hold the JZ's EIP followed by its target's. The CS
limit: descriptor 18h (base 10000h, byte limit inside the skipped bytes between a JZ or JMP rel8 and its
in-queue target): #GP(0) from CS 18h, recorded (the frame's EIP is recorded, not checked).

p2i_qcap_wrap (part E, 16-bit IP wrap of a 66h branch in the 32-bit code segment): good pads (a NOP sled to
"mov al, 5Ah" / 5Bh) at EIP 0-3Fh and 100h-13Fh, GDT / IDT at 200h; branch sites at EIP FFE9h (66 0F 84 rel16,
entered at the CMP ECX,ECX at FFE7h) and FFF0h (66 EB or 66 74 rel8), patched before each case: targets FFFFh,
FFF8h and FFF3h (no wrap, a sled to "mov al, 48h" whose imm8 is the byte at 10000h), FFE0h (backward,
"mov al, 5Ch"), 0000h, 0007h, 0010h, 0020h (wrap: G0); the queue-side positions 10000h+ are bad pads (DEC EAX
at 10000h, a NOP sled to "mov al, 0EEh"); and 66 EB 02 / 66 74 02 at EIP 10100h (EIP + length above 64K: new
IP 0105h, G1). The plan's d = -10h would land inside the JMP at FFE2h: -13h (S1) and -0Eh (S2) reach FFE0h.

Every case runs 3 passes (the first one cold: its lines were never fetched) and then writes nine words to port
E4: EAX, EBX, ECX, EDX, ESI, EDI, the flags (masked 8D5h), the counts (#PF | #GP << 8 | #DB log << 16) and the
error count. Self-checks (expected registers by case and pass) add to the error count; at the end: the error
count, the FPU flag, then status E0 = 01 when no check failed, FFh otherwise (an unexpected exception: FFh at
once). The check: status 01 and the same words with and without +p2i_qcap_off (and with +fuzz_irq_period);
+p2i_qcap_stats must show copies. +p2i_qcap_breakwin must stop in B3 at the latest (P2I QCAP MISMATCH, check
(c)); the B1 loops with d -33 and -40 may stop it first. +p2i_qcap_breakdirty must stop (check (b) or P2I SMC
MISMATCH) or end with status FFh in part C (k >= 2, forward and backward) and part D (remap, absent page).

Fixed choices: k = case mod 120 + 1; BAD = 0BAD00000h; the pass values come from a fixed LCG seeded with the case
number; AL0 = 5Ch and imm8 27h for the crossing targets. Order in p2i_qcap: the 66h cases of parts A and B1 first
(their targets must stay below 64K), then A, B, C, C's alias cases (at ALIAS_EIP), D, F. cycles (a cap): 20M
for p2i_qcap (about 200K instructions, an estimate), 4M for p2i_qcap_wrap."""
import os, sys

JSON_MAIN = """{
  "asm": "p2i_qcap.asm",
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
    "GS": { "base": "0x00000000", "limit": "0xffffffff", "flags": "0x29e0" }
  },
  "page_tables": [
    ["0x00000000", "0x00000000", 128, "RWU"],
    ["0x00080000", "@ALIAS_PHYS@", 1, "RWU"]
  ]
}
"""
JSON_WRAP = JSON_MAIN.replace("p2i_qcap.asm", "p2i_qcap_wrap.asm").replace('"cycles": 20000000', '"cycles": 4000000') \
                     .replace(',\n    ["0x00080000", "@ALIAS_PHYS@", 1, "RWU"]', '')

CS_BASE = 0x10000
ALIAS_EIP = 0x16000            # the code page (EIP) the alias page (linear 80000h) maps: part C's alias cases
ALIAS_LIN = 0x80000
CODE_END = 0x4E000             # the code must end below linear 5E000h (UNREL, SPARE, the variables, the stack)
BAD = 0xBAD00000               # skipped "mov eax, BAD + case"
AL0 = 0x5C                     # AL before an "op al, imm8" target
IMM = 0x27                     # that target's imm8
OPS = {0xB0: lambda a, i: i, 0x04: lambda a, i: (a + i) & 0xFF, 0x0C: lambda a, i: a | i,
       0x24: lambda a, i: a & i, 0x2C: lambda a, i: (a - i) & 0xFF, 0x34: lambda a, i: a ^ i}
NOP = 0x90


def le16(v):
    return [v & 0xFF, (v >> 8) & 0xFF]


def le32(v):
    v &= 0xFFFFFFFF
    return [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, v >> 24]


def rol32(v, n):
    v &= 0xFFFFFFFF
    return ((v << n) | (v >> (32 - n))) & 0xFFFFFFFF


def skip_bytes(n, case):
    """n skipped bytes: "mov eax, BAD + case" as often as it fits, then INC EAX; and EAX after them (from e)"""
    m, r = divmod(n, 5)
    b = []
    for _ in range(m):
        b += [0xB8] + le32(BAD + case)
    b += [0x40] * r
    return b, (lambda e: ((BAD + case if m else e) + r) & 0xFFFFFFFF)


class Gen:
    def __init__(self, name):
        self.name = name
        self.a = []
        self.n = 0
        self.words = 0
        self.tables = []

    def w(self, s):
        self.a.append(s)

    def db(self, bs, cmt=""):
        if bs:
            self.w("    db " + ", ".join("0x%02X" % (b & 0xFF) for b in bs) + ("    ; " + cmt if cmt else ""))

    def table(self, lab, vals):
        """a dword table, read with [ebp*4 + lin(lab) - 4]: vals[0] for the first pass (EBP = 3)"""
        self.tables.append("%s: dd %s" % (lab, ", ".join("0x%08X" % (v & 0xFFFFFFFF) for v in reversed(vals))))

    def begin(self, title, regs=None, pre=()):
        """a case: its run comment, its registers (a value or an expression, "%(c)d" = the case), the pre lines
        (once), 3 passes (EBP); returns the case number and the registers"""
        c = self.n
        self.n += 1
        self.words += 9
        r = {"eax": 0xA5000000 + c, "ebx": 0, "ecx": 0x11110000 + c, "edx": 0x22220000 + c,
             "esi": 0x33330000 + c, "edi": 0x44440000 + c}
        if regs:
            r.update(regs)
        self.w("; run %d: %s" % (c, title))
        for k in ("eax", "ebx", "ecx", "edx", "esi", "edi"):
            v = r[k]
            self.w("    mov %s, %s" % (k, v % {"c": c} if isinstance(v, str) else "0x%08X" % (v & 0xFFFFFFFF)))
        for s in pre:
            self.w(s)
        self.w("    mov ebp, 3")
        self.w("c%d_p:" % c)
        return c, r

    def region(self, c):
        self.w("    align 16, db 0xCC")
        self.w("c%d_r:" % c)

    def pchk(self, c, reg, table):
        """a check in the pass loop: reg against the table entry of this pass"""
        self.w("    cmp %s, [ebp*4 + 0x10000 + c%d_%s - 4]" % (reg, c, table))
        self.w("    je c%d_k" % c)
        self.w("    inc dword [ERRS]")
        self.w("c%d_k:" % c)

    def end(self, c, checks, post=()):
        """the pass loop's end, the checks (operand, value or expression), post lines, the report"""
        self.w("    dec ebp")
        self.w("    jnz near c%d_p" % c)
        for reg, v in checks:
            self.w("    CHK %s, %s" % (reg, v if isinstance(v, str) else "0x%08X" % (v & 0xFFFFFFFF)))
        for s in post:
            self.w(s)
        self.w("    call emit")

    def assert_le(self, label, limit):
        """NASM stops ("TIMES value -1 is negative") when label is above limit"""
        self.w("    times -(((%s) - (%s - $$)) >> 63) db 0      ; assert %s <= %s" % (limit, label, label, limit))


def common_head(g):
    """equates, the CHK macro"""
    w = g.w
    w("; %s.asm - generated by gen_p2i_qcap.py (P2i Lab, the Fast core's queue copy): see the generator's text."
      % g.name)
    w("; Every run writes nine words to port E4; then the error count and the FPU flag; status port E0: 01 at the end.")
    w("BITS 32")
    w("ORG 0")
    w("STATUS_PORT equ 0xE0")
    w("DATA_PORT   equ 0xE4")
    w("RES         equ 0x0006F000             ; emit's words")
    w("ERRS        equ 0x0006F100             ; failed self-checks")
    w("FAULTS      equ 0x0006F104             ; #PF count")
    w("GPN         equ 0x0006F108             ; #GP count")
    w("DBN         equ 0x0006F10C             ; #DB log length")
    w("RESUME      equ 0x0006F110             ; #GP: where to go on (CS 08h), 0: unexpected")
    w("PF_PTE      equ 0x0006F114             ; #PF: the PTE to restore, 0: unexpected")
    w("PF_VAL      equ 0x0006F118             ; #PF: its value")
    w("CR2_LOG     equ 0x0006F11C")
    w("PF_EIP      equ 0x0006F120")
    w("GP_EIP      equ 0x0006F124")
    w("GP_CS       equ 0x0006F128")
    w("GP_ERR      equ 0x0006F12C")
    w("DBSTOP      equ 0x0006F130             ; #DB: the EIP that ends the stepping")
    w("HAVE_FPU    equ 0x0006F134")
    w("CONT        equ 0x0006F138             ; part E: the case's continuation")
    w("SW          equ 0x0006F13C")
    w("SAVED       equ 0x0006F140")
    w("DBLOG       equ 0x0006F200             ; #DB log, 64 dwords")
    w("SPARE       equ 0x00060000             ; the remap's spare page")
    w("UNREL       equ 0x0005E000             ; the unrelated page of INVLPG")
    w("")
    w("; CHK reg, value: a failed self-check adds 1 to ERRS")
    w("%macro CHK 2")
    w("    cmp %1, %2")
    w("    je %%ok")
    w("    inc dword [ERRS]")
    w("%%ok:")
    w("%endmacro")
    w("")


def base_handlers(g):
    """bad_handler, the INTR handler and emit"""
    w = g.w
    w("; an exception no case expects: the vector is unknown, status FFh at once")
    w("bad_handler:")
    w("    mov eax, 0xBAD0BAD0")
    w("    mov dx, DATA_PORT")
    w("    out dx, eax")
    w("    mov al, 0xFF")
    w("    out STATUS_PORT, al")
    w("    hlt")
    w("; INTR (+fuzz_irq_period, vector 20h): nothing")
    w("irq_handler:")
    w("    iretd")
    w("; emit: EAX, EBX, ECX, EDX, ESI, EDI, the flags (masked), #PF | #GP << 8 | #DB log << 16, the error count")
    w("emit:")
    w("    pushfd")
    w("    mov [RES], eax")
    w("    mov [RES + 4], ebx")
    w("    mov [RES + 8], ecx")
    w("    mov [RES + 12], edx")
    w("    mov [RES + 16], esi")
    w("    mov [RES + 20], edi")
    w("    pop eax")
    w("    and eax, 0x8D5")
    w("    mov [RES + 24], eax")
    w("    mov eax, [DBN]")
    w("    shl eax, 8")
    w("    or eax, [GPN]")
    w("    shl eax, 8")
    w("    or eax, [FAULTS]")
    w("    mov [RES + 28], eax")
    w("    mov eax, [ERRS]")
    w("    mov [RES + 32], eax")
    w("    mov dx, DATA_PORT")
    w("    mov ecx, 9")
    w("    mov esi, RES")
    w(".o:")
    w("    lodsd")
    w("    out dx, eax")
    w("    loop .o")
    w("    ret")


def tables_handlers(g, full=True):
    """GDT, IDT (vectors 0-20h), the handlers, emit and the eviction targets (full); else (part E) the GDT and
    IDT only, every vector but 20h to bad_handler"""
    w = g.w
    w("align 8")
    w("gdt:")
    w("    dq 0")
    w("    dq 0x00cf9b010000ffff                 ; 08h: code, base 00010000h")
    w("    dq 0x00cf93000000ffff                 ; 10h: data, base 0")
    w("    dq 0                                  ; 18h: code with a byte limit (part F), written there")
    w("gdt_end:")
    w("gdt_desc:")
    w("    dw gdt_end - gdt - 1")
    w("    dd 0x00010000 + gdt")
    w("align 8")
    w("idt:")
    gates = ({1: "db_handler", 13: "gp_handler", 14: "pf_handler", 0x20: "irq_handler"} if full
             else {0x20: "irq_handler"})
    for v in range(0x21):
        w("    dw %s, 0x0008" % gates.get(v, "bad_handler"))
        w("    db 0, 0x8e")
        w("    dw 0")
    w("idt_end:")
    w("idt_desc:")
    w("    dw idt_end - idt - 1")
    w("    dd 0x00010000 + idt")
    w("")
    if not full:
        return
    base_handlers(g)
    w("; #DB: log EIP (64 at most); at DBSTOP clear TF in the frame")
    w("db_handler:")
    w("    push eax")
    w("    push ebx")
    w("    mov ebx, [DBN]")
    w("    mov eax, [esp + 8]")
    w("    cmp ebx, 64")
    w("    jae .full")
    w("    mov [DBLOG + ebx*4], eax")
    w("    inc dword [DBN]")
    w(".full:")
    w("    cmp eax, [DBSTOP]")
    w("    jne .go")
    w("    and dword [esp + 16], ~0x100")
    w(".go:")
    w("    pop ebx")
    w("    pop eax")
    w("    iretd")
    w("; #GP: expected only with RESUME set: count, record the frame, go on at RESUME in CS 08h")
    w("gp_handler:")
    w("    push eax")
    w("    mov eax, [RESUME]")
    w("    test eax, eax")
    w("    jz bad_handler")
    w("    inc dword [GPN]")
    w("    mov eax, [esp + 4]")
    w("    mov [GP_ERR], eax")
    w("    mov eax, [esp + 8]")
    w("    mov [GP_EIP], eax")
    w("    mov eax, [esp + 12]")
    w("    and eax, 0xFFFF")
    w("    mov [GP_CS], eax")
    w("    mov eax, [RESUME]")
    w("    mov [esp + 8], eax")
    w("    mov dword [esp + 12], 0x0008")
    w("    mov dword [RESUME], 0")
    w("    pop eax")
    w("    add esp, 4")
    w("    iretd")
    w("; #PF: expected only with PF_PTE set: count, record CR2 and EIP, restore the PTE, return to the instruction")
    w("pf_handler:")
    w("    push eax")
    w("    push ebx")
    w("    mov eax, [PF_PTE]")
    w("    test eax, eax")
    w("    jz bad_handler")
    w("    inc dword [FAULTS]")
    w("    mov ebx, [PF_VAL]")
    w("    mov [eax], ebx")
    w("    mov dword [PF_PTE], 0")
    w("    mov eax, cr2")
    w("    mov [CR2_LOG], eax")
    w("    mov eax, [esp + 12]")
    w("    mov [PF_EIP], eax")
    w("    mov eax, cr3")
    w("    mov cr3, eax")
    w("    pop ebx")
    w("    pop eax")
    w("    add esp, 4")
    w("    iretd")
    w("; the eviction targets: two lines far from every case")
    w("    align 64, db 0xCC")
    w("ev1:")
    w("    ret")
    w("    align 64, db 0xCC")
    w("ev2:")
    w("    ret")
    w("")


def start_code(g, first):
    """protected-mode setup: tables, stack, variables, the FPU check; IF = 1; then the first case"""
    w = g.w
    w("start:")
    w("    cli")
    w("    lgdt [cs:gdt_desc]")
    w("    lidt [cs:idt_desc]")
    w("    mov esp, 0x00070000")
    w("    cld")
    w("    xor eax, eax")
    w("    mov edi, ERRS")
    w("    mov ecx, 64")
    w("    rep stosd")
    w("    mov word [SW], 0x5A5A")
    w("    fninit")
    w("    fnstsw [SW]")
    w("    cmp word [SW], 0")
    w("    sete byte [HAVE_FPU]")
    w("    sti")
    w("    jmp near %s" % first)


def finish(g):
    w = g.w
    w("; the end: the error count, the FPU flag, the status (01 when no check failed)")
    w("finish:")
    w("    cli")
    w("    mov dx, DATA_PORT")
    w("    mov eax, [ERRS]")
    w("    out dx, eax")
    w("    mov eax, [HAVE_FPU]")
    w("    and eax, 0xFF")
    w("    out dx, eax")
    w("    mov eax, [ERRS]")
    w("    neg eax")
    w("    sbb al, al")
    w("    or al, 0x01")
    w("    out STATUS_PORT, al")
    w("    hlt")
    w("")
    w("; the cases' tables (read only)")
    w("    align 16, db 0xCC")
    for t in g.tables:
        w(t)
    g.words += 2

# ---------------------------------------------------------------- part A: forward targets
A_D = [0, 1, 3, 7, 12, 13, 15, 16, 17, 24, 29, 31, 32, 33, 40]
A_O = [0, 6, 11, 14]
A_BR = {"jz8": lambda d: [0x74, d], "jnz8": lambda d: [0x75, d], "jz32": lambda d: [0x0F, 0x84] + le32(d),
        "jmp8": lambda d: [0xEB, d], "jmp32": lambda d: [0xE9] + le32(d),
        "o16jz16": lambda d: [0x66, 0x0F, 0x84] + le16(d), "o16jmp8": lambda d: [0x66, 0xEB, d]}
A_NAME = {"jz8": "JZ rel8", "jnz8": "JNZ rel8 not taken", "jz32": "JZ rel32", "jmp8": "JMP rel8",
          "jmp32": "JMP rel32", "call32": "CALL rel32", "o16jz16": "66h JZ rel16", "o16jmp8": "66h JMP rel8"}


def part_a(g, forms):
    """the branch at offset o of an aligned line, d skipped bytes, T: add ebx, k (ZF = 1 from cmp ecx, ecx)"""
    for form in forms:
        for o in A_O:
            for d in A_D:
                if form == "call32" and d < 2:
                    continue                      # no room for the JMP SHORT after the call
                c, r = g.begin("A %s at line offset %d, d %d" % (A_NAME[form], o, d))
                k = c % 120 + 1
                eax = r["eax"]
                b = [NOP] * o
                if form == "call32":
                    sk, f = skip_bytes(d - 2, c)
                    b += [0xE8] + le32(d) + [0xEB, d + 2] + sk + [0x83, 0xC3, k, 0xC3]
                else:
                    sk, f = skip_bytes(d, c)
                    b += A_BR[form](d) + sk + [0x83, 0xC3, k]
                    if form == "jnz8":
                        for _ in range(3):
                            eax = f(eax)
                g.w("    cmp ecx, ecx")
                g.w("    jmp near c%d_r" % c)
                g.region(c)
                g.db(b)
                g.end(c, [("eax", eax), ("ebx", 3 * k)])


def part_a_extra(g):
    c, r = g.begin("A two branches into one line: JZ at 6 to 17, then JZ at 22 to 29")
    k = c % 120 + 1
    sk, _ = skip_bytes(9, c)
    b = [NOP] * 6 + [0x74, 9] + sk + [0x83, 0xC3, k, 0x39, 0xC9, 0x74, 5, 0xB8] + le32(BAD + c) + [0x83, 0xC3, k]
    assert len(b) == 32
    g.w("    cmp ecx, ecx")
    g.w("    jmp near c%d_r" % c)
    g.region(c)
    g.db(b)
    g.end(c, [("eax", r["eax"]), ("ebx", 6 * k)])
    for d in (1, 9, 17, 25):
        c, r = g.begin("A line entered at offset 8 (window from its word 2), JZ rel8 at 14, d %d" % d)
        k = c % 120 + 1
        sk, _ = skip_bytes(d, c)
        g.w("    cmp ecx, ecx")
        g.w("    jmp near c%d_r + 8" % c)
        g.region(c)
        g.db([0xCC] * 8 + [NOP] * 6 + [0x74, d] + sk + [0x83, 0xC3, k])
        g.end(c, [("eax", r["eax"]), ("ebx", 3 * k)])


# ---------------------------------------------------------------- part B: backward targets
B_D = [-3, -8, -16, -17, -24, -31, -32, -33, -40]
B_NAME = {"jnz8": "JNZ rel8", "jnz32": "JNZ rel32", "o16jnz8": "66h JNZ rel8", "jmp8": "JMP rel8 back (JZ out)"}


def part_b1(g, forms):
    """loops of 5 turns: top (a line start): the body, the branch back to top (d = -(body + branch))"""
    for form in forms:
        for d in B_D:
            n = -d
            if form == "jmp8":
                b = n - 2
                if b < 3:
                    continue                      # no room for DEC ECX and the JZ out
                body = ([0x46] if b >= 4 else []) + [0x49]
                body += [0x74, n - len(body) - 2]
                body += [NOP] * (b - len(body))
                code = body + [0xEB, d & 0xFF]
                esi = 5 if b >= 4 else 0
            else:
                ln = {"jnz8": 2, "jnz32": 6, "o16jnz8": 3}[form]
                b = n - ln
                if b < 1:
                    continue                      # the target would be inside the branch
                body = ([0x46] + [NOP] * (b - 2) if b >= 2 else []) + [0x49]
                code = body + {"jnz8": [0x75, d & 0xFF], "jnz32": [0x0F, 0x85] + le32(d),
                               "o16jnz8": [0x66, 0x75, d & 0xFF]}[form]
                esi = 5 if b >= 2 else 0
            assert len(code) == n
            c, r = g.begin("B1 loop of 5, %s, d %d" % (B_NAME[form], d))
            g.w("    mov ecx, 5")
            g.w("    xor esi, esi")
            g.w("    jmp near c%d_r" % c)
            g.region(c)
            g.db(code)
            g.end(c, [("eax", r["eax"]), ("ecx", 0), ("esi", esi)])


def part_b2(g):
    """top: inc esi / cmp ecx,ecx / jmp short (or jz) mid / mov eax,BAD / mid: dec ecx / jnz top"""
    for prev in (False, True):
        for jop, jn in ((0xEB, "JMP SHORT"), (0x74, "JZ")):
            c, r = g.begin("B2 top: inc esi / %s mid / mov eax,BAD / mid: dec ecx / jnz top, top in %s"
                           % (jn, "the line before mid's" if prev else "mid's line"))
            pre = [0xCC] * 10 if prev else []
            g.w("    mov ecx, 5")
            g.w("    xor esi, esi")
            g.w("    jmp near c%d_r + %d" % (c, len(pre)))
            g.region(c)
            g.db(pre + [0x46, 0x39, 0xC9, jop, 0x05, 0xB8] + le32(BAD + c) + [0x49, 0x75, 0xF3])
            g.end(c, [("eax", r["eax"]), ("ecx", 0), ("esi", 5)])


def part_b3(g):
    """the deterministic catch of +p2i_qcap_breakwin: ffar = Y (line start, region + 32), back = Y - 21"""
    for rel32 in (False, True):
        c, r = g.begin("B3 ffar (line Y): dec ecx / %s back (Y-21): add esi,1 / jmp near ffar"
                       % ("JNZ rel32 (d -28)" if rel32 else "JNZ rel8 (d -24)"))
        b = [0xCC] * 11 + [0x83, 0xC6, 0x01, 0xE9] + le32(32 - 19) + [0xCC] * 13 + [0x49]
        b += [0x0F, 0x85] + le32(11 - 39) if rel32 else [0x75, (11 - 35) & 0xFF]
        g.w("    mov ecx, 6")
        g.w("    xor esi, esi")
        g.w("    jmp near c%d_r + 32" % c)
        g.region(c)
        g.db(b)
        g.end(c, [("eax", r["eax"]), ("ecx", 0), ("esi", 5)])

# ---------------------------------------------------------------- part C: self-modifying code
C_K = [0, 1, 2, 3, 5, 8]
C_STORE = {"movb": [0x88, 0x13], "movw": [0x66, 0x89, 0x13], "movd": [0x89, 0x13], "addb": [0x00, 0x13],
           "push": [0x52], "stosb": [0xF3, 0xAA], "fst": [0xD9, 0x13], "alias": [0x88, 0x13],
           "d13x": [0x89, 0x13], "w15x": [0x66, 0x89, 0x13], "xorw15x": [0x66, 0x31, 0x13],
           "ctl14": [0x88, 0x13], "ctl12": [0x89, 0x13]}
C_NAME = {"movb": "MOV [ebx],dl", "movw": "MOV [ebx],dx", "movd": "MOV [ebx],edx", "addb": "ADD [ebx],dl",
          "push": "PUSH edx with ESP = T+5", "stosb": "REP STOSB of 4", "fst": "FST dword [ebx]",
          "alias": "MOV [ebx],dl through the alias page", "d13x": "MOV [ebx],edx at line offset 13 (crossing)",
          "w15x": "MOV [ebx],dx at line offset 15 (crossing)", "xorw15x": "XOR [ebx],dx at line offset 15 (crossing)",
          "ctl14": "control, MOV [ebx],dl to offset 14 of the line before T's",
          "ctl12": "control, MOV [ebx],edx to offset 12 of the line before T's"}
C_DIR = {"same": "forward in the same line", "next": "forward into the next line", "ctl": "forward into the next line"}
BYTE_T = ("movb", "addb", "alias", "ctl14", "ctl12")    # T: mov al, imm8
CROSS = ("d13x", "w15x", "xorw15x")                     # T: op al, imm8 at a line start; the store ends on op
XOPS = [0x04, 0x0C, 0x24, 0x2C, 0x34]


def lcg_vals(seed, bits, avoid):
    """3 distinct non-zero values of bits bits, none in avoid"""
    out, x = [], (seed * 0x9E3779B1 + 0x7F4A7C15) & 0xFFFFFFFF
    while len(out) < 3:
        x = (x * 1103515245 + 12345) & 0xFFFFFFFF
        v = (x ^ (x >> 15)) & ((1 << bits) - 1)
        if v and v not in avoid and v not in out:
            out.append(v)
    return out


def c_layout(direction, store, k):
    """the region's bytes before T (NOPs, the store, k NOPs, the branch, skipped bytes) and T's offset"""
    if direction == "same":                 # JMP SHORT +2 at a line start, T at its offset 4
        start, end, br, t = 0, 16, [0xEB, 0x02, 0xCC, 0xCC], 20
    elif direction == "next":               # line A: NOPs; JMP SHORT +0 at offset 14 of line B; T: line C
        start, end, br, t = 16, 30, [0xEB, 0x00], 32
    else:                                   # controls: JMP SHORT +4 at offset 10 of line B; T: line C
        start, end, br, t = 0, 26, [0xEB, 0x04, 0xCC, 0xCC, 0xCC, 0xCC], 32
    pre = end - start - len(store) - k
    assert pre >= (3 if direction == "next" else 0)
    b = [NOP] * (start + pre) + store + [NOP] * k + br
    assert len(b) == t
    return b, t


def evict(g):
    """two taken CALLs to two far lines: neither branch-target entry keeps T's line for the next pass"""
    g.w("    align 16, db 0x90")
    g.w("    call ev1")
    g.w("    call ev2")


def part_c_fwd(g, form, direction, k):
    """each pass: the pass's value in EDX (EAX for STOSB), then the region: the store, k NOPs, the branch to T;
    after T, AL / EAX against the pass's expected value; then the two eviction CALLs"""
    b, t = c_layout(direction, C_STORE[form], k)
    c = g.n
    tl = "0x10000 + c%d_r + %d" % (c, t)            # T's linear address
    ea = {"d13x": t - 3, "w15x": t - 1, "xorw15x": t - 1, "ctl14": t - 2, "ctl12": t - 4}.get(form, t + 1)
    regs = {}
    if form == "alias":
        regs["ebx"] = "0x%X + c%%(c)d_r + %d - ALIAS_EIP" % (ALIAS_LIN, ea)
    elif form not in ("push", "stosb"):
        regs["ebx"] = "0x10000 + c%%(c)d_r + %d" % ea
    orig8 = 0x40 + c % 64
    orig32 = 0x12340000 + c * 0x101
    if form in CROSS:
        tb, treg = [0xB0, IMM], "al"
        vals, exp, cur = [], [], 0xB0
        for i in range(3):
            op = XOPS[(c + i) % 5]
            if form == "d13x":
                vals.append(b[t - 3] | b[t - 2] << 8 | b[t - 1] << 16 | op << 24)
            elif form == "w15x":
                vals.append(b[t - 1] | op << 8)
            else:
                vals.append((cur ^ op) << 8)
            exp.append(OPS[op](AL0, IMM))
            cur = op
    elif form in BYTE_T:
        tb, treg = [0xB0, orig8], "al"
        if form in ("ctl14", "ctl12"):
            vals, exp = lcg_vals(c, 32, []), [orig8] * 3
        elif form == "addb":
            vals, exp, cur = [], [], orig8
            for v in lcg_vals(c, 8, []):
                cur = (cur + v) & 0xFF
                vals.append(0x22220000 | v)
                exp.append(cur)
        else:
            v8 = lcg_vals(c, 8, [orig8])
            vals, exp = [0x22220000 | v for v in v8], v8
    else:
        tb, treg = [0xB8] + le32(orig32), "eax"
        if form == "movw":
            v16 = lcg_vals(c, 16, [orig32 & 0xFFFF])
            vals, exp = [0x22220000 | v for v in v16], [(orig32 & 0xFFFF0000) | v for v in v16]
        elif form == "stosb":
            vals = exp = [v * 0x01010101 for v in lcg_vals(c, 8, [])]
        elif form == "fst":
            vals = exp = [0x40000000 | v for v in lcg_vals(c, 23, [])]   # normal floats: FLD / FST keep them
        else:
            vals = exp = lcg_vals(c, 32, [orig32])
    c2, r = g.begin("C %s, %s, k %d" % (C_NAME[form], C_DIR[direction], k), regs)
    assert c2 == c
    g.table("c%d_vt" % c, vals)
    g.table("c%d_et" % c, exp)
    vt = "[ebp*4 + 0x10000 + c%d_vt - 4]" % c
    if form == "stosb":
        g.w("    mov eax, " + vt)
        g.w("    mov edi, %s + 1" % tl)
        g.w("    mov ecx, 4")
    else:
        g.w("    mov edx, " + vt)
    if form == "push":
        g.w("    cli")
        g.w("    mov edi, esp")
        g.w("    mov esp, %s + 5" % tl)
    if form == "fst":
        g.w("    fld dword " + vt)
    if form in CROSS:
        g.w("    mov al, 0x%02X" % AL0)
    g.w("    jmp near c%d_r" % c)
    g.region(c)
    g.db(b + tb)
    if form == "push":
        g.w("    mov esp, edi")
        g.w("    sti")
    if form == "fst":
        g.w("    fstp st0")
        g.w("    cmp byte [HAVE_FPU], 0")
        g.w("    jne c%d_f" % c)
        g.w("    cmp eax, 0x%08X                    ; no FPU: FST stores nothing" % orig32)
        g.w("    je c%d_k" % c)
        g.w("    inc dword [ERRS]")
        g.w("    jmp c%d_k" % c)
        g.w("c%d_f:" % c)
    g.pchk(c, treg, "et")
    evict(g)
    checks = [] if form == "fst" else [(treg, exp[2])]
    if form == "push":
        checks += [("esp", 0x70000), ("edi", 0x70000)]
    g.end(c, checks)


def c_back_sim(form, orig, v0, step, eax, edx):
    """the backward loop's 3 passes: the checksums, EAX, EDX; None when a store would not change T"""
    w = 1 if form in ("movb", "addb") else 4
    imm, sums = le32(orig)[:w], []
    for p in range(3):
        if form == "movw":
            imm[0:2] = le16(v0)
        elif w == 1:
            imm[0] = v0
        else:
            imm = le32(v0)
        esi = 0
        for i in range(3):
            val = sum(x << (8 * j) for j, x in enumerate(imm))
            eax = ((eax & 0xFFFFFF00) | val) if w == 1 else val
            esi = rol32(esi, 5) ^ eax
            edx = (edx + step) & 0xFFFFFFFF
            old = list(imm)
            if form == "movb":
                imm[0] = edx & 0xFF
            elif form == "addb":
                imm[0] = (imm[0] + edx) & 0xFF
            elif form == "movw":
                imm[0:2] = le16(edx)
            else:
                imm = le32(edx)
            if imm == old:
                return None
        sums.append(esi)
    return sums, eax, edx


def part_c_back(g, form, k):
    """a loop of 3 turns back to T at a line start: T / rol esi,5 / xor esi,eax / add edx,STEP / the store into
    T / k NOPs / dec ecx / jnz T; each pass first stores V0 into T; ESI = a checksum of the values T loaded"""
    c = g.n
    w = 1 if form in ("movb", "addb") else 4
    orig = 0x40 + c % 64 if w == 1 else 0x12340000 + c * 0x101
    v0 = (orig ^ 0x5A) if w == 1 else (0x5A5A ^ c) & 0xFFFF if form == "movw" else 0x5A5A0000 ^ (c * 0x10001)
    edx0 = 0x22220000 + c
    for step in range(0x11 + 2 * (c % 0x30), 0x80):
        res = c_back_sim(form, orig, v0, step, 0xA5000000 + c, edx0)
        if res:
            break
    sums, eax, edx = res
    tb = [0xB0, orig] if w == 1 else [0xB8] + le32(orig)
    loop = tb + [0xC1, 0xC6, 0x05, 0x31, 0xC6, 0x83, 0xC2, step] + C_STORE[form] + [NOP] * k + [0x49]
    loop += [0x75, (-(len(loop) + 2)) & 0xFF]
    c2, r = g.begin("C %s, backward loop of 3 to T, k %d" % (C_NAME[form], k),
                    {"ebx": "0x10000 + c%(c)d_r + 1", "edx": edx0})
    assert c2 == c and r["eax"] == 0xA5000000 + c
    g.table("c%d_et" % c, sums)
    g.w("    mov %s [ebx], 0x%X" % ("word" if form == "movw" else "byte" if w == 1 else "dword", v0))
    g.w("    mov ecx, 3")
    g.w("    xor esi, esi")
    g.w("    jmp near c%d_r" % c)
    g.region(c)
    g.db(loop)
    g.pchk(c, "esi", "et")
    evict(g)
    g.end(c, [("eax", eax), ("ecx", 0), ("edx", edx), ("esi", sums[2])])


def part_c(g):
    for form in ("movb", "movw", "movd", "addb"):
        for direction in ("same", "next", "back"):
            for k in C_K:
                if direction == "back":
                    part_c_back(g, form, k)
                else:
                    part_c_fwd(g, form, direction, k)
    for form in ("push", "stosb", "fst"):
        for direction in ("same", "next"):
            for k in C_K:
                part_c_fwd(g, form, direction, k)
    for form in CROSS:
        for k in C_K:
            part_c_fwd(g, form, "next", k)
    for form in ("ctl14", "ctl12"):
        for k in C_K:
            part_c_fwd(g, form, "ctl", k)


def part_c_alias(g):
    """in the page that linear 80000h also maps (EIP ALIAS_EIP)"""
    for direction in ("same", "next"):
        for k in C_K:
            part_c_fwd(g, "alias", direction, k)

# ---------------------------------------------------------------- part D: kills
UNREL = 0x5E000
PTE_OF = "0x1000 + ((0x10000 + (c%d_pg - $$)) >> 12) * 4"        # the PTE address of the page at label c_pg


def part_d(g):
    kills = [("cr3", "MOV CR3 with its own value", [0x0F, 0x20, 0xD8, 0x0F, 0x22, 0xD8]),
             ("cr0", "MOV CR0 with its own value", [0x0F, 0x20, 0xC0, 0x0F, 0x22, 0xC0]),
             ("invlpg", "INVLPG of an unrelated page", [0x0F, 0x01, 0x3F])]
    for name, title, kb in kills:
        for m in (0, 3):
            c, r = g.begin("D %s, %d NOPs, JZ into the queue" % (title, m),
                           {"edi": UNREL} if name == "invlpg" else None)
            k = c % 120 + 1
            g.w("    jmp near c%d_r" % c)
            g.region(c)
            g.db(kb + [NOP] * m + [0x39, 0xC9, 0x74, 0x03, 0xCC, 0xCC, 0xCC, 0x83, 0xC3, k])
            checks = [("ebx", 3 * k)]
            if name == "cr3":
                checks.append(("eax", 0))                 # CR3 = 0 (the JSON)
            elif name == "invlpg":
                checks.append(("eax", r["eax"]))
            g.end(c, checks)
    part_d_remap(g)
    part_d_absent(g)


def part_d_remap(g):
    """page P (its own page), T = P+400h: mov al, 0A0h; each pass copies P to SPARE with T's imm8 0B0h"""
    c, r = g.begin("D remap: P's PTE to a copy of P (T: mov al,0A0h, 0B0h in the copy), INVLPG, JZ to T in the queue")
    g.w("    mov esi, 0x10000 + c%d_pg" % c)
    g.w("    mov edi, SPARE")
    g.w("    mov ecx, 1024")
    g.w("    rep movsd")
    g.w("    mov byte [SPARE + 0x401], 0xB0")
    g.w("    mov ebx, [0x10000 + c%d_pt]" % c)
    g.w("    mov eax, [ebx]")
    g.w("    mov [SAVED], eax")
    g.w("    mov ecx, eax")
    g.w("    and ecx, 0xFFF")
    g.w("    or ecx, SPARE")
    g.w("    mov edi, 0x10000 + c%d_pg" % c)
    g.w("    jmp near c%d_pg + 0x3E0" % c)
    g.w("c%d_b:" % c)
    g.w("    mov edx, [SAVED]")
    g.w("    mov [ebx], edx                        ; P's PTE back")
    g.w("    invlpg [edi]")
    g.w("    CHK al, 0xB0")
    g.end(c, [])
    g.w("    jmp near c%d_n" % c)
    g.w("    align 4096, db 0xCC")
    g.w("c%d_pg:" % c)
    g.w("    times 0x3E0 db 0xCC")
    g.db([NOP] * 16)
    g.db([NOP] * 4 + [0x89, 0x0B, 0x0F, 0x01, 0x3F, 0x39, 0xC0, 0x74, 0x03, 0xCC, 0xCC, 0xCC], "PTE, INVLPG, JZ T")
    g.w("    mov al, 0xA0                          ; T = P + 400h (0B0h in the copy)")
    g.w("    jmp near c%d_b" % c)
    g.w("    align 4096, db 0xCC")
    g.w("c%d_n:" % c)
    g.tables.append(("c%d_pt: dd " + PTE_OF) % (c, c))


def part_d_absent(g):
    """the region at the end of page P2-1, T = P2+0; the #PF handler restores the PTE"""
    c, r = g.begin("D absent page: P2's PTE cleared, INVLPG, JZ to T at P2+0 in the queue: #PF, CR2 = T")
    g.w("    mov ebx, [0x10000 + c%d_pt]" % c)
    g.w("    mov eax, [ebx]")
    g.w("    mov [PF_VAL], eax")
    g.w("    mov [PF_PTE], ebx")
    g.w("    xor ecx, ecx")
    g.w("    mov edi, 0x10000 + c%d_pg" % c)
    g.w("    jmp near c%d_pg - 0x20" % c)
    g.w("c%d_b:" % c)
    g.w("    CHK al, 0x77")
    g.w("    mov edx, [PF_PTE]                     ; no #PF: restore the PTE here, an error")
    g.w("    test edx, edx")
    g.w("    jz c%d_q" % c)
    g.w("    mov esi, [PF_VAL]")
    g.w("    mov [edx], esi")
    g.w("    mov dword [PF_PTE], 0")
    g.w("    invlpg [edi]")
    g.w("    inc dword [ERRS]")
    g.w("c%d_q:" % c)
    g.end(c, [("dword [FAULTS]", 3), ("dword [CR2_LOG]", "0x10000 + c%d_pg" % c), ("dword [PF_EIP]", "c%d_pg" % c)])
    g.w("    jmp near c%d_n" % c)
    g.w("    align 4096, db 0xCC")
    g.w("    times 0x1000 - 0x20 db 0xCC")
    g.db([NOP] * 16)
    g.db([NOP] * 4 + [0x89, 0x0B, 0x0F, 0x01, 0x3F, 0x39, 0xC0, 0x74, 0x03, 0xCC, 0xCC, 0xCC],
         "PTE cleared, INVLPG, JZ T")
    g.w("c%d_pg:" % c)
    g.w("    mov al, 0x77                          ; T = P2 + 0")
    g.w("    jmp near c%d_b" % c)
    g.w("    align 4096, db 0xCC")
    g.w("c%d_n:" % c)
    g.tables.append(("c%d_pt: dd " + PTE_OF) % (c, c))


# ---------------------------------------------------------------- part F: TF, the CS limit
def part_f(g):
    for nxt in (False, True):
        c, r = g.begin("F TF over a taken JZ into the queue, the target in %s line" % ("the next" if nxt else "its"))
        g.w("    mov dword [DBN], 0")
        g.w("    mov dword [DBSTOP], c%d_s" % c)
        g.w("    cmp ecx, ecx")
        g.w("    pushfd")
        g.w("    or dword [esp], 0x100")
        g.w("    popfd")
        g.w("    jmp near c%d_r" % c)
        g.region(c)
        g.db([NOP] * (10 if nxt else 1) + [0x39, 0xC9])
        g.w("c%d_j:" % c)
        g.db([0x74, 0x03, 0x40, 0x40, 0x40])
        g.w("c%d_t:" % c)
        g.db([0x83, 0xC3, 0x05])
        g.w("c%d_s:" % c)
        g.w("    nop                                   ; the #DB handler clears TF here")
        g.w("    mov eax, c%d_j" % c)
        g.w("    mov edx, c%d_t" % c)
        g.w("    call dbcheck")
        g.end(c, [("ebx", 15)], post=["    call logsum", "    mov dword [DBSTOP], 0"])
    for j, (jop, jn) in enumerate(((0x74, "JZ"), (0xEB, "JMP SHORT"))):
        c, r = g.begin("F CS limit: %s to a target in the queue past the limit of CS 18h: #GP(0)" % jn)
        g.w("    mov eax, [0x10000 + c%d_gd]" % c)
        g.w("    mov [0x10000 + gdt + 0x18], eax")
        g.w("    mov eax, [0x10000 + c%d_gd + 4]" % c)
        g.w("    mov [0x10000 + gdt + 0x1C], eax")
        g.w("    mov dword [RESUME], c%d_g" % c)
        g.w("    cmp ecx, ecx")
        g.w("    jmp 0x18:c%d_r" % c)
        g.region(c)
        g.db([NOP, NOP, jop, 0x03, 0x40, 0x40, 0x40, 0x83, 0xC3, 0x05], "the limit ends at offset 5")
        g.w("c%d_g:" % c)
        g.w("    CHK dword [GP_CS], 0x18")
        g.w("    CHK dword [GP_ERR], 0")
        g.end(c, [("ebx", 0), ("dword [GPN]", 3 * (j + 1))],
              post=["    mov edx, [GP_EIP]                     ; recorded, not checked",
                    "    mov ecx, [GP_CS]", "    mov esi, [GP_ERR]"])
        g.tables.append("c%d_gd: dd ((c%d_r + 5 - $$) & 0xFFFF), 0x00409A01 | ((((c%d_r + 5 - $$) >> 16) & 0xF) << 16)"
                        % (c, c, c))


def routines(g):
    w = g.w
    w("; dbcheck: EAX = a branch's EIP, EDX = its target's: the #DB log must hold them in a row")
    w("dbcheck:")
    w("    push ecx")
    w("    push esi")
    w("    mov ecx, [DBN]")
    w("    dec ecx")
    w("    jle .bad")
    w("    mov esi, DBLOG")
    w(".l:")
    w("    cmp [esi], eax")
    w("    jne .n")
    w("    cmp [esi + 4], edx")
    w("    je .ok")
    w(".n:")
    w("    add esi, 4")
    w("    dec ecx")
    w("    jnz .l")
    w(".bad:")
    w("    inc dword [ERRS]")
    w(".ok:")
    w("    pop esi")
    w("    pop ecx")
    w("    ret")
    w("; logsum: ESI = a checksum of the #DB log, EDI = its length")
    w("logsum:")
    w("    xor esi, esi")
    w("    xor edi, edi")
    w(".l:")
    w("    cmp edi, [DBN]")
    w("    jae .e")
    w("    rol esi, 5")
    w("    xor esi, [DBLOG + edi*4]")
    w("    inc edi")
    w("    jmp .l")
    w(".e:")
    w("    ret")


def gen_main():
    g = Gen("p2i_qcap")
    common_head(g)
    g.w("ALIAS_EIP   equ 0x%X                ; the code page that linear 80000h also maps" % ALIAS_EIP)
    g.w("")
    tables_handlers(g)
    g.w("    times 0x400 - ($ - $$) db 0xCC")
    start_code(g, "cases")
    g.w("cases:")
    part_a(g, ["o16jz16", "o16jmp8"])         # the 66h forms first: their targets must stay below 64K
    part_b1(g, ["o16jnz8"])
    g.w("low_end:")
    g.assert_le("low_end", "0xFF00")
    part_a(g, ["jz8", "jnz8", "jz32", "jmp8", "jmp32", "call32"])
    part_a_extra(g)
    part_b1(g, ["jnz8", "jnz32", "jmp8"])
    part_b2(g)
    part_b3(g)
    part_c(g)
    g.w("    jmp near alias_blk")
    g.w("    times ALIAS_EIP - ($ - $$) db 0xCC")
    g.w("alias_blk:")
    part_c_alias(g)
    g.w("alias_end:")
    g.assert_le("alias_end", "ALIAS_EIP + 0x1000")
    part_d(g)
    part_f(g)
    g.w("    jmp near finish")
    routines(g)
    finish(g)
    g.w("code_end:")
    g.assert_le("code_end", "0x%X" % CODE_END)
    return g


# ---------------------------------------------------------------- part E: 16-bit IP wrap (p2i_qcap_wrap)
E_S1 = [(0x0C, 0xFFFF, 0x48), (0x05, 0xFFF8, 0x48), (0x0D, 0x0000, 0x5A), (0x14, 0x0007, 0x5A),
        (0x2D, 0x0020, 0x5A), (-0x13, 0xFFE0, 0x5C)]               # 66 EB/74 d at FFF0h: d, new IP, AL
E_S2 = [(0x11, 0xFFFF, 0x48), (0x05, 0xFFF3, 0x48), (0x12, 0x0000, 0x5A), (0x22, 0x0010, 0x5A),
        (-0x0E, 0xFFE0, 0x5C)]                                      # 66 0F 84 d16 at FFE9h


def hexd(d):
    return ("+" if d >= 0 else "-") + "%02Xh" % abs(d)


def e_case(g, title, patch, entry, al):
    """patch the site once, then 3 passes: EAX = 0, ZF = 1, jump to the site; the pad sets AL and comes back"""
    c, r = g.begin(title, {"eax": 0}, pre=patch)
    g.w("    mov dword [CONT], c%d_c" % c)
    g.w("    xor eax, eax")
    g.w("    cmp ecx, ecx")
    g.w("    jmp near %s" % entry)
    g.w("c%d_c:" % c)
    g.w("    CHK al, 0x%02X" % al)
    g.end(c, [("eax", al)])


def gen_wrap():
    g = Gen("p2i_qcap_wrap")
    common_head(g)
    w = g.w
    w("; G0, the good pad at EIP 0: a NOP sled to mov al, 5Ah")
    w("    times 0x38 db 0x90")
    w("    mov al, 0x5A")
    w("    jmp near e_ret")
    w("    times 0x100 - ($ - $$) db 0xCC")
    w("; G1 at EIP 100h: a NOP sled to mov al, 5Bh")
    w("    times 0x38 db 0x90")
    w("    mov al, 0x5B")
    w("    jmp near e_ret")
    w("    times 0x140 - ($ - $$) db 0xCC")
    base_handlers(g)
    w("    times 0x200 - ($ - $$) db 0xCC")
    tables_handlers(g, full=False)
    w("    times 0x400 - ($ - $$) db 0xCC")
    start_code(g, "wcases")
    w("    times 0xFFE0 - ($ - $$) db 0xCC")
    w("; the branch sites, patched before each case")
    w("    mov al, 0x5C                          ; FFE0h: the backward target")
    w("    jmp near e_ret")
    w("    cmp ecx, ecx                          ; FFE7h")
    w("s2:")
    w("    db 0x66, 0x0F, 0x84, 0x00, 0x00       ; FFE9h: S2, 66h JZ rel16")
    w("    mov al, 0xEE                          ; FFEEh: not taken")
    w("s1:")
    w("    db 0x66, 0xEB, 0x00                   ; FFF0h: S1, 66h JMP / JZ rel8")
    w("    times 0xFFFF - ($ - $$) db 0x90       ; FFF3h-FFFEh")
    w("    db 0xB0                               ; FFFFh: mov al, 48h (its imm8 is the byte at 10000h)")
    w("    db 0x48                               ; 10000h: DEC EAX for a target that missed the wrap")
    w("    jmp near e_ret                        ; 10001h")
    w("    times 0x10038 - ($ - $$) db 0x90      ; a bad pad: 10000h + the wrapped targets")
    w("    mov al, 0xEE")
    w("    jmp near e_ret")
    w("    times 0x10100 - ($ - $$) db 0xCC")
    w("s3:")
    w("    db 0x66, 0xEB, 0x02                   ; 10100h: S3, new IP 0105h (G1)")
    w("    mov al, 0xEE                          ; 10103h: not taken")
    w("    times 0x10110 - ($ - $$) db 0x90      ; 10105h: a bad pad")
    w("    mov al, 0xEE")
    w("    jmp near e_ret")
    w("e_ret:")
    w("    jmp dword [CONT]")
    w("wcases:")
    for op, on in ((0xEB, "JMP"), (0x74, "JZ")):
        for d, tgt, al in E_S1:
            assert (0xFFF3 + d) & 0xFFFF == tgt
            e_case(g, "E 66h %s rel8 at FFF0h, d %s: IP %04Xh%s" % (on, hexd(d), tgt, ", wrapped" if 0xFFF3 + d > 0xFFFF else ""),
                   ["    mov byte [0x10000 + s1 + 1], 0x%02X" % op, "    mov byte [0x10000 + s1 + 2], 0x%02X" % (d & 0xFF)],
                   "s1", al)
    for d, tgt, al in E_S2:
        assert (0xFFEE + d) & 0xFFFF == tgt
        e_case(g, "E 66h JZ rel16 at FFE9h, d %s: IP %04Xh%s" % (hexd(d), tgt, ", wrapped" if 0xFFEE + d > 0xFFFF else ""),
               ["    mov word [0x10000 + s2 + 3], 0x%04X" % (d & 0xFFFF)], "s2 - 2", al)
    for op, on in ((0xEB, "JMP"), (0x74, "JZ")):
        e_case(g, "E 66h %s rel8 +2 at EIP 10100h: IP 0105h (EIP above 64K)" % on,
               ["    mov byte [0x10000 + s3 + 1], 0x%02X" % op], "s3", 0x5B)
    w("    jmp near finish")
    finish(g)
    return g


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: gen_p2i_qcap.py OUT_DIR")
    out = sys.argv[1]
    for g, js in ((gen_main(), JSON_MAIN.replace("@ALIAS_PHYS@", "0x%08X" % (CS_BASE + ALIAS_EIP))),
                  (gen_wrap(), JSON_WRAP)):
        open(os.path.join(out, g.name + ".asm"), "w", newline="\n").write("\n".join(g.a) + "\n")
        open(os.path.join(out, g.name + ".json"), "w", newline="\n").write(js)
        print("%s: %d runs, %d words" % (g.name, g.n, g.words))


if __name__ == "__main__":
    main()
