; p2i_rpg15: random virtual-8086 code whose pages keep vanishing, with task switches, 15 of 21: every block's registers, flags and memory. The words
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 113, 110 blocks, at most 16 pages there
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
NFT   equ 103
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
    xadd [ds:dword 0xF8307], ebp
    rol eax, 27
    xadd [ds:dword 0xF8388], ecx
    xor edx, [ds:dword 0xF8350]
    push dword [ds:dword 0xF83A0]
    add esi, [esp]
    pop dword [ds:dword 0xF83A0]
    add edi, [ds:dword 0xCF57E]
    add ebx, [ds:dword 0xCC97A]
    int 58
    iretd
    xor ecx, [ds:dword 0xF827C]
    xor ebp, [ds:dword 0xF80D8]
    bswap edi
    push dword [ds:dword 0xF8254]
    add edx, [esp]
    pop dword [ds:dword 0xF8254]
    lea ebx, [ebx+ebp*2+1164]
    movzx edx, word [ds:dword 0xF8059]
    not edx
    int 58
    iretd
    xadd [ds:dword 0xF80C1], esi
    rol esi, 18
    push ebp
    pop ecx
    xor edx, [ds:dword 0xF8052]
    push esi
    pop edi
    xadd [ds:dword 0xF82BC], edx
    bswap edi
    bswap esi
    int 58
    iretd
    lea ecx, [ecx+ebp*2+1773]
    bswap ecx
    add esi, [ds:dword 0xF810F]
    add ebx, [ds:dword 0xCAD67]
    fild dword [ds:dword 0xF817D]
    fistp dword [ds:dword 0xF8260]
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    add edi, [ds:dword 0xD409D]
    bswap edi
    lea ebx, [ebx+edi*2+3867]
    add [ds:dword 0xF8104], ecx
    int 58
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    push dword tka + 0x20000
    ret
tkb:
    add edx, [ds:dword 0xF808C]
    add edx, [ds:dword 0xC0540]
    lea esi, [esi+edi*2+1916]
    xadd [ds:dword 0xF82FD], edi
    xor edi, [ds:dword 0xF80CE]
    add [ds:dword 0xF81C4], eax
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x5137413C
    bswap esi
    add edx, [ds:dword 0xF817E]
    add [ds:dword 0xF8010], ebp
    add [ds:dword 0xF8233], esi
    movzx edi, word [ds:dword 0xF8023]
    not edi
    xadd [ds:dword 0xF8284], edx
    push ebp
    pop edx
    push eax
    pop ecx
    int 58
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 600) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jmp dword 0x73:0x5137413C
    push ecx
    pop ebp
    add ebp, [ds:dword 0xF818B]
    sub esi, [ds:dword 0xF81C1]
    lea esi, [esi+ebx*2+1003]
    imul ebx, [ds:dword 0xF82D7]
    fild dword [ds:dword 0xF82D7]
    fistp dword [ds:dword 0xF8123]
    int 58
    jmp dword 0x73:0x5137413C
    imul eax, [ds:dword 0xF8082]
    movzx edi, word [ds:dword 0xF8359]
    not edi
    xadd [ds:dword 0xF8051], ecx
    rol edi, 27
    xor eax, [ds:dword 0xF81CC]
    push ecx
    pop eax
    int 58
    jmp dword 0x73:0x5137413C
    xor edx, [ds:dword 0xF83CD]
    add edi, [ds:dword 0xC6467]
    rol esi, 29
    xadd [ds:dword 0xF818A], esi
    xor eax, [ds:dword 0xF8312]
    xor edi, [ds:dword 0xF832E]
    lea edx, [edx+esi*2+3381]
    lea eax, [eax+esi*2+2704]
    int 58
    jmp dword 0x73:0x5137413C
    push dword tkb + 0x10000
    ret
lstart:
BITS 16
b0:
    adc edx, -4096
    mov cx, 20
x1:
    cmp ebp, 49
    adc dword [word 25483], -7
    loopne x1
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, 0x9008
    push word [word 37592]
    fnclex
    fldcw word [fs:word 16384]
    fld1
    fldz
    fdivp st1, st0
    aam
    fstp qword [word 62153]
    fstp st0
    fnclex
    fldcw word [fs:word 40965]
x2:
    inc word [ss:dword 0x20000]
x3:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x4:
    cmpxchg [ds:word 0xFFFF], dx
x5:
    mov bp, 0x5875
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    dec ax
    int 49
    dw 0x8D4
    jmp word 0x9000:b1
    times 22 db 0xCC
    times ((((0x1000 - 45 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 45 - ($ - $$)) & 0xFFF) : 0) nop
b1:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xC643
    mov es, bp
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:bp+31172]
    push word -20
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fild word [ds:bp+7313]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [ds:bp+8]
    or word [es:bp+26714], 0x2000
    bsr si, [es:bp+26714]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xA50B
    sub dx, 2
    int 56
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x6:
    pop word [fs:dword 0x10004]
    times 6 db 0xCC
x7:
    int 49
    dw 0x8D5
    push word 0x3206
    push word 0xA000
    push word b2
    iretw
    times ((((0x1000 - 45 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 45 - ($ - $$)) & 0xFFF) : 0) nop
b2:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x8:
    add dword [dword 59409], 1135116116
    add bl, dl
    loope x8
    aaa
    push ebp
    pop eax
    mov di, 0x52C8
    mov bx, 0x32C8
    mov cx, 17
x9:
    mov ax, [di]
    mov [bx-4], ax
    mov ax, [di+1]
    mov [bx], ax
    mov word [bx+8], 0x55
    add di, 2
    add bx, 4
    dec cx
    jnz strict near x9
    lea esp, [esp-8]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    test bx, -4
    mov sp, 1
x10:
    push word 5
x11:
    mov sp, 0x2FFE
    sar si, 15
    int 49
    dw 0xC5
    mov bx, b3
    jmp bx
    times 8 db 0xCC
b3:
    int 56
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x12:
    call word near [ds:dword 0x1FFFF]
    times 10 db 0xCC
x13:
    lea ecx, [bp+18881]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fcomp qword [di-8216]
    sub eax, [gs:bp+di-22831]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x14:
    pop word [di-12312]
x15:
    mov sp, 0x2FFE
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    imul edx, [ecx+17126]
    int 49
    dw 0x801
    jmp strict near b4 + 0
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b4:
    add edi, 0
    setg dl
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [es:bp-10829], -33
    lea eax, [word 53240]
    int 56
    btc dword [ds:bp+di-21218], 3
    btc cx, 3
    int 49
    dw 0x1
    jmp strict near b5 + 0
    times 7 db 0xCC
b5:
    sub si, -4
    or word [ds:eax*4-162081], 0x40
    bsf dx, [ds:bp+di-21102]
    push word 4809
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    fld qword [gs:bp+di-26941]
    int 49
    dw 0x40
    mov cx, b6
    jmp cx
    times 14 db 0xCC
    times ((((0x1000 - 30 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 30 - ($ - $$)) & 0xFFF) : 0) nop
b6:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x16
    mov word [ds:bp+27790], -91
x16:
    imul ax
    movsx edi, word [gs:di-25941]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xC088
    mov gs, si
x17:
    add ebp, [fs:word 0xFFFF]
x18:
    int 49
    dw 0x801
    jmp strict near b7 + 0
    times 14 db 0xCC
b7:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:bp+si+6464]
    fld1
    fldz
    fdivp st1, st0
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:si-24699]
    push word 0xE001
    pop ss
    mov sp, 0x7FF8
    lea esp, [esp+4]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [ds:bp+si+14905]
    fstp st0
    mov cx, 3
    rcl ah, cl
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x19:
    ltr di
x20:
    inc di
    int 49
    dw 0x8D5
    jmp strict near b8 + 0
    times 6 db 0xCC
b8:
    int 56
    cmp eax, -4
    mov cx, 0xCE79
    mov es, cx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [si+1463]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFE
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x21:
    iretd
x22:
    mov sp, 0x7FFC
    mov [dword 51112], ax
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x23:
    lock dec dword [gs:dword 0x10000]
x24:
    int 49
    dw 0x8D5
    jmp strict near b9 + 0
