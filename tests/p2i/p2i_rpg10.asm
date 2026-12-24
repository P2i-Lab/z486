; p2i_rpg10: random virtual-8086 code whose pages keep vanishing, 10 of 21: every block's registers, flags and memory. The words demanded are a real
; Intel processor's (i5, /dev/kvm).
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
; h_dp: random level 3 code under demand paging (mkrand6.py v86 ): seed 5, 110 blocks, at most 16 pages there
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
NFT   equ 57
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
    pop es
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

lstart:
BITS 16
b0:
    mov [gs:word 4128], cx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    adc si, [word 39391]
    int 54
    fild dword [es:word 10596]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    lea bx, [word 23007]
    xor bp, [gs:word 24578]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x1:
    lldt bp
    times 9 db 0xCC
x2:
    int 49
    dw 0x8C5
    push word b1
    ret
    times 11 db 0xCC
b1:
    push word [bx-11809]
    push dword 0xBFFC
    pop esp
    pushaw
    popaw
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov [dword 23015], cl
    mov si, 0x9DC
    mov di, 0x695C
    mov cx, 0
    rep movsd
    push cx
    push si
    call strict near x3
    jmp strict near x4
x3:
    lea cx, [bx+si+9636]
    mov ebp, [dword 2532]
    sub bx, -4096
    ret 4
x4:
    xor [es:bx+di+13893], si
    int 49
    dw 0x8C5
b2:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x5:
    db 0x66, 0xE9
    dd 0x424D8
x6:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xDCF7
    pop es
    rcl word [bx+di-22404], 7
    jecxz x7
    mov di, [di+22160]
x7:
    mov esp, [fs:bx+si-824]
    push word -15
    mov si, 0xA9DC
    mov di, 0x108E
    mov cx, [fs:bx+di-18916]
    repne scasd
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:bx+si+7376]
    fldz
    fldz
    fdivp st1, st0
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [word 27105]
    mov [si-32381], si
    imul ax, [si+24403]
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:dword 28814]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [dword 43484], -126
    shrd dword [dword 43484], ecx, 27
    int 49
    dw 0xC5
    jmp strict near b3 + 0
b3:
    fbstp  [si+8601]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    mov si, 0x39E1
    mov di, 0x2081
    mov cx, 4
    rep stosd
    db 0x66
    enter 0, 0
    mov [ds:bp+2], eax
    db 0x66
    leave
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x2090
    int 49
    dw 0xC5
    push word 0x3A06
    push word 0x9000
    push word b4
    iretw
    times 15 db 0xCC
    times ((((0x1000 - 37 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 37 - ($ - $$)) & 0xFFF) : 0) nop
b4:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0xE9E1
    mov dx, [fs:si+4096]
    adc dx, bx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [gs:word 9905]
    add eax, -51
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lfs si, [fs:di+16334]
    mov sp, 0xFFFF
x8:
    ret
x9:
    mov sp, 0x200A
    movsx edi, word [si+16]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    smsw word [esi+esi*2-313]
    clc
    int 49
    dw 0x8D5
    jmp strict near b5 + 0
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b5:
    add ebp, 16384
    mov ecx, 2
    rcl ah, cl
    int 51
    adc dword [si+23969], 360805067
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [si], 87
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    bts ecx, 16
    sub byte [word 8348], -82
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    mov cx, [es:esi+12284]
    pop si
    fild dword [word 39389]
    int 49
    dw 0x8D5
    jmp word [fs:dword 45971]
b6:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x7E07
    xlatb
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x9DC
    mov si, 0x5AE0
    mov cx, 3
x10:
    mov ax, [di+4]
    mov [si+4], ax
    mov [si+4], al
    add di, 4
    dec cx
    jnz strict near x10
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    add di, [bx+si-32261]
    fnstsw ax
    and ax, 0x38FF
    int 54
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    cli
    sti
    int 49
    dw 0x8C5
    jmp strict near b7 + 0
    times ((((0x1000 - 37 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 37 - ($ - $$)) & 0xFFF) : 0) nop
b7:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push ebp
    pop ecx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x29E3
    mov di, 0x1091
    mov cx, 33
    rep movsd
    setl ah
    mov esi, [di+6498]
    cmp dx, [bx-27766]
    movsx esi, word [gs:word 8]
    shl word [bx-1], 1
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    xchg dx, [gs:word 16382]
    mov si, 0xE80E
    mov di, 0x8F
    mov cx, 2
    stosb
    mov si, 0x39E1
    mov di, 0x88
    mov cx, 7
    rep lodsb
    mov si, 0x9E1
    mov di, 0x107C
    mov cx, [fs:bx+13713]
    rep movsd
    les di, [fs:word 37786]
    int 49
    dw 0x8C5
    jmp word far [fs:bx+di+8649]
b8:
    mov esp, [fs:bx-2661]
    push word [si+29782]
    pop word [bx-23300]
    movzx edi, word [di+3586]
    mov si, 0x7E03
x11:
    add bp, [gs:dword 0x175DE]
    times 9 db 0xCC
x12:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x13
    jmp strict near x14
x13:
    mov byte [gs:esp+10223], -121
    xadd [bx+4067], ax
    mov dx, [fs:dword 45990]
    ret
x14:
    int 49
    dw 0x8D5
    push word b9
    ret
    times 21 db 0xCC
b9:
    lds ax, [fs:si+5541]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 960175797
    mov ds, word [fs:word 37804]
    mov bx, 0x4AFE
    xlatb
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xBFFF
    pop es
    int 49
    dw 0x8D5
    js strict near b10 + 0
    jns strict near b10 + 0
b10:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x15
    xor ecx, ecx
x15:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    xor di, -4
    adc bl, [gs:bx+si-29417]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:si+21359], di
    lds edx, [fs:si+21931]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [fs:si+21937]
    sub eax, 16384
    not word [es:si-28145]
    int 49
    dw 0x8D5
    jmp word far [fs:edx-14550]
    times 16 db 0xCC
b11:
    mov fs, word [fs:bx-27719]
    movzx eax, word [es:bx+si-8375]
    mov cx, 0xBE99
    mov dx, 0
    div cx
    cmp di, dx
    jno strict near x16
    sbb cx, -115
    and esi, [word 25328]
    mov [es:bx-24563], cx
x16:
    mov [word 1], bl
    mov dx, 0xFF
    call word [fs:esp+1503]
    jmp strict near x18
x17:
    and ah, ch
    sub ax, [bx+27422]
    ret
x18:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [es:bx+1168]
    int 49
    dw 0x8D5
    jmp word 0x9000:b12
b12:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    sidt [bx]
    dec byte [dword 27869]
    js strict near x19
    xor word [gs:esp-24577], 29789
    sbb [bx+16], bx
    mov ecx, 0xDB76
x19:
    push word [dword 10]
    mov gs, word [fs:esp-14877]
    mov di, [fs:dword 38373]
    fcom dword [es:bx+1437]
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    sub bh, [bx+di-111]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:di-27287]
    fld1
    fldz
    fdivp st1, st0
    bswap edi
    movsx ebx, word [es:word 16]
    mov dx, [word 56062]
    fild dword [word 2815]
    fstp st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:word 21994]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push dx
    mov bx, [ss:word 36859]
    pop si
    int 49
    dw 0x8D5
    jmp word far [fs:word 30188]
b13:
    mov byte [dword 39680], 50
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [word 35582], dx
    mov sp, 0xFFFF
x20:
    pop cx
x21:
    mov sp, 0x8FFD
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    sbb [word 25328], eax
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bp, [word 27391]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x9AF8
    mov si, 0xCB04
    mov cx, 2
x22:
    shl dword [si], 1
    fild dword [di+1]
    fistp dword [si]
    mov dword [si], 0x55
    add di, 4
    dec cx
    jnz strict near x22
    cmp cx, -4096
    mov cx, [fs:si-21778]
    mov esp, [fs:dword 46580]
    push dword 0x3242
    popfd
    int 49
    dw 0x8D5
    jmp word far [fs:word 22010]
    times 1 db 0xCC
b14:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x5B04
    mov di, 0x3AFC
    mov cx, 8
x23:
    mov ax, [si]
    mov [di-4], ax
    add si, 1
    add di, 4
    dec cx
    jnz strict near x23
    fxch st0
    push cx
    mov dx, x24
    call dx
    jmp strict near x25
x24:
    cmp ebx, edi
    sbb di, bp
    add si, 4
    ret 2
x25:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    into
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ch, [si+2]
    mov word [dword 23312], -22
    int 49
    dw 0x8D5
    push word 0x32D6
    push word 0x9000
    push word b15
    iretw
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b15:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [es:si-6911], -60
    push bx
    call strict near x26
    jmp strict near x27
