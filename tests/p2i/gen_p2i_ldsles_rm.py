#!/usr/bin/env python3
"""gen_p2i_ldsles_rm.py > p2i_ldsles_rm.asm

P2i Lab (r1 ldsles, TAG LDSLES): LDS and LES in real mode, in every form, for a word-for-word
comparison of two builds (tests/p2i/e4_diff.sh): base7 runs them on the 386 routines 0BB-0C1 /
0C2-0C8, the changed core on their copies without the LJMPP word (UADDR_LDS_RM / LES_RM).

Each case starts from known state (every GPR but ESP a sentinel, DS 3000h, ES 2000h, FS 2100h,
GS 2200h, SS 2800h with SP 0FF0h, FLAGS 08D5h), stores its far pointer at the effective
address through the segment the instruction reads, runs the instruction (or a short chain) and
sends 13 words to port E4:
   case | vector << 16 | (saved IP - instruction address) << 24   (vector FFh: no fault)
   EAX ECX EDX EBX ESP EBP ESI EDI
   DS | ES << 16,  FS | GS << 16,  word DS:0 | word ES:0 << 16 (the bases), FLAGS
A real 486 changes nothing in a faulting LDS / LES; the handlers (#UD 6, #SS 12, #GP 13) skip
the instruction. Pointer selectors come from a pool whose word 0 holds a signature.
Sections: A destinations (SP included) x operand size; B the 24 ModR/M forms of 16-bit
addressing (EA wraps); C 17 forms of 32-bit addressing (SIB, ESP / EBP bases, 4 GB wrap);
D segment overrides; E destinations used in the address; F alignments (dword, 32 / 64-byte
lines, 4 KB); G the segment end on DS and SS (#GP / #SS), 32-bit EAs above FFFFh, a16 wraps;
H mod = 11 and LOCK (#UD); I REP / REPNE; J chains (an LDS whose address uses the DS / SI just
loaded, three in a row); K stores just before the read; L null and unchanged selectors; M POP
ES / DS / SS (the decoder's merged select); N an INTR (port E8, instruction-count delay 1-10)
during a run of six LDS / LES: one word per run, taken | precise boundary << 1 | consistent
state << 2 (the state at the interrupted IP is the state after exactly the instructions before
it); O a timed loop of 2048 LDS / LES: its cycle count goes to port D0 (not compared; lower by
about 2048 on the changed core), then 01 to port E0.
"""

import sys

SLOT = 0x3000            # DS: pointer slots
ESEG, FSEG, GSEG = 0x2000, 0x2100, 0x2200
SSEG = 0x2800            # SS, SP = STKTOP
STKTOP = 0x0FF0
POOL = [0x5000 + 0x10 * j for j in range(64)]     # selectors, word 0 = 0xA000 + j
SEGVAL = {"ds": SLOT, "es": ESEG, "fs": FSEG, "gs": GSEG, "ss": SSEG, "cs": 0x1000}
R16 = ["ax", "cx", "dx", "bx", "sp", "bp", "si", "di"]
R32 = ["e" + r for r in R16]
CSAREA = 0x0100          # CS-relative pointer slots (CS: override cases): 0100h-02FFh

out = []
cases = []               # (number, description)


def emit(s=""):
    out.append(s)


def sentinel(n, r):
    return (0xC0000000 | (n << 12) | (R16.index(r) << 8) | 0x5A) & 0xFFFFFFFF


class Case:
    n = 0


def ptr_for(n, o32):
    sel = POOL[n % 64]
    if o32:
        off = ((n * 0x01234567) ^ 0x89ABCDEF) & 0xFFFFFFFF
    else:
        off = (0x1003 + n * 0x0137) & 0xFFFF
    return off, sel


def store_ptr(seg, ea, off, sel, o32):
    """Store the far pointer (and a junk word after it) at seg:ea, byte by byte near FFFFh."""
    size = 4 if o32 else 2
    data = list(off.to_bytes(size, "little")) + list(sel.to_bytes(2, "little")) + [0xEE, 0xEE]
    if o32:
        data[6:8] = [0xE7, 0xE7]
    if ea + len(data) <= 0x10000 and ea % 2 == 0:
        for i in range(0, len(data), 2):
            emit(f"    mov word [{seg}:0x{ea + i:04X}], 0x{data[i] | (data[i + 1] << 8):04X}")
    else:
        for i, b in enumerate(data):
            if ea + i <= 0xFFFF:
                emit(f"    mov byte [{seg}:0x{ea + i:04X}], 0x{b:02X}")


def prologue(n, desc):
    cases.append((n, desc))
    emit(f"; ---- case {n}: {desc}")
    emit(f"    mov word [cs:case_no], {n}")
    emit(f"    mov word [cs:ins_addr], c{n}_ins")
    emit(f"    mov word [cs:skip], c{n}_after - c{n}_ins")
    emit(f"    mov byte [cs:fault_vec], 0xFF")
    emit(f"    call reset_state")


