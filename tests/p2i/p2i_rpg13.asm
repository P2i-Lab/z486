; p2i_rpg13: random 32-bit and 16-bit code of level 3 whose pages keep vanishing, 13 of 21: every block's registers, flags and memory. The words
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
; h_dp: random level 3 code under demand paging (mkrand6.py ): seed 36, 110 blocks, at most 11 pages there
VHCS  equ 0x10000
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
NFT   equ 37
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
    times ((0x1000 - 45 - ($ - $$)) & 0xFFF) nop
s0:
    mov edx, 0x145000
    mov eax, 0x145010
    mov edi, 0x148FF8
    movzx edx, byte [ds:edi-14847]
    push esi
    pop edx
    mov edx, [ds:eax+16360]
    mov edi, 0x15AFFF
    mov edi, [ds:eax+3955]
    mov esi, 0x145050
    imul edx, [ds:esi+85933]
    mov edi, [ds:esi+85933]
x1:
    mov eax, strict dword 0xFFFF
x2:
    mov edi, strict dword 0x14BB72
    ret
    times ((0x1000 - 52 - ($ - $$)) & 0xFFF) nop
s1:
    mov edx, 0x15D97C
    mov ecx, 0x15D97C
    mov esi, 0x14FFF9
    mov eax, [ds:esi+55683]
    mov esi, [ds:esi+28671]
    mov esi, 0x15D988
    movzx ecx, byte [ds:edx-92539]
    mov esi, [ds:esi-108582]
    sub eax, [ds:edx+132]
x3:
    mov ecx, strict dword 0x148D96
x4:
    mov esi, strict dword 0x149A5B
    ret
    times ((0x1000 - 3 - ($ - $$)) & 0xFFF) nop
s2:
    mov ebx, 0x14B7F6
    mov eax, 0x14B7F7
    mov esi, 0x14B7F7
    mov eax, [ds:ebx+6791]
    mov esi, [ds:esi-1]
    add edx, [ds:ebx-30713]
    sub eax, [ds:ebx-30710]
    mov eax, [ds:ebx+64]
    push eax
    pop esi
    mov esi, [ds:ebx+0]
    mov ebx, 0x14B7FA
    mov eax, [ds:ebx-6141]
x5:
    mov eax, strict dword 0x14B80A
x6:
    mov esi, strict dword 0x14D7FD
    ret
    times ((0x1000 - 32 - ($ - $$)) & 0xFFF) nop
s3:
    mov ebp, 0x15A7F0
    mov eax, 0x154FF8
    mov esi, 0x153020
    xor esi, [ds:esi-24608]
    mov edi, [ds:eax+22392]
    mov esi, [ds:eax+32773]
    mov edi, [ds:ebp-22396]
    xor eax, [ds:ebp-2036]
    sub esi, [ds:ebp-73728]
    mov esi, [ds:ebp+16]
    mov esi, [ds:ebp-128]
x7:
    mov eax, strict dword 0x156FF9
x8:
    mov esi, strict dword 0x154C93
    ret
    times ((0x1000 - 40 - ($ - $$)) & 0xFFF) nop
s4:
    mov edi, 0x145FFE
    mov eax, 0x146006
    mov ebp, 0x146082
    push ebp
    pop ebx
    mov edi, [ds:eax+18410]
    add eax, [ds:eax+124]
    mov ebx, [ds:ebp+102266]
    movzx edi, byte [ds:ebp+4]
    push edi
    pop ebx
    mov edi, [ds:ebp+3]
x9:
    mov eax, strict dword 0x1
x10:
    mov ebp, strict dword 0x966B
    ret
    times ((0x1000 - 14 - ($ - $$)) & 0xFFF) nop
s5:
    mov ebx, 0x141000
    mov eax, 0x15AFF8
    mov ecx, 0x155008
    xor ebx, [ds:ecx-81796]
    xor edi, [ds:eax-85563]
    mov ebx, [ds:ecx+24684]
    push ecx
    pop edi
    movzx ecx, byte [ds:ecx-12]
    movzx edi, byte [ds:eax-110552]
    mov eax, [ds:eax+64]
    push ecx
    pop eax
    movzx edi, byte [ds:0x14D000]
    mov eax, [ds:0x153000]
    push edi
    pop ebx
x11:
    mov eax, strict dword 0x143008
x12:
    mov ecx, strict dword 0x15E004
    ret
lstart:
BITS 32
b0:
    inc ebx
    inc ebx
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [gs:esp-200700], 971519860
    call strict near s0 + 0
    add dword [ds:0x120001 + x1], 0x13E7F1
    int 50
    call strict near s0 + 0
    neg word [ds:esi*4-3944776]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cmp esi, eax
    add esp, -20479
    lea esp, [esp-4]
    lfs ecx, [ds:eax*4-3817376]
    xor dword [es:0x130001 + x9], 0x3
    int 50
    call strict near s4 + 196608
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    aad
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0xC4
    push dword 0xAB
    push dword b1
    retf
    times ((((0x1000 - 30 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 30 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b1:
    push word 0xB7
    pop fs
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    ror bp, 1
    shl dx, 1
    mov esp, [esi+323542]
    push eax
    pop edi
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x13
    jmp strict near x14
x13:
    verw word [esi+323546]
    ret
x14:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xAF
    lar eax, esi
    mov esi, 0x14B000
    mov edi, 0x145002
    mov ecx, 2
    std
    a32 gs rep movsd
    cld
    lea bx, [si-20412]
    int 49
    dw 0x8C5
    jmp word 0xB3:b2
b2:
    sbb word [fs:di+24634], 25
    jno short x15
    mov [fs:di+24640], bl
x15:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [ecx+1663023]
    jge short x16
    mov cx, 0x5FF8
x16:
    mov si, [fs:bx+si-32756]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    or dx, 0x2000
    bsf ax, dx
    int 49
    dw 0x40
    jmp dword 0xBB:b3
b3:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    fldl2e
    fdiv dword [es:edi+57350]
    fld qword [fs:bx+di-24570]
    o16 fnsave [fs:bx+32752]
    mov bp, 0x1FFC
    o16 frstor [fs:bx+di+12278]
    mov edi, 0x14DFEC
    mov ecx, 27
    mov eax, 0x8CDEBD20
    a32 rep stosd
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    inc eax
    int 49
    dw 0x8D4
    jmp strict near b4 + 0
b4:
    jo short x17
    cmp ebx, -112
    sbb [fs:bx-32676], dx
x17:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [gs:ecx+1347582], -103
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x14F7F0
    cmp ecx, eax
    sbb di, [fs:bx+di+2128]
    pop dword [ebx+23029]
    fnclex
    fldcw word [dword 1654833]
    fldz
    fldz
    fdivp st1, st0
    adc cx, 124
    lea ebx, [bx+30800]
    sub di, bp
    fldcw word [ds:ebx*2+1580979]
    fstp st0
    fstp st0
    fnclex
    fldcw word [ebx+1626101]
    sub di, dx
    int 49
    dw 0x8D5
    mov si, b5
    jmp si
    times 18 db 0xCC
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b5:
    jcxz x18
    mov [ss:ebx+1351616], dx
x18:
    mov [fs:bx-29739], bx
    mov cl, 2
    shl dl, cl
    push dx
    push cx
    mov si, x19
    call si
    jmp strict near x20
x19:
    mov [ebx+ebx*4+1247358], dx
    mov di, 0xB5
    sub ax, [ebx+1355712]
    ret 4
x20:
    mov ebp, [ebx+1339324]
    mov di, 0x5DAB
    xchg si, [fs:bx+di+25172]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [ss:dword 1638455]
    pushad
    mov eax, 2147483648
    popad
    lea si, [ebx+1363579]
    int 49
    dw 0x8D5
    jmp word 0xA3:b6
    times 22 db 0xCC
b6:
    mov [ebx+1392808], di
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x47
    mov es, si
    mov edx, 45
    bts dword [gs:edx+1400785], edx
    xor dl, bh
    lea di, [bx+17616]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    popad
    lock xor [ebx+ebx*2+1306433], al
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int3
    mov esi, 0x146003
    mov edi, 0x1848A
    mov ecx, 64
    a32 rep stosw
    int 49
    dw 0x8C5
    jmp strict near b7 + 0
b7:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov bl, [es:word 25883]
    mov edx, 0x157F8F
    fstp tword [gs:dword 1408907]
    push edi
    mov edx, 0x157F0F
    push edx
    call word far [ss:esi+323580]
    inc edx
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push ecx
    mov edi, 0x157F0C
    push edi
    call dword 0xDB:0x224CD96E
    fnstenv [es:si-15109]
    fldenv [fs:si-16337]
    mov di, 0x24FE
    mov cx, 7
    mov eax, 0x7FFFFFFF
    rep stosd
    mov eax, 0x174FE0
    mov esp, eax
    lea esp, [esp+4]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    aas
    jc short x21
    mov ch, [dword 1408786]
x21:
    int 49
    dw 0x11
    push word 0x3A46
    push word 0xAB
    push word b8
    iretw
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b8:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 180
    bound si, [gs:edi+256745]
    lea ecx, [di+32751]
    aaa
    or [edx+6368], cx
    str word [esi+edi*8-10988147]
    call word [gs:edx+233719]
    jmp strict near x23
x22:
    neg word [fs:edx*4-5524448]
    pop di
    jmp di
x23:
    int 49
    dw 0x8D5
    jmp word [esi+ecx*8+18189]
b9:
    dec word [fs:esi-1192020]
    mov bp, [edx+4]
    lgs ebp, [ecx+1616642]
    push ebp
    push dword 0x14AFFD
    call word 0x10F:0x7A43
    imul dx
    int 49
    dw 0x801
    jmp word far [ebp+258173]
    times 4 db 0xCC
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
b10:
    mov [esi+102222], dh
    mov byte [fs:bp+16798], 19
    lea eax, [ebp]
    mov cx, 1
x24:
    mov dword [ds:esi*4-3803872], 503435283
    add ebp, 0
    loope x24
    push bx
    call dword far [esi+339809]
    jmp strict near x26
BITS 32
x25:
    mov edi, 0x151FF8
    retf 2
BITS 16
x26:
    push word 0xA7
    pop es
    push bx
    pop di
    mov [esi+115274], bx
    bswap ebx
    int 49
    dw 0x8D5
    jmp word 0xBB:b11
    times 4 db 0xCC
b11:
    int 53
    movzx edi, cx
    mov ebp, 0x174FE8
    db 0x66
    enter 8, 3
    db 0x66
    leave
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lfs bx, [esi+356199]
    test [fs:bp+si-28505], di
    mov di, [esi+esi*4-4903781]
    fnclex
    fldcw word [ebp+139324]
    fld1
    fldz
    fdivp st1, st0
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    xor si, 4
    inc byte [fs:bp+di-24218]
    fstp st0
    fstp st0
    fnclex
    fldcw word [ebp+139326]
    mov di, [ss:dword 1667112]
    int 49
    dw 0x8D5
    jmp dword far [es:dword 340011]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b12:
    seta byte [eax-86404]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x27 + 0
    jmp strict near x28
x27:
    mov cx, [esi+356225]
    mov [esp-204769], ebp
    ret
x28:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    movzx dx, byte [ss:ebp+ebp*8-12381994]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [ds:0x120001 + x10], 0xFDAB
    mov word [ds:0x120001 + x10 + 2], 0x15
    int 50
    call strict near s4 + -65536
    cli
    mov ebx, 0x15AA06
    xlatb
    sti
    cdq
    int 49
    dw 0x0
    push dword b13 + 0x30000
    ret
    times 8 db 0xCC
b13:
    xor ecx, 4096
    xor si, 4096
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [ebp+1]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    les ebp, [ebp+201353]
    rol dword [esi+32123], 1
    push word 0xF
    o16 pop fs
    mov cx, 0x4004
    sbb [ds:esi*2-1261916], ecx
    mov ebx, 0x15B890
    int 49
    dw 0x8D5
    push dword 0x3A96
    push dword 0x53
    push dword b14 + 0x20000
    iretd
b14:
    mov esi, 0x158FFF
    mov edi, 0xE9F2
    mov ecx, 7
    rep stosw
    enter 16, 0
    leave
    mov [ebp+36866], dx
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    adc [fs:edi*4-133127], ebx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0x89F0
    mov ecx, 7
    mov dx, 0x34F
    rep insb
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 3789
    bt word [1351682], ax
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fst dword [es:ebx-1392278]
    mov [esp-122860], eax
    mov eax, 0x148FF0
    mov ecx, 2
x29:
    add [ebx-34960], ebx
    xor dl, [edi+ebx*4-4353071]
    adc ebp, [edi+eax*8-9488763]
    loop x29
    sub eax, [gs:ecx-2146060272]
    int 49
    dw 0x8D5
    jmp dword [edi+1607235]
b15:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x15C001
    mov [ds:0x120001 + x3], ebx
    call strict near s1 + -65536
    push esi
    pop esi
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [edx-117108]
    fild word [edx]
    fscale
    fstp st1
    fstp tword [ebx+64]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x6F
    lsl ebx, ebp
    mov esi, [ds:edx*8-10105221]
    inc ebx
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 2
    mov es, bx
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x30:
    cmpxchg [es:0], edi
x31:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x32:
    lock dec dword [es:4]
x33:
    ficom word [ss:edx-2711]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    mov di, 0xC085
    mov ecx, 9
x34:
    mov eax, [esp-147429]
    cmp edx, [edi+1343387]
    loop x34
    mov ebp, 0x152000
    mov esi, 0x149004
    mov ecx, 40
x35:
    mov al, [ebp+4]
    add eax, [ebp-4]
    add ebp, 8
    add esi, 4
    dec ecx
    jnz strict near x35
    imul dword [esp-143012]
    int 49
    dw 0x801
    mov edx, b16 + 0x0
    jmp edx
    times ((((0x1000 - 48 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 48 - ($ - $$)) & 0xFFF) : 0) nop
b16:
    shrd ebp, esi, 6
    cmp esi, 98
    jg strict near x36
    lahf
    mov esi, [ecx+edi*8+1008688]
    xor cl, [ss:ecx+1360306]
x36:
    add edi, 1
    mov ecx, 0x140000
    movzx ebp, cl
    push dword 0xF7
    pop es
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [ds:ecx+106493]
    cmp edx, 1057575808
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    rcr ecx, 7
    or ebp, 4
    or edi, edi
    mov edx, [edi+1355639]
    int 49
    dw 0x8C5
    push dword b17 + 0x30000
    ret
    times 23 db 0xCC
b17:
    fst dword [edi+1351538]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    add di, bx
    push ebx
    push dword 0x14CFFF
    call word far [1658943]
    mov ecx, 1
    rcl eax, cl
    movzx si, byte [ecx+1425399]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    cbw
    int 49
    dw 0x8D5
    jmp strict near b18 + 0
    times 21 db 0xCC
b18:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x15DFEE
    mov edi, 0xAFCE
    mov ecx, 8
    rep movsd
    call strict near s3 + -131072
    mov word [ds:0x130001 + x8], 0x488
    mov word [ds:0x130001 + x8 + 2], 0x14
    int 50
    call strict near s3 + -196608
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    sub eax, 16384
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    dec esi
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x37 + -65536
    jmp strict near x38
x37:
    mov ecx, 1
    shl si, cl
    mov ecx, 0x8001
    mov edx, 0
    div ecx
    cmp ch, [ss:ecx+1392727]
    ret
x38:
    jns short x39
    mov [fs:ebp-1358988], esi
x39:
    push esi
    pop ecx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    movzx edx, byte [esp-108530]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    shld word [ds:ebp*2-1449978], bp, 1
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x40:
    lmsw word [ebp+132]
    times 1 db 0xCC
x41:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    adc eax, eax
    db 0x66
    sldt bx
    int 49
    dw 0x8D5
    jmp dword far [ds:ebp*2-1179549]
    times 20 db 0xCC
b19:
    mov edx, [ebp+239705]
    mov ebp, 0x174FE4
    enter 4, 3
    and di, [ebp-193679]
    leave
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    bts dword [ebp-212226], 24
    and ebp, [edx+77496402]
    sub bp, di
    mov edi, 0x145004
    xchg esp, edi
    enter 4, 0
    mov [fs:edx+edx*2+228286707], edx
    leave
    jge strict near x42
    mov bx, [edx+77508692]
x42:
    mov esp, [edi+139370]
    int 49
    dw 0x8D5
b20:
    push dword [gs:edi+2147389500]
    pop dword [fs:edi*2-3018702]
    jnz strict near x43
    cmp edx, ecx
    lea ebp, [edx*4+305723704]
    cmp edx, [ebp-88044]
x43:
    push ebx
    call dword far [edi+122990]
    jmp strict near x45
x44:
    mov [ds:edi*8-10788648], ebx
    and [edi-102376], eax
    xor [gs:edx-2070032302], di
    retf 4
x45:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xor ecx, esi
    mov ecx, 0x7
    mov edx, 0
    div ecx
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    push edx
    mov ebp, 0x158A49
    push ebp
    call word far [esp+127070]
    movzx esi, word [ds:ebp*2-1414290]
    lock and word [edi-204774], 29
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [ds:ebp*4-4234907]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    btr ecx, 27
    int 49
    dw 0x1
    mov ebx, b21 + 0x20000
    jmp ebx
    times 11 db 0xCC
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b21:
    test [ds:ebp+edi*2-3084620], edx
    and esi, [esp-112055]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x174006
    enter 8, 4
    leave
    jns strict near x46
    adc edx, [ds:edi*4-4774814]
x46:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fist dword [ebp-102409]
    setnc byte [ebp-110600]
    mov [es:edi-1462296], esi
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [ss:edi-94182]
    bts dword [es:ebp*4-6090828], 2
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    not dword [ebp-188422]
    lock cmpxchg [ds:ebp-122884], eax
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [ds:edi+114811]
    int 49
    dw 0x8D5
    jmp dword [edi+139391]
    times 3 db 0xCC
b22:
    mov ebx, 0x156FF8
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 53
    imul di, [gs:ebx-2147475834]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [ss:ebp+ebx*4-5730281]
    mov word [gs:ebx+2147467270], 15432
    mov [ebx+124], ebp
    movzx ebx, byte [ebx+ebp*2-3132993]
    push dword 0xB
    push dword 0x0
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x47:
    retf
x48:
    add esp, 8
    int 49
    dw 0x8D5
    jmp strict near b23 + 0
    times 18 db 0xCC
b23:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    ja strict near x49
    lea eax, [ebp*2-1646602]
x49:
    xor edi, [ebp-146312]
    dec ecx
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push ecx
    pop esi
    xchg cx, [ebp-149526]
    int 49
    dw 0x8D5
    mov eax, b24 + 0x20000
    jmp eax
    times 18 db 0xCC
b24:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ds:0x120001 + x10], 0x80
    int 50
    call strict near s4 + -65536
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x50:
    xadd [es:dword 0x80000000], ecx
x51:
    call strict near s2 + 0
    push edi
    call dword 0xF3:x52 + 0x30000
    jmp strict near x53
x52:
    cmp edx, ebp
    sbb ebp, edi
    adc ecx, -114
    push bx
    mov si, [ebx+165882]
    pop cx
    mov edi, 0x148FF9
    retf 4
x53:
    cmp eax, [edi+90115]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, 0x14D000
    push esi
    pop edi
    pushfd
    popfd
    int 49
    dw 0x8D5
    jz strict near b25 + 65536
    jnz strict near b25 + 65536
    times 4 db 0xCC
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
b25:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    fistp qword [1357814]
    mov edx, [ebx+edi*4-5431269]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0xEFCD
    mov ecx, 2
    mov dx, 0x30C
    rep insb
    faddp st1, st0
    add ebx, -4096
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sub edi, 1
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0
x54:
    div ecx
x55:
    lea edi, [edi-36859]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ebx-18426], edx
    int 49
    dw 0x0
    jmp dword [ebx+305261]
b26:
    lgs esi, [edi+1618072]
    mov esi, 0x158003
    mov edi, 0xCFD5
    mov ecx, [esi+233582]
    std
    rep stosb
    cld
    push word [ecx+1425400]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ax, cx
    pushfd
    popfd
    mov bp, [eax+292974]
    int 49
    dw 0x8D5
    jmp strict near b27 + 196608
    times 8 db 0xCC
b27:
    call strict near s5 + -196608
    pushad
    mov ebx, 1
    popad
    cmp ecx, -99
    jg strict near x56
    mov cx, 0x8001
    mov dx, 0
    div cx
x56:
x57:
    jmp dword 0x5B:0x0
x58:
    in al, 0x40
    mov [ds:esi*4-4227209], esi
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x3A92
    popfd
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi-53251], si
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near s0 + -196608
    cmp edi, eax
    jnz short x59
    mov al, [esi+132]
x59:
    int 49
    dw 0x8D5
b28:
    mov esi, 0x15A004
    mov ebx, 0x157FF0
    mov ecx, 17
x60:
    mov al, [esi+8]
    add eax, [esi+1]
    add esi, 8
    add ebx, 4
    dec ecx
    jnz strict near x60
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [1417352], ax
    fcomp qword [edi+56446]
    jl strict near x61
    imul edx, [esi-4239], 54
    mov [esp+67698], bl
x61:
    mov ecx, 0x159B32
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sub [esi+64], bx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jge strict near x62
    cmp edi, 1
x62:
    mov ebp, [1659002]
    fld tword [edi-15218]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    sub di, 4096
    int 49
    dw 0x8D5
    js strict near b29 + -196608
    jns strict near b29 + -196608
    times 22 db 0xCC
    times ((((0x1000 - 28 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 28 - ($ - $$)) & 0xFFF) : 0) nop
b29:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [edi+304396]
    fld1
    fldz
    fdiv st1, st0
    fld1
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [ds:ebx+241740]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    or dword [esi+3], 0x20000000
    bsf edx, [esi+edi*2-2709217]
    mov edx, [edi-33256]
    int 49
    dw 0x40
    mov edx, b30 + 0x30000
    jmp edx
b30:
    mov eax, [esi+64]
    add edx, 0
    adc dword [1318909], -20
    imul ecx, [1423599]
    bt dword [esi-22796], 4
    fbld tword [esp-9484]
    fstp st0
    mov bx, 0x16
    mov eax, [edi+4606]
    int 49
    dw 0x1
    jmp dword [edi+296208]
    times 4 db 0xCC
b31:
    int 54
    fistp word [ebx+12]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [fs:esi+esi*8-12670194]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push ecx
    mov ebp, [ds:ebp*2-1419978]
    pop edi
    jecxz x63
    sbb dword [es:esi-1376437], -64
x63:
    int 49
    dw 0x1
    jmp dword [fs:esi+esi*8-12403815]
    times 6 db 0xCC
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b32:
    mov [esi-41100], cl
    push word 0xD7
    o16 pop gs
    sub ebp, 13
    pushfd
    popfd
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near s4 + -65536
    cmpxchg [1396734], edx
    call strict near s3 + 0
    mov dword [ds:0x120001 + x8], 0x15DFFE
    call strict near s3 + 65536
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push edi
    pop ebp
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x64:
    mov eax, cr2
    times 4 db 0xCC
x65:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi], eax
    int 49
    dw 0x0
    cmp ebx, esi
    jz strict near b33 + 65536
    jnz strict near b33 + 65536
    times 3 db 0xCC
b33:
    sbb di, [1433597]
    cmp dword [eax-1], -69
    mov [eax+32773], ebp
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    dec esi
    lea esp, [esp-2]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    test [esi+esi*4-5734381], ecx
    mov cl, 1
    sar dword [ds:eax+24575], cl
    push word -87
    mov esi, 0x147FF8
    shl edi, 3
    int 49
    dw 0xC5
b34:
    mov eax, [ss:eax+124]
    mov edx, [ds:esi*8-9404352]
    push ecx
    push ebx
    mov ebx, x66 + 0x0
    call ebx
    jmp strict near x67
x66:
    mov [esi+esi*2-2687088], esi
    sbb dword [ds:esi*4-3946548], 1236217112
    ret 8
x67:
    push dx
    mov di, [es:esi-1290289]
    pop dx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [esi+124]
    int 54
    fistp word [esi+esi*2-2686960]
    call strict near s3 + -65536
    add si, cx
    int 49
    dw 0x8D5
    mov ebx, b35 + 0x30000
    jmp ebx
    times 10 db 0xCC
b35:
    lea cx, [eax-40954]
    int 54
    fld tword [1355939]
    mov gs, word [esp+295061]
    mov esi, 0x15C001
    mov ecx, 0
    mov dx, 0x31A
    rep outsd
    and ecx, 33
    rcr esi, 20
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 0xC086
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [1391203]
    pop dword [eax+1376118]
    int 49
    dw 0xC5
b36:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [1335289]
    sgdt [ds:eax+ebp*8-9984022]
    mov edi, [ebp+247972]
    int 49
    dw 0xC5
    push dword b37 + 0x10000
    ret
    times 15 db 0xCC
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
b37:
    call strict near s4 + 0
    mov [eax+1327106], ebx
    call strict near s4 + 131072
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    btc dword [ds:ebp*2+1322760], 17
    mov ebx, 0x145FFC
    mov ebp, 0x154FFC
    mov ecx, 40
x68:
    add [ebp-4], eax
    add ebx, 4
    dec ecx
    jnz strict near x68
    mov esi, 0x175001
    mov esp, esi
    int 49
    dw 0x8D4
    jmp strict near b38 + 0
b38:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x69 + -65536
    jmp strict near x70
x69:
x71:
    db 0xD4, 0
x72:
    dec dword [esp-192350]
    mov dl, [ecx+1421311]
    ret
x70:
    fbstp  [ebp+8]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    lea cx, [ebp+ebx*2-2670896]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    shld ebx, edi, 4
    mov ebx, [esi+131223]
    int 49
    dw 0xC5
    jmp dword far [ds:ebx*8-9735348]
BITS 16
b39:
    push word 0xF7
    pop ss
    mov sp, 0x8FD7
    cmp ecx, -75
    pushfw
    popfw
    push cx
    mov cx, [ecx+1327106]
    pop bx
    sub dx, -4096
    lea esp, [ecx+1523665]
    push ecx
    pop ecx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x15AFFD
    mov edi, 0xFFD2
    mov ecx, 3
    a32 rep lodsb
    shrd dword [ss:bx+si-4147], ebx, 1
    mov bp, [ebx+24572]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0xC5
b40:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    sub [ds:edi*2+1273950], edx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    js strict near x73
    adc word [gs:ebx*2-1369575], -51
x73:
    pop dword [ebx-7]
    adc edi, [esi-12296]
    int 54
    fild word [ds:ebx+4]
    int 49
    dw 0x8D5
    jmp word 0xA3:b41
    times 11 db 0xCC
    times ((((0x1000 - 37 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 37 - ($ - $$)) & 0xFFF) : 0) nop
b41:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jnz strict near x74
    mov bx, 3987
    btr word [ebx+41072], bx
    rol bp, 1
x74:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi], esi
    push bx
    call word [esi+245924]
    jmp strict near x76
x75:
    mov byte [ecx+1433600], 23
    mov cl, 2
    rcr byte [esi+esi*2-2842608], cl
    movsx esi, bl
    mov cx, 0x9F
    verr cx
    ret 2
x76:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xB7
    pop ds
    les bp, [dword 340198]
    cmp ebx, -115
    jle strict near x77
    lsl ebx, word [dword 348394]
    lock sbb [ds:bp-8082], bx
    mov edi, 0x9FD3
x77:
    int 49
    dw 0x8D5
    jmp dword 0xAB:b42
    times 11 db 0xCC
b42:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    test bp, 16384
    push word [ds:bp+114]
    int 54
    fild dword [ds:bp-8081]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x27
    pop gs
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [dword 348396]
    push dword 0x3A87
    popfd
    int 54
    fmul st0, st1
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    jnz short x78
    mov [dword 77672], bp
x78:
    mov dx, 0x2F
    mov ds, dx
    db 0x66
    enter 8, 0
    db 0x66
    leave
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [dword 1490944]
    int 49
    dw 0x8D5
    jmp dword 0xA3:b43
b43:
    push si
    push di
    call strict near x79
    jmp strict near x80
x79:
    mov si, 0x8000
    mov dx, 0x379
    in eax, dx
    xor bl, dh
    or dx, di
    ret 4
x80:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    push sp
    pop ax
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 7
    mov dx, 7
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x81:
    div cx
    times 18 db 0xCC
x82:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    shl si, 1
    jo strict near x83
    test cx, dx
    mov ax, 0xA001
x83:
    push ebp
    pop ebp
    bt word [dword 1503234], 0
    rcr esi, 1
    int 49
    dw 0x801
    mov dx, b44
    jmp dx
b44:
    imul bp, [dword 1497072], 62
    cmp edi, edx
    setl byte [fs:word 1]
x84:
    imul si, [ss:dword 0x80000000]
x85:
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    add di, [fs:word 57337]
    xchg di, bp
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    sub bl, cl
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    call word [ds:dword 1716401]
    jmp strict near x87
x86:
    movsx eax, byte [dword 1492976]
    sub di, 91
    mov dx, 0x6FFE
    mov dx, 0xC3
x88:
    mov fs, dx
x89:
    ret
x87:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x2475
    movsx ecx, word [dword 1441791]
    int 49
    dw 0x8D5
    jmp word [dword 1724595]
b45:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [fs:dword 101443], di
    adc dword [dword 1417216], 16
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    push cx
    mov di, x90
    call di
    jmp strict near x91
x90:
    mov bp, [gs:word 38711]
    mov si, 0x83
x92:
    mov fs, si
x93:
    mov cx, 0x3
    mov dx, 0
    div cx
    ret 4
x91:
    cdq
    mov word [dword 1486847], 21872
    int 49
    dw 0x0
    jmp word far [dword 1724598]
    times 7 db 0xCC
b46:
    add esi, 0
    jle strict near x94
    mov cx, [dword 1708218]
x94:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, ax
    int 54
    fistp dword [dword 1503224]
    int 49
    dw 0x8D5
    jmp dword far [fs:dword 344249]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
b47:
    fnstcw word [fs:word 12289]
    push word 23
    mov cx, 9
x95:
    mov [dword 1478655], al
    mov ax, [gs:word 45055]
    cmp word [fs:word 60551], 43
    loop x95
    movzx ebx, word [dword 1486847]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    add cx, -4096
    inc dword [dword 1499136]
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xEF
    pop es
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fldz
    fstp st0
    pushaw
    popaw
    fbld tword [dword 1480899]
    fstp st0
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fnsave [gs:word 61420]
    frstor [es:word 28652]
    mov di, 0x6FEC
    mov cx, 27
    mov eax, 0x8000
    rep stosd
    int 49
    dw 0x8D5
    jmp word 0xA3:b48
    times 19 db 0xCC
b48:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, 0x1583E5
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    adc di, -117
    mov bp, [edx+3091]
    cmp [ds:edx*2-1345483], bx
    mov [es:word 996], ebx
    int 49
    dw 0x8D5
    jmp strict near b49 + 0
    times 12 db 0xCC
b49:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    or ax, [edx+edx*2-2820042]
    fld dword [ss:word 33840]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 5
    ror byte [edx], cl
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [edx+edx*4-5317301]
    add ax, [gs:bx+16423]
    sub [es:bx+24906], ch
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    and di, [ss:bx-7919]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ss:bx-7912], ax
    push dword [es:bx+24902]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    jmp dword 0x63:b50 + 0x10000
    times 22 db 0xCC
BITS 32
b50:
    jnz short x96
    mov [ds:1487058], eax
x96:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0xBF
    pop gs
    fnclex
    fldcw word [edx+314595]
    fldz
    fldz
    fdivp st1, st0
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    lea edi, [ebx+134489]
    fxch st1
    fstp st0
    fstp st0
    fnclex
    fldcw word [ds:edi*4-4239126]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
x97:
    hlt
x98:
    ror ebp, 7
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [edi-28656]
    fstp st0
    fild word [edi-90105]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    rcl dword [edx+edx*4-5640080], 2
    mov es, word [ebx+355885]
    fild dword [edi+3]
    fxtract
    fstp qword [1487397]
    fstp dword [edx+64]
    int 49
    dw 0xC5
    jmp strict near b51 + 65536
b51:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    lea ecx, [edi-101936]
    inc word [edx+4]
    mov [edx+64571], edx
    adc esi, [ss:ecx-1376306]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [gs:edx+ebx*8-12186459]
    or eax, [ds:edi*8-10436544]
    sub esi, edi
    fsqrt
    mov esi, 0x159020
    mov edi, 0x51AB
    mov ecx, [gs:esi-1064389]
    std
    rep stosd
    cld
x99:
    jmp dword far [ebx+364083]
x100:
    int 49
    dw 0x8D5
    jmp dword 0xB3:b52
BITS 16
b52:
    fld st0
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xFFFF
    mov ax, 62
    btr word [fs:di-24971], ax
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xFFFF
    shld ax, dx, 1
    int 49
    dw 0xC5
    jmp strict near b53 + 0
    times 13 db 0xCC
b53:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ecx+edi*2+1285362], bx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 1
    ror dword [esi-1], cl
    o32 fnsave [fs:esi+ebx*8-12150009]
    mov cx, 0x61AA
    o32 frstor [dword 1490945]
    mov edi, 0x121B0
    mov ecx, 27
    mov eax, 0xFFFF
    a32 rep stosd
    mov cx, 20
x101:
    cmp [ds:edi+1417363], ah
    mov dx, [fs:di+24031]
    loopne x101
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    sar byte [ss:si-49], 6
    dec di
    int 49
    dw 0x8D5
    jmp word 0xAB:b54
b54:
    test si, -4
    mov [es:si+25131], ah
    mov word [esi+49145], 31347
    push ax
    push dx
    call word [dword 1708248]
    jmp strict near x103
x102:
    sbb ecx, edi
    test dword [fs:si+32767], 116
    mov edi, [ds:edi*4+1079190]
    setno byte [ss:si-78]
    ret 4
x103:
    mov edi, 0x80
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    call strict near x104
    jmp strict near x105
x104:
    mov cx, [esi+12787]
    ret 2
x105:
    sbb dx, cx
    mov ebx, 0x1662E8
    a32 xlatb
    push word [es:si-15200]
    pop word [es:bx+si+24880]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    lea ax, [edi+61705]
    int 49
    dw 0x8D5
    jmp dword 0x53:b55 + 0x10000
    times 13 db 0xCC
BITS 32
b55:
    movsx esi, byte [edi+1466984]
    movsx edx, word [1474560]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    and bp, bx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xF7
    o16 pop ds
    inc esi
    int 49
    dw 0x8D5
    jmp strict near b56 + 0
    times 17 db 0xCC
