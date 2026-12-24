; p2i_rpg2: random virtual-8086 code whose pages keep vanishing, 2 of 21: every block's registers, flags and memory. The words demanded are a real
; Intel processor's (i5, /dev/kvm).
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 14, 110 blocks, at most 12 pages there
RCAP  equ 12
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
l3i: push eax
    mov eax, [ss:esp + 4]
    pop eax
    iretd
h0i: iretd                           ; level 0's, for V86 code
BITS 16
l3w: iretw                           ; of INT 53, through a 16-bit gate
BITS 32

lstart:
BITS 16
b0:
    cmp dx, 1
    sbb al, ch
    call word [fs:word 8257]
    jmp strict near x2
x1:
    mov si, [word 4593]
    mov ecx, 7
    rcl word [gs:word 32], cl
    mul byte [word 38120]
    add si, 1
    ret
x2:
    push bx
    mov [gs:ecx+ecx*4+16341], di
    int 49
    dw 0x8D5
    push word 0x3A06
    push word 0xA000
    push word b1
    iretw
b1:
    sbb byte [gs:word 12288], 103
    push word 0x32D7
    popfw
    push esp
    pop ecx
    push word 0x6FFC
    pop sp
    push bp
    pop bp
    fldz
    mov ax, 0xFD88
    movzx edi, word [es:word 23807]
    add di, 2
    int 49
    dw 0x8D5
    jmp strict near b2 + 0
b2:
    mov dx, 0x1D
    call word far [fs:word 69]
    jmp strict near x4
x3:
    sub cl, dl
    cmp si, bx
    bt dword [es:dword 36088], 24
    mov word [gs:esp-24570], 0x7
    xor dx, dx
    div word [gs:word 4094]
    retf
x4:
    mov ecx, [es:word 19712]
    mov word [gs:word 14898], 29970
    push esp
    pop ecx
    or ax, bp
    mov dx, 0xE4E8
    int 49
    dw 0x8C5
    push word 0x3216
    push word 0x8000
    push word b3
    iretw
    times 13 db 0xCC
b3:
    mov ax, 0x2
    mov [gs:word 8192], dx
    call word [fs:word 24649]
    jmp strict near x6
x5:
    sbb dx, si
    mov word [es:word 56574], 2929
    push dx
    pop si
    and byte [gs:dword 20478], 5
    ret
x6:
    int 51
    sar ah, 1
    lea di, [word 55280]
    lea ax, [di+26636]
    xor dh, dh
    mov di, 0xD3DA
    mov ds, di
    fld dword [di-12665]
    mov [gs:ecx-20480], edx
    fnsave [es:word 27888]
    frstor [es:ecx*8-201456]
    mov di, 0x6CF0
    mov cx, 27
    mov eax, 0x51C5855B
    rep stosd
    int 49
    dw 0x8C5
    jmp strict near b4 + 0
    times 23 db 0xCC
b4:
    jns short x7
    mov eax, 0xFFFFFFFF
x7:
    or di, [ecx+4700]
    mov dx, [es:word 23807]
    sbb si, [es:word 40193]
    add [gs:ecx*8+61432], bp
    mov si, 0x4A4B
    mov di, 0xAD00
    mov cx, [fs:di-19637]
    gs movsd
    mov di, [fs:ecx+24591]
    int 49
    dw 0x8D5
    jmp word [fs:si+5634]
b5:
    lea bp, [di-14930]
    cmpxchg [es:di+5498], dx
    or si, [word 19147]
    mov word [ds:ecx*8+18646], 0xCF8F
    xor dx, dx
    div word [di+132]
    inc si
    cmpxchg [es:word 48382], ah
    mov word [di-128], -116
    shl ah, 6
    push bp
    call strict near x8
    jmp strict near x9
x8:
    cmp word [word 19026], 8477
    mov [ds:bp+64], bp
    mov di, [es:bp+di+10893]
    rol dword [ds:bp+124], 2
    ret 2
x9:
    int 49
    dw 0xD5
    jmp strict near b6 + 0
    times 20 db 0xCC
b6:
    push bx
    call strict near x10
    jmp strict near x11
x10:
    dec ax
    mov bp, [fs:word 8275]
    mov [es:bp-29442], bl
    dec eax
    ret 2
x11:
    sub bp, [es:bp-31504]
    cmc
    jnz short x12
    cmp ebp, [gs:word 45048]
x12:
    push si
    mov ax, [ss:word 28666]
    pop ax
    lea di, [word 56578]
    mov fs, word [fs:word 16470]
    sub ecx, edx
    mov esi, 0x4240
    mov edi, 0x9CFF
    mov ecx, [fs:di+25433]
    a32 rep movsd
    bts dword [si+3], 21
    mov edx, [gs:si-612]
    int 49
    dw 0x1
    push word 0x3246
    push word 0xB000
    push word b7
    iretw
    times 6 db 0xCC
b7:
    mov bp, [es:dword 23808]
    add sp, [fs:di-23747]
    push dword 0x3287
    popfd
    mov [es:si+15121], bx
    int 53
    mov ax, [fs:si-514]
    mov di, [es:di-18006]
    mov sp, 0x4FE0
    push si
    mov di, [ss:ecx+20446]
    pop ax
    sub eax, ebp
    mov word [dword 2216], 7
    dec bp
    call word 0x9000:x13
    jmp strict near x14
x13:
    mov si, 0x3261
    retf
x14:
    int 49
    dw 0x8D5
    jc strict near b8 + 0
    jnc strict near b8 + 0
b8:
    mov [es:si-17765], ecx
    jz strict near x15
    mov byte [ecx+1075], 27
x15:
    sbb ax, [si+12]
    inc word [gs:di-16990]
    mov bx, 0x952D
    xlatb
    int 49
    dw 0x8D5
b9:
    enter 0, 0
    mov [gs:bx+29795], ecx
    leave
    call word 0xA000:x16
    jmp strict near x17
x16:
    and ecx, edx
    mov ax, [bx+si+31440]
    retf
x17:
    add [gs:di-28563], di
    fstp dword [bx+di-16980]
    neg bp
    dec si
    mov ebx, [fs:esi-4605]
    jge strict near x18
    movsx ebx, byte [bx+si-12893]
    mov word [di+12], 0x4AF
    xor dx, dx
    div word [si+4108]
x18:
    mov word [di+16392], 29872
    mov bp, [si+9340]
    and word [es:esi+43425], 19615
    int 49
    dw 0x8C5
    jmp word 0xA000:b10
    times 22 db 0xCC
b10:
    fldz
    push word 0x3A52
    popfw
    add cx, ax
    mov ax, [si+23572]
    add esi, [si+21192]
    jns strict near x19
    mov ax, 0x4268
    cmp ax, [es:di+10008]
    mov ebp, [di+132]
x19:
    int 49
    dw 0x8D5
    jmp strict near b11 + 0
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b11:
    adc [di+2], di
    add esi, 2
    mov [gs:di-14960], esi
    mov dx, 0x80
    mov [di-12286], cx
    mov [es:di+10910], dx
    int 49
    dw 0x8D5
    push word 0x3AC6
    push word 0x9000
    push word b12
    iretw
b12:
    xchg bx, dx
    push dword 73
    fistp dword [es:esp+36164]
    mov cx, 0x4262
    les ebx, [fs:bx+8167]
    mov bx, 0x4134
    xlatb
    mov dword [bx+300], 69577705
    js strict near x20
    cmp ecx, [ds:ebx*8-116548]
x20:
    pushaw
    popaw
    int 49
    dw 0x8D5
    jmp word 0xA000:b13
b13:
    mov bp, 0xDA91
    mov ds, bp
    add cx, 4
    and si, dx
    shl bl, 1
    shr dx, 1
    mov dh, [dword 17056]
    jno strict near x21
    mov bx, 0x2EA8
    xlatb
x21:
    inc word [ds:bp+di+9583]
    sbb [dword 16991], dh
    dec word [dword 17008]
    btc word [gs:bp-8865], 11
    int 49
    dw 0x1
    push word 0x8000
    push word b14
    retf
    times 15 db 0xCC
b14:
    mov bx, x22
    call bx
    jmp strict near x23
x22:
    mov [gs:bp-19757], cx
    test word [di+16], -63
    and [gs:bp-23177], bx
    pop dx
    jmp dx
x23:
    jg strict near x24
    mov [gs:dword 12296], dx
x24:
    sbb edi, [dword 16992]
    mov edi, 0x80
    lds di, [fs:di+8176]
    mov [edi+edi*4+27803], esi
    bt dword [di-1], 4
    call word far [fs:bp-31261]
    jmp strict near x26
