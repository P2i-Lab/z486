; p2i_tskcpl2: as p2i_tskcpl, a new task whose stack or data segment is not present: the third fault is taken on its inner stack (tskcpl). The words
; demanded are ours (the i5 was not asked).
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

; int3, SS0 beyond the GDT from 3; task: level 3, SS not present, k 0; third fault 12
    mov dword [NEXTA], N0
    push dword 2
    popfd
    mov esi, CODE_BASE + gn
    mov edi, GDT
    mov ecx, (gne - gn) / 4
    rep movsd
    mov ax, 0x50
    ltr ax
    mov ebx, cr0
    and ebx, ~8
    mov cr0, ebx
    mov edi, 0x52f90
    call near setup
    mov dword [TSS], 0
    mov dword [TSS + 0x24], 2
    mov dword [0x52fd0], 0x00080000 + stubs - $$ + 128
    mov dword [0x52fd4], 0x0000EE00
    mov dword [0x52fe0], 0x980000
    mov dword [0x52fe4], 0xE500
    mov dword [0x60c04], 0x26F00
    mov dword [0x60c08], 0x10
    mov dword [0x60c60], 0
    mov dword [0x60c20], 0x100
    mov dword [0x60c24], 0x2
    mov dword [0x60c38], 0x3a000
    mov dword [0x60c48], 0x4b
    mov dword [0x60c4c], 0x23
    mov dword [0x60c50], 0x2b
    mov dword [0x60c54], 0x4b
    mov word [0x54008], 0x400
    mov eax, F0 - $$
    jmp near go3
F0:
    int3
    nop
    ud2
N0:
; int3, SS0 beyond the GDT from v; task: level 3, SS not present, k 0; third fault 12
    mov dword [NEXTA], N1
    push dword 2
    popfd
    mov esi, CODE_BASE + gn
    mov edi, GDT
    mov ecx, (gne - gn) / 4
    rep movsd
    mov ax, 0x50
    ltr ax
    mov ebx, cr0
    and ebx, ~8
    mov cr0, ebx
    mov edi, 0x52f90
    call near setup
    mov dword [TSS], 0
    mov dword [TSS + 0x24], 2
    mov dword [0x52fd0], 0x00080000 + stubs - $$ + 128
    mov dword [0x52fd4], 0x0000EE00
    mov dword [0x52fe0], 0x980000
    mov dword [0x52fe4], 0xE500
    mov dword [0x60c04], 0x26F00
    mov dword [0x60c08], 0x10
    mov dword [0x60c60], 0
    mov dword [0x60c20], 0x100
    mov dword [0x60c24], 0x2
    mov dword [0x60c38], 0x3a000
    mov dword [0x60c48], 0x4b
    mov dword [0x60c4c], 0x23
    mov dword [0x60c50], 0x2b
    mov dword [0x60c54], 0x4b
    mov word [0x54008], 0x400
    mov eax, F1 - $$
    jmp near gov
BITS 16
F1:
    int3
    nop
BITS 32
    ud2
N1:
; int3, SS0 beyond the GDT from 3; task: level 3, DS not present, k 0; third fault 11
    mov dword [NEXTA], N2
    push dword 2
    popfd
    mov esi, CODE_BASE + gn
    mov edi, GDT
    mov ecx, (gne - gn) / 4
    rep movsd
    mov ax, 0x50
    ltr ax
    mov ebx, cr0
    and ebx, ~8
    mov cr0, ebx
    mov edi, 0x52f90
    call near setup
    mov dword [TSS], 0
    mov dword [TSS + 0x24], 2
    mov dword [0x52fd0], 0x00080000 + stubs - $$ + 128
    mov dword [0x52fd4], 0x0000EE00
    mov dword [0x52fe0], 0x980000
    mov dword [0x52fe4], 0xE500
    mov dword [0x60c04], 0x26F00
    mov dword [0x60c08], 0x10
    mov dword [0x60c60], 0
    mov dword [0x60c20], 0x100
    mov dword [0x60c24], 0x2
    mov dword [0x60c38], 0x3a000
    mov dword [0x60c48], 0x4b
    mov dword [0x60c4c], 0x23
    mov dword [0x60c50], 0x4b
    mov dword [0x60c54], 0x2b
    mov word [0x54008], 0x400
    mov eax, F2 - $$
    jmp near go3
F2:
    int3
    nop
    ud2
N2:
; int3, SS0 beyond the GDT from v; task: level 3, DS not present, k 0; third fault 11
    mov dword [NEXTA], N3
    push dword 2
    popfd
    mov esi, CODE_BASE + gn
    mov edi, GDT
    mov ecx, (gne - gn) / 4
    rep movsd
    mov ax, 0x50
    ltr ax
    mov ebx, cr0
    and ebx, ~8
    mov cr0, ebx
    mov edi, 0x52f90
    call near setup
    mov dword [TSS], 0
    mov dword [TSS + 0x24], 2
    mov dword [0x52fd0], 0x00080000 + stubs - $$ + 128
    mov dword [0x52fd4], 0x0000EE00
    mov dword [0x52fe0], 0x980000
    mov dword [0x52fe4], 0xE500
    mov dword [0x60c04], 0x26F00
    mov dword [0x60c08], 0x10
    mov dword [0x60c60], 0
    mov dword [0x60c20], 0x100
    mov dword [0x60c24], 0x2
    mov dword [0x60c38], 0x3a000
    mov dword [0x60c48], 0x4b
    mov dword [0x60c4c], 0x23
    mov dword [0x60c50], 0x4b
    mov dword [0x60c54], 0x2b
    mov word [0x54008], 0x400
    mov eax, F3 - $$
    jmp near gov
BITS 16
F3:
    int3
    nop
BITS 32
    ud2
N3:
    push dword 2
    popfd
    mov esi, CODE_BASE + gn
    mov edi, GDT
    mov ecx, (gne - gn) / 4
    rep movsd
    mov ax, 0x50
    ltr ax
    call near done

    mov al, 1
    out STATUS_PORT, al
    hlt