x26:
    neg byte [si-4]
    pushaw
    popaw
    cmp [word 35582], di
    ret 2
x27:
    jg short x28
    mov di, [fs:si-1296]
x28:
    neg cx
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    jc strict near x29
    xchg eax, ecx
    adc dx, [gs:si+10321]
x30:
    in ax, dx
x31:
x29:
    mov sp, 0xFFFE
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x32:
    popfd
x33:
    mov sp, 0x6000
    or di, si
    fabs
    mov bx, 143
    bound bx, [fs:bx+30067]
    int 49
    dw 0x8C5
    jc strict near b16 + 0
    jnc strict near b16 + 0
    times 6 db 0xCC
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
b16:
    and eax, [gs:esp-8241]
    mov [si-16401], bx
    lea ax, [bx+26833]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    dec edi
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [es:esp+32], cl
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mul word [bx+23165]
    or bx, dx
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    and ebx, -4
    mov ebp, [word 23312]
    int 49
    dw 0x8C5
    jmp word [fs:esp+22022]
    times 2 db 0xCC
b17:
    mov [si], eax
    push edx
    pop eax
    test byte [gs:dword 36956], 79
    mov di, [fs:si+23288]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x34:
    mov cr0, ebx
x35:
    imul bx, [si-16]
    mov esi, 0x300D
    mov edi, 0xB00F
    mov ecx, [fs:word 30218]
    a32 es rep movsb
    rol dx, 1
    mov esi, 0xBAFE
    mov edi, 0x8013
    mov ecx, [fs:word 22030]
    a32 scasb
    int 49
    dw 0x8D5
    jmp strict near b18 + 0
    times 4 db 0xCC
b18:
    int 54
    fsubr dword [si+8]
    lea ebx, [di+6884]
    mov ecx, 0x1
    mov edx, 0
    div ecx
    mov word [es:bx-5585], -104
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x36:
    xadd [ds:dword 0x20000], bh
    times 12 db 0xCC
x37:
    or ebp, 0x200
    bsr ebp, ebp
    int 49
    dw 0x40
    jmp word [fs:bx+si+8221]
    times 13 db 0xCC
b19:
    mov [esi+ebx*8-317377], bp
    cmp ax, di
    sbb di, 2
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    and [bx+si+25867], dl
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x38:
    lmsw dx
    times 13 db 0xCC
x39:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esi-6912]
    push bx
    pop bp
    bswap esi
    int 49
    dw 0x8C5
    jmp word far [fs:word 30229]
    times 4 db 0xCC
b20:
    call strict near x40
    jmp strict near x41
x40:
    mov bx, 0x4FFC
    xlatb
    cmp cx, dx
    mov cl, 3
    rol bx, cl
    ret
x41:
    mov byte [es:bp+12893], 20
    mov ecx, 0x1
    mov edx, 0
    div ecx
    or di, [es:bp+27176]
    call word far [fs:bp+si-9436]
    jmp strict near x43
x42:
    mov cx, [fs:bp+si-1240]
    retf
x43:
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    push word 0x3A96
    push word 0xB000
    push word b21
    iretw
b21:
    imul dword [ecx-255]
    inc di
    mov esp, [fs:bp-9430]
    push dword 0x3AD3
    popfd
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    or [ds:bp+si-12272], dl
    fnclex
    fldcw word [fs:si-18906]
    fldpi
    fldpi
    fmulp st1, st0
    fwait
    fstp st0
    fnclex
    fldcw word [fs:bp+si-9424]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0xFFFF
    test ebx, ebp
    call strict near x44
    jmp strict near x45
x44:
    movzx di, byte [esi+ecx*4+21121788]
    ret
x45:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lea bp, [bp+si+4096]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jo strict near x46
    movzx eax, word [ds:bp+si-8186]
x46:
    mov cx, 3
x47:
    mov [si], ebx
    cmp edi, eax
    sbb bp, [esi+21364736]
    and di, [si+2]
    loop x47
    int 49
    dw 0x8C5
    jmp word 0x8000:b22
    times 1 db 0xCC
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b22:
    movsx ebp, word [si-1288]
    mov cx, 0xFFFE
    mov ds, word [fs:si-18902]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 20
x48:
    mov dx, [si+20494]
    mov [gs:si-16431], ch
    mov [si-4079], si
    loop x48
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    ror dword [si+7182], 7
    adc byte [gs:si+32721], -64
    fldpi
    fcos
    fstp st0
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    sar byte [si-10240], 2
    les bp, [fs:si+30253]
    int 49
    dw 0xC5
b23:
    mov [ds:bp+12176], dx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [es:bp+si+16264]
    cmpxchg [es:esi+21401615], cx
    fnclex
    fldcw word [fs:esi+21386801]
    fldpi
    fldpi
    fmulp st1, st0
    movsx ebp, word [esi+21422097]
    fstp st0
    fnclex
    fldcw word [fs:si-27085]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    xor di, dx
    push si
    push bx
    call word [fs:si-27080]
    jmp strict near x50
x49:
    add [si+20495], bp
    ret 4
x50:
    mov ebp, 0x701C
    enter 8, 1
    seto ah
    leave
    int 49
    dw 0x8D5
    jmp word 0xA000:b24
b24:
    fnclex
    mov ax, [fs:bp+17952]
    mov ax, [ds:bp+si+1]
    push word 0xC72F
    pop gs
    fnclex
    fldcw word [fs:bp+1570]
    fld1
    fldz
    fdivp st1, st0
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    sbb dx, 8
    fwait
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bp+si+1574]
    fld tword [word 61488]
    mov ebp, 0x701C
    int 49
    dw 0x8D5
    jmp word 0xB000:b25
    times 18 db 0xCC
b25:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x51:
    int 0x1
    times 16 db 0xCC
x52:
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 1
    ror word [ds:bp], cl
    fnclex
    fldcw word [fs:bp+9768]
    fldpi
    fldpi
    fmulp st1, st0
    fwait
    fstp st0
    fnclex
    fldcw word [fs:si+30278]
    mov [gs:si-27821], ecx
    mov eax, 0x200D
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    add ebp, 0
    daa
    mov dx, [ds:bp]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    add ax, bx
    int 49
    dw 0x8D5
    jmp strict near b26 + 0
    times 16 db 0xCC
b26:
    mov word [es:bp+32756], 1667
    mov si, 0x2001
    xchg sp, si
    jl short x53
    mov bh, [si+8174]
x53:
    mov [gs:bp+si-812], si
    mov bx, 0xC014
    mov di, 0x500F
    mov cx, 8
x54:
    cmp [di+4], ax
    add [di+8], ax
    mov [di+1], al
    add bx, -4
    add di, 4
    dec cx
    jnz strict near x54
    pushad
    popad
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov [bx+si-12194], si
    mov ebp, 0x2021
    db 0x66
    enter 32, 3
    add cx, -4096
    db 0x66
    leave
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push ecx
    pop eax
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    adc [esi+21385184], ah
    push bp
    mov bx, x55
    call bx
    jmp strict near x56
x55:
    imul word [gs:di+25584]
    mov ax, [fs:esi*2+42710528]
    add byte [di-4129], 40
    ret 2
x56:
    int 49
    dw 0x8D5
    jz strict near b27 + 0
    jnz strict near b27 + 0
b27:
    mov di, 0x6008
    mov si, 0xA010
    mov cx, 2
x57:
    add [si+4], ax
    add ax, [di+8]
    add di, -4
    add si, 4
    dec cx
    jnz strict near x57
    push bp
    mov bx, [bp+si+24518]
    mov ecx, [esi+21364752]
    cdq
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    inc dword [bx+si-12337]
    int 49
    dw 0x8D4
    push word 0x32D6
    push word 0x8000
    push word b28
    iretw
    times 12 db 0xCC
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
b28:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lss sp, [fs:bx+13865]
    push bp
    mov si, [bx+si-28712]
    pop dx
    mov [di+2], ax
    mov [bx+di+8207], bp
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xA00C
    int 49
    dw 0x8D5
b29:
    mov bp, [word 53256]
    mov al, [gs:bx-10448]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    cwde
x58:
    mov [fs:word 0xFFFF], di
x59:
    fbld tword [bx+16351]
    fstp st0
    push cx
    pop dx
    int 49
    dw 0x8D5
    jmp word 0x9000:b30
    times 18 db 0xCC
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
b30:
    mov word [bx+2], -40
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x60:
    shl word [ds:dword 0xFFFFFFF0], 1
x61:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fldcw word [fs:bx+30253]
    fstp dword [bx+di-8223]
    int 49
    dw 0x8D5
    jmp strict near b31 + 0
    times 17 db 0xCC
b31:
    movzx eax, byte [gs:si-8977]
    mov edx, [fs:bx+13871]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, x62
    call si
    jmp strict near x63
