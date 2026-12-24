; p2i_rpg3: random virtual-8086 code whose pages keep vanishing, 3 of 21: every block's registers, flags and memory. The words demanded are a real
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 22, 110 blocks, at most 16 pages there
RCAP  equ 16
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
    mov bp, 0x0
    not dx
    push word 0xDFF0
    pop ss
    mov esp, 0x74DA
    push word 0x3257
    popfw
    or bh, dh
    jnp strict near x1
    inc si
x1:
    mov [ds:bp-20488], dx
    push cx
    mov cx, [bp+29912]
    push word 0xC627
    pop ds
    mov bx, 0x9D94
    mov dword [es:bx-10916], 1236292826
    int 49
    dw 0x8C5
    push word b1
    ret
b1:
    test word [dword 1], 4572
    xchg dx, [bx+20474]
    jg strict near x2
    cmp cx, si
    pushfw
    popfw
    cmp ebp, ecx
    test dword [bx-24576], 84
x2:
    mov [bx+1], cx
    push dx
    pop di
    lfs bp, [fs:bx-32114]
    int 49
    dw 0x8C5
    jmp strict near b2 + 0
b2:
    sbb ax, [dword 42461]
    fldpi
    mov dword [bx+16380], 2070390027
    adc [word 42585], ecx
    add sp, -9175
    lea esp, [esp-1]
    int 49
    dw 0x8D5
    jmp word 0xA000:b3
    times 10 db 0xCC
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b3:
    mov eax, [ds:bp+13870]
    sbb esi, [bx+8]
    mov ax, [word 7600]
    mov ah, [es:bp-28976]
    mov cx, 0xC7FF
    mov gs, cx
    test [bx-16389], al
    movzx ecx, byte [bx]
    cmp esi, edx
    cmp esi, [es:bx-19731]
    xor [dword 40472], bx
    mov gs, word [fs:esp-3274]
    rcl dword [es:bp-3211], 1
    int 49
    dw 0x8C5
    jmp strict near b4 + 0
    times 22 db 0xCC
    times ((((0x1000 - 29 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 29 - ($ - $$)) & 0xFFF) : 0) nop
b4:
    mov si, [gs:bx-26328]
    mov si, [fs:bp+24155]
    test word [dword 46590], 32348
    mov [si+5], cx
    mov ebp, 0x3104
    jc strict near x3
    mov [bx+si-4715], ebp
    mov bp, 0x5082
    not word [si-6222]
x3:
    mov fs, word [fs:bx+si-7990]
    int 49
    dw 0x8C5
    jmp strict near b5 + 0
b5:
    fadd st0, st0
    adc byte [es:bx-8080], 6
    mov eax, [fs:si-17824]
    bswap eax
    mov cx, bp
    mov [bx+2252], ebp
    mov [eax+1667472796], cx
    mov si, 0x1D8F
    mov di, 0x9083
    mov cx, [fs:bx+si-31457]
    rep movsw
    stc
    int 49
    dw 0x8D5
    jmp word 0xB000:b6
    times 6 db 0xCC
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b6:
    cmpxchg [bx-1715], cx
    jno strict near x4
    mov esi, [fs:si+8883]
    neg word [bx+si-3342]
    sub [esi-25195], di
x4:
    fld tword [bx+di-146]
    cmp si, bp
    lock sbb [bx+di+28603], cx
    int 49
    dw 0x8D5
    jmp strict near b7 + 0
    times ((((0x1000 - 35 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 35 - ($ - $$)) & 0xFFF) : 0) nop
b7:
    adc eax, 2
    mov si, 0xCDD3
    mov di, 0xA5F4
    mov cx, 64
    std
    rep stosb
    cld
    sub cl, bh
    mov bx, 0xD827
    xlatb
    mov si, 0xDD90
    mov di, 0x7080
    mov cx, [fs:word 72]
    stosb
    mov cl, [di+19727]
    sub cx, 16384
    lea eax, [word 33110]
    mov di, 0xFD94
    mov si, 0xBD90
    mov cx, 17
x5:
    mov word [si-4], 0x55
    push word [di+8]
    pop word [si]
    add di, 8
    add si, 4
    dec cx
    jnz strict near x5
    mov dx, [gs:dword 47639]
    int 49
    dw 0x8D4
    jmp word 0x8000:b8
    times 15 db 0xCC
b8:
    mov cl, [bx+64]
    fstp dword [bx-6867]
    lds di, [fs:bx+si-30128]
    mov bx, 0xEFFF
    mov fs, bx
    lfs eax, [fs:si-23940]
    mov si, 0xBA68
    mov di, 0xAADF
    mov cx, 40
x6:
    movzx eax, byte [si+4]
    mov [di-4], al
    add si, -4
    add di, 4
    dec cx
    jnz strict near x6
    int 49
    dw 0x8D4
    jmp strict near b9 + 0
    times 5 db 0xCC
b9:
    jnz short x7
    cmp edx, edx
    rcr word [bx+si+4105], 2
x7:
    cmp edi, eax
    pushfd
    popfd
    mov esp, [fs:bx+si-18815]
    push ax
    mov bx, [ss:di+9605]
    pop bp
    lea bp, [word 43306]
    adc [gs:word 53247], di
    push bx
    push bx
    call word far [fs:si-31097]
    jmp strict near x9
x8:
    movsx edx, word [gs:bp+9950]
    retf 4
x9:
    push esp
    pop ebp
    int 53
    mov si, 0xDAE0
    mov di, 0x5213
    mov cx, [fs:di+3648]
    std
    lodsd
    cld
    int 49
    dw 0x8D5
    jmp word 0xA000:b10
    times 15 db 0xCC
b10:
    cmp ax, [gs:bp+di+11527]
    mov fs, word [fs:bp+si-19339]
    jge strict near x10
    dec esi
    lea di, [di+32563]
    mov word [ds:ebp*4-160534], 18
x10:
    push bx
    push bx
    call word far [fs:bp+12149]
    jmp strict near x12
x11:
    or ax, [word 60127]
    retf 4
x12:
    sbb cx, -4
    mov bp, ax
    int3
    int 49
    dw 0x8D5
    jmp strict near b11 + 0
    times 8 db 0xCC
    times ((((0x1000 - 24 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 24 - ($ - $$)) & 0xFFF) : 0) nop
b11:
    bts word [gs:word 36863], 2
    mov ecx, 4
    sar word [ecx+51932], cl
    mov ah, 65
    sahf
    sbb cx, [ecx+39636]
    push dx
    push dword 0x3252
    popfd
    mov [gs:word 45058], ch
    int 49
    dw 0x8D5
    mov di, b12
    jmp di
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b12:
    or di, 4
    sub ah, [gs:dword 45986]
    mov dx, 0x8000
    mov ecx, 0xBE1A
    int 49
    dw 0x8D5
    mov dx, b13
    jmp dx
    times 23 db 0xCC
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b13:
    movzx esi, word [gs:word 24584]
    lea ax, [word 61567]
    mov eax, [gs:word 28330]
    mov cl, 6
    rcl bp, cl
    mov di, 0xABE0
    mov bx, 0xEAD8
    mov cx, 8
x13:
    movzx eax, byte [di]
    add ax, [di+4]
    add di, 8
    add bx, 4
    dec cx
    jnz strict near x13
    bts dword [gs:dword 59526], 31
    push cx
    pop si
    movsx ebx, byte [bx-16087]
    and byte [gs:di+3024], -111
    pushad
    popad
    adc ax, ax
    int 49
    dw 0x8D5
    jmp strict near b14 + 0
    times 7 db 0xCC
b14:
    ror si, 1
    and ah, bl
    mov ecx, 0xE07D
    push word 0xF000
    pop fs
    lea edx, [di+3]
    int 49
    dw 0x8C5
b15:
    test bx, -4
    or byte [edx-3], -5
    movsx ecx, dl
    call strict near x14
    jmp strict near x15
x14:
    mov dx, [di+1]
    sub cx, [word 44063]
    ret
x15:
    mov [dword 44076], cx
    enter 8, 0
    leave
    test [di+14385], bl
    call word far [fs:word 8287]
    jmp strict near x17
x16:
    sbb bx, -28
    retf
x17:
    sub cx, 4096
    mov [dword 44072], di
    push esp
    pop edx
    int 49
    dw 0x8D5
    jmp word 0xB000:b16
    times 5 db 0xCC
b16:
    mov si, 0x9ADF
    mov bx, 0x7AD0
    mov cx, 8
x18:
    shl dword [bx+1], 1
    mov al, [si+4]
    add si, -4
    add bx, 4
    dec cx
    jnz strict near x18
    jo short x19
    mov cl, 27
    shr dword [bx+si-14426], cl
x19:
    mov esp, [fs:edx-53408]
    pushad
    popad
    les si, [fs:bx+si-5446]
    xchg bp, [gs:word 33996]
    fldl2e
    lea esp, [edx-16376]
    pushaw
    popaw
    mov bl, [edx+edx*8-437504]
    xor bp, [edx-9444]
    push word 0xEFFF
    pop fs
    mov byte [es:di-29376], -2
    int 49
    dw 0x8C5
    push word b17
    ret
b17:
    mov [gs:si+28680], bp
    mov word [di+16], 7040
    mov [gs:si-14352], dx
    push bp
    mov cx, [ss:edx*4-176902]
    pop bx
    jns strict near x20
    shrd dword [si-21472], ebp, 4
    test ax, ax
x20:
    mov [di-1702], cx
    int 49
    dw 0x8C5
    jmp strict near b18 + 0
    times 11 db 0xCC
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b18:
    push dword 0xE104
    pop esp
    db 0x66
    enter 0, 0
    mov [gs:si-18448], eax
    db 0x66
    leave
    mov word [es:si+2392], -3
    sbb cl, bh
    and di, -4096
    call word 0x8000:x21
    jmp strict near x22
x21:
    mov ebx, [fs:dword 16509]
    retf
x22:
    mov bx, 0xA785
    xlatb
    int 49
    dw 0x8C5
    jmp strict near b19 + 0
    times 3 db 0xCC
b19:
    test di, 1
    push ax
    add [gs:edx-16643], si
    sar edi, 1
    mov bp, [bx+4953]
    mov si, 0xFADE
    mov di, 0x961
    mov cx, [fs:bx+si+32286]
    rep movsw
    mov bx, [gs:bx+di+24344]
    sbb cx, dx
    mov si, 0x4ADE
    int 49
    dw 0x8D5
    push word b20
    ret
    times 4 db 0xCC
b20:
    fistp dword [gs:word 28704]
    and [gs:di+9885], ah
    call word far [fs:word 131]
    jmp strict near x24
x23:
    mov si, 0x1AE0
    retf
x24:
    sar byte [si+20484], 7
    fimul word [si-32768]
    mov bx, 0xFFFE
    cmp edi, -20
    pushfw
    popfw
    adc si, si
    les eax, [fs:dword 136]
    mov ax, 0x2
    int 49
    dw 0x8D5
    jmp strict near b21 + 0
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
b21:
    and edi, ebx
    mov si, 0x4ADC
    js strict near x25
    or edx, ecx
    sub [gs:eax+70940], edx
x25:
    adc di, -4096
    mov si, 0x7ADE
    mov di, 0xDFF3
    mov cx, [fs:bx+si-23118]
    rep movsw
    or word [gs:bx+8190], 28750
    sbb edx, [gs:bx+di-24563]
    mov word [bx+di+8077], 0xFFFF
    xor dx, dx
    div word [eax+130940]
    int 49
    dw 0x0
    jmp word [fs:word 24720]
    times 11 db 0xCC
b22:
    or esi, ecx
    mov cx, 0xFFFF
    lea bx, [bx-27372]
    mov word [bx+di+9690], 22074
    mov bx, 0xD21D
    xlatb
    or ebx, -4096
    mov si, 0xCACE
    mov di, 0x8FEE
    mov cx, [fs:di-28508]
    rep stosw
    int 49
    dw 0x8C5
    js strict near b23 + 0
    jns strict near b23 + 0
b23:
    mov di, [dword 51937]
    adc di, 16384
    fistp word [si]
    rol bp, 7
    push ax
    push di
    call word [fs:si+13766]
    jmp strict near x27
x26:
    cmp eax, -120
    pushfd
    popfd
    inc word [si]
    ret 4
x27:
    pushad
    popad
    mov word [si+2], 83
    mov gs, word [fs:si+13770]
    push si
    mov dx, [ss:word 57600]
    int 49
    dw 0x8D5
    jmp strict near b24 + 0
    times 1 db 0xCC
b24:
    mov si, 0xCAD6
    mov edi, [si-1]
    pushad
    mov edi, 127
    popad
    sub edx, 4
    int 52
    dec ebx
    push si
    call word far [fs:esp-41059]
    jmp strict near x29
x28:
    mov bp, 0x3FF4
    cmp si, [word 51938]
    mov dx, [ds:bp-29982]
    inc word [es:bp+si-6876]
    retf 2
x29:
    mov word [ds:bp+si-16371], 9287
    jnp short x30
    mov [es:si-2798], cx
x30:
    push cx
    pop bx
    rol dword [ds:bp+si-16372], 3
    int 49
    dw 0xD5
    jmp word [fs:bp-16213]
b25:
    pushaw
    popaw
    mov si, 0xEF33
    mov edx, 0xCE78
    xor bp, bx
    btr word [edx-4396], 15
    sub esi, eax
    int 49
    dw 0x8D5
    jmp word [fs:dword 24737]
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b26:
    xadd [gs:word 53116], di
    mov ebp, 0x3ADE
    inc eax
    mov [es:bp-32210], edx
    mov fs, word [fs:bp-6715]
    mov [es:bp-23280], dx
    mov [gs:bp-22583], dh
    fld qword [gs:bp-2902]
    setnp byte [word 56040]
    mov dx, [fs:bp+3496]
    int 49
    dw 0x8D5
    push word 0x3A43
    push word 0xA000
    push word b27
    iretw
    times 3 db 0xCC
b27:
    inc word [ds:bp-28670]
    inc word [ds:bp+24577]
    int 51
    btc dword [gs:bp+9370], 8
    les ax, [fs:edx-39036]
    push word 0xD3F5
    pop es
    pushaw
    popaw
    and dx, 11786
    mov ecx, 1
    sar word [ds:bp+28706], cl
    int 49
    dw 0x8C5
    jz strict near b28 + 0
    jnz strict near b28 + 0
    times 17 db 0xCC
b28:
    and byte [es:dword 28848], 52
    mov bx, 0xEAC1
    xlatb
    cbw
    sub sp, -28673
    pushad
    popad
    pushaw
    popaw
    btr eax, 20
    xor dx, 14
    int 49
    dw 0x8C5
    jmp word [fs:bx+24011]
b29:
    add dx, [bx+16]
    call word [fs:bp-12880]
    jmp strict near x32
x31:
    adc al, al
    mov [bx+64], dx
    mov word [gs:bp+9382], 14898
    mov ecx, 0x7
    mov edx, 0
    div ecx
    ret
x32:
    cmp edi, [gs:word 36740]
    shr cx, 10
    mov bp, 1236
    bt word [ds:bp-18797], bp
    push esp
    pop edx
    push esp
    pop esi
    mov cx, 0xEAC3
    not byte [ds:bp+si-27288]
    mov sp, [fs:bx+si+11473]
    int 49
    dw 0x1
    jmp strict near b30 + 0
    times 13 db 0xCC
b30:
    mov bx, 0xD0D1
    xlatb
    mov bx, 0x7AE0
    mov si, 0xFAD8
    mov cx, 3
x33:
    add [si+8], eax
    add bx, 4
    add si, 4
    dec cx
    jnz strict near x33
    push bx
    call word 0x8000:x34
    jmp strict near x35
x34:
    mov ax, [esi-8195]
    mov edi, [ds:bp+si-1240]
    mov word [bx+si+1320], 34
    and bl, [gs:bp+23401]
    retf 2
x35:
    shl dx, 1
    call word far [fs:si+28081]
    jmp strict near x37
x36:
    cmpxchg [word 64240], bp
    retf
x37:
    int 49
    dw 0x8D5
    jmp word far [fs:bp+965]
    times 7 db 0xCC
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b31:
    mov esi, 0x10AE
    fldz
    push word [es:si+24586]
    setns byte [gs:esi+30402]
    lss esp, [fs:ebp*2-266]
    pushad
    mov esi, 2
    popad
    sar dword [es:esi+8194], 18
    mov si, 0xCC02
    call strict near x38
    jmp strict near x39
x38:
    mov si, 0x0
    mov bp, [ds:ebp*8+54332]
    mov bp, 0x3FFD
    mov bx, 0x743F
    xlatb
    ret
x39:
    call strict near x40
    jmp strict near x41
x40:
    adc [bx+5797], eax
    ret
x41:
    mov si, [fs:bp+si-14166]
    int 49
    dw 0x8D5
    push word 0xB000
    push word b32
    retf
b32:
    push si
    call strict near x42
    jmp strict near x43
x42:
    clc
    dec eax
    or ecx, edi
    ret 2
x43:
    mov ebx, 0x4BBF
    push word 0xD6FF
    pop gs
    mov bx, 0xAC55
    mov cx, 0xB187
    call word [fs:bx+si-13620]
    jmp strict near x45
x44:
    or ecx, -4
    mov [gs:bx+29629], ebp
    pop bp
    jmp bp
x45:
    call strict near x46
    jmp strict near x47
x46:
    mov ax, cx
    mov dx, 0x927C
    sub dword [gs:bx-19527], 33
    ret
x47:
    int 49
    dw 0x8D5
    jmp strict near b33 + 0
    times 21 db 0xCC
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b33:
    and si, 22
    setnz bl
    lock or byte [si-21792], 54
    mov edi, [esi+56040]
    int 49
    dw 0x8C5
    jmp strict near b34 + 0
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b34:
    push ebp
    pop ebp
    xor ax, 4096
    mov si, 0x7ADC
    mov bx, 0xCAE4
    mov cx, 40
x48:
    xor [si-4], eax
    movzx eax, byte [si-4]
    movzx eax, byte [si+1]
    add si, 2
    add bx, 4
    dec cx
    jnz strict near x48
    int 50
    cmp ebx, ecx
    mov al, [bx+12126]
    fstp tword [gs:bx+si-13993]
    mov si, 0xCAE0
    mov di, 0x70B7
    mov cx, 4
    std
    rep stosb
    cld
    lea esi, [bx+si+13438]
    sub word [bx-8357], 30585
    mov dword [es:esi-51754], 63
    int 49
    dw 0x8D5
    jmp strict near b35 + 0
    times ((((0x1000 - 44 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 44 - ($ - $$)) & 0xFFF) : 0) nop
b35:
    push word 15123
    movzx edx, word [esi+166]
    mov edi, [word 61214]
    dec dword [word 52116]
    bt word [si+2], 2
    pushaw
    popaw
    push word 0xF000
    pop fs
    mov ecx, 1
    ror bl, cl
    mov cx, [es:si+19902]
    int 49
    dw 0x801
    mov di, b36
    jmp di
    times 22 db 0xCC
b36:
    mov bx, 0xCAE3
    lea di, [bx+15]
    mov dx, [fs:si+13787]
    mov si, [si+1168]
    and dx, [bx+11]
    jge strict near x49
    mov bx, 0x86DB
    xlatb
x49:
    mov esi, 0xEADE
    mov edi, 0x4044
    mov ecx, [fs:di+8315]
    a32 repne scasw
    jnp strict near x50
    mov bx, [fs:esi-35355]
x50:
    mov ss, word [fs:si+30184]
    mov sp, 0x3010
    mov si, 0xBADE
    mov di, 0x30A6
    mov cx, 9
    stosw
    add ebx, -4
    int 49
    dw 0x8D5
    jmp word 0xA000:b37
b37:
    fst qword [si+124]
    mov word [di-30282], 0xFFFF
    xor dx, dx
    div word [si-128]
    bt dword [gs:di+16229], 12
    cmp eax, 124
    jbe strict near x51
    or bx, [si]
x51:
    fnclex
    ja strict near x52
    movzx cx, byte [ss:si+9506]
    or dx, si
    mov si, [ss:di-20650]
x52:
    int 49
    dw 0x8C5
    jmp word [fs:di-12251]
    times 17 db 0xCC
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
b38:
    or dh, [es:word 20655]
    lea esp, [esp-4]
    sbb cx, [ss:di-8361]
    push word [gs:di+16231]
    pop word [dword 60126]
    fnstcw word [ss:word 16376]
    call word [fs:di+4140]
    jmp strict near x54
x53:
    lea si, [di+24408]
    ret
x54:
    dec word [di+27190]
    fstp qword [si]
    mov [dword 36736], dx
    int 49
    dw 0x8D5
    jmp word 0x9000:b39
    times 1 db 0xCC
b39:
    cmp bx, [di-21928]
    mov si, 0xDAD0
    mov di, 0xDADF
    mov cx, 3
x55:
    cmp [di+8], ax
    cmp [di], ax
    xor [si-4], ax
    add si, 12
    add di, 16
    dec cx
    jnz strict near x55
    enter 4, 0
    mov [dword 56075], esi
    leave
    imul ax
    mov word [ss:si+27900], -75
    adc bh, bh
    add esi, 2
    int 49
    dw 0x8D5
    jmp word 0xA000:b40
    times 18 db 0xCC
b40:
    mov edx, [esp-5989]
    push word 0xDFF0
    pop ss
    mov esp, 0x5101
    mov [word 35554], edx
    mov dword [di-4], -123
    mov esp, [fs:di-31289]
    enter 8, 0
    mov [ds:bp-26097], ebx
    leave
    fld tword [di-8235]
    rcr word [gs:di+20537], 1
    db 0x66
    enter 4, 0
    mov [di-1], ebp
    db 0x66
    leave
    pushfd
    popfd
    mov dx, 0xDB1F
    push cx
    pop si
    int 49
    dw 0x8D5
    jmp word 0x9000:b41
    times 19 db 0xCC
b41:
    dec si
    mov bx, 0x91A0
    xlatb
    btc dword [dword 43745], 3
    adc cx, [gs:bx-12690]
    add bx, 9725
    int 49
    dw 0x8D5
    jmp word 0xB000:b42
    times 14 db 0xCC
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b42:
    mov [bx-7358], cx
    imul word [bx+9076]
    movzx ebp, byte [bx+si+2]
    push word 0xEB91
    pop fs
    btc word [gs:bx+si-30044], 1
    mov bx, x56
    call bx
    jmp strict near x57
x56:
    mov dx, 0x32FA
    ret
x57:
    push dword 0x90FC
    pop esp
    lea esp, [esp-4]
    int 49
    dw 0x1
    push word 0x9000
    push word b43
    retf
b43:
    push bp
    push di
    call word 0x8000:x58
    jmp strict near x59
x58:
    mov [si-128], edx
    mov ax, 63
    btr word [di+4], ax
    adc dx, dx
    mov bx, 0xAF40
    retf 4
x59:
    jns short x60
    sub bx, -46
x60:
    push dx
    call word [fs:si-30770]
    jmp strict near x62
x61:
    movsx ebp, word [di-48]
    xadd [es:si+23487], si
    mov ecx, [fs:di-25634]
    ret 2
x62:
    push word 0xD000
    pop ss
    mov esp, 0x5002
    push si
    mov si, [es:di+13729]
    pop bp
    lgs ax, [fs:di-17438]
    fiadd dword [gs:ecx-27832]
    mov bx, [di-17397]
    xchg bp, dx
    inc byte [es:di-14943]
    sub dx, [gs:di-27482]
    int 49
    dw 0x8D5
    jmp word 0x8000:b44
    times 3 db 0xCC
b44:
    mov si, x63
    call si
    jmp strict near x64
x63:
    mov dx, 0x7A10
    mov [ss:word 1186], ebx
    mov di, 0x7112
    mov dx, [di+64]
    ret
x64:
    and di, bx
    add ax, di
    add bx, 86
    sbb bp, dx
    mov dx, 0xCADD
    int 49
    dw 0x8D5
    mov bp, b45
    jmp bp
    times 12 db 0xCC
b45:
    imul si, [es:word 208], 95
    mov dword [gs:word 51369], 116660079
    sar bp, 1
    inc dx
    mov ecx, [fs:word 22261]
    mov si, 0xBADC
    mov di, 0x70B0
    mov cx, [fs:ecx*8-253959]
    std
    rep movsd
    cld
    fnstsw ax
    and ax, 0x38FF
    fnstcw word [es:di-8162]
    jz short x65
    mov word [di+18988], 26882
x65:
    jnc strict near x66
    mov bx, [di+16]
x66:
    lea esp, [esp-1]
    int 49
    dw 0x8C5
    jmp word 0xB000:b46
    times 13 db 0xCC
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b46:
    add ebx, 2
    xor dx, [ecx+47805]
    cmp [gs:di+16236], di
    push word [di+6768]
    push ax
    push ax
    mov bx, x67
    call bx
    jmp strict near x68
x67:
    lock and [ss:si-6840], bx
    mov ebx, 0xBB38
    ret 4
x68:
    adc edx, 16384
    js short x69
    mov [bx+si+17744], bl
x69:
    ror bp, 1
    fadd qword [ss:ecx+57654]
    les bx, [fs:di+18034]
    int 49
    dw 0x8D5
    jmp word 0xA000:b47
b47:
    pushaw
    popaw
    les ecx, [fs:ebx-6549]
    shld di, ax, 1
    xor byte [gs:si+10726], 119
    mov bh, [ss:bx-32316]
    sub cx, [si-5313]
    mov bx, 0xC031
    mov ss, bx
    mov esp, 0xB5329CF6
    push word 0x3A97
    popfw
    call strict near x70
    jmp strict near x71
x70:
    mov ax, [bx-1394]
    mov cx, 0x1
    mov dx, 0
    div cx
    movsx ebp, word [bx+si+3101]
    mov si, 0x8E76
    ret
x71:
    call word [fs:bx+si+2150]
    jmp strict near x73
x72:
    mov [gs:bx+si-32391], bx
    mov [gs:bx+si+21142], cx
    mov word [bx-12731], -55
    ret
x73:
    movzx esi, word [ss:bx+si+1046]
    int 49
    dw 0x0
    jmp word 0x9000:b48
b48:
    lfs di, [fs:esp+1254996505]
    lea edx, [bx+132]
    mov si, 0x9AC5
    mov di, 0xDFEC
    mov cx, [fs:edx+edx*8-415289]
    rep lodsd
    cmp edi, edx
    adc dl, al
    rcr ch, 1
    mov [bx+64], bx
    mov bx, [fs:si-27311]
    and al, [si+17686]
    int 49
    dw 0x8C5
    jmp strict near b49 + 0
b49:
    call strict near x74
    jmp strict near x75
x74:
    mov word [bx+si-4076], 0xFFFF
    xor dx, dx
    div word [bx+di-21763]
    mov word [ss:word 48360], 8733
    and dx, [gs:dword 8192]
    mov dword [gs:bx+20499], 136349750
    pop di
    jmp di
x75:
    mov si, 0xBAF2
    mov di, 0x6003
    mov cx, [fs:bx+di-24517]
    std
    rep lodsw
    cld
    lea esp, [esp-1]
    mov cx, 0x1
    mov dx, 0
    div cx
    mov si, [dword 27360]
    mov [gs:word 57120], bp
    cmp edi, 17
    adc ebp, 4096
    mov cx, 0xCCF4
    int 49
    dw 0x8D5
    jmp word 0xA000:b50
    times 4 db 0xCC
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b50:
    pushaw
    popaw
    mov dx, x76
    call dx
    jmp strict near x77
x76:
    mov [bx-25871], dh
    mov [es:esp+1255039741], ebx
    ret
x77:
    mov es, word [fs:dword 28718]
    mov edx, [bx+di+8723]
    mov si, 0xCADC
    mov di, 0x3004
    mov cx, 3
    std
    stosd
    cld
    and ax, 4
    pop si
    shr word [bx+di+23283], 1
    int 49
    dw 0x8C5
    jmp word 0x9000:b51
    times 17 db 0xCC
b51:
    mov cl, [bx+28797]
    sub word [es:bx+di-20463], 13503
    imul ebx, [gs:bx+di+10278], 54
    mov edi, [fs:dword 28721]
    push word [gs:di+21800]
    push dword 24
    mov bx, 0xCADC
    int 49
    dw 0x801
b52:
    mov esp, [fs:bx+di-31398]
    lea esp, [esp+1]
    call strict near x78
    jmp strict near x79
x78:
    mov word [es:bx+di-30136], 84
    mov [ss:word 19708], ebx
    inc edx
    ret
x79:
    rcr word [word 43744], 5
    add sp, [fs:di+20539]
    pushad
    mov ebx, 127
    popad
    mov [es:bx+di-30140], ax
    mov bx, 0xAAD8
    mov si, 0x7BE0
    mov cx, 40
x80:
    xor [bx+1], eax
    xor [bx-4], eax
    add bx, 12
    add si, 16
    dec cx
    jnz strict near x80
    mov ax, x81
    call ax
    jmp strict near x82
x81:
    mov bl, [word 41954]
    mov di, [fs:si-11812]
    cmp di, 2
    ret
x82:
    jnc strict near x83
    not eax
    mov byte [ss:di-26033], 12
    inc word [ss:di-17651]
x83:
    and dx, [es:si+420]
    mov esi, 0xFFFFFFFF
    mov ebx, 0xFAE8
    jg strict near x84
    mov bp, [es:bx+di-4175]
x84:
    int 49
    dw 0x8C5
    jmp strict near b53 + 0
b53:
    pushaw
    popaw
    mov di, [fs:edi+6880]
    movzx ebp, word [bx+1302]
    jg strict near x85
    sub word [gs:esi+21792], -56
x85:
    mov edx, [es:di-22549]
    mov bx, 0x7119
    xlatb
    dec word [ss:bx-31267]
    push word 0x3AC2
    popfw
    or bp, 4
    test word [es:bx+di-7160], 4521
    mov bp, [fs:edi-61370]
    int 49
    dw 0x8C5
    jc strict near b54 + 0
    jnc strict near b54 + 0
    times 22 db 0xCC
b54:
    call strict near x86
    jmp strict near x87
x86:
    btr word [ebx+3], 15
    mov dx, [fs:bx+si-24786]
    pop si
    jmp si
x87:
    not word [bx+di+21858]
    mov di, 0xDBE0
    mov si, 0xDAE0
    mov cx, 40
x88:
    movzx eax, byte [di-4]
    mov [si+8], al
    inc dword [si+8]
    add di, 4
    add si, 4
    dec cx
    jnz strict near x88
    lea cx, [ebx-16503]
    les si, [fs:bx-8401]
    dec word [bx+si-12021]
    xchg ebp, edi
    mov dx, [fs:ebx-8396]
    jle short x89
    mov cx, 36
    bts word [es:bx+28383], cx
x89:
    int 49
    dw 0x0
    jmp word [fs:bx-202]
    times ((((0x1000 - 31 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 31 - ($ - $$)) & 0xFFF) : 0) nop
b55:
    mov ax, x90
    call ax
    jmp strict near x91
x90:
    xchg eax, ecx
    ret
x91:
    fisub dword [es:bx+3807]
    mov bx, 0x7CE8
    fdiv qword [es:bx+si-30658]
    sub bx, [ebx+ebx*2-37339]
    mov [ss:si+3316], ax
    xor [si+4], si
    int 49
    dw 0x8C5
    jmp strict near b56 + 0
    times 21 db 0xCC
b56:
    btc word [dword 39639], 4
    popad
    dec word [es:word 36862]
    mov [es:word 8193], ebp
    add ax, [es:word 45055]
    adc bx, [esp+1255055326]
    db 0x66
    enter 0, 0
    db 0x66
    leave
    mov di, 0xEADC
    mov bx, 0x7AD0
    mov cx, 8
x92:
    mov al, [di-4]
    add di, 12
    add bx, 16
    dec cx
    jnz strict near x92
    int 49
    dw 0x8D4
    jmp strict near b57 + 0
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b57:
    mov esp, [fs:bx+di-22073]
    push word [bx+di-31444]
    bt bx, 5
    mov edi, [es:bx+17584]
    xor dx, 4
    lea esp, [esp-4]
    pop dword [gs:bx+5296]
    mov esi, [fs:bx-11001]
    mov [es:word 53246], si
    int 49
    dw 0x8C5
    jmp word 0xB000:b58
    times 4 db 0xCC
b58:
    mov ds, word [fs:bx-27381]
    mov si, 0x8CEF
    mov di, 0x3
    mov cx, 1
    ss rep lodsb
    popad
    sub di, [es:word 45056]
    cwde
    int 49
    dw 0x8D5
    jmp word 0x9000:b59
    times 13 db 0xCC
b59:
    mov cx, 0x3
    mov dx, 0
    div cx
    lock or byte [word 50147], 43
    xchg ch, [gs:word 40960]
    mov si, 0x8E6C
    mov di, 0x3001
    mov cx, 4
    rep stosd
    int 49
    dw 0x8C5
    mov bx, b60
    jmp bx
b60:
    push bp
    push ax
    mov ax, x93
    call ax
    jmp strict near x94
x93:
    mov cx, 0x1008
    ret 4
x94:
    mov ax, di
    movzx ebp, word [si-8014]
    pushaw
    popaw
    mov si, 0xFE7E
    mov di, 0xD000
    mov cx, 0
    rep movsw
    int 49
    dw 0x8C5
    jmp word 0xB000:b61
b61:
    fst qword [di+16]
    jle strict near x95
    mov [si-8191], ecx
x95:
    movzx edx, byte [di+11902]
    mov bx, 0xFE7A
    push word 0x3293
    popfw
    lea si, [bx+23553]
    mov [bx+si+392], di
    mov word [dword 23167], 28
    mov ax, [fs:word 20573]
    and [bx+di+386], cx
    int 49
    dw 0x8C5
    push word b62
    ret
    times 20 db 0xCC
b62:
    lea bx, [bx-394]
    mov cx, [ss:bx-4092]
    popaw
    push cx
    pop bx
    test [word 52860], bp
    mov bp, 0xACEE
    xor bx, 16384
    mov edi, 0xB5321CF0
    mov esp, edi
    pushad
    popad
    int 49
    dw 0x8C5
    js strict near b63 + 0
    jns strict near b63 + 0
b63:
    pushaw
    popaw
    mov ah, 21
    sahf
    mov gs, word [fs:bp+di+26243]
    mov [ss:word 64784], cx
    mov edx, 0xB5323CD0
    xchg esp, edx
    push esp
    pop edx
    int 49
    dw 0x8D5
    jmp word [fs:edx+1255003029]
b64:
    adc bp, -4
    mov cl, 1
    rol byte [es:di-27888], cl
    jg strict near x96
    mov byte [word 52864], -39
x96:
    mov si, 0xE416
    mov di, 0x2F80
    mov cx, [fs:si+27729]
    rep lodsw
    not dword [si+6634]
    movsx edi, byte [di-26896]
    int 49
    dw 0x8D5
    jmp word [fs:edx+1255003035]
b65:
    mov dword [si-128], 88
    cmpxchg [si+8], di
    push word 0xD000
    pop es
    mov eax, [es:si+7020]
    mov ecx, 15
    sar word [word 58518], cl
    push bx
    pop dx
    or esi, [si+6642]
    lfs edi, [fs:word 4205]
    int 49
    dw 0x8C5
    push word b66
    ret
b66:
    mov dx, 2792
    btc word [ss:di-12624], dx
    xor esi, 4096
    mov dword [es:edi+ecx*4-24634], 0x564192F1
    xor edx, edx
    div dword [es:di-24574]
    add di, -4096
    mov dword [di+11906], 661408383
    push word 0xDC8A
    pop ds
    int 49
    dw 0x8D5
    push word b67
    ret
b67:
    and ebx, [ss:di+27886]
    call word [fs:di-8074]
    jmp strict near x98
x97:
    mov [ss:di+21728], cl
    mov word [ss:di-5101], 26
    push bp
    pop cx
    ret
x98:
    ror bx, 1
    shrd word [ss:di+14926], cx, 4
    btc cx, 7
    int 49
    dw 0x1
    jmp word 0x8000:b68
    times 23 db 0xCC
b68:
    xor di, [es:di-7505]
    mov di, 0x1760
    mov si, 0x1758
    mov cx, 17
x99:
    mov word [si+4], 0x55
    add di, 1
    add si, 4
    dec cx
    jnz strict near x99
    push word [ss:si+416]
    pop word [ss:di+19823]
    btr cx, 0
    push word 0xC001
    pop es
    and [dword 6003], cx
    mov si, 0xEFED
    mov esi, [fs:si+24715]
    int 49
    dw 0x8C5
    jmp word 0xA000:b69
    times 14 db 0xCC
b69:
    mov dx, 0x2188
    cmp si, cx
    cmp si, [ss:esi+25981]
    xor bx, bx
    js short x100
    test word [ss:esi+30078], -57
x100:
    les dx, [fs:esi-1782]
    push word 0xCE2E
    pop es
    movsx ebp, word [bx+1404]
    imul ch
    int 49
    dw 0x801
    cmp edx, 38
    jz strict near b70 + 0
    jnz strict near b70 + 0
b70:
    shrd word [es:bx+di+26031], ax, 1
    pop esi
    pop ecx
    pop edx
    pop eax
    fldpi
    fsin
    fstp st0
    push bx
    mov di, [ss:bx+di+9581]
    mov bx, 0x75F
    mov si, 0x860
    mov cx, 3
x101:
    mov al, [bx+4]
    shl dword [si], 1
    add bx, 2
    add si, 4
    dec cx
    jnz strict near x101
    int 49
    dw 0x8D4
    jmp word 0xB000:b71
    times 17 db 0xCC
b71:
    push dword 0x3AD2
    popfd
    push word 0x3A83
    popfw
    mov [bx+si-2148], ebp
    mov si, 0x1757
    mov di, 0x175F
    mov cx, 3
x102:
    mov [di-4], al
    inc dword [di+8]
    add si, -4
    add di, 4
    dec cx
    jnz strict near x102
    push word 0x3217
    popfw
    mov dword [bx+di-1897], 299409617
    mov [si+16], ax
    mov si, 0x8EF
    mov di, 0xBEB0
    mov cx, [fs:bx+di-21909]
    std
    movsd
    cld
    mov eax, 0xD54C
    add si, 4
    mov [es:bx-27204], dx
    int 49
    dw 0x8D5
    mov dx, b72
    jmp dx
    times 8 db 0xCC
b72:
    bt word [gs:bx+26872], 0
    mov dx, 0xC800
    mov ss, dx
    mov sp, 0x3024
    mov cl, 1
    shr word [ss:bx+si+16670], cl
    mov ebp, 0x8EF
    bt word [ss:si+12811], 4
    not di
    xadd [ds:bp+di-16723], bx
    push esp
    pop edi
    pushaw
    popaw
    inc bx
    push word 73
    cmp [es:word 40224], edx
    int 49
    dw 0x8D5
    jmp strict near b73 + 0
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
b73:
    cmc
    mov bx, 0xCEE2
    mov gs, bx
    or ecx, [ss:bx+di+2537]
    fld dword [ss:bx+si-32737]
    push bx
    call word [fs:bx-24160]
    jmp strict near x104
x103:
    mov [bx+di+2537], di
    and ah, bl
    mov bp, 0xFFFF
    ret 2
x104:
    fild dword [ebp-16351]
    int 49
    dw 0x8C5
    jmp word far [fs:bx+si+30900]
    times 3 db 0xCC
b74:
    call strict near x105
    jmp strict near x106
x105:
    mov word [es:ebp+ebp*8-549591], 0x8001
    xor dx, dx
    div word [es:bx-12738]
    inc ax
    pop bx
    jmp bx
x106:
    popaw
    push word [ss:word 53248]
    cmpxchg [gs:word 40262], di
    inc dx
    mov ss, word [fs:word 4236]
    mov esp, 0x7FE0
    les si, [fs:dword 12436]
    int 49
    dw 0x8D5
    jmp strict near b75 + 0
    times 5 db 0xCC
b75:
    mov dword [word 3], -24
    mov esi, 0x179C
    mov edi, 0x5C8E
    mov ecx, 16
    std
    a32 lodsd
    cld
    fld dword [di-17655]
    mov si, 0x1826
    mov di, 0x42F0
    mov cx, 100
    std
    rep stosw
    cld
    mov eax, 0x1826
    call strict near x107
    jmp strict near x108
x107:
    rcr word [si+64], 2
    shl dx, 7
    mov edx, [fs:esp-12099]
    ret
x108:
    mov [gs:word 8672], ebx
    int 49
    dw 0xC5
    jmp word [fs:word 28832]
    times 5 db 0xCC
b76:
    inc word [eax+8]
    jbe short x109
    sub cx, -4096
x109:
    call strict near x110
    jmp strict near x111
x110:
    mov [si+3], di
    add si, -88
    ret
x111:
    mov word [si], 0xD173
    xor dx, dx
    div word [si]
    popad
    int 49
    dw 0x0
    jmp word 0xB000:b77
    times 7 db 0xCC
b77:
    cmpxchg [gs:word 45537], eax
    push esi
    mov ecx, [es:word 15468]
    pop esi
    lea edx, [word 33252]
    btr dword [ss:word 28668], 6
    int 49
    dw 0x1
    jmp strict near b78 + 0
    times 7 db 0xCC
b78:
    push si
    push bp
    call word [fs:word 4259]
    jmp strict near x113
x112:
    shrd dword [gs:word 480], edi, 4
    mov word [es:edx-627], 0xBF8F
    xor dx, dx
    div word [ss:word 49921]
    ret 4
x113:
    mov cx, 0x3
    mov dx, 0
    div cx
    mov word [ss:word 36872], 865
    bts word [gs:word 21538], 8
    db 0x66
    enter 8, 0
    mov [gs:bp-20234], ebx
    db 0x66
    leave
    lfs si, [fs:word 28839]
    mov sp, 0x7006
    push cx
    pop bx
    db 0x66
    enter 8, 0
    db 0x66
    leave
    push dword [ss:si+2208]
    pop dword [gs:si-19666]
    cmp edx, -63
    lahf
    or word [si+16], -19
    int 49
    dw 0x8C5
    jmp word 0xA000:b79
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
b79:
    xor dl, [bx+si+121]
    mov [gs:word 37345], ax
    mov si, 0x7F
    jbe strict near x114
    movsx edx, word [si-124]
    add [ss:si-20605], dx
x114:
    or dx, ax
    lgs edi, [fs:bx+32539]
    or edx, [gs:bx+di+15826]
    mov [bx+di-382], ax
    mov eax, [edi+124]
    mov esp, [fs:edi+48488]
    push word [edi-1]
    lss esp, [fs:bx+32551]
    push word 0x3A97
    popfw
    mov ecx, edi
    int 49
    dw 0x8D5
    push word 0x3217
    push word 0xB000
    push word b80
    iretw
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b80:
    add [ds:ecx*2-446], ch
    pushaw
    popaw
    mov cx, [gs:edi+43586]
    stc
    sub si, 2
    jns short x115
    mov di, [fs:word 48946]
x115:
    int 49
    dw 0x8D5
    jmp strict near b81 + 0
b81:
    jge strict near x116
    mov bp, 0xFFFF
x116:
    movzx esi, byte [bx+16]
    movzx eax, word [bx]
    movzx edx, byte [dword 3]
    sbb ecx, 1
    mov [bx+16], ch
    mov word [word 127], -87
    adc ax, -4
    lock cmpxchg [bx+4114], edi
    int 49
    dw 0x8D5
    push word 0x3286
    push word 0x9000
    push word b82
    iretw
    times 7 db 0xCC
b82:
    push word 0x7FF1
    pop sp
    push dword -20
    lock sub [bx+10085], bp
    sbb edx, 121
    mov edi, 0x4065
    mov di, [es:bx+di-5112]
    call strict near x117
    jmp strict near x118
x117:
    mov [bx+8], al
    sub di, 2
    mul bx
    ret
x118:
    xor dx, si
    int 49
    dw 0x8C5
    jmp word far [fs:bx+24371]
b83:
    mov bx, [fs:word 40764]
    add cx, [bx+4]
    xor ebx, ecx
    movsx edx, word [gs:word 27646]
    stc
    lss esp, [fs:word 48958]
    fdiv st0, st1
    mov ebp, 19
    bt dword [gs:ebp*4+25070], ebp
    sar bp, 6
    mov edx, [es:word 11376]
    fst qword [word 10078]
    int 49
    dw 0xC5
    mov cx, b84
    jmp cx
    times 3 db 0xCC
b84:
    cbw
    call word far [fs:dword 48964]
    jmp strict near x120
x119:
    dec dword [word 8016]
    mov word [gs:dword 3072], 29096
    mov esi, [fs:word 24392]
    retf
x120:
    mov bx, 0x750
    mov si, 0x1860
    mov cx, 3
x121:
    add [si+8], ax
    add bx, 4
    add si, 4
    dec cx
    jnz strict near x121
    jz strict near x122
    movzx ecx, word [gs:si-5492]
x122:
    int 49
    dw 0x8D4
    jmp strict near b85 + 0
    times 6 db 0xCC
b85:
    push bp
    pop di
    inc edx
    jno strict near x123
    mov [bx+4], dx
    sar bp, 7
x123:
    mov sp, [fs:bx+si+32644]
    push dword [bx+4240]
    pop dword [es:si+29712]
    add di, 14
    imul cx, [gs:esi+25491], 73
    dec word [esi]
    int 49
    dw 0x8D5
    mov dx, b86
    jmp dx
    times 7 db 0xCC
b86:
    fnstsw ax
    and ax, 0x38FF
    mov word [esi-4365], 0x8001
    xor dx, dx
    div word [esi-4365]
    mov [gs:bx+si-29640], bp
    bt di, 12
    jc strict near x124
    xchg bp, [es:si+13316]
    lea ebx, [bx]
x124:
    mov eax, 0xFFFFFFFF
    mov bx, [fs:bx+30706]
    mov di, [eax+5987]
    mov [es:bx+si+18337], ax
    push word 0xC031
    pop ss
    mov esp, 0x2413
    push dword 71
    mov ds, word [fs:si-31004]
    fld qword [si+3]
    int 49
    dw 0x1
    jmp strict near b87 + 0
    times 16 db 0xCC
b87:
    sbb [gs:bx+si+12267], edi
    mov cl, 4
    rcr al, cl
    cwd
    sub esi, [bx+si-15161]
    neg esi
    mov ax, [bx+18598]
    fsubr qword [es:bx+25862]
    lea esp, [esp+2]
    pushaw
    popaw
    mov sp, [fs:word 48981]
    pop ebx
    sar di, 1
    int 49
    dw 0x8C5
    jmp word far [fs:word 40791]
    times 4 db 0xCC
b88:
    movsx ebx, word [gs:word 23550]
    xor edx, [word 45076]
    mov bp, 0x5367
    push dword 0x3A13
    popfd
    push word 0xBD62
    pop es
    mov sp, [fs:bp+3060]
    push word [dword 21355]
    pop word [esp-11429]
    int 49
    dw 0x8D5
b89:
    push bx
    push bx
    call strict near x125
    jmp strict near x126
x125:
    push ax
    pop dx
    cmp cx, 1
    inc word [ds:bp+12]
    mov [ds:bp+801], bl
    ret 4
x126:
    pushfd
    popfd
    mov ax, 0xFFFE
    adc [gs:bp+10393], ecx
    push ax
    pop di
    lea bx, [di+21353]
    movsx esi, word [ds:bp+di-25428]
    mov si, 0x2CD6
    mov di, 0x899C
    mov cx, [fs:word 24414]
    repne cmpsw
    movzx edx, word [es:bp+10768]
    mov bp, 0x8CF2
    int 49
    dw 0x8D5
    jmp strict near b90 + 0
    times 7 db 0xCC
b90:
    mov cx, 0x41CF
    mov [esp-11421], ah
    push dx
    pop dx
    mov edi, 0xAC24
    mov si, 0xA010
    mov di, 0x99E3
    mov cx, 64
    rep lodsd
    push word 73
    mov eax, ecx
    int 49
    dw 0x8D5
    mov bx, b91
    jmp bx
    times 15 db 0xCC
b91:
    mov eax, [fs:bp+di+30859]
    fldpi
    fsin
    fstp st0
    push dword [es:bp+15858]
    mov [ds:bp+si+4622], ax
    jnc strict near x127
    dec ebp
    mov di, [fs:di+9601]
x127:
    mov esi, 0x4BDC
    mov edi, 0xB9DF
    mov ecx, 9
    a32 gs rep movsd
    cmpxchg [gs:word 47152], ah
    lgs cx, [fs:di-23197]
    cbw
    mov si, 0xBA03
    int 49
    dw 0x8D5
    jc strict near b92 + 0
    jnc strict near b92 + 0
    times 3 db 0xCC
    times ((((0x1000 - 26 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 26 - ($ - $$)) & 0xFFF) : 0) nop
b92:
    mov si, 0x50CB
    mov di, 0x9A43
    mov cx, 100
    std
    gs repne cmpsw
    cld
    add [gs:word 28672], ax
    or di, 1
    sub cx, di
    push bx
    mov ax, x128
    call ax
    jmp strict near x129
x128:
    and cx, -4096
    sbb si, 1
    mov di, 0xA81D
    ret 2
x129:
    and [word 43033], ecx
    fistp qword [di]
    int 49
    dw 0x8C5
    jmp strict near b93 + 0
b93:
    mov bl, [di]
    push ax
    mov bp, [di-10257]
    pop dx
    push si
    push bx
    call strict near x130
    jmp strict near x131
x130:
    mov dx, 0xB7BA
    mov edx, [es:di+10704]
    mov word [di+14315], -76
    or bp, di
    ret 4
x131:
    and [di+8], esi
    inc byte [di-2060]
    push di
    push bp
    call strict near x132
    jmp strict near x133
x132:
    push word [gs:di+28289]
    pop word [dword 26624]
    mov si, [fs:esp+8837]
    mov [word 16432], dx
    mov [di+3], ax
    ret 4
x133:
    les cx, [fs:word 32623]
    lea di, [si+20481]
    setz byte [es:di+28671]
    lea cx, [word 20480]
    mov si, 3315
    btr word [gs:si+13101], si
    int 49
    dw 0x1
    jmp word 0x9000:b94
b94:
    push di
    call word [fs:word 32627]
    jmp strict near x135
x134:
    mov dx, [di-17101]
    mov bx, 0xBCED
    mov [bx+20486], esi
    ret 2
x135:
    les bx, [fs:esp-7545]
    mov bx, 0xE008
    mov si, 0x2000
    mov cx, 17
x136:
    fild dword [bx+1]
    fistp dword [si]
    add bx, -4
    add si, 4
    dec cx
    jnz strict near x136
    fild word [bx+si-4424]
    push word [gs:bx+di-6100]
    mov word [dword 10904], -69
    sub sp, -8
    popad
    lea eax, [word 24443]
    mov esi, 0xCF90
    mov edi, 0xFEF
    mov ecx, [fs:dword 49017]
    a32 repne scasw
    mov cx, 0x2843
    jno strict near x137
    movsx edi, word [esi+4224]
    movsx esi, word [si-4]
x137:
    not byte [gs:word 12296]
    int 49
    dw 0x8D5
    jmp strict near b95 + 0
    times ((((0x1000 - 31 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 31 - ($ - $$)) & 0xFFF) : 0) nop
b95:
    mov ecx, 2
    rol word [gs:word 8224], cl
    call strict near x138
    jmp strict near x139
x138:
    mov [word 53296], ax
    ret
x139:
    rol bx, 1
    btc word [word 54269], 15
    pop di
    pop si
    pop si
    sbb ax, di
    mov cx, 3
    sar dword [es:word 49128], cl
    popaw
    push cx
    push bx
    call word [fs:word 40829]
    jmp strict near x141
x140:
    cmp bx, si
    mov bp, [fs:esp+8795]
    mov esi, 0x7010
    mov di, [fs:si-4237]
    ret 4
x141:
    fist dword [ds:bp+864]
    mov edx, [fs:di+16236]
    int 49
    dw 0x8D5
    mov cx, b96
    jmp cx
b96:
    mov ebp, 0xEFD7
    mov esp, ebp
    push word [gs:bp+di-20468]
    mov ax, 0x30
    shld ebp, ebp, 19
    bt dword [di-18687], 17
    fild qword [di]
    xadd [gs:word 44128], ebp
    mov [di+8185], cx
    mov si, 0x400C
    mov di, 0x500F
    mov cx, 2
x142:
    add ax, [si]
    xor [si+4], ax
    add [di+4], ax
    add si, 12
    add di, 16
    dec cx
    jnz strict near x142
    mov bp, 0x1010
    push si
    call strict near x143
    jmp strict near x144
x143:
    mov ax, 0xBFE8
    ret 2
x144:
    fninit
    int 49
    dw 0x8D4
    mov bx, b97
    jmp bx
b97:
    xor ax, 1
    fld dword [word 49169]
    jc strict near x145
    mov bx, [fs:bp+di+16207]
    mov bp, [fs:word 40848]
x145:
    jbe strict near x146
    movsx ecx, word [esi]
x146:
    int 49
    dw 0x8C5
    jmp word [fs:di+28515]
b98:
    push word 16727
    setg cl
    lds di, [fs:di+12133]
    push esp
    pop ebp
    jp strict near x147
    dec word [ds:bp+di+18757]
    shld edx, eax, 1
    cwde
x147:
    inc word [ds:bp+di+4137]
    imul dword [di-20560]
    push word 0x3A83
    popfw
    lahf
    mov [ds:bp-26259], bh
    int 49
    dw 0x8D5
    jmp strict near b99 + 0
    times 14 db 0xCC
b99:
    push ebx
    pop ebp
    xadd [es:di+32717], bx
    mov word [es:si+24524], 7778
    add byte [esi-1], 124
    sub si, [di+16]
    int 49
    dw 0x8D5
    jmp strict near b100 + 0
    times 6 db 0xCC
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b100:
    dec edx
    add esp, [fs:di+24436]
    push cx
    pop cx
    mov si, 0x5ACC
    mov di, 0x6177
    mov cx, [fs:si+17617]
    std
    rep movsd
    cld
    adc [di-4], ch
    int 49
    dw 0x8D5
    jmp word [fs:di+24504]
    times 21 db 0xCC
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b101:
    and word [si+6132], 117
    test dword [si-1], 87
    fild word [gs:di+85]
    btr bx, 15
    or bx, 2
    mov si, 0x859C
    mov si, 0x4940
    mov di, 0x7FCE
    mov cx, [fs:di-43]
    movsw
    xor dword [di-13950], -57
    lea esi, [di-13834]
    int 49
    dw 0x8C5
    push word b102
    ret
b102:
    mov di, [di+12]
    jc strict near x148
    mov [ds:esi*8-132337], cl
x148:
    mov si, 0x993F
    mov di, 0xEFEE
    mov cx, 3
    rep stosw
    lea cx, [di-30877]
    mov cx, 0x8000
    mov [si], bx
    db 0x66
    enter 0, 0
    db 0x66
    leave
    jle strict near x149
    bswap esi
    test [dword 0], si
    mov di, 2507
    bt word [di-8339], di
x149:
    pop ebp
    pop edx
    pop ecx
    pop ebp
    push di
    mov di, x150
    call di
    jmp strict near x151
x150:
    mov bx, 0x23F3
    ret 2
x151:
    mov cx, 0x23F5
    int 49
    dw 0x1
    jmp word 0xA000:b103
b103:
    mov bp, 0xD00
    xchg sp, bp
    add ebp, 0
    pushfd
    popfd
    add bp, [word 32719]
    movsx ecx, word [bx-19122]
    cmc
    mov cx, 1
    rol byte [bx+21837], cl
    push dword [esp+61420]
    pushfd
    popfd
    mov si, 0xB840
    mov di, 0x6FF1
    mov cx, 64
    rep movsd
    lock sub [word 28913], dx
    int 49
    dw 0x8D5
    jmp word far [fs:bx+31666]
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
b104:
    mov sp, [fs:bx+si-32138]
    db 0x66
    enter 8, 0
    db 0x66
    leave
    fmul qword [gs:bx+di+2876]
    push word 0xBEEF
    pop es
    mov bx, 0xD938
    mov di, 0x393C
    mov cx, 2
x152:
    mov ax, [bx-4]
    mov [di+4], ax
    mov al, [bx+1]
    push word [bx+1]
    pop word [di+8]
    add bx, 2
    add di, 2
    dec cx
    jnz strict near x152
    mov bp, [es:word 54142]
    mov [es:bx+si+32404], ebx
    push word [si+8188]
    mov sp, [fs:bx+di+27951]
    push di
    pop bp
    fldpi
    fcos
    fstp st0
    lea esp, [esp+2]
    int 49
    dw 0x8D4
    jmp strict near b105 + 0
    times 10 db 0xCC
b105:
    mov [ss:bx+4155], di
    jns short x153
    cmp dword [ss:si-1120], 1000778127
x153:
    cwd
    lgs ecx, [fs:word 49069]
    fstp dword [ss:bx+32134]
    mov si, [bx+si+9940]
    lea ax, [word 10552]
    xor [ecx-40968], bl
    mov si, 0x795D
    mov di, 0xE128
    mov cx, [fs:ecx-22933]
    std
    lodsd
    cld
    cmc
    int 49
    dw 0x8C5
    mov bp, b106
    jmp bp
b106:
    lock xadd [bx+si+4495], ecx
    lea di, [word 14655]
    bswap ebx
    push dx
    mov si, x154
    call si
    jmp strict near x155
x154:
    mov cx, 0x7
    mov dx, 0
    div cx
    mov bx, [gs:di+3252]
    ret 2
x155:
    mov di, [ss:di-27719]
    mov bx, 0x5D30
    xlatb
    cmp dx, ax
    adc dx, dx
    mov si, 0x5D30
    mov bp, 0xA944
    int 49
    dw 0x8D5
    jmp strict near b107 + 0
    times 6 db 0xCC
b107:
    push si
    pop di
    jz strict near x156
    cdq
    sub si, 4096
    mov ecx, [gs:bx+3248]
x156:
    lea eax, [dword 59744]
    push bp
    pop si
    lea bp, [eax-16409]
    mov bp, 0x893E
    xadd [ds:bp+8192], edx
    mov bx, 0xEE21
    xlatb
    mov dx, [fs:bx+di+5222]
    mov bx, [gs:dword 26976]
    int 49
    dw 0x8D5
    jmp strict near b108 + 0
b108:
    call strict near x157
    jmp strict near x158
x157:
    cmc
    setnz al
    mov [bp-128], dl
    ret
x158:
    mov bx, 0x8C8
    mov di, 0x2944
    mov cx, 40
x159:
    add [di+4], ax
    fild word [bx+8]
    fistp dword [di]
    push word [bx]
    pop word [di-4]
    add bx, 4
    add di, 4
    dec cx
    jnz strict near x159
    inc edx
    fbstp  [ss:bx+32742]
    lock cmpxchg [bx+di+22002], di
    mov esi, [fs:bx+di+19565]
    sbb byte [ss:word 3311], -40
    push word 0xC001
    pop ds
    lea esp, [esp+8]
    int 49
    dw 0x8D5
    push word b109
    ret
b109:
    lea ax, [bx+si+17448]
    mov word [ds:esi*2-2366], 29519
    mov [di-10740], si
    fild word [bx+16]
    fldpi
    fcos
    fstp st0
    mov bx, 0xECF6
    xchg sp, bx
    push cx
    pop bp
    mov ax, [gs:bx+di+3598]
    seta byte [gs:bx+14614]
    movsx ebx, byte [gs:esi+46737]
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0xBCC31, 0xFFFFF, 0xF3, 0xC
    DESC 0x342535E5, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xC36A5, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0xD4888, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0000, 0xFFFF, 0xF2, 0x0
    DESC 0xD0000, 0xFFFF, 0xF3, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF2, 0x0
    DESC 0xE0010, 0xFFFF, 0xF3, 0x0
    DESC 0xC8000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0031, 0xFFFF, 0xF3, 0x0
    DESC 0xE0000, 0xFFFF, 0xF3, 0x0
ktab:
    times 34 db 0
    dw 0xA5DD
    dw 0xEFBF
    dw 0xC800
    dw 0xA5DC
    dw 0xEFFF
    dd 0x9D9C
    times 2 db 0
    dw 1
    dd 0xFFFF
    dw 3
    times 1 db 0
    dw 0x2
    dw 0xB952
    times 1 db 0
    dd 0xFFFFFFFF
    dw 0xF000
    times 2 db 0
    dd 0xD106
    times 3 db 0
    dw x8
    dw 0xB000
    dw 100
    times 2 db 0
    dw 0xEFFE
    times 2 db 0
    dw x11
    dw 0x8000
    dw x16
    dw 0x8000
    times 1 db 0
    dd 0xB110
    times 1 db 0
    dw 0x0
    dw 0xDB6A
    dd 0xCAE4
    dw 1
    dw x23
    dw 0xB000
    times 1 db 0
    dd 0xFFFFFFFE
    dw 0xC001
    dw 0
    dw b22
    dw 9
    dw x26
    times 2 db 0
    dw 0xD108
    times 1 db 0
    dw x28
    dw 0xA000
    dw b25
    dw b26
    dw 0xEF81
    times 1 db 0
    dw 0xA104
    dw 0xC0FE
    dw 0xD000
    dw b29
    dw x31
    times 3 db 0
    dw 0xD101
    dw x36
    dw 0xA000
    dw b31
    dw 0x9000
    times 1 db 0
    dd 0x3120
    dw 0xDFF0
    times 3 db 0
    dw 0xB188
    dw x44
    times 2 db 0
    dw 0x7ADF
    dd 1
    dw 0x25
    times 1 db 0
    dw 0xC800
    dw 0x3010
    dw 0xB7F
    times 1 db 0
    dw b38
    dw 0x37F
    times 3 db 0
    dw x53
    dd 0x4102
    times 3 db 0
    dw x61
    times 3870 db 0
    dd 0xDF13
    dw 0xAAE0
    dw 0xC400
    dd 0x8AE0
    dw 8
    times 3 db 0
    dw 0xB7F
    times 2 db 0
    dw 0x709C
    dw 0xD6D3
    times 1 db 0
    dd 0xFFFC
    dw 0xC001
    dw x72
    dw 0x7F
    dw 0xF000
    times 1 db 0
    dw 4
    dw 0xFED
    times 3 db 0
    dw 9
    times 1 db 0
    dw 0xC400
    times 1 db 0
    dd 0xFFFF
    dd 0xB532ECF1
    times 1 db 0
    dw 0x1FFE
    dw 0x555F
    times 1 db 0
    dw 0xFFFE
    times 3 db 0
    dw 0xEFF8
    dw 0xBAE0
    dw 0x9AD8
    dw 0xD000
    times 1 db 0
    dw 0xEE10
    dw b55
    times 2 db 0
    dd 0xB5320CF4
    dd 0x0
    dw 0xBD18
    dw 0xEFFE
    times 2 db 0
    dw 0xD5FB
    times 2 db 0
    dw b64
    dw 64
    times 2 db 0
    dw b65
    dd 0xA000
    dw 0xF000
    times 3 db 0
    dw x97
    dd 0x1772
    dw 0x176D
    dw 0xD294
    dw 100
    dw x103
    times 1 db 0
    dw b74
    dw 0xA000
    times 3 db 0
    dw 0xD000
    times 1 db 0
    dd 0x7FE0
    times 1 db 0
    dw 0x0
    dw 0xD439
    times 3 db 0
    dd 0x80
    times 1 db 0
    dw b76
    times 1 db 0
    dw x112
    times 2 db 0
    dw 0x2758
    dw 0xEB19
    times 3 db 0
    dd 0x1BE
    dw 0xCB40
    times 2 db 0
    dd 0x3002
    dd 0x8000
    dw 0xE001
    times 2 db 0
    dw 0x1FF8
    times 2 db 0
    dw b83
    dw 0xA000
    times 2 db 0
    dw 0x87
    dd 0x4FE0
    dw 0xE000
    dw x119
    dw 0xB000
    dd 0x8C6D
    dw 0xA000
    dw 0x1762
    dw 0xBFFF
    times 3 db 0
    dw 0xAE81
    dw b88
    dw 0xB000
    dw 0x7CF4
    times 1 db 0
    dw 33
    dd 0x400E
    dw 0xB010
    dw 0x2010
    dw 0xD000
    times 3 db 0
    dw 0xFFFF
    dw 0x8000
    dw 0xC400
    dw x134
    dw 0xCF3
    dw 0xC001
    dd 64
    dw x140
    dw 0x7CEF
    times 2 db 0
    dw 0x801B
    times 2 db 0
    dd 0x9008
    times 3 db 0
    dw 0xD00F
    dw 0x3FA4
    dw b98
    dw 0x4024
    dw 0xD06C
    dd 0xFFFF8D1D
    times 1 db 0
    dw 100
    dw b101
    times 2 db 0
    dw 33
    dw b104
    dw 0x8000
    dw 0xCD0
    dw 0xECD0
    dd 0xD948
    dw 0xCFA1
    dw 7
    times 2 db 0
    dw 0x893E
    dd 0x493F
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
    mov dword [NIDT + 52 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 53 * 8], 0x00080000 + h0i
    mov dword [NIDT + 53 * 8 + 4], 0x0000EE00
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
    mov ecx, 1108
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x1D5B4E17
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
x160:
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
    jb x160
    mov edi, 0xC0
x161:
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
    jb x161
    mov edi, 0xE0
x162:
    mov eax, edi
    sub eax, 0xE0
    and eax, 0x1
    shl eax, 12
    add eax, 0x44207
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0xF0
    jb x162
    mov edi, 0xF0
x163:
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
    jb x163
    mov edi, 0x27
x164:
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
    jb x164
    mov edi, 0x28
x165:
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
    jb x165
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xD36E
    push dword 0xF000
    push dword 0xC000
    push dword 0xBCF8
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
