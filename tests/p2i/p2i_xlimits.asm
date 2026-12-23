; p2i_xlimits: x87 operands around a segment's limit, in every kind of segment (xwrap). The words demanded are ours; those of a real Intel processor
; (i5, /dev/kvm) differ in cases db dc e0 (hexadecimal): m80 stores, of which the i5 writes the first 8 bytes before its fault.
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
    ; ==== limit FFFh
    mov dword [CODE_BASE + gdt + 0x28], 0x00000FFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00409302
    XC 0xFFF, fst dword [es:ebx]
    XC 0xFFE, fst dword [es:ebx]
    XC 0xFFD, fst dword [es:ebx]
    XC 0xFFC, fst dword [es:ebx]
    XC 0xFFF, fstp dword [es:ebx]
    XC 0xFFE, fstp dword [es:ebx]
    XC 0xFFD, fstp dword [es:ebx]
    XC 0xFFC, fstp dword [es:ebx]
    XC 0xFFF, fst qword [es:ebx]
    XC 0xFFE, fst qword [es:ebx]
    XC 0xFFD, fst qword [es:ebx]
    XC 0xFFC, fst qword [es:ebx]
    XC 0xFF9, fst qword [es:ebx]
    XC 0xFF8, fst qword [es:ebx]
    XC 0xFFF, fstp qword [es:ebx]
    XC 0xFFE, fstp qword [es:ebx]
    XC 0xFFD, fstp qword [es:ebx]
    XC 0xFFC, fstp qword [es:ebx]
    XC 0xFF9, fstp qword [es:ebx]
    XC 0xFF8, fstp qword [es:ebx]
    XC 0xFFF, fstp tword [es:ebx]
    XC 0xFFE, fstp tword [es:ebx]
    XC 0xFFD, fstp tword [es:ebx]
    XC 0xFFB, fstp tword [es:ebx]
    XC 0xFF7, fstp tword [es:ebx]
    XC 0xFF6, fstp tword [es:ebx]
    XC 0xFFF, fist word [es:ebx]
    XC 0xFFE, fist word [es:ebx]
    XC 0xFFF, fistp word [es:ebx]
    XC 0xFFE, fistp word [es:ebx]
    XC 0xFFF, fist dword [es:ebx]
    XC 0xFFE, fist dword [es:ebx]
    XC 0xFFD, fist dword [es:ebx]
    XC 0xFFC, fist dword [es:ebx]
    XC 0xFFF, fistp dword [es:ebx]
    XC 0xFFE, fistp dword [es:ebx]
    XC 0xFFD, fistp dword [es:ebx]
    XC 0xFFC, fistp dword [es:ebx]
    XC 0xFFF, fistp qword [es:ebx]
    XC 0xFFE, fistp qword [es:ebx]
    XC 0xFFD, fistp qword [es:ebx]
    XC 0xFFC, fistp qword [es:ebx]
    XC 0xFF9, fistp qword [es:ebx]
    XC 0xFF8, fistp qword [es:ebx]
    XC 0xFFF, fbstp tword [es:ebx]
    XC 0xFFE, fbstp tword [es:ebx]
    XC 0xFFD, fbstp tword [es:ebx]
    XC 0xFFB, fbstp tword [es:ebx]
    XC 0xFF7, fbstp tword [es:ebx]
    XC 0xFF6, fbstp tword [es:ebx]
    XC 0xFFF, fnstcw word [es:ebx]
    XC 0xFFE, fnstcw word [es:ebx]
    XC 0xFFF, fnstsw word [es:ebx]
    XC 0xFFE, fnstsw word [es:ebx]
    XC 0xFFF, fnstenv [es:ebx]
    XC 0xFFE, fnstenv [es:ebx]
    XC 0xFFD, fnstenv [es:ebx]
    XC 0xFF2, fnstenv [es:ebx]
    XC 0xFE5, fnstenv [es:ebx]
    XC 0xFE4, fnstenv [es:ebx]
    XC 0xFFF, fnsave [es:ebx]
    XC 0xFFE, fnsave [es:ebx]
    XC 0xFFD, fnsave [es:ebx]
    XC 0xFCA, fnsave [es:ebx]
    XC 0xF95, fnsave [es:ebx]
    XC 0xF94, fnsave [es:ebx]
    XC 0xFFF, fld dword [es:ebx]
    XC 0xFFE, fld dword [es:ebx]
    XC 0xFFD, fld dword [es:ebx]
    XC 0xFFC, fld dword [es:ebx]
    XC 0xFFF, fld qword [es:ebx]
    XC 0xFFE, fld qword [es:ebx]
    XC 0xFFD, fld qword [es:ebx]
    XC 0xFFC, fld qword [es:ebx]
    XC 0xFF9, fld qword [es:ebx]
    XC 0xFF8, fld qword [es:ebx]
    XC 0xFFF, fld tword [es:ebx]
    XC 0xFFE, fld tword [es:ebx]
    XC 0xFFD, fld tword [es:ebx]
    XC 0xFFB, fld tword [es:ebx]
    XC 0xFF7, fld tword [es:ebx]
    XC 0xFF6, fld tword [es:ebx]
    XC 0xFFF, fild word [es:ebx]
    XC 0xFFE, fild word [es:ebx]
    XC 0xFFF, fild dword [es:ebx]
    XC 0xFFE, fild dword [es:ebx]
    XC 0xFFD, fild dword [es:ebx]
    XC 0xFFC, fild dword [es:ebx]
    XC 0xFFF, fild qword [es:ebx]
    XC 0xFFE, fild qword [es:ebx]
    XC 0xFFD, fild qword [es:ebx]
    XC 0xFFC, fild qword [es:ebx]
    XC 0xFF9, fild qword [es:ebx]
    XC 0xFF8, fild qword [es:ebx]
    XC 0xFFF, fbld tword [es:ebx]
    XC 0xFFE, fbld tword [es:ebx]
    XC 0xFFD, fbld tword [es:ebx]
    XC 0xFFB, fbld tword [es:ebx]
    XC 0xFF7, fbld tword [es:ebx]
    XC 0xFF6, fbld tword [es:ebx]
    XC 0xFFF, fldcw word [es:ebx]
    XC 0xFFE, fldcw word [es:ebx]
    XC 0xFFF, fldenv [es:ebx]
    XC 0xFFE, fldenv [es:ebx]
    XC 0xFFD, fldenv [es:ebx]
    XC 0xFF2, fldenv [es:ebx]
    XC 0xFE5, fldenv [es:ebx]
    XC 0xFE4, fldenv [es:ebx]
    XC 0xFFF, frstor [es:ebx]
    XC 0xFFE, frstor [es:ebx]
    XC 0xFFD, frstor [es:ebx]
    XC 0xFCA, frstor [es:ebx]
    XC 0xF95, frstor [es:ebx]
    XC 0xF94, frstor [es:ebx]
    XC 0xFFF, fadd dword [es:ebx]
    XC 0xFFE, fadd dword [es:ebx]
    XC 0xFFD, fadd dword [es:ebx]
    XC 0xFFC, fadd dword [es:ebx]
    XC 0xFFF, fadd qword [es:ebx]
    XC 0xFFE, fadd qword [es:ebx]
    XC 0xFFD, fadd qword [es:ebx]
    XC 0xFFC, fadd qword [es:ebx]
    XC 0xFF9, fadd qword [es:ebx]
    XC 0xFF8, fadd qword [es:ebx]
    XC 0xFFF, fiadd word [es:ebx]
    XC 0xFFE, fiadd word [es:ebx]
    XC 0xFFF, fiadd dword [es:ebx]
    XC 0xFFE, fiadd dword [es:ebx]
    XC 0xFFD, fiadd dword [es:ebx]
    XC 0xFFC, fiadd dword [es:ebx]
    XC 0xFFF, fcomp dword [es:ebx]
    XC 0xFFE, fcomp dword [es:ebx]
    XC 0xFFD, fcomp dword [es:ebx]
    XC 0xFFC, fcomp dword [es:ebx]
    XC 0xFFF, ficomp word [es:ebx]
    XC 0xFFE, ficomp word [es:ebx]
    ; ==== 4 GB
    mov dword [CODE_BASE + gdt + 0x28], 0x8000FFFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00CF9302
    XC 0xFFFFFFFF, fst dword [es:ebx]
    XC 0xFFFFFFFE, fst dword [es:ebx]
    XC 0xFFFFFFFD, fst dword [es:ebx]
    XC 0xFFFFFFFF, fstp dword [es:ebx]
    XC 0xFFFFFFFE, fstp dword [es:ebx]
    XC 0xFFFFFFFD, fstp dword [es:ebx]
    XC 0xFFFFFFFF, fst qword [es:ebx]
    XC 0xFFFFFFFE, fst qword [es:ebx]
    XC 0xFFFFFFFD, fst qword [es:ebx]
    XC 0xFFFFFFFC, fst qword [es:ebx]
    XC 0xFFFFFFF9, fst qword [es:ebx]
    XC 0xFFFFFFFF, fstp qword [es:ebx]
    XC 0xFFFFFFFE, fstp qword [es:ebx]
    XC 0xFFFFFFFD, fstp qword [es:ebx]
    XC 0xFFFFFFFC, fstp qword [es:ebx]
    XC 0xFFFFFFF9, fstp qword [es:ebx]
    XC 0xFFFFFFFF, fstp tword [es:ebx]
    XC 0xFFFFFFFE, fstp tword [es:ebx]
    XC 0xFFFFFFFD, fstp tword [es:ebx]
    XC 0xFFFFFFFB, fstp tword [es:ebx]
    XC 0xFFFFFFF7, fstp tword [es:ebx]
    XC 0xFFFFFFFF, fist word [es:ebx]
    XC 0xFFFFFFFF, fistp word [es:ebx]
    XC 0xFFFFFFFF, fist dword [es:ebx]
    XC 0xFFFFFFFE, fist dword [es:ebx]
    XC 0xFFFFFFFD, fist dword [es:ebx]
    XC 0xFFFFFFFF, fistp dword [es:ebx]
    XC 0xFFFFFFFE, fistp dword [es:ebx]
    XC 0xFFFFFFFD, fistp dword [es:ebx]
    XC 0xFFFFFFFF, fistp qword [es:ebx]
    XC 0xFFFFFFFE, fistp qword [es:ebx]
    XC 0xFFFFFFFD, fistp qword [es:ebx]
    XC 0xFFFFFFFC, fistp qword [es:ebx]
    XC 0xFFFFFFF9, fistp qword [es:ebx]
    XC 0xFFFFFFFF, fbstp tword [es:ebx]
    XC 0xFFFFFFFE, fbstp tword [es:ebx]
    XC 0xFFFFFFFD, fbstp tword [es:ebx]
    XC 0xFFFFFFFB, fbstp tword [es:ebx]
    XC 0xFFFFFFF7, fbstp tword [es:ebx]
    XC 0xFFFFFFFF, fnstcw word [es:ebx]
    XC 0xFFFFFFFF, fnstsw word [es:ebx]
    XC 0xFFFFFFFF, fnstenv [es:ebx]
    XC 0xFFFFFFFE, fnstenv [es:ebx]
    XC 0xFFFFFFFD, fnstenv [es:ebx]
    XC 0xFFFFFFF2, fnstenv [es:ebx]
    XC 0xFFFFFFE5, fnstenv [es:ebx]
    XC 0xFFFFFFFF, fnsave [es:ebx]
    XC 0xFFFFFFFE, fnsave [es:ebx]
    XC 0xFFFFFFFD, fnsave [es:ebx]
    XC 0xFFFFFFCA, fnsave [es:ebx]
    XC 0xFFFFFF95, fnsave [es:ebx]
    XC 0xFFFFFFFF, fld dword [es:ebx]
    XC 0xFFFFFFFE, fld dword [es:ebx]
    XC 0xFFFFFFFD, fld dword [es:ebx]
    XC 0xFFFFFFFF, fld qword [es:ebx]
    XC 0xFFFFFFFE, fld qword [es:ebx]
    XC 0xFFFFFFFD, fld qword [es:ebx]
    XC 0xFFFFFFFC, fld qword [es:ebx]
    XC 0xFFFFFFF9, fld qword [es:ebx]
    XC 0xFFFFFFFF, fld tword [es:ebx]
    XC 0xFFFFFFFE, fld tword [es:ebx]
    XC 0xFFFFFFFD, fld tword [es:ebx]
    XC 0xFFFFFFFB, fld tword [es:ebx]
    XC 0xFFFFFFF7, fld tword [es:ebx]
    XC 0xFFFFFFFF, fild word [es:ebx]
    XC 0xFFFFFFFF, fild dword [es:ebx]
    XC 0xFFFFFFFE, fild dword [es:ebx]
    XC 0xFFFFFFFD, fild dword [es:ebx]
    XC 0xFFFFFFFF, fild qword [es:ebx]
    XC 0xFFFFFFFE, fild qword [es:ebx]
    XC 0xFFFFFFFD, fild qword [es:ebx]
    XC 0xFFFFFFFC, fild qword [es:ebx]
    XC 0xFFFFFFF9, fild qword [es:ebx]
    XC 0xFFFFFFFF, fbld tword [es:ebx]
    XC 0xFFFFFFFE, fbld tword [es:ebx]
    XC 0xFFFFFFFD, fbld tword [es:ebx]
    XC 0xFFFFFFFB, fbld tword [es:ebx]
    XC 0xFFFFFFF7, fbld tword [es:ebx]
    XC 0xFFFFFFFF, fldcw word [es:ebx]
    XC 0xFFFFFFFF, fldenv [es:ebx]
    XC 0xFFFFFFFE, fldenv [es:ebx]
    XC 0xFFFFFFFD, fldenv [es:ebx]
    XC 0xFFFFFFF2, fldenv [es:ebx]
    XC 0xFFFFFFE5, fldenv [es:ebx]
    XC 0xFFFFFFFF, frstor [es:ebx]
    XC 0xFFFFFFFE, frstor [es:ebx]
    XC 0xFFFFFFFD, frstor [es:ebx]
    XC 0xFFFFFFCA, frstor [es:ebx]
    XC 0xFFFFFF95, frstor [es:ebx]
    XC 0xFFFFFFFF, fadd dword [es:ebx]
    XC 0xFFFFFFFE, fadd dword [es:ebx]
    XC 0xFFFFFFFD, fadd dword [es:ebx]
    XC 0xFFFFFFFF, fadd qword [es:ebx]
    XC 0xFFFFFFFE, fadd qword [es:ebx]
    XC 0xFFFFFFFD, fadd qword [es:ebx]
    XC 0xFFFFFFFC, fadd qword [es:ebx]
    XC 0xFFFFFFF9, fadd qword [es:ebx]
    XC 0xFFFFFFFF, fiadd word [es:ebx]
    XC 0xFFFFFFFF, fiadd dword [es:ebx]
    XC 0xFFFFFFFE, fiadd dword [es:ebx]
    XC 0xFFFFFFFD, fiadd dword [es:ebx]
    XC 0xFFFFFFFF, fcomp dword [es:ebx]
    XC 0xFFFFFFFE, fcomp dword [es:ebx]
    XC 0xFFFFFFFD, fcomp dword [es:ebx]
    XC 0xFFFFFFFF, ficomp word [es:ebx]
    ; ==== expand down
    mov dword [CODE_BASE + gdt + 0x28], 0x80000FFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00409702
    XC 0xFFFFFFFF, fst dword [es:ebx]
    XC 0xFFFFFFFE, fst dword [es:ebx]
    XC 0xFFFFFFFD, fst dword [es:ebx]
    XC 0xFFFFFFFF, fstp dword [es:ebx]
    XC 0xFFFFFFFE, fstp dword [es:ebx]
    XC 0xFFFFFFFD, fstp dword [es:ebx]
    XC 0xFFFFFFFF, fst qword [es:ebx]
    XC 0xFFFFFFFE, fst qword [es:ebx]
    XC 0xFFFFFFFD, fst qword [es:ebx]
    XC 0xFFFFFFFC, fst qword [es:ebx]
    XC 0xFFFFFFF9, fst qword [es:ebx]
    XC 0xFFFFFFFF, fstp qword [es:ebx]
    XC 0xFFFFFFFE, fstp qword [es:ebx]
    XC 0xFFFFFFFD, fstp qword [es:ebx]
    XC 0xFFFFFFFC, fstp qword [es:ebx]
    XC 0xFFFFFFF9, fstp qword [es:ebx]
    XC 0xFFFFFFFF, fstp tword [es:ebx]
    XC 0xFFFFFFFE, fstp tword [es:ebx]
    XC 0xFFFFFFFD, fstp tword [es:ebx]
    XC 0xFFFFFFFB, fstp tword [es:ebx]
    XC 0xFFFFFFF7, fstp tword [es:ebx]
    XC 0xFFFFFFFF, fist word [es:ebx]
    XC 0xFFFFFFFF, fistp word [es:ebx]
    XC 0xFFFFFFFF, fist dword [es:ebx]
    XC 0xFFFFFFFE, fist dword [es:ebx]
    XC 0xFFFFFFFD, fist dword [es:ebx]
    XC 0xFFFFFFFF, fistp dword [es:ebx]
    XC 0xFFFFFFFE, fistp dword [es:ebx]
    XC 0xFFFFFFFD, fistp dword [es:ebx]
    XC 0xFFFFFFFF, fistp qword [es:ebx]
    XC 0xFFFFFFFE, fistp qword [es:ebx]
    XC 0xFFFFFFFD, fistp qword [es:ebx]
    XC 0xFFFFFFFC, fistp qword [es:ebx]
    XC 0xFFFFFFF9, fistp qword [es:ebx]
    XC 0xFFFFFFFF, fbstp tword [es:ebx]
    XC 0xFFFFFFFE, fbstp tword [es:ebx]
    XC 0xFFFFFFFD, fbstp tword [es:ebx]
    XC 0xFFFFFFFB, fbstp tword [es:ebx]
    XC 0xFFFFFFF7, fbstp tword [es:ebx]
    XC 0xFFFFFFFF, fnstcw word [es:ebx]
    XC 0xFFFFFFFF, fnstsw word [es:ebx]
    XC 0xFFFFFFFF, fnstenv [es:ebx]
    XC 0xFFFFFFFE, fnstenv [es:ebx]
    XC 0xFFFFFFFD, fnstenv [es:ebx]
    XC 0xFFFFFFF2, fnstenv [es:ebx]
    XC 0xFFFFFFE5, fnstenv [es:ebx]
    XC 0xFFFFFFFF, fnsave [es:ebx]
    XC 0xFFFFFFFE, fnsave [es:ebx]
    XC 0xFFFFFFFD, fnsave [es:ebx]
    XC 0xFFFFFFCA, fnsave [es:ebx]
    XC 0xFFFFFF95, fnsave [es:ebx]
    XC 0xFFFFFFFF, fld dword [es:ebx]
    XC 0xFFFFFFFE, fld dword [es:ebx]
    XC 0xFFFFFFFD, fld dword [es:ebx]
    XC 0xFFFFFFFF, fld qword [es:ebx]
    XC 0xFFFFFFFE, fld qword [es:ebx]
    XC 0xFFFFFFFD, fld qword [es:ebx]
    XC 0xFFFFFFFC, fld qword [es:ebx]
    XC 0xFFFFFFF9, fld qword [es:ebx]
    XC 0xFFFFFFFF, fld tword [es:ebx]
    XC 0xFFFFFFFE, fld tword [es:ebx]
    XC 0xFFFFFFFD, fld tword [es:ebx]
    XC 0xFFFFFFFB, fld tword [es:ebx]
    XC 0xFFFFFFF7, fld tword [es:ebx]
    XC 0xFFFFFFFF, fild word [es:ebx]
    XC 0xFFFFFFFF, fild dword [es:ebx]
    XC 0xFFFFFFFE, fild dword [es:ebx]
    XC 0xFFFFFFFD, fild dword [es:ebx]
    XC 0xFFFFFFFF, fild qword [es:ebx]
    XC 0xFFFFFFFE, fild qword [es:ebx]
    XC 0xFFFFFFFD, fild qword [es:ebx]
    XC 0xFFFFFFFC, fild qword [es:ebx]
    XC 0xFFFFFFF9, fild qword [es:ebx]
    XC 0xFFFFFFFF, fbld tword [es:ebx]
    XC 0xFFFFFFFE, fbld tword [es:ebx]
    XC 0xFFFFFFFD, fbld tword [es:ebx]
    XC 0xFFFFFFFB, fbld tword [es:ebx]
    XC 0xFFFFFFF7, fbld tword [es:ebx]
    XC 0xFFFFFFFF, fldcw word [es:ebx]
    XC 0xFFFFFFFF, fldenv [es:ebx]
    XC 0xFFFFFFFE, fldenv [es:ebx]
    XC 0xFFFFFFFD, fldenv [es:ebx]
    XC 0xFFFFFFF2, fldenv [es:ebx]
    XC 0xFFFFFFE5, fldenv [es:ebx]
    XC 0xFFFFFFFF, frstor [es:ebx]
    XC 0xFFFFFFFE, frstor [es:ebx]
    XC 0xFFFFFFFD, frstor [es:ebx]
    XC 0xFFFFFFCA, frstor [es:ebx]
    XC 0xFFFFFF95, frstor [es:ebx]
    XC 0xFFFFFFFF, fadd dword [es:ebx]
    XC 0xFFFFFFFE, fadd dword [es:ebx]
    XC 0xFFFFFFFD, fadd dword [es:ebx]
    XC 0xFFFFFFFF, fadd qword [es:ebx]
    XC 0xFFFFFFFE, fadd qword [es:ebx]
    XC 0xFFFFFFFD, fadd qword [es:ebx]
    XC 0xFFFFFFFC, fadd qword [es:ebx]
    XC 0xFFFFFFF9, fadd qword [es:ebx]
    XC 0xFFFFFFFF, fiadd word [es:ebx]
    XC 0xFFFFFFFF, fiadd dword [es:ebx]
    XC 0xFFFFFFFE, fiadd dword [es:ebx]
    XC 0xFFFFFFFD, fiadd dword [es:ebx]
    XC 0xFFFFFFFF, fcomp dword [es:ebx]
    XC 0xFFFFFFFE, fcomp dword [es:ebx]
    XC 0xFFFFFFFD, fcomp dword [es:ebx]
    XC 0xFFFFFFFF, ficomp word [es:ebx]

    mov al, 1
    out STATUS_PORT, al
    hlt