def set_regs(n, regs, keep=()):
    """Sentinels in every GPR but ESP (set_sentinels: sentinel(case_no, r)), then the given
    values (ESP only if given)."""
    emit("    call set_sentinels")
    for r, v in regs.items():
        r32 = r if r.startswith("e") else "e" + r
        emit(f"    mov {r32}, 0x{v & 0xFFFFFFFF:08X}")
    emit("    push word 0x08D5")
    emit("    popf")


def body(n, lines):
    emit(f"c{n}_ins:")
    for l in lines:
        emit("    " + l)
    emit(f"c{n}_after:")
    emit("    call report")
    emit("    mov esp, STKTOP")


def case(desc, insn, seg, ea, o32, regs, prefix=None, store=True, ptr=None):
    n = Case.n
    Case.n += 1
    prologue(n, desc)
    off, sel = ptr if ptr else ptr_for(n, o32)
    if store and ea is not None and ea <= 0xFFFF:
        store_ptr(seg, ea, off, sel, o32)
    set_regs(n, regs)
    lines = []
    if prefix:
        lines.append("db " + ", ".join(f"0x{p:02X}" for p in prefix))
    lines += insn if isinstance(insn, list) else [insn]
    body(n, lines)
    return n


def dest_name(r, o32):
    return ("e" + r) if o32 else r


# ------------------------------------------------------------------------------------------
emit(r"""; P2i Lab (r1 ldsles): generated by gen_p2i_ldsles_rm.py; do not edit. See that file.
BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
TIME_PORT   equ 0xD0             ; cycle counts of the timed loop (not compared)
CYCLE_PORT  equ 0xFC             ; testbench cycle counter
SIG_PORT    equ 0xE8             ; 1: INTR after the instruction delay of port F0
DELAY_PORT  equ 0xF0
VEC_PORT    equ 0xF4
IRQ_VEC     equ 0x40
""" + f"""SLOTSEG     equ 0x{SLOT:04X}
ESEG        equ 0x{ESEG:04X}
FSEG        equ 0x{FSEG:04X}
GSEG        equ 0x{GSEG:04X}
SSEG        equ 0x{SSEG:04X}
STKTOP      equ 0x{STKTOP:04X}
""" + r"""
    jmp start

align 16
case_no     dw 0
ins_addr    dw 0
skip        dw 0
fault_vec   db 0
            db 0
fault_ip    dw 0
r_flags     dd 0
r_regs      times 8 dd 0         ; EAX ECX EDX EBX ESP EBP ESI EDI
n_taken     db 0
            db 0
n_ip        dw 0
n_regs      times 8 dd 0         ; the INTR handler's snapshot (same order)
n_ds        dw 0
n_es        dw 0
t_start     dd 0

times 0x100 - ($ - $$) db 0
cs_slots:   times 0x200 db 0     ; 0100h-02FFh: CS-relative pointer slots

ud_handler:
    mov byte [cs:fault_vec], 6
    jmp short skip_insn
ss_handler:
    mov byte [cs:fault_vec], 12
    jmp short skip_insn
gp_handler:
    mov byte [cs:fault_vec], 13
skip_insn:                       ; IP of the faulting instruction + skip; SS:SP is valid
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [cs:fault_ip], ax
    mov ax, [cs:skip]
    add [bp + 2], ax
    pop ax
    pop bp
    iret

irq_handler:                     ; INTR: snapshot of the registers and of the interrupted IP
    mov [cs:n_regs + 0], eax
    mov [cs:n_regs + 4], ecx
    mov [cs:n_regs + 8], edx
    mov [cs:n_regs + 12], ebx
    mov [cs:n_regs + 20], ebp
    mov [cs:n_regs + 24], esi
    mov [cs:n_regs + 28], edi
    mov [cs:n_ds], ds
    mov [cs:n_es], es
    push bp
    mov bp, sp
    mov ax, [bp + 2]
    mov [cs:n_ip], ax
    pop bp
    mov eax, [cs:n_regs + 0]
    mov byte [cs:n_taken], 1
    iret

set_sentinels:                   ; e<r> = C000005Ah | case << 12 | index(r) << 8 (not ESP)
    movzx eax, word [cs:case_no]
    shl eax, 12
    or eax, 0xC000005A
    mov ecx, eax
    or ecx, 0x100
    mov edx, eax
    or edx, 0x200
    mov ebx, eax
    or ebx, 0x300
    mov ebp, eax
    or ebp, 0x500
    mov esi, eax
    or esi, 0x600
    mov edi, eax
    or edi, 0x700
    ret

reset_state:                     ; segments
    mov ax, SLOTSEG
    mov ds, ax
    mov ax, ESEG
    mov es, ax
    mov ax, FSEG
    mov fs, ax
    mov ax, GSEG
    mov gs, ax
    ret

report:                          ; 13 words to port E4 (the caller then sets ESP = STKTOP)
    pushfd                       ; FLAGS first: nothing since the case changed them
    pop dword [cs:r_flags]
    mov [cs:r_regs + 0], eax
    mov [cs:r_regs + 4], ecx
    mov [cs:r_regs + 8], edx
    mov [cs:r_regs + 12], ebx
    mov eax, esp
    add eax, 2                   ; ESP before the CALL
    mov [cs:r_regs + 16], eax
    mov [cs:r_regs + 20], ebp
    mov [cs:r_regs + 24], esi
    mov [cs:r_regs + 28], edi
    mov dx, DATA_PORT
    movzx eax, byte [cs:fault_vec]
    shl eax, 16
    mov ax, [cs:case_no]
    cmp byte [cs:fault_vec], 0xFF
    je .nofault
    mov bx, [cs:fault_ip]
    sub bx, [cs:ins_addr]
    mov bh, 0
    movzx ebx, bl
    shl ebx, 24
    or eax, ebx
.nofault:
    out dx, eax
    mov si, r_regs
    mov cx, 8
.regs:
    mov eax, [cs:si]
    out dx, eax
    add si, 4
    loop .regs
    mov ax, es
    shl eax, 16
    mov ax, ds
    out dx, eax
    mov ax, gs
    shl eax, 16
    mov ax, fs
    out dx, eax
    mov ax, [es:0]
    shl eax, 16
    mov ax, [ds:0]
    out dx, eax
    mov eax, [cs:r_flags]
    out dx, eax
    ret
""")

