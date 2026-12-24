; p2i_rpg14: random virtual-8086 code whose pages keep vanishing, with task switches, 14 of 21: every block's registers, flags and memory. The words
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 19, 110 blocks, at most 11 pages there
VHCS  equ 0x8000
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
BITS 32
tka:
    add eax, [ds:dword 0xD1E67]
    add [ds:dword 0xF8039], eax
    bswap ebx
    xadd [ds:dword 0xF824D], eax
    imul eax, [ds:dword 0xF82F7]
    movzx esi, word [ds:dword 0xF82B2]
    not esi
    fild dword [ds:dword 0xF82B2]
    fistp dword [ds:dword 0xF8250]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    push dword [ds:dword 0xF828F]
    add ebx, [esp]
    pop dword [ds:dword 0xF828F]
    push dword [ds:dword 0xF8279]
    add ecx, [esp]
    pop dword [ds:dword 0xF8279]
    xadd [ds:dword 0xF82CC], eax
    fild dword [ds:dword 0xF82CC]
    fistp dword [ds:dword 0xF81BB]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    add esi, [ds:dword 0xF8268]
    add ebx, [ds:dword 0xC516D]
    push dword [ds:dword 0xF837E]
    add edx, [esp]
    pop dword [ds:dword 0xF837E]
    xadd [ds:dword 0xF8206], ecx
    sub edx, [ds:dword 0xF83A8]
    fild dword [ds:dword 0xF83A8]
    fistp dword [ds:dword 0xF8304]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    add ebp, [ds:dword 0xC539F]
    xor eax, [ds:dword 0xF8030]
    rol eax, 13
    bswap edx
    movzx edi, word [ds:dword 0xF834B]
    not edi
    rol ebx, 26
    add esi, [ds:dword 0xCB9DA]
    int 58
    iretd
    push dword tka + 0x10000
    ret
tkb:
    xor esi, [ds:dword 0xF81FE]
    xor ebx, [ds:dword 0xF83D0]
    add eax, [ds:dword 0xDADA6]
    push dword [ds:dword 0xF824C]
    add esi, [esp]
    pop dword [ds:dword 0xF824C]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x426C489C
    add [ds:dword 0xF82B7], ebx
    imul eax, [ds:dword 0xF8282]
    xor ecx, [ds:dword 0xF83A3]
    xor ebx, [ds:dword 0xF811B]
    add eax, [ds:dword 0xC3057]
    bswap eax
    add [ds:dword 0xF80EC], ebp
    fild dword [ds:dword 0xF80EC]
    fistp dword [ds:dword 0xF8026]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x426C489C
    add [ds:dword 0xF831E], esi
    push dword [ds:dword 0xF808D]
    add ebx, [esp]
    pop dword [ds:dword 0xF808D]
    push dword [ds:dword 0xF8352]
    add ebx, [esp]
    pop dword [ds:dword 0xF8352]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x426C489C
    xor ebp, [ds:dword 0xF8333]
    lea edi, [edi+eax*2+2607]
    push dword [ds:dword 0xF800D]
    add eax, [esp]
    pop dword [ds:dword 0xF800D]
    add ebp, [ds:dword 0xC5FF2]
    bswap esi
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x426C489C
    rol edi, 6
    rol eax, 5
    sub esi, [ds:dword 0xF831B]
    rol ecx, 5
    movzx ebx, word [ds:dword 0xF8002]
    not ebx
    add edx, [ds:dword 0xDE8AB]
    add eax, [ds:dword 0xC3CC6]
    xadd [ds:dword 0xF83E8], ebp
    fild dword [ds:dword 0xF83E8]
    fistp dword [ds:dword 0xF81BB]
    int 58
    jmp dword 0x73:0x426C489C
    push dword tkb + 0x20000
    ret
lstart:
BITS 16
b0:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x1:
    pop di
x2:
    mov sp, 0x8000
    dec word [gs:word 28415]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 56
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    or word [es:word 36913], 0x10
    bsf cx, [es:word 36913]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    add ax, 16384
    fnclex
    fldcw word [fs:word 12688]
    fldz
    fldz
    fdivp st1, st0
    mov ah, [es:word 36916]
    fst dword [es:word 36913]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:word 12690]
    int 49
    dw 0x8D5
    mov ax, b1
    jmp ax
b1:
    mov cx, 0xBBBC
    mov es, cx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fld dword [gs:word 36619]
    mov sp, 3
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x3:
    push ecx
    times 9 db 0xCC
x4:
    mov sp, 0x8000
    mov cx, 5
x5:
    cmp [dword 6750], di
    mov [word 10847], ch
    loop x5
    fist dword [gs:word 40712]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 50
    jle short x6
x7:
    cmpxchg [gs:dword 0x10000], bl
    times 10 db 0xCC
x8:
x6:
    mov dx, 0xA44
    mov eax, 0x1A5C
    int 49
    dw 0x8D5
    jmp strict near b2 + 0
    times 18 db 0xCC
b2:
    xchg ah, [es:word 54328]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    adc bp, [es:word 46143]
    cli
    sti
    not ax
    adc [gs:word 24318], di
    int 54
    fistp qword [word 10850]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xDFFD
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 49
    dw 0x8D5
    jmp word 0x9000:b3
    times 1 db 0xCC
b3:
    int 56
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:dword 16751]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    fldl2e
    pushfd
    popfd
    mov dh, [gs:si+25762]
    jcxz x9
    dec ebx
x9:
    push esp
    pop edx
    ja strict near x10
    mov cx, [es:si-1574]
    or bp, [es:word 46152]
    mov [dword 6744], si
x10:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xC800
    mov ss, si
    mov esp, 0x39CEA008
    pop bp
    mov sp, [fs:si+31090]
    push dx
    mov bp, [ss:edx+16398]
    pop cx
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    jmp strict near b4 + 0
    times 5 db 0xCC
b4:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp+2]
    sbb [si+16992], di
    mov di, 0x1A62
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp word 0xA000:b5
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b5:
    push word 5771
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    lds ax, [fs:edx-16012]
    or bx, 0x2
    bsf bp, bx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [di-22640]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    pop word [ss:si+11727]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    btc dword [ss:si+12272], 23
    mov sp, 3
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x11:
    push esi
x12:
    mov sp, 0xC012
    btc ax, 0
    lea esi, [dword 49741]
    rol word [ss:di+23053], 3
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x13
    jmp strict near x14
x13:
    sub edi, [esi+esi*2-111759]
    inc dword [si-4093]
x15:
    db 0xD4, 0
x16:
    ret
x14:
    int 49
    dw 0x0
    jmp word 0xB000:b6
b6:
    add ebx, 0
    adc dl, bl
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push bx
    pop bp
    fstp dword [si]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [si-1]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fld tword [ss:si-16983]
    pop dword [ss:si-25938]
    fnclex
    fldcw word [fs:si-24789]
    fldz
    fldz
    fdivp st1, st0
    mov [si+16], eax
    or word [ss:si+32179], -101
    push esp
    pop eax
    fst dword [si-20479]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:si-16595]
    int 49
    dw 0x8C5
    jmp word 0x8000:b7
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
b7:
    mov si, [ss:si+1443]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sub word [word 49744], 9056
    push word 0xD84A
    pop es
    mov [ss:word 49154], bh
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    add [es:word 25424], bp
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov sp, 1
x17:
    call strict near $ + 40
x18:
    mov sp, 0xC016
    int 49
    dw 0x8D5
    mov cx, b8
    jmp cx
    times 16 db 0xCC
b8:
    fisub word [ss:word 18416]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xCC9F
    mov ds, bp
    mov bx, 0x3FD
    xlatb
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x42A6
    mov cx, 0x409
    int 49
    dw 0x8D5
    jmp word 0xB000:b9
b9:
    sbb bx, 1
    mov bx, 0x8F72
    mov [ds:bp+si+13277], si
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, -28726
    lea esp, [esp-8]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lds dx, [fs:esi+7894]
    mov cx, [si+11608]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    lgs ecx, [fs:bx+si-28824]
    sub di, 4096
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xDFF0
    mov ss, di
    mov esp, 0x1124
    pushfw
    popfw
    lea esp, [esp-1]
    int 49
    dw 0x8D5
    push word 0x32C7
    push word 0x9000
    push word b10
    iretw
b10:
    sbb dword [bx-3962], 1259083040
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:word 2914], bx
    mov ax, [ds:bp+di-15505]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    rol ah, 1
    mov si, 0xFFF
    mov bx, 0x5100
    mov cx, 3
