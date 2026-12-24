; p2i_clwait: a load that misses, then an instruction whose bytes pass the code segment's limit: the load's register and the error code (clwait). The
; words demanded are a real Intel processor's (i5, /dev/kvm).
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
; lv5_g: made by pm47/lv/5/geng.py
    jmp near body
RETA  equ 0x21000
EXPI  equ 0x21004
KNUM  equ 0x21008
SAVA  equ 0x21010
EXPC  equ 0x2100C
KSTK  equ 0x23000
; the handlers: they write what the fault left on the stack, mend its cause and go back
hpf: mov [ss:SAVA], eax
    mov eax, 0xFA00000E
    jmp short hall
hgp: mov [ss:SAVA], eax
    mov eax, 0xFA00000D
    jmp short hall
hss: mov [ss:SAVA], eax
    mov eax, 0xFA00000C
hall:
    out DATA_PORT, eax
    mov eax, [esp]
    out DATA_PORT, eax
    mov eax, [esp + 4]
    sub eax, [ss:EXPI]
    out DATA_PORT, eax
    lea eax, [esp + 16]
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esi
    shr eax, 12
    mov eax, [ss:PTAB + eax * 4]
    out DATA_PORT, eax
    mov ax, 0x10
    mov fs, ax
    mov ds, ax
    mov eax, [ss:EXPC]
    mov [esp + 4], eax
    mov dword [esp + 8], 8
    mov eax, [ss:SAVA]
    add esp, 4
    iretd
; EDX: bit 0 = the operand's lines are read before, bit 1 = the old ESP is half of the new one
pre:
    pop dword [RETA]
    mov dword [PTAB + 0x7F * 4], 0
    invlpg [0x7F040]
    mov ax, 0x18
    mov fs, ax
    mov ecx, [KNUM]                         ; the case's block and stacks
    inc ecx
    and ecx, 0x1FF
    mov [KNUM], ecx
    mov esi, ecx
    shl esi, 6
    add esi, 0x30000
    shl ecx, 5
    lea ebp, [ecx + 0x48000]                ; the new ESP
    lea edi, [ecx + 0x44000]                ; the old one
    mov [esi], ebp
    mov eax, ebp
    sub eax, edi
    mov [esi + 4], eax
    neg eax
    mov [esi + 8], eax
    mov eax, ecx
    add eax, 0x8000
    mov [esi + 12], eax
    mov [esi + 16], ebp
    mov dword [esi + 20], 0x10
    mov eax, ebp
    xor eax, edi
    mov [esi + 24], eax
    mov [edi], ebp
    mov esp, edi
    test dl, 1
    jz short .c
    mov eax, [esi]
    mov eax, [esi + 16]
    mov eax, [esi + 0x20]
    mov eax, [edi]
.c: test dl, 2
    jz short .d
    mov esp, ebp
    shr esp, 1
.d: mov edx, ebp
    sub ebp, 4
    mov edi, 0x7F040
    mov ecx, 12
.w: dec ecx
    jnz short .w
    inc ecx
    mov eax, 0x11111111
    mov ebx, 0x55667788
    jmp dword [RETA]
align 8
g2:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10
    DESC 0, 0x3FFFF, 0x93, 0x4              ; 18 data up to 3FFFFh
    DESC CODE_BASE, 0xFFFF, 0x9B, 0x4       ; 20 this code up to a limit
g2e:
g2d: dw g2e - g2 - 1
    dd CODE_BASE + g2
%macro SETG 2
    mov dword [CODE_BASE + idt + %1 * 8], 0x00080000 | (%2 - $$)
    mov dword [CODE_BASE + idt + %1 * 8 + 4], 0x00008E00
%endmacro
body:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, KSTK
    SETG 12, hss
    SETG 13, hgp
    SETG 14, hpf
    lgdt [cs:g2d]
    mov dword [KNUM], 0
    fninit
    fld1
    cld

    BEGIN
    mov dword [EXPI], F1
    mov dword [EXPC], C1
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F1 - $$ + 2
    jmp 0x20:J1
J1:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L1: dec ecx
    jnz short L1
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F1: mov ebx, [0x37000]
    nop
C1: mov eax, esp                            ; 1: hit, movd, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F2
    mov dword [EXPC], C2
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F2 - $$ + 2
    jmp 0x20:J2
J2:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L2: dec ecx
    jnz short L2
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F2: add ebx, [0x37000]
    nop
