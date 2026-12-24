; p2i_hvfold: 700 loads of every size and place behind stores, fills and TLB misses (hvfold). The words demanded are a real Intel processor's (i5,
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
; lv12_h1 (lv12_genh.py 11 700)
    jmp near lbody
align 4
ltab:
    dd 0x40010, 0x40020, 0x40030, 0x40040, 0x40050, 0x40060, 0x40070, 0x40080
    dd 0x40090, 0x400A0, 0x400B0, 0x400C0, 0x400D0, 0x400E0, 0x400F0, 0x40100
    dd 0x40110, 0x40120, 0x40130, 0x40140, 0x40150, 0x40160, 0x40170, 0x40180
    dd 0x40190, 0x401A0, 0x401B0, 0x401C0, 0x401D0, 0x401E0, 0x401F0, 0x40200
    dd 0x40210, 0x40220, 0x40230, 0x40240, 0x40250, 0x40260, 0x40270, 0x40280
    dd 0x40290, 0x402A0, 0x402B0, 0x402C0, 0x402D0, 0x402E0, 0x402F0, 0x40300
    dd 0x40310, 0x40320, 0x40330, 0x40340, 0x40350, 0x40360, 0x40370, 0x40380
    dd 0x40390, 0x403A0, 0x403B0, 0x403C0, 0x41030, 0x41040, 0x41080, 0x41090
    dd 0x41120, 0x41170, 0x41180, 0x41190, 0x411B0, 0x411D0, 0x41200, 0x41210
    dd 0x41220, 0x41230, 0x41280, 0x412B0, 0x412D0, 0x412E0, 0x41300, 0x41310
    dd 0x41350, 0x41380, 0x42020, 0x42030, 0x42060, 0x42070, 0x42090, 0x420C0
    dd 0x420F0, 0x42130, 0x42140, 0x42150, 0x42170, 0x421A0, 0x421B0, 0x421E0
    dd 0x421F0, 0x42200, 0x42230, 0x42250, 0x42270, 0x422A0, 0x422B0, 0x422C0
    dd 0x422D0, 0x42300, 0x42340, 0x42350, 0x423A0, 0x43030, 0x43040, 0x43070
    dd 0x43090, 0x430A0, 0x430B0, 0x430F0, 0x43170, 0x43180, 0x43190, 0x431B0
    dd 0x431D0, 0x431E0, 0x431F0, 0x43270, 0x43280, 0x43290, 0x432B0, 0x43300
    dd 0x43320, 0x43330, 0x43340, 0x43360, 0x43370, 0x43390, 0x433A0, 0x44020
    dd 0x44030, 0x44040, 0x44080, 0x44090, 0x440A0, 0x440B0, 0x440D0, 0x44140
    dd 0x44150, 0x44160, 0x44210, 0x44250, 0x44280, 0x442A0, 0x442B0, 0x442C0
    dd 0x44320, 0x44350, 0x44360, 0x44390, 0x443A0, 0x443B0, 0x45010, 0x45020
    dd 0x45050, 0x450F0, 0x45130, 0x45140, 0x45150, 0x45190, 0x451A0, 0x451B0
    dd 0x451C0, 0x451D0, 0x451E0, 0x45220, 0x45230, 0x452A0, 0x452B0, 0x452F0
    dd 0x45300, 0x45330, 0x45370, 0x45380, 0x45390, 0x453A0, 0x453B0, 0x46010
    dd 0x46030, 0x46040, 0x46050, 0x46060, 0x46080, 0x460A0, 0x460B0, 0x460E0
    dd 0x46130, 0x46150, 0x46180, 0x461A0, 0x461B0, 0x461C0, 0x46210, 0x46230
    dd 0x46290, 0x462B0, 0x462D0, 0x462E0, 0x462F0, 0x46330, 0x46350, 0x46360
    dd 0x46370, 0x463A0, 0x47030, 0x47070, 0x47080, 0x47090, 0x470A0, 0x470B0
    dd 0x470C0, 0x470F0, 0x47120, 0x47130, 0x47170, 0x47180, 0x471B0, 0x471C0
    dd 0x471D0, 0x47210, 0x47230, 0x47270, 0x47290, 0x47300, 0x47360, 0x47370
    dd 0x47380, 0x47390, 0x48010, 0x48020, 0x48030, 0x48040, 0x48050, 0x48060
    dd 0x48070, 0x48080, 0x48090, 0x480A0, 0x480C0, 0x480D0, 0x480E0, 0x480F0
    dd 0x48100, 0x48110, 0x48120, 0x48140, 0x48150, 0x48160, 0x48170, 0x48180
    dd 0x48190, 0x481A0, 0x481B0, 0x481C0, 0x481D0, 0x481E0, 0x481F0, 0x48200
    dd 0x48210, 0x48220, 0x48230, 0x48240, 0x48250, 0x48260, 0x48270, 0x48280
    dd 0x48290, 0x482A0, 0x482B0, 0x482C0, 0x482D0, 0x482E0, 0x482F0, 0x48300
    dd 0x48310, 0x48320, 0x48330, 0x48340, 0x48350, 0x48360, 0x48370, 0x48380
    dd 0x48390, 0x483A0, 0x483B0, 0x483C0, 0x48840, 0x488A0, 0x488C0, 0x488D0
    dd 0x488E0, 0x48900, 0x48940, 0x48970, 0x48980, 0x489C0, 0x489D0, 0x489E0
    dd 0x48A00, 0x48A10, 0x48A70, 0x48AC0, 0x48AD0, 0x48AE0, 0x48B10, 0x48B20
    dd 0x48B50, 0x48B70, 0x48B80, 0x48B90, 0x48BA0, 0x48BB0, 0x49010, 0x49070
    dd 0x490B0, 0x490C0, 0x490E0, 0x490F0, 0x49140, 0x49150, 0x49170, 0x49190
    dd 0x491A0, 0x49210, 0x49220, 0x49230, 0x49260, 0x49280, 0x492A0, 0x492C0
    dd 0x492D0, 0x49310, 0x49320, 0x49360, 0x493B0, 0x49810, 0x49840, 0x49860
    dd 0x49890, 0x498D0, 0x498F0, 0x49900, 0x49940, 0x49990, 0x49A00, 0x49A50
    dd 0x49A60, 0x49A70, 0x49A80, 0x49A90, 0x49AE0, 0x49AF0, 0x49B00, 0x49B30
    dd 0x49B40, 0x49B50, 0x49B70, 0x49B80, 0x49BA0, 0x4A010, 0x4A040, 0x4A060
    dd 0x4A070, 0x4A080, 0x4A090, 0x4A0C0, 0x4A0D0, 0x4A0F0, 0x4A140, 0x4A180
    dd 0x4A1A0, 0x4A1B0, 0x4A1C0, 0x4A220, 0x4A230, 0x4A270, 0x4A2C0, 0x4A2D0
    dd 0x4A2E0, 0x4A300, 0x4A320, 0x4A330, 0x4A350, 0x4A810, 0x4A870, 0x4A8A0
    dd 0x4A8B0, 0x4A8D0, 0x4A900, 0x4A940, 0x4A950, 0x4A960, 0x4A990, 0x4A9C0
    dd 0x4A9D0, 0x4AA00, 0x4AA60, 0x4AA80, 0x4AAC0, 0x4AAD0, 0x4AB00, 0x4AB10
    dd 0x4AB50, 0x4AB60, 0x4AB90, 0x4ABA0, 0x4ABB0, 0x4ABC0, 0x4B010, 0x4B020
    dd 0x4B030, 0x4B040, 0x4B0D0, 0x4B0E0, 0x4B0F0, 0x4B100, 0x4B110, 0x4B120
    dd 0x4B130, 0x4B170, 0x4B180, 0x4B190, 0x4B1F0, 0x4B200, 0x4B220, 0x4B260
    dd 0x4B270, 0x4B2A0, 0x4B2B0, 0x4B2E0, 0x4B300, 0x4B310, 0x4B350, 0x4B370
    dd 0x4B380, 0x4B830, 0x4B860, 0x4B870, 0x4B890, 0x4B8B0, 0x4B8E0, 0x4B8F0
    dd 0x4B980, 0x4B9A0, 0x4B9C0, 0x4B9D0, 0x4B9E0, 0x4BA40, 0x4BA50, 0x4BAE0
    dd 0x4BB60, 0x4BB80, 0x4BB90
ltend:
lbody:
    cld
    fninit
    fldpi
    mov dword [0x39F80], 2
lagain:
    mov esi, CODE_BASE + ltab
    mov ecx, (ltend - ltab) / 4
