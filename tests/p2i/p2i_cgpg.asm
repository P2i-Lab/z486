; p2i_cgpg: call gates, their target, their stack and their parameters at page edges and in pages that are not there or refuse the access. The words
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
; a call through a gate to an inner level writes nothing on the outer stack: its page below absent, read only, the segment's start
    jmp near body
G2  equ 0x24000
TSS equ 0x25000
align 8
g2:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 18 code, level 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 20 data, level 3
    DESC TSS, 0x67, 0x89, 0x0               ; 28 task
    DESC CODE_BASE, 0xFFFFF, 0x1B, 0xC      ; 30 code, not present
    DESC 0, 0xFFFFF, 0x73, 0xC              ; 38 data, level 3, not present
    DESC CODE_BASE, 0x000FF, 0x9B, 0x4      ; 40 code, level 0, limit FFh
    DESC CODE_BASE, 0xFFFFF, 0x9F, 0xC      ; 48 conforming code, level 0
    DESC 0x20000, 0x0FFFF, 0x93, 0x0        ; 50 a 16-bit stack
    DESC 0x20000, 0x000FF, 0x93, 0x4        ; 58 a 32-bit stack, limit FFh
    GATE 0x00, cg0, 0xEC                    ; 60 gates: null code segment
    GATE 0xF8, cg0, 0xEC                    ; 68   beyond the table
    GATE 0x10, cg0, 0xEC                    ; 70   data
    GATE 0x30, cg0, 0xEC                    ; 78   not present
    GATE 0x40, 0x200, 0xEC                  ; 80   offset beyond the limit
    GATE 0x08, cg0, 0x6C                    ; 88   the gate itself not present
    GATE 0x08, cg0, 0xEC                    ; 90   good, level 0
    GATE 0x48, cg0, 0xEC                    ; 98   good, conforming
    GATE 0x1B, cg3, 0xEC                    ; A0   to level 3 code
    dw cg16 - $$, 0x08, 0xE400, 0           ; A8 286 gate, level 0
    dw cg2p - $$, 0x08, 0xEC02, (cg2p - $$) >> 16 ; B0 gate with two parameters
    DESC 0x35000, 0x00FFF, 0xF3, 0x4        ; B8 level 3 stack of one page, 32-bit
    DESC 0x35000, 0x0FFFF, 0xF3, 0x0        ; C0 level 3 stack, 16-bit
g2_end:
g2d: dw g2_end - g2 - 1
    dd G2
cg0: mov eax, 0xCC000000
    mov ax, cs
    out DATA_PORT, eax
    mov eax, [ss:esp + 4]
    out DATA_PORT, eax
    retf
cg3: jmp short cg0
cg16: mov eax, 0xCC160000
    mov ax, cs
    out DATA_PORT, eax
    mov eax, [ss:esp + 4]
    out DATA_PORT, eax
    o16 retf
cg2p: mov eax, 0xCC200000
    mov ax, cs
    out DATA_PORT, eax
    mov eax, [ss:esp + 8]
    out DATA_PORT, eax
    mov eax, [ss:esp + 12]
    out DATA_PORT, eax
    retf 8
%macro IDTG 2                               ; vector, handler: a gate that level 3 may use
    mov dword [CODE_BASE + idt + %1 * 8], 0x00080000 | (%2 - $$)
    mov dword [CODE_BASE + idt + %1 * 8 + 4], 0x0000EE00
%endmacro
%macro HF 2                                 ; handler with an error code
%1: mov eax, 0xFB000000 + %2
    jmp near show
%endmacro
HF h0a, 0x0A
HF h0b, 0x0B
HF h0c, 0x0C
HF h0d, 0x0D
HF h0e, 0x0E
h30:                                        ; INT 30h from level 3: the end of a case
    push dword 0
    mov eax, 0xFB000030
show:
    push eax
    mov ax, 0x10
    mov ds, ax
    pop eax
    out DATA_PORT, eax
    pop eax                                 ; the error code
    out DATA_PORT, eax
    mov eax, [ss:esp + 4]                   ; CS
    out DATA_PORT, eax
    mov ebx, esp
    mov eax, 0x37000                        ; how much was pushed: on which stack
    sub eax, ebx
    out DATA_PORT, eax
    test byte [ss:esp + 4], 3
    jz short .in
    mov eax, [ss:esp + 16]                  ; the outer SS
    out DATA_PORT, eax