x62:
    or cx, 34
    ret
x63:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    push word 55
    push edx
    fild dword [bx+di-28685]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    jmp word 0xA000:b32
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b32:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 7
    shl ebp, cl
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    sub si, [gs:bx+di+23789]
    mov si, [bx+23108]
    mov esi, [di-16219]
x64:
    lock dec dword [fs:dword 0x1FFFF]
x65:
    push bx
    call word [fs:bx+di-2509]
    jmp strict near x67
x66:
    add bp, 1501
x68:
    fldcw word [es:word 0xFFFF]
x69:
    mov di, [bx+di-20499]
    ret 2
x67:
    mov ecx, [bx]
    mov [bx-23270], bx
    int 49
    dw 0x8D5
    jmp word 0x9000:b33
    times 7 db 0xCC
b33:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:bx+13877]
    jmp strict near x71
x70:
    shld si, cx, 4
    or word [bx], 0x4000
    bsf bp, [dword 8225]
    test word [gs:edx+40173], 10
    sbb bl, [edx+1]
    ret
x71:
    push word 0xF000
    pop fs
    mov cx, 7
    mov dx, 7
x72:
    div cx
x73:
    push di
    pop dx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov bl, [gs:word 40207]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xE8D0
    xlatb
    mov [bx+12], cx
    mov word [bx+4], 21764
    mov sp, 0xFFFE
x74:
    iretd
x75:
    mov sp, 0x4CED
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [fs:bx-30758]
    fldz
    fldz
    fdivp st1, st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:bx+10204]
    call word [fs:dword 4273]
    jmp strict near x77
x76:
    add ah, [word 59596]
    sbb cx, [ss:word 27888]
    cwde
    ret
x77:
    int 49
    dw 0x8D5
    jmp word 0xB000:b34
    times 14 db 0xCC
b34:
    mov [es:bx-4], bx
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    jp short x78
    mov ebx, 33
    bts dword [bx-5966], ebx
x78:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    xchg ax, [gs:word 42283]
    mov sp, 0xFFFF
x79:
    pop word [gs:word 52496]
x80:
    mov sp, 0x4CED
    sub bp, 4096
    movsx ebp, word [ss:word 64752]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, [fs:word 12467]
    or bp, [gs:bp+29124]
    int 49
    dw 0x8C5
    mov si, b35
    jmp si
    times 4 db 0xCC
b35:
    fnclex
    fldcw word [fs:word 20661]
    fldz
    fldz
    fdivp st1, st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:word 12474]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [esp+20483]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFE
x81:
    popfd
x82:
    mov sp, 0x4CED
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xD3D4
    pop gs
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    db 0xD4, 0xA7
    mov bp, 0x40DA
    test di, cx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, x83
    call dx
    jmp strict near x84
x83:
    smsw word [ds:bp-19190]
    ret
x84:
    mov sp, 0xFCEE
    push ax
    mov ax, [bp-17390]
    int 49
    dw 0x8C5
    jmp strict near b36 + 0
b36:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x85:
    int 0x8
x86:
    inc edi
    and bx, bx
    inc byte [ds:bp-18650]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    sub bl, [gs:dword 4792]
    mov ds, word [fs:bp-4126]
    int 49
    dw 0x8D5
    mov ax, b37
    jmp ax
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b37:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push dword -6
    cmp ebp, [ss:word 20337]
    or dword [bp-13293], 0x800
    bsf ecx, [es:bp-12493]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ecx, edx
    adc bx, 4
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    bt word [gs:bp+12773], 7
    int 49
    dw 0x1
    push word b38
    ret
    times 3 db 0xCC
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b38:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0x861C
    mov di, 0x5720
    mov cx, 17
x87:
    add [di+8], eax
    mov dword [di+1], 0x55
    mov dword [di-4], 0x55
    add bx, 4
    add di, 4
    dec cx
    jnz strict near x87
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x88
    lock cmpxchg [gs:bp+23464], bx
x88:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    frndint
    int 49
    dw 0x8D4
    jmp word 0x8000:b39
b39:
    mov ax, x89
    call ax
    jmp strict near x90
x89:
    cmp bp, cx
    das
    mov cx, [ss:word 11396]
    mov [word 27178], ebp
    ret
x90:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xCD14
    xchg sp, bx
    push esi
    pop edi
    stc
    movzx ebp, word [dword 58911]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x2624
    mov si, 0x8624
    mov cx, 40
x91:
    fild dword [di+1]
    fistp dword [si]
    mov eax, [di+4]
    mov [si+4], eax
    mov al, [di+1]
    add di, 4
    dec cx
    jnz strict near x91
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xC61F
    mov di, 0x8014
    mov cx, 4
    std
    rep movsb
    cld
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
x92:
    db 0x62, 0xC1
x93:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    jno strict near x94
    stc
x94:
    or esi, 2
    mov ax, [fs:bx+13272]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    jp strict near x95
    shrd dx, bp, 4
x95:
    sub di, 1
    int 49
    dw 0x8D5
    jmp word 0xB000:b40
    times 5 db 0xCC
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
b40:
    jbe strict near x96
x97:
    test [es:dword 0x1FFFF], esi
x98:
    mov [es:bx-24378], ah
x96:
    xor cx, bx
    mov cx, 3
x99:
    movsx esi, word [bx+16]
    cmp edi, -122
    loope x99
    mov bp, [fs:bx+13275]
    mov esi, [es:bp+800]
    xor edx, ebp
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    xor bp, cx
x100:
    lar cx, cx
    times 8 db 0xCC
x101:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 51
    sahf
    int 49
    dw 0x8D5
    jmp strict near b41 + 0
    times ((((0x1000 - 31 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 31 - ($ - $$)) & 0xFFF) : 0) nop
b41:
    lfs bp, [fs:dword 12485]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    fidiv word [es:word 45880]
    lgs bp, [fs:dword 4297]
    add cx, 5
    mov [ss:bx+27416], si
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push cx
    call strict near x102
    jmp strict near x103
x102:
    mov [dword 65535], ch
    xor byte [es:bx+13104], 122
    ret 2
x103:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:bp+28689], eax
    mov ax, 0xE000
    mov ss, ax
    mov esp, 0xB000
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xFCE7
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    dec ecx
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x104:
    arpl di, di
x105:
    int 49
    dw 0x8D5
    jz strict near b42 + 0
    jnz strict near b42 + 0
b42:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [es:bx+25377]
    test bp, ax
    push bx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x9610
    mov di, 0x15A8
    mov cx, 40
x106:
    xor [si-4], ax
    mov [di+4], al
    mov word [di+4], 0x55
    add si, 4
    add di, 4
    dec cx
    jnz strict near x106
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    add dx, 1
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    call word 0x9000:x107
    jmp strict near x108
x107:
    sub ax, bp
    retf
x108:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 51
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
x109:
    ret
x110:
    mov sp, 0xAFFE
    fld dword [bx+di+755]
    int 49
    dw 0x8D5
    jmp strict near b43 + 0
b43:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x111:
    lock add [es:bp+8207], bh
    cmp bl, bl
    loopne x111
    lfs di, [fs:bp+4302]
    test [si+31633], eax
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    sbb dx, di
    int 49
    dw 0x8D5
    push word 0x8000
    push word b44
    retf
    times 18 db 0xCC
b44:
    push dword 66
    int 53
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    lea di, [si+31627]
    push bp
    pop ax
    jc strict near x112
    lea di, [esp+8230]
x112:
    mov bx, [dword 38572]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x113:
    lmsw dx
x114:
    push word 0xCFF8
    pop ds
    mov di, 32767
x115:
    bound di, [fs:bp+di-1677]
x116:
    int 49
    dw 0x8D5
    jmp strict near b45 + 0
b45:
    mov ecx, 1
    shl word [ds:bp-32768], cl
    mov ecx, [fs:bp+di-1673]
    cmp eax, ecx
    pushfd
    popfd
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fld1
    lea si, [word 65427]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    dec di
    mov [gs:si-24029], eax
    mov word [ds:bp+si-32657], 3495
    int 49
    dw 0x8D5
    push word 0x3283
    push word 0xA000
    push word b46
    iretw
    times 17 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b46:
    db 0x66
    enter 0, 0
    mov [es:di-31816], edx
    db 0x66
    leave
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lfs bx, [fs:bp-26246]
    mov [es:ecx-5579], dx
    adc ch, [word 32782]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    not ax
    mov [es:bx+si-15856], si
    mov bp, 0xB00A
    enter 8, 2
    leave
    int 49
    dw 0x8D5
b47:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    aaa
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    adc cx, 4
    mov [bx+di-31759], dl
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:bp+si-16270], esi
    mov bp, [bx+di+20291]
    mov cx, 3
