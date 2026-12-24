; p2i_rptflt3: random 32-bit and 16-bit code of level 3 whose pages keep vanishing, 3 of 3: IRETD to an outer level onto an absent page (rptflt: the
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
; h_dp: random level 3 code under demand paging (mkrand6.py ): seed 54, 110 blocks, at most 9 pages there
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
    times ((0x1000 - 41 - ($ - $$)) & 0xFFF) nop
s0:
    mov ebp, 0x147008
    mov esi, 0x149B16
    mov ebx, 0x149B16
    mov ebp, [ds:ebp+86010]
    mov ebp, [ds:esi+66795]
    movzx esi, byte [ds:esi-35604]
    push ebp
    pop edi
    mov edi, [ds:ebx+50442]
    ret
    times ((0x1000 - 21 - ($ - $$)) & 0xFFF) nop
s1:
    mov eax, 0x146CD5
    mov esi, 0x14DFF8
    mov ecx, 0x149FF8
    mov ecx, [ds:esi+69672]
    mov esi, [ds:eax+29478]
    mov esi, [ds:eax+1]
    mov edx, [ds:eax+80667]
    mov ecx, 0x15EFFC
    mov edx, [ds:eax+99838]
    ret
    times ((0x1000 - 6 - ($ - $$)) & 0xFFF) nop
s2:
    mov edi, 0x149004
    mov ecx, 0x157FF0
    mov ebp, 0x146912
    mov ecx, [ds:ecx+26150]
    movzx edx, byte [ds:edi+8]
    mov edi, 0x146912
    mov edi, [ds:ebp-18698]
    mov ecx, [ds:ebp-18363]
    mov ecx, 0x146913
    mov ebp, [ds:ecx+63]
    mov edx, [ds:ecx-128]
    add ebp, [ds:ecx+132]
    movzx edi, byte [ds:ecx+3]
    mov edx, [ds:ecx+10904]
    ret
    times ((0x1000 - 41 - ($ - $$)) & 0xFFF) nop
s3:
    mov edx, 0x15C008
    mov eax, 0x15C018
    mov edi, 0x14F004
    mov eax, [ds:eax-45080]
    movzx edx, byte [ds:edx-128]
    mov ebx, [ds:edi+132]
    mov edx, [ds:edi+1]
    mov edi, [ds:edi-28644]
    mov edx, [ds:0x15CFFC]
    push edx
    pop edi
    sub edx, [ds:0x14C887]
    imul edx, [ds:0x15B000]
    ret
    times ((0x1000 - 43 - ($ - $$)) & 0xFFF) nop
s4:
    mov edx, 0x14D020
    mov esi, 0x14CFA0
    mov ebx, 0x14CFA0
    mov esi, [ds:edx+2]
    mov esi, [ds:ebx+0]
    mov esi, [ds:ebx+0]
    mov ebp, [ds:ebx+124]
    mov esi, [ds:edx+16354]
    mov ebx, [ds:ebx+124]
    mov edx, [ds:edx+0]
    mov ebp, [ds:0x14C002]
    mov esi, [ds:0x15BFFD]
    ret
    times ((0x1000 - 23 - ($ - $$)) & 0xFFF) nop
s5:
    mov edi, 0x14DFFF
    mov edx, 0x149D00
    mov eax, 0x147000
    push edi
    pop edx
    mov edi, [ds:edi+124]
    mov ebx, 0x151FFD
    mov edx, [ds:eax+5070]
    mov ebx, [ds:ebx-8181]
    mov edx, [ds:eax+40952]
    xor edx, [ds:eax+24568]
    mov ebx, [ds:eax+35145]
    add eax, [ds:eax-128]
    mov ebx, 0x14A7E8
    mov edi, [ds:ebx+0]
    ret
lstart:
BITS 32
b0:
    push ebx
    mov ecx, [1540092]
    pop ebx
    call strict near s1 + 196608
    mov [gs:ecx-69632], ebx
    pushad
    mov esi, 1
    popad
    push esi
    call dword 0x63:x1 + 0x20000
    jmp strict near x2
x1:
    lea ecx, [eax+eax*8-10708584]
    cmp eax, esi
    sbb dx, [ds:ecx*4-3933264]
    mov ebp, 0x15D002
    sbb byte [ss:ebp+eax*8-10806304], 103
    retf 4
x2:
    mov eax, [eax+ecx*4-5347325]
    mov di, 0x5F
    mov gs, di
    call strict near s3 + 65536
    add eax, 0
    sbb [ebp+12], bl
    add esp, [esp+122913]
    enter 4, 0
    mov [ecx+74472], edi
    leave
    int 49
    dw 0x8D5
    push dword b1 + 0x0
    ret
b1:
    mov ebx, 0x15CFFE
    movsx ecx, word [ds:ecx+90891]
    cmpxchg [ebp-1404], ebp
    mov ebx, [ebx+208938]
    call strict near x3 + 0
    jmp strict near x4
x3:
    mov esi, [ss:1354869]
    and ebp, [1321195]
    ret
x4:
    int 49
    dw 0x8C5
    jmp strict near b2 + 196608
    times 17 db 0xCC
b2:
    mov ebp, 0x80
    mov ebx, 0x1474AF
    les ebx, [ss:ebp+1646510]
    mov esi, 0x14A003
    mov edi, 0xAFFF
    mov ecx, [ebx-1488054807]
    rep stosd
    call strict near s4 + -131072
    cmp esi, -70
    adc ecx, -67
    mov [gs:edi+1388286], ebp
    int 49
    dw 0x8D5
    jmp dword [ss:edi+1601337]
    times 7 db 0xCC
b3:
    fld dword [edi+1363705]
    mov [edi+1326849], ecx
    cbw
    jl short x5
    adc dx, [edi+1310457]
x5:
    mov [edi+1359618], edx
    mov dh, [edi+1392389]
    mov esi, 0x15D000
    call strict near x6 + -65536
    jmp strict near x7
x6:
    cmp dword [1429568], 439769410
    ret
x7:
    jg strict near x8
    mov di, 0xD07C
    verw word [gs:edi+1675202]
x8:
    and dword [esi+esi*8-11485192], 93
    int 49
    dw 0x8C5
    jmp dword far [esi+233538]
    times 15 db 0xCC
BITS 16
b4:
    mov dx, [esi+233544]
    xor [esi-4], al
    and byte [fs:esi+132], 109
    add di, 4
    xor ax, 16384
    setz byte [es:si+9412]
    cmp ax, dx
    lahf
    inc word [esi+32]
    call strict near x9
    jmp strict near x10
x9:
    mov dx, 0x90C2
    ret
x10:
    lea esp, [esi+86019]
    pushfw
    popfw
    push word 84
    mov dx, 0xD000
    int 49
    dw 0x8D5
    jmp word 0xA3:b5
    times 21 db 0xCC
b5:
    add esp, [gs:dword 1704010]
    push word [es:si+11298]
    mov [esi-12289], di
    btc word [esi+esi*2-2858996], 10
    mov [ds:esi*4-4288509], cx
    mov ebx, 0x140293
    a32 xlatb
    mov si, 0x9E70
    mov di, 0x4003
    mov cx, [dword 1663054]
    es rep lodsd
    xor [es:bx+di-16383], di
    xchg cx, [esi-28664]
    int 49
    dw 0x8C5
    mov di, b6
    jmp di
b6:
    mov ecx, 1
    rcl ebx, cl
    mov word [ecx+1417215], -19
    adc di, [ecx+1417223]
    lss sp, [ds:esi+245842]
    push di
    mov ax, [ss:si-6]
    add ah, bl
    and esi, [esi-20482]
    int 49
    dw 0x8C5
    jmp word far [ecx+ecx*2+1646678]
    times 5 db 0xCC
b7:
    fld tword [es:word 57335]
    mov [es:word 49156], bh
    fistp qword [es:word 61432]
    sbb cl, [ecx+ecx*2+1314821]
    fnclex
    lar cx, word [dword 1638498]
    fnclex
    fild qword [es:word 16384]
    push word 0xEF
    pop gs
    fdiv dword [es:word 8192]
    mov word [dword 1425404], 0x3
    xor dx, dx
    div word [dword 1425404]
    int 49
    dw 0x0
    jmp dword 0xAB:b8
    times 5 db 0xCC
b8:
    mov esi, 0x153F9B
    mov edi, 0x3003
    mov ecx, 100
    a32 rep movsb
    btc word [gs:si-32752], 9
    lgs bx, [dword 1638502]
    mov sp, [edi+1626115]
    mov bp, 0x37
    mov es, bp
    mov esi, 0x15AF78
    mov edi, 0x4EE2
    mov ecx, [edi+1642890]
    a32 rep movsd
    adc ax, 1
    int 49
    dw 0x8D5
    jmp word 0xA3:b9
    times 11 db 0xCC
b9:
    dec ebp
    cmp ah, dh
    push word 0xAF
    pop gs
    call strict near x11
    jmp strict near x12
x11:
    not dx
    xor ebx, 115
    cmp [dword 1421324], dx
    ret
x12:
    movsx eax, word [esi-77822]
    push word 0xFF
    pop ss
    mov sp, 0x3024
    mov esi, 0x8014C11C
    mov edi, 0x19EE2
    mov ecx, [ecx+1646704]
    a32 gs rep lodsd
    int 49
    dw 0x8D5
    push word 0x3AC6
    push word 0xAB
    push word b10
    iretw
b10:
    pushad
    mov edi, 4294967295
    popad
    mov ebx, 0x14B8EE
    a32 xlatb
    ja strict near x13
    btr word [es:bx+si+23942], 13
x13:
    mov cx, 0xA7
    mov ds, cx
    mov esp, [esi-2147197160]
    push word [ebx+16]
    push edi
    pop edi
    mov [es:bx+si+23940], di
    dec ebp
    mov di, 0x5B
    mov gs, di
    int 49
    dw 0x8D5
    jmp strict near b11 + 0
    times 15 db 0xCC
b11:
    mov si, [es:bx+si+13495]
    mov si, 0xB92E
    dec dword [es:si+7849]
    cwde
    or ah, [es:bx+di+7946]
    mov cx, 4
    ror word [es:word 55311], cl
    push word 0xB024
    pop sp
    pushad
    mov ebx, 2
    popad
    int 49
    dw 0xC5
    mov bp, b12
    jmp bp
    times ((((0x1000 - 25 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 25 - ($ - $$)) & 0xFFF) : 0) nop
b12:
    mov cx, [ebx+67682]
    mov esp, [dword 1663099]
    push sp
    pop cx
    bts word [ebx+edi*4-195162], 14
    or ch, bh
    int 50
    shrd si, bx, 6
    int 49
    dw 0xC5
    jmp dword 0x63:b13 + 0x10000
    times 7 db 0xCC
BITS 32
b13:
    jp strict near x14
x14:
    fchs
    call dword 0xA3:x15
    jmp strict near x16
BITS 16
x15:
    sub byte [es:bx+7905], -38
    mov bh, [edi+ebx*4-4109327]
    o32 retf
BITS 32
x16:
    jnp short x17
    xchg ebx, ebx
x17:
    jo short x18
    mov ecx, 0xFFFF
    mov edx, 0
    div ecx
x18:
    mov [es:edi+35876], eax
    cmp cx, di
    jle strict near x19
    sub [es:edi+3710], cx
x19:
    jz short x20
    lea ecx, [edi+edi*8+834762]
x20:
    int 49
    dw 0x8D5
b14:
    sbb ecx, ecx
    fld tword [1431229]
    mov ebx, [ds:edi+1269661]
    or [edi+1261475], bl
    fsubr dword [edi+1290141]
    lds edi, [edi+1589285]
    mov edx, 141
    bound edx, [edi+319619]
    call dword far [ds:edx*4+1703515]
    jmp strict near x22
x21:
    movzx edi, byte [edi+edx*2+81633]
    lock cmpxchg [1425406], ch
    mov edi, [1712277]
    retf
x22:
    push edi
    push esi
    call dword far [edi+299286]
    jmp strict near x24
BITS 16
x23:
    mov word [edi+61561], -30
    lahf
    or word [ds:edi*2-1365654], 28016
    mov byte [es:di+7907], 102
    o32 retf 8
BITS 32
x24:
    lgs edi, [edi+299292]
    int 49
    dw 0x8C5
    jc strict near b15 + 0
    jnc strict near b15 + 0
b15:
    cmp ebx, [fs:edi+999376675]
    stc
    mov esp, [es:edx+335612]
    lea esp, [esp+4]
    movsx ecx, word [edx+1492835]
    or [es:edx+edx*8+51691], ebx
    js strict near x25
    test ecx, -4096
x25:
    int 49
    dw 0x8C5
b16:
    push bx
    mov ax, [edx+1617793]
    pop si
    cmp ebp, [edx+1470327]
    push word 0x5F
    o16 pop gs
    sub [ds:edx+1453939], esi
    jge short x26
    sub si, [1503224]
x26:
    xor dl, [edi+edi*8+393084412]
    lss esp, [edi+999663568]
    pushaw
    popaw
    mov ss, word [fs:edi+edi*8+393289958]
    mov sp, 0x2024
    push dx
    mov ax, [edi+999401284]
    fist dword [edi+edi*8+393119778]
    fild dword [edi+999455551]
    adc bx, si
    int 49
    dw 0x8D5
    jmp dword 0xB3:b17
    times 8 db 0xCC
BITS 16
b17:
    and [es:di+30212], dx
    mov dword [es:di+9735], 56
    mov cx, [edi+edi*2-1299384801]
    mov si, 0xEE2
    mov esi, 0x168000
    mov edi, 0x9EE2
    mov ecx, [esi+237755]
    a32 rep stosd
    int 49
    dw 0x8C5
    jmp dword 0xBB:b18
    times 5 db 0xCC
b18:
    mov ecx, [es:si-16671]
    sub ebp, [esi-4]
    mov ebp, 0x14EFF8
    lgs esi, [ds:esi*2-1220417]
    mov di, [ss:si-2358]
    mov cx, [esi+1664911]
    mov cx, 1
    sar dword [bp+8208], cl
    movsx edx, word [ss:word 32128]
    int 49
    dw 0x8C5
    jmp strict near b19 + 0
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b19:
    mov cl, 22
    ror dword [ss:si-10552], cl
    mov bx, 0xD001
    push word 0x57
    pop gs
    inc dword [bp+si+5838]
    int 49
    dw 0x8D5
    jmp dword 0x63:b20 + 0x0
BITS 32
b20:
    add edx, -4096
    lea cx, [ebp-1361928]
    movsx eax, dl
    mov ebx, [gs:esi+1342102]
    int 49
    dw 0x8D5
    mov esi, b21 + 0x0
    jmp esi
    times 12 db 0xCC
b21:
    fild dword [ebp-1355764]
    imul ebx, [gs:1413120]
    fldpi
    fcos
    fstp st0
    cmp ax, bx
    jnz strict near x27
    sbb [1404928], dl
x27:
    fistp dword [1431744]
    sub di, 16384
    int 49
    dw 0x8D5
    push dword b22 + 0x0
    ret
b22:
    lock cmpxchg [ds:ebp+ebp*2-2703344], dl
    bswap ebx
    fld dword [es:ebp+ebp*2-4014347]
    mov si, 0x47
    mov fs, si
    mov ebp, 0x14C001
    mov esp, ebp
    push eax
    pop edi
    xchg esi, edi
    mov ss, word [ds:ebp*2-999226]
    mov sp, 0x8FF3
    push edi
    push eax
    call strict near x28 + 0
    jmp strict near x29
x28:
    mov esi, 0x157FFD
    ret 8
x29:
    mov sp, 0xCFF0
    pushfd
    popfd
    int 49
    dw 0x8D5
b23:
    mov esi, 0x15D01F
    mov edi, 0xE3CE
    mov ecx, [fs:esi+217261]
    std
    repne scasd
    cld
    add ebp, 4096
    mov ax, [esi+ebp*8-10850342]
    mov byte [fs:ebp+8190], 14
    mov ebx, 0x36CF
    int 49
    dw 0x8D5
    jmp dword 0xBB:b24
    times 16 db 0xCC
BITS 16
b24:
    rol word [ebx+1476911], 1
    mov esi, 0x16B001
    mov edi, 0x14E26
    mov ecx, 0
    a32 movsd
    add ax, 2
    rcl si, 2
    int 49
    dw 0xD5
    push word 0xA3
    push word b25
    retf
    times 23 db 0xCC
b25:
    xor bx, [es:di+28854]
    mov esi, 0x152003
    mov edi, 0x17EE1
    mov ecx, [ecx+1728720]
    a32 rep stosd
    lds bp, [ecx+1728727]
    or ax, [ecx-1208267670]
    not word [edi-1208296913]
    or al, cl
    lgs edi, [esi-1209325082]
    fsub dword [es:bp+di+28201]
    int 49
    dw 0x8C5
    push word b26
    ret
    times 11 db 0xCC
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
b26:
    movzx edx, byte [es:di+16102]
    ja strict near x30
    test [ds:esi-1209526005], cx
    mov si, [ds:ebp*4-1213385143]
    bswap esi
x30:
    rcr word [ds:ebp*4-1213417914], 3
    mov si, [es:edi+ebp*4-4891393]
    push di
    int 49
    dw 0xC5
    jmp word far [edi-1207924235]
    times ((((0x1000 - 43 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 43 - ($ - $$)) & 0xFFF) : 0) nop
b27:
    cmp edx, 2
    or [ds:ebp*4-1213422010], edi
    xor word [ecx-1208239858], 30868
    mov si, [ecx-1207916038]
    mov si, [es:di-26926]
    push edi
    pop edx
    sub ax, -4096
    into
    int 49
    dw 0x8D5
    jmp dword 0x53:b28 + 0x30000
BITS 32
b28:
    xor ebx, [gs:ecx-2146078723]
    fld qword [gs:ecx-2146119687]
    push dword 0x5B
    pop fs
    btc dword [ecx-1208204887], 26
    mov edi, [edi-1208146791]
    mov eax, x31 + 0x0
    call eax
    jmp strict near x32
x31:
    cmp dword [3086792974], 742597114
    sbb eax, [ds:ebp*8-1218731010]
    ret
x32:
    lgs edi, [ecx-1207916036]
    mov [gs:ecx+69621], bl
    fninit
    int 49
    dw 0x8D5
    jmp strict near b29 + -131072
    times 16 db 0xCC
b29:
    push ecx
    mov ebx, [ecx-1208018680]
    mov si, 0x831B
    call dword [ecx-1207932414]
    jmp strict near x34
x33:
    sub [gs:ebx+67965], eax
    mov [fs:ecx+1339389], eax
    ret
x34:
    fld qword [ecx-1208170942]
    bts dword [ds:ecx+edi*4-1213585162], 9
    sub edx, [gs:ebx+edi*8-10743883]
    mov esi, 0xB7FB8906
    mov edi, 0x12EE4
    mov ecx, [edi-1208018142]
    rep lodsw
    mov al, [edi-1208307840]
    int 49
    dw 0x8D5
    push dword 0x53
    push dword b30 + 0x0
    retf
b30:
    mov eax, [edi-1208001753]
    sub di, bx
    btr dword [edi-1208342517], 30
    dec edi
    fstp dword [ebx-1208182514]
    jl short x35
    mov ebx, 0xB7FD36CE
    xlatb
x35:
    int 49
    dw 0x8D5
    jz strict near b31 + 131072
    jnz strict near b31 + 131072
    times 23 db 0xCC
b31:
    jnz short x36
    sub dh, [esi+4]
x36:
    mov esi, 0x7638
    jnp strict near x37
    mov edi, [edi+ecx*4-1208018132]
x37:
    mov cx, 7
    rcl word [3086760202], cl
    add esi, 0
    pushfd
    popfd
    mov si, dx
    mov esi, 0xB7FCE911
    mov edi, 0xBED5
    mov ecx, 2
    cmpsd
    sbb [3086703037], edx
    mov ebx, [ecx-1208162021]
    push dword 0xF7
    pop es
    int 49
    dw 0x8D5
    mov esi, b32 + 0x0
    jmp esi
    times 13 db 0xCC
b32:
    mov ebp, 0x14EF45
    push word 0x5B
    o16 pop gs
    sub bl, [ds:edi-1208219557]
    push dword 0x3AC6
    popfd
    add edx, [gs:ebp+9434]
    fld qword [ecx-1208194800]
    jno short x38
    dec edi
x38:
    fld tword [fs:1376288]
    int 49
    dw 0x8D5
    mov ecx, b33 + 0x30000
    jmp ecx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b33:
    mov si, 0xE90D
    mov esi, 0xB7FC090F
    mov edi, 0xBFBB
    mov ecx, [fs:ebp+ebp*4-5204820]
    rep movsd
    test dword [edi-1208215217], 413622076
    into
    cmp ebx, eax
    int 49
    dw 0x8D5
    jmp dword 0xA3:b34
BITS 16
b34:
    lfs ax, [esi+278756]
    lss esp, [ds:ebp*2-1210684525]
    fld qword [es:si-18739]
    mov cx, 0xEEC5
    lds si, [fs:ecx+1593937]
    bt word [dword 122318], 9
    call word [edi+315116]
    jmp strict near x40
x39:
    test [ecx+48870], edi
    ret
x40:
    cmp dl, bh
    call word [ds:ebp*8-10611547]
    jmp strict near x42
x41:
    sbb byte [bp-23878], -5
    sub cx, 4
    mov bp, 0x19DE
    ret
x42:
    mov si, [si-967]
    push word 0x5B
    pop ss
    mov esp, 0x14C001
    pushaw
    popaw
    int 49
    dw 0x8D5
    jc strict near b35 + 0
    jnc strict near b35 + 0
    times 15 db 0xCC
b35:
    mov esp, 0x17D020
    db 0x66
    enter 8, 0
    db 0x66
    leave
    mov dx, 0xB7
    mov es, dx
    o32 fnsave [ds:bp+17356]
    mov ebx, 0x146D59
    o32 frstor [di-25141]
    mov edi, 0xB7FB790A
    mov ecx, 27
    mov eax, 0x392ED6B5
    a32 rep stosd
    mov [bx+di+24773], bp
    and bx, [bx+3097]
    push ax
    push bp
    call dword far [esp+86280]
    jmp strict near x44
BITS 32
x43:
    lsl esi, word [ecx+edi*8+1076462376]
    retf 4
BITS 16
x44:
    push bx
    mov dx, [es:ebp-1209335986]
    pop cx
    test bh, bh
    int 49
    dw 0x8C5
    push dword 0xBB
    push dword b36
    o32 retf
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
b36:
    jp strict near x45
    mov [ds:bp+24480], edx
    sbb word [di], 10600
x45:
    inc edx
    mov cx, 0xF90B
    lea ax, [word 18315]
    sub ebp, 16384
    adc esi, ebx
    movsx ecx, word [ds:bp-4]
    jp strict near x46
    mov cx, 0x1
    mov dx, 0
    div cx
    imul ah
x46:
    and [ds:bp+di+9774], di
    add edx, 0
    pushfw
    popfw
    push dx
    push si
    call strict near x47
    jmp strict near x48
x47:
    rcl ax, 3
    mov si, [edi+1208604004]
    shr cl, 5
    ret 4
x48:
    int 49
    dw 0xC5
    jz strict near b37 + 0
    jnz strict near b37 + 0
b37:
    fild dword [ebp+58554]
    movzx ebx, word [di-9472]
    call dword far [edi+edi*8-2010256969]
    jmp strict near x50
BITS 32
x49:
    lea edx, [ebp+108066]
    retf
BITS 16
x50:
    fbstp  [si-17760]
    neg byte [ds:bp-24680]
    mov [ds:edx+edx*4-6976067], ax
    mov word [si-26795], 8349
    mov si, 0xE7
    mov ss, si
    mov esp, 0xC3EFDFF0
    db 0x66
    enter 8, 0
    mov [di-11209], edi
    db 0x66
    leave
    jnz strict near x51
    mov [di+4], ecx
x51:
    mov si, [dword 52339]
    lea ax, [di+24692]
    int 49
    dw 0x8D5
    jmp word [ds:edx-1052957]
    times 19 db 0xCC
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b38:
    fsub qword [di+15400]
    xor si, [ds:bp+di+9778]
    mov edi, 0x14ACB4
    cmp bp, ax
    pushad
    mov esi, 128
    popad
    int 49
    dw 0x8D5
    jmp dword 0x63:b39 + 0x20000
    times 6 db 0xCC
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b39:
    mov dword [edi-1257214], 0x8001
    xor edx, edx
    div dword [edx+ebp*2-2504198]
    mov ecx, 0x149B34
    inc ebx
    lock add dword [edi-1339146], 196902725
    rol edi, 3
    push dword [ds:ecx*2-2670698]
    push dword 0x3A06
    popfd
    sub ebp, -12
    int 49
    dw 0x8D5
    push dword b40 + 0x30000
    ret
b40:
    int 51
    setns byte [ds:ebp*4-5175800]
    movzx ebp, word [28076]
    add sp, -32752
    pushaw
    popaw
    mov sp, [356069]
    sub [ecx-1252750], esi
    int 49
    dw 0x8D5
    jc strict near b41 + -131072
    jnc strict near b41 + -131072
    times 15 db 0xCC
b41:
    fadd dword [ecx-1322366]
    mov esp, [gs:ecx+ecx*4-5088971]
    push ecx
    pop edx
    xor edi, [ecx-1265031]
    xor edi, -4096
    mov cx, [ecx-1234326]
    add esi, edx
    int 49
    dw 0x8D5
    push dword 0x3A16
    push dword 0xAB
    push dword b42
    iretd
BITS 16
b42:
    fldpi
    fsin
    fstp st0
    test [dword 139957], ax
    fstp qword [dword 122287]
    rol bp, 6
    mov cx, 800
    btc word [word 51777], cx
    mov esi, 0x1CDAE
    mov edi, 0xB7FC190D
    mov ecx, [esi+246077]
    a32 scasw
    mov cl, 3
    ror ax, cl
    db 0x66
    enter 0, 0
    mov [esi+esi*2-232283], ecx
    db 0x66
    leave
    dec byte [esi+esi*8-922404]
    mov [dword 134571], ebp
    mov bx, 0x27
    lsl bp, bx
    int 49
    dw 0x8D5
    jmp word [esi+229697]
    times 2 db 0xCC
b43:
    sbb [edi+1208306831], dx
    rcr ecx, 26
    mov esi, 0x17DAE
    mov edi, 0xB7FCF8CE
    mov ecx, 64
    a32 rep movsb
    int 49
    dw 0xD5
    push dword 0xBB
    push dword b44
    o32 retf
    times ((((0x1000 - 46 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 46 - ($ - $$)) & 0xFFF) : 0) nop
b44:
    les edi, [ds:ecx*8+347890]
    mov [es:di+19056], eax
    jnc short x52
    mov cx, 7
    rcl word [ds:esi*2-77360], cl
x52:
    mov bx, 0xD81E
    xlatb
    movzx ebx, byte [esi+25362]
    mov si, 0x6DB4
    mov di, 0x3108
    mov cx, 3
    std
    rep lodsw
    cld
    mov eax, [esi+132]
    int 49
    dw 0xD5
    push word 0x3253
    push word 0xA3
    push word b45
    iretw
b45:
    inc edx
    ror edi, 1
    and ebx, ebp
    mov [si+27487], di
    cmp ax, 27537
    mov bx, 0x8110
    xlatb
    movzx esi, word [esi+10424]
    mov si, 0xFD9E
    mov di, 0x5001
    mov cx, [dword 339704]
    rep movsw
    int 49
    dw 0x8D5
    jmp strict near b46 + 0
b46:
    mov word [word 40365], 45
    mov [si+21091], si
    mov bp, 0x0
    ror dx, 1
    sbb ax, bp
    mov ebp, [dword 28070]
    int 49
    dw 0x8D5
    mov ax, b47
    jmp ax
    times 9 db 0xCC
b47:
    mov ebp, 0x152DBC
    xor cx, 2
    call dword 0x53:x53 + 0x0
    jmp strict near x54
BITS 32
x53:
    sub esi, [es:ebp*8-11058654]
    inc esi
    sub bx, [gs:ebp+16956]
    or edi, edx
    retf
BITS 16
x54:
    lea esp, [esp-4]
    bt dword [es:bp-15807], 31
    mov byte [ds:bp+8186], 48
    int 49
    dw 0x1
    add eax, 0
    js strict near b48 + 0
    jns strict near b48 + 0
    times 21 db 0xCC
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b48:
    cdq
    ror byte [ds:bp-16398], 1
    btr ax, 9
    and cx, [fs:ebp*8-9672427]
    add sp, [ds:ebp*8-10739430]
    pushaw
    popaw
    lea bx, [bp+29249]
    add dx, [ds:bp+29250]
    mov esp, [gs:ebp+ebp*8-10828365]
    push esi
    pop edx
    db 0x66
    enter 8, 0
    db 0x66
    leave
    enter 16, 0
    leave
    push di
    push bp
    call dword far [fs:dword 1655123]
    jmp strict near x56
x55:
    push word 0x3A03
    popfw
    mov word [ds:ebp*2-2637260], 6125
    o32 retf 4
x56:
    int 49
    dw 0x8D5
    push word b49
    ret
    times 3 db 0xCC
b49:
    fadd qword [gs:ebp+29244]
    jnz strict near x57
    xchg si, [ds:bp+32753]
    inc word [bx-4]
x57:
    mov bx, 0x9FFC
    lock and [ds:bp+32754], bp
    push si
    call dword 0x63:x58 + 0x0
    jmp strict near x59
BITS 32
x58:
    neg ebp
    sbb ebp, [ds:ebp+1407851]
    retf 2
BITS 16
x59:
    mov sp, [dword 347911]
    mov edi, 0x9FFD
    int 49
    dw 0x8D5
    jmp strict near b50 + 0
b50:
    adc bx, 2
    int3
    lea esp, [esp+4]
    bt di, 0
    cmp ebx, ebp
    jno strict near x60
    mov di, [es:di-29387]
    mov bp, 0x80
x60:
    jg strict near x61
    adc di, ax
    mov ah, 231
    sahf
    and [word 48556], di
x61:
    ror word [word 25703], 1
    pushad
    mov esi, 255
    popad
    sub bx, 16384
    mov ebx, [dword 130476]
    int 49
    dw 0x8D5
    push dword 0x3A43
    push dword 0x63
    push dword b51 + 0x0
    iretd
    times 7 db 0xCC
BITS 32
b51:
    pushfd
    popfd
    push word 0x7AD3
    pop sp
    push sp
    pop di
    pushaw
    popaw
    js strict near x62
    sub byte [36269], 37
    xchg ebp, [28917]
x62:
    push dword [48558]
    mov dh, [gs:1331200]
    mov ebx, 0x15A8C5
    mov ecx, 0x15AFFC
    call dword 0xBB:x63
    jmp strict near x64
BITS 16
x63:
    mov dx, [ebx-1063356]
    mov ebp, [gs:ebx+227480]
    o32 retf
BITS 32
x64:
    cmp eax, [ecx-1294925]
    int 49
    dw 0x8D5
    jmp dword 0xB3:b52
    times 2 db 0xCC
    times ((((0x1000 - 35 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 35 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b52:
    call dword 0x53:x65 + 0x10000
    jmp strict near x66
BITS 32
x65:
    mov dword [ds:ebp*4-5232165], -58
    mov byte [ebx-1331891], 116
    and ax, 4
    mov [ecx-1393231], ebp
    retf
BITS 16
x66:
    fistp qword [ds:ebp*4-5240354]
    verw word [ebx-1063350]
    cbw
    mov si, 0x8EAE
    mov bx, 0x4DAA
    mov cx, 40
x67:
    fild word [si+4]
    fistp dword [bx]
    shl word [bx+1], 1
    add si, 8
    add bx, 4
    dec cx
    jnz strict near x67
    mov si, 0x902E
    mov bp, [gs:ecx+278883]
    int 49
    dw 0x8D4
    jmp strict near b53 + 0
    times 20 db 0xCC
b53:
    push word 0x8F
    pop fs
    call strict near x68
    jmp strict near x69
x68:
    mov di, [fs:bp-29956]
    add bp, 24
    ret
x69:
    movsx esi, word [bx+10092]
    mov fs, word [ebx-1056567]
    mov esp, [dword 339733]
    push bp
    mov si, 0x5A49
    mov di, 0xF010
    mov cx, [ebx-1031985]
    std
    rep lodsw
    cld
    mov ebx, [ecx-1304483]
    int 49
    dw 0x8D5
    jmp strict near b54 + 0
b54:
    fsqrt
    bswap ecx
    mov edi, 0x142CA5
    mov ecx, [es:di-24615]
    jnz strict near x70
    mov word [dword 121869], 24
    cmc
x70:
    sar dword [di+28929], 1
    mov di, 0xE38F
    dec bp
    sub si, 4096
    mov bp, [si+25447]
    mov word [fs:di-24334], -8
    int 49
    dw 0x8D5
    jmp strict near b55 + 0
b55:
    add edi, -4
    xchg bp, ax
    fistp qword [edi-1252345]
    add [es:si-27207], eax
    mov ax, [edi-1000926]
    mov di, [si+2]
    lfs si, [dword 368047]
    lgs ax, [dword 359862]
    call word far [dword 343482]
    jmp strict near x72
x71:
    mov dx, [dword 368062]
    retf
x72:
    mov cx, [dword 52653]
    int 49
    dw 0x8D5
    jmp strict near b56 + 0
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
b56:
    jp strict near x73
    mov bp, [dword 343488]
x73:
    push dx
    pop di
    push word 0xA7
    pop fs
    mov si, [gs:si-25182]
    cmp ax, [es:di+21078]
    mov cx, [dword 351685]
    push ecx
    pop edi
    int 49
    dw 0x8D5
    jmp word 0xA3:b57
    times 15 db 0xCC
b57:
    movzx esi, word [word 42320]
    mov cx, 0xFFFF
    mov dx, 0
    div cx
    mov si, 0xFDBB
    mov di, 0x300F
    mov cx, [dword 368072]
    std
    rep movsw
    cld
    cmp ecx, edi
    setz byte [si+12291]
    mov bx, 0xD45B
    xlatb
    lds bp, [dword 359883]
    js strict near x74
    bt word [dword 1327100], 5
    mov [dword 1335328], si
x74:
    jnc strict near x75
    not word [gs:bp+23023]
x75:
    push word 0xDFF1
    pop sp
    push sp
    pop dx
    lgs ecx, [dword 1650721]
    mov cx, [gs:bx+si-524]
    mov ax, 0xE7
    mov ss, ax
    mov esp, 0xA014
    int 49
    dw 0x1
b58:
    push sp
    pop bp
    dec word [es:bx-9275]
    push ax
    push cx
    call dword 0xAB:x76
    jmp strict near x77
x76:
    mov edi, [dword 1642535]
    push sp
    pop bp
    test [gs:bx+di+2997], bx
    o32 retf 4
x77:
    mov cx, 0x2
    mov edi, 0x146004
    mov ebx, 0x14CB35
    a32 xlatb
    push bx
    call word [dword 1667115]
    jmp strict near x79
x78:
    cwd
    movzx edx, word [es:bx+si+22301]
    and bl, [ds:ebx*8-9484714]
    mov [edi+90106], cx
    ret 2
x79:
    int 49
    dw 0x8C5
    jmp strict near b59 + 0
b59:
    push word 0xF7
    pop ss
    mov sp, 0xAFCD
    push dx
    pop si
    mov [ss:di-12342], edi
    xor [edi+2], ebp
    mov dx, 0x67
    mov gs, dx
    mov dx, [edi+25573]
    mov [es:bp+11694], esi
    int 49
    dw 0x8C5
    jmp strict near b60 + 0
    times 15 db 0xCC
b60:
    jz strict near x80
    dec word [ds:edi*2-1261576]
    lea bx, [di-16331]
    or [ss:bx-4200], bp
x80:
    jg strict near x81
    mov [edi+edi*2-2670476], si
    adc bx, 16384
    mov cx, 6
    rol dword [es:word 8381], cl
x81:
    mov bx, 0xCF
    lsl ax, bx
    mov byte [ss:bx+24320], -56
    mov cx, [edi+16449]
    jnc strict near x82
    mov bp, 0x9FD3
    mov bx, 0x528F
x82:
    rcr dx, 5
    xchg ah, [ss:di-8246]
    sub di, [es:di+3930]
    mov cx, [gs:dword 2149126192]
    fld qword [dword 1429497]
    cmp dh, [ss:word 14637]
    int 49
    dw 0x8D5
    jc strict near b61 + 0
    jnc strict near b61 + 0
    times 2 db 0xCC
b61:
    add sp, 16386
    push cx
    fld dword [dword 1429984]
    inc di
    add sp, [dword 1667122]
    lea esp, [esp-4]
    mov ebx, 0x148000
    mov ebp, 0x3FCF
    mov ecx, 40
x83:
    add [ebp+4], eax
    add eax, [ebx-4]
    add ebx, 8
    add ebp, 4
    dec ecx
    jnz strict near x83
    inc cx
    mov bx, 0x2FF8
    mov ss, word [ds:ecx+1667126]
    mov sp, 0xB008
    cmp edx, edi
    pushfd
    popfd
    mov cl, 2
    shl al, cl
    int 49
    dw 0xC5
    mov cx, b62
    jmp cx
    times 3 db 0xCC
b62:
    or bx, [dword 1323000]
    mov ax, 0x0
    fsubp st1, st0
    mov [ds:ebp*2+1281830], cl
    mov ecx, 12
    shr word [ecx+1323004], cl
    push word 756
    cmpxchg [gs:ebp-2146070639], ecx
    int 49
    dw 0x8D5
    jmp strict near b63 + 0
b63:
    mov [es:bp-20590], ch
    fnstsw ax
    and ax, 0x38FF
    call strict near x84
    jmp strict near x85
x84:
    cmp cx, ax
    lahf
    mov di, 0x28AA
    pop bx
    jmp bx
x85:
    mov si, 0xCF7C
    sbb dword [es:bp+di+14055], 927104599
    mov ebx, [dword 1658939]
    jp short x86
    mov cl, 2
    rcr word [es:di+22354], cl
x86:
    int 49
    dw 0xD5
    jmp dword 0x53:b64 + 0x20000
BITS 32
b64:
    mov dx, 0xFFFF
    mov ebx, 0x15A71A
    xlatb
    shl eax, 1
    jge strict near x87
    sbb [fs:ebp+1393740], cl
x87:
    mov [ebx-50974], ebp
    mov dword [ebx-4], -7
    enter 8, 0
    leave
    cmp [es:ebp-12407], ebp
    and ebp, [ebx+ebx*4-5676128]
    test ebp, -4
    mov [1419035], ecx
    int 49
    dw 0x8C5
    jz strict near b65 + 0
    jnz strict near b65 + 0
    times 12 db 0xCC
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b65:
    cmc
    verr word [ds:ebx*4-4009000]
    mov ebp, [ebx+248105]
    fldpi
    mov eax, 123
    bound eax, [ebx+248109]
    mov bx, 0x5B
    mov ss, bx
    mov esp, 0x177FE0
    push esi
    mov edx, [ebp+208861]
    pop edi
    sub ecx, ebx
    movsx ecx, word [ds:eax*8+1383472]
    push word 0xAF
    o16 pop es
    int 49
    dw 0x8D5
    jmp dword [eax+1667028]
b66:
    mov esi, 0x80
    push edi
    push ebp
    call dword far [eax+1650648]
    jmp strict near x89
BITS 16
x88:
    mov si, [ds:esi+1642457]
    mov word [esi+1358901], 0x8001
    xor dx, dx
    div word [fs:dword 1359873]
    sub bx, 18484
    dec cx
    o32 retf 8
BITS 32
x89:
    mov ss, word [ebp+335964]
    mov esp, 0x146003
    enter 8, 0
    leave
    xor ch, bl
    fisub word [ebp+102393]
    and byte [esi+1375284], -90
    mov [1433599], eax
    mov ebp, 0x149F88
    mov ebx, 0x14DFF0
    mov ecx, 40
x90:
    mov [ebx+1], al
    add ebp, 2
    add ebx, 4
    dec ecx
    jnz strict near x90
    int 49
    dw 0x8D4
    jmp strict near b67 + -65536
    times 16 db 0xCC
    times ((((0x1000 - 30 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 30 - ($ - $$)) & 0xFFF) : 0) nop
b67:
    mov [1380352], di
    pushad
    mov ecx, 2147483648
    popad
    lss sp, [ebp+299148]
    pop eax
    pop edx
    pop ebp
    pop ebx
    push esi
    push edi
    call dword [esi+1641628]
    jmp strict near x92
x91:
    mov eax, [ss:ecx+12280]
    test ebx, esi
    ret 8
x92:
    lea edx, [esi+esi*8+1375701]
    mov edi, [1650796]
    mov ebx, 0x15A355
    xlatb
    jz strict near x93
    mov [1404926], bh
    mov ch, [edi-65545]
x93:
    mov esi, 0x156003
    mov edi, 0x80141FFE
    mov ecx, 1
    scasw
    mov si, 0x4004
    int 49
    dw 0x8D5
    jmp strict near b68 + 0
    times 13 db 0xCC
b68:
    mov cx, [gs:2149134448]
    sub esi, 209060288
    mov ecx, 0x150D0C
    mov ebx, 0xDF97F63
    sub ebp, eax
    int 49
    dw 0x8D5
    jmp strict near b69 + 65536
b69:
    mov al, [es:ecx-2147483647]
    jnp short x94
    mov bl, [fs:ecx+47287]
x94:
    lea esp, [esp-2]
    movsx edx, word [edi+edi*8+2136974536]
    lahf
    push dword 0x4F
    pop fs
    mov ebx, 0x143A87
    xlatb
    mov esi, 0x148003
    mov edi, 0x8014C27E
    mov ecx, [esi+315503]
    rep movsd
    push eax
    push eax
    call dword [edi-2147176984]
    jmp strict near x96
x95:
    xchg edx, [ss:edi+2146138108]
    mov ecx, 0xF86DE8F1
    mov edx, 0
    div ecx
    mov dword [esi-4], 600087965
    ret 8
x96:
    int 49
    dw 0x0
b70:
    bts dword [gs:ebx+edi*4+2142041544], 24
    lea ecx, [ebx+25973]
    push word 0xC7
    o16 pop ss
    mov esp, 0x3024
    or edi, [es:esi+2147478919]
    and esi, -4
    push dword [ds:ebx*2-1325700]
    pop dword [gs:2148854986]
    mov [1351679], eax
    call strict near x97 + -196608
    jmp strict near x98
x97:
    sub ah, al
    ret
x98:
    int 49
    dw 0x8D5
    jmp dword far [ecx+307329]
    times 9 db 0xCC
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b71:
    pushaw
    popaw
    cmp si, bp
    lss esp, [esi+307315]
    mov es, word [ds:ecx*2-1060719]
    fld tword [ecx+77820]
    int 49
    dw 0x8D5
    push dword 0x3A56
    push dword 0x53
    push dword b72 + 0x10000
    iretd
    times 15 db 0xCC
b72:
    mov ecx, 0xA0E8B91D
    mov edx, 0
    div ecx
    push dword 0x34331FFC
    pop esp
    push dword [fs:ebx+1130077083]
    pop dword [esi+3]
    fld qword [ebx-14611]
    mov ebp, 0x14AFFD
    dec dword [ebx+124]
    mov edi, [esi+96645]
    test ax, 4096
    bt word [ebx+17813], 9
    fsubr qword [ebx+ecx*2-1104245310]
    mov [ds:esi*8-9404526], bx
    int 49
    dw 0x1
    push dword b73 + 0x20000
    ret
    times 15 db 0xCC
b73:
    and si, [gs:esi+2147483644]
    mov [ecx+1596776147], edx
    fst dword [ebx]
    xor [ebx+58742], eax
    mov cx, 0x2233
    mov fs, word [ebx+341508]
    mov esi, 0x14CFBC
    mov edi, 0x1CEA1
    mov ecx, 16
    cmpsd
    mov al, [es:edi-57224]
    add sp, [1650829]
    pushad
    mov ecx, 128
    popad
    jp strict near x99
    dec edi
    mov edi, [ebx-10885]
    mov [esi+16], edx
x99:
    dec word [1388542]
    or ecx, [ecx+1335280]
    int 49
    dw 0x8C5
    jmp strict near b74 + 65536
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b74:
    mov bx, [gs:ebx-2147446188]
    bswap edx
    fdivr qword [fs:esi-38159]
    mov bx, [esi]
    fistp qword [esi+57401]
    xchg eax, edx
    mov cl, [ds:esi*8-9592328]
    fisub word [esi-12226]
    mov si, 0xA7
    mov gs, si
    or edx, -4096
    add edx, ecx
    adc ebx, [esi+44885]
    int 49
    dw 0x8D5
    jmp strict near b75 + -196608
b75:
    sub ebx, [esi+44890]
    or dword [gs:ebp+64], -128
    mov edi, 0x149FF9
    jo strict near x100
    mov [ds:esi+8057], ebx
x100:
    mov [edi+132], edx
    cmp [edi+8], ebp
    mov ebx, [edi+4101]
    mov sp, [edi+315542]
    push edx
    mov ch, [es:edi-1302816]
    lea esi, [1363968]
    int 49
    dw 0x8D5
    jmp strict near b76 + 131072
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b76:
    sbb [es:ebp*2-2662686], ebx
    mov edi, [es:ebp-1276658]
    mov sp, 0xFFE
    push dword 0x3A42
    popfd
    stc
    mov [1314808], ebp
    fnsave [1388545]
    frstor [1388545]
    mov edi, 0x14EE2
    mov ecx, 27
    mov eax, 0x2
    rep stosd
    int 49
    dw 0x8D5
    jmp strict near b77 + 65536
    times 21 db 0xCC
    times ((((0x1000 - 29 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 29 - ($ - $$)) & 0xFFF) : 0) nop
b77:
    or edx, [esi+ecx*4-8323]
    mov [ds:ecx*8+1437693], edi
    push dword 0x34338003
    pop esp
    mov ebx, 0x15646B
    xlatb
    push eax
    push esi
    mov edi, x101 + 0x10000
    call edi
    jmp strict near x102
x101:
    mov edi, [ds:ebx*4-3957019]
    dec edi
    and [ds:ecx*4+1335293], ebp
    inc edi
    ret 8
x102:
    pushfd
    popfd
    or bl, ah
    add ebp, 1
    mov bp, di
    push word 0x1FFE
    pop sp
    push sp
    pop si
    int 49
    dw 0x8D5
    jmp dword far [es:ebp-1018391]
BITS 16
b78:
    verr word [gs:ebp*2-1065599]
    mov di, 0xD98D
    sub cx, -4
    mov dl, [ecx+1318778]
    movsx ecx, word [esi+1]
    mov sp, 0x4006
    push dx
    pop bx
    int 49
    dw 0x8D5
    mov bp, b79
    jmp bp
    times 15 db 0xCC
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b79:
    call word [esi+348322]
    jmp strict near x104
x103:
    mov edi, edi
    ret
x104:
    fld qword [es:esi-1302799]
    mov bp, [es:di+25938]
    sbb eax, 118
    mov byte [edi-43405], 98
    jl short x105
    push bp
    pop ax
x105:
    call strict near x106
    jmp strict near x107
x106:
    shrd bx, dx, 1
    mov [edi], dl
    ret
x107:
    fst dword [fs:edi+1648]
    mov ecx, 7
    ror si, cl
    int 49
    dw 0xC5
    jmp strict near b80 + 0
    times 8 db 0xCC
b80:
    xor [edi+3], dx
    sbb di, [ds:edi]
    mov esi, 0x143FFC
    mov edi, 0x18EE0
    mov ecx, [ecx+1659035]
    a32 repe scasd
    les di, [esi+323755]
    call dword far [esi+340146]
    jmp strict near x109
BITS 32
x108:
    mov edx, [esi+12797]
    mov edx, [ds:esi*4-3899380]
    xadd [ds:esi+esi*2-2555893], ax
    retf
BITS 16
x109:
    mov esi, 0x145011
    mov edi, 0x80146010
    mov ecx, [esi+319652]
    std
    a32 rep stosw
    cld
    sbb dx, cx
    or cl, [ds:esi*4-3984101]
    test si, 14
    int 49
    dw 0x8C5
    jmp word [esi+edi*2-2342740]
b81:
    mov [edi-2147467262], dh
    mov ecx, 1
    shr ax, cl
    jl strict near x110
    sub ecx, ebp
    mov edx, 0x157FFE
    neg word [ds:edx*8-9887728]
x110:
    adc dx, bp
    or bp, [fs:esi+edi*4-5341304]
    mov edx, [ds:esi]
    mov cl, 4
    ror di, cl
    mov bl, [gs:esi-128]
    int 49
    dw 0xC5
    push word b82
    ret
    times 22 db 0xCC
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b82:
    mov bp, 0x8000
    sbb [es:esi*2+2146152563], edi
    mov byte [esi], 64
    sbb dh, ch
    fxch st1
    push esi
    pop ebx
    mov bx, 0x5F65
    mov dx, [ebx+79029]
    lfs di, [es:esi*2+2146488476]
    int 49
    dw 0x8D5
    jmp word 0xA3:b83
b83:
    cdq
    pushfd
    popfd
    mov esi, 0x158FFF
    mov edi, 0x8014A040
    mov ecx, 64
    std
    a32 rep movsb
    cld
    adc di, bx
    mov [ds:esi*2-1435076], dx
    int 49
    dw 0x8D5
    jmp strict near b84 + 0
    times ((((0x1000 - 31 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 31 - ($ - $$)) & 0xFFF) : 0) nop
b84:
    fild word [es:dword 2148896699]
    mov di, [ds:ebx*4-3697872]
    cmpxchg [ds:ecx*8+1431536], ax
    o16 fnsave [ds:ebx*8-9304888]
    mov si, 0xA004
    o16 frstor [ecx+1376240]
    mov edi, 0x8014FFF0
    mov ecx, 27
    mov eax, 0xFFFF
    a32 rep stosd
    xor ah, [dword 1355776]
    lea esp, [ecx+875782160]
    push word 0x3247
    popfw
    int3
    int 49
    dw 0x8D5
    jmp strict near b85 + 0
    times 12 db 0xCC
b85:
    mov esi, 0x150000
    mov edi, 0x80150FFF
    mov ecx, 100
    a32 cmpsb
    jg strict near x111
    mov word [esi-44650], -29
x111:
    push ebp
    pop eax
    mov bp, [esi]
    push edx
    mov ebp, [ss:bx+si+166]
    pop edi
    adc [ecx+1437596], ah
    mov byte [ebx+37019], 117
    lea edx, [esi-31156]
    shl bp, 7
    or di, [edx+1]
    int 49
    dw 0x8C5
b86:
    jl strict near x112
    mov dx, 0xEFFD
    mov [ds:ebx+esi*8-11010053], edi
x112:
    fld qword [dword 1380384]
    mov si, [ecx+1376157]
    sub esi, 4
    cmp di, [es:ebx+2147469451]
    push si
    call word far [ds:ebx*8-9038434]
    jmp strict near x114
x113:
    inc word [ebx+62111]
    retf 2
x114:
    fninit
    int 49
    dw 0x8D5
    jmp dword 0x53:b87 + 0x10000
    times ((((0x1000 - 37 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 37 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b87:
    xor bx, [ds:ebx*2-1335129]
    jg short x115
    sub ebp, ebp
x115:
    jge short x116
    test edi, ecx
x116:
    add edx, 0
    pushfd
    popfd
    mov [ecx+ecx*4+1422844], ah
    mov [ecx+1331098], cl
    mov ecx, [ecx+1425309]
    call dword [1667274]
    jmp strict near x118
x117:
    mov ax, [1650895]
    xor ebx, 4
    pop esi
    jmp esi
x118:
    int 49
    dw 0x8C5
    jmp strict near b88 + 0
    times 20 db 0xCC
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b88:
    pushaw
    popaw
    add esi, 4096
    test al, ah
    mov si, 0x6008
    int 49
    dw 0x8C5
b89:
    mov bx, 0x9024
    xchg sp, bx
    push dword [1327104]
    pop dword [gs:1339392]
    fld1
    mov ebx, [1349236]
    cmp word [1355780], 5010
    mov ss, word [fs:1732817]
    mov esp, 0x1547FC
    pushfd
    popfd
    fldpi
    fcos
    fstp st0
    setbe dl
    call strict near x119 + -65536
    jmp strict near x120
x119:
    mov dword [fs:esp+100360], 1218044767
    ret
x120:
    int 49
    dw 0x8D5
    jmp dword far [1667287]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b90:
    mov bp, 0x5B
    mov es, bp
    xchg ax, [ss:dword 1363970]
    lea esp, [esp+8]
    mov di, 0x5B
    mov ds, di
    sub bp, dx
    lock xadd [dword 1421312], dl
    mov cx, 7
    rcr bx, cl
    int 49
    dw 0xD5
    jmp strict near b91 + 0
    times 18 db 0xCC
b91:
    mov ax, 0x6000
    pushad
    mov ebx, 61433153
    popad
    mov di, 0x97
    mov fs, di
    mov word [dword 1372162], 0xE363
    xor dx, dx
    div word [ss:esp-22530]
    inc word [esp-10243]
    not dword [dword 1355768]
    mov word [esp-10890], 27365
    cmp si, ax
    setbe byte [dword 1329136]
    inc word [ds:esp-10243]
    push dx
    pop ax
    popaw
    js short x121
    mov cx, 0x8001
    mov dx, 0
    div cx
x121:
    int 49
    dw 0x0
    jmp strict near b92 + 0
    times 5 db 0xCC
b92:
    lgs bx, [dword 1650910]
    mov word [esp+22506], 21554
    sar dl, 1
    fidiv dword [dword 1402864]
    adc [esp+12421], cx
    mov esi, 0x145FFC
    mov edi, 0x142FFC
    mov ecx, [edi+edi*2-2326290]
    a32 rep stosd
    or [edi+64], si
    jnp short x122
    sub dx, si
x122:
    adc bp, [ss:dword 1335294]
    int 49
    dw 0x8D5
    push word b93
    ret
b93:
    xchg ax, bx
    db 0x66
    enter 4, 0
    db 0x66
    leave
    mov ecx, [ecx+1650920]
    mov bp, [fs:edi+327788]
    sar dword [edi+18248], 1
    cmc
    push esp
    pop ebp
    int 49
    dw 0x8C5
    jc strict near b94 + 0
    jnc strict near b94 + 0
b94:
    fstp qword [edi+98176]
    mov ax, 0x5B
    mov ss, ax
    mov esp, 0x17A550
    pushaw
    popaw
    fild word [ds:ebp*8-9762957]
    jbe strict near x123
    add dh, bl
x123:
    call strict near x124
    jmp strict near x125
x124:
    xor byte [esi-10252], 68
    ret
x125:
    o32 fnsave [esi+esi*4-5259340]
    o32 frstor [ecx+1384355]
    mov edi, 0x159FA0
    mov ecx, 27
    mov eax, 0xFFFFFFFE
    a32 rep stosd
    sbb bx, [esp-158269]
    int 49
    dw 0x8D5
    push word 0x3207
    push word 0xB3
    push word b95
    iretw
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
b95:
    and esi, ebx
    mov cx, [ebp-63509]
    movsx ebx, word [ebp-47585]
    xor esi, [ebp+24427]
    push esp
    pop eax
    les di, [edi+233698]
    movsx ebp, word [ebp-1]
    mov [es:word 41022], dx
    mov bx, [eax+edi*2-3056976]
    mov ecx, [edi-40959]
    mov word [eax-169297], 21291
    pushaw
    popaw
    int 49
    dw 0x8C5
    jmp strict near b96 + 0
    times 22 db 0xCC
b96:
    mov esi, 0x15EBF0
    xchg esp, esi
    lea esp, [esp-2]
    adc [edi-53249], bx
    mov cx, 4
    sar dword [esi-111885], cl
    add bp, di
    mov esi, [es:word 16448]
    imul bx, [es:di+4163]
    sbb ebp, 16384
    stc
    xor dh, [ds:eax*2-1718952]
    mov dx, [ss:edi+200947]
    pop si
    int 49
    dw 0x8C5
    push word b97
    ret
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
b97:
    add esi, ebx
    push word 0x17
    pop fs
    stc
    mov ax, 0x80
    fistp word [es:di+8778]
    mov ecx, [edi+217333]
    mov [es:di-2315], bp
    call strict near x126
    jmp strict near x127
x126:
    mov cl, [edi-65536]
    ret
x127:
    movzx esi, byte [fs:eax-30802]
    mov ebx, 0xAFD0
    mov bp, [es:bx+di-12143]
    mov cx, 1
    shr word [es:di-25777], cl
    int 49
    dw 0x8C5
    jmp word 0xA3:b98
b98:
    fild word [es:bx+20592]
    sub cx, 2
    mov si, [ebx+1351726]
    mov [eax-160310], cx
    btr word [ss:edi*4-4352028], 8
    or ah, [ds:eax-98440]
    rcl bx, 2
    jnz short x128
    sbb si, di
x128:
    cmp edx, eax
    lahf
    int 49
    dw 0x8D5
    jmp strict near b99 + 0
b99:
    sbb cx, cx
    mov di, [edi+edi*2-2666245]
    lea ebx, [edi+34245]
    mov bx, [ebx+215857]
    int 49
    dw 0x8D5
    jmp dword far [gs:edi+250104]
BITS 32
b100:
    fld tword [edi-8]
    mov ebx, 0x1591A4
    xlatb
    add eax, -4096
    lea eax, [edi*2-1458188]
    push ecx
    pop esi
    lgs ecx, [eax+ebx*8-10984474]
    pop dword [ebx-37282]
    call strict near s2 + 131072
    int 49
    dw 0x0
    jmp strict near b101 + 131072
    times 16 db 0xCC
b101:
    cmp ecx, esi
    setle al
    xchg ecx, esi
    push ebp
    push edi
    call strict near x129 + 0
    jmp strict near x130
x129:
    mov edx, 0xFFFFFFFF
    sbb dword [edx+1413542], -12
    ret 8
x130:
    mov ebx, 0x171000
    mov esp, ebx
    push di
    pop dx
    fild qword [ds:1326729]
    mov ecx, [es:ebx*2-2682552]
    fistp word [fs:1478656]
    int 49
    dw 0x8D5
    js strict near b102 + 0
    jns strict near b102 + 0
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b102:
    xor dx, [esp-180236]
    mov si, 0xA7
    mov fs, si
    mov di, [ecx+102619]
    mov esi, 0x15B8B0
    mov edi, 0x13FFC
    mov ecx, [ds:ecx+336151]
    rep stosw
    call strict near s5 + -65536
    int 49
    dw 0x0
    jmp dword far [esi+227427]
BITS 16
b103:
    mov [dword 1423408], dx
    mov cx, [ecx+1659162]
    cmpxchg [gs:bx+18455], di
    lea esp, [esp-4]
    xchg ah, [es:bx+si-17197]
    int 49
    dw 0x8D5
    jmp dword 0xA3:b104
    times 2 db 0xCC
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b104:
    push cx
    mov ax, [ds:ebx+157714]
    and al, bl
    mov di, [ecx+1362336]
    lea esp, [ebx+67576]
    push esp
    pop eax
    mov esi, 0x17C000
    xchg esp, esi
    pushaw
    popaw
    movzx ebx, al
    int 49
    dw 0x8C5
    jmp word [ecx+1616057]
b105:
    or bp, [esi+ecx*2-86220]
    lds dx, [fs:eax+246079]
    mov [ecx+1378044], bp
    push word 0xD7
    pop ds
    fstp qword [gs:si-32743]
    mov di, 0xAFE2
    push word [di]
    test ah, al
    int 49
    dw 0x8C5
    jmp word 0xAB:b106
    times 2 db 0xCC
b106:
    call word [fs:esp+102693]
    jmp strict near x132
x131:
    mov word [si+27570], 16484
    ret
x132:
    cmp dx, dx
    pushfd
    popfd
    mov word [si+4], 116
    mov cx, [di+8]
    lock adc word [gs:word 38896], -110
    mov ebx, [gs:eax*2-2838444]
    pushaw
    popaw
    int 49
    dw 0x8D5
    jmp strict near b107 + 0
b107:
    push word 37
    lds cx, [es:eax+esi*4-6766074]
    mov bx, [eax]
    push word 7137
    mov dword [esi-128], 1347819722
    mov cl, [dword 1384323]
    int 49
    dw 0x8D5
    jmp word [ds:esi*2-1183382]
b108:
    fiadd dword [es:di-28578]
    and ecx, [ds:eax*2-1421280]
    or bp, [es:si-32668]
    sub di, [esi-35050]
    imul dword [esi+esi*4-5685112]
    int 49
    dw 0x801
    jmp word 0xB3:b109
b109:
    lgs cx, [fs:esi+237900]
    not di
    adc ax, 4096
    lds dx, [dword 1667376]
    inc byte [esi-1]
    fbstp  [esi-1]
    mov [esi+4], dx
    sbb si, di
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x156B7F, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0x13D252, 0xFFFFF, 0xF3, 0xC
    DESC 0x13E11F, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xBCA498EE, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0x2A1B11C3, 0xFFFFF, 0xF3, 0xC
    DESC 0x156F66, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x144CD8, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x4818B6F2, 0xFFFFF, 0xF2, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x170000, 0xFFFF, 0xF2, 0x0
    DESC 0x140000, 0xFFFF, 0xF3, 0x0
    DESC 0x150000, 0xFFFF, 0xF3, 0x0
    DESC 0x16FF00, 0xFFFF, 0xF2, 0x0
    DESC 0x170010, 0xFFFF, 0xF2, 0x0
    DESC 0x148000, 0xFFFF, 0xF3, 0x0
    DESC 0x140031, 0xFFFF, 0xF2, 0x0
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
ktab:
    times 33 db 0
    dd 0xFFFFA00C
    times 3 db 0
    dd 0x80000000
    times 2 db 0
    dd 0x58CB4A4B
    dw 0xCF
    dd 64
    dd b3 + 0x30000
    times 2 db 0
    dw 0x9F
    times 2 db 0
    dd b4
    dw 0xAB
    dw 0x7F2A
    dd 0x1
    dw 100
    times 2 db 0
    dw 0x9FFC
    dw 0xE7
    times 3 db 0
    dw b7
    dw 0xB3
    dw 0x77F
    times 3 db 0
    dw 0x7F
    dw 0xF7F
    dw 0x4007
    dw 0x3F
    dw 0x7FFC
    dd 33
    dd 16
    dd 0x173024
    times 3 db 0
    dd 0x17E00C
    times 1 db 0
    dd 0x152004
    dw 0x57
    times 1 db 0
    dd 100
    dd 199
    dd x21 + 0x30000
    dw 0x53
    dd 0x156F86
    times 3 db 0
    dd x23
    dw 0xAB
    dd 0xC48478DE
    dw 0x37
    dd 0x17B00C
    times 2 db 0
    dd 0x145FFC
    dw 0x5B
    dw 0xD7
    dw 0x2024
    times 1 db 0
    dw 0x57F0
    dd 7
    dd 0xD936
    dw 0x5F
    dw 0x5000
    times 1 db 0
    dw 0xE7
    dw 0x8FF3
    dd 7
    dd 0
    times 3 db 0
    dw 0xB1
    dw 0xB7
    dd 0xFFFFFFFF
    dw 0xAF
    dw 0x2EE1
    times 3 db 0
    dw b27
    dw 0xBB
    times 2 db 0
    dw 0xD912
    dd 0x148008
    dw 0x77
    dd x33 + 0x20000
    dd 7
    times 1 db 0
    dd 0x144008
    dd 0x144FF8
    dd 9
    dw 0xC055
    dw 0x5B
    times 2 db 0
    dd 0x95A91FD0
    dw 0xF7
    times 1 db 0
    dw 0xC3B2
    dw 0x2F
    times 3 db 0
    dw x39
    dw x41
    times 3 db 0
    dd x43 + 0x30000
    dw 0x53
    dw 0x1F
    dw 0x1F4A
    times 1 db 0
    dd x49 + 0x10000
    dw 0x63
    dw b38
    dw 0xD010
    dd 0xC3EFB010
    dd 0
    dw b43
    times 1 db 0
    dd 0x145040
    dw 0xEF
    dw 8
    dw 0x8FE4
    times 1 db 0
    dd 0xC3EFC014
    dd x55
    dw 0xBB
    dw 0xBFF0
    dw 0xFF
    dd 0x1478F4
    dw 0x87
    dw 0x759E
    dw 0xF
    dd 0xC3EF6FF1
    dw 1
    times 3730 db 0
    dw 0xB59E
    dw 0xCDAB
    dw 0x3F
    times 3 db 0
    dw 0xCB9E
    dw 0xEF
    dw x71
    dw 0xA3
    dw 0xCDAE
    dw 0xE10
    times 3 db 0
    dw 0x8DB6
    times 1 db 0
    dw 7
    times 1 db 0
    dw 0x960F
    dw 0x47
    dd 0x14CFF0
    dw 0x27
    dd 0x9FF0
    dw x78
    times 3 db 0
    dw 0x7363
    dw 0x5002
    times 3 db 0
    dw 0xFF
    dw 0xB008
    dd 0xB002
    times 1 db 0
    dw 0xB7
    times 1 db 0
    dd 0x144FFF
    dd 100
    dd 199
    dd b66 + 0x30000
    dd x88
    dw 0xB3
    dw 0x3CC
    dw 0x5B
    times 1 db 0
    dd 0x146003
    times 2 db 0
    dw 0x9010
    dw 0xCF
    dd x91 + 0x10000
    dd 0x152011
    dw 0xBFFC
    dd 4
    dd x95 + 0x30000
    times 3 db 0
    dd b71 + 0x20000
    dw 0x53
    dd 0x34335004
    dw 0xC7
    dw 0x37
    dw 0x5B
    dw 0x6002
    dw 0x1008
    dd 0x15D98D
    dd b78
    dw 0xAB
    dw 0xE7
    times 3 db 0
    dw x103
    dd 33
    times 1 db 0
    dw 0xFEE2
    dw 0xBF
    times 3 db 0
    dd x108 + 0x20000
    dw 0x53
    times 1 db 0
    dd 9
    dw b81
    times 3 db 0
    dw 0x0
    dw 0x5F
    times 2 db 0
    dw 0x5EE5
    dw x113
    dw 0xBB
    dd x117 + 0x20000
    times 1 db 0
    dw 0x8001
    dw 0x5B
    dd 0x1547FC
    dd b90
    dw 0xAB
    times 1 db 0
    dw 0x80
    dw 0x97
    dd 33
    times 2 db 0
    dd 0x7FFD
    dw 0x4A5
    dw 0xFFFF
    dw 0x3F
    dw 0xCFFE
    dd 0x157482
    dw 0x6004
    dw 0x5FF8
    dd b100 + 0x0
    dw 0x63
    dd 0x148FFC
    dw 0xCF
    dd 0x144FF8
    times 3 db 0
    dd 33
    dd b103
    dw 0xBB
    times 1 db 0
    dw 0xA864
    times 1 db 0
    dw b105
    dw 0xAFA0
    dw 0x5B
    dw x131
    times 1 db 0
    dw 0x2689
    dw 0xA7
    dw b108
    dw 0x8000
    dw 0xA7
    dw 0xCFF8
    dw 0xA7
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
    mov dword [NIDT + 3 * 8], 0x530000 + ((l3h - $$ + 0x10000) & 0xFFFF)
    mov dword [NIDT + 3 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x10000) & 0xFFFF0000)
    mov dword [NIDT + 4 * 8], 0x530000 + ((l3i - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 4 * 8 + 4], 0x0000EE00 + ((l3i - $$ + 0x0) & 0xFFFF0000)
    mov dword [NIDT + 50 * 8], 0x530000 + ((l3h - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 50 * 8 + 4], 0x0000EF00 + ((l3h - $$ + 0x20000) & 0xFFFF0000)
    mov dword [NIDT + 51 * 8], 0x530000 + ((l3i - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 51 * 8 + 4], 0x0000EE00 + ((l3i - $$ + 0x0) & 0xFFFF0000)
    mov dword [NIDT + 52 * 8], 0x530000 + ((l3i - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 52 * 8 + 4], 0x0000EE00 + ((l3i - $$ + 0x20000) & 0xFFFF0000)
    mov dword [NIDT + 53 * 8], 0xA30000 + ((l3w - $$ + 0x0) & 0xFFFF)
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
    mov ecx, 1101
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x3B4A4EFA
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
x133:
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
    jb x133
    mov edi, 0x140
x134:
    mov eax, edi
    sub eax, 0x140
    and eax, 0x3
    shl eax, 12
    add eax, 0x40007
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x161
    jb x134
    mov edi, 0x16F
x135:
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
    jb x135
    mov edi, 0x170
x136:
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
    jb x136
    mov edi, 0x190
x137:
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
    jb x137
    mov edi, 0x27
x138:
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
    jb x138
    mov edi, 0x28
x139:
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
    jb x139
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
