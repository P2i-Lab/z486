; P2i Lab: the direct x87 paths, 16-bit real-mode code.
;   1  FILD m32 (DB /0)             2  FIADD m32 (DA /0)        3  FICOMP m32 (DA /3)
;   4  FSTP m32 in 16-bit code: four bytes written, the next ones untouched
;   5  FISTP m32 in 16-bit code
;   9-10 FLD m32 at offset FFFDh: #GP (the 4 bytes cross the segment limit), nothing loaded
;   11-12 FSTP m32 at offset FFFDh: #GP, nothing popped
; Status port E0: 01 pass, FF fail with the case number in the data port E4.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

%macro FAILIF 2             ; condition, case
    mov bx, %2
    j%1 fail
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x7F0
    xor ax, ax
    mov es, ax
    mov word [es:13*4], gp_handler
    mov [es:13*4 + 2], cs
    fninit

    ; 1
    fild dword [i100000]
    fistp dword [dst]
    cmp word [dst], 0x86A0
    FAILIF ne, 1
    cmp word [dst + 2], 0x0001
    FAILIF ne, 1

    ; 2
    fld1
    fiadd dword [i7]
    fistp word [dst]
    cmp word [dst], 8
    FAILIF ne, 2

    ; 3: 5 compared with 7: below (C0)
    fild word [w5]
    ficomp dword [i7]
    fnstsw ax
    sahf
    FAILIF nb, 3

    ; 4
    mov word [dst], 0x5A5A
    mov word [dst + 2], 0x5A5A
    mov word [dst + 4], 0x5A5A
    fld dword [f15]
    fstp dword [dst]
    cmp word [dst], 0x0000
    FAILIF ne, 4
    cmp word [dst + 2], 0x3FC0
    FAILIF ne, 4
    cmp word [dst + 4], 0x5A5A
    FAILIF ne, 4

    ; 5
    fild dword [i70000]
    fistp dword [dst]
    cmp word [dst], 0x1170
    FAILIF ne, 5
    cmp word [dst + 2], 0x0001
    FAILIF ne, 5

    ; 9-10
    mov byte [gp_seen], 0
    mov si, 0xFFFD
    fld dword [si]              ; D9 04: two bytes, skipped by the handler
    cmp byte [gp_seen], 1
    FAILIF ne, 9
    fnstsw ax
    and ax, 0x3800
    FAILIF nz, 10

    ; 11-12
    fld1
    mov byte [gp_seen], 0
    fstp dword [si]             ; D9 1C: two bytes
    cmp byte [gp_seen], 1
    FAILIF ne, 11
    fnstsw ax
    shr ax, 11
    and ax, 7
    cmp ax, 7
    FAILIF ne, 12

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

gp_handler:
    push bp
    mov bp, sp
    add word [bp + 2], 2        ; skip the two-byte instruction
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

align 4
i100000 dd 100000
i70000  dd 70000
i7      dd 7
f15     dd 1.5
w5      dw 5
gp_seen db 0
align 4
dst     times 8 db 0
env     times 16 db 0
