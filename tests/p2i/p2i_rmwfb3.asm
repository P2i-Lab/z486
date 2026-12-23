; p2i_rmwfb3: random read-modify-writes with absent and read-only pages, CR0.WP (rmwfb). The words demanded are a real Intel processor's (i5,
; /dev/kvm).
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
; rv3_rmwp.inc: random read-modify-writes, seed 7305 (made by pm47/rev/R3/mkrmw.py)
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
irqh:                                       ; vector 20h
    push eax
    push ecx
    inc dword [ss:0x2C810]
    mov eax, [ss:0x2C810]
    and eax, 63
    or [ss:eax * 4 + 0x2C900], cl
    mov ecx, [ss:0x24000]
    mov al, 0x20
    pop ecx
    pop eax
    iretd
pfh:                                        ; the page fault: its code and address into a sum, the page mended
    push eax
    push ecx
    mov ecx, cr2
    mov eax, [ss:0x2C808]
    rol eax, 3
    add eax, ecx
    rol eax, 5
    or dword [esp + 8], 2                   ; (the write bit of an absent page under a read-modify-write: 0 here, 1 on the real one, as before)
    xor eax, [esp + 8]
    rol eax, 1
    add eax, [esp + 12]
    mov [ss:0x2C808], eax
    inc dword [ss:0x2C80C]
    cmp dword [ss:0x2C80C], 2000
    ja .stop
    mov eax, ecx
    shr ecx, 12
    and eax, 0xFFFFF000
    or eax, 3
    mov [ss:ecx * 4 + 0x1000], eax
    invlpg [ecx]
    mov ecx, cr2
    invlpg [ecx]
    pop ecx
    pop eax
    add esp, 4
    iretd
.stop:
    mov al, 1
    out STATUS_PORT, al
    hlt
align 4
ifd: dw 0x31 * 8 - 1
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
    cmp edi, 0x6F000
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
    mov eax, irqh
    mov [0x2D100], ax
    mov word [0x2D102], 8
    mov word [0x2D104], 0x8E00
    shr eax, 16
    mov [0x2D106], ax
    mov eax, pfh
    mov [0x2D070], ax
    mov word [0x2D072], 8
    mov word [0x2D074], 0x8E00
    shr eax, 16
    mov [0x2D076], ax
    mov dword [0x2C808], 0
    mov dword [0x2C80C], 0
    lidt [cs:ifd]
    mov dword [0x2C800], 0
    fninit
    mov eax, cr0
    or eax, 0x10000
    mov cr0, eax
    BEGIN
cs0:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xBD0AF5AA
    mov ebx, 0x9BF6A8FF
    mov ecx, 0xEB74B524
    mov edx, 0xCD1914CC
    push dword 0x843
    popfd
    neg dword [esi + 24]
    sbb edx, 3
    or byte [esi + 23], 85
    mov dword [0x1198], 0x66001
    invlpg [0x66000]
    sbb [0x667F8], bh
    setc ch
    invlpg [esi + 33]
    sbb byte [esi + 33], 24
    mov dword [0x1180], 0x60003
    invlpg [0x60000]
    not dword [0x60FFF]
    mov dword [0x1190], 0x64001
    invlpg [0x64000]
    adc [0x647F8], ch
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x60FFC
    mov ecx, 2
    call hsh
    mov edi, 0x647F8
    mov ecx, 2
    call hsh
    mov edi, 0x667F8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs1:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xBA0D85C0
    mov ebx, 0x7697F97E
    mov ecx, 0xFA89BC5C
    mov edx, 0x5CBAE2AF
    push dword 0xD7
    popfd
    fild dword [ebp + 44]
    mov bx, [esi + 50]
    fmul st0
    mov dword [0x1184], 0x0
    invlpg [0x61000]
    fistp dword [0x618C0]
    add dword [0x618C0], ebx
    dec dword [esi + 35]
    dec dword [esi + 12]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x618C0
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs2:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xEB5AD70C
    mov ebx, 0x2D9B2D7A
    mov ecx, 0xFEAC678E
    mov edx, 0xD03C8487
    push dword 0x853
    popfd
    mov dword [0x118C], 0x63001
    invlpg [0x63000]
    sub [0x63004], bx
    push ecx
    mov dword [0x119C], 0x0
    invlpg [0x67000]
    inc byte [0x67FFF]
    pop ecx
    adc ah, [esi + 35]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x63004
    mov ecx, 2
    call hsh
    mov edi, 0x67FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs3:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x65AFE412
    mov ebx, 0x0380138C
    mov ecx, 0x9924C981
    mov edx, 0x0EF4EBB9
    push dword 0x42
    popfd
    cmp edx, [esi + 51]
    not byte [ebp + 12]
    jnz .k188
    inc word [esi + 44]
.k188:
    adc word [esi + 28], -1
    add ebx, ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs4:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x34CE4D2E
    mov ebx, 0x8A4D4FA9
    mov ecx, 0x663B4338
    mov edx, 0xA6E3A5F6
    push dword 0x93
    popfd
    xor word [ebp + 12], -1
    mov [esi + 12], cx
    xor dword [esi + 18], 1
    adc ecx, edx
    adc [0x40009], bh
    dec byte [0x40020]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    mov edi, 0x40020
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs5:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x0D85597D
    mov ebx, 0x1C8E1BA3
    mov ecx, 0xFD2EB5BB
    mov edx, 0xAFE28A7A
    push dword 0x16
    popfd
    xor [ebp + 36], eax
    sbb [0x4004B], al
    mov dword [0x1188], 0x62001
    invlpg [0x62000]
    not word [0x62FFC]
    push ebx
    mov dword [0x119C], 0x67001
    invlpg [0x67000]
    sub [0x67000], cx
    pop edx
    mov dword [0x118C], 0x63001
    invlpg [0x63000]
    add dx, [0x63FFD]
    mov dword [0x1188], 0x62001
    invlpg [0x62000]
    mov [0x62004], cx
    inc word [0x40063]
    sub [esi + 48], ah
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    mov edi, 0x62004
    mov ecx, 2
    call hsh
    mov edi, 0x62FFC
    mov ecx, 2
    call hsh
    mov edi, 0x63FFC
    mov ecx, 2
    call hsh
    mov edi, 0x67000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs6:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xEE59B7DB
    mov ebx, 0xAF04B90A
    mov ecx, 0x4DD37963
    mov edx, 0xAD42FA0B
    push dword 0x47
    popfd
    jbe .k359
    push eax
    inc ecx
    pop edx
.k359:
    sbb ecx, 3
    mov dword [0x11A8], 0x0
    invlpg [0x6A000]
    invlpg [0x6A000]
    not byte [0x6A000]
    mov dword [0x1180], 0x60003
    invlpg [0x60000]
    neg dword [0x60000]
    add ecx, eax
    inc byte [esi + 2]
    mov dword [0x1190], 0x64001
    invlpg [0x64000]
    add dx, [0x64785]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x60000
    mov ecx, 2
    call hsh
    mov edi, 0x64784
    mov ecx, 2
    call hsh
    mov edi, 0x6A000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs7:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x9F9599CF
    mov ebx, 0x4FE0B537
    mov ecx, 0xA1DBAFFA
    mov edx, 0x12AC1048
    push dword 0x812
    popfd
    cmp bh, [esi + 34]
    mov [esi + 6], bx
    mov dword [0x11AC], 0x0
    invlpg [0x6B000]
    neg byte [0x6BFFC]
    inc byte [esi + 16]
    add [esi + 16], ax
    mov dword [0x1198], 0x66003
    invlpg [0x66000]
    mov [0x66FFC], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6BFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs8:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xD4EF9B59
    mov ebx, 0x0771AD5E
    mov ecx, 0xF7B89B92
    mov edx, 0xED916B30
    push dword 0x2
    popfd
    mov dword [0x1198], 0x0
    invlpg [0x66000]
    and [0x66FFC], ebx
    mov dword [0x1184], 0x61001
    invlpg [0x61000]
    and word [0x61FFE], 14507
    mov dword [0x1190], 0x64001
    invlpg [0x64000]
    neg word [0x64FFC]
    mov [ebp + 36], edx
    add ecx, edx
    add [ebp + 43], ah
    adc [esi + 3], eax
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
    mov edi, 0x61FFC
    mov ecx, 2
    call hsh
    mov edi, 0x64FFC
    mov ecx, 2
    call hsh
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs9:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xF087B1E0
    mov ebx, 0x9BB77D4F
    mov ecx, 0x6DCD8C01
    mov edx, 0x0B18F14B
    push dword 0xC2
    popfd
    mov dword [0x11A8], 0x6A001
    invlpg [0x6A000]
    mov [0x6A4FE], ch
    push eax
    mov [esi + 28], dx
    pop eax
    jnz .k548
    dec dword [ebp + 28]
.k548:
    add word [ebp + 16], 25962
    add ebx, ecx
    mov dword [0x11B0], 0x0
    invlpg [0x6C000]
    lock dec dword [0x6BFFD]
    fild dword [0x40FFC]
    push edx
    push ebx
    inc byte [esi + 41]
    pop ebx
    pop ebx
    mov dword [0x11B8], 0x0
    invlpg [0x6E000]
    fistp dword [0x6EFFF]
    add dword [0x6EFFF], ebx
    push ebx
    add ah, [ebp + 59]
    pop eax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x40FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6A4FC
    mov ecx, 2
    call hsh
    mov edi, 0x6BFFC
    mov ecx, 2
    call hsh
    mov edi, 0x6EFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs10:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xEB536981
    mov ebx, 0x565467CF
    mov ecx, 0x8AB317CA
    mov edx, 0x135998C1
    push dword 0x2
    popfd
    xor eax, [esi + 28]
    sbb eax, 3
    add bx, [ebp + 48]
    lea ecx, [ecx + edx]
    push edx
    sub eax, [ebp + 40]
    pop ecx
    mov [esi + 22], ax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs11:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA85EF2DB
    mov ebx, 0x7F2BE3DA
    mov ecx, 0x5C8D6C14
    mov edx, 0x8AA2C011
    push dword 0x57
    popfd
    cmp edx, [ebp + 42]
    jno .k668
    mov dword [0x1188], 0x62001
    invlpg [0x62000]
    adc [0x62FFF], dx
