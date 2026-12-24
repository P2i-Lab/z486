; p2i_rpg11: random virtual-8086 code whose pages keep vanishing, 11 of 21: every block's registers, flags and memory. The words demanded are a real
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 33, 110 blocks, at most 11 pages there
RCAP  equ 11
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
FHASH equ 0x24010
NFT   equ 65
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
    HB 8, 1
    HB 10, 1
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
    rol edx, 5
    add edx, [FHASH]
    mov dword [FHASH], 0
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
%macro HX 2                          ; vector, 1 = with an error code
hx%1:
%if %2 = 0
    push dword 0
%endif
    push dword %1
    jmp strict near hexc
%endmacro
    HX 0, 0
    HX 5, 0
    HX 6, 0
    HX 11, 1
    HX 12, 1
    HX 13, 1
hexc:                                ; a fault that the program wanted: vector and error code into the block's hash, on behind the instruction
    pushad
    push ds
    push es
    mov cx, 0x10
    mov ds, cx
    mov es, cx
    lea ebp, [esp + 8]
    mov eax, [ebp + 40]
    mov esi, CODE_BASE + fttab
    mov ecx, NFT
.l: cmp [esi], ax
    je .f
    add esi, 4
    dec ecx
    jnz .l
    pop es
    pop ds
    popad
    jmp strict near hbad
.f: mov ax, [esi + 2]
    mov [ebp + 40], eax
    mov eax, [FHASH]
    rol eax, 5
    add eax, [ebp + 32]
    rol eax, 5
    add eax, [ebp + 36]
    mov [FHASH], eax
    pop es
    pop ds
    popad
    add esp, 8
    iretd
hnm:                                 ; device not available: CR0.TS off, the x87 instruction again
    clts
    push eax
    push ds
    mov ax, 0x10
    mov ds, ax
    add dword [FHASH], 0x7007
    pop ds
    pop eax
    iretd
hmf:                                 ; an x87 error: its status into the hash, the waiting instruction again
    push eax
    push ds
    mov ax, 0x10
    mov ds, ax
    xor eax, eax
    fnstsw ax
    and ax, 0x38FF
    rol dword [FHASH], 5
    add [FHASH], eax
    fnclex
    pop ds
    pop eax
    iretd
h54: push eax                        ; CR0.TS on
    mov eax, cr0
    or al, 8
    mov cr0, eax
    pop eax
    iretd
cg0: push eax                        ; gates to level 0: no parameter
    push ds
    mov ax, 0x10
    mov ds, ax
    add dword [FHASH], 0xC600
    pop ds
    pop eax
    retf
cgp: push ebp                        ; two double words: a value and the address of a double word
    mov ebp, esp
    push ds
    push eax
    push ecx
    mov ax, 0x10
    mov ds, ax
    mov ecx, [ebp + 12]
    mov eax, [ebp + 16]
    add eax, [ecx]
    mov [ecx], eax
    rol eax, 7
    add [FHASH], eax
    pop ecx
    pop eax
    pop ds
    pop ebp
    retf 8
cgw: push ebp                        ; a 16-bit gate, two words
    mov ebp, esp
    push ds
    push eax
    mov ax, 0x10
    mov ds, ax
    movzx eax, word [ebp + 8]
    add ax, [ebp + 10]
    add [FHASH], eax
    pop eax
    pop ds
    pop ebp
    o16 retf 4
l3g: push eax                        ; behind a gate to the same level
    pop eax
    retf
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

lstart:
BITS 16
b0:
    rcr edx, 1
    mov cx, 9
x1:
    inc di
    loop x1
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    or bx, 0x4000
    bsf si, bx
    fldpi
    fbld tword [gs:word 10224]
    fstp st0
    bswap ebx
    int 49
    dw 0x40
    jmp word far [fs:word 48097]
    times 10 db 0xCC
b1:
    test [gs:word 20472], edx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    push si
    call strict near x2
    jmp strict near x3
x2:
    push ax
    pop ax
    mov di, [word 19377]
    ret 4
x3:
    mov si, 0x9BAF
    mov di, 0x1C6F
    mov cx, 1
    repne scasd
    frndint
    int 49
    dw 0x8D5
    push word 0x3213
    push word 0xA000
    push word b2
    iretw
b2:
    mov cx, [word 22570]
    fnstsw ax
    and ax, 0x38FF
    jc strict near x4
    or [si+1], dh
    mov [dword 15284], bl
    mov [si-28673], ax
x4:
    lgs di, [fs:dword 48101]
    fistp dword [di+130]
    int 49
    dw 0x8C5
    jmp word 0x8000:b3
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b3:
    fild dword [di+4]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x9707
    jl strict near x5
    mov bp, [bx+si+25813]
    mov bp, 1807
    bt word [ds:bp+si-9998], bp
x5:
    mov [si-1180], bp
    push dx
    pop bp
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lea ecx, [bx+si-23873]
    mov si, 0x7006
    mov di, 0x5C70
    mov cx, [fs:bx+si-27428]
    gs rep movsw
    int 49
    dw 0x1
    jmp strict near b4 + 0
    times 11 db 0xCC
b4:
    mov si, x6
    call si
    jmp strict near x7
x6:
    shld dword [bx+2057], edx, 4
    lea cx, [word 20528]
    or eax, edi
    mov word [bx-1], 0xFFFF
    xor dx, dx
    div word [word 38662]
    pop bx
    jmp bx
x7:
    mov [di+12078], ax
    mov ah, [di+12077]
    lss sp, [fs:di+8041]
    or word [di], 30
    cmpxchg [di], edx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 2
x8:
    or esi, ebx
    loop x8
    mov sp, 0xFFFF
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x9:
    ret
x10:
    mov sp, 0x40E0
    mov si, [fs:word 23538]
    int 49
    dw 0x8C5
    jmp word 0xA000:b5
    times 8 db 0xCC
b5:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    sbb dl, cl
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    sub ax, [di+23779]
    mov esp, [fs:si+4168]
    push dx
    mov cx, [esp]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [si+4]
    mov dx, 0x4C72
    frstor [dword 35760]
    mov di, 0x1C70
    mov cx, 27
    mov eax, 0x7FFFFFFF
    rep stosd
    mov cx, [fs:di+20195]
    mov bx, 0x44C6
    xlatb
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fnstsw ax
    and ax, 0x38FF
    lea ax, [bx+1770]
    int 49
    dw 0x8C5
    jmp strict near b6 + 0
    times 12 db 0xCC
b6:
    jcxz x11
    xadd [es:bx+di-17702], bl
x11:
    mov [si], cx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    xor word [si+18148], 12212
    mov dx, 0x4BA8
    mov ebx, [di-4]
    or ax, 0x100
    bsf bp, ax
    mov sp, [fs:di+28390]
    pushaw
    popaw
    cmp [dword 18167], dx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0x80FE
    push word 0x3A83
    popfw
    lgs di, [fs:word 35783]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [si+10228], 1083681714
    int 49
    dw 0x8D5
    push word 0x9000
    push word b7
    retf
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b7:
    sub bx, 1
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push esi
    pop edx
    mov bx, 0x6BB0
    mov di, 0x9BAF
    mov cx, 5
x12:
    mov [di-4], al
    add bx, 4
    add di, 4
    dec cx
    jnz strict near x12
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [dword 35756], cx
    add ax, 4096
    push dword -32
    mov [bx+di+25663], di
    push word 0xC8FC
    pop ds
    movzx eax, word [es:dword 21618]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:dword 35787]
    fldpi
    fldpi
    fmulp st1, st0
    mov sp, 0xFFFE
x13:
    pop dword [es:bx-12120]
    times 17 db 0xCC
x14:
    mov sp, 0x80FA
    fld1
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bx+di-31671]
    push word 14
    mov al, [ds:dword 24648]
    int 49
    dw 0x8D5
    push word 0x3256
    push word 0xA000
    push word b8
    iretw
b8:
    db 0x66
    enter 16, 0
    db 0x66
    leave
    mov si, 0xD7BA
    mov di, 0x433A
    mov cx, 3
    std
    repne scasb
    cld
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    dec esi
    or [gs:bx+4164], di
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x15
    inc word [bx-11132]
x15:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push bx
    call word 0xA000:x16
    jmp strict near x17
x16:
    and ebx, [bx+1148]
    retf 2
x17:
    movsx edx, ax
    int 49
    dw 0x8C5
    push word 0x8000
    push word b9
    retf
b9:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    ficomp word [gs:word 49151]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 32767
x18:
    bound ax, [fs:word 27602]
x19:
    mov si, 0xEFFE
    mov fs, si
    add si, -30
    jns short x20
    add word [es:dword 15627], 125
x20:
    push si
    pop si
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fild dword [gs:word 61440]
    fxtract
    fstp qword [word 20548]
    fstp dword [dword 28733]
    rcr word [word 16447], 4
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 5
    rcr byte [es:word 11377], cl
    int 49
    dw 0xD5
    push word b10
    ret
b10:
    call strict near x21
    jmp strict near x22
x21:
    mov bx, [es:word 13705]
    sbb ebx, ebx
    shr ah, 3
    ret
x22:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xB10C
    push esp
    pop ebp
    mov ax, 0x4041
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebp, 125
    jl short x23
    cmp edx, [ds:bp]
x23:
    mov si, 0x705D
    mov di, 0x5C13
    mov cx, 7
    std
    rep lodsd
    cld
    mov edi, 0xC68
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0x3120
    push dword 598563018
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x24:
    pop dx
x25:
    mov sp, 0x311C
    mov esi, 0x85C3
    mov edi, 0x2C71
    mov ecx, 64
    a32 rep stosd
    int 49
    dw 0x8D5
    jmp strict near b11 + 0
    times 1 db 0xCC
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b11:
    push dx
    pop dx
    mov edi, 0xA100
    mov esp, edi
    sidt [gs:bp+4032]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push word 84
    fcomp dword [ds:bp-10957]
    mov sp, 0xFFFE
x26:
    popad
x27:
    mov sp, 0xA0FE
    int 49
    dw 0x8D5
    jmp strict near b12 + 0
    times 9 db 0xCC
b12:
    mov [gs:word 38287], di
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    jz strict near x28
    shl word [esi+edi*4-153780], 1
x28:
x29:
    db 0x66, 0xE9
    dd 0x2EF2E
    times 4 db 0xCC
x30:
    mov di, 0x2B83
    sbb ax, dx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x40
    mov di, 0x1C90
    mov cx, [fs:dword 28728]
    std
    repne cmpsd
    cld
    int 49
    dw 0x8D5
b13:
    dec word [ds:bp-4]
    lss esp, [fs:bp-16594]
    push word 31271
    mov sp, 0xFFFF
x31:
    pop word [ds:bp]
x32:
    mov sp, 0x710A
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    pop di
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [fs:bp-16588]
    shr di, 6
    add ax, 7
    mov edi, 0x4830
    mov si, 0x8041
    mov di, 0x62BE
    mov cx, 33
    rep lodsd
    adc word [es:bp+si-3476], 18
    ja strict near x33
x34:
    db 0x66, 0xE9
    dd 0x4D231
x35:
    movsx esi, word [di-6797]
x33:
    int 49
    dw 0x8D5
b14:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dl, [edi+3450]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [fs:di-4732]
    jmp strict near x37
x36:
    inc word [bx+6806]
    inc si
    mov [bx+26844], bx
    add [di-4732], bh
    retf
x37:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edi], di
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [bp-26845]
    int 49
    dw 0x8D5
    jmp word 0xA000:b15
    times 18 db 0xCC
b15:
x38:
    int 0x1
x39:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x203F
    mov bx, 0xA040
    mov cx, 5
x40:
    mov ax, [di+1]
    mov [bx+1], ax
    fild word [di-4]
    fistp dword [bx-4]
    movzx eax, byte [di+8]
    add di, 2
    add bx, 2
    dec cx
    jnz strict near x40
    fld qword [ds:ebp+ebp*2+1972]
    inc word [bx-22543]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x710E
    enter 32, 2
    leave
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [fs:di+20477]
    jmp strict near x42
x41:
    movsx ebx, dl
    sub bx, [es:bp-21664]
    xadd [di+20470], dx
    mov si, [fs:di-4095]
    retf
x42:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    adc word [di+1], 14116
    int 49
    dw 0x8D5
b16:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fimul word [es:bp+si-23801]
    sbb word [ds:bp+si-249], 124
    mov ss, word [fs:bp+di-16651]
    mov esp, 0xCA40D124
    pushaw
    popaw
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ebp, dl
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x43:
    lidt [di+126]
    times 12 db 0xCC
x44:
    mov sp, 0xFFFF
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x45:
    pop dword [es:edi+8990]
    times 9 db 0xCC
x46:
    mov sp, 0xD124
    dec ecx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 109
    sahf
    int 49
    dw 0x8D5
    push word 0x9000
    push word b17
    retf
b17:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    push esp
    pop ebx
    mov si, 0xB040
    mov di, 0x3C6F
    mov cx, 4
    rep movsb
    and bp, [dword 4161]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fnstsw ax
    and ax, 0x38FF
    jnc strict near x47
    mov ah, 143
    sahf
    mov dl, [bx+di+12060]
    mov cx, 0
x48:
    div cx
x49:
x47:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xA0FE
    mov sp, ax
    pushad
    popad
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    btc word [bx+di+16202], 3
    mov word [es:si-25558], 10
    or word [bx+di+12060], 0x1000
    bsr ax, [bx+27535]
    mov bx, 0x136E
    xlatb
    int 49
    dw 0x40
    mov bp, b18
    jmp bp
    times 7 db 0xCC
b18:
    shl word [bx+si-13162], 1
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [bx+di-15603], -11
    mov word [bx+si-29556], 1301
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    cmp cx, 4096
    int 49
    dw 0x8D5
    jmp word far [fs:bx+si-21344]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
b19:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xD789
    mov gs, cx
    mov sp, [fs:bx+di-16267]
    push word [bx+si+20408]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    and bx, [word 45123]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    lds eax, [fs:word 20568]
    xchg ax, [eax+eax*8-123836]
    push word 0xDFF0
    pop ss
    mov esp, 0x7108
    push dx
    pop cx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fld st0
    mov dword [di+29645], 0x8001
    xor edx, edx
    div dword [di+29645]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x0
    jmp strict near b20 + 0
b20:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    lfs bp, [fs:si-24550]
    lock sub [ds:bp+di+15973], ax
    jecxz x50
    inc word [di-7785]
x50:
    not word [ds:bp+di+1109]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    sub bx, 6765
    adc byte [gs:si-14341], 125
    lea di, [bp+di+24160]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp], bx
    adc [si-128], dh
    int 49
    dw 0x8D5
    jmp strict near b21 + 0
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b21:
    push word [word 27571]
    mov [word 7694], cx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si+2213], eax
    adc [ds:bp-27978], bh
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    lss sp, [fs:bp+si-24076]
    push word 0x3213
    popfw
    mov sp, 0xFFFF
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x51:
    pop word [bp+si+20428]
x52:
    mov sp, 0xE002
    int 49
    dw 0x8D5
    jmp word 0xB000:b22
    times 9 db 0xCC
b22:
    call strict near x53
    jmp strict near x54
x53:
    cmp si, [ds:bp-25901]
    ret
x54:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [ds:bp+di+18335]
    adc cx, [di-12277]
    mov sp, 0xFFFE
x55:
    o32 retf
x56:
    mov sp, 0xE002
    shrd edx, edx, 17
    int 49
    dw 0xC5
    jmp word 0xA000:b23
    times 11 db 0xCC
b23:
    call word [fs:word 20550]
    jmp strict near x58
x57:
    xor eax, [si+14494]
    mov [edi+132], dx
    mov dx, [si+132]
x59:
    db 0x66, 0xE9
    dd 0x2E1E7
    times 16 db 0xCC
x60:
    ret
x58:
    push word 0xCB25
    pop es
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    fbstp  [edi+3977]
    mov bx, 0xF8DF
    mov si, 0x8DC
    mov cx, 3
x61:
    inc dword [si]
    mov [si+4], al
    add bx, 8
    add si, 4
    dec cx
    jnz strict near x61
    pop dx
    pop bx
    pop cx
    mov si, 0x48E0
    mov di, 0xB959
    test ch, ch
    int 49
    dw 0x8C5
    jmp word far [fs:di+22255]
b24:
    or ecx, [ss:si-7226]
    cmp [ds:edi*4-142348], cx
    sbb ax, [ss:di+1695]
    mov word [di-8321], 0x1
    xor dx, dx
    div word [si+20472]
    call word [fs:di-18699]
    jmp strict near x63
x62:
    movzx ebx, word [ss:si-6370]
    add [edi-28781], esi
    mov si, [si+64]
    mov si, 0xFFFF
    pop si
    jmp si
x63:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    enter 8, 0
    mov [ds:bp+di+18088], ebx
    db 0x66
    leave
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    lgs bp, [fs:di+30455]
    int 49
    dw 0x8D5
    jz strict near b25 + 0
    jnz strict near b25 + 0
b25:
    fstp qword [es:bp+di-9195]
    fldpi
    fcomp dword [ds:bp+di-6067]
    mov di, 0xF197
    mov [di-14521], ah
    push edi
    pop ebp
    int 54
    fild dword [es:di-923]
    int 49
    dw 0x8D5
    jz strict near b26 + 0
    jnz strict near b26 + 0
    times 14 db 0xCC
