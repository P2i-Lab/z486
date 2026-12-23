; p2i_rfstep: single steps inside and behind repeated strings: EIP, EFLAGS, ECX, ESI, EDI, DR6 (repstep, rfkeep). The words demanded are ours; those
; of a real Intel processor (i5, /dev/kvm) differ in cases a b d 18 (hexadecimal): the flags of a comparison string cut half way are the last whole
; iteration's, as on a 386.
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
; single-step traps (TF) inside and behind REP string instructions: EIP, EFLAGS image (RF?), ECX, ESI, EDI, DR6 of each trap
SA_END equ 0x20410
    jmp sa_go
sa_db:
    push eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 12]
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, esi
    out DATA_PORT, eax
    mov eax, edi
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    mov eax, [esp + 4]
    cmp eax, [ss:SA_END]
    jb .k
    and dword [esp + 12], 0xFFFFFEFF
.k: pop eax
    iretd
sa_go:
    mov word [CODE_BASE + idt + 8], sa_db
    mov word [CODE_BASE + idt + 10], 0x08
    mov word [CODE_BASE + idt + 12], 0x8E00
    mov word [CODE_BASE + idt + 14], 0
    mov edi, 0x21000                    ; 21000h-22FFFh: zeros
    mov ecx, 0x800
    xor eax, eax
    rep stosd
    mov eax, dr6
    xor eax, eax
    mov dr6, eax
%macro TFC 4+                           ; ECX, EAX, flags beside TF, the instruction
    BEGIN
    mov dword [ss:SA_END], %%end
    mov esi, 0x21000
    mov edi, 0x22000
    mov ecx, %1
    mov eax, %2
    push dword 0x102 | (%3)
    popfd
    %4
%%end:
    nop
    nop
%endmacro
    TFC 3, 0, 0, rep movsb
    TFC 3, 0, 0, rep movsw
    TFC 3, 0, 0, rep movsd
    TFC 3, 0x5A5A5A5A, 0, rep stosb
    TFC 3, 0x5A5A5A5A, 0, rep stosw
    TFC 3, 0, 0, rep stosd
    TFC 3, 0, 0, rep lodsb
    TFC 3, 0, 0, rep lodsw
    TFC 3, 0, 0, rep lodsd
    TFC 3, 0, 0, repe cmpsb
    TFC 3, 0, 0, repe cmpsd
    TFC 3, 1, 0, repne scasb
    TFC 3, 0, 0, repe scasw
    TFC 3, 1, 0, repne scasd
    TFC 0, 0, 0, rep movsb
    TFC 1, 0, 0, rep movsb
    TFC 0, 0, 0, repe cmpsb
    TFC 1, 0, 0, repe scasb
    TFC 3, 1, 0x40, repe scasb          ; ends at the first element
    TFC 0x10002, 0, 0, a16 rep movsb
    TFC 0x10002, 0, 0, a16 rep stosd
    TFC 0x10002, 0, 0, a16 rep lodsb
    TFC 0x10002, 0, 0, a16 repe cmpsb
    TFC 0x10002, 0, 0, a16 repe scasb
    TFC 2, 0, 0, movsb
    TFC 2, 0, 0, pushfd
    add esp, 4
    mov esp, 0x38000
    ; two REP instructions in a row
    TFC 2, 0, 0, rep movsb
    BEGIN
    mov dword [ss:SA_END], sa_e1
    mov esi, 0x21000
    mov edi, 0x22000
    mov ecx, 2
    push dword 0x102
    popfd
    rep movsb
    mov ecx, 2
    rep stosb
sa_e1:
    nop
    nop

    mov al, 1
    out STATUS_PORT, al
    hlt