.k668:
    mov dword [0x11AC], 0x0
    invlpg [0x6B000]
    sub byte [0x6B000], 85
    and [ebp + 11], cx
    not dword [esi + 12]
    xor word [esi + 54], 1
    mov ax, [esi + 35]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x62FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6B000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs12:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xE7F29BEA
    mov ebx, 0x42B59B92
    mov ecx, 0x14F89473
    mov edx, 0xB57E1318
    push dword 0x893
    popfd
    mov [esi + 50], ah
    xor [0x41012], bh
    sub [esi + 20], ebx
    adc dh, [esi + 24]
    and word [0x41039], -1
    mov dword [0x11A8], 0x6A003
    invlpg [0x6A000]
    sbb [0x6A7F8], eax
    adc eax, edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    mov edi, 0x41038
    mov ecx, 2
    call hsh
    mov edi, 0x6A7F8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs13:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x745F88C1
    mov ebx, 0x1196C12E
    mov ecx, 0xCB170F22
    mov edx, 0xAE5783EC
    push dword 0x3
    popfd
    mov dword [0x11A4], 0x0
    invlpg [0x69000]
    and [0x69FFD], ah
    mov dword [0x1188], 0x62001
    invlpg [0x62000]
    mov [0x62B44], ecx
    mov dword [0x11B0], 0x6C001
    invlpg [0x6C000]
    mov [0x6CFFC], dh
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x62B44
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6CFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs14:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x492F5171
    mov ebx, 0xB17A4F39
    mov ecx, 0xB861FE10
    mov edx, 0x90D26273
    push dword 0x886
    popfd
    invlpg [ebp + 58]
    sub word [ebp + 58], 85
    xor [0x41052], ax
    lea ecx, [ebx + eax]
    fild dword [esi + 44]
    mov [esi + 28], bl
    fmul st0
    fistp dword [esi + 0]
    add dword [esi + 0], ebx
    sub ax, [ebp + 49]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x41050
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs15:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x6E9AD13C
    mov ebx, 0x0C95AB6C
    mov ecx, 0x36A5C1A5
    mov edx, 0x7BEF275F
    push dword 0x882
    popfd
    lea ebx, [edx + eax]
    add [ebp + 38], dh
    mov [esi + 30], dh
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
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs16:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xC30802B5
    mov ebx, 0xD9556973
    mov ecx, 0xC8F4AC05
    mov edx, 0x5C5CC5BF
    push dword 0x52
    popfd
    setc bh
    lock neg word [esi + 38]
    mov dword [0x11A4], 0x0
    invlpg [0x69000]
    sub [0x69FFC], edx
    mov dword [0x11A4], 0x0
    invlpg [0x69000]
    inc dword [0x69004]
    inc word [esi + 26]
    mov [esi + 7], edx
    mov dword [0x1180], 0x0
    invlpg [0x60000]
    mov dword [0x1184], 0x0
    invlpg [0x61000]
    or word [0x60FFF], 28164
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x60FFC
    mov ecx, 2
    call hsh
    mov edi, 0x69004
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs17:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xAB608231
    mov ebx, 0x279675C0
    mov ecx, 0x450C061C
    mov edx, 0x4C8CA868
    push dword 0xC3
    popfd
    inc byte [ebp + 27]
    setc ah
    rcl ecx, 1
    mov [esi + 20], dx
    and [esi + 0], dx
    js .k1007
    push ebx
    and dword [ebp + 0], 5130
    pop edx
.k1007:
    and byte [esi + 6], 5
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs18:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x0292A232
    mov ebx, 0x0F9C6369
    mov ecx, 0x1E9B443A
    mov edx, 0xA71B4413
    push dword 0x856
    popfd
    mov dword [0x1194], 0x0
    invlpg [0x65000]
    or [0x65FFD], cx
    js .k1056
    mov dword [0x11B0], 0x6C001
    invlpg [0x6C000]
    neg dword [0x6C000]
.k1056:
    mov dword [0x1198], 0x66001
    invlpg [0x66000]
    inc dword [0x66FFC]
    invlpg [0x41076]
    lock not word [0x41076]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    mov edi, 0x65FFC
    mov ecx, 2
    call hsh
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6C000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs19:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x0ED0866F
    mov ebx, 0x54570C04
    mov ecx, 0xE8313A57
    mov edx, 0xD404A57F
    push dword 0x886
    popfd
    not word [ebp + 59]
    push edx
    mov dword [0x11B0], 0x0
    invlpg [0x6C000]
    xor [0x6CFFF], ch
    pop edx
    mov dword [0x11A4], 0x69001
    invlpg [0x69000]
    invlpg [0x69FFC]
    or [0x69FFC], cl
    and byte [0x41094], 9
    adc [0x410B2], dl
    mov [esi + 33], eax
    sub [esi + 48], ecx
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
    mov edi, 0x41094
    mov ecx, 2
    call hsh
    mov edi, 0x410B0
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6CFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs20:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xC479EFC7
    mov ebx, 0x221FFCD4
    mov ecx, 0xD71F0E15
    mov edx, 0x05E1874A
    push dword 0x842
    popfd
    mov dword [0x11A4], 0x69001
    invlpg [0x69000]
    add dword [0x69FFC], 5
    add dword [esi + 56], 1
    neg word [esi + 21]
    mov dword [0x1180], 0x0
    invlpg [0x60000]
    sub [0x60FFC], al
    mov dword [0x1180], 0x60001
    invlpg [0x60000]
    dec byte [0x60004]
    inc word [ebp + 28]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x60004
    mov ecx, 2
    call hsh
    mov edi, 0x60FFC
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs21:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xA6E97902
    mov ebx, 0x027B0A56
    mov ecx, 0x08097D2A
    mov edx, 0xEE773800
    push dword 0x47
    popfd
    mov dword [0x119C], 0x0
    invlpg [0x67000]
    adc byte [0x67B3B], 85
    lock adc [0x410DC], dl
    adc byte [ebp + 3], 123
    invlpg [ebp + 22]
    neg byte [ebp + 22]
    push ecx
    mov dword [0x11B8], 0x0
    invlpg [0x6E000]
    and word [0x6E7F8], 85
    pop ebx
    dec byte [esi + 37]
    adc ebx, ebx
    invlpg [esi + 40]
    lock or [esi + 40], edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x410DC
    mov ecx, 2
    call hsh
    mov edi, 0x67B38
    mov ecx, 2
    call hsh
    mov edi, 0x6E7F8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs22:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA4510245
    mov ebx, 0x7BA5157C
    mov ecx, 0x108E6345
    mov edx, 0x88060764
    push dword 0x882
    popfd
    lock sbb [0x410F3], ecx
    add dh, [0x4111F]
    mov dword [0x1184], 0x61001
    invlpg [0x61000]
    not word [0x61FFE]
    lock neg byte [esi + 39]
    and dword [esi + 20], 1
    xor word [esi + 58], -1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x410F0
    mov ecx, 2
    call hsh
    mov edi, 0x4111C
    mov ecx, 2
    call hsh
    mov edi, 0x61FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs23:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x8896C566
    mov ebx, 0x91508A87
    mov ecx, 0x980B0506
    mov edx, 0xAA5A097D
    push dword 0x887
    popfd
    sub byte [ebp + 4], 1
    add dword [esi + 12], 5
    mov [ebp + 13], ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs24:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xD3EB834D
    mov ebx, 0xBBAF20DD
    mov ecx, 0x6C6C5505
    mov edx, 0x2DEA533D
    push dword 0x3
    popfd
    mov dword [0x1180], 0x60003
    invlpg [0x60000]
    mov [0x60000], ecx
    mov dword [0x1190], 0x64003
    invlpg [0x64000]
    inc byte [0x64FFC]
    sub byte [0x4113F], -1
    dec byte [0x41151]
    mov ax, [esi + 44]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4113C
    mov ecx, 2
    call hsh
    mov edi, 0x41150
    mov ecx, 2
    call hsh
    mov edi, 0x60000
    mov ecx, 2
    call hsh
    mov edi, 0x64FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs25:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xBC2D2FAC
    mov ebx, 0xDF7FEBCA
    mov ecx, 0xA422A20F
    mov edx, 0x336DBCD2
    push dword 0x806
    popfd
    mov dword [0x1188], 0x62003
    invlpg [0x62000]
    not word [0x62FFC]
    and word [ebp + 6], 11521
    sub [ebp + 0], cl
    adc word [ebp + 14], 85
    lea eax, [ebx + ebx]
    mov [ebp + 43], bh
    js .k1477
    mov dword [0x11A4], 0x69003
    invlpg [0x69000]
    xor [0x69FFC], ecx
.k1477:
    mov dword [0x11A4], 0x69001
    invlpg [0x69000]
    mov [0x69FFC], cx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x62FFC
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs26:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x7767BAE8
    mov ebx, 0x6E5E1611
    mov ecx, 0x60EC6DC1
    mov edx, 0x6903B88E
    push dword 0xD7
    popfd
    dec dword [esi + 32]
    sbb ebx, 3
    sub bh, [esi + 44]
    mov dword [0x119C], 0x0
    invlpg [0x67000]
    and word [0x66FFF], 5
    mov ch, [esi + 39]
    mov dword [0x1194], 0x65001
    invlpg [0x65000]
    mov [0x657F8], bx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x657F8
    mov ecx, 2
    call hsh
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs27:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xCF571AE4
    mov ebx, 0x278E3FBB
    mov ecx, 0xB63E0D91
    mov edx, 0x25E2C030
    push dword 0x47
    popfd
    mov dword [0x1180], 0x60003
    invlpg [0x60000]
    and [0x60FFC], ax
    inc word [ebp + 56]
    mov [0x4117B], bl
    mov [esi + 37], ebx
    mov dword [0x1194], 0x65001
    invlpg [0x65000]
    mov [0x6556E], ax
    mov dx, [esi + 1]
    mov dword [0x11AC], 0x6B001
    invlpg [0x6B000]
    mov [0x6AFFD], eax
    sub word [ebp + 21], 5
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x41178
    mov ecx, 2
    call hsh
    mov edi, 0x60FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6556C
    mov ecx, 2
    call hsh
    mov edi, 0x6AFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs28:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xD9B285E6
    mov ebx, 0xC54A67D4
    mov ecx, 0x573938F0
    mov edx, 0x0F59C34E
    push dword 0x52
    popfd
    inc ebx
    add ecx, edx
    neg byte [esi + 29]
    rcl eax, 1
    mov dword [0x11B0], 0x6C001
    invlpg [0x6C000]
    neg byte [0x6C000]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x6C000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs29:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xDCD9A33A
    mov ebx, 0x1D8341AD
    mov ecx, 0x8426BA9F
    mov edx, 0xD612328D
    push dword 0x887
    popfd
    mov dword [0x11B0], 0x6C003
    invlpg [0x6C000]
    inc dword [0x6C000]
    mov [esi + 4], cx
    mov dword [0x1188], 0x0
    invlpg [0x62000]
    or [0x62866], dx
    mov dword [0x1198], 0x0
    invlpg [0x66000]
    sbb [0x66D1A], cx
    mov dword [0x11A8], 0x0
    invlpg [0x6A000]
    not dword [0x6AFFC]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x62864
    mov ecx, 2
    call hsh
    mov edi, 0x66D18
    mov ecx, 2
    call hsh
    mov edi, 0x6AFFC
    mov ecx, 2
    call hsh
    mov edi, 0x6C000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs30:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x41B83A16
    mov ebx, 0x82143480
    mov ecx, 0x6EB96DB1
    mov edx, 0xB5236963
    push dword 0x83
    popfd
    mov dword [0x11B0], 0x6C003
    invlpg [0x6C000]
    inc dword [0x6C4F8]
    mov dword [0x11A4], 0x69001
    invlpg [0x69000]
    add [0x69FFE], ah
    and [esi + 28], ax
    mov dword [0x118C], 0x63001
    invlpg [0x63000]
    mov dword [0x1190], 0x64003
    invlpg [0x64000]
    or [0x63FFF], bx
    push ecx
    mov dword [0x11B8], 0x6E001
    invlpg [0x6E000]
    sbb dword [0x6E000], 5
    pop ecx
    sbb edx, 3
    js .k1784
    or [esi + 23], dh
