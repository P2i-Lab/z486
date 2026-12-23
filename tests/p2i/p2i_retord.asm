; p2i_retord: RETF and IRETD to an outer level with several things wrong at once: the order in which they are looked at (retord). The words demanded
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
; a return to an outer level with several things wrong at once: which one is told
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
    DESC CODE_BASE, 0x000FF, 0xFB, 0x4      ; A8 code, level 3, limit FFh
    DESC CODE_BASE, 0xFFFFF, 0x7B, 0xC      ; B0 code, level 3, not present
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
%macro ORD 5                                ; iretd / retf / retf n, CS, EIP, SS, where ESP and SS lie: 0 a page that is there, 1 one that is not, 2 only SS on it
    BEGIN
    mov dword [ss:RESUME], %%n
    or dword [PTAB + 0x38 * 4], 1
    invlpg [0x38000]
%if %5 == 2
    mov esp, 0x38004
%else
    mov esp, 0x38008
%endif
    push dword %4
    push dword 0x35000
%ifidn %1, retf8
    push dword 0xDEAD0001
    push dword 0xDEAD0002
%endif
%ifidn %1, iretd
    push dword 0x3002
%endif
    push dword %2
    push dword %3
%if %5
    and dword [PTAB + 0x38 * 4], ~1
    invlpg [0x38000]
%endif
%ifidn %1, retf8
    retf 8
%else
    %1
%endif
%%n: mov ax, 0x10
    mov ss, ax
    mov esp, 0x36000
    mov eax, 0x55
    out DATA_PORT, eax
%endmacro
l3: mov eax, 0xB3000000
    mov ax, ss
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    int 0x30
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
    mov ax, 0x10
    mov ds, ax
%macro SSES 4
    ORD %1, %2, %3, 0x23, %4
    ORD %1, %2, %3, 0, %4
    ORD %1, %2, %3, 0x20, %4
    ORD %1, %2, %3, 0x3B, %4
    ORD %1, %2, %3, 0x1B, %4
%endmacro
%macro CSES 2
    SSES %1, 0x1B, l3, %2                   ; good
    SSES %1, 0xAB, 0x200, %2                ; beyond the limit
    SSES %1, 0xB3, l3, %2                   ; not present
    SSES %1, 0x43, l3, %2                   ; of another level
    SSES %1, 0x23, l3, %2                   ; data
    SSES %1, 0xFB, l3, %2                   ; beyond the table
    SSES %1, 0x4B, l3, %2                   ; conforming
%endmacro
%macro ALL 1
    CSES %1, 0
    CSES %1, 1
    CSES %1, 2
%endmacro
    ALL iretd
    ALL retf
    ALL retf8
    or dword [PTAB + 0x38 * 4], 1
    invlpg [0x38000]

    mov al, 1
    out STATUS_PORT, al
    hlt
