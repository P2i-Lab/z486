; P2i Lab: the direct x87 stores start their command at the issue of the instruction, ahead
; of the destination check (fast paths, step 5). 16-bit real-mode code.
;   1  FSTP m64 of pi at offset FFFAh (#GP on the high double word): no flag, no pop;
;      then to a valid address: PE, the pop, the value
;   2  the same at offset FFFDh (#GP on the low double word)
;   3  FSTP m32 of pi at offset FFFDh (#GP): no flag, no pop; then valid: PE, pop, value
;   4  FISTP m32 of 1234.5 at offset FFFDh (#GP): no flag, no pop; then valid: PE, pop, 1234
;   5  FSTP m64 right behind FSQRT (the x87 is busy when the store issues): the value, the pop
;   6  FSTP m64 at FFFAh right behind FSQRT (#GP while the store command is still queued):
;      no pop; then valid: the root
;   7  FST m64 then FSTP m64 back to back: both values, the stack empty
;   8  FLD m64 then FSTP m64 back to back (a direct load queued when the store issues)
;   9  FSTP m64 of an empty register at FFFAh (#GP): no IE; then valid: IE and SF, the
;      indefinite, TOP moved by the pop
;   10 FLD m64 right behind FSQRT (the load waits in the direct queue), then two FSTP m64:
;      the store queued at its issue must not take the place of the load's operand
;   11 the same with m32 operands
;   12 FLD m64 right behind FSQRT, then FLDCW, FISTP m16, FLDCW, FSTP m64
; Status port E0: 01 pass, FF fail with the case number in the data port E4.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

%macro FAULTED 1            ; the faulting store instruction (two bytes, [si] form)
    mov byte [gp_seen], 0
    %1
    cmp byte [gp_seen], 1
    jne fail
%endmacro

%macro FLAGS_TOP 2          ; expected exception flags (low 6 bits and SF), expected TOP
    fnstsw ax
    mov dx, ax
    and ax, 0x007F
    cmp ax, %1
    jne fail
    mov ax, dx
    shr ax, 11
    and ax, 7
    cmp ax, %2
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

    ; 1: m64, the fault on the high double word
    mov bx, 1
    fldpi
    fnclex
    mov si, 0xFFFA
    FAULTED {fstp qword [si]}
    FLAGS_TOP 0x0000, 7
    fstp qword [buf]
    FLAGS_TOP 0x0020, 0
    cmp word [buf], 0x2D18
    jne fail
    cmp word [buf + 2], 0x5444
    jne fail
    cmp word [buf + 4], 0x21FB
    jne fail
    cmp word [buf + 6], 0x4009
    jne fail

    ; 2: m64, the fault on the low double word
    mov bx, 2
    fldpi
    fnclex
    mov si, 0xFFFD
    FAULTED {fstp qword [si]}
    FLAGS_TOP 0x0000, 7
    mov word [buf + 6], 0
    fstp qword [buf]
    FLAGS_TOP 0x0020, 0
    cmp word [buf + 6], 0x4009
    jne fail

    ; 3: m32
    mov bx, 3
    fldpi
    fnclex
    mov si, 0xFFFD
    FAULTED {fstp dword [si]}
    FLAGS_TOP 0x0000, 7
    fstp dword [buf]
    FLAGS_TOP 0x0020, 0
    cmp word [buf], 0x0FDB
    jne fail
    cmp word [buf + 2], 0x4049
    jne fail

    ; 4: FISTP m32
    mov bx, 4
    fld qword [v1234h]
    fnclex
    mov si, 0xFFFD
    FAULTED {fistp dword [si]}
    FLAGS_TOP 0x0000, 7
    fistp dword [buf]
    FLAGS_TOP 0x0020, 0
    cmp word [buf], 1234
    jne fail
    cmp word [buf + 2], 0
    jne fail

    ; 5: behind a long instruction
    mov bx, 5
    fnclex
    fld qword [four]
    fsqrt
    fstp qword [buf]
    FLAGS_TOP 0x0000, 0
    cmp word [buf + 6], 0x4000
    jne fail
    cmp word [buf + 4], 0
    jne fail
    cmp word [buf + 2], 0
    jne fail
    cmp word [buf], 0
    jne fail

    ; 6: a fault behind a long instruction
    mov bx, 6
    fld qword [nine]
    fsqrt
    mov si, 0xFFFA
    FAULTED {fstp qword [si]}
    FLAGS_TOP 0x0000, 7
    fstp qword [buf]
    FLAGS_TOP 0x0000, 0
    cmp word [buf + 6], 0x4008
    jne fail
    cmp word [buf + 4], 0
    jne fail

    ; 7: two stores back to back
    mov bx, 7
    fld qword [v1234h]
    fst qword [buf]
    fstp qword [buf + 8]
    FLAGS_TOP 0x0000, 0
    mov si, v1234h
    mov di, buf
    mov cx, 4
    repe cmpsw
    jne fail
    mov si, v1234h
    mov di, buf + 8
    mov cx, 4
    repe cmpsw
    jne fail

    ; 8: a direct load, then the store
    mov bx, 8
    mov word [buf + 6], 0
    fld qword [nine]
    fstp qword [buf]
    FLAGS_TOP 0x0000, 0
    mov si, nine
    mov di, buf
    mov cx, 4
    repe cmpsw
    jne fail

    ; 9: an empty register
    mov bx, 9
    fninit
    mov si, 0xFFFA
    FAULTED {fstp qword [si]}
    FLAGS_TOP 0x0000, 0
    fstp qword [buf]
    FLAGS_TOP 0x0041, 1
    cmp word [buf + 6], 0xFFF8
    jne fail
    cmp word [buf + 4], 0
    jne fail
    cmp word [buf], 0
    jne fail

    ; 10: a direct load queued behind a busy x87, then two stores (m64)
    mov bx, 10
    fninit
    fld qword [four]
    fsqrt
    fld qword [nine]
    fstp qword [buf]
    fstp qword [buf + 8]
    FLAGS_TOP 0x0000, 0
    mov si, nine
    mov di, buf
    mov cx, 4
    repe cmpsw
    jne fail
    cmp word [buf + 14], 0x4000
    jne fail
    cmp word [buf + 12], 0
    jne fail

    ; 11: the same with m32 operands
    mov bx, 11
    fld qword [four]
    fsqrt
    fld dword [f15]
    fstp dword [buf]
    fstp dword [buf + 4]
    FLAGS_TOP 0x0000, 0
    cmp word [buf + 2], 0x3FC0
    jne fail
    cmp word [buf], 0
    jne fail
    cmp word [buf + 6], 0x4000
    jne fail
    cmp word [buf + 4], 0
    jne fail

    ; 12: a direct load queued behind a busy x87, then FLDCW and FISTP m16
    mov bx, 12
    fld qword [four]
    fsqrt
    fld qword [v1234h]
    fldcw [cwup]
    fistp word [buf]
    fldcw [cwdef]
    fstp qword [buf + 8]
    cmp word [buf], 1235
    jne fail
    cmp word [buf + 14], 0x4000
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
v1234h  dq 1234.5
four    dq 4.0
nine    dq 9.0
f15     dd 1.5
cwup    dw 0x0B7F
cwdef   dw 0x037F
gp_seen db 0
align 8
buf     times 24 db 0
