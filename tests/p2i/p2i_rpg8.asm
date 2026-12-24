; p2i_rpg8: random 32-bit and 16-bit code of level 3 whose pages keep vanishing, 8 of 21: every block's registers, flags and memory. The words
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
; h_dp: random level 3 code under demand paging (mkrand6.py ): seed 13, 110 blocks, at most 9 pages there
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
    times ((0x1000 - 39 - ($ - $$)) & 0xFFF) nop
s0:
    mov ebx, 0x14B004
    mov edx, 0x15F004
    mov eax, 0x14B088
    mov ebx, [ds:eax+32624]
    mov ebx, [ds:edx-22181]
    mov edx, [ds:edx-90108]
    mov esi, [ds:eax+0]
    add ebx, [ds:eax+64]
    mov ebx, 0x15BFFE
x1:
    mov edx, strict dword 0x14BFFE
x2:
    mov eax, strict dword 0x15C00A
    ret
    times ((0x1000 - 11 - ($ - $$)) & 0xFFF) nop
s1:
    mov esi, 0x159001
    mov ebp, 0x146FF0
    mov ebx, 0x159001
    mov ebp, [ds:ebp+81940]
    imul esi, [ds:esi-83985]
    mov ebx, [ds:ebx-72443]
    mov ecx, [ds:0x151000]
    mov esi, [ds:0x143FFF]
    mov esi, [ds:0x15E001]
    mov ecx, [ds:0x14BFF8]
    mov ebp, [ds:0x154FFF]
    mov ecx, [ds:0x159FFC]
    mov ecx, [ds:0x154315]
    mov ebp, [ds:0x15E004]
x3:
    mov ebp, strict dword 0x156E5D
x4:
    mov ebx, strict dword 0x143002
    ret
    times ((0x1000 - 34 - ($ - $$)) & 0xFFF) nop
s2:
    mov ecx, 0x15E002
    mov eax, 0x15E004
    mov esi, 0x15F1C5
    push ecx
    pop esi
    movzx esi, byte [ds:eax-53836]
    mov esi, [ds:eax-45656]
    add esi, [ds:ecx+124]
    mov esi, 0x1511EE
    xor ecx, [ds:ecx-91055]
    mov eax, 0x15E00C
    mov esi, [ds:esi-33262]
    movzx esi, byte [ds:eax-65552]
x5:
    mov eax, strict dword 0x156000
x6:
    mov esi, strict dword 0x80
    ret
    times ((0x1000 - 17 - ($ - $$)) & 0xFFF) nop
s3:
    mov edi, 0x150FF8
    mov ecx, 0x143004
    mov edx, 0x14CFFF
    mov esi, [ds:ecx+40954]
    mov edx, [ds:edx+75326]
    mov ecx, 0x150FF9
    mov edi, [ds:edi+4103]
    mov edi, [ds:ecx-1]
    mov edx, [ds:ecx+56347]
    push edx
    pop esi
x7:
    mov ecx, strict dword 0x148031
x8:
    mov edx, strict dword 0x148033
    ret
    times ((0x1000 - 43 - ($ - $$)) & 0xFFF) nop
s4:
    mov esi, 0x142000
    mov ebp, 0x15C002
    mov eax, 0x15BF82
    mov ebp, [ds:eax-44929]
    mov ecx, [ds:esi+106494]
    mov ecx, [ds:esi+49144]
    movzx esi, byte [ds:eax-81794]
    mov ebp, [ds:eax+16]
    sub ecx, [ds:eax+8718]
    sub esi, [ds:eax-4]
    mov ecx, [ds:eax+4222]
    mov ebp, [ds:eax+8]
    mov ebp, 0x153517
    mov esi, [ds:ebp+12]
x9:
    mov ebp, strict dword 0x15351B
x10:
    mov eax, strict dword 0x15EFFF
    ret
    times ((0x1000 - 23 - ($ - $$)) & 0xFFF) nop
s5:
    mov edx, 0x15E004
    mov ebp, 0x14B004
    mov esi, 0x15E007
    mov ebp, [ds:edx-24588]
    push edi
    pop edx
    push esi
    pop edx
    push edi
    pop edi
    mov esi, 0x15E007
    push esi
    pop edi
    movzx edi, byte [ds:esi+64]
    push edi
    pop esi
    mov edx, 0x15EFF8
    mov esi, 0x144FFD
x11:
    mov ebp, strict dword 0x145005
x12:
    mov esi, strict dword 0x14A000
    ret
lstart:
BITS 32
b0:
    push dword [esp-148861]
    pop dword [1370320]
    lfs ebx, [esp+114720]
    push dword [ds:ebx*4-4251267]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov ss, word [ebx+236995]
    mov esp, 0x6FFC
    pushaw
    popaw
    mov esi, 0x15E000
    mov edi, 0x14BDDE
    mov ecx, 7
    gs rep lodsb
    inc byte [edi+66114]
    mov bp, 0xDF
    lsl edx, ebp
    sub sp, -24576
    push dword 0x3AC7
    popfd
    fld qword [ecx+1314800]
    mov sp, [ebx+228810]
    lea esp, [esp+2]
    int 49
    dw 0x8D5
    jmp strict near b1 + 0
b1:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sub ebx, -4096
    mov ebx, 0x15E017
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fstp tword [ds:edi*2-1285061]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    inc bx
    int 49
    dw 0x8D5
    push dword 0x3A16
    push dword 0xA3
    push dword b2
    iretd
BITS 16
b2:
    les di, [ds:ebx+208880]
    pushfd
    popfd
    fild dword [dword 1433625]
    mov esi, 0x155FFF
    mov edi, 0x1AF3C
    mov ecx, [dword 1667084]
    a32 rep lodsd
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    sbb bp, 4
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [ecx+1409056]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [dword 1433756]
    sets bh
    mov cx, 0x3
    mov dx, 0
    div cx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 2
    mov fs, bx
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x13:
    pop word [fs:dword 4294967292]
x14:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x15:
    neg word [fs:dword 4294967292]
    times 16 db 0xCC
x16:
    int 49
    dw 0x0
    push word 0x3A16
    push word 0xB3
    push word b3
    iretw
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b3:
    shld ax, di, 6
    jnc short x17
    mov word [gs:edi*4+938768], 32632
x17:
    int 50
    sbb si, [es:di+4355]
    mov [es:di+1548], di
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xFFFF
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    fnstenv [es:word 24626]
    fldenv [es:di+24627]
    mov di, 0x6032
    mov cx, 7
    mov eax, 0x68
    rep stosd
    into
    mov esi, 0x149B59
    int 49
    dw 0x8D5
    jmp strict near b4 + 0
b4:
    fbld tword [es:si+72]
    fstp st0
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    btc dword [edi+1318830], 23
    mov ds, word [esi+300216]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xC012
    enter 4, 2
    leave
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xEF
    mov ds, ax
    dec bp
    int 49
    dw 0x8D5
    push word b5
    ret
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b5:
    verr word [gs:edi+1568710]
    lea esi, [esi-1305433]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xD002
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    seta byte [gs:esi+1376255]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ebp, -4
    add ecx, [gs:dword 1433694]
    and si, ax
    int 49
    dw 0x8C5
    jmp strict near b6 + 0
    times 3 db 0xCC
b6:
    mov [edi-65042], bx
    sbb ax, -71
    lea bp, [edi+16374]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    ficom dword [es:edi+36851]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0xFFFFFFFE
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    push word [ds:bp+si+24510]
x18:
    int 0x1
x19:
    sbb [es:bp+si-8198], ax
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    and bl, [es:esi+103141]
    mov si, x20
    call si
    jmp strict near x21
x20:
    mov bp, 0x6000
    xor bx, [di-4176]
    adc ax, di
    ret
x21:
    mov eax, 0xC004
    xchg esp, eax
    int 49
    dw 0x8D5
    jmp dword 0xF3:b7 + 0x10000
    times 4 db 0xCC
BITS 32
b7:
    mov bp, 0xC014
    enter 32, 4
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:edi*4-336176], ebp
    leave
    cmp edi, -115
    xchg si, [gs:edi+1349538]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
x22:
    mov eax, cr0
x23:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0x148082
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:edi+1343500], ax
    mov edx, 0xCFFF
    mov ebx, 0x1FF0
    mov ecx, 17
x24:
    cmp [ebx], eax
    mov [ebx+4], al
    cmp [ebx], eax
    add edx, -4
    add ebx, 4
    dec ecx
    jnz strict near x24
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cbw
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, [gs:edi+1343492]
    mov [es:edi*8-598490], ecx
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [es:ebx+ecx*2+340002]
    int 49
    dw 0x8D5
    push dword 0x3A12
    push dword 0xAB
    push dword b8
    iretd
    times 14 db 0xCC
BITS 16
b8:
    xor bp, [es:bx+di-70]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [di-16538]
    push dword 0x150004
    call dword far [es:ecx+356442]
    mov si, 0xFFE
    mov di, 0x74F2
    mov cx, [gs:edi*8+878736]
    rep movsw
    mov dx, 0x349
    in eax, dx
    cwde
    mov bp, 0xC006
    db 0x66
    enter 32, 2
    db 0x66
    leave
    jc strict near x25
    aaa
    mov edi, 0x157004
