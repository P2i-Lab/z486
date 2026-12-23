; p2i_xwrap: x87 operands at the end of a 64 KB segment: the fault, and nothing changed (xwrap). The words demanded are ours; those of a real Intel
; processor (i5, /dev/kvm) differ in cases 87 88 89 9c 9d a2 a3 (hexadecimal): FRSTOR, FLDENV and BOUND: a later processor has read a part before its
; fault.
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
%macro XC 2+
    BEGIN
    fninit
    mov ax, 0x28
    mov es, ax
    fld1
    fldpi
    mov ebx, %1
    TRY %2
    fnstenv [0x23000]
    movzx eax, word [0x23000]
    out DATA_PORT, eax
    mov eax, [0x23004]
    and eax, 0xFFFF
    out DATA_PORT, eax
    movzx eax, word [0x23008]
    out DATA_PORT, eax
    fninit
%endmacro
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00409302
    XC 0x1230000 + 0xFFFF, fst dword [es:bx]
    XC 0x1230000 + 0xFFFE, fst dword [es:bx]
    XC 0x1230000 + 0xFFFD, fst dword [es:bx]
    XC 0x1230000 + 0xFFFC, fst dword [es:bx]
    XC 0x1230000 + 0xFFFF, fstp dword [es:bx]
    XC 0x1230000 + 0xFFFE, fstp dword [es:bx]
    XC 0x1230000 + 0xFFFD, fstp dword [es:bx]
    XC 0x1230000 + 0xFFFC, fstp dword [es:bx]
    XC 0x1230000 + 0xFFFF, fst qword [es:bx]
    XC 0x1230000 + 0xFFFE, fst qword [es:bx]
    XC 0x1230000 + 0xFFFD, fst qword [es:bx]
    XC 0x1230000 + 0xFFFC, fst qword [es:bx]
    XC 0x1230000 + 0xFFF9, fst qword [es:bx]
    XC 0x1230000 + 0xFFF8, fst qword [es:bx]
    XC 0x1230000 + 0xFFFF, fstp qword [es:bx]
    XC 0x1230000 + 0xFFFE, fstp qword [es:bx]
    XC 0x1230000 + 0xFFFD, fstp qword [es:bx]
    XC 0x1230000 + 0xFFFC, fstp qword [es:bx]
    XC 0x1230000 + 0xFFF9, fstp qword [es:bx]
    XC 0x1230000 + 0xFFF8, fstp qword [es:bx]
    XC 0x1230000 + 0xFFFF, fstp tword [es:bx]
    XC 0x1230000 + 0xFFFE, fstp tword [es:bx]
    XC 0x1230000 + 0xFFFD, fstp tword [es:bx]
    XC 0x1230000 + 0xFFFB, fstp tword [es:bx]
    XC 0x1230000 + 0xFFF7, fstp tword [es:bx]
    XC 0x1230000 + 0xFFF6, fstp tword [es:bx]
    XC 0x1230000 + 0xFFFF, fist word [es:bx]
    XC 0x1230000 + 0xFFFE, fist word [es:bx]
    XC 0x1230000 + 0xFFFF, fistp word [es:bx]
    XC 0x1230000 + 0xFFFE, fistp word [es:bx]
    XC 0x1230000 + 0xFFFF, fist dword [es:bx]
    XC 0x1230000 + 0xFFFE, fist dword [es:bx]
    XC 0x1230000 + 0xFFFD, fist dword [es:bx]
    XC 0x1230000 + 0xFFFC, fist dword [es:bx]
    XC 0x1230000 + 0xFFFF, fistp dword [es:bx]
    XC 0x1230000 + 0xFFFE, fistp dword [es:bx]
    XC 0x1230000 + 0xFFFD, fistp dword [es:bx]
    XC 0x1230000 + 0xFFFC, fistp dword [es:bx]
    XC 0x1230000 + 0xFFFF, fistp qword [es:bx]
    XC 0x1230000 + 0xFFFE, fistp qword [es:bx]
    XC 0x1230000 + 0xFFFD, fistp qword [es:bx]
    XC 0x1230000 + 0xFFFC, fistp qword [es:bx]
    XC 0x1230000 + 0xFFF9, fistp qword [es:bx]
    XC 0x1230000 + 0xFFF8, fistp qword [es:bx]
    XC 0x1230000 + 0xFFFF, fbstp tword [es:bx]
    XC 0x1230000 + 0xFFFE, fbstp tword [es:bx]
    XC 0x1230000 + 0xFFFD, fbstp tword [es:bx]
    XC 0x1230000 + 0xFFFB, fbstp tword [es:bx]
    XC 0x1230000 + 0xFFF7, fbstp tword [es:bx]
    XC 0x1230000 + 0xFFF6, fbstp tword [es:bx]
    XC 0x1230000 + 0xFFFF, fnstcw word [es:bx]
    XC 0x1230000 + 0xFFFE, fnstcw word [es:bx]
    XC 0x1230000 + 0xFFFF, fnstsw word [es:bx]
    XC 0x1230000 + 0xFFFE, fnstsw word [es:bx]
    XC 0x1230000 + 0xFFFF, fld dword [es:bx]
    XC 0x1230000 + 0xFFFE, fld dword [es:bx]
    XC 0x1230000 + 0xFFFD, fld dword [es:bx]
    XC 0x1230000 + 0xFFFC, fld dword [es:bx]
    XC 0x1230000 + 0xFFFF, fld qword [es:bx]
    XC 0x1230000 + 0xFFFE, fld qword [es:bx]
    XC 0x1230000 + 0xFFFD, fld qword [es:bx]
    XC 0x1230000 + 0xFFFC, fld qword [es:bx]
    XC 0x1230000 + 0xFFF9, fld qword [es:bx]
    XC 0x1230000 + 0xFFF8, fld qword [es:bx]
    XC 0x1230000 + 0xFFFF, fld tword [es:bx]
    XC 0x1230000 + 0xFFFE, fld tword [es:bx]
    XC 0x1230000 + 0xFFFD, fld tword [es:bx]
    XC 0x1230000 + 0xFFFB, fld tword [es:bx]
    XC 0x1230000 + 0xFFF7, fld tword [es:bx]
    XC 0x1230000 + 0xFFF6, fld tword [es:bx]
    XC 0x1230000 + 0xFFFF, fild word [es:bx]
    XC 0x1230000 + 0xFFFE, fild word [es:bx]
    XC 0x1230000 + 0xFFFF, fild dword [es:bx]
    XC 0x1230000 + 0xFFFE, fild dword [es:bx]
    XC 0x1230000 + 0xFFFD, fild dword [es:bx]
    XC 0x1230000 + 0xFFFC, fild dword [es:bx]
    XC 0x1230000 + 0xFFFF, fild qword [es:bx]
    XC 0x1230000 + 0xFFFE, fild qword [es:bx]
    XC 0x1230000 + 0xFFFD, fild qword [es:bx]
    XC 0x1230000 + 0xFFFC, fild qword [es:bx]
    XC 0x1230000 + 0xFFF9, fild qword [es:bx]
    XC 0x1230000 + 0xFFF8, fild qword [es:bx]
    XC 0x1230000 + 0xFFFF, fbld tword [es:bx]
    XC 0x1230000 + 0xFFFE, fbld tword [es:bx]
    XC 0x1230000 + 0xFFFD, fbld tword [es:bx]
    XC 0x1230000 + 0xFFFB, fbld tword [es:bx]
    XC 0x1230000 + 0xFFF7, fbld tword [es:bx]
    XC 0x1230000 + 0xFFF6, fbld tword [es:bx]
    XC 0x1230000 + 0xFFFF, fldcw word [es:bx]
    XC 0x1230000 + 0xFFFE, fldcw word [es:bx]
    XC 0x1230000 + 0xFFFF, fadd dword [es:bx]
    XC 0x1230000 + 0xFFFE, fadd dword [es:bx]
    XC 0x1230000 + 0xFFFD, fadd dword [es:bx]
    XC 0x1230000 + 0xFFFC, fadd dword [es:bx]
    XC 0x1230000 + 0xFFFF, fadd qword [es:bx]
    XC 0x1230000 + 0xFFFE, fadd qword [es:bx]
    XC 0x1230000 + 0xFFFD, fadd qword [es:bx]
    XC 0x1230000 + 0xFFFC, fadd qword [es:bx]
    XC 0x1230000 + 0xFFF9, fadd qword [es:bx]
    XC 0x1230000 + 0xFFF8, fadd qword [es:bx]
    XC 0x1230000 + 0xFFFF, fiadd word [es:bx]
    XC 0x1230000 + 0xFFFE, fiadd word [es:bx]
    XC 0x1230000 + 0xFFFF, fiadd dword [es:bx]
    XC 0x1230000 + 0xFFFE, fiadd dword [es:bx]
    XC 0x1230000 + 0xFFFD, fiadd dword [es:bx]
    XC 0x1230000 + 0xFFFC, fiadd dword [es:bx]
    XC 0x1230000 + 0xFFFF, fcomp dword [es:bx]
    XC 0x1230000 + 0xFFFE, fcomp dword [es:bx]
    XC 0x1230000 + 0xFFFD, fcomp dword [es:bx]
    XC 0x1230000 + 0xFFFC, fcomp dword [es:bx]
    XC 0x1230000 + 0xFFFF, ficomp word [es:bx]
    XC 0x1230000 + 0xFFFE, ficomp word [es:bx]
    XC 0x1230000 + 0xFFFF, mov [es:bx], eax
    XC 0x1230000 + 0xFFFE, mov [es:bx], eax
    XC 0x1230000 + 0xFFFD, mov [es:bx], eax
    XC 0x1230000 + 0xFFFF, mov [es:bx], ax
    XC 0x1230000 + 0xFFFF, add [es:bx], ax
    XC 0x1230000 + 0xFFFF, mov ecx, [es:bx]
    XC 0x1230000 + 0xFFFE, mov ecx, [es:bx]
    XC 0x1230000 + 0xFFFD, mov ecx, [es:bx]
    XC 0x1230000 + 0xFFFF, les edi, [es:bx]
    XC 0x1230000 + 0xFFFE, les edi, [es:bx]
    XC 0x1230000 + 0xFFFD, les edi, [es:bx]
    XC 0x1230000 + 0xFFFC, les edi, [es:bx]
    XC 0x1230000 + 0xFFFB, les edi, [es:bx]
    XC 0x1230000 + 0xFFFF, sgdt [es:bx]
    XC 0x1230000 + 0xFFFE, sgdt [es:bx]
    XC 0x1230000 + 0xFFFD, sgdt [es:bx]
    XC 0x1230000 + 0xFFFC, sgdt [es:bx]
    XC 0x1230000 + 0xFFFB, sgdt [es:bx]
    XC 0x1230000 + 0xFFFF, bound eax, [es:bx]
    XC 0x1230000 + 0xFFFE, bound eax, [es:bx]
    XC 0x1230000 + 0xFFFD, bound eax, [es:bx]
    XC 0x1230000 + 0xFFFC, bound eax, [es:bx]
    XC 0x1230000 + 0xFFFB, bound eax, [es:bx]
    XC 0x1230000 + 0xFFFA, bound eax, [es:bx]
    XC 0x1230000 + 0xFFF9, bound eax, [es:bx]
    XC 0x1230000 + 0xFFFF, push dword [es:bx]
    XC 0x1230000 + 0xFFFE, push dword [es:bx]
    XC 0x1230000 + 0xFFFD, push dword [es:bx]
    XC 0x1230000 + 0xFFFF, pop dword [es:bx]
    XC 0x1230000 + 0xFFFE, pop dword [es:bx]
    XC 0x1230000 + 0xFFFD, pop dword [es:bx]
    XC 0x1230000 + 0xFFFF, xchg [es:bx], ecx
    XC 0x1230000 + 0xFFFE, xchg [es:bx], ecx
    XC 0x1230000 + 0xFFFD, xchg [es:bx], ecx
    XC 0x1230000 + 0xFFFF, movzx edx, word [es:bx]
    XC 0x1230000 + 0xFFFF, sidt [es:bx]
    XC 0x1230000 + 0xFFFE, sidt [es:bx]
    XC 0x1230000 + 0xFFFD, sidt [es:bx]
    XC 0x1230000 + 0xFFFC, sidt [es:bx]
    XC 0x1230000 + 0xFFFB, sidt [es:bx]
    XC 0x1230000 + 0xFFFF, fldenv [es:bx]
    XC 0x1230000 + 0xFFFE, fldenv [es:bx]
    XC 0x1230000 + 0xFFFD, fldenv [es:bx]
    XC 0x1230000 + 0xFFF2, fldenv [es:bx]
    XC 0x1230000 + 0xFFE5, fldenv [es:bx]
    XC 0x1230000 + 0xFFE4, fldenv [es:bx]
    XC 0x1230000 + 0xFFFF, frstor [es:bx]
    XC 0x1230000 + 0xFFFE, frstor [es:bx]
    XC 0x1230000 + 0xFFFD, frstor [es:bx]
    XC 0x1230000 + 0xFFCA, frstor [es:bx]
    XC 0x1230000 + 0xFF95, frstor [es:bx]
    XC 0x1230000 + 0xFF94, frstor [es:bx]
    XC 0x1230000 + 0xFFFF, fnstenv [es:bx]
    XC 0x1230000 + 0xFFFE, fnstenv [es:bx]
    XC 0x1230000 + 0xFFFD, fnstenv [es:bx]
    XC 0x1230000 + 0xFFF2, fnstenv [es:bx]
    XC 0x1230000 + 0xFFE5, fnstenv [es:bx]
    XC 0x1230000 + 0xFFE4, fnstenv [es:bx]
    XC 0x1230000 + 0xFFFF, fnsave [es:bx]
    XC 0x1230000 + 0xFFFE, fnsave [es:bx]
    XC 0x1230000 + 0xFFFD, fnsave [es:bx]
    XC 0x1230000 + 0xFFCA, fnsave [es:bx]
    XC 0x1230000 + 0xFF95, fnsave [es:bx]
    XC 0x1230000 + 0xFF94, fnsave [es:bx]

    mov al, 1
    out STATUS_PORT, al
    hlt
