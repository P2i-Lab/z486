; p2i_rpg9: random 32-bit and 16-bit code of level 3 whose pages keep vanishing, 9 of 21: every block's registers, flags and memory. The words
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
; h_dp: random level 3 code under demand paging (mkrand6.py ): seed 40, 110 blocks, at most 11 pages there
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
NFT   equ 72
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
    times ((0x1000 - 36 - ($ - $$)) & 0xFFF) nop
s0:
    mov ecx, 0x14BF32
    mov esi, 0x150020
    mov ebx, 0x14BF3A
    mov esi, [ds:ebx+32968]
    mov ecx, [ds:ebx+8]
    mov ecx, 0x155004
    mov edx, [ds:ebx-24381]
    xor ecx, [ds:ebx+37067]
    mov ecx, 0x15F000
    mov esi, [ds:ecx-8200]
    mov ebx, [ds:ecx-4098]
    movzx ebx, byte [ds:ecx+0]
x1:
    mov esi, strict dword 0x143BFA
x2:
    mov ebx, strict dword 0x7FFFFFFF
    ret
    times ((0x1000 - 14 - ($ - $$)) & 0xFFF) nop
s1:
    mov edx, 0x14BFFF
    mov ebx, 0x153FF8
    mov eax, 0x153FFB
    movzx ebp, byte [ds:ebx-32765]
    mov edx, [ds:edx+69630]
    mov ebx, [ds:eax-28670]
    mov ebx, [ds:eax-78389]
    mov eax, [ds:eax-128]
    mov eax, [ds:0x151FFD]
    mov eax, [ds:0x14E001]
    mov eax, 0x14AFFF
    sub eax, [ds:eax+0]
x3:
    mov ebx, strict dword 0x80
x4:
    mov eax, strict dword 0xBD4B57FD
    ret
    times ((0x1000 - 13 - ($ - $$)) & 0xFFF) nop
s2:
    mov esi, 0x15A002
    mov edi, 0x15A002
    mov ebp, 0x1552F8
    mov ebp, [ds:esi-19658]
    mov ebx, [ds:esi+4]
    mov edi, [ds:edi-1]
    mov ebx, [ds:esi-90299]
    mov edi, [ds:esi+20479]
    mov esi, 0x15A002
    mov ebx, [ds:esi-86819]
    mov ebp, 0x15B5D4
    mov edi, [ds:esi+3]
    mov ebx, [ds:esi+5582]
x5:
    mov edi, strict dword 0x15A086
x6:
    mov ebp, strict dword 0x15A10A
    ret
    times ((0x1000 - 49 - ($ - $$)) & 0xFFF) nop
s3:
    mov edx, 0x14EFF9
    mov esi, 0x14F039
    mov edi, 0x149FFF
    mov ebx, 0x15E000
    push ebx
    pop edi
    mov edx, 0x14EFFD
    mov esi, [ds:edx+3]
    mov esi, [ds:edx-4097]
    mov edi, [ds:ebx-118788]
    mov edx, [ds:ebx-8]
x7:
    mov esi, strict dword 0x151008
x8:
    mov edi, strict dword 0x15563A
    ret
    times ((0x1000 - 30 - ($ - $$)) & 0xFFF) nop
s4:
    mov ecx, 0x144D17
    mov ebp, 0x144D1B
    mov esi, 0x14CFFE
    movzx esi, byte [ds:ebp+92188]
    mov ecx, [ds:ebp+93308]
    sub ecx, [ds:ebp+8965]
    mov ebp, [ds:ebp+64]
    mov ebx, [ds:0x151ED4]
    mov ecx, [ds:0x14F000]
    mov esi, [ds:0x14F020]
    mov ecx, [ds:0x15D7F0]
    push ecx
    pop esi
    mov ebp, [ds:0x14EFFC]
x9:
    mov ebp, strict dword 0x1532AB
x10:
    mov esi, strict dword 0xFFFFFFFE
    ret
    times ((0x1000 - 21 - ($ - $$)) & 0xFFF) nop
s5:
    mov edi, 0x14A000
    mov eax, 0x14A001
    mov esi, 0x144D67
    mov edi, [ds:esi+21149]
    mov edi, 0x147D72
    sub edi, [ds:edi-28120]
    mov edi, [ds:esi+21278]
    movzx edi, byte [ds:eax+20167]
x11:
    mov eax, strict dword 0x143FF8
x12:
    mov esi, strict dword 0x144D68
    ret
lstart:
BITS 32
b0:
    mov esp, [esp+98337]
    mov dword [gs:0x120001 + x12], 0x80000000
    int 50
    call strict near s5 + 131072
    mov eax, 0x15F004
    push word 0xEF
    o16 pop es
    push dword 0x3212
    popfd
    jnc strict near x13
    mov edi, [esp+151534]
x13:
    mov si, 0xD3
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x14:
    mov es, si
    times 17 db 0xCC
x15:
    lea di, [1437700]
    rol si, 1
    int 49
    dw 0x8D5
    jmp strict near b1 + 196608
    times 8 db 0xCC
    times ((((0x1000 - 46 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 46 - ($ - $$)) & 0xFFF) : 0) nop
b1:
    fld dword [eax-73732]
    mov [ds:eax*8-10129440], bx
    mov [eax-28676], bl
    mov dx, 0xE7
    mov ss, dx
    mov esp, 0x2FF6
    push dword [ds:eax*2-1437828]
    pop dword [eax+4]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    inc ecx
    mov edx, 0x7FFFFFFF
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    cmp eax, [ds:edx-2146063239]
    imul edx, [fs:eax+124]
    int 49
    dw 0x801
    push dword b2 + 0x20000
    ret
    times 19 db 0xCC
b2:
    sub sp, 24580
    push dword 0x3A06
    popfd
    mov ebx, 0x15AFF0
    mov edx, 0x154004
    mov ecx, 17
x16:
    add eax, [ebx-4]
    add ebx, 12
    add edx, 16
    dec ecx
    jnz strict near x16
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ebx+ebx*4-5685996], edx
    mov bx, 0x1
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ds:1392917], -68
    cmp cx, dx
    jc strict near x17
    mov edx, 0x15AC25
x17:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0x150FF9
    mov dx, 0x4000
    int 49
    dw 0x8D5
    jmp dword 0xAB:b3
    times 4 db 0xCC
BITS 16
b3:
    mov [ecx-24570], dx
    rcl word [ecx+36871], 2
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x14A5EC
    a32 xlatb
    enter 4, 0
    mov [es:bp-16376], ebx
    leave
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0
x18:
    bound di, [ebx+305686]
x19:
    push dword 0xE36F
    pop esp
    push dx
    mov si, [ss:di-7315]
    pop dx
    fnclex
    fldcw word [ebx+305692]
    fldpi
    fldpi
    fmulp st1, st0
    mov si, [es:bx+di+31251]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [es:bx+di+20453]
    fild dword [ebx+84508]
    fstp st0
    fstp st0
    fnclex
    fldcw word [ebx+313886]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push bx
    push word 6463
    call dword 0xE3:0x42224778
    int 49
    dw 0x8D5
    jmp strict near b4 + 0
    times 16 db 0xCC
b4:
    fild word [ds:ecx-40955]
    fild word [ds:ebx*8-9472372]
    fprem1
    fstp st1
    fstp tword [ebx+ecx*4-5555674]
    mov esi, 0x143000
    mov edi, 0xEFBC
    mov ecx, [ds:ebx*2-1055691]
    a32 movsd
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [esi+64]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    jp strict near x20
    lock xadd [ds:ebx+59923], dx
    sub ebp, 110
x20:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lfs ax, [ds:ebx*8-9174863]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    inc edi
    mov [es:di+13863], di
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [dword 1650711]
    fldpi
    fldpi
    fmulp st1, st0
    bt dword [ecx+1353180], 8
    fild dword [es:di-28612]
    fstp st0
    fstp st0
    fnclex
    fldcw word [ecx+edi*8+1151490]
    fcomp qword [ebx+3]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xCFF8
    cmp edx, ebp
    ja short x21
    lea di, [bx+32640]
x21:
    int 49
    dw 0x8D5
b5:
    jc short x22
    mov si, [ebx+12]
x22:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [es:bx-32704]
    int 54
    fild qword [ds:ebx+ebx*8-10825565]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    sets ch
    mov bp, 0x2F6C
    fnclex
    adc bx, [ebx-30189]
    setno byte [es:bp-32621]
    add sp, -859
    push dword [dword 1413124]
    pop dword [dword 1429502]
    mov [es:bp+23357], ax
    mov word [es:bp-12138], 1299
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x156FF1
    mov edx, 0x15DFF8
    mov ecx, 5
x23:
    mov al, [esi]
    shl word [edx], 1
    xor [esi+1], ax
    add esi, 2
    add edx, 4
    dec ecx
    jnz strict near x23
    int 49
    dw 0x8D4
    jmp dword 0xBB:b6
b6:
    or word [ecx+ecx*2+1335295], 0x1000
    bsr dx, [esi-69628]
    cmp ebx, ebx
    jge strict near x24
    bts word [gs:esi+24577], 4
    adc cx, [esi-45019]
x24:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    into
    call dword far [dword 1667104]
    jmp strict near x26
x25:
    mov di, [esi+20481]
    or ax, 0x40
    bsf dx, ax
    o32 retf
x26:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [es:si-32768]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [es:si-2059]
    mov ecx, 0x14D000
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    mov cx, [ss:si+28695]
    pop si
    int 49
    dw 0x40
    jmp strict near b7 + 0
    times 20 db 0xCC
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b7:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [esi+262330]
    push word 0x32D6
    popfw
    call word [ecx+344252]
    jmp strict near x28
x27:
    lea bx, [word 44924]
    ret