.k1784:
    rcl ebx, 1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x63FFC
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6C4F8
    mov ecx, 2
    call hsh
    mov edi, 0x6E000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs31:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x4AF1B2C8
    mov ebx, 0x76F3271D
    mov ecx, 0x7A5F134C
    mov edx, 0x641061C7
    push dword 0x843
    popfd
    jbe .k1839
    push eax
    or word [esi + 7], 1
    pop eax
.k1839:
    mov dword [0x11A8], 0x0
    invlpg [0x6A000]
    sub dword [0x6AFFC], 23170
    xor byte [esi + 10], 1
    mov dword [0x11A8], 0x6A001
    invlpg [0x6A000]
    lock neg dword [0x6AFFC]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x6AFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs32:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x76D18F06
    mov ebx, 0x582AEBB8
    mov ecx, 0x906A7FC8
    mov edx, 0xCC19611A
    push dword 0x93
    popfd
    dec word [ebp + 26]
    inc byte [esi + 44]
    cmp cx, [ebp + 24]
    js .k1896
    mov [esi + 27], ah
.k1896:
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs33:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x57D3348E
    mov ebx, 0x8FECFF0D
    mov ecx, 0xCF7E3E56
    mov edx, 0x0B174E86
    push dword 0x887
    popfd
    mov dword [0x118C], 0x63001
    invlpg [0x63000]
    sub [0x63FFE], bx
    rcl ecx, 1
    mov dword [0x11A4], 0x0
    invlpg [0x69000]
    or [0x69FFC], dx
    push edx
    or byte [ebp + 30], 31
    pop ebx
    inc dword [esi + 52]
    mov dx, [esi + 6]
    mov dword [0x11A4], 0x69003
    invlpg [0x69000]
    neg dword [0x69FFC]
    mov [esi + 0], ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x63FFC
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs34:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x49266919
    mov ebx, 0x28D9424A
    mov ecx, 0x1E7018A0
    mov edx, 0xCB52F203
    push dword 0x46
    popfd
    sbb ecx, 3
    xor dx, [esi + 0]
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
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs35:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x06D651A8
    mov ebx, 0x09237950
    mov ecx, 0xC684B926
    mov edx, 0xC7616E9D
    push dword 0x13
    popfd
    mov dword [0x1188], 0x0
    invlpg [0x62000]
    invlpg [0x62000]
    adc word [0x62000], 7278
    sub [esi + 16], bl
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
    mov edi, 0x62000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs36:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x7330CC4C
    mov ebx, 0xF8C2ED79
    mov ecx, 0x20A87E1A
    mov edx, 0xD3E33780
    push dword 0x3
    popfd
    and [ebp + 53], cl
    xor cx, [esi + 20]
    mov dword [0x11B4], 0x6D003
    invlpg [0x6D000]
    and [0x6DFFC], ah
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x6DFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs37:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x13E1F3A2
    mov ebx, 0x15205B7D
    mov ecx, 0xAA3FA6C7
    mov edx, 0xF7B4E694
    push dword 0x52
    popfd
    mov dword [0x11A4], 0x69001
    invlpg [0x69000]
    inc dword [0x69000]
    not word [esi + 22]
    add [0x4119C], eax
    mov dword [0x11B0], 0x6C001
    invlpg [0x6C000]
    mov [0x6C000], edx
    add [esi + 49], ch
    mov dword [0x1180], 0x60001
    invlpg [0x60000]
    mov [0x60FFC], ebx
    inc byte [ebp + 52]
    js .k2152
    mov [esi + 34], eax
.k2152:
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4119C
    mov ecx, 2
    call hsh
    mov edi, 0x60FFC
    mov ecx, 2
    call hsh
    mov edi, 0x69000
    mov ecx, 2
    call hsh
    mov edi, 0x6C000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs38:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA9DF2872
    mov ebx, 0x40EC46E2
    mov ecx, 0x771A26D6
    mov edx, 0x78F06BDB
    push dword 0x53
    popfd
    inc dword [esi + 36]
    mov dword [0x11B8], 0x0
    invlpg [0x6E000]
    mov eax, [0x6E004]
    mov dword [0x1190], 0x64001
    invlpg [0x64000]
    sbb [0x64000], ah
    push edx
    sub ax, [esi + 24]
    pop edx
    mov edx, [esi + 36]
    mov dword [0x11AC], 0x6B001
    invlpg [0x6B000]
    sub dword [0x6BFFC], 25598
    push edx
    mov dword [0x11B0], 0x6C001
    invlpg [0x6C000]
    sub [0x6CFFC], edx
    pop eax
    adc [ebp + 48], al
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x64000
    mov ecx, 2
    call hsh
    mov edi, 0x6BFFC
    mov ecx, 2
    call hsh
    mov edi, 0x6CFFC
    mov ecx, 2
    call hsh
    mov edi, 0x6E004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs39:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x87D9A63A
    mov ebx, 0x1A559209
    mov ecx, 0x749F2A34
    mov edx, 0xA38AB6AA
    push dword 0xD3
    popfd
    inc edx
    sbb [esi + 48], al
    mov [esi + 20], eax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs40:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x8B8A5A11
    mov ebx, 0xBA4612C5
    mov ecx, 0x980AAC5E
    mov edx, 0xDE6B966B
    push dword 0x883
    popfd
    lock xor [esi + 3], ch
    mov dword [0x11B4], 0x0
    invlpg [0x6D000]
    mov [0x6D7F8], ch
    mov dword [0x11A0], 0x0
    invlpg [0x68000]
    adc [0x68FFC], ax
    mov [esi + 12], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x68FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6D7F8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs41:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xEA9EA9DB
    mov ebx, 0xD7D04863
    mov ecx, 0xAA0F1EB6
    mov edx, 0xFD7E5376
    push dword 0x8C7
    popfd
    jz .k2374
    sub bx, [esi + 0]
.k2374:
    mov eax, [esi + 16]
    fild dword [esi + 19]
    mov dword [0x1190], 0x0
    invlpg [0x64000]
    add byte [0x64FFD], 52
    fmul st0
    fistp dword [esi + 20]
    add dword [esi + 20], ebx
    neg dword [0x411B4]
    xor ecx, [0x411D0]
    mov dword [0x11AC], 0x6B001
    invlpg [0x6B000]
    sbb [0x6B1A4], bx
    mov dword [0x11A8], 0x0
    invlpg [0x6A000]
    adc [0x6A004], dl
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
    mov edi, 0x411B4
    mov ecx, 2
    call hsh
    mov edi, 0x411D0
    mov ecx, 2
    call hsh
    mov edi, 0x64FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6A004
    mov ecx, 2
    call hsh
    mov edi, 0x6B1A4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs42:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xB2594E11
    mov ebx, 0x296A06CA
    mov ecx, 0x1707875C
    mov edx, 0xEF397A16
    push dword 0xD3
    popfd
    fild dword [esi + 51]
    sbb [esi + 59], ax
    mov dword [0x1184], 0x61001
    invlpg [0x61000]
    fistp dword [0x60FFE]
    add dword [0x60FFE], ebx
    mov dword [0x1188], 0x62001
    invlpg [0x62000]
    sub byte [0x627F8], 85
    mov dword [0x1194], 0x65003
    invlpg [0x65000]
    sub word [0x65FFF], 27012
    mov dword [0x1198], 0x0
    invlpg [0x66000]
    not word [0x66FFC]
    push ecx
    xor [ebp + 52], ax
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
    mov edi, 0x60FFC
    mov ecx, 2
    call hsh
    mov edi, 0x627F8
    mov ecx, 2
    call hsh
    mov edi, 0x65FFC
    mov ecx, 2
    call hsh
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs43:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xBF1090F0
    mov ebx, 0x8EDE9675
    mov ecx, 0x9B5B31E4
    mov edx, 0x7D31F4B0
    push dword 0x8C2
    popfd
    mov ch, [esi + 56]
    mov dword [0x1180], 0x60001
    invlpg [0x60000]
    mov dword [0x1184], 0x61003
    invlpg [0x61000]
    neg dword [0x60FFE]
    or word [ebp + 26], 5
    mov dword [0x119C], 0x67003
    invlpg [0x67000]
    neg word [0x67FFC]
    mov dword [0x11B0], 0x6C003
    invlpg [0x6C000]
    adc [0x6CFFC], bx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x60FFC
    mov ecx, 2
    call hsh
    mov edi, 0x67FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6CFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs44:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA4860F42
    mov ebx, 0xBB88C433
    mov ecx, 0x95525A8E
    mov edx, 0x1E622FEB
    push dword 0x43
    popfd
    mov dword [0x1194], 0x65003
    invlpg [0x65000]
    adc byte [0x65004], 1
    xor [esi + 5], bh
    mov [ebp + 52], ch
    lock sbb word [esi + 34], 18813
    mov [esi + 8], cl
    mov dword [0x11B8], 0x6E003
    invlpg [0x6E000]
    add [0x6EFFC], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x65004
    mov ecx, 2
    call hsh
    mov edi, 0x6EFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs45:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x54792C64
    mov ebx, 0x01BC4AAB
    mov ecx, 0xC3728E34
    mov edx, 0x25669B0C
    push dword 0x8C3
    popfd
    neg byte [0x411F6]
    jc .k2634
    invlpg [ebp + 54]
    not byte [ebp + 54]
.k2634:
    dec dword [esi + 16]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x411F4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs46:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x1FDFBE21
    mov ebx, 0x90177392
    mov ecx, 0xC5AE6F40
    mov edx, 0x6A5042F6
    push dword 0x82
    popfd
    mov dword [0x1194], 0x0
    invlpg [0x65000]
    lock inc word [0x65FFC]
    push ebx
    mov [ebp + 28], ax
    pop ecx
    inc eax
    mov dword [0x11A8], 0x6A001
    invlpg [0x6A000]
    mov [0x6A984], edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x65FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6A984
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs47:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x104D8244
    mov ebx, 0x2B0803C3
    mov ecx, 0x54558A83
    mov edx, 0x9663B3E8
    push dword 0x8D6
    popfd
    add ebx, eax
    mov dword [0x11B8], 0x6E003
    invlpg [0x6E000]
    dec dword [0x6E000]
    or [ebp + 56], dx
    setc dl
    not word [0x41216]
    xor [esi + 34], ah
    sbb [esi + 8], edx
    dec dword [0x41234]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x41214
    mov ecx, 2
    call hsh
    mov edi, 0x41234
    mov ecx, 2
    call hsh
    mov edi, 0x6E000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs48:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA454735E
    mov ebx, 0x35FD14F7
    mov ecx, 0x11149780
    mov edx, 0x578F05F4
    push dword 0x56
    popfd
    fild dword [0x41250]
    neg word [esi + 42]
    fmul st0
    fistp dword [ebp + 16]
    add dword [ebp + 16], ebx
    invlpg [ebp + 36]
    lock or [ebp + 36], edx
    lock sub byte [ebp + 26], 1
    mov dword [0x11A0], 0x68001
    invlpg [0x68000]
    lock and [0x68FFC], ax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x41250
    mov ecx, 2
    call hsh
    mov edi, 0x68FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs49:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x1D311680
    mov ebx, 0xB5C57B00
    mov ecx, 0x9CC03A05
    mov edx, 0xC7A372B2
    push dword 0x8D3
    popfd
    mov [esi + 25], ah
    adc word [0x4127A], 85
    mov dword [0x1194], 0x65001
    invlpg [0x65000]
    mov bx, [0x64FFF]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x41278
    mov ecx, 2
    call hsh
    mov edi, 0x64FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs50:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x69481D7F
    mov ebx, 0x70EBA323
    mov ecx, 0xB793C6B8
    mov edx, 0x352A90E8
    push dword 0x86
    popfd
    adc [esi + 0], edx
    lock sub dword [esi + 4], -1
    mov [esi + 51], cx
    add [0x41293], dl
    adc [esi + 40], cx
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
    mov edi, 0x41290
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs51:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x2E5AD2BE
    mov ebx, 0x60653C36
    mov ecx, 0xBE4DC657
    mov edx, 0xC2111210
    push dword 0xC3
    popfd
    push edx
    xor [ebp + 20], edx
    pop ecx
    mov [ebp + 24], ecx
    or [0x412B7], dx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x412B4
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs52:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x50F5F13B
    mov ebx, 0x4A2537F8
    mov ecx, 0x2CEBAC79
    mov edx, 0xFBF2F71E
    push dword 0x92
    popfd
    mov dword [0x11B0], 0x6C001
    invlpg [0x6C000]
    adc word [0x6CFFC], 1
    mov dword [0x11B8], 0x6E001
    invlpg [0x6E000]
    inc word [0x6E7F8]
    jnz .k3002
    xor word [ebp + 53], 5
.k3002:
    not word [0x41FFB]
    jz .k3006
    adc byte [esi + 19], -1
.k3006:
    mov dword [0x1180], 0x60001
    invlpg [0x60000]
    adc [0x60FFE], ax
    cmp eax, [esi + 32]
    fild dword [ebp + 48]
    mov [esi + 21], dx
    fistp dword [ebp + 20]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    mov edi, 0x60FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6CFFC
    mov ecx, 2
    call hsh
    mov edi, 0x6E7F8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs53:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x23863C41
    mov ebx, 0x1B1C2D4F
    mov ecx, 0x5C21AE1F
    mov edx, 0x4BAFCAFE
    push dword 0x53
    popfd
    lea ebx, [ecx + edx]
    mov dword [0x11A4], 0x0
    invlpg [0x69000]
    sub dword [0x69B92], 85
    sbb edx, 3
    inc word [esi + 2]
    adc byte [0x4201E], 29
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4201C
    mov ecx, 2
    call hsh
    mov edi, 0x69B90
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs54:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x54E2F4D4
    mov ebx, 0x02824686
    mov ecx, 0xB5509203
    mov edx, 0x3F5B1596
    push dword 0x82
    popfd
    and [ebp + 20], ebx
    adc edx, ecx
    neg byte [esi + 26]
    mov dword [0x11B0], 0x6C001
    invlpg [0x6C000]
    xor dword [0x6CFFC], -1
    xor cl, [esi + 26]
    sub word [ebp + 8], -1
    mov dword [0x1190], 0x64001
    invlpg [0x64000]
    xor [0x64FFC], cx
    cmp eax, [ebp + 56]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x64FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6CFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs55:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xB675A56C
    mov ebx, 0x3DC911D5
    mov ecx, 0xAF3F8983
    mov edx, 0x28D6E829
    push dword 0x856
    popfd
    lea ecx, [ecx + edx]
    setc dh
    setc ah
    mov dword [0x118C], 0x0
    invlpg [0x63000]
    sub dh, [0x63FFD]
    mov dword [0x1190], 0x0
    invlpg [0x64000]
    neg dword [0x647F8]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x63FFC
    mov ecx, 2
    call hsh
    mov edi, 0x647F8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs56:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xDB4E061A
    mov ebx, 0x77226101
    mov ecx, 0x7B256DF3
    mov edx, 0x3D017B6F
    push dword 0x843
    popfd
    inc byte [0x4203F]
    rcl ecx, 1
    mov dword [0x11A4], 0x0
    invlpg [0x69000]
    lock sbb dword [0x69004], -1
    lock adc [ebp + 0], edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    mov edi, 0x69004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs57:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x07223D11
    mov ebx, 0x0C0F746E
    mov ecx, 0x2FB05FE9
    mov edx, 0x006D19BC
    push dword 0x816
    popfd
    adc ah, [esi + 43]
    add byte [esi + 20], -1
    fild dword [ebp + 32]
    mov dword [0x11AC], 0x6B003
    invlpg [0x6B000]
    add [0x6AFFD], eax
    fmul st0
    fistp dword [esi + 44]
    adc [ebp + 53], ah
    adc [esi + 5], ecx
    mov dword [0x11B4], 0x6D001
    invlpg [0x6D000]
    add al, [0x6DFFC]
    mov dword [0x1194], 0x65003
    invlpg [0x65000]
    not word [0x65FFE]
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
    mov edi, 0x65FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6AFFC
    mov ecx, 2
    call hsh
    mov edi, 0x6DFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs58:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xB3B8B3B3
    mov ebx, 0xFEC43B95
    mov ecx, 0x702782EA
    mov edx, 0x2F51CEC3
    push dword 0xC7
    popfd
    not byte [esi + 5]
    mov dword [0x11AC], 0x0
    invlpg [0x6B000]
    mov dword [0x11B0], 0x6C001
    invlpg [0x6C000]
    sub dword [0x6BFFE], 5
    sbb [esi + 44], cl
    add [esi + 5], edx
    and [0x4205A], al
    push ebx
    lea ebx, [ecx + ebx]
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
    mov edi, 0x42058
    mov ecx, 2
    call hsh
    mov edi, 0x6BFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs59:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x91D4B073
    mov ebx, 0xC73E7255
    mov ecx, 0x154D4F31
    mov edx, 0x895639F8
    push dword 0xC7
    popfd
    sbb [esi + 10], eax
    sub bh, [esi + 33]
    fild dword [ebp + 4]
    lea ecx, [ecx + edx]
    fmul st0
    fistp dword [ebp + 9]
    mov dword [0x11B8], 0x6E003
    invlpg [0x6E000]
    mov [0x6EFFF], bh
    or dword [esi + 44], 1
    add cx, [0x4207A]
    mov [esi + 20], ecx
    mov cx, [esi + 32]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x42078
    mov ecx, 2
    call hsh
    mov edi, 0x6EFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs60:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x6162D194
    mov ebx, 0xFD8169F1
    mov ecx, 0xA427C8D7
    mov edx, 0x760BEE14
    push dword 0xD3
    popfd
    mov dl, [ebp + 39]
    mov [esi + 17], cl
    mov dword [0x119C], 0x67001
    invlpg [0x67000]
    adc [0x67FFE], ah
    invlpg [esi + 58]
    lock neg byte [esi + 58]
    mov dword [0x11A0], 0x0
    invlpg [0x68000]
    neg dword [0x6868C]
    sbb [ebp + 24], bh
    lock add [esi + 44], ax
    mov dword [0x1188], 0x62001
    invlpg [0x62000]
    invlpg [0x627F8]
    xor [0x627F8], dx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x627F8
    mov ecx, 2
    call hsh
    mov edi, 0x67FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6868C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs61:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x8B5389E9
    mov ebx, 0x8377BBDD
    mov ecx, 0xB11CFBFD
    mov edx, 0x69ED55E1
    push dword 0x53
    popfd
    xor dx, [esi + 5]
    mov [ebp + 44], eax
    not byte [esi + 46]
    setc bl
    mov [ebp + 34], bx
    sub dword [ebp + 4], 1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs62:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xAB424147
    mov ebx, 0xBD95B9F3
    mov ecx, 0x8149BC6E
    mov edx, 0x6D2D63D3
    push dword 0xD2
    popfd
    lock sbb [esi + 44], dx
    neg word [0x4209A]
    xor [0x420B4], dx
    sbb [esi + 44], cx
    push edx
    mov dword [0x1190], 0x0
    invlpg [0x64000]
    lock not byte [0x644FA]
    pop ebx
    mov dword [0x1188], 0x0
    invlpg [0x62000]
    sub [0x62FFE], dx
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
    mov edi, 0x42098
    mov ecx, 2
    call hsh
    mov edi, 0x420B4
    mov ecx, 2
    call hsh
    mov edi, 0x62FFC
    mov ecx, 2
    call hsh
    mov edi, 0x644F8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs63:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xA2A62935
    mov ebx, 0xA5B8BAEC
    mov ecx, 0x1286BD85
    mov edx, 0x72527996
    push dword 0x43
    popfd
    inc ecx
    cmp ax, [0x420DE]
    add [esi + 28], ecx
    mov dword [0x1188], 0x0
    invlpg [0x62000]
    lock and [0x62A92], ax
    mov [esi + 0], cx
    mov [0x420FC], al
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x420DC
    mov ecx, 2
    call hsh
    mov edi, 0x420FC
    mov ecx, 2
    call hsh
    mov edi, 0x62A90
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs64:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xF19868ED
    mov ebx, 0x5E22CCAF
    mov ecx, 0x3A9C4778
    mov edx, 0xBAD300BD
    push dword 0x842
    popfd
    mov [esi + 47], dl
    push ecx
    setc bh
    pop ebx
    xor ax, [esi + 15]
    mov dword [0x1198], 0x66001
    invlpg [0x66000]
    sbb dword [0x66FFC], 85
    sbb [ebp + 2], dx
    xor dword [esi + 22], -1
    mov [esi + 37], dh
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs65:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x2BF1C958
    mov ebx, 0x3DD9FF50
    mov ecx, 0x364E9D3E
    mov edx, 0x52731918
    push dword 0x92
    popfd
    mov dword [0x1190], 0x64001
    invlpg [0x64000]
    and dword [0x64AEE], 21617
    mov ecx, [esi + 26]
    mov [ebp + 58], bx
    inc dword [esi + 24]
    inc dword [ebp + 32]
    setc dh
    xor al, [ebp + 23]
    mov [esi + 5], dx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x64AEC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs66:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xDAA9BBBC
    mov ebx, 0x87DECBFE
    mov ecx, 0x3BABE3BF
    mov edx, 0xCCE36CD3
    push dword 0x8C3
    popfd
    mov dword [0x1194], 0x0
    invlpg [0x65000]
    mov dword [0x1198], 0x66003
    invlpg [0x66000]
    and [0x65FFE], edx
    sbb ecx, 3
    adc dword [esi + 12], -1
    lea ebx, [ebx + eax]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x65FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs67:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x648EA367
    mov ebx, 0x94FC7148
    mov ecx, 0xA1220766
    mov edx, 0xE1495840
    push dword 0x12
    popfd
    mov dword [0x1180], 0x60001
    invlpg [0x60000]
    inc dword [0x60FFC]
    mov dword [0x118C], 0x63003
    invlpg [0x63000]
    mov [0x63FFC], cx
    mov dword [0x1198], 0x0
    invlpg [0x66000]
    add cx, [0x66004]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x60FFC
    mov ecx, 2
    call hsh
    mov edi, 0x63FFC
    mov ecx, 2
    call hsh
    mov edi, 0x66004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs68:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x97790325
    mov ebx, 0x6FFBA478
    mov ecx, 0x4CC9EF4D
    mov edx, 0xD716B5AE
    push dword 0x83
    popfd
    mov ch, [ebp + 14]
    xor bh, [esi + 30]
    adc ebx, ecx
    rcl ebx, 1
    jc .k3915
    invlpg [ebp + 53]
    inc word [ebp + 53]