x19:
    inc dword [bx]
    add si, -4
    add bx, 4
    dec cx
    jnz strict near x19
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 1
x20:
    mov word [ds:esi+esi*2-8163], 4338
    loop x20
    int 49
    dw 0x0
    jmp strict near b11 + 0
b11:
    push word 0xEE0D
    pop fs
    add esi, 0
    jle short x21
    test [si-16371], ebx
x21:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x22:
    push ax
x23:
    mov sp, 0x1123
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    cmp ebp, eax
    pushfw
    popfw
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fmul dword [si+20739]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 136
    sahf
    call word [fs:bp-32089]
    jmp strict near x25
x24:
    neg byte [esi+11524]
    ret
x25:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 49
    dw 0x8D5
    jmp word far [fs:bp+25257]
    times 22 db 0xCC
b12:
x26:
    db 0xD4, 0
x27:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:esi*4-4224]
    mov [ds:bp+256], bx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0
x28:
    bound bx, [fs:bp+si-2667]
x29:
    not word [esi+esi*2-106714]
    fnclex
    fldcw word [fs:bp+25271]
    fldpi
    fldpi
    fmulp st1, st0
    mov [ds:bp+si+13032], dx
    lea cx, [bp+di+8348]
    fldcw word [fs:esi-24003]
    fstp st0
    fnclex
    fldcw word [fs:di+28522]
    dec word [gs:esi-36123]
    fcom dword [gs:bx+di-8177]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    sbb edi, [es:bx+11101]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xCCAF
    int 49
    dw 0x8D5
    jmp word [fs:bx-28836]
b13:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    mov ax, [es:esi-16796]
    pop bx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    mov ebp, 0x1141
    enter 0, 2
    dec di
    leave
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    jp strict near x30
    cmp cl, dh
    mov cx, 0xCD23
    setnz byte [ds:bp+20157]
x30:
    and bp, 4096
    push ax
    pop cx
    mov si, 0x9001
    mov di, 0x1AE0
    mov cx, 64
    rep stosw
    push ebp
    mov word [gs:bp+di+3216], 29818
    push dword 97
    int 49
    dw 0x8C5
    jmp strict near b14 + 0
b14:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xE8B9
    mov di, 0x4B61
    mov cx, 100
    rep movsw
    int 54
    fldpi
    fsin
    fstp st0
    mov cx, 3
x31:
    movzx edx, byte [gs:bx+di+10048]
    and si, [gs:bp+di-21561]
    loopne x31
    call word 0xA000:x32
    jmp strict near x33
x32:
    mov dx, [gs:ebp-4092]
    xor dx, -105
    retf
x33:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    ja short x34
    lea si, [word 4092]
x34:
    mov bx, 0x3F88
    mov si, 0x7FFF
    mov cx, 40
x35:
    shl word [si], 1
    mov al, [bx-4]
    add bx, 4
    add si, 4
    dec cx
    jnz strict near x35
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [es:word 6988]
    mov ecx, 0x4028
    frstor [es:bx+di-28933]
    mov di, 0x1B4C
    mov cx, 27
    mov eax, 0x1
    rep stosd
    int 49
    dw 0x8D4
    push word 0x3A82
    push word 0xB000
    push word b15
    iretw
    times ((((0x1000 - 46 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 46 - ($ - $$)) & 0xFFF) : 0) nop
b15:
    or bx, -109
    sbb edi, [es:bx+si-13570]
    jo short x36
    push ebx
    pop ebp
x36:
    sub edx, [bx+si+32481]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ds, word [fs:si-12607]
    lahf
    int 56
    int 56
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-4]
    int 49
    dw 0x8D5
    jmp word 0x8000:b16
b16:
    mov [bx+si+8704], ebx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int3
    jz strict near x37
    sub cx, 1
    dec word [bx-17259]
x37:
    mov si, 0xC031
    mov ss, si
    mov sp, 0xBCF4
    push si
    pop ax
    lfs bp, [fs:bx+si+28534]
    mov [ss:bx+si+19724], di
    int 49
    dw 0x8D5
    push word b17
    ret
b17:
    push dx
    mov bp, [gs:bp+si+22]
    pop bx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fldcw word [fs:si-20443]
    lea si, [si+12]
    fstp dword [si+12]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x1D50
    mov bx, 0x2C4C
    mov cx, 2
x38:
    inc word [bx]
    add [bx+1], ax
    add si, 8
    add bx, 4
    dec cx
    jnz strict near x38
    cmp esi, esi
    sbb word [gs:bx+si+26192], -31
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ax, ax
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:bx+si-6492]
    mov sp, 0xFFFE
x39:
    iretd
    times 13 db 0xCC
x40:
    mov sp, 0xBCF4
    int 49
    dw 0x8D5
b18:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push word [bx+12]
    test bx, 1
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [es:bx-240]
    lea esp, [esp-1]
    int 49
    dw 0x8C5
    jmp word 0xA000:b19
b19:
    mov bx, [gs:bx+939]
    int 56
    mov bh, [dword 40015]
    adc bl, ch
    movsx esi, word [word 27732]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x41
    cmp dword [word 44116], -2
x41:
    jle strict near x42
    mov al, [esp-8201]
    mov byte [word 60494], 85
x42:
    int 49
    dw 0x8D5
b20:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ecx, byte [es:dword 25424]
    mov si, 0x2C5B
    mov di, 0x3B64
    mov cx, 3
    std
    rep movsd
    cld
    mov dx, [es:word 14711]
    adc word [si-28671], 72
    popaw
    push dword 0x3243
    popfd
    fild word [word 24888]
    int 49
    dw 0x8D5
    mov si, b21
    jmp si
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b21:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    pop word [ds:dword 44144]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-1]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ebx, byte [gs:word 28672]
    lea ebx, [word 11106]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    dec dx
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    and bl, [ebx+4334]
    int 49
    dw 0x8C5
    mov bp, b22
    jmp bp
    times 11 db 0xCC
b22:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:word 15199], ax
    mov [es:word 7010], si
    mov sp, 1
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x43:
    push word [word 46188]
x44:
    mov sp, 0xBD02
    sub si, [es:word 11104]
    mov cx, 0xFFFF
    mov bx, 0xFC1D
    mov di, 0x3C4C
    mov cx, 17
x45:
    movzx eax, byte [bx]
    add bx, 12
    add di, 16
    dec cx
    jnz strict near x45
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    int 49
    dw 0x8D4
    jmp word 0x8000:b23
b23:
    jo short x46
x47:
    db 0xD4, 0
    times 7 db 0xCC
x48:
x46:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 1
    shl word [es:bx+8346], cl
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, bp
    jecxz x49
    mov [es:bx+di+281], ax
x49:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov [es:di-12797], di
    fldcw word [fs:dword 4189]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [bx+di+793]
    int 49
    dw 0x8C5
    mov bp, b24
    jmp bp
b24:
    lea edx, [esp-37282]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [bx-4217], 0xA94ECECF
    xor edx, edx
    div dword [edx+60528]
    bswap esi
    call word [fs:bx+13174]
    jmp strict near x51
x50:
    shrd dx, ax, 6
    ret
x51:
    push edx
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    pop bp
    pop bp
    pop di
    pop cx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x3C38
    mov si, 0xDC4C
    mov cx, 8
x52:
    mov [si+4], al
    mov [si], al
    add bx, 12
    add si, 16
    dec cx
    jnz strict near x52
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xCC4C
    mov di, 0xEC1D
    mov cx, 17
x53:
    xor [bx], ax
    add ax, [bx+4]
    add bx, 4
    add di, 4
    dec cx
    jnz strict near x53
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    imul ecx, [bx+di+13292]
    sbb dx, 16384
    int 49
    dw 0x8D5
    jmp word 0xA000:b25
b25:
    mov di, [fs:bx+si-22779]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    inc ax
    int 56
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0x67C4266E
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [word 56408], 0x1
    xor dx, dx
    div word [bx+di-5798]
    int 49
    dw 0x0
    mov ax, b26
    jmp ax
b26:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    inc dword [es:bx+si-26124]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x54:
    xor [ss:di+9862], di
    xchg ax, [word 56396]
    loope x54
    lea si, [bx+di+16466]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    xor ch, ch
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fmul dword [bx+2]
    int 56
    mov cl, 10
    sar word [bx-31847], cl
    call strict near x55
    jmp strict near x56
x55:
    mov byte [ss:bx+18268], 9
    mov ax, 0x7F
    sub [bx+di+16465], di
    mov ax, 0x8773
    ret
x56:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 32768
x57:
    bound dx, [fs:di+2549]
    times 19 db 0xCC
x58:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:edi-1740903943]
    fldz
    fldz
    fdivp st1, st0
    bts dword [bx+12], 5
x59:
    hlt
    times 6 db 0xCC
x60:
    mov edi, 0x8C50
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bx+si+12425]
    popad
    int 49
    dw 0x1
    jmp word 0x8000:b27
    times ((((0x1000 - 45 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 45 - ($ - $$)) & 0xFFF) : 0) nop
b27:
    push di
    pop cx
    int 56
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 1
    rol bp, cl
    cmpxchg [ss:word 24313], si
    mov ecx, 0xFFFF
    mov edx, 0
    div ecx
    mov ecx, 1
    shl di, cl
    setge byte [ss:word 11504]
    fcom qword [word 27151]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push word [es:word 27520]
    clc
    int 49
    dw 0x8D5
    jmp word 0xA000:b28
b28:
    mov [gs:word 8188], si
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    or bh, ah
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fsubr dword [es:word 4002]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ecx+60493], ch
    mov dl, [es:ecx+19287]
    int 49
    dw 0x8C5
    jmp strict near b29 + 0
b29:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:ecx+ecx*8+4197]
    push word 11
    jnp strict near x61
    or ah, ch
x61:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    db 0xD5, 0x70
    mov esi, 0xEC4F
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xEC57
    push word 0xBA9C
    pop gs
    int 49
    dw 0xC4
    jz strict near b30 + 0
    jnz strict near b30 + 0
    times 16 db 0xCC
b30:
    lea bp, [esi-51001]
    mov cx, 9
x62:
    and word [ds:bp-128], -56
    mov di, [dword 9514]
    loopne x62
    mov cx, 1
x63:
    lock or [ds:bp+32353], bh
    loop x63
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xCC50
    mov di, 0x3B60
    mov cx, [fs:esp-40078]
    rep stosd
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [es:bp+si+17155]
    fxtract
    fstp qword [bp+si+7043]
    fstp dword [ds:bp-22670]
    int 49
    dw 0x8C5
    jmp word [fs:bp-5292]
    times 15 db 0xCC
b31:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x252E
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:dword 15196], bx
    jecxz x64
    xor edi, [es:si-28920]
x64:
    mov eax, 0xFFFFFFFF
    fild word [es:si+24335]
    fild word [es:word 2911]
    fprem1
    fstp st1
    fstp tword [esp-19088]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    sbb word [gs:bp+si+3504], 72
    mov esp, [fs:eax+20597]
    pop dx
    pop di
    pop dx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, [word 41146]
    mov sp, 1
x65:
    call strict near $ + 40
x66:
    mov sp, 0xACF4
    int 49
    dw 0x8D5
    jmp strict near b32 + 0
    times 17 db 0xCC
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b32:
    push word [word 15438]
    pop word [es:bp-2494]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x67
    jmp strict near x68
x67:
    imul dx
    mov [si+23361], bx
    ret
x68:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x69:
    in al, 0x40
x70:
    mov cx, 1
x71:
    sub [bp-6192], ax
    or [ds:bp+8], cx
    mov esi, [bp+21109]
    loopne x71
    push word [ds:bp-26831]
    push cx
    pop bp
    int 49
    dw 0x8C5
    jmp word far [fs:word 4219]
b33:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:word 4223]
    pop si
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:word 4227]
    jnc strict near x72
    xadd [word 48204], ecx
    int 56
x72:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    call word [fs:word 4231]
    jmp strict near x74
x73:
    sub dx, [ss:word 19700]
    not ax
    ret
x74:
    mov word [dword 62528], 4529
    dec dword [word 52304]
    imul byte [gs:word 46664]
    int 49
    dw 0x801
    mov bx, b34
    jmp bx
b34:
    add sp, 16386
    push esi
    mov ecx, [word 3148]
    movzx dx, byte [es:word 7008]
    mov cx, 3
x75:
    mov [es:word 6960], ah
    add si, bx
    loope x75
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xchg bh, [esp-32765]
    test word [word 11228], -93
    fld qword [esp-12292]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xDC50
    mov di, 0xEC4C
    mov cx, 3
x76:
    movzx eax, byte [bx+4]
    movzx eax, byte [bx-4]
    shl word [di-4], 1
    add bx, -4
    add di, 4
    dec cx
    jnz strict near x76
    mov sp, [fs:bx+di-22544]
    db 0x66
    enter 16, 0
    mov [bx+di-23624], ebx
    db 0x66
    leave
    int 49
    dw 0x8D4
    jmp word 0x9000:b35
b35:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    mov ch, [bx+4]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    ror dword [dword 56384], 21
    mov ebp, 0x1C50
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:bx-27574]
    fld1
    fldz
    fdivp st1, st0
    fst dword [bx+15427]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:di+9272]
    mov dx, 0x1C54
    fldz
    int 49
    dw 0xD5
    mov si, b36
    jmp si
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
b36:
    push ax
    push ax
    call word [fs:word 12434]
    jmp strict near x78
x77:
    mov di, 0xCED
    ret 4
x78:
    cdq
    cmc
    adc di, -50
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:bx+13393]
    jmp strict near x80
x79:
    not dword [ds:ebp+49142]
    ret
x80:
    push cx
    push bp
    call word [fs:bp+5192]
    jmp strict near x82
x81:
    add bh, [gs:bx-1532]
    lock xor [gs:word 30244], ebp
    test byte [es:bp-4336], 6
    mov bp, dx
    ret 4
x82:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    sub bp, [gs:word 50751]
    movsx ebp, word [es:word 27480]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x83:
    neg word [es:word 0xFFFF]
    times 15 db 0xCC
x84:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ecx, word [ss:word 15596]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    add esp, 49126
    pop dword [word 40013]
    int 49
    dw 0x8D5
    jmp word far [fs:dword 4250]
    times 15 db 0xCC
b37:
    mov dx, 0x7B62
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    jc strict near x85
    mov bx, 0x4BC2
    xlatb
x85:
    call strict near x86
    jmp strict near x87
x86:
    mov dword [word 3150], 1339447286
    sub bx, -4096
    neg dword [es:word 9249]
    mov dword [gs:word 54848], 435613902
    ret
x87:
    mov eax, [gs:word 28208]
    jno short x88
x89:
    bsf ax, [ds:dword 0x10004]
x90:
x88:
    mov ecx, 0xDC50
    int 49
    dw 0x8D5
    jc strict near b38 + 0
    jnc strict near b38 + 0
    times 22 db 0xCC
b38:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 1
    shr dl, cl
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, [fs:word 28833]
    push di
    pop dx
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xEC50
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, x91
    call bx
    jmp strict near x92
x91:
    mov [ds:bp+32624], ah
    ret
x92:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [dword 27728], 16
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x93:
    clts
x94:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xC031
    mov ss, bx
    mov esp, 0xDCF1
    dec si
    int 49
    dw 0x8D5
    jmp word 0x8000:b39
b39:
    mov ds, word [fs:bx+20595]
    mov dh, [ds:bp-15441]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    add [ss:bx+23741], bh
    sbb bx, [bx-20677]
    mov dword [es:dword 8374], 0xFFFF
    xor edx, edx
    div dword [es:bp+13414]
    and ax, [dword 63219]
    mov [es:bp+28717], dl
    mov esi, 0xB63
    mov edi, 0x22BC
    mov ecx, 4
    a32 es cmpsd
    int 49
    dw 0x8D5
    jmp word far [fs:bp+di+16790]
b40:
    inc word [bp+27775]
    adc [word 16383], dh
    lds bp, [fs:esi+25926]
    mov cx, 0x611B
    mov ss, word [fs:si+17741]
    mov esp, 0xDFEC
    db 0x66
    enter 8, 0
    mov [es:word 2375], edi
    db 0x66
    leave
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xC42E
    pop ds
    mov sp, [fs:word 28858]
    push bx
    pop di
    mov si, 46
    btr word [es:bp+si+15156], si
    call word far [fs:si+28814]
    jmp strict near x96
x95:
    cli
    and [ds:bp+si-17167], bp
    sti
    retf
x96:
    int 49
    dw 0x8C5
    push word 0x3A53
    push word 0xB000
    push word b41
    iretw
b41:
    lea cx, [bp+46]
    xor bp, si
    adc [es:bp+2876], edi
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    xor ecx, [ds:bp+si-46]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    or ebx, -121
    and ax, [word 60]
    int 49
    dw 0x8C5
    push word 0x3A17
    push word 0x9000
    push word b42
    iretw
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b42:
    jc strict near x97
    mov bx, 0x40FC
    xlatb
    and bx, -46
    and ecx, ecx
x97:
    db 0x66
    enter 4, 0
    mov [ds:ebp-17107], ebx
    db 0x66
    leave
    mov si, 0xAFF1
    xchg sp, si
    push ebx
    mov ebp, [bp+si+24526]
    pop esi
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    and si, [word 23872]
    mov eax, [es:word 14825]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [es:word 7007]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xFFFF
    mov edx, [fs:word 28864]
    fdivr dword [gs:word 38464]
    int 49
    dw 0x8C5
    jmp strict near b43 + 0
b43:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    shl esi, 1
    lea esp, [edx-15662]
    cli
    sti
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [word 15523]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, [word 57930]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x98:
    push dword [word 19776]
x99:
    mov sp, 0xFF6
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    sub bx, 2390
    int 49
    dw 0x8D5
    push word 0x3AD6
    push word 0xB000
    push word b44
    iretw
b44:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [word 27112], 21
    mov di, 0xBE20
    mov si, 0x9CA8
    mov cx, 40
x100:
    push dword [di+4]
    pop dword [si+1]
    inc dword [si]
    add di, 1
    add si, 4
    dec cx
    jnz strict near x100
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fstp tword [si+30918]
    int 50
    xadd [si+4], edx
    mov cx, 0xD000
    mov gs, cx
    mov bx, x101
    call bx
    jmp strict near x102
x101:
    das
    mov bx, 0x63EA
    xlatb
    mov dx, 0xBE48
    pop cx
    jmp cx
x102:
    mov word [bx+si+25566], 0x3
    xor dx, dx
    div word [si-14392]
    int 49
    dw 0x0
    push word 0xA000
    push word b45
    retf
    times 17 db 0xCC
b45:
    mov si, 0x6D20
    mov bx, 0x8E20
    mov cx, 8
x103:
    cmp [bx+8], ax
    shl word [bx+4], 1
    mov ax, [si]
    mov [bx-4], ax
    add si, 2
    add bx, 2
    dec cx
    jnz strict near x103
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x104:
    int 0xE
    times 15 db 0xCC
x105:
    fst qword [bx+si-21894]
    push dx
    mov si, x106
    call si
    jmp strict near x107
x106:
    sub edx, 49
    and [dword 48724], si
    mov bx, 0x8000
    ret 2
x107:
    int 56
    int 49
    dw 0x8C5
    push word 0x3A56
    push word 0xB000
    push word b46
    iretw
    times 16 db 0xCC
b46:
    mov cl, 1
    shl word [dword 48720], cl
    fist dword [di-15936]
    mov cx, 0xD140
    mov ds, cx
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [di-15944], cx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 2
x108:
    xor dl, [bx]
    loop x108
    int 49
    dw 0x8C5
    jmp strict near b47 + 0
b47:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [bx-9184]
    jnz short x109
    add si, [bx+16]
x109:
    les bp, [fs:bx-3900]
    mov si, 0x4BFC
    mov di, 0x3FFF
    mov cx, 100
    rep stosd
    pushaw
    popaw
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:bx+di+28473]
    push word 14637
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    and ecx, [bx+di-13719]
    mov cx, 3
    rcr byte [word 25584], cl
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    sub cx, cx
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    or ecx, 4
    int 56
    int 49
    dw 0x8C5
    jmp word [fs:bx-12086]
    times 11 db 0xCC
b48:
    mov sp, 0x4FFC
    push cx
    pop dx
    mov bx, 0x76D1
    xlatb
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x9FF3
    pop sp
    int 56
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    jl strict near x110
x110:
    cwd
    int 49
    dw 0x8C5
b49:
    add byte [bx-10953], 17
    mov sp, 0x6010
    push word -8
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    fcom dword [es:bp+si+18460]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    jbe strict near x111
    dec si
    add byte [bx+si-19579], 97
x112:
    lidt [si+20493]
x113:
x111:
    push cx
    mov bx, x114
    call bx
    jmp strict near x115
x114:
    sub di, 62
    adc dl, [ds:bp-20488]
    mov ecx, 1
    shr ebx, cl
    ret 2
x115:
    int 49
    dw 0x8C5
    jmp strict near b50 + 0
    times 17 db 0xCC
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b50:
    int 53
    push ax
    call word 0xB000:x116
    jmp strict near x117
x116:
    add [ecx+27646], di
    sbb ebx, -4
    dec byte [ds:bp+di+5114]
    add ecx, 113
    retf 2
x117:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp+32761], si
    mov di, 0x2C00
    mov bx, 0x1BFF
    mov cx, 2
x118:
    inc word [bx+8]
    mov [bx-4], al
    mov ax, [di]
    mov [bx+4], ax
    add di, 8
    add bx, 4
    dec cx
    jnz strict near x118
    mov dx, [ecx+ecx*4+7183]
    mov si, [fs:bx+5317]
    int 49
    dw 0x8D4
b51:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    btr word [ds:ecx*8+23544], 4
    push ebx
    mov ebx, [ss:word 24586]
    pop ecx
    push ax
    mov cx, [esp]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:bp+si+10437]
    int 49
    dw 0x1
    jmp word 0xA000:b52
b52:
    push di
    push di
    call word 0xB000:x119
    jmp strict near x120
x119:
    xadd [es:bp+di-26872], si
    adc si, [di+124]
    mov ebp, [di]
    retf 4
x120:
    adc dx, [di]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xE000
    pop ss
    mov sp, 0x6FFC
    mov [dword 19452], si
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:di-31761], cl
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x2C14
    pushaw
    popaw
    and si, [si+24555]
    int 54
    fistp qword [es:di-7186]
    mov di, [di]
    mov ecx, 6
    rcl word [es:word 28672], cl
    int 49
    dw 0xC5
    jmp word [fs:word 12499]
    times 13 db 0xCC
b53:
    mov ax, x121
    call ax
    jmp strict near x122
x121:
    mov byte [word 52224], 98
    lea si, [word 8184]
    ret
x122:
    fnstsw ax
    and ax, 0x38FF
    sbb dx, [si-17401]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:si+4317]
    mov esp, [fs:si-3179]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fldz
    mov [ecx+7500], ax
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [es:si+21181]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    btr word [ds:ecx*2+38531], 4
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    enter 16, 0
    mov [es:ecx+61758], esi
    leave
    int 49
    dw 0x1
    jmp strict near b54 + 0
    times 8 db 0xCC
b54:
    fnclex
    fldcw word [fs:si-3175]
    fld1
    fldz
    fdivp st1, st0
    fxch st1
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:si+21403]
    push word 0xC000
    pop ss
    mov esp, 0x6FFC
    db 0x66
    enter 0, 0
    mov [ds:bp+si-7490], edx
    db 0x66
    leave
    mov bx, 0x3BF0
    mov si, 0x5BF0
    mov cx, 40
x123:
    add [si], ax
    add ax, [bx+1]
    mov word [si-4], 0x55
    add bx, 4
    dec cx
    jnz strict near x123
    mov ebp, [fs:bx+si-26529]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    sub ax, -4096
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lgs bx, [fs:bp+si-18172]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0x80
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov dx, 0xDBF8
    movzx ecx, bl
    fnclex
    fldcw word [fs:si-2823]
    fldz
    fldz
    fdivp st1, st0
    cmp di, [ss:bx+si-10254]
    ror bl, 1
    fst dword [ds:bp-12275]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:ebp-11012]
    mov esi, 0xCBF4
    mov edi, 0xE001
    mov ecx, [fs:si-23303]
    a32 repne scasd
    int 49
    dw 0x8D5
    jmp word 0x9000:b55
b55:
    int 56
    mov cx, 2
x124:
    mov [si-128], dl
    mov di, [gs:eax+47188]
    cmp edx, -103
    loope x124
    test si, cx
    xor cx, 1
    mov bx, 0xB35E
    xlatb
    fmul dword [esi-34820]
    cmp ebp, -17
    daa
    pushad
    popad
    int 49
    dw 0xD5
    jmp strict near b56 + 0
    times 7 db 0xCC
b56:
    push bx
    mov bp, [ss:esi-23546]
    pop bx
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [fs:bx-25197]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebp, 77
    jl strict near x125
    and si, [es:bx+si-2147]
    mov dx, [ss:bx-3072]
x125:
    or si, [ds:bp-14182]
    mov [es:bx+23600], bx
    int 49
    dw 0x8C5
    jmp strict near b57 + 0
    times 7 db 0xCC
b57:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [ss:dword 8224]
    test [ss:bx-21491], eax
    push dword [dword 45918]
    rcl word [bx+2], 1
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx+14353], bl
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, [fs:bp+23957]
    push ax
    pop ax
    int 49
    dw 0x8D5
b58:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    xor eax, [bx+6152]
    call strict near x126
    jmp strict near x127
x126:
    cli
    sti
    mov ecx, 0x3
    mov edx, 0
    div ecx
    ret
x127:
x128:
    lmsw word [bx+4]
    times 14 db 0xCC
x129:
    cmp eax, 116
    lahf
    mov si, x130
    call si
    jmp strict near x131
x130:
    mov bx, 0x937E
    xlatb
    mov al, [es:bx-8224]
    setl ch
    ret
x131:
    test ebx, ebp
    mov ax, 0x8000
    int 49
    dw 0x8C5
    jmp strict near b59 + 0
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b59:
    int 54
    fldcw word [fs:bp-25191]
    call word [fs:bx-8837]
    jmp strict near x133
x132:
    dec ebx
    adc dl, bh
    mov bp, 0xE
    ret
x133:
    bt cx, 0
    mov ax, [fs:bp+28909]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [ds:bp+124]
    db 0x66
    enter 0, 0
    mov [bp+4], ecx
    db 0x66
    leave
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp], cx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    mov bx, [es:word 8158]
    pop cx
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    jmp word 0xA000:b60
    times 1 db 0xCC
b60:
    mov si, 0x8BF0
    mov bx, 0x1BF0
    mov cx, 17
x134:
    xor [si+8], ax
    add [bx-4], ax
    mov ax, [si+8]
    mov [bx], ax
    add si, 4
    add bx, 4
    dec cx
    jnz strict near x134
    cmp eax, 28
    pushfd
    popfd
    push bx
    push bp
    call strict near x135
    jmp strict near x136
x135:
    cmp cx, [si+8]
    mov byte [bx+28804], 41
    movzx ecx, word [bx+28676]
    ret 4
x136:
    mov di, 0xFFFF
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    or dl, [dword 14]
    int 49
    dw 0x8C5
    jmp word [fs:bx+si-22379]
b61:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x137:
    db 0x66, 0xE9
    dd 0x163A4
x138:
    jecxz x139
    sub bp, [es:si-19509]
x139:
    mov ebx, [esp+20513]
    popad
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov [esp+29110], dx
    mov si, 0xBFF
    mov di, 0x4003
    mov cx, 1
    repe cmpsb
    int 49
    dw 0x8D5
    jmp strict near b62 + 0
    times 5 db 0xCC
b62:
    adc [ss:word 28671], si
    sub [dword 23554], dx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    sub word [es:word 8505], 99
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x140:
    push ax
x141:
    mov sp, 0x6000
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ebp, word [word 17471]
    int 49
    dw 0x8D5
    jmp word 0x8000:b63
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b63:
    movsx esi, byte [es:word 36864]
    mov bx, 0xBF8
    mov di, 0xCC04
    mov si, 0x8BF8
    mov cx, 2
x142:
    add [si+1], ax
    mov word [si], 0x55
    mov word [si+8], 0x55
    add di, 8
    add si, 4
    dec cx
    jnz strict near x142
    int 49
    dw 0x8D4
    mov cx, b64
    jmp cx
    times 23 db 0xCC
b64:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    enter 4, 0
    mov [bx-32756], esi
    db 0x66
    leave
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lock cmpxchg [ss:bx+5136], di
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jnz strict near x143
    mov di, [fs:bx+si+30983]
    int 56
x143:
    int 49
    dw 0x8D5
    jmp strict near b65 + 0
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b65:
    lds bx, [fs:bx+1289]
x144:
    int 0xD
x145:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [bx-29630]
    fnstsw ax
    and ax, 0x38FF
    les esi, [fs:bx+si-31481]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    lea dx, [bx-30362]
    mov sp, 0xFFFF
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x146:
    ret
    times 16 db 0xCC
x147:
    mov sp, 0x6000
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fstp dword [ss:bx-2512]
    int 49
    dw 0x8C5
    jmp word 0xB000:b66
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b66:
    mov di, [fs:bx+si+1001]
    jz strict near x148
    mov dx, [fs:bx+si-23573]
x148:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    adc ch, [ss:bx+si-27938]
    mov si, [fs:bx+di+4242]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:bx+di+28822]
    fld1
    fldz
    fdivp st1, st0
    fldcw word [fs:bx+si+23150]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bx+si+14961]
    push si
    push bx
    call strict near x149
    jmp strict near x150
x149:
    mov di, [ss:bx+si-2507]
    mov cx, 1
    ror bl, cl
    xor bx, [si+12]
    ret 2
x150:
    jl strict near x151
    shrd word [si-128], dx, 6
    sbb di, [es:si+27800]
x151:
    int 49
    dw 0x8C5
    jmp word 0xA000:b67
b67:
    mov bp, 0x49D1
    pushaw
    popaw
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x49D1
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    or ebp, [esi+esi*4+1532306776]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [si-19666], -128
    int 49
    dw 0x8C5
    jmp strict near b68 + 0
    times 21 db 0xCC
b68:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x0
    test dx, 16384
    fdiv qword [si+23024]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFE
x152:
    popfd
    times 6 db 0xCC
x153:
    mov sp, 0x5FFE
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [si-17976]
    int 49
    dw 0x8C5
    jmp word far [fs:esi+12571]
b69:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    and di, [word 43788]
    ftst
    fnstsw ax
    and ax, 0xFDFF
    shl edi, 1
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x154:
    xadd [es:dword 0x20000], edi
x155:
    push word 0xC001
    pop es
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [gs:si+4184], edx
    int 49
    dw 0x8D5
    jmp word 0xA000:b70
    times 9 db 0xCC
    times ((((0x1000 - 43 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 43 - ($ - $$)) & 0xFFF) : 0) nop
b70:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xor [gs:si-30370], edx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    or bx, 0x4000
    bsr si, bx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0
x156:
    idiv cx
x157:
    push word 0x3256
    popfw
    sub ax, 1
    movzx ebp, word [word 35288]
    int 49
    dw 0x8D5
    jmp strict near b71 + 0
    times 16 db 0xCC
b71:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fmul qword [word 63944]
    mov sp, 0xFFFF
x158:
    pop dword [gs:word 39256]
    times 13 db 0xCC
x159:
    mov sp, 0x5FFE
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [gs:word 31052]
    fstp st0
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    lahf
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    rol ebx, 1
    mov ecx, 0x4020
    mov esp, ecx
    db 0x66
    enter 0, 0
    db 0x66
    leave
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    setge byte [es:word 65519]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x6001
    smsw word [gs:bp+6494]
    les cx, [fs:ecx*2-3871]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [ds:bp-30259], 0x1
    xor dx, dx
    div word [ds:bp-30259]
    lea ebx, [bp-1]
    int 49
    dw 0x0
    jmp strict near b72 + 0
    times 7 db 0xCC
b72:
    cli
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    inc di
    sti
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x8001
    mov sp, bp
    pop word [bx+18897]
    push word 0xC7FF
    pop es
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 2
x160:
    sub edi, [gs:bp+6487]
    mov esi, [bx+10577]
    mov [bx+4], bx
    loopne x160
    push word 0x3203
    popfw
    mov di, 0x89D3
    cmpxchg [bx+132], ax
    push bp
    mov cx, [es:ebx-24559]
    mov esi, [bx+di-26958]
    add dx, ax
    int 49
    dw 0x8D5
    jmp strict near b73 + 0
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b73:
    mov sp, 0xFFFE
x161:
    popfd
    times 19 db 0xCC
x162:
    mov sp, 0x8001
    add di, [bx-13876]
    jz strict near x163
    mov di, [fs:bp-20188]
    mov bx, 0xA55F
x163:
x164:
    cmp [gs:word 0xFFFE], edx
    times 3 db 0xCC
x165:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3283
    popfw
    mov sp, 1
x166:
    push word 5
x167:
    mov sp, 0x8001
    add esp, 20511
    push bp
    pop di
    int 54
    fldcw word [fs:word 20775]
    mov bx, x168
    call bx
    jmp strict near x169
x168:
    sbb dx, -4
    bt word [gs:bp-18436], 13
    mov bp, 0x89D3
    mov bx, 0x1C00
    xlatb
    ret
x169:
    mov word [gs:bx+19129], 77
    int 49
    dw 0x1
    jmp word [fs:bp-22695]
    times 15 db 0xCC
b74:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xB9D2
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [ds:bp]
    fild word [ds:bp+2644]
    fprem
    fstp st1
    fstp tword [bx+30691]
    fxam
    fnstsw ax
    and ax, 0xFDFF
    sahf
    lds dx, [fs:bx+13614]
    mov eax, [fs:word 20786]
    inc byte [ss:word 28676]
    int 49
    dw 0x8D5
    jmp word 0xB000:b75
    times 19 db 0xCC
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
b75:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    lds ax, [fs:bx+21814]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    pop si
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [bx+si+14000]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x8FFF
    mov di, 0xE00C
    mov cx, [fs:word 28987]
    rep stosd
    dec di
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    movsx edx, al
x170:
    pop word [ds:word 0xFFFF]
    times 9 db 0xCC
x171:
    push di
    push bp
    call strict near x172
    jmp strict near x173
x172:
    mov [eax+43232], ecx
    movzx ebx, word [bp+si+16930]
    sub ax, 2
    mov [eax-12089], ah
    ret 4
x173:
    mov bx, [fs:bp+si+22371]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xC800
    mov ss, ax
    mov esp, 0xD003
    popaw
    mov di, [fs:word 4415]
    int 49
    dw 0x8D5
    jmp word [fs:di+16713]
    times 4 db 0xCC
b76:
    jz short x174
    mov word [di+132], -87
x174:
    fstp tword [gs:di+14697]
    sar ax, 1
    shld edx, ebp, 7
    mov dx, [di+3]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xDDC0
    pop gs
    mov [di-128], ecx
    int 56
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0xC5
    jmp strict near b77 + 0
    times 19 db 0xCC
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b77:
    fst dword [di+24576]
    fbld tword [dword 53242]
    fstp st0
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov bh, [word 53240]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [di+4103]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    push bp
    call strict near x175
    jmp strict near x176
x175:
    mov dx, [di+1]
    lock sbb [di-12281], bx
    lock add [di], edx
    ret 4
x176:
    int 49
    dw 0x8D5
    jmp word 0x8000:b78
b78:
    cmp ebx, [word 53248]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    lfs dx, [fs:di-32437]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    pop dx
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x177:
    bsf ebx, [ds:dword 0x10000]
    times 6 db 0xCC
x178:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 49
    dw 0x8D5
b79:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [di+4]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [word 4096]
    fstp st0
    mov cx, [fs:word 20775]
    mov eax, 0x0
    add dword [es:word 57360], 89
    mov ax, [fs:word 4394]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x179
    jmp strict near x180
x179:
    and edi, 4096
    ret
x180:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ss:word 65535], dl
    mov cx, 1
    ror word [word 12284], cl
    bt word [es:word 8212], 2
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov [word 2032], cl
    push word 0xD69F
    pop ds
    int 49
    dw 0x1
    jmp word 0x9000:b80
    times 7 db 0xCC
b80:
    call strict near x181
    jmp strict near x182
x181:
    mov eax, [word 4364]
    add word [es:word 8207], 20
    mov [word 34319], bx
    sbb si, dx
    ret
x182:
    mov si, 0x160F
    mov di, 0xA010
    mov cx, 0
    rep stosw
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:si+23325]
    jmp strict near x184
x183:
    mov edx, 0x1610
    ret
x184:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [si+28673], bx
    int 56
    jg short x185
    movsx eax, byte [si+1]
x185:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    add bp, [edx+63]
    int 49
    dw 0x8D5
    mov di, b81
    jmp di
    times ((((0x1000 - 26 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 26 - ($ - $$)) & 0xFFF) : 0) nop
b81:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    jno strict near x186
    xchg dl, [edx+edx*2-11294]
    mov [es:word 23347], cx
x186:
    push esp
    pop ecx
    call word [fs:ecx-40679]
    jmp strict near x188
x187:
    and [ecx-18950], ax
    shr word [es:si-5760], 3
    ret
x188:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dx, dx
    aaa
    mov [si], edx
    int 56
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
x189:
    db 0x66, 0xE9
    dd 0x24F0E
x190:
    push bp
    push ax
    mov bx, x191
    call bx
    jmp strict near x192
x191:
    mov di, [si-1]
    add byte [si+1], 116
    mov ax, 0xE008
    lea ebp, [ecx-47619]
    ret 4
x192:
    push dword 0x3247
    popfd
    int 49
    dw 0x8D5
    jmp strict near b82 + 0
b82:
    mov eax, [fs:ecx-40677]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    lds di, [fs:bp+si-6891]
    mov bx, 0x4008
    mov di, 0x3000
    mov cx, 3
x193:
    shl dword [di], 1
    xor [bx+4], eax
    add bx, 8
    add di, 4
    dec cx
    jnz strict near x193
    mov word [si+6653], 44
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    lea ax, [bx+si+23001]
    int 56
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [es:bx+di+6100]
    int 49
    dw 0x8D4
    add esi, 0
    jc strict near b83 + 0
    jnc strict near b83 + 0
    times 11 db 0xCC
b83:
    adc byte [ecx+38435], 79
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [fs:ecx+28987]
    fild dword [word 5650]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [es:bx+di+20448]
    mov [bx+si-24656], ebp
    and bx, bx
    int 56
    jc strict near x194
    sub [si+2560], ax
x194:
    int 49
    dw 0x8C5
    jmp word 0xB000:b84
    times 17 db 0xCC
b84:
    fmulp st1, st0
    lea ecx, [bx+si-30589]
    mov [ds:bp+si-5648], cx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
x195:
    hlt
x196:
    jg short x197
    mov [bx+di-23069], di
x197:
    push dword 0x3001
    pop esp
    push word 54
    mov [es:word 28680], ax
    or bp, ax
    int 49
    dw 0x8C5
    jmp strict near b85 + 0
    times 4 db 0xCC
b85:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    movsx edi, word [ss:ebp+ebp*4-219256]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    shrd dx, di, 4
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xBA3
    mov dx, 0
    div cx
    cmp ecx, 22
    js strict near x198
    cli
    movzx esi, word [ebp-6354]
    sti
    mov edx, 0xE527
    adc bl, dl
x198:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push word [ds:bp-22027]
    pop word [es:bp-22024]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    or edx, 2
    mov dl, [bp-6267]
    mov dword [ds:bp-21994], -79
    int 49
    dw 0x8C5
    push word b86
    ret
    times 23 db 0xCC
b86:
    mov dx, x199
    call dx
    jmp strict near x200
x199:
    or word [bp+16910], 0x1000
    bsf ax, [bp+16910]
    dec bp
    ret
x200:
    push word [es:bp-4415]
    pop word [es:word 46633]
    add [ds:bp], bp
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    db 0xD4, 0x16
    neg dword [dword 16398]
    test word [ecx+43639], 9
    int 56
    push word [ds:bp+1]
    pop word [bp+32752]
    int 49
    dw 0x8C5
    mov si, b87
    jmp si
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
b87:
    fild qword [ds:bp+27135]
    mov si, 0xE00F
    mov di, 0xC013
    mov cx, 0
    std
    repne scasb
    cld
    mov [ds:bp+si+23016], cx
    bts word [ds:bp+si+8309], 15
    mov [bp-1564], eax
    mov word [si+6634], 0x7
    xor dx, dx
    div word [word 63993]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [ss:word 20484]
    int 49
    dw 0x0
    jmp word 0x9000:b88
b88:
    movsx edx, byte [ds:bp+10874]
    mov bp, 0xE493
    xor ecx, [ds:bp+2946]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [es:word 38101]
    fxtract
    fstp qword [si+20473]
    fstp dword [word 14441]
    int 49
    dw 0x8C5
    jmp strict near b89 + 0
b89:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 37
    bt word [word 61453], bx
    fnsave [ss:word 32769]
    mov ax, 0x29EF
    frstor [ss:ebp-25746]
    mov di, 0x8011
    mov cx, 27
    mov eax, 0x3B7421F
    rep stosd
    mov edi, [fs:dword 12605]
    mov edi, 0x7C8D
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    neg word [si+12585]
    int 49
    dw 0x8D5
    jmp strict near b90 + 0
    times 23 db 0xCC
b90:
    adc bx, [es:bx+si+1147]
    mov cx, 4
    rcr word [esp-10255], cl
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xD280
    pop gs
    shrd word [si-25342], si, 4
    mov ax, [gs:di-1104]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xC00F
    mov edi, 0x5000
    mov ecx, 16
    a32 rep stosb
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    mov cx, [ecx+45069]
    pop bp
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x201:
    bsf ebx, [ds:word 0xFFFE]
x202:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:bp+12609]
    fldpi
    fldpi
    fmulp st1, st0
    fchs
    fstp st0
    fnclex
    fldcw word [fs:bp+si+28981]
    fild word [word 20500]
    int 49
    dw 0xC5
    jmp word [fs:si-20167]
    times 8 db 0xCC
b91:
    mov esi, [fs:di-16070]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x5011
    mov di, 0x2013
    mov cx, 16
    rep lodsb
    fcom qword [ds:bp+di+2077]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    mov dx, [ds:edi*2-8199]
    mov ax, 0x5022
    add cx, [ds:bp+di+12366]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x203:
    call word near [ss:word 0xFFFF]
x204:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3A02
    popfw
    int 49
    dw 0x8D5
    jmp strict near b92 + 0
    times 17 db 0xCC
b92:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [di+132]
    and ax, [ss:ebp+ebp*2+57342]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x205:
    add bp, [ds:word 0xFFFF]
x206:
    and dx, bx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    or word [ebp+12878], 0x2000
    bsr ax, [ds:bp+di-28085]
    mov ecx, 0x5C9
    mov esp, ecx
    push word 0x3247
    popfw
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    lock and dword [word 8083], 834769079
    int 49
    dw 0x8C5
    js strict near b93 + 0
    jns strict near b93 + 0
    times 14 db 0xCC
b93:
    mov dx, [ds:bp+si+12267]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    adc ebx, [word 49626]
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x207:
    db 0xF0
    test [bp], edi
x208:
    mov sp, 0xFFFF
x209:
    pop word [ss:si-5009]
x210:
    mov sp, 0x5C9
    int 49
    dw 0x8D5
    jmp word 0x8000:b94
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b94:
    fbld tword [ds:bp+di+24575]
    fstp st0
    lea bp, [bp+8211]
    push dx
    call strict near x211
    jmp strict near x212
x211:
    adc bx, bx
    mov ax, 0x400E
    shrd si, si, 4
    ret 2
x212:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x213:
    mul dword [ss:word 0xFFFE]
x214:
    mov cx, 1
    shr byte [bp-12315], cl
    mov fs, word [fs:word 12625]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFE
x215:
    iretd
    times 19 db 0xCC
x216:
    mov sp, 0x5C9
    mov dx, 0x2017
    xchg ax, [es:di+30165]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    add di, [ds:bp+8]
    int 49
    dw 0x8D5
    jmp word far [fs:ecx+12642]
    times 19 db 0xCC
b95:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [fs:bp-3756]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    call strict near x217
    jmp strict near x218
x217:
    add cx, [ds:bp-32740]
    adc [es:bp-28671], bp
    pop dx
    jmp dx
x218:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    mov sp, 0xFFFF
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x219:
    pop dx
    times 6 db 0xCC
x220:
    mov sp, 0x5C9
    cdq
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:bp-4008], esi
    lgs bp, [fs:bp-3749]
    db 0xD4, 0xB2
    or word [bp-4], 108
    ficomp word [es:bp-11058]
    int 49
    dw 0x8C5
    mov cx, b96
    jmp cx
    times 10 db 0xCC
b96:
    mov [ds:bp+124], di
    mov [ss:word 47937], eax
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x221
    xor si, bp
x221:
    ror word [es:bp+15], 1
    add eax, 0
    aas
    int 49
    dw 0x11
    jc strict near b97 + 0
    jnc strict near b97 + 0
    times 14 db 0xCC
b97:
    or [ds:bp+2], bx
    movzx eax, dl
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bp+124], cx
    fld tword [ds:bp-19259]
    mov ebx, [es:bp-32768]
    int 49
    dw 0x8C5
    push word b98
    ret
b98:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    imul ecx, [bp+2]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xF000
    pop fs
    mov dx, [ds:ebp-1]
    int 56
    adc bx, [ds:ebp*4-163058]
    int 49
    dw 0x8D5
    jmp strict near b99 + 0
    times 14 db 0xCC
b99:
    add sp, [fs:bp-27102]
    popaw
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    movsx si, byte [ss:word 53250]
    test word [word 24596], 30007
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov dx, 0x5011
    lea ax, [word 7447]
    movsx edx, word [word 40976]
    enter 8, 0
    mov [word 12299], esi
    leave
x222:
    invlpg [word 24592]
    times 4 db 0xCC
x223:
    int 49
    dw 0x8C5
    jmp strict near b100 + 0
    times 21 db 0xCC
b100:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    pop bp
    mov word [dword 24590], 10266
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 19
    sar edi, cl
    jnc strict near x224
    neg ax
x224:
    lgs ax, [fs:word 20837]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fistp dword [word 20496]
    push word 0xF000
    pop fs
    mov [esp+22113], si
x225:
    pop word [ss:word 0xFFFF]
x226:
    int 49
    dw 0xC5
    jmp word 0xA000:b101
    times 6 db 0xCC
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b101:
    add eax, -4096
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push esp
    pop edx
    push word 11
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mul word [es:word 57359]
    int 49
    dw 0x801
    jmp word 0x8000:b102
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b102:
    add bp, dx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [ss:word 40959]
    int 54
    fldz
    fstp st0
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    popad
    int 49
    dw 0x8D5
    jmp word 0xB000:b103
b103:
x227:
    db 0x66, 0xE9
    dd 0x46A43
    times 11 db 0xCC
x228:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    pop bx
    mov cx, [fs:word 29036]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fiadd dword [word 61453]
    mov di, [fs:esp+322]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x229:
    lmsw word [di-9023]
x230:
    int 49
    dw 0x8D5
    jmp strict near b104 + 0
    times 12 db 0xCC
b104:
    mov si, 0x5010
    mov di, 0x2010
    mov cx, [fs:esp-7865]
    rep movsd
    mov si, 0xE011
    mov di, 0x300F
    mov cx, [fs:di+358]
    rep stosd
    ja short x231
    add ecx, 16384
x231:
    mov bx, 0xD917
    mov gs, bx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
x232:
    mov cr0, ebx
x233:
    mov cx, 20
x234:
    mov byte [es:si-32764], 104
    and ebp, [dword 2703]
    loop x234
    int 49
    dw 0x8C5
    mov ax, b105
    jmp ax
    times 4 db 0xCC
b105:
    mov sp, 0xFFFF
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x235:
    pop dword [gs:word 6643]
x236:
    mov sp, 0x302C
    mov sp, 2
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x237:
    push edx
x238:
    mov sp, 0x302C
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x239:
    int 0x37
x240:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [ss:bx+si-6438]
    mov cx, 20
x241:
    test byte [gs:si+20095], 56
    and [bx+1850], bl
    loop x241
    int 49
    dw 0x8C5
    jmp word [fs:bx+30817]
    times 21 db 0xCC
b106:
    cmp byte [es:bx+si-7181], 12
    btr word [es:bx+si-24593], 2
    int 56
    xor ah, [esp+16339]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fmul st0, st1
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:bx+si+30802]
    fldpi
    fldpi
    fmulp st1, st0
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    and al, [ss:bx+si-22951]
    fld1
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:word 4476]
    movzx edx, cl
    popad
    mov sp, [fs:word 20863]
    push dword [word 4113]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    add cx, -4
    int 49
    dw 0x8D5
    jmp strict near b107 + 0
    times 21 db 0xCC
b107:
    btr dword [es:word 53272], 15
    mov sp, 0xFFFF
x242:
    pop word [esp+8204]
x243:
    mov sp, 0x6FFC
    sub dx, [ss:esp+34804]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xA008
    mov bx, 0xA010
    mov cx, 40
x244:
    mov dword [bx-4], 0x55
    add di, -4
    add bx, 4
    dec cx
    jnz strict near x244
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    sub [esp-20580], edi
    mov ecx, 2
    rcl di, cl
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    or ebp, 0x100000
    bsf ecx, ebp
    cmp ebx, -54
    jg strict near x245
    sbb bp, bp
    mov ecx, 1
    ror word [bx+124], cl
x245:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    and edx, [dword 17506]
    int 49
    dw 0x8C5
    jmp word far [fs:bx-12079]
b108:
    int 56
    not si
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    cmp si, bp
    das
    fld1
    int 54
    fstp dword [ss:bx+32754]
    int 49
    dw 0xD5
    jmp word 0xB000:b109
b109:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    ror word [es:bx+32607], 7
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x246:
    pop word [es:bx+12126]
x247:
    mov sp, 0x6FFC
    mov dx, [bx-27824]
    fild word [ss:bx-32660]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ch, [dword 41136]
    lea di, [bx-2089]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ss:bx+32752], ah
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    mov di, x248
    call di
    jmp strict near x249
x248:
    mov word [ss:bx-184], 0x7
    xor dx, dx
    div word [es:dword 40968]
    mov bh, [es:bx-26800]
    sgdt [ss:word 40954]
    ret 2
x249:
    int 49
    dw 0x0
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xD2EE2, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0xB267B47F, 0xFFFFF, 0xF2, 0xC
    DESC 0xBF1AD, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0x6903D07F, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xD150B, 0xFFFFF, 0xF2, 0xC
    DESC 0x4A80A6B0, 0xFFFFF, 0xF2, 0xC
    DESC 0xD6219, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xC89A1906, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xD7FE3, 0xFFFFF, 0xF3, 0xC
    DESC 0xBD4EA, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0xE0000, 0xFFFF, 0xF3, 0x0
    DESC 0xC0000, 0xFFFF, 0xF3, 0x0
    DESC 0xD0000, 0xFFFF, 0xF2, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF2, 0x0
    DESC 0xE0010, 0xFFFF, 0xF2, 0x0
    DESC 0xC8000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0031, 0xFFFF, 0xF2, 0x0
    DESC 0xE0000, 0xFFFF, 0xF3, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
    dd 0x00780000, 0x0000E500
fttab:
    dw x1, x2
    dw x3, x4
    dw x7, x8
    dw x11, x12
    dw x15, x16
    dw x17, x18
    dw x22, x23
    dw x26, x27
    dw x28, x29
    dw x39, x40
    dw x43, x44
    dw x47, x48
    dw x57, x58
    dw x59, x60
    dw x65, x66
    dw x69, x70
    dw x83, x84
    dw x89, x90
    dw x93, x94
    dw x98, x99
    dw x104, x105
    dw x112, x113
    dw x128, x129
    dw x137, x138
    dw x140, x141
    dw x144, x145
    dw x146, x147
    dw x152, x153
    dw x154, x155
    dw x156, x157
    dw x158, x159
    dw x161, x162
    dw x164, x165
    dw x166, x167
    dw x170, x171
    dw x177, x178
    dw x189, x190
    dw x195, x196
    dw x201, x202
    dw x203, x204
    dw x205, x206
    dw x207, x208
    dw x209, x210
    dw x213, x214
    dw x215, x216
    dw x219, x220
    dw x222, x223
    dw x225, x226
    dw x227, x228
    dw x229, x230
    dw x232, x233
    dw x235, x236
    dw x237, x238
    dw x239, x240
    dw x242, x243
    dw x246, x247
ktab:
    times 32 db 0
    dw 0x37E
    dw 0x37F
    times 4059 db 0
    dw 0x8A5E
    times 1 db 0
    dw 0xC010
    dw 0x7DD4
    dw 0xBADB
    dw 0x37E
    dw 0x37F
    dw 0x42B2
    dw 0xC400
    dd 0xA218547A
    dw 0xC000
    dw x24
    dw b12
    dw 0x8000
    dw 0xCD1B
    times 1 db 0
    dw 100
    dw 199
    times 3 db 0
    dw 0x35F
    dw 0x37F
    dw 0x37F
    dw b13
    times 2 db 0
    dw 0xC83B
    dw 0xFFBB
    dw 0xEFFE
    dw 0xB7F
    dw 0x4459
    times 3 db 0
    dw 0xB7F
    dw x50
    dw 0x0
    dw 100
    dw 199
    dw 0x37E
    dw 0x37F
    times 3 db 0
    dw 0xAD00
    dw 9
    dw b31
    dd 0xACEE
    times 3 db 0
    dw b33
    dw 0x8000
    dd 0x4CEC
    dw 0x6800
    times 2 db 0
    dw x73
    times 3 db 0
    dw 0x3D10
    dw 0x37B
    dw 0x37F
    dw x77
    times 1 db 0
    dw x79
    times 1 db 0
    dw x81
    dw b37
    dw 0xA000
    times 3 db 0
    dw 0x1A10
    times 1 db 0
    dw 0xC800
    dw b40
    dw 0xA000
    times 3 db 0
    dw 0x2
    dw 0xD828
    times 3 db 0
    dw 0xE001
    dd 0xDFEC
    dw 0x4FF3
    dw x95
    dw 0x9000
    dd 0x4D24
    dw 0xEC08
    dw 0xC400
    dw 0x2FFC
    dw b48
    dw 0x3C04
    times 3 db 0
    dw 0x2C94
    dw b53
    dw 0x1D42
    dd 0x8FFE
    dw 0x37B
    dw 0x37F
    dd 0x5BEF
    dw 0x6C20
    dw 0xD16A
    times 2 db 0
    dw 0x37E
    dw 0x37F
    dd 3
    dw 0xA3F0
    dw 0xEFE8
    times 2 db 0
    dw 0x37F
    dw x132
    dw 0x2BF8
    dw b61
    dw 0x3FFC
    dw 0xFFFE
    dw 0xBF63
    dd 0xEDBB6D24
    dw 0xD0CC
    dw 0x80
    dw 0x3CFF
    times 1 db 0
    dw 0xF6AA
    times 2 db 0
    dw 0x37B
    dw 0x37F
    times 1 db 0
    dw 0x37F
    dw b69
    dw 0xB000
    times 2 db 0
    dw 0x6001
    dw 0xC7FF
    dw 0x8001
    dw 0x37F
    times 3 db 0
    dw b74
    dw 0x1C02
    dw 0xDCDB
    dd 0xC104
    dw 0x372B
    dw 0xC400
    times 1 db 0
    dw 0
    dw 0x3FF8
    dw 0xCFF8
    dw b76
    dw 0xCFF8
    dw 0xF000
    dw 0xF008
    times 1 db 0
    dw 0x5000
    dw x183
    dw x187
    dd 0x2018
    times 2 db 0
    dw 0x161B
    dw 0xBFFF
    times 1 db 0
    dw 0x160E
    dd 0xE4A5
    dw 0x35F
    times 1 db 0
    dw 0x37F
    times 2 db 0
    dw b91
    dd 0xA010
    times 3 db 0
    dw 0xEFFF
    dw b95
    dw 0xB000
    dd 0x200F
    times 3 db 0
    dw 0xBB41
    dw 0xB90F
    times 1 db 0
    dw 0x2A35
    dw 0x800D
    dw 0xC000
    times 3 db 0
    dw 0x500C
    dw 0xB008
    times 3 db 0
    dw 64
    dw 9
    times 1 db 0
    dw b106
    dw 0x35F
    dw 0x37F
    times 1 db 0
    dw 0x7000
    dw b108
    dw 0x9000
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
    mov dword [NGDT + 0xEC], 191488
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
    mov ecx, 74
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, KPHY
    mov ecx, 1122
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0xBC668322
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
    mov dword [TSSA + 0x28], 0xEEBE0A8E
    mov dword [TSSA + 0x2C], 0x7B45F426
    mov dword [TSSA + 0x30], 0x1C7A9E84
    mov dword [TSSA + 0x34], 0x2511C0D8
    mov dword [TSSA + 0x3C], 0x2CAC0BB9
    mov dword [TSSA + 0x40], 0x3430083F
    mov dword [TSSA + 0x44], 0x86191A4C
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
    mov dword [TSSC + 0x58], 0
    mov dword [TSSC + 0x5C], 0
    mov dword [TSSC + 0x60], 0
    mov dword [TSSC + 0x64], 0x00680000
    mov dword [TSSC + 0x28], 0xA86D01AB
    mov dword [TSSC + 0x2C], 0xEC9E3A63
    mov dword [TSSC + 0x30], 0xC99DA627
    mov dword [TSSC + 0x34], 0x3104007F
    mov dword [TSSC + 0x3C], 0x8F6412D4
    mov dword [TSSC + 0x40], 0x1D7A9A35
    mov dword [TSSC + 0x44], 0xD574CF88
    mov eax, cr3
    mov [TSSB + 0x1C], eax
    mov dword [TSSB + 0x60], 0x80
    mov edi, 0x80
x250:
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
    jb x250
    mov edi, 0xC0
x251:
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
    jb x251
    mov edi, 0xE0
x252:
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
    jb x252
    mov edi, 0xF0
x253:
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
    mov edi, 0xF8
x255:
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
    jb x255
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xBE10
    push dword 0xEEE9
    push dword 0xDB5A
    push dword 0xCAFD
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
