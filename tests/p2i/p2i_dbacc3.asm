; p2i_dbacc3: the same, the last instruction of the code segment (fltend, dword2). The words demanded are ours; those of a real Intel processor (i5,
; /dev/kvm) differ in cases 1a 21 45 46 (hexadecimal): there the two processors look at a breakpoint and the limit in another order.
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
; a data breakpoint on every kind of access, the last instruction of the code segment. TF = 1 (or a data breakpoint) and the next instruction past the CS limit: the trap of the instruction before must come first, then the #GP(0)
; Each event: kind, EIP, CS, EFLAGS, ESP (for #GP its error code first)
LIM equ 0x2FFF                          ; the segment's last byte (descriptor 38h, base 20000h)
    jmp st_go
st_db:
    push eax
    mov eax, 0xDB000001
    out DATA_PORT, eax
    lea eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 8]
    out DATA_PORT, eax
    mov eax, [esp + 12]
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    mov eax, [esp + 8]
    cmp eax, 0x38
    pop eax
    je .ok
    add esp, 4
.ok:
    iretd
st_gp:
    push eax
    mov eax, 0xFB00000D
    out DATA_PORT, eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 8]
    out DATA_PORT, eax
    mov eax, [esp + 16]
    out DATA_PORT, eax
    mov esp, 0x38000
    push dword 2
    popfd
    jmp dword 0x08:st_back
st_back:
    jmp dword [ss:RESUME]
%macro SGATE 3
    mov word [CODE_BASE + idt + 8 * %1], %2
    mov word [CODE_BASE + idt + 8 * %1 + 2], 0x08
    mov word [CODE_BASE + idt + 8 * %1 + 4], %3
    mov word [CODE_BASE + idt + 8 * %1 + 6], 0
%endmacro
WV equ 0x20700
%macro CL 0
    BEGIN
    mov dword [WV], 0x10
    mov dword [WV + 4], 0x10
    mov dword [WV + 8], 0x01020304
    mov eax, 0x90909090
    mov [0x20000 + LIM + 1], eax
    mov [0x20000 + LIM + 5], eax
%endmacro
st_go:
    SGATE 1, st_db, 0x8E00
    SGATE 3, st_gp3, 0x8E00
    SGATE 13, st_gp, 0x8E00
    mov dword [CODE_BASE + gdt + 0x38], (0x0000 << 16) | LIM
    mov dword [CODE_BASE + gdt + 0x3C], 0x00409B02
    xor eax, eax
    mov dr6, eax
    jmp near h_go
st_gp3:
    push dword 0
    jmp near st_gp
h_go:
    ; 1 mov [WV], edx (20700)
    CL
    mov dword [ss:RESUME], zz1
    mov esi, CODE_BASE + yb1
    mov edi, 0x20000 + LIM + 1 - (ye1 - yb1)
    mov ecx, ye1 - yb1
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye1 - yb1)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb1:
    mov [WV], edx
ye1:
zz1:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 2 mov [WV + 3], dl (20700)
    CL
    mov dword [ss:RESUME], zz2
    mov esi, CODE_BASE + yb2
    mov edi, 0x20000 + LIM + 1 - (ye2 - yb2)
    mov ecx, ye2 - yb2
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye2 - yb2)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb2:
    mov [WV + 3], dl
ye2:
zz2:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 3 mov [WV + 2], dx (20700)
    CL
    mov dword [ss:RESUME], zz3
    mov esi, CODE_BASE + yb3
    mov edi, 0x20000 + LIM + 1 - (ye3 - yb3)
    mov ecx, ye3 - yb3
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye3 - yb3)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb3:
    mov [WV + 2], dx
ye3:
zz3:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 4 mov ecx, [WV] (20700)
    CL
    mov dword [ss:RESUME], zz4
    mov esi, CODE_BASE + yb4
    mov edi, 0x20000 + LIM + 1 - (ye4 - yb4)
    mov ecx, ye4 - yb4
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye4 - yb4)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb4:
    mov ecx, [WV]
ye4:
zz4:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 5 movzx ecx, byte [WV + 3] (20700)
    CL
    mov dword [ss:RESUME], zz5
    mov esi, CODE_BASE + yb5
    mov edi, 0x20000 + LIM + 1 - (ye5 - yb5)
    mov ecx, ye5 - yb5
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye5 - yb5)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb5:
    movzx ecx, byte [WV + 3]
ye5:
zz5:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 6 movsx ecx, word [WV + 2] (20700)
    CL
    mov dword [ss:RESUME], zz6
    mov esi, CODE_BASE + yb6
    mov edi, 0x20000 + LIM + 1 - (ye6 - yb6)
    mov ecx, ye6 - yb6
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye6 - yb6)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb6:
    movsx ecx, word [WV + 2]
ye6:
zz6:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 7 add [WV], edx (20700)
    CL
    mov dword [ss:RESUME], zz7
    mov esi, CODE_BASE + yb7
    mov edi, 0x20000 + LIM + 1 - (ye7 - yb7)
    mov ecx, ye7 - yb7
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye7 - yb7)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb7:
    add [WV], edx
ye7:
zz7:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 8 add byte [WV + 1], 5 (20700)
    CL
    mov dword [ss:RESUME], zz8
    mov esi, CODE_BASE + yb8
    mov edi, 0x20000 + LIM + 1 - (ye8 - yb8)
    mov ecx, ye8 - yb8
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye8 - yb8)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb8:
    add byte [WV + 1], 5
ye8:
zz8:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 9 adc [WV], dx (20700)
    CL
    mov dword [ss:RESUME], zz9
    mov esi, CODE_BASE + yb9
    mov edi, 0x20000 + LIM + 1 - (ye9 - yb9)
    mov ecx, ye9 - yb9
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye9 - yb9)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb9:
    adc [WV], dx
ye9:
zz9:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 10 sub dword [WV], 1 (20700)
    CL
    mov dword [ss:RESUME], zz10
    mov esi, CODE_BASE + yb10
    mov edi, 0x20000 + LIM + 1 - (ye10 - yb10)
    mov ecx, ye10 - yb10
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye10 - yb10)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb10:
    sub dword [WV], 1