b26:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    xor al, al
    mov [gs:di+26500], dl
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    les ecx, [fs:di+7869]
    dec bp
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lea edi, [di-10426]
    mov [gs:ecx-47759], edx
    inc eax
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
b27:
    neg esi
    fiadd word [di+32763]
    mov di, [di-128]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov [word 59612], si
    int 49
    dw 0x8D5
    jmp word [fs:ecx-39045]
b28:
    lea di, [word 59648]
    mov [di], di
    js strict near x64
x65:
    invlpg [word 59648]
    times 1 db 0xCC
x66:
x64:
    xchg di, si
    mov dword [gs:ecx-47759], 35
    mov bx, [gs:si-10936]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xF8DE
    mov sp, 3
x67:
    push dword [gs:bx+si+19569]
x68:
    mov sp, 0xE008
    jge short x69
    mov bp, 0x0
x69:
    movsx esi, word [bx+si+3826]
    int 49
    dw 0x8D5
    jmp strict near b29 + 0
b29:
    mov di, x70
    call di
    jmp strict near x71
x70:
    lea bp, [bx+124]
    ret
x71:
    push word 0xC386
    pop ds
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0xF962
    lea esp, [esp+4]
    mov dx, [fs:word 28764]
    xor byte [word 63718], 110
    mov bp, [gs:bx-10576]
    int 49
    dw 0x8C5
    push word b30
    ret
b30:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [bx+3777]
    mov di, 0xF020
    mov sp, di
    push edx
    pop ecx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    sbb bp, [ss:bx-14558]
    shld edi, edi, 1
    mov bx, 0x66BD
    xlatb
    int 49
    dw 0xC5
    jmp word 0xB000:b31
    times 14 db 0xCC
b31:
    call strict near x72
    jmp strict near x73
x72:
    mov cx, [bx+4]
    xor esi, [gs:bx-10575]
    mov bx, 0x7EC4
    xlatb
    ret
x73:
    shld word [bx-1], bx, 4
    mov si, 0x2
    mov esi, [fs:bx+si-20072]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 20
x74:
    xadd [word 42904], edi
    mov bh, [ss:word 48673]
    loopne x74
    int 49
    dw 0x8D5
    jmp word far [fs:word 20580]
b32:
    add di, 2
    mov word [word 51103], 63
x75:
    shl word [es:word 0xFFFF], 1
    times 3 db 0xCC
x76:
    sub bx, dx
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fstp tword [gs:word 61010]
    push word [es:word 10110]
    pop word [word 55196]
    int 49
    dw 0x8D5
b33:
    fild word [gs:word 56904]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x1
    mov dx, 0
    div cx
    lgs dx, [fs:word 4202]
x77:
    fild word [ss:word 0xFFFF]
x78:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov [word 11936], edi
    mov [gs:word 57680], esi
    mov dx, 0xFFFF
    int 49
    dw 0x0
    jmp word [fs:word 12398]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
b34:
    cmp bp, ax
    jz strict near x79
    setg byte [ss:word 50131]
x79:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [word 26524]
    fild word [word 58218]
    adc dx, -4
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    shrd dx, di, 15
    btc word [gs:word 61743], 11
    dec ax
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:word 28784]
    jmp strict near x81
x80:
    or di, [es:word 1916]
    mov byte [word 42912], -10
    mov [gs:word 8495], bl
    mov bp, 0xAFD1
    ret
x81:
    mov ecx, [fs:dword 20594]
    call strict near x82
    jmp strict near x83
x82:
    mov cx, [ds:bp+18468]
    ret
x83:
    int 49
    dw 0x8C5
    jmp word 0x9000:b35
b35:
x84:
    xchg dx, [es:word 0xFFFF]
x85:
    cmp dh, [word 30763]
    movsx ebx, word [word 63345]
    sub sp, 20500
    push esp
    pop edi
    mov sp, [fs:edi-20371]
    enter 16, 0
    leave
    mov ecx, 7
    rcl byte [gs:word 45358], cl
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x200C
    mov sp, dx
    pop dword [ss:ecx+10470]
    popad
    int 49
    dw 0xD5
    jmp word 0xB000:b36
    times 18 db 0xCC
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
b36:
    js strict near x86
    test word [gs:word 41296], -54
    imul bp, [word 20461], -37
    mov esi, [esp+40912]
x86:
    fbld tword [word 18335]
    fstp st0
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3A96
    popfw
    push si
    call word [fs:word 4219]
    jmp strict near x88
x87:
    rcr byte [word 18335], 6
    pushaw
    popaw
    adc bx, [gs:word 53551]
    ret 2
x88:
    mov sp, 1
x89:
    push word [gs:word 63776]
x90:
    mov sp, 0x2030
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    push di
    call word [fs:word 28797]
    jmp strict near x92
x91:
    sub ecx, 16384
    adc di, [word 10142]
    ret 4
x92:
    mov cx, [ss:word 8200]
    mov si, 0x17A3
    mov di, 0x2770
    mov cx, 7
    rep movsd
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    rcl dl, 2
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0xD5
    jmp strict near b37 + 0
    times 17 db 0xCC
b37:
    push bp
    mov dx, [word 26574]
    pop bp
    cli
    mov bp, [word 7782]
    sti
    int 54
    fld qword [gs:dword 61092]
    push dx
    push dx
    call strict near x93
    jmp strict near x94
x93:
    sar word [si], 1
    mov ecx, [esp+41750]
    dec ecx
    ret 4
x94:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    fnstsw ax
    and ax, 0x38FF
    int 49
    dw 0x8C5
    jmp word 0xA000:b38
b38:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x95:
    call strict near $ + 40
x96:
    mov sp, 0x2030
    lea si, [si+4045]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    sbb [gs:di-21565], si
    int 49
    dw 0x8D5
    jmp strict near b39 + 0
    times 23 db 0xCC
b39:
    lea di, [si-22387]
    aas
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 5
x97:
    cmp di, si
    sbb [di+22387], si
    add dx, cx
    loop x97
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:si+10483]
    fnstsw ax
    and ax, 0x38FF
    mov sp, 0xFFFF
x98:
    pop dword [es:di+26472]
    times 18 db 0xCC
x99:
    mov sp, 0x2030
    int 49
    dw 0x8C5
    jmp strict near b40 + 0
    times 23 db 0xCC
b40:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [gs:dword 38390]
    cmpxchg [ss:si-18328], di
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x97AF
    mov edi, 0x7A1
    mov ecx, 16
    std
    a32 rep stosw
    cld
x100:
    lock dec word [fs:word 0xFFFF]
x101:
    and bp, [di-19920]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ch, [word 42912]
    mov [si+28498], al
    int 49
    dw 0x8C5
    jmp strict near b41 + 0
    times 18 db 0xCC
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b41:
    stc
    mov ax, [si+28498]
    fnclex
    fldcw word [fs:word 28801]
    fldpi
    fldpi
    fmulp st1, st0
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mul bx
    cli
    sti
    and ax, [di-128]
    fild dword [si+28690]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:di+18690]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xCC8B
    mov es, di
    mov sp, 0xFFFE
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x102:
    popad
x103:
    mov sp, 0x2030
    db 0x66
    enter 4, 0
    db 0x66
    leave
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push esp
    pop edi
    stc
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xA7A0
    mov bx, 0x579F
    mov cx, 8
x104:
    add eax, [si+4]
    xor [si+1], eax
    mov eax, [si]
    mov [bx+4], eax
    add si, 2
    add bx, 4
    dec cx
    jnz strict near x104
    lea esp, [esp-2]
    int 49
    dw 0x8D4
    push word b42
    ret
    times 10 db 0xCC
b42:
    fild dword [bx]
    mov [es:di+22308], si
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x9000
    mov sp, si
    push word 37
    cmpxchg [si-14389], di
    mov eax, [bx+di-8224]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    enter 16, 0
    mov [si-134], edx
    db 0x66
    leave
    mov [esi+edi*4-47349], di
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xC031
    mov ss, ax
    mov esp, 0xBCEE
    push word 7570
    mov si, [es:bx+di+19477]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ss:di+27875], si
    int 49
    dw 0x8D5
    jmp strict near b43 + 0
    times 19 db 0xCC
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b43:
    pop dword [bx-14207]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x105
    jmp strict near x106
x105:
    mov [edi-2193], bx
    mov si, 0x2798
    mov ax, [fs:si+2285]
    ret
x106:
    test si, cx
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x107:
    push word 5
    times 6 db 0xCC
