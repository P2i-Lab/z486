; p2i_cr0: the control registers as Intel describes the 486's: NW without CD and PG without PE are refused, ET reads 1, CR1 CR5 CR6 CR7 do not exist,
; DR4 and DR5 are DR6 and DR7, LMSW and SMSW (cr0). The words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in case 20
; (hexadecimal): DR7's bit 10 reads 1 on a later processor.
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
; what Intel's manuals say of the 486's control registers ("Architecture Compatibility"): CR0's forbidden pairs, ET, CR1, CR5.., DR4 and
; DR5, LMSW, SMSW
    mov esi, cr0
%macro CR 1                                 ; the value to write into CR0
    BEGIN
    mov eax, %1
    TRY mov cr0, eax
    mov eax, cr0
    out DATA_PORT, eax
    mov cr0, esi
%endmacro
%macro CRR 2                                ; the same from another register, the flags kept
    BEGIN
    mov %1, %2
    stc
    TRY mov cr0, %1
    pushfd
    pop eax
    and eax, 0x8D5
    out DATA_PORT, eax
    mov eax, cr0
    out DATA_PORT, eax
    mov cr0, esi
%endmacro
    CR 0xA0000011                           ; 1: NW without CD
    CR 0x80000010                           ; 2: PG without PE
    CR 0x80000000                           ; 3
    CR 0xE0000011                           ; 4: both
    CR 0xC0000011                           ; 5: CD alone
    CR 0x80000001                           ; 6: ET written 0
    CR 0x80010011                           ; 7: WP
    CR 0x80040011                           ; 8: AM
    CR 0x80000033                           ; 9: NE
    CR 0x8000003F                           ; A: MP EM TS
    CR 0x20000011                           ; B: NW without CD, no paging
    CR 0x20000010                           ; C: and real mode
    CR 0x20000000
    CR 0xA0000010                           ; E: both forbidden pairs
    CR 0x60000011                           ; F: both, no paging
    CR 0x40000011                           ; 10: CD, no paging
    CR 0x00000011                           ; 11: no paging
    CR 0x00000001                           ; 12: ET 0, no paging
    CRR ebx, 0x80000011                     ; 13
    CRR ecx, 0xA0050037
    CRR edx, 0xE005003F
    CRR edi, 0xC005001B
    CRR ebp, 0x80000009
    CRR ebx, 0xA0000001                     ; 18
    CRR ecx, 0x20050033
    BEGIN                                   ; 1A: CR1
    TRY {db 0x0F, 0x20, 0xC8}
    BEGIN
    TRY {db 0x0F, 0x22, 0xC8}
    BEGIN                                   ; 1C: CR5, CR6, CR7
    TRY {db 0x0F, 0x20, 0xE8}
    BEGIN
    TRY {db 0x0F, 0x20, 0xF0}
    BEGIN
    TRY {db 0x0F, 0x20, 0xF8}
    BEGIN                                   ; 1F: DR4 is DR6
    mov eax, 0
    mov dr7, eax
    mov eax, 0
    TRY {db 0x0F, 0x23, 0xF0}
    TRY {db 0x0F, 0x21, 0xE0}
    out DATA_PORT, eax
    BEGIN                                   ; 20: DR5 is DR7
    mov eax, 0
    TRY {db 0x0F, 0x23, 0xE8}
    TRY {db 0x0F, 0x21, 0xF8}
    and eax, 0xFFFF
    out DATA_PORT, eax
    BEGIN                                   ; 21: LMSW never clears PE
    mov eax, 0
    TRY {lmsw ax}
    mov eax, cr0
    out DATA_PORT, eax
    BEGIN
    mov eax, 0xFFFF
    TRY {lmsw ax}
    mov eax, cr0
    out DATA_PORT, eax
    clts
    mov eax, cr0
    out DATA_PORT, eax
    mov cr0, esi
    BEGIN                                   ; 23: LMSW leaves ET alone
    mov eax, 0xFFE1
    TRY {lmsw ax}
    mov eax, cr0
    out DATA_PORT, eax
    mov cr0, esi
    BEGIN
    mov eax, 0x12345678
    TRY {o16 smsw ax}
    out DATA_PORT, eax
    BEGIN                                   ; 25: level 3 may not (the privilege comes before the value)
    mov eax, 0x12345678
    TRY {smsw eax}
    out DATA_PORT, eax

    mov al, 1
    out STATUS_PORT, al
    hlt
