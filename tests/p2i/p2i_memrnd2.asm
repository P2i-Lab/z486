; p2i_memrnd2: 900 memory instructions at random over 72 lines that share six sets, a third of them of the x87 (sthold, plru, rgiss). The words
; demanded are a real Intel processor's (i5, /dev/kvm).
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODE_BASE   equ 0x00010000
DATA        equ 0x00020000
PTAB        equ 0x00001000              ; the bench's page table (identity, 128 pages)
LDTB        equ 0x0002F000              ; one page; the next one (30000h) is not there
GDT2        equ 0x00031FF8              ; entry 0 at the end of a page that is not there, the others on the next one
RESUME      equ 0x00020400
FARP        equ 0x00020500
%macro DESC 4                   ; base, limit, access byte, flags nibble (G, D/B)
    dw (%2) & 0xFFFF
    dw (%1) & 0xFFFF
    db ((%1) >> 16) & 0xFF
    db %3
    db (((%2) >> 16) & 0x0F) | ((%4) << 4)
    db ((%1) >> 24) & 0xFF
%endmacro
%macro GATE 3                   ; selector, offset, access byte
    dw %2
    dw %1
    db 0
    db %3
    dw 0
%endmacro
align 8
gdt:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, ring 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, ring 0
    DESC LDTB, 0xFFF, 0x82, 0x0             ; 18 LDT, one page
    DESC DATA, 0xFFFFF, 0x93, 0xC           ; 20 data, ring 0, another base
    dq 0                                    ; 28
    GATE 0x08, cgate, 0x8C                  ; 30 386 call gate, ring 0
    DESC DATA, 0xFFFFF, 0x92, 0xC           ; 38 data, not yet accessed
    DESC DATA, 0xFFFFF, 0x13, 0xC           ; 40 data, not present
    DESC DATA, 0xFFFFF, 0x99, 0xC           ; 48 code, execute only
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt
gdt2_desc:
    dw gdt_end - gdt - 1
    dd GDT2
align 8
idt:
    times 6 dq 0
    GATE 0x08, ud_handler, 0x8E             ; 06 #UD
    times 4 dq 0
    GATE 0x08, np_handler, 0x8E             ; 0B #NP
    GATE 0x08, ss_handler, 0x8E             ; 0C #SS
    GATE 0x08, gp_handler, 0x8E             ; 0D #GP
    GATE 0x08, pf_handler, 0x8E             ; 0E #PF
    times (0x30 - 15) dq 0
    GATE 0x100C, cgate, 0x8E                ; 30 interrupt gate, its target past the LDT's limit
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt
cgate:
    iretd
ud_handler:
    push dword 0
    mov eax, 0xFA000006
    jmp short fault
np_handler:
    mov eax, 0xFA00000B
    jmp short fault
ss_handler:
    mov eax, 0xFA00000C
    jmp short fault
gp_handler:
    mov eax, 0xFA00000D
    jmp short fault
pf_handler:
    mov eax, 0xFA00000E
fault:
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov eax, cr2
    out DATA_PORT, eax
    mov esp, 0x38000
    jmp dword [ss:RESUME]
%assign CASE 0
%macro BEGIN 0
    %assign CASE CASE + 1
    mov eax, 0xCA000000 + CASE
    out DATA_PORT, eax
    xor eax, eax
    mov cr2, eax
%endmacro
%macro TRY 1+
    mov dword [ss:RESUME], %%next
    %1
%%next:
%endmacro
%macro OUTR 1
    mov eax, %1
    out DATA_PORT, eax
%endmacro
%macro DSDS 0
    mov ax, 0x10
    mov ds, ax
%endmacro
times 0x600 - ($ - $$) db 0x90
start:
    cli
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, 0x38000
    mov ax, 0x10
    mov ds, ax
    mov ss, ax
    mov ax, 0x18
    lldt ax
    mov edi, LDTB                           ; an LDT of null descriptors but the first one
    mov ecx, 1024
    xor eax, eax
    mov ax, 0x10
    mov es, ax
    xor eax, eax
    cld
    rep stosd
; lv2_x1 (reader L2, 2026-12-24; made by pm47/lv/2/lv2_gen2.py out of lv2_r1; a third of them with x87 operands): 900 instructions at random (chosen by the assembler from a seed) over 72 lines that share six sets, half of the accesses in the line of the one before,
; run ten times from another place; loads, stores of every size, read-modify-writes, PUSH / POP of memory, FILD / FISTP m32 and m64, REP MOVSD, calls, stores into the constants of
; small routines and calls of them. Words: the sum of all that was read behind each pass, the whole area behind it, and the area from memory at the end.
%assign R 50054
    jmp near body
