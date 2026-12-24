; p2i_rpg6: random 32-bit and 16-bit code of level 3 whose pages keep vanishing, 6 of 21: every block's registers, flags and memory. The words
; demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_dp: random level 3 code under demand paging (mkrand6.py ): seed 4, 110 blocks, at most 9 pages there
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
FHASH equ 0x24010
NFT   equ 54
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
    times ((0x1000 - 20 - ($ - $$)) & 0xFFF) nop
s0:
    mov edi, 0x152FA0
    mov esi, 0x156768
    mov eax, 0x1567A8
    mov edi, [ds:esi+66]
    mov esi, [ds:eax-50154]
    mov esi, 0x153FFF
    mov ebp, [ds:eax+2]
    movzx ebp, byte [ds:esi-12283]
x1:
    mov esi, strict dword 0x153FFE
x2:
    mov eax, strict dword 0x14C773
    ret
    times ((0x1000 - 57 - ($ - $$)) & 0xFFF) nop
s1:
    mov eax, 0x15BA2F
    mov edx, 0x149FF0
    mov ecx, 0x14972E
    add ebp, [ds:ecx-10030]
    mov edx, [ds:eax-55326]
    push edx
    pop ecx
    mov ecx, [ds:eax-64039]
    mov edx, 0x15A7F0
    mov ecx, 0x141FF8
    mov ecx, 0x14BFFE
x3:
    mov edx, strict dword 0x15F156
x4:
    mov ecx, strict dword 0x15A136
    ret
    times ((0x1000 - 7 - ($ - $$)) & 0xFFF) nop
s2:
    mov ebp, 0x148002
    mov esi, 0x14800E
    mov edx, 0x152001
    push ebp
    pop esi
    mov edx, [ds:ebp+41083]
    movzx ecx, byte [ds:ebp-12289]
    add ebp, [ds:ebp+8737]
    mov edx, 0x14A000
    xor ecx, [ds:edx+87130]
    mov ebp, [ds:edx+37594]
    mov edx, [ds:edx-1]
    mov ecx, [ds:0x14BD72]
    push esi
    pop esi
    mov ecx, [ds:0x15AD90]
x5:
    mov esi, strict dword 0xF09A07CA
x6:
    mov edx, strict dword 0x144358
    ret
    times ((0x1000 - 15 - ($ - $$)) & 0xFFF) nop
s3:
    mov edi, 0x1487F0
    mov ebx, 0x140000
    mov eax, 0x142FF8
    mov edi, [ds:ebx+81920]
    xor esi, [ds:eax+49156]
    mov esi, [ds:eax+77824]
    movzx edi, byte [ds:ebx+12280]
    movzx edi, byte [ds:eax+132]
x7:
    mov ebx, strict dword 0x142FFA
x8:
    mov eax, strict dword 0x143008
    ret
    times ((0x1000 - 53 - ($ - $$)) & 0xFFF) nop
s4:
    mov ebp, 0x144000
    mov eax, 0x144000
    mov esi, 0x15D313
    mov esi, [ds:eax-4094]
    mov eax, 0x148CC0
    imul ebp, [ds:eax+62264]
    mov esi, [ds:eax+2821]
    xor esi, [ds:eax+4924]
    movzx edx, byte [ds:eax+2]
    movzx ebp, byte [ds:eax+124]
x9:
    mov eax, strict dword 0x150FF8
x10:
    mov esi, strict dword 0x15A9BE
    ret
    times ((0x1000 - 21 - ($ - $$)) & 0xFFF) nop
s5:
    mov eax, 0x14C989
    mov esi, 0x14C999
    mov ecx, 0x142CE9
    mov esi, 0x14C995
    imul eax, [ds:eax-6541]
    mov eax, [ds:esi+18029]
    mov ebx, 0x142021
    mov esi, [ds:ebx+92469]
    push ebx
    pop esi
    mov esi, [ds:ebx+3272]
    mov eax, [ds:ecx+29968]
    mov ebx, [ds:ebx+3272]
x11:
    mov esi, strict dword 0x158000
x12:
    mov ecx, strict dword 0x159FA2
    ret
lstart:
BITS 32
b0:
    int 54
    fld qword [esp-114615]
    mov cx, 0x17
    mov ds, cx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x2F
    lsl ebp, ebp
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    enter 8, 0
    leave
    mov ah, 206
    sahf
    fnclex
    fldcw word [esp+98336]
    fld1
    fldz
    fdivp st1, st0
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [20476], esi
    fldcw word [352252]
    fstp st0
    fstp st0
    fnclex
    fldcw word [esp+102404]
    fild word [8185]
    mov ebp, 0x178020
    enter 0, 2
    cdq
    leave
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 32768
x13:
    bound ax, [ss:ebp*2-1437754]
x14:
    mov eax, [ds:ebp*8-12300551]
    jnc short x15
    mov ebx, 0x18683
    xlatb
x15:
    int 49
    dw 0x8D5
    jmp dword 0xF3:b1 + 0x10000
b1:
    lss esp, [ds:ebp*4-5816440]
    push sp
    pop cx
    lock add [gs:ebp-127007], eax
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xAFFC
    mov edi, 0x153FBC
    mov ecx, [ds:edi*4-5218018]
    rep stosd
    mov ebx, [esi+64]
    mov [esi-7], ch
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    xor edx, edx
    int 49
    dw 0x8C5
    jmp dword [gs:1658901]
    times 2 db 0xCC
b2:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ecx, bl
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x3212
    popfd
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
x16:
    mov [ss:dword 0x10000], ebx
x17:
    xor ebx, ebp
    push edx
    push dword 0x145FFD
    call dword 0x10F:0xE2C435C
    btc dword [es:edx+1390654], 15
    xchg ecx, [edi-1347460]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    push edi
    push esi
    call dword [esi+290842]
    jmp strict near x19
x18:
x20:
    jmp dword far [edx+327706]
    times 2 db 0xCC
x21:
    ret 8
x19:
    int 49
    dw 0x1
    push dword 0x3256
    push dword 0x53
    push dword b3 + 0x30000
    iretd
    times ((((0x1000 - 37 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 37 - ($ - $$)) & 0xFFF) : 0) nop
b3:
x22:
    mov [cs:0x7927], bx
x23:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    push word 18939
    call word 0x117:0xD041
    fild dword [esi]
    fxtract
    fstp qword [edx+79807]
    fstp dword [edx+122869]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fnclex
    fldcw word [edx+344098]
    fldz
    fldz
    fdivp st1, st0
    mov dword [ds:edx+1], 110
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [gs:edx+ebp*2-1421334]
    add dx, cx
    mov [esi+8191], si
    mov di, 0xE7
    mov ss, di
    mov esp, 0x7010
    pushfd
    popfd
    mov ecx, [esi+3]
    int 49
    dw 0x8D5
    push dword b4 + 0x10000
    ret
b4:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    o32 fnsave [ds:esi*4-81923]
    mov ebx, 0x143020
    o32 frstor [ds:ebx*8-10486035]
    mov edi, 0x158FF0
    mov ecx, 27
    mov eax, 0x5D81547B
    rep stosd
    adc [ebx-1253411], bl
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    mov edi, 32768
    popad
    mov ecx, 20
x24:
    add ebx, 0
    adc [ds:edi+edi*2-4239607], ah
    loope x24
    int 49
    dw 0x8D5
    mov ecx, b5 + 0x10000
    jmp ecx
b5:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [es:ebx+327692]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [eax-1317110], 0x1
    xor edx, edx
    div dword [ds:edx+5]
    mov dword [81917], 1645964967
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    xchg bp, [es:edi-53341]
    cmp ebp, [ebx-1290245]
    call dword [esi+290865]
    jmp strict near x26
x25:
    mov edx, 0xFFFF
    mov [ds:edi*4-5613793], cl
    xor esi, edi
    ret
x26:
    int 49
    dw 0x8C5
b6:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    shld dword [esi-1339301], esi, 14
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x2FEB
    mov edi, 0x147FE0
    mov ecx, [esi+315462]
    rep stosd
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x27 + 0
    jmp strict near x28
x27:
    add bp, [ds:edi*4-5275619]
    test [ds:edx*8-510622], edx
    setnz byte [ecx+3]
    ret
x28:
    int 50
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    bswap edx
    or edx, [fs:esi+1421330]
    int 49
    dw 0x8C5
    push dword 0x63
    push dword b7 + 0x20000
    retf
    times 19 db 0xCC
b7:
    add sp, [327733]
    mov dx, [ds:ebx*8-10571921]
    push word 0x57
    o16 pop es
    push ebx
    call strict near x29 + 0
    jmp strict near x30
x29:
    mov ecx, [ds:edi+edi*2-3686344]
    mov ebx, [ds:ecx*4-4980652]
    ret 4
x30:
x31:
    push dword [ss:dword 0xFFFFFFF0]
    times 12 db 0xCC
x32:
    mov edi, [gs:1658947]
    dec edi
    mov ecx, 5
x33:
    add di, cx
    mov [ebx-1316149], edi
    or [ds:ebx*2-2637807], edx
    loope x33
    int 49
    dw 0x8C5
b8:
    int 54
    fldz
    fstp st0
    mov dx, 0x3FFC
    xchg sp, dx
x34:
    mov ds, word [gs:ebx+315479]
x35:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    add cx, [ebx-1216509]
    mov edi, [ebx-1213898]
    mov dx, [ebx-1302517]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp strict near b9 + 65536
b9:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0xFFFFFFFE
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fldpi
    fsqrt
    fstp st0
    fcom qword [edi+117393]
    fnstsw ax
    and ax, 0xFDFF
    adc ecx, [edi+118782]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    movzx edx, bl
    int 54
    fld dword [ds:edi+64]
    int 49
    dw 0x8D5
    jmp dword 0xA3:b10
    times 4 db 0xCC
BITS 16
b10:
    mov dx, 0x8FFD
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x7F
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    enter 8, 0
    mov [ds:bp+di-16504], ecx
    db 0x66
    leave
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    or si, si
    mov bp, 0x3FFC
    enter 32, 2
    adc ch, [ebx-1257463]
    leave
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push word [di+16381]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    or bx, 0x2
    bsf ax, bx
    mov [dword 98302], cl
    mov cx, 0xB7
    mov ds, cx
    int 49
    dw 0x40
    push dword 0x53
    push dword b11 + 0x10000
    o32 retf
BITS 32
b11:
    xor [fs:edi+1339533], edi
    mov [gs:ebx+98317], ebp
    fst dword [gs:edi+1396735]
    mov [ds:edi*4-24709], edi
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    not dword [ds:edi*4-18028]
    xor ebx, ebp
    int 49
    dw 0x8C5
    jmp dword [edi+303040]
    times 22 db 0xCC
b12:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [edi+3], 1369820576
    add ebp, 0
    das
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x15F6B
    mov edx, 0xDF72
    mov ecx, 17
x36:
    cmp [edx+4], eax
    shl dword [edx+4], 1
    add esi, 4
    add edx, 4
    dec ecx
    jnz strict near x36
    mov [es:esi*4+1009972], bl
    int 49
    dw 0x8D4
    mov ebx, b13 + 0x20000
    jmp ebx
    times 22 db 0xCC
    times ((((0x1000 - 46 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 46 - ($ - $$)) & 0xFFF) : 0) nop
b13:
    cmp dx, [4294965091]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [edx+edi*4+270356]
    add cl, [ecx+1]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0xBB:x37
    jmp strict near x38
BITS 16
x37:
    mov ebp, 0x8B
    mov [ds:esi+ebp*4-555], bp
    das
    o32 retf
BITS 32
x38:
    mov ecx, [esi-16444]
    shrd dword [ds:ebp*2-75], ecx, 1
    lgs ebx, [edi+327625]
    int 49
    dw 0xC5
    jmp strict near b14 + -131072
b14:
    jcxz x39
    or [esi-99715], edi
x39:
    mov [esi+esi*8-789908], dx
    or dword [ebx-1401030], 863619373
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jle short x40
    mov eax, 0x145000
x40:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    mov eax, 3144353945
    popad
    mov ax, 0xDFB6
    mov esi, 0xFFFF9F71
    mov edi, 0x147F9B
    mov ecx, 100
    rep movsw
    jnc short x41
    or edx, 0x800
    bsf eax, edx
x41:
    int 49
    dw 0x40
    jmp dword [edx+edx*2+131245]
    times 3 db 0xCC
b15:
    or cx, 0x1
    bsr cx, cx
    mov edi, 0x14E6FF
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [es:edx*8+938647], 10
    mov esi, 0x9F72
    mov edi, 0x147FFF
    mov ecx, [edi-1040427]
    rep movsb
    movsx ecx, cl
    int 49
    dw 0x40
    push dword 0x53
    push dword b16 + 0x30000
    retf
b16:
    push edx
    mov edx, [edx+126915]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    popad
    mov bp, 0xC014
    xchg sp, bp
    push bp
    mov sp, [edi-1032264]
    push si
    pop bx
    int 49
    dw 0x40
    jmp dword far [ebx-1105849]
    times 14 db 0xCC
BITS 16
b17:
    fucom st1
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    cwd
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx+22365], dx
    mov edx, 0x4F77
    mov esi, 0xDF72
    mov ecx, 40
x42:
    mov dword [esi+4], 0x55
    add edx, 1
    add esi, 4
    dec ecx
    jnz strict near x42
    mov [bx+di-8115], dx
    mov [ds:bp+di-28667], dx
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    xor dx, [edx+edi*4-5308066]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [ds:ecx*8+327648]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    setno dh
    lea bx, [bx+di+26456]
    int 49
    dw 0x8C5
    jmp word far [dword 303074]
    times 22 db 0xCC
b18:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x43
    mov [edi-1253553], si
x43:
    mov esi, 0x9F73
    mov edi, 0x15D00A
    mov ecx, [ebx-1107749]
    std
    a32 rep movsb
    cld
    mov si, 0x9F6D
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    fiadd word [ds:bp+si+8413]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x44:
    int 0xE
x45:
    int 49
    dw 0x8C5
    push word b19
    ret
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b19:
    cmp si, [esi+28678]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    shld word [edi-1453327], ax, 8
    add bp, [bx+di-5912]
    mov di, 0xD001
    call dword far [dword 327658]
    int 49
    dw 0x8D5
    jmp strict near b20 + 0
    times 15 db 0xCC
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b20:
    aas
    mov dh, [esi+28678]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [esi+278660]
    lea esp, [esp-2]
    push word 0x77
    pop es
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
x46:
    lss esi, [esi+270472]
x47:
    int 49
    dw 0x11
    jmp strict near b21 + 0
    times 17 db 0xCC
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
b21:
    cmp ebp, edi
    jl short x48
    add ebx, 4096
x48:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    pop dx
    call dword far [gs:ecx+1076314578]
    jmp strict near x50
BITS 32
x49:
    shl word [esi-32762], 6
    mov ah, 182
    sahf
    retf
BITS 16
x50:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    rol word [edi-1441935], 5
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, x51
    call ax
    jmp strict near x52
x51:
    and ebx, [ds:edi*8-11461156]
    ret
x52:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fxam
    fnstsw ax
    and ax, 0xFDFF
    sahf
    fld st1
    mov bx, [esi+edi*8-11157359]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    rcl word [si+16], 1
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    and dh, [si-28666]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int3
    int 49
    dw 0x8C5
    jmp word [edi-1118201]
b22:
    mov ebx, 0xFFFFB9C4
    a32 xlatb
    cmp [dword 40812], cl
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [ds:ebx*8+226082]
    xor esi, eax
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x6F72
    mov edi, 0x14F001
    mov ecx, 2
    a32 rep stosb
    jge strict near x53
    mov ax, [di+4101]
x53:
    xor di, [ebx+85123]
    sbb word [fs:dword 1368064], 20805
    movzx edi, word [ecx+16247]
    int 49
    dw 0x8D5
    jmp dword far [gs:ecx+1076314590]
    times 19 db 0xCC
BITS 32
b23:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    push word 8637
    call dword 0xE3:0x17173251
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    shr edi, 1
    lea ecx, [16243]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push sp
    pop ax
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    sbb esi, ebx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ebx+12], 1040857002
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    xor edx, edx
    int 49
    dw 0x8C5
    jmp dword [ecx+303261]
b24:
    mov bp, 0xDFDE
    enter 0, 2
    leave
    ja short x54
x55:
    lgs ebx, [edx+319508]
x56:
x54:
    mov ecx, [edx+49843]
    lea esp, [edx+8208]
x57:
    add [cs:0x6E50], bx
    times 16 db 0xCC
x58:
    mov ebx, [ebx+345686]
    int 49
    dw 0x8C5
    mov ecx, b25 + 0x20000
    jmp ecx
b25:
    mov esi, 0x5F73
    mov edi, 0x15DFFF
    mov ecx, [esi+303275]
    rep movsb
    mov bp, 0x2008
    db 0x66
    enter 8, 1
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [edx], 107989863
    db 0x66
    leave
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    clc
    push word 0x8FEC
    pop sp
    push edi
    jns strict near x59
    lock sbb [edi-1409165], eax
    setle dh
    add esi, 16384
x59:
    or esi, [ecx+132]
    mov ecx, 4
    ror edi, cl
    mov ax, 0x3F73
    cmp edi, ecx
    pushfd
    popfd
    int 49
    dw 0x8D5
    jmp dword [ebx-1114079]
b26:
    mov esi, 0xF5F
    mov edi, 0x15BFF0
    mov ecx, 4
    rep movsd
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 3
x60:
    mov dx, [edi-1327241]
    add ebx, 0
    loopne x60
    push dword [ebx+ebx*8-12804281]
    mov esi, 0x154FFF
    push esi
    call dword 0x10F:0x1A5F6C5B
    fnstenv [gs:esi+1074667849]
    fldenv [ds:edi*2-2773132]
    mov edi, 0x15A001
    mov ecx, 7
    mov eax, 0x80000000
    rep stosd
    cmp [4294967154], cl
    mov edi, 2329
    bt dword [3], edi
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0x12F77
    mov edx, 0xFFFFCF6B
    mov ecx, 40
x61:
    movzx eax, byte [edi+8]
    movzx eax, byte [edi]
    add edi, 1
    add edx, 4
    dec ecx
    jnz strict near x61
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lea edx, [ecx+4]
    fld st3
    int 49
    dw 0x8D4
    jmp dword [ebx-1114074]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b27:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fdivp st1, st0
    fistp word [65391]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x62:
    jmp dword 0xCB:0x5