x117:
    mov [bx-24454], ah
    add dword [dword 24712], 1610831447
    movzx ebp, word [es:word 12304]
    loope x117
    adc dh, dl
    int 49
    dw 0x8D5
    jmp word far [fs:bx+di+28900]
b48:
    mov cx, 3
x118:
    and bl, [es:word 36884]
    sbb si, [es:word 9463]
    mov bx, [word 12424]
    loopne x118
    call strict near x119
    jmp strict near x120
x119:
    or word [es:word 10875], 0x40
    bsr si, [es:word 10875]
    mov bx, 0xC07E
    xlatb
    mov cl, [es:bx+31127]
    add edi, 0
    sbb eax, -4096
    ret
x120:
    mov gs, word [fs:bx-28567]
    pushfd
    popfd
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    test cx, si
    call word far [fs:bx+28780]
    jmp strict near x122
x121:
    btr word [bx+8], 15
    or ax, 0x1
    bsr di, ax
    cli
    cmp edx, edx
    daa
    sti
    retf
x122:
    int 52
    shld word [es:bx+1799], bp, 4
    xor word [bx+12], 25260
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x123:
    rcr word [ss:word 0xFFFF], 3
    times 10 db 0xCC
x124:
    int 49
    dw 0x8C5
    js strict near b49 + 0
    jns strict near b49 + 0
b49:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    xor word [bx+2], -64
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    or word [es:bx-28790], 0x800
    bsf ax, [es:bx-28790]
    btr word [dword 6256], 14
    add ax, di
    mov bp, 0xB00A
    db 0x66
    enter 4, 1
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [bx], edx
    db 0x66
    leave
    push edi
    pop ebx
    int 49
    dw 0x8D5
    jc strict near b50 + 0
    jnc strict near b50 + 0
b50:
    add sp, [fs:bp-16156]
    push esp
    pop ebp
    mov cx, 9
x125:
    mov byte [es:word 12306], 80
    xor bp, [dword 32888]
    xadd [es:dword 16397], edx
    loop x125
    inc word [es:dword 8206]
    xor edi, esi
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [es:dword 8200]
    mov cx, 0xFFFF
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    movsx ebx, byte [word 20608]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    pushfd
    popfd
    jg strict near x126
    xadd [es:word 53262], ax
x126:
    seto byte [es:word 20495]
    btc word [dword 4223], 14
    int 49
    dw 0x1
    push word b51
    ret
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b51:
    mov cx, 0x107E
    mov sp, 0xFFFF
x127:
    ret
x128:
    mov sp, 0xB003
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    lds dx, [fs:word 4336]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    mov eax, 3778244088
    popad
    mov [dword 8175], al
    cli
    sti
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xF6EA
    mov di, 0xF002
    mov cx, 7
    repne scasw
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    push word 0xB000
    push word b52
    retf
    times 11 db 0xCC
b52:
    fld qword [si+3]
    push di
    mov dx, x129
    call dx
    jmp strict near x130
x129:
    dec word [si+11278]
    movsx bx, byte [dword 37238]
    add [word 46955], dh
    ret 2
x130:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x1
    mov dx, 0
    div cx
    mov si, 0x48F5
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    lds esi, [fs:word 28916]
x131:
    verw word [si-20077]
x132:
    fld tword [esi+64]
    add sp, [fs:si+14028]
    push di
    mov dx, [ss:si+17840]
    pop bp
    mov dx, [fs:si+14030]
    mov sp, 1
x133:
    call strict near $ + 40
x134:
    mov sp, 0x7FE0
    fninit
    int 49
    dw 0x8D5
    jmp word [fs:word 12545]
b53:
    mov es, word [fs:si-10539]
    mov ax, 0xF000
    mov fs, ax
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xFFFF
    pushad
    mov ebp, 127
    popad
    xor [gs:si-7102], ax
    call word far [fs:esp-20185]
    jmp strict near x136
x135:
    movzx eax, word [si+27589]
    retf
x136:
    cmp [es:si+24591], ax
    push ax
    pop cx
    int 49
    dw 0x8D5
    push word 0x3286
    push word 0xA000
    push word b54
    iretw
    times 9 db 0xCC
b54:
    lgs si, [fs:esi+esi*2-192242]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [word 65534], -55
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x137:
    mov cr3, eax
x138:
    mov ss, word [fs:si+28944]
    mov esp, 0x4FE0
    jns strict near x139
    not edx
x139:
    call word far [fs:si+4374]
    jmp strict near x141
x140:
    lock cmpxchg [si+20603], edi
    aaa
    retf
x141:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    xor di, [esi-128]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    xor [gs:si+10051], dx
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x142:
    str word [es:si+12923]
x143:
    int 49
    dw 0x8C5
    jmp word [fs:esi-52966]
    times 14 db 0xCC
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b55:
    push word [si-19535]
    mov es, word [fs:esi-61153]
    mul ch
    mov sp, 0xFFFE
x144:
    iretd
x145:
    mov sp, 0x4FDE
    int 49
    dw 0x801
    push word 0x3A46
    push word 0x8000
    push word b56
    iretw
    times 22 db 0xCC
b56:
    push dx
    call word 0x9000:x146
    jmp strict near x147
x146:
    lock xor [esi-25663], ax
    mov word [word 38557], 3852
    mov dx, [fs:si+4385]
    retf 2
x147:
    sbb [gs:si+18953], si
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x148:
    bts word [es:dword 0x1FFFF], 3
x149:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [word 4306]
    rcl si, 3
    int 49
    dw 0xD5
    jmp word [fs:esp-7867]
b57:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x150:
    mov si, [ss:word 0xFFFF]
    times 10 db 0xCC
x151:
    mov edx, [word 41301]
    xor dx, 4096
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x152:
    db 0x66, 0xE9
    dd 0x39ABB
x153:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [word 19390], 10618
    dec bp
    call word 0xA000:x154
    jmp strict near x155
x154:
    mov [gs:dword 51714], dx
    neg di
    test cx, bx
    neg dword [gs:word 16107]
    retf
x155:
    push bx
    push ax
    call strict near x156
    jmp strict near x157
x156:
    mov cl, [word 23480]
x158:
    imul ax, [ss:word 0xFFFF]
    times 8 db 0xCC
x159:
    sub al, bl
    ret 4
x157:
    fldpi
    fild word [gs:word 39424]
    fild word [dword 64450]
    fprem
    fstp st1
    fstp tword [word 11191]
    int 49
    dw 0x8D5
    jc strict near b58 + 0
    jnc strict near b58 + 0
    times 18 db 0xCC
b58:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    int3
    push word 0xC031
    pop ss
    mov sp, 0x8CF0
    push word -122
    mov si, 0x1D14
    mov sp, si
    db 0x66
    enter 4, 0
    mov [ds:bp-24912], ecx
    db 0x66
    leave
    cbw
    mov bp, [fs:si-3055]
    mov si, 0x7BAE
    mov di, 0x7A0
    mov cx, 8
    repne scasd
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    popad
    mov si, 0xCE53
    mov es, si
    mov si, 0x3B38
    mov di, 0x6AD1
    mov cx, 33
    rep movsd
    int 49
    dw 0x8D5
    jmp strict near b59 + 0
b59:
    fnclex
    fldcw word [fs:di-14894]
    fld1
    fldz
    fdivp st1, st0
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    dec bx
    fst dword [es:dword 15053]
    fstp st0
    fstp st0
    fnclex
    fldcw word [fs:dword 12585]
    db 0x66
    enter 8, 0
    mov [ss:di-7781], esi
    db 0x66
    leave
    mov edx, [dword 27479]
    lea bx, [di-5749]
    call strict near x160
    jmp strict near x161
x160:
    mov si, [bx+si-21856]
    dec word [bx+di-17526]
    mov [gs:di+9883], ax
    ret
x161:
    lss sp, [fs:bx-949]
    pop word [bx+di-9333]
    int 49
    dw 0x8D5
    jmp word 0x9000:b60
    times 18 db 0xCC
b60:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [bx+5749], 6
    or [dword 27485], di
    mov cx, [esp+20470]
    push esp
    pop ebp
    sbb cx, si
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    shr si, 1
    mov bx, 0x3EC0
    xlatb
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    xchg cx, di
    push word [ds:bp-320]
    pop word [bx+1]
    int 54
    fldz
    fstp st0
    mov eax, [fs:ebp-3017]
    int 49
    dw 0x8C5
    jmp word 0xB000:b61
    times 16 db 0xCC
b61:
    mov ebp, 0x1
    mov word [word 28137], 0x3
    xor dx, dx
    div word [bx+12073]
    cmp eax, -93
    jc strict near x162
    movsx ecx, word [bx-21249]
    mov si, 0xF90C
