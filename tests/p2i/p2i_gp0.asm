; p2i_gp0: level 3: single step and breakpoints around an instruction that is refused by itself (gp0). The words demanded are ours; those of a real
; Intel processor (i5, /dev/kvm) differ in cases 9 f 19 1f 29 2f 39 3f 49 4f 59 5f 69 6f (hexadecimal): bits of DR6 for breakpoints that are not
; enabled.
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
; level 3: single step and breakpoints around an instruction that is refused by itself
    jmp near body
G2  equ 0x24000
TSS equ 0x25000
NID equ 0x27000                             ; an IDT of its own: 40h entries
V86 equ CODE_BASE >> 4
PGA equ 0x20440                             ; the page table entry that a case changed, and its old value
PGV equ 0x20444
align 8
g2:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 18 code, level 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 20 data, level 3
    DESC TSS, 0x67, 0x89, 0x0               ; 28 task
    DESC CODE_BASE, 0xFFFFF, 0x1B, 0xC      ; 30 code, not present
    DESC 0, 0xFFFFF, 0x13, 0xC              ; 38 data, level 0, not present
    DESC CODE_BASE, 0x0FFFF, 0xFB, 0x0      ; 40 16-bit code, level 3
    DESC CODE_BASE, 0xFFFFF, 0x9F, 0xC      ; 48 conforming code, level 0
    DESC 0x30000, 0x0FFFF, 0x93, 0x0        ; 50 a 16-bit stack, level 0
    DESC 0x30000, 0x0FFFF, 0xF3, 0x0        ; 58 a 16-bit stack, level 3
    DESC CODE_BASE, 0x0FFFF, 0x9B, 0x0      ; 60 16-bit code, level 0
    DESC CODE_BASE, 0xFFFFF, 0xBB, 0xC      ; 68 code, level 1
    DESC 0, 0xFFFFF, 0xB3, 0xC              ; 70 data, level 1
    DESC CODE_BASE, 0x0FFFF, 0x9F, 0x0      ; 78 16-bit conforming code, level 0
    DESC 0, 0xFFFFF, 0x92, 0xC              ; 80 data, level 0, not accessed
    DESC CODE_BASE, 0xFFFFF, 0x9A, 0xC      ; 88 code, level 0, not accessed
g2_end:
g2d: dw g2_end - g2 - 1
    dd G2
nid: dw 0x1FF
    dd NID
%macro IDTX 4                               ; vector, selector, offset, access byte
    mov dword [NID + %1 * 8], ((%2) << 16) | (%3 - $$)
    mov dword [NID + %1 * 8 + 4], (%4) << 8
%endmacro
%macro HD 2                                 ; name, vector | 80h when there is an error code
%1:
%if (%2 & 0x80) == 0
    push dword 0
%endif
    push dword %2 & 0x7F
    jmp near show
%endmacro
    HD k00, 0x00
    HD k01, 0x01
    HD k02, 0x02
    HD k03, 0x03
    HD k04, 0x04
    HD k05, 0x05
    HD k06, 0x06
    HD k07, 0x07
    HD k08, 0x88
    HD k0a, 0x8A
    HD k0b, 0x8B
    HD k0c, 0x8C
    HD k0d, 0x8D
    HD k0e, 0x8E
    HD k10, 0x10
    HD k30, 0x30
    HD k31, 0x31
kdb: push eax                               ; a #DB: its frame, DR6, back with RF set
    mov eax, 0xDB000000
    out DATA_PORT, eax
    mov eax, [ss:esp + 4]
    out DATA_PORT, eax
    mov eax, [ss:esp + 8]
    out DATA_PORT, eax
    mov eax, [ss:esp + 12]
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    or dword [ss:esp + 12], 0x10000
    pop eax
    iretd
k20: iretd                                  ; the bench's own interrupts
%macro PK 1                                 ; a dword of the handler's stack, wherever that is
    lea esi, [ebp + %1]
    and esi, ecx
    mov eax, [edx + esi]
    out DATA_PORT, eax
%endmacro
; from ebp: 0 FS:GS, 4 DS:ES, 8 the registers (EDI ESI EBP ESP EBX EDX ECX EAX), 40 vector, 44 error code, 48 EIP, 52 CS, 56 flags, 60 ESP, 64 SS...
show:
    pushfd
    pop dword [ss:0x20460]                  ; the flags that the handler starts with
    pushad
    mov ax, ds
    shl eax, 16
    mov ax, es
    push eax
    mov ax, fs
    shl eax, 16
    mov ax, gs
    push eax
    mov bx, 0x10
    mov ds, bx
    mov es, bx
    mov ebp, esp
    xor edx, edx
    or ecx, -1
    mov ax, ss
    cmp ax, 0x50
    jne short .f
    mov edx, 0x30000
    mov ecx, 0xFFFF
.f: lea esi, [ebp + 40]
    and esi, ecx
    mov ebx, [edx + esi]
    lea eax, [ebx + 0xFB000000]
    out DATA_PORT, eax
    mov eax, [0x20460]
    out DATA_PORT, eax
    PK 36
    PK 32
    PK 12
    PK 8
    PK 44
    PK 48
    PK 52
    PK 56
    lea esi, [ebp + 56]
    and esi, ecx
    test dword [edx + esi], 0x20000
    jnz short .v
    lea esi, [ebp + 52]
    and esi, ecx
    test byte [edx + esi], 3
    jz short .n
    PK 60
    PK 64
    jmp short .n
.v: PK 60
    PK 64
.n: lea eax, [ebp + 48]
    and eax, ecx
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, cs
    out DATA_PORT, eax
    cmp ebx, 0x0E
    je short .c
    cmp ebx, 0x08
    jne short .q
.c: mov eax, cr2
    out DATA_PORT, eax
.q: mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
leave2:
    mov ax, 0x10
    mov ss, ax
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov esp, 0x3A000
    push dword 2
    popfd
    xor eax, eax
    mov dr6, eax
    mov dr7, eax
    mov [0x20448], eax
    mov edi, [PGA]                          ; the page table back
    test edi, edi
    jz short .e
    mov eax, [edi]
    out DATA_PORT, eax                      ; (its accessed and dirty bits)
    mov eax, [PGV]
    mov [edi], eax
    mov dword [PGA], 0
    mov eax, cr3
    mov cr3, eax
.e: mov dword [TSS + 4], 0x37000
    mov dword [TSS + 8], 0x10
    mov byte [G2 + 0x80 + 5], 0x92
    mov byte [G2 + 0x88 + 5], 0x9A
    call near gates
    jmp dword [ss:RESUME]
gates:
    IDTX 0x00, 0x08, k00, 0x8E
    IDTX 0x01, 0x08, kdb, 0x8E
    IDTX 0x02, 0x08, k02, 0x8E
    IDTX 0x03, 0x08, k03, 0xEE
    IDTX 0x04, 0x08, k04, 0xEE
    IDTX 0x05, 0x08, k05, 0x8E
    IDTX 0x06, 0x08, k06, 0x8E
    IDTX 0x07, 0x08, k07, 0x8E
    IDTX 0x08, 0x08, k08, 0x8E
    IDTX 0x0A, 0x08, k0a, 0x8E
    IDTX 0x0B, 0x08, k0b, 0x8E
    IDTX 0x0C, 0x08, k0c, 0x8E
    IDTX 0x0D, 0x08, k0d, 0x8E
    IDTX 0x0E, 0x08, k0e, 0x8E
    IDTX 0x10, 0x08, k10, 0x8E
    IDTX 0x20, 0x08, k20, 0x8E
    IDTX 0x30, 0x08, k30, 0xEE
    IDTX 0x31, 0x08, k31, 0x8E
    ret
; what a case may have written
mems:
    mov eax, [0x22F00]
    out DATA_PORT, eax
    mov eax, [0x21FFC]
    out DATA_PORT, eax
    mov eax, [0x22EFC]
    out DATA_PORT, eax
    ret
; the row behind the call: ESP, target, flags, the page to change (0: none), its bits, the end (dwords), CS, SS, DS, options (words; 1: WBINVD)
lrun:
    pop esi
    cld
    call near marks
    mov eax, [cs:esi + 20]
    mov [ss:RESUME], eax
    mov edi, [cs:esi + 12]
    test edi, edi
    jz short .h
    shr edi, 12
    lea edi, [PTAB + edi * 4]
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, [cs:esi + 16]
    mov [edi], eax
.h: mov eax, cr3
    mov cr3, eax
    movzx eax, word [cs:esi + 26]
    push eax
    push dword [cs:esi]
    push dword [cs:esi + 8]
    movzx eax, word [cs:esi + 24]
    push eax
    push dword [cs:esi + 4]
    test word [cs:esi + 30], 1
    jz short .w
    wbinvd
.w: test dword [esp + 8], 0x20000           ; virtual-8086: its segments
    jz short .p
    pop eax
    pop ebx
    pop ecx
    pop edx
    pop edi
    push dword 0x2600                       ; GS FS DS ES SS
    push dword 0x2500
    push dword 0x2100
    push dword 0x2100
    push edi
    push edx
    push ecx
    push ebx
    push eax
    jmp short .r
.p: mov ax, [cs:esi + 28]
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
.r: mov eax, [ss:0x20448]
    mov dr7, eax
    mov eax, 0x11111111
    mov ebx, 0x22222222
    mov ecx, 0x00000003
    mov edx, 0x44444444
    mov esi, 0x22040
    mov edi, 0x22F00
    mov ebp, 0x66666666
    iretd
marks:
    mov eax, 0x5A5A5A5A                     ; what lies under the stacks: the same every time
    mov edi, 0x36F80
    mov ecx, 0x24
    rep stosd
    mov edi, 0x22E00
    mov ecx, 0x80
    mov eax, 0x01020304
.m: stosd
    add eax, 0x01010101
    dec ecx
    jnz short .m
    mov dword [0x21FF8], 0xA1A1A1F8
    mov dword [0x21FFC], 0xA1A1A1FC
    mov dword [0x22000], 0xA2A2A200
    mov dword [0x22040], 0x80000001
    mov dword [0x22044], 0x7FFFFFFF
    mov dword [0x22060], 0x003F0010
    mov dword [0x22064], 0x00000000
    ret
body:
    mov esp, 0x3A000
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov esi, CODE_BASE + g2
    mov edi, G2
    mov ecx, (g2_end - g2) / 4
    cld
    rep movsd
    lgdt [cs:g2d]
    mov edi, NID
    mov ecx, 0x80
    xor eax, eax
    rep stosd
    mov edi, TSS
    mov ecx, 0x60
    rep stosd
    mov dword [TSS + 4], 0x37000
    mov dword [TSS + 8], 0x10
    mov dword [TSS + 0x64], 0x680000
    call near gates
    lidt [cs:nid]
    mov ax, 0x28
    ltr ax
    xor eax, eax
    lldt ax
    mov [PGA], eax
    mov esi, PTAB                           ; every page and the directory entry: level 3 may write
    mov ecx, 128
.pt: or dword [esi], 6
    add esi, 4
    dec ecx
    jnz .pt
    mov eax, cr3
    or dword [eax], 6
    mov cr3, eax
    xor eax, eax
    mov dr6, eax
    fninit
    xor eax, eax
    mov [0x20448], eax
; 1 (1h): cli: TF
    BEGIN
    call near lrun
    dd 0x36000, c0 - $$, 0xbd7, 0x0, 0x0, n0 - $$
    dw 0x1b, 0x23, 0x23, 0
c0: 
q0: cli
    int 0x30
    hlt
n0:
; 2 (2h): cli: TF, a NOP before
    BEGIN
    call near lrun
    dd 0x36000, c1 - $$, 0xbd7, 0x0, 0x0, n1 - $$
    dw 0x1b, 0x23, 0x23, 0
c1: nop
    
q1: cli
    int 0x30
    hlt
n1:
; 3 (3h): cli: TF, MOV SS before
    BEGIN
    call near lrun
    dd 0x36000, c2 - $$, 0xbd7, 0x0, 0x0, n2 - $$
    dw 0x1b, 0x23, 0x23, 0
c2: mov ax, 0x23
    mov ss, ax
    
q2: cli
    int 0x30
    hlt
n2:
; 4 (4h): cli: TF, a store before
    BEGIN
    call near lrun
    dd 0x36000, c3 - $$, 0xbd7, 0x0, 0x0, n3 - $$
    dw 0x1b, 0x23, 0x23, 0
c3: mov [0x22F00], eax
    
q3: cli
    int 0x30
    hlt
n3:
; 5 (5h): cli: a write breakpoint on the store before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c4 - $$, 0xad7, 0x0, 0x0, n4 - $$
    dw 0x1b, 0x23, 0x23, 0
c4: mov [0x22F00], eax
    
q4: cli
    int 0x30
    hlt
n4:
; 6 (6h): cli: a breakpoint on the load before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c5 - $$, 0xad7, 0x0, 0x0, n5 - $$
    dw 0x1b, 0x23, 0x23, 0
c5: mov eax, [0x22F00]
    
q5: cli
    int 0x30
    hlt
n5:
; 7 (7h): cli: a breakpoint on MOV SS, m before
    BEGIN
    mov eax, 0x22F04
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c6 - $$, 0xad7, 0x0, 0x0, n6 - $$
    dw 0x1b, 0x23, 0x23, 0
c6: mov word [0x22F04], 0x23
    mov ss, [0x22F04]
    
q6: cli
    int 0x30
    hlt
n6:
; 8 (8h): cli: a breakpoint on it
    BEGIN
    mov eax, CODE_BASE + (q7 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c7 - $$, 0xad7, 0x0, 0x0, n7 - $$
    dw 0x1b, 0x23, 0x23, 0
c7: nop
    
q7: cli
    int 0x30
    hlt
n7:
; 9 (9h): cli: a breakpoint on it, TF
    BEGIN
    mov eax, CODE_BASE + (q8 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c8 - $$, 0xbd7, 0x0, 0x0, n8 - $$
    dw 0x1b, 0x23, 0x23, 0
c8: nop
    
q8: cli
    int 0x30
    hlt
n8:
; 10 (Ah): cli: a breakpoint on it, RF set
    BEGIN
    mov eax, CODE_BASE + (q9 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c9 - $$, 0x10ad7, 0x0, 0x0, n9 - $$
    dw 0x1b, 0x23, 0x23, 0
c9: 
q9: cli
    int 0x30
    hlt
n9:
; 11 (Bh): cli: a breakpoint on the frame of its fault
    BEGIN
    mov eax, 0x36FEC
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c10 - $$, 0xad7, 0x0, 0x0, n10 - $$
    dw 0x1b, 0x23, 0x23, 0
c10: 
q10: cli
    int 0x30
    hlt
n10:
; 12 (Ch): cli: a breakpoint on the handler
    BEGIN
    mov eax, CODE_BASE + (k0d - $$)
    mov dr2, eax
    mov dword [0x20448], 0x10
    call near lrun
    dd 0x36000, c11 - $$, 0xad7, 0x0, 0x0, n11 - $$
    dw 0x1b, 0x23, 0x23, 0
c11: 
q11: cli
    int 0x30
    hlt
n11:
; 13 (Dh): cli: a breakpoint on the gate
    BEGIN
    mov eax, NID + 0x68
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c12 - $$, 0xad7, 0x0, 0x0, n12 - $$
    dw 0x1b, 0x23, 0x23, 0
c12: 
q12: cli
    int 0x30
    hlt
n12:
; 14 (Eh): cli: a breakpoint on ESP0
    BEGIN
    mov eax, TSS + 4
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c13 - $$, 0xad7, 0x0, 0x0, n13 - $$
    dw 0x1b, 0x23, 0x23, 0
c13: 
q13: cli
    int 0x30
    hlt
n13:
; 15 (Fh): cli: a breakpoint on the descriptor of the inner stack
    BEGIN
    mov eax, G2 + 0x14
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c14 - $$, 0xad7, 0x0, 0x0, n14 - $$
    dw 0x1b, 0x23, 0x23, 0
c14: 
q14: cli
    int 0x30
    hlt
n14:
; 16 (10h): cli: IF 0, NT, IOPL 0
    BEGIN
    call near lrun
    dd 0x36000, c15 - $$, 0x48d7, 0x0, 0x0, n15 - $$
    dw 0x1b, 0x23, 0x23, 0
c15: 
q15: cli
    int 0x30
    hlt
n15:
; 17 (11h): hlt: TF
    BEGIN
    call near lrun
    dd 0x36000, c16 - $$, 0xbd7, 0x0, 0x0, n16 - $$
    dw 0x1b, 0x23, 0x23, 0
c16: 
q16: hlt
    int 0x30
    hlt
n16:
; 18 (12h): hlt: TF, a NOP before
    BEGIN
    call near lrun
    dd 0x36000, c17 - $$, 0xbd7, 0x0, 0x0, n17 - $$
    dw 0x1b, 0x23, 0x23, 0
c17: nop
    
q17: hlt
    int 0x30
    hlt
n17:
; 19 (13h): hlt: TF, MOV SS before
    BEGIN
    call near lrun
    dd 0x36000, c18 - $$, 0xbd7, 0x0, 0x0, n18 - $$
    dw 0x1b, 0x23, 0x23, 0
c18: mov ax, 0x23
    mov ss, ax
    
q18: hlt
    int 0x30
    hlt
n18:
; 20 (14h): hlt: TF, a store before
    BEGIN
    call near lrun
    dd 0x36000, c19 - $$, 0xbd7, 0x0, 0x0, n19 - $$
    dw 0x1b, 0x23, 0x23, 0
c19: mov [0x22F00], eax
    
q19: hlt
    int 0x30
    hlt
n19:
; 21 (15h): hlt: a write breakpoint on the store before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c20 - $$, 0xad7, 0x0, 0x0, n20 - $$
    dw 0x1b, 0x23, 0x23, 0
c20: mov [0x22F00], eax
    
q20: hlt
    int 0x30
    hlt
n20:
; 22 (16h): hlt: a breakpoint on the load before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c21 - $$, 0xad7, 0x0, 0x0, n21 - $$
    dw 0x1b, 0x23, 0x23, 0
c21: mov eax, [0x22F00]
    
q21: hlt
    int 0x30
    hlt
n21:
; 23 (17h): hlt: a breakpoint on MOV SS, m before
    BEGIN
    mov eax, 0x22F04
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c22 - $$, 0xad7, 0x0, 0x0, n22 - $$
    dw 0x1b, 0x23, 0x23, 0
c22: mov word [0x22F04], 0x23
    mov ss, [0x22F04]
    
q22: hlt
    int 0x30
    hlt
n22:
; 24 (18h): hlt: a breakpoint on it
    BEGIN
    mov eax, CODE_BASE + (q23 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c23 - $$, 0xad7, 0x0, 0x0, n23 - $$
    dw 0x1b, 0x23, 0x23, 0
c23: nop
    
q23: hlt
    int 0x30
    hlt
n23:
; 25 (19h): hlt: a breakpoint on it, TF
    BEGIN
    mov eax, CODE_BASE + (q24 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c24 - $$, 0xbd7, 0x0, 0x0, n24 - $$
    dw 0x1b, 0x23, 0x23, 0
c24: nop
    
q24: hlt
    int 0x30
    hlt
n24:
; 26 (1Ah): hlt: a breakpoint on it, RF set
    BEGIN
    mov eax, CODE_BASE + (q25 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c25 - $$, 0x10ad7, 0x0, 0x0, n25 - $$
    dw 0x1b, 0x23, 0x23, 0
c25: 
q25: hlt
    int 0x30
    hlt
n25:
; 27 (1Bh): hlt: a breakpoint on the frame of its fault
    BEGIN
    mov eax, 0x36FEC
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c26 - $$, 0xad7, 0x0, 0x0, n26 - $$
    dw 0x1b, 0x23, 0x23, 0
c26: 
q26: hlt
    int 0x30
    hlt
n26:
; 28 (1Ch): hlt: a breakpoint on the handler
    BEGIN
    mov eax, CODE_BASE + (k0d - $$)
    mov dr2, eax
    mov dword [0x20448], 0x10
    call near lrun
    dd 0x36000, c27 - $$, 0xad7, 0x0, 0x0, n27 - $$
    dw 0x1b, 0x23, 0x23, 0
c27: 
q27: hlt
    int 0x30
    hlt
n27:
; 29 (1Dh): hlt: a breakpoint on the gate
    BEGIN
    mov eax, NID + 0x68
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c28 - $$, 0xad7, 0x0, 0x0, n28 - $$
    dw 0x1b, 0x23, 0x23, 0
c28: 
q28: hlt
    int 0x30
    hlt
n28:
; 30 (1Eh): hlt: a breakpoint on ESP0
    BEGIN
    mov eax, TSS + 4
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c29 - $$, 0xad7, 0x0, 0x0, n29 - $$
    dw 0x1b, 0x23, 0x23, 0
c29: 
q29: hlt
    int 0x30
    hlt
n29:
; 31 (1Fh): hlt: a breakpoint on the descriptor of the inner stack
    BEGIN
    mov eax, G2 + 0x14
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c30 - $$, 0xad7, 0x0, 0x0, n30 - $$
    dw 0x1b, 0x23, 0x23, 0
c30: 
q30: hlt
    int 0x30
    hlt
n30:
; 32 (20h): hlt: IF 0, NT, IOPL 0
    BEGIN
    call near lrun
    dd 0x36000, c31 - $$, 0x48d7, 0x0, 0x0, n31 - $$
    dw 0x1b, 0x23, 0x23, 0
c31: 
q31: hlt
    int 0x30
    hlt
n31:
; 33 (21h): in al, dx: TF
    BEGIN
    call near lrun
    dd 0x36000, c32 - $$, 0xbd7, 0x0, 0x0, n32 - $$
    dw 0x1b, 0x23, 0x23, 0
c32: 
q32: in al, dx
    int 0x30
    hlt
n32:
; 34 (22h): in al, dx: TF, a NOP before
    BEGIN
    call near lrun
    dd 0x36000, c33 - $$, 0xbd7, 0x0, 0x0, n33 - $$
    dw 0x1b, 0x23, 0x23, 0
c33: nop
    
q33: in al, dx
    int 0x30
    hlt
n33:
; 35 (23h): in al, dx: TF, MOV SS before
    BEGIN
    call near lrun
    dd 0x36000, c34 - $$, 0xbd7, 0x0, 0x0, n34 - $$
    dw 0x1b, 0x23, 0x23, 0
c34: mov ax, 0x23
    mov ss, ax
    
q34: in al, dx
    int 0x30
    hlt
n34:
; 36 (24h): in al, dx: TF, a store before
    BEGIN
    call near lrun
    dd 0x36000, c35 - $$, 0xbd7, 0x0, 0x0, n35 - $$
    dw 0x1b, 0x23, 0x23, 0
c35: mov [0x22F00], eax
    
q35: in al, dx
    int 0x30
    hlt
n35:
; 37 (25h): in al, dx: a write breakpoint on the store before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c36 - $$, 0xad7, 0x0, 0x0, n36 - $$
    dw 0x1b, 0x23, 0x23, 0
c36: mov [0x22F00], eax
    
q36: in al, dx
    int 0x30
    hlt
n36:
; 38 (26h): in al, dx: a breakpoint on the load before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c37 - $$, 0xad7, 0x0, 0x0, n37 - $$
    dw 0x1b, 0x23, 0x23, 0
c37: mov eax, [0x22F00]
    
q37: in al, dx
    int 0x30
    hlt
n37:
; 39 (27h): in al, dx: a breakpoint on MOV SS, m before
    BEGIN
    mov eax, 0x22F04
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c38 - $$, 0xad7, 0x0, 0x0, n38 - $$
    dw 0x1b, 0x23, 0x23, 0
c38: mov word [0x22F04], 0x23
    mov ss, [0x22F04]
    
q38: in al, dx
    int 0x30
    hlt
n38:
; 40 (28h): in al, dx: a breakpoint on it
    BEGIN
    mov eax, CODE_BASE + (q39 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c39 - $$, 0xad7, 0x0, 0x0, n39 - $$
    dw 0x1b, 0x23, 0x23, 0
c39: nop
    
q39: in al, dx
    int 0x30
    hlt
n39:
; 41 (29h): in al, dx: a breakpoint on it, TF
    BEGIN
    mov eax, CODE_BASE + (q40 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c40 - $$, 0xbd7, 0x0, 0x0, n40 - $$
    dw 0x1b, 0x23, 0x23, 0
c40: nop
    
q40: in al, dx
    int 0x30
    hlt
n40:
; 42 (2Ah): in al, dx: a breakpoint on it, RF set
    BEGIN
    mov eax, CODE_BASE + (q41 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c41 - $$, 0x10ad7, 0x0, 0x0, n41 - $$
    dw 0x1b, 0x23, 0x23, 0
c41: 
q41: in al, dx
    int 0x30
    hlt
n41:
; 43 (2Bh): in al, dx: a breakpoint on the frame of its fault
    BEGIN
    mov eax, 0x36FEC
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c42 - $$, 0xad7, 0x0, 0x0, n42 - $$
    dw 0x1b, 0x23, 0x23, 0
c42: 
q42: in al, dx
    int 0x30
    hlt
n42:
; 44 (2Ch): in al, dx: a breakpoint on the handler
    BEGIN
    mov eax, CODE_BASE + (k0d - $$)
    mov dr2, eax
    mov dword [0x20448], 0x10
    call near lrun
    dd 0x36000, c43 - $$, 0xad7, 0x0, 0x0, n43 - $$
    dw 0x1b, 0x23, 0x23, 0
c43: 
q43: in al, dx
    int 0x30
    hlt
n43:
; 45 (2Dh): in al, dx: a breakpoint on the gate
    BEGIN
    mov eax, NID + 0x68
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c44 - $$, 0xad7, 0x0, 0x0, n44 - $$
    dw 0x1b, 0x23, 0x23, 0
c44: 
q44: in al, dx
    int 0x30
    hlt
n44:
; 46 (2Eh): in al, dx: a breakpoint on ESP0
    BEGIN
    mov eax, TSS + 4
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c45 - $$, 0xad7, 0x0, 0x0, n45 - $$
    dw 0x1b, 0x23, 0x23, 0
c45: 
q45: in al, dx
    int 0x30
    hlt
n45:
; 47 (2Fh): in al, dx: a breakpoint on the descriptor of the inner stack
    BEGIN
    mov eax, G2 + 0x14
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c46 - $$, 0xad7, 0x0, 0x0, n46 - $$
    dw 0x1b, 0x23, 0x23, 0
c46: 
q46: in al, dx
    int 0x30
    hlt
n46:
; 48 (30h): in al, dx: IF 0, NT, IOPL 0
    BEGIN
    call near lrun
    dd 0x36000, c47 - $$, 0x48d7, 0x0, 0x0, n47 - $$
    dw 0x1b, 0x23, 0x23, 0
c47: 
q47: in al, dx
    int 0x30
    hlt
n47:
; 49 (31h): int 0x31: TF
    BEGIN
    call near lrun
    dd 0x36000, c48 - $$, 0xbd7, 0x0, 0x0, n48 - $$
    dw 0x1b, 0x23, 0x23, 0
c48: 
q48: int 0x31
    int 0x30
    hlt
n48:
; 50 (32h): int 0x31: TF, a NOP before
    BEGIN
    call near lrun
    dd 0x36000, c49 - $$, 0xbd7, 0x0, 0x0, n49 - $$
    dw 0x1b, 0x23, 0x23, 0
c49: nop
    
q49: int 0x31
    int 0x30
    hlt
n49:
; 51 (33h): int 0x31: TF, MOV SS before
    BEGIN
    call near lrun
    dd 0x36000, c50 - $$, 0xbd7, 0x0, 0x0, n50 - $$
    dw 0x1b, 0x23, 0x23, 0
c50: mov ax, 0x23
    mov ss, ax
    
q50: int 0x31
    int 0x30
    hlt
n50:
; 52 (34h): int 0x31: TF, a store before
    BEGIN
    call near lrun
    dd 0x36000, c51 - $$, 0xbd7, 0x0, 0x0, n51 - $$
    dw 0x1b, 0x23, 0x23, 0
c51: mov [0x22F00], eax
    
q51: int 0x31
    int 0x30
    hlt
n51:
; 53 (35h): int 0x31: a write breakpoint on the store before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c52 - $$, 0xad7, 0x0, 0x0, n52 - $$
    dw 0x1b, 0x23, 0x23, 0
c52: mov [0x22F00], eax
    
q52: int 0x31
    int 0x30
    hlt
n52:
; 54 (36h): int 0x31: a breakpoint on the load before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c53 - $$, 0xad7, 0x0, 0x0, n53 - $$
    dw 0x1b, 0x23, 0x23, 0
c53: mov eax, [0x22F00]
    
q53: int 0x31
    int 0x30
    hlt
n53:
; 55 (37h): int 0x31: a breakpoint on MOV SS, m before
    BEGIN
    mov eax, 0x22F04
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c54 - $$, 0xad7, 0x0, 0x0, n54 - $$
    dw 0x1b, 0x23, 0x23, 0
c54: mov word [0x22F04], 0x23
    mov ss, [0x22F04]
    
q54: int 0x31
    int 0x30
    hlt
n54:
; 56 (38h): int 0x31: a breakpoint on it
    BEGIN
    mov eax, CODE_BASE + (q55 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c55 - $$, 0xad7, 0x0, 0x0, n55 - $$
    dw 0x1b, 0x23, 0x23, 0
c55: nop
    
q55: int 0x31
    int 0x30
    hlt
n55:
; 57 (39h): int 0x31: a breakpoint on it, TF
    BEGIN
    mov eax, CODE_BASE + (q56 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c56 - $$, 0xbd7, 0x0, 0x0, n56 - $$
    dw 0x1b, 0x23, 0x23, 0
c56: nop
    
q56: int 0x31
    int 0x30
    hlt
n56:
; 58 (3Ah): int 0x31: a breakpoint on it, RF set
    BEGIN
    mov eax, CODE_BASE + (q57 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c57 - $$, 0x10ad7, 0x0, 0x0, n57 - $$
    dw 0x1b, 0x23, 0x23, 0
c57: 
q57: int 0x31
    int 0x30
    hlt
n57:
; 59 (3Bh): int 0x31: a breakpoint on the frame of its fault
    BEGIN
    mov eax, 0x36FEC
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c58 - $$, 0xad7, 0x0, 0x0, n58 - $$
    dw 0x1b, 0x23, 0x23, 0
c58: 
q58: int 0x31
    int 0x30
    hlt
n58:
; 60 (3Ch): int 0x31: a breakpoint on the handler
    BEGIN
    mov eax, CODE_BASE + (k0d - $$)
    mov dr2, eax
    mov dword [0x20448], 0x10
    call near lrun
    dd 0x36000, c59 - $$, 0xad7, 0x0, 0x0, n59 - $$
    dw 0x1b, 0x23, 0x23, 0
c59: 
q59: int 0x31
    int 0x30
    hlt
n59:
; 61 (3Dh): int 0x31: a breakpoint on the gate
    BEGIN
    mov eax, NID + 0x68
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c60 - $$, 0xad7, 0x0, 0x0, n60 - $$
    dw 0x1b, 0x23, 0x23, 0
c60: 
q60: int 0x31
    int 0x30
    hlt
n60:
; 62 (3Eh): int 0x31: a breakpoint on ESP0
    BEGIN
    mov eax, TSS + 4
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c61 - $$, 0xad7, 0x0, 0x0, n61 - $$
    dw 0x1b, 0x23, 0x23, 0
c61: 
q61: int 0x31
    int 0x30
    hlt
n61:
; 63 (3Fh): int 0x31: a breakpoint on the descriptor of the inner stack
    BEGIN
    mov eax, G2 + 0x14
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c62 - $$, 0xad7, 0x0, 0x0, n62 - $$
    dw 0x1b, 0x23, 0x23, 0
c62: 
q62: int 0x31
    int 0x30
    hlt
n62:
; 64 (40h): int 0x31: IF 0, NT, IOPL 0
    BEGIN
    call near lrun
    dd 0x36000, c63 - $$, 0x48d7, 0x0, 0x0, n63 - $$
    dw 0x1b, 0x23, 0x23, 0
c63: 
q63: int 0x31
    int 0x30
    hlt
n63:
; 65 (41h): insb: TF
    BEGIN
    call near lrun
    dd 0x36000, c64 - $$, 0xbd7, 0x0, 0x0, n64 - $$
    dw 0x1b, 0x23, 0x23, 0
c64: 
q64: insb
    int 0x30
    hlt
n64:
; 66 (42h): insb: TF, a NOP before
    BEGIN
    call near lrun
    dd 0x36000, c65 - $$, 0xbd7, 0x0, 0x0, n65 - $$
    dw 0x1b, 0x23, 0x23, 0
c65: nop
    
q65: insb
    int 0x30
    hlt
n65:
; 67 (43h): insb: TF, MOV SS before
    BEGIN
    call near lrun
    dd 0x36000, c66 - $$, 0xbd7, 0x0, 0x0, n66 - $$
    dw 0x1b, 0x23, 0x23, 0
c66: mov ax, 0x23
    mov ss, ax
    
q66: insb
    int 0x30
    hlt
n66:
; 68 (44h): insb: TF, a store before
    BEGIN
    call near lrun
    dd 0x36000, c67 - $$, 0xbd7, 0x0, 0x0, n67 - $$
    dw 0x1b, 0x23, 0x23, 0
c67: mov [0x22F00], eax
    
q67: insb
    int 0x30
    hlt
n67:
; 69 (45h): insb: a write breakpoint on the store before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c68 - $$, 0xad7, 0x0, 0x0, n68 - $$
    dw 0x1b, 0x23, 0x23, 0
c68: mov [0x22F00], eax
    
q68: insb
    int 0x30
    hlt
n68:
; 70 (46h): insb: a breakpoint on the load before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c69 - $$, 0xad7, 0x0, 0x0, n69 - $$
    dw 0x1b, 0x23, 0x23, 0
c69: mov eax, [0x22F00]
    
q69: insb
    int 0x30
    hlt
n69:
; 71 (47h): insb: a breakpoint on MOV SS, m before
    BEGIN
    mov eax, 0x22F04
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c70 - $$, 0xad7, 0x0, 0x0, n70 - $$
    dw 0x1b, 0x23, 0x23, 0
c70: mov word [0x22F04], 0x23
    mov ss, [0x22F04]
    
q70: insb
    int 0x30
    hlt
n70:
; 72 (48h): insb: a breakpoint on it
    BEGIN
    mov eax, CODE_BASE + (q71 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c71 - $$, 0xad7, 0x0, 0x0, n71 - $$
    dw 0x1b, 0x23, 0x23, 0
c71: nop
    
q71: insb
    int 0x30
    hlt
n71:
; 73 (49h): insb: a breakpoint on it, TF
    BEGIN
    mov eax, CODE_BASE + (q72 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c72 - $$, 0xbd7, 0x0, 0x0, n72 - $$
    dw 0x1b, 0x23, 0x23, 0
c72: nop
    
q72: insb
    int 0x30
    hlt
n72:
; 74 (4Ah): insb: a breakpoint on it, RF set
    BEGIN
    mov eax, CODE_BASE + (q73 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c73 - $$, 0x10ad7, 0x0, 0x0, n73 - $$
    dw 0x1b, 0x23, 0x23, 0
c73: 
q73: insb
    int 0x30
    hlt
n73:
; 75 (4Bh): insb: a breakpoint on the frame of its fault
    BEGIN
    mov eax, 0x36FEC
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c74 - $$, 0xad7, 0x0, 0x0, n74 - $$
    dw 0x1b, 0x23, 0x23, 0
c74: 
q74: insb
    int 0x30
    hlt
n74:
; 76 (4Ch): insb: a breakpoint on the handler
    BEGIN
    mov eax, CODE_BASE + (k0d - $$)
    mov dr2, eax
    mov dword [0x20448], 0x10
    call near lrun
    dd 0x36000, c75 - $$, 0xad7, 0x0, 0x0, n75 - $$
    dw 0x1b, 0x23, 0x23, 0
c75: 
q75: insb
    int 0x30
    hlt
n75:
; 77 (4Dh): insb: a breakpoint on the gate
    BEGIN
    mov eax, NID + 0x68
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c76 - $$, 0xad7, 0x0, 0x0, n76 - $$
    dw 0x1b, 0x23, 0x23, 0
c76: 
q76: insb
    int 0x30
    hlt
n76:
; 78 (4Eh): insb: a breakpoint on ESP0
    BEGIN
    mov eax, TSS + 4
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c77 - $$, 0xad7, 0x0, 0x0, n77 - $$
    dw 0x1b, 0x23, 0x23, 0
c77: 
q77: insb
    int 0x30
    hlt
n77:
; 79 (4Fh): insb: a breakpoint on the descriptor of the inner stack
    BEGIN
    mov eax, G2 + 0x14
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c78 - $$, 0xad7, 0x0, 0x0, n78 - $$
    dw 0x1b, 0x23, 0x23, 0
c78: 
q78: insb
    int 0x30
    hlt
n78:
; 80 (50h): insb: IF 0, NT, IOPL 0
    BEGIN
    call near lrun
    dd 0x36000, c79 - $$, 0x48d7, 0x0, 0x0, n79 - $$
    dw 0x1b, 0x23, 0x23, 0
c79: 
q79: insb
    int 0x30
    hlt
n79:
; 81 (51h): aam 0: TF
    BEGIN
    call near lrun
    dd 0x36000, c80 - $$, 0xbd7, 0x0, 0x0, n80 - $$
    dw 0x1b, 0x23, 0x23, 0
c80: 
q80: aam 0
    int 0x30
    hlt
n80:
; 82 (52h): aam 0: TF, a NOP before
    BEGIN
    call near lrun
    dd 0x36000, c81 - $$, 0xbd7, 0x0, 0x0, n81 - $$
    dw 0x1b, 0x23, 0x23, 0
c81: nop
    
q81: aam 0
    int 0x30
    hlt
n81:
; 83 (53h): aam 0: TF, MOV SS before
    BEGIN
    call near lrun
    dd 0x36000, c82 - $$, 0xbd7, 0x0, 0x0, n82 - $$
    dw 0x1b, 0x23, 0x23, 0
c82: mov ax, 0x23
    mov ss, ax
    
q82: aam 0
    int 0x30
    hlt
n82:
; 84 (54h): aam 0: TF, a store before
    BEGIN
    call near lrun
    dd 0x36000, c83 - $$, 0xbd7, 0x0, 0x0, n83 - $$
    dw 0x1b, 0x23, 0x23, 0
c83: mov [0x22F00], eax
    
q83: aam 0
    int 0x30
    hlt
n83:
; 85 (55h): aam 0: a write breakpoint on the store before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c84 - $$, 0xad7, 0x0, 0x0, n84 - $$
    dw 0x1b, 0x23, 0x23, 0
c84: mov [0x22F00], eax
    
q84: aam 0
    int 0x30
    hlt
n84:
; 86 (56h): aam 0: a breakpoint on the load before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c85 - $$, 0xad7, 0x0, 0x0, n85 - $$
    dw 0x1b, 0x23, 0x23, 0
c85: mov eax, [0x22F00]
    
q85: aam 0
    int 0x30
    hlt
n85:
; 87 (57h): aam 0: a breakpoint on MOV SS, m before
    BEGIN
    mov eax, 0x22F04
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c86 - $$, 0xad7, 0x0, 0x0, n86 - $$
    dw 0x1b, 0x23, 0x23, 0
c86: mov word [0x22F04], 0x23
    mov ss, [0x22F04]
    
q86: aam 0
    int 0x30
    hlt
n86:
; 88 (58h): aam 0: a breakpoint on it
    BEGIN
    mov eax, CODE_BASE + (q87 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c87 - $$, 0xad7, 0x0, 0x0, n87 - $$
    dw 0x1b, 0x23, 0x23, 0
c87: nop
    
q87: aam 0
    int 0x30
    hlt
n87:
; 89 (59h): aam 0: a breakpoint on it, TF
    BEGIN
    mov eax, CODE_BASE + (q88 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c88 - $$, 0xbd7, 0x0, 0x0, n88 - $$
    dw 0x1b, 0x23, 0x23, 0
c88: nop
    
q88: aam 0
    int 0x30
    hlt
n88:
; 90 (5Ah): aam 0: a breakpoint on it, RF set
    BEGIN
    mov eax, CODE_BASE + (q89 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c89 - $$, 0x10ad7, 0x0, 0x0, n89 - $$
    dw 0x1b, 0x23, 0x23, 0
c89: 
q89: aam 0
    int 0x30
    hlt
n89:
; 91 (5Bh): aam 0: a breakpoint on the frame of its fault
    BEGIN
    mov eax, 0x36FEC
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c90 - $$, 0xad7, 0x0, 0x0, n90 - $$
    dw 0x1b, 0x23, 0x23, 0
c90: 
q90: aam 0
    int 0x30
    hlt
n90:
; 92 (5Ch): aam 0: a breakpoint on the handler
    BEGIN
    mov eax, CODE_BASE + (k0d - $$)
    mov dr2, eax
    mov dword [0x20448], 0x10
    call near lrun
    dd 0x36000, c91 - $$, 0xad7, 0x0, 0x0, n91 - $$
    dw 0x1b, 0x23, 0x23, 0
c91: 
q91: aam 0
    int 0x30
    hlt
n91:
; 93 (5Dh): aam 0: a breakpoint on the gate
    BEGIN
    mov eax, NID + 0x68
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c92 - $$, 0xad7, 0x0, 0x0, n92 - $$
    dw 0x1b, 0x23, 0x23, 0
c92: 
q92: aam 0
    int 0x30
    hlt
n92:
; 94 (5Eh): aam 0: a breakpoint on ESP0
    BEGIN
    mov eax, TSS + 4
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c93 - $$, 0xad7, 0x0, 0x0, n93 - $$
    dw 0x1b, 0x23, 0x23, 0
c93: 
q93: aam 0
    int 0x30
    hlt
n93:
; 95 (5Fh): aam 0: a breakpoint on the descriptor of the inner stack
    BEGIN
    mov eax, G2 + 0x14
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c94 - $$, 0xad7, 0x0, 0x0, n94 - $$
    dw 0x1b, 0x23, 0x23, 0
c94: 
q94: aam 0
    int 0x30
    hlt
n94:
; 96 (60h): aam 0: IF 0, NT, IOPL 0
    BEGIN
    call near lrun
    dd 0x36000, c95 - $$, 0x48d7, 0x0, 0x0, n95 - $$
    dw 0x1b, 0x23, 0x23, 0
c95: 
q95: aam 0
    int 0x30
    hlt
n95:
; 97 (61h): db 0x0F, 0xFF: TF
    BEGIN
    call near lrun
    dd 0x36000, c96 - $$, 0xbd7, 0x0, 0x0, n96 - $$
    dw 0x1b, 0x23, 0x23, 0
c96: 
q96: db 0x0F, 0xFF
    int 0x30
    hlt
n96:
; 98 (62h): db 0x0F, 0xFF: TF, a NOP before
    BEGIN
    call near lrun
    dd 0x36000, c97 - $$, 0xbd7, 0x0, 0x0, n97 - $$
    dw 0x1b, 0x23, 0x23, 0
c97: nop
    
q97: db 0x0F, 0xFF
    int 0x30
    hlt
n97:
; 99 (63h): db 0x0F, 0xFF: TF, MOV SS before
    BEGIN
    call near lrun
    dd 0x36000, c98 - $$, 0xbd7, 0x0, 0x0, n98 - $$
    dw 0x1b, 0x23, 0x23, 0
c98: mov ax, 0x23
    mov ss, ax
    
q98: db 0x0F, 0xFF
    int 0x30
    hlt
n98:
; 100 (64h): db 0x0F, 0xFF: TF, a store before
    BEGIN
    call near lrun
    dd 0x36000, c99 - $$, 0xbd7, 0x0, 0x0, n99 - $$
    dw 0x1b, 0x23, 0x23, 0
c99: mov [0x22F00], eax
    
q99: db 0x0F, 0xFF
    int 0x30
    hlt
n99:
; 101 (65h): db 0x0F, 0xFF: a write breakpoint on the store before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c100 - $$, 0xad7, 0x0, 0x0, n100 - $$
    dw 0x1b, 0x23, 0x23, 0
c100: mov [0x22F00], eax
    
q100: db 0x0F, 0xFF
    int 0x30
    hlt
n100:
; 102 (66h): db 0x0F, 0xFF: a breakpoint on the load before
    BEGIN
    mov eax, 0x22F00
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c101 - $$, 0xad7, 0x0, 0x0, n101 - $$
    dw 0x1b, 0x23, 0x23, 0
c101: mov eax, [0x22F00]
    
q101: db 0x0F, 0xFF
    int 0x30
    hlt
n101:
; 103 (67h): db 0x0F, 0xFF: a breakpoint on MOV SS, m before
    BEGIN
    mov eax, 0x22F04
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c102 - $$, 0xad7, 0x0, 0x0, n102 - $$
    dw 0x1b, 0x23, 0x23, 0
c102: mov word [0x22F04], 0x23
    mov ss, [0x22F04]
    
q102: db 0x0F, 0xFF
    int 0x30
    hlt
n102:
; 104 (68h): db 0x0F, 0xFF: a breakpoint on it
    BEGIN
    mov eax, CODE_BASE + (q103 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c103 - $$, 0xad7, 0x0, 0x0, n103 - $$
    dw 0x1b, 0x23, 0x23, 0
c103: nop
    
q103: db 0x0F, 0xFF
    int 0x30
    hlt
n103:
; 105 (69h): db 0x0F, 0xFF: a breakpoint on it, TF
    BEGIN
    mov eax, CODE_BASE + (q104 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c104 - $$, 0xbd7, 0x0, 0x0, n104 - $$
    dw 0x1b, 0x23, 0x23, 0
c104: nop
    
q104: db 0x0F, 0xFF
    int 0x30
    hlt
n104:
; 106 (6Ah): db 0x0F, 0xFF: a breakpoint on it, RF set
    BEGIN
    mov eax, CODE_BASE + (q105 - $$)
    mov dr0, eax
    mov dword [0x20448], 0x1
    call near lrun
    dd 0x36000, c105 - $$, 0x10ad7, 0x0, 0x0, n105 - $$
    dw 0x1b, 0x23, 0x23, 0
c105: 
q105: db 0x0F, 0xFF
    int 0x30
    hlt
n105:
; 107 (6Bh): db 0x0F, 0xFF: a breakpoint on the frame of its fault
    BEGIN
    mov eax, 0x36FEC
    mov dr1, eax
    mov dword [0x20448], 0xd00004
    call near lrun
    dd 0x36000, c106 - $$, 0xad7, 0x0, 0x0, n106 - $$
    dw 0x1b, 0x23, 0x23, 0
c106: 
q106: db 0x0F, 0xFF
    int 0x30
    hlt
n106:
; 108 (6Ch): db 0x0F, 0xFF: a breakpoint on the handler
    BEGIN
    mov eax, CODE_BASE + (k0d - $$)
    mov dr2, eax
    mov dword [0x20448], 0x10
    call near lrun
    dd 0x36000, c107 - $$, 0xad7, 0x0, 0x0, n107 - $$
    dw 0x1b, 0x23, 0x23, 0
c107: 
q107: db 0x0F, 0xFF
    int 0x30
    hlt
n107:
; 109 (6Dh): db 0x0F, 0xFF: a breakpoint on the gate
    BEGIN
    mov eax, NID + 0x68
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c108 - $$, 0xad7, 0x0, 0x0, n108 - $$
    dw 0x1b, 0x23, 0x23, 0
c108: 
q108: db 0x0F, 0xFF
    int 0x30
    hlt
n108:
; 110 (6Eh): db 0x0F, 0xFF: a breakpoint on ESP0
    BEGIN
    mov eax, TSS + 4
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c109 - $$, 0xad7, 0x0, 0x0, n109 - $$
    dw 0x1b, 0x23, 0x23, 0
c109: 
q109: db 0x0F, 0xFF
    int 0x30
    hlt
n109:
; 111 (6Fh): db 0x0F, 0xFF: a breakpoint on the descriptor of the inner stack
    BEGIN
    mov eax, G2 + 0x14
    mov dr1, eax
    mov dword [0x20448], 0xf00004
    call near lrun
    dd 0x36000, c110 - $$, 0xad7, 0x0, 0x0, n110 - $$
    dw 0x1b, 0x23, 0x23, 0
c110: 
q110: db 0x0F, 0xFF
    int 0x30
    hlt
n110:
; 112 (70h): db 0x0F, 0xFF: IF 0, NT, IOPL 0
    BEGIN
    call near lrun
    dd 0x36000, c111 - $$, 0x48d7, 0x0, 0x0, n111 - $$
    dw 0x1b, 0x23, 0x23, 0
c111: 
q111: db 0x0F, 0xFF
    int 0x30
    hlt
n111:

    mov al, 1
    out STATUS_PORT, al
    hlt
