; p2i_x87env: raw environment images behind several kinds of instructions: the reserved halves are ones (x87img). The words demanded are ours; those
; of a real Intel processor (i5, /dev/kvm) differ in cases 2 3 4 5 6 7 a b c d e f 10 (hexadecimal): the i5 records its pointers for an unmasked
; exception only, FCS and FDS never.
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
; raw environment images after several kinds of instructions
%macro DUMPN 2                  ; address, dwords
%assign i 0
%rep %2
    mov eax, [%1 + i * 4]
    out DATA_PORT, eax
%assign i i + 1
%endrep
%endmacro
%macro ENVD 0
    fnstenv [0x23000]
    DUMPN 0x23000, 7
%endmacro
    mov dword [0x20000], 0x3FC00000     ; 1.5
    mov dword [0x20004], 0x40200000     ; 2.5
    mov dword [0x20010], 0x55555555
    mov dword [0x20014], 0x3FF55555
    BEGIN                               ; 1: FNINIT
    fninit
    ENVD
    BEGIN                               ; 2: FLD1
    fninit
    fld1
    ENVD
    BEGIN                               ; 3: FLD m32
    fninit
    fld dword [0x20000]
    ENVD
    BEGIN                               ; 4: FADD ST,ST(1) behind FLD m32
    fninit
    fld dword [0x20000]
    fld dword [0x20004]
    fadd st0, st1
    ENVD
    BEGIN                               ; 5: FST m32
    fninit
    fld dword [0x20000]
    fst dword [0x20020]
    ENVD
    BEGIN                               ; 6: 1/0 masked, FDIV m32
    fninit
    fld1
    mov dword [0x20024], 0
    fdiv dword [0x20024]
    ENVD
    BEGIN                               ; 7: FNSAVE of three values
    fninit
    fld1
    fldz
    fld qword [0x20010]
    fnsave [0x23000]
    DUMPN 0x23000, 27
    BEGIN                               ; 8: behind FNSAVE
    ENVD
    BEGIN                               ; 9: FRSTOR of it, stored again
    frstor [0x23000]
    ENVD
    BEGIN                               ; 10: FLDENV with every field set, stored again
    mov dword [0x23040], 0x1234037F
    mov dword [0x23044], 0x56784700
    mov dword [0x23048], 0x9ABC5555
    mov dword [0x2304C], 0x11223344
    mov dword [0x23050], 0x0F5A0010
    mov dword [0x23054], 0x55667788
    mov dword [0x23058], 0xDEAD0010
    fldenv [0x23040]
    ENVD
    BEGIN                               ; 11: 16-bit image of the same
    fldenv [0x23040]
    mov dword [0x23010], 0
    o16 fnstenv [0x23000]
    DUMPN 0x23000, 5
    BEGIN                               ; 12: the exceptions unmasked: 1/0 pending
    fninit
    mov word [0x20030], 0x037B
    fldcw [0x20030]
    fld1
    fdiv dword [0x20024]
    ENVD
    fnclex
    ENVD
    BEGIN                               ; 13: FNOP, FNENI, FNDISI, FSETPM behind FLD m32
    fninit
    fld dword [0x20000]
    fnop
    ENVD
    BEGIN
    fninit
    fld dword [0x20000]
    db 0xDB, 0xE0
    ENVD
    BEGIN
    fninit
    fld dword [0x20000]
    db 0xDB, 0xE1
    ENVD
    BEGIN
    fninit
    fld dword [0x20000]
    db 0xDB, 0xE4
    ENVD
    fninit

    mov al, 1
    out STATUS_PORT, al
    hlt
