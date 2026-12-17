; p2i_x87cls.asm (P2i Lab): the classes of an x87 instruction's operands.
;
; 28 forms (FADD FSUB FSUBR FMUL FDIV FDIVR FCOM FLD with an m32, the same with an m64, twelve with two registers), each with 16 values
; in ST(0) and 16 operands: zeros, ordinary numbers, the smallest and the largest, denormals (one with its high bits set, one with its
; low bits), a pseudo-denormal, infinities, quiet and signalling NaNs, an unnormal, a pseudo-infinity. Every exception is masked. Behind
; each one the status word, FTST (its operand, 0, behind one whose low bits are set), the status word again, and ST(0) as an m80.
; Port E4: one checksum a form (28 words). Status port E0: 01.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB       equ 0x00010000              ; this program's base
RES         equ 0x00030000
NFORM       equ (formend - forms) / 4

start:
    mov esp, 0x0004F000
    cld
    mov eax, cr0
    or eax, 0x22                        ; CR0.NE and MP
    mov cr0, eax
    xor ebx, ebx                        ; the form
.form:
    mov ebp, 0x12345678                 ; its checksum
    xor esi, esi                        ; ST(0)'s number * 16
.x:
    xor edi, edi                        ; the operand's number * 4
.y:
    fninit
    fld tword [CODEB + v80 + esi]
    call [CODEB + forms + ebx * 4]
    fnstsw ax
    mov edx, eax
    shl edx, 16
    ftst
    fnstsw ax
    mov dx, ax
    rol ebp, 1
    add ebp, edx
    fstp tword [RES]
    rol ebp, 1
    add ebp, [RES]
    rol ebp, 1
    add ebp, [RES + 4]
    movzx ecx, word [RES + 8]
    rol ebp, 1
    add ebp, ecx
    add edi, 4
    cmp edi, 64
    jb .y
    add esi, 16
    cmp esi, 256
    jb .x
    mov eax, ebp
    out DATA_PORT, eax
    inc ebx
    cmp ebx, NFORM
    jb .form
    mov al, 0x01
    out STATUS_PORT, al
    hlt

%macro MEMF 1
%%a: %1 dword [CODEB + v32 + edi]
    ret
%%b: %1 qword [CODEB + v64 + edi * 2]
    ret
[SECTION .data]
    dd %%a, %%b
__SECT__
%endmacro
%macro REGF 2+
%%a:
    fld tword [CODEB + v80 + edi * 4]
    fxch st1                            ; ST(0) the value, ST(1) the operand
    %1 %2
    ret
[SECTION .data]
    dd %%a
__SECT__
%endmacro

[SECTION .data]
align 16
forms:
__SECT__
    MEMF fadd
    MEMF fsub
    MEMF fsubr
    MEMF fmul
    MEMF fdiv
    MEMF fdivr
    MEMF fcom
    MEMF fld
    REGF fadd, st0, st1
    REGF fsub, st0, st1
    REGF fsubr, st0, st1
    REGF fmul, st0, st1
    REGF fdiv, st0, st1
    REGF fdivr, st0, st1
    REGF fsubp, st1, st0
    REGF fsubrp, st1, st0
    REGF fdivp, st1, st0
    REGF fdivrp, st1, st0
    REGF fcom, st1
    REGF fucom, st1

[SECTION .data]
formend:
align 16
%macro V80 3
    dd %3, %2
    dw %1, 0, 0, 0
%endmacro
v80:
    V80 0x0000, 0x00000000, 0x00000000
    V80 0x8000, 0x00000000, 0x00000000
    V80 0x3FFF, 0x80000000, 0x00000000
    V80 0xBFFF, 0xC0000000, 0x00000000
    V80 0x4003, 0xA5A5A5A5, 0xA5A5A5A5
    V80 0xBFF0, 0xFEDCBA98, 0x76543211
    V80 0x0001, 0x80000000, 0x00000001
    V80 0x0000, 0x00000000, 0x00012345  ; a denormal
    V80 0x0000, 0x80000000, 0x00000000  ; a pseudo-denormal
    V80 0x7FFF, 0x80000000, 0x00000000  ; the infinities
    V80 0xFFFF, 0x80000000, 0x00000000
    V80 0x7FFF, 0xC0000000, 0x00000001  ; a quiet NaN
    V80 0xFFFF, 0x80000000, 0x00010000  ; a signalling one
    V80 0x4000, 0x40000000, 0x00000000  ; an unnormal
    V80 0x7FFE, 0xFFFFFFFF, 0xFFFFFFFF
    V80 0x7FFF, 0x00000000, 0x00000000  ; a pseudo-infinity
v32:
    dd 0x00000000, 0x80000000, 0x3F800000, 0xBFC00000, 0x42280001, 0xC1234567, 0x00800000, 0x00000001
    dd 0x00400000, 0x80700000, 0x7F800000, 0xFF800000, 0x7FC00001, 0x7FA00000, 0xFF800001, 0x7F7FFFFF
%macro V64 2
    dd %2, %1
%endmacro
v64:
    V64 0x00000000, 0x00000000
    V64 0x80000000, 0x00000000
    V64 0x3FF00000, 0x00000000
    V64 0xBFF80000, 0x00000000
    V64 0x40445A5A, 0x5A5A5A5A
    V64 0xC1234567, 0x89ABCDEF
    V64 0x00100000, 0x00000000
    V64 0x00000000, 0x00000001
    V64 0x00080000, 0x00000000
    V64 0x800E0000, 0x00000000
    V64 0x7FF00000, 0x00000000
    V64 0xFFF00000, 0x00000000
    V64 0x7FF80000, 0x00000001
    V64 0x7FF40000, 0x00000000
    V64 0xFFF00000, 0x00000001
    V64 0x7FEFFFFF, 0xFFFFFFFF
