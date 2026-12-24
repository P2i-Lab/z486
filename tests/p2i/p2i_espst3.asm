; p2i_espst3: jumps, calls and returns beyond the code segment's limit, behind instructions that write the stack pointer (espst, xferlim). The words
; demanded are a real Intel processor's (i5, /dev/kvm).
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
; lv5_x: made by pm47/lv/5/genx.py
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
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F1 - $$ + 24
    jmp 0x20:J1
J1:
    mov ecx, 30
    align 16
L1: dec ecx
    jnz short L1
    imul eax, eax, 1
F1: ret
    nop
C1: mov eax, esp                            ; 1: hit, none, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F2
    mov dword [EXPC], C2
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F2 - $$ + 24
    jmp 0x20:J2
J2:
    mov ecx, 30
    align 16
L2: dec ecx
    jnz short L2
    imul eax, eax, 1
F2: ret 8
    nop
C2: mov eax, esp                            ; 2: hit, none, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F3
    mov dword [EXPC], C3
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F3 - $$ + 24
    jmp 0x20:J3
J3:
    mov ecx, 30
    align 16
L3: dec ecx
    jnz short L3
    imul eax, eax, 1
F3: jmp dword [esi]
    nop
C3: mov eax, esp                            ; 3: hit, none, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F4
    mov dword [EXPC], C4
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F4 - $$ + 24
    jmp 0x20:J4
J4:
    mov ecx, 30
    align 16
L4: dec ecx
    jnz short L4
    imul eax, eax, 1
F4: call dword [esi]
    nop
C4: mov eax, esp                            ; 4: hit, none, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F5
    mov dword [EXPC], C5
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F5 - $$ + 24
    jmp 0x20:J5
J5:
    mov ecx, 30
    align 16
L5: dec ecx
    jnz short L5
    imul eax, eax, 1
F5: call near $$ + 0x12345
    nop
C5: mov eax, esp                            ; 5: hit, none, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F6
    mov dword [EXPC], C6
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F6 - $$ + 24
    jmp 0x20:J6
J6:
    mov ecx, 30
    align 16
L6: dec ecx
    jnz short L6
    imul eax, eax, 1
F6: jmp near $$ + 0x12345
    nop
C6: mov eax, esp                            ; 6: hit, none, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F7
    mov dword [EXPC], C7
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F7 - $$ + 24
    jmp 0x20:J7
J7:
    mov ecx, 30
    align 16
L7: dec ecx
    jnz short L7
    imul eax, eax, 1
    mov ebx, 5
F7: ret
    nop
C7: mov eax, esp                            ; 7: hit, imm, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F8
    mov dword [EXPC], C8
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F8 - $$ + 24
    jmp 0x20:J8
J8:
    mov ecx, 30
    align 16
L8: dec ecx
    jnz short L8
    imul eax, eax, 1
    mov ebx, 5
F8: ret 8
    nop
C8: mov eax, esp                            ; 8: hit, imm, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F9
    mov dword [EXPC], C9
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F9 - $$ + 24
    jmp 0x20:J9
J9:
    mov ecx, 30
    align 16
L9: dec ecx
    jnz short L9
    imul eax, eax, 1
    mov ebx, 5
F9: jmp dword [esi]
    nop
C9: mov eax, esp                            ; 9: hit, imm, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F10
    mov dword [EXPC], C10
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F10 - $$ + 24
    jmp 0x20:J10
J10:
    mov ecx, 30
    align 16
L10: dec ecx
    jnz short L10
    imul eax, eax, 1
    mov ebx, 5
F10: call dword [esi]
    nop
C10: mov eax, esp                            ; 10: hit, imm, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F11
    mov dword [EXPC], C11
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F11 - $$ + 24
    jmp 0x20:J11
J11:
    mov ecx, 30
    align 16
L11: dec ecx
    jnz short L11
    imul eax, eax, 1
    mov ebx, 5
F11: call near $$ + 0x12345
    nop
C11: mov eax, esp                            ; 11: hit, imm, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F12
    mov dword [EXPC], C12
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F12 - $$ + 24
    jmp 0x20:J12
J12:
    mov ecx, 30
    align 16
L12: dec ecx
    jnz short L12
    imul eax, eax, 1
    mov ebx, 5
F12: jmp near $$ + 0x12345
    nop
C12: mov eax, esp                            ; 12: hit, imm, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F13
    mov dword [EXPC], C13
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F13 - $$ + 24
    jmp 0x20:J13
J13:
    mov ecx, 30
    align 16
L13: dec ecx
    jnz short L13
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F13: ret
    nop
