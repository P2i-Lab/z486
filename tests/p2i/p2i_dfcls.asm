; p2i_dfcls: two instructions that fault one behind the other, with gates and tables that fault themselves: 150 chains at random (dfcls). The words
; demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 1 1 (hexadecimal): a vector beyond the IDT's limit whose place
; lies on an absent page: a page fault here, #GP there.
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
    jmp near body
NEXTA equ 0x2A000
SV_A  equ 0x2A004
SV_D  equ 0x2A008
IDTD  equ 0x2A010
CNT   equ 0x2A018
RETA  equ 0x2A01C
KSTK  equ 0x23000
GDT   equ 0x50F80
TSS   equ 0x54000
align 16
stubs:
%assign v 0
%rep 20
    align 16
%if (v != 8) && (v != 10) && (v != 11) && (v != 12) && (v != 13) && (v != 14) && (v != 17)
    push dword 0
%endif
    push dword v
    jmp near hcom
%assign v v + 1
%endrep
align 16
hcom:                                       ; vector, error code, EIP, CS, EFLAGS (ESP, SS, ES DS FS GS)
    mov [ss:SV_A], eax
    mov [ss:SV_D], edx
    mov eax, [esp]
    shl eax, 16
    or eax, 0xE0000000
    or eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 8]
    out DATA_PORT, eax
    movzx eax, word [esp + 12]
    out DATA_PORT, eax
    mov eax, [esp + 16]
    and eax, 0x00027700
    out DATA_PORT, eax
    lea eax, [esp + 20]
    out DATA_PORT, eax
    mov eax, [esp + 12]
    mov edx, [esp + 16]
    and eax, 3
    shr edx, 17
    and edx, 1
    or eax, edx
    jz .s
    movzx eax, word [esp + 24]
    shl eax, 20
    add eax, [esp + 20]
    or edx, edx
    jz .s
    add eax, [esp + 28]
    rol eax, 3
    add eax, [esp + 32]
    rol eax, 3
    add eax, [esp + 36]
    rol eax, 3
    add eax, [esp + 40]
.s: out DATA_PORT, eax
    mov eax, cr2
    and al, 0xF8
    out DATA_PORT, eax
    dec dword [ss:CNT]
    jz .res
    cmp dword [esp], 14
    jne .res
    mov eax, cr2
    cmp eax, 0x50000
    jb .res
    cmp eax, 0x58000
    jae .res
    mov edx, 0x50                           ; every page of the tables there: the instruction starts again
.p: or dword [ss:PTAB + edx * 4], 1
    inc edx
    cmp edx, 0x58
    jb .p
    mov eax, cr3
    mov cr3, eax
    mov eax, [ss:SV_A]
    mov edx, [ss:SV_D]
    add esp, 8
    iretd
.res:
    mov ax, 0x10
    mov ss, ax
    mov esp, KSTK
    mov ds, ax
    mov es, ax
    jmp dword [ss:NEXTA]
hnf: ud2
align 8
gn: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0x4      ; 08
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10
    DESC 0, 0x3FFFF, 0xF3, 0x4              ; 18 data up to 3FFFFh
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0x4      ; 20 code, level 3
    DESC 0, 0xFFFFF, 0x73, 0xC              ; 28 data, level 3, not present
    DESC 0, 0xFFFFF, 0x13, 0xC              ; 30 data, not present
    DESC 0, 0x00FFF, 0x93, 0x4              ; 38 data of 4 KB
    DESC 0, 0xFFFFF, 0x91, 0xC              ; 40 data, read only
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 48 data, level 3
    DESC TSS, 0x67, 0x89, 0x0               ; 50 TSS
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x1B, 0x4      ; 60 code, not present
    DESC CODE_BASE, 0x10, 0x9B, 0x4         ; 68 code of 17 bytes
    DESC CODE_BASE, 0x1DFFF, 0x9B, 0x4      ; 70 code up to 1DFFFh, level 0
    DESC CODE_BASE, 0x1DFFF, 0xFB, 0x4      ; 78 and level 3
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0x4      ; 80 as 08, on the next page
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 88 as 10
gne:
setup:                                      ; EDI = the IDT's base; everything right again
    pop dword [RETA]
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ebx, 0x50
.p: or dword [PTAB + ebx * 4], 1
    inc ebx
    cmp ebx, 0x58
    jb .p
    mov eax, cr3
    mov cr3, eax
    mov word [IDTD], 20 * 8 - 1
    mov [IDTD + 2], edi
    xor ecx, ecx
    mov eax, 0x00080000 + (stubs - $$)
.l: mov [edi + ecx * 8], eax
    mov dword [edi + ecx * 8 + 4], 0x0000EE00
    add eax, 16
    inc ecx
    cmp ecx, 20
    jb .l
    mov word [edi + 8 * 8 + 4], 0x8E00
    mov dword [TSS + 4], 0x55800
    mov dword [TSS + 8], 0x10
    mov dword [CNT], 5
    xor eax, eax
    mov cr2, eax
    BEGIN
    jmp dword [RETA]
regs: ; the registers of the first fault
    mov ax, 0x18
    mov fs, ax
    mov eax, 0x11223344
    mov ebx, 0x400
    mov ecx, 0x28
    mov edx, 1
    mov esi, 0x40000
    mov ebp, 0x30
    xor edi, edi
    ret
go0:
    mov [RETA], eax
    call near regs
    lidt [IDTD]
    push eax
    mov eax, cr3
    mov cr3, eax
    pop eax
    mov esp, 0x56800
    push dword 2
    popfd
    jmp dword [RETA]
go3:
    mov [RETA], eax
    call near regs
    lidt [IDTD]
    push eax
    mov eax, cr3
    mov cr3, eax
    mov ax, 0x4B
    mov ds, ax
    mov es, ax
    pop eax
    push dword 0x4B
    push dword 0x3A000
    push dword 2
    push dword 0x23
    push dword [ss:RETA]
    iretd
gov:
    mov [RETA], eax
    call near regs
    lidt [IDTD]
    push eax
    mov eax, cr3
    mov cr3, eax
    pop eax
    push dword 0x7000
    push dword 0x7000
    push dword 0x7000
    push dword 0x7000
    push dword 0x3000
    push dword 0x8000
    push dword 0x00023002
    push dword 0x1000
    push dword [RETA]
    iretd
done:
    pop dword [RETA]
    mov ebx, 0x50
.p: or dword [PTAB + ebx * 4], 1
    inc ebx
    cmp ebx, 0x58
    jb .p
    or dword [PTAB + 0x7F * 4], 1
    or dword [PTAB + 0x2E * 4], 1
    mov eax, cr3
    mov cr3, eax
    mov edi, CODE_BASE + idt
    mov word [IDTD], 0x30 * 8 - 1
    mov [IDTD + 2], edi
    lidt [IDTD]
    jmp dword [RETA]
body:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, KSTK
    mov esi, CODE_BASE + gn
    mov edi, GDT
    mov ecx, (gne - gn) / 4
    cld
    rep movsd
    mov word [IDTD], gne - gn - 1
    mov dword [IDTD + 2], GDT
    lgdt [IDTD]
    jmp 0x08:.r
.r: mov edi, TSS
    mov ecx, 26
    xor eax, eax
    rep stosd
    mov dword [TSS + 0x64], 0x00680000
    mov ax, 0x50
    ltr ax
    mov edi, PTAB
    mov ecx, 128
.u: or dword [edi], 4
    add edi, 4
    dec ecx
    jnz .u
    mov edi, cr3
    or dword [edi], 4
    mov dword [PTAB + 0x7F * 4], 0x7F006
    mov dword [PTAB + 0x2E * 4], 0x2E006
    mov dword [PTAB + 0x7D * 4], 0x7D005    ; read only, for level 0 as well
    mov eax, cr0
    or eax, 0x10000
    mov cr0, eax
    mov eax, cr3
    mov cr3, eax
    mov edi, 0x40000
    mov ecx, 0x40
    xor eax, eax
    rep stosd
    mov dword [0x40000 + 0x34], 1
    mov word [0x70100], 0                   ; BOUND's limits in V86 mode
    mov word [0x70102], 1
    fninit
    fld1

; 14 8: mov edx, [0x7D040]|add [0x7D040], eax|lea edx, [eax + ecx * 4]|lea edx, [eax + ecx * 4]|jmp near $$ + 0x10FF00, absent , gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N0
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 116], 0xE200
    mov eax, F0 - $$
    jmp near go0
F0:
    mov edx, [0x7D040]
    add [0x7D040], eax
    lea edx, [eax + ecx * 4]
    lea edx, [eax + ecx * 4]
    jmp near $$ + 0x10FF00
    nop
    jmp near hnf
N0:
; 14 8: mov edx, [0x7D040]|mov [esi + 0x20], eax|mov [0x7D040], eax|LM, absent , gates 14:80, limit 103, SS0 10
    mov dword [NEXTA], N1
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 114], 0x80
    mov word [IDTD], 103
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp1
    mov eax, F1 - $$
    jmp near go0
cp1:
    pushad
    mov esi, CODE_BASE + (B1 - $$)
    mov edi, 0x2E000 - (E1 - B1) + 0
    mov ecx, E1 - B1 + 16
    cld
    rep movsb
    popad
    ret
F1:
    jmp dword 0x70:0x1E000 - (E1 - B1) + 0
B1:
    mov edx, [0x7D040]
    mov [esi + 0x20], eax
    mov [0x7D040], eax
E1:
    times 16 nop
    nop
    jmp near hnf
    align 4
N1:
; 14 8: mov edx, [0x7D040]|nop|mov [0x7F000], eax|lea edx, [eax + ecx * 4]|LX, absent 51, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N2
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 114], 0x80
    mov word [0x52fa8 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp2
    mov eax, F2 - $$
    jmp near go0
cp2:
    pushad
    mov esi, CODE_BASE + (B2 - $$)
    mov edi, 0x2E000 - (E2 - B2) + 1
    mov ecx, E2 - B2 + 16
    cld
    rep movsb
    popad
    ret
F2:
    jmp dword 0x70:0x1E000 - (E2 - B2) + 1
B2:
    mov edx, [0x7D040]
    nop
    mov [0x7F000], eax
    lea edx, [eax + ecx * 4]
    mov ebp, 0x12345678
E2:
    times 16 nop
    nop
    jmp near hnf
    align 4
N2:
; 14 8: test eax, eax|mov [0x7D040], eax|mov ebp, eax|inc ebp|div dword [esi + 0x30 + 4], absent , gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N3
    mov edi, 0x52f88
    call near setup
    mov dword [0x52f88 + 112], 0
    mov dword [0x52f88 + 116], 0
    mov eax, F3 - $$
    jmp near go0
F3:
    test eax, eax
    mov [0x7D040], eax
    mov ebp, eax
    inc ebp
    div dword [esi + 0x30 + 4]
    nop
    jmp near hnf
N3:
; 14 8: fld dword [0x7F000]|test eax, eax|lea edx, [eax + ecx * 4]|LM, absent , gates 14:10, limit 159, SS0 10
    mov dword [NEXTA], N4
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 114], 0x10
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp4
    mov eax, F4 - $$
    jmp near go0
