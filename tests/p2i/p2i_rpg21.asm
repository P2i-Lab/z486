; p2i_rpg21: random virtual-8086 code whose pages keep vanishing, under a monitor, 21 of 21: every block's registers, flags and memory. The words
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 tf): seed 103, 110 blocks, at most 9 pages there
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
NFT   equ 41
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
    sti
    pushf
    pop ax
    and ax, 0x3200
    add [0x20], ax
    rol dword [0x155], 2
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
vh1:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    add word [0x31E], 0x3DE2
    rol dword [0x311], 1
    pushf
    pop ax
    and ax, 0x3200
    add [0x326], ax
    add word [0x2B9], 0x7A3D
    pop ax
    pop ds
    iretw
    times ((((0x1000 - 38 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 38 - ($ - $$)) & 0xFFF) : 0) nop
vh2:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    add word [0x36D], 0x9167
    sti
    rol dword [0x20A], 28
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
vh3:
    push ds
    push ax
    mov ax, 0xF800
    mov ds, ax
    rol dword [0x11C], 11
    rol dword [0x28F], 19
    pushf
    pop ax
    and ax, 0x3200
    add [0x143], ax
    rol dword [0x1BA], 26
    pop ax
    pop ds
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 700) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
BITS 32
lstart:
BITS 16
b0:
    push word 0xD000
    pop ss
    mov esp, 0xCFFC
    popad
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 20
x1:
    add eax, 0
    adc [ss:word 4098], edx
    mov dx, [word 9628]
    sub word [es:dword 9969], 27
    loope x1
    mov fs, word [fs:word 24640]
    pop si
    pop bx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [gs:word 12292]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, -16420
    pop word [gs:word 40958]
    inc dword [esp-25881]
    int 49
    dw 0x8D5
    jmp strict near b1 + 0
    times 14 db 0xCC
b1:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [word 15175]
    fstp st0
    fiadd word [es:word 53249]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dx, [ss:word 36872]
    fdivr dword [es:word 22752]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    sub esp, -12306
    push word 86
    int 49
    dw 0x8D5
    jmp strict near b2 + 0
b2:
    pushfd
    popfd
    int 0x61
    mov cx, 9
x2:
    cmp bx, [ss:word 114]
    movsx ebp, word [ss:word 24580]
    loope x2
    mov ah, [dword 19278]
    lea ebp, [dword 16416]
    movsx edx, word [gs:bp+8159]
    int 0x63
    pushf
    popf
    int 49
    dw 0x8D5
    jmp word 0xA000:b3
b3:
    add dx, [gs:ebp+12083]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [fs:bp+1698]
    mov [es:bp+24543], dx
    mov byte [gs:bp+8159], -110
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    or [gs:bx+16380], eax
    fld qword [bp-27456]
    mov cx, 20
x3:
    test dl, ah
    loopne x3
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    xor cx, [ss:ebp+ebx*4-57408]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    add dl, [ss:word 16428]
    mov ebp, [gs:bx+24576]
    int 49
    dw 0x8D5
    jmp word 0xB000:b4
    times 7 db 0xCC
b4:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x1B4C
    mov di, 0x4007
    mov cx, 1
    std
    rep lodsd
    cld
    mov cl, 1
    sar eax, cl
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xB51
    mov di, 0x9000
    mov cx, [fs:bx+si-9362]
    lodsd
    mov [es:bx+di+22331], ch
    xadd [gs:bx-8200], ch
    mov [bx+si-24584], di
    mov [gs:dword 65534], bp
    int 49
    dw 0x8D5
    jmp word 0x8000:b5
    times 21 db 0xCC
b5:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    or dword [bx+di+23360], 0x40000
    bsf eax, [bx+si-8213]
    push dword 0xE008
    pop esp
    lea esp, [esp-2]
    mov bp, [fs:bx-14655]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    sar byte [ds:ebx*8-193899], 1
    fsubp st1, st0
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    xor [bp+di-31034], ah
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [gs:bp+di+20463]
    frstor [gs:bx-16412]
    mov di, 0x1FEC
    mov cx, 27
    mov eax, 0x32C8
    rep stosd
    int 49
    dw 0x8C5
    jmp word 0xB000:b6
b6:
    lea bp, [ebx*2-28689]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    adc cx, dx
    mul si
    cli
    sti
    fnclex
    fldcw word [fs:esp-31033]
    fld1
    fldz
    fdiv st1, st0
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    ror word [gs:dword 5258], 1
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    or word [bx+si-16398], 15012
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bp+di-2440]
    fist dword [bp+si-2902]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    add bp, -57
    mov di, 0x4B1D
    mov bx, 0xB54
    mov cx, 17
x4:
    add [bx-4], ax
    fild word [di-4]
    fistp dword [bx+1]
    push word [di]
    pop word [bx+8]
    add di, 4
    add bx, 4
    dec cx
    jnz strict near x4
    jz strict near x5
    mov bp, 0x2004
x5:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edi, 42
    int 0x62
    int 49
    dw 0x8D5
    jz strict near b7 + 0
    jnz strict near b7 + 0
    times 17 db 0xCC
b7:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push ebx
    mov edi, [word 19282]
    pop ebp
    mov bp, [fs:bx+si+4071]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:word 34518]
    fst dword [ss:bx-120]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ecx, edx
    imul di, [gs:edi+25704], 86
    mov si, 0x4B51
    mov di, 0xEFFE
    mov cx, [fs:si-1145]
    scasw
    mov byte [bx+di+20411], 24
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x2ECF
    xlatb
    int 49
    dw 0x8D5
    jmp word [fs:bp+si+4209]
b8:
    jno strict near x6
    add edi, [es:bx+si-10785]
    xor dword [ss:bx+si-23073], 82
x6:
    sbb ch, bh
    mov [gs:bx-3799], ebp
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    neg dx
    int 49
    dw 0x8D5
    mov di, b9
    jmp di
    times 7 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b9:
    mov cx, 0xC282
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [ds:bp+si-10138]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push word [bp+si+2454]
    lea esp, [esp+2]
    add eax, -4
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x7
    jmp strict near x8
x7:
    setle ah
    ret
x8:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [ss:bx+si-31260]
    push word 0xCF81
    pop ds
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    pushf
    popf
    les si, [fs:bx-2035]
    sti
    int 49
    dw 0x8D5
    push word b10
    ret
b10:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    pop word [bx-1761]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 5
x9:
    xor bx, [ebp+3]
    mov si, [ds:bp-4]
    adc bh, [gs:ebp+ebp*8-9176]
    loopne x9
    movzx esi, byte [ebp+34023]
    fmul dword [ds:bp+15480]
    pushfw
    popfw
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [ebp+1264]
    pushad
    popad
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xD000
    pop gs
    push word -29
    int 49
    dw 0x8D5
    jmp word 0xA000:b11
    times 20 db 0xCC
b11:
    inc dx
    push bp
    pop bx
    sub bx, 4
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    push word 103
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [ds:bp+2096]
    mov eax, [word 4871]
    int 49
    dw 0x8D5
    push word b12
    ret
b12:
    adc esi, ecx
    lea ebx, [esp+58262]
    push word 0xC800
    pop ds
    mov bx, 0xB20
    mov esi, [fs:ebp+ebp*2+9624]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [ds:bp+si+29800]
    fild dword [ds:bp+si+28388]
    fxtract
    fstp qword [si-27549]
    fstp dword [ds:bp-1]
    sbb [gs:bp-27416], cl
    int 49
    dw 0x8D5
    mov ax, b13
    jmp ax