ye10:
zz10:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 11 inc dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz11
    mov esi, CODE_BASE + yb11
    mov edi, 0x20000 + LIM + 1 - (ye11 - yb11)
    mov ecx, ye11 - yb11
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye11 - yb11)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb11:
    inc dword [WV]
ye11:
zz11:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 12 dec byte [WV + 2] (20700)
    CL
    mov dword [ss:RESUME], zz12
    mov esi, CODE_BASE + yb12
    mov edi, 0x20000 + LIM + 1 - (ye12 - yb12)
    mov ecx, ye12 - yb12
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye12 - yb12)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb12:
    dec byte [WV + 2]
ye12:
zz12:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 13 not dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz13
    mov esi, CODE_BASE + yb13
    mov edi, 0x20000 + LIM + 1 - (ye13 - yb13)
    mov ecx, ye13 - yb13
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye13 - yb13)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb13:
    not dword [WV]
ye13:
zz13:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 14 neg word [WV] (20700)
    CL
    mov dword [ss:RESUME], zz14
    mov esi, CODE_BASE + yb14
    mov edi, 0x20000 + LIM + 1 - (ye14 - yb14)
    mov ecx, ye14 - yb14
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye14 - yb14)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb14:
    neg word [WV]
ye14:
zz14:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 15 shl dword [WV], 3 (20700)
    CL
    mov dword [ss:RESUME], zz15
    mov esi, CODE_BASE + yb15
    mov edi, 0x20000 + LIM + 1 - (ye15 - yb15)
    mov ecx, ye15 - yb15
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye15 - yb15)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb15:
    shl dword [WV], 3
ye15:
zz15:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 16 rol byte [WV], 1 (20700)
    CL
    mov dword [ss:RESUME], zz16
    mov esi, CODE_BASE + yb16
    mov edi, 0x20000 + LIM + 1 - (ye16 - yb16)
    mov ecx, ye16 - yb16
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye16 - yb16)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb16:
    rol byte [WV], 1
ye16:
zz16:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 17 xchg [WV], edx (20700)
    CL
    mov dword [ss:RESUME], zz17
    mov esi, CODE_BASE + yb17
    mov edi, 0x20000 + LIM + 1 - (ye17 - yb17)
    mov ecx, ye17 - yb17
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye17 - yb17)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb17:
    xchg [WV], edx
ye17:
zz17:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 18 xchg dl, [WV + 1] (20700)
    CL
    mov dword [ss:RESUME], zz18
    mov esi, CODE_BASE + yb18
    mov edi, 0x20000 + LIM + 1 - (ye18 - yb18)
    mov ecx, ye18 - yb18
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye18 - yb18)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb18:
    xchg dl, [WV + 1]
ye18:
zz18:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 19 xadd [WV], edx (20700)
    CL
    mov dword [ss:RESUME], zz19
    mov esi, CODE_BASE + yb19
    mov edi, 0x20000 + LIM + 1 - (ye19 - yb19)
    mov ecx, ye19 - yb19
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye19 - yb19)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb19:
    xadd [WV], edx
ye19:
zz19:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 20 cmpxchg [WV], edx (20700)
    CL
    mov dword [ss:RESUME], zz20
    mov esi, CODE_BASE + yb20
    mov edi, 0x20000 + LIM + 1 - (ye20 - yb20)
    mov ecx, ye20 - yb20
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye20 - yb20)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb20:
    cmpxchg [WV], edx
ye20:
zz20:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 21 bts dword [WV], 5 (20700)
    CL
    mov dword [ss:RESUME], zz21
    mov esi, CODE_BASE + yb21
    mov edi, 0x20000 + LIM + 1 - (ye21 - yb21)
    mov ecx, ye21 - yb21
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye21 - yb21)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb21:
    bts dword [WV], 5
ye21:
zz21:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 22 btr [WV], edx (20700)
    CL
    mov dword [ss:RESUME], zz22
    mov esi, CODE_BASE + yb22
    mov edi, 0x20000 + LIM + 1 - (ye22 - yb22)
    mov ecx, ye22 - yb22
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye22 - yb22)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb22:
    btr [WV], edx
ye22:
zz22:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 23 btc dword [WV], 1 (20700)
    CL
    mov dword [ss:RESUME], zz23
    mov esi, CODE_BASE + yb23
    mov edi, 0x20000 + LIM + 1 - (ye23 - yb23)
    mov ecx, ye23 - yb23
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye23 - yb23)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb23:
    btc dword [WV], 1
ye23:
zz23:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 24 bt [WV], edx (20700)
    CL
    mov dword [ss:RESUME], zz24
    mov esi, CODE_BASE + yb24
    mov edi, 0x20000 + LIM + 1 - (ye24 - yb24)
    mov ecx, ye24 - yb24
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye24 - yb24)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb24:
    bt [WV], edx
ye24:
zz24:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 25 shld [WV], edx, 4 (20700)
    CL
    mov dword [ss:RESUME], zz25
    mov esi, CODE_BASE + yb25
    mov edi, 0x20000 + LIM + 1 - (ye25 - yb25)
    mov ecx, ye25 - yb25
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye25 - yb25)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb25:
    shld [WV], edx, 4
ye25:
zz25:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 26 shrd [WV], dx, 5 (20700)
    CL
    mov dword [ss:RESUME], zz26
    mov esi, CODE_BASE + yb26
    mov edi, 0x20000 + LIM + 1 - (ye26 - yb26)
    mov ecx, ye26 - yb26
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye26 - yb26)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb26:
    shrd [WV], dx, 5
ye26:
zz26:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 27 cmp [WV], edx (20700)
    CL
    mov dword [ss:RESUME], zz27
    mov esi, CODE_BASE + yb27
    mov edi, 0x20000 + LIM + 1 - (ye27 - yb27)
    mov ecx, ye27 - yb27
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye27 - yb27)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb27:
    cmp [WV], edx
