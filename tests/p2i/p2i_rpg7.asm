; p2i_rpg7: random 32-bit and 16-bit code of level 3 whose pages keep vanishing, 7 of 21: every block's registers, flags and memory. The words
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
; h_dp: random level 3 code under demand paging (mkrand6.py ): seed 10, 110 blocks, at most 9 pages there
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
NFT   equ 44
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
    times ((0x1000 - 16 - ($ - $$)) & 0xFFF) nop
s0:
    mov eax, 0x150002
    mov ecx, 0x15BFF8
    mov edi, 0x150001
    mov ebx, [ds:edi+1]
    movzx eax, byte [ds:edi+49015]
    movzx edi, byte [ds:edi-37092]
    movzx ecx, byte [ds:ecx+1]
    movzx eax, byte [ds:0x140002]
    mov eax, [ds:0x1487F0]
    mov eax, [ds:0x15CFFD]
    mov ecx, 0x1472BF
    mov ecx, [ds:ecx-7954]
    push edi
    pop ecx
x1:
    mov ecx, strict dword 0x1497F0
x2:
    mov edi, strict dword 0x14E004
    ret
    times ((0x1000 - 50 - ($ - $$)) & 0xFFF) nop
s1:
    mov eax, 0x15D002
    mov ecx, 0x1561CD
    mov edi, 0x151001
    mov ebx, 0x14A008
    mov ecx, 0x14A009
    movzx edi, byte [ds:eax+4094]
    movzx ebx, byte [ds:ecx+2]
    mov ecx, [ds:eax-110562]
    movzx eax, byte [ds:eax-4106]
    xor eax, [ds:0x15E001]
    xor ecx, [ds:0x14CDB2]
x3:
    mov ecx, strict dword 0x143131
x4:
    mov edi, strict dword 0x7FFFFFFF
    ret
    times ((0x1000 - 31 - ($ - $$)) & 0xFFF) nop
s2:
    mov ebp, 0x144FFF
    mov esi, 0x15AFF8
    mov edx, 0x14503F
    mov esi, [ds:ebp+12]
    add ecx, [ds:ebp+16616]
    mov esi, 0x15EFFD
    push ecx
    pop edx
    mov esi, [ds:esi-40949]
x5:
    mov esi, strict dword 0xFFFF
x6:
    mov edx, strict dword 0x14503F
    ret
    times ((0x1000 - 9 - ($ - $$)) & 0xFFF) nop
s3:
    mov esi, 0x14AFFE
    mov eax, 0x157FF0
    mov edi, 0x143378
    movzx ebp, byte [ds:esi-40950]
    movzx esi, byte [ds:eax-84988]
    mov ebp, [ds:eax+16]
    movzx ebp, byte [ds:edi+85236]
    mov ebp, [ds:edi+132]
    push ebp
    pop edi
    movzx edi, byte [ds:eax-1]
    mov esi, 0x157FF3
    mov esi, [ds:esi-3]
    movzx edi, byte [ds:eax+8]
x7:
    mov eax, strict dword 0x157FF3
x8:
    mov edi, strict dword 0x157FF3
    ret
    times ((0x1000 - 55 - ($ - $$)) & 0xFFF) nop
s4:
    mov edi, 0x148FF8
    mov edx, 0x149008
    mov ebp, 0x148FF8
    mov esi, [ds:edx+48]
    add ebp, [ds:ebp+140]
    mov edi, 0x148FF8
    mov edi, 0x148FF8
    mov edi, [ds:edx+24568]
    mov edx, 0x151A73
    mov ebp, [ds:edx+47219]
    push edx
    pop esi
    push edi
    pop esi
x9:
    mov edx, strict dword 0x159826
x10:
    mov ebp, strict dword 0x156FF0
    ret
    times ((0x1000 - 34 - ($ - $$)) & 0xFFF) nop
s5:
    mov ecx, 0x152FF9
    mov edi, 0x153000
    mov ebp, 0x1528F3
    mov ecx, [ds:edi+12]
    push eax
    pop eax
    mov ecx, [ds:ebp+8]
    push edi
    pop ecx
    mov edi, [ds:edi-47206]
    mov eax, [ds:ebp-30966]
    mov ebp, [ds:ebp+124]
x11:
    mov edi, strict dword 0x141966
x12:
    mov ebp, strict dword 0x1
    ret
lstart:
BITS 32
b0:
    or ebx, ebp
    mov ebp, 0x178020
    enter 8, 2
    leave
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    lgs edi, [ebp+106499]
    call strict near s1 + 0
    mov ecx, 3
    sar ebx, cl
    cmpxchg [edi-2146146319], si
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near s1 + 0
    mov dword [fs:0x120001 + x4], 0x1552C3
    int 50
    call strict near s1 + 65536
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [ebp+106506]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x13 + 0
    jmp strict near x14
x13:
    mov cx, 0xC051
    mov dx, 0
    div cx
    add ecx, [ebp-110628]
    cdq
    ret
x14:
    int 49
    dw 0x8D5
    jmp strict near b1 + 196608
b1:
    mov esi, 0x15A000
    mov edi, 0x159003
    mov ecx, [ds:1646636]
    ss rep movsd
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    xor ebx, [edi+64]
    mov dx, ax
    mov dword [ds:esi*4-4251681], 1281156862
    mov edi, [esi+124]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    xor dword [es:0x120001 + x10], 0x7FEA900F
    call strict near s4 + -65536
    push edi
    push ebp
    call dword far [fs:edx*4-4022373]
    jmp strict near x16
x15:
    mov ebx, [ds:ecx*4+1638457]
    test di, 16384
    mov ecx, [ecx+ecx*2+1646653]
    mov bx, [ecx+86012]
    retf 8
x16:
    int 49
    dw 0x8C5
    jmp dword 0x63:b2 + 0x0
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b2:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    smsw word [edx+ecx*4-5369918]
    call dword far [1638465]
    jmp strict near x18
BITS 16
x17:
    inc bp
    mov ebx, 0x1575E3
    a32 xlatb
    o32 retf
BITS 32
x18:
    mov gs, word [ebx+248420]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    js short x19
    mov [ds:ebp-2146002774], eax
x19:
    fldz
    mov dx, 0x92
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xFF
    fild dword [gs:2148921340]
    fxtract
    fstp qword [edx+5401]
    fstp dword [edx-8346]
    movzx ebp, word [ecx+110341]
    mov ebx, [edx+270263]
    mov ax, 0xDFFC
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x356
    in eax, dx
    int 49
    dw 0x8D5
    jz strict near b3 + 196608
    jnz strict near b3 + 196608
b3:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    or ebp, [esp-125408]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    call dword [ecx+343886]
    jmp strict near x21
x20:
    shld ebx, ebp, 4
    sub cl, dh
    ret
x21:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov eax, 184
    bound eax, [ds:eax*4+1645938]
    mov esi, 0x146AA3
    mov [fs:0x130001 + x8], esi
    int 50
    call strict near s3 + -131072
    mov ecx, 5
x22:
    xor [ds:eax*4-4227025], ah
    mov [eax+eax*4-5673338], dh
    xor esi, [1409019]
    loope x22
    int 49
    dw 0x8C5
b4:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    sub esi, -4
    mov ebp, 0x178002
    enter 32, 2
    mov edi, 0x157B57
    leave
    rcl bl, 6
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    enter 4, 0
    mov [edi-7000], ebx
    leave
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ebp-229018], dh
    movzx ebx, byte [edi]
    int 49
    dw 0xD5
    push dword 0x3202
    push dword 0xB3
    push dword b5
    iretd
BITS 16
b5:
    lss sp, [ebp+98392]
    push bp
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [fs:edi+19322]
    pop dword [ds:dword 1409015]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov es, word [gs:edi-2147236601]
    push word [dword 1335294]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 0x14D968
    fdiv dword [ds:dword 1339384]
    call dword 0x53:x23 + 0x0
    jmp strict near x24
BITS 32
x23:
    add edi, ebx
    or edi, 4096
    retf
BITS 16
x24:
    mov [es:bp+28908], di
    imul word [es:bp+8416]
    int 49
    dw 0x801
    push dword 0xBB
    push dword b6
    o32 retf
    times 21 db 0xCC
b6:
    pushad
    mov ebx, 128
    popad
    test word [es:bp-2592], 11645
    rol byte [es:bp+28942], 1
    mov word [es:bp+30492], 29
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    jnp short x25
    cmp [ecx-4], al
x25:
    ror cl, 3
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fld qword [es:word 12536]
    jbe strict near x26
    mov [es:bp-16147], ah
x26:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xFF
    mov ss, bp
    mov sp, 0xB004
    cmp ecx, 18
    pushfw
    popfw
    int 49
    dw 0x8D5
    jmp dword far [fs:ebp+147297]
    times 22 db 0xCC
BITS 32
b7:
    call dword [ds:ebp+139114]
    jmp strict near x28
x27:
    inc edi
    sub [ds:1413120], eax
    pushfd
    popfd
    ret
x28:
    int 54
    fldpi
    fcos
    fstp st0
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0xAB:x29
    jmp strict near x30
BITS 16
x29:
    mov bx, 0x1FF8
    xor edx, [gs:ebp+2147397369]
    mov byte [dword 1388544], -72
    o32 retf
