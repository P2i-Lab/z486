; p2i_espst2: the stack pointer loaded from memory (hit, L1 miss, TLB miss), then ten faults (espst). The words demanded are a real Intel processor's
; (i5, /dev/kvm).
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
; lv5_b: made by pm47/lv/5/genb.py
    jmp near body
RETA  equ 0x21000
EXPI  equ 0x21004
KNUM  equ 0x21008
SAVA  equ 0x21010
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
    mov dword [ss:PTAB + 0x7F * 4], 0x7F007
    invlpg [0x7F040]
    mov ax, 0x10
    mov fs, ax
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
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L1: dec ecx
    jnz short L1
    imul ebx, ebx, 1
    mov esp, [esi]
F1: mov ebx, [0x7F040]
    mov eax, esp                            ; 1: hit, movm, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F2
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L2: dec ecx
    jnz short L2
    imul ebx, ebx, 1
    mov esp, [esi]
F2: mov bl, [0x7F040]
    mov eax, esp                            ; 2: hit, movm, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F3
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L3: dec ecx
    jnz short L3
    imul ebx, ebx, 1
    mov esp, [esi]
F3: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 3: hit, movm, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F4
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L4: dec ecx
    jnz short L4
    imul ebx, ebx, 1
    mov esp, [esi]
F4: add ebx, [0x7F040]
    mov eax, esp                            ; 4: hit, movm, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F5
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L5: dec ecx
    jnz short L5
    imul ebx, ebx, 1
    mov esp, [esi]
F5: cmp ebx, [0x7F040]
    mov eax, esp                            ; 5: hit, movm, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F6
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L6: dec ecx
    jnz short L6
    imul ebx, ebx, 1
    mov esp, [esi]
F6: mov eax, [0x7F040]
    mov eax, esp                            ; 6: hit, movm, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F7
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L7: dec ecx
    jnz short L7
    imul ebx, ebx, 1
    mov esp, [esi]
F7: fld dword [0x7F040]
    mov eax, esp                            ; 7: hit, movm, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F8
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L8: dec ecx
    jnz short L8
    imul ebx, ebx, 1
    mov esp, [esi]
F8: mov [0x7F040], ebx
    mov eax, esp                            ; 8: hit, movm, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F9
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L9: dec ecx
    jnz short L9
    imul ebx, ebx, 1
    mov esp, [esi]
F9: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 9: hit, movm, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F10
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L10: dec ecx
    jnz short L10
    imul ebx, ebx, 1
    mov esp, [esi]
F10: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 10: hit, movm, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F11
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L11: dec ecx
    jnz short L11
    imul ebx, ebx, 1
    add esp, [esi + 4]
F11: mov ebx, [0x7F040]
    mov eax, esp                            ; 11: hit, addm, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F12
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L12: dec ecx
    jnz short L12
    imul ebx, ebx, 1
    add esp, [esi + 4]
F12: mov bl, [0x7F040]
    mov eax, esp                            ; 12: hit, addm, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F13
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L13: dec ecx
    jnz short L13
    imul ebx, ebx, 1
    add esp, [esi + 4]
F13: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 13: hit, addm, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F14
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L14: dec ecx
    jnz short L14
    imul ebx, ebx, 1
    add esp, [esi + 4]
F14: add ebx, [0x7F040]
    mov eax, esp                            ; 14: hit, addm, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F15
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L15: dec ecx
    jnz short L15
    imul ebx, ebx, 1
    add esp, [esi + 4]
F15: cmp ebx, [0x7F040]
    mov eax, esp                            ; 15: hit, addm, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F16
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L16: dec ecx
    jnz short L16
    imul ebx, ebx, 1
    add esp, [esi + 4]
F16: mov eax, [0x7F040]
    mov eax, esp                            ; 16: hit, addm, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F17
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L17: dec ecx
    jnz short L17
    imul ebx, ebx, 1
    add esp, [esi + 4]
F17: fld dword [0x7F040]
    mov eax, esp                            ; 17: hit, addm, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F18
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L18: dec ecx
    jnz short L18
    imul ebx, ebx, 1
    add esp, [esi + 4]
F18: mov [0x7F040], ebx
    mov eax, esp                            ; 18: hit, addm, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F19
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L19: dec ecx
    jnz short L19
    imul ebx, ebx, 1
    add esp, [esi + 4]
F19: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 19: hit, addm, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F20
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L20: dec ecx
    jnz short L20
    imul ebx, ebx, 1
    add esp, [esi + 4]
F20: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 20: hit, addm, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F21
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L21: dec ecx
    jnz short L21
    imul ebx, ebx, 1
    mov sp, [esi]
F21: mov ebx, [0x7F040]
    mov eax, esp                            ; 21: hit, mov16, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F22
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L22: dec ecx
    jnz short L22
    imul ebx, ebx, 1
    mov sp, [esi]
F22: mov bl, [0x7F040]
    mov eax, esp                            ; 22: hit, mov16, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F23
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L23: dec ecx
    jnz short L23
    imul ebx, ebx, 1
    mov sp, [esi]
F23: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 23: hit, mov16, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F24
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L24: dec ecx
    jnz short L24
    imul ebx, ebx, 1
    mov sp, [esi]
F24: add ebx, [0x7F040]
    mov eax, esp                            ; 24: hit, mov16, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F25
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L25: dec ecx
    jnz short L25
    imul ebx, ebx, 1
    mov sp, [esi]
F25: cmp ebx, [0x7F040]
    mov eax, esp                            ; 25: hit, mov16, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F26
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L26: dec ecx
    jnz short L26
    imul ebx, ebx, 1
    mov sp, [esi]
F26: mov eax, [0x7F040]
    mov eax, esp                            ; 26: hit, mov16, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F27
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L27: dec ecx
    jnz short L27
    imul ebx, ebx, 1
    mov sp, [esi]
F27: fld dword [0x7F040]
    mov eax, esp                            ; 27: hit, mov16, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F28
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L28: dec ecx
    jnz short L28
    imul ebx, ebx, 1
    mov sp, [esi]
F28: mov [0x7F040], ebx
    mov eax, esp                            ; 28: hit, mov16, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F29
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L29: dec ecx
    jnz short L29
    imul ebx, ebx, 1
    mov sp, [esi]
F29: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 29: hit, mov16, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F30
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L30: dec ecx
    jnz short L30
    imul ebx, ebx, 1
    mov sp, [esi]
F30: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 30: hit, mov16, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F31
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    mov ecx, 30
    align 16
L31: dec ecx
    jnz short L31
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F31: mov ebx, [0x7F040]
    mov eax, esp                            ; 31: hit, movx, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F32
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    mov ecx, 30
    align 16
L32: dec ecx
    jnz short L32
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F32: mov bl, [0x7F040]
    mov eax, esp                            ; 32: hit, movx, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F33
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    mov ecx, 30
    align 16
L33: dec ecx
    jnz short L33
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F33: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 33: hit, movx, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F34
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    mov ecx, 30
    align 16
L34: dec ecx
    jnz short L34
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F34: add ebx, [0x7F040]
    mov eax, esp                            ; 34: hit, movx, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F35
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    mov ecx, 30
    align 16
L35: dec ecx
    jnz short L35
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F35: cmp ebx, [0x7F040]
    mov eax, esp                            ; 35: hit, movx, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F36
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    mov ecx, 30
    align 16
