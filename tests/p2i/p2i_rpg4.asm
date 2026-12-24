; p2i_rpg4: random virtual-8086 code whose pages keep vanishing, 4 of 21: every block's registers, flags and memory. The words demanded are a real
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 24, 110 blocks, at most 10 pages there
RCAP  equ 10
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
    mov di, 0xEFEF
    mov bx, 0x3FEC
    mov cx, 3
x1:
    inc word [bx]
    add di, -4
    add bx, 4
    dec cx
    jnz strict near x1
    jle strict near x2
    xor bp, [gs:bx+di-32732]
    xor [es:bx-28784], cx
    mov dx, 0x7004
x2:
    fild qword [dword 24561]
    mov di, [fs:bx+di+4165]
    cbw
    push word 0x3A87
    popfw
    mov ax, 0xC7FF
    mov gs, ax
    mov [gs:bx+di+28442], ax
    mov cx, [bx+di-254]
    int 49
    dw 0x8D5
    jmp word 0xA000:b1
b1:
    jnz strict near x3
    mov bp, [fs:bx-8150]
x3:
    fild dword [bx-15997]
    lgs cx, [fs:dword 8228]
    mov bx, 0x1
    lds edi, [fs:bx+39]
    mov edi, [gs:edi+18512]
    mov [es:dword 44928], di
    lea bx, [bx+16086]
    mov di, [fs:bx+345]
    sub ax, 2
    int 49
    dw 0x8D5
    jmp word 0x8000:b2
b2:
    mov dx, 0xCEC8
    db 0x66
    enter 4, 0
    mov [es:bp+di-9176], edi
    db 0x66
    leave
    adc bp, [es:bx+di+25007]
    push bx
    pop bx
    les dx, [fs:bx+di-517]
    push word 0x772C
    pop sp
    lea esp, [esp-4]
    int 49
    dw 0x8D5
    jmp strict near b3 + 0
b3:
    push ebp
    mov edi, [di-12492]
    pop ebx
    sub ax, 4096
    fldpi
    fsqrt
    fstp st0
    push si
    push si
    call strict near x4
    jmp strict near x5
x4:
    add ax, [es:word 46849]
    add ax, 1
    mov ax, [fs:word 54]
    and bp, 4096
    ret 4
x5:
    mov edx, 0x6000
    fnstsw ax
    and ax, 0x38FF
    mov [gs:word 19058], cx
    jp strict near x6
    add [gs:word 24704], bp
    mov [gs:edx*2-44930], bx
    movsx edi, byte [word 13152]
x6:
    int 49
    dw 0x8C5
b4:
    fmulp st1, st0
    lea bp, [word 63666]
    adc bh, [es:bp+18254]
    add sp, [fs:esp-14064]
    push edx
    mov eax, [ds:bp-7462]
    pop esi
    xor eax, edi
    mov di, 0x1020
    mov sp, di
    push esp
    pop esi
    add dx, -4
    movzx esi, byte [es:bp+si-18642]
    xor bp, 89
    mov di, [es:bp+di+9685]
    int 49
    dw 0x8C5
    jmp strict near b5 + 0
    times 22 db 0xCC
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
b5:
    adc [es:bp+22291], bp
    add si, 4
    imul bx, [gs:word 32054], 13154
    mov di, 0xB61
    mov si, 0x1B60
    mov cx, 5
x7:
    mov ax, [di+8]
    mov [si+8], ax
    mov ax, [di+8]
    mov [si-4], ax
    add di, 4
    add si, 4
    dec cx
    jnz strict near x7
    mov ax, 0x1B70
    mov bh, [es:si+25744]
    int 49
    dw 0x8D4
    jmp strict near b6 + 0
    times 17 db 0xCC
b6:
    sar word [gs:bp+di+18022], 1
    mov ah, 61
    sahf
    shld cx, dx, 3
    mov ecx, [fs:di+13509]
    cmp bp, [ecx-13]
    mov bx, 0x1B74
    mov si, 0xB6F
    mov cx, 8
x8:
    mov al, [bx+4]
    mov al, [bx+8]
    add [si+1], ax
    add bx, 2
    add si, 2
    dec cx
    jnz strict near x8
    cmp si, dx
    adc dl, ah
    sbb ax, [gs:bp+si+7191]
    cmp dl, [gs:bx-6908]
    int 49
    dw 0x8D5
    jmp word 0x9000:b7
b7:
    mov bp, 0xBFF8
    shld edi, eax, 4
    mov bx, 0x309B
    xlatb
    test di, si
    movsx ebx, word [es:si+24185]
    push word [si-128]
    pop word [gs:si+13567]
    int 49
    dw 0x8C5
    jmp word [fs:ecx+16446]
b8:
    fst dword [ecx+ecx*2+2815]
    fldpi
    fsqrt
    fstp st0
    mov byte [word 2942], -96
    push ax
    call word [fs:bp-24504]
    jmp strict near x10
x9:
    rol bx, 1
    xor esi, [gs:bp+si+19705]
    xor si, [es:ecx+53249]
    ret 2
x10:
    xor bx, [es:bp+27102]
    mov ebx, [es:bp+8201]
    rol eax, 4
    mov ebp, 0xFF
    int 49
    dw 0xC5
    jmp word 0x8000:b9
    times 8 db 0xCC
b9:
    mov [es:bp+5123], ax
    mov cx, 0x7002
    xadd [es:ebp+24349], ah
    and si, bp
    mov word [gs:bp+6435], 20055
    mov dx, [fs:bp+16195]
    bswap esi
    mov ah, 161
    sahf
    movsx edi, byte [ds:bp+3]
    int 49
    dw 0x8D5
    jmp word 0x9000:b10
b10:
    mov cx, 5
    shl word [ds:bp+2], cl
    mov word [ds:bp+10863], -69
    inc byte [es:bp+1175]
    lea eax, [bp+24329]
    mov [ds:bp+3], cx
    not ax
    mov word [gs:bp-31408], 4506
    int 49
    dw 0x8D5
    push word 0x3A02
    push word 0xB000
    push word b11
    iretw
b11:
    lgs edx, [fs:eax*2-53231]
    cmp bx, bp
    cmp si, 16384
    mov sp, [fs:bp+12038]
    push si
    mov bx, [eax+ebp*8-23675]
    lds di, [fs:bp+12040]
    movsx esi, word [di]
    push dx
    mov cx, [ss:di+3839]
    pop bx
    lahf
    mov esp, [fs:dword 12301]
    pushaw
    popaw
    int 49
    dw 0x8D5
    jmp strict near b12 + 0
b12:
    sub dx, [di-2]
    shl si, 1
    and cx, -44
    mov byte [ds:ebp*4-761], 23
    jg strict near x11
    add [es:word 45055], ch
    btr word [word 56712], 11
    mov byte [ecx-2], 39
x11:
    shr edx, 19
    lea di, [word 925]
    adc bl, dl
    mov ss, word [fs:bp+di+11125]
    mov sp, 0xECF6
    push bp
    pop dx
    sub ax, ax
    pop ax
    pop bp
    pop cx
    pop si
    int 49
    dw 0x8D5
    jmp word 0x9000:b13
    times 16 db 0xCC
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b13:
    fadd dword [ss:di+14672]
    shr word [es:di-19837], 2
    popad
    push ax
    call word [fs:word 28696]
    jmp strict near x13
x12:
    cmpxchg [esp-49192], bx
    ret 2
x13:
    lea ax, [word 40320]
    mov cx, [fs:word 12314]
    add ecx, 1
    jle strict near x14
    shrd di, ax, 8
    mov bx, [fs:word 4124]
x14:
    fidiv word [word 40320]
    mov sp, [fs:word 28702]
    popaw
    int 49
    dw 0xC5
    jmp word [fs:dword 4131]
b14:
    mov ebx, esi
    fld dword [dword 56700]
    mov [word 48512], bp
    mov ecx, 0xED7E
    jc strict near x15
    mov si, [ecx+ecx*4-258285]
    mov di, 403
    btr word [es:di-29075], di
    cmp edi, -89
    sets ch
x15:
    push word 0xD3BA
    pop es
    push word 0x3AC3
    popfw
    jc strict near x16
    inc esi
    mov di, 0xA458
    mov [word 42072], di
