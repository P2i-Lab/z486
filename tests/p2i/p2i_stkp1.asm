; p2i_stkp1: level 3: every stack instruction at 14 places beside the edge of an absent or read-only page, 1 of 4: the instruction begins again as if
; nothing had happened. The words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 900 901 902 903 904 a00 a01 a02
; a03 a04 (hexadecimal): the write bit of a read-modify-write's page fault, and CR2 of a frame or a descriptor, which a 486 may give otherwise; the
; order of a frame's two pages.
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
; h_stkp1: level 3 on a flat stack, one or both pages around 45000h absent or read only: every stack instruction at 14 places beside the edge. The handler at level 0
; mends the page that is asked for and goes back: the instruction must begin again as if nothing had happened. A group (instruction, pages): CA00iimm, then per place
; three words: a hash of the events (vector, error code, page of CR2, EIP, ESP, registers, flags), one of CR2 itself, one of the end (registers, flags, ESP, memory, x87).
PART  equ 1
%define NGDT 0x2C000
%define NIDT 0x2D000
%define TSSB 0x2E000
%define OPER 0x24100
EDGE  equ 0x45000
VS    equ 0x24000
VH1   equ 0x24004
VH2   equ 0x24008
VH3   equ 0x2400C
VN    equ 0x24010
VI    equ 0x24014
VM    equ 0x24018
VD    equ 0x2401C
VSP   equ 0x24020
VT    equ 0x24030
FRM   equ 0x24180
    jmp strict near xgo
%macro VV 2                          ; vector, 1 = the processor pushes an error code
xv%1:
%if %2 = 0
    push dword 0
%endif
    push dword %1
    jmp strict near xcom
%endmacro
    VV 1, 0
    VV 5, 0
    VV 8, 1
    VV 10, 1
    VV 11, 1
    VV 12, 1
    VV 13, 1
    VV 14, 1
    VV 17, 1
    VV 49, 0
hh: ; EAX into the hash at EDI
    rol dword [edi], 5
    add [edi], eax
    ret
hregs:                               ; the registers of the image at EBP but ESP, the flags but RF, ES
    mov eax, [ebp]
    call hh
    mov eax, [ebp + 4]
    call hh
    mov eax, [ebp + 8]
    call hh
    mov eax, [ebp + 16]
    call hh
    mov eax, [ebp + 20]
    call hh
    mov eax, [ebp + 24]
    call hh
    mov eax, [ebp + 28]
    call hh
    mov eax, [ebp + 48]
    and eax, 0x7ED5
    call hh
    movzx eax, word [ebp - 8]
    call hh
    ret
xcom:                                ; vector, error code, EIP, CS, EFLAGS, ESP, SS
    pushad
    push ds
    push es
    mov cx, 0x10
    mov ds, cx
    mov es, cx
    cld
    lea ebp, [esp + 8]
    cmp dword [ebp + 32], 49
    je strict near .end
    mov edi, VH1
    mov eax, [ebp + 32]
    shl eax, 24
    or eax, [ebp + 36]
    call hh
    cmp dword [ebp + 32], 14
    jne .nc
    mov eax, cr2
    shr eax, 12
    call hh
    mov edi, VH2
    mov eax, cr2
    call hh
    mov edi, VH1
.nc:
    mov eax, [ebp + 40]
    sub eax, [VS]
    call hh
    mov eax, [ebp + 52]
    call hh
    call hregs
    cmp dword [ebp + 32], 14
    jne .end
    dec dword [VN]
    js .end
    mov ebx, cr2
    mov eax, ebx
    shr eax, 12
    cmp eax, 0x44
    je .ok
    cmp eax, 0x45
    jne .end
.ok:
    or dword [PTAB + eax * 4], 7
    invlpg [ebx]
    pop es
    pop ds
    popad
    add esp, 8
    iretd
.end:
    mov dword [PTAB + 0x44 * 4], 0x44007
    mov dword [PTAB + 0x45 * 4], 0x45007
    invlpg [0x44000]
    invlpg [0x45000]
    mov edi, VH3
    mov eax, [ebp + 32]
    call hh
    mov eax, [ebp + 52]
    call hh
    call hregs
    mov esi, EDGE - 0x60
    mov ecx, 0x30
.m: mov eax, [esi]
    call hh
    add esi, 4
    dec ecx
    jnz .m
    mov eax, [OPER]
    call hh
    mov eax, [OPER + 4]
    call hh
    mov eax, [OPER + 8]
    call hh
    xor eax, eax
    fnstsw ax
    and eax, 0x3800
    call hh
    fnclex
    fstp tword [VT]
    mov eax, [VT]
    call hh
    mov eax, [VT + 4]
    call hh
    movzx eax, word [VT + 8]
    call hh
    mov eax, [VH1]
    out DATA_PORT, eax
    mov eax, [VH2]
    out DATA_PORT, eax
    mov eax, [VH3]
    out DATA_PORT, eax
    mov esp, 0x38000
    jmp strict near lnext