b9:
    mov si, 0xA436
    mov di, 0x8866
    mov cx, 4
    es rep movsd
    push si
    mov di, [bp+di+12609]
    pop bx
    xor bl, al
    mov edx, [si-28502]
    shr bp, 4
    add ecx, 0
    das
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cmp si, si
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    lfs ebx, [fs:dword 32783]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    ficom dword [bx]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp word 0x8000:b10
b10:
    push word 0xC400
    pop es
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x25:
    db 0x66, 0xE9
    dd 0x13637
x26:
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov es, word [fs:ebx+51]
    mov [gs:word 14207], si
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xD2D0
    mov di, 0x2CFC
    mov cx, [fs:word 28671]
    repne scasw
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [bx+si+16519]
    sar word [gs:esp+10112], 1
    mov [dword 53964], ah
    int 49
    dw 0x8C5
    jmp strict near b11 + 0
b11:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [gs:si+13049], 634958918
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    lea di, [si-2]
    mov ebp, [di+28676]
    push word 0x3252
    popfw
    int 49
    dw 0x8D5
    jmp word far [fs:di+32054]
    times 7 db 0xCC
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
b12:
    mov sp, [fs:dword 20488]
    lea esp, [esp+4]
    mov dx, 0xD2CE
    not cx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    lea si, [dword 53964]
    and [di+20481], dx
    int 54
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    cmc
    int 49
    dw 0x8C5
    jmp strict near b13 + 0
    times 21 db 0xCC
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b13:
    mov dx, [si-4094]
    cmp word [dword 53966], -122
    fild qword [si+12285]
    mov si, 0x8575
    mov di, 0xCB40
    mov cx, 3
    es cmpsb
    inc ecx
    dec dword [word 34174]
    js strict near x27
    mov cx, 0x1
    mov dx, 0
    div cx
    mov ecx, 56
    btc dword [di+26308], ecx
x27:
    mov cx, 9
x28:
    mov [es:word 5899], di
    add esi, 0
    loopne x28
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x29:
    db 0x66, 0xE9
    dd 0x375D0
    times 13 db 0xCC
x30:
    int 49
    dw 0x8D5
b14:
    push word 0x3213
    popfw
    int 54
    fld tword [di+2]
    mov al, [dword 52034]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x31
    cmp [dword 52032], dx
x31:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x2000
    mov di, 0xD013
    mov cx, 4
    es repe cmpsd
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    adc bl, dl
    adc ax, [gs:word 62356]
    int 49
    dw 0x8D5
    jmp word far [fs:word 20490]
    times 4 db 0xCC
b15:
    or di, [word 4815]
    mov word [word 33486], 27181
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov [word 29394], ah
    into
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    push bp
    call word [fs:dword 28687]
    jmp strict near x33
x32:
    ret 4
x33:
    mov [gs:word 26497], dx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [fs:word 12305]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    shld bp, ax, 4
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [word 29468]
    int 49
    dw 0xC5
    jmp strict near b16 + 0
    times 12 db 0xCC
b16:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [fs:word 20499]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    xor bx, [gs:bp-21333]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    add edx, 4096
    cmp word [ds:bp+26617], 22616
    int 49
    dw 0x8D5
    jmp strict near b17 + 0
b17:
    mov ax, x34
    call ax
    jmp strict near x35
x34:
    mov si, 0x92D2
    ret
x35:
    call word 0x9000:x36
    jmp strict near x37
x36:
    mov si, 0xC729
    retf
x37:
    mov dword [ds:bp+si+24783], 49
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [word 60118]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x38:
    and word [es:dword 0x10001], 3
x39:
    les eax, [fs:dword 28693]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    add ebx, 4096
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:si-30478]
    mov cx, 1
x40:
    xadd [gs:bp+15398], di
    mov [ds:bp+64], dh
    mov si, [ds:eax-49156]
    loopne x40
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
x41:
    lgdt [ds:bp+16]
    times 14 db 0xCC
x42:
    int 49
    dw 0x8D5
    jmp word 0x8000:b18
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
b18:
    cmp di, di
    mov cx, 0xE000
    mov ss, cx
    mov esp, 0x91EE
    pushad
    mov edi, 3859672647
    popad
    shr word [gs:bp+23722], 1
    mov bx, 0xE04
    xlatb
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    lds bp, [fs:bp-31417]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    add cx, -4096
    mov [ds:bp+4], dx
    rcl word [gs:bp+13490], 1
    int 49
    dw 0x8D5
    push word b19
    ret
b19:
    fucom st1
    fnstsw ax
    and ax, 0xFDFF
    mov cx, 200
x43:
    bound cx, [fs:bp+27983]
x44:
    fild dword [ds:bp]
    fxtract
    fstp qword [ds:bp-9817]
    fstp dword [ds:bp-22066]
    int 56
x45:
    and word [gs:dword 0x80000000], 3
    times 9 db 0xCC
x46:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fld tword [gs:bx+4841]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x3212
    popfd
    int 49
    dw 0x8D5
    push word 0xB000
    push word b20
    retf
b20:
    cli
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    test bx, di
    sti
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    adc [ds:bp+6606], cx
    mov [ds:bp-30289], esi
    push dx
    pop cx
    mov word [ds:bp-13908], -28
    mov sp, 3
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x47:
    push dword [bx-2854]
x48:
    mov sp, 0x91EE
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    int 49
    dw 0x8D5
    push word b21
    ret
b21:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x2D1
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    jc strict near x49
    rcr word [gs:bx+27003], 1
x49:
    fld st1
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    push ax
    call word 0xA000:x50
    jmp strict near x51
x50:
    dec word [word 3588]
    mov bp, [fs:dword 4133]
    int 56
x52:
    out 0x41, ax
x53:
    movzx ebx, word [bx-4]
    retf 4
x51:
    ficom word [ds:bp-28704]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    jmp word 0x8000:b22
    times ((((0x1000 - 24 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 24 - ($ - $$)) & 0xFFF) : 0) nop
b22:
    mov cx, [ds:bp+12248]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x16E8
    mov ebp, [gs:bp+6884]
    mov di, 0xC171
    mov ds, di
    int 56
    mov sp, 1
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x54:
    push si
x55:
    mov sp, 0x91EE
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    int 49
    dw 0x8D5
    push word 0x9000
    push word b23
    retf
    times ((((0x1000 - 29 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 29 - ($ - $$)) & 0xFFF) : 0) nop
b23:
    inc byte [dword 6384]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xFF
    mov ecx, [bx+di+16015]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx+19120], cx
    xchg si, ax
    push word 0xE001
    pop ss
    mov sp, 0x9FEE
    push dword [gs:bx+di+17677]
    mov [bx+10227], cx
    smsw word [bx-30737]
    int 49
    dw 0x8D5
    jmp word 0xA000:b24
    times 13 db 0xCC
b24:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 53
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [fs:word 28712]
    jc strict near x56
    mov word [bx+24704], 11
x56:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    jnc strict near x57
    dec bx
    mov [bx+24699], bl
x57:
    dec word [word 24957]
    mov word [di-30862], 40
    test byte [di+16], 82
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x58:
    call strict near $ + 40
x59:
    mov sp, 0x9FEA
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    movzx esi, word [word 24957]
    int 56
    int 49
    dw 0x8C5
    jmp strict near b25 + 0
    times 21 db 0xCC
b25:
    lds ebx, [fs:edi+3761]
    fucom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    cli
    smsw word [bx+124]
    sti
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    cdq
    or [ds:ebx*2+47863], al
    push si
    pop bx
    int 56
    mov dx, [gs:di-25934]
    int 49
    dw 0x8C5
    jmp strict near b26 + 0
    times 3 db 0xCC
b26:
    cdq
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fsubr qword [gs:di-16939]
    xadd [es:di+9027], ax
    mov si, [gs:di+6036]
    mov bx, 0x6CCF
    mov si, 0xFCCC
    mov cx, 5
x60:
    inc dword [si]
    mov dword [si], 0x55
    add bx, 12
    add si, 16
    dec cx
    jnz strict near x60
    push word 112
    push word [gs:edi+9729]
    int 49
    dw 0x8D4
    push word 0x3286
    push word 0x9000
    push word b27
    iretw
    times 22 db 0xCC
b27:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    xor si, [bx+di+11926]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x61:
    bsf ax, [gs:dword 0x10000]
x62:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    test ebx, edx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [gs:edi-23036]
    int 49
    dw 0x8D5
    mov bx, b28
    jmp bx
    times 20 db 0xCC
b28:
    mov ax, [di-17583]
    mov eax, [di+25411]
    pushaw
    popaw
    shr word [gs:di+17925], 1
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edi], si
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x63:
    bsf si, [fs:word 0xFFFF]
x64:
    int 56
x65:
    fild word [ds:word 0xFFFF]
x66:
    int 49
    dw 0x8C5
    push word 0x3A06
    push word 0xA000
    push word b29
    iretw
b29:
    sbb bx, cx
    jc strict near x67
    xadd [di], dx
    lea ax, [word 24957]
x67:
    btc ax, 5
    xor di, bx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x68:
    imul si, [fs:word 0xFFFF]
x69:
    int 49
    dw 0x8C5
    push word 0x32D7
    push word 0x9000
    push word b30
    iretw
    times 9 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b30:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x7F
    mov sp, 1
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x70:
    call strict near $ + 40
    times 8 db 0xCC
x71:
    mov sp, 0x9FE6
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    lgs edi, [fs:ebp+28598]
    db 0x66
    enter 0, 0
    mov [es:bp+4156], edi
    db 0x66
    leave
    mov ah, [es:di+9026]
    adc [di-1], esi
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0xC010
    xor byte [di+64], 43
    int 53
    mov ecx, [dword 48665]
    int 49
    dw 0x8C5
b31:
    cmp bp, di
    lahf
    int3
    mov ebx, [di]
    mov dword [ds:bp+1], 0x3
    xor edx, edx
    div dword [es:bp+di-27025]
    int 49
    dw 0x0
    jmp strict near b32 + 0
    times 19 db 0xCC
b32:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    imul eax, [ds:bp-29619]
    push dx
    push ax
    call word 0x9000:x72
    jmp strict near x73
x72:
    cbw
    add cl, [ds:bp-29605]
    and cl, [word 56527]
    xor bx, cx
    retf 4
x73:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [di+29613], 77
x74:
    imul cx, [es:dword 0x15D54]
x75:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:bp+di-23830]
    int 49
    dw 0x8C5
    push word 0x3AC6
    push word 0xB000
    push word b33
    iretw
b33:
    db 0x66
    enter 8, 0
    mov [word 36053], edx
    db 0x66
    leave
    call word far [fs:bp+12227]
    jmp strict near x77
x76:
    btr dword [di+12], 12
    mov ax, [es:bp+8077]
    retf
x77:
    add cx, 2
    int 56
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x78:
    mov ax, [es:dword 0x1A98D]
    times 5 db 0xCC
x79:
    push word [di+32113]
    mov byte [word 60623], 29
    int 49
    dw 0x8D5
b34:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x80
    add esi, [ds:bp+di+13581]
x80:
    mov ebp, [gs:ebp+ebp*2+9667]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x81:
    db 0x66, 0xE9
    dd 0x2AA39
x82:
    sbb word [es:di-15552], 63
    mov si, 0x2FF8
    mov sp, si
    push esp
    pop ecx
    lgs cx, [fs:di-7308]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jp strict near x83
    mov cx, 0x73B7
    mov dx, 0
    div cx
    add dx, [di+2459]
x83:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x84:
    db 0x66, 0xE9
    dd 0x3475B
    times 3 db 0xCC
x85:
    mov cx, 20
x86:
    mov [di+28662], ch
    loop x86
    mov cx, 5
x87:
    sub [si+4], bh
    adc bx, bp
    loopne x87
    mov [word 56527], dx
    int 49
    dw 0x8D5
    push word 0x8000
    push word b35
    retf
    times 13 db 0xCC
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b35:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [fs:word 20554]
    jmp strict near x89
x88:
    aad
    int 56
x90:
    db 0x66, 0xE9
    dd 0x155F8
    times 2 db 0xCC
x91:
    mov esi, [dword 62380]
    retf
x89:
    mov ah, [dword 7375]
    cmpxchg [es:word 39092], esi
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 6
    shr eax, cl
    xor di, cx
    xor word [word 19666], -23
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x92:
    imul bx, [gs:dword 0xFFFFFFF0]
x93:
    sub bx, cx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x94:
    db 0x66, 0xE9
    dd 0x2D624
x95:
    int 49
    dw 0x8D5
    js strict near b36 + 0
    jns strict near b36 + 0
    times 20 db 0xCC
b36:
    mov dx, [word 27864]
    fld dword [dword 31952]
    or eax, 16384
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    jp strict near x96
    mov cx, [fs:word 20558]
x96:
    call strict near x97
    jmp strict near x98
x97:
    mov ax, [fs:esp+93]
    ret
x98:
    mov dx, 0x3CCF
    mov si, 0xDCCC
    mov di, 0x600E
    mov cx, 0
    std
    rep stosd
    cld
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x99:
    db 0x66, 0xE9
    dd 0x1F140
x100:
    dec word [dword 27508]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dl, [si+1]
    fninit
    int 49
    dw 0x8D5
    jmp word 0xB000:b37
b37:
    push word 17
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ebp, word [di+64]
    or word [word 56524], 0x400
    bsr si, [si]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    lea ax, [di+19658]
    push di
    call strict near x101
    jmp strict near x102
x101:
    cdq
    ret 2
x102:
    int3
    int 49
    dw 0x40
    jmp word 0x8000:b38
b38:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, 0
    ja strict near x103
    and si, 94
x103:
    fldpi
    pushaw
    popaw
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:di+4167]
    jmp strict near x105
x104:
    cmp word [gs:dword 33610], 14574
    ret
x105:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:di-4023]
    jmp strict near x107
x106:
    mov cl, 6
    rcr dx, cl
    pop bx
    jmp bx
x107:
    int 49
    dw 0xD5
    push word 0x3AD6
    push word 0xA000
    push word b39
    iretw
b39:
    mov si, 0xFCD3
    mov di, 0x9FEC
    mov cx, 8
    rep lodsd
    mov [si-28707], di
    push esp
    pop esi
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dx, [di-28538]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x2FF6
    mov si, 0xECF8
    mov di, 0xD
    mov cx, [fs:esi-40095]
    gs rep movsb
    call strict near x108
    jmp strict near x109
x108:
    mov cx, [bx+si-12278]
    int 56
x110:
    lock dec word [es:dword 0x10000]
x111:
    ret
x109:
    int 49
    dw 0x8D5
    jmp word 0x9000:b40
    times 2 db 0xCC
b40:
    mov word [bx+di-12278], -5
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    db 0xD4, 0x8
    mov bp, [fs:esi-40095]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x112:
    str word [word 12280]
x113:
    shl ebp, 1
    enter 0, 0
    leave
    int 49
    dw 0x8C5
    jmp word [fs:bx+106]
b41:
    sbb ecx, edx
    mov [bx+si+12822], di
    mov ax, x114
    call ax
    jmp strict near x115
x114:
    mov cx, [fs:bx+108]
    mov edi, [fs:bx-8082]
    db 0x66
    enter 8, 0
    db 0x66
    leave
    ror word [esi+1], 3
    ret
x115:
    fldpi
    fcos
    fstp st0
    cmp bp, cx
    pushfw
    popfw
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x116:
    db 0x66, 0xE9
    dd 0x15192
x117:
    int 49
    dw 0x8D5
    push word b42
    ret
b42:
    mov ss, word [fs:di-32014]
    mov esp, 0x8003
    push cx
    mov ax, [gs:si+4887]
    pop dx
    mov sp, 1
x118:
    call strict near $ + 40
    times 9 db 0xCC
x119:
    mov sp, 0x8003
    call word [fs:bx-8071]
    jmp strict near x121
x120:
    mov ebx, [edi-37034]
    imul ebp, [ss:si-15254]
    ret
x121:
    mov byte [esp-20483], 23
    les di, [fs:si+17271]
    int 49
    dw 0x801
    jmp word [fs:word 4213]
    times 6 db 0xCC
b43:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x122:
    db 0x66, 0xE9
    dd 0x29673
x123:
    mov di, [fs:si-31875]
    lea bx, [si+11000]
    mov bx, 0x6F4A
    xlatb
    mov dx, [es:bx+si+26284]
    mov bx, 0xBED6
    mov es, bx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x124:
    db 0x66, 0xE9
    dd 0x38067
x125:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    not byte [esi+edi*8-75382]
    mov eax, ebp
    shl dword [bx+di+16681], 16
    int 49
    dw 0xC5
    jmp word 0xB000:b44
    times 15 db 0xCC
b44:
    fstp qword [es:bx-27700]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [edi+41445], di
    mov ss, word [fs:di-1911]
    mov esp, 0xAFFE
    push bx
    mov cx, [ss:di-26612]
    movzx edx, cx
    pushad
    mov ecx, 128
    popad
    int 49
    dw 0x8D5
    jmp word 0x9000:b45
    times 22 db 0xCC
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
b45:
    mov cx, 0x8CCF
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    and al, [bx+si-28416]
    lea esi, [bx+si+16698]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:bx+si-15197]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x126:
    cmpxchg [ss:dword 0xFFFFFFF0], cl
x127:
    int 49
    dw 0x8C5
    jmp strict near b46 + 0
    times 21 db 0xCC
b46:
    fld qword [bx+si+24346]
    and bx, 4
    mov ebp, 0xAFFC
    enter 8, 3
    leave
    fld qword [ds:bp+132]
    fld tword [esi-3811]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cmc
    int 49
    dw 0x8C5
    jmp word [fs:bx+12417]
    times 22 db 0xCC
b47:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [word 12611]
    movzx edi, word [gs:bx-8181]
    mov bl, [word 65488]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    imul bx, [si-3806]
    adc ah, [ds:bp+si+20484]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ds:bp+si+16673], -120
    int 49
    dw 0x8D5
    jmp strict near b48 + 0
    times 18 db 0xCC
b48:
x128:
    lmsw si
x129:
    rol ax, 1
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x8CD3
    mov di, 0x4BDB
    mov cx, 4
    rep movsd
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    and bx, [es:ebp-15706]
    call word far [fs:bp+di+5282]
    jmp strict near x131
x130:
x132:
    in ax, dx
x133:
    add bx, [dword 45052]
    retf
x131:
    mov cl, 1
    sar byte [ds:bp+si+29471], cl
    int 49
    dw 0x8C5
    jmp strict near b49 + 0
    times 12 db 0xCC
b49:
    mov dx, [ds:bp-25614]
    mov sp, 3
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x134:
    push dword 5
    times 13 db 0xCC
x135:
    mov sp, 0xAFFC
    push esi
    mov ebp, [bp+si+29465]
    pop ecx
    not dx
    ficom dword [gs:esi-11474]
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ds:bp+si+29471], -18
    int 49
    dw 0x8C5
    jc strict near b50 + 0
    jnc strict near b50 + 0
b50:
    mov [ds:bp+di-19311], esi
    mov [ds:bp+di+29473], dx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    or dword [si-16403], 1220278441
    fld qword [ds:bp+di+29601]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jg short x136
    lea si, [bp+di-11262]
x136:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x137:
    db 0x66, 0xE9
    dd 0x1313D
x138:
    and cx, [es:ebp-19015]
    int 49
    dw 0x8C5
    jmp strict near b51 + 0
    times 11 db 0xCC
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b51:
    int 54
    fsub dword [ds:bp+di-19431]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [di], ch
    int 56
x139:
    db 0x66, 0xE9
    dd 0x34783
x140:
    mov di, 0xCDFC
    mov es, di
    mov bx, 0x39B6
    xlatb
    jo strict near x141
    and dh, [es:ebp*2-10630]
x141:
    int 49
    dw 0x8C5
    jmp strict near b52 + 0
b52:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x142:
    db 0x66, 0xE9
    dd 0x48010
    times 19 db 0xCC
x143:
    mov eax, 32767
x144:
    bound eax, [fs:bp+di-19026]
    times 17 db 0xCC
x145:
    jnp strict near x146
    mov si, [fs:bx+di+26851]
    bt esi, 8
x146:
    fld qword [gs:bx-10662]
    mov [bx+di-28962], di
    int 49
    dw 0x1
b53:
    lea cx, [bp+di+29465]
    pushaw
    popaw
    fnstcw word [ds:bp-4113]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    dec byte [eax+19665]
    enter 4, 0
    leave
    int 49
    dw 0x8D5
    push word 0x8000
    push word b54
    retf
    times 21 db 0xCC
b54:
    xor si, [es:bx+5853]
    inc bx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [gs:bp+di-15056], 87
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ebx, word [ds:bp+di-1567]
    mov sp, 1
x147:
    call strict near $ + 40
x148:
    mov sp, 0xAFFC
    mov word [word 36079], -118
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x149:
    db 0x66, 0xE9
    dd 0x34536
x150:
    int 49
    dw 0x8D5
    push word b55
    ret
    times 20 db 0xCC
b55:
    mov cx, 7
    rcr al, cl
    and di, [es:ebp-36003]
    mov ds, word [fs:bp-7241]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 70
    sahf
    mov bp, 0x7FFF
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [ds:bp-1], 12
    mov ax, 0xC7FF
    mov gs, ax
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x151:
    db 0x66, 0xE9
    dd 0x375E8
x152:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:ebp*4-122860], al
    mov cx, 0xFFFF
    mov dx, 0
    div cx
    mov ebp, 0x103E
    int 49
    dw 0x0
b56:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    cmp ebp, -5
    das
    push cx
    push bp
    mov ax, x153
    call ax
    jmp strict near x154
x153:
    int 56
    ret 4
x154:
    fmul dword [ds:bp+18354]
    inc word [ds:bp+8]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0xFFFC
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    fnstcw word [ds:bp]
    int 49
    dw 0x8D5
    jmp word [fs:word 12446]
b57:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x155:
    mov esi, [gs:dword 0x1FFFF]
    times 4 db 0xCC
x156:
    int3
    push di
    call word far [fs:bp+8290]
    jmp strict near x158
x157:
    mov bx, [fs:bp+24678]
    adc [bx+32248], di
    mov ebp, [fs:word 20646]
    retf 2
x158:
    xor [gs:bp+20502], cx
    mov bx, 0x1
    int 49
    dw 0x8C5
b58:
    push edx
    int 56
x159:
    add dl, [gs:dword 0x80000000]
x160:
    int 56
x161:
    db 0x66, 0xE9
    dd 0x39996
x162:
    cli
    sti
    int 49
    dw 0x8C5
    jmp word 0xB000:b59
b59:
    sbb [bx+16379], edx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
x163:
    mov dr7, ecx
x164:
    lss sp, [fs:eax*4-233285]
    push dword [gs:bx+12299]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    jz strict near x165
    xchg bx, di
x165:
    int 49
    dw 0x8D5
    push word 0x3A47
    push word 0x9000
    push word b60
    iretw
b60:
    mov word [gs:bp-20458], -37
    mov si, 0x5245
    mov di, 0x803C
    mov cx, 4
    gs repe cmpsd
    mov cx, 20
x166:
    add si, [word 4094]
    sbb si, [dword 38896]
    loop x166
    fbstp  [word 16384]
    mov ebp, 0x811C
    db 0x66
    enter 8, 1
    add dx, [ds:bp+1]
    db 0x66
    leave
    mov si, 0xB001
    mov di, 0x8040
    mov cx, [fs:word 20655]
    rep movsw
    mov sp, 1
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x167:
    call strict near $ + 40
x168:
    mov sp, 0x80FC
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push word [ds:ebp*8-236924]
    inc word [di+12289]
    lfs si, [fs:eax-44875]
    mov edx, [es:bp+32545]
    mov cx, 5
x169:
    mov eax, [gs:si-18664]
    mov eax, [si+18445]
    loop x169
    int 49
    dw 0x0
    jmp word 0xB000:b61
    times 3 db 0xCC
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b61:
    push si
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x170:
    db 0x66, 0xE9
    dd 0x48BFA
x171:
x172:
    int 0xE
x173:
    mov eax, 3185
    btr dword [es:si-18355], eax
    mov ax, x174
    call ax
    jmp strict near x175
x174:
    xor si, [si+64]
    ror word [gs:word 45073], 13
    ret
x175:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0xC5
    jmp word [fs:dword 20696]
    times 17 db 0xCC
b62:
    call word 0xA000:x176
    jmp strict near x177
x176:
    cmp dx, ax
    aas
    movsx ecx, byte [word 28672]
    mov [word 20484], dx
    retf
x177:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0xFFFFFFFE
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    mov ax, [ss:word 33014]
    call word 0xA000:x178
    jmp strict near x179
