; P2i Lab: x87 instructions with memory operands back to back (no FWAIT, no integer
; instruction between them): each one must compute with its own operand. The direct m32 path
; queues a command and its operand in x87_control while the x87 is busy; the next operand
; must not take its place before the x87 has read it.
;   1  FLD1, FMUL m32 (3), FADD m32 (10), FADD m32 (100): 113
;   2  FLD1, FMUL m32 (3), FMUL m32 (10), FSUB m32 (100), FADD m32 (1000): 930
;   3  three FLD m32 in a row: the three values, in order
;   4  FLD m32, then FMUL / FADD / FSUB / FADD m32 behind FSQRT (a long instruction)
;   5  as 1 with m64 operands
;   6  FILD m32, FIMUL m32, FIADD m32, FIADD m32: 113
;   7  FLD m32, FADD m32, FCOMP m32, FADD m32 of the next register: the compare result
; Status port E0: 01 pass, FF fail with the case number in the data port E4.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

%macro EXPECT 1             ; FISTP of ST0 must give this integer
    fistp dword [res]
    cmp dword [res], %1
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
    fninit

    mov bx, 1
    fld1
    fmul dword [f3]
    fadd dword [f10]
    fadd dword [f100]
    EXPECT 113

    mov bx, 2
    fld1
    fmul dword [f3]
    fmul dword [f10]
    fsub dword [f100]
    fadd dword [f1000]
    EXPECT 930

    mov bx, 3
    fld dword [f3]
    fld dword [f10]
    fld dword [f100]
    EXPECT 100
    EXPECT 10
    EXPECT 3

    mov bx, 4
    fld dword [f100]
    fsqrt
    fmul dword [f3]
    fadd dword [f10]
    fsub dword [f1000]
    fadd dword [f100]
    EXPECT -860

    mov bx, 5
    fld1
    fmul qword [d3]
    fadd qword [d10]
    fadd qword [d100]
    EXPECT 113

    mov bx, 6
    fild dword [i1]
    fimul dword [i3]
    fiadd dword [i10]
    fiadd dword [i100]
    EXPECT 113

    mov bx, 7
    fld dword [f1000]
    fld dword [f3]
    fadd dword [f10]
    fcomp dword [f100]
    fadd dword [f10]
    fnstsw ax
    and ax, 0x4500
    cmp ax, 0x0100
    jne fail
    EXPECT 1010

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

align 8
d3      dq 3.0
d10     dq 10.0
d100    dq 100.0
f3      dd 3.0
f10     dd 10.0
f100    dd 100.0
f1000   dd 1000.0
i1      dd 1
i3      dd 3
i10     dd 10
i100    dd 100
res     dd 0
