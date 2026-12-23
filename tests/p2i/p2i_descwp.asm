; p2i_descwp: descriptor tables in pages that refuse writes, with CR0.WP = 1: LTR, LLDT, segment loads, gates, returns, interrupts (ltrwp, ldtwr,
; accw). The words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases numbers 1 ... 6f (hexadecimal): CR2 of a page
; fault met on a descriptor points four bytes further on the i5.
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
; descriptor tables in a page that may not be written, CR0.WP = 1: the Accessed and the Busy bit cannot be set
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
    DESC 0x1000, 0xFFFFF, 0x92, 0xC         ; 100 data, level 0, not accessed, base 1000h
    DESC CODE_BASE, 0xFFFFF, 0x9A, 0xC      ; 108 code, level 0, not accessed
    DESC CODE_BASE, 0xFFFFF, 0x9E, 0xC      ; 110 conforming code, level 0, not accessed
    GATE 0x108, cg0, 0xEC                   ; 118 a gate to it
    GATE 0x110, cg0, 0xEC                   ; 120
    DESC 0x26000, 0x67, 0x89, 0x0           ; 128 another task
    DESC 0x26000, 0x67, 0x82, 0x0           ; 130 an LDT
    DESC 0, 0xFFFFF, 0x12, 0xC              ; 138 data, not accessed, not present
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
h0e: mov eax, 0xFB00000E
    push eax
    mov eax, cr2
    out DATA_PORT, eax
    pop eax
    jmp near show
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
%macro TW 1-6                                ; instructions at level 0; the segment registers behind them
    BEGIN
    mov dword [ss:RESUME], %%n
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov esp, 0x36000
    mov eax, 0x77778888
%rep %0
    %1
%rotate 1
%endrep
    jmp short %%k
%%n: mov eax, 0xBAD00000
    out DATA_PORT, eax
%%k: mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, fs
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    mov ax, cs
    shl eax, 16
    mov ax, ss
    out DATA_PORT, eax
    str ax
    shl eax, 16
    sldt ax
    out DATA_PORT, eax
    mov eax, [ds:0x20200]                   ; which base
    out DATA_PORT, eax
    mov eax, [es:0x20200]
    out DATA_PORT, eax
    mov eax, [fs:0x20200]
    out DATA_PORT, eax
    mov eax, [gs:0x20200]
    out DATA_PORT, eax
    mov eax, [ss:0x20200]
    out DATA_PORT, eax
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x36000
    mov ds, ax
%endmacro
%macro OW 3                                 ; kind, CS, SS: a return to level 3
    BEGIN
    mov dword [ss:RESUME], %%n
    mov esp, 0x36000
    FRM %1, %2, %3, l3
%%n: mov eax, 0x55
    out DATA_PORT, eax
%endmacro
%macro WPA 1                                ; the table's page: 0 may be written, 1 not
%if %1
    and dword [ss:PTAB + 0x24 * 4], ~2
%else
    or dword [ss:PTAB + 0x24 * 4], 2
