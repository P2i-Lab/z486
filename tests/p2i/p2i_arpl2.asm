; p2i_arpl2: ARPL directly behind loads of its registers (protsrc). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; rv1_arpl: ARPL directly behind loads of its registers (reader R1, 2026-12-23, change protsrc: words 6AA, 6B6, 6B9)
; each case: EAX, ECX, the memory word, ZF
MA equ 0x9000
MB equ 0x9010
MC equ 0x9020
%macro SHOW 0
    pushfd
    pop esi
    and esi, 0x40
    mov edi, ecx
    mov ebx, eax
    OUTR ebx
    OUTR edi
    mov ebx, [MC]
    OUTR ebx
    OUTR esi
%endmacro
%macro PREP 2                   ; the destination's value, the source's value
    BEGIN
    mov dword [MA], %2
    mov dword [MB], %1
    mov dword [MC], %1
    mov dword [MC + 4], 0
    mov ebp, MA
    mov eax, 0x5A5A0000 | ((~(%1)) & 0xFFFF)
    mov ecx, 0xA5A50000 | ((~(%2)) & 0xFFFF)
%endmacro
%macro SETS 2
    PREP %1, %2                 ; 1 the source, a dword
    mov eax, %1
    mov ecx, [MA]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 2 the source, a word
    mov eax, %1
    mov cx, [MA]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 3 the source, its low byte
    mov eax, %1
    mov cl, [MA]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 4 the source, its high byte (the RPL stays the old one)
    mov eax, %1
    mov ch, [MA]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 5 the destination, a dword
    mov ecx, %2
    mov eax, [MB]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 6 the destination, a word
    mov ecx, %2
    mov ax, [MB]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 7 the destination, its low byte
    mov ecx, %2
    mov al, [MB]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 8 both, the source last
    mov eax, [MB]
    mov ecx, [MA]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 9 both, the destination last
    mov ecx, [MA]
    mov eax, [MB]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 10 the memory form behind the source's load
    mov ecx, [MA]
    arpl [MC], cx
    SHOW
    PREP %1, %2                 ; 11 the memory form behind a byte load
    mov cl, [MA]
    arpl [ebp + 0x20], cx
    SHOW
    PREP %1, %2                 ; 12 POP of the source
    mov eax, %1
    push dword [MA]
    pop ecx
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 13 POP of the destination
    mov ecx, %2
    push dword [MB]
    pop eax
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 14 a load with a 16-bit address
    mov eax, %1
    a16 mov ecx, [MA]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 15 a load that misses the cache
    mov eax, %1
    wbinvd
    mov ecx, [MA]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 16 MOVZX
    mov eax, %1
    movzx ecx, word [MA]
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 17 the same register as source and destination, loaded
    mov ecx, [MA]
    arpl cx, cx
    SHOW
    PREP %1, %2                 ; 18 the same register pair the other way round
    mov eax, [MA]
    mov ecx, [MB]
    arpl cx, ax
    SHOW
    PREP %1, %2                 ; 19 two in a row, the second takes the first one's result
    mov eax, [MB]
    mov ecx, [MA]
    arpl ax, cx
    arpl cx, ax
    SHOW
    PREP %1, %2                 ; 20 an unaligned load over two lines
    mov eax, %1
    mov dword [MA + 14], %2
    mov ecx, [MA + 14]
    arpl ax, cx
    mov dword [MB], 0
    SHOW
    PREP %1, %2                 ; 21 LODSD
    mov ecx, %2
    mov esi, MB
    cld
    lodsd
    arpl ax, cx
    SHOW
    PREP %1, %2                 ; 22 an ALU result
    mov eax, %1
    xor ecx, ecx
    add ecx, [MA]
    arpl ax, cx
    SHOW
%endmacro
    SETS 0x12340010, 0x56780023
    SETS 0x12340013, 0x56780020
    SETS 0x12340012, 0x56780022
    SETS 0x12340011, 0x56780021 + 1

    mov al, 1
    out STATUS_PORT, al
    hlt
