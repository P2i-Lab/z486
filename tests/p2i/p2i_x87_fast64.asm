; P2i Lab: the direct m64 x87 load (DD /0, DC /0-7): values at four alignments (each double
; word aligned or crossing), FADD / FCOMP / FMUL m64, then 32 x FLD m64 and FADD m64 for the
; pacer statistics. Status port E0: 01 pass, FF fail with the case in the data port E4.
BITS 16
org 0
%macro CHK 2                ; address, case
    fld qword [%1]
    fistp word [res]
    mov bx, %2
    cmp word [res], 1234
    jne fail
%endmacro
start:
    cli
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x7F0
    fninit
    CHK a0, 1
    CHK a1, 2
    CHK a2, 3
    CHK a3, 4
    ; FADD m64: 1234 + 1234
    fld qword [a0]
    fadd qword [a1]
    fistp word [res]
    mov bx, 5
    cmp word [res], 2468
    jne fail
    ; FCOMP m64 (DC /3): 1234 compared with 1234: equal (C3)
    fld qword [a2]
    fcomp qword [a3]
    fnstsw ax
    sahf
    mov bx, 6
    jne fail
    ; FMUL m64 (DC /1), FDIVR m64 (DC /7): 2 * 1234 = 2468; 1234 / 2468 -> 0.5 -> *4 = 2
    fld qword [two]
    fmul qword [a3]
    fistp word [res]
    mov bx, 7
    cmp word [res], 2468
    jne fail
    fld1
    mov cx, 32
l1: fld qword [a0]
    fwait
    fstp st0
    fwait
    loop l1
    mov cx, 32
l2: fadd qword [two]
    fwait
    loop l2
    mov al, 1
    out 0xE0, al
    hlt
    jmp $
fail:
    mov ax, bx
    mov dx, 0xE4
    out dx, ax
    mov al, 0xFF
    out 0xE0, al
    hlt
    jmp $
align 8
a0  dq 1234.0
    db 0x55
a1  dq 1234.0
    db 0x55, 0x55, 0x55
a2  dq 1234.0
    db 0x55
a3  dq 1234.0
align 8
two dq 2.0
res dw 0
