; p2i_xpw: writes of every kind across two pages of which the second refuses them: nothing is written (xpw). The words demanded are a real Intel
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
%define P0 0x1140
%define P1 0x1144
    jmp near body
pf4:                            ; error code, EIP, CS, EFLAGS: show them and the memory, repair both pages, go on
    push eax
    mov eax, 0xFA00000E
    out DATA_PORT, eax
    mov eax, [ss:esp + 4]
    and eax, [ss:RESUME + 8]
    out DATA_PORT, eax
    mov eax, cr2
    and eax, [ss:RESUME + 12]
    out DATA_PORT, eax
    mov eax, [ss:esp + 8]
    sub eax, [ss:RESUME + 4]
    out DATA_PORT, eax
    mov eax, [ss:esp + 16]
    and eax, [ss:RESUME + 16]
    out DATA_PORT, eax
    or dword [ss:P0], 3
    or dword [ss:P1], 3
    invlpg [ss:0x50000]
    invlpg [ss:0x51000]
    mov eax, [ss:0x50FF8]
    out DATA_PORT, eax
    mov eax, [ss:0x50FFC]
    out DATA_PORT, eax
    mov eax, [ss:0x51000]
    out DATA_PORT, eax
    pop eax
    add esp, 4
    iretd
%macro PG 4+                    ; the page's entry, the bits it loses, the instruction before, the instruction
    BEGIN
    fninit
    fldpi
    fld1
    mov dword [0x50FF8], 0x33221100
    mov dword [0x50FFC], 0x77665544
    mov dword [0x51000], 0xBBAA9988
    mov dword [0x51004], 0xFFEEDDCC
    mov dword [RESUME + 4], %%i
    mov dword [RESUME + 8], EMSK
    mov dword [RESUME + 12], CMSK
    mov dword [RESUME + 16], FMSK
    mov eax, 0x12345678
    mov ecx, 3
    mov edx, 0x9ABCDEF0
    mov esi, 0x50FFE
    mov edi, 0x50FFD
    and dword [%1], ~%2
    invlpg [0x50000]
    invlpg [0x51000]
    %3
    mov ebx, 0x50FF0
    cmp ecx, 7                  ; CF = 1, SF = 1, AF = 1, ZF = 0
%%i: %4
    pushfd
    pop ebx
    cld
    and ebx, FMSK
    or dword [P0], 3
    or dword [P1], 3
    invlpg [0x50000]
    invlpg [0x51000]
    out DATA_PORT, eax
    OUTR ebx
    OUTR ecx
    OUTR edx
    OUTR esi
    OUTR edi
    OUTR [0x50FF8]
    OUTR [0x50FFC]
    OUTR [0x51000]
    OUTR [0x51004]
    fnstsw ax
    movzx eax, ax
    out DATA_PORT, eax