b13:
    shld ecx, edx, 4
    or si, [esi-68]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, 0
    int 0x61
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    and si, [ds:bp-11034]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x10
    jmp strict near x11
x10:
    mov dl, [ds:bp+12]
    mul word [ds:bp-32766]
    ret
x11:
    cmp bx, si
    ja strict near x12
    mov di, 0x5004
    mov di, [gs:word 49152]
    mov dx, 0x391F
x12:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    int 49
    dw 0x8D5
    jmp word far [fs:bp+31694]
    times 22 db 0xCC
b14:
    jp short x13
    mov al, [gs:bp-28762]
x13:
    mov cx, 0xFFFF
    mov dx, 0
    div cx
    aad
    enter 0, 0
    leave
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [ds:bp-32764], dh
    mov dx, 0xB20
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x14:
    mov cl, [ss:dword 0x80000000]
x15:
    int 49
    dw 0x8D5
    jc strict near b15 + 0
    jnc strict near b15 + 0
    times 8 db 0xCC
b15:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    call strict near x16
    jmp strict near x17
x16:
    sub ax, 119
    mov [bp-32214], ebx
    ret 2
x17:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    fldcw word [fs:bp+31698]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp+64], esi
    push bp
    pop di
    bswap edx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    sub edx, 4
    cli
    int 49
    dw 0x8D5
    jmp strict near b16 + 0
    times 21 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b16:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    xchg bx, [ds:bp-31512]
    sub eax, ebp
    mov sp, [fs:bp+19335]
    push si
    pop bx
    mov [ebp+38116], edi
    cmp cx, [dword 19908]
    test bp, di
    int 49
    dw 0x8C5
b17:
    mov [dword 2840], esi
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bx, cx
    pop ax
    pop bp
    pop bp
    pop si
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:dword 38561]
    jmp strict near x19
x18:
    movsx esi, word [di+5351]
    ret
x19:
x20:
    mov eax, cr2
x21:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
x22:
    arpl si, si
x23:
    mov ds, word [fs:dword 22182]
    int 49
    dw 0x8D5
    jmp word 0x9000:b18
    times 21 db 0xCC
b18:
    mov dx, 0x3190
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fdivp st1, st0
    mov di, 0xD560
    or word [gs:di+28268], 0x2000
    bsf bx, [di-4]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x40
    jmp strict near b19 + 0
    times 11 db 0xCC
b19:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x3C79
    mov dx, 0x62F6
    mov sp, 1
x24:
    call strict near $ + 40
x25:
    mov sp, 0xB009
    mov sp, 0xFFFE
x26:
    o32 retf
x27:
    mov sp, 0xB009
    shld dx, bx, 1
    mov eax, 0x80000000
    int 49
    dw 0xC5
    jz strict near b20 + 0
    jnz strict near b20 + 0
b20:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    imul byte [si+124]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    rcl word [es:di-25730], 7
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    test ebp, edx
    sub si, bx
    int 49
    dw 0x8D5
    jmp word [fs:dword 22184]
    times 15 db 0xCC
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b21:
    jnz short x28
    mov dx, 0x684
x28:
    mov dx, [word 54632]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    lfs bp, [fs:di-32438]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lea ax, [bp+di-128]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x29:
    lsl bp, word [es:di-25730]
    times 2 db 0xCC
x30:
    movsx cx, byte [gs:bp-22671]
    mov esi, 0x2FFE
    mov esp, esi
    push dx
    pop cx
    add [si+25169], di
    int 49
    dw 0x8D5
    jmp word 0xB000:b22
    times 8 db 0xCC
    times ((((0x1000 - 45 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 45 - ($ - $$)) & 0xFFF) : 0) nop
b22:
    mov bp, si
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    and ecx, [ds:bp+4]
    ja strict near x31
    and bx, -4096
x31:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    dec edi
    mov di, [gs:esp+49152]
    fimul word [es:esi-7968]
    adc bp, [gs:esi+45056]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    pop di
    int 0x61
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lock adc word [gs:si+23203], 21
    int 49
    dw 0x8D5
    jmp strict near b23 + 0
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b23:
    push esi
    pop eax
    lds di, [fs:si+8240]
    fnstsw ax
    and ax, 0x38FF
    push word -3
    and word [si+3], 10778
    lea esp, [esi+40963]
    push word [si-687]
    pop word [esi+18497]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [ss:di-31956]
    and word [ss:di-4095], 89
    int 49
    dw 0x8C5
    jmp strict near b24 + 0
b24:
    bts word [ss:di-32064], 12
    mov cx, 0x7
    mov dx, 0
    div cx
    push word 0xC400
    pop gs
    mov esi, [di+3]
    xchg di, [di]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x32:
    xchg edx, [ss:word 0xFFFE]
x33:
    int 54
    fistp dword [gs:word 12280]
    jcxz x34
    mov word [gs:word 24575], 3
x34:
    sub bp, 2
    mov [ss:word 32767], bp
    int 49
    dw 0x8D5
    jmp strict near b25 + 0
    times 21 db 0xCC
b25:
    dec di
    add cx, 59
    mov [gs:word 16388], cx
    mov dx, 0xF000
    mov fs, dx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fld tword [es:word 4311]
    int 49
    dw 0x8D5
    jmp strict near b26 + 0
b26:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    cli
    cli
    sti
    smsw word [gs:word 954]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xE000
    pop ss
    mov esp, 0x3003
    push dword [gs:word 16388]
    mov bx, [fs:word 12306]
x35:
    in al, 0x40
x36:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    sbb bp, -4
    pushaw
    popaw
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    xor [bx+32090], bh
    int 49
    dw 0x8C5
    push word 0x33C6
    push word 0x8000
    push word b27
    iretw
b27:
    mov si, 0x1D4A
    mov di, 0x3D4F
    mov cx, 2
x37:
    movzx eax, byte [si]
    add si, 2
    add di, 2
    dec cx
    jnz strict near x37
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x38:
    and si, di
    xadd [gs:word 12287], di
    loop x38
    jc strict near x39
    cmpxchg [gs:word 20478], al
    mov bp, [fs:word 20503]
x39:
    int 49
    dw 0x8D5
    jmp strict near b28 + 0
    times 21 db 0xCC
b28:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x40:
    add [ds:dword 0x10000], si
x41:
    call strict near x42
    jmp strict near x43
x42:
    int 0x61
    ror word [gs:esp+32775], 1
    ret
x43:
    or word [word 23886], 0x400
    bsr ax, [word 23886]
    mov ebp, [dword 7504]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x3B96
    push dword 0x8000
    push dword x44
    iretd
x44:
    push dword 107
    mov si, 0x5D54
    mov di, 0x2D40
    mov cx, 3
x45:
    push word [si-4]
    pop word [di+8]
    add si, 1
    add di, 4
    dec cx
    jnz strict near x45
    cmp ax, ax
    pushfd
    popfd
    mov cx, [es:dword 8416]
    int 49
    dw 0x8D5
    jmp strict near b29 + 0
    times 23 db 0xCC
b29:
    mov dh, [si-487]
    mov bp, [fs:si-11581]
    inc cx
    lea esp, [esp-4]
    mov si, x46
    call si
    jmp strict near x47
x46:
    mov ecx, edx
    mov dx, [ds:bp+di-11596]
    pop si
    jmp si
x47:
    int 49
    dw 0x8D5
    push word b30
    ret
b30:
    int 0x61
    mov [gs:bp-23885], bp
    mov [gs:bp+di+17800], al
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    mov cx, 2
x48:
    add si, [di-7533]
    adc [word 11592], di
    loopne x48
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:di+8912]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov [dword 11720], ebp
    fldl2e
    int 51
    add cx, [gs:di+21171]
    int 49
    dw 0x8D5
    jmp strict near b31 + 0
    times 5 db 0xCC
    times ((((0x1000 - 24 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 24 - ($ - $$)) & 0xFFF) : 0) nop
b31:
    pushf
    popf
    fsubr dword [es:di-7276]
    mov word [gs:di-30044], 30599
    lea edi, [si+30447]
    mov esp, [fs:edi+20021]
    pushfw
    popfw
    jge short x49
    pushf
    cli
    add bx, [edi-4]
    popf
x49:
    int 49
    dw 0x8D5
    js strict near b32 + 0
    jns strict near b32 + 0
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b32:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0x8000:x50
    jmp strict near x51
x50:
    cli
    sti
    retf
x51:
    mov ebx, [si+30459]
    mov ebp, 0x8001
    xchg esp, ebp
    lea esp, [esp+2]
    aas
    mov edi, 32767
x52:
    bound edi, [fs:di-4061]
x53:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    inc di
    int 49
    dw 0x8D5
    jmp word far [fs:di-28627]
b33:
    neg word [di-29359]
    int 0x61
    fnclex
    fldcw word [fs:si-6855]
    fldz
    fldz
    fdivp st1, st0
    bswap eax
    fstp qword [es:di-32552]
    fstp st0
    fnclex
    fldcw word [fs:bp+si-19143]
    mov word [gs:si-19198], 8
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    mov si, 0x4D4C
    mov di, 0x10E4
    mov cx, 1
    std
    rep movsd
    cld
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    bts bx, 4
    mov cx, 9
x54:
    movzx si, byte [es:bp+di+20476]
    mov [ds:bp+23664], ax
    sub word [ds:bp+di+12298], 13607
    loopne x54
    int 49
    dw 0x8D5
    push word 0x9000
    push word b34
    retf
    times 2 db 0xCC
b34:
    mul bl
    lea esp, [edi+13973]
    cmp ebp, -28
    pushfd
    popfd
    fabs
    push dword 0x3BC7
    push dword 0x9000
    push dword x55
    iretd
x55:
    push esi
    mov ebp, [di-19487]
    pop ebx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    int 49
    dw 0x8D5
    jmp word far [fs:di-167]
b35:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 5
x56:
    mov [dword 23888], edi
    cmp ax, si
    adc bp, [gs:word 57343]
    mov dx, [gs:word 764]
    loopne x56
    or ax, di
    fnsave [word 3456]
    frstor [word 3456]
    mov di, 0x4110
    mov cx, 27
    mov eax, 0xFFFFFFFE
    rep stosd
    fnclex
    fldcw word [fs:di-4415]
    fld1
    fldz
    fdiv st1, st0
    movsx dx, byte [gs:di-12660]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [gs:di+28294], ebx
    xchg ecx, edx
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:dword 12351]
    mov dx, [fs:di+3781]
    mov ecx, [di+64]
    int 49
    dw 0x8D5
    push word 0x3B03
    push word 0x9000
    push word b36
    iretw
    times 18 db 0xCC
