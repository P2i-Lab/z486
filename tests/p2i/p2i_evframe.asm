; p2i_evframe: an event taken at the first instruction of a fault's handler: its own frame, behind a fault with an error code (errflg). The words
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
; an event taken at the first instruction of a fault's handler: its own frame, behind a fault with an error code
INSN    equ 0x00020408
CNTR    equ 0x00020410
WV      equ 0x00020700
%macro SETG 4
    mov eax, %3
    mov [%1], ax
    mov word [%1 + 2], %2
    mov word [%1 + 4], (%4) << 8
    shr eax, 16
    mov [%1 + 6], ax
%endmacro
    jmp near ya_go
; every handler: its number, ESP, five dwords of the frame; the first one ends the case
hdb:push dword 0xFA000001
    jmp short hx
hir:push dword 0xFA00002F
    jmp short hx
hnm:push dword 0xFA000002
    jmp short hx
hde:push dword 0xFA000000
    jmp short hx
hud:push dword 0xFA000006
    jmp short hx
hnp:push dword 0xFA00000B
    jmp short hx
hss:push dword 0xFA00000C
    jmp short hx
hgp:push dword 0xFA00000D
    jmp short hx
hpf:push dword 0xFA00000E
hx: cli
    xor eax, eax
    mov dr7, eax
    pop eax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    mov eax, [esp]
    out DATA_PORT, eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 8]
    out DATA_PORT, eax
    mov eax, [esp + 12]
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    mov esp, 0x38000
    jmp dword [RESUME]
%macro CLR 0
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov dword [0x38000 - 4], 0x11111111
    mov dword [0x38000 - 8], 0x22222222
    mov dword [0x38000 - 12], 0x33333333
    mov dword [0x38000 - 16], 0x44444444
    mov dword [0x38000 - 20], 0x55555555
%endmacro
%macro IC 1+                    ; an interrupt waits; STI; the instruction faults
    BEGIN
    CLR
    mov dword [RESUME], %%n
    mov dx, 0xE8
    mov al, 1
    out dx, al
    mov ecx, 200                ; it is there for sure
%%w:loop %%w
    xor edx, edx
    mov eax, 5
    mov ebx, 0x90
    sti
    %1
%%n:
    cli
%endmacro
%macro WC 2+                    ; a watch on a slot of the frame, the instruction faults
    BEGIN
    CLR
    mov dword [RESUME], %%n
    mov eax, %1
    mov dr0, eax
    mov eax, 0x000F0402
    mov dr7, eax
    xor edx, edx
    mov eax, 5
    mov ebx, 0x90
    %2
%%n:
    xor eax, eax
    mov dr7, eax
%endmacro
ya_go:
    SETG CODE_BASE + idt + 0 * 8, 0x08, hde, 0x8F       ; trap gates
    SETG CODE_BASE + idt + 1 * 8, 0x08, hdb, 0x8E
    SETG CODE_BASE + idt + 2 * 8, 0x08, hnm, 0x8E
    SETG CODE_BASE + idt + 6 * 8, 0x08, hud, 0x8F
    SETG CODE_BASE + idt + 11 * 8, 0x08, hnp, 0x8F
    SETG CODE_BASE + idt + 12 * 8, 0x08, hss, 0x8F
    SETG CODE_BASE + idt + 13 * 8, 0x08, hgp, 0x8F
    SETG CODE_BASE + idt + 14 * 8, 0x08, hpf, 0x8F
    SETG CODE_BASE + idt + 0x2F * 8, 0x08, hir, 0x8E
    mov ax, 0x10
    mov es, ax
    mov dx, 0xF4
    mov al, 0x2F
    out dx, al
    mov dx, 0xF0
    xor eax, eax
    out dx, ax
    mov dx, 0xEC
    mov eax, 20
    out dx, ax
    IC nop                              ; 1 no fault
    IC ud2                              ; 2 a fault without an error code
    IC div edx                          ; 3
    IC mov es, bx                       ; 4 #GP
    IC mov es, [0x90000000]             ; 5 #PF
    IC mov ss, bx                       ; 6
    IC mov eax, [0x90000000]            ; 7
    IC int 0x40                         ; 8 past the IDT
    WC 0x38000 - 12, ud2                ; 9 EIP's slot, no error code
    WC 0x38000 - 12, mov es, bx         ; 10 EIP's slot
    WC 0x38000 - 16, mov es, bx         ; 11 the error code's slot
    WC 0x38000 - 4, mov eax, [0x90000000]       ; 12 #PF
    WC 0x38000 - 4, int 0x2F            ; 13 no fault

    mov al, 1
    out STATUS_PORT, al
    hlt