x25:
    mov si, [es:dword 331874]
    and dx, 4096
    mov ax, [bx-8241]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    jz short x26
    in al, 0x5C
x26:
    push cx
    push word 28693
    call word far [gs:ebx+1642480]
    int 49
    dw 0x8D5
    jmp word [gs:dword 1650728]
    times ((((0x1000 - 35 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 35 - ($ - $$)) & 0xFFF) : 0) nop
b9:
    mov sp, 1
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x27:
    push ebp
    times 13 db 0xCC
x28:
    mov sp, 0xC004
x29:
    lss di, [es:ecx+ebx*2+323586]
    times 19 db 0xCC
x30:
    add dword [es:bx+4105], 543159840
    cmp ax, [bx+si+16466]
    call dword 0x11F:0xF01BCDCD
    int 49
    dw 0x8D5
    jmp dword 0xBB:b10
    times 5 db 0xCC
b10:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lea edi, [bx+si-12966]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x31
    cmp esi, [es:ecx+106552]
x31:
    mov cx, [es:bx+di-17814]
    push cx
    push word 7528
    call dword 0xE3:0xE12DB878
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xA7
    pop es
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    sbb [es:dword 121213], ah
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [gs:edi+edi*2+1599355]
    inc word [gs:eax*4+1376032]
    int 49
    dw 0x8D5
    jmp word [es:eax*2+335794]
    times 13 db 0xCC
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
b11:
x32:
    db 0x66, 0xE9
    dd 0x476E3
x33:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    cdq
    or word [es:bx+di-11721], 15279
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x34:
    cmpxchg [ss:dword 0x80000000], dh
x35:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    enter 16, 0
    db 0x66
    leave
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fcom dword [bx-24558]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    and bp, [es:word 17222]
    bswap ecx
    int 49
    dw 0x8C5
    jmp dword 0x63:b12 + 0x20000
    times 13 db 0xCC
BITS 32
b12:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    or cl, [edi+654]
    xor esi, 52
    adc dword [edx+51184], 84
    push dword 88
    push dx
    push word 5425
    call word 0xE3:0x762C
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    push word 24346
    call word far [gs:ebx+1658883]
    and di, [edi+39737]
    push ebx
    mov eax, x36 + 0x10000
    call eax
    jmp strict near x37
x36:
    mov edx, 0x147FFC
    mov byte [es:ebx+16331], 40
    ret 4
x37:
    push sp
    pop cx
    fnclex
    fldcw word [gs:ebx+1650696]
    fldpi
    fldpi
    fmulp st1, st0
    add ecx, 2
    add ebx, -4
    fld1
    fstp st0
    fstp st0
    fnclex
    fldcw word [es:edx-991169]
    bt dword [edx-1335120], 27
    int 49
    dw 0x1
    jc strict near b13 + 131072
    jnc strict near b13 + 131072
    times 10 db 0xCC
b13:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    add edx, 1
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    lds cx, [gs:1667137]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [edx-1015739]
    int 54
    fnsave [esi+ebx*8-1368522]
    frstor [ebx+12233]
    mov edi, 0x4FF9
    mov ecx, 27
    mov eax, 0x1
    rep stosd
    push esi
    push esi
    call dword far [ecx+edx*2-2359220]
    jmp strict near x39
BITS 16
x38:
    mov edx, 0x2
    xchg ebx, ecx
x40:
    call word far [gs:esi*8-8942025]
x41:
    lea ebp, [esi-1237070]
    o32 retf 8
BITS 32
x39:
    and eax, eax
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 2
    bts dword [es:esi-1302100], eax
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    or dx, [es:ebp+64]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0x14AFF8
    mov [edi+132], edi
    int 49
    dw 0x8C5
    jmp dword 0x63:b14 + 0x30000
b14:
    mov eax, edi
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [edi+307179]
    lock add [esi-1245254], eax
    push dword 0x3282
    popfd
    mov ebp, [esi-970735]
    sbb esi, [ds:ebp*4-5321403]
    mov esi, [edi+57237]
    push dword 0x3202
    push dword 0x83
    push dword 0x0
x42:
    iretd
x43:
    pop dword ecx
    pop dword esi
    pop dword eax
    o32 fnsave [edi+69421]
    o32 frstor [es:ebp-1245462]
    mov edi, 0x15F92
    mov ecx, 27
    mov eax, 0x7FFFFFFF
    rep stosd
    int 49
    dw 0x8D5
    jmp dword 0xA3:b15
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b15:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x44:
    movzx edi, byte [dword 4294967294]
    loop x44
    fldcw word [ds:dword 344152]
    push dword 0xA3
    push dword 0x10086
x45:
    o32 retf
    times 1 db 0xCC
x46:
    pop dword eax
    pop dword eax
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmp eax, ebp
    mov [dword 32767], bl
    fnclex
    fldcw word [dword 352346]
    fldpi
    fldpi
    fmulp st1, st0
    fwait
    fstp st0
    fnclex
    fldcw word [dword 335964]
    xor word [dword 80324], 31665
    movsx ebp, word [dword 4294964712]
    adc dl, cl
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x47:
    invd
x48:
    mov cx, [dword 102429]
    int 49
    dw 0x8D5
    jmp strict near b16 + 0
    times 20 db 0xCC
b16:
    mov di, 0x8000
    mov di, [dword 352350]
    db 0xD4, 0x47
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    add si, si
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0xB3:x49
    jmp strict near x50
x49:
    lea ebp, [di-14493]
    sub bx, 118
    mov [es:ebp+ebp*8-355276], si
x51:
    push dword [ss:dword 0x20000]
    times 19 db 0xCC
x52:
    o32 retf
x50:
    fnclex
    fldcw word [ds:dword 352352]
    fldz
    fldz
    fdivp st1, st0
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xFFFF
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [gs:ebp+1278070]
    mov di, 0xFB
    mov gs, di
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x53:
    or [gs:dword 0x153020], si
x54:
    mov di, 0x5B
    mov gs, di
    fldcw word [ds:ebp*8-89053]
    fstp st0
    fstp st0
    fnclex
    fldcw word [dword 344165]
    int 49
    dw 0x8D5
    push dword 0xAB
    push dword b17
    o32 retf
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b17:
    lgs ax, [ds:ebp+282847]
    sbb esi, [gs:ebp+65657]
    out 0x4A, ax
    push dword 2037795940
    mov esp, [dword 335982]
    enter 16, 0
    mov [es:ebp+72847], edi
    leave
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [di-4904]
    mov di, 10
    bt word [es:ebp+25290], di
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-1]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x1
    push word 0x3243
    push word 0xBB
    push word b18
    iretw
b18:
    lea dx, [bp+di+21180]
    mov di, [ds:ebp*8-157990]
    mov esi, 0x14FDB
    mov edi, 0x4000
    mov ecx, 33
    a32 rep stosb
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lds di, [ecx+352372]
    shl dword [edi+106566], 1
    or di, [esi+2]
    mov ch, [ecx+esi*8-627106]
    mov bp, 0x3002
    db 0x66
    enter 32, 1
    sub ecx, 16384
    db 0x66
    leave
    push dword [esi+ebp*8-98318]
    mov esi, 0x142FC2
    push esi
    call word 0xDB:0x75
    push word 0xF
    pop gs
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    smsw word [esi-1230122]
    int 49
    dw 0x8D5
    jmp word 0xAB:b19
    times ((((0x1000 - 24 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 24 - ($ - $$)) & 0xFFF) : 0) nop
b19:
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    push word 0x87
    pop ds
    fnclex
    fldcw word [esi-1025705]
    fldz
    fldz
    fdivp st1, st0
    mov byte [es:bp+8185], 115
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    test byte [es:ebp+ebp*8-51309], 86
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [ds:bp]
    fstp st0
    fstp st0
    fnclex
    fldcw word [ds:ebp*4+239891]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    adc [ds:bp+9797], bx
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    xor cx, 4096
    adc dword [dword 12290], 1612725367
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3202
    push word 0xCB
    push word 0x5
x55:
    iretw
    times 8 db 0xCC
x56:
    add sp, 6
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    shr dword [es:bp-4], 5
    mov sp, 3
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x57:
    push edx
x58:
    mov sp, 0x3002
    int 49
    dw 0xC5
    jmp word far [ds:ebp*4+248085]
b20:
    push cx
    mov si, [bp-2]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    pop dx
    add esi, 0
    into
    or cx, 0x10
    bsf bp, cx
    sub cx, ax
    int 49
    dw 0x8D5
    push dword 0x63
    push dword b21 + 0x0
    o32 retf
BITS 32
b21:
    fnclex
    fldcw word [297249]
    fldz
    fldz
    fdivp st1, st0
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x5B
    push dword 0x0
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x59:
    retf
x60:
    add sp, 8
    in ax, 0x55
    fldcw word [297254]
    fstp st0
    fstp st0
    fnclex
    fldcw word [280872]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 3
    sahf
x61:
    movzx si, byte [ss:dword 0xFFFFFFF0]
x62:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    in al, 0x4F
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x63:
    les edx, [280874]
x64:
    mov ch, [51357]
    push edx
    mov esi, x65 + 0x0
    call esi
    jmp strict near x66
x65:
    shld dword [4294928542], edx, 4
    lock adc [6300], dh
    add ch, [14185]
    ret 4
x66:
    mov edi, [4294949019]
    int 49
    dw 0x8D5
    js strict near b22 + 196608
    jns strict near b22 + 196608
    times 21 db 0xCC
b22:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x15611A
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [305457]
    push word 0x17
    o16 pop fs
    push ebx
    push esi
    call strict near x67 + -131072
    jmp strict near x68
x67:
    adc edi, 6
    lea eax, [ebx-1366894]
    ret 8
x68:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    not edx
    ficom word [ebx+esi*8-12575810]
    fnstsw ax
    and ax, 0xFDFF
    push word 0x7F
    o16 pop ds
    fnclex
    fldcw word [268075]
    fld1
    fldz
    fdiv st1, st0
    or ebp, -4
    and edx, [fs:ebx-1409988]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xFF
    fld1
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [ds:ebx+esi*4-1143003]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    rcl cl, 5
    adc [esi-4], bp
    mov bx, 0xFF
    int 49
    dw 0x8D5
    push dword 0x3A92
    push dword 0x53
    push dword b23 + 0x0
    iretd
    times 21 db 0xCC
b23:
    mov ecx, 5
x69:
    xor ah, bl
    cmp dword [fs:ebx-1355969], 1628112618
    loopne x69
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fcom qword [ebx-1333883]
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ebx-1378925], eax
    mov cx, 0x4006
    xchg sp, cx
    pushad
    popad
    push dword 0x6F
    pop es
    sbb bx, cx
    sub [fs:55000], eax
    int 49
    dw 0x8D5
    push dword 0x3AC3
    push dword 0x63
    push dword b24 + 0x20000
    iretd
    times 12 db 0xCC