b36:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    and ebp, edx
    adc di, [es:di+13216]
    mov cx, 3
x57:
    or bl, [dword 11598]
    sub dl, cl
    loopne x57
    mov sp, 1
x58:
    push word [word 15696]
x59:
    mov sp, 0x4775
    inc cx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp strict near b37 + 0
    times 3 db 0xCC
b37:
    push word 0xDBD1
    pop es
    xadd [gs:esp+18569], si
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 3
    rcr byte [word 6909], cl
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, 0
    int 0x62
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    or dword [gs:dword 45088], 0x400
    bsf eax, [gs:word 45088]
    int 49
    dw 0x40
    jmp strict near b38 + 0
    times 4 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b38:
    les bx, [fs:word 28739]
    push ax
    pop di
    mov gs, word [fs:bx-4776]
    mov [word 19791], bh
    mov cx, 0x8001
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    bt word [es:bx-21233], 8
    mov bp, 0x4795
    db 0x66
    enter 8, 3
    sub edx, -4
    db 0x66
    leave
    btr bx, 5
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:bp-14155]
    push word -97
    int 49
    dw 0x1
    jmp word far [fs:bp+2233]
    times 14 db 0xCC
b39:
    fistp dword [ds:bp+9691]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFE
x60:
    popad
x61:
    mov sp, 0x5FDE
    cmp eax, -62
    pushfd
    popfd
    jns short x62
    sti
x62:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    cmp dx, [gs:bp-32077]
    int 49
    dw 0x8D5
    jmp word 0x9000:b40
    times 1 db 0xCC
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
b40:
    shr word [es:dword 45103], 10
    shld si, ax, 4
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, x63
    call bx
    jmp strict near x64
x63:
    adc [es:word 65528], ax
    mov word [gs:bp+11363], 29119
    sub ch, ah
    ret
x64:
    mov si, 0x4E50
    mov di, 0x5D40
    mov cx, 5
x65:
    add [di+1], ax
    push word [si-4]
    pop word [di+1]
    add si, 1
    add di, 4
    dec cx
    jnz strict near x65
    les ebx, [fs:bp+si-9624]
    add ecx, 0
    pushf
    sti
    lea ecx, [ebx-4485]
    popf
    mov ax, 0xFF
    cli
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 31
    jz strict near x66
    ror ah, 1
    add [es:bx-14066], bp
x66:
    int 49
    dw 0x8D5
    jmp word 0xA000:b41
    times 6 db 0xCC
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b41:
    int 54
    fnstsw ax
    and ax, 0x38FF
    fild qword [di+12]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    mov si, 0x4D50
    mov di, 0x57E3
    mov cx, [fs:bp+di-12064]
    rep movsd
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [ecx+18333], 31671
    int 49
    dw 0x8C5
    jmp strict near b42 + 0
    times 3 db 0xCC
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b42:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    add ax, -4096
    push dx
    call strict near x67
    jmp strict near x68
x67:
x69:
    add dh, [fs:dword 0x10000]
x70:
    shrd edi, ebp, 4
    cli
    ret 2
x68:
    xor bp, dx
    mov byte [es:bx+si-21573], 21
    fild word [es:bx+18711]
    int 49
    dw 0x8C5
    jmp word 0x9000:b43
    times 19 db 0xCC
b43:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3306
    popfw
    push word 0xC000
    pop gs
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    bswap ecx
    mov bx, 0x4EA8
    xlatb
    inc dword [bx-460]
    mov bx, [bx-324]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [ecx+19807], 0x8001
    xor dx, dx
    div word [si+3]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xE000
    pop ss
    mov sp, 0x7010
    shrd dx, bx, 1
    int 49
    dw 0xC5
    jmp word [fs:si+8959]
    times 17 db 0xCC
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b44:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    or di, bx
    int 54
    fldcw word [fs:ecx+20576]
    sti
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x33D3
    push word 0x9000
    push word x71
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
x71:
    call word [fs:word 28771]
    jmp strict near x73
x72:
    mov bp, [fs:si+8969]
    mov esi, 0x8000
    mov bx, 0x80
    ret
x73:
    sar dword [gs:bx+si-24704], 25
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si-18062], edi
    int 49
    dw 0xC5
    jc strict near b45 + 0
    jnc strict near b45 + 0
b45:
    test [es:bx-13047], di
    xor dh, [gs:bx+8064]
    js short x74
    or ebx, [es:bp+si+26142]
x74:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    movzx edx, word [es:ecx+22488]
    mov ss, word [fs:ecx+12394]
    mov sp, 0x3004
    push dx
    mov si, 0x275C
    mov di, 0x97DC
    mov cx, 33
    es rep movsd
    call strict near x75
    jmp strict near x76
x75:
    mov word [ss:di+30620], 26
    ret
x76:
    mov si, 0x461
    mov di, 0x17E1
    mov cx, [fs:bp+si+27205]
    repe cmpsb
    xor cl, bh
    int 49
    dw 0x8C5
    jmp strict near b46 + 0
b46:
    cmp di, bx
    pushf
    popf
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    popad
    pop cx
    pop bx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x77
    jmp strict near x78
x77:
    int 0x61
    mov di, 0x0
    pop ax
    jmp ax
x78:
    fnclex
    fldcw word [fs:di+20594]
    fldz
    fldz
    fdivp st1, st0
    fld1
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:dword 4212]
x79:
    invlpg [di+12]
x80:
    int 49
    dw 0x8D5
    mov cx, b47
    jmp cx
    times 16 db 0xCC
b47:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    popad
    bt word [esp+40890], 2
    cmp ecx, ebx
    int 0x63
    cli
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [word 3404]
    sti
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    xor bx, bx
    fild dword [es:bx-19062]
    fxtract
    fstp qword [ss:bx+4088]
    fstp dword [bx]
    int 49
    dw 0x8C5
    push word b48
    ret
    times 18 db 0xCC
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b48:
    sbb edi, esi
    push word 0xD000
    pop es
    popaw
    fstp dword [gs:word 40957]
    mov ah, 146
    sahf
    sets byte [es:dword 8193]
    int 49
    dw 0x8D5
    jmp word 0x8000:b49
b49:
    jno short x81
    mov [word 11599], al
x81:
    mov si, 0x3EB7
    mov di, 0x1FFC
    mov cx, 9
    rep stosd
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xA4D6
    mov sp, di
    push dword [dword 16071]
    seto al
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:di-29789]
    fldz
    fldz
    fdivp st1, st0
    mov dx, [ss:di-5335]
    mov [si], ah
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bx, cx
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:di-13403]
    mov esp, 0x7000
    push word [di-26144]
    pop word [si]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x82:
    mov dr7, ecx
x83:
    mov word [esp+16382], 101
    int 49
    dw 0x8D5
    jz strict near b50 + 0
    jnz strict near b50 + 0
    times 3 db 0xCC
b50:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [gs:di+2850]
    fnclex
    fldcw word [fs:di-29783]
    fldz
    fldz
    fdivp st1, st0
    inc ebp
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:si-11828]
    fstp qword [si+1]
    fmul st0, st0
    inc cx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push esp
    pop edx
    int 49
    dw 0x8C5
b51:
    ror dword [ss:si-3218], 1
    mov bx, 0x3EBF
    mov [si+12], edx
    mov ax, 0x9D
    sub ebx, 16384
    sti
    int 49
    dw 0x8D5
    jmp strict near b52 + 0
    times 3 db 0xCC
b52:
    fnstsw ax
    and ax, 0x38FF
    call strict near x84
    jmp strict near x85
x84:
    sub bp, 4096
    ret
x85:
    jno short x86
    mov ax, 32767
x87:
    bound ax, [fs:si-3634]
x88:
x86:
    push cx
    call word [fs:si-11822]
    jmp strict near x90
x89:
    mov cx, 99
x91:
    bound cx, [fs:di-29771]
    times 10 db 0xCC
x92:
    lahf
    test [si+132], edx
    ret 2
x90:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    adc eax, esi
    mov si, 0x2D50
    mov di, 0xAFF4
    mov cx, 2
    rep movsd
    int 54
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fist dword [ss:di+1]
    test ax, 4096
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xEFFF
    mov fs, ax
    int 49
    dw 0x8C5
    jmp word far [fs:word 4257]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b53:
    mov cx, 5
x93:
    movzx eax, word [gs:di-4]
    loop x93
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x29EA
    xlatb
    sub cx, [gs:di+12300]
    push word 0x3BC3
    popfw
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    mov dx, [gs:word 24572]
    add bp, 1
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x94
    add word [bx+3], 7
x94:
    les edi, [fs:bx-6469]
    int 49
    dw 0x8D5
    push word b54
    ret
b54:
    mov dx, [ss:bx-31209]
    add bx, 124
    lea esi, [bx+124]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x60
    mov ax, [bx+si-18428]
    int 49
    dw 0x8D5
    jmp strict near b55 + 0
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b55:
    jbe strict near x95
    mov [bx+si-10854], al
x95:
    lgs bx, [fs:bx+si-9372]
    lea esp, [esp-4]
    mov di, 0x4D47
    mov si, 0x3D47
    mov cx, 3
x96:
    mov [si+1], al
    add di, 4
    add si, 4
    dec cx
    jnz strict near x96
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    imul si, [ss:bx-1555]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    sar word [ss:edi*2+5464], 7
    int 49
    dw 0xC5
    jmp word 0xB000:b56
b56:
    push bp
    call word [fs:bx+20659]
    jmp strict near x98
x97:
    or dword [bx+di-19663], 0x1
    bsr ebp, [di-19663]
    cmp ebx, 1
    int 0x60
    mov cl, 6
    rcl ax, cl
    ret 2
x98:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dl, [bx+di-19663]
    and ax, [word 12]
    mov dx, 0xD000
    mov ss, dx
    mov sp, 0x100C
    push cx
    pop di
    cmp edx, -68
    int 0x63
    sub [esp+8178], si
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    ficom dword [gs:bx+3860]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    lfs ecx, [fs:bx+12469]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    xor ebp, 98
    int 49
    dw 0x8C5
    jmp strict near b57 + 0
    times 3 db 0xCC
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
b57:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 1
x99:
    push word [ss:bx-32077]
x100:
    mov sp, 0x100C
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x101:
    lidt [gs:bx-12284]
x102:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 6
    rcl bp, cl
    int 49
    dw 0xC5
    jmp word far [fs:bx-22453]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b58:
    jc short x103
    push word [bx+3440]
    pop word [bx+3]
x103:
    mov bx, 0x3AA4
    xlatb
    db 0x66
    enter 8, 0
    db 0x66
    leave
    fdivr qword [gs:bx+11501]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    add si, 16384
    int 49
    dw 0x8D5
b59:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    sub cx, 4
    push cx
    push cx
    call word [fs:bx+28075]
    jmp strict near x105
x104:
    pushfd
    popfd
    test word [gs:word 25875], -61
    inc word [ss:bx+5467]
    ret 4
x105:
    push word 0xC800
    pop es
    pushfd
    popfd
    sub ax, [gs:dword 24577]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:bx-29267]
    pop dword [ss:bx-32081]
    int 49
    dw 0x8D5
    jmp word 0xB000:b60
    times 16 db 0xCC
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b60:
    fst qword [esp+23904]
    mov [gs:bx+17756], si
    push si
    push di
    mov si, x106
    call si
    jmp strict near x107
x106:
    mov [esp+2040], bl
    mov [gs:bx+5468], bx
    imul edx, [es:bx-2728]
    bt word [gs:dword 12280], 4
    ret 4
x107:
    mov cx, 0xC000
    mov ss, cx
    mov sp, 0xB004
    push di
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    lfs ax, [fs:bx-29265]
    int 49
    dw 0x1
    push word b61
    ret
    times 9 db 0xCC
b61:
    mov cx, 3
x108:
    mov dx, [word 7503]
    mov byte [gs:word 26634], 125
    loop x108
    add esp, -20470
    lea esp, [esp+1]
    push dword 0x3BD2
    popfd
    pop ecx
    pop eax
    pop ebp
    pop ecx
    clc
    mov sp, 3