cp4:
    pushad
    mov esi, CODE_BASE + (B4 - $$)
    mov edi, 0x2E000 - (E4 - B4) + 0
    mov ecx, E4 - B4 + 16
    cld
    rep movsb
    popad
    ret
F4:
    jmp dword 0x70:0x1E000 - (E4 - B4) + 0
B4:
    fld dword [0x7F000]
    test eax, eax
    lea edx, [eax + ecx * 4]
E4:
    times 16 nop
    nop
    jmp near hnf
    align 4
N4:
; 14 8: test eax, eax|mov [0x7F000], eax|mov [esi + 0x20], eax|mov ecx, [esi + 0x30]|LM, absent 53, gates 10:8np, limit 159, SS0 10
    mov dword [NEXTA], N5
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 84], 0x6E00
    and dword [PTAB + 0x53 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp5
    mov eax, F5 - $$
    jmp near go0
cp5:
    pushad
    mov esi, CODE_BASE + (B5 - $$)
    mov edi, 0x2E000 - (E5 - B5) + 0
    mov ecx, E5 - B5 + 16
    cld
    rep movsb
    popad
    ret
F5:
    jmp dword 0x70:0x1E000 - (E5 - B5) + 0
B5:
    test eax, eax
    mov [0x7F000], eax
    mov [esi + 0x20], eax
    mov ecx, [esi + 0x30]
E5:
    times 16 nop
    nop
    jmp near hnf
    align 4
N5:
; 14 8: mov edx, [0x7D040]|mov ebp, eax|mov dword [0x7F000], 7|LX, absent , gates 14:10, limit 159, SS0 10
    mov dword [NEXTA], N6
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 114], 0x10
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp6
    mov eax, F6 - $$
    jmp near go0
cp6:
    pushad
    mov esi, CODE_BASE + (B6 - $$)
    mov edi, 0x2E000 - (E6 - B6) + 2
    mov ecx, E6 - B6 + 16
    cld
    rep movsb
    popad
    ret
F6:
    jmp dword 0x70:0x1E000 - (E6 - B6) + 2
B6:
    mov edx, [0x7D040]
    mov ebp, eax
    mov dword [0x7F000], 7
    mov ebp, 0x12345678
E6:
    times 16 nop
    nop
    jmp near hnf
    align 4
N6:
; 14 8: fst dword [0x7D040]|jmp near $$ + 0x1E000, absent 53, gates 14:8np, limit 159, SS0 10
    mov dword [NEXTA], N7
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 116], 0x6E00
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F7 - $$
    jmp near go0
F7:
    fst dword [0x7D040]
    jmp near $$ + 0x1E000
    nop
    jmp near hnf
N7:
; 14 8: mov [0x7D040], eax|shl edx, 1|lea edx, [eax + ecx * 4]|add [fs:esi - 2], eax, absent , gates 14:10, limit 159, SS0 10
    mov dword [NEXTA], N8
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x0
    mov word [0x52f90 + 114], 0x10
    mov eax, F8 - $$
    jmp near go0
F8:
    mov [0x7D040], eax
    shl edx, 1
    lea edx, [eax + ecx * 4]
    add [fs:esi - 2], eax
    nop
    jmp near hnf
N8:
; 14 8: lea edx, [eax + ecx * 4]|xchg [0x7D040], eax|test eax, eax|ud2, absent , gates 14:8np, limit 159, SS0 10
    mov dword [NEXTA], N9
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 116], 0x6E00
    mov eax, F9 - $$
    jmp near go0
F9:
    lea edx, [eax + ecx * 4]
    xchg [0x7D040], eax
    test eax, eax
    ud2
    nop
    jmp near hnf
N9:
; 14 8: mov edx, [0x7D040]|fld dword [0x7F000]|shl edx, 1|inc ebp|jmp 0x400:0, absent , gates , limit 111, SS0 10
    mov dword [NEXTA], N10
    mov edi, 0x52fc0
    call near setup
    mov word [IDTD], 111
    mov eax, F10 - $$
    jmp near go0
F10:
    mov edx, [0x7D040]
    fld dword [0x7F000]
    shl edx, 1
    inc ebp
    jmp 0x400:0
    nop
    jmp near hnf
N10:
; 14 8: mov edx, [0x7D040]|add [0x7D040], eax|shl edx, 1|PG, absent , gates 12:68 14:60, limit 159, SS0 10
    mov dword [NEXTA], N11
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 98], 0x68
    mov word [0x52f88 + 114], 0x60
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp11
    mov dword [PTAB + 0x2E * 4], 0x2E006
    mov eax, cr3
    mov cr3, eax
    mov eax, F11 - $$
    jmp near go0
cp11:
    pushad
    mov esi, CODE_BASE + (B11 - $$)
    mov edi, 0x2E000 - (E11 - B11) + 0
    mov ecx, E11 - B11 + 16
    cld
    rep movsb
    popad
    ret
F11:
    jmp dword 0x70:0x1E000 - (E11 - B11) + 0
B11:
    mov edx, [0x7D040]
    add [0x7D040], eax
    shl edx, 1
E11:
    times 16 nop
    nop
    jmp near hnf
    align 4
N11:
; 14 8: mov edx, [0x7D040]|inc dword [0x7D040]|jmp near $$ + 0x10FF00, absent , gates 14:10, limit 159, SS0 10
    mov dword [NEXTA], N12
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x10
    mov eax, F12 - $$
    jmp near go0
F12:
    mov edx, [0x7D040]
    inc dword [0x7D040]
    jmp near $$ + 0x10FF00
    nop
    jmp near hnf
N12:
; 14: mov edx, [0x7D040]|mov [0x7CFFE], eax|LX, absent , gates 13:80, limit 159, SS0 10
    mov dword [NEXTA], N13
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 106], 0x80
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp13
    mov eax, F13 - $$
    jmp near go0
cp13:
    pushad
    mov esi, CODE_BASE + (B13 - $$)
    mov edi, 0x2E000 - (E13 - B13) + 2
    mov ecx, E13 - B13 + 16
    cld
    rep movsb
    popad
    ret
F13:
    jmp dword 0x70:0x1E000 - (E13 - B13) + 2
B13:
    mov edx, [0x7D040]
    mov [0x7CFFE], eax
    mov ebp, 0x12345678
E13:
    times 16 nop
    nop
    jmp near hnf
    align 4
N13:
; 14: mov edx, [0x7D040]|pop dword [0x7D040]|mov [esi + 0x20], eax|div edi, absent 52, gates , limit 159, SS0 10
    mov dword [NEXTA], N14
    mov edi, 0x52ff8
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F14 - $$
    jmp near go0
F14:
    mov edx, [0x7D040]
    pop dword [0x7D040]
    mov [esi + 0x20], eax
    div edi
    nop
    jmp near hnf
N14:
; 14: mov [0x7D040], eax|LX, absent 51, gates 11:400, limit 159, SS0 10
    mov dword [NEXTA], N15
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 90], 0x80
    mov word [0x52f90 + 90], 0x400
    and dword [PTAB + 0x51 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp15
    mov eax, F15 - $$
    jmp near go0
cp15:
    pushad
    mov esi, CODE_BASE + (B15 - $$)
    mov edi, 0x2E000 - (E15 - B15) + 2
    mov ecx, E15 - B15 + 16
    cld
    rep movsb
    popad
    ret
F15:
    jmp dword 0x70:0x1E000 - (E15 - B15) + 2
B15:
    mov [0x7D040], eax
    mov ebp, 0x12345678
E15:
    times 16 nop
    nop
    jmp near hnf
    align 4
N15:
; 14 8: fld dword [0x7F000]|aam 0, absent , gates , limit 79, SS0 10
    mov dword [NEXTA], N16
    mov edi, 0x52f90
    call near setup
    mov word [IDTD], 79
    mov eax, F16 - $$
    jmp near go0
F16:
    fld dword [0x7F000]
    aam 0
    nop
    jmp near hnf
N16:
; 14: mov edx, [0x7D040]|shl edx, 1|fst dword [0x7D040]|mov [fs:esi], eax, absent 52, gates 13:10, limit 159, SS0 10
    mov dword [NEXTA], N17
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 106], 0x10
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F17 - $$
    jmp near go0
F17:
    mov edx, [0x7D040]
    shl edx, 1
    fst dword [0x7D040]
    mov [fs:esi], eax
    nop
    jmp near hnf
N17:
; 14: mov [0x7D040], eax|shl edx, 1|LX, absent 52, gates 11:8np, limit 159, SS0 10
    mov dword [NEXTA], N18
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 92], 0x6E00
    and dword [PTAB + 0x52 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp18
    mov eax, F18 - $$
    jmp near go0
cp18:
    pushad
    mov esi, CODE_BASE + (B18 - $$)
    mov edi, 0x2E000 - (E18 - B18) + 3
    mov ecx, E18 - B18 + 16
    cld
    rep movsb
    popad
    ret
F18:
    jmp dword 0x70:0x1E000 - (E18 - B18) + 3
B18:
    mov [0x7D040], eax
    shl edx, 1
    mov ebp, 0x12345678
E18:
    times 16 nop
    nop
    jmp near hnf
    align 4
N18:
; 14: mov edx, [0x7D040]|pop dword [0x7D040]|add [fs:esi - 2], eax, absent 52, gates , limit 159, SS0 10
    mov dword [NEXTA], N19
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F19 - $$
    jmp near go0
F19:
    mov edx, [0x7D040]
    pop dword [0x7D040]
    add [fs:esi - 2], eax
    nop
    jmp near hnf
N19:
; 14: inc ebp|fld dword [0x7F000]|shl edx, 1|mov ebp, eax|PG, absent 52, gates , limit 159, SS0 10
    mov dword [NEXTA], N20
    mov edi, 0x52f98
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp20
    mov dword [PTAB + 0x2E * 4], 0x2E006
    mov eax, cr3
    mov cr3, eax
    mov eax, F20 - $$
    jmp near go0
cp20:
    pushad
    mov esi, CODE_BASE + (B20 - $$)
    mov edi, 0x2E000 - (E20 - B20) + 0
    mov ecx, E20 - B20 + 16
    cld
    rep movsb
    popad
    ret
F20:
    jmp dword 0x70:0x1E000 - (E20 - B20) + 0
B20:
    inc ebp
    fld dword [0x7F000]
    shl edx, 1
    mov ebp, eax
E20:
    times 16 nop
    nop
    jmp near hnf
    align 4
N20:
; 14: mov edx, [0x7D040]|inc dword [0x7D040]|mov [esi + 0x20], eax|int3, absent 52, gates , limit 159, SS0 10
    mov dword [NEXTA], N21
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F21 - $$
    jmp near go0
F21:
    mov edx, [0x7D040]
    inc dword [0x7D040]
    mov [esi + 0x20], eax
    int3
    nop
    jmp near hnf
N21:
; 14: mov edx, [0x7D040]|add [0x7D040], eax|LM, absent , gates 12:8, limit 159, SS0 10
    mov dword [NEXTA], N22
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 100], 0xEF00
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp22
    mov eax, F22 - $$
    jmp near go0
cp22:
    pushad
    mov esi, CODE_BASE + (B22 - $$)
    mov edi, 0x2E000 - (E22 - B22) + 0
    mov ecx, E22 - B22 + 16
    cld
    rep movsb
    popad
    ret
F22:
    jmp dword 0x70:0x1E000 - (E22 - B22) + 0
B22:
    mov edx, [0x7D040]
    add [0x7D040], eax
E22:
    times 16 nop
    nop
    jmp near hnf
    align 4
N22:
; 14: mov [0x7D040], ax|jmp 0x400:0, absent 51 52, gates 13:80, limit 159, SS0 10
    mov dword [NEXTA], N23
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 106], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F23 - $$
    jmp near go0
F23:
    mov [0x7D040], ax
    jmp 0x400:0
    nop
    jmp near hnf
N23:
; 14: add edx, [0x7F000]|LM, absent 52, gates , limit 159, SS0 10
    mov dword [NEXTA], N24
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp24
    mov eax, F24 - $$
    jmp near go0
cp24:
    pushad
    mov esi, CODE_BASE + (B24 - $$)
    mov edi, 0x2E000 - (E24 - B24) + 0
    mov ecx, E24 - B24 + 16
    cld
    rep movsb
    popad
    ret
F24:
    jmp dword 0x70:0x1E000 - (E24 - B24) + 0
B24:
    add edx, [0x7F000]
E24:
    times 16 nop
    nop
    jmp near hnf
    align 4
N24:
; 14 8: mov edx, [0x7D040]|test eax, eax|inc dword [0x7D040]|jmp near $$ + 0x10FF00, absent 51, gates 12:10 14:8np 13:80, limit 159, SS0 10
    mov dword [NEXTA], N25
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 98], 0x10
    mov word [0x52f90 + 116], 0x6E00
    mov word [0x52f90 + 106], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F25 - $$
    jmp near go0
F25:
    mov edx, [0x7D040]
    test eax, eax
    inc dword [0x7D040]
    jmp near $$ + 0x10FF00
    nop
    jmp near hnf
N25:
; 14: mov edx, [0x7D040]|fld dword [0x7F000]|inc ebp|mov ecx, [esi + 0x30]|div dword [esi + 0x30 + 4], absent , gates 10:60 14:8, limit 159, SS0 10
    mov dword [NEXTA], N26
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 82], 0x60
    mov word [0x52fb8 + 116], 0xEF00
    mov eax, F26 - $$
    jmp near go0
F26:
    mov edx, [0x7D040]
    fld dword [0x7F000]
    inc ebp
    mov ecx, [esi + 0x30]
    div dword [esi + 0x30 + 4]
    nop
    jmp near hnf
N26:
; 14: mov edx, [0x7D040]|mov [esi + 0x20], eax|mov dword [0x7F000], 7|LM, absent 52, gates , limit 159, SS0 10
    mov dword [NEXTA], N27
    mov edi, 0x52fc0
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp27
    mov eax, F27 - $$
    jmp near go0
cp27:
    pushad
    mov esi, CODE_BASE + (B27 - $$)
    mov edi, 0x2E000 - (E27 - B27) + 0
    mov ecx, E27 - B27 + 16
    cld
    rep movsb
    popad
    ret
F27:
    jmp dword 0x70:0x1E000 - (E27 - B27) + 0
B27:
    mov edx, [0x7D040]
    mov [esi + 0x20], eax
    mov dword [0x7F000], 7
E27:
    times 16 nop
    nop
    jmp near hnf
    align 4
N27:
; 14 8: mov edx, [0x7D040]|mov [esi + 0x20], eax|mov [0x7EFFE], eax|aam 0, absent 51, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N28
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F28 - $$
    jmp near go0
F28:
    mov edx, [0x7D040]
    mov [esi + 0x20], eax
    mov [0x7EFFE], eax
    aam 0
    nop
    jmp near hnf
N28:
; 14: xchg [0x7D040], eax|ud2, absent 52, gates 14:8 12:8np, limit 159, SS0 10
    mov dword [NEXTA], N29
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 116], 0xEF00
    mov word [0x52f90 + 100], 0x6E00
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F29 - $$
    jmp near go0
F29:
    xchg [0x7D040], eax
    ud2
    nop
    jmp near hnf
N29:
; 14 8: mov edx, [0x7D040]|mov ebp, eax|xchg [0x7D040], eax|lea edx, [eax + ecx * 4]|test eax, eax|jmp near $$ + 0x1E000, absent , gates 10:bad, limit 103, SS0 10
    mov dword [NEXTA], N30
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 84], 0xE200
    mov word [IDTD], 103
    mov eax, F30 - $$
    jmp near go0
F30:
    mov edx, [0x7D040]
    mov ebp, eax
    xchg [0x7D040], eax
    lea edx, [eax + ecx * 4]
    test eax, eax
    jmp near $$ + 0x1E000
    nop
    jmp near hnf
N30:
; 14 8: mov edx, [0x7D040]|mov eax, [0x7F000]|LM, absent 53, gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N31
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0
    mov dword [0x52f90 + 116], 0
    mov word [0x52f90 + 116], 0xE200
    and dword [PTAB + 0x53 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp31
    mov eax, F31 - $$
    jmp near go0
cp31:
    pushad
    mov esi, CODE_BASE + (B31 - $$)
    mov edi, 0x2E000 - (E31 - B31) + 0
    mov ecx, E31 - B31 + 16
    cld
    rep movsb
    popad
    ret
F31:
    jmp dword 0x70:0x1E000 - (E31 - B31) + 0
B31:
    mov edx, [0x7D040]
    mov eax, [0x7F000]
E31:
    times 16 nop
    nop
    jmp near hnf
    align 4
N31:
; 14 8: add [0x7D040], eax|LX, absent , gates 14:10, limit 159, SS0 10
    mov dword [NEXTA], N32
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 114], 0x10
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp32
    mov eax, F32 - $$
    jmp near go0
cp32:
    pushad
    mov esi, CODE_BASE + (B32 - $$)
    mov edi, 0x2E000 - (E32 - B32) + 4
    mov ecx, E32 - B32 + 16
    cld
    rep movsb
    popad
    ret
F32:
    jmp dword 0x70:0x1E000 - (E32 - B32) + 4
B32:
    add [0x7D040], eax
    mov ebp, 0x12345678
E32:
    times 16 nop
    nop
    jmp near hnf
    align 4
N32:
; 14: mov edx, [0x7D040]|mov eax, [0x7F000]|mov ecx, [fs:esi], absent 52, gates 14:8, limit 159, SS0 10
    mov dword [NEXTA], N33
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 116], 0xEF00
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F33 - $$
    jmp near go0
F33:
    mov edx, [0x7D040]
    mov eax, [0x7F000]
    mov ecx, [fs:esi]
    nop
    jmp near hnf
N33:
; 14 8: mov edx, [0x7D040]|fst qword [0x7F000]|test eax, eax|PG, absent , gates 14:8np 13:80, limit 159, SS0 10
    mov dword [NEXTA], N34
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 116], 0x6E00
    mov word [0x52fb8 + 106], 0x80
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp34
    mov dword [PTAB + 0x2E * 4], 0x2E006
    mov eax, cr3
    mov cr3, eax
    mov eax, F34 - $$
    jmp near go0
cp34:
    pushad
    mov esi, CODE_BASE + (B34 - $$)
    mov edi, 0x2E000 - (E34 - B34) + 0
    mov ecx, E34 - B34 + 16
    cld
    rep movsb
    popad
    ret
F34:
    jmp dword 0x70:0x1E000 - (E34 - B34) + 0
B34:
    mov edx, [0x7D040]
    fst qword [0x7F000]
    test eax, eax
E34:
    times 16 nop
    nop
    jmp near hnf
    align 4
N34:
; 14 8: mov [0x7CFFE], eax|jmp near $$ + 0x10FF00, absent 51, gates 14:bad 13:80, limit 159, SS0 10
    mov dword [NEXTA], N35
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 116], 0xE200
    mov word [0x52ff8 + 106], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F35 - $$
    jmp near go0
F35:
    mov [0x7CFFE], eax
    jmp near $$ + 0x10FF00
    nop
    jmp near hnf
N35:
; 14 8: mov edx, [0x7D040]|pop dword [0x7D040]|mov [0x7F000], eax, absent 51, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N36
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 114], 0x68
    mov word [0x52fc0 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F36 - $$
    jmp near go0
F36:
    mov edx, [0x7D040]
    pop dword [0x7D040]
    mov [0x7F000], eax
    nop
    jmp near hnf
N36:
; 14 8: lea edx, [eax + ecx * 4]|mov eax, [0x7F000]|jmp near $$ + 0x10FF00, absent 51, gates 13:80 12:8np, limit 79, SS0 10
    mov dword [NEXTA], N37
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 106], 0x80
    mov word [0x52f90 + 100], 0x6E00
    mov word [IDTD], 79
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F37 - $$
    jmp near go0
F37:
    lea edx, [eax + ecx * 4]
    mov eax, [0x7F000]
    jmp near $$ + 0x10FF00
    nop
    jmp near hnf
N37:
; 14 8: mov edx, [0x7D040]|xchg [0x7D040], eax|jmp near $$ + 0x10FF00, absent 51 53, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N38
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F38 - $$
    jmp near go0
F38:
    mov edx, [0x7D040]
    xchg [0x7D040], eax
    jmp near $$ + 0x10FF00
    nop
    jmp near hnf
N38:
; 14 8: mov edx, [0x7D040]|nop|mov [0x7EFFE], eax|int3, absent 51 53, gates 14:80, limit 79, SS0 10
    mov dword [NEXTA], N39
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x80
    mov word [IDTD], 79
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F39 - $$
    jmp near go0
F39:
    mov edx, [0x7D040]
    nop
    mov [0x7EFFE], eax
    int3
    nop
    jmp near hnf
N39:
; 14 8: mov [esi + 0x20], eax|mov [0x7F000], eax|nop|mov ebp, eax|fld dword [fs:esi], absent , gates 14:bad, limit 103, SS0 10
    mov dword [NEXTA], N40
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0
    mov dword [0x52f90 + 116], 0
    mov word [IDTD], 103
    mov eax, F40 - $$
    jmp near go0
F40:
    mov [esi + 0x20], eax
    mov [0x7F000], eax
    nop
    mov ebp, eax
    fld dword [fs:esi]
    nop
    jmp near hnf
N40:
; 14 8: mov edx, [0x7D040]|mov [esi + 0x20], eax|mov [0x7F000], eax|LM, absent 51, gates 14:80, limit 111, SS0 10
    mov dword [NEXTA], N41
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 114], 0x80
    mov word [IDTD], 111
    and dword [PTAB + 0x51 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp41
    mov eax, F41 - $$
    jmp near go0
cp41:
    pushad
    mov esi, CODE_BASE + (B41 - $$)
    mov edi, 0x2E000 - (E41 - B41) + 0
    mov ecx, E41 - B41 + 16
    cld
    rep movsb
    popad
    ret
F41:
    jmp dword 0x70:0x1E000 - (E41 - B41) + 0
B41:
    mov edx, [0x7D040]
    mov [esi + 0x20], eax
    mov [0x7F000], eax
E41:
    times 16 nop
    nop
    jmp near hnf
    align 4
N41:
; 14 8: nop|mov [0x7F000], ds|add [fs:esi - 2], eax, absent 51 53, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N42
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F42 - $$
    jmp near go0
F42:
    nop
    mov [0x7F000], ds
    add [fs:esi - 2], eax
    nop
    jmp near hnf
N42:
; 14 8: mov edx, [0x7D040]|mov ecx, [esi + 0x30]|fst dword [0x7D040]|lea edx, [eax + ecx * 4]|jmp 0x400:0, absent 52, gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N43
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 114], 0x0
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F43 - $$
    jmp near go0