xint:                                ; level 3: the end of a case
    int 49
    nop
%assign NI 0
%macro II 3+                         ; 0 = goes down from the edge, 1 = goes up to it, 2 = LEAVE (EBP at the edge); the first double word on the stack (kind 1); the instruction
    align 16, nop
L%[NI]: %3
    int 49
    nop
%xdefine KI%[NI] %1
%xdefine PI%[NI] %2
%assign NI NI + 1
%endmacro
%if PART = 1
    II 0, 0, push eax
    II 0, 0, push ax
    II 0, 0, push byte 5
    II 0, 0, push dword 0x12345678
    II 0, 0, push word 0x1234
    II 0, 0, push dword [OPER]
    II 0, 0, push word [OPER]
    II 0, 0, push ds
    II 0, 0, db 0x66, 0x1E
    II 0, 0, pushad
    II 0, 0, pushaw
    II 0, 0, pushfd
    II 0, 0, pushfw
    II 0, 0, push esp
    II 0, 0, push dword [esp + 4]
%elif PART = 2
    II 0, 0, call xint
    II 0, 0, call dword [OPER]
    II 0, 0, call esi
    II 0, 0, call 0x53:xint
    II 0, 0, call far [OPER]
    II 0, 0, enter 0, 0
    II 0, 0, enter 8, 0
    II 0, 0, enter 8, 1
    II 0, 0, enter 8, 3
    II 0, 0, enter 16, 2
    II 0, 0, int 50
    II 0, 0, ud2
    II 0, 0, div dword [OPER + 8]
    II 0, 0, mov [esp - 4], eax
    II 0, 0, add [esp - 6], eax
    II 0, 0, fstp tword [esp - 10]
%elif PART = 3
    II 1, 0x11223344, pop eax
    II 1, 0x11223344, pop ax
    II 1, 0x11223344, pop dword [OPER]
    II 1, 0x11223344, pop word [OPER]
    II 1, 0x0000005B, pop es
    II 1, 0x0000005B, db 0x66, 0x07
    II 1, 0x11223344, popad
    II 1, 0x11223344, popaw
    II 1, 0x00003247, popfd
    II 1, 0x00003247, popfw
    II 1, 0x00024100, pop esp
    II 1, 0x11223344, pop dword [esp + 4]
    II 2, 0x11223344, leave
    II 1, xint, ret
    II 1, xint, ret 4
    II 1, xint, retf
    II 1, xint, retf 8
    II 1, xint, iretd
%else
    II 1, 0x11223344, mov eax, [esp]
    II 1, 0x11223344, add [esp + 2], eax
    II 1, 0x11223344, xchg [esp], eax
    II 1, 0x11223344, fld tword [esp]
    II 1, 0x11223344, fld qword [esp]
    II 1, 0x11223344, fld dword [esp]
    II 1, 0x11223344, fstp qword [esp]
    II 1, 0x11223344, fild qword [esp]
    II 1, 0x11223344, fbstp [esp]
    II 1, 0x0000005B, les esi, [esp - 4]
    II 1, 0x00000005, bound eax, [esp]
    II 1, 0x11223344, cmpxchg [esp], ecx
    II 1, 0x11223344, shld [esp], eax, 5
    II 1, 0x11223344, bts dword [esp], 9
    II 1, 0x11223344, sgdt [esp]
%endif
    align 16, nop
dtab: db 0, 1, 2, 3, 4, 5, 6, 8, 10, 12, 16, 22, 28, 32
%macro TT 1
    dd L%[%1], KI%[%1], PI%[%1], 0
%endmacro
    align 16, db 0
itab:
%assign KK 0
%rep NI
    TT KK
%assign KK KK + 1
%endrep
xgo:
    mov esi, CODE_BASE + gdt
    mov edi, NGDT
    mov ecx, 20
    cld
    rep movsd
    mov ecx, 60
    xor eax, eax
    rep stosd
    mov dword [NGDT + 0x50], 0x0000FFFF     ; 50 code, level 3, 32 bits, this program (53h)
    mov dword [NGDT + 0x54], 0x00CFFB01
    mov dword [NGDT + 0x58], 0x0000FFFF     ; 58 flat data, level 3 (5Bh)
    mov dword [NGDT + 0x5C], 0x00CFF300
    mov dword [NGDT + 0x70], 0x00000067 | ((TSSB & 0xFFFF) << 16) ; 70 the TSS
    mov dword [NGDT + 0x74], 0x00008900 | (TSSB >> 16)
    mov word [0x24200], 0x77
    mov dword [0x24202], NGDT
    lgdt [0x24200]
    mov edi, NIDT
    mov ecx, 0x80
    xor eax, eax
    rep stosd
