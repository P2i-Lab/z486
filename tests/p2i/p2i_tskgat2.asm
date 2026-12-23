; p2i_tskgat2: a task switch by NMI and by INTR, a fault at its end through an interrupt gate: what is saved, the links, the way back (tssflg). The
; words demanded are ours (the i5 was not asked).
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
; (crar_tg with the bench's NMI and INTR as the third and fourth way in, and interrupt gates for the faults) a fault (or the T bit's #DB) at the end of a task switch: what is saved in the TSS of the new task, the links, the way back into it
; ways 0 JMP, 1 CALL, 2 INT; wrong: 0 nothing, 1 FS not present, 2 the T bit, 3 SS not present, 4 the LDT not present; the new task at level 0, at level 3 or in virtual-8086 mode
; words: FA0000vv, the error code, TB's EIP, EFLAGS, CS, SS, ESP as saved, the links of C and B, CR3, C's EFLAGS; then the task B's own words: flags
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
VR  equ 0x2F800                             ; 0 ESP, 4 kind, 8 what is wrong
TA  equ 0x40000
TB  equ 0x42000                             ; the task that is entered
TC  equ 0x43000                             ; the handlers' task
INTV equ 0x20
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC TA, 0x67, 0x89, 0x0                ; 18
    DESC TB, 0x67, 0x89, 0x0                ; 20
    DESC TC, 0x67, 0x89, 0x0                ; 28
    DESC 0, 0xFFFFF, 0x73, 0xC              ; 30 data, not present
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 38 code, level 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 40 data, level 3
    DESC 0x44000, 0x1F, 0x02, 0x0           ; 48 LDT, not present
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x3FF
    dd ID
%macro SAYE 0
    out DATA_PORT, eax
%endmacro
%macro HF 2
%1: mov ebx, 0xFA000000 + %2
    jmp near hf
%endmacro
    HF f01, 1
    HF f08, 8
    HF f0a, 10
    HF f0b, 11
    HF f0c, 12
    HF f0d, 13
    HF f0e, 14
hf: mov ax, 0x10
    mov ds, ax
    mov eax, ebx
    SAYE
%assign K 0
%rep 6
    mov eax, [esp + K]
    SAYE
%assign K K + 4
%endrep
    pushfd
    pop eax
    SAYE
    str ax
    SAYE
    jmp near out1
tc: mov eax, 0xFA0000CC                     ; the handler: which vector is told by EAX of TB's fault: none, the case tells it
    SAYE
    cmp dword [VR + 8], 2
    je .t
    pop eax                                 ; the error code
    SAYE
.t: mov eax, [TB + 0x20]
    SAYE
    mov eax, [TB + 0x24]
    SAYE
    mov eax, [TB + 0x4C]
    SAYE
    mov eax, [TB + 0x50]
    SAYE
    mov eax, [TB + 0x38]
    SAYE
    mov eax, [TC]
    SAYE
    mov eax, [TB]
    SAYE
    mov eax, [TA + 0x24]
    SAYE
    pushfd
    pop eax
    SAYE
    mov dword [TB + 0x58], 0x10             ; what was wrong is right again
    cmp dword [VR + 4], 1
    jne .n
    mov dword [TB + 0x58], 0x43
.n: mov dword [TB + 0x60], 0
    mov word [TB + 0x64], 0
    cmp dword [VR + 8], 3
    jne .m
    mov dword [TB + 0x50], 0x10
    cmp dword [VR + 4], 1
    jne .m
    mov dword [TB + 0x50], 0x43
.m: mov dword [VR + 8], 9
    iretd
    jmp near tc
tb: mov eax, 0x600D0000                     ; level 0
    SAYE
    pushfd
    pop eax
    SAYE
    jmp near out1
tb3: int 0x44
BITS 16
tv: int 0x44
BITS 32
h44: mov ax, 0x10
    mov ds, ax
    mov eax, 0x600D0044
    SAYE
    mov eax, [esp]
    SAYE
    mov eax, [esp + 4]
    SAYE
    mov eax, [esp + 8]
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
    mov byte [GD + 0x18 + 5], 0x89
    jmp 0x18:0
align 4
wtab: dd w0, w1, w2, w3
w0: jmp 0x20:0
w1: call 0x20:0
w2: mov al, 2                                ; NMI
    out 0xE8, al
    jmp short w4
w3: mov al, 1                                ; INTR
    out 0xE8, al
    sti
w4: mov ecx, 400
.l: loop .l
    mov eax, 0x0BAD0BAD
    SAYE
    ret
step:
    mov edi, TB
    mov ecx, 0x1A
    xor eax, eax
    rep stosd
    mov edi, TC
    mov ecx, 0x1A
    rep stosd
    mov eax, cr3
    mov [TB + 0x1C], eax
    mov [TC + 0x1C], eax
    mov dword [TB + 4], 0x3B000
    mov dword [TB + 8], 0x10
    mov dword [TB + 0x64], 0x680000
    mov dword [TC + 0x64], 0x680000
    mov dword [TC + 0x20], tc - $$
    mov dword [TC + 0x24], 2
    mov dword [TC + 0x38], 0x3C000
    mov dword [TC + 0x4C], 8
    mov eax, 0x10
    mov [TC + 0x48], eax
    mov [TC + 0x50], eax
    mov [TC + 0x54], eax
    mov [TC + 0x58], eax
    mov [TC + 0x5C], eax
    mov dword [TB + 0x24], 0x3893           ; OF, IOPL 3, SF, AF, CF
    mov dword [TB + 0x38], 0x7F00
    cmp dword [VR + 4], 1
    je .p
    ja .v
    mov dword [TB + 0x20], tb - $$
    mov dword [TB + 0x38], 0x36000
    mov dword [TB + 0x4C], 0x08
    jmp short .s
.p: mov dword [TB + 0x20], tb3 - $$
    mov dword [TB + 0x4C], 0x3B
    mov eax, 0x43
.s: mov [TB + 0x50], eax
    mov [TB + 0x48], eax
    mov [TB + 0x54], eax
    mov [TB + 0x58], eax
    mov [TB + 0x5C], eax
    jmp short .q
.v: mov dword [TB + 0x24], 0x23893
    mov dword [TB + 0x20], tv - $$ - 32
    mov dword [TB + 0x4C], (CODE_BASE >> 4) + 2
    mov dword [TB + 0x50], 0x2100
    mov dword [TB + 0x48], 0x2200
    mov dword [TB + 0x54], 0x2300
    mov dword [TB + 0x58], 0x2400
    mov dword [TB + 0x5C], 0x2500
.q: cmp dword [VR + 8], 1
    jne .q2
    mov dword [TB + 0x58], 0x30
.q2: cmp dword [VR + 8], 2
    jne .q3
    mov word [TB + 0x64], 1
.q3: cmp dword [VR + 8], 3
    jne .q4
    mov dword [TB + 0x50], 0x33
    cmp dword [VR + 4], 1
    je .q4
    mov dword [TB + 0x50], 0x30
.q4: cmp dword [VR + 8], 4
    jne .r
    mov dword [TB + 0x60], 0x48
.r: mov byte [GD + 0x20 + 5], 0x89
    mov byte [GD + 0x28 + 5], 0x89
    mov [VR], esp
    push dword 0x0AD5
    popfd
    jmp [cs:wtab + ebx * 4]
back:
    pushfd                                  ; an IRET lets the next NMI in
    push cs
    push dword .x - $$
    iretd
.x: str eax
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
%macro TG 3                                 ; vector, task, access byte
    mov dword [ID + %1 * 8], %2 << 16
    mov dword [ID + %1 * 8 + 4], %3 << 8
%endmacro
%macro IH 2
    mov dword [ID + %1 * 8], 0x80000 | (%2 - $$)
    mov dword [ID + %1 * 8 + 4], 0x8E00
%endmacro
    IH 1, f01
    IH 8, f08
    IH 10, f0a
    IH 11, f0b
    IH 12, f0c
    IH 13, f0d
    IH 14, f0e
    TG 2, 0x20, 0x85
    TG INTV, 0x20, 0x85
    TG 0x42, 0x20, 0xE5
    mov dword [ID + 0x44 * 8], 0x80000 | (h44 - $$)
    mov dword [ID + 0x44 * 8 + 4], 0xEE00
    mov eax, cr3
    mov [TA + 0x1C], eax
    mov dword [TA + 0x60], 0
    mov dword [TA + 0x64], 0x680000
    mov dword [TA + 4], 0x3A000
    mov dword [TA + 8], 0x10
    lgdt [cs:gd2]
    lidt [cs:id2]
    mov ax, 0x18
    ltr ax
    xor eax, eax
    lldt ax
    mov esp, 0x38000
%assign K 0
%rep 3
%assign F 0
%rep 5
%assign W 0
%rep 4
    BEGIN                                   ; four ways each: JMP, CALL, NMI, INTR; good, FS, T, SS, LDT; level 0, level 3, virtual-8086 mode
    mov dword [VR + 4], K
    mov dword [VR + 8], F
    mov ebx, W
    call step
%assign W W + 1
%endrep
%assign F F + 1
%endrep
%assign K K + 1
%endrep

    mov al, 1
    out STATUS_PORT, al
    hlt