F43:
    mov edx, [0x7D040]
    mov ecx, [esi + 0x30]
    fst dword [0x7D040]
    lea edx, [eax + ecx * 4]
    jmp 0x400:0
    nop
    jmp near hnf
N43:
; 14: mov edx, [0x7D040]|mov [0x7F000], eax|mov [esi + 0x20], eax|nop|mov ss, bx, absent 52, gates , limit 159, SS0 10
    mov dword [NEXTA], N44
    mov edi, 0x52f98
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F44 - $$
    jmp near go0
F44:
    mov edx, [0x7D040]
    mov [0x7F000], eax
    mov [esi + 0x20], eax
    nop
    mov ss, bx
    nop
    jmp near hnf
N44:
; 14 8: mov byte [0x7D044], 5|mov [esi + 0x20], eax|ud2, absent 51 52, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N45
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F45 - $$
    jmp near go0
F45:
    mov byte [0x7D044], 5
    mov [esi + 0x20], eax
    ud2
    nop
    jmp near hnf
N45:
; 14 8: fst dword [0x7D040]|LX, absent , gates 10:68, limit 103, SS0 10
    mov dword [NEXTA], N46
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 82], 0x68
    mov word [IDTD], 103
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp46
    mov eax, F46 - $$
    jmp near go0
cp46:
    pushad
    mov esi, CODE_BASE + (B46 - $$)
    mov edi, 0x2E000 - (E46 - B46) + 1
    mov ecx, E46 - B46 + 16
    cld
    rep movsb
    popad
    ret
F46:
    jmp dword 0x70:0x1E000 - (E46 - B46) + 1
B46:
    fst dword [0x7D040]
    mov ebp, 0x12345678
E46:
    times 16 nop
    nop
    jmp near hnf
    align 4
N46:
; 14 8: mov edx, [0x7D040]|mov [0x7D040], eax|mov ds, bx, absent 53, gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N47
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 114], 0x0
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F47 - $$
    jmp near go0
F47:
    mov edx, [0x7D040]
    mov [0x7D040], eax
    mov ds, bx
    nop
    jmp near hnf
N47:
; 14 8: mov edx, [0x7D040]|mov byte [0x7D044], 5|int3, absent , gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N48
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x80
    mov dword [0x52f90 + 112], 0
    mov dword [0x52f90 + 116], 0
    mov eax, F48 - $$
    jmp near go0
F48:
    mov edx, [0x7D040]
    mov byte [0x7D044], 5
    int3
    nop
    jmp near hnf
N48:
; 14 8: mov edx, [0x7D040]|pop dword [0x7D040]|add [fs:esi - 2], eax, absent 53, gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N49
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x0
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F49 - $$
    jmp near go0
F49:
    mov edx, [0x7D040]
    pop dword [0x7D040]
    add [fs:esi - 2], eax
    nop
    jmp near hnf
N49:
; 14 8: mov edx, [0x7D040]|xchg [0x7D040], eax|test eax, eax|mov ds, bx, absent 51, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N50
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 114], 0x80
    mov word [0x52fc0 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F50 - $$
    jmp near go0
F50:
    mov edx, [0x7D040]
    xchg [0x7D040], eax
    test eax, eax
    mov ds, bx
    nop
    jmp near hnf
N50:
; 14 8: lea edx, [eax + ecx * 4]|fst dword [0x7D040]|aam 0, absent , gates 14:10, limit 159, SS0 10
    mov dword [NEXTA], N51
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 114], 0x10
    mov eax, F51 - $$
    jmp near go0
F51:
    lea edx, [eax + ecx * 4]
    fst dword [0x7D040]
    aam 0
    nop
    jmp near hnf
N51:
; 14 8: mov edx, [0x7D040]|mov eax, [0x7F000]|mov ecx, [esi + 0x30]|jmp near $$ + 0x1E000, absent , gates 14:0 12:0, limit 159, SS0 10
    mov dword [NEXTA], N52
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 114], 0x10
    mov word [0x52f88 + 114], 0x0
    mov word [0x52f88 + 98], 0x0
    mov eax, F52 - $$
    jmp near go0
F52:
    mov edx, [0x7D040]
    mov eax, [0x7F000]
    mov ecx, [esi + 0x30]
    jmp near $$ + 0x1E000
    nop
    jmp near hnf
N52:
; 14 8: inc ebp|mov [0x7EFFE], eax|fld dword [fs:esi], absent 51, gates 13:68 14:80, limit 159, SS0 10
    mov dword [NEXTA], N53
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 106], 0x80
    mov word [0x52ff8 + 114], 0x80
    mov word [0x52ff8 + 106], 0x68
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F53 - $$
    jmp near go0
F53:
    inc ebp
    mov [0x7EFFE], eax
    fld dword [fs:esi]
    nop
    jmp near hnf
N53:
; 14 8: mov eax, [0x7F000]|ud2, absent , gates , limit 103, SS0 10
    mov dword [NEXTA], N54
    mov edi, 0x52f98
    call near setup
    mov word [IDTD], 103
    mov eax, F54 - $$
    jmp near go0
F54:
    mov eax, [0x7F000]
    ud2
    nop
    jmp near hnf
N54:
; 14 8: mov edx, [0x7D040]|inc ebp|mov [0x7D040], ax|mov ecx, [esi + 0x30]|LX, absent 51, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N55
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp55
    mov eax, F55 - $$
    jmp near go0
cp55:
    pushad
    mov esi, CODE_BASE + (B55 - $$)
    mov edi, 0x2E000 - (E55 - B55) + 1
    mov ecx, E55 - B55 + 16
    cld
    rep movsb
    popad
    ret
F55:
    jmp dword 0x70:0x1E000 - (E55 - B55) + 1
B55:
    mov edx, [0x7D040]
    inc ebp
    mov [0x7D040], ax
    mov ecx, [esi + 0x30]
    mov ebp, 0x12345678
E55:
    times 16 nop
    nop
    jmp near hnf
    align 4
N55:
; 14 8: mov edx, [0x7D040]|fst qword [0x7F000]|mov [esi + 0x20], eax|mov [0x7F000], eax, absent , gates 13:8np 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N56
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 108], 0x6E00
    mov word [0x52f90 + 116], 0xE200
    mov eax, F56 - $$
    jmp near go0
F56:
    mov edx, [0x7D040]
    fst qword [0x7F000]
    mov [esi + 0x20], eax
    mov [0x7F000], eax
    nop
    jmp near hnf
N56:
; 14 8: mov edx, [0x7D040]|xchg [0x7D040], eax|LX, absent 53, gates 14:68, limit 159, SS0 10
    mov dword [NEXTA], N57
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 114], 0x68
    and dword [PTAB + 0x53 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp57
    mov eax, F57 - $$
    jmp near go0
cp57:
    pushad
    mov esi, CODE_BASE + (B57 - $$)
    mov edi, 0x2E000 - (E57 - B57) + 1
    mov ecx, E57 - B57 + 16
    cld
    rep movsb
    popad
    ret
F57:
    jmp dword 0x70:0x1E000 - (E57 - B57) + 1
B57:
    mov edx, [0x7D040]
    xchg [0x7D040], eax
    mov ebp, 0x12345678
E57:
    times 16 nop
    nop
    jmp near hnf
    align 4
N57:
; 14 8: mov edx, [0x7D040]|lea edx, [eax + ecx * 4]|fld dword [0x7F000]|mov ecx, [esi + 0x30]|mov ecx, [esi + 0x30]|LX, absent , gates 14:68, limit 159, SS0 10
    mov dword [NEXTA], N58
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 114], 0x68
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp58
    mov eax, F58 - $$
    jmp near go0
cp58:
    pushad
    mov esi, CODE_BASE + (B58 - $$)
    mov edi, 0x2E000 - (E58 - B58) + 1
    mov ecx, E58 - B58 + 16
    cld
    rep movsb
    popad
    ret
F58:
    jmp dword 0x70:0x1E000 - (E58 - B58) + 1
B58:
    mov edx, [0x7D040]
    lea edx, [eax + ecx * 4]
    fld dword [0x7F000]
    mov ecx, [esi + 0x30]
    mov ecx, [esi + 0x30]
    mov ebp, 0x12345678
E58:
    times 16 nop
    nop
    jmp near hnf
    align 4
N58:
; 14 8: mov edx, [0x7D040]|fst dword [0x7D040]|lea edx, [eax + ecx * 4]|aam 0, absent , gates 12:80 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N59
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 98], 0x80
    mov dword [0x52fb8 + 112], 0
    mov dword [0x52fb8 + 116], 0
    mov eax, F59 - $$
    jmp near go0
F59:
    mov edx, [0x7D040]
    fst dword [0x7D040]
    lea edx, [eax + ecx * 4]
    aam 0
    nop
    jmp near hnf
N59:
; 14 8: mov edx, [0x7D040]|mov eax, [0x7F000]|inc ebp|mov ds, bx, absent 53, gates 13:68, limit 159, SS0 10
    mov dword [NEXTA], N60
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 106], 0x68
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F60 - $$
    jmp near go0
F60:
    mov edx, [0x7D040]
    mov eax, [0x7F000]
    inc ebp
    mov ds, bx
    nop
    jmp near hnf
N60:
; 14 8: add edx, [0x7F000]|nop|LM, absent , gates , limit 111, SS0 10
    mov dword [NEXTA], N61
    mov edi, 0x52f90
    call near setup
    mov word [IDTD], 111
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp61
    mov eax, F61 - $$
    jmp near go0
cp61:
    pushad
    mov esi, CODE_BASE + (B61 - $$)
    mov edi, 0x2E000 - (E61 - B61) + 0
    mov ecx, E61 - B61 + 16
    cld
    rep movsb
    popad
    ret
F61:
    jmp dword 0x70:0x1E000 - (E61 - B61) + 0
B61:
    add edx, [0x7F000]
    nop
E61:
    times 16 nop
    nop
    jmp near hnf
    align 4
N61:
; 14 8: mov edx, [0x7D040]|mov ebp, eax|fst qword [0x7F000]|shl edx, 1|mov [esi + 0x20], eax|aam 0, absent , gates 14:8np, limit 159, SS0 10
    mov dword [NEXTA], N62
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 116], 0x6E00
    mov eax, F62 - $$
    jmp near go0
F62:
    mov edx, [0x7D040]
    mov ebp, eax
    fst qword [0x7F000]
    shl edx, 1
    mov [esi + 0x20], eax
    aam 0
    nop
    jmp near hnf
N62:
; 14 8: mov edx, [0x7D040]|mov byte [0x7D044], 5|shl edx, 1|mov eax, [0x7F000], absent 52, gates 14:68 12:10, limit 159, SS0 10
    mov dword [NEXTA], N63
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 114], 0x68
    mov word [0x52fc0 + 98], 0x10
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F63 - $$
    jmp near go0
