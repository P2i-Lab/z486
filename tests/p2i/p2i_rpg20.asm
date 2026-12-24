; p2i_rpg20: random virtual-8086 code whose pages keep vanishing, under a monitor, 20 of 21: every block's registers, flags and memory. The words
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 88, 110 blocks, at most 9 pages there
VHCS  equ 0x8000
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
VIF   equ 0x24014
TSSA  equ 0x2E100
TSSC  equ 0x2E200
NFT   equ 39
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
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
vh0:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    pushf
    pop ax
    and ax, 0x3200
    add [0x57], ax
    push word [0xD]
    pop word [0x17A]
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
vh1:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    add word [0x152], 0xEE01
    push word [0x172]
    pop word [0x202]
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
vh2:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    pushf
    pop ax
    and ax, 0x3200
    add [0x2EC], ax
    push word [0x39A]
    pop word [0x2B1]
    cmp ax, 7
    int 0x63
    add word [0x1C2], 0xE8A6
    pop ax
    pop ds
    iretw
vh3:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    sti
    rol dword [0x1AB], 29
    push word [0x8A]
    pop word [0x236]
    cli
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
BITS 32
lstart:
BITS 16
b0:
    mov di, [es:esp-5014]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    and ax, 1
    sbb dx, 2
    cbw
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [gs:word 44592], bh
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fcomp dword [gs:word 30270]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ah, dh
    int 49
    dw 0x8D5
    mov ax, b1
    jmp ax
b1:
    push word 0xCFFE
    pop sp
    mov [es:word 41859], bx
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    jo short x1
    mov edi, [es:word 20488]
x1:
    test bx, cx
    cmp ebx, 94
    int 0x60
    lfs bp, [fs:dword 24624]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    les ax, [fs:dword 38]
    push dx
    int 49
    dw 0x8D5
    jmp strict near b2 + 0
    times 2 db 0xCC
b2:
    sbb dx, [ds:bp+32687]
    int 0x63
    and [dword 8341], ebp
    add sp, [fs:bp-12246]
    push dword [es:dword 29996]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    movzx di, byte [es:word 21808]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push word [es:bp-14087]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    bt ecx, 31
    mov si, 0x1FB3
    mov di, 0x9531
    mov cx, 16
    rep stosd
    mov cx, [word 8131]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x2037
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    or cx, [bx-260]
    mov ah, 170
    sahf
    int 49
    dw 0x8D5
    jmp strict near b3 + 0
    times ((((0x1000 - 30 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 30 - ($ - $$)) & 0xFFF) : 0) nop
b3:
    mov di, 0x2008
    add ah, cl
    sti
    int 54
    fld qword [es:bx+di+29969]
    fsubr qword [di+12]
    mov esi, 0xF8E
    mov edi, 0x5530
    mov ecx, [fs:bp-12241]
    a32 repne scasb
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0x1
    int 49
    dw 0x8D5
b4:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fld dword [bx-4265]
    and dh, cl
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    xchg bh, [ds:bp+si+31029]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x9FA8
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    add eax, 0
    pushfw
    popfw
    mov sp, [fs:bp+si+24743]
    call word [fs:bp+si-24406]
    jmp strict near x3
x2:
    mov cx, [ecx+3981]
x4:
    wbinvd
x5:
    ret
x3:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi+1], ah
    int 49
    dw 0x8D5
    jmp word 0x9000:b5
b5:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov gs, word [fs:bp+di-3948]
    push bp
    pop cx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [si-4]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    das
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    xor edx, [gs:di-18061]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x6:
    str word [ds:bp-24563]
    times 1 db 0xCC
x7:
    int 49
    dw 0x8C5
    jmp word 0x8000:b6
    times 21 db 0xCC
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
b6:
    push esp
    pop ecx
    add ecx, 0
    pushf
    cli
    mov bx, 0x1601
    xlatb
    popf
    mov cx, 0x1604
    fbld tword [ds:bp+32654]
    fstp st0
    neg word [es:bp+si+7570]
    cli
    mov [ds:bp+di-8094], dx
    jg strict near x8
    mov dx, [fs:bx+14846]
x8:
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    push di
    push bx
    call strict near x9
    jmp strict near x10
x9:
    add eax, 0
    pushf
    sti
    popf
    mov dx, [fs:bx+6656]
    int 0x63
    imul bp, [ds:bp-31223], 7
    ret 4
x10:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 1
    ror dx, cl
    int 49
    dw 0x801
    jmp word 0xB000:b7
b7:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xF1A2
    mov [bx+7672], ah
    fild word [es:di-14964]
    mov [es:bx-9326], al
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    add ebp, 0
    jz strict near x11
    cli
    mov dx, [fs:esi*4-11829]
x11:
    mov bp, 0xC00A
    db 0x66
    enter 32, 1
    db 0x66
    leave
    mov di, 0xBF5D
    mov gs, di
    js strict near x12
    shrd dx, cx, 1
    add si, 16384
x12:
    mov [gs:bp-21978], si
    mov si, 0xFB0
    mov di, 0x8531
    mov cx, [fs:bx+si+20147]
    repe cmpsw
    int 49
    dw 0x8D5
    jmp word 0x9000:b8
    times 3 db 0xCC
b8:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    sub di, [es:bx+22537]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3A92
    push word 0x9000
    push word x13
    iretw
x13:
    push di
    setl dh
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    lds dx, [fs:bx+7783]
    mov esi, 0x57C
    mov edi, 0x652C
    mov ecx, [fs:bx+si+14578]
    std
    a32 rep lodsd
    cld
    mov cx, [fs:edi*2-47684]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    movsx di, byte [bx+si+3686]
    int 49
    dw 0x8D5
    mov di, b9
    jmp di
    times 3 db 0xCC
b9:
    mov [gs:bp+si-15126], bp
    call strict near x14
    jmp strict near x15
x14:
    movsx ebx, word [bx+5082]
    sub dx, [gs:si-2832]
    ret
x15:
    pushf
    popf
    lss esp, [fs:bp+si-21805]
    jc short x16
    sub [word 1472], di
x16:
    int 49
    dw 0x8D5
    push word 0x3A42
    push word 0xB000
    push word b10
    iretw
    times 2 db 0xCC
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b10:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, edx
    mov al, [gs:word 51758]
    mov si, 0x53E
    movzx ebp, word [ds:bp+si+16374]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    bts esi, 30
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x1296
    xlatb
    mov [gs:bx-14440], bh
    int 49
    dw 0x1
    jmp word far [fs:ecx+ecx*4-154251]
b11:
    lea dx, [bx-4]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    add edi, 0
    int 0x63
    or bx, 0x800
    bsr cx, bx
    fcom qword [es:bx+31388]
    fnstsw ax
    and ax, 0xFDFF
    setnp dh
    sub ch, [bx]
    int 49
    dw 0x8D5
    jc strict near b12 + 0
    jnc strict near b12 + 0
b12:
    mov bx, 0x1A96
    fucom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    mov ax, 0x1A92
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    lea ax, [bx-16489]
    mov [bx-4], di
    fmul qword [bx-1294]
    rol dword [bx+132], 1
    cli
    sti
    or cl, ah
    add esp, [fs:bx+13709]
    push dx
    int 49
    dw 0x8D5
    jmp strict near b13 + 0
    times 20 db 0xCC
b13:
    mov ah, [dword 6822]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 201
    sahf
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    jl short x17
    mov bp, [dword 6822]
x17:
    fild dword [gs:bx+24474]
    mov sp, 0xFFFF
x18:
    ret
    times 14 db 0xCC
x19:
    mov sp, 0x80FF
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fstp dword [dword 6818]
    mov word [gs:esp+14641], 83
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    sub byte [es:dword 57508], 28
    int 49
    dw 0x8D5
    jmp strict near b14 + 0
    times 21 db 0xCC
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b14:
    pushad
    popad
    mov si, 0x581
    mov di, 0x952C
    mov cx, 1
    scasd
    call word [fs:bx+si-4080]
    jmp strict near x21
x20:
    or cx, 0x800
    bsr bp, cx
    mov ax, [fs:bx+di-24477]
    mov [si], dx
    ret
x21:
    push si
    push bx
    mov ax, x22
    call ax
    jmp strict near x23
x22:
    mov bx, dx
    mov bx, [es:dword 56295]
    mov ebx, [si+16]
    ret 4
x23:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x24:
    xadd [es:dword 0x10000], bp
x25:
    mov dh, [es:di-796]
    int 49
    dw 0x40
    jmp strict near b15 + 0
    times 5 db 0xCC
b15:
    lgs cx, [fs:si+10922]
    mov [gs:dword 21747], si
    push word [di+28754]
    lea dx, [word 5505]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    xor [gs:si-30073], dx
    mov ebx, [es:di+20476]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    rcl dword [es:si-8277], 5
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    fdivr dword [di+28753]
    int 49
    dw 0xC5
    jmp word far [fs:di+31487]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b16:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x424
    mov di, 0xC52F
    mov cx, 64
    cmpsd
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    pushf
    popf
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    dec edx
    mov cx, 9
x26:
    mov [es:word 30008], si
    mov [word 1408], si
    cmp ax, cx
    loopne x26
    mov si, 0x1580
    jo short x27
    push esp
    pop esi
x27:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    or [gs:word 24600], bp
    mov bp, [fs:word 28726]
    mov sp, 1
x28:
    push word [es:dword 41155]
x29:
    mov sp, 0x80FD
    int 49
    dw 0x8C5
    mov cx, b17
    jmp cx
    times 14 db 0xCC
b17:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lea si, [dword 49168]
    mov si, 0x680
    mov di, 0x584
    mov cx, 17
x30:
    mov [di+4], al
    inc word [di-4]
    add si, 2
    add di, 4
    dec cx
    jnz strict near x30
    push word 40
    mov word [dword 1694], 57
    dec ecx
    mov edi, [di+219]
    cli
    or edi, [es:bp+si+28302]
    mov cx, [gs:bp+si+30413]
    lds bp, [fs:bp+4156]
    int 49
    dw 0x8C5
    jmp strict near b18 + 0
    times 3 db 0xCC
b18:
    cmp bp, cx
    pushfd
    popfd
    stc
    int 0x61
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    adc cx, 110
    and cx, [dword 24592]
    fild word [word 28687]
    fild word [ds:bp+si-3511]
    fscale
    fstp st1
    fstp tword [gs:dword 45072]
    mov [gs:bp+14568], di
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    ror dword [ds:bp+2], 3
    int 49
    dw 0xC5
    jmp strict near b19 + 0
b19:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
x31:
    lar di, di
x32:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0x5BA8
    lea cx, [bp+si-1929]
    lea bx, [bp-18202]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x33:
    lock dec dword [ss:word 0xFFFD]
x34:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lea ebp, [bp]
    push dword 0x32D6
    push dword 0x9000
    push dword x35
    iretd
x35:
    int 49
    dw 0x8D5
    jmp strict near b20 + 0
    times 19 db 0xCC
b20:
    mov bp, [dword 57356]
    bswap esi
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    les dx, [fs:bx+28723]
    call word far [fs:bx-28616]
    jmp strict near x37
x36:
    shrd cx, bx, 4
    retf
x37:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0xC5
    push word b21
    ret
    times 21 db 0xCC
b21:
    mov [es:bx-4108], ecx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov ch, [bx+26612]
    push dword 0x3A82
    push dword 0x9000
    push dword x38
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
x38:
    fild dword [dword 49228]
    mov cx, 2
x39:
    add ax, bp
    loopne x39
    movzx edx, dl
    and edx, ecx
    fbld tword [es:di+21186]
    fstp st0
    xchg ax, ax
    int 49
    dw 0x8C5
    jmp strict near b22 + 0
    times 22 db 0xCC
b22:
    mov [word 23463], ebx
    adc dx, [es:di+21591]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:di+5283]
    jmp strict near x41
x40:
    mov di, 0xFFFF
    ret
x41:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x80E0
    pop esp
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ax, byte [gs:di-32768]
    int 49
    dw 0x8D5
    push word b23
    ret
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b23:
    adc edx, 16384
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp+4]
    push si
    mov bp, [ss:di-32541]
    push bx
    pop bx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, [es:di+32755]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    xadd [es:edi-20481], ax
    int 49
    dw 0x8D5
    jmp word 0xB000:b24
    times 8 db 0xCC
b24:
    push word 0xC031
    pop ss
    mov sp, 0x8CF2
    push esp
    pop ebx
    movsx ebx, word [es:di+32752]
    mov cx, 0xD61
    add sp, -32767
    push word [gs:di-4080]
    ficom word [es:di+32754]
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:di+4176]
    jmp strict near x43
x42:
    cli
    mov [ss:di-800], dx
    cmp edi, -67
    int 0x61
x44:
    db 0xD4, 0
x45:
    ret
x43:
    int 49
    dw 0x0
    jmp word 0x9000:b25
b25:
    mov [es:di-20481], ah
    bswap ebp
    fld tword [gs:di-32644]
    or word [ss:di-15135], 0x200
    bsf ax, [di-14335]
    mov ax, 0x5539
    xor dx, 4096
    mov [gs:di-8177], si
    fninit
    int 49
    dw 0x8C5
b26:
    cmp ax, bp
    int 0x63
    mov cx, [fs:di+28754]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push esp
    pop ecx
    int 54
    fild qword [ss:dword 64731]
    mov bx, 0x427B
    int 49
    dw 0x8D5
    jmp strict near b27 + 0
    times 3 db 0xCC
    times ((((0x1000 - 46 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 46 - ($ - $$)) & 0xFFF) : 0) nop
b27:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    pop word [ecx+797]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    xchg di, [bx+3749]
    mov bx, [fs:bx+11736]
    push word 0x84C0
    pop sp
    push dword [bx+21412]
    pop dword [bx-21103]
    shld word [bx], si, 10
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    pop dx
    int 49
    dw 0xC5
    jmp word [fs:bx+11738]
    times 4 db 0xCC
b28:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    sub ebx, ebp
    fldl2e
    jg strict near x46
x46:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    test bx, bp
    push si
    pop ax
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    add [word 4112], al
    mov bx, [fs:word 4184]
    mov si, 0xFD67
    mov di, 0x5003
    mov cx, 1
    rep movsd
    push esp
    pop ebp
    cmp ah, [ss:si+16293]
    int 49
    dw 0x8D5
    jmp strict near b29 + 0
    times 14 db 0xCC
b29:
    mov di, x47
    call di
    jmp strict near x48
x47:
    test word [bx+si-32218], -2
    mov word [ss:word 64077], -103
    ret
x48:
    mov sp, 1
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x49:
    push word [bx+si+21030]
x50:
    mov sp, 0x84C0
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    jp strict near x51
    mov cx, 0
x52:
    div cx
x53:
    mov esi, [es:bp+1031]
    add eax, 0
    int 0x61
x51:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    push word 97
    test si, dx
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fmul st0, st0
    fnclex
    fldcw word [fs:bp-21605]
    fldpi
    fldpi
    fmulp st1, st0
    fwait
    fstp st0
    fnclex
    fldcw word [fs:bp-29795]
    int 49
    dw 0x8C5
    jmp word [fs:bx+4064]
    times 5 db 0xCC
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b30:
    or ecx, [ss:ebp+ebp*4-135920]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x54:
    push word [gs:dword 0x80000000]
    times 15 db 0xCC
x55:
    fistp word [bx-30877]
    sub dx, 2
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    sub [ds:ebp*4-101151], ax
    cli
    adc dl, [gs:bp+11120]
    sti
    int 49
    dw 0x8D5
    jmp word far [fs:bx+12258]
b31:
    db 0x66
    enter 16, 0
    db 0x66
    leave
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    fsqrt
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xA008
    mov si, 0xF000
    mov cx, 40
x56:
    fild word [di+4]
    fistp dword [si+4]
    add di, 2
    add si, 2
    dec cx
    jnz strict near x56
    int 49
    dw 0x8D4
    jmp word 0x8000:b32
b32:
    lea esp, [ebp-1996]
    cmp eax, -71
    pushfd
    popfd
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    lea cx, [bx+si-26862]
    mov esi, [fs:bx+di-12401]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fcom dword [ds:bp+932]
    fnstsw ax
    and ax, 0xFDFF
    push dx
    fnclex
    fldcw word [fs:si+20586]
    fld1
    fldz
    fdiv st1, st0
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    db 0xD5, 0xE7
    mov si, 0xA058
    fld1
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bp+si+11093]
    int 49
    dw 0xC4
b33:
    lea esp, [esp-8]
    cmp ecx, -3
    pushf
    popf
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    xor cl, [bp+si+23688]
    mul si
    pop word [di-7064]
    xor ebx, eax
    xchg esi, [ds:bp+di+31548]
    push word 0xDFF0
    pop ss
    mov sp, 0x7100
    push di
    push si
    call word far [fs:bp-13393]
    jmp strict near x58
x57:
    sub bp, [gs:word 63488]
    add eax, 2
    retf 4
x58:
    int 49
    dw 0x8D5
    jmp word far [fs:di-28645]
b34:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    inc bx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dh, ah
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    push bx
    mov bx, [ss:word 28926]
    pop dx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [es:di-20193]
    fild word [es:di-92]
    fscale
    fstp st1
    fstp tword [di+1]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fcom dword [di]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [di-16463]
    int 49
    dw 0x8D5
    jmp word 0xB000:b35
b35:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    xchg si, bx
    mov ecx, [fs:dword 28793]
    lfs di, [fs:ecx-12315]
    mov esi, [di+28580]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [di-4], -25
    int 0x62
    mov [di+12201], si
    mov bl, [di+1]
    jo strict near x59
    sub ax, 1
    enter 0, 0
    leave
    or dword [di+1], 83
x59:
    shld si, di, 9
    int 49
    dw 0xC5
    mov bp, b36
    jmp bp
b36:
    cmp esi, edi
    pushf
    sti
    mov ax, [di+29231]
    popf
    push word 0x3A43
    push word 0xB000
    push word x60
    iretw
x60:
    xchg dx, [di+3]
    mov dx, 0xFFFF
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    popad
    mov [es:di+32748], cl
    int 49
    dw 0x8D5
    jmp strict near b37 + 0
    times 18 db 0xCC
b37:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xor byte [ecx-47], 30
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov [di], al
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    adc esi, 16384
    add dx, -4096
    int 0x62
    jge strict near x61
    mov bx, [di-25785]
x61:
    or bx, 0x10
    bsf di, bx
    or ax, 0x4000
    bsf ax, ax
    cmp ebp, -50
    pushfw
    popfw
    jz short x62
    inc word [es:word 45057]
x62:
    mov dx, 0xC010
    int 49
    dw 0x8D5
    jmp word 0x9000:b38
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
b38:
    mov di, 0xF6F8
    lea si, [di]
    add [ecx-20612], di
    int 54
    fsubr qword [di+132]
    xor esi, ebp
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    sub si, [ecx+ecx*8-337228]
    int 49
    dw 0x8D5
    jmp strict near b39 + 0
b39:
    or [di], bx
    shld word [gs:di-14056], dx, 1
    db 0xD5, 0x2F
    bt bp, 10
    int 49
    dw 0x1
    jmp word [fs:di+31113]
b40:
x63:
    arpl bp, bp
    times 16 db 0xCC
x64:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    stc
    push word 0xC20B
    pop ds
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    xor cx, si
    fnclex
    fldcw word [fs:di+22924]
    fldpi
    fldpi
    fmulp st1, st0
    inc cx
    movzx eax, word [di]
    fldcw word [fs:di+31118]
    fstp st0
    fnclex
    fldcw word [fs:di+22928]
x65:
    mov eax, cr0
x66:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xB108
    mov sp, bp
    push word 12886
    dec byte [dword 63232]
    int 0x60
    int 49
    dw 0x8D5
    jmp word 0x8000:b41
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b41:
    push cx
    call word 0x8000:x67
    jmp strict near x68
x67:
    mov esi, 0xB110
    int 0x61
    retf 2
x68:
    cli
    mov bx, [es:di+23372]
    call strict near x69
    jmp strict near x70
x69:
    mov dword [esi+esi*4-181312], 708682318
    and byte [ds:bp+12], 115
    ret
x70:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xA20D
    mov dx, 0
    div cx
    int 52
    mov cx, 0xFF50
    test cx, si
    int 49
    dw 0x8C5
    jmp word 0x9000:b42
    times 8 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b42:
    mov si, 0x7FD4
    mov di, 0x8084
    mov cx, 33
    std
    rep stosd
    cld
    cli
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    xor ecx, -4096
    mov si, 0x2F51
    mov di, 0x9001
    mov cx, 4
    rep stosd
    mov di, 0xEF
    cli
    inc byte [word 49008]
    sti
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x71:
    db 0x66, 0xE9
    dd 0x28C0A
x72:
    mov [di+11938], cx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 809
    btr word [ds:bp+si+8354], di
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edi, esi
    int 0x60
    int 49
    dw 0x8D5
    mov dx, b43
    jmp dx
b43:
    mov ecx, 0xC104
    xchg esp, ecx
    pushaw
    popaw
    push dword 0x3282
    push dword 0x9000
    push dword x73
    iretd
x73:
    fucom st1
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    movzx eax, word [si-11172]
    call word [fs:bp+si+12337]
    jmp strict near x75
x74:
    cmp edx, edx
    int 0x61
    int 0x60
    mov [esi-11303], dl
    int 0x63
    ret
x75:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [si-11288], 17874
    int 49
    dw 0x8D5
    jmp word far [fs:di+28004]
b44:
    mov fs, word [fs:bp+si+20537]
    mov [ds:bp+si+9044], dx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFE
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x76:
    popad
    times 19 db 0xCC
x77:
    mov sp, 0xC104
    movzx ebp, word [ds:bp+si-4369]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x2584
    xlatb
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx+di-13835], cx
    push bp
    mov ax, [ss:bx+di-26539]
    pop bx
    mov dx, 0x7F54
    int 54
    faddp st1, st0
    int 0x60
    int 49
    dw 0x8D5
    jmp word far [fs:si-26749]
    times 16 db 0xCC
b45:
    pushf
    cli
    mov esi, [di+3112]
    popf
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dx, [es:di-4907]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [di+11307], bh
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x335
    mov dword [di-128], 0x3
    xor edx, edx
    div dword [di-128]
    mov ax, [di+16]
    int3
    mov bp, 0x5F50
    int 49
    dw 0x0
    jmp strict near b46 + 0
b46:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    cmp eax, edx
    lahf
    mov [di], dx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 1
x78:
    mov word [ds:bp+di+19671], -10
    add dh, [dword 809]
    loop x78
    mov [es:di-809], bp
    call word 0xA000:x79
    jmp strict near x80
x79:
    movzx eax, word [ds:bp+di-808]
    sti
    retf
x80:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fsubr qword [word 811]
    add bp, [word 24404]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [dword 12112], 32451
    int 0x62
    int 49
    dw 0x8D5
b47:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ebx, word [di+2]
    int 54
    fild dword [di-1]
    fxam
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x81:
    cmpxchg [gs:dword 0x10001], ah
x82:
    inc ax
    call word 0x8000:x83
    jmp strict near x84
x83:
    bt word [di-9179], 12
    retf
x84:
    push bx
    mov ax, x85
    call ax
    jmp strict near x86
x85:
    rcr dword [di+1], 1
    mov bx, [fs:di+25520]
    cmp bx, bx
    pushf
    popf
    ret 2
x86:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x8F48
    mov di, 0xCFF4
    mov cx, [fs:bx-22651]
    repne scasd
    push dword 0x3217
    push dword 0x8000
    push dword x87
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
x87:
    int 49
    dw 0x8D5
    jmp word 0x9000:b48
    times 20 db 0xCC
b48:
    mov edi, edx
    mov si, 0xBF4D
    int 0x60
    neg byte [dword 8040]
    enter 16, 0
    mov [bx+12], edi
    leave
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dx, bx
    sub [bx-24584], dx
    int 49
    dw 0x8D5
    jmp strict near b49 + 0
    times 11 db 0xCC
b49:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 7
    rol si, cl
    mov esi, 0xC0C
    mov edi, 0xC8FB
    mov ecx, 4
    std
    a32 repne cmpsd
    cld
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x88:
    clts
    times 18 db 0xCC
x89:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x90:
    push word 5
x91:
    mov sp, 0xC104
    pushfd
    popfd
    int 0x61
    int 49
    dw 0x8D5
    jmp strict near b50 + 0
    times 4 db 0xCC
b50:
    cmp dx, [gs:bx-12112]
    mov sp, 1
x92:
    push word 5
    times 12 db 0xCC
x93:
    mov sp, 0xC104
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    push ax
    mov dx, x94
    call dx
    jmp strict near x95
x94:
    lea bx, [bx-11837]
    cmp [dword 16209], cx
    ret 4
x95:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    xor di, di
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [fs:bx+30149]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    add dword [bx+3], 86
    int 49
    dw 0x8D5
    push word 0x3A82
    push word 0xA000
    push word b51
    iretw
    times 4 db 0xCC
b51:
    int 54
    fldz
    fstp st0
    mov cx, 0xF11B
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    jge strict near x96
    movzx edx, word [di-8345]
    mov [es:dword 57342], dh
    xor [dword 0], ax
x96:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [di-12560]
    frstor [gs:bx+di+32405]
    mov di, 0x6FA0
    mov cx, 27
    mov eax, 0x1
    rep stosd
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    adc byte [bx+32369], -26
    int 49
    dw 0x8D5
    push word 0xB000
    push word b52
    retf
    times 20 db 0xCC
b52:
    pushaw
    popaw
    lea eax, [bx-18715]
    cli
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0xF11C
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ds, word [fs:di+5847]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    mov bp, b53
    jmp bp
    times 17 db 0xCC
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
b53:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lgs ax, [fs:word 42725]
    xor edx, [eax-24566]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, x97
    call di
    jmp strict near x98
x97:
    ret
x98:
    add esp, [fs:bx-18994]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [bx-31413]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x4112
    db 0x66
    enter 8, 4
    movzx ecx, cl
    db 0x66
    leave
    int 49
    dw 0x8D5
b54:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bp, 16384
    mov sp, 0xFFFF
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x99:
    ret
x100:
    mov sp, 0x4102
    mov ss, word [fs:bx+30162]
    mov sp, 0x4D00
    push esp
    pop ecx
    sub di, -4
    ficom word [bx+20535]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    add bp, 4096
    int 49
    dw 0x8D5
    jmp word 0xA000:b55
    times 16 db 0xCC
b55:
    mov bx, [ebp+5024]
x101:
    xchg ax, [gs:word 0xFFFF]
x102:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    jnz short x103
    sbb ax, bp
