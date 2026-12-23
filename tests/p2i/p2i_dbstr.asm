; p2i_dbstr: data breakpoints on the elements of repeated strings (movsbp). The words demanded are ours; those of a real Intel processor (i5,
; /dev/kvm) differ in cases c d 11 (hexadecimal): a later processor's fast strings.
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
; data breakpoints on the elements of REP string instructions: EIP, EFLAGS image, ECX, ESI, EDI, DR6 of each #DB
    jmp sb_go
sb_db:
    push eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 12]
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, esi
    out DATA_PORT, eax
    mov eax, edi
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    pop eax
    iretd
sb_go:
    mov word [CODE_BASE + idt + 8], sb_db
    mov word [CODE_BASE + idt + 10], 0x08
    mov word [CODE_BASE + idt + 12], 0x8E00
    mov word [CODE_BASE + idt + 14], 0
    mov edi, 0x21000                    ; 21000h-22FFFh: zeros
    mov ecx, 0x800
    xor eax, eax
    rep stosd
    xor eax, eax
    mov dr6, eax
%macro DBC 5+                           ; DR0 (dword, R/W), DR1 (dword, write), ECX, EAX, the instruction
    BEGIN
    mov eax, %1
    mov dr0, eax
    mov eax, %2
    mov dr1, eax
    mov esi, 0x21000
    mov edi, 0x22000
    mov ecx, %3
    mov eax, 0x00DF0305
    mov dr7, eax
    mov eax, %4
    push dword 2
    popfd
    %5
    nop
    nop
    xor eax, eax
    mov dr7, eax
    OUTR ecx
    OUTR esi
    OUTR edi
%endmacro
    DBC 0x21004, 0x2F000, 4, 0, rep movsd       ; the read of element 1
    DBC 0x22008, 0x2F000, 4, 0, rep movsd       ; the write of element 2
    DBC 0x2100C, 0x2F000, 4, 0, rep movsd       ; the read of the last one
    DBC 0x2200C, 0x2F000, 4, 0, rep movsd       ; the write of the last one
    DBC 0x21004, 0x22004, 4, 0, rep movsd       ; both sides of element 1
    DBC 0x21004, 0x22008, 4, 0, rep movsd       ; elements 1 and 2
    DBC 0x22004, 0x2F000, 4, 0, rep stosd
    DBC 0x22004, 0x22008, 4, 0, rep stosd
    DBC 0x2200C, 0x2F000, 4, 0, rep stosd
    DBC 0x21004, 0x2F000, 4, 0, rep lodsd
    DBC 0x2100C, 0x2F000, 4, 0, rep lodsd
    DBC 0x21004, 0x2F000, 4, 0, repe cmpsd
    DBC 0x22004, 0x2F000, 4, 0, repe cmpsd
    DBC 0x2200C, 0x2F000, 4, 0, repe cmpsd
    DBC 0x21004, 0x2F000, 4, 0, repne cmpsd     ; ends at element 0
    DBC 0x21000, 0x2F000, 4, 0, repne cmpsd     ; ends at the element of the breakpoint
    DBC 0x22004, 0x2F000, 4, 0, repe scasd
    DBC 0x22004, 0x2F000, 4, 1, repne scasd
    DBC 0x2200C, 0x2F000, 4, 1, repne scasd
    DBC 0x22000, 0x2F000, 4, 0, repne scasd     ; ends at element 0
    DBC 0x21000, 0x22000, 16, 0, rep movsb      ; four elements each
    DBC 0x21004, 0x2F000, 3, 0, movsd
    DBC 0x21000, 0x22000, 3, 0, movsd
    DBC 0x22000, 0x2F000, 3, 0, stosd
    DBC 0x22000, 0x2F000, 3, 0, scasd

    mov al, 1
    out STATUS_PORT, al
    hlt
