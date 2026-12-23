; p2i_popfint: STI, POPF, CLI and an interrupt that waits: the instruction at whose end it is taken (popfint). The words demanded are a real Intel
; processor's (i5, /dev/kvm).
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
    jmp near body
ih:                             ; the interrupt: where it came (from the tested instruction), IF and the level in the frame
    push eax
    mov eax, 0xFB000021
    out DATA_PORT, eax
    mov eax, [ss:esp + 4]
    sub eax, [ss:RESUME + 4]
    out DATA_PORT, eax
    mov eax, [ss:esp + 12]
    and eax, 0x200
    out DATA_PORT, eax
    pop eax
    iretd
i22:                            ; INT 22h: where it came from
    push eax
    mov eax, 0xFB000022
    out DATA_PORT, eax
    pop eax
    iretd
%macro PF 1                     ; flags for a POPFD
    push dword %1
%endmacro
%macro PW 1                     ; flags for a POPF
    push word %1
%endmacro
%macro PI 1                     ; a frame for an IRETD that goes to the instruction behind it
    push dword %1
    push dword 8
    push dword 0
    mov dword [ss:esp], (%%b - $$) + 0
%%b:
%endmacro
%macro IR 2-7 nop, nop, nop, nop, nop
    BEGIN
    cli
    mov ax, 0x10
    mov al, 0x21
    out 0xF4, al
    mov al, 1
    out 0xE8, al
    mov ecx, 30
%%w: dec ecx
    jnz %%w
    mov ax, 0x10
    mov dword [RESUME + 4], %%i
    %1
%%i: %2
    %3
    %4
    %5
    %6
    %7
    sti
    nop
    nop
    cli
    mov esp, 0x38000
%endmacro
%macro IRI 2-5 nop, nop, nop      ; the same behind an IRETD to the next instruction
    BEGIN
    cli
    mov al, 0x21
    out 0xF4, al
    mov al, 1
    out 0xE8, al
    mov ecx, 30
%%w: dec ecx
    jnz %%w
    mov ax, 0x10
    mov dword [RESUME + 4], %%i
    push dword %1
    push dword 8
    push dword %%t
%%i: iretd
%%t: %2
    %3
    %4
    %5
    sti
    nop
    nop
    cli
    mov esp, 0x38000
%endmacro
body:
    mov eax, CODE_BASE + idt + 0x108
    mov dword [eax], 0x00080000 | (ih - $$)
    mov dword [eax + 4], 0x00008E00
    mov dword [eax + 8], 0x00080000 | (i22 - $$)
    mov dword [eax + 12], 0x00008E00
    IR {PF 0x202}, {popfd}
    IR {PF 0x202}, {popfd}, {cli}
    IR {PW 0x202}, {popf}, {cli}
    IR {PW 0x202}, {popf}, {nop}
    IR {nop}, {sti}
    IR {nop}, {sti}, {cli}
    IR {nop}, {sti}, {nop}, {cli}
    IR {nop}, {sti}, {inc eax}, {inc eax}
    IR {PF 0x202}, {popfd}, {mov ss, ax}, {nop}
    IR {PF 0x202}, {popfd}, {inc eax}, {cli}
    IR {PF 0x202}, {sti}, {popfd}, {nop}
    IR {PF 0x2}, {sti}, {popfd}, {nop}
    IR {PF 0x202}, {popfd}, {sti}, {cli}
    IR {nop}, {sti}, {mov ss, ax}, {nop}
    IR {nop}, {mov ss, ax}, {sti}, {nop}
    IR {PF 0x202}, {popfd}, {jmp short $+2}, {nop}
    IR {PF 0x202}, {popfd}, {int 0x22}, {nop}
    IR {nop}, {sti}, {int 0x22}, {nop}
    IR {PF 0x202}, {popfd}, {pushfd}, {pop eax}
    IR {PF 0x202}, {popfd}, {mov eax, [0x20000]}, {cli}
    IR {PF 0x202}, {popfd}, {push eax}, {cli}
    IR {PF 0x202}, {popfd}, {cld}, {cli}
    IR {PF 0x202}, {popfd}, {mov eax, cr0}, {cli}
    IR {nop}, {sti}, {push eax}, {pop ecx}
    IR {nop}, {sti}, {pushfd}, {popfd}, {cli}
    IR {nop}, {sti}, {in al, 0x61}, {nop}
    IRI 0x202, {nop}
    IRI 0x202, {cli}
    IRI 0x2, {nop}
    IRI 0x202, {mov ss, ax}, {nop}
    IRI 0x202, {sti}, {cli}
    IRI 0x202, {int 0x22}, {nop}
    IRI 0x202, {inc eax}, {cli}
    IRI 0x202, {jmp short $+2}, {cli}

    mov al, 1
    out STATUS_PORT, al
    hlt
