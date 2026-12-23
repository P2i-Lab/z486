; p2i_iotss16: IN, OUT, INS and OUTS at level 3 behind a 16-bit TSS with limits from 2Bh to FFFh (tss16). The words demanded are ours; those of a real
; Intel processor (i5, /dev/kvm) differ in cases 3 4 (hexadecimal): the i5 refuses before it reads the word at 66h of the TSS, the 386's microcode
; behind it (that word's page is away in the last third of these cases).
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
; IN, OUT, INS and OUTS at level 3 with IOPL 0 behind a 286 TSS: its limit 2Bh, 65h, 67h, FFFh; the word 66h's page there (in the TLB or not) or away; also in virtual-8086 mode
; words: the case, FA0000vv, the error code, CR2, the place in the code
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
VR  equ 0x2F800                             ; 0 ESP
TS  equ 0x42F9C                             ; its word 66h is at 43002h
PT  equ 0x1000
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC TS, 0x2B, 0x81, 0x0                ; 18
    DESC TS, 0x65, 0x81, 0x0                ; 20
    DESC TS, 0x67, 0x81, 0x0                ; 28
    DESC TS, 0xFFF, 0x81, 0x0               ; 30
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 38 code, level 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 40 data, level 3
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x3FF
    dd ID
%macro SAYE 0
    out DATA_PORT, eax
%endmacro
h0d: mov eax, 0xFA00000D
    jmp short hx
h0e: mov eax, 0xFA00000E
hx: SAYE
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    pop eax
    SAYE
    mov eax, cr2
    SAYE
    pop eax
    SAYE
    mov dword [PT + 0x43 * 4], 0x43007
    mov esp, [VR]
    ret
step:                                       ; EAX = the TSS, EBX = 0 page there and in the TLB, 1 there, 2 away; ESI = the place, EDI = the flags
    pop dword [VR + 4]
    mov ecx, eax
    and byte [GD + ecx + 5], 0xFD
    mov dword [PT + 0x43 * 4], 0x43007
    mov eax, cr3
    mov cr3, eax
    mov dword [TS + 0x60], 0
    mov dword [TS + 0x64], 0x00680000
    mov dword [TS + 0x68], 0
    mov word [TS + 2], 0x7E00
    mov word [TS + 4], 0x10
    ltr cx
    cmp ebx, 2
    jne .a
    mov dword [PT + 0x43 * 4], 0
.a: xor eax, eax
    mov cr2, eax
    mov eax, cr3
    mov cr3, eax
    cmp ebx, 0
    jne .b
    mov eax, [TS + 0x64]
.b: push dword [VR + 4]
    mov [VR], esp
    mov dx, 0x108
    mov ecx, 2
    test edi, 0x20000
    jnz .v
    push dword 0x43
    push dword 0x36000
    push edi
    push dword 0x3B
    push esi
    mov esi, 0x46000
    mov edi, 0x46100
    iretd
.v: push dword 0x4600
    push dword 0x4600
    push dword 0x4600
    push dword 0x4600
    push dword 0x4600
    push dword 0x0F00
    push edi
    push dword CODE_BASE >> 4
    push esi
    xor esi, esi
    mov edi, 0x100
    iretd
p1: in al, dx
    ud2
p2: out dx, eax
    ud2
p3: insb
    ud2
p4: rep outsd
    ud2
BITS 16
q1: in al, dx
    ud2
q2: out dx, eax
    ud2
BITS 32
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
%macro IG 2
    mov dword [ID + %1 * 8], 0x80000 | (%2 - $$)
    mov dword [ID + %1 * 8 + 4], 0x8E00
%endmacro
    IG 13, h0d
    IG 14, h0e
    lgdt [cs:gd2]
    lidt [cs:id2]
    mov esp, 0x38000
%macro ONE 4                                 ; TSS, page, place, flags
    mov eax, %1
    mov ebx, %2
    mov esi, %3 - $$
    mov edi, %4
    call step
%endmacro
%macro SIX 1
    BEGIN                                   ; (a case: the three states of the page)
%assign P 0
%rep 3
    ONE %1, P, p1, 2
    ONE %1, P, p2, 2
    ONE %1, P, p3, 2
    ONE %1, P, p4, 2
    ONE %1, P, q1, 0x20002
    ONE %1, P, q2, 0x23002
%assign P P + 1
%endrep
%endmacro
    SIX 0x18
    SIX 0x20
    SIX 0x28
    SIX 0x30

    mov al, 1
    out STATUS_PORT, al
    hlt
