; p2i_x87_dl16.asm - P2i Lab (dl, the Fast core): x87 instructions with an m32 operand in 16-bit code (real mode), each followed by several
; kinds of instructions: the operand in the data cache, across two double words, two lines, the end of the 64 KB segment (interrupt 13, or
; 12 through BP: the handler moves the address register to a good place, the instruction restarts), in a line that the cache does not
; hold; the addressing forms of 16-bit code, the operand-size prefix, the registers of the address loaded just before.
; The words sent to port E4 must be those of the core without the change. Status E0: 01 at the end.
BITS 16
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
DSEG        equ 0x2000                 ; data, 64 KB
VALS        equ 0x0000
STO         equ 0x0100
CWV         equ 0x0140
RES         equ 0x0200
FCNT        equ 0x0300
FEIP        equ 0x0304
COLDP       equ 0x0308
CASENO      equ 0x030C
COLD        equ 0x4000
COLD_END    equ 0xF000

start:
    cli
    cld
    xor ax, ax
    mov ds, ax
    mov word [12 * 4], flt
    mov [12 * 4 + 2], cs
    mov word [13 * 4], flt
    mov [13 * 4 + 2], cs
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xF000
    mov ax, DSEG
    mov es, ax
    push cs
    pop ds
    mov si, ival
    mov di, VALS
    mov cx, 32
    rep movsd
    mov ax, DSEG
    mov ds, ax
    mov di, COLD
f1: movzx eax, di
    imul eax, eax, 0x00010503
    and eax, 0x00FFFFFF
    or eax, 0x3F000000
    mov [di], eax
    add di, 4
    cmp di, COLD_END
    jb f1
    mov di, 0xFFE0                      ; the end of the segment, and of the stack's segment too
f2: movzx eax, di
    imul eax, eax, 0x01010503
    and eax, 0x00FFFFFF
    or eax, 0x3F000000
    mov [di], eax
    mov [ss:di], eax
    xor eax, 0x80000000
    mov bx, di
    sub bx, 0xFFE0
    mov [ss:bx + 0x400], eax
    add di, 4
    jnz f2
    mov word [COLDP], COLD
    mov word [CWV], 0x027F
    mov dword [CASENO], 0
    jmp cases

flt:                                    ; the fault of an operand past 0FFFFh: count, IP, a good address
    push ax
    push bp
    mov bp, sp
    mov ax, [bp + 4]
    pop bp
    inc dword [cs:hcnt]
    mov [cs:hip], ax
    fnstenv [cs:henv]
    pop ax
    mov di, 0x0404
    mov bx, 0x0404
    or si, si
    jz .s
    mov si, 0x0404
.s: iret
align 4
hcnt: dd 0
hip:  dd 0
henv: times 14 db 0
align 4
ival:
    dd 0x3F800000, 0x40490FDB, 0xC0200000, 0x3E99999A, 0x41200000, 0xBF19999A, 0x42C80000, 0x3DCCCCCD
    dd 0x40000000, 0x40400000, 0xC0800000, 0x3F000000, 0x41700000, 0x00000007, 0xFFFFFF9C, 0x00012345
    dd 0x00000001, 0x807FFFFF, 0x7F800000, 0xFF800000, 0x7FC01234, 0x7F800001, 0x00000000, 0x80000000
    dd 0x7F7FFFFF, 0x00800000, 0x5F000000, 0xDF000001, 0x4B800001, 0x33800000, 0x3F7FFFFF, 0xC2F00000