# The CALL to report pushes on SS:SP: a case whose destination is SP (LDS SP) loads a valid
# stack offset (STKTOP - 0x10) and the report puts SP back afterwards.

emit(r"""
start:
    cli
    cld
    xor ax, ax
    mov es, ax
    mov word [es:6 * 4], ud_handler
    mov [es:6 * 4 + 2], cs
    mov word [es:12 * 4], ss_handler
    mov [es:12 * 4 + 2], cs
    mov word [es:13 * 4], gp_handler
    mov [es:13 * 4 + 2], cs
    mov word [es:IRQ_VEC * 4], irq_handler
    mov [es:IRQ_VEC * 4 + 2], cs
    mov ax, SSEG
    mov ss, ax
    mov sp, STKTOP
    ; signatures: the pool selectors' word 0, and word 0 of the fixed segments
    mov cx, 64
    mov bx, 0x5000
    mov dx, 0xA000
.pool:
    mov es, bx
    mov [es:0], dx
    add bx, 0x10
    inc dx
    loop .pool
    mov ax, SLOTSEG
    mov es, ax
    mov word [es:0], 0x3333
    mov ax, ESEG
    mov es, ax
    mov word [es:0], 0x2222
    mov ax, FSEG
    mov es, ax
    mov word [es:0], 0x2323
    mov ax, GSEG
    mov es, ax
    mov word [es:0], 0x2424
    mov ax, SSEG
    mov es, ax
    mov word [es:0], 0x2828
""")

# ---- A: every destination, both operand sizes, [disp16] on DS -------------------------
ea = 0x1100
for op in ("lds", "les"):
    for o32 in (0, 1):
        for r in R16:
            d = dest_name(r, o32)
            n = Case.n
            off, sel = ptr_for(n, o32)
            if r == "sp":
                off = (STKTOP - 0x10) if not o32 else (STKTOP - 0x10)
            case(f"A {op} {d}, [0x{ea:04X}]", f"{op} {d}, [0x{ea:04X}]", "ds", ea, o32, {},
                 ptr=(off, sel))
            ea += 0x10

# ---- B: the 24 ModR/M forms of 16-bit addressing -------------------------------------
RM16 = {0: ("bx", "si"), 1: ("bx", "di"), 2: ("bp", "si"), 3: ("bp", "di"),
        4: ("si", None), 5: ("di", None), 6: ("bp", None), 7: ("bx", None)}
k = 0
for op in ("lds", "les"):
    for o32 in (0, 1):
        for mod in (0, 1, 2):
            for rm in range(8):
                base, idx = RM16[rm]
                T = 0x2000 + 0x20 * k
                k += 1
                seg = "ss" if (base == "bp" and not (mod == 0 and rm == 6)) else "ds"
                regs = {}
                if mod == 0 and rm == 6:
                    addr = f"[0x{T:04X}]"
                else:
                    disp = 0
                    if mod == 1:
                        disp = 0x24 if (k % 2) else -0x30
                    elif mod == 2:
                        disp = 0x0345 if (k % 2) else -0x0180
                    if mod == 0 and rm == 6:
                        pass
                    if base == "bp" and mod == 0:
                        pass
                    # registers: idx carries a large value on odd k so that the sum wraps
                    iv = (0xF100 if (k % 3 == 0) else 0x0200) if idx else 0
                    bv = (T - disp - iv) & 0xFFFF
                    regs[base] = 0x77770000 | bv
                    if idx:
                        regs[idx] = 0x66660000 | iv
                    parts = base + (f"+{idx}" if idx else "")
                    if mod == 1:
                        parts += f"{disp:+d}"
                    elif mod == 2:
                        parts += f"{disp:+d}" if abs(disp) > 127 else f"+word {disp}"
                    addr = f"[{parts}]"
                used = {base, idx} if not (mod == 0 and rm == 6) else set()
                dest = [r for r in ("si", "di", "ax", "cx", "dx", "bx") if r not in used][k % 3]
                d = dest_name(dest, o32)
                if mod == 0 and rm == 6:
                    desc_form = f"mod0 rm6 {addr}"
                else:
                    desc_form = f"mod{mod} rm{rm} {addr}"
                case(f"B {op} {d}, {desc_form}", f"{op} {d}, {addr}", seg, T, o32, regs)

