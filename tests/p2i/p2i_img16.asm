; p2i_img16: the x87's images at 32-bit addresses beyond 64 KB with a 16-bit stack, and the reverse (ipdsz). The words demanded are ours; those of a
; real Intel processor (i5, /dev/kvm) differ in cases 1 2 3 4 5 6 7 8 9 a b c (hexadecimal): the i5 records its image pointers for an unmasked
; exception only.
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
; the x87's images at 32-bit addresses beyond 64 KB while the stack is a 16-bit one (and at 16-bit addresses with a 32-bit stack)
%define IMG 0x23000
%macro FILLI 1                              ; the image's place and the same offset cut to 16 bits
    mov edi, %1
    mov ecx, 32
    mov eax, 0xEEEEEEEE
    cld
    rep stosd
    mov edi, (%1) & 0xFFFF
    mov ecx, 32
    rep stosd
%endmacro
%macro SHOWI 2                              ; address, double words: the bits that a later processor writes like a 486
    mov esi, %1
    mov ecx, %2
%%l: lodsd
    out DATA_PORT, eax
    loop %%l
    mov esi, (%1) & 0xFFFF
    xor edx, edx
    mov ecx, 32
%%m: lodsd
    rol edx, 3
    xor edx, eax
    loop %%m
    mov eax, edx
    out DATA_PORT, eax
%endmacro
%macro SETF 0                               ; an unmasked exception, so that every processor records the pointers
    fninit
    fld1
    fldpi
    push dword 0x37B
    fldcw [ss:esp]
    pop eax
    fldz
    mov dword [ss:RESUME], %%n
%%i: fdiv dword [ds:0x22000]
%%n:
%endmacro
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF     ; 28: a 16-bit stack of flat data (B = 0, 4 GB)
    mov dword [CODE_BASE + gdt + 0x2C], 0x008F9300
    mov dword [0x22000], 0
    ; which addresses mod 64K are free: 3000h-3080h of the first 64 KB
%macro IC 3+                                ; stack: 28h or 10h, double words to show, the instruction
    BEGIN
    FILLI IMG
    SETF
    mov ax, %1
    mov ss, ax
%if %1 = 0x28
    mov esp, 0x8000
%else
    mov esp, 0x38000
%endif
    mov ebx, IMG
    TRY %3
    fninit
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x38000
    SHOWI IMG, %2
%endmacro
    IC 0x10, 7, fnstenv [ebx]
    IC 0x28, 7, fnstenv [ebx]
    IC 0x10, 4, o16 fnstenv [ebx]
    IC 0x28, 4, o16 fnstenv [ebx]
    IC 0x10, 27, fnsave [ebx]
    IC 0x28, 27, fnsave [ebx]
    IC 0x10, 24, o16 fnsave [ebx]
    IC 0x28, 24, o16 fnsave [ebx]
    ; back into the x87: an image with known pointers, loaded from a 32-bit address, then stored at the same place with the flat stack
%macro LC 3+                                ; stack, 0 environment or 1 whole state, the instruction
    BEGIN
    FILLI IMG
    fninit
    fld1
    fldl2t
    fldpi
%if %2
    fnsave [IMG]
%else
    fnstenv [IMG]
%endif
    mov dword [IMG + 12], 0x11223344
    mov dword [IMG + 16], 0x03550010
    mov dword [IMG + 20], 0x55667788
    mov dword [IMG + 24], 0x00000010
    mov dword [0x3000 + 12], 0x01020304
    mov dword [0x3000 + 16], 0x01110020
    mov dword [0x3000 + 20], 0x05060708
    mov dword [0x3000 + 24], 0x00000028
    fninit
    mov ax, %1
    mov ss, ax
%if %1 = 0x28
    mov esp, 0x8000
%else
    mov esp, 0x38000
%endif
    mov ebx, IMG
    TRY %3
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x38000
    fnsave [IMG]
    SHOWI IMG, 27
