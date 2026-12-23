; p2i_v86out: out of virtual-8086 mode by every way, gates and inner stacks of every kind: which fault comes, what its frame holds (privdf, vmcs,
; vmds). The words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases b cf (hexadecimal): POPFD sets the ID flag on the
; i5, which has CPUID; and the 80386's microcode (893) leaves RF clear in the frame of a #TS that it finds while it reads the TSS.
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
; out of virtual-8086 mode by faults, INT n and traps: every kind of gate, inner stacks
    jmp near body
G2  equ 0x24000
TSS equ 0x25000
TS2 equ 0x25100
NID equ 0x27000                             ; an IDT of its own: 40h entries
V86 equ CODE_BASE >> 4
PGA equ 0x26060                             ; the page table entry that a case changed, and its old value
PGV equ 0x26064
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
    DESC CODE_BASE, 0x000FF, 0x9B, 0x4      ; 40 code, level 0, limit FFh
    DESC CODE_BASE, 0xFFFFF, 0x9F, 0xC      ; 48 conforming code, level 0
    DESC 0x30000, 0x0FFFF, 0x93, 0x0        ; 50 a 16-bit stack, level 0
    DESC 0, 0x36017, 0x93, 0x4              ; 58 a 32-bit stack that ends at 36017h
    DESC 0, 0x36023, 0x93, 0x4              ; 60 a 32-bit stack that ends at 36023h (one whole frame)
    DESC CODE_BASE, 0xFFFFF, 0xBB, 0xC      ; 68 code, level 1
    DESC 0, 0xFFFFF, 0xB3, 0xC              ; 70 data, level 1
    DESC CODE_BASE, 0x0FFFF, 0x9B, 0x0      ; 78 16-bit code, level 0
    DESC 0, 0xFFFFF, 0x92, 0xC              ; 80 data, level 0, not accessed
    DESC CODE_BASE, 0xFFFFF, 0x9A, 0xC      ; 88 code, level 0, not accessed
    DESC 0, 0x35FE0, 0x97, 0x4              ; 90 a stack that expands down to 35FE1h
    DESC TS2, 0x67, 0x89, 0x0               ; 98 the task of the faults on the inner stack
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
%macro PK 1                                 ; a dword of the handler's stack, wherever that is
    lea esi, [ebp + %1]
    and esi, ecx
    mov eax, [edx + esi]
    out DATA_PORT, eax
%endmacro
; from ebp: 0 FS:GS, 4 DS:ES, 8 the registers (EDI ESI EBP ESP EBX EDX ECX EAX), 40 vector, 44 error code, 48 EIP, 52 CS, 56 flags, 60 ESP, 64 SS...
show:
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
    PK 36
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
    PK 68
    PK 72
    PK 76
    PK 80
.n: PK 4
    PK 0
    lea eax, [ebp + 48]
    and eax, ecx
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, cs
    out DATA_PORT, eax
    cmp ebx, 0x0E
    jne short .q
    mov eax, cr2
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
    mov edi, [PGA]                          ; the page table back
    test edi, edi
    jz short .e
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
    IDTX 0x01, 0x08, k01, 0x8E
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
    IDTX 0x30, 0x08, k30, 0xEE
    IDTX 0x31, 0x08, k31, 0x8E
    ret
; the row behind the call: stack selector (word), ESP of the frame, target, flags (dwords), the page to change (dword; 0 none), its bits (dword), end (dword)
vrun:
    pop esi
    cld
    mov eax, 0x5A5A5A5A                     ; what lies under the stacks: the same every time
    mov edi, 0x34F80
    mov ecx, 0x24
    rep stosd
    mov edi, 0x35F80
    mov ecx, 0x24
    rep stosd
    mov edi, 0x36F80
    mov ecx, 0x24
    rep stosd
    mov dword [0x22040], 0xA2A2A2A2         ; a mark in each segment
    mov dword [0x23040], 0xA3A3A3A3
    mov dword [0x24F40], 0xA4A4A4A4
    mov dword [0x25F40], 0xA5A5A5A5
    mov dword [0x26F40], 0xA6A6A6A6
    mov dword [0x23050], 0xB3B3B3B3
    mov dword [0x22060], 0xB2B2B2B2
    mov dword [0x31F80], 0xB5B5B5B5
    movzx ebx, word [cs:esi]
    mov edi, [cs:esi + 2]
    mov ebp, edi
    cmp ebx, 0x50
    jne short .f
    add edi, 0x30000
.f: mov eax, [cs:esi + 6]
    mov [edi], eax
    mov dword [edi + 4], 0xABCD0000 | V86
    cmp eax, 0xF0000                        ; (a target on a page of its own: F0000h + IP, in 1F00h)
    jb short .g
    cmp eax, 0xFFFFF
    ja short .g
    sub eax, 0xF0000
    mov [edi], eax
    mov dword [edi + 4], 0xABCD1F00
.g: mov eax, [cs:esi + 10]
    mov [edi + 8], eax
    mov dword [edi + 12], 0x1234FF80
    mov dword [edi + 16], 0x55552200
    mov dword [edi + 20], 0x66662300
    mov dword [edi + 24], 0x77772400
    mov dword [edi + 28], 0x88882500
    mov dword [edi + 32], 0x99992600
    mov eax, [cs:esi + 22]
    mov [ss:RESUME], eax
    mov edi, [cs:esi + 14]
    test edi, edi
    jz short .h
    shr edi, 12
    lea edi, [PTAB + edi * 4]
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, [cs:esi + 18]
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
.h: mov ss, bx
    mov esp, ebp
    mov eax, 0x11111111
    mov ebx, 0x22222222
    mov ecx, 0x33333333
    mov edx, 0x44444444
    mov esi, 0x40
    mov edi, 0x50
    mov ebp, 0x60
    iretd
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
    mov dword [0x1F000], 0x30CD9090         ; nop, nop, int 30h
    mov dword [0x1FFFC], 0x90909090
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv0 - $$ + 0x0, 0x23202, 0x0, 0, vn0 - $$
BITS 16
vv0: hlt
    int 0x30
    hlt
BITS 32
vn0:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv1 - $$ + 0x0, 0x23202, 0x0, 0, vn1 - $$
BITS 16
vv1: cli
    int 0x30
    hlt
BITS 32
vn1:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv2 - $$ + 0x0, 0x23202, 0x0, 0, vn2 - $$
BITS 16
vv2: sti
    int 0x30
    hlt
BITS 32
vn2:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv3 - $$ + 0x0, 0x23202, 0x0, 0, vn3 - $$
BITS 16
vv3: pushf
    int 0x30
    hlt
BITS 32
vn3:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv4 - $$ + 0x0, 0x23202, 0x0, 0, vn4 - $$
BITS 16
vv4: popf
    int 0x30
    hlt
BITS 32
vn4:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv5 - $$ + 0x0, 0x23202, 0x0, 0, vn5 - $$
BITS 16
vv5: int 0x30
    int 0x30
    hlt
BITS 32
vn5:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv6 - $$ + 0x0, 0x23202, 0x0, 0, vn6 - $$
BITS 16
vv6: int 0x31
    int 0x30
    hlt
BITS 32
vn6:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv7 - $$ + 0x0, 0x23202, 0x0, 0, vn7 - $$
BITS 16
vv7: int3
    int 0x30
    hlt
BITS 32
vn7:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv8 - $$ + 0x0, 0x23202, 0x0, 0, vn8 - $$
BITS 16
vv8: into
    int 0x30
    hlt
BITS 32
vn8:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv9 - $$ + 0x0, 0x23202, 0x0, 0, vn9 - $$
BITS 16
vv9: pushfd
    int 0x30
    hlt
BITS 32
vn9:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv10 - $$ + 0x0, 0x23202, 0x0, 0, vn10 - $$
BITS 16
vv10: popfd
    int 0x30
    hlt
BITS 32
vn10:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv11 - $$ + 0x0, 0x23202, 0x0, 0, vn11 - $$
BITS 16
vv11: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn11:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv12 - $$ + 0x0, 0x23202, 0x0, 0, vn12 - $$
BITS 16
vv12: db 0x0F, 0xFF
    int 0x30
    hlt
BITS 32
vn12:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv13 - $$ + 0x0, 0x23202, 0x0, 0, vn13 - $$
BITS 16
vv13: mov eax, cr0
    int 0x30
    hlt
BITS 32
vn13:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv14 - $$ + 0x0, 0x23202, 0x0, 0, vn14 - $$
BITS 16
vv14: lgdt [es:0]
    int 0x30
    hlt
BITS 32
vn14:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv15 - $$ + 0x0, 0x23202, 0x0, 0, vn15 - $$
BITS 16
vv15: clts
    int 0x30
    hlt
BITS 32
vn15:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv16 - $$ + 0x0, 0x23202, 0x0, 0, vn16 - $$
BITS 16
vv16: lldt ax
    int 0x30
    hlt
BITS 32
vn16:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv17 - $$ + 0x0, 0x23202, 0x0, 0, vn17 - $$
BITS 16
vv17: ltr ax
    int 0x30
    hlt
BITS 32
vn17:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv18 - $$ + 0x0, 0x23202, 0x0, 0, vn18 - $$
BITS 16
vv18: sldt ax
    int 0x30
    hlt
BITS 32
vn18:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv19 - $$ + 0x0, 0x23202, 0x0, 0, vn19 - $$
BITS 16
vv19: str ax
    int 0x30
    hlt
BITS 32
vn19:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv20 - $$ + 0x0, 0x23202, 0x0, 0, vn20 - $$
BITS 16
vv20: lar ax, ax
    int 0x30
    hlt
BITS 32
vn20:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv21 - $$ + 0x0, 0x23202, 0x0, 0, vn21 - $$
BITS 16
vv21: verr ax
    int 0x30
    hlt
BITS 32
vn21:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv22 - $$ + 0x0, 0x23202, 0x0, 0, vn22 - $$
BITS 16
vv22: arpl [es:di], ax
    int 0x30
    hlt
BITS 32
vn22:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv23 - $$ + 0x0, 0x23202, 0x0, 0, vn23 - $$
BITS 16
vv23: in al, 0x21
    int 0x30
    hlt
BITS 32
vn23:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv24 - $$ + 0x0, 0x23202, 0x0, 0, vn24 - $$
BITS 16
vv24: out 0x21, al
    int 0x30
    hlt
BITS 32
vn24:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv25 - $$ + 0x0, 0x23202, 0x0, 0, vn25 - $$
BITS 16
vv25: in ax, dx
    int 0x30
    hlt
BITS 32
vn25:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv26 - $$ + 0x0, 0x23202, 0x0, 0, vn26 - $$
BITS 16
vv26: insb
    int 0x30
    hlt
BITS 32
vn26:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv27 - $$ + 0x0, 0x23202, 0x0, 0, vn27 - $$
BITS 16
vv27: outsb
    int 0x30
    hlt
BITS 32
vn27:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv28 - $$ + 0x0, 0x23202, 0x0, 0, vn28 - $$
BITS 16
vv28: mov ax, [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn28:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv29 - $$ + 0x0, 0x23202, 0x0, 0, vn29 - $$
BITS 16
vv29: mov ax, [ss:0xFFFF]
    int 0x30
    hlt
BITS 32
vn29:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv30 - $$ + 0x0, 0x23202, 0x0, 0, vn30 - $$
BITS 16
vv30: push word [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn30:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv31 - $$ + 0x0, 0x23202, 0x0, 0, vn31 - $$
BITS 16
vv31: db 0xF0
    nop
    int 0x30
    hlt
BITS 32
vn31:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv32 - $$ + 0x0, 0x23202, 0x0, 0, vn32 - $$
BITS 16
vv32: xor dx, dx
    xor cx, cx
    xor ax, ax
    div cx
    int 0x30
    hlt
BITS 32
vn32:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv33 - $$ + 0x0, 0x23202, 0x0, 0, vn33 - $$
BITS 16
vv33: bound ax, [es:di]
    int 0x30
    hlt
BITS 32
vn33:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv34 - $$ + 0x0, 0x23202, 0x0, 0, vn34 - $$
BITS 16
vv34: lmsw ax
    int 0x30
    hlt
BITS 32
vn34:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv35 - $$ + 0x0, 0x23202, 0x0, 0, vn35 - $$
BITS 16
vv35: mov dr7, eax
    int 0x30
    hlt
BITS 32
vn35:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv36 - $$ + 0x0, 0x23202, 0x0, 0, vn36 - $$
BITS 16
vv36: mov eax, dr6
    int 0x30
    hlt
BITS 32
vn36:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv37 - $$ + 0x0, 0x23202, 0x0, 0, vn37 - $$
BITS 16
vv37: wbinvd
    int 0x30
    hlt
BITS 32
vn37:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv38 - $$ + 0x0, 0x23202, 0x0, 0, vn38 - $$
BITS 16
vv38: invlpg [es:0]
    int 0x30
    hlt
BITS 32
vn38:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv39 - $$ + 0x0, 0x23202, 0x0, 0, vn39 - $$
BITS 16
vv39: db 0xCD, 0x3F
    int 0x30
    hlt
BITS 32
vn39:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv40 - $$ + 0x0, 0x23202, 0x0, 0, vn40 - $$
BITS 16
vv40: db 0xCD, 0x40
    int 0x30
    hlt
BITS 32
vn40:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv41 - $$ + 0x0, 0x23202, 0x0, 0, vn41 - $$
BITS 16
vv41: db 0xCD, 0xFF
    int 0x30
    hlt
BITS 32
vn41:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv42 - $$ + 0x0, 0x23202, 0x0, 0, vn42 - $$
BITS 16
vv42: mov ax, 0x7FFF
    inc ax
    into
    int 0x30
    hlt
BITS 32
vn42:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv43 - $$ + 0x0, 0x20202, 0x0, 0, vn43 - $$
BITS 16
vv43: hlt
    int 0x30
    hlt
BITS 32
vn43:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv44 - $$ + 0x0, 0x20202, 0x0, 0, vn44 - $$
BITS 16
vv44: cli
    int 0x30
    hlt
BITS 32
vn44:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv45 - $$ + 0x0, 0x20202, 0x0, 0, vn45 - $$
BITS 16
vv45: sti
    int 0x30
    hlt
BITS 32
vn45:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv46 - $$ + 0x0, 0x20202, 0x0, 0, vn46 - $$
BITS 16
vv46: pushf
    int 0x30
    hlt
BITS 32
vn46:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv47 - $$ + 0x0, 0x20202, 0x0, 0, vn47 - $$
BITS 16
vv47: popf
    int 0x30
    hlt
BITS 32
vn47:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv48 - $$ + 0x0, 0x20202, 0x0, 0, vn48 - $$
BITS 16
vv48: int 0x30
    int 0x30
    hlt
BITS 32
vn48:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv49 - $$ + 0x0, 0x20202, 0x0, 0, vn49 - $$
BITS 16
vv49: int 0x31
    int 0x30
    hlt
BITS 32
vn49:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv50 - $$ + 0x0, 0x20202, 0x0, 0, vn50 - $$
BITS 16
vv50: int3
    int 0x30
    hlt
BITS 32
vn50:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv51 - $$ + 0x0, 0x20202, 0x0, 0, vn51 - $$
BITS 16
vv51: into
    int 0x30
    hlt
BITS 32
vn51:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv52 - $$ + 0x0, 0x20202, 0x0, 0, vn52 - $$
BITS 16
vv52: iret
    int 0x30
    hlt
BITS 32
vn52:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv53 - $$ + 0x0, 0x20202, 0x0, 0, vn53 - $$
BITS 16
vv53: pushfd
    int 0x30
    hlt
BITS 32
vn53:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv54 - $$ + 0x0, 0x20202, 0x0, 0, vn54 - $$
BITS 16
vv54: popfd
    int 0x30
    hlt
BITS 32
vn54:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv55 - $$ + 0x0, 0x20202, 0x0, 0, vn55 - $$
BITS 16
vv55: iretd
    int 0x30
    hlt
BITS 32
vn55:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv56 - $$ + 0x0, 0x20202, 0x0, 0, vn56 - $$
BITS 16
vv56: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn56:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv57 - $$ + 0x0, 0x20202, 0x0, 0, vn57 - $$
BITS 16
vv57: db 0x0F, 0xFF
    int 0x30
    hlt
BITS 32
vn57:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv58 - $$ + 0x0, 0x20202, 0x0, 0, vn58 - $$
BITS 16
vv58: mov eax, cr0
    int 0x30
    hlt
BITS 32
vn58:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv59 - $$ + 0x0, 0x20202, 0x0, 0, vn59 - $$
BITS 16
vv59: lgdt [es:0]
    int 0x30
    hlt
BITS 32
vn59:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv60 - $$ + 0x0, 0x20202, 0x0, 0, vn60 - $$
BITS 16
vv60: clts
    int 0x30
    hlt
BITS 32
vn60:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv61 - $$ + 0x0, 0x20202, 0x0, 0, vn61 - $$
BITS 16
vv61: lldt ax
    int 0x30
    hlt
BITS 32
vn61:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv62 - $$ + 0x0, 0x20202, 0x0, 0, vn62 - $$
BITS 16
vv62: ltr ax
    int 0x30
    hlt
BITS 32
vn62:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv63 - $$ + 0x0, 0x20202, 0x0, 0, vn63 - $$
BITS 16
vv63: sldt ax
    int 0x30
    hlt
BITS 32
vn63:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv64 - $$ + 0x0, 0x20202, 0x0, 0, vn64 - $$
BITS 16
vv64: str ax
    int 0x30
    hlt
BITS 32
vn64:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv65 - $$ + 0x0, 0x20202, 0x0, 0, vn65 - $$
BITS 16
vv65: lar ax, ax
    int 0x30
    hlt
BITS 32
vn65:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv66 - $$ + 0x0, 0x20202, 0x0, 0, vn66 - $$
BITS 16
vv66: verr ax
    int 0x30
    hlt
BITS 32
vn66:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv67 - $$ + 0x0, 0x20202, 0x0, 0, vn67 - $$
BITS 16
vv67: arpl [es:di], ax
    int 0x30
    hlt
BITS 32
vn67:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv68 - $$ + 0x0, 0x20202, 0x0, 0, vn68 - $$
BITS 16
vv68: in al, 0x21
    int 0x30
    hlt
BITS 32
vn68:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv69 - $$ + 0x0, 0x20202, 0x0, 0, vn69 - $$
BITS 16
vv69: out 0x21, al
    int 0x30
    hlt
BITS 32
vn69:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv70 - $$ + 0x0, 0x20202, 0x0, 0, vn70 - $$
BITS 16
vv70: in ax, dx
    int 0x30
    hlt
BITS 32
vn70:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv71 - $$ + 0x0, 0x20202, 0x0, 0, vn71 - $$
BITS 16
vv71: insb
    int 0x30
    hlt
BITS 32
vn71:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv72 - $$ + 0x0, 0x20202, 0x0, 0, vn72 - $$
BITS 16
vv72: outsb
    int 0x30
    hlt
BITS 32
vn72:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv73 - $$ + 0x0, 0x20202, 0x0, 0, vn73 - $$
BITS 16
vv73: mov ax, [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn73:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv74 - $$ + 0x0, 0x20202, 0x0, 0, vn74 - $$
BITS 16
vv74: mov ax, [ss:0xFFFF]
    int 0x30
    hlt
BITS 32
vn74:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv75 - $$ + 0x0, 0x20202, 0x0, 0, vn75 - $$
BITS 16
vv75: push word [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn75:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv76 - $$ + 0x0, 0x20202, 0x0, 0, vn76 - $$
BITS 16
vv76: db 0xF0
    nop
    int 0x30
    hlt
BITS 32
vn76:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv77 - $$ + 0x0, 0x20202, 0x0, 0, vn77 - $$
BITS 16
vv77: xor dx, dx
    xor cx, cx
    xor ax, ax
    div cx
    int 0x30
    hlt
BITS 32
vn77:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv78 - $$ + 0x0, 0x20202, 0x0, 0, vn78 - $$
BITS 16
vv78: bound ax, [es:di]
    int 0x30
    hlt
BITS 32
vn78:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv79 - $$ + 0x0, 0x20202, 0x0, 0, vn79 - $$
BITS 16
vv79: lmsw ax
    int 0x30
    hlt
BITS 32
vn79:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv80 - $$ + 0x0, 0x20202, 0x0, 0, vn80 - $$
BITS 16
vv80: mov dr7, eax
    int 0x30
    hlt
BITS 32
vn80:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv81 - $$ + 0x0, 0x20202, 0x0, 0, vn81 - $$
BITS 16
vv81: mov eax, dr6
    int 0x30
    hlt
BITS 32
vn81:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv82 - $$ + 0x0, 0x20202, 0x0, 0, vn82 - $$
BITS 16
vv82: wbinvd
    int 0x30
    hlt
BITS 32
vn82:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv83 - $$ + 0x0, 0x20202, 0x0, 0, vn83 - $$
BITS 16
vv83: invlpg [es:0]
    int 0x30
    hlt
BITS 32
vn83:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv84 - $$ + 0x0, 0x20202, 0x0, 0, vn84 - $$
BITS 16
vv84: db 0xCD, 0x3F
    int 0x30
    hlt
BITS 32
vn84:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv85 - $$ + 0x0, 0x20202, 0x0, 0, vn85 - $$
BITS 16
vv85: db 0xCD, 0x40
    int 0x30
    hlt
BITS 32
vn85:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv86 - $$ + 0x0, 0x20202, 0x0, 0, vn86 - $$
BITS 16
vv86: db 0xCD, 0xFF
    int 0x30
    hlt
BITS 32
vn86:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv87 - $$ + 0x0, 0x20202, 0x0, 0, vn87 - $$
BITS 16
vv87: mov ax, 0x7FFF
    inc ax
    into
    int 0x30
    hlt
BITS 32
vn87:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv88 - $$ + 0x0, 0x20002, 0x0, 0, vn88 - $$
BITS 16
vv88: hlt
    int 0x30
    hlt
BITS 32
vn88:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv89 - $$ + 0x0, 0x20002, 0x0, 0, vn89 - $$
BITS 16
vv89: cli
    int 0x30
    hlt
BITS 32
vn89:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv90 - $$ + 0x0, 0x20002, 0x0, 0, vn90 - $$
BITS 16
vv90: sti
    int 0x30
    hlt
BITS 32
vn90:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv91 - $$ + 0x0, 0x20002, 0x0, 0, vn91 - $$
BITS 16
vv91: pushf
    int 0x30
    hlt
BITS 32
vn91:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv92 - $$ + 0x0, 0x20002, 0x0, 0, vn92 - $$
BITS 16
vv92: popf
    int 0x30
    hlt
BITS 32
vn92:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv93 - $$ + 0x0, 0x20002, 0x0, 0, vn93 - $$
BITS 16
vv93: int 0x30
    int 0x30
    hlt
BITS 32
vn93:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv94 - $$ + 0x0, 0x20002, 0x0, 0, vn94 - $$
BITS 16
vv94: int 0x31
    int 0x30
    hlt
BITS 32
vn94:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv95 - $$ + 0x0, 0x20002, 0x0, 0, vn95 - $$
BITS 16
vv95: int3
    int 0x30
    hlt
BITS 32
vn95:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv96 - $$ + 0x0, 0x20002, 0x0, 0, vn96 - $$
BITS 16
vv96: into
    int 0x30
    hlt
BITS 32
vn96:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv97 - $$ + 0x0, 0x20002, 0x0, 0, vn97 - $$
BITS 16
vv97: iret
    int 0x30
    hlt
BITS 32
vn97:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv98 - $$ + 0x0, 0x20002, 0x0, 0, vn98 - $$
BITS 16
vv98: pushfd
    int 0x30
    hlt
BITS 32
vn98:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv99 - $$ + 0x0, 0x20002, 0x0, 0, vn99 - $$
BITS 16
vv99: popfd
    int 0x30
    hlt
BITS 32
vn99:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv100 - $$ + 0x0, 0x20002, 0x0, 0, vn100 - $$
BITS 16
vv100: iretd
    int 0x30
    hlt
BITS 32
vn100:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv101 - $$ + 0x0, 0x20002, 0x0, 0, vn101 - $$
BITS 16
vv101: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn101:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv102 - $$ + 0x0, 0x20002, 0x0, 0, vn102 - $$
BITS 16
vv102: db 0x0F, 0xFF
    int 0x30
    hlt
BITS 32
vn102:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv103 - $$ + 0x0, 0x20002, 0x0, 0, vn103 - $$
BITS 16
vv103: mov eax, cr0
    int 0x30
    hlt
BITS 32
vn103:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv104 - $$ + 0x0, 0x20002, 0x0, 0, vn104 - $$
BITS 16
vv104: lgdt [es:0]
    int 0x30
    hlt
BITS 32
vn104:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv105 - $$ + 0x0, 0x20002, 0x0, 0, vn105 - $$
BITS 16
vv105: clts
    int 0x30
    hlt
BITS 32
vn105:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv106 - $$ + 0x0, 0x20002, 0x0, 0, vn106 - $$
BITS 16
vv106: lldt ax
    int 0x30
    hlt
BITS 32
vn106:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv107 - $$ + 0x0, 0x20002, 0x0, 0, vn107 - $$
BITS 16
vv107: ltr ax
    int 0x30
    hlt
BITS 32
vn107:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv108 - $$ + 0x0, 0x20002, 0x0, 0, vn108 - $$
BITS 16
vv108: sldt ax
    int 0x30
    hlt
BITS 32
vn108:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv109 - $$ + 0x0, 0x20002, 0x0, 0, vn109 - $$
BITS 16
vv109: str ax
    int 0x30
    hlt
BITS 32
vn109:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv110 - $$ + 0x0, 0x20002, 0x0, 0, vn110 - $$
BITS 16
vv110: lar ax, ax
    int 0x30
    hlt
BITS 32
vn110:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv111 - $$ + 0x0, 0x20002, 0x0, 0, vn111 - $$
BITS 16
vv111: verr ax
    int 0x30
    hlt
BITS 32
vn111:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv112 - $$ + 0x0, 0x20002, 0x0, 0, vn112 - $$
BITS 16
vv112: arpl [es:di], ax
    int 0x30
    hlt
BITS 32
vn112:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv113 - $$ + 0x0, 0x20002, 0x0, 0, vn113 - $$
BITS 16
vv113: in al, 0x21
    int 0x30
    hlt
BITS 32
vn113:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv114 - $$ + 0x0, 0x20002, 0x0, 0, vn114 - $$
BITS 16
vv114: out 0x21, al
    int 0x30
    hlt
BITS 32
vn114:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv115 - $$ + 0x0, 0x20002, 0x0, 0, vn115 - $$
BITS 16
vv115: in ax, dx
    int 0x30
    hlt
BITS 32
vn115:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv116 - $$ + 0x0, 0x20002, 0x0, 0, vn116 - $$
BITS 16
vv116: insb
    int 0x30
    hlt
BITS 32
vn116:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv117 - $$ + 0x0, 0x20002, 0x0, 0, vn117 - $$
BITS 16
vv117: outsb
    int 0x30
    hlt
BITS 32
vn117:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv118 - $$ + 0x0, 0x20002, 0x0, 0, vn118 - $$
BITS 16
vv118: mov ax, [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn118:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv119 - $$ + 0x0, 0x20002, 0x0, 0, vn119 - $$
BITS 16
vv119: mov ax, [ss:0xFFFF]
    int 0x30
    hlt
BITS 32
vn119:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv120 - $$ + 0x0, 0x20002, 0x0, 0, vn120 - $$
BITS 16
vv120: push word [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn120:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv121 - $$ + 0x0, 0x20002, 0x0, 0, vn121 - $$
BITS 16
vv121: db 0xF0
    nop
    int 0x30
    hlt
BITS 32
vn121:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv122 - $$ + 0x0, 0x20002, 0x0, 0, vn122 - $$
BITS 16
vv122: xor dx, dx
    xor cx, cx
    xor ax, ax
    div cx
    int 0x30
    hlt
BITS 32
vn122:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv123 - $$ + 0x0, 0x20002, 0x0, 0, vn123 - $$
BITS 16
vv123: bound ax, [es:di]
    int 0x30
    hlt
BITS 32
vn123:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv124 - $$ + 0x0, 0x20002, 0x0, 0, vn124 - $$
BITS 16
vv124: lmsw ax
    int 0x30
    hlt
BITS 32
vn124:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv125 - $$ + 0x0, 0x20002, 0x0, 0, vn125 - $$
BITS 16
vv125: mov dr7, eax
    int 0x30
    hlt
BITS 32
vn125:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv126 - $$ + 0x0, 0x20002, 0x0, 0, vn126 - $$
BITS 16
vv126: mov eax, dr6
    int 0x30
    hlt
BITS 32
vn126:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv127 - $$ + 0x0, 0x20002, 0x0, 0, vn127 - $$
BITS 16
vv127: wbinvd
    int 0x30
    hlt
BITS 32
vn127:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv128 - $$ + 0x0, 0x20002, 0x0, 0, vn128 - $$
BITS 16
vv128: invlpg [es:0]
    int 0x30
    hlt
BITS 32
vn128:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv129 - $$ + 0x0, 0x20002, 0x0, 0, vn129 - $$
BITS 16
vv129: db 0xCD, 0x3F
    int 0x30
    hlt
BITS 32
vn129:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv130 - $$ + 0x0, 0x20002, 0x0, 0, vn130 - $$
BITS 16
vv130: db 0xCD, 0x40
    int 0x30
    hlt
BITS 32
vn130:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv131 - $$ + 0x0, 0x20002, 0x0, 0, vn131 - $$
BITS 16
vv131: db 0xCD, 0xFF
    int 0x30
    hlt
BITS 32
vn131:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv132 - $$ + 0x0, 0x20002, 0x0, 0, vn132 - $$
BITS 16
vv132: mov ax, 0x7FFF
    inc ax
    into
    int 0x30
    hlt
BITS 32
vn132:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv133 - $$ + 0x0, 0x22002, 0x0, 0, vn133 - $$
BITS 16
vv133: hlt
    int 0x30
    hlt
BITS 32
vn133:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv134 - $$ + 0x0, 0x22002, 0x0, 0, vn134 - $$
BITS 16
vv134: cli
    int 0x30
    hlt
BITS 32
vn134:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv135 - $$ + 0x0, 0x22002, 0x0, 0, vn135 - $$
BITS 16
vv135: sti
    int 0x30
    hlt
BITS 32
vn135:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv136 - $$ + 0x0, 0x22002, 0x0, 0, vn136 - $$
BITS 16
vv136: pushf
    int 0x30
    hlt
BITS 32
vn136:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv137 - $$ + 0x0, 0x22002, 0x0, 0, vn137 - $$
BITS 16
vv137: popf
    int 0x30
    hlt
BITS 32
vn137:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv138 - $$ + 0x0, 0x22002, 0x0, 0, vn138 - $$
BITS 16
vv138: int 0x30
    int 0x30
    hlt
BITS 32
vn138:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv139 - $$ + 0x0, 0x22002, 0x0, 0, vn139 - $$
BITS 16
vv139: int 0x31
    int 0x30
    hlt
BITS 32
vn139:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv140 - $$ + 0x0, 0x22002, 0x0, 0, vn140 - $$
BITS 16
vv140: int3
    int 0x30
    hlt
BITS 32
vn140:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv141 - $$ + 0x0, 0x22002, 0x0, 0, vn141 - $$
BITS 16
vv141: into
    int 0x30
    hlt
BITS 32
vn141:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv142 - $$ + 0x0, 0x22002, 0x0, 0, vn142 - $$
BITS 16
vv142: iret
    int 0x30
    hlt
BITS 32
vn142:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv143 - $$ + 0x0, 0x22002, 0x0, 0, vn143 - $$
BITS 16
vv143: pushfd
    int 0x30
    hlt
BITS 32
vn143:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv144 - $$ + 0x0, 0x22002, 0x0, 0, vn144 - $$
BITS 16
vv144: popfd
    int 0x30
    hlt
BITS 32
vn144:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv145 - $$ + 0x0, 0x22002, 0x0, 0, vn145 - $$
BITS 16
vv145: iretd
    int 0x30
    hlt
BITS 32
vn145:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv146 - $$ + 0x0, 0x22002, 0x0, 0, vn146 - $$
BITS 16
vv146: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn146:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv147 - $$ + 0x0, 0x22002, 0x0, 0, vn147 - $$
BITS 16
vv147: db 0x0F, 0xFF
    int 0x30
    hlt
BITS 32
vn147:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv148 - $$ + 0x0, 0x22002, 0x0, 0, vn148 - $$
BITS 16
vv148: mov eax, cr0
    int 0x30
    hlt
BITS 32
vn148:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv149 - $$ + 0x0, 0x22002, 0x0, 0, vn149 - $$
BITS 16
vv149: lgdt [es:0]
    int 0x30
    hlt
BITS 32
vn149:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv150 - $$ + 0x0, 0x22002, 0x0, 0, vn150 - $$
BITS 16
vv150: clts
    int 0x30
    hlt
BITS 32
vn150:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv151 - $$ + 0x0, 0x22002, 0x0, 0, vn151 - $$
BITS 16
vv151: lldt ax
    int 0x30
    hlt
BITS 32
vn151:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv152 - $$ + 0x0, 0x22002, 0x0, 0, vn152 - $$
BITS 16
vv152: ltr ax
    int 0x30
    hlt
BITS 32
vn152:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv153 - $$ + 0x0, 0x22002, 0x0, 0, vn153 - $$
BITS 16
vv153: sldt ax
    int 0x30
    hlt
BITS 32
vn153:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv154 - $$ + 0x0, 0x22002, 0x0, 0, vn154 - $$
BITS 16
vv154: str ax
    int 0x30
    hlt
BITS 32
vn154:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv155 - $$ + 0x0, 0x22002, 0x0, 0, vn155 - $$
BITS 16
vv155: lar ax, ax
    int 0x30
    hlt
BITS 32
vn155:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv156 - $$ + 0x0, 0x22002, 0x0, 0, vn156 - $$
BITS 16
vv156: verr ax
    int 0x30
    hlt
BITS 32
vn156:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv157 - $$ + 0x0, 0x22002, 0x0, 0, vn157 - $$
BITS 16
vv157: arpl [es:di], ax
    int 0x30
    hlt
BITS 32
vn157:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv158 - $$ + 0x0, 0x22002, 0x0, 0, vn158 - $$
BITS 16
vv158: in al, 0x21
    int 0x30
    hlt
BITS 32
vn158:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv159 - $$ + 0x0, 0x22002, 0x0, 0, vn159 - $$
BITS 16
vv159: out 0x21, al
    int 0x30
    hlt
BITS 32
vn159:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv160 - $$ + 0x0, 0x22002, 0x0, 0, vn160 - $$
BITS 16
vv160: in ax, dx
    int 0x30
    hlt
BITS 32
vn160:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv161 - $$ + 0x0, 0x22002, 0x0, 0, vn161 - $$
BITS 16
vv161: insb
    int 0x30
    hlt
BITS 32
vn161:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv162 - $$ + 0x0, 0x22002, 0x0, 0, vn162 - $$
BITS 16
vv162: outsb
    int 0x30
    hlt
BITS 32
vn162:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv163 - $$ + 0x0, 0x22002, 0x0, 0, vn163 - $$
BITS 16
vv163: mov ax, [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn163:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv164 - $$ + 0x0, 0x22002, 0x0, 0, vn164 - $$
BITS 16
vv164: mov ax, [ss:0xFFFF]
    int 0x30
    hlt
BITS 32
vn164:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv165 - $$ + 0x0, 0x22002, 0x0, 0, vn165 - $$
BITS 16
vv165: push word [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn165:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv166 - $$ + 0x0, 0x22002, 0x0, 0, vn166 - $$
BITS 16
vv166: db 0xF0
    nop
    int 0x30
    hlt
BITS 32
vn166:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv167 - $$ + 0x0, 0x22002, 0x0, 0, vn167 - $$
BITS 16
vv167: xor dx, dx
    xor cx, cx
    xor ax, ax
    div cx
    int 0x30
    hlt
BITS 32
vn167:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv168 - $$ + 0x0, 0x22002, 0x0, 0, vn168 - $$
BITS 16
vv168: bound ax, [es:di]
    int 0x30
    hlt
BITS 32
vn168:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv169 - $$ + 0x0, 0x22002, 0x0, 0, vn169 - $$
BITS 16
vv169: lmsw ax
    int 0x30
    hlt
BITS 32
vn169:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv170 - $$ + 0x0, 0x22002, 0x0, 0, vn170 - $$
BITS 16
vv170: mov dr7, eax
    int 0x30
    hlt
BITS 32
vn170:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv171 - $$ + 0x0, 0x22002, 0x0, 0, vn171 - $$
BITS 16
vv171: mov eax, dr6
    int 0x30
    hlt
BITS 32
vn171:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv172 - $$ + 0x0, 0x22002, 0x0, 0, vn172 - $$
BITS 16
vv172: wbinvd
    int 0x30
    hlt
BITS 32
vn172:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv173 - $$ + 0x0, 0x22002, 0x0, 0, vn173 - $$
BITS 16
vv173: invlpg [es:0]
    int 0x30
    hlt
BITS 32
vn173:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv174 - $$ + 0x0, 0x22002, 0x0, 0, vn174 - $$
BITS 16
vv174: db 0xCD, 0x3F
    int 0x30
    hlt
BITS 32
vn174:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv175 - $$ + 0x0, 0x22002, 0x0, 0, vn175 - $$
BITS 16
vv175: db 0xCD, 0x40
    int 0x30
    hlt
BITS 32
vn175:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv176 - $$ + 0x0, 0x22002, 0x0, 0, vn176 - $$
BITS 16
vv176: db 0xCD, 0xFF
    int 0x30
    hlt
BITS 32
vn176:
    BEGIN
    call near vrun
    dw 0x10
    dd 0x36000, vv177 - $$ + 0x0, 0x22002, 0x0, 0, vn177 - $$
BITS 16
vv177: mov ax, 0x7FFF
    inc ax
    into
    int 0x30
    hlt
BITS 32
vn177:
    BEGIN
    ; a 32-bit trap gate
    IDTX 0x30, 0x8, k30, 0xef
    call near vrun
    dw 0x10
    dd 0x36000, vv178 - $$ + 0x0, 0x23202, 0x0, 0, vn178 - $$
BITS 16
vv178: int 0x30
    int 0x30
    hlt
BITS 32
vn178:
    BEGIN
    IDTX 0x30, 0x8, k30, 0xef
    call near vrun
    dw 0x10
    dd 0x36000, vv179 - $$ + 0x0, 0x20202, 0x0, 0, vn179 - $$
BITS 16
vv179: int 0x30
    int 0x30
    hlt
BITS 32
vn179:
    BEGIN
    IDTX 0x0D, 0x8, k0d, 0xef
    call near vrun
    dw 0x10
    dd 0x36000, vv180 - $$ + 0x0, 0x23202, 0x0, 0, vn180 - $$
BITS 16
vv180: hlt
    int 0x30
    hlt
BITS 32
vn180:
    BEGIN
    IDTX 0x06, 0x8, k06, 0xef
    call near vrun
    dw 0x10
    dd 0x36000, vv181 - $$ + 0x0, 0x23202, 0x0, 0, vn181 - $$
BITS 16
vv181: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn181:
    BEGIN
    ; a 16-bit interrupt gate
    IDTX 0x30, 0x8, k30, 0xe6
    call near vrun
    dw 0x10
    dd 0x36000, vv182 - $$ + 0x0, 0x23202, 0x0, 0, vn182 - $$
BITS 16
vv182: int 0x30
    int 0x30
    hlt
BITS 32
vn182:
    BEGIN
    IDTX 0x30, 0x8, k30, 0xe6
    call near vrun
    dw 0x10
    dd 0x36000, vv183 - $$ + 0x0, 0x20202, 0x0, 0, vn183 - $$
BITS 16
vv183: int 0x30
    int 0x30
    hlt
BITS 32
vn183:
    BEGIN
    IDTX 0x0D, 0x8, k0d, 0xe6
    call near vrun
    dw 0x10
    dd 0x36000, vv184 - $$ + 0x0, 0x23202, 0x0, 0, vn184 - $$
BITS 16
vv184: hlt
    int 0x30
    hlt
BITS 32
vn184:
    BEGIN
    IDTX 0x06, 0x8, k06, 0xe6
    call near vrun
    dw 0x10
    dd 0x36000, vv185 - $$ + 0x0, 0x23202, 0x0, 0, vn185 - $$
BITS 16
vv185: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn185:
    BEGIN
    ; a 16-bit trap gate
    IDTX 0x30, 0x8, k30, 0xe7
    call near vrun
    dw 0x10
    dd 0x36000, vv186 - $$ + 0x0, 0x23202, 0x0, 0, vn186 - $$
BITS 16
vv186: int 0x30
    int 0x30
    hlt
BITS 32
vn186:
    BEGIN
    IDTX 0x30, 0x8, k30, 0xe7
    call near vrun
    dw 0x10
    dd 0x36000, vv187 - $$ + 0x0, 0x20202, 0x0, 0, vn187 - $$
BITS 16
vv187: int 0x30
    int 0x30
    hlt
BITS 32
vn187:
    BEGIN
    IDTX 0x0D, 0x8, k0d, 0xe7
    call near vrun
    dw 0x10
    dd 0x36000, vv188 - $$ + 0x0, 0x23202, 0x0, 0, vn188 - $$
BITS 16
vv188: hlt
    int 0x30
    hlt
BITS 32
vn188:
    BEGIN
    IDTX 0x06, 0x8, k06, 0xe7
    call near vrun
    dw 0x10
    dd 0x36000, vv189 - $$ + 0x0, 0x23202, 0x0, 0, vn189 - $$
BITS 16
vv189: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn189:
    BEGIN
    ; not present
    IDTX 0x30, 0x8, k30, 0x6e
    call near vrun
    dw 0x10
    dd 0x36000, vv190 - $$ + 0x0, 0x23202, 0x0, 0, vn190 - $$
BITS 16
vv190: int 0x30
    int 0x30
    hlt
BITS 32
vn190:
    BEGIN
    IDTX 0x30, 0x8, k30, 0x6e
    call near vrun
    dw 0x10
    dd 0x36000, vv191 - $$ + 0x0, 0x20202, 0x0, 0, vn191 - $$
BITS 16
vv191: int 0x30
    int 0x30
    hlt
BITS 32
vn191:
    BEGIN
    IDTX 0x0D, 0x8, k0d, 0x6e
    call near vrun
    dw 0x10
    dd 0x36000, vv192 - $$ + 0x0, 0x23202, 0x0, 0, vn192 - $$
BITS 16
vv192: hlt
    int 0x30
    hlt
BITS 32
vn192:
    BEGIN
    IDTX 0x06, 0x8, k06, 0x6e
    call near vrun
    dw 0x10
    dd 0x36000, vv193 - $$ + 0x0, 0x23202, 0x0, 0, vn193 - $$
BITS 16
vv193: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn193:
    BEGIN
    ; level 0 alone
    IDTX 0x30, 0x8, k30, 0x8e
    call near vrun
    dw 0x10
    dd 0x36000, vv194 - $$ + 0x0, 0x23202, 0x0, 0, vn194 - $$
BITS 16
vv194: int 0x30
    int 0x30
    hlt
BITS 32
vn194:
    BEGIN
    IDTX 0x30, 0x8, k30, 0x8e
    call near vrun
    dw 0x10
    dd 0x36000, vv195 - $$ + 0x0, 0x20202, 0x0, 0, vn195 - $$
BITS 16
vv195: int 0x30
    int 0x30
    hlt
BITS 32
vn195:
    BEGIN
    IDTX 0x0D, 0x8, k0d, 0x8e
    call near vrun
    dw 0x10
    dd 0x36000, vv196 - $$ + 0x0, 0x23202, 0x0, 0, vn196 - $$
BITS 16
vv196: hlt
    int 0x30
    hlt
BITS 32
vn196:
    BEGIN
    IDTX 0x06, 0x8, k06, 0x8e
    call near vrun
    dw 0x10
    dd 0x36000, vv197 - $$ + 0x0, 0x23202, 0x0, 0, vn197 - $$
BITS 16
vv197: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn197:
    BEGIN
    ; null
    IDTX 0x30, 0x0, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv198 - $$ + 0x0, 0x23202, 0x0, 0, vn198 - $$
BITS 16
vv198: int 0x30
    int 0x30
    hlt
BITS 32
vn198:
    BEGIN
    IDTX 0x30, 0x0, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv199 - $$ + 0x0, 0x20202, 0x0, 0, vn199 - $$
BITS 16
vv199: int 0x30
    int 0x30
    hlt
BITS 32
vn199:
    BEGIN
    IDTX 0x0D, 0x0, k0d, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv200 - $$ + 0x0, 0x23202, 0x0, 0, vn200 - $$
BITS 16
vv200: hlt
    int 0x30
    hlt
BITS 32
vn200:
    BEGIN
    IDTX 0x06, 0x0, k06, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv201 - $$ + 0x0, 0x23202, 0x0, 0, vn201 - $$
BITS 16
vv201: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn201:
    BEGIN
    ; conforming
    IDTX 0x30, 0x48, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv202 - $$ + 0x0, 0x23202, 0x0, 0, vn202 - $$
BITS 16
vv202: int 0x30
    int 0x30
    hlt
BITS 32
vn202:
    BEGIN
    IDTX 0x30, 0x48, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv203 - $$ + 0x0, 0x20202, 0x0, 0, vn203 - $$
BITS 16
vv203: int 0x30
    int 0x30
    hlt
BITS 32
vn203:
    BEGIN
    IDTX 0x0D, 0x48, k0d, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv204 - $$ + 0x0, 0x23202, 0x0, 0, vn204 - $$
BITS 16
vv204: hlt
    int 0x30
    hlt
BITS 32
vn204:
    BEGIN
    IDTX 0x06, 0x48, k06, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv205 - $$ + 0x0, 0x23202, 0x0, 0, vn205 - $$
BITS 16
vv205: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn205:
    BEGIN
    ; level 1 code
    IDTX 0x30, 0x68, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv206 - $$ + 0x0, 0x23202, 0x0, 0, vn206 - $$
BITS 16
vv206: int 0x30
    int 0x30
    hlt
BITS 32
vn206:
    BEGIN
    IDTX 0x30, 0x68, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv207 - $$ + 0x0, 0x20202, 0x0, 0, vn207 - $$
BITS 16
vv207: int 0x30
    int 0x30
    hlt
BITS 32
vn207:
    BEGIN
    IDTX 0x0D, 0x68, k0d, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv208 - $$ + 0x0, 0x23202, 0x0, 0, vn208 - $$
BITS 16
vv208: hlt
    int 0x30
    hlt
BITS 32
vn208:
    BEGIN
    IDTX 0x06, 0x68, k06, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv209 - $$ + 0x0, 0x23202, 0x0, 0, vn209 - $$
BITS 16
vv209: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn209:
    BEGIN
    ; level 3 code
    IDTX 0x30, 0x18, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv210 - $$ + 0x0, 0x23202, 0x0, 0, vn210 - $$
BITS 16
vv210: int 0x30
    int 0x30
    hlt
BITS 32
vn210:
    BEGIN
    IDTX 0x30, 0x18, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv211 - $$ + 0x0, 0x20202, 0x0, 0, vn211 - $$
BITS 16
vv211: int 0x30
    int 0x30
    hlt
BITS 32
vn211:
    BEGIN
    IDTX 0x0D, 0x18, k0d, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv212 - $$ + 0x0, 0x23202, 0x0, 0, vn212 - $$
BITS 16
vv212: hlt
    int 0x30
    hlt
BITS 32
vn212:
    BEGIN
    IDTX 0x06, 0x18, k06, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv213 - $$ + 0x0, 0x23202, 0x0, 0, vn213 - $$
BITS 16
vv213: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn213:
    BEGIN
    ; data
    IDTX 0x30, 0x10, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv214 - $$ + 0x0, 0x23202, 0x0, 0, vn214 - $$
BITS 16
vv214: int 0x30
    int 0x30
    hlt
BITS 32
vn214:
    BEGIN
    IDTX 0x30, 0x10, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv215 - $$ + 0x0, 0x20202, 0x0, 0, vn215 - $$
BITS 16
vv215: int 0x30
    int 0x30
    hlt
BITS 32
vn215:
    BEGIN
    IDTX 0x0D, 0x10, k0d, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv216 - $$ + 0x0, 0x23202, 0x0, 0, vn216 - $$
BITS 16
vv216: hlt
    int 0x30
    hlt
BITS 32
vn216:
    BEGIN
    IDTX 0x06, 0x10, k06, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv217 - $$ + 0x0, 0x23202, 0x0, 0, vn217 - $$
BITS 16
vv217: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn217:
    BEGIN
    ; code not present
    IDTX 0x30, 0x30, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv218 - $$ + 0x0, 0x23202, 0x0, 0, vn218 - $$
BITS 16
vv218: int 0x30
    int 0x30
    hlt
BITS 32
vn218:
    BEGIN
    IDTX 0x30, 0x30, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv219 - $$ + 0x0, 0x20202, 0x0, 0, vn219 - $$
BITS 16
vv219: int 0x30
    int 0x30
    hlt
BITS 32
vn219:
    BEGIN
    IDTX 0x0D, 0x30, k0d, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv220 - $$ + 0x0, 0x23202, 0x0, 0, vn220 - $$
BITS 16
vv220: hlt
    int 0x30
    hlt
BITS 32
vn220:
    BEGIN
    IDTX 0x06, 0x30, k06, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv221 - $$ + 0x0, 0x23202, 0x0, 0, vn221 - $$
BITS 16
vv221: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn221:
    BEGIN
    ; beyond the limit
    IDTX 0x30, 0x40, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv222 - $$ + 0x0, 0x23202, 0x0, 0, vn222 - $$
BITS 16
vv222: int 0x30
    int 0x30
    hlt
BITS 32
vn222:
    BEGIN
    IDTX 0x30, 0x40, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv223 - $$ + 0x0, 0x20202, 0x0, 0, vn223 - $$
BITS 16
vv223: int 0x30
    int 0x30
    hlt
BITS 32
vn223:
    BEGIN
    IDTX 0x0D, 0x40, k0d, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv224 - $$ + 0x0, 0x23202, 0x0, 0, vn224 - $$
BITS 16
vv224: hlt
    int 0x30
    hlt
BITS 32
vn224:
    BEGIN
    IDTX 0x06, 0x40, k06, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv225 - $$ + 0x0, 0x23202, 0x0, 0, vn225 - $$
BITS 16
vv225: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn225:
    BEGIN
    ; beyond the table
    IDTX 0x30, 0x1f8, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv226 - $$ + 0x0, 0x23202, 0x0, 0, vn226 - $$
BITS 16
vv226: int 0x30
    int 0x30
    hlt
BITS 32
vn226:
    BEGIN
    IDTX 0x30, 0x1f8, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv227 - $$ + 0x0, 0x20202, 0x0, 0, vn227 - $$
BITS 16
vv227: int 0x30
    int 0x30
    hlt
BITS 32
vn227:
    BEGIN
    IDTX 0x0D, 0x1f8, k0d, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv228 - $$ + 0x0, 0x23202, 0x0, 0, vn228 - $$
BITS 16
vv228: hlt
    int 0x30
    hlt
BITS 32
vn228:
    BEGIN
    IDTX 0x06, 0x1f8, k06, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv229 - $$ + 0x0, 0x23202, 0x0, 0, vn229 - $$
BITS 16
vv229: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn229:
    BEGIN
    ; in the LDT
    IDTX 0x30, 0xc, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv230 - $$ + 0x0, 0x23202, 0x0, 0, vn230 - $$
BITS 16
vv230: int 0x30
    int 0x30
    hlt
BITS 32
vn230:
    BEGIN
    IDTX 0x30, 0xc, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv231 - $$ + 0x0, 0x20202, 0x0, 0, vn231 - $$
BITS 16
vv231: int 0x30
    int 0x30
    hlt
BITS 32
vn231:
    BEGIN
    IDTX 0x0D, 0xc, k0d, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv232 - $$ + 0x0, 0x23202, 0x0, 0, vn232 - $$
BITS 16
vv232: hlt
    int 0x30
    hlt
BITS 32
vn232:
    BEGIN
    IDTX 0x06, 0xc, k06, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv233 - $$ + 0x0, 0x23202, 0x0, 0, vn233 - $$
BITS 16
vv233: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn233:
    BEGIN
    ; not accessed
    IDTX 0x30, 0x88, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv234 - $$ + 0x0, 0x23202, 0x0, 0, vn234 - $$
BITS 16
vv234: int 0x30
    int 0x30
    hlt
BITS 32
vn234:
    BEGIN
    IDTX 0x30, 0x88, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv235 - $$ + 0x0, 0x20202, 0x0, 0, vn235 - $$
BITS 16
vv235: int 0x30
    int 0x30
    hlt
BITS 32
vn235:
    BEGIN
    IDTX 0x0D, 0x88, k0d, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv236 - $$ + 0x0, 0x23202, 0x0, 0, vn236 - $$
BITS 16
vv236: hlt
    int 0x30
    hlt
BITS 32
vn236:
    BEGIN
    IDTX 0x06, 0x88, k06, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv237 - $$ + 0x0, 0x23202, 0x0, 0, vn237 - $$
BITS 16
vv237: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn237:
    BEGIN
    ; a call gate
    IDTX 0x30, 0x8, k30, 0xec
    call near vrun
    dw 0x10
    dd 0x36000, vv238 - $$ + 0x0, 0x23202, 0x0, 0, vn238 - $$
BITS 16
vv238: int 0x30
    int 0x30
    hlt
BITS 32
vn238:
    BEGIN
    IDTX 0x30, 0x8, k30, 0xec
    call near vrun
    dw 0x10
    dd 0x36000, vv239 - $$ + 0x0, 0x20202, 0x0, 0, vn239 - $$
BITS 16
vv239: int 0x30
    int 0x30
    hlt
BITS 32
vn239:
    BEGIN
    IDTX 0x0D, 0x8, k0d, 0xec
    call near vrun
    dw 0x10
    dd 0x36000, vv240 - $$ + 0x0, 0x23202, 0x0, 0, vn240 - $$
BITS 16
vv240: hlt
    int 0x30
    hlt
BITS 32
vn240:
    BEGIN
    IDTX 0x06, 0x8, k06, 0xec
    call near vrun
    dw 0x10
    dd 0x36000, vv241 - $$ + 0x0, 0x23202, 0x0, 0, vn241 - $$
BITS 16
vv241: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn241:
    BEGIN
    ; a TSS
    IDTX 0x30, 0x28, k30, 0xe9
    call near vrun
    dw 0x10
    dd 0x36000, vv242 - $$ + 0x0, 0x23202, 0x0, 0, vn242 - $$
BITS 16
vv242: int 0x30
    int 0x30
    hlt
BITS 32
vn242:
    BEGIN
    IDTX 0x30, 0x28, k30, 0xe9
    call near vrun
    dw 0x10
    dd 0x36000, vv243 - $$ + 0x0, 0x20202, 0x0, 0, vn243 - $$
BITS 16
vv243: int 0x30
    int 0x30
    hlt
BITS 32
vn243:
    BEGIN
    IDTX 0x0D, 0x28, k0d, 0xe9
    call near vrun
    dw 0x10
    dd 0x36000, vv244 - $$ + 0x0, 0x23202, 0x0, 0, vn244 - $$
BITS 16
vv244: hlt
    int 0x30
    hlt
BITS 32
vn244:
    BEGIN
    IDTX 0x06, 0x28, k06, 0xe9
    call near vrun
    dw 0x10
    dd 0x36000, vv245 - $$ + 0x0, 0x23202, 0x0, 0, vn245 - $$
BITS 16
vv245: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn245:
    BEGIN
    ; type 0
    IDTX 0x30, 0x8, k30, 0xe0
    call near vrun
    dw 0x10
    dd 0x36000, vv246 - $$ + 0x0, 0x23202, 0x0, 0, vn246 - $$
BITS 16
vv246: int 0x30
    int 0x30
    hlt
BITS 32
vn246:
    BEGIN
    IDTX 0x30, 0x8, k30, 0xe0
    call near vrun
    dw 0x10
    dd 0x36000, vv247 - $$ + 0x0, 0x20202, 0x0, 0, vn247 - $$
BITS 16
vv247: int 0x30
    int 0x30
    hlt
BITS 32
vn247:
    BEGIN
    IDTX 0x0D, 0x8, k0d, 0xe0
    call near vrun
    dw 0x10
    dd 0x36000, vv248 - $$ + 0x0, 0x23202, 0x0, 0, vn248 - $$
BITS 16
vv248: hlt
    int 0x30
    hlt
BITS 32
vn248:
    BEGIN
    IDTX 0x06, 0x8, k06, 0xe0
    call near vrun
    dw 0x10
    dd 0x36000, vv249 - $$ + 0x0, 0x23202, 0x0, 0, vn249 - $$
BITS 16
vv249: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn249:
    BEGIN
    ; level 1 alone
    IDTX 0x30, 0x8, k30, 0xae
    call near vrun
    dw 0x10
    dd 0x36000, vv250 - $$ + 0x0, 0x23202, 0x0, 0, vn250 - $$
BITS 16
vv250: int 0x30
    int 0x30
    hlt
BITS 32
vn250:
    BEGIN
    IDTX 0x30, 0x8, k30, 0xae
    call near vrun
    dw 0x10
    dd 0x36000, vv251 - $$ + 0x0, 0x20202, 0x0, 0, vn251 - $$
BITS 16
vv251: int 0x30
    int 0x30
    hlt
BITS 32
vn251:
    BEGIN
    IDTX 0x0D, 0x8, k0d, 0xae
    call near vrun
    dw 0x10
    dd 0x36000, vv252 - $$ + 0x0, 0x23202, 0x0, 0, vn252 - $$
BITS 16
vv252: hlt
    int 0x30
    hlt
BITS 32
vn252:
    BEGIN
    IDTX 0x06, 0x8, k06, 0xae
    call near vrun
    dw 0x10
    dd 0x36000, vv253 - $$ + 0x0, 0x23202, 0x0, 0, vn253 - $$
BITS 16
vv253: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn253:
    BEGIN
    ; rpl 3
    IDTX 0x30, 0xb, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv254 - $$ + 0x0, 0x23202, 0x0, 0, vn254 - $$
BITS 16
vv254: int 0x30
    int 0x30
    hlt
BITS 32
vn254:
    BEGIN
    IDTX 0x30, 0xb, k30, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv255 - $$ + 0x0, 0x20202, 0x0, 0, vn255 - $$
BITS 16
vv255: int 0x30
    int 0x30
    hlt
BITS 32
vn255:
    BEGIN
    IDTX 0x0D, 0xb, k0d, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv256 - $$ + 0x0, 0x23202, 0x0, 0, vn256 - $$
BITS 16
vv256: hlt
    int 0x30
    hlt
BITS 32
vn256:
    BEGIN
    IDTX 0x06, 0xb, k06, 0xee
    call near vrun
    dw 0x10
    dd 0x36000, vv257 - $$ + 0x0, 0x23202, 0x0, 0, vn257 - $$
BITS 16
vv257: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn257:
    BEGIN
    ; 16 bits
    mov dword [TSS + 4], 0x7000
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv258 - $$ + 0x0, 0x23202, 0x0, 0, vn258 - $$
BITS 16
vv258: int 0x30
    int 0x30
    hlt
BITS 32
vn258:
    BEGIN
    ; 16 bits
    mov dword [TSS + 4], 0x7000
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv259 - $$ + 0x0, 0x20202, 0x0, 0, vn259 - $$
BITS 16
vv259: hlt
    int 0x30
    hlt
BITS 32
vn259:
    BEGIN
    ; 16 bits
    mov dword [TSS + 4], 0x7000
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv260 - $$ + 0x0, 0x23202, 0x0, 0, vn260 - $$
BITS 16
vv260: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn260:
    BEGIN
    ; 16 bits
    mov dword [TSS + 4], 0x7000
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv261 - $$ + 0x0, 0x23202, 0x0, 0, vn261 - $$
BITS 16
vv261: int3
    int 0x30
    hlt
BITS 32
vn261:
    BEGIN
    ; 16 bits
    mov dword [TSS + 4], 0x7000
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv262 - $$ + 0x0, 0x23202, 0x0, 0, vn262 - $$
BITS 16
vv262: mov ax, [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn262:
    BEGIN
    ; 16 bits, low
    mov dword [TSS + 4], 0x28
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv263 - $$ + 0x0, 0x23202, 0x0, 0, vn263 - $$
BITS 16
vv263: int 0x30
    int 0x30
    hlt
BITS 32
vn263:
    BEGIN
    ; 16 bits, low
    mov dword [TSS + 4], 0x28
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv264 - $$ + 0x0, 0x20202, 0x0, 0, vn264 - $$
BITS 16
vv264: hlt
    int 0x30
    hlt
BITS 32
vn264:
    BEGIN
    ; 16 bits, low
    mov dword [TSS + 4], 0x28
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv265 - $$ + 0x0, 0x23202, 0x0, 0, vn265 - $$
BITS 16
vv265: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn265:
    BEGIN
    ; 16 bits, low
    mov dword [TSS + 4], 0x28
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv266 - $$ + 0x0, 0x23202, 0x0, 0, vn266 - $$
BITS 16
vv266: int3
    int 0x30
    hlt
BITS 32
vn266:
    BEGIN
    ; 16 bits, low
    mov dword [TSS + 4], 0x28
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv267 - $$ + 0x0, 0x23202, 0x0, 0, vn267 - $$
BITS 16
vv267: mov ax, [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn267:
    BEGIN
    ; 16 bits, wraps
    mov dword [TSS + 4], 0x10
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv268 - $$ + 0x0, 0x23202, 0x0, 0, vn268 - $$
BITS 16
vv268: int 0x30
    int 0x30
    hlt
BITS 32
vn268:
    BEGIN
    ; 16 bits, wraps
    mov dword [TSS + 4], 0x10
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv269 - $$ + 0x0, 0x20202, 0x0, 0, vn269 - $$
BITS 16
vv269: hlt
    int 0x30
    hlt
BITS 32
vn269:
    BEGIN
    ; 16 bits, wraps
    mov dword [TSS + 4], 0x10
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv270 - $$ + 0x0, 0x23202, 0x0, 0, vn270 - $$
BITS 16
vv270: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn270:
    BEGIN
    ; 16 bits, wraps
    mov dword [TSS + 4], 0x10
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv271 - $$ + 0x0, 0x23202, 0x0, 0, vn271 - $$
BITS 16
vv271: int3
    int 0x30
    hlt
BITS 32
vn271:
    BEGIN
    ; 16 bits, wraps
    mov dword [TSS + 4], 0x10
    mov dword [TSS + 8], 0x50
    call near vrun
    dw 0x10
    dd 0x35000, vv272 - $$ + 0x0, 0x23202, 0x0, 0, vn272 - $$
BITS 16
vv272: mov ax, [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn272:
    BEGIN
    ; at its end
    mov dword [TSS + 4], 0x36024
    mov dword [TSS + 8], 0x60
    call near vrun
    dw 0x10
    dd 0x35000, vv273 - $$ + 0x0, 0x23202, 0x0, 0, vn273 - $$
BITS 16
vv273: int 0x30
    int 0x30
    hlt
BITS 32
vn273:
    BEGIN
    ; at its end
    mov dword [TSS + 4], 0x36024
    mov dword [TSS + 8], 0x60
    call near vrun
    dw 0x10
    dd 0x35000, vv274 - $$ + 0x0, 0x20202, 0x0, 0, vn274 - $$
BITS 16
vv274: hlt
    int 0x30
    hlt
BITS 32
vn274:
    BEGIN
    ; at its end
    mov dword [TSS + 4], 0x36024
    mov dword [TSS + 8], 0x60
    call near vrun
    dw 0x10
    dd 0x35000, vv275 - $$ + 0x0, 0x23202, 0x0, 0, vn275 - $$
BITS 16
vv275: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn275:
    BEGIN
    ; at its end
    mov dword [TSS + 4], 0x36024
    mov dword [TSS + 8], 0x60
    call near vrun
    dw 0x10
    dd 0x35000, vv276 - $$ + 0x0, 0x23202, 0x0, 0, vn276 - $$
BITS 16
vv276: int3
    int 0x30
    hlt
BITS 32
vn276:
    BEGIN
    ; at its end
    mov dword [TSS + 4], 0x36024
    mov dword [TSS + 8], 0x60
    call near vrun
    dw 0x10
    dd 0x35000, vv277 - $$ + 0x0, 0x23202, 0x0, 0, vn277 - $$
BITS 16
vv277: mov ax, [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn277:
    BEGIN
    ; not accessed
    mov dword [TSS + 4], 0x37000
    mov dword [TSS + 8], 0x80
    call near vrun
    dw 0x10
    dd 0x35000, vv278 - $$ + 0x0, 0x23202, 0x0, 0, vn278 - $$
BITS 16
vv278: int 0x30
    int 0x30
    hlt
BITS 32
vn278:
    BEGIN
    ; not accessed
    mov dword [TSS + 4], 0x37000
    mov dword [TSS + 8], 0x80
    call near vrun
    dw 0x10
    dd 0x35000, vv279 - $$ + 0x0, 0x20202, 0x0, 0, vn279 - $$
BITS 16
vv279: hlt
    int 0x30
    hlt
BITS 32
vn279:
    BEGIN
    ; not accessed
    mov dword [TSS + 4], 0x37000
    mov dword [TSS + 8], 0x80
    call near vrun
    dw 0x10
    dd 0x35000, vv280 - $$ + 0x0, 0x23202, 0x0, 0, vn280 - $$
BITS 16
vv280: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn280:
    BEGIN
    ; not accessed
    mov dword [TSS + 4], 0x37000
    mov dword [TSS + 8], 0x80
    call near vrun
    dw 0x10
    dd 0x35000, vv281 - $$ + 0x0, 0x23202, 0x0, 0, vn281 - $$
BITS 16
vv281: int3
    int 0x30
    hlt
BITS 32
vn281:
    BEGIN
    ; not accessed
    mov dword [TSS + 4], 0x37000
    mov dword [TSS + 8], 0x80
    call near vrun
    dw 0x10
    dd 0x35000, vv282 - $$ + 0x0, 0x23202, 0x0, 0, vn282 - $$
BITS 16
vv282: mov ax, [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn282:
    BEGIN
    ; odd
    mov dword [TSS + 4], 0x36ffd
    mov dword [TSS + 8], 0x10
    call near vrun
    dw 0x10
    dd 0x35000, vv283 - $$ + 0x0, 0x23202, 0x0, 0, vn283 - $$
BITS 16
vv283: int 0x30
    int 0x30
    hlt
BITS 32
vn283:
    BEGIN
    ; odd
    mov dword [TSS + 4], 0x36ffd
    mov dword [TSS + 8], 0x10
    call near vrun
    dw 0x10
    dd 0x35000, vv284 - $$ + 0x0, 0x20202, 0x0, 0, vn284 - $$
BITS 16
vv284: hlt
    int 0x30
    hlt
BITS 32
vn284:
    BEGIN
    ; odd
    mov dword [TSS + 4], 0x36ffd
    mov dword [TSS + 8], 0x10
    call near vrun
    dw 0x10
    dd 0x35000, vv285 - $$ + 0x0, 0x23202, 0x0, 0, vn285 - $$
BITS 16
vv285: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn285:
    BEGIN
    ; odd
    mov dword [TSS + 4], 0x36ffd
    mov dword [TSS + 8], 0x10
    call near vrun
    dw 0x10
    dd 0x35000, vv286 - $$ + 0x0, 0x23202, 0x0, 0, vn286 - $$
BITS 16
vv286: int3
    int 0x30
    hlt
BITS 32
vn286:
    BEGIN
    ; odd
    mov dword [TSS + 4], 0x36ffd
    mov dword [TSS + 8], 0x10
    call near vrun
    dw 0x10
    dd 0x35000, vv287 - $$ + 0x0, 0x23202, 0x0, 0, vn287 - $$
BITS 16
vv287: mov ax, [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn287:
    BEGIN
    ; expand down
    mov dword [TSS + 4], 0x36060
    mov dword [TSS + 8], 0x90
    call near vrun
    dw 0x10
    dd 0x35000, vv288 - $$ + 0x0, 0x23202, 0x0, 0, vn288 - $$
BITS 16
vv288: int 0x30
    int 0x30
    hlt
BITS 32
vn288:
    BEGIN
    ; expand down
    mov dword [TSS + 4], 0x36060
    mov dword [TSS + 8], 0x90
    call near vrun
    dw 0x10
    dd 0x35000, vv289 - $$ + 0x0, 0x20202, 0x0, 0, vn289 - $$
BITS 16
vv289: hlt
    int 0x30
    hlt
BITS 32
vn289:
    BEGIN
    ; expand down
    mov dword [TSS + 4], 0x36060
    mov dword [TSS + 8], 0x90
    call near vrun
    dw 0x10
    dd 0x35000, vv290 - $$ + 0x0, 0x23202, 0x0, 0, vn290 - $$
BITS 16
vv290: db 0x63, 0xC0
    int 0x30
    hlt
BITS 32
vn290:
    BEGIN
    ; expand down
    mov dword [TSS + 4], 0x36060
    mov dword [TSS + 8], 0x90
    call near vrun
    dw 0x10
    dd 0x35000, vv291 - $$ + 0x0, 0x23202, 0x0, 0, vn291 - $$
BITS 16
vv291: int3
    int 0x30
    hlt
BITS 32
vn291:
    BEGIN
    ; expand down
    mov dword [TSS + 4], 0x36060
    mov dword [TSS + 8], 0x90
    call near vrun
    dw 0x10
    dd 0x35000, vv292 - $$ + 0x0, 0x23202, 0x0, 0, vn292 - $$
BITS 16
vv292: mov ax, [es:0xFFFF]
    int 0x30
    hlt
BITS 32
vn292:

    mov al, 1
    out STATUS_PORT, al
    hlt
