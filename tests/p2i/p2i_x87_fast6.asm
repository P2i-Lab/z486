; P2i Lab: FNSTCW m16, FNSTSW m16 and FLDCW m16 on their direct paths (fast paths, step 6).
; 16-bit real-mode code.
;   1  FNSTCW after FNINIT: 037Fh, two bytes written, the bytes around untouched
;   2  FLDCW 0C7Fh, FNSTCW: 0C7Fh
;   3  the rounding control acts on the next instruction: FISTP of 2.5 and -2.5 under the
;      four modes (the float-to-integer sequence of compiled code: FNSTCW, FLDCW, FISTP, FLDCW)
;   4  FNSTSW m16 after a compare: the same word as FNSTSW AX
;   5  FNSTSW m16 right behind FSQRT: the flags and TOP of the finished FSQRT
;   6  FNSTCW right behind FLDCW: the new control word
;   7  FLDCW that unmasks a pending exception: ES and B in the status word; with an
;      exception unmasked and none pending, FLDCW (on the 80386 route) and FNSTCW work
;   8  FLDCW of the last word of the segment (offset FFFEh): no fault; at FFFFh: #GP, the
;      control word unchanged
;   9  FNSTCW at FFFEh: no fault, two bytes; at FFFFh: #GP
; Then 32 x the float-to-integer sequence for the pacer statistics.
; Status port E0: 01 pass, FF fail with the case number in the data port E4.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

%macro ROUND 3              ; control word, value (dq label), expected integer
    mov word [cwt], %1
    fld qword [%2]
    fnstcw [cwold]
    fldcw [cwt]
    fistp word [res]
    fldcw [cwold]
    cmp word [res], %3
    jne fail
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7F0
    xor ax, ax
    mov fs, ax
    mov word [fs:13*4], gp_handler
    mov [fs:13*4 + 2], cs
    fninit

    ; 1
    mov bx, 1
    mov word [buf], 0x5A5A
    mov word [buf + 2], 0x5A5A
    mov word [buf + 4], 0x5A5A
    fnstcw [buf + 2]
    cmp word [buf + 2], 0x037F
    jne fail
    cmp word [buf], 0x5A5A
    jne fail
    cmp word [buf + 4], 0x5A5A
    jne fail

    ; 2
    mov bx, 2
    mov word [cwt], 0x0C7F
    fldcw [cwt]
    fnstcw [buf]
    cmp word [buf], 0x0C7F
    jne fail
    mov word [cwt], 0x037F
    fldcw [cwt]

    ; 3
    mov bx, 3
    ROUND 0x037F, p25, 2
    ROUND 0x077F, p25, 2
    ROUND 0x0B7F, p25, 3
    ROUND 0x0F7F, p25, 2
    ROUND 0x037F, m25, -2
    ROUND 0x077F, m25, -3
    ROUND 0x0B7F, m25, -2
    ROUND 0x0F7F, m25, -2
    fnstcw [buf]
    cmp word [buf], 0x037F
    jne fail

    ; 4
    mov bx, 4
    fnclex
    fld1
    fldz
    fcompp
    fnstsw [buf]
    fnstsw ax
    cmp ax, [buf]
    jne fail
    and ax, 0x4500
    cmp ax, 0x0100
    jne fail

    ; 5
    mov bx, 5
    fnclex
    fld qword [two]
    fsqrt
    fnstsw [buf]
    mov ax, [buf]
    and ax, 0x387F
    cmp ax, 0x3820
    jne fail
    fstp st0

    ; 6
    mov bx, 6
    mov word [cwt], 0x0B7F
    fldcw [cwt]
    fnstcw [buf]
    cmp word [buf], 0x0B7F
    jne fail
    mov word [cwt], 0x037F
    fldcw [cwt]

    ; 7
    mov bx, 7
    fninit
    fld1
    fldz
    fdivp st1, st0
    mov word [cwt], 0x037B
    fldcw [cwt]
    fnstsw [buf]
    mov ax, [buf]
    and ax, 0x8084
    cmp ax, 0x8084
    jne fail
    fnstcw [buf]
    cmp word [buf], 0x037B
    jne fail
    fnclex
    fnstsw [buf]
    test word [buf], 0x8084
    jnz fail
    mov word [cwt], 0x0F7B
    fldcw [cwt]
    fnstcw [buf]
    cmp word [buf], 0x0F7B
    jne fail
    fninit

    ; 8
    mov bx, 8
    mov si, 0xFFFE
    mov word [si], 0x0F7F
    fldcw [si]
    fnstcw [buf]
    cmp word [buf], 0x0F7F
    jne fail
    mov byte [gp_seen], 0
    mov si, 0xFFFF
    fldcw [si]
    cmp byte [gp_seen], 1
    jne fail
    fnstcw [buf]
    cmp word [buf], 0x0F7F
    jne fail
    mov word [cwt], 0x037F
    fldcw [cwt]

    ; 9
    mov bx, 9
    mov si, 0xFFFE
    mov word [si], 0
    mov byte [si - 1], 0x5A
    fnstcw [si]
    cmp word [si], 0x037F
    jne fail
    cmp byte [si - 1], 0x5A
    jne fail
    mov byte [gp_seen], 0
    mov si, 0xFFFF
    fnstcw [si]
    cmp byte [gp_seen], 1
    jne fail
    mov byte [gp_seen], 0
    fnstsw [si]
    cmp byte [gp_seen], 1
    jne fail

    mov bx, 10
    mov word [cwt], 0x0F7F
    mov cx, 32
l1: fld qword [p25]
    fnstcw [cwold]
    fldcw [cwt]
    fistp word [res]
    fldcw [cwold]
    loop l1
    cmp word [res], 2
    jne fail

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

gp_handler:
    push bp
    mov bp, sp
    add word [bp + 2], 2
    pop bp
    mov byte [cs:gp_seen], 1
    iret

fail:
    mov ax, bx
    mov dx, DATA_PORT
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

align 8
p25     dq 2.5
m25     dq -2.5
two     dq 2.0
cwt     dw 0
cwold   dw 0
res     dw 0
gp_seen db 0
align 8
buf     times 8 db 0