%macro GT 1
    mov dword [NIDT + %1 * 8], 0x00080000 + xv%1
    mov dword [NIDT + %1 * 8 + 4], 0x0000EE00
%endmacro
%macro GS 1                                 ; to level 3 itself
    mov dword [NIDT + %1 * 8], 0x00530000 + xint
    mov dword [NIDT + %1 * 8 + 4], 0x0000EE00
%endmacro
    GS 0
    GT 1
    GT 5
    GS 6
    GT 8
    GT 10
    GT 11
    GT 12
    GT 13
    GT 14
    GT 17
    GT 49
    GS 50
    mov word [0x24208], 0x1FF
    mov dword [0x2420A], NIDT
    lidt [0x24208]
    mov edi, TSSB
    mov ecx, 26
    xor eax, eax
    rep stosd
    mov dword [TSSB + 4], 0x37000
    mov dword [TSSB + 8], 0x10
    mov dword [TSSB + 0x64], 0x00680000
    mov ax, 0x70
    ltr ax
    mov dword [VI], 0
li: mov dword [VM], 0
lm: mov eax, [VI]
    shl eax, 8
    or eax, [VM]
    or eax, 0xCA000000
    out DATA_PORT, eax
    mov dword [VD], 0
ld: mov dword [PTAB + 0x44 * 4], 0x44007
    mov dword [PTAB + 0x45 * 4], 0x45007
    invlpg [0x44000]
    invlpg [0x45000]
    mov edi, EDGE - 0x60
    mov ecx, 0x30
.f: lea eax, [edi + 0x5A000000]
    mov [edi], eax
    add edi, 4
    dec ecx
    jnz .f
    mov dword [OPER], xint
    mov dword [OPER + 4], 0x53
    mov dword [OPER + 8], 0
    mov dword [FRM], 0xF0F1F2F3
    mov dword [FRM - 4], 0xE0E1E2E3
    mov dword [FRM - 8], 0xD0D1D2D3
    mov dword [FRM + 4], 0xC0C1C2C3
    mov eax, [VD]
    movzx eax, byte [CODE_BASE + dtab + eax]
    mov ecx, [VI]
    shl ecx, 4
    mov edx, EDGE
    cmp dword [CODE_BASE + itab + ecx + 4], 0
    jne .u
    add edx, eax
    jmp short .v
.u: sub edx, eax
    mov eax, [CODE_BASE + itab + ecx + 8]
    mov [edx], eax
    mov dword [edx + 4], 0x53
    mov dword [edx + 8], 0x3247
.v: mov [VSP], edx
    mov eax, [CODE_BASE + itab + ecx]
    mov [VS], eax
    mov dword [VH1], 0
    mov dword [VH2], 0
    mov dword [VH3], 0
    mov dword [VN], 8
    fninit
    fldpi
    fld1
    fldpi
    mov eax, [VM]                           ; the pages: 0 lower absent, 1 upper absent, 2 both, 3 lower read only, 4 upper read only
    cmp eax, 1
    je .m1
    cmp eax, 3
    je .m3
    cmp eax, 4
    je .m4
    mov dword [PTAB + 0x44 * 4], 0x44006
    cmp eax, 2
    jne .mo
.m1: mov dword [PTAB + 0x45 * 4], 0x45006
    jmp short .mo
.m3: mov dword [PTAB + 0x44 * 4], 0x44005
    jmp short .mo
.m4: mov dword [PTAB + 0x45 * 4], 0x45005
.mo:
    invlpg [0x44000]
    invlpg [0x45000]
    mov ebp, FRM
    cmp dword [CODE_BASE + itab + ecx + 4], 2
    jne .nl
    mov ebp, edx
    mov edx, FRM
.nl:
    push dword 0x5B
    push edx
    push dword 0x3002
    push dword 0x53
    push dword [VS]
    mov ax, 0x5B
    mov ds, ax
    mov es, ax
    mov eax, 0xA1A2A3A4
    mov ebx, 0xB1B2B3B4
    mov ecx, 0xC1C2C3C4
    mov edx, 0xD1D2D3D4
    mov esi, xint
    mov edi, 0x71727374
    iretd
lnext:
    inc dword [VD]
    cmp dword [VD], 14
    jb strict near ld
    inc dword [VM]
%if PART <= 2
    cmp dword [VM], 5
%else
    cmp dword [VM], 3
%endif
    jb strict near lm
    inc dword [VI]
    cmp dword [VI], NI
    jb strict near li
    mov eax, 0
    mov cr2, eax

    mov al, 1
    out STATUS_PORT, al
    hlt
