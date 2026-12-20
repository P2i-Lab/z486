; p2i_x87_spz.asm - P2i Lab (fcvx, the Fast core): a zero in memory (m32 or m64, of either sign) against a register value: zeros, ordinary
; numbers and numbers far below an m32's smallest, whose exponents lie below what the zero's field gives once it is moved to the
; registers' form. FADD, FSUB, FSUBR, FMUL, FDIVR and FCOM, each behind the load of the register value; a divide keeps the x87 busy in the
; third part. All of it with the 64-bit, the 24-bit (the core's fast unit), the 53-bit and again the 24-bit precision, with another rounding
; each time. Each result (10 bytes) and the status word go to port E4; in simulation the core compares them with its exact unit too.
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
    jmp main
send:                                   ; the register, the status word
    fnstsw [sw]
    fstp tword [res]
    mov eax, [res]
    out DATA_PORT, eax
    mov eax, [res + 4]
    out DATA_PORT, eax
    movzx eax, word [res + 8]
    out DATA_PORT, eax
    movzx eax, word [sw]
    and eax, 0x7F3F
    out DATA_PORT, eax
    ret
; OP instruction: with each register value (SI) and each zero (BX, DI)
%macro OP 2
    mov si, regs
%%r:
    fninit
    fldcw [bp]
    fld tword [si]
    mov bx, %2
    nop
    nop
    %1 [bx]
    call send
    fninit
    fldcw [bp]
    fld tword [si]
    mov bx, %2 + 8
    %1 [bx]
    call send
    fninit
    fldcw [bp]
    fld1
    fld tword [si]
    fxch st1
    fdiv st0, st0
    fxch st1
    mov bx, %2
    %1 [bx]
    call send
    add si, 10
    cmp si, regs_end
    jb %%r
%endmacro
main:
    mov bp, cws
next_cw:
    OP fadd dword, z32
    OP fsub dword, z32
    OP fsubr dword, z32
    OP fmul dword, z32
    OP fdivr dword, z32
    OP fcom dword, z32
    OP fadd qword, z64
    OP fsub qword, z64
    OP fsubr qword, z64
    OP fmul qword, z64
    OP fdivr qword, z64
    OP fcom qword, z64
    OP fadd dword, n32
    OP fsubr dword, n32
    OP fadd qword, n64
    add bp, 2
    cmp bp, cws_end
    jb near next_cw
    mov al, 1
    out STATUS_PORT, al
    hlt
    jmp $
align 8
z32: dd 0x00000000, 0, 0x80000000, 0
z64: dq 0x0000000000000000, 0x8000000000000000
n32: dd 0x00800000, 0, 0x3F800000, 0    ; the smallest normal number, 1
n64: dq 0x0010000000000000, 0x3FF0000000000000
res: dq 0
     dq 0
sw:  dw 0
cws: dw 0x037F, 0x007F, 0x067F, 0x0C7F
cws_end:
align 4
regs:                                   ; significand, sign and exponent
    dq 0x0000000000000000
    dw 0x0000                           ; 0
    dq 0x0000000000000000
    dw 0x8000                           ; -0
    dq 0x8000000000000000
    dw 0x3FFF                           ; 1
    dq 0xC000000000000000
    dw 0xBFFE                           ; -0.75
    dq 0x8000000000000000
    dw 0x3F81                           ; 2^-126
    dq 0xA000000000000000
    dw 0x3F7F                           ; just below what the zero's field gives
    dq 0xFFFFFF0000000000
    dw 0x3F60
    dq 0x9ABCDE0000000000
    dw 0xBF00                           ; 2^-255
    dq 0x8000010000000000
    dw 0x3C10                           ; 2^-1007
    dq 0xFFFFFF0000000000
    dw 0x1000
    dq 0x8000000000000000
    dw 0x0001                           ; the smallest normal exponent
    dq 0xFFFFFF0000000000
    dw 0x7FFE                           ; the largest
regs_end:
