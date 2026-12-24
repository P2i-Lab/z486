; p2i_rptflt1: random 32-bit and 16-bit code of level 3 whose pages keep vanishing, 1 of 3: IRETD to an outer level onto an absent page (rptflt: the
; processor stood still). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_dp: random level 3 code under demand paging (mkrand6.py ): seed 10, 110 blocks, at most 9 pages there
RCAP  equ 9
NGDT  equ 0x2C000
TSSB  equ 0x2E000
NIDT  equ 0x26F00                    ; vectors 0 to 1Fh at the end of a page, the others on the next one, which comes and goes
NLDT  equ 0x28000
KPHY  equ 0x2A000                    ; the constants (two pages)
PTV   equ 0x25000                    ; the value of each page's entry when it is there, 0 = not one of ours
RING  equ 0x24100
RIX   equ 0x24000
NPF   equ 0x24004
NTM   equ 0x24008
    jmp strict near xgo
hpf:
    pushad
    push ds
    push es
    mov cx, 0x10
    mov ds, cx
    mov es, cx
    mov ebx, cr2
    shr ebx, 12
    cmp ebx, 0x3FF
    ja strict near hpbad
    mov eax, [PTV + ebx * 4]
    test eax, eax
    jz strict near hpbad
    inc dword [NPF]
    test byte [esp + 40], 2          ; a write asks for all, a read of some pages gets them read-only first
    jnz .w
    test eax, 0x200
    jz .w
    and eax, ~2
.w: mov edx, [PTAB + ebx * 4]
    mov [PTAB + ebx * 4], eax
    mov ecx, ebx
    shl ecx, 12
    invlpg [ecx]
    test dl, 1
    jnz .x
    mov esi, [RIX]
    mov edx, [RING + esi * 4]
    mov [RING + esi * 4], ebx
    inc esi
    cmp esi, RCAP
    jb .k
    xor esi, esi
.k: mov [RIX], esi
    cmp edx, ebx
    je .x
    test edx, edx
    jz .x
    and dword [PTAB + edx * 4], ~1
    shl edx, 12
    invlpg [edx]
.x: pop es
    pop ds
    popad
    add esp, 4
    iretd
hpbad:
    pop es
    pop ds
    popad
    push dword 14
    jmp strict near hbad
%macro HB 2                          ; vector, 1 = with an error code
hb%1:
%if %2 = 0
    push dword 0
%endif
    push dword %1
    jmp strict near hbad
%endmacro
    HB 0, 0
    HB 5, 0
    HB 6, 0
    HB 7, 0
    HB 8, 1
    HB 10, 1
    HB 11, 1
    HB 12, 1
    HB 13, 1
    HB 16, 0
    HB 17, 1
hbad:                                ; vector, error code, EIP, CS, EFLAGS, ESP: the end
    mov cx, 0x10
    mov ds, cx
    mov eax, 0xFB000000
    or eax, [esp]
    out DATA_PORT, eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 8]
    out DATA_PORT, eax
    mov eax, cr2
    out DATA_PORT, eax
    mov eax, [esp + 20]
    out DATA_PORT, eax
    mov al, 0xF1
    out STATUS_PORT, al
    hlt
hdb:                                 ; the single step: all pages away
htm:                                 ; the random interrupt: all pages away
    pushad
    push ds
    push es
    mov cx, 0x10
    mov ds, cx
    mov es, cx
    inc dword [NTM]
    xor esi, esi
.l: mov edx, [RING + esi * 4]
    mov dword [RING + esi * 4], 0
    test edx, edx
    jz .n
    and dword [PTAB + edx * 4], ~1
.n: inc esi
    cmp esi, RCAP
    jb .l
    mov eax, cr3
    mov cr3, eax
    pop es
    pop ds
    popad
    iretd
h49:                                 ; the end of a block: a hash of the registers, of the flags that the word behind INT 49 names, of ESP and the segments
    push dword 0
    pushad
    push ds
    push es
    mov cx, 0x10
    mov ds, cx
    mov es, cx
    lea ebp, [esp + 8]
    xor edx, edx
    mov esi, ebp
    mov ecx, 8
.r: cmp ecx, 5
    je .s
    rol edx, 5
    add edx, [esi]
.s: add esi, 4
    dec ecx
    jnz .r
    mov ebx, [ebp + 36]
    test byte [ebp + 46], 2          ; VM
    jnz .v
    mov ax, [ebp + 40]
    mov es, ax
    movzx ecx, word [es:ebx]
    mov ax, 0x10
    mov es, ax
    mov ax, fs
    shl eax, 16
    mov ax, [ebp - 8]
    rol edx, 5
    add edx, eax
    mov ax, gs
    shl eax, 16
    mov ax, [ebp - 4]
    rol edx, 5
    add edx, eax
    jmp short .c
.v: movzx eax, word [ebp + 40]
    shl eax, 4
    movzx ecx, word [eax + ebx]
    movzx eax, word [ebp + 56]
    rol edx, 5
    add edx, eax
    movzx eax, word [ebp + 60]
    rol edx, 5
    add edx, eax
    movzx eax, word [ebp + 64]
    rol edx, 5
    add edx, eax
    movzx eax, word [ebp + 68]
    rol edx, 5
    add edx, eax
.c: add dword [ebp + 36], 2
    mov eax, ecx
    and eax, [ebp + 44]
    rol edx, 5
    add edx, eax
    rol edx, 5
    lar eax, [ebp + 52]              ; ESP; of a 16-bit stack (not in virtual-8086 mode) SP only
    mov ebx, [ebp + 48]
    test byte [ebp + 46], 2
    jnz .e
    test eax, 0x400000
    jnz .e
    movzx ebx, bx
.e: add edx, ebx
    movzx eax, word [ebp + 52]
    rol edx, 5
    add edx, eax
    movzx eax, word [ebp + 40]
    rol edx, 5
    add edx, eax
    mov eax, edx
    out DATA_PORT, eax
    pop es
    pop ds
    popad
    add esp, 4
    iretd
h48:                                 ; the end of the program: sixteen hashes of the data
    mov cx, 0x10
    mov ds, cx
    mov es, cx
    mov ss, cx
    mov esp, 0x38000
    mov esi, 0x40000
    mov ebx, 16
.b: xor edx, edx
    mov ecx, 0x100
.w: rol edx, 3
    add edx, [esi]
    add esi, 4
    dec ecx
    jnz .w
    mov eax, edx
    out DATA_PORT, eax
    dec ebx
    jnz .b
    jmp strict near xend
l3h:                                 ; level 3's own handler of INT 50 to 52, INT3, INTO
    iretd
l3i: push eax                        ; (nothing that uses ESP as an address: the stack may be a 16-bit one)
    push dword 0x12345678
    pop eax
    pop eax
    iretd
h0i: iretd                           ; level 0's, for V86 code
BITS 16
l3w: iretw                           ; of INT 53, through a 16-bit gate
BITS 32
    times ((0x1000 - 58 - ($ - $$)) & 0xFFF) nop
s0:
    mov edi, 0x144FF9
    mov ecx, 0x144FFB
    mov edx, 0x144FFA
    push edi
    pop ebx
    mov ecx, 0x151FF8
    mov ebx, [ds:ecx-53247]
    mov edx, [ds:ecx-12280]
    mov ecx, [ds:ecx+17239]
    mov ecx, [ds:edi-12312]
    mov edi, [ds:edi+124]
    movzx edi, byte [ds:0x143FFE]
    push edx
    pop edx
    ret
    times ((0x1000 - 3 - ($ - $$)) & 0xFFF) nop
s1:
    mov eax, 0x15B001
    mov ecx, 0x15B000
    mov edi, 0x15B010
    mov ebx, 0x14C014
    mov edi, 0x15B010
    mov ebx, [ds:eax-61441]
    mov eax, 0x15C226
    mov eax, [ds:eax-96562]
    mov eax, [ds:ecx-1]
    ret
    times ((0x1000 - 59 - ($ - $$)) & 0xFFF) nop
s2:
    mov edx, 0x14FFFF
    mov esi, 0x142B58
    mov eax, 0x142BDC
    mov esi, 0x149001
    mov edx, [ds:esi+24891]
    mov esi, 0x149FFD
    mov eax, [ds:esi-40957]
    mov esi, [ds:esi+65702]
    mov esi, [ds:0x141020]
    mov edi, [ds:0x142001]
    mov edi, [ds:0x140FF8]
    movzx edx, byte [ds:0x140008]
    mov eax, [ds:0x14B650]
    ret
    times ((0x1000 - 45 - ($ - $$)) & 0xFFF) nop
s3:
    mov esi, 0x156FF8
    mov ebx, 0x158001
    mov edi, 0x158001
    mov edi, 0x145FFD
    mov edi, [ds:esi+18424]
    mov ebx, 0x157F81
    mov edx, [ds:esi+12300]
    mov ebx, [ds:ebx+12]
    mov edi, [ds:esi+4406]
    ret
    times ((0x1000 - 28 - ($ - $$)) & 0xFFF) nop
s4:
    mov ebp, 0x14D000
    mov ecx, 0x15A7C0
    mov ebx, 0x15F76B
    movzx ebp, byte [ds:ebx-4116]
    mov ebp, [ds:ecx+20397]
    mov edx, [ds:ecx+124]
    push ebx
    pop ebx
    movzx ebp, byte [ds:ecx+0]
    push ecx
    pop ebp
    mov ebp, [ds:ecx-4]
    push ebx
    pop ecx
    movzx ecx, byte [ds:0x15D004]
    mov ebp, [ds:0x1498E5]
    movzx edx, byte [ds:0x142FF8]
    ret
    times ((0x1000 - 17 - ($ - $$)) & 0xFFF) nop
s5:
    mov edi, 0x147FF8
    mov ebp, 0x15D646
    mov ebx, 0x15685D
    movzx ebx, byte [ds:edi+61452]
    mov ebp, 0x15D6C2
    mov ecx, [ds:edi+44339]
    mov edi, [ds:ebp-42686]
    mov ecx, [ds:ebp-65234]
    movzx ebx, byte [ds:ebp-95930]
    movzx ebx, byte [ds:ebp+0]
    mov ecx, [ds:ebp-34494]
    mov ecx, [ds:ebp+0]
    ret