F63:
    mov edx, [0x7D040]
    mov byte [0x7D044], 5
    shl edx, 1
    mov eax, [0x7F000]
    nop
    jmp near hnf
N63:
; 14 8: mov edx, [0x7D040]|mov ebp, eax|mov [0x7F000], eax|mov ss, bx, absent 51, gates 14:0 13:80, limit 159, SS0 10
    mov dword [NEXTA], N64
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 114], 0x0
    mov word [0x52f98 + 106], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F64 - $$
    jmp near go0
F64:
    mov edx, [0x7D040]
    mov ebp, eax
    mov [0x7F000], eax
    mov ss, bx
    nop
    jmp near hnf
N64:
; 14 8: mov edx, [0x7D040]|add edx, [0x7F000]|jmp near $$ + 0x1E000, absent 53, gates 14:bad 11:68, limit 159, SS0 10
    mov dword [NEXTA], N65
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0
    mov dword [0x52f90 + 116], 0
    mov word [0x52f90 + 90], 0x68
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F65 - $$
    jmp near go0
F65:
    mov edx, [0x7D040]
    add edx, [0x7F000]
    jmp near $$ + 0x1E000
    nop
    jmp near hnf
N65:
; 14 8: mov edx, [0x7D040]|mov [0x7CFFE], eax|lea edx, [eax + ecx * 4]|test eax, eax|int 0x55, absent 51, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N66
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 114], 0x80
    mov word [0x52f88 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F66 - $$
    jmp near go0
F66:
    mov edx, [0x7D040]
    mov [0x7CFFE], eax
    lea edx, [eax + ecx * 4]
    test eax, eax
    int 0x55
    nop
    jmp near hnf
N66:
; 14 8: xchg [0x7D040], eax|mov [0x7F000], eax, absent 53, gates , limit 159, SS0 10
    mov dword [NEXTA], N67
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F67 - $$
    jmp near go0
F67:
    xchg [0x7D040], eax
    mov [0x7F000], eax
    nop
    jmp near hnf
N67:
; 14 8: mov edx, [0x7D040]|mov [0x7F000], eax|LM, absent , gates , limit 111, SS0 10
    mov dword [NEXTA], N68
    mov edi, 0x52f90
    call near setup
    mov word [IDTD], 111
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp68
    mov eax, F68 - $$
    jmp near go0
cp68:
    pushad
    mov esi, CODE_BASE + (B68 - $$)
    mov edi, 0x2E000 - (E68 - B68) + 0
    mov ecx, E68 - B68 + 16
    cld
    rep movsb
    popad
    ret
F68:
    jmp dword 0x70:0x1E000 - (E68 - B68) + 0
B68:
    mov edx, [0x7D040]
    mov [0x7F000], eax
E68:
    times 16 nop
    nop
    jmp near hnf
    align 4
N68:
; 14 8: pop dword [0x7D040]|div dword [esi + 0x30 + 4], absent 51, gates 14:80 13:68, limit 159, SS0 10
    mov dword [NEXTA], N69
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 114], 0x60
    mov word [0x52f98 + 114], 0x80
    mov word [0x52f98 + 106], 0x68
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F69 - $$
    jmp near go0
F69:
    pop dword [0x7D040]
    div dword [esi + 0x30 + 4]
    nop
    jmp near hnf
N69:
; 14 8: fld dword [0x7F000]|nop|mov ss, bx, absent , gates 14:60 10:80, limit 159, SS0 10
    mov dword [NEXTA], N70
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x60
    mov word [0x52f90 + 82], 0x80
    mov eax, F70 - $$
    jmp near go0
F70:
    fld dword [0x7F000]
    nop
    mov ss, bx
    nop
    jmp near hnf
N70:
; 14 8: mov ebp, eax|mov dword [0x7F000], 7|mov [0x7F000], eax, absent , gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N71
    mov edi, 0x52ff8
    call near setup
    mov dword [0x52ff8 + 112], 0
    mov dword [0x52ff8 + 116], 0
    mov eax, F71 - $$
    jmp near go0
F71:
    mov ebp, eax
    mov dword [0x7F000], 7
    mov [0x7F000], eax
    nop
    jmp near hnf
N71:
; 14 8: mov edx, [0x7D040]|mov eax, [0x7F000]|jmp 0x400:0, absent , gates 11:8np 10:400, limit 103, SS0 10
    mov dword [NEXTA], N72
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 92], 0x6E00
    mov word [0x52fb8 + 82], 0x400
    mov word [IDTD], 103
    mov eax, F72 - $$
    jmp near go0
F72:
    mov edx, [0x7D040]
    mov eax, [0x7F000]
    jmp 0x400:0
    nop
    jmp near hnf
N72:
; 14 8: pop dword [0x7D040]|lea edx, [eax + ecx * 4]|lea edx, [eax + ecx * 4]|LM, absent , gates 10:8, limit 103, SS0 10
    mov dword [NEXTA], N73
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 84], 0xEF00
    mov word [IDTD], 103
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp73
    mov eax, F73 - $$
    jmp near go0
cp73:
    pushad
    mov esi, CODE_BASE + (B73 - $$)
    mov edi, 0x2E000 - (E73 - B73) + 0
    mov ecx, E73 - B73 + 16
    cld
    rep movsb
    popad
    ret
F73:
    jmp dword 0x70:0x1E000 - (E73 - B73) + 0
B73:
    pop dword [0x7D040]
    lea edx, [eax + ecx * 4]
    lea edx, [eax + ecx * 4]
E73:
    times 16 nop
    nop
    jmp near hnf
    align 4
N73:
; 14 8: mov edx, [0x7D040]|lea edx, [eax + ecx * 4]|inc dword [0x7D040]|PG, absent 53, gates 14:400, limit 159, SS0 10
    mov dword [NEXTA], N74
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 114], 0x400
    and dword [PTAB + 0x53 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp74
    mov dword [PTAB + 0x2E * 4], 0x2E006
    mov eax, cr3
    mov cr3, eax
    mov eax, F74 - $$
    jmp near go0
cp74:
    pushad
    mov esi, CODE_BASE + (B74 - $$)
    mov edi, 0x2E000 - (E74 - B74) + 0
    mov ecx, E74 - B74 + 16
    cld
    rep movsb
    popad
    ret
F74:
    jmp dword 0x70:0x1E000 - (E74 - B74) + 0
B74:
    mov edx, [0x7D040]
    lea edx, [eax + ecx * 4]
    inc dword [0x7D040]
E74:
    times 16 nop
    nop
    jmp near hnf
    align 4
N74:
; 14 8: mov edx, [0x7D040]|pop dword [0x7D040]|shl edx, 1|mov ecx, [esi + 0x30]|ud2, absent 51, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N75
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x80
    mov word [0x52f90 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F75 - $$
    jmp near go0
F75:
    mov edx, [0x7D040]
    pop dword [0x7D040]
    shl edx, 1
    mov ecx, [esi + 0x30]
    ud2
    nop
    jmp near hnf
N75:
; 14 8: mov edx, [0x7D040]|fst dword [0x7D040]|ud2, absent , gates 14:60, limit 159, SS0 10
    mov dword [NEXTA], N76
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x60
    mov eax, F76 - $$
    jmp near go0
F76:
    mov edx, [0x7D040]
    fst dword [0x7D040]
    ud2
    nop
    jmp near hnf
N76:
; 14 8: mov edx, [0x7D040]|pop dword [0x7D040]|push dword [fs:esi], absent , gates 12:400 14:68, limit 159, SS0 10
    mov dword [NEXTA], N77
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 98], 0x400
    mov word [0x52f90 + 114], 0x68
    mov eax, F77 - $$
    jmp near go0
F77:
    mov edx, [0x7D040]
    pop dword [0x7D040]
    push dword [fs:esi]
    nop
    jmp near hnf
N77:
; 14 8: mov edx, [0x7D040]|mov [0x7D040], ax|LX, absent 53, gates , limit 103, SS0 10
    mov dword [NEXTA], N78
    mov edi, 0x52fa8
    call near setup
    mov word [IDTD], 103
    and dword [PTAB + 0x53 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp78
    mov eax, F78 - $$
    jmp near go0
cp78:
    pushad
    mov esi, CODE_BASE + (B78 - $$)
    mov edi, 0x2E000 - (E78 - B78) + 2
    mov ecx, E78 - B78 + 16
    cld
    rep movsb
    popad
    ret
F78:
    jmp dword 0x70:0x1E000 - (E78 - B78) + 2
B78:
    mov edx, [0x7D040]
    mov [0x7D040], ax
    mov ebp, 0x12345678
E78:
    times 16 nop
    nop
    jmp near hnf
    align 4
N78:
; 14 8: mov edx, [0x7D040]|xchg [0x7D040], eax|inc ebp|jmp near $$ + 0x10FF00, absent 53, gates 14:10, limit 159, SS0 10
    mov dword [NEXTA], N79
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x10
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F79 - $$
    jmp near go0
F79:
    mov edx, [0x7D040]
    xchg [0x7D040], eax
    inc ebp
    jmp near $$ + 0x10FF00
    nop
    jmp near hnf
N79:
; 14 8: shl edx, 1|fld dword [0x7F000]|shl edx, 1|LM, absent 53, gates , limit 159, SS0 10
    mov dword [NEXTA], N80
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp80
    mov eax, F80 - $$
    jmp near go0
cp80:
    pushad
    mov esi, CODE_BASE + (B80 - $$)
    mov edi, 0x2E000 - (E80 - B80) + 0
    mov ecx, E80 - B80 + 16
    cld
    rep movsb
    popad
    ret
F80:
    jmp dword 0x70:0x1E000 - (E80 - B80) + 0
B80:
    shl edx, 1
    fld dword [0x7F000]
    shl edx, 1
E80:
    times 16 nop
    nop
    jmp near hnf
    align 4
N80:
; 14 8: mov edx, [0x7D040]|mov [esi + 0x20], eax|mov [0x7CFFE], eax|mov [esi + 0x20], eax|test eax, eax|int3, absent 51, gates 13:80 14:60, limit 159, SS0 10
    mov dword [NEXTA], N81
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 106], 0x0
    mov word [0x52f90 + 114], 0x60
    mov word [0x52f90 + 106], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F81 - $$
    jmp near go0
F81:
    mov edx, [0x7D040]
    mov [esi + 0x20], eax
    mov [0x7CFFE], eax
    mov [esi + 0x20], eax
    test eax, eax
    int3
    nop
    jmp near hnf
N81:
; 14 8: mov edx, [0x7D040]|fst qword [0x7F000]|mov ecx, [esi + 0x30]|int 0x55, absent , gates 10:8np, limit 111, SS0 10
    mov dword [NEXTA], N82
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 84], 0x6E00
    mov word [IDTD], 111
    mov eax, F82 - $$
    jmp near go0
F82:
    mov edx, [0x7D040]
    fst qword [0x7F000]
    mov ecx, [esi + 0x30]
    int 0x55
    nop
    jmp near hnf
N82:
; 14 8: mov edx, [0x7D040]|add [0x7D040], eax|div dword [esi + 0x30 + 4], absent 53, gates 14:8 12:8np, limit 159, SS0 10
    mov dword [NEXTA], N83
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 116], 0xEF00
    mov word [0x52f90 + 100], 0x6E00
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F83 - $$
    jmp near go0
