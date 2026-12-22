; P2i Lab: a stack instruction whose memory operand is itself in SS (PUSH, POP, CALL and JMP through [EBP + n], [BP + n], [ESP + n]), aligned
; and across two dwords, on a 32-bit and on a 16-bit stack, from 32-bit code and from 16-bit code: the operand's address and the stack
; pointer each have their own size ("P2I EFFPRE" in segmentation_unit.sv). Port E4: the values popped and the stack pointers.
; +p2i_effpre_break=2 must fail here. Status port E0: 01 pass.

BITS 32
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SEL_CODE32  equ 0x08
SEL_DATA32  equ 0x10
SEL_SS16    equ 0x18
SEL_CODE16  equ 0x20
TOP         equ 0x3000
VARS        equ 0x2800

%macro OUTD 1
    mov eax, %1
    out DATA_PORT, eax
%endmacro
%macro BODY 0
    mov ebp, VARS
    mov dword [ds:VARS], 0x11223344
    mov dword [ds:VARS + 4], 0x55667788
    mov dword [ds:VARS + 8], 0x99AABBCC
    mov dword [ds:VARS + 12], 0
    mov dword [ds:VARS + 16], 0
    push dword [ebp]
    push dword [ebp + 1]
    push dword [ebp + 3]
    push word [ebp + 3]
    push word [ebp + 6]
    push dword [bp + 4]
    push dword [bp + 5]
    OUTD esp
    pop ebx
    OUTD ebx
    pop dword [ebp + 12]
    OUTD [ds:VARS + 12]
    pop word [ebp + 13]
    OUTD [ds:VARS + 12]
    pop word [ebp + 15]
    OUTD [ds:VARS + 12]
    OUTD [ds:VARS + 16]
    pop dword [bp + 14]
    OUTD [ds:VARS + 12]
    OUTD [ds:VARS + 16]
    pop dword [ebp + 12]
    OUTD [ds:VARS + 12]
    pop dword [ss:eax * 0 + VARS + 13]
    OUTD [ds:VARS + 12]
    OUTD [ds:VARS + 16]
    OUTD esp
    movzx esp, sp                           ; a 32-bit address takes the whole ESP
    push dword 0x0BADF00D
    push dword [esp]
    push dword [esp + 1]
    pop dword [esp + 4]
    OUTD [ss:esp]
    OUTD [ss:esp + 4]
    pop eax
    pop eax
    OUTD esp
%endmacro

start:
    cli
    lgdt [cs:gdt_desc]
    mov ax, SEL_DATA32
    mov ds, ax
    mov ss, ax
    mov esp, TOP
    BODY                                    ; 32-bit code, 32-bit stack
    mov dword [ds:VARS], near1
    mov dword [ds:VARS + 5], near1
    call dword [ebp]
    call dword [ebp + 5]
    mov dword [ds:VARS + 12], far1
    mov word [ds:VARS + 16], SEL_CODE32
    call far [ebp + 12]
    OUTD esp
    mov ax, SEL_SS16
    mov ss, ax
    mov esp, 0xABCD0000 + TOP               ; the upper half stands on a 16-bit stack
    BODY                                    ; 32-bit code, 16-bit stack
    mov dword [ds:VARS], near1
    mov dword [ds:VARS + 5], near1
    call dword [ebp]
    call dword [ebp + 5]
    mov dword [ds:VARS + 12], far1
    mov word [ds:VARS + 16], SEL_CODE32
    call far [ebp + 12]
    OUTD esp
    jmp SEL_CODE16:code16
near1:
    OUTD esp
    ret
far1:
    OUTD esp
    retf
BITS 16
code16:
    mov ax, SEL_DATA32
    mov ss, ax
    mov esp, TOP
    BODY                                    ; 16-bit code, 32-bit stack
    mov ax, SEL_SS16
    mov ss, ax
    mov esp, 0x12340000 + TOP
    BODY                                    ; 16-bit code, 16-bit stack
    mov al, 1
    out STATUS_PORT, al
    hlt

align 8
gdt_start:
    dq 0
    dq 0x00CF9A010000FFFF                   ; code, base 10000h
    dq 0x00CF92010000FFFF                   ; data, base 10000h
    dq 0x000092010000FFFF                   ; data, base 10000h, 16-bit stack, limit FFFFh
    dq 0x00009A010000FFFF                   ; code, base 10000h, 16-bit, limit FFFFh
gdt_end:
gdt_desc:
    dw gdt_end - gdt_start - 1
    dd 0x10000 + gdt_start