x25:
    or ax, dx
    xchg eax, esi
    mov [word 4], di
    or [gs:bp-6802], cx
    retf
x26:
    push esi
    mov ecx, [es:bp-24601]
    int 49
    dw 0x8C5
    jmp strict near b15 + 0
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b15:
    mov dx, 0x5AFA
    push cx
    push dx
    call word far [fs:word 24696]
    jmp strict near x28
x27:
    lea ecx, [edi+55952]
    rcl dword [es:bp+di+18430], 1
    mov word [ds:bp-2612], 31573
    retf 4
x28:
    mov bx, 0x1
    sbb ax, 11
    inc word [edi+edi*4+8]
    mov si, 0x5
    mov bp, [word 55969]
    int 49
    dw 0x8D5
    jmp word 0xB000:b16
    times 18 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b16:
    pushad
    popad
    adc ebx, eax
    cmp bl, ch
    lock xadd [ecx-55946], ax
    fmul st0, st0
    mov [ecx+edi*4-15862], ax
    mov word [gs:di-20449], 123
    mov si, 0x4CA1
    mov di, 0xAA3
    mov cx, 33
    repne scasw
    mov bx, 0xB06E
    xlatb
    mov dx, 0xB06E
    mov bx, 0x1C90
    mov di, 0xC97
    mov cx, 3
x29:
    xor [bx-4], eax
    mov [di+4], al
    xor [bx-4], eax
    add bx, 4
    dec cx
    jnz strict near x29
    int 49
    dw 0x8D4
    mov si, b17
    jmp si
b17:
    mov cx, [fs:word 16509]
    fst dword [bx+di-7316]
    movsx cx, byte [word 3231]
    push esp
    pop edi
    shrd word [bx+di-7324], bx, 4
    mov fs, word [fs:bx+di-11253]
    test [word 62971], si
    mov [gs:bx+25440], bx
    int 49
    dw 0x8C5
    push word b18
    ret
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b18:
    xchg di, [gs:edi+edi*2-32648]
    call word far [fs:bx+998]
    jmp strict near x31
x30:
    sub ebp, 16384
    retf
x31:
    and [dword 31906], cl
    and [dword 31902], ch
    mov bx, [dword 7336]
    mov gs, word [fs:word 16518]
    ror bx, 1
    push word [word 7327]
    pop word [dword 22356]
    mov fs, word [fs:word 24712]
    int 49
    dw 0x8C5
    push word 0x32D7
    push word 0xA000
    push word b19
    iretw
    times 11 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b19:
    call word far [fs:word 138]
    jmp strict near x33
x32:
    and di, [gs:word 60142]
    lea di, [word 47852]
    test ax, bp
    retf
x33:
    call word far [fs:di+17826]
    jmp strict near x35
x34:
    mov word [dword 47976], 16221
    mov bx, 0x810D
    xlatb
    retf
x35:
    push dx
    mov bx, [es:word 31350]
    fistp word [bx+di+17816]
    movzx esi, word [di+28361]
    push word 0xBFFF
    pop gs
    movsx ebp, word [word 45174]
    or esi, -4
    cmc
    movzx ecx, word [bx+di-16057]
    int 49
    dw 0x8C5
    jmp strict near b20 + 0
    times 22 db 0xCC
b20:
    mov si, 0x1C9F
    mov di, 0xECA4
    mov cx, 8
x36:
    add ax, [si+4]
    mov word [di-4], 0x55
    add si, 4
    dec cx
    jnz strict near x36
    lds di, [fs:word 146]
    sar al, 1
    pushad
    popad
    sub bp, [bx-12397]
    rol si, 1
    mov ecx, 4
    shr si, cl
    int 49
    dw 0xC5
    push word b21
    ret
b21:
    fild qword [bx+27638]
    mov bx, 870
    bts word [ecx+16372], bx
    mov dx, [word 18416]
    test ax, ax
    xor si, dx
    mov si, [bx+23714]
    mov [gs:ecx+14185], bp
    int 49
    dw 0x8C5
    push word 0x8000
    push word b22
    retf
    times 15 db 0xCC
b22:
    mov bx, 0x3FBF
    xlatb
    push dword 52
    lgs cx, [fs:dword 24726]
    lgs ax, [fs:ecx*2-105862]
    add ebp, 16384
    sbb bp, bx
    mov bx, 0x7FFF
    mov si, 0xCFFC
    mov cx, 8
x37:
    fild word [bx-4]
    fistp dword [si+4]
    cmp [si+4], ax
    add bx, 12
    add si, 16
    dec cx
    jnz strict near x37
    int 49
    dw 0x8D4
    jmp word far [fs:ecx+24736]
b23:
    push word 0x3216
    popfw
    dec word [ecx+18564]
    mov dword [bx+si+32673], 15
    sbb si, bp
    lgs si, [fs:word 24740]
    call word 0x8000:x38
    jmp strict near x39
x38:
    mov esi, [fs:bx-16311]
    mov di, [si-20353]
    xor ebp, 4
    mov ax, 0x7FDF
    retf
x39:
    mov si, 0xD000
    mov ss, si
    mov sp, 0x8003
    push dword [ss:word 64879]
    pop dword [si-20321]
    mov ax, [bx+20387]
    mov esi, 0x805E
    mov ebx, [fs:bx-16307]
    mov word [bx-16494], 10638
    int 49
    dw 0x8C5
    jmp word 0x9000:b24
b24:
    ja strict near x40
    cmp dx, [ds:esi*2-45244]
    inc ax
x40:
    pop word [bx+963]
    sub eax, [bx-130]
    mov si, 0x6E70
    mov di, 0x125D
    mov cx, 100
    movsd
    call strict near x41
    jmp strict near x42
x41:
    mov ebp, [bx+si-28276]
    movsx eax, word [word 24580]
    ror ebx, 1
    push edx
    pop esi
    ret
x42:
    mov al, [di+4]
    mov [word 65445], dl
    int 49
    dw 0x8D5
    push word b25
    ret
    times 7 db 0xCC
b25:
    inc dword [di+16]
    pop bp
    cmp cx, [di+64]
    cbw
    mov ss, word [fs:word 8368]
    mov sp, 0xB003
    or eax, [ss:di+31815]
    push bx
    call strict near x43
    jmp strict near x44
x43:
    ror si, 1
    rcr di, 7
    mov eax, [ecx+36756]
    ret 2
x44:
    xor [ecx+61339], di
    fabs
    mov si, 0xDAA4
    lea bp, [si-31364]
    mov si, x45
    call si
    jmp strict near x46
x45:
    bt word [word 24672], 14
    sbb [ecx+24632], dl
    pop dx
    jmp dx
x46:
    int 49
    dw 0x8D5
    jmp word 0x8000:b26
    times 5 db 0xCC
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
b26:
    mov si, [bp+21354]
    imul ax
    push word [bp+18522]
    pop word [ds:bp+4062]
    mov dh, [ds:bp-12320]
    stc
    int 49
    dw 0x801
    jmp word 0xB000:b27
