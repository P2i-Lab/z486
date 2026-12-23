; p2i_fsup: code of a system page reached by a program of level 3 in every way, while the data side reads a descriptor or a stack (pfcpl). The words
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
; code fetches from pages that level 3 may not use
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
    mov dword [0x1F040], 0xCFCFCFCF         ; iretd
    mov dword [0x1F044], 0xCBCBCBCB         ; retf
    mov dword [0x1F020], 0xC3C3C3C3         ; ret
    mov dword [0x1EFE0], 0x90909090         ; nops up to the page's end
    mov dword [0x1EFE4], 0x90909090
    mov dword [0x1EFE8], 0x90909090
    mov dword [0x1EFEC], 0x90909090
    mov dword [0x1EFF0], 0x90909090
    mov dword [0x1EFF4], 0x90909090
    mov dword [0x1EFF8], 0x90909090
    mov dword [0x1EFFC], 0xB8909090         ; the last byte begins MOV EAX, imm32
    BEGIN
    mov dword [ss:RESUME], vn1
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn1:
    BEGIN
    mov dword [ss:RESUME], vn7
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn7:
    BEGIN
    mov dword [ss:RESUME], vn13
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv13
    iretd
vv13: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn13:
    BEGIN
    mov dword [ss:RESUME], vn19
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv19
    iretd
vv19: call dword 0x1F000 - CODE_BASE
    int 0x30
vn19:
    BEGIN
    mov dword [ss:RESUME], vn25
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv25
    iretd
vv25: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn25:
    BEGIN
    mov dword [ss:RESUME], vn31
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv31
    iretd
vv31: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn31:
    BEGIN
    mov dword [ss:RESUME], vn37
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv37
    iretd
vv37: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn37:
    BEGIN
    mov dword [ss:RESUME], vn43
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv43
    iretd
vv43: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn43:
    BEGIN
    mov dword [ss:RESUME], vn49
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv49
    iretd
vv49: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn49:
    BEGIN
    mov dword [ss:RESUME], vn55
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv55
    iretd
vv55: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn55:
    BEGIN
    mov dword [ss:RESUME], vn61
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv61
    iretd
vv61: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn61:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn67 - $$
vn67:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv71 - $$, 0x23202, 0, 0, vn71 - $$
BITS 16
vv71: jmp 0x1F00:0
    int 0x30
BITS 32
vn71:
    BEGIN
    mov dword [ss:RESUME], vn76
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn76:
    BEGIN
    mov dword [ss:RESUME], vn82
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn82:
    BEGIN
    mov dword [ss:RESUME], vn88
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv88
    iretd
vv88: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn88:
    BEGIN
    mov dword [ss:RESUME], vn94
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv94
    iretd
vv94: call dword 0x1F000 - CODE_BASE
    int 0x30
vn94:
    BEGIN
    mov dword [ss:RESUME], vn100
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv100
    iretd
vv100: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn100:
    BEGIN
    mov dword [ss:RESUME], vn106
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv106
    iretd
vv106: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn106:
    BEGIN
    mov dword [ss:RESUME], vn112
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv112
    iretd
vv112: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn112:
    BEGIN
    mov dword [ss:RESUME], vn118
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv118
    iretd
vv118: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn118:
    BEGIN
    mov dword [ss:RESUME], vn124
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv124
    iretd
vv124: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn124:
    BEGIN
    mov dword [ss:RESUME], vn130
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv130
    iretd
vv130: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn130:
    BEGIN
    mov dword [ss:RESUME], vn136
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv136
    iretd
vv136: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn136:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn142 - $$
vn142:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, vv146 - $$, 0x23202, 0, 0, vn146 - $$
BITS 16
vv146: jmp 0x1F00:0
    int 0x30
BITS 32
vn146:
    BEGIN
    mov dword [ss:RESUME], vn151
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn151:
    BEGIN
    mov dword [ss:RESUME], vn157
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn157:
    BEGIN
    mov dword [ss:RESUME], vn163
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv163
    iretd
vv163: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn163:
    BEGIN
    mov dword [ss:RESUME], vn169
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv169
    iretd
vv169: call dword 0x1F000 - CODE_BASE
    int 0x30
vn169:
    BEGIN
    mov dword [ss:RESUME], vn175
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv175
    iretd
vv175: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn175:
    BEGIN
    mov dword [ss:RESUME], vn181
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv181
    iretd
vv181: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn181:
    BEGIN
    mov dword [ss:RESUME], vn187
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv187
    iretd
vv187: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn187:
    BEGIN
    mov dword [ss:RESUME], vn193
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv193
    iretd
vv193: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn193:
    BEGIN
    mov dword [ss:RESUME], vn199
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv199
    iretd
vv199: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn199:
    BEGIN
    mov dword [ss:RESUME], vn205
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv205
    iretd
vv205: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn205:
    BEGIN
    mov dword [ss:RESUME], vn211
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv211
    iretd
vv211: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn211:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn217 - $$
vn217:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, vv221 - $$, 0x23202, 0, 0, vn221 - $$
BITS 16
vv221: jmp 0x1F00:0
    int 0x30
BITS 32
vn221:
    BEGIN
    mov dword [ss:RESUME], vn226
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn226:
    BEGIN
    mov dword [ss:RESUME], vn232
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn232:
    BEGIN
    mov dword [ss:RESUME], vn238
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv238
    iretd
vv238: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn238:
    BEGIN
    mov dword [ss:RESUME], vn244
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv244
    iretd
vv244: call dword 0x1F000 - CODE_BASE
    int 0x30
vn244:
    BEGIN
    mov dword [ss:RESUME], vn250
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv250
    iretd
vv250: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn250:
    BEGIN
    mov dword [ss:RESUME], vn256
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv256
    iretd
vv256: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn256:
    BEGIN
    mov dword [ss:RESUME], vn262
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv262
    iretd
vv262: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn262:
    BEGIN
    mov dword [ss:RESUME], vn268
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv268
    iretd
vv268: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn268:
    BEGIN
    mov dword [ss:RESUME], vn274
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv274
    iretd
vv274: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn274:
    BEGIN
    mov dword [ss:RESUME], vn280
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv280
    iretd
vv280: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn280:
    BEGIN
    mov dword [ss:RESUME], vn286
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv286
    iretd
vv286: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn286:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn292 - $$
vn292:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv296 - $$, 0x23202, 0, 0, vn296 - $$
BITS 16
vv296: jmp 0x1F00:0
    int 0x30
BITS 32
vn296:
    BEGIN
    mov dword [ss:RESUME], vn301
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn301:
    BEGIN
    mov dword [ss:RESUME], vn307
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn307:
    BEGIN
    mov dword [ss:RESUME], vn313
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv313
    iretd
vv313: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn313:
    BEGIN
    mov dword [ss:RESUME], vn319
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv319
    iretd
vv319: call dword 0x1F000 - CODE_BASE
    int 0x30
vn319:
    BEGIN
    mov dword [ss:RESUME], vn325
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv325
    iretd
vv325: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn325:
    BEGIN
    mov dword [ss:RESUME], vn331
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv331
    iretd
vv331: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn331:
    BEGIN
    mov dword [ss:RESUME], vn337
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv337
    iretd
vv337: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn337:
    BEGIN
    mov dword [ss:RESUME], vn343
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv343
    iretd
vv343: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn343:
    BEGIN
    mov dword [ss:RESUME], vn349
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv349
    iretd
vv349: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn349:
    BEGIN
    mov dword [ss:RESUME], vn355
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv355
    iretd
vv355: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn355:
    BEGIN
    mov dword [ss:RESUME], vn361
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv361
    iretd
vv361: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn361:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn367 - $$
vn367:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, vv371 - $$, 0x23202, 0, 0, vn371 - $$
BITS 16
vv371: jmp 0x1F00:0
    int 0x30
BITS 32
vn371:
    BEGIN
    mov dword [ss:RESUME], vn376
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn376:
    BEGIN
    mov dword [ss:RESUME], vn382
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn382:
    BEGIN
    mov dword [ss:RESUME], vn388
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv388
    iretd
vv388: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn388:
    BEGIN
    mov dword [ss:RESUME], vn394
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv394
    iretd
vv394: call dword 0x1F000 - CODE_BASE
    int 0x30
vn394:
    BEGIN
    mov dword [ss:RESUME], vn400
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv400
    iretd
vv400: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn400:
    BEGIN
    mov dword [ss:RESUME], vn406
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv406
    iretd
vv406: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn406:
    BEGIN
    mov dword [ss:RESUME], vn412
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv412
    iretd
vv412: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn412:
    BEGIN
    mov dword [ss:RESUME], vn418
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv418
    iretd
vv418: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn418:
    BEGIN
    mov dword [ss:RESUME], vn424
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv424
    iretd
vv424: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn424:
    BEGIN
    mov dword [ss:RESUME], vn430
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv430
    iretd
vv430: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn430:
    BEGIN
    mov dword [ss:RESUME], vn436
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv436
    iretd
vv436: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn436:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn442 - $$
vn442:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, vv446 - $$, 0x23202, 0, 0, vn446 - $$
BITS 16
vv446: jmp 0x1F00:0
    int 0x30
BITS 32
vn446:
    BEGIN
    mov dword [ss:RESUME], vn451
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn451:
    BEGIN
    mov dword [ss:RESUME], vn457
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn457:
    BEGIN
    mov dword [ss:RESUME], vn463
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv463
    iretd
vv463: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn463:
    BEGIN
    mov dword [ss:RESUME], vn469
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv469
    iretd
vv469: call dword 0x1F000 - CODE_BASE
    int 0x30
vn469:
    BEGIN
    mov dword [ss:RESUME], vn475
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv475
    iretd
vv475: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn475:
    BEGIN
    mov dword [ss:RESUME], vn481
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv481
    iretd
vv481: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn481:
    BEGIN
    mov dword [ss:RESUME], vn487
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv487
    iretd
vv487: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn487:
    BEGIN
    mov dword [ss:RESUME], vn493
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv493
    iretd
vv493: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn493:
    BEGIN
    mov dword [ss:RESUME], vn499
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv499
    iretd
vv499: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn499:
    BEGIN
    mov dword [ss:RESUME], vn505
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv505
    iretd
vv505: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn505:
    BEGIN
    mov dword [ss:RESUME], vn511
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv511
    iretd
vv511: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn511:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn517 - $$
vn517:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv521 - $$, 0x23202, 0, 0, vn521 - $$
BITS 16
vv521: jmp 0x1F00:0
    int 0x30
BITS 32
vn521:
    BEGIN
    mov dword [ss:RESUME], vn526
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn526:
    BEGIN
    mov dword [ss:RESUME], vn532
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn532:
    BEGIN
    mov dword [ss:RESUME], vn538
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv538
    iretd
vv538: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn538:
    BEGIN
    mov dword [ss:RESUME], vn544
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv544
    iretd
vv544: call dword 0x1F000 - CODE_BASE
    int 0x30
vn544:
    BEGIN
    mov dword [ss:RESUME], vn550
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv550
    iretd
vv550: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn550:
    BEGIN
    mov dword [ss:RESUME], vn556
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv556
    iretd
vv556: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn556:
    BEGIN
    mov dword [ss:RESUME], vn562
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv562
    iretd
vv562: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn562:
    BEGIN
    mov dword [ss:RESUME], vn568
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv568
    iretd
vv568: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn568:
    BEGIN
    mov dword [ss:RESUME], vn574
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv574
    iretd
vv574: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn574:
    BEGIN
    mov dword [ss:RESUME], vn580
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv580
    iretd
vv580: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn580:
    BEGIN
    mov dword [ss:RESUME], vn586
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv586
    iretd
vv586: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn586:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn592 - $$
vn592:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, vv596 - $$, 0x23202, 0, 0, vn596 - $$
BITS 16
vv596: jmp 0x1F00:0
    int 0x30
BITS 32
vn596:
    BEGIN
    mov dword [ss:RESUME], vn601
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn601:
    BEGIN
    mov dword [ss:RESUME], vn607
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn607:
    BEGIN
    mov dword [ss:RESUME], vn613
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv613
    iretd
vv613: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn613:
    BEGIN
    mov dword [ss:RESUME], vn619
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv619
    iretd
vv619: call dword 0x1F000 - CODE_BASE
    int 0x30
vn619:
    BEGIN
    mov dword [ss:RESUME], vn625
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv625
    iretd
vv625: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn625:
    BEGIN
    mov dword [ss:RESUME], vn631
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv631
    iretd
vv631: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn631:
    BEGIN
    mov dword [ss:RESUME], vn637
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv637
    iretd
vv637: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn637:
    BEGIN
    mov dword [ss:RESUME], vn643
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv643
    iretd
vv643: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn643:
    BEGIN
    mov dword [ss:RESUME], vn649
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv649
    iretd
vv649: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn649:
    BEGIN
    mov dword [ss:RESUME], vn655
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv655
    iretd
vv655: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn655:
    BEGIN
    mov dword [ss:RESUME], vn661
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv661
    iretd
vv661: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn661:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn667 - $$
vn667:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, vv671 - $$, 0x23202, 0, 0, vn671 - $$
BITS 16
vv671: jmp 0x1F00:0
    int 0x30
BITS 32
vn671:
    BEGIN
    mov dword [ss:RESUME], vn676
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn676:
    BEGIN
    mov dword [ss:RESUME], vn682
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn682:
    BEGIN
    mov dword [ss:RESUME], vn688
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv688
    iretd
vv688: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn688:
    BEGIN
    mov dword [ss:RESUME], vn694
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv694
    iretd
vv694: call dword 0x1F000 - CODE_BASE
    int 0x30
vn694:
    BEGIN
    mov dword [ss:RESUME], vn700
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv700
    iretd
vv700: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn700:
    BEGIN
    mov dword [ss:RESUME], vn706
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv706
    iretd
vv706: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn706:
    BEGIN
    mov dword [ss:RESUME], vn712
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv712
    iretd
vv712: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn712:
    BEGIN
    mov dword [ss:RESUME], vn718
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv718
    iretd
vv718: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn718:
    BEGIN
    mov dword [ss:RESUME], vn724
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv724
    iretd
vv724: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn724:
    BEGIN
    mov dword [ss:RESUME], vn730
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv730
    iretd
vv730: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn730:
    BEGIN
    mov dword [ss:RESUME], vn736
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv736
    iretd
vv736: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn736:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn742 - $$
vn742:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv746 - $$, 0x23202, 0, 0, vn746 - $$
BITS 16
vv746: jmp 0x1F00:0
    int 0x30
BITS 32
vn746:
    BEGIN
    mov dword [ss:RESUME], vn751
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn751:
    BEGIN
    mov dword [ss:RESUME], vn757
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn757:
    BEGIN
    mov dword [ss:RESUME], vn763
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv763
    iretd
vv763: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn763:
    BEGIN
    mov dword [ss:RESUME], vn769
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv769
    iretd
vv769: call dword 0x1F000 - CODE_BASE
    int 0x30
vn769:
    BEGIN
    mov dword [ss:RESUME], vn775
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv775
    iretd
vv775: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn775:
    BEGIN
    mov dword [ss:RESUME], vn781
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv781
    iretd
vv781: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn781:
    BEGIN
    mov dword [ss:RESUME], vn787
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv787
    iretd
vv787: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn787:
    BEGIN
    mov dword [ss:RESUME], vn793
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv793
    iretd
vv793: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn793:
    BEGIN
    mov dword [ss:RESUME], vn799
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv799
    iretd
vv799: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn799:
    BEGIN
    mov dword [ss:RESUME], vn805
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv805
    iretd
vv805: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn805:
    BEGIN
    mov dword [ss:RESUME], vn811
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv811
    iretd
vv811: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn811:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn817 - $$
vn817:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, vv821 - $$, 0x23202, 0, 0, vn821 - $$
BITS 16
vv821: jmp 0x1F00:0
    int 0x30
BITS 32
vn821:
    BEGIN
    mov dword [ss:RESUME], vn826
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn826:
    BEGIN
    mov dword [ss:RESUME], vn832
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn832:
    BEGIN
    mov dword [ss:RESUME], vn838
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv838
    iretd
vv838: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn838:
    BEGIN
    mov dword [ss:RESUME], vn844
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv844
    iretd
vv844: call dword 0x1F000 - CODE_BASE
    int 0x30
vn844:
    BEGIN
    mov dword [ss:RESUME], vn850
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv850
    iretd
vv850: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn850:
    BEGIN
    mov dword [ss:RESUME], vn856
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv856
    iretd
vv856: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn856:
    BEGIN
    mov dword [ss:RESUME], vn862
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv862
    iretd
vv862: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn862:
    BEGIN
    mov dword [ss:RESUME], vn868
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv868
    iretd
vv868: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn868:
    BEGIN
    mov dword [ss:RESUME], vn874
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv874
    iretd
vv874: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn874:
    BEGIN
    mov dword [ss:RESUME], vn880
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv880
    iretd
vv880: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn880:
    BEGIN
    mov dword [ss:RESUME], vn886
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv886
    iretd
vv886: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn886:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn892 - $$
vn892:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 5
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, vv896 - $$, 0x23202, 0, 0, vn896 - $$
BITS 16
vv896: jmp 0x1F00:0
    int 0x30
BITS 32
vn896:
    BEGIN
    mov dword [ss:RESUME], vn901
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn901:
    BEGIN
    mov dword [ss:RESUME], vn907
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn907:
    BEGIN
    mov dword [ss:RESUME], vn913
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv913
    iretd
vv913: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn913:
    BEGIN
    mov dword [ss:RESUME], vn919
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv919
    iretd
vv919: call dword 0x1F000 - CODE_BASE
    int 0x30
vn919:
    BEGIN
    mov dword [ss:RESUME], vn925
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv925
    iretd
vv925: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn925:
    BEGIN
    mov dword [ss:RESUME], vn931
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv931
    iretd
vv931: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn931:
    BEGIN
    mov dword [ss:RESUME], vn937
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv937
    iretd
vv937: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn937:
    BEGIN
    mov dword [ss:RESUME], vn943
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv943
    iretd
vv943: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn943:
    BEGIN
    mov dword [ss:RESUME], vn949
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv949
    iretd
vv949: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn949:
    BEGIN
    mov dword [ss:RESUME], vn955
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv955
    iretd
vv955: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn955:
    BEGIN
    mov dword [ss:RESUME], vn961
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv961
    iretd
vv961: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn961:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn967 - $$
vn967:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv971 - $$, 0x23202, 0, 0, vn971 - $$
BITS 16
vv971: jmp 0x1F00:0
    int 0x30
BITS 32
vn971:
    BEGIN
    mov dword [ss:RESUME], vn976
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn976:
    BEGIN
    mov dword [ss:RESUME], vn982
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn982:
    BEGIN
    mov dword [ss:RESUME], vn988
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv988
    iretd
vv988: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn988:
    BEGIN
    mov dword [ss:RESUME], vn994
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv994
    iretd
vv994: call dword 0x1F000 - CODE_BASE
    int 0x30
vn994:
    BEGIN
    mov dword [ss:RESUME], vn1000
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1000
    iretd
vv1000: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn1000:
    BEGIN
    mov dword [ss:RESUME], vn1006
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1006
    iretd
vv1006: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn1006:
    BEGIN
    mov dword [ss:RESUME], vn1012
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1012
    iretd
vv1012: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn1012:
    BEGIN
    mov dword [ss:RESUME], vn1018
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1018
    iretd
vv1018: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn1018:
    BEGIN
    mov dword [ss:RESUME], vn1024
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1024
    iretd
vv1024: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn1024:
    BEGIN
    mov dword [ss:RESUME], vn1030
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1030
    iretd
vv1030: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn1030:
    BEGIN
    mov dword [ss:RESUME], vn1036
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1036
    iretd
vv1036: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn1036:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn1042 - $$
vn1042:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1046 - $$, 0x23202, 0, 0, vn1046 - $$
BITS 16
vv1046: jmp 0x1F00:0
    int 0x30
BITS 32
vn1046:
    BEGIN
    mov dword [ss:RESUME], vn1051
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn1051:
    BEGIN
    mov dword [ss:RESUME], vn1057
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn1057:
    BEGIN
    mov dword [ss:RESUME], vn1063
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1063
    iretd
vv1063: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn1063:
    BEGIN
    mov dword [ss:RESUME], vn1069
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1069
    iretd
vv1069: call dword 0x1F000 - CODE_BASE
    int 0x30
vn1069:
    BEGIN
    mov dword [ss:RESUME], vn1075
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1075
    iretd
vv1075: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn1075:
    BEGIN
    mov dword [ss:RESUME], vn1081
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1081
    iretd
vv1081: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn1081:
    BEGIN
    mov dword [ss:RESUME], vn1087
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1087
    iretd
vv1087: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn1087:
    BEGIN
    mov dword [ss:RESUME], vn1093
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1093
    iretd
vv1093: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn1093:
    BEGIN
    mov dword [ss:RESUME], vn1099
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1099
    iretd
vv1099: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn1099:
    BEGIN
    mov dword [ss:RESUME], vn1105
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1105
    iretd
vv1105: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn1105:
    BEGIN
    mov dword [ss:RESUME], vn1111
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1111
    iretd
vv1111: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn1111:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn1117 - $$
vn1117:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 0
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1121 - $$, 0x23202, 0, 0, vn1121 - $$
BITS 16
vv1121: jmp 0x1F00:0
    int 0x30
BITS 32
vn1121:
    BEGIN
    mov dword [ss:RESUME], vn1126
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn1126:
    BEGIN
    mov dword [ss:RESUME], vn1132
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn1132:
    BEGIN
    mov dword [ss:RESUME], vn1138
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1138
    iretd
vv1138: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn1138:
    BEGIN
    mov dword [ss:RESUME], vn1144
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1144
    iretd
vv1144: call dword 0x1F000 - CODE_BASE
    int 0x30
vn1144:
    BEGIN
    mov dword [ss:RESUME], vn1150
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1150
    iretd
vv1150: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn1150:
    BEGIN
    mov dword [ss:RESUME], vn1156
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1156
    iretd
vv1156: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn1156:
    BEGIN
    mov dword [ss:RESUME], vn1162
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1162
    iretd
vv1162: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn1162:
    BEGIN
    mov dword [ss:RESUME], vn1168
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1168
    iretd
vv1168: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn1168:
    BEGIN
    mov dword [ss:RESUME], vn1174
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1174
    iretd
vv1174: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn1174:
    BEGIN
    mov dword [ss:RESUME], vn1180
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1180
    iretd
vv1180: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn1180:
    BEGIN
    mov dword [ss:RESUME], vn1186
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1186
    iretd
vv1186: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn1186:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn1192 - $$
vn1192:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1196 - $$, 0x23202, 0, 0, vn1196 - $$
BITS 16
vv1196: jmp 0x1F00:0
    int 0x30
BITS 32
vn1196:
    BEGIN
    mov dword [ss:RESUME], vn1201
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn1201:
    BEGIN
    mov dword [ss:RESUME], vn1207
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn1207:
    BEGIN
    mov dword [ss:RESUME], vn1213
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1213
    iretd
vv1213: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn1213:
    BEGIN
    mov dword [ss:RESUME], vn1219
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1219
    iretd
vv1219: call dword 0x1F000 - CODE_BASE
    int 0x30
vn1219:
    BEGIN
    mov dword [ss:RESUME], vn1225
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1225
    iretd
vv1225: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn1225:
    BEGIN
    mov dword [ss:RESUME], vn1231
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1231
    iretd
vv1231: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn1231:
    BEGIN
    mov dword [ss:RESUME], vn1237
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1237
    iretd
vv1237: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn1237:
    BEGIN
    mov dword [ss:RESUME], vn1243
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1243
    iretd
vv1243: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn1243:
    BEGIN
    mov dword [ss:RESUME], vn1249
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1249
    iretd
vv1249: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn1249:
    BEGIN
    mov dword [ss:RESUME], vn1255
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1255
    iretd
vv1255: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn1255:
    BEGIN
    mov dword [ss:RESUME], vn1261
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1261
    iretd
vv1261: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn1261:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn1267 - $$
vn1267:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1271 - $$, 0x23202, 0, 0, vn1271 - $$
BITS 16
vv1271: jmp 0x1F00:0
    int 0x30
BITS 32
vn1271:
    BEGIN
    mov dword [ss:RESUME], vn1276
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn1276:
    BEGIN
    mov dword [ss:RESUME], vn1282
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn1282:
    BEGIN
    mov dword [ss:RESUME], vn1288
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1288
    iretd
vv1288: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn1288:
    BEGIN
    mov dword [ss:RESUME], vn1294
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1294
    iretd
vv1294: call dword 0x1F000 - CODE_BASE
    int 0x30
vn1294:
    BEGIN
    mov dword [ss:RESUME], vn1300
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1300
    iretd
vv1300: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn1300:
    BEGIN
    mov dword [ss:RESUME], vn1306
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1306
    iretd
vv1306: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn1306:
    BEGIN
    mov dword [ss:RESUME], vn1312
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1312
    iretd
vv1312: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn1312:
    BEGIN
    mov dword [ss:RESUME], vn1318
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1318
    iretd
vv1318: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn1318:
    BEGIN
    mov dword [ss:RESUME], vn1324
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1324
    iretd
vv1324: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn1324:
    BEGIN
    mov dword [ss:RESUME], vn1330
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1330
    iretd
vv1330: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn1330:
    BEGIN
    mov dword [ss:RESUME], vn1336
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1336
    iretd
vv1336: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn1336:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn1342 - $$
vn1342:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1346 - $$, 0x23202, 0, 0, vn1346 - $$
BITS 16
vv1346: jmp 0x1F00:0
    int 0x30
BITS 32
vn1346:
    BEGIN
    mov dword [ss:RESUME], vn1351
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn1351:
    BEGIN
    mov dword [ss:RESUME], vn1357
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn1357:
    BEGIN
    mov dword [ss:RESUME], vn1363
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1363
    iretd
vv1363: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn1363:
    BEGIN
    mov dword [ss:RESUME], vn1369
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1369
    iretd
vv1369: call dword 0x1F000 - CODE_BASE
    int 0x30
vn1369:
    BEGIN
    mov dword [ss:RESUME], vn1375
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1375
    iretd
vv1375: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn1375:
    BEGIN
    mov dword [ss:RESUME], vn1381
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1381
    iretd
vv1381: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn1381:
    BEGIN
    mov dword [ss:RESUME], vn1387
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1387
    iretd
vv1387: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn1387:
    BEGIN
    mov dword [ss:RESUME], vn1393
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1393
    iretd
vv1393: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn1393:
    BEGIN
    mov dword [ss:RESUME], vn1399
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1399
    iretd
vv1399: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn1399:
    BEGIN
    mov dword [ss:RESUME], vn1405
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1405
    iretd
vv1405: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn1405:
    BEGIN
    mov dword [ss:RESUME], vn1411
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1411
    iretd
vv1411: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn1411:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn1417 - $$
vn1417:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1421 - $$, 0x23202, 0, 0, vn1421 - $$
BITS 16
vv1421: jmp 0x1F00:0
    int 0x30
BITS 32
vn1421:
    BEGIN
    mov dword [ss:RESUME], vn1426
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn1426:
    BEGIN
    mov dword [ss:RESUME], vn1432
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn1432:
    BEGIN
    mov dword [ss:RESUME], vn1438
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1438
    iretd
vv1438: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn1438:
    BEGIN
    mov dword [ss:RESUME], vn1444
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1444
    iretd
vv1444: call dword 0x1F000 - CODE_BASE
    int 0x30
vn1444:
    BEGIN
    mov dword [ss:RESUME], vn1450
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1450
    iretd
vv1450: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn1450:
    BEGIN
    mov dword [ss:RESUME], vn1456
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1456
    iretd
vv1456: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn1456:
    BEGIN
    mov dword [ss:RESUME], vn1462
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1462
    iretd
vv1462: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn1462:
    BEGIN
    mov dword [ss:RESUME], vn1468
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1468
    iretd
vv1468: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn1468:
    BEGIN
    mov dword [ss:RESUME], vn1474
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1474
    iretd
vv1474: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn1474:
    BEGIN
    mov dword [ss:RESUME], vn1480
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1480
    iretd
vv1480: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn1480:
    BEGIN
    mov dword [ss:RESUME], vn1486
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1486
    iretd
vv1486: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn1486:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn1492 - $$
vn1492:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1496 - $$, 0x23202, 0, 0, vn1496 - $$
BITS 16
vv1496: jmp 0x1F00:0
    int 0x30
BITS 32
vn1496:
    BEGIN
    mov dword [ss:RESUME], vn1501
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    iretd
vn1501:
    BEGIN
    mov dword [ss:RESUME], vn1507
    mov esp, 0x36000
    mov eax, 0x11111111
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x1B
    push dword 0x1F000 - CODE_BASE
    retf
vn1507:
    BEGIN
    mov dword [ss:RESUME], vn1513
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1513
    iretd
vv1513: jmp dword 0x1F000 - CODE_BASE
    int 0x30
vn1513:
    BEGIN
    mov dword [ss:RESUME], vn1519
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1519
    iretd
vv1519: call dword 0x1F000 - CODE_BASE
    int 0x30
vn1519:
    BEGIN
    mov dword [ss:RESUME], vn1525
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1525
    iretd
vv1525: mov ecx, 0x1F000 - CODE_BASE
    jmp ecx
    int 0x30
vn1525:
    BEGIN
    mov dword [ss:RESUME], vn1531
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1531
    iretd
vv1531: push dword 0x1F000 - CODE_BASE
    ret
    int 0x30
vn1531:
    BEGIN
    mov dword [ss:RESUME], vn1537
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1537
    iretd
vv1537: jmp dword 0x1B:0x1F000 - CODE_BASE
    int 0x30
vn1537:
    BEGIN
    mov dword [ss:RESUME], vn1543
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1543
    iretd
vv1543: cmp eax, eax
    je near 0x1F000 - CODE_BASE
    int 0x30
vn1543:
    BEGIN
    mov dword [ss:RESUME], vn1549
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1549
    iretd
vv1549: jmp dword 0x1EFFD - CODE_BASE
    int 0x30
vn1549:
    BEGIN
    mov dword [ss:RESUME], vn1555
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1555
    iretd
vv1555: jmp dword 0x1EFFF - CODE_BASE
    int 0x30
vn1555:
    BEGIN
    mov dword [ss:RESUME], vn1561
    mov esp, 0x36000
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1561
    iretd
vv1561: jmp dword 0x1EFE0 - CODE_BASE
    int 0x30
vn1561:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, 0xF0000, 0x23202, 0, 0, vn1567 - $$
vn1567:
    BEGIN
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 4
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1571 - $$, 0x23202, 0, 0, vn1571 - $$
BITS 16
vv1571: jmp 0x1F00:0
    int 0x30
BITS 32
vn1571:
    BEGIN
    mov dword [ss:RESUME], vn1576
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1576
    iretd
vv1576: int 0x32
    int 0x30
vn1576:
    BEGIN
    mov dword [ss:RESUME], vn1583
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1583
    iretd
vv1583: call 0xA3:0
    int 0x30
vn1583:
    BEGIN
    mov dword [ss:RESUME], vn1590
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1590
    iretd
vv1590: int 0x32
    int 0x30
vn1590:
    BEGIN
    mov dword [ss:RESUME], vn1597
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1597
    iretd
vv1597: call 0xA3:0
    int 0x30
vn1597:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1604 - $$, 0x23202, 0, 0, vn1604 - $$
BITS 16
vv1604: int 0x32
    int 0x30
BITS 32
vn1604:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1609 - $$, 0x23202, 0, 0, vn1609 - $$
BITS 16
vv1609: int 0x32
    int 0x30
BITS 32
vn1609:
    BEGIN
    mov dword [ss:RESUME], vn1614
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1614: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1614
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1614:
    BEGIN
    mov dword [ss:RESUME], vn1621
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1621: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1621
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1621:
    BEGIN
    mov dword [ss:RESUME], vn1628
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1628: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf1628
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1628:
    BEGIN
    mov dword [ss:RESUME], vn1635
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1635: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf1635
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1635:
    BEGIN
    mov dword [ss:RESUME], vn1642
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1642
    iretd
vv1642: int 0x32
    int 0x30
vn1642:
    BEGIN
    mov dword [ss:RESUME], vn1649
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1649
    iretd
vv1649: call 0xA3:0
    int 0x30
vn1649:
    BEGIN
    mov dword [ss:RESUME], vn1656
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1656
    iretd
vv1656: int 0x32
    int 0x30
vn1656:
    BEGIN
    mov dword [ss:RESUME], vn1663
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1663
    iretd
vv1663: call 0xA3:0
    int 0x30
vn1663:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, vv1670 - $$, 0x23202, 0, 0, vn1670 - $$
BITS 16
vv1670: int 0x32
    int 0x30
BITS 32
vn1670:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, vv1675 - $$, 0x23202, 0, 0, vn1675 - $$
BITS 16
vv1675: int 0x32
    int 0x30
BITS 32
vn1675:
    BEGIN
    mov dword [ss:RESUME], vn1680
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1680: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1680
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1680:
    BEGIN
    mov dword [ss:RESUME], vn1687
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1687: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1687
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1687:
    BEGIN
    mov dword [ss:RESUME], vn1694
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1694: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf1694
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1694:
    BEGIN
    mov dword [ss:RESUME], vn1701
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1701: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf1701
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1701:
    BEGIN
    mov dword [ss:RESUME], vn1708
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1708
    iretd
vv1708: int 0x32
    int 0x30
vn1708:
    BEGIN
    mov dword [ss:RESUME], vn1715
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1715
    iretd
vv1715: call 0xA3:0
    int 0x30
vn1715:
    BEGIN
    mov dword [ss:RESUME], vn1722
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1722
    iretd
vv1722: int 0x32
    int 0x30
vn1722:
    BEGIN
    mov dword [ss:RESUME], vn1729
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1729
    iretd
vv1729: call 0xA3:0
    int 0x30
vn1729:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, vv1736 - $$, 0x23202, 0, 0, vn1736 - $$
BITS 16
vv1736: int 0x32
    int 0x30
BITS 32
vn1736:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, vv1741 - $$, 0x23202, 0, 0, vn1741 - $$
BITS 16
vv1741: int 0x32
    int 0x30
BITS 32
vn1741:
    BEGIN
    mov dword [ss:RESUME], vn1746
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1746: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1746
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1746:
    BEGIN
    mov dword [ss:RESUME], vn1753
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1753: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1753
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1753:
    BEGIN
    mov dword [ss:RESUME], vn1760
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1760: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf1760
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1760:
    BEGIN
    mov dword [ss:RESUME], vn1767
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1767: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf1767
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 7
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1767:
    BEGIN
    mov dword [ss:RESUME], vn1774
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1774
    iretd
vv1774: int 0x32
    int 0x30
vn1774:
    BEGIN
    mov dword [ss:RESUME], vn1781
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1781
    iretd
vv1781: call 0xA3:0
    int 0x30
vn1781:
    BEGIN
    mov dword [ss:RESUME], vn1788
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1788
    iretd
vv1788: int 0x32
    int 0x30
vn1788:
    BEGIN
    mov dword [ss:RESUME], vn1795
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1795
    iretd
vv1795: call 0xA3:0
    int 0x30
vn1795:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1802 - $$, 0x23202, 0, 0, vn1802 - $$
BITS 16
vv1802: int 0x32
    int 0x30
BITS 32
vn1802:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv1807 - $$, 0x23202, 0, 0, vn1807 - $$
BITS 16
vv1807: int 0x32
    int 0x30
BITS 32
vn1807:
    BEGIN
    mov dword [ss:RESUME], vn1812
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1812: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1812
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1812:
    BEGIN
    mov dword [ss:RESUME], vn1819
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1819: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1819
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1819:
    BEGIN
    mov dword [ss:RESUME], vn1826
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1826: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf1826
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1826:
    BEGIN
    mov dword [ss:RESUME], vn1833
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1833: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf1833
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1833:
    BEGIN
    mov dword [ss:RESUME], vn1840
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1840
    iretd
vv1840: int 0x32
    int 0x30
vn1840:
    BEGIN
    mov dword [ss:RESUME], vn1847
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1847
    iretd
vv1847: call 0xA3:0
    int 0x30
vn1847:
    BEGIN
    mov dword [ss:RESUME], vn1854
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1854
    iretd
vv1854: int 0x32
    int 0x30
vn1854:
    BEGIN
    mov dword [ss:RESUME], vn1861
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1861
    iretd
vv1861: call 0xA3:0
    int 0x30
vn1861:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, vv1868 - $$, 0x23202, 0, 0, vn1868 - $$
BITS 16
vv1868: int 0x32
    int 0x30
BITS 32
vn1868:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, vv1873 - $$, 0x23202, 0, 0, vn1873 - $$
BITS 16
vv1873: int 0x32
    int 0x30
BITS 32
vn1873:
    BEGIN
    mov dword [ss:RESUME], vn1878
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1878: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1878
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1878:
    BEGIN
    mov dword [ss:RESUME], vn1885
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1885: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1885
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1885:
    BEGIN
    mov dword [ss:RESUME], vn1892
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1892: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf1892
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1892:
    BEGIN
    mov dword [ss:RESUME], vn1899
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1899: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf1899
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1899:
    BEGIN
    mov dword [ss:RESUME], vn1906
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1906
    iretd
vv1906: int 0x32
    int 0x30
vn1906:
    BEGIN
    mov dword [ss:RESUME], vn1913
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1913
    iretd
vv1913: call 0xA3:0
    int 0x30
vn1913:
    BEGIN
    mov dword [ss:RESUME], vn1920
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1920
    iretd
vv1920: int 0x32
    int 0x30
vn1920:
    BEGIN
    mov dword [ss:RESUME], vn1927
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1927
    iretd
vv1927: call 0xA3:0
    int 0x30
vn1927:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, vv1934 - $$, 0x23202, 0, 0, vn1934 - $$
BITS 16
vv1934: int 0x32
    int 0x30
BITS 32
vn1934:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, vv1939 - $$, 0x23202, 0, 0, vn1939 - $$
BITS 16
vv1939: int 0x32
    int 0x30
BITS 32
vn1939:
    BEGIN
    mov dword [ss:RESUME], vn1944
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1944: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1944
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1944:
    BEGIN
    mov dword [ss:RESUME], vn1951
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1951: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf1951
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1951:
    BEGIN
    mov dword [ss:RESUME], vn1958
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1958: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf1958
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1958:
    BEGIN
    mov dword [ss:RESUME], vn1965
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf1965: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf1965
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 3
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn1965:
    BEGIN
    mov dword [ss:RESUME], vn1972
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1972
    iretd
vv1972: int 0x32
    int 0x30
vn1972:
    BEGIN
    mov dword [ss:RESUME], vn1979
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1979
    iretd
vv1979: call 0xA3:0
    int 0x30
vn1979:
    BEGIN
    mov dword [ss:RESUME], vn1986
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1986
    iretd
vv1986: int 0x32
    int 0x30
vn1986:
    BEGIN
    mov dword [ss:RESUME], vn1993
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv1993
    iretd
vv1993: call 0xA3:0
    int 0x30
vn1993:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv2000 - $$, 0x23202, 0, 0, vn2000 - $$
BITS 16
vv2000: int 0x32
    int 0x30
BITS 32
vn2000:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv2005 - $$, 0x23202, 0, 0, vn2005 - $$
BITS 16
vv2005: int 0x32
    int 0x30
BITS 32
vn2005:
    BEGIN
    mov dword [ss:RESUME], vn2010
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2010: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2010
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2010:
    BEGIN
    mov dword [ss:RESUME], vn2017
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2017: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2017
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2017:
    BEGIN
    mov dword [ss:RESUME], vn2024
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2024: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf2024
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2024:
    BEGIN
    mov dword [ss:RESUME], vn2031
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2031: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf2031
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2031:
    BEGIN
    mov dword [ss:RESUME], vn2038
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2038
    iretd
vv2038: int 0x32
    int 0x30
vn2038:
    BEGIN
    mov dword [ss:RESUME], vn2045
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2045
    iretd
vv2045: call 0xA3:0
    int 0x30
vn2045:
    BEGIN
    mov dword [ss:RESUME], vn2052
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2052
    iretd
vv2052: int 0x32
    int 0x30
vn2052:
    BEGIN
    mov dword [ss:RESUME], vn2059
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2059
    iretd
vv2059: call 0xA3:0
    int 0x30
vn2059:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, vv2066 - $$, 0x23202, 0, 0, vn2066 - $$
BITS 16
vv2066: int 0x32
    int 0x30
BITS 32
vn2066:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    call near vrun
    dw 0x10
    dd 0x36000, vv2071 - $$, 0x23202, 0, 0, vn2071 - $$
BITS 16
vv2071: int 0x32
    int 0x30
BITS 32
vn2071:
    BEGIN
    mov dword [ss:RESUME], vn2076
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2076: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2076
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2076:
    BEGIN
    mov dword [ss:RESUME], vn2083
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2083: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2083
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2083:
    BEGIN
    mov dword [ss:RESUME], vn2090
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2090: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf2090
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2090:
    BEGIN
    mov dword [ss:RESUME], vn2097
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2097: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf2097
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [0x1F000]
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2097:
    BEGIN
    mov dword [ss:RESUME], vn2104
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2104
    iretd
vv2104: int 0x32
    int 0x30
vn2104:
    BEGIN
    mov dword [ss:RESUME], vn2111
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2111
    iretd
vv2111: call 0xA3:0
    int 0x30
vn2111:
    BEGIN
    mov dword [ss:RESUME], vn2118
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2118
    iretd
vv2118: int 0x32
    int 0x30
vn2118:
    BEGIN
    mov dword [ss:RESUME], vn2125
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2125
    iretd
vv2125: call 0xA3:0
    int 0x30
vn2125:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, vv2132 - $$, 0x23202, 0, 0, vn2132 - $$
BITS 16
vv2132: int 0x32
    int 0x30
BITS 32
vn2132:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    call near vrun
    dw 0x10
    dd 0x36000, vv2137 - $$, 0x23202, 0, 0, vn2137 - $$
BITS 16
vv2137: int 0x32
    int 0x30
BITS 32
vn2137:
    BEGIN
    mov dword [ss:RESUME], vn2142
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2142: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2142
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2142:
    BEGIN
    mov dword [ss:RESUME], vn2149
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2149: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2149
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2149:
    BEGIN
    mov dword [ss:RESUME], vn2156
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2156: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf2156
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2156:
    BEGIN
    mov dword [ss:RESUME], vn2163
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2163: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf2163
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 1
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call dword 0x1F020 - CODE_BASE
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2163:
    BEGIN
    mov dword [ss:RESUME], vn2170
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2170
    iretd
vv2170: int 0x32
    int 0x30
vn2170:
    BEGIN
    mov dword [ss:RESUME], vn2177
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2177
    iretd
vv2177: call 0xA3:0
    int 0x30
vn2177:
    BEGIN
    mov dword [ss:RESUME], vn2184
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2184
    iretd
vv2184: int 0x32
    int 0x30
vn2184:
    BEGIN
    mov dword [ss:RESUME], vn2191
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2191
    iretd
vv2191: call 0xA3:0
    int 0x30
vn2191:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv2198 - $$, 0x23202, 0, 0, vn2198 - $$
BITS 16
vv2198: int 0x32
    int 0x30
BITS 32
vn2198:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv2203 - $$, 0x23202, 0, 0, vn2203 - $$
BITS 16
vv2203: int 0x32
    int 0x30
BITS 32
vn2203:
    BEGIN
    mov dword [ss:RESUME], vn2208
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2208: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2208
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2208:
    BEGIN
    mov dword [ss:RESUME], vn2215
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2215: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2215
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2215:
    BEGIN
    mov dword [ss:RESUME], vn2222
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2222: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf2222
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2222:
    BEGIN
    mov dword [ss:RESUME], vn2229
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2229: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf2229
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2229:
    BEGIN
    mov dword [ss:RESUME], vn2236
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2236
    iretd
vv2236: int 0x32
    int 0x30
vn2236:
    BEGIN
    mov dword [ss:RESUME], vn2243
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2243
    iretd
vv2243: call 0xA3:0
    int 0x30
vn2243:
    BEGIN
    mov dword [ss:RESUME], vn2250
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2250
    iretd
vv2250: int 0x32
    int 0x30
vn2250:
    BEGIN
    mov dword [ss:RESUME], vn2257
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2257
    iretd
vv2257: call 0xA3:0
    int 0x30
vn2257:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv2264 - $$, 0x23202, 0, 0, vn2264 - $$
BITS 16
vv2264: int 0x32
    int 0x30
BITS 32
vn2264:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv2269 - $$, 0x23202, 0, 0, vn2269 - $$
BITS 16
vv2269: int 0x32
    int 0x30
BITS 32
vn2269:
    BEGIN
    mov dword [ss:RESUME], vn2274
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2274: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2274
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2274:
    BEGIN
    mov dword [ss:RESUME], vn2281
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2281: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2281
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2281:
    BEGIN
    mov dword [ss:RESUME], vn2288
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2288: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf2288
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2288:
    BEGIN
    mov dword [ss:RESUME], vn2295
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2295: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf2295
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2295:
    BEGIN
    mov dword [ss:RESUME], vn2302
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2302
    iretd
vv2302: int 0x32
    int 0x30
vn2302:
    BEGIN
    mov dword [ss:RESUME], vn2309
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2309
    iretd
vv2309: call 0xA3:0
    int 0x30
vn2309:
    BEGIN
    mov dword [ss:RESUME], vn2316
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2316
    iretd
vv2316: int 0x32
    int 0x30
vn2316:
    BEGIN
    mov dword [ss:RESUME], vn2323
    mov esp, 0x36000
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 68
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 68
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11111111
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword vv2323
    iretd
vv2323: call 0xA3:0
    int 0x30
vn2323:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 0
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 0
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv2330 - $$, 0x23202, 0, 0, vn2330 - $$
BITS 16
vv2330: int 0x32
    int 0x30
BITS 32
vn2330:
    BEGIN
    mov dword [0x27000 + 0x32 * 8], 0x0008F000 + 64
    mov dword [0x27000 + 0x32 * 8 + 4], 0x0000EE00
    mov dword [0x24000 + 0xA0], 0x0008F000 + 64
    mov dword [0x24000 + 0xA0 + 4], 0x0000EC00
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    call near vrun
    dw 0x10
    dd 0x36000, vv2335 - $$, 0x23202, 0, 0, vn2335 - $$
BITS 16
vv2335: int 0x32
    int 0x30
BITS 32
vn2335:
    BEGIN
    mov dword [ss:RESUME], vn2340
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2340: mov dword [edi], 0xC08EC08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2340
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2340:
    BEGIN
    mov dword [ss:RESUME], vn2347
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2347: mov dword [edi], 0x9090C08E
    add edi, 4
    cmp edi, 0x1F000
    jne vf2347
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2347:
    BEGIN
    mov dword [ss:RESUME], vn2354
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2354: mov dword [edi], 0xC0020F66
    add edi, 4
    cmp edi, 0x1F000
    jne vf2354
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2354:
    BEGIN
    mov dword [ss:RESUME], vn2361
    mov esp, 0x36000
    mov dword [0x34FFC], 0x23
    mov dword [0x35000], 0x23
    mov dword [0x35004], 0x23
    mov edi, 0x1EFC0
vf2361: mov dword [edi], 0x061F0607
    add edi, 4
    cmp edi, 0x1F000
    jne vf2361
    mov edi, PTAB + (0x1F000 >> 12) * 4
    mov [PGA], edi
    mov eax, [edi]
    mov [PGV], eax
    and eax, 0xFFFFF000
    or eax, 2
    mov [edi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x23
    push dword 0x23
    push dword 0x35000
    push dword 0x3202
    push dword 0x1B
    push dword 0x1EFC0 - CODE_BASE
    iretd
vn2361:

    mov al, 1
    out STATUS_PORT, al
    hlt