lstart:
BITS 32
b0:
    mov edi, 0x154FFC
    mov ebp, 0x148100
    mov ecx, 5
x1:
    xor [edi], eax
    add eax, [edi+4]
    fild dword [edi+1]
    fistp dword [ebp+8]
    add edi, 2
    add ebp, 2
    dec ecx
    jnz strict near x1
    push word [ecx+1371733]
    mov ecx, 0x7
    mov edx, 0
    div ecx
    mov edx, [ecx+1323005]
    mov esi, [edi+36854]
    rol dword [es:edi+ecx*8+8126], 20
    fld tword [edi-45062]
    xor ecx, -4096
    xor ax, [ds:ebp*4-3978271]
    mov esi, 0x15A004
    mov edi, 0x149004
    mov ecx, [esi+245788]
    std
    rep stosd
    cld
    int 49
    dw 0x8C5
    jmp strict near b1 + 0
    times 16 db 0xCC
b1:
    cmp [edi+69644], edi
    rol eax, 17
    inc ebx
    lea ax, [ecx+1390611]
    call strict near s3 + 0
    mov eax, 0x15707C
    btc dword [ebp+57077], 5
    add edi, -24
    pushfd
    popfd
    push edx
    pop edx
    fld qword [ebp+61206]
    enter 0, 0
    mov [eax-32888], ebp
    leave
    int 49
    dw 0x8D5
    push dword b2 + 0x0
    ret
    times 5 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b2:
    push ebp
    call strict near s5 + 0
    mov esi, 0xEF
    mov dword [eax-3114], 684023368
    mov eax, [ss:esi+1413585]
    dec eax
    mov edx, [esi+1646389]
    btr dword [ds:esi+1431127], 30
    add ebp, 2
    dec eax
    int 49
    dw 0x8D5
    jmp dword [ds:edx*2-1118004]
    times 10 db 0xCC
b3:
    push word 35
    mov ebx, 0x15F140
    mov bx, 0xCF
    mov fs, bx
    call strict near x2 + 65536
    jmp strict near x3
x2:
    xadd [es:ebp-40854], eax
    ret
x3:
    test [ds:esi*4+1432640], ecx
    lfs ax, [ebp+207208]
    int 49
    dw 0x8C5
    jmp dword 0x53:b4 + 0x0
    times 4 db 0xCC
b4:
    push dword 0x2F
    pop fs
    fld dword [fs:esi+10484]
    mov [ebx], ecx
    mov eax, [ss:ebp+64]
    mov esi, 0x159000
    mov edi, 0x150001
    mov ecx, 2
    std
    rep movsb
    cld
    push dword 0xCF
    pop gs
    mov [ds:edi*2-1376253], bl
    mov ebx, [ebx+edi*2-2752714]
    lfs di, [ebp+207213]
    mov esi, 0x150FFF
    mov edi, 0x158FFC
    mov ecx, 1
    es movsw
    int 49
    dw 0x8C5
    push dword b5 + 0x0
    ret
    times 11 db 0xCC
b5:
    mov [edi-65578], edi
    sub [esi-61441], dx
    mov esi, 0x158001
    mov edi, 0x157FFF
    mov ecx, [fs:esi+esi*4-5324752]
    cmpsw
    or dword [esi+esi*8-11272200], 97
    xadd [ss:1431236], esi
    mov esi, 0x15BFFF
    mov edi, 0x156FF8
    mov ecx, [edi+241730]
    repe cmpsd
    push esi
    mov edx, [ds:edx*8-9583996]
    pop esi
    jo strict near x4
    add esi, [ebp-1732]
x4:
    xor edx, [ebp]
    mov ebp, [fs:1474552]
    inc dword [es:1372192]
    int 49
    dw 0x8D5
    push dword 0xAB
    push dword b6
    retf
BITS 16
b6:
    mov esi, 0x157FF4
    mov edi, 0x152FFF
    mov ecx, 3
    a32 rep lodsd
    les cx, [edi+274498]
    fld tword [ecx+1351553]
    int 51
    add bp, -4096
    adc dx, [edi+edi*2-2748414]
    and word [ds:esi+32], 10122
    xor bx, 1
    mov ax, [edi+20483]
    lds si, [edi+249926]
    lea bp, [esi]
    int 49
    dw 0x8C5
    push word b7
    ret
