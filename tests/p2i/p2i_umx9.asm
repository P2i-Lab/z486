; p2i_umx9.asm (P2i Lab, 2026-12-14, characterisation; the check of the Fast core's umx9 and umx10): under the control word 133Ah
; (IE and ZE unmasked, the others masked: WinPlay3's) and 1338h (DE unmasked too), FST / FSTP ST(i) with a valid or an empty ST(0)
; (and FSTP1, D9 D8+i, which pops an empty ST(0) with no fault), FST ST(i) of a signaling NaN (loaded by FLD m80, which raises
; nothing), the constants (FLDZ, FLD1, FLDPI, FLDL2T, FLDL2E, FLDLG2, FLDLN2) with ST(7) empty or full, and FLD m32 / FLD m64 of a
; normal number, a zero, a minus zero, a denormal, an infinity, a quiet NaN and a signaling NaN, with ST(7) empty or full; each
; followed by one x87 instruction of each kind (register arithmetic, FLD m32, FST m32, FMUL m32, FXCH, FLD ST(0), FCOM m32, FNSTSW
; AX); then chains where the stack they see comes from the instruction before them or where an exception is pending. Port E4 gets,
; per case (as p2i_umx5): AX right after the case's instructions (5A5Ah, or FNSTSW AX's status word); the fault count right after
; them (low byte) and after a following FWAIT (high byte); the status word the #MF handler saw last (0: no fault); the status word
; and the tag word after the case (FNSTENV); the m32 the case stored (A5A5A5A5h: none); then the eight registers popped as
; integers (FISTP m16, every exception masked: 8000h for an empty one).
BITS 16
org 0
STATUS_PORT equ 0xE0
OUT_PORT    equ 0xE4
start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0xFFF0
    push es
    xor ax, ax
    mov es, ax
    mov word [es:16 * 4], fpu_fault
    mov ax, cs
    mov word [es:16 * 4 + 2], ax
    pop es
    mov eax, cr0
    or eax, 0x20                             ; NE: vector 16
    mov cr0, eax
    jmp cases

; the stacks the cases start from; control word [cwv], counters cleared, AX = 5A5Ah
set0:                                        ; empty
    fninit
    fldcw word [cwv]
    mov byte [fault_seen], 0
    mov word [sw_seen], 0
    mov dword [fv], 0xA5A5A5A5
    mov ax, 0x5A5A
    ret
set2:                                        ; ST(0) = 2, ST(1) = 3
    call set0
    fld dword [r3]
    fld dword [r2]
    mov ax, 0x5A5A
    ret
set7:                                        ; seven registers (ST(0) = 1, ST(6) = 1), ST(7) empty
    call set0
    fld1
    fld dword [r3]
    fld dword [r2]
    fld1
    fld dword [r3]
    fld dword [r2]
    fld1
    mov ax, 0x5A5A
    ret
set8:                                        ; eight registers (ST(0) = 5)
    call set7
    fld dword [r5]
    mov ax, 0x5A5A
    ret
set1e:                                       ; ST(0) empty, ST(1) = 3 (FSTP of ST(0) after two loads)
    call set2
    ffree st0
    mov ax, 0x5A5A
    ret
setsn:                                       ; ST(0) a signaling NaN (FLD m80: no exception), ST(1) = 3
    call set0
    fld dword [r3]
    fld tword [snan80]
    mov ax, 0x5A5A
    ret

; after a case: what it left (see the head of the file); the stack emptied, FNINIT
rec:
    mov [axs], ax
    mov al, [fault_seen]
    fwait
    mov ah, [fault_seen]
    mov bx, ax
    mov ax, [axs]
    out OUT_PORT, ax
    mov ax, bx
    out OUT_PORT, ax
    mov ax, [sw_seen]
    out OUT_PORT, ax
    fnstenv [env]
    mov ax, [env + 2]
    out OUT_PORT, ax
    mov ax, [env + 4]
    out OUT_PORT, ax
    mov ax, [fv]
    out OUT_PORT, ax
    mov ax, [fv + 2]
    out OUT_PORT, ax
    fldcw word [cw_msk]
    mov cx, 8
.pop:
    fistp word [ival]
    mov ax, [ival]
    out OUT_PORT, ax
    loop .pop
    fninit
    ret

%macro CASE 3                                ; setup, first instruction, second instruction
    call %1
    %2
    %3
    call rec
%endmacro
%macro KINDS 2                               ; setup, first instruction: followed by each kind
    CASE %1, {%2}, {fadd st0, st1}
    CASE %1, {%2}, {fld dword [r5]}
    CASE %1, {%2}, {fst dword [fv]}
    CASE %1, {%2}, {fmul dword [r2]}
    CASE %1, {%2}, {fxch st1}
    CASE %1, {%2}, {fld st0}
    CASE %1, {%2}, {fcom dword [r3]}
    CASE %1, {%2}, {fnstsw ax}
%endmacro
%macro LOADS 1                               ; one m32 / m64 operand label: FLD with ST(7) empty and full
    KINDS set2, {fld dword [%1]}
    KINDS set8, {fld dword [%1]}
    KINDS set2, {fld qword [%1 %+ _64]}
    KINDS set8, {fld qword [%1 %+ _64]}
%endmacro

%macro ALL 0
    ; umx9: FST / FSTP ST(i)
    KINDS set2, {fst st1}                    ; no fault
    KINDS set2, {fstp st1}                   ; no fault, a pop
    KINDS set2, {fst st3}                    ; no fault (ST(3) empty: written)
    KINDS set1e, {fst st1}                   ; ST(0) empty: stack underflow
    KINDS set1e, {fstp st1}                  ; ST(0) empty: stack underflow
    KINDS set1e, {db 0xD9, 0xD9}             ; FSTP1 ST(1) of an empty ST(0): the pop only
    KINDS set2, {db 0xD9, 0xD9}              ; FSTP1 ST(1): no fault
    KINDS setsn, {fst st1}                   ; a signaling NaN copied: no fault
    KINDS set8, {fstp st0}                   ; a full stack: no fault
    ; umx9: the constants
    KINDS set2, {fldz}
    KINDS set8, {fldz}                       ; ST(7) full: stack overflow
    KINDS set7, {fld1}                       ; the eighth register: no fault
    CASE set2, {fldpi}, {fadd st0, st1}
    CASE set2, {fldl2t}, {fmul dword [r2]}
    CASE set2, {fldl2e}, {fst dword [fv]}
    CASE set2, {fldlg2}, {fld dword [r5]}
    CASE set2, {fldln2}, {fxch st1}
    CASE set8, {fldpi}, {fadd st0, st1}
    CASE set8, {fldl2t}, {fmul dword [r2]}
    CASE set8, {fldl2e}, {fst dword [fv]}
    CASE set8, {fldlg2}, {fld dword [r5]}
    CASE set8, {fldln2}, {fxch st1}
    ; umx10: FLD m32 / m64
    LOADS r2
    LOADS rz
    LOADS rmz
    LOADS rden
    LOADS rinf
    LOADS rqn
    LOADS rsn
    ; chains: the stack each one sees comes from the instruction before it
    call set7                                ; FADDP pops (6), FLD m32 (7), FLD m32 (8), FLD m32: overflow
    faddp st1, st0
    fld dword [r2]
    fld dword [r3]
    fld dword [r5]
    fadd st0, st1
    call rec
    call set7                                ; FLD m32 (8), FLD m32 at once: overflow
    fld dword [r2]
    fld dword [r3]
    fst st1
    call rec
    call set2                                ; FLD m32, FST ST(3), FLD m32, FST ST(3) (WinPlay3's M/S line)
    fld dword [r5]
    fst st3
    fld dword [r3]
    fst st3
    faddp st1, st0
    fmul st0, st3
    fstp st1
    call rec
    call set2                                ; FSTP ST(1) pops (1), FSTP ST(1): ST(0) empty
    fstp st1
    fstp st1
    fld dword [r5]
    call rec
    call set2                                ; FLDZ, FLDZ ... until full, then FLDZ: overflow
    fldz
    fldz
    fldz
    fldz
    fldz
    fldz
    fldz
    fadd st0, st1
    call rec
    call set2                                ; an unmasked division by zero pending, then FST ST(i), FLDZ, FLD m32
    fldz
    fld1
    fdiv st0, st1                            ; 1 / 0
    fst st2
    fldz
    fld dword [r2]
    call rec
    call set2                                ; a division by zero pending, FLD m32 right after FNSTSW AX
    fldz
    fld1
    fdiv st0, st1                            ; 1 / 0
    fnstsw ax
    fld dword [r2]
    fst st1
    call rec
    call set2                                ; FLD of a signaling NaN m32, then FST ST(i) and FLD m32
    fld dword [rsn]
    fst st1
    fld dword [r2]
    call rec
    call set2                                ; FLD of a denormal m32, then FST ST(i) and FLD m32
    fld dword [rden]
    fst st1
    fld dword [r2]
    call rec
    call set8                                ; FSTP ST(0) (7), FLD m32 (8), FLDZ: overflow, FLD m32
    fstp st0
    fld dword [r2]
    fldz
    fld dword [r3]
    call rec
%endmacro

cases:
    ALL                                      ; under 133Ah
    mov word [cwv], 0x1338
    ALL                                      ; under 1338h: DE unmasked too
    mov al, 0x01
    mov dx, STATUS_PORT
    out dx, al
    hlt
    jmp $

fpu_fault:
    inc byte [cs:fault_seen]
    fnstsw word [cs:sw_seen]
    fnclex
    iret

align 8
r2_64:      dq 2.0
rz_64:      dq 0.0
rmz_64:     dq 0x8000000000000000
rden_64:    dq 0x0000000000000001
rinf_64:    dq 0x7FF0000000000000
rqn_64:     dq 0x7FF8000000000000
rsn_64:     dq 0x7FF0000000000001
snan80:     dq 0xA000000000000000
            dw 0x7FFF
align 4
r2:         dd 2.0
r3:         dd 3.0
r5:         dd 5.0
rz:         dd 0.0
rmz:        dd 0x80000000
rden:       dd 0x00000001
rinf:       dd 0x7F800000
rqn:        dd 0x7FC00000
rsn:        dd 0x7F800001
fv:         dd 0
cwv:        dw 0x133A
cw_msk:     dw 0x037F
ival:       dw 0
axs:        dw 0
sw_seen:    dw 0
env:        times 14 db 0
fault_seen: db 0