ye27:
zz27:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 28 test [WV], edx (20700)
    CL
    mov dword [ss:RESUME], zz28
    mov esi, CODE_BASE + yb28
    mov edi, 0x20000 + LIM + 1 - (ye28 - yb28)
    mov ecx, ye28 - yb28
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye28 - yb28)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb28:
    test [WV], edx
ye28:
zz28:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 29 cmp byte [WV], 4 (20700)
    CL
    mov dword [ss:RESUME], zz29
    mov esi, CODE_BASE + yb29
    mov edi, 0x20000 + LIM + 1 - (ye29 - yb29)
    mov ecx, ye29 - yb29
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye29 - yb29)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb29:
    cmp byte [WV], 4
ye29:
zz29:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 30 add edx, [WV] (20700)
    CL
    mov dword [ss:RESUME], zz30
    mov esi, CODE_BASE + yb30
    mov edi, 0x20000 + LIM + 1 - (ye30 - yb30)
    mov ecx, ye30 - yb30
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye30 - yb30)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb30:
    add edx, [WV]
ye30:
zz30:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 31 cmp edx, [WV] (20700)
    CL
    mov dword [ss:RESUME], zz31
    mov esi, CODE_BASE + yb31
    mov edi, 0x20000 + LIM + 1 - (ye31 - yb31)
    mov ecx, ye31 - yb31
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye31 - yb31)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb31:
    cmp edx, [WV]
ye31:
zz31:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 32 or dl, [WV + 1] (20700)
    CL
    mov dword [ss:RESUME], zz32
    mov esi, CODE_BASE + yb32
    mov edi, 0x20000 + LIM + 1 - (ye32 - yb32)
    mov ecx, ye32 - yb32
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye32 - yb32)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb32:
    or dl, [WV + 1]
ye32:
zz32:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 33 imul edx, [WV] (20700)
    CL
    mov dword [ss:RESUME], zz33
    mov esi, CODE_BASE + yb33
    mov edi, 0x20000 + LIM + 1 - (ye33 - yb33)
    mov ecx, ye33 - yb33
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye33 - yb33)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb33:
    imul edx, [WV]
ye33:
zz33:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 34 imul edx, [WV], 7 (20700)
    CL
    mov dword [ss:RESUME], zz34
    mov esi, CODE_BASE + yb34
    mov edi, 0x20000 + LIM + 1 - (ye34 - yb34)
    mov ecx, ye34 - yb34
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye34 - yb34)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb34:
    imul edx, [WV], 7
ye34:
zz34:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 35 setc byte [WV] (20700)
    CL
    mov dword [ss:RESUME], zz35
    mov esi, CODE_BASE + yb35
    mov edi, 0x20000 + LIM + 1 - (ye35 - yb35)
    mov ecx, ye35 - yb35
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye35 - yb35)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb35:
    setc byte [WV]
ye35:
zz35:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 36 lea ecx, [WV] (20700)
    CL
    mov dword [ss:RESUME], zz36
    mov esi, CODE_BASE + yb36
    mov edi, 0x20000 + LIM + 1 - (ye36 - yb36)
    mov ecx, ye36 - yb36
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye36 - yb36)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb36:
    lea ecx, [WV]
ye36:
zz36:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 37 mov [WV - 1], edx (20700)
    CL
    mov dword [ss:RESUME], zz37
    mov esi, CODE_BASE + yb37
    mov edi, 0x20000 + LIM + 1 - (ye37 - yb37)
    mov ecx, ye37 - yb37
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye37 - yb37)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb37:
    mov [WV - 1], edx
ye37:
zz37:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 38 mov [WV + 3], edx (20700)
    CL
    mov dword [ss:RESUME], zz38
    mov esi, CODE_BASE + yb38
    mov edi, 0x20000 + LIM + 1 - (ye38 - yb38)
    mov ecx, ye38 - yb38
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye38 - yb38)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb38:
    mov [WV + 3], edx
ye38:
zz38:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 39 mov ecx, [WV - 2] (20700)
    CL
    mov dword [ss:RESUME], zz39
    mov esi, CODE_BASE + yb39
    mov edi, 0x20000 + LIM + 1 - (ye39 - yb39)
    mov ecx, ye39 - yb39
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye39 - yb39)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb39:
    mov ecx, [WV - 2]
ye39:
zz39:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 40 add [WV + 3], edx (20700)
    CL
    mov dword [ss:RESUME], zz40
    mov esi, CODE_BASE + yb40
    mov edi, 0x20000 + LIM + 1 - (ye40 - yb40)
    mov ecx, ye40 - yb40
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye40 - yb40)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb40:
    add [WV + 3], edx
ye40:
zz40:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 41 mov dword [WV], 0x55 (20700)
    CL
    mov dword [ss:RESUME], zz41
    mov esi, CODE_BASE + yb41
    mov edi, 0x20000 + LIM + 1 - (ye41 - yb41)
    mov ecx, ye41 - yb41
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye41 - yb41)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb41:
    mov dword [WV], 0x55
ye41:
zz41:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 42 mov byte [WV + 1], 0x55 (20700)
    CL
    mov dword [ss:RESUME], zz42
    mov esi, CODE_BASE + yb42
    mov edi, 0x20000 + LIM + 1 - (ye42 - yb42)
    mov ecx, ye42 - yb42
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye42 - yb42)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb42:
    mov byte [WV + 1], 0x55
ye42:
zz42:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 43 mov [WV + 4], edx (20700)
    CL
    mov dword [ss:RESUME], zz43
    mov esi, CODE_BASE + yb43
    mov edi, 0x20000 + LIM + 1 - (ye43 - yb43)
    mov ecx, ye43 - yb43
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye43 - yb43)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb43:
    mov [WV + 4], edx
ye43:
zz43:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 44 mov ecx, [WV - 4] (20700)
    CL
    mov dword [ss:RESUME], zz44
    mov esi, CODE_BASE + yb44
    mov edi, 0x20000 + LIM + 1 - (ye44 - yb44)
    mov ecx, ye44 - yb44
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye44 - yb44)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb44:
    mov ecx, [WV - 4]