.k3915:
    mov dword [0x11A0], 0x68001
    invlpg [0x68000]
    or [0x683CB], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x683C8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs69:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x5A685104
    mov ebx, 0x2A5F18D3
    mov ecx, 0x3AFB4170
    mov edx, 0x7E436246
    push dword 0x97
    popfd
    xor dword [esi + 16], 85
    inc edx
    sbb dword [ebp + 12], -1
    adc edx, ecx
    adc ebx, ebx
    mov [0x42111], cx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x42110
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs70:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xA2319FA6
    mov ebx, 0x2B1EAFA7
    mov ecx, 0x882F95FC
    mov edx, 0x83CCD7DE
    push dword 0xC6
    popfd
    and [ebp + 40], cx
    sub ax, [ebp + 52]
    mov [ebp + 59], al
    mov dword [0x1198], 0x66003
    invlpg [0x66000]
    dec word [0x66FFE]
    sbb ebx, 3
    jno .k4021
    or [ebp + 39], bh
.k4021:
    not dword [esi + 34]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs71:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x6510511D
    mov ebx, 0x5D5C9E4A
    mov ecx, 0x57A094F0
    mov edx, 0x6EBFEC40
    push dword 0x803
    popfd
    or [esi + 2], bl
    mov dword [0x1184], 0x61001
    invlpg [0x61000]
    neg word [0x61FFC]
    not byte [esi + 18]
    js .k4073
    sbb eax, 3
.k4073:
    lock neg word [esi + 56]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x61FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs72:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x03ADB467
    mov ebx, 0xD989DCA1
    mov ecx, 0x220782C7
    mov edx, 0xD4413EEE
    push dword 0x57
    popfd
    mov dword [0x11B4], 0x6D001
    invlpg [0x6D000]
    adc byte [0x6DFFE], 85
    adc ecx, eax
    cmp dx, [ebp + 26]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x6DFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs73:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x11712553
    mov ebx, 0x6EB8B6BF
    mov ecx, 0xFB68DEF2
    mov edx, 0xBB31153C
    push dword 0x843
    popfd
    mov [esi + 26], dl
    dec byte [ebp + 56]
    inc word [esi + 40]
    mov [ebp + 26], bl
    xor [ebp + 51], ebx
    xor [esi + 0], ebx
    mov dword [0x1198], 0x0
    invlpg [0x66000]
    adc [0x66FFE], al
    jnz .k4175
    setc dl
.k4175:
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs74:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x4CFE935A
    mov ebx, 0x08B8C7A9
    mov ecx, 0xC52AB219
    mov edx, 0x8D871211
    push dword 0x892
    popfd
    mov dword [0x1198], 0x66001
    invlpg [0x66000]
    and [0x66FFD], cx
    mov dword [0x11B0], 0x6C001
    invlpg [0x6C000]
    add [0x6BFFF], eax
    mov dword [0x11A0], 0x68003
    invlpg [0x68000]
    mov eax, [0x6875C]
    dec dword [0x42130]
    mov dword [0x1198], 0x66001
    invlpg [0x66000]
    mov [0x66280], edx
    add ecx, ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x42130
    mov ecx, 2
    call hsh
    mov edi, 0x66280
    mov ecx, 2
    call hsh
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6875C
    mov ecx, 2
    call hsh
    mov edi, 0x6BFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs75:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xC64F7FBD
    mov ebx, 0xA507FD40
    mov ecx, 0x7B6AB688
    mov edx, 0xB9F8A6F2
    push dword 0x82
    popfd
    push edx
    add byte [esi + 20], 45
    pop ecx
    mov dword [0x1190], 0x0
    invlpg [0x64000]
    sub [0x64FFF], dh
    mov dword [0x1190], 0x64003
    invlpg [0x64000]
    add [0x64FFC], bh
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x64FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs76:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x6C383810
    mov ebx, 0x9ED2344E
    mov ecx, 0xB6E80EC7
    mov edx, 0xD3CFE780
    push dword 0x57
    popfd
    rcl ebx, 1
    inc word [ebp + 9]
    mov [ebp + 36], eax
    push eax
    rcl ebx, 1
    pop edx
    mov dword [0x11B8], 0x6E001
    invlpg [0x6E000]
    and [0x6EFFC], ebx
    sbb byte [esi + 58], 94
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x6EFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs77:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xCC13E099
    mov ebx, 0x75ADC094
    mov ecx, 0xE0AC4D5B
    mov edx, 0xF5E2022F
    push dword 0x46
    popfd
    mov dword [0x1198], 0x66001
    invlpg [0x66000]
    mov [0x66FFC], ax
    mov dword [0x118C], 0x63001
    invlpg [0x63000]
    inc word [0x63FFC]
    mov dword [0x119C], 0x67003
    invlpg [0x67000]
    inc byte [0x67FFC]
    mov dword [0x118C], 0x0
    invlpg [0x63000]
    fild dword [0x63FFC]
    or [esi + 45], bl
    fistp dword [ebp + 32]
    jnz .k4407
    mov dword [0x11A4], 0x69003
    invlpg [0x69000]
    mov dword [0x11A8], 0x6A001
    invlpg [0x6A000]
    sub [0x69FFE], eax
.k4407:
    sub [esi + 57], dh
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x63FFC
    mov ecx, 2
    call hsh
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    mov edi, 0x67FFC
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs78:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xEA5B9A81
    mov ebx, 0xC1CF2CA9
    mov ecx, 0x0C5928F2
    mov edx, 0x468ADD11
    push dword 0x816
    popfd
    mov dword [0x119C], 0x0
    invlpg [0x67000]
    mov dword [0x11A0], 0x68003
    invlpg [0x68000]
    add [0x67FFD], eax
    mov [esi + 24], ah
    sub ah, [esi + 50]
    mov [esi + 36], edx
    sbb word [ebp + 51], -1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x67FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs79:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x071B3925
    mov ebx, 0x69F04712
    mov ecx, 0x175F88B5
    mov edx, 0x880458D9
    push dword 0xD2
    popfd
    sub byte [esi + 48], 34
    sub dword [esi + 21], 1
    add [ebp + 29], ebx
    setc ch
    add byte [esi + 46], 1
    sub [ebp + 22], bh
    push eax
    not dword [esi + 0]
    pop eax
    add byte [esi + 43], 5
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs80:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x66537E36
    mov ebx, 0x3EB50588
    mov ecx, 0x6B679FA6
    mov edx, 0x36A399A3
    push dword 0x46
    popfd
    jc .k4568
    mov dword [0x1180], 0x0
    invlpg [0x60000]
    dec byte [0x60000]
.k4568:
    sbb [ebp + 42], dx
    add edx, edx
    mov dword [0x118C], 0x63001
    invlpg [0x63000]
    adc dword [0x62FFE], 1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x60000
    mov ecx, 2
    call hsh
    mov edi, 0x62FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs81:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x97803B7F
    mov ebx, 0x88E5A50C
    mov ecx, 0x1A97433A
    mov edx, 0x1F13658F
    push dword 0x8C2
    popfd
    inc edx
    mov dword [0x11B4], 0x0
    invlpg [0x6D000]
    mov cl, [0x6DFFE]
    mov dword [0x11B8], 0x6E003
    invlpg [0x6E000]
    sbb [0x6DFFF], edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x6DFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs82:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xB098BDE1
    mov ebx, 0x8A43878A
    mov ecx, 0x3F60DF42
    mov edx, 0x3EFF521B
    push dword 0x43
    popfd
    and [esi + 44], ebx
    inc byte [ebp + 5]
    fild dword [ebp + 20]
    push edx
    mov dword [0x11A8], 0x0
    invlpg [0x6A000]
    add [0x6A067], cl
    pop ebx
    mov dword [0x118C], 0x0
    invlpg [0x63000]
    fistp dword [0x63004]
    add dword [0x63004], ebx
    adc ecx, eax
    mov dword [0x1184], 0x61001
    invlpg [0x61000]
    sub cx, [0x61FFE]
    sbb byte [esi + 7], 5
    mov dword [0x11A0], 0x68001
    invlpg [0x68000]
    neg byte [0x68FFE]
    adc ebx, edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x61FFC
    mov ecx, 2
    call hsh
    mov edi, 0x63004
    mov ecx, 2
    call hsh
    mov edi, 0x68FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6A064
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs83:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xED3A57BB
    mov ebx, 0x8EB75AF5
    mov ecx, 0x3044FB95
    mov edx, 0x752F1364
    push dword 0xC2
    popfd
    dec dword [ebp + 12]
    mov dword [0x1180], 0x0
    invlpg [0x60000]
    dec byte [0x607F8]
    mov [esi + 41], cx
    sbb ecx, 3
    push edx
    invlpg [ebp + 55]
    lock or byte [ebp + 55], -1
    pop ecx
    mov [ebp + 9], ax
    mov [esi + 2], bx
    lock sbb [esi + 25], ax
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x607F8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs84:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x0C04327C
    mov ebx, 0xF2065CE3
    mov ecx, 0x83D4060A
    mov edx, 0x4538A2F7
    push dword 0x856
    popfd
    mov edx, [esi + 20]
    adc cx, [ebp + 10]
    inc dword [esi + 32]
    push ecx
    mov dword [0x1190], 0x0
    invlpg [0x64000]
    sbb word [0x64004], 31943
    pop eax
    mov dword [0x119C], 0x67003
    invlpg [0x67000]
    lock and [0x67004], dl
    mov [esi + 12], dh
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x64004
    mov ecx, 2
    call hsh
    mov edi, 0x67004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs85:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x5F258D41
    mov ebx, 0xBCB30A29
    mov ecx, 0x630AA061
    mov edx, 0xB78BB7D6
    push dword 0x806
    popfd
    mov dword [0x1180], 0x60003
    invlpg [0x60000]
    and [0x60004], dx
    mov dword [0x11B4], 0x0
    invlpg [0x6D000]
    sbb [0x6D004], bx
    mov [esi + 6], edx
    add cx, [esi + 34]
    jz .k4866
    mov dword [0x1188], 0x62001
    invlpg [0x62000]
    mov dword [0x118C], 0x63003
    invlpg [0x63000]
    lock add dword [0x62FFD], -1
