; p2i_rpg17: random virtual-8086 code whose pages keep vanishing, under a monitor, with task switches, 17 of 21: every block's registers, flags and
; memory. The words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in case start (hexadecimal): a flag that Intel leaves
; undefined goes into the data.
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 15, 110 blocks, at most 11 pages there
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
NFT   equ 42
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
    times ((((0x1000 - 26 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 26 - ($ - $$)) & 0xFFF) : 0) nop
vh0:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    int 0x63
    rol dword [0x122], 6
    push word [0x2A]
    pop word [0x10F]
    sti
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
vh1:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    push word [0x306]
    pop word [0x41]
    sti
    push word [0xAF]
    pop word [0x83]
    pushf
    pop ax
    and ax, 0x3200
    add [0x12D], ax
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
    rol dword [0x31F], 28
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
    times ((((0x1000 - 31 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 31 - ($ - $$)) & 0xFFF) : 0) nop
vh3:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    pushf
    pop ax
    and ax, 0x3200
    add [0x27B], ax
    rol dword [0x36A], 14
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
BITS 32
BITS 32
tka:
    add [ds:dword 0xF8376], esi
    add esi, [ds:dword 0xD9A2E]
    bswap edi
    add [ds:dword 0xF832C], ecx
    xor edi, [ds:dword 0xF82EE]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    bswap ebx
    add [ds:dword 0xF83AD], eax
    xor esi, [ds:dword 0xF82E8]
    sub esi, [ds:dword 0xF8398]
    add [ds:dword 0xF8267], ebx
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    add eax, [ds:dword 0xF82C1]
    movzx esi, word [ds:dword 0xF8310]
    not esi
    add edi, [ds:dword 0xF8011]
    sub edi, [ds:dword 0xF80C5]
    movzx ebx, word [ds:dword 0xF80F4]
    not ebx
    add esi, [ds:dword 0xDEEE2]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    movzx ebx, word [ds:dword 0xF828C]
    not ebx
    push ebx
    pop edx
    bswap eax
    movzx ecx, word [ds:dword 0xF839A]
    not ecx
    movzx ecx, word [ds:dword 0xF81DA]
    not ecx
    xadd [ds:dword 0xF82F4], eax
    add esi, [ds:dword 0xCE39C]
    add eax, [ds:dword 0xC6760]
    int 58
    iretd
    push dword tka + 0x30000
    ret
tkb:
    rol ecx, 14
    xor eax, [ds:dword 0xF817E]
    lea esi, [esi+ebp*2+3516]
    imul ebp, [ds:dword 0xF834C]
    lea esi, [esi+eax*2+2930]
    sub ecx, [ds:dword 0xF8104]
    lea edx, [edx+ebp*2+1877]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0xCBFE9D13
    add ecx, [ds:dword 0xF83A7]
    bswap ecx
    rol ebp, 22
    xor esi, [ds:dword 0xF8245]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0xCBFE9D13
    movzx eax, word [ds:dword 0xF83DE]
    not eax
    add edx, [ds:dword 0xF8069]
    lea eax, [eax+esi*2+3609]
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0xCBFE9D13
    push dword tkb + 0x10000
    ret
lstart:
BITS 16
b0:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    xchg di, [word 49148]
    mov edx, [gs:dword 53256]
    mov si, 60
    bts word [dword 8718], si
    fldpi
    fxam
    fnstsw ax
    and ax, 0xFDFF
    int 0x60
    mov dx, bp
    lea esp, [esp+1]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    xchg ax, [gs:dword 51184]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [es:si+10642], 22176
    sbb dl, [es:si+22354]
    mov di, [fs:dword 8243]
    int 49
    dw 0x8D5
    push word 0xB000
    push word b1
    retf
b1:
    lock sbb word [es:di-14885], 17668
    int 0x62
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:dword 33201], ebp
    fbld tword [es:si+20718]
    fstp st0
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x5AA6
    mov di, 0x478F
    mov cx, 7
    rep movsb
    mov bp, [dword 23345]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:di-6023]
    jmp strict near x2
x1:
    add ax, [si+13647]
    ret
x2:
    or bp, [word 18325]
    int 49
    dw 0x8C5
    push word 0x8000
    push word b2
    retf
    times 12 db 0xCC
    times ((((0x1000 - 37 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 37 - ($ - $$)) & 0xFFF) : 0) nop
b2:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [fs:si-10907]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    sti
    ja strict near x3
    mov word [si+5455], 32056
    inc word [word 23215]
    mov ax, [fs:si-19097]
x3:
    int 49
    dw 0x8C5
    jc strict near b3 + 0
    jnc strict near b3 + 0
    times ((((0x1000 - 26 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 26 - ($ - $$)) & 0xFFF) : 0) nop
b3:
    int 0x60
    mov bp, 0x3C
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si+16], edi
    xor [es:si-798], cl
    mov edi, [dword 23215]
    mov si, [fs:si-19093]
    int 49
    dw 0x8C5
    mov si, b4
    jmp si
    times 7 db 0xCC
b4:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    cmp si, bx
    pushfd
    popfd
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    add si, -4096
    int 0x60
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:bp+20446]
    fld1
    fldz
    fdiv st1, st0
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:esp-4069]
    jp strict near x4
    pushf
    sti
    mov [ds:bp-24604], ebx
    popf
    add word [ds:bp-24640], 10826
    mov [es:bp+5970], eax
