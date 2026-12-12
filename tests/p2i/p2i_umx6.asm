; p2i_umx6.asm (P2i Lab, 2026-12-11, characterisation; the check of the Fast core's umx6 and of FISTP m64 on the direct
; store path, fist64): an arithmetic instruction that can raise no exception, then an FLD m32 / m64 of each kind of operand
; (normal, zero, signaling NaN, quiet NaN, infinity, denormal), with and without a stack overflow, each followed by one x87
; instruction of each kind (FMUL m64, register arithmetic, FLD m32, FST m32, FXCH, FNSTSW AX), under the control word 133Ah
; (IE and ZE unmasked, the others masked: WinPlay3's) or 1338h (DE unmasked too); then chains (WinPlay3's FLD m32 / FMUL m64
; pairs, a signaling NaN among them, two pushes after a pop) and FISTP m64 cases (a number, out of range, an empty ST(0),
; under 133Ah and under 037Fh). Port E4 gets, per case: AX right after the case's instructions (5A5Ah, or FNSTSW AX's status
; word); the fault count right after the case's instructions (low byte) and after a following FWAIT (high byte); the status
; word the #MF handler saw last (0: no fault); the status word and the tag word after the case (FNSTENV); the 8 bytes the
; case stored (A5A5A5A5A5A5A5A5h: none) as four words; then the eight registers popped as integers (FISTP m16, every exception
; masked: 8000h for an empty one). A 486 reports an exception at the next waiting x87 instruction, before that one runs;
; FNSTSW AX does not wait. Every case first reads the data into the cache, and the multiplications use long fractions:
; the load reaches the FPU while the multiplication before it still runs, the window umx6 opens (with short operands
; or a cache miss the multiplication ends first and nothing waits). Broken umx6 (+p2i_umx6_break) hangs here.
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
    call warm
    fldcw word [cw_unm]
    mov byte [fault_seen], 0
    mov word [sw_seen], 0
    mov dword [fv], 0xA5A5A5A5
    mov dword [fv + 4], 0xA5A5A5A5
    mov ax, 0x5A5A
    ret
set2:                                        ; ST(0) = 2, ST(1) = 3
    call set0
    fld dword [r3]
    fld dword [r2]
    mov ax, 0x5A5A
    ret
set2d:                                       ; as set2, under 1338h (DE unmasked too)
    call set2
    fldcw word [cw_dm]
    mov ax, 0x5A5A
    ret
set2m:                                       ; as set2, every exception masked (037Fh)
    call set2
    fldcw word [cw_msk]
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
    mov ax, [fv + 4]
    out OUT_PORT, ax
    mov ax, [fv + 6]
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

%macro CASE3 4                               ; setup, first, second, third instruction
    call %1
    %2
    %3
    %4
    call rec
%endmacro
%macro KINDS6 3                              ; setup, arithmetic instruction, FLD: followed by each kind
    CASE3 %1, {%2}, {%3}, {fmul qword [d2]}
    CASE3 %1, {%2}, {%3}, {fadd st0, st1}
    CASE3 %1, {%2}, {%3}, {fld dword [r5]}
    CASE3 %1, {%2}, {%3}, {fst dword [fv]}
    CASE3 %1, {%2}, {%3}, {fxch st1}
    CASE3 %1, {%2}, {%3}, {fnstsw ax}
%endmacro

warm:                                        ; every data line into the cache: the loads that follow hit it, as
    push si                                  ; WinPlay3s do, and reach the FPU while the multiplication runs
    push cx
    mov si, d2
    mov cx, (dend - d2 + 1) / 2
.w: lodsw
    loop .w
    pop cx
    pop si
    ret
