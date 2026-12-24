; p2i_rpg19: random virtual-8086 code whose pages keep vanishing, under a monitor, with task switches, 19 of 21: every block's registers, flags and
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 64, 110 blocks, at most 12 pages there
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
NFT   equ 38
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
vh0:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    cmp ax, 7
    int 0x61
    sti
    cmp ax, 7
    int 0x63
    add word [0x12E], 0x7F29
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
vh1:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    add word [0x1FA], 0x7DB8
    rol dword [0x1B6], 3
    sti
    cli
    pop ax
    pop ds
    iretw
vh2:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    add word [0x17D], 0x356B
    sti
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
vh3:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    rol dword [0x1A8], 2
    pushf
    pop ax
    and ax, 0x3200
    add [0x2A0], ax
    sti
    pop ax
    pop ds
    iretw
BITS 32
BITS 32
tka:
    xadd [ds:dword 0xF8297], ecx
    rol ecx, 12
    push edx
    pop ecx
    lea ebp, [ebp+edx*2+3238]
    sub esi, [ds:dword 0xF818D]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    movzx esi, word [ds:dword 0xF8157]
    not esi
    rol ebx, 25
    imul ebp, [ds:dword 0xF8017]
    push dword [ds:dword 0xF81A3]
    add edi, [esp]
    pop dword [ds:dword 0xF81A3]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    rol ecx, 4
    push dword [ds:dword 0xF82B6]
    add edi, [esp]
    pop dword [ds:dword 0xF82B6]
    lea ebp, [ebp+ecx*2+3306]
    xadd [ds:dword 0xF8218], ecx
    rol ebp, 25
    add eax, [ds:dword 0xDAF00]
    add ebx, [ds:dword 0xF82AB]
    fild dword [ds:dword 0xF82AB]
    fistp dword [ds:dword 0xF812F]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    push dword tka + 0x20000
    ret
tkb:
    rol ebp, 30
    movzx eax, word [ds:dword 0xF835F]
    not eax
    push dword [ds:dword 0xF8208]
    add ebx, [esp]
    pop dword [ds:dword 0xF8208]
    movzx edi, word [ds:dword 0xF837E]
    not edi
    rol eax, 11
    sub ebx, [ds:dword 0xF837D]
    push dword [ds:dword 0xF80C5]
    add ebx, [esp]
    pop dword [ds:dword 0xF80C5]
    int 58
    jmp dword 0x73:0x63050677
    xor ebx, [ds:dword 0xF81FA]
    sub edx, [ds:dword 0xF83AE]
    push edi
    pop esi
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x63050677
    add [ds:dword 0xF8115], edi
    xor eax, [ds:dword 0xF81FF]
    push dword [ds:dword 0xF8220]
    add esi, [esp]
    pop dword [ds:dword 0xF8220]
    xadd [ds:dword 0xF82BF], edi
    add [ds:dword 0xF8199], edx
    sub esi, [ds:dword 0xF816D]
    rol eax, 5
    xor eax, [ds:dword 0xF804E]
    fild dword [ds:dword 0xF804E]
    fistp dword [ds:dword 0xF80B8]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x63050677
    xadd [ds:dword 0xF804F], esi
    xadd [ds:dword 0xF8132], eax
    bswap edx
    bswap eax
    push dword [ds:dword 0xF8312]
    add ebp, [esp]
    pop dword [ds:dword 0xF8312]
    movzx ebx, word [ds:dword 0xF8288]
    not ebx
    rol ebx, 3
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x63050677
    xadd [ds:dword 0xF834B], ebp
    push dword [ds:dword 0xF827D]
    add ebx, [esp]
    pop dword [ds:dword 0xF827D]
    add ebx, [ds:dword 0xC787B]
    fild dword [ds:dword 0xF81D1]
    fistp dword [ds:dword 0xF83D8]
    int 58
    jmp dword 0x73:0x63050677
    push dword tkb + 0x20000
    ret
lstart:
BITS 16
b0:
x1:
    db 0x66, 0xE9
    dd 0x24DAE
    times 17 db 0xCC
x2:
    mov ax, 0xBB9D
    mov gs, ax
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
x3:
    cmpxchg [ss:word 0xFFFF], cx
    times 6 db 0xCC
x4:
    push esp
    pop ebp
    int 49
    dw 0x8D5
    jmp word [fs:ebp-24544]
b1:
x5:
    call word near [ds:dword 0x19E2C]
    times 4 db 0xCC
x6:
    int 54
    fld qword [ds:bp+64]
    bt word [dword 57545], 5
    pushad
    popad
    int 49
    dw 0x1
    jmp word [fs:bp-8158]
    times 18 db 0xCC
b2:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [fs:bp-16348]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lgs ax, [fs:dword 16424]
    lfs bx, [fs:bp-16404]
    fcomp dword [bx-29913]
    mov bp, 0x8020
    db 0x66
    enter 8, 2
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    sub esi, ecx
    db 0x66
    leave
    and [bx-32], cx
    cmp ax, [gs:ebp+ebp*2-70473]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    or si, 0x10
    bsf bx, si
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:ebp+ebp*8-262432], dx
    int 49
    dw 0x40
    push word 0xB000
    push word b3
    retf
b3:
    push word 0x6003
    pop sp
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [gs:dword 49119], 51
    or ax, [ds:bp-1]
    push word 0xD5CE
    pop ds
    int 49
    dw 0x8C5
    jmp strict near b4 + 0
    times 23 db 0xCC
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b4:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    cmp cx, bp
    aaa
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [fs:ebp-11504]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    or [gs:ebp+30945], cx
    fld dword [ds:bp-1]
    mov cl, 5
    rcr dh, cl
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, ecx
    int 0x60
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0x0
    int 49
    dw 0x8D5
    jmp word 0x8000:b5
    times ((((0x1000 - 38 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 38 - ($ - $$)) & 0xFFF) : 0) nop
b5:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov byte [eax+4888], -84
    mov si, 0x6320
    mov bx, 0x2A8
    mov cx, 40
x7:
    xor [si+4], ax
    mov word [bx+1], 0x55
    add si, -4
    add bx, 4
    dec cx
    jnz strict near x7
    cmp ebp, -55
    adc ebp, [si+14480]
    int 56
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    adc [bx-25579], bx
    mov [bx+8148], dx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x8:
    test [gs:dword 0x1FFFF], dh
x9:
    aaa
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    cmp eax, -66
    int 0x60
    int 56
    int 49
    dw 0x8D5
    jmp word 0xA000:b6
    times 20 db 0xCC
b6:
    mov [gs:si-29343], si
    mov di, [gs:esp+4060]
    push esp
    pop esi
    mov [gs:bx+si-23996], ax
    int 49
    dw 0x8D5
    jmp word far [fs:bx+12268]
b7:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [esi-23736]
    push di
    push cx
    mov si, x10
    call si
    jmp strict near x11
x10:
    mov eax, 0x350
    int 56
    ret 4
x11:
    add word [gs:bx+8281], -58
    mov ax, [fs:bx+12275]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:bx-17256], ah
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    int 49
    dw 0x8D5
    jmp strict near b8 + 0
    times 9 db 0xCC
b8:
    int 0x60
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    test bx, dx
    xadd [gs:bx+5256], ebp
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    int 54
    fld tword [gs:bx+27026]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [eax-62], ecx
    js short x12
    mov byte [gs:bx+19606], 58
x12:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fld st1
    int 49
    dw 0x8D5
    jmp word far [fs:bx+28663]
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b9:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x3256
    push dword 0xA000
    push dword x13
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
x13:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xC800
    pop gs
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xC800
    pop ss
    mov sp, 0x9000
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x388
    lea esp, [esp-1]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    lea si, [bx-840]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    ror word [bx+si+16], 1
    int 49
    dw 0x8D5
    jmp word 0xB000:b10
b10:
    push word 0x3AC7
    popfw
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [word 33569]
    frstor [eax+32665]
    mov di, 0xA61
    mov cx, 27
    mov eax, 0x6582C30C
    rep stosd
    int 0x60
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [bx+di-30078]
    xor word [ss:bx+di+16875], 14
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push word [ss:bx+si-9960]
    pop word [gs:esp+20521]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x14:
    invd
x15:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x16
    jmp strict near x17
x16:
    movzx edi, word [ss:bx+si+23734]
    and word [esp-19631], -42
    imul word [bx+si+28634]
    ret
x17:
    sbb cx, bp
    lea esp, [esp-4]
    int 49
    dw 0x8D5
b11:
    sti
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x18:
    shl word [gs:word 0xFFFF], 1
    times 2 db 0xCC
x19:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    bt word [bx+28631], 3
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx+si-840], bp
    int 49
    dw 0x1
    jmp strict near b12 + 0
b12:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    shr dx, 1
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    adc bx, [bx+si-28714]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esp+19557], di
    imul dx, [es:si+6751], 10694
    cmp bp, bp
    pushf
    popf
    mov bx, 0x6420
    mov di, 0x8324
    mov cx, 3
x20:
    movzx eax, byte [bx+1]
    inc word [di-4]
    add bx, 8
    add di, 4
    dec cx
    jnz strict near x20
    int 49
    dw 0x8D4
b13:
    int 56
    lea dx, [bx+di+6299]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov sp, 0xFFFF
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x21:
    ret
    times 16 db 0xCC
x22:
    mov sp, 0x8FFB
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, 117
    int 0x61
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:dword 4932]
    push word 0x3A02
    popfw
    int 49
    dw 0x8D5
    jmp word 0xA000:b14
b14:
    mov dword [gs:bx-17149], 728750523
x23:
    lmsw word [dword 25720]
x24:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    lea ax, [bx+di+25016]
    aam
    add ecx, 0
    jnc short x25
    mov [gs:di+22956], bh
x25:
    lgs cx, [fs:esp+17254]
    push bx
    pop di
    mov [dword 25780], ax
    int 49
    dw 0x8D5
    jmp word [fs:bx+si-20717]
b15:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    mov [bx+si-128], si
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sub dx, [bx+di-25653]
    pop word [ss:di+19400]
    int 56
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    adc ecx, -4096
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    int 0x60
    push word 0xC61E
    pop gs
    mov si, 0x630E
    mov di, 0xA56
    mov cx, 9
    rep movsw
    int 49
    dw 0x8D5
    jmp word 0xB000:b16
    times 7 db 0xCC
b16:
    btr bp, 11
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push word 8
    push bp
    pop ax
    mov ds, word [fs:dword 21325]
    cmp edx, eax
    int 0x63
    mov cx, 0xB153
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    sub dx, 4096
    mov di, 0xC800
    mov es, di
    adc dh, [bx-27584]
    int 0x60
    int 49
    dw 0x8D5
    jmp word [fs:si-20433]
b17:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    stc
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [di-28919]
    mov [bx+25668], bx
    cli
    int 49
    dw 0x8D5
    jmp word 0x8000:b18
    times 12 db 0xCC
b18:
    mov [bx+di+14348], ax
    xchg bx, si
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [dword 25658]
    fild word [di-25540]
    fprem1
    fstp st1
    fstp tword [si-128]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ss:si+19408], esi
    push word 110
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    adc bx, dx
    push word [ss:di-26626]
    lea esp, [esp-8]
    mov dx, [gs:word 30120]
    mov eax, [fs:si-12519]
    int 49
    dw 0x8D5
    mov bx, b19
    jmp bx
b19:
    mov si, 0x4880
    mov di, 0x2FFC
    mov cx, 64
    std
    rep movsd
    cld
    pushaw
    popaw
    mov sp, 1
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x26:
    push si
x27:
    mov sp, 0xFD4
    add cx, ax
    push cx
    push ax
    mov dx, x28
    call dx
    jmp strict near x29
x28:
x30:
    movzx ax, byte [es:dword 0x10004]
x31:
    ret 4
x29:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [di+6276]
    mov ebx, [gs:di+27470]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov gs, word [fs:eax*8-463274]
    mov al, [es:di-28404]
    int 49
    dw 0x8D5
    push word b20
    ret
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b20:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    lgs di, [fs:di+1116]
    int 0x63
    movsx edx, word [si-6145]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    lss sp, [fs:si-5156]
    lea esp, [esp+4]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    jge strict near x32
    mov [di+4], esi
    sub bp, [es:word 52129]
x32:
    lgs ebp, [fs:dword 29536]
    adc ecx, 37
    push esp
    pop ecx
    int 56
    int 49
    dw 0x8D5
    push word b21
    ret
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b21:
    or cl, bl
    int 54
    fld dword [di+18821]
    mov dh, [es:bp+di+20777]
    int 56
    mov bx, [ds:bp+di+24799]
    int 49
    dw 0x8C5
    jmp word 0x9000:b22
b22:
    mov edi, 0x535A
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [ebp]
    fstp st0
    ja strict near x33
    mov ax, 0x3EA4
x33:
    mov ah, [gs:di-25434]
    cli
    sti
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [es:edi*2-9860]
    frstor [es:word 32816]
    mov di, 0x8030
    mov cx, 27
    mov eax, 0xA1C24186
    rep stosd
    int 49
    dw 0x8C5
b23:
    shld dx, bp, 1
    shrd word [si+5468], si, 10
x34:
    add al, [ss:dword 0x10001]
x35:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [fs:bp+13163]
    or word [di-14367], 17144
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cmp si, dx
    int 0x61
    int 0x62
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0x8A08
x36:
    jmp word near [gs:word 0xFFFF]
x37:
    or al, [gs:si+28960]
    int 49
    dw 0x8C5
    jmp word 0xA000:b24
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b24:
    push dx
    pop di
x38:
    int 0xD
    times 11 db 0xCC
x39:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    or dword [ds:bp+di-26555], 0x40000000
    bsr ecx, [word 16969]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ecx, word [ds:bp+10371]
    mov bp, 0x4FFD
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ecx, eax
    int 0x60
    jc strict near x40
    mov [es:bp+di+5629], dx
x40:
    int 49
    dw 0x8D5
    jmp word 0x8000:b25
b25:
    mov di, 0xC400
    mov gs, di
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fdiv st0, st1
    mov fs, word [fs:bp+di+24431]
    push bp
    pop di
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x41
    jmp strict near x42
x41:
    add bx, -4096
    lea cx, [si-22408]
    mov bx, 0x4A55
    xlatb
    ret
x42:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [fs:bp+4212]
    int 49
    dw 0x8D5
b26:
    shrd edi, eax, 8
    push bp
    push ax
    call strict near x43
    jmp strict near x44
x43:
    bswap eax
    mov di, cx
    int 56
    ret 4
x44:
    add edi, 2
    cli
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fsub qword [bx-25052]
    push word 0xCAA0
    pop gs
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [ebp+7725]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jz strict near b27 + 0
    jnz strict near b27 + 0
b27:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    adc al, [bx+15355]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    jnp strict near x45
    sbb dword [bx+si-18304], -54
    mov bp, 0xA8A0
x45:
    mov ax, [fs:bx-10722]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    sub bp, [ss:bx+si+32299]
    fld dword [bx-713]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    setnz byte [dword 18300]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fcomp dword [word 18428]
    fldpi
    fsqrt
    fstp st0
    mov bp, [ss:bx+si-29395]
    rcl word [bx-4], 7
    int 49
    dw 0xD5
    mov bp, b28
    jmp bp
    times 22 db 0xCC
b28:
    cmp cx, di
    int 0x63
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    or word [bx-593], 0x400
    bsr cx, [word 18436]
    mov ebp, [es:word 40040]
    mov [bx+si+5173], ax
    or esi, ebp
    or ax, dx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0x5000
    xchg esp, edi
    lea esp, [esp+1]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    push si
    call strict near x46
    jmp strict near x47
x46:
    rcl si, 1
    mov edi, [gs:word 34304]
    int 56
    mov bp, [es:edx+9719]
    ret 4
x47:
    jle strict near x48
    mov di, [word 30840]
x48:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    add [bx+124], dx
    int 49
    dw 0x8D5
    jmp word 0x9000:b29
    times 20 db 0xCC
b29:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jc strict near x49
x49:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [edx+15988]
    rcr byte [ss:bx-10360], 5
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    lgs edx, [fs:dword 16501]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebp, 116
    pushfw
    popfw
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    lock sbb [ss:bx-10367], bx
    mov edx, [bx+22043]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x50:
    out dx, eax
x51:
    mov ecx, [ss:bx-10360]
    fild word [dword 19033]
    fild word [bx+12]
    fninit
    int 49
    dw 0x8D5
    jz strict near b30 + 0
    jnz strict near b30 + 0
b30:
    popad
    les bp, [fs:word 16507]
    imul si
    mov di, 0x3884
    mov si, 0xB87C
    mov cx, 3
x52:
    xor [di+4], ax
    mov [si-4], al
    mov ax, [di+8]
    mov [si+4], ax
    add di, 4
    dec cx
    jnz strict near x52
    and bx, bx
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, x53
    call bx
    jmp strict near x54
x53:
    adc ax, [di+16382]
    mov ebp, [gs:bp+di+20318]
    ret
x54:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xB87C
    int 49
    dw 0x8D5
    jmp strict near b31 + 0
    times 10 db 0xCC
b31:
    mov word [di+3], 27
    or bh, [es:si-26748]
    int 56
    lss esp, [fs:di+2031]
    push word 0x3AD6
    popfw
    mov dx, [fs:di-14347]
    int 56
    push word 0x3243
    push word 0x9000
    push word x55
    iretw
x55:
    call word [fs:dword 24711]
    jmp strict near x57
x56:
    mov bx, 0xE070
    pushf
    sti
    mov [es:bx+di+18176], ebp
    popf
    mov cx, [gs:dword 28913]
    ret
x57:
    int 49
    dw 0x8D5
    jmp word 0xA000:b32
    times 7 db 0xCC
b32:
    push dword 88
    lea bp, [di-22557]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    into
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lds esi, [fs:bx+24601]
    int3
    or ax, 0x80
    bsf di, ax
    fnclex
    fldcw word [fs:esi-57193]
    fldpi
    fldpi
    fmulp st1, st0
    fstp qword [bx+si+8080]
    fnclex
    fldcw word [fs:bx+8225]
    int 49
    dw 0x40
b33:
    test [bx+si-29780], ebx
    or dword [si+28080], 0x800
    bsr edx, [gs:si+12288]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    add eax, 0
    aas
    add ecx, 0
    pushf
    popf
    mov esi, 0x2DB3
    mov edi, 0xCFFC
    mov ecx, 7
    a32 rep stosb
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 200
x58:
    bound edx, [fs:si-11550]
    times 12 db 0xCC
x59:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    jc strict near x60
    mov ax, 0x1FF8
    sti
    int 0x60
x60:
    int 49
    dw 0x8D5
    jmp word far [fs:bp+16426]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b34:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x61:
    pop di
x62:
    mov sp, 0x5FDC
    call word far [fs:bx+di-20433]
    jmp strict near x64
x63:
    movsx edx, word [si-2535]
    pushf
    popf
    retf
x64:
    int 0x60
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xE000
    pop ss
    mov sp, 0xD002
    push word [ds:ecx*2+28078]
    pop word [es:word 23312]
    mov ax, [es:bx+di+3985]
    mov cx, 1
x65:
    movzx ebx, byte [ds:bp]
    loop x65
    cwd
x66:
    invlpg [ds:bp+7485]
x67:
    int 52
    int 49
    dw 0x0
    jmp strict near b35 + 0
    times 21 db 0xCC
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b35:
    sub dx, bx
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    shr ch, 1
    jge strict near x68
x69:
    lsl ax, word [ds:bp+32062]
x70:
    add dl, [es:bp-22249]
x68:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, 0
    int 0x63
    push word 0x6006
    pop sp
    pushaw
    popaw
    mov di, 0x6DAC
    mov bx, 0x5DAC
    mov cx, 40
x71:
    add eax, [di+4]
    mov al, [di]
    movzx eax, byte [di-4]
    add di, 8
    add bx, 4
    dec cx
    jnz strict near x71
    cmp edx, ecx
    jc strict near x72
    pushf
    sti
    popf
    test [es:dword 12288], cx
x72:
    mov ax, 0x6004
    xchg sp, ax
    push cx
    pop ax
    int 49
    dw 0x8C5
    push word b36
    ret
b36:
    cmp cx, di
    int 0x60
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    or word [bx-24734], 0x80
    bsf dx, [bx-24734]
    cmp edi, -64
    jg strict near x73
    int 0x62
    mov word [gs:bp-4179], 0x7
    xor dx, dx
    div word [gs:bx+di+744]
    mov cx, 0x6DA8
x73:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    dec dx
    cmp ebx, edx
    int 0x60
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0x8002
    pushaw
    popaw
    push bp
    int 49
    dw 0x8D5
    jmp strict near b37 + 0
b37:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    call word [fs:word 168]
    jmp strict near x75
x74:
    mov [dword 17049], bx
    mov dx, [fs:bx+606]
    ret
x75:
    pushf
    cli
    mov word [bx+di+28803], -75
    popf
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmc
    mov si, 0xDDB4
    mov bx, 0x6DB0
    mov cx, 17
x76:
    mov al, [si+4]
    add [bx+8], ax
    add si, 8
    add bx, 4
    dec cx
    jnz strict near x76
    inc ax
    fld qword [bx+si+8896]
    mov esp, [fs:bx+si-19332]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    lss esp, [fs:bp+si-20148]
    push word 0x3247
    popfw
    int 49
    dw 0x8D5
    push word 0x3AC3
    push word 0x9000
    push word b38
    iretw
    times 23 db 0xCC
b38:
    mov si, 0x2DB0
    mov di, 0x4FFC
    mov cx, 8
    rep stosd
    mov bx, [bx+si+16910]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 3
x77:
    and ah, [di-21100]
    mov [es:di+28642], al
    loopne x77
    push word 0x3293
    push word 0x9000
    push word x78
    iretw
x78:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jc strict near b39 + 0
    jnc strict near b39 + 0
    times 10 db 0xCC
b39:
    mov eax, 0xDB1
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jc short x79
    mov cl, 7
    shl dl, cl
x79:
    mov bx, 0x6DAF
    mov di, 0xDB0
    mov cx, 8
x80:
    shl word [di+1], 1
    add bx, 2
    add di, 2
    dec cx
    jnz strict near x80
    add sp, [fs:bx+di-11134]
    push word [dword 52586]
    sub di, [gs:bx-15793]
    mov si, [dword 28097]
    int 0x61
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [es:dword 30668]
    mov [bx], dl
    push word 0xF000
    pop fs
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [es:bx+16959], 9221
    int 49
    dw 0x8D5
    jmp word 0x8000:b40
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b40:
    fcom dword [gs:bx-15788]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov cx, 0x9002
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    lds ebx, [fs:bx-7612]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:bx+3977]
    fldpi
    fldpi
    fmulp st1, st0
    sti
    fst dword [gs:bx+3972]
    fstp st0
    fnclex
    fldcw word [fs:bx+3979]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp strict near b41 + 0
    times 14 db 0xCC
b41:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    xadd [ebx+124], bp
    mov eax, [fs:bx+28557]
    add esp, [fs:bx+12180]
    add sp, 8202
    pushaw
    popaw
    int 49
    dw 0x8D5
    jmp word 0x9000:b42
    times 17 db 0xCC
b42:
    fld1
    mov cx, 3
x81:
    cmp esi, edx
    adc [gs:word 16383], cl
    loope x81
    int 56
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    inc dword [es:word 24576]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    jle strict near x82
    sidt [gs:word 40954]
    inc edi
    mov [gs:word 61439], bl
x82:
    int 49
    dw 0x8D5
    push word 0x3A02
    push word 0xB000
    push word b43
    iretw
b43:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0
x83:
    div cx
    times 18 db 0xCC
x84:
    push di
    push cx
    mov dx, x85
    call dx
    jmp strict near x86
x85:
    add dl, [word 2088]
    xchg cx, [gs:word 61440]
    cmp edi, [dword 38941]
    ret 4
x86:
    xor cx, [word 22564]
    fnclex
    fldcw word [fs:dword 12312]
    fld1
    fldz
    fdivp st1, st0
    fxch st1
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:word 12314]
    mov word [dword 22560], 13096
    cwd
    mov cx, 0xFFFF
    mov dx, 0
    div cx
    faddp st1, st0
    add esi, 0
    jz strict near x87
    mov [word 41548], dl
    mov bx, [word 51236]
x87:
    int 49
    dw 0x8D5
    mov bp, b44
    jmp bp
    times 20 db 0xCC
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b44:
    or ebp, [word 6208]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    push cx
    call strict near x88
    jmp strict near x89
x88:
    sub cx, 1
    ret 4
x89:
    mov di, 0x3828
    inc word [dword 14392]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fdivr dword [word 49486]
    lgs bp, [fs:di-10249]
    push dx
    pop ax
    int 49
    dw 0x8D5
    jmp strict near b45 + 0
    times 7 db 0xCC
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b45:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    lss sp, [fs:bp+di-10244]
    lea ax, [bp+di+2]
    int 0x60
    neg byte [word 9007]
    int 49
    dw 0x8D5
    jmp word 0xA000:b46
    times 8 db 0xCC
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b46:
    adc [ds:bp+14370], esi
    jnp strict near x90
    mov cx, 0x3834
    mov ax, [ds:bp+14385]
    mov ax, [word 38944]
x90:
    cli
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [dword 2072]
    mov sp, 1
x91:
    push dx
x92:
    mov sp, 0xA124
    jg short x93
    sub bp, 25
x93:
    mov [dword 14372], bh
    int 49
    dw 0x8D5
    jmp strict near b47 + 0
    times 19 db 0xCC
b47:
    mov si, 0x3824
    mov cx, 1
x94:
    mov esi, [dword 38941]
    movsx esi, word [di-8201]
    sub word [dword 14380], 17419
    loop x94
    rol di, 1
    push bp
    push dx
    call strict near x95
    jmp strict near x96
x95:
    setnz dh
    push di
    pop cx
    imul ebp, [dword 59425], -12
    ret 4
x96:
    and word [dword 51236], 30012
    mov ax, 0xA103
    mov sp, ax
    push esp
    pop eax
    int 49
    dw 0x8C5
    mov bx, b48
    jmp bx
b48:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    mov sp, 1
x97:
    call strict near $ + 40
x98:
    mov sp, 0xA103
    mov bp, [fs:word 28711]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    mov bp, 0xA123
    db 0x66
    enter 4, 4
    db 0x66
    leave
    cmp ebx, 52
    pushf
    sti
    push bx
    pop cx
    popf
    cmpxchg [ds:bp+4], di
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    jc short x99
    sub [ds:bp], bx
x99:
    int 53
    int 54
    fistp qword [dword 41252]
    int 49
    dw 0x8C5
    jc strict near b49 + 0
    jnc strict near b49 + 0
    times 16 db 0xCC
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
b49:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edi, 87
    int 0x63
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fcos
    fstp st0
    fld qword [dword 41383]
    push si
    pop di
    enter 4, 0
    mov [ds:bp+4782], ebx
    leave
    adc word [gs:bp+24261], 44
    int 49
    dw 0x8D5
    jmp strict near b50 + 0
    times 13 db 0xCC
b50:
    mov ebp, 0xA103
    db 0x66
    enter 4, 3
    xchg di, dx
    db 0x66
    leave
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jle short x100
    or ah, cl
x100:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    call word 0xB000:x101
    jmp strict near x102
x101:
    lea cx, [ebp+2124]
    mov byte [es:word 43359], 87
    retf 2
x102:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:bp-20698]
    int 56
    int 49
    dw 0x8C5
    jmp word 0xB000:b51
    times 6 db 0xCC
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b51:
    mov dword [ds:bp+si+30266], 84009368
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    jnp strict near x103
    rol dword [ds:bp], 5
    add ebp, 0
    pushf
    popf
x103:
    cli
    and bl, [ds:bp-1]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    les ecx, [fs:si-12504]
    mov sp, 0xFFFF
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x104:
    pop word [ds:ebp*2-41087]
    times 18 db 0xCC
x105:
    mov sp, 0xA103
    cmp eax, ebx
    int 0x62
    movzx ebp, word [ds:bp+si+24317]
    mov si, [fs:si-20688]
    int 49
    dw 0x8D5
    jmp word far [fs:si-20686]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
b52:
    jecxz x106
    dec di
x106:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fistp qword [si+14111]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    shld dword [gs:word 43343], edi, 25
    add ebp, 0
    int 0x61
    aam
    int 49
    dw 0xC4
    jmp strict near b53 + 0
    times 1 db 0xCC
b53:
    int3
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0xA0FB
    db 0x66
    enter 32, 3
    db 0x66
    leave
    mov [es:bp+si-17276], bh
    mov ecx, 0x581E
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, 64
    adc ebx, [ds:bp+8]
    mov [es:bp+si+21853], ebp
    xor [ds:bp-10461], dx
    cmp byte [ds:bp+8], 75
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x107:
    call strict near $ + 40
x108:
    mov sp, 0xA103
    sidt [ds:bp-9330]
    int 49
    dw 0x8D5
b54:
    push word 0x3A52
    popfw
    mov ax, [ds:bp+si+24316]
    int 0x60
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    or dl, al
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    push ax
    call strict near x109
    jmp strict near x110
x109:
    mov bp, 0xF670
    sti
    ret 4
x110:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    shld dword [ds:bp+si+26321], ebp, 18
    mov ebp, [gs:si+2758]
    mov word [ecx+18662], 19344
    add ax, 87
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x111:
    add dx, ax
    sbb [word 41219], eax
    loop x111
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si+124], ecx
    int 49
    dw 0x8D5
    jmp strict near b55 + 0
b55:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0xA000:x112
    jmp strict near x113
x112:
    mov cx, [si+6700]
    retf
x113:
    add word [dword 55320], 12086
    mov ebp, 0xA113
    enter 8, 4
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x114:
    int 0xD
    times 16 db 0xCC
x115:
    leave
    movzx dx, byte [ds:bp+9655]
    push dword 0x3AD2
    push dword 0x9000
    push dword x116
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
x116:
    movzx edx, word [es:ebp-2356]
    fild dword [word 63528]
    fxtract
    fstp qword [es:ebp*8-291237]
    fstp dword [gs:word 43243]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    into
    int 49
    dw 0x8D5
    mov si, b56
    jmp si
    times 6 db 0xCC
b56:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    or word [word 41239], 0x200
    bsr ax, [ds:dword 41239]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    and word [dword 18466], -110
    cmp ebx, eax
    pushf
    popf
    mov dx, 0x10FE
    xchg sp, dx
    push word 0x3A96
    popfw
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push word [es:ebp-2456]
    pop word [ds:bp]
    call strict near x117
    jmp strict near x118
x117:
    mov [ds:bp-22770], ax
    bt dword [ds:bp-10482], 15
    imul cx, [ds:bp+22284]
    ret
x118:
    mov sp, 0xFFFF
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x119:
    ret
x120:
    mov sp, 0x10FE
    push si
    mov ax, [bp+28649]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    lds ax, [fs:bp+28454]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    sbb byte [ds:bp+2], -55
    int 49
    dw 0x8D5
    jmp word far [fs:bp+28459]
    times 6 db 0xCC
    times ((((0x1000 - 44 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 44 - ($ - $$)) & 0xFFF) : 0) nop
b57:
    mov bx, 0xA100
    mov di, 0xE100
    mov cx, 8
x121:
    add ax, [bx]
    movzx eax, byte [bx]
    add bx, 12
    add di, 16
    dec cx
    jnz strict near x121
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x122
    jmp strict near x123
x122:
    sub ax, [bx-77]
    ret
x123:
    int 56
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    sub ebx, edi
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov esp, [fs:bp+28463]
    fnclex
    fldcw word [fs:di+20167]
    fld1
    fldz
    fdivp st1, st0
    pushf
    cli
    int 0x60
    popf
    mov sp, 0xFFFE
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x124:
    popad
x125:
    mov sp, 0x60FC
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    fld1
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:di+11977]
    push word 0x3293
    push word 0x8000
    push word x126
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
x126:
    int 49
    dw 0x8D5
    jmp word far [fs:bp-28872]
b58:
    lahf
    int 0x62
    mov si, 0xEFF3
    mov di, 0xAE81
    mov cx, 9
    gs movsd
    jns strict near x127
    sbb al, [es:di+19801]
    mov bx, 0xE2A8
    xlatb
x127:
    and edi, [dword 61431]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    adc cx, bx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [si-20192]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [si+3]
    int 56
    mov cx, 3
x128:
    add esi, 0
    adc eax, [word 61430]
    xor ax, [si+132]
    loop x128
    int 49
    dw 0x8C5
b59:
    push si
    push si
    call word far [fs:si+8280]
    jmp strict near x130
x129:
    test [es:si-15055], edx
    mov cx, [si-24571]
    mul dx
    retf 4
x130:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dx, bx
    jl short x131
    mov si, 0x9000
x131:
    mov ebp, 0x60FE
    db 0x66
    enter 0, 3
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    lea di, [bp+8279]
    db 0x66
    leave
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    movsx eax, word [word 33111]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    inc bp
    cmc
    int 0x60
    and [ds:bp-244], di
    int 49
    dw 0x8C5
    jmp strict near b60 + 0
    times 7 db 0xCC
b60:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x132
    jmp strict near x133
x132:
    sbb bp, 4096
    xchg ax, di
    lock add word [word 28672], 28830
    ret
x133:
    int 54
    fldcw word [fs:word 12371]
    jbe strict near x134
    ror si, 1
x134:
    mov [word 55565], edx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jo strict near x135
    shrd dx, di, 1
x135:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    adc di, -4096
    int 49
    dw 0x8D5
    push word 0x32D6
    push word 0x8000
    push word b61
    iretw
    times 15 db 0xCC
b61:
    sub si, [dword 65528]
    mov si, 0x3003
    mov di, 0xEE7F
    mov cx, 0
    rep movsb
    int 0x62
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [word 12163]
    mov si, 0xFFFF
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push edx
    mov ecx, [esp]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    mov ax, [ss:di+29303]
    pop bx
    int 49
    dw 0x8D5
    jmp word 0xB000:b62
    times 16 db 0xCC
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b62:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx-1], bl
    int 0x62
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    rol dx, 1
    movsx ebp, word [di-27948]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov byte [es:esp+36235], 115
    jle short x136
    setns byte [bx+di+15785]
x136:
    int 49
    dw 0x8D5
    push word 0xA000
    push word b63
    retf
    times 6 db 0xCC
b63:
    int 0x60
    jnz strict near x137
    sti
x137:
    int 0x63
    add [si-32429], ax
    lea cx, [di+124]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    sbb ax, 4
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    push dx
    mov cx, [ss:bx+si-8280]
    pop ax
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov al, [bx]
    int 56
    or dx, 16384
    int 49
    dw 0x8C5
b64:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    lds esi, [fs:bx+si-12537]
    adc dx, bx
    mov [bx+si+27937], bx
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [gs:si-29671]
    fild word [dword 1]
    fscale
    fstp st1
    fstp tword [bx+si-21222]
    mov bx, [fs:di+25052]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    int 49
    dw 0x8D5
    jmp word 0xB000:b65
b65:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    cmp word [gs:esi-21062], 23229
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    or cx, [esi+27891]
    mov edx, [fs:bx+di+16870]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    sub esi, 4096
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    add si, 2
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-4]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xE6
    int 49
    dw 0x8D5
    jmp word 0x9000:b66
    times 22 db 0xCC
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
b66:
    mov di, 0xFFFE
    call strict near x138
    jmp strict near x139
x138:
    sar byte [si-29075], 1
    cmp esi, ebp
    pushf
    sti
    mov word [bx+si-16778], 17988
    popf
    ret
x139:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ax, [es:di+20089]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    int 49
    dw 0x8D5
    jmp strict near b67 + 0
    times 2 db 0xCC
b67:
    mov word [si+64], 2613
    cmp bh, [bx-28660]
    mov bp, 0x6104
    db 0x66
    enter 4, 3
    db 0x66
    leave
    call word far [fs:bx+di+12396]
    jmp strict near x141
x140:
    ror word [bx+di-1294], 3
    retf
x141:
    cmp bx, di
    setl byte [es:bx-4471]
    int 0x63
    int 49
    dw 0x8D5
    jmp strict near b68 + 0
    times 19 db 0xCC
    times ((((0x1000 - 44 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 44 - ($ - $$)) & 0xFFF) : 0) nop
b68:
    mov cx, 2
    shr ax, cl
    mov dx, 0xDFF8
    mov ebx, 0x6104
    mov dx, [fs:bx+di-12442]
    mov dh, [bx+si+11626]
    fdiv dword [bx+di+2]
    mov ah, 149
    sahf
    mov edx, 41
    btr dword [ds:bp+di-4362], edx
    int 49
    dw 0x1
    push word 0x3A97
    push word 0x8000
    push word b69
    iretw
    times 19 db 0xCC
b69:
    push dword 0x10E0
    pop esp
    int 54
    fld qword [es:si+7679]
    mov [bx+di-16638], ecx
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov ds, word [fs:esi*4-95705]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [gs:bx+di-242]
    mov ebx, 0xB104
    xchg esp, ebx
    pushaw
    popaw
    pushf
    popf
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    int 49
    dw 0x8D5
    mov ax, b70
    jmp ax
b70:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    ja strict near x142
    mov [bx+4], bl
    int 0x63
    cwd
x142:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    push word 0xC310
    pop gs
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    test byte [bx+di+20642], 83
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    add cx, -89
    int 49
    dw 0x8D5
    jc strict near b71 + 0
    jnc strict near b71 + 0
b71:
    mov bp, 0xEA2B
    mov fs, bp
    rcr cx, 1
    mov di, [es:ebx+28063]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [fs:ebx+31965]
    pushfd
    popfd
    int 49
    dw 0x8D5
    jmp word [fs:bp-9371]
    times 20 db 0xCC
b72:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    or di, bp
    sbb cx, bp
    jl strict near x143
    mov cx, [bx+124]
x143:
    add dl, [ds:bp-29505]
    sti
    btc dx, 11
    cmp edi, eax
    pushf
    popf
    mov bx, 0x10EC
    int 49
    dw 0x8D5
    jmp strict near b73 + 0
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b73:
    jl short x144
    add dx, 4096
x144:
    push word 0xD792
    pop gs
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:ebx+40151]
    enter 4, 0
    mov [ebx+19460], ecx
    leave
x145:
    in eax, dx
x146:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    dec dx
    push si
    push di
    call word far [fs:ebx+31964]
    jmp strict near x148
x147:
    xor si, [bx+2]
    sar cx, 1
    seta al
    mov di, 0x1168
    retf 4
x148:
    int 49
    dw 0x8C5
    jmp word 0xB000:b74
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b74:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebp, -68
    int 0x63
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    push dx
    mov bx, x149
    call bx
    jmp strict near x150
x149:
    rcr dword [es:dword 29962], 1
    ret 4
x150:
    cmpxchg [ds:bp+di+28070], bh
    ja strict near x151
    btc word [di+27528], 5
    mov bl, [es:di+7446]
    cmp word [gs:di-1556], 10294
x151:
    mov bp, [es:dword 28286]
    int 56
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    shl di, 1
    mov es, word [fs:dword 52684]
    cli
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    and ah, [es:word 39677]
    sti
    mov ss, word [fs:word 36304]
    mov sp, 0x100C
    push word -71
    neg di
    int 49
    dw 0x8D5
    jc strict near b75 + 0
    jnc strict near b75 + 0
    times 15 db 0xCC
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b75:
    fild dword [gs:dword 20360]
    fxtract
    fstp qword [word 7412]
    fstp dword [es:word 32784]
    sbb ax, -39
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [es:word 36912], cx
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:word 3792], bl
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    mov bp, 0x100E
    db 0x66
    enter 4, 3
    int 56
    db 0x66
    leave
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fstp tword [es:word 61455]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    adc [ds:bp+23779], di
    jp strict near x152
    movsx edx, word [ds:bp+64]
    sar byte [ds:bp+11732], 1
    cmp ebp, edi
    aas
x152:
    call strict near x153
    jmp strict near x154
x153:
    cmp ebx, -74
    pushfd
    popfd
    pop bp
    jmp bp
x154:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x5B24
    xlatb
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x6CE0
    mov bx, 0x5C78
    mov cx, 40
x155:
    push dword [si+1]
    pop dword [bx+4]
    cmp [bx-4], eax
    add si, 2
    add bx, 2
    dec cx
    jnz strict near x155
    int 49
    dw 0x8D4
    jmp strict near b76 + 0
b76:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 40
    btr word [dword 27948], si
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x1CE8
    mov si, 0xCE0
    mov cx, 40
x156:
    fild word [di+4]
    fistp dword [si+8]
    mov ax, [di]
    mov [si-4], ax
    add di, 4
    dec cx
    jnz strict near x156
    mov ss, word [fs:bx+di+21382]
    mov sp, 0x8004
    pushad
    mov eax, 3856838097
    popad
    push bp
    push dx
    mov bx, x157
    call bx
    jmp strict near x158
x157:
    setp byte [ss:dword 29315]
    ret 4
x158:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebx, edi
    int 0x63
    int 49
    dw 0x8D5
    jmp word 0x8000:b77
    times 2 db 0xCC
b77:
    int 0x63
    add ax, -77
    mov ecx, 3287
    btc dword [si+28686], ecx
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fld dword [ecx+4269]
    mov bx, 0x59A0
    xlatb
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:si-32518]
    pop bx
    pop si
    pop cx
    mov cx, 0x1D87
    mul edi
    int 49
    dw 0x801
    jmp strict near b78 + 0
    times 13 db 0xCC
b78:
    cmp cx, cx
    int 0x61
    mov ax, [dword 7576]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:di-20394]
    jmp strict near x160
x159:
    sub dx, 4096
    mov bx, 0x1505
    xlatb
    ret
x160:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    movsx ebx, word [gs:dword 3831]
    int 49
    dw 0x8D5
    jmp strict near b79 + 0
    times 16 db 0xCC
b79:
    ror di, 3
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x717C
    mov di, 0x1013
    mov cx, 1
    gs rep movsw
    mov edx, 0x9FFC
    mov esp, edx
    push word 0x3A07
    popfw
    fadd st0, st0
    sbb word [word 29054], 4001
    mov esp, [fs:di-16947]
    push cx
    pop si
    int 56
    fild word [edx-40940]
    fild word [es:word 62112]
    fscale
    fstp st1
    fstp tword [di+12]
    movzx ebp, bx
    push bp
    mov di, [ss:esp]
    pop ax
    push bx
    push bp
    mov si, x161
    call si
    jmp strict near x162
x161:
    xchg cx, si
    ret 4
x162:
    int 49
    dw 0x8D5
b80:
    call strict near x163
    jmp strict near x164
x163:
    mov ebp, [si+13536]
    movsx ebp, word [si+132]
    btc di, 13
    ret
x164:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    test ax, 88
    call strict near x165
    jmp strict near x166
x165:
    int 56
    and [si+7409], ax
    mov [es:edx+edx*8-306240], bp
    lea ecx, [si+17259]
    ret
x166:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    btc word [es:si+11587], 6
    cli
    sti
    int 49
    dw 0x1
    jmp strict near b81 + 0
b81:
    sub ebp, [edx+edx*8-368604]
    mov cx, 20
x167:
    cmp edi, -58
    adc bx, dx
    mov bp, [si]
    loop x167
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jp strict near x168
    inc byte [gs:si+18144]
x168:
    cmc
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [fs:si-12826]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    shld cx, dx, 1
    mov [dword 0], si
    int 49
    dw 0xC5
    js strict near b82 + 0
    jns strict near b82 + 0
b82:
    int 54
    fnstsw ax
    and ax, 0x38FF
    db 0x66
    enter 0, 0
    db 0x66
    leave
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    enter 4, 0
    db 0x66
    leave
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push eax
    pop ecx
    mov [ss:si+8192], bl
    movzx edx, word [dword 31988]
    pushad
    popad
    int 49
    dw 0x8C5
    jmp word far [fs:word 44522]
b83:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ss, word [fs:si-12818]
    mov sp, 0x5000
    mov ax, [si]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    sub ebp, [si]
    push edi
    pop esi
    mov dx, [es:word 53263]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ecx, word [es:esp+36878]
    inc dx
    mov bx, 0xFD10
    push ax
    pop dx
    int 49
    dw 0x8D5
    push word 0x3212
    push word 0x8000
    push word b84
    iretw
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b84:
    pushfd
    popfd
    push word [bx+7608]
    mov sp, 0xFFFE
x169:
    popad
    times 17 db 0xCC
x170:
    mov sp, 0x4FFE
    mov bp, 0xB94C
    imul ebp, [word 11502]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    lgs si, [fs:bx+28898]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    add ebp, 0
    int 0x62
    int 49
    dw 0x8D5
    push word b85
    ret
b85:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    lgs si, [fs:si+32231]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xA
    mov edi, [fs:bx+si-7970]
    sub di, -4
    mov sp, 1
x171:
    call strict near $ + 40
x172:
    mov sp, 0x4FFE
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    mov di, [si+11488]
    pop di
    int 49
    dw 0x8D5
    jmp strict near b86 + 0
b86:
    push cx
    call word far [fs:si-16910]
    jmp strict near x174
x173:
    int 0x63
    sti
    retf 2
x174:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    rcr ax, 5
    mov bp, [fs:bx+si-16154]
    int 49
    dw 0xD5
    push word b87
    ret
    times 10 db 0xCC
b87:
    jbe short x175
    or al, [es:bx+13057]
x175:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ecx, edi
    int 0x60
    mov dx, 0x5FFD
    int 54
    fsub qword [es:si-4090]
    mov esi, [es:dword 60580]
    pushaw
    popaw
    mov di, [fs:word 44548]
    fxam
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    push word 0x9000
    push word b88
    retf
b88:
    cmp di, -99
    mov [es:edi+16393], bx
    xadd [es:bx+di+28567], dx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    jnp short x176
    add edi, [ds:bp+31991]
x176:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push word [es:bp-24556]
    pushf
    popf
    jnp short x177
    and [gs:bx+4840], di
x177:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
x178:
    imul bp, [gs:dword 0x10004]
x179:
    imul bx, [bx+8158], 122
    push word [es:bp-16366]
    int 49
    dw 0x801
    jmp strict near b89 + 0
b89:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ebp, word [es:dword 25890]
    adc di, bp
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [es:word 36879], 125
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    movzx edi, dx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    adc word [es:word 53262], 79
    fnsave [gs:word 49072]
    frstor [es:word 16336]
    mov di, 0x3FD0
    mov cx, 27
    mov eax, 0xCE
    rep stosd
    fild word [es:di+20428]
    fild word [di-848]
    fprem
    fstp st1
    fstp tword [es:di+28619]
    int 49
    dw 0x8D5
    jmp strict near b90 + 0
    times 5 db 0xCC
b90:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    xchg ebx, ecx
    mov bx, 0x4CE8
    mov si, 0x5CEF
    mov cx, 3
x180:
    add eax, [bx+4]
    mov [si+4], al
    mov dword [si], 0x55
    add bx, -4
    add si, 4
    dec cx
    jnz strict near x180
    add ebx, 0
    daa
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [fs:word 52742]
    jnc strict near x181
    lea ax, [bx+di+28561]
x182:
    rcr word [ss:dword 0x10000], 3
x183:
    and ax, 111
x181:
    int 49
    dw 0xC5
b91:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    add ebx, 0
    int 0x61
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [bx+si-45]
    fild word [es:bx+di-24644]
    fscale
    fstp st1
    fstp tword [dword 23804]
    mov cx, 0x9FF8
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    pushfd
    popfd
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, eax
    sbb ebx, 4096
    int 49
    dw 0x8D5
    jmp word 0xB000:b92
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b92:
    int 56
    int 0x60
    mov si, [fs:di+28108]
    push bx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xBFE0
    pop sp
    push ebp
    int 49
    dw 0x8D5
    jmp word far [fs:si+28238]
    times 14 db 0xCC
b93:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fst qword [di-125]
    dec word [gs:si-19506]
    mov bx, [fs:di+28114]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x1CAC
    mov di, 0xF00F
    mov cx, 16
    rep movsd
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    or bl, [bx-128]
    push ax
    pop si
    mov word [es:di-64], 12369
    int 49
    dw 0x8C5
    jz strict near b94 + 0
    jnz strict near b94 + 0
    times 20 db 0xCC
b94:
    cmp ax, bx
    pushfd
    popfd
    mov dword [es:di-28738], 24
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [es:dword 53260], -49
    add word [dword 27880], 26292
    mov ecx, 0x3
    mov edx, 0
    div ecx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x4000
    movsx ebx, word [bx-4]
    int 49
    dw 0x0
    jmp strict near b95 + 0
    times 20 db 0xCC
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b95:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x8000
    mov [ds:bp+16], ax
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    call word 0x8000:x184
    jmp strict near x185
x184:
    xor al, dl
    retf 2
x185:
    int 54
    fldcw word [fs:bp+di+15812]
    or word [gs:ecx*8+22472], 0x10
    bsf bp, [gs:di+26513]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    enter 8, 0
    mov [gs:ecx+ecx*8+61429], edi
    leave
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov [di+11425], eax
    cmp edi, -74
    int 0x63
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    int 49
    dw 0x8D5
    mov cx, b96
    jmp cx
b96:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [word 25527], 17216
    cmp bp, 4096
    xor dx, [es:di-16415]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:di-16471], si
    int 49
    dw 0x8C5
    jmp word [fs:word 28181]
    times 16 db 0xCC
b97:
    call word 0x9000:x186
    jmp strict near x187
x186:
    mov cx, 0x3173
    movsx ebx, byte [gs:di+20417]
    retf
x187:
    mov cx, 1
x188:
    cmp di, bx
    sbb dword [dword 3311], 664874321
    loop x188
    int 54
    fmul dword [gs:di-8287]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    pushfd
    popfd
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    sbb si, [es:word 40975]
    add bh, [es:dword 16213]
    stc
    mov cx, 0xD008
    mov sp, cx
    push dword [gs:di-18203]
    pop dword [dword 15597]
    mov ebp, 0xD00A
    db 0x66
    enter 8, 2
    sbb eax, -4
    db 0x66
    leave
    fbld tword [gs:bp+di+31775]
    fstp st0
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    rcl di, 3
    int 49
    dw 0xD5
b98:
    mov word [gs:bp-28700], 0x8001
    xor dx, dx
    div word [gs:bp-28700]
    mov dx, 0xCD10
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ecx, edi
    jl strict near x189
    movsx ebp, byte [gs:bp-16410]
    imul ax
x189:
    fnclex
    fldcw word [fs:word 36377]
    fldz
    fldz
    fdivp st1, st0
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    xchg edi, [gs:word 28658]
    or dword [es:word 54318], 0x2000
    bsr ebx, [es:word 54318]
    fst dword [gs:word 65522]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:word 44571]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    cmp si, ax
    aas
    mov cx, 9
x190:
    cmp word [gs:word 45038], 5260
    mov [word 11504], al
    mov ax, [gs:word 8176]
    loope x190
    int 0x61
    rcl dword [gs:word 32753], 1
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x191:
    cmpxchg [ss:word 0xFFFF], di
    times 5 db 0xCC
x192:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0xB000:x193
    jmp strict near x194
x193:
    bt ax, 0
    retf
x194:
    jcxz x195
    cmp ebp, [es:word 49170]
x195:
    mov byte [es:word 36880], 93
    int 49
    dw 0x1
    jmp word 0x8000:b99
    times 19 db 0xCC
b99:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov fs, word [fs:word 52767]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bp, dx
    int 0x60
    rol word [es:word 53407], 3
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-4]
    int 56
    push bp
    call word [fs:word 12513]
    jmp strict near x197
x196:
    mov cx, [fs:dword 20707]
    lea bp, [word 23784]
    bswap edx
    dec di
    ret 2
x197:
    mov cx, 1
x198:
    sub [es:bp+27504], edx
    add byte [gs:bp-25218], 42
    loope x198
x199:
    db 0x66, 0xE9
    dd 0x43374
    times 14 db 0xCC
x200:
    int 49
    dw 0x8D5
    jz strict near b100 + 0
    jnz strict near b100 + 0
b100:
    mov bx, [fs:dword 4325]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    cmp byte [gs:bx+24431], 101
    ror al, 1
    mov ebx, 0x5CEA
    push esp
    pop ebx
    pushfd
    popfd
    int 49
    dw 0x8D5
    jmp word 0x9000:b101
    times 7 db 0xCC
b101:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    dec bp
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    ror word [gs:bx-4117], 1
    mov dh, [gs:bp-30216]
    mov dx, [fs:bp+5120]
    mov sp, 0xFFFF
x201:
    pop di
    times 2 db 0xCC
x202:
    mov sp, 0xD004
    shrd word [bx-29597], cx, 13
    cmp edi, 66
    jl strict near x203
    pushf
    sti
    int 56
    popf
x204:
    lock dec word [ss:word 0xFFFF]
x205:
    mov ecx, 51
    bts dword [bx-25364], ecx
x203:
    push bx
    pop si
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x206:
    push word 5
x207:
    mov sp, 0xD004
    int 49
    dw 0x1
    jmp word [fs:word 28906]
b102:
    mov bx, [fs:bp-3066]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x32C7
    popfw
    cli
    add dword [ds:bp-8181], 2
    mov bp, 0xD004
    enter 8, 1
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ah, bl
    leave
    call word 0xB000:x208
    jmp strict near x209
x208:
    mov [bx+132], cl
    retf
x209:
    int 49
    dw 0x8D5
    jmp word 0xB000:b103
b103:
    pushfd
    popfd
    mov [ebx+1803], si
    push cx
    call word 0xB000:x210
    jmp strict near x211
x210:
    lea di, [word 23927]
    mov bp, [gs:bx+di-2690]
    int 0x63
    retf 2
x211:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    sar al, 1
    fnclex
    int 56
    mov word [bx+di-23923], 23344
    int 49
    dw 0x8C5
    jmp word far [fs:di-3203]
b104:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    mov edx, 255
    popad
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:bx-19451]
    push word 0x3A07
    popfw
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x757D
    xchg sp, di
    lea esp, [esp+1]
    mov ecx, [di+19707]
    mov di, [fs:bx+di-23547]
x212:
    db 0x66, 0xE9
    dd 0x247C6
x213:
    mov si, 0x3018
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    int 49
    dw 0x8D5
b105:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    lds bp, [fs:di-3055]
    lss sp, [fs:bx+si-7177]
    mov sp, [fs:bx+si-31748]
    db 0x66
    enter 0, 0
    mov [bx+si+24906], esi
    db 0x66
    leave
    int 54
    fldpi
    fcos
    fstp st0
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    jmp word far [fs:dword 20747]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
b106:
    pushaw
    popaw
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    rcl ah, 6
    and cx, 16384
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    neg word [ebx+ebx*2-43881]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0xAFE0
    xchg esp, ebp
    pushaw
    popaw
    mov cx, 1
x214:
    or dx, si
    loop x214
    mov bp, 0xFF
    lea edx, [word 49200]
    int 49
    dw 0x8C5
    jmp strict near b107 + 0
    times 21 db 0xCC
b107:
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    cmp bp, 4
    push word 0xE000
    pop ss
    mov esp, 0x100C
    mov edi, [ds:bp+di-25204]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x215
    jmp strict near x216
x215:
    mov [es:si+9412], si
    ret
x216:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x1008
    shld dword [gs:di-20549], esi, 13
    pushaw
    popaw
    int 49
    dw 0xC5
    jmp word 0xA000:b108
b108:
    sub si, [es:esp+36860]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fld st1
    fnclex
    fldcw word [fs:edx-28449]
    fld1
    fldz
    fdiv st1, st0
    sbb di, [ds:bp-17807]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [es:bp-24811], 12240
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:edx-44831]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [fs:bp+4116]
    int 56
    mov ebx, [fs:bp+28694]
x217:
    lock dec word [ss:word 0xFFFF]
    times 14 db 0xCC
x218:
    int 49
    dw 0x8D5
    jmp strict near b109 + 0
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b109:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    or [bx-9546], di
    int 56
    mov es, word [fs:bx+28768]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ebx, edx
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov gs, word [fs:bp+28700]
    mov dword [ds:bp-9616], 801780480
    sti
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    mov [gs:bp+11959], edi
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [ds:bp+16854]
    jecxz x219
    sub [edx+edx*2-95488], di
x219:
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0xBCECB, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xBF3E8, 0xFFFFF, 0xF2, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0xCB6D1, 0xFFFFF, 0xF3, 0xC
    DESC 0xBD6A1, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xCA622, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xC2D0D, 0xFFFFF, 0xF2, 0xC
    DESC 0xD593F, 0xFFFFF, 0xF2, 0xC
    DESC 0xC0184, 0xFFFFF, 0xF2, 0xC
    DESC 0x37812E43, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC2288, 0xFFFFF, 0xF3, 0xC
    DESC 0xBC7B9, 0xFFFFF, 0xF3, 0xC
    DESC 0xD4669, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xCFB7A, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0xE0000, 0xFFFF, 0xF3, 0x0
    DESC 0xC0000, 0xFFFF, 0xF2, 0x0
    DESC 0xD0000, 0xFFFF, 0xF2, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF3, 0x0
    DESC 0xE0010, 0xFFFF, 0xF3, 0x0
    DESC 0xC8000, 0xFFFF, 0xF3, 0x0
    DESC 0xC0031, 0xFFFF, 0xF3, 0x0
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
    dd 0x00780000, 0x0000E500
fttab:
    dw x1, x2
    dw x3, x4
    dw x5, x6
    dw x8, x9
    dw x14, x15
    dw x18, x19
    dw x21, x22
    dw x23, x24
    dw x26, x27
    dw x30, x31
    dw x34, x35
    dw x36, x37
    dw x38, x39
    dw x50, x51
    dw x58, x59
    dw x61, x62
    dw x66, x67
    dw x69, x70
    dw x83, x84
    dw x91, x92
    dw x97, x98
    dw x104, x105
    dw x107, x108
    dw x114, x115
    dw x119, x120
    dw x124, x125
    dw x145, x146
    dw x169, x170
    dw x171, x172
    dw x178, x179
    dw x182, x183
    dw x191, x192
    dw x199, x200
    dw x201, x202
    dw x204, x205
    dw x206, x207
    dw x212, x213
    dw x217, x218
ktab:
    times 32 db 0
    dw b1
    dw b2
    dd 0x8040
    dw 0x1C0
    dw 0xC402
    dw 0x803C
    dw 0xEED0
    dd 0xEFFC
    dw b7
    dw 0xB000
    times 3 db 0
    dw 0x388
    times 2 db 0
    dw b9
    dw 0xA000
    times 1 db 0
    dw 0xFE0
    dw 0x4A5F
    dw 0xDDC3
    times 1 db 0
    dw b15
    dw 0xBD78
    dw b17
    dd 0xE8A0
    times 1 db 0
    dw 0xCC60
    dw 0x2EFB
    dw 0xD000
    dw 0x2FFE
    dw 0xC000
    dd 0x1FFC
    dw 0xD000
    times 1 db 0
    dw 0xE638
    times 3 db 0
    dw 0xF000
    times 3 db 0
    dw 0x53
    dw 0x4780
    dd 0x4A51
    dw 0xD000
    dw 0x5002
    dw 0xC000
    dd 0x5FE0
    dw 0xE000
    dw 0xFFFF
    dw x56
    dd 0xDFF8
    dw 0xCC25
    dw 0x35F
    dw 0x37F
    times 2 db 0
    dd 100
    dd 199
    dw b34
    dw 0x8000
    times 1 db 0
    dw x63
    dw 0x8000
    times 2 db 0
    dw x74
    dw 0x3EB2
    dd 0x9010
    times 3915 db 0
    dd 0x8FFC
    dw 0xE000
    dw 0x4024
    dd 0x80
    dw 0xC07E
    dw 0x35F
    dw 0x37F
    dd 0x481D
    times 3 db 0
    dd 0xFFFF9FDE
    dw 0x37B
    dw 0x37F
    times 3 db 0
    dw 0xFFFF
    dw 0xC001
    dw 0xA124
    dw 0xDFF0
    dw 0x1822
    dw 0xA103
    dd 0x4840
    dw 0xC118
    times 2 db 0
    dw 0xA103
    dw b52
    dw 0x9000
    dw 0xA117
    dw 0xC000
    times 1 db 0
    dw b57
    dw 0x8000
    dd 0x60FC
    times 1 db 0
    dw 0x37B
    dw 0x37F
    dw b58
    dw 0x9000
    dw x129
    dw 0x8000
    dw 0x37F
    dd 0x818F
    dw 0xC400
    dw 0x1FF8
    dd 0x8D25
    times 1 db 0
    dw x140
    dw 0xA000
    times 2 db 0
    dw 0x8C49
    times 1 db 0
    dw 0xD731
    dw 0x925A
    dw b72
    times 2 db 0
    dd 0x6103
    times 1 db 0
    dw x147
    dw 0x9000
    dw 0xC7FF
    times 2 db 0
    dw 0xE000
    times 2 db 0
    dw 0x100C
    dw 0xC000
    dw 0x8004
    dd 0x1003
    dw x159
    times 2 db 0
    dd 0xFE0
    dd 0x652B566D
    dw b83
    dw 0x9000
    dw 0xE000
    dw 0x5000
    dw 0x500F
    dw 0xD000
    dw 0xB00C
    dw 0xC001
    dd 0x44E0
    dw x173
    dw 0xB000
    dw 0xDFFD
    dw 0xB00F
    dw 0xC020
    dw 0x3FBC
    dw b93
    dw 0x9000
    dw 0xCF4
    times 3 db 0
    dw 0x37F
    dw b97
    times 2 db 0
    dw 0x37E
    dw 0x37F
    times 2 db 0
    dw 0xEFFF
    dw x196
    dw 0xFFFF
    dw 0x7F
    dw 0x1F44
    times 1 db 0
    dw b102
    times 1 db 0
    dw 0x5CF3
    dw 0xF7F
    times 3 db 0
    dw b104
    dw 0xA000
    dd 0x1004
    dw 0x1CED
    dw 0x8000
    dw 0xBC49
    dw 0xD006
    dw 0xC000
    times 1 db 0
    dw 0x2FE0
    times 2 db 0
    dw b106
    dw 0x9000
    dw 0x37B
    dw 0x37F
    dw 0x7F
    dd 0xB9
    dw 0xDCF6
    dw 0xDC35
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
    mov dword [NIDT + 50 * 8 + 4], 0x0000EE00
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
    mov ecx, 1092
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x8FC35097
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
    mov dword [TSSA + 0x58], 0
    mov dword [TSSA + 0x5C], 0
    mov dword [TSSA + 0x60], 0x80
    mov dword [TSSA + 0x64], 0x00680000
    mov dword [TSSA + 0x28], 0x5032AD4C
    mov dword [TSSA + 0x2C], 0xF5CAC39
    mov dword [TSSA + 0x30], 0x2FF121B0
    mov dword [TSSA + 0x34], 0xB2174D72
    mov dword [TSSA + 0x3C], 0x21AC5EC
    mov dword [TSSA + 0x40], 0x549524DD
    mov dword [TSSA + 0x44], 0x53DE6608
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
    mov dword [TSSC + 0x60], 0x80
    mov dword [TSSC + 0x64], 0x00680000
    mov dword [TSSC + 0x28], 0xC0C56AFD
    mov dword [TSSC + 0x2C], 0xFEE04DDB
    mov dword [TSSC + 0x30], 0x2D6A62CA
    mov dword [TSSC + 0x34], 0x1792D629
    mov dword [TSSC + 0x3C], 0x857AB8CA
    mov dword [TSSC + 0x40], 0xF3286EF2
    mov dword [TSSC + 0x44], 0xB319E991
    mov eax, cr3
    mov [TSSB + 0x1C], eax
    mov dword [TSSB + 0x60], 0x80
    mov edi, 0x80
x220:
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
    jb x220
    mov edi, 0xC0
x221:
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
    jb x221
    mov edi, 0xE0
x222:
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
    jb x222
    mov edi, 0xF0
x223:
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
    jb x223
    mov edi, 0x27
x224:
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
    jb x224
    mov edi, 0xF8
x225:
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
    jb x225
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xC0E0
    push dword 0xF000
    push dword 0xC400
    push dword 0xDD5A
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
