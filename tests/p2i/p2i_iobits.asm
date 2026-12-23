; p2i_iobits: the I/O permission map: which bits a transfer of 1, 2 and 4 bytes looks at, INS and OUTS too (io4). The words demanded are a real Intel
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
; the I/O permission map, part 2: which bits a transfer of 1, 2, 4 bytes looks at; the map's base near 64 KB and beyond the limit, from 32-bit code, 16-bit
; code and virtual-8086 mode (IOPL 3); INS and OUTS
; every test: IOPL 0; result bits (1: #GP), 32 a word
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
TS  equ 0x40000                             ; a TSS of up to 128 KB: 40000h-5FFFFh
VR  equ 0x2F800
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
stb: dd s0, s1, s2, s3, s4, s5, s6, s7, s8, s9
tab6: dd t0, t1, t2, t3, t4, t5, t6, t7, t8, t9
s0: out dx, al
    int 0x40
s1: out dx, ax
    int 0x40
s2: out dx, eax
    int 0x40
s3: in al, dx
    int 0x40
s4: in ax, dx
    int 0x40
s5: in eax, dx
    int 0x40
s6: outsd
    int 0x40
s7: insd
    int 0x40
s8: rep outsw
    int 0x40
s9: insb
    int 0x40
BITS 16
t0: out dx, al
    int 0x40
t1: out dx, ax
    int 0x40
t2: out dx, eax
    int 0x40
t3: in al, dx
    int 0x40
t4: in ax, dx
    int 0x40
t5: in eax, dx
    int 0x40
t6: outsd
    int 0x40
t7: insd
    int 0x40
t8: rep outsw
    int 0x40
t9: insb
    int 0x40
BITS 32
; EBX = which stub, EDX = the port, EDI = 0: 32-bit code, 1: virtual-8086 mode, 2: 16-bit code
try1:
    mov [VR], esp
    mov ax, 0x23
    mov ecx, 1
    test edi, edi
    jnz .v
    push dword 0x23
    push dword 0x36000
    push dword 0x0002
    push dword 0x1B
    push dword [cs:stb + ebx * 4]
    mov ds, ax
    mov es, ax
    mov esi, 0x28000
    mov edi, 0x28100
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
    mov esi, 0x8000
    mov edi, 0x8100
    iretd
.w: push dword 0x23
    push dword 0x36000
    push dword 0x0002
    push dword 0x33
    push dword [cs:tab6 + ebx * 4]
    mov ds, ax
    mov es, ax
    mov esi, 0x8000
    mov edi, 0x8100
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
; ------ which bits: one 1 in the map at bit EBP (0-15), ports 0-7 in EDX
mbits:                                      ; EBX = the stub, EDI = the mode: 128 tests
    mov dword [VR + 4], 0
    mov dword [VR + 12], 0
    xor ebp, ebp
.b: mov eax, 1
    mov ecx, ebp
    shl eax, cl
    mov [TS + 0x68], eax
    xor edx, edx
.p: push ebp
    push ebx
    push edi
    push edx
    call try1
    pop edx
    pop edi
    pop ebx
    pop ebp
    rcr dword [VR + 4], 1
    inc dword [VR + 12]
    test byte [VR + 12], 31
    jnz .n
    OUTR [VR + 4]
.n: inc edx
    cmp edx, 8
    jb .p
    inc ebp
    cmp ebp, 16
    jb .b
    ret
; ------ the ports of a list with the map as it is
plist:                                      ; EBX = the stub, EDI = the mode
    mov dword [VR + 4], 0
    mov dword [VR + 12], 0
    mov dword [VR + 16], pl - $$
.p: mov esi, [VR + 16]
    movzx edx, word [cs:esi]
    push ebx
    push edi
    call try1
    pop edi
    pop ebx
    rcr dword [VR + 4], 1
    add dword [VR + 16], 2
    cmp dword [VR + 16], ple - $$
    jb .p
    OUTR [VR + 4]
    ret
pl: dw 0, 7, 8, 15, 16, 0x20, 0x21, 0x3C, 0x40, 0x43, 0x60, 0x64, 0x70, 0x71, 0xA0, 0xA1
    dw 0x170, 0x1F0, 0x1F7, 0x220, 0x2F8, 0x378, 0x3C0, 0x3C9, 0x3DA, 0x3F8, 0x800, 0x1000, 0x7FFF, 0x8000, 0xFFF0, 0xFFFF
ple:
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
    mov edi, TS
    mov ecx, 0x8000
    rep stosd
    mov dword [TS + 4], 0x3A000
    mov dword [TS + 8], 0x10
    lgdt [cs:gd2]
    lidt [cs:id2]
%macro MB 2                                  ; which bits a transfer looks at: the mode, the stub
    BEGIN
    mov eax, 0x68
    mov esi, 0x70
    call set
    mov ebx, %2
    mov edi, %1
    call mbits
%endmacro
    MB 0, 0
    MB 0, 1
    MB 0, 2
    MB 0, 5
    MB 0, 6
    MB 1, 1
    MB 1, 2
    MB 1, 5
    MB 1, 8
    MB 2, 2

    mov al, 1
    out STATUS_PORT, al
    hlt