cases:
    KINDS6 set2, {fmul qword [d3l]}, {fld dword [r5l]}       ; a number (umx6: found safe)
    KINDS6 set2, {fmul qword [d3l]}, {fld qword [d5]}       ; an m64 number
    KINDS6 set2, {fmul qword [d3l]}, {fld dword [z32]}      ; a zero
    KINDS6 set2, {fadd st0, st1}, {fld qword [z64n]}       ; -0, after a register form
    KINDS6 set2, {fmul qword [d3l]}, {fld dword [snan32]}   ; a signaling NaN: IE
    KINDS6 set2, {fmul qword [d3l]}, {fld qword [snan64]}   ; an m64 signaling NaN: IE
    KINDS6 set2, {fmul qword [d3l]}, {fld dword [qnan32]}   ; a quiet NaN: nothing (not found safe)
    KINDS6 set2, {fmul qword [d3l]}, {fld dword [inf32]}    ; an infinity: nothing (not found safe)
    KINDS6 set2, {fmul qword [d3l]}, {fld dword [den32]}    ; a denormal, DE masked
    KINDS6 set2d, {fmul qword [d3l]}, {fld dword [den32]}   ; a denormal, DE unmasked
    KINDS6 set2d, {fmul qword [d3l]}, {fld qword [den64]}   ; an m64 denormal, DE unmasked
    KINDS6 set2d, {fmul qword [d3l]}, {fld dword [r5l]}      ; a number under 1338h
    KINDS6 set8, {fmul qword [d3l]}, {fld dword [r5l]}       ; ST(7) full: stack overflow
    KINDS6 set8, {faddp st1, st0}, {fld dword [r5l]}        ; a pop, then the push: no fault (found safe)
    KINDS6 set7, {fmul qword [d3l]}, {fld qword [d5]}       ; the eighth register: no fault (found safe)
    KINDS6 set8, {fadd st7, st0}, {fld dword [r5l]}         ; ST(7) written, no pop: stack overflow
    KINDS6 set2, {fdiv dword [z32]}, {fld dword [r5l]}      ; a division by zero pending (ZE unmasked)
    KINDS6 set2, {fdivr qword [d3]}, {fld dword [r5l]}      ; a division, then a number
    ; chains
    call set7                                ; two pushes behind multiplications: the second overflows
    fmul qword [d3l]
    fld dword [r5l]
    fmul qword [d7l]
    fld dword [r5l]
    fadd st0, st1
    call rec
    call set2                                ; WinPlay3's pairs, a signaling NaN in the second one
    fld dword [r5l]
    fmul qword [d3l]
    fld dword [snan32]
    fmul qword [d3l]
    fld dword [r5l]
    fmul qword [d3l]
    call rec
    call set2                                ; WinPlay3's pairs and sums
    fld dword [r5l]
    fmul qword [d3l]
    fld dword [r3]
    fmul qword [d7l]
    fxch st2
    faddp st1, st0
    faddp st1, st0
    fld dword [r2]
    fmul qword [d5]
    faddp st1, st0
    call rec
    call set8                                ; a pop, two pushes: the second overflows
    faddp st1, st0
    fld dword [r5l]
    fld dword [r5l]
    fadd st0, st1
    call rec
    call set2                                ; a number, then a store of it
    fmul qword [d3l]
    fld dword [r5l]
    fstp dword [fv]
    call rec
    call set2                                ; an m64 number, then FISTP m64 (fist64)
    fmul qword [d3l]
    fld qword [d5]
    fistp qword [fv]
    call rec
    ; FISTP m64 (fist64: the direct m64 store overlay)
    call set2                                ; a number: 2 x 3 = 6
    fmul qword [d3l]
    fistp qword [fv]
    fadd st0, st0
    call rec
    call set2                                ; out of range: IE unmasked, nothing stored, no pop
    fld qword [big]
    fistp qword [fv]
    fadd st0, st0
    call rec
    call set0                                ; an empty ST(0): stack underflow, nothing stored
    fistp qword [fv]
    fld1
    call rec
    call set2m                               ; out of range, every exception masked: the integer indefinite
    fld qword [big]
    fistp qword [fv]
    fadd st0, st0
    call rec
    call set2                                ; a negative number, rounded to nearest even: -2 x 1.25 = -2.5 -> -2
    fmul qword [d125n]
    fistp qword [fv]
    fld1
    call rec
    call set2                                ; FISTP m64 right after FISTP m64
    fld qword [d5]
    fistp qword [fv]
    fistp qword [fv]
    fld1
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

align 8
d2:         dq 2.0
d3:         dq 3.0
d5:         dq 5.0
d3l:        dq 0.3333333333333333           ; long fractions: the multiplications take their full time
d7l:        dq 0.7071067811865476
d125n:      dq -1.25
big:        dq 1.0e30
z64n:       dq -0.0
snan64:     dq 0x7FF0000000000001
den64:      dq 0x0000000000000001
fv:         dd 0, 0
r2:         dd 2.0
r3:         dd 3.0
r5l:        dd 5.1
r5:         dd 5.0
z32:        dd 0.0
snan32:     dd 0x7F800001
qnan32:     dd 0x7FC00000
inf32:      dd 0x7F800000
den32:      dd 0x00000001
cw_unm:     dw 0x133A
cw_dm:      dw 0x1338
cw_msk:     dw 0x037F
ival:       dw 0
axs:        dw 0
sw_seen:    dw 0
env:        times 14 db 0
fault_seen: db 0
dend:
