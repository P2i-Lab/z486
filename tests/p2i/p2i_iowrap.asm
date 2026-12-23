; p2i_iowrap: the I/O permission map with a base above DFFFh and a map of random bits: which word of the TSS answers (tss16). The words demanded are
; ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 1 2 3 4 5 6 7 8 9 a b c d e f 10 11 12 13 14 15 16 17 18 (hexadecimal): the
; Intel486 wraps at 64 KB (Intel's manual, volume 3, differences in I/O map base addresses), a Pentium and later ones refuse.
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
; the I/O permission map with a base above and below DFFFh and a map of random bits: which word of the TSS answers? From 32-bit code, virtual-8086 mode and
; 16-bit code, without and with a 67h prefix. 96 result bits a case (1: #GP): 32 random ports, by OUT of a byte, a word and a double word
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
TS  equ 0x40000                             ; a TSS of up to 128 KB: 40000h-5FFFFh
VR  equ 0x2F800                             ; 0 ESP, 4 bits, 12 count, 24 the random number of the case's ports
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 18 code, level 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 20 data, level 3
    DESC TS, 0x67, 0x89, 0x0                ; 28 task
    DESC CODE_BASE, 0x0FFFF, 0xFB, 0x0      ; 30 code, level 3, 16 bits
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x3FF
    dd ID
hgp:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esp, [VR]
    stc
    ret
hok:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esp, [VR]
    clc
    ret
align 4
stb: dd s0, s1, s2, s3, s4, s5
tab6: dd t0, t1, t2, t3, t4, t5
%macro STUBS 1
%{1}0: out dx, al
    int 0x40
%{1}1: out dx, ax
    int 0x40
%{1}2: out dx, eax
    int 0x40
%{1}3: db 0x67
    out dx, al
    int 0x40
%{1}4: db 0x67
    out dx, ax
    int 0x40
%{1}5: db 0x67
    out dx, eax
    int 0x40
%endmacro
    STUBS s
BITS 16
    STUBS t
BITS 32
; EBX = which stub, EDX = the port, EDI = 0: 32-bit code, 1: virtual-8086 mode, 2: 16-bit code
try1:
    mov [VR], esp
    mov ecx, 0x23
    test edi, edi
    jnz .v
    push dword 0x23
    push dword 0x36000
    push dword 0x0002
    push dword 0x1B
    push dword [cs:stb + ebx * 4]
    mov ds, cx
    mov es, cx
    iretd
.v: cmp edi, 2
    je .w
    push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x8000
    push dword 0x23002
    push dword CODE_BASE >> 4
    push dword [cs:tab6 + ebx * 4]
    iretd
.w: push dword 0x23
    push dword 0x36000
    push dword 0x0002
    push dword 0x33
    push dword [cs:tab6 + ebx * 4]
    mov ds, cx
    mov es, cx
    iretd
set:                                        ; EAX = the map's base, ESI = the TSS's limit
    mov [TS + 0x66], ax
    mov [GD + 0x28], si
    mov word [GD + 0x2A], TS & 0xFFFF
    mov eax, esi
    and eax, 0xF0000
    or eax, 0x00008900 | (TS >> 16)
    mov dword [GD + 0x2C], eax
    mov ax, 0x28
    ltr ax
    ret
; EDI = the mode, EBP = the first of three stubs: 32 random ports each
ports:
    mov dword [VR + 12], 0
.s: mov eax, [VR + 24]
    imul eax, eax, 0x41C64E6D
    add eax, 0x3039
    mov [VR + 24], eax
    mov edx, eax
    shr edx, 12
    and edx, 0xFFFF
    mov ebx, ebp
    push ebp
    push edi
    call try1
    pop edi
    pop ebp
    rcr dword [VR + 4], 1
    inc dword [VR + 12]
    test byte [VR + 12], 31
    jnz .s
    OUTR [VR + 4]
    inc ebp
    cmp dword [VR + 12], 96
    jb .s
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
    mov dword [ID + 13 * 8], 0x80000 | (hgp - $$)
    mov dword [ID + 13 * 8 + 4], 0x8E00
    mov dword [ID + 64 * 8], 0x80000 | (hok - $$)
    mov dword [ID + 64 * 8 + 4], 0xEE00
    mov edi, TS                             ; 128 KB of random bits, one in eight set
    mov ecx, 0x8000
    mov eax, 0x12345678
.f: imul eax, eax, 0x41C64E6D
    add eax, 0x3039
    mov edx, eax
    rol edx, 7
    and edx, eax
    mov ebx, eax
    rol ebx, 17
    and edx, ebx
    mov [edi], edx
    add edi, 4
    loop .f
    mov dword [TS + 4], 0x3A000
    mov dword [TS + 8], 0x10
    mov dword [VR + 24], 0x2468ACE1
    lgdt [cs:gd2]
    lidt [cs:id2]
%macro RB 2                                  ; base, limit: 6 cases
%assign Q 0
%rep 2
%assign M 0
%rep 3
    BEGIN
    mov eax, %1
    mov esi, %2
    call set
    mov edi, M
    mov ebp, Q
    call ports
%assign M M + 1
%endrep
%assign Q Q + 3
%endrep
%endmacro
    RB 0xFFFF, 0x1FFFF                      ; 1-6   (32-bit code, virtual-8086 mode, 16-bit code; the same with 67h)
    RB 0xFFFF, 0x0FFF                       ; 7-C
    RB 0xF123, 0x1FFFF                      ; D-12
    RB 0xF123, 0xFFFF                       ; 13-18
    RB 0xE000, 0x1FFFF                      ; 19-1E the last word that a 64 KB segment holds: FFFFh and 10000h
    RB 0xDFFF, 0x1FFFF                      ; 1F-24
    RB 0x8000, 0x1FFFF                      ; 25-2A
    RB 0x0068, 0x2068                       ; 2B-30

    mov al, 1
    out STATUS_PORT, al
    hlt
