; p2i_rpg12: random 32-bit and 16-bit code of level 3 whose pages keep vanishing, with task switches, 12 of 21: every block's registers, flags and
; memory. The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_dp: random level 3 code under demand paging (mkrand6.py ): seed 12, 110 blocks, at most 12 pages there
VHCS  equ 0x10000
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
FHASH equ 0x24010
VIF   equ 0x24014
TSSA  equ 0x2E100
TSSC  equ 0x2E200
NFT   equ 56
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
    cmp esi, 0x44000
    jne .z
    mov esi, 0x46000          ; and the handlers' and helper tasks' page
    mov ebx, 1
    jmp strict near .b
.z: jmp strict near xend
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
    cmp dword [ebp + 32], 13
    jne .no
    test byte [ebp + 50], 2          ; from virtual-8086 mode
    jnz strict near hmon
.no: pop es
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
hmon:                                ; a sensitive instruction of virtual-8086 code: the monitor does it (EBP: the frame of hexc)
    movzx esi, word [ebp + 44]
    shl esi, 4
    movzx edi, word [ebp + 40]
    add esi, edi
    xor edx, edx
.p: mov al, [esi]
    inc esi
    inc edi
    cmp al, 0x66
    jne .q
    mov dl, 1
    jmp short .p
.q: movzx eax, al
    rol dword [FHASH], 1
    add [FHASH], eax
    movzx ebx, word [ebp + 52]
    movzx ecx, word [ebp + 56]
    shl ecx, 4
    cmp al, 0xFA
    je .cli
    cmp al, 0xFB
    je .sti
    cmp al, 0x9C
    je .pf
    cmp al, 0x9D
    je strict near .ppf
    cmp al, 0xCD
    je strict near .int
    cmp al, 0xCF
    je strict near .iret
.bad: pop es
    pop ds
    popad
    jmp strict near hbad
.cli: mov dword [VIF], 0
    jmp strict near .done
.sti: mov dword [VIF], 0x200
    jmp strict near .done
.pf: call .img
    test dl, dl
    jnz .pf4
    sub bx, 2
    mov [ecx + ebx], ax
    jmp short .sp
.pf4: sub bx, 4
    mov [ecx + ebx], eax
.sp: mov [ebp + 52], bx
    jmp strict near .done
.img: mov eax, [ebp + 48]
    and eax, 0x4CD5
    or eax, 0x3002
    or eax, [VIF]
    ret
.set: push eax
    and eax, 0x200
    mov [VIF], eax
    pop eax
    and eax, 0x4CD5
    and dword [ebp + 48], ~0x4CD5
    or [ebp + 48], eax
    ret
.ppf: test dl, dl
    jnz .ppf4
    movzx eax, word [ecx + ebx]
    add bx, 2
    call .set
    jmp short .sp
.ppf4: mov eax, [ecx + ebx]
    add bx, 4
    call .set
    jmp short .sp
.int: movzx eax, byte [esi]
    inc edi
    movzx edi, di
    mov [ebp + 40], edi
    cmp al, 49
    je .i49
    cmp al, 48
    je .i48
    cmp al, 54
    je .i54
    cmp al, 56
    je .i56
    cmp al, 50
    jb .bad
    cmp al, 53
    jbe strict near .out
    cmp al, 0x60
    jb .bad
    cmp al, 0x63
    ja .bad
    push eax                         ; to the virtual-8086 handler
    call .img
    sub bx, 2
    mov [ecx + ebx], ax
    mov ax, [ebp + 44]
    sub bx, 2
    mov [ecx + ebx], ax
    mov ax, [ebp + 40]
    sub bx, 2
    mov [ecx + ebx], ax
    mov [ebp + 52], bx
    pop eax
    and eax, 3
    mov edi, [CODE_BASE + vhtab + eax * 4]
    shl eax, 12
    add eax, VHCS
    mov [ebp + 44], ax
    mov dword [VIF], 0
    jmp short .done
.iret: test dl, dl
    jnz .ir4
    movzx edi, word [ecx + ebx]
    mov ax, [ecx + ebx + 2]
    mov [ebp + 44], ax
    movzx eax, word [ecx + ebx + 4]
    add bx, 6
    jmp short .ir
.ir4: mov edi, [ecx + ebx]
    mov eax, [ecx + ebx + 4]
    mov [ebp + 44], ax
    mov eax, [ecx + ebx + 8]
    add bx, 12
.ir: call .set
    mov [ebp + 52], bx
.done: movzx edi, di
    mov [ebp + 40], edi
.out: pop es
    pop ds
    popad
    add esp, 8
    iretd
.i49: pop es
    pop ds
    popad
    add esp, 8
    jmp strict near h49
.i48: jmp strict near h48
.i54: pop es
    pop ds
    popad
    add esp, 8
    jmp strict near h54
.i56: int 56
    jmp short .out
h58: push eax                        ; a helper task's word
    push ds
    mov ax, 0x10
    mov ds, ax
    rol dword [FHASH], 3
    mov eax, [esp + 4]
    add [FHASH], eax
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
vhtab: dd 0, 0, 0, 0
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
    times ((0x1000 - 26 - ($ - $$)) & 0xFFF) nop
s0:
    mov edx, 0x147002
    mov esi, 0x1566E0
    mov eax, 0x15799B
    movzx ecx, byte [ds:eax-5770]
    movzx ecx, byte [ds:eax+1645]
    push esi
    pop edx
    mov edx, [ds:esi+4859]
    mov esi, [ds:eax-67999]
    xor eax, [ds:eax-2463]
    imul ecx, [ds:0x15E001]
    mov esi, [ds:0x14F008]
    movzx esi, byte [ds:0x15EFFD]
x1:
    mov esi, strict dword 0x155FFF
x2:
    mov eax, strict dword 0x159FF9
    ret
    times ((0x1000 - 49 - ($ - $$)) & 0xFFF) nop
s1:
    mov ebp, 0x153000
    mov eax, 0x153008
    mov edi, 0x143FFE
    mov edi, [ds:eax-1]
    mov ecx, [ds:ebp+8]
    push edi
    pop ebp
    push edi
    pop eax
    movzx eax, byte [ds:0x156FFC]
    mov edi, [ds:0x15BFF8]
    sub edi, [ds:0x142FF8]
    xor edi, [ds:0x151542]
    mov ebp, 0x148000
x3:
    mov eax, strict dword 0xFF561D7
x4:
    mov edi, strict dword 0x1485BB
    ret
    times ((0x1000 - 45 - ($ - $$)) & 0xFFF) nop
s2:
    mov ebx, 0x14AFF0
    mov esi, 0x14AF70
    mov edi, 0x14AF70
    add edi, [ds:ebx-128]
    mov edi, 0x14B030
    push esi
    pop esi
    mov ebx, [ds:ebx+8207]
    mov edi, 0x14FD77
    mov esi, 0x153114
    mov edi, 0x158000
    movzx edi, byte [ds:esi-12560]
x5:
    mov esi, strict dword 0x14A07C
x6:
    mov edi, strict dword 0x14A0BC
    ret
    times ((0x1000 - 44 - ($ - $$)) & 0xFFF) nop
s3:
    mov ebx, 0x158000
    mov eax, 0x158084
    mov esi, 0x158087
    mov ebx, [ds:ebx+134]
    mov ecx, [ds:eax-71828]
    mov ebx, [ds:esi-45190]
    xor ebx, [ds:eax+67]
    mov ebx, 0x158007
    mov eax, [ds:ebx+124]
    mov esi, [ds:ebx-1]
x7:
    mov eax, strict dword 0x14EFF8
x8:
    mov esi, strict dword 0xFFFF
    ret
    times ((0x1000 - 32 - ($ - $$)) & 0xFFF) nop
s4:
    mov ebx, 0x149000
    mov ecx, 0x14DFF9
    mov esi, 0x15D7F0
    mov esi, [ds:esi-63415]
    mov ecx, [ds:ecx+40608]
    mov ecx, [ds:ebx+0]
    sub edi, [ds:ebx-36864]
    xor ecx, [ds:ebx-1]
    xor ecx, [ds:ebx+34674]
    mov ebx, [ds:ebx-20482]
    mov ebx, [ds:0x14DFFF]
    push ebx
    pop edi
    imul esi, [ds:0x14B56C]
x9:
    mov ecx, strict dword 0x15CF37
x10:
    mov esi, strict dword 0x146008
    ret
    times ((0x1000 - 28 - ($ - $$)) & 0xFFF) nop
s5:
    mov ebp, 0x14BFF8
    mov esi, 0x14D001
    mov edx, 0x152008
    movzx edx, byte [ds:esi+53245]
    mov edi, [ds:ebp+55811]
    movzx edi, byte [ds:ebp+0]
    mov edi, [ds:esi-4105]
    mov edx, [ds:ebp+4]
x11:
    mov esi, strict dword 0x146004
x12:
    mov edx, strict dword 0x15364B
    ret
BITS 32
tka:
    rol esi, 21
    movzx edi, word [ds:dword 0x1800DD]
    not edi
    xor ecx, [ds:dword 0x180147]
    push dword [ds:dword 0x1801F3]
    add ebp, [esp]
    pop dword [ds:dword 0x1801F3]
    xadd [ds:dword 0x1802F8], edx
    push dword [ds:dword 0x18023A]
    add edi, [esp]
    pop dword [ds:dword 0x18023A]
    movzx edi, word [ds:dword 0x1801FC]
    not edi
    int 58
    iretd
    xadd [ds:dword 0x180059], esi
    push esi
    pop ebx
    imul ebp, [ds:dword 0x1801D5]
    xadd [ds:dword 0x18000F], ecx
    rol edx, 16
    int 58
    iretd
    push dword [ds:dword 0x180288]
    add esi, [esp]
    pop dword [ds:dword 0x180288]
    sub edi, [ds:dword 0x18025F]
    xor ebp, [ds:dword 0x1801BE]
    int 58
    iretd
    push dword tka + 0x0
    ret
tkb:
    push ebx
    pop edx
    xadd [ds:dword 0x18038C], edi
    add ecx, [ds:dword 0x14DB37]
    bswap ecx
    add esi, [ds:dword 0x180141]
    sub edx, [ds:dword 0x180084]
    lea esi, [esi+eax*2+2887]
    movzx edx, word [ds:dword 0x180245]
    not edx
    xor ebx, [ds:dword 0x18009C]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0xED89FF0F
    rol ebp, 22
    lea esi, [esi+ecx*2+3846]
    add [ds:dword 0x180397], ebp
    movzx edx, word [ds:dword 0x1802DD]
    not edx
    lea edx, [edx+ecx*2+568]
    add [ds:dword 0x1803BE], edx
    lea edi, [edi+eax*2+3999]
    movzx edi, word [ds:dword 0x180251]
    not edi
    xadd [ds:dword 0x18023A], ebx
    fild dword [ds:dword 0x18023A]
    fistp dword [ds:dword 0x1803E5]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0xED89FF0F
    xadd [ds:dword 0x1800A6], ecx
    add ecx, [ds:dword 0x14BAF7]
    rol ebx, 28
    add edx, [ds:dword 0x14092D]
    push ebp
    pop esi
    bswap esi
    add ecx, [ds:dword 0x180184]
    lea ebp, [ebp+ebx*2+1891]
    add [ds:dword 0x180296], ebp
    int 58
    jmp dword 0x73:0xED89FF0F
    xor ebx, [ds:dword 0x180340]
    movzx ebx, word [ds:dword 0x18017C]
    not ebx
    sub edi, [ds:dword 0x1800D9]
    lea ebp, [ebp+ecx*2+1695]
    bswap ebx
    rol ebp, 14
    push dword [ds:dword 0x18003A]
    add edi, [esp]
    pop dword [ds:dword 0x18003A]
    imul ebx, [ds:dword 0x180035]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0xED89FF0F
    push dword tkb + 0x10000
    ret