x108:
    mov sp, 0xBCF0
    mov word [ss:bx+di-6916], 15990
    mov esi, 0xA7A0
    mov edi, 0x94B0
    mov ecx, 0
    a32 rep stosd
    add cx, 4
    mov ecx, 0xA79C
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    add bp, [di+4848]
    sub [bx+di-17615], cx
    or word [word 23276], -57
    int 49
    dw 0x8C5
    jmp word 0x9000:b44
    times 17 db 0xCC
b44:
    rcr edi, 7
    cmp si, si
    jl strict near x109
    mov eax, [word 42914]
x109:
    mov di, 0x7790
    mov si, 0xA79F
    mov cx, 5
x110:
    mov [si], al
    fild dword [di+1]
    fistp dword [si+4]
    add di, 2
    add si, 4
    dec cx
    jnz strict near x110
    mov si, 0x57BF
    int 54
    fstp dword [di-4]
    int 49
    dw 0x8D4
    jmp word 0xB000:b45
b45:
    cmp edi, [di-6662]
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFE
x111:
    iretd
x112:
    mov sp, 0xBCF0
    push si
    mov cx, 9
x113:
    add bx, [ds:esi*2-30688]
    loope x113
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, ecx
    int 49
    dw 0x8D5
    jmp word 0x9000:b46
b46:
    lfs edx, [fs:si-10040]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push bx
    call strict near x114
    jmp strict near x115
x114:
    shld bp, bx, 10
    not di
    ret 2
x115:
    and [ss:si-10959], cx
    or ebp, 0x10
    bsr edi, ebp
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, 0
    daa
    dec ax
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lahf
    int 49
    dw 0x8D5
    jmp word [fs:word 7167]
    times 20 db 0xCC
b47:
    jl strict near x116
    mov dx, [si+64]
    mov bp, si
    mov ebp, [ss:esi+esi*4-109011]
x116:
    mov cx, [si-8222]
    or dword [si+28649], 0x1000000
    bsf edx, [si+28649]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    or dword [esi], -100
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [si+16]
    mov bx, 0x4D00
    xchg sp, bx
    cmp di, di
    pushfw
    popfw
    mov sp, [fs:bx-16620]
    push word 0x3AC2
    popfw
    int 49
    dw 0x8D5
    mov bx, b48
    jmp bx
    times 7 db 0xCC
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b48:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    or cx, [si-13624]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, 0
    aas
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fiadd word [es:esi+esi*2-18366]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:bp+9270]
    jmp strict near x118
x117:
    mov ax, 0xFFFF
    dec byte [es:esi+esi*2-12268]
    mov di, [fs:si+9290]
    ret
x118:
    mov [gs:bp+6501], ebp
    mov cl, 2
    rcl word [esi+esi*2-55213], cl
    int 49
    dw 0xD5
b49:
    fxch st1
    pop word [di+5737]
    mov dx, [fs:esi-7092]
    fisub dword [ds:esi*4-67241]
    mov si, 0xC7FF
    mov gs, si
    push si
    pop bp
    pushad
    mov edx, 32768
    popad
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    lea edi, [si+14145]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov bl, [es:word 34640]
    call strict near x119
    jmp strict near x120
x119:
    setnc byte [di-14021]
    add ebx, -4096
    mov [si-128], bp
    mov [word 65345], ax
    ret
x120:
    mov si, 0xE79F
    mov di, 0xA753
    mov cx, 4
    scasw
    int 49
    dw 0x8D5
    jmp strict near b50 + 0
b50:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    add dx, 44
    lahf
    mov ebx, [di+16522]
    fadd qword [di+16458]
    mov bp, [fs:si+21614]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0x6CFC
    xchg esp, eax
    push word [di+16458]
    int 49
    dw 0x8D5
    js strict near b51 + 0
    jns strict near b51 + 0
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b51:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    or dx, [bp+13780]
    sub di, 26
    add bx, si
    shr dx, 8
    mov [si+7045], ebx
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    xor cx, di
    cmp di, bx
    aas
    cmp ecx, 92
    jbe strict near x121
    or cx, -78
x121:
    add si, 2
    not word [ds:bp+si+13431]
    aaa
    int 49
    dw 0x11
    jmp word 0xA000:b52
b52:
    push word [esi-26267]
    pop word [word 42837]
    pop eax
    pop ebx
    mov sp, 1
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x122:
    push word 5
x123:
    mov sp, 0x6D02
    mov [di+16486], edx
    mov bp, [ds:bp-13524]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, 99
    jnp strict near x124
x124:
    int 49
    dw 0x8D5
    mov ax, b53
    jmp ax
    times 9 db 0xCC
b53:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:word 15377]
    fldz
    fldz
    fdivp st1, st0
    mov word [si+8510], 27039
    mov si, 0xE7A1
    or [es:si-18311], edi
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:esi+edi*4-223351]
    xchg di, di
    jc strict near x125
    sub cx, [si-4]
    mov di, [fs:si+29815]
x125:
    db 0x66
    enter 8, 0
    mov [bp+si-1975], edi
    db 0x66
    leave
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    lds di, [fs:si+13436]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xC400
    pop ds
    mov [si-26530], bp
    shld word [es:si-23293], di, 1
    int 49
    dw 0xC5
    jmp word 0x8000:b54
b54:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    cmp si, dx
    jge strict near x126
x127:
    sete byte [es:dword 0x20000]
    times 4 db 0xCC
x128:
x126:
    jnz short x129
    add bx, -4096
x129:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov ds, word [fs:word 15393]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    inc byte [gs:si-32736]
    mov sp, 1
x130:
    call strict near $ + 40
x131:
    mov sp, 0x6D02
    int 49
    dw 0x8D5
b55:
    fistp dword [es:di+26109]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x132:
    lgdt [di]
x133:
    and [word 32772], si
    mov bx, [esi-38482]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x134:
    push word 5
x135:
    mov sp, 0x6D02
    ja strict near x136
    cmp edx, edi
    lahf
    mov [gs:di-28999], bp
x136:
    cmp [ss:si+1358], edx
    int 49
    dw 0x8D5
    jmp word 0xA000:b56
b56:
    jc strict near x137
    adc bx, bx
    mov bx, [si+27055]
    sbb ecx, [word 30325]
x137:
    mov dx, 0x8000
    mov ax, [fs:di+2775]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xD000
    mov esi, 0xFFE
    mov edi, 0x9753
    mov ecx, 1
    a32 rep lodsw
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [fs:si+3112]
    mov [word 38863], edi
    sub ax, 4096
    mov bx, 0xA131
    xlatb
    int 49
    dw 0x8D5
    jmp word far [fs:bx+31481]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b57:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x138:
    call strict near $ + 40
x139:
    mov sp, 0x6D02
    mov sp, 0xFFFF
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x140:
    pop dx
    times 11 db 0xCC
x141:
    mov sp, 0x6D02
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 99
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x142:
    bound si, [fs:esi+31694]
x143:
    mov esi, 0x2786
    add si, 96
    mov si, x144
    call si
    jmp strict near x145
x144:
    add ecx, 4
    mov di, [edi-26451]
    neg edi
    ret
x145:
    int 49
    dw 0x8D5
    jmp word 0x8000:b58
    times 16 db 0xCC
b58:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx-4403], bl
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 2
x146:
    movsx esi, word [gs:bp+16345]
    loop x146
    fld dword [ds:bp-30019]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    inc dx
    mov bx, 0xB008
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    fabs
    cmp [dword 45066], di
    fld qword [ds:bp+785]
    jg strict near x147
    cmp [ss:word 11500], bp
x147:
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    jmp word 0xB000:b59
b59:
    lea ax, [bx+4143]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    das
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, [fs:esp-20682]
    pop word [ds:bp-4142]
    push word [gs:word 16457]
    pop word [bx-12296]
    xor word [es:bx+14156], -43
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xC34B
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
x148:
    db 0x66, 0xE9
    dd 0x13414
x149:
    int 49
    dw 0x8C5
    jmp word 0x8000:b60
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b60:
    fild dword [ds:bp-4144]
    fxtract
    fstp qword [gs:bx-12272]
    fstp dword [bx+4145]
    mov bx, 0x2C59
    xlatb
    btc word [es:bp+12190], 9
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    shrd si, di, 1
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [bx+17319]
    not dx
    mov di, 0xC031
    mov ss, di
    mov esp, 0xFEBD9CD0
    pushad
    mov edi, 1
    popad
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    pop ax
    adc edx, eax
    btr word [es:word 56412], 7
    xor bx, [es:dword 55118]
    mov ds, word [fs:bp+di-17454]
    int 49
    dw 0x8C5
    jmp strict near b61 + 0
    times 1 db 0xCC
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b61:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0xFA9A
    mov si, 2290
    btr word [ds:ebp*8-490879], si
    mov gs, word [fs:bp+8610]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x902
    sbb dx, [ds:bp+3560]
    popad
    mov dx, [fs:word 7230]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    adc di, [word 22350]
    pushaw
    popaw
    db 0x66
    enter 8, 0
    mov [gs:bp-11508], edx
    db 0x66
    leave
    and [ss:word 36080], bx
    int 49
    dw 0x8C5
    jmp word 0x9000:b62
