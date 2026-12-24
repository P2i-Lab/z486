; p2i_csrpl: real mode code whose CS is no multiple of 4 goes into protected mode and back without a far jump, by MOV CR0 and by LMSW: CS as it is
; read and pushed (csrpl). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; gm_cs1: real mode code whose CS has low bits 0 to 3 goes into protected mode and back without a far jump (« unreal mode » as DOS programs set it up): CS must be as before
%macro PR 1
    mov eax, %1
    out DATA_PORT, eax
%endmacro
    jmp near rm_start
align 4
rm_gdt:  dq 0
         dw 0xFFFF, 0x0000, 0x9300, 0x00CF
rm_gdtr: dw 0x0F
         dd 0x10000 + (rm_gdt - $$)
BITS 32
rm_start:
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B01
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x44], 0x00009300
    jmp dword 0x28:rm_16
BITS 16
rm_16:
    mov ax, 0x40
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short $ + 2
    and eax, 0x7FFFFFD0
    mov cr0, eax
    jmp 0x1000:rm_go
rm_go:
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    mov ax, 0x1000
    mov ds, ax
    mov es, ax
    o32 lgdt [rm_gdtr]
%macro CASEK 2                               ; low bits of CS, way (0 MOV CR0, 1 LMSW in and MOV CR0 out)
    PR 0xCA000001 + %1 + 4 * %2
    jmp (0x1000 + %1):(%%x - 16 * %1)
%%x:
%if %2
    smsw ax
    or al, 1
    lmsw ax
%else
    mov eax, cr0
    or al, 1
    mov cr0, eax
%endif
    jmp short $ + 2
    mov bx, 8
    mov fs, bx
    mov dx, cs                               ; the visible CS in protected mode
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short $ + 2
    movzx eax, dx
    out DATA_PORT, eax
    mov ax, cs                               ; and back in real mode
    movzx eax, ax
    out DATA_PORT, eax
    push cs
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    call (0x1000):(%%s)                      ; a far call: which CS is pushed?
    jmp near %%y
%%s: pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    jmp 0x1000:%%y
%%y:
    mov ax, 0x1000
    mov ds, ax
%endmacro
    CASEK 0, 0
    CASEK 1, 0
    CASEK 2, 0
    CASEK 3, 0
    CASEK 0, 1
    CASEK 1, 1
    CASEK 2, 1
    CASEK 3, 1
    PR 0xCA0000FF
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    o32 lgdt [cs:gdt_desc]
    jmp dword 0x08:rm_back
BITS 32
rm_back:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x30000

    mov al, 1
    out STATUS_PORT, al
    hlt