F83:
    mov edx, [0x7D040]
    add [0x7D040], eax
    div dword [esi + 0x30 + 4]
    nop
    jmp near hnf
N83:
; 14: mov edx, [0x7D040]|mov [esi + 0x20], eax|fld dword [0x7F000]|inc ebp|nop|LX, absent , gates 14:8 10:bad, limit 159, SS0 10
    mov dword [NEXTA], N84
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 116], 0xEF00
    mov word [0x52ff8 + 84], 0xE200
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp84
    mov eax, F84 - $$
    jmp near go0
cp84:
    pushad
    mov esi, CODE_BASE + (B84 - $$)
    mov edi, 0x2E000 - (E84 - B84) + 1
    mov ecx, E84 - B84 + 16
    cld
    rep movsb
    popad
    ret
F84:
    jmp dword 0x70:0x1E000 - (E84 - B84) + 1
B84:
    mov edx, [0x7D040]
    mov [esi + 0x20], eax
    fld dword [0x7F000]
    inc ebp
    nop
    mov ebp, 0x12345678
E84:
    times 16 nop
    nop
    jmp near hnf
    align 4
N84:
; 14 8: mov edx, [0x7D040]|shl edx, 1|mov [0x7D040], eax|inc ebp|int3, absent , gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N85
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x0
    mov eax, F85 - $$
    jmp near go0
F85:
    mov edx, [0x7D040]
    shl edx, 1
    mov [0x7D040], eax
    inc ebp
    int3
    nop
    jmp near hnf
N85:
; 14: mov edx, [0x7D040]|mov [0x7EFFE], eax|jmp near $$ + 0x1E000, absent 52, gates , limit 159, SS0 10
    mov dword [NEXTA], N86
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F86 - $$
    jmp near go0
F86:
    mov edx, [0x7D040]
    mov [0x7EFFE], eax
    jmp near $$ + 0x1E000
    nop
    jmp near hnf
N86:
; 14 8: mov edx, [0x7D040]|mov [0x7D040], eax|push dword [fs:esi], absent 53, gates , limit 159, SS0 10
    mov dword [NEXTA], N87
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F87 - $$
    jmp near go0
F87:
    mov edx, [0x7D040]
    mov [0x7D040], eax
    push dword [fs:esi]
    nop
    jmp near hnf
N87:
; 14 8: mov edx, [0x7D040]|mov [0x7EFFE], eax|jmp 0x400:0, absent , gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N88
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x400
    mov word [0x52f90 + 114], 0x0
    mov eax, F88 - $$
    jmp near go0
F88:
    mov edx, [0x7D040]
    mov [0x7EFFE], eax
    jmp 0x400:0
    nop
    jmp near hnf
N88:
; 14 8: mov edx, [0x7D040]|mov eax, [0x7F000]|LX, absent 51, gates 12:68 14:80, limit 159, SS0 10
    mov dword [NEXTA], N89
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 98], 0x68
    mov word [0x52ff8 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp89
    mov eax, F89 - $$
    jmp near go0
cp89:
    pushad
    mov esi, CODE_BASE + (B89 - $$)
    mov edi, 0x2E000 - (E89 - B89) + 3
    mov ecx, E89 - B89 + 16
    cld
    rep movsb
    popad
    ret
F89:
    jmp dword 0x70:0x1E000 - (E89 - B89) + 3
B89:
    mov edx, [0x7D040]
    mov eax, [0x7F000]
    mov ebp, 0x12345678
E89:
    times 16 nop
    nop
    jmp near hnf
    align 4
N89:
; 14 8: fst dword [0x7D040]|mov [esi + 0x20], eax|int3, absent 51, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N90
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F90 - $$
    jmp near go0
F90:
    fst dword [0x7D040]
    mov [esi + 0x20], eax
    int3
    nop
    jmp near hnf
N90:
; 14 8: fld dword [0x7F000]|jmp near $$ + 0x1E000, absent , gates 14:60, limit 159, SS0 10
    mov dword [NEXTA], N91
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 114], 0x60
    mov eax, F91 - $$
    jmp near go0
F91:
    fld dword [0x7F000]
    jmp near $$ + 0x1E000
    nop
    jmp near hnf
N91:
; 14 8: mov edx, [0x7D040]|fst dword [0x7D040]|LM, absent 53, gates 14:8, limit 159, SS0 10
    mov dword [NEXTA], N92
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 116], 0xEF00
    and dword [PTAB + 0x53 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp92
    mov eax, F92 - $$
    jmp near go0
cp92:
    pushad
    mov esi, CODE_BASE + (B92 - $$)
    mov edi, 0x2E000 - (E92 - B92) + 0
    mov ecx, E92 - B92 + 16
    cld
    rep movsb
    popad
    ret
F92:
    jmp dword 0x70:0x1E000 - (E92 - B92) + 0
B92:
    mov edx, [0x7D040]
    fst dword [0x7D040]
E92:
    times 16 nop
    nop
    jmp near hnf
    align 4
N92:
; 14 8: mov [0x7CFFE], eax|div edi, absent 53, gates 14:60, limit 159, SS0 10
    mov dword [NEXTA], N93
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x60
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F93 - $$
    jmp near go0
F93:
    mov [0x7CFFE], eax
    div edi
    nop
    jmp near hnf
N93:
; 14 8: mov edx, [0x7D040]|mov [esi + 0x20], eax|mov [0x7F000], eax|nop|nop|mov [0x7F000], eax, absent , gates 14:10, limit 159, SS0 10
    mov dword [NEXTA], N94
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x10
    mov eax, F94 - $$
    jmp near go0
F94:
    mov edx, [0x7D040]
    mov [esi + 0x20], eax
    mov [0x7F000], eax
    nop
    nop
    mov [0x7F000], eax
    nop
    jmp near hnf
N94:
; 14 8: mov dword [0x7F000], 7|PG, absent , gates 14:60, limit 159, SS0 10
    mov dword [NEXTA], N95
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 114], 0x60
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp95
    mov dword [PTAB + 0x2E * 4], 0x2E006
    mov eax, cr3
    mov cr3, eax
    mov eax, F95 - $$
    jmp near go0
cp95:
    pushad
    mov esi, CODE_BASE + (B95 - $$)
    mov edi, 0x2E000 - (E95 - B95) + 0
    mov ecx, E95 - B95 + 16
    cld
    rep movsb
    popad
    ret
F95:
    jmp dword 0x70:0x1E000 - (E95 - B95) + 0
B95:
    mov dword [0x7F000], 7
E95:
    times 16 nop
    nop
    jmp near hnf
    align 4
N95:
; 14 8: fld dword [0x7F000]|ud2, absent 51, gates 13:bad 14:80, limit 159, SS0 10
    mov dword [NEXTA], N96
    mov edi, 0x52fc0
    call near setup
    mov dword [0x52fc0 + 104], 0
    mov dword [0x52fc0 + 108], 0
    mov word [0x52fc0 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F96 - $$
    jmp near go0
F96:
    fld dword [0x7F000]
    ud2
    nop
    jmp near hnf
N96:
; 14 8: mov edx, [0x7D040]|mov eax, [0x7F000]|int 0x55, absent 53, gates , limit 159, SS0 10
    mov dword [NEXTA], N97
    mov edi, 0x52f98
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F97 - $$
    jmp near go0
F97:
    mov edx, [0x7D040]
    mov eax, [0x7F000]
    int 0x55
    nop
    jmp near hnf
N97:
; 14 8: mov edx, [0x7D040]|mov ebp, eax|inc dword [0x7D040]|div edi, absent , gates 14:bad 10:bad, limit 159, SS0 10
    mov dword [NEXTA], N98
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 116], 0xE200
    mov dword [0x52ff8 + 80], 0
    mov dword [0x52ff8 + 84], 0
    mov eax, F98 - $$
    jmp near go0
F98:
    mov edx, [0x7D040]
    mov ebp, eax
    inc dword [0x7D040]
    div edi
    nop
    jmp near hnf
N98:
; 14 8: mov ebp, eax|mov [0x7D040], eax|LM, absent , gates 14:60, limit 159, SS0 10
    mov dword [NEXTA], N99
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x60
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp99
    mov eax, F99 - $$
    jmp near go0
cp99:
    pushad
    mov esi, CODE_BASE + (B99 - $$)
    mov edi, 0x2E000 - (E99 - B99) + 0
    mov ecx, E99 - B99 + 16
    cld
    rep movsb
    popad
    ret
F99:
    jmp dword 0x70:0x1E000 - (E99 - B99) + 0
B99:
    mov ebp, eax
    mov [0x7D040], eax
E99:
    times 16 nop
    nop
    jmp near hnf
    align 4
N99:
; 14 8: mov edx, [0x7D040]|mov [0x7D040], eax|mov [esi + 0x20], eax|mov [esi + 0x20], eax|push dword [fs:esi], absent , gates 14:60, limit 159, SS0 10
    mov dword [NEXTA], N100
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 114], 0x60
    mov eax, F100 - $$
    jmp near go0
F100:
    mov edx, [0x7D040]
    mov [0x7D040], eax
    mov [esi + 0x20], eax
    mov [esi + 0x20], eax
    push dword [fs:esi]
    nop
    jmp near hnf
N100:
; 14 8: mov edx, [0x7D040]|inc dword [0x7D040]|LM, absent , gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N101
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x0
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp101
    mov eax, F101 - $$
    jmp near go0
cp101:
    pushad
    mov esi, CODE_BASE + (B101 - $$)
    mov edi, 0x2E000 - (E101 - B101) + 0
    mov ecx, E101 - B101 + 16
    cld
    rep movsb
    popad
    ret
F101:
    jmp dword 0x70:0x1E000 - (E101 - B101) + 0
B101:
    mov edx, [0x7D040]
    inc dword [0x7D040]
E101:
    times 16 nop
    nop
    jmp near hnf
    align 4
N101:
; 14 8: mov edx, [0x7D040]|mov ebp, eax|mov [0x7F000], ds|inc ebp|jmp near $$ + 0x10FF00, absent 51, gates 12:0 14:80, limit 159, SS0 10
    mov dword [NEXTA], N102
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 98], 0x0
    mov word [0x52f88 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F102 - $$
    jmp near go0
F102:
    mov edx, [0x7D040]
    mov ebp, eax
    mov [0x7F000], ds
    inc ebp
    jmp near $$ + 0x10FF00
    nop
    jmp near hnf
N102:
; 14 8: mov [0x7D040], eax|add [fs:esi - 2], eax, absent , gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N103
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 114], 0x0
    mov eax, F103 - $$
    jmp near go0
F103:
    mov [0x7D040], eax
    add [fs:esi - 2], eax
    nop
    jmp near hnf
