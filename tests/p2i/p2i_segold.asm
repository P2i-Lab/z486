; p2i_segold.asm - P2i Lab (2026-12-22): segment loads whose selector is null or lies past its table, behind an older test and beside an absent page.
; A: LAR, LSL, VERR, VERW of a 386 call gate, then a null far pointer (LES, LDS, LFS, LGS): the offset must be loaded; and null loads by MOV and
;    POP, behind which the segment must refuse an access (#GP(0)).
; B: a selector past the LDT's limit, its descriptor on a page that is not there: #GP(selector), or ZF clear for LAR and VERR, never a page fault.
; C: null selectors while the page of the GDT's entry 0 is not there: no fault, the entry is not read.
; Words on port E4: the case's number, then its results; a fault: FA0000vv, its error code, CR2.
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
; one far pointer load behind one test of the gate: %1 the test's instruction, %2 the load, %3 its register, %4 its segment
%macro GATELOAD 4+
    BEGIN
    DSDS
    mov ecx, 0x30
    mov dword [FARP], 0x12345678
    mov word [FARP + 4], 0
    mov %3, 0xAAAAAAAA
    %1 
    %2 %3, [FARP]
    mov ebx, %3
    OUTR ebx
    mov ax, %4
    movzx eax, ax
    out DATA_PORT, eax
%endmacro
align 16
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
    ; ---- A
%macro FOUR 1
    GATELOAD {%1}, les, edi, es
    GATELOAD {%1}, lfs, esi, fs
    GATELOAD {%1}, lgs, ebp, gs
    GATELOAD {%1}, lds, edx, ds
%endmacro
    FOUR {lar ebx, cx}
    FOUR {lsl ebx, ecx}
    FOUR {verr cx}
    FOUR {verw cx}
    ; the null loads by MOV and POP behind the gate, then an access
%macro NULLMOV 2                            ; segment, its way
    BEGIN
    DSDS
    mov ax, 0x20
    mov %1, ax
    mov ecx, 0x30
    xor edx, edx
    push edx
    lar ebx, cx
%if %2
    pop %1
%else
    mov %1, dx
    pop edx
%endif
    mov ax, %1
    movzx eax, ax
    out DATA_PORT, eax
    TRY mov eax, [%1:0]
%endmacro
    NULLMOV es, 0
    NULLMOV es, 1
    NULLMOV fs, 0
    NULLMOV fs, 1
    NULLMOV gs, 0
    NULLMOV gs, 1
    DSDS
    ; ---- D: a load that fails leaves its segment and its register as they were
%macro FAILS 3+                             ; selector, segment, the load
    BEGIN
    DSDS
    mov ax, 0x20
    mov %2, ax
    mov dword [ss:FARP], 0x12345678
    mov word [ss:FARP + 4], %1
    mov ecx, %1
    mov edi, 0xAAAAAAAA
    TRY %3
    mov ax, %2
    movzx eax, ax
    out DATA_PORT, eax
    OUTR edi
    DSDS
%endmacro
%assign SEL 0x40
%rep 2                                      ; not present, execute only
    FAILS SEL, es, les edi, [ss:FARP]
    FAILS SEL, fs, lfs edi, [ss:FARP]
    FAILS SEL, gs, lgs edi, [ss:FARP]
    FAILS SEL, ds, lds edi, [ss:FARP]
    FAILS SEL, es, mov es, cx
    FAILS SEL, fs, mov fs, cx
    FAILS SEL, gs, mov gs, [ss:FARP + 4]
%assign SEL SEL + 8
%endrep
    FAILS 0x0400, fs, lfs edi, [ss:FARP]    ; past the GDT
    FAILS 0x0400, gs, lgs edi, [ss:FARP]
    FAILS 0x0400, es, les edi, [ss:FARP]
    FAILS 0x40, ds, lss edi, [ss:FARP]      ; #SS
    FAILS 0x23, ds, lss edi, [ss:FARP]      ; RPL 3
    FAILS 0x00, ds, lss edi, [ss:FARP]      ; null
    BEGIN
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    OUTR esp
    ; ---- B: page 30000h away
    mov dword [PTAB + 0x30 * 4], 0
    invlpg [0x30000]
%macro PASTLDT 1+
    BEGIN
    DSDS
    mov dword [FARP], 0x12345678
    mov word [FARP + 4], 0x100C
    invlpg [0x30000]
    mov ecx, 0x100C
    mov edi, 0xAAAAAAAA
    TRY %1
    OUTR edi
    DSDS
    mov ax, es
    movzx eax, ax
    out DATA_PORT, eax
%endmacro
    PASTLDT mov es, cx
    PASTLDT mov es, [FARP + 4]
    PASTLDT les edi, [FARP]
    PASTLDT lds edi, [FARP]
    PASTLDT lfs edi, [FARP]
    PASTLDT lss edi, [FARP]
    PASTLDT mov ss, cx
    PASTLDT jmp dword 0x100C:0
    PASTLDT call dword 0x100C:0
    PASTLDT jmp far [FARP]
    PASTLDT int 0x30
    PASTLDT lldt cx
    PASTLDT ltr cx
%macro PUSHPOP 1
    BEGIN
    DSDS
    invlpg [0x30000]
    push dword 0x100C
    TRY pop %1
    OUTR esp
    mov esp, 0x38000
%endmacro
    PUSHPOP es
    PUSHPOP fs
    PUSHPOP ss
    BEGIN
    invlpg [0x30000]
    push dword 0x100C
    push dword 0
    TRY retf
    OUTR esp
    mov esp, 0x38000
    BEGIN
    invlpg [0x30000]
    pushfd
    push dword 0x100C
    push dword 0
    TRY iretd
    OUTR esp
    mov esp, 0x38000
%macro FLAGZ 1+
    BEGIN
    invlpg [0x30000]
    mov ecx, 0x100C
    mov ebx, 0xBBBBBBBB
    cmp ebx, ebx
    TRY %1
    setz al
    movzx eax, al
    out DATA_PORT, eax
    OUTR ebx
%endmacro
    FLAGZ lar ebx, ecx
    FLAGZ lsl ebx, ecx
    FLAGZ verr cx
    FLAGZ verw cx
    ; an entry just inside the limit whose descriptor is wholly there: a null descriptor, #GP(selector)
    BEGIN
    mov ecx, 0x0FFC
    TRY mov es, cx
    ; ---- C: the GDT on two pages, the first one (entry 0) away
    mov esi, CODE_BASE + gdt
    mov edi, GDT2
    mov ecx, (gdt_end - gdt) / 4
    mov ax, 0x10
    mov es, ax
    rep movsd
    mov dword [PTAB + 0x31 * 4], 0
    invlpg [0x31000]
    lgdt [cs:gdt2_desc]
%macro NULLC 1+
    BEGIN
    DSDS
    mov dword [FARP], 0x12345678
    mov word [FARP + 4], 0
    mov ax, 0x20
    mov es, ax
    mov fs, ax
    invlpg [0x31000]
    xor ecx, ecx
    mov edi, 0xAAAAAAAA
    TRY %1
    OUTR edi
    DSDS
    mov ax, es
    shl eax, 16
    mov ax, fs
    out DATA_PORT, eax
%endmacro
    NULLC mov es, cx
    NULLC mov es, [FARP + 4]
    NULLC les edi, [FARP]
    NULLC lds edi, [FARP]
    NULLC lfs edi, [FARP]
    NULLC mov ss, cx
    NULLC lss edi, [FARP]
    NULLC lldt cx
    NULLC ltr cx
    BEGIN
    push dword 0
    invlpg [0x31000]
    TRY pop es
    OUTR esp
    mov esp, 0x38000
    BEGIN
    invlpg [0x31000]
    xor ecx, ecx
    TRY lar ebx, ecx
    setz al
    movzx eax, al
    out DATA_PORT, eax
    ; the ordinary loads there
    BEGIN
    mov ax, 0x38
    mov es, ax
    mov al, [es:0]
    mov ax, es
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, [GDT2 + 0x38 + 4]
    out DATA_PORT, eax
    mov al, 1
    out STATUS_PORT, al
    hlt
