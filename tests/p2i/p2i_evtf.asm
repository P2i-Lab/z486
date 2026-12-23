; p2i_evtf: TF = 1 in front of an instruction that faults, at levels 0 and 3 and in virtual-8086 mode (evfix). The words demanded are a real Intel
; processor's (i5, /dev/kvm).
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
; TF = 1 in front of an instruction that faults, in rings 0 and 3 and in virtual-8086 mode: which handler comes first
TSSA    equ 0x0002E000
%macro SETG 4
    mov eax, %3
    mov [%1], ax
    mov word [%1 + 2], %2
    mov word [%1 + 4], (%4) << 8
    shr eax, 16
    mov [%1 + 6], ax
%endmacro
    jmp near ya_go
%macro HH 1
    push dword 0xFA000000 + %1
    jmp near hx
%endmacro
h0: HH 0
h1: HH 1
h3: HH 3
h4: HH 4
h5: HH 5
h6: HH 6
h7: HH 7
ha: HH 0x0A
hb: HH 0x0B
hc: HH 0x0C
hd: HH 0x0D
he: HH 0x0E
h10:HH 0x10
h11:HH 0x11
hx: mov ax, 0x10
    mov ds, ax
    pop eax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    xor ecx, ecx
.f: mov eax, [esp + ecx * 4]
    out DATA_PORT, eax
    inc ecx
    cmp ecx, 5
    jb .f
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    mov eax, cr0
    and eax, ~0xE
    mov cr0, eax
    mov esp, 0x38000
    jmp dword [RESUME]
%macro PRE 0
    mov dword [0x38000 - 4], 0x11111111
    mov dword [0x38000 - 8], 0x22222222
    mov dword [0x38000 - 12], 0x33333333
    mov dword [0x38000 - 16], 0x44444444
    mov dword [0x38000 - 20], 0x55555555
    mov ebx, 0x90
%endmacro
%macro R0 1+                    ; ring 0
    BEGIN
    PRE
    mov dword [RESUME], %%n
    pushfd
    or dword [esp], 0x100
    push cs
    push dword %%i
    iretd
%%i:%1
%%n:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esp, 0x38000
%endmacro
%macro R3 1+                    ; ring 3, IOPL 0
    BEGIN
    PRE
    mov dword [RESUME], %%n
    mov ax, 0x43
    mov ds, ax
    mov es, ax
    push dword 0x43
    push dword 0x37000
    push dword 0x0102
    push dword 0x3B
    push dword %%i
    iretd
%%i:%1
%%n:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
%endmacro
%macro V86 1+                   ; virtual-8086 mode, IOPL 0
    BEGIN
    PRE
    mov dword [RESUME], %%n
    push dword 0
    push dword 0
    push dword 0x9000
    push dword 0x2000
    push dword 0x3000
    push dword 0x7000
    push dword 0x20102
    push dword CODE_BASE >> 4
    push dword %%i
    iretd
BITS 16
%%i:%1
BITS 32
%%n:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
%endmacro
ya_go:
    SETG CODE_BASE + idt + 0 * 8, 0x08, h0, 0x8E
    SETG CODE_BASE + idt + 1 * 8, 0x08, h1, 0x8E
    SETG CODE_BASE + idt + 3 * 8, 0x08, h3, 0xEE
    SETG CODE_BASE + idt + 4 * 8, 0x08, h4, 0xEE
    SETG CODE_BASE + idt + 5 * 8, 0x08, h5, 0x8E
    SETG CODE_BASE + idt + 6 * 8, 0x08, h6, 0x8E
    SETG CODE_BASE + idt + 7 * 8, 0x08, h7, 0x8E
    SETG CODE_BASE + idt + 10 * 8, 0x08, ha, 0x8E
    SETG CODE_BASE + idt + 11 * 8, 0x08, hb, 0x8E
    SETG CODE_BASE + idt + 12 * 8, 0x08, hc, 0x8E
    SETG CODE_BASE + idt + 13 * 8, 0x08, hd, 0x8E
    SETG CODE_BASE + idt + 14 * 8, 0x08, he, 0x8E
    SETG CODE_BASE + idt + 16 * 8, 0x08, h10, 0x8E
    SETG CODE_BASE + idt + 17 * 8, 0x08, h11, 0x8E
    mov eax, [CODE_BASE + gdt + 8]
    mov [CODE_BASE + gdt + 0x38], eax
    mov eax, [CODE_BASE + gdt + 0x0C]
    or eax, 0x6000
    mov [CODE_BASE + gdt + 0x3C], eax
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x44], 0x00CFF300
    mov dword [CODE_BASE + gdt + 0x48], ((TSSA & 0xFFFF) << 16) | 0x67
    mov dword [CODE_BASE + gdt + 0x4C], 0x00008900 | (TSSA >> 16)
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF      ; 28: not present
    mov dword [CODE_BASE + gdt + 0x2C], 0x00CF1300
    mov edi, TSSA
    mov ax, 0x10
    mov es, ax
    xor eax, eax
    mov ecx, 0x68 / 4
    rep stosd
    mov dword [TSSA + 4], 0x35000
    mov dword [TSSA + 8], 0x10
    mov dword [TSSA + 0x64], 0x00680000
    mov ax, 0x48
    ltr ax
    xor eax, eax
    mov dr6, eax
    fninit
    R0 nop                              ; 1 no fault: the trap
    R0 ud2                              ; 2 #UD
    R0 mov es, bx                       ; 3 #GP(selector)
    R0 {db 0x66, 0x6A, 0x28, 0x07}      ; 4 PUSH 28h (the trap)
    R0 mov es, [idt_w28]                ; 5 #GP or #NP: from the code segment's image
    R0 mov eax, [cs:0xFFFFFFFF]         ; 6 a limit fault
    R0 div dword [ss:0x20000]           ; 7 #DE or not
    R0 bound ebx, [ss:0x20000]          ; 8 #BR
    R0 int3                             ; 9
    R0 int 0x41                         ; 10
    R0 jmp 0x90:0                       ; 11 #GP(selector)
    R0 call 0x28:0                      ; 12
    R0 lldt bx                          ; 13
    R0 mov [0x80000], eax               ; 14 #PF
    R3 cli                              ; 15 #GP(0), IOPL
    R3 hlt                              ; 16 #GP(0), CPL
    R3 in al, 0x60                      ; 17 #GP(0), I/O map
    R3 mov eax, cr0                     ; 18
    R3 int 0x20                         ; 19 a gate that ring 3 may not use
    R3 ud2                              ; 20
    V86 cli                             ; 21 #GP(0)
    V86 int 0x21                        ; 22 #GP(0)
    V86 pushf                           ; 23
    V86 hlt                             ; 24
    V86 in al, 0x60                     ; 25
    V86 iret                            ; 26
    V86 mov ax, [0]                     ; 27 #PF
    V86 lldt ax                         ; 28 #UD
    ; 29, 30: an x87 instruction with CR0.EM and with CR0.TS
    BEGIN
    PRE
    mov dword [RESUME], n29
    mov eax, cr0
    or al, 4
    mov cr0, eax
    pushfd
    or dword [esp], 0x100
    push cs
    push dword i29
    iretd
i29:fld1
n29:
    mov esp, 0x38000
    BEGIN
    PRE
    mov dword [RESUME], n30
    mov eax, cr0
    or al, 0x0A
    mov cr0, eax
    pushfd
    or dword [esp], 0x100
    push cs
    push dword i30
    iretd
i30:fwait
n30:
    mov esp, 0x38000
    jmp short enn
idt_w28: dw 0x28, 0
enn:

    mov al, 1
    out STATUS_PORT, al
    hlt
