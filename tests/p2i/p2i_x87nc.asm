; P2i Lab: x87 operands read from memory that is not cached (the VGA window, A0000h: the bench's memory gives there what lies at 20000h),
; beside operands from the data cache: m32, m64, aligned or not, one after the other. The operand's register takes the bus's word or the
; cache's by an arm of its own ("P2I OPNRM" in x87_unit.sv). Each result is compared with the same sum from cached memory. 32-bit protected
; mode, segments at 10000h. Port E4: the results. +p2i_opnrm_break must fail here. Status port E0: 01 pass.

BITS 32
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
NC          equ 0x90000                 ; linear A0000h
CC          equ 0x10000                 ; linear 20000h: the same bytes
TMP         equ 0x4000
N           equ 40

start:
    cli
    mov esp, 0x3000
    cld
    fninit
    mov edi, CC
    mov ecx, N * 2 + 8
    mov eax, 0x3F8A3D71
.fill:
    mov [edi], eax
    add edi, 4
    imul eax, eax, 0x0019660D
    add eax, 0x3C6EF35F
    and eax, 0x7FFFFF                   ; a small positive number, 1.x * 2^n
    lea ebx, [ecx + 0x70]
    shl ebx, 23
    or eax, ebx
    dec ecx
    jnz .fill
    wbinvd
    xor esi, esi
.l:
    fld dword [NC + esi * 4]            ; not cached, twice in a row
    fadd dword [NC + esi * 4 + 4]
    fadd dword [CC + esi * 4 + 8]       ; the cache
    fsub dword [NC + esi * 4 + 12]
    fstp dword [TMP]
    fld dword [CC + esi * 4]
    fadd dword [CC + esi * 4 + 4]
    fadd dword [CC + esi * 4 + 8]
    fsub dword [CC + esi * 4 + 12]
    fstp dword [TMP + 4]
    mov eax, [TMP]
    out DATA_PORT, eax
    cmp eax, [TMP + 4]
    jne bad
    fld qword [NC + esi * 4]            ; m64: on a dword's address
    fadd qword [CC + esi * 4]
    fild dword [NC + esi * 4 + 4]
    faddp st1, st0
    fstp qword [TMP + 8]
    fld qword [CC + esi * 4]
    fadd qword [CC + esi * 4]
    fild dword [CC + esi * 4 + 4]
    faddp st1, st0
    fstp qword [TMP + 16]
    mov eax, [TMP + 8]
    out DATA_PORT, eax
    cmp eax, [TMP + 16]
    jne bad
    mov eax, [TMP + 12]
    out DATA_PORT, eax
    cmp eax, [TMP + 20]
    jne bad
    fild dword [NC + esi * 4 + 1]       ; across two dwords
    fild dword [NC + esi * 4 + 8]
    faddp st1, st0
    fistp dword [TMP + 24]
    fild dword [CC + esi * 4 + 1]
    fild dword [CC + esi * 4 + 8]
    faddp st1, st0
    fistp dword [TMP + 28]
    mov eax, [TMP + 24]
    out DATA_PORT, eax
    cmp eax, [TMP + 28]
    jne bad
    inc esi
    cmp esi, N
    jb .l
    mov al, 1
    out STATUS_PORT, al
    hlt
bad:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