C13: mov eax, esp                            ; 13: hit, load, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F14
    mov dword [EXPC], C14
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F14 - $$ + 24
    jmp 0x20:J14
J14:
    mov ecx, 30
    align 16
L14: dec ecx
    jnz short L14
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F14: ret 8
    nop
C14: mov eax, esp                            ; 14: hit, load, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F15
    mov dword [EXPC], C15
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F15 - $$ + 24
    jmp 0x20:J15
J15:
    mov ecx, 30
    align 16
L15: dec ecx
    jnz short L15
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F15: jmp dword [esi]
    nop
C15: mov eax, esp                            ; 15: hit, load, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F16
    mov dword [EXPC], C16
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F16 - $$ + 24
    jmp 0x20:J16
J16:
    mov ecx, 30
    align 16
L16: dec ecx
    jnz short L16
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F16: call dword [esi]
    nop
C16: mov eax, esp                            ; 16: hit, load, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F17
    mov dword [EXPC], C17
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F17 - $$ + 24
    jmp 0x20:J17
J17:
    mov ecx, 30
    align 16
L17: dec ecx
    jnz short L17
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F17: call near $$ + 0x12345
    nop
C17: mov eax, esp                            ; 17: hit, load, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F18
    mov dword [EXPC], C18
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F18 - $$ + 24
    jmp 0x20:J18
J18:
    mov ecx, 30
    align 16
L18: dec ecx
    jnz short L18
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F18: jmp near $$ + 0x12345
    nop
C18: mov eax, esp                            ; 18: hit, load, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F19
    mov dword [EXPC], C19
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F19 - $$ + 24
    jmp 0x20:J19
J19:
    mov ecx, 30
    align 16
L19: dec ecx
    jnz short L19
    imul eax, eax, 1
    pop ecx
F19: ret
    nop
C19: mov eax, esp                            ; 19: hit, popecx, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F20
    mov dword [EXPC], C20
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F20 - $$ + 24
    jmp 0x20:J20
J20:
    mov ecx, 30
    align 16
L20: dec ecx
    jnz short L20
    imul eax, eax, 1
    pop ecx
F20: ret 8
    nop
C20: mov eax, esp                            ; 20: hit, popecx, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F21
    mov dword [EXPC], C21
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F21 - $$ + 24
    jmp 0x20:J21
J21:
    mov ecx, 30
    align 16
L21: dec ecx
    jnz short L21
    imul eax, eax, 1
    pop ecx
F21: jmp dword [esi]
    nop
C21: mov eax, esp                            ; 21: hit, popecx, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F22
    mov dword [EXPC], C22
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F22 - $$ + 24
    jmp 0x20:J22
J22:
    mov ecx, 30
    align 16
L22: dec ecx
    jnz short L22
    imul eax, eax, 1
    pop ecx
F22: call dword [esi]
    nop
C22: mov eax, esp                            ; 22: hit, popecx, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F23
    mov dword [EXPC], C23
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F23 - $$ + 24
    jmp 0x20:J23
J23:
    mov ecx, 30
    align 16
L23: dec ecx
    jnz short L23
    imul eax, eax, 1
    pop ecx
F23: call near $$ + 0x12345
    nop
C23: mov eax, esp                            ; 23: hit, popecx, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F24
    mov dword [EXPC], C24
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F24 - $$ + 24
    jmp 0x20:J24
J24:
    mov ecx, 30
    align 16
L24: dec ecx
    jnz short L24
    imul eax, eax, 1
    pop ecx
F24: jmp near $$ + 0x12345
    nop
C24: mov eax, esp                            ; 24: hit, popecx, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F25
    mov dword [EXPC], C25
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F25 - $$ + 24
    jmp 0x20:J25
J25:
    mov ecx, 30
    align 16
L25: dec ecx
    jnz short L25
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F25: ret
    nop
C25: mov eax, esp                            ; 25: hit, movesp, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F26
    mov dword [EXPC], C26
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F26 - $$ + 24
    jmp 0x20:J26
J26:
    mov ecx, 30
    align 16
L26: dec ecx
    jnz short L26
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F26: ret 8
    nop
C26: mov eax, esp                            ; 26: hit, movesp, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F27
    mov dword [EXPC], C27
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F27 - $$ + 24
    jmp 0x20:J27
J27:
    mov ecx, 30
    align 16
L27: dec ecx
    jnz short L27
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F27: jmp dword [esi]
    nop
C27: mov eax, esp                            ; 27: hit, movesp, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F28
    mov dword [EXPC], C28
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F28 - $$ + 24
    jmp 0x20:J28
J28:
    mov ecx, 30
    align 16
L28: dec ecx
    jnz short L28
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F28: call dword [esi]
    nop
C28: mov eax, esp                            ; 28: hit, movesp, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F29
    mov dword [EXPC], C29
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F29 - $$ + 24
    jmp 0x20:J29
J29:
    mov ecx, 30
    align 16
L29: dec ecx
    jnz short L29
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F29: call near $$ + 0x12345
    nop
C29: mov eax, esp                            ; 29: hit, movesp, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F30
    mov dword [EXPC], C30
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F30 - $$ + 24
    jmp 0x20:J30
J30:
    mov ecx, 30
    align 16
L30: dec ecx
    jnz short L30
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F30: jmp near $$ + 0x12345
    nop
C30: mov eax, esp                            ; 30: hit, movesp, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F31
    mov dword [EXPC], C31
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F31 - $$ + 24
    jmp 0x20:J31
J31:
    mov ecx, 30
    align 16
L31: dec ecx
    jnz short L31
    imul eax, eax, 1
    add esp, 4
F31: ret
    nop
C31: mov eax, esp                            ; 31: hit, addesp, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F32
    mov dword [EXPC], C32
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F32 - $$ + 24
    jmp 0x20:J32
J32:
    mov ecx, 30
    align 16
L32: dec ecx
    jnz short L32
    imul eax, eax, 1
    add esp, 4
F32: ret 8
    nop
C32: mov eax, esp                            ; 32: hit, addesp, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F33
    mov dword [EXPC], C33
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F33 - $$ + 24
    jmp 0x20:J33
J33:
    mov ecx, 30
    align 16
L33: dec ecx
    jnz short L33
    imul eax, eax, 1
    add esp, 4
F33: jmp dword [esi]
    nop
C33: mov eax, esp                            ; 33: hit, addesp, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F34
    mov dword [EXPC], C34
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F34 - $$ + 24
    jmp 0x20:J34
J34:
    mov ecx, 30
    align 16
L34: dec ecx
    jnz short L34
    imul eax, eax, 1
    add esp, 4
F34: call dword [esi]
    nop
C34: mov eax, esp                            ; 34: hit, addesp, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F35
    mov dword [EXPC], C35
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F35 - $$ + 24
    jmp 0x20:J35
J35:
    mov ecx, 30
    align 16
L35: dec ecx
    jnz short L35
    imul eax, eax, 1
    add esp, 4
F35: call near $$ + 0x12345
    nop
C35: mov eax, esp                            ; 35: hit, addesp, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F36
    mov dword [EXPC], C36
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F36 - $$ + 24
    jmp 0x20:J36
J36:
    mov ecx, 30
    align 16
L36: dec ecx
    jnz short L36
    imul eax, eax, 1
    add esp, 4
F36: jmp near $$ + 0x12345
    nop
C36: mov eax, esp                            ; 36: hit, addesp, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F37
    mov dword [EXPC], C37
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F37 - $$ + 24
    jmp 0x20:J37
J37:
    mov ecx, 30
    align 16
L37: dec ecx
    jnz short L37
    imul eax, eax, 1
F37: ret
    nop
C37: mov eax, esp                            ; 37: miss, none, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F38
    mov dword [EXPC], C38
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F38 - $$ + 24
    jmp 0x20:J38
J38:
    mov ecx, 30
    align 16
L38: dec ecx
    jnz short L38
    imul eax, eax, 1
F38: ret 8
    nop
C38: mov eax, esp                            ; 38: miss, none, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F39
    mov dword [EXPC], C39
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F39 - $$ + 24
    jmp 0x20:J39
J39:
    mov ecx, 30
    align 16
L39: dec ecx
    jnz short L39
    imul eax, eax, 1
F39: jmp dword [esi]
    nop
C39: mov eax, esp                            ; 39: miss, none, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F40
    mov dword [EXPC], C40
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F40 - $$ + 24
    jmp 0x20:J40
J40:
    mov ecx, 30
    align 16
L40: dec ecx
    jnz short L40
    imul eax, eax, 1
F40: call dword [esi]
    nop
C40: mov eax, esp                            ; 40: miss, none, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F41
    mov dword [EXPC], C41
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F41 - $$ + 24
    jmp 0x20:J41
J41:
    mov ecx, 30
    align 16
L41: dec ecx
    jnz short L41
    imul eax, eax, 1
F41: call near $$ + 0x12345
    nop