C2: mov eax, esp                            ; 2: hit, movd, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F3
    mov dword [EXPC], C3
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F3 - $$ + 2
    jmp 0x20:J3
J3:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L3: dec ecx
    jnz short L3
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F3: movzx ebx, byte [0x37000]
    nop
C3: mov eax, esp                            ; 3: hit, movd, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F4
    mov dword [EXPC], C4
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F4 - $$ + 2
    jmp 0x20:J4
J4:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L4: dec ecx
    jnz short L4
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F4: mov ebx, 0x12345678
    nop
C4: mov eax, esp                            ; 4: hit, movd, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F5
    mov dword [EXPC], C5
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F5 - $$ + 2
    jmp 0x20:J5
J5:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L5: dec ecx
    jnz short L5
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F5: mov [0x37000], ebx
    nop
C5: mov eax, esp                            ; 5: hit, movd, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F6
    mov dword [EXPC], C6
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F6 - $$ + 2
    jmp 0x20:J6
J6:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L6: dec ecx
    jnz short L6
    imul ebx, ebx, 1
    add edx, [esi + 4]
F6: mov ebx, [0x37000]
    nop
C6: mov eax, esp                            ; 6: hit, addd, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F7
    mov dword [EXPC], C7
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F7 - $$ + 2
    jmp 0x20:J7
J7:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L7: dec ecx
    jnz short L7
    imul ebx, ebx, 1
    add edx, [esi + 4]
F7: add ebx, [0x37000]
    nop
C7: mov eax, esp                            ; 7: hit, addd, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F8
    mov dword [EXPC], C8
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F8 - $$ + 2
    jmp 0x20:J8
J8:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L8: dec ecx
    jnz short L8
    imul ebx, ebx, 1
    add edx, [esi + 4]
F8: movzx ebx, byte [0x37000]
    nop
C8: mov eax, esp                            ; 8: hit, addd, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F9
    mov dword [EXPC], C9
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F9 - $$ + 2
    jmp 0x20:J9
J9:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L9: dec ecx
    jnz short L9
    imul ebx, ebx, 1
    add edx, [esi + 4]
F9: mov ebx, 0x12345678
    nop
C9: mov eax, esp                            ; 9: hit, addd, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F10
    mov dword [EXPC], C10
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F10 - $$ + 2
    jmp 0x20:J10
J10:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L10: dec ecx
    jnz short L10
    imul ebx, ebx, 1
    add edx, [esi + 4]
F10: mov [0x37000], ebx
    nop
C10: mov eax, esp                            ; 10: hit, addd, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F11
    mov dword [EXPC], C11
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F11 - $$ + 2
    jmp 0x20:J11
J11:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L11: dec ecx
    jnz short L11
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F11: mov ebx, [0x37000]
    nop
C11: mov eax, esp                            ; 11: hit, movzx, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F12
    mov dword [EXPC], C12
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F12 - $$ + 2
    jmp 0x20:J12
J12:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L12: dec ecx
    jnz short L12
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F12: add ebx, [0x37000]
    nop
C12: mov eax, esp                            ; 12: hit, movzx, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F13
    mov dword [EXPC], C13
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F13 - $$ + 2
    jmp 0x20:J13
J13:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L13: dec ecx
    jnz short L13
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F13: movzx ebx, byte [0x37000]
    nop
C13: mov eax, esp                            ; 13: hit, movzx, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F14
    mov dword [EXPC], C14
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F14 - $$ + 2
    jmp 0x20:J14
J14:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L14: dec ecx
    jnz short L14
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F14: mov ebx, 0x12345678
    nop
C14: mov eax, esp                            ; 14: hit, movzx, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F15
    mov dword [EXPC], C15
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F15 - $$ + 2
    jmp 0x20:J15
J15:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L15: dec ecx
    jnz short L15
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F15: mov [0x37000], ebx
    nop
C15: mov eax, esp                            ; 15: hit, movzx, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F16
    mov dword [EXPC], C16
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F16 - $$ + 2
    jmp 0x20:J16
J16:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L16: dec ecx
    jnz short L16
    imul ebx, ebx, 1
    mov esp, [esi]
F16: mov ebx, [0x37000]
    nop
C16: mov eax, esp                            ; 16: hit, movm, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F17
    mov dword [EXPC], C17
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F17 - $$ + 2
    jmp 0x20:J17
J17:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L17: dec ecx
    jnz short L17
    imul ebx, ebx, 1
    mov esp, [esi]
F17: add ebx, [0x37000]
    nop
