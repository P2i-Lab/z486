; p2i_dbtrap: short pieces of code under TF at level 0, at level 3, in virtual-8086 mode and in 16-bit code: opcode F1 and its neighbours, the GD
; fault, MOV of CRn and DRn with every kind of mod (dbtf, crmod). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; short pieces of code under TF at level 0, at level 3, in virtual-8086 mode (IOPL 3) and in 16-bit code, with and without breakpoints armed elsewhere:
; opcode F1 and its neighbours, the GD fault, MOV of CRn / DRn with every kind of mod. Every exception shows vector and EIP, flags, DR6
    jmp near body
GD  equ 0x2C000
TS  equ 0x2D000
ID  equ 0x2E000
VSP equ 0x2B008
LFT equ 0x2B00C
XD7 equ 0x2B010
T   equ 0x30010
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC 0, 0xFFFFF, 0xFB, 0xC              ; 18 code, level 3, 32 bits
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 20 data, level 3
    DESC TS, 0x67, 0x89, 0x0                ; 28 task
    DESC 0, 0xFFFFF, 0x9B, 0xC              ; 30 code, level 0, flat
    DESC 0x30000, 0xFFFF, 0x9B, 0x0         ; 38 code, level 0, 16 bits
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x7FF
    dd ID
%macro HD 2
hh%1:
%if %2 == 0
    push dword 0
%endif
    push dword %1
    jmp near show
%endmacro
%assign V 0
%rep 20
    %if (V == 8) || (V == 10) || (V == 11) || (V == 12) || (V == 13) || (V == 14) || (V == 17)
    HD V, 1
    %else
    HD V, 0
    %endif
    %assign V V + 1
%endrep
show:
    pushad
    mov bx, 0x10
    mov ds, bx
    mov es, bx
    mov ebp, esp
    mov eax, [ebp + 32]
    shl eax, 24
    mov ecx, [ebp + 40]
    sub ecx, 0x10
    mov ax, cx
    out DATA_PORT, eax
    mov eax, [ebp + 48]
    and eax, 0x37700
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    cmp dword [ebp + 32], 1
    jne .out
    dec dword [LFT]
    jz .out
    mov eax, [XD7]                          ; GD again, or the breakpoint again
    mov dr7, eax
    popad
    add esp, 8
    iretd
.out:
    xor eax, eax
    mov dr7, eax
    mov ax, 0x10
    mov ss, ax
    mov esp, [VSP]
    push dword 2
    popfd
    ret
; ESI: the piece (12 bytes); EDX: the kind of code; DR7 = [XD7]
run:
    mov [VSP], esp
    mov edi, T
    mov ecx, 3
    db 0x2E
    rep movsd
    xor eax, eax
    mov dr6, eax
    mov dword [T + 12], 0x0B0F0B0F
    mov eax, 0x28000
    mov cr2, eax
    mov dword [LFT], 5
    mov eax, 0x3FF00
    mov dr0, eax
    mov ebx, 0x2222
    mov ecx, 0x3333
    mov ebp, cr3
    mov edi, 0x5555
    cmp edx, 1
    je .l3
    cmp edx, 2
    je .v86
    cmp edx, 3
    je .c16
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x28000
    push dword 0x902
    push dword 0x30
    push dword T
    jmp short .go
.c16:
    mov esp, 0x28000
    push dword 0x902
    push dword 0x38
    push dword T - 0x30000
    jmp short .go
.l3:
    push dword 0x23
    push dword 0x28000
    push dword 0x902
    push dword 0x1B
    push dword T
    jmp short .go
.v86:
    push dword 0x2000                       ; GS FS DS ES SS
    push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x8000
    push dword 0x23902                      ; VM, IOPL 3, OF, TF
    push dword 0x3000
    push dword T - 0x30000
.go:
    mov eax, [XD7]
    mov dr7, eax
    mov eax, 0x10
    iretd
%macro P 1+
%%s: db %1
    times 12 - ($ - %%s) db 0x90
%endmacro
align 4
pcs:
    P 0xF1
    P 0x66, 0xF1
    P 0xF1, 0xF1
    P 0xF3, 0xF1
    P 0xF0, 0xF1
    P 0x9C, 0xF1
    P 0x6A, 0x02, 0x9D, 0xF1
    P 0xCD, 0x01, 0xF1
    P 0xCC, 0xF1
    P 0xCE, 0xF1
    P 0x40, 0xF1, 0x40, 0x40
    P 0xEB, 0x01, 0x40, 0xF1, 0x40
    P 0x0F, 0x21, 0xC3                      ; MOV EBX,DR0
    P 0x0F, 0x21, 0x03
    P 0x0F, 0x21, 0x44
    P 0x0F, 0x21, 0x85, 0xF1, 0xF1
    P 0x0F, 0x20, 0xC3
    P 0x0F, 0x20, 0x05, 0x40, 0x40
    P 0x0F, 0x20, 0x54, 0x40, 0x40
    P 0x67, 0x0F, 0x20, 0x54, 0x40, 0x40
    P 0x0F, 0x20, 0x94, 0x40, 0x40, 0x40, 0x40, 0x40
    P 0x0F, 0x22, 0x1D, 0xF1, 0x40
    P 0xF0, 0x0F, 0x20, 0x05, 0x40, 0x40
    P 0x0F, 0x23, 0x43, 0xF1
pce:
%macro ALLP 2                               ; kind, DR7
%assign K 0
%rep (pce - pcs) / 12
    BEGIN
    mov dword [XD7], %2
    mov esi, pcs - $$ + K * 12
    mov edx, %1
    call run
%assign K K + 1
%endrep
%endmacro
body:
    mov esi, CODE_BASE + g2
    mov edi, GD
    mov ecx, (g2e - g2) / 4
    rep movsd
    lgdt [cs:gd2]
    mov edi, TS
    mov ecx, 0x1A
    xor eax, eax
    rep stosd
    mov dword [TS + 4], 0x2A000
    mov dword [TS + 8], 0x10
    mov dword [TS + 0x64], 0x00680000
    mov ax, 0x28
    ltr ax
    mov edi, ID
    mov ecx, 0x100
    xor eax, eax
    rep stosd
%assign V 0
%rep 20
    mov dword [ID + V * 8], 0x80000 | (hh %+ V - $$)
    mov dword [ID + V * 8 + 4], 0xEE00
    %assign V V + 1
%endrep
    lidt [cs:id2]
    ALLP 0, 0                               ; 01-18
    ALLP 1, 0                               ; 19-30
    ALLP 2, 0                               ; 31-48
    ALLP 3, 0                               ; 49-60
    ALLP 0, 0x00000003                      ; 61-78 an instruction breakpoint elsewhere
    ALLP 2, 0x00000003                      ; 79-90
    ALLP 0, 0x00002000                      ; 91-A8 GD
    ALLP 3, 0x00002003                      ; A9-C0 GD and a breakpoint

    mov al, 1
    out STATUS_PORT, al
    hlt
