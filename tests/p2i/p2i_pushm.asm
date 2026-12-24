; p2i_pushm: PUSH of a memory operand: every size, address form and stack, faults of its read and of its write, the operand on the stack itself
; (pushm). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_pushm: PUSH m from level 3 code: every place of its operand and of its slot, what follows it, and a read or a store that the segment or the
; page refuses. Each case: the vector that ended it (30h: none), error code, EIP from the case's first instruction, CS, flags, ESP, SS, CR2, DR6,
; EBX, ECX, then six dwords of the stack from 16 bytes below ESP's first value
    jmp near body
GN  equ 0x2C000
TS  equ 0x2D000
IVT equ 0x2E000
WV  equ 0x20700                             ; 0 where the case goes on, 4 its first instruction, 8 the stack to show
OP  equ 0x20800
align 8
gn: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC TS, 0x67, 0x89, 0x0                ; 18
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 20 code, level 3 (23)
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 28 data, level 3 (2B)
    DESC 0x30000, 0x0FFFF, 0xF3, 0x0        ; 30 stack, level 3, 16 bits (33)
    DESC 0x34000, 0x00FFF, 0xF3, 0x4        ; 38 stack, level 3, 32 bits, 4 KB (3B)
gne:
gnd: dw gne - gn - 1
    dd GN
ind: dw 0x31 * 8 - 1
    dd IVT
%macro HND 3                                ; name, vector, 1: with an error code
%1:
%if !%3
    push dword 0
%endif
    push dword %2
    jmp near hall
%endmacro
    HND v01, 0x01, 0
    HND v06, 0x06, 0
    HND v0b, 0x0B, 1
    HND v0c, 0x0C, 1
    HND v0d, 0x0D, 1
    HND v0e, 0x0E, 1
    HND v30, 0x30, 0
hall:
    pushad
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov eax, [esp + 32]
    or eax, 0xE0000000
    out DATA_PORT, eax
    mov eax, [esp + 36]
    out DATA_PORT, eax
    mov eax, [esp + 40]
    sub eax, [WV + 4]
    out DATA_PORT, eax
    mov eax, [esp + 44]
    out DATA_PORT, eax
    mov eax, [esp + 48]
    out DATA_PORT, eax
    mov eax, [esp + 52]
    out DATA_PORT, eax
    mov eax, [esp + 56]
    out DATA_PORT, eax
    mov eax, cr2
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    mov eax, [esp + 16]
    out DATA_PORT, eax
    mov eax, [esp + 24]
    out DATA_PORT, eax
    mov esp, 0x37000
    jmp dword [WV]
prep:                                       ; the pattern on the stack, the operands, every page there
    mov edi, [WV + 8]
    mov ecx, 6
    mov eax, 0xA5000001
.p: mov [edi], eax
    add edi, 4
    inc eax
    dec ecx
    jnz .p
    mov dword [OP], 0x11223344
    mov dword [OP + 4], 0x55667788
    mov dword [OP + 8], 0x99AABBCC
    mov dword [OP + 12], 0xDDEEFF00
    mov dword [OP + 16], 0
    mov dword [OP + 32], tgt
    mov dword [0x21FFC], 0x0BADCAFE
    mov dword [0x22000], 0x600DF00D
    ret
pages:
    mov dword [PTAB + 0x21 * 4], 0x21007
    mov dword [PTAB + 0x22 * 4], 0x22007
    mov dword [PTAB + 0x34 * 4], 0x34007
    mov dword [PTAB + 0x35 * 4], 0x35007
    mov dword [PTAB + 0x30 * 4], 0x30007
    mov dword [PTAB + 0x3F * 4], 0x3F007
    mov eax, cr3
    mov cr3, eax
    ret
show:
    call pages
    xor eax, eax
    mov dr7, eax
    mov esi, [WV + 8]
    mov ecx, 6
.s: mov eax, [esi]
    out DATA_PORT, eax
    add esi, 4
    dec ecx
    jnz .s
    ret
tgt: mov ebx, 0x7A67E7
    mov ecx, [esp]
    int 0x30
sub1: mov ebx, [esp + 4]
    int 0x30
; SS, its base, ESP, flags, what the tables hold (a macro), the instructions
%macro C3 6+
    BEGIN
    mov dword [WV + 8], ((%2) + (%3) - 16) & 0x7FFFF
    call prep
    %5
    mov eax, cr3
    mov cr3, eax
    mov dword [WV], %%r
    mov dword [WV + 4], %%i
    mov ebx, 0x0B0B0B0B
    mov ecx, 0x0C0C0C0C
    mov esi, OP
    mov ebp, 0x34F00
    push dword %1
    push dword %3
    push dword %4
    push dword 0x23
    push dword %%i
    mov ax, 0x2B
    mov ds, ax
    mov es, ax
    xor eax, eax
    iretd
