; p2i_dbpf: a data breakpoint and the next instruction's bytes on a page that is not there: the trap comes first (fetchord). The words demanded are
; ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 6 7 (hexadecimal): the A bit of a page that is looked at too early.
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
; a data breakpoint (DR0) hit by an instruction and the next instruction's bytes on a page that is not there (or past the CS limit): the trap of the instruction before must come first, then the fault
; Each event: kind, EIP, CS, EFLAGS, ESP (and for #PF its error code and CR2)
NEXTP equ 0x50000                       ; linear; EIP 40000h
STOPP equ 0x20410
    jmp st_go
st_db:
    push eax
    mov eax, 0xDB000001
    out DATA_PORT, eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 8]
    out DATA_PORT, eax
    mov eax, [esp + 12]
    out DATA_PORT, eax
    lea eax, [esp + 4]
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    cmp dword [esp + 8], 0x10000        ; a frame with an error code on top? (CS's place holds an EIP)
    pop eax
    jb .g
.g: cmp dword [esp + 8], 8              ; well formed: EIP, CS, EFLAGS; else error code, EIP, CS
    jne .ok
    add esp, 4
.ok:
    iretd
st_pf:
    push eax
    mov eax, 0xFB00000E
    out DATA_PORT, eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 8]
    out DATA_PORT, eax
    mov eax, [esp + 16]
    out DATA_PORT, eax
    mov eax, cr2
    out DATA_PORT, eax
    or dword [ss:PTAB + 0x50 * 4], 1    ; the page is back
    invlpg [ss:NEXTP]
    pop eax
    add esp, 4
    iretd
%macro SGATE 3
    mov word [CODE_BASE + idt + 8 * %1], %2
    mov word [CODE_BASE + idt + 8 * %1 + 2], 0x08
    mov word [CODE_BASE + idt + 8 * %1 + 4], %3
    mov word [CODE_BASE + idt + 8 * %1 + 6], 0
%endmacro
; %1 bytes before the page's end where the code starts, %2 EFLAGS, %3.. its bytes (they end on the page's end or cross it)
%macro PG 3+
    BEGIN
    mov dword [ss:RESUME], %%back
    or dword [PTAB + 0x50 * 4], 1
    mov eax, cr3
    mov cr3, eax
    mov edi, NEXTP - 0x40
    mov ecx, 0x60
    mov al, 0x90
    rep stosb
    mov byte [NEXTP + 5], 0x36
    mov byte [NEXTP + 6], 0xFF
    mov byte [NEXTP + 7], 0x25
    mov dword [NEXTP + 8], RESUME
    mov esi, CODE_BASE + %%bytes
    mov edi, NEXTP - %1
    mov ecx, %%be - %%bytes
    rep movsb
    and dword [PTAB + 0x50 * 4], 0xFFFFFFFE
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x10
    mov eax, 0x10
    mov ecx, 3
    mov edx, 0x21010
    mov esi, 0x21000
    push dword 0x10
    push dword %2
    push dword 8
    push dword NEXTP - CODE_BASE - %1
    iretd
%%bytes:
    %3
%%be:
%%back:
    push dword 2
    popfd
    mov esp, 0x38000
%endmacro
st_go:
    SGATE 1, st_db, 0x8E00
    SGATE 14, st_pf, 0x8E00
    xor eax, eax
    mov dr6, eax
%assign FL 2
%macro PD 3+
    mov eax, %1
    mov dr0, eax
    mov eax, 0x000F0001
    mov dr7, eax
    PG %2, FL, %3
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
%endmacro
    PD 0x21010, 1, nop
    PD 0x21010, 2, db 0x89, 0x02        ; mov [edx], eax
    PD 0x21010, 2, db 0x8B, 0x02        ; mov eax, [edx]
    PD 0x21010, 2, db 0x01, 0x02        ; add [edx], eax
    PD 0x21000, 1, db 0xAC              ; lodsb
    PD 0x21010, 3, db 0x0F, 0xAF, 0x02  ; imul eax, [edx]
    PD 0x21010, 2, db 0xF7, 0x22        ; mul dword [edx]
    PD 0x21010, 3, db 0x89, 0x02, 0x90  ; mov [edx], eax and a nop
    PD 0x21010, 4, db 0x89, 0x02, 0xEB, 0x00    ; and a jump to the absent page

    mov al, 1
    out STATUS_PORT, al
    hlt