x4:
    int 49
    dw 0x8D5
    mov di, b5
    jmp di
    times ((((0x1000 - 26 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 26 - ($ - $$)) & 0xFFF) : 0) nop
b5:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x8FF0
    mov di, 0xFF0
    mov cx, 3
x5:
    add [di-4], ax
    add bx, 1
    add di, 4
    dec cx
    jnz strict near x5
    add ebx, 0
    sbb dword [es:bp+di+18263], -104
    mov cx, 5
x6:
    dec di
    mov [es:dword 2559], ebp
    loopne x6
    mov bl, [es:bx-17633]
    int 56
    cmp dx, dx
    pushfd
    popfd
    mov ss, word [fs:word 4126]
    mov sp, 0xE008
    push word 0x3206
    popfw
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    cmp byte [word 20481], -10
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    btr word [word 12280], 4
    int 49
    dw 0x1
    jmp word 0xA000:b6
    times 21 db 0xCC
b6:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [word 65532], 3822
    mov ax, [fs:word 12324]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    xor bh, al
    mov [word 36866], bl
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x7
    movsx eax, word [gs:word 8193]
x7:
x8:
    add [gs:word 0xFFFE], ebx
x9:
    mul dh
    mov esi, 0x4003
    mov edi, 0x7791
    mov ecx, [fs:di-10089]
    a32 movsd
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fbstp  [di+8]
    int 56
    int 49
    dw 0x801
    cmp bp, bx
    js strict near b7 + 0
    jns strict near b7 + 0
    times 9 db 0xCC
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b7:
    int 50
    cli
    jle short x10
    dec dword [gs:si+16377]
x10:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov [di], si
    int 49
    dw 0x8D5
    jmp strict near b8 + 0
b8:
    db 0x66
    enter 0, 0
    mov [es:ecx+6029], ecx
    db 0x66
    leave
    fild qword [di+6510]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xE000
    mov ss, ax
    mov esp, 0x4020
    push esp
    pop ebx
    mov [di-26485], bl
    shr di, 4
    mov ax, 0xFFFF
    mov [bx+si-4135], di
    fdivr dword [esi-3516]
    mov ax, [es:si+30600]
    push ebx
    mov eax, [ss:word 16412]
    int 49
    dw 0xC5
b9:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    mov cx, 1
x11:
    xor ah, ah
    add bp, dx
    loop x11
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [bx+16351]
    int 56
    mov [ebx-17], ecx
x12:
    and word [gs:dword 0x80000000], 3
x13:
    mov [bx+si-8229], cx
    mov dx, 12
    btc word [gs:esi+24566], dx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x401C
    db 0x66
    enter 4, 1
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    db 0x66
    leave
    int 49
    dw 0x1
    jmp strict near b10 + 0
b10:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, -63
    pushf
    sti
    pushf
    cli
    int 0x62
    popf
    popf
    mov cx, 0xC7FF
    mov es, cx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    pushfd
    popfd
    jcxz x14
    mov dword [ebx+48099], 1908401439
x14:
    shr cx, 1
    mov [esi+21], ch
    int 0x63
    int 49
    dw 0x8C5
    js strict near b11 + 0
    jns strict near b11 + 0
b11:
    mov [gs:si+22505], dx
    mov bx, 0xC675
    xlatb
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x4014
    db 0x66
    enter 32, 3
    db 0x66
    leave
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    fcom dword [gs:bp-25341]
    fnstsw ax
    and ax, 0xFDFF
    mov byte [si-115], -35
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    fisub dword [gs:dword 39484]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push edx
    mov eax, [ss:ebp+4]
    pop edi
    fistp dword [bx+si+10620]
    int 49
    dw 0x8C5
    js strict near b12 + 0
    jns strict near b12 + 0
    times 19 db 0xCC
b12:
    cmp edi, edi
    pushf
    sti
    pushf
    sti
    btc dword [ebx+4], 18
    popf
    popf
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x5100
    mov bx, 0xF100
    mov cx, 2
x15:
    fild dword [di+8]
    fistp dword [bx+4]
    movzx eax, byte [di]
    mov eax, [di+8]
    mov [bx+1], eax
    add di, 4
    add bx, 4
    dec cx
    jnz strict near x15
    mov eax, 0xF10B
    push word [ds:bp+si+24545]
    pop word [word 61704]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    or word [word 16390], 0x100
    bsr bx, [word 16390]
    int 49
    dw 0x40
    jmp word [fs:word 12332]
b13:
    mov eax, 0x1FF8
    push word 0x3217
    push word 0xA000
    push word x16
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
x16:
    daa
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    sub [ds:bp+di-20758], ebx
    or si, [esi]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [di-4337]
    int 49
    dw 0x8C5
    jmp word far [fs:bp-4070]
    times 23 db 0xCC
    times ((((0x1000 - 37 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 37 - ($ - $$)) & 0xFFF) : 0) nop
b14:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lea esi, [bp+132]
    mov cx, 1
x17:
    dec bx
    cmp ax, bx
    adc bh, [es:esi+esi*2-16820]
    mov bl, [word 16548]
    loop x17
    push esp
    pop edx
x18:
    int 0x20
x19:
    int 54
    fld qword [si+1]
    push esp
    pop ecx
    pushf
    cli
x20:
    mov word [fs:word 0xFFFF], 5
x21:
    popf
    int 49
    dw 0x8D5
    js strict near b15 + 0
    jns strict near b15 + 0
    times 10 db 0xCC
    times ((((0x1000 - 31 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 31 - ($ - $$)) & 0xFFF) : 0) nop
b15:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [es:ecx+40947], -93
    int 0x61
    mov ebp, 0x402C
    db 0x66
    enter 8, 2
    db 0x66
    leave
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    xor eax, [word 5786]
    add ecx, 0
    pushf
    cli
    mov ebp, [edx+126]
    popf
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    pushfd
    popfd
    movsx ecx, word [si+16]
    push word 0xC7FF
    pop ds
    mov word [si+3958], 0x8001
    xor dx, dx
    div word [esi+3958]
    int 49
    dw 0x0
    push word b16
    ret
b16:
    mov bx, 0x4097
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x22:
    invd
    times 19 db 0xCC
x23:
    fstp dword [esi+11]
    add eax, 0
    jno strict near x24
    cli
    mov cx, 4
    shr word [bx-20409], cl
    sti
    int 0x63
x24:
    int 0x62
    cmp ebx, 100
    jge short x25
x26:
    push word [ds:dword 0x10004]
x27:
x25:
    int 49
    dw 0x8D5
    jmp word 0x9000:b17
    times 20 db 0xCC
b17:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:bx+si-20733]
    fldz
    fldz
    fdivp st1, st0
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bx+si-28923]
    btc word [word 42641], 12
    cmp ax, [bx+si-16673]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 2
    rcl dword [gs:bx-23221], cl
    mov [bx+si-14022], bx
    mov bx, 0x500F
    mov di, 0xA008
    mov cx, 8
x28:
    fild dword [bx+8]
    fistp dword [di-4]
    shl dword [di], 1
    cmp [di+4], eax
    add bx, 4
    dec cx
    jnz strict near x28
    sub cx, si
    jl short x29
    cwde
x29:
    int 49
    dw 0x8D5
    jmp strict near b18 + 0
    times 16 db 0xCC
b18:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebx, [esi+esi*4-41580]
    push si
    mov si, x30
    call si
    jmp strict near x31
x30:
    sbb cx, -105
    ret 2
x31:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 0x61
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    shr ecx, 1
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fldpi
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    add eax, 0
    pushf
    cli
    cmp edi, [bx+di-26135]
    popf
    int 49
    dw 0x8D5
    jmp strict near b19 + 0
b19:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    cwd
    jp strict near x32
    mov bx, 0x7EF5
    xlatb
    add esi, [gs:bx+8454]
    int 56
x32:
    push cx
    mov dx, [esp]
    push word 0x3247
    popfw
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x33:
    shl byte [ss:dword 0x20000], 1
    times 4 db 0xCC
x34:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
x35:
    in eax, dx
x36:
    mov dx, 0xCBA0
    mov gs, dx
    movzx esi, word [di+8]
    mov word [di+17564], 3176
    int 49
    dw 0x8D5
    jmp strict near b20 + 0
    times 23 db 0xCC
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
b20:
    mov ch, [dword 41985]
    mov ebx, [gs:di+17909]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [dword 40972], 111
    fld dword [di]
    mov cx, 2
x37:
    add eax, [di+25867]
    loop x37
    fld st1
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    adc ch, [es:di+64]
    int 49
    dw 0x8D5
    mov si, b21
    jmp si
b21:
    sti
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ecx, word [es:dword 41660]
    mov ebp, 0xA084
    test cx, 16384
    int 56
    lea bp, [bp+14302]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lds bx, [fs:bp+22487]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fld1
    and cx, 16384
    int 49
    dw 0x8C5
    mov di, b22
    jmp di
    times 6 db 0xCC
    times ((((0x1000 - 36 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 36 - ($ - $$)) & 0xFFF) : 0) nop
b22:
    imul dx, [ds:bp], 127
    mov [bx+20599], dx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push word [bx+14618]
    pop word [bx+24688]
    mov [ds:bp+12], cl
    xor dx, [bx]
    sti
    or edx, 1541473939
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    faddp st1, st0
    mov esi, 0xB000
    mov edi, 0xDFEF
    mov ecx, 33
    a32 repne cmpsb
    int 49
    dw 0x8D5
    jmp word [fs:bx-20297]
b23:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xDC7C
    pop es
    int 0x61
    call word 0x9000:x38
    jmp strict near x39
x38:
    lea ax, [word 20477]
    mov [bx+12], edi
    retf
x39:
    jnz strict near x40
x41:
    fld dword [ds:word 0xFFFF]
x42:
    mov [ds:bp-14550], di
x40:
    mov [bx+14566], di
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xBFFF
    mov ds, bx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    rcl dh, 5
    add esi, [bx+6242]
    pushf
    popf
    add sp, 20486
    push dx
    mov bx, [bp-18500]
    pop cx
    int 49
    dw 0x8D5
    jmp strict near b24 + 0
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
b24:
    mov edi, [gs:ebp+ebp*2-158417]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    movzx esi, byte [ds:bp+14319]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ebp, cl
    test dword [gs:word 17928], 84
    bswap edi
    int 49
    dw 0x8C5
    jmp word 0x8000:b25
    times 12 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b25:
    jo strict near x43
    mov [gs:word 50688], dx
x43:
    inc si
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    and si, [gs:word 5634]
    mov si, 0x72CB
    mov di, 0x992
    mov cx, 64
    rep movsw
    mov si, 0x8011
    mov di, 0x183F
    mov cx, [fs:di-2046]
    rep stosb
    and eax, 50
    ficom word [es:di+4088]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    sbb cx, 16384
    int 49
    dw 0x8D5
    jmp word far [fs:di+14333]
b26:
    lea di, [word 28684]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:si-25251], eax
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 53
x44:
    add edx, [ss:word 0xFFFE]
x45:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x46
    mov [si-24576], ax
x46:
    xchg di, bx
    inc eax
    int 49
    dw 0x8D5
    jmp word [fs:bx+si+8234]
b27:
x47:
    push word [ss:word 0xFFFF]
    times 2 db 0xCC
x48:
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    mov bp, 0x700C
    btr word [gs:bx-4896], 10
    int 0x62
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    and cx, [bx+si+32751]
    int 49
    dw 0x8C5
    jmp strict near b28 + 0
b28:
x49:
    mov word [gs:dword 0x10000], 5
x50:
    push word 0xC7FF
    pop gs
    int 0x63
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x7014
    push esp
    pop edi
    mov bp, 0x8011
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    pop ax
    int 49
    dw 0x8C5
    jmp strict near b29 + 0
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b29:
    mov [gs:bp+4628], dx
    mov bp, 0x5008
    mov bp, [dword 28680]
    add dh, [gs:bx+si-28695]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    or si, 1
    push si
    mov ax, x51
    call ax
    jmp strict near x52
x51:
    cli
    btr ebp, 7
    sti
    and ebp, [ds:ebx*4-69699]
    mov word [bx+di+32733], -126
    ret 2
x52:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 56
    int 49
    dw 0x8C5
    jmp strict near b30 + 0
    times 19 db 0xCC
b30:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    btc word [gs:ebx-4098], 2
    push bx
    push ax
    mov ax, x53
    call ax
    jmp strict near x54
x53:
    mov eax, [fs:edi+edi*4-172119]
    add ax, [di-28689]
    inc byte [gs:word 61488]
    xchg si, di
    ret 4
x54:
    mov edx, 0x7015
    sti
    int 56
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 56
x55:
    verr ax
    times 6 db 0xCC
x56:
    int 49
    dw 0x8D5
b31:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [bx+si-10292], si
    fnsave [es:di-26673]
    mov dx, 0xFF
    frstor [es:bx+di+10171]
    mov di, 0x17E0
    mov cx, 27
    mov eax, 0x7F
    rep stosd
    mov di, [fs:edi+edi*2+1900]
    push bp
    call word 0xA000:x57
    jmp strict near x58
x57:
    mov [bx+di-28632], bx
    xchg ax, [si-954]
    retf 2
x58:
    mov [word 36912], edi
    int 49
    dw 0x8D5
    jmp word 0x8000:b32
    times 6 db 0xCC
b32:
    sbb [bx+si-14388], di
    mov bx, 0x2
    sub si, 79
    bts word [es:edi-34848], 6
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    enter 16, 0
    mov [si+89], ecx
    leave
    mov ss, word [fs:di-24590]
    mov esp, 0x1FFC
    push word [gs:bx+di+5834]
    int 49
    dw 0x1
    push word b33
    ret
    times 1 db 0xCC
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b33:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ecx, edx
    jnp strict near x59
    ror bx, 4
x59:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    mov sp, 1
x60:
    push di
x61:
    mov sp, 0x1FFA
    mov bx, 0x90A0
    int 49
    dw 0xD5
    jmp word far [fs:word 12378]
b34:
    int 54
    fistp word [edi]
    mov si, [bx+si+30607]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    mov ax, [fs:bx+32705]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    lock cmpxchg [bx+di+28636], di
    call strict near x62
    jmp strict near x63
x62:
    or byte [gs:di-4176], 88
    ret
x63:
    int 0x60
    int 49
    dw 0x8C5
    jmp strict near b35 + 0
    times 23 db 0xCC
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b35:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov edi, [fs:dword 20579]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx-20628], ax
    jecxz x64
    mov [di-128], cx