x109:
    push dword [word 3404]
x110:
    mov sp, 0x601D
    int 54
    fstp qword [gs:word 20479]
    int 49
    dw 0x8D5
    jmp word 0xA000:b62
b62:
    lgs ebx, [fs:word 4279]
    xchg ax, bp
    cli
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    or [ss:bx+12974], edi
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, x111
    call si
    jmp strict near x112
x111:
    cmp si, cx
    pushfd
    popfd
    btr dword [bx+16], 15
    cli
    sti
    mov word [bx+2], 35
    ret
x112:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [ss:bx-1279]
    int 49
    dw 0x1
    push word b63
    ret
    times 15 db 0xCC
b63:
    mov bx, 0x4914
    push word [bx+8]
    or bx, 0x200
    bsf si, bx
    fsubr qword [ss:bx-11028]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    add eax, 0
    rcr bp, 3
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edi, 19
    int 0x63
    mov cl, 0
x113:
    div cl
x114:
    xadd [es:bx-4483], ax
    sub [es:word 36863], di
    call strict near x115
    jmp strict near x116
x115:
    mov ax, [bx+1]
    ret
x116:
    fldpi
    fcos
    fstp st0
    int 49
    dw 0x8D5
    mov di, b64
    jmp di
b64:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ax, bx
    ja strict near x117
    mov si, 0x243F
x117:
    jo strict near x118
    test ax, 4096
x118:
    sti
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x5D48
    mov di, 0x5D4C
    mov cx, 17
x119:
    mov dword [di], 0x55
    push dword [si]
    pop dword [di+1]
    add si, 2
    add di, 2
    dec cx
    jnz strict near x119
    cmp edx, 23
    sbb bh, [ebx+4676]
    lfs ebp, [fs:si-3245]
    adc eax, 4
    int 49
    dw 0x8D5
    jmp word 0x9000:b65
    times ((((0x1000 - 26 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 26 - ($ - $$)) & 0xFFF) : 0) nop
b65:
    int 0x61
    mov al, [ds:ebp-124]
x120:
    db 0x66, 0xE9
    dd 0x150E0
x121:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x122
    jmp strict near x123
x122:
    add [ds:bp+si-24170], bp
    ret
x123:
    mov ax, [fs:bp-11541]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    jnp strict near x124
    sbb bp, bp
    xor edi, ebx
    cmp bx, [dword 23978]
x124:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    jnc short x125
    lea cx, [si-11627]
x125:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp word 0xB000:b66
    times 6 db 0xCC
b66:
    bt dx, 14
    mov cl, [ss:si-17056]
    cli
    mov cx, 2
x126:
    cmp ebp, 49
    sbb di, [ss:si+660]
    loop x126
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    adc bh, al
    int 0x62
    call word [fs:si+4974]
    jmp strict near x128
x127:
    btr dword [ss:si-15722], 23
    dec cx
    ret
x128:
    pop word [si+132]
    xor bx, bx
    int 49
    dw 0x8C5
    jmp word 0x9000:b67
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
b67:
    lgs di, [fs:bx+si-19598]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x129:
    clts
x130:
    mov sp, 1
x131:
    push word [dword 22484]
x132:
    mov sp, 0x601D
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov [dword 23910], di
    mov bx, 0x2D4F
    mov di, 0xD50
    mov cx, 3
x133:
    mov dword [di+4], 0x55
    add bx, 12
    add di, 16
    dec cx
    jnz strict near x133
    mov ss, word [fs:si+4982]
    mov sp, 0x7CF8
    push dx
    mov di, [es:bx+di-15085]
    cmp word [es:si+8855], 21566
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push word [gs:bx+si-2780]
    pop word [bx+si-18381]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fbstp  [word 23914]
    int 49
    dw 0x8D5
    jmp strict near b68 + 0
    times 10 db 0xCC
b68:
    mov sp, 1
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x134:
    push word [ss:bx+7362]
    times 2 db 0xCC
x135:
    mov sp, 0x7CF6
    push word 0xF000
    pop fs
    movzx eax, word [gs:bx+si-11845]
    push word 0xF000
    pop fs
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    ror dx, 1
    push word 0xBD97
    pop ds
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x136:
    rcr word [gs:dword 0x80000000], 3
x137:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    jnz strict near x138
    cmpxchg [ss:bx-10644], cx
x138:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [fs:bx+17251]
    int 49
    dw 0x8D5
    mov ax, b69
    jmp ax
b69:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [fs:bx+17257]
    push cx
    pop bx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    cwd
    push bp
    mov bx, x139
    call bx
    jmp strict near x140
x139:
    movsx eax, dl
    movsx eax, word [ss:esi+5718]
    rol bp, 1
    ret 2
x140:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si+3667], dh
    int 49
    dw 0x8D5
    jmp word far [fs:esi*2-15440]
b70:
    mov cx, 2
x141:
    sub bx, [es:si-30360]
    mov bp, [si+12281]
    loopne x141
    lea ebx, [si+31072]
    xor dx, 1
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    lea dx, [esi+41356]
    or di, [word 40955]
    mov cx, 20
x142:
    lock xadd [bx+16], dx
    and [dword 40953], si
    loopne x142
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [fs:ebx-20241]
    js strict near x143
    cli
    not dword [bx+4]
    sti
    mov bp, [es:si-25218]
x143:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    rol cx, 1
    int 49
    dw 0x8C5
    jc strict near b71 + 0
    jnc strict near b71 + 0
    times 16 db 0xCC
b71:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [fs:bx-28431]
    and word [es:bx+di-26374], 59
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    add ebp, 0
    int 0x60
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0xA07C
    mov [es:bx+di-24561], ah
    int 0x60
    int 49
    dw 0x8D5
    jmp word 0xA000:b72
    times 10 db 0xCC
b72:
    mov bx, x144
    call bx
    jmp strict near x145
x144:
    mov bp, [di]
    cmp word [di+1], -16
    btr word [di+3126], 4
    add ecx, 0
    int 0x63
    ret
x145:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x9694
    mov si, 0x3694
    mov cx, 3
x146:
    mov word [si+4], 0x55
    mov al, [di+4]
    add di, 4
    add si, 4
    dec cx
    jnz strict near x146
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xCCF0
    pop sp
    push edi
    pop ebp
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push word [ss:si+13928]
    pop word [di+12270]
    mov esi, 0x8691
    mov edi, 0xBE70
    mov ecx, 100
    a32 rep lodsd
    js short x147
    mov ah, [si-128]
x147:
    mov ecx, 0xACEC
    mov esp, ecx
    enter 0, 0
    mov [ds:bp+si-32387], edx
    leave
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    neg dx
    jecxz x148
    mov [word 48752], bl
x148:
    int 49
    dw 0x8D5
    jmp word 0x8000:b73
    times 8 db 0xCC
b73:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    lea ebp, [word 47365]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    sub si, [es:di-3697]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x61
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x2CF1
    xchg sp, cx
    popaw
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    adc [esp+49133], ax
    push bp
    push bp
    call strict near x149
    jmp strict near x150
x149:
    sidt [dword 38545]
    mov [es:word 53247], bp
    ret 4
x150:
    int 49
    dw 0x8D5
    jz strict near b74 + 0
    jnz strict near b74 + 0
    times 14 db 0xCC
b74:
    jecxz x151
    adc [es:word 36865], ebx
x151:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    cmp cl, [ss:word 3312]
    sti
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [fs:word 12523]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 29
    bts word [dword 11508], dx
    int 49
    dw 0x1
