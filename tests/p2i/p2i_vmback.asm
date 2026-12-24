; p2i_vmback: faults on the way out of virtual-8086 mode, three in a row: the CS in the last frame (vmback). The words demanded are ours; those of a
; real Intel processor (i5, /dev/kvm) differ in cases 1 1 1 (hexadecimal): the write bit of a read-modify-write's page fault, and CR2 of a frame or a
; descriptor, which a 486 may give otherwise; a vector beyond the IDT's limit on an absent page.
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
%macro TSTUB 2                              ; vector, 1 = it has an error code
align 16
ts%1:
%if %2 == 0
    push dword 0
%endif
    push dword %1
    jmp near tcom
%endmacro
    TSTUB 8, 1
    TSTUB 14, 1
    TSTUB 13, 1
    TSTUB 10, 1
    TSTUB 12, 1
    TSTUB 11, 1
    TSTUB 0, 0
tcom: ; a handler that is a task: vector, code; the old task's EIP, CS, EFLAGS, ESP, a sum of its registers; CR2
    mov eax, cr2
    mov [ss:SV_A], eax
    mov ebx, 0x50                           ; the tables' pages (the old state's segment may stand there)
.p: or dword [PTAB + ebx * 4], 1
    inc ebx
    cmp ebx, 0x58
    jb .p
    mov eax, cr3
    mov cr3, eax
    mov eax, [esp]
    shl eax, 16
    or eax, 0xF0000000
    or eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [TSS + 32]
    out DATA_PORT, eax
    movzx eax, word [TSS + 76]
    out DATA_PORT, eax
    mov eax, [TSS + 36]
    and eax, 0x00027700
    out DATA_PORT, eax
    mov eax, [TSS + 56]
    out DATA_PORT, eax
    mov eax, [TSS + 40]
    mov ecx, 40
.q: add ecx, 4
    rol eax, 3
    add eax, [TSS + ecx]
    cmp ecx, 100 - 8
    jb .q
    out DATA_PORT, eax
    mov eax, [ss:SV_A]
    and al, 0xF8
    out DATA_PORT, eax
    dec dword [ss:CNT]
    jz .res
    cmp dword [esp], 14
    jne .res
    mov eax, [ss:SV_A]
    cmp eax, 0x50000
    jb .res
    cmp eax, 0x58000
    jae .res
    jmp short .back                         ; a table's page: the old task goes on where it was
.res:
    mov eax, [NEXTA]
    mov [TSS + 32], eax
    mov dword [TSS + 36], 2
    mov dword [TSS + 56], KSTK
    mov dword [TSS + 72], 0x10
    mov dword [TSS + 76], 0x08
    mov dword [TSS + 80], 0x10
    mov dword [TSS + 84], 0x10
    mov dword [TSS + 88], 0
    mov dword [TSS + 92], 0
.back:
    add esp, 8
    iretd
    ud2
tsets: ; the tasks' states as they begin
    clts
    pushad
    cmp dword [0x61BFC], 0x12345678         ; the rest once
    je .o
    mov edi, 0x60000
    mov ecx, 0x1C00 / 4
    xor eax, eax
    rep stosd
    mov dword [0x61BFC], 0x12345678
.o:
    mov esi, ttab + CODE_BASE - $$
    mov edi, 0x60000
    mov ecx, 7
.t: mov eax, cr3
    mov [edi + 28], eax
    lodsd
    mov [edi + 32], eax
    mov dword [edi + 36], 2
    lea eax, [edi + 0x3F0]
    mov [edi + 56], eax
    mov dword [edi + 72], 0x10
    mov dword [edi + 76], 0x08
    mov dword [edi + 80], 0x10
    mov dword [edi + 84], 0x10
    mov dword [edi + 100], 0x00680000
    add edi, 0x400
    loop .t
    popad
    ret
align 4
ttab: dd ts8 - $$, ts14 - $$, ts13 - $$, ts10 - $$, ts12 - $$, ts11 - $$, ts0 - $$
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
    DESC 0x60000, 0x67, 0x89, 0x0           ; 70 the task of #DF
    DESC 0x60400, 0x67, 0x89, 0x0           ; 78 of #PF
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0x4      ; 80 as 08, on the next page
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 88 as 10
    DESC 0x60800, 0x67, 0x89, 0x0           ; 90 of #GP
    DESC 0x60C00, 0x67, 0x89, 0x0           ; 98 of #TS
    DESC 0x61000, 0x67, 0x89, 0x0           ; A0 of #SS
    DESC 0x61400, 0x67, 0x89, 0x0           ; A8 of #NP
    DESC 0x61800, 0x67, 0x89, 0x0           ; B0 of #DE
    dq 0
    dq 0
    DESC 0x55000, 0x0FFF, 0x93, 0x4         ; C8 a stack of 4 KB on page 55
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
    mov dword [edi + 8 * 8], 0x00700000     ; #DF: a task
    mov dword [edi + 8 * 8 + 4], 0x00008500
    call near tsets
    mov eax, cr3
    mov [TSS + 28], eax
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

; 13 14 8: int 0x55, absent 53, gates 8:task, limit 159, SS0 c8
    mov dword [NEXTA], N0
    mov edi, 0x52fb8
    call near setup
    mov dword [0x54004], 0x4
    mov word [0x54008], 0xc8
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F0 - $$
    jmp near gov
BITS 16
F0:
    int 0x55
    nop
    ud2
