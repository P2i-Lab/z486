; p2i_hlttf: HLT under TF: the single step is taken behind it (hlttf). The words demanded are ours (the i5 was not asked).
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
; HLT under TF: the single step is taken behind it, with IF = 0 as well (it does not wait for an interrupt). From h_ev1: which event comes first: single step, interrupt, breakpoints, a page fault of the next instruction's fetch; a fault behind MOV SS; single steps
; of repeated strings. Every handler shows its number, error code, EIP, EFLAGS (RF, IF, TF), DR6, then goes back.
EVN     equ 0x00020410          ; events left before the case ends
TFN     equ 0x00020414          ; #DB left before TF is taken away
WV      equ 0x00020700
WBUF    equ 0x00040000
PAGE    equ 0x00061000          ; the absent page
PTE     equ PTAB + 0x61 * 4
%macro SETG 4
    mov eax, %3
    mov [%1], ax
    mov word [%1 + 2], %2
    mov word [%1 + 4], (%4) << 8
    shr eax, 16
    mov [%1 + 6], ax
%endmacro
    jmp near go
hdb:push dword 0
    push dword 1
    jmp near evt
hbp:push dword 0
    push dword 3
    jmp near evt
hde:push dword 0
    push dword 0x20
    jmp near evt
hud:push dword 0
    push dword 6
    jmp near evt
hir:push dword 0
    push dword 0x2F
    jmp near evt
hgp:push dword 13
    jmp near evt
hpf:push dword 14
evt:push eax
    push edx
    mov eax, [esp + 8]
    or eax, 0xFA000000
    out DATA_PORT, eax
    mov eax, [esp + 12]
    out DATA_PORT, eax
    mov eax, [esp + 16]
    out DATA_PORT, eax
    mov eax, [esp + 24]
    and eax, 0x10300
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    cmp byte [esp + 8], 14
    jne .n
    mov eax, cr2
    and eax, ~15
    out DATA_PORT, eax
    or dword [PTE], 1
    invlpg [PAGE]
.n: dec dword [EVN]
    jns .k
    mov eax, [RESUME]
    mov [esp + 16], eax
    and dword [esp + 24], ~0x10300
    xor eax, eax
    mov dr7, eax
.k: cmp byte [esp + 8], 1
    jne .r
    dec dword [TFN]
    jns .r
    and dword [esp + 24], ~0x100
    xor eax, eax
    mov dr7, eax
.r: pop edx
    pop eax
    add esp, 8
    iretd
%macro CB 3                     ; a case: its end, events at most, #DB with TF at most
    BEGIN
    mov dword [EVN], %2
    mov dword [TFN], %3
    mov dword [RESUME], %%x
    mov dword [WV], 0x10
    mov dword [WV + 4], 0x10
    mov dword [WV + 8], 0x01020304
    xor eax, eax
    mov dr6, eax
    xor ebx, ebx
    jmp %%g
%%x:cli
    cld
    xor eax, eax
    mov dr7, eax
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x38000
    OUTR ebx
    or dword [PTE], 1
    invlpg [PAGE]
    jmp near %1
%%g:
%endmacro
%macro CE 0
    jmp dword [RESUME]
%endmacro
%macro SNIP 3                   ; code from %1 to %3 goes to the end of the page before PAGE, %2 is the first byte on the absent page; go there
    or dword [PTE], 1
    invlpg [PAGE]
    cld
    mov esi, CODE_BASE + %1
    mov edi, PAGE - (%2 - %1)
    mov ecx, %3 - %1
    rep movsb
    and dword [PTE], ~1
    invlpg [PAGE]
    mov eax, PAGE - (%2 - %1) - CODE_BASE
%endmacro
%macro IRQW 0                   ; an interrupt waits (IF = 0)
    push eax
    mov dx, 0xE8
    mov al, 1
    out dx, al
    mov ecx, 200
%%w:loop %%w
    pop eax
%endmacro
%macro FLP 1                    ; EFLAGS with these bits on the stack
    pushfd
    or dword [esp], %1
%endmacro
%macro DR 2
    mov ecx, %1
    mov dr0, ecx
    mov ecx, %2
    mov dr7, ecx
%endmacro
go:
    SETG CODE_BASE + idt + 0 * 8, 0x08, hde, 0x8E
    SETG CODE_BASE + idt + 1 * 8, 0x08, hdb, 0x8E
    SETG CODE_BASE + idt + 3 * 8, 0x08, hbp, 0x8E
    SETG CODE_BASE + idt + 6 * 8, 0x08, hud, 0x8E
    SETG CODE_BASE + idt + 13 * 8, 0x08, hgp, 0x8E
    SETG CODE_BASE + idt + 14 * 8, 0x08, hpf, 0x8E
    SETG CODE_BASE + idt + 0x2F * 8, 0x08, hir, 0x8E
    mov ax, 0x10
    mov es, ax
    mov ds, ax
    mov dx, 0xF4
    mov al, 0x2F
    out dx, al
    mov dx, 0xF0
    xor eax, eax
    out dx, ax
    mov dx, 0xEC
    mov eax, 20
    out dx, ax
%macro TAIL 0
    nop
    inc ebx
    cli
    jmp dword [RESUME]
%endmacro
    ; 1 HLT, IF = 0
    CB z1, 6, 2
    FLP 0x100
    popfd
    hlt
    inc ebx
    CE
z1:
    ; 2 HLT behind NOPs, IF = 0
    CB z2, 6, 3
    FLP 0x100
    popfd
    nop
    hlt
    inc ebx
    CE
z2:
    ; 3 HLT with IF = 1, no interrupt waits
    CB z3, 6, 2
    FLP 0x300
    popfd
    hlt
    inc ebx
    CE
z3:
    ; 4 HLT without TF, an interrupt waits
    CB z4, 6, 0
    IRQW
    sti
    hlt
    inc ebx
    CE
z4:

    mov al, 1
    out STATUS_PORT, al
    hlt