lstart:
BITS 32
b0:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [1388543], 13324
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    ja strict near x13
    mov bp, 0x9FFE
    bts eax, 19
    or ebx, 4096
x13:
    sbb ebx, 22
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    dec edx
    sbb di, [1380756]
    fld qword [1339376]
    mov edi, 0x14A000
    mov ecx, 2
    mov dx, 0x334
    insw
    call strict near s3 + 196608
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 7
    mov edx, 7
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x14:
    div ecx
x15:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    sgdt [ecx+1351675]
    mov ecx, [esp-215056]
    int 49
    dw 0x0
    jmp strict near b1 + 196608
    times 7 db 0xCC
b1:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    inc ebp
    lock xor [edi+edx*2-13], dx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    dec dword [1409031]
    mov ebp, [1355780]
    mov dx, 0x5B
    mov es, dx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x8B:0xA3BDC999
    db 0xD5, 0x29
    int 49
    dw 0xC4
    jmp dword far [ds:edi*2-1040355]
b2:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near s2 + 65536
    mov dword [gs:0x130001 + x6], 0x8000
    call strict near s2 + 196608
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 20
x16:
    mov [esi+8069], edx
    dec byte [esi+1]
    add ecx, 0
    sbb di, [esp-188292]
    loopne x16
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
x17:
    xchg [cs:0x23C9], dh
x18:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jmp word far [esi+303019]
    mov edi, 0x1516ED
    add esi, ebp
    cmp si, [es:esp-102402]
    mov edi, [esp-157802]
    mov cx, 0x13
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x19:
    mov gs, cx
    times 12 db 0xCC
x20:
    jnp short x21
    adc cl, dh
x21:
    int 49
    dw 0x8D5
    mov eax, b3 + 0x20000
    jmp eax
    times 13 db 0xCC
b3:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push esi
    call strict near x22 + 65536
    jmp strict near x23
x22:
    mov bx, 0x83
x24:
    mov ds, bx
x25:
    mov cx, [1312752]
    ret 4
x23:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    jns strict near x26
    shld dword [ds:1312752], edx, 23
x26:
    push dword 0x3A16
    popfd
    mov dword [esp-225276], -29
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    sbb dword [fs:1404924], 687322228
    int 49
    dw 0x8D5
    push dword b4 + 0x20000
    ret
b4:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fldz
    fstp st0
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push dword -19
    mov bx, 0xFFFF
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fcos
    fstp st0
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [esp+114735]
    fld1
    fldz
    fdivp st1, st0
    fstp qword [esp-147460]
    fstp st0
    fnclex
    fldcw word [1663021]
    push word 0x4F
    o16 pop gs
    call strict near s5 + 0
    cmp bp, [esi+24436]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    add edx, -4
    int 49
    dw 0x8D5
    jc strict near b5 + -131072
    jnc strict near b5 + -131072
    times 17 db 0xCC
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
b5:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [1416022], 291672913
    pushaw
    popaw
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lea ebx, [esi]
    call word 0x7B:0x28C7
    push esp
    pop ecx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lfs ebp, [esp+106549]
    add edx, 1
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov dh, [edx-70858]
    mov ebp, 0x177FFC
    enter 32, 3
    btr esi, 24
    leave
    inc ebp
    mov esi, 0x14A8E3
    mov edi, 0x15E001
    mov ecx, [ss:1638456]
    repe cmpsd
    int 49
    dw 0x8D5
b6:
    mov ebx, [ebx-4]
    pushaw
    popaw
    mov edx, [fs:ebp*8-12279829]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x3202
    popfd
    fnclex
    fldcw word [ss:ebp+ebp*4-6062003]
    fld1
    fldz
    fdivp st1, st0
    fxch st1
    fstp st0
    fstp st0
    fnclex
    fldcw word [ds:ebp+106566]
    mov ecx, 5
x27:
    or ah, dh
    loop x27
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    db 0xD4, 0xC1
    mov edi, 0x153000
    mov ecx, 1
    mov dx, 0x375
    rep insd
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    fnstenv [ebp-208907]
    fldenv [ecx+1331186]
    mov edi, 0x144FF2
    mov ecx, 7
    mov eax, 0x80000000
    rep stosd
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebp, ebp
    sbb eax, edi
    push eax
    pop eax
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    ror word [ebp-161805], 2
    int 49
    dw 0xD5
    push dword 0x63
    push dword b7 + 0x30000
    retf
b7:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    mov cx, [ebp-3]
    pop bx
    db 0x66
    sldt si
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    jbe strict near x28
    mov esi, [ecx+1638469]
x29:
    jmp dword 0xCB:0x0
x30:
    and ebp, [ss:ebp+ebp*2-3288933]
x28:
    mov edi, [ecx+ecx*8+1638473]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x31:
    test [fs:dword 0x10000], si
x32:
    lea edx, [edi+1355773]
    int 56
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    lss esp, [es:edi*8+1663037]
    push ebp
    mov ebp, [edi+1536002]
    pop esi
    shl byte [ecx+1363966], 5
    int 49
    dw 0xC5
    jmp dword 0x53:b8 + 0x0
    times 11 db 0xCC
b8:
    adc ebp, [edx-1]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    or [ds:edx*8-9490425], dh
    and eax, [edx-15619]
    test esi, ecx
    fld dword [1331126]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x33:
    xchg [cs:0x12B8], ch
x34:
    int 50
    mov dword [ds:edx*8-9490422], -95
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x35:
    add [fs:dword 0x10000], ecx
    times 3 db 0xCC
x36:
    int 49
    dw 0x8C5
    mov edx, b9 + 0x20000
    jmp edx
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
b9:
    fsub dword [es:ecx+1404924]
    fld qword [ds:ecx*4+1323040]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov gs, word [edi+1654865]
    mov cl, 5
    rcr word [edi+1311227], cl
    push dword 0x3297
    popfd
    mov esi, 0x14EE47
    mov ecx, 2
    mov dx, 0x314
    rep outsw
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jge strict near x37
    mov ecx, 32768
x38:
    bound ecx, [1663061]
    times 5 db 0xCC
x39:
x37:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    pop cx
    mov esi, 0x14DFFE
    mov edi, 0x15E003
    mov ecx, [1654877]
    rep stosb
    call strict near s0 + -65536
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    out 0x5B, ax
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
x40:
    mov ds, word [eax+233478]
x41:
    int 49
    dw 0x0
    cmp edx, ebx
    js strict near b10 + -131072
    jns strict near b10 + -131072
    times 2 db 0xCC
b10:
    sub edx, 4096
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 5
x42:
    xor dword [eax-103916], 78
    xadd [es:edi+8], dh
    test [edi-24582], eax
    loopne x42
    enter 16, 0
    mov [eax+124], ebx
    leave
    mov ebp, [edi+233467]
    mov esi, 0x14D01B
    mov edi, 0x14501D
    mov ecx, 7
    std
    repe cmpsd
    cld
    and word [ebp-25632], 19548
    call dword far [ebp+265187]
    jmp strict near x44
x43:
    mov [eax-85977], ebp
    mov esi, ebp
    and [gs:esp-1495087], ebp
    mov ebx, 1077
    btc dword [ds:esi+4], ebx
    retf
x44:
    mov ah, 217
    sahf
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    not ebx
    int 49
    dw 0xD5
    jmp strict near b11 + 131072
    times 4 db 0xCC
b11:
    call dword 0xBB:x45
    jmp strict near x46
BITS 16
x45:
    call dword 0x93:0xBBD128B2
    lock or [ebx+1396177], dx
    mov si, [ebp+248809]
    lea bp, [esi-7360]
    o32 retf
BITS 32
x46:
    fild dword [ss:ebp+ebx*8+8626]
    fxtract
    fstp qword [ebx+1317926]
    fstp dword [ebp-43167]
    add eax, [fs:12241]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    btr esi, 5
    mov ah, 218
    sahf
    call word far [ds:ebp*2-1113783]
    lea esp, [ebp+137386]
    cmp ebx, 7
    pushfd
    popfd
    dec ebx
    jg strict near x47
    mov [ebp-71522], esi
    lea edi, [ebp+ebx*4+47560]
    mov si, [ebx+1668168]
x47:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    or ebp, 4
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x48:
    call dword 0x83:0x0
x49:
    int 49
    dw 0x8C5
    push dword 0x3A17
    push dword 0xF3
    push dword b12 + 0x0
    iretd
b12:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lock xadd [ebp-55145], esi
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    call dword far [ds:ebx*4+1655023]
    dec esi
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x50:
    pop word [fs:dword 0x20000]
x51:
    push bx
    mov [ebp-28951], ebx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x17400A
    enter 4, 1
    xor dword [ebp-163848], 1376060172
    leave
    int 49
    dw 0x8C5
    jmp strict near b13 + 131072
    times 23 db 0xCC
b13:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov gs, word [es:ebp+143375]
    mov ax, 0xB7
    verr ax
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-8]
    clc
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 1
x52:
    cmp eax, [gs:ebp+ebp*2-3212170]
    mov [1376248], ebp
    cmp [gs:ebx+1328183], si
    loop x52
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
x53:
    pop word [fs:dword 0x80000000]
    times 5 db 0xCC
x54:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esp-102402], bh
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    xor bl, ah
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    lea edx, [ecx+1367151]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ebx, [ebp-156699]
    shrd dword [edx-36391], ebx, 31
    push ebx
    pop edx
    int 49
    dw 0xC5
b14:
    add si, [ecx+1318911]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    js short x55
    cmp word [ds:ebp*2-1720336], 7762
x55:
    mov edi, 0x146001
    mov ecx, 16
    mov dx, 0x352
    insw
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 136
    bound di, [ss:ecx+1642507]
    int 56
    jmp dword far [1667103]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    ficom dword [esp-110596]
    fnstsw ax
    and ax, 0xFDFF
    int 49
    dw 0x8C5
    push dword 0xA3
    push dword b15
    retf
BITS 16
b15:
    push word 0x8F
    pop fs
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [ebp-12298]
    push cx
    pop di
    lfs si, [ecx+1667093]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    rol dx, 1
    push word 0x3A82
    popfw
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x15E8A3
    mov edi, 0x15CF38
    mov ecx, 100
    a32 lodsw
    and di, cx
    fbld tword [fs:bp+di+29820]
    fstp st0
    int 49
    dw 0x8C5
    push word 0x3AD7
    push word 0xAB
    push word b16
    iretw
    times 14 db 0xCC
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b16:
    mov cl, [esi]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xE8A8
    mov [ebp-86026], bx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x56:
    db 0x66, 0xE9
    dd 0x3601D
x57:
    mov edx, [dword 1642537]
    or ecx, 0x10000000
    bsf edi, ecx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push word -70
    btc word [fs:si+17822], 7
    push dx
    mov si, [edx+ebp*8-10678357]
    pop ax
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [ds:edx*2+1436699]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 6
    rcr bx, cl
    int 49
    dw 0x1
    mov bx, b17
    jmp bx
b17:
    mov bx, 0xFB
    mov gs, bx
    mov ebp, [gs:dword 0x153FFC]
x58:
    or [gs:dword 0x153FFC], eax