b24:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fld st1
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ds:26264], 126973607
    sar ebp, 1
    fld st0
x70:
    add [cs:0x3D2F], ebp
    times 19 db 0xCC
x71:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    add [52868], ax
    int 54
    fldz
    fstp st0
    int 49
    dw 0x8D5
    jz strict near b25 + 65536
    jnz strict near b25 + 65536
    times 7 db 0xCC
b25:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    ficom word [38546]
    fnstsw ax
    and ax, 0xFDFF
    lea ecx, [1384440]
    push sp
    pop cx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [ecx-1390954]
x72:
    add [cs:0x78FA], ecx
    times 11 db 0xCC
x73:
    int 49
    dw 0x8C5
    push dword b26 + 0x10000
    ret
    times 3 db 0xCC
b26:
    and ebx, edx
    cmc
    mov edx, [ecx-1390970]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ss, word [ecx-1116375]
    mov sp, 0x9FF1
    push edi
    push dword [ecx-1364309]
    mov edi, 0x157738
    push edi
    call dword 0xDB:0x752D01A9
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    lea di, [edi-1421476]
    mov cx, 0x1FF0
    mov sp, cx
    enter 16, 0
    leave
    les si, [ds:edi-1150814]
    mov ebx, 0x7698
    mov edx, 0x8661
    mov ecx, 17
x74:
    xor [ebx+8], eax
    movzx eax, byte [ebx+8]
    add ebx, -4
    add edx, 4
    dec ecx
    jnz strict near x74
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ax, bp
    pushfd
    popfd
    int 49
    dw 0x8D5
    jmp dword [edx+edi*8-11183115]
    times 10 db 0xCC
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
b27:
    mov bx, [fs:edx+297542]
    sbb dl, [ds:ebx*8-109555]
    and ecx, 80
    test ebx, ebp
    cmp ebp, [ds:edi*4-5695867]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x75
    sbb si, cx
x75:
    int 49
    dw 0x8D5
    jmp dword 0xB3:b28
BITS 16
b28:
    push word 0x3202
    push word 0x83
    push word 0x0
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x76:
    iretw
x77:
    pop dword ebx
    pop word ax
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [es:di+23790], -99
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fnstenv [fs:di-22052]
    fldenv [ecx-35132]
    mov edi, 0xFFFFA8CE
    mov ecx, 7
    mov eax, 0x0
    a32 rep stosd
    add [edi+56746], di
    movzx cx, byte [di+19470]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    and bh, [word 43242]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    or edx, [di-15498]
    cmpxchg [es:di-8269], dx
    int 49
    dw 0x8D5
    jmp strict near b29 + 0
    times 4 db 0xCC
b29:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    movzx edi, word [es:di+12810]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0x6014
    push sp
    pop di
    push ecx
    push dword 0x155988
    call dword far [dword 284481]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    adc dx, bp
    push dx
    mov bp, [ss:di-2]
    pop dx
    mov esi, 0x15AFFC
    mov edi, 0x889A
    mov ecx, 64
    a32 gs rep movsd
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    sbb cx, [fs:di-6490]
    mov bp, 0x6014
    db 0x66
    enter 4, 1
    lea dx, [bp+di-8978]
    db 0x66
    leave
    int 49
    dw 0x8D5
    jmp strict near b30 + 0
    times 8 db 0xCC
b30:
    cmp [es:bp-32012], ebp
x78:
    int 0x20
    times 2 db 0xCC
x79:
    mov bp, [ds:bp+di+30311]
    bswap ecx
    adc cx, -75
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x80
    mov [si+124], bp
x80:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    sub eax, 4096
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x1F
    pop fs
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    and word [di+124], -52
    lea ecx, [di+10085]
    int 49
    dw 0x8C5
    jmp strict near b31 + 0
b31:
    mov [esi-1376121], cl
    jle strict near x81
    mov cx, 0xB13C
x81:
    push sp
    pop bp
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esi-1392902]
    push word [ds:bp-24211]
    pop word [es:bp+di-11786]
    cmp si, [ds:bp+si-24593]
    adc si, dx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    call dword far [edi+232877]
    jmp strict near x83
x82:
    mov dx, 0x35E
    in eax, dx
x84:
    db 0x66, 0xE9
    dd 0x22DF7
x85:
    o32 retf 2
x83:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0xB3:x86
    jmp strict near x87
x86:
    or bh, bh
    retf
x87:
    fld dword [es:word 2202]
x88:
    mov dr7, ecx
    times 8 db 0xCC
x89:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xor cx, -4
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mul ah
    int 49
    dw 0x801
    mov ax, b32
    jmp ax
b32:
    dec dx
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x6014
    movzx bp, byte [es:word 7362]
    mov ebp, 0x6FF8
    mov esp, ebp
    push dx
    mov bp, [ss:word 28662]
    pop bp
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fsubr qword [edi-54030]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    btr word [bx+di+3300], 4
    int 49
    dw 0x1
    jmp word 0xA3:b33
    times 11 db 0xCC
b33:
    faddp st1, st0
    cmc
    mov dx, di
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    lea si, [bx+di-24597]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x31A
    in al, dx
    test byte [edi+edi*8-339926], 11
    mov dx, 0x319
    in eax, dx
    push di
    pop dx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    dec cx
    int 49
    dw 0x8D5
    jmp strict near b34 + 0
    times 15 db 0xCC
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b34:
    mov word [word 31260], 20856
    fld qword [bx+di-24592]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    xor byte [bx+si+30313], 24
    and bp, [es:edi+12818]
    smsw word [bx-14719]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push bx
    call word [edi+249269]
    jmp strict near x91
x90:
    mov esi, 0xE2D1
    ret 2
x91:
    int 49
    dw 0x8C5
    mov si, b35
    jmp si
    times 21 db 0xCC
b35:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [gs:edi*2+1645964]
    lea esi, [bx+di-1159]
    add bx, 16384
    mov bx, 0xF7
    mov ds, bx
x92:
    add bx, [ss:word 0xFFFF]
x93:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xA3E9
    mov esi, [di-13589]
    int 49
    dw 0x8D5
    jmp dword 0xB3:b36
b36:
    mov cx, 0x8001
    mov dx, 0
    div cx
    mov cx, 0xFB
    mov es, cx
x94:
    xadd [es:dword 0x15A004], bp