x16:
    push word 0xDFF0
    pop ss
    mov sp, 0x8104
    pushad
    mov eax, 2147483648
    popad
    int 49
    dw 0x8D5
    jmp strict near b15 + 0
b15:
    mov bx, 0xDD78
    mov si, 0xED78
    mov cx, 8
x17:
    cmp [si-4], ax
    fild word [bx+1]
    fistp dword [si+4]
    inc word [si-4]
    add bx, 1
    add si, 4
    dec cx
    jnz strict near x17
    call strict near x18
    jmp strict near x19
x18:
    movzx eax, word [word 15742]
    ret
x19:
    fmulp st1, st0
    mov edx, [dword 21387]
    mov si, 0xFD80
    mov di, 0x3D84
    mov cx, 8
x20:
    movzx eax, byte [si+4]
    mov [di], al
    add si, 2
    add di, 4
    dec cx
    jnz strict near x20
    cmp edi, -65
    lahf
    fild qword [di-16280]
    sub ax, [bx+si-32152]
    mov bx, 0x3DA6
    push dx
    push di
    call word far [fs:di-3455]
    jmp strict near x22
x21:
    mov [si+16366], cx
    sbb bl, dh
    mov esi, [fs:si+4761]
    retf 4
x22:
    int 49
    dw 0x8D5
    push word 0x3252
    push word 0xB000
    push word b16
    iretw
b16:
    shl bl, 1
    push dword [di-8230]
    pop dword [dword 15792]
    fldl2e
    sbb word [si-13012], -28
    lea esi, [di-3229]
    mov byte [gs:si-11046], 53
    mov dx, [word 56702]
    mov [di+132], bp
    int 49
    dw 0x8D5
    js strict near b17 + 0
    jns strict near b17 + 0
b17:
    ja strict near x23
    xchg si, di
    add bx, [si-3229]
x23:
    fild word [word 35136]
    dec dword [dword 40324]
    shld di, si, 4
    mov bx, 0xBF6E
    xlatb
    add edx, 1945792419
    mov si, di
    pushaw
    popaw
    jge short x24
    test si, bx
x24:
    sub bx, 4
    lfs bx, [fs:esp-12503]
    adc [bx+8], eax
    int 49
    dw 0x8D5
    jmp word 0x8000:b18
    times 9 db 0xCC
b18:
    fldz
    mov ecx, 0xFFFF
    mov edx, 0
    div ecx
    mov cl, 1
    sar dh, cl
    mov dx, [fs:dword 28753]
    shl word [bx+30503], 5
    int 49
    dw 0xC5
    jmp word [fs:bx-4108]
    times 7 db 0xCC
b19:
    add si, 4096
    fsubp st1, st0
    jnc short x25
    sub [bx+21777], dl
x25:
    or [bx-3259], ebp
    movzx edi, word [bx-4827]
    not word [bx-4833]
    shr byte [word 24683], 1
    sbb si, 2
    mov si, 0xCDA0
    mov di, 0xAE7D
    mov cx, 8
    std
    repe cmpsd
    cld
    js short x26
    mov word [es:bx+13313], 14530
x26:
    or bp, bx
    neg dword [word 23934]
    int 49
    dw 0x8D5
    jmp word [fs:dword 4181]
    times 15 db 0xCC
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b20:
    mov bx, [dword 4236]
    fmulp st1, st0
    mov ebx, 0xA660
    mov si, [ebx+16]
    shl word [bx+4], 2
    jz strict near x27
    or eax, [ebx-29892]
    mov word [bx+30495], 7704
x27:
    mov si, 0x745F
    mov di, 0x9469
    mov cx, 8
    std
    es rep lodsb
    cld
    jc strict near x28
    mov ch, [word 29847]
x28:
    or word [bx+di-32075], 6915
    mov cx, [fs:word 20567]
    int 49
    dw 0x8C5
    jmp word [fs:bx+si+13733]
b21:
    add ebx, -77
    xor cx, [bx+di+25347]
    pushad
    mov ebp, 2147483647
    popad
    add word [bx-12720], 13
    dec dword [bx+di+27555]
    mov [gs:bx+26263], si
    mov [es:bx-7872], esi
    int 49
    dw 0x8D5
    jmp strict near b22 + 0
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
b22:
    lgs di, [fs:si-25592]
    mov ebx, [di+14037]
    or [di+14041], eax
    push word [gs:si-27467]
    mov edi, [fs:si-9203]
    mov [gs:si+29252], bx
    mov ss, word [fs:si-1007]
    mov esp, 0x293BFEC
    push ecx
    pop edi
    add sp, [fs:si-9193]
    pushad
    popad
    push si
    push dx
    call word [fs:si-17383]
    jmp strict near x30
x29:
    lock xadd [gs:dword 39180], bx
    mov bx, 0x0
    ret 4
x30:
    mov ax, [bx+29782]
    jnc strict near x31
    xor eax, 101
    mov edx, [fs:bx+4210]
x31:
    int 49
    dw 0x8C5
    push word 0xB000
    push word b23
    retf
    times 20 db 0xCC
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b23:
    ror al, 1
    sbb esi, [es:bx+29788]
    lea esp, [esp-8]
    mov si, 0xD83
    mov di, 0x845F
    mov cx, 1
    rep stosb
    mov [gs:dword 43279], dx
    call word 0xA000:x32
    jmp strict near x33
x32:
    shrd di, cx, 2
    or [si-2381], di
    retf
x33:
    int 49
    dw 0x8C5
    mov di, b24
    jmp di
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b24:
    mov bp, [fs:si+8947]
    adc cx, bx
    mov dx, [gs:bp+si-17531]
    cmp [gs:bx+si+22427], si
    mov esi, 0x7D7F
    mov edi, 0x2A29
    mov ecx, 4
    a32 scasd
    mov bx, 0x5F9A
    int 49
    dw 0x8D5
    jmp strict near b25 + 0
    times 9 db 0xCC
b25:
    jle strict near x34
    mov ebx, [fs:bx+si+29536]
x34:
    mov si, 0xED78
    mov di, 0x6454
    mov cx, 2
    cmpsd
    add si, si
    sub sp, -24586
    push word 92
    mov bp, [si-30365]
    pushaw
    popaw
    int 49
    dw 0x8D5
    push word 0x3246
    push word 0xA000
    push word b26
    iretw
b26:
    mov [es:si+30432], eax
    fldpi
    fcos
    fstp st0
    push bx
    mov si, [ss:esi-6922]
    pop di
    lea esp, [esp+8]
    and si, [word 35241]
    mov ebp, [word 23968]
    int 49
    dw 0x8C5
    push word 0x8000
    push word b27
    retf
    times 16 db 0xCC
b27:
    int 53
    fdivr qword [gs:word 6408]
    fnsave [word 48496]
    mov di, 0x6B6F
    frstor [di+20993]
    mov di, 0x3450
    mov cx, 27
    mov eax, 0xFFFFFFFE
    rep stosd
    mov si, 0x8D9B
    mov di, 0x247F
    mov cx, [fs:di-5120]
    std
    rep stosd
    cld
    mov bx, [fs:si-15642]
    fisub word [bx+si+29283]
    or bh, cl
    mov si, 0xB5FF
    mov si, 0x3570
    mov ax, 57
    bts word [di+4237], ax
    mov [di+4365], dx
    int 49
    dw 0x1
    jmp word [fs:word 12422]
    times 7 db 0xCC
b28:
    inc dword [di+4365]
    mov [di+4429], bx
    fild qword [gs:di+25775]
    enter 0, 0
    mov [gs:bp+si+13223], edx
    leave
    mov cx, [gs:si+928]
    fstp qword [si-4362]
    and [dword 58110], di
    mov [si], edi
    mov esp, [fs:di+19493]
    lea esp, [esp-8]
    int 49
    dw 0x8C5
    jmp strict near b29 + 0
    times 19 db 0xCC
b29:
    lock cmpxchg [gs:di+24216], al
    lea si, [si+124]
    sub cx, ax
    mov word [si-2160], -6
    xor ax, [si+3]
    lds ecx, [fs:si-1376]
    push dword 0x3293
    popfd
    lss esp, [fs:si+6822]
    pushfd
    popfd
    cmp bx, di
    mov dx, 46
    bts word [di+4497], dx
    int 49
    dw 0x1
    jmp word far [fs:si-1364]
    times 17 db 0xCC
