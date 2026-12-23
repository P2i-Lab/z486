; p2i_rmwfb: random read-modify-writes, in the caches and not, across lines and pages, on the video memory, LOCK (rmwfb). The words demanded are a
; real Intel processor's (i5, /dev/kvm).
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
; rv3_rmw.inc: random read-modify-writes, seed 7301 (made by pm47/rev/R3/mkrmw.py)
    jmp near body
hsh:                                        ; EDI = from, ECX = double words, EDX = the sum so far
.l: rol edx, 5
    add edx, [edi]
    add edi, 4
    dec ecx
    jnz .l
    ret
db1:                                        ; the single step's trap: the flags in the frame and the place, into a sum
    push eax
    mov eax, [ss:0x2C800]
    rol eax, 3
    add eax, [esp + 4]
    xor eax, [esp + 12]
    and dword [ss:0x2C804], 0xFFFFFFFF
    inc dword [ss:0x2C804]
    mov [ss:0x2C800], eax
    pop eax
    iretd
align 4
ifd: dw 0x40 * 8 - 1
    dd 0x2D000
body:
    mov dword [0x1280], 0xA0003             ; the pages A0000h and A1000h
    mov dword [0x1284], 0xA1003
    mov eax, cr3
    mov cr3, eax
    mov edi, 0x40000
    mov eax, 0x13579BDF
.i: mov [edi], eax
    add eax, 0x9E3779B9
    rol eax, 7
    add edi, 4
    cmp edi, 0x58000
    jb .i
    mov edi, 0xA0000
.v: mov [edi], eax
    add eax, 0x9E3779B9
    rol eax, 7
    add edi, 4
    cmp edi, 0xA2000
    jb .v
    mov edi, 0x24000
.w: mov [edi], eax
    add eax, 0x9E3779B9
    rol eax, 7
    add edi, 4
    cmp edi, 0x24200
    jb .w
    mov esi, CODE_BASE + idt                ; the interrupt table, copied, with vector 1
    mov edi, 0x2D000
    mov ecx, 0x31 * 2
    cld
    rep movsd
    mov eax, db1
    mov [0x2D008], ax
    mov word [0x2D00A], 8
    mov word [0x2D00C], 0x8E00
    shr eax, 16
    mov [0x2D00E], ax
    lidt [cs:ifd]
    mov dword [0x2C800], 0
    fninit
    BEGIN
cs0:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x3B9C5029
    mov ebx, 0x7EF8205A
    mov ecx, 0x3FFC9960
    mov edx, 0xFCE4F1B0
    push dword 0x8C7
    popfd
    add dl, [esi + 53]
    push ecx
    adc byte [esi + 28], 1
    pop ebx
    mov [esi + 44], dh
    lock sbb [ebp + 26], bh
    lea eax, [eax + eax]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs1:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xDA10482A
    mov ebx, 0xC5C0A6DA
    mov ecx, 0xAAA6CE90
    mov edx, 0x05FD9057
    push dword 0x857
    popfd
    sub eax, [0x40008]
    adc byte [0x4002C], 1
    fild dword [esi + 36]
    push edx
    or [ebp + 5], dx
    pop ebx
    fmul st0
    fistp dword [ebp + 52]
    add dword [ebp + 52], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x40008
    mov ecx, 2
    call hsh
    mov edi, 0x4002C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs2:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xA8BBAC37
    mov ebx, 0xA18B0F0A
    mov ecx, 0xA942D023
    mov edx, 0x9E572253
    push dword 0x813
    popfd
    fild dword [0x40048]
    adc byte [0x40063], 1
    fistp dword [esi + 28]
    add dword [esi + 28], ebx
    adc dword [esi + 35], 85
    inc eax
    mov [esi + 17], ch
    lock adc [0x4008B], eax
    sub [0x400AD], eax
    and [ebp + 41], bl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x40048
    mov ecx, 2
    call hsh
    mov edi, 0x40060
    mov ecx, 2
    call hsh
    mov edi, 0x40088
    mov ecx, 2
    call hsh
    mov edi, 0x400AC
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs3:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x27123359
    mov ebx, 0xD5A9532E
    mov ecx, 0x1F7A5E12
    mov edx, 0x67BC81C8
    push dword 0x897
    popfd
    push ebx
    xor bx, [ebp + 4]
    pop eax
    mov [ebp + 47], ax
    rcl ecx, 1
    adc ecx, ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs4:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xE3CC1C58
    mov ebx, 0x16DE9B70
    mov ecx, 0xD3055FC5
    mov edx, 0x9AE161FD
    push dword 0x86
    popfd
    dec dword [esi + 28]
    push eax
    or [esi + 18], cx
    pop ebx
    neg byte [0x400CD]
    mov [ebp + 15], dl
    jbe .k220
    inc ebx
.k220:
    jbe .k223
    or word [ebp + 51], 85
.k223:
    invlpg [ebp + 29]
    lock inc dword [ebp + 29]
    fild dword [ebp + 12]
    adc dword [esi + 51], 1
    fistp dword [0x400E0]
    add dword [0x400E0], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x400CC
    mov ecx, 2
    call hsh
    mov edi, 0x400E0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs5:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x6E3553F1
    mov ebx, 0x998B669F
    mov ecx, 0xABBC4D1C
    mov edx, 0x32DAF763
    push dword 0x82
    popfd
    sub ax, [ebp + 43]
    mov [esi + 0], dx
    mov [esi + 41], dl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs6:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x7CEE0538
    mov ebx, 0xB17E67CC
    mov ecx, 0x19DA8E20
    mov edx, 0x6AB9B305
    push dword 0x3
    popfd
    and [esi + 56], edx
    jbe .k317
    neg byte [0x40108]
.k317:
    mov [0x4012E], dx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x40108
    mov ecx, 2
    call hsh
    mov edi, 0x4012C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs7:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x87F3A928
    mov ebx, 0xA4805AEB
    mov ecx, 0x58FEB8E9
    mov edx, 0x98FF72FF
    push dword 0xD7
    popfd
    mov [esi + 16], edx
    mov [ebp + 38], eax
    adc [0x40140], bh
    adc [ebp + 24], dx
    or [0x4016C], eax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x40140
    mov ecx, 2
    call hsh
    mov edi, 0x4016C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs8:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x79317830
    mov ebx, 0x374C6052
    mov ecx, 0x17367167
    mov edx, 0x61081D2B
    push dword 0x16
    popfd
    adc byte [esi + 58], -1
    mov [ebp + 50], dx
    sbb [0x4018C], ah
    inc word [esi + 26]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4018C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs9:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x5C80C707
    mov ebx, 0x7E27ACAE
    mov ecx, 0x84C40EF7
    mov edx, 0xD49772D8
    push dword 0xC3
    popfd
    lock inc word [0x401A5]
    neg dword [0x401C9]
    push eax
    mov [esi + 51], al
    pop edx
    and [esi + 47], edx
    fild dword [esi + 4]
    add edx, ebx
    fmul st0
    fistp dword [ebp + 36]
    add [0x401EC], ax
    adc [ebp + 20], bx
    inc word [ebp + 58]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x401A4
    mov ecx, 2
    call hsh
    mov edi, 0x401C8
    mov ecx, 2
    call hsh
    mov edi, 0x401EC
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs10:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x46FDF220
    mov ebx, 0x6767437A
    mov ecx, 0xCC9C8E15
    mov edx, 0x22A194BE
    push dword 0x17
    popfd
    xor dx, [ebp + 48]
    push ecx
    xor dword [esi + 46], 5
    pop ecx
    and word [0x40202], -1
    push edx
    push ecx
    xor al, [0x4022F]
    pop ebx
    pop edx
    neg dword [ebp + 40]
    not word [esi + 6]
    sbb word [esi + 53], -1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x40200
    mov ecx, 2
    call hsh
    mov edi, 0x4022C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs11:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xC1BB2AC3
    mov ebx, 0xAEBB1C2F
    mov ecx, 0xB70E7220
    mov edx, 0x1A9CA5EA
    push dword 0x46
    popfd
    rcl ecx, 1
    mov [esi + 52], ax
    mov [0x4024F], al
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4024C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs12:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x256C9049
    mov ebx, 0x92A2F016
    mov ecx, 0x36150DC6
    mov edx, 0x5831B1B9
    push dword 0x8D6
    popfd
    adc word [esi + 50], 3520
    or word [0x4026C], 1
    xor byte [0x40287], -1
    xor [ebp + 45], bx
    mov [0x402AB], bh
    lea edx, [edx + edx]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4026C
    mov ecx, 2
    call hsh
    mov edi, 0x40284
    mov ecx, 2
    call hsh
    mov edi, 0x402A8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs13:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xC10870F2
    mov ebx, 0x0B62D263
    mov ecx, 0xB6989082
    mov edx, 0x8B07D5A1
    push dword 0xC7
    popfd
    adc [0x402C6], cx
    sub dword [esi + 50], 20025
    mov [ebp + 4], ebx
    cmp ebx, [0x402EC]
    add [0x40306], bh
    sbb [0x40FF8], ebx
    adc ebx, eax
    sub [esi + 24], edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x402C4
    mov ecx, 2
    call hsh
    mov edi, 0x402EC
    mov ecx, 2
    call hsh
    mov edi, 0x40304
    mov ecx, 2
    call hsh
    mov edi, 0x40FF8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs14:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x528DBA82
    mov ebx, 0xED1A79BF
    mov ecx, 0xD46AF91E
    mov edx, 0xCD73692E
    push dword 0x856
    popfd
    adc [0x41013], ax
    lock sbb byte [0x41035], -1
    adc ecx, eax
    lea ebx, [edx + edx]
    or [ebp + 8], edx
    adc [0x41058], edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x41010
    mov ecx, 2
    call hsh
    mov edi, 0x41034
    mov ecx, 2
    call hsh
    mov edi, 0x41058
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs15:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x542464BC
    mov ebx, 0x00D5237A
    mov ecx, 0xFAEA9D0E
    mov edx, 0x5F469DC7
    push dword 0x2
    popfd
    mov [0x4107E], ecx
    or dword [ebp + 35], 689
    dec word [0x41090]
    not word [esi + 54]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4107C
    mov ecx, 2
    call hsh
    mov edi, 0x41090
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs16:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x95B21037
    mov ebx, 0x60705157
    mov ecx, 0x6C965123
    mov edx, 0x534EC0B6
    push dword 0x2
    popfd
    rcl edx, 1
    neg byte [0x41FF2]
    lock and dword [0x4201C], 5
    rcl edx, 1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x41FF0
    mov ecx, 2
    call hsh
    mov edi, 0x4201C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs17:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x5AF91DC1
    mov ebx, 0x0B8EF853
    mov ecx, 0xC8CB6A9C
    mov edx, 0xC7396B0D
    push dword 0x16
    popfd
    xor byte [0x4203F], 1
    add ebx, [esi + 28]
    dec dword [0x42050]
    inc ecx
    adc bx, [ebp + 56]
    cmp ebx, [esi + 40]
    dec word [esi + 56]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4203C
    mov ecx, 2
    call hsh
    mov edi, 0x42050
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs18:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x3499A537
    mov ebx, 0x31EBB2DB
    mov ecx, 0x76CDE8EE
    mov edx, 0xD8000D4C
    push dword 0x806
    popfd
    xor [0x42076], bh
    or byte [0x42099], 5
    adc ebx, [esi + 20]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x42074
    mov ecx, 2
    call hsh
    mov edi, 0x42098
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs19:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x4CDF8643
    mov ebx, 0x91290ACB
    mov ecx, 0x7B08C996
    mov edx, 0x16B12440
    push dword 0x17
    popfd
    rcl eax, 1
    adc dword [0x420B8], 5
    dec byte [0x420D2]
    setc bl
    and word [0x420F9], 5
    fild dword [0x42FF8]
    push ebx
    invlpg [ebp + 24]
    dec dword [ebp + 24]
    pop eax
    fmul st0
    fistp dword [esi + 32]
    add dword [esi + 32], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x420B8
    mov ecx, 2
    call hsh
    mov edi, 0x420D0
    mov ecx, 2
    call hsh
    mov edi, 0x420F8
    mov ecx, 2
    call hsh
    mov edi, 0x42FF8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs20:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x98FFBD12
    mov ebx, 0xD1ACBA30
    mov ecx, 0xE5746F70
    mov edx, 0x0B790DC0
    push dword 0x896
    popfd
    push ecx
    sbb edx, 3
    pop eax
    lea ebx, [ebx + eax]
    fild dword [0x4301C]
    rcl ecx, 1
    fistp dword [0x43036]
    add dword [0x43036], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4301C
    mov ecx, 2
    call hsh
    mov edi, 0x43034
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs21:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xB534DE23
    mov ebx, 0x264AA910
    mov ecx, 0x38119B6D
    mov edx, 0xE34BFA77
    push dword 0x16
    popfd
    not dword [0x43050]
    mov bx, [esi + 20]
    lock dec byte [0x43FF6]
    lea edx, [eax + eax]
    sub dx, [0x4401B]
    fild dword [0x44030]
    invlpg [ebp + 3]
    lock add [ebp + 3], bh
    fistp dword [0x4405C]
    add dword [0x4405C], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x43050
    mov ecx, 2
    call hsh
    mov edi, 0x43FF4
    mov ecx, 2
    call hsh
    mov edi, 0x44018
    mov ecx, 2
    call hsh
    mov edi, 0x44030
    mov ecx, 2
    call hsh
    mov edi, 0x4405C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs22:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x189FD547
    mov ebx, 0x846DACEA
    mov ecx, 0x557E649C
    mov edx, 0xFB2AC07A
    push dword 0x846
    popfd
    fild dword [ebp + 8]
    not word [ebp + 34]
    fistp dword [0x44076]
    add dword [0x44076], ebx
    adc [esi + 42], bx
    xor word [0x44094], 85
    add ecx, ecx
    add dword [0x440B4], -1
    mov ah, [ebp + 57]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x44074
    mov ecx, 2
    call hsh
    mov edi, 0x44094
    mov ecx, 2
    call hsh
    mov edi, 0x440B4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs23:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x8D5CDCE9
    mov ebx, 0x8E224C40
    mov ecx, 0x99E4EBE0
    mov edx, 0x5A174B50
    push dword 0x803
    popfd
    lea eax, [eax + ebx]
    add [0x440D6], dx
    not byte [ebp + 53]
    dec dword [0x440F4]
    add [0x44FF6], ax
    cmp ah, [ebp + 56]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x440D4
    mov ecx, 2
    call hsh
    mov edi, 0x440F4
    mov ecx, 2
    call hsh
    mov edi, 0x44FF4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs24:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x4075399F
    mov ebx, 0xB9CF5F7E
    mov ecx, 0xADA66578
    mov edx, 0x5AA6E699
    push dword 0x57
    popfd
    rcl edx, 1
    lock add [0x4501A], bx
    lock or dword [ebp + 6], 16855
    add ch, [esi + 9]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x45018
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs25:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x59CC4269
    mov ebx, 0xC081E6B0
    mov ecx, 0x49DCD445
    mov edx, 0x4F52D831
    push dword 0xD7
    popfd
    mov ebx, [0x4503B]
    jnz .k1304
    sbb [esi + 47], ebx
.k1304:
    adc eax, eax
    add eax, eax
    adc [0x4505A], ax
    invlpg [esi + 39]
    adc [esi + 39], ecx
    cmp al, [esi + 59]
    sbb eax, 3
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x45038
    mov ecx, 2
    call hsh
    mov edi, 0x45058
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs26:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x5AE82691
    mov ebx, 0x852661DE
    mov ecx, 0x5AD9B01A
    mov edx, 0x62286455
    push dword 0x42
    popfd
    add bh, [esi + 38]
    invlpg [0x45074]
    lock or [0x45074], ebx
    fild dword [esi + 36]
    or byte [ebp + 40], 71
    fistp dword [0x45098]
    mov bx, [esi + 17]
    adc ax, [esi + 50]
    or [0x450B6], cx
    mov [esi + 10], dx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x45074
    mov ecx, 2
    call hsh
    mov edi, 0x45098
    mov ecx, 2
    call hsh
    mov edi, 0x450B4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs27:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x5485CAF1
    mov ebx, 0x2AFA5D14
    mov ecx, 0xFDBEFCCC
    mov edx, 0xEF89E788
    push dword 0x846
    popfd
    setc al
    or dword [0x450D8], 5
    or [esi + 28], edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x450D8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs28:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE35C98EA
    mov ebx, 0x2A18FD23
    mov ecx, 0x81BA874F
    mov edx, 0xEF3430F2
    push dword 0x6
    popfd
    neg word [esi + 50]
    neg dword [0x450F0]
    lock and [esi + 52], ebx
    mov bx, [esi + 19]
    xor [0x45117], ebx
    lock not byte [esi + 59]
    and [ebp + 46], bx
    invlpg [esi + 12]
    add [esi + 12], dh
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x450F0
    mov ecx, 2
    call hsh
    mov edi, 0x45114
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs29:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x6D82542D
    mov ebx, 0x3F820A22
    mov ecx, 0x55F308B0
    mov edx, 0x2CEDC4E8
    push dword 0x842
    popfd
    setc cl
    mov [ebp + 7], edx
    lea ebx, [ecx + eax]
    cmp al, [ebp + 47]
    push eax
    setc cl
    pop ebx
    or [esi + 7], eax
    neg dword [0x45138]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x45138
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs30:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x479D5D11
    mov ebx, 0x3041CEF4
    mov ecx, 0x17BCE419
    mov edx, 0x573F0EEA
    push dword 0x812
    popfd
    invlpg [esi + 20]
    dec word [esi + 20]
    mov [0x4515A], eax
    mov [esi + 28], bx
    sbb [esi + 20], ax
    rcl ecx, 1
    adc [0x45177], bl
    adc dword [0x4519D], 85
    xor [0x451B4], eax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x45158
    mov ecx, 2
    call hsh
    mov edi, 0x45174
    mov ecx, 2
    call hsh
    mov edi, 0x4519C
    mov ecx, 2
    call hsh
    mov edi, 0x451B4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs31:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xD9F9D4CA
    mov ebx, 0xB98DE936
    mov ecx, 0x5300FF62
    mov edx, 0x62F853C1
    push dword 0x847
    popfd
    inc dword [esi + 47]
    add [ebp + 28], edx
    not byte [esi + 35]
    mov [0x451D3], dh
    mov ah, [esi + 40]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x451D0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs32:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x9492D8AD
    mov ebx, 0xC1C440CB
    mov ecx, 0x31DF8DF1
    mov edx, 0x81850FB4
    push dword 0x802
    popfd
    cmp bx, [ebp + 50]
    inc eax
    sub [0x451F3], dl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x451F0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs33:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xF5330FD6
    mov ebx, 0xC5352B50
    mov ecx, 0x568A947A
    mov edx, 0xC37A3D31
    push dword 0x812
    popfd
    or byte [0x4521F], -1
    mov [ebp + 38], dx
    mov [ebp + 16], cx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4521C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs34:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x6C4A13B3
    mov ebx, 0xC2402A81
    mov ecx, 0x96EC824E
    mov edx, 0x06833116
    push dword 0x803
    popfd
    lock sub [0x4523D], bl
    and [esi + 16], ax
    mov [0x45259], al
    sub word [ebp + 55], 32051
    xor [esi + 38], bx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4523C
    mov ecx, 2
    call hsh
    mov edi, 0x45258
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs35:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x07B1271B
    mov ebx, 0xEA580B47
    mov ecx, 0x6DCDED79
    mov edx, 0xB83EF09D
    push dword 0x8C2
    popfd
    jbe .k1799
    or word [ebp + 26], -1
.k1799:
    lea eax, [eax + edx]
    inc byte [esi + 19]
    or [esi + 59], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs36:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xDE9E712C
    mov ebx, 0x884B9F3A
    mov ecx, 0xDF385913
    mov edx, 0xF56E31CB
    push dword 0x96
    popfd
    jnc .k1842
    add word [0x45278], 5
.k1842:
    adc ch, [0x45296]
    push eax
    or [0x452BE], cx
    pop eax
    sbb [0x452D0], ax
    lock adc [0x452F8], dx
    mov dl, [0x45315]
    sbb [ebp + 22], bh
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x45278
    mov ecx, 2
    call hsh
    mov edi, 0x45294
    mov ecx, 2
    call hsh
    mov edi, 0x452BC
    mov ecx, 2
    call hsh
    mov edi, 0x452D0
    mov ecx, 2
    call hsh
    mov edi, 0x452F8
    mov ecx, 2
    call hsh
    mov edi, 0x45314
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs37:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xC31F8A8C
    mov ebx, 0xBECA2C82
    mov ecx, 0xDEC6217D
    mov edx, 0x688FB65E
    push dword 0x8D3
    popfd
    and byte [0x45331], 85
    setc bh
    xor word [0x4535E], -1
    fild dword [ebp + 52]
    setc cl
    fmul st0
    fistp dword [ebp + 37]
    add dword [ebp + 37], ebx
    adc edx, ebx
    jc .k1918
    lock neg dword [0x4537B]
.k1918:
    mov [ebp + 52], cl
    inc byte [ebp + 14]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x45330
    mov ecx, 2
    call hsh
    mov edi, 0x4535C
    mov ecx, 2
    call hsh
    mov edi, 0x45378
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs38:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x2711E781
    mov ebx, 0xB55EBA70
    mov ecx, 0xC3A0E296
    mov edx, 0x2F47BF26
    push dword 0xC7
    popfd
    invlpg [esi + 52]
    adc dword [esi + 52], 285
    xor dword [0x4539E], 32093
    mov [0x453B6], edx
    mov ax, [ebp + 21]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4539C
    mov ecx, 2
    call hsh
    mov edi, 0x453B4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs39:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x4229F768
    mov ebx, 0x0B89DCFB
    mov ecx, 0x648FCB99
    mov edx, 0x15099977
    push dword 0x853
    popfd
    and [0x453D8], ch
    jbe .k2020
    push edx
    adc dword [ebp + 16], 5
    pop ebx
.k2020:
    mov [ebp + 17], ch
    neg dword [ebp + 28]
    add edx, eax
    lea ecx, [ebx + ebx]
    not dword [ebp + 8]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x453D8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs40:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x4F98B5A2
    mov ebx, 0x2BE40B19
    mov ecx, 0xA67E0A16
    mov edx, 0x80D12539
    push dword 0x817
    popfd
    xor eax, [ebp + 5]
    mov [ebp + 7], al
    sbb word [0x453F2], 19559
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x453F0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs41:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x4E343204
    mov ebx, 0xBAA5E2FC
    mov ecx, 0x44433873
    mov edx, 0xAE75964D
    push dword 0x2
    popfd
    fild dword [ebp + 16]
    lock sbb [esi + 5], cx
    fistp dword [esi + 14]
    add dword [esi + 14], ebx
    or word [esi + 24], 1
    mov [ebp + 38], ax
    fild dword [0x45411]
    sbb [0x45438], ax
    fistp dword [0x4545F]
    lea eax, [ebx + ebx]
    and [0x4547B], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x45410
    mov ecx, 2
    call hsh
    mov edi, 0x45438
    mov ecx, 2
    call hsh
    mov edi, 0x4545C
    mov ecx, 2
    call hsh
    mov edi, 0x45478
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs42:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x666AFF83
    mov ebx, 0x8B6B9CB8
    mov ecx, 0x5ABF4E48
    mov edx, 0xEA8FFF6F
    push dword 0x2
    popfd
    dec byte [esi + 45]
    sbb ecx, 3
    sub [ebp + 46], dx
    add ebx, [ebp + 16]
    not dword [ebp + 32]
    mov [ebp + 36], edx
    not word [esi + 36]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs43:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x4257F940
    mov ebx, 0x2DE0A898
    mov ecx, 0xBE308DB2
    mov edx, 0xF2C069A9
    push dword 0x46
    popfd
    adc ecx, ecx
    sub bx, [0x4549D]
    mov [ebp + 21], bx
    sbb [0x454B3], ebx
    mov [esi + 44], edx
    adc eax, [ebp + 35]
    adc word [esi + 49], 85
    add [0x454D0], dl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4549C
    mov ecx, 2
    call hsh
    mov edi, 0x454B0
    mov ecx, 2
    call hsh
    mov edi, 0x454D0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs44:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x03A7CCD7
    mov ebx, 0x132D0766
    mov ecx, 0x5FFF6DE7
    mov edx, 0x1FD09EC1
    push dword 0x92
    popfd
    dec word [ebp + 15]
    adc ecx, ebx
    inc byte [0x454FF]
    sub dword [0x45510], -1
    neg byte [ebp + 2]
    invlpg [0x45530]
    inc dword [0x45530]
    lock or dword [ebp + 16], -1
    not byte [0x45555]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x454FC
    mov ecx, 2
    call hsh
    mov edi, 0x45510
    mov ecx, 2
    call hsh
    mov edi, 0x45530
    mov ecx, 2
    call hsh
    mov edi, 0x45554
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs45:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x94F2A865
    mov ebx, 0x06C30E96
    mov ecx, 0xDE165467
    mov edx, 0xC5608ADE
    push dword 0xD2
    popfd
    sub ch, [ebp + 24]
    invlpg [0x45575]
    or word [0x45575], 1
    sub [0x45595], al
    push eax
    add edx, ebx
    pop eax
    setc cl
    jnz .k2343
    inc byte [0x455B1]
.k2343:
    adc ch, [0x455D1]
    sbb ecx, 3
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x45574
    mov ecx, 2
    call hsh
    mov edi, 0x45594
    mov ecx, 2
    call hsh
    mov edi, 0x455B0
    mov ecx, 2
    call hsh
    mov edi, 0x455D0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs46:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x0F583AD8
    mov ebx, 0x19B0FE7B
    mov ecx, 0x06866145
    mov edx, 0x8BF6EA62
    push dword 0x92
    popfd
    mov dh, [ebp + 3]
    mov [esi + 12], ebx
    sub word [esi + 4], 5
    adc word [esi + 30], 19142
    not dword [ebp + 4]
    adc cl, [ebp + 57]
    inc byte [esi + 1]
    dec dword [ebp + 20]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs47:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x2E4A46C4
    mov ebx, 0xDE9334A0
    mov ecx, 0xBFBF90BE
    mov edx, 0x9878FF59
    push dword 0x817
    popfd
    mov [0x455F7], ch
    sub ecx, [esi + 56]
    not word [0x45616]
    mov [esi + 50], bx
    lock add byte [esi + 16], 5
    adc dword [esi + 54], 1
    sbb byte [0x45636], 8
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x455F4
    mov ecx, 2
    call hsh
    mov edi, 0x45614
    mov ecx, 2
    call hsh
    mov edi, 0x45634
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs48:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x44CD6578
    mov ebx, 0xE85EF1CC
    mov ecx, 0x8EA26D7C
    mov edx, 0xECE9FBEF
    push dword 0x817
    popfd
    push ebx
    adc al, [esi + 21]
    pop ecx
    not dword [0x4565A]
    mov [esi + 57], dh
    inc word [esi + 16]
    invlpg [0x45678]
    lock or dword [0x45678], 5
    mov dx, [esi + 24]
    sbb eax, 3
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x45658
    mov ecx, 2
    call hsh
    mov edi, 0x45678
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs49:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x895679F0
    mov ebx, 0xA2717451
    mov ecx, 0xFAA20A56
    mov edx, 0xAFB7D9E8
    push dword 0x8C6
    popfd
    lock neg byte [0x4569D]
    jbe .k2552
    inc word [esi + 16]
.k2552:
    sub [0x456B4], eax
    and [ebp + 38], bl
    dec word [ebp + 52]
    mov [ebp + 48], ax
    push edx
    mov [0x456D2], al
    pop ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4569C
    mov ecx, 2
    call hsh
    mov edi, 0x456B4
    mov ecx, 2
    call hsh
    mov edi, 0x456D0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs50:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x9E073EAA
    mov ebx, 0xE95FCE05
    mov ecx, 0xDBC9CA2F
    mov edx, 0x2066D86C
    push dword 0x17
    popfd
    lock not dword [esi + 32]
    sbb eax, 3
    or word [ebp + 26], 5
    neg word [0x456FA]
    add edx, eax
    mov [0x45714], cx
    mov bx, [esi + 53]
    inc ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x456F8
    mov ecx, 2
    call hsh
    mov edi, 0x45714
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs51:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xB642E23F
    mov ebx, 0xBCABF117
    mov ecx, 0x0B8E39DE
    mov edx, 0x7FF37148
    push dword 0x853
    popfd
    adc dword [0x4573C], 1
    add eax, ebx
    sbb eax, 3
    sbb [esi + 16], cx
    add ecx, ecx
    fild dword [0x4575E]
    add [esi + 0], ecx
    fmul st0
    fistp dword [esi + 0]
    mov [esi + 56], dh
    and byte [0x45779], -1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4573C
    mov ecx, 2
    call hsh
    mov edi, 0x4575C
    mov ecx, 2
    call hsh
    mov edi, 0x45778
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs52:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE03547E3
    mov ebx, 0x248D7C41
    mov ecx, 0x62191565
    mov edx, 0x98E4C290
    push dword 0xC6
    popfd
    neg word [0x4579C]
    jz .k2718
    mov dx, [esi + 49]
.k2718:
    sub [esi + 53], bl
    invlpg [0x457B4]
    adc [0x457B4], cx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4579C
    mov ecx, 2
    call hsh
    mov edi, 0x457B4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs53:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x617AEB2F
    mov ebx, 0x20EF75FC
    mov ecx, 0x9BD11A90
    mov edx, 0x6798B760
    push dword 0x3
    popfd
    inc ecx
    xor [ebp + 15], ax
    sbb [0x457DF], cl
    and [0x45FFA], cx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x457DC
    mov ecx, 2
    call hsh
    mov edi, 0x45FF8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs54:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA3676534
    mov ebx, 0xD5232ECA
    mov ecx, 0xD21DE139
    mov edx, 0xFEC1C365
    push dword 0x8C3
    popfd
    sbb ecx, 3
    mov ch, [esi + 4]
    mov [0x46015], bh
    setc ch
    setc ah
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x46014
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs55:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x0F8788FE
    mov ebx, 0x8E09D5A3
    mov ecx, 0x35D4FDAE
    mov edx, 0x4E7A0BEE
    push dword 0x887
    popfd
    dec byte [ebp + 12]
    sbb [esi + 38], al
    mov [esi + 17], ax
    xor [esi + 12], ax
    push edx
    sbb edx, 3
    pop ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs56:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x4C2A9129
    mov ebx, 0x1877D6C5
    mov ecx, 0x60E02947
    mov edx, 0x4B454158
    push dword 0x807
    popfd
    dec word [0x4603E]
    adc edx, ecx
    mov [ebp + 16], dx
    mov [ebp + 44], edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4603C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs57:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE568F9B4
    mov ebx, 0xD088E88F
    mov ecx, 0x3B7AC7B2
    mov edx, 0x2D25A38C
    push dword 0xD3
    popfd
    sub [esi + 41], bx
    inc dword [0x46051]
    or [esi + 44], ebx
    sub bl, [0x46074]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x46050
    mov ecx, 2
    call hsh
    mov edi, 0x46074
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs58:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x8367AAED
    mov ebx, 0x06431725
    mov ecx, 0x13ABC04E
    mov edx, 0x0B244F35
    push dword 0x8D6
    popfd
    sub [ebp + 45], bh
    inc word [0x46099]
    sbb word [esi + 52], 85
    sbb byte [esi + 3], 1
    mov [0x460B4], eax
    and dword [0x460D4], 85
    fild dword [ebp + 52]
    sub ecx, [0x460FC]
    fmul st0
    fistp dword [0x46118]
    add dword [0x46118], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x46098
    mov ecx, 2
    call hsh
    mov edi, 0x460B4
    mov ecx, 2
    call hsh
    mov edi, 0x460D4
    mov ecx, 2
    call hsh
    mov edi, 0x460FC
    mov ecx, 2
    call hsh
    mov edi, 0x46118
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs59:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x12F9ADDC
    mov ebx, 0x782E6778
    mov ecx, 0x17775131
    mov edx, 0x1E5B5099
    push dword 0xC3
    popfd
    xor cx, [0x46136]
    xor [ebp + 38], dx
    mov [esi + 52], edx
    cmp bh, [ebp + 25]
    add edx, eax
    or [esi + 34], cx
    or [ebp + 44], eax
    invlpg [esi + 24]
    sbb [esi + 24], ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x46134
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs60:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x39ADA3FC
    mov ebx, 0xFF592971
    mov ecx, 0x1FA2C9CD
    mov edx, 0x4964C2AC
    push dword 0x807
    popfd
    jc .k3109
    and [0x46FF0], bl
.k3109:
    adc [0x4701B], al
    add [0x4703A], eax
    jnc .k3114
    not dword [0x4705C]
.k3114:
    sbb ecx, 3
    mov [0x47077], cl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x46FF0
    mov ecx, 2
    call hsh
    mov edi, 0x47018
    mov ecx, 2
    call hsh
    mov edi, 0x47038
    mov ecx, 2
    call hsh
    mov edi, 0x4705C
    mov ecx, 2
    call hsh
    mov edi, 0x47074
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs61:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xC00BCB64
    mov ebx, 0xB3CAE5A3
    mov ecx, 0xECC80034
    mov edx, 0x24BAB28A
    push dword 0x893
    popfd
    adc eax, ebx
    not word [ebp + 23]
    setc bl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs62:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xF2C99A42
    mov ebx, 0x1D1D2F46
    mov ecx, 0x740E1C07
    mov edx, 0x9CC0FC86
    push dword 0x8D3
    popfd
    adc bx, [esi + 19]
    inc word [ebp + 10]
    mov al, [esi + 4]
    adc byte [esi + 13], 5
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs63:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x5457F7D2
    mov ebx, 0x521DF615
    mov ecx, 0x401C015D
    mov edx, 0xC9E004B6
    push dword 0x8C3
    popfd
    mov [esi + 56], cx
    lock not byte [0x47097]
    adc eax, edx
    invlpg [0x470BA]
    adc word [0x470BA], 1
    add [esi + 14], ax
    push ecx
    and [ebp + 48], eax
    pop edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x47094
    mov ecx, 2
    call hsh
    mov edi, 0x470B8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs64:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x7975CA57
    mov ebx, 0x795A4FEB
    mov ecx, 0xC683E3F8
    mov edx, 0x39DCFD6B
    push dword 0x8D2
    popfd
    mov [0x470D8], cx
    add [ebp + 24], edx
    cmp ebx, [esi + 32]
    push ebx
    push edx
    push ecx
    xor dh, [ebp + 9]
    pop eax
    pop edx
    pop ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x470D8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs65:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xEA68DB16
    mov ebx, 0xAD7E3982
    mov ecx, 0x3DA7009C
    mov edx, 0x079729F8
    push dword 0x8C6
    popfd
    inc dword [0x470F0]
    dec dword [0x47118]
    or [0x47132], cx
    sub [esi + 28], eax
    invlpg [0x47FFA]
    xor word [0x47FFA], 24486
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x470F0
    mov ecx, 2
    call hsh
    mov edi, 0x47118
    mov ecx, 2
    call hsh
    mov edi, 0x47130
    mov ecx, 2
    call hsh
    mov edi, 0x47FF8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs66:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x9D0590A7
    mov ebx, 0x2812C535
    mov ecx, 0xC2CA23F6
    mov edx, 0x032DB895
    push dword 0x8D2
    popfd
    mov [ebp + 13], ah
    adc [esi + 52], bl
    cmp ax, [ebp + 10]
    mov [esi + 0], ebx
    adc word [0x48011], -1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x48010
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs67:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x16E9C8CE
    mov ebx, 0xB20B8B91
    mov ecx, 0xEE6829FB
    mov edx, 0x29C2A69F
    push dword 0x42
    popfd
    add [0x48035], dh
    inc word [ebp + 36]
    sbb word [0x48052], 5
    rcl eax, 1
    fild dword [esi + 28]
    add edx, [ebp + 32]
    fistp dword [0x48070]
    not byte [0x48099]
    inc word [esi + 22]
    inc ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x48034
    mov ecx, 2
    call hsh
    mov edi, 0x48050
    mov ecx, 2
    call hsh
    mov edi, 0x48070
    mov ecx, 2
    call hsh
    mov edi, 0x48098
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs68:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x0812B2E0
    mov ebx, 0x7EEDB299
    mov ecx, 0x50939E05
    mov edx, 0x89F11678
    push dword 0x46
    popfd
    adc word [ebp + 8], 10633
    add [ebp + 24], bx
    mov [0x480B0], edx
    sbb dword [0x480D0], 85
    sub bh, [esi + 20]
    neg byte [ebp + 35]
    push ecx
    or [0x480F9], dh
    pop ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x480B0
    mov ecx, 2
    call hsh
    mov edi, 0x480D0
    mov ecx, 2
    call hsh
    mov edi, 0x480F8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs69:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x76EF794C
    mov ebx, 0x843D392A
    mov ecx, 0x5463A23C
    mov edx, 0x6C59AFED
    push dword 0x8C3
    popfd
    neg dword [esi + 50]
    not word [esi + 22]
    mov [ebp + 24], ax
    mov [0x48110], ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x48110
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs70:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xC71C76CA
    mov ebx, 0xBFC8BF22
    mov ecx, 0xA00DA232
    mov edx, 0x65A4FA12
    push dword 0x842
    popfd
    push eax
    not byte [0x48133]
    pop ebx
    inc ebx
    cmp dx, [0x4815C]
    mov [esi + 48], bh
    dec word [esi + 28]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x48130
    mov ecx, 2
    call hsh
    mov edi, 0x4815C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs71:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xCE76F6D7
    mov ebx, 0x176B4DBE
    mov ecx, 0x1F3564D7
    mov edx, 0x6DB5F738
    push dword 0x8D2
    popfd
    add ecx, ebx
    jz .k3668
    push ebx
    dec word [0x4817A]
    pop ebx
.k3668:
    lock sbb [0x48190], ebx
    adc ebx, ecx
    and [ebp + 22], ch
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x48178
    mov ecx, 2
    call hsh
    mov edi, 0x48190
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs72:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x664DC83F
    mov ebx, 0x25505ECE
    mov ecx, 0x6A3B5D82
    mov edx, 0x4A4BBFD8
    push dword 0x8C2
    popfd
    dec byte [esi + 49]
    mov [0x481BA], bx
    adc word [esi + 52], 5
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x481B8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs73:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x27B979C3
    mov ebx, 0xD7A47918
    mov ecx, 0x137EF02D
    mov edx, 0xB9E2A9C5
    push dword 0x42
    popfd
    push ebx
    sub cl, [ebp + 32]
    pop ecx
    sub bx, [0x481D4]
    sbb [esi + 7], ecx
    adc byte [0x481FC], 93
    fild dword [0x48218]
    add [esi + 18], bl
    fmul st0
    fistp dword [esi + 36]
    add dword [esi + 36], ebx
    adc [esi + 6], bx
    jno .k3775
    xor word [ebp + 18], 5
.k3775:
    mov ax, [ebp + 8]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x481D4
    mov ecx, 2
    call hsh
    mov edi, 0x481FC
    mov ecx, 2
    call hsh
    mov edi, 0x48218
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs74:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x0750C70C
    mov ebx, 0x593F0BA7
    mov ecx, 0x639080E3
    mov edx, 0x81C275F8
    push dword 0x2
    popfd
    add eax, [0x48234]
    sub [0x48253], dl
    not byte [ebp + 42]
    sbb byte [0x4827E], -1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x48234
    mov ecx, 2
    call hsh
    mov edi, 0x48250
    mov ecx, 2
    call hsh
    mov edi, 0x4827C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs75:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x538FAC39
    mov ebx, 0xA5CBD577
    mov ecx, 0xB19F6460
    mov edx, 0x76B41F9A
    push dword 0x856
    popfd
    push ecx
    add ebx, [0x4829C]
    pop edx
    adc byte [esi + 40], 85
    jno .k3880
    and [esi + 41], cx
.k3880:
    invlpg [0x482BF]
    and [0x482BF], ecx
    mov [0x482D1], dh
    and byte [0x482F9], 99
    not dword [0x48311]
    sub bl, [0x48337]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4829C
    mov ecx, 2
    call hsh
    mov edi, 0x482BC
    mov ecx, 2
    call hsh
    mov edi, 0x482D0
    mov ecx, 2
    call hsh
    mov edi, 0x482F8
    mov ecx, 2
    call hsh
    mov edi, 0x48310
    mov ecx, 2
    call hsh
    mov edi, 0x48334
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs76:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x9D510616
    mov ebx, 0xA8A2AFB2
    mov ecx, 0x6C20B606
    mov edx, 0xDFEA8C92
    push dword 0xC7
    popfd
    xor [0x48353], cx
    cmp bh, [0x48376]
    xor [0x4839F], bh
    and [0x483BD], ecx
    mov [ebp + 28], eax
    sub [esi + 24], eax
    dec word [0x483D7]
    mov [ebp + 32], dx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x48350
    mov ecx, 2
    call hsh
    mov edi, 0x48374
    mov ecx, 2
    call hsh
    mov edi, 0x4839C
    mov ecx, 2
    call hsh
    mov edi, 0x483BC
    mov ecx, 2
    call hsh
    mov edi, 0x483D4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs77:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x24A86513
    mov ebx, 0x0CD5BAF8
    mov ecx, 0xD9E8D21D
    mov edx, 0x943D9FE4
    push dword 0x8D6
    popfd
    neg byte [ebp + 56]
    neg word [0x483FA]
    dec word [esi + 30]
    add [esi + 54], ebx
    rcl eax, 1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x483F8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs78:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xFFD6527E
    mov ebx, 0x2C56A49B
    mov ecx, 0x93F2224D
    mov edx, 0xF0A654FC
    push dword 0xD6
    popfd
    dec word [esi + 18]
    mov [esi + 26], eax
    mov [0x48418], dx
    add dword [0x48434], 1
    neg byte [esi + 11]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x48418
    mov ecx, 2
    call hsh
    mov edi, 0x48434
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs79:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE0918345
    mov ebx, 0x57CB53D6
    mov ecx, 0xBC7C4C44
    mov edx, 0x187AF87F
    push dword 0x93
    popfd
    fild dword [esi + 6]
    mov [esi + 48], ax
    fistp dword [0x4845D]
    add dword [0x4845D], ebx
    not dword [0x48478]
    xor dx, [0x48491]
    fild dword [ebp + 52]
    xor ebx, [ebp + 10]
    fmul st0
    fistp dword [esi + 36]
    add dword [esi + 36], ebx
    mov [0x484B4], ebx
    push eax
    xor [0x484D0], bx
    pop ebx
    sub dword [ebp + 11], 85
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4845C
    mov ecx, 2
    call hsh
    mov edi, 0x48478
    mov ecx, 2
    call hsh
    mov edi, 0x48490
    mov ecx, 2
    call hsh
    mov edi, 0x484B4
    mov ecx, 2
    call hsh
    mov edi, 0x484D0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs80:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x1D6CB71F
    mov ebx, 0x83669AC7
    mov ecx, 0x915B84E0
    mov edx, 0xDB15B802
    push dword 0x8C3
    popfd
    or [0x484F1], cl
    jbe .k4169
    mov [esi + 27], al
.k4169:
    and [0x4851C], dh
    sub dh, [ebp + 34]
    xor word [esi + 32], 23299
    adc byte [0x48538], 1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x484F0
    mov ecx, 2
    call hsh
    mov edi, 0x4851C
    mov ecx, 2
    call hsh
    mov edi, 0x48538
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs81:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x05C58B91
    mov ebx, 0xA6FCEAE8
    mov ecx, 0x3C152A9F
    mov edx, 0xACA63D3D
    push dword 0xD3
    popfd
    inc word [ebp + 11]
    sbb dword [esi + 20], 85
    sbb [0x4855C], edx
    sub [0x4857A], ax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4855C
    mov ecx, 2
    call hsh
    mov edi, 0x48578
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs82:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xEEF90A6E
    mov ebx, 0x575CD839
    mov ecx, 0x3BC81579
    mov edx, 0xEBF7892B
    push dword 0xD6
    popfd
    sbb [0x48594], ebx
    sub [0x48FFA], cx
    dec byte [0x4901C]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x48594
    mov ecx, 2
    call hsh
    mov edi, 0x48FF8
    mov ecx, 2
    call hsh
    mov edi, 0x4901C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs83:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xBC038F96
    mov ebx, 0xC6ED5086
    mov ecx, 0x027F0A33
    mov edx, 0xF77BA476
    push dword 0x8D3
    popfd
    fild dword [ebp + 35]
    mov [0x49035], bl
    fistp dword [esi + 0]
    add dword [esi + 0], ebx
    or word [0x49052], 29829
    fild dword [esi + 40]
    sub [0x4907C], dx
    fmul st0
    fistp dword [0x49090]
    add dword [0x49090], ebx
    add [0x490BA], ax
    not byte [0x490DC]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x49034
    mov ecx, 2
    call hsh
    mov edi, 0x49050
    mov ecx, 2
    call hsh
    mov edi, 0x4907C
    mov ecx, 2
    call hsh
    mov edi, 0x49090
    mov ecx, 2
    call hsh
    mov edi, 0x490B8
    mov ecx, 2
    call hsh
    mov edi, 0x490DC
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs84:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x6F4E085F
    mov ebx, 0x354FF490
    mov ecx, 0xF7A3EB03
    mov edx, 0xE9A35AD9
    push dword 0x8D6
    popfd
    mov edx, [esi + 16]
    adc al, [esi + 36]
    sbb [esi + 34], bx
    add [esi + 54], bl
    invlpg [0x490F9]
    add byte [0x490F9], 5
    adc [ebp + 29], cl
    mov [esi + 4], cl
    or [esi + 21], dx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x490F8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs85:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x603080F8
    mov ebx, 0x9264459F
    mov ecx, 0xEDBA5431
    mov edx, 0x2FB46797
    push dword 0x812
    popfd
    xor word [0x49114], 5
    or [0x49131], cx
    adc ebx, eax
    jno .k4440
    invlpg [ebp + 50]
    dec word [ebp + 50]
.k4440:
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x49114
    mov ecx, 2
    call hsh
    mov edi, 0x49130
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs86:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xF236E954
    mov ebx, 0xEA280F29
    mov ecx, 0x45568EC9
    mov edx, 0x949D7779
    push dword 0x42
    popfd
    inc eax
    sub [ebp + 8], dl
    neg dword [esi + 19]
    sbb [esi + 47], ah
    xor [0x49158], ax
    setc al
    push ebx
    adc ebx, [ebp + 0]
    pop ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x49158
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs87:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x08019911
    mov ebx, 0x5B2C13A6
    mov ecx, 0x14FBAC38
    mov edx, 0x1C0AFB9A
    push dword 0x43
    popfd
    adc ecx, ecx
    add ax, [esi + 24]
    lock neg byte [esi + 40]
    not byte [esi + 32]
    push edx
    dec word [esi + 24]
    pop edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs88:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x28C604BA
    mov ebx, 0xB7DA6BF0
    mov ecx, 0xCEDB5B17
    mov edx, 0xA3651782
    push dword 0x852
    popfd
    xor [0x4917E], ecx
    not dword [0x49194]
    adc byte [esi + 48], 59
    not word [esi + 16]
    invlpg [esi + 0]
    adc [esi + 0], ecx
    mov [esi + 57], bx
    sub bx, [ebp + 50]
    fild dword [esi + 44]
    inc byte [0x491BC]
    fistp dword [ebp + 0]
    add dword [ebp + 0], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4917C
    mov ecx, 2
    call hsh
    mov edi, 0x49194
    mov ecx, 2
    call hsh
    mov edi, 0x491BC
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs89:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x50E823B9
    mov ebx, 0xCDF69297
    mov ecx, 0x509589B2
    mov edx, 0x3A0DE6E6
    push dword 0x43
    popfd
    not byte [0x491DC]
    add ebx, eax
    add ecx, ebx
    neg byte [esi + 37]
    fild dword [esi + 16]
    sub ebx, [0x491F4]
    fmul st0
    fistp dword [esi + 56]
    add dword [esi + 56], ebx
    adc ebx, eax
    add ebx, ebx
    dec word [ebp + 23]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x491DC
    mov ecx, 2
    call hsh
    mov edi, 0x491F4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs90:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x0D0DD185
    mov ebx, 0xFB2144A1
    mov ecx, 0x0717CEF6
    mov edx, 0x424E0AE4
    push dword 0x807
    popfd
    sub [esi + 34], ch
    mov edx, [esi + 24]
    dec dword [esi + 24]
    add edx, ecx
    sub [0x4921E], dx
    neg word [esi + 6]
    xor eax, [0x49238]
    add [ebp + 12], ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4921C
    mov ecx, 2
    call hsh
    mov edi, 0x49238
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs91:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x62316A37
    mov ebx, 0x42917B99
    mov ecx, 0x3F54CC61
    mov edx, 0x8F01672A
    push dword 0x87
    popfd
    sbb ebx, 3
    or dword [esi + 1], 27233
    adc ebx, ecx
    and [0x49258], dx
    mov [0x49277], ch
    push ecx
    push edx
    inc byte [0x49294]
    pop ebx
    pop ecx
    xor [0x492B8], eax
    add [0x492D0], ax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x49258
    mov ecx, 2
    call hsh
    mov edi, 0x49274
    mov ecx, 2
    call hsh
    mov edi, 0x49294
    mov ecx, 2
    call hsh
    mov edi, 0x492B8
    mov ecx, 2
    call hsh
    mov edi, 0x492D0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs92:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x6FB89172
    mov ebx, 0x3F77C3BE
    mov ecx, 0x2EB8D0F4
    mov edx, 0xB788EDE5
    push dword 0x8C6
    popfd
    mov [0x492FD], ch
    setc ch
    or byte [ebp + 22], -1
    or [ebp + 55], eax
    dec dword [0x4931C]
    dec dword [0x49336]
    inc byte [esi + 5]
    add [0x4935F], al
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x492FC
    mov ecx, 2
    call hsh
    mov edi, 0x4931C
    mov ecx, 2
    call hsh
    mov edi, 0x49334
    mov ecx, 2
    call hsh
    mov edi, 0x4935C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs93:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xCAC9DC52
    mov ebx, 0x6AA5F6E0
    mov ecx, 0x10039E22
    mov edx, 0x627E3279
    push dword 0x43
    popfd
    add dx, [esi + 6]
    invlpg [esi + 52]
    sub dword [esi + 52], 11133
    inc byte [esi + 40]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs94:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x76895E05
    mov ebx, 0x77056940
    mov ecx, 0x6055BB25
    mov edx, 0xF32D6A8F
    push dword 0x8D3
    popfd
    and [0x49372], cx
    not byte [0x49399]
    push eax
    mov ebx, [esi + 46]
    pop edx
    inc edx
    adc edx, ebx
    inc ecx
    push ecx
    dec byte [esi + 28]
    pop ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x49370
    mov ecx, 2
    call hsh
    mov edi, 0x49398
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs95:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x90F3E6BA
    mov ebx, 0x9EE48226
    mov ecx, 0xC57F1325
    mov edx, 0x22D55776
    push dword 0x812
    popfd
    adc dx, [esi + 11]
    sub dword [esi + 44], 5
    mov dx, [ebp + 30]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs96:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xEDC153CF
    mov ebx, 0xE836D9A3
    mov ecx, 0x5FF1A2FC
    mov edx, 0x0C599CEC
    push dword 0x93
    popfd
    mov [0x493B3], ch
    mov [esi + 59], dl
    push eax
    mov [0x493DF], dl
    pop ebx
    or [esi + 54], ah
    and dword [0x493F0], 5
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x493B0
    mov ecx, 2
    call hsh
    mov edi, 0x493DC
    mov ecx, 2
    call hsh
    mov edi, 0x493F0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs97:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x70676CE1
    mov ebx, 0x6517E55D
    mov ecx, 0x28A0FABB
    mov edx, 0xCD5AD075
    push dword 0x896
    popfd
    adc byte [esi + 21], 85
    sub byte [ebp + 53], -1
    mov [0x49410], cx
    xor cx, [0x4943E]
    lea edx, [eax + ebx]
    and [0x49452], dx
    lea eax, [ecx + eax]
    mov [ebp + 20], ax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x49410
    mov ecx, 2
    call hsh
    mov edi, 0x4943C
    mov ecx, 2
    call hsh
    mov edi, 0x49450
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs98:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x0A796307
    mov ebx, 0x7B6FDC92
    mov ecx, 0xEEF90A1D
    mov edx, 0x8B9A0A7A
    push dword 0x8C6
    popfd
    jbe .k5113
    inc word [0x49472]
.k5113:
    mov bl, [0x49490]
    lock sub byte [0x494B9], 5
    push eax
    xor [0x494D4], cl
    pop ecx
    neg word [esi + 47]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x49470
    mov ecx, 2
    call hsh
    mov edi, 0x49490
    mov ecx, 2
    call hsh
    mov edi, 0x494B8
    mov ecx, 2
    call hsh
    mov edi, 0x494D4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs99:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x15CFA2EF
    mov ebx, 0xB05668C7
    mov ecx, 0x193683DC
    mov edx, 0xD759B6A3
    push dword 0xD6
    popfd
    neg byte [0x494FD]
    neg word [ebp + 12]
    add [0x49519], ecx
    adc edx, ecx
    sbb [esi + 30], cl
    add byte [0x49534], 5
    and [esi + 36], edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x494FC
    mov ecx, 2
    call hsh
    mov edi, 0x49518
    mov ecx, 2
    call hsh
    mov edi, 0x49534
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs100:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xDA0C2A30
    mov ebx, 0xCEDA15D4
    mov ecx, 0x9FCC8C75
    mov edx, 0x7E25635C
    push dword 0x803
    popfd
    rcl ecx, 1
    cmp eax, [0x49558]
    sub byte [0x4957C], 1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x49558
    mov ecx, 2
    call hsh
    mov edi, 0x4957C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs101:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xBE1ED960
    mov ebx, 0xD4A0A324
    mov ecx, 0x416034B9
    mov edx, 0x75783433
    push dword 0x897
    popfd
    adc edx, ebx
    sbb ebx, 3
    jnz .k5275
    push ecx
    or [esi + 10], ah
    pop ecx
.k5275:
    add ecx, ebx
    sub dword [ebp + 56], 2627
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs102:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x7721E5A4
    mov ebx, 0xC932EADB
    mov ecx, 0xCB4DEA46
    mov edx, 0x59B4A5DF
    push dword 0x6
    popfd
    adc ecx, [0x4959A]
    add ebx, [esi + 26]
    lock sub [0x495B5], bl
    sub [esi + 58], ecx
    fild dword [esi + 20]
    and [esi + 32], eax
    fistp dword [0x495DD]
    add dword [0x495DD], ebx
    dec dword [esi + 43]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x49598
    mov ecx, 2
    call hsh
    mov edi, 0x495B4
    mov ecx, 2
    call hsh
    mov edi, 0x495DC
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs103:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x9E6589AA
    mov ebx, 0x6F29C6C2
    mov ecx, 0xF1F800B0
    mov edx, 0x7C9260CC
    push dword 0x847
    popfd
    and [0x495F3], cl
    lock sbb [0x49616], bl
    mov [esi + 48], ch
    and byte [0x4963F], 5
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x495F0
    mov ecx, 2
    call hsh
    mov edi, 0x49614
    mov ecx, 2
    call hsh
    mov edi, 0x4963C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs104:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x1BCD33E4
    mov ebx, 0xD622B50C
    mov ecx, 0xCDB2AD2A
    mov edx, 0x39FD3D33
    push dword 0xD7
    popfd
    setc al
    sbb edx, 3
    sbb [0x4965A], ax
    not word [0x49676]
    dec byte [0x49691]
    inc eax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x49658
    mov ecx, 2
    call hsh
    mov edi, 0x49674
    mov ecx, 2
    call hsh
    mov edi, 0x49690
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs105:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xD3F81A09
    mov ebx, 0x18A1E5B2
    mov ecx, 0x6C792E78
    mov edx, 0xFAC13FD1
    push dword 0xC6
    popfd
    cmp ch, [esi + 5]
    adc [0x496B4], ecx
    mov [ebp + 13], dl
    add [0x496D8], eax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x496B4
    mov ecx, 2
    call hsh
    mov edi, 0x496D8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs106:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA3FE453C
    mov ebx, 0xBEEFF03F
    mov ecx, 0xB792D47D
    mov edx, 0xF8BB961F
    push dword 0x7
    popfd
    rcl eax, 1
    lea ebx, [edx + ecx]
    mov dl, [ebp + 48]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs107:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x69CF0187
    mov ebx, 0xB1B9960C
    mov ecx, 0x7EA7479A
    mov edx, 0x08FA30E6
    push dword 0x817
    popfd
    xor [0x496FC], dh
    dec byte [0x49FFB]
    not dword [0x4A01C]
    lock not dword [0x4A034]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x496FC
    mov ecx, 2
    call hsh
    mov edi, 0x49FF8
    mov ecx, 2
    call hsh
    mov edi, 0x4A01C
    mov ecx, 2
    call hsh
    mov edi, 0x4A034
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs108:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x171502B8
    mov ebx, 0xF05BED78
    mov ecx, 0x2F91C24A
    mov edx, 0x4CEE766C
    push dword 0x92
    popfd
    add [ebp + 9], eax
    setc ch
    sbb dword [0x4A051], 4967
    jz .k5622
    invlpg [esi + 22]
    sub [esi + 22], cl
.k5622:
    or [0x4A074], ecx
    mov [esi + 12], ax
    add al, [ebp + 11]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A050
    mov ecx, 2
    call hsh
    mov edi, 0x4A074
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs109:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xB72956F1
    mov ebx, 0xD5834F38
    mov ecx, 0x92A07F96
    mov edx, 0x4EEABF30
    push dword 0xD7
    popfd
    dec dword [0x4A094]
    or [0x4A0B2], ebx
    adc [0x4A0D0], ecx
    or dword [ebp + 8], 1
    mov [esi + 17], edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A094
    mov ecx, 2
    call hsh
    mov edi, 0x4A0B0
    mov ecx, 2
    call hsh
    mov edi, 0x4A0D0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs110:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xEE5F9440
    mov ebx, 0xFE3DF328
    mov ecx, 0x4A71E40F
    mov edx, 0x22F025E7
    push dword 0x56
    popfd
    cmp ch, [0x4A0F1]
    push eax
    adc ebx, eax
    pop ebx
    rcl ecx, 1
    adc [esi + 36], dx
    lea ecx, [ecx + ecx]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A0F0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs111:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x4C4EB03C
    mov ebx, 0xDD6F0BE3
    mov ecx, 0x31A0DCF4
    mov edx, 0xCB559C53
    push dword 0x2
    popfd
    push edx
    not dword [0x4A11C]
    pop edx
    add ebx, eax
    rcl ebx, 1
    adc dword [0x4A138], 85
    not byte [esi + 35]
    sbb byte [esi + 9], 5
    sbb [esi + 8], edx
    adc [0x4A158], eax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A11C
    mov ecx, 2
    call hsh
    mov edi, 0x4A138
    mov ecx, 2
    call hsh
    mov edi, 0x4A158
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs112:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x6EFA261A
    mov ebx, 0x66ACD852
    mov ecx, 0x3162902B
    mov edx, 0x3DF4A7B2
    push dword 0xC6
    popfd
    or word [ebp + 16], -1
    lock or [0x4A17C], edx
    lock sbb dword [esi + 20], 7576
    not byte [0x4A194]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A17C
    mov ecx, 2
    call hsh
    mov edi, 0x4A194
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs113:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x476E7885
    mov ebx, 0xEEB99A0D
    mov ecx, 0xC17C78A2
    mov edx, 0xB7C31BB9
    push dword 0x893
    popfd
    inc word [0x4A1BA]
    add [ebp + 30], cx
    adc [0x4A1DC], cx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A1B8
    mov ecx, 2
    call hsh
    mov edi, 0x4A1DC
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs114:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x8758EF4B
    mov ebx, 0x14E4B7C3
    mov ecx, 0x13FF66AA
    mov edx, 0x88C0CD24
    push dword 0x92
    popfd
    neg byte [ebp + 55]
    mov [0x4A1FC], ecx
    xor cl, [esi + 17]
    inc ebx
    dec dword [esi + 56]
    fild dword [ebp + 23]
    sbb eax, 3
    fistp dword [ebp + 32]
    add dword [ebp + 32], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A1FC
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs115:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xD346EA94
    mov ebx, 0xD2570F72
    mov ecx, 0xF1335E8A
    mov edx, 0x5AB175E6
    push dword 0x857
    popfd
    xor ebx, [0x4A218]
    adc ecx, ebx
    or byte [ebp + 22], 5
    sbb edx, 3
    inc word [0x4A234]
    mov [ebp + 36], edx
    mov ax, [ebp + 40]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A218
    mov ecx, 2
    call hsh
    mov edi, 0x4A234
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs116:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x02BE00EA
    mov ebx, 0x23DF1D74
    mov ecx, 0x6D5C81BA
    mov edx, 0x641E8E29
    push dword 0x846
    popfd
    adc ecx, eax
    xor [0x4A25C], ebx
    adc byte [0x4A275], 5
    push ecx
    inc ecx
    pop edx
    setc dh
    lea eax, [edx + ebx]
    mov [0x4A29C], ecx
    mov [esi + 46], cx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A25C
    mov ecx, 2
    call hsh
    mov edi, 0x4A274
    mov ecx, 2
    call hsh
    mov edi, 0x4A29C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs117:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x7EB4503F
    mov ebx, 0x860CE889
    mov ecx, 0x9E92E6AC
    mov edx, 0xFE0E540A
    push dword 0x97
    popfd
    mov [0x4A2B6], dx
    sbb [0x4A2DC], ebx
    and [0x4A2F6], ch
    jz .k6082
    push edx
    add ebx, eax
    pop ebx
.k6082:
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A2B4
    mov ecx, 2
    call hsh
    mov edi, 0x4A2DC
    mov ecx, 2
    call hsh
    mov edi, 0x4A2F4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs118:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x7A335B77
    mov ebx, 0x60C1FC2F
    mov ecx, 0x5EA39096
    mov edx, 0x55A2B364
    push dword 0xD6
    popfd
    adc cx, [0x4A31E]
    fild dword [esi + 45]
    dec byte [0x4A33C]
    fmul st0
    fistp dword [esi + 32]
    jc .k6138
    sbb dword [0x4A354], 5
.k6138:
    lea edx, [ebx + eax]
    neg byte [esi + 20]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A31C
    mov ecx, 2
    call hsh
    mov edi, 0x4A33C
    mov ecx, 2
    call hsh
    mov edi, 0x4A354
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs119:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x64BCE852
    mov ebx, 0xC429A8D8
    mov ecx, 0x2D052D60
    mov edx, 0x3E249CCF
    push dword 0xC6
    popfd
    lea ebx, [eax + ecx]
    setc cl
    xor [ebp + 40], cx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs120:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x770AFF4F
    mov ebx, 0x3DF915D5
    mov ecx, 0xF018F576
    mov edx, 0x8058AAF6
    push dword 0x93
    popfd
    lea eax, [eax + edx]
    sbb [0x4A37B], ch
    sbb byte [0x4A39D], -1
    inc ecx
    invlpg [esi + 24]
    dec byte [esi + 24]
    lea ecx, [ebx + edx]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A378
    mov ecx, 2
    call hsh
    mov edi, 0x4A39C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs121:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x30B65EC8
    mov ebx, 0x869F5167
    mov ecx, 0x6561A67F
    mov edx, 0x94B33068
    push dword 0x3
    popfd
    lea ecx, [ecx + edx]
    add [0x4A3B3], ecx
    add ebx, edx
    rcl ecx, 1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A3B0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs122:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x9283AB2D
    mov ebx, 0x246DAEDE
    mov ecx, 0xD93F4B08
    mov edx, 0xCF1EE68F
    push dword 0x803
    popfd
    xor word [0x4A3D4], 85
    add byte [0x4A3F2], 85
    lea ebx, [edx + edx]
    lock or [ebp + 16], edx
    lock xor [0x4A41C], ecx
    adc dl, [esi + 28]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A3D4
    mov ecx, 2
    call hsh
    mov edi, 0x4A3F0
    mov ecx, 2
    call hsh
    mov edi, 0x4A41C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs123:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x9FA6DA5D
    mov ebx, 0x3E4D6B7B
    mov ecx, 0x460F3D01
    mov edx, 0xFF0A0345
    push dword 0x3
    popfd
    neg dword [ebp + 12]
    sub [0x4A430], edx
    jnz .k6380
    rcl ecx, 1
.k6380:
    not word [0x4A45F]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A430
    mov ecx, 2
    call hsh
    mov edi, 0x4A45C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs124:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x13473FAF
    mov ebx, 0xA31D16CD
    mov ecx, 0x58EDF25C
    mov edx, 0xB318A778
    push dword 0x6
    popfd
    and byte [0x4A477], 1
    add byte [ebp + 56], 85
    lea eax, [edx + ebx]
    xor dword [esi + 13], 85
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A474
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs125:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xCAE48F66
    mov ebx, 0x73176E60
    mov ecx, 0x3026DB65
    mov edx, 0xD3F736E6
    push dword 0xD2
    popfd
    setc bl
    invlpg [0x4A49D]
    xor word [0x4A49D], 85
    and [0x4A4B8], eax
    add ebx, ebx
    add edx, eax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A49C
    mov ecx, 2
    call hsh
    mov edi, 0x4A4B8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs126:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE4A75A3A
    mov ebx, 0x596E413C
    mov ecx, 0xF44A36B6
    mov edx, 0x743D0BEE
    push dword 0x893
    popfd
    not dword [esi + 48]
    sub [0x4A4DA], al
    lea eax, [ebx + edx]
    xor bl, [esi + 39]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A4D8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs127:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x94E9B0C7
    mov ebx, 0x45637FBD
    mov ecx, 0x0BA912ED
    mov edx, 0x39E2766F
    push dword 0xD7
    popfd
    lea edx, [eax + ecx]
    add ebx, [0x4A4FC]
    jbe .k6568
    lock add [esi + 42], al
.k6568:
    setc ch
    sub dword [esi + 28], 14798
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A4FC
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs128:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x18DC9D80
    mov ebx, 0xDE75E1B1
    mov ecx, 0x229FF2E4
    mov edx, 0x2ACDFA2A
    push dword 0x883
    popfd
    cmp dx, [esi + 32]
    setc dh
    fild dword [esi + 28]
    add [esi + 53], bl
    fistp dword [0x4A518]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A518
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs129:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x979949B5
    mov ebx, 0x2DA563A7
    mov ecx, 0x5707C66A
    mov edx, 0xE509A358
    push dword 0x8D2
    popfd
    jno .k6659
    adc [0x4A53C], cx
.k6659:
    fild dword [ebp + 26]
    mov [ebp + 48], ecx
    fmul st0
    fistp dword [0x4A555]
    add dword [0x4A555], ebx
    mov [ebp + 16], ecx
    sub word [0x4AFF0], 1
    or [esi + 44], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4A53C
    mov ecx, 2
    call hsh
    mov edi, 0x4A554
    mov ecx, 2
    call hsh
    mov edi, 0x4AFF0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs130:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x7BF0289A
    mov ebx, 0x6869DE34
    mov ecx, 0xE60480F8
    mov edx, 0x3F92D0AF
    push dword 0x8D2
    popfd
    mov [0x4B013], ebx
    adc [0x4B03B], cl
    sub [esi + 39], bx
    not byte [0x4B05D]
    adc [esi + 24], bx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B010
    mov ecx, 2
    call hsh
    mov edi, 0x4B038
    mov ecx, 2
    call hsh
    mov edi, 0x4B05C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs131:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x148BC3F5
    mov ebx, 0xBF98EB7B
    mov ecx, 0x4F1FFCE5
    mov edx, 0xE8463B69
    push dword 0x7
    popfd
    add dword [ebp + 48], 85
    mov [esi + 56], dx
    mov [0x4B070], dl
    cmp al, [esi + 14]
    rcl edx, 1
    fild dword [esi + 38]
    mov [0x4B09C], eax
    fistp dword [0x4B0B8]
    or [ebp + 25], ebx
    sbb ebx, 3
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B070
    mov ecx, 2
    call hsh
    mov edi, 0x4B09C
    mov ecx, 2
    call hsh
    mov edi, 0x4B0B8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs132:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA9C5CD33
    mov ebx, 0x0FE11FC1
    mov ecx, 0x6BA8BA84
    mov edx, 0x33DD308B
    push dword 0x807
    popfd
    mov cx, [esi + 38]
    adc word [0x4B0D2], 1
    neg word [ebp + 29]
    setc bh
    adc edx, [ebp + 46]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B0D0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs133:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x9611973F
    mov ebx, 0x9B746263
    mov ecx, 0x6002BC66
    mov edx, 0x4DBD011A
    push dword 0xC3
    popfd
    push eax
    sub [esi + 9], bh
    pop ecx
    jc .k6874
    and [ebp + 32], edx
.k6874:
    jno .k6877
    sbb edx, 3
.k6877:
    inc ecx
    jz .k6881
    and [0x4B0F0], bx
.k6881:
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B0F0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs134:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x5CCEDAFA
    mov ebx, 0x848A7B00
    mov ecx, 0xF9DC2886
    mov edx, 0x0B4B405F
    push dword 0x6
    popfd
    invlpg [esi + 56]
    add word [esi + 56], 4760
    sub [esi + 45], edx
    mov bx, [esi + 54]
    mov [esi + 59], eax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs135:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x153C672E
    mov ebx, 0xA99BD259
    mov ecx, 0x371E860B
    mov edx, 0xBACF9072
    push dword 0x807
    popfd
    lock add [0x4B112], edx
    inc dword [0x4B137]
    lea ebx, [eax + eax]
    and [esi + 8], eax
    mov [esi + 57], ecx
    adc ax, [esi + 30]
    inc word [ebp + 51]
    not dword [esi + 56]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B110
    mov ecx, 2
    call hsh
    mov edi, 0x4B134
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs136:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x7FD514F5
    mov ebx, 0x44F8B2D9
    mov ecx, 0xC9B0831C
    mov edx, 0x89BFD6D2
    push dword 0x8D2
    popfd
    or byte [ebp + 47], 24
    sbb [esi + 54], eax
    add dword [esi + 11], -1
    cmp cx, [esi + 28]
    adc [0x4B15D], ax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B15C
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs137:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x80B35FE0
    mov ebx, 0x4EE4A0EE
    mov ecx, 0x01D97F2D
    mov edx, 0x5AA263E0
    push dword 0x82
    popfd
    inc word [esi + 10]
    add ebx, ecx
    lock xor [esi + 0], bx
    fild dword [0x4B178]
    xor [0x4B194], dx
    fistp dword [ebp + 16]
    add dword [ebp + 16], ebx
    xor edx, [esi + 36]
    add ebx, [esi + 28]
    adc [esi + 32], dl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B178
    mov ecx, 2
    call hsh
    mov edi, 0x4B194
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs138:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xC23EF9F8
    mov ebx, 0x756F4080
    mov ecx, 0x32BE6E85
    mov edx, 0xFCDB561E
    push dword 0x3
    popfd
    inc ebx
    invlpg [esi + 48]
    lock inc word [esi + 48]
    cmp dl, [0x4B1B5]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B1B4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs139:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xCD1FC5F9
    mov ebx, 0x9A00179F
    mov ecx, 0x32034DDD
    mov edx, 0xC0D38412
    push dword 0x886
    popfd
    jnz .k7161
    push ebx
    mov ebx, [esi + 8]
    pop ebx
.k7161:
    mov [esi + 2], al
    fild dword [ebp + 52]
    or dword [0x4B1DC], -1
    fistp dword [ebp + 28]
    add dword [ebp + 28], ebx
    dec dword [0x4B1F4]
    sub [esi + 22], ax
    adc bx, [0x4B216]
    inc dword [esi + 35]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B1DC
    mov ecx, 2
    call hsh
    mov edi, 0x4B1F4
    mov ecx, 2
    call hsh
    mov edi, 0x4B214
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs140:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x62C64A73
    mov ebx, 0xC5DD91C8
    mov ecx, 0xA7F68774
    mov edx, 0x302777D1
    push dword 0x817
    popfd
    mov eax, [ebp + 4]
    sbb [0x4B23C], eax
    cmp cl, [esi + 15]
    mov [ebp + 40], ax
    mov [0x4B25B], bl
    adc ebx, eax
    fild dword [esi + 28]
    inc word [0x4B27D]
    fistp dword [0x4B295]
    add dword [0x4B295], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B23C
    mov ecx, 2
    call hsh
    mov edi, 0x4B258
    mov ecx, 2
    call hsh
    mov edi, 0x4B27C
    mov ecx, 2
    call hsh
    mov edi, 0x4B294
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs141:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x31CBED66
    mov ebx, 0x5F446B51
    mov ecx, 0x6073A939
    mov edx, 0xCC242B8D
    push dword 0x896
    popfd
    fild dword [esi + 20]
    adc ebx, edx
    fistp dword [ebp + 28]
    neg word [0x4B2BD]
    setc cl
    jz .k7286
    neg dword [esi + 50]
.k7286:
    sbb edx, 3
    push edx
    mov cl, [esi + 42]
    pop ebx
    sub [0x4B2D4], cx
    and [esi + 50], dx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B2BC
    mov ecx, 2
    call hsh
    mov edi, 0x4B2D4
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs142:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xD7A695D4
    mov ebx, 0xCF674750
    mov ecx, 0xA050E080
    mov edx, 0x6AF7869B
    push dword 0x817
    popfd
    inc byte [ebp + 9]
    neg dword [0x4B2F0]
    xor word [esi + 14], -1
    rcl ecx, 1
    dec word [0x4B314]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B2F0
    mov ecx, 2
    call hsh
    mov edi, 0x4B314
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs143:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x7428E725
    mov ebx, 0x94FC34C9
    mov ecx, 0x6EF8B02D
    mov edx, 0xA5B6C907
    push dword 0xD3
    popfd
    xor [esi + 16], ecx
    lea ecx, [edx + ebx]
    lock inc dword [0x4B335]
    or [0x4B355], eax
    lock adc [esi + 44], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B334
    mov ecx, 2
    call hsh
    mov edi, 0x4B354
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs144:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE0FA8645
    mov ebx, 0x05D2F245
    mov ecx, 0x981488C2
    mov edx, 0x7A61C105
    push dword 0x806
    popfd
    or [0x4B37B], ch
    invlpg [esi + 49]
    sbb [esi + 49], bh
    or [0x4B39C], bh
    not byte [ebp + 23]
    not word [0x4B3BC]
    inc dword [0x4B3D0]
    not dword [0x4B3F0]
    inc edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B378
    mov ecx, 2
    call hsh
    mov edi, 0x4B39C
    mov ecx, 2
    call hsh
    mov edi, 0x4B3BC
    mov ecx, 2
    call hsh
    mov edi, 0x4B3D0
    mov ecx, 2
    call hsh
    mov edi, 0x4B3F0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs145:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x53729742
    mov ebx, 0x911218CF
    mov ecx, 0x071C3D71
    mov edx, 0x815390F4
    push dword 0x803
    popfd
    sbb eax, 3
    neg word [0x4B41C]
    add [ebp + 26], bx
    xor dword [0x4B43C], 1
    jnc .k7500
    mov [ebp + 53], dh
.k7500:
    or [0x4B457], ax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B41C
    mov ecx, 2
    call hsh
    mov edi, 0x4B43C
    mov ecx, 2
    call hsh
    mov edi, 0x4B454
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs146:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xB5649B35
    mov ebx, 0x433B12DC
    mov ecx, 0x8FD4A226
    mov edx, 0xFF89973A
    push dword 0x897
    popfd
    lea eax, [edx + eax]
    sub [ebp + 33], al
    push edx
    mov [ebp + 25], edx
    pop edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    OUTR edx
    add esp, 36
    BEGIN
cs147:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x90B5B394
    mov ebx, 0x51AF6A67
    mov ecx, 0xFCE7ECA3
    mov edx, 0xEB55E83F
    push dword 0xD6
    popfd
    lock sbb [ebp + 41], eax
    sbb eax, 3
    mov dl, [ebp + 39]
    mov ebx, [ebp + 36]
    sub [esi + 14], cx
    inc word [ebp + 42]
    add edx, ebx
    adc dword [0x4B473], 1737
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B470
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs148:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x89A7E3B7
    mov ebx, 0xA5A8E8E5
    mov ecx, 0x12C04208
    mov edx, 0x6B8195BD
    push dword 0x896
    popfd
    mov [0x4B499], ecx
    setc ch
    not word [ebp + 46]
    and [0x4B4B2], bh
    mov [ebp + 34], ax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B498
    mov ecx, 2
    call hsh
    mov edi, 0x4B4B0
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    BEGIN
cs149:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x9331B066
    mov ebx, 0x68C93147
    mov ecx, 0x60582923
    mov edx, 0x820CACCA
    push dword 0x802
    popfd
    xor [ebp + 16], ch
    add [esi + 40], dx
    adc edx, ebx
    xor bl, [ebp + 16]
    sub dword [0x4B4D4], -1
    xor ah, [esi + 20]
    mov [0x4B4F8], edx
    inc ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4B4D4
    mov ecx, 2
    call hsh
    mov edi, 0x4B4F8
    mov ecx, 2
    call hsh
    OUTR edx
    add esp, 36
    lidt [cs:idt_desc]

    mov al, 1
    out STATUS_PORT, al
    hlt