N103:
; 14 8: mov edx, [0x7D040]|mov [0x7CFFE], eax|test eax, eax|LX, absent 51, gates 12:60 14:80, limit 159, SS0 10
    mov dword [NEXTA], N104
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 98], 0x60
    mov word [0x52f90 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp104
    mov eax, F104 - $$
    jmp near go0
cp104:
    pushad
    mov esi, CODE_BASE + (B104 - $$)
    mov edi, 0x2E000 - (E104 - B104) + 3
    mov ecx, E104 - B104 + 16
    cld
    rep movsb
    popad
    ret
F104:
    jmp dword 0x70:0x1E000 - (E104 - B104) + 3
B104:
    mov edx, [0x7D040]
    mov [0x7CFFE], eax
    test eax, eax
    mov ebp, 0x12345678
E104:
    times 16 nop
    nop
    jmp near hnf
    align 4
N104:
; 14 8: mov edx, [0x7D040]|mov [esi + 0x20], eax|add [0x7D040], eax|inc ebp|mov ecx, [esi + 0x30]|mov ecx, [fs:esi], absent , gates 14:60, limit 159, SS0 10
    mov dword [NEXTA], N105
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 114], 0x60
    mov eax, F105 - $$
    jmp near go0
F105:
    mov edx, [0x7D040]
    mov [esi + 0x20], eax
    add [0x7D040], eax
    inc ebp
    mov ecx, [esi + 0x30]
    mov ecx, [fs:esi]
    nop
    jmp near hnf
N105:
; 14 8: mov [0x7F000], eax|inc ebp|inc ebp|div edi, absent 52, gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N106
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 116], 0xE200
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F106 - $$
    jmp near go0
F106:
    mov [0x7F000], eax
    inc ebp
    inc ebp
    div edi
    nop
    jmp near hnf
N106:
; 14 8: nop|mov [0x7F000], eax|mov ecx, [esi + 0x30]|nop|mov ds, bx, absent , gates 13:bad, limit 103, SS0 10
    mov dword [NEXTA], N107
    mov edi, 0x52f88
    call near setup
    mov dword [0x52f88 + 104], 0
    mov dword [0x52f88 + 108], 0
    mov word [IDTD], 103
    mov eax, F107 - $$
    jmp near go0
F107:
    nop
    mov [0x7F000], eax
    mov ecx, [esi + 0x30]
    nop
    mov ds, bx
    nop
    jmp near hnf
N107:
; 14 8: lea edx, [eax + ecx * 4]|fst qword [0x7F000]|ud2, absent , gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N108
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 116], 0xE200
    mov eax, F108 - $$
    jmp near go0
F108:
    lea edx, [eax + ecx * 4]
    fst qword [0x7F000]
    ud2
    nop
    jmp near hnf
N108:
; 14: mov [0x7D040], eax|div dword [esi + 0x30 + 4], absent 52, gates , limit 159, SS0 10
    mov dword [NEXTA], N109
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F109 - $$
    jmp near go0
F109:
    mov [0x7D040], eax
    div dword [esi + 0x30 + 4]
    nop
    jmp near hnf
N109:
; 14 8: mov edx, [0x7D040]|shl edx, 1|mov [0x7F000], ds|mov ebp, eax|inc ebp|fld dword [fs:esi], absent , gates 14:8, limit 111, SS0 10
    mov dword [NEXTA], N110
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 116], 0xEF00
    mov word [IDTD], 111
    mov eax, F110 - $$
    jmp near go0
F110:
    mov edx, [0x7D040]
    shl edx, 1
    mov [0x7F000], ds
    mov ebp, eax
    inc ebp
    fld dword [fs:esi]
    nop
    jmp near hnf
N110:
; 14 8: mov [esi + 0x20], eax|mov [0x7D040], eax|mov ebp, eax|lea edx, [eax + ecx * 4]|jmp near $$ + 0x10FF00, absent , gates 11:8np 14:0, limit 159, SS0 10
    mov dword [NEXTA], N111
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 92], 0x6E00
    mov word [0x52f88 + 114], 0x68
    mov word [0x52f88 + 114], 0x0
    mov eax, F111 - $$
    jmp near go0
F111:
    mov [esi + 0x20], eax
    mov [0x7D040], eax
    mov ebp, eax
    lea edx, [eax + ecx * 4]
    jmp near $$ + 0x10FF00
    nop
    jmp near hnf
N111:
; 14 8: fst dword [0x7D040]|inc ebp|mov ebp, eax|LM, absent 51, gates 14:bad 12:8, limit 159, SS0 10
    mov dword [NEXTA], N112
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 114], 0x80
    mov dword [0x52fa8 + 112], 0
    mov dword [0x52fa8 + 116], 0
    mov word [0x52fa8 + 100], 0xEF00
    and dword [PTAB + 0x51 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp112
    mov eax, F112 - $$
    jmp near go0
cp112:
    pushad
    mov esi, CODE_BASE + (B112 - $$)
    mov edi, 0x2E000 - (E112 - B112) + 0
    mov ecx, E112 - B112 + 16
    cld
    rep movsb
    popad
    ret
F112:
    jmp dword 0x70:0x1E000 - (E112 - B112) + 0
B112:
    fst dword [0x7D040]
    inc ebp
    mov ebp, eax
E112:
    times 16 nop
    nop
    jmp near hnf
    align 4
N112:
; 14 8: mov edx, [0x7D040]|xchg [0x7D040], eax|mov ss, bx, absent , gates 14:bad 11:400, limit 159, SS0 10
    mov dword [NEXTA], N113
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0
    mov dword [0x52f90 + 116], 0
    mov word [0x52f90 + 90], 0x400
    mov eax, F113 - $$
    jmp near go0
F113:
    mov edx, [0x7D040]
    xchg [0x7D040], eax
    mov ss, bx
    nop
    jmp near hnf
N113:
; 14 8: mov edx, [0x7D040]|inc dword [0x7D040]|nop|test eax, eax|aam 0, absent , gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N114
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x0
    mov dword [0x52f90 + 112], 0
    mov dword [0x52f90 + 116], 0
    mov eax, F114 - $$
    jmp near go0
F114:
    mov edx, [0x7D040]
    inc dword [0x7D040]
    nop
    test eax, eax
    aam 0
    nop
    jmp near hnf
N114:
; 14 8: mov [esi + 0x20], eax|mov [0x7F000], ds|test eax, eax|lea edx, [eax + ecx * 4]|jmp near $$ + 0x10FF00, absent 53, gates 14:400, limit 159, SS0 10
    mov dword [NEXTA], N115
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 114], 0x400
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F115 - $$
    jmp near go0
F115:
    mov [esi + 0x20], eax
    mov [0x7F000], ds
    test eax, eax
    lea edx, [eax + ecx * 4]
    jmp near $$ + 0x10FF00
    nop
    jmp near hnf
N115:
; 14 8: mov [0x7D040], eax|inc ebp|shl edx, 1|jmp 0x400:0, absent 52, gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N116
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 116], 0xE200
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F116 - $$
    jmp near go0
F116:
    mov [0x7D040], eax
    inc ebp
    shl edx, 1
    jmp 0x400:0
    nop
    jmp near hnf
N116:
; 14 8: mov edx, [0x7D040]|mov [0x7F000], eax|PG, absent , gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N117
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 116], 0x6E00
    mov word [0x52f90 + 114], 0x68
    mov dword [0x52f90 + 112], 0
    mov dword [0x52f90 + 116], 0
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp117
    mov dword [PTAB + 0x2E * 4], 0x2E006
    mov eax, cr3
    mov cr3, eax
    mov eax, F117 - $$
    jmp near go0
cp117:
    pushad
    mov esi, CODE_BASE + (B117 - $$)
    mov edi, 0x2E000 - (E117 - B117) + 0
    mov ecx, E117 - B117 + 16
    cld
    rep movsb
    popad
    ret
F117:
    jmp dword 0x70:0x1E000 - (E117 - B117) + 0
B117:
    mov edx, [0x7D040]
    mov [0x7F000], eax
E117:
    times 16 nop
    nop
    jmp near hnf
    align 4
N117:
; 14: mov byte [0x7D044], 5|aam 0, absent , gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N118
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x80
    mov eax, F118 - $$
    jmp near go0
F118:
    mov byte [0x7D044], 5
    aam 0
    nop
    jmp near hnf
N118:
; 14 8: add [0x7D040], eax|add [fs:esi - 2], eax, absent , gates 14:bad 11:60, limit 159, SS0 10
    mov dword [NEXTA], N119
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 116], 0xE200
    mov word [0x52fc0 + 90], 0x60
    mov eax, F119 - $$
    jmp near go0
F119:
    add [0x7D040], eax
    add [fs:esi - 2], eax
    nop
    jmp near hnf
N119:
; 14 8: mov edx, [0x7D040]|add edx, [0x7F000]|jmp 0x400:0, absent 51, gates 14:80, limit 159, SS0 10
    mov dword [NEXTA], N120
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F120 - $$
    jmp near go0
F120:
    mov edx, [0x7D040]
    add edx, [0x7F000]
    jmp 0x400:0
    nop
    jmp near hnf
N120:
; 14 8: mov edx, [0x7D040]|mov [0x7D040], eax|mov [fs:esi], eax, absent , gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N121
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 116], 0xE200
    mov eax, F121 - $$
    jmp near go0
F121:
    mov edx, [0x7D040]
    mov [0x7D040], eax
    mov [fs:esi], eax
    nop
    jmp near hnf
N121:
; 14 8: mov edx, [0x7D040]|fst dword [0x7D040]|lea edx, [eax + ecx * 4]|LM, absent 53, gates , limit 159, SS0 10
    mov dword [NEXTA], N122
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp122
    mov eax, F122 - $$
    jmp near go0
cp122:
    pushad
    mov esi, CODE_BASE + (B122 - $$)
    mov edi, 0x2E000 - (E122 - B122) + 0
    mov ecx, E122 - B122 + 16
    cld
    rep movsb
    popad
    ret
F122:
    jmp dword 0x70:0x1E000 - (E122 - B122) + 0
B122:
    mov edx, [0x7D040]
    fst dword [0x7D040]
    lea edx, [eax + ecx * 4]
E122:
    times 16 nop
    nop
    jmp near hnf
    align 4
N122:
; 14 8: add [0x7D040], eax|LX, absent 53, gates , limit 159, SS0 10
    mov dword [NEXTA], N123
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp123
    mov eax, F123 - $$
    jmp near go0
cp123:
    pushad
    mov esi, CODE_BASE + (B123 - $$)
    mov edi, 0x2E000 - (E123 - B123) + 1
    mov ecx, E123 - B123 + 16
    cld
    rep movsb
    popad
    ret
F123:
    jmp dword 0x70:0x1E000 - (E123 - B123) + 1
B123:
    add [0x7D040], eax
    mov ebp, 0x12345678
E123:
    times 16 nop
    nop
    jmp near hnf
    align 4
N123:
; 14 8: fld dword [0x7F000]|div dword [esi + 0x30 + 4], absent , gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N124
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 114], 0x0
    mov eax, F124 - $$
    jmp near go0
F124:
    fld dword [0x7F000]
    div dword [esi + 0x30 + 4]
    nop
    jmp near hnf
N124:
; 14 8: mov [0x7CFFE], eax|jmp near $$ + 0x10FF00, absent 53, gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N125
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0
    mov dword [0x52f90 + 116], 0
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F125 - $$
    jmp near go0
F125:
    mov [0x7CFFE], eax
    jmp near $$ + 0x10FF00
    nop
    jmp near hnf
