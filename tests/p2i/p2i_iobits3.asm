; p2i_iobits3: the I/O permission map in an absent page: its word, its second byte, the word with its base; from 32-bit, 16-bit and virtual-8086 code
; (io4). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; the I/O permission map in a page that is not there: the word of the map (whole, or its second byte), the word that holds the map's base; from 32-bit code, virtual-8086 mode and 16-bit code
; words of a page fault: FA00000E, error code, CR2, EIP, CS, EFLAGS (RF, VM, IOPL), ESP; the handler brings the page and goes back. Then the result: 1 = #GP, ECX, ESI, EDI, the EIP pushed
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
TS  equ 0x40000
VR  equ 0x2F800                             ; 0 ESP, 4 the PTE's address, 8 its page, 16 IOPL's bits, 20 pushed EIP
PT  equ 0x1000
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
%macro SAYE 0
    out DATA_PORT, eax
%endmacro
hgp:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov eax, [esp + 4]
    mov [VR + 20], eax
    mov esp, [VR]
    stc
    ret
hok:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov eax, [esp]
    mov [VR + 20], eax
    mov esp, [VR]
    clc
    ret
hpf:                                        ; error code, EIP, CS, EFLAGS, ESP
    push eax
    push ebx
    push ds
    mov ax, 0x10
    mov ds, ax
    mov eax, 0xFA00000E
    SAYE
    mov eax, [esp + 12]
    SAYE
    mov eax, cr2
    SAYE
    mov eax, [esp + 16]
    SAYE
    mov eax, [esp + 20]
    SAYE
    mov eax, [esp + 24]
    and eax, 0x3F700
    SAYE
    mov eax, [esp + 28]
    SAYE
    mov ebx, [VR + 4]
    mov eax, [VR + 8]
    or eax, 7
    mov [ebx], eax
    mov eax, cr3
    mov cr3, eax
    pop ds
    pop ebx
    pop eax
    add esp, 4
    iretd
align 4
stb: dd s0, s1, s2, s3, s4, s5, s6, s7, s8, s9
tab6: dd t0, t1, t2, t3, t4, t5, t6, t7, t8, t9
%macro STUBS 1
%{1}0: out dx, al
    int 0x40
%{1}1: out dx, ax
    int 0x40
%{1}2: out dx, eax
    int 0x40
%{1}3: in al, dx
    int 0x40
%{1}4: in ax, dx
    int 0x40
%{1}5: in eax, dx
    int 0x40
%{1}6: rep outsb
    int 0x40
%{1}7: rep insw
    int 0x40
%{1}8: rep outsd
    int 0x40
%{1}9: insd
    int 0x40
%endmacro
    STUBS s
BITS 16
    STUBS t
BITS 32
; EBX = which stub, EDX = the port, EDI = 0: 32-bit code, 1: virtual-8086 mode, 2: 16-bit code; [VR + 16] = IOPL's bits
try1:
    mov [VR], esp
    mov ecx, 0x23
    mov eax, [VR + 16]
    or eax, 2
    test edi, edi
    jnz .v
    push dword 0x23
    push dword 0x36000
    push eax
    push dword 0x1B
    push dword [cs:stb + ebx * 4]
    mov ds, cx
    mov es, cx
    mov ecx, 3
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
    or eax, 0x20000
    push eax
    push dword CODE_BASE >> 4
    push dword [cs:tab6 + ebx * 4]
    mov ecx, 3
    mov esi, 0x8000
    mov edi, 0x8100
    iretd
.w: push dword 0x23
    push dword 0x36000
    push eax
    push dword 0x33
    push dword [cs:tab6 + ebx * 4]
    mov ds, cx
    mov es, cx
    mov ecx, 3
    mov esi, 0x8000
    mov edi, 0x8100
    iretd
; one test with the page [VR + 8] away: EBX, EDX, EDI as above
one:
    push ebx
    push edx
    push edi
    mov eax, [VR + 4]
    mov dword [eax], 0
    mov ecx, cr3
    mov cr3, ecx
    push edi
    cmp dword [VR + 24], 0                  ; the other page of the task into the TLB, or not
    je .nt
    mov eax, [TS + 0x0FC0]
.nt: pop edi
    call try1
    setc al
    movzx eax, al
    SAYE
    mov eax, ecx
    SAYE
    mov eax, esi
    SAYE
    mov eax, edi
    SAYE
    mov eax, [VR + 20]
    SAYE
    pop edi
    pop edx
    pop ebx
    ret
set:                                        ; EAX = the map's base, EBX = the TSS's place, ECX = its access byte
    mov [ebx + 0x66], ax
    mov dword [ebx + 4], 0x3A000
    mov dword [ebx + 8], 0x10
    cmp cl, 0x81
    jne .s
    mov dword [ebx], 0x9F000000             ; a 286 TSS: SP 9F00h, SS 10h
    mov dword [ebx + 4], 0x10
.s: mov word [GD + 0x28], 0x3FFF
    mov [GD + 0x2A], bx
    mov eax, ebx
    shr eax, 16
    mov ah, cl
    mov [GD + 0x2C], eax
    mov ax, 0x28
    ltr ax
    ret
every:                                      ; every stub in every mode: EDX = the port
    xor edi, edi
.m: xor ebx, ebx
.k: call one
    inc ebx
    cmp ebx, 10
    jb .k
    inc edi
    cmp edi, 3
    jb .m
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
    mov dword [ID + 14 * 8], 0x80000 | (hpf - $$)
    mov dword [ID + 14 * 8 + 4], 0x8E00
    mov dword [ID + 64 * 8], 0x80000 | (hok - $$)
    mov dword [ID + 64 * 8 + 4], 0xEE00
    mov edi, TS
    mov ecx, 0x2000
    rep stosd
    mov dword [VR + 16], 0x3000             ; (virtual-8086 mode: INT needs IOPL 3)
    mov dword [VR + 24], 0
    lgdt [cs:gd2]
    lidt [cs:id2]
    mov dword [VR + 4], PT + 0x41 * 4
    mov dword [VR + 8], 0x41000
%macro EV 6                                 ; base of the map, TSS, access byte, port, the byte of the map (its place, its value)
    BEGIN
    mov byte [%5], %6
    mov eax, %1
    mov ebx, %2
    mov ecx, %3
    call set
    mov edx, %4
    call every
    mov byte [%5], 0
%endmacro
    mov dword [VR + 16], 0x0000             ; 1-6: IOPL 0 (in virtual-8086 mode the INT is refused: its #GP is the answer)
    EV 0x0FFF, TS, 0x89, 0x108, 0x41020, 0      ; 1 the word of the map on the page that is not there
    EV 0x0FFF, TS, 0x89, 0x108, 0x41020, 1      ; 2 the same, refused
    EV 0x0FDE, TS, 0x89, 0x108, 0x41000, 0      ; 3 its second byte on that page
    EV 0x0FDE, TS, 0x89, 0x10F, 0x41000, 1      ; 4 the same, refused by the second byte
    EV 0x0068, TS + 0xFA0, 0x89, 0x108, 0x41020, 0 ; 5 the map's base (and the map) on that page
    EV 0x0068, TS + 0xF99, 0x89, 0x108, 0x41020, 0 ; 6 the map's base across the edge
    mov dword [VR + 24], 1
    EV 0x0FFF, TS, 0x89, 0x108, 0x41020, 0      ; 7 as 1, 3 and 4 with the first page of the task in the TLB
    EV 0x0FDE, TS, 0x89, 0x108, 0x41000, 0      ; 8
    EV 0x0FDE, TS, 0x89, 0x10F, 0x41000, 1      ; 9
    mov dword [VR + 16], 0x3000
    EV 0x0FFF, TS, 0x89, 0x108, 0x41020, 0      ; A IOPL 3: only virtual-8086 mode asks the map
    EV 0x0FFF, TS, 0x89, 0x108, 0x41020, 1      ; B

    mov al, 1
    out STATUS_PORT, al
    hlt