x28:
    push sp
    pop dx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    adc [esi+ecx*2-2723396], dl
    sbb bx, [ecx+ecx*4-5229848]
    int 49
    dw 0x8D5
    jmp strict near b8 + 0
    times 19 db 0xCC
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b8:
    jecxz x29
    mov esi, [esi+32915]
x29:
    push word 0x5F
    pop fs
    fcomp qword [fs:ecx-2147483640]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    call dword far [dword 1658924]
    jmp strict near x31
x30:
    mov [dword 1322862], bp
    mov [ecx+12], edi
    mov word [dword 1322732], -10
    add bl, [dword 1322992]
    o32 retf
x31:
    inc ax
    sldt word [ecx+30852]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    push si
    mov bx, x32
    call bx
    jmp strict near x33
x32:
    ror word [es:bp+24724], 1
    movzx eax, word [ecx+ecx*4-5192791]
    lea si, [bp-20332]
    ret 4
x33:
    push bx
    push si
    call strict near x34
    jmp strict near x35
x34:
    inc ax
    shl bx, 6
    mov ecx, 0x8001
    mov edx, 0
    div ecx
    mov cl, 0
x36:
    idiv cl
    times 12 db 0xCC
x37:
    ret 4
x35:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    push bx
    call dword far [gs:dword 1642549]
    jmp strict near x39
x38:
    mov byte [dword 1429504], -107
    o32 retf 4
x39:
    int 49
    dw 0x0
    jmp word 0xA3:b9
    times 12 db 0xCC
b9:
    mov dx, 0x1C3B
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    xor dx, [dword 1425407]
    mov word [es:bp+24410], 0x7
    xor dx, dx
    div word [es:si-20794]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xD002
    enter 0, 2
    leave
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [es:bp-20490]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x0
    jmp strict near b10 + 0
    times 23 db 0xCC
b10:
    mov word [es:si-20448], -95
    push bx
    pop si
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x15DEB9
    a32 xlatb
    fnclex
    fldcw word [ds:ebx*4-4074153]
    fldz
    fldz
    fdivp st1, st0
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [ebx+217476]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [es:bx-16025]
    fild qword [ebx+3]
    movzx esi, cx
    lea si, [ebx+ebx*2-2866530]
    mov esi, 0x158001
    mov edi, 0x1FFF
    mov ecx, 100
    a32 rep movsd
    push ebp
    int 49
    dw 0x0
    jmp strict near b11 + 0
    times 7 db 0xCC
b11:
    mov esi, 0x141F7E
    mov edi, 0x8C97
    mov ecx, [ds:ebx*4-4074149]
    a32 rep movsw
    jcxz x40
    mov bx, [esi+64]
x40:
    push dx
    push word 31276
    call word far [edi+1622828]
    test bp, cx
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    call dword far [ds:ecx*2+1642567]
    jmp strict near x42
BITS 32
x41:
    mov edi, 0x0
    mov [ds:edi+1319042], bx
    retf
BITS 16
x42:
    mov byte [gs:dword 1318926], 87
    cmp cx, dx
    lahf
x43:
    jmp word far [esi+340047]
x44:
    int 49
    dw 0x8D5
    jmp strict near b12 + 0
    times 7 db 0xCC
b12:
    fld qword [ds:edi*2+1318910]
x45:
    lldt word [ecx+edi*8+1427302]
    times 16 db 0xCC
x46:
    inc ax
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push dword -97
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xE000
    mov di, 0x60C6
    mov cx, 100
    std
    es rep lodsd
    cld
    int 49
    dw 0x8D5
    jmp strict near b13 + 0
b13:
    jp strict near x47
    mov word [es:bp+di+11691], 20042
    xchg si, cx
x47:
    mov esi, 0x14EFEE
    mov edi, 0x6FEE
    mov ecx, 8
    a32 repe scasw
    mov ecx, [esi+278628]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x153003
    mov edi, 0xF000
    mov ecx, 8
    std
    a32 rep movsb
    cld
    mov ax, 0xB007
x48:
    lgs di, [esi+278621]
x49:
    movsx ebp, word [es:bp+28674]
    mov bx, 2
    mov es, bx
x50:
    cmpxchg [es:dword 4294967292], bl
x51:
    mov edi, 0x9FD0
    xchg esp, edi
    push dword 0x3A46
    popfd
    mov ecx, [esi+278627]
    int 49
    dw 0x8D5
    jmp dword 0x53:b14 + 0x30000
BITS 32
b14:
    push esi
    mov edx, [ecx+225284]
    pop esi
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [ecx+319626]
    fldpi
    fldpi
    fmulp st1, st0
    fld1
    fstp st0
    fstp st0
    fnclex
    fldcw word [esi+270441]
    fst dword [edx-49150]
x52:
    push word [ss:dword 0x10000]
    times 4 db 0xCC