b62:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:dword 38736], edx
    inc ecx
    lock xadd [es:word 38740], al
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [word 10066], -48
    int 49
    dw 0x8D5
    jmp strict near b63 + 0
    times 2 db 0xCC
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b63:
    jnc short x150
    mov bp, 0x4CE8
x150:
    lea esp, [esp-1]
    js strict near x151
    add edx, -4
    mov bx, 0x9125
    xlatb
    mov [bx+3], bx
x151:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x574C
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    xchg cl, [word 22472]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    add ax, 26465
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x374C
    mov di, 0x36CE
    mov cx, 64
    rep lodsd
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:si-7180]
    pop word [di]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:di-6794]
    push dword [gs:di-9938]
    pop dword [gs:di-1741]
    mov edx, [word 14094]
    adc si, dx
    int 49
    dw 0x8D5
    jc strict near b64 + 0
    jnc strict near b64 + 0
    times 4 db 0xCC
b64:
x152:
    int 0x80
x153:
    pushad
    popad
    jl strict near x154
    mov cx, [ss:di-13471]
x154:
    mov [ss:di+23709], ebp
    mov [dword 14042], si
    ror word [word 34642], 13
    push ax
    mov bx, [ss:di+17964]
    pop bp
    mov esi, 0x7750
    mov edi, 0x774F
    mov ecx, 33
    a32 stosb
    int 49
    dw 0xD5
b65:
    mov bx, 0x24C6
    xlatb
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x3750
    mov edi, 0xC2E8
    mov ecx, 0
    a32 rep movsd
    push word [bx+132]
    pop word [gs:edi+ecx*8-33504]
    add [word 14162], bl
    ficom dword [es:si-8190]
    fnstsw ax
    and ax, 0xFDFF
    int 49
    dw 0x8C5
    push word b66
    ret
b66:
    push word [gs:bx-29892]
    pop word [ss:bx-4017]
    push word 61
    mov cx, 1
x155:
    sub [ss:word 3344], dx
    dec di
    cmp [gs:word 57344], ebp
    loop x155
    xadd [es:word 30544], ah
    rol ch, 1
x156:
    pop word [gs:dword 0x1FFFF]
x157:
    lea dx, [word 6027]
    pushad
    mov eax, 2147483648
    popad
    mul ecx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    adc word [ss:dword 36081], 39
    int 49
    dw 0x8D5
    jmp strict near b67 + 0
b67:
    mov word [ss:word 60688], 92
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    and si, [es:word 52150]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xCF0
    lea dx, [esp+21139446]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fist dword [gs:word 8192]
    ja short x158
    imul dword [es:word 26444]
x158:
    int 49
    dw 0x801
    jmp word [fs:esp+21151564]
    times 1 db 0xCC
b68:
    mov dword [ss:word 7440], 845391963
    mov gs, word [fs:word 15432]
    push bp
    mov ax, [esp+21168128]
    pop ax
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    rcr dx, 2
    int 49
    dw 0x1
    jmp strict near b69 + 0
b69:
    mov byte [gs:word 28687], -8
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    adc [word 10066], cx
    mov bx, 0xE74D
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:esp+21170774], al
    int 49
    dw 0x8D5
b70:
    fsqrt
    pushfw
    popfw
    mov bp, [es:bx-32766]
    mov di, [bx-27594]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, dx
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    bswap edx
    mov bx, 0x4752
    or cx, cx
    mov sp, 1
x159:
    push word 5
x160:
    mov sp, 0x7CFA
    sub bp, ax
    int 49
    dw 0x8D5
    mov dx, b71
    jmp dx
    times 23 db 0xCC
    times ((((0x1000 - 43 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 43 - ($ - $$)) & 0xFFF) : 0) nop
b71:
    add dword [gs:word 57352], 1821324470
    cmp di, ax
    mov ecx, 0x80
    or ah, [es:bx-24564]
    xor eax, ebp
    fstp tword [ecx+18134]
    sub dh, cl
    jg strict near x161
    cmp bp, 2
    mov eax, [fs:bx+13560]
x161:
    xchg bl, [bx]
    lock cmpxchg [es:word 24057], ebp
    int 49
    dw 0x8D5
b72:
    mov [gs:word 34271], eax
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    sub si, 71
    mov sp, 0xFFFD
x162:
    pop dword [word 1864]
    times 1 db 0xCC
x163:
    mov sp, 0x7CFA
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, [fs:word 7246]
    push bx
    pop di
    not bx
    lea bp, [esp+21174092]
    jo strict near x164
    mov ecx, [gs:bp-9228]
    and bx, 1
    bt word [ds:bp+26675], 3
x164:
    push word 0xCD00
    pop sp
    push word [ds:bp-31940]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    aam
    push word 0xC803
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x8A88
    int 49
    dw 0xC4
    jz strict near b73 + 0
    jnz strict near b73 + 0
b73:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    pop ebp
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    add byte [word 24528], 45
    call word [fs:word 23632]
    jmp strict near x166
x165:
    or di, 0x800
    bsf si, di
    mov si, [word 18762]
    cmp [word 44208], di
    xor ebx, [es:word 63309]
    ret
x166:
    jz short x167
    mov [esp+21139430], dx
x167:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [es:word 59215]
    mov sp, 0xFFFF
x168:
    pop word [ss:word 7408]
x169:
    mov sp, 0xCD02
    mov si, 0x6FAC
    mov di, 0x3753
    mov cx, 8
    rep movsd
    mov si, [di+14424]
    mov [di+2], cx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    and byte [es:dword 61918], 39
x170:
    db 0x66, 0xE9
    dd 0x2BD67
x171:
    int 49
    dw 0x8C5
    jmp word [fs:di-6945]
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b74:
x172:
    db 0x66, 0xE9
    dd 0x162D1
x173:
    mov gs, word [fs:di+1252]
    mov bp, 0xF000
    mov fs, bp
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    js strict near x174
    inc word [dword 61441]
    cli
    movzx ebp, word [di-18291]
    sti
    or [di+6238], bl
x174:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fcos
    fstp st0
    sub ax, 934
    int 49
    dw 0x8D5
    jmp word [fs:dword 20713]
    times 15 db 0xCC
b75:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x7F
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    popaw
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    push bp
    call strict near x175
    jmp strict near x176
x175:
    mov eax, [ss:word 11504]
    or eax, [word 1984]
    ret 4
x176:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    popaw
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xC7FF
    pop ds
    les edx, [fs:word 28907]
    sub si, [gs:word 54303]
    mov dx, 0x2
    int 49
    dw 0x8D5
    mov di, b76
    jmp di
    times 5 db 0xCC
b76:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push word 15
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x7
    mov dx, 0
    div cx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xCF0
    xchg sp, si
    pushad
    mov esi, 255
    popad
    mov cx, 20
x177:
    mov dh, [esp+21229568]
    loop x177
    xor cx, [si-1]
    mov bp, 0xCDA4
    test [ds:bp-19864], si
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xCDA0
    int 49
    dw 0x8C5
    jmp word 0x8000:b77
b77:
    popaw
    mov ax, 0xB00F
    cbw
    mov [gs:word 50207], dx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov fs, word [fs:word 28913]
    int 49
    dw 0x8C5
    push word b78
    ret
    times 1 db 0xCC
b78:
    rcr bp, 2
    call strict near x178
    jmp strict near x179
x178:
    mov bx, [fs:word 15267]
    mov ecx, 0x8001
    mov edx, 0
    div ecx
    mov word [bx-128], 0x7
    xor dx, dx
    div word [bx-128]
    ret
x179:
    cmp ax, cx
    jz strict near x180
    push ecx
    mov ecx, [ss:bx+7408]
    pop edi
    pushfw
    popfw
    movsx ecx, word [ecx-12240]
x180:
    mov esi, 0xC3CF
    mov edi, 0xBF7C
    mov ecx, [fs:bx+di-21475]
    a32 rep movsd
    inc ax
    jno short x181
    mov [si-4], dx
x181:
    or word [bx+si+2977], 2266
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx+si+4084], ax
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x182:
    fldcw word [es:dword 0x20000]
    times 18 db 0xCC
x183:
    int 49
    dw 0x8C5
    mov bp, b79
    jmp bp
    times 8 db 0xCC
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b79:
    mov sp, 0xFFFF
