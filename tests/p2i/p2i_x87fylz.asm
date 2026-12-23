; p2i_x87fylz: FYL2X and FYL2XP1 of a zero with an infinity or a denormal, FPREM of a pseudo-denormal with an infinity (D6, prempd). The words
; demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 3 3 3 (hexadecimal): FYL2XP1 of minus infinity with a denormal
; number: a real 80486 raises the denormal exception first (noted in the x87 emulator of Linux, whose author compared it with one), the i5 the invalid
; operation alone.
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
; FYL2X with ST(0) = 0 and ST(1) = infinity or a denormal, FYL2XP1 of minus infinity with a denormal, FPREM of a pseudo-denormal with an infinity
    jmp z_go
z_p0:  dt 0.0
z_m0:  dt -0.0
z_pi:  dw 0, 0, 0, 0x8000, 0x7FFF
z_mi:  dw 0, 0, 0, 0x8000, 0xFFFF
z_d:   dw 1, 0, 0, 0x0000, 0x0000
z_md:  dw 1, 0, 0, 0x0000, 0x8000
z_pd:  dw 1, 0, 0, 0x8000, 0x0000
z_1:   dt 1.0
z_m3:  dt -3.0
z_cw:  dw 0x037F, 0x037B, 0x037D, 0x037E, 0x0340
%macro Z 3                              ; ST(0), ST(1), instruction: SW:TW, ST(0) and ST(1) or what #MF does at the next WAIT
    fninit
    fldcw [CODE_BASE + z_cw + ebx * 2]
    fld tword [CODE_BASE + %2]
    fld tword [CODE_BASE + %1]
    %3
    fnsave [0x23000]
    mov eax, [0x23004]
    shl eax, 16
    mov ax, [0x23008]
    out DATA_PORT, eax
    mov eax, [0x23000 + 28 + 6]
    out DATA_PORT, eax
%endmacro
z_go:
    mov ebx, 0
z_l:
    BEGIN
    Z z_p0, z_pi, fyl2x
    Z z_m0, z_pi, fyl2x
    Z z_p0, z_mi, fyl2x
    Z z_m0, z_mi, fyl2x
    BEGIN
    Z z_p0, z_d, fyl2x
    Z z_p0, z_md, fyl2x
    Z z_p0, z_1, fyl2x
    Z z_p0, z_m3, fyl2x
    BEGIN
    Z z_mi, z_d, fyl2xp1
    Z z_mi, z_md, fyl2xp1
    Z z_mi, z_1, fyl2xp1
    BEGIN
    Z z_pd, z_pi, fprem
    Z z_pd, z_mi, fprem1
    Z z_d, z_pi, fprem
    inc ebx
    cmp ebx, 5
    jb near z_l
    fninit
    fldcw [CODE_BASE + z_cw + 2]
    BEGIN                               ; 21: the exception itself at the next WAIT, ZM unmasked
    fld tword [CODE_BASE + z_pi]
    fldz
    fyl2x
    mov eax, cr0
    or eax, 0x20
    mov cr0, eax
    TRY fwait
    fninit

    mov al, 1
    out STATUS_PORT, al
    hlt
