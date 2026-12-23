; p2i_iretrf: IRETD, IRET and POPFD bring RF to an instruction that has a breakpoint: at level 0, at level 3, in virtual-8086 mode (iretrf). The words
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
; does IRETD (IRET, POPFD) bring RF = 1 to an instruction that has a breakpoint: at level 0, at level 3 without a change of level, in virtual-8086 mode with
; IOPL 3, from level 0 to both. Every #DB shows EIP, flags (RF), DR6, at most three
    jmp near body
GD  equ 0x2C000
TS  equ 0x2D000
ID  equ 0x2E000
VSP equ 0x2B008
LFT equ 0x2B00C
T   equ 0x30010
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC 0, 0xFFFFF, 0xFB, 0xC              ; 18 code, level 3, 32 bits
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 20 data, level 3
    DESC TS, 0x67, 0x89, 0x0                ; 28 task
    DESC 0, 0xFFFFF, 0x9B, 0xC              ; 30 code, level 0, flat
    DESC 0x30000, 0xFFFF, 0x9B, 0x0         ; 38 code, level 0, 16 bits
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x7FF
    dd ID
%macro HD 2
hh%1:
%if %2 == 0
    push dword 0
%endif
    push dword %1
    jmp near show
%endmacro
%assign V 0
%rep 20
    %if (V == 8) || (V == 10) || (V == 11) || (V == 12) || (V == 13) || (V == 14) || (V == 17)
    HD V, 1
    %else
    HD V, 0
    %endif
    %assign V V + 1
%endrep
show:
    pushad
    mov bx, 0x10
    mov ds, bx
    mov es, bx
    mov ebp, esp
    mov eax, [ebp + 32]
    shl eax, 24
    mov ecx, [ebp + 40]
    sub ecx, 0x10
    mov ax, cx
    out DATA_PORT, eax
    mov eax, [ebp + 48]
    and eax, 0x30300
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    cmp dword [ebp + 32], 1
    jne .out
    dec dword [LFT]
    jz .out
    popad
    add esp, 8
    iretd
.out:
    xor eax, eax
    mov dr7, eax
    mov ax, 0x10
    mov ss, ax
    mov esp, [VSP]
    push dword 2
    popfd
    ret
; ESI: the piece (16 bytes); EDX: the kind of code; EDI: which byte has the breakpoint
run:
    mov [VSP], esp
    lea eax, [edi + T]
    mov dr0, eax
    mov edi, T
    mov ecx, 5
    db 0x2E
    rep movsd
    xor eax, eax
    mov dr6, eax
    mov dword [LFT], 3
    mov dword [0x28000], T + 12             ; 32-bit frame of the piece's own IRETD: goes to T + 12
    mov dword [0x28004], 0x30
    mov dword [0x28008], 0x10002
    cmp edx, 1
    je .l3
    cmp edx, 2
    je .v86
    cmp edx, 3
    je .c16
    cmp edx, 4
    je .l3rf
    cmp edx, 5
    je .v86rf
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x28000
    push dword 0x2
    push dword 0x30
    push dword T
    jmp near .go
.c16:
    mov dword [0x28000], T - 0x30000 + 12
    mov dword [0x28004], 0x38
    mov esp, 0x28000
    push dword 0x2
    push dword 0x38
    push dword T - 0x30000
    jmp near .go
.l3rf:
    mov ebx, 0x10002
    jmp near .l3a
.l3:
    mov ebx, 2
.l3a:
    mov dword [0x28004], 0x1B
    push dword 0x23
    push dword 0x28000
    push ebx
    push dword 0x1B
    push dword T
    jmp near .go
.v86rf:
    mov ebx, 0x33002
    jmp near .v86a
.v86:
    mov ebx, 0x23002
.v86a:
    mov dword [0x28000], 0x001C             ; 3000:001C
    mov dword [0x28004], 0x3000
    push dword 0x2000                       ; GS FS DS ES SS
    push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x8000
    push ebx
    push dword 0x3000
    push dword T - 0x30000
.go:
    mov eax, 3
    mov dr7, eax
    mov eax, 0x10
    iretd
%macro P 1+
%%s: db %1
    times 12 - ($ - %%s) db 0x90
    db 0x40, 0x41, 0x43, 0x0F, 0x0B, 0x0F, 0x0B, 0x90
%endmacro
pcs:
p1: P 0xCF                                  ; IRET(D) of the segment's size
p2: P 0x66, 0xCF                            ; the other size
p3: P 0x68, 0x02, 0x00, 0x01, 0x00, 0x9D    ; PUSH 10002h, POPFD (32-bit code)
p4: P 0x66, 0x68, 0x02, 0x00, 0x01, 0x00, 0x66, 0x9D        ; the same in 16-bit code
%macro R 3                                  ; piece, kind, breakpoint
    BEGIN
    mov esi, %1 - $$
    mov edx, %2
    mov edi, %3
    call run
%endmacro
body:
    mov esi, CODE_BASE + g2
    mov edi, GD
    mov ecx, (g2e - g2) / 4
    rep movsd
    lgdt [cs:gd2]
    mov edi, TS
    mov ecx, 0x1A
    xor eax, eax
    rep stosd
    mov dword [TS + 4], 0x2A000
    mov dword [TS + 8], 0x10
    mov dword [TS + 0x64], 0x00680000
    mov ax, 0x28
    ltr ax
    mov edi, ID
    mov ecx, 0x100
    xor eax, eax
    rep stosd
%assign V 0
%rep 20
    mov dword [ID + V * 8], 0x80000 | (hh %+ V - $$)
    mov dword [ID + V * 8 + 4], 0xEE00
    %assign V V + 1
%endrep
    lidt [cs:id2]
    R p1, 0, 12                             ; 1 IRETD at level 0, RF = 1, to the instruction with the breakpoint
    R p1, 1, 12                             ; 2 at level 3, the level stays
    R p2, 2, 12                             ; 3 in virtual-8086 mode, IOPL 3 (66h)
    R p2, 3, 12                             ; 4 at level 0 in 16-bit code (66h)
    R p3, 0, 6                              ; 5 POPFD at level 0, the breakpoint behind it
    R p3, 1, 6                              ; 6 at level 3
    R p4, 2, 8                              ; 7 in virtual-8086 mode
    R p1, 4, 0                              ; 8 from level 0 to level 3 with RF = 1: the breakpoint on the first instruction
    R p1, 5, 0                              ; 9 to virtual-8086 mode
    R p1, 0, 13                             ; A the instruction behind the target
    R p1, 1, 13                             ; B at level 3
    R p1, 4, 1                              ; C

    mov al, 1
    out STATUS_PORT, al
    hlt