BITS 32
N0:
; 14 8: mov [0xF000], ax, absent 53 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N1
    mov edi, 0x52fa8
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F1 - $$
    jmp near gov
BITS 16
F1:
    mov [0xF000], ax
    nop
    ud2
BITS 32
N1:
; 14: int 14, absent , gates 8:task 12:8np, limit 159, SS0 10
    mov dword [NEXTA], N2
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 100], 0x6E00
    mov eax, F2 - $$
    jmp near gov
BITS 16
F2:
    int 14
    nop
    ud2
BITS 32
N2:
; 0 14 8: div di, absent 55, gates 8:task 10:400, limit 159, SS0 10
    mov dword [NEXTA], N3
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 82], 0x400
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F3 - $$
    jmp near gov
BITS 16
F3:
    div di
    nop
    ud2
BITS 32
N3:
; 13 14 8: lgdt [0], absent 53 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N4
    mov edi, 0x52f88
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F4 - $$
    jmp near gov
BITS 16
F4:
    lgdt [0]
    nop
    ud2
BITS 32
N4:
; 14 8: mov [0xF000], ax, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N5
    mov edi, 0x52f88
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F5 - $$
    jmp near gov
BITS 16
F5:
    mov [0xF000], ax
    nop
    ud2
BITS 32
N5:
; 13 14 again 13: fld dword [0xFFFE], absent 55, gates 8:task 14:task, limit 159, SS0 10
    mov dword [NEXTA], N6
    mov edi, 0x52ff8
    call near setup
    mov word [0x52ff8 + 116], 0xE200
    mov dword [0x52ff8 + 112], 0x780000
    mov dword [0x52ff8 + 116], 0xE500
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F6 - $$
    jmp near gov
BITS 16
F6:
    fld dword [0xFFFE]
    nop
    ud2
BITS 32
N6:
; 13 14 8: push word [0xFFFF], absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N7
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F7 - $$
    jmp near gov
BITS 16
F7:
    push word [0xFFFF]
    nop
    ud2
BITS 32
N7:
; 13 14 8: fld dword [0xFFFE], absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N8
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F8 - $$
    jmp near gov
BITS 16
F8:
    fld dword [0xFFFE]
    nop
    ud2
BITS 32
N8:
; 0 8: div di, absent , gates 8:task, limit 159, SS0 c8
    mov dword [NEXTA], N9
    mov edi, 0x52f90
    call near setup
    mov dword [0x54004], 0x10
    mov word [0x54008], 0xc8
    mov eax, F9 - $$
    jmp near gov
BITS 16
F9:
    div di
    nop
    ud2
BITS 32
N9:
; 13 8: mov [0xFFFF], ax, absent , gates 8:task 14:task 13:60, limit 159, SS0 10
    mov dword [NEXTA], N10
    mov edi, 0x52fc0
    call near setup
    mov dword [0x52fc0 + 112], 0x780000
    mov dword [0x52fc0 + 116], 0xE500
    mov word [0x52fc0 + 106], 0x60
    mov eax, F10 - $$
    jmp near gov
BITS 16
F10:
    mov [0xFFFF], ax
    nop
    ud2
BITS 32
N10:
; 13 14 again 13: lgdt [0], absent 55, gates 8:task 14:task, limit 159, SS0 10
    mov dword [NEXTA], N11
    mov edi, 0x52fc0
    call near setup
    mov dword [0x52fc0 + 112], 0x780000
    mov dword [0x52fc0 + 116], 0xE500
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F11 - $$
    jmp near gov
BITS 16
F11:
    lgdt [0]
    nop
    ud2
BITS 32
N11:
; 3 14 8: int3, absent 55, gates 8:task 0:task, limit 159, SS0 10
    mov dword [NEXTA], N12
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 0], 0xb00000
    mov dword [0x52f90 + 4], 0xE500
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F12 - $$
    jmp near gov
BITS 16
F12:
    int3
    nop
    ud2
BITS 32
N12:
; 5 14 8: bound ax, [0x100], absent 55, gates 8:task 14:0, limit 159, SS0 10
    mov dword [NEXTA], N13
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 116], 0xE200
    mov word [0x52f88 + 114], 0x0
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F13 - $$
    jmp near gov
BITS 16
F13:
    bound ax, [0x100]
    nop
    ud2
BITS 32
N13:
; 13 14 again 13: int 0x55, absent 53 55, gates 8:task 14:task, limit 159, SS0 10
    mov dword [NEXTA], N14
    mov edi, 0x52f88
    call near setup
    mov dword [0x52f88 + 112], 0x780000
    mov dword [0x52f88 + 116], 0xE500
    and dword [PTAB + 0x53 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F14 - $$
    jmp near gov
BITS 16
F14:
    int 0x55
    nop
    ud2
BITS 32
N14:
; 13 14 8: mov ax, [0xFFFF], absent 51 55, gates 8:task 10:80, limit 159, SS0 10
    mov dword [NEXTA], N15
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 82], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F15 - $$
    jmp near gov
BITS 16
F15:
    mov ax, [0xFFFF]
    nop
    ud2
BITS 32
N15:
; 13 14 8: mov [0xFFFF], ax, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N16
    mov edi, 0x52fa8
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F16 - $$
    jmp near gov
BITS 16
F16:
    mov [0xFFFF], ax
    nop
    ud2
BITS 32
N16:
; 0 14 again 0: aam 0, absent 55, gates 8:task 14:task, limit 159, SS0 10
    mov dword [NEXTA], N17
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0x780000
    mov dword [0x52f90 + 116], 0xE500
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F17 - $$
    jmp near gov