x162:
    push ebp
    pop ebx
    mov ds, word [fs:bx+28978]
    int 49
    dw 0x8D5
    jmp strict near b62 + 0
    times 6 db 0xCC
    times ((((0x1000 - 41 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 41 - ($ - $$)) & 0xFFF) : 0) nop
b62:
    jnp strict near x163
    not ax
    mov ebx, [fs:ebp+20789]
x163:
    fst qword [gs:bp-5632]
    mov word [es:bp-25907], 8206
    mov [ds:bp+27887], eax
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    or word [ds:bp-1573], -39
    and cx, [ebp+2]
    mov di, [fs:bp+28985]
    int 49
    dw 0x8C5
    jmp word 0x8000:b63
b63:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push word [ds:bp+27887]
    pop word [es:di+16557]
    mov esi, 0x9CF1
    xchg esp, esi
    lea esp, [esp-1]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    popad
    mov edi, [word 47581]
    mov bx, 0x80EA
    xlatb
    mov sp, 1
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x164:
    push word [es:dword 31863]
x165:
    mov sp, 0x9D10
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    dec ebp
    push cx
    call strict near x166
    jmp strict near x167
x166:
    mov cx, [ss:esp-35088]
    mov word [es:bx+11333], 0x1
    xor dx, dx
    div word [es:word 44335]
    ret 2
x167:
    int 49
    dw 0x0
    jmp word [fs:word 12606]
    times 1 db 0xCC
b64:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    enter 0, 0
    mov [bx+10482], esi
    db 0x66
    leave
    push word 0xD854
    pop ds
    mov [esp+12255], bp
    mov dx, 0x1AC0
    int 49
    dw 0x0
    jmp word [fs:bx-4008]
    times 5 db 0xCC
b65:
x168:
    mov edx, dr6
x169:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    add ebp, 0
    adc [gs:word 32337], bp
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    call word [fs:bx-4006]
    jmp strict near x171
x170:
    dec word [ss:word 15608]
    mov cx, 0x34E0
    ret
x171:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    push di
    call strict near x172
    jmp strict near x173
x172:
    lahf
    btc word [gs:dword 63659], 13
    mov di, 0x2ACC
    ret 4
x173:
    int 49
    dw 0x1
    jmp word far [fs:bx-12196]
    times 2 db 0xCC
b66:
    pop ebx
    pop esi
    pop esi
    fnclex
    fldcw word [fs:di+9854]
    fldpi
    fldpi
    fmulp st1, st0
    mov ch, [es:esp-12877]
    fwait
    fstp st0
    fnclex
    fldcw word [fs:dword 12620]
    mov word [es:di-24556], -57
    mov edx, [fs:di+18050]
    mov cx, 0xD748
    mov es, cx
    mov ah, 73
    sahf
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x174:
    rcr word [es:dword 0x1D3E5], 3
    times 8 db 0xCC
x175:
    xor bp, ax
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ss:di-28224], esi
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fnsave [word 10924]
    frstor [di-32]
    mov di, 0x3B6C
    mov cx, 27
    mov eax, 0xE8599B8A
    rep stosd
    int 49
    dw 0x8C5
    jmp word [fs:di+13691]
    times 10 db 0xCC
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b67:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [ss:di+25384]
    push word 0xD8BD
    pop ds
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    or cx, si
    push word 0xC010
    pop gs
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [gs:di-15583]
    call word [fs:word 20822]
    jmp strict near x177
x176:
    mov di, 0x2843
    mov ax, [di+132]
    ret
x177:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    bswap esi
    int 49
    dw 0x8C5
    jmp word 0x9000:b68
    times 19 db 0xCC
b68:
    push dword 0x3A83
    popfd
    movzx edi, word [gs:di+14014]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    jno short x178
x178:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [word 13358]
    mov bp, [gs:word 3872]
    call strict near x179
    jmp strict near x180
x179:
    pushfd
    popfd
x181:
    pop word [es:word 0xFFFF]
x182:
    neg word [ss:word 21728]
    pop dx
    jmp dx
x180:
    int 49
    dw 0x8D5
    jmp strict near b69 + 0
    times 17 db 0xCC
b69:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    cmp dl, [esp+16344]
    mov di, [gs:word 57087]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:esp-19394]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x6CF0
    mov di, 0x1427
    mov si, 0x428
    mov cx, 3
x183:
    cmp [si], eax
    xor [di+4], eax
    add di, 2
    add si, 2
    dec cx
    jnz strict near x183
    int 49
    dw 0x8D4
    jmp word [fs:di+15663]
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b70:
    movsx eax, word [ss:si+24389]
    mov esi, 0xB3AC
    mov esp, esi
    push dword [ss:si-30917]
    pop dword [gs:word 62323]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    sar word [gs:di-5422], 1
    sub cx, bx
    mov si, [fs:si+23986]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x5410
    mov di, 0x6B70
    mov cx, 7
    rep stosd
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    fdivr qword [si-10897]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fld st1
    int 49
    dw 0x8D5
    jmp word 0xB000:b71
b71:
    dec dx
    pushfd
    popfd
    cmpxchg [si-1048], ah
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [si+5884], -61
    mov eax, 0xCEC
    mov dword [word 27528], 1016648977
    int 49
    dw 0x8D5
    mov cx, b72
    jmp cx
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b72:
    ja strict near x184
    mov edx, 0x6B0C
    movzx ebx, word [gs:si-2016]
    dec bp
x184:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fxam
    fnstsw ax
    and ax, 0xFDFF
    sahf
    push word 0xCDE8
    pop gs
    mov bx, 0x1420
    mov si, 0x530
    mov cx, 17
x185:
    push word [bx]
    pop word [si+4]
    mov ax, [bx+4]
    mov [si-4], ax
    add bx, 2
    add si, 4
    dec cx
    jnz strict near x185
    mov edx, 0x233A
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    and ch, [gs:di-16924]
    mov ebx, [fs:bx+7454]
    push esp
    pop edx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    jnz strict near x186
    mov dx, 0x57C
    shld word [bx+2141], bp, 1
    xor dx, di
x186:
    mov word [es:bx+si+6725], 0x1
    xor dx, dx
    div word [word 27544]
    int 49
    dw 0x0
    jmp word 0xA000:b73
    times 2 db 0xCC
b73:
    push word 0xDFF0
    pop ss
    mov sp, 0xA101
x187:
    xadd [fs:dword 0x10000], al
x188:
    mov si, 0x23EC
    mov di, 0x4B7C
    mov cx, 33
    rep stosd
    jecxz x189
    mov dx, [ebx+12]
x189:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fchs
    int 49
    dw 0x0
    jmp strict near b74 + 0
b74:
    xadd [bx+di+29897], ah
    int 54
    fadd dword [gs:bx+di-19883]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [bx-5923], 48
    or edx, eax
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jnz strict near x190
    inc byte [gs:bx+di+25169]
x190:
    int 49
    dw 0x8C5
    mov dx, b75
    jmp dx
    times 3 db 0xCC
b75:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x2
    or bp, 4
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x4430
    mov di, 0x4B7F
    mov cx, 0
    lodsb
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:word 20860], bp
    mov es, word [fs:bx+si-22009]
    mov cx, 6
    rcr word [bx-6063], cl
    lds ax, [fs:bx+si-13814]
    push dword 0x3283
    popfd
    mov dx, [fs:ebx-4544]
    push bx
    call strict near x191
    jmp strict near x192
x191:
    lea ebx, [ebx-6052]
    ret 2
x192:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    enter 0, 0
    mov [word 26639], ecx
    leave
    int 49
    dw 0x8D5
    jmp strict near b76 + 0
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
b76:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    enter 4, 0
    mov [ds:bp+si+26193], ebp
    leave
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [bx+di-19203], bp
    fcom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    mov di, x193
    call di
    jmp strict near x194
x193:
    mov [si+1946], ebp
    ret
x194:
    int 49
    dw 0x8D5
    jmp word 0x8000:b77
    times 20 db 0xCC
b77:
    into
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    movzx esi, byte [ebx+ebx*4-77224]
    inc word [ebx+2]
    shr dword [bx+24531], 2
    cmp esi, -14
    jl short x195
    sbb word [bx+27149], 6838
x195:
    fdivp st1, st0
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    mov bx, [es:bx+31604]
    mov ebp, 0xA0F7
    enter 8, 3
    bswap ebx
    leave
    rcl si, 3
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edx, -115
    pushfw
    popfw
    int 49
    dw 0x8D5
    jmp word 0xA000:b78
