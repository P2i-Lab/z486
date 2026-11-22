; P2i Lab: one x87 instruction per run (-DPART=1..16), each followed by FWAIT, a one-byte
; instruction and LOOP, 32 times: with the pacer on (+pace_rate=51401), the period of the loop
; is the instruction's Intel486 duration plus 10 clocks (FWAIT 2, INC 1, LOOP 7), or plus 12
; and the restore instruction's duration when there is one. Layout as p2i_x87_bench.asm.

BITS 16
org 0

STATUS_PORT equ 0xE0

%macro BENCH 3              ; tag byte, instruction, restore instruction or none
    mov cx, 32
%%l:
    %2
    fwait
    db %1
%ifnidn %3, none
    %3
    fwait
%endif
    loop %%l
%endmacro

%define T0  0x40            ; inc ax   9B mem /0
%define T1  0x48            ; dec ax   9B mem /1
%define T2  0x90            ; nop      9B mem /2
%define T3  0x98            ; cbw      9B mem /3
%define T4  0x27            ; daa      9B mem /4
%define T5  0x2F            ; das      9B mem /5
%define T6  0x37            ; aaa      9B mem /6
%define T7  0x3F            ; aas      9B mem /7
%define T8  0xD7            ; xlat     9B reg /2
%define T9  0xF5            ; cmc      9B reg /6
%define T10 0xF8            ; clc      9B reg /7

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7F0
    mov bx, tbl
    fninit
    fld1
    fld1                    ; ST0 = ST1 = 1.0

%if PART == 1
    BENCH T0,  {fld dword [m32]},   {fstp st0}
%elif PART == 2
    BENCH T0,  {fld qword [m64]},   {fstp st0}
%elif PART == 3
    BENCH T0,  {fstp dword [dst]},  {fld1}
%elif PART == 4
    BENCH T0,  {fstp qword [dst]},  {fld1}
%elif PART == 5
    BENCH T0,  {fadd qword [m64]},  none
%elif PART == 6
    BENCH T0,  {fild dword [m32]},  {fstp st0}
%elif PART == 7
    BENCH T0,  {fcom st1},          none
%elif PART == 8
    BENCH T0,  {fnstsw ax},         none
%elif PART == 9
    BENCH T0,  {fadd st0, st1},     none
%elif PART == 10
    BENCH T0,  {fadd dword [m32]},  none
%elif PART == 11
    BENCH T0,  {fmul dword [m32]},  none
%elif PART == 12
    BENCH T0,  {fmul st0, st1},     none
%elif PART == 13
    BENCH T0,  {fxch st1},          none
%elif PART == 14
    BENCH T0,  {fild word [m16]},   {fstp st0}
%elif PART == 15
    BENCH T0,  {fiadd dword [m32]}, none
%elif PART == 16
    BENCH T0,  {fmul qword [m64]},  none
%endif
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

align 4
m32     dd 1.0
m64     dq 1.0
m80     dq 0x8000000000000000
        dw 0x3FFF
m16     dw 5
align 4
dst     times 12 db 0
tbl     times 256 db 0