N125:
; 14 8: mov edx, [0x7D040]|xchg [0x7D040], eax|int3, absent , gates 14:10 10:8, limit 111, SS0 10
    mov dword [NEXTA], N126
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 114], 0x10
    mov word [0x52f98 + 84], 0xEF00
    mov word [IDTD], 111
    mov eax, F126 - $$
    jmp near go0
F126:
    mov edx, [0x7D040]
    xchg [0x7D040], eax
    int3
    nop
    jmp near hnf
N126:
; 14 8: mov eax, [0x7F000]|LX, absent 52, gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N127
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 114], 0x0
    and dword [PTAB + 0x52 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp127
    mov eax, F127 - $$
    jmp near go0
cp127:
    pushad
    mov esi, CODE_BASE + (B127 - $$)
    mov edi, 0x2E000 - (E127 - B127) + 2
    mov ecx, E127 - B127 + 16
    cld
    rep movsb
    popad
    ret
F127:
    jmp dword 0x70:0x1E000 - (E127 - B127) + 2
B127:
    mov eax, [0x7F000]
    mov ebp, 0x12345678
E127:
    times 16 nop
    nop
    jmp near hnf
    align 4
N127:
; 14: mov edx, [0x7D040]|mov [0x7D040], ax|mov ebp, eax|div dword [esi + 0x30 + 4], absent 52, gates , limit 159, SS0 10
    mov dword [NEXTA], N128
    mov edi, 0x52fa8
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F128 - $$
    jmp near go0
F128:
    mov edx, [0x7D040]
    mov [0x7D040], ax
    mov ebp, eax
    div dword [esi + 0x30 + 4]
    nop
    jmp near hnf
N128:
; 14: mov edx, [0x7D040]|mov ebp, eax|fld dword [0x7F000]|add [fs:esi - 2], eax, absent 52, gates 11:8, limit 159, SS0 10
    mov dword [NEXTA], N129
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 92], 0xEF00
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F129 - $$
    jmp near go0
F129:
    mov edx, [0x7D040]
    mov ebp, eax
    fld dword [0x7F000]
    add [fs:esi - 2], eax
    nop
    jmp near hnf
N129:
; 14 8: mov eax, [0x7F000]|mov ds, bx, absent 52, gates 14:bad 13:10, limit 159, SS0 10
    mov dword [NEXTA], N130
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 116], 0xE200
    mov word [0x52ff8 + 106], 0x10
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F130 - $$
    jmp near go0
F130:
    mov eax, [0x7F000]
    mov ds, bx
    nop
    jmp near hnf
N130:
; 14 8: mov edx, [0x7D040]|add [0x7D040], eax|PG, absent 53, gates , limit 159, SS0 10
    mov dword [NEXTA], N131
    mov edi, 0x52f98
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    mov dword [PTAB + 0x2E * 4], 0x2E007
    mov eax, cr3
    mov cr3, eax
    call near cp131
    mov dword [PTAB + 0x2E * 4], 0x2E006
    mov eax, cr3
    mov cr3, eax
    mov eax, F131 - $$
    jmp near go0
cp131:
    pushad
    mov esi, CODE_BASE + (B131 - $$)
    mov edi, 0x2E000 - (E131 - B131) + 0
    mov ecx, E131 - B131 + 16
    cld
    rep movsb
    popad
    ret
F131:
    jmp dword 0x70:0x1E000 - (E131 - B131) + 0
B131:
    mov edx, [0x7D040]
    add [0x7D040], eax
E131:
    times 16 nop
    nop
    jmp near hnf
    align 4
N131:
; 14 8: mov edx, [0x7D040]|lea edx, [eax + ecx * 4]|fst dword [0x7D040]|div dword [esi + 0x30 + 4], absent , gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N132
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0
    mov dword [0x52f90 + 116], 0
    mov dword [0x52f90 + 112], 0
    mov dword [0x52f90 + 116], 0
    mov eax, F132 - $$
    jmp near go0
F132:
    mov edx, [0x7D040]
    lea edx, [eax + ecx * 4]
    fst dword [0x7D040]
    div dword [esi + 0x30 + 4]
    nop
    jmp near hnf
N132:
; 14 8: mov byte [0x7D044], 5|ud2, absent 53, gates , limit 159, SS0 10
    mov dword [NEXTA], N133
    mov edi, 0x52fa8
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F133 - $$
    jmp near go0
F133:
    mov byte [0x7D044], 5
    ud2
    nop
    jmp near hnf
N133:
; 14 8: mov edx, [0x7D040]|pop dword [0x7D040]|mov eax, [0x7F000], absent 52, gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N134
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 114], 0x80
    mov word [0x52fc0 + 114], 0x0
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F134 - $$
    jmp near go0
F134:
    mov edx, [0x7D040]
    pop dword [0x7D040]
    mov eax, [0x7F000]
    nop
    jmp near hnf
N134:
; 14 8: mov edx, [0x7D040]|mov [0x7D040], eax|mov [fs:esi], eax, absent 53, gates , limit 159, SS0 10
    mov dword [NEXTA], N135
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F135 - $$
    jmp near go0
F135:
    mov edx, [0x7D040]
    mov [0x7D040], eax
    mov [fs:esi], eax
    nop
    jmp near hnf
N135:
; 14 8: mov edx, [0x7D040]|test eax, eax|mov [0x7D040], eax|int 0x55, absent , gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N136
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 116], 0xEF00
    mov word [0x52f90 + 116], 0xE200
    mov eax, F136 - $$
    jmp near go0
F136:
    mov edx, [0x7D040]
    test eax, eax
    mov [0x7D040], eax
    int 0x55
    nop
    jmp near hnf
N136:
; 14 8: shl edx, 1|fst dword [0x7D040]|ud2, absent , gates 14:8np, limit 159, SS0 10
    mov dword [NEXTA], N137
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 116], 0x6E00
    mov eax, F137 - $$
    jmp near go0
F137:
    shl edx, 1
    fst dword [0x7D040]
    ud2
    nop
    jmp near hnf
N137:
; 14 8: mov edx, [0x7D040]|fld dword [0x7F000]|aam 0, absent 52, gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N138
    mov edi, 0x52fc0
    call near setup
    mov dword [0x52fc0 + 112], 0
    mov dword [0x52fc0 + 116], 0
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F138 - $$
    jmp near go0
F138:
    mov edx, [0x7D040]
    fld dword [0x7F000]
    aam 0
    nop
    jmp near hnf
N138:
; 14: mov edx, [0x7D040]|pop dword [0x7D040]|aam 0, absent 51 52, gates 13:80, limit 159, SS0 10
    mov dword [NEXTA], N139
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 106], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F139 - $$
    jmp near go0
F139:
    mov edx, [0x7D040]
    pop dword [0x7D040]
    aam 0
    nop
    jmp near hnf
N139:
; 14 8: mov edx, [0x7D040]|mov [0x7D040], ax|shl edx, 1|mov ecx, [esi + 0x30]|mov [0x7F000], eax, absent , gates 14:68, limit 159, SS0 10
    mov dword [NEXTA], N140
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x68
    mov eax, F140 - $$
    jmp near go0
F140:
    mov edx, [0x7D040]
    mov [0x7D040], ax
    shl edx, 1
    mov ecx, [esi + 0x30]
    mov [0x7F000], eax
    nop
    jmp near hnf
N140:
; 14 8: mov edx, [0x7D040]|mov ecx, [esi + 0x30]|mov [0x7F000], ds|mov [fs:esi], eax, absent 51 52, gates 14:400, limit 159, SS0 10
    mov dword [NEXTA], N141
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 114], 0x80
    mov word [0x52ff8 + 114], 0x400
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F141 - $$
    jmp near go0
F141:
    mov edx, [0x7D040]
    mov ecx, [esi + 0x30]
    mov [0x7F000], ds
    mov [fs:esi], eax
    nop
    jmp near hnf
N141:
; 14 8: mov edx, [0x7D040]|mov byte [0x7D044], 5|ud2, absent , gates , limit 111, SS0 10
    mov dword [NEXTA], N142
    mov edi, 0x52ff8
    call near setup
    mov word [IDTD], 111
    mov eax, F142 - $$
    jmp near go0
F142:
    mov edx, [0x7D040]
    mov byte [0x7D044], 5
    ud2
    nop
    jmp near hnf
N142:
; 14 8: mov edx, [0x7D040]|xchg [0x7D040], eax|aam 0, absent 52, gates , limit 103, SS0 10
    mov dword [NEXTA], N143
    mov edi, 0x52ff8
    call near setup
    mov word [IDTD], 103
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F143 - $$
    jmp near go0
F143:
    mov edx, [0x7D040]
    xchg [0x7D040], eax
    aam 0
    nop
    jmp near hnf
N143:
; 14 8: xchg [0x7D040], eax|jmp near $$ + 0x1E000, absent 53, gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N144
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 114], 0x0
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F144 - $$
    jmp near go0
F144:
    xchg [0x7D040], eax
    jmp near $$ + 0x1E000
    nop
    jmp near hnf
N144:
; 14 8: mov [0x7D040], eax|int 0x55, absent , gates 14:bad 13:60, limit 159, SS0 10
    mov dword [NEXTA], N145
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 116], 0xE200
    mov word [0x52f90 + 106], 0x60
    mov eax, F145 - $$
    jmp near go0
F145:
    mov [0x7D040], eax
    int 0x55
    nop
    jmp near hnf
N145:
; 14 8: mov edx, [0x7D040]|pop dword [0x7D040]|mov eax, [0x7F000], absent , gates 14:60, limit 159, SS0 10
    mov dword [NEXTA], N146
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x60
    mov eax, F146 - $$
    jmp near go0
F146:
    mov edx, [0x7D040]
    pop dword [0x7D040]
    mov eax, [0x7F000]
    nop
    jmp near hnf
N146:
; 14 8: mov edx, [0x7D040]|mov eax, [0x7F000]|mov [0x7F000], eax, absent , gates 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N147
    mov edi, 0x52ff8
    call near setup
    mov dword [0x52ff8 + 112], 0
    mov dword [0x52ff8 + 116], 0
    mov eax, F147 - $$
    jmp near go0
F147:
    mov edx, [0x7D040]
    mov eax, [0x7F000]
    mov [0x7F000], eax
    nop
    jmp near hnf
N147:
; 14 8: mov edx, [0x7D040]|mov [0x7D040], eax|ud2, absent , gates 14:0, limit 159, SS0 10
    mov dword [NEXTA], N148
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 114], 0x0
    mov eax, F148 - $$
    jmp near go0
F148:
    mov edx, [0x7D040]
    mov [0x7D040], eax
    ud2
    nop
    jmp near hnf
N148:
; 14 8: shl edx, 1|mov [0x7D040], eax|int3, absent , gates 11:60 14:bad, limit 103, SS0 10
    mov dword [NEXTA], N149
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 90], 0x60
    mov dword [0x52f90 + 112], 0
    mov dword [0x52f90 + 116], 0
    mov word [IDTD], 103
    mov eax, F149 - $$
    jmp near go0
F149:
    shl edx, 1
    mov [0x7D040], eax
    int3
    nop
    jmp near hnf
N149:
    call near done

    mov al, 1
    out STATUS_PORT, al
    hlt