x53:
    mov ecx, [1347040]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 1
    ror dword [ecx+1388670], cl
    int 49
    dw 0x8D5
    mov esi, b15 + 0x10000
    jmp esi
    times ((((0x1000 - 44 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 44 - ($ - $$)) & 0xFFF) : 0) nop
b15:
    fist dword [edx+1]
    lar edi, word [fs:ecx-2145832856]
    call strict near x54 + -65536
    jmp strict near x55
x54:
    movzx si, byte [ecx+ecx*4+1345522]
    mov di, [gs:ecx*4+1667175]
    and esi, eax
    cmpxchg [ecx+1404499], edx
    ret
x55:
    push dword 0x83
x56:
    pop ds
    times 6 db 0xCC
x57:
    add sp, 4
    int 49
    dw 0x8D5
    jmp dword 0x53:b16 + 0x20000
    times 14 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b16:
    add sp, [edx+278642]
    push dword [ecx+1388546]
    pop dword [1343485]
    test dword [edx-28667], -73
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    add byte [edx-24571], 0
    int 54
    fdiv dword [edx+12]
    mov [ds:1368834], ecx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    lea ax, [edx+2]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sbb edx, eax
    lgs bx, [ecx+1658990]
    fdivr dword [ecx+1417211]
    pushfd
    popfd
    jo short x58
x59:
    mov es, word [ecx+1667186]
x60:
x58:
    int 49
    dw 0x8D5
    jmp dword 0xAB:b17
    times ((((0x1000 - 44 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 44 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b17:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    mov cx, [ss:bx+di-20496]
    lea di, [ecx+1318893]
    jg strict near x61
    mov word [gs:di+16344], 0x8001
    xor dx, dx
    div word [gs:word 36816]
x61:
    cmp ebp, 1
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [ecx+1347575]
    sub [ds:ecx*2+1294214], si
    mov [dword 1425407], ax
    jz strict near x62
    mov word [dword 1355775], -40
x62:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    not byte [gs:bx+di+28649]
    jl strict near x63
    mov si, [dword 1314815]
x63:
    int 49
    dw 0x8D5
    mov bx, b18
    jmp bx
    times 8 db 0xCC
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b18:
    push sp
    pop dx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    jc strict near x64
    movsx eax, word [gs:di+12257]
    imul di, [gs:di+4057]
    sub bp, [ds:ecx*8+1265568]
x64:
    xor bp, 2
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    jmp word [ecx+1630314]
    times 13 db 0xCC
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b19:
    not edi
    fadd qword [ds:ecx+1339380]
    mov ds, word [dword 1650807]
    fucom st1
    fnstsw ax
    and ax, 0xFDFF
    push word 0xF7
    pop fs
    mov bx, 0x4A35
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push edx
    mov esi, 0x144A79
    push esi
    call word far [esi-997824]
    and dx, [bx-27133]
    mov bx, [bx+si+15248]
    push ax
    push word 11564
    call dword 0xE3:0xF3CE6C5D
x65:
    add [ss:dword 0xFFFFFFF0], bp
x66:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    or dx, 4096
    int 49
    dw 0x8C5
    jmp strict near b20 + 0
b20:
    mov cx, 2
x67:
    add di, [dword 106390]
    cmpxchg [word 12354], ax
    or ah, [fs:word 51999]
    loop x67
    push word 0x57
    pop es
    mov cx, [word 45120]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x68
    jmp strict near x69
x68:
    add ax, [word 34520]
    cmpxchg [gs:dword 4294963496], di
    shr di, 5
    sar dx, 1
    ret
x69:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x70:
    les dx, [dword 331965]
x71:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    adc word [fs:word 61390], 13776
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    push ax
    call word far [dword 356545]
    jmp strict near x73
x72:
    imul bp, [word 303], 45
    mov [word 58592], edx
    mov [fs:word 32350], cx
    lea edi, [word 32711]
    retf 4
x73:
    int 49
    dw 0x801
    jmp word [edi+299263]
    times 13 db 0xCC
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
b21:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fcom qword [es:dword 1449986]
    fnstsw ax
    and ax, 0xFDFF
    fnstsw ax
    and ax, 0x38FF
    mov ax, 0xFF0
    mov sp, ax
    push esi
    mov ebx, [edi+168053]
    jns short x74
    mov si, [gs:edi+217234]
x74:
    mov bp, 0x583D
    in ax, 0x55
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    or dx, 1
    sub bp, 14297
    js strict near x75
    sub ax, [edi+43113]
    mov eax, 0x3830
    mov bp, 0x903D
x75:
    mov ax, [edi+315651]
    mov ebx, [es:edi*8+1471060]
    int 49
    dw 0x8D5
    push word 0x3247
    push word 0xB3
    push word b22
    iretw
    times 18 db 0xCC
b22:
    pushfw
    popfw
    push ax
    push word 4668
    call word far [ebx-1026832]
    mov sp, [dword 356564]
    mov di, 0x7FC6
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x76:
    cmpxchg [ss:dword 0x10001], ax
x77:
    lea si, [bx+di-32694]
    fiadd dword [fs:bx+si+13844]
    int 49
    dw 0x8D5
    jmp strict near b23 + 0
    times ((((0x1000 - 37 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 37 - ($ - $$)) & 0xFFF) : 0) nop
b23:
    xchg di, cx
    fld tword [dword 76911]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0x141BA3
    pushfd
    popfd
    movsx eax, al
    or dl, [si-1]
    mov [bx+si-7128], cx
    mov [ebx+ebx*2-4114730], di
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx-11169], cx
    mov ax, 0xFFFE
    mov dx, [word 7260]
    int 49
    dw 0x8C5
    push dword 0x3257
    push dword 0x63
    push dword b24 + 0x0
    iretd
BITS 32
b24:
    pushfd
    popfd
    adc si, 16384
    mov si, 0x7F
    mov gs, si
    xor [ebx-1311664], edi
    mov edx, x78 + 0x20000
    call edx
    jmp strict near x79
x78:
    bt word [ebx-1285025], 5
    or word [ds:ebx*8-10956476], 0x800
    bsf ax, [ebx-1272732]
    add ebp, 1
    ret
x79:
x80:
    call dword far [ebx+ebx*2-3801802]
x81:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ebx-1350528], cx
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x82 + 65536
    jmp strict near x83
x82:
    mov dx, 0x365
    out dx, ax
    mov ebx, [ebx-1375140]
    ret
x83:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x2450
    int 49
    dw 0x8D5
    jmp dword 0xF3:b25 + 0x0
    times 6 db 0xCC
b25:
    jno short x84
    sbb cx, [98369]
x84:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xD7
    mov fs, bx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 3198
    bt dword [ds:ebp*4+40517], ebp
    mov fs, word [ds:ebp*8+314605]
    cmp ecx, 122
    aaa
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [es:ebp+1442688]
    mov ecx, [19361]
    mov ecx, [gs:ebp-2146061442]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xD3
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x85:
    mov gs, bp
    times 8 db 0xCC
x86:
    int 49
    dw 0x8D5
    jmp strict near b26 + 131072
    times 20 db 0xCC
b26:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lea esi, [ebp*8+14761]
    mov dword [esi+65735], -69
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    fld dword [61501]
    shr dx, 1
    fnclex
    mov ax, 0xFF4
    mov sp, ax
    mov di, 0x47
    mov es, di
    mov edi, x87 + 0x10000
    call edi
    jmp strict near x88
x87:
    or ebp, eax
    dec dword [fs:esi+esi*2-32886]
    ret
x88:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x89 + 0
    jmp strict near x90
x89:
    mov eax, 0x15CED8
    rol dx, 1
    ret
x90:
    call word far [es:2149142689]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0xFF95BC1C
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [ebx+7046177]
    int 49
    dw 0x8D5
    jc strict near b27 + 0
    jnc strict near b27 + 0
    times 7 db 0xCC
b27:
    imul ebx, [esi+1], 662231551
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fucom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x91 + -65536
    jmp strict near x92
x91:
    ret
x92:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push ebx
    push dword 0x15672C
    call dword 0xDB:0xA33F5CEB
    fstp tword [esi-1]
    adc ecx, [45117]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [16461]
    mov ebx, 0x144001
    push ebx
    call dword 0xDB:0x78F5ABE1
    int 49
    dw 0x8D5
    jmp strict near b28 + -65536
    times 22 db 0xCC
b28:
    sub edx, 4096
    mov [16452], edx
    les ebx, [es:esi-2145832860]
    shl eax, 7
    and esi, esi
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [356587]
    sub dword [esi+13217], -120
    lea ecx, [esi+56348]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x93:
    mov gs, word [esi+ebx*4+340146]
    times 12 db 0xCC
x94:
    dec ebp
    int 49
    dw 0x8D5
    jmp strict near b29 + 0
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b29:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xC3
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x95:
    mov ss, ax
    times 11 db 0xCC
x96:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    add dx, ax
    push esi
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x2F
    mov fs, dx
    sub bp, -117
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0x14BFF0
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp strict near b30 + 65536
    times 14 db 0xCC
b30:
    clc
    call strict near x97 + -131072
    jmp strict near x98
x97:
    rol edi, 1
    or edx, 0x8000
    bsf ecx, edx
    ret
x98:
    add dword [edx-1236915], 119
    and si, 4
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:esi-14251], ebx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xFB
    mov gs, ax
    mov ebp, [gs:0x142020]
x99:
    or [gs:0x142020], esi
x100:
    mov ax, 0x5B
    mov gs, ax
    mov edi, [ebx-2147143436]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [ds:esi*8+45111]
    fstp st0
    mov edi, [fs:esi+340151]
    mov ah, 70
    sahf
    int 49
    dw 0x8D5
    jmp dword 0xB3:b31
    times 17 db 0xCC
BITS 16
b31:
x101:
    lock dec byte [ss:dword 0xFFFFFFF0]
x102:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 3
x103:
    xor di, bx
    loop x103
    sbb bx, bx
    lgs bx, [esi+356603]
    mov bp, 0xFF0
    enter 8, 4
    leave
    lea ecx, [bx+si+4025]
    push cx
    push word 10
    call word 0x117:0x26DD
    int 49
    dw 0x8D5
    jmp strict near b32 + 0
b32:
    mov dx, [gs:dword 352444]
    mov bx, [ds:bp]
    movzx esi, word [es:bp+si-7176]
    add bx, 4096
    cmp dx, [es:word 9190]
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    xchg bx, [ds:bp+1]
    mov dx, 29
    btc word [edx+edx*4-6529105], dx
    int 49
    dw 0x1
    jmp strict near b33 + 0
b33:
    mov bp, 0xFE8
    db 0x66
    enter 32, 4
    dec ax
    db 0x66
    leave
    mov si, 0x8041
    mov di, 0x73E8
    mov cx, [es:ecx+ecx*2+255362]
    repne cmpsd
    and cl, [edx-1306613]
    fld st3
    push word 0xDF
    pop ss
    mov sp, 0x6102
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x104
    jmp strict near x105
x104:
    mov [edx-1269693], bp
x106:
    lidt [es:bp+9204]
    times 19 db 0xCC
x107:
    sbb bh, [dword 86112]
    ret
x105:
    mov ebp, [edx+edx*8-11785634]
    ja strict near x108
    mov edi, [edx-978713]
    mov dx, 0x2041
    mov byte [di-20417], 118
x108:
    push esi
    push dword 0x148FF8
    call word 0xDB:0xCF37
    test di, 16384
    int 49
    dw 0x8C5
    jmp word 0xB3:b34
    times 14 db 0xCC
b34:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    xor cx, bx
    push esi
    push dword 0x159008
    call word far [dword 356619]
    ficom word [es:word 60932]
    fnstsw ax
    and ax, 0xFDFF
    mov ebp, 0xA001
    mov cx, 0xCF37
    mov dx, 0
    div cx
    int 49
    dw 0x0
    jmp strict near b35 + 0
    times 6 db 0xCC
b35:
    dec cx
    jle short x109
    push si
    pop bx
x109:
    push cx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x110:
    xchg [cs:dword 0x1C71], bl
    times 5 db 0xCC
x111:
    or bl, [dword 122942]
x112:
    lock dec word [ss:dword 0x10000]
x113:
    mov ecx, 0xFFFF
    mov edx, 0
    div ecx
    int 49
    dw 0x0
    jmp dword 0xBB:b36
    times 7 db 0xCC
b36:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 2
x114:
    lock xor dword [fs:word 16388], -65
    loop x114
    fldpi
    mov bx, [dword 77888]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    lea dx, [word 61438]
    cmp si, [dword 12352]
    sar word [es:word 46052], 3
    mov word [word 12352], 24878
    fld qword [word 16449]
    cmp ax, bp
    jle strict near x115
    mov di, dx
    and si, 2
    xchg ecx, [dword 92138]
x115:
    mov [word 12351], bp
    push sp
    pop bx
    fninit
    int 49
    dw 0x8C5
    push word 0xAB
    push word b37
    retf
    times 4 db 0xCC
b37:
    jge short x116
    mov ah, [bx+3]
x116:
    cmp bx, -4096
    adc bp, ax
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ebx, word [word 24632]
    fldpi
    fbld tword [es:word 33768]
    fstp st0
    movsx edi, byte [dword 4160]
    push word -57
    push word [dword 94274]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-1]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    push si
    call dword far [dword 356623]
    jmp strict near x118
BITS 32
x117:
    not dword [24639]
    lea cx, [61245]
    xor edx, [gs:106501]
    retf 4
BITS 16
x118:
    int 49
    dw 0x8C5
    jmp strict near b38 + 0
b38:
    jbe strict near x119
    cwd
    mov si, di
    add byte [gs:dword 110590], 99
x119:
    mov bp, 0x60FB
    db 0x66
    enter 32, 2
    db 0x66
    leave
    cmpxchg [fs:bp+3846], bx
    mov bx, 0x7010
    int3
    fnsave [dword 69632]
    mov si, 0xFFFE
    frstor [gs:dword 65469]
    mov di, 0x13A8
    mov cx, 27
    mov eax, 0xFF
    rep stosd
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    lea ax, [dword 18036]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x120
    jmp strict near x121
x120:
    cmp bx, dx
    mov bx, [fs:bx+di-5204]
    and cx, 1
    mov dx, 0x5F3
x122:
    mov es, dx
x123:
    ret
x121:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    jmp strict near b39 + 0
b39:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    or [ds:bp+si-12471], ax
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [gs:bp-28992]
    mov cx, 2
x124:
    add [ds:bp+di-5132], ebp
    mov ah, [ds:dword 43129]
    loope x124
    lea dx, [di-23364]
    mov di, 0x5F
    mov es, di
    int 49
    dw 0x8D5
    jmp word 0xB3:b40
b40:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [di+24856]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, si
    push word 0x2101
    pop sp
    push sp
    pop di
    push cx
    mov ebp, [dword 8451]
    add esi, edi
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    enter 4, 0
    mov [ds:bp-16579], eax
    db 0x66
    leave
    mov edi, 0x1
    movzx ebx, byte [edi+110655]
    mov dl, [di+24637]
    int 49
    dw 0x8D5
    mov si, b41
    jmp si
    times 12 db 0xCC
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b41:
    xchg si, [edi+77885]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    jns strict near x125
    push word 0x3A42
    popfw
x125:
    dec byte [di+65]
    xor ax, di
    mov cx, 0x3038
    ror ax, 7
    mov esi, 0xA040
    mov edi, 0x80147FFC
    mov ecx, 9
    a32 rep stosd
    int 49
    dw 0xC5
    jmp strict near b42 + 0
b42:
    lock cmpxchg [gs:si-4164], dl
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    adc [di-15841], si
    sbb ax, [ds:esi*4-78016]
x126:
    rcr word [ss:word 0xFFFF], 3
    times 8 db 0xCC
x127:
    and esi, [word 41020]
    int 49
    dw 0x8C5
    jmp dword far [dword 348437]
    times 14 db 0xCC
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b43:
    push dword [edi+2146156575]
    push dword 0x15AFF8
    call dword 0xDB:0xBCA72742
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    and dword [edi+ecx*4+2146201636], 2081355096
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x128:
    db 0x0F, 0x0B
    times 9 db 0xCC
x129:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push sp
    pop ax
    int 49
    dw 0x8C5
    jz strict near b44 + 131072
    jnz strict near b44 + 131072
    times ((((0x1000 - 25 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 25 - ($ - $$)) & 0xFFF) : 0) nop
b44:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, edx
    mov eax, 0x14BFF8
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [edi+2146177058], 37
x130:
    neg dword [ss:dword 0x1FFFF]
    times 13 db 0xCC
x131:
    cmp ecx, edx
    aas
    mov ecx, 2
x132:
    inc byte [ds:edi*8-10682528]
    test word [ds:edi*4-5349432], -90
    loopne x132
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x2F
    o16 pop fs
    int 49
    dw 0x8C5
    jmp dword [edi+2146488571]
    times 6 db 0xCC
b45:
    adc [edi+2146258975], bx
    cdq
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 200
x133:
    bound eax, [eax+348250]
x134:
    fild word [ds:eax*4+23839]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, x135 + 0x20000
    call edx
    jmp strict near x136
x135:
    mov dx, [eax+eax*4+74359]
    inc dword [ds:edi+2146230304]
    mov esi, [ds:eax*2+24237]
    mov bp, [fs:eax+348194]
    pop esi
    jmp esi
x136:
    jns strict near x137
    mov cx, [gs:eax+eax*4-2]
    mov word [eax+28544], -103
x137:
    mov esi, 0xC374
    mov edi, 0x8014203F
    mov ecx, [edi+2146521325]
    std
    movsb
    cld
    sub edx, edx
    int 49
    dw 0x8D5
    jmp strict near b46 + 0
    times 18 db 0xCC
b46:
    mov ch, [edi+2146250753]
    mov [102456], ax
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fld tword [esi+11470]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [ds:edi*4-5214396], edi
    fdiv qword [esi+77003]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ebx, 16384
    call dword 0xD3:0x73107430
    mov [esi-22004], bx
    sbb bp, [esi+27885]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x138:
    rcr dword [ss:dword 0x155B1], 3
x139:
    int 49
    dw 0x8D5
    jmp strict near b47 + -65536
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b47:
    fld dword [esi+68812]
    mov bp, 0x20FF
    db 0x66
    enter 32, 3
    xchg edx, esi
    db 0x66
    leave
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 32767
x140:
    bound eax, [edi+2146496754]
x141:
    fild word [es:eax-2146172860]
    fild word [ds:edi+2146289976]
    fscale
    fstp st1
    fstp tword [edi+2146168842]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    jle strict near x142
    mov edx, 0x158200
    sub ebp, -111
    mov edx, [ds:eax*8-205203]
x142:
    call dword far [eax+307513]
    jmp strict near x144
x143:
    inc byte [eax+124]
    mov [gs:28608], di
    shr si, 1
    retf
x144:
    into
    adc edi, [eax]
    mov sp, 0xFFFE
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x145:
    pop edx
x146:
    mov sp, 0x20FF
    lea si, [eax-2146138783]
    push edi
    mov esi, [eax+172092]
    pop ebx
    mov esi, [eax+eax*4-102437]
    int 49
    dw 0x8D5
    jmp dword [es:eax-2145849089]
    times 13 db 0xCC
b48:
    mov esi, 0xB04C
    mov edi, 0x8015C00C
    mov ecx, [eax+323908]
    std
    rep movsd
    cld
    mov si, 0x5B
    mov es, si
    mov edx, 0x147FC2
    btr word [esi+81892], 5
    adc ecx, [32891]
    xadd [ds:eax+73794], dl
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0x8001
    mov edx, 0
    div ecx
    mov esi, 0x144FFC
    mov edi, 0x14E001
    mov ecx, 4
    es repne cmpsb
    call dword [348487]
    jmp strict near x148
x147:
    mov [63796], eax
    mov [90168], ebp
    lea esi, [102464]
    ret
x148:
    push dword [fs:esi+esi*4-471358]
    mov ecx, 0x159000
    push ecx
    call dword far [fs:ecx*4-5312245]
    int 49
    dw 0x8D5
    push dword 0xBB
    push dword b49
    retf
BITS 16
b49:
    int 50
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov es, word [es:ecx*4-3993327]
    rcr bx, 6
    mov dx, 0xE03F
x149:
    lss dx, [dword 332115]
x150:
    cmp edi, edx
    mov si, 0x67
    mov fs, si
    das
    call word [ecx-1081000]
    jmp strict near x152
x151:
    add dx, 2
    ret
x152:
    fdivp st1, st0
    lea esp, [esp+8]
    int 49
    dw 0x8D5
    jmp strict near b50 + 0
b50:
    call word far [ecx-1080997]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x1
    mov dx, 0
    div cx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    neg byte [esi+124]
    push word 0xF7
    pop es
    push sp
    pop di
    int 54
    fldpi
    fsin
    fstp st0
    push word 0xAF
    pop fs
    mov dh, [di+16187]
    mov si, 0x9040
    mov di, 0x2FCF
    mov cx, [esi+229663]
    cmpsb
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [gs:esi-8270]
    fstp st0
    int 49
    dw 0x8D5
    jmp strict near b51 + 0
    times 1 db 0xCC
b51:
    push dx
    mov di, [ss:si-28476]
    pop ax
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xFFFF
    or bp, dx
    mov di, 0xFFCE
    int 52
    mov bp, 0x2109
    enter 32, 1
    leave
    xor si, [esi+64]
    movzx edx, word [ecx-1310746]
    fcom dword [ecx+ecx*2-4046891]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    push dword 0xA3
    push dword b52
    o32 retf
    times 5 db 0xCC
b52:
    fdiv st0, st1
    fdiv dword [ds:ecx*8-10883275]
    mov ecx, [es:bp-8569]
    jz short x153
    movsx ebx, byte [gs:word 2029]
x153:
    jcxz x154
    xchg di, [ds:bp+28758]
x154:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    pop di
    push si
    push word 26922
    call dword 0xE3:0x64CE87EB
    int 49
    dw 0x8D5
    push word 0xB3
    push word b53
    retf
b53:
    call word 0xBB:x155
    jmp strict near x156
x155:
    add ax, cx
    or dl, cl
    mov di, [ds:bp+8]
    retf
x156:
x157:
    lmsw word [dword 32840]
x158:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [dword 332130]
    fldpi
    fldpi
    fmulp st1, st0
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bh, [ds:bp+64]
    fld1
    fstp st0
    fstp st0
    fnclex
    fldcw word [dword 348519]
    fldpi
    fcos
    fstp st0
    mov bp, 0x20FF
    enter 4, 2
    leave
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push word [ds:bp]
    pop word [dword 118848]
    mov word [dword 106568], 0x3
    xor dx, dx
    div word [dword 106568]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [dword 332137]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x0
    jmp dword far [dword 356715]
b54:
    mov si, 0x4040
    mov di, 0xF13A
    mov cx, 0
    std
    repne scasw
    cld
    mov bp, 0xFFFF
    movzx ebp, word [ds:bp+16461]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    push bx
    call word far [dword 348529]
    jmp strict near x160
x159:
    add bp, 1
    mov si, [gs:dword 327986]
    mov cx, [dword 356727]
    retf 4
x160:
    mov word [si+12], 16944
    pushfd
    popfd
    and dx, [gs:si-24639]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, x161
    call si
    jmp strict near x162
x161:
    stc
    add di, dx
    mov [word 45757], si
    ret
x162:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    verr word [dword 340345]
    int 49
    dw 0x8D5
    jmp strict near b55 + 0
    times 16 db 0xCC
b55:
    mov esi, 0xCE3F
    mov edi, 0x6FD0
    mov ecx, 100
    a32 es rep lodsd
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [fs:ecx+esi*2-449606552]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, [edi+311723]
    pushad
    popad
    push dx
    pop bp
    fstp dword [di+24578]
    int 49
    dw 0x8D5
    push dword 0x32C6
    push dword 0x63
    push dword b56 + 0x10000
    iretd
    times 18 db 0xCC
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b56:
    sbb esi, [ecx+99975]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    adc esi, 839744658
    fdiv dword [ds:edi*2-28622]
    mov [edi+ecx*4+61552], edx
    push di
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x163:
    xchg ebx, [es:dword 0x10001]
    times 16 db 0xCC
x164:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    out 0x56, al
    push edi
    push dword 0x141FFC
    call dword 0xDB:0x13C9FAAA
    mov [edi+edi*4-114496], edx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push eax
    pop edi
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [ecx+55891], ah
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
x165:
    jmp dword 0x3:0x0
    times 11 db 0xCC
x166:
    int 49
    dw 0x8D5
    jmp dword [ecx+356733]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b57:
    fild word [es:ecx+20526]
x167:
    mov eax, cr0
x168:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    adc [ecx+ecx*2+81988], di
    test edx, ecx
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push edi
    mov edi, 0x144000
    push edi
    call word far [edi-970365]
    int 49
    dw 0x8D5
    jmp dword far [340361]
BITS 16
b58:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x8F
    mov gs, si
    fnclex
    fldcw word [ds:ecx+340367]
    fldpi
    fldpi
    fmulp st1, st0
    fchs
    fstp st0
    fnclex
    fldcw word [edi-970351]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [word 53360]
    frstor [di-28560]
    mov di, 0xCFFF
    mov cx, 27
    mov eax, 0xDEFD
    rep stosd
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fdivp st1, st0
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    test [gs:si-1153], esi
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [fs:ecx-449508335]
    not cx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [di+5253]
    mov ecx, 0x158FFF
    push ecx
    call word 0xDB:0x6006
    int 49
    dw 0x8D5
b59:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fistp word [word 50825]
    mov esp, [edi-1015512]
    push ecx
    pop edx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [si-12316]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0x15BF76
    add edx, [di+32725]
    mov di, 0xD07B
    neg bp
    or bx, [di+4]
    int 49
    dw 0x8C5
    jmp strict near b60 + 0
b60:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x5034
    mov edi, 0xBFD2
    mov ecx, [gs:esi+323872]
    a32 rep movsd
    jno strict near x169
    mov ax, 0x503C
    sbb esi, [di+132]
    lock xadd [gs:di-4039], bx
x169:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    lds ax, [gs:ecx+344408]
    int 49
    dw 0x8C5
    push dword 0x53
    push dword b61 + 0x0
    o32 retf
    times 15 db 0xCC
BITS 32
b61:
    push dword 0xC3
    push dword 0x0
x170:
    retf
    times 14 db 0xCC
x171:
    add sp, 8
    fst qword [ds:edi+edi*4-196440]
    fldpi
    fsin
    fstp st0
    mov [ecx], esi
    push sp
    pop ax
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    pop si
    add edi, eax
    btc dword [es:ecx+32735], 10
    push word 0xBF
    o16 pop ds
    jecxz x172
    or esi, [ecx+20476]
x172:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    dec dword [fs:ecx*8-449528103]
    push dword 771038999
    int 49
    dw 0x8D5
    jmp strict near b62 + 196608
    times 21 db 0xCC
b62:
    sub edi, 4096
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFD
x173:
    pop ebx
x174:
    mov sp, 0x2104
    mov al, [ecx+90112]
    mov eax, [ecx+36864]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [gs:ecx+352604]
    fldz
    fldz
    fdivp st1, st0
    fldcw word [ecx+ecx*8+332131]
    fstp st0
    fstp st0
    fnclex
    fldcw word [ecx+ecx*8+356710]
    int 49
    dw 0x8D5
    jmp strict near b63 + -196608
b63:
    call dword 0xF3:x175 + 0x0
    jmp strict near x176
x175:
    cmp edi, 1
    retf
x176:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0xD3:0xC5F7
    inc byte [ecx+90144]
    cmp di, 16384
    push ebx
    call strict near x177 + 65536
    jmp strict near x178
x177:
    mov ebx, 0x1BB46
    xlatb
    sbb [40962], dh
    neg dword [gs:ecx+32967]
    ret 4
x178:
    not byte [gs:ecx+ebx*4-421147]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 32768
x179:
    bound edx, [348520]
    times 4 db 0xCC
x180:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edx+12], eax
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x181:
    mov dx, [ss:dword 0x10004]
x182:
    int 49
    dw 0x8D5
    mov edx, b64 + 0x30000
    jmp edx
b64:
    mov edi, [356720]
    push dword 0xC3
x183:
    pop es
    times 11 db 0xCC
x184:
    add sp, 4
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [fs:ebx-449699633]
    push dword [ebx+4]
    mov edi, 0x145266
    push edi
    call dword far [ecx+340343]
    enter 0, 0
    leave
    int 49
    dw 0x8D5
    push dword 0x32C2
    push dword 0xBB
    push dword b65
    iretd
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b65:
    xchg cl, [bx]
    int 51
    lea di, [ebx+ebx*8-947574]
    call strict near x185
    jmp strict near x186
x185:
    mov di, 0xBB46
x187:
    shld [ss:dword 0x10000], dx, 4
x188:
    ret
x186:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fcomp qword [ds:edi*8-10773677]
    mov eax, 0xD0FC
x189:
    lock dec byte [es:dword 0x20000]
x190:
    mov ebp, [gs:edi-1260360]
    fild qword [bx+di+29263]
    mov dh, [ds:edi-1338075]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [gs:eax+36607]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x47
    pop gs
    int 49
    dw 0x8D5
    jmp dword far [eax+278657]
    times 7 db 0xCC
BITS 32
b66:
    les eax, [eax+295048]
    mov sp, 3
x191:
    push dword [90112]
x192:
    mov sp, 0x2104
    mov di, 0xD7
    mov ss, di
    mov esp, 0x1000
    push ecx
    pop ebx
    push dword 0x3A17
    popfd
    shr byte [ds:eax*8-10864576], 1
    shld word [edi-1282513], cx, 4
    or word [ds:edi+eax*4-6661304], 0x40
    bsf dx, [es:edi-1208539]
    push ecx
    push edi
    call strict near x193 + 196608
    jmp strict near x194
x193:
    mov ecx, 0x7
    mov edx, 0
    div ecx
    ret 8
x194:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edi-1216727], ebx
    int 49
    dw 0x0
    jmp strict near b67 + 0
    times 7 db 0xCC
b67:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x9FF0
    mov edi, 0x1CFF0
    mov ecx, 40
x195:
    mov eax, [ebp+8]
    mov [edi+4], eax
    shl dword [edi], 1
    add ebp, 12
    add edi, 16
    dec ecx
    jnz strict near x195
    add bx, 83
    mov sp, [348554]
    pushaw
    popaw
    cmp ecx, [edi+124]
    fmul st0, st0
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 7
    mov edx, 7
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x196:
    div ecx
x197:
    shr dword [fs:edi-449644127], 5
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    lfs eax, [edx+332165]
    jc strict near x198
    mov ebp, 0x7A28
    inc eax
    sub [edi-115273], bp
x198:
    int 49
    dw 0xC5
    jmp dword 0xB3:b68
BITS 16
b68:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [ss:di-128]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [es:edi-4099]
    dec bx
    sar di, 5
    fld dword [ss:word 12292]
    sub word [word 16386], 1544
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    btc word [edx+40957], 6
    int 49
    dw 0x1
    jmp strict near b69 + 0
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
b69:
    int 54
    fisub word [ss:word 61440]
    mov [es:edx+40949], ax
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    mov dx, x199
    call dx
    jmp strict near x200
x199:
    cmp [ss:word 57342], dx
    ret 2
x200:
    mov si, 32767
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x201:
    bound si, [ds:dword 340370]
x202:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bx, [es:si+22131]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x203
    sbb ebp, edx
x203:
    push word [si]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    lahf
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x7FFF
    int 49
    dw 0x8D5
    mov cx, b70
    jmp cx
    times 2 db 0xCC
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b70:
    xor dx, cx
    movzx edi, word [ss:si-16382]
    lds si, [dword 348568]
    xchg ebx, [dword 1429504]
    mov bx, 0x47
    mov es, bx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [fs:dword 2148851710]
    pop dword [ss:bx+28601]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    sldt ax
    mov byte [ss:si-32767], 25
    fnclex
    fldcw word [dword 1667484]
    fld1
    fldz
    fdivp st1, st0
    mov [dword 1433598], bl
    fldcw word [dword 1642910]
    fstp st0
    fstp st0
    fnclex
    fldcw word [gs:dword 2149134752]
    btc word [dword 1409026], 6
    int 49
    dw 0x1
    jmp strict near b71 + 0
b71:
x204:
    call word 0xCB:0x5
x205:
    push word [ss:bx+si+4025]
    mov word [dword 1335296], 11860
    mov di, x206
    call di
    jmp strict near x207
x206:
    add di, -71
    pop bx
    jmp bx
x207:
    or [dword 1376260], di
    mov ax, x208
    call ax
    jmp strict near x209
x208:
    mov di, 20
    btc word [es:dword 2148818941], di
    mov ax, [dword 1363966]
    adc di, 2
    or di, -60
    ret
x209:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x210:
    int 0x20
x211:
    popad
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [dword 1359864]
    int 49
    dw 0x8D5
    jmp strict near b72 + 0
    times ((((0x1000 - 38 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 38 - ($ - $$)) & 0xFFF) : 0) nop
b72:
    lfs ebp, [dword 1651106]
    mov bx, [fs:ebp*4+339884]
    cmp ebx, 16384
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, [ss:bx+28705]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    sldt dx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [ds:ebp*8+1641906]
    int 49
    dw 0x8D5
    jmp strict near b73 + 0
    times 13 db 0xCC
b73:
    call word [dword 1659308]
    jmp strict near x213
x212:
    mov ebx, 0x150723
    a32 xlatb
    mov [fs:bx+di-11026], di
    ret
x213:
    mov word [fs:bp+di-7699], 31111
    mov cx, 1
x214:
    test si, dx
    adc word [ss:word 127], 23964
    mov [dword 1363969], si
    loopne x214
    mov [fs:bp+20322], bp
    mov esi, 0x155001
    mov edi, 0x80158FFC
    mov ecx, 100
    a32 rep movsd
    enter 4, 0
    mov [ss:dword 27933], ebx
    leave
    int 49
    dw 0x8D5
    jmp dword 0x63:b74 + 0x20000
BITS 32
b74:
    sub cl, ch
    mov di, 0x4000
    xchg sp, di
    db 0x66
    enter 8, 0
    mov [esi-55713], ebp
    db 0x66
    leave
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    lea ebx, [1376385]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 32768
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x215:
    bound esi, [ebx+266541]
x216:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    add dword [edi+2147416982], 1684206783
    push esi
    pop eax
    mov edi, 0x80
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fst qword [ds:ebx*4-4129161]
    xchg ebp, [1376385]
    call strict near x217 + 65536
    jmp strict near x218
x217:
    dec dword [es:edi-2146107391]
    imul ecx, [ebx-27518], 82
    ret
x218:
    int 49
    dw 0x801
b75:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xFB
    mov es, cx
    mov esi, [es:0x159004]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x219:
    xadd [es:0x159004], edx
x220:
    mov cx, 0x5B
    mov es, cx
    lock xadd [ds:ebx*8-9634694], esi
    shrd dx, dx, 1
    mov ebp, [edi+1659190]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [edi+ebx*4-4080252]
    fstp st0
    test di, 101
    mov ecx, 1
    shl edx, cl
    or dx, [ebx-62342]
    add di, 1
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x221 + 65536
    jmp strict near x222
x221:
    neg edx
    rcl dword [ebx+2], 1
    ret
x222:
    or word [ds:edi*4+1363451], 7966
    int 49
    dw 0x8C5
    jmp dword [ebx+266553]
    times 10 db 0xCC
b76:
    mov [ds:ebp*8-9860360], ebx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    shld dword [ds:1380384], ebx, 26
    imul ecx, [ds:ebp*4-4311682], -100
    cmp ebp, eax
    pushfd
    popfd
    fnclex
    fldcw word [edi+1642813]
    fldpi
    fldpi
    fmulp st1, st0
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x223:
    clts
    times 14 db 0xCC
x224:
    lea eax, [ebx-4]
    fstp st0
    fnclex
    fldcw word [ds:ebx*2-1085250]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    and edx, 2
    fcom qword [edi+1376388]
    fnstsw ax
    and ax, 0xFDFF
    cmp ah, [edi+1355651]
    push edx
    push edi
    call dword [ds:ebx*8-9351750]
    jmp strict near x226
x225:
    and [ebp-1376255], ecx
    add ecx, [ebx+28606]
    ret 8
x226:
    push dword [ds:ebx*4-4125188]
    mov fs, word [edi+1659205]
    int 49
    dw 0x8D5
    jmp dword 0xA3:b77
BITS 16
b77:
    mov esi, 0x14D003
    mov edi, 0x151FFC
    mov ecx, [edi+283084]
    a32 rep movsd
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 3
    mov es, cx
x227:
    xchg bl, [es:dword 0]
x228:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x229:
    xadd [es:dword 0], dl
x230:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    imul word [bp+26974]
    mov ecx, 2
    rcl ax, cl
    mov gs, word [dword 1659340]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    and dx, [esi+1]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [dword 1642959]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cmp word [ebx-12538], -66
    jle strict near x231
    mov dx, 0x8020
    bt word [ebx], 5
x231:
    xor dh, [ss:bx+si+12285]
    int 49
    dw 0x8C5
    jmp strict near b78 + 0
b78:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sub dl, [ss:bx+di-8191]
    movzx ecx, byte [ss:bx+si+12153]
    js strict near x232
    setl dl
    mov [esi-16393], di
    cmp [ss:bx+si+20348], bh
x232:
    mov cx, 0x8D
    mov bp, [ss:di+32766]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    sub bp, 4
    sub [ss:bx+8066], di
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bp, si
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi-1], si
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [ebx+282963]
    int 49
    dw 0x8D5
    jmp word far [edi+283095]
b79:
    fcomp qword [ss:bx+si+1548]
    movzx ebx, word [edi+15064]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    cbw
    sbb eax, [esi+edi*2-2707462]
    movsx eax, word [esi+6650]
    pop word [edi-24537]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esi-1310724]
    push bp
    mov bx, [ss:si-6]
    pop bx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    ja short x233
    mov si, [edi+42338]