BITS 32
x30:
    mov edx, [ds:ebp*8-10643447]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, 0x5B
    mov ss, dx
    mov esp, 0x172020
    cmp ebp, ecx
    pushfd
    popfd
    sidt [ebp-135428]
    int 54
    fld tword [ebp-88335]
    dec word [ebp-160110]
    lea esi, [ebp+ebp*8-12175607]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    int 50
    fadd dword [ebp-78079]
    fldz
    int 49
    dw 0x8D5
    jmp dword 0xF3:b8 + 0x0
    times 23 db 0xCC
    times ((((0x1000 - 35 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 35 - ($ - $$)) & 0xFFF) : 0) nop
b8:
    mov dword [1355784], 38
    adc esi, 1
    mov di, 0xFF
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    sbb eax, [ebp-127223]
    mov eax, 0x156825
    xor dword [ebp-69885], 35
    mov ebx, 0x143100
    mov esi, 0x14BFF8
    mov ecx, 17
x31:
    add eax, [ebx+8]
    add ebx, 4
    dec ecx
    jnz strict near x31
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    jecxz x32
    mov [ecx+1358655], edx
x32:
    mov [ebx+76041], si
    fbld tword [esi-128]
    fstp st0
    lea ebx, [ebp-143614]
    int 49
    dw 0x8D4
    jmp strict near b9 + 196608
b9:
    mov byte [esi+69642], -78
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    cmp cx, si
    rcr ecx, 3
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    cmp si, bx
    pushfd
    popfd
    adc [esi+8198], dl
    mov esp, [es:ebp-1228706]
    ftst
    fnstsw ax
    and ax, 0xFDFF
    sahf
    shld cx, dx, 1
    push dword [ebx+32768]
    push dword 0x1457A1
    call word 0xDB:0xD61E
    add bh, [1359867]
    mov ebp, 0x14C074
    push ebp
    pop ecx
    int 49
    dw 0x8D5
    jmp strict near b10 + 0
b10:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    add esp, [ds:esi*4-3776364]
    push dword -22
    call strict near x33 + 0
    jmp strict near x34
x33:
    mov dh, [esi+40968]
    ret
x34:
    push word -26
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ds:0x130001 + x3], 0x14AE7C
    call strict near s1 + 0
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    bt ebx, 20
    movzx eax, dx
    sbb byte [ds:edi*8-9799192], 16
    mov esi, 0x146001
    mov edi, 0xB0EF
    mov ecx, [ebp+294919]
    std
    repe scasb
    cld
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    test ecx, 54
    int 49
    dw 0x8C5
    jmp strict near b11 + -196608
    times 23 db 0xCC
b11:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fild dword [gs:esi+ebp*4+2142051884]
    fxtract
    fstp qword [ss:esi*2-1253378]
    fstp dword [esi+esi*4-5341188]
    add ecx, 2133352594
    fadd dword [esi-10116]
    cmp dword [esi+78004], 92038233
    sbb ax, [ebp+64]
    enter 8, 0
    mov [ds:esi*2-1236995], eax
    leave
    int 49
    dw 0x8D5
    jmp strict near b12 + 65536
b12:
    mov [esi+81916], ebp
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    or eax, edx
x35:
    lgdt [ds:esi*4-3960836]
x36:
    mov ecx, 0x7
    mov edx, 0
    div ecx
    mov [ebp], si
    mov eax, [esi+319614]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xBF
    lar edx, esi
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    xor cl, bh
    mov byte [esi+49081], 57
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near s1 + 0
    int 49
    dw 0x0
    jmp strict near b13 + 65536
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
b13:
    add ebp, 0
    pushfd
    popfd
    call dword [esi+344004]
    jmp strict near x38
x37:
    or edx, 0x800000
    bsr edx, edx
    in al, 0x42
    mov esi, [edi+ecx*2-2695258]
    dec dword [1360000]
    ret
x38:
    mov dh, [ds:ecx*4-4102640]
    mov esi, [ecx+ecx*2-2689904]
    dec dword [ss:ecx+16]
    dec word [1359991]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x146ABE
    xlatb
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D4
    jmp dword 0xAB:b14
    times 7 db 0xCC
BITS 16
b14:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    popad
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x39:
    jmp word 0xCB:0x5
x40:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0x15DCC9
    a32 xlatb
    rol word [ebx-85191], 5
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 34
    bts word [ds:ebx-97481], ax
    mov cx, 0x8ED1
    mov [es:bx-19417], ebp
    int 49
    dw 0x1
    jmp word 0xBB:b15
    times 7 db 0xCC
b15:
    mov bp, 39
    btr word [ebx-93385], bp
    ficom word [ebx+ebx*2-2865554]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    mov cx, 9
x41:
    mov eax, [es:word 12524]
    mov bp, [ds:dword 1318916]
    loop x41
    cmp ecx, 21
    jbe strict near x42
    cdq
x42:
    mov di, [es:word 19113]
    push ax
    mov cx, [es:word 16616]
    pop di
    cmp bp, [esp-45048]
    fild dword [es:word 61684]
    fxtract
    fstp qword [es:word 57576]
    fstp dword [es:word 16656]
    mov edx, [es:word 16624]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov edx, [dword 1642494]
    int 49
    dw 0x8D5
    jmp dword 0xF3:b16 + 0x20000
    times ((((0x1000 - 30 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 30 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b16:
    les eax, [edx+270327]
    rcl dword [edx+124], 1
    call strict near s5 + 0
    rol al, 1
    int 49
    dw 0x801
    jmp strict near b17 + 65536
b17:
    push dword 0x6F
    pop fs
    xor edx, [gs:2148896767]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, -4
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    xor ebp, [edi-2406]
    mov dword [edi+1], 2079058345
    mov [ds:1382811], edx
    inc dword [edi+edi*8-10439179]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [edi+edi*4-5268888]
    int 49
    dw 0x8D5
    jmp strict near b18 + -131072
b18:
    cmp al, ah
    mov ebx, [fs:6567]
    fild word [ds:edi*8-9220490]
    pushaw
    popaw
    add esp, [edi+341670]
    enter 16, 0
    mov [edi+67218], eax
    leave
    fabs
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near s2 + 65536
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [gs:edi-2147483640], esi
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near x43 + 0
    jmp strict near x44
x43:
    mov edi, [edx+61376]
    mov ebp, 0x143593
    mov bx, [ss:edx+47608]
    or eax, 0x40
    bsr edx, eax
    ret
x44:
    mov ebx, 0x151FFF
    mov ebp, 0x15DFFC
    mov ecx, 8
x45:
    push dword [ebx+1]
    pop dword [ebp+4]
    movzx eax, byte [ebx-4]
    add ebx, 4
    add ebp, 4
    dec ecx
    jnz strict near x45
    mov ecx, 5
x46:
    mov byte [ebp], 99
    mov ebx, [ds:ebp*2-1433616]
    dec dword [ss:ebp-20511]
    loope x46
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ebp+1], dx
    int 49
    dw 0x8D4
    cmp bp, cx
    jc strict near b19 + 65536
    jnc strict near b19 + 65536
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
b19:
    sub [ebp+3], ax
    fild dword [ds:esi*4+1138467]
    test edx, ebx
x47:
    and dword [es:dword 0x10000], 3
x48:
    call strict near s2 + -65536
    mov dword [ds:0x120001 + x5], 0x142409
    int 50
    call strict near s2 + -65536
    mov ecx, 0x172FE0
    mov esp, ecx
    push dword 112
    call strict near s2 + 65536
    mov ah, 116
    sahf
    fninit
    int 49
    dw 0xD5
    jmp dword [esp+122932]
b20:
    call strict near x49 + -65536
    jmp strict near x50
x49:
    mov ebp, 0x2
    ret
x50:
    fild word [esi-1]
    mov ebp, 0x172002
    xchg esp, ebp
    lea esp, [esp+1]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi+esi*8-10505981], edi
    mov dx, ax
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    xchg dx, bp
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    lea esi, [esi+116460]
    xor esi, [esi-47865]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [1642516]
    int 49
    dw 0x8C5
    jmp strict near b21 + 131072
    times 13 db 0xCC
b21:
    mov ebp, 0x17C002
    xchg esp, ebp
    push esp
    pop eax
x51:
    mov byte [es:dword 0x10001], 5
x52:
    sub esp, 221178
    pop dword [fs:esp-1253324]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x154FFF
    mov edi, 0xCFFA
    mov ecx, [ebp+135189]
    repe cmpsd
    mov [fs:ebp-1482693], si
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    xor ecx, -4096
    int 49
    dw 0x8C5
    mov ecx, b22 + 0x30000
    jmp ecx
    times 4 db 0xCC
b22:
    neg si
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    jz strict near x53
x54:
    sete byte [es:dword 0x10000]
x55:
x53:
    jc strict near x56
    test dword [ebp-184125], 1653446917
    verw word [gs:eax*4+2142924820]
x56:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    and [ebp-75795], dl
    ja short x57
    mov eax, [eax-176098]
x57:
    mov word [ds:ebp*4-4727007], -58
    call strict near s2 + 0
    mov dword [ds:0x130001 + x6], 0x151DA4
    call strict near s2 + 0
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    cmp eax, ebx
    jg strict near x58
    bswap esi
x58:
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near s1 + -196608
    mov dword [ds:0x130001 + x4], 0x158ECA
    call strict near s1 + 0
    mov esi, x59 + 0x0
    call esi
    jmp strict near x60
x59:
    mov edi, [ebp+335903]
    sub [ecx+20870], cx
    mov ebp, [edi+241552]
    ret
x60:
    int 49
    dw 0x8D5
    jmp strict near b23 + -131072
    times 1 db 0xCC
b23:
    and bp, [ebp+100235]
    int 54
    fldpi
x61:
    int 0x8
x62:
    call strict near s1 + 0
    add dword [ds:0x110001 + x3], 0xFFEB5204
    call strict near s1 + 0
    cmp [1417695], bh
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fild qword [edx+16]
    int 54
    fldz
    fstp st0
    push word 0xBF
    o16 pop fs
    push dword 0x3216
    popfd
    int 49
    dw 0x8D5
    push dword b24 + 0x10000
    ret
b24:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edi-5850], edi
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, [edi-128]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [edx+275074]
    fldpi
    fldpi
    fmulp st1, st0
    add [es:ecx+edi*8-11266055], edx
    fwait
    fstp st0
    fnclex
    fldcw word [ss:ecx*4+1658409]
    add ebx, 16384
    push dword 0xF
    pop es
    mov ebx, [1404930]
    not word [edx+ecx*2-24104]
    neg esi
    mov ebx, 0x7F
    mov edi, 0x154000
    mov esp, edi
    push dword [fs:edi*2-456006812]
    int 49
    dw 0x8D5
    jmp strict near b25 + -65536
    times 3 db 0xCC
b25:
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edx+ebx*2-246], esi
    mov word [ds:0x130001 + x8], 0xDFFD
    mov word [ds:0x130001 + x8 + 2], 0x14
    int 50
    call strict near s3 + 65536
    push dword 7
    mov ebp, [gs:ebx+eax*8+2137878548]
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [eax+249918]
    fldz
    fldz
    fdivp st1, st0
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, -4096
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mul dl
    cmp dh, [ds:ebp*4-4104068]
    fstp st0
    fstp st0
    fnclex
    fldcw word [ds:ebp*4-3829706]
    mov [ebp+13], eax
    mov esi, 0x141FFC
    mov edi, 0x14B000
    mov ecx, [ss:ebp+274488]
    std
    lodsd
    cld
    movzx edx, word [ebp+16]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    adc ecx, 2
    mov esi, 0x801530FF
    mov edi, 0x152000
    mov ecx, [ds:esi*4-3912639]
    std
    gs rep lodsd
    cld
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    sar al, 1
    mov bh, [ecx+1368076]
    int 49
    dw 0x8C5
    jmp strict near b26 + 0