L36: dec ecx
    jnz short L36
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F36: mov eax, [0x7F040]
    mov eax, esp                            ; 36: hit, movx, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F37
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    mov ecx, 30
    align 16
L37: dec ecx
    jnz short L37
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F37: fld dword [0x7F040]
    mov eax, esp                            ; 37: hit, movx, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F38
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    mov ecx, 30
    align 16
L38: dec ecx
    jnz short L38
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F38: mov [0x7F040], ebx
    mov eax, esp                            ; 38: hit, movx, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F39
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    mov ecx, 30
    align 16
L39: dec ecx
    jnz short L39
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F39: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 39: hit, movx, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F40
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    mov ecx, 30
    align 16
L40: dec ecx
    jnz short L40
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F40: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 40: hit, movx, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F41
    mov edx, 3
    call near pre
    mov ecx, 30
    align 16
L41: dec ecx
    jnz short L41
    imul ebx, ebx, 1
    shl esp, 1
F41: mov ebx, [0x7F040]
    mov eax, esp                            ; 41: hit, shl1, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F42
    mov edx, 3
    call near pre
    mov ecx, 30
    align 16
L42: dec ecx
    jnz short L42
    imul ebx, ebx, 1
    shl esp, 1
F42: mov bl, [0x7F040]
    mov eax, esp                            ; 42: hit, shl1, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F43
    mov edx, 3
    call near pre
    mov ecx, 30
    align 16
L43: dec ecx
    jnz short L43
    imul ebx, ebx, 1
    shl esp, 1
F43: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 43: hit, shl1, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F44
    mov edx, 3
    call near pre
    mov ecx, 30
    align 16
L44: dec ecx
    jnz short L44
    imul ebx, ebx, 1
    shl esp, 1
F44: add ebx, [0x7F040]
    mov eax, esp                            ; 44: hit, shl1, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F45
    mov edx, 3
    call near pre
    mov ecx, 30
    align 16
L45: dec ecx
    jnz short L45
    imul ebx, ebx, 1
    shl esp, 1
F45: cmp ebx, [0x7F040]
    mov eax, esp                            ; 45: hit, shl1, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F46
    mov edx, 3
    call near pre
    mov ecx, 30
    align 16
L46: dec ecx
    jnz short L46
    imul ebx, ebx, 1
    shl esp, 1
F46: mov eax, [0x7F040]
    mov eax, esp                            ; 46: hit, shl1, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F47
    mov edx, 3
    call near pre
    mov ecx, 30
    align 16
L47: dec ecx
    jnz short L47
    imul ebx, ebx, 1
    shl esp, 1
F47: fld dword [0x7F040]
    mov eax, esp                            ; 47: hit, shl1, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F48
    mov edx, 3
    call near pre
    mov ecx, 30
    align 16
L48: dec ecx
    jnz short L48
    imul ebx, ebx, 1
    shl esp, 1
F48: mov [0x7F040], ebx
    mov eax, esp                            ; 48: hit, shl1, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F49
    mov edx, 3
    call near pre
    mov ecx, 30
    align 16
L49: dec ecx
    jnz short L49
    imul ebx, ebx, 1
    shl esp, 1
F49: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 49: hit, shl1, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F50
    mov edx, 3
    call near pre
    mov ecx, 30
    align 16
L50: dec ecx
    jnz short L50
    imul ebx, ebx, 1
    shl esp, 1
F50: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 50: hit, shl1, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F51
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L51: dec ecx
    jnz short L51
    imul ebx, ebx, 1
    mov edx, [esi]
F51: mov ebx, [0x7F040]
    mov eax, esp                            ; 51: hit, ctl, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F52
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L52: dec ecx
    jnz short L52
    imul ebx, ebx, 1
    mov edx, [esi]
F52: mov bl, [0x7F040]
    mov eax, esp                            ; 52: hit, ctl, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F53
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L53: dec ecx
    jnz short L53
    imul ebx, ebx, 1
    mov edx, [esi]
F53: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 53: hit, ctl, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F54
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L54: dec ecx
    jnz short L54
    imul ebx, ebx, 1
    mov edx, [esi]
F54: add ebx, [0x7F040]
    mov eax, esp                            ; 54: hit, ctl, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F55
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L55: dec ecx
    jnz short L55
    imul ebx, ebx, 1
    mov edx, [esi]
F55: cmp ebx, [0x7F040]
    mov eax, esp                            ; 55: hit, ctl, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F56
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L56: dec ecx
    jnz short L56
    imul ebx, ebx, 1
    mov edx, [esi]
F56: mov eax, [0x7F040]
    mov eax, esp                            ; 56: hit, ctl, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F57
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L57: dec ecx
    jnz short L57
    imul ebx, ebx, 1
    mov edx, [esi]
F57: fld dword [0x7F040]
    mov eax, esp                            ; 57: hit, ctl, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F58
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L58: dec ecx
    jnz short L58
    imul ebx, ebx, 1
    mov edx, [esi]
F58: mov [0x7F040], ebx
    mov eax, esp                            ; 58: hit, ctl, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F59
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L59: dec ecx
    jnz short L59
    imul ebx, ebx, 1
    mov edx, [esi]
F59: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 59: hit, ctl, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F60
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L60: dec ecx
    jnz short L60
    imul ebx, ebx, 1
    mov edx, [esi]
F60: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 60: hit, ctl, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F61
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L61: dec ecx
    jnz short L61
    imul ebx, ebx, 1
    cmp esp, [esi]
F61: mov ebx, [0x7F040]
    mov eax, esp                            ; 61: hit, cmpc, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F62
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L62: dec ecx
    jnz short L62
    imul ebx, ebx, 1
    cmp esp, [esi]
F62: mov bl, [0x7F040]
    mov eax, esp                            ; 62: hit, cmpc, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F63
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L63: dec ecx
    jnz short L63
    imul ebx, ebx, 1
    cmp esp, [esi]
F63: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 63: hit, cmpc, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F64
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L64: dec ecx
    jnz short L64
    imul ebx, ebx, 1
    cmp esp, [esi]
F64: add ebx, [0x7F040]
    mov eax, esp                            ; 64: hit, cmpc, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F65
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L65: dec ecx
    jnz short L65
    imul ebx, ebx, 1
    cmp esp, [esi]
F65: cmp ebx, [0x7F040]
    mov eax, esp                            ; 65: hit, cmpc, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F66
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L66: dec ecx
    jnz short L66
    imul ebx, ebx, 1
    cmp esp, [esi]
F66: mov eax, [0x7F040]
    mov eax, esp                            ; 66: hit, cmpc, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F67
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L67: dec ecx
    jnz short L67
    imul ebx, ebx, 1
    cmp esp, [esi]
F67: fld dword [0x7F040]
    mov eax, esp                            ; 67: hit, cmpc, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F68
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L68: dec ecx
    jnz short L68
    imul ebx, ebx, 1
    cmp esp, [esi]
F68: mov [0x7F040], ebx
    mov eax, esp                            ; 68: hit, cmpc, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F69
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L69: dec ecx
    jnz short L69
    imul ebx, ebx, 1
    cmp esp, [esi]
F69: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 69: hit, cmpc, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F70
    mov edx, 1
    call near pre
    mov ecx, 30
    align 16
L70: dec ecx
    jnz short L70
    imul ebx, ebx, 1
    cmp esp, [esi]
F70: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 70: hit, cmpc, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F71
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L71: dec ecx
    jnz short L71
    imul ebx, ebx, 1
    mov esp, [esi]
F71: mov ebx, [0x7F040]
    mov eax, esp                            ; 71: miss, movm, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F72
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L72: dec ecx
    jnz short L72
    imul ebx, ebx, 1
    mov esp, [esi]
F72: mov bl, [0x7F040]
    mov eax, esp                            ; 72: miss, movm, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F73
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L73: dec ecx
    jnz short L73
    imul ebx, ebx, 1
    mov esp, [esi]
F73: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 73: miss, movm, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F74
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L74: dec ecx
    jnz short L74
    imul ebx, ebx, 1
    mov esp, [esi]
F74: add ebx, [0x7F040]
    mov eax, esp                            ; 74: miss, movm, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F75
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L75: dec ecx
    jnz short L75
    imul ebx, ebx, 1
    mov esp, [esi]
F75: cmp ebx, [0x7F040]
    mov eax, esp                            ; 75: miss, movm, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F76
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L76: dec ecx
    jnz short L76
    imul ebx, ebx, 1
    mov esp, [esi]
F76: mov eax, [0x7F040]
    mov eax, esp                            ; 76: miss, movm, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F77
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L77: dec ecx
    jnz short L77
    imul ebx, ebx, 1
    mov esp, [esi]
F77: fld dword [0x7F040]
    mov eax, esp                            ; 77: miss, movm, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F78
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L78: dec ecx
    jnz short L78
    imul ebx, ebx, 1
    mov esp, [esi]
F78: mov [0x7F040], ebx
    mov eax, esp                            ; 78: miss, movm, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F79
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L79: dec ecx
    jnz short L79
    imul ebx, ebx, 1
    mov esp, [esi]
F79: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 79: miss, movm, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F80
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L80: dec ecx
    jnz short L80
    imul ebx, ebx, 1
    mov esp, [esi]
F80: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 80: miss, movm, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F81
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L81: dec ecx
    jnz short L81
    imul ebx, ebx, 1
    add esp, [esi + 4]
F81: mov ebx, [0x7F040]
    mov eax, esp                            ; 81: miss, addm, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F82
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L82: dec ecx
    jnz short L82
    imul ebx, ebx, 1
    add esp, [esi + 4]
F82: mov bl, [0x7F040]
    mov eax, esp                            ; 82: miss, addm, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F83
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L83: dec ecx
    jnz short L83
    imul ebx, ebx, 1
    add esp, [esi + 4]
F83: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 83: miss, addm, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F84
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L84: dec ecx
    jnz short L84
    imul ebx, ebx, 1
    add esp, [esi + 4]
F84: add ebx, [0x7F040]
    mov eax, esp                            ; 84: miss, addm, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F85
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L85: dec ecx
    jnz short L85
    imul ebx, ebx, 1
    add esp, [esi + 4]
F85: cmp ebx, [0x7F040]
    mov eax, esp                            ; 85: miss, addm, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F86
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L86: dec ecx
    jnz short L86
    imul ebx, ebx, 1
    add esp, [esi + 4]
F86: mov eax, [0x7F040]
    mov eax, esp                            ; 86: miss, addm, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F87
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L87: dec ecx
    jnz short L87
    imul ebx, ebx, 1
    add esp, [esi + 4]
F87: fld dword [0x7F040]
    mov eax, esp                            ; 87: miss, addm, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F88
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L88: dec ecx
    jnz short L88
    imul ebx, ebx, 1
    add esp, [esi + 4]
F88: mov [0x7F040], ebx
    mov eax, esp                            ; 88: miss, addm, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F89
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L89: dec ecx
    jnz short L89
    imul ebx, ebx, 1
    add esp, [esi + 4]
F89: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 89: miss, addm, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F90
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L90: dec ecx
    jnz short L90
    imul ebx, ebx, 1
    add esp, [esi + 4]
F90: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 90: miss, addm, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F91
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L91: dec ecx
    jnz short L91
    imul ebx, ebx, 1
    mov sp, [esi]
F91: mov ebx, [0x7F040]
    mov eax, esp                            ; 91: miss, mov16, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F92
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L92: dec ecx
    jnz short L92
    imul ebx, ebx, 1
    mov sp, [esi]
F92: mov bl, [0x7F040]
    mov eax, esp                            ; 92: miss, mov16, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F93
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L93: dec ecx
    jnz short L93
    imul ebx, ebx, 1
    mov sp, [esi]
F93: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 93: miss, mov16, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F94
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L94: dec ecx
    jnz short L94
    imul ebx, ebx, 1
    mov sp, [esi]
F94: add ebx, [0x7F040]
    mov eax, esp                            ; 94: miss, mov16, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F95
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L95: dec ecx
    jnz short L95
    imul ebx, ebx, 1
    mov sp, [esi]
F95: cmp ebx, [0x7F040]
    mov eax, esp                            ; 95: miss, mov16, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F96
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L96: dec ecx
    jnz short L96
    imul ebx, ebx, 1
    mov sp, [esi]
F96: mov eax, [0x7F040]
    mov eax, esp                            ; 96: miss, mov16, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F97
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L97: dec ecx
    jnz short L97
    imul ebx, ebx, 1
    mov sp, [esi]
F97: fld dword [0x7F040]
    mov eax, esp                            ; 97: miss, mov16, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F98
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L98: dec ecx
    jnz short L98
    imul ebx, ebx, 1
    mov sp, [esi]
F98: mov [0x7F040], ebx
    mov eax, esp                            ; 98: miss, mov16, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F99
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L99: dec ecx
    jnz short L99
    imul ebx, ebx, 1
    mov sp, [esi]
F99: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 99: miss, mov16, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F100
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L100: dec ecx
    jnz short L100
    imul ebx, ebx, 1
    mov sp, [esi]
F100: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 100: miss, mov16, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F101
    mov edx, 0
    call near pre
    mov [esi + 0x31], edx
    mov ecx, 30
    align 16
L101: dec ecx
    jnz short L101
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F101: mov ebx, [0x7F040]
    mov eax, esp                            ; 101: miss, movx, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F102
    mov edx, 0
    call near pre
    mov [esi + 0x31], edx
    mov ecx, 30
    align 16
L102: dec ecx
    jnz short L102
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F102: mov bl, [0x7F040]
    mov eax, esp                            ; 102: miss, movx, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F103
    mov edx, 0
    call near pre
    mov [esi + 0x31], edx
    mov ecx, 30
    align 16
L103: dec ecx
    jnz short L103
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F103: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 103: miss, movx, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F104
    mov edx, 0
    call near pre
    mov [esi + 0x31], edx
    mov ecx, 30
    align 16
L104: dec ecx
    jnz short L104
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F104: add ebx, [0x7F040]
    mov eax, esp                            ; 104: miss, movx, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F105
    mov edx, 0
    call near pre
    mov [esi + 0x31], edx
    mov ecx, 30
    align 16