x103:
    pop edx
    pop ecx
    pop edi
    int 49
    dw 0x8D5
    jmp word 0x8000:b56
    times ((((0x1000 - 26 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 26 - ($ - $$)) & 0xFFF) : 0) nop
b56:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    daa
    push edx
    mov ebx, [ds:bp-6058]
    pop esi
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov [word 20762], al
    fldz
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmp di, bx
    int 0x62
    int 49
    dw 0x8D5
    jmp word [fs:bp+13793]
    times 19 db 0xCC
b57:
    int 0x62
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    mov bp, [ds:bp-6056]
    pop bx
    btc eax, 27
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    cmp esi, -100
    int 0x60
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    adc bp, si
    int 49
    dw 0x8D5
    jmp strict near b58 + 0
    times 13 db 0xCC
b58:
    push word [es:word 45064]
    mov [gs:word 8946], esi
    mov si, [gs:word 13072]
    push word 0xCA60
    pop es
    fld dword [word 63820]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    push dword [es:word 59904]
    pop dword [word 26959]
    int 49
    dw 0x8D5
    jmp word 0xB000:b59
b59:
    jnz strict near x104
    mov ecx, 7
    mov edx, 7
x105:
    div ecx
x106:
    sub ah, al
    mov bp, 0x89FC
x104:
    push si
    push dx
    call strict near x107
    jmp strict near x108
x107:
    shl di, 4
    mov bp, [fs:word 42741]
    mov [es:bp+31572], bp
    ret 4
x108:
    shr edx, 1
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bp, bp
    int 0x61
    int 0x62
    mov cx, [gs:esp-10770]
    int 49
    dw 0x8D5
    jmp word 0x9000:b60
b60:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [ds:bp-14143]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [ds:bp-5022]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x7A04
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x109:
    cmp ebx, edi
    sbb ax, bp
    and bp, [bx-4]
    mov [es:ebx-5], bp
    loop x109
    int 49
    dw 0x8C5
    jmp word 0x8000:b61
b61:
    and [bx+132], edi
    cmp si, 4096
    sub sp, -8172
    db 0x66
    enter 16, 0
    mov [ds:bp+19547], ecx
    db 0x66
    leave
    mov ax, [fs:word 50935]
    pushaw
    popaw
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    ror byte [bx-12468], 1
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 1
x110:
    mov dx, [es:bx-6]
    or dx, ax
    xor dx, [ds:ebx-8340]
    loop x110
    int 49
    dw 0x8C5
    jmp strict near b62 + 0
    times 19 db 0xCC
b62:
    mov [es:word 51713], bp
    bswap eax
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3A06
    popfw
    call strict near x111
    jmp strict near x112
x111:
    sti
    mov [bx-12469], bx
    lea dx, [bx-11218]
    or bx, 1
    ret
x112:
    call strict near x113
    jmp strict near x114
x113:
    sub edx, 16384
    int 0x63
    add eax, 4
    ret
x114:
    mov cx, 2
x115:
    mov dl, [bx+24396]
    mov ebp, [bx-22647]
    cmp edi, 87
    loopne x115
    mov si, [fs:bx+11508]
    int 49
    dw 0x8D5
    jmp word 0x9000:b63
    times 22 db 0xCC
b63:
    int 0x62
    pushfd
    popfd
    mov si, x116
    call si
    jmp strict near x117
x116:
    int 0x60
    mov bp, 0x0
    ret
x117:
    jnp strict near x118
    mov word [ebx-24758], 14699
x118:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    add [bx-31113], cl
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    mov sp, 0xFFFF
x119:
    pop cx
x120:
    mov sp, 0x6CF6
    int 49
    dw 0x8D5
    push word b64
    ret
b64:
    seta byte [bx+3]
    mov di, [fs:bp+26363]
    mov cx, 9
x121:
    mov ebx, [esp-27893]
    mov [ss:di+4768], bp
    xor [di+4], bx
    loop x121
    mov [bp+di+4768], si
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    jnp strict near x122
    add ebx, 1
x122:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    smsw word [bp-25359]
    sgdt [ds:bp+di-1808]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    jmp word 0xA000:b65
    times 1 db 0xCC
b65:
    push si
    call strict near x123
    jmp strict near x124
x123:
    mov byte [ds:bp-2222], -71
    ret 2
x124:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fnsave [esp+28559]
    mov si, 0xBA4A
    frstor [si+3739]
    mov di, 0x3995
    mov cx, 27
    mov eax, 0x8000
    rep stosd
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    fstp tword [di+24518]
    push dx
    pop bx
    int 49
    dw 0x8C5
    jmp word 0x9000:b66
    times 10 db 0xCC
b66:
    mov cx, 0xCE8
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [es:bp+si+16294]
    mov si, 0xFFFF
    frstor [es:bp-1552]
    mov di, 0xF9F0
    mov cx, 27
    mov eax, 0xFFFFFFFE
    rep stosd
    mov ax, [es:di-93]
    int 54
    fild dword [esp+28662]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ebx, word [di-49]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    jc strict near x125
x125:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    inc bx
    mov cx, 1
    sar dword [esp+37524], cl
    mov ebx, 0x951
    mov word [ds:bp+di], -20
    cmp bx, bp
    pushfd
    popfd
    int 49
    dw 0x8D5
    jmp strict near b67 + 0
    times 4 db 0xCC
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
b67:
    test dword [gs:ebx+6559], 1721283918
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    movzx edx, word [es:bx+si-12120]
    fld qword [es:word 28719]
    mov esi, 0x5951
    add ax, [ds:dword 2257]
    mov cx, 3
x126:
    loop x126
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    inc bp
    int 49
    dw 0x8D4
    mov bp, b68
    jmp bp
    times ((((0x1000 - 38 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 38 - ($ - $$)) & 0xFFF) : 0) nop
b68:
    db 0x66
    enter 0, 0
    db 0x66
    leave
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    dec dx
    fild word [bx]
    fild word [ds:ebx*2-2382]
    fprem1
    fstp st1
    fstp tword [bx+132]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [es:bx-20304], di
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fnsave [ss:bx-23661]
    frstor [bx-28685]
    mov di, 0x9F4
    mov cx, 27
    mov eax, 0x8000
    rep stosd
    int 49
    dw 0x8D5
    jmp word 0xA000:b69
    times 21 db 0xCC
b69:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [bx+di-2784], 0x30356B71
    xor edx, edx
    div dword [bx+di-2784]
    cli
    mov [bx+di-2261], bx
    sti
    mov ax, x127
    call ax
    jmp strict near x128
x127:
    mov di, [ss:ebx+5032]
    ret
x128:
    popaw
    push cx
    int 49
    dw 0x0
    jmp strict near b70 + 0
b70:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebp, 76
    int 0x61
    fld qword [dword 17083]
    int 0x61
    mov si, x129
    call si
    jmp strict near x130
x129:
    int 0x63
    mov di, 0xFFFF
    mov bp, [ss:di-29455]
    ret
x130:
    sbb word [es:dword 28979], -31
    mov bx, [fs:word 50941]
    test byte [es:di-5631], 18
    fninit
    int 49
    dw 0x8C5
    jmp word 0xB000:b71
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b71:
    cmp ecx, ebx
    pushf
    popf
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x131:
    out dx, eax
x132:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xCF4A
    mov es, si
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    push ax
    mov bx, x133
    call bx
    jmp strict near x134
x133:
    ret 2
x134:
    mov dl, [di+23505]
    int 49
    dw 0x8D5
b72:
    mov sp, [fs:dword 26367]
    pushfw
    popfw
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x595F
    mov di, 0x2CF3
    mov cx, [fs:si+19874]
    std
    rep stosd
    cld
    mov [gs:dword 26243], edx
    test [di+3213], ax
    int 49
    dw 0x8C5
    push word b73
    ret
b73:
    imul bh
    mov eax, [fs:si+19878]
    mov sp, 0xFFFF
x135:
    ret
x136:
    mov sp, 0xBCF2
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    fild dword [es:di+29759]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    or ch, ch
    mov bp, 0xFFFE
    int 49
    dw 0x8C5
    mov cx, b74
    jmp cx
    times 13 db 0xCC
b74:
    cmp cl, [ds:bp+di+11386]
    mov [si-20503], bx
    mov ebx, 0xCF6
    xchg esp, ebx
    push word [bx+di+648]
    pop word [si+25491]
    shld esi, ebp, 1
    sets byte [di-11493]
    cmp eax, esi
    int 0x62
    mov cx, 0xC800
    mov ss, cx
    mov esp, 0x58E6
    push word [gs:di-1232]
    push word 0xE000
    pop ss
    mov sp, 0x5000
    push ax
    pop di
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, ebp
    mov [es:eax+34564], bp
    int 49
    dw 0x8D5
    jmp strict near b75 + 0
b75:
    cmp cx, bx
    aas
    mov [bx+di-23009], bp
    int 49
    dw 0x11
    jmp word [fs:bp+di+11690]
    times 18 db 0xCC
b76:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebx, -85
    setbe byte [ebx+124]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    mov si, 0xE953
    mov di, 0x2B5E
    mov cx, [fs:si-16968]
    rep stosw
    push word 0x7FE0
    pop sp
    pushad
    popad
    fst dword [es:bx+di+17164]
    fbld tword [bx+di+258]
    fstp st0
    int 49
    dw 0x8D5
    jmp word 0x9000:b77
b77:
    add dx, -4
    mov cl, 1
    sar word [es:bx+si+25882], cl
    pushad
    popad
    mov dx, [es:bx+di-23792]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ecx, -97
    int 0x61
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [fs:bp+si-16964]
    jmp strict near x138
x137:
    imul cx, [word 65530], 20120
    mov bp, 0xFF
    rol di, 1
    bt bx, 5
    retf
x138:
    int 49
    dw 0x1
    push word 0x32D7
    push word 0xA000
    push word b78
    iretw
    times 4 db 0xCC
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b78:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    mov cx, 0xC800
    mov es, cx
    int 0x61
    mov word [gs:bp+12783], 12366
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:bx+14755], bp
    int 0x62
    int 49
    dw 0x8D5
    jmp strict near b79 + 0
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b79:
    lfs esi, [fs:bx+si+204]
    sbb [gs:si-4798], cx
    mov [gs:word 27390], dx
    mov [bx+si+17166], cx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:bx+si-30057]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xEFFE
    mov fs, di
    int 49
    dw 0x8D5
b80:
    fsubr qword [ebx+ebx*2-122248]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    xor ch, al
    call word [fs:bp+20479]
    jmp strict near x140
x139:
    mov [ds:bp+si-2369], edi
    lock and [word 34338], edi
    cmp dx, bx
    pushf
    sti
    or ebp, [gs:bx+di+1544]
    popf
    ret
x140:
    lea dx, [dword 61446]
    adc [es:esi+esi*8+27695], ax
    mov cx, 3
x141:
    mov [ebx], si
    loop x141
    int 49
    dw 0x0
    cmp esi, 16
    js strict near b81 + 0
    jns strict near b81 + 0
    times 18 db 0xCC
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b81:
    fidiv word [bx-17316]
    mov sp, 1
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x142:
    push ax
    times 7 db 0xCC
x143:
    mov sp, 0x1008
    lgs bp, [fs:bx-27634]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x144:
    test [fs:dword 0xFFFFFFF0], cx
    times 4 db 0xCC
x145:
    int 54
    fnclex
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jnz strict near x146
    cmp dx, [bx-1]
x146:
    mov bp, 0xFF
    push si
    push bp
    call word 0xA000:x147
    jmp strict near x148
x147:
    cli
    mov ecx, [ds:bp-17421]
    sti
    clc
    retf 4
x148:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    push word 0x3A03
    push word 0xB000
    push word b82
    iretw
b82:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0x9000:x149
    jmp strict near x150
x149:
    mov [bx+9942], di
    lock cmpxchg [ds:bp+3], ebp
    retf
x150:
    rcr ebp, 1
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [bx+19550]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push ecx
    pop esi
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    lgs dx, [fs:ebx-44006]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [bx+19582]
    pop dword [word 2384]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xC685
    pop ds
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xBD32
    cmc
    mov [ds:bp+6814], ecx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:bp-27682]
    int 49
    dw 0x8D5
    jmp strict near b83 + 0
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b83:
    push word 0xF000
    pop fs
    int 0x62
    mov bp, 0x1008
    enter 0, 3
    cli
    mov edx, [gs:bx+18791]
    sti
    leave
    sti
    mov cx, 20
x151:
    mov bp, [word 47023]
    cmp bp, [gs:word 19966]
    loope x151
    int 0x63
    lgs bp, [fs:esp+24810]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    bswap edi
    jcxz x152
    mov [ds:bp+8], bp
x152:
    add cx, si
    int 49
    dw 0x8D5
    jmp word [fs:bp-25745]
b84:
    mov ax, [ds:bp+1378]
    push ax
    mov di, [bp+14975]
    pop ax
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    sub [gs:bp+23175], bp
    fisub word [gs:dword 11918]
    int 49
    dw 0x8D5
    jmp strict near b85 + 0
    times 10 db 0xCC
b85:
    ja short x153
    sub cx, 4
x153:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [fs:bp+31601]
    jmp strict near x155
x154:
    sbb [ds:bp+12841], bl
    mov ebp, 0xD58B
    adc esi, [es:bp+14962]
    rol bl, 2
    retf
x155:
    fld tword [ds:bp]
    shl byte [gs:ebp-28043], 1
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 3490
    bts dword [ds:bp+si+29823], esi
    int 53
    cmp bx, si
    pushf
    popf
    les bx, [fs:bp+si+11727]
    cmpxchg [bx-10869], cl
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    pushf
    popf
    int 49
    dw 0x8D5
    mov cx, b86
    jmp cx
b86:
    and bp, bx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    cli
x156:
    lmsw si
    times 13 db 0xCC
x157:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    add ebx, 0
    int 0x61
    dec cx
    int 0x62
    int 49
    dw 0x8D5
    jmp strict near b87 + 0
    times 11 db 0xCC
b87:
    mov si, 0x17AC
    mov di, 0xB00E
    mov cx, [fs:di-16142]
    rep stosw
    cmp bl, [bx+si-26521]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:esi+6488]
    xor di, -4
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [word 42960]
    push word [es:di+41]
    pop word [bx+di+18374]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    add bp, si
    inc bx
    fild dword [ds:bp+si-8182]
    fxtract
    fstp qword [word 8188]
    fstp dword [es:ebp+12314]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    sub sp, 16356
    lea esp, [esp+4]
    mov dl, [si+64]
    int 49
    dw 0x8D5
    jmp strict near b88 + 0
    times 22 db 0xCC
    times ((((0x1000 - 46 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 46 - ($ - $$)) & 0xFFF) : 0) nop
b88:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    test bh, al
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x2074
    push ebx
    pop ecx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dx, dx
    int 0x61
    sub bl, [bx+si-22597]
    mov [es:ebp+26719], bl
    add cx, 16384
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x158:
    neg word [fs:word 0xFFFF]
x159:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [di+20637], di
    int 49
    dw 0x8D5
    js strict near b89 + 0
    jns strict near b89 + 0
    times 18 db 0xCC
b89:
    mov [ds:bp+si+26436], ecx
    mov bp, 0xD02A
    db 0x66
    enter 4, 4
    db 0x66
    leave
    mov si, 0xB7AB
    mov di, 0x800F
    mov cx, [fs:bp-24356]
    rep movsb
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    mov sp, [fs:bp+si-30420]
    push cx
    pop di
    enter 0, 0
    leave
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, dx
    mov ebp, [fs:bp+si-14034]
    int 49
    dw 0x8D5
    mov bp, b90
    jmp bp
    times 22 db 0xCC
b90:
    mov [si+18508], al
    mov edx, [di-29328]
    int 0x61
    fnclex
    fldcw word [fs:esp-3827]
    fldz
    fldz
    fdivp st1, st0
    fild dword [si-24578]
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:di+28946]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x160:
    push word [esi+2]
    times 15 db 0xCC
x161:
    mov sp, 0x6003
    push word 0x3AC6
    popfw
    add edi, 4
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    int 49
    dw 0x8D5
    jmp strict near b91 + 0
b91:
    jnz strict near x162
    cmp ax, [si-6956]
    mov bp, [word 22448]
x162:
    push bp
    call strict near x163
    jmp strict near x164
x163:
    mov [si-7092], ax
    sti
    sub ecx, -4096
    mov bx, 0x3062
    xlatb
    ret 2
x164:
    mov bx, [fs:bx-8014]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    int 49
    dw 0x8D5
    jmp strict near b92 + 0
    times 5 db 0xCC
b92:
    cli
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    mov ebp, 0x6007
    enter 8, 3
    mov cx, 0x1
    mov dx, 0
    div cx
    leave
    cmp ax, bx
    adc bx, 2
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
x165:
    db 0xF0
    inc edx