BITS 16
F17:
    aam 0
    nop
    ud2
BITS 32
N17:
; 14 8: mov ax, [0xF000], absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N18
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F18 - $$
    jmp near gov
BITS 16
F18:
    mov ax, [0xF000]
    nop
    ud2
BITS 32
N18:
; 14: add [0xF000], ax, absent 53, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N19
    mov edi, 0x52f88
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F19 - $$
    jmp near gov
BITS 16
F19:
    add [0xF000], ax
    nop
    ud2
BITS 32
N19:
; 13 14 8: fld dword [0xFFFE], absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N20
    mov edi, 0x52f88
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F20 - $$
    jmp near gov
BITS 16
F20:
    fld dword [0xFFFE]
    nop
    ud2
BITS 32
N20:
; 13 14 8: mov ax, [0xFFFF], absent 53, gates 8:task 13:task, limit 159, SS0 10
    mov dword [NEXTA], N21
    mov edi, 0x52fa8
    call near setup
    mov dword [0x52fa8 + 104], 0x900000
    mov dword [0x52fa8 + 108], 0xE500
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F21 - $$
    jmp near gov
BITS 16
F21:
    mov ax, [0xFFFF]
    nop
    ud2
BITS 32
N21:
; 14 8: mov ax, [0xF000], absent 51, gates 8:task 14:80, limit 159, SS0 10
    mov dword [NEXTA], N22
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F22 - $$
    jmp near gov
BITS 16
F22:
    mov ax, [0xF000]
    nop
    ud2
BITS 32
N22:
; 14: int 14, absent , gates 8:task 14:task, limit 159, SS0 c8
    mov dword [NEXTA], N23
    mov edi, 0x52fc0
    call near setup
    mov dword [0x52fc0 + 112], 0x780000
    mov dword [0x52fc0 + 116], 0xE500
    mov dword [0x54004], 0xc
    mov word [0x54008], 0xc8
    mov eax, F23 - $$
    jmp near gov
BITS 16
F23:
    int 14
    nop
    ud2
BITS 32
N23:
; 14 8: add [0xF000], ax, absent 53, gates 8:task 14:8, limit 159, SS0 10
    mov dword [NEXTA], N24
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0x780000
    mov dword [0x52f90 + 116], 0xE500
    mov word [0x52f90 + 116], 0xEF00
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F24 - $$
    jmp near gov
BITS 16
F24:
    add [0xF000], ax
    nop
    ud2
BITS 32
N24:
; 13 14 8: mov ax, [0xFFFF], absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N25
    mov edi, 0x52fa8
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F25 - $$
    jmp near gov
BITS 16
F25:
    mov ax, [0xFFFF]
    nop
    ud2
BITS 32
N25:
; 6 14 8: ud2, absent 51, gates 8:task 14:80, limit 159, SS0 88
    mov dword [NEXTA], N26
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 114], 0x80
    mov word [0x54008], 0x88
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F26 - $$
    jmp near gov
BITS 16
F26:
    ud2
    nop
    ud2
BITS 32
N26:
; 13 14 again 13: fld dword [0xFFFE], absent 55, gates 8:task 14:task, limit 159, SS0 10
    mov dword [NEXTA], N27
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0x780000
    mov dword [0x52f90 + 116], 0xE500
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F27 - $$
    jmp near gov
BITS 16
F27:
    fld dword [0xFFFE]
    nop
    ud2
BITS 32
N27:
; 14 8: add [0xF000], ax, absent , gates 8:task, limit 159, SS0 c8
    mov dword [NEXTA], N28
    mov edi, 0x52f98
    call near setup
    mov dword [0x54004], 0x14
    mov word [0x54008], 0xc8
    mov eax, F28 - $$
    jmp near gov
BITS 16
F28:
    add [0xF000], ax
    nop
    ud2
BITS 32
N28:
; 0 14 8: div di, absent 51, gates 8:task, limit 159, SS0 88
    mov dword [NEXTA], N29
    mov edi, 0x52f98
    call near setup
    mov word [0x54008], 0x88
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F29 - $$
    jmp near gov
BITS 16
F29:
    div di
    nop
    ud2
BITS 32
N29:
; 13 8: mov [0xFFFF], ax, absent 51, gates 8:task 13:400, limit 159, SS0 88
    mov dword [NEXTA], N30
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 106], 0x400
    mov word [0x54008], 0x88
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F30 - $$
    jmp near gov
BITS 16
F30:
    mov [0xFFFF], ax
    nop
    ud2
BITS 32
N30:
; 13 14 again 13: lgdt [0], absent 51, gates 8:task 13:80, limit 159, SS0 10
    mov dword [NEXTA], N31
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 106], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F31 - $$
    jmp near gov
BITS 16
F31:
    lgdt [0]
    nop
    ud2
BITS 32
N31:
; 5 14 8: bound ax, [0x100], absent 51, gates 8:task 13:task, limit 159, SS0 88
    mov dword [NEXTA], N32
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 104], 0x900000
    mov dword [0x52f90 + 108], 0xE500
    mov word [0x54008], 0x88
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F32 - $$
    jmp near gov
BITS 16
F32:
    bound ax, [0x100]
    nop
    ud2
BITS 32
N32:
; 3 12 8: int3, absent , gates 8:task, limit 159, SS0 c8
    mov dword [NEXTA], N33
    mov edi, 0x52fb8
    call near setup
    mov dword [0x54004], 0xc
    mov word [0x54008], 0xc8
    mov eax, F33 - $$
    jmp near gov
BITS 16
F33:
    int3
    nop
    ud2
BITS 32
N33:
; 13 8: mov eax, [0xFFFD], absent , gates 8:task 13:10, limit 159, SS0 10
    mov dword [NEXTA], N34
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 106], 0x400
    mov word [0x52fa8 + 106], 0x10
    mov eax, F34 - $$
    jmp near gov
BITS 16
F34:
    mov eax, [0xFFFD]
    nop
    ud2
BITS 32
N34:
; 0 14 8: aam 0, absent 51 53, gates 8:task, limit 159, SS0 88
    mov dword [NEXTA], N35
    mov edi, 0x52fa8
    call near setup
    mov word [0x54008], 0x88
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x53 * 4], ~1
    mov eax, F35 - $$
    jmp near gov
BITS 16
F35:
    aam 0
    nop
    ud2
BITS 32
N35:
; 0 14 again 0: div di, absent 55, gates 8:task 10:68 14:task, limit 159, SS0 10
    mov dword [NEXTA], N36
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 82], 0x68
    mov dword [0x52f88 + 112], 0x780000
    mov dword [0x52f88 + 116], 0xE500
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F36 - $$
    jmp near gov
BITS 16
F36:
    div di
    nop
    ud2
BITS 32
N36:
; 14: mov [0xF000], ax, absent , gates 8:task 13:80, limit 159, SS0 10
    mov dword [NEXTA], N37
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 106], 0x80
    mov eax, F37 - $$
    jmp near gov
BITS 16
F37:
    mov [0xF000], ax
    nop
    ud2
BITS 32
N37:
; 6 14 8: ud2, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N38
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F38 - $$
    jmp near gov
BITS 16
F38:
    ud2
    nop
    ud2
BITS 32
N38:
; 13 14 8: int 0x55, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N39
    mov edi, 0x52fa8
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F39 - $$
    jmp near gov
BITS 16
F39:
    int 0x55
    nop
    ud2
BITS 32
N39:
; 13: mov eax, [0xFFFD], absent , gates 8:task 13:8 14:task, limit 159, SS0 10
    mov dword [NEXTA], N40
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 108], 0xEF00
    mov dword [0x52f98 + 112], 0x780000
    mov dword [0x52f98 + 116], 0xE500
    mov eax, F40 - $$
    jmp near gov
BITS 16
F40:
    mov eax, [0xFFFD]
    nop
    ud2
BITS 32
N40:
; 13 14 again 13: hlt, absent 52, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N41
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F41 - $$
    jmp near gov
BITS 16
F41:
    hlt
    nop
    ud2
BITS 32
N41:
; 14 8: mov [0xF000], ax, absent 55, gates 8:task 0:task, limit 159, SS0 10
    mov dword [NEXTA], N42
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 0], 0xb00000
    mov dword [0x52f90 + 4], 0xE500
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F42 - $$
    jmp near gov
BITS 16
F42:
    mov [0xF000], ax
    nop
    ud2
BITS 32
N42:
; 13 8: hlt, absent , gates 8:task 0:task, limit 159, SS0 c8
    mov dword [NEXTA], N43
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 0], 0xb00000
    mov dword [0x52f90 + 4], 0xE500
    mov dword [0x54004], 0x18
    mov word [0x54008], 0xc8
    mov eax, F43 - $$
    jmp near gov
BITS 16
F43:
    hlt
    nop
    ud2
BITS 32
N43:
; 14 8: mov [0xF000], ax, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N44
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F44 - $$
    jmp near gov
BITS 16
F44:
    mov [0xF000], ax
    nop
    ud2
BITS 32
N44:
; 13 13 8: int 13, absent , gates 8:task 13:10, limit 159, SS0 10
    mov dword [NEXTA], N45
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 106], 0x10
    mov eax, F45 - $$
    jmp near gov
BITS 16
F45:
    int 13
    nop
    ud2
BITS 32
N45:
; 13 8: fld dword [0xFFFE], absent , gates 8:task 13:bad, limit 79, SS0 c8
    mov dword [NEXTA], N46
    mov edi, 0x52f98
    call near setup
    mov dword [0x52f98 + 104], 0
    mov dword [0x52f98 + 108], 0
    mov word [IDTD], 79
    mov dword [0x54004], 0x18
    mov word [0x54008], 0xc8
    mov eax, F46 - $$
    jmp near gov
BITS 16
F46:
    fld dword [0xFFFE]
    nop
    ud2
BITS 32
N46:
; 13 8: int 0x55, absent , gates 8:task 13:10 14:task 0:task, limit 159, SS0 10
    mov dword [NEXTA], N47
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 106], 0x10
    mov dword [0x52f90 + 112], 0x780000
    mov dword [0x52f90 + 116], 0xE500
    mov dword [0x52f90 + 0], 0xb00000
    mov dword [0x52f90 + 4], 0xE500
    mov eax, F47 - $$
    jmp near gov
BITS 16
F47:
    int 0x55
    nop
    ud2
BITS 32
N47:
; 14 10 8: int 14, absent , gates 8:task, limit 159, SS0 48
    mov dword [NEXTA], N48
    mov edi, 0x52ff8
    call near setup
    mov word [0x54008], 0x48
    mov eax, F48 - $$
    jmp near gov
BITS 16
F48:
    int 14
    nop
    ud2
BITS 32
N48:
; 13 8: fld dword [0xFFFE], absent 55, gates 8:task, limit 79, SS0 10
    mov dword [NEXTA], N49
    mov edi, 0x52fb8
    call near setup
    mov word [IDTD], 79
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F49 - $$
    jmp near gov
BITS 16
F49:
    fld dword [0xFFFE]
    nop
    ud2
BITS 32
N49:
; 14: int 14, absent 52, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N50
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F50 - $$
    jmp near gov
BITS 16
F50:
    int 14
    nop
    ud2
BITS 32
N50:
; 0 14 8: aam 0, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N51
    mov edi, 0x52fa8
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F51 - $$
    jmp near gov
BITS 16
F51:
    aam 0
    nop
    ud2
BITS 32
N51:
; 14 8: mov ax, [0xF000], absent 53 55, gates 8:task 0:task, limit 159, SS0 10
    mov dword [NEXTA], N52
    mov edi, 0x52fa8
    call near setup
    mov dword [0x52fa8 + 0], 0xb00000
    mov dword [0x52fa8 + 4], 0xE500
    and dword [PTAB + 0x53 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F52 - $$
    jmp near gov
BITS 16
F52:
    mov ax, [0xF000]
    nop
    ud2
BITS 32
N52:
; 5 14 again 5: bound ax, [0x100], absent 52, gates 8:task 10:80, limit 159, SS0 10
    mov dword [NEXTA], N53
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 82], 0x80
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F53 - $$
    jmp near gov
BITS 16
F53:
    bound ax, [0x100]
    nop
    ud2
BITS 32
N53:
; 13 14 8: mov [0xFFFF], ax, absent 53 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N54
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F54 - $$
    jmp near gov
BITS 16
F54:
    mov [0xFFFF], ax
    nop
    ud2
BITS 32
N54:
; 0 8: aam 0, absent 55, gates 8:task 12:bad 0:400, limit 159, SS0 10
    mov dword [NEXTA], N55
    mov edi, 0x52f88
    call near setup
    mov dword [0x52f88 + 96], 0
    mov dword [0x52f88 + 100], 0
    mov word [0x52f88 + 2], 0x400
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F55 - $$
    jmp near gov
BITS 16
F55:
    aam 0
    nop
    ud2
BITS 32
N55:
; 3 14 8: int3, absent 53 55, gates 8:task, limit 159, SS0 c8
    mov dword [NEXTA], N56
    mov edi, 0x52f90
    call near setup
    mov dword [0x54004], 0x18
    mov word [0x54008], 0xc8
    and dword [PTAB + 0x53 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F56 - $$
    jmp near gov
BITS 16
F56:
    int3
    nop
    ud2
BITS 32
N56:
; 14 8: add [0xF000], ax, absent 55, gates 8:task, limit 159, SS0 c8
    mov dword [NEXTA], N57
    mov edi, 0x52f90
    call near setup
    mov dword [0x54004], 0x4
    mov word [0x54008], 0xc8
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F57 - $$
    jmp near gov
BITS 16
F57:
    add [0xF000], ax
    nop
    ud2
BITS 32
N57:
; 13 8: mov [0xFFFF], ax, absent , gates 8:task 13:0, limit 159, SS0 10
    mov dword [NEXTA], N58
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 106], 0x0
    mov eax, F58 - $$
    jmp near gov
BITS 16
F58:
    mov [0xFFFF], ax
    nop
    ud2
BITS 32
N58:
; 13 14 again 13: int 0x55, absent 51, gates 8:task 0:task 14:task, limit 159, SS0 88
    mov dword [NEXTA], N59
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 0], 0xb00000
    mov dword [0x52f90 + 4], 0xE500
    mov dword [0x52f90 + 112], 0x780000
    mov dword [0x52f90 + 116], 0xE500
    mov word [0x54008], 0x88
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F59 - $$
    jmp near gov
BITS 16
F59:
    int 0x55
    nop
    ud2
BITS 32
N59:
; 14 14 8: int 14, absent 51, gates 8:task 14:80, limit 159, SS0 10
    mov dword [NEXTA], N60
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F60 - $$
    jmp near gov
BITS 16
F60:
    int 14
    nop
    ud2
BITS 32
N60:
; 6 12: ud2, absent , gates 8:task 12:task, limit 159, SS0 c8
    mov dword [NEXTA], N61
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 96], 0xa00000
    mov dword [0x52f90 + 100], 0xE500
    mov dword [0x54004], 0xc
    mov word [0x54008], 0xc8
    mov eax, F61 - $$
    jmp near gov
BITS 16
F61:
    ud2
    nop
    ud2
BITS 32
N61:
; 13 8: mov eax, [0xFFFD], absent , gates 8:task 13:bad 12:task, limit 159, SS0 30
    mov dword [NEXTA], N62
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 108], 0xE200
    mov dword [0x52fb8 + 96], 0xa00000
    mov dword [0x52fb8 + 100], 0xE500
    mov word [0x54008], 0x30
    mov eax, F62 - $$
    jmp near gov
BITS 16
F62:
    mov eax, [0xFFFD]
    nop
    ud2
BITS 32
N62:
; 6 13: ud2, absent , gates 8:task 6:0, limit 159, SS0 10
    mov dword [NEXTA], N63
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 50], 0x0
    mov eax, F63 - $$
    jmp near gov
BITS 16
F63:
    ud2
    nop
    ud2
BITS 32
N63:
; 0 8: div di, absent , gates 8:task 14:task, limit 159, SS0 c8
    mov dword [NEXTA], N64
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0x780000
    mov dword [0x52f90 + 116], 0xE500
    mov dword [0x54004], 0x8
    mov word [0x54008], 0xc8
    mov eax, F64 - $$
    jmp near gov
BITS 16
F64:
    div di
    nop
    ud2
BITS 32
N64:
; 13 14 again 13: int 13, absent 52, gates 8:task 12:task 13:task, limit 159, SS0 10
    mov dword [NEXTA], N65
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 96], 0xa00000
    mov dword [0x52f90 + 100], 0xE500
    mov dword [0x52f90 + 104], 0x900000
    mov dword [0x52f90 + 108], 0xE500
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F65 - $$
    jmp near gov
BITS 16
F65:
    int 13
    nop
    ud2
BITS 32
N65:
; 0 14 8: aam 0, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N66
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F66 - $$
    jmp near gov
BITS 16
F66:
    aam 0
    nop
    ud2
BITS 32
N66:
; 13 8: mov ax, [0xFFFF], absent 55, gates 8:task 13:400, limit 159, SS0 10
    mov dword [NEXTA], N67
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 106], 0x10
    mov word [0x52f98 + 106], 0x400
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F67 - $$
    jmp near gov
BITS 16
F67:
    mov ax, [0xFFFF]
    nop
    ud2
BITS 32
N67:
; 5 14 8: bound ax, [0x100], absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N68
    mov edi, 0x52fa8
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F68 - $$
    jmp near gov
BITS 16
F68:
    bound ax, [0x100]
    nop
    ud2
BITS 32
N68:
; 6: ud2, absent , gates 8:task 0:task, limit 159, SS0 10
    mov dword [NEXTA], N69
    mov edi, 0x52f88
    call near setup
    mov dword [0x52f88 + 0], 0xb00000
    mov dword [0x52f88 + 4], 0xE500
    mov eax, F69 - $$
    jmp near gov
BITS 16
F69:
    ud2
    nop
    ud2
BITS 32
N69:
; 5 13 14 8: bound ax, [0x100], absent 55, gates 8:task 5:bad, limit 159, SS0 10
    mov dword [NEXTA], N70
    mov edi, 0x52fa8
    call near setup
    mov dword [0x52fa8 + 40], 0
    mov dword [0x52fa8 + 44], 0
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F70 - $$
    jmp near gov
BITS 16
F70:
    bound ax, [0x100]
    nop
    ud2
BITS 32
N70:
; 14 14 8: int 14, absent 51 55, gates 8:task 13:task 14:80, limit 159, SS0 10
    mov dword [NEXTA], N71
    mov edi, 0x52f88
    call near setup
    mov dword [0x52f88 + 104], 0x900000
    mov dword [0x52f88 + 108], 0xE500
    mov word [0x52f88 + 114], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F71 - $$
    jmp near gov
BITS 16
F71:
    int 14
    nop
    ud2
BITS 32
N71:
; 6 14 8: ud2, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N72
    mov edi, 0x52ff8
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F72 - $$
    jmp near gov
BITS 16
F72:
    ud2
    nop
    ud2
BITS 32
N72:
; 14: mov ax, [0xF000], absent 52, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N73
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F73 - $$
    jmp near gov
BITS 16
F73:
    mov ax, [0xF000]
    nop
    ud2
BITS 32
N73:
; 13 13 8: int 13, absent 51, gates 8:task, limit 103, SS0 88
    mov dword [NEXTA], N74
    mov edi, 0x52f88
    call near setup
    mov word [IDTD], 103
    mov dword [0x54004], 0xc
    mov word [0x54008], 0x88
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F74 - $$
    jmp near gov
BITS 16
F74:
    int 13
    nop
    ud2
BITS 32
N74:
; 14 14 8: int 14, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N75
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F75 - $$
    jmp near gov
BITS 16
F75:
    int 14
    nop
    ud2
BITS 32
N75:
; 13 14 again 13: mov [0xFFFF], ax, absent 55, gates 8:task 10:400 14:task, limit 159, SS0 10
    mov dword [NEXTA], N76
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 82], 0x400
    mov dword [0x52f90 + 112], 0x780000
    mov dword [0x52f90 + 116], 0xE500
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F76 - $$
    jmp near gov
BITS 16
F76:
    mov [0xFFFF], ax
    nop
    ud2
BITS 32
N76:
; 14: add [0xF000], ax, absent 52, gates 8:task 14:task, limit 159, SS0 10
    mov dword [NEXTA], N77
    mov edi, 0x52f98
    call near setup
    mov dword [0x52f98 + 112], 0x780000
    mov dword [0x52f98 + 116], 0xE500
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F77 - $$
    jmp near gov
BITS 16
F77:
    add [0xF000], ax
    nop
    ud2
BITS 32
N77:
; 14 12: int 14, absent , gates 8:task 12:task 13:task, limit 159, SS0 c8
    mov dword [NEXTA], N78
    mov edi, 0x52ff8
    call near setup
    mov dword [0x52ff8 + 96], 0xa00000
    mov dword [0x52ff8 + 100], 0xE500
    mov dword [0x52ff8 + 104], 0x900000
    mov dword [0x52ff8 + 108], 0xE500
    mov dword [0x54004], 0x10
    mov word [0x54008], 0xc8
    mov eax, F78 - $$
    jmp near gov
BITS 16
F78:
    int 14
    nop
    ud2
