; P2i Lab: a 16-bit stack whose limit is below 16 bytes: there is no room in it for a direct POP or RET, whatever SP is ("P2I ROOMQ" in
; z486.sv compares the core's early answer with the limit, every clock). SS takes such a descriptor, some instructions run, SS and ESP get
; the normal stack again, which must work. 32-bit protected mode, ring 0. +p2i_roomq_break=5 must fail here.
; Status port E0: 01 pass, FF fail.

BITS 32
org 0
STATUS_PORT equ 0xE0
SEL_DATA0   equ 0x10
SEL_SMALL   equ 0x18
SEL_SMALL0  equ 0x20
STACK_TOP   equ 0x3000

start:
    cli
    lgdt [cs:gdt_desc]
    mov ax, SEL_DATA0
    mov ds, ax
    mov ss, ax
    mov esp, STACK_TOP
    push dword 0x12345678
    mov bx, SEL_SMALL
    mov dx, SEL_SMALL0
    mov ss, bx                          ; limit 0Eh
    mov ecx, 20
.a: dec ecx
    jnz .a
    mov ss, dx                          ; limit 0
    mov ecx, 20
.b: dec ecx
    jnz .b
    mov ss, ax
    pop esi
    cmp esi, 0x12345678
    jne .bad
    push ecx
    call near .sub
    pop ecx
    cmp esp, STACK_TOP
    jne .bad
    mov al, 1
    out STATUS_PORT, al
    hlt
.bad:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
.sub:
    ret

align 8
gdt_start:
    dq 0
    dq 0x00CF9A010000FFFF               ; code, base 10000h
    dq 0x00CF92010000FFFF               ; data, base 10000h
    dq 0x000092010000000E               ; data, base 10000h, 16-bit stack, limit 0Eh
    dq 0x0000920100000000               ; the same, limit 0
gdt_end:
gdt_desc:
    dw gdt_end - gdt_start - 1
    dd 0x10000 + gdt_start
