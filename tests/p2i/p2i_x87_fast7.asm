; P2i Lab: FSTP m80 and FLD m80 on their direct paths (fast paths, step 7). 16-bit real-mode
; code.
;   1-4  FSTP m80 of pi at four alignments: the 10 bytes written, the bytes around untouched,
;        no flag, the pop
;   5    FSTP m80 at offset FFF8h (#GP: the last bytes cross the segment limit): nothing
;        written, no pop; at FFF6h (the last ten bytes of the segment): no fault
;   6    FSTP m80 of an empty register at FFF8h (#GP): no IE; then valid: IE and SF, the
;        indefinite, TOP moved by the pop
;   7    FSTP m80 right behind FSQRT
;   8-11 FLD m80 at four alignments, FSTP m80 back: the same ten bytes
;   12   FLD m80 at FFF8h: #GP, nothing pushed; at FFF6h: no fault, the value
;   13   FLD m80 of a pseudo-denormal and of an unnormal: the bytes come back unchanged
;        (FLD m80 and FSTP m80 raise nothing and convert nothing)
;   14   FLD m80 right behind FSQRT, then FADDP: the order of the commands
;   15   FLD m80 of an operand never accessed before, across two cache lines: its second
;        read waits for the memory (the third read must not start in that word)
; Then 32 x FLD m80 / FSTP m80 for the pacer statistics.
; Status port E0: 01 pass, FF fail with the case number in the data port E4.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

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

%macro FILL 0               ; buf = 5Ah x 32
    mov di, buf
    mov cx, 16
    mov ax, 0x5A5A
    rep stosw
%endmacro

%macro CMP10 2              ; ten bytes at %1 against ten bytes at %2
    mov si, %1
    mov di, %2
    mov cx, 5
    repe cmpsw
    jne fail
%endmacro

%macro STCHK 2              ; buffer offset, case
    mov bx, %2
    FILL
    fldpi
    fnclex
    fstp tword [buf + %1]
    FLAGS_TOP 0x0000, 0
    CMP10 pi80, buf + %1
    cmp byte [buf + %1 - 1], 0x5A
    jne fail
    cmp byte [buf + %1 + 10], 0x5A
    jne fail
%endmacro

%macro LDCHK 2              ; buffer offset, case
    mov bx, %2
    FILL
    mov si, pat80
    mov di, buf + %1
    mov cx, 5
    rep movsw
    fld tword [buf + %1]
    FLAGS_TOP 0x0000, 7
    fstp tword [buf + 16]
    FLAGS_TOP 0x0000, 0
    CMP10 pat80, buf + 16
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

    STCHK 4, 1
    STCHK 5, 2
    STCHK 6, 3
    STCHK 7, 4

    ; 5: the limit
    mov bx, 5
    mov si, 0xFFF6
    mov di, si
    mov cx, 5
    mov ax, 0x5A5A
    rep stosw
    fldpi
    fnclex
    mov byte [gp_seen], 0
    mov si, 0xFFF8
    fstp tword [si]             ; DB 3C: two bytes, skipped by the handler
    cmp byte [gp_seen], 1
    jne fail
    FLAGS_TOP 0x0000, 7
    cmp word [0xFFF8], 0x5A5A
    jne fail
    cmp word [0xFFFE], 0x5A5A
    jne fail
    mov byte [gp_seen], 0
    mov si, 0xFFF6
    fstp tword [si]
    cmp byte [gp_seen], 0
    jne fail
    FLAGS_TOP 0x0000, 0
    CMP10 pi80, 0xFFF6

    ; 6: an empty register
    mov bx, 6
    fninit
    mov byte [gp_seen], 0
    mov si, 0xFFF8
    fstp tword [si]
    cmp byte [gp_seen], 1
    jne fail
    FLAGS_TOP 0x0000, 0
    fstp tword [buf]
    FLAGS_TOP 0x0041, 1
    CMP10 indef80, buf
    fninit

    ; 7: behind a long instruction
    mov bx, 7
    fld qword [four]
    fsqrt
    fstp tword [buf]
    FLAGS_TOP 0x0000, 0
    CMP10 two80, buf

    LDCHK 4, 8
    LDCHK 5, 9
    LDCHK 6, 10
    LDCHK 7, 11

    ; 12: the limit, load
    mov bx, 12
    mov si, pat80
    mov di, 0xFFF6
    mov cx, 5
    rep movsw
    mov byte [gp_seen], 0
    mov si, 0xFFF8
    fld tword [si]              ; DB 2C: two bytes
    cmp byte [gp_seen], 1
    jne fail
    FLAGS_TOP 0x0000, 0
    mov byte [gp_seen], 0
    mov si, 0xFFF6
    fld tword [si]
    cmp byte [gp_seen], 0
    jne fail
    FLAGS_TOP 0x0000, 7
    fstp tword [buf]
    CMP10 pat80, buf

    ; 13: no conversion
    mov bx, 13
    fld tword [pden80]
    fstp tword [buf]
    FLAGS_TOP 0x0000, 0
    CMP10 pden80, buf
    fld tword [unn80]
    fstp tword [buf]
    FLAGS_TOP 0x0000, 0
    CMP10 unn80, buf

    ; 14: behind a long instruction
    mov bx, 14
    fld qword [four]
    fsqrt
    fld tword [two80]
    faddp st1, st0
    fstp tword [buf]
    FLAGS_TOP 0x0000, 0
    CMP10 four80, buf

    ; 15: an operand never accessed before, across two cache lines (the second read waits)
    mov bx, 15
    fld tword [cold80]
    fstp tword [buf]
    FLAGS_TOP 0x0000, 0
    CMP10 cold80, buf

    mov bx, 16
    mov cx, 32
l1: fld tword [pat80]
    fstp tword [buf]
    loop l1
    CMP10 pat80, buf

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
four    dq 4.0
pi80    dw 0xC235, 0x2168, 0xDAA2, 0xC90F, 0x4000
pat80   dw 0x1357, 0x9BDF, 0x2468, 0xACE1, 0x3FFE
two80   dw 0x0000, 0x0000, 0x0000, 0x8000, 0x4000
four80  dw 0x0000, 0x0000, 0x0000, 0x8000, 0x4001
indef80 dw 0x0000, 0x0000, 0x0000, 0xC000, 0xFFFF
pden80  dw 0x0001, 0x0000, 0x0000, 0x8000, 0x0000
unn80   dw 0x0001, 0x0000, 0x0000, 0x4000, 0x3FFF
gp_seen db 0
align 8
buf     times 32 db 0
; an operand that nothing reads or writes before case 15, at the end of a cache line
        times 0x1F0C - ($ - $$) db 0
cold80  dw 0x89AB, 0x4567, 0x0123, 0xFEDC, 0x4002
