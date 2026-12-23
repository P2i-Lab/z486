; p2i_xwrap4: x87 operands across the end of 4 GB in a segment whose base is not 0 (xwrap). The words demanded are ours; those of a real Intel
; processor (i5, /dev/kvm) differ in cases 20 21 3e 3f 58 70 89 8a 8b 8c 8d 8e 91 92 93 94 95 99 9a 9b 9c 9d 9e a1 a2 a3 a4 a5 a8 a9 aa ab ac ad ae b0
; b1 b2 b3 b4 b5 b8 b9 ba bb bc bd be c0 c1 c2 c3 c4 c5 (hexadecimal): an operand that goes round 4 GB is always refused here, nothing changed; the i5
; goes on at 0 between two accesses, and its image pointers are recorded otherwise.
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
; x87 operands across the end of 4 GB in a segment whose base is not 0; then an exception that waits and an operand in the upper half of the
; 4 GB.

    jmp near body
; memory: linear 40000h = offset 0, 4FFC0h.. = the end of the first 64 KB, 50000h.. = behind it
prep:                                       ; EBX = the operand's address, AX = the segment
    push ebx
    push eax
    mov edi, 0x40000
    mov eax, 0x41C241C2
    mov ecx, 0x20
    rep stosd
    mov edi, 0x4FF80
    mov eax, 0xC03FC03F
    mov ecx, 0x20
    rep stosd
    mov eax, 0x3EB13EB1
    mov ecx, 0x20
    rep stosd
    mov dword [0x23F00], 0x41200000
    fninit
    fld1
    fldpi
    fld dword [0x23F00]
    pop eax
    mov es, ax
    pop ebx
    ret
sum3:                                       ; EDI = the place
    xor edx, edx
    mov ecx, 0x20
.l: rol edx, 5
    add edx, [edi]
    add edi, 4
    dec ecx
    jnz .l
    mov eax, edx
    out DATA_PORT, eax
    ret
post:
    mov ax, 0x10
    mov es, ax
    fnsave [0x23000]
    movzx eax, word [0x23000]
    out DATA_PORT, eax
    movzx eax, word [0x23004]
    out DATA_PORT, eax
    movzx eax, word [0x23008]
    out DATA_PORT, eax
    OUTR [0x2301C]
    OUTR [0x23020]
    OUTR [0x23024]
    OUTR [0x23028]
    OUTR [0x2302C]
    mov edi, 0x40000
    call sum3
    mov edi, 0x4FF80
    call sum3
    mov edi, 0x50000
    call sum3
    ret
%macro C 3+                                 ; the segment, the address, the instruction
    BEGIN
    mov ebx, %2
    mov eax, %1
    call prep
    TRY {%3}
    call post