ye44:
zz44:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 45 lock add [WV], edx (20700)
    CL
    mov dword [ss:RESUME], zz45
    mov esi, CODE_BASE + yb45
    mov edi, 0x20000 + LIM + 1 - (ye45 - yb45)
    mov ecx, ye45 - yb45
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye45 - yb45)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb45:
    lock add [WV], edx
ye45:
zz45:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 46 lock inc dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz46
    mov esi, CODE_BASE + yb46
    mov edi, 0x20000 + LIM + 1 - (ye46 - yb46)
    mov ecx, ye46 - yb46
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye46 - yb46)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb46:
    lock inc dword [WV]
ye46:
zz46:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 47 sar word [WV], cl (20700)
    CL
    mov dword [ss:RESUME], zz47
    mov esi, CODE_BASE + yb47
    mov edi, 0x20000 + LIM + 1 - (ye47 - yb47)
    mov ecx, ye47 - yb47
    rep movsb
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 3
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye47 - yb47)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb47:
    sar word [WV], cl
ye47:
zz47:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 48 push dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz48
    mov esi, CODE_BASE + yb48
    mov edi, 0x20000 + LIM + 1 - (ye48 - yb48)
    mov ecx, ye48 - yb48
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye48 - yb48)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb48:
    push dword [WV]
ye48:
zz48:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 49 pop dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz49
    mov esi, CODE_BASE + yb49
    mov edi, 0x20000 + LIM + 1 - (ye49 - yb49)
    mov ecx, ye49 - yb49
    rep movsb
    push dword 7
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye49 - yb49)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb49:
    pop dword [WV]
ye49:
zz49:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 50 mov [WV], ds (20700)
    CL
    mov dword [ss:RESUME], zz50
    mov esi, CODE_BASE + yb50
    mov edi, 0x20000 + LIM + 1 - (ye50 - yb50)
    mov ecx, ye50 - yb50
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye50 - yb50)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb50:
    mov [WV], ds
ye50:
zz50:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 51 mov ecx, ds (20700)
    CL
    mov dword [ss:RESUME], zz51
    mov esi, CODE_BASE + yb51
    mov edi, 0x20000 + LIM + 1 - (ye51 - yb51)
    mov ecx, ye51 - yb51
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye51 - yb51)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb51:
    mov ecx, ds
ye51:
zz51:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 52 mov es, [WV] (20700)
    CL
    mov dword [ss:RESUME], zz52
    mov esi, CODE_BASE + yb52
    mov edi, 0x20000 + LIM + 1 - (ye52 - yb52)
    mov ecx, ye52 - yb52
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye52 - yb52)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb52:
    mov es, [WV]
ye52:
zz52:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 53 les ecx, [WV] (20700)
    CL
    mov dword [ss:RESUME], zz53
    mov esi, CODE_BASE + yb53
    mov edi, 0x20000 + LIM + 1 - (ye53 - yb53)
    mov ecx, ye53 - yb53
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye53 - yb53)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb53:
    les ecx, [WV]
ye53:
zz53:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 54 les ecx, [WV] (20704)
    CL
    mov dword [ss:RESUME], zz54
    mov esi, CODE_BASE + yb54
    mov edi, 0x20000 + LIM + 1 - (ye54 - yb54)
    mov ecx, ye54 - yb54
    rep movsb
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye54 - yb54)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb54:
    les ecx, [WV]
ye54:
zz54:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 55 lds ecx, [WV] (20700)
    CL
    mov dword [ss:RESUME], zz55
    mov esi, CODE_BASE + yb55
    mov edi, 0x20000 + LIM + 1 - (ye55 - yb55)
    mov ecx, ye55 - yb55
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye55 - yb55)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb55:
    lds ecx, [WV]
ye55:
zz55:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 56 lfs ecx, [WV] (20704)
    CL
    mov dword [ss:RESUME], zz56
    mov esi, CODE_BASE + yb56
    mov edi, 0x20000 + LIM + 1 - (ye56 - yb56)
    mov ecx, ye56 - yb56
    rep movsb
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye56 - yb56)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb56:
    lfs ecx, [WV]
ye56:
zz56:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 57 movsd (20700)
    CL
    mov dword [ss:RESUME], zz57
    mov esi, CODE_BASE + yb57
    mov edi, 0x20000 + LIM + 1 - (ye57 - yb57)
    mov ecx, ye57 - yb57
    rep movsb
    mov esi, WV
    mov edi, WV + 0x80
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye57 - yb57)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb57:
    movsd
ye57:
zz57:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 58 movsb (20700)
    CL
    mov dword [ss:RESUME], zz58
    mov esi, CODE_BASE + yb58
    mov edi, 0x20000 + LIM + 1 - (ye58 - yb58)
    mov ecx, ye58 - yb58
    rep movsb
    mov esi, WV + 0x80
    mov edi, WV + 1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye58 - yb58)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb58:
    movsb
ye58:
zz58:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 59 stosw (20700)
    CL
    mov dword [ss:RESUME], zz59
    mov esi, CODE_BASE + yb59
    mov edi, 0x20000 + LIM + 1 - (ye59 - yb59)
    mov ecx, ye59 - yb59
    rep movsb
    mov edi, WV + 2
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye59 - yb59)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb59:
    stosw
ye59:
zz59:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 60 lodsd (20700)
    CL
    mov dword [ss:RESUME], zz60
    mov esi, CODE_BASE + yb60
    mov edi, 0x20000 + LIM + 1 - (ye60 - yb60)
    mov ecx, ye60 - yb60
    rep movsb
    mov esi, WV
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye60 - yb60)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb60:
    lodsd
ye60:
zz60:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 61 cmpsd (20700)
    CL
    mov dword [ss:RESUME], zz61
    mov esi, CODE_BASE + yb61
    mov edi, 0x20000 + LIM + 1 - (ye61 - yb61)
    mov ecx, ye61 - yb61
    rep movsb
    mov esi, WV
    mov edi, WV + 0x80
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye61 - yb61)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb61:
    cmpsd