b78:
    push word 0xD000
    pop gs
    mov esi, 0x100E
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    lss sp, [fs:bp+si-16276]
    pushfd
    popfd
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xA173
    mov fs, word [fs:word 29045]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov esp, [fs:bp-20475]
    push dx
    pop bp
    rcr dword [ds:bp+si-15109], 1
    call strict near x196
    jmp strict near x197
x196:
    aam
    ret
x197:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, eax
    int 49
    dw 0xC4
    jmp strict near b79 + 0
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b79:
    shl bx, 1
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    sub [gs:si+12275], si
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x104E
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    cdq
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    mov di, di
    mov [si-1], si
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x700C
    mov di, 0x700
    mov cx, [fs:word 29052]
    rep stosd
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, [di+9519]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    ficom dword [es:si-26892]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    int 49
    dw 0x8D5
    jmp word 0xB000:b80
    times 23 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b80:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x700F
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x198:
    mul byte [ss:dword 0x20000]
x199:
    dec word [di-128]
    push esp
    pop ebp
    mov di, 0x6008
    mov si, 0xE008
    mov cx, 5
x200:
    cmp [si+4], ax
    push word [di+1]
    pop word [si+4]
    add di, 1
    add si, 4
    dec cx
    jnz strict near x200
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fcos
    fstp st0
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    lds dx, [fs:bp-20076]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    sub byte [si+8], 72
    jnz strict near x201
    mov dx, si
x201:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    cwde
    mov di, x202
    call di
    jmp strict near x203
x202:
    mov cx, 0x8001
    mov dx, 0
    div cx
    cmp [ds:bp+21426], ecx
    shr word [si], 5
    pop si
    jmp si
x203:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x81D2
    int 49
    dw 0xC5
    jmp strict near b81 + 0
    times 3 db 0xCC
b81:
    bts dword [gs:bp+4118], 27
    mov bp, 0x5FEA
    db 0x66
    enter 4, 2
    mov dword [ds:bp+31658], 524268971
    db 0x66
    leave
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push di
    call word 0xB000:x204
    jmp strict near x205
x204:
    adc ah, cl
    mov edi, [gs:ebp*4-85924]
    retf 2
x205:
    jg strict near x206
    cmp ebp, [gs:bp-20526]
    mov di, [fs:bp+4504]
    mov word [es:di+1791], 12267
x206:
    mov [ds:bp+25528], dl
    les si, [fs:bp-11875]
    int 49
    dw 0x8D5
    push word b82
    ret
b82:
    mov bp, 0x941C
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    imul di, [ds:bp+si+27756]
    mov dx, ax
    sbb ax, 2
    push word [es:si-176]
    pop word [gs:bp-29724]
    push ax
    push bx
    call strict near x207
    jmp strict near x208
x207:
    mov cl, 1
    sar word [gs:bp-17438], cl
    ret 4
x208:
    mov sp, 1
x209:
    push word [gs:ebp*4-139378]
    times 10 db 0xCC
x210:
    mov sp, 0x5FEA
    int 49
    dw 0x8C5
    push word 0xA000
    push word b83
    retf
    times 16 db 0xCC
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b83:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xBFFF
    pop gs
    cmp eax, [es:ebp-45]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0x21DF
    neg cx
    cmp di, [es:si+29197]
    mov cx, 9
x211:
    test [ds:ebp*8-273728], cx
    loope x211
    mov edi, 0xF39D
    or dword [si-11838], -16
    and ax, [gs:edi-21387]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov sp, 0xFFFF
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x212:
    ret
    times 11 db 0xCC
x213:
    mov sp, 0x5FEA
    int 49
    dw 0x8C5
    jmp strict near b84 + 0
b84:
    sbb bx, 16384
    not word [ds:bp-4216]
    int 51
    pushad
    popad
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [fs:di+15854]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    call word far [fs:bp+si+31636]
    jmp strict near x215
x214:
    cli
    mov ax, [fs:ebp-17033]
    sti
    cbw
    retf
x215:
    mov bx, 0x7C61
    xlatb
    les ebx, [fs:bx+si-11435]
    ror word [gs:word 31518], 1
    int 49
    dw 0x8D5
    jmp word 0x9000:b85
b85:
    mov word [ds:bp+1], 77
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x93B0
    mov edi, 0xF232
    mov ecx, 9
    std
    a32 scasw
    cld
    lfs esi, [fs:esi-33301]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [bx+si+2594], 124
    mov bx, 0xED5C
    xlatb
    and si, [gs:word 60651]
    mov cx, 2
x216:
    mov [ds:bp], dx
    loop x216
    mov ds, word [fs:bp-3051]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    add sp, -20471
    enter 0, 0
    mov [es:bp+551], ecx
    leave
    int 49
    dw 0x8D5
    jmp word [fs:bp-3049]
    times 9 db 0xCC
b86:
    mov [es:bp-20987], ecx
    imul edx
    call strict near x217
    jmp strict near x218
x217:
    mov dword [ds:bp-22812], 584757294
    movzx eax, byte [gs:word 35362]
    shld dword [dword 37916], ebp, 4
    ret
x218:
    lea bx, [bp+7681]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    bt dword [es:bx-21734], 7
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x219:
    inc word [ss:dword 0x10000]
    times 7 db 0xCC
x220:
    and si, [es:bp+17908]
    int 49
    dw 0x8C5
    jmp strict near b87 + 0
b87:
    call word [fs:bx-10727]
    jmp strict near x222
x221:
    mov dword [es:ebp-20990], 0x3
    xor edx, edx
    div dword [es:bx-28671]
    neg dword [es:bx]
    pop di
    jmp di
x222:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jno short x223
    movsx edi, bl
x223:
    fabs
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x941C
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    pushad
    popad
    or si, 4096
    cmpxchg [bx-7951], eax
    call strict near x224
    jmp strict near x225
x224:
    lock cmpxchg [bx-7307], bx
    mov word [bx-7681], 31
    mov cx, 0
x226:
    div cx
x227:
    cmp eax, esi
    sbb bh, [es:bp+6577]
    ret
x225:
    push word 0xC0C4
    pop es
    int 49
    dw 0x8D5
    push word 0xB000
    push word b88
    retf
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b88:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 9
x228:
    cmp di, si
    adc word [gs:word 16400], 40
    loope x228
    mov ebp, 0x1003
    db 0x66
    enter 32, 3
    db 0x66
    leave
    mov cx, 0x3314
    adc si, [gs:ebp*4+6714]
    cwd
    fadd qword [gs:bp+6]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    jl short x229
    mov word [gs:ebp+28566], 856
x229:
    int 49
    dw 0x8D5
    push word b89
    ret
    times 7 db 0xCC
b89:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    pushaw
    popaw
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x5306
    mov edi, 0x83BF
    mov ecx, [fs:esi+ebp*8-19171]
    a32 lodsw
    push si
    mov [es:bp+25532], dx
    mov di, 0x930F
    mov bx, 0x730C
    mov cx, 17
x230:
    mov word [bx+4], 0x55
    mov al, [di+1]
    add di, 1
    add bx, 4
    dec cx
    jnz strict near x230
    movzx edi, word [es:bp+di-8027]
    imul bx, [bx+si+23732]
    int 54
    fldpi
    fsin
    fstp st0
    push word 0xE000
    pop ss
    mov esp, 0xE008
    pushad
    mov edx, 2
    popad
    mov sp, [fs:bp+30780]
    push ecx
    pop esi
    mov di, 0x2
    int 49
    dw 0x801
    push word 0x3A42
    push word 0x8000
    push word b90
    iretw
    times 15 db 0xCC
b90:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    cdq
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    fdivp st1, st0
    mov di, 0x3410
    mov si, 0x7300
    mov cx, 5
x231:
    mov ax, [di-4]
    mov [si+8], ax
    inc word [si+8]
    mov word [si+1], 0x55
    add di, 2
    add si, 2
    dec cx
    jnz strict near x231
    cwd
    int 49
    dw 0x8D4
    jmp strict near b91 + 0
    times ((((0x1000 - 29 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 29 - ($ - $$)) & 0xFFF) : 0) nop
b91:
    fisub word [es:word 28023]
    int 54
    fild qword [es:di+1892]
    js short x232
    inc word [word 13210]
x232:
    mov esi, 0x3310
    mov edi, 0x93C5
    mov ecx, 1
    std
    a32 lodsw
    cld
    mov si, 0x2008
    mov di, 0x63BB
    mov cx, 8
    gs rep movsb
    int 49
    dw 0x8D4
b92:
    mov ecx, [di-4]
    jno short x233
    or si, 4096
x233:
    mov si, 0x1011
    mov di, 0xB3C0
    mov cx, [fs:bp+di-7041]
    std
    gs rep movsw
    cld
    xor [es:bp+si-27728], bh
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    xor eax, [ds:bp+di+20304]
    mov bp, [fs:bp+si-14284]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    xor edi, [ds:bp-11104]
    mov byte [gs:si+13155], 101
    imul word [gs:si+26628]
    int 49
    dw 0x801
    mov bx, b93
    jmp bx
b93:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fstp qword [ds:bp+si-19321]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:ebp-9770]
    sub bp, bp
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xFFFF
    mov cx, 0xE000
    mov ss, cx
    mov esp, 0x436B3FE0
    pushfd
    popfd
    rol dx, 1
    fmul dword [ds:bp+si+785]
    jnp strict near x234
    mov cl, 2
    ror word [ds:bp+si+4881], cl
    push si
    pop bp
    xor dx, [ds:bp+2101]