x63:
    lar ax, word [fs:edi+1589532]
    push ecx
    call dword [edx+319535]
    jmp strict near x65
x64:
    shr dword [ebx-1347689], 15
    lea ax, [edi*4-270228]
    inc dword [es:edi+1339533]
    mov ebx, [edx-3]
    ret 4
x65:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push eax
    mov edi, 0x147095
    push edi
    call dword 0xDB:0xA9A9F3A9
    mov ecx, 1
x66:
    add si, bp
    loop x66
    int 49
    dw 0x8D5
    jmp dword 0xBB:b28
    times 9 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b28:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    or byte [gs:ecx+ecx*4+1076064627], 88
    push word 0x5B
    pop es
    jnp short x67
    mov cx, 0x7F
    lar si, cx
x67:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    add ax, 103
    mov ds, word [ds:edx*4+303143]
    mov sp, 1
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x68:
    push word 5
x69:
    mov sp, 0x8FE8
    int 49
    dw 0x8D5
    jmp word [edx+252338]
    times 15 db 0xCC
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
b29:
    mov di, 0x78F4
    mov bx, 0x98E0
    mov cx, 5
x70:
    inc word [bx+4]
    mov ax, [di+4]
    mov [bx-4], ax
    add di, 12
    add bx, 16
    dec cx
    jnz strict near x70
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [es:edx+1312748]
    and ecx, -4
    mov cx, 20
x71:
    test [bx+di-22904], bx
    mov word [dword 4294940944], 13057
    loop x71
    mov bp, [dword 252344]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x78EF
    mov bx, 0x69F0
    mov cx, 40
x72:
    add [bx], ax
    mov al, [si+1]
    inc word [bx+4]
    add si, 2
    add bx, 2
    dec cx
    jnz strict near x72
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x73:
    invlpg [dword 27264]
x74:
    int 49
    dw 0x8D4
    push dword 0x32D2
    push dword 0xB3
    push dword b30
    iretd
    times 20 db 0xCC
b30:
    cmp bx, [ds:bp+di-31028]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x75:
    mov ss, word [es:dword 1642698]
    times 9 db 0xCC
x76:
    push word 0xE7
    pop ss
    mov sp, 0x2FEC
    pushaw
    popaw
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fdiv dword [dword 4294937436]
    mov sp, 0x7FF8
    push sp
    pop bx
    mov si, 0xA7
    mov fs, si
    int 49
    dw 0x8D5
    jmp word [dword 252350]
    times 18 db 0xCC
b31:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0xF3:x77 + 0x0
    jmp strict near x78
BITS 32
x77:
    sbb dl, [4294965488]
    retf
BITS 16
x78:
    mov di, 0xA8EF
    mov si, 0x68F0
    mov cx, 8
x79:
    mov dword [si-4], 0x55
    cmp [si-4], eax
    add di, 4
    add si, 4
    dec cx
    jnz strict near x79
    fdiv st0, st1
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xCFF4
    push dx
    pop si
    or ch, bh
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x80:
    push word [bx+10520]
    times 3 db 0xCC
x81:
    mov sp, 0xCFF4
    xchg cx, bp
    int 49
    dw 0x8C5
    jmp dword far [dword 260544]
BITS 32
b32:
    call dword far [268744]
    jmp strict near x83
x82:
    mov cx, 1
    rcl ebx, cl
    bt dword [39148], 22
    mov [4294906080], ecx
    retf
x83:
    mov bp, 0x8CC6
    mov ebx, [4294891759]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x84:
    mov eax, cr2
x85:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [4294887696]
    add sp, [es:1667294]
    pushad
    mov edi, 3643187147
    popad
    int 49
    dw 0x8D5
    mov edx, b33 + 0x20000
    jmp edx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
b33:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 50
    mov ecx, 5
x86:
    xor dword [ds:27371], 1949622524
    or dl, [gs:1076015423]
    adc ax, [4294908148]
    loopne x86
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xFFFF08EF
    mov edi, 0x151FFE
    mov ecx, [esi+315617]
    std
    scasd
    cld
    mov ecx, [ecx+esi*4+252999]
    lea eax, [esi-4087]
    mov esi, 0x78FD
    mov edi, 0x15C011
    mov ecx, [gs:1076306475]
    std
    movsw
    cld
    push esi
    int 49
    dw 0x8D5
    push dword b34 + 0x0
    ret
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b34:
    sub [fs:edi-36999], edi
    db 0x66
    enter 0, 0
    mov [eax+56906], eax
    db 0x66
    leave
    push dword [ecx+edi*2-2850844]
    pop dword [edi-1472286]
    call dword far [276952]
    jmp strict near x88
x87:
    xor edi, -4096
    mov ebp, esi
    retf
x88:
    mov edi, 0xFFFF58F4
    mov edx, 0x28F4
    mov ecx, 8
x89:
    inc dword [edx-4]
    cmp [edx+4], eax
    add eax, [edi-4]
    add edi, 4
    add edx, 4
    dec ecx
    jnz strict near x89
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [4294924568], 81
    mov dword [ds:ecx+6388], 87
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, -4
    int 49
    dw 0x8D5
    push dword b35 + 0x20000
    ret
    times 15 db 0xCC
b35:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0x149025
    int 54
    o32 fnsave [ecx+edi*8+319548]
    o32 frstor [gs:ecx+1076015411]
    mov edi, 0x14DFEC
    mov ecx, 27
    mov eax, 0x8000
    rep stosd
    lds edx, [edi+ecx*4-1099386]
    mov ecx, 9
x90:
    add ebx, 0
    sbb si, [edx-81939]
    mov dword [edx+4], 2
    loop x90
    fcom dword [es:1400830]
    fnstsw ax
    and ax, 0xFDFF
    or ecx, 0x2000
    bsf ebx, ecx
    dec word [ds:edx+ecx*4-32769]
    mov ah, 162
    sahf
    int 49
    dw 0x8D5
b36:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    imul ecx
    mov bp, 0xE008
    enter 32, 1
    leave
    add cl, [ecx+1380351]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edi, [ds:ebp*2+1304544]
    mov byte [es:ebp+1372150], 82
    mov bl, [fs:ebp+1402856]
    push ax
    pop si
    mov ebx, 0x1462DE
    xlatb
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    fdivp st1, st0
    mov ah, 85
    sahf
    int 49
    dw 0x8D5
    push dword 0xF3
    push dword b37 + 0x30000
    retf
    times 22 db 0xCC
b37:
    adc al, bh
    mov ebx, 0x148001
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    jnz strict near x91
    mov [ebx+124], ebx
    mov [gs:ebp+1075974462], bl
    mov bp, 3701
    bts word [ds:ebx+ebp*4-7860], bp
x91:
    push dword 0x3202
    push dword 0xCB
    push dword 0x5
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x92:
    iretd
    times 18 db 0xCC
x93:
    add sp, 12
    push dword 0x15B
    push dword 0x0
x94:
    retf
x95:
    add sp, 8
    push dword 0x32C6
    popfd
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    inc dword [ebx+94205]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    jnp strict near x96
    mov word [fs:ebx+98311], -83
    xchg edi, [ebx]