b56:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    test dword [ds:edi*4+11726], 123
    call strict near x106 + 0
    jmp strict near x107
x106:
    mov edx, [61389]
    setnp ah
x108:
    rcr word [ss:dword 0x18339], 3
    times 19 db 0xCC
x109:
    ret
x107:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    setc byte [61391]
    mov sp, 0xDFD7
    push edi
    mov ebx, [fs:edi+53121]
    pop eax
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    and eax, 16384
    sti
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    add bx, 2
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x110:
    ltr cx
x111:
    popaw
    jp strict near x112
    mov ebp, 0x15D7F0
x112:
    mov ecx, 0x15675E
    mov bx, 0xC7
    mov ss, bx
    mov sp, 0x7000
    int 49
    dw 0x8D5
    push dword 0xAB
    push dword b57
    retf
    times 8 db 0xCC
BITS 16
b57:
    mov ax, [gs:ecx-1316303]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x113:
    fild word [ds:word 0xFFFF]
x114:
    push word 0x67
    pop ds
    mov ebx, [es:bx-20244]
    mov di, [dword 68081]
    test byte [gs:ecx-1287633], 33
    mov dx, [ecx-1039507]
    pushaw
    popaw
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0x7004
    enter 32, 2
    leave
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push bx
    mov bx, [ecx-1170799]
    pop di
    movzx ecx, word [es:bp+429]
    in eax, 0x50
    int 49
    dw 0x8C5
    push dword 0x3A96
    push dword 0xBB
    push dword b58
    iretd
b58:
    mov bx, 0x7006
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    and bx, [ds:dword 28800]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [ds:bp+16]
    and bl, [dword 135649]
    add eax, ecx
    lfs edx, [dword 363213]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [ds:bp+8]
    fild word [es:bp-7766]
    fprem
    fstp st1
    fstp tword [ds:bp-120]
    lea esp, [esp-2]
    int 49
    dw 0x8D5
    jmp dword 0x53:b59 + 0x10000
    times 23 db 0xCC
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b59:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [edx-15567]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0xEB:0x1934AB37
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xB801
    mov edi, 0xA1AB
    mov ecx, 16
    std
    rep movsd
    cld
    or edi, 0x200000
    bsr eax, edi
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    push ecx
    push edi
    call dword far [ecx+ecx*4+355027]
    jmp strict near x116
x115:
    mov [ecx+23025], cl
    retf 8
x116:
    fninit
    int 49
    dw 0x40
    jmp strict near b60 + 0
    times ((((0x1000 - 35 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 35 - ($ - $$)) & 0xFFF) : 0) nop
b60:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0xFFFFE12B
    mov ecx, 33
    mov dx, 0x368
    insd
    cmp edi, 1
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    enter 16, 0
    mov [edi+54802], esi
    db 0x66
    leave
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x14B090
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    sldt di
    pushad
    mov eax, 128
    popad
    das
    cmp di, bx
    jg short x117
    add ebp, 4
x117:
    push word 0x27
    o16 pop fs
    mov edi, [ecx+363192]
    push word 0x47
    o16 pop gs
    int 49
    dw 0x8D5
    jmp strict near b61 + 0
    times 13 db 0xCC
b61:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    push word 32567
    call dword far [ds:esi*2+260955]
    mov ebx, 0x1AA7B
    xlatb
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ebx+edi*2-2826754], si
    mov dword [fs:ebx+ebx*8-880065], 20
    pushaw
    popaw
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    cmp esi, [edi+ecx*8-1361954]
    int 49
    dw 0x8D5
b62:
    push dword 0x3202
    push dword 0xC3
    push dword 0x0
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x118:
    iretd
x119:
    add sp, 12
    shrd eax, edi, 2
    fild word [ds:edi*2-2663304]
    mov di, 0xEF
    mov gs, di
    mov dword [ds:ebx-1], 15
    add ebx, 0
    aaa
    add edx, 0
    jg strict near x120
    mov esi, ebx
    aad
    sub ebx, 87
x120:
    mov edx, [edi+edi*8-11710073]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push esi
    test dword [ecx+76238], -24
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    add ebx, 1600469428
    lds edi, [ecx+363202]
    int 49
    dw 0x8D5
b63:
    mov ecx, edi
    mov edi, [es:ecx*8-11422067]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ax, bx
    and esi, [fs:ecx-1355112]
    mul ah
    mov bx, 0xA7
    mov ds, bx
    fdiv qword [ecx-1387880]
    or ax, 4096
    and eax, [gs:ecx-1394007]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    les edi, [ecx-1094752]
    int 49
    dw 0x8C5
    jmp dword 0xAB:b64
    times 16 db 0xCC
BITS 16
b64:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [di+124]
    call strict near x121
    jmp strict near x122
x121:
    lea dx, [edi-1269768]
    ret
x122:
    stc
    and dh, [es:ecx-13656]
    lea bp, [bx+di-12455]
    int 49
    dw 0x8C5
    jmp strict near b65 + 0
    times 14 db 0xCC
    times ((((0x1000 - 24 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 24 - ($ - $$)) & 0xFFF) : 0) nop
b65:
    fnstenv [bx+di-183]
    fldenv [gs:bx+di+32585]
    mov edi, 0x15AFF0
    mov ecx, 7
    mov eax, 0x8000
    a32 rep stosd
    fst qword [word 64053]
    pushaw
    popaw
    mov cx, 7
    mov dx, 7
x123:
    div cx
x124:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    test ax, 27
    and si, 4
    add si, 4096
    dec word [ds:bp+12172]
    int 49
    dw 0x8D5
    jmp strict near b66 + 0
    times 18 db 0xCC
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
b66:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x14001
    mov edi, 0x16DFFF
    mov ecx, 100
    a32 rep stosd
x125:
    mul word [ss:dword 0x10000]
    times 4 db 0xCC
x126:
    fild word [ds:bp+28672]
    jg short x127
    mov word [gs:di-8590], 14366
x127:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x128:
    mov [cs:dword 0x2BA7], ax
x129:
    mov ax, [dword 332033]
    mov cx, 1
    sar al, cl
    fcom dword [ds:bp+di-20879]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    mov cx, 0xFFFF
    int 49
    dw 0x8D5
    push word b67
    ret
    times 17 db 0xCC
b67:
    jp strict near x130
    and eax, [gs:bp+si-16353]
    mov ax, 31
    bt word [fs:ecx-20477], ax
    mov dx, 0x13
x131:
    mov es, dx
x132:
x130:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bp, di
    jz strict near x133
    adc cx, -4096
    mov [gs:bx+si+32733], dx
x133:
    push sp
    pop ax
    push cx
    push word 3412
    call dword far [edi-1142924]
    mov byte [bx+di+11722], 86
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    js short x134
    xor ax, 1
x134:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    call dword far [fs:edi+edi*2-4150178]
    jmp strict near x136
BITS 32
x135:
    mov ebp, 55
    bts dword [edi+ebp*4-1417835], ebp
    retf
BITS 16
x136:
    mov dx, 0x1B
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x137:
    mov es, dx
x138:
    push bx
    push word 17320
    call word 0xE3:0xD7E1
    int 49
    dw 0x8D5
    mov si, b68
    jmp si
    times 16 db 0xCC
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b68:
    cmp byte [di-11624], 38
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    int 52
    mov bx, bx
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    movzx edi, word [di+132]
    int 49
    dw 0x8D5
    jmp dword 0xF3:b69 + 0x30000
    times 15 db 0xCC
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b69:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [fs:ebp+ebp*2+73563]
    and si, si
    push esi
    push edx
    mov ebx, x139 + 0x30000
    call ebx
    jmp strict near x140
x139:
    mov dword [90112], -70
    shrd ebx, ecx, 1
    ret 8
x140:
    cmp ax, bx
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0x63:x141 + 0x20000
    jmp strict near x142
x141:
    mov eax, [9996]
    or dword [118784], 0x100
    bsr edi, [118784]
    mov edi, 0x1499CD
    retf
x142:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    enter 4, 0
    mov [edi-1223120], ebx
    db 0x66
    leave
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    sub [edi-1270489], di
    int 49
    dw 0x8D5
    jmp dword far [ds:edi*2-2343558]
    times ((((0x1000 - 29 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 29 - ($ - $$)) & 0xFFF) : 0) nop
b70:
    mov di, 0x8000
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edi-1220930], eax
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 2
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x143:
    call strict near $ + 40
x144:
    mov sp, 0x6FFA
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    or esi, 0x10000
    bsf ebx, esi
    int 49
    dw 0x40
    jmp dword [356634]
    times 11 db 0xCC
b71:
    mov dword [edi-1247248], 1678594037
    or bp, [es:edi+edi*8-10637312]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 1
    shr ebx, cl
    mov ah, [edi-1280395]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edi+edi*8-12066812], edi
    sbb ebx, [edi-1236960]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    rol dword [40960], 1
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    sgdt [es:edi+143352]
    fabs
    add bh, [edi+edi*4-6676474]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push ecx
    pop ecx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    mov bp, [es:edi+258040]
    int 49
    dw 0x8D5
    jmp strict near b72 + -65536
b72:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fimul dword [102392]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    test dword [edi-1253376], 36
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    test bx, di
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    fldz
    mov ecx, 3
x145:
    sub dl, [edi+edi*4-6590015]
    xor esi, edx
    loopne x145
    int 49
    dw 0x8C5
    jmp strict near b73 + 65536
    times 17 db 0xCC
b73:
    fsubr qword [53252]
    mov ecx, 3
x146:
    inc ebx
    loop x146
    int 51
    mov esi, 0xB003
    mov edi, 0x15C002
    mov ecx, [332062]
    std
    scasw
    cld
    mov es, word [edi-1093342]
    mov ecx, 5
x147:
    mov edi, [94205]
    test [53252], dl
    sub eax, [57340]
    loopne x147
    fabs
    ja strict near x148
    mov byte [118782], 73
x148:
    push ebp
    push ecx
    call dword [356644]
    jmp strict near x150
x149:
    cbw
    ret 8
x150:
    lea esi, [73732]
    mov esi, 0xFFB
    mov edi, 0x9FF7
    mov ecx, [edi+315697]
    repe cmpsb
    int 49
    dw 0x8D5
b74:
    cmc
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x12000
    mov ecx, 1
    mov dx, 0x338
    rep outsb
    push word 0xEF
    o16 pop es
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp dword 0xF3:b75 + 0x0
    times 13 db 0xCC
b75:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    ficomp word [esi+56311]
    add ebx, ebp
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [esi+3], ebp
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [ecx+340268]
    ror dword [73601], 1
    mov edi, [ecx+332081]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 2
    mov gs, dx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x151:
    add [gs:0], edi
x152:
    push edi
    call dword 0x63:x153 + 0x20000
    jmp strict near x154
x153:
    mov [73729], eax
    lea ebp, [esi+8877]
    setno byte [esi]
    retf 4
x154:
    int 49
    dw 0x8D5
    mov ecx, b76 + 0x30000
    jmp ecx
b76:
    jnc short x155
    mov cx, [ds:ebp*8-644464]
x155:
    and edi, [ds:ebx*8-11002787]
    push sp
    pop cx
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    o32 fnsave [esi+esi*4-282736]
    o32 frstor [ebx+esi*8-1888504]
    mov edi, 0xCF95
    mov ecx, 27
    mov eax, 0x2
    rep stosd
    mov [ecx+122912], ecx
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    cmp eax, [edi-43807]
    o32 fnsave [ds:ecx*4+36852]
    mov ecx, 0x143D36
    o32 frstor [ds:ebx*8-11039796]
    mov edi, 0xFF4
    mov ecx, 27
    mov eax, 0xFFFF
    rep stosd
    int 49
    dw 0x8D5
    jmp dword 0xA3:b77
    times 15 db 0xCC
BITS 16
b77:
    add sp, [ds:esi*2+184627]
    pushaw
    popaw
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x156:
    bsf bx, [ss:dword 0x20000]
x157:
    jz strict near x158
    lahf
    adc [fs:bx+si-8201], cx
    lea si, [bp+di-12937]
x158:
    fld tword [bx+di-4068]
    int 49
    dw 0x8D5
    jmp word 0xBB:b78
    times 23 db 0xCC
b78:
    mov cx, 0xD004
    push word 0x3A86
    popfw
    mov cx, 0x3
    mov dx, 0
    div cx
    lea bx, [ecx*4+126956]
    mov [ds:ebx-1420618], esi
    and [ebx-1429464], dh
    int 49
    dw 0x8C5
    jmp dword far [edi+352471]
    times 19 db 0xCC
BITS 32
b79:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov [65538], esi
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
x159:
    movsx bp, byte [es:dword 0x20000]
x160:
    mov gs, word [ebx-1105593]
    pushaw
    popaw
    mov edx, 0xCAEEEB0E
    int 54
    fldz
    fstp st0
    push edx
    pop ebx
x161:
    push word [ss:dword 0x1FFFF]
    times 18 db 0xCC
x162:
    int 49
    dw 0x8C5
    jmp strict near b80 + 0
b80:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [edi+edi*2+69336]
    mov esi, 0xEFBE
    mov ecx, 33
    mov dx, 0x327
    rep outsw
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fdivp st1, st0
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [esi-33208]
    push eax
    call dword 0xB3:x163
    jmp strict near x164
BITS 16
x163:
    mov bx, [esi+esi*2+172354]
    mov bx, 0xAFFE
    cmp byte [esi+49152], 96
    o32 retf 4
BITS 32
x164:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    sub edx, esi
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:ecx+1323005], ebp
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ecx, byte [ecx+86886]
    or ebx, [edi+esi*8-491508]
    int 49
    dw 0x8C5
    js strict near b81 + 131072
    jns strict near b81 + 131072
b81:
    mov eax, [gs:esi+1329136]
    push esi
    push dword 0x15422E
    call word 0x10F:0x4833
    call dword far [edi+327908]
    jmp strict near x166
BITS 16
x165:
    lea di, [esi+41745]
    str word [es:bp-32752]
    o32 retf
BITS 32
x166:
    add [ds:edi*4-89284], eax
    push di
    push word 509
    call word 0xE3:0x51E1
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x167:
    push dword [ss:dword 0x10001]
x168:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    sbb bp, 16384
    mov sp, 0xE002
    push word [esi+7534]
    pop word [esi-32764]
    mov ebx, 0x1297E
    xlatb
    int 49
    dw 0x8D5
    jz strict near b82 + 196608
    jnz strict near b82 + 196608
b82:
    ja short x169
x169:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, x170 + 0x20000
    call edx
    jmp strict near x171
x170:
    mov si, 0x4E94
    ret
x171:
    push dword 0x3282
    popfd
    mov eax, 0x15E001
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push sp
    pop bx
    push edx
    push ebp
    call dword 0xAB:x172
    jmp strict near x173
BITS 16
x172:
    mov dx, [bx+di-9339]
    o32 retf 8
BITS 32
x173:
    jz strict near x174
    and dword [edi-753], -106
    cwd
x174:
    int 49
    dw 0x8C5
    jmp strict near b83 + -65536
    times 10 db 0xCC
b83:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    mov dx, [esi+esi*4+153372]
    pop dx
    mov edx, 3342
    bt dword [ds:ebx*2-122881], edx
    call dword [esi+311990]
    jmp strict near x176
x175:
    lar ebx, word [edi+310845]
    mov [edx+122154], eax
    mov ebx, 0x149313
    pop edx
    jmp edx
x176:
    int 50
    mov edx, 0x80000000
    int 49
    dw 0x41
    jmp dword 0xA3:b84
BITS 16
b84:
    or word [edi+eax*4-5661463], 22766
    mov bl, [edi-21051]
    mov bx, [ds:eax*8-11448324]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    into
    and ah, [es:si-15111]
    movzx ebp, word [word 37665]
    fdiv qword [word 20117]
    int 49
    dw 0x8C5
    jc strict near b85 + 0
    jnc strict near b85 + 0
    times 21 db 0xCC
b85:
    mov sp, [ds:esi+esi*8+175644]
    pushad
    popad
    adc byte [es:di+23799], 55
    mov cx, 159
    bound cx, [ds:edx*2+340306]
    fild qword [word 12287]
    call dword 0xF3:x177 + 0x10000
    jmp strict near x178
BITS 32
x177:
    add ebp, edx
    retf
BITS 16
x178:
    shld word [word 50125], cx, 1
    push ebp
    mov ebx, 0x14CFFE
    push ebx
    call dword 0xDB:0x517EF46E
    and di, bp
    and [bx+si+12646], cx
    mov cx, 0xCFFE
    cmp cx, dx
    mov bx, [fs:edx-2147135146]
    int 49
    dw 0x8D5
    jmp word 0xBB:b86
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
b86:
    db 0x66
    enter 0, 0
    db 0x66
    leave
    lea esi, [ebx-1203860]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    lds dx, [dword 348504]
    push word 0xAF
    pop ds
    cmp [es:bx-30372], dx
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    call word far [ebx+393928]
    jmp strict near x180
x179:
    mov ax, [es:si-4092]
    sub [dword 1478658], ebp
    inc ax
    mov cl, 7
    shl dword [edx+edx*2-2146283485], cl
    retf 2
x180:
    push word 0x3AD7
    popfw
    shl si, 1
    int 49
    dw 0x8C5
    push word b87
    ret
b87:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 2
    mov es, di
x181:
    imul bx, [es:dword 4294967292]
x182:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x183:
    call word near [es:dword 1310720]
x184:
x185:
    lss edx, [gs:ebx+328399]
x186:
    push esi
    mov ebx, [ss:word 28636]
    pop eax
    sub cx, 4096
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    add cx, 104
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fldz
    fstp st0
    fild dword [fs:word 16384]
    fxtract
    fstp qword [dword 1396001]
    fstp dword [fs:word 4088]
    dec di
    or ebp, ecx
    int 49
    dw 0x8C5
    jmp word [fs:edx+edx*4-2147458706]
    times 19 db 0xCC
b88:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [fs:word 31545], 12
    mov bp, [edx-2146072591]
    adc di, 1
    mov edx, [edx-2146042343]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    jno strict near x187
    cli
    sti
    or [fs:word 8765], eax
    add ch, al
x187:
    mov si, 0x5FFD
    push word 0x5F
    pop ds
    mov [si-7386], cx
    push dx
    mov si, [ss:si+4065]
    pop si
    mov sp, 0xFFFE
x188:
    pop esi
