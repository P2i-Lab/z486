; p2i_tskmovs: the new task's CR3 behind a page fault through a task gate, string instructions too, without and with an armed breakpoint (792). The
; words demanded are a real Intel processor's (i5, /dev/kvm).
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
; a page fault of an instruction through a task gate, the handler's task with another CR3, without and with an armed breakpoint (at an address that nobody uses)
; words: case, FA0000EE, the error code, CR2, CR3 in the handler's task (18h more is right), CR3 behind its IRET, DR6's low half
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
VR  equ 0x2F800                             ; 0 ESP
TA  equ 0x40000
TC  equ 0x43000                             ; the handler's task
PT  equ 0x1000
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC TA, 0x67, 0x89, 0x0                ; 18
    DESC TC, 0x67, 0x89, 0x0                ; 20
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x3FF
    dd ID
%macro SAYE 0
    out DATA_PORT, eax
%endmacro
tc: mov eax, 0xFA0000EE
    SAYE
    cmp dword [VR + 4], 1
    je .d
    pop eax                                 ; the error code
.d: SAYE
    mov eax, cr2
    SAYE
    mov eax, cr3
    SAYE
    mov dword [PT + 0x47 * 4], 0x47007      ; the page is there now
    mov eax, cr3
    mov cr3, eax
    iretd
    jmp near tc
body:
    mov ax, 0x10
    mov es, ax
    mov esi, CODE_BASE + g2
    mov edi, GD
    mov ecx, (g2e - g2) / 4
    rep movsd
    mov edi, ID
    mov ecx, 0x100
    xor eax, eax
    rep stosd
    mov dword [ID + 14 * 8], 0x20 << 16
    mov dword [ID + 14 * 8 + 4], 0x8500
    mov dword [ID + 1 * 8], 0x20 << 16
    mov dword [ID + 1 * 8 + 4], 0x8500
    mov edi, TA
    mov ecx, 0x1A
    rep stosd
    mov edi, TC
    mov ecx, 0x1A
    rep stosd
    mov eax, cr3
    mov [TA + 0x1C], eax
    or eax, 0x18
    mov [TC + 0x1C], eax
    mov dword [TA + 0x64], 0x680000
    mov dword [TC + 0x64], 0x680000
    mov dword [TC + 0x20], tc - $$
    mov dword [TC + 0x24], 2
    mov dword [TC + 0x38], 0x3C000
    mov dword [TC + 0x4C], 8
    mov eax, 0x10
    mov [TC + 0x48], eax
    mov [TC + 0x50], eax
    mov [TC + 0x54], eax
    mov [TC + 0x58], eax
    mov [TC + 0x5C], eax
    lgdt [cs:gd2]
    lidt [cs:id2]
    mov ax, 0x18
    ltr ax
    xor eax, eax
    lldt ax
    mov esp, 0x38000
%macro ONE 1+
    BEGIN
    mov dword [PT + 0x47 * 4], 0x47006
    mov dword [VR + 4], 0
    mov eax, cr3
    mov cr3, eax
    mov esi, 0x46100
    mov edi, 0x47100
    mov ecx, 3
    xor eax, eax
    mov dr6, eax
    %1
    mov eax, cr3
    SAYE
    mov eax, dr6
    and eax, 0xF00F
    SAYE
%endmacro
    ONE mov [edi], eax                      ; 1-4 no breakpoint
    ONE movsb
    ONE rep movsd
    ONE stosd
    mov eax, 0x2FF00                        ; an armed breakpoint: writes of a double word that nobody writes
    mov dr0, eax
    mov eax, 0x000D0002
    mov dr7, eax
    ONE mov [edi], eax                      ; 5-8
    ONE movsb
    ONE rep movsd
    ONE stosd
    xor eax, eax
    mov dr7, eax
    mov eax, 0x47104                        ; 9-B: a data breakpoint's own exception through the task gate; the page is there
    mov dr0, eax
    mov eax, 0x000D0002
    mov dr7, eax
%macro TWO 1+
    BEGIN
    mov dword [VR + 4], 1
    mov dword [PT + 0x47 * 4], 0x47007
    mov eax, cr3
    mov cr3, eax
    mov esi, 0x46104
    mov edi, 0x47104
    mov ecx, 1
    xor eax, eax
    mov dr6, eax
    %1
    nop
    mov eax, cr3
    SAYE
    mov eax, dr6
    and eax, 0xF00F
    SAYE
%endmacro
    TWO mov [edi], eax
    TWO movsd
    TWO rep movsd
    TWO stosd
    xor eax, eax
    mov dr7, eax

    mov al, 1
    out STATUS_PORT, al
    hlt
