; p2i_xwrap3: an unmasked x87 exception waits and the next x87 operand lies in the upper half of 64 KB: #MF, whose pushes are no part of the operand
; (xwrap). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; an unmasked x87 exception waits; the next waiting x87 instruction, its operand in the upper half of 64 KB (16-bit address), raises #MF:
; the pushes of its delivery are no part of the operand. Then the same instruction without the exception.
WM equ 0x0002C000
    mov eax, cr0
    and eax, ~0xC
    or eax, 0x22
    mov cr0, eax
%macro ZD 0                     ; a division by zero, unmasked: it waits
    fninit
    push dword 0x037B
    fldcw [esp]
    pop eax
    fld1
    fldz
    fdivp st1, st0
%endmacro
%macro SW 0
    fnstsw ax
    and eax, 0xBFFF & ~0x4700
    out DATA_PORT, eax
    fnclex
%endmacro
    mov dword [0x20000 + 0x8000], 0x3F800000
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fld dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fld dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fld dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fld dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fld dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fld dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fst dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fst dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fst dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fst dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fst dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fst dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fstp dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fstp dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fstp dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fstp dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fstp dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fstp dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fld qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fld qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fld qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fld qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fld qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fld qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fst qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fst qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fst qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fst qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fst qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fst qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fstp qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fstp qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fstp qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fstp qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fstp qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fstp qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fld tword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fld tword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fld tword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fld tword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFF00
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFF00
    TRY {a16 fld tword [bx]}
    SW
    mov ebx, 0xFF00
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFF00
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFF00
    TRY {a16 fld tword [bx]}
    SW
    mov ebx, 0xFF00
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fstp tword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fstp tword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fstp tword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fstp tword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFF00
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFF00
    TRY {a16 fstp tword [bx]}
    SW
    mov ebx, 0xFF00
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFF00
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFF00
    TRY {a16 fstp tword [bx]}
    SW
    mov ebx, 0xFF00
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fild word [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fild word [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fild word [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fild word [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fild word [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fild word [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fistp word [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fistp word [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fistp word [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fistp word [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fistp word [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fistp word [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fild dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fild dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fild dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fild dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fild dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fild dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fistp dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fistp dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fistp dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fistp dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fistp dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fistp dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fild qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fild qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fild qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fild qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fild qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fild qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fistp qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fistp qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fistp qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fistp qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fistp qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fistp qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fadd dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fadd dword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fadd dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fadd dword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fadd dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fadd dword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fmul qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fmul qword [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fmul qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fmul qword [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fmul qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fmul qword [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fldcw [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fldcw [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fldcw [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fldcw [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fldcw [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fldcw [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fldenv [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fldenv [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fldenv [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fldenv [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFF00
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFF00
    TRY {a16 fldenv [bx]}
    SW
    mov ebx, 0xFF00
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFF00
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFF00
    TRY {a16 fldenv [bx]}
    SW
    mov ebx, 0xFF00
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 frstor [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 frstor [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 frstor [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 frstor [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFF00
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFF00
    TRY {a16 frstor [bx]}
    SW
    mov ebx, 0xFF00
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFF00
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFF00
    TRY {a16 frstor [bx]}
    SW
    mov ebx, 0xFF00
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fbstp [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fbstp [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fbstp [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fbstp [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fbstp [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fbstp [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fstcw [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fstcw [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fstcw [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fstcw [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fstcw [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fstcw [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0x8000
    TRY {a16 fstsw [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0x8000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0x8000
    TRY {a16 fstsw [bx]}
    SW
    mov ebx, 0x8000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xC000
    TRY {a16 fstsw [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xC000
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xC000
    TRY {a16 fstsw [bx]}
    SW
    mov ebx, 0xC000
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    ZD
    mov ebx, 0xFFF0
    TRY {a16 fstsw [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    BEGIN
    mov ebx, 0xFFF0
    mov eax, ebx
    mov dword [eax], 0x1F80037F
    mov dword [eax + 4], 0x3FF00000
    mov dword [eax + 8], 0x3FFF
    mov dword [eax + 12], 0x3FFF
    fninit
    fld1
    mov ebx, 0xFFF0
    TRY {a16 fstsw [bx]}
    SW
    mov ebx, 0xFFF0
    OUTR [ebx]
    OUTR [ebx + 4]
    fninit

    mov al, 1
    out STATUS_PORT, al
    hlt