x96:
    int 49
    dw 0x8D5
    jmp dword far [ebx+307443]
    times 7 db 0xCC
    times ((((0x1000 - 45 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 45 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b38:
    mov cx, [ebx+307452]
    o32 fnsave [es:dword 1347632]
    mov cx, 0xCC84
    o32 frstor [ebx+4143]
    mov edi, 0x149030
    mov ecx, 27
    mov eax, 0x9986F2EB
    a32 rep stosd
    push di
    mov bx, [ss:bx+di-12431]
    pop si
    add sp, -16342
    push cx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, [ebx+20316]
    mov esi, 0x15BFFB
    mov edi, 0x14B001
    mov ecx, [ebx+303205]
    a32 rep stosb
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x97:
    push word [ss:word 0xFFFF]
x98:
    sub ax, [ecx+1368064]
    cmp [ds:esi+12], edi
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x99:
    int 0x80
x100:
    dec ax
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    adc [edi+20854], cx
    int 49
    dw 0x8D5
    jmp dword far [ecx+1642760]
b39:
    jz short x101
    mov [esi-65533], si
x101:
    mov [edi+45079], cl
    push sp
    pop dx
    imul eax, [gs:dword 1076088620]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp+1]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x67F0
    mov [dword 1325908], ecx
    ror di, 4
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    test bx, 4
    int 49
    dw 0x8C5
    jmp strict near b40 + 0
    times 14 db 0xCC
b40:
    push dword [ebx]
    mov ecx, 0x148360
    push ecx
    call word far [esi+241940]
    lfs ecx, [ecx+314805]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 53
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fnstenv [fs:esi-16383]
    fldenv [esi-81919]
    mov edi, 0x147FFC
    mov ecx, 7
    mov eax, 0x0
    a32 rep stosd
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [ebx+319615]
    mov ax, 0x507E
    mov word [ecx+edi*4-3985505], 19028
    and bx, [es:ebx+1]
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    jz strict near b41 + 0
    jnz strict near b41 + 0
    times 23 db 0xCC
b41:
    movsx edx, word [ecx+ecx*8+1343644]
    lea di, [edi-7473]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    push si
    call strict near x102
    jmp strict near x103
x102:
    sub cx, 4096
    ret 4
x103:
    mov cx, 2
x104:
    or bx, [ds:edi+esi*4-5634410]
    mov word [esi-99078], 17946
    loope x104
    call strict near x105
    jmp strict near x106
x105:
    mov word [dword 1343488], 6411
    ret
x106:
    push word 0x9F
    pop gs
    sbb cx, [ds:edi+esi*8-11391681]
    mov ebp, [edi+306742]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [edi+314941]
    fld1
    fldz
    fdiv st1, st0
    mov bx, [esi+ebp*8-81792]
    add eax, [esi+4]
    fild dword [dword 1336103]
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:edi*8-8971794]
    int 49
    dw 0x8D5
    jmp dword far [ds:ebp*8+1569192]
b42:
    mov bp, 0xA03D
    enter 0, 4
    lea bx, [edi]
    leave
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    imul word [gs:esi-1349189]
    and cx, [esi-4093]
    mov bx, x107
    call bx
    jmp strict near x108
x107:
    mov ebx, 0x14BA32
    a32 xlatb
    mov cl, 1
    shl di, cl
    mov eax, 0xC8A6
    mov dl, [gs:bx+si-22212]
    pop si
    jmp si
x108:
    push word 0xEF
    pop ds
    push word 0xF7
    pop ss
    mov esp, 0x45E65FD7
    push si
    pop ax
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    pop word [ds:bp-14477]
    call strict near x109
    jmp strict near x110
x109:
    mov ax, [ss:bx-19047]
    mov bx, 0x5AA8
    xlatb
    xchg ch, [ss:bx-9406]
    ret
x110:
    int 49
    dw 0x8C5
    jmp dword 0x63:b43 + 0x10000
BITS 32
b43:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push edx
    pop esi
    mov esi, 0xF001
    mov edi, 0x151001
    mov ecx, 9
    rep lodsd
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x111:
    int 0x80
x112:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    or ax, [ds:ebp*2-77944]
    int 49
    dw 0x8C5
    jmp strict near b44 + 0
    times 11 db 0xCC
b44:
    sbb bp, dx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x113:
    mov cr0, ebx
x114:
    adc dword [esi-61474], 531291528
    in eax, 0x53
    int 49
    dw 0x8D5
    mov edi, b45 + 0x20000
    jmp edi
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b45:
    bts dword [ss:ebx+esi*8-1821698], 14
    fadd qword [esi+ecx*4+2]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fsub dword [esi]
    mov ebx, [ecx+48114]
    push eax
    push edi
    mov edi, x115 + 0x0
    call edi
    jmp strict near x116
x115:
    mov bx, [ecx+61349]
    lea ecx, [ecx+3]
    add edx, [ss:ecx+32715]
    mov ecx, 0x152233
    ret 8
x116:
    int 49
    dw 0x8D5
    jmp strict near b46 + 0
b46:
    mov sp, [es:ecx+257787]
    push eax
    pop ebx
    push word 0xD7
    o16 pop es
    mov ebp, [gs:ecx-1066956]
    btc dword [ds:ecx*4-5478564], 15
    mov word [fs:ecx+19917], 0xFFFF
    xor dx, dx
    div word [ss:ebp+ebp*8-12763257]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    or [fs:ecx+99194], ax
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xDBF1
    xchg sp, cx
    push dword [ebp-1413181]
    pop dword [esi-36905]
    xor bx, -31
    int 49
    dw 0x8C5
    jmp dword far [fs:ebp+303404]
    times 5 db 0xCC
    times ((((0x1000 - 30 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 30 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b47:
    and bx, dx
    adc dx, 22
    mov bl, [ds:bp+si+20473]
    push word [es:bp+si+12241]
    mov [ds:bp+si-28652], cx
    fdivr dword [ebp-1418054]
    mov cl, 1
    rol esi, cl
    int 49
    dw 0x8D5
    jmp strict near b48 + 0
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b48:
    mov dx, 0x32B
    out dx, eax
    fild dword [ds:ebp+ebp*8-12746816]
    fxtract
    fstp qword [gs:bp-5833]
    fstp dword [dword 34575]
    jge strict near x117
    mov cx, [bp+4038]
x117:
    fnclex
    fldcw word [fs:ebp+303410]
    fldz
    fldz
    fdivp st1, st0
    cmp bp, [bp-26556]
    cmp dh, dl
    fxch st1
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:ebp+287028]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [word 45068]
    add edx, 72
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    setnp ah
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [ds:bp-28682], 23
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0
x118:
    idiv ecx
x119:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    add edi, 0
    rcr dword [gs:bp+18736], 1
    mov si, 0xD935
    mov di, 0xE001
    mov cx, [fs:dword 1716543]
    gs repe cmpsw
    int 49
    dw 0x8D5
    jmp dword 0x63:b49 + 0x30000
    times 12 db 0xCC
BITS 32
b49:
    int 54
    fldz
    fstp st0
    int 54
    fst dword [ebp-1361993]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ax, 16384
    mov ecx, 9
x120:
    test edx, ebp
    or eax, eax
    loop x120
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    sub ebp, 69
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x148002
    sbb ecx, [ecx+32776]
    int 49
    dw 0x8D5
    jmp dword far [fs:esi+esi*4-5000905]
    times 1 db 0xCC
BITS 16
b50:
    mov [es:si+28671], ebp
    lfs di, [fs:esi+381253]
    mov word [esi-1310708], -100
    mov sp, 0x3FCB
    lea esp, [esp+2]
    mov bx, [fs:esi*2-1027766]
    int 49
    dw 0x8D5
    jmp word far [gs:esi*4-5055873]
b51:
    movzx esi, byte [esi-1310656]
    fild qword [bx+124]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xEF9C
    xlatb
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov dl, [bx+di-3998]
    fcomp qword [ss:di-12328]
    mov cx, 20
x121:
    cmp bp, bp
    adc bx, [ss:word 4043]
    mov [dword 49156], ax
    mov [word 20479], ch
    loop x121
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0x5FDF
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp+4]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    jnz strict near x122
    mov di, [gs:dword 301710]
    lea edx, [word 61436]
    mov di, 1828
    bts word [es:di+30939], di
x122:
    shrd bp, ax, 4
    int 49
    dw 0xC5
    mov dx, b52
    jmp dx
    times 11 db 0xCC
b52:
    fnstenv [es:word 40952]
    fldenv [es:word 40952]
    mov di, 0x9FF8
    mov cx, 7
    mov eax, 0xFFFF
    rep stosd
    test word [dword 40996], 6234
    fnclex
    fldcw word [gs:dword 293520]
    fldpi
    fldpi
    fmulp st1, st0
    cmc
    mov dword [di-24592], -50
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    sub cx, -4096
    fchs
    fstp st0
    fnclex
    fldcw word [gs:dword 318099]
    cbw
    imul bp
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x801
    jmp word far [gs:dword 301717]
    times 14 db 0xCC
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b53:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    add di, -4
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x2
    fldpi
    fcos
    fstp st0
    cmpxchg [di-4113], ax
    push word 0x2F
    pop ds
    int 49
    dw 0x8D5
    jmp word far [dword 3617230360]
    times 3 db 0xCC
b54:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    and word [es:di+8176], 29835
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x35B
    in eax, dx
    mov ah, 151
    sahf
    push edx
    movzx ebx, byte [es:di-4113]
    int 49
    dw 0x8D5
    jmp dword 0x53:b55 + 0x20000
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b55:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [fs:1335293]
    btc dword [3616988334], 1
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebp, -43
    jo strict near x123
    mov dx, [3617002662]
    add ebx, 4
    mov word [3616939192], 23717
x123:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xFF
    mov ss, ax
    mov esp, 0x70672FE0
    pushad
    popad
    inc eax
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    jbe strict near x124
    mov dword [3616988341], 177413763
x124:
    fnclex
    fldcw word [3617213980]
    fldz
    fldz
    fdivp st1, st0
    fstp qword [3616951477]
    fstp st0
    fnclex
    fldcw word [ds:3617213982]
    add eax, 4096
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    lock sub [es:1243], edx
    int 49
    dw 0x8D5
    jmp dword 0xB3:b56
    times 3 db 0xCC
BITS 16
b56:
    sbb si, 2
x125:
    mov edx, dr6
    times 13 db 0xCC
x126:
    push bx
    call strict near x127
    jmp strict near x128
x127:
    inc byte [es:di-6909]
    adc di, bx
    mov si, [dword 3617238560]
    ret 2
x128:
    fcomp dword [dword 3616906422]
    mov ax, [dword 3616963758]
    les ebp, [ds:dword 3617230370]
    mov byte [gs:si+3441], 26
    fbld tword [fs:ebp+1343225]
    fstp st0
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fsqrt
    fstp st0
    cmp [gs:word 2357], ax
    lea si, [ebp+1325571]
    int 49
    dw 0x8D5
    push word 0xAB
    push word b57
    retf
    times 5 db 0xCC
b57:
    cmp [ds:ebp*2-678061384], bp
    movsx edi, cx
    jnp strict near x129
    mov [ds:ebp-678069321], edx
    mov bp, [ds:ebp*4-677967687]
x129:
    and bx, [gs:word 35128]
    int 49
    dw 0x8C5
    jmp strict near b58 + 0
    times 18 db 0xCC
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b58:
    movzx ecx, byte [gs:si-12841]
    mov bp, 0x2FE2
    enter 8, 2
    leave
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x130:
    mov [ss:dword 0xFFFFFFF0], esi
x131:
    add esi, 16384
    mov di, 0xFFFF
    xor bx, 12155
    mul word [gs:di+2361]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [dword 3616909587]
    push dword 0x14BFF8
    call dword 0xDB:0xD7CE86F8
    jbe short x132
    mov [dword 3617004722], esi
x132:
    int 49
    dw 0x8D5
    jmp dword 0x53:b59 + 0x20000
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b59:
x133:
    int 0x40
x134:
    push ebx
    push dword 0x150FF8
    call dword far [gs:293545]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [3616922802]
    mov edi, 0x156000
    push edi
    call dword far [edi-679129554]
    mov eax, 0x155020
    and bp, -86
    cmp edi, 1
    int 49
    dw 0x8D5
    jmp strict near b60 + -131072
    times 8 db 0xCC
b60:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    push word 25426
    call dword far [edi-679137739]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fbstp  [es:edi-69632]
    jnc strict near x135
    sub cx, si
    sbb edx, ebp
    adc [edi-679433034], ebp
x135:
    mov edi, [3617230398]
    int 49
    dw 0x8D5
    push dword 0x3212
    push dword 0x53
    push dword b61 + 0x0
    iretd
    times 4 db 0xCC
b61:
    fldpi
    fcos
    fstp st0
    mov ebx, 0xD795EB33
    xlatb
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    mov cx, 1
    sar word [ds:ebx*4+2034139106], cl
    sti
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fnstcw word [edi-679359876]
    push word 0x2F
    o16 pop fs
    lfs ebx, [gs:edi-1094966]
    mov [ebx-678046682], ecx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x136:
    les ebx, [ds:ebx*4-677745587]
x137:
    int 49
    dw 0x8C5
    jmp strict near b62 + 196608
    times 5 db 0xCC
b62:
    fild word [es:edi-81914]
    fild word [ebx-678069192]
    fprem1
    fstp st1
    fstp tword [ds:edi-679359313]
    push ebx
    mov ebp, 0x159ECD
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cbw
    push ebx
    pop ecx
    call dword far [edi-679133611]
    int 49
    dw 0x8C5
    push dword 0xBB
    push dword b63
    retf
    times 8 db 0xCC
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b63:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x2000
    fnstsw ax
    and ax, 0x38FF
    mov cx, 5
x138:
    or dx, [ebx-677991372]
    mov ax, [gs:bx+di+22711]
    loop x138
    mov cx, 0x9002
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x139:
    sub bx, [gs:word 6456]
    dec word [dword 3617012339]
    xor bl, [gs:word 14647]
    loop x139
    jecxz x140
    movzx edi, word [dword 3617000630]
x140:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 7
    ror byte [dword 3617000662], cl
    int 49
    dw 0xC5
    mov bp, b64
    jmp bp
    times 19 db 0xCC
b64:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    or ebp, [fs:dword 4057015074]
    call dword far [dword 3617222233]
    jmp strict near x142
BITS 32
x141:
    sub word [3616995214], 28680
    mov di, 0x2FFF
    xor cl, [3616980150]
    and esi, [fs:4056965918]
    retf
BITS 16
x142:
    add sp, 32
    pushad
    popad
    mov cx, 0x4FFC
    lss esp, [dword 3617214049]
    lea esp, [esp+4]
    int 49
    dw 0x8D5
    jmp dword 0x63:b65 + 0x20000
    times 18 db 0xCC
BITS 32
b65:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x7F
    pop es
    cbw
    fldpi
    push word -5
    push dword [3616910510]
    pop dword [3616996566]
    test [3616955575], cl
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    sub [fs:4056961827], dh
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [3616971960], cl
    push ebp
    mov esi, [fs:4056945452]
    pop edx
    int 49
    dw 0x8D5
    jmp strict near b66 + -65536
    times 20 db 0xCC
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b66:
    lfs esi, [3617238633]
    sbb edx, eax
    fistp qword [esi+esi*2-678049353]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    or dword [esi-678031434], -70
    dec eax
    smsw word [gs:90364]
    js strict near x143
    mov ebx, 0xD796F3B0
    xlatb
    mov word [es:esi+1359615], 7379
    mov ecx, [fs:ebx+678024921]
x143:
    int 49
    dw 0x8D5
    push dword b67 + 0x30000
    ret
    times 6 db 0xCC
b67:
    mov word [esi+esi*8-677985345], -90
    cmc
x144:
    fld dword [ss:dword 0x10000]
x145:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [esi-678003753]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0x158FF8
    or [eax-679412548], dh
    add sp, -14
    pop dword [eax-679392069]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 2
    rol dword [3616914646], cl
    int 49
    dw 0xD5
    push dword b68 + 0x0
    ret
b68:
    mov bx, 0x8000
    inc word [eax+eax*8-690700438]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    ja short x146
    mov ebp, 0x159FF8
x146:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x7F
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    push dword b69 + 0x0
    ret
b69:
    btc dword [3616904078], 30
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    or ecx, 4096
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    lea edx, [eax*8-689292038]
    mov [3616947381], bp
    int 49
    dw 0x8C5
    jmp dword [eax-679158153]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b70:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, x147 + 0x30000
    call esi
    jmp strict near x148
x147:
    mov [edx+20472], edi
    xor edx, [3616980150]
    adc ax, [3616909505]
    mov ebx, [3617222259]
    pop edx
    jmp edx
x148:
    mov sp, [ds:ebx*8-688664841]
    push dword [fs:ebx-1320993]
    pop dword [ebx-679426878]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    bts ebp, 13
    mov ecx, [3616968217]
    push ebp
    push ebp
    call strict near x149 + -65536
    jmp strict near x150
x149:
    mov ebp, [ebx-679119223]
    ret 8
x150:
    mov [ebx-679373618], edx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ds:3616951923], 1044083341
    fld qword [ds:ebx-679353146]
    mov eax, [3616980151]
    les dx, [es:ebp+258503]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    shrd edi, edx, 1
    int 49
    dw 0xC5
    jmp strict near b71 + -131072
b71:
    stc
    imul esi, [ebp-1370128]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebp, 7
    jz strict near x151
    mov [3616996566], bh
    mov [ebp-1372128], ecx
    dec ebx
x151:
    mov ecx, 20
x152:
    xor [es:ebp-55312], dx
    xor edi, [es:ebp+40960]
    loopne x152
    mov eax, [3617222273]
    mov ax, [es:ebp+ebp*8-10792497]
    bswap eax
    test esi, -4
    int 49
    dw 0x8C5
    jmp dword far [3617230471]
    times 14 db 0xCC
b72:
    push dword 0x5B
    pop gs
    fstp tword [es:eax-723432712]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [3617008818]
    inc di
    dec dword [gs:eax-723449086]
    push dword 0x32D2
    popfd
    add edi, -4
    lfs dx, [ds:eax*2-2127281011]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0xD7958CAE
    mov ebp, 0x1FFF
    mov ecx, 2
x153:
    mov dword [ebp+8], 0x55
    add edi, 4
    add ebp, 4
    dec ecx
    jnz strict near x153
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0xF600
    int 49
    dw 0x8D4
    jmp strict near b73 + 65536
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b73:
    mov dx, [edi+328157]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    jge strict near x154
    mov [ecx+ebp*4-678048116], ebp
    mov [fs:ecx*4+1343496], dx
x155:
    mov bx, [ss:dword 0xFFFFFFF0]
    times 8 db 0xCC
x156:
x154:
    mov di, [ds:ebx*2-678092618]
    xor ebx, edx
    int 54
    fld qword [3616885934]
    xadd [ds:ecx*2-677973603], ebp
    int 49
    dw 0x8D5
    jz strict near b74 + 65536
    jnz strict near b74 + 65536
b74:
    int 54
    fidiv dword [ecx-678028110]
    xadd [ecx-677979571], edx
    mov esi, 0xD7970CCE
    mov edi, 0x15801D
    mov ecx, 7
    std
    repne scasd
    cld
    neg dword [gs:esi+679396042]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push sp
    pop di
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fld st0
    db 0x66
    enter 16, 0
    mov [esi-117941], ecx
    db 0x66
    leave
    sub [esi+esi*4-1583100728], bl
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [esi+esi*8+1128765848]
    mov ecx, [3617000778]
    int 49
    dw 0x8D5
    jmp dword 0x53:b75 + 0x30000
    times 4 db 0xCC
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b75:
    movzx edi, byte [esi+12]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [esi+3]
    push dword 686735081
    xadd [3616914100], si
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    sar dword [3617004726], 1
x157:
    les esi, [3617214101]
x158:
    int 49
    dw 0x8C5
b76:
    sar byte [3616947384], 6
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fst qword [gs:1409024]
    mov ebp, 0x151950
    mov dx, 0x36F
    out dx, al
    int 49
    dw 0xC5
    push dword b77 + 0x0
    ret
    times 23 db 0xCC
b77:
    cmp ebx, edi
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lea esi, [ebp-1343840]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ecx, bx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    setge bh
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmc
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 43
    bt dword [esi-678067006], ebp
    int 49
    dw 0x1
    jmp strict near b78 + 65536
b78:
    movsx eax, word [ebp+49109]
    sar word [esi-678046530], 1
    mov dx, 0x4CBE
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi-678062910], edi
    mov dword [3616967858], 0x501BC3E1
    xor edx, edx
    div dword [edx+edx*8-677999438]
    int 49
    dw 0x0
    jmp dword 0xF3:b79 + 0x30000
b79:
    push ecx
    push ebp
    call strict near x159 + -65536
    jmp strict near x160
x159:
    and ebx, esi
x161:
    int 0x8
x162:
    ret 8
x160:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 4
    bt dword [gs:esi+1439724], esi
    or dword [esi+esi*8-677964507], 0x8000
    bsr edx, [esi-677964475]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [esi-677989384]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [ds:ebp-677974893]
    int 49
    dw 0x40
    push dword b80 + 0x20000
    ret
b80:
    lgs ax, [3617222300]
    popad
    fldz
    int 54
    fldpi
    fnclex
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x163:
    mul word [ss:dword 0x10000]
x164:
    int 49
    dw 0x40
    jmp dword [3617230498]
    times 14 db 0xCC
    times ((((0x1000 - 24 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 24 - ($ - $$)) & 0xFFF) : 0) nop
b81:
    push dword [3617007671]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0x140000
    mov ecx, 0x156001
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x165
    mov dword [ecx-679424811], 152482216
x165:
    o32 fnsave [ds:eax*8-688530262]
    o32 frstor [gs:eax+40948]
    mov edi, 0x149FF4
    mov ecx, 27
    mov eax, 0xFFFF
    rep stosd
    int 49
    dw 0x40
    cmp ecx, eax
    jc strict near b82 + -196608
    jnc strict near b82 + -196608
    times 7 db 0xCC
b82:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x4CB2
    enter 0, 0
    leave
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 126
    aam
    call strict near x166 + 0
    jmp strict near x167
x166:
    mov edi, [fs:ecx+1623358]
    or byte [fs:edi+41318], 126
    ret
x167:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    cmp si, bx
    daa
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fldl2e
    fninit
    int 49
    dw 0xD5
    jmp dword 0xB3:b83
    times 22 db 0xCC
BITS 16
b83:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 1
x168:
    xor bx, dx
    mov [dword 3616996534], al
    mov bx, [gs:dword 1342273]
    loopne x168
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x169:
    inc word [dword 3616923375]
    cmp ebx, ecx
    adc [ss:word 40952], ebp
    add bp, [dword 3616976054]
    loop x169
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov [dword 3617008822], bx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    ja strict near x170
    mov dword [ss:word 45052], 211992888
    sidt [dword 3616971946]
x170:
    jz short x171
    mov di, 0x1B
x172:
    mov ds, di
x173:
x171:
    push bp
    call strict near x174
    jmp strict near x175
x174:
x176:
    db 0xF0
    add edx, [ss:word 32760]
x177:
    xadd [fs:dword 1437695], si
    ret 2
x175:
    popaw
    xor [gs:dword 1384450], ax
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x178:
    test [ss:dword 0x10001], dx
x179:
    int 49
    dw 0x8C5
    jmp word 0xAB:b84
    times 16 db 0xCC
b84:
x180:
    invlpg [dword 3616951510]
x181:
    mov di, 1
    mov fs, di
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x182:
    imul bx, [fs:dword 4]
x183:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [ss:word 16392]
    movsx eax, word [dword 3616959668]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sub di, [dword 3616881846]
    mov ds, word [dword 3617222314]
    push ax
    push dx
    call word [es:dword 1667574]
    jmp strict near x185
x184:
    and ax, [es:dword 1435169]
    ret 4
x185:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    lock xadd [word 45007], bp
    mov byte [gs:dword 1423344], 79
    int 49
    dw 0x8D5
    jmp dword 0x63:b85 + 0x10000
    times 16 db 0xCC
BITS 32
b85:
    mov esi, [es:1422598]
    mov cx, 0xF
    mov fs, cx
    push esi
    call dword [fs:1643003]
    jmp strict near x187
x186:
    mov ebx, 0xDF4C
    xlatb
x188:
    db 0xF0
    inc ecx
x189:
    ret 4
x187:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0
x190:
    div ecx
x191:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x6000
    pop sp
    push dword -14
    xor ecx, [ebx]
    lea edi, [ebx+1360358]
    fild word [edi-1360226]
    lea esp, [esp-1]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    ficomp word [edi-1360362]
    int 49
    dw 0x8C5
    jmp dword [es:edi+241872]
    times 8 db 0xCC
b86:
    adc ebx, esi
    mov dword [es:1380384], 1847197606
    mov ax, [fs:edi+edi*2-2842874]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov ss, word [fs:edi+225494]
    mov sp, 0x8FF3
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    pop si
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [es:edi-37172]
    mov fs, word [gs:edi*4-4018875]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edi-1372511], ecx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    xor edi, [edi-1388902]
    mov ecx, 0
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x192:
    div ecx
x193:
    int 49
    dw 0x0
    jmp strict near b87 + 0
    times 8 db 0xCC
b87:
    sub ecx, -4
    movzx ebx, bl
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 2
x194:
    push dword 5
x195:
    mov sp, 0x8FF3
    push ebp
    mov eax, [fs:ecx+1544187]
    pop ecx
    int 49
    dw 0x8D5
    jmp strict near b88 + 65536
    times 23 db 0xCC
b88:
    call word 0xEB:0xB2DF
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    cmp eax, 2
    xchg dh, [65486]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push sp
    pop di
    mov sp, 3
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x196:
    push dword 5
x197:
    mov sp, 0x8FF3
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x198:
    cmp [ss:dword 0x80000000], ax
x199:
    int 49
    dw 0x8D5
    jmp strict near b89 + 131072
b89:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 1
x200:
    and [fs:1339392], edi
    mov [gs:1403399], esi
    sbb esi, [es:1433602]
    loop x200
    add ebp, [45006]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [es:ecx+1667599]
    fldpi
    fldpi
    fmulp st1, st0
    xor dl, bl
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    cmp esi, eax
    aaa
    mov cx, 0xE65
    fild dword [ecx+53610]
    fstp st0
    fstp st0
    fnclex
    fldcw word [es:ecx+1639340]
    push ebp
    push edx
    call dword far [gs:ecx*2+1660236]
    jmp strict near x202
x201:
    mov edi, [gs:ecx*2+1652050]
    retf 8
x202:
    cmpxchg [ecx+2], bh
    int 49
    dw 0x8D5
b90:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0xD0
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov bh, [edi+edi*4-6965577]
    or ebp, edi
    and [40233], dl
    mov [ds:edi*8-11144916], si
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [es:ecx+1667408]
    push esi
    pop edi
    int 49
    dw 0x8C5
    jmp dword [fs:ecx+1651026]
b91:
    call dword [gs:ecx+ecx*2+1666998]
    jmp strict near x204
x203:
    movsx ebx, byte [ecx+61182]
    or ch, [gs:ecx+1425208]
    ret
x204:
    call word far [fs:1667626]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [es:1409024]
    mov esi, 0xAFC7
    mov edi, 0x14D000
    mov ecx, 1
    rep stosd
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xAFF3
    enter 8, 4
x205:
    mov [cs:0x2174], eax
    times 19 db 0xCC
x206:
    leave
    test ebp, 4096
    mov bx, [gs:1400830]
    mov edi, [gs:1651246]
    int 49
    dw 0x8C5
b92:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x207
    mov [29764], bl
x207:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x73
x208:
    mov ds, di
x209:
    mov ds, word [es:edi+348608]
    push di
    push word 14773
    call word 0x117:0x2DD2
    mov sp, 3
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x210:
    push dword 5
x211:
    mov sp, 0xAFF3
    fild qword [ds:esi*2+1245302]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    test bx, bp
    fnclex
    fldcw word [gs:ecx+1643061]
    fldz
    fldz
    fdivp st1, st0
    xor [esi+1382746], edx
    fldcw word [ecx+1659447]
    fstp st0
    fstp st0
    fnclex
    fldcw word [es:edi+356806]
    mov dword [ecx+1363968], 0x7
    xor edx, edx
    div dword [esi+ecx*2+1318969]
    int 49
    dw 0x0
    cmp esi, edx
    js strict near b93 + 65536
    jns strict near b93 + 65536
    times 5 db 0xCC
b93:
    cmp byte [esi+1273913], 68
    js short x212
    bswap ecx
x212:
    call word 0xD3:0x71CE
    mov esi, 0x143FFF
    mov edi, 0x15A003
    mov ecx, [es:edi+ecx*2+250424]
    repne scasb
    rcl dl, 7
    lahf
    mov bx, 0x7F
    mov gs, bx
    int 49
    dw 0xD5
    jmp strict near b94 + 65536
b94:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [1667647]
    pushaw
    popaw
    aaa
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fidiv word [esi+132]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bx, cx
    mov ebx, 0x157FFA
    mov edx, 0x152FF8
    mov ecx, 2
x213:
    fild dword [ebx+8]
    fistp dword [edx+1]
    movzx eax, byte [ebx]
    add ebx, 4
    add edx, 4
    dec ecx
    jnz strict near x213
    int 49
    dw 0x8D4
    jmp strict near b95 + 65536
b95:
    push bx
    push word 29224
    call dword 0x117:0xDA24DDC6
    bt eax, 13
    cmp ebp, 17
    jbe strict near x214
    lock cmpxchg [1327115], al
x214:
    lea edi, [esi]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push ebp
    push dword 0x153000
    call word 0x10F:0xA6B1
    int 49
    dw 0x8D5
    jc strict near b96 + 131072
    jnc strict near b96 + 131072
b96:
    shr eax, 20
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    inc ecx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, [ds:ebx*2-1503237]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push esi
    mov esi, x215 + 0x0
    call esi
    jmp strict near x216
x215:
    mov dx, 0x4001
    mov ebx, [ebx+ebx*2-2575810]
    mov edx, [edi+315977]
    ret 4
x216:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push ebx
    push edx
    call dword 0x63:x217 + 0x10000
    jmp strict near x218
x217:
    mov edi, [1404920]
    mov ebx, 0x140088
    xlatb
    retf 8
x218:
    mov cl, 5
    shl byte [edx+6836], cl
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    movsx esi, bl
    mov ebp, 0xE586C000
    xchg esp, ebp
    push sp
    pop ax
    sub edi, [ebx+20913]
    sbb esi, edi
    push bp
    push word 24435
    call dword 0xE3:0x59F66D30
    int 49
    dw 0x8D5
    jc strict near b97 + 65536
    jnc strict near b97 + 65536
b97:
    fdivr dword [gs:edx+12]
    db 0x66
    str di
    db 0xD4, 0x95
    int 52
    js strict near x219
    mov word [ds:1372158], 16293
x220:
    call dword 0x2:0x0
x221:
x219:
    ficom dword [1372159]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xEF
    o16 pop fs
    cmpxchg [ebx+120099], ax
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jns strict near x222
    mov ebx, [1372158]
x223:
    inc dword [ss:dword 0x20000]
    times 3 db 0xCC
x224:
x222:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    lfs esi, [edx+270926]
    int 49
    dw 0x8D5
    jmp dword 0x63:b98 + 0x0
b98:
    push edi
    push dword 0x159000
    call word 0x10F:0x108F
    push dword [esi+1356875]
    lea ebp, [edx+20481]
    add dword [edx+8], 28
    mov dword [ds:ebp*8-9723892], 297215510
    cmp [1355780], bh
    jg strict near x225
    shl eax, 1
x225:
    shrd edx, ebx, 4
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:ebp+esi*4+36873], bl
    int 54
    fnstcw word [fs:ebp+esi*8-1376245]
    int 49
    dw 0xC5
    jmp strict near b99 + 131072
    times 18 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b99:
    mov ecx, 9
x226:
    mov esi, [ds:ebp-12279]
    movsx ax, byte [ds:1392771]
    cmp edi, esi
    adc [ds:ebp+32766], edi
    loopne x226
    btc dword [gs:ebp+ebp*4-5570555], 5
    mov [ds:ebp*8-9713672], bp
    sbb bp, [ds:ebp*8-9748469]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push eax
    push dword 0x15C000
    call dword 0x10F:0x34B52DA2
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fld tword [1314807]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    lss sp, [1659479]
    popad
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [1391653], esi
    cwde
    lock adc dword [1439850], 1989063286
    int 49
    dw 0x8D5
    jmp strict near b100 + -65536
    times 10 db 0xCC
b100:
    lahf
    xor ebp, [1413117]
    dec dword [1396736]
    mov cx, 0x87F0
    sar byte [1347584], 1
    push word 0x5B
    o16 pop ss
    mov esp, 0x175004
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    rol ax, 6
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 1
    ror ebx, cl
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    jmp dword far [1651291]
    times 17 db 0xCC
BITS 16
b101:
    mov ebp, 0x175004
    db 0x66
    enter 4, 1
    xchg bl, [ebp-94208]
    db 0x66
    leave
    mov [fs:bp+4092], dl
    or bh, ah
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    lea bx, [bp-28452]
    sbb cx, [fs:bp-16356]
    push word 0xCF
    pop fs
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [ebp-130912]
    mov ebp, [ss:ebp+123485]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x227:
    int 0x1
    times 11 db 0xCC
x228:
    int 49
    dw 0x8D5
    jmp dword 0xAB:b102
    times 13 db 0xCC
b102:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    sub cx, bp
    sub ecx, [ebp+81920]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [fs:bx+20372], 92
    fldpi
    sub [ds:ebp+ebp*4-5207882], si
    int 49
    dw 0x8D5
    jmp word 0xBB:b103
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b103:
    dec di
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x141FFF
    mov edi, 0x14AFF0
    mov ecx, 8
    a32 rep movsw
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    inc dword [fs:word 20480]
    call word far [ebp+336493]
    jmp strict near x230
x229:
    or [dword 1414116], edx
x231:
    bts word [fs:word 0xFFFF], 3
x232:
    retf
x230:
    mov ah, 165
    sahf
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
x233:
    int 0x37
x234:
    int 49
    dw 0x8D5
    jmp strict near b104 + 0
b104:
    mov cx, [ss:dword 1417214]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x30D
    in ax, dx
    add bp, [fs:bp-32696]
    xadd [fs:si+4], di
    sub [fs:si+1], ebx
    call dword far [esi+324186]
    inc ax
    or [fs:si+16], bp
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    sbb [fs:word 24575], bp
x235:
    cmpxchg [fs:dword 0x11908], si
x236:
    int 49
    dw 0x8D5
    jmp dword far [esi+332384]
    times 2 db 0xCC
    times ((((0x1000 - 29 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 29 - ($ - $$)) & 0xFFF) : 0) nop
b105:
    movsx ebp, word [fs:word 6128]
    jz strict near x237
    and [fs:bx+si+22538], ax
x237:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xFFE
    clc
    jcxz x238
    movsx ecx, byte [gs:esi+102581]
x238:
    cli
    sti
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x152000
    mov edi, 0x15AFFF
    mov ecx, 100
    a32 rep movsb
    push word 0x9F
    pop ds
    int 49
    dw 0x8C5
    jmp strict near b106 + 0
    times 19 db 0xCC
b106:
    push dx
    call strict near x239
    jmp strict near x240
x239:
    sbb cx, bp
    ret 2
x240:
    fxam
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    shrd dword [bx+si-20833], ecx, 4
    fldcw word [ds:edi*4-5375453]
    push word 3
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    push ax
    call dword 0xA3:x241
    jmp strict near x242
x241:
    or word [bx+di+20445], 0x4
    bsr bx, [bx+di+20445]
    lea si, [esi-1333005]
    o32 retf 4
x242:
    mov edi, 0x156024
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    add edi, 0
    aaa
    int 49
    dw 0x11
    jmp dword 0xB3:b107
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b107:
    o16 fnsave [si-4144]
    o16 frstor [di+22787]
    mov edi, 0x154FF0
    mov ecx, 27
    mov eax, 0xFFFFFFFE
    a32 rep stosd
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xC3F3
    add [bx+di-9000], cx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    and ebx, [di+30971]
    sub [edi-1345321], bp
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jz strict near x243
    mov bp, 0xC3
x244:
    mov fs, bp
    times 18 db 0xCC
x245:
    adc byte [ecx+31031], 104
x243:
    add ah, [si+6602]
    mov [di+25183], eax
    int 49
    dw 0x8D5
    js strict near b108 + 0
    jns strict near b108 + 0
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b108:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    inc dword [ecx+64]
    mov esp, [ecx+edi*2-2483460]
    db 0x66
    enter 8, 0
    mov [ds:bp+di+14755], ecx
    db 0x66
    leave
    mov esp, [ds:edi*4-5285304]
    pushfw
    popfw
    jge strict near x246
    mov [di-20556], dl
    shld word [di-20570], dx, 1
    mov cx, [fs:di-26935]
x246:
    push ebp
    push dword 0x15A002
    call word 0x10F:0x28D5
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    push ebp
    mov edi, 0x152FFE
    push edi
    call dword 0x10F:0xA12EEE18
    int 49
    dw 0x8D5
    jmp dword far [edi-1070146]
    times 15 db 0xCC
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b109:
    fild dword [gs:edi-43022]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [ds:esi*4-5707779]
    lgs ecx, [es:edi*8-9448805]
    lfs eax, [ss:esi+239930]
x247:
    les edx, [ds:esi*4-5392782]
x248:
    fninit
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x141003, 0xFFFFF, 0xF2, 0xC
    DESC 0xBFF22EB9, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0x287EC34A, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xE448CDE, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x140000, 0xFFFFF, 0xF2, 0xC
    DESC 0x1417BA, 0xFFFFF, 0xF3, 0xC
    DESC 0x1496C9, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x14708D, 0xFFFFF, 0xF3, 0xC
    DESC 0x153710, 0xFFFFF, 0xF3, 0xC
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
    DESC 0x140000, 0xFFFF, 0xF2, 0x0
    DESC 0x150000, 0xFFFF, 0xF2, 0x0
    DESC 0x16FF00, 0xFFFF, 0xF3, 0x0
    DESC 0x170010, 0xFFFF, 0xF2, 0x0
    DESC 0x148000, 0xFFFF, 0xF2, 0x0
    DESC 0x140031, 0xFFFF, 0xF3, 0x0
    DESC 0x170000, 0xFFFF, 0xF2, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
fttab:
    dw x13, x14
    dw x16, x17
    dw x20, x21
    dw x22, x23
    dw x31, x32
    dw x34, x35
    dw x44, x45
    dw x46, x47
    dw x55, x56
    dw x57, x58
    dw x62, x63
    dw x68, x69
    dw x73, x74
    dw x75, x76
    dw x80, x81
    dw x84, x85
    dw x92, x93
    dw x94, x95
    dw x97, x98
    dw x99, x100
    dw x111, x112
    dw x113, x114
    dw x118, x119
    dw x125, x126
    dw x130, x131
    dw x133, x134
    dw x136, x137
    dw x144, x145
    dw x155, x156
    dw x157, x158
    dw x161, x162
    dw x163, x164
    dw x172, x173
    dw x176, x177
    dw x178, x179
    dw x180, x181
    dw x182, x183
    dw x188, x189
    dw x190, x191
    dw x192, x193
    dw x194, x195
    dw x196, x197
    dw x198, x199
    dw x205, x206
    dw x208, x209
    dw x210, x211
    dw x220, x221
    dw x223, x224
    dw x227, x228
    dw x231, x232
    dw x233, x234
    dw x235, x236
    dw x244, x245
    dw x247, x248
ktab:
    times 32 db 0
    dw 0x37B
    times 4061 db 0
    dw 0x37F
    times 3 db 0
    dw 0x37F
    dw 100
    dw 199
    times 1 db 0
    dd 0xD00C
    dw 0xC7
    dd 16
    dd b2 + 0x10000
    dd x18 + 0x10000
    dd 0x1006D
    dw 0xA3
    dw 0x37F
    dw 0x37E
    times 3 db 0
    dw 0x37F
    dd 0x1418FB
    dd x25 + 0x30000
    dd 8
    dw 0x4
    times 1 db 0
    dd 0x143FFA
    dd 0x143FF2
    dd 0x14406A
    times 2 db 0
    dw 0xD3
    dd b12 + 0x20000
    dd 0x153271
    times 1 db 0
    dd 0x15D03B
    dw 0x1F
    times 2 db 0
    dd b15 + 0x30000
    times 1 db 0
    dd 33
    dw 0x1FF8
    dd b17
    dw 0xAB
    dw 0x9F73
    dw b18
    dw 0xBB
    dd 7
    dd 0xA9FEE2AF
    dw 0x107
    times 1 db 0
    dd 0xDFD0
    dd 0xFF
    dw 0x0
    times 3 db 0
    dd x49 + 0x0
    dw 0xF3
    times 2 db 0
    dw 0xCFFD
    dw b22
    dd b23 + 0x20000
    dw 0x63
    dd b24 + 0x20000
    dd 0xFFFFFFFE
    dw 0x1B
    dd 0x15C004
    dd 1
    times 3 db 0
    dd b26 + 0x0
    times 1 db 0
    dd b27 + 0x20000
    dw 0x37
    times 3 db 0
    dd x64 + 0x10000
    dw 0xBF
    dw b29
    dw 0xA910
    dw 0x13
    times 2 db 0
    dw b31
    dd b32 + 0x30000
    dw 0x63
    times 2 db 0
    dd x82 + 0x30000
    dw 0xF3
    dw 0x1020
    dd 0
    dd 7
    dd x87 + 0x0
    dw 0x63
    dd 0x15B01B
    dw 0x7F
    dd b38
    dw 0xB3
    times 3 db 0
    dw 0x7000
    times 2 db 0
    dd 8
    times 3 db 0
    dd b39
    dw 0xA3
    times 1 db 0
    dw 0x9965
    dw 0x10F
    times 2 db 0
    dd 0x155D61
    dw 0x5F
    dw 0x5002
    dd 0x27F0
    times 3 db 0
    dw 0x37B
    dw 0x37F
    dd b42
    dw 0xAB
    dw 0x4833
    dd 0x15B008
    dd b47
    dw 0xBB
    dw 0x37E
    dw 0x37F
    times 1 db 0
    dw 16
    dd b50
    dw 0xA3
    dw 0x8002
    dw 0xF
    times 3 db 0
    dw 0x9E5F
    dw b51
    dw 0xBB
    times 3 db 0
    dw 0xEFFC
    dw 0x35F
    times 1 db 0
    dw 0x37F
    dw b53
    dw 0xA3
    dw b54
    dw 0xAB
    dw 0x37E
    dw 0x37F
    dw 0x3FFD
    dd 0xFF
    dw 0x5B
    dd 0x65F7609C
    dw 0xDB
    dd 0x98B6EE6E
    dw 0x10F
    times 1 db 0
    dd 0xFC43B071
    dw 0xE3
    times 3 db 0
    dd 0x154FFE
    times 3 db 0
    dw 0xF7F
    dd 0x80
    dw 0x67
    dd 0x8000
    dw 0x13
    dd 0xE91144A5
    dw 0xEB
    dd x141 + 0x30000
    dw 0x53
    times 2 db 0
    dd 0xE586A00C
    dw 0xCF
    times 2 db 0
    dd 0xFF
    dw 0xF7
    dd b70 + 0x30000
    dd 0x14D7F0
    dw 0x8FFE
    dd 0x152000
    dw 0x1CAE
    dw 0xF
    dd 0x153FF0
    dw 0x332B
    dd b72 + 0x0
    dw 0x53
    dw 0xAA30
    dw 0x4F
    times 2 db 0
    dw 0x5CFD
    dd 0xFF
    dw 0x73
    times 1 db 0
    dw 0xD000
    dw 0x4F
    dw 0x77F
    dd b81 + 0x30000
    dd 0x14EE9A
    dw 0xF7
    dw x184
    times 3 db 0
    dd x186 + 0x30000
    times 3 db 0
    dd b86 + 0x0
    times 2 db 0
    dw 0xE7
    dw 0x8FF3
    times 1 db 0
    dw 0x57
    dw 0x35F
    dw 0x37F
    times 3 db 0
    dd x201 + 0x20000
    dw 0x53
    dd 0x154205
    dw 0xAFF3
    dd b91 + 0x20000
    dd x203 + 0x20000
    dw 0x397E
    dw 0x11F
    dd 0x14B07C
    times 1 db 0
    dw 0x5B
    dw 0x37E
    dw 0x37F
    dw 0x37F
    dd 1
    dd 0xE5866010
    times 1 db 0
    dd 0x1
    dd 0x14EFFE
    dd 0xFFFFFFFF
    dw 0xD7
    dw 0xB7F
    times 3 db 0
    dw 0x6000
    dw 0xCF
    dd b101
    dw 0xA3
    dd 0x142FF8
    dw x229
    dw 0xB3
    dd 0x7FB528FA
    dw 0xEB
    dd b105
    dw 0xAB
    times 3 db 0
    dw 0x37F
    times 3 db 0
    dd 0x143FE0
    dd 0x179006
    dd b109 + 0x30000
    dw 0xF3
    dd 0x287EFC8B
    dw 0xF7
    dd 0x144B0F
    dw 0xB7
    dd 0x80000000
    dw 0xC3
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
    mov dword [NGDT + 0xC0], 65535
    mov dword [NGDT + 0xC4], 13595392
    mov dword [NGDT + 0xC8], 65535
    mov dword [NGDT + 0xCC], 13597456
    mov dword [NGDT + 0xF0], 65535
    mov dword [NGDT + 0xF4], 13606672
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
    mov dword [NGDT + 0xA4], 64272
    mov dword [NGDT + 0xA8], 65535
    mov dword [NGDT + 0xAC], 64273
    mov dword [NGDT + 0xB0], 65535
    mov dword [NGDT + 0xB4], 64274
    mov dword [NGDT + 0xB8], 65535
    mov dword [NGDT + 0xBC], 64275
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
    mov dword [NIDT + 3 * 8], 0x530000 + ((l3i - $$ + 0x10000) & 0xFFFF)
    mov dword [NIDT + 3 * 8 + 4], 0x0000EE00 + ((l3i - $$ + 0x10000) & 0xFFFF0000)
    mov dword [NIDT + 4 * 8], 0x530000 + ((l3h - $$ + 0x30000) & 0xFFFF)
    mov dword [NIDT + 4 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x30000) & 0xFFFF0000)
    mov dword [NIDT + 50 * 8], 0x530000 + ((l3i - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 50 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x20000) & 0xFFFF0000)
    mov dword [NIDT + 51 * 8], 0x530000 + ((l3i - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 51 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x0) & 0xFFFF0000)
    mov dword [NIDT + 52 * 8], 0x530000 + ((l3h - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 52 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x0) & 0xFFFF0000)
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
    mov ecx, 72
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, KPHY
    mov ecx, 1192
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0xE3F337D0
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
x249:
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
    jb x249
    mov edi, 0x140
x250:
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
    jb x250
    mov edi, 0x16F
x251:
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
    jb x251
    mov edi, 0x170
x252:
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
    jb x252
    mov edi, 0x190
x253:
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
    jb x253
    mov edi, 0x27
x254:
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
    jb x254
    mov edi, 0x28
x255:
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
    jb x255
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