C17: mov eax, esp                            ; 17: hit, movm, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F18
    mov dword [EXPC], C18
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F18 - $$ + 2
    jmp 0x20:J18
J18:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L18: dec ecx
    jnz short L18
    imul ebx, ebx, 1
    mov esp, [esi]
F18: movzx ebx, byte [0x37000]
    nop
C18: mov eax, esp                            ; 18: hit, movm, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F19
    mov dword [EXPC], C19
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F19 - $$ + 2
    jmp 0x20:J19
J19:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L19: dec ecx
    jnz short L19
    imul ebx, ebx, 1
    mov esp, [esi]
F19: mov ebx, 0x12345678
    nop
C19: mov eax, esp                            ; 19: hit, movm, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F20
    mov dword [EXPC], C20
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F20 - $$ + 2
    jmp 0x20:J20
J20:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L20: dec ecx
    jnz short L20
    imul ebx, ebx, 1
    mov esp, [esi]
F20: mov [0x37000], ebx
    nop
C20: mov eax, esp                            ; 20: hit, movm, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F21
    mov dword [EXPC], C21
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F21 - $$ + 2
    jmp 0x20:J21
J21:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L21: dec ecx
    jnz short L21
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F21: mov ebx, [0x37000]
    nop
C21: mov eax, esp                            ; 21: hit, two, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F22
    mov dword [EXPC], C22
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F22 - $$ + 2
    jmp 0x20:J22
J22:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L22: dec ecx
    jnz short L22
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F22: add ebx, [0x37000]
    nop
C22: mov eax, esp                            ; 22: hit, two, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F23
    mov dword [EXPC], C23
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F23 - $$ + 2
    jmp 0x20:J23
J23:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L23: dec ecx
    jnz short L23
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F23: movzx ebx, byte [0x37000]
    nop
C23: mov eax, esp                            ; 23: hit, two, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F24
    mov dword [EXPC], C24
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F24 - $$ + 2
    jmp 0x20:J24
J24:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L24: dec ecx
    jnz short L24
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F24: mov ebx, 0x12345678
    nop
C24: mov eax, esp                            ; 24: hit, two, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F25
    mov dword [EXPC], C25
    mov edx, 1
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F25 - $$ + 2
    jmp 0x20:J25
J25:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L25: dec ecx
    jnz short L25
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F25: mov [0x37000], ebx
    nop
C25: mov eax, esp                            ; 25: hit, two, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F26
    mov dword [EXPC], C26
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F26 - $$ + 2
    jmp 0x20:J26
J26:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L26: dec ecx
    jnz short L26
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F26: mov ebx, [0x37000]
    nop
C26: mov eax, esp                            ; 26: miss, movd, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F27
    mov dword [EXPC], C27
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F27 - $$ + 2
    jmp 0x20:J27
J27:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L27: dec ecx
    jnz short L27
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F27: add ebx, [0x37000]
    nop
C27: mov eax, esp                            ; 27: miss, movd, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F28
    mov dword [EXPC], C28
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F28 - $$ + 2
    jmp 0x20:J28
J28:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L28: dec ecx
    jnz short L28
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F28: movzx ebx, byte [0x37000]
    nop
C28: mov eax, esp                            ; 28: miss, movd, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F29
    mov dword [EXPC], C29
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F29 - $$ + 2
    jmp 0x20:J29
J29:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L29: dec ecx
    jnz short L29
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F29: mov ebx, 0x12345678
    nop
C29: mov eax, esp                            ; 29: miss, movd, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F30
    mov dword [EXPC], C30
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F30 - $$ + 2
    jmp 0x20:J30
J30:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L30: dec ecx
    jnz short L30
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F30: mov [0x37000], ebx
    nop
C30: mov eax, esp                            ; 30: miss, movd, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F31
    mov dword [EXPC], C31
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F31 - $$ + 2
    jmp 0x20:J31
J31:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L31: dec ecx
    jnz short L31
    imul ebx, ebx, 1
    add edx, [esi + 4]
F31: mov ebx, [0x37000]
    nop
C31: mov eax, esp                            ; 31: miss, addd, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F32
    mov dword [EXPC], C32
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F32 - $$ + 2
    jmp 0x20:J32
J32:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L32: dec ecx
    jnz short L32
    imul ebx, ebx, 1
    add edx, [esi + 4]
F32: add ebx, [0x37000]
    nop
C32: mov eax, esp                            ; 32: miss, addd, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F33
    mov dword [EXPC], C33
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F33 - $$ + 2
    jmp 0x20:J33