lf: mov edi, [esi]
    add esi, 4
    lea eax, [edi * 8 + edi + 0x93A5C7F1]
    mov [edi + 0], eax
    rol eax, 7
    mov [edi + 4], eax
    rol eax, 7
    mov [edi + 8], eax
    rol eax, 7
    mov [edi + 12], eax
    rol eax, 7
    dec ecx
    jnz lf
    BEGIN
    mov esi, 3
    mov edi, 0x81C2E3F4
    mov ebp, 0x7F80A5B6
    xor eax, eax
    xor ecx, ecx
    cdq
    ; 0
    mov ebx, 0x401D0
    add word [0x401D7], di
    cmp dh, [ebx + 6]
    setb al
    push dword [0x401D9]
    pop edx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 1
    mov ebx, 0x40360
    mov eax, [0x4336C]
    mov [ebx + esi + 0x3007], di
    cmp dh, [ebx + esi * 4 + 12285]
    setb al
    mov eax, [ebx + 12296]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 2
    mov ebx, 0x48370
    mov eax, [0x48374]
    mov ecx, [0x4B380]
    xor byte [ebx + 0], 0xCB
    add dword [ebx + esi * 4 + -11], ebp
    mov ax, [0x48370]
    adc dh, [0x48370]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 3
    mov ebx, 0x400D0
    mov eax, [0x400DC]
    mov ecx, [0x400E0]
    mov [ebx + 3], di
    movzx ax, byte [ebx + 7]
    mov edx, [ebx + esi * 4 + -7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 4
    mov ebx, 0x48190
    mov eax, [0x49998]
    fst dword [ebx + esi + 0x17FF]
    add dword [0x49990], ebp
    mov dword [0x49995], 0x3096C6C8
    shl edi, 1
    mov ax, [ebx + 6144]
    movzx ecx, byte [ebx + esi + 0x1801]
    sub ax, [ebx + 6145]
    mov word [0x49992], 0xD802
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 5
    mov ebx, 0x403B0
    mov eax, [0x403BC]
    mov [ebx + esi * 4 + -12], di
    nop
    movzx ax, byte [ebx + 1]
    movsx eax, byte [ebx + 0]
    movsx ecx, byte [0x403B0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 6
    mov ebx, 0x48050
    mov ecx, [0x4A860]
    add dword [ebx + 2], ebp
    mov byte [ebx + esi + 0x5], 0x28
    xor edx, ebp
    mov edx, [ebx + 2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 7
    mov ebx, 0x48390
    mov eax, [0x4BB90]
    mov dword [ebx + 14343], 0x16759ECB
    push dword [ebx + esi + 0x3808]
    pop edx
    mov byte [0x4BB95], 0xAB
    movsx edx, word [ebx + esi + 0x3808]
    movsx eax, byte [ebx + esi + 0x3805]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 8
    mov ebx, 0x40310
    mov eax, [0x40318]
    mov ecx, [0x40320]
    fst dword [0x40311]
    mov byte [0x40310], 0x05
    shl edi, 1
    movsx edx, word [ebx + esi + 0x1]
    push dword [ebx + esi * 4 + -11]
    pop eax
    movzx ax, byte [0x40315]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 9
    mov ebx, 0x480D0
    mov eax, [0x480D4]
    mov [ebx + 10], edi
    mov ecx, [ebx + 12]
    add word [ebx + esi + 0x6], di
    mov ah, [ebx + esi + 0x9]
    mov [ebx + esi + 0x7], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 10
    mov ebx, 0x481E0
    mov eax, [0x481E0]
    mov ecx, [0x481F0]
    mov word [ebx + esi * 4 + -7], 0x3B6F
    add ecx, [ebx + esi + 0x0]
    mov ah, [ebx + 3]
    add dword [0x481E5], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 11
    mov ebx, 0x40220
    mov eax, [0x4022C]
    mov [ebx + esi + 0x6], ebp
    xor byte [ebx + esi + 0x7], 0x8C
    fst dword [0x4022A]
    xor edx, ebp
    nop
    cmp ch, [ebx + 7]
    setb al
    sub cx, [ebx + 4]
    cmp ah, [ebx + esi + 0x1]
    setb al
    mov byte [ebx + esi + 0x4], 0xAC
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 12
    mov ebx, 0x403A0
    mov eax, [0x403A8]
    mov ecx, [0x403B0]
    not byte [ebx + 3]
    mov [ebx + 3], bp
    xor byte [ebx + esi + 0x2], 0xEF
    sub dx, [ebx + esi * 4 + -9]
    mov ecx, [ebx + esi + 0x3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 13
    mov ebx, 0x48280
    mov eax, [0x49A84]
    mov ecx, [0x4A290]
    mov byte [ebx + esi * 4 + 6146], 0xE5
    mov byte [0x49A8C], 0x49
    mov [0x49A88], edi
    movzx edx, word [0x49A8E]
    add dword [ebx + 6157], ebp
    movsx cx, byte [ebx + 6157]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 14
    mov ebx, 0x40290
    mov eax, [0x40294]
    mov [0x40294], edi
    movsx edx, byte [ebx + 5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 15
    mov ebx, 0x40090
    mov byte [ebx + esi * 4 + -4], 0x13
    add dword [0x40094], ebp
    movsx cx, byte [0x40099]
    mov ecx, [ebx + 10]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 16
    mov ebx, 0x402E0
    mov byte [ebx + 4], 0x0A
    xor byte [ebx + esi + 0x2], 0x6F
    not byte [0x402E1]
    adc al, [ebx + esi * 4 + -10]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 17
    mov ebx, 0x403A0
    mov eax, [0x443AC]
    mov word [0x443A8], 0x987D
    mov dx, [ebx + 8197]
    sub ax, [0x443A8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 18
    mov ebx, 0x48010
    mov eax, [0x4A81C]
    mov byte [0x4A81B], 0xF1
    shl edi, 1
    push dword [ebx + 8202]
    pop edx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 19
    mov ebx, 0x48200
    mov eax, [0x48208]
    mov word [ebx + esi * 4 + -6], 0x18F0
    mov [ebx + 4], edi
    add word [ebx + 7], di
    movsx eax, word [0x48208]
    mov ch, [ebx + 10]
    mov ax, [ebx + 7]
    mov byte [ebx + 7], 0x89
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 20
    mov ebx, 0x40170
    mov eax, [0x4717C]
    mov byte [ebx + esi + 0x7009], 0xEE
    mov word [ebx + esi * 4 + 28667], 0xF655
    mov [0x47179], di
    movsx ecx, byte [ebx + 28681]
    movsx eax, byte [ebx + 28683]
    movsx cx, byte [ebx + esi + 0x7005]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 21
    mov ebx, 0x48160
    mov ecx, [0x48170]
    fst dword [ebx + esi + 0x1]
    mov [0x48163], bp
    mov dh, [ebx + esi * 4 + -8]
    mov edx, [ebx + 0]
    add ecx, [ebx + 4]
    not byte [ebx + esi * 4 + -12]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 22
    mov ebx, 0x40130
    not byte [ebx + esi * 4 + 20476]
    mov byte [0x45137], 0x11
    mov byte [ebx + 20484], 0x4A
    mov ch, [ebx + esi * 4 + 20475]
    movzx dx, byte [0x4513A]
    mov byte [ebx + 20490], 0x09
    movsx eax, byte [ebx + esi + 0x5005]
    mov [ebx + 20488], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 23
    mov ebx, 0x48300
    mov eax, [0x48300]
    xor byte [ebx + esi * 4 + -4], 0xB4
    mov byte [ebx + esi * 4 + 1], 0xA2
    cmp al, [ebx + 10]
    setb al
    movsx ax, byte [ebx + esi + 0x2809]
    mov edx, [ebx + esi * 4 + 10239]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 24
    mov ebx, 0x48340
    mov ecx, [0x48350]
    add dword [0x48342], ebp
    mov byte [ebx + esi * 4 + -10], 0xF0
    mov byte [0x48340], 0xAD
    movzx cx, byte [ebx + 0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 25
    mov ebx, 0x480D0
    not byte [0x498D1]
    not byte [ebx + esi + 0x1803]
    adc ah, [ebx + 6144]
    add word [ebx + esi * 4 + 6133], di
    mov ah, [ebx + esi * 4 + 6132]
    push dword [ebx + esi + 0x1800]
    pop eax
    mov [ebx + esi * 4 + 6134], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 26
    mov ebx, 0x400A0
    mov ecx, [0x460B0]
    mov [ebx + esi + 0x2FFE], bp
    sub cx, [ebx + 12293]
    mov ecx, [0x430A4]
    mov word [ebx + esi * 4 + 12278], 0xC90F
    mov edx, [ebx + esi * 4 + 12278]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 27
    mov ebx, 0x402B0
    mov eax, [0x422BC]
    mov byte [0x422BE], 0x5C
    mov edx, [0x422BF]
    movzx edx, byte [ebx + esi * 4 + 8194]
    mov ecx, [0x422BD]
    mov [ebx + esi * 4 + 8194], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 28
    mov ebx, 0x402F0
    mov eax, [0x402F0]
    mov ecx, [0x40300]
    add dword [0x402F3], ebp
    movzx dx, byte [ebx + 1]
    mov [ebx + esi + 0x-3], ebp
    movzx edx, word [0x402F0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 29
    mov ebx, 0x48320
    mov eax, [0x4832C]
    xor byte [ebx + esi * 4 + 0], 0x8C
    mov [ebx + esi + 0x7], di
    shl edi, 1
    inc ebp
    mov dx, [0x4832A]
    not byte [0x4832C]
    sub dx, [0x48329]
    mov cl, [0x4832D]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 30
    mov ebx, 0x401B0
    mov eax, [0x451B0]
    not byte [0x451B9]
    mov ecx, [ebx + esi * 4 + 20482]
    mov byte [0x451BC], 0x62
    mov ecx, [ebx + 20494]
    mov cx, [ebx + esi + 0x500A]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 31
    mov ebx, 0x40290
    mov eax, [0x43294]
    mov [0x43291], ebp
    add dword [0x43290], ebp
    mov byte [ebx + esi + 0x2FFE], 0x1E
    movzx cx, byte [ebx + esi * 4 + 28663]
    movzx ecx, word [ebx + 28676]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 32
    mov ebx, 0x403A0
    mov dword [ebx + esi + 0x5FFF], 0xE66F6DD4
    mov byte [ebx + 24577], 0x4E
    inc ebp
    adc al, [0x433A0]
    mov edx, [ebx + esi * 4 + 24564]
    mov dh, [ebx + esi + 0x6000]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 33
    mov ebx, 0x483A0
    mov eax, [0x483AC]
    mov ecx, [0x483B0]
    mov [ebx + 2], ebp
    fst dword [0x483A3]
    xor byte [ebx + 2], 0xD7
    movsx ecx, byte [ebx + esi + 0x-1]
    add word [ebx + esi * 4 + -6], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 34
    mov ebx, 0x40370
    mov eax, [0x40378]
    not byte [0x40372]
    movsx ecx, word [ebx + esi + 0x-3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 35
    mov ebx, 0x48090
    mov [ebx + esi * 4 + -7], di
    movsx ecx, byte [ebx + 5]
    mov cl, [ebx + esi * 4 + -11]
    mov [ebx + 4], edi
    movsx edx, byte [ebx + esi * 4 + -9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 36
    mov ebx, 0x48250
    mov eax, [0x49A50]
    mov ecx, [0x48A60]
    mov byte [ebx + 6147], 0xD6
    lea edi, [edi + eax]
    movsx cx, byte [ebx + esi + 0x1802]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 37
    mov ebx, 0x48220
    mov eax, [0x48224]
    mov dword [ebx + esi + 0x6], 0x6F81716D
    nop
    inc ebp
    movzx dx, byte [ebx + esi + 0x7]
    mov dword [ebx + esi * 4 + -2], 0xE17228BF
    push dword [ebx + esi + 0x6]
    pop ecx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 38
    mov ebx, 0x482F0
    mov eax, [0x482F4]
    xor byte [ebx + esi * 4 + -1], 0x70
    mov [ebx + esi * 4 + -4], ebp
    add dword [ebx + esi * 4 + -7], ebp
    push dword [ebx + 10]
    pop ecx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 39
    mov ebx, 0x481E0
    mov eax, [0x481E4]
    mov ecx, [0x489F0]
    mov [ebx + esi + 0x6], edi
    mov byte [ebx + esi + 0x1], 0x1A
    not byte [ebx + esi * 4 + -5]
    add eax, [0x489E7]
    mov cl, [ebx + esi + 0x5]
    movsx edx, word [0x489E9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 40
    mov ebx, 0x401A0
    mov eax, [0x461AC]
    mov [ebx + esi + 0x6002], edi
    mov byte [ebx + esi + 0x6000], 0xC1
    mov byte [ebx + esi + 0x5FFF], 0xAC
    mov edx, [ebx + esi * 4 + 24564]
    sub ax, [ebx + esi * 4 + 24564]
    mov al, [ebx + esi * 4 + 24568]
    not byte [0x461A4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 41
    mov ebx, 0x48320
    mov eax, [0x48328]
    not byte [ebx + esi * 4 + -2]
    lea edi, [edi + eax]
    nop
    mov eax, [0x48327]
    movsx ecx, byte [ebx + esi + 0x2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 42
    mov ebx, 0x482D0
    mov eax, [0x482DC]
    mov [0x482D5], bp
    nop
    inc ebp
    push dword [0x482D1]
    pop eax
    xor byte [ebx + 0], 0xC9
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 43
    mov ebx, 0x40340
    mov eax, [0x40340]
    mov byte [ebx + esi * 4 + -7], 0x9F
    add word [ebx + 1], di
    mov byte [ebx + esi + 0x3], 0x26
    movsx ecx, byte [ebx + esi * 4 + -10]
    mov [0x40343], di
    mov cx, [ebx + esi * 4 + -9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 44
    mov ebx, 0x48240
    mov ecx, [0x48250]
    mov [ebx + esi * 4 + -12], ebp
    mov byte [ebx + 3], 0x17
    movzx cx, byte [ebx + esi * 4 + -12]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 45
    mov ebx, 0x48390
    mov eax, [0x48398]
    mov ecx, [0x483A0]
    mov [ebx + esi + 0xB], ebp
    add ecx, [ebx + esi + 0x8]
    add dword [ebx + esi * 4 + -3], ebp
    mov eax, [0x4839B]
    add dword [ebx + 10], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 46
    mov ebx, 0x40230
    mov eax, [0x47230]
    mov byte [ebx + 28683], 0xB8
    mov byte [ebx + esi * 4 + 28665], 0xFE
    xor byte [ebx + esi * 4 + 28669], 0xE3
    nop
    adc dh, [0x47239]
    mov ax, [ebx + 28681]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 47
    mov ebx, 0x40390
    mov byte [ebx + 28677], 0x3A
    mov [ebx + esi * 4 + 28661], bp
    xor byte [0x47391], 0xC0
    mov dx, [ebx + esi + 0x4002]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 48
    mov ebx, 0x40090
    mov ecx, [0x400A0]
    mov [0x40098], bp
    mov [ebx + esi + 0x5], bp
    mov [ebx + 8], edi
    mov cx, [ebx + esi * 4 + -5]
    adc dl, [ebx + 9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 49
    mov ebx, 0x40340
    mov eax, [0x4034C]
    xor byte [ebx + esi + 0x8], 0x79
    fst dword [ebx + 7]
    movzx dx, byte [0x40348]
    mov [ebx + 9], bp
    movsx edx, byte [ebx + 10]
    not byte [ebx + 6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 50
    mov ebx, 0x48010
    mov ecx, [0x48020]
    mov byte [ebx + 3], 0xDB
    mov word [0x48014], 0x8A69
    movzx dx, byte [ebx + 6]
    mov [ebx + 3], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 51
    mov ebx, 0x48170
    mov eax, [0x4817C]
    mov ecx, [0x48180]
    mov [ebx + esi * 4 + -10], edi
    shl edi, 1
    mov eax, [0x48174]
    xor byte [ebx + esi * 4 + -9], 0x41
    movsx cx, byte [ebx + esi * 4 + -9]
    mov byte [ebx + esi * 4 + -7], 0x85
    mov al, [0x48175]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 52
    mov ebx, 0x482C0
    mov eax, [0x492C4]
    mov [ebx + esi * 4 + 4085], edi
    not byte [ebx + 4096]
    lea edi, [edi + eax]
    xor edx, ebp
    adc dh, [0x492C0]
    movsx eax, word [ebx + esi * 4 + 4084]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 53
    mov ebx, 0x48010
    mov eax, [0x48010]
    mov ecx, [0x48020]
    fst dword [ebx + 9]
    xor byte [ebx + esi + 0x9], 0xF8
    shl edi, 1
    cmp al, [ebx + 10]
    setb al
    movzx ax, byte [ebx + 8]
    movsx ecx, word [ebx + esi * 4 + -3]
    mov word [0x48019], 0xCF8E
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 54
    mov ebx, 0x40310
    mov eax, [0x40314]
    mov [ebx + 13], di
    movsx cx, byte [0x4031D]
    adc dh, [0x4031A]
    mov byte [ebx + esi + 0xA], 0xE0
    cmp cl, [ebx + esi * 4 + 3]
    setb al
    mov [0x4031B], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 55
    mov ebx, 0x48080
    mov eax, [0x4808C]
    mov [ebx + esi + 0x0], bp
    movsx edx, byte [0x48084]
    mov ch, [ebx + esi + 0x-3]
    mov [ebx + esi * 4 + -12], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 56
    mov ebx, 0x40010
    mov [ebx + esi * 4 + -10], ebp
    mov byte [ebx + esi + 0x0], 0x06
    mov cx, [ebx + 3]
    movzx eax, byte [ebx + esi + 0x1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 57
    mov ebx, 0x401D0
    mov eax, [0x451D8]
    mov ecx, [0x421E0]
    mov dword [ebx + esi + 0x500A], 0x3EA5E331
    movsx ecx, byte [ebx + esi + 0x500B]
    fst dword [ebx + esi + 0x5005]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 58
    mov ebx, 0x483A0
    mov eax, [0x483A0]
    not byte [0x483A9]
    mov [ebx + esi + 0x7], ebp
    add dword [ebx + esi + 0x7], ebp
    mov eax, [ebx + esi + 0x4]
    sub dx, [0x483A8]
    movzx eax, byte [ebx + 11]
    xor byte [ebx + 12], 0x09
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 59
    mov ebx, 0x481C0
    mov ecx, [0x4B1D0]
    mov word [ebx + esi * 4 + 10234], 0x97D0
    mov dword [0x4A9C6], 0x1FE52D27
    movsx ecx, byte [ebx + esi * 4 + 10234]
    add eax, [0x4A9C5]
    add eax, [ebx + 10242]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 60
    mov ebx, 0x48210
    mov eax, [0x4821C]
    fst dword [0x4821B]
    mov ch, [ebx + 11]
    mov ecx, [ebx + esi + 0x9]
    mov [ebx + esi + 0x6], bp
    cmp ch, [ebx + 9]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 61
    mov ebx, 0x48140
    mov eax, [0x48140]
    add dword [ebx + esi + 0x3], ebp
    mov [0x48144], ebp
    nop
    shl edi, 1
    movsx ax, byte [ebx + esi * 4 + -3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 62
    mov ebx, 0x400F0
    xor byte [0x400F6], 0xC8
    movsx eax, byte [ebx + 12]
    movsx ax, byte [ebx + 10]
    mov [ebx + esi * 4 + -2], bp
    mov ax, [ebx + esi + 0x7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 63
    mov ebx, 0x48360
    mov eax, [0x49368]
    mov byte [0x49360], 0x58
    add dword [0x49360], ebp
    xor edx, ebp
    lea edi, [edi + eax]
    mov eax, [ebx + 4096]
    add edx, [ebx + esi + 0xFFD]
    mov eax, [ebx + esi * 4 + 4086]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 64
    mov ebx, 0x40240
    mov eax, [0x40240]
    mov byte [ebx + 3], 0x5A
    movzx ecx, word [0x40240]
    movzx edx, word [ebx + esi + 0x0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 65
    mov ebx, 0x481F0
    mov eax, [0x481F8]
    mov ecx, [0x48200]
    mov byte [ebx + esi + 0x4], 0x26
    xor edx, ebp
    shl edi, 1
    adc ah, [ebx + esi * 4 + -9]
    mov [ebx + esi * 4 + -7], bp
    mov ecx, [ebx + esi + 0x1]
    mov byte [ebx + esi + 0x0], 0x64
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 66
    mov ebx, 0x48200
    mov eax, [0x48A04]
    mov ecx, [0x4AA10]
    mov [ebx + esi * 4 + 2048], ebp
    mov byte [ebx + esi * 4 + 2045], 0xDF
    mov dh, [ebx + esi * 4 + 2045]
    mov [ebx + esi * 4 + 2050], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 67
    mov ebx, 0x48180
    mov [0x48188], bp
    mov [0x4818D], bp
    lea edi, [edi + eax]
    movsx edx, byte [0x4818E]
    cmp ch, [ebx + 14]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 68
    mov ebx, 0x482F0
    mov [0x482F9], ebp
    add dword [0x482FA], ebp
    nop
    xor edx, ebp
    mov edx, [ebx + 8]
    mov ecx, [ebx + 12]
    mov [ebx + esi * 4 + -1], edi
    mov eax, [ebx + 12]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 69
    mov ebx, 0x400A0
    mov byte [ebx + esi * 4 + -7], 0x42
    mov byte [ebx + 9], 0xBC
    mov [ebx + 8], ebp
    mov eax, [ebx + esi * 4 + -3]
    xor byte [ebx + esi + 0x3], 0x07
    movzx dx, byte [ebx + esi * 4 + -2]
    mov al, [ebx + 9]
    mov [0x400A7], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 70
    mov ebx, 0x402D0
    mov [ebx + esi * 4 + -12], ebp
    mov al, [ebx + esi * 4 + -8]
    movsx cx, byte [0x402D3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 71
    mov ebx, 0x481B0
    mov eax, [0x4A1B8]
    mov ecx, [0x499C0]
    mov [ebx + 8203], di
    mov [ebx + esi * 4 + 8189], di
    mov [ebx + 8204], edi
    inc ebp
    shl edi, 1
    mov cx, [ebx + esi * 4 + 8191]
    fst dword [0x4A1B7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 72
    mov ebx, 0x40160
    mov eax, [0x44160]
    mov [0x44160], edi
    mov dl, [0x44160]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 73
    mov ebx, 0x400A0
    mov eax, [0x400A4]
    mov byte [ebx + 11], 0xA4
    xor byte [ebx + esi * 4 + -3], 0x4E
    mov [ebx + esi * 4 + -2], ebp
    nop
    lea edi, [edi + eax]
    mov ecx, [0x400A8]
    add dword [ebx + esi * 4 + -2], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 74
    mov ebx, 0x401F0
    mov eax, [0x401FC]
    add dword [ebx + esi + 0x0], ebp
    lea edi, [edi + eax]
    nop
    mov al, [0x401F3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 75
    mov ebx, 0x40200
    mov eax, [0x40204]
    fst dword [ebx + esi * 4 + -12]
    mov byte [ebx + esi + 0x-3], 0x52
    xor edx, ebp
    shl edi, 1
    mov ch, [0x40200]
    mov dl, [0x40200]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 76
    mov ebx, 0x481A0
    mov eax, [0x481A0]
    mov word [ebx + esi + 0x-3], 0xF95A
    mov [ebx + esi + 0x-1], ebp
    xor edx, ebp
    mov ecx, [ebx + esi + 0x-3]
    mov ecx, [ebx + esi + 0x-3]
    add word [ebx + esi + 0x-3], di
    mov ch, [ebx + 0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 77
    mov ebx, 0x48240
    mov eax, [0x4BA48]
    fst dword [ebx + 14348]
    nop
    mov edx, [ebx + esi * 4 + 14337]
    movzx edx, byte [ebx + 14348]
    movsx ecx, byte [ebx + esi * 4 + 14333]
    xor byte [ebx + 14347], 0x7D
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 78
    mov ebx, 0x401C0
    add dword [0x401C9], ebp
    xor byte [ebx + 9], 0x62
    mov ch, [ebx + 7]
    add ecx, [0x401C8]
    add dword [ebx + esi * 4 + -4], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 79
    mov ebx, 0x40040
    mov byte [ebx + 16389], 0x51
    lea edi, [edi + eax]
    shl edi, 1
    mov dl, [0x44043]
    mov ecx, [ebx + esi * 4 + 16375]
    cmp cl, [ebx + esi + 0x3003]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 80
    mov ebx, 0x48330
    mov eax, [0x4833C]
    add word [ebx + 7], di
    mov [ebx + 7], edi
    mov word [ebx + esi * 4 + -8], 0x7B2C
    add eax, [ebx + esi + 0x0]
    movsx eax, byte [ebx + 4]
    xor byte [0x48336], 0x6C
    movzx dx, byte [0x48336]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 81
    mov ebx, 0x482A0
    mov eax, [0x482A0]
    mov dword [ebx + 0], 0x79421F07
    lea edi, [edi + eax]
    push dword [0x482A2]
    pop eax
    movzx cx, byte [ebx + 2]
    sub dx, [ebx + esi + 0x2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 82
    mov ebx, 0x40380
    mov eax, [0x41384]
    mov byte [ebx + 4102], 0x10
    nop
    adc ch, [ebx + esi + 0x1003]
    movzx edx, byte [ebx + 4103]
    push dword [ebx + esi + 0x1005]
    pop edx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 83
    mov ebx, 0x482A0
    mov eax, [0x482A8]
    mov byte [ebx + 9], 0x39
    shl edi, 1
    inc ebp
    movzx eax, word [ebx + esi + 0x1]
    movzx eax, byte [ebx + esi * 4 + -3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 84
    mov ebx, 0x48260
    mov eax, [0x4B260]
    mov ecx, [0x4A270]
    add word [ebx + esi * 4 + 12287], di
    mov dword [ebx + esi * 4 + 12291], 0xF4065A44
    not byte [ebx + esi + 0x3007]
    push dword [ebx + esi + 0x3006]
    pop eax
    movzx ax, byte [ebx + esi * 4 + 12288]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 85
    mov ebx, 0x48310
    mov eax, [0x49314]
    mov dword [ebx + esi + 0x1000], 0x5FE17B1B
    push dword [0x49317]
    pop eax
    not byte [0x49311]
    mov edx, [ebx + 4100]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 86
    mov ebx, 0x40130
    mov eax, [0x45134]
    mov byte [0x45138], 0x6B
    mov dword [ebx + esi * 4 + 20480], 0x51CA52B4
    shl edi, 1
    mov dl, [ebx + esi * 4 + 28672]
    fst dword [ebx + esi + 0x5007]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 87
    mov ebx, 0x48180
    mov eax, [0x48180]
    mov [ebx + 11], ebp
    mov byte [ebx + 13], 0xFB
    mov [0x4818D], ebp
    movsx eax, word [ebx + esi + 0x9]
    movsx ax, byte [ebx + esi * 4 + -5]
    mov [ebx + 9], bp
    mov cl, [ebx + 11]
    mov byte [ebx + esi + 0x4], 0xDC
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 88
    mov ebx, 0x402D0
    mov eax, [0x462DC]
    add word [ebx + 24588], di
    mov [ebx + 24584], bp
    mov word [ebx + esi + 0x6005], 0x3DB6
    movzx edx, byte [0x422D6]
    mov al, [0x422DC]
    sub dx, [ebx + esi * 4 + 24573]
    mov word [ebx + 24584], 0x33FE
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 89
    mov ebx, 0x40010
    mov dword [0x40017], 0x97865060
    mov byte [ebx + esi + 0x1], 0x8F
    mov word [ebx + 9], 0x1CC1
    push dword [0x40015]
    pop eax
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 90
    mov ebx, 0x48160
    mov eax, [0x48164]
    mov ecx, [0x48170]
    add word [ebx + esi * 4 + -2], di
    xor byte [ebx + 9], 0x08
    mov [ebx + esi + 0xA], ebp
    inc ebp
    mov dl, [ebx + esi * 4 + -3]
    movsx eax, byte [0x48169]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 91
    mov ebx, 0x40370
    mov eax, [0x46370]
    mov ecx, [0x45380]
    mov [ebx + 24583], edi
    mov byte [0x46374], 0xAF
    add dword [ebx + 24584], ebp
    xor edx, ebp
    adc al, [ebx + 24581]
    mov ah, [0x45375]
    mov dh, [ebx + 24585]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 92
    mov ebx, 0x48050
    mov eax, [0x4805C]
    mov ecx, [0x4B860]
    fst dword [ebx + 9]
    mov cx, [0x4805B]
    mov [ebx + esi + 0x9], ebp
    sub ax, [ebx + esi + 0x9]
    mov [ebx + esi * 4 + -2], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 93
    mov ebx, 0x401C0
    mov eax, [0x401C8]
    add word [ebx + 2], di
    mov dx, [0x401C0]
    movsx eax, byte [ebx + 1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 94
    mov ebx, 0x40380
    mov eax, [0x40388]
    mov dword [ebx + esi + 0x3], 0x24CB7AA0
    mov dword [ebx + 7], 0x1702371C
    add dword [0x40387], ebp
    add edx, [ebx + 6]
    mov word [0x40386], 0xF139
    movsx edx, word [ebx + 8]
    mov [ebx + esi * 4 + -3], ebp
    mov eax, [ebx + esi + 0x6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 95
    mov ebx, 0x400F0
    mov eax, [0x470FC]
    mov ecx, [0x46100]
    mov byte [0x470F6], 0x01
    add dword [0x470FB], ebp
    cmp cl, [ebx + esi * 4 + 28666]
    setb al
    mov eax, [ebx + esi + 0x7002]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 96
    mov ebx, 0x40110
    add dword [0x40113], ebp
    mov eax, [ebx + esi * 4 + -8]
    xor byte [ebx + esi * 4 + -10], 0xA6
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 97
    mov ebx, 0x48390
    mov eax, [0x48390]
    add word [0x48395], di
    mov byte [0x48392], 0x6F
    nop
    lea edi, [edi + eax]
    movsx dx, byte [ebx + 6]
    mov ecx, [ebx + esi + 0x1]
    adc dh, [ebx + esi + 0x4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 98
    mov ebx, 0x40060
    mov eax, [0x46064]
    mov dword [ebx + esi * 4 + 24570], 0x25EBCA75
    mov byte [ebx + 24584], 0x10
    mov al, [ebx + 24583]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 99
    mov ebx, 0x480A0
    mov eax, [0x480A0]
    mov ecx, [0x480B0]
    mov [ebx + 2], ebp
    mov byte [ebx + esi + 0x-3], 0xF9
    nop
    mov ecx, [0x480A0]
    mov edx, [ebx + esi + 0x-3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 100
    mov ebx, 0x40330
    mov eax, [0x40338]
    mov ecx, [0x40340]
    fst dword [0x40337]
    add dword [ebx + esi + 0x4], ebp
    mov [0x40335], edi
    adc cl, [ebx + esi * 4 + -2]
    mov dword [0x40336], 0x9B03E740
    push dword [ebx + esi + 0x6]
    pop edx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 101
    mov ebx, 0x402A0
    mov ecx, [0x402B0]
    mov byte [ebx + 4], 0xB0
    mov byte [ebx + esi * 4 + -9], 0xAA
    shl edi, 1
    lea edi, [edi + eax]
    sub dx, [ebx + 6]
    mov al, [ebx + esi * 4 + -8]
    movsx ecx, byte [ebx + esi * 4 + -5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 102
    mov ebx, 0x481F0
    mov byte [ebx + 0], 0x08
    movsx ecx, word [ebx + 3]
    mov cx, [ebx + 2]
    add dword [ebx + 6], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 103
    mov ebx, 0x48210
    mov eax, [0x48218]
    mov byte [ebx + esi + 0x4], 0xB7
    sub dx, [ebx + esi + 0x-1]
    push dword [ebx + esi + 0x3]
    pop edx
    xor byte [ebx + esi + 0x-1], 0x48
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 104
    mov ebx, 0x48090
    mov eax, [0x48098]
    mov ecx, [0x480A0]
    mov byte [ebx + 2], 0x56
    mov [0x48093], ebp
    add eax, [ebx + esi * 4 + -7]
    mov [0x48095], ebp
    movzx edx, byte [0x48093]
    mov ah, [0x48095]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 105
    mov ebx, 0x48180
    mov eax, [0x48984]
    add dword [ebx + esi + 0x7FD], ebp
    add edx, [ebx + esi * 4 + 2040]
    mov edx, [ebx + esi + 0x7FD]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 106
    mov ebx, 0x40030
    mov eax, [0x40034]
    mov [ebx + esi * 4 + -12], di
    movzx ecx, byte [0x40031]
    mov [0x40030], edi
    movsx ecx, word [ebx + 0]
    adc al, [ebx + esi + 0x-3]
    not byte [ebx + esi * 4 + -12]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 107
    mov ebx, 0x48270
    mov eax, [0x48278]
    mov ecx, [0x48280]
    mov byte [ebx + esi * 4 + -3], 0xF6
    sub ax, [ebx + 15]
    add word [ebx + 11], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 108
    mov ebx, 0x40270
    mov eax, [0x4027C]
    mov byte [ebx + esi + 0x0], 0x04
    mov word [ebx + esi * 4 + -8], 0x65E1
    movsx edx, word [ebx + esi + 0x-1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 109
    mov ebx, 0x48060
    mov eax, [0x4A060]
    mov ecx, [0x4B070]
    mov [ebx + 8205], ebp
    mov word [ebx + esi + 0x200A], 0x981B
    adc dl, [ebx + esi + 0x200A]
    mov dx, [ebx + esi * 4 + 8195]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 110
    mov ebx, 0x40230
    mov eax, [0x40230]
    mov word [ebx + esi + 0x7], 0xE4BB
    mov dword [0x40236], 0x9022BA4D
    add word [ebx + esi * 4 + 0], di
    lea edi, [edi + eax]
    movzx edx, byte [ebx + esi * 4 + -1]
    mov edx, [ebx + 9]
    mov [ebx + 9], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 111
    mov ebx, 0x481E0
    mov eax, [0x481E0]
    mov ecx, [0x481F0]
    mov byte [0x481E7], 0xDB
    mov [0x481E7], di
    push dword [ebx + esi * 4 + -6]
    pop edx
    mov eax, [ebx + 8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 112
    mov ebx, 0x402F0
    mov eax, [0x402F0]
    mov ecx, [0x40300]
    mov [ebx + esi + 0xC], bp
    shl edi, 1
    inc ebp
    movsx edx, byte [ebx + esi * 4 + 1]
    mov cl, [ebx + 11]
    movzx edx, word [ebx + esi * 4 + 3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 113
    mov ebx, 0x40050
    mov ecx, [0x40060]
    xor byte [ebx + 7], 0xC2
    shl edi, 1
    inc ebp
    movsx ax, byte [ebx + 6]
    movzx ecx, byte [0x40058]
    add dword [0x40056], ebp
    mov cl, [0x40056]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 114
    mov ebx, 0x40350
    mov eax, [0x40350]
    xor byte [ebx + 9], 0x85
    add dword [ebx + 10], ebp
    add dword [ebx + 14], ebp
    xor edx, ebp
    xor edx, ebp
    push dword [ebx + esi * 4 + 2]
    pop ecx
    fst dword [ebx + esi + 0xA]
    movsx ecx, word [ebx + 12]
    mov edx, [ebx + 10]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 115
    mov ebx, 0x48300
    mov word [ebx + esi * 4 + 12287], 0x3CEE
    movsx ecx, byte [ebx + esi + 0x3009]
    cmp al, [ebx + esi + 0x3009]
    setb al
    push dword [ebx + esi * 4 + 12289]
    pop eax
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 116
    mov ebx, 0x48040
    mov dword [ebx + esi + 0x809], 0x76A9F3B9
    add ecx, [ebx + 12294]
    mov dl, [ebx + esi + 0x803]
    cmp dh, [ebx + esi * 4 + 2047]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 117
    mov ebx, 0x48170
    mov eax, [0x48170]
    xor byte [0x48179], 0x7A
    adc ah, [ebx + esi * 4 + -1]
    mov [ebx + 12], ebp
    movzx ecx, word [0x4817D]
    movsx edx, byte [ebx + esi * 4 + -2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 118
    mov ebx, 0x48320
    mov [ebx + 12], ebp
    mov byte [0x4832D], 0x8A
    mov [ebx + 9], di
    xor edx, ebp
    movsx ecx, word [0x4832D]
    movsx dx, byte [ebx + 9]
    mov [ebx + esi * 4 + -2], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 119
    mov ebx, 0x40210
    not byte [0x40213]
    add dword [ebx + esi * 4 + -12], ebp
    mov dh, [0x40210]
    mov [ebx + esi + 0x-2], di
    add eax, [0x40210]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 120
    mov ebx, 0x40350
    mov eax, [0x4635C]
    mov [ebx + esi * 4 + 24573], di
    mov [ebx + 24588], edi
    movzx eax, byte [0x4435D]
    mov word [0x4635B], 0xDD77
    push dword [ebx + esi + 0x6007]
    pop ecx
    mov [0x4635D], edi
    push dword [ebx + esi * 4 + 24577]
    pop eax
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 121
    mov ebx, 0x481A0
    xor byte [ebx + esi * 4 + 4089], 0x76
    mov [ebx + esi + 0xFFD], edi
    movsx eax, byte [ebx + esi * 4 + 4089]
    movzx dx, byte [0x491A4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 122
    mov ebx, 0x48230
    mov eax, [0x4823C]
    fst dword [ebx + esi + 0x-3]
    mov [0x48236], ebp
    mov [ebx + 5], ebp
    push dword [ebx + esi + 0x-3]
    pop eax
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 123
    mov ebx, 0x400B0
    mov eax, [0x400B0]
    mov ecx, [0x400C0]
    fst dword [0x400B2]
    mov [ebx + esi + 0x-1], di
    inc ebp
    mov ecx, [0x400B2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 124
    mov ebx, 0x40170
    mov eax, [0x43178]
    mov ecx, [0x45180]
    fst dword [0x43175]
    mov dword [ebx + 12292], 0x6C04806
    movzx dx, byte [0x43170]
    mov [ebx + esi * 4 + 12276], di
    mov ch, [0x43170]
    mov cx, [ebx + esi * 4 + 12278]
    mov byte [0x43175], 0x0A
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 125
    mov ebx, 0x482B0
    mov word [ebx + esi * 4 + 12287], 0xCFA3
    mov dword [ebx + 12293], 0x708C8835
    mov [ebx + esi + 0x3004], ebp
    movsx eax, byte [ebx + 12294]
    mov [0x4B2B5], ebp
    sub ax, [ebx + esi * 4 + 12285]
    push dword [0x4B2B7]
    pop ecx
    add word [0x4B2B7], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 126
    mov ebx, 0x40170
    mov eax, [0x40178]
    mov [0x40173], ebp
    mov byte [ebx + esi * 4 + -4], 0x6B
    movzx ecx, word [ebx + esi + 0x0]
    movsx cx, byte [0x40177]
    mov [0x40174], ebp
    add eax, [0x40179]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 127
    mov ebx, 0x481D0
    fst dword [ebx + esi + 0x1]
    mov word [0x481D8], 0x065D
    nop
    nop
    mov edx, [0x481D6]
    add eax, [0x481D3]
    movsx ecx, byte [ebx + esi + 0x3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 128
    mov ebx, 0x48340
    mov eax, [0x48348]
    mov byte [ebx + esi + 0x3], 0xEB
    mov byte [ebx + esi * 4 + -6], 0x3A
    mov [ebx + esi * 4 + -9], edi
    mov eax, [ebx + esi * 4 + -6]
    mov byte [ebx + esi + 0x0], 0xB9
    mov al, [ebx + 7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 129
    mov ebx, 0x48100
    add word [ebx + esi * 4 + 2039], di
    mov cl, [ebx + esi * 4 + 2040]
    mov edx, [ebx + esi * 4 + 2037]
    mov ah, [0x49902]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 130
    mov ebx, 0x480C0
    mov word [ebx + esi * 4 + -12], 0x0264
    shl edi, 1
    nop
    cmp cl, [ebx + esi + 0x1]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 131
    mov ebx, 0x400D0
    mov ecx, [0x400E0]
    mov [ebx + esi * 4 + 3], ebp
    add ecx, [ebx + 15]
    movzx edx, byte [ebx + esi * 4 + -3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 132
    mov ebx, 0x48150
    mov ecx, [0x48160]
    mov byte [ebx + esi + 0x5], 0x01
    nop
    shl edi, 1
    sub cx, [ebx + esi + 0x3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 133
    mov ebx, 0x40180
    mov eax, [0x47188]
    xor byte [ebx + 28678], 0x75
    mov [ebx + 28681], di
    nop
    nop
    adc cl, [ebx + 28683]
    mov ch, [0x47189]
    push dword [0x4718A]
    pop eax
    mov [ebx + esi + 0x7009], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 134
    mov ebx, 0x481B0
    mov eax, [0x481B4]
    mov word [ebx + esi * 4 + 1], 0xB799
    add dword [ebx + esi + 0x7], ebp
    mov byte [ebx + esi * 4 + 1], 0x5C
    sub cx, [ebx + 11]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 135
    mov ebx, 0x40290
    mov eax, [0x46298]
    mov word [ebx + esi * 4 + 24566], 0x0DCC
    add word [ebx + 24577], di
    mov ecx, [ebx + esi * 4 + 24566]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 136
    mov ebx, 0x402C0
    mov byte [0x402C0], 0xAB
    mov [ebx + esi + 0x-2], bp
    lea edi, [edi + eax]
    sub cx, [ebx + 0]
    adc dl, [ebx + esi + 0x0]
    add word [ebx + esi + 0x1], di
    movsx dx, byte [ebx + esi + 0x-3]
    mov [ebx + 0], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 137
    mov ebx, 0x40300
    mov eax, [0x40308]
    xor byte [ebx + esi + 0x0], 0x9E
    mov byte [ebx + 6], 0x02
    mov [ebx + esi + 0x-1], di
    mov dh, [ebx + 2]
    mov byte [0x40307], 0x82
    adc ah, [ebx + esi + 0x3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 138
    mov ebx, 0x48260
    mov eax, [0x4AA60]
    mov byte [ebx + 10250], 0xAC
    mov ch, [0x49A66]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 139
    mov ebx, 0x48300
    xor byte [ebx + esi * 4 + 8184], 0xF6
    mov cx, [ebx + 8197]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 140
    mov ebx, 0x40310
    mov eax, [0x41314]
    add word [ebx + esi * 4 + 4086], di
    xor byte [ebx + esi + 0xFFD], 0x7D
    cmp dh, [ebx + 4099]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 141
    mov ebx, 0x40370
    mov eax, [0x40378]
    add dword [ebx + 5], ebp
    movzx ecx, byte [ebx + esi * 4 + -2]
    mov byte [ebx + esi + 0x7], 0x50
    mov edx, [ebx + 6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 142
    mov ebx, 0x40330
    mov byte [ebx + 11], 0x99
    adc ah, [0x40338]
    push dword [ebx + esi + 0x5]
    pop eax
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 143
    mov ebx, 0x40320
    add word [ebx + 6], di
    mov byte [0x40328], 0xC6
    mov edx, [ebx + 6]
    movsx edx, byte [ebx + 6]
    adc al, [ebx + esi + 0x1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 144
    mov ebx, 0x480C0
    mov eax, [0x490CC]
    mov ecx, [0x498D0]
    mov [ebx + esi + 0xFFE], ebp
    movsx eax, byte [ebx + esi * 4 + 4086]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 145
    mov ebx, 0x40300
    mov eax, [0x42300]
    add word [ebx + esi + 0x2008], di
    movsx eax, byte [ebx + esi + 0x2004]
    adc cl, [ebx + esi * 4 + 8192]
    mov dh, [0x4530B]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 146
    mov ebx, 0x48120
    mov eax, [0x48128]
    xor byte [ebx + esi + 0x7], 0x54
    inc ebp
    movzx cx, byte [0x48128]
    not byte [ebx + 9]
    push dword [0x48129]
    pop edx
    xor byte [ebx + 11], 0x25
    mov ax, [ebx + esi * 4 + -6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 147
    mov ebx, 0x48020
    mov eax, [0x48020]
    mov [ebx + esi + 0x1], ebp
    lea edi, [edi + eax]
    nop
    movzx cx, byte [ebx + esi * 4 + -8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 148
    mov ebx, 0x40260
    mov eax, [0x4026C]
    mov ecx, [0x40270]
    mov word [ebx + esi * 4 + 0], 0x200A
    mov ax, [0x4026A]
    sub dx, [ebx + esi + 0x8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 149
    mov ebx, 0x40150
    mov eax, [0x46150]
    add word [ebx + 24581], di
    mov byte [ebx + esi * 4 + 24567], 0x2D
    mov edx, [ebx + 24582]
    sub cx, [ebx + 24582]
    mov word [0x46151], 0x5C7C
    movzx ecx, word [ebx + esi * 4 + 24568]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 150
    mov ebx, 0x48280
    mov eax, [0x48280]
    mov dword [0x48284], 0x375B1F29
    mov edx, [ebx + esi + 0x2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 151
    mov ebx, 0x48050
    mov eax, [0x4805C]
    mov ecx, [0x48060]
    xor byte [ebx + 4], 0x7B
    cmp cl, [ebx + esi + 0x6]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 152
    mov ebx, 0x48140
    mov eax, [0x4814C]
    mov ecx, [0x48150]
    mov [0x48148], ebp
    add dword [0x48143], ebp
    inc ebp
    mov dx, [0x48148]
    mov [0x48144], bp
    mov dh, [ebx + esi * 4 + -3]
    adc dl, [ebx + 4]
    mov [ebx + esi + 0x3], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 153
    mov ebx, 0x481C0
    mov eax, [0x4A1C4]
    mov byte [ebx + esi + 0x1FFE], 0x4D
    mov byte [ebx + esi * 4 + 8180], 0x61
    movsx ax, byte [ebx + esi + 0x1FFD]
    movsx ecx, byte [ebx + esi + 0x1FFD]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 154
    mov ebx, 0x40030
    mov byte [ebx + esi * 4 + 1], 0xF7
    nop
    inc ebp
    movsx eax, byte [ebx + esi * 4 + 0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 155
    mov ebx, 0x48010
    mov eax, [0x4B01C]
    mov [ebx + esi * 4 + 12286], ebp
    not byte [0x4B01E]
    xor edx, ebp
    mov dh, [ebx + 12297]
    mov [ebx + esi * 4 + 12284], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 156
    mov ebx, 0x483A0
    mov eax, [0x48BA8]
    mov [ebx + esi * 4 + 2046], ebp
    mov dword [ebx + esi * 4 + 2049], 0x9C7CC035
    add eax, [ebx + 2061]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 157
    mov ebx, 0x40030
    mov [0x41038], ebp
    mov word [ebx + esi * 4 + 4095], 0x2471
    xor byte [ebx + esi * 4 + 4095], 0x1A
    mov al, [ebx + 10]
    push dword [ebx + esi * 4 + -1]
    pop eax
    mov dword [0x4103C], 0xAD8FE571
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 158
    mov ebx, 0x481D0
    mov ecx, [0x481E0]
    mov byte [ebx + esi * 4 + -10], 0x41
    mov word [ebx + 3], 0x5DD8
    xor byte [0x481D8], 0xA8
    movsx ecx, byte [ebx + esi + 0x-1]
    movsx dx, byte [0x481D4]
    mov byte [ebx + 8], 0xCF
    adc ah, [0x481D5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 159
    mov ebx, 0x40260
    mov eax, [0x40268]
    mov ecx, [0x40270]
    mov [ebx + esi * 4 + -6], edi
    mov dl, [0x40264]
    mov ax, [0x40264]
    mov word [ebx + 8], 0x51E4
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 160
    mov ebx, 0x40020
    mov eax, [0x45024]
    mov ecx, [0x40030]
    mov byte [ebx + esi * 4 + 20477], 0xE9
    mov cl, [ebx + esi * 4 + 20475]
    mov al, [ebx + esi + 0x5007]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 161
    mov ebx, 0x48200
    add word [ebx + esi * 4 + 6134], di
    mov edx, [ebx + 6144]
    movsx dx, byte [ebx + esi * 4 + -12]
    mov edx, [ebx + esi + 0x17FF]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 162
    mov ebx, 0x481F0
    mov dword [ebx + esi + 0x-2], 0x9F4D7093
    mov word [ebx + esi + 0x1], 0xD18D
    movsx edx, byte [0x481F0]
    mov cx, [ebx + esi * 4 + -12]
    movzx cx, byte [ebx + esi * 4 + -10]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 163
    mov ebx, 0x40180
    mov eax, [0x40184]
    mov [ebx + esi * 4 + -12], ebp
    shl edi, 1
    lea edi, [edi + eax]
    movzx ecx, byte [ebx + esi * 4 + -7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 164
    mov ebx, 0x48390
    mov eax, [0x48394]
    xor byte [ebx + esi + 0x2], 0x1A
    mov byte [0x48392], 0x1A
    mov [0x48394], ebp
    mov al, [ebx + 5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 165
    mov ebx, 0x40280
    mov eax, [0x43280]
    mov byte [ebx + esi * 4 + 12286], 0x54
    add word [ebx + esi * 4 + 12284], di
    lea edi, [edi + eax]
    nop
    push dword [ebx + 12294]
    pop edx
    mov word [ebx + 12293], 0x00EB
    movsx eax, byte [0x4328A]
    add ecx, [ebx + esi * 4 + 12284]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 166
    mov ebx, 0x40060
    mov eax, [0x40068]
    mov dword [ebx + esi * 4 + -9], 0xA7C8C533
    mov cl, [ebx + esi + 0x-1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 167
    mov ebx, 0x482C0
    xor byte [ebx + esi + 0x2004], 0x91
    mov cx, [ebx + esi * 4 + 2047]
    mov dl, [ebx + 8201]
    push dword [0x48ACA]
    pop edx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 168
    mov ebx, 0x400E0
    mov eax, [0x400E0]
    mov ecx, [0x460F0]
    mov [ebx + 8], di
    mov [0x400E8], di
    sub cx, [ebx + 14]
    push dword [ebx + 24584]
    pop edx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 169
    mov ebx, 0x40250
    mov eax, [0x40254]
    mov byte [ebx + 10], 0xA7
    not byte [ebx + 11]
    mov [ebx + esi * 4 + 2], ebp
    mov edx, [ebx + 9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 170
    mov ebx, 0x48380
    xor byte [ebx + 8], 0xF8
    xor byte [0x4838A], 0x64
    fst dword [0x48386]
    mov dh, [ebx + 8]
    mov word [ebx + 10], 0x1E47
    mov dl, [ebx + 8]
    mov ecx, [ebx + esi + 0x4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 171
    mov ebx, 0x401B0
    mov eax, [0x401B8]
    mov ecx, [0x401C0]
    mov [ebx + 0], ebp
    push dword [0x401B2]
    pop eax
    mov dword [ebx + esi + 0x1], 0x5B77F3F5
    mov cx, [ebx + esi + 0x-3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 172
    mov ebx, 0x40110
    mov eax, [0x4011C]
    mov byte [ebx + esi * 4 + -4], 0xFD
    fst dword [ebx + esi + 0x5]
    movzx dx, byte [0x4011B]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 173
    mov ebx, 0x480E0
    mov ecx, [0x480F0]
    mov dword [ebx + esi + 0x1], 0x7D8A6546
    movsx eax, byte [ebx + esi + 0x3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 174
    mov ebx, 0x48060
    xor byte [ebx + 14336], 0xAF
    mov [ebx + esi + 0x37FD], bp
    inc ebp
    lea edi, [edi + eax]
    movzx ecx, byte [ebx + 14336]
    mov word [ebx + esi + 0x3802], 0x7246
    movzx ax, byte [ebx + esi + 0x3800]
    cmp dh, [ebx + esi * 4 + 14325]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 175
    mov ebx, 0x480F0
    mov ecx, [0x48100]
    not byte [ebx + esi + 0x7]
    fst dword [ebx + esi * 4 + -4]
    movsx ecx, byte [ebx + esi + 0x7]
    movzx ecx, byte [ebx + esi * 4 + -1]
    mov ax, [ebx + esi * 4 + -1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 176
    mov ebx, 0x48070
    mov eax, [0x4A078]
    mov [ebx + esi + 0x200A], edi
    mov [ebx + 8200], edi
    mov [ebx + esi * 4 + 8192], edi
    cmp cl, [ebx + esi + 0x2006]
    setb al
    movzx dx, byte [ebx + esi + 0x2009]
    mov eax, [ebx + esi + 0x2007]
    mov [ebx + esi + 0x2004], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 177
    mov ebx, 0x40210
    mov eax, [0x44218]
    mov ecx, [0x46220]
    not byte [ebx + esi * 4 + 16382]
    lea edi, [edi + eax]
    inc ebp
    movzx ax, byte [ebx + 24580]
    add edx, [ebx + 16394]
    movsx ax, byte [ebx + 16391]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 178
    mov ebx, 0x480C0
    mov eax, [0x480C8]
    mov ecx, [0x480D0]
    mov byte [0x480C5], 0xFE
    mov cx, [ebx + esi * 4 + -3]
    mov ch, [ebx + esi * 4 + -7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 179
    mov ebx, 0x40040
    mov eax, [0x4604C]
    add dword [ebx + esi + 0x5FFD], ebp
    mov [ebx + 24577], bp
    movsx eax, byte [ebx + esi + 0x6001]
    mov word [ebx + esi * 4 + 24567], 0x6C19
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 180
    mov ebx, 0x483A0
    mov ecx, [0x48BB0]
    not byte [ebx + 6152]
    xor byte [ebx + esi * 4 + 6139], 0x45
    movsx ecx, word [ebx + esi * 4 + 6141]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 181
    mov ebx, 0x40310
    mov eax, [0x4031C]
    mov [ebx + esi + 0x-2], edi
    mov byte [0x40310], 0xAD
    xor byte [ebx + esi * 4 + -12], 0x48
    cmp dh, [ebx + esi * 4 + -11]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 182
    mov ebx, 0x402B0
    mov eax, [0x402B4]
    mov byte [ebx + esi * 4 + -6], 0x64
    mov eax, [ebx + 1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 183
    mov ebx, 0x403B0
    mov eax, [0x403BC]
    mov ecx, [0x403C0]
    xor byte [ebx + esi * 4 + 1], 0x95
    mov [0x403B9], bp
    movsx ecx, word [0x403B9]
    fst dword [ebx + esi + 0xA]
    movzx dx, byte [ebx + esi * 4 + -3]
    movsx eax, byte [ebx + esi * 4 + 0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 184
    mov ebx, 0x40020
    xor byte [ebx + esi + 0x4008], 0x1F
    mov [0x4402D], edi
    sub ax, [ebx + esi * 4 + 16385]
    mov ecx, [ebx + 16394]
    push dword [ebx + esi + 0x2009]
    pop edx
    mov word [ebx + 16398], 0x52B1
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 185
    mov ebx, 0x48110
    mov ecx, [0x48120]
    add word [ebx + esi * 4 + 2], di
    not byte [ebx + esi + 0x6]
    mov [ebx + esi + 0xB], edi
    inc ebp
    inc ebp
    movzx eax, byte [ebx + 8]
    movsx eax, byte [ebx + 12]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 186
    mov ebx, 0x40240
    mov eax, [0x40240]
    mov dword [ebx + esi * 4 + -9], 0xCA2BEFBB
    fst dword [ebx + esi + 0x1]
    lea edi, [edi + eax]
    shl edi, 1
    movsx edx, word [ebx + 2]
    add word [0x40243], di
    add eax, [0x40245]
    not byte [ebx + esi + 0x5]
    movsx edx, byte [ebx + esi + 0x5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 187
    mov ebx, 0x48350
    mov eax, [0x48B5C]
    mov ecx, [0x48360]
    not byte [ebx + esi + 0x800]
    add dword [ebx + esi * 4 + 2039], ebp
    movsx dx, byte [ebx + 2053]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 188
    mov ebx, 0x40380
    mov ecx, [0x40390]
    fst dword [ebx + esi + 0x8]
    not byte [ebx + esi * 4 + -1]
    xor edx, ebp
    nop
    movzx eax, byte [ebx + esi + 0xB]
    mov dword [ebx + esi + 0xC], 0xB5B93A88
    mov cx, [ebx + esi + 0x6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 189
    mov ebx, 0x40210
    mov byte [ebx + 2], 0x35
    movzx dx, byte [ebx + esi * 4 + -12]
    mov edx, [ebx + 4]
    mov cl, [ebx + 0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 190
    mov ebx, 0x401A0
    mov word [0x401A3], 0x0D34
    mov [ebx + esi * 4 + -10], bp
    movsx cx, byte [0x401A0]
    mov edx, [0x401A0]
    mov [ebx + 1], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 191
    mov ebx, 0x40080
    mov eax, [0x46088]
    mov [ebx + esi * 4 + 24564], ebp
    mov [0x46082], di
    mov dx, [0x46080]
    movsx ax, byte [0x40080]
    sub dx, [ebx + esi * 4 + 24566]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 192
    mov ebx, 0x402B0
    mov eax, [0x402B0]
    mov dword [0x402B9], 0x8CC096BB
    xor byte [ebx + 9], 0x07
    lea edi, [edi + eax]
    lea edi, [edi + eax]
    movzx eax, byte [ebx + 5]
    movsx eax, word [0x402B6]
    mov word [ebx + esi + 0x5], 0x613B
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 193
    mov ebx, 0x401D0
    mov ecx, [0x411E0]
    add word [ebx + 4], di
    fst dword [ebx + esi * 4 + -8]
    mov [ebx + 4], edi
    movzx edx, word [ebx + esi + 0xFFD]
    mov [0x401D2], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 194
    mov ebx, 0x48210
    mov eax, [0x48214]
    mov ecx, [0x48220]
    xor byte [ebx + esi + 0x-2], 0x5C
    mov [0x48211], di
    xor edx, ebp
    xor edx, ebp
    movzx cx, byte [ebx + esi * 4 + -7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 195
    mov ebx, 0x40110
    mov eax, [0x4011C]
    add word [0x4011C], di
    mov byte [ebx + esi + 0x5], 0xAE
    mov [0x4011B], ebp
    movzx cx, byte [ebx + esi + 0x6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 196
    mov ebx, 0x40170
    mov eax, [0x40178]
    mov ecx, [0x40180]
    mov byte [0x40176], 0xE6
    mov [ebx + 2], bp
    mov [ebx + 3], edi
    movsx edx, byte [ebx + esi * 4 + -7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 197
    mov ebx, 0x40190
    mov eax, [0x40194]
    add dword [ebx + 5], ebp
    mov [ebx + esi * 4 + -7], ebp
    mov ch, [ebx + 3]
    not byte [ebx + 7]
    movzx edx, word [ebx + 8]
    fst dword [0x40196]
    push dword [ebx + esi * 4 + -9]
    pop ecx
    add word [ebx + 4], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 198
    mov ebx, 0x401A0
    xor byte [ebx + esi + 0x5005], 0xF3
    mov dh, [ebx + esi * 4 + 20477]
    movsx ecx, byte [ebx + esi + 0x5001]
    mov al, [ebx + esi * 4 + 20475]
    mov [ebx + esi + 0x5005], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 199
    mov ebx, 0x400B0
    mov eax, [0x400B4]
    mov ecx, [0x400C0]
    mov [ebx + 2], di
    nop
    nop
    mov dh, [0x400B0]
    xor byte [ebx + esi * 4 + -9], 0x39
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 200
    mov ebx, 0x482E0
    mov eax, [0x4B2E4]
    mov [0x4B2E2], bp
    movzx ax, byte [ebx + esi + 0x1801]
    add ecx, [ebx + esi * 4 + 12276]
    add ecx, [ebx + esi + 0x2FFE]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 201
    mov ebx, 0x48170
    mov eax, [0x48178]
    mov word [ebx + 6], 0x9BA5
    movsx ecx, word [0x48177]
    mov [ebx + esi + 0x2], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 202
    mov ebx, 0x401D0
    mov eax, [0x401D0]
    add dword [ebx + esi * 4 + -9], ebp
    mov byte [0x401D2], 0x6C
    fst dword [ebx + 0]
    lea edi, [edi + eax]
    push dword [0x401D4]
    pop ecx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 203
    mov ebx, 0x400E0
    mov eax, [0x400E8]
    xor byte [ebx + 6], 0x2D
    lea edi, [edi + eax]
    movsx eax, word [ebx + esi + 0x-2]
    add eax, [ebx + 6]
    add word [0x400E5], di
    movzx eax, byte [0x400E7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 204
    mov ebx, 0x40390
    mov eax, [0x4339C]
    mov ecx, [0x413A0]
    fst dword [0x43398]
    add word [0x43397], di
    xor byte [ebx + esi + 0x3005], 0xEF
    movzx dx, byte [ebx + esi + 0x3005]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 205
    mov ebx, 0x400F0
    mov eax, [0x430F4]
    mov ecx, [0x42100]
    mov byte [ebx + esi + 0x3004], 0x91
    mov [ebx + esi + 0x3009], edi
    movsx cx, byte [ebx + esi + 0x3005]
    not byte [ebx + 12296]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 206
    mov ebx, 0x48340
    fst dword [0x4834A]
    mov [ebx + esi * 4 + -6], edi
    xor byte [ebx + 8], 0x87
    mov cx, [ebx + 4]
    movsx ecx, byte [ebx + esi + 0x3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 207
    mov ebx, 0x40080
    mov ecx, [0x40090]
    add word [ebx + esi + 0x0], di
    cmp dh, [ebx + esi + 0x-2]
    setb al
    push dword [ebx + esi + 0x-1]
    pop ecx
    add word [ebx + esi * 4 + -8], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 208
    mov ebx, 0x481D0
    mov [ebx + 14339], edi
    nop
    add ecx, [ebx + esi * 4 + 14329]
    movzx eax, byte [ebx + 14338]
    mov eax, [ebx + esi * 4 + 2037]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 209
    mov ebx, 0x402D0
    mov ecx, [0x462E0]
    mov [ebx + esi + 0x1008], edi
    mov byte [ebx + 4107], 0xAB
    add word [ebx + 4110], di
    movsx eax, word [ebx + 4108]
    movsx eax, word [ebx + esi * 4 + 4094]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 210
    mov ebx, 0x403A0
    mov eax, [0x443A8]
    mov ecx, [0x463B0]
    add word [ebx + 16398], di
    not byte [ebx + 16398]
    mov eax, [ebx + esi * 4 + 24576]
    mov word [0x443AB], 0x301C
    movsx edx, byte [ebx + esi + 0x4007]
    mov dh, [ebx + esi * 4 + 16385]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 211
    mov ebx, 0x48100
    mov eax, [0x48100]
    mov ecx, [0x4B910]
    mov [0x48106], bp
    mov [ebx + 5], ebp
    mov [ebx + 4], edi
    mov ah, [ebx + 4]
    movsx eax, word [ebx + esi * 4 + -9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 212
    mov ebx, 0x482E0
    mov eax, [0x4BAEC]
    not byte [ebx + esi * 4 + 14336]
    movsx cx, byte [0x4BAE7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 213
    mov ebx, 0x40190
    mov eax, [0x40198]
    mov [ebx + esi + 0x0], ebp
    mov byte [ebx + 1], 0xFF
    xor edx, ebp
    movzx cx, byte [ebx + esi + 0x-3]
    add edx, [0x40190]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 214
    mov ebx, 0x40340
    mov eax, [0x40348]
    mov ecx, [0x40350]
    not byte [ebx + 10]
    add dword [ebx + 10], ebp
    mov word [ebx + esi + 0x7], 0x5A18
    nop
    shl edi, 1
    mov ecx, [0x4034B]
    movsx edx, byte [ebx + esi * 4 + -2]
    sub dx, [0x4034D]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 215
    mov ebx, 0x48040
    fst dword [ebx + esi + 0x1FFE]
    mov [ebx + 8195], di
    movsx eax, byte [ebx + esi * 4 + -12]
    mov dword [0x4A046], 0x5BE96AA2
    mov dx, [ebx + esi + 0x-3]
    mov byte [ebx + 8195], 0x9F
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 216
    mov ebx, 0x401A0
    mov eax, [0x421A4]
    mov [0x421A7], edi
    add word [ebx + esi * 4 + 8193], di
    movzx edx, byte [ebx + esi * 4 + 8193]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 217
    mov ebx, 0x40200
    mov eax, [0x40200]
    mov ecx, [0x40210]
    mov [ebx + esi + 0x-1], di
    nop
    lea edi, [edi + eax]
    mov eax, [ebx + 2]
    mov byte [ebx + esi * 4 + -7], 0x24
    mov eax, [ebx + esi + 0x1]
    mov [0x40207], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 218
    mov ebx, 0x480C0
    mov eax, [0x4A0C8]
    mov dword [ebx + 8201], 0xF6FD8920
    xor byte [ebx + esi + 0x2002], 0x11
    shl edi, 1
    shl edi, 1
    mov al, [ebx + 8200]
    mov byte [ebx + 8199], 0x50
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 219
    mov ebx, 0x482D0
    mov eax, [0x4AAD0]
    mov ecx, [0x492E0]
    xor byte [ebx + 10247], 0xAC
    mov [ebx + 10247], di
    mov dh, [ebx + esi * 4 + 4090]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 220
    mov ebx, 0x40050
    mov eax, [0x46050]
    mov [0x46051], bp
    mov byte [0x46053], 0x71
    mov eax, [ebx + 24580]
    adc dl, [ebx + esi * 4 + 24568]
    movzx ax, byte [ebx + 24577]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 221
    mov ebx, 0x40340
    mov [ebx + 0], edi
    add word [ebx + 0], di
    inc ebp
    movsx edx, byte [ebx + esi + 0x0]
    movzx eax, byte [ebx + 2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 222
    mov ebx, 0x40080
    not byte [ebx + esi + 0x6FFD]
    add word [ebx + esi + 0x6FFF], di
    sub cx, [ebx + esi + 0x6FFF]
    sub cx, [ebx + 28675]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 223
    mov ebx, 0x40020
    mov eax, [0x40028]
    mov ecx, [0x40030]
    fst dword [ebx + esi + 0x8]
    mov byte [ebx + esi + 0x6], 0x66
    mov word [0x4002A], 0x1B55
    push dword [ebx + esi + 0x3]
    pop ecx
    movsx eax, byte [ebx + esi + 0x3]
    add word [ebx + esi + 0x6], di
    mov dl, [ebx + 6]
    mov word [ebx + esi * 4 + -2], 0x60C3
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 224
    mov ebx, 0x40140
    mov eax, [0x42144]
    mov ecx, [0x41150]
    not byte [ebx + 8194]
    mov [ebx + esi * 4 + 8184], edi
    mov ecx, [0x42147]
    mov byte [ebx + esi + 0x2005], 0xE2
    mov eax, [ebx + 8197]
    fst dword [ebx + esi * 4 + 8185]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 225
    mov ebx, 0x481F0
    mov eax, [0x4B1F4]
    mov [ebx + esi * 4 + 12278], bp
    mov dword [ebx + esi * 4 + 12277], 0xF967B86D
    cmp dl, [ebx + esi * 4 + 12281]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 226
    mov ebx, 0x480C0
    mov ecx, [0x480D0]
    add dword [ebx + 3], ebp
    not byte [ebx + esi + 0x-1]
    add word [0x480C1], di
    xor edx, ebp
    nop
    mov ch, [ebx + esi + 0x2]
    mov dh, [ebx + esi * 4 + -6]
    movsx edx, byte [0x480C2]
    mov [0x480C6], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 227
    mov ebx, 0x40250
    mov ecx, [0x40260]
    mov [0x40259], ebp
    mov [ebx + 6], di
    shl edi, 1
    movsx edx, word [0x4025A]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 228
    mov ebx, 0x48160
    mov eax, [0x48160]
    mov byte [0x48160], 0xE8
    inc ebp
    inc ebp
    add eax, [ebx + esi + 0x0]
    xor byte [ebx + esi + 0x-3], 0xB9
    mov edx, [ebx + esi + 0x0]
    mov byte [0x48163], 0x95
    movsx cx, byte [ebx + esi * 4 + -9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 229
    mov ebx, 0x40160
    mov eax, [0x40168]
    mov ecx, [0x40170]
    xor byte [ebx + esi + 0xA], 0x73
    add word [0x4016C], di
    inc ebp
    mov ah, [ebx + esi * 4 + -1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 230
    mov ebx, 0x48060
    mov eax, [0x49864]
    mov [ebx + esi * 4 + 6137], ebp
    add word [0x49866], di
    mov [ebx + esi * 4 + 6141], ebp
    shl edi, 1
    cmp ch, [ebx + esi + 0x1807]
    setb al
    mov byte [0x49866], 0xE1
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 231
    mov ebx, 0x48230
    mov ecx, [0x4AA40]
    mov [ebx + esi * 4 + 8190], di
    mov [0x4A238], ebp
    mov dx, [ebx + esi * 4 + 8186]
    add eax, [ebx + 8201]
    movsx eax, byte [ebx + 8199]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 232
    mov ebx, 0x48230
    mov eax, [0x48234]
    fst dword [ebx + esi + 0x6]
    mov ah, [ebx + esi + 0xA]
    cmp al, [ebx + esi + 0x7]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 233
    mov ebx, 0x40010
    add dword [ebx + 20483], ebp
    mov [ebx + esi + 0x4FFD], edi
    lea edi, [edi + eax]
    inc ebp
    movsx ecx, word [ebx + 20481]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 234
    mov ebx, 0x48010
    mov eax, [0x4901C]
    not byte [0x4901A]
    mov [ebx + esi + 0x1001], bp
    mov [0x49015], ebp
    lea edi, [edi + eax]
    add edx, [ebx + esi * 4 + 4093]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 235
    mov ebx, 0x48330
    mov ecx, [0x48340]
    mov byte [ebx + esi * 4 + -5], 0x42
    fst dword [ebx + esi + 0x4]
    mov ax, [ebx + esi * 4 + -6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 236
    mov ebx, 0x40140
    mov eax, [0x40148]
    mov ecx, [0x40150]
    fst dword [ebx + 6]
    mov [ebx + esi + 0x4], ebp
    mov cl, [0x4014B]
    mov edx, [ebx + 6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 237
    mov ebx, 0x401B0
    mov eax, [0x401B8]
    fst dword [ebx + esi * 4 + -9]
    mov [0x401B0], edi
    movsx edx, word [ebx + esi * 4 + -12]
    mov [0x401B0], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 238
    mov ebx, 0x48140
    not byte [ebx + esi * 4 + 10231]
    not byte [ebx + 10249]
    nop
    movzx edx, byte [0x4A944]
    movsx eax, word [ebx + esi * 4 + 10236]
    mov dword [ebx + esi + 0x2804], 0x36784B31
    movsx ax, byte [ebx + esi + 0x2802]
    mov [0x4A944], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 239
    mov ebx, 0x48350
    mov ecx, [0x48360]
    xor byte [ebx + esi * 4 + -12], 0x92
    mov [0x48354], ebp
    mov byte [0x48354], 0xEC
    mov cx, [ebx + 3]
    movzx cx, byte [ebx + esi * 4 + -12]
    mov byte [ebx + 1], 0x34
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 240
    mov ebx, 0x40020
    mov dword [ebx + esi + 0x4002], 0x55D4C79
    movsx eax, word [ebx + esi * 4 + 16379]
    mov byte [ebx + esi * 4 + 16377], 0x83
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 241
    mov ebx, 0x40180
    add word [0x40184], di
    xor byte [0x40183], 0xFA
    mov byte [ebx + esi * 4 + -3], 0x7F
    inc ebp
    sub cx, [ebx + esi + 0x1]
    mov dl, [0x40187]
    mov [0x40189], edi
    movsx eax, byte [ebx + esi * 4 + -6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 242
    mov ebx, 0x40250
    add word [ebx + 9], di
    not byte [0x40259]
    mov edx, [ebx + esi + 0x2]
    movsx eax, word [0x40257]
    movsx eax, byte [0x40259]
    mov [0x4025B], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 243
    mov ebx, 0x48170
    mov eax, [0x4B178]
    mov [0x4B179], edi
    add dword [0x4B179], ebp
    mov [ebx + esi + 0x3001], ebp
    add edx, [ebx + esi * 4 + 2044]
    movzx eax, word [ebx + esi * 4 + 2043]
    mov ax, [0x4B177]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 244
    mov ebx, 0x482C0
    mov eax, [0x482CC]
    mov byte [ebx + esi * 4 + -4], 0x16
    mov [0x482C7], ebp
    nop
    movzx eax, word [ebx + 10245]
    mov byte [ebx + esi * 4 + -2], 0x7A
    movsx edx, byte [0x482C6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 245
    mov ebx, 0x483B0
    mov eax, [0x483BC]
    mov [ebx + 5], edi
    mov word [0x483B3], 0xAC55
    add dword [ebx + 3], ebp
    mov al, [ebx + esi * 4 + -9]
    mov ax, [ebx + esi + 0x-1]
    adc ch, [ebx + esi * 4 + -9]
    xor byte [0x483B0], 0xBA
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 246
    mov ebx, 0x40320
    mov eax, [0x4032C]
    mov byte [ebx + esi + 0x8], 0x47
    mov [ebx + esi + 0x2], bp
    mov byte [0x4032A], 0x2C
    push dword [0x40329]
    pop edx
    push dword [ebx + esi * 4 + 12287]
    pop eax
    mov byte [ebx + esi + 0x4], 0x6F
    movzx ax, byte [ebx + 7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 247
    mov ebx, 0x40250
    mov eax, [0x42254]
    mov byte [ebx + 8194], 0xAF
    movsx dx, byte [ebx + esi + 0x2001]
    movzx ecx, byte [ebx + esi + 0x1FFE]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 248
    mov ebx, 0x48120
    mov eax, [0x4B12C]
    mov [ebx + 12300], edi
    add word [ebx + esi + 0x3009], di
    mov [ebx + 12303], bp
    shl edi, 1
    nop
    push dword [ebx + 12303]
    pop eax
    movzx ax, byte [0x4B12E]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 249
    mov ebx, 0x40330
    mov eax, [0x45330]
    add dword [0x45335], ebp
    mov [ebx + 20486], bp
    mov [ebx + esi + 0x5007], ebp
    movzx edx, byte [ebx + esi * 4 + 20474]
    movzx ax, byte [ebx + esi * 4 + 20473]
    movzx ecx, word [ebx + 20485]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 250
    mov ebx, 0x40360
    mov eax, [0x4036C]
    xor byte [ebx + esi + 0x6], 0xBF
    not byte [ebx + esi + 0x5]
    adc cl, [0x40369]
    mov ah, [0x40367]
    mov [ebx + 6], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 251
    mov ebx, 0x48210
    mov byte [ebx + 12], 0x29
    add dword [ebx + 7], ebp
    mov ax, [0x4821C]
    movzx ecx, word [ebx + esi * 4 + -4]
    add ecx, [ebx + 13]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 252
    mov ebx, 0x48380
    mov eax, [0x4BB80]
    mov [ebx + esi * 4 + 14324], ebp
    fst dword [ebx + esi + 0x37FE]
    inc ebp
    shl edi, 1
    push dword [ebx + 14338]
    pop edx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 253
    mov ebx, 0x401B0
    mov eax, [0x471B0]
    mov byte [ebx + esi + 0x7004], 0xD4
    sub dx, [ebx + 4105]
    movzx eax, byte [ebx + esi * 4 + 28669]
    adc al, [ebx + esi * 4 + 28670]
    mov byte [ebx + esi * 4 + 28668], 0x43
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 254
    mov ebx, 0x480F0
    mov eax, [0x480FC]
    add dword [ebx + esi + 0x0], ebp
    fst dword [0x480F5]
    xor byte [ebx + esi + 0x1], 0x4C
    lea edi, [edi + eax]
    lea edi, [edi + eax]
    push dword [ebx + esi + 0x3]
    pop eax
    mov cx, [ebx + esi + 0x2]
    movsx cx, byte [0x480F3]
    mov [ebx + esi + 0x3], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 255
    mov ebx, 0x40090
    mov eax, [0x42094]
    mov ecx, [0x440A0]
    add word [ebx + esi * 4 + 8188], di
    add word [ebx + esi + 0x2001], di
    movsx edx, byte [0x42098]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 256
    mov ebx, 0x401C0
    mov word [ebx + esi + 0x1], 0x22AB
    mov [ebx + 6], bp
    nop
    xor edx, ebp
    mov dl, [0x401C1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 257
    mov ebx, 0x482B0
    mov eax, [0x482B4]
    mov ecx, [0x482C0]
    mov [ebx + esi * 4 + -8], edi
    xor edx, ebp
    mov dh, [ebx + esi + 0x1]
    mov al, [ebx + 6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 258
    mov ebx, 0x48330
    mov ecx, [0x48340]
    mov byte [ebx + esi + 0x5], 0xD9
    add word [0x48339], di
    nop
    xor edx, ebp
    movsx eax, byte [ebx + 9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 259
    mov ebx, 0x40390
    mov eax, [0x45394]
    mov ecx, [0x403A0]
    mov word [ebx + esi + 0x500A], 0xFEF0
    sub cx, [ebx + 20493]
    mov dx, [ebx + 20490]
    sub dx, [ebx + esi + 0x6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 260
    mov ebx, 0x400D0
    mov eax, [0x400D4]
    fst dword [ebx + esi * 4 + -11]
    cmp cl, [ebx + 0]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 261
    mov ebx, 0x483B0
    mov eax, [0x483BC]
    mov [ebx + esi * 4 + -7], edi
    mov [ebx + esi + 0x7], ebp
    mov byte [0x483B4], 0xB9
    inc ebp
    mov ecx, [ebx + esi * 4 + -8]
    mov ch, [0x483B5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 262
    mov ebx, 0x402B0
    mov ecx, [0x402C0]
    mov [0x402B5], bp
    mov byte [ebx + esi + 0x3], 0xFC
    add word [ebx + esi + 0x4], di
    xor edx, ebp
    mov al, [0x402B3]
    mov [ebx + esi + 0x5], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 263
    mov ebx, 0x40220
    mov eax, [0x40224]
    add dword [ebx + 6], ebp
    mov [ebx + esi * 4 + -5], ebp
    shl edi, 1
    nop
    mov cl, [ebx + esi + 0x8]
    movzx ecx, byte [0x40227]
    add word [ebx + esi * 4 + -5], di
    mov dx, [ebx + 9]
    mov [0x4022B], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 264
    mov ebx, 0x40040
    mov eax, [0x40044]
    mov [ebx + esi * 4 + -2], ebp
    mov [ebx + esi + 0x7], edi
    mov [ebx + 13], di
    mov cl, [0x4004A]
    movzx cx, byte [ebx + esi * 4 + 0]
    add word [ebx + esi + 0x8], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 265
    mov ebx, 0x480F0
    mov eax, [0x480F4]
    mov ecx, [0x48100]
    mov dword [ebx + 9], 0x377F543
    adc ah, [0x480FE]
    add dword [ebx + esi + 0xB], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 266
    mov ebx, 0x401F0
    fst dword [ebx + esi * 4 + -12]
    mov [ebx + esi * 4 + -11], bp
    lea edi, [edi + eax]
    shl edi, 1
    mov al, [ebx + esi * 4 + -10]
    push dword [ebx + esi * 4 + -12]
    pop ecx
    mov [0x401F0], di
    movzx ecx, byte [ebx + 2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 267
    mov ebx, 0x40070
    mov eax, [0x47078]
    mov ecx, [0x46080]
    mov [ebx + 28679], ebp
    add dword [ebx + esi * 4 + 28664], ebp
    movsx edx, word [ebx + esi + 0x7002]
    mov ah, [ebx + esi + 0x7001]
    mov dx, [ebx + 28677]
    mov [ebx + esi * 4 + 28668], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 268
    mov ebx, 0x482D0
    mov [0x482D9], edi
    cmp al, [ebx + esi * 4 + -1]
    setb al
    mov ax, [ebx + esi + 0x9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 269
    mov ebx, 0x40100
    add word [0x4010B], di
    movsx edx, byte [ebx + 11]
    add word [ebx + esi * 4 + -1], di
    mov ecx, [0x40109]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 270
    mov ebx, 0x480E0
    mov eax, [0x480EC]
    not byte [0x480E4]
    add dword [0x480E0], ebp
    add dword [ebx + esi * 4 + -8], ebp
    mov edx, [ebx + esi * 4 + -8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 271
    mov ebx, 0x40260
    mov dword [ebx + esi + 0x0], 0x2DF14032
    fst dword [ebx + 6]
    mov byte [ebx + esi * 4 + -5], 0xF6
    lea edi, [edi + eax]
    cmp cl, [ebx + 1]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 272
    mov ebx, 0x40200
    mov [ebx + esi + 0x1FFE], edi
    mov byte [0x42200], 0xC4
    mov byte [ebx + esi * 4 + 8183], 0xB5
    mov cl, [0x42201]
    mov ecx, [ebx + esi * 4 + 8182]
    adc ch, [ebx + 8195]
    not byte [ebx + 8193]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 273
    mov ebx, 0x48350
    mov eax, [0x4AB58]
    add word [ebx + esi + 0x27FD], di
    mov byte [ebx + esi * 4 + 10228], 0x1E
    mov byte [0x4AB56], 0x03
    movsx eax, byte [ebx + esi * 4 + 10228]
    mov byte [ebx + 10246], 0x3C
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 274
    mov ebx, 0x40300
    mov eax, [0x40300]
    mov [0x40300], di
    inc ebp
    lea edi, [edi + eax]
    movzx ecx, word [ebx + 0]
    movsx ecx, word [0x40300]
    movzx ax, byte [ebx + esi + 0x-3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 275
    mov ebx, 0x401E0
    mov eax, [0x421E4]
    mov byte [0x421E1], 0xF5
    movsx edx, byte [ebx + esi + 0x2001]
    movsx ecx, word [ebx + esi + 0x1FFF]
    mov ah, [ebx + esi * 4 + 8183]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 276
    mov ebx, 0x40050
    add word [0x40055], di
    mov word [ebx + 8], 0xB0CF
    cmp dl, [ebx + 7]
    setb al
    mov eax, [ebx + esi * 4 + -8]
    movsx eax, byte [ebx + 9]
    mov [ebx + esi * 4 + -6], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 277
    mov ebx, 0x40220
    mov eax, [0x40220]
    mov byte [ebx + esi + 0x5], 0x36
    xor byte [0x40225], 0x7B
    shl edi, 1
    xor edx, ebp
    sub ax, [ebx + esi * 4 + -3]
    not byte [ebx + esi * 4 + -3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 278
    mov ebx, 0x400B0
    mov eax, [0x470B8]
    mov ecx, [0x430C0]
    mov byte [0x470B6], 0xA1
    nop
    lea edi, [edi + eax]
    mov eax, [ebx + esi + 0x7001]
    movsx eax, byte [ebx + esi * 4 + 12281]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 279
    mov ebx, 0x402B0
    mov byte [ebx + esi + 0x3007], 0x37
    mov [ebx + 12298], ebp
    inc ebp
    movzx eax, byte [ebx + esi + 0x3005]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 280
    mov ebx, 0x40230
    mov eax, [0x4623C]
    mov dword [ebx + esi + 0x5FFF], 0x31496C52
    mov [ebx + esi * 4 + 24564], edi
    mov dx, [ebx + esi + 0x5FFD]
    movzx edx, byte [ebx + esi * 4 + 8182]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 281
    mov ebx, 0x48230
    mov eax, [0x4823C]
    mov [ebx + esi * 4 + -9], bp
    mov [ebx + esi * 4 + -11], edi
    add dword [0x48236], ebp
    shl edi, 1
    xor edx, ebp
    sub ax, [ebx + esi + 0x2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 282
    mov ebx, 0x40340
    mov eax, [0x4034C]
    mov byte [ebx + 5], 0xAA
    mov byte [ebx + esi * 4 + -11], 0xF6
    not byte [0x40345]
    xor edx, ebp
    nop
    movsx eax, byte [ebx + esi * 4 + -6]
    not byte [ebx + 3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 283
    mov ebx, 0x48390
    mov eax, [0x4839C]
    mov [0x48398], ebp
    xor edx, ebp
    shl edi, 1
    mov ecx, [ebx + esi + 0x5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 284
    mov ebx, 0x48260
    mov ecx, [0x4BA70]
    mov [ebx + esi * 4 + 4090], ebp
    add dword [0x49264], ebp
    mov byte [ebx + 4102], 0xF5
    mov ah, [0x49264]
    mov [ebx + esi + 0x1002], di
    push dword [ebx + esi + 0xFFF]
    pop eax
    mov edx, [ebx + esi * 4 + 4086]
    add dword [ebx + esi + 0x1004], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 285
    mov ebx, 0x40270
    mov eax, [0x4027C]
    mov dword [0x40271], 0xE495F892
    mov [ebx + esi * 4 + -12], bp
    sub cx, [ebx + 2]
    add dword [ebx + esi * 4 + -9], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 286
    mov ebx, 0x40080
    mov eax, [0x4108C]
    mov word [ebx + esi * 4 + 4089], 0x1B69
    lea edi, [edi + eax]
    movsx eax, word [ebx + esi * 4 + 4088]
    movsx eax, byte [ebx + 4103]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 287
    mov ebx, 0x48250
    mov dword [ebx + esi + 0x8], 0xAE24BE22
    mov [ebx + esi + 0xA], edi
    xor edx, ebp
    movsx ecx, word [ebx + esi + 0x7]
    mov dword [ebx + esi * 4 + 1], 0x551C5F9E
    movzx edx, word [ebx + esi * 4 + -4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 288
    mov ebx, 0x481A0
    mov eax, [0x481A4]
    mov [ebx + 5], ebp
    add dword [0x481A6], ebp
    mov dl, [ebx + esi + 0x-1]
    add word [ebx + esi * 4 + -11], di
    movsx cx, byte [ebx + esi + 0x2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 289
    mov ebx, 0x48090
    mov eax, [0x48090]
    mov dword [ebx + 9], 0xD2497D0E
    mov [ebx + esi * 4 + -1], edi
    lea edi, [edi + eax]
    xor edx, ebp
    mov ah, [ebx + esi + 0x6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 290
    mov ebx, 0x480D0
    mov eax, [0x498DC]
    mov ecx, [0x4A0E0]
    mov byte [ebx + 6152], 0x7C
    push dword [ebx + 8197]
    pop edx
    add ecx, [ebx + esi + 0x1808]
    mov ah, [0x498DA]
    mov [ebx + esi + 0x1807], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 291
    mov ebx, 0x482F0
    mov ecx, [0x4B300]
    fst dword [ebx + esi + 0x180A]
    mov dword [ebx + esi * 4 + 6144], 0xC4189728
    mov ecx, [ebx + esi * 4 + 6140]
    movsx eax, byte [0x49AFC]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 292
    mov ebx, 0x401B0
    mov eax, [0x401B4]
    mov byte [0x401B0], 0x27
    mov word [ebx + esi + 0x0], 0x9BB6
    lea edi, [edi + eax]
    nop
    mov ecx, [0x401B0]
    mov dl, [ebx + esi * 4 + -10]
    mov byte [0x401B3], 0x20
    mov eax, [ebx + esi + 0x1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 293
    mov ebx, 0x48380
    mov eax, [0x48384]
    not byte [ebx + 4]
    mov [0x48388], edi
    mov cl, [ebx + esi * 4 + -10]
    mov [ebx + esi + 0x-1], ebp
    mov eax, [0x48386]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 294
    mov ebx, 0x400E0
    mov ecx, [0x400F0]
    mov [ebx + esi * 4 + -8], ebp
    mov byte [0x400E6], 0x2C
    mov cx, [0x400E4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 295
    mov ebx, 0x40220
    mov eax, [0x40224]
    mov ecx, [0x40230]
    add dword [ebx + 11], ebp
    movsx cx, byte [ebx + 10]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 296
    mov ebx, 0x40140
    mov eax, [0x40144]
    mov [ebx + esi * 4 + -11], di
    fst dword [ebx + esi + 0x-2]
    mov dword [ebx + esi * 4 + -7], 0x752F6F66
    movsx edx, byte [ebx + 0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 297
    mov ebx, 0x48230
    mov eax, [0x48238]
    mov ecx, [0x48240]
    mov [ebx + 3], ebp
    xor byte [ebx + esi * 4 + -9], 0x4A
    mov [ebx + 7], bp
    mov ecx, [0x48233]
    add ecx, [ebx + esi * 4 + -9]
    mov eax, [ebx + esi * 4 + -6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 298
    mov ebx, 0x48070
    add word [ebx + 8197], di
    mov byte [0x4A079], 0x8B
    mov byte [ebx + esi + 0x2002], 0xF6
    nop
    movzx ax, byte [ebx + 8203]
    movzx edx, word [ebx + 8202]
    mov dword [0x4A078], 0xA6C8E044
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 299
    mov ebx, 0x48070
    mov eax, [0x4A878]
    mov ecx, [0x49080]
    mov [ebx + 10240], bp
    mov [0x4A870], edi
    fst dword [0x4A871]
    inc ebp
    nop
    mov eax, [ebx + esi * 4 + 10228]
    mov edx, [ebx + 10240]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 300
    mov ebx, 0x48190
    mov eax, [0x4A99C]
    not byte [ebx + esi * 4 + 10235]
    mov dword [ebx + 10248], 0x7F51C6C5
    mov dword [ebx + 10250], 0xD32F50DC
    adc al, [ebx + esi * 4 + 10233]
    not byte [ebx + 10247]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 301
    mov ebx, 0x48340
    mov eax, [0x48344]
    fst dword [0x48344]
    mov cx, [ebx + esi + 0x-1]
    movsx dx, byte [0x48343]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 302
    mov ebx, 0x481E0
    mov eax, [0x481E4]
    mov ecx, [0x481F0]
    mov word [ebx + esi * 4 + -8], 0x4251
    xor edx, ebp
    lea edi, [edi + eax]
    sub cx, [ebx + esi * 4 + -8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 303
    mov ebx, 0x48380
    mov eax, [0x4838C]
    mov ecx, [0x48390]
    add word [0x48380], di
    mov word [ebx + 0], 0x11F9
    fst dword [0x48380]
    push dword [0x48381]
    pop ecx
    mov word [ebx + 3], 0x7368
    mov cx, [0x48380]
    mov byte [0x48382], 0xD9
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 304
    mov ebx, 0x40330
    mov eax, [0x40330]
    mov ecx, [0x40340]
    not byte [0x4033B]
    xor byte [ebx + esi * 4 + -2], 0x2F
    lea edi, [edi + eax]
    nop
    adc dh, [ebx + 9]
    movsx ecx, byte [0x4033B]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 305
    mov ebx, 0x483B0
    mov eax, [0x493B0]
    mov [ebx + esi + 0xFFD], edi
    mov [ebx + esi + 0xFFF], ebp
    mov [ebx + esi * 4 + 4088], edi
    inc ebp
    mov ecx, [ebx + esi + 0x1002]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 306
    mov ebx, 0x48390
    mov eax, [0x4AB90]
    not byte [ebx + 10244]
    mov byte [0x4AB90], 0x11
    mov byte [ebx + 10240], 0x57
    xor edx, ebp
    inc ebp
    movzx cx, byte [0x4AB90]
    mov cx, [ebx + esi * 4 + 10228]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 307
    mov ebx, 0x40330
    mov word [0x40332], 0x47E1
    xor byte [0x40332], 0xD4
    push dword [0x40335]
    pop eax
    cmp ah, [ebx + 1]
    setb al
    movzx eax, byte [ebx + esi + 0x3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 308
    mov ebx, 0x481E0
    mov eax, [0x481E8]
    mov byte [ebx + esi * 4 + -4], 0xCC
    mov [ebx + esi + 0x5], ebp
    movzx ax, byte [ebx + esi + 0x9]
    adc dh, [ebx + esi * 4 + -4]
    mov [ebx + esi + 0x4], ebp
    movsx edx, byte [ebx + esi * 4 + -2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 309
    mov ebx, 0x480E0
    mov eax, [0x480E0]
    mov [ebx + esi * 4 + -10], edi
    mov [ebx + 7], ebp
    lea edi, [edi + eax]
    inc ebp
    movzx ecx, word [ebx + esi + 0x1]
    push dword [ebx + 3]
    pop edx
    mov [ebx + esi * 4 + -10], ebp
    mov ch, [ebx + esi * 4 + -8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 310
    mov ebx, 0x401B0
    mov eax, [0x461B4]
    mov dword [ebx + esi + 0x6005], 0xE1C101DA
    mov byte [0x461BA], 0xA0
    movsx ecx, byte [ebx + esi * 4 + 24572]
    mov byte [0x461BE], 0xB4
    cmp ah, [ebx + 24586]
    setb al
    mov al, [ebx + 24586]
    not byte [0x461BB]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 311
    mov ebx, 0x480F0
    mov byte [ebx + 0], 0x8F
    shl edi, 1
    shl edi, 1
    mov dx, [ebx + esi * 4 + -12]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 312
    mov ebx, 0x48080
    mov byte [ebx + esi + 0x6], 0x98
    mov byte [ebx + esi * 4 + 0], 0xF9
    mov byte [ebx + 10], 0x68
    movzx eax, word [0x48088]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 313
    mov ebx, 0x401A0
    mov eax, [0x401A4]
    mov ecx, [0x401B0]
    mov [ebx + esi * 4 + -7], edi
    xor edx, ebp
    mov ecx, [ebx + esi * 4 + -8]
    mov al, [ebx + 5]
    fst dword [ebx + 10]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 314
    mov ebx, 0x483A0
    xor byte [ebx + esi + 0x27FD], 0x97
    mov [0x4ABA3], ebp
    xor byte [0x4ABA1], 0x30
    movsx eax, byte [ebx + esi * 4 + 6133]
    mov ecx, [ebx + 10240]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 315
    mov ebx, 0x403B0
    mov byte [ebx + 20485], 0xEE
    mov byte [ebx + esi + 0x5001], 0xE5
    fst dword [ebx + esi + 0x5005]
    mov dl, [0x453B4]
    mov [0x453B4], edi
    mov ah, [ebx + 20487]
    mov eax, [ebx + 8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 316
    mov ebx, 0x481F0
    mov eax, [0x4B1F4]
    mov [ebx + esi + 0x3006], di
    inc ebp
    sub dx, [ebx + 12302]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 317
    mov ebx, 0x40130
    mov eax, [0x42138]
    mov dword [ebx + esi * 4 + 8193], 0x6CE5A741
    xor edx, ebp
    nop
    movsx eax, byte [ebx + 8206]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 318
    mov ebx, 0x401B0
    mov eax, [0x401B8]
    mov ecx, [0x401C0]
    mov [ebx + 5], di
    add word [ebx + 8], di
    mov cx, [0x401B6]
    add dword [ebx + 3], ebp
    movsx edx, word [ebx + esi * 4 + -3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 319
    mov ebx, 0x48210
    mov eax, [0x4921C]
    mov ecx, [0x4B220]
    not byte [ebx + esi + 0x1004]
    mov [0x49214], di
    mov ah, [0x49215]
    mov byte [ebx + 4102], 0xF8
    mov cl, [ebx + esi * 4 + 4091]
    mov ecx, [ebx + 4100]
    add word [ebx + esi * 4 + 4091], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 320
    mov ebx, 0x401A0
    mov eax, [0x401A8]
    not byte [ebx + 5]
    inc ebp
    mov edx, [0x401A7]
    movzx edx, byte [ebx + esi + 0x1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 321
    mov ebx, 0x40130
    mov eax, [0x4613C]
    mov word [ebx + 24580], 0x60B7
    add edx, [ebx + esi * 4 + 24567]
    movsx edx, byte [ebx + 0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 322
    mov ebx, 0x400F0
    mov ecx, [0x45100]
    mov [ebx + 8196], di
    mov [0x420F2], ebp
    mov ecx, [ebx + 8196]
    sub dx, [ebx + esi + 0x5005]
    cmp al, [0x420F4]
    setb al
    fst dword [0x420F7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 323
    mov ebx, 0x48090
    mov eax, [0x4809C]
    mov [ebx + esi * 4 + -6], edi
    inc ebp
    mov cx, [ebx + esi * 4 + -5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 324
    mov ebx, 0x40310
    mov byte [ebx + 7], 0xD2
    mov [0x40315], ebp
    mov eax, [0x40312]
    mov [0x40313], ebp
    mov ax, [ebx + 7]
    movzx ecx, byte [ebx + esi + 0x3]
    add word [ebx + esi + 0x3], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 325
    mov ebx, 0x48280
    mov eax, [0x4AA88]
    xor byte [ebx + esi + 0x2800], 0x60
    mov [ebx + 10242], di
    inc ebp
    movsx ax, byte [ebx + 4101]
    movsx eax, word [0x4AA88]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 326
    mov ebx, 0x40020
    mov eax, [0x4002C]
    mov ecx, [0x40030]
    mov dword [0x40027], 0x9BA42DA2
    movsx dx, byte [ebx + esi + 0x7]
    mov edx, [ebx + 12]
    movsx dx, byte [ebx + esi * 4 + -5]
    not byte [ebx + esi + 0x6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 327
    mov ebx, 0x401E0
    mov eax, [0x401E0]
    mov ecx, [0x401F0]
    mov word [0x401E9], 0x2900
    add dword [ebx + esi + 0x8], ebp
    mov [ebx + esi + 0x7], bp
    adc ch, [ebx + esi + 0x4]
    mov [ebx + esi * 4 + -4], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 328
    mov ebx, 0x482D0
    mov eax, [0x482DC]
    mov [ebx + 10], ebp
    mov [ebx + esi + 0x6], ebp
    shl edi, 1
    mov ax, [ebx + 7]
    movzx ecx, word [ebx + esi + 0x7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 329
    mov ebx, 0x480F0
    mov eax, [0x480F0]
    mov ecx, [0x48100]
    mov byte [ebx + 0], 0x89
    lea edi, [edi + eax]
    lea edi, [edi + eax]
    mov eax, [0x480F0]
    add word [ebx + 2], di
    adc ah, [0x480F0]
    mov eax, [ebx + esi + 0x0]
    mov [ebx + esi * 4 + -11], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 330
    mov ebx, 0x40270
    mov eax, [0x42270]
    mov [ebx + esi * 4 + 8180], edi
    nop
    shl edi, 1
    movzx eax, byte [ebx + 8195]
    mov ax, [ebx + esi + 0x7001]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 331
    mov ebx, 0x48350
    mov eax, [0x4835C]
    mov [ebx + esi * 4 + -9], ebp
    mov ch, [0x48357]
    mov [ebx + esi * 4 + -5], bp
    movsx eax, byte [ebx + esi + 0x4]
    mov word [0x48355], 0x457E
    cmp dh, [ebx + 4]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 332
    mov ebx, 0x48390
    mov eax, [0x48B94]
    mov [ebx + esi * 4 + 2046], ebp
    xor byte [ebx + 2055], 0x23
    mov byte [0x48B98], 0xD7
    xor edx, ebp
    movsx eax, byte [0x48B96]
    adc al, [ebx + esi + 0x807]
    add word [0x48B99], di
    cmp dl, [0x48B9A]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 333
    mov ebx, 0x40190
    mov eax, [0x4019C]
    mov ecx, [0x401A0]
    mov byte [ebx + esi + 0x1], 0x15
    not byte [ebx + 0]
    movzx dx, byte [ebx + 0]
    movsx dx, byte [ebx + 2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 334
    mov ebx, 0x40340
    mov eax, [0x40340]
    mov ecx, [0x40350]
    fst dword [ebx + 10]
    mov [ebx + esi * 4 + -2], bp
    mov byte [ebx + esi + 0xA], 0x6D
    lea edi, [edi + eax]
    shl edi, 1
    sub ax, [ebx + esi + 0xB]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 335
    mov ebx, 0x403B0
    mov eax, [0x403BC]
    mov [ebx + esi * 4 + -4], di
    mov byte [ebx + esi * 4 + 0], 0x2C
    sub cx, [ebx + esi + 0x4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 336
    mov ebx, 0x40170
    mov ecx, [0x40180]
    mov byte [ebx + esi * 4 + -8], 0xA6
    mov ax, [ebx + esi + 0x-1]
    cmp ah, [0x40172]
    setb al
    fst dword [ebx + 3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 337
    mov ebx, 0x482C0
    mov eax, [0x4AACC]
    add dword [ebx + esi + 0x280B], ebp
    xor byte [ebx + esi * 4 + 10238], 0xA7
    mov ah, [ebx + 10248]
    mov byte [ebx + esi + 0x2807], 0xD9
    mov ecx, [ebx + esi * 4 + 8190]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 338
    mov ebx, 0x403B0
    mov [ebx + esi * 4 + -6], di
    shl edi, 1
    lea edi, [edi + eax]
    sub ax, [ebx + 1]
    not byte [0x403B6]
    mov dh, [ebx + esi + 0x1]
    mov byte [0x403B6], 0xF5
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 339
    mov ebx, 0x48180
    mov eax, [0x4B98C]
    mov byte [ebx + 14344], 0xEB
    mov word [ebx + esi * 4 + 14333], 0x8E3E
    mov byte [ebx + esi * 4 + 14330], 0xEE
    movzx ecx, byte [ebx + esi + 0x3808]
    mov [0x4B98B], ebp
    mov ecx, [ebx + esi + 0x3002]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 340
    mov ebx, 0x40040
    mov eax, [0x40040]
    mov byte [0x40043], 0x66
    movzx edx, word [0x46042]
    add dword [ebx + esi * 4 + -9], ebp
    movzx ecx, byte [ebx + 3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 341
    mov ebx, 0x481D0
    mov eax, [0x489D4]
    mov ecx, [0x4B9E0]
    mov [0x489DC], edi
    mov byte [ebx + esi * 4 + 2050], 0xB2
    mov word [ebx + esi * 4 + 2047], 0xDCA7
    inc ebp
    xor edx, ebp
    movzx ecx, byte [ebx + esi + 0x807]
    movsx ecx, byte [ebx + esi * 4 + 14335]
    mov [0x489D9], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 342
    mov ebx, 0x48350
    add dword [ebx + esi + 0x2806], ebp
    mov [ebx + 10251], di
    cmp ch, [0x4A357]
    setb al
    adc al, [ebx + 10248]
    movsx eax, word [0x4A359]
    mov [ebx + esi + 0x2805], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 343
    mov ebx, 0x402A0
    mov eax, [0x402A0]
    mov [ebx + esi * 4 + -9], ebp
    fst dword [0x402A6]
    add word [0x402A0], di
    inc ebp
    lea edi, [edi + eax]
    mov edx, [ebx + 5]
    mov dh, [0x402A0]
    movsx eax, byte [ebx + 5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 344
    mov ebx, 0x48280
    mov eax, [0x48284]
    mov ecx, [0x48290]
    mov byte [0x4828B], 0x86
    mov dl, [ebx + 13]
    movzx dx, byte [ebx + esi + 0x6]
    movsx ax, byte [ebx + esi + 0xA]
    mov [ebx + 11], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 345
    mov ebx, 0x48150
    mov eax, [0x4A950]
    mov [ebx + esi + 0x2808], di
    xor byte [ebx + 10250], 0xAC
    mov word [ebx + 10252], 0x6678
    mov cx, [0x4A95C]
    movzx ecx, word [ebx + esi * 4 + 10242]
    push dword [ebx + 10254]
    pop edx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 346
    mov ebx, 0x40030
    mov eax, [0x4303C]
    mov ecx, [0x42040]
    mov word [ebx + esi * 4 + 12280], 0x29A4
    mov byte [ebx + esi * 4 + 12280], 0x38
    nop
    movzx cx, byte [ebx + 12296]
    fst dword [ebx + 12297]
    mov cl, [ebx + esi * 4 + 12283]
    movsx dx, byte [0x43035]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 347
    mov ebx, 0x48220
    mov [0x49229], di
    mov dword [ebx + esi * 4 + 4096], 0xCDCF6A25
    add dword [ebx + 4108], ebp
    nop
    lea edi, [edi + eax]
    cmp ah, [ebx + esi + 0x200A]
    setb al
    movsx dx, byte [ebx + 4111]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 348
    mov ebx, 0x481A0
    add dword [ebx + esi + 0x5], ebp
    mov byte [ebx + 10], 0xB2
    mov dword [ebx + 8], 0x92C9BEC3
    mov dx, [ebx + 8201]
    mov byte [ebx + esi + 0xB], 0x36
    mov dx, [ebx + esi * 4 + 1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 349
    mov ebx, 0x40260
    mov eax, [0x40264]
    mov [ebx + esi * 4 + -6], edi
    add dword [ebx + esi + 0x2], ebp
    push dword [ebx + 2]
    pop eax
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 350
    mov ebx, 0x48330
    mov eax, [0x4833C]
    fst dword [ebx + esi + 0x5]
    mov [ebx + esi * 4 + -1], ebp
    mov edx, [ebx + 8202]
    movsx dx, byte [ebx + esi * 4 + -4]
    mov cx, [ebx + 11]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 351
    mov ebx, 0x48360
    mov eax, [0x4BB60]
    mov dword [0x4BB68], 0x190D63FE
    mov byte [ebx + 14342], 0x6E
    push dword [0x4AB65]
    pop edx
    mov cl, [ebx + 14344]
    add ecx, [ebx + esi * 4 + 10232]
    fst dword [ebx + esi * 4 + 14330]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 352
    mov ebx, 0x402B0
    mov [0x452B9], di
    mov byte [ebx + esi + 0x5006], 0x0D
    mov word [0x452BA], 0x3C62
    movsx eax, byte [0x452BB]
    mov word [ebx + esi + 0x5003], 0x6C3D
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 353
    mov ebx, 0x401B0
    mov eax, [0x401B0]
    mov ecx, [0x401C0]
    mov [ebx + esi + 0x4], ebp
    add dword [0x401B5], ebp
    xor edx, ebp
    shl edi, 1
    movzx ecx, byte [ebx + esi * 4 + -3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 354
    mov ebx, 0x402F0
    mov eax, [0x402F0]
    mov word [ebx + 1], 0x342F
    not byte [ebx + 2]
    inc ebp
    nop
    push dword [ebx + 3]
    pop ecx
    mov [0x402F2], edi
    movsx edx, byte [0x402F0]
    mov dx, [ebx + 0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 355
    mov ebx, 0x48370
    mov eax, [0x49B78]
    add dword [ebx + esi + 0x1809], ebp
    mov [ebx + 6157], ebp
    xor edx, ebp
    lea edi, [edi + eax]
    mov edx, [ebx + esi * 4 + 6144]
    mov dl, [ebx + esi * 4 + 6146]
    movzx eax, byte [ebx + esi * 4 + 6146]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 356
    mov ebx, 0x480C0
    add word [ebx + esi + 0xB], di
    movzx ax, byte [ebx + esi * 4 + 1]
    cmp al, [0x480CE]
    setb al
    mov dword [ebx + 10], 0x66BA0F4B
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 357
    mov ebx, 0x48180
    mov eax, [0x48988]
    mov ecx, [0x4A190]
    mov byte [ebx + 2051], 0x79
    mov edx, [ebx + 2053]
    push dword [ebx + esi * 4 + 2042]
    pop edx
    add word [ebx + esi + 0x800], di
    mov ecx, [0x4A184]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 358
    mov ebx, 0x481E0
    mov eax, [0x481EC]
    mov ecx, [0x481F0]
    mov [0x481E9], ebp
    mov ch, [ebx + esi + 0x3]
    movzx ax, byte [ebx + esi * 4 + -5]
    add eax, [ebx + esi + 0x2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 359
    mov ebx, 0x48320
    mov ecx, [0x4A330]
    mov [ebx + esi + 0xFFD], di
    xor edx, ebp
    inc ebp
    mov ax, [ebx + esi * 4 + 4088]
    add word [ebx + 4100], di
    movsx edx, word [ebx + esi * 4 + 8180]
    mov word [0x49320], 0xB6FC
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 360
    mov ebx, 0x40030
    mov eax, [0x46038]
    mov ecx, [0x43040]
    fst dword [ebx + esi + 0x6009]
    mov [ebx + esi + 0x6004], ebp
    movsx ax, byte [0x4603C]
    mov ch, [ebx + esi * 4 + 24574]
    movsx edx, word [0x46037]
    mov [ebx + esi * 4 + 24575], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 361
    mov ebx, 0x40380
    mov ecx, [0x40390]
    mov [ebx + esi + 0xC], ebp
    mov byte [ebx + 11], 0x48
    movsx edx, byte [ebx + esi + 0xB]
    mov cx, [ebx + 12]
    mov ecx, [ebx + esi * 4 + -1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 362
    mov ebx, 0x481D0
    mov ecx, [0x481E0]
    mov [ebx + 1], di
    xor byte [ebx + esi + 0x0], 0xD2
    add dword [0x481D3], ebp
    movzx dx, byte [ebx + esi + 0x3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 363
    mov ebx, 0x40090
    mov ecx, [0x470A0]
    add dword [0x41093], ebp
    movzx ecx, word [0x41092]
    mov byte [ebx + esi * 4 + 4085], 0x7B
    mov edx, [0x47094]
    add ecx, [ebx + esi * 4 + 4084]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 364
    mov ebx, 0x480F0
    mov eax, [0x498F4]
    not byte [ebx + esi + 0x1809]
    xor edx, ebp
    nop
    cmp ch, [ebx + esi * 4 + 6142]
    setb al
    movsx eax, byte [0x498FD]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 365
    mov ebx, 0x401E0
    mov eax, [0x401E8]
    mov byte [ebx + esi + 0x4], 0x8B
    shl edi, 1
    push dword [ebx + esi + 0x4]
    pop ecx
    sub ax, [ebx + 8]
    not byte [ebx + esi + 0x7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 366
    mov ebx, 0x40020
    mov [ebx + esi + 0x7], ebp
    mov dword [ebx + esi + 0x6], 0x16A4EB68
    add dword [ebx + 9], ebp
    sub dx, [ebx + 11]
    mov [ebx + 6], bp
    push dword [ebx + esi * 4 + -3]
    pop eax
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 367
    mov ebx, 0x40150
    mov [ebx + 20481], ebp
    nop
    movzx edx, byte [0x45150]
    mov [ebx + esi * 4 + 20472], ebp
    mov ax, [0x45150]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 368
    mov ebx, 0x40230
    mov ecx, [0x40240]
    mov word [ebx + esi + 0x0], 0x3897
    mov word [ebx + esi + 0x4], 0xDD51
    mov word [0x40234], 0xD59B
    shl edi, 1
    shl edi, 1
    movsx edx, word [0x40232]
    fst dword [ebx + 8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 369
    mov ebx, 0x48280
    mov byte [ebx + esi + 0x1], 0xB1
    mov byte [0x48284], 0xAD
    mov [0x48284], edi
    shl edi, 1
    mov dx, [0x48281]
    push dword [0x48284]
    pop eax
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 370
    mov ebx, 0x48090
    mov word [ebx + 6151], 0x957D
    mov [0x49898], ebp
    not byte [ebx + esi * 4 + 6144]
    push dword [ebx + 6152]
    pop edx
    movsx ecx, byte [ebx + esi * 4 + 6141]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 371
    mov ebx, 0x40030
    mov [ebx + 0], ebp
    movsx eax, byte [0x40033]
    push dword [ebx + 5]
    pop eax
    movzx eax, byte [ebx + esi + 0x0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 372
    mov ebx, 0x48370
    mov eax, [0x48B78]
    mov word [ebx + esi * 4 + 2045], 0x2221
    xor byte [ebx + esi * 4 + 2047], 0x95
    add dword [0x48B7C], ebp
    shl edi, 1
    shl edi, 1
    push dword [ebx + esi + 0x300B]
    pop ecx
    mov dx, [ebx + 2057]
    mov [ebx + esi + 0x80A], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 373
    mov ebx, 0x40220
    mov eax, [0x40220]
    mov ecx, [0x40230]
    mov byte [ebx + esi + 0x-1], 0x6B
    mov al, [ebx + esi * 4 + -10]
    mov edx, [ebx + esi * 4 + -8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 374
    mov ebx, 0x40290
    mov eax, [0x4029C]
    not byte [0x40290]
    add word [0x40290], di
    fst dword [ebx + esi + 0x1]
    movsx ecx, byte [ebx + 3]
    mov [0x40290], edi
    add eax, [ebx + esi * 4 + -12]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 375
    mov ebx, 0x48040
    mov eax, [0x4804C]
    mov [0x48049], bp
    lea edi, [edi + eax]
    movsx ecx, word [ebx + 12]
    mov [ebx + 14], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 376
    mov ebx, 0x483B0
    fst dword [ebx + esi * 4 + -10]
    add dword [ebx + esi * 4 + -10], ebp
    add dword [0x483B2], ebp
    inc ebp
    inc ebp
    movsx ax, byte [ebx + esi + 0x0]
    mov dl, [ebx + esi + 0x-3]
    mov [0x483B2], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 377
    mov ebx, 0x48320
    mov byte [ebx + esi + 0x-1], 0xF0
    add word [0x48320], di
    fst dword [ebx + 0]
    nop
    sub dx, [ebx + esi + 0x-3]
    fst dword [ebx + esi * 4 + -12]
    movzx eax, word [ebx + esi + 0x-2]
    mov byte [ebx + esi * 4 + -9], 0x99
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 378
    mov ebx, 0x40250
    mov eax, [0x40258]
    mov [ebx + esi * 4 + -12], di
    add word [ebx + 0], di
    add word [ebx + esi * 4 + -10], di
    movsx cx, byte [ebx + esi + 0x-3]
    movsx ecx, byte [0x40251]
    mov ecx, [ebx + esi * 4 + -12]
    xor byte [ebx + esi + 0x-2], 0x37
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 379
    mov ebx, 0x48380
    mov eax, [0x48384]
    mov byte [0x4838A], 0xBF
    xor byte [ebx + esi * 4 + -4], 0x64
    add word [ebx + 7], di
    movsx eax, word [ebx + esi + 0x9]
    mov [ebx + 12], bp
    push dword [ebx + 11]
    pop edx
    cmp cl, [0x4838B]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 380
    mov ebx, 0x480F0
    mov eax, [0x490F0]
    mov [ebx + esi * 4 + 4092], di
    not byte [ebx + esi + 0x1003]
    push dword [ebx + 4102]
    pop eax
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 381
    mov ebx, 0x402D0
    mov eax, [0x402D4]
    mov ecx, [0x402E0]
    mov [ebx + 10], ebp
    mov [ebx + esi + 0x2], ebp
    fst dword [ebx + 6]
    inc ebp
    cmp al, [0x402D7]
    setb al
    mov [ebx + esi * 4 + -7], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 382
    mov ebx, 0x480A0
    mov eax, [0x4A8A0]
    add word [ebx + esi * 4 + 10243], di
    shl edi, 1
    add ecx, [0x4A8AE]
    push dword [ebx + esi * 4 + 10242]
    pop eax
    mov edx, [ebx + esi * 4 + 10239]
    mov dword [ebx + esi + 0x2808], 0x1AE03175
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 383
    mov ebx, 0x40370
    mov eax, [0x40374]
    mov [ebx + 3], di
    mov word [0x40372], 0xC66E
    xor byte [ebx + 7], 0x49
    mov eax, [0x40371]
    add word [ebx + 7], di
    movsx eax, word [ebx + esi * 4 + -6]
    mov byte [ebx + esi + 0x2], 0x08
    movsx cx, byte [ebx + esi + 0x-1]
    mov [ebx + 3], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 384
    mov ebx, 0x48250
    mov eax, [0x48254]
    mov byte [ebx + esi + 0x0], 0xBE
    inc ebp
    inc ebp
    mov ax, [ebx + esi * 4 + -10]
    movzx edx, word [0x48256]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 385
    mov ebx, 0x40340
    mov eax, [0x43344]
    mov ecx, [0x42350]
    mov [0x43341], edi
    nop
    inc ebp
    movzx edx, word [ebx + esi * 4 + 12278]
    movsx cx, byte [ebx + esi * 4 + 12280]
    mov ax, [0x42342]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 386
    mov ebx, 0x403B0
    not byte [0x403BB]
    xor byte [ebx + esi * 4 + -5], 0x20
    mov byte [ebx + 9], 0x71
    movzx ax, byte [ebx + esi + 0x8]
    mov [0x403B6], edi
    mov edx, [0x403B7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 387
    mov ebx, 0x402B0
    mov eax, [0x402BC]
    fst dword [ebx + esi + 0x-2]
    mov edx, [ebx + esi * 4 + -8]
    sub cx, [ebx + 0]
    mov ecx, [0x402B2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 388
    mov ebx, 0x40350
    mov eax, [0x4035C]
    mov ecx, [0x40360]
    mov [ebx + esi * 4 + -12], edi
    mov [ebx + esi + 0x-3], edi
    xor edx, ebp
    xor edx, ebp
    movzx eax, word [0x40355]
    adc ch, [ebx + 5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 389
    mov ebx, 0x48180
    mov [0x4818B], bp
    mov byte [ebx + esi * 4 + -3], 0x64
    mov dword [0x48185], 0x32F7B7F
    xor edx, ebp
    lea edi, [edi + eax]
    mov ch, [ebx + esi + 0x2]
    mov dword [ebx + esi * 4 + -4], 0xE026F3D8
    movsx ecx, word [ebx + esi * 4 + -5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 390
    mov ebx, 0x480D0
    mov ecx, [0x498E0]
    mov [ebx + 10246], edi
    mov byte [ebx + 10250], 0x99
    fst dword [ebx + 10249]
    nop
    nop
    movzx cx, byte [ebx + esi + 0x2804]
    mov [0x4A8D6], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 391
    mov ebx, 0x48090
    mov [ebx + 8196], di
    mov [ebx + esi * 4 + 8187], ebp
    nop
    xor edx, ebp
    mov eax, [ebx + 8199]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 392
    mov ebx, 0x480C0
    mov eax, [0x480CC]
    mov [ebx + esi * 4 + -8], edi
    shl edi, 1
    inc ebp
    movzx edx, byte [ebx + 7]
    mov [ebx + esi + 0x4], ebp
    adc cl, [ebx + 7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 393
    mov ebx, 0x48010
    mov eax, [0x4B014]
    mov [0x4B018], di
    mov [0x4B018], ebp
    xor edx, ebp
    mov al, [ebx + esi * 4 + 12280]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 394
    mov ebx, 0x480D0
    mov eax, [0x4B0DC]
    mov dword [0x4B0DB], 0xAC244284
    not byte [ebx + esi * 4 + 12289]
    mov ax, [ebx + esi * 4 + 12285]
    mov [0x4B0DC], edi
    mov ah, [0x4B0DB]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 395
    mov ebx, 0x48360
    mov eax, [0x48360]
    xor byte [ebx + 1], 0x12
    adc dh, [ebx + 3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 396
    mov ebx, 0x40160
    mov eax, [0x40160]
    mov ecx, [0x40170]
    mov byte [ebx + esi * 4 + -8], 0x89
    mov [ebx + esi + 0x5], di
    cmp ah, [ebx + esi * 4 + -8]
    setb al
    mov [ebx + esi * 4 + -8], edi
    push dword [ebx + esi * 4 + -4]
    pop eax
    add word [ebx + 4], di
    adc ah, [ebx + 8]
    mov [ebx + 3], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 397
    mov ebx, 0x40080
    mov [ebx + esi * 4 + -5], edi
    add dword [ebx + esi * 4 + -6], ebp
    lea edi, [edi + eax]
    shl edi, 1
    mov ecx, [ebx + 7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 398
    mov ebx, 0x40330
    mov eax, [0x40338]
    mov ecx, [0x40340]
    mov byte [ebx + esi * 4 + 2], 0x69
    mov [ebx + esi * 4 + -2], di
    mov [0x40339], ebp
    nop
    movzx cx, byte [0x4033E]
    movsx ecx, word [ebx + esi + 0x9]
    adc dh, [0x4033D]
    add word [ebx + 11], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 399
    mov ebx, 0x40390
    mov eax, [0x40394]
    not byte [ebx + esi + 0x-3]
    xor byte [ebx + esi + 0x-3], 0x58
    mov byte [0x40390], 0x53
    movsx eax, word [0x40393]
    mov eax, [0x40391]
    mov ch, [ebx + esi + 0x-2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 400
    mov ebx, 0x40340
    mov eax, [0x40340]
    mov byte [ebx + esi + 0x-1], 0xC2
    fst dword [ebx + esi * 4 + -8]
    mov [ebx + esi + 0x3], ebp
    movsx eax, word [0x40345]
    movsx edx, byte [0x40344]
    mov dl, [ebx + 6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 401
    mov ebx, 0x48320
    mov eax, [0x48320]
    mov ecx, [0x48330]
    xor byte [ebx + esi + 0x5], 0x3F
    xor edx, ebp
    sub dx, [0x4832D]
    mov al, [ebx + 10]
    mov dx, [ebx + esi + 0xA]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 402
    mov ebx, 0x482D0
    mov word [ebx + esi * 4 + 2050], 0x2E1E
    mov [ebx + esi * 4 + 2048], edi
    adc cl, [0x48ADD]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 403
    mov ebx, 0x40100
    mov eax, [0x40100]
    mov [ebx + 5], edi
    mov al, [ebx + 3]
    mov eax, [ebx + 6]
    mov al, [0x40103]
    mov byte [ebx + esi * 4 + -9], 0x4C
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 404
    mov ebx, 0x483A0
    mov eax, [0x483A8]
    xor byte [ebx + esi * 4 + -11], 0xC5
    mov [ebx + 2], ebp
    mov [ebx + 0], di
    mov cx, [ebx + 2]
    mov byte [0x483A0], 0x67
    mov eax, [ebx + esi + 0x-3]
    mov ecx, [ebx + 0]
    add dword [ebx + esi + 0x0], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 405
    mov ebx, 0x40200
    mov eax, [0x41208]
    not byte [ebx + 4107]
    mov [ebx + esi * 4 + 4097], bp
    fst dword [ebx + esi * 4 + 4093]
    movzx dx, byte [ebx + 4106]
    movzx dx, byte [ebx + esi * 4 + 4094]
    mov [ebx + esi + 0x100C], ebp
    movzx ax, byte [ebx + esi + 0xA]
    mov [0x4120B], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 406
    mov ebx, 0x40010
    mov ecx, [0x40020]
    mov byte [ebx + 12], 0x1C
    mov byte [0x4001E], 0xFB
    mov byte [ebx + esi * 4 + -4], 0x8E
    movzx cx, byte [ebx + esi + 0x5]
    mov ax, [ebx + esi * 4 + 2]
    mov al, [ebx + esi + 0x5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 407
    mov ebx, 0x480D0
    mov eax, [0x488DC]
    mov ecx, [0x4A0E0]
    mov [ebx + esi + 0x807], edi
    mov [ebx + esi * 4 + 2045], di
    movzx eax, byte [0x488D7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 408
    mov ebx, 0x480E0
    mov eax, [0x4B8EC]
    mov ecx, [0x490F0]
    mov byte [ebx + 14336], 0x01
    mov [ebx + 14340], edi
    mov [0x4B8E1], edi
    movsx ecx, byte [ebx + esi * 4 + 4087]
    mov ecx, [ebx + esi + 0x3802]
    mov [ebx + esi + 0x3802], ebp
    mov eax, [0x4B8E5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 409
    mov ebx, 0x40030
    add dword [ebx + 16394], ebp
    mov dword [ebx + 16398], 0x4E0FE24E
    add ecx, [ebx + 16396]
    mov al, [0x4403C]
    add word [ebx + esi * 4 + 16386], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 410
    mov ebx, 0x402D0
    mov dword [0x402D3], 0x6BA721E
    movsx edx, byte [ebx + 7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 411
    mov ebx, 0x48380
    mov eax, [0x4838C]
    mov byte [0x48388], 0x0F
    mov [ebx + esi + 0x8], edi
    xor edx, ebp
    lea edi, [edi + eax]
    mov dx, [ebx + 13]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 412
    mov ebx, 0x402A0
    mov [0x402AD], ebp
    mov byte [ebx + esi * 4 + 0], 0x7F
    movsx ax, byte [0x402A8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 413
    mov ebx, 0x40140
    mov ecx, [0x40150]
    mov [0x40141], bp
    mov [ebx + esi * 4 + -10], edi
    mov byte [ebx + esi * 4 + -12], 0x78
    inc ebp
    shl edi, 1
    sub ax, [0x40140]
    mov word [ebx + esi * 4 + -11], 0xE0B5
    mov dl, [ebx + esi + 0x-2]
    mov [ebx + esi + 0x-3], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 414
    mov ebx, 0x40160
    mov eax, [0x4016C]
    mov byte [ebx + esi * 4 + -1], 0xCA
    movzx edx, byte [0x4016D]
    mov byte [ebx + esi * 4 + 3], 0x15
    sub dx, [ebx + 13]
    mov eax, [ebx + 15]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 415
    mov ebx, 0x480C0
    mov eax, [0x488CC]
    mov ecx, [0x490D0]
    mov [ebx + esi * 4 + 2043], edi
    mov ax, [ebx + 2055]
    mov byte [0x488C1], 0x8D
    movsx edx, byte [ebx + 2051]
    movzx ax, byte [0x488C5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 416
    mov ebx, 0x40270
    mov eax, [0x40270]
    mov [ebx + 4], ebp
    add word [ebx + esi * 4 + -12], di
    mov [ebx + 0], di
    lea edi, [edi + eax]
    mov ch, [0x43274]
    not byte [0x40271]
    movzx ecx, byte [0x40274]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 417
    mov ebx, 0x48270
    mov eax, [0x48A70]
    mov ecx, [0x48280]
    mov dword [0x48A76], 0x868A8978
    mov byte [ebx + esi + 0x802], 0x23
    fst dword [ebx + 2057]
    movsx edx, byte [ebx + esi + 0x806]
    mov ax, [ebx + esi * 4 + 2046]
    movzx ax, byte [ebx + esi + 0x806]
    not byte [ebx + esi * 4 + 2045]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 418
    mov ebx, 0x40300
    mov ecx, [0x44310]
    mov word [0x43303], 0xE3D6
    nop
    xor edx, ebp
    mov dl, [0x43300]
    mov word [ebx + 12288], 0x81BB
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 419
    mov ebx, 0x400C0
    mov eax, [0x400CC]
    mov byte [ebx + 1], 0xC3
    movsx eax, word [ebx + 3]
    push dword [ebx + esi * 4 + -9]
    pop eax
    movzx eax, word [ebx + esi * 4 + -8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 420
    mov ebx, 0x480E0
    mov eax, [0x480EC]
    mov byte [ebx + 0], 0x55
    fst dword [ebx + esi + 0x1]
    mov dl, [0x480E1]
    cmp ch, [0x480E3]
    setb al
    mov ax, [ebx + esi + 0x2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 421
    mov ebx, 0x48270
    mov eax, [0x4A27C]
    mov [ebx + esi * 4 + 8182], edi
    mov byte [0x4A270], 0xD7
    mov dword [ebx + 8196], 0x6C726356
    movzx eax, byte [ebx + esi + 0x1FFE]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 422
    mov ebx, 0x40250
    mov eax, [0x44250]
    mov ecx, [0x46260]
    mov [ebx + esi * 4 + 16372], ebp
    mov byte [ebx + 16384], 0x9D
    mov [ebx + esi + 0x3FFD], ebp
    movsx cx, byte [ebx + 16384]
    mov [ebx + esi * 4 + 16375], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 423
    mov ebx, 0x40240
    mov eax, [0x4024C]
    mov [0x40241], ebp
    add dword [0x40242], ebp
    mov [ebx + 2], di
    shl edi, 1
    adc dh, [ebx + esi + 0x-2]
    sub ax, [ebx + 4]
    mov byte [ebx + 5], 0xDE
    movsx ecx, byte [ebx + 6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 424
    mov ebx, 0x480C0
    mov eax, [0x480C4]
    mov word [0x480C0], 0xC623
    movsx ax, byte [ebx + esi * 4 + -9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 425
    mov ebx, 0x48390
    mov [ebx + esi + 0x3807], di
    mov word [ebx + 14348], 0x6759
    mov [ebx + esi * 4 + 14335], edi
    xor edx, ebp
    mov ah, [ebx + esi * 4 + 14336]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 426
    mov ebx, 0x403A0
    mov eax, [0x403AC]
    mov ecx, [0x423B0]
    add dword [ebx + esi + 0x2], ebp
    fst dword [0x403A8]
    xor byte [ebx + 4], 0xAD
    xor edx, ebp
    nop
    movzx cx, byte [ebx + 2]
    mov word [ebx + 7], 0x2695
    sub dx, [0x403A4]
    movzx eax, byte [0x423A5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 427
    mov ebx, 0x48280
    mov eax, [0x4828C]
    mov [0x4828E], edi
    xor byte [ebx + 10], 0x28
    shl edi, 1
    nop
    mov ax, [0x4828A]
    movzx eax, word [ebx + esi * 4 + -2]
    add eax, [ebx + 12]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 428
    mov ebx, 0x48300
    mov ecx, [0x48310]
    xor byte [0x48308], 0xD0
    xor edx, ebp
    movsx ecx, byte [ebx + esi + 0x3]
    add dword [ebx + esi + 0x1], ebp
    movsx ecx, word [ebx + esi * 4 + -6]
    mov word [ebx + esi * 4 + -6], 0x12E8
    mov al, [ebx + 4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 429
    mov ebx, 0x48100
    mov eax, [0x4810C]
    add dword [ebx + esi + 0x0], ebp
    fst dword [ebx + 7]
    sub ax, [ebx + 5]
    mov eax, [ebx + esi + 0x5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 430
    mov ebx, 0x40300
    mov dword [ebx + esi * 4 + -5], 0x9BF04CDE
    mov [ebx + esi + 0x2], ebp
    xor byte [ebx + 6], 0x82
    mov ah, [0x40303]
    mov [ebx + esi + 0x1], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 431
    mov ebx, 0x40210
    mov eax, [0x41210]
    mov dword [0x4121B], 0x39B0C967
    mov word [0x4121D], 0x1DD7
    mov byte [ebx + esi + 0x1009], 0x37
    mov dx, [ebx + esi * 4 + 4093]
    mov eax, [0x4121E]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 432
    mov ebx, 0x40180
    mov eax, [0x4018C]
    mov [ebx + esi + 0x-1], edi
    mov dword [ebx + 6], 0xD1FE5A99
    sub dx, [ebx + 1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 433
    mov ebx, 0x400F0
    mov eax, [0x400F8]
    mov ecx, [0x40100]
    add word [ebx + 12], di
    add word [0x400F8], di
    add dword [0x400FC], ebp
    inc ebp
    lea edi, [edi + eax]
    mov ax, [ebx + esi * 4 + 2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 434
    mov ebx, 0x40280
    mov eax, [0x44280]
    mov ecx, [0x43290]
    mov [0x44287], edi
    mov dword [ebx + 16394], 0xE064E1AF
    mov word [ebx + 16395], 0x8BFF
    shl edi, 1
    adc ah, [ebx + 16392]
    mov eax, [ebx + 12298]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 435
    mov ebx, 0x48030
    mov eax, [0x4B834]
    fst dword [ebx + esi * 4 + 14327]
    mov word [ebx + esi * 4 + 14329], 0x5605
    mov byte [ebx + esi + 0x3800], 0x94
    xor edx, ebp
    mov ecx, [0x4B036]
    movsx eax, byte [ebx + esi * 4 + 12278]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 436
    mov ebx, 0x40360
    mov eax, [0x4736C]
    mov ecx, [0x40370]
    mov byte [ebx + esi * 4 + 28668], 0x3D
    movsx ecx, byte [ebx + 9]
    add dword [0x47367], ebp
    movsx edx, word [ebx + esi * 4 + 28666]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 437
    mov ebx, 0x40370
    mov eax, [0x4637C]
    mov [ebx + 24576], edi
    mov byte [ebx + esi * 4 + 24564], 0x86
    add dword [ebx + esi * 4 + 24564], ebp
    shl edi, 1
    sub cx, [0x46372]
    mov [0x46371], edi
    movzx edx, byte [ebx + 24577]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 438
    mov ebx, 0x400F0
    mov eax, [0x400FC]
    mov ecx, [0x45100]
    mov [0x400F2], ebp
    mov [0x400F3], ebp
    mov byte [ebx + esi * 4 + -8], 0x2D
    adc al, [ebx + 4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 439
    mov ebx, 0x48150
    mov eax, [0x49150]
    fst dword [ebx + esi + 0x1006]
    mov word [ebx + esi + 0x1005], 0x88C3
    mov byte [ebx + 4100], 0x9E
    xor edx, ebp
    movzx ecx, byte [ebx + 4105]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 440
    mov ebx, 0x48140
    mov eax, [0x48148]
    mov [ebx + esi + 0x5], di
    movzx cx, byte [ebx + esi + 0x9]
    mov ecx, [ebx + esi + 0x9]
    mov byte [ebx + 13], 0x8C
    mov ah, [ebx + esi + 0x7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 441
    mov ebx, 0x48300
    mov eax, [0x48304]
    mov [ebx + 13], bp
    adc ch, [ebx + esi * 4 + -3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 442
    mov ebx, 0x482E0
    mov eax, [0x482E8]
    add dword [ebx + 8], ebp
    fst dword [0x482E8]
    mov byte [ebx + 11], 0x22
    movsx dx, byte [ebx + esi + 0x4]
    movzx ax, byte [ebx + esi + 0x2]
    mov byte [ebx + esi + 0x7], 0x77
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 443
    mov ebx, 0x40210
    mov eax, [0x40214]
    mov byte [0x4021B], 0x43
    movsx edx, byte [0x4021A]
    movsx eax, byte [ebx + esi * 4 + 1]
    push dword [0x40219]
    pop ecx
    add dword [ebx + esi * 4 + -3], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 444
    mov ebx, 0x400F0
    mov eax, [0x400F8]
    mov ecx, [0x40100]
    mov [ebx + esi * 4 + 0], edi
    mov byte [ebx + 11], 0x6E
    not byte [0x400F6]
    sub cx, [ebx + 10]
    mov cl, [ebx + esi * 4 + 0]
    mov [ebx + 10], ebp
    push dword [ebx + esi + 0x7]
    pop ecx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 445
    mov ebx, 0x483B0
    add word [0x4ABBA], di
    adc al, [0x4ABB7]
    add word [ebx + esi * 4 + 10241], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 446
    mov ebx, 0x48350
    mov eax, [0x4B358]
    not byte [ebx + esi * 4 + 12288]
    mov [ebx + esi + 0x3007], ebp
    add eax, [ebx + esi + 0x3008]
    mov cx, [0x48358]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 447
    mov ebx, 0x48170
    mov byte [ebx + 9], 0x57
    nop
    inc ebp
    push dword [0x48176]
    pop edx
    mov [ebx + 7], di
    mov ax, [ebx + 9]
    mov byte [ebx + 6], 0xBA
    adc al, [ebx + 9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 448
    mov ebx, 0x48260
    mov eax, [0x48268]
    mov byte [0x4826D], 0xA9
    add dword [ebx + 8], ebp
    add word [0x48267], di
    nop
    inc ebp
    mov dl, [ebx + esi + 0x9]
    mov al, [0x4826C]
    mov word [0x48269], 0x4556
    movsx ecx, word [ebx + esi + 0x6]
    mov [ebx + 11], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 449
    mov ebx, 0x48220
    mov eax, [0x4B22C]
    mov ecx, [0x4A230]
    not byte [ebx + esi * 4 + 12281]
    mov [0x4B225], ebp
    mov [ebx + 12291], edi
    xor edx, ebp
    movsx ecx, byte [ebx + esi * 4 + 8182]
    mov dword [0x4B225], 0xD6992326
    movsx ecx, byte [ebx + esi + 0x2FFD]
    mov dword [ebx + esi + 0x2FFD], 0x1DD445DA
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 450
    mov ebx, 0x481A0
    mov eax, [0x481A4]
    mov word [ebx + esi * 4 + -10], 0xE176
    nop
    nop
    movsx ecx, byte [ebx + esi + 0x0]
    cmp ch, [ebx + 2]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 451
    mov ebx, 0x40370
    mov byte [ebx + esi + 0x6], 0x2D
    mov ax, [ebx + 7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 452
    mov ebx, 0x40280
    mov eax, [0x40288]
    mov [0x40289], edi
    movsx edx, word [0x4028B]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 453
    mov ebx, 0x40340
    mov eax, [0x40340]
    mov byte [0x40342], 0xD5
    mov [ebx + esi + 0x-3], ebp
    mov dword [ebx + esi * 4 + -12], 0xE7E4E514
    cmp cl, [0x40340]
    setb al
    mov ch, [ebx + esi + 0x-3]
    mov [0x40340], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 454
    mov ebx, 0x48290
    mov byte [ebx + 4], 0x99
    xor byte [ebx + esi * 4 + -12], 0x44
    mov byte [ebx + esi * 4 + -11], 0xFC
    lea edi, [edi + eax]
    lea edi, [edi + eax]
    mov ecx, [ebx + esi * 4 + -11]
    mov eax, [ebx + esi * 4 + -12]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 455
    mov ebx, 0x40150
    mov eax, [0x40150]
    mov byte [ebx + esi + 0xC], 0x6D
    add eax, [ebx + esi * 4 + -1]
    add word [0x4015B], di
    movsx edx, word [ebx + esi + 0xA]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 456
    mov ebx, 0x48350
    mov eax, [0x48354]
    mov byte [ebx + esi * 4 + -12], 0x72
    xor byte [ebx + 3], 0x7B
    movsx edx, byte [ebx + 5]
    movsx ecx, byte [0x48352]
    mov ecx, [ebx + esi * 4 + -11]
    mov [0x48350], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 457
    mov ebx, 0x480B0
    mov eax, [0x4B8B4]
    fst dword [ebx + esi + 0x3804]
    mov dword [0x4B8B4], 0x937E662F
    movzx cx, byte [ebx + esi + 0x3801]
    mov ecx, [0x4B8B9]
    add word [ebx + esi + 0x3805], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 458
    mov ebx, 0x40130
    mov ecx, [0x40140]
    mov byte [ebx + esi + 0x-2], 0x52
    mov [0x40130], ebp
    mov [ebx + 3], edi
    mov dh, [ebx + esi + 0x0]
    movsx eax, byte [ebx + esi * 4 + -12]
    mov [ebx + 0], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 459
    mov ebx, 0x401B0
    mov ecx, [0x401C0]
    mov byte [0x431BB], 0x12
    mov byte [0x431B7], 0x96
    not byte [ebx + esi * 4 + 12288]
    shl edi, 1
    inc ebp
    mov ecx, [0x431BA]
    mov byte [ebx + esi + 0x3005], 0xD4
    cmp ah, [0x431BB]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 460
    mov ebx, 0x40230
    mov byte [ebx + 12], 0xED
    mov ecx, [ebx + esi * 4 + -2]
    mov [ebx + esi * 4 + -5], edi
    mov edx, [0x4023B]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 461
    mov ebx, 0x40040
    not byte [0x41042]
    xor edx, ebp
    mov ecx, [ebx + esi * 4 + 4086]
    mov edx, [0x41040]
    push dword [ebx + esi * 4 + 4088]
    pop ecx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 462
    mov ebx, 0x402A0
    mov eax, [0x452A8]
    mov byte [ebx + esi * 4 + 20471], 0x3D
    movsx cx, byte [0x442A7]
    movsx ax, byte [ebx + esi * 4 + 20473]
    movsx edx, word [ebx + esi * 4 + 20475]
    add word [ebx + esi * 4 + 20475], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 463
    mov ebx, 0x482E0
    mov [ebx + esi + 0x7], edi
    xor byte [ebx + esi + 0x7], 0x22
    mov dword [ebx + 7], 0x5C75E36D
    nop
    mov eax, [0x482E9]
    mov ecx, [0x482E5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 464
    mov ebx, 0x40370
    mov eax, [0x45374]
    mov dword [ebx + 20490], 0x96AF558D
    not byte [0x4537D]
    add eax, [0x45379]
    movzx eax, word [0x4037E]
    movsx eax, byte [ebx + esi + 0x5008]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 465
    mov ebx, 0x40180
    mov eax, [0x41184]
    mov ecx, [0x46190]
    add dword [ebx + 4109], ebp
    movsx ax, byte [ebx + 4107]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 466
    mov ebx, 0x48260
    xor byte [ebx + esi + 0x-3], 0x3D
    push dword [ebx + esi * 4 + -11]
    pop ecx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 467
    mov ebx, 0x40140
    mov byte [0x44140], 0xF1
    mov [ebx + esi * 4 + 16372], edi
    mov [ebx + esi + 0x3FFD], bp
    xor edx, ebp
    movzx ecx, word [ebx + esi + 0x3FFF]
    mov word [ebx + esi + 0x3FFD], 0xA743
    movsx ecx, byte [ebx + esi * 4 + 16372]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 468
    mov ebx, 0x40020
    mov byte [ebx + esi * 4 + 16379], 0x67
    mov [ebx + 16391], edi
    mov ax, [ebx + esi * 4 + 16374]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 469
    mov ebx, 0x40070
    mov ecx, [0x42080]
    add word [0x43077], di
    mov [0x43076], edi
    add word [0x43074], di
    shl edi, 1
    inc ebp
    movsx eax, word [0x42076]
    mov cl, [ebx + esi + 0x3005]
    mov [ebx + esi * 4 + 12280], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 470
    mov ebx, 0x48200
    mov eax, [0x48200]
    mov ecx, [0x48210]
    mov [ebx + 7], di
    adc cl, [ebx + esi * 4 + -7]
    movsx eax, byte [0x48202]
    mov word [ebx + esi * 4 + -11], 0x41D8
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 471
    mov ebx, 0x40110
    fst dword [ebx + esi * 4 + -12]
    mov [ebx + esi + 0x-2], ebp
    fst dword [ebx + esi + 0x1]
    mov ax, [ebx + esi * 4 + -6]
    add word [0x40112], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 472
    mov ebx, 0x40080
    mov eax, [0x44088]
    mov ecx, [0x40090]
    add dword [ebx + esi * 4 + 16380], ebp
    add dword [ebx + esi + 0x4004], ebp
    add word [ebx + esi * 4 + 16382], di
    xor edx, ebp
    movsx edx, word [0x44088]
    mov byte [ebx + esi * 4 + 16381], 0x14
    adc ah, [0x44087]
    mov byte [ebx + esi + 0x4007], 0x89
    movsx ecx, byte [0x4008B]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 473
    mov ebx, 0x40300
    mov eax, [0x41308]
    mov ecx, [0x47310]
    mov [ebx + 4107], edi
    movsx eax, byte [ebx + 4102]
    adc ch, [ebx + esi + 0x7004]
    mov byte [0x41309], 0x82
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 474
    mov ebx, 0x40190
    mov eax, [0x4519C]
    mov ecx, [0x441A0]
    mov byte [ebx + esi + 0x5003], 0x7C
    add word [0x45194], di
    mov word [ebx + 20489], 0x4C9A
    nop
    nop
    add edx, [ebx + esi * 4 + 20474]
    mov al, [ebx + esi * 4 + 20477]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 475
    mov ebx, 0x48370
    mov word [ebx + esi + 0x800], 0x2BB1
    nop
    adc al, [ebx + 2053]
    cmp ch, [ebx + 2053]
    setb al
    mov [0x48B74], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 476
    mov ebx, 0x48290
    mov ecx, [0x482A0]
    mov byte [ebx + esi * 4 + -7], 0xB0
    mov [ebx + 1], ebp
    mov dh, [ebx + esi + 0x0]
    mov dx, [ebx + esi * 4 + -6]
    mov word [0x48291], 0xAB42
    mov cl, [ebx + 2]
    mov byte [0x48296], 0x8F
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 477
    mov ebx, 0x40070
    mov eax, [0x40070]
    add word [ebx + 7], di
    mov [ebx + esi + 0x5], di
    add dword [ebx + esi + 0x2], ebp
    mov dl, [ebx + esi + 0x8]
    sub dx, [ebx + 7]
    add ecx, [ebx + esi * 4 + -5]
    mov [0x40075], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 478
    mov ebx, 0x40310
    mov word [ebx + esi * 4 + -5], 0xFA8E
    xor edx, ebp
    movsx ecx, byte [ebx + esi * 4 + -4]
    fst dword [ebx + esi * 4 + -7]
    mov ecx, [ebx + 2]
    add dword [ebx + esi + 0x4], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 479
    mov ebx, 0x40080
    mov byte [0x4408B], 0xFD
    mov edx, [ebx + 16391]
    add dword [ebx + esi * 4 + 16379], ebp
    cmp dh, [ebx + esi * 4 + 16381]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 480
    mov ebx, 0x481D0
    mov byte [ebx + esi * 4 + 10229], 0xE1
    mov cx, [ebx + esi * 4 + 10231]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 481
    mov ebx, 0x40280
    mov eax, [0x43280]
    mov [ebx + esi * 4 + 12283], di
    mov [ebx + 12297], ebp
    mov byte [ebx + 12295], 0x69
    xor edx, ebp
    lea edi, [edi + eax]
    movzx ecx, word [ebx + 4103]
    sub ax, [ebx + esi + 0x3000]
    add dword [ebx + esi * 4 + 12281], ebp
    mov cx, [ebx + esi * 4 + 4088]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 482
    mov ebx, 0x480B0
    mov eax, [0x4B8B0]
    not byte [ebx + esi * 4 + 14330]
    mov [0x4B8B9], ebp
    mov byte [0x4B8B6], 0xAC
    movzx eax, word [ebx + esi + 0x1005]
    movsx ecx, byte [ebx + 14342]
    mov dword [ebx + 14346], 0xC99CA1AA
    mov dh, [ebx + esi + 0x3804]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 483
    mov ebx, 0x40230
    mov eax, [0x40234]
    mov [ebx + esi * 4 + -10], edi
    mov [ebx + esi * 4 + -10], bp
    mov [ebx + esi + 0x2], bp
    nop
    lea edi, [edi + eax]
    mov eax, [0x40231]
    mov ax, [ebx + 1]
    mov eax, [ebx + esi * 4 + -10]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 484
    mov ebx, 0x48150
    mov eax, [0x48154]
    mov ecx, [0x48160]
    mov [ebx + 8], bp
    movsx cx, byte [ebx + esi + 0x1]
    mov dx, [0x48155]
    cmp ah, [0x48157]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 485
    mov ebx, 0x402B0
    mov eax, [0x442B8]
    mov ecx, [0x412C0]
    mov byte [ebx + esi + 0x400A], 0xC8
    mov byte [ebx + esi * 4 + 16382], 0x0F
    add dword [0x442BC], ebp
    movsx ax, byte [ebx + esi + 0x4006]
    add dword [0x442B9], ebp
    mov ecx, [ebx + esi * 4 + 16384]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 486
    mov ebx, 0x48140
    mov byte [ebx + 8196], 0x86
    mov cx, [ebx + esi * 4 + 8182]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 487
    mov ebx, 0x48080
    mov byte [ebx + esi + 0x-3], 0x7E
    mov [ebx + esi * 4 + -10], di
    mov [0x48082], ebp
    mov dh, [ebx + esi + 0x-1]
    mov ah, [ebx + 0]
    mov [ebx + 3], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 488
    mov ebx, 0x481E0
    mov [0x489E8], ebp
    mov [0x489E3], ebp
    add word [ebx + esi + 0x802], di
    mov ax, [ebx + esi + 0x3800]
    mov ax, [0x489E4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 489
    mov ebx, 0x480A0
    mov eax, [0x480A4]
    mov [0x480A5], ebp
    mov [ebx + 2], ebp
    movsx ecx, word [ebx + esi * 4 + -11]
    not byte [0x480A5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 490
    mov ebx, 0x40220
    mov eax, [0x4022C]
    xor byte [ebx + esi + 0x8], 0x1A
    mov [0x4022A], ebp
    movzx eax, word [ebx + esi + 0x6]
    movzx ecx, byte [0x4022D]
    add word [0x4022A], di
    mov edx, [ebx + esi * 4 + -5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 491
    mov ebx, 0x480D0
    mov [ebx + 2060], ebp
    mov ah, [0x488DE]
    mov [ebx + 2063], edi
    add ecx, [0x488DC]
    movzx ecx, word [ebx + 2062]
    add word [ebx + esi * 4 + 2048], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 492
    mov ebx, 0x481D0
    mov ecx, [0x481E0]
    mov byte [ebx + 0], 0xC7
    mov [ebx + 1], bp
    xor byte [0x481D2], 0x19
    mov eax, [ebx + esi + 0x2]
    adc cl, [0x481D1]
    not byte [ebx + esi * 4 + -11]
    movsx eax, byte [ebx + 0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 493
    mov ebx, 0x480E0
    mov eax, [0x480E4]
    mov [0x480E7], edi
    mov byte [0x480E6], 0xEE
    mov [ebx + esi * 4 + -11], ebp
    mov ecx, [ebx + esi * 4 + -11]
    movsx ecx, byte [0x480E7]
    mov [ebx + 3], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 494
    mov ebx, 0x402E0
    mov byte [ebx + esi + 0x6005], 0xF1
    mov word [0x462E8], 0x655C
    adc dh, [ebx + 4104]
    add word [0x462EA], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 495
    mov ebx, 0x48030
    mov eax, [0x48038]
    fst dword [ebx + 9]
    add dword [ebx + esi + 0x5], ebp
    xor byte [ebx + esi + 0x4], 0x04
    xor edx, ebp
    inc ebp
    add edx, [0x48036]
    mov [ebx + esi * 4 + -9], di
    movzx eax, word [ebx + esi * 4 + -8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 496
    mov ebx, 0x482D0
    mov eax, [0x4A2D8]
    mov [ebx + 8199], ebp
    inc ebp
    xor edx, ebp
    mov cx, [0x4A2DD]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 497
    mov ebx, 0x48060
    mov eax, [0x48068]
    mov [ebx + esi + 0x-3], bp
    mov [ebx + 1], ebp
    mov [0x48061], edi
    mov cl, [ebx + esi + 0x1]
    movsx edx, byte [ebx + 0]
    mov eax, [ebx + esi * 4 + -12]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 498
    mov ebx, 0x40370
    mov eax, [0x43374]
    mov [0x43376], edi
    mov [ebx + esi + 0x3006], ebp
    mov ch, [ebx + 12294]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 499
    mov ebx, 0x402D0
    mov [ebx + 8195], di
    not byte [ebx + 8192]
    mov [ebx + esi + 0x1FFF], edi
    add ecx, [ebx + 8197]
    mov ecx, [0x422D2]
    mov [ebx + esi + 0x2002], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 500
    mov ebx, 0x40380
    mov eax, [0x4038C]
    mov byte [ebx + esi + 0x8], 0xEB
    mov [0x4038A], bp
    mov dx, [ebx + 12]
    mov dx, [ebx + esi * 4 + 1]
    not byte [ebx + 9]
    movzx eax, byte [ebx + 9]
    mov [0x40389], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 501
    mov ebx, 0x40010
    mov eax, [0x46014]
    mov ecx, [0x45020]
    add word [ebx + esi * 4 + 24569], di
    mov [0x46010], bp
    nop
    xor edx, ebp
    movzx ax, byte [0x46013]
    movsx ecx, byte [0x45011]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 502
    mov ebx, 0x48190
    mov eax, [0x4B190]
    mov ecx, [0x491A0]
    mov [ebx + esi * 4 + 12285], bp
    add word [0x4B19C], di
    mov byte [ebx + 12298], 0x50
    mov eax, [0x49199]
    mov [ebx + esi * 4 + 12288], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 503
    mov ebx, 0x40030
    mov eax, [0x4703C]
    mov word [ebx + esi + 0x7007], 0xAAC5
    xor edx, ebp
    mov cx, [ebx + 28677]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 504
    mov ebx, 0x48150
    mov eax, [0x48158]
    mov byte [ebx + 1], 0x79
    mov dword [ebx + esi * 4 + -5], 0xF69A71D2
    mov ch, [ebx + esi + 0x2]
    add word [0x48151], di
    mov dh, [0x48154]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 505
    mov ebx, 0x482A0
    mov eax, [0x4B2A8]
    mov [ebx + esi + 0x3005], ebp
    mov byte [ebx + 12294], 0x9A
    lea edi, [edi + eax]
    shl edi, 1
    movsx dx, byte [0x492AA]
    mov [ebx + 12292], ebp
    mov cl, [ebx + esi * 4 + 12286]
    mov byte [0x4B2A5], 0x72
    add ecx, [0x4B2A5]
    mov byte [ebx + esi * 4 + 12286], 0x99
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 506
    mov ebx, 0x40230
    mov eax, [0x40238]
    mov byte [ebx + esi + 0x0], 0x4B
    mov byte [0x40234], 0x53
    xor byte [0x40234], 0x9E
    movzx edx, word [0x40235]
    mov word [ebx + esi + 0x3], 0x044C
    movzx eax, word [0x40231]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 507
    mov ebx, 0x40160
    mov eax, [0x4016C]
    mov byte [0x40167], 0xA4
    mov byte [ebx + 9], 0xB6
    add dword [ebx + esi + 0x1], ebp
    movsx ecx, byte [ebx + esi * 4 + -3]
    movzx cx, byte [0x40168]
    adc ah, [ebx + esi * 4 + -6]
    fst dword [ebx + esi * 4 + -8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 508
    mov ebx, 0x48270
    mov eax, [0x49A74]
    mov byte [ebx + 6152], 0x73
    movzx eax, byte [ebx + 6150]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 509
    mov ebx, 0x40140
    mov ecx, [0x40150]
    not byte [ebx + esi + 0x2]
    mov [ebx + esi * 4 + -10], di
    movsx ecx, byte [0x40146]
    cmp cl, [ebx + esi * 4 + -10]
    setb al
    movzx cx, byte [0x40141]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 510
    mov ebx, 0x480A0
    mov eax, [0x480A4]
    mov [ebx + esi + 0x0], edi
    movzx edx, word [0x480A4]
    adc dl, [0x480A8]
    sub cx, [ebx + esi * 4 + -10]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 511
    mov ebx, 0x400D0
    mov eax, [0x400D8]
    mov ecx, [0x400E0]
    mov dword [0x400DC], 0xD1E30637
    mov [0x400DB], di
    mov ecx, [0x400D7]
    movzx edx, byte [ebx + 11]
    fst dword [0x400DB]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 512
    mov ebx, 0x480F0
    mov [0x480F0], edi
    nop
    shl edi, 1
    mov edx, [ebx + 0]
    mov dh, [ebx + esi * 4 + -9]
    fst dword [ebx + esi + 0x-3]
    mov dx, [ebx + 0]
    mov byte [ebx + esi * 4 + -9], 0x03
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 513
    mov ebx, 0x48060
    mov eax, [0x48064]
    mov [0x48064], edi
    mov [0x48064], edi
    mov dword [ebx + esi * 4 + -4], 0xDC1C9ECF
    cmp al, [ebx + 5]
    setb al
    adc dh, [ebx + esi + 0x6]
    mov [0x48066], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 514
    mov ebx, 0x40350
    mov eax, [0x40354]
    xor byte [ebx + esi + 0x-3], 0x6F
    xor byte [0x40351], 0xA5
    mov al, [ebx + esi + 0x-1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 515
    mov ebx, 0x402B0
    mov eax, [0x432B8]
    mov word [ebx + esi * 4 + 12281], 0x9E47
    xor byte [ebx + esi * 4 + 12277], 0xCD
    adc dl, [ebx + esi * 4 + 12282]
    mov dh, [0x432B1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 516
    mov ebx, 0x40290
    mov eax, [0x40290]
    mov [ebx + esi + 0x0], di
    add eax, [ebx + esi + 0x0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 517
    mov ebx, 0x48230
    mov eax, [0x48238]
    mov [ebx + esi * 4 + -9], edi
    mov word [ebx + esi * 4 + -10], 0xC400
    mov dword [ebx + esi + 0x1], 0xC2074B96
    movzx ecx, word [0x48233]
    add dword [0x48236], ebp
    movzx edx, word [ebx + esi + 0x3]
    mov word [ebx + 2], 0x43B2
    movzx dx, byte [ebx + 6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 518
    mov ebx, 0x48180
    mov eax, [0x4B988]
    add dword [ebx + esi + 0x37FD], ebp
    mov [ebx + 14336], di
    mov word [0x4B983], 0x2CF1
    xor edx, ebp
    mov dl, [0x4B981]
    movzx eax, byte [ebx + 8193]
    add edx, [ebx + esi + 0x37FD]
    mov [ebx + esi + 0x37FF], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 519
    mov ebx, 0x48110
    mov ecx, [0x48920]
    fst dword [0x4B118]
    mov [ebx + 12292], di
    movsx eax, byte [ebx + esi * 4 + 12285]
    mov byte [0x4B116], 0x5C
    movzx ecx, word [0x4B114]
    mov [ebx + esi * 4 + 12280], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 520
    mov ebx, 0x48390
    mov [0x4839A], bp
    mov byte [0x4839C], 0xE6
    not byte [ebx + 9]
    xor edx, ebp
    inc ebp
    movzx edx, word [ebx + esi * 4 + -2]
    mov al, [ebx + 11]
    mov word [ebx + esi * 4 + -3], 0xC07C
    mov cl, [ebx + 13]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 521
    mov ebx, 0x40150
    mov eax, [0x4515C]
    mov ecx, [0x44160]
    add word [ebx + 20482], di
    nop
    xor edx, ebp
    mov eax, [ebx + 20485]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 522
    mov ebx, 0x40330
    fst dword [ebx + 24576]
    not byte [0x46332]
    add dword [0x46332], ebp
    shl edi, 1
    movzx ax, byte [ebx + 24578]
    mov edx, [ebx + 24576]
    add dword [ebx + 24577], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 523
    mov ebx, 0x401F0
    mov [ebx + esi + 0x3003], edi
    movzx eax, byte [ebx + 12294]
    add ecx, [ebx + esi * 4 + 12285]
    mov ecx, [0x431F8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 524
    mov ebx, 0x48310
    add word [ebx + 2062], di
    mov eax, [ebx + esi + 0x80B]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 525
    mov ebx, 0x48390
    mov eax, [0x48394]
    mov ecx, [0x483A0]
    mov [0x48397], bp
    mov byte [ebx + esi * 4 + -9], 0x80
    mov [0x48397], ebp
    lea edi, [edi + eax]
    push dword [ebx + 7]
    pop eax
    movzx edx, byte [ebx + esi + 0x2]
    mov byte [0x48394], 0xD9
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 526
    mov ebx, 0x48220
    mov eax, [0x48228]
    xor byte [ebx + esi * 4 + -3], 0x0D
    mov [0x4822C], bp
    push dword [ebx + 12]
    pop eax
    xor byte [0x4822A], 0x48
    mov dh, [ebx + esi + 0xA]
    mov [ebx + esi * 4 + 0], edi
    sub cx, [ebx + esi + 0x9]
    mov dword [ebx + esi + 0x5], 0xCB19D9F2
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 527
    mov ebx, 0x402B0
    mov eax, [0x402BC]
    xor byte [ebx + esi * 4 + -12], 0xF2
    add word [ebx + 3], di
    mov [0x402B4], bp
    mov ecx, [ebx + esi + 0x1000]
    cmp dh, [0x402B0]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 528
    mov ebx, 0x48140
    mov eax, [0x4894C]
    mov ecx, [0x4A150]
    xor byte [ebx + 2059], 0x42
    shl edi, 1
    mov cx, [ebx + esi + 0x806]
    mov dword [ebx + esi * 4 + 2045], 0xA87EA286
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 529
    mov ebx, 0x40360
    mov eax, [0x40364]
    add dword [0x40365], ebp
    mov [ebx + 5], ebp
    mov word [0x40367], 0x549D
    xor edx, ebp
    mov ecx, [0x40367]
    fst dword [ebx + esi + 0x2]
    movzx ax, byte [0x40366]
    fst dword [ebx + esi * 4 + -9]
    movsx edx, byte [ebx + esi + 0x3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 530
    mov ebx, 0x40330
    mov eax, [0x43338]
    mov [0x4333C], di
    adc ah, [0x43339]
    mov word [0x4333B], 0x9BA3
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 531
    mov ebx, 0x48320
    mov eax, [0x48320]
    mov ecx, [0x49B30]
    mov [ebx + esi + 0x5], bp
    inc ebp
    shl edi, 1
    adc ah, [0x4832E]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 532
    mov ebx, 0x40220
    mov eax, [0x4022C]
    mov ecx, [0x40230]
    mov byte [0x4022B], 0xDD
    mov [ebx + esi + 0x6], edi
    mov byte [ebx + 9], 0xEA
    movzx ecx, word [0x40227]
    movsx eax, byte [ebx + esi + 0x8]
    mov [0x40228], edi
    mov edx, [ebx + esi * 4 + -1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 533
    mov ebx, 0x480F0
    mov eax, [0x4B0F8]
    mov ecx, [0x4A100]
    mov byte [ebx + esi * 4 + 12288], 0x53
    mov [ebx + 12301], ebp
    sub ax, [ebx + 12303]
    movzx dx, byte [ebx + esi + 0x3007]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 534
    mov ebx, 0x48270
    mov word [ebx + esi * 4 + -12], 0xA002
    add dword [ebx + esi * 4 + -9], ebp
    mov word [ebx + esi * 4 + -12], 0x98BD
    shl edi, 1
    nop
    movzx edx, word [ebx + esi + 0x0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 535
    mov ebx, 0x48100
    add word [ebx + esi * 4 + 10235], di
    mov byte [ebx + 10247], 0x49
    add word [ebx + esi * 4 + 10238], di
    mov ecx, [ebx + esi + 0x805]
    mov [ebx + esi * 4 + 10235], ebp
    cmp dl, [ebx + 10247]
    setb al
    mov dx, [ebx + esi * 4 + 10233]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 536
    mov ebx, 0x40380
    mov eax, [0x47388]
    xor byte [ebx + 28679], 0xF8
    mov dword [ebx + 28674], 0xB30679D1
    add word [ebx + 28674], di
    mov cx, [ebx + 28676]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 537
    mov ebx, 0x483A0
    mov ecx, [0x483B0]
    mov [ebx + esi * 4 + -9], edi
    add word [ebx + 5], di
    fst dword [ebx + esi + 0x1]
    mov cx, [ebx + 4]
    movzx eax, byte [ebx + esi * 4 + -8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 538
    mov ebx, 0x40090
    mov eax, [0x44094]
    mov [0x4409A], di
    lea edi, [edi + eax]
    shl edi, 1
    mov ax, [ebx + esi + 0x3008]
    sub ax, [ebx + esi * 4 + 16387]
    xor byte [ebx + esi * 4 + 16387], 0x15
    movsx ecx, word [ebx + 16398]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 539
    mov ebx, 0x40070
    mov eax, [0x40078]
    mov [ebx + 10], bp
    mov byte [ebx + 10], 0x8A
    inc ebp
    lea edi, [edi + eax]
    mov ecx, [ebx + esi + 0x7]
    movzx edx, byte [ebx + esi + 0x6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 540
    mov ebx, 0x483A0
    add word [ebx + 5], di
    mov byte [ebx + esi * 4 + -1], 0x7A
    mov [0x483AA], bp
    movsx edx, byte [ebx + esi * 4 + -2]
    mov byte [0x483A6], 0xD0
    add edx, [ebx + esi * 4 + -4]
    cmp cl, [ebx + 6]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 541
    mov ebx, 0x48080
    mov eax, [0x48088]
    mov ecx, [0x48090]
    mov [0x48087], ebp
    mov dl, [ebx + esi + 0x9]
    fst dword [ebx + esi * 4 + -1]
    mov ecx, [ebx + esi * 4 + -4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 542
    mov ebx, 0x482E0
    fst dword [ebx + esi + 0x-3]
    mov [ebx + 2], di
    mov byte [ebx + esi + 0x-3], 0x47
    mov ah, [ebx + esi * 4 + -12]
    movzx cx, byte [ebx + 2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 543
    mov ebx, 0x48010
    xor byte [0x49810], 0xF6
    mov byte [ebx + 6144], 0x05
    mov [ebx + 6144], edi
    mov ah, [ebx + esi + 0x17FD]
    mov [ebx + 6146], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 544
    mov ebx, 0x48300
    mov eax, [0x4A30C]
    mov [ebx + 8199], bp
    add word [ebx + esi + 0x2000], di
    mov [ebx + 8200], bp
    mov ah, [ebx + esi + 0x2000]
    add word [ebx + esi + 0x2006], di
    movzx eax, byte [ebx + esi * 4 + 8188]
    mov al, [ebx + 8196]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 545
    mov ebx, 0x40030
    mov eax, [0x46030]
    mov [ebx + esi * 4 + 24569], di
    add eax, [0x46038]
    mov al, [ebx + esi * 4 + 24570]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 546
    mov ebx, 0x40210
    mov eax, [0x4721C]
    mov byte [0x47217], 0x77
    mov byte [ebx + esi * 4 + 28662], 0x6D
    mov dword [0x47214], 0xE7D5108F
    lea edi, [edi + eax]
    movzx ecx, word [ebx + 5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 547
    mov ebx, 0x48230
    mov eax, [0x48234]
    mov word [ebx + 5], 0xBE9E
    shl edi, 1
    inc ebp
    mov edx, [ebx + 2]
    mov [ebx + esi * 4 + -12], di
    mov ch, [0x48235]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 548
    mov ebx, 0x48380
    mov ecx, [0x48390]
    not byte [ebx + 2]
    fst dword [ebx + 2]
    mov byte [ebx + esi + 0x-3], 0x95
    adc cl, [ebx + 3]
    add edx, [ebx + esi + 0x0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 549
    mov ebx, 0x48250
    mov eax, [0x48254]
    mov [ebx + esi + 0x1], bp
    add dword [ebx + esi * 4 + -4], ebp
    inc ebp
    shl edi, 1
    mov ecx, [ebx + esi * 4 + -5]
    mov edx, [ebx + esi * 4 + -6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 550
    mov ebx, 0x48340
    mov eax, [0x48348]
    mov [ebx + esi * 4 + -12], ebp
    nop
    nop
    push dword [ebx + esi * 4 + -12]
    pop eax
    xor byte [ebx + 0], 0xE1
    mov ecx, [0x48343]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 551
    mov ebx, 0x482E0
    mov ecx, [0x48AF0]
    mov byte [ebx + esi * 4 + 14332], 0xEA
    movzx edx, byte [ebx + esi * 4 + 14329]
    movsx eax, byte [0x4BAE5]
    mov edx, [ebx + 14338]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 552
    mov ebx, 0x480C0
    mov eax, [0x480C8]
    mov byte [ebx + esi + 0x-3], 0x9A
    shl edi, 1
    shl edi, 1
    movsx edx, word [ebx + esi * 4 + -12]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 553
    mov ebx, 0x40330
    mov eax, [0x40330]
    mov [ebx + esi + 0x0], di
    add word [ebx + 3], di
    mov [ebx + esi * 4 + -8], bp
    mov eax, [ebx + esi * 4 + -11]
    mov dx, [ebx + esi + 0x0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 554
    mov ebx, 0x40180
    mov eax, [0x43188]
    mov ecx, [0x46190]
    add dword [ebx + esi * 4 + 12287], ebp
    add dword [0x43187], ebp
    inc ebp
    movsx ecx, byte [ebx + esi * 4 + 12285]
    mov ax, [0x4318D]
    mov ecx, [0x43187]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 555
    mov ebx, 0x481B0
    mov eax, [0x481B0]
    mov dword [ebx + 12], 0xFD73E63E
    mov [ebx + 9], di
    mov ecx, [ebx + esi + 0x6]
    mov [0x481BF], edi
    mov edx, [0x481B9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 556
    mov ebx, 0x402B0
    mov eax, [0x462B0]
    mov byte [ebx + 24581], 0xFD
    add word [ebx + 24583], di
    lea edi, [edi + eax]
    movsx edx, byte [0x462B7]
    mov edx, [ebx + esi + 0x6004]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 557
    mov ebx, 0x48170
    mov eax, [0x4817C]
    add dword [ebx + esi * 4 + -2], ebp
    mov [ebx + esi + 0xA], di
    inc ebp
    nop
    push dword [ebx + 13]
    pop eax
    mov word [ebx + esi * 4 + 2], 0xEEE6
    mov dl, [0x4817F]
    mov [0x4817C], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 558
    mov ebx, 0x402F0
    mov ecx, [0x40300]
    mov dword [ebx + esi * 4 + -5], 0xAA793BCE
    movsx ecx, byte [ebx + 6]
    mov word [ebx + esi + 0x2], 0x89FB
    movzx eax, word [ebx + 6]
    movzx edx, word [ebx + esi + 0x3]
    mov [ebx + esi + 0x5], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 559
    mov ebx, 0x48330
    mov eax, [0x48330]
    mov ecx, [0x48340]
    mov dword [0x48338], 0x7F09312F
    xor edx, ebp
    movzx edx, word [ebx + esi + 0x4]
    movsx edx, byte [ebx + esi + 0x3]
    mov byte [ebx + esi * 4 + -10], 0x06
    cmp ch, [ebx + esi + 0x3]
    setb al
    mov [ebx + esi * 4 + -8], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 560
    mov ebx, 0x401D0
    mov eax, [0x431D0]
    mov ecx, [0x441E0]
    not byte [ebx + esi * 4 + 12278]
    mov dword [ebx + 12290], 0x321258E9
    fst dword [ebx + esi + 0x2FFF]
    adc ch, [ebx + esi * 4 + 12282]
    fst dword [ebx + esi + 0x3003]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 561
    mov ebx, 0x401B0
    mov [ebx + esi + 0x5007], di
    mov [ebx + 20489], edi
    not byte [ebx + esi + 0x5007]
    xor edx, ebp
    lea edi, [edi + eax]
    movsx dx, byte [ebx + esi * 4 + 20477]
    adc dl, [ebx + esi + 0x5005]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 562
    mov ebx, 0x48200
    mov eax, [0x49A08]
    add dword [0x49A05], ebp
    not byte [ebx + esi * 4 + 6140]
    mov byte [ebx + esi + 0x1802], 0xB8
    lea edi, [edi + eax]
    mov ecx, [0x49A0A]
    movsx eax, byte [ebx + 6153]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 563
    mov ebx, 0x48080
    fst dword [0x4808B]
    mov word [0x4808B], 0xD737
    mov [ebx + esi * 4 + -3], ebp
    movsx eax, byte [0x4808A]
    movzx ecx, word [ebx + esi * 4 + -3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 564
    mov ebx, 0x40300
    mov eax, [0x40308]
    mov ecx, [0x40310]
    xor byte [0x40308], 0x39
    mov [ebx + 11], ebp
    mov [0x40305], ebp
    mov dx, [ebx + esi * 4 + -5]
    mov [ebx + 7], di
    movsx eax, byte [ebx + 6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 565
    mov ebx, 0x48010
    mov eax, [0x48018]
    mov byte [ebx + 8], 0xDB
    mov ecx, [ebx + esi * 4 + -2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 566
    mov ebx, 0x40300
    mov eax, [0x4030C]
    mov byte [ebx + esi + 0xA], 0x41
    not byte [ebx + esi + 0x6]
    nop
    xor edx, ebp
    movzx edx, word [ebx + 13]
    mov [ebx + 8], di
    movzx ecx, byte [0x4030C]
    mov byte [ebx + esi + 0x9], 0xB2
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 567
    mov ebx, 0x48340
    mov eax, [0x48340]
    mov byte [ebx + esi + 0x-3], 0xF3
    mov byte [0x48343], 0xCF
    mov [ebx + esi + 0x-1], edi
    mov ax, [ebx + esi * 4 + -12]
    add eax, [ebx + esi + 0x-3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 568
    mov ebx, 0x40080
    mov eax, [0x40084]
    mov byte [ebx + 0], 0x5D
    xor byte [0x40081], 0xBF
    mov [0x40080], ebp
    nop
    mov cl, [ebx + esi + 0x-3]
    fst dword [0x40080]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 569
    mov ebx, 0x481C0
    mov eax, [0x489C0]
    mov ecx, [0x4B9D0]
    mov byte [ebx + esi + 0x80A], 0x06
    mov dword [ebx + esi + 0x806], 0x93BD930B
    fst dword [ebx + esi * 4 + 2046]
    movsx eax, byte [ebx + esi + 0x804]
    mov ecx, [ebx + esi * 4 + 14331]
    xor byte [ebx + esi + 0x805], 0x8A
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 570
    mov ebx, 0x400F0
    mov eax, [0x400F4]
    xor byte [ebx + esi + 0x3], 0xE6
    mov [0x400F7], bp
    nop
    movzx eax, byte [ebx + esi * 4 + -4]
    mov [0x400F4], bp
    push dword [ebx + 8]
    pop eax
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 571
    mov ebx, 0x48040
    mov ecx, [0x4A050]
    xor byte [ebx + esi * 4 + 6133], 0x15
    adc dh, [ebx + esi * 4 + 6133]
    cmp ah, [0x4A045]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 572
    mov ebx, 0x48070
    mov [0x48078], edi
    fst dword [ebx + esi * 4 + -9]
    inc ebp
    nop
    push dword [ebx + esi + 0x4]
    pop ecx
    cmp al, [ebx + esi * 4 + -7]
    setb al
    mov [ebx + esi + 0x4], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 573
    mov ebx, 0x40060
    mov eax, [0x40064]
    mov ecx, [0x40070]
    mov dword [ebx + 0], 0xE0435B62
    mov [ebx + esi + 0x-3], ebp
    mov dl, [ebx + esi + 0x-3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 574
    mov ebx, 0x48100
    xor byte [0x4810B], 0xE8
    mov byte [ebx + esi * 4 + -4], 0x69
    fst dword [ebx + esi + 0xA]
    movzx ecx, word [ebx + esi * 4 + -4]
    mov eax, [ebx + esi + 0x9]
    sub ax, [0x4810D]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 575
    mov ebx, 0x401A0
    mov eax, [0x401A0]
    mov ecx, [0x451B0]
    mov [ebx + 8], di
    mov [0x401AB], edi
    adc dh, [0x401AA]
    add word [0x401AE], di
    mov dh, [0x451AA]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 576
    mov ebx, 0x481C0
    mov [ebx + esi * 4 + -4], edi
    add eax, [ebx + esi * 4 + -5]
    sub dx, [ebx + esi * 4 + -6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 577
    mov ebx, 0x48070
    mov eax, [0x49078]
    xor byte [ebx + esi + 0x1007], 0xA5
    movzx ecx, word [ebx + 4105]
    push dword [0x4907A]
    pop ecx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 578
    mov ebx, 0x483A0
    mov eax, [0x483AC]
    mov ecx, [0x4A3B0]
    mov byte [ebx + esi + 0xB], 0x17
    mov byte [0x483AF], 0xD5
    movzx dx, byte [ebx + esi + 0xC]
    adc al, [ebx + esi * 4 + 3]
    add edx, [ebx + esi + 0x8]
    mov [ebx + esi * 4 + 0], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 579
    mov ebx, 0x401C0
    add dword [ebx + esi * 4 + 28663], ebp
    cmp dh, [ebx + esi + 0x7002]
    setb al
    adc ch, [ebx + esi + 0x5006]
    mov eax, [ebx + 28680]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 580
    mov ebx, 0x40370
    mov ecx, [0x46380]
    xor byte [ebx + 28672], 0xA5
    not byte [ebx + esi + 0x6FFF]
    shl edi, 1
    movsx cx, byte [0x47375]
    adc cl, [ebx + esi * 4 + 24564]
    mov [ebx + 28675], di
    push dword [0x47375]
    pop edx
    xor byte [ebx + 28674], 0x45
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 581
    mov ebx, 0x48160
    mov eax, [0x48164]
    mov dword [ebx + esi + 0xA], 0x8EAAFFFE
    cmp dl, [ebx + 9]
    setb al
    movzx edx, word [ebx + esi * 4 + 2]
    mov byte [0x48169], 0x37
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 582
    mov ebx, 0x40360
    mov eax, [0x40360]
    mov ecx, [0x40370]
    mov [ebx + esi * 4 + -3], di
    mov byte [ebx + 10], 0x2F
    lea edi, [edi + eax]
    xor edx, ebp
    movsx edx, word [ebx + esi * 4 + 1]
    movzx ecx, byte [ebx + esi * 4 + 3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 583
    mov ebx, 0x480F0
    mov eax, [0x480F4]
    fst dword [ebx + esi * 4 + 0]
    movzx dx, byte [ebx + 11]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 584
    mov ebx, 0x402A0
    mov eax, [0x422A8]
    mov byte [ebx + 8196], 0x7E
    shl edi, 1
    cmp ah, [ebx + esi + 0x2002]
    setb al
    mov byte [ebx + esi + 0x1FFE], 0xC3
    mov edx, [ebx + 8192]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 585
    mov ebx, 0x40010
    mov eax, [0x4001C]
    add dword [ebx + esi * 4 + -2], ebp
    mov byte [0x40019], 0xD6
    mov [0x40019], edi
    movsx edx, byte [ebx + esi + 0x7]
    mov dl, [ebx + esi + 0x4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 586
    mov ebx, 0x401B0
    mov eax, [0x401B0]
    mov ecx, [0x401C0]
    add word [0x401B9], di
    add dword [ebx + esi + 0x5], ebp
    sub dx, [ebx + 6]
    movsx dx, byte [0x401B9]
    fst dword [0x401BA]
    movsx ecx, word [ebx + 6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 587
    mov ebx, 0x48330
    mov eax, [0x4833C]
    fst dword [ebx + esi * 4 + -4]
    lea edi, [edi + eax]
    inc ebp
    mov ax, [ebx + 8]
    fst dword [ebx + esi + 0x9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 588
    mov ebx, 0x40040
    mov ecx, [0x45050]
    mov [ebx + 12299], bp
    mov byte [0x43049], 0xA3
    mov byte [ebx + esi * 4 + 12286], 0xF1
    lea edi, [edi + eax]
    shl edi, 1
    movsx ax, byte [0x4304C]
    movsx edx, byte [ebx + 12295]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 589
    mov ebx, 0x48180
    mov eax, [0x48188]
    xor byte [ebx + 4], 0xBA
    xor edx, ebp
    cmp ch, [0x48183]
    setb al
    mov dx, [0x48181]
    add ecx, [ebx + esi * 4 + -10]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 590
    mov ebx, 0x402E0
    mov byte [ebx + esi + 0x6], 0xF0
    mov byte [ebx + esi * 4 + -1], 0x4A
    nop
    nop
    movsx ecx, byte [ebx + esi + 0x4]
    mov dword [ebx + 10], 0x9E78ACDC
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 591
    mov ebx, 0x40130
    mov eax, [0x4013C]
    fst dword [ebx + esi * 4 + -5]
    shl edi, 1
    lea edi, [edi + eax]
    mov cl, [ebx + 7]
    add eax, [ebx + esi * 4 + -5]
    fst dword [ebx + esi + 0x3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 592
    mov ebx, 0x40060
    mov eax, [0x4206C]
    mov ecx, [0x45070]
    add dword [ebx + esi + 0x2007], ebp
    mov byte [0x4206D], 0x47
    cmp al, [ebx + esi + 0x2009]
    setb al
    movsx eax, byte [ebx + esi + 0x2008]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 593
    mov ebx, 0x48080
    mov eax, [0x48088]
    mov ecx, [0x48090]
    mov byte [ebx + esi + 0x6], 0x43
    mov byte [ebx + esi * 4 + -8], 0x9D
    mov ecx, [ebx + 6]
    sub cx, [ebx + 5]
    mov [0x48083], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 594
    mov ebx, 0x40030
    mov eax, [0x42038]
    mov [0x4203B], di
    lea edi, [edi + eax]
    movsx dx, byte [ebx + esi + 0x2009]
    adc ah, [0x4203A]
    mov word [ebx + esi * 4 + 8188], 0xD317
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 595
    mov ebx, 0x482F0
    mov byte [ebx + esi + 0x5], 0xBF
    mov [ebx + 9], edi
    mov eax, [ebx + esi + 0x4]
    mov dx, [ebx + esi * 4 + -5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 596
    mov ebx, 0x40180
    mov eax, [0x46180]
    xor byte [ebx + esi * 4 + 24566], 0x2A
    mov byte [ebx + esi * 4 + 24566], 0xAF
    add dword [ebx + 24577], ebp
    inc ebp
    shl edi, 1
    movzx dx, byte [ebx + esi * 4 + 24570]
    movsx dx, byte [ebx + esi + 0x6001]
    mov dh, [ebx + esi + 0x6003]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 597
    mov ebx, 0x480A0
    mov eax, [0x488AC]
    fst dword [0x488A6]
    mov dword [ebx + 2051], 0xEF66A591
    mov byte [0x488A6], 0xAC
    mov eax, [ebx + 10240]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 598
    mov ebx, 0x40150
    mov eax, [0x4615C]
    mov [ebx + 24582], ebp
    not byte [0x46155]
    fst dword [ebx + esi * 4 + 24568]
    inc ebp
    inc ebp
    movsx edx, byte [0x46151]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 599
    mov ebx, 0x48190
    mov eax, [0x49990]
    mov ecx, [0x489A0]
    add dword [ebx + esi + 0x17FF], ebp
    nop
    mov dx, [ebx + esi * 4 + 6133]
    fst dword [ebx + esi + 0x1801]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 600
    mov ebx, 0x48290
    mov [ebx + esi * 4 + 0], edi
    not byte [ebx + esi + 0x5]
    mov dl, [0x4829A]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 601
    mov ebx, 0x48050
    mov eax, [0x48050]
    mov ecx, [0x48060]
    mov [0x4805E], di
    add word [0x4805F], di
    mov [ebx + esi + 0xC], di
    inc ebp
    movsx edx, byte [ebx + esi * 4 + -3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 602
    mov ebx, 0x48200
    mov byte [ebx + esi + 0x2807], 0x54
    mov [0x4AA0B], di
    mov [ebx + esi + 0x2803], edi
    movzx ecx, word [0x4AA06]
    add eax, [0x4AA06]
    adc dl, [ebx + 10249]
    add dword [0x4AA0B], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 603
    mov ebx, 0x40140
    mov eax, [0x4514C]
    mov ecx, [0x42150]
    mov word [ebx + esi + 0x5008], 0xBAF5
    mov byte [ebx + esi + 0x5004], 0x34
    movsx ecx, word [ebx + esi * 4 + 20477]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 604
    mov ebx, 0x40170
    not byte [0x40177]
    mov byte [ebx + esi + 0x6], 0x82
    xor edx, ebp
    nop
    mov dx, [0x40179]
    mov ecx, [0x40176]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 605
    mov ebx, 0x48170
    mov eax, [0x48178]
    fst dword [0x4817C]
    mov [ebx + 14], ebp
    movsx ecx, byte [0x4817E]
    movsx dx, byte [ebx + esi + 0x9]
    fst dword [ebx + esi * 4 + -1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 606
    mov ebx, 0x48070
    mov byte [0x49078], 0x94
    mov byte [0x49075], 0x76
    lea edi, [edi + eax]
    inc ebp
    sub ax, [ebx + 14343]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 607
    mov ebx, 0x48220
    add dword [0x49228], ebp
    mov [ebx + esi * 4 + 4089], ebp
    xor byte [0x49225], 0xF7
    mov al, [ebx + esi * 4 + 4092]
    fst dword [ebx + esi + 0x1005]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 608
    mov ebx, 0x40380
    mov eax, [0x40380]
    add word [ebx + esi * 4 + -10], di
    mov byte [ebx + 2], 0x43
    mov byte [ebx + esi * 4 + -12], 0x77
    lea edi, [edi + eax]
    mov eax, [ebx + esi + 0x0]
    movsx eax, byte [ebx + esi * 4 + -12]
    mov byte [ebx + esi + 0x2], 0x2D
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 609
    mov ebx, 0x40030
    mov eax, [0x4003C]
    mov ecx, [0x40040]
    mov [0x40037], ebp
    mov ch, [ebx + 7]
    movzx cx, byte [ebx + esi * 4 + -1]
    mov [0x40036], di
    adc al, [ebx + esi * 4 + -2]
    mov [ebx + 10], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 610
    mov ebx, 0x480C0
    mov eax, [0x480C0]
    mov byte [ebx + esi + 0x6], 0x62
    mov [ebx + 5], edi
    mov ecx, [0x480C4]
    mov eax, [0x480C7]
    mov byte [0x480C5], 0x51
    mov dx, [0x480C8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 611
    mov ebx, 0x40150
    mov [ebx + 8195], di
    shl edi, 1
    inc ebp
    movsx ecx, byte [0x42157]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 612
    mov ebx, 0x48080
    mov eax, [0x48088]
    mov [ebx + 9], bp
    not byte [ebx + esi + 0x5]
    mov [0x48085], edi
    movzx eax, word [0x48087]
    movsx eax, word [0x48083]
    movzx edx, word [ebx + esi * 4 + -7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 613
    mov ebx, 0x403A0
    mov eax, [0x403A4]
    mov byte [ebx + 7], 0x53
    mov [ebx + 10], bp
    lea edi, [edi + eax]
    inc ebp
    mov dx, [0x403A9]
    sub cx, [ebx + 11]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 614
    mov ebx, 0x402F0
    mov byte [ebx + esi + 0x2], 0xA1
    mov byte [0x402F1], 0xD8
    add word [ebx + 6], di
    sub cx, [ebx + esi * 4 + -12]
    add ecx, [ebx + esi * 4 + 24570]
    mov [ebx + 1], bp
    add edx, [0x402F5]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 615
    mov ebx, 0x481D0
    mov eax, [0x481DC]
    mov ecx, [0x481E0]
    mov [0x481D7], di
    mov byte [ebx + 6], 0x94
    mov [0x481D5], ebp
    inc ebp
    mov dh, [ebx + esi + 0x-1]
    mov cx, [0x481D5]
    movsx ecx, byte [ebx + 8]
    mov [ebx + 4], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 616
    mov ebx, 0x401E0
    mov [ebx + esi + 0x3006], edi
    fst dword [ebx + 12293]
    mov [ebx + esi + 0x3006], ebp
    nop
    sub dx, [ebx + esi + 0x3006]
    movzx ecx, word [ebx + 12294]
    mov ecx, [ebx + esi + 0x3003]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 617
    mov ebx, 0x481C0
    mov eax, [0x481CC]
    mov byte [ebx + esi + 0x5], 0xC2
    mov dword [ebx + esi * 4 + -6], 0x42084985
    mov [0x481C6], di
    lea edi, [edi + eax]
    cmp ah, [ebx + esi * 4 + 2039]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 618
    mov ebx, 0x40030
    mov eax, [0x4003C]
    mov ecx, [0x42040]
    mov byte [ebx + 7], 0xE1
    mov [0x40035], edi
    mov word [ebx + esi * 4 + -8], 0x03ED
    movzx dx, byte [ebx + esi + 0x1]
    movsx ecx, word [ebx + esi * 4 + -5]
    movsx ax, byte [ebx + 9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 619
    mov ebx, 0x401C0
    mov eax, [0x401CC]
    mov [ebx + esi + 0x8], bp
    add dword [ebx + esi * 4 + -3], ebp
    mov word [ebx + esi * 4 + 3], 0x4582
    lea edi, [edi + eax]
    movzx edx, word [ebx + esi * 4 + -1]
    mov cx, [ebx + esi * 4 + -1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 620
    mov ebx, 0x482C0
    mov ecx, [0x482D0]
    add word [ebx + 9], di
    nop
    movzx eax, byte [ebx + esi + 0x7]
    mov [0x482CE], ebp
    mov ecx, [ebx + esi + 0x9]
    add ecx, [ebx + esi + 0x8]
    mov byte [ebx + esi * 4 + -3], 0xFF
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 621
    mov ebx, 0x48140
    mov eax, [0x4994C]
    mov byte [ebx + esi * 4 + 6142], 0x5F
    mov word [ebx + esi * 4 + 6141], 0x78F2
    mov byte [ebx + 6155], 0xA1
    lea edi, [edi + eax]
    lea edi, [edi + eax]
    mov ecx, [ebx + esi + 0x1809]
    mov word [ebx + esi + 0x1806], 0xCE8E
    adc dh, [ebx + esi * 4 + 2044]
    xor byte [0x49948], 0x12
    mov dh, [ebx + 6151]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 622
    mov ebx, 0x401D0
    mov ecx, [0x411E0]
    mov [ebx + esi * 4 + 28665], bp
    mov [ebx + 28678], edi
    inc ebp
    shl edi, 1
    mov al, [ebx + 28680]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 623
    mov ebx, 0x400C0
    mov eax, [0x400C8]
    xor byte [ebx + esi * 4 + -12], 0x14
    mov [ebx + esi * 4 + -11], edi
    mov [ebx + 4], edi
    movsx ecx, word [0x400C0]
    mov cx, [ebx + esi + 0x-3]
    mov eax, [ebx + 2]
    mov byte [0x400C4], 0x02
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 624
    mov ebx, 0x48200
    mov eax, [0x48208]
    mov word [ebx + 7], 0x8AFB
    add word [ebx + esi * 4 + 0], di
    mov word [ebx + 13], 0x053C
    lea edi, [edi + eax]
    xor edx, ebp
    movsx edx, word [ebx + esi * 4 + -4]
    not byte [ebx + esi + 0xA]
    movsx ecx, byte [0x48208]
    mov byte [ebx + esi * 4 + 0], 0x48
    push dword [ebx + esi * 4 + -2]
    pop edx
    mov [0x4820A], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 625
    mov ebx, 0x40050
    mov eax, [0x45050]
    mov ecx, [0x46060]
    fst dword [ebx + esi + 0x5004]
    mov [0x45055], ebp
    xor byte [ebx + esi * 4 + 20477], 0x97
    mov dx, [ebx + esi * 4 + 20478]
    not byte [ebx + 20491]
    movsx ecx, word [ebx + esi + 0x5007]
    mov byte [ebx + esi * 4 + 20475], 0x76
    movsx eax, word [ebx + esi + 0x5006]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 626
    mov ebx, 0x400B0
    mov eax, [0x400BC]
    mov [0x400B4], di
    mov dword [ebx + esi + 0x0], 0x74E6605E
    xor byte [ebx + esi * 4 + -10], 0xF2
    mov cx, [ebx + esi + 0x-3]
    add dword [0x400B4], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 627
    mov ebx, 0x40330
    mov eax, [0x40338]
    xor byte [ebx + esi + 0x0], 0x5E
    mov eax, [ebx + esi * 4 + -12]
    sub dx, [0x40333]
    add dword [ebx + 2], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 628
    mov ebx, 0x48280
    mov eax, [0x48288]
    mov ecx, [0x48290]
    mov [ebx + esi * 4 + -10], di
    mov [ebx + esi + 0x-3], ebp
    mov byte [ebx + esi * 4 + -9], 0x7E
    movsx edx, byte [0x48280]
    mov cl, [ebx + esi * 4 + -9]
    movzx ax, byte [ebx + esi + 0x-3]
    mov [0x48284], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 629
    mov ebx, 0x400B0
    mov eax, [0x400B8]
    mov ecx, [0x400C0]
    mov byte [ebx + 3], 0xDF
    add dword [0x400B6], ebp
    add dword [ebx + esi + 0x0], ebp
    movzx cx, byte [ebx + esi * 4 + -9]
    add dword [ebx + esi * 4 + -10], ebp
    movzx edx, byte [ebx + esi + 0x-2]
    mov dword [ebx + esi + 0x3], 0xB4DA2774
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 630
    mov ebx, 0x40180
    mov eax, [0x4118C]
    mov ecx, [0x40190]
    mov dword [0x4118C], 0xE7BA0FBD
    add dword [ebx + esi + 0x100C], ebp
    movzx edx, word [ebx + 4110]
    movzx dx, byte [ebx + 4108]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 631
    mov ebx, 0x40150
    mov eax, [0x40154]
    mov [ebx + esi * 4 + -12], edi
    mov [0x40156], edi
    mov ecx, [0x40150]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 632
    mov ebx, 0x40010
    mov ecx, [0x40020]
    fst dword [ebx + 0]
    add dword [0x40014], ebp
    inc ebp
    lea edi, [edi + eax]
    mov cx, [0x40014]
    mov [0x40010], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 633
    mov ebx, 0x48310
    mov eax, [0x48314]
    mov byte [0x48314], 0x83
    add word [0x48310], di
    mov [ebx + esi * 4 + -9], di
    mov eax, [0x48312]
    mov byte [0x48313], 0x57
    mov dl, [ebx + esi + 0x-2]
    mov edx, [ebx + esi * 4 + -12]
    mov byte [ebx + esi + 0x0], 0xCB
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 634
    mov ebx, 0x48010
    mov eax, [0x4801C]
    mov [0x48018], ebp
    movsx ecx, byte [ebx + esi + 0x6]
    mov byte [ebx + 9], 0x2B
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 635
    mov ebx, 0x40100
    mov eax, [0x40104]
    mov ecx, [0x40110]
    mov [0x4010E], bp
    mov al, [ebx + 12]
    adc dh, [ebx + esi * 4 + 3]
    movsx ax, byte [ebx + esi * 4 + 2]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 636
    mov ebx, 0x48330
    mov ecx, [0x4A340]
    xor byte [0x49B3A], 0x5F
    add word [ebx + 6157], di
    mov byte [ebx + esi + 0x1809], 0xA4
    movsx ax, byte [ebx + esi + 0x180A]
    mov cx, [ebx + esi * 4 + 6143]
    add word [ebx + 6152], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 637
    mov ebx, 0x400F0
    mov eax, [0x400F0]
    mov ecx, [0x40100]
    mov byte [ebx + 4], 0xC2
    add word [ebx + esi * 4 + -8], di
    lea edi, [edi + eax]
    movsx cx, byte [ebx + 1]
    mov cl, [ebx + esi + 0x-2]
    fst dword [0x400F0]
    add edx, [ebx + esi * 4 + -7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 638
    mov ebx, 0x40120
    mov eax, [0x4012C]
    mov ecx, [0x40130]
    mov byte [ebx + esi * 4 + -9], 0x99
    movzx edx, byte [ebx + esi * 4 + -4]
    mov [ebx + 5], ebp
    push dword [ebx + esi + 0x0]
    pop ecx
    mov [ebx + esi + 0x0], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 639
    mov ebx, 0x40360
    mov word [ebx + 13], 0x167D
    mov byte [0x4036A], 0x7F
    mov dword [ebx + esi * 4 + 0], 0xFCF89E72
    shl edi, 1
    mov ax, [ebx + esi * 4 + -3]
    movsx edx, word [ebx + esi + 0x9]
    mov dl, [ebx + esi + 0x9]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 640
    mov ebx, 0x48310
    mov eax, [0x4AB10]
    mov ecx, [0x4B320]
    add word [ebx + 10241], di
    mov byte [ebx + esi * 4 + 10232], 0xF0
    mov byte [ebx + esi * 4 + 10230], 0x35
    shl edi, 1
    push dword [0x4AB10]
    pop edx
    mov byte [ebx + 10243], 0x62
    mov dh, [ebx + 10243]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 641
    mov ebx, 0x40070
    mov eax, [0x4007C]
    mov [ebx + esi * 4 + -7], ebp
    mov byte [0x40073], 0x9A
    mov [ebx + esi * 4 + -7], bp
    mov edx, [0x40075]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 642
    mov ebx, 0x483A0
    mov dword [ebx + esi * 4 + -1], 0x15EA0769
    fst dword [ebx + esi * 4 + -3]
    movzx ax, byte [ebx + esi + 0xC]
    mov byte [ebx + esi * 4 + -2], 0x88
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 643
    mov ebx, 0x40330
    xor byte [ebx + esi + 0x5FFD], 0xDB
    movzx ecx, word [ebx + esi * 4 + 24565]
    mov [ebx + 24576], bp
    mov dx, [ebx + esi + 0x5FFD]
    add edx, [ebx + esi + 0x5FFD]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 644
    mov ebx, 0x48140
    mov eax, [0x49948]
    mov ecx, [0x48150]
    mov [ebx + esi + 0x1806], bp
    mov [ebx + esi + 0x1805], ebp
    movzx ax, byte [ebx + esi * 4 + 6140]
    mov dl, [ebx + esi * 4 + 6139]
    add ecx, [ebx + esi + 0xA]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 645
    mov ebx, 0x40360
    mov eax, [0x40360]
    mov ecx, [0x40370]
    mov byte [0x4036A], 0x01
    fst dword [ebx + 6]
    mov [ebx + 7], bp
    mov eax, [ebx + esi * 4 + 0]
    mov ch, [ebx + esi + 0x5]
    mov byte [ebx + esi + 0x5], 0xCB
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 646
    mov ebx, 0x48180
    mov [0x48185], edi
    mov byte [ebx + 7], 0xFD
    mov byte [ebx + esi * 4 + -5], 0xBB
    mov dx, [ebx + esi + 0x2]
    movzx ecx, byte [ebx + esi * 4 + -4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 647
    mov ebx, 0x48370
    mov eax, [0x48374]
    not byte [ebx + esi + 0x2]
    mov [ebx + esi * 4 + -8], ebp
    nop
    mov eax, [ebx + esi * 4 + -7]
    movsx edx, word [ebx + 2]
    mov cl, [ebx + esi * 4 + -6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 648
    mov ebx, 0x482C0
    mov eax, [0x482C0]
    add dword [ebx + esi + 0x2], ebp
    movzx ax, byte [ebx + esi * 4 + -9]
    add dword [ebx + 7], ebp
    movsx ax, byte [0x482C9]
    mov [ebx + esi * 4 + -7], ebp
    push dword [0x482C5]
    pop eax
    mov [0x482C3], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 649
    mov ebx, 0x48370
    mov eax, [0x48378]
    mov dword [ebx + 4], 0xD25B7838
    mov [ebx + esi * 4 + -6], ebp
    mov eax, [ebx + esi * 4 + -7]
    mov dh, [ebx + esi + 0x6]
    cmp ch, [ebx + esi + 0x0]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 650
    mov ebx, 0x402F0
    mov eax, [0x452F0]
    add word [0x452F8], di
    fst dword [0x452FD]
    mov [ebx + 20491], ebp
    movsx edx, word [ebx + esi + 0x5006]
    add ecx, [ebx + 20488]
    mov cl, [ebx + esi + 0x6005]
    mov [ebx + esi * 4 + 20479], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 651
    mov ebx, 0x40170
    mov ecx, [0x40180]
    mov [ebx + esi * 4 + -1], ebp
    mov cx, [ebx + esi * 4 + 0]
    mov cl, [ebx + esi * 4 + -3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 652
    mov ebx, 0x40170
    mov eax, [0x42174]
    mov ecx, [0x44180]
    fst dword [ebx + esi * 4 + 8192]
    mov [ebx + esi * 4 + 8192], ebp
    xor edx, ebp
    xor edx, ebp
    add eax, [ebx + esi + 0x2007]
    mov [ebx + esi + 0x2008], ebp
    mov ecx, [ebx + 8201]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 653
    mov ebx, 0x40050
    mov eax, [0x40054]
    mov ecx, [0x40060]
    add dword [0x40054], ebp
    mov word [ebx + esi * 4 + -6], 0xB0E0
    not byte [ebx + esi * 4 + -6]
    movzx cx, byte [ebx + esi + 0x4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 654
    mov ebx, 0x48200
    mov eax, [0x4820C]
    mov dword [ebx + esi * 4 + -8], 0x7DBD846A
    mov [ebx + esi * 4 + -5], di
    add dword [ebx + 5], ebp
    movzx ecx, byte [0x48207]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 655
    mov ebx, 0x40060
    mov eax, [0x42068]
    mov [0x42069], di
    mov dword [ebx + esi + 0x2006], 0x5D44B970
    mov ah, [ebx + esi + 0x2000]
    mov byte [ebx + esi * 4 + 8183], 0xD5
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 656
    mov ebx, 0x480D0
    mov byte [ebx + 7], 0xEC
    movzx edx, byte [ebx + esi + 0x3]
    mov [ebx + esi + 0x1], ebp
    movzx dx, byte [0x480D4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 657
    mov ebx, 0x400C0
    mov eax, [0x420CC]
    mov ecx, [0x470D0]
    mov byte [ebx + esi + 0x2000], 0x2F
    mov [0x420C4], edi
    movzx cx, byte [ebx + esi + 0x7001]
    mov edx, [ebx + esi + 0x7004]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 658
    mov ebx, 0x40180
    mov ecx, [0x40190]
    mov word [0x4018B], 0x3760
    movzx eax, byte [ebx + 8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 659
    mov ebx, 0x40310
    mov ecx, [0x40320]
    mov dword [ebx + esi + 0x-3], 0x9FDAEB5D
    not byte [ebx + esi * 4 + -9]
    mov [0x40312], edi
    movsx edx, word [ebx + esi + 0x-2]
    fst dword [0x40310]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 660
    mov ebx, 0x40310
    mov eax, [0x40314]
    not byte [ebx + esi + 0x4]
    add dword [ebx + esi + 0x0], ebp
    mov dword [0x40315], 0x1F25DA17
    add edx, [ebx + esi * 4 + -6]
    sub cx, [ebx + 8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 661
    mov ebx, 0x48140
    mov eax, [0x48144]
    mov byte [ebx + esi * 4 + -9], 0x6B
    adc ch, [ebx + 3]
    mov dh, [ebx + 4]
    mov byte [ebx + 1], 0xCC
    movsx ax, byte [ebx + 0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 662
    mov ebx, 0x400A0
    mov eax, [0x400AC]
    mov [ebx + esi + 0x2], edi
    add word [ebx + 3], di
    xor byte [ebx + esi * 4 + -8], 0xE6
    movzx edx, byte [0x400A6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 663
    mov ebx, 0x40120
    mov eax, [0x40120]
    mov byte [ebx + esi + 0x3], 0x5D
    mov [ebx + esi + 0x3], edi
    mov [ebx + esi * 4 + -1], ebp
    mov ah, [0x40128]
    add dword [0x4012C], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 664
    mov ebx, 0x402C0
    mov eax, [0x402CC]
    mov ecx, [0x402D0]
    mov byte [0x402C3], 0x7E
    mov [0x402C2], di
    mov [ebx + esi * 4 + -9], edi
    movsx cx, byte [ebx + esi + 0x2]
    mov ecx, [ebx + esi + 0x-1]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 665
    mov ebx, 0x401F0
    mov eax, [0x421F4]
    mov [ebx + esi * 4 + 8184], bp
    mov [ebx + 8196], ebp
    mov [0x421F9], ebp
    inc ebp
    lea edi, [edi + eax]
    movsx dx, byte [ebx + esi + 0x2004]
    mov byte [ebx + esi * 4 + 8187], 0x28
    push dword [ebx + 8196]
    pop eax
    mov ch, [ebx + esi + 0x2006]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 666
    mov ebx, 0x40080
    mov eax, [0x41080]
    mov ecx, [0x47090]
    mov [ebx + esi * 4 + 4088], di
    lea edi, [edi + eax]
    mov dx, [0x41081]
    adc dl, [0x41085]
    push dword [0x41086]
    pop ecx
    mov dword [ebx + 4102], 0x26F1E199
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 667
    mov ebx, 0x40120
    mov eax, [0x4712C]
    add word [ebx + esi + 0x7001], di
    mov [ebx + esi + 0x7002], bp
    movzx ax, byte [ebx + 28674]
    add dword [ebx + 28677], ebp
    mov al, [ebx + esi * 4 + 4088]
    add word [ebx + 28673], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 668
    mov ebx, 0x480A0
    mov eax, [0x480A0]
    mov ecx, [0x480B0]
    add word [0x480A3], di
    mov cx, [ebx + esi * 4 + -11]
    adc cl, [0x480A6]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 669
    mov ebx, 0x480E0
    mov eax, [0x480EC]
    mov [ebx + esi * 4 + -9], bp
    xor edx, ebp
    movzx dx, byte [ebx + esi + 0x0]
    movzx edx, byte [ebx + 3]
    cmp ch, [ebx + esi * 4 + -6]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 670
    mov ebx, 0x48080
    mov ecx, [0x48090]
    mov byte [ebx + esi * 4 + -5], 0x1E
    movsx edx, byte [ebx + 10]
    add word [0x48086], di
    mov ah, [ebx + 7]
    not byte [ebx + 7]
    movsx edx, byte [ebx + 5]
    mov dword [ebx + 8], 0xC0D313E8
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 671
    mov ebx, 0x483B0
    mov eax, [0x483B8]
    mov [ebx + 12], bp
    mov byte [ebx + 7], 0x3B
    lea edi, [edi + eax]
    nop
    mov eax, [ebx + 13]
    xor byte [ebx + 7], 0x6E
    cmp ch, [ebx + esi * 4 + -1]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 672
    mov ebx, 0x400A0
    mov eax, [0x440AC]
    mov byte [ebx + esi * 4 + 16381], 0xAF
    xor byte [0x440AE], 0x90
    nop
    shl edi, 1
    movsx ecx, byte [ebx + 24590]
    mov word [ebx + esi * 4 + 16385], 0xF888
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 673
    mov ebx, 0x40250
    mov eax, [0x44254]
    mov ecx, [0x42260]
    fst dword [ebx + esi + 0x4009]
    mov byte [0x44258], 0xB2
    mov byte [ebx + esi + 0x4007], 0x1A
    inc ebp
    shl edi, 1
    movsx ecx, byte [ebx + esi + 0x2004]
    mov cl, [ebx + esi + 0x4007]
    movsx edx, byte [ebx + esi + 0x2007]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 674
    mov ebx, 0x40370
    mov byte [0x4037B], 0x7B
    xor byte [ebx + esi + 0x5], 0x6D
    mov [ebx + esi + 0x9], edi
    shl edi, 1
    add edx, [0x4037B]
    sub cx, [ebx + esi + 0x8]
    movzx dx, byte [0x40378]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 675
    mov ebx, 0x480F0
    mov eax, [0x4B8F0]
    mov [ebx + esi * 4 + 14329], di
    fst dword [ebx + esi * 4 + 14333]
    mov word [ebx + esi * 4 + 14329], 0x4E62
    mov ah, [ebx + 8200]
    mov byte [ebx + esi * 4 + 14328], 0x71
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 676
    mov ebx, 0x48190
    mov eax, [0x4999C]
    mov ecx, [0x491A0]
    xor byte [ebx + 6151], 0xA5
    mov dh, [ebx + esi + 0x1804]
    mov [ebx + esi * 4 + 6140], di
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 677
    mov ebx, 0x400F0
    mov eax, [0x400F0]
    xor byte [ebx + esi * 4 + -1], 0x55
    add word [ebx + 8], di
    inc ebp
    adc ah, [ebx + esi + 0x5]
    mov [ebx + esi * 4 + -5], edi
    mov cl, [ebx + 9]
    mov eax, [ebx + 11]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 678
    mov ebx, 0x40210
    mov eax, [0x40210]
    add dword [ebx + esi + 0x8], ebp
    mov ch, [ebx + esi + 0x8]
    fst dword [0x4021B]
    cmp ah, [ebx + esi * 4 + -5]
    setb al
    movzx cx, byte [ebx + 7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 679
    mov ebx, 0x400D0
    mov byte [ebx + 16390], 0x9A
    mov dword [ebx + 16395], 0x3DA2809
    mov ax, [ebx + 16390]
    mov dx, [0x440DC]
    not byte [ebx + esi * 4 + 16378]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 680
    mov ebx, 0x48170
    mov eax, [0x4817C]
    xor byte [ebx + esi * 4 + -11], 0x13
    lea edi, [edi + eax]
    cmp dl, [ebx + esi + 0x-2]
    setb al
    not byte [ebx + 0]
    adc dl, [ebx + 6]
    sub cx, [ebx + 4]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 681
    mov ebx, 0x40150
    mov eax, [0x44158]
    not byte [ebx + esi * 4 + 16384]
    adc al, [ebx + 16399]
    mov dh, [ebx + 16396]
    movzx cx, byte [0x4415D]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 682
    mov ebx, 0x481E0
    xor byte [0x481E0], 0xC8
    mov eax, [ebx + 0]
    add word [0x481E2], di
    sub ax, [0x481E0]
    mov [ebx + esi * 4 + -12], bp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 683
    mov ebx, 0x40170
    mov eax, [0x41178]
    mov ecx, [0x47180]
    mov byte [0x41177], 0x2C
    mov [ebx + esi + 0x1007], ebp
    add dword [0x4117B], ebp
    xor edx, ebp
    shl edi, 1
    mov ax, [0x4117C]
    mov [0x4117A], bp
    movzx dx, byte [ebx + 4106]
    not byte [0x4117C]
    mov edx, [ebx + esi * 4 + 4094]
    xor byte [ebx + esi * 4 + 4093], 0xF3
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 684
    mov ebx, 0x48250
    mov word [ebx + esi + 0x5], 0x1E18
    mov byte [ebx + esi * 4 + -6], 0x65
    mov [0x48252], di
    inc ebp
    movsx ecx, word [0x48256]
    add eax, [ebx + esi + 0x3]
    not byte [ebx + 4]
    movzx ecx, byte [ebx + 4]
    xor byte [ebx + 6], 0x7F
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 685
    mov ebx, 0x403A0
    mov ecx, [0x403B0]
    mov [ebx + esi + 0x9], ebp
    fst dword [ebx + esi * 4 + -4]
    xor edx, ebp
    lea edi, [edi + eax]
    mov cl, [0x403AA]
    movzx eax, word [0x403AD]
    fst dword [0x403AA]
    mov edx, [0x403A8]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 686
    mov ebx, 0x40320
    mov eax, [0x44324]
    mov ecx, [0x46330]
    not byte [ebx + esi * 4 + 16378]
    not byte [ebx + esi * 4 + 16384]
    mov edx, [0x4432A]
    not byte [ebx + esi + 0x4005]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 687
    mov ebx, 0x400A0
    mov eax, [0x470A8]
    mov [ebx + esi + 0x6FFE], di
    mov byte [ebx + esi + 0x6FFF], 0x53
    cmp cl, [0x470A3]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 688
    mov ebx, 0x483B0
    mov eax, [0x483B8]
    fst dword [0x483B5]
    cmp al, [ebx + esi + 0x-1]
    setb al
    sub cx, [0x483B0]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 689
    mov ebx, 0x400F0
    mov eax, [0x400FC]
    mov [ebx + esi + 0x2], ebp
    movsx dx, byte [ebx + esi + 0x-3]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 690
    mov ebx, 0x48090
    mov ecx, [0x490A0]
    mov [0x4B893], di
    mov [ebx + 14340], ebp
    lea edi, [edi + eax]
    xor edx, ebp
    movsx cx, byte [ebx + 14337]
    push dword [ebx + 14337]
    pop ecx
    movzx cx, byte [ebx + 14341]
    xor byte [ebx + esi + 0x3800], 0x4C
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 691
    mov ebx, 0x48170
    mov eax, [0x49170]
    mov ecx, [0x4A180]
    mov [ebx + esi * 4 + 4091], ebp
    push dword [ebx + esi * 4 + 4090]
    pop eax
    mov dword [ebx + esi * 4 + 4089], 0x4D6519B5
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 692
    mov ebx, 0x40350
    mov eax, [0x41354]
    mov [ebx + esi * 4 + 4088], bp
    mov byte [ebx + esi + 0x1001], 0x45
    mov cx, [ebx + 8193]
    xor byte [ebx + esi + 0xFFE], 0x31
    movzx eax, byte [ebx + 4097]
    movzx cx, byte [ebx + esi * 4 + 4090]
    mov [0x41354], edi
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 693
    mov ebx, 0x48140
    mov eax, [0x49144]
    mov ecx, [0x4A150]
    mov byte [ebx + 4096], 0x27
    xor byte [ebx + 4099], 0x6F
    movsx edx, word [0x49141]
    add edx, [ebx + 4096]
    not byte [ebx + 4097]
    add edx, [ebx + esi * 4 + 4086]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 694
    mov ebx, 0x40220
    mov byte [ebx + esi * 4 + 4097], 0xB0
    mov edx, [ebx + esi + 0x1005]
    mov ah, [ebx + esi * 4 + 20481]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 695
    mov ebx, 0x48350
    mov ecx, [0x49B60]
    not byte [0x4B351]
    nop
    nop
    movsx eax, word [ebx + 12291]
    movzx edx, word [ebx + esi * 4 + 12278]
    push dword [0x49B52]
    pop edx
    mov [ebx + esi + 0x2FFE], ebp
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 696
    mov ebx, 0x48110
    mov eax, [0x4811C]
    mov ecx, [0x48120]
    mov byte [ebx + esi * 4 + -5], 0x2F
    movsx eax, byte [ebx + 7]
    movzx ecx, byte [ebx + esi + 0x7]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 697
    mov ebx, 0x481A0
    mov eax, [0x4B9A4]
    mov ecx, [0x491B0]
    mov byte [0x4B9A8], 0xC6
    cmp dl, [ebx + esi + 0x3809]
    setb al
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 698
    mov ebx, 0x402C0
    mov [ebx + esi + 0x0], di
    movzx dx, byte [0x402C0]
    xor byte [ebx + esi * 4 + -12], 0xFA
    mov edx, [ebx + 2]
    push dword [ebx + esi + 0x-1]
    pop ecx
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    ; 699
    mov ebx, 0x40330
    mov [0x4033C], di
    fst dword [0x4033A]
    mov [ebx + 7], di
    lea edi, [edi + eax]
    nop
    movzx eax, word [ebx + 11]
    sub dx, [ebx + 13]
    lea eax, [eax + ecx * 2]
    xor eax, edx
    out DATA_PORT, eax
    dec dword [0x39F80]
    jnz near lagain

    mov al, 1
    out STATUS_PORT, al
    hlt