x234:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x7F
    mov ah, 224
    sahf
    fcom dword [gs:word 57352]
    fnstsw ax
    and ax, 0xFDFF
    les ebp, [fs:dword 43082]
    int 49
    dw 0x8C5
    jmp strict near b94 + 0
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b94:
    fchs
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    imul edx, [ds:bp], 1017829802
    sub dx, 1
    dec si
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    adc cx, di
    jg strict near x235
    movsx cx, byte [ds:bp+12281]
    mov edx, 0x328
x235:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lfs bp, [fs:bp+si-31430]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [ds:bp+si+22899]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    dec word [ds:bp-9863]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    adc [gs:bp-10631], dh
    int 49
    dw 0x8D5
    push word 0xB000
    push word b95
    retf
    times 7 db 0xCC
b95:
    aaa
    push word 0xF000
    pop fs
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
x236:
    shl word [fs:word 0xFFFF], 1
x237:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    or bl, [gs:bp+30328]
    push esp
    pop edi
    fild dword [ds:bp+di+6853]
    fxtract
    fstp qword [gs:bp-2446]
    fstp dword [ds:edi-1131085692]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    sub ax, 1
    int 49
    dw 0x8D5
    push word 0x3216
    push word 0x9000
    push word b96
    iretw
b96:
    jge short x238
    cmp ebp, -4
x238:
    sar word [gs:bp+31871], 1
    mov [di+9692], ebx
    fcomp dword [gs:si-6814]
    int 54
    fld tword [gs:bp+si-31117]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x239:
    db 0x66, 0xE9
    dd 0x4BB78
x240:
    mov sp, 1
x241:
    push cx
x242:
    mov sp, 0x3FE0
    mov ax, [ds:bp+si+30283]
    sbb edi, [word 16416]
    dec si
    int 49
    dw 0x8D5
    jmp strict near b97 + 0
b97:
    les ebp, [fs:bp+si+26672]
    test byte [dword 17166], -78
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [si-32709]
    fild word [gs:ebp+8164]
    fprem
    fstp st1
    fstp tword [si-31991]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push edx
    mov eax, [word 62188]
    call strict near x243
    jmp strict near x244
x243:
    push bp
    pop bp
    push eax
    pop esi
    xor [gs:word 62450], si
    adc cx, 2
    ret
x244:
    mov cx, 2
x245:
    movsx edx, word [es:word 35633]
    xor bx, cx
    loopne x245
    pushad
    mov edx, 109
    popad
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xD000
    pop ss
    mov esp, 0x8FFE
    push esp
    pop ebp
    int 49
    dw 0x8C5
b98:
    add di, [ds:bp-27887]
    call strict near x246
    jmp strict near x247
x246:
    lea bx, [bp-8175]
    adc bx, 4
    mov di, [fs:bp-32308]
    mov ebp, [gs:bp+di+28689]
    ret
x247:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    les dx, [fs:di-7733]
    fbld tword [di-31990]
    fstp st0
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 689
    btr word [bx+di-689], bx
    int 49
    dw 0x1
    jmp word far [fs:esp-32302]
    times 14 db 0xCC
b99:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [bx], 22768
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xDC62
    pop gs
    fbstp  [bx+4191]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fild dword [es:di-28673]
    fxtract
    fstp qword [es:bx+23308]
    fstp dword [bx+23429]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x72F0
    mov edi, 0xB003
    mov ecx, [fs:bx+si-973]
    a32 rep movsd
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    xor cx, dx
    fst qword [word 29455]
    or bx, [ss:bx+3439]
    add ch, [ss:si-21261]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov [si+15651], si
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    sbb bl, [ss:di+31777]
    int 49
    dw 0x8D5
    jmp word 0x9000:b100
    times 1 db 0xCC
b100:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push ax
    mov dx, [di-27923]
    pop si
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:di+14823], bp
    mov [edi+124], esi
    ror word [di+8], 1
    lea ax, [edi*4-135265]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    shrd word [es:edi-8215], cx, 1
    mov si, bp
    int 49
    dw 0xC5
    jmp strict near b101 + 0
b101:
    mov si, 0x5FBF
    mov di, 0xEFBF
    mov cx, 64
    ss rep movsw
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fcomp qword [ss:edi-53307]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x248
    jmp strict near x249
x248:
    btr si, 6
    mov [es:word 38896], ax
    ret
x249:
    mov bx, [ss:di+8121]
    mov word [ss:di+4065], -8
    bswap ecx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
x250:
    mov word [fs:word 0xFFFF], 5
x251:
    mov ebp, [ss:di+20418]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    movzx esi, word [es:di+20415]
    mov cl, 1
    ror dx, cl
    int 49
    dw 0x801
    jmp word 0xB000:b102
b102:
    pushaw
    popaw
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xFFFF
    add edi, 0
    jp short x252
x252:
    jnc strict near x253
    mov [es:edi*8-427471], al
x253:
    push word 0xC800
    pop es
    lea dx, [di+12227]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fldz
    fstp st0
    int 49
    dw 0x8D5
    jmp word 0x9000:b103
b103:
    mov sp, 0xFFFF
x254:
    ret
x255:
    mov sp, 0x8FFE
    mov [di+4814], edi
    fldpi
    fcom dword [es:edi*2-85850]
    fnstsw ax
    and ax, 0xFDFF
    lea esp, [esp-8]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-8]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x256:
    shl word [ss:word 0xFFFF], 1
    times 3 db 0xCC
x257:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0xFFFF
    jnc short x258
    or edi, 0x1000000
    bsf edi, edi
x258:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    push esp
    pop edx
    int 49
    dw 0x40
    jmp strict near b104 + 0
    times 18 db 0xCC
b104:
    mov dx, [es:word 26608]
    mov ecx, 14
    shr word [word 33560], cl
    push word [es:word 16383]
    pop word [word 29464]
    call strict near x259
    jmp strict near x260
x259:
    mov word [word 25360], 93
    mov di, [fs:word 12760]
    pop di
    jmp di
x260:
    mov ebp, [es:word 8192]
    int 49
    dw 0xC5
    jmp word 0xB000:b105
    times 9 db 0xCC
b105:
    push dword 0xA010
    pop esp
    cmp edi, 37
    pushfw
    popfw
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    jns short x261
    mov bp, [fs:word 20954]
x261:
    fcom dword [ss:word 25968]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    cli
    sti
    mov edi, [es:word 40988]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 35
    btc dword [ss:di+5874], edi
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [di]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    imul ebp, [es:di+5672]
    rcl cx, 7
    add bp, 2
    mov dx, 0xCC93
    int 49
    dw 0x8D5
    jmp word 0x8000:b106
b106:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lgs ecx, [fs:di+4540]
    fld dword [ss:edi+4057]
    cmp word [ss:dword 16382], 24324
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    movzx edi, word [word 31]
    movzx eax, word [word 17166]
    les bx, [fs:ecx-8860]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cmp ax, [ss:bx+19696]
    int 49
    dw 0x8D5
    jmp word far [fs:bx+15434]
    times 7 db 0xCC
b107:
x262:
    cmp [fs:dword 0x80000000], eax
x263:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 119
    mov sp, 0xFFFF
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x264:
    pop word [bx]
x265:
    mov sp, 0xA00C
    shr dh, 6
    mov esi, 0x59E4
    mov edi, 0xEFFF
    mov ecx, 33
    a32 cmpsd
    mov cx, 20
x266:
    and edi, [es:bx+si-16255]
    movsx edi, word [es:word 4095]
    mov di, [es:bx+6749]
    loopne x266
    test bl, bh
    shrd dword [bx-128], edx, 1
    int 49
    dw 0xC5
    jmp strict near b108 + 0
    times 7 db 0xCC
b108:
    mov bp, 0x654C
    xchg sp, bp
    push ax
    pop ax
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x267:
    db 0xF0
    test [es:bx+si-3983], ebx
x268:
    add al, [bx+si-15467]
    mov ebx, 0x30F
    mov dx, [bx+si-23020]
    int 49
    dw 0x8D5
    jmp word 0x9000:b109
    times 15 db 0xCC