b26:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    fucom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    add esp, [ecx+edi*8-9408447]
    sbb esi, 16384
    adc edx, [ebp+4]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    lgs bp, [1650757]
    mov ecx, 1
    sar dword [edi+64], cl
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    call strict near s0 + 65536
    mov ecx, 0x15207C
    xchg ecx, [ds:0x100001 + x1]
    int 50
    call strict near s0 + 65536
    mov [ecx+42114], edi
    int 49
    dw 0x0
    mov ebx, b27 + 0x10000
    jmp ebx
    times 20 db 0xCC
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
b27:
    mov word [fs:ebp-454554708], 3916
    mov ecx, [ebp+348233]
    mov [ebp+118816], bh
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, 0xC7
    verr bx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ecx-12963], 0x8001
    xor edx, edx
    div dword [edi+edi*4-5443894]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x1626AF
    mov edi, 0x15BFFF
    mov ecx, 4
    gs rep movsd
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    shl ebp, 28
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x145FFC
    mov edi, 0x148FFE
    mov ecx, 0
    rep lodsd
    mov edi, 0x148E33
    int 49
    dw 0xC5
    jmp strict near b28 + 0
    times 19 db 0xCC
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
b28:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x63:
    db 0xD4, 0
x64:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x171020
    enter 4, 3
    leave
    lock xor [ebp-70242], ebx
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, 0x141FFE
    add ebp, 4096
    int 49
    dw 0x8D5
b29:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    jg short x65
    movzx ebp, word [edi+2]
x65:
    push esp
    pop edi
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edi-165378], esi
    and edi, -4
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, 2
    mov dx, 0x7FFF
    mov eax, [edi-184337]
    mov ax, 0x5FFB
    mov ebx, 0x1514E4
    xlatb
    add eax, [gs:ecx+edi*2-1560614]
    int 49
    dw 0x8D5
    push dword b30 + 0x0
    ret
    times 20 db 0xCC
b30:
    sbb [esi+ecx*2+57344], ebx
    call dword 0x53:x66 + 0x0
    jmp strict near x67
x66:
    mov ebp, 0x15B000
    retf
x67:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x14C000
    mov edi, 0x153FFC
    mov ecx, 0
    movsd
    mov edx, 0x14AB56
    xchg edx, [es:0x130001 + x9]
    call strict near s4 + 196608
    mov edx, 0x149001
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    movzx eax, word [ebp-2146062337]
    push dword [edx+49271]
    mov ecx, [ebx+260970]
    cmp ebx, -25
    rcl dword [ebx+124], 5
    int 49
    dw 0xD5
    js strict near b31 + 131072
    jns strict near b31 + 131072
    times 10 db 0xCC
b31:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fchs
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    fdiv st0, st1
    mov ecx, 3
    sar dx, cl
    fstp dword [1381736]
    lds ecx, [ebx+269167]
    lock cmpxchg [ebx+118982], ebp
    lea edx, [ebx*2-1352886]
    int 49
    dw 0x8D5
    jmp dword far [ecx+1716312]
    times 17 db 0xCC
BITS 16
b32:
    mov ebx, 0x155188
    a32 xlatb
    mov ax, [dword 1716319]
    mov cx, 5