x178:
    int 56
x180:
    db 0x66, 0xE9
    dd 0x1BD3C
    times 6 db 0xCC
x181:
    mov edi, [fs:word 4315]
    mov di, [fs:di-26385]
    dec word [edi-128]
    retf
x179:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x182:
    fldcw word [gs:dword 0x10004]
x183:
    int 56
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x184:
    db 0x66, 0xE9
    dd 0x15A7A
x185:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [di+16453]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [di+2], 548949717
    int 49
    dw 0x8D5
    push word b63
    ret
b63:
    int 56
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x186:
    db 0x66, 0xE9
    dd 0x2A37B
x187:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    sub bx, bp
    cmc
    mov bp, 0xD96C
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    or cx, -90
    int 49
    dw 0x8C5
    jmp strict near b64 + 0
    times 14 db 0xCC
b64:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    sbb bp, 4096
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ebx, word [di+14096]
    sidt [di]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    rcr di, 4
    lea ecx, [word 45056]
    mov sp, 1
x188:
    push dword 5
x189:
    mov sp, 0x80F6
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    cmp si, 1
    sti
    pushfd
    popfd
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [word 55234]
    int 49
    dw 0x8D5
    jmp strict near b65 + 0
    times 14 db 0xCC
b65:
    mov ds, word [fs:ecx-24351]
    fbld tword [es:word 28716]
    fstp st0
    int 56
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x190
    jmp strict near x191
x190:
    int 56
x192:
    add [es:word 0xFFFE], esi
x193:
    ret
x191:
    call word 0xA000:x194
    jmp strict near x195
x194:
    or ax, 0x10
    bsr cx, ax
    retf
x195:
    int 49
    dw 0x40
    jmp word 0xA000:b66
b66:
    mov bx, 0xD000
    mov ss, bx
    mov sp, 0x4001
    pushaw
    popaw
    ftst
    fnstsw ax
    and ax, 0xFDFF
    mov bp, 0xB038
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    movsx ebx, word [bp+3]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [gs:dword 8816], -63
    push esp
    pop eax
    int 56
x196:
    db 0x66, 0xE9
    dd 0x213E4
    times 8 db 0xCC
x197:
    int 49
    dw 0x8C5
    jmp word [fs:eax+4323]
    times 3 db 0xCC
b67:
    mov edx, [fs:bp-16210]
    mov ax, 2609
    bts word [es:eax+50759], ax
    dec edi
    add di, -76
    jecxz x198
    or byte [gs:bp+24536], 30
x198:
x199:
    lgdt [es:bp+8320]
x200:
    fcom qword [bp]
    fnstsw ax
    and ax, 0xFDFF
    mov cx, 200
x201:
    bound cx, [fs:bp+24754]
x202:
    mov bp, [es:edx-11525]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    movsx edi, word [ss:word 1103]
    int 49
    dw 0x8C5
    jmp word far [fs:word 4334]
    times 3 db 0xCC
b68:
    fild dword [es:word 60]
    fxtract
    fstp qword [gs:word 53266]
    fstp dword [es:word 61536]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3A03
    popfw
    adc [es:word 62], bx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov cx, 0
x203:
    div cx
    times 17 db 0xCC
x204:
    add edx, 0
    lahf
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    xor ah, al
    int 49
    dw 0x8C5
    jmp strict near b69 + 0
    times 1 db 0xCC
b69:
    xor edx, [gs:word 8200]
    push word [es:word 32833]
    pop word [gs:esp-16369]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cbw
    mov bp, [word 11576]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x7D44
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push word [ss:bx-15684]
    pop word [ss:word 40962]
    int 49
    dw 0x8C5
    mov bp, b70
    jmp bp
    times 3 db 0xCC
b70:
    jns strict near x205
    cmp ah, [gs:bx+716]
    mov cx, [fs:esp+4337]
    add bx, [es:bx+17144]
x205:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [gs:word 47104]
    push ebp
    mov dx, [dword 13616]
    jnc strict near x206
    add cx, -4096
    mov si, [fs:word 4340]
    mov bx, 0x1962
    xlatb
x206:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fisub word [es:word 24640]
    sub bx, [word 3393]
    cli
    mov bx, 0x3B0
    xlatb
    sti
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    fdiv st0, st1
    db 0x66
    enter 4, 0
    mov [bx+3], ebx
    db 0x66
    leave
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [word 944]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    cmc
    int 49
    dw 0x8D5
    jmp strict near b71 + 0
    times 23 db 0xCC
b71:
    movsx eax, word [gs:bx-7034]
    mov cx, 0
x207:
    div cx
x208:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    pop di
    push esp
    pop edi
    movsx edi, word [bx+15561]
    fild word [bx+124]
    int 49
    dw 0x0
    jmp strict near b72 + 0
    times 22 db 0xCC
b72:
    mov bp, [bx]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    imul word [esp+11503]
    or ax, [es:bx-25448]
    mov di, 0xF000
    mov fs, di
    mov cx, 0x3B0
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x209:
    db 0x66, 0xE9
    dd 0x403A6
x210:
    mov ebx, 0xC010
    xchg esp, ebx
    push esp
    pop ebx
    mov si, 0x2D3C
    mov di, 0xB03C
    mov cx, 9
    rep movsd
    mov ax, 0x1D41
    mov bp, [ss:ebx+ebx*4-188464]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    mov esi, [bx+27992]
    int 49
    dw 0x8C5
    jmp strict near b73 + 0
    times 1 db 0xCC
b73:
    add edx, 4
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    lea eax, [bx-24579]
    mov si, 0x1D3F
    mov di, 0xF040
    mov cx, [fs:eax-12084]
    movsb
    push dword 61
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    rcl word [gs:bx-32764], 7
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x211:
    db 0x66, 0xE9
    dd 0x1B8F2
    times 15 db 0xCC
x212:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:eax-20475], ax
    int 49
    dw 0xD5
    jc strict near b74 + 0
    jnc strict near b74 + 0
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b74:
    mov bx, 0xB040
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    popad
    ja strict near x213
    mov [bx+27920], ebx
x213:
    mov byte [eax-17098], 27
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ss:bx+si-10705], dh
    or word [eax+ebx*8-378059], 0x8
    bsr ax, [di+11521]
    cmp ax, si
    jge strict near x214
x215:
    int 0x37
    times 5 db 0xCC
x216:
    int 56
x217:
    db 0x66, 0xE9
    dd 0x49BC8
x218:
x214:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    rol dx, 5
    sbb [gs:ebx-19495], ch
    mov [gs:ebx*8-352744], ah
    adc ax, [es:bx-4098]
    int 49
    dw 0x8D5
    jmp word far [fs:bx+si+17244]
b75:
    test bx, 1
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    jnp strict near x219
    mov [ebx-37631], al
    rcr edx, 14
    bts eax, 9
x219:
    bts word [ss:bx+si-19841], 5
    mov ecx, [bx+27968]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    xor ebx, [gs:bx+26560]
    lfs dx, [fs:di-32609]
    rcl dword [gs:di-8249], 1
    int 49
    dw 0x8C5
    js strict near b76 + 0
    jns strict near b76 + 0
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
b76:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x220:
    push dword [gs:word 0xFFFD]
x221:
    int 56
x222:
    db 0x66, 0xE9
    dd 0x2DC35
    times 16 db 0xCC
x223:
    push si
    pop bx
    mov eax, 0xD024
    xchg esp, eax
    push dx
    pop bx
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x224:
    xadd [fs:word 0xFFFF], ecx
x225:
    sbb di, [es:bx+di-7492]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push word 3
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    add bp, cx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x226
    jmp strict near x227
x226:
    mov [gs:bx+si+1454], ax
    and [ss:bx+8966], dh
    sub bx, -4
    ret
x227:
    int 49
    dw 0x8D5
    jmp word 0xB000:b77
    times 4 db 0xCC
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b77:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    movsx edi, word [ss:si-19774]
    fild qword [ss:bx+21170]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    js strict near x228
    imul edi, [es:bx+794], -13
    mov dx, [fs:bx+si-2450]
    add dh, al
x228:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fsub st1, st0
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x0
    mov dx, 0x1CC0
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    lfs cx, [fs:ebx+12534]
    push word [bx+7488]
    fninit
    int 49
    dw 0x8D5
    js strict near b78 + 0
    jns strict near b78 + 0
    times 23 db 0xCC
b78:
    int 56
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x229:
    db 0x66, 0xE9
    dd 0x1DE24
x230:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x1D44
    mov si, 0xD3F
    mov cx, 3
x231:
    mov word [si+1], 0x55
    mov ax, [bx-4]
    mov [si+8], ax
    add bx, 4
    add si, 4
    dec cx
    jnz strict near x231
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x1C35
    mov edi, 0x703C
    mov ecx, [fs:di-8018]
    a32 repe scasd
    fild qword [bx+8176]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    mov di, [word 7518]
    pop dx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    test cx, di
    add edx, 1
    add ax, -4
    mov edx, 0x2D40
    int 49
    dw 0x8D5
    js strict near b79 + 0
    jns strict near b79 + 0
    times 23 db 0xCC
b79:
    push si
    pop bp
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    adc bx, si
    int 56
x232:
    db 0x66, 0xE9
    dd 0x21B35
    times 10 db 0xCC
x233:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [es:bp+8128]
    push word 0xD569
    pop es
    int 49
    dw 0x8D5
b80:
    fbld tword [di+4]
    fstp st0
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mul ebx
    mov cx, 2
x234:
    xor di, [gs:word 24592]
    mov word [gs:word 4144], 11429
    loope x234
    sub si, [ss:word 45064]
    xor byte [gs:word 20497], 47
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:word 28912]
    lea esp, [esp-8]
    les si, [fs:word 20722]
    lea esp, [esp+8]
    mov cl, 1
    rol byte [gs:si+11567], cl
    int 49
    dw 0x8C5
    push word b81
    ret
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b81:
    mov sp, 0xFFFE
x235:
    popad
x236:
    mov sp, 0x5004
x237:
    bts dword [ds:word 0xFFFF], 3
x238:
    mov sp, 0xFFFF
x239:
    pop word [si+12]
    times 18 db 0xCC
x240:
    mov sp, 0x5004
    fidiv word [esp-3971]
    mov di, 0x2D40
    mov bx, 0x1D44
    mov cx, 8
x241:
    movzx eax, byte [di-4]
    add di, 2
    add bx, 2
    dec cx
    jnz strict near x241
    fstp tword [esp+42481]
    mov ax, 0xA020
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [ss:bx+si-15125], 12492
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    jl short x242
    mov ax, 55
    bts word [ss:bx+29356], ax
x242:
    int 49
    dw 0x0
    jmp strict near b82 + 0
    times 20 db 0xCC
b82:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ax, di
    jnz strict near x243
    mov [es:bx-596], ebp
    movzx ebx, byte [ss:bx+di+17756]
x243:
    add bx, [gs:si+28687]
    fld qword [si+1]
    add di, [gs:si+24623]
    mov si, 0x14EE
    mov di, 0xDB09
    mov cx, 8
    std
    repne cmpsb
    cld
    mov ebp, [gs:word 12302]
    fld qword [ss:word 21240]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [ss:word 4100]
    fstp st0
    mov gs, word [fs:word 12534]
    int 49
    dw 0x8D5
    jmp strict near b83 + 0
b83:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x244:
    shld [fs:word 0xFFFF], bx, 4
x245:
    movsx ecx, word [ss:word 8192]
    mov bp, 0xDAA6
    mov ds, bp
    mov bx, 0x5A0
    mov di, 0x259C
    mov cx, 2
x246:
    mov eax, [bx+4]
    mov [di-4], eax
    shl dword [di+8], 1
    add bx, 2
    add di, 2
    dec cx
    jnz strict near x246
    mov byte [word 9635], 8
    test esi, 2
    fimul dword [bx+di-1443]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x247:
    db 0xD4, 0
x248:
    int 49
    dw 0x0
    jmp word 0xA000:b84
b84:
    not edx
    mov si, 0x259F
    mov di, 0xCAFF
    mov cx, 0
    rep stosb
    fistp qword [gs:si+17441]
    cmp ebp, -115
    lahf
    mov edx, 0x3056
    int 56
x249:
    db 0x66, 0xE9
    dd 0x1E981
    times 15 db 0xCC
x250:
    mov si, 0x2864
    mov di, 0x3B01
    mov cx, 7
    rep movsb
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [word 1568]
    int 49
    dw 0x8D5
b85:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [es:bp+di-2734]
    mov di, 51
    bts word [es:dword 8361], di
    int 56
    cmp eax, 1207253212
    mov ds, word [fs:bx+di+19233]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    mov ax, [ss:bx+si+8691]
    int 49
    dw 0x8D5
    jmp strict near b86 + 0
    times 19 db 0xCC
b86:
    dec ebx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    setle cl
    int 49
    dw 0x8D5
    jmp word 0x8000:b87
    times 1 db 0xCC
b87:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    fld dword [es:si+663]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fld dword [word 175]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x0
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lds ax, [fs:di+20730]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, -32738
    push si
    pop cx
    jg short x251
    test byte [di+10359], 123
x251:
    or bx, 2
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    lgs ax, [fs:si+18579]
    push word 0xD8E3
    pop es
    and dx, [gs:si-4219]
    cmp bx, cx
    mov esi, 0x120E
    mov edi, 0x24E
    mov ecx, [fs:di+20148]
    std
    a32 repne cmpsw
    cld
    int 49
    dw 0x8D5
    push word b88
    ret
b88:
    jbe strict near x252
    inc di
    mov bx, bp
x252:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    push word 3
    mov ecx, [fs:esp-48917]
    mov dx, 0x31D2
    adc [gs:word 65528], dl
    fdivp st1, st0
    jnc short x253
    movzx eax, bx
x253:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0xBFFE
    push bp
    pop di
    int 49
    dw 0x8D5
    jmp strict near b89 + 0
    times 7 db 0xCC
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b89:
    fild word [gs:bx+28682]
    mov [gs:bx-20478], di
    inc cx
    add di, 2
    lfs cx, [fs:bx+28944]
    jno strict near x254
    mov bx, [gs:bx+20918]
    mov ebp, 11
    btc dword [gs:bp-29217], ebp
x254:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 3
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x255:
    push dword [word 1176]
x256:
    mov sp, 0xD01E
    mov bp, 0x2A00
    or ax, [esp-42402]
    int 49
    dw 0x8C5
b90:
    shld word [ds:bp], bp, 4
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    sub si, [bp+30206]
    mov ecx, [gs:bp+9725]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jc strict near x257
    mov word [esp-42654], 54
    lock xor [bp-1], cx
    mov [bp+124], bp
x257:
    push word 0xCD34
    pop ds
    int 49
    dw 0x8C5
    jmp word 0xB000:b91
    times 15 db 0xCC
b91:
    adc [esp-42530], bx
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [bp+3]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    and dx, 2
    lea ax, [bp-6658]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lock xadd [ds:bp+16], dx
    mov sp, [fs:bp+27647]
    push ebx
    pop edx
    int 49
    dw 0x8D5
    js strict near b92 + 0
    jns strict near b92 + 0
b92:
    push di
    push si
    call strict near x258
    jmp strict near x259
x258:
    xor word [ds:bp-1], -55
    xor ch, bl
    and [esp-22019], dx
    sbb byte [ds:bp+21181], 52
    ret 4
x259:
    sets bl
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xor esi, [gs:dword 12677]
    int 49
    dw 0x8C5
    jmp word 0x9000:b93
    times 3 db 0xCC
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
b93:
    setc byte [dword 22335]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x260:
    db 0x66, 0xE9
    dd 0x4096D
x261:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xEA07
    pop fs
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x262:
    cmpxchg [fs:word 0xFFFF], ebx
x263:
    mov [esp+24563], edi
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    lea si, [bp+14673]
    add si, -4
    mov [ds:bp+si-25424], dx
    mov ax, 0xA008
    mov sp, ax
    push di
    pop ax
    int 49
    dw 0x8D5
    jmp word 0x8000:b94
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
b94:
    mov ax, 0xC1D0
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x264:
    div cx
    times 19 db 0xCC
x265:
    push bp
    pop bx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    pop word [gs:bp-2561]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x266:
    xadd [es:dword 0x1FFFF], bh
x267:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push esp
    pop edx
    add di, -4
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    inc edx
    int 56
x268:
    db 0x66, 0xE9
    dd 0x40378
x269:
    mov cx, 1