L105: dec ecx
    jnz short L105
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F105: cmp ebx, [0x7F040]
    mov eax, esp                            ; 105: miss, movx, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F106
    mov edx, 0
    call near pre
    mov [esi + 0x31], edx
    mov ecx, 30
    align 16
L106: dec ecx
    jnz short L106
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F106: mov eax, [0x7F040]
    mov eax, esp                            ; 106: miss, movx, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F107
    mov edx, 0
    call near pre
    mov [esi + 0x31], edx
    mov ecx, 30
    align 16
L107: dec ecx
    jnz short L107
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F107: fld dword [0x7F040]
    mov eax, esp                            ; 107: miss, movx, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F108
    mov edx, 0
    call near pre
    mov [esi + 0x31], edx
    mov ecx, 30
    align 16
L108: dec ecx
    jnz short L108
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F108: mov [0x7F040], ebx
    mov eax, esp                            ; 108: miss, movx, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F109
    mov edx, 0
    call near pre
    mov [esi + 0x31], edx
    mov ecx, 30
    align 16
L109: dec ecx
    jnz short L109
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F109: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 109: miss, movx, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F110
    mov edx, 0
    call near pre
    mov [esi + 0x31], edx
    mov ecx, 30
    align 16
L110: dec ecx
    jnz short L110
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F110: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 110: miss, movx, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F111
    mov edx, 2
    call near pre
    mov ecx, 30
    align 16
L111: dec ecx
    jnz short L111
    imul ebx, ebx, 1
    shl esp, 1
F111: mov ebx, [0x7F040]
    mov eax, esp                            ; 111: miss, shl1, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F112
    mov edx, 2
    call near pre
    mov ecx, 30
    align 16
L112: dec ecx
    jnz short L112
    imul ebx, ebx, 1
    shl esp, 1
F112: mov bl, [0x7F040]
    mov eax, esp                            ; 112: miss, shl1, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F113
    mov edx, 2
    call near pre
    mov ecx, 30
    align 16
L113: dec ecx
    jnz short L113
    imul ebx, ebx, 1
    shl esp, 1
F113: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 113: miss, shl1, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F114
    mov edx, 2
    call near pre
    mov ecx, 30
    align 16
L114: dec ecx
    jnz short L114
    imul ebx, ebx, 1
    shl esp, 1
F114: add ebx, [0x7F040]
    mov eax, esp                            ; 114: miss, shl1, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F115
    mov edx, 2
    call near pre
    mov ecx, 30
    align 16
L115: dec ecx
    jnz short L115
    imul ebx, ebx, 1
    shl esp, 1
F115: cmp ebx, [0x7F040]
    mov eax, esp                            ; 115: miss, shl1, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F116
    mov edx, 2
    call near pre
    mov ecx, 30
    align 16
L116: dec ecx
    jnz short L116
    imul ebx, ebx, 1
    shl esp, 1
F116: mov eax, [0x7F040]
    mov eax, esp                            ; 116: miss, shl1, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F117
    mov edx, 2
    call near pre
    mov ecx, 30
    align 16
L117: dec ecx
    jnz short L117
    imul ebx, ebx, 1
    shl esp, 1
F117: fld dword [0x7F040]
    mov eax, esp                            ; 117: miss, shl1, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F118
    mov edx, 2
    call near pre
    mov ecx, 30
    align 16
L118: dec ecx
    jnz short L118
    imul ebx, ebx, 1
    shl esp, 1
F118: mov [0x7F040], ebx
    mov eax, esp                            ; 118: miss, shl1, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F119
    mov edx, 2
    call near pre
    mov ecx, 30
    align 16
L119: dec ecx
    jnz short L119
    imul ebx, ebx, 1
    shl esp, 1
F119: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 119: miss, shl1, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F120
    mov edx, 2
    call near pre
    mov ecx, 30
    align 16
L120: dec ecx
    jnz short L120
    imul ebx, ebx, 1
    shl esp, 1
F120: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 120: miss, shl1, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F121
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L121: dec ecx
    jnz short L121
    imul ebx, ebx, 1
    mov edx, [esi]
F121: mov ebx, [0x7F040]
    mov eax, esp                            ; 121: miss, ctl, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F122
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L122: dec ecx
    jnz short L122
    imul ebx, ebx, 1
    mov edx, [esi]
F122: mov bl, [0x7F040]
    mov eax, esp                            ; 122: miss, ctl, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F123
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L123: dec ecx
    jnz short L123
    imul ebx, ebx, 1
    mov edx, [esi]
F123: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 123: miss, ctl, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F124
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L124: dec ecx
    jnz short L124
    imul ebx, ebx, 1
    mov edx, [esi]
F124: add ebx, [0x7F040]
    mov eax, esp                            ; 124: miss, ctl, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F125
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L125: dec ecx
    jnz short L125
    imul ebx, ebx, 1
    mov edx, [esi]
F125: cmp ebx, [0x7F040]
    mov eax, esp                            ; 125: miss, ctl, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F126
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L126: dec ecx
    jnz short L126
    imul ebx, ebx, 1
    mov edx, [esi]
F126: mov eax, [0x7F040]
    mov eax, esp                            ; 126: miss, ctl, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F127
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L127: dec ecx
    jnz short L127
    imul ebx, ebx, 1
    mov edx, [esi]
F127: fld dword [0x7F040]
    mov eax, esp                            ; 127: miss, ctl, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F128
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L128: dec ecx
    jnz short L128
    imul ebx, ebx, 1
    mov edx, [esi]
F128: mov [0x7F040], ebx
    mov eax, esp                            ; 128: miss, ctl, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F129
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L129: dec ecx
    jnz short L129
    imul ebx, ebx, 1
    mov edx, [esi]
F129: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 129: miss, ctl, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F130
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L130: dec ecx
    jnz short L130
    imul ebx, ebx, 1
    mov edx, [esi]
F130: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 130: miss, ctl, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F131
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L131: dec ecx
    jnz short L131
    imul ebx, ebx, 1
    cmp esp, [esi]
F131: mov ebx, [0x7F040]
    mov eax, esp                            ; 131: miss, cmpc, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F132
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L132: dec ecx
    jnz short L132
    imul ebx, ebx, 1
    cmp esp, [esi]
F132: mov bl, [0x7F040]
    mov eax, esp                            ; 132: miss, cmpc, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F133
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L133: dec ecx
    jnz short L133
    imul ebx, ebx, 1
    cmp esp, [esi]
F133: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 133: miss, cmpc, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F134
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L134: dec ecx
    jnz short L134
    imul ebx, ebx, 1
    cmp esp, [esi]
F134: add ebx, [0x7F040]
    mov eax, esp                            ; 134: miss, cmpc, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F135
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L135: dec ecx
    jnz short L135
    imul ebx, ebx, 1
    cmp esp, [esi]
F135: cmp ebx, [0x7F040]
    mov eax, esp                            ; 135: miss, cmpc, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F136
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L136: dec ecx
    jnz short L136
    imul ebx, ebx, 1
    cmp esp, [esi]
F136: mov eax, [0x7F040]
    mov eax, esp                            ; 136: miss, cmpc, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F137
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L137: dec ecx
    jnz short L137
    imul ebx, ebx, 1
    cmp esp, [esi]
F137: fld dword [0x7F040]
    mov eax, esp                            ; 137: miss, cmpc, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F138
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L138: dec ecx
    jnz short L138
    imul ebx, ebx, 1
    cmp esp, [esi]
