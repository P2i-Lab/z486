; p2i_rpg16: random virtual-8086 code whose pages keep vanishing, with task switches, 16 of 21: every block's registers, flags and memory. The words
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 140, 110 blocks, at most 12 pages there
VHCS  equ 0x8000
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
NFT   equ 94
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
BITS 32
tka:
    add [ds:dword 0xF8119], ecx
    rol edx, 10
    add ecx, [ds:dword 0xC8AD3]
    bswap ebx
    add [ds:dword 0xF8172], ebp
    sub edx, [ds:dword 0xF8214]
    push dword [ds:dword 0xF808A]
    add ebp, [esp]
    pop dword [ds:dword 0xF808A]
    fild dword [ds:dword 0xF808A]
    fistp dword [ds:dword 0xF82D0]
    int 58
    iretd
    add edx, [ds:dword 0xF82E6]
    push dword [ds:dword 0xF8394]
    add eax, [esp]
    pop dword [ds:dword 0xF8394]
    movzx esi, word [ds:dword 0xF80DD]
    not esi
    sub edi, [ds:dword 0xF83BA]
    movzx ebp, word [ds:dword 0xF82AE]
    not ebp
    fild dword [ds:dword 0xF82AE]
    fistp dword [ds:dword 0xF83AE]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    push dword [ds:dword 0xF81BA]
    add edi, [esp]
    pop dword [ds:dword 0xF81BA]
    lea edi, [edi+ebp*2+3929]
    lea ecx, [ecx+ebp*2+1065]
    add ebx, [ds:dword 0xF833C]
    push dword [ds:dword 0xF833A]
    add edi, [esp]
    pop dword [ds:dword 0xF833A]
    sub ebp, [ds:dword 0xF8157]
    bswap ebp
    add [ds:dword 0xF8017], eax
    xadd [ds:dword 0xF8378], ecx
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    push dword tka + 0x10000
    ret
tkb:
    xadd [ds:dword 0xF8350], edi
    add edi, [ds:dword 0xC28AD]
    push eax
    pop edx
    imul ecx, [ds:dword 0xF83C1]
    imul ebp, [ds:dword 0xF80C7]
    movzx eax, word [ds:dword 0xF80F8]
    not eax
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x84850F47
    lea ebx, [ebx+ecx*2+3797]
    sub edi, [ds:dword 0xF82CA]
    rol esi, 15
    add edi, [ds:dword 0xD3A67]
    rol ebx, 12
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x84850F47
    imul edi, [ds:dword 0xF8007]
    push ebp
    pop edi
    bswap edi
    rol ebx, 2
    lea edx, [edx+eax*2+2593]
    xor ecx, [ds:dword 0xF82AE]
    rol ecx, 4
    lea ebx, [ebx+edx*2+3197]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x84850F47
    add edx, [ds:dword 0xF80E9]
    rol ebp, 25
    bswap edi
    bswap ecx
    movzx esi, word [ds:dword 0xF82E3]
    not esi
    push eax
    pop ebx
    xadd [ds:dword 0xF8181], eax
    bswap edx
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x84850F47
    push dword tkb + 0x30000
    ret
lstart:
BITS 16
b0:
    push edx
    pop edx
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    mov ebp, 0x5FFD
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp+8], cx
    lds bp, [fs:bp+38]
    cmp [gs:bp+5236], bp
    mov cx, 3
x1:
    and [gs:bp-2950], di
    mov eax, [ds:bp-14082]
    cmp bh, [ds:bp+3234]
    loope x1
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x5001
    mov edi, 0x7011
    mov ecx, [fs:si-20442]
    a32 rep movsd
    int 49
    dw 0x8D5
    jmp strict near b1 + 0
b1:
    movsx esi, word [gs:si-22545]
    fnclex
    fldcw word [fs:word 24619]
    fldpi
    fldpi
    fmulp st1, st0
    fchs
    fstp st0
    fnclex
    fldcw word [fs:bp+29865]
    add [ds:bp+di-27541], ch
    cmp si, [ds:bp-15219]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    sbb esi, 4096
    mov ax, [fs:di-16402]
    btc word [di+16153], 12
    int 49
    dw 0x1
    cmp eax, esi
    js strict near b2 + 0
    jns strict near b2 + 0
b2:
    push word 0x8000
    pop sp
    inc cx
    push cx
    call word [fs:bp+di+5228]
    jmp strict near x3
x2:
    mov di, 0x100E
    adc word [ds:bp+di+26159], 47
    mov cx, 0xA02C
    movzx ax, byte [di+16369]
    ret 2
x3:
    lds si, [fs:di+8181]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [ds:ebp+4]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, [edi+ebp*8-351256]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x4:
    shl word [ss:dword 0x10001], 1
x5:
    cli
    sti
    int 49
    dw 0x8D5
    mov si, b3
    jmp si
b3:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x6:
    db 0x66, 0xE9
    dd 0x4C0BA
x7:
    mov bp, 0x8002
    enter 4, 3
    mov sp, 1
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x8:
    push word [edi+8]
x9:
    mov sp, 0x7FF4
    leave
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xF000
    pop fs
    fldpi
    fild word [ds:bp+di-4110]
    fild word [gs:ebp*4-73211]
    fprem
    fstp st1
    fstp tword [word 4110]
    lea esp, [esp-4]
    push bx
    push dx
    push ax
    mov ax, x10
    call ax
    jmp strict near x11
x10:
    mov ecx, 1
    ror si, cl
    ret 4
x11:
    int 49
    dw 0x8D5
    jmp strict near b4 + 0
b4:
    lfs bx, [fs:word 4103]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x99C
    mov di, 0xF02F
    mov cx, 8
    std
    repne cmpsd
    cld
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3296
    popfw
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 50
    int 49
    dw 0x8D5
    push word b5
    ret
b5:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:bx-20422], bp
    inc dword [es:bx-14738]
    and dl, [bx]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    and cx, -4
    cmp word [ds:bp+18844], 28433
    adc si, 90
    int 49
    dw 0x8D5
    jmp word far [fs:ebp-12263]
    times 19 db 0xCC
b6:
    jle strict near x12
    mov bx, 0x899D
x12:
    mov sp, [fs:bp-4067]
    lea esp, [esp+4]
    xor bp, [dword 59490]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [dword 35224]
    mov ah, [word 55720]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    jnc short x13
    mov [gs:word 53246], dx
x13:
    push word 0xEFFF
    pop fs
    mov si, 0xE91E
    mov si, 0xE99C
    mov di, 0x2AA0
    mov cx, 40
x14:
    cmp [di-4], ax
    mov word [di+8], 0x55
    add si, 1
    add di, 4
    dec cx
    jnz strict near x14
    mov [di-24992], ch
    int 49
    dw 0x8D4
    jmp strict near b7 + 0
    times 12 db 0xCC
b7:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x99A4
    mov si, 0xC9A4
    mov cx, 5
x15:
    cmp [si-4], ax
    fild word [bx]
    fistp dword [si]
    add bx, 12
    add si, 16
    dec cx
    jnz strict near x15
    mov edi, 0xBC7E
    lea esp, [esp-4]
    add cx, di
    push di
    call word far [fs:si-22995]
    jmp strict near x17
x16:
    push cx
    pop si
    or edi, [di-8850]
x18:
    cmpxchg [gs:dword 0x80000000], bx
    times 4 db 0xCC
x19:
    retf 2
x17:
    push word 116
    mov cx, 5
x20:
    dec bx
    cmp [gs:dword 57376], dh
    inc eax
    loope x20
    push word 0xC8A2
    pop ds
    int 49
    dw 0x8D5
b8:
    or dx, 126
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [word 34304], 0xFFFF
    xor dx, dx
    div word [dword 34304]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x21:
    fldcw word [ss:word 0xFFFF]
    times 9 db 0xCC
x22:
    mov si, [dword 21985]
    fld tword [word 21633]
    mov [gs:word 24446], dl
    mov word [word 54752], 22976
    int 49
    dw 0x0
    jmp strict near b9 + 0
    times 15 db 0xCC
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
b9:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov bx, 0x96D4
    xlatb
    mov [gs:bx+2348], ecx
    inc cx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lea ebp, [bx+29215]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xFFFF
    mov ah, 97
    sahf
    fild dword [gs:bx+22825]
    fxtract
    fstp qword [bx-20722]
    fstp dword [ds:bp+15597]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [gs:ebp+38668], cx
    int 49
    dw 0x8D5
    jmp word [fs:bx+31060]
    times 19 db 0xCC
b10:
    int 54
    fst dword [bx+29231]
    push word [ds:ebp*8-4536]
    pop word [gs:bx+2350]
    push word 0xC001
    pop gs
    mov ax, 0x8F3
    int 56
x23:
    xchg cl, [ds:dword 0x1FFFF]
x24:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    adc di, [es:bx+3736]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmc
    mov [bx+14950], dl
    call strict near x25
    jmp strict near x26
x25:
    movsx edx, word [bx+8861]
    mov ebx, 99
x27:
    bound ebx, [fs:bp+1847]
x28:
    ret
x26:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x29
    movzx edi, word [bx-10891]
x29:
    add word [bx-31364], -26
x30:
    rcr byte [ss:dword 0x20000], 3
    times 12 db 0xCC
x31:
    int 49
    dw 0x8D5
    push word 0x3257
    push word 0x8000
    push word b11
    iretw
b11:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    cmp di, 125
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    jnc short x32
    int 56
x33:
    db 0x66, 0xE9
    dd 0x187C0
    times 18 db 0xCC
x34:
x32:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [ebx+2204]
    sbb ax, [gs:bp+5983]
    call word 0x9000:x35
    jmp strict near x36
x35:
    add edi, ebx
    cmp bp, [ds:bp+16]
    mov word [bx-26101], 9192
    retf
x36:
    push dword [gs:ebp+30450]
    int 50
    mov sp, 0xFFFF
x37:
    pop bx
x38:
    mov sp, 0x7FFD
    mov cx, 2
x39:
    or ax, bx
    adc dword [bx-4], -40
    and esi, [ds:bp-2204]
    loop x39
    int 49
    dw 0x8C5
    jc strict near b12 + 0
    jnc strict near b12 + 0
b12:
    int 56
x40:
    db 0x66, 0xE9
    dd 0x4465D
x41:
    ja strict near x42
    mov ax, [fs:bp+1843]
    mov [ds:bp-19552], cx
x42:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [fs:bp+10037]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x43:
    db 0x8E, 0xC8
    times 15 db 0xCC
x44:
    rcr bx, 5
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push ebx
    pop eax
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [ds:bp]
    ficom word [word 2435]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    push word b13
    ret
b13:
    cmp al, bl
    les ax, [fs:bp+18102]
    mov [word 2434], bp
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x45:
    bsf esi, [ds:word 0xFFFF]
x46:
    int 49
    dw 0x8D5
    mov bp, b14
    jmp bp
    times 6 db 0xCC
    times ((((0x1000 - 38 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 38 - ($ - $$)) & 0xFFF) : 0) nop
b14:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov sp, 2
x47:
    push dword 5
    times 5 db 0xCC
x48:
    mov sp, 0x7FFD
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov [word 54750], ebx
    or ch, [gs:word 8174]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [fs:word 4157]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x0
    fistp qword [ds:bp+24567]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    xchg bx, dx
    dec ax
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x49:
    push word [es:bp+18980]
x50:
    mov sp, 0x7FFD
    int 49
    dw 0x8D5
    jz strict near b15 + 0
    jnz strict near b15 + 0
    times 19 db 0xCC
b15:
    mov bx, 0x75E4
    mov si, 0xD5D0
    mov cx, 8
x51:
    shl dword [si+8], 1
    mov al, [bx+8]
    add bx, 4
    add si, 4
    dec cx
    jnz strict near x51
    lea di, [dword 9828]
    xchg ax, [es:bx+di-15464]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [gs:esp-30839]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x75FC
    mov edi, 0xC00C
    mov ecx, [fs:bp+di+19019]
    std
    a32 rep movsd
    cld
    mov si, 0x25DE
    mov di, 0x6000
    mov cx, 1
    rep stosw
    mov ecx, 0x6002
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x52:
    db 0x66, 0xE9
    dd 0x4B737
    times 11 db 0xCC
x53:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D4
    push word b16
    ret
    times 18 db 0xCC
b16:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    jge short x54
    mov [esi+15008], ax
x54:
    mov edi, 0x255E
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 51
    mov sp, 0xFFFF
x55:
    pop dx
    times 9 db 0xCC
x56:
    mov sp, 0x7FFD
    cmp dx, 51
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:si-5531]
    jmp strict near x58
x57:
    sar ecx, 23
    mov word [ds:bp+di+11066], 89
    mov [edi+12418], eax
    mov word [bx+si-30202], 12
    ret
x58:
    push word 7
    int 49
    dw 0xC5
    push word 0x3A52
    push word 0xA000
    push word b17
    iretw
    times 7 db 0xCC
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b17:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    shl bh, 2
    shld word [ds:bp+di-9542], bx, 1
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp+si-9704], cx
    cmp ebp, ecx
    jle short x59
    mov cx, [si-129]
x59:
    mov bx, [ds:bp+di-9708]
    mov ecx, 6
    ror di, cl
    mov si, 0xE5E0
    mov di, 0x7000
    mov cx, 64
    repe scasb
    int 56
    mov sp, 1
x60:
    push word 5
x61:
    mov sp, 0x7FFB
    int 49
    dw 0x8D5
    jmp strict near b18 + 0
    times ((((0x1000 - 35 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 35 - ($ - $$)) & 0xFFF) : 0) nop
b18:
    push cx
    push di
    call word [fs:word 20549]
    jmp strict near x63
x62:
    sar cx, 1
    ret 4
x63:
    push word -37
    mov [ds:bp+si+6688], si
    sub ebp, [esi-29665]
    sbb dl, [si+64]
    mov si, 0x3600
    mov di, 0x3010
    mov cx, 9
    std
    repe cmpsd
    cld
    mov dl, [word 54754]
    int 49
    dw 0x8D5
    jmp word [fs:word 4167]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b19:
    mov [gs:word 13313], ecx
    int 56
    lfs esi, [fs:dword 12361]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x64:
    db 0x66, 0xE9
    dd 0x31A59
x65:
    lea esp, [esp-4]
    and si, [si+29566]
    mov cx, [word 38364]
    lfs cx, [fs:dword 28736]
    lea di, [dword 12280]
    mov edi, 0x13A6
    int 49
    dw 0x8C5
    jmp word [fs:di+7326]
b20:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    or [es:word 16385], dx
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:di+23712]
    pushad
    mov ebx, 255
    popad
    add ax, [gs:di-30192]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    jg strict near x66
    mov eax, 0xE5DF
x66:
    dec si
    int 49
    dw 0x8D5
    jmp word 0x8000:b21
b21:
    mov bx, 0xC5DA
    mov si, 0x25DA
    mov cx, 2
x67:
    inc word [si]
    mov al, [bx+1]
    movzx eax, byte [bx+8]
    add bx, 2
    add si, 2
    dec cx
    jnz strict near x67
    lea bx, [si+5707]
x68:
    hlt
x69:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    lea ax, [dword 5030]
    btc dx, 5
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, bp
    lfs dx, [fs:word 12362]
    int 49
    dw 0x1
    jmp strict near b22 + 0
b22:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [gs:bx+5062]
    mov [edi+12858], edi
    mov word [si+5709], 28558
    lgs cx, [fs:edi+15528]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    mov cx, [ss:word 46402]
    int 56
x70:
    in eax, dx
x71:
    int 49
    dw 0x8D5
    jmp strict near b23 + 0
    times 23 db 0xCC
b23:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [fs:edi+edi*8-16513]
    adc [ebx-28296], dl
    mov esi, [bx+si-29801]
    setbe al
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fst qword [es:word 2]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:bx+di+22515], si
    rcl bp, 2
    int 49
    dw 0xD5
    jmp strict near b24 + 0
b24:
    sbb si, [es:bx+di-27199]
    movzx ecx, dl
    daa
    mov word [ds:ebx*4-162756], -93
    sbb bp, [es:bx+23447]
    xor [ebx+379], si
    int 49
    dw 0x8C5
    jz strict near b25 + 0
    jnz strict near b25 + 0
    times 11 db 0xCC
b25:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cmp di, bp
    pushfd
    popfd
    shl byte [word 26082], 1
    int 56
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    movzx eax, word [di+29244]
    sub ax, -40
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x72:
    movzx edx, byte [dword 46315]
    add eax, 0
    loopne x72
    int 49
    dw 0x8D5
    jmp strict near b26 + 0
    times 19 db 0xCC
b26:
    mov dx, 0xA573
    mov sp, dx
    mov sp, [fs:bx+31733]
    push ebx
    mov eax, [ss:ebx+ebx*4-210439]
    pop edi
    mov bx, 0x56E0
    mov si, 0xB6E0
    mov cx, 17
x73:
    add [si+8], eax
    mov al, [bx-4]
    add bx, 2
    add si, 2
    dec cx
    jnz strict near x73
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:edi-33899], cx
    mov sp, 0xFFFE
x74:
    popfd
x75:
    mov sp, 0x5000
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xchg cx, [di-23909]
    fbstp  [gs:bx+si+10751]
    int 49
    dw 0x8D4
    jmp word far [fs:bx+si+602]
    times 12 db 0xCC
b27:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xB46A
    lea ax, [bx+si-1527]
    fld qword [es:bx+19100]
    lea dx, [ebx+64]
    mov dx, 0xB473
    int 49
    dw 0x8D4
    jmp strict near b28 + 0
    times 18 db 0xCC
b28:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [gs:bx-9984]
    cmp ecx, -117
    ja strict near x76
x76:
    push bp
    push di
    call word far [fs:bx+si+25182]
    jmp strict near x78
x77:
    or ax, 0x10
    bsf ax, ax
    retf 4
x78:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 7
    mov dx, 7
x79:
    div cx
x80:
    int 56
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x81:
    add ah, [ds:dword 0x1FFFF]
    times 15 db 0xCC
x82:
    push word 0x3A47
    popfw
    int 56
    push ax
    call word [fs:bx+si+613]
    jmp strict near x84
x83:
    mov [bx+si-22271], si
    mov word [bx+24576], 16238
    or word [si-24572], 0x800
    bsr dx, [si-24572]
    ret 2
x84:
    int 49
    dw 0x40
    jmp strict near b29 + 0
    times 6 db 0xCC
b29:
    push si
    call strict near x85
    jmp strict near x86
x85:
    cli
    mov [ebx+ebx*2-62847], cx
    sti
    int 56
x87:
    db 0x66, 0xE9
    dd 0x3F190
x88:
    int 56
x89:
    cmp [gs:dword 0x80000000], bl
x90:
    sub ecx, [bx+18126]
    ret 2
x86:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xD000
    mov ds, ax
    int 54
    fldz
    sub sp, 4080
    push word 0xF000
    pop fs
    pushfd
    popfd
    int 49
    dw 0x8D5
    jmp word far [fs:si-18071]
b30:
    lfs si, [fs:bx+6509]
    mov ah, 5
    sahf
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xFFFF
    push word 0xCF15
    pop es
    mov si, 0x8FFC
    mov di, 0x9EBB
    mov cx, 2
    std
    rep movsd
    cld
    mov di, 0xA591
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x671E
    xlatb
    db 0xD5, 0x31
    int 56
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x91:
    db 0x66, 0xE9
    dd 0x27776
x92:
    lfs ecx, [fs:bx+di+17380]
    int 49
    dw 0xC4
b31:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:bx-22179]
    jmp strict near x94
x93:
    ror word [di-1], 1
    add si, 94
    dec bx
    mov cx, 0x8001
    mov dx, 0
    div cx
    ret
x94:
    push ax
    pop bp
    int 56
x95:
    shld [gs:word 0xFFFF], si, 4
x96:
    movzx di, byte [es:si-419]
    mov si, 0xFFC
    mov di, 0xAEB3
    mov cx, 7
    rep movsd
    cmp esi, ecx
    adc si, [bx+di+20784]
    int 49
    dw 0x8D5
    jmp strict near b32 + 0
    times 22 db 0xCC
b32:
    int 56
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x97:
    db 0x66, 0xE9
    dd 0x4029E
    times 19 db 0xCC
x98:
    mov sp, 0xFFFE
x99:
    popfd
x100:
    mov sp, 0x4010
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x101:
    imul bp, [es:dword 0xFFFFFFF0]
x102:
    mov si, 0x7FFF
    mov di, 0xFFC
    mov cx, 3
x103:
    inc word [di+1]
    add [di], ax
    mov [di], al
    add si, 8
    add di, 4
    dec cx
    jnz strict near x103
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [gs:bx+di+14547]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    add dx, [bx+si+10453]
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    call word 0x9000:x104
    jmp strict near x105
x104:
    lea eax, [bx+2271]
    sub [es:bx+di-344], cx
    retf
x105:
    rcl di, 5
    mov si, 0x6FFC
    mov di, 0x4EAE
    mov cx, 0
    repe scasd
    int 49
    dw 0xD5
    jmp strict near b33 + 0
    times 19 db 0xCC
b33:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 1
    ror bx, cl
    pushaw
    popaw
    jnc short x106
    mov bx, [fs:si-16255]
x106:
    int 50
    and si, [si+13527]
    mov ax, [word 28672]
    xor bx, [word 45055]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov sp, 2
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x107:
    push dword [gs:word 8192]
    times 12 db 0xCC
x108:
    mov sp, 0x4010
    fnsave [word 40864]
    mov ebp, 0x17AC
    frstor [ecx+40863]
    mov di, 0xAE50
    mov cx, 27
    mov eax, 0x7F
    rep stosd
    mov [word 44732], cx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fadd dword [ds:bp+di-18016]
    int 49
    dw 0x8C5
    jmp word 0xB000:b34
    times 8 db 0xCC
b34:
    fistp word [ecx+4104]
    dec word [ds:bp+6184]
x109:
    mov dword [gs:dword 0x80000000], 5
x110:
    mov ax, [fs:word 20607]
    jecxz x111
    or ch, [gs:ecx*2+24575]
x111:
    int 49
    dw 0x8C5
    jmp word 0xA000:b35
b35:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    adc ebp, [ds:bp-26864]
    fnclex
    fldcw word [fs:di-15931]
    fldpi
    fldpi
    fmulp st1, st0
    mov ecx, 0xAEBD
    fchs
    fstp st0
    fnclex
    fldcw word [fs:di+25033]
    add [ecx+ecx*2-89467], cl
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    push word b36
    ret
b36:
    mov cx, 1
    rol ebp, cl
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x112:
    rcr dword [ds:dword 0x10004], 3
    times 6 db 0xCC
x113:
    test bp, bx
    sar di, 12
    int 54
    fild dword [gs:word 28668]
    mov dx, 0x5FFC
    mov sp, dx
    push dx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    add cx, 51
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3A03
    popfw
    mov ax, [fs:ecx+ecx*4+20357]
    fnclex
    fcom dword [gs:word 20107]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    jmp word [fs:word 12429]
b37:
    call word 0x8000:x114
    jmp strict near x115
x114:
    mov dx, [fs:ecx+4187]
    retf
x115:
    fst dword [word 40958]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    not word [word 16383]
    add esi, ebp
    mov [word 8190], bp
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    push bp
    call word [fs:word 20627]
    jmp strict near x117
x116:
    mov ebx, [word 49144]
    ret 4
x117:
    int 49
    dw 0x8D5
    jmp word 0x8000:b38
b38:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x118:
    out dx, eax
    times 15 db 0xCC
x119:
    push esp
    pop ecx
    call word far [fs:word 20629]
    jmp strict near x121
x120:
    int 56
x122:
    shld [fs:dword 0x80000000], dx, 4
    times 8 db 0xCC
x123:
    xor ebp, edi
    and si, dx
    retf
x121:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    lea esi, [word 28704]
    mov ecx, [gs:si-12312]
    sbb bx, cx
    mov fs, word [fs:si-24452]
    cli
    sti
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x124:
    and word [ds:dword 0xFFFFFFF0], 3
x125:
    int 49
    dw 0x8D5
    jmp word [fs:word 28865]
b39:
    rcr dh, 1
    cdq
    mov bx, [si-128]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    into
    int 49
    dw 0x8D5
b40:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    lea bx, [esi+124]
    cli
    cmp edx, [bx-124]
    sti
    adc dx, [bx-252]
    mul dword [bx+24420]
    mov [ds:esi*2-28832], di
x126:
    push dword [fs:word 0xFFFD]
x127:
    int 49
    dw 0x801
    push word b41
    ret
b41:
    lea cx, [bx+si-28640]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [bx+si-28704]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0x4FE0
    mov bx, 0xCDBE
    ficomp word [es:bx+238]
    fnclex
    fldcw word [fs:bx+17158]
    fldz
    fldz
    fdivp st1, st0
    fldcw word [fs:bx+si-11544]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:si+169]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    movsx eax, cl
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [bx+si-28704]
    into
    int 49
    dw 0x801
    jmp word 0xB000:b42
    times 18 db 0xCC
b42:
    add edi, 0
    js strict near x128
    mov cl, 2
    rcl byte [bx-23958], cl
    int 56
    mov [gs:bx+si-11734], esi
x128:
    mov bx, [si+20447]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ax, [gs:si-4096]
    sbb word [word 57342], -68
    lea ebp, [si-4]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    ja strict near x129
    clc
    mov bp, [fs:bp-16207]
    test [si-26297], cl
x129:
    mov cx, [gs:si-16414]
    int 49
    dw 0x8C5
    jmp strict near b43 + 0
b43:
    mov si, 0xBD16
    mov di, 0x2EB0
    mov cx, [fs:di+544]
    std
    rep movsd
    cld
    cwde
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push word [si+124]
    lea di, [si+29086]
    cli
    mov ax, [si]
    sti
    fldpi
    fsqrt
    fstp st0
    int 49
    dw 0x8C5
    jc strict near b44 + 0
    jnc strict near b44 + 0
    times 15 db 0xCC
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b44:
    enter 0, 0
    leave
    or cl, [gs:di+10560]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, [fs:di+16930]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jge strict near x130
    cli
    add dx, 16384
    sti
    and ebp, 14
    movzx ecx, word [di-24947]
x130:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si+749], ax
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 1
    shl word [gs:si+21229], cl
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    test byte [gs:si+18604], -54
x131:
    out dx, al
x132:
    movzx edi, word [gs:esi-19726]
    int 49
    dw 0x8C5
    jc strict near b45 + 0
    jnc strict near b45 + 0
b45:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 32768
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x133:
    bound ax, [fs:si-27710]
x134:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    sub si, [si]
    push ecx
    pop ebp
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x135:
    jmp word near [es:dword 0x10001]
    times 6 db 0xCC
x136:
    fild word [word 5763]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x137:
    db 0x66, 0xE9
    dd 0x443BF
x138:
x139:
    pop word [ss:word 0xFFFF]
x140:
    mov cx, 0
x141:
    div cx
x142:
    mov bp, 0x3020
    db 0x66
    enter 8, 3
    mov byte [gs:bp+12292], -95
    db 0x66
    leave
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0x9000:x143
    jmp strict near x144
x143:
    add edi, edi
    xor al, [ds:bp-4127]
    adc ebx, esi
    retf
x144:
    int 49
    dw 0x8D5
    mov bp, b46
    jmp bp
    times 8 db 0xCC
    times ((((0x1000 - 45 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 45 - ($ - $$)) & 0xFFF) : 0) nop
b46:
    mov cx, 0xFFFF
    mov dx, 0
    div cx
    xor bp, 4
    push dword [gs:dword 32767]
    pop dword [gs:esp+20472]
    mov sp, 1
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x145:
    call strict near $ + 40
x146:
    mov sp, 0x3000
    call word 0xB000:x147
    jmp strict near x148
x147:
    or word [es:word 53025], 0x4000
    bsr cx, [word 49265]
    mov edi, [word 40964]
    lea bp, [word 28664]
    dec ecx
    retf
x148:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [gs:bp-28660]
    int 49
    dw 0x8D4
    jmp word 0xA000:b47
b47:
    fist dword [ds:bp+4]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    xor bh, cl
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x149:
    push word [ds:bp-32760]
x150:
    mov sp, 0x3000
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x3000
    enter 0, 3
    mov [ds:bp+1], bx
    leave
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x3004
    enter 0, 4
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [fs:bp+221]
    leave
    mov [es:bp+si-8529], bx
    push word 0xBFFF
    pop es
    mov bx, 186
    bound bx, [fs:bp+8411]
    int 49
    dw 0x8C5
    jmp strict near b48 + 0
b48:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    neg word [ds:bp+si+28688]
    call word 0xB000:x151
    jmp strict near x152
x151:
    mov si, 0x2000
    retf
x152:
    int 56
x153:
    db 0x66, 0xE9
    dd 0x13FD0
x154:
    jo strict near x155
    mov bp, 0x3004
    and di, [gs:bp-27951]
    inc word [esi+esi*8-65533]
x155:
    adc [gs:bx+19059], ecx
    int 49
    dw 0x8D5
    jmp word 0xB000:b49
b49:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3AC7
    popfw
    cmp word [es:ebp+12], 3807
    mov word [ds:bp+20474], 1208
    xor cl, ah
    mov esp, [fs:esi+esi*4-20253]
    push dword 0x3AD3
    popfd
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x156:
    lmsw word [es:bx+21968]
    times 8 db 0xCC
x157:
    int 49
    dw 0x8D5
b50:
    daa
    mov bp, 0x2004
    db 0x66
    enter 4, 2
    db 0x66
    leave
    fstp qword [bx+si-8176]
    test dword [es:bx+8054], 0
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    or word [gs:bx-13128], 0x1
    bsr cx, [dword 19826]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:bx+20528]
    push word 0xCE3C
    pop gs
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov sp, 0xFFFE
x158:
    o32 retf
x159:
    mov sp, 0x2004
    mov word [bx+si-181], 9956
    int 49
    dw 0x40
    jmp strict near b51 + 0
    times 15 db 0xCC
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b51:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ecx, 30
    sbb bp, [es:bx+29700]
    setl byte [bx+8006]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-1]
    cmp cl, [gs:dword 49385]
    inc dx
    mov bp, 0x2013
    db 0x66
    enter 0, 4
    db 0x66
    leave
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    mov si, b52
    jmp si
b52:
    mov word [bx+8025], 29187
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x65BF
    cmpxchg [bx-1], bx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov [dword 25919], bl
    int 49
    dw 0x8D5
    push word 0x32D7
    push word 0xA000
    push word b53
    iretw
    times 20 db 0xCC
b53:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov al, [bx-17836]
    int 50
    fld st1
    xor di, di
    mov bx, 0x7F0
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ecx, ebx
    pushfd
    popfd
    mov word [gs:bx+13411], 25952
    cmp cx, 1
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, x160
    call ax
    jmp strict near x161
x160:
    mov [bx+di+8], eax
    ret
x161:
    push si
    push cx
    call word 0x9000:x162
    jmp strict near x163
x162:
    int 56
x164:
    db 0x66, 0xE9
    dd 0x112DF
    times 4 db 0xCC
x165:
    dec word [bx+di-2031]
    mov ebp, esi
    mov bx, [fs:dword 28911]
    retf 4
x163:
    int 54
    fmul st0, st0
    int 49
    dw 0x8D5
    jmp strict near b54 + 0
b54:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fldz
    fstp st0
    cli
    mov si, 0x8000
    sti
    fistp dword [di-16383]
    lock sbb dword [es:word 46297], 17
    not word [dword 2128]
    jz strict near x166
    mov [gs:word 9280], dx
x166:
    lea ax, [dword 22221]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x0
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push esp
    pop eax
    adc [gs:bx+3847], si
    sub dx, bx
    int 54
    fstp tword [bx+si-30718]
    int 49
    dw 0x8D5
    jmp strict near b55 + 0
b55:
    not byte [es:bx-30706]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov ss, word [fs:bx+di+18673]
    mov esp, 0xDE2D2FFC
    pushad
    popad
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x38B3
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    or [ss:di-28673], cx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fldcw word [fs:bx+di+18679]
    int 49
    dw 0x8C5
    jmp word 0x9000:b56
b56:
    shl dx, 5
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ecx, word [es:si-20463]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x167:
    mul byte [fs:dword 0x1FFFF]
x168:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
x169:
    out dx, eax
    times 18 db 0xCC
x170:
    stc
    mov [gs:bx+di+5183], edi
    mov ebx, 0xDE2DB000
    mov esp, ebx
    popad
    jnp strict near x171
    mov bp, 0x1FFF
    xor word [ds:bp+16377], 12843
    mov cl, 10
    rol bx, cl
x171:
    fxam
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [es:word 57361]
    mov bp, 0xF589
    frstor [es:bp-5496]
    mov di, 0xE011
    mov cx, 27
    mov eax, 0xFFFFFFFF
    rep stosd
    int 49
    dw 0x8D5
    jmp strict near b57 + 0
    times 14 db 0xCC
b57:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x3
    mov dx, 0
    div cx
    sub esp, -4
    push dx
    mov dx, [ds:bp+di+23068]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    neg cx
x172:
    int 0x37
x173:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    sub bx, 2
    xor dx, cx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [di-18018]
    mov dword [es:di+20371], 73
    int 49
    dw 0x8C5
    jmp word 0xA000:b58
b58:
    push di
    call strict near x174
    jmp strict near x175
x174:
    mov dx, 0xF000
    int 56
    int 56
x176:
    db 0x66, 0xE9
    dd 0x24DEC
x177:
    ret 2
x175:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    mov di, [di+20387]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:di+23409]
    fdivr dword [ds:bp+di+25840]
    inc bp
    mov di, 0xBFFF
    mov bx, 0xE100
    mov cx, 2
x178:
    inc word [bx-4]
    mov word [bx-4], 0x55
    mov word [bx+1], 0x55
    add di, 4
    add bx, 4
    dec cx
    jnz strict near x178
    and cx, [word 49223]
    int 49
    dw 0x8C5
    jmp strict near b59 + 0
b59:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    rcr word [bx+5122], 1
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x179
    mov [ds:bp+23155], ebp
x179:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x180:
    push bp
    times 7 db 0xCC
x181:
    mov sp, 0xB020
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xBF9C
    mov di, 0x5013
    mov cx, 100
    rep stosb
    movsx ebp, word [bx+si-4260]
    mov esp, 0xDE2D8020
    push dx
    pop cx
    movsx edi, word [es:bx+di+32400]
    ficom dword [es:bx+25091]
    fnstsw ax
    and ax, 0xFDFF
    cmp esi, -24
    lahf
    mov ax, 0xE18C
    int 49
    dw 0x8D5
    jmp word 0x9000:b60
    times 13 db 0xCC
b60:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    or bx, 0x1
    bsf bx, bx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    movzx bp, byte [si+3]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    shr cl, 2
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fstp qword [word 49184]
    mov cx, 9
x182:
    add edi, [es:si-3544]
    mov bx, [si]
    loop x182
    mov edi, 0xBF9E
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    and ecx, 608506484
    int 49
    dw 0x8C5
    jmp word 0xB000:b61
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b61:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x94B3
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jnc strict near x183
x184:
    db 0xD4, 0
    times 3 db 0xCC
x185:
    mov ebp, 0xBF9C
x183:
    mov bp, [si+2]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [si+124]
    fldpi
    fcomp qword [si+3]
    cmp si, di
    jge strict near x186
    mov cx, 1
    sar bx, cl
x186:
    int 49
    dw 0x8C5
    jmp word 0x9000:b62
    times 17 db 0xCC
b62:
    dec dword [gs:si-25434]
    mov cx, 0x2024
    mov sp, cx
    popaw
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:word 12540]
    pushad
    popad
    fldz
    mov di, [word 45055]
    sbb bp, [word 16385]
    int 49
    dw 0x8D5
b63:
    add di, 4096
    cmpxchg [es:word 57360], dx
    ficom dword [word 45064]
    fnstsw ax
    and ax, 0xFDFF
    int 49
    dw 0x8C5
    jmp strict near b64 + 0
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b64:
    mov [word 49151], bx
    mov si, x187
    call si
    jmp strict near x188
x187:
    mov cl, 1
    sar word [ss:word 24576], cl
    ret
x188:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    fcom qword [word 4100]
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    sub [es:word 44052], ax
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x189:
    db 0x66, 0xE9
    dd 0x4B84E
x190:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    add ebp, 321224632
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-8]
    add dh, dh
    push word 0x3A86
    popfw
    int 49
    dw 0x8D5
    jmp word 0xB000:b65
b65:
    mov edx, [es:word 10655]
    push esp
    pop edi
    rcl word [gs:di+7236], 6
    lea ax, [word 44441]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:di-32507]
    mov bp, [gs:di+7228]
    mov ax, x191
    call ax
    jmp strict near x192
x191:
    sar byte [es:di-32320], 2
    ret
x192:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [dword 45054]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [fs:di-24311]
    pop dword [di+8]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fstp tword [es:di-26040]
    int 49
    dw 0xC5
    jmp word 0xA000:b66
    times 3 db 0xCC
b66:
    mov dx, [gs:di+23623]
    dec dword [ss:di+29121]
    call strict near x193
    jmp strict near x194
x193:
    ret
x194:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [di-4]
    imul di, [ds:bp+5], 22378
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [ecx-567508970]
    push dx
    pop si
    mov [ds:bp-32768], ax
    fld1
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    not dx
    int 49
    dw 0x801
    jmp word [fs:bp-32495]
    times 7 db 0xCC
b67:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    movzx eax, word [ds:bp-13040]
    mov si, 0x3FFE
    mov di, 0xB00E
    mov cx, [fs:bp+si+24853]
    repe scasw
    mov [es:bp+23833], si
    mov esp, [fs:bp-16107]
    push di
    mov bp, [ss:si+8204]
    pop cx
x195:
    db 0x62, 0xC1
    times 2 db 0xCC
x196:
    movsx edi, word [si+1]
    db 0x66
    enter 4, 0
    mov [dword 61432], esi
    db 0x66
    leave
    int 49
    dw 0x8D5
    jmp word 0x9000:b68
    times 5 db 0xCC
b68:
    lgs cx, [fs:si-3823]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [es:si-14840]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [si+1]
    mov ah, 42
    sahf
    mov byte [word 16506], -48
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xCFF8
    mov di, 0x4010
    mov cx, [fs:si+16667]
    rep stosd
    int 49
    dw 0x8D5
    push word b69
    ret
b69:
    push word [di+24554]
    pop word [ss:word 49184]
    ficom dword [di]
    fnstsw ax
    and ax, 0xFDFF
    shr ah, 1
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    push ax
    mov di, [es:si+4130]
    pop ax
    mov ax, 0x2FF8
    mov [si-3979], di
    les ax, [fs:si-32483]
    push edx
    pop ecx
    int 49
    dw 0x8C5
    mov si, b70
    jmp si
    times 1 db 0xCC
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b70:
    test di, si
    sub dword [word 36863], -91
    cmp esi, eax
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x0
    int 49
    dw 0x8D5
    jmp word 0x8000:b71
    times 4 db 0xCC
b71:
    mov si, 0x8000
    mov di, 0x86D6
    mov cx, 2
    rep stosb
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    btr dword [es:di+72], 20
    mov ch, [es:esp+567508764]
    mov si, [si+16416]
    pushad
    mov ebx, 27797
    popad
    mov cx, [fs:di-5567]
    sbb ebp, 2
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFE
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x197:
    popad
    times 9 db 0xCC
x198:
    mov sp, 0x600C
    fld tword [di+6440]
    jp strict near x199
    mov [di+1], eax
    int 56
x200:
    db 0x66, 0xE9
    dd 0x356A8
    times 5 db 0xCC
x201:
x199:
    int 49
    dw 0x8D5
    jmp word 0xA000:b72
b72:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [gs:dword 45032], si
    xor di, [dword 34524]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    add dh, dh
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    daa
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    add si, [dword 29038]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x202:
    bts dword [ds:word 0xFFFF], 3
x203:
    shl dword [word 20480], 1
    int 49
    dw 0x8C5
    jmp word [fs:word 20763]
b73:
    pop edi
    pop esi
    mov cx, 0xB9D0
    mov ds, cx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [word 35514], -102
    sub esp, -20468
    push ecx
    mov ebx, [ss:word 45060]
    pop eax
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x204:
    fldcw word [es:dword 0x10001]
    times 5 db 0xCC
x205:
    mov bx, 0x3E91
    sub esp, 36876
    popad
    mov si, 0xF303
    mov di, 0x7F30
    mov cx, [fs:di-3602]
    std
    scasw
    cld
    int 49
    dw 0x8D5
    jmp strict near b74 + 0
    times 2 db 0xCC
b74:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x206:
    mul byte [ds:dword 0xFFFFFFF0]
    times 9 db 0xCC
x207:
    mov ebx, 0xAF36
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:bx+si-12567]
    lea esp, [esp-8]
    jnp strict near x208
    lea dx, [bx+di-15956]
    add al, dl
x208:
    mov ebx, 2552
    bt dword [gs:bx+si-7443], ebx
    mov dl, [ss:bx+di+27402]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    or eax, -4096
    mov ah, 180
    sahf
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:bx+di-30717]
    push word [ss:bx-17505]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    fistp dword [di+4]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    sbb dword [bx-9976], -78
    int 49
    dw 0x8D5
    jc strict near b75 + 0
    jnc strict near b75 + 0
    times 15 db 0xCC
b75:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x209:
    and dword [es:word 0xFFFD], 3
x210:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [fs:bx+18231]
    int 56
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x211:
    xadd [ss:word 0xFFFF], bx
    times 12 db 0xCC
x212:
    adc dx, -57
    smsw word [ss:di+210]
    int 49
    dw 0x8D5
    jmp strict near b76 + 0
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b76:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    pushfd
    popfd
    add ebx, 1
    mov sp, 0xFFFE
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x213:
    popad
x214:
    mov sp, 0x3FFE
    mov [ebx+ebx*8+10551], al
    inc si
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    jg strict near x215
    mov bl, [gs:word 36847]
    sub ecx, esi
    mov eax, [di+29778]
x215:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:dword 12595]
    popaw
    xor dl, [gs:dword 49168]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    push word b77
    ret
b77:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cwd
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [esp+567439312]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    lea dx, [word 49128]
    sub dx, cx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x92FD
    push cx
    mov di, x216
    call di
    jmp strict near x217
x216:
    neg word [bx]
    mov bx, 0x92FD
    mov dl, [ss:bx+25491]
    mov bp, 0x6320
    ret 2
x217:
    add eax, [ss:dword 8189]
    int 49
    dw 0x8D5
    jz strict near b78 + 0
    jnz strict near b78 + 0
    times 11 db 0xCC
b78:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 25
    bt dword [gs:bx+19695], edx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x218:
    db 0x66, 0xE9
    dd 0x1E35F
    times 12 db 0xCC
x219:
    int 56
x220:
    db 0x66, 0xE9
    dd 0x24663
    times 11 db 0xCC
x221:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x222:
    rcr word [es:dword 0x184E1], 3
x223:
    push bx
    mov dx, [ss:edx+57365]
    pop ax
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    mov bp, [ss:bx+19761]
    pop ax
    fnclex
    fldcw word [fs:bp-8648]
    fldz
    fldz
    fdivp st1, st0
    fild dword [bx+3]
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bx-8646]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ebp, eax
    fst qword [ss:bx-4861]
    int 49
    dw 0x8D5
    jz strict near b79 + 0
    jnz strict near b79 + 0
    times 15 db 0xCC
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b79:
    mov sp, 3
x224:
    push dword 5
x225:
    mov sp, 0xE030
    movzx edi, word [edx+986]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 65
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    sbb edi, [bx-128]
    pop di
    mov sp, 0xFFFE
x226:
    pop dword [gs:bx+7409]
    times 2 db 0xCC
x227:
    mov sp, 0xE02E
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    test dx, 4096
    mov edi, [edx]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx+8196], ax
    int 49
    dw 0x8C5
    jmp word 0xB000:b80
b80:
    cmp ecx, edx
    daa
    mov [bx], dl
    adc edx, [bx]
    pushaw
    popaw
    sar ebp, 1
    int 56
x228:
    db 0x66, 0xE9
    dd 0x41E89
x229:
    mov bp, [fs:bx-16836]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bx, [es:bx+3115]
    int 49
    dw 0x8D5
    jmp word 0xA000:b81
    times 12 db 0xCC
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b81:
    mov word [gs:bx+1360], -71
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    movsx edi, al
    mov si, 0xB2E0
    mov di, 0x7F20
    mov cx, 7
    rep stosd
    mov si, 0x930F
    mov di, 0xAF2C
    mov cx, [fs:bx+di+12050]
    std
    rep stosd
    cld
    mov bp, 0xAF28
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    popad
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x230:
    pop dx
x231:
    mov sp, 0xE02E
    int 49
    dw 0x8D5
    jmp strict near b82 + 0
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b82:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xAF28
    movsx ebp, word [ds:bp+si+20696]
    int 56
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fdiv qword [esp+567470149]
    mov cx, [fs:bx+si+11060]
    int 49
    dw 0x8D5
    push word b83
    ret
    times 12 db 0xCC
b83:
    fnstsw ax
    and ax, 0x38FF
    mov [dword 44824], bx
    xor word [esp+567468018], -20
    int 56
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x232:
    db 0x66, 0xE9
    dd 0x1C258
x233:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [dword 37647]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    movzx eax, word [dword 44828]
    lfs si, [fs:esp+567423255]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 20
x234:
    dec word [gs:word 28652]
    and dx, [esp+567447849]
    add bx, dx
    loop x234
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    movsx esi, word [si+29442]
    cli
    mov [word 49928], bp
    sti
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
x235:
    neg word [fs:word 0xFFFF]
x236:
    int 49
    dw 0x8D5
    jmp strict near b84 + 0
    times 11 db 0xCC
b84:
    mov esi, 0xC2FF
    mov edi, 0x6F2C
    mov ecx, [fs:di-15875]
    a32 rep stosd
    not word [si-21051]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 1
x237:
    mov [gs:word 53264], ecx
    xor [ss:dword 40956], si
    loop x237
    lea esi, [word 65324]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    add [si-23597], di
    lea di, [si+23792]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lds dx, [fs:si+20993]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x238
    jmp strict near x239
x238:
    inc dword [si+23795]
    int 56
    pop dx
    jmp dx
x239:
    int 49
    dw 0x8D5
    jmp word [fs:di-10987]
    times 19 db 0xCC
b85:
    fnclex
    fldcw word [fs:esi-52729]
    fldpi
    fldpi
    fmulp st1, st0
    int 56
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x240:
    db 0x66, 0xE9
    dd 0x4A805
x241:
    fldcw word [fs:esi-52727]
    fstp st0
    fnclex
    fldcw word [fs:si+21003]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xC800
    mov gs, bp
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, x242
    call dx
    jmp strict near x243
x242:
    cmpxchg [ds:bp+14124], ch
    mov bp, [ds:bp-27612]
    movzx eax, byte [word 65328]
    ret
x243:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x244:
    db 0x66, 0xE9
    dd 0x4B1AC
    times 16 db 0xCC
x245:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [fs:di-19171]
    lea esp, [esp-4]
    cmp cx, [si+23792]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    jle short x246
x246:
    int 49
    dw 0x8D5
    push word b86
    ret
    times 10 db 0xCC
b86:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x247:
    db 0x66, 0xE9
    dd 0x48926
x248:
    xor ebp, -4096
    mov [gs:si+23775], di
    mov bh, [si+23804]
    push di
    call strict near x249
    jmp strict near x250
x249:
    sub [es:word 44847], cx
    or eax, [esp+567442406]
    or dl, [si+20100]
    ret 2
x250:
    int 49
    dw 0x8C5
    jmp strict near b87 + 0
b87:
    cli
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    add si, ax
    sti
    rol dh, 5
    mov edi, [fs:di-2785]
    fst qword [es:edi-2147438767]
    cli
    btr word [gs:di-4], 0
    sti
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ecx, word [ss:word 65521]
    mov cx, 5
x251:
    dec ax
    loop x251
    mov [di-32749], di
    mov [ss:di-16], edi
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
b88:
    int 56
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:di+12611]
    jmp strict near x253
x252:
    mov ebp, 49
    bts dword [ds:edi-2147438573], ebp
    cmp dl, [ds:bp+di+81]
    mov edx, [fs:bp+28947]
    add word [ds:bp+di-32], -100
    ret
x253:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp-50], bh
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x254:
    neg word [ss:dword 0x10000]
x255:
    add ax, [ds:bp+di+20447]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    adc ecx, [edx-12271]
    mov sp, 0xFFFE
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x256:
    popad
x257:
    mov sp, 0xE02A
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    fcomp qword [ds:bp+di-13326]
    fld qword [di+16402]
    mov sp, 2
x258:
    push dword [es:di+28473]
x259:
    mov sp, 0xE02A
    int 49
    dw 0x8D5
    jmp word 0x8000:b89
    times 12 db 0xCC
b89:
    push word 0xD734
    pop gs
    call word [fs:bp+12569]
    jmp strict near x261
x260:
    shld bx, cx, 4
    ret
x261:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:ebp+28955]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    lea dx, [bp+di+5971]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xor ebx, [es:di-8494]
    mov ebp, [fs:bp+20765]
x262:
    db 0x66, 0xE9
    dd 0x48D71
x263:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    jo strict near x264
    mov ebx, [gs:di+3247]
    mov cx, 0xFFFF
x264:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    push di
    call word [fs:di+29013]
    jmp strict near x266
x265:
    add di, [edi-2147459056]
    sar byte [es:bp-31107], 1
    test ecx, -4
    lock sub word [ds:bp+25183], 22383
    ret 4
x266:
    int 49
    dw 0x8D5
    push word b90
    ret
    times ((((0x1000 - 29 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 29 - ($ - $$)) & 0xFFF) : 0) nop
b90:
    mov cx, 0xFFFF
    mov dx, 0
    div cx
    int 54
    fadd st0, st0
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [ebp+65523]
    call strict near x267
    jmp strict near x268
x267:
    dec ebx
    pop dx
    jmp dx
x268:
    pop ax
    pop bx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:bp+3267], dl
    add esp, [fs:bp+29016]
    push word [gs:bp+3247]
    pop word [bp-8]
    jns short x269
    mov word [es:ebp+40746], 3123
x269:
    call strict near x270
    jmp strict near x271
x270:
    sub [gs:ebp+ebp*4+7402], ebp
    ret
x271:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    lgs si, [fs:bp+29020]
    fnclex
    fldcw word [fs:si+12622]
    fldz
    fldz
    fdivp st1, st0
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lock cmpxchg [gs:ebp+ebp*8+59396], al
    sbb cl, [bp+si-16413]
    fxch st1
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:word 12640]
    int 49
    dw 0x8D5
    jmp word [fs:word 29029]
b91:
    mov ebx, [si-16530]
    mov eax, 0xAF30
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov sp, 0xFFFF
x272:
    pop ax
x273:
    mov sp, 0xC000
    push bx
    call strict near x274
    jmp strict near x275
x274:
    or dx, 1
    mov bp, 0x92
    mov edx, 0x7F30
    imul bx
    ret 2
x275:
    call word [fs:si+12631]
    jmp strict near x277
x276:
    or edi, 0x2000
    bsf edi, edi
    ret
x277:
    mov ecx, [ss:word 146]
    int 49
    dw 0x40
    jmp strict near b92 + 0
    times ((((0x1000 - 25 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 25 - ($ - $$)) & 0xFFF) : 0) nop
b92:
    mov esi, [ds:bp+140]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    and si, [ds:bp-128]
    mov di, [ds:ebp+65536]
    mov cx, 2
x278:
    dec word [word 40980]
    mov edx, [ss:word 40957]
    loop x278
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [dword 49170]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [dword 8192]
    frstor [word 8192]
    mov edi, 0xFF20
    mov ecx, 27
    mov eax, 0x7BA7CB62
    a32 rep stosd
    int 49
    dw 0x8D4
    jmp word [fs:di+12765]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b93:
    int 56
    or bp, 1
    mov dx, [fs:di+29153]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x279:
    mov eax, cr2
x280:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 2
x281:
    mov ebp, [di-11993]
    mov [di+4], cx
    movzx ebp, word [di+2]
    loop x281
    sub si, [edi+edi*4-314794]
    int 56
x282:
    db 0x66, 0xE9
    dd 0x3F8DE
    times 10 db 0xCC
x283:
    lfs ax, [fs:di+12773]
    int 49
    dw 0x8D5
    jmp strict near b94 + 0
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
b94:
    int 54
    fld tword [es:di-20572]
    int 56
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x284:
    db 0x66, 0xE9
    dd 0x4652A
x285:
    enter 16, 0
    mov [ss:di-16414], esi
    leave
    lahf
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [di-6028]
    call word [fs:di+21001]
    jmp strict near x287
x286:
    mov dword [di+8892], -41
    sbb word [di], -35
    mov ecx, 1
    rcl ebx, cl
    test bp, dx
    ret
x287:
    call strict near x288
    jmp strict near x289
x288:
    int 56
    mov ax, 0xFF8C
    mov bx, 0x2282
    xlatb
    ret
x289:
    mov byte [word 8706], 65
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x290:
    db 0x66, 0xE9
    dd 0x42DF4
x291:
    mov ss, word [fs:edi-52725]
    mov esp, 0x4024
    push bx
    imul ebx
    int 49
    dw 0x801
    push word b95
    ret
b95:
    sub bx, [gs:di-6156]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    js strict near x292
    mov si, [fs:di+12817]
    mov dx, 0x95EC
x293:
    int 0x8
x294:
x292:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lea dx, [ecx+65419]
    sub cx, bx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x295:
    db 0x66, 0xE9
    dd 0x194AD
    times 7 db 0xCC
x296:
    int 49
    dw 0x8D5
    jmp strict near b96 + 0
    times 16 db 0xCC
b96:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x800C
    mov bx, 0xB010
    mov cx, 3
x297:
    mov ax, [si+8]
    mov [bx+8], ax
    movzx eax, byte [si-4]
    add si, 12
    add bx, 16
    dec cx
    jnz strict near x297
    xchg edx, [bx+di-12124]
    mov [word 55027], dh
    mov [es:edi-12384], eax
    mov si, [word 45119]
    mov [edi-24851], bl
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x298:
    push dword 5
x299:
    mov sp, 0x4022
    mov dx, 0x900E
    int 49
    dw 0x8D4
    jmp word [fs:bx+di-15916]
    times 1 db 0xCC
b97:
    mov si, 0x8F31
    mov di, 0x8F33
    mov cx, [fs:bx+si-3535]
    es rep movsd
    push dword 1040622381
    mov cx, 5
x300:
    mov [si-19543], si
    mov [di-16419], di
    dec ax
    loop x300
    mov ax, [si+16]
    fnclex
    fldcw word [fs:si-7821]
    fldz
    fldz
    fdivp st1, st0
    inc di
    fxch st1
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:word 12711]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fadd qword [edi+2]
    mov bp, 0x9071
    int 49
    dw 0x8D4
    jmp word far [fs:si-16008]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b98:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x301:
    arpl bx, bx
    times 14 db 0xCC
x302:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x9030
    mov si, 0x5010
    mov di, 0xFF35
    mov cx, [fs:si-15971]
    std
    rep movsd
    cld
    cmp ecx, -59
    jbe strict near x303
    dec ebp
    mov ebp, [edi-60410]
x303:
    int 49
    dw 0x8D5
    mov di, b99
    jmp di
b99:
    fdiv dword [si+64]
    mov si, 0xE006
    mov di, 0xCF26
    mov cx, 9
    repe scasb
    rcr ax, 2
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x900C
    mov bx, 0x9008
    mov cx, 5
x304:
    movzx eax, byte [si]
    fild word [si]
    fistp dword [bx+8]
    add si, 12
    add bx, 16
    dec cx
    jnz strict near x304
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [bx+si+28612]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fcos
    fstp st0
    int 49
    dw 0x8D4
    jmp word far [fs:si-7833]
    times 17 db 0xCC
b100:
    int 54
    fldz
    fstp st0
    lea esp, [esp+8]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [bx+si+28602]
    fxtract
    fstp qword [bx+20440]
    fstp dword [bx-15]
    cmp di, [word 36952]
    mov gs, word [fs:bx-7845]
    int 49
    dw 0x8D5
    push word b101
    ret
    times 5 db 0xCC
b101:
    mov ecx, [dword 24594]
    movzx eax, cl
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x4026
    db 0x66
    enter 32, 2
    adc di, dx
    db 0x66
    leave
    mov ah, 211
    sahf
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xBFFC
    mov di, 0x8E01
    mov cx, 4
    rep movsd
    int 49
    dw 0x8D5
    jmp strict near b102 + 0
    times 6 db 0xCC
b102:
    or bp, 0x1000
    bsr bp, bp
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:di-23641]
    lock xor word [gs:bx+si-23677], 32739
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0xA000:x305
    jmp strict near x306
x305:
    test dh, cl
    retf
x306:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xFFE
    xchg sp, si
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 2743
    bts word [bx-20526], di
    int 49
    dw 0x1
b103:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [es:dword 59879]
    mov sp, [fs:bx-32414]
    push bp
    mov dx, [ss:si+28628]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    fcom dword [bx+si-31661]
    fnstsw ax
    and ax, 0xFDFF
    push word 0xF000
    pop fs
    mov edx, 0x4066
    movzx ecx, word [es:bx-4393]
    mov [bx-28746], di
    int 49
    dw 0x8C5
    jmp strict near b104 + 0
    times 20 db 0xCC
b104:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fst dword [bx+si-16422]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    fcom qword [edx+edx*4-31528]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    lea ebp, [bx-20528]
    fxam
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    add bp, bx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x765A
    mov ch, [gs:si+32740]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xB90B
    pop ds
    int 49
    dw 0x8D5
    jmp strict near b105 + 0
b105:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [bx+si-16414]
    mov edi, [word 36953]
    lgs esi, [fs:bp+si+31516]
    rcl dx, 6
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    adc ebp, [bx-6658]
    fldpi
    fcos
    fstp st0
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xD050
    mov si, 0xAF54
    mov cx, 5
x307:
    xor [di+4], ax
    push word [di+1]
    pop word [si+4]
    mov word [si+1], 0x55
    add di, 1
    add si, 4
    dec cx
    jnz strict near x307
    int 49
    dw 0x8D4
    push word 0x8000
    push word b106
    retf
b106:
    lgs di, [fs:di+24909]
    mov bp, [fs:word 12713]
    mov sp, 1
x308:
    push di
x309:
    mov sp, 0xAFFA
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    add esp, -40954
    push word 36
    mov cx, 1
    rcr ah, cl
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov es, word [fs:bx-24237]
    int 49
    dw 0x8D5
    jmp word [fs:si-32186]
    times 14 db 0xCC
b107:
x310:
    ltr di
x311:
    mov esp, [fs:bx-7848]
    push esp
    pop ebp
    jo strict near x312
    and [bx+si-28521], ecx
    mov ah, [bx+si-28523]
x312:
    mov eax, 134
    bound eax, [fs:bx-32420]
    cmp ax, [gs:bx-32202]
    mov ax, 0xAFED
    int 49
    dw 0x8D5
    push word b108
    ret
    times 3 db 0xCC
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b108:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 1
    sar dx, cl
    push dword 0x3A47
    popfd
    int 56
x313:
    db 0x66, 0xE9
    dd 0x1E6FC
x314:
    int 56
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    fabs
    int 49
    dw 0x8D5
    jmp strict near b109 + 0
    times 9 db 0xCC
b109:
    ficom dword [eax+8036]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    lfs ebx, [fs:ecx+12731]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:bx+si-15575]
    lea esp, [esp-1]
    mov bp, [word 40784]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi], cx
    mov [bx+si-32615], cx
    push word [ecx+44887]
    pop word [bx+si-32354]
    mov bp, dx
    jno strict near x315
    lea esi, [bx+si+30064]
    mov [gs:bx-32525], ax
x315:
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0xBF403, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0xCDDCE, 0xFFFFF, 0xF3, 0xC
    DESC 0xD615D, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xC4322, 0xFFFFF, 0xF3, 0xC
    DESC 0xBD9BE, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC99D7, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0xCB378, 0xFFFFF, 0xF3, 0xC
    DESC 0xD0C51, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xE0000, 0xFFFF, 0xF3, 0x0
    DESC 0xC0000, 0xFFFF, 0xF2, 0x0
    DESC 0xD0000, 0xFFFF, 0xF2, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF2, 0x0
    DESC 0xE0010, 0xFFFF, 0xF3, 0x0
    DESC 0xC8000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0031, 0xFFFF, 0xF3, 0x0
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
    dd 0x00780000, 0x0000E500