b109:
    fldpi
    mov ax, 0xFF
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x4304
    mov edi, 0x9000
    mov ecx, 3
    a32 movsd
    adc esi, [edi+4116]
    popad
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bp, -4
    fldz
    rcr bx, 1
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0xD1937, 0xFFFFF, 0xF3, 0xC
    DESC 0xC1003, 0xFFFFF, 0xF2, 0xC
    DESC 0xCA7AB, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xBD227, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xCFBA8, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xBFFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0xBC09E, 0xFFFFF, 0xF3, 0xC
    DESC 0xC0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0xC04EF, 0xFFFFF, 0xF3, 0xC
    DESC 0xD0EEB, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0x5479A932, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF3, 0xC
    DESC 0xBF4C3, 0xFFFFF, 0xF3, 0xC
    DESC 0x6CED22BA, 0xFFFFF, 0xF2, 0xC
    DESC 0xE0000, 0xFFFF, 0xF3, 0x0
    DESC 0xC0000, 0xFFFF, 0xF3, 0x0
    DESC 0xD0000, 0xFFFF, 0xF2, 0x0
    DESC 0xDFF00, 0xFFFF, 0xF3, 0x0
    DESC 0xE0010, 0xFFFF, 0xF2, 0x0
    DESC 0xC8000, 0xFFFF, 0xF3, 0x0
    DESC 0xC0031, 0xFFFF, 0xF3, 0x0
    DESC 0xE0000, 0xFFFF, 0xF2, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
fttab:
    dw x1, x2
    dw x5, x6
    dw x8, x9
    dw x11, x12
    dw x20, x21
    dw x30, x31
    dw x32, x33
    dw x34, x35
    dw x36, x37
    dw x38, x39
    dw x51, x52
    dw x58, x59
    dw x60, x61
    dw x64, x65
    dw x68, x69
    dw x72, x73
    dw x74, x75
    dw x79, x80
    dw x81, x82
    dw x85, x86
    dw x92, x93
    dw x97, x98
    dw x100, x101
    dw x104, x105
    dw x109, x110
    dw x113, x114
    dw x115, x116
    dw x123, x124
    dw x127, x128
    dw x131, x132
    dw x133, x134
    dw x137, x138
    dw x142, x143
    dw x144, x145
    dw x148, x149
    dw x150, x151
    dw x152, x153
    dw x158, x159
    dw x164, x165
    dw x168, x169
    dw x174, x175
    dw x181, x182
    dw x187, x188
    dw x198, x199
    dw x209, x210
    dw x212, x213
    dw x219, x220
    dw x226, x227
    dw x236, x237
    dw x239, x240
    dw x241, x242
    dw x250, x251
    dw x254, x255
    dw x256, x257
    dw x262, x263
    dw x264, x265
    dw x267, x268
ktab:
    times 35 db 0
    dd 0x200C
    times 2 db 0
    dw 0
    dw 0x37E
    times 1 db 0
    dw 0x37F
    dw 0x2114
    times 4045 db 0
    dw 0x209C
    dw 0xE9C7
    dw b6
    times 3 db 0
    dw 4
    dw 0x33CE
    dw 0xC7FF
    dw b8
    dw 0xB000
    dd 0x9003
    dw 0x7E03
    dw 0x99E8
    dw 0xC000
    dw 0xD537
    dd 0xEC8D
    dw 0xC050
    dw 0x2
    times 1 db 0
    dw b11
    dw 0x8000
    dw 0xEBA5
    times 1 db 0
    dw x17
    dw 0xBD03
    times 3 db 0
    dw 0x7F
    times 1 db 0
    dw 0x37B
    dw 0x37F
    dw b13
    dw 0x8000
    times 2 db 0
    dw 0x7B08
    dd 0x6000
    times 2 db 0
    dw b14
    dw 0xB000
    times 2 db 0
    dw 0x554A
    dw 100
    dw 199
    dw b17
    dw 0xFFFF
    dd 4
    dd 3
    times 1 db 0
    dw b19
    dw b20
    dw 0xA000
    times 3 db 0
    dw x42
    dw 0xB000
    dw 0xFF
    dd 0x7024
    dw 0x35F
    dw 0x37F
    dw 0xBFFF
    times 1 db 0
    dw 0x80
    dw 0xBFFF
    dw 0x35F
    dw 0x37F
    times 3 db 0
    dw x49
    dw 0x37F
    dw 0xA27
    dw 0x37B
    times 2 db 0
    dw 0x37F
    dw 0x35F
    dw 0x37F
    dw 0x7026
    dw 0x4CF3
    dw 0xC031
    dw 0x37F
    dd 0x2021
    dw x66
    dw x70
    times 2 db 0
    dw 0x37E
    dw 0x37F
    times 3 db 0
    dw x76
    dw 0x4030
    dw 0x37E
    times 3 db 0
    dw 0x37F
    dw 0xCB9E
    times 2 db 0
    dw 0x3BB8
    times 1 db 0
    dw 0x7BF7
    dw 0xB010
    dw 0xF000
    dw 0xFFFF
    dw 0xC7FF
    dw 0x123F
    dw 0xE976
    dw 100
    dw 199
    dd 0x4ADB
    dw 0x7FFE
    dw 0xF000
    times 3 db 0
    dw b48
    dw 0x8000
    times 3 db 0
    dw 0xD000
    times 1 db 0
    dw x121
    dw 0xA000
    dw 0x9
    dw 0x207D
    dw 0xC001
    dd 0x3A2E
    dw 0xCE44
    dw 0xCFDD
    dw 0x5162
    times 3 db 0
    dw b53
    dw 0xC7FF
    times 2 db 0
    dw x135
    dw 0xA000
    dw 0xFFFF
    dw 0xC160
    dw 0xE000
    dd 0x4FE0
    dw x140
    dw 0xB000
    dw b55
    times 3 db 0
    dw 0xC786
    dw 0xABC4
    times 1 db 0
    dw b57
    dw 0x11B9
    dw 0x37B
    dw 0x37F
    dw 0x1CF6
    dw 0xC031
    dd 0x9846
    dw 0xB962
    times 1 db 0
    dd 0x6D01
    dw 0x8C4
    times 2 db 0
    dw b64
    times 2 db 0
    dw b65
    dw x170
    dw b66
    dw 0xA000
    dw 0x35F
    dw 0x37F
    dd 0x8ABD
    times 1 db 0
    dw b67
    times 1 db 0
    dw x176
    times 2 db 0
    dw 0x1431
    dw b70
    dw 0x6F61
    dd 0x632F
    times 3 db 0
    dw 0xDD90
    times 1 db 0
    dw 0xAA50
    dw 0xC7FF
    times 1 db 0
    dw 0x4AFF
    dw 0x5FF4
    dw 0xE001
    dw 0xF000
    times 1 db 0
    dd 0x5FEC
    dw 1
    dw 0x6015
    dw 0xB9C6
    dw 0xFFFF
    times 3 db 0
    dw 0x93A0
    dw 0xB9C9
    dd 0x136D
    dw x214
    dw 0x8000
    dw 0xE5
    dd 0xC5DE
    dw 0xC6DE
    dd 0xBB90
    dw 0xE897
    dw 0xD4CF
    dw b86
    times 1 db 0
    dw x221
    times 3 db 0
    dd 4
    dw 0x2002
    times 1 db 0
    dw 1
    times 2 db 0
    dw 0xCE72
    dw 0x100B
    dd 0x318
    dw 0xDAFD
    dw 0xC997
    dw 0xEFFE
    dd 0x802C
    dw 0xD14D
    dw 0x9001
    dw 0xFFFF
    dw 0xC000
    dw b99
    dw 0xA000
    dd 7
    dw 0xFF
    dw 0x30D
    times 3 db 0
    dd 0x5481
    dw 0xD7F0
    dw 0x359F
    dw 0xC800
    dw b107
    dw 0xA000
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
    mov dword [NIDT + 3 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 4 * 8], 0x00080000 + h0i
    mov dword [NIDT + 4 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 50 * 8], 0x00080000 + h0i
    mov dword [NIDT + 50 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 51 * 8], 0x00080000 + h0i
    mov dword [NIDT + 51 * 8 + 4], 0x0000EF00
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
    mov ecx, 1148
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x9F0AA7E9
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
    mov edi, 0x80
x269:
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
    jb x269
    mov edi, 0xC0
x270:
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
    jb x270
    mov edi, 0xE0
x271:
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
    jb x271
    mov edi, 0xF0
x272:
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
    jb x272
    mov edi, 0x27
x273:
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
    jb x273
    mov edi, 0x28
x274:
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
    jb x274
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    push dword 0xD000
    push dword 0xEEFA
    push dword 0xD062
    push dword 0xD36A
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
