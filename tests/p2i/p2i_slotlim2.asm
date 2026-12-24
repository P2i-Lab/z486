; p2i_slotlim2: a load that sets the flags, then an instruction wholly beyond the code segment's limit: the flags in the fault's frame (slotlim). The
; words demanded are a real Intel processor's (i5, /dev/kvm).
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
; lv25_d (reader 25): claim 4. A load that sets the flags (its line in the L1), then an instruction wholly beyond CS's limit: the flags of the #GP(0) frame.
; Words: CA0000nn, then the handler's: EIP, EFLAGS (without RF; without AF behind a logical operation), EAX, ECX, EDX
%define M   0x22000
    jmp near d_main
align 4
d_mask: dd 0
d_gp: pushad
    OUTR [ss:esp + 36]
    mov eax, [ss:esp + 44]
    and eax, [ss:CODE_BASE + d_mask]
    out DATA_PORT, eax
    OUTR [ss:esp + 28]
    OUTR [ss:esp + 24]
    OUTR [ss:esp + 20]
    mov esp, 0x38000
    jmp dword [ss:RESUME]
; flags mask, value of EAX, value in memory, the load, the instruction beyond the limit
%macro FC 5+
    BEGIN
    mov dword [RESUME], %%nx
    mov word [CODE_BASE + gdt + 0x28], %%lim - $$ - 1
    mov dword [CODE_BASE + d_mask], %1
    mov dword [M], %3
    mov ebx, [M]
    mov esi, M
    mov ecx, 0x00000005
    mov edx, 0x7FFFFFFF
    push dword 0x00000002
    popfd
    mov eax, %2
    jmp dword 0x28:%%go
    align 16
%%go: %4
%%lim: %5
    times 8 nop
    mov eax, 0xBAD00000
    out DATA_PORT, eax
    jmp dword 0x08:%%nx
%%nx:
%endmacro
%macro TAKERS 4+
    FC %1, %2, %3, {%4}, inc ecx
    FC %1, %2, %3, {%4}, dec ecx
    FC %1, %2, %3, {%4}, add ecx, edx
    FC %1, %2, %3, {%4}, sub ecx, edx
    FC %1, %2, %3, {%4}, and ecx, edx
    FC %1, %2, %3, {%4}, or ecx, edx
    FC %1, %2, %3, {%4}, xor ecx, edx
    FC %1, %2, %3, {%4}, cmp ecx, edx
    FC %1, %2, %3, {%4}, test ecx, edx
    FC %1, %2, %3, {%4}, neg ecx
    FC %1, %2, %3, {%4}, not ecx
    FC %1, %2, %3, {%4}, sbb ecx, ecx
    FC %1, %2, %3, {%4}, sbb ecx, edx
    FC %1, %2, %3, {%4}, adc ecx, edx
    FC %1, %2, %3, {%4}, shl ecx, 1
    FC %1, %2, %3, {%4}, sar ecx, 3
    FC %1, %2, %3, {%4}, mov ecx, edx
    FC %1, %2, %3, {%4}, lea ecx, [edx + ecx]
    FC %1, %2, %3, {%4}, push ecx
    FC %1, %2, %3, {%4}, imul ecx, edx
    FC %1, %2, %3, {%4}, bswap ecx
    FC %1, %2, %3, {%4}, stc
    FC %1, %2, %3, {%4}, setc cl
    FC %1, %2, %3, {%4}, cwde
%endmacro
d_main:
    mov dword [CODE_BASE + idt + 13 * 8], 0x00080000 + (d_gp - $$)
    mov dword [CODE_BASE + idt + 13 * 8 + 4], 0x00008E00
    mov dword [CODE_BASE + gdt + 0x28], 0
    mov dword [CODE_BASE + gdt + 0x2C], 0x00409B01
    TAKERS 0xFFFEFFFF, 0x80000000, 0x80000000, add eax, [esi]       ; 0: CF ZF OF PF
    TAKERS 0xFFFEFFFF, 0x00000000, 0x00000001, sub eax, [esi]       ; -1: CF SF AF PF
    TAKERS 0xFFFEFFEF, 0x0000FF00, 0x000000FF, and eax, [esi]       ; 0: ZF PF
    TAKERS 0xFFFEFFEF, 0x80000000, 0x00000001, or eax, [esi]        ; SF
    TAKERS 0xFFFEFFEF, 0x12345678, 0x12345678, xor eax, [esi]       ; 0: ZF PF
    TAKERS 0xFFFEFFFF, 0x80000000, 0x7FFFFFFF, cmp eax, [esi]       ; 1: OF AF
    TAKERS 0xFFFEFFEF, 0x00000000, 0x00000001, test [esi], eax      ; 0: ZF PF

    mov al, 1
    out STATUS_PORT, al
    hlt
