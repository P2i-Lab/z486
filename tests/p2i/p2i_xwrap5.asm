; p2i_xwrap5: x87 operands with a 16-bit address across offset FFFFh, in a segment that goes on behind 64 KB (xwrap). The words demanded are ours;
; those of a real Intel processor (i5, /dev/kvm) differ in cases numbers 19 ... ff (hexadecimal): m80 operands and images go on beyond 64 KB here; the
; i5 cuts the address of their later pieces to 16 bits.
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
; x87 operands with a 16-bit address across offset FFFFh, in a segment of 4 GB and in one that ends 5 bytes behind 64 KB.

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
    mov dword [CODE_BASE + gdt + 0x2C], 0x00CF9304
    C 0x28, 0xFFFF, a16 fst dword [es:bx]
    C 0x28, 0xFFFE, a16 fst dword [es:bx]
    C 0x28, 0xFFFD, a16 fst dword [es:bx]
    C 0x28, 0xFFFC, a16 fst dword [es:bx]
    C 0x28, 0xFFFF, a16 fstp dword [es:bx]
    C 0x28, 0xFFFE, a16 fstp dword [es:bx]
    C 0x28, 0xFFFD, a16 fstp dword [es:bx]
    C 0x28, 0xFFFC, a16 fstp dword [es:bx]
    C 0x28, 0xFFFF, a16 fst qword [es:bx]
    C 0x28, 0xFFFE, a16 fst qword [es:bx]
    C 0x28, 0xFFFD, a16 fst qword [es:bx]
    C 0x28, 0xFFFC, a16 fst qword [es:bx]
    C 0x28, 0xFFFB, a16 fst qword [es:bx]
    C 0x28, 0xFFFA, a16 fst qword [es:bx]
    C 0x28, 0xFFF9, a16 fst qword [es:bx]
    C 0x28, 0xFFF8, a16 fst qword [es:bx]
    C 0x28, 0xFFFF, a16 fstp qword [es:bx]
    C 0x28, 0xFFFE, a16 fstp qword [es:bx]
    C 0x28, 0xFFFD, a16 fstp qword [es:bx]
    C 0x28, 0xFFFC, a16 fstp qword [es:bx]
    C 0x28, 0xFFFB, a16 fstp qword [es:bx]
    C 0x28, 0xFFFA, a16 fstp qword [es:bx]
    C 0x28, 0xFFF9, a16 fstp qword [es:bx]
    C 0x28, 0xFFF8, a16 fstp qword [es:bx]
    C 0x28, 0xFFFF, a16 fstp tword [es:bx]
    C 0x28, 0xFFFE, a16 fstp tword [es:bx]
    C 0x28, 0xFFFD, a16 fstp tword [es:bx]
    C 0x28, 0xFFFC, a16 fstp tword [es:bx]
    C 0x28, 0xFFFB, a16 fstp tword [es:bx]
    C 0x28, 0xFFFA, a16 fstp tword [es:bx]
    C 0x28, 0xFFF9, a16 fstp tword [es:bx]
    C 0x28, 0xFFF8, a16 fstp tword [es:bx]
    C 0x28, 0xFFF7, a16 fstp tword [es:bx]
    C 0x28, 0xFFF6, a16 fstp tword [es:bx]
    C 0x28, 0xFFFF, a16 fist word [es:bx]
    C 0x28, 0xFFFE, a16 fist word [es:bx]
    C 0x28, 0xFFFF, a16 fistp word [es:bx]
    C 0x28, 0xFFFE, a16 fistp word [es:bx]
    C 0x28, 0xFFFF, a16 fist dword [es:bx]
    C 0x28, 0xFFFE, a16 fist dword [es:bx]
    C 0x28, 0xFFFD, a16 fist dword [es:bx]
    C 0x28, 0xFFFC, a16 fist dword [es:bx]
    C 0x28, 0xFFFF, a16 fistp dword [es:bx]
    C 0x28, 0xFFFE, a16 fistp dword [es:bx]
    C 0x28, 0xFFFD, a16 fistp dword [es:bx]
    C 0x28, 0xFFFC, a16 fistp dword [es:bx]
    C 0x28, 0xFFFF, a16 fistp qword [es:bx]
    C 0x28, 0xFFFE, a16 fistp qword [es:bx]
    C 0x28, 0xFFFD, a16 fistp qword [es:bx]
    C 0x28, 0xFFFC, a16 fistp qword [es:bx]
    C 0x28, 0xFFFB, a16 fistp qword [es:bx]
    C 0x28, 0xFFFA, a16 fistp qword [es:bx]
    C 0x28, 0xFFF9, a16 fistp qword [es:bx]
    C 0x28, 0xFFF8, a16 fistp qword [es:bx]
    C 0x28, 0xFFFF, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFE, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFD, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFC, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFB, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFA, a16 fbstp tword [es:bx]
    C 0x28, 0xFFF9, a16 fbstp tword [es:bx]
    C 0x28, 0xFFF8, a16 fbstp tword [es:bx]
    C 0x28, 0xFFF7, a16 fbstp tword [es:bx]
    C 0x28, 0xFFF6, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFF, a16 fnstcw word [es:bx]
    C 0x28, 0xFFFE, a16 fnstcw word [es:bx]
    C 0x28, 0xFFFF, a16 fnstsw word [es:bx]
    C 0x28, 0xFFFE, a16 fnstsw word [es:bx]
    C 0x28, 0xFFFF, a16 fld dword [es:bx]
    C 0x28, 0xFFFE, a16 fld dword [es:bx]
    C 0x28, 0xFFFD, a16 fld dword [es:bx]
    C 0x28, 0xFFFC, a16 fld dword [es:bx]
    C 0x28, 0xFFFF, a16 fld qword [es:bx]
    C 0x28, 0xFFFE, a16 fld qword [es:bx]
    C 0x28, 0xFFFD, a16 fld qword [es:bx]
    C 0x28, 0xFFFC, a16 fld qword [es:bx]
    C 0x28, 0xFFFB, a16 fld qword [es:bx]
    C 0x28, 0xFFFA, a16 fld qword [es:bx]
    C 0x28, 0xFFF9, a16 fld qword [es:bx]
    C 0x28, 0xFFF8, a16 fld qword [es:bx]
    C 0x28, 0xFFFF, a16 fld tword [es:bx]
    C 0x28, 0xFFFE, a16 fld tword [es:bx]
    C 0x28, 0xFFFD, a16 fld tword [es:bx]
    C 0x28, 0xFFFC, a16 fld tword [es:bx]
    C 0x28, 0xFFFB, a16 fld tword [es:bx]
    C 0x28, 0xFFFA, a16 fld tword [es:bx]
    C 0x28, 0xFFF9, a16 fld tword [es:bx]
    C 0x28, 0xFFF8, a16 fld tword [es:bx]
    C 0x28, 0xFFF7, a16 fld tword [es:bx]
    C 0x28, 0xFFF6, a16 fld tword [es:bx]
    C 0x28, 0xFFFF, a16 fild word [es:bx]
    C 0x28, 0xFFFE, a16 fild word [es:bx]
    C 0x28, 0xFFFF, a16 fild dword [es:bx]
    C 0x28, 0xFFFE, a16 fild dword [es:bx]
    C 0x28, 0xFFFD, a16 fild dword [es:bx]
    C 0x28, 0xFFFC, a16 fild dword [es:bx]
    C 0x28, 0xFFFF, a16 fild qword [es:bx]
    C 0x28, 0xFFFE, a16 fild qword [es:bx]
    C 0x28, 0xFFFD, a16 fild qword [es:bx]
    C 0x28, 0xFFFC, a16 fild qword [es:bx]
    C 0x28, 0xFFFB, a16 fild qword [es:bx]
    C 0x28, 0xFFFA, a16 fild qword [es:bx]
    C 0x28, 0xFFF9, a16 fild qword [es:bx]
    C 0x28, 0xFFF8, a16 fild qword [es:bx]
    C 0x28, 0xFFFF, a16 fbld tword [es:bx]
    C 0x28, 0xFFFE, a16 fbld tword [es:bx]
    C 0x28, 0xFFFD, a16 fbld tword [es:bx]
    C 0x28, 0xFFFC, a16 fbld tword [es:bx]
    C 0x28, 0xFFFB, a16 fbld tword [es:bx]
    C 0x28, 0xFFFA, a16 fbld tword [es:bx]
    C 0x28, 0xFFF9, a16 fbld tword [es:bx]
    C 0x28, 0xFFF8, a16 fbld tword [es:bx]
    C 0x28, 0xFFF7, a16 fbld tword [es:bx]
    C 0x28, 0xFFF6, a16 fbld tword [es:bx]
    C 0x28, 0xFFFF, a16 fldcw word [es:bx]
    C 0x28, 0xFFFE, a16 fldcw word [es:bx]
    C 0x28, 0xFFFF, a16 fadd dword [es:bx]
    C 0x28, 0xFFFE, a16 fadd dword [es:bx]
    C 0x28, 0xFFFD, a16 fadd dword [es:bx]
    C 0x28, 0xFFFC, a16 fadd dword [es:bx]
    C 0x28, 0xFFFF, a16 fmul qword [es:bx]
    C 0x28, 0xFFFE, a16 fmul qword [es:bx]
    C 0x28, 0xFFFD, a16 fmul qword [es:bx]
    C 0x28, 0xFFFC, a16 fmul qword [es:bx]
    C 0x28, 0xFFFB, a16 fmul qword [es:bx]
    C 0x28, 0xFFFA, a16 fmul qword [es:bx]
    C 0x28, 0xFFF9, a16 fmul qword [es:bx]
    C 0x28, 0xFFF8, a16 fmul qword [es:bx]
    C 0x28, 0xFFFF, a16 fiadd word [es:bx]
    C 0x28, 0xFFFE, a16 fiadd word [es:bx]
    C 0x28, 0xFFFF, a16 fidiv dword [es:bx]
    C 0x28, 0xFFFE, a16 fidiv dword [es:bx]
    C 0x28, 0xFFFD, a16 fidiv dword [es:bx]
    C 0x28, 0xFFFC, a16 fidiv dword [es:bx]
    C 0x28, 0xFFFF, a16 fnstenv [es:bx]
    C 0x28, 0xFFFE, a16 fnstenv [es:bx]
    C 0x28, 0xFFFC, a16 fnstenv [es:bx]
    C 0x28, 0xFFF8, a16 fnstenv [es:bx]
    C 0x28, 0xFFF3, a16 fnstenv [es:bx]
    C 0x28, 0xFFF1, a16 fnstenv [es:bx]
    C 0x28, 0xFFE5, a16 fnstenv [es:bx]
    C 0x28, 0xFFE4, a16 fnstenv [es:bx]
    C 0x28, 0xFFFF, a16 fldenv [es:bx]
    C 0x28, 0xFFFE, a16 fldenv [es:bx]
    C 0x28, 0xFFFC, a16 fldenv [es:bx]
    C 0x28, 0xFFF8, a16 fldenv [es:bx]
    C 0x28, 0xFFF3, a16 fldenv [es:bx]
    C 0x28, 0xFFF1, a16 fldenv [es:bx]
    C 0x28, 0xFFE5, a16 fldenv [es:bx]
    C 0x28, 0xFFE4, a16 fldenv [es:bx]
    C 0x28, 0xFFFF, a16 fnsave [es:bx]
    C 0x28, 0xFFFE, a16 fnsave [es:bx]
    C 0x28, 0xFFFC, a16 fnsave [es:bx]
    C 0x28, 0xFFF8, a16 fnsave [es:bx]
    C 0x28, 0xFFF3, a16 fnsave [es:bx]
    C 0x28, 0xFFC9, a16 fnsave [es:bx]
    C 0x28, 0xFF95, a16 fnsave [es:bx]
    C 0x28, 0xFF94, a16 fnsave [es:bx]
    C 0x28, 0xFFFF, a16 frstor [es:bx]
    C 0x28, 0xFFFE, a16 frstor [es:bx]
    C 0x28, 0xFFFC, a16 frstor [es:bx]
    C 0x28, 0xFFF8, a16 frstor [es:bx]
    C 0x28, 0xFFF3, a16 frstor [es:bx]
    C 0x28, 0xFFC9, a16 frstor [es:bx]
    C 0x28, 0xFF95, a16 frstor [es:bx]
    C 0x28, 0xFF94, a16 frstor [es:bx]
    C 0x28, 0xFFFF, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFFE, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFFC, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFF8, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFF3, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFF8, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFF3, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFF2, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFFF, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFFE, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFFC, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFF8, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFF3, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFF8, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFF3, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFF2, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFFF, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFFE, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFFC, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFF8, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFF3, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFD0, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFA3, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFA2, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFFF, a16 o16 frstor [es:bx]
    C 0x28, 0xFFFE, a16 o16 frstor [es:bx]
    C 0x28, 0xFFFC, a16 o16 frstor [es:bx]
    C 0x28, 0xFFF8, a16 o16 frstor [es:bx]
    C 0x28, 0xFFF3, a16 o16 frstor [es:bx]
    C 0x28, 0xFFD0, a16 o16 frstor [es:bx]
    C 0x28, 0xFFA3, a16 o16 frstor [es:bx]
    C 0x28, 0xFFA2, a16 o16 frstor [es:bx]
    mov dword [CODE_BASE + gdt + 0x28], 0x00000004
    mov dword [CODE_BASE + gdt + 0x2C], 0x00419304
    C 0x28, 0xFFFF, a16 fst dword [es:bx]
    C 0x28, 0xFFFE, a16 fst dword [es:bx]
    C 0x28, 0xFFFD, a16 fst dword [es:bx]
    C 0x28, 0xFFFC, a16 fst dword [es:bx]
    C 0x28, 0xFFFF, a16 fstp dword [es:bx]
    C 0x28, 0xFFFE, a16 fstp dword [es:bx]
    C 0x28, 0xFFFD, a16 fstp dword [es:bx]
    C 0x28, 0xFFFC, a16 fstp dword [es:bx]
    C 0x28, 0xFFFF, a16 fst qword [es:bx]
    C 0x28, 0xFFFE, a16 fst qword [es:bx]
    C 0x28, 0xFFFD, a16 fst qword [es:bx]
    C 0x28, 0xFFFC, a16 fst qword [es:bx]
    C 0x28, 0xFFFB, a16 fst qword [es:bx]
    C 0x28, 0xFFFA, a16 fst qword [es:bx]
    C 0x28, 0xFFF9, a16 fst qword [es:bx]
    C 0x28, 0xFFF8, a16 fst qword [es:bx]
    C 0x28, 0xFFFF, a16 fstp qword [es:bx]
    C 0x28, 0xFFFE, a16 fstp qword [es:bx]
    C 0x28, 0xFFFD, a16 fstp qword [es:bx]
    C 0x28, 0xFFFC, a16 fstp qword [es:bx]
    C 0x28, 0xFFFB, a16 fstp qword [es:bx]
    C 0x28, 0xFFFA, a16 fstp qword [es:bx]
    C 0x28, 0xFFF9, a16 fstp qword [es:bx]
    C 0x28, 0xFFF8, a16 fstp qword [es:bx]
    C 0x28, 0xFFFF, a16 fstp tword [es:bx]
    C 0x28, 0xFFFE, a16 fstp tword [es:bx]
    C 0x28, 0xFFFD, a16 fstp tword [es:bx]
    C 0x28, 0xFFFC, a16 fstp tword [es:bx]
    C 0x28, 0xFFFB, a16 fstp tword [es:bx]
    C 0x28, 0xFFFA, a16 fstp tword [es:bx]
    C 0x28, 0xFFF9, a16 fstp tword [es:bx]
    C 0x28, 0xFFF8, a16 fstp tword [es:bx]
    C 0x28, 0xFFF7, a16 fstp tword [es:bx]
    C 0x28, 0xFFF6, a16 fstp tword [es:bx]
    C 0x28, 0xFFFF, a16 fist word [es:bx]
    C 0x28, 0xFFFE, a16 fist word [es:bx]
    C 0x28, 0xFFFF, a16 fistp word [es:bx]
    C 0x28, 0xFFFE, a16 fistp word [es:bx]
    C 0x28, 0xFFFF, a16 fist dword [es:bx]
    C 0x28, 0xFFFE, a16 fist dword [es:bx]
    C 0x28, 0xFFFD, a16 fist dword [es:bx]
    C 0x28, 0xFFFC, a16 fist dword [es:bx]
    C 0x28, 0xFFFF, a16 fistp dword [es:bx]
    C 0x28, 0xFFFE, a16 fistp dword [es:bx]
    C 0x28, 0xFFFD, a16 fistp dword [es:bx]
    C 0x28, 0xFFFC, a16 fistp dword [es:bx]
    C 0x28, 0xFFFF, a16 fistp qword [es:bx]
    C 0x28, 0xFFFE, a16 fistp qword [es:bx]
    C 0x28, 0xFFFD, a16 fistp qword [es:bx]
    C 0x28, 0xFFFC, a16 fistp qword [es:bx]
    C 0x28, 0xFFFB, a16 fistp qword [es:bx]
    C 0x28, 0xFFFA, a16 fistp qword [es:bx]
    C 0x28, 0xFFF9, a16 fistp qword [es:bx]
    C 0x28, 0xFFF8, a16 fistp qword [es:bx]
    C 0x28, 0xFFFF, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFE, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFD, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFC, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFB, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFA, a16 fbstp tword [es:bx]
    C 0x28, 0xFFF9, a16 fbstp tword [es:bx]
    C 0x28, 0xFFF8, a16 fbstp tword [es:bx]
    C 0x28, 0xFFF7, a16 fbstp tword [es:bx]
    C 0x28, 0xFFF6, a16 fbstp tword [es:bx]
    C 0x28, 0xFFFF, a16 fnstcw word [es:bx]
    C 0x28, 0xFFFE, a16 fnstcw word [es:bx]
    C 0x28, 0xFFFF, a16 fnstsw word [es:bx]
    C 0x28, 0xFFFE, a16 fnstsw word [es:bx]
    C 0x28, 0xFFFF, a16 fld dword [es:bx]
    C 0x28, 0xFFFE, a16 fld dword [es:bx]
    C 0x28, 0xFFFD, a16 fld dword [es:bx]
    C 0x28, 0xFFFC, a16 fld dword [es:bx]
    C 0x28, 0xFFFF, a16 fld qword [es:bx]
    C 0x28, 0xFFFE, a16 fld qword [es:bx]
    C 0x28, 0xFFFD, a16 fld qword [es:bx]
    C 0x28, 0xFFFC, a16 fld qword [es:bx]
    C 0x28, 0xFFFB, a16 fld qword [es:bx]
    C 0x28, 0xFFFA, a16 fld qword [es:bx]
    C 0x28, 0xFFF9, a16 fld qword [es:bx]
    C 0x28, 0xFFF8, a16 fld qword [es:bx]
    C 0x28, 0xFFFF, a16 fld tword [es:bx]
    C 0x28, 0xFFFE, a16 fld tword [es:bx]
    C 0x28, 0xFFFD, a16 fld tword [es:bx]
    C 0x28, 0xFFFC, a16 fld tword [es:bx]
    C 0x28, 0xFFFB, a16 fld tword [es:bx]
    C 0x28, 0xFFFA, a16 fld tword [es:bx]
    C 0x28, 0xFFF9, a16 fld tword [es:bx]
    C 0x28, 0xFFF8, a16 fld tword [es:bx]
    C 0x28, 0xFFF7, a16 fld tword [es:bx]
    C 0x28, 0xFFF6, a16 fld tword [es:bx]
    C 0x28, 0xFFFF, a16 fild word [es:bx]
    C 0x28, 0xFFFE, a16 fild word [es:bx]
    C 0x28, 0xFFFF, a16 fild dword [es:bx]
    C 0x28, 0xFFFE, a16 fild dword [es:bx]
    C 0x28, 0xFFFD, a16 fild dword [es:bx]
    C 0x28, 0xFFFC, a16 fild dword [es:bx]
    C 0x28, 0xFFFF, a16 fild qword [es:bx]
    C 0x28, 0xFFFE, a16 fild qword [es:bx]
    C 0x28, 0xFFFD, a16 fild qword [es:bx]
    C 0x28, 0xFFFC, a16 fild qword [es:bx]
    C 0x28, 0xFFFB, a16 fild qword [es:bx]
    C 0x28, 0xFFFA, a16 fild qword [es:bx]
    C 0x28, 0xFFF9, a16 fild qword [es:bx]
    C 0x28, 0xFFF8, a16 fild qword [es:bx]
    C 0x28, 0xFFFF, a16 fbld tword [es:bx]
    C 0x28, 0xFFFE, a16 fbld tword [es:bx]
    C 0x28, 0xFFFD, a16 fbld tword [es:bx]
    C 0x28, 0xFFFC, a16 fbld tword [es:bx]
    C 0x28, 0xFFFB, a16 fbld tword [es:bx]
    C 0x28, 0xFFFA, a16 fbld tword [es:bx]
    C 0x28, 0xFFF9, a16 fbld tword [es:bx]
    C 0x28, 0xFFF8, a16 fbld tword [es:bx]
    C 0x28, 0xFFF7, a16 fbld tword [es:bx]
    C 0x28, 0xFFF6, a16 fbld tword [es:bx]
    C 0x28, 0xFFFF, a16 fldcw word [es:bx]
    C 0x28, 0xFFFE, a16 fldcw word [es:bx]
    C 0x28, 0xFFFF, a16 fadd dword [es:bx]
    C 0x28, 0xFFFE, a16 fadd dword [es:bx]
    C 0x28, 0xFFFD, a16 fadd dword [es:bx]
    C 0x28, 0xFFFC, a16 fadd dword [es:bx]
    C 0x28, 0xFFFF, a16 fmul qword [es:bx]
    C 0x28, 0xFFFE, a16 fmul qword [es:bx]
    C 0x28, 0xFFFD, a16 fmul qword [es:bx]
    C 0x28, 0xFFFC, a16 fmul qword [es:bx]
    C 0x28, 0xFFFB, a16 fmul qword [es:bx]
    C 0x28, 0xFFFA, a16 fmul qword [es:bx]
    C 0x28, 0xFFF9, a16 fmul qword [es:bx]
    C 0x28, 0xFFF8, a16 fmul qword [es:bx]
    C 0x28, 0xFFFF, a16 fiadd word [es:bx]
    C 0x28, 0xFFFE, a16 fiadd word [es:bx]
    C 0x28, 0xFFFF, a16 fidiv dword [es:bx]
    C 0x28, 0xFFFE, a16 fidiv dword [es:bx]
    C 0x28, 0xFFFD, a16 fidiv dword [es:bx]
    C 0x28, 0xFFFC, a16 fidiv dword [es:bx]
    C 0x28, 0xFFFF, a16 fnstenv [es:bx]
    C 0x28, 0xFFFE, a16 fnstenv [es:bx]
    C 0x28, 0xFFFC, a16 fnstenv [es:bx]
    C 0x28, 0xFFF8, a16 fnstenv [es:bx]
    C 0x28, 0xFFF3, a16 fnstenv [es:bx]
    C 0x28, 0xFFF1, a16 fnstenv [es:bx]
    C 0x28, 0xFFE5, a16 fnstenv [es:bx]
    C 0x28, 0xFFE4, a16 fnstenv [es:bx]
    C 0x28, 0xFFFF, a16 fldenv [es:bx]
    C 0x28, 0xFFFE, a16 fldenv [es:bx]
    C 0x28, 0xFFFC, a16 fldenv [es:bx]
    C 0x28, 0xFFF8, a16 fldenv [es:bx]
    C 0x28, 0xFFF3, a16 fldenv [es:bx]
    C 0x28, 0xFFF1, a16 fldenv [es:bx]
    C 0x28, 0xFFE5, a16 fldenv [es:bx]
    C 0x28, 0xFFE4, a16 fldenv [es:bx]
    C 0x28, 0xFFFF, a16 fnsave [es:bx]
    C 0x28, 0xFFFE, a16 fnsave [es:bx]
    C 0x28, 0xFFFC, a16 fnsave [es:bx]
    C 0x28, 0xFFF8, a16 fnsave [es:bx]
    C 0x28, 0xFFF3, a16 fnsave [es:bx]
    C 0x28, 0xFFC9, a16 fnsave [es:bx]
    C 0x28, 0xFF95, a16 fnsave [es:bx]
    C 0x28, 0xFF94, a16 fnsave [es:bx]
    C 0x28, 0xFFFF, a16 frstor [es:bx]
    C 0x28, 0xFFFE, a16 frstor [es:bx]
    C 0x28, 0xFFFC, a16 frstor [es:bx]
    C 0x28, 0xFFF8, a16 frstor [es:bx]
    C 0x28, 0xFFF3, a16 frstor [es:bx]
    C 0x28, 0xFFC9, a16 frstor [es:bx]
    C 0x28, 0xFF95, a16 frstor [es:bx]
    C 0x28, 0xFF94, a16 frstor [es:bx]
    C 0x28, 0xFFFF, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFFE, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFFC, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFF8, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFF3, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFF8, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFF3, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFF2, a16 o16 fnstenv [es:bx]
    C 0x28, 0xFFFF, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFFE, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFFC, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFF8, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFF3, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFF8, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFF3, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFF2, a16 o16 fldenv [es:bx]
    C 0x28, 0xFFFF, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFFE, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFFC, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFF8, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFF3, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFD0, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFA3, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFA2, a16 o16 fnsave [es:bx]
    C 0x28, 0xFFFF, a16 o16 frstor [es:bx]
    C 0x28, 0xFFFE, a16 o16 frstor [es:bx]
    C 0x28, 0xFFFC, a16 o16 frstor [es:bx]
    C 0x28, 0xFFF8, a16 o16 frstor [es:bx]
    C 0x28, 0xFFF3, a16 o16 frstor [es:bx]
    C 0x28, 0xFFD0, a16 o16 frstor [es:bx]
    C 0x28, 0xFFA3, a16 o16 frstor [es:bx]
    C 0x28, 0xFFA2, a16 o16 frstor [es:bx]

    mov al, 1
    out STATUS_PORT, al
    hlt