F138: mov [0x7F040], ebx
    mov eax, esp                            ; 138: miss, cmpc, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F139
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L139: dec ecx
    jnz short L139
    imul ebx, ebx, 1
    cmp esp, [esi]
F139: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 139: miss, cmpc, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F140
    mov edx, 0
    call near pre
    mov ecx, 30
    align 16
L140: dec ecx
    jnz short L140
    imul ebx, ebx, 1
    cmp esp, [esi]
F140: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 140: miss, cmpc, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F141
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L141: dec ecx
    jnz short L141
    imul ebx, ebx, 1
    mov esp, [esi]
F141: mov ebx, [0x7F040]
    mov eax, esp                            ; 141: wbinv, movm, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F142
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L142: dec ecx
    jnz short L142
    imul ebx, ebx, 1
    mov esp, [esi]
F142: mov bl, [0x7F040]
    mov eax, esp                            ; 142: wbinv, movm, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F143
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L143: dec ecx
    jnz short L143
    imul ebx, ebx, 1
    mov esp, [esi]
F143: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 143: wbinv, movm, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F144
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L144: dec ecx
    jnz short L144
    imul ebx, ebx, 1
    mov esp, [esi]
F144: add ebx, [0x7F040]
    mov eax, esp                            ; 144: wbinv, movm, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F145
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L145: dec ecx
    jnz short L145
    imul ebx, ebx, 1
    mov esp, [esi]
F145: cmp ebx, [0x7F040]
    mov eax, esp                            ; 145: wbinv, movm, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F146
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L146: dec ecx
    jnz short L146
    imul ebx, ebx, 1
    mov esp, [esi]
F146: mov eax, [0x7F040]
    mov eax, esp                            ; 146: wbinv, movm, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F147
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L147: dec ecx
    jnz short L147
    imul ebx, ebx, 1
    mov esp, [esi]
F147: fld dword [0x7F040]
    mov eax, esp                            ; 147: wbinv, movm, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F148
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L148: dec ecx
    jnz short L148
    imul ebx, ebx, 1
    mov esp, [esi]
F148: mov [0x7F040], ebx
    mov eax, esp                            ; 148: wbinv, movm, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F149
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L149: dec ecx
    jnz short L149
    imul ebx, ebx, 1
    mov esp, [esi]
F149: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 149: wbinv, movm, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F150
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L150: dec ecx
    jnz short L150
    imul ebx, ebx, 1
    mov esp, [esi]
F150: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 150: wbinv, movm, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F151
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L151: dec ecx
    jnz short L151
    imul ebx, ebx, 1
    add esp, [esi + 4]
F151: mov ebx, [0x7F040]
    mov eax, esp                            ; 151: wbinv, addm, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F152
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L152: dec ecx
    jnz short L152
    imul ebx, ebx, 1
    add esp, [esi + 4]
F152: mov bl, [0x7F040]
    mov eax, esp                            ; 152: wbinv, addm, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F153
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L153: dec ecx
    jnz short L153
    imul ebx, ebx, 1
    add esp, [esi + 4]
F153: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 153: wbinv, addm, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F154
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L154: dec ecx
    jnz short L154
    imul ebx, ebx, 1
    add esp, [esi + 4]
F154: add ebx, [0x7F040]
    mov eax, esp                            ; 154: wbinv, addm, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F155
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L155: dec ecx
    jnz short L155
    imul ebx, ebx, 1
    add esp, [esi + 4]
F155: cmp ebx, [0x7F040]
    mov eax, esp                            ; 155: wbinv, addm, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F156
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L156: dec ecx
    jnz short L156
    imul ebx, ebx, 1
    add esp, [esi + 4]
F156: mov eax, [0x7F040]
    mov eax, esp                            ; 156: wbinv, addm, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F157
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L157: dec ecx
    jnz short L157
    imul ebx, ebx, 1
    add esp, [esi + 4]
F157: fld dword [0x7F040]
    mov eax, esp                            ; 157: wbinv, addm, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F158
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L158: dec ecx
    jnz short L158
    imul ebx, ebx, 1
    add esp, [esi + 4]
F158: mov [0x7F040], ebx
    mov eax, esp                            ; 158: wbinv, addm, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F159
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L159: dec ecx
    jnz short L159
    imul ebx, ebx, 1
    add esp, [esi + 4]
F159: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 159: wbinv, addm, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F160
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L160: dec ecx
    jnz short L160
    imul ebx, ebx, 1
    add esp, [esi + 4]
F160: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 160: wbinv, addm, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F161
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L161: dec ecx
    jnz short L161
    imul ebx, ebx, 1
    mov sp, [esi]
F161: mov ebx, [0x7F040]
    mov eax, esp                            ; 161: wbinv, mov16, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F162
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L162: dec ecx
    jnz short L162
    imul ebx, ebx, 1
    mov sp, [esi]
F162: mov bl, [0x7F040]
    mov eax, esp                            ; 162: wbinv, mov16, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F163
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L163: dec ecx
    jnz short L163
    imul ebx, ebx, 1
    mov sp, [esi]
F163: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 163: wbinv, mov16, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F164
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L164: dec ecx
    jnz short L164
    imul ebx, ebx, 1
    mov sp, [esi]
F164: add ebx, [0x7F040]
    mov eax, esp                            ; 164: wbinv, mov16, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F165
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L165: dec ecx
    jnz short L165
    imul ebx, ebx, 1
    mov sp, [esi]
F165: cmp ebx, [0x7F040]
    mov eax, esp                            ; 165: wbinv, mov16, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F166
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L166: dec ecx
    jnz short L166
    imul ebx, ebx, 1
    mov sp, [esi]
F166: mov eax, [0x7F040]
    mov eax, esp                            ; 166: wbinv, mov16, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F167
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L167: dec ecx
    jnz short L167
    imul ebx, ebx, 1
    mov sp, [esi]
F167: fld dword [0x7F040]
    mov eax, esp                            ; 167: wbinv, mov16, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F168
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L168: dec ecx
    jnz short L168
    imul ebx, ebx, 1
    mov sp, [esi]
F168: mov [0x7F040], ebx
    mov eax, esp                            ; 168: wbinv, mov16, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F169
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L169: dec ecx
    jnz short L169
    imul ebx, ebx, 1
    mov sp, [esi]
F169: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 169: wbinv, mov16, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F170
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L170: dec ecx
    jnz short L170
    imul ebx, ebx, 1
    mov sp, [esi]
F170: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 170: wbinv, mov16, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F171
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    wbinvd
    mov ecx, 30
    align 16
L171: dec ecx
    jnz short L171
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F171: mov ebx, [0x7F040]
    mov eax, esp                            ; 171: wbinv, movx, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F172
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    wbinvd
    mov ecx, 30
    align 16
L172: dec ecx
    jnz short L172
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F172: mov bl, [0x7F040]
    mov eax, esp                            ; 172: wbinv, movx, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F173
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    wbinvd
    mov ecx, 30
    align 16
L173: dec ecx
    jnz short L173
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F173: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 173: wbinv, movx, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F174
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    wbinvd
    mov ecx, 30
    align 16
