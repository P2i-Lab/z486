; P2i Lab: cycles of the common x87 instructions on z486 (pacer statistics, +pace_observe).
; Each instruction runs 32 times, followed by FWAIT and a one-byte tag instruction: the
; statistics row of the ESC opcode gives the cycles the CPU spends on the instruction, the
; row of FWAIT (9B, one row per tag: the byte after FWAIT is its ModR/M for the table) the
; cycles until the FPU has finished. A restore instruction, when needed, keeps the stack
; depth; its FWAIT is followed by LOOP (row "9B reg /4").
; Assemble with -DPART=1 or -DPART=2. Status port E0 = 01 at the end.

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
    BENCH T1,  {fld qword [m64]},   {fstp st0}
    BENCH T2,  {fadd dword [m32]},  none
    BENCH T3,  {fmul dword [m32]},  none
    BENCH T4,  {fadd st0, st1},     none
    BENCH T5,  {fmul st0, st1},     none
    BENCH T6,  {fstp dword [dst]},  {fld1}
    BENCH T7,  {fstp qword [dst]},  {fld1}
    BENCH T8,  {fxch st1},          none
    BENCH T9,  {fild word [m16]},   {fstp st0}
    BENCH T10, {fistp dword [dst]}, {fld1}
%else
    BENCH T0,  {fdiv st0, st1},     none
    BENCH T1,  {fsqrt},             none
    BENCH T2,  {fcom st1},          none
    BENCH T3,  {fnstsw ax},         none
    BENCH T4,  {fld st0},           {fstp st0}
    BENCH T5,  {fmul qword [m64]},  none
    BENCH T6,  {fadd qword [m64]},  none
    BENCH T7,  {fld tword [m80]},   {fstp st0}
    BENCH T8,  {fstp tword [dst]},  {fld1}
    BENCH T9,  {faddp st1},         {fld1}
    BENCH T10, {fsub dword [m32]},  none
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