x64:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    pop esi
    pop edx
    pop edi
    pop eax
    pushaw
    popaw
    fld dword [bx+64]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    not word [bx-1]
    int 49
    dw 0x8C5
b36:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fstp dword [word 8208]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:bx-8249]
    pop bp
    pop bx
    pop di
    pop di
    cmpxchg [word 32783], cx
    mov ecx, [word 10240]
    push dword 0xF000
    pop esp
    pushfw
    popfw
    call word [fs:word 4201]
    jmp strict near x66
x65:
    movzx eax, word [es:word 11881]
    xor ax, 2
    mov dx, [esp-8191]
    ret
x66:
    push word 0xE001
    pop ss
    mov esp, 0xCFEE
    push dword 27
    int 49
    dw 0x8C5
    jmp strict near b37 + 0
b37:
    cmp eax, -34
    pushf
    sti
    mov word [word 36880], 67
    popf
    mov bp, 0xCFE2
    db 0x66
    enter 8, 4
    mov sp, 0xFFFE
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x67:
    pop ecx
    times 17 db 0xCC
x68:
    mov sp, 0xCFCE
    db 0x66
    leave
    mov di, [fs:bp+24713]
    int 54
    fsub qword [ds:bp-20441]
    int 56
    int 49
    dw 0x8D5
b38:
    int 54
    fild qword [gs:bp+di+6140]
    int 0x63
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jle strict near x69
    pushfd
    popfd
    pushf
    popf
x69:
    int 0x62
    mov bp, [fs:di+16459]
    int 54
    fild qword [di-1]
    mov cx, 2
x70:
    cmp bh, ch
    mov word [di+8175], 8122
    add [di+28652], di
    loope x70
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:di-32691]
    jmp strict near x72
x71:
    sbb cx, [gs:word 35654]
    dec di
    ret
x72:
    int 49
    dw 0x8D5
    push word b39
    ret
    times 3 db 0xCC
b39:
    mov [es:di+14359], edx
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0x6FF6
    push word [di+16]
    mov bp, [fs:di-32688]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jno strict near x73
    int 56
    rcl dl, 3
x73:
    adc cx, [ds:bp]
    call word far [fs:di-24491]
    jmp strict near x75
x74:
    or [gs:esp+34998], edi
    and cx, di
    retf
x75:
    int 49
    dw 0x8C5
    jmp word [fs:bp+di-16303]
    times 19 db 0xCC
    times ((((0x1000 - 35 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 35 - ($ - $$)) & 0xFFF) : 0) nop
b40:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0xA000:x76
    jmp strict near x77
x76:
    mov [dword 12302], cx
    int 56
    mov cx, 3025
    bt word [ds:bp+di+16376], cx
    retf
x77:
    int 56
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x78:
    ltr ax
    times 9 db 0xCC
x79:
    cmp edx, edx
    pushf
    cli
    mov si, 8
    btc word [ds:bp+si-8], si
    popf
    ja short x80
    cli
    test [word 53285], cx
    sti
x80:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [ds:bp+si+12287]
    int 49
    dw 0x8C5
    push word b41
    ret
b41:
    rcl word [ds:bp+si+4237], 7
    jnp strict near x81
    int 0x61
    cli
x81:
    cmc
    lea bp, [si+24584]
    int 0x61
    neg dx
    mov sp, 3
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x82:
    push esi
x83:
    mov sp, 0x6FF4
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [fs:dword 20604]
    jmp strict near x85
x84:
    and bp, 1
    int 56
    retf
x85:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    jo strict near x86
    aad
x86:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x2964
    xlatb
    int 49
    dw 0xC4
    jmp strict near b42 + 0
    times 19 db 0xCC
b42:
    mov sp, 1
x87:
    push word 5
x88:
    mov sp, 0x6FF4
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xC000
    pop ss
    mov sp, 0xD010
    push si
    pop di
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x5FE0
    mov esp, ebx
    pop dx
    pop si
    pop bp
    test [bx+8], ax
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x89:
    lsl bp, word [ss:bx+12324]
x90:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3286
    popfw
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    pop word [bx-25576]
    jecxz x91
    xchg bx, [gs:ebx+32824]
x91:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    or ax, [word 27471]
    int 49
    dw 0x8C5
    jmp word 0x9000:b43
b43:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xA5D2
    xlatb
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    pop cx
    mov [esp+17885], si
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fmul qword [bx-19508]
    sbb cx, cx
    fldcw word [fs:bx-13650]
    int 49
    dw 0x8D5
    jmp strict near b44 + 0
b44:
    mov di, [fs:bx+27312]
    int 56
    lea edx, [bx+di-7064]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    or dx, cx
    mov cx, 5
x92:
    inc dx
    loope x92
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    and bx, [dword 49168]
    int 49
    dw 0x8C5
    mov cx, b45
    jmp cx
b45:
    mov ax, 0x2F1C
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x93:
    db 0x66, 0xE9
    dd 0x47FA7
x94:
    mov fs, word [fs:di-30025]
    fcomp dword [ds:dword 12301]
    sub cl, [di+18156]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xF00B
    mov di, 0x83F
    mov cx, 8
    movsb
    add edi, 2
    int 56
    int 49
    dw 0x8D5
    jmp word 0xB000:b46
    times 22 db 0xCC
b46:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    push word 0xBD3E
    pop es
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov bl, [es:word 27678]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    jz strict near x95
    mov [si+24588], ecx
x95:
    int 56
    int 49
    dw 0x8D5
    jmp word [fs:si+16395]
b47:
    mov cx, [fs:si-32755]
    push word 0x3257
    popfw
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    stc
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    sti
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    neg word [si+9555]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    call word [fs:si+24591]
    jmp strict near x97
x96:
    bt bx, 10
    sub [word 61468], dx
    shr al, 1
    ret
x97:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    or ax, 0x40
    bsf dx, ax
    mov gs, word [fs:dword 28701]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    bswap ebp
    int 56
    int 49
    dw 0x40
b48:
    sub [si], bp
    mov di, 57
    btc word [di-4141], di
    mov bh, [dword 61456]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    int 0x60
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x98:
    ret
x99:
    mov sp, 0x5FE8
    mov cx, 0
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x100:
    idiv cx
    times 3 db 0xCC
x101:
    mov dx, 0x5003
    xchg sp, dx
    push word 5725
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    push eax
    add esi, 0
    pushf
    popf
    int 49
    dw 0x8D5
    jmp word far [fs:di-28698]
    times 4 db 0xCC
b49:
    mov esp, [fs:si+16407]
    push di
    mov bx, [si+27995]
    pop cx
    mov sp, 0xB000
    push cx
    pop dx
    btc word [ss:word 65534], 1
    fild dword [bx+di-4326]
    fxtract
    fstp qword [dword 61464]
    fstp dword [ds:esp+2048]
    cmp cx, bp
    jnz strict near x102
    not edi
    mov ah, [esp+16252]
x102:
    sar word [gs:bx-4145], 1
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [bx+si-20525]
    jp strict near x103
    cmp ax, bx
    pushfd
    popfd
x103:
    int 49
    dw 0x8C5
    jmp strict near b50 + 0
b50:
    mov eax, [fs:bp+si+3]
    int 56
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fist dword [ds:bp+20464]
    fnclex
    fldcw word [fs:word 12331]
    fldpi
    fldpi
    fmulp st1, st0
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    mov edi, 0xA6BA9EFB
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    lea bx, [eax-35008]
    fstp qword [ds:eax*2-40968]
    fnclex
    fldcw word [fs:bx+di-9766]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [gs:eax-35007], 474
    int 56
    fnclex
    fldcw word [fs:dword 28720]
    fld1
    fldz
    fdiv st1, st0
    mov cx, 0x7
    mov dx, 0
    div cx
    fild dword [edi+1497759868]
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bx+30938]
    int 49
    dw 0x0
    jmp word 0x8000:b51
    times 23 db 0xCC
b51:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xF000
    pop fs
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    xor ax, si
    fild word [ds:bp+si+9423]
x104:
    neg byte [es:dword 0x10000]
x105:
    mov [word 61191], dx
    fst dword [ds:bp+30528]
    jo short x106
    int 56
x106:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    int 56
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    dec edx
    int 49
    dw 0x8D5
    jmp word far [fs:bx+22844]
    times 15 db 0xCC
    times ((((0x1000 - 30 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 30 - ($ - $$)) & 0xFFF) : 0) nop
b52:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 5
    shr word [bx+si+31057], cl
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [bx+si-5973], cl
    mov es, word [fs:bp+si-16268]
    fldpi
    fsqrt
    fstp st0
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp+si+4099], al
    mov sp, 1
x107:
    push word [ds:bp-285]
x108:
    mov sp, 0xB000
    push ecx
    pop ecx
    cli
    add di, -4096
    sti
    mov dl, [bx+10424]
    mov [di+20897], dh
    push word 0xC800
    pop gs
    int 49
    dw 0x8D5
    jmp word 0xB000:b53
b53:
    mov bx, bp
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 20
x109:
    mov [dword 40980], dx
    loop x109
    mov sp, [fs:bp-20350]
    push word 0x3A03
    popfw
    push si
    push ax
    mov di, x110
    call di
    jmp strict near x111
x110:
    sub dx, bx
x112:
    lmsw cx
x113:
    rcl edx, 1
    mov dx, di
    ret 4
x111:
    sar dword [ss:word 40962], 2
    int 0x60
    int 49
    dw 0xC5
    js strict near b54 + 0
    jns strict near b54 + 0
b54:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    lea ebp, [bp+12]
    fld st1
    lds dx, [fs:bp+28793]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x114
    jmp strict near x115
x114:
    mov dl, [ds:bp-13531]
    cmp [ebp-8454], di
    or [es:bp-2681], cx
    xchg edx, [es:word 13824]
    ret
x115:
    cmp edi, edx
    pushf
    popf
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    stc
    fsubp st1, st0
x116:
    mov word [gs:word 0xFFFF], 5
x117:
    mov cx, [dword 41008]
    int 49
    dw 0x8D5
    jmp word 0x8000:b55
b55:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    mov bp, 0xA020
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    mov cx, 2
x118:
    test ax, bp
    or word [es:word 38138], -52
    loop x118
    ficomp word [esp-14]
    int 49
    dw 0x8C5
    jmp strict near b56 + 0
    times 14 db 0xCC
b56:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push edi
    mov esi, [esp]
    pop eax
    test word [word 62779], 283
    mov esi, [es:word 4116]
    mov di, [fs:dword 20642]
    pop dword [di-4]
    push bx
    pop cx
    lss esp, [fs:dword 28836]
    mov si, 0xB70
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-4]
    mov [dword 2928], bp
    int 49
    dw 0x8C5
    jmp word 0xA000:b57
    times 10 db 0xCC
b57:
    popad
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
x119:
    verr si
x120:
    movzx eax, word [gs:word 28680]
    mov ax, 0x1004
    mov [es:word 4587], ah
    db 0x66
    enter 8, 0
    mov [ds:bp+32737], edi
    db 0x66
    leave
    js strict near x121
    sub al, [dword 20488]
x121:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bp, 2
    xor [dword 49148], ecx
    int 49
    dw 0x8C5
b58:
    fsub dword [es:word 26404]
    sub bx, 32702
    or cx, 0x80
    bsr cx, cx
    mov word [ss:word 63927], 20890
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    smsw word [gs:word 16388]
    mov si, 0xE001
    mov ss, si
    mov sp, 0x3014
    lea ecx, [si+26595]
    mov cx, [si-16439]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x122:
    pop bx
x123:
    mov sp, 0x3014
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [fs:si-28502]
    int 49
    dw 0x40
    jmp strict near b59 + 0
    times 20 db 0xCC
b59:
    inc di
    mov si, 0xC000
    mov di, 0x200F
    mov cx, [fs:dword 20654]
    rep movsb
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [di+12265], bx
    mov ax, [fs:di+4259]
    int 49
    dw 0x8C5
    jmp word [fs:dword 20660]
    times 3 db 0xCC
b60:
    mov dx, [fs:si+28854]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x9FF1
    mov bx, 0x2FF0
    mov cx, 5
x124:
    add [bx-4], eax
    inc dword [bx+1]
    add si, 4
    dec cx
    jnz strict near x124
    fnclex
    fldcw word [fs:si-20301]
    fldz
    fldz
    fdivp st1, st0
    fxch st1
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:di+4267]
    int 0x62
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    sub ecx, ebx
    int 49
    dw 0x8D5
    mov ax, b61
    jmp ax
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b61:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [di], esi
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    jnp strict near x125
    xor ax, [dword 12272]
    mov [di+16], bp
x125:
    lock sbb [bx-26058], bx
    add ax, bp
    int 49
    dw 0x8D5
    jmp word far [fs:bx+204]
b62:
    jnc strict near x126
    mov esi, [es:bx-28643]
    mov bp, [bx-3933]
x126:
    fstp tword [di+12264]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [di+4065]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    mov bx, 0xCFFA
    mov di, 0xCFFF
    mov cx, 2
x127:
    push word [bx]
    pop word [di-4]
    xor [bx+4], ax
    add bx, 1
    add di, 4
    dec cx
    jnz strict near x127
    int 49
    dw 0x8D4
    jmp word far [fs:bx+16580]
b63:
    lea edi, [bp+di-12260]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov bl, [ds:bp+di+5908]
    cmp edx, -40
    mov cx, 7
    rcl word [ds:bp-5571], cl
    mov bp, 0x3014
    db 0x66
    enter 0, 2
    cmp edi, 36
    pushfd
    popfd
    db 0x66
    leave
    xchg di, ax
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xC800
    mov ss, bx
    mov sp, 0x8000
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    sub [bp+64], al
    push si
    mov sp, 0xFFFE
x128:
    popad
    times 13 db 0xCC
x129:
    mov sp, 0x7FFE
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fmulp st1, st0
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [ds:bp-24596]
    fxtract
    fstp qword [esp-20478]
    fstp dword [es:bp-23670]
    int 49
    dw 0x8D5
    jmp word 0xB000:b64
    times 10 db 0xCC
b64:
    add cx, [gs:bx+26640]
    mov si, 0x1FFF
    mov di, 0x400E
    mov cx, 3
    rep movsb
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    ja strict near x130
    mov ebx, [fs:bx+si+26818]
x130:
    xadd [gs:bp+si+31589], esi
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ebp, [es:dword 12300]
    int 49
    dw 0x8D5
    jz strict near b65 + 0
    jnz strict near b65 + 0
b65:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0x1
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x131:
    cmp si, [word 16382]
    inc di
    xadd [es:word 28688], dx
    loopne x131
    mov ss, word [fs:dword 4299]
    mov esp, 0x457D2FFE
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x132:
    shl word [ds:word 0xFFFF], 1
x133:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    mov si, dx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    jz short x134
    sub ecx, -4
x134:
    int 49
    dw 0x8D5
    push word 0x32C3
    push word 0x8000
    push word b66
    iretw
    times ((((0x1000 - 26 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 26 - ($ - $$)) & 0xFFF) : 0) nop
b66:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    mov bp, 1066
    btr word [es:bp-25629], bp
    lea esp, [esp-1]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [ds:bp], bx
    mov ch, [ds:bp+132]
    movsx eax, word [es:bp-21531]
    and word [ds:bp], 20029
    int 49
    dw 0x8C5
    jc strict near b67 + 0
    jnc strict near b67 + 0
b67:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    add bp, 4096
    mov [dword 5162], bx
    xor di, [es:bp+7174]
    mov [ds:bp+64], si
    adc bx, [ds:bp-128]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov ch, [dword 5163]
    int 49
    dw 0x8D5
    jmp word 0xB000:b68
    times 10 db 0xCC
b68:
    add dword [dword 5286], -7
    lahf
    mov bx, 0x17F1
    xlatb
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x5EC0
    int 56
    test esi, -4
    lock xadd [bx-8777], ax
    int 49
    dw 0x8D5
    jmp strict near b69 + 0
b69:
    inc cx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    xor [ds:bp], ch
    mov sp, 0xFFFF
x135:
    pop word [bx-30713]
    times 11 db 0xCC
x136:
    mov sp, 0x2FFD
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x137:
    bsf di, [fs:word 0xFFFF]
x138:
    mov [es:esp-1165787119], di
    adc di, bp
    adc bx, [bx]
    lea ax, [bp+3]
    int 49
    dw 0x8D5
    jmp word [fs:bp-857]
    times 13 db 0xCC
b70:
    test bp, si
    mov ebp, 0x457D301D
    db 0x66
    enter 8, 1
    db 0x66
    leave
    lock xor word [word 59296], 62
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:bp+19301], ecx
    test byte [gs:ebp-1165787134], -126
    cmp bp, cx
    pushfw
    popfw
    mov si, 0x9E70
    mov di, 0x8013
    mov cx, 100
    rep movsd
    fld dword [di+3679]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov ch, [si-19360]
    mov word [gs:bp+26504], 10115
    int 49
    dw 0x8D5
    jz strict near b71 + 0
    jnz strict near b71 + 0
    times 15 db 0xCC
b71:
    aam
    push dword [ds:bp+di+18839]
    pop dword [di-13159]
    mov ebp, 0x457D100C
    mov esp, ebp
    push word [si+28688]
    pop word [di]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 1
    shl ah, cl
    adc word [si+32767], 14580
    mov bx, [es:ebp-1165794976]
    mov dword [gs:di-16771], -29
    inc ax
    test eax, 2
    mov cx, 1
x139:
    mov [es:bp+si-30445], bp
    inc di
    cmp ax, dx
    sbb edx, eax
    loopne x139
    int 49
    dw 0x8D5
    push word 0x3253
    push word 0x9000
    push word b72
    iretw
    times 21 db 0xCC
b72:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    int 56
    push dword 0x3253
    push dword 0x9000
    push dword x140
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
x140:
    lea esp, [esp+4]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [fs:bp+8391]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    pushf
    sti
    mov [di-28672], si
    popf
    das
    int 49
    dw 0xD5
    mov bx, b73
    jmp bx
    times 16 db 0xCC