L174: dec ecx
    jnz short L174
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F174: add ebx, [0x7F040]
    mov eax, esp                            ; 174: wbinv, movx, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F175
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    wbinvd
    mov ecx, 30
    align 16
L175: dec ecx
    jnz short L175
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F175: cmp ebx, [0x7F040]
    mov eax, esp                            ; 175: wbinv, movx, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F176
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    wbinvd
    mov ecx, 30
    align 16
L176: dec ecx
    jnz short L176
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F176: mov eax, [0x7F040]
    mov eax, esp                            ; 176: wbinv, movx, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F177
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    wbinvd
    mov ecx, 30
    align 16
L177: dec ecx
    jnz short L177
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F177: fld dword [0x7F040]
    mov eax, esp                            ; 177: wbinv, movx, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F178
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    wbinvd
    mov ecx, 30
    align 16
L178: dec ecx
    jnz short L178
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F178: mov [0x7F040], ebx
    mov eax, esp                            ; 178: wbinv, movx, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F179
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    wbinvd
    mov ecx, 30
    align 16
L179: dec ecx
    jnz short L179
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F179: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 179: wbinv, movx, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F180
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    wbinvd
    mov ecx, 30
    align 16
L180: dec ecx
    jnz short L180
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F180: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 180: wbinv, movx, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F181
    mov edx, 3
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L181: dec ecx
    jnz short L181
    imul ebx, ebx, 1
    shl esp, 1
F181: mov ebx, [0x7F040]
    mov eax, esp                            ; 181: wbinv, shl1, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F182
    mov edx, 3
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L182: dec ecx
    jnz short L182
    imul ebx, ebx, 1
    shl esp, 1
F182: mov bl, [0x7F040]
    mov eax, esp                            ; 182: wbinv, shl1, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F183
    mov edx, 3
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L183: dec ecx
    jnz short L183
    imul ebx, ebx, 1
    shl esp, 1
F183: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 183: wbinv, shl1, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F184
    mov edx, 3
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L184: dec ecx
    jnz short L184
    imul ebx, ebx, 1
    shl esp, 1
F184: add ebx, [0x7F040]
    mov eax, esp                            ; 184: wbinv, shl1, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F185
    mov edx, 3
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L185: dec ecx
    jnz short L185
    imul ebx, ebx, 1
    shl esp, 1
F185: cmp ebx, [0x7F040]
    mov eax, esp                            ; 185: wbinv, shl1, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F186
    mov edx, 3
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L186: dec ecx
    jnz short L186
    imul ebx, ebx, 1
    shl esp, 1
F186: mov eax, [0x7F040]
    mov eax, esp                            ; 186: wbinv, shl1, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F187
    mov edx, 3
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L187: dec ecx
    jnz short L187
    imul ebx, ebx, 1
    shl esp, 1
F187: fld dword [0x7F040]
    mov eax, esp                            ; 187: wbinv, shl1, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F188
    mov edx, 3
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L188: dec ecx
    jnz short L188
    imul ebx, ebx, 1
    shl esp, 1
F188: mov [0x7F040], ebx
    mov eax, esp                            ; 188: wbinv, shl1, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F189
    mov edx, 3
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L189: dec ecx
    jnz short L189
    imul ebx, ebx, 1
    shl esp, 1
F189: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 189: wbinv, shl1, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F190
    mov edx, 3
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L190: dec ecx
    jnz short L190
    imul ebx, ebx, 1
    shl esp, 1
F190: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 190: wbinv, shl1, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F191
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L191: dec ecx
    jnz short L191
    imul ebx, ebx, 1
    mov edx, [esi]
F191: mov ebx, [0x7F040]
    mov eax, esp                            ; 191: wbinv, ctl, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F192
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L192: dec ecx
    jnz short L192
    imul ebx, ebx, 1
    mov edx, [esi]
F192: mov bl, [0x7F040]
    mov eax, esp                            ; 192: wbinv, ctl, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F193
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L193: dec ecx
    jnz short L193
    imul ebx, ebx, 1
    mov edx, [esi]
F193: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 193: wbinv, ctl, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F194
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L194: dec ecx
    jnz short L194
    imul ebx, ebx, 1
    mov edx, [esi]
F194: add ebx, [0x7F040]
    mov eax, esp                            ; 194: wbinv, ctl, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F195
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L195: dec ecx
    jnz short L195
    imul ebx, ebx, 1
    mov edx, [esi]
F195: cmp ebx, [0x7F040]
    mov eax, esp                            ; 195: wbinv, ctl, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F196
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L196: dec ecx
    jnz short L196
    imul ebx, ebx, 1
    mov edx, [esi]
F196: mov eax, [0x7F040]
    mov eax, esp                            ; 196: wbinv, ctl, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F197
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L197: dec ecx
    jnz short L197
    imul ebx, ebx, 1
    mov edx, [esi]
F197: fld dword [0x7F040]
    mov eax, esp                            ; 197: wbinv, ctl, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F198
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L198: dec ecx
    jnz short L198
    imul ebx, ebx, 1
    mov edx, [esi]
F198: mov [0x7F040], ebx
    mov eax, esp                            ; 198: wbinv, ctl, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F199
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L199: dec ecx
    jnz short L199
    imul ebx, ebx, 1
    mov edx, [esi]
F199: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 199: wbinv, ctl, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F200
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L200: dec ecx
    jnz short L200
    imul ebx, ebx, 1
    mov edx, [esi]
F200: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 200: wbinv, ctl, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F201
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L201: dec ecx
    jnz short L201
    imul ebx, ebx, 1
    cmp esp, [esi]
F201: mov ebx, [0x7F040]
    mov eax, esp                            ; 201: wbinv, cmpc, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F202
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L202: dec ecx
    jnz short L202
    imul ebx, ebx, 1
    cmp esp, [esi]
F202: mov bl, [0x7F040]
    mov eax, esp                            ; 202: wbinv, cmpc, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F203
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L203: dec ecx
    jnz short L203
    imul ebx, ebx, 1
    cmp esp, [esi]
F203: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 203: wbinv, cmpc, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F204
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L204: dec ecx
    jnz short L204
    imul ebx, ebx, 1
    cmp esp, [esi]
F204: add ebx, [0x7F040]
    mov eax, esp                            ; 204: wbinv, cmpc, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F205
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L205: dec ecx
    jnz short L205
    imul ebx, ebx, 1
    cmp esp, [esi]
F205: cmp ebx, [0x7F040]
    mov eax, esp                            ; 205: wbinv, cmpc, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F206
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L206: dec ecx
    jnz short L206
    imul ebx, ebx, 1
    cmp esp, [esi]
F206: mov eax, [0x7F040]
    mov eax, esp                            ; 206: wbinv, cmpc, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F207
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L207: dec ecx
    jnz short L207
    imul ebx, ebx, 1
    cmp esp, [esi]
F207: fld dword [0x7F040]
    mov eax, esp                            ; 207: wbinv, cmpc, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F208
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L208: dec ecx
    jnz short L208
    imul ebx, ebx, 1
    cmp esp, [esi]
F208: mov [0x7F040], ebx
    mov eax, esp                            ; 208: wbinv, cmpc, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F209
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L209: dec ecx
    jnz short L209
    imul ebx, ebx, 1
    cmp esp, [esi]
