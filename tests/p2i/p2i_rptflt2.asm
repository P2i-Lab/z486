; p2i_rptflt2: random 32-bit and 16-bit code of level 3 whose pages keep vanishing, 2 of 3: IRETD to an outer level onto an absent page (rptflt: the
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
; h_dp: random level 3 code under demand paging (mkrand6.py ): seed 12, 110 blocks, at most 16 pages there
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
l3i: push eax                        ; (nothing that uses ESP as an address: the stack may be a 16-bit one)
    push dword 0x12345678
    pop eax
    pop eax
    iretd
h0i: iretd                           ; level 0's, for V86 code
BITS 16
l3w: iretw                           ; of INT 53, through a 16-bit gate
BITS 32
    times ((0x1000 - 18 - ($ - $$)) & 0xFFF) nop
s0:
    mov edx, 0x15CFF8
    mov edi, 0x14E000
    mov eax, 0x15CFF8
    add edx, [ds:edx-40956]
    mov edi, [ds:edi+61472]
    mov eax, [ds:eax-110592]
    mov eax, [ds:0x14CFF8]
    mov ebp, [ds:0x14DFFD]
    mov eax, [ds:0x151FFD]
    mov edi, [ds:0x150008]
    sub edx, [ds:0x155FFC]
    mov edx, [ds:0x15B347]
    mov eax, 0x151C5C
    imul ebp, [ds:eax+124]
    ret
    times ((0x1000 - 54 - ($ - $$)) & 0xFFF) nop
s1:
    mov ecx, 0x14BE03
    mov edx, 0x14A000
    mov esi, 0x14A000
    sub edx, [ds:edx+29403]
    mov eax, [ds:esi-128]
    push ecx
    pop esi
    mov esi, [ds:ecx+59885]
    mov edx, [ds:ecx+11633]
    mov esi, [ds:ecx+8]
    push esi
    pop edx
    mov esi, [ds:ecx+68400]
    mov edx, 0x14FFFD
    movzx esi, byte [ds:edx-16894]
    mov edx, [ds:ecx+12829]
    ret
    times ((0x1000 - 53 - ($ - $$)) & 0xFFF) nop
s2:
    mov ebx, 0x14D392
    mov eax, 0x14D40E
    mov ebp, 0x154FF0
    sub eax, [ds:eax+31714]
    push eax
    pop edi
    mov ebx, [ds:ebx+56426]
    movzx ebx, byte [ds:ebp+1]
    push edi
    pop ebp
    ret
    times ((0x1000 - 22 - ($ - $$)) & 0xFFF) nop
s3:
    mov edi, 0x143008
    mov ebx, 0x143010
    mov eax, 0x143010
    mov ebx, [ds:ebx+64]
    mov ecx, 0x15DDBB
    mov ebx, [ds:eax+63164]
    mov ebx, 0x14B004
    mov ecx, 0x15A001
    mov edi, [ds:ebx-36412]
    add eax, [ds:eax+73144]
    imul ebx, [ds:ebx-8195]
    mov eax, 0x14EFFD
    ret
    times ((0x1000 - 24 - ($ - $$)) & 0xFFF) nop
s4:
    mov edx, 0x145FF0
    mov ecx, 0x14B401
    mov eax, 0x14B3FD
    push edx
    pop eax
    mov edx, [ds:edx+14336]
    sub ecx, [ds:ecx+8]
    mov ecx, [ds:0x14C020]
    sub eax, [ds:0x155002]
    mov ecx, [ds:0x1487F0]
    mov ecx, [ds:0x14132B]
    ret
    times ((0x1000 - 55 - ($ - $$)) & 0xFFF) nop
s5:
    mov esi, 0x150FFF
    mov edx, 0x15844B
    mov ebx, 0x15DFF8
    movzx esi, byte [ds:edx-99261]
    push ebp
    pop ebp
    mov edx, [ds:ebx+0]
    mov edx, [ds:ebx-128]
    movzx esi, byte [ds:ebx+8]
    sub edx, [ds:ebx-128]
    mov ebp, 0x142020
    mov ebp, [ds:ebx-12248]
    mov esi, [ds:ebx-77812]
    mov edx, [ds:ebx+0]
    ret
lstart:
BITS 32
b0:
    mov bx, bp
    mov es, word [1663009]
    fld dword [1421311]
    sub al, dh
    mov esi, 0x152FF0
    mov edi, 0x1000
    mov ecx, 4
    rep lodsd
    setge ah
    push ebp
    push ebx
    call strict near x1 + 0
    jmp strict near x2
x1:
    lea edi, [edi+1392672]
    mov edx, [es:ecx+40953]
    ret 8
x2:
    not dword [es:edi+edi*8-12566192]
    lfs ecx, [esi+249894]
    int 49
    dw 0x8D5
    jmp dword [esi+266284]
    times 22 db 0xCC
b1:
    bt dword [edi-45087], 11
    mov es, word [ds:esi*4-3899344]
    mov word [edi+esi*8-11116568], -24
    mov ebp, 0x176A3E
    xchg esp, ebp
    push dword 417892065
    mov ebx, 0x15A965
    xlatb
    test [1396892], edi
    mov esi, 0x14C003
    mov edi, 0x141626
    mov ecx, 33
    rep lodsd
    xor [fs:ecx+36863], eax
    int 49
    dw 0x8C5
    jmp strict near b2 + -65536
    times 3 db 0xCC
b2:
    mov dword [ebp-172033], 1067448430
    sbb word [gs:ebp*4-4784130], -102
    call strict near s2 + 0
    fistp qword [esi-12415]
    call strict near s3 + 0
    push word 54
    add esi, 0
    sbb esi, edi
    or dh, [ecx+124]
    mov esi, [ecx+ecx*4-5668869]
    int 49
    dw 0x8C5
    jmp dword 0xBB:b3
BITS 16
b3:
    fild word [eax-7841]
    fild word [fs:word 40960]
    cmp [ecx-94209], cx
    add bp, di
    mov ecx, [eax+2]
    mov si, [eax+3]
    mov ax, [gs:eax+282677]
    int 49
    dw 0x8D5
    jmp strict near b4 + 0
    times 3 db 0xCC
b4:
    movzx edx, byte [eax-8188]
    push esp
    pop ebx
    btc word [eax+12], 12
    mov ecx, [fs:bx-14903]
    push word 0x32C2
    popfw
    lock adc [eax-20477], bp
    cmp esi, [eax+68979]
    jnz strict near x3
    mov ax, [ebx-170492]
x3:
    int 49
    dw 0x8D5
    jmp word 0xAB:b5
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b5:
    jno strict near x4
    xor byte [dword 1339391], 10
    add ax, -4
x4:
    mov word [fs:word 53248], 0x3
    xor dx, dx
    div word [ebx+ebx*8-12381176]
    mov word [gs:ebx-198343], 44
    or di, -95
    fist dword [fs:bx+27338]
    mov cl, [gs:ebx-210752]
    int 49
    dw 0x8C5
    jmp strict near b6 + 0
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b6:
    mov si, [ds:ebx+ebx*2-2956916]
    mov [ds:ebx*8-10912194], si
    mov ebx, 0x156020
    dec si
    mov cx, [fs:bx+si+11833]
    mov dl, [ds:ebx*8-9855815]
    mov dx, [dword 1654838]
    mov [fs:bx-20512], bh
    jno strict near x5
    mov di, 0x6028
x5:
    mov ax, 0xCFFE
    sbb [ebx-30787], bp
    int 49
    dw 0x8D5
    jmp dword 0xBB:b7
b7:
    cmp byte [ebx+124], 68
    add bp, -66
    mov ebp, 0x176002
    mov esp, ebp
    push dx
    pop si
    mov si, [ebx+237593]
    mov bx, [fs:word 24620]
    mov al, [fs:bp+si-2035]
    test si, 1
    int 49
    dw 0x8C5
    jmp dword 0xB3:b8
    times 4 db 0xCC
b8:
    cmc
    mov si, [ss:ebp+ebp*4-6311946]
    sbb eax, ebp
    mov [fs:word 57344], ch
    fild dword [ebp-126946]
    and edx, [fs:bp+22510]
    xor [dword 1363966], bp
    int 49
    dw 0x8C5
    jmp dword 0xAB:b9
b9:
    lea bx, [ebp*8-10883092]
    lss esp, [esp+114745]
    push dx
    pop cx
    fmul st0, st1
    stc
    push bx
    mov ax, [ebp+16378]
    int 49
    dw 0x8C5
b10:
    push dword [dword 1423839]
    pop dword [gs:dword 1351416]
    lea bx, [bx+16387]
    sbb ax, [fs:bp-12291]
    adc byte [ebp-192514], 51
    imul edx, [ebp-196384]
    add ebp, 0
    jl strict near x6
    sub di, 2
    lock adc dword [ebp-143358], 1991890807
x6:
    mov [fs:bx-24573], cx
    adc ecx, [ebp-164799]
    mov esi, 0x157004
    mov edi, 0x14A9C2
    mov ecx, 2
    std
    a32 rep lodsd
    cld
    inc byte [esp-233470]
    int 49
    dw 0x8D5
    push word 0xA3
    push word b11
    retf
b11:
    int 53
    fld dword [esi+3]
    mov [fs:si-4060], bx
    mov ch, [ebp-192515]
    mov [ds:edi*8-9479242], bh
    mov fs, word [ss:ebp+esi*2-2695097]
    mov cl, [edi+2]
    fldpi
    fsqrt
    fstp st0
    int 49
    dw 0x8D5
    mov bp, b12
    jmp bp
b12:
    mov ax, [edi+17094]
    xchg dx, [esi-50746]
    lea bx, [dword 1376252]
    or si, [fs:bx+12300]
    fld tword [edi-31170]
    mov esi, 0x154000
    mov edi, 0x154FF0
    mov ecx, 7
    a32 rep movsd
    int 49
    dw 0x8C5
    push dword 0xAB
    push dword b13
    o32 retf
b13:
    or bp, [ss:edi+esi*2-2850883]
    mov bp, 0x4F8C
    fldpi
    fsin
    fstp st0
    cdq
    mov [fs:bx+si+12260], edx
    push word [fs:di+124]
    pop word [fs:bx+si+4092]
    lds bx, [esi+262184]
    mov bx, 0x61F7
    xlatb
    mov dx, 0x1008
    push si
    push ax
    call word 0xBB:x7
    jmp strict near x8
x7:
    mov edi, 0x14D088
    sub ax, [fs:bx+si-8719]
    retf 4
x8:
    mov di, 0x0
    int 49
    dw 0x8D5
    jmp strict near b14 + 0
b14:
    mov esp, [gs:esp+114764]
    push word [ds:bp+11345]
    movsx edx, word [bx+si-16413]
    sar word [ds:edi*4-5242877], 1
    mov esp, [gs:edi+339967]
    push ebx
    inc word [bx+di+15879]
    fnstcw word [gs:edi+edi*4-5115912]
    shrd dword [fs:bx+si-4635], ebx, 4
    int 49
    dw 0xC5
    jmp strict near b15 + 0
    times 13 db 0xCC
    times ((((0x1000 - 35 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 35 - ($ - $$)) & 0xFFF) : 0) nop
b15:
    les edi, [ss:edi*4-3583991]
    and bx, -4
    lds bp, [es:edi+299022]
    push dword [fs:bx+si-25076]
    movzx ebp, word [fs:word 16544]
    mov ax, x9
    call ax
    jmp strict near x10
x9:
    cwde
    mov word [edi-24573], 20154
    ret
x10:
    push word 0xC7
    pop ss
    mov esp, 0x9F4F
    push word 0x3217
    popfw
    push dword 0x32D2
    popfd
    sar ebp, 5
    push word 0x3A43
    popfw
    pushfw
    popfw
    jnc strict near x11
    imul bx, [esi+ecx*8-53272]
    mov ax, 0xE002
    mov cx, [esi+edi*4-5214220]
x11:
    int 49
    dw 0x801
    push word 0xA3
    push word b16
    retf
b16:
    mov [edi+132], bp
    mov dx, [esi-24731]
    call dword far [es:edi+edi*4-5181423]
    jmp strict near x13
x12:
    mov dx, 0x52
    o32 retf
x13:
    mov di, 0xFFE
    mov bx, [gs:edi*2-962528]
    and bx, [fs:esi*8-11125060]
    int 49
    dw 0x8C5
    push dword 0x3AD6
    push dword 0xAB
    push dword b17
    iretd
    times 13 db 0xCC
b17:
    cmp ebp, [fs:si+8156]
    call dword 0x53:x14 + 0x10000
    jmp strict near x15
BITS 32
x14:
    mov dword [es:edi+12], 852778054
    not si
    retf
BITS 16
x15:
    fild qword [fs:di-20491]
    mov bp, 0xE020
    mov sp, bp
    pushad
    mov ecx, 255
    popad
    sub cx, cx
    o16 fnsave [dword 1376244]
    o16 frstor [es:esi-49135]
    mov edi, 0x14FFF4
    mov ecx, 27
    mov eax, 0xFF
    a32 rep stosd
    fld qword [gs:esi-85986]
    into
    enter 8, 0
    leave
    push ax
    push bx
    mov ax, x16
    call ax
    jmp strict near x17
x16:
    or ax, [fs:bp+di-8477]
    sub [fs:bp+di-8345], bx
    sbb bp, [esi-68170]
    ret 4
x17:
    xor bx, [esi-98267]
    fninit
    int 49
    dw 0x8C5
b18:
    les edi, [ds:ecx*8+1667102]
    mov dh, [ecx+1368096]
    mov cx, dx
    mov word [fs:si-1], -96
    neg edx
    xchg bx, cx
    rcr cx, 4
    mov bl, [fs:di-16346]
    imul dx, [edi-6277]
    int 49
    dw 0x801
    jmp word 0xB3:b19
b19:
    cmpxchg [edi-106468], bp
    cwde
    push word 125
    mov [fs:di+16414], esi
    mov word [fs:si+7], 12013
    test si, -4096
    fild dword [edi-77802]
    mov cx, 0x5B
    mov fs, cx
    mov si, [edi-61409]
    int 49
    dw 0x8C5
    push word b20
    ret
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b20:
    int 50
    or ebp, -4096
    mov esi, 0x142FED
    mov edi, 0x142003
    mov ecx, [edi+edi*8-10227703]
    a32 repe scasw
    test word [ds:esi*2-1257434], 13692
    sub esi, 59
    xor bx, [esi+83220]
    mov si, 0x67
    mov ds, si
    mov bx, 162
    bound bx, [esi+348097]
    sbb ebp, [esi+49057]
    sbb bh, [ds:esi*2-1257676]
    mov cx, [dword 1650735]
    int 49
    dw 0x8D5
    jmp dword 0x53:b21 + 0x0
    times 18 db 0xCC
BITS 32
b21:
    cwde
    add ebp, 4
    sbb ax, [ds:esi*8-9046856]
    xor esi, [ds:esi*4-3842460]
    lea ebx, [1334235]
    int 49
    dw 0x8C5
    push dword 0x3243
    push dword 0xBB
    push dword b22
    iretd
BITS 16
b22:
    add sp, -24603
    push word [fs:dword 1357109]
    pop word [ebx+99365]
    mov esi, 0x158000
    mov edi, 0x150008
    mov ecx, 2
    std
    a32 rep stosd
    cld
    add bp, [esi-69633]
    int 51
    mov ax, [ebx+324694]
    mul cl
    add bx, -79
    add sp, [fs:dword 1650739]
    push bp
    pop si
    cmp ebx, [ebx+74868]
    int 49
    dw 0x8D5
    jmp word [dword 1658933]
    times 8 db 0xCC
b23:
    lock or [dword 1376257], si
    mov ebx, 0x80
    mov di, 0x3D
    js strict near x18
    mov bp, [ebx+1426696]
    adc edi, [ebx+1388414]
    inc edi
x18:
    lea si, [ecx+1339394]
    imul di, [ecx+1372161]
    mov di, 0xDFFE
    xchg sp, di
    int 49
    dw 0x801
    push word 0xAB
    push word b24
    retf
    times 12 db 0xCC
b24:
    mov edx, [ecx+1667127]
    mov word [dword 1388542], 20475
    push bp
    push cx
    call word far [edx+288841]
    jmp strict near x20
x19:
    movzx ecx, word [ds:edx-59383]
    cmp di, bp
    mov [ebx+1380224], di
    mov ebx, [ebx+edx*4-4135000]
    retf 4
x20:
    xor bx, -4096
    movsx eax, word [edx-18585]
    jnz strict near x21
    mov dx, [gs:edx]
x21:
    btc word [dword 1319241], 15
    fnstsw ax
    and ax, 0x38FF
    movzx edi, word [dword 1380384]
    and ax, [dword 1347583]
    int 49
    dw 0x8C5
    mov bx, b25
    jmp bx
    times 2 db 0xCC
b25:
    btr dx, 10
    mov dword [fs:dword 1429501], -58
    push word 0x7020
    pop sp
    db 0x66
    enter 8, 0
    mov [dword 1416304], ebx
    db 0x66
    leave
    fldpi
    fcos
    fstp st0
    and ecx, 4
    mov bx, 0xEF
    mov gs, bx
    int 49
    dw 0x8C5
    jmp strict near b26 + 0
    times 15 db 0xCC
b26:
    adc ax, ax
    ror byte [ds:dword 1435726], 2
    movsx edi, word [gs:si-20484]
    mov bx, 0x5B
    mov ss, bx
    mov esp, 0x173002
    db 0x66
    enter 8, 0
    mov [ebp-205246], eax
    db 0x66
    leave
    fnsave [esp-102414]
    frstor [esp-102414]
    mov edi, 0x159FF4
    mov ecx, 27
    mov eax, 0x59
    a32 rep stosd
    mov ebx, 0x14CFE0
    mov esp, ebx
    push bp
    pop ax
    mov esi, [edi]
    sub [ds:edi*4-4354436], bx
    mov dl, [gs:ebx-1343488]
    push bx
    mov dx, [gs:bx+32766]
    int 49
    dw 0x8D5
    jmp dword 0xA3:b27
    times 20 db 0xCC
b27:
    mov [dword 1318806], bh
    mov si, x22
    call si
    jmp strict near x23
x22:
    rol ah, 1
    ret
x23:
    imul si, [gs:bx-32764]
    mov esi, 0x145E1C
    mov edi, 0x15E001
    mov ecx, [ds:esi*2-1018869]
    a32 repne scasd
    shld edx, ebp, 1
    int 49
    dw 0xC5
    jmp word far [dword 1658951]
    times 23 db 0xCC
b28:
    mov edx, [esi+92628]
    fld qword [gs:word 42640]
    movsx ebp, word [gs:bx+si+8676]
    mov cx, 0xFFFE
    sbb ebp, [es:esi+ebx*8-10911476]
    push edi
    pop ecx
    pushfw
    popfw
    mov ebp, 0x15DFFE
    int 49
    dw 0x8D5
    jmp strict near b29 + 0
    times 1 db 0xCC
b29:
    imul word [ss:esp+61470]
    mov dx, [gs:bx-32704]
    lfs dx, [ebp+208973]
    mov esi, 0x14CFFC
    mov edi, 0x15D01E
    mov ecx, 16
    std
    a32 rep lodsd
    cld
    push word [esi+esi*4-5476013]
    lgs ebx, [ds:edi*4-4067369]
    mov edi, [fs:word 46595]
    int 49
    dw 0x801
    jmp dword far [ss:ebx+1650775]
    times 15 db 0xCC
BITS 32
b30:
    mov esi, 0x14DF7E
    mov edi, 0x141FFC
    mov ecx, 64
    repne scasd
    btc dword [esi-36738], 14
    mov word [esi+64], 15544
    sbb ebx, [ebx+1368068]
    mov edi, [ds:ebp*2-1224609]
    cmp dx, 2
    inc byte [esi+130]
    lfs edi, [ds:ebp*4-4091801]
    mov ebp, [1359869]
    int 49
    dw 0x8D5
    jz strict near b31 + 65536
    jnz strict near b31 + 65536
    times 15 db 0xCC
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b31:
    push dword 0x3A42
    popfd
    mov word [esi+esi*8-10943471], -93
    shr dword [esp+25418], 1
    adc dl, [edi-24569]
    mov ebx, [es:esi-53121]
    int 49
    dw 0x8D5
b32:
    mov esp, 0x174FFE
    push dword 14312481
    cmp ax, [edi-57336]
    mov cx, 1
    sar edx, cl
    int 53
    dec edi
    mov edx, [ds:edi*4-3821431]
    push word 0xEF
    o16 pop ss
    mov esp, 0xCFE0
    push edx
    mov esi, [es:esi+49701]
    and ch, dl
    mov di, 639
    bt word [edx+124], di
    int 49
    dw 0x1
    jmp dword [1642601]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b33:
    push word 0x5B
    o16 pop ss
    mov esp, 0x14E605
    push ax
    mov cx, [edx+edx*2-2648549]
    pop bp
    mov eax, [edi+60704]
    sbb ecx, eax
    or byte [ds:edx*2-1343464], 106
    mov ebx, 0xFFFF
    mov edx, 3657
    bts dword [edx+1342522], edx
    mov ecx, [ds:edx*8+1613349]
    mov ebp, 0x14CFF8
    sub edi, 60
    add edi, 1
    int 49
    dw 0x8D5
    jmp dword 0xAB:b34
    times 22 db 0xCC
BITS 16
b34:
    xor [gs:di-16967], dl
    lss esp, [edi+347695]
    inc cx
    lss sp, [ecx+274562]
    mov [gs:bx+di+9121], bp
    jno short x24
    and word [edx+1348022], 3135
x24:
    mov edx, 0xC008
    fild qword [gs:bx+11236]
    mov word [edi+3], 10631
    int 49
    dw 0x8C5
    mov ax, b35
    jmp ax
b35:
    faddp st1, st0
    mov ecx, [ss:bx+di+23993]
    rol dword [ss:bx+28681], 3
    mov cx, 0xEF
    mov es, cx
    lea esp, [esp+2]
    mov di, [gs:di+27771]
    mov ax, 0x8FFC
    cmp dh, [ds:edx+ebx*2+1249266]
    fldpi
    fcos
    fstp st0
    call strict near x25
    jmp strict near x26
x25:
    bt word [ss:bx-12279], 3
    add ax, 4
    ret
x26:
    mov eax, [ebx+1593476]
    cmp bx, ax
    int 49
    dw 0x8D5
    mov di, b36
    jmp di
    times 21 db 0xCC
b36:
    cmp bp, bp
    popaw
    mov esi, [dword 1659015]
    lea esp, [esp-2]
    fnclex
    mov cl, 5
    rcr dword [es:esi+16393], cl
    mov cl, 6
    shr ebx, cl
    mov edx, 0x14A824
    xchg ebp, [es:si-20479]
    jc strict near x27
    inc di
    bswap eax
    bts di, 11
x27:
    mov [ss:si-9820], eax
    int 49
    dw 0x1
    jmp strict near b37 + 0
b37:
    add sp, [ds:esi*2+1593490]
    push word [es:si-26575]
    pop word [gs:si+2081]
    mov ax, [esi+1630356]
    stc
    mov si, [es:si+21995]
    push word [es:word 10400]
    pop word [ss:word 45056]
    mov ecx, 0x17B003
    mov esp, ecx
    push word [gs:word 32764]
    pop word [es:word 10276]
    push word 0x3A93
    popfw
    mov word [es:word 20705], 28113
    int 49
    dw 0x8D5
    jmp dword 0xBB:b38
    times 7 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b38:
    mov [gs:word 24569], si
    mov [ecx-147460], bp
    test [es:word 16763], bl
    mov cx, [fs:dword 1650837]
    int 49
    dw 0x8C5
    jmp strict near b39 + 0
b39:
    fild word [gs:word 38945]
    mov cx, [es:ecx-1474556]
    push ebx
    mov ecx, [dword 1421311]
    pop edi
    sub dx, -4
    push bp
    mov dx, [edx+67545]
    pop ax
    mov dx, [ss:word 24574]
    int 49
    dw 0x8D5
    jmp word far [dword 1650839]
    times 6 db 0xCC
b40:
    sbb si, [dword 1404927]
    push si
    cmp [es:word 24580], ax
    fild dword [ss:word 57344]
    mov ebx, 0x154100
    mov esi, 0x142FF0
    mov ecx, 40
x28:
    add eax, [ebx+8]
    fild dword [ebx-4]
    fistp dword [esi-4]
    add ebx, 2
    add esi, 2
    dec ecx
    jnz strict near x28
    add edx, 0
    sbb cx, cx
    mov bp, [es:bx+28336]
    mov [gs:si+4029], dl
    int 49
    dw 0x8D5
    js strict near b41 + 0
    jns strict near b41 + 0
    times 17 db 0xCC
b41:
    mov si, [gs:bx-8499]
    mov [es:bx-32768], si
    mov bp, [es:bx+28336]
    fistp dword [es:bx-24737]
    mov [es:bx-32768], di
    setnz byte [gs:bx+3755]
    call strict near x29
    jmp strict near x30
x29:
    sub ah, [ebx+ebx*2-2813422]
    sub ebp, 16384
    mov di, 0xF7F0
    adc bl, [ebx+16]
    ret
x30:
    cmp cx, 12255
    push word 0xD7
    pop fs
    int 49
    dw 0x8D5
    push word b42
    ret
    times 21 db 0xCC
b42:
    imul edi, [ds:dword 1384440]
    bt word [fs:word 57345], 9
    sbb ecx, 88
    and [es:word 4096], bh
    mov dword [fs:word 36864], 1128409326
    mov esi, [ss:word 61432]
    mov ecx, 3
    sar dword [ecx+1370306], cl
    lgs dx, [ecx+1650840]
    xor dx, bp
    pop word [es:word 23408]
    int 49
    dw 0x8C5
    jmp word 0xA3:b43
    times 22 db 0xCC
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b43:
    sbb bp, [es:word 47923]
    mov edx, [ecx+1650845]
    mov cl, 1
    shl word [edx+1345051], cl
    push word 0x7F
    pop gs
    mov ss, word [edx+edx*4+1527965]
    mov sp, 0xD006
    push dword [es:edx-20478]
    pop dword [ss:word 59376]
    mov ecx, 1
    ror byte [fs:word 28704], cl
    int 49
    dw 0x8C5
    jmp strict near b44 + 0
b44:
    push bx
    pop ax
    add sp, [ecx+1642666]
    push bx
    mov cx, [es:word 53249]
    pop dx
    movsx esi, dl
    mov bx, 0x8F
    mov fs, bx
    mov bp, 0xA020
    lea edi, [bp+4066]
    push word 0x3020
    pop sp
    or di, -4
    mov ax, 0xA020
    xor ax, 1
    int 49
    dw 0x8C5
    jmp word 0xAB:b45
b45:
    jc short x31
    mov [edi+1363970], bx
x31:
    mov ax, 0xA020
    push word 0x6F
    pop gs
    mov [fs:bp+di-28713], ecx
    cwde
    int 49
    dw 0x8C5
    jmp word 0xA3:b46
    times 19 db 0xCC
    times ((((0x1000 - 25 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 25 - ($ - $$)) & 0xFFF) : 0) nop
b46:
    call word [eax+1675405]
    jmp strict near x33
x32:
    add si, [ss:bx-14279]
    mov [fs:bp+di-24982], dx
    sbb bl, al
    shld dword [fs:bp-12327], esi, 1
    ret
x33:
    mov cx, 0x8001
    mov dx, 0
    div cx
    push dx
    call word [edi+1593521]
    jmp strict near x35
x34:
    shr byte [edi+1302522], 6
    mov [ss:word 42491], bp
    ret 2
x35:
    db 0x66
    enter 16, 0
    mov [es:bp-4], esi
    db 0x66
    leave
    rcr di, 5
    add sp, 20460
    enter 16, 0
    mov [fs:bp+28681], ebp
    leave
    lea cx, [dword 1397264]
    cmpxchg [dword 1413118], di
    mov esp, [dword 1642675]
    lea esp, [esp+8]
    int 49
    dw 0x8D5
    jmp word far [fs:dword 344244]
b47:
    or bh, [bp+4]
    mov [gs:bp+7639], bl
    lea esi, [bp-24994]
    mov word [fs:bp+si-28651], 19722
    add sp, [dword 1659067]
    pop bp
    pop bp
    pop bp
    call word [gs:esi+327861]
    jmp strict near x37
x36:
    cmp [fs:si-16005], ecx
    ret
x37:
    fistp word [esi+1421697]
    int 49
    dw 0x8D5
    push word b48
    ret
b48:
    mov [es:word 28671], dx
    cmpxchg [ss:si+12672], edi
    add di, [es:si+29066]
    lgs bp, [esi+1651265]
    lgs di, [esi+1634885]
    inc word [es:bp+di+122]
    dec di
    xchg dl, [esi+1296555]
    int 49
    dw 0x8D5
    jmp word [esi+1651273]
    times 21 db 0xCC
b49:
    mov ax, [esi+1375644]
    sub bx, -4096
    lss esp, [esi+esi*8+1515099]
    pushaw
    popaw
    mov bx, 0x14D2
    mov [es:bx+di-17611], di
    mov sp, 0x9F04
    push si
    pop ax
    push dx
    int 49
    dw 0x8D5
    mov cx, b50
    jmp cx
b50:
    mov ebx, [esi+1626708]
    add sp, -12038
    push ebx
    pop edi
    mov [gs:esi*2+86784], cx
    mov bx, [ebx-128]
    mov esp, [esi+1634904]
    push word [gs:word 53243]
    jnp short x38
    mov eax, 0x158FFF
x38:
    mov [fs:esi+384], ax
    mov [es:bp+1063], bx
    int 49
    dw 0x8D5
    push dword 0xB3
    push dword b51
    o32 retf
    times 9 db 0xCC
b51:
    js strict near x39
    imul eax, [ds:esi*4+1304104]
    mov si, [esi+esi*4+1300363]
    mov [dword 1368072], bx
x39:
    mov word [dword 1316848], 79
    fnsave [dword 1364016]
    frstor [gs:bp+1107]
    mov di, 0x5030
    mov cx, 27
    mov eax, 0x7F
    rep stosd
    mov dx, x40
    call dx
    jmp strict near x41
x40:
    cmp ebp, edi
    pushfw
    popfw
    lea dx, [dword 1435632]
    mov di, 0xB000
    ret
x41:
    push word 0x3A96
    popfw
    lea cx, [bp+di+3091]
    jno short x42
    movzx ebp, byte [dword 1314808]
x42:
    or si, 1
    int 49
    dw 0x8C5
    jmp strict near b52 + 0
    times 3 db 0xCC
b52:
    cmpxchg [gs:dword 16413], cx
    and [gs:dword 94207], esi
    mov edx, 0x1F5E
    add ecx, eax
    push word 0x77
    pop fs
    mov esi, 0x144010
    mov edi, 0x9023
    mov ecx, 9
    std
    a32 rep movsd
    cld
    jnc strict near x43
    cmp esi, [es:di+8385]
    mov word [ds:esi*4-3874732], 74
x43:
    xor cx, ax
    pushaw
    popaw
    sub dx, si
    mov ecx, [gs:word 45049]
    int 49
    dw 0x8D5
    jmp word 0xA3:b53
    times 8 db 0xCC
b53:
    and [gs:si-4227], ch
    mov bp, [gs:esi-990997]
    mov dx, dx
    xchg dx, [gs:word 12137]
    lea esp, [esp+1]
    and edx, ecx
    int 49
    dw 0x8C5
    jmp word 0xB3:b54
    times 21 db 0xCC
b54:
    mov [es:si+17452], eax
    push word 0x8020
    pop sp
    push bx
    pop bx
    mov dword [gs:si+25206], 1639157076
    lea dx, [di-20491]
    jge short x44
    shl byte [fs:bp+16368], 1
x44:
    movsx esi, word [gs:si+20495]
    dec ax
    push bp
    push si
    call strict near x45
    jmp strict near x46
x45:
    imul bp, [gs:di+28668]
    movsx eax, word [gs:word 12284]
    ret 4
x46:
    mov [gs:di+4094], ebp
    int 49
    dw 0x801
    jmp word 0xA3:b55
    times 18 db 0xCC
b55:
    fadd dword [edi+1372157]
    dec cx
    test bp, 4096
    lgs si, [gs:edi+315612]
    add di, 1
    xchg bx, [es:di-8196]
    fstp dword [es:di-4096]
    pushad
    mov esi, 32768
    popad
    mov esi, 0x140FF4
    mov edi, 0x2246
    mov ecx, [ds:esi*8-8867518]
    a32 stosd
    mov al, [gs:word 1]
    int 49
    dw 0x8D5
    jmp word [ecx+1642723]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b56:
    lock add [fs:di-4682], esi
    mov bx, 9
    btr word [ds:edi+1387957], bx
    setc dl
    mov si, 0xB7
    mov fs, si
    int 53
    mov eax, 0x155FF8
    call word [ds:ecx*2+1642722]
    jmp strict near x48
x47:
    mov [eax+20488], edi
    movzx ebx, word [es:bx+di+3505]
    movsx edi, word [es:si+24582]
    ret
x48:
    int 49
    dw 0x1
b57:
    adc [eax+24326], cx
    lds bx, [eax+241906]
    add sp, 24552
    push bx
    mov di, [gs:ecx+249856]
    test dx, bp
    cmp ecx, 87
    pushfw
    popfw
    shld word [bx-2697], si, 4
    mov bp, 0xAFCC
    shr word [di+17784], 1
    int 49
    dw 0x8C5
    jmp word 0xB3:b58
b58:
    mov ecx, 2
    shl ah, cl
    mov word [fs:esi-1192023], 4558
    mov sp, [gs:esi+esi*2-3580216]
    push dword [es:bx+si+25841]
    pop dword [di-1]
    mov sp, [fs:ecx+332080]
    mov cx, [gs:ecx+110583]
    mov eax, [di-1]
    mov bx, 0x995
    xlatb
    int 49
    dw 0xC5
    jmp strict near b59 + 0
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b59:
    call word 0xA3:x49
    jmp strict near x50
x49:
    mov [gs:bp+20527], dx
    retf
x50:
    push word 0x2F
    pop fs
    xor eax, edx
    mov word [fs:bp+si-14323], -95
    mov dword [word 14934], 1715121134
    push word 0xD7
    pop ds
    mov si, 0x5FF8
    mov bx, 0x8004
    mov cx, 5
x51:
    inc word [bx]
    mov [bx+1], al
    add si, 4
    add bx, 4
    dec cx
    jnz strict near x51
    mov cx, 0x8001
    mov dx, 0
    div cx
    mov esp, [fs:esi-1026321]
    mov [bx+10188], ax
    mov [ds:bp+di+20540], ebp
    int 49
    dw 0x0
    push word 0xA3
    push word b60
    retf
b60:
    add ecx, 0
    rcl dl, 5
    mov dx, 0xAFC8
    mov esi, [word 24600]
    movzx ebp, word [word 25598]
    xchg ax, [bx+di-14932]
    lfs bp, [gs:dword 327925]
    push word 2
    fist dword [gs:dword 21240]
    int 49
    dw 0xD5
    jmp strict near b61 + 0
    times 1 db 0xCC
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
b61:
    movzx ebp, dl
    mov bp, 0x8018
    push edx
    pop ebx
    int 52
    call strict near x52
    jmp strict near x53
x52:
    or ecx, [es:dword 32765]
    inc word [ds:bp+8]
    ret
x53:
    int 50
    shld edi, eax, 1
    mov ax, 0x793F
    fnstsw ax
    and ax, 0x38FF
    fld dword [fs:dword 1351682]
    int 49
    dw 0x8C5
    jmp dword 0xAB:b62
    times 21 db 0xCC
b62:
    add dx, [gs:word 8189]
    mov sp, [fs:dword 1642751]
    pushfw
    popfw
    fnstsw ax
    and ax, 0x38FF
    mov di, 0xE7
    mov ss, di
    mov sp, 0x6FFC
    mov bx, 0x16B
    push sp
    pop cx
    int 49
    dw 0x8C5
    push word b63
    ret
    times 16 db 0xCC
b63:
    mov ecx, [gs:dword 352510]
    mov [bx+24211], dx
    call word far [gs:dword 352517]
    jmp strict near x55
x54:
    mov [fs:dword 1310721], bp
    bswap ecx
    retf
x55:
    mov ax, [gs:di+12055]
    sar dword [bx+di-360], 22
    inc bp
    mov bp, [gs:bp+di-16259]
    mov cl, 1
    sar dh, cl
    mov bp, 0x8FE8
    mov sp, [gs:dword 336137]
    pushad
    mov edi, 127
    popad
    sbb ecx, [ds:bp+di+28829]
    int 49
    dw 0x8D5
    jmp dword 0xBB:b64
    times 21 db 0xCC
b64:
    mov di, [bx+di-29226]
    fsub qword [gs:bx+16002]
    mov cx, 7
    rcr edx, cl
    test word [gs:dword 2029], 9304
    int 49
    dw 0x8C5
    jmp dword 0xA3:b65
b65:
    lea ax, [bx-29059]
    mov dword [dword 365], -32
    mov di, [bx]
    mov si, 0x87F0
    push sp
    pop ax
    movsx ebx, word [dword 36840]
    mov si, 0x87EF
    mov dh, [word 9982]
    fldz
    pushad
    popad
    sub [ds:bp-1917], bh
    int 49
    dw 0x8D5
    push word b66
    ret
b66:
    imul cx
    mov si, x56
    call si
    jmp strict near x57
x56:
    sub edi, 4
    ret
x57:
    push word 108
    mov sp, 0x8FFC
    push si
    mov bp, [bp+18]
    pop bp
    mov ah, 164
    sahf
    setnc byte [word 4096]
    push word 0x87
    pop fs
    mov cx, 0xFFFE
    int 49
    dw 0x8D5
    jmp strict near b67 + 0
    times 1 db 0xCC
b67:
    or di, 16384
    mov di, [es:dword 12280]
    inc word [fs:dword 4294963201]
    mul word [word 57343]
    bswap ecx
    lea edx, [word 5]
    mov [es:word 4128], dl
    int 49
    dw 0x801
    jmp strict near b68 + 0
b68:
    push word 52
    dec dx
    push di
    mov bp, [ss:word 36856]
    push di
    call word 0xB3:x58
    jmp strict near x59
x58:
    ror bx, 1
    retf 2
x59:
    btc dx, 1
    xor [gs:word 20481], di
    sub cx, [gs:dword 4294967199]
    push sp
    pop bx
    mov [bx-12248], si
    mov esi, [fs:dword 327947]
    int 49
    dw 0x8D5
    jmp strict near b69 + 0
b69:
    verr word [fs:dword 336145]
    mov si, [gs:esi+esi*8-12537869]
    rcl word [bx+si-31433], 2
    mov ecx, 0x7
    mov edx, 0
    div ecx
    fnstsw ax
    and ax, 0x38FF
    and [fs:bx+si+20493], edx
    push word 0x5B
    pop ss
    mov esp, 0x156024
    pushad
    popad
    imul word [bx-20472]
    mov esp, 0x172008
    db 0x66
    enter 8, 0
    mov [ds:bp+si-11417], ecx
    db 0x66
    leave
    mov si, 0x7FF8
    int 49
    dw 0x801
b70:
    sub esp, -12284
    pushad
    mov edx, 2406985599
    popad
    cmp bx, bx
    ja strict near x60
    xchg cx, [bx+si-32760]
x60:
    push word 0x5F
    pop gs
    jns short x61
    shld bx, bp, 4
x61:
    mov esi, 0x9000
    mov edi, 0xBFF8
    mov ecx, 1
    a32 rep stosd
    mov dx, 0xC004
    int 49
    dw 0xC5
    push dword 0x3AD7
    push dword 0x53
    push dword b71 + 0x10000
    iretd
    times 4 db 0xCC
BITS 32
b71:
    mov dword [49144], 1364191011
    mov [fs:ecx*4+18995], cx
    les di, [gs:edi+1610012]
    mov esi, 0xE043
    mov edi, 0xFFFF7C1B
    mov ecx, [es:ecx+310584]
    std
    rep movsb
    cld
    mov di, 1219
    bt word [ecx], di
    cmp esi, ebx
    jno strict near x62
    not dword [fs:esi*8-439573]
x62:
    fld tword [ecx+8184]
    cmpxchg [esi], dh
    mov si, bp
    int 49
    dw 0x8D5
    jmp dword far [gs:edi+1723485]
BITS 16
b72:
    jp short x63
    movzx bx, byte [es:edi+26457]
x63:
    mov ah, 50
    sahf
    mov esi, 0x175020
    mov esp, esi
    push bx
    mov ax, [ss:dword 1527838]
    pop bx
    and bx, [gs:edi+1379134]
    int 49
    dw 0x8C5
    jmp strict near b73 + 0
b73:
    mov edx, 0xF72A
    mov cx, 0x2
    cmp esi, eax
    pushfd
    popfd
    mov word [word 63286], 0x4CC1
    xor dx, dx
    div word [di-3469]
    mov [ds:ecx*8+57328], dx
    cmp ebx, esi
    adc dl, [si-7046]
    adc bx, dx
    int 49
    dw 0x8D5
    jmp strict near b74 + 0
    times 11 db 0xCC
b74:
    mov edi, 0x4100
    mov ebp, 0x14A000
    mov ecx, 2
x64:
    add eax, [edi-4]
    inc dword [ebp+4]
    fild dword [edi+4]
    fistp dword [ebp]
    add edi, 2
    add ebp, 2
    dec ecx
    jnz strict near x64
    lgs ax, [gs:ecx+1642793]
    mov di, 0xE100
    mov bx, 0xAFF7
    mov cx, 3
x65:
    mov [bx+1], al
    movzx eax, byte [di]
    add di, 2
    add bx, 4
    dec cx
    jnz strict near x65
    jz strict near x66
    cmp si, di
    rcl ebx, 1
x66:
    fistp qword [ecx+8]
    push ebx
    pop edx
    mov [ebp+28666], cx
    bswap edi
    cmp ebp, [gs:bp+di+16372]
    rol byte [fs:si+16353], 4
    mov bp, [ebp+307498]
    int 49
    dw 0xD5
    jmp word [ebp+348451]
    times 13 db 0xCC
b75:
    xor al, bl
    lea bx, [esi-1486880]
    mov si, [es:bx+si-25604]
    add esp, [ss:ebp+ebp*2-2289402]
    pushaw
    popaw
    fld tword [bx+24588]
    lgs cx, [ss:ebp+ebp*4-4910870]
    seta byte [gs:ecx+61445]
    int 51
    movzx ebp, word [ecx-8]
    push word 0x27
    pop fs
    int 49
    dw 0x8D5
    jmp strict near b76 + 0
b76:
    push word 0x6F
    pop gs
    mov si, 0x1FEE
    mov di, 0x7C1B
    mov cx, [gs:edi-115080295]
    rep movsw
    mov si, [si+1]
    mov di, 0x0
    push cx
    push bx
    call word 0xBB:x67
    jmp strict near x68
x67:
    mov edi, [esp+119114]
    adc di, 4096
    mov ecx, 0xAFFD
    retf 4
x68:
    mov [es:bx+19608], edi
    lds bp, [esp+110918]
    push word 0x3F
    pop fs
    push word 0x3A42
    popfw
    int 49
    dw 0x8D5
    jmp strict near b77 + 0
    times 13 db 0xCC
b77:
    lfs bp, [ds:ecx*8-16035]
    mov bp, [ds:bp-21564]
    cmp [fs:bx+19116], bp
    imul bp
    mov cx, 0xA07C
    add ebx, 0
    jg short x69
    add cx, bx
x69:
    lea esp, [esp-4]
    push cx
    mov cx, [es:dword 175124]
    pop ax
    int 49
    dw 0x8D5
    push dword 0xB3
    push dword b78
    o32 retf
    times 19 db 0xCC
b78:
    movsx edi, byte [esp-176116]
    push word 0x5F
    pop ds
    pushfw
    popfw
    shrd word [gs:bx-24962], bx, 4
    mov ax, 0xC000
    shl word [fs:bx+8942], 1
    sub dh, [gs:bx+24183]
    test [es:bx-9190], si
    int 49
    dw 0x8C5
    jmp word [dword 1651020]
b79:
    mov word [fs:bx+32766], -120
    jg strict near x70
    mov esi, 0x143000
    lea eax, [bx+si+28290]
    cmp dx, 4
x70:
    call word far [esp+135510]
    jmp strict near x72
x71:
    sar bx, 1
    mov [gs:word 11894], ax
    imul dword [dword 1376257]
    or cx, [esp-114678]
    retf
x72:
    call dword far [esp+110938]
    jmp strict near x74
BITS 32
x73:
    mov ebp, [es:4294954012]
    shrd eax, ecx, 1
    mov [gs:118390], ebp
    mov edx, [1431362]
    retf
BITS 16
x74:
    mov ecx, [gs:word 15982]
    test word [fs:word 8590], 14279
    cmpxchg [gs:word 52858], dx
    fimul word [es:word 39963]
    int 49
    dw 0x8D5
    push word b80
    ret
b80:
    mov edi, 121
    bound edi, [edi+edi*4+1642237]
    mov esi, 0x151FF8
    mov ebx, 0x14CFF0
    mov ecx, 2
x75:
    add ax, [esi+1]
    fild word [esi]
    fistp dword [ebx+1]
    movzx eax, byte [esi+8]
    add esi, 8
    add ebx, 4
    dec ecx
    jnz strict near x75
    jns short x76
    mov word [gs:bx+3834], 37
x76:
    add ecx, 0
    adc cx, dx
    fadd qword [ebx-4]
    mov ebx, 0x144000
    mov edi, 0x153100
    mov ecx, 5
x77:
    xor [ebx], eax
    add ebx, 4
    add edi, 4
    dec ecx
    jnz strict near x77
    mov di, 0x311C
    mov [gs:bx+di-17074], ecx
    int 49
    dw 0x8D4
    mov dx, b81
    jmp dx
b81:
    push word 0x7F
    pop ds
    push cx
    pop dx
    add byte [gs:word 4162], -40
    jle strict near x78
    mov dx, 0x401C
    mov word [gs:bx-30034], 0x7
    xor dx, dx
    div word [es:bx+si-22452]
    cmp ax, bp
    lahf
x78:
    add edi, [edi]
    dec edx
    mov ecx, [fs:bx+2012]
    push word 0x27
    pop gs
    int 49
    dw 0x8D5
    jmp strict near b82 + 0
b82:
    adc si, bx
    mov bx, [ebx+ebx*2-2338522]
    xor byte [ebx], 53
    push word 0xEF
    pop es
    fnstcw word [es:bx-32636]
    int 49
    dw 0x8C5
    jmp word far [ebx+310883]
    times 2 db 0xCC
b83:
    mov [es:bx-32752], di
    mov esp, [ds:ebx*2-1070236]
    push word [es:bx-32636]
    pushad
    mov esi, 65535
    popad
    mov cl, 3
    rcl si, cl
    or [es:bx+23797], cl
    int 52
    mov dx, [ebx+ebx*2-2410396]
    sbb bx, [es:bx-32767]
    call word [dword 1667442]
    jmp strict near x80
x79:
    or ebx, [dword 1318944]
    ret
x80:
    push word 0xEF
    pop ss
    mov sp, 0x4003
    push dx
    int 49
    dw 0x8C5
    jmp strict near b84 + 0
    times ((((0x1000 - 44 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 44 - ($ - $$)) & 0xFFF) : 0) nop
b84:
    rol byte [fs:word 45056], 4
    mov [ss:word 10224], ah
    xadd [fs:word 8190], ax
    mov [dword 1409028], ax
    mov cx, [dword 1331198]
    bts word [dword 1335294], 10
    int 49
    dw 0x1
    jmp word far [dword 1659254]
    times 4 db 0xCC
b85:
    popad
    cmp cx, [dword 1318914]
    pop word [fs:word 40961]
    mov si, ax
    mov [dword 1339391], si
    int 49
    dw 0x8D5
    jmp word 0xA3:b86
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b86:
    sub [fs:word 36154], bh
    movsx ebx, word [dword 1339394]
    mov [gs:dword 1396734], di
    call strict near x81
    jmp strict near x82
x81:
    cmp dx, 90
    ror ax, 1
    movzx eax, word [es:word 24576]
    ret
x82:
    and di, 4096
    lea esp, [esp-4]
    cmp cx, -4096
    lea bp, [word 59102]
    pushaw
    popaw
    int 49
    dw 0x8D5
    jmp word 0xAB:b87
    times 17 db 0xCC
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b87:
    mov es, word [dword 1651066]
    cmp cx, [bp+12]
    btc word [fs:bp-32768], 6
    fild dword [dword 1402606]
    call strict near x83
    jmp strict near x84
x83:
    and bx, 53
    mov [fs:bp-17602], cx
    mov di, [dword 1642876]
    shrd dword [es:bp+di+3676], eax, 14
    ret
x84:
    int 49
    dw 0xC5
    jmp strict near b88 + 0
    times 23 db 0xCC
b88:
    cwde
    fnstcw word [ss:di-29723]
    sub dx, bp
    push word -63
    mov word [fs:bp+di+24092], 106
    pushfd
    popfd
    push dword [fs:bp+di+32283]
    mov bx, 0x671A
    mov bp, [fs:di+5367]
    jnc strict near x85
    xor ecx, [es:bx+di-8671]
x85:
    mov [dword 1369499], bp
    int 49
    dw 0x8C5
    jmp word [es:dword 348611]
b89:
    mov cl, 1
    rcr dword [ss:di+13571], cl
    lea si, [bx-14034]
    push edi
    pop ebp
    push word 0x9F
    pop es
    push cx
    push di
    call strict near x86
    jmp strict near x87
x86:
    mov edi, 0xD020
    ret 4
x87:
    int 49
    dw 0x8C5
    jmp strict near b90 + 0
    times 13 db 0xCC
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b90:
    adc bx, [edi+1270739]
    push sp
    pop dx
    jnc strict near x88
    add eax, 1217003039
    lea di, [di+8154]
x88:
    fst qword [es:si+4021]
    fdiv qword [gs:dword 1441790]
    and ch, [fs:si+8119]
    fld qword [fs:si+28608]
    mov [dword 1393008], dx
    mov bl, [ss:si-28740]
    fninit
    int 49
    dw 0x8C5
    jmp dword 0xBB:b91
b91:
    cmp bp, si
    lahf
    mov ax, 0x57
    lar cx, ax
    push di
    mov dx, x89
    call dx
    jmp strict near x90
x89:
    mov dh, [dword 1380352]
    sub cl, [fs:si-28743]
    ret 2
x90:
    mov di, 0xA020
    call strict near x91
    jmp strict near x92
x91:
    mov bx, [es:si-20551]
    cmp cx, [es:si-1215]
    or word [fs:word 40962], 27512
    test [dword 1314817], bp
    ret
x92:
    lea bp, [si+32692]
    push word 4580
    movzx ebx, bl
    mov dx, x93
    call dx
    jmp strict near x94
x93:
    mov cx, 0xFFFE
    lock sub [dword 1388543], si
    mov [fs:si+16311], esi
    btc word [fs:si-60], 15
    ret
x94:
    lea esp, [esp+1]
    int 49
    dw 0x1
    jmp dword 0x63:b92 + 0x30000
BITS 32
b92:
    fild qword [1329136]
    mov ah, 120
    sahf
    cmc
    lea si, [1376288]
    dec eax
    mov bx, [1360382]
    int 49
    dw 0x8D5
    jmp strict near b93 + 0
    times 3 db 0xCC
b93:
    call dword [1651078]
    jmp strict near x96
x95:
    mov ecx, [1343496]
    cmp dword [1408316], 750119895
    pop ebx
    jmp ebx
x96:
    mov ecx, [1331197]
    mov ax, [1413121]
    fldpi
    fsin
    fstp st0
    mov ebx, [ss:63472]
    shld dword [1317828], ecx, 4
    push ecx
    pop eax
    mov ecx, 0x15AB2F
    mov esi, 0x155000
    mov ebp, 0xFFC
    mov ecx, 3
x97:
    fild dword [esi]
    fistp dword [ebp+1]
    add esi, 4
    add ebp, 4
    dec ecx
    jnz strict near x97
    mov ebp, 0x9100
    mov edx, 0x151FFF
    mov ecx, 5
x98:
    movzx eax, byte [ebp+8]
    add [edx-4], eax
    add ebp, 2
    add edx, 4
    dec ecx
    jnz strict near x98
    test edx, 16384
    mov edx, [edx+266615]
    int 49
    dw 0x8C5
    jmp dword 0xAB:b94
BITS 16
b94:
    push dword 0x3202
    popfd
    push ax
    pop si
    mov ecx, 5
    rcr word [ss:word 37142], cl
    fild qword [fs:bp-32765]
    mov dx, 0x9006
    xchg sp, dx
    mov esp, [ecx+1667465]
    push si
    pop dx
    int 49
    dw 0xD5
    push word b95
    ret
b95:
    or dx, -4
    mov ecx, [ecx+1667470]
    jle short x99
    lea dx, [bp-32756]
x99:
    mov esi, 0x15DFFE
    mov edi, 0xEFF9
    mov ecx, [ecx+722768117]
    a32 rep stosw
    mov bx, [dword 1651099]
    mov bx, [dword 1659295]
    lar di, word [edi+1597861]
    call word [esi+esi*8-11251272]
    jmp strict near x101
x100:
    imul bx
    neg byte [ds:ebp*2+1236461]
    ret
x101:
    push word 0x17
    pop fs
    mov eax, [fs:bx+si-105]
    int 49
    dw 0x8D5
    jmp dword 0xA3:b96
b96:
    dec si
    mov cl, 1
    sar word [esi-122845], cl
    cmp dx, bx
    pushfd
    popfd
    mov cx, [ss:bx+si-28666]
    shld dword [fs:bp+si+13942], ecx, 25
    mov word [ss:bx-26607], -100
    fild qword [ds:ebp*8+1103824]
    jnz strict near x102
    mov [ebp-1], di
    movsx eax, word [es:bx+11523]
x102:
    mov esi, 0x15A003
    mov edi, 0xD000
    mov ecx, [edi+edi*8+1180075]
    a32 rep movsd
    fldpi
    int 49
    dw 0xC5
    jmp word 0xBB:b97
    times 3 db 0xCC
b97:
    mov ebx, 0x15108A
    push sp
    pop ax
    xchg edx, [es:word 28665]
    neg di
    push word 0x3293
    popfw
    btc dx, 3
    adc [ebx+53112], bl
    lea esp, [esp-1]
    cmp di, cx
    or [dword 1343661], ebp
    bts dx, 1
    mov word [ss:bx+di+31288], -93
    int 49
    dw 0x1
    jmp strict near b98 + 0
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b98:
    push word 0xF
    pop ds
    mov byte [di+28683], 75
    push dx
    call word [ecx+345590]
    jmp strict near x104
x103:
    mov [bp+1059], si
    mov ebp, [es:bp+si-9567]
    test [esi-1376244], edi
    adc eax, [edi+64]
    ret 2
x104:
    xor cx, [bx+di+581]
    mov bx, [bx+si-9283]
    mov dx, [edi+349692]
    cmpxchg [fs:esi+esi*8-12760817], si
    and si, 4
    int 49
    dw 0x8C5
    jmp word 0xA3:b99
    times 18 db 0xCC
b99:
    add di, [di+21580]
    les ebp, [esi-1022474]
    add ax, 1
    add ax, 4096
    adc edx, [ds:bp-22807]
    push word 0x3F
    pop es
    and cx, [ds:bp+si+5863]
    mov di, [bp+25253]
    add sp, [ds:esi*8-10672672]
    push dword [ds:bp+si-1]
    mov byte [si-7763], 61
    int 49
    dw 0x8D5
    jmp dword 0xB3:b100
b100:
    or al, [ds:esi*4-5379445]
    fnstcw word [ds:bp-27577]
    mov dword [dword 19866], 106931164
    mov eax, [si+14945]
    jp strict near x105
    ror bh, 1
    rcr ebp, 1
x105:
    int 49
    dw 0x8C5
    jmp word [ds:esi-1030655]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b101:
    mov ds, word [esi-1022458]
    lea bx, [si+5681]
    sbb dh, [bx+124]
    mov [esi-1386161], cx
    mov es, word [esi-1066224]
    int 49
    dw 0x8D5
    jz strict near b102 + 0
    jnz strict near b102 + 0
b102:
    mov [es:esi-1341714], ah
    movsx esi, cl
    pop si
    pop bx
    pop bx
    pop ax
    call strict near x106
    jmp strict near x107
x106:
    mov di, 0x992E
    xadd [es:di-18739], bx
    sar ax, 1
    ret
x107:
    add bp, di
    mov ebx, 0x1162D
    a32 xlatb
    mov ecx, 3
    shr byte [ebx+17186], cl
    mov esp, [fs:ecx+ecx*4+305470]
    push si
    pop di
    mov bp, 0x6005
    mov di, 0x2CDE
    int 49
    dw 0xC5
    jmp dword 0xBB:b103
    times ((((0x1000 - 45 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 45 - ($ - $$)) & 0xFFF) : 0) nop
b103:
    mov si, 0xD94B
    mov di, 0xFBD
    mov cx, 16
    stosd
    test ch, bh
    fild qword [ds:bp-25870]
    verw word [ecx+293643]
    mov [bx+di+14871], dh
    mov edx, 0x14AFF8
    mov dx, 0xD953
    push word 0x5010
    pop sp
    fimul word [fs:bx+di-28265]
    dec byte [ds:bp+di-22136]
    int 49
    dw 0x8D5
    jmp word 0xA3:b104
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b104:
    lgs di, [ds:ebx*4+17001]
    mov dx, [ecx+301843]
    jno short x108
    sub bx, 114
x108:
    mov ebp, 0xB94E
    add cl, bh
    int 49
    dw 0x8D5
    jmp strict near b105 + 0
b105:
    cdq
    mov di, [ds:ebp*2+206985]
    jnz short x109
    mov si, 0xFF8
x109:
    mov ebx, 0xFFFF960F
    a32 xlatb
    ror di, 6
    mov cl, 1
    shl word [bx+13120], cl
    mov word [bx-4], 10379
    int 49
    dw 0x8C5
b106:
    mov [gs:bx-26059], ah
    mov esi, 0xD664
    mov bx, 0x7FD
    xlatb
    lea bp, [bx+si+29088]
    lea si, [si+7248]
    int 49
    dw 0x8C5
    jmp strict near b107 + 0
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b107:
    mov dx, x110
    call dx
    jmp strict near x111
x110:
    sub cx, 26155
    pop bx
    jmp bx
x111:
    pop ecx
    pop eax
    pop ebx
    pop edi
    sbb dx, 4
    mov dword [gs:bp+si-29428], 1661126972
    mov ax, [ds:esi*8-187001]
    mov [gs:ebp+102462], ecx
    mov word [ds:esi*4-164932], 0x1
    xor dx, dx
    div word [ds:ebp*8-80252]
    popaw
    int 49
    dw 0x0
    jmp dword 0x63:b108 + 0x10000
    times 7 db 0xCC
BITS 32
b108:
    mov ax, 0xBF
    mov gs, ax
    fmul dword [es:110586]
    mov [4294941005], esi
    enter 4, 0
    mov [39244], eax
    leave
    cmp ecx, -20
    rcl dl, 3
    int 49
    dw 0xD5
    push dword b109 + 0x10000
    ret
    times 5 db 0xCC
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
b109:
    mov esi, 0x4F43
    fsub dword [esi-4]
    mov edx, 0xFFFF
    and ebx, ecx
    dec edi
    mov word [edx+6512], 1961
    lea ebx, [esi+3]
    mov esi, 0x86FE
    mov edi, 0xDFFC
    mov ecx, 64
    rep movsb
    mov eax, x112 + 0x10000
    call eax
    jmp strict near x113
x112:
    mov ecx, 0x15334B
    dec ebx
    test al, cl
    and [ecx-1351379], ecx
    ret
x113:
    int 49
    dw 0x8C5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x13EBB9, 0xFFFFF, 0xF3, 0xC
    DESC 0x14A87B, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x1499F9, 0xFFFFF, 0xF3, 0xC
    DESC 0x1468B5, 0xFFFFF, 0xF3, 0xC
    DESC 0x1496B1, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x1463E6, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x13F18A, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF2, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x14B3E4, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x170000, 0xFFFF, 0xF2, 0x0
    DESC 0x140000, 0xFFFF, 0xF3, 0x0
    DESC 0x150000, 0xFFFF, 0xF2, 0x0
    DESC 0x16FF00, 0xFFFF, 0xF2, 0x0
    DESC 0x170010, 0xFFFF, 0xF2, 0x0
    DESC 0x148000, 0xFFFF, 0xF2, 0x0
    DESC 0x140031, 0xFFFF, 0xF3, 0x0
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
ktab:
    times 33 db 0
    dw 0x9F
    times 3 db 0
    dd 0x1
    dw 0xD7
    dd b1 + 0x10000
    dw 0x47
    dw 0xCFFC
    dw 0x2
    dw 0x6060
    times 1 db 0
    dw 0x77F0
    dd 0x179FFE
    dw 0x5B
    dw 0xD7
    times 1 db 0
    dw 0x3F9C
    dw 0xEF
    dd 0x17A001
    times 4019 db 0
    dd 0x147004
    times 2 db 0
    dw 0x37F
    times 2 db 0
    dd 0x14E001
    dw 0x5B
    dw 0xFFFF
    dw 0x5F
    times 1 db 0
    dw 0x401C
    dd x12
    dw 0xAB
    dw 0x401E
    dd 0x15BFE2
    dw 0xBF
    dd 64
    dw 100
    dw 199
    times 3 db 0
    dw 0x541E
    dw 0x5BE7
    dw 0xD00D
    dw b23
    dd 0x1507F3
    times 1 db 0
    dw x19
    dw 0xB3
    times 3 db 0
    dd 1
    dw b28
    dw 0xBB
    dw 0x7002
    dw 0x2F
    dd 0xFFFFFFFE
    dw 0x8F
    dd b30 + 0x20000
    dw 0x63
    dd 0x7F
    dd 0x14DFF8
    dw 0xBF
    dd 0x146FF8
    dd b33 + 0x10000
    dd 0x151FF9
    times 2 db 0
    dd 0x17A006
    dw 0x5B
    times 3 db 0
    dw 0x9FE0
    dw 0xD7
    times 3 db 0
    dd 0x15A51A
    dd 0x8FFF
    times 3 db 0
    dw 0xF7F
    dw 0x3012
    times 1 db 0
    dw 0x80
    dw 0x2FFD
    dw b40
    dw 0xB3
    dw 0x41C3
    dw 0x5B
    times 1 db 0
    dd 0x6002
    times 3 db 0
    dw 0xEF
    dw 0xD006
    dw 0xFFFD
    dw x32
    dw x34
    times 2 db 0
    dd 0x175010
    dw b47
    dw 0xBB
    dw 0x3FEE
    dw x36
    dw 0xBBDA
    dw 0x5B
    dw 0x2
    dw 0x1F
    dw b49
    dd 0x3008
    dw 0xFF
    times 3 db 0
    dd 0x15BFF0
    dd 0x4008
    dw 0x0
    times 2 db 0
    dw 0x8FFC
    dw 0xAF
    dd 3
    dw b56
    dw x47
    dw 0x3A56
    dw 0xF7
    times 2 db 0
    dw 0x2024
    dw 0x1001
    dd 0x7008
    dw 0xCB5A
    dw 0x7F
    times 3 db 0
    dw 0xC004
    dd 0x7F
    times 3 db 0
    dw x54
    dw 0xA3
    dw 0x9FF4
    dd 0x15D020
    times 2 db 0
    dw 0x4F
    dw 0x4000
    dw 0x9000
    dw 0xA7
    dd 64
    dd b72
    dw 0xAB
    times 3 db 0
    dw 0xFFFF
    dw 0xD7
    times 1 db 0
    dw 0x10
    times 3 db 0
    dw b75
    times 1 db 0
    dd 0xFDE
    dw 0x18
    dw 0x87
    dw 8
    dd 0x7C
    dw 0xA040
    dw 0x9F
    dw 0xB441
    dw 0xD7
    dw b79
    times 2 db 0
    dw x71
    dw 0xA3
    dd x73 + 0x10000
    dw 0x63
    dd 100
    dd 199
    dw 0xB304
    times 1 db 0
    dw 0xB7F
    dw b83
    dw 0xA3
    times 1 db 0
    dd 0x172FFE
    dw 0x7F
    dw x79
    times 2 db 0
    dw b85
    dw 0xAB
    dw 0x97
    dw 0x5B05
    dw 0xF7F
    times 3 db 0
    dw b89
    times 1 db 0
    dd x95 + 0x30000
    dd 0x152023
    dd 0x17D00C
    times 1 db 0
    dd 0xD504E0A2
    dd 3
    dw 0x118E
    times 2 db 0
    dw 0x27ED
    times 3 db 0
    dw 0x1F
    dw x100
    times 3 db 0
    dd 1
    dw x103
    dw 0xDFFC
    dd 0x154D5A
    dw 0x5F
    dw 0xFFF1
    dw 0x77F
    times 1 db 0
    dw b101
    times 3 db 0
    dw 0x3F
    dw 0x9F
    times 1 db 0
    dd 0x176008
    dw 0x87
    dw 0xCFFD
    dw 0xB7
    times 2 db 0
    dw 0x10
    dw 0x594B
    dw 0x5953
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
    mov dword [NIDT + 3 * 8], 0x530000 + ((l3i - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 3 * 8 + 4], 0x0000EE00 + ((l3i - $$ + 0x0) & 0xFFFF0000)
    mov dword [NIDT + 4 * 8], 0x530000 + ((l3h - $$ + 0x30000) & 0xFFFF)
    mov dword [NIDT + 4 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x30000) & 0xFFFF0000)
    mov dword [NIDT + 50 * 8], 0x530000 + ((l3h - $$ + 0x10000) & 0xFFFF)
    mov dword [NIDT + 50 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x10000) & 0xFFFF0000)
    mov dword [NIDT + 51 * 8], 0x530000 + ((l3h - $$ + 0x30000) & 0xFFFF)
    mov dword [NIDT + 51 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x30000) & 0xFFFF0000)
    mov dword [NIDT + 52 * 8], 0x530000 + ((l3h - $$ + 0x30000) & 0xFFFF)
    mov dword [NIDT + 52 * 8 + 4], 0x0000EF00 + ((l3h - $$ + 0x30000) & 0xFFFF0000)
    mov dword [NIDT + 53 * 8], 0xB30000 + ((l3w - $$ + 0x0) & 0xFFFF)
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
    mov ecx, 1143
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0xE989F0B1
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
x114:
    mov eax, edi
    sub eax, 0x100
    and eax, 0xF
    shl eax, 12
    add eax, 0x10007
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x140
    jb x114
    mov edi, 0x140
x115:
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
    jb x115
    mov edi, 0x16F
x116:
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
    jb x116
    mov edi, 0x170
x117:
    mov eax, edi
    sub eax, 0x170
    and eax, 0x1
    shl eax, 12
    add eax, 0x44007
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x180
    jb x117
    mov edi, 0x190
x118:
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
    jb x118
    mov edi, 0x27
x119:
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
    jb x119
    mov edi, 0x28
x120:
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
    jb x120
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
