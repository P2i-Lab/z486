; p2i_rfstr: RF in the flags pushed by interrupts and traps inside a string instruction (rfkeep). The words demanded are ours; those of a real Intel
; processor (i5, /dev/kvm) differ in cases c 12 13 14 15 19 (hexadecimal): a later processor cuts its fast strings elsewhere, and DR7's fixed bits
; differ.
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
; RF in the flags pushed by interrupts and traps inside a string instruction; the debug registers as they read back
INSN    equ 0x00020408
FLG     equ 0x0002040C          ; bit 0: set RF in the image, bit 2: keep TF, bit 3: print ECX only as zero or not
CNTR    equ 0x00020410
SVEC    equ 0x00020414
WV      equ 0x00020700
WBUF    equ 0x00021000
%macro SETG 4
    mov eax, %3
    mov [%1], ax
    mov word [%1 + 2], %2
    mov word [%1 + 4], (%4) << 8
    shr eax, 16
    mov [%1 + 6], ax
%endmacro
    jmp near ya_go
hdb:
    mov dword [SVEC], 0xFA000001
    jmp short hc
hir:
    mov dword [SVEC], 0xFA00002F
    jmp short hc
hnm:
    mov dword [SVEC], 0xFA000002
hc: push eax
    mov eax, [SVEC]
    out DATA_PORT, eax
    cmp al, 1
    jne .n
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
.n: mov eax, [esp + 4]
    sub eax, [INSN]
    out DATA_PORT, eax
    mov eax, [esp + 12]
    and eax, 0x10100
    out DATA_PORT, eax
    mov eax, ecx
    test byte [FLG], 8
    jz .e
    cmp eax, 1
    sbb eax, eax
    inc eax
.e: out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    inc dword [CNTR]
    cmp dword [CNTR], 6
    jb .on
    mov dr7, eax
    and dword [esp + 12], ~0x100
.on:
    test byte [FLG], 4
    jnz .tf
    and dword [esp + 12], ~0x100
.tf:
    test byte [FLG], 1
    jz .x
    or dword [esp + 12], 0x10000
.x: pop eax
    iretd
%macro IRQC 2+                  ; the bench's delay, the instruction: an interrupt inside it
    BEGIN
    mov dword [FLG], 8
    mov dword [CNTR], 0
    mov dword [INSN], %%ins
    mov dx, 0xEC
    mov eax, %1
    out dx, ax
    mov ecx, 2000
    mov edi, WBUF
    mov esi, WBUF + 0x2000
    xor ebx, ebx
    mov dx, 0xE8
    mov al, 1
    out dx, al
    mov eax, 0
    cmp eax, eax
    sti
%%ins:
    %2
    nop
    nop
    nop
    cli
    OUTR ecx
%endmacro
%macro TFC 1+                   ; single steps through an instruction
    BEGIN
    mov dword [FLG], 4
    mov dword [CNTR], 0
    mov dword [INSN], %%ins
    mov ecx, 3
    mov edi, WBUF
    mov esi, WBUF + 0x2000
    mov eax, 0
    pushfd
    pushfd
    or dword [esp], 0x100
    popfd
%%ins:
    %1
    popfd
    nop
    OUTR ecx
%endmacro
%macro RDR 3                    ; write a debug register, read it: written register, value, read register
    BEGIN
    mov eax, %2
    mov %1, eax
    mov ebx, %3
    OUTR ebx
%endmacro
ya_go:
    SETG CODE_BASE + idt + 1 * 8, 0x08, hdb, 0x8E
    SETG CODE_BASE + idt + 2 * 8, 0x08, hnm, 0x8E
    SETG CODE_BASE + idt + 0x2F * 8, 0x08, hir, 0x8E
    mov ax, 0x10
    mov es, ax
    mov dx, 0xF4
    mov al, 0x2F
    out dx, al
    mov dx, 0xF0
    xor eax, eax
    out dx, ax
    mov edi, WBUF
    mov ecx, 0x4000
    rep stosb
    IRQC 100, rep stosb                 ; 1
    IRQC 100, rep movsb                 ; 2
    IRQC 100, rep movsd                 ; 3
    IRQC 100, rep lodsb                 ; 4
    IRQC 100, repe scasb                ; 5
    IRQC 100, repe cmpsb                ; 6
    TFC rep stosb                       ; 7
    TFC rep movsb                       ; 8
    TFC repe cmpsb                      ; 9
    TFC repe scasb                      ; 10
    TFC rep lodsb                       ; 11
    ; 12 POPFD with RF set in front of an instruction with a breakpoint
    BEGIN
    mov eax, CODE_BASE + i12
    mov dr0, eax
    mov eax, 0x00000401
    mov dr7, eax
    mov dword [FLG], 1
    mov dword [CNTR], 0
    mov dword [INSN], i12
    xor ebx, ebx
    pushfd
    or dword [esp], 0x10000
    popfd
i12: inc ebx
    xor eax, eax
    mov dr7, eax
    OUTR ebx
    ; 13 IRETD with RF set, the same
    BEGIN
    mov eax, CODE_BASE + i13
    mov dr0, eax
    mov eax, 0x00000401
    mov dr7, eax
    mov dword [CNTR], 0
    mov dword [INSN], i13
    xor ebx, ebx
    pushfd
    or dword [esp], 0x10000
    push cs
    push dword i13
    iretd
i13: inc ebx
    xor eax, eax
    mov dr7, eax
    OUTR ebx
    ; the registers
    RDR dr6, 0, dr6                     ; 14
    RDR dr6, 0xFFFFFFFF, dr6            ; 15
    RDR dr6, 0x13579BDF, dr6            ; 16
    RDR dr6, 0x00001000, dr6            ; 17
    RDR dr7, 0, dr7                     ; 18
    RDR dr7, 0x0000D800, dr7            ; 19
    RDR dr7, 0xFFFF0000, dr7            ; 20
    RDR dr7, 0x00000300, dr7            ; 21
    RDR dr0, 0x89ABCDEF, dr0            ; 22
    RDR dr3, 0xFEDCBA98, dr3            ; 23
%macro RDB 2                            ; DR4 / DR5 by their codes
    BEGIN
    mov eax, 0x00001005
    mov %1, eax
    TRY {db 0x0F, 0x21, %2}
    OUTR ebx
%endmacro
    RDB dr6, 0xE3                       ; 24 MOV EBX, DR4
    mov eax, 0
    mov dr7, eax
    RDB dr7, 0xEB                       ; 25 MOV EBX, DR5
    xor eax, eax
    mov dr7, eax
    mov dr6, eax

    mov al, 1
    out STATUS_PORT, al
    hlt