F209: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 209: wbinv, cmpc, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F210
    mov edx, 1
    call near pre
    wbinvd
    mov ecx, 30
    align 16
L210: dec ecx
    jnz short L210
    imul ebx, ebx, 1
    cmp esp, [esi]
F210: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 210: wbinv, cmpc, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F211
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L211: dec ecx
    jnz short L211
    imul ebx, ebx, 1
    mov esp, [esi]
F211: mov ebx, [0x7F040]
    mov eax, esp                            ; 211: tlb, movm, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F212
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L212: dec ecx
    jnz short L212
    imul ebx, ebx, 1
    mov esp, [esi]
F212: mov bl, [0x7F040]
    mov eax, esp                            ; 212: tlb, movm, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F213
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L213: dec ecx
    jnz short L213
    imul ebx, ebx, 1
    mov esp, [esi]
F213: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 213: tlb, movm, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F214
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L214: dec ecx
    jnz short L214
    imul ebx, ebx, 1
    mov esp, [esi]
F214: add ebx, [0x7F040]
    mov eax, esp                            ; 214: tlb, movm, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F215
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L215: dec ecx
    jnz short L215
    imul ebx, ebx, 1
    mov esp, [esi]
F215: cmp ebx, [0x7F040]
    mov eax, esp                            ; 215: tlb, movm, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F216
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L216: dec ecx
    jnz short L216
    imul ebx, ebx, 1
    mov esp, [esi]
F216: mov eax, [0x7F040]
    mov eax, esp                            ; 216: tlb, movm, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F217
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L217: dec ecx
    jnz short L217
    imul ebx, ebx, 1
    mov esp, [esi]
F217: fld dword [0x7F040]
    mov eax, esp                            ; 217: tlb, movm, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F218
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L218: dec ecx
    jnz short L218
    imul ebx, ebx, 1
    mov esp, [esi]
F218: mov [0x7F040], ebx
    mov eax, esp                            ; 218: tlb, movm, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F219
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L219: dec ecx
    jnz short L219
    imul ebx, ebx, 1
    mov esp, [esi]
F219: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 219: tlb, movm, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F220
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L220: dec ecx
    jnz short L220
    imul ebx, ebx, 1
    mov esp, [esi]
F220: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 220: tlb, movm, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F221
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L221: dec ecx
    jnz short L221
    imul ebx, ebx, 1
    add esp, [esi + 4]
F221: mov ebx, [0x7F040]
    mov eax, esp                            ; 221: tlb, addm, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F222
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L222: dec ecx
    jnz short L222
    imul ebx, ebx, 1
    add esp, [esi + 4]
F222: mov bl, [0x7F040]
    mov eax, esp                            ; 222: tlb, addm, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F223
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L223: dec ecx
    jnz short L223
    imul ebx, ebx, 1
    add esp, [esi + 4]
F223: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 223: tlb, addm, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F224
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L224: dec ecx
    jnz short L224
    imul ebx, ebx, 1
    add esp, [esi + 4]
F224: add ebx, [0x7F040]
    mov eax, esp                            ; 224: tlb, addm, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F225
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L225: dec ecx
    jnz short L225
    imul ebx, ebx, 1
    add esp, [esi + 4]
F225: cmp ebx, [0x7F040]
    mov eax, esp                            ; 225: tlb, addm, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F226
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L226: dec ecx
    jnz short L226
    imul ebx, ebx, 1
    add esp, [esi + 4]
F226: mov eax, [0x7F040]
    mov eax, esp                            ; 226: tlb, addm, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F227
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L227: dec ecx
    jnz short L227
    imul ebx, ebx, 1
    add esp, [esi + 4]
F227: fld dword [0x7F040]
    mov eax, esp                            ; 227: tlb, addm, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F228
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L228: dec ecx
    jnz short L228
    imul ebx, ebx, 1
    add esp, [esi + 4]
F228: mov [0x7F040], ebx
    mov eax, esp                            ; 228: tlb, addm, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F229
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L229: dec ecx
    jnz short L229
    imul ebx, ebx, 1
    add esp, [esi + 4]
F229: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 229: tlb, addm, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F230
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L230: dec ecx
    jnz short L230
    imul ebx, ebx, 1
    add esp, [esi + 4]
F230: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 230: tlb, addm, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F231
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L231: dec ecx
    jnz short L231
    imul ebx, ebx, 1
    mov sp, [esi]
F231: mov ebx, [0x7F040]
    mov eax, esp                            ; 231: tlb, mov16, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F232
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L232: dec ecx
    jnz short L232
    imul ebx, ebx, 1
    mov sp, [esi]
F232: mov bl, [0x7F040]
    mov eax, esp                            ; 232: tlb, mov16, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F233
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L233: dec ecx
    jnz short L233
    imul ebx, ebx, 1
    mov sp, [esi]
F233: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 233: tlb, mov16, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F234
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L234: dec ecx
    jnz short L234
    imul ebx, ebx, 1
    mov sp, [esi]
F234: add ebx, [0x7F040]
    mov eax, esp                            ; 234: tlb, mov16, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F235
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L235: dec ecx
    jnz short L235
    imul ebx, ebx, 1
    mov sp, [esi]
F235: cmp ebx, [0x7F040]
    mov eax, esp                            ; 235: tlb, mov16, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F236
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L236: dec ecx
    jnz short L236
    imul ebx, ebx, 1
    mov sp, [esi]
F236: mov eax, [0x7F040]
    mov eax, esp                            ; 236: tlb, mov16, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F237
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L237: dec ecx
    jnz short L237
    imul ebx, ebx, 1
    mov sp, [esi]
F237: fld dword [0x7F040]
    mov eax, esp                            ; 237: tlb, mov16, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F238
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L238: dec ecx
    jnz short L238
    imul ebx, ebx, 1
    mov sp, [esi]
F238: mov [0x7F040], ebx
    mov eax, esp                            ; 238: tlb, mov16, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F239
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L239: dec ecx
    jnz short L239
    imul ebx, ebx, 1
    mov sp, [esi]
F239: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 239: tlb, mov16, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F240
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L240: dec ecx
    jnz short L240
    imul ebx, ebx, 1
    mov sp, [esi]
F240: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 240: tlb, mov16, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F241
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L241: dec ecx
    jnz short L241
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F241: mov ebx, [0x7F040]
    mov eax, esp                            ; 241: tlb, movx, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F242
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L242: dec ecx
    jnz short L242
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F242: mov bl, [0x7F040]
    mov eax, esp                            ; 242: tlb, movx, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F243
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L243: dec ecx
    jnz short L243
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F243: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 243: tlb, movx, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F244
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L244: dec ecx
    jnz short L244
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F244: add ebx, [0x7F040]
    mov eax, esp                            ; 244: tlb, movx, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F245
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L245: dec ecx
    jnz short L245
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F245: cmp ebx, [0x7F040]
    mov eax, esp                            ; 245: tlb, movx, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F246
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L246: dec ecx
    jnz short L246
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F246: mov eax, [0x7F040]
    mov eax, esp                            ; 246: tlb, movx, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F247
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L247: dec ecx
    jnz short L247
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F247: fld dword [0x7F040]
    mov eax, esp                            ; 247: tlb, movx, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F248
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L248: dec ecx
    jnz short L248
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F248: mov [0x7F040], ebx
    mov eax, esp                            ; 248: tlb, movx, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F249
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L249: dec ecx
    jnz short L249
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F249: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 249: tlb, movx, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F250
    mov edx, 1
    call near pre
    mov [esi + 0x31], edx
    mov eax, [esi + 0x31]
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L250: dec ecx
    jnz short L250
    imul ebx, ebx, 1
    mov esp, [esi + 0x31]
