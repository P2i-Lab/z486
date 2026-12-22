; P2i Lab: a near RET whose word differs from the predicted one in its upper half alone: the routine adds 10000h to its return address (or
; does not), and a copy of the caller's next instructions stands there. The return's word is compared in two halves ("P2I RETEQ" in
; z486.sv). 32-bit protected mode. Port E4: 1 from the caller, 2 from the copy. +p2i_reteq_break=1 must fail here. Status port E0: 01 pass.

BITS 32
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
HI          equ 0x10000

start:
    cli
    mov esp, 0x3000
    cld
    mov esi, here
    mov edi, here + HI
    mov ecx, back - here
    rep movsb
    mov byte [here + HI + 1], 2
    mov ecx, 24
.l:
    push ecx
    mov edx, ecx
    xor edx, ebx
    and edx, 1
    shl edx, 16
    mov ebp, back
    call near sub1
here:
    mov eax, 1                          ; 2 in the copy
    jmp ebp
back:
    out DATA_PORT, eax
    shr edx, 16
    inc edx
    cmp eax, edx
    jne bad
    pop ecx
    mov ebx, ecx
    shr ebx, 2
    dec ecx
    jnz start.l
    mov al, 1
    out STATUS_PORT, al
    hlt
bad:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
align 16
sub1:
    add [esp], edx
    nop
    nop
    nop
    ret