.k4866:
    mov dx, [esi + 33]
    mov dword [0x11B8], 0x0
    invlpg [0x6E000]
    mov al, [0x6EFFF]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x60004
    mov ecx, 2
    call hsh
    mov edi, 0x62FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6D004
    mov ecx, 2
    call hsh
    mov edi, 0x6EFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs86:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x3C0BA052
    mov ebx, 0xE0ACCEF4
    mov ecx, 0x49BE5BE9
    mov edx, 0x18B53001
    push dword 0x887
    popfd
    mov dword [0x119C], 0x67001
    invlpg [0x67000]
    mov [0x67FFC], bx
    add [esi + 19], dx
    adc edx, ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x67FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs87:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xBB2D2FE5
    mov ebx, 0xBEE14E75
    mov ecx, 0xACB40127
    mov edx, 0xC5E8B847
    push dword 0x46
    popfd
    mov edx, [ebp + 16]
    mov dword [0x119C], 0x67003
    invlpg [0x67000]
    fild dword [0x66FFD]
    adc [0x4215F], ax
    fistp dword [ebp + 0]
    add dword [ebp + 0], ebx
    mov [ebp + 24], bh
    mov [esi + 42], ch
    xor dword [ebp + 40], -1
    mov dword [0x1198], 0x0
    invlpg [0x66000]
    mov [0x66FFE], bl
    adc edx, edx
    mov [ebp + 52], cx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4215C
    mov ecx, 2
    call hsh
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs88:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xF72FD975
    mov ebx, 0x3330A7F8
    mov ecx, 0xA3F157AB
    mov edx, 0x1656E2E9
    push dword 0x47
    popfd
    mov bx, [esi + 14]
    mov dword [0x1198], 0x66003
    invlpg [0x66000]
    and [0x66FFC], ax
    neg dword [esi + 28]
    inc ebx
    lea ebx, [edx + edx]
    fild dword [ebp + 20]
    push edx
    and [esi + 36], ebx
    pop edx
    fistp dword [esi + 12]
    neg byte [0x4217A]
    mov dword [0x11A0], 0x68001
    invlpg [0x68000]
    dec word [0x68000]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x42178
    mov ecx, 2
    call hsh
    mov edi, 0x66FFC
    mov ecx, 2
    call hsh
    mov edi, 0x68000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs89:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xE5CBD946
    mov ebx, 0xBD084665
    mov ecx, 0x4D337E7B
    mov edx, 0x4AD6E2D5
    push dword 0x16
    popfd
    mov dword [0x119C], 0x67001
    invlpg [0x67000]
    inc word [0x67FFD]
    rcl edx, 1
    add ecx, [esi + 20]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x67FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs90:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x3194253A
    mov ebx, 0x853C9075
    mov ecx, 0xF2668154
    mov edx, 0x9204D26F
    push dword 0x803
    popfd
    sub dword [esi + 28], 1
    rcl eax, 1
    mov dword [0x11B4], 0x6D001
    invlpg [0x6D000]
    xor [0x6D79A], cx
    mov dword [0x11AC], 0x6B001
    invlpg [0x6B000]
    lock dec word [0x6BFFC]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x6BFFC
    mov ecx, 2
    call hsh
    mov edi, 0x6D798
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs91:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x4C1220E6
    mov ebx, 0x34C6006F
    mov ecx, 0x55EBC6CE
    mov edx, 0xCD9FB8B1
    push dword 0x807
    popfd
    mov [ebp + 30], dh
    mov dword [0x11B4], 0x0
    invlpg [0x6D000]
    xor cx, [0x6D000]
    mov dword [0x1194], 0x65003
    invlpg [0x65000]
    or [0x65004], al
    sub dword [esi + 40], 13194
    sub [esi + 0], cx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x65004
    mov ecx, 2
    call hsh
    mov edi, 0x6D000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs92:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x3CE04F34
    mov ebx, 0xCC6DD677
    mov ecx, 0xFAF0FEC0
    mov edx, 0xF79FACFB
    push dword 0x816
    popfd
    inc dword [esi + 36]
    inc eax
    mov dword [0x118C], 0x63001
    invlpg [0x63000]
    cmp cx, [0x63FFD]
    mov dword [0x11A4], 0x69003
    invlpg [0x69000]
    add al, [0x69FFC]
    inc ebx
    mov [ebp + 49], ch
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x63FFC
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs93:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x9B23285A
    mov ebx, 0x424F9EFC
    mov ecx, 0x15BEF259
    mov edx, 0x8133BD08
    push dword 0x7
    popfd
    mov [esi + 24], ax
    push edx
    mov dword [0x1194], 0x65003
    invlpg [0x65000]
    sub ax, [0x65000]
    pop ebx
    mov dword [0x11AC], 0x6B003
    invlpg [0x6B000]
    mov [0x6BFFF], dh
    invlpg [0x42199]
    sbb [0x42199], al
    not dword [esi + 16]
    mov [0x421BE], cl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    mov edi, 0x421BC
    mov ecx, 2
    call hsh
    mov edi, 0x65000
    mov ecx, 2
    call hsh
    mov edi, 0x6BFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs94:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x4BCC3A52
    mov ebx, 0x26476253
    mov ecx, 0xDB8FFCD0
    mov edx, 0xE2F156C7
    push dword 0x847
    popfd
    adc ebx, [ebp + 49]
    adc ch, [esi + 14]
    push edx
    mov dword [0x1188], 0x62001
    invlpg [0x62000]
    invlpg [0x62004]
    xor [0x62004], ecx
    pop eax
    dec byte [0x421D0]
    sub [ebp + 44], ebx
    xor byte [esi + 5], 5
    add eax, ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x421D0
    mov ecx, 2
    call hsh
    mov edi, 0x62004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs95:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x6DD3FCBA
    mov ebx, 0x8DF3CF99
    mov ecx, 0x59C84F99
    mov edx, 0x38FAB863
    push dword 0xC3
    popfd
    inc ebx
    inc edx
    and [esi + 35], dh
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs96:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x1794D9DF
    mov ebx, 0x0870E89E
    mov ecx, 0x66F96331
    mov edx, 0x47B37454
    push dword 0xC3
    popfd
    neg byte [esi + 50]
    mov dword [0x1188], 0x62001
    invlpg [0x62000]
    sub word [0x62FFD], -1
    sub ecx, [ebp + 36]
    mov [ebp + 36], cx
    mov dword [0x119C], 0x67001
    invlpg [0x67000]
    mov ah, [0x67004]
    mov bl, [ebp + 38]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x62FFC
    mov ecx, 2
    call hsh
    mov edi, 0x67004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs97:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xAFBCAE91
    mov ebx, 0xACD8F0D5
    mov ecx, 0x3CBCA8BE
    mov edx, 0xD2416CA5
    push dword 0x52
    popfd
    not word [esi + 4]
    not word [ebp + 32]
    mov dword [0x11A4], 0x0
    invlpg [0x69000]
    sbb [0x69FFC], al
    mov dword [0x11B0], 0x0
    invlpg [0x6C000]
    and [0x6C45C], cx
    adc word [esi + 20], 5
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6C45C
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs98:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xF4AA5115
    mov ebx, 0xE5043849
    mov ecx, 0xB121B347
    mov edx, 0x0F0F0E0E
    push dword 0x893
    popfd
    and [esi + 37], ch
    and [esi + 13], dl
    mov dword [0x119C], 0x0
    invlpg [0x67000]
    add word [0x67707], 85
    mov dword [0x11B8], 0x6E003
    invlpg [0x6E000]
    lock inc dword [0x6EFFC]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x67704
    mov ecx, 2
    call hsh
    mov edi, 0x6EFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs99:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xC02D30C2
    mov ebx, 0x70551449
    mov ecx, 0x06476442
    mov edx, 0xB7EED490
    push dword 0x2
    popfd
    mov dword [0x11A8], 0x0
    invlpg [0x6A000]
    xor byte [0x6A000], 118
    sub [esi + 21], bl
    mov dword [0x118C], 0x0
    invlpg [0x63000]
    and [0x63FFC], eax
    or dword [ebp + 16], -1
    lock inc dword [esi + 8]
    mov dword [0x11AC], 0x6B003
    invlpg [0x6B000]
    and word [0x6BFFE], 1
    fild dword [esi + 36]
    and [esi + 4], bl
    fistp dword [esi + 34]
    add dword [esi + 34], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x63FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6A000
    mov ecx, 2
    call hsh
    mov edi, 0x6BFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs100:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xE38765FB
    mov ebx, 0xB469BF6A
    mov ecx, 0x7957E39A
    mov edx, 0x0A2DFB58
    push dword 0x806
    popfd
    or word [esi + 46], -1
    invlpg [esi + 48]
    sbb [esi + 48], edx
    dec word [ebp + 43]
    mov [esi + 4], dx
    mov dword [0x1190], 0x64001
    invlpg [0x64000]
    mov [0x64FFC], ax
    mov [ebp + 52], edx
    mov dword [0x11B4], 0x6D001
    invlpg [0x6D000]
    invlpg [0x6D000]
    sbb dword [0x6D000], 5
    mov dword [0x1194], 0x65001
    invlpg [0x65000]
    or word [0x65FFC], -1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x64FFC
    mov ecx, 2
    call hsh
    mov edi, 0x65FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6D000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs101:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xE9A2EA83
    mov ebx, 0x0B88B52D
    mov ecx, 0x7B4C0B28
    mov edx, 0xB2A3E0BD
    push dword 0x8C7
    popfd
    fild dword [0x421F0]
    dec dword [ebp + 12]
    fistp dword [0x42219]
    invlpg [ebp + 36]
    or dword [ebp + 36], -1
    sub [ebp + 26], ah
    cmp ah, [esi + 57]
    add byte [esi + 29], -1
    adc cl, [ebp + 23]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x421F0
    mov ecx, 2
    call hsh
    mov edi, 0x42218
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs102:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x0511CDF7
    mov ebx, 0xD40B4E56
    mov ecx, 0x7E3C8941
    mov edx, 0x10DEEC75
    push dword 0x882
    popfd
    neg byte [esi + 35]
    inc ecx
    mov [ebp + 18], bx
    mov dword [0x1180], 0x0
    invlpg [0x60000]
    mov [0x60FFC], cl
    jno .k5830
    mov dword [0x1180], 0x60001
    invlpg [0x60000]
    adc [0x60000], bx