BITS 32
N78:
; 0 14 8: div di, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N79
    mov edi, 0x52fc0
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F79 - $$
    jmp near gov
BITS 16
F79:
    div di
    nop
    ud2
BITS 32
N79:
; 13 13 8: int 13, absent , gates 8:task 13:400, limit 159, SS0 10
    mov dword [NEXTA], N80
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 106], 0x400
    mov eax, F80 - $$
    jmp near gov
BITS 16
F80:
    int 13
    nop
    ud2
BITS 32
N80:
; 14 14 8: int 14, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N81
    mov edi, 0x52f88
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F81 - $$
    jmp near gov
BITS 16
F81:
    int 14
    nop
    ud2
BITS 32
N81:
; 13 14 again 13: hlt, absent 55, gates 8:task 14:task, limit 159, SS0 10
    mov dword [NEXTA], N82
    mov edi, 0x52f88
    call near setup
    mov dword [0x52f88 + 112], 0x780000
    mov dword [0x52f88 + 116], 0xE500
    mov dword [0x52f88 + 112], 0x780000
    mov dword [0x52f88 + 116], 0xE500
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F82 - $$
    jmp near gov
BITS 16
F82:
    hlt
    nop
    ud2
BITS 32
N82:
; 5 14 again 5: bound ax, [0x100], absent 55, gates 8:task 14:task, limit 159, SS0 10
    mov dword [NEXTA], N83
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0x780000
    mov dword [0x52f90 + 116], 0xE500
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F83 - $$
    jmp near gov
BITS 16
F83:
    bound ax, [0x100]
    nop
    ud2
BITS 32
N83:
; 3 12 8: int3, absent , gates 8:task 11:task, limit 159, SS0 c8
    mov dword [NEXTA], N84
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 88], 0xa80000
    mov dword [0x52f90 + 92], 0xE500
    mov dword [0x54004], 0x8
    mov word [0x54008], 0xc8
    mov eax, F84 - $$
    jmp near gov
BITS 16
F84:
    int3
    nop
    ud2
BITS 32
N84:
; 6 14 8: ud2, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N85
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F85 - $$
    jmp near gov
BITS 16
F85:
    ud2
    nop
    ud2
BITS 32
N85:
; 0 14 8: div di, absent 51, gates 8:task, limit 159, SS0 88
    mov dword [NEXTA], N86
    mov edi, 0x52ff8
    call near setup
    mov word [0x54008], 0x88
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F86 - $$
    jmp near gov
BITS 16
F86:
    div di
    nop
    ud2
BITS 32
N86:
; 14 13 14 8: int 14, absent 55, gates 8:task 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N87
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 116], 0xE200
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F87 - $$
    jmp near gov
BITS 16
F87:
    int 14
    nop
    ud2
BITS 32
N87:
; 6 10 8: ud2, absent , gates 8:task 13:bad, limit 159, SS0 400
    mov dword [NEXTA], N88
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 104], 0
    mov dword [0x52f90 + 108], 0
    mov word [0x54008], 0x400
    mov eax, F88 - $$
    jmp near gov
BITS 16
F88:
    ud2
    nop
    ud2
BITS 32
N88:
; 0 8: div di, absent , gates 8:task 0:400 14:task, limit 159, SS0 10
    mov dword [NEXTA], N89
    mov edi, 0x52fc0
    call near setup
    mov word [0x52fc0 + 2], 0x400
    mov dword [0x52fc0 + 112], 0x780000
    mov dword [0x52fc0 + 116], 0xE500
    mov eax, F89 - $$
    jmp near gov
BITS 16
F89:
    div di
    nop
    ud2
BITS 32
N89:
; 0 14 8: aam 0, absent 51, gates 8:task 10:task, limit 159, SS0 88
    mov dword [NEXTA], N90
    mov edi, 0x52f88
    call near setup
    mov dword [0x52f88 + 80], 0x980000
    mov dword [0x52f88 + 84], 0xE500
    mov word [0x54008], 0x88
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F90 - $$
    jmp near gov
BITS 16
F90:
    aam 0
    nop
    ud2
BITS 32
N90:
; 0 14 8: aam 0, absent 51 53 55, gates 8:task 0:80, limit 159, SS0 10
    mov dword [NEXTA], N91
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 2], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x53 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F91 - $$
    jmp near gov
BITS 16
F91:
    aam 0
    nop
    ud2
BITS 32
N91:
; 0 14 8: aam 0, absent 51, gates 8:task 14:80, limit 159, SS0 88
    mov dword [NEXTA], N92
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 114], 0x80
    mov word [0x54008], 0x88
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F92 - $$
    jmp near gov
BITS 16
F92:
    aam 0
    nop
    ud2
BITS 32
N92:
; 13 14 8: mov eax, [0xFFFD], absent 51, gates 8:task, limit 159, SS0 c8
    mov dword [NEXTA], N93
    mov edi, 0x52f90
    call near setup
    mov dword [0x54004], 0x10
    mov word [0x54008], 0xc8
    and dword [PTAB + 0x51 * 4], ~1
    mov eax, F93 - $$
    jmp near gov
BITS 16
F93:
    mov eax, [0xFFFD]
    nop
    ud2
BITS 32
N93:
; 3 13: int3, absent , gates 8:task 13:task 3:bad, limit 159, SS0 10
    mov dword [NEXTA], N94
    mov edi, 0x52f88
    call near setup
    mov dword [0x52f88 + 104], 0x900000
    mov dword [0x52f88 + 108], 0xE500
    mov word [0x52f88 + 28], 0xE200
    mov eax, F94 - $$
    jmp near gov