x59:
    mov bx, 0x5B
    mov gs, bx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 208
    sahf
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    imul dword [fs:bx-16943]
    mov ebx, 0x148886
    a32 xlatb
    mov [fs:bx-16797], di
    mov esi, 0x152003
    mov edi, 0x147FFC
    mov ecx, [ebx+321447]
    a32 rep movsd
    mov word [ecx+1317706], 0x8001
    xor dx, dx
    div word [edi+edi*4-5400374]
    cmpxchg [esi+ecx*8+124], di
    lds di, [ecx+1658929]
    int 49
    dw 0x8D5
    jmp strict near b18 + 0
    times 22 db 0xCC
b18:
    sbb [bx+di-1240], eax
    mov cx, 20
x60:
    test bx, ax
    sub word [di-31571], -59
    cmp si, di
    loop x60
    sldt dx
    push dword 0x17E520
    pop esp
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    add edx, [di+3]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int3
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov [fs:di-27693], di
    int 49
    dw 0x8D5
    push word b19
    ret
    times 3 db 0xCC
b19:
    mov [fs:di+993], si
    mov dx, [ss:esp+92949]
    mov esp, [edi-1059610]
    push ax
    mov ax, [edi-1153872]
    pop cx
    lock xadd [di+9391], dl
    db 0xD4, 0x4D
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x5108
    mov di, 0x40FC
    mov cx, 5
x61:
    xor [si+4], ax
    add [di+8], ax
    add si, -4
    add di, 4
    dec cx
    jnz strict near x61
    push cx
    or [edi-1310720], bp
    push word [fs:edi-1217263]
    pop word [di+4083]
    or bp, [si+124]
    int 49
    dw 0x8C5
    push word b20
    ret
    times 15 db 0xCC
b20:
    fdiv qword [word 16658]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, bx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jz strict near x62
    mov bx, 0x20F8
    xlatb
    mov cx, 0
x63:
    div cx
x64:
    verr word [ss:edi+331566]
x62:
    mov [edi-1367938], dx
    sub cx, -4096
    fldz
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [fs:di+12030]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ax, si
    mov esi, 0xFFFF4107
    mov edi, 0x144FFF
    mov ecx, 3
    a32 rep movsd
    int 49
    dw 0x8D5
    push dword 0x3A87
    push dword 0x53
    push dword b21 + 0x20000
    iretd
BITS 32
b21:
    les ax, [ecx+291140]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ecx+65796], eax
    imul eax
    push dword 0x5B
    pop gs
    test [esi-4], si
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jo strict near x65
    lea esi, [esi+1468498]
x65:
    mov ax, 0xFFFE
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    jmp strict near b22 + 0
b22:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    o32 fnsave [edi-1289943]
    o32 frstor [edi-1289943]
    mov edi, 0x168030
    mov ecx, 27
    mov eax, 0x4DB30125
    rep stosd
    fld st4
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fsubp st1, st0
    btr dword [ecx-44986], 1
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 1
    shr word [gs:ecx+1367868], cl
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [edi-1183570]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    or bp, [gs:ebp+7311]
    int 49
    dw 0x8C5
    jmp dword [ecx+ecx*4+291148]
b23:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    adc dx, [ds:ecx-3838]
x66:
    mov es, word [edi-1191751]
x67:
    jecxz x68
    cmp dx, [ecx+124]
x68:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    or bl, ch
    mov esi, 0xFFFF30F6
    mov edi, 0x157001
    mov ecx, 7
    rep stosw
    mov edi, [291159]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov gs, word [edi-1689461045]
    int 49
    dw 0x8C5
    jmp strict near b24 + 0
b24:
    bt word [esi], 3
    mov edx, [ss:edi*4+1832256562]
    xchg ebx, [ds:ecx*2+12]
    call word 0x93:0xF3BF
    mov eax, [edi-1689723244]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ecx-28420], esi
    lea esp, [esp+4]
    not ecx
    smsw word [ecx+3]
    int 49
    dw 0x1
    push dword 0xAB
    push dword b25
    retf
    times 15 db 0xCC
BITS 16
b25:
    inc word [fs:di-17519]
    jbe strict near x69
    inc word [fs:si+7813]
x69:
    mov bx, 0x8108
    mov si, 0xD204
    mov cx, 3
x70:
    mov [si], al
    add bx, 4
    add si, 4
    dec cx
    jnz strict near x70
    mov ax, [es:ecx*4+1986649]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [ds:ecx*4+272678]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    jnp strict near x71
    mov [ds:esi*2-25380], esi
    xor al, [bx+si+32494]
    test dword [ds:ecx+16640], 96
x71:
    mov al, [ds:esi*2-33560]
    fldcw word [esi+294735]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 49
    dw 0x8C4
b26:
x72:
    push word [gs:word 0xFFFF]
x73:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    jnz strict near x74
x75:
    push word [gs:dword 0xFFFFFFF0]
x76:
    mov [fs:bx+si-12629], dx
    mov [bx+si+32624], si
x74:
    int 56
    mov si, [bx+si+32491]
    push ax
    push cx
    call strict near x77
    jmp strict near x78
x77:
    cmpxchg [bx+17915], cl
    shrd edi, edx, 4
    int 56
    ret 4
x78:
    mov si, 0x1B
x79:
    mov ss, si
    times 9 db 0xCC
x80:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fnstsw ax
    and ax, 0x38FF
    jl strict near x81
    sbb [fs:bx+si-13068], al
    or di, [bx+si+10760]
x81:
    int 49
    dw 0x8C5
    jmp strict near b27 + 0
    times 8 db 0xCC
b27:
    sub esi, -4
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x20FC
    push word 0x77
    pop gs
    jo short x82
    shr word [fs:bx-25313], 1
x82:
    push bp
    call word [esp+86108]
    jmp strict near x84
x83:
    mov [word 41220], ax
    jmp dword far [ebx+282729]
    cmp edx, -45
    aaa
    cmp bh, dl
    ret 2
x84:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    fistp dword [bx+8192]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    push ax
    call word 0xA3:x85
    jmp strict near x86
x85:
    mov [gs:bx-4285], bp
    cmp dword [fs:ecx+130587], 96
    retf 4
x86:
    neg ebx
    int 49
    dw 0x8D5
    jmp dword 0x63:b28 + 0x30000
    times ((((0x1000 - 31 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 31 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b28:
    mov bp, [ecx+123138]
    lea esp, [ecx+1585155]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    db 0xD5, 0xED
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ecx+ebx*8+133380], esi
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, -87
    jc strict near x87
    shld dword [ebx+ebx*8+46671], edx, 1
x88:
    lds esi, [274795]
x89:
x87:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 5
x90:
    mov ebx, [4294947072]
    xor edi, [fs:81435]
    loope x90
    cmp ebp, [12556]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    lgs ebx, [282994]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push esi
    pop esi
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [gs:ebx-1261039316]
    int 49
    dw 0x8D5
    jmp strict near b29 + 0
b29:
    mov ax, [ebx+1515615288]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fsqrt
    fstp st0
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x57
    mov fs, si
    mov esp, [ss:ebp+303224]
    push word [ss:ebx+1516966873]
    pop word [4294955268]
    mov ecx, 7
    mov edx, 7
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x91:
    div ecx
x92:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [ss:edx*4+1367791]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x17CFE2
    enter 8, 3
    dec si
    leave
    push dword 0x3A92
    popfd
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x104
    mov edi, 0x16BF36
    mov ecx, [ecx+274809]
    rep stosd
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0x127:0x3796
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lock and [edi-1491010], ebp
    int 49
    dw 0x8C5
b30:
    lea edx, [edx*2+1433326]
    call dword [ds:ecx*8+299396]
    jmp strict near x94
x93:
    shrd ebx, edi, 4
    add [ds:ecx*4+8484], edi
    ret
x94:
    sbb [edx+ebp*8-13905160], edx
    mov eax, 0x150892
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x95:
    mov eax, cr0
x96:
    lock add dword [8444], -58
    call dword far [ebp+90274]
    int 49
    dw 0x8D5
    mov edi, b31 + 0x20000
    jmp edi
    times 5 db 0xCC
b31:
    mov ebp, 0x17CFE2
    enter 8, 1
    adc [eax+edx*2-4298122], esi
    leave
    mov edi, 0xFFFF30FC
    mov ebp, 0x156100
    mov ecx, 40
x97:
    mov [ebp+8], al
    fild dword [edi]
    fistp dword [ebp+8]
    add edi, 12
    add ebp, 16
    dec ecx
    jnz strict near x97
    add ebx, 0
    lock adc byte [gs:ebp*8+1506754941], 124
    movzx edx, word [ecx+33925]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    jmp word far [ds:esi+299146]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fimul dword [edi+48712]
    sub esp, 8157
    push bx
    pop bp
    mov ebp, 0x17B003
    enter 4, 4
    mov edx, [esi+ebp*4-5934955]
    leave
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    test esi, eax
    int 49
    dw 0x8C5
    jc strict near b32 + -131072
    jnc strict near b32 + -131072
    times 10 db 0xCC
b32:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x98:
    add [cs:0x3666], cl
x99:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fdivr qword [ds:edx*2-2682448]
    dec edi
    jg strict near x100
    inc byte [es:edi+1433340]
    mov [ss:esi+1322740], ebp
x100:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x10103
    mov ecx, 1
    mov dx, 0x34A
    rep outsb
    add ebx, edi
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    sub byte [ss:ecx+1367676], 100
    jcxz x101
    mov edx, [ss:ebp*8-10993688]
x101:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fisub word [edi+73257]
    int 49
    dw 0x8D5
    push dword 0xAB
    push dword b33
    retf
BITS 16
b33:
    movsx ebx, cl
    mov cx, 0xB9DF
    faddp st1, st0
    fldpi
    fcos
    fstp st0
    mov cx, 2
x102:
    dec word [edi+3625]
    mov si, [gs:edi+1518017729]
    loop x102
    bts dword [di+32052], 14
    int 49
    dw 0x1
b34:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [edi+335550]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fdivr qword [fs:edi+1518045868]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    jmp word far [ds:edi*2+396263]
    xor ax, [ds:bp+di-19230]
    mov [edi+ebp*4-6209546], si
    int 56
    mov esi, 0x160FF0
    mov edi, 0x15E000
    mov ecx, 7
    a32 es rep lodsw
    fdivr dword [word 4348]
    shl word [ds:bp+20489], 6
    jnp short x103
    mov bp, 0x1B
x104:
    mov fs, bp
    times 9 db 0xCC
x105:
x103:
    int 49
    dw 0xC5
    jmp strict near b35 + 0
    times 14 db 0xCC
b35:
    mov bx, [edi-1429506]
    fldpi
    fsqrt
    fstp st0
    mov di, 0x5B
    mov ss, di
    mov esp, 0x176002
    lea esp, [esp+1]
    setp byte [si-3970]
    fnclex
    fldcw word [ecx+283041]
    fld1
    fldz
    fdivp st1, st0
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xD7
    lar si, si
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [edi-1101496]
    fild dword [di-8023]
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [edi-1101494]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    test ax, si
    fld st2
    push ax
    mov dx, x106
    call dx
    jmp strict near x107
x106:
    inc word [di+125]
    mov si, 0xC5BA
    ret 2
x107:
    int 49
    dw 0x8D5
    jmp word 0xBB:b36
    times 9 db 0xCC
b36:
    push di
    mov bx, [edi-1212246]
    pop dx
    int 56
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0x7B:0xE6DE
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 58
    bt word [es:esp-98604], si
    xor [ecx+ecx*8-27434], cx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    lgs si, [edi-1093300]
    int 49
    dw 0x8C5
    jmp word [edi+edi*4-6582300]
    times 18 db 0xCC
b37:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    fcom dword [gs:bx+di+26253]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    mov esp, [ecx+282838]
    pushad
    popad
    add dl, dl
    fild word [gs:bx+si-31189]
    fild word [edi-1307048]
    fprem
    fstp st1
    fstp tword [bx+si+18054]
    mov ebp, 0x175008
    db 0x66
    enter 0, 1
    db 0x66
    leave
    cmp [gs:di+28581], di
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    les eax, [dword 283057]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push edi
    pop ebx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:bp+di-12385], dh
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [bx+di+33]
    push dword 0x14ECC9
    call dword far [dword 299447]
    in ax, 0x5E
    int 49
    dw 0x8D5
    jmp dword 0xAB:b38
    times 10 db 0xCC
b38:
    mov ebx, 0x179002
    mov esp, ebx
    mov esi, 0xFFFF6107
    mov edi, 0xFFFED427
    mov ecx, 2
    a32 repe cmpsd
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [ebx+ebx*2-4349512]
    jmp dword far [ebp+114872]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xA0FC
    mov di, 0xD0F5
    mov cx, 5
x108:
    add eax, [si-4]
    mov al, [si+1]
    cmp [di+8], eax
    add si, 4
    add di, 4
    dec cx
    jnz strict near x108
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x179006
    db 0x66
    enter 8, 1
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    inc ax
    db 0x66
    leave
    push di
    mov di, x109
    call di
    jmp strict near x110
x109:
    mov ebp, [esp+114888]
    ret 2
x110:
    js short x111
    mov cx, [ss:ebp+1589454]
x111:
    not esi
x112:
    xchg al, [gs:dword 0x10001]
x113:
    mov cx, 16
    btc word [bx+24567], cx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push word 16720
    int 49
    dw 0x1
    jmp word 0xBB:b39
b39:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, ecx
    mov bx, [fs:ebp+1518239317]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x114:
    shl word [gs:dword 0x1FFFF], 1
    times 14 db 0xCC
x115:
    mov byte [gs:bp+28806], -54
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xC107
    mov di, 0x80FC
    mov cx, [ebp+1589458]
    rep stosb
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [gs:bx+si+28406], 0x8001
    xor edx, edx
    div dword [gs:bx+di-20768]
    mov di, 0x10EC
    mov bx, 0xD204
    mov cx, 8
x116:
    mov al, [di+1]
    add di, 2
    add bx, 4
    dec cx
    jnz strict near x116
    mov si, 0x6107
    mov cx, 33
    mov dx, 0x362
    rep outsb
    stc
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    shld word [gs:bx-25298], ax, 2
    int 49
    dw 0xC5
    jmp dword 0x63:b40 + 0x30000
    times 21 db 0xCC
BITS 32
b40:
    adc ebx, edi
    call dword [ebp+1597653]
    jmp strict near x118
x117:
    mov esi, [ebp+1581275]
    and dword [ebp+1367820], 1248876834
    ret
x118:
    mov [esi-1347316], ebx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bp, dx
    pushfd
    popfd
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    jmp word 0x8B:0xABF
    mov esi, 0x15CEFC
    int 49
    dw 0x8D5
    jmp dword 0xAB:b41
BITS 16
b41:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x119:
    jmp word 0xCB:0x5
x120:
    call dword far [esi-1137948]
    mov ax, 0x462B
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0x7B:0x2A914548
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xF103
    mov di, 0x5100
    mov cx, 4
    rep stosw
    int 49
    dw 0x8D5
    jmp strict near b42 + 0
    times 16 db 0xCC
b42:
    mov esi, [ds:bp+si+36]
x121:
    les bp, [ebp+1589479]
x122:
    mov dl, [gs:word 16649]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    test [ds:bp+1], ch
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x0
    mov [gs:bx-28673], dx
    jg strict near x123
    stc
x123:
    lds bx, [fs:ebp+1518247536]
    call dword 0x93:0x665AE14A
    cmp bp, 2
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x6C91
    mov di, 0x30FD
    mov cx, 16
    repe cmpsd
    int 49
    dw 0x8D5
    jmp dword far [ebp+1581295]
    times 8 db 0xCC
b43:
    mov word [gs:bx+28419], 0x1
    xor dx, dx
    div word [gs:bx+28419]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [bx+3840]
    fsubp st1, st0
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x124:
    db 0xD4, 0
    times 13 db 0xCC
x125:
    mov bx, 0xBFF1
    mov di, 0x1004
    mov cx, 5
x126:
    mov dword [di+4], 0x55
    cmp [di+1], eax
    add bx, 4
    dec cx
    jnz strict near x126
    int 49
    dw 0x8D4
    jmp strict near b44 + 0
b44:
x127:
    mov [ds:dword 0x10000], bl
x128:
    mov ax, 0x9FF8
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    jp strict near x129
    call word 0x7B:0x3B8C
x129:
    mov [bx+20483], dl
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 51
    mov bx, 0xE002
    int 49
    dw 0x8D4
    jmp word [ebp+1605880]
    times 16 db 0xCC
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b45:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [ebp+1589498]
    fldz
    fldz
    fdivp st1, st0
    btc word [ds:bp+8263], 4
    mov word [gs:word 42992], 0x3
    xor dx, dx
    div word [gs:word 42992]
    fild dword [ds:bp+di+4100]
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [ebp+1589500]
    mov bp, [ebp+1263223]
    call strict near x130
    jmp strict near x131
x130:
    or si, -47
    ret
x131:
    neg word [bx-14556]
    int 49
    dw 0x8D5
    jmp word 0xB3:b46
    times 21 db 0xCC
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b46:
    neg ebp
    mov si, 0x9000
    mov cx, 3
    mov dx, 0x364
    rep outsd
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:bx+di-20486], eax
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0xBB:x132
    jmp strict near x133
x132:
    mov esi, 0x9090
    mov [bx+si+8186], bl
    mov bh, [di+16380]
    retf
x133:
    jc strict near x134
    cbw
    pushaw
    popaw
x134:
    int 49
    dw 0x8D5
    mov di, b47
    jmp di
b47:
    lds esi, [ss:esi+esi*8+1309677]
    mov dx, 0x322
    out dx, eax
    fnclex
    fldcw word [dword 1650948]
    fld1
    fldz
    fdivp st1, st0
    fld1
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [esi+254070]
    mov ecx, [fs:esi+1516627842]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    neg word [esi+132]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [es:word 3585]
    push dword 0x15C020
    call dword far [esi+esi*8-11052037]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    imul dword [es:word 16785]
    int 49
    dw 0x801
    jmp word 0xA3:b48
    times 18 db 0xCC
b48:
    not byte [es:si-20103]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x0
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x70FE
    mov cx, 0
    mov dx, 0x350
    rep insb
    mul dx
    and word [es:di-8194], 16020
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    push bp
    call strict near x135
    jmp strict near x136
x135:
    int 56
    xor bl, [es:di+8191]
    mov di, 0x2
    cmp di, bp
    ret 4
x136:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    neg bx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    sub di, 16384
    int 49
    dw 0x8D5
    jmp word 0xAB:b49
    times 13 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b49:
    mov esi, 0x152FFC
    mov edi, 0xFFFF10F9
    mov ecx, 2
    a32 rep movsd
    push esp
    pop ebx
    mov bx, [gs:bx+si-20484]
    shr word [gs:si+3159], 1
    test edx, ecx
    mov edx, [gs:si+32760]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov ss, word [esi+262413]
    mov sp, 0xB004
    push edx
    mov ebx, [ss:di-24833]
    pop edi
    int 49
    dw 0x8C5
    mov bx, b50
    jmp bx
    times 5 db 0xCC
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b50:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi+16], bp
    int3
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    add [gs:si+8190], bp
    mov esp, [fs:dword 1518317210]
    push di
    pop ax
    and dx, bx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    jc strict near x137
    add dx, [esi+4]
    movsx ebx, word [dword 1388547]
x137:
    movzx ebp, word [esi-38852]
    mov word [dword 1388560], 0x3
    xor dx, dx
    div word [dword 1388560]
    int 49
    dw 0x0
    jmp dword 0xF3:b51 + 0x30000
    times 9 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b51:
    mov [es:esi-1396419], edi
    push word 0xD7
    o16 pop fs
    mov bp, 0x7F
    push ecx
    call dword 0xAB:x138
    jmp strict near x139
BITS 16
x138:
    mov bp, [ecx+ecx*8+1650969]
    o32 retf 4
BITS 32
x139:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x14E003
    mov ecx, 16
    mov dx, 0x32A
    rep outsw
    imul ebp
    mov ecx, 2
x140:
    mov [esi-24609], ebx
    mov word [esi+12], 7426
    sub [gs:36862], edx
    loop x140
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    clc
    push dword 0x3F
    pop fs
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp dword 0x53:b52 + 0x20000
    times 7 db 0xCC
b52:
    call dword far [ds:ecx*2+1659163]
    jmp strict near x142
x141:
    or ebp, 0x4000
    bsr edi, ebp
    not edx
    retf
x142:
    mov ebx, 0xDFF7
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    and dword [ebx+1297346], 92
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    call dword far [fs:ecx+esi*2-2383656]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, esi
    int 49
    dw 0x8C5
    jmp dword [fs:ecx+ecx*2+344356]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
b53:
    mov esi, 0x15E9AF
    mov edi, 0xFFFFC0FC
    mov ecx, 16
    rep stosb
    sub ebp, -4
    push ebx
    call strict near x143 + 0
    jmp strict near x144
x143:
    mov ebx, [ds:ecx+1659179]
    mov esi, [edi+1452207]
    cmpxchg [edi+ecx*8+1339156], si
    mov bp, 0xD000
    ret 4
x144:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    sar dword [ds:ebx*4-4074030], 3
    cmp eax, eax
    jo short x145
    inc byte [ds:edi*2+1390374]
x145:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x146:
    mov eax, cr0
    times 11 db 0xCC
x147:
    mov [ebx+42814], ecx
    int 49
    dw 0x8D5
    jz strict near b54 + -131072
    jnz strict near b54 + -131072
    times 1 db 0xCC
b54:
    fldpi
    call dword [ds:ebx*8-9213089]
    jmp strict near x149
x148:
    sub ax, si
    mov esi, 0x14B8CA
    pop edx
    jmp edx
x149:
    test [ebx+16], edi
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jno strict near x150
    test si, bx
    inc ebp
x151:
    lock dec byte [ss:dword 0x10000]
x152:
x150:
    call word 0x93:0xEA41
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    call dword [ebx+edi*2+317025]
    jmp strict near x154
x153:
    mov ebp, 0xFF
    mov eax, [ebx+301183]
    ret
x154:
    test word [esi+59182], 82
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    sbb edx, [ebx+esi*8-10841730]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, esi
    add esi, -4096
    int 49
    dw 0x8D5
    jmp strict near b55 + -65536
b55:
    mov edx, 0
x155:
    bound edx, [ebx+301187]
x156:
    mov [edx+1343488], ebp
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, -20498
    pushad
    popad
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [eax+8196], esi
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    or ebx, 2
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    xor esi, ebp
    or edx, 0x8
    bsr eax, edx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ecx+48577], dl
    mov [esi+3], al
    push ebx
    pop edi
    int 49
    dw 0x40
b56:
    int 52
    mov ebx, 0x14B8B9
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    jmp word 0x8B:0x7DF
    mov ecx, 7
    mov edx, 7
x157:
    div ecx
x158:
    add bp, [esi+edx*8-54]
    int 49
    dw 0x8D5
    mov edx, b57 + 0x20000
    jmp edx
    times 5 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b57:
    sub bh, cl
    fistp qword [ecx+ecx*4+1366188]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    push eax
    call strict near x159 + -131072
    jmp strict near x160
x159:
    mov [edi+1894], dl
    mov [edi+ecx*2-11], edx
    lea cx, [1380349]
    db 0x66
    str cx
    ret 4
x160:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    jz short x161
    neg dword [edi+esi*8-10783334]
x161:
    jp strict near x162
    xchg edx, ecx
    mov edx, [ds:edi*4-4074030]
x162:
    movsx eax, byte [edi+1]
    fcom qword [edi+38734]
    fnstsw ax
    and ax, 0xFDFF
    add sp, -4092
    push dword 1907456944
    push edi
    push ecx
    mov ebx, x163 + 0x20000
    call ebx
    jmp strict near x164
x163:
    mov ebp, [edi+10086]
    sub dword [esi+edi*4-5364517], 78
    sub esi, 1867393949
    int 56
    ret 8
x164:
    int 49
    dw 0x8D5
    jz strict near b58 + -65536
    jnz strict near b58 + -65536
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b58:
    les eax, [edi+esi*2-562577573]
    mov si, 0xCF
    mov es, si
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    call dword far [ds:esi*8+2045323987]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    setns byte [eax-11553]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [ds:esi+1867394873]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov dh, [eax+14142]
    mov [edi+eax*4-5432008], ebp
    mov dx, 0x87
    mov fs, dx
    mov [fs:esi+1867554851], edx
    jl short x165
    btc word [esi+1867489073], 10
x165:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    int 49
    dw 0x8C5
    jmp dword 0xB3:b59
    times 5 db 0xCC
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b59:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    lea ecx, [di+1]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    str word [es:di-10424]
    lfs ax, [dword 1659217]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [edi+43227]
    mov cx, 3
x166:
    mov bl, [esi+1867407155]
    mov [esi+1867386881], cx
    loop x166
    mov [es:si+28414], dx
    pushad
    popad
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [dword 1659221]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x167:
    call word 0x5B:0x0
    times 8 db 0xCC
x168:
    fldpi
    fsin
    fstp st0
    mov ebx, 0x14A1A8
    a32 xlatb
    lds ebx, [dword 1659223]
    int 49
    dw 0x0
    push word b60
    ret
    times 14 db 0xCC
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
b60:
    mov esi, 0x155FFE
    mov edi, 0xDD41
    mov ecx, 1
    a32 rep movsb
    movzx ebp, word [ebx+1298010]
    add eax, ebp
    lfs bx, [dword 1659229]
    jl short x169
    sbb bl, [ebx+1380479]
x169:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fldz
    fstp st0
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push esi
    push dword 0x147FFE
    call dword 0xDB:0xC2CE6825
    int 49
    dw 0x8D5
    jmp dword 0x53:b61 + 0x0
BITS 32
b61:
    call dword far [esi+258402]
    call dword [ecx+esi*2-1142423]
    jmp strict near x171
x170:
    mov edi, [ecx+1400703]
    lock xadd [esi+64], ebx
    lea edx, [ecx+1313977]
    mov eax, [ecx+1355776]
    ret
x171:
    adc dword [ecx+1335304], 641000399
    mov ds, word [ds:ecx*2+1667435]
    jle strict near x172
    call word 0x127:0x4F08
x172:
    int 49
    dw 0x8D5
b62:
x173:
    cmpxchg [gs:dword 0xFFFFFFF0], ebx
    times 3 db 0xCC
x174:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [ecx-2146140158]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 27
    bt dword [2148823039], ecx
    mov edi, 0x151004
    push dword 0xCB
    push dword 0x0
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x175:
    retf
x176:
    add sp, 8
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [edi-2147204757]
    mov [ds:esi+ecx*4+2147463060], eax
    ja strict near x177
    movsx edi, byte [ds:ecx*2-2146111510]
    in ax, 0x52
x177:
    call word 0x7B:0xDA3A
    call dword 0x63:x178 + 0x10000
    jmp strict near x179
x178:
    mov eax, 0x145FFF
    adc [ecx-2146107421], ebp
    lea esi, [ecx-2146047839]
    retf
x179:
    int 49
    dw 0x8D5
b63:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    lea ecx, [esi-1]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov gs, word [esi+207029]
    jmp dword far [esi+207031]
    xor dword [edx-2147452105], 1701886534
x180:
    clts
x181:
    int 49
    dw 0x8C5
    jmp dword 0xAB:b64
    times 14 db 0xCC
BITS 16
b64:
    jcxz x182
    movzx eax, word [esi+4]
x182:
    dec word [esi+ecx*2-2871672]
    fstp dword [gs:dword 2148903324]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0x8002
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x183
    add al, [es:si+30536]
x183:
    mov sp, [edx-2145873545]
    push bp
    mov cx, [ss:si+29518]
    pop bp
    push si
    push si
    call word far [edx-2145865351]
    jmp strict near x185
x184:
    mov word [edx-2146148346], 101
    retf 4
x185:
    int 49
    dw 0x8D5
    jmp strict near b65 + 0
    times 11 db 0xCC
b65:
    mov [es:si+26436], si
    sub bx, [es:bx+1371]
    pushaw
    popaw
    lss esp, [ds:esi*8+2137656223]
    pushad
    popad
    add esp, 20514
    push word -91
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0x7B:0x304
    lgs si, [gs:dword 2149151109]
    int 49
    dw 0x8D5
    jmp word 0xB3:b66
b66:
    lea ebx, [word 12556]
    shld word [edx-2146107396], di, 9
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    sbb si, 47
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xA001
    int 49
    dw 0x8D5
    push word b67
    ret
    times 16 db 0xCC
    times ((((0x1000 - 24 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 24 - ($ - $$)) & 0xFFF) : 0) nop
b67:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x5B
    push word 0x0
x186:
    retf
x187:
    pop dword ebx
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0x93:0xB06654F9
    lea dx, [dword 2148884472]
    mov bp, 0xFB
    mov fs, bp
x188:
    xadd [fs:dword 0x142FFE], di
x189:
    mov bp, 0x5B
    mov fs, bp
    pushaw
    popaw
    mov [edx+edx*8-2146281416], si
    int 49
    dw 0x8D5
    jmp word 0xBB:b68
b68:
    mov ebp, 0x176000
    db 0x66
    enter 32, 3
    db 0x66
    leave
    sbb [edx+edx*4-2146221384], dl
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x8015ECCB
    a32 xlatb
    push dword 0x3AC6
    popfd
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xD7
    mov ss, dx
    mov sp, 0xD024
    push bp
    pop dx
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x190:
    hlt
x191:
    call strict near x192
    jmp strict near x193
x192:
    btc word [bp-29493], 10
    and di, 4
    setbe byte [bp+12]
    ret
x193:
    int 49
    dw 0x8C5
    jmp strict near b69 + 0
b69:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x80150001
    mov edi, 0x6000
    mov ecx, [ebx+206014]
    a32 rep stosd
    mov [es:word 53247], cx
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lea dx, [bx+di-28103]
    int 56
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x8015E001
    mov edi, 0xEFFF
    mov ecx, 16
    a32 rep stosb
    mov word [bp+di-4113], 0x6269
    xor dx, dx
    div word [ss:di+20463]
    call dword far [gs:ebx+2146395396]
    fnsave [ds:edi-2146201711]
    frstor [es:bp+di+12177]
    mov di, 0x7FA0
    mov cx, 27
    mov eax, 0x80
    rep stosd
    int 54
    fistp qword [ss:di+24569]
    fild dword [ss:di+27851]
    fxtract
    fstp qword [gs:bx+di+19289]
    fstp dword [ss:bx+26163]
    push word 0x5010
    pop sp
    pushaw
    popaw
    int 49
    dw 0x0
b70:
    add ecx, 0
    pushfd
    popfd
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    sbb dh, [ss:bx+si-27853]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    bswap edi
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ebx, word [edi+ecx*2+1939173372]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    ror word [gs:bp+di+24672], 7
    cmp word [ebp-1474555], 23
    push ax
    pop bp
    mov eax, [gs:si+12350]
    or [ss:di+10776], dx
    int 49
    dw 0x8C5
    jmp dword 0x63:b71 + 0x0
BITS 32
b71:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [edi+1939435927]
    mov ebp, 1088
    bt dword [esi], ebp
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [esi-4], 17
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    sbb [ds:esi*8+2137448441], bh
    mov esi, 0x80157F9B
    mov edi, 0xD16E
    mov ecx, 100
    stosw
    int 49
    dw 0x8D5
    jmp dword far [edi-2145894357]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b72:
    bts word [ss:si-31576], 10
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fstp dword [ss:si-31579]
    rcl dl, 6
    cmp bx, dx
    jno short x194
    mov edi, 0x442
x194:
    adc [ss:si-32667], edx
    inc dword [ss:si-31579]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [es:si-32671]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fistp qword [es:bp+15288]
    call word 0x93:0x5F87
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:bp+31678], ax
    int 49
    dw 0x8D5
    jmp dword 0x63:b73 + 0x20000
    times 3 db 0xCC
BITS 32
b73:
    sub [ebp+15294], edi
    db 0xD5, 0x0
    mov ecx, [ecx-2146106402]
    push word 0x5B
    o16 pop es
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, bp
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x2FFC
    mov ebx, 0x80144FE8
    mov ecx, 8
x195:
    xor [ebp+1], eax
    mov al, [ebp+8]
    add ebp, 2
    add ebx, 4
    dec ecx
    jnz strict near x195
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    imul bp, [ebp+12]
    mov sp, [ds:ecx*4-2145824351]
    popad
    btr dword [2148843516], 22
    int 49
    dw 0x1
    push dword b74 + 0x10000
    ret
    times 15 db 0xCC
    times ((((0x1000 - 31 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 31 - ($ - $$)) & 0xFFF) : 0) nop
b74:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x67
    mov es, dx
    xchg eax, [2148904964]
    mov edi, [2148864000]
    mov sp, 0xFFFD
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x196:
    pop dword [2148851744]
x197:
    mov sp, 0x4021
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x5B
    o16 pop ss
    mov esp, 0x17D001
    push bp
    pop si
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fild dword [2148906779]
    int 49
    dw 0x1
    push dword b75 + 0x10000
    ret
b75:
    fabs
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [2149142948]
    fldpi
    fldpi
    fmulp st1, st0
    mov esi, [ds:2148810753]
    mov ecx, 0x14BF3D
    fldcw word [ecx-2147184020]
    fstp st0
    fnclex
    fldcw word [ds:ecx*2+2146407219]
    mov esi, 0x80153001
    mov edi, 0x154FFF
    mov ecx, 64
    stosb
    add bp, -4096
    cmp edx, 16384
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [ecx-2145832593]
    int 49
    dw 0x8D5
    js strict near b76 + 131072
    jns strict near b76 + 131072
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b76:
    push edx
    mov eax, [ecx-2145923139]
    pop esi
    fild dword [ecx-2146132040]
    mov eax, [ds:ecx-2145824397]
    mov ecx, 6
    rcl ebx, cl
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x142730
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fsubr dword [2148895642]
    fldpi
    mov [ecx+eax*4-2146149761], esi
    int 49
    dw 0xD5
    mov esi, b77 + 0x20000
    jmp esi
    times 13 db 0xCC
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b77:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0x154000
    mov bp, 0xE68A
    shrd edx, eax, 2
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    mov cx, 117
    bound cx, [edi-2147221062]
    lfs ebp, [es:edi+262590]
    fdiv qword [ebp+1437445]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [eax-2145840698]
    fldpi
    fldpi
    fmulp st1, st0
    sbb eax, edi
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [ds:ebp+edi*2+2146115329]
    fchs
    fstp st0
    fnclex
    fldcw word [gs:ebp+356616]
    mov esp, [ebp+1667274]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    xor edx, [ebp+1421049]
    mov ebp, 0x153D7D
    int 49
    dw 0x8C5
b78:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    enter 8, 0
    leave
    mov edi, [esp+86473]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x15D20D
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0x153D7F
    js strict near x198
    add edx, -4
    movsx ebp, word [ss:ecx-18140]
    and edx, ebx
x198:
    mov ebp, 0x17E006
    enter 0, 4
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [fs:ebx-1384984]
    leave
    sbb ebp, [ds:ecx*4+2143298850]
    push dword [ebx+2147397099]
    push dword 0x15A008
    call dword 0xDB:0x848F4F65
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ecx+2147451521], 785774295
    jmp dword 0x8B:0xE0422F4
    xor edi, edx
    int 49
    dw 0x8C5
    mov ebx, b79 + 0x0
    jmp ebx
    times 2 db 0xCC
b79:
    fisub dword [gs:ecx*8-11008951]
    push ecx
    mov edi, [ds:ecx*8+2137912328]
    pop ecx
    cmc
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    sub esi, [ds:edi+2147439229]
    mov ah, 90
    sahf
    cmp cx, [ecx-2147483009]
    int 49
    dw 0x8D5
    push dword 0xBB
    push dword b80
    retf
BITS 16
b80:
    inc byte [fs:di+8830]
    mov dx, cx
    bts word [ecx+2147414689], 7
    add esi, 16384
    mov esi, 0x80148FF7
    mov edi, 0x15BFFF
    mov ecx, [edi-2147249710]
    a32 rep movsw
    fbstp  [ecx-2146078722]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    not word [gs:word 20542]
    xchg cl, [fs:ecx+73757]
    sub ah, [edi+2147405948]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [fs:si-30746]
    int 49
    dw 0x8D5
    jmp dword far [edi-2147266103]
BITS 32
b81:
    mov ebp, [fs:edi-1392779]
    mov esi, 0x80142FFF
    mov edi, 0x151003
    mov ecx, [edi+esi*8+2137186787]
    std
    rep movsb
    cld
    push ecx
    push dword 0x14D254
    call dword 0xDB:0xEE30CB84
    dec word [esi+97955]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dword [ds:esp+2147348474], 83
    call strict near x199 + -65536
    jmp strict near x200
x199:
x201:
    hlt
    times 18 db 0xCC
x202:
    mov ebp, 0xFFFFFFFF
    ret
x200:
    call dword 0xB3:x203
    jmp strict near x204
BITS 16
x203:
x205:
    les di, [ss:edi+esi*2-2383391]
x206:
    setz byte [dword 2148855808]
    o32 retf
BITS 32
x204:
    fbld tword [ecx-2146160769]
    fstp st0
    jecxz x207
    cmp di, [ebp+1409057]
x207:
    shrd dx, bx, 4
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    bswap ebx
    int 49
    dw 0xC5
    js strict near b82 + -65536
    jns strict near b82 + -65536
    times ((((0x1000 - 46 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 46 - ($ - $$)) & 0xFFF) : 0) nop
b82:
    fnstcw word [gs:edi-1281987]
    enter 8, 0
    mov [2148806653], ecx
    leave
    mov esp, [ebp+1642990]
    push edi
    pop esi
    inc dword [ecx-2146160644]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [edi-2147212818]
    int 54
    fldcw word [ebp+1690734]
    jg short x208
    mov bp, 0x67
    lsl ebx, ebp
x208:
    jg short x209
    mov bx, [esp+36118]
x209:
    push ebx
    mov esi, x210 + 0x0
    call esi
    jmp strict near x211
x210:
    mov [2148868092], edi
    mov ecx, 3679
    btr dword [edi+2147427066], ecx
    ret 4
x211:
    mov eax, [ecx-2145844330]
    int 49
    dw 0x1
b83:
    lea esp, [esp-1]
    mov ds, word [eax-2147134973]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 1924
    btc dword [1518054781], ecx
    add ecx, edx
    int 49
    dw 0x8D5
    mov ebp, b84 + 0x20000
    jmp ebp
    times 1 db 0xCC
b84:
    push dword 0xEF
    pop ds
    fnclex
    fldcw word [es:eax+332293]
    fldz
    fldz
    fdivp st1, st0
    mov eax, 0x14FFFC
    fxch st1
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:edi-1052167]
    mov bp, 0xC7
    lsl eax, ebp
    call strict near x212 + -65536
    jmp strict near x213
x212:
    add ebp, [edi-1363974]
    or edi, [fs:edi-1310726]
    rol esi, 1
    ror si, 1
    ret
x213:
    int 49
    dw 0x8C5
    jmp dword 0xB3:b85
    times ((((0x1000 - 38 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 38 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b85:
    xchg di, si
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x1FF6
    mov edi, 0x143001
    mov ecx, [es:edi+336386]
    a32 rep movsw
    movzx ebp, word [esp+63469]
    sub bp, -4
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword far [es:esi+1659401]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    jmp word far [ss:esp+270859]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    lar cx, word [ss:edi*4-3624466]
    and [di+20473], bx
    sub bl, [si+12]
    sbb eax, ebp
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    xchg di, bp
    int 49
    dw 0x8D5
    jmp strict near b86 + 0
b86:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:bp+si+20537], bx
    mov di, 0x2004
    mov si, 0x2FF8
    mov cx, 2
x214:
    fild dword [di]
    fistp dword [si+1]
    mov eax, [di+4]
    mov [si+1], eax
    add di, 4
    add si, 4
    dec cx
    jnz strict near x214
    mov cx, 0xC000
    mov [esp+57337], edi
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, 112
    mov cl, 1
    rcr ax, cl
    mov word [gs:bp+di+41], 0x8001
    xor dx, dx
    div word [fs:si+4091]
    fld tword [ds:bp+di-8214]
    int 49
    dw 0x0
    jmp strict near b87 + 0
    times 7 db 0xCC
b87:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [fs:esi-16387], 6
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    add esi, 0
    jnc short x215
    mov dx, [ss:dword 1355648]
x215:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [si+16392]
    add ax, -4096
x216:
    fldcw word [ds:dword 0x10000]
    times 3 db 0xCC
x217:
    int 49
    dw 0x8D5
    jmp strict near b88 + 0
b88:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    mov dx, x218
    call dx
    jmp strict near x219
x218:
    test cl, al
    mov ax, [esp+287253]
    mov si, 0xFF8
    ret 2
x219:
    mov [word 61436], di
    sldt word [gs:bp+28739]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    test si, di
    jz strict near x220
    sub byte [esp+46792], 91
x220:
    mov [gs:bp+si+28746], ecx
    movsx edx, word [fs:bp+16371]
    jge strict near x221
    btc dx, 13
    mov edx, [gs:bp+si+20551]
x221:
    cwd
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x2FF8
    mov si, 0xE004
    mov cx, 40
x222:
    mov [si-4], al
    add di, 1
    add si, 4
    dec cx
    jnz strict near x222
    int 49
    dw 0x8D4
    jmp word far [es:dword 1667606]
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b89:
    mov edi, 0x170FFC
    mov esp, edi
    cmp eax, ecx
    pushfd
    popfd
    int 54
    fsub dword [ds:bp+di-30346]
    push dx
    push si
    call word 0xBB:x223
    jmp strict near x224
x223:
    cbw
    dec word [gs:edi-1399115]
    xor word [edi-1507328], 19119
    rcl cx, 7
    retf 4
x224:
    btc esi, 6
    lfs di, [gs:dword 348763]
    sub cl, [fs:bp-4]
    int 49
    dw 0x8D5
    jc strict near b90 + 0
    jnc strict near b90 + 0
    times 13 db 0xCC
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b90:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    xor si, [ds:edi*8-12485029]
    mov ecx, 0x1B4A9827
    mov edx, 0
    div ecx
    mov dx, 0x3F
    mov fs, dx
    cmp edi, -69
    setg bh
    mov dword [ecx-457816099], 1893439763
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x225:
    pop word [ds:word 0xFFFF]
x226:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    dec si
    int 49
    dw 0x8D5
    jmp dword 0x53:b91 + 0x30000
BITS 32
b91:
    test ecx, 4096
    jo strict near x227
    mov ecx, 0x80000000
    adc eax, -4
    smsw word [edi-1515520]
x227:
    mov esi, 0x15BFFF
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x17101C
    enter 4, 4
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    sub edx, [es:ebp-126968]
    leave
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0x107:0x2BBD
    xor [esp-126973], cx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x7F
    pop ds
    push ebx
    push dword 0x15B000
    call word 0xDB:0xB5B4
    mov ecx, 5
x228:
    or ebp, [esi-1408920]
    loopne x228
    int 49
    dw 0x8C5
    push dword 0x32D3
    push dword 0xAB
    push dword b92
    iretd
    times 22 db 0xCC
BITS 16
b92:
    cdq
    jnz strict near x229
x230:
    lgdt [fs:si+6]
    times 18 db 0xCC
x231:
    and si, [gs:si-24515]
    mov si, 0x4FFF
x229:
    xchg dx, [word 11053]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [edi-1305986]
    jmp strict near x233
x232:
    dec word [di-16257]
    or bx, dx
    retf
x233:
    not word [fs:di-12301]
    lea esi, [di+12375]
    int 54
    fistp qword [di+12371]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x7988
    xlatb
    int 49
    dw 0x8C5
    jmp dword far [gs:esi+344580]
b93:
    call dword 0xF3:x234 + 0x10000
    jmp strict near x235
BITS 32
x234:
    mov cl, 3
    rcr bp, cl
    mov ax, [esi-27947]
    retf
BITS 16
x235:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0x179020
    xchg esp, edi
    push bp
    mov ax, [edi-1359735]
    pop bp
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xFFFF2067
    mov edi, 0x14AE70
    mov ecx, [edi+esi*8-638741]
    a32 rep movsd
    add eax, [bx+si-30980]
    mov word [ds:esi*2+56965], 16406
    out 0x55, ax
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0x93:0x99C08A6F
    mov edx, [fs:bx-10235]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0x127:0xF2E1
    int 49
    dw 0x8D5
    jmp strict near b94 + 0
b94:
    cbw
    mov ebx, [fs:esi+409656]
    mov [ecx+edi*2-2723074], esi
    push word 0xF7
    pop ds
    mov ax, 0xF
    lar eax, eax
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x179030
    db 0x66
    enter 4, 1
    mov di, [es:esi+1490441]
    db 0x66
    leave
    pushad
    mov ecx, 0
    popad
    int 49
    dw 0x8D5
    jmp dword far [gs:esi+413824]
    times 23 db 0xCC
BITS 32
b95:
    push edx
    call dword far [gs:ecx+356992]
    jmp strict near x237
BITS 16
x236:
    mov cx, [es:ebx*8-9558890]
x238:
    jmp dword far [gs:ecx+295504]
x239:
    mov [ds:bp+22415], ah
    o32 retf 4
BITS 32
x237:
    mov ebx, 0x14906A
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    shr eax, 7
    cwde
    push edx
    pop eax
    jcxz x240
    inc edi
x240:
    mov esi, x241 + 0x0
    call esi
    jmp strict near x242
x241:
    rol eax, 1
    xor [ebx-1314974], esi
    add eax, [ecx+20101]
    add dword [ss:ecx*2+1269648], 138020582
    ret
x242:
    jno short x243
    mov ebx, 3750
    bt dword [ss:ebp+ecx*8-467440], ebx
x243:
    int 49
    dw 0x1
    mov esi, b96 + 0x20000
    jmp esi
b96:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x244:
    db 0xD4, 0
    times 1 db 0xCC
x245:
    lds edi, [ss:ebp+ecx*8-188320]
    and dh, dh
    sub [ebp-201945], eax
    call dword far [gs:edi+332311]
    mov eax, 0x151006
    mov esp, eax
    pop edi
    pop esi
    pop esi
    pop edx
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    and edx, [ebp-200755]
    mov esp, [es:eax+262742]
    add edi, 0
    pushfd
    popfd
    int 49
    dw 0x8D5
    jz strict near b97 + 0
    jnz strict near b97 + 0
    times 19 db 0xCC
b97:
    not dword [ebp-151608]
    mov [ecx+ebp*2-3088356], eax
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fsin
    fstp st0
    shr dh, 3
    mov esi, 0x40FA
    mov edi, 0x140FEE
    mov ecx, 9
    rep lodsw
    int 49
    dw 0xC5
    jmp strict near b98 + -131072
    times 14 db 0xCC
b98:
    push dword 0xF
    pop es
    mov edi, 0x20FE
    mov edx, 0xFFFFE108
    mov ecx, 2
x246:
    mov dword [edx], 0x55
    movzx eax, byte [edi-4]
    add edi, -4
    add edx, 4
    dec ecx
    jnz strict near x246
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    add ebx, 0
    adc bl, [ebp-147116]
    push eax
    mov edx, x247 + 0x10000
    call edx
    jmp strict near x248
x247:
    sbb [16652], eax
    push ebx
    pop edx
    ret 4
x248:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 2
x249:
    mov edx, [28928]
    loop x249
    mov esi, 99
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x250:
    bound esi, [ebp+98864]
x251:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 2
x252:
    sub dx, [ds:ebp*2-3047260]
    mov ebx, [ds:ebp*8-12406904]
    loop x252
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x8B:0x4C211480
    int 49
    dw 0x8D5
    jmp dword 0xBB:b99
    times 5 db 0xCC
BITS 16
b99:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    les bx, [ecx+ebp*8-12062228]
    mov si, 0x9034
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 2
x253:
    dec dx
    sub [gs:bx-4282], bp
    loop x253
    mov esp, 0x17B008
    push esi
    pop ebp
    int 49
    dw 0x8D5
    push dword 0x3AD2
    push dword 0x53
    push dword b100 + 0x30000
    iretd
    times 23 db 0xCC
    times ((((0x1000 - 31 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 31 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b100:
    cmp edx, eax
    cli
    sti
    mov ecx, 20
x254:
    cmp edi, -42
    adc dword [4294955936], 16
    mov [37126], edi
    loopne x254
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0x7B:0x796B
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 49
    dw 0x8D5
    jmp strict near b101 + 0
b101:
    mov ebp, [esp-122891]
    call word 0x93:0x47B9
    call dword 0xF3:x255 + 0x30000
    jmp strict near x256
x255:
    mov dword [ds:4294915890], 77
    retf
x256:
    lfs ebx, [283504]
    push edx
    mov ecx, 0x1467F0
    push ecx
    call word 0xDB:0xD44E
x257:
    neg dword [fs:dword 0x10106]
x258:
    sldt word [fs:ebx-1417219]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    into
    int 49
    dw 0x8D5
    jmp strict near b102 + -65536
b102:
    mov [ebx-1400566], ecx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    cdq
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [4294938883]
    mov bx, [ebx-1471521]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    sar word [ds:ecx-1365547], 1
    lea esp, [esp-8]
    ficom dword [ecx-1267444]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    push eax
    mov ebx, x259 + 0x0
    call ebx
    jmp strict near x260
x259:
    dec edx
    ret 4
x260:
    sbb dx, 16384
    mov esi, 0xFFFFD100
    mov edi, 0x167FFC
    mov ecx, [edi-1191046]
    rep stosd
    int 49
    dw 0x8D5
    jmp dword far [ds:299898]
    times 20 db 0xCC
BITS 16
b103:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    bswap esi
    mov ax, [si-1]
    call word far [ecx+275328]
    jmp strict near x262
x261:
    mov dx, [esi+ecx*2-13479035]
    retf
x262:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x263:
    lldt bx
x264:
    dec byte [word 63165]
    int 49
    dw 0x8D5
    jmp word [ecx+edi*4-5598330]
b104:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x265:
    xchg bp, [fs:word 0xFFFF]
    times 19 db 0xCC
x266:
    adc bx, 2
    imul di, [si+32641]
    cmpxchg [ecx-4], ax
    call dword 0xF3:x267 + 0x30000
    jmp strict near x268
BITS 32
x267:
    mov [4294922508], ch
    add edx, edx
    retf
BITS 16
x268:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    sub ch, [fs:si-32763]
    mov ecx, 6
    rcr eax, cl
    int 49
    dw 0xD5
    jmp strict near b105 + 0
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b105:
    push word 0x1B
x269:
    pop fs
x270:
    add esp, 2
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    sub esp, 20477
    mov [si+15], di
    lea dx, [si-20187]
    push cx
    pop bx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    lfs eax, [esi-13487221]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    jnc short x271
    mov bx, 0x8000
x271:
    int 49
    dw 0x8D5
    jmp dword 0x53:b106 + 0x0
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b106:
    pushaw
    popaw
    cmp ecx, edi
    sbb edx, [eax+43887]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword far [eax+283536]
    mov esi, 0xFFFFD108
    mov ebp, 0x149FF8
    mov ecx, 17
x272:
    movzx eax, byte [esi-4]
    mov [ebp+8], al
    add esi, 1
    add ebp, 4
    dec ecx
    jnz strict near x272
    mov esi, 0xFFFFD107
    mov edi, 0x15FFFC
    mov ecx, [edi-1166438]
    repne scasw
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push bx
    mov si, [esi+176126]
    pop dx
    mov edi, 0x158001
    mov ecx, 16
    mov dx, 0x335
    rep insd
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    int3
    int 49
    dw 0x8D5
    push dword 0x63
    push dword b107 + 0x20000
    retf
b107:
    push esi
    push edx
    mov edx, x273 + 0x30000
    call edx
    jmp strict near x274
x273:
    mov [ds:ebp*2-2647175], ebx
    mov ecx, 0x15D008
    mov si, 0x28F4
    xchg ax, [ecx-1406740]
    ret 8
x274:
    mov edi, 0x1563C7
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fcos
    fstp st0
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    add [ebp-25047], ebp
    cmpxchg [ds:edi*8-11255095], eax
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jmp word far [edi-1110061]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fchs
    mov ebp, 0x176003
    enter 0, 4
    leave
    int 49
    dw 0x8D5
    jc strict near b108 + 65536
    jnc strict near b108 + 65536
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
b108:
    adc ebp, [ecx-1414932]
    mov dx, 0x32C
    in al, dx
    mov word [es:edi+41375], -74
    cmpxchg [edi-1409733], dx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    verr word [ds:edi*8-10939034]
    mov esp, [edi-1110054]
    push dword [edi-1346259]
    pop dword [edi-1364678]
    sub edx, esi
    add esp, [ecx-1129571]
    pop esi
    pop ebx
    pop edx
    mov ebx, 0x5DBE
    xlatb
    not eax
    call word far [ecx+edi*2-3949549]
    mov edi, 0x154000
    mov ecx, 0
    mov dx, 0x314
    rep insd
    int 49
    dw 0x8D5
    jmp strict near b109 + 0
b109:
    mov dh, [ds:ebx*4-58866]
    mov si, 0x8F
    mov es, si
    mov ebp, 0x14DEFB
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    movzx bp, byte [ecx-4]
    push dword [ebx+edi*4-5570559]
    pop dword [ds:ebx*8-167984]
    mov ecx, 0x8001
    mov edx, 0
    div ecx
    les si, [ds:edi*8-10865747]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x275 + -196608
    jmp strict near x276
x275:
    mov ecx, [ebx+edi*8-11132477]
    mov [edi-1347292], ah
    pushaw
    popaw
    xor [edi+edi*4-6930175], ebx
    ret
x276:
    mov ecx, [ebx+275958]
x277:
    mov eax, cr2
    times 7 db 0xCC
x278:
    int 49
    dw 0x8C5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xA5AFBCFE, 0xFFFFF, 0xF2, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xA599C27B, 0xFFFFF, 0xF3, 0xC
    DESC 0x14DEFC, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0x153F99, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x154F03, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x1441DD, 0xFFFFF, 0xF3, 0xC
    DESC 0x150134, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
    DESC 0x140000, 0xFFFF, 0xF3, 0x0
    DESC 0x150000, 0xFFFF, 0xF3, 0x0
    DESC 0x16FF00, 0xFFFF, 0xF3, 0x0
    DESC 0x170010, 0xFFFF, 0xF2, 0x0
    DESC 0x148000, 0xFFFF, 0xF3, 0x0
    DESC 0x140031, 0xFFFF, 0xF3, 0x0
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
    dd 0x00780000, 0x0000E500
fttab:
    dw x14, x15
    dw x17, x18
    dw x19, x20
    dw x24, x25
    dw x29, x30
    dw x31, x32
    dw x33, x34
    dw x35, x36
    dw x38, x39
    dw x40, x41
    dw x48, x49
    dw x50, x51
    dw x53, x54
    dw x56, x57
    dw x58, x59
    dw x63, x64
    dw x66, x67
    dw x72, x73
    dw x75, x76
    dw x79, x80
    dw x88, x89
    dw x91, x92
    dw x95, x96
    dw x98, x99
    dw x104, x105
    dw x112, x113
    dw x114, x115
    dw x119, x120
    dw x121, x122
    dw x124, x125
    dw x127, x128
    dw x146, x147
    dw x151, x152
    dw x155, x156
    dw x157, x158
    dw x167, x168
    dw x173, x174
    dw x175, x176
    dw x180, x181
    dw x186, x187
    dw x188, x189
    dw x190, x191
    dw x196, x197
    dw x201, x202
    dw x205, x206
    dw x216, x217
    dw x225, x226
    dw x230, x231
    dw x238, x239
    dw x244, x245
    dw x250, x251
    dw x257, x258
    dw x263, x264
    dw x265, x266
    dw x269, x270
    dw x277, x278
ktab:
    times 33 db 0
    dd b2 + 0x0
    dw 0x53
    dw 0x1C53
    dw 0x8B
    dw 0x37B
    dw 0x37F
    times 2 db 0
    dd 0x14146F
    dw 0xF7
    times 1 db 0
    dd 9
    times 2 db 0
    dw 0x37B
    times 3 db 0
    dw 0x37F
    dd 0x15306D
    dd 0x2
    dd 0x177008
    dw 0x5B
    dw 0xF7
    dd 100
    dd 199
    dd 3
    times 3998 db 0
    dw 0x1B
    dd 0x154422
    dd x43 + 0x10000
    dw 0xF3
    dw 0x4422
    dw 0xB104
    dw 0x93
    dw 0x4001
    dd 0x2D4957A6
    dw 0xEB
    dw 0x47
    dw 100
    dw 199
    dd 0x61882195
    dw 0x8B
    dw 0x77F0
    dw 0xAF
    dd 0x1
    dd 33
    dw 0x7C55
    dw 0x5F
    dw 0x2
    dd 0x17C003
    times 3 db 0
    dw 0xD7
    dw 0xF63A
    dw 0x87
    times 2 db 0
    dd 0x154255
    times 3 db 0
    dd b23 + 0x0
    dw 0x73
    dd 0x64B79290
    dw 0xD7
    dw 0x72D0
    dw 0x77F
    times 2 db 0
    dw x83
    dd 0x1F4DF27A
    dw 0x8B
    dd 0x0
    dw 0x83
    times 1 db 0
    dd 0xA5A95CCD
    dw 0x57
    dd 0x14B000
    dd 0x17CFE0
    dd 100
    dd x93 + 0x30000
    dd 0x54574819
    dw 0xD3
    dw 0x17B5
    dw 0x8B
    times 3 db 0
    dd 0x141FA6
    dw 0x2DFC
    dw 0xD3
    dw 0x84D3
    dw 0x8B
    dw 0x37B
    dw 0xD7
    dw 0x37F
    dw 0xB97A
    dw 0xCF
    dw b37
    dd 0x175006
    dd 0xDCA1409B
    dw 0x9F
    dd 0x31645A3B
    dw 0xDB
    times 1 db 0
    dw 0x19BE
    dw 0x93
    times 2 db 0
    dd 0xCB5B10AE
    dw 0x8B
    dd 0xEFFD
    times 1 db 0
    dw 0xF001
    dw 0xFFFF
    dw 33
    times 1 db 0
    dd x117 + 0x0
    times 2 db 0
    dd 0x14CFF8
    dd 0x882D8CDD
    dw 0x107
    times 2 db 0
    dw 37121
    dw 0xC3
    dw 0x20FC
    dw 0xD7
    dd b43
    dw 0xBB
    times 3 db 0
    dw b45
    dw 0x37E
    dw 0x37F
    times 2 db 0
    dd 0x159090
    dw 0x67
    times 1 db 0
    dw 0x37B
    dw 0x37F
    times 3 db 0
    dd 0x33FD6033
    dw 0xDB
    dw 0xC7
    dw 0xB004
    dd 0x17D010
    dw 0x7F
    dd x141 + 0x30000
    dw 0xF3
    dd 0x792BB030
    dw 0x11F
    dd b53 + 0x30000
    dd 0x14B8BA
    dd x148 + 0x20000
    dd x153 + 0x20000
    times 2 db 0
    dd 0x15BFF8
    dd 100
    dd 199
    dd 0x14B8C2
    dw 0xF
    dd 0xE58CBEED
    dw 0xEB
    dw 0x7008
    dw 0x47
    dw 0xFFFF
    dd 0xA1A7
    dw 0x5B
    dw 0x4FFC
    dw 0x5B
    dd 0x77B3BE82
    dw 0x127
    dd x170 + 0x10000
    dw 0xF
    times 2 db 0
    dw 0xA7D7
    dw 0x97
    dd 0xDC2CEF25
    dw 0x8B
    dw 0x5C0C
    dw x184
    dw 0xAB
    dd 0x170FE0
    dw 0x5B
    dw 0x4CEE
    dw 0xBF
    dd 64
    times 2 db 0
    dd 0x132E97D
    dw 0x127
    times 2 db 0
    dw 0xB21F
    dw 0x127
    dd b72
    dw 0xB3
    dw 0x4001
    times 1 db 0
    dw 0x35F
    times 3 db 0
    dw 0x37F
    times 2 db 0
    dw 0x37F
    dw 0x936
    dw 0x127
    dd 0xFFFFFFFE
    times 3 db 0
    dw 100
    dw 199
    dd 0xFF
    dw 0x1F
    dw 0x35F
    times 1 db 0
    dw 0x37F
    dd 0x17E004
    dd 0x15D84E
    dd 8
    times 3 db 0
    dd b81 + 0x20000
    dw 0x63
    dd 0
    dw 61800
    dw 0x83
    times 3 db 0
    dw 0x77F
    times 2 db 0
    dd 0x14F004
    dw 0xA585
    dw 0x37F
    dd 0x141FF8
    times 2 db 0
    dw 0x57
    dw 0x37E
    dw 0x37F
    times 2 db 0
    dd 4
    dd 0x56493601
    dw 0x8B
    times 1 db 0
    dw 0x35EF
    dw 0x8B
    dw 0xDF
    dw 0x200E
    dw b89
    dw 0xBB
    times 1 db 0
    dw 0xE008
    dw 0xEF
    dw x232
    dw 0xAB
    dd b93
    dw 0xB3
    times 3 db 0
    dd 100
    times 2 db 0
    dd 0x1561B6
    times 1 db 0
    dd b95 + 0x20000
    dw 0x53
    times 3 db 0
    dd x236
    dw 0xBB
    dw 0x9038
    dd 0x0
    dw 0x3
    times 2 db 0
    dd 0x7F
    dw 0x5F
    dd 0xE46E4C79
    dw 0x127
    dd 0x15D000
    dd 100
    dd 199
    dw 0x8102
    dw 0x87
    dd 0x15C002
    dw 0xCF
    dd 1
    dd b103
    dw 0xA3
    dw x261
    dw 0xAB
    dw 0x7F
    dw b104
    times 2 db 0
    dd 0x0
    dw 0xCF
    dd 0x7B34C83B
    dw 0x8B
    dd 2
    dw 0x41B7
    dw 0x8B
    dw 0x27
    times 1 db 0
    dd 0x146006
    dd 0x9FFA
    dw 0x1735
    dw 0x93
    dw 0x5E42
    dw 0x7F
    times 3 db 0
    dd 0x15CF88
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
    mov dword [NGDT + 0x74], 0x0000E900 | (TSSB >> 16)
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
    mov dword [NGDT + 0x78], 0x00000067 | ((TSSA & 0xFFFF) << 16)
    mov dword [NGDT + 0x7C], 0x0000E900 | (TSSA >> 16)
    mov dword [NGDT + 0x88], 0x00000067 | ((TSSC & 0xFFFF) << 16)
    mov dword [NGDT + 0x8C], 0x0000E900 | (TSSC >> 16)
    mov dword [NGDT + 0x90], 7864320
    mov dword [NGDT + 0x94], 58624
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
    mov dword [NIDT + 56 * 8], 0x00780000
    mov dword [NIDT + 56 * 8 + 4], 0x0000E500
    mov dword [NIDT + 58 * 8], 0x00080000 + h58
    mov dword [NIDT + 58 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 55 * 8], 0x00080000 + h54
    mov dword [NIDT + 55 * 8 + 4], 0x00006E00
    mov dword [NIDT + 3 * 8], 0x530000 + ((l3i - $$ + 0x30000) & 0xFFFF)
    mov dword [NIDT + 3 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x30000) & 0xFFFF0000)
    mov dword [NIDT + 4 * 8], 0x530000 + ((l3i - $$ + 0x10000) & 0xFFFF)
    mov dword [NIDT + 4 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x10000) & 0xFFFF0000)
    mov dword [NIDT + 50 * 8], 0x530000 + ((l3i - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 50 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x20000) & 0xFFFF0000)
    mov dword [NIDT + 51 * 8], 0x530000 + ((l3h - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 51 * 8 + 4], 0x0000EF00 + ((l3h - $$ + 0x0) & 0xFFFF0000)
    mov dword [NIDT + 52 * 8], 0x530000 + ((l3h - $$ + 0x30000) & 0xFFFF)
    mov dword [NIDT + 52 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x30000) & 0xFFFF0000)
    mov dword [NIDT + 53 * 8], 0xAB0000 + ((l3w - $$ + 0x0) & 0xFFFF)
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
    mov ecx, 74
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, KPHY
    mov ecx, 1197
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x27CC22D8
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
    mov edi, 0x46000
    mov ecx, 0x400
    xor eax, eax
    rep stosd
    mov dword [VIF], 0x200
    mov edi, TSSA
    mov ecx, 26
    xor eax, eax
    rep stosd
    mov eax, cr3
    mov [TSSA + 0x1C], eax
    mov dword [TSSA + 0x4], 0x36000
    mov dword [TSSA + 0x8], 0x10
    mov dword [TSSA + 0x20], tka
    mov dword [TSSA + 0x24], 0x202
    mov dword [TSSA + 0x38], 0x180E00
    mov dword [TSSA + 0x48], 0x5B
    mov dword [TSSA + 0x4C], 0x53
    mov dword [TSSA + 0x50], 0x5B
    mov dword [TSSA + 0x54], 0x5B
    mov dword [TSSA + 0x58], 0x5B
    mov dword [TSSA + 0x5C], 0
    mov dword [TSSA + 0x60], 0
    mov dword [TSSA + 0x64], 0x00680000
    mov dword [TSSA + 0x28], 0x61BDF9E2
    mov dword [TSSA + 0x2C], 0x393BBD1E
    mov dword [TSSA + 0x30], 0x9CC39856
    mov dword [TSSA + 0x34], 0xFA676A99
    mov dword [TSSA + 0x3C], 0x73E29B8F
    mov dword [TSSA + 0x40], 0xC5068C74
    mov dword [TSSA + 0x44], 0xBEB6CCE9
    mov edi, TSSC
    mov ecx, 26
    xor eax, eax
    rep stosd
    mov eax, cr3
    mov [TSSC + 0x1C], eax
    mov dword [TSSC + 0x4], 0x35000
    mov dword [TSSC + 0x8], 0x10
    mov dword [TSSC + 0x20], tkb
    mov dword [TSSC + 0x24], 0x3202
    mov dword [TSSC + 0x38], 0x180A00
    mov dword [TSSC + 0x48], 0x5B
    mov dword [TSSC + 0x4C], 0x53
    mov dword [TSSC + 0x50], 0x5B
    mov dword [TSSC + 0x54], 0x5B
    mov dword [TSSC + 0x58], 0
    mov dword [TSSC + 0x5C], 0
    mov dword [TSSC + 0x60], 0x80
    mov dword [TSSC + 0x64], 0x00680000
    mov dword [TSSC + 0x28], 0x8A21BF5F
    mov dword [TSSC + 0x2C], 0x4A07D222
    mov dword [TSSC + 0x30], 0xD6E8008
    mov dword [TSSC + 0x34], 0x4984A3BF
    mov dword [TSSC + 0x3C], 0xA24ACAD3
    mov dword [TSSC + 0x40], 0x486B1E9
    mov dword [TSSC + 0x44], 0x50152686
    mov eax, cr3
    mov [TSSB + 0x1C], eax
    mov dword [TSSB + 0x60], 0x80
    mov edi, 0x100
x279:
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
    jb x279
    mov edi, 0x140
x280:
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
    jb x280
    mov edi, 0x16F
x281:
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
    jb x281
    mov edi, 0x170
x282:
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
    jb x282
    mov edi, 0x190
x283:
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
    jb x283
    mov edi, 0x27
x284:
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
    jb x284
    mov edi, 0x180
x285:
    mov eax, edi
    sub eax, 0x180
    and eax, 0x0
    shl eax, 12
    add eax, 0x46007
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x181
    jb x285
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
