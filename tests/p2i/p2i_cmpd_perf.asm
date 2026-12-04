; p2i_cmpd_perf.asm (P2i Lab, cmpd): the time of CMP / TEST with a memory operand in a loop (2,000 turns of CMP r,[m],
; CMP [m],imm8, TEST [m],imm8 and CMP [m],r, each with a Jcc right after, as compilers write them). One word to port E4
; (the count of the not-taken branches), status port E0: 01 at the end. Compare the total cycles of two cores.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
times 0x400 - ($ - $$) db 0xCC
start:
    mov esp, 0x00070000
    mov esi, 0x00044000
    mov dword [esi], 5
    mov dword [esi + 4], 0x80
    mov dword [esi + 8], 0
    mov ecx, 2000
    xor ebx, ebx
.loop:
    mov edx, 7
    cmp edx, [esi]
    jl .a
    inc ebx
.a: cmp dword [esi + 8], byte 0
    jne .b
    inc ebx
.b: test byte [esi + 4], 0x80
    jz .c
    inc ebx
.c: cmp [esi + 4], edx
    jg .d
    inc ebx
.d: dec ecx
    jnz .loop
    mov eax, ebx
    mov dx, DATA_PORT
    out dx, eax
    mov al, 1
    out STATUS_PORT, al
    hlt