setup:                                  ; CX = the turn: DI, BX, BP, SI
    fninit
    fld dword [VALS + 0x20]
    fld dword [VALS + 0x24]
    fld dword [VALS + 0x28]
    fld dword [VALS + 0x2C]
    mov eax, 0x5A5A5A5A
    mov [STO], eax
    mov [STO + 4], eax
    mov [STO + 8], eax
    xor eax, eax
    mov [cs:hcnt], eax
    mov [cs:hip], eax
    mov [cs:henv], eax
    mov [cs:henv + 4], eax
    mov [cs:henv + 8], eax
    mov [cs:henv + 12], ax
    xor si, si
    xor bp, bp
    mov di, VALS + 4
    cmp cx, 6
    je .d
    mov di, VALS + 7
    cmp cx, 5
    je .d
    mov di, VALS + 14
    cmp cx, 4
    je .d
    mov di, 0xFFFE
    cmp cx, 3
    je .d
    mov di, 0xFFFC                      ; the last double word fits
    cmp cx, 2
    je .d
    mov di, [COLDP]
    add word [COLDP], 20
.d: mov bx, di
    mov edx, 0x13579BDF
    mov eax, edx
    ret

report:
    mov [RES + 100], eax
    fnsave [RES]
    mov eax, [STO]
    mov [RES + 104], eax
    mov eax, [STO + 4]
    mov [RES + 108], eax
    mov eax, [STO + 8]
    mov [RES + 112], eax
    mov eax, [cs:hcnt]
    mov [RES + 116], eax
    mov eax, [cs:hip]
    mov [RES + 120], eax
    mov eax, [cs:henv]
    mov [RES + 124], eax
    mov eax, [cs:henv + 4]
    mov [RES + 128], eax
    mov eax, [cs:henv + 8]
    mov [RES + 132], eax
    mov ax, [cs:henv + 12]
    mov [RES + 136], ax
    mov word [RES + 138], 0
    mov [RES + 140], di
    mov [RES + 142], bx
    mov word [RES + 94], 0
    mov dword [RES + 96], 0
%ifdef RAW
    cmp dword [CASENO], RAW
    jne .noraw
    xor si, si
.raw:
    mov eax, [RES + si]
    out DATA_PORT, eax
    add si, 4
    cmp si, 144
    jb .raw
.noraw:
%endif
    xor si, si
    xor eax, eax
.h: rol eax, 5
    xor eax, [RES + si]
    add eax, 0x1E3779B9
    add si, 4
    cmp si, 144
    jb .h
    out DATA_PORT, eax
    ret

%macro CASE 2
    inc dword [CASENO]
    mov cx, 6
%%l:
    call setup
    mov edx, eax
    nop
    mov eax, edx
    %1
    %2
    call report
    dec cx
    jnz %%l
%endmacro
%macro PP 0
    push dx
    pop ax
%endmacro
%macro MA 0
    fxch st1
    fmul dword [VALS + 8]
    faddp st1, st0
%endmacro
%macro LDDI1 0
    mov si, di
    fld dword [si]
%endmacro
%macro LDDI2 0
    mov [STO + 16], di
    mov si, [STO + 16]
    fadd dword [si]
%endmacro
%macro ALLAFTER 1
    CASE {%1}, {fxch st1}
    CASE {%1}, {fchs}
    CASE {%1}, {fadd st0, st2}
    CASE {%1}, {fmul dword [VALS + 8]}
    CASE {%1}, {fld dword [di]}
    CASE {%1}, {fild dword [VALS + 0x34]}
    CASE {%1}, {fstp dword [STO]}
    CASE {%1}, {fstp qword [STO]}
    CASE {%1}, {fstp tword [STO]}
    CASE {%1}, {fnstsw ax}
    CASE {%1}, {fldcw [CWV]}
    CASE {%1}, {fwait}
    CASE {%1}, {mov eax, [VALS]}
    CASE {%1}, {add ax, dx}
    CASE {%1}, {PP}
    CASE {%1}, {MA}
%endmacro
cases:
    ALLAFTER {fld dword [di]}
    ALLAFTER {fmul dword [bx + si]}
    ALLAFTER {fiadd dword [bp + di]}
    ALLAFTER {o32 fild dword [di + 0]}
    ALLAFTER {fcomp dword [edi]}
    ALLAFTER {LDDI1}
    ALLAFTER {LDDI2}
    mov eax, [CASENO]
    out DATA_PORT, eax
    mov al, 1
    out STATUS_PORT, al
    hlt
    jmp $