x233:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [ss:di+124]
    int 49
    dw 0x8D5
    jmp strict near b80 + 0
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b80:
    mov ebx, 0x15E617
    a32 xlatb
    mov eax, [edi]
    mov bx, [ebx-103961]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    str cx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [edi-57312]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 5
x234:
    sub [edi], eax
    mov ebx, [ss:di-17466]
    movzx ebx, word [ss:di+16]
    loopne x234
    call strict near x235
    jmp strict near x236
x235:
    lock sbb byte [gs:dword 1417216], 98
    mov word [ss:di], 111
    inc dword [edi+29843]
    ret
x236:
    mov [ss:di+12288], cx
    int 49
    dw 0x8D5
    jmp word far [edi+258525]
    times 2 db 0xCC
b81:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x237:
    cmp [ss:dword 0x1FFFF], cx
x238:
    dec byte [edi-57342]
    sbb [ss:di-128], dx
    mov edx, 0x152002
    mov bx, [edi+274913]
    cmp [edx-70209], cx
    dec byte [ss:word 8192]
    int 49
    dw 0x8D5
    jmp word [dword 1667556]
    times 4 db 0xCC
b82:
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    push word 0x3A47
    popfw
    fnclex
    fldcw word [edi+283111]
    fldz
    fldz
    fdivp st1, st0
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    lea bx, [bx+di+22796]
    fstp qword [ss:bx+di+12295]
    fstp st0
    fnclex
    fldcw word [edi+266729]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x239:
    hlt