b73:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push word -25
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [si+28816]
    mov eax, 0xA002
    mov ebp, 0x457D100E
    db 0x66
    enter 32, 3
    mov bx, 0x26ED
    xlatb
    db 0x66
    leave
    int 49
    dw 0xD5
    jmp strict near b74 + 0
b74:
    fnstsw ax
    and ax, 0x38FF
    lea edi, [ebp-1165774814]
    mov cx, 0xDB25
    mov dx, 0
    div cx
    shrd dx, ax, 1
    neg word [bx+si+24576]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    lahf
    int 49
    dw 0x8D5
b75:
    adc cl, [es:bx+di-26383]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 52
    mov sp, 0xFFFF
x141:
    pop cx
x142:
    mov sp, 0x100E
    mov sp, 0xFFFF
x143:
    pop bx
x144:
    mov sp, 0x100E
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x457DDFE0
    pop esp
    push word 0x3A86
    popfw
    mov ebp, 0x457DE000
    enter 8, 3
    leave
    mov dx, 0x19F
    shl dx, 2
    lds bx, [fs:si+28887]
    push word [dword 40960]
    pop word [bx+di-2048]
    mov [edi+12], ebx
    int 49
    dw 0xC5
    push word b76
    ret
    times 4 db 0xCC
b76:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov [di+8208], ecx
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    adc dword [dword 57344], 386311579
    mov [bx+di+24528], eax
    push dword 0x3AC7
    push dword 0x9000
    push dword x145
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
x145:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xEFFE
    pop fs
    int 49
    dw 0x8D5
    jmp strict near b77 + 0
b77:
    mov si, 0xC000
    mov gs, si
    sub [edi-49], ax
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    and bx, 99
    fild qword [edi-36904]
    mov [bx+si+32674], edi
    mov ch, [bx-12385]
    int 49
    dw 0x8C5
    jz strict near b78 + 0
    jnz strict near b78 + 0
b78:
    mov ax, 0xE003
    or cx, 0x1
    bsr dx, cx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    mov bx, 0x9330
    xlatb
    sub dh, [es:bx+si-21074]
    int 56
    or word [bx+di+11416], 0x800
    bsr di, [word 32760]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    int 49
    dw 0x40
    mov bx, b79
    jmp bx
    times 4 db 0xCC
b79:
    lss sp, [fs:bp+si-20229]
    pushad
    mov esi, 2147483647
    popad
    sti
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    sub cx, 4
    fild dword [bp+16386]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 1
x146:
    mov word [gs:word 351], 56
    loop x146
    int 49
    dw 0x0
    jmp strict near b80 + 0
b80:
    mov dx, x147
    call dx
    jmp strict near x148
x147:
    cmp word [word 24574], -123
    mov eax, 0x4D1D
    mov cx, [ss:word 45056]
    ret
x148:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    int 56
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    ficom dword [esp-1165824426]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    not word [dword 30704]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    push di
    call strict near x149
    jmp strict near x150
x149:
    mov dword [word 49184], 0x3
    xor edx, edx
    div dword [word 49184]
    stc
    sub al, [word 14320]
    ret 4
x150:
    mov ebx, [fs:word 28927]
    adc cx, dx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp strict near b81 + 0
    times 11 db 0xCC
b81:
    int 0x61
    int 0x61
    rcl di, 1
    mov ax, 0x300C
    daa
    cmp [dword 12304], eax
    cli
    lea bp, [bx+16408]
    sti
    cmc
    mov word [ss:bx+16380], 26383
    sti
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    int 49
    dw 0x8D5
    jmp strict near b82 + 0
    times ((((0x1000 - 38 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 38 - ($ - $$)) & 0xFFF) : 0) nop
b82:
    jc short x151
    mov esi, [fs:ebx*8-77629]
x151:
    dec edx
    mov word [bx+16408], -11
    dec ecx
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp-8224], di
    int 56
    mov dword [ss:ebx+16410], -20
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x9FFF
    mov di, 0xE00E
    mov cx, 2
    repe cmpsb
    lea esp, [esp-8]
    jl short x152
    sar byte [bp], 1
x152:
    int 49
    dw 0x8C5
b83:
    adc dh, [word 24577]
    sub esi, 246961396
    add dx, si
    mov sp, 1
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x153:
    call strict near $ + 40
    times 11 db 0xCC
x154:
    mov sp, 0x8FF6
    mov dx, [fs:dword 20743]
    int 49
    dw 0x8D5
    push word b84
    ret
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b84:
    mov [bx+16424], si
    add sp, [fs:bp-24343]
    lea esp, [esp-8]
    mov si, 0x6FFC
    mov di, 0x4010
    mov cx, [fs:bp+di+24797]
    rep movsd
    int 56
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    lea esp, [esp+2]
    mov di, [gs:bx+si+31617]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 49
    dw 0x8D5
    jmp word 0x8000:b85
    times 1 db 0xCC
b85:
    cli
    daa
    sti
    mov si, 0x8F5C
    mov di, 0x200C
    mov cx, 8
    es cmpsd
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0x8008
    push dword 0x3292
    popfd
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    cli
    mov bx, 0x7020
    jz short x155
    mov ax, [fs:bx+di-16161]
x155:
    imul bp, [bp+di+5499], 19999
    lea esp, [esp+4]
    int 49
    dw 0x801
    mov bp, b86
    jmp bp
    times 8 db 0xCC
b86:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cmp eax, 92
    jge short x156
    and si, di
x156:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:bx+di-16158]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    fcomp qword [ebx-20496]
    mov cx, 5
x157:
    mov [ss:word 30766], si
    movsx edx, word [es:bx-24353]
    sub dl, [bx-4]
    loop x157
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x2FDE
    mov edi, 0x6FEE
    mov ecx, [fs:ebx-16140]
    a32 scasw
    int 49
    dw 0x8D5
    jmp word 0xB000:b87
    times 14 db 0xCC
b87:
    shld word [gs:bx+di-12271], bx, 1
    mov cx, [word 12386]
    movsx eax, byte [ss:bx+di+21920]
    mov [bx+di-28644], di
    cli
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [dword 28656]
    fstp st0
    int 0x63
    movsx dx, byte [bx+si-12301]
    int 49
    dw 0xC5
    jmp word 0x8000:b88
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b88:
    mov di, 0xE000
    mov ss, di
    mov esp, 0x1C04C020
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3A03
    push word 0x8000
    push word x158
    iretw
x158:
    mov sp, 1
x159:
    push word [bx+si+30]
x160:
    mov sp, 0xC020
    into
    or [gs:bx+di+24700], ax
    int 49
    dw 0x8C5
    jmp word 0xA000:b89
    times 5 db 0xCC
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b89:
    xchg ebp, [di+8196]
    mov bx, 0x11EF
    xlatb
    add bx, 4096
    fadd dword [bx+si-1703]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    neg bx
    lss esp, [fs:bx-27897]
    push esp
    pop eax
    btc di, 5
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    sub sp, 28662
    push bx
    int 49
    dw 0x8D5
    jz strict near b90 + 0
    jnz strict near b90 + 0
    times 4 db 0xCC
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b90:
    mov bp, [bx+16]
    lss esp, [fs:bx-27889]
    pop word [ss:bx+si+24299]
    mov si, 0xD001
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x8CF2
    xchg sp, si
    push bx
    mov dx, [bx+si-2820]
    pop di
    xor cx, -14
    push dword 127
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ebx-21278], cx
    fistp dword [bx+si-15979]
    int 49
    dw 0x8C5
    jmp word [fs:di-27883]
    times 10 db 0xCC
b91:
    mov bp, [ebx+16]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    xor ebx, [di-24990]
    movzx edi, byte [esi+eax*2-73608]
    test ecx, edx
    add edi, 0
    pushf
    popf
    xadd [ss:dword 47591], di
    mov cx, 9