.in: mov ax, 0x10
    mov ss, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov esp, 0x36000
    jmp dword [ss:RESUME]
%macro T 1+                                 ; one instruction at level 0 with a stack of its own
    BEGIN
    mov dword [ss:RESUME], %%n
    mov esp, 0x36000
    %1
%%n: mov ax, 0x10
    mov ss, ax
    mov esp, 0x36000
    mov eax, 0x55
    out DATA_PORT, eax
%endmacro
%macro OUTER 3+                             ; IRETD / RETF, the data segments' selector, what level 3 does then
    BEGIN
    mov dword [ss:RESUME], %%n
    mov esp, 0x36000
    mov ax, %2
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    push dword 0x23
    push dword 0x35000
%ifidn %1, iretd
    push dword 0x3002
%endif
    push dword 0x1B
    push dword %%o
    %1
%%o: %3
    int 0x30
%%n:
%endmacro
%macro BADSS 2                              ; IRETD / RETF, the SS
    BEGIN
    mov dword [ss:RESUME], %%n
    mov esp, 0x36000
    push dword %2
    push dword 0x35000
%ifidn %1, iretd
    push dword 0x3002
%endif
    push dword 0x1B
    push dword %%o
    %1
%%o: mov eax, 0xBAD
    out DATA_PORT, eax
    int 0x30
%%n: mov eax, 0x55
    out DATA_PORT, eax
%endmacro
%macro SEGV 1
    mov eax, 0xAA0000
    mov ax, %1
    out DATA_PORT, eax
%endmacro
body:
    mov esi, CODE_BASE + g2
    mov edi, G2
    mov ecx, (g2_end - g2) / 4
    rep movsd
    lgdt [cs:g2d]
    mov edi, TSS
    mov ecx, 0x1A
    xor eax, eax
    rep stosd
    mov dword [TSS + 4], 0x37000
    mov dword [TSS + 8], 0x10
    mov ax, 0x28
    ltr ax
    xor eax, eax
    lldt ax
    IDTG 0x0A, h0a
    IDTG 0x0B, h0b
    IDTG 0x0C, h0c
    IDTG 0x0D, h0d
    IDTG 0x0E, h0e
    IDTG 0x30, h30

%macro PG 2                                 ; page, its entry's low bits
    mov dword [PTAB + %1 * 4], (%1 << 12) | %2
    mov eax, cr3
    mov cr3, eax
%endmacro
%macro LV3 3+                               ; SS and ESP of level 3, what it does
    BEGIN
    mov dword [ss:RESUME], %%n
    mov esp, 0x36000
    push dword %1
    push dword %2
    push dword 0x3002
    push dword 0x1B
    push dword %%o
    iretd
%%o: %3
    int 0x30
%%n:
%endmacro
    mov dword [0x35000], 0x35350000
    mov dword [0x35004], 0x35350004
%macro SET 2                                ; SS and ESP: every way to another level, and to the same one
    LV3 %1, %2, call 0x93:0
    LV3 %1, %2, call 0xAB:0
    LV3 %1, %2, call 0xB3:0
    LV3 %1, %2, call 0xA3:0
    LV3 %1, %2, int 0x30
    LV3 %1, %2, call 0x1B:cg0
    LV3 %1, %2, call word 0x93:0
%endmacro
    SET 0x23, 0x35000                       ; all there
    PG 0x34, 6                              ; the page below the stack is absent
    SET 0x23, 0x35000
    SET 0x23, 0x35002
    PG 0x34, 5                              ; read only
    SET 0x23, 0x35000
    SET 0x23, 0x35002
    PG 0x34, 3                              ; the supervisor's
    SET 0x23, 0x35000
    PG 0x34, 7
    SET 0xBB, 0                             ; nothing below in the segment
    SET 0xBB, 2
    SET 0xC3, 0                             ; 16-bit stack: below 0 is its end
    SET 0xC3, 2

    mov al, 1
    out STATUS_PORT, al
    hlt