x240:
    lfs ax, [edx+274921]
    push dword 0x9024
    pop esp
    push sp
    pop ax
    mov [fs:bx+8200], ch
    mov [ss:bx+di+24588], edi
    dec byte [ss:bx+20491]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    sbb si, 16384
    int 49
    dw 0x8D5
    jmp word 0xBB:b83
    times 23 db 0xCC
b83:
    call strict near x241
    jmp strict near x242
x241:
    xor [fs:word 16382], eax
    sub [ss:bx+di-8176], bh
    mov [fs:word 4096], bl
    ret
x242:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [ss:di+5]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    fdiv dword [ss:bx+20490]
    test [ss:bx+di+12298], al
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    call word [ds:edi*4-3894798]
    jmp strict near x244
x243:
    mov ebx, 0x1584E4
    a32 xlatb
    ret
x244:
    int 49
    dw 0x8C5
    jmp word 0xAB:b84
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b84:
    lock cmpxchg [ss:bx+di-8176], dx
    lock sub [fs:bx+di+27416], ax
    lea bx, [di+25828]
    mov [edx+30702], bx
    int 49
    dw 0x8D5
    push word b85
    ret
    times 2 db 0xCC
b85:
x245:
    db 0xF0
    mov eax, [ss:di+2]
x246:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    inc ebp
    and di, [edi+edx*4-5564440]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    sar word [ss:bx-19413], 9
    mov dx, 0xDA3
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x247:
    mov es, dx