J33:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L33: dec ecx
    jnz short L33
    imul ebx, ebx, 1
    add edx, [esi + 4]
F33: movzx ebx, byte [0x37000]
    nop
C33: mov eax, esp                            ; 33: miss, addd, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F34
    mov dword [EXPC], C34
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F34 - $$ + 2
    jmp 0x20:J34
J34:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L34: dec ecx
    jnz short L34
    imul ebx, ebx, 1
    add edx, [esi + 4]
F34: mov ebx, 0x12345678
    nop
C34: mov eax, esp                            ; 34: miss, addd, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F35
    mov dword [EXPC], C35
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F35 - $$ + 2
    jmp 0x20:J35
J35:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L35: dec ecx
    jnz short L35
    imul ebx, ebx, 1
    add edx, [esi + 4]
F35: mov [0x37000], ebx
    nop
C35: mov eax, esp                            ; 35: miss, addd, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F36
    mov dword [EXPC], C36
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F36 - $$ + 2
    jmp 0x20:J36
J36:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L36: dec ecx
    jnz short L36
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F36: mov ebx, [0x37000]
    nop
C36: mov eax, esp                            ; 36: miss, movzx, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F37
    mov dword [EXPC], C37
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F37 - $$ + 2
    jmp 0x20:J37
J37:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L37: dec ecx
    jnz short L37
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F37: add ebx, [0x37000]
    nop
C37: mov eax, esp                            ; 37: miss, movzx, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F38
    mov dword [EXPC], C38
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F38 - $$ + 2
    jmp 0x20:J38
J38:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L38: dec ecx
    jnz short L38
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F38: movzx ebx, byte [0x37000]
    nop
C38: mov eax, esp                            ; 38: miss, movzx, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F39
    mov dword [EXPC], C39
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F39 - $$ + 2
    jmp 0x20:J39
J39:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L39: dec ecx
    jnz short L39
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F39: mov ebx, 0x12345678
    nop
C39: mov eax, esp                            ; 39: miss, movzx, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F40
    mov dword [EXPC], C40
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F40 - $$ + 2
    jmp 0x20:J40
J40:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L40: dec ecx
    jnz short L40
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F40: mov [0x37000], ebx
    nop
C40: mov eax, esp                            ; 40: miss, movzx, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F41
    mov dword [EXPC], C41
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F41 - $$ + 2
    jmp 0x20:J41
J41:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L41: dec ecx
    jnz short L41
    imul ebx, ebx, 1
    mov esp, [esi]
F41: mov ebx, [0x37000]
    nop
C41: mov eax, esp                            ; 41: miss, movm, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F42
    mov dword [EXPC], C42
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F42 - $$ + 2
    jmp 0x20:J42
J42:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L42: dec ecx
    jnz short L42
    imul ebx, ebx, 1
    mov esp, [esi]
F42: add ebx, [0x37000]
    nop
C42: mov eax, esp                            ; 42: miss, movm, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F43
    mov dword [EXPC], C43
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F43 - $$ + 2
    jmp 0x20:J43
J43:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L43: dec ecx
    jnz short L43
    imul ebx, ebx, 1
    mov esp, [esi]
F43: movzx ebx, byte [0x37000]
    nop
C43: mov eax, esp                            ; 43: miss, movm, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F44
    mov dword [EXPC], C44
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F44 - $$ + 2
    jmp 0x20:J44
J44:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L44: dec ecx
    jnz short L44
    imul ebx, ebx, 1
    mov esp, [esi]
F44: mov ebx, 0x12345678
    nop
C44: mov eax, esp                            ; 44: miss, movm, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F45
    mov dword [EXPC], C45
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F45 - $$ + 2
    jmp 0x20:J45
J45:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L45: dec ecx
    jnz short L45
    imul ebx, ebx, 1
    mov esp, [esi]
F45: mov [0x37000], ebx
    nop
C45: mov eax, esp                            ; 45: miss, movm, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F46
    mov dword [EXPC], C46
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F46 - $$ + 2
    jmp 0x20:J46
J46:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L46: dec ecx
    jnz short L46
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F46: mov ebx, [0x37000]
    nop
C46: mov eax, esp                            ; 46: miss, two, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F47
    mov dword [EXPC], C47
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F47 - $$ + 2
    jmp 0x20:J47
J47:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L47: dec ecx
    jnz short L47
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F47: add ebx, [0x37000]
    nop
