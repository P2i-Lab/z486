; p2i_tskv86: the frame of a fault, or of the T bit's trap, at the end of a switch to a virtual-8086 task or a task of level 3 (tssflg). The words
; demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 4 5 6 7 8 9 a b c d e f 10 11 12 13 14 15 (hexadecimal): the i5's
; side switches tasks in the hypervisor's software: no trap for the T bit, and it ends at the seventh case.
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
; the frame of a fault (LDT or data segment not present) or of the T bit's #DB at the end of a switch to a virtual-8086 task or to a task of level 3, and of a return to a virtual-8086 task by IRET
; Ways in: 0 JMP, 1 CALL, 2 INT by a task gate (from level 0); 3: the first task is a virtual-8086 one, INT by a task gate to a level 0 task and IRET back
; Words: FA0000vv, the error code when there is one, then EIP, CS, EFLAGS, ESP, SS and (VM = 1) ES, DS, FS, GS; CS of the handler, TR, the link, the TSS's flags of the task that was left
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
VR  equ 0x2F800                             ; 0: ESP, 4: kind of the new task, 8: what is wrong, 12: way
TA  equ 0x40000                             ; the first task
TB  equ 0x42000                             ; the task that is entered
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC TA, 0x67, 0x89, 0x0                ; 18
    DESC TB, 0x67, 0x89, 0x0                ; 20
    DESC 0, 0xFFFFF, 0x73, 0xC              ; 28 data, not present
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 30 code, level 3
    DESC 0x44000, 0x1F, 0x02, 0x0           ; 38 LDT, not present
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 40 data, level 3
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x3FF
    dd ID
%macro SAYE 0
    out DATA_PORT, eax
%endmacro
%macro HX 3                                 ; label, mark, 1: it has an error code
%1: push eax
    push ds
    push ecx
    push esi
    mov ax, 0x10
    mov ds, ax
    mov eax, 0xFA000000 + %2
    SAYE
    lea esi, [esp + 16]
    mov ecx, %3
    jmp near hx
%endmacro
    HX h01, 0x01, 0
    HX h06, 0x06, 0
    HX h08, 0x08, 1
    HX h0a, 0x0A, 1
    HX h0b, 0x0B, 1
    HX h0c, 0x0C, 1
    HX h0d, 0x0D, 1
    HX h0e, 0x0E, 1
hx: jecxz .n
    lodsd                                   ; the error code
    SAYE
.n: mov ecx, 3
.l: lodsd
    SAYE
    dec ecx
    jnz .l
    test byte [esi - 2], 2                  ; VM
    jnz .v
    test byte [esi - 8], 3                  ; from an outer level
    jz .z
    mov ecx, 2
    jmp short .m
.v: mov ecx, 6
.m: lodsd
    SAYE
    dec ecx
    jnz .m
.z: mov ax, cs
    shl eax, 16
    str ax
    SAYE
    mov eax, [TB]
    SAYE
    mov eax, [TA + 0x24]
    SAYE
    pushfd
    pop eax
    and eax, 0xFFFFFF2A
    SAYE
out1:                                       ; back to the first task, whatever the flags say
    mov ax, 0x10
    mov ds, ax
    mov eax, [VR]
    mov [dword TA + 0x38], eax
    mov dword [dword TA + 0x20], back - $$
    mov dword [dword TA + 0x24], 2
    mov dword [dword TA + 0x4C], 8
    mov eax, 0x10
    mov [dword TA + 0x48], eax
    mov [dword TA + 0x50], eax
    mov [dword TA + 0x54], eax
    mov [dword TA + 0x58], eax
    mov [dword TA + 0x5C], eax
    mov dword [dword TA + 0x60], 0
    mov dword [dword TA + 0x64], 0x680000
    str ax
    cmp ax, 0x18
    je .a
    mov byte [GD + 0x18 + 5], 0x89
    jmp 0x18:0
.a: mov ax, 0x10
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, [VR]
    jmp near back
; ------ INT 44h: the new task ran
h44: push eax
    push ds
    push ecx
    push esi
    mov ax, 0x10
    mov ds, ax
    mov eax, 0x600D0044
    SAYE
    lea esi, [esp + 16]
    xor ecx, ecx
    jmp near hx
; ------ the task B at level 0 (way 3): back by IRET
tb0: mov eax, [dword TA + 0x24]
    SAYE
    mov eax, [VR + 8]
    cmp eax, 1
    jne .a
    mov word [dword TA + 0x64], 1           ; the T bit of the first task
.a: cmp eax, 2
    jne .b
    mov dword [dword TA + 0x60], 0x38       ; its LDT is not there
.b: iretd
    jmp near tb0
; ------ the new task, 32-bit code at level 3, and the virtual-8086 one
tb3: int 0x44
BITS 16
tv: int 0x44
sv: int 0x42
    int 0x44
BITS 32
align 4
wtab: dd w0, w1, w2, w3
w0: jmp 0x20:0
w1: call 0x20:0
w2: int 0x42
w3: push dword 0x1100                       ; GS FS DS ES SS ESP EFLAGS CS EIP
    push dword 0x1200
    push dword 0x1300
    push dword 0x1400
    push dword 0x2000
    push dword 0x8000
    push dword 0x23895
    push dword (CODE_BASE >> 4) + 1
    push dword sv - $$ - 16
    iretd
step:
    mov edi, TB
    mov ecx, 0x1A
    xor eax, eax
    rep stosd
    mov eax, cr3
    mov [TB + 0x1C], eax
    mov dword [TB + 4], 0x3B000
    mov dword [TB + 8], 0x10
    mov dword [TB + 0x64], 0x680000
    cmp dword [VR + 12], 3
    je .w3
    mov dword [TB + 0x24], 0x3893           ; OF, IOPL 3, SF, AF, CF
    mov dword [TB + 0x38], 0x7F00
    cmp dword [VR + 4], 0
    jne .p
    mov dword [TB + 0x24], 0x23893          ; virtual-8086
    mov dword [TB + 0x20], tv - $$ - 32
    mov dword [TB + 0x4C], (CODE_BASE >> 4) + 2
    mov dword [TB + 0x50], 0x2100
    mov dword [TB + 0x48], 0x2200
    mov dword [TB + 0x54], 0x2300
    mov dword [TB + 0x58], 0x2400
    mov dword [TB + 0x5C], 0x2500
    jmp short .q
.p: mov dword [TB + 0x20], tb3 - $$
    mov dword [TB + 0x4C], 0x33
    mov eax, 0x43
    mov [TB + 0x50], eax
    mov [TB + 0x48], eax
    mov [TB + 0x54], eax
    mov [TB + 0x58], eax
    mov [TB + 0x5C], eax
    jmp short .q
.w3: mov dword [TB + 0x24], 2
    mov dword [TB + 0x20], tb0 - $$
    mov dword [TB + 0x38], 0x36000
    mov dword [TB + 0x4C], 0x08
    mov eax, 0x10
    mov [TB + 0x50], eax
    mov [TB + 0x48], eax
    mov [TB + 0x54], eax
    mov [TB + 0x58], eax
    mov [TB + 0x5C], eax
    jmp short .r
.q: cmp dword [VR + 8], 1
    jne .q2
    mov word [TB + 0x64], 1
.q2: cmp dword [VR + 8], 2
    jne .q3
    mov dword [TB + 0x60], 0x38
.q3: cmp dword [VR + 8], 3
    jne .r
    mov dword [TB + 0x58], 0x2B             ; FS: not present (level 3); in virtual-8086 mode it is a paragraph
.r: mov byte [GD + 0x20 + 5], 0x89
    mov [VR], esp
    mov ebx, [VR + 12]
    push dword 0x0AD5
    popfd
    jmp [cs:wtab + ebx * 4]
back:
    str ax
    SAYE
    ret
body:
    mov ax, 0x10
    mov es, ax
    mov esi, CODE_BASE + g2
    mov edi, GD
    mov ecx, (g2e - g2) / 4
    rep movsd
    mov edi, ID
    mov ecx, 0x100
    xor eax, eax
    rep stosd
%macro IG 3                                 ; vector, handler, access byte
    mov dword [ID + %1 * 8], 0x80000 | (%2 - $$)
    mov dword [ID + %1 * 8 + 4], %3 << 8
%endmacro
    IG 1, h01, 0x8E
    IG 6, h06, 0x8E
    IG 8, h08, 0x8E
    IG 10, h0a, 0x8E
    IG 11, h0b, 0x8E
    IG 12, h0c, 0x8E
    IG 13, h0d, 0x8E
    IG 14, h0e, 0x8E
    IG 0x44, h44, 0xEE
    mov dword [ID + 0x42 * 8], 0x200000     ; INT 42h: a task gate, level 3
    mov dword [ID + 0x42 * 8 + 4], 0xE500
    mov edi, TA
    mov ecx, 0x1000
    xor eax, eax
    rep stosd
    mov eax, cr3
    mov [TA + 0x1C], eax
    mov word [TA + 0x66], 0x68
    mov dword [TA + 4], 0x3A000
    mov dword [TA + 8], 0x10
    lgdt [cs:gd2]
    lidt [cs:id2]
    mov ax, 0x18
    ltr ax
    mov esp, 0x38000
%macro ONE 3                                 ; kind (0 virtual-8086, 1 level 3), what is wrong (0 nothing, 1 T bit, 2 LDT, 3 FS), way
    BEGIN
    mov dword [VR + 4], %1
    mov dword [VR + 8], %2
    mov dword [VR + 12], %3
    call step
%endmacro
    ONE 0, 0, 0                             ; 1-3 a virtual-8086 task by JMP, CALL, INT
    ONE 0, 0, 1
    ONE 0, 0, 2
    ONE 0, 1, 0                             ; 4-6 its T bit
    ONE 0, 1, 1
    ONE 0, 1, 2
    ONE 0, 2, 0                             ; 7-9 its LDT is not there
    ONE 0, 2, 1
    ONE 0, 2, 2
    ONE 1, 0, 0                             ; A-C a task of level 3
    ONE 1, 0, 1
    ONE 1, 0, 2
    ONE 1, 1, 0                             ; D-F its T bit
    ONE 1, 1, 1
    ONE 1, 1, 2
    ONE 1, 3, 0                             ; 10-12 its FS is not there
    ONE 1, 3, 1
    ONE 1, 3, 2
    ONE 0, 0, 3                             ; 13 a virtual-8086 task left by INT, entered again by IRET
    ONE 0, 1, 3                             ; 14 the same, its T bit
    ONE 0, 2, 3                             ; 15 the same, its LDT

    mov al, 1
    out STATUS_PORT, al
    hlt