ye61:
zz61:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 62 cmpsb (20700)
    CL
    mov dword [ss:RESUME], zz62
    mov esi, CODE_BASE + yb62
    mov edi, 0x20000 + LIM + 1 - (ye62 - yb62)
    mov ecx, ye62 - yb62
    rep movsb
    mov esi, WV + 0x80
    mov edi, WV
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye62 - yb62)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb62:
    cmpsb
ye62:
zz62:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 63 scasd (20700)
    CL
    mov dword [ss:RESUME], zz63
    mov esi, CODE_BASE + yb63
    mov edi, 0x20000 + LIM + 1 - (ye63 - yb63)
    mov ecx, ye63 - yb63
    rep movsb
    mov edi, WV
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye63 - yb63)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb63:
    scasd
ye63:
zz63:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 64 rep movsb (20703)
    CL
    mov dword [ss:RESUME], zz64
    mov esi, CODE_BASE + yb64
    mov edi, 0x20000 + LIM + 1 - (ye64 - yb64)
    mov ecx, ye64 - yb64
    rep movsb
    mov esi, WV + 0x80
    mov edi, WV
    mov ecx, 0x20703
    mov dr0, ecx
    mov ecx, 4
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye64 - yb64)
    mov eax, 0x00030402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb64:
    rep movsb
ye64:
zz64:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 65 rep stosd (20704)
    CL
    mov dword [ss:RESUME], zz65
    mov esi, CODE_BASE + yb65
    mov edi, 0x20000 + LIM + 1 - (ye65 - yb65)
    mov ecx, ye65 - yb65
    rep movsb
    mov edi, WV
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 2
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye65 - yb65)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb65:
    rep stosd
ye65:
zz65:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 66 rep lodsb (20702)
    CL
    mov dword [ss:RESUME], zz66
    mov esi, CODE_BASE + yb66
    mov edi, 0x20000 + LIM + 1 - (ye66 - yb66)
    mov ecx, ye66 - yb66
    rep movsb
    mov esi, WV
    mov ecx, 0x20702
    mov dr0, ecx
    mov ecx, 3
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye66 - yb66)
    mov eax, 0x00030402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb66:
    rep lodsb
ye66:
zz66:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 67 repe cmpsb (20702)
    CL
    mov dword [ss:RESUME], zz67
    mov esi, CODE_BASE + yb67
    mov edi, 0x20000 + LIM + 1 - (ye67 - yb67)
    mov ecx, ye67 - yb67
    rep movsb
    mov esi, WV
    mov edi, WV
    mov ecx, 0x20702
    mov dr0, ecx
    mov ecx, 3
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye67 - yb67)
    mov eax, 0x00030402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb67:
    repe cmpsb
ye67:
zz67:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 68 repne scasb (2070B)
    CL
    mov dword [ss:RESUME], zz68
    mov esi, CODE_BASE + yb68
    mov edi, 0x20000 + LIM + 1 - (ye68 - yb68)
    mov ecx, ye68 - yb68
    rep movsb
    mov edi, WV + 9
    mov ecx, 0x2070B
    mov dr0, ecx
    mov ecx, 3
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye68 - yb68)
    mov eax, 0x00030402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb68:
    repne scasb
ye68:
zz68:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 69 mul dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz69
    mov esi, CODE_BASE + yb69
    mov edi, 0x20000 + LIM + 1 - (ye69 - yb69)
    mov ecx, ye69 - yb69
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye69 - yb69)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb69:
    mul dword [WV]
ye69:
zz69:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 70 div dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz70
    mov esi, CODE_BASE + yb70
    mov edi, 0x20000 + LIM + 1 - (ye70 - yb70)
    mov ecx, ye70 - yb70
    rep movsb
    xor edx, edx
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye70 - yb70)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb70:
    div dword [WV]
ye70:
zz70:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 71 idiv word [WV] (20700)
    CL
    mov dword [ss:RESUME], zz71
    mov esi, CODE_BASE + yb71
    mov edi, 0x20000 + LIM + 1 - (ye71 - yb71)
    mov ecx, ye71 - yb71
    rep movsb
    xor edx, edx
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye71 - yb71)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb71:
    idiv word [WV]
ye71:
zz71:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 72 bound ecx, [WV] (20700)
    CL
    mov dword [ss:RESUME], zz72
    mov esi, CODE_BASE + yb72
    mov edi, 0x20000 + LIM + 1 - (ye72 - yb72)
    mov ecx, ye72 - yb72
    rep movsb
    mov dword [WV + 4], 0x20
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x10
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye72 - yb72)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb72:
    bound ecx, [WV]
ye72:
zz72:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 73 bound ecx, [WV] (20704)
    CL
    mov dword [ss:RESUME], zz73
    mov esi, CODE_BASE + yb73
    mov edi, 0x20000 + LIM + 1 - (ye73 - yb73)
    mov ecx, ye73 - yb73
    rep movsb
    mov dword [WV + 4], 0x20
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x10
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye73 - yb73)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb73:
    bound ecx, [WV]
ye73:
zz73:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 74 sgdt [WV] (20700)
    CL
    mov dword [ss:RESUME], zz74
    mov esi, CODE_BASE + yb74
    mov edi, 0x20000 + LIM + 1 - (ye74 - yb74)
    mov ecx, ye74 - yb74
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye74 - yb74)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb74:
    sgdt [WV]
ye74:
zz74:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 75 sgdt [WV] (20704)
    CL
    mov dword [ss:RESUME], zz75
    mov esi, CODE_BASE + yb75
    mov edi, 0x20000 + LIM + 1 - (ye75 - yb75)
    mov ecx, ye75 - yb75
    rep movsb
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye75 - yb75)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb75:
    sgdt [WV]