%endmacro
body:
    mov eax, CODE_BASE + idt + 0x70
    mov dword [eax], 0x00080000 | (pf4 - $$)
    mov dword [eax + 4], 0x00008E00
    mov eax, cr0
    or eax, 0x10000
    mov cr0, eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, mov [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, mov [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, mov [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, mov [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, mov [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, mov [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, mov [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, mov [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, mov [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, mov [ebx + 0xF], ax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, mov [ebx + 0xF], ax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, mov [ebx + 0xF], ax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, mov dword [ebx + 0xD], 0xA5A5A5A5
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, mov dword [ebx + 0xD], 0xA5A5A5A5
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, mov dword [ebx + 0xD], 0xA5A5A5A5
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, add [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, add [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, add [ebx + 0xD], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, adc [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, adc [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, adc [ebx + 0xD], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, sbb [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, sbb [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, sbb [ebx + 0xD], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 1, {nop}, xor [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 2, {nop}, xor [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P0, 2, {nop}, xor [ebx + 0xD], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 1, {nop}, and [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 2, {nop}, and [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P0, 2, {nop}, and [ebx + 0xD], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 1, {nop}, or [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 2, {nop}, or [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P0, 2, {nop}, or [ebx + 0xD], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, sub [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, sub [ebx + 0xD], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, sub [ebx + 0xD], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, add [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, add [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, add [ebx + 0xF], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, adc [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, adc [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, adc [ebx + 0xF], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, sbb [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, sbb [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, sbb [ebx + 0xF], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 1, {nop}, xor [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 2, {nop}, xor [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P0, 2, {nop}, xor [ebx + 0xF], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 1, {nop}, and [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 2, {nop}, and [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P0, 2, {nop}, and [ebx + 0xF], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 1, {nop}, or [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P1, 2, {nop}, or [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCC5
    PG P0, 2, {nop}, or [ebx + 0xF], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, sub [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, sub [ebx + 0xF], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, sub [ebx + 0xF], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, adc dword [ebx + 0xE], 0x1234567
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, adc dword [ebx + 0xE], 0x1234567
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, adc dword [ebx + 0xE], 0x1234567
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, adc word [ebx + 0xF], byte 1
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, adc word [ebx + 0xF], byte 1
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, adc word [ebx + 0xF], byte 1
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, add word [ebx + 0xF], ax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, add word [ebx + 0xF], ax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, add word [ebx + 0xF], ax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, inc dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, inc dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, inc dword [ebx + 0xE]
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, inc word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, inc word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, inc word [ebx + 0xF]
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, dec dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, dec dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, dec dword [ebx + 0xE]
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, dec word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, dec word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, dec word [ebx + 0xF]
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, not dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, not dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, not dword [ebx + 0xE]
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, not word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, not word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, not word [ebx + 0xF]
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, neg dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, neg dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, neg dword [ebx + 0xE]
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, neg word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, neg word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, neg word [ebx + 0xF]
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, xchg [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, xchg [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, xchg [ebx + 0xE], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, xchg [ebx + 0xF], ax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, xchg [ebx + 0xF], ax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, xchg [ebx + 0xF], ax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, xadd [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, xadd [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, xadd [ebx + 0xE], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, lock xadd [ebx + 0xD], edx
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, lock xadd [ebx + 0xD], edx
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, lock xadd [ebx + 0xD], edx
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, cmpxchg [ebx + 0xE], edx
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, cmpxchg [ebx + 0xE], edx
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, cmpxchg [ebx + 0xE], edx
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {mov eax, [cs:$-$+0x600]}, cmpxchg [ebx + 0xE], edx
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {mov eax, [cs:$-$+0x600]}, cmpxchg [ebx + 0xE], edx
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {mov eax, [cs:$-$+0x600]}, cmpxchg [ebx + 0xE], edx
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xC5
    PG P1, 1, {nop}, shld [ebx + 0xE], eax, 8
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xC5
    PG P1, 2, {nop}, shld [ebx + 0xE], eax, 8
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xC5
    PG P0, 2, {nop}, shld [ebx + 0xE], eax, 8
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0xC5
    PG P1, 1, {nop}, shrd [ebx + 0xD], eax, cl
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xC5
    PG P1, 2, {nop}, shrd [ebx + 0xD], eax, cl
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xC5
    PG P0, 2, {nop}, shrd [ebx + 0xD], eax, cl
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {nop}, rcl dword [ebx + 0xE], 1
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {nop}, rcl dword [ebx + 0xE], 1
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {nop}, rcl dword [ebx + 0xE], 1
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {nop}, rol word [ebx + 0xF], 1
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {nop}, rol word [ebx + 0xF], 1
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {nop}, rol word [ebx + 0xF], 1
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {nop}, shl dword [ebx + 0xD], 1
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {nop}, shl dword [ebx + 0xD], 1
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {nop}, shl dword [ebx + 0xD], 1
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {nop}, sar dword [ebx + 0xD], cl
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {nop}, sar dword [ebx + 0xD], cl
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {nop}, sar dword [ebx + 0xD], cl
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {nop}, rcr dword [ebx + 0xE], cl
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {nop}, rcr dword [ebx + 0xE], cl
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {nop}, rcr dword [ebx + 0xE], cl
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {nop}, ror dword [ebx + 0xE], 4
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {nop}, ror dword [ebx + 0xE], 4
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {nop}, ror dword [ebx + 0xE], 4
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {nop}, bts dword [ebx + 0xE], 5
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {nop}, bts dword [ebx + 0xE], 5
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {nop}, bts dword [ebx + 0xE], 5
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {mov eax, 32}, bts dword [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {mov eax, 32}, bts dword [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {mov eax, 32}, bts dword [ebx + 0xE], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {nop}, btr dword [ebx + 0xE], 5
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {nop}, btr dword [ebx + 0xE], 5
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {nop}, btr dword [ebx + 0xE], 5
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {mov eax, 32}, btr dword [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {mov eax, 32}, btr dword [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {mov eax, 32}, btr dword [ebx + 0xE], eax
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {nop}, btc dword [ebx + 0xE], 5
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {nop}, btc dword [ebx + 0xE], 5
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {nop}, btc dword [ebx + 0xE], 5
%define EMSK 5
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 1, {mov eax, 32}, btc dword [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P1, 2, {mov eax, 32}, btc dword [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0x1
    PG P0, 2, {mov eax, 32}, btc dword [ebx + 0xE], eax
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, movsd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, movsd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, movsd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {mov edi, 0x50FFF}, movsw
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {mov edi, 0x50FFF}, movsw
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {mov edi, 0x50FFF}, movsw
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {mov esi, 0x50FFC}, movsd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {mov esi, 0x50FFC}, movsd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {mov esi, 0x50FFC}, movsd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, stosd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, stosd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, stosd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {mov edi, 0x50FFF}, stosw
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {mov edi, 0x50FFF}, stosw
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {mov edi, 0x50FFF}, stosw
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {mov edi, 0x50FFB}, rep movsd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {mov edi, 0x50FFB}, rep movsd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {mov edi, 0x50FFB}, rep movsd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {mov edi, 0x50FFE}, rep movsb
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {mov edi, 0x50FFE}, rep movsb
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {mov edi, 0x50FFE}, rep movsb
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {mov edi, 0x50FF6}, rep stosd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {mov edi, 0x50FF6}, rep stosd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {mov edi, 0x50FF6}, rep stosd
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, push dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 2, {nop}, push dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 2, {nop}, push dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, mov eax, [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 1, {nop}, mov eax, [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P1, 1, {nop}, mov ax, [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFFFFF
%define FMSK 0xCD5
    PG P0, 1, {nop}, mov ax, [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, sgdt [ebx + 0xB]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, sgdt [ebx + 0xB]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, sgdt [ebx + 0xB]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, sidt [ebx + 0xD]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, sidt [ebx + 0xD]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, sidt [ebx + 0xD]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fst dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fst dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fst dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fstp dword [ebx + 0xD]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fstp dword [ebx + 0xD]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fstp dword [ebx + 0xD]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fst qword [ebx + 0xC]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fst qword [ebx + 0xC]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fst qword [ebx + 0xC]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fstp qword [ebx + 0xB]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fstp qword [ebx + 0xB]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fstp qword [ebx + 0xB]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fstp qword [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fstp qword [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fstp qword [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fstp tword [ebx + 0xA]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fstp tword [ebx + 0xA]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fstp tword [ebx + 0xA]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fstp tword [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fstp tword [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fstp tword [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fistp dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fistp dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fistp dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fistp word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fistp word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fistp word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fistp qword [ebx + 0xC]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fistp qword [ebx + 0xC]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fistp qword [ebx + 0xC]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fbstp [ebx + 0xD]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fbstp [ebx + 0xD]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fbstp [ebx + 0xD]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fnstcw [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fnstcw [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fnstcw [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fnstsw [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 2, {nop}, fnstsw [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 2, {nop}, fnstsw [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fadd dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 1, {nop}, fadd dword [ebx + 0xE]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fld qword [ebx + 0xC]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 1, {nop}, fld qword [ebx + 0xC]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fld tword [ebx + 0xA]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 1, {nop}, fld tword [ebx + 0xA]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P1, 1, {nop}, fild word [ebx + 0xF]
%define EMSK 7
%define CMSK 0xFFFFF000
%define FMSK 0xCD5
    PG P0, 1, {nop}, fild word [ebx + 0xF]

    mov al, 1
    out STATUS_PORT, al
    hlt
