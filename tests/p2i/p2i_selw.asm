; p2i_selw: selectors read and written as words where a double word would touch a page that is not there (selw). The words demanded are a real Intel
; processor's (i5, /dev/kvm).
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
; words read or written where a double word would touch the absent page 46h; the stack's slot of PUSH ES
%define PG46 (PTAB + 0x46 * 4)
    mov dword [PG46], 0
    mov eax, cr3
    mov cr3, eax
%macro PGE 1+
    BEGIN
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov word [0x45FFE], 0x10
    TRY %1
    mov esp, 0x38000
    mov ax, es
    movzx eax, ax
    OUTR eax
%endmacro
    PGE mov es, [0x45FFE]
    mov esp, 0x45FFE
    PGE pop es
    mov esp, 0x45FFE
    PGE pop ds
    mov esp, 0x45FFE
    PGE pop fs
    mov esp, 0x45FFE
    PGE pop ss
    mov esp, 0x45FFE
    PGE o16 pop es
    mov word [0x45FFE], 0x11
    BEGIN
    mov word [0x45FFE], 0x11
    TRY lmsw [0x45FFE]
    BEGIN
    mov word [0x45FFE], 0x28
    TRY lldt [0x45FFE]
    BEGIN
    TRY ltr [0x45FFE]
    BEGIN
    TRY verr [0x45FFE]
    BEGIN
    TRY lar eax, [0x45FFE]
%macro LFP 2
    BEGIN
    mov dword [0x45FFA], 0x12345678
    mov word [0x45FFE], 0x10
    TRY %1 %2, [0x45FFA]
    OUTR %2
%endmacro
    LFP les, edi
    LFP lds, edi
    LFP lfs, edi
    LFP lgs, edi
    LFP lss, edi
    mov esp, 0x38000
    BEGIN
    mov dword [0x45FFA], ljt
    mov word [0x45FFE], 0x08
    TRY jmp dword far [0x45FFA]
ljt:
    BEGIN
    mov dword [0x45FFA], lct
    mov word [0x45FFE], 0x08
    TRY call dword far [0x45FFA]
lct:
    mov esp, 0x38000
    ; PUSH of a segment register, 32-bit operand: the slot before = FFFFFFFFh
%macro PSH 2+
    BEGIN
    mov dword [0x37FFC], 0xFFFFFFFF
    mov esp, 0x38000
    %2
    mov ebx, esp
    mov eax, [0x37FFC]
    OUTR eax
    OUTR ebx
%endmacro
    PSH 1, push es
    PSH 1, push cs
    PSH 1, push ds
    PSH 1, push ss
    PSH 1, push fs
    PSH 1, o16 push es
    PSH 1, {push dword 0x12345678}
    BEGIN
    mov dword [0x45FF8], 0xFFFFFFFF
    mov dword [0x45FFC], 0xFFFFFFFF
    call dword 0x08:lcx
lcx:
    mov eax, [esp]
    OUTR eax
    mov eax, [esp + 4]
    OUTR eax
    mov esp, 0x38000

    mov al, 1
    out STATUS_PORT, al
    hlt