x189:
    mov sp, 0x6FE0
    int 49
    dw 0x8D5
    jmp word 0xA3:b89
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
b89:
    mov dx, 0x5041
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fist dword [dword 94103]
    mov si, 0xD043
    mov cx, 2
    mov dx, 0x342
    rep outsd
    cmpxchg [si+8], edx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    adc cx, [si+132]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [si+132]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push si
    mov si, [ss:si-24685]
    pop di
    fld dword [di-4110]
    fninit
    int 49
    dw 0x8D5
    push word b90
    ret
    times 19 db 0xCC
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
b90:
    fild word [dword 122943]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 5
    rcl word [dword 53326], cl
    fmul dword [dword 73881]
    cmpxchg [dword 53387], cx
    bt word [di+16], 7
    enter 4, 0
    mov [dword 53195], edi
    leave
    push dword [si+12]
    mov esi, 0x15F000
    push esi
    call dword 0x10F:0xF5BB36FF
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi-1347518], bp
    int 54
    fistp qword [si+21695]
    int 49
    dw 0x8D5
    jmp strict near b91 + 0
    times 4 db 0xCC
b91:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ax, ax
    fld qword [si+124]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [dword 348587]
    xor bx, [gs:dword 1419248]
    movsx ebp, word [si+16]
    fadd st0, st0
    js strict near x190
    mov word [di-1], 31465
x190:
    jns strict near x191
    mov [esi+esi*2-4272032], ecx
    add [ds:esi*8-11448243], cl
x191:
    mov word [esi-1363905], 21532
    int 49
    dw 0x8C5
    jmp word [esi-1089104]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b92:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    xor dword [fs:di+12205], 98
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [di], 26
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    call dword far [esi-1080910]
    jno short x192
    mov di, bx
x192:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov gs, word [ds:esi*4-5393992]
    add word [word 61443], -41
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fnstsw ax
    and ax, 0x38FF
    pushad
    popad
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi+esi*4-7122888], esi
    pushaw
    popaw
    int 49
    dw 0x8C5
    jmp dword 0xF3:b93 + 0x30000
BITS 32
b93:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x156FFE
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    xor ch, [esi-1363894]
    mov byte [esi+esi*4-6999990], 73
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [94269], edi
    mov dx, 0xF040
    int 49
    dw 0x8C5
    jmp strict near b94 + -65536
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
b94:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [esi-1322941]
    mov esi, 0xD041
    mov ecx, 16
    mov dx, 0x35E
    outsd
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xFF8
    pushaw
    popaw
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x197DC
    xlatb
    mov sp, [ebx+244191]
    push sp
    pop bx
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    imul ebx, [ds:ebx+20533]
    cmpxchg [esi+esi*8-426540], cl
    int 49
    dw 0x8D5
    jmp strict near b95 + 65536
    times 4 db 0xCC
b95:
    lgs edi, [ds:esi+ecx*2+270730]
    mov eax, 0x142145
    db 0x66
    enter 8, 0
    mov [ecx+54204], ecx
    db 0x66
    leave
    mov bp, 0xA013
    enter 32, 4
    mov ebx, [348613]
    leave
    lar esi, word [ds:esi+287108]
    pushad
    mov edi, 2147483648
    popad
    int 49
    dw 0x8D5
    jmp dword 0xF3:b96 + 0x10000
    times 20 db 0xCC
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
b96:
    fld qword [ecx+64]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ds:ebx*4-5144630], 114
x193:
    call dword near [ss:dword 0xFFFFFFF0]
    times 1 db 0xCC
x194:
    lar edx, word [ecx+ecx*4+336371]
    adc [ds:ecx*4-12264], si
    and edx, edi
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:ecx*4-12262], ebp
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x3AC2
    popfd
    int 49
    dw 0x8D5
b97:
    jnz strict near x195
    mov ebp, 0x140FBA
    mov [eax+ebp*8-11833105], ebx
    add cl, [ecx+84024]
x195:
    xor esi, esi
    xor [esi+24632], eax
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lock cmpxchg [eax-1241349], ebp
    push esi
    push edi
    call dword 0xAB:x196
    jmp strict near x197
BITS 16
x196:
    mov cl, 1
    rcr al, cl
    mov ecx, 0x8001
    mov edx, 0
    div ecx
    lea bx, [bx+si-64]
    add dword [bx+di-259], 105
    o32 retf 8
BITS 32
x197:
    int 49
    dw 0x8D5
    push dword b98 + 0x20000
    ret
    times 8 db 0xCC
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b98:
    test ecx, 16384
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    inc byte [ds:esi*2+7885]
    mov [ds:esi*8+49218], edx
    mov edi, [ebx-982443]
    mov di, [edi-1011185]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x198 + -65536
    jmp strict near x199
x198:
    sub esi, 1
    ret
x199:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ebx, 16384
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [348627]
    fld1
    fldz
    fdiv st1, st0
    mov al, [ds:edi*8-10719983]
    mov dx, 0x8001
    fldcw word [edi-994863]
    fstp st0
    fstp st0
    fnclex
    fldcw word [gs:esi+1667480]
    int 49
    dw 0x8D5
    jmp strict near b99 + -65536
    times 3 db 0xCC
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b99:
    mov ebx, 0x19212
    xlatb
    mov esi, 0x275965ED
    fdivp st1, st0
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push ebp
    call dword far [ds:esi*2-1319983617]
    jmp strict near x201
x200:
    mov ebx, [ds:ecx*4+201179]
    or dword [esi-660077705], 0x2
    bsr esi, [edi-1250976]
    mov dword [49224], 0xFFFF
    xor edx, edx
    div dword [edi-1294268]
    retf 4
x201:
    cmp edi, ebx
    sbb cl, [edi-1314756]
    int 49
    dw 0x8D5
b100:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, [edi-1261506]
    mov ecx, esi
    sar dword [ds:ebx-1269172], 7
    fldpi
    fsin
    fstp st0
    sbb dh, [ds:edi*2-2658249]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x202:
    wbinvd
x203:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    inc dword [36927]
    mov [edi-1234900], ecx
    mov dword [gs:ebx+ebx*4-5289431], 0x3
    xor edx, edx
    div dword [edi-1249219]
    cbw
    cmp edx, 4
    int 49
    dw 0x8D5
    mov edi, b101 + 0x30000
    jmp edi
b101:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    imul eax, [49224], 945170568
    mov dx, [ebx-1314233]
    mov [ds:ebx*8-10639589], ecx
    mov word [ebx-1224122], 16788
    sbb esi, 3
    int 49
    dw 0x8D5
    mov ecx, b102 + 0x10000
    jmp ecx
b102:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ah, [ebx-1308104]
    fnclex
    fldcw word [ebx-990229]
    fld1
    fldz
    fdiv st1, st0
    mov esi, [ds:ebx-990227]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lea eax, [ebx-1236406]
    fst dword [eax-81930]
    fstp st0
    fstp st0
    fnclex
    fldcw word [ebx-982029]
    smsw word [eax+16]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, x204 + 0x30000
    call eax
    jmp strict near x205
x204:
    add edx, 16384
    mov [esi-1352671], edi
    daa
    and esi, [esi+ebx*2-4066228]
    ret
x205:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 255
    sahf
    pushfd
    popfd
    push dword 0x3A43
    popfd
    int 54
    fsub qword [ebx-1215924]
    inc ebx
    int 49
    dw 0x8D5
    jmp dword 0xAB:b103
BITS 16
b103:
    movzx edi, byte [ds:ebx+ebx*8-11931070]
    lea bp, [bx]
    test [ds:bp-11704], bp
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    sbb [ebx-1310721], dx
    sgdt [ds:bp+12]
    mov ax, [bx-23985]
    mov di, 0x8000
    mov cx, 2
x206:
    mov [bx+8773], bx
    loop x206
    add eax, 0
    jc short x207
    mov ah, 209
    sahf
x207:
    xchg bx, [bx+1]
    int 49
    dw 0x8D5
    mov si, b104
    jmp si
    times 17 db 0xCC
b104:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 20
x208:
    mov [dword 118846], bp
    cmp ax, cx
    loopne x208
    shrd dx, di, 4
    in ax, 0x43
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push ebp
    pop ecx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    enter 8, 0
    leave
    btr word [word 49248], 2
    adc ebx, [dword 90184]
    enter 8, 0
    mov [dword 40962], ecx
    leave
    movsx esi, word [word 8256]
    jbe strict near x209
    mov ebx, [word 53308]
    add cx, [dword 73800]
x209:
    int 49
    dw 0x8D5
    jmp word [dword 348653]
b105:
    or word [word 41022], 0x1
    bsr dx, [word 41022]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    cbw
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xD7
    pop ss
    mov esp, 0x818DD008
    enter 8, 0
    mov [dword 53255], edi
    leave
    lea edx, [word 45056]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lea ax, [word 45057]
    fnclex
    cmp dx, si
    jbe short x210
    pushfw
    popfw
x210:
    jecxz x211
    sbb bp, [edx+edx*4-180224]
x211:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, [ss:word 12296]
    fst qword [ss:word 56495]
    int 49
    dw 0x8D5
    jmp dword 0xA3:b106
    times 21 db 0xCC
b106:
    fld tword [word 45058]
    mov bp, [ss:word 6128]
    ja short x212
    mov dx, 0x326
    out dx, eax
x212:
    call strict near x213
    jmp strict near x214
x213:
    and cx, -91
    ret
x214:
    mov dx, [dword 348658]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x215:
    db 0x66, 0xE9
    dd 0x117C1
