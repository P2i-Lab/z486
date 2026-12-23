; p2i_xferlim2: far transfers whose target lies beyond the new code segment's limit: straight, through gates, to an inner and an outer level, to
; virtual-8086 mode (xferlim). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; far transfers whose target lies beyond the new code segment's limit: straight, through gates, to an inner and to an outer level, to V86 mode
    jmp near body
G2  equ 0x24000
TSS equ 0x25000
align 256
blk: times 0x100 nop
    mov eax, 0xBAD0
    out DATA_PORT, eax
    hlt
%assign BB (blk - $$) + CODE_BASE
align 8
g2:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 18 code, level 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 20 data, level 3
    DESC TSS, 0x67, 0x89, 0x0               ; 28 task
    DESC BB, 0x000FF, 0x9B, 0x4             ; 30 code, level 0, limit FFh
    DESC BB, 0x000FF, 0xFB, 0x4             ; 38 code, level 3, limit FFh
    DESC BB, 0x000FF, 0x9F, 0x4             ; 40 conforming code, level 0, limit FFh
    DESC BB, 0x000FF, 0x9B, 0x0             ; 48 16-bit code, level 0, limit FFh
    GATE 0x30, 0x100, 0xEC                  ; 50 call gates: just beyond
    GATE 0x30, 0x200, 0xEC                  ; 58   far beyond
    GATE 0x30, 0x0FF, 0xEC                  ; 60   the last byte
    GATE 0x40, 0x100, 0xEC                  ; 68   conforming
    GATE 0x30, 0x100, 0xE4                  ; 70   286 gate
    GATE 0x38, 0x100, 0xEC                  ; 78   to level 3 code
    dw 0x0000, 0x0030, 0xEC00, 0x0001       ; 80   offset 10000h
g2_end:
g2d: dw g2_end - g2 - 1
    dd G2
%macro IDTG 4                               ; vector, selector, offset, access byte
    mov dword [CODE_BASE + idt + %1 * 8], ((%2) << 16) | ((%3) & 0xFFFF)
    mov dword [CODE_BASE + idt + %1 * 8 + 4], ((%3) & 0xFFFF0000) | ((%4) << 8)
%endmacro
%macro HF 2                                 ; handler with an error code
%1: push dword 0xFB000000 + %2
    jmp near show
%endmacro
%macro HN 2                                 ; handler without
%1: push dword 0xEEEE
    push dword 0xFB000000 + %2
    jmp near show
%endmacro
HF h0d, 0x0D
HF h08, 0x08
HF h0b, 0x0B
HF h0a, 0x0A
HF h0c, 0x0C
HF h0e, 0x0E
HN h06, 0x06
HN h00, 0x00
HN h30, 0x30
show:                                       ; id, error, EIP, CS, flags, (ESP, SS)
    mov [ss:0x20600], eax
    mov [ss:0x20604], ecx
    mov ax, 0x10
    mov ds, ax
    cld
    OUTR [ss:esp]
    OUTR [ss:esp + 4]
    mov eax, [ss:esp + 12]
    out DATA_PORT, eax                      ; CS
    mov ecx, [ss:esp + 8]
    cmp ax, 0x08
    je short .rel
    cmp ax, 0x1B
    jne short .abs
.rel: sub ecx, [RESUME + 4]
.abs: mov eax, ecx
    out DATA_PORT, eax                      ; EIP, against the instruction in the flat segments
    mov eax, [ss:esp + 16]
    out DATA_PORT, eax                      ; flags
    lea eax, [esp + 20]
    out DATA_PORT, eax                      ; the inner stack
    test byte [ss:esp + 12], 3
    jnz short .out
    test dword [ss:esp + 16], 0x20000
    jz short .in
.out: mov eax, [ss:esp + 20]
    out DATA_PORT, eax
    mov eax, [ss:esp + 24]                  ; the outer stack
    out DATA_PORT, eax
.in: mov eax, [0x20600]
    out DATA_PORT, eax
    mov eax, [0x20604]
    out DATA_PORT, eax
    mov ax, 0x10
    mov ss, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov esp, 0x36000
    push dword 0x3002
    popfd
    jmp dword [ss:RESUME]
%macro FLG 0
    mov eax, 0x1234
    mov ecx, 0x5678
    push dword 0x3ED7
    popfd
%endmacro
%macro F 1+                                 ; one instruction at level 0
    BEGIN
    mov dword [ss:RESUME], %%n
    mov dword [ss:RESUME + 4], %%i
    mov esp, 0x36000
    FLG
%%i: %1
%%n: mov ax, 0x10
    mov ss, ax
    mov esp, 0x36000
    push dword 0x3002
    popfd
    mov eax, 0x55
    out DATA_PORT, eax