ye75:
zz75:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 76 sidt [WV] (20700)
    CL
    mov dword [ss:RESUME], zz76
    mov esi, CODE_BASE + yb76
    mov edi, 0x20000 + LIM + 1 - (ye76 - yb76)
    mov ecx, ye76 - yb76
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye76 - yb76)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb76:
    sidt [WV]
ye76:
zz76:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 77 smsw [WV] (20700)
    CL
    mov dword [ss:RESUME], zz77
    mov esi, CODE_BASE + yb77
    mov edi, 0x20000 + LIM + 1 - (ye77 - yb77)
    mov ecx, ye77 - yb77
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye77 - yb77)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb77:
    smsw [WV]
ye77:
zz77:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 78 sldt [WV] (20700)
    CL
    mov dword [ss:RESUME], zz78
    mov esi, CODE_BASE + yb78
    mov edi, 0x20000 + LIM + 1 - (ye78 - yb78)
    mov ecx, ye78 - yb78
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye78 - yb78)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb78:
    sldt [WV]
ye78:
zz78:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 79 str [WV] (20700)
    CL
    mov dword [ss:RESUME], zz79
    mov esi, CODE_BASE + yb79
    mov edi, 0x20000 + LIM + 1 - (ye79 - yb79)
    mov ecx, ye79 - yb79
    rep movsb
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye79 - yb79)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb79:
    str [WV]
ye79:
zz79:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 80 lgdt [WV + 0x40] (20740)
    CL
    mov dword [ss:RESUME], zz80
    mov esi, CODE_BASE + yb80
    mov edi, 0x20000 + LIM + 1 - (ye80 - yb80)
    mov ecx, ye80 - yb80
    rep movsb
    sgdt [WV + 0x40]
    mov ecx, 0x20740
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye80 - yb80)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb80:
    lgdt [WV + 0x40]
ye80:
zz80:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 81 lidt [WV + 0x40] (20744)
    CL
    mov dword [ss:RESUME], zz81
    mov esi, CODE_BASE + yb81
    mov edi, 0x20000 + LIM + 1 - (ye81 - yb81)
    mov ecx, ye81 - yb81
    rep movsb
    sidt [WV + 0x40]
    mov ecx, 0x20744
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye81 - yb81)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb81:
    lidt [WV + 0x40]
ye81:
zz81:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 82 lmsw [WV] (20700)
    CL
    mov dword [ss:RESUME], zz82
    mov esi, CODE_BASE + yb82
    mov edi, 0x20000 + LIM + 1 - (ye82 - yb82)
    mov ecx, ye82 - yb82
    rep movsb
    smsw [WV]
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye82 - yb82)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb82:
    lmsw [WV]
ye82:
zz82:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 83 lldt [WV] (20700)
    CL
    mov dword [ss:RESUME], zz83
    mov esi, CODE_BASE + yb83
    mov edi, 0x20000 + LIM + 1 - (ye83 - yb83)
    mov ecx, ye83 - yb83
    rep movsb
    mov dword [WV], 0
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye83 - yb83)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb83:
    lldt [WV]
ye83:
zz83:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 84 lar ecx, [WV] (20700)
    CL
    mov dword [ss:RESUME], zz84
    mov esi, CODE_BASE + yb84
    mov edi, 0x20000 + LIM + 1 - (ye84 - yb84)
    mov ecx, ye84 - yb84
    rep movsb
    mov dword [WV], 8
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye84 - yb84)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb84:
    lar ecx, [WV]
ye84:
zz84:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 85 lsl ecx, [WV] (20700)
    CL
    mov dword [ss:RESUME], zz85
    mov esi, CODE_BASE + yb85
    mov edi, 0x20000 + LIM + 1 - (ye85 - yb85)
    mov ecx, ye85 - yb85
    rep movsb
    mov dword [WV], 8
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye85 - yb85)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb85:
    lsl ecx, [WV]
ye85:
zz85:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 86 verr [WV] (20700)
    CL
    mov dword [ss:RESUME], zz86
    mov esi, CODE_BASE + yb86
    mov edi, 0x20000 + LIM + 1 - (ye86 - yb86)
    mov ecx, ye86 - yb86
    rep movsb
    mov dword [WV], 8
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye86 - yb86)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb86:
    verr [WV]
ye86:
zz86:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 87 arpl [WV], dx (20700)
    CL
    mov dword [ss:RESUME], zz87
    mov esi, CODE_BASE + yb87
    mov edi, 0x20000 + LIM + 1 - (ye87 - yb87)
    mov ecx, ye87 - yb87
    rep movsb
    mov edx, 3
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye87 - yb87)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb87:
    arpl [WV], dx
ye87:
zz87:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 88 fst dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz88
    mov esi, CODE_BASE + yb88
    mov edi, 0x20000 + LIM + 1 - (ye88 - yb88)
    mov ecx, ye88 - yb88
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye88 - yb88)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb88:
    fst dword [WV]
ye88:
zz88:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 89 fstp dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz89
    mov esi, CODE_BASE + yb89
    mov edi, 0x20000 + LIM + 1 - (ye89 - yb89)
    mov ecx, ye89 - yb89
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye89 - yb89)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb89:
    fstp dword [WV]
ye89:
zz89:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 90 fst qword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz90
    mov esi, CODE_BASE + yb90
    mov edi, 0x20000 + LIM + 1 - (ye90 - yb90)
    mov ecx, ye90 - yb90
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye90 - yb90)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb90:
    fst qword [WV]
ye90:
zz90:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 91 fstp qword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz91
    mov esi, CODE_BASE + yb91
    mov edi, 0x20000 + LIM + 1 - (ye91 - yb91)
    mov ecx, ye91 - yb91
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye91 - yb91)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb91:
    fstp qword [WV]
ye91:
zz91:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 92 fstp tword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz92
    mov esi, CODE_BASE + yb92
    mov edi, 0x20000 + LIM + 1 - (ye92 - yb92)
    mov ecx, ye92 - yb92
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye92 - yb92)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb92:
    fstp tword [WV]
