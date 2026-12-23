; p2i_ip16: 16-bit code at the end of a 64 KB segment: running past FFFFh, branches that wrap (eipw). The words demanded are a real Intel processor's
; (i5, /dev/kvm).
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
; 16-bit code at the end of a 64 KB segment: running past FFFFh, branches that wrap; limits FFFFh and 1FFFFh
SEG16   equ 0x00040000
%macro SETG 4
    mov eax, %3
    mov [%1], ax
    mov word [%1 + 2], %2
    mov word [%1 + 4], (%4) << 8
    shr eax, 16
    mov [%1 + 6], ax
%endmacro
    jmp near ya_go
%macro HH 1
    push dword 0xFA000000 + %1
    jmp near hx
%endmacro
h1: HH 1
h3: HH 3
h6: HH 6
hc: HH 0x0C
hd: HH 0x0D
he: HH 0x0E
hx: mov ax, 0x10
    mov ds, ax
    pop eax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    xor ecx, ecx
.f: mov eax, [esp + ecx * 4]
    out DATA_PORT, eax
    inc ecx
    cmp ecx, 5
    jb .f
    mov esp, 0x38000
    jmp dword [RESUME]
%macro CODE16 2+                ; offset, bytes: written there; run
    BEGIN
    mov edi, SEG16 + 0xFF00     ; INT3 around the end and at the start
    mov ecx, 0x200
    mov al, 0xCC
    rep stosb
    mov edi, SEG16
    mov ecx, 0x100
    rep stosb
    mov esi, CODE_BASE + %%b
    mov edi, SEG16 + %1
    mov ecx, %%e - %%b
    rep movsb
    mov dword [0x38000 - 4], 0x11111111
    mov dword [0x38000 - 8], 0x22222222
    mov dword [0x38000 - 12], 0x33333333
    mov dword [0x38000 - 16], 0x44444444
    mov dword [RESUME], %%n
    mov ecx, 2
    mov edi, SEG16 + 0x8000
    xor eax, eax
    jmp 0x28:%1
%%b:db %2
%%e:
%%n:
%endmacro
ya_go:
    SETG CODE_BASE + idt + 1 * 8, 0x08, h1, 0x8E
    SETG CODE_BASE + idt + 3 * 8, 0x08, h3, 0x8E
    SETG CODE_BASE + idt + 6 * 8, 0x08, h6, 0x8E
    SETG CODE_BASE + idt + 12 * 8, 0x08, hc, 0x8E
    SETG CODE_BASE + idt + 13 * 8, 0x08, hd, 0x8E
    SETG CODE_BASE + idt + 14 * 8, 0x08, he, 0x8E
    mov ax, 0x10
    mov es, ax
%assign PASSN 0
%rep 2
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B04 + PASSN * 0x10000
    CODE16 0xFFFF, 0x90                         ; 1, 21 NOP, past the end
    CODE16 0xFFFE, 0xB8, 0x34, 0x12             ; 2 an instruction across the end
    CODE16 0xFFFD, 0xB8, 0x34, 0x12             ; 3 one that ends there
    CODE16 0xFFF0, 0xEB, 0x20                   ; 4 JMP short: wraps
    CODE16 0xFFF0, 0xE9, 0x20, 0x00             ; 5 JMP near
    CODE16 0xFFFD, 0xE8, 0x10, 0x00             ; 6 CALL: the pushed IP
    CODE16 0xFFFE, 0xE2, 0x10                   ; 7 LOOP
    CODE16 0xFFFE, 0x74, 0x10                   ; 8 JZ taken
    CODE16 0xFFFE, 0x75, 0x10                   ; 9 JNZ not taken
    CODE16 0xFFFF, 0xCC                         ; 10 INT3: the pushed EIP
    CODE16 0xFFFE, 0xCD, 0x03                   ; 11 INT 3
    CODE16 0xFFFA, 0x66, 0xE9, 0x12, 0, 0, 0    ; 12 JMP rel32
    CODE16 0xFFFA, 0x66, 0xE8, 0x12, 0, 0, 0    ; 13 CALL rel32
    CODE16 0x0000, 0xEB, 0xF0                   ; 14 JMP short backwards through 0
    CODE16 0x0000, 0x66, 0xE9, 0xF0, 0xFF, 0xFF, 0xFF   ; 15 the same, 32-bit
    CODE16 0xFFFE, 0xF3, 0xAA                   ; 16 REP STOSB at the end
    CODE16 0xFFFF, 0x0F, 0x0B                   ; 17 UD2 across the end
    CODE16 0xFFFE, 0x0F, 0x0B                   ; 18 UD2 that ends there
    CODE16 0xFFFB, 0x9A, 0x20, 0x00, 0x28, 0x00 ; 19 a far call: the pushed IP
    CODE16 0xFFFE, 0xFF, 0xD0                   ; 20 CALL AX
%assign PASSN PASSN + 1
%endrep

    mov al, 1
    out STATUS_PORT, al
    hlt