x184:
    pop word [bx+si+4086]
x185:
    mov sp, 0xD00
    push word [bx+8558]
    pop word [gs:bx+di-19438]
    mov bx, 49
    bts word [bx+si+75], bx
    mov di, [word 61517]
    cmp dx, [bx+si-29808]
    mov [ds:esi+ecx*4], bx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    fcom qword [ds:esi*2-100010]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    mov ebx, 11
    btc dword [esi], ebx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFE
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x186:
    popfd
    times 8 db 0xCC
x187:
    mov sp, 0xD00
    lock cmpxchg [gs:esi+ebx*4+6033], cl
    mov si, 0xC012
    int 49
    dw 0x8D5
    jmp strict near b80 + 0
    times 4 db 0xCC
b80:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x188:
    int 0x1
    times 18 db 0xCC
x189:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    bt ebp, 26
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    shrd ebp, eax, 1
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x7
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0xC5
    jmp strict near b81 + 0
    times 8 db 0xCC
b81:
    cwde
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    xor word [es:bx+si-16354], 15553
    jecxz x190
    sbb cx, dx
x190:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x7F
    mov di, 0xBD14
    mov sp, di
    push dx
    mov cx, [word 16434]
    pop dx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fdiv dword [gs:bx-23535]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0xFFFFFFFE
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xF014
    mov di, 0x400C
    mov cx, 3
x191:
    cmp [di+1], ax
    add bx, 8
    add di, 4
    dec cx
    jnz strict near x191
    dec cx
    int 49
    dw 0x8D4
    jmp word far [fs:bx-29827]
    times 4 db 0xCC
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
b82:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sub [esi+4092], si
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    or esi, [word 49170]
    mov bx, [bx+4100]
    push dword 0x3AD3
    popfd
    fldl2e
    fldpi
    fsin
    fstp st0
    sets al
    int 49
    dw 0x8D5
    jmp strict near b83 + 0
    times 2 db 0xCC
b83:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x7031
    mov di, 0x6010
    mov cx, [fs:di-1123]
    std
    rep movsb
    cld
    push word 0xBB17
    pop gs
    mov si, [fs:word 31663]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    mov sp, [fs:si+9040]
    push ax
    pop dx
    mov cl, [es:di+8209]
    jns strict near x192
    mov [di-18314], ah
    mov dx, [fs:si+9042]
    mov ecx, [di+16415]
x192:
    int 49
    dw 0x8D5
    mov dx, b84
    jmp dx
    times 2 db 0xCC
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
b84:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    popad
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x193:
    ret
    times 7 db 0xCC
x194:
    mov sp, 0xBCD0
    lea cx, [si+28361]
    fild dword [es:di-20471]
    fxtract
    fstp qword [si]
    fstp dword [si-27810]
    ftst
    fnstsw ax
    and ax, 0xFDFF
    fistp qword [si-26675]
    mov bp, 0x5010
    mov cx, 3
x195:
    mov word [ss:si+13485], 82
    cmp bh, [si-4147]
    loopne x195
    jno strict near x196
    mov si, 0x1863
    and word [si+18312], 16672
    mov ecx, 1
    shl byte [gs:di+11935], cl
x196:
    int 49
    dw 0x8C5
    jmp strict near b85 + 0
b85:
    push esp
    pop esi
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jz strict near x197
    mov ah, 108
    sahf
    lea ecx, [di-13567]
x198:
    lgdt [si+2]
    times 16 db 0xCC
x199:
x197:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebx, -64
    lahf
    or si, 16384
    int 49
    dw 0x8C5
    js strict near b86 + 0
    jns strict near b86 + 0
    times 2 db 0xCC
b86:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [di-4263]
    mov sp, 0xFFFE
x200:
    popfd
    times 11 db 0xCC
x201:
    mov sp, 0xBCD0
    push dword [si+25375]
    pop dword [es:di-6795]
    inc word [di+16416]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 1
x202:
    and esi, [es:di+32756]
    adc si, cx
    loopne x202
    mov dx, 0x5FEF
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 200
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x203:
    bound cx, [fs:di+15304]
    times 9 db 0xCC
x204:
    add [di+30256], bx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [fs:di-1076]
    or byte [di+132], 16
    int 49
    dw 0x8C5
    jmp word 0x8000:b87
    times 6 db 0xCC
b87:
    sub sp, -28720
    push dword 110
    lds cx, [fs:di+7120]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [di-8627]
x205:
    in ax, dx
x206:
    cmp dx, 16384
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    fadd qword [dword 24560]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov bh, [esp+21164395]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    sbb cx, di
    int 49
    dw 0x8D5
    jmp strict near b88 + 0
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b88:
    and [esp+21212382], bh
    mov ecx, 1
    shl word [ds:ecx*8+24423], cl
    mov [di-4519], bl
    bts dword [di-25011], 28
    mov bp, [di-29104]
    movzx eax, word [ecx+40511]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fld st1
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, x207
    call si
    jmp strict near x208
x207:
    dec byte [ecx+36414]
    mov [di], cx
    ret
x208:
    mov esi, [ecx+24558]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    lds ax, [fs:di-1067]
    dec byte [ss:di-4863]
    fninit
    int 49
    dw 0x8D5
    jmp word 0x9000:b89
b89:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    or bx, si
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [fs:di-1061]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [fs:bx+di-9234]
    mov cx, 20
x209:
    movsx ebx, word [ds:dword 24561]
    dec ax
    cmp ebp, ebp
    adc bx, [word 2792]
    loop x209
    call strict near x210
    jmp strict near x211
x210:
    mov cx, 0x1CF2
    lea si, [di-1335]
    ret
x211:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [es:di+20499]
    and [di-1287], ax
    bt word [ss:di+31866], 6
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    add ebp, 0
    ja strict near x212
    imul edi, [si-19734]
    sub ah, dh
x212:
    sets byte [si-22840]
    int 49
    dw 0x8D5
    jmp word [fs:si-7914]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b90:
    fld dword [word 23223]
    test [ss:si-26072], ebx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    fistp word [esp+21188594]
    lea edi, [si-22533]
    or dword [si-4060], 976213431
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push word -90
    int 49
    dw 0x8C5
    jmp word 0xB000:b91
b91:
    ror edi, 10
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [fs:si-7912]
    int 54
    fidiv word [edi+1769226162]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x213:
    push bx
    times 13 db 0xCC
x214:
    mov sp, 0x2CFA
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    add esi, [gs:word 59008]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    add [edi+edi*2+1012640166], cx
    fild qword [es:di-25440]
    mov bx, 0x3232
    xlatb
    mov cl, [gs:bx+di+16687]
    int 49
    dw 0x8D5
    jmp word [fs:bx+10658]
b92:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x215:
    call strict near $ + 40
x216:
    mov sp, 0x2CFA
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    popad
    or eax, eax
    int 49
    dw 0x8C5
    jmp strict near b93 + 0
b93:
    mov [gs:word 28303], cx
    add bx, bp
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:word 23510]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    add esp, [fs:word 39896]
    pop di
    pop cx
    pop ax
    pop cx
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    xor cx, 1
    fmul qword [word 2788]
    inc word [es:word 53248]
    adc al, [esp+21139432]
    enter 8, 0
    leave
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    add esp, -24564
    push bp
    mov bx, [esp+21168128]
    pop si
    int 49
    dw 0x8D5
    jmp strict near b94 + 0
b94:
    or cx, [word 6888]
    xor cx, si
    int 54
    fild qword [gs:word 44687]
    mov si, 0x1A9C
    mov di, 0xF000
    mov cx, 33
    repe cmpsd
    or di, 0x10
    bsf dx, di
    mov dx, 0xCB9D
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [es:word 22512], 1839182652
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:word 15324]
    jmp strict near x218
x217:
    lea di, [word 24936]
    ret
x218:
    xor ebx, ecx
    fild dword [di]
    int 49
    dw 0x8C5
    jmp word 0x8000:b95
    times 7 db 0xCC
b95:
    mov si, 0x6ADD
    mov di, 0x7000
    mov cx, 2
    repe scasw
    add ax, dx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:si-3149], bh
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x5ADF
    mov di, 0x2FFC
    mov cx, 3
    rep stosb
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si-4095], di
    mov ecx, [si]
x219:
    db 0x66, 0xE9
    dd 0x2555A
x220:
    int 49
    dw 0x8D5
b96:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xor [di+2], dx
    mov esi, esi
    xor edx, 2
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    xor [dword 19168], cx
    mov esp, [fs:si+8447]
    add edx, 0
    pushfw
    popfw
    int 49
    dw 0x8D5
    mov ax, b97
    jmp ax
    times 5 db 0xCC
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b97:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    cdq
    call strict near x221
    jmp strict near x222
