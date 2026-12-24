; p2i_rpg18: random virtual-8086 code whose pages keep vanishing, under a monitor, with task switches, 18 of 21: every block's registers, flags and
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 43, 110 blocks, at most 16 pages there
VHCS  equ 0x8000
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
FHASH equ 0x24010
VIF   equ 0x24014
TSSA  equ 0x2E100
TSSC  equ 0x2E200
NFT   equ 35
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
    align 4, db 0
vhtab: dd vh0, vh1, vh2, vh3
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
BITS 16
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
vh0:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    pushf
    pop ax
    and ax, 0x3200
    add [0x1AC], ax
    int 0x63
    pushf
    pop ax
    and ax, 0x3200
    add [0x358], ax
    rol dword [0x238], 12
    pop ax
    pop ds
    iretw
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
vh1:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    add word [0x269], 0x2724
    add word [0x1DE], 0x9594
    push word [0x350]
    pop word [0x10A]
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
vh2:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    sti
    push word [0x1A7]
    pop word [0x23D]
    add word [0xD2], 0x886B
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
vh3:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    sti
    add word [0x384], 0x29F3
    rol dword [0x1E7], 24
    add word [0x315], 0xE876
    pushf
    pop ax
    and ax, 0x3200
    add [0x1AD], ax
    pop ax
    pop ds
    iretw
BITS 32
BITS 32
tka:
    xadd [ds:dword 0xF80B3], ebp
    bswap edx
    xadd [ds:dword 0xF8399], esi
    fild dword [ds:dword 0xF8399]
    fistp dword [ds:dword 0xF8041]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    rol ebx, 5
    add esi, [ds:dword 0xDBED4]
    rol esi, 12
    add eax, [ds:dword 0xD46F5]
    fild dword [ds:dword 0xF8058]
    fistp dword [ds:dword 0xF81D1]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    push dword [ds:dword 0xF812A]
    add ebx, [esp]
    pop dword [ds:dword 0xF812A]
    push ebp
    pop edi
    lea ebx, [ebx+edx*2+862]
    sub edi, [ds:dword 0xF80D2]
    lea edi, [edi+ebp*2+2641]
    push esi
    pop edi
    add ecx, [ds:dword 0xF8393]
    add [ds:dword 0xF8137], ecx
    rol edi, 17
    int 58
    iretd
    push dword tka + 0x20000
    ret
tkb:
    push dword [ds:dword 0xF8309]
    add esi, [esp]
    pop dword [ds:dword 0xF8309]
    imul edi, [ds:dword 0xF82E1]
    add [ds:dword 0xF83F6], ebp
    lea ebx, [ebx+esi*2+3132]
    xadd [ds:dword 0xF8360], ebx
    fild dword [ds:dword 0xF8360]
    fistp dword [ds:dword 0xF8211]
    int 58
    jmp dword 0x73:0xAB8082DB
    push dword [ds:dword 0xF8279]
    add esi, [esp]
    pop dword [ds:dword 0xF8279]
    bswap ebp
    add [ds:dword 0xF81A6], eax
    xadd [ds:dword 0xF800F], ebx
    movzx edx, word [ds:dword 0xF820F]
    not edx
    add esi, [ds:dword 0xD1D9A]
    lea esi, [esi+ebx*2+1298]
    fild dword [ds:dword 0xF837E]
    fistp dword [ds:dword 0xF8211]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0xAB8082DB
    push dword [ds:dword 0xF80FA]
    add ebx, [esp]
    pop dword [ds:dword 0xF80FA]
    push edx
    pop ecx
    lea esi, [esi+eax*2+2247]
    rol edi, 18
    add [ds:dword 0xF8040], eax
    fild dword [ds:dword 0xF8040]
    fistp dword [ds:dword 0xF8123]
    int 58
    jmp dword 0x73:0xAB8082DB
    push dword tkb + 0x0
    ret
lstart:
BITS 16
b0:
    mov di, 0x1
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x1
    jmp strict near x2
x1:
x3:
    db 0x8E, 0xC8
x4:
    mov di, [fs:di-27729]
    mov bx, [gs:di-1580]
    ret
x2:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xC800
    pop es
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    mov si, 0xC6AC
    fldpi
    cli
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    shld word [es:si-1588], di, 1
    int 49
    dw 0xC5
    jmp strict near b1 + 0
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b1:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:dword 29618]
    fldpi
    fldpi
    fmulp st1, st0
    fst dword [di+12296]
    fstp st0
    fnclex
    fldcw word [fs:di-8993]
    int 56
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    dec di
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xB6B0
    mov di, 0xE020
    mov cx, [fs:dword 33684]
    std
    rep stosd
    cld
    lds bx, [fs:si+3302]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [di+3], 88
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov ecx, 0x3
    mov edx, 0
    div ecx
    int 49
    dw 0x0
    push word 0x32D7
    push word 0xA000
    push word b2
    iretw
    times 21 db 0xCC
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b2:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [bx]
    lgs edx, [fs:bx+di-15465]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    fsub dword [word 57344]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push word [word 46768]
    pop word [gs:bx+di+12285]
    pushf
    sti
    lea dx, [word 57344]
    popf
    or ebx, 0x10000
    bsr ecx, ebx
    int 0x62
    cmp ebx, 51
    jc strict near x5
    mov dword [gs:edx], 0x7
    xor edx, edx
    div dword [gs:si+10576]
    xadd [es:si+31376], ebx
x5:
    int 49
    dw 0x8D5
    jmp word 0x8000:b3
    times 2 db 0xCC
b3:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [di-10574]
    mov dword [si+10576], 6813381
    adc dl, [dword 33296]
    push word 0x3283
    push word 0x8000
    push word x6
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
x6:
    mov edi, [si+7005]
x7:
    db 0xFF, 0xF8
x8:
    int 0x61
    int 49
    dw 0x8D5
    jmp strict near b4 + 0
    times 21 db 0xCC
b4:
    mov bx, [fs:dword 58272]
    mov [bx-28144], di
    mov si, 0x2198
    mov di, 0x6310
    mov cx, 40
x9:
    mov ax, [si+8]
    mov [di-4], ax
    add si, 1
    add di, 4
    dec cx
    jnz strict near x9
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xB400
    xlatb
    fbld tword [si+16892]
    fstp st0
    push ebx
    pop edx
    mov cx, [fs:bx+4002]
    int 49
    dw 0x8D4
    jmp word [fs:dword 41892]
b5:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x10:
    int 0x37
    times 12 db 0xCC
x11:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    push dword 0x3282
    push dword 0x8000
    push dword x12
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
x12:
    cli
    sti
    mov bx, 0x4463
    bt word [word 52211], 7
    push word 0xE8F1
    pop fs
    int 49
    dw 0x1
    jmp word [fs:dword 57608]
    times 14 db 0xCC
b6:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xC800
    pop gs
    push dword [bx+si-503]
    pop dword [es:bx+24216]
    call word [fs:di+23898]
    jmp strict near x14
x13:
    or ax, bp
    cli
    int 56
    sti
    ret
x14:
    jp strict near x15
    sub bx, bp
    sub dx, [di-16864]
x15:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    int 49
    dw 0x8C5
    jmp strict near b7 + 0
b7:
    cmp [ds:dword 12848], di
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    adc [gs:si+32735], ah
    or [si-12209], ax
    mov ax, [fs:word 33036]
    int 56
    cmp word [dword 8642], 37
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    int 49
    dw 0x8D5
    jmp word 0x9000:b8
    times 13 db 0xCC
b8:
    cli
    mov dx, 0x620F
    sti
    mov si, [si-4]
    int 56
    shld word [di-128], ax, 1
    int 49
    dw 0xC5
    jmp strict near b9 + 0
    times 10 db 0xCC
b9:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    aad
    cli
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    or bx, 0x1000
    bsr bx, bx
    mov si, [gs:di+15988]
    aam
    push bp
    call word [fs:di+7518]
    jmp strict near x17