b75:
    sti
    test bp, -4096
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    or cl, [es:bx-31988]
    add ebp, 0
    int 0x61
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fldz
    fstp st0
    js strict near x152
    mov [gs:bx-9740], bx
x152:
    int 49
    dw 0x8D5
    jmp strict near b76 + 0
b76:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [fs:bx-7172]
    setnp byte [bx+28742]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [edi], -37
    mov di, x153
    call di
    jmp strict near x154
x153:
    mov eax, 0x5698
x155:
    int 0x1
    times 3 db 0xCC
x156:
    ret
x154:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [bx+10652]
    mov bp, [eax-10658]
    sbb byte [bx+16], 108
    mov bx, 0x408F
    xlatb
    mov bx, x157
    call bx
    jmp strict near x158
x157:
    and [dword 9873], edx
    adc [es:word 49148], si
    lea ax, [esp+3619]
    ret
x158:
    int 49
    dw 0x8D5
    jmp word 0xA000:b77
b77:
    xor ebx, [ss:word 40180]
    cli
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    jz strict near x159
    mov [ss:dword 56564], bx
x159:
    int 49
    dw 0x8C5
b78:
    not bp
    mov bx, 0x9CF3
    xchg sp, bx
    push edx
    mov ebp, [bx-26226]
    jge strict near x160
    add edi, [bx]
    dec word [bx+14736]
    smsw word [bx+6542]
x160:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xB688
    mov si, 0xD680
    mov cx, 8
x161:
    xor [di+8], eax
    cmp [si+8], eax
    add di, 4
    add si, 4
    dec cx
    jnz strict near x161
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    add edx, 0
    int 0x60
    push bx
    call word [fs:bx+di+11597]
    jmp strict near x163
x162:
    sets dh
    mul word [word 46768]
    lea di, [esp-13243]
    ret 2
x163:
    mov di, 0x2D05
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [bx+di+31900]
    int 49
    dw 0x801
    jmp strict near b79 + 0
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b79:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, ebp
    aas
    mov si, x164
    call si
    jmp strict near x165
x164:
    mov di, [di-26231]
    mov ch, [bx-26227]
x166:
    mov [es:word 0xFFFF], bp
x167:
    ret
x165:
    sub [es:bx+25351], dx
    mov di, 0x2D01
    jcxz x168
    mov dx, [bx+124]
x168:
    movzx edi, word [esp-16379]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 2
    rcr bx, cl
    mov sp, 0xFFFF
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x169:
    ret
x170:
    mov sp, 0x9CEF
    cmp edx, [gs:word 36861]
    add ecx, 1
    int 49
    dw 0x8D5
    jmp strict near b80 + 0
b80:
    add sp, -20467
    pushaw
    popaw
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x62
    mov bp, [fs:word 20730]
    sti
    lgs eax, [fs:bp+12543]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    pushfd
    popfd
    int 0x60
    mov [bp-8579], ebx
    cwd
    int 49
    dw 0x8D5
    jmp word 0xB000:b81
    times 13 db 0xCC
b81:
    mov bp, [fs:bp+28933]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    aas
    imul di, [es:bp+24450], 24642
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    cmp cx, [ss:word 3344]
    mov edx, esi
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    pushfd
    popfd
    int 49
    dw 0x8D5
    push word b82
    ret
    times 12 db 0xCC
b82:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    sub ax, bx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [dword 50830], 32239
    int 0x60
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:bp+28806]
    fld1
    fldz
    fdivp st1, st0
    bts bp, 6
    mov dl, [word 13968]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [fs:word 20744]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:word 12556]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    sub bx, 2
    int 49
    dw 0x8D5
    jmp word [fs:word 28944]
b83:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lea cx, [word 30344]
    sti
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    js short x171
    mov cx, 0x8001
    mov dx, 0
    div cx
x171:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    not word [word 36480]
    mov di, x172
    call di
    jmp strict near x173
x172:
    mov cx, 7
    mov dx, 7
x174:
    div cx
x175:
    ret
x173:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fld tword [word 13968]
    int 49
    dw 0x0
    jmp strict near b84 + 0
b84:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ecx, ebx
    das
    shr word [dword 34447], 1
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    rol ax, 1
    cmp eax, -37
    int 0x63
    lea cx, [word 38544]
    int 49
    dw 0x8D5
    jmp strict near b85 + 0
    times 15 db 0xCC
b85:
    mov esp, [fs:word 12562]
    push word [word 37951]
    sar cx, 2
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xA693
    mov di, 0xEFF6
    mov cx, [fs:dword 12566]
    repe scasb
    sub bx, 4
    fisub dword [dword 42707]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    fdiv dword [es:si+6506]
    xor word [si-20481], 22
    and edx, [si+12]
    call word [fs:dword 28952]
    jmp strict near x177
x176:
    mov word [dword 42646], -117
    xor ah, [si+16]
    setno dl
    ret
x177:
    int 49
    dw 0x8C5
    jmp word [fs:dword 28954]
    times 16 db 0xCC
b86:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    pop word [word 42643]
    mov bl, [gs:dword 10960]
    mov esp, [fs:si-30071]
    pop word [si+12]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, [dword 9874]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    cmp esi, edx
    aas
    shr edx, 5
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0xC5
    jz strict near b87 + 0
    jnz strict near b87 + 0
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
b87:
    lea esp, [esp-8]
    mov [es:si+22896], di
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0xADA8
    les dx, [fs:si-13683]
    fnclex
    fldcw word [fs:eax+eax*4-217892]
    fldpi
    fldpi
    fmulp st1, st0
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    dec byte [si+16]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    xor word [si], -62
    fwait
    fstp st0
    fnclex
    fldcw word [fs:si-13677]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    sub cx, 4
    int 49
    dw 0x8D5
    jmp word far [fs:si-21865]
    times 9 db 0xCC
b88:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x178
    test bh, ah
x178:
    ror ah, 2
    mov ds, word [fs:dword 4398]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push esp
    pop edx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edi, -89
    int 0x62
    jns short x179
    mov word [gs:si+29727], 959
x179:
    int 49
    dw 0x8D5
    jmp strict near b89 + 0
    times 15 db 0xCC
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b89:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    sbb bp, -4096
    xchg ebx, [es:si-13995]
    mov di, 0xA694
    push word 0xC000
    pop ss
    mov sp, 0x1FFE
    pushaw
    popaw
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    jbe strict near x180
    xadd [si+11595], ch
x180:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xB3DF
    mov di, 0xAFF3
    mov cx, [fs:edx-35783]
    rep movsw
    movzx ebp, word [word 46075]
    pushad
    popad
    int 49
    dw 0x8D5
    jmp strict near b90 + 0
    times 10 db 0xCC
b90:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    rol bx, 1
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xC3D8
    mov di, 0x53D0
    mov cx, 40
x181:
    mov [di], al
    add si, 12
    add di, 16
    dec cx
    jnz strict near x181
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, 0
    int 0x60
    mov [edx-42602], si
    shl edi, 1
    mov [si+1], dx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [ss:si-17944]
    mov dx, 0x80
    frstor [es:si-17960]
    mov di, 0x7F90
    mov cx, 27
    mov eax, 0x80
    rep stosd
    int 49
    dw 0x8C5
    jmp strict near b91 + 0
    times 23 db 0xCC
b91:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xFFFF
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [gs:si-22832], 89
    mov dx, 0x33E0
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xC400
    pop ds
    rol word [si+64], 1
    xor eax, [ds:edx+37340]
    fnclex
    fldcw word [fs:si+19325]
    fldpi
    fldpi
    fmulp st1, st0
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    fstp st0
    fnclex
    fldcw word [fs:si+19330]
    cli
    lea ebp, [si+6728]
    int 49
    dw 0x8C5
    mov bp, b92
    jmp bp