%%i:
    %6
    int 0x30
%%r: call show
%endmacro
%macro PG 2
    mov dword [PTAB + (%1) * 4], ((%1) << 12) + (%2)
%endmacro
%macro BP 3                                 ; DR0, DR1, DR7
    mov eax, %1
    mov dr0, eax
    mov eax, %2
    mov dr1, eax
    mov eax, %3
    mov dr7, eax
%endmacro
%macro N1 1+                                ; flat stack
    C3 0x2B, 0, 0x34F80, 0x202, nop, {%1}
%endmacro
%macro N2 2+                                ; PUSH m, then another instruction
    BEGIN
    mov dword [WV + 8], 0x34F70
    call prep
    mov dword [WV], %%r
    mov dword [WV + 4], %%i
    mov ebx, 0x0B0B0B0B
    mov ecx, 0x0C0C0C0C
    mov esi, OP
    mov ebp, 0x34F00
    push dword 0x2B
    push dword 0x34F80
    push dword 0x246
    push dword 0x23
    push dword %%i
    mov ax, 0x2B
    mov ds, ax
    mov es, ax
    xor eax, eax
    iretd
%%i:
    push %1
    %2
    int 0x30
%%r: call show
%endmacro
body:
    cld
    mov esi, CODE_BASE + gn
    mov edi, GN
    mov ecx, 16
    rep movsd
    mov edi, TS
    mov ecx, 26
    xor eax, eax
    rep stosd
    mov dword [TS + 4], 0x37000
    mov dword [TS + 8], 0x10
    mov dword [TS + 0x64], 0x00680000
    mov edi, IVT
    mov ecx, 0x31 * 2
    rep stosd
%macro IG 3
    mov dword [IVT + (%1) * 8], 0x00080000 + (%2)
    mov dword [IVT + (%1) * 8 + 4], (%3) << 8
%endmacro
    IG 0x01, v01, 0x8E
    IG 0x06, v06, 0x8E
    IG 0x0B, v0b, 0x8E
    IG 0x0C, v0c, 0x8E
    IG 0x0D, v0d, 0x8E
    IG 0x0E, v0e, 0x8E
    IG 0x30, v30, 0xEE
    lgdt [cs:gnd]
    lidt [cs:ind]
    mov esp, 0x37000
    mov ax, 0x18
    ltr ax
    call pages
    ; ---- the operand's place, then the operand on the stack itself
    N1 push dword [OP]
    N1 push dword [OP + 1]
    N1 push dword [OP + 2]
    N1 push dword [OP + 3]
    N1 push word [OP]
    N1 push word [OP + 1]
    N1 push word [OP + 3]
    N1 push dword [esi + 8]
    N1 push dword [esi + ecx - 0x0C0C0C0C + 4]
    N1 push dword [esp]
    N1 push dword [esp + 4]
    N1 push dword [esp - 4]
    N1 push dword [esp - 2]
    N1 push dword [esp - 3]
    N1 push word [esp]
    N1 push word [esp - 2]
    N1 push word [esp - 1]
    N1 push dword [ebp + 0x80]
    N1 push dword [ebp + 0x7C]
    N1 push dword [0x21FFE]
    N1 push word [0x21FFF]
    N1 push dword [es:esi + 4]
    N1 push dword [cs:esi - CODE_BASE + 4]
    ; ---- what follows it
    N2 dword [OP], pop ebx
    N2 dword [OP], pop dword [OP + 16]
    N2 dword [OP], pop dword [esp + 4]
    N2 dword [OP], mov ebx, [esp]
    N2 dword [OP], mov ebx, [esp + 4]
    N2 dword [OP], mov bx, [esp + 2]
    N2 dword [OP], push dword [OP + 4]
    N2 dword [OP], push dword [esp]
    N2 dword [OP], push dword [esp + 4]
    N2 dword [OP], push ebx
    N2 dword [OP], push esp
    N2 dword [OP], push word [OP + 4]
    N2 dword [OP], push byte 0x55
    N2 dword [OP], pushfd
    N2 dword [OP], pushad
    N2 dword [OP], lea ebx, [esp + 8]
    N2 dword [OP], mov ebx, esp
    N2 dword [OP], add esp, 4
    N2 dword [OP], sub esp, 8
    N2 dword [OP], inc esp
    N2 dword [OP], mov esp, ebp
    N2 dword [OP], leave
    N2 dword [OP], enter 8, 0
    N2 dword [OP], xchg ebx, [esp]
    N2 dword [OP], add dword [esp], 1
    N2 dword [OP], add ebx, [esp]
    N2 dword [OP], fild dword [esp]
    N2 dword [OP], mov [esp], ebx
    N2 dword [OP], mov [OP], esp
    N2 dword [OP + 32], ret
    N2 dword [OP + 32], ret 4
    N2 dword [OP], call sub1
    N2 word [OP], pop bx
    N2 word [OP], push word [OP + 2]
    N2 word [OP], mov ebx, [esp]
    N2 word [OP], pop ebx
    ; ---- the segment's limit and the width of the stack