%endmacro
    LC 0x10, 0, fldenv [ebx]
    LC 0x28, 0, fldenv [ebx]
    LC 0x10, 1, frstor [ebx]
    LC 0x28, 1, frstor [ebx]
    ; the other instructions of several accesses with a 16-bit stack and an operand beyond 64 KB
%macro MC 2+                                ; stack, instruction; shows the registers and the operand
    BEGIN
    mov dword [0x23000], 0x00100020
    mov dword [0x23004], 0x00380010
    mov dword [0x23008], 0x00000010
    mov dword [0x3000], 0x00000030
    mov dword [0x3004], 0x00000010
    mov dword [0x3008], 0x00000010
    mov ax, %1
    mov ss, ax
%if %1 = 0x28
    mov esp, 0x8000
%else
    mov esp, 0x38000
%endif
    mov ebx, IMG
    mov ecx, 0x25
    mov edx, 0x26
    xor eax, eax
    TRY %2
    mov edi, eax
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x38000
    OUTR ecx
    OUTR edx
    OUTR ebx
    OUTR edi
    mov eax, [0x23000]
    out DATA_PORT, eax
    mov eax, [0x23004]
    out DATA_PORT, eax
    mov eax, [0x3000]
    out DATA_PORT, eax
    mov eax, [0x3004]
    out DATA_PORT, eax
    xor eax, eax
    mov es, ax
    mov fs, ax
    mov ax, 0x10
    mov es, ax
    mov ds, ax
%endmacro
    MC 0x10, {bound ecx, [ebx]}
    MC 0x28, {bound ecx, [ebx]}
    MC 0x28, {o16 bound cx, [ebx]}
    MC 0x10, {lfs ecx, [ebx]}
    MC 0x28, {lfs ecx, [ebx]}
    MC 0x28, {o16 lfs cx, [ebx]}
    MC 0x28, {les ecx, [ebx]}
    MC 0x28, {push dword [ebx]}
    MC 0x28, {pop dword [ebx]}
    MC 0x28, {sgdt [ebx]}
    MC 0x28, {sidt [ebx]}
    MC 0x28, {fild qword [ebx]}
    MC 0x28, {fistp qword [ebx]}
    MC 0x28, {fbstp tword [ebx]}
    MC 0x28, {fld tword [ebx]}
    MC 0x28, {fstp tword [ebx]}
    MC 0x28, {fst qword [ebx]}
    MC 0x28, {cmpxchg [ebx], ecx}
    MC 0x28, {xadd [ebx], ecx}
    MC 0x28, {bts dword [ebx], ecx}
    MC 0x28, {btr dword [ebx + 4], ecx}
    MC 0x28, {bt dword [ebx], edx}
    ; string instructions with 32-bit addresses
%macro SC 2+
    BEGIN
    mov esi, 0x23000
    mov edi, 0x24000
    mov ecx, 8
    mov eax, 0x01020304
.%[CASE]a:
    mov [esi + ecx * 4 - 4], eax
    mov [edi + ecx * 4 - 4], ecx
    mov [ecx * 4 + 0x3000 - 4], ecx
    mov dword [ecx * 4 + 0x4000 - 4], 0
    rol eax, 3
    loop .%[CASE]a
    mov ax, %1
    mov ss, ax
    mov esp, 0x8000
    mov ecx, 7
    cld
    TRY %2
    mov ebx, eax
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x38000
    OUTR ecx
    OUTR esi
    OUTR edi
    OUTR ebx
    mov esi, 0x24000
    mov ecx, 9
.%[CASE]b:
    lodsd
    out DATA_PORT, eax
    loop .%[CASE]b
    mov eax, [0x4000]
    out DATA_PORT, eax
%endmacro
    SC 0x28, rep movsd
    SC 0x28, rep movsb
    SC 0x28, rep stosd
    SC 0x28, rep lodsd
    SC 0x28, repne scasd
    SC 0x28, repe cmpsd

    mov al, 1
    out STATUS_PORT, al
    hlt
