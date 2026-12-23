; p2i_pfpf: a page fault while a page fault or another fault is delivered, and the error codes. The words demanded are ours; those of a real Intel
; processor (i5, /dev/kvm) differ in cases 4 9 e (hexadecimal): the i5 asks for the write of a read-modify-write at once.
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
; a page fault while a page fault is delivered: the double fault, its error code (0), what it pushes; and a #DF that cannot be delivered is not here
    jmp near body
G2   equ 0x24000                            ; the GDT: 24000h, and its second page 25000h
TSS  equ 0x26FF4                            ; ESP0 and SS0 on one page, ESP1 and SS1 on the next
NIDT equ 0x2D000 - 14 * 8                   ; entries 0-13 on one page, 14... on the next
align 8
g2:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 18 code, level 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 20 data, level 3
    DESC TSS, 0x67, 0x89, 0x0               ; 28 task
    DESC CODE_BASE, 0xFFFFF, 0xBB, 0xC      ; 30 code, level 1
    DESC 0, 0xFFFFF, 0xB3, 0xC              ; 38 data, level 1
    DESC CODE_BASE, 0xFFFFF, 0x9A, 0xC      ; 40 code, level 0, not accessed
    DESC CODE_BASE, 0xFFFFF, 0xBA, 0xC      ; 48 code, level 1, not accessed
    DESC 0, 0xFFFFF, 0xB2, 0xC              ; 50 data, level 1, not accessed
    DESC 0x20000, 0x0FFFF, 0xB3, 0x0        ; 58 a 16-bit stack, level 1
g2_end:
h2:                                         ; the second page: 1000...
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 1008 code, level 0
    DESC CODE_BASE, 0xFFFFF, 0xBB, 0xC      ; 1010 code, level 1
    DESC 0, 0xFFFFF, 0xB3, 0xC              ; 1018 data, level 1
h2_end:
g2d: dw 0x1FFF
    dd G2
nid: dw 0x31 * 8 - 1
    dd NIDT
%macro HF 2                                 ; handler with an error code
%1: mov eax, 0xFB000000 + %2
    jmp near show
%endmacro
HF h08, 0x08
HF h0a, 0x0A
HF h0b, 0x0B
HF h0c, 0x0C
HF h0d, 0x0D
h0e: cli
    mov eax, cr2
    out DATA_PORT, eax
    mov eax, 0xFB00000E
    jmp near show
h1e: mov eax, 0xF100000E                    ; the page fault, delivered at level 1
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov eax, [ss:esp + 4]
    out DATA_PORT, eax
    int 0x30
h30: push dword 0
    mov eax, 0xFB000030
show:                                       ; vector, error code, CS, EIP - the case's instruction, flags, how much was pushed, the outer ESP and SS
    push eax
    mov ax, 0x10
    mov ds, ax
    pop eax
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov eax, [ss:esp + 4]
    out DATA_PORT, eax
    mov eax, [ss:esp]
    sub eax, [ss:0x20200]
    out DATA_PORT, eax
    mov eax, [ss:esp + 8]
    and eax, 0x13700
    out DATA_PORT, eax
    mov ebx, esp
    mov eax, 0x37000
    sub eax, ebx
    out DATA_PORT, eax
    test byte [ss:esp + 4], 3
    jz short .in
    mov eax, [ss:esp + 12]
    out DATA_PORT, eax
    mov eax, [ss:esp + 16]
    out DATA_PORT, eax
.in: mov ax, 0x10
    mov ss, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov esp, 0x36000
    jmp dword [ss:RESUME]
%macro GT 3                                 ; vector, selector, handler
    mov dword [ss:NIDT + (%1) * 8], ((%2) << 16) | (%3 - $$)
    mov dword [ss:NIDT + (%1) * 8 + 4], 0x0000EE00
%endmacro
%macro PG 2                                 ; page, its low bits
    mov dword [ss:PTAB + ((%1) >> 12) * 4], (%1) | (%2)
%endmacro
%macro GO 3                                 ; level, ESP, target
%if %1 = 0
    mov esp, %2
    jmp near %3
%elif %1 = 1
    push dword 0x39
    push dword %2
    push dword 0x3002
    push dword 0x31
    push dword %3
    iretd
%else
    push dword 0x23
    push dword %2
    push dword 0x3002
    push dword 0x1B
    push dword %3
    iretd
%endif
%endmacro
; level of the first fault, its ESP, the #PF gate's selector, its handler, the #DF gate's selector, the pages (a macro), the first instruction
%macro CS1 7+
    BEGIN
    mov dword [ss:RESUME], %%n
    mov dword [ss:0x20200], %%f
    mov esp, 0x36000
    GT 14, %3, %4
    GT 8, %5, h08
    PG 0x23000, 0
    PG 0x22000, 5
    %6
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x77778888
    GO %1, %2, %%f
%%f: %7
    int 0x30
%%n: PG 0x22000, 7
    PG 0x23000, 7
    PG 0x24000, 7
    PG 0x25000, 7
    PG 0x26000, 7
    PG 0x27000, 7
    PG 0x2C000, 7
    PG 0x2D000, 7
    PG 0x2E000, 7
    PG 0x2F000, 7
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:TSS + 12], 0x2F000
    mov dword [ss:TSS + 16], 0x39