x95:
    mov cx, 0x5B
    mov es, cx
    fdivp st1, st0
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [bx+1736]
    int 49
    dw 0x8C5
    jmp dword far [gs:edi+1702453]
    times ((((0x1000 - 43 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 43 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b37:
    add ebx, [edi-4]
    push word 0x3FEC
    pop sp
    push edi
    pop edi
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0x15E002
    mov edi, [fs:edi+733261509]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x3202
    push dword 0x3
    push dword 0x0
x96:
    iretd
    times 3 db 0xCC
x97:
    pop dword ecx
    pop dword eax
    pop dword ecx
    push ebx
    call strict near x98 + 0
    jmp strict near x99
x98:
    mov cl, 1
    rol edi, cl
    mov [es:1363969], ax
    sub esi, eax
    ret 4
x99:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mul edi
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 52
    mov ebx, 0x3FCB
    xlatb
    int 49
    dw 0x801
b38:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    cmc
    movsx edi, byte [16331]
    or ebx, 16384
    lea eax, [ebx+734692699]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    inc di
    mov bl, [eax+eax*8+1977471353]
    int 49
    dw 0x8D5
    jmp strict near b39 + 0
    times 12 db 0xCC
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b39:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [fs:eax-1665], -11
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x100:
    cmpxchg [ss:dword 0x10000], ebx
    times 19 db 0xCC
x101:
    mov si, 0x27
    mov es, si
    lea edi, [eax-733312294]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0xF3:x102 + 0x20000
    jmp strict near x103
x102:
    bts dword [eax-734722643], 5
    lea ecx, [edi*2-2785321]
    retf
x103:
    sbb dl, [ecx+edi*8-11304957]
    int 49
    dw 0x8D5
    push dword b40 + 0x0
    ret
    times 21 db 0xCC
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b40:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    lgs edx, [fs:ecx+734908315]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    jl strict near x104
    mov dx, 0x37
    lsl eax, edx
    add eax, esi
    lea ebp, [ecx]
x104:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x105:
    movzx cx, byte [ds:dword 0x10004]
x106:
    fild dword [es:edi+12290]
    fxtract
    fstp qword [ecx+20471]
    fstp dword [36811]
    mov [ecx-24582], bp
    sub ecx, [gs:ecx+1388582]
    mov esi, 0x4FC7
    mov edi, 0x147FF2
    mov ecx, [es:esi+edi*2-1040090]
    rep movsw
    mov [ecx+28619], ebx
    int 49
    dw 0x8D5
    jmp strict near b41 + 0
b41:
    fild dword [es:ecx+1408156]
    fxtract
    fstp qword [fs:ecx+734695078]
    fstp dword [gs:edi+36868]
    pushfd
    popfd
    not ebx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    jnc strict near x107
    mov [esi], ebx
    sbb ecx, 2
x107:
    push dword 0x47CF
    pop esp
    push eax
    mov eax, [fs:edi+esi*2+733439704]
    pop edi
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    ja short x108
    setnz byte [esi]
x108:
    fstp dword [fs:esi+esi*2+734547752]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    fld dword [gs:esi+1404968]
    inc edi
    int 49
    dw 0x8D5
    jmp strict near b42 + 196608
    times 14 db 0xCC
b42:
    mov dword [esi+esi*8-169829], 78
    rol dword [esi+40950], 3
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x109
    mov word [es:1409016], -103
x109:
    push di
    mov dx, [es:esi*2+1484851]
    pop bp
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push ebp
    push dword 0x148000
    call word 0x10F:0xBB0A
    call word 0xD3:0xF091
    ficom dword [esi+esi*8-133456]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    jno strict near x110
    sbb eax, ebp
x110:
    mov ecx, 9
x111:
    mov dword [fs:734715559], -66
    mov ebx, [es:esi+1368107]
    xchg dx, [esi+1]
    loop x111
    push si
    push word 15227
    call word far [gs:esi+1622272]
    int 49
    dw 0x8D5
    js strict near b43 + 196608
    jns strict near b43 + 196608
    times 13 db 0xCC
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
b43:
    mov [es:esi+1400719], ax
    not eax
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x112:
    add [cs:0xA05], eax
x113:
    sub esi, edx
    or bx, 0x8
    bsf cx, bx
    imul di, [57327], -116
    int 49
    dw 0x801
    mov esi, b44 + 0x20000
    jmp esi
b44:
    mov ecx, 0
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x114:
    div ecx
x115:
    and [es:ecx+1323008], ebx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [es:ecx+1659097]
    push si
    mov cx, [gs:ecx+1566639]
    fld qword [fs:734690975]
    push ebp
    call strict near x116 + 65536
    jmp strict near x117
x116:
    xor ch, [35867]
    lea edx, [1409024]
    dec word [es:edx-94209]
    ret 4
x117:
    mov esi, x118 + 0x30000
    call esi
    jmp strict near x119
x118:
    or eax, 38
    ret
x119:
    int 49
    dw 0x8C5
b45:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0x107:0x126E
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ss, word [es:edx+250075]
    mov esp, 0x7EB3E024
    push sp
    pop dx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x3287
    popfd
    push dword 0x3A03
    popfd
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x143FFC
    mov edi, 0x15AFFE
    mov ecx, [es:edx+209085]
    gs movsb
    inc ebx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [24519], 0x8001
    xor edx, edx
    div dword [ds:edi*8-11345969]
    int 49
    dw 0x0
    jmp strict near b46 + -65536
b46:
    mov gs, word [fs:734949260]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fdiv st0, st1
    sub sp, 16414
    push sp
    pop bp
    sar word [ds:edi*8-11333681], 1
    mov si, 0xFB
    mov gs, si
    mov eax, [gs:0x14B7DD]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x120:
    mov [gs:0x14B7DD], ebp
x121:
    mov si, 0x5B
    mov gs, si
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    push word 27227
    call dword 0x117:0xB1FC8111
    int 49
    dw 0x8D5
    push dword 0x3AD2
    push dword 0xBB
    push dword b47
    iretd
    times 5 db 0xCC
BITS 16
b47:
    mov esi, 0x2C16
    mov edi, 0x15AFBC
    mov ecx, 16
    a32 rep movsd
    push word 0x7F
    pop gs
    mov esi, 0xD670
    mov edi, 0x141FFC
    mov ecx, [fs:edi+733630354]
    a32 gs lodsd
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xEFBF
    mov edi, 0x152FFF
    mov ecx, 16
    a32 repe cmpsb
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fstp tword [ds:bp+132]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    sub [gs:dword 38556], bx
    int 49
    dw 0x8D5
    jmp dword 0x63:b48 + 0x0
    times 15 db 0xCC
BITS 32
b48:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fsin
    fstp st0
    movzx eax, byte [53883]
    int 54
    fisub word [12241]
    cmp ch, ah
    mov ecx, 3876
    btr dword [fs:ecx*8+734645623], ecx
    int 49
    dw 0x1
    jmp strict near b49 + 65536
    times 17 db 0xCC
    times ((((0x1000 - 35 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 35 - ($ - $$)) & 0xFFF) : 0) nop
b49:
    push edx
    pop edi
    mov edi, x122 + 0x10000
    call edi
    jmp strict near x123
x122:
    mov di, 23
    bt word [ecx+37032], di
    ret
x123:
    cmc
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    push word 31839
    call word 0x117:0x535
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ss, word [es:1667307]
    mov sp, 0xFF1
    push si
    pop si
    ja strict near x124
x125:
    shl byte [ds:dword 0x20000], 1
x126:
    mov di, 0xFFFE
    sbb bx, [gs:18060]
x124:
    int 49
    dw 0x8D5
    jmp dword 0xF3:b50 + 0x30000
b50:
    fadd st0, st0
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fistp qword [ecx]
    mov ebp, [fs:ecx*8+734910070]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    jns strict near x127
    mov dword [gs:32388], 41348874
    sldt word [fs:ecx+ebp*4+728935815]
x127:
    int 49
    dw 0x8D5
    jmp dword [es:ebp+223347]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b51:
    mov bp, 0x1001
    db 0x66
    enter 32, 1
    db 0x66
    leave
    mov esp, [gs:ecx*2+284996]
    mov ecx, 5
x128:
    cmp esi, -47
    adc esi, [es:1413152]
    adc word [40915], 21657
    loop x128
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [fs:ecx+734736039]
    pop dword [es:ecx+ecx*4+1433592]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [ecx+8136]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    pop ax
    push esi
    call dword [es:ecx*2+1650940]
    jmp strict near x130
x129:
    shr byte [42943], 1
    ret 4
x130:
x131:
    shl dword [ds:dword 0x10004], 1
x132:
    mov [fs:ecx+734719651], ebx
    mov dx, 0x9F
    verr dx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cmp si, [ecx+53199]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [gs:ecx*4+292756]
    int 49
    dw 0x8D5
b52:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    js strict near x133
    cmc
    push di
    mov bx, [fs:ecx*4+734830249]
    pop bx
    xor [fs:ecx+734678691], edi
x133:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xEF8B
    mov edi, 0x159000
    mov ecx, [es:edi+esi*8-244564]
    rep movsd
    mov ah, 193
    sahf
    add eax, ebx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    push dword 0xA3
    push dword b53
    retf
    times 11 db 0xCC
BITS 16
b53:
    lgs cx, [gs:ecx+268188]
    ja strict near x134
    xchg eax, ecx
    mov [gs:edi*8-11362827], edi
x134:
    sbb si, cx
    push word 0x5B
    pop fs
    mov esi, 0x7ECB
    mov edi, 0x156818
    mov ecx, [gs:edi-1103099]
    a32 rep stosd
    sbb si, [edi-1382721]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [word 44991]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0x15AFFC
    push word 0x57
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    jge strict near x135
    mov word [ecx+edi*4-5615950], 40
    mov dx, 0x32B
    in eax, dx
    movsx ecx, byte [ecx+124]
x135:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    xchg cx, [dword 26912]
    int 49
    dw 0x8D5
    jmp strict near b54 + 0
b54:
    mov [di+6647], ebx
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fisub word [edi-1408604]
    dec byte [di+4]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    or word [ds:edi-1418755], 113
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x97
    pop ds
    dec dword [edi+edi*8-11194842]
    mov cx, 0x27
    mov gs, cx
    add sp, [dword 1650961]
    pushad
    popad
    sub sp, -32755
    push edi
    mov ebx, [ss:di-10537]
    pop edi
    fild word [dword 1333439]
    fild word [ds:edi+18152]
    fprem1
    fstp st1
    fstp tword [fs:edi+64]
    int 49
    dw 0x8D5
    jmp dword 0xB3:b55
b55:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:dword 1355775], di
    fadd st0, st0
    or word [ebx+ebx*2-2845504], 0x2000
    bsr si, [ds:edi*8-9861304]
    xadd [ebx-1], ebx
    push word 0x4518
    pop sp
    int 49
    dw 0x8D5
    jmp word 0xA3:b56
b56:
    movzx ebx, byte [edi+12]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x14E000
    mov edi, 0x14C003
    mov ecx, 3
    a32 movsd
    jle strict near x136
    xchg ax, [edi+19018]
    mov edx, [edi+22830]
x136:
    stc
    mov ebx, [esi+291087]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    aas
    mov dx, x137
    call dx
    jmp strict near x138
x137:
    mov ebx, 0x15BB13
    a32 xlatb
    ret
x138:
    push word [edi]
    push ecx
    push dword 0x14CFF8
    call word far [ds:edi*2-1076983]
    int 49
    dw 0x8D5
    jmp strict near b57 + 0
b57:
    rcr word [ecx+1318941], 7
    mov [esi-28677], ch
    cmp ebx, ebx
    pushfw
    popfw
    fxam
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    or si, 0x2000
    bsr ax, si
    cmp bx, bx
    adc ebp, [ebx-19218]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [es:esi]
    mov word [ebx-23317], -23
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [gs:edi*4-4106286]
    jbe strict near x139
    and esi, esi
    sub [edi+ebx*2-2819625], eax
    mov ax, 0xBB53
x139:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lfs di, [dword 1650971]
    int 49
    dw 0x8D5
    jmp strict near b58 + 0
b58:
    aaa
    fmul st0, st1
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    cmp si, 1
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    push word 4827
    call word 0xE3:0xAB34
    int 49
    dw 0x8D5
    push word b59
    ret
b59:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jnc strict near x140
    inc word [ebx+ebx*8-11393164]
    add bx, 4
x140:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [edi+53119], 24457
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x141:
    ltr si
x142:
    inc byte [dword 1314880]
    mov dx, 0x1B
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    movsx bp, byte [fs:di-15465]
    int 49
    dw 0x8D5
    push dword 0x53
    push dword b60 + 0x30000
    o32 retf
BITS 32
b60:
    mov cl, 1
    shl dword [edi+12192], cl
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x450E
    db 0x66
    enter 8, 2
    mov dword [ds:edi*8-9118716], 1426104474
    db 0x66
    leave
    or edi, 0x2
    bsr ebx, edi
    cmp eax, edx
    jno short x143
    sub ebx, 2
x143:
    jbe strict near x144
    or edi, [1318914]
x144:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    imul ecx, [gs:1421320], 1431450008
    fild word [1392640]
    fild word [1413120]
    fscale
    fstp st1
    fstp tword [ds:1368072]
    int 49
    dw 0x801
    cmp cx, bp
    js strict near b61 + -65536
    jns strict near b61 + -65536
b61:
    cmpxchg [1351712], ecx
    mov edx, [1355775]
    mov bp, 0x450E
    enter 4, 2
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x145:
    bsf edi, [ss:dword 0xFFFFFFF0]
x146:
    leave
    mov di, 0x53
x147:
    mov ss, di
    times 17 db 0xCC
x148:
    push word 0xAF
    o16 pop gs
    mov ecx, [fs:4294906896]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x143452
    mov edi, 0x14B004
    mov ecx, 3
    std
    rep stosw
    cld
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:esi*2-1324113], edi
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    lgs edi, [edi+303395]
    int 49
    dw 0x8D5
    jmp dword [ecx+1667370]
b62:
    mov ebx, 0x14FE44
    xlatb
    mov edx, [ecx+ecx*8+1331204]
    sub byte [esi+19615], -112
    lahf
    fdivp st1, st0
    pushad
    mov ebp, 4294967294
    popad
    not edi
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 0
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x149:
    idiv cl
x150:
    mov [esi+16], bl
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    bt esi, 11
    cmp ecx, eax
    setbe bl
    int 49
    dw 0x8D5
    jmp strict near b63 + 196608
    times 4 db 0xCC
b63:
    mov bx, [ds:esi*2-1324106]
    imul ebp, [edi+edi*2+5352694]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    btr dword [gs:edi+1325029], 0
    mov eax, [ds:esi*4-3972342]
    int 52
    mov [ds:esi*2-1280132], ch
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov [1355776], edi
    lgs dx, [esi+326876]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x87
    pop es
    int 49
    dw 0x1
    push dword 0x63
    push dword b64 + 0x10000
    retf
    times ((((0x1000 - 24 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 24 - ($ - $$)) & 0xFFF) : 0) nop
b64:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [edi+2651216]
    mov [esi+76718], cl
    mov dx, 0xC3
x151:
    mov gs, dx
x152:
    mov dword [esi-128], 460785961
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    sar word [gs:esi+733298339], 1
    int 49
    dw 0x8C5
    jmp strict near b65 + 65536
    times 11 db 0xCC
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
b65:
    mov ecx, 0xFFFF
    mov edx, 0
    div ecx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    add edi, [ds:edi*8+12001940]
    lds eax, [ecx+1593651]
    mov sp, 2
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x153:
    push dword 5
x154:
    mov sp, 0x4516
    mov edx, [fs:eax*2-2368344]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0x639A
    mov ebx, 0xFFFFE397
    mov ecx, 17
x155:
    shl dword [ebx], 1
    mov al, [edx-4]
    add edx, 2
    add ebx, 4
    dec ecx
    jnz strict near x155
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [300247]
    db 0xD5, 0x4D
    btc dword [esi-1253551], 10
    add ah, [edx]
    int 49
    dw 0x8D5
    jc strict near b66 + -65536
    jnc strict near b66 + -65536
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b66:
    xor dword [ecx+37870], 18
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    push word 7458
    call dword 0xE3:0x780DDCBF
    jcxz x156
    cmpxchg [9147], dl
x156:
    mov esi, 0xC39B
    mov edi, 0xFFFF789D
    mov ecx, [gs:edi*4+735096181]
    rep movsd
    pushaw
    popaw
    mov ecx, 0x1B3E9309
    mov edx, 0
    div ecx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x3202
    popfd
    mov dl, [50086]
    fld st4
    push edx
    call strict near x157 + 196608
    jmp strict near x158
x157:
    str word [fs:esi-36723]
    mov [edi+104662], di
x159:
    mov ds, word [ebx-1064578]
    times 10 db 0xCC
x160:
    ret 4
x158:
    fninit
    int 49
    dw 0x8D5
    jmp dword 0xAB:b67
    times 11 db 0xCC
BITS 16
b67:
    add [ecx-457092976], ch
    mov [fs:bx+si+3651], di
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push word 9115
    rcr di, 3
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x161:
    shld [ss:dword 0x1FFFF], si, 4
    times 6 db 0xCC
x162:
    push si
    mov di, [ss:bx+si-29172]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    btc word [ebx-1331146], 11
    mov di, x163
    call di
    jmp strict near x164
x163:
    mov ebp, [ebx+ebx*2-3794243]
    pop bp
    jmp bp
x164:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push edx
    mov ecx, [ss:bx+20907]
    pop edi
    movzx ebp, byte [es:esi-88839]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    shl ax, 1
    int 49
    dw 0x8C5
    push word b68
    ret
    times 2 db 0xCC
b68:
    push word [si-8]
    fild word [ds:ebx*4-5396977]
    call word 0xA3:x165
    jmp strict near x166
x165:
    movsx ebx, byte [es:bx-15047]
    mov [esi-77512], di
    retf
x166:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    test esi, edi
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fcos
    fstp st0
    o32 fnsave [si+3981]
    o32 frstor [si+3981]
    mov di, 0x8833
    mov cx, 27
    mov eax, 0x0
    rep stosd
    int 49
    dw 0x8C5
    jmp word [esi+266567]
b69:
x167:
    les eax, [esi+esi*4+74429]
x168:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    imul bx, [esi+8183], 19825
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    btc cx, 11
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    inc byte [di+64]
    sub [es:si-19197], bl
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    and edi, 16384
    fst qword [fs:si+28797]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    inc dword [si-27476]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    push di
    mov di, x169
    call di
    jmp strict near x170
x169:
    mov ecx, 0x3
    mov edx, 0
    div ecx
    cmp ebp, ebx
    adc si, [si]
    ret 4
x170:
    int 49
    dw 0x8D5
    jmp dword 0x53:b70 + 0x20000
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b70:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 9
x171:
    movsx esi, word [fs:4294935574]
    cmp edx, edi
    sbb esi, [4294951827]
    loopne x171
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    jge short x172
    cmp eax, [78780]
x172:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [308466]
    push di
    push word 10575
    call dword 0xE3:0x421CC0F
    smsw word [fs:4294964250]
    jge strict near x173
    setc bl
x173:
    cmp edx, [17307]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    ror ebp, 1
    fbld tword [37777]
    fstp st0
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, [300276]
    push ebx
    pop ebp
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xF
    o16 pop gs
    int 49
    dw 0x8D5
    jmp strict near b71 + 131072
    times 1 db 0xCC
b71:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [308470]
    fldz
    fldz
    fdivp st1, st0
    mov eax, [ds:58269]
    fst dword [90163]
    fstp st0
    fstp st0
    fnclex
    fldcw word [300280]
    mov cl, 1
    shr edx, cl
    ja strict near x174
    mov [4294948237], edx
    bswap esi
x174:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-4]
    int 49
    dw 0x8C5
    jmp dword [324858]
b72:
    cmp eax, ecx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x175 + 196608
    jmp strict near x176
x175:
    cwde
    test bp, si
    mov edi, 0x140FFD
    ret
x176:
    lss esp, [fs:edi-1034879]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [ds:4294941163]
    fld st0
    mov esi, 0x13EB2
    mov edi, 0x898
    mov ecx, [edi+322671]
    rep movsd
    int 49
    dw 0x8C5
    jmp dword 0xBB:b73
BITS 16
b73:
    push word 0x3F
    pop gs
    or edx, 2
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    jle strict near x177
    mov [si-13838], bx
x177:
    int 49
    dw 0x8C5
    jmp dword far [esi+235089]
BITS 32
b74:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    imul cl
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fcos
    fstp st0
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [edi+306289]
    mov esi, 0x5399
    mov edi, 0x789A
    mov ecx, 3
    repe cmpsw
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    popaw
    jbe short x178
    mov cx, [308503]
x178:
    mov ebx, [ds:308505]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0xD0FE
    xlatb
    pop dword [ebx-77154]
x179:
    int 0x37
    times 9 db 0xCC
x180:
    int 49
    dw 0x8D5
    jmp strict near b75 + 0
b75:
    sub ecx, 2
    mov [ebx-77153], edi
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 36
    bts dword [fs:edx+edx*4-12837], edx
    lock add byte [gs:ebx+ebx*2-137513], 73
    mov ebx, x181 + 0x30000
    call ebx
    jmp strict near x182
x181:
    mov cx, 0xFFFF
    mov dx, 0
    div cx
    sub ebp, 2
    mov cx, 55
    btr word [82843], cx
    ret
x182:
    int 49
    dw 0x1
    jmp dword far [308510]
    times 8 db 0xCC
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b76:
    push dword 1097669659
    cmp ebp, 80
    jno short x183
    mov [4294962267], di
x183:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:esp-1424502], eax
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    lock xadd [5023], ecx
    sub esp, -131054
    fld tword [esp-208906]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x184:
    int 0x80
    times 18 db 0xCC
x185:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    pop ax
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [39819]
    int 49
    dw 0x8D5
    jmp dword far [ss:1667465]
    times 16 db 0xCC
BITS 16
b77:
    push si
    pop ax
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xD7
    mov ss, ax
    mov sp, 0xE00C
    push word 0x3206
    popfw
    mov bp, [dword 316715]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x186:
    inc byte [ss:dword 0x20000]
x187:
    mov esi, [ds:bp-25622]
    push word 0x32D7
    popfw
    push word 0x5F
    pop gs
    add sp, 16372
    push esi
    pop eax
    push dword [dword 4294943643]
    int 49
    dw 0x8D5
    mov si, b78
    jmp si
    times 4 db 0xCC
b78:
    or di, 16384
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp-10315], ecx
    and bp, [dword 64392]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 3
    shr bx, cl
    mov cx, 5
x188:
    xor esi, ecx
    loop x188
    int 49
    dw 0x8C5
    jmp strict near b79 + 0
    times ((((0x1000 - 25 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 25 - ($ - $$)) & 0xFFF) : 0) nop
b79:
    fld qword [gs:word 61971]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x7C7E
    xlatb
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x189:
    rcr dword [ss:dword 0x10001], 3
x190:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    jge strict near x191
    cmp [dword 83824], di
    mov ax, [gs:bx-24974]
x192:
    push dword [ss:dword 0x10001]
    times 12 db 0xCC
x193:
x191:
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    adc si, bp
    int 49
    dw 0x8D5
    jmp dword 0xAB:b80
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
b80:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fdiv dword [bx+2]
    mov ebx, 0x176024
    mov esp, ebx
    push word [bx]
    pop word [bx+132]
    bts word [ss:bx-28709], 6
    mov ebp, 0x6FF0
    mov ebx, 0x839B
    mov ecx, 2
x194:
    movzx eax, byte [ebp+4]
    add ebp, 2
    add ebx, 2
    dec ecx
    jnz strict near x194
    int 49
    dw 0x8D4
    mov bp, b81
    jmp bp
    times 17 db 0xCC
b81:
    les bx, [ebx+266638]
    mov cx, 0x1B
x195:
    mov fs, cx
    times 13 db 0xCC
x196:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x1FF8
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [fs:ecx-56287]
    sar byte [word 21402], 6
    push bp
    push cx
    call strict near x197
    jmp strict near x198
x197:
    test [word 8180], edi
    inc word [fs:word 50199]
    ret 4
x198:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x2004
    int 49
    dw 0x8D5
    jmp word [ecx+300345]
    times 20 db 0xCC
b82:
    jbe short x199
x199:
    mov al, [fs:si-12897]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fldz
    int 54
    fdiv st0, st1
    mov si, [ecx+292155]
    mov bx, [si+64]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    or word [si+8061], 0x10
    bsf ax, [word 8316]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xCFFD
    int 49
    dw 0x40
    jmp word [ecx+308542]
    times 12 db 0xCC
b83:
    lgs cx, [es:ecx+ecx*4+1618373]
    or ax, [si+23438]
    call strict near x200
    jmp strict near x201
x200:
    mov edi, [ss:si-8192]
    rol dx, 7
    push sp
    pop cx
    mov cx, [ecx+300314]
    ret
x201:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    push bx
    call strict near x202
    jmp strict near x203
x202:
    sbb word [si-11363], -38
    btc word [ds:ecx*4-74014], 6
    ret 4
x203:
    mov ax, 0xF00E
    fdivp st1, st0
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fmul dword [ecx-48329]
    fistp qword [si+132]
    fnstenv [gs:word 59076]
    fldenv [fs:si+1099]
    mov edi, 0x15E030
    mov ecx, 7
    mov eax, 0x8000
    a32 rep stosd
    int 49
    dw 0x1
    jmp dword far [ecx+308544]
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b84:
    mov esp, [ecx+308550]
    push word [gs:ecx-35180]
    fild word [ds:ecx*2-4]
    fild word [ds:edi*2-2817279]
    fscale
    fstp st1
    fstp tword [si+24326]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    add cx, bx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    pop edi
    pop edx
    imul di, [dword 53248], 33
    int 49
    dw 0x801
    push word b85
    ret
b85:
    or ebx, 0x2
    bsf ecx, ebx
    cbw
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x1AB
x204:
    mov gs, bx
x205:
    mov eax, [bx+si-419]
    int 49
    dw 0x40
    jmp dword 0xA3:b86
    times ((((0x1000 - 30 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 30 - ($ - $$)) & 0xFFF) : 0) nop
b86:
    mov si, 0x1AB
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    imul word [bx+si+12356]
x206:
    fld dword [ss:word 0xFFFF]
x207:
    mov di, 0x548E
    smsw word [bx+di-4758]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 145
    sahf
    mov bx, [word 22865]
    fild dword [di+16]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push word 24612
    shl dword [dword 428], 2
    int 49
    dw 0xC5
b87:
    lea ebx, [word 21649]
    rcl dword [ss:bx+di+5889], 5
    mov bp, 0x53BB
    mov cx, 0x3
    mov dx, 0
    div cx
x208:
    call word far [ebx+286908]
x209:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx-24822], bx
x210:
    mov dr7, ecx
x211:
    mov edx, [bx+di-434]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    movsx esi, word [es:ebx+1304568]
    int 49
    dw 0x0
    jmp dword far [ebx+278720]
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b88:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [es:ebx+1346447], -104
    lfs ebx, [ebx+ebx*2+260004]
    mov [fs:ebx+ebx*2-2861978], edi
    fnstenv [ebx-1354430]
    fldenv [ds:ebx*4-5592665]
    mov edi, 0x156030
    mov ecx, 7
    mov eax, 0xFFFFFFFE
    rep stosd
    sub eax, 2
    mov cl, [gs:ebx-1444752]
    mov ebp, edx
    call strict near x212 + 0
    jmp strict near x213
x212:
    smsw word [82843]
    ret
x213:
    int 49
    dw 0x8D5
    jmp dword [ds:ebx*4-5342407]
    times ((((0x1000 - 25 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 25 - ($ - $$)) & 0xFFF) : 0) nop
b89:
    mov esi, 0x1039E
    mov edi, 0x15AFF0
    mov ecx, [edi-1112719]
    scasb
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 118
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x4004
    mov sp, bp
    popaw
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x214 + 131072
    jmp strict near x215
x214:
    lea edi, [91031]
    mov ebp, [edi+233934]
    mov dl, [ebp-1368593]
    ret
x215:
    int 49
    dw 0x8D5
    push dword b90 + 0x20000
    ret
b90:
    mov cx, 3
    shl dword [edi-92083], cl
    sub [edi-53243], bh
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [edi+ebp*4-5557456]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
x216:
    db 0xF0
    mov edi, [17299]
x217:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    ja strict near x218
    mov edx, 0x15E078
    add eax, 1
x218:
    or bx, -4
    push word [edi-105149]
    mov ecx, 0x1
    int 49
    dw 0x8C5
    jmp strict near b91 + -131072
b91:
    or ebp, [edi+edi*4-455142]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    out 0x5D, eax
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [31627], 554500634
    mov ecx, 3
x219:
    sub edx, [edi-98308]
    xadd [edi+16], edx
    mov byte [ds:edi+1], 54
    loop x219
    int 49
    dw 0x8D5
    jmp dword far [fs:edi*4+1278834]
    times 4 db 0xCC
    times ((((0x1000 - 44 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 44 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b92:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x7F
    lsl esi, edi
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 2
    ror word [edi-4], cl
    fsub st1, st0
    mov di, 32768
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x220:
    bound di, [edi+202095]
x221:
    test [di-14217], ebp
    int 49
    dw 0x8C5
    jmp strict near b93 + 0
b93:
    lea dx, [di+31844]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    sar si, 4
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [edi+202101]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lar esi, word [edi+226679]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [edi-68677]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xFFFF
    int 49
    dw 0xC5
    jmp dword 0xF3:b94 + 0x30000
BITS 32
b94:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fnstenv [edi+edi*8-851061]
    fldenv [edi+edi*8-851061]
    mov edi, 0x14FFF0
    mov ecx, 7
    mov eax, 0x80000000
    rep stosd
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [edi-1326161]
    mov edi, 0x15F001
    setc ah
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ebx, byte [es:ecx+1368064]
    push sp
    pop di
    mov ebx, 0xE8DB2BCF
    lea ebx, [ebx*8-1188678367]
    int 49
    dw 0xC5
b95:
    mov edx, [gs:276597]
    o16 fnsave [ds:edi*4-5573817]
    o16 frstor [edx+edi*2-4103327]
    mov edi, 0x146FF4
    mov ecx, 27
    mov eax, 0xFFFF
    rep stosd
    push dword [ebx+8]
    pop dword [ds:29595]
    int 54
    fldpi
    fsin
    fstp st0
    btc dword [923], 12
    xchg cx, [ecx+edx*4-5192845]
    int 49
    dw 0x1
    jmp dword 0xB3:b96
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b96:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x7063
    xchg edx, [edx+ebx*2-1287075]
    mov dx, x222
    call dx
    jmp strict near x223
x222:
    lea di, [bx+di-5140]
    or bx, [ds:bp+820]
    add ah, [bp+3995]
    mov [ds:bp+di-27710], bp
    ret
x223:
    mov dx, 0xA50B
    mov sp, dx
    pop word [gs:di-12197]
x224:
    pop word [ss:word 0xFFFF]
x225:
    int 49
    dw 0x8D5
    jmp dword 0xBB:b97
    times 21 db 0xCC
b97:
    push cx
    push cx
    call word [ds:edi*2-2435658]
    jmp strict near x227
x226:
    or bh, [ds:bp+di+15543]
    ret 4
x227:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov [word 923], dh
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cmp di, -4096
    push word 0x17
    pop ds
    lfs ax, [es:edi*4-3837357]
    int 49
    dw 0x8D5
    jmp word [edi-1015223]
b98:
    mov dx, [ds:edi*2-2411930]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cbw
    mov di, [di+25761]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x803A
    mov bx, 0x603C
    mov cx, 2
x228:
    inc word [bx-4]
    add ax, [di+4]
    mov word [bx+1], 0x55
    add di, 2
    add bx, 2
    dec cx
    jnz strict near x228
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xAD28
    int 49
    dw 0x8D4
    jmp strict near b99 + 0
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b99:
    neg cx
    movzx eax, word [gs:bx+di+6445]
    fst qword [di]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [dword 340531]
    mov ah, [ss:word 12286]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [dword 356917]
    add bx, [ds:bp+24765]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    push cx
    call strict near x229
    jmp strict near x230
x229:
    mov bx, 0xE03D
    seta byte [ss:bx+24513]
x231:
    add dx, [ss:dword 0x1FFFF]
x232:
    btr word [ss:bx-4158], 14
    ret 4
x230:
    mov ax, 0xAD28
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFD
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x233:
    pop dword [bx+4]
x234:
    mov sp, 0xA50D
    int 49
    dw 0x1
    push word b100
    ret
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
b100:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x235
    jmp strict near x236
x235:
    mov word [di], 10297
    ret
x236:
    mov di, x237
    call di
    jmp strict near x238
x237:
    mov [gs:bx-6571], dl
    mov si, 99
x239:
    bound si, [dword 332343]
    times 16 db 0xCC
x240:
x241:
    shld [ss:word 0xFFFF], ax, 4
x242:
    mov cx, 0xA47F
    mov dx, 0
    div cx
    ret
x238:
    xor [dword 65659], di
    sar byte [gs:bp+si+17969], 1
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    or [dword 57405], dx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x5B
    pop ss
    mov esp, 0x17B000
    int 49
    dw 0x8C5
    jmp word [dword 356923]
b101:
    jz strict near x243
    imul edx, [gs:si+1652]
    movsx edx, word [gs:bp+14946]
    sar byte [gs:bx+9762], 1
x243:
    mov bx, 0x6597
    mov es, word [fs:dword 2149126653]
    mov eax, [bx+si+7195]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [bx+si+4030], bp
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [dword 68400]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    les ebx, [dword 340543]
    int 49
    dw 0x8D5
    push dword 0x3AC7
    push dword 0xB3
    push dword b102
    iretd
b102:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    das
x244:
    db 0xFE, 0xF8
x245:
    mov bx, 0x7675
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [ds:ebx*4-5277583]
x246:
    add [cs:dword 0x58DD], si
x247:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [es:ebx+236434]
    mov ebx, [gs:ebx-1440160]
    mov ax, 0x27
    mov es, ax
    push ax
    push ax
    call strict near x248
    jmp strict near x249
x248:
    mov esi, [dword 356939]
    mov eax, 0x203D
    mov dx, 0x4040
    ret 4
x249:
    cmp ebx, ecx
    jo strict near x250
    aam
    mov bx, [esi+esi*8+348751]
    bswap ecx
x250:
    push bp
    push si
    call strict near x251
    jmp strict near x252
x251:
    btc bp, 8
    ret 4
x252:
    int 49
    dw 0x1
    cmp edx, ebx
    jz strict near b103 + 0
    jnz strict near b103 + 0
b103:
    call strict near x253
    jmp strict near x254
x253:
    shld word [si-24512], si, 4
    sbb [si+24641], si
    mov eax, [ss:esi+1667601]
    or ecx, 0x40000
    bsf edi, ecx
    ret
x254:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ebx, word [eax+2011741492]
    inc word [gs:si+7812]
    clc
    mov cx, 0x1A87
    mov dx, 0
    div cx
    cmp esi, esi
    adc esi, -4
    int 49
    dw 0x8D5
    push dword 0x3297
    push dword 0xA3
    push dword b104
    iretd
    times 16 db 0xCC
b104:
    mov edx, 0x176006
    xchg esp, edx
    push dword 0x3A52
    popfd
    mov ecx, 0x145004
    xchg esp, ecx
    pushfw
    popfw
    and si, 4
    mul bp
    int 49
    dw 0x801
    jmp dword 0xAB:b105
    times 23 db 0xCC
b105:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [gs:word 13968]
    mov cx, [ecx-1474470]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    pop ax
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [dword 340565]
    pushad
    mov eax, 0
    popad
    push word [esp-73720]
    pop word [word 53320]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    add si, [word 49215]
    sbb edx, 2
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x503F
    lea dx, [word 38544]
    int 54
    fldpi
    pushaw
    popaw
    fninit
    int 49
    dw 0x8D5
    jmp word 0xA3:b106
    times 11 db 0xCC
b106:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    sub ch, [gs:word 63123]
    push bx
    push bp
    call strict near x255
    jmp strict near x256
x255:
    mov cx, 0x7
    mov dx, 0
    div cx
    ret 4
x256:
    mov [word 41023], bp
    imul ax, [gs:word 46736], 99
    xchg si, [dword 49218]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xAD7A
    xlatb
    fild dword [bx-32058]
    mov [gs:bx+26904], cx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    movzx edi, word [gs:bx-5861]
    shld edx, ebp, 1
    mov cx, 7
    mov dx, 7
x257:
    div cx
x258:
    lea dx, [bx+124]
    int 49
    dw 0x0
    push word b107
    ret
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b107:
    mov [bx-32058], di
    add eax, 0
    setg byte [gs:bx-12022]
    aad
    cwd
    mov [bx+8], dh
    mov [gs:bx-1762], esi
    cmp cx, 16384
    mov di, 0
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x259:
    bound di, [esp+242205]
    times 6 db 0xCC
x260:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x0
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp dword 0xF3:b108 + 0x30000
BITS 32
b108:
    lea edi, [esp-24351]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    test [4156], eax
    push dword [ds:edi*8-11085472]
    or ebx, 0x4000000
    bsr esi, ebx
    push dword 0x2F
    pop gs
    add ecx, 0
    jp short x261
    or dword [ds:edi*4-5505848], 71
x261:
    add esp, [edi-1052288]
    popad
    mov [116325], edx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [ss:1376576], ah
    add ebx, -4096
    int 49
    dw 0x8D5
    push dword b109 + 0x0
    ret
b109:
    adc [16445], eax
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    jnc short x262
    imul ebp, [esp-94239]
x262:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, x263 + 0x20000
    call ebx
    jmp strict near x264
x263:
    lea eax, [45117]
    or ah, bl
    mov [12351], si
    sub [esp-45080], ecx
    pop ebx
    jmp ebx
x264:
    int 54
    fld dword [es:esp-36893]
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0xD44AC159, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x13D9D9, 0xFFFFF, 0xF2, 0xC
    DESC 0x15364F, 0xFFFFF, 0xF3, 0xC
    DESC 0x150BE8, 0xFFFFF, 0xF2, 0xC
    DESC 0x13EDD3, 0xFFFFF, 0xF3, 0xC
    DESC 0x147CED, 0xFFFFF, 0xF2, 0xC
    DESC 0x14DDEF, 0xFFFFF, 0xF3, 0xC
    DESC 0x147C65, 0xFFFFF, 0xF3, 0xC
    DESC 0x151F59, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x14F96C, 0xFFFFF, 0xF2, 0xC
    DESC 0x14C762, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x147EF6, 0xFFFFF, 0xF3, 0xC
    DESC 0x170000, 0xFFFF, 0xF2, 0x0
    DESC 0x140000, 0xFFFF, 0xF3, 0x0
    DESC 0x150000, 0xFFFF, 0xF2, 0x0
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
    dw x13, x14
    dw x15, x16
    dw x18, x19
    dw x22, x23
    dw x27, x28
    dw x29, x30
    dw x32, x33
    dw x34, x35
    dw x40, x41
    dw x42, x43
    dw x45, x46
    dw x47, x48
    dw x51, x52
    dw x53, x54
    dw x55, x56
    dw x57, x58
    dw x59, x60
    dw x61, x62
    dw x63, x64
    dw x70, x71
    dw x72, x73
    dw x76, x77
    dw x78, x79
    dw x84, x85
    dw x88, x89
    dw x92, x93
    dw x94, x95
    dw x96, x97
    dw x100, x101
    dw x105, x106
    dw x112, x113
    dw x114, x115
    dw x120, x121
    dw x125, x126
    dw x131, x132
    dw x141, x142
    dw x145, x146
    dw x147, x148
    dw x149, x150
    dw x151, x152
    dw x153, x154
    dw x159, x160
    dw x161, x162
    dw x167, x168
    dw x179, x180
    dw x184, x185
    dw x186, x187
    dw x189, x190
    dw x192, x193
    dw x195, x196
    dw x204, x205
    dw x206, x207
    dw x208, x209
    dw x210, x211
    dw x216, x217
    dw x220, x221
    dw x224, x225
    dw x231, x232
    dw x233, x234
    dw x239, x240
    dw x241, x242
    dw x244, x245
    dw x246, x247
    dw x257, x258
    dw x259, x260
ktab:
    times 32 db 0
    dd 0x15B23C
    dw 0xEF
    times 4057 db 0
    dw 0xC7
    times 1 db 0
    dd 0x6FFC
    dw 0xC000
    dw 0x2
    dw 0x77
    dd 64
    times 1 db 0
    dw 0x7F
    times 1 db 0
    dw 0xDF
    dw 0x9EBA
    dw 0x11F
    dd 0xC0807D3B
    dw 0xDB
    dw 1
    dw 0x6004
    dw 0xC276
    dw 0x117
    dw b9
    dw 53381
    dw 0x3
    times 3 db 0
    dd 0x2040
    dw b11
    dw 0x662E
    dw 0x117
    times 1 db 0
    dw 0x35F
    dw 0x37F
    times 1 db 0
    dw 0x2B17
    dw 0xA7
    dd 0x143043
    dd x38
    dw 0xB3
    dw 0x0
    dw 0xB
    dw 0x7B3F
    dw 0x11F
    dd 0x1460A8
    dw 0x77F
    dw 0x35F
    dw 0x37F
    dw 0x825
    dw 0x37E
    times 1 db 0
    dw 0x37F
    dw 0x37F
    dw 0x8000
    dw 0x8F
    times 3 db 0
    dd 0x3003
    dw 0x5FFD
    dw 0xFF9
    dw 0x17
    dw 0x37E
    dw 0x37F
    dw b20
    dw 0xA3
    dw 0x37E
    times 3 db 0
    dw 0x37F
    dw 0x37F
    dd 0x46A141DF
    dw 0xD3
    times 1 db 0
    dd 0x15840C
    dw 0x37B
    dw 0x37F
    dw 0xE7
    dw 0x9FF1
    times 3 db 0
    dw 0x3698
    dw 0x87
    dd b27 + 0x10000
    times 1 db 0
    dw 0x3051
    dd 0x3B06969D
    dw 0xDB
    dd x82
    dw 0xA3
    times 2 db 0
    dw x90
    times 3 db 0
    dw 0x3690
    times 3 db 0
    dd b37 + 0x20000
    dw 0x63
    dd 0x158002
    dw 0x9F
    dd 7
    dw 0xA2E0
    dw 0xE3
    dw 0xE7A1
    dw 0xFF
    dd 0x7EB3E024
    dd 3
    dw 0x3F
    dd 8
    dw 0xE7
    dw 0xFF1
    dd 0x15E881
    times 1 db 0
    dd b51 + 0x10000
    dd 0x7EB35FF4
    dd x129 + 0x10000
    dw 0xFC91
    dw 0xD3
    dd 33
    dw 0xBFCD
    dw 0x5F
    dd 64
    times 1 db 0
    dw 0x600C
    dd 0x3FED
    dw 0xC64A
    dw 0x10F
    dw 0x80
    dw 0x47
    times 2 db 0
    dd 0x143451
    dw 0x67
    times 3 db 0
    dd b62 + 0x0
    dw 0x7B89
    dw 0x1F
    dd 0x143454
    dw 0x67
    dd 0xF31F
    dd 0x14F363
    times 2 db 0
    dd 2
    dw 0x13
    times 3 db 0
    dd 0x154004
    dw b69
    dd 0xFFFFFFFE
    dw 0x73
    dw 0x3F16
    dw 0x5ADE
    dw 0x37E
    dw 0x37F
    dd b72 + 0x0
    times 3 db 0
    dd 0x155002
    dw 0x5B
    dd 2
    dd b74 + 0x0
    dw 0x63
    dd 0x15BF40
    times 2 db 0
    dw 0xA39A
    dd 0x151EA0
    times 1 db 0
    dd b76 + 0x0
    dw 0xF3
    dd b77
    dw 0xA3
    times 1 db 0
    dw 0x6277
    dw 0x8
    dw 0x5B
    dw b82
    dw 0xFF
    times 1 db 0
    dw b83
    dw 0xC020
    dw 0x7F
    dw 0x6062
    times 2 db 0
    dd b84
    dw 0xB3
    dd 0x173006
    times 3 db 0
    dw 0x0
    dw 0x83
    dd b88 + 0x30000
    dw 0x53
    dd 0x158E89
    dw 0x97
    dd b89 + 0x0
    dd 16
    dd 0x153336
    dd b92
    dw 0xB3
    dw 100
    dw 199
    times 2 db 0
    dw 0xFC65
    dw 0xF
    times 3 db 0
    dd 0x14100A
    dw x226
    dw 0x4048
    dw 0xAF
    times 3 db 0
    dw b98
    dw 0x581F
    times 1 db 0
    dw 0x0
    dw 0xFFFF
    dw 100
    dw 199
    dw b101
    dw 0x5B
    dd 0x159FF8
    dw 0x27
    dw 0xFF
    dd 0x173010
    dd 0x0
    dw 0xCBD4
    dd 0x8818C30A
    dd 0x15BFFC
    dw 100
    dw 199
    dd 0x4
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
    mov dword [NGDT + 0xEC], 60416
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
    mov dword [NIDT + 3 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x10000) & 0xFFFF0000)
    mov dword [NIDT + 4 * 8], 0x530000 + ((l3h - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 4 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x20000) & 0xFFFF0000)
    mov dword [NIDT + 50 * 8], 0x530000 + ((l3i - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 50 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x20000) & 0xFFFF0000)
    mov dword [NIDT + 51 * 8], 0x530000 + ((l3i - $$ + 0x10000) & 0xFFFF)
    mov dword [NIDT + 51 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x10000) & 0xFFFF0000)
    mov dword [NIDT + 52 * 8], 0x530000 + ((l3i - $$ + 0x10000) & 0xFFFF)
    mov dword [NIDT + 52 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x10000) & 0xFFFF0000)
    mov dword [NIDT + 53 * 8], 0xAB0000 + ((l3w - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 53 * 8 + 4], 0x0000E700 + ((l3w - $$ + 0x0) & 0xFFFF0000)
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
    mov ecx, 1161
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0xA9322459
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
x265:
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
    jb x265
    mov edi, 0x140
x266:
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
    jb x266
    mov edi, 0x16F
x267:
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
    jb x267
    mov edi, 0x170
x268:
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
    jb x268
    mov edi, 0x190
x269:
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
    jb x269
    mov edi, 0x27
x270:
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
    jb x270
    mov edi, 0x28
x271:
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
    jb x271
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