ye92:
zz92:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 93 fist word [WV] (20700)
    CL
    mov dword [ss:RESUME], zz93
    mov esi, CODE_BASE + yb93
    mov edi, 0x20000 + LIM + 1 - (ye93 - yb93)
    mov ecx, ye93 - yb93
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye93 - yb93)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb93:
    fist word [WV]
ye93:
zz93:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 94 fistp word [WV] (20700)
    CL
    mov dword [ss:RESUME], zz94
    mov esi, CODE_BASE + yb94
    mov edi, 0x20000 + LIM + 1 - (ye94 - yb94)
    mov ecx, ye94 - yb94
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye94 - yb94)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb94:
    fistp word [WV]
ye94:
zz94:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 95 fist dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz95
    mov esi, CODE_BASE + yb95
    mov edi, 0x20000 + LIM + 1 - (ye95 - yb95)
    mov ecx, ye95 - yb95
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye95 - yb95)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb95:
    fist dword [WV]
ye95:
zz95:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 96 fistp dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz96
    mov esi, CODE_BASE + yb96
    mov edi, 0x20000 + LIM + 1 - (ye96 - yb96)
    mov ecx, ye96 - yb96
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye96 - yb96)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb96:
    fistp dword [WV]
ye96:
zz96:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 97 fistp qword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz97
    mov esi, CODE_BASE + yb97
    mov edi, 0x20000 + LIM + 1 - (ye97 - yb97)
    mov ecx, ye97 - yb97
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye97 - yb97)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb97:
    fistp qword [WV]
ye97:
zz97:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 98 fbstp [WV] (20700)
    CL
    mov dword [ss:RESUME], zz98
    mov esi, CODE_BASE + yb98
    mov edi, 0x20000 + LIM + 1 - (ye98 - yb98)
    mov ecx, ye98 - yb98
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye98 - yb98)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb98:
    fbstp [WV]
ye98:
zz98:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 99 fnstcw [WV] (20700)
    CL
    mov dword [ss:RESUME], zz99
    mov esi, CODE_BASE + yb99
    mov edi, 0x20000 + LIM + 1 - (ye99 - yb99)
    mov ecx, ye99 - yb99
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye99 - yb99)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb99:
    fnstcw [WV]
ye99:
zz99:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 100 fnstsw [WV] (20700)
    CL
    mov dword [ss:RESUME], zz100
    mov esi, CODE_BASE + yb100
    mov edi, 0x20000 + LIM + 1 - (ye100 - yb100)
    mov ecx, ye100 - yb100
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye100 - yb100)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb100:
    fnstsw [WV]
ye100:
zz100:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 101 fld dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz101
    mov esi, CODE_BASE + yb101
    mov edi, 0x20000 + LIM + 1 - (ye101 - yb101)
    mov ecx, ye101 - yb101
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye101 - yb101)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb101:
    fld dword [WV]
ye101:
zz101:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 102 fld qword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz102
    mov esi, CODE_BASE + yb102
    mov edi, 0x20000 + LIM + 1 - (ye102 - yb102)
    mov ecx, ye102 - yb102
    rep movsb
    fninit
    fld1
    mov dword [WV + 4], 0x3FF00000
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye102 - yb102)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb102:
    fld qword [WV]
ye102:
zz102:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 103 fld tword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz103
    mov esi, CODE_BASE + yb103
    mov edi, 0x20000 + LIM + 1 - (ye103 - yb103)
    mov ecx, ye103 - yb103
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye103 - yb103)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb103:
    fld tword [WV]
ye103:
zz103:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 104 fild word [WV] (20700)
    CL
    mov dword [ss:RESUME], zz104
    mov esi, CODE_BASE + yb104
    mov edi, 0x20000 + LIM + 1 - (ye104 - yb104)
    mov ecx, ye104 - yb104
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye104 - yb104)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb104:
    fild word [WV]
ye104:
zz104:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 105 fild dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz105
    mov esi, CODE_BASE + yb105
    mov edi, 0x20000 + LIM + 1 - (ye105 - yb105)
    mov ecx, ye105 - yb105
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye105 - yb105)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb105:
    fild dword [WV]
ye105:
zz105:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 106 fild qword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz106
    mov esi, CODE_BASE + yb106
    mov edi, 0x20000 + LIM + 1 - (ye106 - yb106)
    mov ecx, ye106 - yb106
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye106 - yb106)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb106:
    fild qword [WV]
ye106:
zz106:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 107 fadd dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz107
    mov esi, CODE_BASE + yb107
    mov edi, 0x20000 + LIM + 1 - (ye107 - yb107)
    mov ecx, ye107 - yb107
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye107 - yb107)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb107:
    fadd dword [WV]
ye107:
zz107:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 108 fmul qword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz108
    mov esi, CODE_BASE + yb108
    mov edi, 0x20000 + LIM + 1 - (ye108 - yb108)
    mov ecx, ye108 - yb108
    rep movsb
    fninit
    fld1
    mov dword [WV + 4], 0x3FF00000
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye108 - yb108)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb108:
    fmul qword [WV]
ye108:
zz108:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 109 fiadd dword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz109
    mov esi, CODE_BASE + yb109
    mov edi, 0x20000 + LIM + 1 - (ye109 - yb109)
    mov ecx, ye109 - yb109
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye109 - yb109)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb109:
    fiadd dword [WV]
ye109:
zz109:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 110 ficomp word [WV] (20700)
    CL
    mov dword [ss:RESUME], zz110
    mov esi, CODE_BASE + yb110
    mov edi, 0x20000 + LIM + 1 - (ye110 - yb110)
    mov ecx, ye110 - yb110
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye110 - yb110)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb110:
    ficomp word [WV]
ye110:
zz110:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 111 fcomp qword [WV] (20700)
    CL
    mov dword [ss:RESUME], zz111
    mov esi, CODE_BASE + yb111
    mov edi, 0x20000 + LIM + 1 - (ye111 - yb111)
    mov ecx, ye111 - yb111
    rep movsb
    fninit
    fld1
    mov dword [WV + 4], 0x3FF00000
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye111 - yb111)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb111:
    fcomp qword [WV]
