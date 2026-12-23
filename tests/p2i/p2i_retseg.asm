; p2i_retseg: RETF and IRETD to an outer level: which data segments are emptied, the Accessed bits, the order of the writes (far2). The words demanded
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
; returns to an outer level: the data segments, the levels, the frames, the first instruction out there, the Accessed bits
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
    GATE 0x1F8, cg0, 0xEC                   ; 68   beyond the table
    GATE 0x10, cg0, 0xEC                    ; 70   data
    GATE 0x30, cg0, 0xEC                    ; 78   not present
    GATE 0x40, 0x200, 0xEC                  ; 80   offset beyond the limit
    GATE 0x08, cg0, 0x6C                    ; 88   the gate itself not present
    GATE 0x08, cg0, 0xEC                    ; 90   good, level 0
    GATE 0x48, cg0, 0xEC                    ; 98   good, conforming
    GATE 0x1B, cg3, 0xEC                    ; A0   to level 3 code
    DESC 0, 0xFFFFF, 0xB3, 0xC              ; A8 data, level 1
    DESC 0, 0xFFFFF, 0xD3, 0xC              ; B0 data, level 2
    DESC CODE_BASE, 0xFFFFF, 0xBB, 0xC      ; B8 code, level 1
    DESC CODE_BASE, 0xFFFFF, 0xDB, 0xC      ; C0 code, level 2
    DESC 0, 0x0000F, 0x97, 0xC              ; C8 data, expand down, level 0
    DESC CODE_BASE, 0xFFFFF, 0xDF, 0xC      ; D0 conforming code, level 2
    DESC CODE_BASE, 0xFFFFF, 0xFF, 0xC      ; D8 conforming code, level 3
    DESC 0x30000, 0x0FFFF, 0xF3, 0x0        ; E0 a 16-bit stack, level 3
    DESC 0, 0xFFFFF, 0xF2, 0xC              ; E8 data, level 3, not accessed
    DESC CODE_BASE, 0xFFFFF, 0xFA, 0xC      ; F0 code, level 3, not accessed
    DESC CODE_BASE, 0x000FF, 0xFA, 0x4      ; F8 the same, limit FFh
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
h01: push dword 0
    mov eax, 0xFB000001
    jmp near show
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
%assign FL 0x3002
%macro FRM 4                                ; kind, CS, SS, target
%ifidn %1, iretd
    push dword %3
    push dword 0x35000
    push dword FL
    push dword %2
    push dword %4
    iretd
%elifidn %1, retf
    push dword %3
    push dword 0x35000
    push dword %2
    push dword %4
    retf
%elifidn %1, retf8
    push dword %3
    push dword 0x35000
    push dword 0xDEAD0001
    push dword 0xDEAD0002
    push dword %2
    push dword %4
    retf 8
%elifidn %1, iretw
    push word %3
    push word 0x5000
    push word FL
    push word %2
    push word %4
    iretw
%elifidn %1, retfw
    push word %3
    push word 0x5000
    push word %2
    push word %4
    o16 retf
%elifidn %1, retfw8
    push word %3
    push word 0x5000
    push dword 0xDEAD0001
    push dword 0xDEAD0002
    push word %2
    push word %4
    o16 retf 8
%endif
%endmacro
%macro SG 7-8+                              ; kind, CS, SS, ES, DS, FS, GS, the first instruction out there
    BEGIN
    mov dword [ss:RESUME], %%n
    mov esp, 0x36000
    mov dword [ss:0x35000], 0x11112222
    mov dword [ss:0x35004], 0x33334444
    mov dword [ss:0x5000], 0x55556666
    mov ax, %4
    mov es, ax
    mov ax, %5
    mov ds, ax
    mov ax, %6
    mov fs, ax
    mov ax, %7
    mov gs, ax
    mov eax, 0x77778888
    FRM %1, %2, %3, %%o
%%o: %8
    out DATA_PORT, eax
    mov ax, es
    shl eax, 16
    mov ax, ds
    out DATA_PORT, eax
    mov ax, fs
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    mov ax, cs
    shl eax, 16
    mov ax, ss
    out DATA_PORT, eax
    int 0x30
%%n:
%endmacro
%macro ACC 4                                ; kind, CS, SS, EIP: a return; then the access rights of E8, F0, F8
    BEGIN
    mov dword [ss:RESUME], %%n
    mov byte [ss:G2 + 0xE8 + 5], 0xF2
    mov byte [ss:G2 + 0xF0 + 5], 0xFA
    mov byte [ss:G2 + 0xF8 + 5], 0xFA
    mov esp, 0x36000
    FRM %1, %2, %3, %4
%%n: mov al, [ss:G2 + 0xE8 + 5]
    shl eax, 8
    mov al, [ss:G2 + 0xF0 + 5]
    shl eax, 8
    mov al, [ss:G2 + 0xF8 + 5]
    out DATA_PORT, eax