%endmacro
%macro P_no 0
%endmacro
%macro P_idt 0                              ; the #PF gate's page is not there
    PG 0x2D000, 0
%endmacro
%macro P_gdt 0                              ; the GDT's second page is not there
    PG 0x25000, 0
%endmacro
%macro P_ro 0                               ; the GDT's first page may not be written
    PG 0x24000, 5
%endmacro
%macro P_stk 0                              ; the stack of level 1
    PG 0x2E000, 0
%endmacro
%macro P_stkr 0                             ; ... may not be written
    PG 0x2E000, 5
%endmacro
%macro P_tss 0                              ; ESP1 and SS1
    PG 0x27000, 0
%endmacro
%macro P_ss1 0                              ; SS1's descriptor on a page that is not there
    mov dword [ss:TSS + 16], 0x1019
    PG 0x25000, 0
%endmacro
%macro P_ssr 0                              ; SS1's descriptor is to be marked, and may not be
    mov dword [ss:TSS + 16], 0x51
    PG 0x24000, 5
%endmacro
%macro P_s16 0                              ; level 1's stack is one of 64 KB with a base of its own
    mov dword [ss:TSS + 12], 0xF000
    mov dword [ss:TSS + 16], 0x59
    PG 0x2E000, 0
%endmacro
%macro P_s16r 0
    P_s16
    PG 0x2E000, 5
%endmacro
; the five first faults of a level
%macro F5 6
    CS1 %1, %2, %3, %4, %5, %6, mov eax, [ss:0x23004]
    CS1 %1, %2, %3, %4, %5, %6, mov [ss:0x23004], eax
    CS1 %1, %2, %3, %4, %5, %6, mov [ss:0x22004], eax
    CS1 %1, %2, %3, %4, %5, %6, add [ss:0x23008], eax
    CS1 %1, %2, %3, %4, %5, %6, call near 0x13000
%endmacro
body:
    mov esi, CODE_BASE + g2
    mov edi, G2
    mov ecx, (g2_end - g2) / 4
    rep movsd
    mov esi, CODE_BASE + h2
    mov edi, G2 + 0x1000
    mov ecx, (h2_end - h2) / 4
    rep movsd
    lgdt [cs:g2d]
    mov edi, NIDT
    mov ecx, 0x31 * 2
    xor eax, eax
    rep stosd
    mov edi, TSS
    mov ecx, 0x1A
    rep stosd
    mov dword [TSS + 4], 0x37000
    mov dword [TSS + 8], 0x10
    mov dword [TSS + 12], 0x2F000
    mov dword [TSS + 16], 0x39
    mov ax, 0x28
    ltr ax
    xor eax, eax
    lldt ax
    GT 0x0A, 0x08, h0a
    GT 0x0B, 0x08, h0b
    GT 0x0C, 0x08, h0c
    GT 0x0D, 0x08, h0d
    GT 0x30, 0x08, h30
    lidt [cs:nid]
    mov eax, cr0
    or eax, 0x10000
    mov cr0, eax
    F5 0, 0x36000, 0x08, h0e, 0x08, P_no    ; 1-5: no second fault
    F5 3, 0x35000, 0x08, h0e, 0x08, P_no
    F5 3, 0x35000, 0x30, h1e, 0x08, P_no
    F5 0, 0x36000, 0x08, h0e, 0x08, P_idt   ; 10...
    F5 1, 0x35000, 0x08, h0e, 0x08, P_idt
    F5 3, 0x35000, 0x08, h0e, 0x08, P_idt
    F5 0, 0x36000, 0x1008, h0e, 0x08, P_gdt
    F5 1, 0x35000, 0x1010, h1e, 0x08, P_gdt
    F5 3, 0x35000, 0x1008, h0e, 0x08, P_gdt
    F5 3, 0x35000, 0x1010, h1e, 0x08, P_gdt
    F5 0, 0x36000, 0x40, h0e, 0x08, P_ro
    F5 1, 0x35000, 0x48, h1e, 0x08, P_ro
    F5 3, 0x35000, 0x40, h0e, 0x08, P_ro
    F5 3, 0x35000, 0x48, h1e, 0x08, P_ro
    F5 3, 0x35000, 0x30, h1e, 0x08, P_stk
    F5 3, 0x35000, 0x30, h1e, 0x08, P_stkr
    F5 1, 0x2F000, 0x30, h1e, 0x08, P_stk
    F5 1, 0x2F000, 0x30, h1e, 0x08, P_stkr
    F5 1, 0x2F00C, 0x30, h1e, 0x08, P_stk   ; the frame across the pages
    F5 3, 0x35000, 0x30, h1e, 0x08, P_tss
    F5 3, 0x35000, 0x30, h1e, 0x08, P_ss1
    F5 3, 0x35000, 0x30, h1e, 0x08, P_ssr
    F5 3, 0x35000, 0x30, h1e, 0x08, P_s16
    F5 3, 0x35000, 0x30, h1e, 0x08, P_s16r
    mov dword [ss:0x20200], 0
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]

    mov al, 1
    out STATUS_PORT, al
    hlt