%endmacro
body:
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00CF9305
    C 0x28, 0xFFFFFFFF, fst dword [es:ebx]
    C 0x28, 0xFFFFFFFE, fst dword [es:ebx]
    C 0x28, 0xFFFFFFFD, fst dword [es:ebx]
    C 0x28, 0xFFFFFFFC, fst dword [es:ebx]
    C 0x28, 0xFFFFFFFF, fstp dword [es:ebx]
    C 0x28, 0xFFFFFFFE, fstp dword [es:ebx]
    C 0x28, 0xFFFFFFFD, fstp dword [es:ebx]
    C 0x28, 0xFFFFFFFC, fstp dword [es:ebx]
    C 0x28, 0xFFFFFFFF, fst qword [es:ebx]
    C 0x28, 0xFFFFFFFE, fst qword [es:ebx]
    C 0x28, 0xFFFFFFFD, fst qword [es:ebx]
    C 0x28, 0xFFFFFFFC, fst qword [es:ebx]
    C 0x28, 0xFFFFFFFB, fst qword [es:ebx]
    C 0x28, 0xFFFFFFFA, fst qword [es:ebx]
    C 0x28, 0xFFFFFFF9, fst qword [es:ebx]
    C 0x28, 0xFFFFFFF8, fst qword [es:ebx]
    C 0x28, 0xFFFFFFFF, fstp qword [es:ebx]
    C 0x28, 0xFFFFFFFE, fstp qword [es:ebx]
    C 0x28, 0xFFFFFFFD, fstp qword [es:ebx]
    C 0x28, 0xFFFFFFFC, fstp qword [es:ebx]
    C 0x28, 0xFFFFFFFB, fstp qword [es:ebx]
    C 0x28, 0xFFFFFFFA, fstp qword [es:ebx]
    C 0x28, 0xFFFFFFF9, fstp qword [es:ebx]
    C 0x28, 0xFFFFFFF8, fstp qword [es:ebx]
    C 0x28, 0xFFFFFFFF, fstp tword [es:ebx]
    C 0x28, 0xFFFFFFFE, fstp tword [es:ebx]
    C 0x28, 0xFFFFFFFD, fstp tword [es:ebx]
    C 0x28, 0xFFFFFFFC, fstp tword [es:ebx]
    C 0x28, 0xFFFFFFFB, fstp tword [es:ebx]
    C 0x28, 0xFFFFFFFA, fstp tword [es:ebx]
    C 0x28, 0xFFFFFFF9, fstp tword [es:ebx]
    C 0x28, 0xFFFFFFF8, fstp tword [es:ebx]
    C 0x28, 0xFFFFFFF7, fstp tword [es:ebx]
    C 0x28, 0xFFFFFFF6, fstp tword [es:ebx]
    C 0x28, 0xFFFFFFFF, fist word [es:ebx]
    C 0x28, 0xFFFFFFFE, fist word [es:ebx]
    C 0x28, 0xFFFFFFFF, fistp word [es:ebx]
    C 0x28, 0xFFFFFFFE, fistp word [es:ebx]
    C 0x28, 0xFFFFFFFF, fist dword [es:ebx]
    C 0x28, 0xFFFFFFFE, fist dword [es:ebx]
    C 0x28, 0xFFFFFFFD, fist dword [es:ebx]
    C 0x28, 0xFFFFFFFC, fist dword [es:ebx]
    C 0x28, 0xFFFFFFFF, fistp dword [es:ebx]
    C 0x28, 0xFFFFFFFE, fistp dword [es:ebx]
    C 0x28, 0xFFFFFFFD, fistp dword [es:ebx]
    C 0x28, 0xFFFFFFFC, fistp dword [es:ebx]
    C 0x28, 0xFFFFFFFF, fistp qword [es:ebx]
    C 0x28, 0xFFFFFFFE, fistp qword [es:ebx]
    C 0x28, 0xFFFFFFFD, fistp qword [es:ebx]
    C 0x28, 0xFFFFFFFC, fistp qword [es:ebx]
    C 0x28, 0xFFFFFFFB, fistp qword [es:ebx]
    C 0x28, 0xFFFFFFFA, fistp qword [es:ebx]
    C 0x28, 0xFFFFFFF9, fistp qword [es:ebx]
    C 0x28, 0xFFFFFFF8, fistp qword [es:ebx]
    C 0x28, 0xFFFFFFFF, fbstp tword [es:ebx]
    C 0x28, 0xFFFFFFFE, fbstp tword [es:ebx]
    C 0x28, 0xFFFFFFFD, fbstp tword [es:ebx]
    C 0x28, 0xFFFFFFFC, fbstp tword [es:ebx]
    C 0x28, 0xFFFFFFFB, fbstp tword [es:ebx]
    C 0x28, 0xFFFFFFFA, fbstp tword [es:ebx]
    C 0x28, 0xFFFFFFF9, fbstp tword [es:ebx]
    C 0x28, 0xFFFFFFF8, fbstp tword [es:ebx]
    C 0x28, 0xFFFFFFF7, fbstp tword [es:ebx]
    C 0x28, 0xFFFFFFF6, fbstp tword [es:ebx]
    C 0x28, 0xFFFFFFFF, fnstcw word [es:ebx]
    C 0x28, 0xFFFFFFFE, fnstcw word [es:ebx]
    C 0x28, 0xFFFFFFFF, fnstsw word [es:ebx]
    C 0x28, 0xFFFFFFFE, fnstsw word [es:ebx]
    C 0x28, 0xFFFFFFFF, fld dword [es:ebx]
    C 0x28, 0xFFFFFFFE, fld dword [es:ebx]
    C 0x28, 0xFFFFFFFD, fld dword [es:ebx]
    C 0x28, 0xFFFFFFFC, fld dword [es:ebx]
    C 0x28, 0xFFFFFFFF, fld qword [es:ebx]
    C 0x28, 0xFFFFFFFE, fld qword [es:ebx]
    C 0x28, 0xFFFFFFFD, fld qword [es:ebx]
    C 0x28, 0xFFFFFFFC, fld qword [es:ebx]
    C 0x28, 0xFFFFFFFB, fld qword [es:ebx]
    C 0x28, 0xFFFFFFFA, fld qword [es:ebx]
    C 0x28, 0xFFFFFFF9, fld qword [es:ebx]
    C 0x28, 0xFFFFFFF8, fld qword [es:ebx]
    C 0x28, 0xFFFFFFFF, fld tword [es:ebx]
    C 0x28, 0xFFFFFFFE, fld tword [es:ebx]
    C 0x28, 0xFFFFFFFD, fld tword [es:ebx]
    C 0x28, 0xFFFFFFFC, fld tword [es:ebx]
    C 0x28, 0xFFFFFFFB, fld tword [es:ebx]
    C 0x28, 0xFFFFFFFA, fld tword [es:ebx]
    C 0x28, 0xFFFFFFF9, fld tword [es:ebx]
    C 0x28, 0xFFFFFFF8, fld tword [es:ebx]
    C 0x28, 0xFFFFFFF7, fld tword [es:ebx]
    C 0x28, 0xFFFFFFF6, fld tword [es:ebx]
    C 0x28, 0xFFFFFFFF, fild word [es:ebx]
    C 0x28, 0xFFFFFFFE, fild word [es:ebx]
    C 0x28, 0xFFFFFFFF, fild dword [es:ebx]
    C 0x28, 0xFFFFFFFE, fild dword [es:ebx]
    C 0x28, 0xFFFFFFFD, fild dword [es:ebx]
    C 0x28, 0xFFFFFFFC, fild dword [es:ebx]
    C 0x28, 0xFFFFFFFF, fild qword [es:ebx]
    C 0x28, 0xFFFFFFFE, fild qword [es:ebx]
    C 0x28, 0xFFFFFFFD, fild qword [es:ebx]
    C 0x28, 0xFFFFFFFC, fild qword [es:ebx]
    C 0x28, 0xFFFFFFFB, fild qword [es:ebx]
    C 0x28, 0xFFFFFFFA, fild qword [es:ebx]
    C 0x28, 0xFFFFFFF9, fild qword [es:ebx]
    C 0x28, 0xFFFFFFF8, fild qword [es:ebx]
    C 0x28, 0xFFFFFFFF, fbld tword [es:ebx]
    C 0x28, 0xFFFFFFFE, fbld tword [es:ebx]
    C 0x28, 0xFFFFFFFD, fbld tword [es:ebx]
    C 0x28, 0xFFFFFFFC, fbld tword [es:ebx]
    C 0x28, 0xFFFFFFFB, fbld tword [es:ebx]
    C 0x28, 0xFFFFFFFA, fbld tword [es:ebx]
    C 0x28, 0xFFFFFFF9, fbld tword [es:ebx]
    C 0x28, 0xFFFFFFF8, fbld tword [es:ebx]
    C 0x28, 0xFFFFFFF7, fbld tword [es:ebx]
    C 0x28, 0xFFFFFFF6, fbld tword [es:ebx]
    C 0x28, 0xFFFFFFFF, fldcw word [es:ebx]
    C 0x28, 0xFFFFFFFE, fldcw word [es:ebx]
    C 0x28, 0xFFFFFFFF, fadd dword [es:ebx]
    C 0x28, 0xFFFFFFFE, fadd dword [es:ebx]
    C 0x28, 0xFFFFFFFD, fadd dword [es:ebx]
    C 0x28, 0xFFFFFFFC, fadd dword [es:ebx]
    C 0x28, 0xFFFFFFFF, fmul qword [es:ebx]
    C 0x28, 0xFFFFFFFE, fmul qword [es:ebx]
    C 0x28, 0xFFFFFFFD, fmul qword [es:ebx]
    C 0x28, 0xFFFFFFFC, fmul qword [es:ebx]
    C 0x28, 0xFFFFFFFB, fmul qword [es:ebx]
    C 0x28, 0xFFFFFFFA, fmul qword [es:ebx]
    C 0x28, 0xFFFFFFF9, fmul qword [es:ebx]
    C 0x28, 0xFFFFFFF8, fmul qword [es:ebx]
    C 0x28, 0xFFFFFFFF, fiadd word [es:ebx]
    C 0x28, 0xFFFFFFFE, fiadd word [es:ebx]
    C 0x28, 0xFFFFFFFF, fidiv dword [es:ebx]
    C 0x28, 0xFFFFFFFE, fidiv dword [es:ebx]
    C 0x28, 0xFFFFFFFD, fidiv dword [es:ebx]
    C 0x28, 0xFFFFFFFC, fidiv dword [es:ebx]
    C 0x28, 0xFFFFFFFF, fnstenv [es:ebx]
    C 0x28, 0xFFFFFFFE, fnstenv [es:ebx]
    C 0x28, 0xFFFFFFFC, fnstenv [es:ebx]
    C 0x28, 0xFFFFFFF8, fnstenv [es:ebx]
    C 0x28, 0xFFFFFFF3, fnstenv [es:ebx]
    C 0x28, 0xFFFFFFF1, fnstenv [es:ebx]
    C 0x28, 0xFFFFFFE5, fnstenv [es:ebx]
    C 0x28, 0xFFFFFFE4, fnstenv [es:ebx]
    C 0x28, 0xFFFFFFFF, fldenv [es:ebx]
    C 0x28, 0xFFFFFFFE, fldenv [es:ebx]
    C 0x28, 0xFFFFFFFC, fldenv [es:ebx]
    C 0x28, 0xFFFFFFF8, fldenv [es:ebx]
    C 0x28, 0xFFFFFFF3, fldenv [es:ebx]
    C 0x28, 0xFFFFFFF1, fldenv [es:ebx]
    C 0x28, 0xFFFFFFE5, fldenv [es:ebx]
    C 0x28, 0xFFFFFFE4, fldenv [es:ebx]
    C 0x28, 0xFFFFFFFF, fnsave [es:ebx]
    C 0x28, 0xFFFFFFFE, fnsave [es:ebx]
    C 0x28, 0xFFFFFFFC, fnsave [es:ebx]
    C 0x28, 0xFFFFFFF8, fnsave [es:ebx]
    C 0x28, 0xFFFFFFF3, fnsave [es:ebx]
    C 0x28, 0xFFFFFFC9, fnsave [es:ebx]
    C 0x28, 0xFFFFFF95, fnsave [es:ebx]
    C 0x28, 0xFFFFFF94, fnsave [es:ebx]
    C 0x28, 0xFFFFFFFF, frstor [es:ebx]
    C 0x28, 0xFFFFFFFE, frstor [es:ebx]
    C 0x28, 0xFFFFFFFC, frstor [es:ebx]
    C 0x28, 0xFFFFFFF8, frstor [es:ebx]
    C 0x28, 0xFFFFFFF3, frstor [es:ebx]
    C 0x28, 0xFFFFFFC9, frstor [es:ebx]
    C 0x28, 0xFFFFFF95, frstor [es:ebx]
    C 0x28, 0xFFFFFF94, frstor [es:ebx]
    C 0x28, 0xFFFFFFFF, o16 fnstenv [es:ebx]
    C 0x28, 0xFFFFFFFE, o16 fnstenv [es:ebx]
    C 0x28, 0xFFFFFFFC, o16 fnstenv [es:ebx]
    C 0x28, 0xFFFFFFF8, o16 fnstenv [es:ebx]
    C 0x28, 0xFFFFFFF3, o16 fnstenv [es:ebx]
    C 0x28, 0xFFFFFFF8, o16 fnstenv [es:ebx]
    C 0x28, 0xFFFFFFF3, o16 fnstenv [es:ebx]
    C 0x28, 0xFFFFFFF2, o16 fnstenv [es:ebx]
    C 0x28, 0xFFFFFFFF, o16 fldenv [es:ebx]
    C 0x28, 0xFFFFFFFE, o16 fldenv [es:ebx]
    C 0x28, 0xFFFFFFFC, o16 fldenv [es:ebx]
    C 0x28, 0xFFFFFFF8, o16 fldenv [es:ebx]
    C 0x28, 0xFFFFFFF3, o16 fldenv [es:ebx]
    C 0x28, 0xFFFFFFF8, o16 fldenv [es:ebx]
    C 0x28, 0xFFFFFFF3, o16 fldenv [es:ebx]
    C 0x28, 0xFFFFFFF2, o16 fldenv [es:ebx]
    C 0x28, 0xFFFFFFFF, o16 fnsave [es:ebx]
    C 0x28, 0xFFFFFFFE, o16 fnsave [es:ebx]
    C 0x28, 0xFFFFFFFC, o16 fnsave [es:ebx]
    C 0x28, 0xFFFFFFF8, o16 fnsave [es:ebx]
    C 0x28, 0xFFFFFFF3, o16 fnsave [es:ebx]
    C 0x28, 0xFFFFFFD0, o16 fnsave [es:ebx]
    C 0x28, 0xFFFFFFA3, o16 fnsave [es:ebx]
    C 0x28, 0xFFFFFFA2, o16 fnsave [es:ebx]
    C 0x28, 0xFFFFFFFF, o16 frstor [es:ebx]
    C 0x28, 0xFFFFFFFE, o16 frstor [es:ebx]
    C 0x28, 0xFFFFFFFC, o16 frstor [es:ebx]
    C 0x28, 0xFFFFFFF8, o16 frstor [es:ebx]
    C 0x28, 0xFFFFFFF3, o16 frstor [es:ebx]
    C 0x28, 0xFFFFFFD0, o16 frstor [es:ebx]
    C 0x28, 0xFFFFFFA3, o16 frstor [es:ebx]
    C 0x28, 0xFFFFFFA2, o16 frstor [es:ebx]
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x80CF9305
    mov eax, cr0
    and eax, ~0xC
    or eax, 0x22
    mov cr0, eax