C41: mov eax, esp                            ; 41: miss, none, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F42
    mov dword [EXPC], C42
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F42 - $$ + 24
    jmp 0x20:J42
J42:
    mov ecx, 30
    align 16
L42: dec ecx
    jnz short L42
    imul eax, eax, 1
F42: jmp near $$ + 0x12345
    nop
C42: mov eax, esp                            ; 42: miss, none, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F43
    mov dword [EXPC], C43
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F43 - $$ + 24
    jmp 0x20:J43
J43:
    mov ecx, 30
    align 16
L43: dec ecx
    jnz short L43
    imul eax, eax, 1
    mov ebx, 5
F43: ret
    nop
C43: mov eax, esp                            ; 43: miss, imm, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F44
    mov dword [EXPC], C44
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F44 - $$ + 24
    jmp 0x20:J44
J44:
    mov ecx, 30
    align 16
L44: dec ecx
    jnz short L44
    imul eax, eax, 1
    mov ebx, 5
F44: ret 8
    nop
C44: mov eax, esp                            ; 44: miss, imm, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F45
    mov dword [EXPC], C45
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F45 - $$ + 24
    jmp 0x20:J45
J45:
    mov ecx, 30
    align 16
L45: dec ecx
    jnz short L45
    imul eax, eax, 1
    mov ebx, 5
F45: jmp dword [esi]
    nop
C45: mov eax, esp                            ; 45: miss, imm, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F46
    mov dword [EXPC], C46
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F46 - $$ + 24
    jmp 0x20:J46
J46:
    mov ecx, 30
    align 16
L46: dec ecx
    jnz short L46
    imul eax, eax, 1
    mov ebx, 5
F46: call dword [esi]
    nop
C46: mov eax, esp                            ; 46: miss, imm, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F47
    mov dword [EXPC], C47
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F47 - $$ + 24
    jmp 0x20:J47
J47:
    mov ecx, 30
    align 16
L47: dec ecx
    jnz short L47
    imul eax, eax, 1
    mov ebx, 5
F47: call near $$ + 0x12345
    nop
C47: mov eax, esp                            ; 47: miss, imm, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F48
    mov dword [EXPC], C48
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F48 - $$ + 24
    jmp 0x20:J48
J48:
    mov ecx, 30
    align 16
L48: dec ecx
    jnz short L48
    imul eax, eax, 1
    mov ebx, 5
F48: jmp near $$ + 0x12345
    nop
C48: mov eax, esp                            ; 48: miss, imm, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F49
    mov dword [EXPC], C49
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F49 - $$ + 24
    jmp 0x20:J49
J49:
    mov ecx, 30
    align 16
L49: dec ecx
    jnz short L49
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F49: ret
    nop
C49: mov eax, esp                            ; 49: miss, load, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F50
    mov dword [EXPC], C50
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F50 - $$ + 24
    jmp 0x20:J50
J50:
    mov ecx, 30
    align 16
L50: dec ecx
    jnz short L50
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F50: ret 8
    nop
C50: mov eax, esp                            ; 50: miss, load, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F51
    mov dword [EXPC], C51
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F51 - $$ + 24
    jmp 0x20:J51
J51:
    mov ecx, 30
    align 16
L51: dec ecx
    jnz short L51
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F51: jmp dword [esi]
    nop
C51: mov eax, esp                            ; 51: miss, load, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F52
    mov dword [EXPC], C52
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F52 - $$ + 24
    jmp 0x20:J52
J52:
    mov ecx, 30
    align 16
L52: dec ecx
    jnz short L52
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F52: call dword [esi]
    nop
C52: mov eax, esp                            ; 52: miss, load, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F53
    mov dword [EXPC], C53
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F53 - $$ + 24
    jmp 0x20:J53
J53:
    mov ecx, 30
    align 16
L53: dec ecx
    jnz short L53
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F53: call near $$ + 0x12345
    nop
C53: mov eax, esp                            ; 53: miss, load, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F54
    mov dword [EXPC], C54
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F54 - $$ + 24
    jmp 0x20:J54
J54:
    mov ecx, 30
    align 16
L54: dec ecx
    jnz short L54
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F54: jmp near $$ + 0x12345
    nop
C54: mov eax, esp                            ; 54: miss, load, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F55
    mov dword [EXPC], C55
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F55 - $$ + 24
    jmp 0x20:J55
J55:
    mov ecx, 30
    align 16
L55: dec ecx
    jnz short L55
    imul eax, eax, 1
    pop ecx
F55: ret
    nop
C55: mov eax, esp                            ; 55: miss, popecx, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F56
    mov dword [EXPC], C56
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F56 - $$ + 24
    jmp 0x20:J56
J56:
    mov ecx, 30
    align 16
L56: dec ecx
    jnz short L56
    imul eax, eax, 1
    pop ecx
F56: ret 8
    nop
C56: mov eax, esp                            ; 56: miss, popecx, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F57
    mov dword [EXPC], C57
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F57 - $$ + 24
    jmp 0x20:J57
J57:
    mov ecx, 30
    align 16
L57: dec ecx
    jnz short L57
    imul eax, eax, 1
    pop ecx
F57: jmp dword [esi]
    nop
C57: mov eax, esp                            ; 57: miss, popecx, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F58
    mov dword [EXPC], C58
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F58 - $$ + 24
    jmp 0x20:J58
J58:
    mov ecx, 30
    align 16
L58: dec ecx
    jnz short L58
    imul eax, eax, 1
    pop ecx
F58: call dword [esi]
    nop
C58: mov eax, esp                            ; 58: miss, popecx, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F59
    mov dword [EXPC], C59
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F59 - $$ + 24
    jmp 0x20:J59
J59:
    mov ecx, 30
    align 16
L59: dec ecx
    jnz short L59
    imul eax, eax, 1
    pop ecx
F59: call near $$ + 0x12345
    nop
C59: mov eax, esp                            ; 59: miss, popecx, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F60
    mov dword [EXPC], C60
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F60 - $$ + 24
    jmp 0x20:J60
J60:
    mov ecx, 30
    align 16
L60: dec ecx
    jnz short L60
    imul eax, eax, 1
    pop ecx
F60: jmp near $$ + 0x12345
    nop
C60: mov eax, esp                            ; 60: miss, popecx, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F61
    mov dword [EXPC], C61
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F61 - $$ + 24
    jmp 0x20:J61
J61:
    mov ecx, 30
    align 16
L61: dec ecx
    jnz short L61
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F61: ret
    nop
C61: mov eax, esp                            ; 61: miss, movesp, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F62
    mov dword [EXPC], C62
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F62 - $$ + 24
    jmp 0x20:J62
J62:
    mov ecx, 30
    align 16
L62: dec ecx
    jnz short L62
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F62: ret 8
    nop
C62: mov eax, esp                            ; 62: miss, movesp, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F63
    mov dword [EXPC], C63
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F63 - $$ + 24
    jmp 0x20:J63
J63:
    mov ecx, 30
    align 16
L63: dec ecx
    jnz short L63
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F63: jmp dword [esi]
    nop
C63: mov eax, esp                            ; 63: miss, movesp, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F64
    mov dword [EXPC], C64
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F64 - $$ + 24
    jmp 0x20:J64
J64:
    mov ecx, 30
    align 16
L64: dec ecx
    jnz short L64
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F64: call dword [esi]
    nop
C64: mov eax, esp                            ; 64: miss, movesp, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F65
    mov dword [EXPC], C65
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F65 - $$ + 24
    jmp 0x20:J65
J65:
    mov ecx, 30
    align 16
L65: dec ecx
    jnz short L65
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F65: call near $$ + 0x12345
    nop
C65: mov eax, esp                            ; 65: miss, movesp, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F66
    mov dword [EXPC], C66
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F66 - $$ + 24
    jmp 0x20:J66
J66:
    mov ecx, 30
    align 16
L66: dec ecx
    jnz short L66
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F66: jmp near $$ + 0x12345
    nop
C66: mov eax, esp                            ; 66: miss, movesp, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F67
    mov dword [EXPC], C67
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F67 - $$ + 24
    jmp 0x20:J67
J67:
    mov ecx, 30
    align 16
L67: dec ecx
    jnz short L67
    imul eax, eax, 1
    add esp, 4
F67: ret
    nop
C67: mov eax, esp                            ; 67: miss, addesp, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F68
    mov dword [EXPC], C68
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F68 - $$ + 24
    jmp 0x20:J68
J68:
    mov ecx, 30
    align 16
L68: dec ecx
    jnz short L68
    imul eax, eax, 1
    add esp, 4
F68: ret 8
    nop
C68: mov eax, esp                            ; 68: miss, addesp, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F69
    mov dword [EXPC], C69
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F69 - $$ + 24
    jmp 0x20:J69
J69:
    mov ecx, 30
    align 16
L69: dec ecx
    jnz short L69
    imul eax, eax, 1
    add esp, 4
F69: jmp dword [esi]
    nop
C69: mov eax, esp                            ; 69: miss, addesp, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F70
    mov dword [EXPC], C70
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F70 - $$ + 24
    jmp 0x20:J70
J70:
    mov ecx, 30
    align 16
L70: dec ecx
    jnz short L70
    imul eax, eax, 1
    add esp, 4
F70: call dword [esi]
    nop
C70: mov eax, esp                            ; 70: miss, addesp, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F71
    mov dword [EXPC], C71
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F71 - $$ + 24
    jmp 0x20:J71
J71:
    mov ecx, 30
    align 16
L71: dec ecx
    jnz short L71
    imul eax, eax, 1
    add esp, 4
F71: call near $$ + 0x12345
    nop
C71: mov eax, esp                            ; 71: miss, addesp, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F72
    mov dword [EXPC], C72
    mov edx, 0
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    mov word [CODE_BASE + g2 + 0x20], F72 - $$ + 24
    jmp 0x20:J72
J72:
    mov ecx, 30
    align 16
L72: dec ecx
    jnz short L72
    imul eax, eax, 1
    add esp, 4
F72: jmp near $$ + 0x12345
    nop
C72: mov eax, esp                            ; 72: miss, addesp, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F73
    mov dword [EXPC], C73
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F73 - $$ + 24
    jmp 0x20:J73
J73:
    mov ecx, 30
    align 16
L73: dec ecx
    jnz short L73
    imul eax, eax, 1
F73: ret
    nop
C73: mov eax, esp                            ; 73: tlb, none, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F74
    mov dword [EXPC], C74
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F74 - $$ + 24
    jmp 0x20:J74
J74:
    mov ecx, 30
    align 16
L74: dec ecx
    jnz short L74
    imul eax, eax, 1
F74: ret 8
    nop
C74: mov eax, esp                            ; 74: tlb, none, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F75
    mov dword [EXPC], C75
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F75 - $$ + 24
    jmp 0x20:J75
J75:
    mov ecx, 30
    align 16
L75: dec ecx
    jnz short L75
    imul eax, eax, 1
F75: jmp dword [esi]
    nop
C75: mov eax, esp                            ; 75: tlb, none, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F76
    mov dword [EXPC], C76
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F76 - $$ + 24
    jmp 0x20:J76
J76:
    mov ecx, 30
    align 16
L76: dec ecx
    jnz short L76
    imul eax, eax, 1
F76: call dword [esi]
    nop
C76: mov eax, esp                            ; 76: tlb, none, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F77
    mov dword [EXPC], C77
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F77 - $$ + 24
    jmp 0x20:J77
J77:
    mov ecx, 30
    align 16
L77: dec ecx
    jnz short L77
    imul eax, eax, 1
F77: call near $$ + 0x12345
    nop
C77: mov eax, esp                            ; 77: tlb, none, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F78
    mov dword [EXPC], C78
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F78 - $$ + 24
    jmp 0x20:J78
J78:
    mov ecx, 30
    align 16
L78: dec ecx
    jnz short L78
    imul eax, eax, 1
F78: jmp near $$ + 0x12345
    nop
C78: mov eax, esp                            ; 78: tlb, none, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F79
    mov dword [EXPC], C79
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F79 - $$ + 24
    jmp 0x20:J79
J79:
    mov ecx, 30
    align 16
L79: dec ecx
    jnz short L79
    imul eax, eax, 1
    mov ebx, 5
F79: ret
    nop
C79: mov eax, esp                            ; 79: tlb, imm, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F80
    mov dword [EXPC], C80
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F80 - $$ + 24
    jmp 0x20:J80
J80:
    mov ecx, 30
    align 16
L80: dec ecx
    jnz short L80
    imul eax, eax, 1
    mov ebx, 5
F80: ret 8
    nop
C80: mov eax, esp                            ; 80: tlb, imm, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F81
    mov dword [EXPC], C81
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F81 - $$ + 24
    jmp 0x20:J81
J81:
    mov ecx, 30
    align 16
L81: dec ecx
    jnz short L81
    imul eax, eax, 1
    mov ebx, 5
F81: jmp dword [esi]
    nop
C81: mov eax, esp                            ; 81: tlb, imm, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F82
    mov dword [EXPC], C82
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F82 - $$ + 24
    jmp 0x20:J82
J82:
    mov ecx, 30
    align 16
L82: dec ecx
    jnz short L82
    imul eax, eax, 1
    mov ebx, 5
F82: call dword [esi]
    nop
C82: mov eax, esp                            ; 82: tlb, imm, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F83
    mov dword [EXPC], C83
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F83 - $$ + 24
    jmp 0x20:J83
J83:
    mov ecx, 30
    align 16
L83: dec ecx
    jnz short L83
    imul eax, eax, 1
    mov ebx, 5
F83: call near $$ + 0x12345
    nop
C83: mov eax, esp                            ; 83: tlb, imm, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F84
    mov dword [EXPC], C84
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F84 - $$ + 24
    jmp 0x20:J84
J84:
    mov ecx, 30
    align 16
L84: dec ecx
    jnz short L84
    imul eax, eax, 1
    mov ebx, 5
F84: jmp near $$ + 0x12345
    nop
C84: mov eax, esp                            ; 84: tlb, imm, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F85
    mov dword [EXPC], C85
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F85 - $$ + 24
    jmp 0x20:J85
J85:
    mov ecx, 30
    align 16
L85: dec ecx
    jnz short L85
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F85: ret
    nop
C85: mov eax, esp                            ; 85: tlb, load, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F86
    mov dword [EXPC], C86
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F86 - $$ + 24
    jmp 0x20:J86
J86:
    mov ecx, 30
    align 16
L86: dec ecx
    jnz short L86
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F86: ret 8
    nop
C86: mov eax, esp                            ; 86: tlb, load, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F87
    mov dword [EXPC], C87
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F87 - $$ + 24
    jmp 0x20:J87
J87:
    mov ecx, 30
    align 16
L87: dec ecx
    jnz short L87
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F87: jmp dword [esi]
    nop
C87: mov eax, esp                            ; 87: tlb, load, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F88
    mov dword [EXPC], C88
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F88 - $$ + 24
    jmp 0x20:J88
J88:
    mov ecx, 30
    align 16
L88: dec ecx
    jnz short L88
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F88: call dword [esi]
    nop
C88: mov eax, esp                            ; 88: tlb, load, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F89
    mov dword [EXPC], C89
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F89 - $$ + 24
    jmp 0x20:J89
J89:
    mov ecx, 30
    align 16
L89: dec ecx
    jnz short L89
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F89: call near $$ + 0x12345
    nop
C89: mov eax, esp                            ; 89: tlb, load, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F90
    mov dword [EXPC], C90
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F90 - $$ + 24
    jmp 0x20:J90
J90:
    mov ecx, 30
    align 16
L90: dec ecx
    jnz short L90
    imul eax, eax, 1
    mov ebx, [esi + 0x20]
F90: jmp near $$ + 0x12345
    nop
C90: mov eax, esp                            ; 90: tlb, load, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F91
    mov dword [EXPC], C91
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F91 - $$ + 24
    jmp 0x20:J91
J91:
    mov ecx, 30
    align 16
L91: dec ecx
    jnz short L91
    imul eax, eax, 1
    pop ecx
F91: ret
    nop
C91: mov eax, esp                            ; 91: tlb, popecx, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F92
    mov dword [EXPC], C92
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F92 - $$ + 24
    jmp 0x20:J92
J92:
    mov ecx, 30
    align 16
L92: dec ecx
    jnz short L92
    imul eax, eax, 1
    pop ecx
F92: ret 8
    nop
C92: mov eax, esp                            ; 92: tlb, popecx, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F93
    mov dword [EXPC], C93
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F93 - $$ + 24
    jmp 0x20:J93
J93:
    mov ecx, 30
    align 16
L93: dec ecx
    jnz short L93
    imul eax, eax, 1
    pop ecx
F93: jmp dword [esi]
    nop
C93: mov eax, esp                            ; 93: tlb, popecx, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F94
    mov dword [EXPC], C94
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F94 - $$ + 24
    jmp 0x20:J94
J94:
    mov ecx, 30
    align 16
L94: dec ecx
    jnz short L94
    imul eax, eax, 1
    pop ecx
F94: call dword [esi]
    nop
C94: mov eax, esp                            ; 94: tlb, popecx, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F95
    mov dword [EXPC], C95
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F95 - $$ + 24
    jmp 0x20:J95
J95:
    mov ecx, 30
    align 16
L95: dec ecx
    jnz short L95
    imul eax, eax, 1
    pop ecx
F95: call near $$ + 0x12345
    nop
C95: mov eax, esp                            ; 95: tlb, popecx, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F96
    mov dword [EXPC], C96
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F96 - $$ + 24
    jmp 0x20:J96
J96:
    mov ecx, 30
    align 16
L96: dec ecx
    jnz short L96
    imul eax, eax, 1
    pop ecx
F96: jmp near $$ + 0x12345
    nop
C96: mov eax, esp                            ; 96: tlb, popecx, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F97
    mov dword [EXPC], C97
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F97 - $$ + 24
    jmp 0x20:J97
J97:
    mov ecx, 30
    align 16
L97: dec ecx
    jnz short L97
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F97: ret
    nop
C97: mov eax, esp                            ; 97: tlb, movesp, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F98
    mov dword [EXPC], C98
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F98 - $$ + 24
    jmp 0x20:J98
J98:
    mov ecx, 30
    align 16
L98: dec ecx
    jnz short L98
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F98: ret 8
    nop
C98: mov eax, esp                            ; 98: tlb, movesp, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F99
    mov dword [EXPC], C99
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F99 - $$ + 24
    jmp 0x20:J99
J99:
    mov ecx, 30
    align 16
L99: dec ecx
    jnz short L99
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F99: jmp dword [esi]
    nop
C99: mov eax, esp                            ; 99: tlb, movesp, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F100
    mov dword [EXPC], C100
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F100 - $$ + 24
    jmp 0x20:J100
J100:
    mov ecx, 30
    align 16
L100: dec ecx
    jnz short L100
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F100: call dword [esi]
    nop
C100: mov eax, esp                            ; 100: tlb, movesp, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F101
    mov dword [EXPC], C101
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F101 - $$ + 24
    jmp 0x20:J101
J101:
    mov ecx, 30
    align 16
L101: dec ecx
    jnz short L101
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F101: call near $$ + 0x12345
    nop
C101: mov eax, esp                            ; 101: tlb, movesp, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F102
    mov dword [EXPC], C102
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F102 - $$ + 24
    jmp 0x20:J102
J102:
    mov ecx, 30
    align 16
L102: dec ecx
    jnz short L102
    imul eax, eax, 1
    mov esp, [esi + 0x20]
F102: jmp near $$ + 0x12345
    nop
C102: mov eax, esp                            ; 102: tlb, movesp, jmprel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F103
    mov dword [EXPC], C103
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F103 - $$ + 24
    jmp 0x20:J103
J103:
    mov ecx, 30
    align 16
L103: dec ecx
    jnz short L103
    imul eax, eax, 1
    add esp, 4
F103: ret
    nop
C103: mov eax, esp                            ; 103: tlb, addesp, ret
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F104
    mov dword [EXPC], C104
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F104 - $$ + 24
    jmp 0x20:J104
J104:
    mov ecx, 30
    align 16
L104: dec ecx
    jnz short L104
    imul eax, eax, 1
    add esp, 4
F104: ret 8
    nop
C104: mov eax, esp                            ; 104: tlb, addesp, ret8
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F105
    mov dword [EXPC], C105
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F105 - $$ + 24
    jmp 0x20:J105
J105:
    mov ecx, 30
    align 16
L105: dec ecx
    jnz short L105
    imul eax, eax, 1
    add esp, 4
F105: jmp dword [esi]
    nop
C105: mov eax, esp                            ; 105: tlb, addesp, jmpm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F106
    mov dword [EXPC], C106
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F106 - $$ + 24
    jmp 0x20:J106
J106:
    mov ecx, 30
    align 16
L106: dec ecx
    jnz short L106
    imul eax, eax, 1
    add esp, 4
F106: call dword [esi]
    nop
C106: mov eax, esp                            ; 106: tlb, addesp, callm
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F107
    mov dword [EXPC], C107
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F107 - $$ + 24
    jmp 0x20:J107
J107:
    mov ecx, 30
    align 16
L107: dec ecx
    jnz short L107
    imul eax, eax, 1
    add esp, 4
F107: call near $$ + 0x12345
    nop
C107: mov eax, esp                            ; 107: tlb, addesp, callrel
    out DATA_PORT, eax
    mov esp, KSTK
    BEGIN
    mov dword [EXPI], F108
    mov dword [EXPC], C108
    mov edx, 1
    call near pre
    mov dword [esp + 4], 0x48000
    lea ebx, [esp + 4]
    mov [esi + 0x20], ebx
    invlpg [esp]
    invlpg [esi]
    mov word [CODE_BASE + g2 + 0x20], F108 - $$ + 24
    jmp 0x20:J108
J108:
    mov ecx, 30
    align 16
L108: dec ecx
    jnz short L108
    imul eax, eax, 1
    add esp, 4
F108: jmp near $$ + 0x12345
    nop
C108: mov eax, esp                            ; 108: tlb, addesp, jmprel
    out DATA_PORT, eax
    mov esp, KSTK

    mov al, 1
    out STATUS_PORT, al
    hlt