b7:
    mov si, [ecx+1609803]
    xchg esi, [ecx+1366894]
    sub bp, [esp-151542]
    inc di
    mov bp, 0x3040
    mov ss, word [ds:edi*2-1138613]
    mov sp, 0x4101
    push cx
    mov si, [ss:di+4351]
    bt word [ds:ecx*8+1093648], 5
    int 49
    dw 0x1
    jmp strict near b8 + 0
    times ((((0x1000 - 35 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 35 - ($ - $$)) & 0xFFF) : 0) nop
b8:
    mov bx, 0xF
    mov fs, bx
    xchg ch, [ecx+1351683]
    add ecx, 0
    setns cl
    mov bx, 0xE
    push sp
    pop si
    mov bx, [es:edi+323663]
    inc word [edi+12296]
    lea esp, [esp+2]
    int 49
    dw 0x8D5
    jmp word 0xBB:b9
b9:
    jge strict near x5
    xchg ax, cx
    movsx si, byte [edi+14884]
    mov word [dword 1384142], 91
x5:
    add di, cx
    rcl eax, 5
    test al, ah
    push bp
    push cx
    call word 0xA3:x6
    jmp strict near x7
x6:
    mov bx, [dword 1433598]
    inc word [dword 1380348]
    cmp word [dword 1396523], 19133
    retf 4
x7:
    mov ecx, [dword 1638481]
    jg strict near x8
    inc word [ecx+65545]
    mov [ds:ecx*2-1220594], ax
x8:
    int 49
    dw 0x8D5
    jmp strict near b10 + 0
    times 11 db 0xCC
b10:
    sbb [gs:bp-4163], edi
    add si, 1
    mov byte [gs:bp+4025], 47
    push si
    adc di, 16384
    test al, ah
    inc ebx
    lds si, [ecx+327775]
    int 49
    dw 0x8D5
    push dword 0xB3
    push dword b11
    o32 retf
    times 12 db 0xCC
b11:
    rcr word [gs:bp+si+4031], 3
    mov eax, [ds:ecx*2-2372269]
    mov eax, [si-29402]
    movzx edi, word [gs:bp+32712]
    mov dword [ds:bp+si+1], 1200479267
    push word [ds:ecx*4-5242849]
    verr word [ecx-1036975]
    mov bx, 0xB
    stc
    not dword [bx+7387]
    int 49
    dw 0xD5
    push word b12
    ret
    times 14 db 0xCC
b12:
    mov dx, 0x3040
    lock cmpxchg [ds:bp+si+11434], bp
    mov [ecx-1293360], dx
    mov word [gs:bx+8173], -25
    bt word [bx+si-17188], 15
    mov cx, 0x3
    mov dx, 0
    div cx
    mov byte [ds:bp+si+125], 122
    fldcw word [ecx-1020600]
    int 49
    dw 0x0
    jmp word far [ecx-1012406]
    times 22 db 0xCC
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
b13:
    lea edx, [si-31503]
    mov bp, [ds:edx*8+26065]
    push di
    cmp ebp, esi
    adc edx, 1571765389
    cmp eax, ebx
    mov cx, 0xA0FE
    mov sp, cx
    push word 32621
    mov [ds:bp+si+23529], ah
    mov ecx, [es:dword 1712236]
    jnp short x9
    movsx edi, word [ds:bp-16273]
x9:
    int 49
    dw 0x8D5
    push word b14
    ret
    times 17 db 0xCC
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b14:
    mov sp, [ecx-1027917]
    push dword 36
    mov word [ds:ecx+ecx*8-11781360], 86
    add ax, [ds:bp+si-5150]
    sub ebx, 16384
    push edx
    mov edi, [bp+si+12282]
    lea cx, [word 23096]
    push word 0x5B
    pop fs
    sbb [gs:word 46111], dx
    xchg cx, [ds:ecx*2-2680713]
    int 49
    dw 0x8D5
    jmp strict near b15 + 0
    times 10 db 0xCC
b15:
    mov ax, [word 127]
    mov word [gs:bp+3841], -10
    rcr si, 3
    cmp bx, bp
    jg short x10
    cmp bp, ax
x10:
    sub word [fs:dword 1356824], -46
    mov gs, word [fs:dword 1654900]
    sbb word [gs:bp+13088], 522
    mov esi, 0xD37
    movzx edx, word [esi-32847]
    mov bp, [ds:bp+1]
    sub eax, -4
    int 49
    dw 0x8D5
    jmp dword 0x53:b16 + 0x0
    times 8 db 0xCC
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b16:
    btr dword [esi+8], 2
    push word [ds:esi*8-23669]
    neg byte [44553]
    bt dword [36072], 4
    mov [esi-25223], ah
    int 49
    dw 0x1
    cmp si, si
    js strict near b17 + 131072
    jns strict near b17 + 131072
    times 18 db 0xCC
    times ((((0x1000 - 46 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 46 - ($ - $$)) & 0xFFF) : 0) nop
b17:
    fild qword [esi+59377]
    call dword far [fs:esi+1651519]
    jmp strict near x12
BITS 16
x11:
    inc byte [gs:si+13144]
    bswap esi
    o32 retf
BITS 32
x12:
    mov esi, 0xFFFFDCEB
    mov edi, 0x15C001
    mov ecx, [fs:edi+229499]
    cmpsd
    mov eax, [esi+esi*2+17958]
    mov ebx, [edi-1382743]
    adc ebx, [esi+edi*8-11403308]
    not word [ds:ecx-9114]
    mov [fs:esi+1393427], esi
    jns short x13
    sar word [edi-1375021], 4
x13:
    mov ecx, 0xFFFFFFFE
    int 49
    dw 0xC5
    push dword b18 + 0x20000
    ret
b18:
    mov bx, [fs:ecx+1356692]
    test dword [fs:esi*8+1419415], 795574331
    and esi, 1564442712
    xor edi, [esi-1564451688]
    movzx esi, bl
    lgs bx, [ecx+298346]
    mov esi, 12
    bt dword [fs:1356630], esi
    imul eax, [ecx+esi*8-43910]
    int 49
    dw 0x801
    mov ebx, b19 + 0x20000
    jmp ebx
    times 21 db 0xCC
b19:
    mov ebp, 194
    bound ebp, [281964]
    mov ebp, [ecx-17175]
    sub ecx, -59
    push ecx
    push eax
    call strict near x14 + 65536
    jmp strict near x15
x14:
    dec dword [esi+28363]
    dec dword [ecx+12]
    mov edx, 0x14E000
    mov [ecx+edx*2-2749265], cx
    ret 8
x15:
    fldz
    cmp cl, [esi]
    bswap edi
    cwde
    xor edx, ebx
    push sp
    pop di
    fninit
    int 49
    dw 0x8C5
    jmp dword 0x53:b20 + 0x0
    times 10 db 0xCC
b20:
    fild word [15591]
    xor bp, cx
    pushaw
    popaw
    add [esi+64724], ecx
    jp strict near x16
    lock xadd [ecx-44], ecx
x16:
    jl short x17
    mov ebx, [esi]
x17:
    cmp ebx, [esi+55917]
    mov di, 0xB
    int 49
    dw 0x8D5
    jmp strict near b21 + 0
b21:
    sbb edi, ecx
    push ebp
    mov edx, x18 + 0x20000
    call edx
    jmp strict near x19
x18:
    or ebp, edi
    mov [esi+132], ch
    ret 4
x19:
    mov cx, [306550]
    cbw
    verw word [fs:esi*2+1638521]
    push sp
    pop dx
    mov ax, 0xB7
    mov gs, ax
    shl eax, 9
    int 49
    dw 0xC5
    mov esi, b22 + 0x0
    jmp esi
b22:
    fistp word [1731]
    fld qword [15592]
    movsx di, byte [72937]
    mov [4294921450], cx
    test ebx, 2
    sbb esi, edx
    or cx, 4
    int 49
    dw 0x8C5
    js strict near b23 + 65536
    jns strict near b23 + 65536
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b23:
    mov ebp, [310501]
    mov [1663], ebp
    adc esi, [ds:ebp*2-2755368]
    int 49
    dw 0x8D5
    mov edx, b24 + 0x30000
    jmp edx
b24:
    push dword 0x57
    pop gs
    mov esi, 0xFFFF9CE0
    mov edi, 0x155FFC
    mov ecx, 3
    rep stosw
    call strict near x20 + -131072
    jmp strict near x21
x20:
    xor ch, [fs:ebp+32768]
    mov [es:1477975], cl
    and ecx, 1
    mov esi, 0x144FF8
    ret
x21:
    mov bp, 0x5B
    mov ds, bp
    add sp, 20486
    mov eax, 0x14EFF9
    lea edx, [edi+3]
    push sp
    pop ax
    mov al, [ds:edi+15]
    fild dword [edi+edx*2-2801547]
    push ebp
    pop edx
    int 49
    dw 0x8D5
    jmp strict near b25 + -65536
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b25:
    add edx, [edx-61535]
    or bl, [esi+16]
    or edi, edx
    mov edx, 0x155FEA
    mov di, 0x7F
    lsl si, di
    int 49
    dw 0x8C5
    push dword 0x53
    push dword b26 + 0x20000
    retf
    times 8 db 0xCC
b26:
    jns strict near x22
    mov [ds:ebp*4-4129033], esi
    sub ebp, 4
x22:
    sbb ebp, -4096
    mov [es:edx*8-9740138], cl
    cmp word [edx], -7
    lea edx, [edx*4-4257027]
    lfs eax, [edx+edx*2-2379758]
    push word 0x5B
    o16 pop gs
    mov [edx+54621], edi
    adc edx, ecx
    lea edi, [eax+1322879]
    add bp, -4096
    lock xadd [edi-4], si
    int 49
    dw 0x8D5
    jmp strict near b27 + -131072
    times 6 db 0xCC
b27:
    mov dx, 0x4F
    mov fs, dx
    mov [ds:edi*4-3969017], ecx
    mov edx, edi
    pushad
    mov ecx, 2147483647
    popad
    mov esi, 0x143FFA
    mov edi, 0x162FFC
    mov ecx, [esi+315405]
    rep movsw
    shrd dword [edx+edx*4-5292012], esi, 18
    mov [edx+53398], edx
    fsub qword [gs:edx*2-1322943]
    mov [eax+1361630], eax
    mov ebx, 0x147DF1
    xlatb
    int 49
    dw 0xC5
    jmp dword [edi+196617]
b28:
    cmp si, 3
    sbb ebp, [ds:ecx*2+1322879]
    mov edi, 0x153FCD
    mov esi, 0x154FFF
    mov ecx, 17
x23:
    add [esi-4], eax
    add edi, 2
    add esi, 4
    dec ecx
    jnz strict near x23
    pushaw
    popaw
    jle short x24
    sub di, [ebx-20082]
x24:
    mov [1396806], edi
    int 49
    dw 0x8D4
    jmp dword [ds:edx*4-3649517]
    times 13 db 0xCC
b29:
    mov ebx, [ebx+527]
    into
    mov byte [esi-73793], 98
    push dword 0x3282
    popfd
    mov esi, 0x150FFF
    mov edi, 0x168FFF
    mov ecx, 100
    rep stosd
    imul edi, [ds:edx*2-1322991]
    lea ebx, [edx+49151]
    not ax
    int 49
    dw 0x801
    jmp strict near b30 + 131072
    times 3 db 0xCC
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b30:
    mov dword [gs:esi+1], 239871598
    fldcw word [ecx+1658899]
    mov [esi-57212], dx
    call strict near x25 + 0
    jmp strict near x26
x25:
    cmpxchg [ds:edx*4-3878909], dl
    neg byte [1362923]
    mov cl, 11
    ror bp, cl
    lar ebp, word [fs:ebx*2-2392039]
    ret
x26:
    fdiv dword [ebx-53214]
    or di, dx
    int 49
    dw 0x8C5
    mov ebp, b31 + 0x30000
    jmp ebp
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
b31:
    fld qword [ds:edx+115663]
    mov dword [1372158], 0x7
    xor edx, edx
    div dword [ds:ebx*4-4116474]
    push ebp
    pop edx
    les esi, [ds:ebx+278558]
    cmp eax, 20
    jns strict near x27
    sub eax, ebx
x27:
    add edi, [esi+57471]
    btr edi, 24
    cmp esi, esi
    jle short x28
    mov ecx, 0x147FD0
x28:
    pushaw
    popaw
    mov si, [ebx-64]
    int 49
    dw 0x8D5
    mov ebx, b32 + 0x10000
    jmp ebx
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b32:
    mov [1351680], cl
    mov eax, [ds:1326042]
    mov [1355774], ebx
    lds esi, [ds:1667107]
    adc eax, 57
    dec dword [esi+esi*4-5200067]
    int 49
    dw 0x8D5
    jmp strict near b33 + 131072
b33:
    mov si, 0x57
    verr si
    sub sp, -16388
    push dword [esi+130981]
    mov ecx, edx
    push edi
    push edx
    call strict near x29 + -131072
    jmp strict near x30
x29:
    mov [esi+131017], cl
    ret 8
x30:
    mov eax, [esi+405458]
    int 49
    dw 0x8D5
    jmp dword 0xBB:b34
    times ((((0x1000 - 43 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 43 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b34:
    inc cx
    cmc
    mov ecx, 6
    shr si, cl
    mov es, word [ecx+1724455]
    fmulp st1, st0
    jp short x31
    lea di, [dword 1380353]
x31:
    int 49
    dw 0xC5
    push dword 0x3253
    push dword 0x53
    push dword b35 + 0x30000
    iretd
    times 4 db 0xCC
BITS 32
b35:
    mov [ecx+1392631], ecx
    cmp dl, [ecx+1448737]
    mov eax, 0x14E001
    push edx
    push ebx
    call dword [eax+340014]
    jmp strict near x33
x32:
    mov eax, 0x15EADC
    mov cx, 0x7
    mov dx, 0
    div cx
    mov word [ds:ecx*8+1421288], 18692
    ret 8
x33:
    and eax, [ecx+1452009]
    sbb eax, [ecx+1392633]
    mov [ds:ecx*4+1478620], edi
    mul cx
    int 49
    dw 0x801
    push dword 0x53
    push dword b36 + 0x0
    retf
b36:
    mov [ecx+1396737], edx
    mov word [ecx+1490936], -45
    mov [ecx+ecx*4+1376222], ebx
    mov eax, [es:ecx+1464297]
    push eax
    push eax
    call dword far [es:ecx+1708076]
    jmp strict near x35
x34:
    mov eax, [1495032]
    retf 8
x35:
    int 49
    dw 0x801
    jmp strict near b37 + 65536
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b37:
    pushad
    mov edi, 65535
    popad
    or word [ecx+ecx*8+1503171], -9
    mov edi, 0x14F000
    btr ax, 7
    fstp qword [ecx+1413113]
    int 49
    dw 0x1
    jmp dword [ecx+1708082]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b38:
    cwd
    inc dx
    mov dword [ecx+ecx*8+1494688], 929894605
    fnstsw ax
    and ax, 0x38FF
    mov ecx, [ds:edi*4-4032528]
    rcr ch, 5
    lgs ecx, [edi+360510]
    jnz strict near x36
    mov cl, 1
    rol dh, cl
    mov cx, 0x3
    mov dx, 0
    div cx
x36:
    mov al, [edi+49152]
    int 49
    dw 0x0
b39:
    mov ecx, 0x154854
    mov bp, 0xD7F0
    add ebp, 0
    jns short x37
    mov ecx, [ecx]
x37:
    mov word [gs:1339400], 0xFFFF
    xor dx, dx
    div word [edi+32776]
    cmpxchg [edi+124912], cl
    mov sp, [edi+352324]
    pushfd
    popfd
    dec dword [ds:edi*4-4000749]
    fnclex
    push sp
    pop di
    shr di, 1
    btc dword [1384480], 15
    int 49
    dw 0x1
    mov edi, b40 + 0x20000
    jmp edi
    times 3 db 0xCC
b40:
    les esi, [1732680]
    push word 0x5B
    o16 pop ss
    mov esp, 0x178000
    and ebp, [esi+1437703]
    push edx
    mov edi, [esi+esi*4+1605623]
    pop eax
    mov bx, 0x57
    mov gs, bx
    xor word [esi+1491275], 73
    o32 fnsave [esi+1437696]
    o32 frstor [esi+1437696]
    mov edi, 0xEFD0
    mov ecx, 27
    mov eax, 0xFF
    rep stosd
    cbw
    mov esp, [edi+1662994]
    push eax
    pop ecx
    fldcw word [esi+1732689]
    mov cx, 1
    ror byte [edi+1331953], cl
    mov dx, [edi+1393641]
    int 49
    dw 0x8C5
    jmp dword 0xAB:b41
    times ((((0x1000 - 30 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 30 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b41:
    mov di, 0x4F
    mov es, di
    push dword [es:bx+di-12460]
    xadd [fs:bx+1942], bp
    sub ebp, edx
    int 49
    dw 0x8D5
    jmp word 0xBB:b42
b42:
    mov esp, [esi+1716307]
    push si
    mov si, [ss:edi+1564595]
    pop si
    into
    ror ah, 4
    push word 0x3F
    pop es
    mov esi, 0x160FFF
    mov edi, 0x16E000
    mov ecx, [esi+262233]
    a32 lodsd
    int 49
    dw 0xD5
    push dword 0x3A16
    push dword 0x63
    push dword b43 + 0x10000
    iretd
BITS 32
b43:
    call dword 0x53:x38 + 0x10000
    jmp strict near x39
x38:
    mov eax, [esi+32765]
    movsx ecx, word [esp-131069]
    sbb cx, [edi+8]
    retf
x39:
    cmp word [edi-86017], -53
    sar esi, 8
    call strict near x40 + -65536
    jmp strict near x41
x40:
    mov eax, 0x15EFF9
    mov [eax+57350], dh
    and [edi+2], edx
    dec word [edi+eax*2-2936822]
    ret
x41:
    jns strict near x42
    and si, [esp-208868]
x42:
    lea ebp, [edi-21958]
    int 49
    dw 0x8C5
    push dword b44 + 0x10000
    ret
b44:
    push esi
    push edi
    call strict near x43 + -65536
    jmp strict near x44
x43:
    cmp dword [edi-118788], -13
    mov [ds:ebp+21962], esi
    mov ecx, 0x15E084
    ret 8
x44:
    cmp dl, [edi+2]
    dec dword [edi+8]
    push esi
    call strict near x45 + 131072
    jmp strict near x46
x45:
    add ecx, 1
    xadd [es:ebp-4], bp
    test al, al
    ret 4
x46:
    mov [ecx+ecx*8-11502765], esi
    lea bp, [edi-36860]
    sub edx, [gs:eax-1445166]
    push word 0x47
    o16 pop fs
    sbb eax, -4
    push ebp
    push ebp
    call dword far [ecx+282583]
    jmp strict near x48
x47:
    shrd ebp, ebp, 4
    retf 8
x48:
    int 49
    dw 0xC5
    mov esi, b45 + 0x20000
    jmp esi
    times 17 db 0xCC
b45:
    push dword 0x3292
    popfd
    mov dword [edi+edi*4-6037496], 1504661717
    mov ecx, [fs:ecx-1380483]
    add edi, eax
    cmp word [esp-212992], 72
    mov si, 0x6000
    test esi, eax
    int 49
    dw 0x8C5
    push dword b46 + 0x20000
    ret
b46:
    mov gs, word [1716322]
    mov dword [1478664], 434036398
    lea cx, [1495040]
    mov [1397046], edi
    sub bl, [1396740]
    push dword 0x32C7
    popfd
    push dword 0x3A83
    popfd
    xor edx, edx
    cdq
    int 49
    dw 0x8C5
    jmp strict near b47 + 65536
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b47:
    mov si, [1485815]
    rcl dword [fs:114686], 18
    call strict near x49 + -131072
    jmp strict near x50
x49:
    mov dword [esp-184316], -107
    mov ecx, 0x146A15
    ret
x50:
    sbb edi, [ss:ecx+ecx*8-10627777]
    sets byte [es:ecx*8-9277609]
    int 49
    dw 0x8D5
    jmp strict near b48 + -65536
b48:
    test ax, -4
    mov esp, 0x156008
    push dword [ecx+83580]
    mov eax, [ecx+50664]
    mov ebx, [ecx+83206]
    fistp qword [ecx+112115]
    imul ebp, [ecx+62954], 89
    push ebx
    call strict near x51 + -65536
    jmp strict near x52
x51:
    adc dword [ecx+88597], 1253998600
    ret 4
x52:
    fild word [ecx+116201]
    js strict near x53
    sar edi, 1
    mov [es:ecx+42483], ebx
x53:
    int 49
    dw 0x8C5
    jmp dword [esp+241762]
    times 16 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b49:
    btr dword [ds:ecx*8-9204853], 12
    mov esi, 0x166FFE
    mov edi, 0x15C000
    mov ecx, 2
    std
    es rep movsw
    cld
    xchg ebx, edi
    cwd
    neg byte [1386480]
    verw word [1732714]
    mov edi, [ds:ecx+1732716]
    mov edx, x54 + 0x30000
    call edx
    jmp strict near x55
x54:
    mov edi, [ds:1505992]
    pop esi
    jmp esi
x55:
    add ecx, -4096
    btr dword [ecx+1409021], 12
    int 49
    dw 0x1
    push dword b50 + 0x30000
    ret
    times 8 db 0xCC
b50:
    mov esi, 0x16D001
    mov edi, 0x155000
    mov ecx, [fs:edi-1052561]
    rep lodsd
    lea dx, [edi+102401]
    mov esi, ebx
    movsx ebx, word [ds:edi*8-9777151]
    mov esi, 0x16E2D8
    mov edi, 0x165F27
    mov ecx, 0
    rep movsb
    inc dword [esi-20773]
    neg word [esi-33497]
    mov dword [edi+16], 0x188F47FF
    xor edx, edx
    div dword [edi+16]
    pushad
    mov ebp, 127
    popad
    push edi
    push esi
    call dword [esp+249981]
    jmp strict near x57
x56:
    or cx, [edi+33585]
    mov esi, 0x15CFF8
    movzx ebp, byte [ds:edi*2-1488338]
    test dl, dl
    ret 8
x57:
    push esi
    pop eax
    sbb edx, [eax]
    int 49
    dw 0x8D5
    jmp dword 0xB3:b51
BITS 16
b51:
    fldpi
    push word 0x3206
    popfw
    mov dx, [eax]
    mov di, 0xEF
    mov ss, di
    mov sp, 0xE002
    pop word [fs:eax-1331163]
    dec byte [fs:si+17093]
    cmp eax, [fs:di-28912]
    adc [fs:di+20236], di
    js short x58
    and di, si
x58:
    int 49
    dw 0x8C5
    jmp word [ds:esi*8-9719619]
b52:
    mov fs, word [esi+278665]
    fsub dword [ss:si+16424]
    lgs esi, [eax+303243]
    add ax, bp
    bswap edx
    mov [ss:si+12279], dh
    mov di, 0x5020
    int 49
    dw 0x8D5
    jmp strict near b53 + 0
b53:
    bswap ebx
    mov esi, 0xFF7
    mov edi, 0x151001
    mov ecx, 8
    a32 ss repe cmpsb
    mov si, [dword 1708169]
    and [ss:dword 36862], dl
    neg ebp
    add cx, bp
    jz strict near x59
    shr byte [dword 1398768], 1
    mov si, 0xC000
    and word [fs:si+32765], 87
x59:
    int 49
    dw 0x8C5
    jmp word far [dword 1732747]
b54:
    mov dword [ss:word 40961], 715733096
    js short x60
    or ebp, 87
x60:
    les cx, [dword 1716367]
    mov bx, 0xFFFF
    mov cx, bp
    cmpxchg [dword 1490943], dx
    mov [fs:bx+4031], esi
    int 49
    dw 0x8D5
    js strict near b55 + 0
    jns strict near b55 + 0
    times 7 db 0xCC
b55:
    mov edi, 0x159003
    xchg esp, edi
    push bp
    pop bp
    or ecx, [dword 1495037]
    mov ax, 0xA7
    verr ax
    push word 0x3287
    popfw
    fdiv st0, st1
    mov ax, [dword 1708179]
    rcl word [ss:bx+di+32766], 6
    mov [ss:bx+12287], bp
    movzx ecx, word [dword 1490940]
    int 49
    dw 0xD5
    jmp word 0xB3:b56
    times 14 db 0xCC
b56:
    imul eax, [dword 1490942], 123
    mov bp, 0x0
    lfs si, [dword 1724565]
    add ax, [fs:bp+si-13377]
    fild qword [dword 1384448]
    mov [dword 1409024], ax
    int 49
    dw 0x8D5
    jmp dword far [dword 1724569]
    times 23 db 0xCC
b57:
    mov dx, [dword 1708191]
    shl eax, 5
    or [dword 1409023], ax
    mov cl, 5
    rcr byte [dword 1406960], cl
    xor [fs:bx+si-254], bp
    jnz strict near x61
    movzx ecx, cx
    mov dword [ss:bx+si-254], -36
    mov bx, 337
    btc word [fs:bx-1298], bx
x61:
    cmp ax, bp
    jo strict near x62
    shld cx, di, 6
    rol dl, 1
x62:
    mov bx, 0xFFFF
    fld tword [ss:bx+di+8253]
    fst qword [dword 1392640]
    movzx eax, byte [fs:di+8196]
    int 49
    dw 0x8C5
    jmp word 0xA3:b58
    times 4 db 0xCC
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
b58:
    fstp dword [dword 1404920]
    mov [dword 1429504], eax
    or ebx, ebp
    mov si, [dword 1708196]
    neg word [dword 1392639]
    push word 0x87
    pop fs
    push si
    pop dx
    lfs ax, [dword 1716390]
    mov [dword 1409036], dl
    int 49
    dw 0x8D5
    jmp dword 0xAB:b59
b59:
    mov sp, [dword 1716394]
    push sp
    pop si
    mov ax, 0x8010
    jns strict near x63
    mov dx, [dword 1724588]
x63:
    cmp di, 4
    mov word [fs:si-8163], 29760
    shl word [es:dword 1318908], 1
    mov esi, 0x150FFE
    mov edi, 0x156FFE
    mov ecx, [edi+311474]
    a32 gs rep lodsw
    mov bp, 0xFF
    mov ss, bp
    mov esp, 0x7FE0
    inc word [edi-24702]
    int 49
    dw 0x8D5
    jmp word 0xA3:b60
    times 14 db 0xCC
b60:
    mov dl, [edi+16]
    push ax
    push ax
    mov ax, x64
    call ax
    jmp strict near x65
x64:
    adc bp, 2
    and word [esi+8], -35
    rcr dl, 5
    ret 4
x65:
    fld tword [ds:esi]
    mov bp, 0xE6F
    imul dx, [fs:bp-3566]
    int 49
    dw 0x801
    jmp strict near b61 + 0
    times 16 db 0xCC
b61:
    mov [fs:bp+12690], dh
    sbb cx, 16384
    mov word [dword 1380352], 7242
    dec si
    mov di, [edi+303286]
    or esi, 120
    mov ax, [dword 1724598]
    xchg di, si
    sbb bx, bx
    mov byte [esi+esi*4-5517052], -100
    int 49
    dw 0x8D5
    jmp strict near b62 + 0
b62:
    add bl, [esi+2]
    lea dx, [dword 2304]
    test bx, bp
    mov bx, 0x107B
    mov dl, [gs:esi]
    add di, -4096
    int 49
    dw 0x8D5
    jmp strict near b63 + 0
b63:
    call dword 0x53:x66 + 0x0
    jmp strict near x67
BITS 32
x66:
    lea esi, [esi*2-1379265]
    mov edx, [esi+esi*8-10680593]
    mov dx, [edi-57347]
    retf
BITS 16
x67:
    mov [edi-62654], ax
    or ax, bp
    fild word [fs:bp+si+13781]
    push dx
    call strict near x68
    jmp strict near x69
x68:
    movzx eax, word [fs:bx+si-11326]
    xor ax, si
    ret 2
x69:
    int 49
    dw 0x8C5
    jmp strict near b64 + 0
    times ((((0x1000 - 44 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 44 - ($ - $$)) & 0xFFF) : 0) nop
b64:
    not edi
    push sp
    pop cx
    test ecx, 16384
    call dword far [fs:esi-1051397]
    jmp strict near x71
BITS 32
x70:
    mov ecx, 0x140C01
    and esi, [1470462]
    retf
BITS 16
x71:
    bswap ebp
    mov bp, 0xFFFE
    int 49
    dw 0x8C5
    js strict near b65 + 0
    jns strict near b65 + 0
b65:
    pushad
    mov edx, 4294967294
    popad
    lss esp, [edi+3150021]
    pushaw
    popaw
    mov bl, [fs:bx+di+8068]
    mov [edi+2891775], si
    call strict near x72
    jmp strict near x73
x72:
    btc word [fs:di+32765], 3
    sbb ebx, [edi+2945056]
    mov bx, cx
    shrd bp, si, 9
    ret
x73:
    xadd [es:ecx+70659], ebp
    sub word [edi+2928461], 35
    neg word [dword 1490943]
    cwde
    mov ds, word [ecx+410826]
    jns strict near x74
    mov si, si
x74:
    int 49
    dw 0x8D5
    mov dx, b66
    jmp dx
    times 19 db 0xCC
b66:
    push word 0x5B
    pop ss
    mov esp, 0x17DFE0
    mov di, [fs:bx+di-3009]
    mov esi, 0xD022
    mov edi, 0x157FFC
    mov ecx, 9
    std
    a32 rep movsd
    cld
    xor [ecx+edi*4-5525348], ax
    mov [fs:bx-21524], bh
    push word 0x3A56
    popfw
    fidiv dword [bx+si-23583]
    int 49
    dw 0x8D5
    jmp dword far [edi+edi*2-3899070]
    times 10 db 0xCC
b67:
    add si, 4
    mov di, 0x77
    mov es, di
    jnc short x75
    mov cx, 0xFB
x75:
    push word 0x3253
    popfw
    add word [bx+di+29581], -77
    adc dh, cl
    mov [si+15358], bh
    int 49
    dw 0x8D5
    push dword 0x53
    push dword b68 + 0x20000
    o32 retf
BITS 32
b68:
    lea edi, [53251]
    or byte [ds:esi*2-12287], 40
    push esp
    pop ebp
    or ebx, -4096
    mov esi, 0xFFFF9CEB
    mov edi, 0xFFFFECD8
    mov ecx, 3
    es rep lodsd
    lea esp, [edi+1393452]
    push dword [ds:esi*8+277366]
    mov edx, 0x175020
    mov esp, edx
    push dword [ecx+124]
    sub ecx, -4096
    int 49
    dw 0x8D5
    jmp dword [edi+340984]
    times 16 db 0xCC
b69:
    mov ecx, 0x141F83
    cwde
    cmp [edx-1413147], esi
    push edx
    push edx
    call strict near x76 + 0
    jmp strict near x77
x76:
    mov esi, [ss:esi+1454865]
    ret 8
x77:
    mov esi, 0xFFC
    mov edi, 0xBCE8
    mov ecx, 1
    scasb
    fmulp st1, st0
    push word [ds:112682]
    pop word [edi+65240]
    test [ds:ecx*4+77813], eax
    int 49
    dw 0x8C5
    push dword 0xBB
    push dword b70
    retf
BITS 16
b70:
    mov bp, [esi+esi*2+340192]
    push dword 0x3AC6
    popfd
    mov [ds:bp+8], ebx
    mov esp, [esp+139453]
    push dword 0x3A13
    popfd
    cwd
    push esp
    pop edi
    mov ax, 0xD7
    mov es, ax
    mov bx, 0x3FF4
    mov di, 0xCFF9
    mov cx, 3
x78:
    movzx eax, byte [bx+1]
    shl dword [di], 1
    cmp [di], eax
    add bx, 1
    add di, 4
    dec cx
    jnz strict near x78
    int 49
    dw 0x8D4
    push dword 0x63
    push dword b71 + 0x30000
    o32 retf
BITS 32
b71:
    mov eax, [fs:ecx+86011]
    mov dword [ecx+61433], 547541937
    push dword [esi+64843]
    pop dword [ecx+16]
    push eax
    call strict near x79 + -131072
    jmp strict near x80
x79:
    mov esi, 0x14EB1A
    ret 4
x80:
    cmpxchg [fs:ecx+124], si
    mov bx, 0x0
    mov [ds:ecx*2+1], bh
    int 49
    dw 0x8D5
b72:
    call strict near x81 + 0
    jmp strict near x82
x81:
    test eax, 127
    and bx, 8125
    mov edx, 0x150ECA
    ret
x82:
    les esi, [edi-1224491]
    mov bp, 0x77
    lsl eax, ebp
    mov ss, word [edi-1216293]
    mov esp, 0x4001
    cbw
    rcr ax, 4
    mov [esi+2147483645], al
    jbe strict near x83
    mov ebp, [edx-1261260]
    and esi, edi
x83:
    adc esi, [edx-1288779]
    push edi
    push ecx
    call strict near x84 + 0
    jmp strict near x85
x84:
    shld ebx, ebx, 1
    ret 8
x85:
    mov ax, 2005
    bts word [edx-1268051], ax
    int 49
    dw 0x1
    jmp dword 0xBB:b73
    times 19 db 0xCC
BITS 16
b73:
    mov [di+12287], ax
    mov si, [ecx+352486]
    mov ah, 119
    sahf
    mov cx, [si-30247]
    mov cx, 0x7041
    int 49
    dw 0xD5
    jmp word [edi-1232669]
    times 10 db 0xCC
b74:
    mov bh, [di+28664]
    push si
    push si
    call word [edx-1043936]
    jmp strict near x87
x86:
    movsx ecx, word [word 28673]
    dec bx
    adc bx, [fs:di-24578]
    sbb byte [si-2], 99
    ret 4
x87:
    or ebp, edi
    push di
    mov ax, [di-8201]
    adc edx, -4
    int 49
    dw 0x8D5
    jmp word [edi-1208089]
b75:
    pushaw
    popaw
    mov si, 0x4FF5
    mov bx, 0xBFF5
    mov cx, 40
x88:
    xor [si+1], ax
    add si, -4
    add bx, 4
    dec cx
    jnz strict near x88
    lea dx, [bx+di-20653]
    bt word [ss:bx-8333], 13
    not word [bx-30710]
    lea cx, [edi*8-12365865]
    cmp eax, ebp
    ja short x89
    sar ax, 1
x89:
    or word [bx-4252], -125
    mov cx, [bx]
    mov ebx, [bx+si-32752]
    add [fs:di+16096], esi
    adc ebp, 1
    int 49
    dw 0x8D5
    jmp strict near b76 + 0
b76:
    mov bp, 0x8FE0
    xchg sp, bp
    push word [edi-1456462]
    pop word [fs:di+32595]
    cbw
    mov bp, 0xD010
    xchg sp, bp
    pop cx
    pop di
    call strict near x90
    jmp strict near x91
x90:
    cmp si, [dword 36704]
    adc [ds:bp], di
    bswap ecx
    mov ebx, 0xFFFFF9CD
    a32 xlatb
    pop di
    jmp di
x91:
    pop ax
    pop ax
    pop bp
    int 49
    dw 0x8D5
    jmp word [ds:ebx*2+355669]
    times 15 db 0xCC
b77:
    lds bx, [ds:ebx*8+365193]
    sub esi, 1
    call strict near x92
    jmp strict near x93
x92:
    movsx ecx, word [ss:bx+26986]
    mov cl, 1
    ror word [bx-17195], cl
    ret
x93:
    mov di, [ss:bx-4857]
    int 49
    dw 0x8D5
    jmp dword 0x63:b78 + 0x20000
    times 6 db 0xCC
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b78:
    test word [ebx+52442], 42
    mov esi, 0xB8E3
    mov edi, 0x15E084
    mov ecx, 33
    std
    rep movsd
    cld
    les esi, [es:esi*2+1564730]
    fld tword [esi+ebx*2+14986]
    lea esi, [4746]
    mov esi, 0x8FD0
    mov edi, 0x1291
    mov ecx, 0
    cmpsb
    and ebp, [es:edi+40960]
    lar ebx, word [es:edi*2+269932]
    mov ecx, 0x3
    mov edx, 0
    div ecx
    lea esp, [esp+8]
    int 49
    dw 0x0
    mov edi, b79 + 0x20000
    jmp edi
    times 15 db 0xCC
b79:
    dec cx
    mov [esi+esi*4-147268], esi
    lea edi, [36817]
    push edx
    push edx
    call strict near x94 + -65536
    jmp strict near x95
x94:
    mov edx, 0
    btr dword [fs:ecx+64271], edx
    adc ebx, 2
    mov si, [fs:esi+edx*4+299308]
    ret 8
x95:
    jge strict near x96
    mov edx, [es:ecx+45714]
    mov ecx, 6
    shl word [ds:ecx*8+8107], cl
x96:
    lss sp, [fs:esi+344374]
    db 0x66
    enter 4, 0
    db 0x66
    leave
    cmpxchg [esi+124], bh
    mov fs, word [fs:edi+291124]
    ror byte [ds:esi*2+20535], 6
    int 49
    dw 0xD5
    jmp dword 0x63:b80 + 0x30000
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b80:
    mov esi, 0xFFD0
    mov edi, 0xB292
    mov ecx, [es:esi+205772]
    repe cmpsb
    push sp
    pop di
    add ebx, 16384
    fadd qword [15500]
    movsx ebp, byte [8143]
    push word 0xDF
    o16 pop ss
    mov sp, 0x90FC
    sub ebp, -4
    mov cl, 1
    ror dword [61399], cl
    int 49
    dw 0x8D5
    push dword b81 + 0x30000
    ret
    times 20 db 0xCC
b81:
    fstp dword [65485]
    cmc
    mov bp, [61390]
    mov ebx, 0x15AFF8
    mov ebx, [es:ebx+ebx*4-7101774]
    setns byte [gs:1476592]
    mov cl, 1
    rol dx, cl
    cmp [16337], ebx
    mov cl, [gs:1464304]
    lgs bp, [es:271264]
    mul word [es:4294898354]
    int 49
    dw 0x801
    mov ebp, b82 + 0x20000
    jmp ebp
b82:
    btr word [es:21136], 2
    cmp ebp, eax
    jp strict near x97
    mov esi, 0x158FFC
    cwd
x97:
    adc ecx, -4096
    push ecx
    call strict near x98 + 65536
    jmp strict near x99
x98:
    or [45003], eax
    adc dx, [6079]
    mov cl, 1
    ror byte [gs:2734279434], cl
    add dword [fs:6041], 120
    ret 4
x99:
    mov dx, 0x8F
    mov es, dx
    jnp strict near x100
    mov eax, [gs:2734336238]
    stc
x100:
    lfs eax, [es:1650962]
    int 49
    dw 0x8D5
    jmp strict near b83 + 0
b83:
    push dword 0x3286
    popfd
    mov di, [gs:eax-1561964551]
    call dword 0x63:x101 + 0x10000
    jmp strict near x102
x101:
    lea ebx, [eax+71432]
    mov ebp, [ebx-1454123]
    retf
x102:
    call strict near x103 + -131072
    jmp strict near x104
x103:
    xor edx, [es:eax+22296]
    mov esi, [es:ebx-77815]
    mov ecx, 0x8001
    mov edx, 0
    div ecx
    mov ecx, [fs:ecx+1700119]
    ret
x104:
    mov eax, [ebx-1400876]
    push eax
    push edi
    mov ebx, x105 + 0x0
    call ebx
    jmp strict near x106
x105:
    dec ebx
    xor esi, [ecx-1335343]
    lea ebp, [ecx-1562025040]
    cmp dx, dx
    ret 8
x106:
    mul esi
    int 49
    dw 0x801
    mov esi, b84 + 0x10000
    jmp esi
    times 21 db 0xCC
b84:
    pushad
    mov ebx, 3601802573
    popad
    cmp ebx, 108
    jns strict near x107
    xor si, -4096
    dec dword [es:ebp+1562057800]
x107:
    mul dword [ecx-1347636]
    mov ecx, 0x152CE7
    fadd st0, st0
    mov dword [ecx+ebp*4+1946182696], 806980303
    dec dword [fs:ecx*4-4076448]
    mov ecx, 1
    shl dword [es:ebp+1562012751], cl
    int 49
    dw 0x8C5
b85:
    or ecx, [es:ecx+1409022]
    mov ebp, [16334]
    push eax
    mov eax, [gs:2734500073]
    pop ecx
    int 49
    dw 0x8C5
    jmp dword [gs:2734606861]
    times 13 db 0xCC
    times ((((0x1000 - 24 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 24 - ($ - $$)) & 0xFFF) : 0) nop
b86:
    call dword 0xBB:x108
    jmp strict near x109
BITS 16
x108:
    test ch, cl
    o32 retf
BITS 32
x109:
    or di, [9752]
    cwde
    mov [es:1404926], cx
    call dword [fs:1732898]
    jmp strict near x111
x110:
    inc dword [fs:1462272]
    ret
x111:
    mov ds, word [es:1642790]
    les cx, [356713]
    push edx
    pop edi
    mov ss, word [gs:2734623263]
    mov esp, 0xB120
    db 0x66
    enter 4, 0
    mov [118344], eax
    db 0x66
    leave
    lea di, [86076]
    and [110688], cx
    int 49
    dw 0x8C5
    push dword b87 + 0x0
    ret
    times 20 db 0xCC
b87:
    mov si, 0x9E82
    push dword [98365]
    sub ecx, 16384
    mov edx, 0x1E031
    mov esi, 0x11040
    mov ecx, 5
x112:
    xor [edx+4], eax
    push dword [edx+8]
    pop dword [esi-4]
    add edx, 12
    add esi, 16
    dec ecx
    jnz strict near x112
    test word [69900], 124
    add sp, [edx+209159]
    push ebx
    jno short x113
    neg word [edx-77870]
x113:
    mov bx, 0x1F
    mov fs, bx
    int 49
    dw 0x8D5
    jmp dword 0x53:b88 + 0x0
    times 4 db 0xCC
b88:
    mov ecx, [69775]
    push word 0xD7
    o16 pop ss
    mov sp, 0xB003
    pushfd
    popfd
    js strict near x114
    xchg esi, eax
    mov bp, 0x1830
    clc
x114:
    call strict near x115 + 196608
    jmp strict near x116
x115:
    mov ecx, 0x15DFAD
    ret
x116:
    mov cx, [ecx-1387856]
    mov esi, 0x14F769
    push dword 0x32D6
    popfd
    mov dword [edx-49197], 1921566718
    fld dword [esi+edx*2-1616954]
    add esi, edi
    int 49
    dw 0x8D5
    jmp dword [edx+217353]
    times 12 db 0xCC
b89:
    mov dx, [edx+edx*4-258213]
    shr dword [76961], 6
    mov [edx+13224], edi
    mov ebx, [edx+255209]
    and word [ebx-1259580], -44
    int 49
    dw 0x8C5
    js strict near b90 + -65536
    jns strict near b90 + -65536
    times ((((0x1000 - 25 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 25 - ($ - $$)) & 0xFFF) : 0) nop
b90:
    imul eax, [edx+12]
    call strict near x117 + -131072
    jmp strict near x118
x117:
    mov ecx, 1
    rcr eax, cl
    mov [fs:edx-1560700751], edi
    mov ecx, edi
    mov cx, 4
    rcr eax, cl
    ret
x118:
    mov esi, [edx+263407]
    add dword [edx-33609], 36
    test dword [ds:edx+edx*4-331682], 320186053
    mov esi, ebx
    xchg ecx, [edx+50090]
    mov sp, 0xB004
    popaw
    mov esi, 0x7030
    mov edi, 0xFFFFACD8
    mov ecx, [340363]
    repne cmpsd
    int 49
    dw 0x8D5
    jmp dword 0xAB:b91
BITS 16
b91:
    push word 0x77
    pop fs
    test byte [ss:word 36863], 113
    add dh, [ss:word 49152]
    mov bx, 0x2CE9
    mov esi, [dword 11505]
    or word [bx+17231], 31690
    mov si, 0xECE7
    mov di, 0x5CE9
    mov cx, 7
    es rep movsb
    add dx, [bx+si+3283]
    sub ebp, [bx+si+4881]
    int 49
    dw 0x8D5
    jmp strict near b92 + 0
b92:
    mov [es:bx+si+8127], bp
    mov di, 0xCECB
    jz strict near x119
    lea di, [di+9824]
    pushaw
    popaw
x119:
    mov ch, [dword 45119]
    mov byte [si+16395], 127
    mov fs, word [dword 356751]
    int 49
    dw 0x8D5
    jmp dword 0x53:b93 + 0x0
BITS 32
b93:
    mov byte [gs:2734298751], -62
    mov [fs:36816], dl
    shld dword [20536], ebp, 3
    mov [36408], edx
    shld eax, ebp, 4
    mov esi, 0x6CE4
    mov edi, 0x11CE6
    mov ecx, [esi+328878]
    std
    es movsd
    cld
    int 49
    dw 0xC5
    jmp strict near b94 + 131072
b94:
    cmp edx, ebx
    pushfd
    popfd
    mov dword [edi], -66
    cmc
    xor eax, [esi+56617]
    sub ebx, 4
    bswap edi
    shld esi, esi, 5
    mov [edi+501562241], si
    mov cl, [edi+edi*8+218408767]
    fnstcw word [ds:edi*8-283097025]
    inc esi
    int 49
    dw 0x8D5
    push dword b95 + 0x10000
    ret
b95:
    lea esi, [edi+501497666]
    mov ebx, [gs:esi-1560700735]
    push sp
    pop cx
    mov word [esi+edi*2+1003045682], 0x1
    xor dx, dx
    div word [edi+501580916]
    and di, [110664]
    inc dword [esi+1]
    xchg esi, [ds:esi+2]
    int 49
    dw 0x8D5
    push dword b96 + 0x30000
    ret
    times 10 db 0xCC
b96:
    mov [122943], bh
    imul esi, [57405], 63
    lea eax, [122952]
    mov bx, [eax+eax*8-983608]
    call strict near x120 + -131072
    jmp strict near x121
x120:
    sub edi, esi
    ret
x121:
    add byte [ss:eax-65584], 53
    pushaw
    popaw
    push ebp
    push ebp
    mov edx, x122 + 0x0
    call edx
    jmp strict near x123
x122:
    lea edx, [eax]
    mov ebx, 0x1F695
    xlatb
    adc [ebx+8], bx
    cmp ax, [ebx-5707]
    ret 8
x123:
    int 49
    dw 0x8D5
    jmp dword far [edx+225616]
    times 16 db 0xCC
BITS 16
b97:
    mov eax, 0xC024
    xchg esp, eax
    pushfd
    popfd
    mov sp, [edx+233817]
    mov si, 0xC03E
    mov di, 0x5E5B
    mov cx, [ebx+203534]
    rep movsw
    fldpi
    fsin
    fstp st0
    push sp
    pop cx
    mov cx, 2
    shl word [bx+si+16321], cl
    movsx edi, word [di-4]
    or ecx, [bx+14760]
    xor bp, [bx-13911]
    int 49
    dw 0x8C5
    jmp word 0xA3:b98
    times 13 db 0xCC
b98:
    mov ax, 0xC03F
    lgs ebx, [ds:edx*8-626840]
    mov dx, 0xD03F
    mov bp, [ebx-1107111]
    add ax, -128
    mov dx, [ebx-1107106]
    movsx bx, byte [bp-128]
    pushfd
    popfd
    push word 0x37
    pop es
    mov bx, 0xAF4
    xlatb
    int 49
    dw 0x8D5
    jmp strict near b99 + 0
b99:
    push di
    pop si
    push si
    push si
    call strict near x124
    jmp strict near x125
x124:
    add cx, [ss:bx+13745]
    dec dword [edx-80279]
    mov bx, 0x499F
    xlatb
    ret 4
x125:
    lea cx, [bp+8602]
    pop word [ds:bp+1]
    mov di, 0xE040
    cmp di, [edx+32413]
    o16 fnsave [bx-10611]
    mov esi, 0x14BF7F
    o16 frstor [bx+si+5902]
    mov di, 0x5555
    mov cx, 27
    mov eax, 0x0
    rep stosd
    lgs ecx, [es:esi-989342]
    xchg ah, [gs:bp-8963]
    int 49
    dw 0x8D5
    jmp dword far [ecx-998967]
    times ((((0x1000 - 24 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 24 - ($ - $$)) & 0xFFF) : 0) nop
b100:
    mov ax, 0xA830
    mov ebx, 0x157C5
    a32 xlatb
    mov di, [es:di+4006]
    bts word [ss:bx-20437], 15
    mov word [fs:word 65485], -41
    sub cx, [bx+26618]
    push sp
    pop cx
    mov sp, [ebx+268803]
    push sp
    pop ax
    int 49
    dw 0x8D5
    jmp word [esi-1011125]
    times 4 db 0xCC
b101:
    mov dx, 0xFFFF
    mov si, 0x4000
    mov di, 0xB568
    mov cx, 33
    gs cmpsd
    jg strict near x126
    sub si, -4096
    mov dword [gs:dword 55045], 81
x126:
    add cx, 4096
    neg word [ss:bx-14278]
    mov esi, 0x1104B
    mov edi, 0xC576
    mov ecx, [ebx+260615]
    std
    a32 rep lodsd
    cld
    mov [ss:si+16317], bp
    int 49
    dw 0x8D5
    push word b102
    ret
b102:
    push word 34
    mov si, 0xC000
    mov word [ebx-37451], 91
    lea bp, [bx+di-31997]
    inc dword [gs:dword 17717]
    int 49
    dw 0x8D5
    mov cx, b103
    jmp cx
    times 21 db 0xCC
b103:
    sbb [ss:word 59687], ch
    mov [ds:edi*4-95579], bh
    mov di, 0x8020
    jle strict near x127
    neg word [gs:si+6944]
x127:
    int 49
    dw 0x8D5
    jmp dword 0xB3:b104
    times 18 db 0xCC
b104:
    mov ecx, [bp+si+24514]
    cmp bx, 4
    mov ch, [ds:bp+si+16383]
    push si
    mov di, [ss:di+21151]
    pop cx
    pushfw
    popfw
    mov si, 0x8065
    mov di, 0x758D
    mov cx, 9
    std
    rep lodsd
    cld
    mov di, 0x8CEA
    and [ss:ebx-65588], edx
    push word 0xF7
    pop fs
    int 49
    dw 0x8C5
    jmp strict near b105 + 0
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b105:
    lea si, [edx-85950]
    dec word [gs:word 40962]
    inc word [ds:bp-4948]
    rol word [word 36073], 1
    adc ecx, edi
    mov edi, [ebx-59237]
    mov si, 0x603F
    mov di, 0x9030
    mov cx, 17
x128:
    mov [di+1], al
    fild word [si+8]
    fistp dword [di-4]
    add si, 8
    add di, 4
    dec cx
    jnz strict near x128
    int 49
    dw 0x8D4
    push word b106
    ret
    times 7 db 0xCC
b106:
    inc edi
    pushaw
    popaw
    mov esi, 0x17043
    mov edi, 0x17569
    mov ecx, 4
    a32 rep lodsd
    cmp ax, cx
    rcl di, 3
    cmp dx, dx
    jge short x129
    mov [ebx-59254], bp
x129:
    adc ax, dx
    int 49
    dw 0x8D5
    mov di, b107
    jmp di
    times 3 db 0xCC
b107:
    mov [ds:bp+si-16464], bx
    mov bh, [edx-85959]
    fld qword [gs:si+22429]
    fsubr qword [fs:word 32717]
    or si, [bp-7623]
    verr word [ecx+340432]
    ror word [ds:bp+28639], 1
    pushaw
    popaw
    mov cx, [ss:word 36864]
    mov cl, 1
    ror edi, cl
    fninit
    int 49
    dw 0x8C5
    jmp word 0xAB:b108
b108:
    mov [bp-4], ax
    jns strict near x130
    mov esi, [dword 332242]
    or dword [bp+si-6518], -40
    btc edi, 15
x130:
    les di, [edx+225752]
    mov [ss:di+19597], ecx
    inc word [bp+di-17392]
    mov [gs:bp+di-10375], dl
    int 49
    dw 0x8D5
    mov bp, b109
    jmp bp
    times 16 db 0xCC
b109:
    movsx eax, word [di-128]
    mov bx, 0x2038
    mov ebx, 0x203F
    mov edi, 0xC044
    mov ecx, 2
x131:
    mov [edi+8], al
    fild word [ebx+8]
    fistp dword [edi]
    add ebx, 1
    add edi, 4
    dec ecx
    jnz strict near x131
    mov [gs:ecx+16399], bp
    fild word [bx-28641]
    cmp bx, di
    sbb ebx, [gs:bx-68]
    cmpxchg [es:di-4160], bx
    lsl dx, word [edx+225756]
    or cl, ah
    push bp
    call strict near x132
    jmp strict near x133
x132:
    ror ebp, 1
    ret 2
x133:
    lea edi, [di-4290]
    imul bp, [di+27123]
    int 49
    dw 0x801
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x5D1A670F, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x151757, 0xFFFFF, 0xF3, 0xC
    DESC 0x13CA97, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x150D6E, 0xFFFFF, 0xF3, 0xC
    DESC 0x13F9F3, 0xFFFFF, 0xF2, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x14B318, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x13C97C, 0xFFFFF, 0xF2, 0xC
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
    DESC 0x140000, 0xFFFF, 0xF3, 0x0
    DESC 0x150000, 0xFFFF, 0xF2, 0x0
    DESC 0x16FF00, 0xFFFF, 0xF3, 0x0
    DESC 0x170010, 0xFFFF, 0xF3, 0x0
    DESC 0x148000, 0xFFFF, 0xF3, 0x0
    DESC 0x140031, 0xFFFF, 0xF3, 0x0
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
ktab:
    times 32 db 0
    dd 1
    dd 0x1537AE
    dd b3 + 0x20000
    dw 0x4020
    dw 0x47
    times 1 db 0
    dw 0x1
    dw 0x9F
    dd 0
    times 1 db 0
    dd 2
    times 3 db 0
    dw 0x8FFE
    dw 0x9F
    dw 0x8CC
    dw 0x5B
    dw 0x6BEC
    dw 0xDF
    dw 0x4101
    dw 0x1FFF
    dd 0x143FF8
    times 2 db 0
    dw 0xFFFF
    dw 0x77
    dd 0x8CE5
    times 2 db 0
    dw 0xFF
    dw 0x77F
    dw b13
    dw 0xAB
    dw 0xFF
    times 1 db 0
    dd 0x141CA6
    times 1 db 0
    dw 0x3100
    times 1 db 0
    dw 0xEF
    dd x11
    dw 0xBB
    dd 9
    dw 0x80
    dw 0x3F
    dd 100
    dd 199
    times 2 db 0
    dw 0x10
    times 1 db 0
    dw 0x47
    times 3946 db 0
    dd 0x150000
    dd 0x80
    dw 0x87
    dd 3
    dd b28 + 0x30000
    dd b29 + 0x10000
    dw 0xB7F
    times 3 db 0
    dw 0x1F
    times 2 db 0
    dd 0x14EF7E
    dw 0x47
    times 1 db 0
    dd 0x143C52
    dw 0x3F
    dd 0x14CC21
    dw 0x7F
    dd x32 + 0x0
    dd x34 + 0x10000
    dw 0x53
    dd b38 + 0x20000
    times 1 db 0
    dd 0x148000
    dw 0x87
    dw 0xD104
    dw 0xB7F
    dd 0x1
    dw 0xF7
    dd 0x146004
    dw 0xB7F
    dd 0x17E004
    dd 7
    dd x47 + 0x30000
    dw 0x53
    dw 0xEF
    times 2 db 0
    dd b49 + 0x30000
    dw 0xAF
    dd 0x155DB9
    times 2 db 0
    dd 100
    times 3 db 0
    dd x56 + 0x20000
    dw b52
    times 2 db 0
    dw 0x4F
    dd 0x2008
    dw 0x7F
    dw 0x4E3F
    dw b54
    dw 0xA3
    dw 0xF7F0
    dw 0x87
    dw 0x4001
    dw 0xFF
    dw 0xEF
    dd b57
    dw 0xAB
    dw 0x5008
    times 3 db 0
    dw 0x7F80
    dw 0x2
    dw 0x47
    dw 0x7FE0
    dw 0x2FFE
    times 2 db 0
    dd 1
    dw 0xBC1
    dw 0xF0AD
    dd 0x149EEE
    times 3 db 0
    dd x70 + 0x20000
    dw 0x53
    dd 0x17C001
    dw 0x5B
    dw 0x6F
    dd b67
    dw 0xBB
    dd b69 + 0x20000
    dw 0xBCF1
    dd 0x178FFC
    dd 0x7FFFFFFF
    dw 0x87
    dw 0xEF
    dd 0x4001
    dw 0x7001
    dw b74
    dw x86
    dw b75
    times 1 db 0
    dw b77
    dw 0xE2F9
    dw 0xF7
    dd 0x20FA
    dw 0x57
    dw 0x47
    dw 0x1FCB
    times 2 db 0
    dw 0x4FCF
    dw 0xF7
    dw 0xF7
    dd 8
    dw 0xFF
    dw 0x1F
    dd 0x1538F0
    dw 0x17
    dd 0x154000
    dd b86 + 0x20000
    times 2 db 0
    dd x110 + 0x0
    dw 0xB7
    times 1 db 0
    dw 0x5038
    dw 0x77
    times 1 db 0
    dw 0xDF
    dd 0xB120
    dw 0xBFE6
    dd b89 + 0x30000
    times 2 db 0
    dw 0x2C95
    dd 0x14D87D
    times 2 db 0
    dd 0x15B286
    times 3 db 0
    dd 7
    dw 0xF7
    times 1 db 0
    dd 0
    dw 0xF7F
    dd b97
    dw 0xB3
    times 3 db 0
    dw 0xFFC
    dw 0
    times 3 db 0
    dd 0x15F655
    dw 0x5B
    dw 0xBFBE
    times 3 db 0
    dw 0x40E1
    times 3 db 0
    dd 0x146FF8
    dw 0xEF
    times 3 db 0
    dd b100
    dw 0xAB
    times 1 db 0
    dw 0xD2C3
    dw b101
    dd 3
    dw 0xC7
    dd 0x5930
    times 1 db 0
    dw 0x53B2
    dw 0x4F
    dw 0x97
    align 4, db 0
xgo:
    mov esi, CODE_BASE + gdt
    mov edi, NGDT
    mov ecx, 20
    cld
    rep movsd
    mov ecx, 60
    xor eax, eax
    rep stosd
    mov dword [NGDT + 0x50], 65535
    mov dword [NGDT + 0x54], 13630224
    mov dword [NGDT + 0x58], 65535
    mov dword [NGDT + 0x5C], 13628160
    mov dword [NGDT + 0x60], 65535
    mov dword [NGDT + 0x64], 13630224
    mov dword [NGDT + 0x70], 0x00000067 | ((TSSB & 0xFFFF) << 16)
    mov dword [NGDT + 0x74], 0x00008900 | (TSSB >> 16)
    mov dword [NGDT + 0x80], 0x0000FFFF | ((NLDT & 0xFFFF) << 16)
    mov dword [NGDT + 0x84], 0x00008200 | (NLDT >> 16)
    mov dword [NGDT + 0xA0], 65535
    mov dword [NGDT + 0xA4], 64272
    mov dword [NGDT + 0xA8], 65535
    mov dword [NGDT + 0xAC], 64273
    mov dword [NGDT + 0xB0], 65535
    mov dword [NGDT + 0xB4], 64274
    mov dword [NGDT + 0xB8], 65535
    mov dword [NGDT + 0xBC], 64275
    mov word [0x24200], 0xBF
    mov dword [0x24202], NGDT
    lgdt [0x24200]
    mov edi, NIDT
    mov ecx, 0x90
    xor eax, eax
    rep stosd
    mov dword [NIDT + 0 * 8], 0x00080000 + hb0
    mov dword [NIDT + 0 * 8 + 4], 0x00008E00
    mov dword [NIDT + 5 * 8], 0x00080000 + hb5
    mov dword [NIDT + 5 * 8 + 4], 0x00008E00
    mov dword [NIDT + 6 * 8], 0x00080000 + hb6
    mov dword [NIDT + 6 * 8 + 4], 0x00008E00
    mov dword [NIDT + 7 * 8], 0x00080000 + hb7
    mov dword [NIDT + 7 * 8 + 4], 0x00008E00
    mov dword [NIDT + 8 * 8], 0x00080000 + hb8
    mov dword [NIDT + 8 * 8 + 4], 0x00008E00
    mov dword [NIDT + 10 * 8], 0x00080000 + hb10
    mov dword [NIDT + 10 * 8 + 4], 0x00008E00
    mov dword [NIDT + 11 * 8], 0x00080000 + hb11
    mov dword [NIDT + 11 * 8 + 4], 0x00008E00
    mov dword [NIDT + 12 * 8], 0x00080000 + hb12
    mov dword [NIDT + 12 * 8 + 4], 0x00008E00
    mov dword [NIDT + 13 * 8], 0x00080000 + hb13
    mov dword [NIDT + 13 * 8 + 4], 0x00008E00
    mov dword [NIDT + 14 * 8], 0x00080000 + hpf
    mov dword [NIDT + 14 * 8 + 4], 0x00008E00
    mov dword [NIDT + 16 * 8], 0x00080000 + hb16
    mov dword [NIDT + 16 * 8 + 4], 0x00008E00
    mov dword [NIDT + 17 * 8], 0x00080000 + hb17
    mov dword [NIDT + 17 * 8 + 4], 0x00008E00
    mov dword [NIDT + 1 * 8], 0x00080000 + hdb
    mov dword [NIDT + 1 * 8 + 4], 0x00008E00
    mov dword [NIDT + 32 * 8], 0x00080000 + htm
    mov dword [NIDT + 32 * 8 + 4], 0x00008E00
    mov dword [NIDT + 48 * 8], 0x00080000 + h48
    mov dword [NIDT + 48 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 49 * 8], 0x00080000 + h49
    mov dword [NIDT + 49 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 3 * 8], 0x530000 + ((l3i - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 3 * 8 + 4], 0x0000EE00 + ((l3i - $$ + 0x20000) & 0xFFFF0000)
    mov dword [NIDT + 4 * 8], 0x530000 + ((l3h - $$ + 0x30000) & 0xFFFF)
    mov dword [NIDT + 4 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x30000) & 0xFFFF0000)
    mov dword [NIDT + 50 * 8], 0x530000 + ((l3i - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 50 * 8 + 4], 0x0000EE00 + ((l3i - $$ + 0x0) & 0xFFFF0000)
    mov dword [NIDT + 51 * 8], 0x530000 + ((l3i - $$ + 0x10000) & 0xFFFF)
    mov dword [NIDT + 51 * 8 + 4], 0x0000EE00 + ((l3i - $$ + 0x10000) & 0xFFFF0000)
    mov dword [NIDT + 52 * 8], 0x530000 + ((l3i - $$ + 0x10000) & 0xFFFF)
    mov dword [NIDT + 52 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x10000) & 0xFFFF0000)
    mov dword [NIDT + 53 * 8], 0xBB0000 + ((l3w - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 53 * 8 + 4], 0x0000E600 + ((l3w - $$ + 0x0) & 0xFFFF0000)
    mov word [0x24208], 0x1FF
    mov dword [0x2420A], NIDT
    lidt [0x24208]
    mov edi, TSSB
    mov ecx, 26
    xor eax, eax
    rep stosd
    mov dword [TSSB + 4], 0x37000
    mov dword [TSSB + 8], 0x10
    mov dword [TSSB + 0x64], 0x00680000
    mov ax, 0x70
    ltr ax
    mov esi, CODE_BASE + ldtab
    mov edi, NLDT
    mov ecx, 64
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, KPHY
    mov ecx, 1128
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x2CD76E4E
.d: imul eax, eax, 0x41C64E6D
    add eax, 0x3039
    mov [edi], eax
    add edi, 4
    dec ecx
    jnz .d
    mov edi, 0x24000
    mov ecx, 0x80
    xor eax, eax
    rep stosd
    mov edi, PTV
    mov ecx, 0x400
    rep stosd
    mov edi, 0x100
x134:
    mov eax, edi
    sub eax, 0x100
    and eax, 0xF
    shl eax, 12
    add eax, 0x10005
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x140
    jb x134
    mov edi, 0x140
x135:
    mov eax, edi
    sub eax, 0x140
    and eax, 0x3
    shl eax, 12
    add eax, 0x40207
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x161
    jb x135
    mov edi, 0x16F
x136:
    mov eax, edi
    sub eax, 0x16F
    and eax, 0x0
    shl eax, 12
    add eax, 0x45007
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x170
    jb x136
    mov edi, 0x170
x137:
    mov eax, edi
    sub eax, 0x170
    and eax, 0x1
    shl eax, 12
    add eax, 0x44207
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x180
    jb x137
    mov edi, 0x190
x138:
    mov eax, edi
    sub eax, 0x190
    and eax, 0x1
    shl eax, 12
    add eax, 0x2A005
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x198
    jb x138
    mov edi, 0x27
x139:
    mov eax, edi
    sub eax, 0x27
    and eax, 0x0
    shl eax, 12
    add eax, 0x27005
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x28
    jb x139
    mov edi, 0x28
x140:
    mov eax, edi
    sub eax, 0x28
    and eax, 0x0
    shl eax, 12
    add eax, 0x28007
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x29
    jb x140
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0x5B
    push dword 0x178000
    push dword 0x3202
    push dword 0x53
    push dword lstart
    mov ax, 0x5B
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    xor eax, eax
    xor ecx, ecx
    xor edx, edx
    xor ebx, ebx
    xor esi, esi
    xor edi, edi
    xor ebp, ebp
    iretd
xend:
    mov eax, 0
    mov cr2, eax

    mov al, 1
    out STATUS_PORT, al
    hlt