BITS 16
F94:
    int3
    nop
    ud2
BITS 32
N94:
; 5 14 8: bound ax, [0x100], absent 53 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N95
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x53 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F95 - $$
    jmp near gov
BITS 16
F95:
    bound ax, [0x100]
    nop
    ud2
BITS 32
N95:
; 0 14 8: div di, absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N96
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F96 - $$
    jmp near gov
BITS 16
F96:
    div di
    nop
    ud2
BITS 32
N96:
; 5 14 8: bound ax, [0x100], absent 55, gates 8:task 14:bad, limit 159, SS0 10
    mov dword [NEXTA], N97
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 116], 0xE200
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F97 - $$
    jmp near gov
BITS 16
F97:
    bound ax, [0x100]
    nop
    ud2
BITS 32
N97:
; 14: mov [0xF000], ax, absent 52 55, gates 8:task 14:task, limit 159, SS0 10
    mov dword [NEXTA], N98
    mov edi, 0x52f90
    call near setup
    mov dword [0x52f90 + 112], 0x780000
    mov dword [0x52f90 + 116], 0xE500
    and dword [PTAB + 0x52 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F98 - $$
    jmp near gov
BITS 16
F98:
    mov [0xF000], ax
    nop
    ud2
BITS 32
N98:
; 14 14 8: int 14, absent 51 52, gates 8:task, limit 159, SS0 88
    mov dword [NEXTA], N99
    mov edi, 0x52ff8
    call near setup
    mov word [0x54008], 0x88
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F99 - $$
    jmp near gov
BITS 16
F99:
    int 14
    nop
    ud2
BITS 32
N99:
; 13 8: mov eax, [0xFFFD], absent , gates 8:task, limit 159, SS0 c8
    mov dword [NEXTA], N100
    mov edi, 0x52ff8
    call near setup
    mov dword [0x54004], 0xc
    mov word [0x54008], 0xc8
    mov eax, F100 - $$
    jmp near gov
BITS 16
F100:
    mov eax, [0xFFFD]
    nop
    ud2
BITS 32
N100:
; 0 8: div di, absent , gates 8:task 0:68, limit 159, SS0 10
    mov dword [NEXTA], N101
    mov edi, 0x52fa8
    call near setup
    mov word [0x52fa8 + 2], 0x68
    mov eax, F101 - $$
    jmp near gov
BITS 16
F101:
    div di
    nop
    ud2
BITS 32
N101:
; 6 14 again 6: ud2, absent 52, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N102
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x52 * 4], ~1
    mov eax, F102 - $$
    jmp near gov
BITS 16
F102:
    ud2
    nop
    ud2
BITS 32
N102:
; 5 14 8: bound ax, [0x100], absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N103
    mov edi, 0x52f90
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F103 - $$
    jmp near gov
BITS 16
F103:
    bound ax, [0x100]
    nop
    ud2
BITS 32
N103:
; 13 13 8: int 13, absent 53 55, gates 8:task, limit 79, SS0 10
    mov dword [NEXTA], N104
    mov edi, 0x52f90
    call near setup
    mov word [IDTD], 79
    and dword [PTAB + 0x53 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F104 - $$
    jmp near gov
BITS 16
F104:
    int 13
    nop
    ud2
BITS 32
N104:
; 5 14 8: bound ax, [0x100], absent 51 55, gates 8:task 10:80, limit 159, SS0 10
    mov dword [NEXTA], N105
    mov edi, 0x52f90
    call near setup
    mov word [0x52f90 + 82], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F105 - $$
    jmp near gov
BITS 16
F105:
    bound ax, [0x100]
    nop
    ud2
BITS 32
N105:
; 13 14 8: lgdt [0], absent 51 55, gates 8:task 13:80, limit 159, SS0 10
    mov dword [NEXTA], N106
    mov edi, 0x52f88
    call near setup
    mov word [0x52f88 + 106], 0x80
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F106 - $$
    jmp near gov
BITS 16
F106:
    lgdt [0]
    nop
    ud2
BITS 32
N106:
; 3 14 8: int3, absent 51 55, gates 8:task 13:80, limit 79, SS0 10
    mov dword [NEXTA], N107
    mov edi, 0x52fb8
    call near setup
    mov word [0x52fb8 + 106], 0x80
    mov word [IDTD], 79
    and dword [PTAB + 0x51 * 4], ~1
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F107 - $$
    jmp near gov
BITS 16
F107:
    int3
    nop
    ud2
BITS 32
N107:
; 6 14 8: ud2, absent 55, gates 8:task 12:80, limit 159, SS0 10
    mov dword [NEXTA], N108
    mov edi, 0x52f98
    call near setup
    mov word [0x52f98 + 98], 0x80
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F108 - $$
    jmp near gov
BITS 16
F108:
    ud2
    nop
    ud2
BITS 32
N108:
; 13 14 8: mov ax, [0xFFFF], absent 55, gates 8:task, limit 159, SS0 10
    mov dword [NEXTA], N109
    mov edi, 0x52f98
    call near setup
    and dword [PTAB + 0x55 * 4], ~1
    mov eax, F109 - $$
    jmp near gov
BITS 16
F109:
    mov ax, [0xFFFF]
    nop
    ud2
BITS 32
N109:
    call near done

    mov al, 1
    out STATUS_PORT, al
    hlt