x270:
    lock xor byte [ss:si-23283], 113
    loop x270
    int 49
    dw 0x8C5
    jmp strict near b95 + 0
b95:
    pop word [es:si-380]
    popaw
    mov [gs:esp-12308], si
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 2
x271:
    mov ebx, [word 7358]
    mov eax, [gs:word 36861]
    xor word [word 5215], 14
    loop x271
    mov cx, 5
x272:
    mov ebp, [ss:word 49149]
    loop x272
    mov ebx, [gs:word 24576]
    int 49
    dw 0x0
    jmp word 0xA000:b96
    times 22 db 0xCC
b96:
    mov word [gs:word 8190], -33
    cmp ax, bp
    jge strict near x273
x273:
    jcxz x274
    inc byte [gs:word 12320]
x274:
    mov ebp, [word 56520]
    int 56
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x275:
    db 0x66, 0xE9
    dd 0x1B9A4
x276:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    call strict near x277
    jmp strict near x278
x277:
    mov bp, 0xA1D4
    ret 2
x278:
    mov si, 0xCA2A
    int 49
    dw 0x8D5
b97:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [fs:dword 28836]
    push di
    push ax
    mov ax, x279
    call ax
    jmp strict near x280
x279:
    mov [ds:bp+10326], edx
    ret 4
x280:
    jz strict near x281
    mov ax, 0x6CBC
    mov bl, [ds:bp+si+8385]
    or ax, 0x2
    bsf di, ax
x281:
    cmp ebp, esi
    jbe strict near x282
    mov word [si+4758], -102
    cwde
    test dx, -4096
x282:
    dec si
    lea esp, [esp-4]
    mov [ds:bp-1292], bh
    fxam
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x283:
    db 0x66, 0xE9
    dd 0x1318C
x284:
    int 49
    dw 0x8D5
    jmp strict near b98 + 0
    times 6 db 0xCC
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
b98:
    lahf
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lds cx, [fs:bp+11988]
    push cx
    mov ax, [ds:bp-19998]
    pop cx
    mov dx, x285
    call dx
    jmp strict near x286
x285:
    int 56
x287:
    push dword [ds:word 0xFFFF]
x288:
    mov bp, [gs:bp+13852]
    lea ecx, [si-22155]
    mov bp, 11
    btc word [word 29632], bp
    ret
x286:
    adc dx, cx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xF000
    pop fs
x289:
    mov cx, [ds:word 0xFFFF]
    times 2 db 0xCC
x290:
    int 49
    dw 0x8D5
    jmp strict near b99 + 0
    times 22 db 0xCC
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b99:
    mov dx, 0x1FFD
    mov edx, [gs:dword 63472]
    adc di, 1
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x291:
    push word 5
    times 6 db 0xCC
x292:
    mov sp, 0xA018
    fcomp qword [bp+si+13783]
    fild dword [ds:bp+21397]
    fxtract
    fstp qword [gs:si+17880]
    fstp dword [ecx-28607]
    int 49
    dw 0x8D5
    jmp word 0x8000:b100
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
b100:
    or ax, 0x40
    bsr di, ax
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ebp, eax
    jp short x293
    xor [gs:si+13775], ax
x293:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    fldl2e
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFE
x294:
    popfd
    times 6 db 0xCC
x295:
    mov sp, 0xA018
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [fs:ecx-642]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push edi
    add esp, [fs:bp+si-22805]
    pushad
    mov eax, 32768
    popad
    fild word [ss:ecx-15195]
    int 49
    dw 0x8D5
    jmp word 0xB000:b101
b101:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov [word 44612], eax
    movzx ecx, ax
    js strict near x296
    sgdt [gs:si-6697]
    test edi, 16384
    movsx ebx, word [ss:word 11]
x296:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    jmp word 0x9000:b102
    times 2 db 0xCC
b102:
    setns ch
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    xor word [ss:word 14], 10608
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    and ecx, [gs:bp+si-6708]
    cmp ebp, esi
    pushfw
    popfw
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x297:
    pop word [dword 41886]
x298:
    mov sp, 0x8FE0
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    and dx, [gs:bp+32755]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, x299
    call si
    jmp strict near x300
x299:
    push ecx
    pop ecx
    mov bp, 0xE398
    ret
x300:
    lds bp, [fs:bp+19852]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    jz strict near b103 + 0
    jnz strict near b103 + 0
    times 20 db 0xCC
b103:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    movzx edx, cl
    fild dword [ss:word 37431]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ss, word [fs:bp-24975]
    mov sp, 0x80FC
    push word [ds:bp+27977]
    jnp strict near x301
    or dx, dx
x301:
    mov edx, 0x92BA
    int 49
    dw 0x8C5
    jmp strict near b104 + 0
b104:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x302:
    lock dec word [fs:dword 0x10001]
    times 13 db 0xCC
x303:
    xor cl, [ds:bp-12985]
    lgs dx, [fs:edx-33163]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    imul ax
    mov si, [fs:bp-16772]
    int 49
    dw 0x801
    jmp word 0xB000:b105
    times 17 db 0xCC
b105:
    call word far [fs:bp+si+7804]
    jmp strict near x305
x304:
    setno byte [es:dword 8656]
    xadd [si], ebx
    retf
x305:
    push word 86
    mov cx, 0xCFFD
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [gs:si-11587]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    or [ds:bp+si-32754], bh
    cmp bp, cx
    pushfd
    popfd
    inc word [word 37683]
    adc bl, [gs:bp-21165]
    mov word [gs:si+30], 0x7
    xor dx, dx
    div word [dword 49184]
    mov cx, 20
x306:
    mov [ds:bp+11585], ebp
    loop x306
    fninit
    int 49
    dw 0x0
    mov cx, b106
    jmp cx
    times 23 db 0xCC
b106:
    add eax, 0
    jp short x307
    sar word [ds:bp-697], 2
x307:
    adc dx, [ds:bp+11595]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    pushfd
    popfd
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [ds:bp+1442]
    int 56
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x308:
    shl word [es:dword 0x10000], 1
    times 15 db 0xCC
x309:
    fldpi
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    mov bp, [bp-4545]
    int 49
    dw 0x8D5
    jmp word 0x8000:b107
b107:
    lea bx, [word 14565]
    push word [dword 14573]
    pop word [gs:dword 49152]
    sub eax, [bx-28287]
    int 56
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x310:
    db 0x66, 0xE9
    dd 0x2C1C1
x311:
    sub [es:bx-10005], bh
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 56
x312:
    db 0x66, 0xE9
    dd 0x37956
x313:
    mov si, 32767
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x314:
    bound si, [fs:bx+14423]
x315:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    lea dx, [dword 28674]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    mov dx, b108
    jmp dx
b108:
    mov ecx, 0xFFFFFFFE
    fstp tword [ecx+14568]
    dec word [si-18198]
    mov sp, 2
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x316:
    push dword 5
    times 17 db 0xCC
x317:
    mov sp, 0x80F6
    mov ecx, 0xC8F0
    jg short x318
    mov word [ecx-2290], -19
x318:
    mov word [bx+18206], -125
    fldpi
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [fs:ecx-22448]
    jmp strict near x320
x319:
    mov cx, 1
    sar bp, cl
    retf
x320:
    int 49
    dw 0x8C5
    jmp strict near b109 + 0
    times 18 db 0xCC
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b109:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xA000
    mov edi, 0x1DA
    mov ecx, 7
    std
    a32 gs rep lodsb
    cld
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x321:
    db 0x66, 0xE9
    dd 0x15DCE
x322:
    mov si, 0x38E6
    or word [es:bx+di+3629], 0x40
    bsf cx, [es:esi+4102]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [si-14090], 25432
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:di+20333]
    cmp ebp, -104
    pushfw
    popfw
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0xF1A4C05D, 0xFFFFF, 0xF3, 0xC
    DESC 0xCE3C2, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xBF4C1, 0xFFFFF, 0xF3, 0xC
    DESC 0xBCBE5, 0xFFFFF, 0xF2, 0xC
    DESC 0x20BDB266, 0xFFFFF, 0xF2, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xD1C61, 0xFFFFF, 0xF3, 0xC
    DESC 0xCCC5D, 0xFFFFF, 0xF3, 0xC
    DESC 0xBF980, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xD0790, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0xC8645, 0xFFFFF, 0xF3, 0xC
    DESC 0xD5D2C, 0xFFFFF, 0xF3, 0xC
    DESC 0xE0000, 0xFFFF, 0xF3, 0x0
    DESC 0xC0000, 0xFFFF, 0xF2, 0x0
    DESC 0xD0000, 0xFFFF, 0xF3, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF3, 0x0
    DESC 0xE0010, 0xFFFF, 0xF3, 0x0
    DESC 0xC8000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0031, 0xFFFF, 0xF2, 0x0
    DESC 0xE0000, 0xFFFF, 0xF3, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
    dd 0x00780000, 0x0000E500
