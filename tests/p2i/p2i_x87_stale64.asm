; p2i_x87_stale64: a fault on an m64 operand while FSIN or the like runs, then a handler whose first instruction is an x87 store (stale64: it waited
; for ever). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_xstale: the handler of an FLD m64's page fault begins with an x87 instruction, while two older x87 instructions are still in the FPU and in its queue.
; Words of a case, for each of three rounds: the status word, then the two numbers left (m32), what the handler's instruction stored (two double words)
BADQ equ 0x90000                        ; its page is not there
STO  equ 0x21000
OPA  equ 0x21040
    fninit
    mov dword [OPA], 0x3FC00000         ; 1.5
    mov dword [OPA + 4], 0x3F400000     ; 0.75
    mov dword [OPA + 8], 0x40490FDB     ; pi
    jmp xs_go
%macro XST 2+                           ; the number of older instructions, the handler's first instruction
    BEGIN
    mov word [CODE_BASE + idt + 8 * 14], %%h
    mov ebp, 3
%%round:
    mov dword [STO], 0x11111111
    mov dword [STO + 4], 0x22222222
    fninit
    fld dword [OPA]
    fld dword [OPA + 4]
    fld dword [OPA + 8]
    fld dword [OPA + 4]
    mov ebx, [OPA]
%if %1 >= 3
    fsin
%endif
    fsin
    fcos
    fld qword [BADQ]
    hlt
%%h:
    %2
    mov esp, 0x38000
    fnstsw ax
    movzx eax, ax
    OUTR eax
    fstp dword [STO + 8]
    fstp dword [STO + 12]
    mov eax, [STO + 8]
    OUTR eax
    mov eax, [STO + 12]
    OUTR eax
    mov eax, [STO]
    OUTR eax
    mov eax, [STO + 4]
    OUTR eax
    dec ebp
    jnz %%round
%endmacro
xs_go:
    XST 2, nop
    XST 2, fst dword [STO]
    XST 2, fstp dword [STO]
    XST 2, fistp dword [STO]
    XST 2, fst qword [STO]
    XST 2, fstp qword [STO]
    XST 2, fistp qword [STO]
    XST 2, fxch st1
    XST 2, faddp st1, st0
    XST 2, fmul st0, st2
    XST 2, fld st1
    XST 2, fld dword [OPA]
    XST 2, fmul qword [OPA]
    XST 3, nop
    XST 3, fst dword [STO]
    XST 3, fistp dword [STO]
    XST 3, fstp qword [STO]
    XST 3, fxch st1
    XST 3, faddp st1, st0
    XST 3, fild word [OPA + 2]
    mov word [CODE_BASE + idt + 8 * 14], 0
    fninit

    mov al, 1
    out STATUS_PORT, al
    hlt