x161:
    add ebp, 0
    sbb word [es:si-23747], 27573
    loop x161
    cmpxchg [word 32003], dx
    fnclex
    fldcw word [fs:word 20777]
    fldz
    fldz
    fdivp st1, st0
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:si-27592]
    int 49
    dw 0x8D5
    jmp strict near b92 + 0
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
b92:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edi, [ss:si+15604]
    jl strict near x162
x162:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    fmulp st1, st0
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    lea bx, [si+16404]
x163:
    bsf esi, [gs:dword 0x1FFFF]
    times 7 db 0xCC
x164:
x165:
    db 0x66, 0xE9
    dd 0x476E5
x166:
    int 56
    fld dword [word 40962]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    push word b93
    ret
    times 22 db 0xCC
b93:
    imul word [word 8190]
    mov di, [bx+124]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [bx-1], 11659
    mov si, 0xE0FD
    mov di, 0x1013
    mov cx, 1
    rep movsb
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    fld tword [bx+di+17145]
    mov ecx, 0x0
    int 49
    dw 0x801
    cmp ecx, 42
    jz strict near b94 + 0
    jnz strict near b94 + 0
    times 20 db 0xCC
b94:
    imul esi, [di+18554], 59
    btc esi, 21
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    dec bp
    mov sp, 3
x167:
    push dword [di+13656]
    times 8 db 0xCC
x168:
    mov sp, 0x8CEE
    int 49
    dw 0x8D5
    mov cx, b95
    jmp cx
    times 19 db 0xCC
b95:
    mov edi, [fs:di+16665]
    fild qword [bx+4866]
    mov si, x169
    call si
    jmp strict near x170
x169:
    neg word [ss:word 14622]
    ret
x170:
    int 0x60
    pushad
    mov ebp, 2147483647
    popad
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    or [es:di+11418], bx
    adc dx, [bx+di+17269]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xB100
    mov si, 0x3004
    mov cx, 5
x171:
    add eax, [bx+1]
    add [si], eax
    add bx, 4
    dec cx
    jnz strict near x171
    mov esi, 0xD003
    mov edi, 0x4FEF
    mov ecx, 33
    a32 rep lodsb
    int 49
    dw 0x8D4
    jmp word 0x9000:b96
b96:
    add esp, [fs:bx-16354]
    pop si
    mov dx, 0x22C1
    push bx
    pop bp
    mov sp, 0xFFFF
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x172:
    pop word [bx+24300]
x173:
    mov sp, 0xACF8
    lea ebx, [bx+di+32505]
    push word 0x3293
    popfw
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x174
    jmp strict near x175
x174:
    mov dword [bx+di-32764], 93
    mov bx, [fs:edi+8519]
    dec eax
    mov ax, 0x4FEF
    ret
x175:
    smsw word [ds:bp+24300]
    or bx, [ebx+ecx*4+20478]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xC001
    mov es, bp
    sgdt [ds:bp-28690]
    int 49
    dw 0x8C5
    jmp strict near b97 + 0
b97:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:di+329]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    push esp
    pop esi
    lds cx, [fs:bp+si-15295]
    adc [word 20463], esi
    fld st4
    int 54
    fmul st0, st1
    fninit
    int 49
    dw 0x8D5
    push word b98
    ret
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b98:
    mov [esi-24496], dh
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [fs:di-16049]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    sbb [ds:bp+di-16455], edi
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    adc ch, [ecx+26290]
    int 0x63
    int 49
    dw 0x8D5
    jmp strict near b99 + 0
    times 3 db 0xCC
b99:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0x9D41
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x176:
    push word [es:word 0xFFFF]
x177:
    popad
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    fcomp qword [word 11576]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x178:
    out 0x41, ax
x179:
    mov bp, [fs:word 20802]
    jecxz x180
    xor [dword 12272], di
x180:
    mov [ds:bp-12974], ebx
    fldpi
    fcom dword [es:bp+770]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    jmp word far [fs:word 4423]
    times 4 db 0xCC
b100:
    call strict near x181
    jmp strict near x182
x181:
    int 0x63
    xadd [es:bp+2853], ax
    shr al, 3
    ret
x182:
    mov [bp-9014], ebx
    pop esi
    pop edi
    pop ebx
    pop ecx
    fbld tword [es:bp+771]
    fstp st0
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push bx
    mov ax, x183
    call ax
    jmp strict near x184
x183:
    mov dx, [word 44360]
    xchg cx, di
    int 56
    ret 2
x184:
    int 49
    dw 0xC5
    jmp strict near b101 + 0
    times 8 db 0xCC
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b101:
    fsub dword [ds:bp+7511]
    lea bx, [esp-15691]
    mov ebp, 0xFFFFFFFE
    add word [word 51322], 27
    mov byte [bx+20465], 83
    ror bx, 14
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov bl, [dword 64832]
    int 49
    dw 0xD5
    jmp word [fs:word 12622]
    times 8 db 0xCC
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
b102:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    lgs si, [fs:bp+4434]
    mov [word 49362], bl
    smsw word [si-30097]
    lea esp, [esp-1]
    int 0x61
    push word 0xC001
    pop ds
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cmc
    int 49
    dw 0xD5
    jmp word far [fs:word 20820]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b103:
    add ax, 16384
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, x185
    call ax
    jmp strict near x186
x185:
    add eax, -4
    inc word [ds:bp+si+31855]
    xor edi, 2
    ret
x186:
    int 56
    seto byte [gs:ebp+29281]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fcom dword [ebp+24841]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    dec di
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    neg word [ds:bp+si-13201]
    int 56
    push word 0xDA02
    pop ds
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    int 49
    dw 0x8D5
    jmp word [fs:bp+12634]
    times 9 db 0xCC
b104:
    js strict near x187
    mov [dword 20447], bx
    cli
x187:
    add edx, esi
    fimul dword [ebp+27889]
    push word -76
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x1FBE
    mov edi, 0x8FEF
    mov ecx, [fs:si+20892]
    a32 repe cmpsd
    int 49
    dw 0x8D5
    jmp word 0xB000:b105
b105:
    movsx eax, byte [bp-4]
    cli
    or bp, [gs:bp+8801]
    push word [es:word 57328]
    fnstsw ax
    and ax, 0x38FF
    int 54
    fnsave [es:word 57232]
    frstor [esp+12141]
    mov di, 0xDF90
    mov cx, 27
    mov eax, 0xFF
    rep stosd
    int 49
    dw 0x8C5
    jmp strict near b106 + 0
b106:
    js short x188
    cli
x188:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [di+24580], si
    movsx edx, word [es:word 63456]
    sbb bh, dh
    lfs si, [fs:dword 12638]
    lds bx, [fs:dword 4418]
    lss sp, [fs:dword 20806]
    pushaw
    popaw
    mov word [bx+di+11377], 27594
    mov [bx-25206], di
    cli
    int 49
    dw 0x8D5
    push word 0x3AC7
    push word 0x9000
    push word b107
    iretw
    times ((((0x1000 - 37 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 37 - ($ - $$)) & 0xFFF) : 0) nop
b107:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [fs:di+12622]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    stc
    ficom dword [gs:bx+si-31373]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    call word [fs:bx+si+1121]
    jmp strict near x190
x189:
    mov word [bx+di+8260], 26950
    adc al, [bx+24696]
    ret
x190:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [bx+di+8196], bp
    ja strict near x191
    cli
    setle al
    sti
    mul bp
    not dword [dword 36141]
x191:
    mov gs, word [fs:bx+di-11948]
    add ecx, edx
    int 49
    dw 0x8D5
    js strict near b108 + 0
    jns strict near b108 + 0
    times 12 db 0xCC
b108:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [gs:bx+di-12], 0x4073
    xor dx, dx
    div word [bx+di+20]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xE94B
    mov fs, di
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    push ax
    call word 0xB000:x192
    jmp strict near x193
x192:
    mov si, 0xE8CB
    cmp dx, ax
    pushf
    sti
    mov si, [di+2300]
    popf
    retf 2
x193:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [dword 59724], eax
    fild word [di-26955]
    fild word [es:di+5797]
    fprem
    fstp st1
    fstp tword [bx+di+5825]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov [word 55720], eax
    int 56
    mov di, [bx-1]
    mov dx, 0xC000
    mov ss, dx
    mov esp, 0x1004
    push esp
    pop edi
    int 49
    dw 0x8D5
    jmp word 0xA000:b109
    times 9 db 0xCC
b109:
    imul bx, [bx-28668]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    sub dx, 4
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    add ch, [di+3]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [edi+57388]
    mov cx, 3
x194:
    mov ax, [dword 61457]
    mov ax, [word 61464]
    mov [word 53263], cx
    add edx, 0
    loopne x194
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xE000
    pop ss
    mov esp, 0xB000
    call strict near x195
    jmp strict near x196
x195:
    int 56
    ret
x196:
    cli
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0x1A3B23C9, 0xFFFFF, 0xF3, 0xC
    DESC 0xBCE54, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC6E2C, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xD3923, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC352E, 0xFFFFF, 0xF3, 0xC
    DESC 0x44F9355B, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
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
    dw x8, x9
    dw x12, x13
    dw x18, x19
    dw x20, x21
    dw x22, x23
    dw x26, x27
    dw x33, x34
    dw x35, x36
    dw x41, x42
    dw x44, x45
    dw x47, x48
    dw x49, x50
    dw x55, x56
    dw x60, x61
    dw x67, x68
    dw x78, x79
    dw x82, x83
    dw x87, x88
    dw x89, x90
    dw x93, x94
    dw x98, x99
    dw x100, x101
    dw x104, x105
    dw x107, x108
    dw x112, x113
    dw x116, x117
    dw x119, x120
    dw x122, x123
    dw x128, x129
    dw x132, x133
    dw x135, x136
    dw x137, x138
    dw x141, x142
    dw x143, x144
    dw x153, x154
    dw x159, x160
    dw x163, x164
    dw x165, x166
    dw x167, x168
    dw x172, x173
    dw x176, x177
    dw x178, x179
ktab:
    times 35 db 0
    dw 0x81B1
    times 4058 db 0
    dw x1
    times 1 db 0
    dw 0x5AAE
    dw 0x5AAA
    times 2 db 0
    dw 0x5AB9
    dw 0x37B
    dw 0x37F
    dw 0xE000
    dw 0xE008
    times 2 db 0
    dw 0x578C
    times 2 db 0
    dd 0
    dw b13
    dw b14
    dw 0xB000
    dw 0x37E
    dw 0x37F
    times 3 db 0
    dw 0x9F88
    dw 0xC800
    times 2 db 0
    dw b23
    dw 7
    dw b26
    dw 0xA000
    dw b27
    dd 0x9023
    times 3 db 0
    dw 0x9060
    dw 0xC800
    dd 0x1FFC
    times 2 db 0
    dw b34
    dw 0xA000
    times 3 db 0
    dw 0x911C
    dd 0x9124
    dw 0xFFFF
    dw x65
    dw 0xD022
    dw 0xD022
    dw x71
    dw 0xC008
    times 3 db 0
    dw x74
    dw 0x9000
    dw b40
    dw x84
    dw 0x8000
    dw 0x37F
    dw 0xA5CE
    times 1 db 0
    dw 0xEE06
    dw b47
    dw 0xFFFF
    dw x96
    dw 0xBFFF
    dw b49
    dw 0xA000
    dd 0x5D59
    dd 0xA018
    dw 0x35F
    dw 0x37F
    times 1 db 0
    dw 0x37B
    dw 0x37F
    dw b52
    dw 0x9000
    dw 0xBFFF
    dw 0x600C
    times 1 db 0
    dw 0x400D
    dw 0xD000
    times 1 db 0
    dw 0xB004
    dd 0x8008
    dw 0xC000
    times 1 db 0
    dw 0xFFFE
    times 1 db 0
    dw 0
    times 2 db 0
    dw 0x8000
    dw b60
    dw 0x2
    dw 0x37E
    dw 0x37F
    dw b62
    dw 0xB000
    dw b63
    dw 0x8000
    dd 0xDFFC
    times 3 db 0
    dw 0xE000
    dd 0x457D2FFE
    dw b70
    dw 0x100C
    times 2 db 0
    dw 0x77F0
    dw 0xC400
    dw 0x8FFE
    dw 0xD000
    dd 0x3008
    dd 0x3014
    dw 0x80
    dw 0x402E
    times 2 db 0
    dw 0
    dw 0xFFFF
    times 1 db 0
    dw 0x9FFD
    dd 33
    dd 0x9002
    dw 0xC800
    times 2 db 0
    dd 0x7CF1
    dw 0xC031
    dw b91
    times 1 db 0
    dw 0x37E
    dw 0x37F
    dd 0xCFFD
    times 1 db 0
    dd 0x2008
    dw 0x9000
    dw 0x7FF8
    dw 0x66AE
    dw 0xC42C
    dd 0x2D42
    dw 0x2FED
    times 3 db 0
    dw b100
    dw 0x8000
    times 3 db 0
    dw b102
    dw 0x6383
    dw 0xD4DA
    dw b103
    dw 0x9000
    dw b104
    dd 16
    dw 0x8CED
    dw 0xF000
    dw 0x8000
    dw 0xBFFF
    dw 0xC004
    dw 0xE000
    dw 0xE930
    times 2 db 0
    dw x189
    dw 0xC001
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
    mov dword [NGDT + 0xEC], 257024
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
    mov ecx, 74
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, KPHY
    mov ecx, 1109
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x6DA0D024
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
    mov dword [TSSA + 0x60], 0
    mov dword [TSSA + 0x64], 0x00680000
    mov dword [TSSA + 0x28], 0x7A33A240
    mov dword [TSSA + 0x2C], 0x9BE3685D
    mov dword [TSSA + 0x30], 0x583C9B2E
    mov dword [TSSA + 0x34], 0xBBDFA692
    mov dword [TSSA + 0x3C], 0x66C918B3
    mov dword [TSSA + 0x40], 0xA1B8999C
    mov dword [TSSA + 0x44], 0xCA719562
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
    mov dword [TSSC + 0x60], 0x80
    mov dword [TSSC + 0x64], 0x00680000
    mov dword [TSSC + 0x28], 0x490E0C4D
    mov dword [TSSC + 0x2C], 0xF314BE06
    mov dword [TSSC + 0x30], 0x846938F3
    mov dword [TSSC + 0x34], 0xBB34294
    mov dword [TSSC + 0x3C], 0xA5557DF1
    mov dword [TSSC + 0x40], 0xE2356AC1
    mov dword [TSSC + 0x44], 0x69D31537
    mov eax, cr3
    mov [TSSB + 0x1C], eax
    mov dword [TSSB + 0x60], 0x80
    mov edi, 0x80
x197:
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
    jb x197
    mov edi, 0xC0
x198:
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
    jb x198
    mov edi, 0xE0
x199:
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
    jb x199
    mov edi, 0xF0
x200:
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
    jb x200
    mov edi, 0x27
x201:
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
    jb x201
    mov edi, 0xF8
x202:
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
    jb x202
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xC800
    push dword 0xEFFF
    push dword 0xC000
    push dword 0xD387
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