.k5830:
    fild dword [ebp + 0]
    push eax
    push edx
    mov dword [0x11A4], 0x69001
    invlpg [0x69000]
    sub [0x68FFE], eax
    pop edx
    pop edx
    fmul st0
    fistp dword [esi + 5]
    add dword [esi + 5], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x60000
    mov ecx, 2
    call hsh
    mov edi, 0x60FFC
    mov ecx, 2
    call hsh
    mov edi, 0x68FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs103:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xA2DE72B3
    mov ebx, 0xFF0F8534
    mov ecx, 0x19AA14FE
    mov edx, 0xB14AAF11
    push dword 0x6
    popfd
    mov dword [0x119C], 0x67003
    invlpg [0x67000]
    xor [0x677F8], cx
    mov [esi + 36], ax
    adc [ebp + 26], ebx
    mov dword [0x1188], 0x62003
    invlpg [0x62000]
    add word [0x62FFE], 1
    sub [ebp + 11], ax
    adc byte [esi + 5], 98
    mov dword [0x11A4], 0x69001
    invlpg [0x69000]
    inc dword [0x69FFC]
    lock neg word [esi + 3]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x62FFC
    mov ecx, 2
    call hsh
    mov edi, 0x677F8
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs104:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA504E688
    mov ebx, 0xEC20F693
    mov ecx, 0xEFC6CA00
    mov edx, 0x13CFC4CF
    push dword 0x896
    popfd
    and word [esi + 36], -1
    adc ecx, [ebp + 48]
    mov dword [0x1180], 0x60003
    invlpg [0x60000]
    mov [0x60B32], ax
    jz .k5962
    invlpg [0x42232]
    add [0x42232], bh
.k5962:
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x42230
    mov ecx, 2
    call hsh
    mov edi, 0x60B30
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs105:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x6A79EFF7
    mov ebx, 0x516F5431
    mov ecx, 0x555C4465
    mov edx, 0x6A365330
    push dword 0x806
    popfd
    fild dword [0x6EFFD]
    and [0x42254], ax
    fistp dword [ebp + 54]
    add dword [ebp + 54], ebx
    mov cl, [esi + 8]
    mov dword [0x1188], 0x62001
    invlpg [0x62000]
    inc word [0x62FFE]
    mov dword [0x1188], 0x62003
    invlpg [0x62000]
    invlpg [0x6217B]
    add dword [0x6217B], 85
    or word [ebp + 19], 32062
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x42254
    mov ecx, 2
    call hsh
    mov edi, 0x62178
    mov ecx, 2
    call hsh
    mov edi, 0x62FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6EFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs106:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xDE6E0737
    mov ebx, 0x0E17A2ED
    mov ecx, 0xAB81C332
    mov edx, 0x4CC9F17A
    push dword 0x817
    popfd
    xor [0x4227A], cl
    push ebx
    adc ebx, eax
    pop ecx
    dec word [esi + 50]
    sub ebx, [0x42294]
    adc byte [0x422B9], 1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x42278
    mov ecx, 2
    call hsh
    mov edi, 0x42294
    mov ecx, 2
    call hsh
    mov edi, 0x422B8
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs107:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x1DEE0C73
    mov ebx, 0x2C6D0B98
    mov ecx, 0x69A4E0C9
    mov edx, 0xA91CE801
    push dword 0x17
    popfd
    fild dword [esi + 2]
    mov dword [0x11A8], 0x6A003
    invlpg [0x6A000]
    sub word [0x6AFFC], -1
    fistp dword [esi + 36]
    add dword [esi + 36], ebx
    xor dl, [esi + 25]
    lock add [esi + 30], ax
    mov dword [0x11AC], 0x0
    invlpg [0x6B000]
    or [0x6B004], edx
    fild dword [ebp + 40]
    mov dword [0x1184], 0x0
    invlpg [0x61000]
    and [0x61FD0], ax
    mov dword [0x1198], 0x66003
    invlpg [0x66000]
    fistp dword [0x66004]
    add dword [0x66004], ebx
    lea ecx, [eax + ecx]
    jbe .k6151
    mov dword [0x1188], 0x0
    invlpg [0x62000]
    sbb [0x624EE], bl
.k6151:
    mov dword [0x118C], 0x63001
    invlpg [0x63000]
    sub [0x63FFC], ah
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x61FD0
    mov ecx, 2
    call hsh
    mov edi, 0x624EC
    mov ecx, 2
    call hsh
    mov edi, 0x63FFC
    mov ecx, 2
    call hsh
    mov edi, 0x66004
    mov ecx, 2
    call hsh
    mov edi, 0x6AFFC
    mov ecx, 2
    call hsh
    mov edi, 0x6B004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs108:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xB9E015F0
    mov ebx, 0x174CB380
    mov ecx, 0xBC0F10F4
    mov edx, 0x16DA5936
    push dword 0x8C2
    popfd
    mov [esi + 25], dh
    neg dword [0x422D6]
    adc [esi + 48], cx
    mov dword [0x1194], 0x65003
    invlpg [0x65000]
    not word [0x65004]
    adc [ebp + 4], ebx
    mov dword [0x1190], 0x0
    invlpg [0x64000]
    sub [0x64000], cx
    lea edx, [ebx + eax]
    not byte [ebp + 51]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    mov edi, 0x64000
    mov ecx, 2
    call hsh
    mov edi, 0x65004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs109:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xAAF48F10
    mov ebx, 0x17CDA4B0
    mov ecx, 0x3C89EBD1
    mov edx, 0x09F9152D
    push dword 0x3
    popfd
    mov [esi + 12], cx
    add ecx, eax
    mov dword [0x119C], 0x67001
    invlpg [0x67000]
    sub word [0x67004], 1
    not dword [ebp + 6]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x67004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs110:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xA3FD8FD3
    mov ebx, 0x596F9815
    mov ecx, 0xDBA81C72
    mov edx, 0xC310679B
    push dword 0x8C7
    popfd
    adc byte [ebp + 51], 85
    neg byte [0x42FF1]
    mov [esi + 6], dx
    mov dword [0x11B8], 0x6E001
    invlpg [0x6E000]
    or byte [0x6EFFC], 85
    lock add word [esi + 39], 85
    sub [esi + 12], dh
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x42FF0
    mov ecx, 2
    call hsh
    mov edi, 0x6EFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs111:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x69DD5881
    mov ebx, 0x197D012A
    mov ecx, 0x53638424
    mov edx, 0x5BE01409
    push dword 0x8C2
    popfd
    mov [esi + 12], ecx
    mov dword [0x1184], 0x61003
    invlpg [0x61000]
    dec byte [0x617F8]
    add [esi + 35], eax
    mov [ebp + 40], eax
    mov dword [0x11AC], 0x6B001
    invlpg [0x6B000]
    add cl, [0x6B000]
    push ebx
    not word [0x4301C]
    pop ecx
    not dword [esi + 12]
    adc ax, [ebp + 14]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    mov edi, 0x617F8
    mov ecx, 2
    call hsh
    mov edi, 0x6B000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs112:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x4F6DA123
    mov ebx, 0x406B9244
    mov ecx, 0xA097A630
    mov edx, 0xD617E92E
    push dword 0x817
    popfd
    lea ecx, [edx + ecx]
    fild dword [ebp + 8]
    not byte [ebp + 47]
    fmul st0
    mov dword [0x11B0], 0x6C001
    invlpg [0x6C000]
    fistp dword [0x6C004]
    add dword [0x6C004], ebx
    lea eax, [edx + edx]
    mov dword [0x119C], 0x67003
    invlpg [0x67000]
    dec word [0x67FFC]
    lock adc dword [esi + 30], 1
    sub byte [esi + 35], 85
    mov dword [0x11A4], 0x69001
    invlpg [0x69000]
    adc dword [0x69FFC], 85
    sub ch, [ebp + 1]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x67FFC
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6C004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs113:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x19E0D665
    mov ebx, 0x0E5FD799
    mov ecx, 0xD7D3D6C7
    mov edx, 0x32D25751
    push dword 0x92
    popfd
    mov dword [0x1180], 0x60003
    invlpg [0x60000]
    adc byte [0x60004], -1
    mov dword [0x1188], 0x62003
    invlpg [0x62000]
    invlpg [0x627F8]
    xor byte [0x627F8], 5
    mov dword [0x11A0], 0x68003
    invlpg [0x68000]
    lock inc word [0x68004]
    mov dword [0x1190], 0x0
    invlpg [0x64000]
    or [0x64FFF], cl
    and [ebp + 23], dl
    mov [esi + 16], edx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x60004
    mov ecx, 2
    call hsh
    mov edi, 0x627F8
    mov ecx, 2
    call hsh
    mov edi, 0x64FFC
    mov ecx, 2
    call hsh
    mov edi, 0x68004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs114:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xD599CE10
    mov ebx, 0x309B2102
    mov ecx, 0xB1E573F8
    mov edx, 0x1A1A0F6E
    push dword 0x83
    popfd
    sbb [ebp + 36], cl
    mov dword [0x11A0], 0x68003
    invlpg [0x68000]
    xor byte [0x68FFC], 1
    mov dword [0x1184], 0x61001
    invlpg [0x61000]
    mov eax, [0x617F8]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x617F8
    mov ecx, 2
    call hsh
    mov edi, 0x68FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs115:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x946E2989
    mov ebx, 0xBA6C95A0
    mov ecx, 0x9010A130
    mov edx, 0x96960A7D
    push dword 0x8D6
    popfd
    inc word [0x43032]
    add dh, [esi + 24]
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
    mov edi, 0x43030
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs116:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x8122FCAE
    mov ebx, 0xF977C80A
    mov ecx, 0x11F36B55
    mov edx, 0xBE4345A0
    push dword 0x17
    popfd
    invlpg [esi + 1]
    not word [esi + 1]
    xor [0x43FF0], edx
    add [esi + 40], bx
    fild dword [ebp + 44]
    not word [ebp + 14]
    fistp dword [esi + 36]
    add dword [esi + 36], ebx
    mov dword [0x1184], 0x61001
    invlpg [0x61000]
    cmp cl, [0x61000]
    mov [0x4401F], bh
    inc ecx
    mov dword [0x11A4], 0x69001
    invlpg [0x69000]
    mov [0x69FFC], dl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x43FF0
    mov ecx, 2
    call hsh
    mov edi, 0x4401C
    mov ecx, 2
    call hsh
    mov edi, 0x61000
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs117:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x17E43295
    mov ebx, 0x398485D1
    mov ecx, 0x019D0C3F
    mov edx, 0x46259C54
    push dword 0x43
    popfd
    xor cx, [0x44038]
    mov [ebp + 30], ax
    neg dword [esi + 4]
    lea ecx, [edx + ecx]
    lea eax, [ecx + eax]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x44038
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs118:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xC2D84522
    mov ebx, 0x27448D4E
    mov ecx, 0x334EA8B5
    mov edx, 0x095CBEEB
    push dword 0x803
    popfd
    mov dword [0x11A4], 0x69001
    invlpg [0x69000]
    mov [0x69FFC], eax
    sbb [esi + 0], ax
    inc eax
    invlpg [ebp + 45]
    and [ebp + 45], dx
    adc [esi + 46], al
    and byte [ebp + 19], 5
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs119:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x2FA0ED84
    mov ebx, 0x3E39B117
    mov ecx, 0x6EA25531
    mov edx, 0x3DCDF3D0
    push dword 0xD3
    popfd
    mov [esi + 43], dx
    mov dx, [ebp + 18]
    mov [ebp + 8], al
    mov dword [0x119C], 0x0
    invlpg [0x67000]
    xor [0x67FFC], bh
    mov dword [0x1180], 0x60003
    invlpg [0x60000]
    xor [0x609A8], bl
    or [ebp + 46], bl
    not word [0x44050]
    mov dword [0x1188], 0x0
    invlpg [0x62000]
    not dword [0x62000]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x44050
    mov ecx, 2
    call hsh
    mov edi, 0x609A8
    mov ecx, 2
    call hsh
    mov edi, 0x62000
    mov ecx, 2
    call hsh
    mov edi, 0x67FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs120:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA8764C85
    mov ebx, 0x415CE494
    mov ecx, 0x2B990E70
    mov edx, 0x91C2B66A
    push dword 0x8D2
    popfd
    jno .k6904
    mov [ebp + 32], dx