x248:
    push si
    call strict near x249
    jmp strict near x250
x249:
    mov di, [ebx+240912]
    mov bx, [fs:di+6971]
    ret 2
x250:
    mov bl, [ss:di-30522]
    call strict near x251
    jmp strict near x252
x251:
x253:
    lmsw dx
    times 9 db 0xCC
x254:
    mov [fs:di-28417], bp
    ret
x252:
    push dword [ss:di-30528]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ss:di-30531], ebp
    int 49
    dw 0xC5
    jmp word [edx+271443]
    times 15 db 0xCC
b86:
    mov bp, 0xFC0E
    shld word [bp-14912], dx, 2
    mov bp, 0x8F
    mov gs, bp
    lgs si, [edx+271448]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0x141FF8
    mov ebp, 0x5100
    mov ecx, 8
x255:
    shl word [ebp+8], 1
    add [ebp], ax
    add edx, 1
    add ebp, 4
    dec ecx
    jnz strict near x255
    dec word [bp+di-9734]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 20
x256:
    add ebp, 0
    sbb al, dl
    mov si, [ds:edx*4-3843793]
    mov esi, [ss:di-4098]
    loop x256
    mov [ss:di-13252], si
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    inc cx
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [fs:di-25825], 0xFFFF
    xor edx, edx
    div dword [fs:di-25825]
    int 49
    dw 0x0
    cmp bx, dx
    js strict near b87 + 0
    jns strict near b87 + 0
    times 16 db 0xCC
b87:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [bp+124]
    fild word [bp+di+31511]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x257:
    pop word [ss:di+11027]
x258:
    mov sp, 0x9020
    mov dx, 0x51A0
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    rcr word [bp+64], 1
    or esi, edi
    fild dword [ss:dword 20888]
    fxtract
    fstp qword [fs:bp+di-22043]
    fstp dword [ds:ebp+1376256]
    fnclex
    mov byte [bp+di+31515], 15
    int 49
    dw 0x8C5
    jc strict near b88 + 0
    jnc strict near b88 + 0
b88:
    adc edx, [fs:bp+di+18815]
    or dl, [bp+di+27006]
    mov word [ss:di-12997], 4186
    mov eax, [dword 1327104]
    int 54
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0x14B100
    mov ebx, 0x15E100
    mov ecx, 5
x259:
    xor [edx+1], ax
    add edx, 2
    add ebx, 2
    dec ecx
    jnz strict near x259
    xor dword [fs:bp+16023], 633514477
    fadd qword [fs:bx+di-27145]
    int 49
    dw 0x8C5
    jmp word 0xBB:b89
    times 9 db 0xCC
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
b89:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xDFFE
    test bp, di
    int 54
    fstp tword [ss:bx-4]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    push bp
    call word [ebx+225529]
    jmp strict near x261
x260:
    or si, 2
    in eax, 0x4E
    ret 4
