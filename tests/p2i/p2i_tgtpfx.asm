; p2i_tgtpfx.asm (P2i Lab, 2026-12-24): taken branches, each followed by prefix bytes that never run: the decoder has a prefix in hand while the branch executes.
; Where the target's line comes in the very clock of the branch's flush (40 of 1500 times here), a copy of the decode ROMs has read the target's first
; instruction, and it must have read it without that prefix (romln, prefetch.sv and decoder.sv). 120 blocks, five turns; every fourth block adds 3 to BX, every
; fourth one 1 to a byte that BX names. Port E4: BX, the sum of the bytes. Status port E0: 01 pass, FF fail. +p2i_romln_break=4 must fail on the Fast core.
; Passes on both cores.
BITS 16
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
BYTES   equ 0x6000
BLOCKS  equ 120
TURNS   equ 5
BXEND   equ TURNS * 3 * (BLOCKS / 4)
SUM     equ TURNS * (BLOCKS / 4)
start:
    cli
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x7000
    mov si, BYTES
.z: mov byte [si], 0
    inc si
    cmp si, BYTES + BXEND + 1
    jne .z
    xor ebx, ebx
    mov si, TURNS
    jmp near b_0
%assign i 0
%rep BLOCKS
%assign j i+1
align 32, db 0x90
    times ((i * 5) & 15) db 0x90
b_%[i]:
%if (i % 4) = 1
    add bx, 3
%elif (i % 4) = 2
    inc byte [bx + BYTES]
%elif (i % 4) = 3
    movzx dx, bl
%endif
    jmp near b_%[j]
    times (i % 5) db 0x90
%if (i % 3) = 0
    times 13 db 0x0F
%elif (i % 3) = 1
    times 7 db 0xF3, 0x0F
%else
    times 13 db 0xF2
%endif
%assign i i+1
%endrep
align 32, db 0x90
b_%[i]:
    dec si
    jz near .done
    jmp near b_0
.done:
    xor ecx, ecx
    mov si, BYTES
    xor eax, eax
.s: mov al, [si]
    add ecx, eax
    inc si
    cmp si, BYTES + BXEND + 1
    jne .s
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov al, 0xFF
    cmp ebx, BXEND
    jne .e
    cmp ecx, SUM
    jne .e
    mov al, 0x01
.e: out STATUS_PORT, al
.h: hlt
    jmp .h