%endif
    invlpg [ss:0x24000]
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
    mov eax, cr0
    or eax, 0x10000                         ; WP: level 0 may not write a read-only page
    mov cr0, eax
    mov dword [ss:0x20200], 0x20200
    mov dword [ss:0x21200], 0x21200
    WPA 1
    TW {mov ax, 0x100}, {mov ds, ax}
    TW {mov ax, 0x100}, {mov es, ax}
    TW {mov ax, 0x100}, {mov fs, ax}
    TW {mov ax, 0x100}, {mov gs, ax}
    TW {mov ax, 0x100}, {mov ss, ax}
    TW {push dword 0x100}, {pop ds}
    TW {push dword 0x100}, {pop es}
    TW {push dword 0x100}, {pop fs}
    TW {push dword 0x100}, {pop gs}
    TW {push dword 0x100}, {pop ss}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x100}, {lds esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x100}, {les esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x100}, {lfs esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x100}, {lgs esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x100}, {lss esp, [ss:0x20100]}
    TW {mov ax, 0x10}, {mov ds, ax}
    TW {mov ax, 0x10}, {mov es, ax}
    TW {mov ax, 0x10}, {mov fs, ax}
    TW {mov ax, 0x10}, {mov gs, ax}
    TW {mov ax, 0x10}, {mov ss, ax}
    TW {push dword 0x10}, {pop ds}
    TW {push dword 0x10}, {pop es}
    TW {push dword 0x10}, {pop fs}
    TW {push dword 0x10}, {pop gs}
    TW {push dword 0x10}, {pop ss}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x10}, {lds esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x10}, {les esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x10}, {lfs esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x10}, {lgs esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x10}, {lss esp, [ss:0x20100]}
    TW {mov ax, 0xE8}, {mov ds, ax}
    TW {mov ax, 0xE8}, {mov es, ax}
    TW {mov ax, 0xE8}, {mov fs, ax}
    TW {mov ax, 0xE8}, {mov gs, ax}
    TW {push dword 0xE8}, {pop ds}
    TW {push dword 0xE8}, {pop es}
    TW {push dword 0xE8}, {pop fs}
    TW {push dword 0xE8}, {pop gs}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0xE8}, {lds esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0xE8}, {les esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0xE8}, {lfs esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0xE8}, {lgs esp, [ss:0x20100]}
    TW {mov ax, 0x138}, {mov ds, ax}
    TW {mov ax, 0x138}, {mov es, ax}
    TW {mov ax, 0x138}, {mov fs, ax}
    TW {mov ax, 0x138}, {mov gs, ax}
    TW {mov ax, 0x138}, {mov ss, ax}
    TW {push dword 0x138}, {pop ds}
    TW {push dword 0x138}, {pop es}
    TW {push dword 0x138}, {pop fs}
    TW {push dword 0x138}, {pop gs}
    TW {push dword 0x138}, {pop ss}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x138}, {lds esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x138}, {les esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x138}, {lfs esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x138}, {lgs esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x138}, {lss esp, [ss:0x20100]}
    TW {jmp 0x108:wa57}, {wa57:}
    TW {call 0x108:cg0}
    TW {push dword 0x108}, {push dword wa59}, {retf}, {wa59:}
    TW {pushfd}, {push dword 0x108}, {push dword wa60}, {iretd}, {wa60:}
    TW {jmp 0x110:wa61}, {wa61:}
    TW {call 0x110:cg0}
    TW {push dword 0x110}, {push dword wa63}, {retf}, {wa63:}
    TW {pushfd}, {push dword 0x110}, {push dword wa64}, {iretd}, {wa64:}
    TW {jmp 0x08:wa65}, {wa65:}
    TW {call 0x08:cg0}
    TW {push dword 0x08}, {push dword wa67}, {retf}, {wa67:}
    TW {pushfd}, {push dword 0x08}, {push dword wa68}, {iretd}, {wa68:}
    TW {call 0x118:0}
    TW {call 0x120:0}
    TW {mov ax, 0x128}, {ltr ax}
    TW {mov ax, 0x130}, {lldt ax}
    TW {mov ax, 0x100}, {lar eax, ax}
    TW {mov ax, 0x108}, {lsl eax, ax}
    TW {mov ax, 0x100}, {verw ax}
    TW {mov ax, 0x108}, {verr ax}
    OW iretd, 0xF3, 0x23
    OW iretd, 0x1B, 0xEB
    OW iretd, 0xF3, 0xEB
    OW iretd, 0xFB, 0x23
    OW iretd, 0xFB, 0xEB
    OW iretd, 0xF3, 0x20
    OW iretd, 0x1B, 0x23
    OW retf, 0xF3, 0x23
    OW retf, 0x1B, 0xEB
    OW retf, 0xF3, 0xEB
    OW retf, 0xFB, 0x23
    OW retf, 0xFB, 0xEB
    OW retf, 0xF3, 0x20
    OW retf, 0x1B, 0x23
    OW retf8, 0xF3, 0x23
    OW retf8, 0x1B, 0xEB
    OW retf8, 0xF3, 0xEB
    OW retf8, 0xFB, 0x23
    OW retf8, 0xFB, 0xEB
    OW retf8, 0xF3, 0x20
    OW retf8, 0x1B, 0x23
    OW iretw, 0xF3, 0x23
    OW iretw, 0x1B, 0xEB
    OW iretw, 0xF3, 0xEB
    OW iretw, 0xFB, 0x23
    OW iretw, 0xFB, 0xEB
    OW iretw, 0xF3, 0x20
    OW iretw, 0x1B, 0x23
    OW retfw, 0xF3, 0x23
    OW retfw, 0x1B, 0xEB
    OW retfw, 0xF3, 0xEB
    OW retfw, 0xFB, 0x23
    OW retfw, 0xFB, 0xEB
    OW retfw, 0xF3, 0x20
    OW retfw, 0x1B, 0x23
    WPA 0
    TW {mov ax, 0x100}, {mov ds, ax}
    TW {mov ax, 0x100}, {mov es, ax}
    TW {mov ax, 0x100}, {mov fs, ax}
    TW {mov ax, 0x100}, {mov gs, ax}
    TW {mov ax, 0x100}, {mov ss, ax}
    TW {push dword 0x100}, {pop ds}
    TW {push dword 0x100}, {pop es}
    TW {push dword 0x100}, {pop fs}
    TW {push dword 0x100}, {pop gs}
    TW {push dword 0x100}, {pop ss}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x100}, {lds esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x100}, {les esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x100}, {lfs esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x100}, {lgs esp, [ss:0x20100]}
    TW {mov dword [ss:0x20100], 0x36000}, {mov dword [ss:0x20104], 0x100}, {lss esp, [ss:0x20100]}
    TW {jmp 0x108:wb15}, {wb15:}
    TW {call 0x108:cg0}
    TW {push dword 0x108}, {push dword wb17}, {retf}, {wb17:}
    TW {pushfd}, {push dword 0x108}, {push dword wb18}, {iretd}, {wb18:}
    TW {mov ax, 0x100}, {lar eax, ax}
    TW {mov ax, 0x108}, {lsl eax, ax}
    TW {mov ax, 0x100}, {verw ax}
    TW {mov ax, 0x108}, {verr ax}
    OW iretd, 0xF3, 0x23
    OW iretd, 0x1B, 0xEB
    OW iretd, 0xF3, 0xEB
    OW iretd, 0xFB, 0x23
    OW iretd, 0xFB, 0xEB
    OW iretd, 0xF3, 0x20
    OW iretd, 0x1B, 0x23

    mov al, 1
    out STATUS_PORT, al
    hlt
