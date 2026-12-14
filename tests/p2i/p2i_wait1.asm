; p2i_wait1.asm (P2i Lab, 2026-12-14, characterisation; the check of the Fast core's wait1: WAIT / FWAIT retired at a one-word
; overlay when the x87 is quiet): WAIT against CR0 (MP and TS both set: #NM, interrupt 7, at the WAIT; TS alone, MP alone, EM:
; none), and after x87 instructions that leave an unmasked exception (CR0.NE set: #MF, interrupt 16, at the WAIT): FDIV m32 by
; zero (ZE), FDIV ST(i) of 1 by 3 and FSQRT of 2 under an unmasked PE (the x87 still busy when the WAIT comes), a stack fault
; (IE); an error left by FNSTSW AX (no wait) and by FNSTENV; WAITs in a row, a WAIT after integer work, a WAIT in a loop with
; FLD / FADDP / FSTP m32. Port E4 per case: the #NM count, the #MF count, the #NM return IP minus the case's WAIT label, the #MF
; return IP minus that label (0 when it is at the WAIT), the low word of the m32 the case stored (5A5Ah: none); then 01 to E0.
; (rec runs no x87 instruction: with CR0.EM set any ESC form raises #NM; clr resets the x87 with EM clear.)
BITS 16
org 0
STATUS_PORT equ 0xE0
OUT_PORT    equ 0xE4
start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0xFFF0
    xor ax, ax
    mov es, ax
    mov word [es:7*4], nm_handler
    mov [es:7*4 + 2], cs
    mov word [es:16*4], mf_handler
    mov [es:16*4 + 2], cs
    jmp cases

clr:                                    ; counts and IPs cleared, the x87 reset, its control word [cwv]
    mov word [n7], 0
    mov word [n16], 0
    mov word [ip7], 0xFFFF
    mov word [ip16], 0xFFFF
    mov word [dst], 0x5A5A
    fninit
    fldcw [cwv]
    ret
rec:                                    ; BX = the case's WAIT label
    mov ax, [n7]
    out OUT_PORT, ax
    mov ax, [n16]
    out OUT_PORT, ax
    mov ax, [ip7]
    sub ax, bx
    out OUT_PORT, ax
    mov ax, [ip16]
    sub ax, bx
    out OUT_PORT, ax
    mov ax, [dst]
    out OUT_PORT, ax
    ret
%macro CR0SET 1
    mov eax, cr0
    and eax, ~0x0E
    or eax, %1 | 0x30
    mov cr0, eax
%endmacro

cases:
    ; WAIT against CR0
    mov word [cwv], 0x037F
    call clr
    CR0SET 0x0A                         ; MP + TS: #NM at the WAIT (the handler clears TS, the WAIT runs again)
a1: wait
    mov bx, a1
    call rec
    call clr
    CR0SET 0x08                         ; TS alone: nothing
a2: wait
    mov bx, a2
    call rec
    clts
    call clr
    CR0SET 0x02                         ; MP alone: nothing
a3: wait
    mov bx, a3
    call rec
    call clr
    CR0SET 0x04                         ; EM alone: nothing (WAIT does not look at EM)
a4: wait
    mov bx, a4
    call rec
    CR0SET 0x00
    call clr
    CR0SET 0x0E                         ; EM + MP + TS: #NM
a5: wait
    mov bx, a5
    call rec
    CR0SET 0x02
    ; unmasked exceptions reported at the WAIT
    mov word [cwv], 0x037B              ; ZE unmasked
    call clr
    fld1
    fdiv dword [zero]
b1: fwait
    mov bx, b1
    call rec
    mov word [cwv], 0x035F              ; PE unmasked
    call clr
    fld dword [three]
    fld1
    fdiv st0, st1                       ; 1 / 3: inexact, the x87 busy
b2: fwait
    mov bx, b2
    call rec
    call clr
    fld dword [two]
    fsqrt                               ; inexact, long
b3: fwait
    mov bx, b3
    call rec
    call clr
    fld dword [two]
    fsqrt
    fst dword [dst]                     ; the store waits for FSQRT: PE stops nothing, the #MF at the next wait form
b4: fwait
    mov bx, b4
    call rec
    mov word [cwv], 0x037E              ; IE unmasked
    call clr
    fadd st0, st1                       ; empty registers: stack underflow
b5: fwait
    mov bx, b5
    call rec
    call clr
    fld1
    fdiv dword [zero]                   ; ZE masked here: none
    fldz
    fdiv dword [zero]                   ; 0 / 0: IE
    fnstsw ax                           ; no wait
b6: fwait
    mov bx, b6
    call rec
    call clr
    fadd st0, st1                       ; IE
    fnstenv [env]                       ; no wait (FNSTENV masks every exception)
    fldcw [cwv]                         ; the error is still pending: #MF at FLDCW? (a wait form)
b7: fwait
    mov bx, b7
    call rec
    ; no exception: WAITs in a row, after integer work, in a loop
    mov word [cwv], 0x037F
    call clr
    fld1
    fadd st0, st0
c1: fwait
    fwait
    fwait
    fstp dword [dst]
    mov bx, c1
    call rec
    call clr
    fld1
    mov cx, 5
    imul cx, cx, 7
    add cx, 3
c2: fwait
    fstp dword [dst]
    mov bx, c2
    call rec
    call clr
    mov cx, 8
    fldz
.lp:
    fld dword [three]
    faddp st1, st0
    fst dword [dst]
    fwait
    loop .lp
    fstp st0
c3: fwait
    mov bx, c3
    call rec
    ; the same loop under 0x133A (WinPlay3's word), with a division by zero in the last turn
    mov word [cwv], 0x133A
    call clr
    mov cx, 8
    fldz
.lp2:
    fld dword [three]
    faddp st1, st0
    fst dword [dst]
    cmp cx, 1
    jne .nz
    fld1
    fdiv dword [zero]
.nz:
    fwait
    loop .lp2
c4: fwait
    mov bx, c4
    call rec
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

nm_handler:
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [cs:ip7], ax
    inc word [cs:n7]
    clts
    pop ax
    pop bp
    iret
mf_handler:
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [cs:ip16], ax
    inc word [cs:n16]
    fnclex
    pop ax
    pop bp
    iret

align 4
zero    dd 0
two     dd 2.0
three   dd 3.0
dst     dd 0
n7      dw 0
n16     dw 0
ip7     dw 0
ip16    dw 0
cwv     dw 0x037F
env     times 14 db 0