PG0  equ 0x40000
VI   equ 0x2A008
VT   equ 0x2A010
irqh:
    push eax
    push ecx
    mov eax, [VI]
    lea ecx, [eax + 0x20]
    and ecx, 0x7E0
    mov [VI], ecx
    mov eax, [0x2C000 + ecx]
    mov [0x2C004 + ecx], eax
    pop ecx
    pop eax
    iretd
%macro RND 1
 %assign R (R * 1103515245 + 12345) & 0x7FFFFFFF
 %assign RV (R >> 11) % (%1)
%endmacro
%assign LP 0
%assign LS 0
%assign AO 0
%macro RADR 0
 RND 8
 %if RV < 4
  RND 12
  %assign LP RV
  RND 6
  %assign LS RV
 %endif
 RND 4
 %assign LW RV
 %assign LM 0
 RND 5
 %if RV == 0
  RND 4
  %assign LM RV
 %endif
 %assign AO LP * 0x1000 + LS * 16 + LW * 4 + LM
%endmacro
%macro RREG 0
 RND 3
 %if RV == 0
  %define Rd eax
  %define Rw ax
  %define Rb al
 %elif RV == 1
  %define Rd ecx
  %define Rw cx
  %define Rb cl
 %else
  %define Rd edx
  %define Rw dx
  %define Rb dl
 %endif
%endmacro
%define M ebx + PG0 + AO
%macro RCODE 0                              ; a routine of eight: the address of its constant
 RND 8
 %assign RF RV
%endmacro
%macro ROP 0
 RND 60
 %assign OP RV
 RADR
 RREG
 %if OP < 9
    mov Rd, [M]
  %if OP & 1
    add edi, Rd
  %endif
 %elif OP < 15
    mov [M], Rd
 %elif OP == 15
    mov [M], Rw
 %elif OP == 16
    mov [M], Rb
 %elif OP == 17
    add [M], Rd
 %elif OP == 18
    add Rd, [M]
 %elif OP == 19
    xchg [M], Rd
 %elif OP == 20
    push dword [M]
    pop Rd
 %elif OP == 21
    fild dword [M]
  RADR
    fistp dword [M]
 %elif OP == 22
    fild qword [M]
  RADR
    fistp qword [M]
 %elif OP == 23
    movzx Rd, byte [M]
    xor edi, Rd
 %elif OP == 24
    movsx Rd, word [M]
 %elif OP == 25
    lea edi, [edi + Rd]
    rol edi, 3
 %elif OP == 26
    lea edi, [edi + 2 * edi]
    lea edi, [edi + Rd + 7]
    ror Rd, 7
 %elif OP == 27
    imul Rd, edi
 %elif OP == 28
    call rf0
 %elif OP == 29
    push esi
    push edi
    push ecx
    lea esi, [M]
  RADR
    lea edi, [M]
  RND 7
    mov ecx, RV + 1
    rep movsd
    pop ecx
    pop edi
    pop esi
 %elif OP == 30
    mov dword [M], 0x01010101 * OP + R
 %elif OP == 31
    not dword [M]
    inc dword [M]
 %elif OP == 32
    push Rd
    pop dword [M]
 %elif OP == 33
    mov [M], Rd
  RND 4
  %assign AO (AO & ~15) + RV * 4
    mov [M], edi
  RND 16
  %assign AO (AO & ~15) + RV
    mov [M], Rb
 %elif OP == 34
    test Rd, 4
    jz %%s
    mov Rd, [M]
%%s:
 %elif OP == 35
    cmp Rd, edi
    jb %%s
    mov [M], edi