b92:
    cmp ebp, ebp
    lahf
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x182:
    xchg bh, [ss:dword 0x80000000]
x183:
    shld dword [di-14923], ebp, 14
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    not di
    int 49
    dw 0xC5
    jmp word 0xB000:b93
b93:
    lea dx, [edx-13278]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    sti
    cmp ebp, ebp
    cli
    sti
    mov byte [si-26041], 114
    int 49
    dw 0x8D5
    jmp word 0xA000:b94
b94:
    push word [edx+62]
    pop word [si-1465]
    mov si, 0x9D87
    mov di, 0x1FEF
    mov cx, 0
    rep stosw
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x1FEE
    push dx
    call strict near x184
    jmp strict near x185
x184:
    mov cx, 0x1
    mov dx, 0
    div cx
    cmp eax, edi
    int 0x60
    sub bp, 122
    ret 2
x185:
    mov ecx, 3
    rcr si, cl
    sbb [di+16], cl
    int 49
    dw 0x8D5
    jmp word 0x9000:b95
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b95:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x7001
    mov edi, 0xAFEF
    mov ecx, 0
    a32 rep movsb
    fst qword [word 28677]
    pop ax
    pop si
    pop bx
    add dx, dx
    mov bx, [fs:di+24909]
    or bh, dh
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 3
x186:
    push dword [ss:di-28659]
    times 3 db 0xCC
x187:
    mov sp, 0x2002
    int 49
    dw 0x8C5
    jmp strict near b96 + 0
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
b96:
    mov cx, [fs:ecx+28993]
    mov [word 15225], bx
    sub bp, dx
    dec di
    fnsave [ecx+8256]
    frstor [di-4030]
    mov di, 0xE020
    mov cx, 27
    mov eax, 0x80
    rep stosd
    int 49
    dw 0x8D5
    jmp word far [fs:di+28857]
b97:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    jz strict near x188
    mov di, 0xAFF2
    mov [ss:word 4094], di
x188:
    lds bx, [fs:word 29004]
    neg word [es:bx+24559]
    push word 60
    add bp, [es:bx-13445]
    mov cx, 1
    ror word [ss:bx+10936], cl
    cmp bh, [esp-4092]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [es:bx-8216], cx
    sbb ax, [bx+2]
    int 49
    dw 0x8D5
    jmp word far [fs:bx+20816]
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b98:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fstp dword [dword 64]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x189:
    mov dword [es:word 0xFFFF], 5
x190:
    movzx edx, word [bx+19132]
    fnclex
    fldcw word [fs:bx+4436]
    fldz
    fldz
    fdivp st1, st0
    mov dx, 0xAFEF
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x86C
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    xchg dh, [dword 2156]
    fild dword [ds:bp-27764]
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bx+29015]
    mov edi, 0x2
    int 49
    dw 0x8D5
    jmp word 0xB000:b99
    times 6 db 0xCC
b99:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    movzx esi, word [ds:bp+16972]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    or cx, 0x2000
    bsr di, cx
    mov di, [fs:bx+4441]
    dec dx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, edi
    int 0x63
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    bt word [esp-6033], 1
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    test ebx, 1836982148
    xor esi, [di+9538]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    popaw
    push ax
    push dx
    call strict near x191
    jmp strict near x192
x191:
x193:
    in ax, dx
x194:
    ret 4
x192:
    int 49
    dw 0x8C5
    jmp strict near b100 + 0
b100:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    mov si, [esp]
    cmp [word 19135], dl
    int 0x62
    xor bx, [word 23230]
    jno strict near x195
    mov cx, 0x9AEF
    mov dx, 0
    div cx
x195:
    int 49
    dw 0x0
    jmp word far [fs:word 4443]
b101:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov dh, [es:word 12270]
    neg dword [dword 21355]
    mov [es:esp+26325], edx
    mov sp, [fs:word 29023]
    push dx
    pop dx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    sbb bx, [word 31423]
    mov bp, 0xA006
    mov sp, bp
    lea esp, [esp+1]
    push bp
    mov bx, x196
    call bx
    jmp strict near x197
x196:
    mov si, [fs:bp+29019]
x198:
    pop word [ds:word 0xFFFF]
x199:
    ret 2
x197:
    call strict near x200
    jmp strict near x201
x200:
    db 0xD5, 0xE6
    pop dx
    jmp dx
x201:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mul dword [ss:si+31267]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [ds:bp+24574]
x202:
    db 0x66, 0xE9
    dd 0x25D77
    times 6 db 0xCC
x203:
    int 54
    fld tword [es:bp-27885]
    int 49
    dw 0x801
    jmp strict near b102 + 0
    times 9 db 0xCC
b102:
    mov si, 0xAB0
    mov di, 0x7FF0
    mov cx, 3
    rep movsd
    mul eax
    fnstcw word [ds:bp+si-20490]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fmulp st1, st0
    and bx, [esp-129]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:bp+si-2736], bp
    sbb [ds:bp-8190], ax
    cli
    sti
    int 49
    dw 0x8D5
    jmp word 0x8000:b103
    times 21 db 0xCC
b103:
    movzx edi, word [dword 2620]
    mov di, 0x7001
    xchg sp, di
    lea esp, [esp+2]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x1AB1
    mov di, 0x5AC0
    mov cx, 5
x204:
    xor [bx+1], eax
    fild dword [bx+1]
    fistp dword [di-4]
    add bx, 4
    add di, 4
    dec cx
    jnz strict near x204
    sti
    fild dword [di-10495]
    int 49
    dw 0x8D4
    push word b104
    ret
    times 12 db 0xCC
b104:
    mov sp, 1
x205:
    push ebp
x206:
    mov sp, 0x7003
    mov dx, 0x8FF8
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    jns short x207
    add ax, [dword 6855]
x207:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lock xadd [ds:bp+di-24600], ebp
    int 49
    dw 0x8D5
    jmp word far [fs:dword 29030]
b105:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    ficomp word [di+16364]
    mov [bx+di-23252], cx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, [fs:dword 29034]
    push bx
    sti
    jl short x208
    mov bx, [fs:esp-3735]
x208:
    int 49
    dw 0x8D5
    jmp strict near b106 + 0
    times 14 db 0xCC
b106:
    lgs ebx, [fs:si+18102]
    int 0x62
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 1
    rcl word [es:bx+si+29027], cl
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xC000
    mov es, di
    int 49
    dw 0x8D5
    jmp word far [fs:bx+di+18108]
b107:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    lea ecx, [bx+si-2748]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x209:
    neg dword [es:dword 0xFFFFFFF0]
x210:
    mov ax, x211
    call ax
    jmp strict near x212
x211:
    ret
x212:
    int 0x62
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x213:
    pop bx
    times 15 db 0xCC
x214:
    mov sp, 0x8004
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp strict near b108 + 0
    times 1 db 0xCC
b108:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x215:
    db 0x66, 0xE9
    dd 0x377BD
x216:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x328
    xlatb
    inc esi
    push dword 0xB003
    pop esp
    push dword 0x33D2
    popfd
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    shr word [ecx-1924], 1
    fnclex
    fldcw word [fs:bx+11862]
    fldpi
    fldpi
    fmulp st1, st0
    cmp cx, di
    int 0x62
    adc ebp, ebp
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 0x63
    fchs
    fstp st0
    fnclex
    fldcw word [fs:ebx+11864]
    int 0x62
    pushaw
    popaw
    mov ecx, [di+17064]
    cli
    int 49
    dw 0x8D5
    jmp word far [fs:bx+3674]
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b109:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    bswap ebx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    cmp word [bx], -108
    or bx, dx
    mov dx, x217
    call dx
    jmp strict near x218