x221:
    not word [esp+21147646]
    ret
x222:
    sub sp, -4094
    push word 0x3256
    popfw
    jcxz x223
    mov bl, [si-4095]
x223:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x4AD1
    mov si, 0x6AE4
    mov cx, 5
x224:
    mov al, [di+4]
    cmp [si+4], eax
    add di, -4
    add si, 4
    dec cx
    jnz strict near x224
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    jnp short x225
    or bx, [ss:si+29168]
x225:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x226:
    in al, 0x40
x227:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x228:
    out dx, eax
x229:
    mov bp, 0x5497
    int 49
    dw 0x8C4
    jmp strict near b98 + 0
    times 20 db 0xCC
b98:
    cmp ecx, edx
    lahf
    mov dx, x230
    call dx
    jmp strict near x231
x230:
    movzx edx, word [es:si+5997]
    mov word [dword 19129], -95
    or cl, al
    or [ss:dword 21667], ah
    ret
x231:
    mov ecx, 12
    shl word [di+31], cl
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x6AE0
    mov di, 0x5FFF
    mov cx, [fs:bp+10060]
    rep lodsb
x232:
    mov dword [gs:dword 0xFFFFFFF0], 5
    times 19 db 0xCC
x233:
    lds bx, [fs:ecx+ecx*2+23525]
    mov [es:bx+si+37], ch
    int 49
    dw 0xC5
    jmp word 0xB000:b99
    times 22 db 0xCC
b99:
    mov bx, di
    dec ax
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fstp tword [ds:bp+di-18771]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fsqrt
    fstp st0
    mov di, 0x5FFF
    fnclex
    fldcw word [fs:word 15339]
    fldz
    fldz
    fdivp st1, st0
    pushfd
    popfd
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ebx, word [si-2753]
    popad
    fxch st1
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:word 31728]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 3
x234:
    lock cmpxchg [esp+21152726], bx
    loop x234
    xor ebp, ebp
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xAFFC
    mov di, 0xCFFC
    mov cx, 3
    repne cmpsd
    int 49
    dw 0x8D5
    mov ax, b100
    jmp ax
    times 11 db 0xCC
    times ((((0x1000 - 29 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 29 - ($ - $$)) & 0xFFF) : 0) nop
b100:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xC800
    mov ss, bx
    mov sp, 0x4000
    pushad
    popad
    mov di, 0xC000
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    test word [es:word 57342], -16
    mov [dword 49168], ebp
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [bx+5605]
    fild dword [bx+di+16388]
    fxtract
    fstp qword [ss:bx+14337]
    fstp dword [ebp+24066]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFE
x235:
    iretd
    times 6 db 0xCC
x236:
    mov sp, 0x4000
    int 49
    dw 0x8C5
    jmp strict near b101 + 0
b101:
    jp strict near x237
    mov word [es:di+1], 13775
    cmp [ss:word 8], dx
    dec word [ds:ebp*4+36872]
x237:
    mov eax, [ds:ebp*8+51332]
    add si, 16811
    mov ecx, 0x1
    mov edx, 0
    div ecx
    int 49
    dw 0x0
    cmp ecx, 52
    jz strict near b102 + 0
    jnz strict near b102 + 0
    times 20 db 0xCC
b102:
    lea dx, [bx-6144]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov ch, [ss:bx+di-2049]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    or word [es:bp+di+12288], 0x100
    bsf si, [ebp+28672]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [di+2], ax
    lea di, [bx+di-22529]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x0
    int 49
    dw 0x8D5
    js strict near b103 + 0
    jns strict near b103 + 0
b103:
    push word -62
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [di-12287], 23
    test [bx+di-30720], bx
    mov sp, 0xFFFE
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x238:
    o32 retf
x239:
    mov sp, 0x3FFE
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fsqrt
    fstp st0
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    fld st1
    jz strict near x240
    xchg dx, [es:bx-30721]
    movsx ecx, word [di]
x240:
    int 49
    dw 0x8C5
    jmp strict near b104 + 0
    times 8 db 0xCC
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b104:
    mov bx, [gs:word 42280]
    movzx ecx, word [es:bp-32768]
    fmul st0, st1
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xAFF0
    mov di, 0x8FFF
    mov cx, 3
    movsd
    mov sp, 0xFFFF
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x241:
    pop bp
    times 2 db 0xCC
x242:
    mov sp, 0x3FFE
    mov bx, 0xBFFF
    mov di, 0xD004
    mov cx, 2
x243:
    add ax, [bx+4]
    add ax, [bx]
    add bx, 2
    add di, 2
    dec cx
    jnz strict near x243
    or word [bx+si+20488], 18486
    int 49
    dw 0x8C5
    js strict near b105 + 0
    jns strict near b105 + 0
b105:
    ficom dword [ds:bp+di+7351]
    fnstsw ax
    and ax, 0xFDFF
    push word 0xD000
    pop ss
    mov esp, 0x625A9020
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0xFFFFFFFE
    mov sp, [fs:bp+si-29695]
    pushaw
    popaw
    cbw
    push word 0xC000
    pop es
    sbb ax, bx
    sub si, 4
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp+si+20892], ax
    mov bx, 0xCF62
    mov ds, bx
    and byte [ebx+65706], 29
    int 49
    dw 0x8C5
    mov bx, b106
    jmp bx
    times 14 db 0xCC
b106:
    fild word [si+20560]
    fild word [di-17962]
    fprem1
    fstp st1
    fstp tword [si]
    mov sp, [fs:ebp+23545]
    push esp
    pop eax
    rcl dx, 2
    mov ecx, [fs:word 31740]
x244:
    and word [ss:dword 0x10000], 3
    times 1 db 0xCC
x245:
    push bx
    pop ax
    mov ecx, 6
    ror ebx, cl
    int 49
    dw 0xC5
    jmp word far [fs:bp+di+27640]
    times 1 db 0xCC
b107:
    popad
    mov cl, 1
    shl word [gs:esp-1650020724], cl
    mov ax, 1939
    btr word [word 55773], ax
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x246:
    out dx, eax
    times 13 db 0xCC
x247:
    push word [es:dword 53830]
    pop word [word 51672]
    mov cx, 7
    rcl ax, cl
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [es:word 17116]
    int 49
    dw 0x1
    jmp strict near b108 + 0
b108:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    mov bp, [dword 6658]
    and dx, [esp-1650032674]
    mov sp, 1
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x248:
    push bp
    times 18 db 0xCC
x249:
    mov sp, 0x1022
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 53
    sahf
    or bx, [gs:bp-8567]
    sub bp, di
    push cx
    mov di, x250
    call di
    jmp strict near x251
x250:
    setle bl
    lock xadd [dword 18912], cl
    or eax, 0x40000000
    bsf ebp, eax
    ret 2
x251:
    int 49
    dw 0x40
    jmp word 0x9000:b109
b109:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 7
    btc dword [es:si+24570], esi
    fnsave [es:esi+esi*4+24434]
    frstor [gs:si-20962]
    mov di, 0x5F95
    mov cx, 27
    mov eax, 0x8FCA6D9
    rep stosd
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x252:
    mov cr0, ebx
    times 3 db 0xCC
x253:
    mov si, [si-1]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    movsx edi, word [dword 41963]
    mov esi, 0xF9D8
    fmulp st1, st0
    int 49
    dw 0x1
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0xBEBEE, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x5139A39C, 0xFFFFF, 0xF3, 0xC
    DESC 0xD3956, 0xFFFFF, 0xF2, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xD0664, 0xFFFFF, 0xF2, 0xC
    DESC 0xD678E, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0xBF959, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xCCF32, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0000, 0xFFFF, 0xF3, 0x0
    DESC 0xD0000, 0xFFFF, 0xF3, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF2, 0x0
    DESC 0xE0010, 0xFFFF, 0xF3, 0x0
    DESC 0xC8000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0031, 0xFFFF, 0xF2, 0x0
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
fttab:
    dw x9, x10
    dw x13, x14
    dw x18, x19
    dw x24, x25
    dw x26, x27
    dw x29, x30
    dw x31, x32
    dw x34, x35
    dw x38, x39
    dw x43, x44
    dw x45, x46
    dw x48, x49
    dw x51, x52
    dw x55, x56
    dw x59, x60
    dw x65, x66
    dw x67, x68
    dw x75, x76
    dw x77, x78
    dw x84, x85
    dw x89, x90
    dw x95, x96
    dw x98, x99
    dw x100, x101
    dw x102, x103
    dw x107, x108
    dw x111, x112
    dw x122, x123
    dw x127, x128
    dw x130, x131
    dw x132, x133
    dw x134, x135
    dw x138, x139
    dw x140, x141
    dw x142, x143
    dw x148, x149
    dw x152, x153
    dw x156, x157
    dw x159, x160
    dw x162, x163
    dw x168, x169
    dw x170, x171
    dw x172, x173
    dw x182, x183
    dw x184, x185
    dw x186, x187
    dw x188, x189
    dw x193, x194
    dw x198, x199
    dw x200, x201
    dw x203, x204
    dw x205, x206
    dw x213, x214
    dw x215, x216
    dw x219, x220
    dw x226, x227
    dw x228, x229
    dw x232, x233
    dw x235, x236
    dw x238, x239
    dw x241, x242
    dw x244, x245
    dw x246, x247
    dw x248, x249
    dw x252, x253