x261:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    sub ecx, [ss:bx+28942]
    int 49
    dw 0x8D5
    jmp strict near b90 + 0
b90:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [edx+311549]
    lds si, [ds:ebp*2+1601238]
    jnz short x262
    inc si
x262:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xD3
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x263:
    mov ds, bx
x264:
    mov fs, word [ebx-1100505]
    push cx
    mov bp, [bx+di-7642]
    pop dx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    jnc strict near x265
    mov [fs:bx+4270], bp
x265:
    pop cx
    pop ax
    pop cx
    int 49
    dw 0x8D5
    jmp strict near b91 + 0
b91:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
x266:
    jmp word near [fs:dword 0x10001]
x267:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 200
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x268:
    bound dx, [ebx-1084119]
x269:
    jbe short x270
    xor di, [dword 210]
x270:
    mov di, 0x43F0
    neg ax
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [word 5088]
    dec bp
    push sp
    pop bp
    int 49
    dw 0x8D5
    jmp word far [ds:ebx-1100499]
b92:
    add ebp, 1798321114
    sidt [word 17391]
    call strict near x271
    jmp strict near x272
x271:
    test [ss:bx-9383], bl
    setns bh
x273:
    call word far [dword 292358]
x274:
    mov dx, 585
    bt word [di+16], dx
    ret
x272:
    sub [fs:word 10752], di
    int 54
    fdiv qword [dword 17456]
    int 49
    dw 0x8D5
    jmp strict near b93 + 0
    times 18 db 0xCC
b93:
    lea ebp, [di+1546]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ds:bp+di-17388], 68
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x275:
    movsx bx, byte [ss:dword 0x10001]
x276:
    mov ax, [ds:ebp*4+200226]
    or word [ds:ebp*4-56806], 0x1000
    bsr si, [ds:bp+di-17384]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [bp+di-17380]
    fild word [fs:bp+30213]
    fprem
    fstp st1
    fstp tword [ds:bp+di+32503]
    int 49
    dw 0x40
    mov cx, b94
    jmp cx
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b94:
    add ax, 12304
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x7
    mov dx, 0
    div cx
    cmp ax, si
    js strict near x277
    mov bp, 0x2
    lsl cx, word [dword 284174]
    mov bx, 0x9FFD
x277:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    or ebp, eax
    int 49
    dw 0x8C5
    jmp strict near b95 + 0
    times 18 db 0xCC
b95:
    xor dword [dword 4294935152], -13
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x278:
    mov ss, word [dword 267792]
x279:
    mov si, 0xB3EC
    mov di, 0x54E8
    mov cx, 5
x280:
    shl dword [di+1], 1
    mov dword [di+1], 0x55
    add si, 4
    dec cx
    jnz strict near x280
    mov ds, word [dword 275986]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D4
    jmp strict near b96 + 0
b96:
    mov si, 0xC002
    fldcw word [dword 1724972]
    mov ax, 3607
    bts word [ss:si-24581], ax
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x2F22
    and ah, [fs:si+12286]
    test word [fs:si-16385], -114
    lds eax, [dword 1716782]
    xor cx, [fs:di-9449]
    mov di, [ds:dword 250373]
    fxam
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x0
    int 49
    dw 0x8C5
    jmp strict near b97 + 0
    times 21 db 0xCC
b97:
    jz short x281
    mov ebx, 0xFFFFFBCC
    a32 xlatb
x281:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 5
x282:
    or di, [fs:si-20483]
    loope x282
    mov ax, [dword 274952]
    mov ecx, 1
    ror eax, cl
x283:
    jmp dword 0x0:0x0
x284:
    mov edi, 0xB00C
    xchg esp, edi
    enter 4, 0
    leave
    int 49
    dw 0x8C5
    mov di, b98
    jmp di
    times 12 db 0xCC
b98:
    sub word [si+24535], 3386
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fstp dword [si+32719]
    jnz strict near x285
    mov [ecx+4], di
    shr ax, 1
    sar byte [word 45367], 1
x285:
    add bp, [ecx-56]
    cli
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lock add [si+16383], dx
    sti
    int 49
    dw 0x8D5
    jmp word 0xA3:b99
    times 13 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b99:
    btr dword [si+23652], 18
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [ecx+266761]
    fld1
    fldz
    fdivp st1, st0
    mov edx, [gs:ecx-449261997]
    fst dword [si+16384]
    fstp st0
    fstp st0
    fnclex
    fldcw word [edx+edx*8-12008953]
    cmp word [si+16384], 107
    sbb [si+16382], ch
    mov [dword 5], bx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cmc
    lea ax, [si+16383]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    neg bx
    jnc strict near x286
    cmp word [fs:si-2], 32686
    and [si+16383], ax
    sub dl, [ecx]
x286:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ss:word 32769], ah
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 7
    mov dx, 7
x287:
    div cx
x288:
    int 49
    dw 0x0
    jmp word 0xBB:b100
b100:
    push ax
    call word [ecx+274955]
    jmp strict near x290
x289:
x291:
    bsf cx, [ss:dword 0x1FFFF]
x292:
    ret 2
x290:
    lgs eax, [ecx+274957]
    push word 0x17
    pop es
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    lea cx, [si-14101]
    push esi
    mov ebx, [ss:word 45064]
    pop edi
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0x147A63
    push ecx
    int 49
    dw 0x0
    mov dx, b101
    jmp dx
b101:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ss, word [dword 274970]
    mov esp, 0xBFEE
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, [eax+254546]
    push di
    pop cx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov [eax-2], si
    mov dx, x293
    call dx
    jmp strict near x294
x293:
    mov [si-18872], ax
    ret
x294:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [di+1731]
    int 49
    dw 0x8D5
    jmp word far [ecx+227266]
b102:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fcom qword [di+4]
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    test [es:si+6123], bp
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [es:word 28661], 88
    mov si, 0x7F73
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    sub di, -4096
    push word [si-6366]
    pop word [di-23190]
    push word 0x5B
    pop ds
    int 49
    dw 0x8D5
    push word 0x3A02
    push word 0xAB
    push word b103
    iretw
    times 5 db 0xCC
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b103:
    mov cx, 2
x295:
    or si, [fs:word 0]
    loop x295
    cwd
    push dword [es:word 4090]
    push dword 0x14BFF8
    call word 0x10F:0x77B5
    mov bp, 0x9FF3
    db 0x66
    enter 8, 3
    db 0x66
    leave
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp strict near b104 + 0
    times 21 db 0xCC
b104:
    mov ax, [dword 1651288]
    mov di, 195
    bound di, [dword 1667674]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x1B
x296:
    mov ds, cx
    times 15 db 0xCC
x297:
    push sp
    pop cx
    mov [dword 1390576], ecx
    sbb ebp, ebx
    sub bp, 4096
    push di
    call dword far [dword 1659486]
    jmp strict near x299
BITS 32
x298:
    xchg ebx, eax
    mov cl, 28
    shl edx, cl
    retf 2
BITS 16
x299:
    fild word [es:di-197]
    int 49
    dw 0xC5
    push word b105
    ret
    times 8 db 0xCC
b105:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:di+8002], bx
    and [es:di-20670], dh
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xA003
    enter 32, 3
x300:
    shl word [ss:dword 0x20000], 1
    times 14 db 0xCC
x301:
    leave
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    add dx, 1
    mov ax, 0x1FFD
    sbb cx, [dword 1343484]
    mov bx, 0xF234
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    or bx, 0x1
    bsr di, bx
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    push bp
    call word [dword 1659494]
    jmp strict near x303
x302:
    dec ebx
    setl dl
    mov esi, 0xB08A612E
    ret 4
x303:
    int 49
    dw 0x8D4
    mov dx, b106
    jmp dx
    times 20 db 0xCC
b106:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [esi+1334519490], -70
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fcomp dword [dword 1411494]
    fadd dword [gs:esi+883628776]
    neg edi
    mov di, 1
    mov gs, di
x304:
    test [gs:dword 1310720], ah
    times 15 db 0xCC
x305:
x306:
    cmpxchg [gs:dword 1310720], ah
x307:
    push word 0x3A47
    popfw
    mov cx, 0
x308:
    idiv cx
x309:
    add eax, [ds:esi+1334501072]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x15060C
    a32 xlatb
    call dword 0xBB:x310
    jmp strict near x311
x310:
    mov [es:bx+si-14442], ecx
    o32 retf
x311:
    int 49
    dw 0x8D5
    jmp strict near b107 + 0
    times 15 db 0xCC
b107:
    ja short x312
    pushaw
    popaw
x312:
    mov bp, 0xA0B7
    mov dx, 0x34D
    out dx, ax
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp+8]
    dec bx
    mov [ebx+3], si
    add si, 1
    int 49
    dw 0x8D5
    push dword 0xF3
    push dword b108 + 0x30000
    o32 retf
    times 1 db 0xCC
BITS 32
b108:
    call dword far [esi+1334759737]
    fnstcw word [ds:esi*8+2076310807]
    sub edx, [ds:ebx*8-9595288]
    mov ebp, 4044
    btr dword [esi+1334443733], ebp
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0x53:x313 + 0x10000
    jmp strict near x314
x313:
    mov bp, [ds:esi*2-1627099118]
    retf
x314:
    int 49
    dw 0x1
    jc strict near b109 + -196608
    jnc strict near b109 + -196608
    times 12 db 0xCC
b109:
    int 53
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push ecx
    pop edi
    mov ebx, 0x1FF4
    mov esp, ebx
    cmp si, dx
    pushfd
    popfd
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    js short x315
    xor eax, [es:ebx+42454]
x315:
    mov [es:ebx+ebp*2+65577], ebx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push ebx
    push edx
    call dword far [1667699]
    jmp strict near x317