b27:
    mov si, 0x6000
    mov di, 0xAA0
    mov cx, [fs:ecx+4029]
    rep movsd
    fld qword [ds:bp+4819]
    cmp ax, ax
    mov cx, 6
    shl bp, cl
    or esi, esi
    mov word [di+12], 30468
    xchg bx, [di-4]
    or ax, [di+16]
    cbw
    push si
    mov bp, [ss:ecx+45051]
    pop cx
    int 49
    dw 0x8C5
    jmp word 0x8000:b28
    times 5 db 0xCC
    times ((((0x1000 - 44 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 44 - ($ - $$)) & 0xFFF) : 0) nop
b28:
    fild dword [di+12]
    push word 0xD5E4
    pop es
    and byte [di+30040], -103
    mov [ss:di-10248], dx
    xor ecx, [di]
    fdivr qword [di+8]
    sbb edi, [di-6868]
    imul cx, [gs:word 5359], 11859
    int 49
    dw 0x801
    jmp word [fs:word 20515]
b29:
    mov [es:word 4536], ebx
    push esp
    pop eax
    mov esi, [fs:eax-24540]
    sbb byte [esi-1], 107
    movsx ebx, bl
    mov [si], si
    movzx ebx, word [si+16383]
    mov ecx, 6
    shr dword [si+132], cl
    mov cx, 0x6011
    int 49
    dw 0xC5
    jmp strict near b30 + 0
    times 6 db 0xCC
b30:
    mov di, 0xC800
    mov ds, di
    enter 0, 0
    leave
    lea ax, [si+24575]
    mov di, di
    mov ebx, 0xD0A6CCDE
    call strict near x47
    jmp strict near x48
x47:
    mov ecx, [ecx-16]
    shr word [bx+si+13094], 1
    and si, [bx+si-3287]
    dec dword [di+1245]
    ret
x48:
    push si
    pop ax
    seta byte [ss:di-32756]
    mov ebp, [fs:word 4139]
    fild qword [ss:bx+di-1242]
    int 49
    dw 0x8D5
    push word b31
    ret
b31:
    fmul st0, st0
    sub di, 16384
    mov [bx-17631], edx
    lfs bp, [fs:bx-31919]
    mov si, 0x6001
    mov di, 0x41BF
    mov cx, 7
    rep lodsb
    mov ebx, 0x41BF
    mov esi, 0x1000
    mov edi, 0x21C3
    mov ecx, 0
    a32 rep stosd
    call strict near x49
    jmp strict near x50
x49:
    dec word [ds:esi*4+47839]
    lea dx, [si-28674]
    ret
x50:
    fild dword [word 25868]
    push si
    mov bx, x51
    call bx
    jmp strict near x52
x51:
    btr dword [ds:bp+si+4951], 8
    mov word [di-18246], 126
    movzx ecx, byte [ds:bp+4486]
    mov dword [di], 148053034
    ret 2
x52:
    rol edx, 6
    mov dx, 0xAE0A
    int 49
    dw 0x1
    jmp strict near b32 + 0
    times 14 db 0xCC
b32:
    stc
    lea ax, [esp+15731]
    mov byte [edi-4], 10
    mov ah, 102
    sahf
    mov si, 0xC003
    mov di, 0x7BF8
    mov cx, 0
    std
    scasd
    cld
    jno strict near x53
    mov esi, 0xF002
x53:
    int 49
    dw 0x8D5
    jmp word 0xA000:b33
b33:
    mov dx, cx
    mov [es:di-14899], bx
    mov [di], dx
    fld tword [di-11272]
    ja short x54
    mov cx, [fs:bp+12713]
x54:
    mov ebx, [ebp-32768]
    fninit
    int 49
    dw 0x8D5
    push word b34
    ret
    times 14 db 0xCC
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b34:
    mov si, 0x4FFF
    mov di, 0x61B8
    mov cx, 3
    rep movsd
    sbb di, bp
    mov [si-20871], bx
    mov ebx, [fs:si-16353]
    mov [bx+si-20495], cx
    sar word [ebp-20096], 2
    bswap ecx
    test dx, 16384
    int 49
    dw 0x8C5
    js strict near b35 + 0
    jns strict near b35 + 0
b35:
    push cx
    call strict near x55
    jmp strict near x56
x55:
    xchg ebx, [ds:bp+si-20103]
    xchg cx, [ds:bp+si-32387]
    inc cx
    ret 2
x56:
    mov cx, [ds:ebp*8-500821]
    lea esp, [esp-1]
    or dh, cl
    mov ax, 0xC7FF
    mov gs, ax
    mov sp, [fs:word 28720]
    enter 8, 0
    leave
    shrd bx, cx, 1
    push word 0xC531
    pop gs
    cmp byte [word 65164], 32
    cmp ah, [si-1]
    int 49
    dw 0x8D5
    jmp strict near b36 + 0
b36:
    lea ebx, [bp+si+24173]
    mov bx, 0x2000
    mov di, 0xAFF8
    mov cx, 40
x57:
    shl word [di+4], 1
    fild word [bx+1]
    fistp dword [di+4]
    add bx, 8
    add di, 4
    dec cx
    jnz strict near x57
    lfs ax, [fs:bp+4534]
    push dx
    push ax
    call strict near x58
    jmp strict near x59
x58:
    dec ax
    mov si, 0x6001
    mov si, [ss:si-29830]
    ret 4
x59:
    int 49
    dw 0x8D4
    push word b37
    ret
b37:
    push bp
    mov dx, [bx-28994]
    pop si
    shrd ax, bx, 4
    db 0x66
    enter 8, 0
    mov [word 36863], ebp
    db 0x66
    leave
    push ebx
    mov ebp, [ss:bx+di+24100]
    pop edi
    mov si, 0x9005
    mov di, 0x5D57
    mov cx, 1
    std
    rep lodsd
    cld
    ja strict near x60
    sub edi, 1265658146
x60:
    sbb [es:bp+si-8067], bp
    dec word [ebx]
    test word [bx+si-4848], 1948
    pushaw
    popaw
    xchg dx, [bx+28352]
    mov dh, [si-28221]
    int 49
    dw 0x8C5
    jmp word 0x9000:b38
    times 23 db 0xCC
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b38:
    and di, 16384
    fld tword [ds:ebp*4-25534]
    rol word [ds:bp-20796], 1
    push si
    pop ax
    mov bx, [gs:bx-1868]
    mov eax, [ds:ebp+3]
    int 49
    dw 0x8C5
    jmp word [fs:bp+20214]
    times 18 db 0xCC
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
b39:
    jge strict near x61
    dec si
    xor si, [ds:bp+si+28671]
    sar word [ds:bp-32764], 1
x61:
    lea si, [ebp-8424]
    push ebx
    mov edx, [si-20572]
    pop edi
    push esp
    pop edi
    sbb [bp+di+16068], cx
    mov [ds:bp+di+28352], bh
    mov si, 0xC000
    mov ss, si
    mov sp, 0xC006
    push word 2909
    jnz strict near x62
    mov dx, 0xFFFF
    mov [es:bp+12448], cx
x62:
    sbb eax, esi
    push bx
    mov bx, [si-32766]
    pop cx
    int 49
    dw 0x8D5
b40:
    fldz
    inc dword [ds:bp+si+28933]
    setz byte [es:bp+di+8319]
    lea dx, [di+20928]
    mov bx, 0x1024
    mov sp, bx
    push dword 0x3AD7
    popfd
    mov dx, 0xE004
    xor bp, [bp+di-16700]
    ja strict near x63
    mov edx, 0x1026
x63:
    int 49
    dw 0x8C5
    jmp strict near b41 + 0
    times 21 db 0xCC
    times ((((0x1000 - 45 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 45 - ($ - $$)) & 0xFFF) : 0) nop
b41:
    pop di
    pop ax
    pop cx
    pop bp
    pushad
    mov edx, 1
    popad
    fsub dword [si+20648]
    mov sp, 0x5000
    pushaw
    popaw
    mov si, 0x5001
    mov di, 0x61BF
    mov cx, 3
    rep stosb
    mov bp, 0xC400
    mov es, bp
    jns short x64
    inc esi
x64:
    lfs ax, [fs:bx+di-430]
    push word [gs:bx+di-27471]
    pop word [ds:bp+8]
    pushaw
    popaw
    mov bx, [dword 3381]
    lfs bx, [fs:dword 12334]
    int 49
    dw 0x8C5
    jmp word far [fs:bp-29614]
b42:
    call strict near x65
    jmp strict near x66
x65:
    clc
    adc word [dword 25038], 10536
    ret
x66:
    mov [dword 50177], edx
    fiadd dword [gs:bp+di-23380]
    mov dx, [fs:di+3732]
    push ax
    pop bx
    sub si, [bx-23553]
    push word 0xF006
    pop sp
    pop word [word 25158]
    mov bx, 0xC410
    int 49
    dw 0x8D5
    jmp word 0xB000:b43
    times 18 db 0xCC
b43:
    mov [esp-3653], ah
    lea bp, [word 10239]
    mov eax, 0xF010
    mov esp, eax
    push ax
    mov bh, [di+25166]
    jz strict near x67
    mov dword [bp-2051], -16
    dec dx
x67:
    mov [ds:eax-36298], edi
    call strict near x68
    jmp strict near x69
x68:
    sub [bp+2050], si
    mov eax, 0x277F
    add ebx, [ss:di-14775]
    mov bx, 0x3DD0
    xlatb
    ret
x69:
    cmc
    push di
    mov cx, [bx+di-12166]
    xor esi, edx
    int 49
    dw 0x8C5
    jmp word [fs:bx+di+28870]
    times 20 db 0xCC
b44:
    fstp tword [bx-28036]
    cbw
    fst qword [bx+di-30610]
    jo short x70
    inc edi
x70:
    mov esi, 0xC001
    mov edi, 0xF000
    mov ecx, [fs:di+16474]
    a32 rep stosd
    add cx, -29
    mov ebx, [fs:bx-11634]
    push word [gs:bx+si+25054]
    and di, [gs:di+25815]
    mov cx, 0xC002
    int 49
    dw 0x8C5
    jmp word 0x8000:b45
b45:
    sub byte [bx+17647], 67
    setg bl
    mov ebp, 0xE803
    mov bh, [bp+si+30878]
    mov dh, [ss:word 12320]
    int 49
    dw 0x8D5
    jmp word 0x9000:b46
    times 15 db 0xCC
b46:
    neg si
    jg strict near x71
x71:
    push si
    call word [fs:dword 20579]
    jmp strict near x73
x72:
    or bp, [esi-16383]
    ret 2
x73:
    fld tword [si+12]
    fnstsw ax
    and ax, 0x38FF
    fld tword [ss:si-10338]
    test [si+28675], ebp
    int 49
    dw 0x8C5
    jmp word far [fs:si+4198]
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b47:
    movsx edi, word [si+20489]
    mov [si+124], bx
    fldpi
    fsin
    fstp st0
    lea ax, [si+8]
    mov bx, 0xFFFE
    mov esi, [word 48282]
    rcr word [bx-4], 3
    mov sp, 0x6FFE
    pop word [es:bx+10226]
    call strict near x74
    jmp strict near x75
x74:
    rol dword [gs:bx+7823], 1
    sar dword [ss:bx+20481], 1
    mov ax, [bx+30660]
    ret
x75:
    int 49
    dw 0x8C5
    jmp strict near b48 + 0
    times 23 db 0xCC
b48:
    sub [bx+8192], ax
    pushfw
    popfw
    mov cx, dx
    push dword [ss:bx+6844]
    mov bx, 0x3FF0
    mov di, 0x8000
    mov cx, 2
x76:
    mov dword [di], 0x55
    add [di+8], eax
    add bx, 4
    dec cx
    jnz strict near x76
    push esp
    pop ebx
    int 49
    dw 0x8D4
    jmp strict near b49 + 0
    times ((((0x1000 - 46 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 46 - ($ - $$)) & 0xFFF) : 0) nop
b49:
    cmpxchg [bx+di+24580], edx
    mov edx, [fs:di-28567]
    mov bp, [fs:ebx-8077]
    lea esp, [esp+4]
    movsx ecx, word [di]
    and di, -93
    pop si
    bt dword [ss:word 36444], 5
    mov word [ds:ebx*2-53239], -21
    mov [gs:bx+di-21261], dx
    int 49
    dw 0x1
    jmp word far [fs:bx+117]
    times 18 db 0xCC
b50:
    or [ds:bp+di-1], ebx
    jno strict near x77
    cmp bx, ax
x77:
    mov word [gs:word 11502], -37
    mov [gs:bx+di+11508], di
    mov [bx+4164], bx
    pushad
    popad
    call strict near x78
    jmp strict near x79
x78:
    mov edi, [edx+32765]
    mov word [bp+32640], -103
    mov bx, [fs:bx+123]
    mov dx, [es:bx-17971]
    ret
x79:
    int 49
    dw 0x8C5
    jmp word 0x9000:b51
b51:
    mov [bx+2510], bx
    jl strict near x80
    movsx esi, bl
    sbb cx, [gs:bx+2623]
x80:
    xchg di, [word 5681]
    mov sp, [fs:ebx-1464]
    popad
    mov di, 0x5FFE
    mov sp, di
    enter 8, 0
    mov [ds:bp-8180], ebx
    leave
    int 49
    dw 0x8C5
    jmp word 0x8000:b52
b52:
    mov al, [di+2]
    fldpi
    mov [es:di-9030], ebx
    mov dx, 0xFFFF
    jnc short x81
    mov [di-8194], bp
x81:
    xor al, ah
    push word 0xE000
    pop ss
    mov sp, 0xC00C
    push edi
    pop edi
    lea ax, [dword 4092]
    xchg di, [word 43042]
    int 49
    dw 0x8C5
    mov bp, b53
    jmp bp
    times 6 db 0xCC
b53:
    mov ax, [fs:word 28795]
    rcl ebp, 1
    pushaw
    popaw
    movzx bx, byte [word 4104]
    int 50
    push cx
    pop bx
    mov ax, 0x6FFC
    mov ecx, 0x7001
    int 49
    dw 0x8C5
    jc strict near b54 + 0
    jnc strict near b54 + 0
    times 7 db 0xCC
b54:
    mov sp, [fs:word 20605]
    movsx eax, cl
    mov ecx, [word 61444]
    mov [es:dword 3646], si
    mov eax, [fs:dword 28799]
    fldcw word [fs:eax-28540]
    sub sp, -16448
    cmpxchg [word 20472], bh
    jp short x82
    mov si, [word 57345]
x82:
    int 49
    dw 0x8D5
    jmp word 0xB000:b55
    times 23 db 0xCC
b55:
    fnstsw ax
    and ax, 0x38FF
    mov bh, [word 32767]
    mov di, [word 53280]
    or ebp, [dword 8200]
    mov esi, 0xDFFC
    mov edi, 0xA0FC
    mov ecx, [fs:si+20617]
    std
    a32 repe scasd
    cld
    or si, ax
    jnc short x83
    mov [dword 12289], bl
x83:
    enter 16, 0
    leave
    cmp bh, dl
    mov eax, 0x57F0
    lea bx, [word 12284]
    rol word [ds:eax-10104], 14
    int 49
    dw 0xD5
    push word b56
    ret
b56:
    mov [es:bx+2], ax
    push word [bx]
    dec ecx
    mov [bx-20898], cx
    mov fs, word [fs:bx-8051]
    int 49
    dw 0x8D5
    jmp word [fs:bx-8046]
b57:
    push di
    push di
    call word far [fs:eax-18272]
    jmp strict near x85
x84:
    mov [eax+18941], ebx
    mov [word 12284], dx
    test bl, ch
    adc ecx, 359516712
    retf 4
x85:
    mov si, 0x9001
    mov di, 0xB207
    mov cx, 16
    rep stosd
    mov gs, word [fs:word 12436]
    mov [si-24578], di
    fld dword [eax+23123]
    lfs edi, [fs:di-16817]
    and word [es:di+13944], 10854
    push word 0xC800
    pop ss
    mov sp, 0xE006
    push dword 0x32D2
    popfd
    int 49
    dw 0x8D5
    push word b58
    ret
b58:
    rol cl, 7
    bswap ebp
    lss sp, [fs:eax+eax*8-175156]
    fst dword [bx+di+32165]
    mov ebp, 0xFFFFFFFE
    push bp
    push si
    call strict near x86
    jmp strict near x87
x86:
    sbb cx, [bx-13924]
    mov word [eax+20925], 4028
    ret 4
x87:
    mov dx, [fs:bx+di-24132]
    push word 0xD000
    pop gs
    mov di, [fs:bx+si+2885]
    mov [ds:bp+di-14854], bp
    btr bx, 15
    int 49
    dw 0x1
b59:
    mov [ds:bp+si+27141], ax
    mov cx, 0xFFFF
    sub eax, [ds:bp+8198]
    mov sp, [fs:bp-29882]
    push ax
    mov ebx, [fs:word 43846]
    push word [gs:bp+di-6654]
    pop word [ds:bp+di+19907]
    jno strict near x88
    mov bl, [gs:bp-32768]
x88:
    fst dword [gs:edi-18561]
    xor [di+1530], di
    lea di, [word 64004]
    cmpxchg [edi+edi*4-255892], bx
    call word far [fs:bp+si+15179]
    jmp strict near x90
x89:
    xor ax, dx
    retf
x90:
    int 49
    dw 0x8C5
    jmp word far [fs:si-9395]
    times 23 db 0xCC
b60:
    call word far [fs:edi*8-476365]
    jmp strict near x92
x91:
    mov bx, 0xC99D
    xlatb
    mov dx, 0x400A
    mov [es:bp+di-25106], dl
    retf
x92:
    mov [bx-14752], si
    mov ax, [fs:bp+di-28331]
    fnclex
    movsx esi, word [si+14812]
    jnz short x93
    mov [ds:bp+di+134], ebp
x93:
    mov [bx+di+13925], bp
    bswap ebx
    mov ss, word [fs:di+29017]
    mov esp, 0x7003
    push bp
    mov ax, [es:di+13821]
    pop cx
    int 49
    dw 0x8C5
    jmp word 0xB000:b61
    times 4 db 0xCC
b61:
    mov byte [ds:bp+32640], 6
    or bp, 1
    and si, 4
    push si
    push bp
    call strict near x94
    jmp strict near x95
x94:
    mov [ss:di+13824], si
    or byte [ds:bp-32767], 109
    mov edi, 2
    bt dword [gs:di-28670], edi
    mov dl, [gs:ebp+ebp*8+32778]
    ret 4
x95:
    inc bx
    clc
    mov cx, 0xE2D7
    test edi, 64
    jc strict near x96
    setge byte [di+22941]
    mov cx, [word 65407]
x96:
    mov cx, 0x8001
    mov dx, 0
    div cx
    int 49
    dw 0x0
    jmp word 0x8000:b62
b62:
    push dword [gs:word 32768]
    mov [gs:bp-12288], bh
    mov ax, [fs:di-13471]
    lds bp, [fs:di+27493]
    add edx, 0
    sbb cx, [edi+2]
    mov [ds:bp-32764], cx
    fadd dword [es:bp+di-16322]
    int 49
    dw 0x8D5
    jmp strict near b63 + 0
b63:
    sbb [es:bp-20479], edx
    mov si, [gs:edi+40962]
    mov bp, [bp+di-22600]
    and di, [di+8]
    adc [word 59984], bp
    rcr eax, 2
    test [word 33376], bx
    mov edx, [fs:word 52075]
    sub [edx+16201], eax
    or ax, dx
    cmp di, cx
    pushfw
    popfw
    or bp, dx
    int 49
    dw 0x8C5
    jmp word 0xB000:b64
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
b64:
    mov di, [fs:word 52082]
    mov si, 0xD25C
    mov di, 0xEFFC
    mov cx, 0
    stosd
    fstp dword [di-7588]
    mov dx, x97
    call dx
    jmp strict near x98
x97:
    test si, si
    movsx edi, word [gs:di-4098]
    mov word [si+24598], 0x7
    xor dx, dx
    div word [es:si-16970]
    sub dx, ax
    ret
x98:
    mov ah, 125
    sahf
    mov si, 0xE25F
    mov di, 0xFFC
    mov cx, 0
    rep movsd
    push word 0xEFFF
    pop fs
    shld word [si-8239], ax, 4
    int 49
    dw 0xC5
    jmp word [fs:dword 28868]
b65:
    cbw
    mov di, 0x8360
    mov bx, 0x925A
    mov cx, 2
x99:
    cmp [bx+8], ax
    add di, 2
    add bx, 4
    dec cx
    jnz strict near x99
    movsx eax, bx
    not word [gs:bx-25168]
    sub [word 37474], bp
    cmp dl, dh
    sbb bp, 2
    mov [gs:dword 49583], cx
    int 49
    dw 0x8D5
    jmp word 0xA000:b66
    times 1 db 0xCC
    times ((((0x1000 - 30 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 30 - ($ - $$)) & 0xFFF) : 0) nop
b66:
    rol di, 1
    movsx di, byte [si-128]
    cbw
    mov si, 0xDF00
    mov di, 0x4000
    mov cx, 64
    gs rep lodsd
    push si
    mov esi, 0xA837
    mov edi, 0x2FFF
    mov ecx, [fs:bx+si+13869]
    a32 movsw
    adc bx, bx
    push word [word 41566]
    inc cx
    mov dl, [di+29606]
    int 49
    dw 0x8D5
    jmp word 0x8000:b67
    times ((((0x1000 - 37 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 37 - ($ - $$)) & 0xFFF) : 0) nop
b67:
    and word [ss:ecx+8181], 48
    cmp esi, [ss:di-20484]
    mov bp, [edi+64]
    mov ds, word [fs:si-14191]
    and bh, [gs:si-10299]
    mov esi, 0x20AF
    mov edi, 0x3000
    mov ecx, [fs:ecx*8+4220]
    a32 scasw
    int 49
    dw 0x8D5
    jmp word far [fs:si+4129]
    times 13 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b68:
    mov cx, 0xC000
    lea cx, [si-28848]
    inc dx
    mov dword [esp-14114], 47
    push word 0xD179
    pop es
    push word 0xC732
    pop gs
    lds si, [fs:ecx-40747]
    int 49
    dw 0x8D5
    jmp word 0xA000:b69
b69:
    mov di, 0xEDF2
    mov al, [edi+64]
    lea esp, [esp-4]
    mov bp, cx
    int 49
    dw 0x8D5
    jmp word 0xB000:b70
    times 3 db 0xCC
b70:
    mov word [bp+21483], 0xFFFF
    xor dx, dx
    div word [ss:si-11420]
    push si
    pop si
    xor byte [ss:word 45187], 115
    mov [di-26608], ecx
    popad
    int 49
    dw 0x8C5
    jmp strict near b71 + 0
    times 7 db 0xCC
b71:
    inc cx
    bt word [es:word 54817], 0
    shld ax, cx, 1
    mov [ss:word 4096], cx
    sub sp, -8170
    push dx
    pop bx
    call strict near x100
    jmp strict near x101
x100:
    mov dx, 34
    btc word [ss:word 49160], dx
    mov edx, [ss:word 24572]
    xchg bx, [gs:word 15585]
    xor dx, [word 9151]
    ret
x101:
    mov [word 38413], cx
    push word 0x3A47
    popfw
    jp short x102
    mov [word 58306], edx
x102:
    mov [word 41917], edx
    int 49
    dw 0x8D5
    jmp word 0x8000:b72
    times 21 db 0xCC
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b72:
    push bp
    push bp
    call word [fs:word 12506]
    jmp strict near x104
x103:
    mov dh, [gs:word 23775]
    ret 4
x104:
    mov edi, [gs:word 32345]
    pushad
    mov ecx, 1733413765
    popad
    and word [dword 46015], 25550
    push word 0x3AD6
    popfw
    int 49
    dw 0x8D5
    jmp word 0xB000:b73
b73:
    mov ecx, [esp-8201]
    setnc bh
    push word [dword 222]
    mov cx, 7
    rcl ebx, cl
    popaw
    push esp
    pop ecx
    jnz strict near x105
    and ax, bp
x105:
    mov ax, x106
    call ax
    jmp strict near x107
x106:
    mov edx, 0xC7F0
    inc dword [ss:esp-32785]
    ret
x107:
    mov bx, 0xA4C0
    mov di, 0x63BC
    mov cx, 3
x108:
    add [di+8], ax
    mov al, [bx+1]
    add bx, 2
    add di, 2
    dec cx
    jnz strict near x108
    jge short x109
    movsx ebx, word [bx-16644]
x109:
    add edi, 1231257260
    mov si, 0xE3C1
    mov di, 0x286F
    mov cx, [fs:di+10349]
    repe cmpsb
    int 49
    dw 0x8D5
    jmp word 0xA000:b74
    times ((((0x1000 - 25 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 25 - ($ - $$)) & 0xFFF) : 0) nop
b74:
    mov [edx+edx*8-457967], ecx
    xchg ecx, [ss:word 12285]
    mov si, 533
    btr word [ss:edx-47091], si
    mov cx, [si+12747]
    mov cx, 0x219
    lgs bx, [fs:si+11977]
    cmpxchg [si-1], esi
    push word 0x32C3
    popfw
    int 49
    dw 0x8D5
    jmp strict near b75 + 0
b75:
    btr dword [ss:si+28131], 8
    les di, [fs:bx+15653]
    mov esi, [ss:bx+11328]
    push bx
    push bp
    call word [fs:bx-727]
    jmp strict near x111
x110:
    add si, ax
    setns byte [bx+di-13244]
    test word [di+3], -42
    ret 4
x111:
    imul word [dword 13246]
    rol bx, 5
    mov [di-4125], si
    mov word [dword 5117], -125
    cdq
    add byte [di], 115
    push cx
    call word [fs:dword 20713]
    jmp strict near x113
x112:
    shrd ax, bx, 4
    mov ecx, [di+12]
    or al, bh
    ret 2
x113:
    sub cx, 16384
    int 49
    dw 0x8D5
    jmp strict near b76 + 0
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
b76:
    enter 16, 0
    mov [dword 13249], ebx
    leave
    mov [di+24012], ebx
    mov word [gs:di-5101], 21412
    lea cx, [dword 15852]
    mov [ss:di+27651], bx
    int 49
    dw 0x8D5
    push word b77
    ret
b77:
    mov dx, 0xD000
    mov ds, dx
    fnsave [di-13313]
    mov cx, 0xA000
    frstor [word 57340]
    mov di, 0x2DEC
    mov cx, 27
    mov eax, 0xFFFFFFFE
    rep stosd
    push dword [di-128]
    fisub dword [word 32776]
    mov bx, 0xEC6B
    xlatb
    mov [bx+di+5433], dx
    mov bx, [fs:dword 4331]
    fstp tword [bx+16373]
    int 49
    dw 0x8D5
    jmp strict near b78 + 0
    times 3 db 0xCC
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b78:
    mov word [bx+di-32347], 6259
    sub ax, 2
    btr di, 3
    dec cx
    xchg si, [dword 40959]
    xor eax, edi
    int 49
    dw 0x8C5
b79:
    movsx edx, dl
    cmp dx, bp
    shld word [dword 28685], bx, 4
    mov si, 0x3E70
    mov di, 0x2DF0
    mov cx, [fs:bx+di-27905]
    rep movsd
    cmp cx, bx
    jl strict near x114
    btr dword [bx+di-24577], 20
x114:
    movzx edi, word [dword 16396]
    mov dword [bx-20482], 334165900
    push dword 260934322
    imul word [ss:bx+si+26181]
    faddp st1, st0
    int 49
    dw 0x801
    jmp strict near b80 + 0
    times 9 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b80:
    popaw
    lea si, [word 47088]
    push word 0xEFFE
    pop fs
    mov si, 0xBFC0
    mov di, 0xDEC
    mov cx, [fs:di+790]
    lodsd
    inc cx
    push word 0xEFFE
    pop fs
    mov dx, [fs:si-28352]
    mov cx, [ds:dword 3565]
    mov ss, word [fs:dword 12553]
    mov esp, 0x5000
    mov [gs:si+4176], cx
    mov si, 0x3FFF
    mov di, 0x2DEB
    mov cx, [fs:si+4368]
    repe cmpsb
    int 49
    dw 0x8D5
    mov ax, b81
    jmp ax
    times 23 db 0xCC
b81:
    mov ax, si
    mov bx, x115
    call bx
    jmp strict near x116
x115:
    mov bx, 0xA9E5
    xlatb
    mov di, 0x7000
    ret
x116:
    mov [bx+di-28673], bp
    mov bx, [bx+di-14813]
    les di, [fs:esp-16111]
    add dx, 4096
    int 49
    dw 0x8D5
    jmp word 0xB000:b82
    times 23 db 0xCC
b82:
    mov bx, [fs:di-16171]
    add edx, 2
    neg word [gs:bx-28843]
    rcl dx, 4
    push word [bx+17428]
    int 49
    dw 0xD5
    jmp word far [fs:bx+di+28699]
    times 3 db 0xCC
b83:
    mov si, 0xCFF8
    mov di, 0xE003
    mov cx, 2
    rep movsd
    add edi, 0
    pushfd
    popfd
    mov si, 0x6F7E
    mov di, 0xF6F9
    mov cx, 64
    rep lodsd
    fadd dword [di+1]
    mov [dword 63228], di
    push word 84
    add word [word 28863], 81
    int 49
    dw 0x8D5
    jc strict near b84 + 0
    jnc strict near b84 + 0
b84:
    mov dx, [gs:bx+20308]
    movsx ebx, word [dword 61440]
    mov edi, [gs:di-2301]
    pushad
    mov ebx, 60385
    popad
    les ax, [fs:si-24419]
    jns strict near x117
    inc dword [si-1229]
    shld dword [si], ebp, 5
    mov [gs:esp-8168], bl
x117:
    cmp ecx, 31
    jno strict near x118
    shl di, 6
x118:
    int 49
    dw 0xC5
    jmp word 0x8000:b85
    times 11 db 0xCC
b85:
    mov [si], di
    add di, 2
    mov bl, [es:si-20732]
    lss esp, [fs:si-8031]
    enter 4, 0
    leave
    call word far [fs:si-8025]
    jmp strict near x120
x119:
    cmp dword [gs:esp-20], -2
    shl word [si-28798], 1
    retf
x120:
    int 49
    dw 0x8C5
b86:
    mov byte [word 28798], -38
    push cx
    pop si
    lea di, [word 18]
    mov ah, [dword 17]
    fnsave [di+24558]
    frstor [word 24576]
    mov di, 0xF00
    mov cx, 27
    mov eax, 0x2
    rep stosd
    int 49
    dw 0x8C5
    push word 0xB000
    push word b87
    retf
    times 23 db 0xCC
b87:
    movzx ebx, byte [gs:word 39534]
    mov [di+1], bp
    mov gs, word [fs:di+446]
    xor [di+28820], si
    btc word [gs:di-32008], 5
    int 49
    dw 0x1
    jmp strict near b88 + 0
    times 5 db 0xCC
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b88:
    lea bx, [dword 49148]
    push word 0x3A87
    popfw
    pushad
    popad
    fdiv st0, st1
    mov dx, 0xBFF8
    sets byte [gs:bx+di+24726]
    xor word [bx-128], -122
    mov [bx+3], si
    inc word [word 49160]
    mov bp, 0xFF
    int 49
    dw 0x8D5
    mov ax, b89
    jmp ax
    times 22 db 0xCC
b89:
    push esp
    pop eax
    lea eax, [bx+16642]
    mov si, 0x7FFF
    mov di, 0x2EFE
    mov cx, [fs:si-28371]
    gs rep movsd
    mov cx, 1
    shr ax, cl
    mov dword [gs:dword 54663], 1175455596
    fnsave [si-4047]
    mov di, 0xFFD
    frstor [dword 28720]
    mov di, 0x1F30
    mov cx, 27
    mov eax, 0xFF
    rep stosd
    rol word [dword 32899], 1
    imul bp, [gs:bx+di+2696], -114
    mov bx, [bx+di-28560]
    mov ax, 181
    bound ax, [fs:dword 28974]
    int 49
    dw 0x801
    jmp strict near b90 + 0
    times 12 db 0xCC
b90:
    cmp bp, dx
    js strict near x121
    mov [si], di
x121:
    mov [di-8090], si
    cmp [di+132], bx
    mov sp, [fs:si-28363]
    push esp
    pop ebx
    push word 0xD024
    pop sp
    push word 0x3202
    popfw
    int 51
    lea esp, [ebx-16386]
    pushfw
    popfw
    mov bx, x122
    call bx
    jmp strict near x123
x122:
    mov ax, 0x1FFC
    add [si-24803], ax
    mov word [gs:si+28672], 0x7
    xor dx, dx
    div word [gs:si+28672]
    ret
x123:
    and [dword 32891], di
    btc word [dword 28505], 8
    int 49
    dw 0x1
    cmp di, di
    jz strict near b91 + 0
    jnz strict near b91 + 0
    times 19 db 0xCC
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b91:
    lea esi, [di-17711]
    les ax, [fs:si+30409]
    fstp dword [di+8]
    setnp byte [esi+esi*8-478677]
    xchg al, [gs:si-14959]
    mov ax, ax
    mov bx, 0x4516
    int 49
    dw 0x8D5
    push word 0x3247
    push word 0x8000
    push word b92
    iretw
b92:
    lea esi, [bx+di-1210]
    call word 0xB000:x124
    jmp strict near x125
x124:
    shr si, 1
    mov dx, [dword 10460]
    movzx edx, word [word 16921]
    retf
x125:
    mov esi, 0xFFF
    mov edi, 0xAFFF
    mov ecx, 0
    a32 rep movsb
    mov si, 0x7FDC
    mov di, 0xC003
    mov cx, 8
    scasd
    mov bx, 0x305D
    xlatb
    shrd bx, di, 4
    mov edx, 0x3FFE
    mov esp, edx
    cmp ecx, 15
    pushfd
    popfd
    mov bx, [di]
    neg word [si-12220]
    movzx cx, byte [di-16411]
    fnsave [si-16455]
    frstor [ds:edx*8-114779]
    mov di, 0x3F95
    mov cx, 27
    mov eax, 0x2
    rep stosd
    int 49
    dw 0x8D5
    push word 0x3A07
    push word 0xA000
    push word b93
    iretw
b93:
    shld dword [gs:di-26698], edx, 4
    mov eax, [fs:di+12601]
    mov di, [si+12]
    mov ax, 0x9FFD
    mov bp, [word 32748]
    cmc
    rol bl, 1
    cmp ebx, eax
    pushfw
    popfw
    cmp ecx, [si+2]
    lgs ebp, [fs:esi-28317]
    lea dx, [bp+si-32668]
    int 49
    dw 0x8D5
    jmp word 0xB000:b94
    times 16 db 0xCC
b94:
    test [ds:ebp*2-36865], edi
    lds dx, [fs:bp+si+24940]
    sbb ax, bp
    lock cmpxchg [ds:bp+si-14529], di
    jg short x126
    mov edx, edi
x126:
    int 49
    dw 0x8D5
    push word 0x3A53
    push word 0xA000
    push word b95
    iretw
b95:
    mov eax, [ds:bp-12289]
    mov [si+4137], dh
    push ax
    push bp
    call word 0xA000:x127
    jmp strict near x128
x127:
    mov ah, 104
    sahf
    cmc
    retf 4
x128:
    push esp
    pop ebp
    push esp
    pop ebx
    jnz strict near x129
    inc di
x129:
    int 49
    dw 0x8D5
    jmp word 0x8000:b96
b96:
    mov si, 0x7FE0
    mov esi, 141
    bound esi, [fs:esi+20668]
    push word 0xBBD8
    pop gs
    or dx, [ds:dword 16382]
    dec word [gs:bx-32126]
    push bx
    push cx
    call word far [fs:bx-11949]
    jmp strict near x131
x130:
    and ax, [ds:esi+16240]
    add dx, -4096
    retf 4
x131:
    push si
    pop bx
    call word far [fs:bx+si+28731]
    jmp strict near x133
x132:
    mov [gs:bx+29172], di
    mov di, [es:bp-25771]
    retf
x133:
    int 49
    dw 0x8D5
    jmp word [fs:bx+12492]
    times 17 db 0xCC
b97:
    fild qword [ds:bp+si-140]
    lfs di, [fs:bx+si+20545]
    push si
    pop si
    fstp dword [di-1]
    mov dword [es:di-21932], -64
    xor si, -4
    mov si, 0x7FFF
    mov bx, 0xFF7
    mov cx, 3
x134:
    fild dword [si+1]
    fistp dword [bx+4]
    push dword [si]
    pop dword [bx-4]
    shl dword [bx], 1
    add si, 2
    add bx, 2
    dec cx
    jnz strict near x134
    mov si, 0xCFFF
    mov di, 0xB000
    mov cx, [fs:bp+si+354]
    rep movsb
    or [es:bp+8202], si
    call strict near x135
    jmp strict near x136
x135:
    mov dh, [si-8175]
    btc dword [ds:bp+si-63], 4
    mov [gs:bx+si-19899], di
    ret
x136:
    movsx edi, word [es:bx+di+4033]
    imul cx, [gs:bx-19823]
    int 49
    dw 0x801
    jmp word 0xB000:b98
    times 17 db 0xCC
b98:
    test bx, dx
    mov word [gs:si-24001], 0x3
    xor dx, dx
    div word [gs:ebp+12928]
    movzx eax, word [bx+12]
    imul ax, [esi-41019], 85
    fild qword [ds:bp+si+28716]
    add ebx, edx
    jnz strict near x137
    movsx edx, word [es:bp+16385]
    adc di, 1
    cmp edi, [si-12347]
x137:
    int 49
    dw 0x8D5
    jmp strict near b99 + 0
    times 6 db 0xCC
b99:
    push word [si+19115]
    mov dx, 0x4006
    dec si
    or ecx, [word 19614]
    push dword [ds:ebp*2-4095]
    pop dword [esi-14414]
    mov dword [es:bp-12222], 1808250306
    lfs ebx, [fs:si+24867]
    mov di, 0x5FCD
    mov bx, 0xD100
    mov cx, 17
x138:
    fild dword [di+1]
    fistp dword [bx-4]
    movzx eax, byte [di+8]
    add di, 4
    dec cx
    jnz strict near x138
    mov si, 0xC000
    mov ss, si
    mov esp, 0xF00C
    pop ebp
    pop ebp
    pop ebx
    pop edi
    mov si, 0x6FFC
    mov bx, 0x1100
    mov cx, 40
x139:
    mov word [bx+8], 0x55
    mov ax, [si-4]
    mov [bx-4], ax
    add si, 1
    add bx, 4
    dec cx
    jnz strict near x139
    int 49
    dw 0x8D4
    js strict near b100 + 0
    jns strict near b100 + 0
    times 22 db 0xCC
b100:
    cmp bx, dx
    mov di, [gs:bx+si+4764]
    mov ds, word [fs:word 60423]
    mov si, 0xE7A7
    mov di, 0xA000
    mov cx, 8
    rep movsw
    test ebp, -4
    sub esp, 24
    push eax
    pop edx
    mov di, [fs:bx+di-1447]
    mov di, [es:bx+di-8610]
    int 49
    dw 0x8D5
    jmp strict near b101 + 0
    times 4 db 0xCC
b101:
    sub word [ds:esi*4-232756], 47
    mov ax, di
    ja strict near x140
    mov ax, [esi-54807]
    movzx ebp, byte [es:si+2121]
    add si, -4
x140:
    push dx
    pop si
    mov si, 0x276C
    mov di, 0x5F7C
    mov cx, 33
    rep stosd
    lfs di, [fs:bx+si-27905]
    cmp dx, 2
    int 49
    dw 0x8D5
    jmp strict near b102 + 0
    times 9 db 0xCC
    times ((((0x1000 - 29 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 29 - ($ - $$)) & 0xFFF) : 0) nop
b102:
    movsx edx, word [es:bx+32352]
    lea cx, [dword 42928]
    mov dx, 0x7AE
    mov bp, 0x8000
    add bx, 1
    movzx eax, word [word 10952]
    lea dx, [word 14655]
    pop word [bx+di+3611]
    int 49
    dw 0x8D5
    jmp word 0x9000:b103
b103:
    mov ecx, 0x7FFF
    mov ax, [es:di-22415]
    mov si, 0x97B1
    mov di, 0xFEF
    mov cx, [fs:bx+si-30691]
    rep movsb
    push dx
    push bp
    call strict near x141
    jmp strict near x142
x141:
    cmp di, si
    add bx, [ds:bp+di+1985]
    inc bx
    ret 4
x142:
    mov edi, 0x1001
    xchg esp, edi
    popaw
    adc bx, cx
    cmp [es:word 49153], ebp
    xor ax, 1
    int 49
    dw 0x8C5
    jmp word [fs:word 20849]
    times 17 db 0xCC
b104:
    mov si, 0x57A8
    mov di, 0x5000
    mov cx, 2
    rep movsd
    mov cx, [word 42278]
    mov cx, 0xA6EE
    cmp edi, 4096
    movsx edx, word [si+3]
    push word 0xCC7A
    pop gs
    push bx
    push si
    call word [fs:di+8555]
    jmp strict near x144
x143:
    xor [es:di-22552], ecx
    xor di, bp
    mov edi, 0x37D0
    ret 4
x144:
    push word 0xEE3E
    pop fs
    mov si, 0x8E5A
    mov di, 0x4FF8
    mov cx, [fs:di-8835]
    rep lodsd
    push word [si+132]
    pop word [si+8]
    int 49
    dw 0x8C5
    jmp strict near b105 + 0
b105:
    push word 0xC514
    pop ds
    mov cx, [di-12598]
    fst qword [di+4]
    and [di+15983], dl
    mov edx, 0x1EC1
    int 49
    dw 0x8C5
    jmp word far [fs:si-24815]
    times 20 db 0xCC
b106:
    lock add [di+124], bx
    call strict near x145
    jmp strict near x146
x145:
    mov cx, 1
    sar bp, cl
    shrd bp, cx, 5
    mov bx, [fs:di+7557]
    pop ax
    jmp ax
x146:
    les cx, [fs:bx+si-231]
    xor cx, di
    mov cx, 0xE001
    mov ss, cx
    mov esp, 0x3FF0
    pushaw
    popaw
    fisub dword [bx+64]
    movzx ebx, word [gs:bx-10144]
    fild dword [gs:edi+43110]
    mov si, 0x5038
    into
    ror bx, 8
    int 49
    dw 0xC5
    jmp strict near b107 + 0
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b107:
    mov [di-20800], cx
    lea ax, [si+3]
    fnclex
    lss sp, [fs:di-8817]
    pop dword [edi-315]
    btr word [di], 0
    int 49
    dw 0x1
    jmp word 0x9000:b108
    times 14 db 0xCC
b108:
    pop dword [si+7816]
    mov si, 0x1EC3
    mov di, 0x4FFC
    mov cx, 0
    rep stosd
    fdiv dword [si+4093]
    sbb bp, di
    jle strict near x147
    not eax
    lea dx, [word 28350]
    mov esi, [fs:si+20168]
x147:
    mov ss, word [fs:di-620]
    mov sp, 0xBFFC
    push dx
    pop dx
    int 49
    dw 0x8D5
    push word b109
    ret
b109:
    rcl cx, 6
    db 0x66
    enter 8, 0
    db 0x66
    leave
    mov bp, [es:di-28554]
    mov bx, 0x6EEF
    xlatb
    lea ax, [bx+20433]
    adc bx, [ds:edi*8-135393]
    dec cx
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC5171, 0xFFFFF, 0xF3, 0xC
    DESC 0xBF132, 0xFFFFF, 0xF2, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xBC226, 0xFFFFF, 0xF3, 0xC
    DESC 0x241E0B96, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xB9ACEC84, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xCD17B, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xC9A21, 0xFFFFF, 0xF3, 0xC
    DESC 0x5ABE8111, 0xFFFFF, 0xF3, 0xC
    DESC 0xBEE52, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xCD0EC, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0000, 0xFFFF, 0xF3, 0x0
    DESC 0xD0000, 0xFFFF, 0xF2, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF3, 0x0
    DESC 0xE0010, 0xFFFF, 0xF3, 0x0
    DESC 0xC8000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0031, 0xFFFF, 0xF3, 0x0
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
ktab:
    times 33 db 0
    dw x1
    times 2 db 0
    dw x3
    dw 0x8000
    dw x5
    dw 64
    times 2 db 0
    dw 0x4A52
    dw b5
    dw 0x1000
    times 1 db 0
    dw 0xEFFE
    dd 8
    dw 0xB004
    dw 0x4268
    times 3 db 0
    dd 0x1C3E
    dd 0x425F
    dw 0xDD56
    times 3 db 0
    dw 0x1
    dw 0xC636
    dw x25
    dw 0xB000
    dw x27
    dw 0x9000
    times 1 db 0
    dw 0xFFFE
    dw 0xEFFE
    times 1 db 0
    dw x30
    dw 0x8000
    dw 0xD051
    dw 0xEFFE
    dw x32
    dw 0x9000
    dw x34
    dw 0x9000
    dw 0xB06F
    dw 0xC800
    dw 0xEF11
    dw 0xBF78
    times 2 db 0
    dw 0x7F
    dw 0xD069
    dw b23
    dw 0xB000
    dw 0x805E
    dw 0xDDB1
    dd 0x0
    dd 0x8060
    dw 0xD000
    times 3949 db 0
    dw 0xB003
    dw 2
    dw b29
    times 2 db 0
    dd 0x6001
    dd 0x8436
    dw 0xFE7C
    dw 0xEFFF
    times 2 db 0
    dw 0x70
    times 3 db 0
    dd 0x37F0
    times 2 db 0
    dw 0x3000
    dw 0xFE7F
    dw 0xEFFF
    dw b39
    dw 0xA000
    dw 0xF000
    times 2 db 0
    dw 0xC400
    dw 0xEFFE
    dw b42
    dw 0x8000
    dw 0x447C
    dw b44
    dd 7
    dd 0x9B10
    times 1 db 0
    dw x72
    dw b47
    dw 0xA000
    dd 0x2
    times 2 db 0
    dw 0x2
    dw b50
    dw 0x8000
    times 2 db 0
    dw 0x1631
    dw 0x3006
    dw 0x1004
    dw 0xCFE0
    dd 0x9FFF
    dw 0x77F
    dd 64
    dw 0xEFFE
    times 3 db 0
    dw b57
    dw x84
    dw 0xA000
    dw 0xC06D
    dd 0xF988
    dw 0xEA54
    dw 0x10FC
    dw 0xDFF0
    dw 0xF88D
    dw 0xFA04
    dw 0x70FE
    dd 0xB6BB
    dw x89
    dw 0x9000
    dw b60
    dw 0x9000
    times 1 db 0
    dw x91
    dw 0xA000
    dw 0x9001
    dw 0xF7F
    times 2 db 0
    dw 0xC000
    dd 0x7003
    dw 0xFFFF
    times 2 db 0
    dw 0x8000
    dw 0xC9DA
    dd 0x330F
    times 3 db 0
    dw 0xFF
    dw b65
    dd 9
    dw 0xDBF5
    dd 64
    dw b68
    dw 0xB000
    dw 0x3086
    dw 0xCEC4
    times 2 db 0
    dw x103
    dw 33
    dw 0x33BD
    dw 0xBFFF
    dw 0x13FD
    dw 0xDB21
    dw x110
    times 1 db 0
    dw x112
    dw 0x7001
    times 3 db 0
    dw 100
    dw 16
    dw 0x7DF0
    times 3 db 0
    dw 0xE001
    dd 0x5000
    dw 8
    dw 0x7040
    dw 0xC400
    dw 0x70BC
    dw b83
    dw 0xA000
    dw 0xFFFE
    dw 0xD510
    dd 0xE024
    dw 0xE000
    dw x119
    dw 0x8000
    times 1 db 0
    dw 0xC000
    dw 0
    dw 100
    dw 199
    times 2 db 0
    dw 0xE000
    dw 0x8020
    dw 0xD000
    dd 0xBFFC
    times 1 db 0
    dd 0x8FFD
    dw 0xD703
    dw 0x8A1F
    dw 0xC400
    dd 100
    dd 199
    dw x130
    dw 0xA000
    dw x132
    dw 0xB000
    dw b97
    dw 0xF5A4
    dw 0xEFFE
    dw 64
    dd 0x1
    dw 0xE854
    dw 0xC385
    dw 0x0
    dw 0x7AF
    dw 0xEFFE
    dw 16
    dw b104
    dw x143
    dw 3
    dw b106
    dw 0xB000
    times 2 db 0
    dw 0x0
    dw 0x4B2A
    dw 0xD000
    times 2 db 0
    dw 0xB7F
    dw 0xE008
    dw 0xD000
    dd 0x2EBC
    times 1 db 0
    dw 0xC800
    dw 0xBFFC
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
    mov dword [NGDT + 0x54], 13630216
    mov dword [NGDT + 0x58], 65535
    mov dword [NGDT + 0x5C], 13628160
    mov dword [NGDT + 0x60], 65535
    mov dword [NGDT + 0x64], 13630216
    mov dword [NGDT + 0x70], 0x00000067 | ((TSSB & 0xFFFF) << 16)
    mov dword [NGDT + 0x74], 0x00008900 | (TSSB >> 16)
    mov dword [NGDT + 0x80], 0x0000FFFF | ((NLDT & 0xFFFF) << 16)
    mov dword [NGDT + 0x84], 0x00008200 | (NLDT >> 16)
    mov dword [NGDT + 0xA0], 65535
    mov dword [NGDT + 0xA4], 64264
    mov dword [NGDT + 0xA8], 65535
    mov dword [NGDT + 0xAC], 64265
    mov dword [NGDT + 0xB0], 65535
    mov dword [NGDT + 0xB4], 64266
    mov dword [NGDT + 0xB8], 65535
    mov dword [NGDT + 0xBC], 64267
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
    mov dword [NIDT + 3 * 8], 0x00080000 + h0i
    mov dword [NIDT + 3 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 4 * 8], 0x00080000 + h0i
    mov dword [NIDT + 4 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 50 * 8], 0x00080000 + h0i
    mov dword [NIDT + 50 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 51 * 8], 0x00080000 + h0i
    mov dword [NIDT + 51 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 52 * 8], 0x00080000 + h0i
    mov dword [NIDT + 52 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 53 * 8], 0x00080000 + h0i
    mov dword [NIDT + 53 * 8 + 4], 0x0000EF00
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
    mov ecx, 1117
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x67466A3B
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
    mov edi, 0x80
x148:
    mov eax, edi
    sub eax, 0x80
    and eax, 0xF
    shl eax, 12
    add eax, 0x10007
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0xC0
    jb x148
    mov edi, 0xC0
x149:
    mov eax, edi
    sub eax, 0xC0
    and eax, 0x3
    shl eax, 12
    add eax, 0x40007
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0xE0
    jb x149
    mov edi, 0xE0
x150:
    mov eax, edi
    sub eax, 0xE0
    and eax, 0x1
    shl eax, 12
    add eax, 0x44007
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0xF0
    jb x150
    mov edi, 0xF0
x151:
    mov eax, edi
    sub eax, 0xF0
    and eax, 0x1
    shl eax, 12
    add eax, 0x2A005
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0xF8
    jb x151
    mov edi, 0x27
x152:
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
    jb x152
    mov edi, 0x28
x153:
    mov eax, edi
    sub eax, 0x28
    and eax, 0x0
    shl eax, 12
    add eax, 0x28207
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x29
    jb x153
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xD000
    push dword 0xEFFE
    push dword 0xD5B1
    push dword 0xBB30
    push dword 0xE000
    push dword 0x8000
    push dword 0x23202
    push dword 0x8000
    push dword lstart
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