x217:
x219:
    db 0x66, 0xE9
    dd 0x2D1DA
    times 18 db 0xCC
x220:
    mov bx, 0xD33E
    mov ax, 0x0
    lea di, [bx-25752]
    pop dx
    jmp dx
x218:
    movzx eax, word [bx+di+11590]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    xor bl, [es:ebx*4+1609655048]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    adc cx, [ss:di-11941]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fxam
    fnstsw ax
    and ax, 0xFDFF
    int 49
    dw 0x8C5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xBD1CB, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xBE5F3, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xBD9B9, 0xFFFFF, 0xF2, 0xC
    DESC 0xD3A22, 0xFFFFF, 0xF3, 0xC
    DESC 0x9EED3184, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0xCA1A6, 0xFFFFF, 0xF2, 0xC
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
    DESC 0xC0000, 0xFFFF, 0xF3, 0x0
    DESC 0xD0000, 0xFFFF, 0xF2, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF2, 0x0
    DESC 0xE0010, 0xFFFF, 0xF2, 0x0
    DESC 0xC8000, 0xFFFF, 0xF3, 0x0
    DESC 0xC0031, 0xFFFF, 0xF3, 0x0
    DESC 0xE0000, 0xFFFF, 0xF3, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
fttab:
    dw x14, x15
    dw x20, x21
    dw x22, x23
    dw x24, x25
    dw x26, x27
    dw x29, x30
    dw x32, x33
    dw x35, x36
    dw x40, x41
    dw x52, x53
    dw x58, x59
    dw x60, x61
    dw x69, x70
    dw x79, x80
    dw x82, x83
    dw x87, x88
    dw x91, x92
    dw x99, x100
    dw x101, x102
    dw x109, x110
    dw x113, x114
    dw x120, x121
    dw x129, x130
    dw x131, x132
    dw x134, x135
    dw x136, x137
    dw x155, x156
    dw x166, x167
    dw x169, x170
    dw x174, x175
    dw x182, x183
    dw x186, x187
    dw x189, x190
    dw x193, x194
    dw x198, x199
    dw x202, x203
    dw x205, x206
    dw x209, x210
    dw x213, x214
    dw x215, x216
    dw x219, x220
ktab:
    times 32 db 0
    dw 0xED96
    dd 0x6008
    times 1 db 0
    dw 8
    dw 0x3FFD
    times 2 db 0
    dw 0x37B
    dw 0x37F
    times 3 db 0
    dw 0xB18
    dw 0xB24
    dw 33
    dw b8
    dw 0x6001
    dw 0xD4F2
    dd 0xB9C
    times 2 db 0
    dw b14
    dw 0x8000
    dw 0xB7F
    times 4019 db 0
    dw 0xB001
    dw x18
    times 3 db 0
    dw 0xC6E7
    dw b21
    dw 0x7F
    dw 0xEFFE
    dw 0x2FFE
    dw 0xD82B
    dw 0xAFFE
    times 3 db 0
    dw 0x6D58
    times 1 db 0
    dw 0x2D4C
    dw 0x8AFA
    dd 0xD002
    dd 100
    dd 199
    times 3 db 0
    dw b33
    dw 0xA000
    times 2 db 0
    dw 0x37E
    dw 0x37F
    times 2 db 0
    dw b35
    dw 0x8000
    dw 0x37B
    dw 0x37F
    dw 0x4200
    dw 0x42F0
    dw 0xC000
    times 1 db 0
    dw 0xD000
    dd 0x5FE0
    dw b39
    dw 0xA000
    dd 0x4ED1
    dw 0xC682
    dw 3
    times 1 db 0
    dw b44
    times 3 db 0
    dw 0xB7F
    times 1 db 0
    dw x72
    dw 0xA1CA
    times 3 db 0
    dw 0xC800
    dw 0x3004
    times 2 db 0
    dw 9
    dw 0x37E
    dw 0x37F
    times 3 db 0
    dw 0x37E
    dw 0x37F
    times 2 db 0
    dw 0x37E
    times 2 db 0
    dw 0x37F
    dw 100
    dw 199
    dw x89
    dw 100
    dw 199
    times 2 db 0
    dw b53
    dw 0xA000
    dd 0xF062
    dw 0xD7FE
    times 1 db 0
    dw 0x0
    dw 0xC000
    times 3 db 0
    dw x97
    dd 0x82AC
    dw 0xEA86
    dw b58
    dw 0x8000
    dw x104
    dw 0x6000
    dw 0xA698
    dw 0xF000
    dd 0x5D52
    dw 0xC800
    dd 0x5DEA
    dw 0xEFFF
    times 2 db 0
    dw 0xFFFF
    times 1 db 0
    dw x127
    times 2 db 0
    dw 0x57D4
    dw 0xC000
    dw 0xC031
    times 2 db 0
    dw 0x7CF8
    dd 0x2698
    times 2 db 0
    dd 0x8BC0
    dw b70
    dw 0xB000
    times 3 db 0
    dw 0x2282
    dw 0x9FF8
    dw 0x2CF4
    times 3 db 0
    dd 0x2D00
    times 2 db 0
    dw x162
    times 2 db 0
    dw 0xFFFF
    times 2 db 0
    dd 0xBB94
    dw 0xD755
    dw 0x80
    dw 0x37B
    dd 0x6690
    dw 0x37F
    times 2 db 0
    dw b83
    dd 0xCCEC
    dw 9
    dw x176
    dw b86
    dd 0xFD00
    dw 0xB692
    dw 0xC001
    dw 0x35F
    dw 0x37F
    times 2 db 0
    dw b88
    dw 0x8000
    dw 0xD1C2
    times 3 db 0
    dw 8
    dw 0x35F
    times 3 db 0
    dw 0x37F
    dw 0x3D8D
    times 3 db 0
    dw 0x7FF0
    times 2 db 0
    dw b97
    dw 0xB000
    times 3 db 0
    dw 0x0
    dw 0xD554
    dw b98
    dw 0x8000
    dw 0x37E
    times 1 db 0
    dw 0x37F
    dw 0xDAC0
    dw b101
    dw 0xA000
    dw 0x5000
    dw 0xA008
    times 1 db 0
    dw 0xF7F
    dw b105
    dw 0x9000
    dw 0x8006
    times 1 db 0
    dw 0x5371
    times 3 db 0
    dd 0xABC
    dw 0xD813
    dw b107
    dw 0x8000
    times 2 db 0
    dw 0x35F
    dw 0x37F
    dw b109
    dw 0xB000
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
    mov dword [NGDT + 0xEC], 60416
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
    mov dword [NIDT + 51 * 8 + 4], 0x0000EF00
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
    mov ecx, 72
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, KPHY
    mov ecx, 1122
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0xE5CC6047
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
x221:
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
    jb x221
    mov edi, 0xC0
x222:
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
    jb x222
    mov edi, 0xE0
x223:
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
    jb x223
    mov edi, 0xF0
x224:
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
    jb x224
    mov edi, 0x27
x225:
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
    jb x225
    mov edi, 0x28
x226:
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
    jb x226
    mov edi, 0xF8
x227:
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
    jb x227
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xC000
    push dword 0xEFFE
    push dword 0xD94B
    push dword 0xC000
    push dword 0xE000
    push dword 0x8000
    push dword 0x20302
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