%macro LB 2                                 ; the 4 KB stack
    C3 0x3B, 0x34000, %1, 0x202, nop, %2
%endmacro
    LB 4, push dword [OP]
    LB 3, push dword [OP]
    LB 2, push dword [OP]
    LB 1, push dword [OP]
    LB 0, push dword [OP]
    LB 0x1000, push dword [OP]
    LB 0x1001, push dword [OP]
    LB 0x1003, push dword [OP]
    LB 0x1004, push dword [OP]
    LB 2, push word [OP]
    LB 1, push word [OP]
    LB 0, push word [OP]
    LB 0x1001, push word [OP]
    LB 0x1002, push word [OP]
%macro L6 2                                 ; the 16-bit stack: ESP's upper half stays
    C3 0x33, 0x30000, %1, 0x202, nop, %2
%endmacro
    L6 0x00010004, push dword [OP]
    L6 0x00010002, push dword [OP]
    L6 0x00010001, push dword [OP]
    L6 0x00010000, push dword [OP]
    L6 0xFFFF0000, push word [OP]
    L6 0xFFFF0001, push word [OP]
    L6 0x12340002, push word [OP]
    L6 0x12345000, push dword [esp]
    L6 0x00005000, push dword [ebp + 0x100]
    ; ---- pages that are not there, not for writing, not for level 3: the stack's, the operand's, both
%macro PA 3
    C3 0x2B, 0, %1, 0x202, {%2}, %3
%endmacro
    PA 0x35002, {PG 0x35, 0}, push dword [OP]
    PA 0x35002, {PG 0x34, 0}, push dword [OP]
    PA 0x35003, {PG 0x35, 5}, push dword [OP]
    PA 0x35001, {PG 0x34, 5}, push dword [OP]
    PA 0x35002, {PG 0x35, 3}, push dword [OP]
    PA 0x35001, {PG 0x35, 0}, push word [OP]
    PA 0x35001, {PG 0x34, 0}, push word [OP]
    PA 0x35000, {PG 0x34, 0}, push dword [OP]
    PA 0x35000, {PG 0x34, 5}, push dword [OP]
    PA 0x35000, {PG 0x34, 3}, push dword [OP]
    PA 0x35004, {PG 0x35, 0}, push dword [OP]
    PA 0x35004, {PG 0x35, 5}, push dword [OP]
    PA 0x34F80, {PG 0x22, 0}, push dword [0x21FFE]
    PA 0x34F80, {PG 0x21, 0}, push dword [0x21FFE]
    PA 0x34F80, {PG 0x22, 0}, push dword [0x22000]
    PA 0x34F80, {PG 0x22, 3}, push dword [0x22000]
    PA 0x34F80, {PG 0x22, 0}, push word [0x21FFF]
%macro BOTH 0
    PG 0x34, 0
    PG 0x22, 0
%endmacro
    PA 0x35000, BOTH, push dword [0x22000]
    PA 0x35000, BOTH, push dword [0x21FFE]
    PA 0x35000, {PG 0x34, 0}, push dword [esp]
    PA 0x35000, {PG 0x35, 0}, push dword [esp]
    PA 0x35000, {PG 0x34, 5}, push dword [esp - 4]
    ; ---- a step, a step into a refused store, breakpoints on the slot and on the operand
    C3 0x2B, 0, 0x34F80, 0x302, nop, push dword [OP]
    C3 0x2B, 0, 0x34F80, 0x302, nop, push word [OP + 3]
    C3 0x2B, 0, 0x35000, 0x302, {PG 0x34, 0}, push dword [OP]
    C3 0x3B, 0x34000, 2, 0x302, nop, push dword [OP]
    C3 0x2B, 0, 0x34F80, 0x202, {BP 0x34F7C, 0, 0x000D0301}, push dword [OP]
    C3 0x2B, 0, 0x34F80, 0x202, {BP 0x34F7E, 0, 0x00050301}, push dword [OP]
    C3 0x2B, 0, 0x34F80, 0x202, {BP 0x34F7C, OP, 0x00FD0305}, push dword [OP]
    C3 0x2B, 0, 0x34F80, 0x302, {BP 0x34F7C, OP, 0x00FD0305}, push dword [OP]
    C3 0x2B, 0, 0x35000, 0x202, {BP 0x34FFC, OP, 0x00FD0305}, push dword [OP]

    mov al, 1
    out STATUS_PORT, al
    hlt
