; p2i_umx5.asm (P2i Lab, 2026-12-11, characterisation; the check of the Fast core's umx5): FLD ST(i) and FXCH ST(i) under the
; control word 133Ah (IE and ZE unmasked, the others masked: WinPlay3's), with and without a stack fault, each followed by one
; x87 instruction of each kind (register arithmetic, FLD m32, FST m32, FMUL m32, FXCH, FLD ST(0), FCOM m32, FNSTSW AX), and chains
; where the stack an FLD ST(i) or an FXCH sees comes from the instruction just before it (an FADDP's pop, an FSTP ST(i)'s pop, an
; FLD ST(i)'s push, an exchange), or where an earlier instruction left an exception pending. Port E4 gets, per case: AX right
; after the case's instructions (5A5Ah, or FNSTSW AX's status word); the fault count right after the case's instructions (low
; byte) and after a following FWAIT (high byte); the status word the #MF handler saw last (0: no fault); the status word and the
; tag word after the case (FNSTENV); the m32 the case stored (A5A5A5A5h: none); then the eight registers popped as integers
; (FISTP m16, every exception masked: 8000h for an empty one). A 486 reports a stack fault at the next waiting x87 instruction,
; before that one runs (low byte 1); FNSTSW AX does not wait.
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

; the stacks the cases start from; control word 133Ah, counters cleared, AX = 5A5Ah
set0:                                        ; empty
    fninit
    fldcw word [cw_unm]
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

cases:
    KINDS set2, {fld st1}                    ; no fault (umx5: found safe)
    KINDS set2, {fld st2}                    ; ST(2) empty: stack underflow
    KINDS set8, {fld st0}                    ; ST(7) full: stack overflow
    KINDS set7, {fld st6}                    ; no fault: the eighth register
    KINDS set7, {fld st7}                    ; ST(7) empty: stack underflow
    KINDS set2, {fxch st1}                   ; no fault (renamed)
    KINDS set2, {fxch st2}                   ; ST(2) empty: stack underflow
    KINDS set0, {fxch st1}                   ; both empty: stack underflow
    KINDS set8, {fxch st7}                   ; no fault: a full stack
    ; chains: the stack each one sees comes from the instruction before it
    call set7                                ; FADDP pops (6), two pushes (8), overflow
    faddp st1, st0
    fld st0
    fld st0
    fld st0
    fadd st0, st1
    call rec
    call set7                                ; no pop (7), one push (8), overflow
    fadd st0, st1
    fld st0
    fld st0
    fadd st0, st1
    call rec
    call set2                                ; FSTP ST(1) pops (1): ST(1) empty
    fstp st1
    fld st1
    fld dword [r5]
    call rec
    call set2                                ; exchange, push (3), ST(3) empty
    fxch st1
    fld st1
    fld st3
    fadd st0, st1
    call rec
    call set8                                ; two exchanges in a full stack, overflow
    fxch st7
    fxch st1
    fld st0
    fadd st0, st1
    call rec
    call set7                                ; push (8), exchange with the new ST(7)... ST(7) is the old ST(6): valid
    fld st6
    fxch st7
    fld st0
    fadd st0, st1
    call rec
    call set7                                ; FADDP pops (6): ST(6) empty for the second exchange
    faddp st1, st0
    fxch st5
    fxch st6
    fadd st0, st1
    call rec
    call set2                                ; push (3), ST(3) empty, then a push after the fault
    fld st1
    fld st3
    fld st0
    call rec
    call set7                                ; FDIV (no exception), push (8), overflow
    fdiv st0, st1
    fld st0
    fld st0
    fadd st0, st1
    call rec
    call set2                                ; an unmasked division by zero pending, then FLD ST(i)
    fldz
    fld1
    fdiv st0, st1                            ; 1 / 0
    fld st1
    fadd st0, st1
    call rec
    call set2                                ; an unmasked division by zero pending, then FXCH
    fldz
    fld1
    fdiv st0, st1                            ; 1 / 0
    fxch st1
    fadd st0, st1
    call rec
    call set2                                ; a division by zero pending, FLD ST(i) right after FNSTSW AX
    fldz
    fld1
    fdiv st0, st1                            ; 1 / 0
    fnstsw ax
    fld st1
    call rec
    call set8                                ; FXCH, FLD m32 (overflow), FXCH
    fxch st3
    fld dword [r5]
    fxch st2
    call rec
    call set7                                ; FLD ST(i), FST m32 then FLD ST(i) (overflow)
    fld st3
    fst dword [fv]
    fld st0
    call rec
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

align 4
r2:         dd 2.0
r3:         dd 3.0
r5:         dd 5.0
fv:         dd 0
cw_unm:     dw 0x133A
cw_msk:     dw 0x037F
ival:       dw 0
axs:        dw 0
sw_seen:    dw 0
env:        times 14 db 0
fault_seen: db 0