%endmacro
l3: mov eax, 0x60000D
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
    IDTG 0x01, h01
    IDTG 0x0A, h0a
    IDTG 0x0B, h0b
    IDTG 0x0C, h0c
    IDTG 0x0D, h0d
    IDTG 0x0E, h0e
    IDTG 0x30, h30
    push dword 0x3002
    popfd
    ; ---- A: the four alike, every kind of segment, every level
%macro LV 2                                 ; kind, selector
    SG %1, 0x1B, 0x23, %2, %2, %2, %2
    SG %1, 0xC2, 0xB2, %2, %2, %2, %2
    SG %1, 0xB9, 0xA9, %2, %2, %2, %2
%endmacro
%macro KD 1
    LV iretd, %1
    LV retf, %1
%endmacro
    KD 0
    KD 1
    KD 2
    KD 3
    KD 0x10
    KD 0x23
    KD 0x20
    KD 0x48
    KD 0x08
    KD 0x1B
    KD 0xA8
    KD 0xB0
    KD 0xC8
    KD 0xD0
    KD 0xD8
    KD 0x18
    ; ---- B: one of them different
%macro ONE 2                                ; kind, selector
    SG %1, 0x1B, 0x23, %2, 0x23, 0x23, 0x23
    SG %1, 0x1B, 0x23, 0x23, %2, 0x23, 0x23
    SG %1, 0x1B, 0x23, 0x23, 0x23, %2, 0x23
    SG %1, 0x1B, 0x23, 0x23, 0x23, 0x23, %2
    SG %1, 0x1B, 0x23, %2, 0, 0, 0
    SG %1, 0x1B, 0x23, 0, %2, 0, 0
    SG %1, 0x1B, 0x23, 0, 0, %2, 0
    SG %1, 0x1B, 0x23, 0, 0, 0, %2
%endmacro
    ONE iretd, 0x10
    ONE retf, 0x10
    ONE iretd, 0x02
    ONE retf, 0x48
    ONE iretd, 0xB0
    ; ---- C: used at once
%macro USE 2+                               ; the selector, the first instruction
    SG iretd, 0x1B, 0x23, %1, %1, %1, %1, %2
    SG retf, 0x1B, 0x23, %1, %1, %1, %1, %2
%endmacro
%macro USES 1
    USE %1, mov eax, [0x35000]
    USE %1, mov eax, [es:0x35004]
    USE %1, mov eax, [fs:0x35004]
    USE %1, mov eax, [gs:0x35000]
    USE %1, mov [0x35008], eax
    USE %1, add [fs:0x35004], eax
%endmacro
    USES 0x23
    USES 0x10
    USES 0x00
    USES 0x48
    USES 0xC8
    ; ---- D: the stack used at once
%macro SK 3+                                ; kind, SS, the first instruction
    SG %1, 0x1B, %2, 0x23, 0x23, 0x23, 0x23, %3
%endmacro
%macro SKS 2
    SK %1, %2, pop eax
    SK %1, %2, push eax
    SK %1, %2, mov eax, [esp]
    SK %1, %2, mov eax, [ss:0x5000]
    SK %1, %2, add esp, 4
    SK %1, %2, mov eax, esp
    SK %1, %2, pop word [0x35010]
%endmacro
    SKS iretd, 0x23
    SKS retf, 0x23
    SKS retf8, 0x23
    SKS iretw, 0x23
    SKS retfw, 0x23
    SKS retfw8, 0x23
    SKS iretd, 0xE3
    SKS retf, 0xE3
    SKS retf8, 0xE3
    SKS iretw, 0xE3
    SKS retfw, 0xE3
    SKS retfw8, 0xE3
    ; ---- E: 16-bit frames with segments to empty
%macro K16 1
    SG iretw, 0x1B, 0x23, %1, %1, %1, %1
    SG retfw, 0x1B, 0x23, %1, 0x23, %1, 0x23
    SG retfw8, 0x1B, 0xE3, 0x23, %1, 0x23, %1
    SG retf8, 0x1B, 0xE3, %1, %1, 0, %1
%endmacro
    K16 0x10
    K16 0x03
    K16 0x48
    K16 0x20
    ; ---- F: the Accessed bits
%macro AC2 3
    ACC iretd, %1, %2, %3
    ACC retf, %1, %2, %3
%endmacro
    AC2 0xF3, 0xEB, l3                      ; both good, both not accessed yet
    AC2 0xF3, 0x23, l3
    AC2 0x1B, 0xEB, l3
    AC2 0xF3, 0x20, l3                      ; SS refused
    AC2 0xF3, 0x3B, l3
    AC2 0xF3, 0, l3
    AC2 0xFB, 0xEB, 0x200                   ; beyond the limit
    AC2 0xFB, 0x23, 0x200
    AC2 0xFB, 0x20, 0x200
    ; ---- G: a single step asked for by the frame
%assign FL 0x3102
    SG iretd, 0x1B, 0x23, 0x23, 0x23, 0x23, 0x23
    SG iretd, 0x1B, 0x23, 0x10, 0x10, 0x10, 0x10
    SG iretw, 0x1B, 0xE3, 0x10, 0x23, 0x10, 0x23
%assign FL 0x3002

    mov al, 1
    out STATUS_PORT, al
    hlt