%%s:
 %elif OP == 36
  RCODE
    mov [CODE_BASE + rf %+ RF + 1], Rd
 %elif OP == 37
  RCODE
    mov [CODE_BASE + rf %+ RF + 2], Rb
    call rf %+ RF
 %elif OP == 38
  RCODE
    call rf %+ RF
 %elif OP == 39
    mov Rd, [M]
  RCODE
    mov [CODE_BASE + rf %+ RF + 1], Rd
    call rf %+ RF
 %elif OP < 42
    mov [M], Rd
    fild qword [M]
  RADR
    fistp qword [M]
    mov Rd, [M + 4]
    add edi, Rd
 %elif OP < 44
    fild qword [M]
  RADR
    fild qword [M]
  RADR
    fistp qword [M]
  RADR
    fistp qword [M]
    add edi, [M]
 %elif OP < 46
    fild dword [M]
  RADR
    fiadd dword [M]
  RADR
    mov [M], Rd
    fistp qword [M]
    mov [M + 2], Rw
    mov Rd, [M]
 %elif OP < 48
    mov Rd, [M]
  RADR
    mov [M + 4], Rd
    fild qword [M]
    fistp qword [M + 8]
    fild dword [M + 8]
    fistp dword [M]
 %elif OP == 48
    fild qword [M]
  RADR
    fstp tword [M]
    fld tword [M]
  RADR
    fistp qword [M]
 %elif OP == 49
    fild word [M]
  RADR
    mov [M], Rb
    fiadd word [M]
    fistp dword [M]
    add edi, [M]
 %elif OP == 50
    fnstcw [M]
    mov Rd, [M]
  RADR
    fild dword [M]
    fistp dword [M + 1]
 %elif OP == 51
    mov Rd, [M]
  RADR
    mov [M], Rd
    mov [M + 4], edi
    fild qword [M]
    mov [M + 1], Rb
    fistp qword [M]
 %elif OP == 52
    fild qword [M]
    mov Rd, [M]
  RADR
    add [M], Rd
    fistp qword [M]
    xor edi, [M]
 %elif OP == 53
    mov dword [M], 0x3FC00000
    fld dword [M]
    fadd dword [M]
    fadd qword [CODE_BASE + two5]
  RADR
    fstp qword [M]
    fld qword [M]
    fstp dword [M]
 %elif OP == 54
    mov Rd, [M]
    push Rd
    fild dword [esp]
  RADR
    fistp dword [M]
    pop Rd
 %elif OP == 55
    fld1
    mov Rd, [M]
  RADR
    fistp word [M]
    fild word [M]
    mov [M + 2], Rw
    fistp word [M + 4]
 %else
    mov [M], Rd
  RADR
    mov Rd, [M]
  RADR
    mov [M], Rd
    fild dword [M]
    fistp dword [M + 4]
 %endif
%endmacro
    align 8
two5: dq 2.5
    align 16
rf0: mov eax, 0x11111111
    ret
    nop
    nop
rf1: mov ecx, 0x22222222
    ret
    times 5 nop
rf2: mov edx, 0x33333333                    ; its constant lies in two lines
    ret
    times 5 nop
rf3: mov eax, 0x44444444
    ret
    align 16
    times 14 nop
rf4: mov ecx, 0x55555555
    ret
    align 16
rf5: mov edx, 0x66666666
    ret
    align 16
rf6: mov eax, 0x77777777
    ret
    align 16
rf7: mov ecx, 0x88888888
    ret
sumall:
    push ebx
    push ecx
    mov ebx, PG0
.p: mov ecx, 0
.q:
 %assign q 0
 %rep 8
    rol edi, 3
    add edi, [ebx + ecx + 4 * q]
  %assign q q + 1
 %endrep
    add ecx, 32
    cmp ecx, 0x140
    jb .q
    add ebx, 0x1000
    cmp ebx, PG0 + 0xC000
    jb .p
    pop ecx
    pop ebx
    ret
body:
    mov dword [CODE_BASE + idt + 0x20 * 8], 0x00080000 + irqh
    mov dword [CODE_BASE + idt + 0x20 * 8 + 4], 0x8E00
    mov dword [VI], 0
    fninit
    cld
    mov eax, 0x13579BDF
    mov ebx, PG0
.p: xor ecx, ecx
.q: mov [ebx + ecx], eax
    add eax, 0x07654321
    add ecx, 4
    cmp ecx, 0x180
    jb .q
    add ebx, 0x1000
    cmp ebx, PG0 + 0xD000
    jb .p
    sti
    mov dword [VT], 0
    mov ebx, 0
    xor edi, edi
    mov ecx, 0x1234567
    mov edx, 0x89ABCDE
again:
    mov eax, 0xCA000000
    add eax, [VT]
    out DATA_PORT, eax
%rep 900
    ROP
%endrep
    OUTR edi
    call sumall
    OUTR edi
    add ebx, 0x14
    inc dword [VT]
    cmp dword [VT], 10
    jb near again
    cli
    mov ebx, 0x60000
.e: mov eax, [ebx]
    add ebx, 16
    cmp ebx, 0x68000
    jb .e
    xor edi, edi
    call sumall
    OUTR edi

    mov al, 1
    out STATUS_PORT, al
    hlt