%endmacro
%macro R 5+                                 ; retf / iretd: offset, CS, outer SS or 0, flags or 0, the instruction
    BEGIN
    mov dword [ss:RESUME], %%n
    mov dword [ss:RESUME + 4], %%i
    mov esp, 0x36000
%if %3
    push dword %3
    push dword 0x35000
%endif
%if %4
    push dword %4
%endif
    push dword %2
    push dword %1
    FLG
%%i: %5
%%n: mov ax, 0x10
    mov ss, ax
    mov esp, 0x36000
    push dword 0x3002
    popfd
    mov eax, 0x55
    out DATA_PORT, eax
%endmacro
%macro L3 1+                                ; one instruction at level 3
    BEGIN
    mov dword [ss:RESUME], %%n
    mov dword [ss:RESUME + 4], %%i
    mov esp, 0x36000
    push dword 0x23
    push dword 0x35000
    push dword 0x3ED7
    push dword 0x1B
    push dword %%i
    mov eax, 0x1234
    mov ecx, 0x5678
    iretd
%%i: %1
    int 0x30
%%n:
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
    IDTG 0x00, 0x08, h00 - $$, 0xEE
    IDTG 0x06, 0x08, h06 - $$, 0xEE
    IDTG 0x08, 0x08, h08 - $$, 0xEE
    IDTG 0x0A, 0x08, h0a - $$, 0xEE
    IDTG 0x0B, 0x08, h0b - $$, 0xEE
    IDTG 0x0C, 0x08, h0c - $$, 0xEE
    IDTG 0x0D, 0x08, h0d - $$, 0xEE
    IDTG 0x0E, 0x08, h0e - $$, 0xEE
    IDTG 0x30, 0x08, h30 - $$, 0xEE
    IDTG 0x21, 0x30, 0x100, 0xEE            ; an interrupt gate, a trap gate, 286 ones, the last byte, conforming, far away
    IDTG 0x22, 0x30, 0x100, 0xEF
    IDTG 0x23, 0x30, 0x100, 0xE6
    IDTG 0x24, 0x30, 0x0FF, 0xEE
    IDTG 0x25, 0x40, 0x100, 0xEE
    IDTG 0x26, 0x30, 0x12345678, 0xEE
    IDTG 0x27, 0x48, 0x100, 0xE7
    mov dword [0x20500], 0x100
    mov dword [0x20504], 0x30
    mov dword [0x20508], 0x0FF
    mov dword [0x2050C], 0x30
    ; ---- straight, level 0
    F jmp 0x30:0x100
    F jmp 0x30:0x0FF
    F jmp 0x40:0x100
    F jmp 0x48:0x100
    F o16 jmp 0x30:0x100
    F jmp far dword [0x20500]
    F jmp far dword [0x20508]
    F call 0x30:0x100
    F call 0x30:0x0FF
    F call 0x40:0x100
    F call 0x48:0xF00
    F o16 call 0x30:0x100
    F call far dword [0x20500]
    ; ---- through call gates, the same level
%assign S 0x50
%rep 7
    F jmp S:0
    F call S:0
%assign S S + 8
%endrep
    ; ---- to the inner level
%assign S 0x53
%rep 7
    L3 call S:0
%assign S S + 8
%endrep
    ; ---- interrupts
%assign V 0x21
%rep 7
    F int V
    L3 int V
%assign V V + 1
%endrep
    ; ---- returns
    R 0x100, 0x30, 0, 0, retf
    R 0x0FF, 0x30, 0, 0, retf
    R 0x100, 0x30, 0, 0, retf 8
    R 0x100, 0x40, 0, 0, retf
    R 0xFFFFFFFF, 0x30, 0, 0, retf
    R 0x100, 0x30, 0, 0x3002, iretd
    R 0x0FF, 0x30, 0, 0x3002, iretd
    R 0x100, 0x48, 0, 0x3246, iretd
    R 0x100, 0x3B, 0x23, 0, retf
    R 0x0FF, 0x3B, 0x23, 0, retf
    R 0x100, 0x3B, 0x23, 0, retf 8
    R 0x100, 0x3B, 0x23, 0x3002, iretd
    R 0x0FF, 0x3B, 0x23, 0x3002, iretd
    R 0x10000, 0x3B, 0x23, 0x3ED7, iretd
    ; ---- exceptions through a gate that leads beyond
    IDTG 0x06, 0x30, 0x100, 0xEE
    F ud2
    L3 ud2
    IDTG 0x06, 0x08, h06 - $$, 0xEE

    mov al, 1
    out STATUS_PORT, al
    hlt
