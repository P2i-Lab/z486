; P2i Lab: an x87 store stopped by an unmasked exception writes nothing and pops nothing
; (Intel486 manual: with the invalid-operation exception unmasked, the destination and the
; stack are left unchanged). Real mode. Every exception is checked with the no-wait FNSTSW AX
; and cleared with FNCLEX, so no waiting instruction meets the pending error.
;   1  FISTP m16 of 1e30    2  FISTP m32    3  FISTP m64    4  FBSTP m80
;   5  FST m32 of a signaling NaN    6  FST m64    7  FSTP m32 (no pop)
;   8  masked: FISTP m16 stores the integer indefinite and pops
;   9  masked: FSTP m32 of 1.0 (the direct store path)
; Status port E0: 01 pass, FF fail with the case and step in the data port E4
; (case * 16 + step; step 1 memory written, 2 flag not set, 3 stack popped or not).

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

%macro CHECK_STOPPED 1          ; case number: memory still 5A.., IE set, TOP = 7
    fnstsw ax
    mov bx, %1 * 16 + 1
    mov cx, 5
    mov si, dst
%%m: cmp word [si], 0x5A5A
    jne fail
    add si, 2
    loop %%m
    mov bx, %1 * 16 + 2
    test al, 0x01
    jz fail
    mov bx, %1 * 16 + 3
    mov dx, ax
    shr dx, 11
    and dx, 7
    cmp dx, 7
    jne fail
    fnclex
%endmacro

%macro FILL 0
    mov cx, 5
    mov di, dst
    mov ax, 0x5A5A
    rep stosw
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7F0

    fninit
    mov word [cw], 0x037E       ; invalid operation unmasked
    fldcw [cw]
    fld dword [huge]            ; 1e30: fits no integer format, no 18-digit decimal

    FILL
    fistp word [dst]
    CHECK_STOPPED 1
    FILL
    fistp dword [dst]
    CHECK_STOPPED 2
    FILL
    fistp qword [dst]
    CHECK_STOPPED 3
    FILL
    fbstp tword [dst]
    CHECK_STOPPED 4

    fstp st0                    ; pop 1e30
    fld tword [snan]            ; an m80 load signals nothing
    FILL
    fst dword [dst]
    CHECK_STOPPED 5
    FILL
    fst qword [dst]
    CHECK_STOPPED 6
    FILL
    fstp dword [dst]
    CHECK_STOPPED 7

    ; masked: the store happens (integer indefinite) and pops
    fstp st0
    mov word [cw], 0x037F
    fldcw [cw]
    fld dword [huge]
    FILL
    fistp word [dst]
    fnstsw ax
    mov bx, 8 * 16 + 1
    cmp word [dst], 0x8000
    jne fail
    cmp word [dst + 2], 0x5A5A
    jne fail
    mov bx, 8 * 16 + 2
    test al, 0x01
    jz fail
    mov bx, 8 * 16 + 3
    mov dx, ax
    shr dx, 11
    and dx, 7
    jnz fail                    ; popped: TOP = 0
    fnclex

    fld1
    FILL
    fstp dword [dst]
    fnstsw ax
    mov bx, 9 * 16 + 1
    cmp word [dst], 0x0000
    jne fail
    cmp word [dst + 2], 0x3F80
    jne fail
    cmp word [dst + 4], 0x5A5A
    jne fail
    mov bx, 9 * 16 + 3
    mov dx, ax
    shr dx, 11
    and dx, 7
    jnz fail

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

fail:
    mov ax, bx
    mov dx, DATA_PORT
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

align 4
huge    dd 0x7149F2CA           ; 1e30
snan    dq 0xA000000000000000   ; signaling NaN (m80)
        dw 0x7FFF
cw      dw 0
align 4
dst     times 6 dw 0