ye111:
zz111:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 112 fldcw [WV] (20700)
    CL
    mov dword [ss:RESUME], zz112
    mov esi, CODE_BASE + yb112
    mov edi, 0x20000 + LIM + 1 - (ye112 - yb112)
    mov ecx, ye112 - yb112
    rep movsb
    fninit
    fld1
    mov word [WV], 0x37F
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye112 - yb112)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb112:
    fldcw [WV]
ye112:
zz112:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 113 fnstenv [WV] (20700)
    CL
    mov dword [ss:RESUME], zz113
    mov esi, CODE_BASE + yb113
    mov edi, 0x20000 + LIM + 1 - (ye113 - yb113)
    mov ecx, ye113 - yb113
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye113 - yb113)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb113:
    fnstenv [WV]
ye113:
zz113:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 114 fst qword [WV] (20704)
    CL
    mov dword [ss:RESUME], zz114
    mov esi, CODE_BASE + yb114
    mov edi, 0x20000 + LIM + 1 - (ye114 - yb114)
    mov ecx, ye114 - yb114
    rep movsb
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye114 - yb114)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb114:
    fst qword [WV]
ye114:
zz114:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 115 fstp tword [WV] (20704)
    CL
    mov dword [ss:RESUME], zz115
    mov esi, CODE_BASE + yb115
    mov edi, 0x20000 + LIM + 1 - (ye115 - yb115)
    mov ecx, ye115 - yb115
    rep movsb
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye115 - yb115)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb115:
    fstp tword [WV]
ye115:
zz115:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 116 fstp tword [WV] (20708)
    CL
    mov dword [ss:RESUME], zz116
    mov esi, CODE_BASE + yb116
    mov edi, 0x20000 + LIM + 1 - (ye116 - yb116)
    mov ecx, ye116 - yb116
    rep movsb
    fninit
    fld1
    mov ecx, 0x20708
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye116 - yb116)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb116:
    fstp tword [WV]
ye116:
zz116:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 117 fld qword [WV] (20704)
    CL
    mov dword [ss:RESUME], zz117
    mov esi, CODE_BASE + yb117
    mov edi, 0x20000 + LIM + 1 - (ye117 - yb117)
    mov ecx, ye117 - yb117
    rep movsb
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye117 - yb117)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb117:
    fld qword [WV]
ye117:
zz117:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 118 fld tword [WV] (20708)
    CL
    mov dword [ss:RESUME], zz118
    mov esi, CODE_BASE + yb118
    mov edi, 0x20000 + LIM + 1 - (ye118 - yb118)
    mov ecx, ye118 - yb118
    rep movsb
    fninit
    fld1
    mov ecx, 0x20708
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye118 - yb118)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb118:
    fld tword [WV]
ye118:
zz118:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 119 fistp qword [WV] (20704)
    CL
    mov dword [ss:RESUME], zz119
    mov esi, CODE_BASE + yb119
    mov edi, 0x20000 + LIM + 1 - (ye119 - yb119)
    mov ecx, ye119 - yb119
    rep movsb
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye119 - yb119)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb119:
    fistp qword [WV]
ye119:
zz119:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 120 fnstenv [WV] (20718)
    CL
    mov dword [ss:RESUME], zz120
    mov esi, CODE_BASE + yb120
    mov edi, 0x20000 + LIM + 1 - (ye120 - yb120)
    mov ecx, ye120 - yb120
    rep movsb
    fninit
    fld1
    mov ecx, 0x20718
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye120 - yb120)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb120:
    fnstenv [WV]
ye120:
zz120:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 121 fnsave [WV] (20700)
    CL
    mov dword [ss:RESUME], zz121
    mov esi, CODE_BASE + yb121
    mov edi, 0x20000 + LIM + 1 - (ye121 - yb121)
    mov ecx, ye121 - yb121
    rep movsb
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye121 - yb121)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb121:
    fnsave [WV]
ye121:
zz121:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 122 fnsave [WV] (20768)
    CL
    mov dword [ss:RESUME], zz122
    mov esi, CODE_BASE + yb122
    mov edi, 0x20000 + LIM + 1 - (ye122 - yb122)
    mov ecx, ye122 - yb122
    rep movsb
    fninit
    fld1
    mov ecx, 0x20768
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye122 - yb122)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb122:
    fnsave [WV]
ye122:
zz122:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 123 fldenv [WV] (20708)
    CL
    mov dword [ss:RESUME], zz123
    mov esi, CODE_BASE + yb123
    mov edi, 0x20000 + LIM + 1 - (ye123 - yb123)
    mov ecx, ye123 - yb123
    rep movsb
    fninit
    fld1
    fnstenv [WV]
    mov ecx, 0x20708
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye123 - yb123)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb123:
    fldenv [WV]
ye123:
zz123:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 124 frstor [WV] (2071C)
    CL
    mov dword [ss:RESUME], zz124
    mov esi, CODE_BASE + yb124
    mov edi, 0x20000 + LIM + 1 - (ye124 - yb124)
    mov ecx, ye124 - yb124
    rep movsb
    fninit
    fld1
    fnsave [WV]
    mov ecx, 0x2071C
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye124 - yb124)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb124:
    frstor [WV]
ye124:
zz124:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    ; 125 frstor [WV] (20768)
    CL
    mov dword [ss:RESUME], zz125
    mov esi, CODE_BASE + yb125
    mov edi, 0x20000 + LIM + 1 - (ye125 - yb125)
    mov ecx, ye125 - yb125
    rep movsb
    fninit
    fld1
    fnsave [WV]
    mov ecx, 0x20768
    mov dr0, ecx
    mov ecx, 0x77
    push dword 2
    push dword 0x38
    push dword LIM + 1 - (ye125 - yb125)
    mov eax, 0x000F0402
    mov dr7, eax
    mov eax, 0x20710
    iretd
yb125:
    frstor [WV]
ye125:
zz125:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld

    mov al, 1
    out STATUS_PORT, al
    hlt
