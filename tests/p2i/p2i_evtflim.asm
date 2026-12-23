; p2i_evtflim: TF = 1 or a data breakpoint, and the next instruction beyond the code segment's limit: the trap comes first (fltend). The words
; demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 7 f (hexadecimal): an instruction breakpoint's RF, as in
; p2i_evorder.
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
; TF = 1 (or a data breakpoint) and the next instruction past the CS limit: the trap of the instruction before must come first, then the #GP(0)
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
; %1 DR7, %2 DR0, %3 EFLAGS, %4 bytes of code, %5.. the bytes
%macro CL 5+
    BEGIN
    mov dword [ss:RESUME], %%back
    mov eax, %2
    mov dr0, eax
    mov eax, 0x90909090
    mov [0x20000 + LIM + 1], eax
    mov [0x20000 + LIM + 5], eax
    mov esi, CODE_BASE + %%bytes
    mov edi, 0x20000 + LIM + 1 - %4
    mov ecx, %4
    rep movsb
    mov ebx, 0x10
    mov ecx, 3
    mov edx, 0x21010
    mov esi, 0x21000
    push dword %3
    push dword 0x38
    push dword LIM + 1 - %4
    mov eax, %1
    mov dr7, eax
    mov eax, 0x10
    iretd
%%bytes:
    %5
%%back:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
%endmacro
st_go:
    SGATE 1, st_db, 0x8E00
    SGATE 13, st_gp, 0x8E00
    mov dword [CODE_BASE + gdt + 0x38], (0x0000 << 16) | LIM
    mov dword [CODE_BASE + gdt + 0x3C], 0x00409B02
    xor eax, eax
    mov dr6, eax
%assign FL 0x102
%assign D7 0
%rep 2
    CL D7, 0x21010, FL, 1, db 0x90
    CL D7, 0x21010, FL, 2, db 0x89, 0x02        ; mov [edx], eax
    CL D7, 0x21010, FL, 2, db 0x8B, 0x02        ; mov eax, [edx]
    CL D7, 0x21010, FL, 2, db 0x01, 0x02        ; add [edx], eax
    CL D7, 0x21000, FL, 1, db 0xAC              ; lodsb
    CL D7, 0x37FEC, FL, 1, db 0x50              ; push eax
    CL D7, 0x21010, FL, 3, db 0x0F, 0xAF, 0x02  ; imul eax, [edx]
    CL D7, 0x21010, FL, 3, db 0x89, 0x02, 0x90
%assign FL 2
%assign D7 0x000F0001
%endrep

    mov al, 1
    out STATUS_PORT, al
    hlt