fttab:
    dw x2, x3
    dw x4, x5
    dw x6, x7
    dw x10, x11
    dw x12, x13
    dw x14, x15
    dw x17, x18
    dw x19, x20
    dw x21, x22
    dw x23, x24
    dw x25, x26
    dw x29, x30
    dw x38, x39
    dw x41, x42
    dw x43, x44
    dw x45, x46
    dw x47, x48
    dw x52, x53
    dw x54, x55
    dw x58, x59
    dw x61, x62
    dw x63, x64
    dw x65, x66
    dw x68, x69
    dw x70, x71
    dw x74, x75
    dw x78, x79
    dw x81, x82
    dw x84, x85
    dw x90, x91
    dw x92, x93
    dw x94, x95
    dw x99, x100
    dw x110, x111
    dw x112, x113
    dw x116, x117
    dw x118, x119
    dw x122, x123
    dw x124, x125
    dw x126, x127
    dw x128, x129
    dw x132, x133
    dw x134, x135
    dw x137, x138
    dw x139, x140
    dw x142, x143
    dw x144, x145
    dw x147, x148
    dw x149, x150
    dw x151, x152
    dw x155, x156
    dw x159, x160
    dw x161, x162
    dw x163, x164
    dw x167, x168
    dw x170, x171
    dw x172, x173
    dw x180, x181
    dw x182, x183
    dw x184, x185
    dw x186, x187
    dw x188, x189
    dw x192, x193
    dw x196, x197
    dw x199, x200
    dw x201, x202
    dw x203, x204
    dw x207, x208
    dw x209, x210
    dw x211, x212
    dw x215, x216
    dw x217, x218
    dw x220, x221
    dw x222, x223
    dw x224, x225
    dw x229, x230
    dw x232, x233
    dw x235, x236
    dw x237, x238
    dw x239, x240
    dw x244, x245
    dw x247, x248
    dw x249, x250
    dw x255, x256
    dw x260, x261
    dw x262, x263
    dw x264, x265
    dw x266, x267
    dw x268, x269
    dw x275, x276
    dw x283, x284
    dw x287, x288
    dw x289, x290
    dw x291, x292
    dw x294, x295
    dw x297, x298
    dw x302, x303
    dw x308, x309
    dw x310, x311
    dw x312, x313
    dw x314, x315
    dw x316, x317
    dw x321, x322
ktab:
    times 32 db 0
    dw 0x37B
    times 3 db 0
    dw 0x37F
    dd 0x3008
    dw 0x37B
    dw 0x37F
    dd 0x2
    dw 0xF000
    dw 0xC7FF
    times 4040 db 0
    dw 1
    times 3 db 0
    dw b12
    dw 0x9000
    dw 0x5FF3
    dw b15
    dw 0xB000
    times 1 db 0
    dw x32
    dw 0xA2D0
    dw 0xEAD6
    dd 0xD2D4
    dw 0xC7FF
    dw 0x7F
    dw 0x2D2
    dw 0xCB38
    dw 100
    dw 199
    dw 0x3CA0
    times 1 db 0
    dd 0x617D
    times 2 db 0
    dd 0x18EC
    dw 0xCA33
    times 1 db 0
    dd 0x8CD2
    dw 0xBF8C
    dd 0x70DB
    times 3 db 0
    dw x76
    dw 0x9000
    dw 0x1
    dw 0xC7FF
    dw x88
    dw 0xA000
    dw 0xFFFF
    times 3 db 0
    dw 0x8000
    dw x104
    dw x106
    dw 2
    dw 0xCCCD
    times 3 db 0
    dw b41
    dw 0xFFFF
    dd 0xED76
    dw 0xC000
    dd 0x8003
    times 1 db 0
    dw x120
    dw 0x2D7B
    dw 0xBA50
    dw b43
    dw 0x17F0
    dw 0xE000
    times 3 db 0
    dd 0xAFFE
    times 1 db 0
    dw 0xBEDE
    dw b47
    times 2 db 0
    dw x130
    dw 0x8000
    dd 100
    dd 199
    dw 0xFCD0
    dw 0xF7F
    times 1 db 0
    dw 0xD000
    dw 0x37F
    dw b57
    dw x157
    dw 0x8000
    dw 0xF7D
    dd 0xAFF8
    times 1 db 0
    dw 0x8100
    dw 0xDFF0
    dw 33
    dw 0x57F0
    dw 0xEFFE
    times 3 db 0
    dw b62
    times 1 db 0
    dd 0x97F0
    dw 0xD8F0
    dw 0xDB2C
    times 1 db 0
    dw b67
    dd 0xFD7C
    dw 100
    dw 199
    dw b68
    dw 0xB000
    dw 0x5D3C
    dw 0x3D3C
    times 3 db 0
    dw 2
    times 1 db 0
    dw b75
    dw 0x9000
    dw 0x1D42
    dw 0xEFFF
    dw 0x2FF8
    dw 0x3D40
    dw 0xF000
    dd 1
    times 2 db 0
    dw 0x5004
    dw 0x1
    dw 0xC850
    dw 0xD2E3
    dw 0xD81C
    dw 0x286E
    dw 0xDCDF
    dw 0x80
    dw 0xC000
    dd 64
    times 3 db 0
    dd 0x5FFC
    times 1 db 0
    dw 0x2A52
    dw 0xEBB1
    dw 0x800C
    dd 0xCE94
    dw 0x27F0
    dw 0xD4C6
    dw 0x2FFD
    times 1 db 0
    dd 0xFFFFEFCC
    times 1 db 0
    dw 0x92B7
    dw 0xC400
    dw 0xDFF0
    dw 0x80FC
    times 3 db 0
    dw 0x9333
    dw 0xC800
    dw 0x8002
    dw x304
    dw 0xB000
    times 3 db 0
    dw 100
    dw 199
    dw x319
    dw 0xB000
    times 3 db 0
    dw 0x9101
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
    mov dword [NGDT + 0xEC], 125952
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
    mov dword [NIDT + 50 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 51 * 8], 0x00080000 + h0i
    mov dword [NIDT + 51 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 52 * 8], 0x00080000 + h0i
    mov dword [NIDT + 52 * 8 + 4], 0x0000EF00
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
    mov ecx, 1107
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x5D75DA00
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
    mov dword [TSSA + 0x28], 0x2EEF3098
    mov dword [TSSA + 0x2C], 0x176C71FA
    mov dword [TSSA + 0x30], 0x8ABB569C
    mov dword [TSSA + 0x34], 0x27F17BA4
    mov dword [TSSA + 0x3C], 0xA5A16A32
    mov dword [TSSA + 0x40], 0x6D4364A0
    mov dword [TSSA + 0x44], 0xAF23F2A6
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
    mov dword [TSSC + 0x28], 0x71913B0F
    mov dword [TSSC + 0x2C], 0xEB824E4D
    mov dword [TSSC + 0x30], 0xB1AE5579
    mov dword [TSSC + 0x34], 0xF4B26ECB
    mov dword [TSSC + 0x3C], 0xB283867D
    mov dword [TSSC + 0x40], 0x9B08A78C
    mov dword [TSSC + 0x44], 0x22665CEC
    mov eax, cr3
    mov [TSSB + 0x1C], eax
    mov dword [TSSB + 0x60], 0x80
    mov edi, 0x80
x323:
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
    jb x323
    mov edi, 0xC0
x324:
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
    jb x324
    mov edi, 0xE0
x325:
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
    jb x325
    mov edi, 0xF0
x326:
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
    jb x326
    mov edi, 0x27
x327:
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
    jb x327
    mov edi, 0xF8
x328:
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
    jb x328
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xD000
    push dword 0xEC02
    push dword 0xCAD3
    push dword 0xBAA3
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