x16:
    cli
    sti
    shr edx, 10
    and si, bx
    ret 2
x17:
    int 49
    dw 0x8C5
    jmp strict near b10 + 0
    times 22 db 0xCC
b10:
    les ax, [fs:di+23904]
    mov ax, 2832
    btc word [gs:di+3152], ax
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    mov si, [ss:di+7246]
    pop di
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [word 21008]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x1
    jmp word far [fs:word 33044]
    times 17 db 0xCC
b11:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    sbb byte [word 4622], -94
    int 0x61
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov dx, [fs:word 41240]
    cmp bx, di
    adc dx, ax
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    int 49
    dw 0x8D5
    jmp strict near b12 + 0
    times 16 db 0xCC
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b12:
    mov ah, 188
    sahf
    adc ah, [word 8720]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:esp+282]
    jmp strict near x19
x18:
    int 56
    ret
x19:
    mov sp, [fs:word 49436]
    db 0x66
    enter 0, 0
    db 0x66
    leave
    call strict near x20
    jmp strict near x21
x20:
    mov bp, 58
    bt word [ds:bp+18684], bp
    ret
x21:
    mov ss, word [fs:bp-16155]
    mov esp, 0xCF0
    lea esp, [esp-8]
    int 49
    dw 0x1
    jmp word 0x9000:b13
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b13:
    inc bp
    call word [fs:bp-16148]
    jmp strict near x23
x22:
    lea di, [bp+4]
    pop dx
    jmp dx
x23:
    mov bp, 0xD210
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    xor si, [es:di-12042]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    mov cx, [ds:bp+12287]
x24:
    fild word [fs:word 0xFFFF]
    times 14 db 0xCC
x25:
    lea esp, [esp+2]
    mov di, [fs:di-24342]
    int 49
    dw 0x8C5
    jmp strict near b14 + 0
b14:
    add bx, -4096
    mov eax, [fs:word 41262]
    or bx, [ds:bp+di+11756]
    sub edi, 20
    int 56
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    test ax, -4096
    mov bx, [ds:bp+17700]
    int 54
    fld qword [ss:word 60656]
    mov sp, 0x9D10
    lea esp, [esp+1]
    int 49
    dw 0x8C5
    jmp strict near b15 + 0
    times 16 db 0xCC
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b15:
    fld qword [ds:eax*8-1450261671]
    mov bp, [fs:word 49458]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    and di, [gs:word 4094]
    int 49
    dw 0x8C5
    jmp strict near b16 + 0
    times 5 db 0xCC
b16:
    mov bx, 0x0
    jcxz x26
    sbb bx, bx
x26:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    lea dx, [word 53784]
    mov cx, 20
x27:
    mov si, [eax+eax*2-1080716574]
    loop x27
    dec ax
    int 49
    dw 0x8D4
    jmp word far [fs:bp-22020]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b17:
    btc dword [ss:eax-1791876864], 29
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, si
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ds, word [fs:bp-13821]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    mov bx, 0xFD78
    xlatb
    neg eax
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [fs:esp+17452]
    int 49
    dw 0x8D5
    jz strict near b18 + 0
    jnz strict near b18 + 0
    times 23 db 0xCC
b18:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    pop bp
    pop di
    inc word [bx+14952]
    dec word [eax+37631]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    add dword [gs:bx-11648], 2011920712
    mov sp, [fs:bx-23607]
    pop esi
    cmp dx, 1
    int 49
    dw 0x8D5
    jmp strict near b19 + 0
    times 19 db 0xCC
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b19:
    mov ax, [fs:bx-31794]
    mov si, 0xC400
    mov gs, si
    call word [fs:bx-7213]
    jmp strict near x29
x28:
    lea ax, [bx+si+16024]
    int 0x63
    ret
x29:
    fbld tword [es:bx-18554]
    fstp st0
    mov bx, 0x4FF0
    mov si, 0x9FF0
    mov cx, 17
x30:
    add [si-4], ax
    push word [bx+4]
    pop word [si-4]
    xor [bx+4], ax
    add bx, 2
    add si, 2
    dec cx
    jnz strict near x30
    mov bp, 0xD4C9
    mov ds, bp
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D4
    jmp word [fs:bx+20797]
    times 22 db 0xCC
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b20:
    int 0x63
    fild word [bx+4957]
    mov edx, 0xFFFF
    mov [gs:si-2097], ax
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x2BF0
    mov di, 0x547E
    mov cx, 64
    ss repne cmpsd
    popad
    and bp, [ss:word 48370]
    fninit
    int 49
    dw 0x8C5
    push word b21
    ret
b21:
    cli
    mov cx, 20
x31:
    add ebx, 0
    adc word [gs:word 20480], 16593
    xor word [word 29550], -17
    loop x31
    cli
    popaw
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 2
    sar ax, cl
    int 49
    dw 0xC5
    jmp word 0x9000:b22
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b22:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    fldpi
    fbld tword [es:word 19000]
    fstp st0
    fisub dword [es:word 34045]
    dec dx
    lea di, [ecx+41835]
    int 49
    dw 0x8D5
    js strict near b23 + 0
    jns strict near b23 + 0
    times 14 db 0xCC
b23:
    int 56
    fnclex
    fldcw word [fs:di+7652]
    fld1
    fldz
    fdivp st1, st0
    fstp qword [word 41836]
    fstp st0
    fnclex
    fldcw word [fs:di+15846]
    mov [es:di-32365], ch
    mov [gs:di-21358], di
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    sub si, 4
    int 49
    dw 0x8D5
    jmp word 0xB000:b24
b24:
    or word [di], 0x4000
    bsf bx, [di]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    call strict near x32
    jmp strict near x33
x32:
    cli
    ret 2
x33:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ss:di+6532], bx
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ah, [dword 41836]
    cmp bp, [di+2248]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    lea esp, [ecx+56574]
    push bp
    mov cx, [gs:di-863]
    pop dx
    int 49
    dw 0x8D5
    jmp word far [fs:esp+1109]
    times 13 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b25:
    mov ds, word [fs:di-8724]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov sp, 3
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x34:
    push dword 5
x35:
    mov sp, 0xDD00
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    sub bp, 4096
    push word 0xD000
    pop ss
    mov sp, 0x800C
    int 49
    dw 0x8D5
    push word b26
    ret
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b26:
    int 0x62
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    movzx si, byte [di+17586]
    sub esi, [di+4]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    fcomp dword [ss:di-15370]
    int 0x62
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x36:
    push word 5
x37:
    mov sp, 0x800C
    int 49
    dw 0x8D5
    mov bp, b27
    jmp bp
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b27:
    xor dword [di+17585], 357196682
    movzx eax, word [dword 41901]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xA820
    mov edi, 0x84FC
    mov ecx, 1
    a32 rep lodsd
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 3
x38:
    or ah, [si]
    movzx ebp, word [di+20303]
    mov [di-11485], dx
    loope x38
    popaw
    push word 0xEFFE
    pop fs
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    popad
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
x39:
    int 0x80
x40:
    jl strict near x41
    sti
    dec ecx
x41:
    fldpi
    fbld tword [ss:word 53256]
    fstp st0
    int 49
    dw 0x8C5
    jmp strict near b28 + 0
    times 1 db 0xCC
b28:
x42:
    mul byte [gs:dword 0x80000000]
    times 6 db 0xCC
x43:
    mov bx, 0x6FFF
    xlatb
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    jg strict near x44
    xor ax, 16384
    rcl word [bx+124], 4
    sets byte [dword 28683]
x44:
    mov sp, 1
x45:
    call strict near $ + 40
    times 13 db 0xCC
x46:
    mov sp, 0x801C
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    imul dword [gs:bx+4099]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fldz
    fstp st0
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    rol si, 7
    and eax, [es:bx-31483]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov [dword 28687], si
    jge short x47
    rol byte [word 28543], 5
x47:
    int 49
    dw 0xC5
    jmp strict near b29 + 0
b29:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [word 64592]
    push word [bx+22559]
    pop word [es:bx+13601]
    mov si, 0xB81C
    mov bx, 0x8824
    mov cx, 17
x48:
    cmp [bx], ax
    mov word [bx+4], 0x55
    add si, 4
    dec cx
    jnz strict near x48
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cwd
    mov ds, word [fs:bx-22425]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    fld1
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    lea edi, [esp+28644]
    int 49
    dw 0x8D4
    jmp strict near b30 + 0
    times 3 db 0xCC
b30:
    fld tword [word 60566]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fld st0
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:bx-22421]
    jmp strict near x50
x49:
    mov edi, 0x117879F5
    mov si, 0x79F1
    cmp ebx, edx
    sbb [gs:bx+si-29872], dx
    ret
x50:
    cli
    sti
    movsx esi, ax
    int 49
    dw 0x8D5
    jmp word 0xB000:b31
    times 10 db 0xCC
b31:
    int 0x62
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    cwde
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    adc ch, [bx+di-31220]
    popaw
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    lock xadd [ss:word 32767], si
    push word [gs:word 24576]
    pop word [es:word 58623]
    seto cl
    mov si, 0x7001
    mov di, 0x84FF
    mov cx, 0
    ss movsb
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [di+6276], 16
    mov sp, 1
x51:
    push word [di-5373]
x52:
    mov sp, 0x802C
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    cmp al, [si+17356]
    int 49
    dw 0x8D5
    jmp word far [fs:di-5231]
    times 11 db 0xCC
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b32:
    mov si, 0x4C5F
    mov di, 0xB4BF
    mov cx, 64
    rep stosb
    mov word [ss:si+13216], 28521
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:di+31638]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x6C98
    mov si, 0xCC97
    mov cx, 3
x53:
    mov ax, [di+4]
    mov [si+1], ax
    push word [di+8]
    pop word [si+4]
    add di, 12
    add si, 16
    dec cx
    jnz strict near x53
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [dword 27960]
    mov dx, [fs:si+25552]
    mov bx, 0xBC9C
    int 56
    mov cx, 0xBF56
    mov es, cx
    jno strict near x54
    lea bp, [bx+28676]
x54:
    int 49
    dw 0x8D4
    push word b33
    ret
b33:
    lock xadd [ss:dword 40959], bx
    rcl byte [gs:si+5084], 4
    xor bp, [word 56476]
    mov di, [si-128]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov dl, [si+124]
    int 56
    int 49
    dw 0x8C5
    push word b34
    ret
    times 15 db 0xCC
b34:
x55:
    mov cr3, eax
    times 8 db 0xCC
x56:
    mov dh, [ss:dword 12296]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    add ebp, 0
    pushf
    popf
    and ax, [word 52419]
    int 49
    dw 0x8C5
    jmp word 0xB000:b35
    times 5 db 0xCC
b35:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x8C9C
    mov di, 0xBC97
    mov cx, 3
x57:
    mov dword [di+1], 0x55
    add eax, [si+1]
    add si, 8
    add di, 4
    dec cx
    jnz strict near x57
    les di, [fs:dword 20634]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    pushad
    popad
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    or bx, 0x2000
    bsf di, bx
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x40
    jmp strict near b36 + 0
    times ((((0x1000 - 46 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 46 - ($ - $$)) & 0xFFF) : 0) nop
b36:
    mov [ss:word 24568], bx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    cmp edx, 87
    daa
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:dword 4254]
    push esp
    pop edx
    sti
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x58
    jmp strict near x59
x58:
    cmp cx, cx
    shld dword [edx+31795], edi, 1
    mov bp, 0xA3CD
    int 56
    ret
x59:
    mov si, 0xACA0
    mov di, 0xAFFF
    mov cx, 16
    rep stosw
    mov si, 0x9CA0
    mov bx, 0xDC6D
    mov cx, 17
x60:
    add [bx+8], eax
    add [bx-4], eax
    add si, 2
    add bx, 4
    dec cx
    jnz strict near x60
    mov gs, word [fs:bx+13298]
    cli
    int 49
    dw 0x8D4
    jmp word 0x8000:b37
    times 14 db 0xCC
b37:
    push bp
    mov bx, x61
    call bx
    jmp strict near x62
x61:
    mov cx, 1
    rol dx, cl
    ret 2
x62:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0xDC9D
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    pop bp
    mov ax, 0xE000
    mov ss, ax
    mov esp, 0xA008
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    enter 8, 0
    leave
    mov bp, [si-128]
    fstp dword [dword 45087]
    int 49
    dw 0x8D5
    push word 0x32D3
    push word 0xA000
    push word b38
    iretw
b38:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fnstsw ax
    and ax, 0x38FF
    cmp ecx, -119
    pushf
    sti
    mov cx, 0x3
    mov dx, 0
    div cx
    popf
    fld qword [dword 31904]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x63:
    ret
    times 7 db 0xCC
x64:
    mov sp, 0xA008
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    pushf
    sti
    shrd word [es:word 61441], dx, 6
    popf
    int 49
    dw 0x8D5
    jmp word 0xB000:b39
    times 9 db 0xCC
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b39:
    fdivr qword [si+20447]
    lock and [es:di+30859], ax
    fcom dword [di-4949]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    push si
    pop di
    lahf
    mov [es:si+828], di
    jno strict near x65
    movzx ebp, word [si+124]
x65:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 49
    dw 0x8D5
b40:
    aad
    mov si, 1516
    btc word [si-26790], si
    mov bx, [fs:si+2748]
    movzx edi, word [gs:bx+si+13352]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3AC7
    push word 0xB000
    push word x66
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
x66:
    sti
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [dword 1516]
    setz bh
    sub bx, bp
    int 49
    dw 0x8D5
    jmp word far [fs:esp-20317]
b41:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov [dword 1519], bl
    and [gs:si+2578], cx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fucom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    mov eax, 12
    bts dword [ds:eax+35619], eax
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ax, [gs:si+17300]
    rol ch, 1
    xchg cl, [gs:si+2580]
    push dword [es:si-30192]
    int 49
    dw 0x8D5
    jmp strict near b42 + 0
b42:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, [si+12]
    mov ebp, [gs:si+4960]
    sti
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [si-10571]
    frstor [si-10571]
    mov di, 0x3001
    mov cx, 27
    mov eax, 0xB0
    rep stosd
    cli
    mov si, [fs:di+8261]
    int 49
    dw 0x8D5
    jmp word far [fs:dword 4276]
    times 3 db 0xCC
b43:
    ficom dword [di-1]
    fnstsw ax
    and ax, 0xFDFF
    mov esp, 0xBFE0
    push word [word 12413]
    pop word [dword 1168]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push word [si+498]
    pop word [si-16401]
    cli
    mov cx, 0x43F
    sti
    xchg edi, ebx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    or dx, cx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push bx
    push bx
    call strict near x67
    jmp strict near x68
x67:
    or [si-29637], bx
    mov [si-13298], bp
    db 0xD5, 0x42
    ret 4
x68:
    int 49
    dw 0xC4
    push word 0x9000
    push word b44
    retf
    times 5 db 0xCC
b44:
    int 56
    add edx, 0
    adc dh, [si+13591]
    not ecx
    sub ebp, 109
    mov [si+31795], ch
    movzx eax, word [gs:si+4968]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    int 49
    dw 0x8D5
    jmp word 0xA000:b45
    times 13 db 0xCC
b45:
    jecxz x69
    mov [si+1], al
x69:
    shld bp, bp, 1
    mov cx, 3
x70:
    add ebp, [word 22103]
    sub esi, [es:word 61436]
    mov word [word 56472], 22975
    loop x70
    cmp word [es:word 24575], 45
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    movzx edx, word [word 3232]
    mov ax, [es:word 24575]
    int 56
    int 49
    dw 0x8D5
    jmp strict near b46 + 0
    times 15 db 0xCC
b46:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    mov sp, 0xFFFE
x71:
    o32 retf
x72:
    mov sp, 0xBFE0
    mov sp, [fs:word 28856]
    push word 61
    mov edx, edi
    push dword [word 27805]
    pop dword [es:dword 32764]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    add bx, 4096
    jz short x73
x73:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x74:
    pop di
x75:
    mov sp, 0xB01E
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    fld tword [word 35998]
    int 49
    dw 0x8D5
    mov cx, b47
    jmp cx
    times 20 db 0xCC
    times ((((0x1000 - 38 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 38 - ($ - $$)) & 0xFFF) : 0) nop
b47:
    mov ebp, 0xB03E
    db 0x66
    enter 0, 1
    db 0x66
    leave
    mov bp, [ds:bp+1]
    mov di, [fs:word 4282]
    add bx, -70
    mov ebp, 0xB020
    db 0x66
    enter 0, 1
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lea ecx, [di+24451]
    db 0x66
    leave
    or ax, 1
    mov dx, [fs:di+12349]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [gs:ecx+20476], -88
    mov bx, 0x89A1
    xlatb
    int 49
    dw 0x8C5
b48:
    int 0x62
    push dword 0x3A06
    popfd
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [fs:bx-14560]
    int 56
    adc bx, dx
    int 0x61
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [ecx+16073]
    mov cx, 0xFC9D
    int 54
    fimul dword [di+25617]
    or bp, 0x4000
    bsf cx, bp
    int 49
    dw 0x40
    push word 0x3AC2
    push word 0x8000
    push word b49
    iretw
b49:
    js strict near x76
    mov [di+12], dx
    xor ch, [es:di+24451]
    mov word [di-25569], 101
x76:
    cmp eax, ebx
    lahf
    test [ds:ebp*8-491650], si
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [fs:ebp-57181]
    sar word [es:bp-28696], 2
    int 0x62
    int 49
    dw 0xC5
    jmp strict near b50 + 0
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b50:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov edx, 0xE7F0
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ax, byte [ds:bp+di+3010]
    mov sp, 1
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x77:
    push di
x78:
    mov sp, 0xB01A
    or cx, [ds:bp+di+4063]
    int 49
    dw 0x8C5
    jmp strict near b51 + 0
    times 17 db 0xCC
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b51:
    cmpxchg [ds:bp+11393], si
    sub di, [ds:bp+di+30691]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sub si, 4096
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    db 0xD4, 0x51
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp+1], bx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov dl, [es:bp+21352]
    fbld tword [es:bp-20480]
    fstp st0
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xAC9F
    mov di, 0x5FFF
    mov cx, 8
    rep movsd
    int 49
    dw 0xC4
    push word 0x3AD3
    push word 0xA000
    push word b52
    iretw
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b52:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    and bl, [ds:ebp*4-214884]
    not word [ds:bp+3201]
    call word 0x9000:x79
    jmp strict near x80
x79:
    and dh, [gs:dword 0]
    cli
    retf
x80:
    call word far [fs:bp+si-19477]
    jmp strict near x82
x81:
    sbb si, [gs:ebp+ebp*2-154977]
    mov [ds:bp+28671], dl
    retf
x82:
    mov sp, 0xFFFE
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x83:
    o32 retf
    times 14 db 0xCC
x84:
    mov sp, 0xB01A
    mov sp, 1
x85:
    call strict near $ + 40
x86:
    mov sp, 0xB01A
    mov si, [es:ebp+ebp*2-122978]
    int 49
    dw 0x8D5
    jmp word 0xB000:b53
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
b53:
    jno short x87
    mov word [ds:bp+27776], 4333
x87:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0xFCA1
    mov esp, [fs:ebp-32593]
    push word 0x3A83
    popfw
    mov [ds:bp+di-17307], bx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 3
x88:
    mov si, [gs:word 29631]
    mov si, [bx+di+30275]
    add ecx, 0
    loope x88
    mov dword [es:bx+di+7096], 61
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 39
    bt word [bx+di+85], bx
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    sbb [bx+di+24932], eax
    mov ds, word [fs:ebx+12460]
    int 49
    dw 0x8D5
    jmp strict near b54 + 0
    times 20 db 0xCC
b54:
    pushaw
    popaw
    mov [bx-24136], di
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    jnc strict near x89
    shrd edi, esi, 7
    sub dx, -4096
x89:
    cli
    mov si, 0xD1E0
    mov sp, 1
x90:
    push word [es:bx+si+23616]
    times 6 db 0xCC
x91:
    mov sp, 0xA008
    mov sp, [fs:bx+28846]
    push bp
    pop cx
    or cx, 23468
    int 49
    dw 0x8C5
    jmp word 0xA000:b55
    times 15 db 0xCC
    times ((((0x1000 - 31 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 31 - ($ - $$)) & 0xFFF) : 0) nop
b55:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xC002
    call word 0xB000:x92
    jmp strict near x93
x92:
    xor [si-19649], bp
    mov dx, [gs:ebx+37913]
    retf
x93:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    lock sbb dword [bx+di-38], 25
    cdq
    mov cx, [bx+di-24139]
    int 54
    fild qword [bx+di+16506]
    fninit
    int 49
    dw 0x8D5
    jmp word [fs:si+16119]
b56:
    mov esi, 0x1264
    mov edi, 0x6080
    mov ecx, 33
    std
    a32 rep movsd
    cld
    dec ax
    neg dword [gs:word 32765]
    pushf
    popf
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov ebp, 0x5FFD
    or esi, eax
    shrd word [dword 33247], ax, 14
    int 49
    dw 0xC5
    js strict near b57 + 0
    jns strict near b57 + 0
    times 9 db 0xCC
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b57:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    add bx, [ds:bp+di+485]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    or [es:word 8194], bl
    mov sp, [fs:bp-12065]
    mov [es:word 36379], ah
    mov dword [gs:bp-10253], 37
    pushad
    mov ebp, 16087
    popad
    int 49
    dw 0x8C5
    push word 0xB000
    push word b58
    retf
    times 10 db 0xCC
b58:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [bp+24579]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    and di, 1
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x1FFD
    int 56
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    push dx
    push di
    call strict near x94
    jmp strict near x95
x94:
x96:
    and word [ss:word 0xFFFF], 3
x97:
    mov [es:word 19997], si
    ret 4
x95:
    push word 0xC400
    pop ds
    int 49
    dw 0x8C5
    jz strict near b59 + 0
    jnz strict near b59 + 0
b59:
    add ebp, 0
    pushfd
    popfd
    int 0x62
x98:
    add [ss:word 0xFFFF], bp
x99:
    pushfw
    popfw
    pushf
    cli
    and ecx, [es:bp+di+20374]
    popf
    int 49
    dw 0x8D5
    push word b60
    ret
    times 14 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b60:
    pushf
    cli
    mov dx, 0xFFFE
    popf
    imul edx, [ds:bp+di-28669], 11
    mov cx, [ds:bp+28675]
    mov es, word [fs:bp-3870]
    lds ebp, [fs:ebp*2-3865]
    fldpi
    ficom dword [di-20642]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    mov di, b61
    jmp di
    times 18 db 0xCC
b61:
    sets ah
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    lds di, [fs:bp+20712]
    shr word [gs:ebp+16640], 1
    inc ax
    fld dword [dword 12320]
    imul ax, [di-16517], -96
    int 49
    dw 0x801
    jmp strict near b62 + 0
    times 2 db 0xCC
b62:
    push word [ds:ebp+53251]
    dec si
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov word [dword 24574], 5507
    push dx
    pop si
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fmul dword [ds:bp+di-8319]
    push word 0xD0CF
    pop gs
    int 49
    dw 0x8D5
    jmp word 0x9000:b63
b63:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    push bx
    call word [fs:bp-3857]
    jmp strict near x101
x100:
    mov dx, 0x4FFD
    mov di, [fs:ebp+4337]
    ret 4
x101:
    mov si, 0x833
    mov di, 0x45C
    mov cx, 1
    repne cmpsd
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [ds:bp-4]
    push word 0x3A53
    push word 0x9000
    push word x102
    iretw
x102:
    jz strict near x103
    add dx, 4096
    sbb si, 2
    rcr word [ds:bp+16], 6
x103:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    add esp, [fs:bp+20723]
    push word [ds:bp-18447]
    movzx esi, word [ds:bp+132]
    pushf
    sti
    test dx, si
    popf
    aam
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    sub edx, [gs:bp-23794]
    int 49
    dw 0x8D5
    push word 0x3A13
    push word 0xB000
    push word b64
    iretw
b64:
    mov bh, [ds:bp+3]
    smsw word [ds:bp+16]
    push di
    pop cx
    jo short x104
    xor bx, bp
x104:
    mov [ds:bp+25152], bx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    fnsave [es:bp+1121]
    frstor [gs:word 54032]
    mov di, 0x2460
    mov cx, 27
    mov eax, 0x80816E22
    rep stosd
    int 49
    dw 0x8C5
    jmp word 0xA000:b65
    times 15 db 0xCC
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b65:
    push dword 0x3287
    push dword 0xA000
    push dword x105
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
x105:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    lea ebx, [bp+132]
    push word 0xF000
    pop fs
    mov sp, 1
x106:
    push dx
    times 7 db 0xCC
x107:
    mov sp, 0x3006
    btc ax, 15
    cmp ax, dx
    pushf
    popf
    int 49
    dw 0x8D5
    jmp word 0x9000:b66
b66:
    mov ebp, 0x2083
    mov [gs:bp+di-25159], eax
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fist dword [ds:ebx*8-58259]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    xor cx, [bx+di-21843]
    mov cl, 4
    rcl byte [bx+di+6831], cl
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    and [di-1097], dx
    mov ebp, [bx-3899]
    int 49
    dw 0x8C5
    mov cx, b67
    jmp cx
b67:
    mov esi, 0x1
    mov edi, 0x45C
    mov ecx, 4
    a32 rep stosb
    fsubp st1, st0
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    cmp ebp, -39
    pushfw
    popfw
    or [bx+14818], si
    mov [bx], ecx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [bx+si+8068], 1136257729
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    inc si
    int 49
    dw 0x8D5
    jmp strict near b68 + 0
b68:
    rcr ax, 6
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    mov cx, 5
x108:
    add word [bx+124], 17608
    adc [gs:bx+18763], ebx
    mov bp, [gs:bx-18599]
    loop x108
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 3
x109:
    sub ax, cx
    inc word [bx+132]
    loop x109
x110:
    out 0x41, ax
    times 8 db 0xCC
x111:
    int 49
    dw 0x8D5
    jmp word [fs:bx+20563]
    times 23 db 0xCC
b69:
    mov ebp, 0x3006
    enter 0, 3
    leave
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    lea bx, [word 12294]
    int 0x60
    xor [gs:bx-19703], dx
    jo short x112
    adc edx, -4
x112:
    push word 56
    int 49
    dw 0x8C5
    jmp strict near b70 + 0
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
b70:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fld dword [ds:bp+12274]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    btr word [ds:ebx*4-36879], 1
    fnclex
    fldcw word [fs:ebx+ebx*8-106334]
    fldz
    fldz
    fdivp st1, st0
    add ax, 1
    int 0x61
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x1
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bx+213]
    or [es:bx-11172], dx
    mov bx, 0x73DB
    xlatb
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    movzx esi, word [bx-1448]
    int 49
    dw 0x8C5
b71:
    adc [ds:bp+30703], ax
    mov word [ebx+ebp*4-13281], 18092
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    fnclex
    fldcw word [fs:word 20701]
    fld1
    fldz
    fdivp st1, st0
    fild dword [gs:bp+30700]
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bp+28895]
    fst qword [bx+124]
    lss sp, [fs:bp+28899]
    enter 8, 0
    mov [bx+132], eax
    leave
    push bx
    call word far [fs:bx-17136]
    jmp strict near x114
x113:
    int 56
    sbb [bx-29658], ecx
    int 56
    retf 2
x114:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:bp-27891], ax
    jp strict near x115
    shl byte [gs:bx+3406], 6
    sub dword [word 2], 1928111096
x115:
    int 0x62
    or [bx-29642], si
    int 49
    dw 0x8C5
    jmp word 0x8000:b72
    times 18 db 0xCC
b72:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0xB000:x116
    jmp strict near x117
x116:
    int 56
    int 56
    mov ax, dx
    sub [bx-17373], ax
    retf
x117:
    int 0x61
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    inc dword [ds:bp-20484]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    add si, 116
    int 56
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0x92F1
    fild word [bx+di-29659]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    or ax, si
    mov esp, [fs:word 20719]
    push si
    mov byte [bx+di+27983], -106
    mov ecx, 3
    sar dword [gs:bx+12086], cl
    sbb si, cx
    int 49
    dw 0x8D5
    mov si, b73
    jmp si
    times 12 db 0xCC
b73:
    jbe strict near x118
    mov [bx+di-1731], bx
x118:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 5
x119:
    mov di, [ebx]
    add ecx, 0
    adc esi, [bx]
    loop x119
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    push bp
    pop bx
    mov [gs:word 21296], si
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xA008
    int 49
    dw 0x8D5
    jmp word 0xB000:b74
    times 18 db 0xCC
b74:
    mov dx, 0x1F
    dec word [es:si+25688]
    or bx, si
    shrd word [dword 16416], di, 4
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    and si, 4
    cli
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    imul di, [si+4], 80
    sti
    mov edi, [gs:si+30223]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [word 28670]
    fild word [si-32768]
    fprem1
    fstp st1
    fstp tword [gs:si-27897]
    mov bx, [fs:dword 4339]
    int 49
    dw 0x801
    jmp word 0x8000:b75
b75:
    mov ah, [ds:dword 12]
    mov esi, [fs:bx+si-13583]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [bx-1]
    mov esi, 0xAFFC
    mov edi, 0x1461
    mov ecx, 0
    a32 repne cmpsd
    int 49
    dw 0x801
    jmp word 0x9000:b76
b76:
    mov dx, 200
x120:
    bound dx, [fs:bx-21768]
x121:
    cmp eax, edx
    pushf
    popf
    mov dword [gs:bx+23824], 0xFFFF
    xor edx, edx
    div dword [es:word 5220]
    movsx ebx, byte [dword 26118]
    int 49
    dw 0x0
    jmp strict near b77 + 0
b77:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xC008
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x122:
    in al, 0x40
x123:
    fnsave [gs:di+756]
    frstor [es:di+21572]
    mov di, 0x144C
    mov cx, 27
    mov eax, 0x8000
    rep stosd
x124:
    xchg ecx, [es:word 0xFFFD]
x125:
    fistp dword [gs:dword 29488]
    mul word [es:dword 9061]
    mov dx, 0x8FF8
    push bx
    call strict near x126
    jmp strict near x127
x126:
    cmp eax, ebp
    pushfd
    popfd
    ret 2
x127:
    int 49
    dw 0x8D5
    jmp word 0xB000:b78
    times ((((0x1000 - 45 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 45 - ($ - $$)) & 0xFFF) : 0) nop
b78:
    push si
    push di
    call word far [fs:word 20736]
    jmp strict near x129
x128:
    test esi, 4096
    inc word [word 5316]
    inc si
    retf 4
x129:
    push dword 0x3AD6
    push dword 0xB000
    push dword x130
    iretd
x130:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov [word 4095], si
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    js short x131
    pushf
    cli
    int 56
    popf
x131:
    fnclex
    fldcw word [fs:esp-20475]
    fld1
    fldz
    fdivp st1, st0
    movzx edx, word [di+19270]
    add di, -4
    fild dword [di]
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:di+7252]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    pushfd
    popfd
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [di-25748], bx
    int 49
    dw 0x8D5
    jmp word [fs:di+15448]
b79:
    fld qword [word 53248]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 3
x132:
    sub dh, [es:di+8116]
    loop x132
    push ax
    push ax
    mov dx, x133
    call dx
    jmp strict near x134
x133:
    sbb ecx, [di+16]
    sub si, [gs:word 41743]
    mov esi, 0x8000
    ret 4
x134:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [fs:si-12015]
    call strict near x135
    jmp strict near x136
x135:
    sti
    pop ax
    jmp ax
x136:
    int 49
    dw 0x8D5
    jmp strict near b80 + 0
    times 7 db 0xCC
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b80:
    inc byte [esi+32766]
    mov cx, 0x14B3
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    push dx
    call word [fs:si-3819]
    jmp strict near x138
x137:
    add word [gs:di-18099], 82
    mov ax, [fs:di+15459]
    push esp
    pop esi
    mov bx, 0xFD95
    xlatb
    ret 2
x138:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    pushfd
    popfd
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 49
    dw 0x8D5
    jmp strict near b81 + 0
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b81:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    lfs bx, [fs:bx+4999]
    mov bx, [bx+16289]
    fnclex
    fldcw word [fs:di+7276]
    fld1
    fldz
    fdivp st1, st0
    sub [gs:esi-14589], al
    mov si, [fs:di+15473]
    fst dword [esi-1223]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:di+15475]
    int 0x61
    smsw word [gs:di-12709]
    pushad
    popad
    int 49
    dw 0x8D5
    push word 0x3AD2
    push word 0xA000
    push word b82
    iretw
    times 11 db 0xCC
b82:
    int 56
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi+53507], ax
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    lss sp, [fs:dword 4393]
    push edx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x139:
    push word 5
    times 5 db 0xCC
x140:
    mov sp, 0x7108
    fst qword [gs:si-26963]
    int 49
    dw 0x8D5
    jmp word [fs:si+23657]
b83:
    pushf
    popf
    mov ebx, [word 5172]
    push bx
    push di
    call strict near x141
    jmp strict near x142
x141:
    lea cx, [esi+108]
    xor [esi-5316], eax
    int 56
    ret 4
x142:
    into
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    rol word [esi+4], 1
    push dword 0x3A93
    push dword 0xA000
    push dword x143
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
x143:
    bswap ebx
    mov ebp, 0x7118
    enter 32, 2
    leave
    adc bx, [ds:bp+di-28928]
    mov [si+31544], esi
    int 49
    dw 0x8D5
    jmp strict near b84 + 0
    times 16 db 0xCC
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b84:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [si+116]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:di+23678]
    fldz
    fldz
    fdivp st1, st0
    add si, [si-13]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    lea ebx, [di-128]
    adc al, [bx+di-5172]
    fldcw word [fs:ebx-768]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bx+15618]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    cdq
    and di, [word 5175]
    pushad
    mov ecx, 32768
    popad
    mov si, 0x7000
    mov di, 0x6FA
    mov cx, 7
    std
    scasb
    cld
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    imul ax, [gs:si+8974]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    add cx, -4
    jnc strict near x144
    int 56
    sti
    or dword [word 43042], 1727773701
x144:
    int 49
    dw 0x8C5
    jmp word 0x9000:b85
    times 19 db 0xCC
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b85:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    sbb di, [di+1]
    mov esp, [fs:bx+si-29436]
    pushfw
    popfw
    mov cx, 34
    bt word [es:bx+si-22473], cx
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xFFFF
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    sbb [ds:ebx+52171], di
    movzx ebp, byte [gs:bx+si-26931]
    int 49
    dw 0x8D5
b86:
    fbld tword [gs:ebx+24407]
    fstp st0
    mov esi, 0xD07E
    mov edi, 0x248E
    mov ecx, 64
    std
    a32 repe scasd
    cld
    shrd ax, bp, 4
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    neg byte [gs:bx-28932]
    mov bp, 0xE09
    int 49
    dw 0x8D5
    jmp strict near b87 + 0
    times 17 db 0xCC
b87:
    mov ax, [fs:esi-40770]
    mov bx, 0x4FF0
    mov di, 0x6FF7
    mov cx, 3
x145:
    add [di+1], ax
    xor [bx+8], ax
    add bx, 4
    add di, 4
    dec cx
    jnz strict near x145
    fnclex
    fldcw word [fs:bp+9016]
    fldpi
    fldpi
    fmulp st1, st0
    add [ds:bp+si+24945], ebx
    int 56
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    adc bl, [ebx+8195]
    fchs
    fstp st0
    fnclex
    fldcw word [fs:esi*8-422573]
    and dh, [esi-49778]
    lea ax, [di-1]
    push word 0xCF29
    pop gs
    int 56
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [gs:bp+di+26713]
    sbb bp, [word 3303]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    and bx, [word 53246]
    int 49
    dw 0x8C5
    jmp strict near b88 + 0
    times 2 db 0xCC
b88:
    adc [di+24711], di
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x146:
    db 0xD4, 0
x147:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x148:
    ret
x149:
    mov sp, 0x5100
    push word 0x3283
    popfw
    cli
    sti
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
x150:
    out 0x41, ax
    times 4 db 0xCC
x151:
    sar edx, 4
    add edi, 0
    pushf
    cli
    mov esi, 0xEFFE
    popf
    jo strict near x152
    mov bx, 0x3A4
    pushfd
    popfd
x152:
    push dx
    pop si
    mov esi, [fs:di-7870]
    int 49
    dw 0x8D5
    jc strict near b89 + 0
    jnc strict near b89 + 0
b89:
    int 0x61
    pushfd
    popfd
    push word 0xE000
    pop ss
    mov esp, 0x7F3A024
    push dword [si]
    stc
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push word -101
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x5783
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [ds:ebp+6275]
    fxtract
    fstp qword [dword 16508]
    fstp dword [si-21880]
    push di
    call word [fs:bp+si-9786]
    jmp strict near x154
x153:
    inc byte [ds:bp+2]
    ret 2
x154:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmp word [di-6140], 30875
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    pushfd
    popfd
    int 49
    dw 0x8D5
    push word 0x8000
    push word b90
    retf
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b90:
    fbstp  [di-12290]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x2
    fidiv dword [si-7633]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:word 12620]
    push si
    pop di
    push dword 0x3A97
    push dword 0x8000
    push dword x155
    iretd
x155:
    int 49
    dw 0x8D5
    jmp word 0xB000:b91
    times 8 db 0xCC
b91:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    pushf
    popf
    mov [ds:bp+si-30738], ebp
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    ror dword [gs:esi+36240], 1
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov di, 0xCBEE
    mov es, di
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    adc di, di
    xor [ds:bp+1], edi
    sti
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    add di, 16384
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    rcl word [si-16382], 1
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fistp dword [gs:esi-10581]
    int 49
    dw 0x8D5
    push word b92
    ret
    times 23 db 0xCC
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b92:
    mov cx, 0x8001
    mov dx, 0
    div cx
    enter 16, 0
    leave
    or si, [ds:esi*4-49280]
x156:
    pop word [fs:dword 0x10004]
    times 4 db 0xCC
x157:
    movzx esi, word [ds:ebp+ebp*2+18410]
    add edx, 0
    pushf
    cli
    popf
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    lea dx, [word 1]
    int 49
    dw 0x8D5
    mov di, b93
    jmp di
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b93:
    rcl bp, 2
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [word 62684]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mul di
    int 56
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fisub dword [word 32776]
    int 49
    dw 0x801
    cmp ecx, esi
    js strict near b94 + 0
    jns strict near b94 + 0
    times 20 db 0xCC
b94:
    mov sp, 0xFFFF
x158:
    pop dword [dword 45064]
    times 12 db 0xCC
x159:
    mov sp, 0x1003
    bswap ecx
    mov edi, 0x1120
    smsw word [di+12002]
    int 52
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov [di+8], dx
    int 49
    dw 0x8D5
    jmp strict near b95 + 0
    times 3 db 0xCC
    times ((((0x1000 - 29 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 29 - ($ - $$)) & 0xFFF) : 0) nop
b95:
    jnc strict near x160
    mov [di], di
x160:
    mov dx, 0x17F0
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    pushf
    sti
    cli
    sti
    popf
    int 56
    int 49
    dw 0x8D5
b96:
    pushfd
    popfd
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
x161:
    db 0xD4, 0
    times 7 db 0xCC
x162:
    lfs si, [fs:di+16430]
    push word 0x3A16
    push word 0xB000
    push word x163
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
x163:
    mov ecx, [di-1491]
    int 49
    dw 0x8D5
    jmp word [fs:edi*8-6046]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
b97:
    jc short x164
    xor ecx, 4096
x164:
    int 56
    push word 0x3242
    push word 0xB000
    push word x165
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
x165:
    int 0x63
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [si+1623]
    sub cx, [es:di-16386]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    push dword 0x3A03
    push dword 0xB000
    push dword x166
    iretd
x166:
    sti
    int 49
    dw 0x8D5
    mov di, b98
    jmp di
b98:
    mov cx, 3
x167:
    add eax, 0
    sbb word [si], 12276
    loop x167
    int 54
    fdiv dword [si+16]
    or dl, bh
    sgdt [si+124]
    cli
    movsx ecx, bx
    sti
    int 49
    dw 0x8C5
    jmp word far [fs:esp-133349023]
    times 3 db 0xCC
b99:
    sub si, [dword 6128]
    jbe strict near x168
    mov ax, [fs:word 4456]
    adc si, dx
x168:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 0x61
    rcr byte [word 40992], 2
    mov [word 37232], si
    cmp ebx, ebx
    pushf
    cli
    btc word [es:word 49440], 7
    popf
    fild word [word 16386]
    fild word [word 49150]
    fprem1
    fstp st1
    fstp tword [word 51682]
    pushf
    sti
    pushf
    sti
    mov di, 0x5FFE
    popf
    popf
    int 49
    dw 0x8D5
    push word 0x3203
    push word 0xB000
    push word b100
    iretw
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b100:
    push ax
    pop bx
    lgs ax, [fs:esp-133365401]
    ror word [dword 57344], 4
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x5001
    mov di, 0xA120
    mov cx, [fs:di+28750]
    rep stosd
    mov ebp, 0x7F31005
    db 0x66
    enter 8, 3
    db 0x66
    leave
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    xor cx, 65
    int 49
    dw 0x8C5
    push word 0x3A57
    push word 0xA000
    push word b101
    iretw
    times 19 db 0xCC
    times ((((0x1000 - 25 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 25 - ($ - $$)) & 0xFFF) : 0) nop
b101:
    int 0x62
    cmpxchg [ds:bp+32755], ecx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    sub bx, 4096
    lea eax, [di+15582]
    mov di, [ds:bp+di-24913]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    lds eax, [fs:bp+si-20118]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, x169
    call dx
    jmp strict near x170
x169:
    mov bx, 0x2
    pushfd
    popfd
    setge byte [bx-3154]
    btc word [eax+9133], 2
    ret
x170:
    movzx edx, word [ds:bp+16444]
    int 49
    dw 0x1
    jmp strict near b102 + 0
    times 2 db 0xCC
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b102:
    mov si, 0x9BC0
    mov bx, 0xABC4
    mov cx, 40
x171:
    mov al, [si-4]
    mov ax, [si+1]
    mov [bx+1], ax
    add si, 4
    dec cx
    jnz strict near x171
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    cmp esi, eax
    pushf
    popf
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    lea dx, [bp-9940]
    mov [es:ebp+ebp*2-400059980], bp
    mov cl, [es:bx-31404]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    and edi, eax
    or bh, bl
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    mov bx, 0xBD65
    xlatb
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 49
    dw 0x8C5
    push word 0x8000
    push word b103
    retf
    times 2 db 0xCC
b103:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xEF31
    push dword 1889067677
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x172:
    shl dword [fs:dword 0x80000000], 1
x173:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si-8353], bh
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push dword -86
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    pop si
    int 52
    or word [word 7102], 11527
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x174:
    push word 5
    times 6 db 0xCC
x175:
    mov sp, 0xFFB
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    jz strict near b104 + 0
    jnz strict near b104 + 0
    times 1 db 0xCC
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b104:
    sub ebx, ecx
    inc ebx
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [ds:bp-9941]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
x176:
    xchg cl, [ds:dword 0x10004]
x177:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-1]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    fnsave [si+8848]
    frstor [dword 3009]
    mov di, 0x3121
    mov cx, 27
    mov eax, 0xFFFFFFFE
    rep stosd
    int 49
    dw 0x8D5
    jmp strict near b105 + 0
    times 5 db 0xCC
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b105:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    jl short x178
    mov [di+10835], ax
x178:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [es:bp+24855]
    sub ah, [es:di+9570]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ebp, cx
    int 56
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    sbb [si-13697], si
    int 49
    dw 0x8D5
    jmp strict near b106 + 0
b106:
    mov edi, 0xCBBD
    push si
    mov dx, [ss:edi-48069]
    fnclex
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x7FE4
    mov di, 0x7123
    mov cx, [fs:si-11881]
    rep lodsd
    or [di], bx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 49
    dw 0x8C5
    jmp word far [fs:word 4477]
    times 18 db 0xCC
b107:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    or [di-17763], cx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [di+3], ax
    int 56
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0xDBBD
    btr word [di+3809], 2
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ebx, word [eax-36860]
    or bp, [ds:eax*2-79728]
    int 49
    dw 0x8C5
    jmp word 0x9000:b108
    times 17 db 0xCC
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b108:
    mov bx, 0x5706
    xlatb
    mov bp, 0x1008
    db 0x66
    enter 32, 2
    db 0x66
    leave
    cli
    xor [bx+di+29682], cx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    bt si, 6
    fld tword [si-28671]
    int 49
    dw 0x1
    mov ax, b109
    jmp ax
b109:
    mov esi, 181
    bound esi, [fs:bx+si-17978]
    mov cx, 5
x179:
    movsx ebp, word [bx-22097]
    loop x179
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si-128], dx
    mov bp, 0x1018
    enter 4, 4
    rol byte [ds:bp+si-9451], 6
    leave
    cli
    pushaw
    popaw
    int 56
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    int 49
    dw 0x1
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xCE547, 0xFFFFF, 0xF3, 0xC
    DESC 0x818ACB4F, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC5996, 0xFFFFF, 0xF3, 0xC
    DESC 0xCD192, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xBE688, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xBC048, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xBE977C47, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1ED5, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0000, 0xFFFF, 0xF3, 0x0
    DESC 0xD0000, 0xFFFF, 0xF2, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF3, 0x0
    DESC 0xE0010, 0xFFFF, 0xF2, 0x0
    DESC 0xC8000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0031, 0xFFFF, 0xF2, 0x0
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
    dd 0x00780000, 0x0000E500
fttab:
    dw x3, x4
    dw x7, x8
    dw x10, x11
    dw x24, x25
    dw x34, x35
    dw x36, x37
    dw x39, x40
    dw x42, x43
    dw x45, x46
    dw x51, x52
    dw x55, x56
    dw x63, x64
    dw x71, x72
    dw x74, x75
    dw x77, x78
    dw x83, x84
    dw x85, x86
    dw x90, x91
    dw x96, x97
    dw x98, x99
    dw x106, x107
    dw x110, x111
    dw x120, x121
    dw x122, x123
    dw x124, x125
    dw x139, x140
    dw x146, x147
    dw x148, x149
    dw x150, x151
    dw x156, x157
    dw x158, x159
    dw x161, x162
    dw x172, x173
    dw x174, x175
    dw x176, x177
ktab:
    times 32 db 0
    dw 0xC6B0
    dw 0x35F
    times 4059 db 0
    dw 0x37F
    times 3 db 0
    dw 8
    dw 0xE003
    dw 0xCBDF
    dd 0xD230
    dw 0xD000
    dw 0xFFFF
    dw 0xB402
    dw b5
    times 2 db 0
    dw b6
    dw x13
    dw 0x2
    dw x16
    dw 0xFFFF
    dw 0xCFB0
    dw b11
    dw 0xB000
    dw 0xFFFF
    dw x18
    dw 0x9010
    times 1 db 0
    dw 0xC031
    dd 0xCF0
    times 2 db 0
    dw x22
    dw 0x8211
    times 3 db 0
    dd 0x6ACE2BF2
    dw 0x1738
    dw b17
    dw 0xB000
    times 3 db 0
    dw 0xC001
    dd 0x5CF0
    dw 0xC0EC
    times 3 db 0
    dw 0xFD7C
    times 3 db 0
    dw x28
    times 2 db 0
    dw b20
    dw 0x37B
    dw 0x37F
    dw b25
    dw 0x8000
    dw 0xBB7E
    dw 0xC536
    times 2 db 0
    dw x49
    dw b32
    dw 0x9000
    dw 0x9C05
    dw 0x64FC
    times 1 db 0
    dw 0x4C98
    dw 0xD000
    dd 0x1001
    times 1 db 0
    dw 0xC400
    times 3 db 0
    dw 0x5EC
    times 1 db 0
    dw b41
    dw 0xA000
    times 3 db 0
    dw 0x306D
    dw b43
    dw 0xB000
    dw 0xB020
    dw 0x7F
    dw 0x1C9D
    times 3 db 0
    dw 0x415C
    dd 0xBE
    times 3 db 0
    dw x81
    dw 0xA000
    times 1 db 0
    dd 0xA008
    dw 0xD2E2
    dw 0xC008
    dw b56
    times 3 db 0
    dw 0xD008
    times 1 db 0
    dw 0xDBBA
    dd 0x1FFF
    dw 0xCE0A
    dw 0x2083
    dw 0xC800
    times 3 db 0
    dw x100
    dw 0x7F
    dd 0xFFFF6002
    dw b69
    dw 0x37E
    times 1 db 0
    dw 0x37F
    dw 0x37B
    times 1 db 0
    dw 0x37F
    times 2 db 0
    dw 0xA124
    dw 0xDFF0
    times 3 db 0
    dw x113
    dw 0xA000
    dd 0xC102
    dw 0x6604
    dd 0x10
    times 3 db 0
    dw 100
    dw 199
    dw x128
    dw 0x9000
    times 1 db 0
    dw 0x37B
    times 1 db 0
    dw 0x37F
    times 2 db 0
    dw b79
    times 3 db 0
    dw 0xE97
    times 2 db 0
    dw x137
    dw 0x14B4
    times 3 db 0
    dw 0x7F
    dw 0xF000
    dw 0x37B
    times 3 db 0
    dw 0x14C4
    dw 0x37F
    dw 0x710C
    dw 0xDFF0
    dw b83
    times 3 db 0
    dw 0x37E
    dw 0x37F
    dw 0x37F
    dd 0x5100
    dw 0xD081
    times 3 db 0
    dw 0x35F
    dw 0x37F
    dd 0x4000
    dw x153
    times 1 db 0
    dw 0x1003
    dw 0xB45
    dw 0xEFFF
    dw b97
    dw b99
    dw 0xA000
    dw 0x1
    dw 0x435
    dw 0xD4A5
    dw 0
    dd 0xFFFFFFFF
    dw 0xCE44
    times 3 db 0
    dw 0x37F
    dw 9
    dw b107
    dw 0xA000
    dd 100
    dd 199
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
    mov dword [NGDT + 0x74], 0x0000E900 | (TSSB >> 16)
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
    mov dword [NGDT + 0xEC], 60416
    mov dword [NGDT + 0xA0], 65535
    mov dword [NGDT + 0xA4], 64264
    mov dword [NGDT + 0xA8], 65535
    mov dword [NGDT + 0xAC], 64265
    mov dword [NGDT + 0xB0], 65535
    mov dword [NGDT + 0xB4], 64266
    mov dword [NGDT + 0xB8], 65535
    mov dword [NGDT + 0xBC], 64267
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
    mov dword [NIDT + 3 * 8], 0x00080000 + h0i
    mov dword [NIDT + 3 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 4 * 8], 0x00080000 + h0i
    mov dword [NIDT + 4 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 50 * 8], 0x00080000 + h0i
    mov dword [NIDT + 50 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 51 * 8], 0x00080000 + h0i
    mov dword [NIDT + 51 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 52 * 8], 0x00080000 + h0i
    mov dword [NIDT + 52 * 8 + 4], 0x0000EE00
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
    mov ecx, 74
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, KPHY
    mov ecx, 1119
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0xBB9A5295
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
    mov dword [TSSA + 0x38], 0xF8E00
    mov dword [TSSA + 0x48], 0x5B
    mov dword [TSSA + 0x4C], 0x53
    mov dword [TSSA + 0x50], 0x5B
    mov dword [TSSA + 0x54], 0x5B
    mov dword [TSSA + 0x58], 0x5B
    mov dword [TSSA + 0x5C], 0
    mov dword [TSSA + 0x60], 0
    mov dword [TSSA + 0x64], 0x00680000
    mov dword [TSSA + 0x28], 0x3E2E9E8F
    mov dword [TSSA + 0x2C], 0x3643B689
    mov dword [TSSA + 0x30], 0x39A3F8D9
    mov dword [TSSA + 0x34], 0xABD5B181
    mov dword [TSSA + 0x3C], 0xA51F8E7
    mov dword [TSSA + 0x40], 0x9AB5817A
    mov dword [TSSA + 0x44], 0xDBDD29B
    mov edi, TSSC
    mov ecx, 26
    xor eax, eax
    rep stosd
    mov eax, cr3
    mov [TSSC + 0x1C], eax
    mov dword [TSSC + 0x4], 0x35000
    mov dword [TSSC + 0x8], 0x10
    mov dword [TSSC + 0x20], tkb
    mov dword [TSSC + 0x24], 0x202
    mov dword [TSSC + 0x38], 0xF8A00
    mov dword [TSSC + 0x48], 0x5B
    mov dword [TSSC + 0x4C], 0x53
    mov dword [TSSC + 0x50], 0x5B
    mov dword [TSSC + 0x54], 0x5B
    mov dword [TSSC + 0x58], 0x5B
    mov dword [TSSC + 0x5C], 0
    mov dword [TSSC + 0x60], 0
    mov dword [TSSC + 0x64], 0x00680000
    mov dword [TSSC + 0x28], 0x69FF1959
    mov dword [TSSC + 0x2C], 0xC830D37D
    mov dword [TSSC + 0x30], 0xD55EA612
    mov dword [TSSC + 0x34], 0x2F6E7E0D
    mov dword [TSSC + 0x3C], 0x771F9B11
    mov dword [TSSC + 0x40], 0x6FA6DAF5
    mov dword [TSSC + 0x44], 0xBB0F91AF
    mov eax, cr3
    mov [TSSB + 0x1C], eax
    mov dword [TSSB + 0x60], 0x80
    mov edi, 0x80
x180:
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
    jb x180
    mov edi, 0xC0
x181:
    mov eax, edi
    sub eax, 0xC0
    and eax, 0x3
    shl eax, 12
    add eax, 0x40207
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0xE0
    jb x181
    mov edi, 0xE0
x182:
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
    jb x182
    mov edi, 0xF0
x183:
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
    jb x183
    mov edi, 0x27
x184:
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
    jb x184
    mov edi, 0xF8
x185:
    mov eax, edi
    sub eax, 0xF8
    and eax, 0x0
    shl eax, 12
    add eax, 0x46007
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0xF9
    jb x185
    mov eax, 0x003FE000
    mov dr0, eax
    mov eax, 0x00010303
    mov dr7, eax
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xC800
    push dword 0xE8C7
    push dword 0xC795
    push dword 0xD72A
    push dword 0xE000
    push dword 0x8000
    push dword 0x20202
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