b30:
    mov sp, [fs:si+6832]
    cmp edi, eax
    pushfw
    popfw
    mov dword [di+64], 50
    mov bp, 0xDFF0
    mov ss, bp
    mov esp, 0x5124
    lea esp, [esp-4]
    dec di
    sbb dx, di
    push dword 0x3287
    popfd
    pushfd
    popfd
    mov [gs:si-7390], cx
    int 49
    dw 0x8D5
    push word 0xA000
    push word b31
    retf
    times 20 db 0xCC
b31:
    push cx
    movsx edi, byte [di+15101]
    sub bp, 16384
    mov si, 51
    bts word [gs:bp+si-17580], si
    mov ecx, [fs:si+12395]
    lds cx, [fs:ecx*4-249040]
    int 49
    dw 0x1
    mov cx, b32
    jmp cx
b32:
    mov bx, 0x3650
    mov di, 0x4650
    mov cx, 8
x35:
    fild word [bx]
    fistp dword [di-4]
    mov [di+1], al
    mov [di], al
    add bx, 4
    dec cx
    jnz strict near x35
    push word [bx]
    pop word [dword 53]
    movsx ecx, word [bx-24425]
    mov gs, word [fs:bp+si+28805]
    push word [dword 34384]
    int 49
    dw 0x8D4
    jmp word [fs:bp+28858]
    times 7 db 0xCC
    times ((((0x1000 - 38 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 38 - ($ - $$)) & 0xFFF) : 0) nop
b33:
    call strict near x36
    jmp strict near x37
x36:
    cmp dword [bx+si+26973], 1897284716
    ret
x37:
    push si
    push dx
    call word far [fs:bp+di-30100]
    jmp strict near x39
x38:
    mov [ds:bp-22928], dx
    movzx ebx, word [di+8196]
    lea bp, [dword 1624]
    retf 4
x39:
    push cx
    push si
    call word far [fs:esp-8294]
    jmp strict near x41
x40:
    movzx esi, word [dword 1624]
    retf 4
x41:
    mov si, 0x9647
    mov di, 0x2450
    mov cx, [fs:word 20662]
    repne scasw
    sbb [dword 38478], bp
    fmul dword [ds:bp+si+27081]
    jg short x42
    imul word [ds:bp+132]
x42:
    int 49
    dw 0x801
    jmp strict near b34 + 0
    times 7 db 0xCC
b34:
    sub bp, 2
    push word 0xF000
    pop fs
    sbb [es:si+28193], ax
    adc ah, [ds:bp-17736]
    mov bx, 0x4728
    xlatb
    jl strict near x43
    sub [gs:word 46316], bx
x43:
    lds si, [fs:bp+si+29691]
    mov [dword 1746], ch
    mov [bx+si-32127], ecx
    int 49
    dw 0x8D5
    mov ax, b35
    jmp ax
b35:
    push word 0xC230
    pop es
    lds eax, [fs:bp+si-11281]
    mov cx, [fs:bx+si+21283]
    fld dword [ds:bp+si-1558]
    mov bx, 3777
    bt word [bx+si+8388], bx
    mov cx, 0x1
    mov dx, 0
    div cx
    xadd [si+2], ax
    fistp dword [bx-30694]
    mov [si+3974], edi
    jg strict near x44
    test bx, bp
x44:
    lea si, [bx+si-3777]
    int 49
    dw 0x8C5
    jmp word [fs:esp-8312]
b36:
    sbb ax, -4
    mov [bx+si-3769], cl
    mov bx, 0x965B
    int 49
    dw 0x8D5
    jmp word far [fs:bx-26037]
b37:
    push cx
    mov ax, [ss:bx-17729]
    shr word [gs:bp-15702], 4
    mov dx, 0x0
    lea ebp, [bp+si+12370]
    rcl cx, 1
    movzx esi, word [es:bp+si+14761]
    int 49
    dw 0x8C5
    jmp strict near b38 + 0
b38:
    mov cx, 2
    sar bp, cl
    xadd [bx+16], ebx
    mov [word 36722], ch
    add dx, [word 50656]
    push si
    push si
    call word 0xA000:x45
    jmp strict near x46
x45:
    shld word [word 54784], si, 1
    retf 4
x46:
    or cx, [es:word 56055]
    mov [word 24016], di
    mov si, 0xE5E1
    mov di, 0x4CFE
    mov cx, 1
    rep lodsw
    mov al, [word 34273]
    mov si, 0x755C
    mov di, 0x1C7C
    mov cx, 33
    cmpsd
    int 49
    dw 0x8D5
    mov si, b39
    jmp si
    times 23 db 0xCC
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b39:
    movsx eax, word [di-11952]
    mov ah, [ds:dword 38368]
    push ebx
    pop esi
    sub edx, -112
    add ch, [es:di+28808]
    sub ax, 4
    int 49
    dw 0x8D5
    jmp word far [fs:di+21548]
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b40:
    mov bx, 0x75C8
    mov si, 0xF5DF
    mov cx, 8
x47:
    mov eax, [bx+4]
    mov [si-4], eax
    movzx eax, byte [bx-4]
    add bx, 4
    add si, 4
    dec cx
    jnz strict near x47
    fstp tword [dword 63099]
    cbw
    mov eax, [bx]
    sub ax, 2
    sub [gs:bx+3858], si
    mov di, [dword 30184]
    mov [bx+si+14839], bp
    mov gs, word [fs:bx-17720]
    inc word [gs:bx-21972]
    int 49
    dw 0x8D5
    push word 0x3247
    push word 0xA000
    push word b41
    iretw
    times 12 db 0xCC
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b41:
    mov [dword 62944], ah
    mov ds, word [fs:bx-17718]
    mov ax, 164
    bound ax, [fs:bx-9523]
    mov cl, 4
    rcr di, cl
    mov bx, 0xE47C
    xlatb
    mov byte [bx-1], -35
    call word 0x9000:x48
    jmp strict near x49
x48:
    mov word [si+124], 14179
    bts word [gs:bx+si+2577], 8
    btc dword [bx+si+7044], 27
    retf
x49:
    mov gs, word [fs:bx+si-27074]
    jnc strict near x50
    bt word [si-9735], 6
    mov di, 0x2
x50:
    cmp si, dx
    jge short x51
    cmp ebx, 4
x51:
    movzx edx, byte [bx-27091]
    int 49
    dw 0x8D5
    jmp strict near b42 + 0
b42:
    sub dl, [dword 58494]
    push si
    call strict near x52
    jmp strict near x53
x52:
    push esp
    pop esi
    adc [es:bx+si-29710], ebx
    ret 2
x53:
    mov si, 0x200C
    mov di, 0x9D18
    mov cx, 7
    std
    rep stosd
    cld
    inc bp
    enter 8, 0
    mov [dword 40312], ebx
    leave
    cwde
    mov cx, 0x2
    sub bp, [si-24587]
    int 49
    dw 0x8D5
    jmp word far [fs:bx+di-28859]
    times 1 db 0xCC
    times ((((0x1000 - 26 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 26 - ($ - $$)) & 0xFFF) : 0) nop
b43:
    mov [bx+si-32619], bh
    mov bp, [fs:bx+di-4279]
    or [esi+50352], ax
    fld tword [es:bx+di+23432]
    push ax
    call strict near x54
    jmp strict near x55
x54:
    add [esi+32048], si
    mov cx, 5
    rcl dword [bx+di-24938], cl
    mov dword [ds:bp+di-31232], 0xFFFF
    xor edx, edx
    div dword [bx-9348]
    ret 2
x55:
    mov si, 0x9CFC
    neg si
    lahf
    mov si, [fs:esi-12865]
    push bp
    pop dx
    mov si, 0xF025
    mov di, 0xED10
    mov cx, 9
    std
    stosd
    cld
    int 49
    dw 0x8D5
    jmp strict near b44 + 0
    times 1 db 0xCC
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
b44:
    push word 0xE000
    pop ss
    mov sp, 0x4FFC
    push esp
    pop ebx
    mov esp, [fs:bp-27703]
    push esp
    pop edx
    mul word [edx+44300]
    mov bx, 0x9D3C
    mov ds, word [fs:bx+si-15512]
    int 49
    dw 0x801
    jmp strict near b45 + 0
    times 6 db 0xCC
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b45:
    mov si, 0x5FF1
    mov di, 0x6D00
    mov cx, 0
    std
    rep stosd
    cld
    mov ecx, [fs:bx-19569]
    int 52
    sar byte [bx+si-24565], 1
    lgs ax, [fs:bp+si+13285]
    mov ecx, 0x1FF1
    call word far [fs:bx-11366]
    jmp strict near x57
x56:
    mov cx, 0xFFFF
    mov dx, 0
    div cx
    xor word [di+12284], -110
    retf
x57:
    add [ebx-12752], ah
    mov bp, 0xFFFF
    mov [bx-27953], cx
    call word [fs:bx-11362]
    jmp strict near x59
x58:
    or di, 27
    adc bl, dl
    mov [gs:bp+si+8239], cx
    ret
x59:
    push cx
    pop ax
    int 49
    dw 0x8D5
    jmp strict near b46 + 0
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
b46:
    mov bx, 0x6D1F
    mov bx, 0xF4CA
    xlatb
    jg strict near x60
    or dx, 93
x60:
    movsx edx, word [bx+di-27927]
    push dword 0x9003
    pop esp
    push bp
    mov si, [ss:bx+di+11804]
    pop dx
    mov ax, x61
    call ax
    jmp strict near x62
x61:
    mov cx, 0xF4CA
    ret
x62:
    int 49
    dw 0x8C5
    jmp strict near b47 + 0
b47:
    cmp dl, dl
    fstp qword [es:bx+si-8927]
    mov si, 0x5FD4
    mov di, 0xD03
    mov cx, 7
    repne cmpsd
    shrd word [es:bp-8936], bp, 12
    cmpxchg [gs:bp-16363], di
    cmp word [bx-10392], -56
    int 49
    dw 0x8D5
    jmp strict near b48 + 0
b48:
    shld ebp, edx, 5
    fldpi
    fcos
    fstp st0
    mov byte [es:bx-8932], 112
    call word [fs:bx+31762]
    jmp strict near x64
x63:
    mov si, 0xF4CE
    mov bp, 0xFF
    dec bp
    adc ch, dl
    ret
x64:
    sub dword [gs:dword 29930], 1354513521
    and ax, [bx+3125]
    int 49
    dw 0x8C5
    push word b49
    ret
b49:
    btc eax, 29
    cmp word [ds:bp+24308], 26858
    mov bp, [fs:bp+4064]
    lock sub word [bx-29915], 80
    adc dx, 124
    dec ax
    int 49
    dw 0x8D5
    jmp word [fs:bx+23577]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b50:
    mov ebx, [fs:dword 28901]
    call word [fs:ebx+ebx*8+26619]
    jmp strict near x66
x65:
    and bx, dx
    xchg bx, [si-5350]
    mov ax, [fs:word 4331]
    add si, [ds:bp]
    ret
x66:
    xor bl, [ds:bp-23868]
    push edx
    pop eax
    int 49
    dw 0x8C5
    jmp strict near b51 + 0
    times 5 db 0xCC
b51:
    ja short x67
    test word [es:bp-21503], -93
x67:
    lds edx, [fs:esp-24342]
    mov [ds:bp-5343], cl
    jo short x68
    mov edi, 0x8000
x68:
    mov si, 0xBC10
    mov bx, 0xCC24
    mov cx, 3
x69:
    shl word [bx+1], 1
    xor [si], ax
    mov ax, [si+8]
    mov [bx+4], ax
    add si, 12
    add bx, 16
    dec cx
    jnz strict near x69
    mov ecx, 0xD87B
    fld dword [es:bx+si-23435]
    int 49
    dw 0x8D4
    jmp strict near b52 + 0
b52:
    mov ebx, [fs:bx-31585]
    rol dl, 1
    mov di, [fs:dword 28919]
    mov dx, 0x0
    push word 0xE97D
    pop fs
    int 49
    dw 0x8D5
    jmp strict near b53 + 0
b53:
    mov sp, 0xCFFE
    push dx
    mov dx, [ss:si+5064]
    pop cx
    pushfd
    popfd
    adc bp, dx
    mov [bx+29072], bp
    mov cx, 0x8001
    mov dx, 0
    div cx
    int 49
    dw 0x0
    jmp word 0xA000:b54
b54:
    shrd word [bx+si+9060], bx, 4
    bts dword [es:word 2956], 23
    add edi, 0
    jg strict near x70
    lock add byte [word 45041], 68
x70:
    mov [bx+si+28658], ah
    jo strict near x71
    mov ax, 0xDF95
    btr dword [es:ecx-6344], 18
    or [bx+3098], al
x71:
    int 49
    dw 0x8C5
    jmp strict near b55 + 0
b55:
    fiadd word [di-9046]
    add edx, 0
    lahf
    jbe strict near x72
    cwde
    mov ch, [es:dword 8172]
    xor [bx+si-14], edx
x72:
    mov ax, [fs:bx-9938]
    ror word [es:ebx*2+16966], 1
    push word [es:bx+19714]
    pop word [bx+di+8298]
    push word 0xCADC
    pop es
    mov ds, word [fs:si-17158]
    test bx, bp
    mov gs, word [fs:ebx+39218]
    mov di, 0x82
    int 49
    dw 0x8C5
    push word b56
    ret
b56:
    jl strict near x73
    mov [bx+di+16256], si
    inc word [bx+si-23604]
    mov ax, 0x184D
x73:
    shl dx, 1
    jge strict near x74
    rcl byte [es:bx+si-6642], 7
x74:
    call word far [fs:bx+si-8957]
    jmp strict near x76
x75:
    test [es:word 21066], dx
    mov ch, [ebx+35963]
    mov edx, [si-3127]
    lea dx, [bx+21057]
    retf
x76:
    mov dx, 0x1
    mov edi, [bx-28673]
    push dword 82
    fst dword [si-7220]
    inc ax
    mov ecx, [fs:bx-18116]
    mov cl, 15
    ror word [ebx+48198], cl
    mov cx, 0xFFD
    int 49
    dw 0xD5
    jmp word 0x9000:b57
    times 1 db 0xCC
b57:
    fnstsw ax
    and ax, 0x38FF
    lds cx, [fs:ebx+39235]
    mov byte [bx+si-2], 103
    mov si, [fs:word 55621]
    int 49
    dw 0x8C5
    push word 0x3AD7
    push word 0xB000
    push word b58
    iretw
b58:
    cbw
    lea esp, [esp-2]
    inc word [bx+si-27700]
    mov [bx+si+126], ch
    lea bx, [bx-8190]
    mov word [ebx+ebx*8+131080], 26030
    lea esp, [ebx+57342]
    push di
    pop di
    int 49
    dw 0x8D5
    jz strict near b59 + 0
    jnz strict near b59 + 0
b59:
    mov si, 0x4001
    xchg sp, si
    pushfw
    popfw
    test [ebx+40968], ebx
    lgs si, [fs:bx-26297]
    mov bp, [bx+si+8192]
    add al, bl
    mov cx, 0x3
    mov dx, 0
    div cx
    push word 0xC204
    pop ds
    lock add [dword 64531], ax
    push esp
    pop ecx
    int 49
    dw 0x8D5
    push word 0x9000
    push word b60
    retf
    times 12 db 0xCC
b60:
    fldcw word [fs:ecx+31051]
    test byte [bx+si+8196], 83
    xchg dh, [bx+si+16319]
    mov si, 0x8000
    mov ebx, eax
    mov cx, 1
    shl dword [word 32768], cl
    mov si, [fs:word 39246]
    mov bx, 0x20C0
    mov di, 0x7FB8
    mov cx, 3
x77:
    mov dword [di], 0x55
    mov [di+4], al
    add bx, -4
    add di, 4
    dec cx
    jnz strict near x77
    mov di, 0x7FB8
    mov bx, 0xFB8
    mov cx, 5
x78:
    mov [bx], al
    mov dword [bx], 0x55
    fild dword [di-4]
    fistp dword [bx+8]
    add di, 2
    add bx, 4
    dec cx
    jnz strict near x78
    mov [bx+28740], si
    int 49
    dw 0x8D4
    jmp strict near b61 + 0
    times 14 db 0xCC
    times ((((0x1000 - 44 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 44 - ($ - $$)) & 0xFFF) : 0) nop
b61:
    call strict near x79
    jmp strict near x80
x79:
    mov [bx+8180], cx
    ret
x80:
    xor di, [word 32706]
    mov bp, [si+12]
    movsx ebx, word [bx]
    xchg si, [ecx+32777]
    push di
    push dx
    call word [fs:word 47440]
    jmp strict near x82
x81:
    and dx, [gs:word 54319]
    movzx bp, byte [word 24514]
    sub ax, [word 24508]
    ret 4
x82:
    int 49
    dw 0x8D5
    jmp word [fs:word 31058]
    times 14 db 0xCC
b62:
    fnsave [es:ecx+45612]
    frstor [gs:word 50204]
    mov di, 0xB22C
    mov cx, 27
    mov eax, 0x0
    rep stosd
    shl dh, 1
    mov di, 0x1002
    mov sp, di
    cmp ecx, eax
    pushfd
    popfd
    les di, [fs:word 55638]
    mov bx, [fs:di-14008]
    mov [es:bx-5388], cx
    cmp [bx+di-4114], bx
    mov si, 0x7F8D
    mov bx, 0x3FC0
    mov cx, 17
x83:
    fild word [si-4]
    fistp dword [bx]
    mov al, [si]
    inc word [bx]
    add si, 2
    add bx, 2
    dec cx
    jnz strict near x83
    and bx, bp
    int 49
    dw 0x8C5
b63:
    cmp ebx, esi
    pushfw
    popfw
    mov sp, [fs:word 39260]
    db 0x66
    enter 16, 0
    mov [ecx+32695], eax
    db 0x66
    leave
    lea ax, [ecx+53184]
    mov ebx, [di+24283]
    fnstcw word [ds:ecx*4+51815]
    lfs ax, [fs:di-13997]
    push dx
    call word 0xA000:x84
    jmp strict near x85
x84:
    mov edi, 3519
    bts dword [si-24563], edi
    sub eax, 4096
    retf 2
x85:
    mov cx, 8
    bt word [di+29168], cx
    test [es:si+8657], ah
    movzx edx, word [es:si-24754]
    xor ebx, 16384
    int 49
    dw 0x8C5
    mov di, b64
    jmp di
    times ((((0x1000 - 38 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 38 - ($ - $$)) & 0xFFF) : 0) nop
b64:
    mov dword [ecx+32679], 51
    call word [fs:si-11894]
    jmp strict near x87
x86:
    lea bp, [si+17537]
    mov [ecx+ecx*2+32659], cx
    xadd [es:ecx+22952], edx
    ret
x87:
    js strict near x88
    bt word [es:bp+si-23117], 12
    and [ds:bp+1], ah
x88:
    xor word [ds:bp+si-5159], -76
    mov esi, 0x4FBE
    mov edi, 0x598E
    mov ecx, 8
    std
    a32 rep stosw
    cld
    mov [ds:bp+si+17932], ah
    adc bx, 16384
    mov edi, [es:bp+di-21536]
    mov esi, 0x7002
    int 49
    dw 0x8D5
    mov dx, b65
    jmp dx
    times 16 db 0xCC
b65:
    add esi, 2
    fild dword [ds:bp+si-13436]
    mov [ds:esi*2-31572], bp
    movzx esi, byte [ds:bp+16]
    mov si, 0x7FB4
    mov di, 0x298F
    mov cx, 2
    rep stosd
    movzx ecx, byte [si-21921]
    mov ecx, 0xFFFFFFFE
    int 49
    dw 0x8D5
b66:
    cmp dx, -4
    shl ebx, 6
    test di, cx
    fild word [si-22042]
    sbb [si+17596], dl
    mov ax, 0xD73E
    xor [di+12], esi
    mov ecx, [es:si+14814]
    jz short x89
    movsx edi, word [di]
x89:
    mov esi, [es:bp+si-23123]
    mov si, 0xA151
    mov di, 0x8990
    mov cx, 100
    std
    rep movsd
    cld
    int 49
    dw 0x8C5
    push word 0xB000
    push word b67
    retf
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b67:
    mov ebp, 0x7F
    and si, 1
    int 51
    mov si, x90
    call si
    jmp strict near x91
x90:
    lea di, [bp+di+21584]
    movsx esi, word [ds:bp+di+29389]
    xchg edx, [ds:bp+di-115]
    ret
x91:
    mov si, 0x2FBC
    mov di, 0xB991
    mov cx, [fs:si+16769]
    rep movsd
    mov ebp, 0xB99D
    push ax
    mov bx, [ss:si+16434]
    pop cx
    mov di, [es:bx+di-14067]
    mov cx, 0xFFFF
    xor di, [es:si+13765]
    mov ss, word [fs:bx+si+2617]
    mov sp, 0xD014
    int 49
    dw 0x8C5
    jmp strict near b68 + 0
b68:
    mov si, 0x7010
    xchg sp, si
    pushaw
    popaw
    mov esi, 0xEFB0
    mov edi, 0x1993
    mov ecx, 4
    a32 repne scasd
    mov esi, 632
    bts dword [gs:bx+si+6774], esi
    mov [gs:bx+si-30088], cl
    sub ecx, [word 37987]
    lea di, [bp+si+31841]
    or dh, [word 36799]
    int 49
    dw 0x8C5
    push word b69
    ret
b69:
    not word [es:word 10642]
    push si
    pop si
    mov [di+22346], edi
    mov [di+30534], eax
    mov al, [es:bx+di-13862]
    test [bx+di-14390], si
    int 49
    dw 0x8C5
    jmp strict near b70 + 0
    times 4 db 0xCC
b70:
    fnsave [es:bx+di+2460]
    mov edi, 0xB9DD
    frstor [es:esi+5848]
    mov di, 0x1950
    mov cx, 27
    mov eax, 0x2
    rep stosd
    push word 100
    pushad
    popad
    call word far [fs:bp+di+15850]
    jmp strict near x93
x92:
    mov word [word 20424], 15024
    retf
x93:
    mov edx, [di-5955]
    push word [es:bx+598]
    pop word [bx+si-518]
    and di, ax
    inc cx
    dec si
    not byte [bx+si-8216]
    jns short x94
    mov ax, 0x4FED
x94:
    mov esi, 0x8F9E
    mov edi, 0x4820
    mov ecx, [fs:bx+si-5525]
    a32 rep stosd
    int 49
    dw 0x8D5
    jmp word 0x8000:b71
b71:
    push bx
    pop dx
    mov edi, [fs:bx+di+20909]
    jle strict near x95
    adc eax, [es:word 51597]
    lea dx, [word 36890]
    mov word [edi-1], -65
x95:
    mov [bx+si-22296], edi
    fild word [bx+27964]
    fbstp  [esi+66]
    pushfd
    popfd
    mov esi, 0x4DDB
    mov edi, 0x898E
    mov ecx, 4
    a32 rep stosw
    lea di, [si+30062]
    int 49
    dw 0x8D5
    jmp word 0xA000:b72
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b72:
    fld qword [bx+si-25037]
    shld dx, bp, 1
    sub [ds:bp+si-12334], dx
    mov di, 0x26
    sbb dword [ds:bp+di+9717], 10
    pushaw
    popaw
    mov si, 0x8F5B
    mov di, 0x7990
    mov cx, [fs:esi-15884]
    lodsw
    jge short x96
    mov bp, 0x6F8F
x96:
    mov si, [fs:edi-10303]
    fninit
    int 49
    dw 0x8D5
    jmp word far [fs:si-28267]
    times 3 db 0xCC
b73:
    mov dword [edi-6611], 2087647931
    fild dword [bx+di-31120]
    or [es:si+34], di
    mov edi, 0xD73E
    mov edi, [word 10654]
    int 49
    dw 0x8C5
    jmp strict near b74 + 0
    times 2 db 0xCC
b74:
    push dx
    push cx
    call strict near x97
    jmp strict near x98
x97:
    add [si+8], ecx
    push bp
    mov bx, [ss:bx-26424]
    pop ax
    ret 4
x98:
    mov cx, [fs:si-3684]
    mov [es:si+28563], bx
    fldl2e
    neg byte [esi-4096]
    mov word [si], -1
    js short x99
    mov bp, 24
    bts word [si+16], bp
x99:
    mov si, 0xAFF3
    mov di, 0x9B1F
    mov cx, 100
    std
    movsd
    cld
    mov bx, [di+8]
    int 49
    dw 0x1
    mov bx, b75
    jmp bx
b75:
    mov bx, [esi+12241]
    mov edx, 0x9B1D
    fdivr qword [si+4049]
    fbstp  [es:word 14735]
    mov ax, x100
    call ax
    jmp strict near x101
x100:
    test al, al
    mov [es:si-1687], di
    mov ebx, [edx-37741]
    mov si, [es:di-16781]
    ret
x101:
    mov eax, 0x9000
    xchg esp, eax
    add ebp, 0
    pushfw
    popfw
    mov dx, 0xE010
    xchg sp, dx
    pushfd
    popfd
    push word 0x3AC2
    popfw
    sar ax, 4
    int 49
    dw 0xC5
    jmp strict near b76 + 0
b76:
    adc [es:ecx+39210], di
    inc cx
    neg edi
    mov word [es:word 6542], 118
    jo strict near x102
    mov ax, [word 57282]
x102:
    xchg ebp, [word 5383]
    fldpi
    fsqrt
    fstp st0
    push dword [word 32701]
    xadd [es:word 22927], di
    mov ebx, [es:word 22924]
    mov ss, word [fs:word 20832]
    mov sp, 0x3002
    pop word [word 28609]
    int 49
    dw 0x8D5
    jmp word 0x8000:b77
    times 3 db 0xCC
b77:
    lea si, [word 8124]
    test bp, bp
    add [si-4], ecx
    shr cx, 6
    mov di, 2818
    btc word [di+5306], di
    mov bx, 0xAFC4
    mov si, 0xE0C0
    mov cx, 2
x103:
    inc dword [si+4]
    inc dword [si+1]
    add bx, 2
    add si, 2
    dec cx
    jnz strict near x103
    mov ch, [bx+si+31482]
    int 49
    dw 0x8D4
    jmp word 0xA000:b78
    times ((((0x1000 - 30 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 30 - ($ - $$)) & 0xFFF) : 0) nop
b78:
    sub [bx+si-10450], dx
    mov dx, [bx+12412]
    push word 0x3A52
    popfw
    cmp ebx, edx
    mov bp, [esp+36856]
    xor bx, [dword 16318]
    add [di-10815], ecx
    int 49
    dw 0x8D5
    mov ax, b79
    jmp ax
b79:
    lea esp, [esp+2]
    mov si, 0xCFBF
    mov di, 0x1990
    mov cx, 9
    rep stosw
    pop cx
    pop dx
    mov bx, 0x2004
    xchg sp, bx
    push word [bx+di-6498]
    xor word [bx+si-12296], 14965
    pop dx
    pop dx
    pop bx
    pop di
    cmpxchg [es:esp+35206], dh
    int 49
    dw 0x8D5
    jmp strict near b80 + 0
    times 6 db 0xCC
b80:
    dec eax
    mov [es:si-30255], si
    mov cx, 0xCFBF
    push word 0xF000
    pop fs
    mov ecx, 0xCFC1
    push ebp
    pop ebx
    mov byte [si+64], -9
    cmp esi, -4
    mov bx, 0xAFB0
    mov di, 0xFB8
    mov cx, 17
x104:
    cmp [di-4], eax
    mov [di+8], al
    mov dword [di], 0x55
    add bx, 4
    dec cx
    jnz strict near x104
    int 49
    dw 0x8D4
    jmp strict near b81 + 0
b81:
    mov [si-8139], bp
    lds bp, [fs:ecx+ecx*2+20836]
    mov ax, [es:bx+6558]
    add ax, ax
    fadd dword [es:bx+12716]
    mov cl, 5
    ror word [ds:bp+si+12353], cl
    int 49
    dw 0xD5
    jmp word 0xB000:b82
b82:
    fchs
    mov eax, 0x86F7
    push di
    push ax
    call strict near x105
    jmp strict near x106
x105:
    mov dword [eax-132], 0x1
    xor edx, edx
    div dword [ds:bp+si+12225]
    ret 4
x106:
    mov [ds:bp+18636], cx
    cmp ebp, 16384
    fadd dword [es:bx+si+23005]
    fnsave [es:dword 39216]
    frstor [es:esp+31014]
    mov di, 0x9930
    mov cx, 27
    mov eax, 0xEB052FD9
    rep stosd
    int 49
    dw 0x8D5
    jmp word far [fs:di-18484]
b83:
    push word 31426
    mov dword [di-4781], -116
    mov bp, 14
    btr word [ds:bp+di-6], bp
    test [dword 51184], dh
    shr ebx, 1
    popad
    jle strict near x107
    clc
x107:
    mov ecx, [fs:word 12652]
    mov si, [es:word 18832]
    int 49
    dw 0x8C5
    jmp word [fs:word 4464]
b84:
    push word 0xD377
    pop es
    mov [word 40961], ebp
    pop di
    pop bp
    push dword 104
    lgs bx, [fs:ecx-3722]
    int 49
    dw 0x8C5
    jmp word far [fs:bx-7818]
b85:
    push word 0x3252
    popfw
    mov si, 0x4FE8
    mov di, 0x7889
    mov cx, [fs:bx+di-30479]
    gs rep movsb
    popaw
    mov si, 0x5FDE
    mov di, 0x787F
    mov cx, [fs:word 29055]
    rep lodsb
    fistp dword [di-6276]
    mov esi, [dword 30846]
    mov ebx, 0xE000
    mov ebp, 0x20
    int 49
    dw 0x8D5
b86:
    lea edi, [di-11994]
    inc bp
    mov ebx, [gs:bx+di+22125]
    mov dx, 0xE0E1
    mov si, [di-18808]
    mov bx, [ds:bp-7073]
    btc word [gs:ebp+ebp*4+40781], 0
    neg di
    adc byte [es:bp+di-19947], 65
    btc dword [di+19010], 12
    test bp, dx
    int 49
    dw 0x8C5
    jmp word [fs:di-25818]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b87:
    fld tword [ds:bp+di-15173]
    mov es, word [fs:di-25816]
    setp byte [word 29608]
    call strict near x108
    jmp strict near x109
x108:
    xor di, [es:di-32073]
    mov ecx, 0x832A349
    mov dword [gs:dword 13295], 1497986075
    mov [ds:bp], dx
    ret
x109:
    mov sp, [fs:ebp+29028]
    pop edi
    pop eax
    pop ebp
    pop esi
    and [es:word 8180], dl
    int 49
    dw 0x8C5
    jmp word far [fs:word 12679]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b88:
    mov si, [fs:word 29067]
    inc bx
    fild dword [si+132]
    adc ecx, -4096
    pushfd
    popfd
    jle short x110
    add [gs:word 32786], bx
x110:
    mov word [es:si+32752], 78
    mov [si+16], si
    shld esi, eax, 29
    movzx ecx, word [word 3957]
    add cx, 36
    int 49
    dw 0x8D5
    jmp strict near b89 + 0
b89:
    inc bx
    and word [word 48604], -47
    sub bx, -40
    mov bp, [fs:word 12688]
    sbb bx, 16384
    sub dx, [es:bp+16370]
    add bp, -4
    mov sp, 0x8002
    popad
    xor cx, ax
    mov [gs:word 32750], di
    mov ch, [word 24584]
    int 49
    dw 0x8C5
b90:
    mov bx, 0xFFF
    mov si, 0x4004
    mov cx, 17
x111:
    inc word [si+4]
    inc word [si+8]
    add bx, 4
    dec cx
    jnz strict near x111
    cmp di, dx
    sbb [esp-16420], bx
    mov cx, 0xAFFC
    call strict near x112
    jmp strict near x113
x112:
    cmp cx, cx
    and [gs:bx+20389], si
    ret
x113:
    mov bx, 0x1042
    int 49
    dw 0x8C5
    jmp strict near b91 + 0
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b91:
    lgs si, [fs:word 20882]
    mov bp, 0xE020
    movsx cx, byte [si-8287]
    mov si, [fs:bp+si-28296]
    sar bp, 3
    cmp edx, ebp
    int 49
    dw 0x8D5
    jmp strict near b92 + 0
    times 2 db 0xCC
b92:
    mov esi, 0xCFFC
    mov edi, 0x7FEE
    mov ecx, 0
    std
    a32 rep lodsd
    cld
    inc word [bx+si-8250]
    pop bx
    pop bx
    mov cx, [si+4102]
    popaw
    mov bx, 0xE805
    mov fs, bx
    mov [dword 59409], bp
    push cx
    push di
    call strict near x114
    jmp strict near x115
x114:
    mov di, [fs:dword 53580]
    mov bp, 0x8FFE
    mov dl, [dword 59409]
    ret 4
x115:
    jno short x116
    mov [ds:bp+di-16364], bx
x116:
    mov si, [fs:bx+di-22179]
    int 49
    dw 0x8D5
    jmp strict near b93 + 0
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
b93:
    imul cx
    fld tword [di+20498]
    push word 0xEFFE
    pop fs
    push word 8
    mov bx, 0xB426
    xlatb
    mov sp, 0xB003
    pop dx
    pop ax
    dec word [bx+si+9605]
    mov sp, [fs:bp+si+9086]
    pop di
    pop bp
    mov esp, [fs:bx+si-168]
    pop word [esp-40122]
    int 49
    dw 0x8D5
    jmp word 0xA000:b94
b94:
    movsx ecx, byte [word 40517]
    mov eax, 0xCE77
    mov [si+8634], bx
    mul word [word 46122]
    fld qword [bx+si+25031]
    cmp bp, ax
    jnz strict near x117
    mov byte [bx+si+19418], 4
x117:
    sub word [bx+si+19420], -117
    js strict near x118
    mov dx, [bx+29326]
    adc ah, bl
x118:
    btr word [ss:bx+si+19044], 3
    mov si, [bx+si+25023]
    int 49
    dw 0x1
b95:
    cmp dword [ss:bx-23606], 192659974
    mov ax, [bx]
    mov si, [word 46120]
    cmp al, bh
    mov si, x119
    call si
    jmp strict near x120
x119:
    mov ecx, 0x8001
    mov edx, 0
    div ecx
    lea di, [bx]
    ret
x120:
    mov cx, [di-1]
    movsx esi, word [dword 46120]
    int 49
    dw 0x0
b96:
    mov ebp, [di+29084]
    mov word [dword 40961], 20977
    push word 0x32D6
    popfw
    mov dx, 0xBFFE
    mov sp, dx
    push word 22762
    lfs cx, [fs:bx+32161]
    mov word [di-128], 25232
    int 49
    dw 0x8D5
    jmp strict near b97 + 0
    times 21 db 0xCC
b97:
    push word 25326
    fistp dword [dword 46114]
    neg bp
    ja strict near x121
    lea bx, [bx+31690]
x121:
    mov ebx, [ds:dword 24578]
    and bx, 30
    mov di, 0xF02E
    mov ebx, [fs:word 35499]
    mov di, [word 12144]
    mov ax, [bx+132]
    lds cx, [fs:bx+31423]
    int 49
    dw 0x8C5
    jmp word 0x9000:b98
    times 23 db 0xCC
b98:
    btc edi, 12
    shl di, 1
    mov bp, di
    test edx, edx
    and si, bp
    jnp strict near x122
    mov cx, 0x8001
    mov dx, 0
    div cx
x122:
    int 49
    dw 0x0
    jmp word 0x8000:b99
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b99:
    mov cx, 15
    rol bp, cl
    mov si, 0x201
    mov di, 0xAFEE
    mov cx, 7
    rep stosw
    cmp esi, edi
    pushfw
    popfw
    mov cx, 6
    rcr dword [di+1], cl
    mov cl, 6
    rcl word [bx-11695], cl
    lea si, [bx+di-15860]
    int 49
    dw 0xD5
    jmp strict near b100 + 0
b100:
    add ecx, 0
    jl strict near x123
    mov [bx-32744], bh
x123:
    sbb ebp, [ebx+45580]
    add sp, [fs:ebx+39620]
    pushaw
    popaw
    fsubr dword [ss:bx-25080]
    mov bp, [bx+di-19948]
    push word 0xD5E2
    pop ds
    mov esi, [gs:ebx+1935]
    int 49
    dw 0x8D5
    jmp strict near b101 + 0
    times 20 db 0xCC
b101:
    mov bp, 0xD801
    mov es, bp
    push dword [ss:word 55296]
    mov dx, [ebx+25071]
    mov bx, 0x54B4
    xlatb
    lea di, [word 12286]
    push word [bp+132]
    cmp dx, dx
    int 49
    dw 0x8D5
    jmp word 0x9000:b102
b102:
    push si
    mov ax, [ss:ebx+33612]
    push dx
    push bx
    mov di, x124
    call di
    jmp strict near x125
x124:
    shr eax, 1
    cmp ax, 2
    ret 4
x125:
    mov si, [fs:bx+30213]
    fld tword [bp+si+3615]
    inc si
    dec word [si+25299]
    mov si, [fs:word 43709]
    lea bp, [ebx+12559]
    mov word [si+12555], 0x7
    xor dx, dx
    div word [bx+12555]
    mov dx, 0x85C4
    popad
    int 49
    dw 0x0
    jmp word 0xB000:b103
    times 21 db 0xCC
b103:
    lea bx, [word 25048]
    fnstcw word [bx]
    push dword [bx]
    pop dword [dword 25112]
    mov esp, [fs:bx+2284]
    lea esp, [esp+8]
    mov cl, 1
    shr si, cl
    push word [dword 25048]
    pop word [gs:word 32041]
    int 49
    dw 0x8C5
    push word b104
    ret
    times 16 db 0xCC
b104:
    push ax
    push ax
    call strict near x126
    jmp strict near x127
x126:
    mov edx, [ss:bx+13330]
    add bx, [gs:bx-8682]
    mov [ss:word 45056], dh
    ret 4
x127:
    mov dword [word 16861], -69
    sub di, bp
    imul di, [gs:word 61424]
    fld qword [gs:esp+4042]
    mov es, word [fs:dword 27336]
    fldpi
    fsqrt
    fstp st0
    lea bp, [word 20476]
    call strict near x128
    jmp strict near x129
x128:
    seto byte [ds:bp+132]
    ret
x129:
    cmp edx, eax
    jns strict near x130
    movzx esi, word [gs:bp-8205]
    ror word [bp-4], 1
x130:
    int 49
    dw 0x8D5
    mov ax, b105
    jmp ax
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
b105:
    movzx ebp, dx
    mov bh, [word 4584]
    jo strict near x131
    mov [es:word 57329], bp
    lea bx, [esp+34760]
x131:
    lock xadd [gs:word 3798], dl
    mov cx, [fs:dword 43722]
    mov [word 20959], dx
    mov si, 0x61E5
    mov di, 0x7FF7
    mov cx, [fs:di+2773]
    std
    rep lodsw
    cld
    int 49
    dw 0x8D5
    jmp word 0xA000:b106
b106:
    mov si, [fs:si+18671]
    or dh, [si-4577]
    push dword 0x6010
    pop esp
    push bp
    mov bx, [ss:si-12754]
    pop dx
    dec word [es:di+12281]
    xchg ecx, ebp
    pushfw
    popfw
    mov bx, 0x31DA
    mov si, 0x61E0
    mov cx, 2
x132:
    push word [bx-4]
    pop word [si+1]
    add [si+4], ax
    movzx eax, byte [bx-4]
    add bx, 2
    add si, 2
    dec cx
    jnz strict near x132
    xchg cx, [bx+di-32743]
    int 49
    dw 0x8D4
    jmp strict near b107 + 0
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b107:
    mov si, 0x41DF
    mov di, 0x8FEC
    mov cx, 4
    rep lodsb
    fxch st2
    mov cx, 0xFFFF
    push word 0x3297
    popfw
    movsx ebp, word [ss:bx+di+3637]
    lgs ax, [fs:bx+si-2289]
    imul ax, [dword 16868]
    int 49
    dw 0x801
b108:
    mov ax, 0x6A65
    call word [fs:bx+si+5907]
    jmp strict near x134
x133:
    lea ax, [bx+di-20462]
    ret
x134:
    mov ax, 0xD000
    mov ss, ax
    mov esp, 0xA006
    popaw
    shr di, 1
    push word [es:word 65518]
    mov bl, [word 33247]
    mov si, [fs:word 43735]
    xor edi, 21
    int 49
    dw 0x8C5
    jmp strict near b109 + 0
b109:
    test byte [si+64], 86
    mov esp, [fs:dword 51929]
    push esp
    pop ebx
    mov bx, [fs:ebx*2-13603]
    call strict near x135
    jmp strict near x136
x135:
    mov si, 0xD913
    mov dx, 0xC1E1
    sbb edi, 4
    ret
x136:
    mov bx, [es:bx+si+9471]
    push dword 0xE000
    pop esp
    pushaw
    popaw
    mov bx, 1858
    btc word [es:bx+si+32667], bx
    mov di, x137
    call di
    jmp strict near x138
x137:
    ret
x138:
    mov ax, 0xC000
    mov ss, ax
    mov sp, 0xF008
    pop bp
    pop di
    pop cx
    int 49
    dw 0x1
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0xCB635, 0xFFFFF, 0xF2, 0xC
    DESC 0xD446B, 0xFFFFF, 0xF3, 0xC
    DESC 0xC824F, 0xFFFFF, 0xF2, 0xC
    DESC 0xBFA23, 0xFFFFF, 0xF3, 0xC
    DESC 0xC57A0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x1D169509, 0xFFFFF, 0xF3, 0xC
    DESC 0xBDB4F, 0xFFFFF, 0xF2, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xD6088, 0xFFFFF, 0xF2, 0xC
    DESC 0xBFB0D, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xBC8D0, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x54E3A9FB, 0xFFFFF, 0xF3, 0xC
    DESC 0xC35A1, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x7A020B42, 0xFFFFF, 0xF3, 0xC
    DESC 0xC3642, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0000, 0xFFFF, 0xF2, 0x0
    DESC 0xD0000, 0xFFFF, 0xF2, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF3, 0x0
    DESC 0xE0010, 0xFFFF, 0xF2, 0x0
    DESC 0xC8000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0031, 0xFFFF, 0xF3, 0x0
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
ktab:
    times 32 db 0
    dw 0xFF
    dw 0x10
    dw 0xCBC3
    dw 0xD3F8
    dd 0x3CBD
    dw 0xDC49
    times 2 db 0
    dw 0xE360
    dw 0x9376
    dw 0xC000
    dw 0x0
    dw 0x28F8
    dd 0xB7D
    dw b8
    dw x9
    dw 0xEB6F
    times 4027 db 0
    dd 0x102
    dw 0xDCC6
    dw 0x1006
    dw 0x103
    dw 0xCB28
    times 2 db 0
    dd 0x5FE0
    dw 0xC031
    times 3 db 0
    dw 0xECF6
    dw x12
    dw 0x69B3
    dw 0x8020
    dw 0x9CF0
    times 3 db 0
    dw b14
    dw x21
    dw 0x8000
    dd 0x5C
    dw 0x605F
    dw 0xEFFE
    dw 0x5570
    dw b19
    dw b20
    dw 0x946B
    times 3 db 0
    dw b21
    times 1 db 0
    dw 0x3D81
    dw 0xC06F
    times 1 db 0
    dd 0x5752FA3A
    dw 0xE001
    dd 0x293BFEC
    dw 0xA004
    dw x29
    dd 0xFFFF
    dw 0x8000
    times 1 db 0
    dd 0x5D82
    times 2 db 0
    dw 7
    dw 0x8D9F
    times 3 db 0
    dw b28
    dd 0x2937FF2
    dd 0x35ED
    dw 0xCF0A
    dd 0x3FFE
    dw 0xE000
    dw b30
    dw 0x9000
    dw 0x5FE0
    dd 0xFF5D
    times 2 db 0
    dw 0x33
    dw 0xD19B
    dw 0xB9B1
    dw b33
    dw x38
    dw 0xB000
    times 2 db 0
    dw x40
    dw 0xB000
    dw 8
    dw 0x9657
    dw 0xD000
    dd 0xE000
    dw 0xBAA2
    dw 0x965F
    dw b36
    dw b37
    dw 0xB000
    times 2 db 0
    dw b40
    dw 0x9000
    dw 0xC000
    dw 0xC000
    times 1 db 0
    dw 100
    dw 199
    dw 0xBFFF
    times 2 db 0
    dw b43
    dw 0xB000
    dw 0x9CFC
    dw 0x6314
    dd 0x4000
    dw 0xC001
    dd 0x9FF0
    times 3 db 0
    dw 0x8000
    dw 0xC7FF
    dw x56
    dw 0x8000
    dw x58
    dw x63
    dw 0xFE
    times 3 db 0
    dw b50
    dd 0xFE
    dw x65
    dw 0xFE
    dd 0xFFFF
    dw 0xC93E
    dd 0xFFFFFFFE
    dw 0xDF96
    times 3 db 0
    dw 0xBC34
    dw 0xC000
    dw 0xD000
    times 3 db 0
    dw x75
    dw 0xB000
    times 1 db 0
    dd 0xFFFFFFFF
    times 3 db 0
    dw 0xCFFC
    dw 0xC400
    dw 0xBC35
    dw 0x5FFF
    dw 0xC9BD
    times 1 db 0
    dw 0x37F
    dw 0x8008
    dw x81
    dw b62
    times 2 db 0
    dw 0x1012
    dw 0xD067
    dw 0xAE9B
    dw 0x6FFC
    times 2 db 0
    dw 0x77F
    times 3 db 0
    dw 0x5FC0
    dw 0xF000
    dw x86
    times 2 db 0
    dw 3
    dw 0xE001
    dw 0xD014
    dw x92
    dw 0xB000
    dd 16
    dd 0xD9B0
    dw 100
    dw 0x7FBF
    times 1 db 0
    dw b73
    dw 0x9000
    times 3 db 0
    dw 0x7F3F
    times 3 db 0
    dw 0xC800
    dw 0x3002
    dw 0x86F3
    dw 0xC800
    dw b83
    dw 0x8000
    dd 0x5FFD
    dw b84
    times 1 db 0
    dw 0x5002
    dw 0xC001
    times 1 db 0
    dw b85
    dw 0xA000
    dw 7
    times 1 db 0
    dw 33
    dw b87
    dw 0xC001
    dw 0xF002
    dw b88
    dw 0xB000
    dw 0xA2
    times 3 db 0
    dw 0x2000
    dw 0xFFFF
    dw 0xC001
    times 1 db 0
    dw 0xBFFD
    times 3 db 0
    dw 0x3FEC
    dw 0x9E45
    times 1 db 0
    dw 0x6001
    dd 0xC010
    dw 0xFFFF
    dw 0xEA70
    dd 0x2FF0
    dw 0xB218
    dw 0xC9E0
    times 1 db 0
    dw 0xC007
    times 3 db 0
    dw 0xF1E0
    times 2 db 0
    dw 0x54B4
    times 3 db 0
    dw 0x37F
    dd 0x5020
    dw 0xC001
    dw 0x2F3B
    dw 3
    dw 0x91E0
    dw 0xA99F
    dw 0xCB4D
    dw x133
    times 1 db 0
    dw 0x71E8
    dd 0x5000
    dw 0x51DF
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
    mov dword [NIDT + 3 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 4 * 8], 0x00080000 + h0i
    mov dword [NIDT + 4 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 50 * 8], 0x00080000 + h0i
    mov dword [NIDT + 50 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 51 * 8], 0x00080000 + h0i
    mov dword [NIDT + 51 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 52 * 8], 0x00080000 + h0i
    mov dword [NIDT + 52 * 8 + 4], 0x0000EF00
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
    mov ecx, 1144
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x43551AB2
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
x139:
    mov eax, edi
    sub eax, 0x80
    and eax, 0xF
    shl eax, 12
    add eax, 0x10005
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0xC0
    jb x139
    mov edi, 0xC0
x140:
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
    jb x140
    mov edi, 0xE0
x141:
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
    jb x141
    mov edi, 0xF0
x142:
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
    jb x142
    mov edi, 0x27
x143:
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
    jb x143
    mov edi, 0x28
x144:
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
    jb x144
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xC400
    push dword 0xF000
    push dword 0xC001
    push dword 0xCC08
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