BITS 16
x316:
    adc [ds:ebx*8+1327200], ax
    and esi, ebx
    mov cl, [fs:word 20512]
    o32 retf 8
BITS 32
x317:
    cli
    mov dword [1388536], 1947603193
    sti
    int 49
    dw 0x8C5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x15402F, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF2, 0xC
    DESC 0x140000, 0xFFFFF, 0xF2, 0xC
    DESC 0x140000, 0xFFFFF, 0xF2, 0xC
    DESC 0x14FC18, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF2, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x90E25FAE, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0x14DAE5, 0xFFFFF, 0xF2, 0xC
    DESC 0x1AE063E7, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
    DESC 0x140000, 0xFFFF, 0xF3, 0x0
    DESC 0x150000, 0xFFFF, 0xF3, 0x0
    DESC 0x16FF00, 0xFFFF, 0xF2, 0x0
    DESC 0x170010, 0xFFFF, 0xF3, 0x0
    DESC 0x148000, 0xFFFF, 0xF2, 0x0
    DESC 0x140031, 0xFFFF, 0xF3, 0x0
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
fttab:
    dw x14, x15
    dw x18, x19
    dw x36, x37
    dw x43, x44
    dw x45, x46
    dw x48, x49
    dw x50, x51
    dw x52, x53
    dw x56, x57
    dw x59, x60
    dw x65, x66
    dw x70, x71
    dw x76, x77
    dw x80, x81
    dw x85, x86
    dw x93, x94
    dw x95, x96
    dw x99, x100
    dw x101, x102
    dw x106, x107
    dw x110, x111
    dw x112, x113
    dw x122, x123
    dw x126, x127
    dw x128, x129
    dw x130, x131
    dw x133, x134
    dw x138, x139
    dw x140, x141
    dw x145, x146
    dw x149, x150
    dw x157, x158
    dw x163, x164
    dw x165, x166
    dw x167, x168
    dw x170, x171
    dw x173, x174
    dw x179, x180
    dw x181, x182
    dw x183, x184
    dw x187, x188
    dw x189, x190
    dw x191, x192
    dw x196, x197
    dw x201, x202
    dw x204, x205
    dw x210, x211
    dw x215, x216
    dw x219, x220
    dw x223, x224
    dw x227, x228
    dw x229, x230
    dw x237, x238
    dw x239, x240
    dw x245, x246
    dw x247, x248
    dw x253, x254
    dw x257, x258
    dw x263, x264
    dw x266, x267
    dw x268, x269
    dw x273, x274
    dw x275, x276
    dw x278, x279
    dw x283, x284
    dw x287, x288
    dw x291, x292
    dw x296, x297
    dw x300, x301
    dw x304, x305
    dw x306, x307
    dw x308, x309
ktab:
    times 33 db 0
    dd 0x172010
    times 4057 db 0
    dd 0x88615E42
    dw 100
    dw 199
    times 2 db 0
    dw 0x35F
    dw 0x37F
    times 1 db 0
    dd 16
    dw 0x1
    dw 0xB7
    times 2 db 0
    dw 0x35F
    times 1 db 0
    dw 0x37F
    times 2 db 0
    dw 0xB7F
    dd x25
    dw 0xBB
    dw 0xD000
    dw x27
    times 2 db 0
    dd x30
    dw 0xAB
    times 3 db 0
    dd x38
    dw 0xBB
    dw 0x37E
    dw 0x37F
    dd 64
    dw 0x57C9
    dw 0xE3
    dd x41 + 0x10000
    dw 0x53
    dw 0x0
    dw 0x83
    times 1 db 0
    dd 0x725E
    times 2 db 0
    dw 59361
    dw 0xD3
    times 2 db 0
    dd 0x142FD8
    dw 0x35F
    dw 0x37F
    times 3 db 0
    dw 0x6F
    dw 0x300B
    dw 0xD01C
    dw 0x8FEF
    dw 0xF
    dw 0x583
    dw b19
    dw 0x6F
    dw 0x252D
    dw 0x10F
    dw 33885
    dw 0x73
    dw x72
    dw 0xAB
    times 1 db 0
    dw b21
    dw 0x7FC3
    dw 0xD040
    dd 0x151BE0
    dw 0xE460
    dw 0x117
    dw 0x7010
    dd 0x100E1
    dw 0xA3
    times 1 db 0
    dw 0x6F
    dw 0xF7F
    dw 0x7C9B
    dw 0x11F
    dd 0x7FFFFFFF
    dw 0x37
    dd 0x143F81
    dw 0x1B
    times 2 db 0
    dd 0x15BFFC
    dd 0x14CFFE
    dw 0xFFFF
    dw 0x3F
    dw 0xFB8
    times 1 db 0
    dw 33
    dd 0xCF6E626
    times 3 db 0
    dw 0x9D62
    dw 0xDB
    dd x117 + 0x0
    dw 0xF3
    dd b43 + 0x0
    dw 0x63
    dd b45 + 0x20000
    times 3 db 0
    dd 100
    dd 199
    dw 0x30DB
    dd 64
    dd 100
    dd 199
    dd x143 + 0x20000
    dw 0x53
    dd b48 + 0x30000
    times 1 db 0
    dd 7
    dd x147 + 0x30000
    dd 0x47573EA7
    dw 0x10F
    dw 0x8F
    dw 21171
    dw 0xFB
    times 1 db 0
    dw x151
    times 1 db 0
    dw 0x925D
    dw 0x107
    dw 33
    times 1 db 0
    dw 0x35F
    times 3 db 0
    dw 0x37F
    dw 0x213F
    dd b54
    dw 0xBB
    dw x159
    dw 0xAB
    dw 0x503C
    dw 0xF038
    dw 0x8F
    dw 0x1FFD
    dd b57 + 0x30000
    times 2 db 0
    dw 0x6023
    dw 0x10F
    times 2 db 0
    dd b58
    dw 0xAB
    dw 0x35F
    dw 0x37F
    dd 0x2108
    dd 2
    dw 0xEFD1
    dw 0xEF
    dw 0x37E
    times 2 db 0
    dw 0x37F
    times 1 db 0
    dw 0x37F
    dd 100
    dd 199
    dd 0x15AFFE
    times 3 db 0
    dd 0xB7D60E20
    dw 0x10F
    dd b66 + 0x0
    dw 0xF3
    times 1 db 0
    dd 0x14D0F8
    dw 0x8F
    dw 0x3FE0
    dd 0x15B008
    dw 0x5F
    dw 100
    dw 199
    times 2 db 0
    dw 0xFFFF
    dw 0x5B
    dw 0x37B
    dw 0x37F
    dw 0x37F
    dd 0x7F
    dw 0x27
    dw 0xAFFF
    dw 0x8F
    dw x212
    dd 100
    dd 199
    dd 0x1576A1
    dd b76 + 0x30000
    dw 0x35F
    dw 0x37F
    dd x225 + 0x30000
    dw 0x5B
    dd 1
    dw 0x87
    times 1 db 0
    dw 0x1001
    times 3 db 0
    dw 0xFF
    times 1 db 0
    dw b79
    dw 0xBB
    times 2 db 0
    dw b81
    dw 0xA3
    dw 0x56EC
    times 1 db 0
    dw b82
    times 1 db 0
    dw 0x37E
    dw 0x37F
    dw 0x3FFC
    dw 0xBF
    times 3 db 0
    dw x243
    dw 0x84E5
    dw b86
    times 3 db 0
    dw 0xD7F1
    dw 0xAF
    times 1 db 0
    dw 0x77F
    times 1 db 0
    dw x260
    times 2 db 0
    dd 0xB10D
    times 3 db 0
    dw 0x5FFE
    dw 0x37
    dw 0xCF
    dw 100
    dw 199
    dw b92
    dw 0xB3
    times 2 db 0
    dw 0x0
    dw 0x83
    dw 0x80
    times 2 db 0
    dw 0xA7
    dw 0x9AB
    dw 0x77
    dw 0xF7F
    dd 0x141004
    dw 0xF
    dw 0xEB1A
    times 1 db 0
    dw 0x80
    dw 0x37B
    dd 0x14D001
    dw 0x37F
    dw x289
    dd 0x2FD1
    dw 0xAF
    dw 0xE7
    dd 0xBFEE
    times 3 db 0
    dw 0xE005
    dw b102
    dw 0xB3
    dw 0x1FF5
    dw 100
    dw 199
    dd x298 + 0x20000
    dw 0x63
    times 2 db 0
    dw x302
    dd 0x5A52A2EC
    dw 0xEB
    dw 0xB7F
    dw 0x5FEC
    times 1 db 0
    dd x316
    dw 0xBB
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
    mov dword [NIDT + 3 * 8], 0x530000 + ((l3h - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 3 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x0) & 0xFFFF0000)
    mov dword [NIDT + 4 * 8], 0x530000 + ((l3h - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 4 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x0) & 0xFFFF0000)
    mov dword [NIDT + 50 * 8], 0x530000 + ((l3h - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 50 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x20000) & 0xFFFF0000)
    mov dword [NIDT + 51 * 8], 0x530000 + ((l3h - $$ + 0x30000) & 0xFFFF)
    mov dword [NIDT + 51 * 8 + 4], 0x0000EF00 + ((l3h - $$ + 0x30000) & 0xFFFF0000)
    mov dword [NIDT + 52 * 8], 0x530000 + ((l3h - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 52 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x20000) & 0xFFFF0000)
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
    mov ecx, 72
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, KPHY
    mov ecx, 1183
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x38FD94D6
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
x318:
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
    jb x318
    mov edi, 0x140
x319:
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
    jb x319
    mov edi, 0x16F
x320:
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
    jb x320
    mov edi, 0x170
x321:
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
    jb x321
    mov edi, 0x190
x322:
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
    jb x322
    mov edi, 0x27
x323:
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
    jb x323
    mov edi, 0x28
x324:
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
    jb x324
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
