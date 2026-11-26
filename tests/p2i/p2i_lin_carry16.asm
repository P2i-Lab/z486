; P2i Lab: real-mode 16-bit accesses whose offset plus the low half of the segment base carries
; into bit 16 (lin_cy16 = 1 in address_unit.sv, the one-chain linear address): DS = CS + 123h, so
; the base's low half is 1230h (the bench loads CS with a base whose low half is 0); [bx] at
; BX = F000h..FF00h, [bx+si] and [es:bx+2] give base16 + offset >= 10000h. Reads only.
; The two broken versions of that change that only differ when lin_cy16 = 1 (no +1 on the high
; half, the low chain without the base) make "P2I LINFUSE MISMATCH" fire here; random programs
; never reach the case (their segment bases have a zero low half). Status port E0 = 01 at the end.

BITS 16
org 0

STATUS_PORT equ 0xE0

start:
    cli
    cld
    mov ax, cs
    mov ss, ax
    mov sp, 0x7F0
    add ax, 0x123
    mov ds, ax
    mov es, ax
    mov cx, 16
    mov bx, 0xF000
    mov si, 0x0E00
.l:
    mov al, [bx]
    mov dx, [bx+si]
    mov ax, [es:bx+2]
    add bx, 0x100
    loop .l
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $
