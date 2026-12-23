; p2i_rmwfb2: random read-modify-writes in single step (rmwfb). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; rv3_rmwt.inc: random read-modify-writes, seed 7302 (made by pm47/rev/R3/mkrmw.py)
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
    mov eax, 0xA012A22A
    mov ebx, 0x0FAA0E56
    mov ecx, 0xD37DC00B
    mov edx, 0x0D8353A6
    push dword 0x913
    popfd
    or [ebp + 12], edx
    lock xor word [0x40006], 1
    add [0x4002E], ecx
    adc bl, [esi + 42]
    rcl eax, 1
    fild dword [esi + 4]
    mov cx, [esi + 46]
    fistp dword [esi + 40]
    add dword [esi + 40], ebx
    setc al
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x40004
    mov ecx, 2
    call hsh
    mov edi, 0x4002C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs1:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x2FCC2C16
    mov ebx, 0xD8A9502E
    mov ecx, 0xECD8CD4A
    mov edx, 0x547B5FEF
    push dword 0x9C7
    popfd
    cmp bh, [esi + 3]
    xor edx, [0x40048]
    sub [ebp + 15], dh
    xor word [ebp + 22], 5
    and byte [0x40065], 85
    cmp cl, [esi + 49]
    invlpg [ebp + 8]
    lock or [ebp + 8], ecx
    or [ebp + 55], edx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x40064
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs2:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE4022542
    mov ebx, 0xD88B8C37
    mov ecx, 0x1DCFAD59
    mov edx, 0x5B20DCA0
    push dword 0x992
    popfd
    mov [esi + 18], dx
    push eax
    or [ebp + 14], ax
    pop eax
    sbb [ebp + 20], eax
    sbb ebx, 3
    fild dword [0x40086]
    sbb byte [0x400A7], 56
    fistp dword [0x400C8]
    add dword [0x400C8], ebx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x40084
    mov ecx, 2
    call hsh
    mov edi, 0x400A4
    mov ecx, 2
    call hsh
    mov edi, 0x400C8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs3:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x56207875
    mov ebx, 0x3A1051A7
    mov ecx, 0xBA0D2634
    mov edx, 0xB5D371C0
    push dword 0x183
    popfd
    sub dword [esi + 24], 85
    push eax
    adc cx, [0x400E4]
    pop edx
    mov ah, [esi + 46]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x400E4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs4:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x401682AA
    mov ebx, 0xF862182A
    mov ecx, 0x3C96C2A7
    mov edx, 0x4BC8F235
    push dword 0x1D3
    popfd
    sbb edx, 3
    dec byte [esi + 15]
    sub dx, [ebp + 8]
    mov [esi + 20], bh
    add ebx, [esi + 24]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs5:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x773A1C61
    mov ebx, 0x078BF0BE
    mov ecx, 0x17BB86B3
    mov edx, 0x271D2E5C
    push dword 0x196
    popfd
    dec dword [0x4010C]
    adc byte [0x4012D], 5
    push edx
    mov [0x4014D], bh
    pop ecx
    push eax
    and dword [0x40168], 5
    pop ecx
    adc dx, [0x40188]
    jbe .k290
    push ecx
    and dword [esi + 12], 1
    pop eax
.k290:
    js .k295
    lock neg dword [0x40FFB]
.k295:
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4010C
    mov ecx, 2
    call hsh
    mov edi, 0x4012C
    mov ecx, 2
    call hsh
    mov edi, 0x4014C
    mov ecx, 2
    call hsh
    mov edi, 0x40168
    mov ecx, 2
    call hsh
    mov edi, 0x40188
    mov ecx, 2
    call hsh
    mov edi, 0x40FF8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs6:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x20E82CFF
    mov ebx, 0x035168DD
    mov ecx, 0xCB050FCA
    mov edx, 0x455866D4
    push dword 0x1D7
    popfd
    xor [0x41011], eax
    lock neg dword [esi + 18]
    jnz .k359
    dec dword [esi + 24]
.k359:
    xor [ebp + 7], cl
    dec word [esi + 51]
    js .k364
    lea eax, [edx + eax]
.k364:
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs7:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x8C5BD5D3
    mov ebx, 0x8EE675A3
    mov ecx, 0x53082037
    mov edx, 0x23CECC01
    push dword 0x9C6
    popfd
    fild dword [esi + 55]
    xor al, [esi + 29]
    fmul st0
    fistp dword [ebp + 44]
    add dword [ebp + 44], ebx
    adc [esi + 4], ebx
    sub dword [0x41036], 1
    mov [esi + 16], al
    mov [0x41054], dx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x41034
    mov ecx, 2
    call hsh
    mov edi, 0x41054
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs8:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x2C00AAB4
    mov ebx, 0x4CE1CF37
    mov ecx, 0x6E839596
    mov edx, 0x6B10F718
    push dword 0x1C6
    popfd
    mov [esi + 40], ebx
    cmp bx, [esi + 23]
    fild dword [0x41074]
    sbb dword [esi + 12], 85
    fmul st0
    fistp dword [esi + 44]
    add dword [esi + 44], ebx
    push edx
    adc dl, [esi + 4]
    pop ecx
    sbb [esi + 15], ch
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x41074
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs9:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE566499D
    mov ebx, 0x96FE0E22
    mov ecx, 0x3BAFDEB6
    mov edx, 0x0D7045F0
    push dword 0x902
    popfd
    lea eax, [ebx + ecx]
    mov [esi + 57], ah
    xor [0x4109D], ah
    add [0x410BC], edx
    not dword [0x410D4]
    sub [esi + 20], ebx
    fild dword [0x410F0]
    push ebx
    add word [esi + 24], 15665
    pop eax
    fistp dword [0x41110]
    add dword [0x41110], ebx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4109C
    mov ecx, 2
    call hsh
    mov edi, 0x410BC
    mov ecx, 2
    call hsh
    mov edi, 0x410D4
    mov ecx, 2
    call hsh
    mov edi, 0x410F0
    mov ecx, 2
    call hsh
    mov edi, 0x41110
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs10:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x24352F38
    mov ebx, 0xA77AD9EB
    mov ecx, 0xA386A47E
    mov edx, 0xFCFC0B50
    push dword 0x1C3
    popfd
    sbb byte [ebp + 36], 31
    push ebx
    xor dh, [ebp + 18]
    pop ebx
    inc word [0x4113A]
    push eax
    push eax
    lea edx, [edx + ebx]
    pop eax
    pop edx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x41138
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs11:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xBBB4E03D
    mov ebx, 0x541B2C50
    mov ecx, 0x1239193A
    mov edx, 0x33A15E37
    push dword 0x993
    popfd
    sbb byte [ebp + 32], 85
    mov edx, [0x41158]
    mov edx, [0x4117C]
    mov [ebp + 36], bx
    xor dword [0x4119C], 24051
    not word [esi + 42]
    dec byte [ebp + 2]
    or [ebp + 57], bx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x41158
    mov ecx, 2
    call hsh
    mov edi, 0x4117C
    mov ecx, 2
    call hsh
    mov edi, 0x4119C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs12:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x9BECCB6D
    mov ebx, 0x68B5D60F
    mov ecx, 0x3F57F0BE
    mov edx, 0x939E68E8
    push dword 0x1C2
    popfd
    adc word [ebp + 36], 5
    fild dword [esi + 6]
    lock adc dword [0x411B1], 5
    fistp dword [ebp + 56]
    add dword [ebp + 56], ebx
    inc ecx
    sub [ebp + 45], dl
    setc al
    adc ecx, edx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x411B0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs13:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x2EF4B053
    mov ebx, 0xA3EA9F12
    mov ecx, 0x52A21E87
    mov edx, 0x0256972B
    push dword 0x987
    popfd
    sbb eax, 3
    inc word [ebp + 40]
    lock not byte [0x411D6]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x411D4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs14:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x04D4D212
    mov ebx, 0x922B3F2D
    mov ecx, 0x2B036D15
    mov edx, 0x601E0657
    push dword 0x916
    popfd
    sbb dword [0x411F8], 85
    inc dword [esi + 40]
    sub dword [esi + 20], 1
    sbb [esi + 38], al
    mov [esi + 2], bx
    dec byte [esi + 2]
    adc byte [ebp + 19], -1
    sub [ebp + 25], ah
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x411F8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs15:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xB9B2A6CC
    mov ebx, 0xC5FF91BD
    mov ecx, 0x86075F8C
    mov edx, 0x670A046C
    push dword 0x952
    popfd
    jbe .k859
    and [0x41FFB], dx
.k859:
    invlpg [0x42014]
    inc byte [0x42014]
    cmp ax, [esi + 18]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x41FF8
    mov ecx, 2
    call hsh
    mov edi, 0x42014
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs16:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xCD3AB382
    mov ebx, 0x1FF8333C
    mov ecx, 0x42B4F3EF
    mov edx, 0xDB9AD981
    push dword 0x982
    popfd
    or dword [0x4203A], 85
    sbb [esi + 2], ax
    setc bh
    mov [esi + 48], edx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42038
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs17:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xDAD0D588
    mov ebx, 0xB91FA1EC
    mov ecx, 0x1FD62CA7
    mov edx, 0x168B4830
    push dword 0x103
    popfd
    inc ecx
    adc [esi + 36], edx
    inc dword [esi + 24]
    sbb [0x42054], eax
    fild dword [esi + 28]
    push ecx
    or [esi + 38], ax
    pop edx
    fmul st0
    fistp dword [ebp + 44]
    add dword [ebp + 44], ebx
    dec dword [0x42070]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42054
    mov ecx, 2
    call hsh
    mov edi, 0x42070
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs18:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xAA66BBD2
    mov ebx, 0xB1D5E77B
    mov ecx, 0xA90B745C
    mov edx, 0x0EA7DCC0
    push dword 0x947
    popfd
    not byte [0x4209B]
    push edx
    add [0x420B0], dh
    pop ebx
    not byte [0x420D0]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42098
    mov ecx, 2
    call hsh
    mov edi, 0x420B0
    mov ecx, 2
    call hsh
    mov edi, 0x420D0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs19:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x4B2C40A4
    mov ebx, 0x61B51D43
    mov ecx, 0x09C503E7
    mov edx, 0x65867310
    push dword 0x947
    popfd
    jnc .k1075
    rcl edx, 1
.k1075:
    sbb word [0x420FC], 85
    sbb ecx, 3
    or [esi + 28], ecx
    or [ebp + 54], cx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x420FC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs20:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x3BF7F8C8
    mov ebx, 0xA574CDD5
    mov ecx, 0x8A4ACA9A
    mov edx, 0x4BBBEFFC
    push dword 0x146
    popfd
    mov ah, [0x42116]
    jno .k1128
    neg dword [esi + 39]
.k1128:
    dec byte [ebp + 41]
    push eax
    not dword [0x4213C]
    pop ebx
    jbe .k1135
    rcl ecx, 1
.k1135:
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42114
    mov ecx, 2
    call hsh
    mov edi, 0x4213C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs21:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x9455632B
    mov ebx, 0x7E26F3AE
    mov ecx, 0x021E6286
    mov edx, 0x79AD8BE6
    push dword 0x952
    popfd
    xor ax, [0x42154]
    jc .k1186
    rcl ecx, 1
.k1186:
    mov ah, [0x42175]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42154
    mov ecx, 2
    call hsh
    mov edi, 0x42174
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs22:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xAE186D6D
    mov ebx, 0xA368BC71
    mov ecx, 0xE7BE9105
    mov edx, 0x4988740C
    push dword 0x196
    popfd
    add ebx, ebx
    adc byte [ebp + 28], 1
    jz .k1239
    not dword [ebp + 12]
.k1239:
    inc word [0x42198]
    adc byte [ebp + 20], 23
    or [0x421B9], ecx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42198
    mov ecx, 2
    call hsh
    mov edi, 0x421B8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs23:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xEF297A03
    mov ebx, 0xD585E6FA
    mov ecx, 0x4A5CA689
    mov edx, 0x8900E8C4
    push dword 0x9C7
    popfd
    setc cl
    mov [esi + 44], bx
    add ecx, ebx
    dec byte [0x421D8]
    and [0x421FD], ax
    adc dword [esi + 8], 5
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x421D8
    mov ecx, 2
    call hsh
    mov edi, 0x421FC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs24:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xC2CC5D51
    mov ebx, 0xC2ED1276
    mov ecx, 0x0F3F331A
    mov edx, 0x80DA3615
    push dword 0x112
    popfd
    xor dword [0x42210], -1
    sub dword [0x42230], 85
    inc eax
    xor bh, [ebp + 30]
    jnc .k1350
    invlpg [esi + 52]
    sbb [esi + 52], edx
.k1350:
    mov dx, [esi + 16]
    rcl eax, 1
    xor [0x42250], ecx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42210
    mov ecx, 2
    call hsh
    mov edi, 0x42230
    mov ecx, 2
    call hsh
    mov edi, 0x42250
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs25:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xB70B295A
    mov ebx, 0x48842576
    mov ecx, 0x2122D2CE
    mov edx, 0x8EEB1A8A
    push dword 0x996
    popfd
    fild dword [esi + 40]
    sub dx, [esi + 5]
    fmul st0
    fistp dword [ebp + 0]
    add dword [ebp + 0], ebx
    sub ecx, [0x4227C]
    adc byte [ebp + 25], 85
    setc bh
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4227C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs26:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xAD211AC4
    mov ebx, 0xA7F8CFA8
    mov ecx, 0x9908BC9D
    mov edx, 0xCC566389
    push dword 0x9C2
    popfd
    add ecx, ecx
    neg word [0x4229A]
    or byte [0x422B1], -1
    or byte [ebp + 12], 1
    and [esi + 10], cx
    add dword [ebp + 12], 5
    and [esi + 10], bx
    xor cx, [esi + 6]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42298
    mov ecx, 2
    call hsh
    mov edi, 0x422B0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs27:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xFE4DD1CA
    mov ebx, 0x4997FBF7
    mov ecx, 0x05A81C11
    mov edx, 0x7ED9CA62
    push dword 0x113
    popfd
    mov [esi + 51], ecx
    fild dword [0x422D7]
    not word [0x422FC]
    fmul st0
    fistp dword [ebp + 8]
    xor [esi + 36], ebx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x422D4
    mov ecx, 2
    call hsh
    mov edi, 0x422FC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs28:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xF7AA1BFA
    mov ebx, 0x42465F80
    mov ecx, 0x2A2B6968
    mov edx, 0x6D7F5E31
    push dword 0x913
    popfd
    sbb ebx, 3
    lock or [ebp + 25], bh
    and byte [0x4231B], 20
    xor eax, [esi + 17]
    mov [ebp + 27], ch
    sbb [esi + 19], ch
    sbb edx, 3
    lea edx, [ecx + edx]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42318
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs29:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x71CC37A7
    mov ebx, 0xFECB90FE
    mov ecx, 0x828203B0
    mov edx, 0xEFA07442
    push dword 0x906
    popfd
    cmp bx, [0x4233C]
    invlpg [esi + 54]
    neg byte [esi + 54]
    add word [0x42352], 85
    mov [0x42376], bx
    mov bl, [ebp + 22]
    sub ah, [esi + 12]
    mov [esi + 16], eax
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4233C
    mov ecx, 2
    call hsh
    mov edi, 0x42350
    mov ecx, 2
    call hsh
    mov edi, 0x42374
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs30:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x09D8A684
    mov ebx, 0x21E38E22
    mov ecx, 0x0E072FFA
    mov edx, 0x3D57817E
    push dword 0x943
    popfd
    js .k1679
    push ebx
    push ebx
    push eax
    adc eax, ecx
    pop eax
    pop eax
    pop ecx
.k1679:
    sub byte [0x4239A], -1
    sub [0x423B0], ecx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42398
    mov ecx, 2
    call hsh
    mov edi, 0x423B0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs31:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xF8CBE57E
    mov ebx, 0xF1E8FEB7
    mov ecx, 0x279A5462
    mov edx, 0x3C8C968E
    push dword 0x1C3
    popfd
    lock dec dword [0x423D6]
    sbb [0x423F7], cl
    setc ah
    invlpg [0x4241C]
    adc word [0x4241C], -1
    add edx, ebx
    mov [0x42434], cx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x423D4
    mov ecx, 2
    call hsh
    mov edi, 0x423F4
    mov ecx, 2
    call hsh
    mov edi, 0x4241C
    mov ecx, 2
    call hsh
    mov edi, 0x42434
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs32:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xB54CF2B9
    mov ebx, 0x38AB8F2B
    mov ecx, 0xC1C721EE
    mov edx, 0x93D108CE
    push dword 0x983
    popfd
    mov dx, [ebp + 44]
    not dword [0x4245C]
    adc [ebp + 20], bx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4245C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs33:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x2CC5B92E
    mov ebx, 0xF1DA2E23
    mov ecx, 0xBE619916
    mov edx, 0xCE17B529
    push dword 0x113
    popfd
    mov [0x42476], al
    mov eax, [esi + 44]
    not word [esi + 35]
    or dword [0x4249F], 5
    mov [esi + 19], bh
    mov [esi + 34], ax
    rcl ecx, 1
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42474
    mov ecx, 2
    call hsh
    mov edi, 0x4249C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs34:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x11943571
    mov ebx, 0x4E54A444
    mov ecx, 0xB243DA99
    mov edx, 0xF9C87022
    push dword 0x1C3
    popfd
    mov [0x424B4], edx
    push edx
    mov [esi + 48], dh
    pop edx
    not dword [ebp + 19]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x424B4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs35:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x126FF388
    mov ebx, 0x81A4EE32
    mov ecx, 0x4AEDFD46
    mov edx, 0xB6CDEDC7
    push dword 0x193
    popfd
    add dword [esi + 0], 85
    adc [esi + 7], dx
    rcl ebx, 1
    xor word [0x424DE], 19442
    setc al
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x424DC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs36:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x28D43083
    mov ebx, 0xA9975933
    mov ecx, 0x176A3FDB
    mov edx, 0x7AAB8BB0
    push dword 0x147
    popfd
    sbb [esi + 46], cl
    mov [ebp + 30], ax
    inc byte [0x424FD]
    add dx, [0x4251C]
    or word [ebp + 18], 85
    sub [0x42532], bx
    add eax, edx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x424FC
    mov ecx, 2
    call hsh
    mov edi, 0x4251C
    mov ecx, 2
    call hsh
    mov edi, 0x42530
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs37:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xDD53CC44
    mov ebx, 0x6018CFA0
    mov ecx, 0x9B8676B2
    mov edx, 0x6350CB45
    push dword 0x983
    popfd
    mov [esi + 26], ch
    adc [0x42550], ax
    mov bh, [esi + 14]
    mov [esi + 10], cx
    or byte [0x42574], 45
    jbe .k2061
    push eax
    inc word [esi + 18]
    pop edx
.k2061:
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42550
    mov ecx, 2
    call hsh
    mov edi, 0x42574
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs38:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE2CF9978
    mov ebx, 0x62ED9B0C
    mov ecx, 0xBA99F528
    mov edx, 0xFE5EEFA6
    push dword 0x192
    popfd
    mov ecx, [esi + 4]
    sbb [0x42593], cl
    inc byte [0x425B3]
    sub dword [0x425D4], 5
    add dword [esi + 43], -1
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42590
    mov ecx, 2
    call hsh
    mov edi, 0x425B0
    mov ecx, 2
    call hsh
    mov edi, 0x425D4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs39:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x9E056A96
    mov ebx, 0xC919C0B1
    mov ecx, 0x050AFCFF
    mov edx, 0x41F2F34F
    push dword 0x1D6
    popfd
    and [esi + 42], bx
    or [0x425F2], cl
    mov [esi + 6], bx
    adc [ebp + 57], bl
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x425F0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs40:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x2B9BC7A3
    mov ebx, 0xC8AA9985
    mov ecx, 0x37EFEB6A
    mov edx, 0x088BAE63
    push dword 0x1C2
    popfd
    rcl ecx, 1
    fild dword [0x42619]
    dec dword [0x4263C]
    fmul st0
    fistp dword [ebp + 36]
    add dword [ebp + 36], ebx
    add [0x4265A], ax
    sbb eax, 3
    add dl, [0x42678]
    or byte [esi + 25], 5
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42618
    mov ecx, 2
    call hsh
    mov edi, 0x4263C
    mov ecx, 2
    call hsh
    mov edi, 0x42658
    mov ecx, 2
    call hsh
    mov edi, 0x42678
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs41:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x5CFB98A3
    mov ebx, 0x75265D89
    mov ecx, 0xEE98B526
    mov edx, 0x44B37E4B
    push dword 0x1C6
    popfd
    lea eax, [ecx + ecx]
    inc word [0x42696]
    and byte [0x426BB], 5
    push edx
    mov [esi + 53], ebx
    pop edx
    lock neg byte [esi + 15]
    and [ebp + 28], ecx
    lock inc dword [0x426D8]
    adc ecx, eax
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42694
    mov ecx, 2
    call hsh
    mov edi, 0x426B8
    mov ecx, 2
    call hsh
    mov edi, 0x426D8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs42:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x186D3467
    mov ebx, 0xFAE84327
    mov ecx, 0x0F30F9B6
    mov edx, 0xAEB55DFE
    push dword 0x197
    popfd
    xor ecx, [0x426F2]
    neg word [0x4271F]
    sbb [0x42732], ah
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x426F0
    mov ecx, 2
    call hsh
    mov edi, 0x4271C
    mov ecx, 2
    call hsh
    mov edi, 0x42730
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs43:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x682D5DA1
    mov ebx, 0x4BF157BE
    mov ecx, 0x5B8EF72D
    mov edx, 0x4B9860BE
    push dword 0x187
    popfd
    or [esi + 24], ecx
    dec byte [ebp + 44]
    mov [esi + 48], ebx
    lock sbb [esi + 48], cl
    add edx, ecx
    rcl ecx, 1
    inc dword [0x42754]
    and [ebp + 11], dh
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42754
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs44:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x113EC472
    mov ebx, 0x0C4252EA
    mov ecx, 0x6BF849FE
    mov edx, 0xFD1829B0
    push dword 0x146
    popfd
    or [0x4277B], eax
    mov ebx, [ebp + 30]
    mov dl, [ebp + 53]
    sub dh, [esi + 1]
    inc edx
    inc word [0x42792]
    mov [0x427BC], bx
    not word [0x427D0]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42778
    mov ecx, 2
    call hsh
    mov edi, 0x42790
    mov ecx, 2
    call hsh
    mov edi, 0x427BC
    mov ecx, 2
    call hsh
    mov edi, 0x427D0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs45:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xD81630DF
    mov ebx, 0xE1047C64
    mov ecx, 0x8FB01EF0
    mov edx, 0x627F17FB
    push dword 0x982
    popfd
    add [esi + 35], ebx
    or [0x42FFC], edx
    push ecx
    push ebx
    not dword [ebp + 24]
    pop ecx
    pop eax
    add dword [esi + 42], 85
    lea eax, [ecx + ebx]
    inc eax
    lock add [esi + 40], dx
    add eax, ecx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x42FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs46:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x755FBB52
    mov ebx, 0xBF54A9FB
    mov ecx, 0x1CDF4570
    mov edx, 0x38479F0C
    push dword 0x113
    popfd
    sbb byte [0x43010], -1
    fild dword [ebp + 0]
    lea ebx, [eax + ebx]
    fmul st0
    fistp dword [esi + 21]
    sbb edx, 3
    mov [0x4303C], ecx
    add [esi + 12], edx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x43010
    mov ecx, 2
    call hsh
    mov edi, 0x4303C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs47:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA747FAAF
    mov ebx, 0x336C1C8C
    mov ecx, 0xEB9270D6
    mov edx, 0xB2E74A92
    push dword 0x942
    popfd
    mov [ebp + 16], ah
    dec byte [0x4305C]
    adc edx, eax
    adc al, [0x4307D]
    add edx, ebx
    add word [0x43090], 85
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4305C
    mov ecx, 2
    call hsh
    mov edi, 0x4307C
    mov ecx, 2
    call hsh
    mov edi, 0x43090
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs48:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xD79ABA9D
    mov ebx, 0xA1429FFD
    mov ecx, 0x1D872047
    mov edx, 0x3C8AA578
    push dword 0x903
    popfd
    mov [esi + 29], ch
    sub cx, [esi + 46]
    inc eax
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs49:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xE46EBD1B
    mov ebx, 0x865E2870
    mov ecx, 0x0D3AAC92
    mov edx, 0xF7E0C2BE
    push dword 0x182
    popfd
    push ecx
    lock neg word [0x430B0]
    pop ecx
    sbb edx, 3
    mov eax, [0x430D8]
    cmp ah, [esi + 24]
    sub bl, [ebp + 10]
    mov [ebp + 56], ah
    neg dword [0x430F3]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x430B0
    mov ecx, 2
    call hsh
    mov edi, 0x430D8
    mov ecx, 2
    call hsh
    mov edi, 0x430F0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs50:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x1D169E19
    mov ebx, 0x152F87E4
    mov ecx, 0x8260A02E
    mov edx, 0x2323C7D1
    push dword 0x9C7
    popfd
    rcl ebx, 1
    invlpg [0x43115]
    and [0x43115], cx
    or [0x43138], bx
    neg byte [0x4315E]
    invlpg [esi + 22]
    neg word [esi + 22]
    mov [esi + 5], dh
    add [0x43171], bh
    sub word [esi + 32], 5
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x43114
    mov ecx, 2
    call hsh
    mov edi, 0x43138
    mov ecx, 2
    call hsh
    mov edi, 0x4315C
    mov ecx, 2
    call hsh
    mov edi, 0x43170
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs51:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xF1789803
    mov ebx, 0xC82D501C
    mov ecx, 0x5A6A0B6B
    mov edx, 0x1F9F1298
    push dword 0x956
    popfd
    sbb [0x4319E], dx
    mov [esi + 51], bh
    adc [0x431B0], ebx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4319C
    mov ecx, 2
    call hsh
    mov edi, 0x431B0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs52:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xB24D3E96
    mov ebx, 0x60CBFF98
    mov ecx, 0xA3F891ED
    mov edx, 0x22759A84
    push dword 0x957
    popfd
    invlpg [esi + 28]
    not dword [esi + 28]
    adc al, [0x431DC]
    mov ax, [esi + 41]
    sub [esi + 20], bh
    add cl, [ebp + 48]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x431DC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs53:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xF6297CFE
    mov ebx, 0xE5425884
    mov ecx, 0x6CC6EF6F
    mov edx, 0xCE0B405D
    push dword 0x903
    popfd
    xor dx, [0x431F2]
    lock or byte [0x43219], 5
    add byte [0x43238], 5
    mov ax, [0x4325B]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x431F0
    mov ecx, 2
    call hsh
    mov edi, 0x43218
    mov ecx, 2
    call hsh
    mov edi, 0x43238
    mov ecx, 2
    call hsh
    mov edi, 0x43258
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs54:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x742B551D
    mov ebx, 0x7EDA350C
    mov ecx, 0x19B8475C
    mov edx, 0x693E04B8
    push dword 0x197
    popfd
    jnz .k3004
    adc dword [0x4327C], 1
.k3004:
    setc bh
    sbb [esi + 12], ecx
    push ecx
    push ebx
    adc eax, [0x43290]
    pop eax
    pop ecx
    adc dword [ebp + 36], 85
    lea edx, [ecx + ebx]
    lea eax, [edx + eax]
    invlpg [esi + 12]
    sub dword [esi + 12], -1
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4327C
    mov ecx, 2
    call hsh
    mov edi, 0x43290
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs55:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xAC8B290F
    mov ebx, 0x32A0D38D
    mov ecx, 0x10121330
    mov edx, 0x6A032520
    push dword 0x913
    popfd
    adc dword [0x432B8], 85
    mov [ebp + 36], dl
    lock adc byte [0x432D1], -1
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x432B8
    mov ecx, 2
    call hsh
    mov edi, 0x432D0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs56:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xC023197C
    mov ebx, 0x8E88B9B4
    mov ecx, 0x78A2E93E
    mov edx, 0x541C93CB
    push dword 0x956
    popfd
    sub [ebp + 2], dh
    xor word [esi + 3], -1
    adc byte [0x432FF], 1
    neg byte [ebp + 24]
    add edx, eax
    and [esi + 44], bl
    dec byte [0x43311]
    xor [0x43332], cx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x432FC
    mov ecx, 2
    call hsh
    mov edi, 0x43310
    mov ecx, 2
    call hsh
    mov edi, 0x43330
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs57:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x089F3221
    mov ebx, 0x84185A65
    mov ecx, 0x1BA2FF55
    mov edx, 0x29D902A0
    push dword 0x957
    popfd
    sbb [esi + 34], cx
    invlpg [ebp + 56]
    and [ebp + 56], al
    cmp al, [ebp + 29]
    mov [0x43354], ebx
    xor bx, [ebp + 28]
    neg word [ebp + 24]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x43354
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs58:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x0C0BDF0E
    mov ebx, 0x321B0FD8
    mov ecx, 0x24463FBC
    mov edx, 0x2F03C89B
    push dword 0x9D6
    popfd
    lock not byte [0x4337C]
    mov [ebp + 54], ah
    and [0x4339C], bh
    sub ecx, [0x433B4]
    add [ebp + 31], cx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4337C
    mov ecx, 2
    call hsh
    mov edi, 0x4339C
    mov ecx, 2
    call hsh
    mov edi, 0x433B4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs59:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x93E2912C
    mov ebx, 0x34EDB445
    mov ecx, 0x23C059D7
    mov edx, 0x69154756
    push dword 0x187
    popfd
    adc bx, [ebp + 2]
    fild dword [0x433D0]
    lock not word [0x433F8]
    fistp dword [0x4341C]
    adc edx, [0x43438]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x433D0
    mov ecx, 2
    call hsh
    mov edi, 0x433F8
    mov ecx, 2
    call hsh
    mov edi, 0x4341C
    mov ecx, 2
    call hsh
    mov edi, 0x43438
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs60:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE369A770
    mov ebx, 0xB09CA4B0
    mov ecx, 0xFB9F6025
    mov edx, 0x8A9BF91D
    push dword 0x9C2
    popfd
    mov [ebp + 2], bx
    sub [ebp + 2], ebx
    and [0x43450], eax
    adc eax, [esi + 56]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x43450
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs61:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x74916C35
    mov ebx, 0x23A80715
    mov ecx, 0x19F94F76
    mov edx, 0xF4E5B6BE
    push dword 0x953
    popfd
    setc al
    and dword [esi + 8], 85
    mov [ebp + 40], cx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs62:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x30CA3EF3
    mov ebx, 0x236A8D7B
    mov ecx, 0xD6BE9B34
    mov edx, 0xB35E53A0
    push dword 0x942
    popfd
    rcl ebx, 1
    sbb ecx, 3
    and [0x43474], cl
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x43474
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs63:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x546D64FA
    mov ebx, 0x4A574CB8
    mov ecx, 0x16C827A7
    mov edx, 0x1A54FAD0
    push dword 0x1D7
    popfd
    sub [0x4349C], ax
    mov bx, [ebp + 6]
    adc eax, ecx
    add [0x434BB], bh
    sub dword [0x434DC], 1
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4349C
    mov ecx, 2
    call hsh
    mov edi, 0x434B8
    mov ecx, 2
    call hsh
    mov edi, 0x434DC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs64:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x349ED3C9
    mov ebx, 0xC3C7CE09
    mov ecx, 0x642989D3
    mov edx, 0x1510AF90
    push dword 0x1C2
    popfd
    adc ebx, ecx
    mov [0x434FD], ch
    mov ch, [0x43513]
    jz .k3539
    adc cl, [0x43538]
.k3539:
    sub [esi + 39], eax
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x434FC
    mov ecx, 2
    call hsh
    mov edi, 0x43510
    mov ecx, 2
    call hsh
    mov edi, 0x43538
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs65:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x9F3347DB
    mov ebx, 0x3A6CD6A8
    mov ecx, 0x6BCDB4D5
    mov edx, 0xC317720F
    push dword 0x187
    popfd
    xor dword [0x43554], 14146
    neg byte [ebp + 7]
    mov [0x4357C], ax
    and [0x4359A], dx
    mov [esi + 9], dl
    add ecx, edx
    add [esi + 40], ecx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x43554
    mov ecx, 2
    call hsh
    mov edi, 0x4357C
    mov ecx, 2
    call hsh
    mov edi, 0x43598
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs66:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x7EF20A2A
    mov ebx, 0xD64B85A2
    mov ecx, 0x1EADC789
    mov edx, 0xA3D84413
    push dword 0x9C3
    popfd
    jz .k3651
    mov [esi + 35], bx
.k3651:
    add edx, ecx
    setc cl
    mov [esi + 4], bx
    and word [esi + 56], 85
    adc dword [ebp + 32], -1
    adc dword [0x435B8], -1
    mov [ebp + 20], dx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x435B8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs67:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xB1FBA0B4
    mov ebx, 0xB4D07BC9
    mov ecx, 0xB569ADAD
    mov edx, 0xEA5F6940
    push dword 0x153
    popfd
    jno .k3706
    not dword [esi + 57]
.k3706:
    mov [esi + 2], dl
    inc word [0x435D0]
    and dword [0x435F4], 5
    xor [0x43610], al
    add eax, eax
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x435D0
    mov ecx, 2
    call hsh
    mov edi, 0x435F4
    mov ecx, 2
    call hsh
    mov edi, 0x43610
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs68:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x35864E8D
    mov ebx, 0xFA020BA2
    mov ecx, 0x345FEA7A
    mov edx, 0x3E6FCBFE
    push dword 0x997
    popfd
    sub bx, [0x4363E]
    mov eax, [esi + 43]
    rcl ebx, 1
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4363C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs69:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x5490C3ED
    mov ebx, 0x661F37D5
    mov ecx, 0xFF469B42
    mov edx, 0x92756EC1
    push dword 0x916
    popfd
    and [ebp + 4], eax
    or [0x43657], bl
    add ebx, [esi + 20]
    add byte [0x43676], 85
    jc .k3817
    add ebx, [esi + 40]
.k3817:
    mov dl, [0x43694]
    jz .k3821
    push eax
    sub word [esi + 18], 85
    pop ecx
.k3821:
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x43654
    mov ecx, 2
    call hsh
    mov edi, 0x43674
    mov ecx, 2
    call hsh
    mov edi, 0x43694
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs70:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE4843D39
    mov ebx, 0x4BE195D2
    mov ecx, 0xDC1A58CE
    mov edx, 0x2059AFE5
    push dword 0x106
    popfd
    rcl ecx, 1
    and word [0x436B8], 1
    xor [esi + 20], ecx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x436B8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs71:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x64992B72
    mov ebx, 0x51C705B8
    mov ecx, 0x233210A2
    mov edx, 0x5DF92587
    push dword 0x996
    popfd
    mov ecx, [0x436DC]
    xor word [esi + 28], 10022
    sub dword [esi + 0], 5
    not dword [0x436F1]
    mov [0x43FF6], ch
    mov ax, [esi + 54]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x436DC
    mov ecx, 2
    call hsh
    mov edi, 0x436F0
    mov ecx, 2
    call hsh
    mov edi, 0x43FF4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs72:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xEF2A9DF2
    mov ebx, 0x4B96D23A
    mov ecx, 0xA5F78B9A
    mov edx, 0x70C6E907
    push dword 0x146
    popfd
    invlpg [esi + 6]
    adc [esi + 6], dh
    jc .k3982
    xor [ebp + 15], ah
.k3982:
    add eax, ecx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs73:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x2885989B
    mov ebx, 0x6B3AFA94
    mov ecx, 0xD6799536
    mov edx, 0x7644E0EC
    push dword 0x993
    popfd
    rcl eax, 1
    lea edx, [eax + eax]
    add [0x4401C], ah
    adc [esi + 48], ebx
    and word [ebp + 4], 5
    sbb edx, 3
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4401C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs74:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xA7389D63
    mov ebx, 0x4967C7F7
    mov ecx, 0xB724A7DC
    mov edx, 0x58E07E38
    push dword 0x157
    popfd
    adc [ebp + 40], ecx
    xor [0x44030], edx
    adc ecx, eax
    mov [esi + 2], bx
    or dword [0x44050], 85
    or [0x4407C], ebx
    sbb byte [ebp + 52], 5
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44030
    mov ecx, 2
    call hsh
    mov edi, 0x44050
    mov ecx, 2
    call hsh
    mov edi, 0x4407C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs75:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA52E735C
    mov ebx, 0xF5BD977A
    mov ecx, 0x4F875C36
    mov edx, 0x4B2458CF
    push dword 0x993
    popfd
    inc word [0x44097]
    mov [esi + 8], ch
    sub cx, [0x440B8]
    add byte [esi + 25], 85
    and byte [ebp + 15], 85
    fild dword [0x440D8]
    neg word [0x440F0]
    fmul st0
    fistp dword [0x44114]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44094
    mov ecx, 2
    call hsh
    mov edi, 0x440B8
    mov ecx, 2
    call hsh
    mov edi, 0x440D8
    mov ecx, 2
    call hsh
    mov edi, 0x440F0
    mov ecx, 2
    call hsh
    mov edi, 0x44114
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs76:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x77CB51FD
    mov ebx, 0xDE61EDE9
    mov ecx, 0x6483F4AA
    mov edx, 0xECD5ACD1
    push dword 0x1D7
    popfd
    neg word [esi + 4]
    sbb [0x44137], edx
    mov [ebp + 6], cx
    sbb [0x44152], cx
    add dword [0x4417C], -1
    sub [esi + 56], ecx
    mov [0x44190], ebx
    sub [0x441B0], ebx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44134
    mov ecx, 2
    call hsh
    mov edi, 0x44150
    mov ecx, 2
    call hsh
    mov edi, 0x4417C
    mov ecx, 2
    call hsh
    mov edi, 0x44190
    mov ecx, 2
    call hsh
    mov edi, 0x441B0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs77:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x73BBBF36
    mov ebx, 0x027A4CE2
    mov ecx, 0x6F419164
    mov edx, 0xA53109C5
    push dword 0x952
    popfd
    dec word [0x441DE]
    rcl ebx, 1
    xor [esi + 34], ebx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x441DC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs78:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xB52C19C9
    mov ebx, 0x8A13B6ED
    mov ecx, 0xDF227457
    mov edx, 0x9BD0FF12
    push dword 0x1C3
    popfd
    sbb dword [ebp + 40], 5591
    lea eax, [edx + edx]
    rcl ecx, 1
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs79:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x3D297B56
    mov ebx, 0xD6F4B9CF
    mov ecx, 0xBBFA34BF
    mov edx, 0xCD573DDA
    push dword 0x103
    popfd
    adc ecx, ebx
    lock or [0x441F8], ax
    sbb dword [0x44213], 19469
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x441F8
    mov ecx, 2
    call hsh
    mov edi, 0x44210
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs80:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA7126EA1
    mov ebx, 0x7CC476A9
    mov ecx, 0x7D9070CD
    mov edx, 0x59898EF4
    push dword 0x913
    popfd
    mov [esi + 16], ax
    mov [esi + 1], al
    mov [esi + 43], ebx
    sub [esi + 43], ax
    jc .k4410
    lock dec word [0x44237]
.k4410:
    sub al, [esi + 42]
    mov [esi + 16], bx
    cmp ch, [0x44255]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44234
    mov ecx, 2
    call hsh
    mov edi, 0x44254
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs81:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x340EFC63
    mov ebx, 0x11ED0E50
    mov ecx, 0xC2B65FB6
    mov edx, 0x0A705D2C
    push dword 0x993
    popfd
    mov [ebp + 8], edx
    inc byte [0x44274]
    sub ecx, [ebp + 56]
    xor byte [esi + 26], 80
    xor bx, [esi + 12]
    fild dword [esi + 32]
    mov [0x4429F], cl
    fistp dword [0x442B0]
    add dword [0x442B0], ebx
    mov [0x442D8], ebx
    mov ecx, [0x442F7]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44274
    mov ecx, 2
    call hsh
    mov edi, 0x4429C
    mov ecx, 2
    call hsh
    mov edi, 0x442B0
    mov ecx, 2
    call hsh
    mov edi, 0x442D8
    mov ecx, 2
    call hsh
    mov edi, 0x442F4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs82:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x9945CBBC
    mov ebx, 0x354C99C5
    mov ecx, 0xE7C1B69E
    mov edx, 0x89FFFE41
    push dword 0x102
    popfd
    dec byte [esi + 28]
    mov [0x44314], edx
    rcl eax, 1
    rcl ebx, 1
    push edx
    inc dword [0x44330]
    pop ebx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44314
    mov ecx, 2
    call hsh
    mov edi, 0x44330
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs83:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x2A47E794
    mov ebx, 0x3AEC2DF9
    mov ecx, 0x48CFC4E1
    mov edx, 0x8BBECD8D
    push dword 0x1D2
    popfd
    neg byte [ebp + 16]
    dec dword [ebp + 54]
    sbb eax, 3
    lock neg dword [esi + 20]
    neg dword [0x44358]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44358
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs84:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x2F78B30E
    mov ebx, 0x92EAB4EE
    mov ecx, 0xE4760653
    mov edx, 0x9B29C256
    push dword 0x117
    popfd
    sbb [esi + 56], edx
    adc ebx, eax
    sub dx, [ebp + 0]
    neg word [ebp + 4]
    fild dword [ebp + 4]
    and word [0x4437F], 5
    fistp dword [ebp + 39]
    add dword [ebp + 39], ebx
    inc dword [0x44394]
    sbb dword [esi + 8], 85
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4437C
    mov ecx, 2
    call hsh
    mov edi, 0x44394
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs85:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xC9D893DE
    mov ebx, 0xCC3E92BD
    mov ecx, 0x5E835CB9
    mov edx, 0xE626E2CD
    push dword 0x9D2
    popfd
    xor [esi + 14], dx
    rcl ecx, 1
    or dword [0x443BC], -1
    cmp dl, [esi + 53]
    mov [0x443DC], ebx
    inc word [0x443FC]
    mov [esi + 14], bx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x443BC
    mov ecx, 2
    call hsh
    mov edi, 0x443DC
    mov ecx, 2
    call hsh
    mov edi, 0x443FC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs86:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x1EA42704
    mov ebx, 0x90C06643
    mov ecx, 0xDD2B8E09
    mov edx, 0x97629B54
    push dword 0x142
    popfd
    or [0x44416], cx
    adc ebx, ecx
    sbb [ebp + 13], ch
    sbb [esi + 52], eax
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44414
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs87:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xDAFF06B1
    mov ebx, 0x10990891
    mov ecx, 0xF29D53FD
    mov edx, 0x61075041
    push dword 0x186
    popfd
    lock and word [0x44436], 1
    xor byte [0x44455], 1
    rcl edx, 1
    add eax, ebx
    adc [0x44474], dh
    neg byte [0x44490]
    jno .k4803
    cmp edx, [esi + 8]
.k4803:
    or dword [ebp + 4], 5
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44434
    mov ecx, 2
    call hsh
    mov edi, 0x44454
    mov ecx, 2
    call hsh
    mov edi, 0x44474
    mov ecx, 2
    call hsh
    mov edi, 0x44490
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs88:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x3BADFFF3
    mov ebx, 0x38FD8FC8
    mov ecx, 0xA66EC2FC
    mov edx, 0x818D7793
    push dword 0x196
    popfd
    cmp ebx, [esi + 32]
    rcl ebx, 1
    add dword [0x444B8], -1
    fild dword [0x444DC]
    push eax
    mov [0x444FD], dh
    pop ecx
    fistp dword [esi + 43]
    add dx, [0x44514]
    jz .k4869
    add dword [0x4453C], 20668
.k4869:
    dec byte [0x44552]
    sub ecx, [esi + 55]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x444B8
    mov ecx, 2
    call hsh
    mov edi, 0x444DC
    mov ecx, 2
    call hsh
    mov edi, 0x444FC
    mov ecx, 2
    call hsh
    mov edi, 0x44514
    mov ecx, 2
    call hsh
    mov edi, 0x4453C
    mov ecx, 2
    call hsh
    mov edi, 0x44550
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs89:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x859E704A
    mov ebx, 0x8ABA24D5
    mov ecx, 0xF16E2E1A
    mov edx, 0xB84D1825
    push dword 0x912
    popfd
    lea eax, [eax + ebx]
    and dword [ebp + 38], -1
    cmp eax, [ebp + 48]
    invlpg [esi + 14]
    add word [esi + 14], 5
    inc eax
    mov [esi + 35], bh
    add ecx, edx
    add byte [0x4457E], 117
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4457C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs90:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x4025B258
    mov ebx, 0x9A396C8C
    mov ecx, 0xAC17D828
    mov edx, 0xAF1DAF8B
    push dword 0x986
    popfd
    fild dword [esi + 24]
    xor byte [0x4459B], 1
    fistp dword [esi + 45]
    add dword [esi + 45], ebx
    add [0x445BC], eax
    lock dec byte [0x445D5]
    xor [esi + 27], ax
    mov [esi + 55], cx
    neg byte [0x445F4]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44598
    mov ecx, 2
    call hsh
    mov edi, 0x445BC
    mov ecx, 2
    call hsh
    mov edi, 0x445D4
    mov ecx, 2
    call hsh
    mov edi, 0x445F4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs91:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x42ED9D43
    mov ebx, 0x432A9E6E
    mov ecx, 0x8715452D
    mov edx, 0xD63D47D3
    push dword 0x957
    popfd
    mov ebx, [0x44614]
    sbb [0x4463C], ebx
    xor byte [esi + 16], -1
    neg dword [0x44658]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44614
    mov ecx, 2
    call hsh
    mov edi, 0x4463C
    mov ecx, 2
    call hsh
    mov edi, 0x44658
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs92:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x176A321B
    mov ebx, 0x51A2A1E6
    mov ecx, 0x291B4C5F
    mov edx, 0xB7BC2BD4
    push dword 0x992
    popfd
    not dword [0x44FFC]
    adc ax, [ebp + 36]
    lock add [0x4501C], eax
    mov [esi + 46], ax
    lock not dword [esi + 30]
    dec dword [0x45034]
    mov [esi + 44], ebx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x44FFC
    mov ecx, 2
    call hsh
    mov edi, 0x4501C
    mov ecx, 2
    call hsh
    mov edi, 0x45034
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs93:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x9E9A8003
    mov ebx, 0xA305F5A2
    mov ecx, 0x5807ABAD
    mov edx, 0xD2C9A158
    push dword 0x146
    popfd
    mov [esi + 52], bx
    and [ebp + 15], dh
    sbb [ebp + 32], al
    jnc .k5164
    mov [ebp + 14], ax
.k5164:
    mov cx, [esi + 18]
    adc word [esi + 38], 16471
    neg dword [0x45059]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x45058
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs94:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xC4B5F36C
    mov ebx, 0xB557F490
    mov ecx, 0xE26BB504
    mov edx, 0x02E0989E
    push dword 0x957
    popfd
    xor [0x45FF1], al
    mov [esi + 41], cl
    adc word [esi + 45], 5
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x45FF0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs95:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xEB545CB9
    mov ebx, 0xC31166EE
    mov ecx, 0x9D33BB69
    mov edx, 0x9CAD22A4
    push dword 0x983
    popfd
    lock xor [esi + 0], ah
    not byte [0x46014]
    jnz .k5264
    sbb eax, 3
.k5264:
    mov [esi + 0], edx
    fild dword [ebp + 0]
    push edx
    or word [esi + 7], 85
    pop ecx
    fmul st0
    fistp dword [ebp + 20]
    add dword [ebp + 20], ebx
    dec word [0x4603C]
    add [0x46058], eax
    neg dword [ebp + 44]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4603C
    mov ecx, 2
    call hsh
    mov edi, 0x46058
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs96:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x63A3BB6A
    mov ebx, 0x768D7995
    mov ecx, 0x6D62566C
    mov edx, 0xB8A4FCAC
    push dword 0x1D7
    popfd
    fild dword [ebp + 56]
    not word [esi + 36]
    fistp dword [esi + 28]
    add dword [esi + 28], ebx
    neg word [ebp + 54]
    sub dword [esi + 12], -1
    xor dword [ebp + 4], 29328
    mov [esi + 49], bl
    mov [ebp + 28], edx
    inc eax
    inc word [esi + 16]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs97:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x5BED6C63
    mov ebx, 0x63E5E0FA
    mov ecx, 0x9ADBC027
    mov edx, 0x8B0D33FB
    push dword 0x9C7
    popfd
    mov [esi + 47], ecx
    inc edx
    sbb dword [ebp + 4], 1
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs98:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x5F5B08DA
    mov ebx, 0x4CF2D162
    mov ecx, 0x493B09E7
    mov edx, 0xF59D4C16
    push dword 0x107
    popfd
    fild dword [esi + 52]
    push eax
    dec byte [esi + 17]
    pop eax
    fistp dword [ebp + 36]
    mov [ebp + 0], dx
    add word [0x46074], -1
    or byte [0x4609F], 85
    lea edx, [ecx + ebx]
    lea edx, [edx + ebx]
    xor byte [0x460BE], 30
    sub [esi + 40], ebx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x46074
    mov ecx, 2
    call hsh
    mov edi, 0x4609C
    mov ecx, 2
    call hsh
    mov edi, 0x460BC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs99:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xED475E5B
    mov ebx, 0x33671427
    mov ecx, 0x81D9EAC9
    mov edx, 0x8AF1DC1A
    push dword 0x996
    popfd
    fild dword [ebp + 53]
    adc ecx, [0x460D8]
    fmul st0
    fistp dword [ebp + 42]
    add dword [ebp + 42], ebx
    mov [esi + 11], dx
    neg dword [0x460F1]
    mov [esi + 8], eax
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x460D8
    mov ecx, 2
    call hsh
    mov edi, 0x460F0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs100:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x1E59FC24
    mov ebx, 0x89CA3859
    mov ecx, 0xD105CBB7
    mov edx, 0xB1CC667E
    push dword 0x953
    popfd
    dec byte [esi + 8]
    add dword [ebp + 12], 18715
    xor [0x46114], ecx
    add [esi + 52], ebx
    xor eax, [0x46137]
    and [0x4615B], al
    add [0x4617C], ax
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x46114
    mov ecx, 2
    call hsh
    mov edi, 0x46134
    mov ecx, 2
    call hsh
    mov edi, 0x46158
    mov ecx, 2
    call hsh
    mov edi, 0x4617C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs101:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x45E8F3CD
    mov ebx, 0xA7DA3448
    mov ecx, 0x211932A8
    mov edx, 0x440E22E5
    push dword 0x116
    popfd
    xor bx, [esi + 18]
    add ebx, ebx
    inc dword [ebp + 1]
    rcl edx, 1
    sub edx, [0x46194]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x46194
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs102:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x86271678
    mov ebx, 0xCB7DEA9E
    mov ecx, 0x1D37F668
    mov edx, 0xAF077DC2
    push dword 0x187
    popfd
    rcl edx, 1
    sub [0x461BE], bx
    lock adc dword [0x461D4], 1
    fild dword [ebp + 49]
    or [0x461F6], dl
    fistp dword [ebp + 32]
    add dword [ebp + 32], ebx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x461BC
    mov ecx, 2
    call hsh
    mov edi, 0x461D4
    mov ecx, 2
    call hsh
    mov edi, 0x461F4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs103:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x96A1C9DE
    mov ebx, 0xEAF21CD0
    mov ecx, 0x5B86CC0C
    mov edx, 0x7E783F1F
    push dword 0x196
    popfd
    mov dh, [esi + 31]
    sbb byte [0x46210], 1
    or [0x4623A], bx
    jnc .k5715
    dec byte [ebp + 44]
.k5715:
    cmp cx, [0x46258]
    sub [0x46272], bh
    setc dh
    mov [0x4629C], ax
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x46210
    mov ecx, 2
    call hsh
    mov edi, 0x46238
    mov ecx, 2
    call hsh
    mov edi, 0x46258
    mov ecx, 2
    call hsh
    mov edi, 0x46270
    mov ecx, 2
    call hsh
    mov edi, 0x4629C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs104:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x4853A210
    mov ebx, 0x824057D0
    mov ecx, 0xE50A1A33
    mov edx, 0x1937CA9D
    push dword 0x142
    popfd
    and dword [0x462BD], 85
    and [0x462D4], ebx
    mov [esi + 40], ecx
    neg byte [0x462F1]
    fild dword [ebp + 20]
    or [0x4631D], cl
    fistp dword [0x46338]
    add dword [0x46338], ebx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x462BC
    mov ecx, 2
    call hsh
    mov edi, 0x462D4
    mov ecx, 2
    call hsh
    mov edi, 0x462F0
    mov ecx, 2
    call hsh
    mov edi, 0x4631C
    mov ecx, 2
    call hsh
    mov edi, 0x46338
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs105:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE43D3F13
    mov ebx, 0x7F8301E5
    mov ecx, 0xA420DBA1
    mov edx, 0x009D5908
    push dword 0x992
    popfd
    push ebx
    mov [ebp + 47], dh
    pop ecx
    or [esi + 22], dx
    sbb ecx, 3
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs106:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xDD21FF32
    mov ebx, 0xC3F200F3
    mov ecx, 0x2B51542E
    mov edx, 0x9EC54BAF
    push dword 0x186
    popfd
    setc dl
    lea edx, [ecx + ebx]
    lea ecx, [edx + edx]
    sub dword [esi + 42], 25715
    jz .k5894
    add ecx, eax
.k5894:
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs107:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xD7C89689
    mov ebx, 0x5A8EDEE9
    mov ecx, 0x3853542F
    mov edx, 0xC83A0E5F
    push dword 0x107
    popfd
    sub [esi + 52], eax
    sub dword [0x4635E], -1
    invlpg [esi + 2]
    sub [esi + 2], ecx
    sbb byte [esi + 52], 1
    mov [esi + 44], edx
    lock adc [0x46378], al
    add ebx, [esi + 28]
    and [0x46392], bx
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x4635C
    mov ecx, 2
    call hsh
    mov edi, 0x46378
    mov ecx, 2
    call hsh
    mov edi, 0x46390
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs108:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x9444468D
    mov ebx, 0xA8469838
    mov ecx, 0xDF81EF97
    mov edx, 0xAE8EFB4C
    push dword 0x1C2
    popfd
    or [0x463BC], eax
    cmp eax, [0x463DA]
    jc .k6000
    lea ecx, [eax + ecx]
.k6000:
    invlpg [ebp + 30]
    inc word [ebp + 30]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x463BC
    mov ecx, 2
    call hsh
    mov edi, 0x463D8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    BEGIN
cs109:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x0018025F
    mov ebx, 0xB74BCCBF
    mov ecx, 0x4FA90F9B
    mov edx, 0xAEC6300E
    push dword 0x946
    popfd
    rcl eax, 1
    xor dx, [esi + 0]
    and dword [esi + 11], 5
    sub dword [ebp + 44], 5
    mov dx, [0x463FE]
    sub word [0x4641C], 15692
    adc ecx, ecx
    sub dl, [ebp + 58]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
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
    mov edi, 0x463FC
    mov ecx, 2
    call hsh
    mov edi, 0x4641C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C800]
    add esp, 36
    lidt [cs:idt_desc]

    mov al, 1
    out STATUS_PORT, al
    hlt