C47: mov eax, esp                            ; 47: miss, two, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F48
    mov dword [EXPC], C48
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F48 - $$ + 2
    jmp 0x20:J48
J48:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L48: dec ecx
    jnz short L48
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F48: movzx ebx, byte [0x37000]
    nop
C48: mov eax, esp                            ; 48: miss, two, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F49
    mov dword [EXPC], C49
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F49 - $$ + 2
    jmp 0x20:J49
J49:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L49: dec ecx
    jnz short L49
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F49: mov ebx, 0x12345678
    nop
C49: mov eax, esp                            ; 49: miss, two, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F50
    mov dword [EXPC], C50
    mov edx, 0
    call near pre
    mov word [CODE_BASE + g2 + 0x20], F50 - $$ + 2
    jmp 0x20:J50
J50:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L50: dec ecx
    jnz short L50
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F50: mov [0x37000], ebx
    nop
C50: mov eax, esp                            ; 50: miss, two, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F51
    mov dword [EXPC], C51
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F51 - $$ + 2
    jmp 0x20:J51
J51:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L51: dec ecx
    jnz short L51
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F51: mov ebx, [0x37000]
    nop
C51: mov eax, esp                            ; 51: tlb, movd, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F52
    mov dword [EXPC], C52
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F52 - $$ + 2
    jmp 0x20:J52
J52:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L52: dec ecx
    jnz short L52
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F52: add ebx, [0x37000]
    nop
C52: mov eax, esp                            ; 52: tlb, movd, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F53
    mov dword [EXPC], C53
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F53 - $$ + 2
    jmp 0x20:J53
J53:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L53: dec ecx
    jnz short L53
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F53: movzx ebx, byte [0x37000]
    nop
C53: mov eax, esp                            ; 53: tlb, movd, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F54
    mov dword [EXPC], C54
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F54 - $$ + 2
    jmp 0x20:J54
J54:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L54: dec ecx
    jnz short L54
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F54: mov ebx, 0x12345678
    nop
C54: mov eax, esp                            ; 54: tlb, movd, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F55
    mov dword [EXPC], C55
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F55 - $$ + 2
    jmp 0x20:J55
J55:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L55: dec ecx
    jnz short L55
    imul ebx, ebx, 1
    mov edx, [esi + 4]
F55: mov [0x37000], ebx
    nop
C55: mov eax, esp                            ; 55: tlb, movd, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F56
    mov dword [EXPC], C56
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F56 - $$ + 2
    jmp 0x20:J56
J56:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L56: dec ecx
    jnz short L56
    imul ebx, ebx, 1
    add edx, [esi + 4]
F56: mov ebx, [0x37000]
    nop
C56: mov eax, esp                            ; 56: tlb, addd, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F57
    mov dword [EXPC], C57
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F57 - $$ + 2
    jmp 0x20:J57
J57:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L57: dec ecx
    jnz short L57
    imul ebx, ebx, 1
    add edx, [esi + 4]
F57: add ebx, [0x37000]
    nop
C57: mov eax, esp                            ; 57: tlb, addd, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F58
    mov dword [EXPC], C58
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F58 - $$ + 2
    jmp 0x20:J58
J58:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L58: dec ecx
    jnz short L58
    imul ebx, ebx, 1
    add edx, [esi + 4]
F58: movzx ebx, byte [0x37000]
    nop
C58: mov eax, esp                            ; 58: tlb, addd, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F59
    mov dword [EXPC], C59
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F59 - $$ + 2
    jmp 0x20:J59
J59:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L59: dec ecx
    jnz short L59
    imul ebx, ebx, 1
    add edx, [esi + 4]
F59: mov ebx, 0x12345678
    nop
C59: mov eax, esp                            ; 59: tlb, addd, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F60
    mov dword [EXPC], C60
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F60 - $$ + 2
    jmp 0x20:J60
J60:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L60: dec ecx
    jnz short L60
    imul ebx, ebx, 1
    add edx, [esi + 4]
F60: mov [0x37000], ebx
    nop
C60: mov eax, esp                            ; 60: tlb, addd, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F61
    mov dword [EXPC], C61
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F61 - $$ + 2
    jmp 0x20:J61
J61:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L61: dec ecx
    jnz short L61
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F61: mov ebx, [0x37000]
    nop
C61: mov eax, esp                            ; 61: tlb, movzx, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F62
    mov dword [EXPC], C62
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F62 - $$ + 2
    jmp 0x20:J62