fttab:
    dw x4, x5
    dw x6, x7
    dw x8, x9
    dw x18, x19
    dw x21, x22
    dw x23, x24
    dw x27, x28
    dw x30, x31
    dw x33, x34
    dw x37, x38
    dw x40, x41
    dw x43, x44
    dw x45, x46
    dw x47, x48
    dw x49, x50
    dw x52, x53
    dw x55, x56
    dw x60, x61
    dw x64, x65
    dw x68, x69
    dw x70, x71
    dw x74, x75
    dw x79, x80
    dw x81, x82
    dw x87, x88
    dw x89, x90
    dw x91, x92
    dw x95, x96
    dw x97, x98
    dw x99, x100
    dw x101, x102
    dw x107, x108
    dw x109, x110
    dw x112, x113
    dw x118, x119
    dw x122, x123
    dw x124, x125
    dw x126, x127
    dw x131, x132
    dw x133, x134
    dw x135, x136
    dw x137, x138
    dw x139, x140
    dw x141, x142
    dw x145, x146
    dw x149, x150
    dw x153, x154
    dw x156, x157
    dw x158, x159
    dw x164, x165
    dw x167, x168
    dw x169, x170
    dw x172, x173
    dw x176, x177
    dw x180, x181
    dw x184, x185
    dw x189, x190
    dw x195, x196
    dw x197, x198
    dw x200, x201
    dw x202, x203
    dw x204, x205
    dw x206, x207
    dw x209, x210
    dw x211, x212
    dw x213, x214
    dw x218, x219
    dw x220, x221
    dw x222, x223
    dw x224, x225
    dw x226, x227
    dw x228, x229
    dw x230, x231
    dw x232, x233
    dw x235, x236
    dw x240, x241
    dw x244, x245
    dw x247, x248
    dw x254, x255
    dw x256, x257
    dw x258, x259
    dw x262, x263
    dw x272, x273
    dw x279, x280
    dw x282, x283
    dw x284, x285
    dw x290, x291
    dw x293, x294
    dw x295, x296
    dw x298, x299
    dw x301, x302
    dw x308, x309
    dw x310, x311
    dw x313, x314
ktab:
    times 35 db 0
    dw 0xAB84
    dw 0xC800
    dd 0
    dw 0x35F
    dw 0x37F
    times 4048 db 0
    dw 0x5155
    dw x2
    dw 0xFFFE
    dw 0xCA66
    dw 0x49A4
    dw 0xEFFF
    dw b6
    dw 0x9000
    dw 0x8003
    dw x16
    dw 0xA000
    times 3 db 0
    dw b10
    dd 100
    dd 199
    dw 0x75D8
    dw 0x983
    times 3 db 0
    dw 0xF00C
    dw 0xC400
    dw 0x25E8
    dd 7
    dw x57
    dw x62
    dw b19
    dd 0x525A
    dw 0xF000
    times 1 db 0
    dw 0x5D8
    dw 0xF000
    dw b20
    dd 0xB544
    dw 0xA5DD
    dw 0xF000
    dw 0x47F0
    dw 0xC800
    times 3 db 0
    dd 0xB467
    times 3 db 0
    dw 0x5000
    dw b27
    dw 0xB000
    dw x77
    dw 0x9000
    times 3 db 0
    dw x83
    dw b30
    dw 0x9000
    dw 0xB703
    dw 0xEFFE
    dd 0x3000
    dw 0xF000
    times 2 db 0
    dw x93
    dw 0xDFFD
    dw 0x17AC
    dw 0x35F
    times 2 db 0
    dw 0x37F
    times 2 db 0
    dw 0xFFFF
    dw 0x77F
    dw b37
    dw 0x8A1A
    times 2 db 0
    dw x116
    dw x120
    dw 0xB000
    times 3 db 0
    dw 0xEFFE
    times 3 db 0
    dw b39
    times 1 db 0
    dw 0x37E
    dw 0x37F
    times 1 db 0
    dw 0x37F
    times 2 db 0
    dw 0x965
    times 1 db 0
    dw 1
    dw 0xE022
    dw 100
    dw 199
    times 3 db 0
    dd 0x8FF8
    dw 100
    dw 199
    dd 0x2004
    times 3 db 0
    dw 0x9636
    times 3 db 0
    dw 0x800
    dw 0xC800
    dd 0xDE2D2FFC
    dw 0x37F
    times 1 db 0
    dw 0xDEDF
    dw 0xB002
    times 1 db 0
    dw 0xB006
    times 2 db 0
    dd 0xB00A
    dw b67
    dw 64
    dd 0xDE2D600C
    dw 0x3FFE
    dw 0xC401
    dw 2
    dw 0x8737
    dw 0xBA0D
    dw 0x7908
    dw b73
    times 1 db 0
    dw 2
    times 2 db 0
    dd 0xDE2D0FFE
    times 3 db 0
    dd 0xDE2D4000
    times 2 db 0
    dd 0x8F2E
    dw 0xE020
    dw 0x37E
    dw 0x37F
    dw 0xFFFF
    dw 4
    times 3 db 0
    dw 0x92FE
    times 3 db 0
    dw 0x0
    dw 0xF000
    dd 100
    dw 0x0
    dw 0xC7FF
    dw b85
    dw 0x35F
    dw 0x37F
    dw 0x37F
    dw 0x5C1E
    dd 0x7FFFFFFF
    times 3 db 0
    dw x252
    dd 0xFFFF
    times 2 db 0
    dw x260
    dw 0x890E
    dd 0xFFFFFFFE
    times 2 db 0
    dw x265
    dd 0xFFFFDFD2
    dw 0x4010
    dw 0xC988
    dw 0x37E
    dw 0x37F
    times 3 db 0
    dw b91
    dw x276
    dw b93
    times 2 db 0
    dw 0xFF0C
    times 2 db 0
    dw 0xFF8F
    dw 0xEFFE
    dw x286
    dw 0xE000
    dd 0x4024
    dw 0x0
    times 1 db 0
    dw b97
    dw 64
    dw 0x37E
    times 1 db 0
    dw 0x37F
    dw b98
    dw 0xB000
    dw 1
    dw b100
    dw 0xA000
    dw 0xC001
    times 3 db 0
    dw 0x45A2
    dw 0xAFFC
    dd 0x80
    dw 0xD45D
    dw 0xD055
    dw 0xDD38
    times 3 db 0
    dw 0xFFFF
    dw 0xC001
    times 1 db 0
    dw b107
    dd 0xEB3A
    dd 100
    dd 199
    dd 0x9F51
    dw 0xEFFE
    dw 0xBFFC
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
    mov dword [NIDT + 3 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 4 * 8], 0x00080000 + h0i
    mov dword [NIDT + 4 * 8 + 4], 0x0000EF00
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
    mov ecx, 74
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, KPHY
    mov ecx, 1137
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x67EA04C9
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
    mov dword [TSSA + 0x24], 0x3202
    mov dword [TSSA + 0x38], 0xF8E00
    mov dword [TSSA + 0x48], 0x5B
    mov dword [TSSA + 0x4C], 0x53
    mov dword [TSSA + 0x50], 0x5B
    mov dword [TSSA + 0x54], 0x5B
    mov dword [TSSA + 0x58], 0x5B
    mov dword [TSSA + 0x5C], 0
    mov dword [TSSA + 0x60], 0x80
    mov dword [TSSA + 0x64], 0x00680000
    mov dword [TSSA + 0x28], 0xF934030F
    mov dword [TSSA + 0x2C], 0xD360274B
    mov dword [TSSA + 0x30], 0xA27C95E4
    mov dword [TSSA + 0x34], 0x49F6197D
    mov dword [TSSA + 0x3C], 0x34B504E7
    mov dword [TSSA + 0x40], 0x24689073
    mov dword [TSSA + 0x44], 0xF8F0EB38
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
    mov dword [TSSC + 0x38], 0xF8A00
    mov dword [TSSC + 0x48], 0x5B
    mov dword [TSSC + 0x4C], 0x53
    mov dword [TSSC + 0x50], 0x5B
    mov dword [TSSC + 0x54], 0x5B
    mov dword [TSSC + 0x58], 0x5B
    mov dword [TSSC + 0x5C], 0
    mov dword [TSSC + 0x60], 0
    mov dword [TSSC + 0x64], 0x00680000
    mov dword [TSSC + 0x28], 0x62268E6E
    mov dword [TSSC + 0x2C], 0x70395530
    mov dword [TSSC + 0x30], 0x2C4A0439
    mov dword [TSSC + 0x34], 0x427F939D
    mov dword [TSSC + 0x3C], 0xB5F832B2
    mov dword [TSSC + 0x40], 0x7F7B6DA5
    mov dword [TSSC + 0x44], 0x157B9253
    mov eax, cr3
    mov [TSSB + 0x1C], eax
    mov dword [TSSB + 0x60], 0x80
    mov edi, 0x80
x316:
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
    jb x316
    mov edi, 0xC0
x317:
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
    jb x317
    mov edi, 0xE0
x318:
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
    jb x318
    mov edi, 0xF0
x319:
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
    jb x319
    mov edi, 0x27
x320:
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
    jb x320
    mov edi, 0xF8
x321:
    mov eax, edi
    sub eax, 0xF8
    and eax, 0x0
    shl eax, 12
    add eax, 0x46207
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0xF9
    jb x321
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xD000
    push dword 0xF000
    push dword 0xC348
    push dword 0xC7FF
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