%macro M 2+                                 ; the address, the instruction: behind a division by zero, unmasked
    BEGIN
    mov ebx, %1
    mov eax, 0x28
    call prep
    mov dword [0x23F04], 0x037B
    fldcw [0x23F04]
    fldz
    fdivp st1, st0
    TRY {%2}
    call post
%endmacro
    M 0x80000000, fst dword [es:ebx]
    M 0x80000021, fst dword [es:ebx]
    M 0x80000000, fstp dword [es:ebx]
    M 0x80000021, fstp dword [es:ebx]
    M 0x80000000, fst qword [es:ebx]
    M 0x80000021, fst qword [es:ebx]
    M 0x80000000, fstp qword [es:ebx]
    M 0x80000021, fstp qword [es:ebx]
    M 0x80000000, fstp tword [es:ebx]
    M 0x80000021, fstp tword [es:ebx]
    M 0x80000000, fist word [es:ebx]
    M 0x80000021, fist word [es:ebx]
    M 0x80000000, fistp word [es:ebx]
    M 0x80000021, fistp word [es:ebx]
    M 0x80000000, fist dword [es:ebx]
    M 0x80000021, fist dword [es:ebx]
    M 0x80000000, fistp dword [es:ebx]
    M 0x80000021, fistp dword [es:ebx]
    M 0x80000000, fistp qword [es:ebx]
    M 0x80000021, fistp qword [es:ebx]
    M 0x80000000, fbstp tword [es:ebx]
    M 0x80000021, fbstp tword [es:ebx]
    M 0x80000000, fld dword [es:ebx]
    M 0x80000021, fld dword [es:ebx]
    M 0x80000000, fld qword [es:ebx]
    M 0x80000021, fld qword [es:ebx]
    M 0x80000000, fld tword [es:ebx]
    M 0x80000021, fld tword [es:ebx]
    M 0x80000000, fild word [es:ebx]
    M 0x80000021, fild word [es:ebx]
    M 0x80000000, fild dword [es:ebx]
    M 0x80000021, fild dword [es:ebx]
    M 0x80000000, fild qword [es:ebx]
    M 0x80000021, fild qword [es:ebx]
    M 0x80000000, fbld tword [es:ebx]
    M 0x80000021, fbld tword [es:ebx]
    M 0x80000000, fldcw word [es:ebx]
    M 0x80000021, fldcw word [es:ebx]
    M 0x80000000, fadd dword [es:ebx]
    M 0x80000021, fadd dword [es:ebx]
    M 0x80000000, fmul qword [es:ebx]
    M 0x80000021, fmul qword [es:ebx]
    M 0x80000000, fiadd word [es:ebx]
    M 0x80000021, fiadd word [es:ebx]
    M 0x80000000, fidiv dword [es:ebx]
    M 0x80000021, fidiv dword [es:ebx]
    M 0x80000000, fldenv [es:ebx]
    M 0x80000021, fldenv [es:ebx]
    M 0x80000000, frstor [es:ebx]
    M 0x80000021, frstor [es:ebx]
    M 0x80000000, o16 fldenv [es:ebx]
    M 0x80000021, o16 fldenv [es:ebx]
    M 0x80000000, o16 frstor [es:ebx]
    M 0x80000021, o16 frstor [es:ebx]
    fninit

    mov al, 1
    out STATUS_PORT, al
    hlt
