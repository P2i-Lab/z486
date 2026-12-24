; p2i_clwait3: a load in each state of its line, then a near RET or another instruction beyond the code segment's limit (clwait). The words demanded
; are a real Intel processor's (i5, /dev/kvm).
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
; lv25_a (reader 25): claim 1. A load in each state of its line, then a near RET (or another instruction) whose bytes lie beyond CS's limit.
; Words: CA0000nn; then the handler's: vector, error code, EIP, CS, EFLAGS (without RF, AF), ESP at the fault, EAX, ECX, EDX, CR2 (page fault only)
%define M   0x22000
%define N   0x23000
%define STK 0x37000
    jmp near a_main
align 4
a_gp: push dword 0xE0D00000
    jmp short a_h
a_pf: push dword 0xE0E00000
a_h: pushad
    mov ax, 0x10
    mov ds, ax
    mov ebx, [esp + 32]
    OUTR ebx
    OUTR [esp + 36]
    OUTR [esp + 40]
    OUTR [esp + 44]
    mov eax, [esp + 48]
    and eax, 0xFFFEFFEF
    out DATA_PORT, eax
    lea eax, [esp + 52]
    out DATA_PORT, eax
    OUTR [esp + 28]
    OUTR [esp + 24]
    OUTR [esp + 20]
    cmp ebx, 0xE0E00000
    jne a_h1
    mov eax, cr2
    out DATA_PORT, eax
a_h1: mov dword [PTAB + 0x22 * 4], 0x22067
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x38000
    jmp dword [RESUME]
%macro ST_hit 0
    mov edx, [M]
%endmacro
%macro ST_l1 0
    wbinvd
%endmacro
%macro ST_tlb 0
    mov edx, [M]
    mov edx, cr3
    mov cr3, edx
%endmacro
%macro ST_both 0
    wbinvd
    mov edx, cr3
    mov cr3, edx
%endmacro
%macro ST_abs 0
    mov dword [PTAB + 0x22 * 4], 0
    invlpg [M]
%endmacro
; state, bytes of the second instruction within the limit, the load, the second instruction
%macro RC 4+
    BEGIN
    mov dword [RESUME], %%nx
    mov word [CODE_BASE + gdt + 0x28], (%%lim - $$) + %2 - 1
    mov dword [STK], %%tg
    mov dword [M], 0x0F0F1234
    mov dword [N], %%tg
    mov esp, STK
    mov ecx, 0x11111111
    mov esi, M
    mov edi, N
    ST_%1
    mov edx, 0x33333333
    mov eax, 0x22220000
    jmp dword 0x28:%%go
    align 16
%%go: %3
%%lim: %4
    times 8 nop
%%tg: nop
    times 8 nop
    mov eax, 0xBAD00000
    out DATA_PORT, eax
    jmp dword 0x08:%%nx
%%nx:
%endmacro
%macro SECONDS 3+
    RC %1, %2, {%3}, ret
    RC %1, %2, {%3}, ret 8
    RC %1, %2, {%3}, pop edx
    RC %1, %2, {%3}, mov edx, [edi]
    RC %1, %2, {%3}, add edx, [edi]
    RC %1, %2, {%3}, retf
    RC %1, %2, {%3}, jmp [edi]
    RC %1, %2, {%3}, call [edi]
    RC %1, %2, {%3}, inc edx
%endmacro
a_main:
    mov dword [CODE_BASE + idt + 13 * 8], 0x00080000 + (a_gp - $$)
    mov dword [CODE_BASE + idt + 13 * 8 + 4], 0x00008E00
    mov dword [CODE_BASE + idt + 14 * 8], 0x00080000 + (a_pf - $$)
    mov dword [CODE_BASE + idt + 14 * 8 + 4], 0x00008E00
    mov dword [CODE_BASE + gdt + 0x28], 0
    mov dword [CODE_BASE + gdt + 0x2C], 0x00409B01
    SECONDS hit,  0, or eax, [esi]
    SECONDS l1,   0, or eax, [esi]
    SECONDS tlb,  0, or eax, [esi]
    SECONDS both, 0, or eax, [esi]
    SECONDS abs,  0, or eax, [esi]
    SECONDS hit,  0, movzx eax, word [esi]
    SECONDS l1,   0, movzx eax, word [esi]
    SECONDS tlb,  0, movzx eax, word [esi]
    SECONDS both, 0, movzx eax, word [esi]
    SECONDS abs,  0, movzx eax, word [esi]
    RC l1,  1, {or eax, [esi]}, ret 8
    RC tlb, 1, {or eax, [esi]}, ret 8
    RC abs, 1, {or eax, [esi]}, ret 8
    RC l1,  2, {or eax, [esi]}, ret 8
    RC tlb, 2, {or eax, [esi]}, ret 8
    RC abs, 2, {or eax, [esi]}, ret 8

    mov al, 1
    out STATUS_PORT, al
    hlt