x216:
    int 49
    dw 0x8C5
    jmp word far [fs:dword 340406]
b107:
    call strict near x217
    jmp strict near x218
x217:
    ret
x218:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov dh, [ss:word 8191]
    setnz al
    lds bp, [ds:dword 332282]
    smsw word [dword 1386973]
    mov cx, [bp+8]
    lds edi, [dword 1651134]
    int 49
    dw 0x8C5
    jmp dword 0x53:b108 + 0x0
    times 2 db 0xCC
BITS 32
b108:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jnc strict near x219
    mov ebp, 0x151002
    dec edi
x219:
    add edi, [28673]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [24608], 95
    ror esi, 1
    call strict near x220 + 0
    jmp strict near x221
x220:
    shld ecx, esi, 4
    mov ecx, 0x9F382869
    mov edx, 0
    div ecx
    ret
x221:
    mov eax, 0x155FFD
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    inc dword [ecx+1623746463]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    test dl, dl
    int 49
    dw 0x8C5
    push dword b109 + 0x20000
    ret
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b109:
    mov [ds:eax*8-11165680], edi
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    test eax, edx
    fldpi
    fsqrt
    fstp st0
    mov sp, [ecx+1624066395]
    pop ecx
    pop ecx
    pop ecx
    fcom dword [eax-1355771]
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 20
x222:
    inc edx
    loop x222
    int 49
    dw 0x8D4
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x14F3B4, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FAF4, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0x13E60F, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x149E51, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF2, 0xC
    DESC 0x141003, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0x13DE73, 0xFFFFF, 0xF2, 0xC
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
    DESC 0x140000, 0xFFFF, 0xF3, 0x0
    DESC 0x150000, 0xFFFF, 0xF2, 0x0
    DESC 0x16FF00, 0xFFFF, 0xF2, 0x0
    DESC 0x170010, 0xFFFF, 0xF3, 0x0
    DESC 0x148000, 0xFFFF, 0xF2, 0x0
    DESC 0x140031, 0xFFFF, 0xF2, 0x0
    DESC 0x170000, 0xFFFF, 0xF2, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
fttab:
    dw x30, x31
    dw x32, x33
    dw x40, x41
    dw x47, x48
    dw x50, x51
    dw x54, x55
    dw x57, x58
    dw x64, x65
    dw x71, x72
    dw x81, x82
    dw x84, x85
    dw x88, x89
    dw x92, x93
    dw x97, x98
    dw x99, x100
    dw x108, x109
    dw x110, x111
    dw x113, x114
    dw x118, x119
    dw x123, x124
    dw x125, x126
    dw x128, x129
    dw x131, x132
    dw x137, x138
    dw x143, x144
    dw x151, x152
    dw x156, x157
    dw x159, x160
    dw x161, x162
    dw x167, x168
    dw x181, x182
    dw x183, x184
    dw x185, x186
    dw x188, x189
    dw x193, x194
    dw x202, x203
    dw x215, x216
ktab:
    times 32 db 0
    dd 0x1577F0
    dw 0x47
    dd 0x150020
    dw 0xB7
    times 3 db 0
    dw 0x1002
    dw 0x37E
    dw 0x37F
    dw 0x37F
    dd 0x177024
    times 4036 db 0
    dw 0xC0AA
    dw 0x10F
    dw 100
    dw 199
    dw x22
    dw b9
    dd 0x157F94
    dw 0x4F
    dw b10
    dw 0xB3
    dd x25 + 0x20000
    dw 0x53
    dw 0x7FD4
    dw 0x7F
    dw 0xEFFD
    times 3 db 0
    dw 0x37B
    dw 0x37F
    dw 0x7F90
    times 1 db 0
    dd b12 + 0x10000
    dw 0xF3
    dw 0xD001
    times 1 db 0
    dd 0x145FFD
    dw 0x67
    dd b15 + 0x30000
    times 1 db 0
    dw 0x72B7
    dw 0xDB
    dd b19 + 0x30000
    dw 0xF3
    dd 0xFB772FAE
    times 1 db 0
    dd 0x174002
    dd x44 + 0x30000
    dw 0x53
    dw 0xEA14
    dw 0x10F
    times 3 db 0
    dw 0x9B1
    dw 0x11F
    dd b22 + 0x0
    dd b26 + 0x0
    dd 0x150FFC
    dw 0xD7
    dd 3
    times 3 db 0
    dw 0x4A5A
    dd 0x153D62
    dw 0x37B
    dw 0x37F
    dd b31 + 0x30000
    times 2 db 0
    dd b32 + 0x10000
    times 3 db 0
    dw 0x3F
    times 3 db 0
    dd 0x142710
    dd 0x15BFAA
    dd b39
    dw 0xBB
    times 2 db 0
    dw x75
    dw 0x9FD1
    dw 0x97
    dw 0xDF
    dd 0x17CFCF
    times 1 db 0
    dw x86
    dw b45
    times 1 db 0
    dw b46
    dw 0xAB
    dw 0x7F
    dd b47
    dw 0xB3
    dw 0xB7F
    dd 0x14A29F
    dw 0x37E
    dw 0x37F
    dw 0x7F
    dd 9
    dd 0x0
    dw 0xB
    dw x102
    dw 0x5FFC
    dd 0x700C
    dw 0x1F
    dd x115 + 0x0
    dw 0xF3
    dd 0x14F191
    dd 0xC7421FA1
    dw 0x117
    dd 0x15E558
    dw 0x1F
    dd 0x14B000
    dw 0xAF
    times 3 db 0
    dw 0xDC97
    dd 0xCACC38C9
    dw 0x117
    times 2 db 0
    dd x135 + 0x0
    dw 0x53
    times 3 db 0
    dd b70 + 0x10000
    dw 0xF3
    dd b71 + 0x10000
    dd 2
    dw 0xD7
    dd x149 + 0x30000
    dd 9
    dd 0x152085
    times 1 db 0
    dd 0x154004
    dw 0xC008
    dd b79 + 0x0
    dw 0x53
    times 2 db 0
    dw 0x77
    times 1 db 0
    dw 0x10A0
    dd x165
    dw 0xA3
    dd x175 + 0x10000
    dw 0xD7
    dw 0x6FE0
    dw 100
    dw 199
    dw 0x4E94
    dw 0xEFFF
    dw 0x57
    dw x179
    dw 0xB3
    times 3 db 0
    dd 0x8000
    dw 0xD3
    dw b88
    dw 0xAFF8
    times 3 db 0
    dw b92
    dd 0x87E20ED8
    dw 0xEB
    dw 0xCF
    times 1 db 0
    dw 0xA003
    times 2 db 0
    dd 0xFF
    dw 0x3F
    dd 0x140FB8
    dw 0xB7
    dw 0x67
    dd 0x147FC2
    dw 0x8004
    dw 0x37B
    dw 0x37F
    dw 0x37F
    dd x200 + 0x20000
    dw 0x53
    dd 0x146DF8
    dw 0x37B
    dd 0x15F000
    times 2 db 0
    dw 0x37F
    dw b105
    dw 0x37F
    times 1 db 0
    dw 0xF7CB
    times 2 db 0
    dw b107
    dw 0xB3
    dw 0x29DD
    dw 0x5B
    dd 0x15CFD2
    dw 0xA7
    dw 0x5001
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
    mov dword [NIDT + 3 * 8], 0x530000 + ((l3h - $$ + 0x30000) & 0xFFFF)
    mov dword [NIDT + 3 * 8 + 4], 0x0000EF00 + ((l3h - $$ + 0x30000) & 0xFFFF0000)
    mov dword [NIDT + 4 * 8], 0x530000 + ((l3h - $$ + 0x10000) & 0xFFFF)
    mov dword [NIDT + 4 * 8 + 4], 0x0000EF00 + ((l3h - $$ + 0x10000) & 0xFFFF0000)
    mov dword [NIDT + 50 * 8], 0x530000 + ((l3i - $$ + 0x10000) & 0xFFFF)
    mov dword [NIDT + 50 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x10000) & 0xFFFF0000)
    mov dword [NIDT + 51 * 8], 0x530000 + ((l3h - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 51 * 8 + 4], 0x0000EF00 + ((l3h - $$ + 0x20000) & 0xFFFF0000)
    mov dword [NIDT + 52 * 8], 0x530000 + ((l3h - $$ + 0x10000) & 0xFFFF)
    mov dword [NIDT + 52 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x10000) & 0xFFFF0000)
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
    mov ecx, 72
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, KPHY
    mov ecx, 1138
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0xA00420AE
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
x223:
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
    jb x223
    mov edi, 0x140
x224:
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
    jb x224
    mov edi, 0x16F
x225:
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
    jb x225
    mov edi, 0x170
x226:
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
    jb x226
    mov edi, 0x190
x227:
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
    jb x227
    mov edi, 0x27
x228:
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
    jb x228
    mov edi, 0x28
x229:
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
    jb x229
    mov eax, 0x003FE000
    mov dr0, eax
    mov eax, 0x00010303
    mov dr7, eax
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