x166:
    pushf
    cli
    mov word [dword 47028], -60
    popf
    xor ax, [ds:bp+si+8185]
    btr word [es:si+17998], 1
    int 49
    dw 0x1
    jmp strict near b93 + 0
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b93:
    call word 0xB000:x167
    jmp strict near x168
x167:
    push word 0x3A47
    popfw
    retf
x168:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    push word 0xB9F7
    pop gs
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si-22445], bx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3A42
    popfw
    int 49
    dw 0x8D5
b94:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x169:
    out 0x41, ax
x170:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    cmp word [ds:esi*8-329132], -20
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si+4], bl
    mov dword [ds:bp+si-18106], 5
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    shr word [ds:bp+si-8201], 1
    xchg ch, [esi+14546]
    int 49
    dw 0x8C5
    jmp strict near b95 + 0
    times 13 db 0xCC
b95:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    add bx, -4096
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov [word 24647], dh
    push word 0xD72E
    pop gs
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x171:
    call strict near $ + 40
x172:
    mov sp, 0x6003
    push word 0x3292
    push word 0xB000
    push word x173
    iretw
x173:
    mov word [si-22429], 0xFFFF
    xor dx, dx
    div word [si-22429]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    movzx esi, word [es:ebp-4079]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    add bp, [es:bp+26784]
    mov ax, 0x2020
    mov sp, ax
    int 49
    dw 0x8D5
b96:
    mov [word 14255], ch
    add byte [es:word 6144], 63
    pushf
    sti
    aaa
    popf
    mov si, 0xE030
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:si+28638], bp
    int 49
    dw 0x8D5
b97:
    int 0x60
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si], bl
    neg word [dword 57393]
    mov [si], eax
    push dword 32
    int 49
    dw 0x8D5
    push word 0x3282
    push word 0xA000
    push word b98
    iretw
    times 18 db 0xCC
b98:
    test si, cx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    jg strict near x174
    mov cx, [fs:si+20710]
x174:
    adc esi, [si+4]
    mov bp, [fs:word 4376]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp word far [fs:bp-3845]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
b99:
    add dx, 4096
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 53
    call word [fs:bp+12543]
    jmp strict near x176
x175:
    cli
    mov dx, [dword 55218]
    imul cx, [word 16424], 124
    mov si, [fs:bp+12546]
    ret
x176:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fdiv qword [dword 51124]
    mov si, [fs:bp+si-28445]
    mov edx, [fs:word 28966]
    lock adc [ds:bp+2], dx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [es:dword 23173], -46
    mov [ds:bp+si+1937], bx
    sti
    xadd [ds:bp+si+4], esi
    int 49
    dw 0x8D5
    jmp strict near b100 + 0
    times 7 db 0xCC
b100:
    mov ax, 3426
    btc word [gs:word 23840], ax
    mov [gs:bp-770], dl
    test ebp, 2
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    cmc
    shrd word [ds:edx*4-89668], cx, 1
    lea ax, [edx+14244]
    mov bp, 0x77AD
    ror bl, 1
    sub bx, ax
    adc edi, [ds:bp+26611]
    mov di, x177
    call di
    jmp strict near x178
x177:
    inc bp
    ret
x178:
    push bx
    mov bx, [ss:edx-18334]
    int 49
    dw 0x8D5
    jc strict near b101 + 0
    jnc strict near b101 + 0
    times 9 db 0xCC
    times ((((0x1000 - 29 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 29 - ($ - $$)) & 0xFFF) : 0) nop
b101:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0x9FFC
    push word [ds:bp+64]
    fild word [es:bp-22438]
    fild word [es:edx-10152]
    fprem
    fstp st1
    fstp tword [ds:bp]
    xor ecx, [es:word 57358]
    fnclex
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lfs di, [fs:bp-1663]
    dec word [ds:bp+12288]
    int 49
    dw 0x8D5
    push word 0x9000
    push word b102
    retf
b102:
    jc short x179
    int 0x63
x179:
    test cx, bx
x180:
    in al, 0x40
x181:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [edx-4101]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    sbb word [es:bp-11464], -121
    dec di
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0
x182:
    div cx
x183:
    int 49
    dw 0x0
    jmp strict near b103 + 0
b103:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    int3
    push word 0xBA99
    pop ds
    mov di, 0xE2E1
    fild qword [ds:bp+di+7579]
    and cl, [gs:di-26049]
    cmp ebp, 51
    lahf
    bt dword [ds:bp+di-30487], 15
    int 49
    dw 0x1
    push word 0xA000
    push word b104
    retf
b104:
    mov bx, 0xB670
    mov si, 0x9674
    mov cx, 2
x184:
    mov [si+4], al
    mov [si+1], al
    mov ax, [bx]
    mov [si+8], ax
    add bx, 8
    add si, 4
    dec cx
    jnz strict near x184
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebx, -39
    int 0x60
    fnsave [es:dword 45073]
    frstor [es:bp+di+21890]
    mov di, 0xB011
    mov cx, 27
    mov eax, 0x7FFFFFFF
    rep stosd
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    jns strict near x185
    add di, [ds:bp+7866]
    or word [bx+si+10930], 0x1
    bsr di, [bx-16082]
x185:
    xor ax, 60
    jcxz x186
    add [es:bx+si-28500], bp
x186:
    cmp bx, di
    int 0x60
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    xor word [gs:bx-14689], -113
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [bx-8188], 13039
    int 49
    dw 0x8C5
    jmp strict near b105 + 0
    times 2 db 0xCC
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
b105:
    push ax
    call strict near x187
    jmp strict near x188
x187:
    ret 2
x188:
    jo strict near x189
    mov ax, 0xB704
    mov cx, 0x7E51
    mov dx, 0xD66F
x189:
    sar word [bx-8200], 1
    rcr word [bx+si+27012], 2
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov [dword 38528], bp
    mov esi, 0x865C
    mov edi, 0x1FBE
    mov ecx, 4
    a32 rep lodsd
    fbld tword [esi+12309]
    fstp st0
    xadd [bx-24560], cx
    shr edx, 1
    int 49
    dw 0x8C5
    jmp strict near b106 + 0
    times 4 db 0xCC
b106:
    mov edi, esi
    mov ss, word [fs:bx+23222]
    mov esp, 0x5CD8
    push ebp
    pop edx
    mov [gs:di-5903], dh
    cmp ebp, -114
    pushf
    popf
    ja short x190
    mov byte [es:bx+31120], -71
x190:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    or [si+10151], dh
    cli
    or cx, [es:bx+6542]
    mov ebx, [gs:di-31206]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    js short x191
    cmp ebx, 61
    pushf
    sti
    pushf
    sti
    mov si, 0x7F
    popf
    popf
x191:
    mov [di+3], dl
    int 49
    dw 0x8C5
    js strict near b107 + 0
    jns strict near b107 + 0
    times 18 db 0xCC
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b107:
x192:
    add [ss:dword 0x80000000], ebp
x193:
    cmp bx, bx
    pushf
    cli
x194:
    clts
x195:
    popf
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xD1A2
    pop es
    push word 0x7FFC
    pop sp
    db 0x66
    enter 8, 0
    mov [ds:bp+di-32756], edi
    db 0x66
    leave
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    mov bx, b108
    jmp bx
b108:
    mov cl, 7
    rcl word [es:bp-30151], cl
    btc dword [ds:bp-128], 20
    mul bl
    cmp di, [es:bp+di+14282]
    ja short x196
    mov [es:bp+di-30778], edi
x196:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    call word 0x9000:x197
    jmp strict near x198
x197:
    mov word [ds:bp+di-30638], 0x3
    xor dx, dx
    div word [ds:bp+di-30638]
x199:
    neg dword [es:dword 0x15C68]
    times 7 db 0xCC
x200:
    retf
x198:
    push esp
    pop esi
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    mov dx, [ss:si-2]
    int 54
    fild word [es:si+15828]
    int 49
    dw 0x0
    jmp strict near b109 + 0
    times 21 db 0xCC
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
b109:
    cli
    cmp ebp, -96
    js strict near x201
    mov ax, [si+26260]
    xor [di-3774], dx
    mov word [es:bp+di-10298], 1
x201:
    add esi, 0
    int 0x62
    push word [es:word 13793]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x202:
    call strict near $ + 40
x203:
    mov sp, 0x7FF8
    mov di, 0x0
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xC4634, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1197, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xD519A, 0xFFFFF, 0xF2, 0xC
    DESC 0x9E49C345, 0xFFFFF, 0xF2, 0xC
    DESC 0xCB728, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC6E96, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x337901F7, 0xFFFFF, 0xF3, 0xC
    DESC 0xE0000, 0xFFFF, 0xF3, 0x0
    DESC 0xC0000, 0xFFFF, 0xF3, 0x0
    DESC 0xD0000, 0xFFFF, 0xF3, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF3, 0x0
    DESC 0xE0010, 0xFFFF, 0xF3, 0x0
    DESC 0xC8000, 0xFFFF, 0xF3, 0x0
    DESC 0xC0031, 0xFFFF, 0xF2, 0x0
    DESC 0xE0000, 0xFFFF, 0xF3, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
fttab:
    dw x4, x5
    dw x6, x7
    dw x18, x19
    dw x24, x25
    dw x28, x29
    dw x31, x32
    dw x33, x34
    dw x44, x45
    dw x49, x50
    dw x52, x53
    dw x54, x55
    dw x63, x64
    dw x65, x66
    dw x71, x72
    dw x76, x77
    dw x81, x82
    dw x88, x89
    dw x90, x91
    dw x92, x93
    dw x99, x100
    dw x101, x102
    dw x105, x106
    dw x119, x120
    dw x131, x132
    dw x135, x136
    dw x142, x143
    dw x144, x145
    dw x156, x157
    dw x158, x159
    dw x160, x161
    dw x165, x166
    dw x169, x170
    dw x171, x172
    dw x180, x181
    dw x182, x183
    dw x192, x193
    dw x194, x195
    dw x199, x200
    dw x202, x203
ktab:
    times 32 db 0
    dw 0x9000
    dw 0xF000
    times 2 db 0
    dw 0x41AC
    dw 0xBBAD
    dw 0xD005
    times 3 db 0
    dd 33
    times 2 db 0
    dw 0xC006
    times 1 db 0
    dw x2
    times 2 db 0
    dw 0xBCB6
    times 4033 db 0
    dw 0x5ADE
    dw 0xF8E
    dw 0xE72B
    dw 8
    times 2 db 0
    dw 0x2
    dw 0xDDA8
    times 3 db 0
    dd 16
    dw 0x8222
    times 3 db 0
    dd 0xA0E0
    dw 0xDFF0
    dw b11
    dw 0xA000
    dd 0xFFFFE021
    dw x20
    dw 0x37C9
    dw 0xC550
    dw 0xC7FF
    dw b16
    dw 0x9000
    times 3 db 0
    dw 0xFFFF
    times 3 db 0
    dw 0x726
    dw 0xBFFF
    dw 0x400C
    dw 0xC800
    times 1 db 0
    dw x36
    dw 0xB000
    times 3 db 0
    dw x40
    times 2 db 0
    dw x42
    dw 0xB
    dw 0x427B
    dw b28
    times 1 db 0
    dw 0x7F
    times 1 db 0
    dw 0x35F
    dw 0x37F
    dw b30
    dw b31
    dw 0xA000
    times 1 db 0
    dd 0x1
    times 1 db 0
    dw 0x37B
    dw 0x37F
    dw x57
    dw 0x9000
    dw b34
    dw 0xA000
    times 2 db 0
    dd 0xA098
    dw 0xA068
    dw 0xF000
    dw b40
    times 1 db 0
    dw 0x35F
    dw 0x37F
    dw 0x37F
    dw x74
    times 1 db 0
    dw b44
    dw 0xA000
    times 1 db 0
    dw 0xEA9C
    dw b45
    dw 0x8000
    times 1 db 0
    dw 0x1F58
    times 2 db 0
    dw 2
    times 1 db 0
    dw 0x3
    times 1 db 0
    dw 0xC16B
    dw 0xD004
    dw 0xBDD1
    dd 0xFFFF7FFE
    dw 0xC031
    times 2 db 0
    dw 0x4D00
    dw b57
    dw 0x746B
    dw 0xEA08
    dw 0x3140
    dw 0x80
    dw 0xFCF4
    dw 0xBCF2
    dw 4
    times 2 db 0
    dd 0x5961
    dw b76
    dw 0
    dw x137
    dw 0x8000
    dd 0x951
    dw 0xF000
    times 3 db 0
    dd 0x1008
    dw x139
    dw 0xBCF2
    dw 0xC400
    times 3 db 0
    dw 0xF7F
    times 3 db 0
    dw 0xD140
    dw 0xC720
    dw 0xFFFE
    dw 0xD587
    dw 0xBFFF
    dw b84
    dw x154
    dw 0x9000
    dw 0x0
    dw 0xBFFF
    dw 3
    times 2 db 0
    dw 0x1FF8
    dw 9
    times 2 db 0
    dw 0x6003
    dd 0xC95B
    dw 0x37E
    dw 0x37F
    dw 0x305E
    dw 0xCF78
    dw 0x4020
    times 1 db 0
    dw b99
    dw 0xB000
    dw x175
    times 1 db 0
    dw 0x4021
    dw 0xFFFE
    dd 0x67B8
    dw 0x77F
    times 3 db 0
    dw 0x57B0
    dw 0xF000
    times 3 db 0
    dw 0xE000
    dd 0x5CD8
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
    mov dword [NIDT + 3 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 4 * 8], 0x00080000 + h0i
    mov dword [NIDT + 4 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 50 * 8], 0x00080000 + h0i
    mov dword [NIDT + 50 * 8 + 4], 0x0000EF00
    mov dword [NIDT + 51 * 8], 0x00080000 + h0i
    mov dword [NIDT + 51 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 52 * 8], 0x00080000 + h0i
    mov dword [NIDT + 52 * 8 + 4], 0x0000EE00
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
    mov ecx, 1103
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x5EBA95F9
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
    mov edi, 0x80
x204:
    mov eax, edi
    sub eax, 0x80
    and eax, 0xF
    shl eax, 12
    add eax, 0x10005
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0xC0
    jb x204
    mov edi, 0xC0
x205:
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
    jb x205
    mov edi, 0xE0
x206:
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
    jb x206
    mov edi, 0xF0
x207:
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
    jb x207
    mov edi, 0x27
x208:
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
    jb x208
    mov edi, 0x28
x209:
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
    jb x209
    mov edi, 0xF8
x210:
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
    jb x210
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xB99C
    push dword 0xEFFF
    push dword 0xDC05
    push dword 0xD000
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
