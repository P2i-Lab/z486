; p2i_iobits2: the I/O permission map: its last byte and the one behind it, ports in the instruction, REP, a 67h prefix, a 286 TSS, IOPL 3 (io4). The
; words demanded are a real Intel processor's (i5, /dev/kvm).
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
; the I/O permission map: its last byte and the one behind it, the forms with the port in the instruction, REP, a 67h prefix, a 286 TSS, IOPL 3
; from 32-bit code, virtual-8086 mode and 16-bit code. Result bits (1: #GP), then a sum of ECX, ESI, EDI and the EIP of the frames
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
TS  equ 0x40000                             ; a TSS of up to 128 KB: 40000h-5FFFFh
VR  equ 0x2F800                             ; 0 ESP, 4 bits, 8 sum, 12 count, 16 IOPL's bits, 20 pushed EIP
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
align 4
stb: dd s0, s1, s2, s3, s4, s5, s6, s7, s8, s9, sa, sb
tab6: dd t0, t1, t2, t3, t4, t5, t6, t7, t8, t9, ta, tb
%macro STUBS 1
%{1}0: out dx, al
    int 0x40
%{1}1: out dx, ax
    int 0x40
%{1}2: out dx, eax
    int 0x40
%{1}3: in eax, 13
    int 0x40
%{1}4: out 13, eax
    int 0x40
%{1}5: in al, 13
    int 0x40
%{1}6: out 13, ax
    int 0x40
%{1}7: rep insd
    int 0x40
%{1}8: rep outsd
    int 0x40
%{1}9: db 0x67
    in eax, dx
    int 0x40
%{1}a: db 0x67
    rep insw
    int 0x40
%{1}b: db 0x67
    outsd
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
    mov ecx, 2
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
    mov ecx, 2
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
    mov ecx, 2
    mov esi, 0x8000
    mov edi, 0x8100
    iretd
; one test: the bit goes into [VR + 4], the registers into the sum; every 32 tests a word
one:
    push ebx
    push edx
    push edi
    call try1
    rcr dword [VR + 4], 1
    rol dword [VR + 8], 5
    lea eax, [esi + esi * 2]
    add eax, ecx
    add eax, [VR + 20]
    lea edi, [edi + edi * 8]
    add eax, edi
    add [VR + 8], eax
    pop edi
    pop edx
    pop ebx
    inc dword [VR + 12]
    test byte [VR + 12], 31
    jnz .n
    OUTR [VR + 4]
.n: ret
fin:                                        ; the bits of an unfinished word, the sum
    test byte [VR + 12], 31
    jz .z
    OUTR [VR + 4]
.z: OUTR [VR + 8]
    ret
set:                                        ; EAX = the map's base, ESI = the TSS's limit, ECX = its access byte
    mov [TS + 0x66], ax
    mov [GD + 0x28], si
    mov word [GD + 0x2A], TS & 0xFFFF
    mov eax, esi
    and eax, 0xF0000
    mov ah, cl
    or eax, TS >> 16
    mov dword [GD + 0x2C], eax
    mov ax, 0x28
    ltr ax
    mov dword [VR + 4], 0
    mov dword [VR + 8], 0
    mov dword [VR + 12], 0
    ret
; ------ the ports FFF4h-FFFFh by the stubs 0, 1, 2, 7, B
edge:                                       ; EDI = the mode
    mov ebp, elist - $$
.k: movzx ebx, byte [cs:ebp]
    mov edx, 0xFFF4
.p: push ebp
    call one
    pop ebp
    inc edx
    cmp edx, 0x10000
    jb .p
    inc ebp
    cmp ebp, eliste - $$
    jb .k
    jmp fin
elist: db 0, 1, 2, 7, 11
eliste:
; ------ the port 13 of the instruction: one 1 in the map at bit 8-23
imm:                                        ; EDI = the mode
    mov ebx, 3
.k: mov ebp, 8
.b: mov eax, 1
    mov ecx, ebp
    shl eax, cl
    mov [TS + 0x68], eax
    push ebp
    mov edx, 0x100
    call one
    pop ebp
    inc ebp
    cmp ebp, 24
    jb .b
    inc ebx
    cmp ebx, 7
    jb .k
    mov dword [TS + 0x68], 0
    jmp fin
; ------ every stub, port 16 + the stub
every:                                      ; EDI = the mode
    xor ebx, ebx
.k: lea edx, [ebx + 16]
    call one
    inc ebx
    cmp ebx, 12
    jb .k
    jmp fin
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
    mov dword [VR + 16], 0x3000             ; (virtual-8086 mode: INT needs IOPL 3)
    lgdt [cs:gd2]
    lidt [cs:id2]
%macro ED 2                                  ; the limit, the byte behind the map
%assign M 0
%rep 3
    BEGIN
    mov byte [TS + 0x2068], %2
    mov byte [TS + 0x2069], 0
    mov eax, 0x68
    mov esi, %1
    mov ecx, 0x89
    call set
    mov dword [VR + 16], (M & 1) * 0x3000
    mov edi, M
    call edge
%assign M M + 1
%endrep
%endmacro
    ED 0x2067, 0x00                         ; 1-3   the map ends with the limit: the ports of its last byte are refused
    ED 0x2068, 0xFF                         ; 4-6   Intel's last byte
    ED 0x2068, 0x00                         ; 7-9
    ED 0x2068, 0x01                         ; A-C   one bit of it
    ED 0x2068, 0x02                         ; D-F
    ED 0x2068, 0x04                         ; 10-12
    ED 0x2068, 0x08                         ; 13-15 (no port looks at it)
%assign M 0
%rep 3
    BEGIN                                   ; 16-18 the port in the instruction
    mov eax, 0x68
    mov esi, 0x70
    mov ecx, 0x89
    call set
    mov dword [VR + 16], (M & 1) * 0x3000
    mov edi, M
    call imm
%assign M M + 1
%endrep
%macro EV 4                                  ; IOPL's bits, the access byte, the map's dword, the mode
    BEGIN
    mov dword [TS + 0x68], %3
    mov eax, 0x68
    mov esi, 0x2068
    mov ecx, %2
    call set
    mov dword [VR + 16], %1
    mov edi, %4
    call every
%endmacro
    EV 0x0000, 0x89, 0x00000000, 0          ; 19-1B an empty map
    EV 0x3000, 0x89, 0x00000000, 1
    EV 0x0000, 0x89, 0x00000000, 2
    EV 0x0000, 0x89, 0xFFFFFFFF, 0          ; 1C-1E ones
    EV 0x3000, 0x89, 0xFFFFFFFF, 1
    EV 0x0000, 0x89, 0xFFFFFFFF, 2
    EV 0x3000, 0x89, 0xFFFFFFFF, 0          ; 1F-20 the map is not looked at with IOPL 3
    EV 0x3000, 0x89, 0xFFFFFFFF, 2
    mov dword [TS], 0x9F000000              ; a 286 TSS: SP 9F00h, SS 10h
    mov dword [TS + 4], 0x10
    EV 0x0000, 0x81, 0x00000000, 0          ; 21-23 a 286 TSS has no map: refused
    EV 0x3000, 0x81, 0x00000000, 1
    EV 0x0000, 0x81, 0x00000000, 2
    EV 0x3000, 0x81, 0x00000000, 0          ; 24-25 with IOPL 3 it is not asked for
    EV 0x3000, 0x81, 0x00000000, 2

    mov al, 1
    out STATUS_PORT, al
    hlt
