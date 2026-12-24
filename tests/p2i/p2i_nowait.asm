; p2i_nowait: CR0.NE = 0, an unmasked x87 error pending, then FLDCW, FLDENV, FRSTOR: interrupt 13 comes first (nowait). The words demanded are a real
; Intel processor's (i5, /dev/kvm).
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
; sx_h1: CR0.NE = 0, an unmasked zero divide pending, then each kind of x87 instruction: which ones wait. Without the board's logic: the bench's own interrupt (port E8h) comes 3000 clocks later as
; vector 75h, so that a frozen processor shows its return address; the real processor (KVM keeps NE = 1) takes #MF, vector 10h, at the same instruction.
; Words: the return address against the tested instruction (0 = it waits; its length or more = it ran, or it does not wait and the endless loop behind it was interrupted), the status word, the control word.
    jmp near body
align 16
VK   equ 0x2A000
VB   equ 0x2A004
DST  equ 0x2A100
IMG  equ 0x2A200
IDT2 equ 0x2B000
h_fp:
    push eax
    fnstsw [DST + 60]
    fnstcw [DST + 62]
    fnclex
    mov eax, [esp + 4]
    sub eax, [VB]
    cmp eax, 16                             ; (somewhere in the loop behind the instruction)
    jb .a
    mov eax, 0x100
.a: out DATA_PORT, eax
    mov eax, [DST + 60]
    out DATA_PORT, eax
    mov esp, 0x38000
    jmp dword [RESUME]
idt2d: dw 0x7F * 8 + 7
    dd IDT2
setg:
    mov [IDT2 + edi * 8], ax
    mov word [IDT2 + edi * 8 + 2], 8
    mov word [IDT2 + edi * 8 + 4], 0x8E00
    shr eax, 16
    mov [IDT2 + edi * 8 + 6], ax
    ret
c_f32: dd 0x40200000
c_cw:  dw 0x037F
c_env: dd 0xFFFF037F, 0xFFFF0000, 0xFFFFFFFF, 0, 0, 0, 0
       times 80 db 0
%macro T 1+
    BEGIN
    fninit
    fld1
    fldz
    fldcw [CODE_BASE + %%cw]
    mov dword [VB], %%x
    mov dword [RESUME], %%next
    call near arm
    sti
    fdivp st1, st0
    nop
%%x: %1
    jmp short $
%%cw: dw 0x037B
%%next:
    cli
%endmacro
arm: cmp dword [VK], 0
    jne .r
    mov eax, 0x75
    out 0xF4, eax
    mov eax, 3000
    out 0xEC, eax
    mov eax, 1
    out 0xE8, eax
.r: ret
body:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    mov esi, CODE_BASE + idt
    mov edi, IDT2
    mov ecx, 0x31 * 2
    rep movsd
    mov edi, 0x10
    mov eax, h_fp
    call near setg
    mov edi, 0x75
    mov eax, h_fp
    call near setg
    lidt [CODE_BASE + idt2d]
    xor ebx, ebx
    in eax, 0xFC
    cmp eax, 0xFFFFFFFF
    jne .o
    inc ebx
.o: mov [VK], ebx
    mov eax, cr0
    and eax, 0xFFFFFFD1
    or eax, 2
    mov cr0, eax
    T fwait
    T fld dword [CODE_BASE + c_f32]
    T fadd dword [CODE_BASE + c_f32]
    T fst dword [DST]
    T fadd st0, st0
    T fldcw [CODE_BASE + c_cw]
    T fldenv [CODE_BASE + c_env]
    T frstor [CODE_BASE + c_env]
    T o16 fldenv [CODE_BASE + c_env]
    T o16 frstor [CODE_BASE + c_env]

    mov al, 1
    out STATUS_PORT, al
    hlt