J62:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L62: dec ecx
    jnz short L62
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F62: add ebx, [0x37000]
    nop
C62: mov eax, esp                            ; 62: tlb, movzx, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F63
    mov dword [EXPC], C63
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F63 - $$ + 2
    jmp 0x20:J63
J63:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L63: dec ecx
    jnz short L63
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F63: movzx ebx, byte [0x37000]
    nop
C63: mov eax, esp                            ; 63: tlb, movzx, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F64
    mov dword [EXPC], C64
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F64 - $$ + 2
    jmp 0x20:J64
J64:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L64: dec ecx
    jnz short L64
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F64: mov ebx, 0x12345678
    nop
C64: mov eax, esp                            ; 64: tlb, movzx, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F65
    mov dword [EXPC], C65
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F65 - $$ + 2
    jmp 0x20:J65
J65:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L65: dec ecx
    jnz short L65
    imul ebx, ebx, 1
    movzx edx, word [esi + 4]
F65: mov [0x37000], ebx
    nop
C65: mov eax, esp                            ; 65: tlb, movzx, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F66
    mov dword [EXPC], C66
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F66 - $$ + 2
    jmp 0x20:J66
J66:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L66: dec ecx
    jnz short L66
    imul ebx, ebx, 1
    mov esp, [esi]
F66: mov ebx, [0x37000]
    nop
C66: mov eax, esp                            ; 66: tlb, movm, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F67
    mov dword [EXPC], C67
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F67 - $$ + 2
    jmp 0x20:J67
J67:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L67: dec ecx
    jnz short L67
    imul ebx, ebx, 1
    mov esp, [esi]
F67: add ebx, [0x37000]
    nop
C67: mov eax, esp                            ; 67: tlb, movm, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F68
    mov dword [EXPC], C68
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F68 - $$ + 2
    jmp 0x20:J68
J68:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L68: dec ecx
    jnz short L68
    imul ebx, ebx, 1
    mov esp, [esi]
F68: movzx ebx, byte [0x37000]
    nop
C68: mov eax, esp                            ; 68: tlb, movm, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F69
    mov dword [EXPC], C69
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F69 - $$ + 2
    jmp 0x20:J69
J69:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L69: dec ecx
    jnz short L69
    imul ebx, ebx, 1
    mov esp, [esi]
F69: mov ebx, 0x12345678
    nop
C69: mov eax, esp                            ; 69: tlb, movm, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F70
    mov dword [EXPC], C70
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F70 - $$ + 2
    jmp 0x20:J70
J70:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L70: dec ecx
    jnz short L70
    imul ebx, ebx, 1
    mov esp, [esi]
F70: mov [0x37000], ebx
    nop
C70: mov eax, esp                            ; 70: tlb, movm, st
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F71
    mov dword [EXPC], C71
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F71 - $$ + 2
    jmp 0x20:J71
J71:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L71: dec ecx
    jnz short L71
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F71: mov ebx, [0x37000]
    nop
C71: mov eax, esp                            ; 71: tlb, two, ld
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F72
    mov dword [EXPC], C72
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F72 - $$ + 2
    jmp 0x20:J72
J72:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L72: dec ecx
    jnz short L72
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F72: add ebx, [0x37000]
    nop
C72: mov eax, esp                            ; 72: tlb, two, alu
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F73
    mov dword [EXPC], C73
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F73 - $$ + 2
    jmp 0x20:J73
J73:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L73: dec ecx
    jnz short L73
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F73: movzx ebx, byte [0x37000]
    nop
C73: mov eax, esp                            ; 73: tlb, two, ldz
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F74
    mov dword [EXPC], C74
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F74 - $$ + 2
    jmp 0x20:J74
J74:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L74: dec ecx
    jnz short L74
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F74: mov ebx, 0x12345678
    nop
C74: mov eax, esp                            ; 74: tlb, two, imm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F75
    mov dword [EXPC], C75
    mov edx, 1
    call near pre
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F75 - $$ + 2
    jmp 0x20:J75
J75:
    mov edx, 0x0BAD0BAD
    mov ecx, 30
    align 16
L75: dec ecx
    jnz short L75
    imul ebx, ebx, 1
    mov edx, [esi + 4]
    mov ebp, [esi + 8]
F75: mov [0x37000], ebx
    nop
C75: mov eax, esp                            ; 75: tlb, two, st
    out DATA_PORT, eax
    mov esp, KSTK

    mov al, 1
    out STATUS_PORT, al
    hlt