x68:
    mov [ebx+ebx*4-5580720], di
    and ax, [ebx-12682]
    loop x68
    lea bp, [ebx+40568]
    mov word [ebx+3], 121
    int 49
    dw 0x8C5
    jc strict near b33 + 0
    jnc strict near b33 + 0
    times ((((0x1000 - 38 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 38 - ($ - $$)) & 0xFFF) : 0) nop
b33:
    mov bx, 0
    mov gs, bx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x69:
    mov cx, [gs:dword 0]
    times 7 db 0xCC
x70:
x71:
    neg word [gs:dword 0]
    times 5 db 0xCC
x72:
    cmp eax, 96
    mov cx, 2
x73:
    mov word [dword 1431746], 123
    cmp ebp, ebx
    loopne x73
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    fild word [esp-122893]
    fnstsw ax
    and ax, 0x38FF
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8C5
    push dword 0x53
    push dword b34 + 0x10000
    o32 retf
BITS 32
b34:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    fnstsw ax
    and ax, 0x38FF
    lfs bx, [1708131]
    mov word [1392638], 50
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    jo strict near x74
    mov ebp, ebp
x74:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    and ebp, eax
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 0xF7
    mov gs, bp
    int 49
    dw 0x8C5
    mov edi, b35 + 0x0
    jmp edi
b35:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    jcxz x75
    inc ebp
x75:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    sti
    lea esi, [1339400]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
x76:
    int 0x37
x77:
    mov esi, 0x16803C
    mov edi, 0x158000
    mov ecx, 16
    std
    rep lodsd
    cld
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
x78:
    mul dword [gs:dword 0x10004]
x79:
    mov edx, 0x15C004
    mov edi, 0x15FFFC
    mov ecx, 8
x80:
    movzx eax, byte [edx+8]
    fild dword [edx+8]
    fistp dword [edi+1]
    add edx, 4
    add edi, 4
    dec ecx
    jnz strict near x80
    int 49
    dw 0x8D4
    jmp strict near b36 + 0
    times 23 db 0xCC
b36:
    mov dx, 0
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x81:
    bound dx, [edi+266316]
x82:
    lds eax, [esi+241778]
    test [esi-1460607], eax
    add ecx, 0
    pushfd
    popfd
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
x83:
    mov eax, cr0
    times 3 db 0xCC
x84:
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, 0x17100C
    enter 0, 1
    mov ebx, [ds:eax*2-2416511]
    leave
    sub ebp, ebp
    fdivr dword [ds:ebx*4-5563264]
    mov [edx-1290239], edx
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    ja strict near x85
    sub edi, 2
    mov esi, 0x80000000
x85:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp dword [ds:ebp+352375]
    times 3 db 0xCC
b37:
    mov ecx, 1
x86:
    xor [ds:ebp*2+26], ah
    dec word [ebp+1391049]
    sub si, [ebp+1366720]
    loope x86
    mov eax, 0x8000
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    add [eax+5], ecx
    jnp strict near x87
    mov esi, [ebp+1667198]
    xor edx, [ss:ebp+ebp*2+1398768]
    mov ecx, [4095]
x87:
    mov ebp, 0x153000
    mov si, [eax+40673]
    push bp
    mov dx, [ss:ebp+ebp*4-5431286]
    pop di
    push esp
    pop ecx
    mov ebx, 0x177008
    mov esp, ebx
    push dword 0x32C6
    popfd
    mov dword [118778], -94
    cmp [ebx+ebx*8-13750339], ebx
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 99
    sahf
    int 49
    dw 0x8D5
    jmp strict near b38 + 0
    times 12 db 0xCC
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
b38:
    add esi, 2
    mov esi, 0x155AAD
    push dword 0xAF
    pop gs
    or word [ds:ebp-1314819], 11456
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ss, word [ecx-1175435]
    mov sp, 0x1FF3
    push dword 129629542
    push edi
    push ebx
    call dword [gs:ebx*8+2136838216]
    jmp strict near x89
x88:
    push esi
    pop ecx
    rol dword [esi-1399468], 4
    rol dword [ds:ebx*4-6089312], 6
    ret 8
x89:
    int 49
    dw 0xC5
    jmp dword 0xB3:b39
BITS 16
b39:
    mov ax, 0x67
    mov gs, ax
x90:
    lldt word [bx-16520]
x91:
    add cx, 4096
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    fbld tword [ss:ebp-1374592]
    fstp st0
x92:
    xchg [cs:dword 0x2467], ax
x93:
    or [ds:bp+16396], ax
    mov bx, 200
x94:
    bound bx, [dword 344204]
x95:
    int 49
    dw 0x8C5
    jc strict near b40 + 0
    jnc strict near b40 + 0
    times 22 db 0xCC
b40:
    adc eax, edi
    mul di
    mov bx, 0x8B
    mov dh, [fs:ebx-1503371]
    mov bx, [dword 12420]
    not di
    int 49
    dw 0x801
    jmp dword far [ds:esi*4-5270052]
    times 14 db 0xCC
    times ((((0x1000 - 27 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 27 - ($ - $$)) & 0xFFF) : 0) nop
BITS 32
b41:
    mov [esi+esi*8-12513971], dx
    verw word [esi-1055252]
    ror word [113396], 1
    sub bx, ax
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x96:
    bts word [fs:dword 0x20000], 3
x97:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    xor edi, [ds:esi*2-2775620]
    btr esi, 20
    shrd dword [ebp-1359889], eax, 1
    mov ebp, [ebp-1331846]
    mov [49148], edx
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [16379], ebx
    int 49
    dw 0xC5
    jmp dword far [336027]
b42:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 4
    rol dword [77813], cl
    cmp edi, ecx
    btc di, 2
x98:
    int 0x37
x99:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    xor ah, dh
    lds ebp, [gs:336033]
    int 49
    dw 0x8C5
    jmp strict near b43 + 196608
b43:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov [fs:ebp-1273856], bx
    movzx bx, byte [ds:ebp*8+2138292216]
    mov edi, 0x80152FFC
    mov esi, 0x80142100
    mov ecx, 17
x100:
    add eax, [edi]
    add eax, [edi+4]
    add edi, -4
    add esi, 4
    dec ecx
    jnz strict near x100
    mov [ds:edi*4+2143326494], edx
    setg bh
    mov esi, 0x155FFA
    mov edi, 0x157F28
    mov ecx, [edi-2147249789]
    es cmpsw
    mov ax, 0xEF
    mov ss, ax
    mov esp, 0x6FD76001
    push ecx
    pop edx
    mov ebx, [ecx+edi*8+2137618095]
    int 49
    dw 0x8D5
b44:
    bts word [esi+2147439387], 9
    mov esi, [ds:ecx+esi*4+2143252485]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ecx-2146074631], eax
    xor ecx, 1
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [ecx+edi*2+2145980846]
    cli
    sti
    int 49
    dw 0x8C5
    mov eax, b45 + 0x20000
    jmp eax
b45:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x101:
    cmp [ss:dword 0x10001], bx
x102:
    mov cl, [ecx+edi*8+2137577133]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    enter 4, 0
    mov [ds:edi*4+2143215052], ecx
    leave
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x103:
    call dword near [fs:dword 0x10004]
    times 9 db 0xCC
x104:
    test [ebp-1290248], ebx
    mov cx, 7
    rol byte [edi+ebp*4+2142232790], cl
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    cmp edi, [ds:ebp-2147360768]
    add esi, 16384
    push eax
    push ebx
    call strict near x105 + 0
    jmp strict near x106
x105:
    sub [edi+2147392309], edi
    mov cl, 7
    shr dl, cl
    sub di, [edi+2147399265]
    ret 8
x106:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [es:1413117]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
b46:
    adc ebx, 2
    fimul dword [2148909056]
    push dword 50588428
    cmp ax, 16384
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    inc ebx
    int 49
    dw 0x8D5
    jc strict near b47 + -65536
    jnc strict near b47 + -65536
    times 14 db 0xCC
b47:
    mov ebp, 0x6FF8
    mov edi, 0x80151000
    mov ecx, 3
x107:
    mov [edi+4], al
    mov [edi+8], al
    add ebp, 4
    add edi, 4
    dec ecx
    jnz strict near x107
    lds esi, [2149126319]
    test [ds:esi*8-464222394], eax
    push edx
    pop ebx
    int 49
    dw 0x8C5
    jc strict near b48 + -65536
    jnc strict near b48 + -65536
    times 11 db 0xCC
b48:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
x108:
    lidt [es:edi-2147471370]
    times 16 db 0xCC
x109:
    cmp [ebp+8], esi
    movzx ebx, byte [esi+ebp*4-454734868]
    mov ecx, 2
x110:
    mov byte [3841770338], 86
    loop x110
    push edi
    mov esi, x111 + 0x10000
    call esi
    jmp strict near x112
x111:
    add edi, [ds:ecx*8-453207441]
    ret 4
x112:
    pushaw
    popaw
    fst qword [es:ecx*4+1376256]
    sub sp, 20475
    push dword [ecx-453237916]
    mov si, 0xB002
    xchg sp, si
    push eax
    pop eax
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x3A52
    popfd
    int 49
    dw 0x8D5
    jmp strict near b49 + 65536
    times 21 db 0xCC
b49:
    mov edx, [ecx-453222471]
    lgs di, [ecx-452946916]
    mov eax, 0x80000000
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    not esi
    call dword [eax+1694528545]
    jmp strict near x114
x113:
    mov bp, 0xFFFE
    mov ah, 239
    sahf
    mov ebx, 0xE4FBFBC4
    xlatb
    ret
x114:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push eax
    pop edx
    add bh, [ebx+22431]
    xor si, [ecx-453192856]
    int 49
    dw 0x8C5
b50:
    mov eax, 0x149000
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    add ecx, [es:ecx+1347576]
    mov esi, 0xE4FC12E2
    mov edi, 0x147FFF
    mov ecx, [esi+295237]
    rep movsd
    mov bp, [esi]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, 0x7F
    mov fs, di
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 1
    shl byte [esi+esi*4+1812967668], cl
    int 49
    dw 0x8C5
    js strict near b51 + 0
    jns strict near b51 + 0
b51:
    mov eax, 0x14F08A
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    adc [esi-9599], ecx
    mov esi, 0xE4FCB364
    mov edi, 0x154FBF
    mov ecx, 64
    stosw
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    test dword [ecx-453183655], 943082551
    mov edi, 0xE4FBD368
    mov ebx, 0xE4FC3368
    mov ecx, 17
x115:
    inc dword [ebx+4]
    add edi, 12
    add ebx, 16
    dec ecx
    jnz strict near x115
    call strict near x116 + 65536
    jmp strict near x117
x116:
    add ebx, 0
    adc al, [fs:ecx+61439]
    xor edx, edi
    mov ecx, eax
    rol word [esi+edi*2+906459252], 9
    ret
x117:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, x118 + 0x0
    call esi
    jmp strict near x119
x118:
    sub edx, 4096
    ret
x119:
    jnp strict near x120
    mov [ds:ebx*2+453225074], bp
    mov [edi], ah
x120:
    mov sp, 3
x121:
    push dword [ebx-28947]
    times 13 db 0xCC
x122:
    mov sp, 0xB002
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x8D5
    jmp dword 0xB3:b52
BITS 16
b52:
    xor word [ss:bx+di-30552], 13040
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    fldpi
    fsin
    fstp st0
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    o16 fnsave [fs:di+3020]
    mov si, 0xFFFF
    o16 frstor [fs:bx-21624]
    mov edi, 0x14E000
    mov ecx, 27
    mov eax, 0xC5B150B9
    a32 rep stosd
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    or word [gs:bx+si-29823], 100
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    bt word [ebx+1], 3
    and [ss:bx+di+31796], cx
    jnz strict near x123
    test word [ss:si-12227], 6763
    or dword [gs:word 37140], 1277317280
x123:
    mov eax, 0x14DFF0
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xE4FBB384
    mov edi, 0x149023
    mov ecx, [eax-454339525]
    std
    a32 repne cmpsd
    cld
    mov ax, [fs:bx-29815]
    mov bp, 0xD000
    int 49
    dw 0x8D5
    jz strict near b53 + 0
    jnz strict near b53 + 0
    times ((((0x1000 - 31 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 31 - ($ - $$)) & 0xFFF) : 0) nop
b53:
    dec word [ebx+12012]
    mov bx, x124
    call bx
    jmp strict near x125
x124:
    add bp, si
    ret
x125:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov [fs:word 18906], dx
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov [fs:word 24272], ax
    jo strict near x126
    cmp dh, [dword 3841782628]
    add si, 2997
    test [dword 3841702740], edx
x126:
    mov si, [dword 3842012209]
    mov si, x127
    call si
    jmp strict near x128
x127:
    mov dx, [dword 3841789838]
    mov dword [fs:word 32764], 1985497343
    adc al, [es:dword 1425409]
    mov cx, [fs:word 28672]
    ret
x128:
    int 49
    dw 0x8D5
    push word b54
    ret
    times ((((0x1000 - 44 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 44 - ($ - $$)) & 0xFFF) : 0) nop
b54:
    fild dword [gs:word 57345]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    shrd word [fs:word 18099], di, 1
    int 54
    fiadd dword [gs:word 53248]
    fucom st1
    fnstsw ax
    and ax, 0xFDFF
    sahf
    str word [gs:word 24568]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov [dword 3841766236], edi
    sub ax, 4
    mov esi, 0xE4FC5363
    mov edi, 0xE4FB735E
    mov ecx, 2
x129:
    inc word [edi+1]
    add [edi+8], ax
    add esi, -4
    add edi, 4
    dec ecx
    jnz strict near x129
    mov bp, 0x507E
    int 49
    dw 0x8D4
    jmp strict near b55 + 0
b55:
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [fs:si-9055]
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    pop word [ss:di-25444]
    inc di
    mov edi, 0x15E6C5
    call strict near x130
    jmp strict near x131
x130:
    cmp edi, edx
    adc word [esi+2], 9776
    mov [ss:si+23710], al
    mov [esi+26887], si
    ret
x131:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    dec byte [esi+47419]
    jz strict near x132
    movsx ebp, word [ss:di-13906]
    ror cx, 5
x132:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov [esi+3], esi
    mov esi, 0xE4FC0367
    mov edi, 0x147FE0
    mov ecx, 7
    a32 stosd
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov word [ecx+edi*8-463993660], -89
    sldt word [ss:si+23704]
    int 49
    dw 0xD5
    jmp dword 0x63:b56 + 0x30000
    times 12 db 0xCC
BITS 32
b56:
    jns strict near x133
    mov eax, [edi-454589693]
    lahf
x133:
    pop dword [ds:edi*8-463977408]
    mov [esi+ecx*8-55], cx
    or dword [edi-454589549], -123
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 0xE4FCDC50
    xlatb
    not cx
    push ebx
    pop ecx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    shr dword [edi-454556803], 17
    shr bp, 1
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
x134:
    cmp [ss:dword 0x1938D], bl
x135:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:ebx*8-1122627359], edx
x136:
    neg byte [gs:dword 0x10004]
    times 8 db 0xCC
x137:
    int 49
    dw 0x8C5
    jmp dword 0x53:b57 + 0x30000
b57:
    mov cl, 1
    sar dword [esi-4107], cl
    lea ebp, [ebx+edi*8-10819564]
    mov eax, ebp
    sbb bp, [esi+4093]
    mov ebp, 0x7100
    mov edi, 0xE4FBE360
    mov ecx, 17
x138:
    mov dword [edi+1], 0x55
    add ebp, 2
    add edi, 4
    dec ecx
    jnz strict near x138
    jcxz x139
    xor si, [edi-1]
x139:
    xchg edx, [ebx+edi*2+906420172]
    jno strict near x140
    cmp di, di
x140:
    mov esi, 0xE4FC4362
    mov edi, 0x14DFFE
    mov ecx, [ebx+227299]
    scasb
    int 49
    dw 0x8D5
b58:
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    xchg ebx, [ebx]
    mov esi, 0xE4FBAB9C
    mov edi, 0x145FDE
    mov ecx, 16
    rep movsd
    mov ecx, 1
x141:
    cmpxchg [esi+6024], edi
    xor edi, [esi-6256]
    loop x141
    or bl, [gs:esi+453270692]
    jle strict near x142
    dec word [esi+124]
    cmp ebp, [fs:ecx+49148]
x142:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    or eax, 0x100000
    bsr ecx, eax
    int 49
    dw 0x40
    mov ebx, b59 + 0x30000
    jmp ebx
b59:
    pushaw
    popaw
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bx, [esi-128]
    mov edx, [ds:esi*2+453565567]
    jns short x143
    mov cx, 3
    shr dword [gs:esi+453288994], cl
x143:
    mov esi, 0x9FFC
    mov edi, 0x152F00
    mov ecx, 64
    ss rep movsd
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [edi-454669921]
    js short x144
    mov [esi-453336472], ebp
x144:
    int 49
    dw 0xC5
    jmp dword 0x63:b60 + 0x30000
    times ((((0x1000 - 25 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 25 - ($ - $$)) & 0xFFF) : 0) nop
b60:
    mov edx, 0x1
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x73
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x145:
    pop ds
x146:
    add sp, 4
    push dword [ds:edx*8-453303460]
    pop dword [edx-453226884]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    movsx edi, byte [edx-453262493]
    int 49
    dw 0x8D5
    push dword b61 + 0x30000
    ret
    times 2 db 0xCC
    times ((((0x1000 - 45 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 45 - ($ - $$)) & 0xFFF) : 0) nop
b61:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    jo short x147
    mov [ds:edx*2-453270688], cx
x147:
    mov ecx, [edx+edx*2-452971462]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, [fs:esi*8-262220]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fldpi
    fcos
    fstp st0
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x148:
    mov gs, word [edx-452955072]
x149:
    push dword 0xD7
    pop fs
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    imul si, [esi-453262743]
    int 49
    dw 0x801
    jmp strict near b62 + -131072
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
b62:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    setno byte [edx-453270684]
    mov ecx, 1
    rcr al, cl
    mov bh, [es:edx+1392638]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cmp bx, ax
    jg short x150
    xchg ebp, [edx-453188773]
x150:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ecx-453244539], di
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    shr word [edx-453246117], 1
    lea cx, [ecx-453250208]
    int 49
    dw 0x8C5
    jmp dword 0x63:b63 + 0x10000
b63:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cmp esi, ebx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    rol eax, 18
x151:
    lds ecx, [3841995843]
x152:
    inc dword [edx-453282975]
    mov ecx, 2
x153:
    cmp esi, ecx
    sbb edi, [ds:3841729380]
    loopne x153
    push word [3841753954]
    pop word [es:1380350]
    inc dword [ds:3841744455]
    int 49
    dw 0x8D5
    jmp strict near b64 + 131072
    times 23 db 0xCC
b64:
    fld dword [3841790812]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    push ecx
    pop esi
    inc ebx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    verw word [3842004041]
    push edx
    call dword [ds:3841995851]
    jmp strict near x155
x154:
x156:
    db 0xD4, 0
x157:
    ret 4
x155:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xE4FBE35E
    mov edx, 0xE4FCD363
    mov ecx, 2
x158:
    mov eax, [esi+8]
    mov [edx], eax
    mov eax, [esi+4]
    mov [edx], eax
    mov al, [esi+8]
    add esi, -4
    add edx, 4
    dec ecx
    jnz strict near x158
    int 49
    dw 0x8D4
    jmp dword [3842004047]
    times 13 db 0xCC
b65:
    mov sp, 1
x159:
    push word 5
x160:
    mov sp, 0xB008
    mov ecx, 2
x161:
    mov ebp, [edx-40963]
    mov [ds:edx*8-1122617324], ax
    loop x161
    lds edi, [esi+ecx*2+299261]
    dec dword [edx+8182]
    inc word [esi+124]
    push dword 0x17
    pop gs
    cmpxchg [edi-454605966], bp
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    xor ebp, [edi-454565004]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    xor eax, [ds:edx*4+1359515048]
    mov [ecx-453254442], ebx
    int 49
    dw 0x8C5
    jmp dword [ds:esi*4+1360045825]
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
b66:
    mov dword [ds:edx*4+1359517162], 1966575823
    mov [ecx-453262495], ebx
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ecx-453259888], ax
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [ds:edx*2+453192977]
    int 49
    dw 0x8C5
    jmp dword 0x53:b67 + 0x30000
b67:
    smsw word [esi+28686]
    adc bp, 16384
    or [edx], esi
    mov word [ds:esi*2+453266614], 30328
    jns strict near x162
    adc al, al
x162:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, 200
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x163:
    bound ebx, [es:ebx*8+1641145]
x164:
    mov ebx, [ecx-452963227]
    lea esp, [edi+1875009551]
    push dword 0x3247
    popfd
    mov ebp, 0x15F84B
    mov esi, 0xE4FBC367
    mov edi, 0x152002
    mov ecx, 3
    std
    rep stosb
    cld
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebx, [ebx-454384604]
    int 49
    dw 0x8D5
    push dword b68 + 0x30000
    ret
    times ((((0x1000 - 33 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 33 - ($ - $$)) & 0xFFF) : 0) nop
b68:
    mov eax, x165 + 0x10000
    call eax
    jmp strict near x166
x165:
    sub ah, [gs:ebp+esi*8-670265995]
    ret
x166:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [gs:esi+453246352], bh
    mov sp, 0xFFFE
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x167:
    iretd
x168:
    mov sp, 0x2001
    mov sp, [es:1659147]
    push dword [edx+124]
    pop dword [ss:edi-1364029]
    int 49
    dw 0x8D5
    jmp strict near b69 + 0
    times 12 db 0xCC
b69:
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    pop ax
    pop ax
    pop cx
    pop si
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ds:edi*4-458713329], edx
    int 54
    fnsave [ebp-1431691]
    frstor [ebp-1431691]
    mov edi, 0x149FC0
    mov ecx, 27
    mov eax, 0xFFFFFFFE
    rep stosd
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    movzx ecx, al
    mov sp, 0xB008
    pop esi
    pop eax
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    or [ebp-1386572], al
    int 49
    dw 0x8C5
    mov esi, b70 + 0x30000
    jmp esi
b70:
    cmp edx, [es:edi+ebp*4-5788311]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov fs, word [3842004081]
    mov ah, [ds:ebp*4-458988791]
    int 49
    dw 0x8D5
    js strict near b71 + 0
    jns strict near b71 + 0
    times ((((0x1000 - 26 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 26 - ($ - $$)) & 0xFFF) : 0) nop
b71:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    push esi
    mov eax, [edx+ebp*4-5792039]
    pop edx
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    fnstsw ax
    and ax, 0x38FF
    add word [ebp-1411151], -121
    mov esi, 0xE4FB5464
    mov ebp, 0xCFF0
    mov ecx, 8
x169:
    cmp [ebp-4], eax
    mov dword [ebp-4], 0x55
    add esi, 1
    add ebp, 4
    dec ecx
    jnz strict near x169
    mov edi, 0x3F3488C2
    mov dword [ds:esi+edi*2-2120786568], 14
    fdivr dword [ebp-8208]
    push edi
    pop edx
    int 49
    dw 0x8D4
    jmp dword 0xA3:b72
    times 6 db 0xCC
BITS 16
b72:
    o16 fnsave [gs:di-22498]
    mov ebx, 0xFDD7
    o16 frstor [gs:bx+si-8547]
    mov edi, 0x150FF0
    mov ecx, 27
    mov eax, 0x1
    a32 rep stosd
    fsubp st1, st0
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    jle strict near x170
    cmp esi, esi
    adc bx, [ss:bx+di+460]
x170:
    mov cx, 9
x171:
    xor bh, [fs:word 39]
    loope x171
    mov di, 200
x172:
    bound di, [fs:ebp+286977]
x173:
    int 49
    dw 0x8C5
    jmp dword far [dword 3842012281]
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b73:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    fisub dword [gs:di-32726]
    mov bp, 0x37
    mov fs, bp
    fld dword [fs:ebp+ebp*8-42556]
    btc word [bp+di-200], 11
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3217
    popfw
    cbw
    int 49
    dw 0x8D5
    jmp word 0xB3:b74
    times 14 db 0xCC
    times ((((0x1000 - 34 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 34 - ($ - $$)) & 0xFFF) : 0) nop
b74:
    ficomp word [ss:word 55]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 2
    mov gs, bp
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x174:
    fldcw word [gs:dword 0]
x175:
x176:
    test [gs:dword 0], si
x177:
    mov ah, 202
    sahf
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    les esi, [dword 3842012287]
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
x178:
    pop word [ss:dword 0x11E44]
x179:
    sub word [fs:si-29606], -82
    mov di, 0xCFFC
    mov sp, di
    lea esp, [esp+4]
    int 54
    fadd st0, st0
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    jz short x180
    mov ax, 0xCF
x180:
    inc word [dword 3841745766]
    int 49
    dw 0x8D5
    jmp word 0xAB:b75
    times 20 db 0xCC
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b75:
    xor esi, [ss:si+17547]
    mov si, 32767
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
x181:
    bound si, [dword 3842004101]
    times 11 db 0xCC
x182:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    ficomp word [fs:si+27567]
    sub si, [ss:di-20444]
    mov edi, 0x148FF9
    fld qword [fs:di-29731]
    imul si, [edi+edi*2-457342091], -88
    int 49
    dw 0x801
    jmp word [edi-454294384]
    times 23 db 0xCC
    times ((((0x1000 - 40 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 40 - ($ - $$)) & 0xFFF) : 0) nop
b76:
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov [ss:di-24197], di
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    add ax, di
    db 0xD5, 0x8B
    add sp, [edi+edi*8-465083190]
    push di
    mov cx, [ss:di-12277]
    pop di
    lds esi, [edi-454318953]
    str word [edi-1290234]
    int 49
    dw 0x8D5
    jmp word far [ds:esi*4-4919181]
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b77:
    mov word [fs:di+23350], 60
    push sp
    pop di
    mov word [esi-1203254], 62
    mov [di], bh
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xF
    mov ds, cx
    jnz short x183
x183:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, [ds:edi*2-1352669]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    sbb dx, ax
    mov si, 0xD7
    mov ss, si
    mov sp, 0xB00C
    jl strict near x184
    dec bx
x184:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edi+12274], bp
    int 49
    dw 0x8D5
    jmp strict near b78 + 0
b78:
    mov esi, 0x15C01E
    mov edi, 0x158724
    mov ecx, [ds:edi+esi*2-2618921]
    std
    a32 rep stosd
    cld
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov byte [ss:si+4066], -84
    mov sp, [ecx+1642811]
    push cx
    mov dx, [fs:word 43972]
    pop di
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    not word [ss:si+3]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov di, [edi+282942]
    push word 97
x185:
    db 0x66, 0xE9
    dd 0x3F66A
x186:
    ja short x187
    mov edx, 0x150A91
x187:
    btc dword [es:ecx+1348147], 31
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ds, word [esi+233762]
    int 49
    dw 0x1
    jmp dword 0xA3:b79
b79:
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0x3BB8
    sbb bx, ax
    mov dx, 0xFE22
x188:
    push word [ss:word 0xFFFF]
x189:
    jcxz x190
    test ch, ah
x190:
    call word [esi-1139493]
    jmp strict near x192
x191:
    mov dx, [edi-1106842]
    push dx
    pop ax
    shld eax, edi, 4
    mov ecx, 0x7
    mov edx, 0
    div ecx
    pop bp
    jmp bp
x192:
    mov esi, 0xFFFF7B9A
    mov edi, 0x14BFFC
    mov ecx, 7
    a32 rep stosd
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    int 49
    dw 0x0
    jmp strict near b80 + 0
    times 1 db 0xCC
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
b80:
x193:
    jmp word far [ds:edi*4-5153635]
x194:
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov [edi-1376499], esi
    push word [fs:ecx+64]
    mov esi, 0x3202
    mov edi, 0x15DFE0
    mov ecx, 7
    a32 movsd
    movsx eax, word [di+21029]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 1
    shl byte [si+124], cl
    int 49
    dw 0x8C5
    jmp strict near b81 + 0
b81:
    test [di-21264], bx
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [ds:edi+edi*8-12844768]
    ror bx, 1
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fidiv dword [si+14772]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xBB2
    int 54
    fld qword [di-8101]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, [word 35767]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [edi-1367553]
    int 49
    dw 0x8C5
    mov cx, b82
    jmp cx
    times 19 db 0xCC
b82:
    test word [edi-1438796], -72
    push cx
    push bx
    mov di, x195
    call di
    jmp strict near x196
x195:
    mov ax, [dword 285953]
    add di, -4096
    lea di, [word 62979]
    aam
    ret 4
x196:
    call strict near x197
    jmp strict near x198
x197:
    mov dword [dword 4294953907], -8
    pop dx
    jmp dx
x198:
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    mov [dword 4294958005], ecx
    ficom dword [dword 4294945716]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    cmp bx, [fs:di-27209]
    mov byte [ds:dword 62978], 96
    int 49
    dw 0x8D5
    jmp dword 0x53:b83 + 0x30000
BITS 32
b83:
    xor ebx, 2
    ficom dword [ss:57341]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0xFFFFFBB5
    mov edi, 0x14C000
    mov ecx, [ds:edi*8-10593021]
    rep lodsd
    mov cx, 1
    mov es, cx
x199:
    bsf esi, [es:1310720]
    times 6 db 0xCC
x200:
    push edi
    call strict near x201 + -196608
    jmp strict near x202
x201:
    or ecx, [esi+4]
    cmp cx, bx
    add bx, cx
    or dword [ds:esi*8+56722], 0x800000
    bsr esi, [ds:edi*2-2671686]
    ret 4
x202:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ds:edi*4-5440582], 1997065262
    int 49
    dw 0x40
    jmp dword 0xBB:b84
    times 8 db 0xCC
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b84:
    add eax, 0
    adc cx, di
    or byte [di-27465], 74
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    shrd word [di-32099], dx, 1
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    or ebp, [di-4]
    mov cl, [edi-1393738]
    dec word [ds:edi-1363108]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 7
    mov dx, 7
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
x203:
    div cx
x204:
    int 49
    dw 0x0
    jmp strict near b85 + 0
    times ((((0x1000 - 32 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 32 - ($ - $$)) & 0xFFF) : 0) nop
b85:
    mov sp, [dword 302343]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    fst qword [edi-1360968]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    lgs di, [dword 285961]
    mov dx, 3574
    btr word [edi-1320240], dx
    mov ax, 0xDBB8
    cmp ecx, edi
    js strict near x205
    mov ecx, 0x1BB7
    or ax, [di+6876]
x205:
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    jc short x206
    add edi, -62
x206:
    in al, 0x41
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    pop word [dword 39854]
    or di, [word 2996]
    int 49
    dw 0x8C5
    jmp dword 0xB3:b86
b86:
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    imul bp
    mov bx, [dword 294158]
    mov sp, [dword 285968]
    pushaw
    popaw
    call strict near x207
    jmp strict near x208
x207:
    mov eax, [dword 285970]
    mov dh, [word 48053]
    mov di, cx
    ret
x208:
    int 49
    dw 0x801
    jmp dword 0x53:b87 + 0x0
BITS 32
b87:
    mov [eax-1367526], dl
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov si, 0xDFFE
    mov sp, si
    push esi
    pop eax
    fcom qword [80815]
    fnstsw ax
    and ax, 0xFDFF
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    add edi, 1
    mov esp, [310550]
    pop ecx
    pop esi
    pop edx
    pop edi
    jno strict near x209
    or dword [52150], 0x20
    bsr esi, [52150]
x209:
    add eax, 16384
    int 49
    dw 0x8D5
    mov ebp, b88 + 0x20000
    jmp ebp
    times 2 db 0xCC
b88:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [29984], ebp
    pop cx
    pop ax
    pop bp
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [2995]
    and [fs:43958], dh
    mov [60342], eax
    movsx ecx, byte [ds:23477]
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    lgs edi, [294170]
    in ax, 0x4D
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push bp
    pop di
    add eax, 0
    pushfd
    popfd
    fnstsw ax
    and ax, 0x38FF
    int 49
    dw 0x8C5
    jc strict near b89 + -65536
    jnc strict near b89 + -65536
    times 2 db 0xCC
b89:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [23475]
    pop dword [27571]
    mov [50086], ebp
    inc dword [72626]
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, 1
    sar bh, cl
    lea esp, [esp+4]
    int 49
    dw 0x8C5
    push dword b90 + 0x20000
    ret
    times ((((0x1000 - 39 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 39 - ($ - $$)) & 0xFFF) : 0) nop
b90:
    pushaw
    popaw
    jbe strict near x210
    sbb bl, cl
x210:
    mov [ecx+ecx*4-4], esi
    setge ah
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [ecx+ecx*2-42061]
    imul bx, [ecx+1]
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push ebx
    pop edi
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    sar dword [ecx+ecx*4+39861], 1
    pop ecx
    pop eax
x211:
    int 0x1
x212:
    mov eax, 0x80000000
    int 49
    dw 0x8C5
    jmp strict near b91 + -65536
b91:
    lea ax, [eax+eax*4+2147466166]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    movsx eax, bl
    mov eax, 0x154C48
    push esi
    call strict near x213 + 131072
    jmp strict near x214
x213:
    mov [gs:eax+43587], edx
    ret 4
x214:
    enter 4, 0
    leave
    mov dword [eax-1320344], -29
    db 0x66
    str bp
    int 49
    dw 0x8C5
    jmp dword 0xAB:b92
BITS 16
b92:
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    inc word [eax-1429648]
    mov cl, 1
    ror bp, cl
    fiadd word [word 60340]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
x215:
    pop word [ss:dword 0x80000000]
    times 14 db 0xCC
x216:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    lea esp, [esp-4]
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xD61A
    call word [eax-1085221]
    jmp strict near x218
x217:
    mov [ss:word 49144], edx
    mov cl, 2
    rcl byte [eax-1400978], cl
    smsw word [eax-1314964]
    pop di
    jmp di
x218:
    lea esp, [esp-2]
    mov cl, [eax+eax*8-12554954]
    lea si, [word 39870]
    int 49
    dw 0xD5
    jmp dword 0x53:b93 + 0x10000
BITS 32
b93:
    inc dword [4294941622]
    sub ecx, [ds:eax*8-11167338]
    fsubr dword [eax-1364117]
    mov ecx, 1
x219:
    cmp [fs:eax+eax*4-6975914], ebx
    sub esi, [eax-1319058]
    or esi, [eax-1366178]
    loop x219
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push eax
    call strict near x220 + 0
    jmp strict near x221
x220:
    imul ebp, [eax-1357588]
    mov edi, [ecx+4]
    or [ds:ecx*2+36983], cx
    ret 4
x221:
    or bl, [ecx+64]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [ecx+302374]
    seto byte [fs:ecx+ecx*8+56244]
    lfs bx, [302377]
    int 49
    dw 0x8C5
    push dword b94 + 0x30000
    ret
b94:
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, [ecx+12]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    push edx
    push ebp
    call strict near x222 + -131072
    jmp strict near x223
x222:
    inc ecx
    bt dword [eax-1395651], 8
    lea edx, [ecx+1]
    bswap ecx
    ret 8
x223:
    dec dword [eax-1343642]
    push dword [ds:edx+2998]
    pop dword [fs:eax-15433]
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    jc strict near x224
    mov dword [ecx-16745549], 941657837
    movsx dx, byte [edx+eax*8-11129449]
    lahf
x224:
    fbld tword [ds:ecx*2-33502291]
    fstp st0
    int 49
    dw 0x8D5
    js strict near b95 + -196608
    jns strict near b95 + -196608
b95:
    mov edi, 0x12BB6
    mov esi, 0xFFFF6CB6
    mov ecx, 5
x225:
    cmp [esi-4], eax
    add edi, 4
    add esi, 4
    dec ecx
    jnz strict near x225
    lgs esi, [esi+323683]
    bt dword [fs:esi-81932], 31
    mov edi, x226 + 0x20000
    call edi
    jmp strict near x227
x226:
    mov ebp, [ecx+3]
    push dword 0x3283
    popfd
    mov ebp, [ecx+294195]
    pop eax
    jmp eax
x227:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    str bx
    lgs edx, [esi-1127121]
    lock add [0], cl
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    lfs ebp, [edx-1111821]
    push sp
    pop bx
    int 49
    dw 0x8D5
    jmp dword [ecx+310595]
b96:
    verw word [ecx+302407]
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    mov [4294941304], bh
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    jg short x228
    sub di, [ecx+3]
x228:
    mov sp, [ecx+302411]
    push dword [esi-1421448]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    movsx bp, byte [4294941621]
    push dword 0xA7
    pop es
    int 49
    dw 0x8D5
    jmp strict near b97 + 0
b97:
    mov ecx, 3
x229:
    mov edx, [esi-1434710]
    loop x229
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    mul ax
    sar word [gs:esi-761552083], 1
    db 0x66
    str ax
    mov cx, [ecx+302415]
    mov [gs:esi-761504020], edi
    int 49
    dw 0x8C5
    jmp dword far [esi-1118903]
    times 7 db 0xCC
b98:
    lea edx, [esi+ecx*4-1421368]
    fld dword [ecx+8]
    lea edx, [esi*2-762988084]
    sub bx, [gs:ecx-760156448]
    call dword [fs:edx+ecx*4+761812869]
    jmp strict near x231
x230:
    mov [esi-1411179], eax
    mov [gs:3534860212], edx
    xchg esi, [ds:edx+760168922]
    ret
x231:
    mov [ds:edx*2+1520291036], al
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    mov fs, word [ecx+302411]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    mov ch, [23478]
    fninit
    int 49
    dw 0x8D5
    jmp dword [edx+760431489]
b99:
    mov ecx, [edx+760107482]
    fldpi
    fcom dword [edx+760115676]
    fnstsw ax
    and ax, 0xFDFF
    or edi, [edx+760119778]
    jl strict near x232
    mov [fs:edx+760109367], di
x232:
    mov ss, word [edx+760447878]
    mov esp, 0x175002
    push word 89
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    mov ebp, [4294945710]
    mov byte [edx+edx*2-2014528293], -119
    push dword [fs:edx+760144199]
    push dword 0x150FFD
    call dword far [edx+760439693]
    times ((((0x1000 - 14 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 14 - ($ - $$)) & 0xFFF) : 0) nop
    fild qword [edx+760160728]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    push dword [esp-135167]
    int 51
    int 49
    dw 0x8D5
    push dword 0x3A42
    push dword 0xF3
    push dword b100 + 0x30000
    iretd
b100:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    fnclex
    fldcw word [ds:edx+760431510]
    fld1
    fldz
    fdivp st1, st0
    fst dword [edx+760180359]
    fstp st0
    fstp st0
    fnclex
    fldcw word [edx+760447896]
    mov ebp, 0x174FFE
    enter 8, 1
    leave
    mov [gs:ebp-761618705], edx
    jc strict near x233
    mov [ss:ebp+edx*4-1254569840], di
    mov edx, [edx+ebp*4+754024930]
x233:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov edi, [ebp+115139]
    push dword 0x4F
    pop ds
    lea eax, [edi*2-2680822]
    mov eax, [gs:eax+edi*8-771140707]
    rol si, 1
    or dword [ebp-190414], 0x20000
    bsr edi, [edi+edi*4-6818748]
    int 49
    dw 0x40
    cmp eax, -83
    jc strict near b101 + -65536
    jnc strict near b101 + -65536
b101:
    jcxz x234
    mov [ebp-196609], edx
x234:
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    rol eax, 1
    add bp, 4
    mov ecx, [ss:ebp+ebp*8-12372002]
    mov eax, [ebp+115139]
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [ds:ebp-1409029], ebx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x1FBC
    mov edi, 0x1689EC
    mov ecx, 16
    rep movsd
    mov [ss:1392642], ebx
    mov ebp, 0x174FFC
    enter 4, 1
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    adc [es:ecx*8+1384316], ebx
    leave
    mov eax, 0x14E383
    call dword far [eax-1036730]
    jmp strict near x236
x235:
    ror byte [ecx+ecx*4+127330], 1
    add si, 4
    retf
x236:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    lea ecx, [edi-1399343]
    int 49
    dw 0x8D5
    push dword b102 + 0x0
    ret
    times 6 db 0xCC
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
b102:
    push word 15841
    mov word [es:ecx+1306499], 28964
    xor esi, edx
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    push edx
    push ebx
    call dword far [ecx+270804]
    jmp strict near x238
x237:
    mov bx, 0x2
    retf 8
x238:
    or word [ss:ecx+1310592], 24194
    fst qword [ds:edi*2-2905183]
    int 49
    dw 0x8C5
    jmp dword [ebp+115163]
    times 1 db 0xCC
    times ((((0x1000 - 25 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 25 - ($ - $$)) & 0xFFF) : 0) nop
b103:
    int 54
    fldz
    fstp st0
    mov eax, 0xFFFFFFFE
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    rcr edx, 7
    cmp eax, 32
    lahf
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov cl, 7
    rcl byte [ds:ebp*8-12165089], cl
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    test [edi-1399338], cx
    fnclex
    fldcw word [edi+edi*2-4091046]
    fldz
    fldz
    fdivp st1, st0
    fstp st0
    fstp st0
    fnclex
    fldcw word [gs:ebp-761364272]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    adc ecx, [edi-1392398]
    mov [edi-1358388], edx
    call word far [gs:edi-761297246]
    int 49
    dw 0x8D5
    jmp strict near b104 + 65536
    times 14 db 0xCC
b104:
    jz short x239
    cmp ecx, -4096
x239:
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x9000
    mov edi, 0x153C84
    mov ecx, [gs:esi-759881518]
    rep lodsb
    btc cx, 4
    mov esi, 0x8001
    mov edi, 0x165327
    mov ecx, 1
    cmpsd
    dec ebp
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    enter 16, 0
    leave
    int 49
    dw 0x8D5
    js strict near b105 + 131072
    jns strict near b105 + 131072
b105:
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [gs:ebp-761644562], ah
    mov gs, word [ss:ebp+ebp*8-12082664]
    lds ebp, [ecx+332268]
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0xEF
    pop fs
    mov ecx, [edi+ecx*8+188096]
    les edx, [ds:edi+179916]
    or dword [gs:ebp-1344457], 0x10000000
    bsf eax, [ds:1313857]
    call strict near s1 + -131072
    mov dword [ds:0x130001 + x4], 0x7F
    int 50
    call strict near s1 + -196608
    int 49
    dw 0x0
    jmp dword far [1643005]
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b106:
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, dx
    mov al, [es:di-28813]
    int 54
    fistp word [ebp+90107]
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
    int 54
    fdivr qword [gs:word 61430]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    sub [es:bp+di-8377], di
    int 49
    dw 0x8D5
    push dword 0xB3
    push dword b107
    o32 retf
b107:
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    jg short x240
    cmc
x240:
    push dx
    call strict near x241
    jmp strict near x242
x241:
    movsx esi, word [es:bp+di-20655]
    mov ecx, [gs:word 28684]
    mov bx, 0xDFCE
    ret 2
x242:
    fbld tword [ebp-4]
    fstp st0
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    jnc strict near x243
    sbb si, [gs:bx+16439]
    bts word [ebp+65529], 3
x243:
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [ebp+299516]
    add cl, [gs:word 40955]
    int 49
    dw 0x8D5
    jmp word far [ebp+307710]
    times 6 db 0xCC
b108:
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    db 0x66
    enter 16, 0
    mov [ds:edx*2-1416851], esi
    db 0x66
    leave
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    shld bx, cx, 1
    and bp, 88
    not dword [dword 1416856]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    xadd [ss:dword 1416868], si
    mov [edx], cx
    clc
    times ((((0x1000 - 11 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 11 - ($ - $$)) & 0xFFF) : 0) nop
    mov dx, [edi+1417088]
    int 49
    dw 0x8D5
    jmp strict near b109 + 0
    times 5 db 0xCC
    times ((((0x1000 - 49 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 49 - ($ - $$)) & 0xFFF) : 0) nop
b109:
    mov si, 0
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
x244:
    bound si, [ebp+340490]
x245:
    lgs cx, [edi+1651090]
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [ebp+106494]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov [fs:bp-12289], dx
    mov [es:word 20429], bl
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
ldtab:
    dq 0
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x14DF10, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x14B44A, 0xFFFFF, 0xF2, 0xC
    DESC 0x441870D3, 0xFFFFF, 0xF3, 0xC
    DESC 0xC26D5437, 0xFFFFF, 0xF2, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0x2D636114, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF2, 0xC
    DESC 0x1504DD, 0xFFFFF, 0xF3, 0xC
    DESC 0x140000, 0xFFFFF, 0xF2, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0xF2, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0xF2, 0xC
    DESC 0x1B18DC9C, 0xFFFFF, 0xF2, 0xC
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
    DESC 0x140000, 0xFFFF, 0xF2, 0x0
    DESC 0x150000, 0xFFFF, 0xF2, 0x0
    DESC 0x16FF00, 0xFFFF, 0xF3, 0x0
    DESC 0x170010, 0xFFFF, 0xF2, 0x0
    DESC 0x148000, 0xFFFF, 0xF2, 0x0
    DESC 0x140031, 0xFFFF, 0xF3, 0x0
    DESC 0x170000, 0xFFFF, 0xF3, 0x0
    dd 0x00080000 + cg0, 0xEC00
    dd 0x00080000 + cgp, 0xEC02
    dd 0x00080000 + cgw, 0xE402
    dd 0x00530000 + l3g, 0xEC00
fttab:
    dw x35, x36
    dw x39, x40
    dw x47, x48
    dw x51, x52
    dw x54, x55
    dw x61, x62
    dw x63, x64
    dw x69, x70
    dw x71, x72
    dw x76, x77
    dw x78, x79
    dw x81, x82
    dw x83, x84
    dw x90, x91
    dw x92, x93
    dw x94, x95
    dw x96, x97
    dw x98, x99
    dw x101, x102
    dw x103, x104
    dw x108, x109
    dw x121, x122
    dw x134, x135
    dw x136, x137
    dw x145, x146
    dw x148, x149
    dw x151, x152
    dw x156, x157
    dw x159, x160
    dw x163, x164
    dw x167, x168
    dw x172, x173
    dw x174, x175
    dw x176, x177
    dw x178, x179
    dw x181, x182
    dw x185, x186
    dw x188, x189
    dw x193, x194
    dw x199, x200
    dw x203, x204
    dw x211, x212
    dw x215, x216
    dw x244, x245
ktab:
    times 35 db 0
    dd 0x14DFFC
    dw 0x37
    times 1 db 0
    dw 0x9000
    dd 3
    times 3 db 0
    dd x15 + 0x20000
    dw 0xF3
    dd 0x1546F1
    dd 0x146002
    dd x17
    dw 0xAB
    dw 0xAF
    dd 0x7F
    dd x20 + 0x30000
    times 1 db 0
    dd 100
    dd 199
    dw 0x2FF1
    dw 0xE7
    dw 0x17
    dd b7 + 0x30000
    dw 0x53
    times 3 db 0
    dd x27 + 0x30000
    dd 0x176000
    times 3 db 0
    dd 0xFFFDBFE0
    times 3 db 0
    dd 0
    dd 0x141F4A
    dd x37 + 0x20000
    times 3959 db 0
    dd 0x15300E
    times 3 db 0
    dd 0x15300E
    dw 0xD7
    times 1 db 0
    dd 0xFFFFB004
    dd b20 + 0x10000
    dd 0x153FFE
    dd 2
    dw 0xD7
    dd 0x15C092
    dd 0x143887
    dw 0x35F
    times 1 db 0
    dw 0x37F
    dd 0x14E000
    times 2 db 0
    dw 0x37E
    times 3 db 0
    dw 0x37F
    dd 1
    times 1 db 0
    dd 64
    dd 0x1D018
    dw 0x0
    dw 0x8F
    dd 0x158181
    times 1 db 0
    dd 0x15F0EC
    times 1 db 0
    dd 0x1
    dw 0x8F
    dd b32
    dw 0xAB
    dw 0xFFFE
    times 2 db 0
    dw 0xFF8
    dw 0xEF
    times 1 db 0
    dw 100
    dw 199
    times 2 db 0
    dd 0x150FF8
    dw 0x87
    dd 0x1538F0
    times 2 db 0
    dd b37 + 0x20000
    dd 0x0
    times 2 db 0
    dw 0xF7
    dw 0x1FF3
    dd x88 + 0x0
    times 3 db 0
    dw 100
    dw 199
    dd b41 + 0x30000
    dw 0xF3
    times 3 db 0
    dw 0xBF
    dd b42 + 0x0
    dw 0x53
    dd 0x141000
    dw 0x9F
    times 1 db 0
    dd 3
    dd 0x14EF84
    dw 0xBF
    times 3 db 0
    dw 0xC46E
    dw 0xEF
    times 1 db 0
    dd x113 + 0x0
    times 2 db 0
    dd 64
    dd 8
    times 2 db 0
    dw 0x8FF8
    dd 2
    dd 0x14D7A6
    times 2 db 0
    dd 0x151FF9
    dw 0xBFB
    dd 0xFFFFFFFE
    dw 0x73
    dw 0x67
    dd x154 + 0x30000
    dd b65 + 0x0
    dd 0x14BFF2
    dw 0xBF
    dd b66 + 0x30000
    dd 100
    dd 199
    dd 0x15B047
    times 2 db 0
    dd 0x14A00B
    dw 0x7024
    dw 0x4F
    times 2 db 0
    dw 100
    dw 199
    dd b73
    dw 0xBB
    dd 0x365
    dw 0x2F
    dw 100
    dw 199
    dw b76
    dw 0x9006
    times 3 db 0
    dd 0x141C2F
    dw 0x87
    dw b77
    dw 0xBB
    times 1 db 0
    dd 16
    dw 0x6010
    times 1 db 0
    dw 0x4095
    dw 0x37
    times 1 db 0
    dw x191
    dw 0xC01D
    dw 0x0
    dw 0x21B
    dw 0xBBBE
    dd 4
    dw 0x9FFC
    dw 0xE3
    dw 0xD7
    times 1 db 0
    dw 0xFFFF
    dw 0x4FFC
    dd 0x14999D
    dd 0x6FD79020
    dd 0x144A17
    dw 0x1F
    times 3 db 0
    dw x217
    times 1 db 0
    dw 0x1FFD
    times 1 db 0
    dw 0x40
    dw 0x5B
    dd 0x15B008
    dw 0x67
    dd 0xFFFF
    dd 0x15B44A
    dw 0x57
    dd 0x14B446
    dw 0x5B
    dd b96 + 0x0
    dw 0x77
    times 2 db 0
    dw 0x4000
    times 2 db 0
    dw 0x10
    dd b98 + 0x20000
    dw 0x53
    dd x230 + 0x10000
    dw 0x77
    dd b99 + 0x0
    times 1 db 0
    dw 0x5B
    times 1 db 0
    dd 0x175002
    dd 0xED1DC99
    dw 0xDB
    times 3 db 0
    dw 0x37B
    dw 0x37F
    times 1 db 0
    dd 0x14E3FC
    dd 0x142008
    dd x235 + 0x10000
    dw 0x53
    times 2 db 0
    dd x237 + 0x30000
    dw 0xF3
    dd b103 + 0x0
    times 3 db 0
    dw 0x37E
    dw 0x37F
    dw 0x7A53
    dw 0x107
    dd 16
    times 1 db 0
    dw 0x67
    dd 0x148007
    dw 0x5F
    dd 0x159FF9
    dd 0x159FFB
    dw 0xF7
    dd b106
    dw 0xA3
    dw 0x9E94
    dw b108
    dw 0xA3
    times 1 db 0
    dw 100
    dw 199
    times 3 db 0
    dw 0xFFCB
    dw 0x7F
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
    mov dword [NGDT + 0xEC], 191488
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
    mov dword [NIDT + 3 * 8], 0x530000 + ((l3h - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 3 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x20000) & 0xFFFF0000)
    mov dword [NIDT + 4 * 8], 0x530000 + ((l3h - $$ + 0x20000) & 0xFFFF)
    mov dword [NIDT + 4 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x20000) & 0xFFFF0000)
    mov dword [NIDT + 50 * 8], 0x530000 + ((l3i - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 50 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x0) & 0xFFFF0000)
    mov dword [NIDT + 51 * 8], 0x530000 + ((l3i - $$ + 0x30000) & 0xFFFF)
    mov dword [NIDT + 51 * 8 + 4], 0x0000EF00 + ((l3i - $$ + 0x30000) & 0xFFFF0000)
    mov dword [NIDT + 52 * 8], 0x530000 + ((l3h - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 52 * 8 + 4], 0x0000EE00 + ((l3h - $$ + 0x0) & 0xFFFF0000)
    mov dword [NIDT + 53 * 8], 0xA30000 + ((l3w - $$ + 0x0) & 0xFFFF)
    mov dword [NIDT + 53 * 8 + 4], 0x0000E700 + ((l3w - $$ + 0x0) & 0xFFFF0000)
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
    mov ecx, 1158
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x84ABD6BD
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
x246:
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
    jb x246
    mov edi, 0x140
x247:
    mov eax, edi
    sub eax, 0x140
    and eax, 0x3
    shl eax, 12
    add eax, 0x40207
    mov [PTV + edi * 4], eax
    and eax, ~1
    mov [PTAB + edi * 4], eax
    inc edi
    cmp edi, 0x161
    jb x247
    mov edi, 0x16F
x248:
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
    jb x248
    mov edi, 0x170
x249:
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
    jb x249
    mov edi, 0x190
x250:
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
    jb x250
    mov edi, 0x27
x251:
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
    jb x251
    mov edi, 0x28
x252:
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
    jb x252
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
