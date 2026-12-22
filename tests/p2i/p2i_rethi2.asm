; P2i Lab: a near RET whose word differs from the predicted one in its lower half alone: the routine adds 1 or 0 to its return address, and
; the caller's next instruction is one byte long. See p2i_rethi.asm. 32-bit protected mode. Port E4: 1, or 2 if that instruction ran.
; +p2i_reteq_break=2 must fail here. Status port E0: 01 pass.

BITS 32
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

start:
    cli
    mov esp, 0x3000
    mov ecx, 24
.l:
    mov ebx, ecx
    shr ebx, 2
    xor ebx, ecx
    and ebx, 1
    mov eax, 1
    call near sub1
    inc eax                             ; skipped if the routine adds 1
    out DATA_PORT, eax
    add eax, ebx
    cmp eax, 2
    jne .bad
    dec ecx
    jnz .l
    mov al, 1
    out STATUS_PORT, al
    hlt
.bad:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
align 16
sub1:
    add [esp], ebx
    nop
    nop
    nop
    ret