.k6904:
    adc [esi + 57], ecx
    push eax
    mov [0x44074], edx
    pop eax
    and [esi + 16], cx
    mov dword [0x11B8], 0x6E001
    invlpg [0x6E000]
    and [0x6E000], cl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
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
    mov edi, 0x6E000
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs121:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xC484A035
    mov ebx, 0x56F706B4
    mov ecx, 0x127A0ED9
    mov edx, 0x4085AB5E
    push dword 0x57
    popfd
    push ebx
    push ebx
    push ebx
    mov dword [0x11B4], 0x6D001
    invlpg [0x6D000]
    mov [0x6DFFC], ah
    pop eax
    pop ebx
    pop ebx
    mov dword [0x11A0], 0x0
    invlpg [0x68000]
    mov [0x68FFF], dh
    mov dword [0x1180], 0x60001
    invlpg [0x60000]
    add [0x60FFC], eax
    lea edx, [edx + edx]
    rcl eax, 1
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
    mov edi, 0x60FFC
    mov ecx, 2
    call hsh
    mov edi, 0x68FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6DFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs122:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xD38B72B9
    mov ebx, 0x8856D422
    mov ecx, 0x147D18E8
    mov edx, 0x482F278E
    push dword 0x842
    popfd
    mov [ebp + 19], ch
    dec byte [0x4409E]
    mov dword [0x119C], 0x67001
    invlpg [0x67000]
    or [0x67FFC], dl
    mov bl, [ebp + 14]
    mov dword [0x11B0], 0x6C003
    invlpg [0x6C000]
    lock or [0x6C004], bx
    xor byte [esi + 20], 1
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x4409C
    mov ecx, 2
    call hsh
    mov edi, 0x67FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6C004
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs123:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0xA143C3B9
    mov ebx, 0x2FFB6212
    mov ecx, 0x5A9D40A7
    mov edx, 0x59744718
    push dword 0x97
    popfd
    or dword [esi + 36], 1
    mov dword [0x1194], 0x65001
    invlpg [0x65000]
    invlpg [0x65FFC]
    and byte [0x65FFC], 1
    adc [esi + 40], ecx
    inc ecx
    mov [0x440B5], bl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x440B4
    mov ecx, 2
    call hsh
    mov edi, 0x65FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs124:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x3D4483B8
    mov ebx, 0x5926C8F0
    mov ecx, 0x424E5F9D
    mov edx, 0x7D851114
    push dword 0xD7
    popfd
    fild dword [esi + 38]
    mov ecx, [esi + 56]
    fmul st0
    fistp dword [ebp + 17]
    add dword [ebp + 17], ebx
    sub [ebp + 26], bx
    adc dword [0x440D0], -1
    adc ebx, ebx
    xor byte [ebp + 56], 1
    mov dword [0x118C], 0x0
    invlpg [0x63000]
    neg byte [0x63FFC]
    sbb edx, 3
    sbb [ebp + 40], ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x440D0
    mov ecx, 2
    call hsh
    mov edi, 0x63FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs125:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x46BFE013
    mov ebx, 0x4F0C53F6
    mov ecx, 0xC26414CA
    mov edx, 0x746638B2
    push dword 0x853
    popfd
    sbb ebx, 3
    invlpg [esi + 38]
    inc byte [esi + 38]
    mov dword [0x119C], 0x67001
    invlpg [0x67000]
    adc [0x67FFC], bh
    inc ebx
    inc byte [0x440F2]
    adc [0x44118], eax
    invlpg [ebp + 57]
    lock inc word [ebp + 57]
    sbb [0x4413F], ecx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x440F0
    mov ecx, 2
    call hsh
    mov edi, 0x44118
    mov ecx, 2
    call hsh
    mov edi, 0x4413C
    mov ecx, 2
    call hsh
    mov edi, 0x67FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs126:
    mov esi, 0x24000
    mov ebp, 0xA0000
    mov eax, 0x66623B3B
    mov ebx, 0xDCA6D0B4
    mov ecx, 0x36749FC9
    mov edx, 0x858E9930
    push dword 0x812
    popfd
    mov dword [0x1194], 0x65003
    invlpg [0x65000]
    lock or dword [0x64FFF], 5
    mov dword [0x11A4], 0x69003
    invlpg [0x69000]
    mov bx, [0x69FFC]
    push eax
    mov dword [0x11B4], 0x6D001
    invlpg [0x6D000]
    adc eax, [0x6DFFC]
    pop eax
    adc byte [ebp + 24], 85
    mov dword [0x11B8], 0x0
    invlpg [0x6E000]
    sbb word [0x6EFFE], 1
    sbb eax, 3
    add [0x44156], cx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x44154
    mov ecx, 2
    call hsh
    mov edi, 0x64FFC
    mov ecx, 2
    call hsh
    mov edi, 0x69FFC
    mov ecx, 2
    call hsh
    mov edi, 0x6DFFC
    mov ecx, 2
    call hsh
    mov edi, 0x6EFFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs127:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xA1B35CFE
    mov ebx, 0x48461F1C
    mov ecx, 0xCCBC5C0F
    mov edx, 0x17CACE71
    push dword 0x852
    popfd
    mov [esi + 17], eax
    and dword [esi + 40], 5
    mov [0x44170], al
    push eax
    mov dword [0x1190], 0x64001
    invlpg [0x64000]
    mov cx, [0x64900]
    pop eax
    add dword [ebp + 12], -1
    jbe .k7342
    push ebx
    sbb eax, 3
    pop ecx
.k7342:
    add cl, [esi + 38]
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x44170
    mov ecx, 2
    call hsh
    mov edi, 0x64900
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs128:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0x0D122870
    mov ebx, 0x3B5C6E81
    mov ecx, 0x0836E4B4
    mov edx, 0x317F0D1D
    push dword 0x86
    popfd
    adc ebx, ebx
    mov [ebp + 18], cx
    mov dword [0x1184], 0x61003
    invlpg [0x61000]
    adc dx, [0x61FFE]
    adc [ebp + 27], al
    xor [esi + 26], ax
    xor [esi + 34], bx
    or dword [ebp + 12], 1
    sbb [esi + 28], ebx
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x61FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    BEGIN
cs129:
    mov esi, 0x24000
    mov ebp, 0xA0000
    wbinvd
    mov eax, 0xE1F9042A
    mov ebx, 0x3D2EE722
    mov ecx, 0x089943AB
    mov edx, 0x2F3CE653
    push dword 0x93
    popfd
    push ecx
    cmp ecx, [ebp + 40]
    pop edx
    mov [esi + 3], edx
    lea edx, [ebx + eax]
    mov dword [0x1194], 0x65003
    invlpg [0x65000]
    and byte [0x65000], 5
    mov [ebp + 27], dh
    add edx, eax
    mov dword [0x1194], 0x65003
    invlpg [0x65000]
    sbb [0x65FFF], dl
    pushfd
    pushad
    and dword [esp + 32], 0x8C5
    xor edx, edx
    add edx, [esp + 28]
    rol edx, 3
    add edx, [esp + 24]
    rol edx, 3
    add edx, [esp + 20]
    rol edx, 3
    add edx, [esp + 16]
    rol edx, 3
    add edx, [esp + 32]
    OUTR edx
    xor edx, edx
    mov edi, 0x24000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0xA0000
    mov ecx, 18
    call hsh
    OUTR edx
    xor edx, edx
    mov edi, 0x65000
    mov ecx, 2
    call hsh
    mov edi, 0x65FFC
    mov ecx, 2
    call hsh
    OUTR edx
    OUTR [0x2C808]
    OUTR [0x2C80C]
    add esp, 36
    mov eax, cr0
    and eax, 0xFFFEFFFF
    mov cr0, eax
    lidt [cs:idt_desc]

    mov al, 1
    out STATUS_PORT, al
    hlt
