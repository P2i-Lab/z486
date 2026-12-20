; p2i_x87_xabs0.asm - P2i Lab (xabs0, the Fast core): an FXCH right behind an arithmetic instruction, done while that one reads its
; operands: register forms that pop or not, operands in memory (normal, denormal, infinite, NaN), every ST(i) of the FXCH, the x87 stack
; with three, six or eight values (an FXCH with an empty register, an operation with one), then a second FXCH, and a store or another
; operation that reads the exchanged registers. A divide before them keeps the x87 busy, so that each command waits behind the one before.
; The whole x87 state (FNSAVE) of each case goes into one word, sent to port E4: they must be those of the core without the change.
BITS 16
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0xFF00
    jmp cases

setup:                                  ; BP = the number of values on the x87 stack
    fninit
    mov bx, vals
    mov cx, bp
.l: fld tword [bx]
    add bx, 16
    dec cx
    jnz .l
    mov bx, [opnd]
    nop
    nop
    ret
report:
    fnsave [res]
    mov word [res + 94], 0
    mov si, res
    xor eax, eax
.h: rol eax, 5
    xor eax, [si]
    add eax, 0x1E3779B9
    add si, 4
    cmp si, res + 108
    jb .h
    rol dword [sum], 1
    xor [sum], eax
%ifdef RAW
    out DATA_PORT, eax
%endif
    ret

; ONE instruction, n: the instruction, then FXCH ST(n) and what reads both registers
%macro ONE 2
    call setup
    fdiv st0, st1
    %1
    fxch st%2
    call report
    call setup
    fdivr st0, st1
    %1
    fxch st%2
    fmul st0, st1
    fxch st1
    fstp qword [sto]
    call report
    call setup
    %1
    fxch st%2
    fxch st1
    call report
%endmacro
%macro OP 1
%%n:
    mov bp, 3
    call %%all
    mov bp, 6
    call %%all
    mov bp, 8
    call %%all
    mov eax, [sum]
    out DATA_PORT, eax
    jmp %%end
%%all:
    ONE {%1}, 1
    ONE {%1}, 2
    ONE {%1}, 3
    ONE {%1}, 4
    ONE {%1}, 7
    ONE {%1}, 0
    ret
%%end:
%endmacro
%macro TWOPOP 0
    faddp st1, st0
    fmulp st1, st0
%endmacro
%macro MIX 0
    fadd dword [vals32]
    fsubp st2, st0
%endmacro
cases:
    OP {fadd st0, st1}
    OP {fadd st0, st2}
    OP {fadd st2, st0}
    OP {fmul st0, st3}
    OP {faddp st1, st0}
    OP {faddp st2, st0}
    OP {fmulp st1, st0}
    OP {fsubp st3, st0}
    OP {fsubrp st2, st0}
    OP {fdivp st1, st0}
    OP {fdivr st0, st2}
    OP {TWOPOP}
    OP {MIX}
    mov word [opnd], vals32
nxt:
    OP {fadd dword [bx]}
    OP {fmul dword [bx]}
    OP {fsubr dword [bx]}
    OP {fdiv dword [bx]}
    add word [opnd], 4
    cmp word [opnd], vals32_end
    jb nxt
    mov word [opnd], vals64
nxt2:
    OP {fadd qword [bx]}
    OP {fmul qword [bx]}
    add word [opnd], 8
    cmp word [opnd], vals64_end
    jb nxt2
    mov al, 1
    out STATUS_PORT, al
    hlt
    jmp $
align 16
sum:    dd 0
opnd:   dw vals32
        dw 0
sto:    dq 0
align 16
vals:
    dt 1.25
    times 6 db 0
    dt -3.5
    times 6 db 0
    dt 7.0
    times 6 db 0
    dt 0.1
    times 6 db 0
    dt 1.0e10
    times 6 db 0
    dt -2.0e-5
    times 6 db 0
    dt 3.14159
    times 6 db 0
    dt 100.0
    times 6 db 0
vals32: dd 0x40490FDB, 0x00000001, 0x807FFFFF, 0x7F800000, 0x7FC01234, 0x7F800001, 0x00000000, 0xBF800000
vals32_end:
vals64: dd 0x54442D18, 0x400921FB, 1, 0, 0xFFFFFFFF, 0x800FFFFF, 1, 0x7FF00000, 0, 0xFFF00000
vals64_end:
align 16
res:    times 112 db 0