# ---- C: 32-bit addressing (67h) -------------------------------------------------------
# (form, segment, registers as a function of the target T)
def c_forms(T):
    return [
        ("[eax]", "ds", {"eax": T}),
        ("[ecx]", "ds", {"ecx": T}),
        ("[edx]", "ds", {"edx": T}),
        ("[ebx]", "ds", {"ebx": T}),
        ("[esi]", "ds", {"esi": T}),
        ("[edi]", "ds", {"edi": T}),
        (f"[dword 0x{T:08X}]", "ds", {}),
        ("[ebp+0x10]", "ss", {"ebp": T - 0x10}),
        ("[eax+ecx*2]", "ds", {"eax": T - 0x200, "ecx": 0x100}),
        ("[ebx+esi*4+0x08]", "ds", {"ebx": T - 0x408, "esi": 0x100}),
        ("[ebp+edi*8+0x00001234]", "ss", {"ebp": T - 0x1234, "edi": 0x20000000}),
        ("[edx*4+0x00000300]", "ds", {"edx": (T - 0x300) // 4}),
        ("[esi+0x00012345]", "ds", {"esi": (T - 0x12345) & 0xFFFFFFFF}),
        ("[ecx+ebp*1]", "ds", {"ecx": T - 0x80, "ebp": 0x80}),
        ("[eax+eax*1+0x10]", "ds", {"eax": (T - 0x10) // 2}),
    ]


k = 0
for op in ("lds", "les"):
    for o32 in (0, 1):
        for i in range(15):
            T = 0x4000 + 0x40 * k + (0 if i not in (11, 14) else 0)
            T &= ~0x7 if i in (11, 14) else 0xFFFF
            k += 1
            form, seg, regs = c_forms(T)[i]
            used = {r[1:] for r in regs}
            dest = [r for r in ("si", "di", "ax", "cx", "dx", "bx") if r not in used][k % 2]
            d = dest_name(dest, o32)
            regs = {r: v & 0xFFFFFFFF for r, v in regs.items()}
            case(f"C {op} {d}, {form}", f"{op} {d}, {form}", seg, T, o32, regs)
        # ESP-based forms: the slot sits above the stack top (SS:0FF0h-0FFFh are unused)
        for form, T in (("[esp]", STKTOP), ("[esp+0x08]", STKTOP + 0x08)):
            k += 1
            dest = ("si", "di")[k % 2]
            d = dest_name(dest, o32)
            case(f"C {op} {d}, {form}", f"{op} {d}, {form}", "ss", T, o32, {"esp": STKTOP})

# ---- D: segment overrides ---------------------------------------------------------------
k = 0
for op in ("lds", "les"):
    for s in ("es", "cs", "ss", "ds", "fs", "gs"):
        for form in ("bx+si", "bp+di"):
            if s == "cs":
                T = CSAREA + 0x10 * k
            else:
                T = 0x6000 + 0x20 * k
            k += 1
            b, x = form.split("+")
            regs = {b: T - 0x40, x: 0x40}
            dest = ("ax", "dx")[k % 2]
            case(f"D {op} {dest}, [{s}:{form}]", f"{op} {dest}, [{s}:{form}]", s, T, 0, regs)

# ---- E: the destination is in the address ---------------------------------------------
E_CASES = [
    ("lds bx, [bx]", "ds", 0x7000, {"bx": 0x7000}, 0),
    ("lds si, [si]", "ds", 0x7020, {"si": 0x7020}, 0),
    ("lds di, [bx+di]", "ds", 0x7040, {"bx": 0x7000, "di": 0x0040}, 0),
    ("lds bp, [bp+si]", "ss", 0x7060, {"bp": 0x7000, "si": 0x0060}, 0),
    ("les bx, [bx+si+4]", "ds", 0x7084, {"bx": 0x7000, "si": 0x0080}, 0),
    ("les si, [bp+si]", "ss", 0x70A0, {"bp": 0x7000, "si": 0x00A0}, 0),
    ("lds esi, [esi]", "ds", 0x70C0, {"esi": 0x70C0}, 1),
    ("les ebx, [ebx+ebx*2]", "ds", 3 * 0x25B0, {"ebx": 0x25B0}, 1),
    ("lds ax, [eax]", "ds", 0x7100, {"eax": 0x7100}, 0),
    ("les di, [edi+4]", "ds", 0x7124, {"edi": 0x7120}, 0),
    ("lds bx, [bx+di-2]", "ds", 0x713E, {"bx": 0x7100, "di": 0x0040}, 0),
    ("les bp, [bp]", "ss", 0x7160, {"bp": 0x7160}, 0),
]
for insn, seg, T, regs, o32 in E_CASES:
    case(f"E {insn}", insn, seg, T, o32, regs)
# SP as the destination with an SP-relative address
case("E lds sp, [esp+0x04]", "lds sp, [esp+0x04]", "ss", STKTOP + 4, 0, {"esp": STKTOP},
     ptr=(STKTOP - 0x10, POOL[5]))
case("E les esp, [esp]", "les esp, [esp]", "ss", STKTOP, 1, {"esp": STKTOP},
     ptr=(STKTOP - 0x20, POOL[6]))

# ---- F: alignments ------------------------------------------------------------------------
k = 0
for op in ("lds", "les"):
    for o32 in (0, 1):
        for low in (0x00, 0x01, 0x02, 0x03, 0x1D, 0x1E, 0x1F, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F):
            T = 0x8000 + 0x40 * k + low
            k += 1
            d = dest_name(("si", "di", "cx")[k % 3], o32)
            case(f"F {op} {d}, [bx] at {T:04X}", f"{op} {d}, [bx]", "ds", T, o32, {"bx": T})
        for T in (0x8FFE, 0x8FFD, 0x8FFC, 0x8FFA, 0x8FF9):    # across the 4 KB boundary
            k += 1
            d = dest_name(("si", "di", "cx")[k % 3], o32)
            case(f"F {op} {d}, [bx] at {T:04X}", f"{op} {d}, [bx]", "ds", T, o32, {"bx": T})

# ---- G: the segment end, 32-bit EAs, a16 wraps ---------------------------------------
for op in ("lds", "les"):
    for o32 in (0, 1):
        for T in range(0xFFF6, 0x10000):
            d = dest_name("si", o32)
            case(f"G {op} {d}, [bx] at {T:04X} (DS)", f"{op} {d}, [bx]", "ds", T, o32,
                 {"bx": T})
            d = dest_name("di", o32)
            case(f"G {op} {d}, [bp+0] at {T:04X} (SS)", f"{op} {d}, [bp+0]", "ss", T, o32,
                 {"bp": T})
        for v in (0x0000FFFA, 0x0000FFFC, 0x0000FFFE, 0x0000FFFF, 0x00010000, 0x7FFFFFFF,
                  0xFFFFFFFE):
            d = dest_name("ax", o32)
            case(f"G {op} {d}, [esi] esi={v:08X}", f"{op} {d}, [esi]", "ds", v, o32,
                 {"esi": v})
        for bx, si in ((0xFFF0, 0x000E), (0xFFF0, 0x000C), (0xFF00, 0x0110)):
            T = (bx + si) & 0xFFFF
            d = dest_name("cx", o32)
            case(f"G {op} {d}, [bx+si] = {bx:04X}+{si:04X} (wraps to {T:04X})",
                 f"{op} {d}, [bx+si]", "ds", T, o32, {"bx": bx, "si": si})

# ---- H: mod = 11 and LOCK (#UD) ----------------------------------------------------------
H_CASES = [
    ("C5 C3 (lds ax, bx)", ["db 0xC5, 0xC3"]),
    ("C5 FE (lds di, si)", ["db 0xC5, 0xFE"]),
    ("66 C5 D9 (lds ebx, ecx)", ["db 0x66, 0xC5, 0xD9"]),
    ("C4 C8 (les cx, ax)", ["db 0xC4, 0xC8"]),
    ("66 C4 F7 (les esi, edi)", ["db 0x66, 0xC4, 0xF7"]),
    ("67 C4 C0 (les ax, ax, a32)", ["db 0x67, 0xC4, 0xC0"]),
]
for desc, insn in H_CASES:
    case(f"H {desc}", insn, "ds", None, 0, {})
case("H lock lds si, [bx]", "lds si, [bx]", "ds", 0x9100, 0, {"bx": 0x9100}, prefix=[0xF0])
case("H lock les edi, [bx]", "les edi, [bx]", "ds", 0x9120, 1, {"bx": 0x9120}, prefix=[0xF0])
case("H lock rep lds si, [bx]", "lds si, [bx]", "ds", 0x9140, 0, {"bx": 0x9140},
     prefix=[0xF3, 0xF0])

# ---- I: REP / REPNE (ignored) --------------------------------------------------------------
case("I rep lds si, [bx]", "lds si, [bx]", "ds", 0x9200, 0, {"bx": 0x9200}, prefix=[0xF3])
case("I repne les di, [bx]", "les di, [bx]", "ds", 0x9220, 0, {"bx": 0x9220}, prefix=[0xF2])
case("I rep o32 a32 lds esi, [esi]", "lds esi, [esi]", "ds", 0x9240, 1, {"esi": 0x9240},
     prefix=[0xF3])
case("I repne es: les bx, [si]", "les bx, [es:si]", "es", 0x9260, 0, {"si": 0x9260},
     prefix=[0xF2])

# ---- J: chains -----------------------------------------------------------------------------
# J1: LDS SI, [FS:x]; LES DI, [SI]: the second reads DS:SI just loaded (the pointer is stored
# at the selector's segment, at the loaded offset).
def chain(desc, ptrs, derived, lines):
    """ptrs: (segment, EA, o32) pointers stored first (the first is the chain's head);
    derived: displacement of a 16-bit pointer stored at head selector : head offset + disp
    (the place the second instruction reads through the segment and offset just loaded)."""
    n = Case.n
    Case.n += 1
    prologue(n, desc)
    head = None
    for i, (seg, ea, o32) in enumerate(ptrs):
        p = ptr_for(n + 100 * i, o32)
        store_ptr(seg, ea, p[0], p[1], o32)
        if head is None:
            head = p
    if derived is not None:
        off1, sel1 = head
        off2, sel2 = ptr_for(n + 1000, 0)
        emit(f"    mov ax, 0x{sel1:04X}")
        emit("    mov gs, ax")
        store_ptr("gs", (off1 + derived) & 0xFFFF, off2, sel2, 0)
        emit(f"    mov ax, GSEG")
        emit("    mov gs, ax")
    set_regs(n, {})
    body(n, lines)


chain("J lds si, [fs:x] ; les di, [si]", [("fs", 0x9300, 0)], 0,
      ["lds si, [fs:0x9300]", "les di, [si]"])
chain("J les bx, [fs:x] ; lds si, [es:bx+2] (es just loaded)", [("fs", 0x9320, 0)], 2,
      ["les bx, [fs:0x9320]", "lds si, [es:bx+2]"])
chain("J lds si, [fs:x] ; lds di, [si+6] (ds and si just loaded)", [("fs", 0x9340, 0)], 6,
      ["lds si, [fs:0x9340]", "lds di, [si+6]"])
chain("J lds si, [fs:x] ; mov eax, [si] (the new DS:SI)", [("fs", 0x9360, 0)], 0,
      ["lds si, [fs:0x9360]", "mov eax, [si]"])
chain("J les di, [fs:x] ; stosw ; mov bx, [es:di-2]", [("fs", 0x9380, 0)], None,
      ["les di, [fs:0x9380]", "mov ax, 0x6B6B", "stosw", "mov bx, [es:di-2]"])
chain("J three in a row: lds esi ; les edi ; lds bx",
      [("fs", 0x93A0, 1), ("fs", 0x93B0, 1), ("fs", 0x93C0, 0)], None,
      ["lds esi, [fs:0x93A0]", "les edi, [fs:0x93B0]", "lds bx, [fs:0x93C0]"])
chain("J lds si, [fs:x] ; lds si, [fs:y] (same destination)",
      [("fs", 0x93E0, 0), ("fs", 0x93F0, 0)], None,
      ["lds si, [fs:0x93E0]", "lds si, [fs:0x93F0]"])
chain("J les di, [fs:x] ; lds si, [es:di] (pointer through the new ES:DI)",
      [("fs", 0x9400, 0)], 0, ["les di, [fs:0x9400]", "lds si, [es:di]"])

# ---- K: the pointer stored right before the read --------------------------------------------
k = 0
for op in ("lds", "les"):
    for o32 in (0, 1):
        for how in ("dword", "selector word"):
            n = Case.n
            Case.n += 1
            T = 0x9500 + 0x20 * k
            k += 1
            prologue(n, f"K {op} o32={o32} after a {how} store")
            off, sel = ptr_for(n, o32)
            store_ptr("ds", T, 0x1111, 0x2222 if not o32 else 0x3333, o32)
            set_regs(n, {"bx": T})
            d = dest_name("si", o32)
            lines = []
            if o32:
                if how == "dword":
                    lines += [f"mov dword [bx], 0x{off:08X}", f"mov word [bx+4], 0x{sel:04X}"]
                else:
                    lines += [f"mov word [bx+4], 0x{sel:04X}"]
            else:
                if how == "dword":
                    lines += [f"mov dword [bx], 0x{off | (sel << 16):08X}"]
                else:
                    lines += [f"mov word [bx+2], 0x{sel:04X}"]
            lines.append(f"{op} {d}, [bx]")
            body(n, lines)

# ---- L: null and unchanged selectors --------------------------------------------------------
case("L lds si, [bx] selector 0", "lds si, [bx]", "ds", 0x9700, 0, {"bx": 0x9700},
     ptr=(0x1234, 0x0000))
case("L les di, [bx] selector 0", "les di, [bx]", "ds", 0x9720, 0, {"bx": 0x9720},
     ptr=(0x4321, 0x0000))
case("L lds si, [bx] the same DS", "lds si, [bx]", "ds", 0x9740, 0, {"bx": 0x9740},
     ptr=(0x5678, SLOT))
case("L les edi, [bx] the same ES", "les edi, [bx]", "ds", 0x9760, 1, {"bx": 0x9760},
     ptr=(0x9ABCDEF0, ESEG))

# ---- M: POP ES / DS / SS (the decoder's merged real-mode select) --------------------------
for desc, with_ptr, lines in (
        ("M push pool ; pop es", False, [f"push word 0x{POOL[40]:04X}", "pop es"]),
        ("M push pool ; pop ds", False, [f"push word 0x{POOL[41]:04X}", "pop ds"]),
        ("M push ss ; pop ss ; pop of a pool value into ds", False,
         ["push ss", "pop ss", f"push word 0x{POOL[42]:04X}", "pop ds"]),
        ("M pop ds ; lds si, [bx] ; pop es", True, [f"push word 0x{POOL[43]:04X}",
                                                    f"push word 0x{POOL[44]:04X}", "pop ds",
                                                    "lds si, [bx]", "pop es"])):
    n = Case.n
    Case.n += 1
    prologue(n, desc)
    if with_ptr:
        # the pointer at POOL[44]:9780h
        emit(f"    mov ax, 0x{POOL[44]:04X}")
        emit("    mov gs, ax")
        off, sel = ptr_for(n, 0)
        store_ptr("gs", 0x9780, off, sel, 0)
        emit("    mov ax, GSEG")
        emit("    mov gs, ax")
        set_regs(n, {"bx": 0x9780})
    else:
        set_regs(n, {})
    body(n, lines)

# ---- N: an INTR at the boundaries of six LDS / LES ------------------------------------------
NPTR = [(0x1357 + 0x111 * j, POOL[50 + j]) for j in range(6)]
NINS = [("lds", "si"), ("les", "di"), ("lds", "bx"), ("les", "cx"), ("lds", "dx"),
        ("les", "ax")]
emit("; ---- section N: INTR during a run of LDS / LES (instruction-count delay)")
for j, (off, sel) in enumerate(NPTR):
    emit(f"    mov word [cs:cs_slots + 0x1C0 + {4 * j}], 0x{off:04X}")
    emit(f"    mov word [cs:cs_slots + 0x1C2 + {4 * j}], 0x{sel:04X}")
for delay in range(1, 11):
    n = Case.n
    Case.n += 1
    cases.append((n, f"N INTR after {delay} instruction(s)"))
    emit(f"; ---- case {n}: N, INTR delay {delay}")
    emit("    call reset_state")
    for r in ("ax", "bx", "cx", "dx", "si", "di"):
        emit(f"    mov e{r}, 0x{sentinel(n, r):08X}")
    emit("    mov byte [cs:n_taken], 0")
    emit(f"    mov word [cs:n_ip], 0")
    emit(f"    mov al, IRQ_VEC")
    emit("    out VEC_PORT, al")
    emit(f"    mov ax, {delay}")
    emit("    out DELAY_PORT, ax")
    emit("    mov al, 1")
    emit("    out SIG_PORT, al")
    emit(f"    mov eax, 0x{sentinel(n, 'ax'):08X}")
    emit("    sti")
    for j, (op, r) in enumerate(NINS):
        emit(f"n{n}_b{j}:")
        emit(f"    {op} {r}, [cs:cs_slots + 0x1C0 + {4 * j}]")
    emit(f"n{n}_b6:")
    emit(f"    mov bp, 2000")
    emit(f"n{n}_spin:")
    emit("    cmp byte [cs:n_taken], 0")
    emit(f"    jne n{n}_got")
    emit("    dec bp")
    emit(f"    jnz n{n}_spin")
    emit(f"n{n}_got:")
    emit("    cli")
    emit(f"n{n}_spin_end:")
    # j from the interrupted IP: b0..b6, or the spin loop (6)
    emit("    mov ax, [cs:n_ip]")
    emit("    mov di, 0xFFFF")
    for j in range(7):
        emit(f"    cmp ax, n{n}_b{j}")
        emit(f"    jne n{n}_nb{j}")
        emit(f"    mov di, {j}")
        emit(f"n{n}_nb{j}:")
    emit(f"    cmp ax, n{n}_b6")
    emit(f"    jb n{n}_nspin")
    emit(f"    cmp ax, n{n}_spin_end")
    emit(f"    ja n{n}_nspin")
    emit("    mov di, 6")
    emit(f"n{n}_nspin:")
    # expected state for each j: registers (low words) and DS / ES
    emit("    xor bx, bx                ; bit 0 taken, 1 precise, 2 consistent")
    emit("    cmp byte [cs:n_taken], 0")
    emit(f"    je n{n}_done")
    emit("    or bl, 1")
    emit("    cmp di, 0xFFFF")
    emit(f"    je n{n}_done")
    emit("    or bl, 2")
    for j in range(7):
        emit(f"    cmp di, {j}")
        emit(f"    jne n{n}_nj{j}")
        exp = {r: sentinel(n, r) for r in ("ax", "bx", "cx", "dx", "si", "di")}
        eds, ees = SLOT, ESEG
        for i in range(j):
            op, r = NINS[i]
            off, sel = NPTR[i]
            exp[r] = (exp[r] & 0xFFFF0000) | off
            if op == "lds":
                eds = sel
            else:
                ees = sel
        conds = []
        for ri, r in enumerate(("ax", "cx", "dx", "bx", "sp", "bp", "si", "di")):
            if r in exp:
                emit(f"    cmp dword [cs:n_regs + {4 * ri}], 0x{exp[r]:08X}")
                emit(f"    jne n{n}_done")
        emit(f"    cmp word [cs:n_ds], 0x{eds:04X}")
        emit(f"    jne n{n}_done")
        emit(f"    cmp word [cs:n_es], 0x{ees:04X}")
        emit(f"    jne n{n}_done")
        emit("    or bl, 4")
        emit(f"    jmp n{n}_done")
        emit(f"n{n}_nj{j}:")
    emit(f"n{n}_done:")
    emit(f"    movzx eax, bx")
    emit("    shl eax, 16")
    emit(f"    mov ax, {n}")
    emit("    mov dx, DATA_PORT")
    emit("    out dx, eax")

# ---- O: the timed loop ------------------------------------------------------------------------
emit(r"""; ---- section O: timed loop, 256 x 8 LDS / LES (aligned, L1 hits), cycles to port D0
    call reset_state
    mov word [fs:0x9800], 0x0100
    mov word [fs:0x9802], SLOTSEG
    mov word [fs:0x9810], 0x0200
    mov word [fs:0x9812], ESEG
    mov dword [fs:0x9820], 0x00000300
    mov word [fs:0x9824], SLOTSEG
    mov dword [fs:0x9830], 0x00000400
    mov word [fs:0x9834], ESEG
    mov cx, 2
.warm:                            ; one pass to warm the lines
    lds si, [fs:0x9800]
    les di, [fs:0x9810]
    lds esi, [fs:0x9820]
    les edi, [fs:0x9830]
    loop .warm
    in eax, CYCLE_PORT
    mov [cs:t_start], eax
    mov cx, 256
.timed:
    lds si, [fs:0x9800]
    les di, [fs:0x9810]
    lds bx, [fs:0x9800]
    les bp, [fs:0x9810]
    lds esi, [fs:0x9820]
    les edi, [fs:0x9830]
    lds ax, [fs:0x9800]
    les dx, [fs:0x9810]
    dec cx
    jnz .timed
    in eax, CYCLE_PORT
    sub eax, [cs:t_start]
    out TIME_PORT, eax            ; not compared (port D0): lower by ~2048 on the changed core
    xor eax, eax                  ; the count and the SUB's flags out of the report (review fix)
    ; the loop's end state goes to E4 (the same on both)
    mov word [cs:case_no], 0xFFFE
    mov byte [cs:fault_vec], 0xFF
    call report

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $
""")

text = "\n".join(out) + "\n"
hdr = ["; Cases (number: form):"]
for n, d in cases:
    hdr.append(f";   {n}: {d}")
sys.stdout.write(text.replace("BITS 16\n", "\n".join(hdr) + "\nBITS 16\n", 1))
sys.stderr.write(f"{len(cases)} cases\n")