F250: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 250: tlb, movx, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F251
    mov edx, 3
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L251: dec ecx
    jnz short L251
    imul ebx, ebx, 1
    shl esp, 1
F251: mov ebx, [0x7F040]
    mov eax, esp                            ; 251: tlb, shl1, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F252
    mov edx, 3
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L252: dec ecx
    jnz short L252
    imul ebx, ebx, 1
    shl esp, 1
F252: mov bl, [0x7F040]
    mov eax, esp                            ; 252: tlb, shl1, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F253
    mov edx, 3
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L253: dec ecx
    jnz short L253
    imul ebx, ebx, 1
    shl esp, 1
F253: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 253: tlb, shl1, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F254
    mov edx, 3
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L254: dec ecx
    jnz short L254
    imul ebx, ebx, 1
    shl esp, 1
F254: add ebx, [0x7F040]
    mov eax, esp                            ; 254: tlb, shl1, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F255
    mov edx, 3
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L255: dec ecx
    jnz short L255
    imul ebx, ebx, 1
    shl esp, 1
F255: cmp ebx, [0x7F040]
    mov eax, esp                            ; 255: tlb, shl1, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F256
    mov edx, 3
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L256: dec ecx
    jnz short L256
    imul ebx, ebx, 1
    shl esp, 1
F256: mov eax, [0x7F040]
    mov eax, esp                            ; 256: tlb, shl1, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F257
    mov edx, 3
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L257: dec ecx
    jnz short L257
    imul ebx, ebx, 1
    shl esp, 1
F257: fld dword [0x7F040]
    mov eax, esp                            ; 257: tlb, shl1, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F258
    mov edx, 3
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L258: dec ecx
    jnz short L258
    imul ebx, ebx, 1
    shl esp, 1
F258: mov [0x7F040], ebx
    mov eax, esp                            ; 258: tlb, shl1, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F259
    mov edx, 3
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L259: dec ecx
    jnz short L259
    imul ebx, ebx, 1
    shl esp, 1
F259: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 259: tlb, shl1, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F260
    mov edx, 3
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L260: dec ecx
    jnz short L260
    imul ebx, ebx, 1
    shl esp, 1
F260: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 260: tlb, shl1, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F261
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L261: dec ecx
    jnz short L261
    imul ebx, ebx, 1
    mov edx, [esi]
F261: mov ebx, [0x7F040]
    mov eax, esp                            ; 261: tlb, ctl, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F262
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L262: dec ecx
    jnz short L262
    imul ebx, ebx, 1
    mov edx, [esi]
F262: mov bl, [0x7F040]
    mov eax, esp                            ; 262: tlb, ctl, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F263
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L263: dec ecx
    jnz short L263
    imul ebx, ebx, 1
    mov edx, [esi]
F263: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 263: tlb, ctl, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F264
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L264: dec ecx
    jnz short L264
    imul ebx, ebx, 1
    mov edx, [esi]
F264: add ebx, [0x7F040]
    mov eax, esp                            ; 264: tlb, ctl, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F265
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L265: dec ecx
    jnz short L265
    imul ebx, ebx, 1
    mov edx, [esi]
F265: cmp ebx, [0x7F040]
    mov eax, esp                            ; 265: tlb, ctl, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F266
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L266: dec ecx
    jnz short L266
    imul ebx, ebx, 1
    mov edx, [esi]
F266: mov eax, [0x7F040]
    mov eax, esp                            ; 266: tlb, ctl, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F267
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L267: dec ecx
    jnz short L267
    imul ebx, ebx, 1
    mov edx, [esi]
F267: fld dword [0x7F040]
    mov eax, esp                            ; 267: tlb, ctl, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F268
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L268: dec ecx
    jnz short L268
    imul ebx, ebx, 1
    mov edx, [esi]
F268: mov [0x7F040], ebx
    mov eax, esp                            ; 268: tlb, ctl, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F269
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L269: dec ecx
    jnz short L269
    imul ebx, ebx, 1
    mov edx, [esi]
F269: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 269: tlb, ctl, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F270
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L270: dec ecx
    jnz short L270
    imul ebx, ebx, 1
    mov edx, [esi]
F270: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 270: tlb, ctl, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F271
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L271: dec ecx
    jnz short L271
    imul ebx, ebx, 1
    cmp esp, [esi]
F271: mov ebx, [0x7F040]
    mov eax, esp                            ; 271: tlb, cmpc, ldpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F272
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L272: dec ecx
    jnz short L272
    imul ebx, ebx, 1
    cmp esp, [esi]
F272: mov bl, [0x7F040]
    mov eax, esp                            ; 272: tlb, cmpc, ld8pf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F273
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L273: dec ecx
    jnz short L273
    imul ebx, ebx, 1
    cmp esp, [esi]
F273: movzx ebx, byte [0x7F040]
    mov eax, esp                            ; 273: tlb, cmpc, movzxpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F274
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L274: dec ecx
    jnz short L274
    imul ebx, ebx, 1
    cmp esp, [esi]
F274: add ebx, [0x7F040]
    mov eax, esp                            ; 274: tlb, cmpc, alupf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F275
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L275: dec ecx
    jnz short L275
    imul ebx, ebx, 1
    cmp esp, [esi]
F275: cmp ebx, [0x7F040]
    mov eax, esp                            ; 275: tlb, cmpc, cmppf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F276
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L276: dec ecx
    jnz short L276
    imul ebx, ebx, 1
    cmp esp, [esi]
F276: mov eax, [0x7F040]
    mov eax, esp                            ; 276: tlb, cmpc, moffs
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F277
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L277: dec ecx
    jnz short L277
    imul ebx, ebx, 1
    cmp esp, [esi]
F277: fld dword [0x7F040]
    mov eax, esp                            ; 277: tlb, cmpc, fldpf
    out DATA_PORT, eax
    mov esp, KSTK
    ffree st0
    fincstp
    BEGIN
    mov dword [EXPI], F278
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L278: dec ecx
    jnz short L278
    imul ebx, ebx, 1
    cmp esp, [esi]
F278: mov [0x7F040], ebx
    mov eax, esp                            ; 278: tlb, cmpc, stpf
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F279
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L279: dec ecx
    jnz short L279
    imul ebx, ebx, 1
    cmp esp, [esi]
F279: mov ebx, [fs:0x40010]
    mov eax, esp                            ; 279: tlb, cmpc, ldgp
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F280
    mov edx, 1
    call near pre
    invlpg [esi]
    invlpg [edi]
    mov ecx, 30
    align 16
L280: dec ecx
    jnz short L280
    imul ebx, ebx, 1
    cmp esp, [esi]
F280: cmp ebx, [fs:0x40010]
    mov eax, esp                            ; 280: tlb, cmpc, cmpgp
    out DATA_PORT, eax
    mov esp, KSTK

    mov al, 1
    out STATUS_PORT, al
    hlt