ktab:
    times 33 db 0
    dw b1
    dw 0xB000
    dw 0x9BB1
    dw 0xBFFF
    dw 9
    dw 0x40E0
    dw 0xDFF0
    times 3 db 0
    dw 0x8BAC
    dd 0xE108
    times 4039 db 0
    dw 0x8BAC
    times 1 db 0
    dw 0xA104
    times 3 db 0
    dw 0x8BBC
    dw 0xC800
    dw 0x35F
    times 3 db 0
    dw 0x37F
    dw 100
    dw 199
    times 2 db 0
    dw 8
    dd 0xC8CF710C
    dw 0xDFF0
    dw 0x4830
    dw x36
    dw 0xA000
    dw x41
    dw 0xB000
    dw 0x204B
    dw 0xDFF0
    dd 0xCA40D124
    dw b19
    dw 0x8000
    dw 0xC10C
    dd 0x3C77
    dw 0xCD72
    dw 0x1E0A
    dw 0xF000
    dw 0xE002
    dw 0xC800
    dw x57
    dw b24
    dw 0x8000
    times 2 db 0
    dw x62
    dw 0x48B7
    dw 0xC61B
    dd 0xC8DF
    dw 0xDB88
    dw b28
    dw 0x7F
    dd 0x979D
    times 2 db 0
    dw b32
    dw 0x8000
    times 2 db 0
    dw 0x1
    dw 0xCDED
    dw b34
    dw x80
    dd 0x0
    times 3 db 0
    dw 0xB000
    dw x87
    dw x91
    dw 0xEFFE
    dw 0x35F
    dw 0x37F
    dw 0xFFFF
    dd 0xD6159ABC
    dw 0xEF49
    times 2 db 0
    dw b47
    times 1 db 0
    dw 0xBCF4
    times 1 db 0
    dw x117
    times 2 db 0
    dw 0x57C3
    dw 0x2287
    dw 0xA755
    times 2 db 0
    dw 0x37E
    times 3 db 0
    dw 0x37F
    dw 0xA74B
    times 3 db 0
    dw 0x514F
    dw 0xC599
    dw 0xC000
    times 3 db 0
    dw 0x4043
    dw 0xC037
    dw b57
    dw 0x9000
    times 3 db 0
    dw 100
    dw 199
    times 3 db 0
    dw 0xBFEE
    dw 0xD68B
    dw 0xC000
    dw 0x5754
    dd 0xFEBD7EAD
    dw 0x7CFC
    dw b68
    dw 0xC7FF
    dd 0x80
    dw 0x5FD6
    dw x165
    dw b74
    times 3 db 0
    dw 0xD1BE
    dw b75
    dd 0xC00D
    dw 0xC000
    dw 0xED55
    dw 0xF00C
    dd 33
    dw b82
    dw 0x9000
    dw 33
    dw 0x1863
    dw 0x77F
    dw 0xBCD0
    dw 0x200C
    dw 100
    dw 199
    dd 0xA008
    dw 0x7F
    dw 0xC31C
    times 1 db 0
    dw 0x5FEF
    dw 0xD752
    times 2 db 0
    dw 0x5FEF
    dw 0x5F1F
    dw b90
    dd 0x968C2B2D
    dw b92
    dw 0x3AD8
    dd 0xBFE6
    dw x217
    dd 0xFEBD9CF3
    times 1 db 0
    dw 100
    dw 0x5497
    dw 0xD000
    times 2 db 0
    dw 0x37E
    times 3 db 0
    dw 0x37F
    times 3 db 0
    dw 0x6006
    times 2 db 0
    dw 0x1004
    times 1 db 0
    dd 0xF9D8
    dw b107
    dw 0x8000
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
    mov dword [NGDT + 0xC0], 65535
    mov dword [NGDT + 0xC4], 13595392
    mov dword [NGDT + 0xC8], 65535
    mov dword [NGDT + 0xCC], 13597448
    mov dword [NGDT + 0xF0], 65535
    mov dword [NGDT + 0xF4], 13606664
    mov dword [NGDT + 0xF8], 65535
    mov dword [NGDT + 0xFC], 13627648
    mov dword [NGDT + 0xD0], 0x00080000 + cg0
    mov dword [NGDT + 0xD4], 60416
    mov dword [NGDT + 0xD8], 0x00080000 + cgp
    mov dword [NGDT + 0xDC], 60418
    mov dword [NGDT + 0xE0], 0x00080000 + cgw
    mov dword [NGDT + 0xE4], 58370
    mov dword [NGDT + 0xE8], 0x00530000 + l3g
    mov dword [NGDT + 0xEC], 191488
    mov dword [NGDT + 0xA0], 65535
    mov dword [NGDT + 0xA4], 64264
    mov dword [NGDT + 0xA8], 65535
    mov dword [NGDT + 0xAC], 64265
    mov dword [NGDT + 0xB0], 65535
    mov dword [NGDT + 0xB4], 64266
    mov dword [NGDT + 0xB8], 65535
    mov dword [NGDT + 0xBC], 64267
    mov eax, cr0
    or al, 0x20
    mov cr0, eax
    mov word [0x24200], 0xFF
    mov dword [0x24202], NGDT
    lgdt [0x24200]
    mov edi, NIDT
    mov ecx, 0x90
    xor eax, eax
    rep stosd
    mov dword [NIDT + 54 * 8], 0x00080000 + h54
    mov dword [NIDT + 54 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 0 * 8], 0x00080000 + hx0
    mov dword [NIDT + 0 * 8 + 4], 0x00008E00
    mov dword [NIDT + 5 * 8], 0x00080000 + hx5
    mov dword [NIDT + 5 * 8 + 4], 0x00008E00
    mov dword [NIDT + 6 * 8], 0x00080000 + hx6
    mov dword [NIDT + 6 * 8 + 4], 0x00008E00
    mov dword [NIDT + 7 * 8], 0x00080000 + hnm
    mov dword [NIDT + 7 * 8 + 4], 0x00008E00
    mov dword [NIDT + 8 * 8], 0x00080000 + hb8
    mov dword [NIDT + 8 * 8 + 4], 0x00008E00
    mov dword [NIDT + 10 * 8], 0x00080000 + hb10
    mov dword [NIDT + 10 * 8 + 4], 0x00008E00
    mov dword [NIDT + 11 * 8], 0x00080000 + hx11
    mov dword [NIDT + 11 * 8 + 4], 0x00008E00
    mov dword [NIDT + 12 * 8], 0x00080000 + hx12
    mov dword [NIDT + 12 * 8 + 4], 0x00008E00
    mov dword [NIDT + 13 * 8], 0x00080000 + hx13
    mov dword [NIDT + 13 * 8 + 4], 0x00008E00
    mov dword [NIDT + 14 * 8], 0x00080000 + hpf
    mov dword [NIDT + 14 * 8 + 4], 0x00008E00
    mov dword [NIDT + 16 * 8], 0x00080000 + hmf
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
    mov dword [NIDT + 55 * 8], 0x00080000 + h54
    mov dword [NIDT + 55 * 8 + 4], 0x00006E00
    mov dword [NIDT + 3 * 8], 0x00080000 + h0i
    mov dword [NIDT + 3 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 4 * 8], 0x00080000 + h0i
    mov dword [NIDT + 4 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 50 * 8], 0x00080000 + h0i
    mov dword [NIDT + 50 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 51 * 8], 0x00080000 + h0i
    mov dword [NIDT + 51 * 8 + 4], 0x0000EE00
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
    mov ecx, 72
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, KPHY
    mov ecx, 1109
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0xCA48DB1B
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
x254:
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
    jb x254
    mov edi, 0xC0
x255:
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
    jb x255
    mov edi, 0xE0
x256:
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
    jb x256
    mov edi, 0xF0
x257:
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
    jb x257
    mov edi, 0x27
x258:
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
    jb x258
    mov edi, 0x28
x259:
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
    jb x259
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xC800
    push dword 0xEA44
    push dword 0xD145
    push dword 0xD839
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
