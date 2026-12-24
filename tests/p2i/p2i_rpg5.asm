; p2i_rpg5: random level 0 code in 32-bit and 16-bit segments whose pages keep vanishing, with loads of CR0, CR3, the descriptor tables and the debug
; registers and trips to level 3, 5 of 21: every block's registers, flags and memory. The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_gk: random level 0 code under demand paging (mkrk.py 20): seed 3, 20 blocks, at most 16 pages there
RCAP  equ 16
NFT   equ 7
NGDT  equ 0x2CF00                    ; selectors 08h to F8h at the end of a page, the others on the next one, which comes and goes
NIDT  equ 0x26F00                    ; vectors 0 to 1Fh at the end of a page, the others on the next one, which comes and goes
NLDT  equ 0x28000
KPHY  equ 0x2A000                    ; the constants (two pages)
PTV   equ 0x25000                    ; the value of each page's entry when it is there, 0 = not one of ours
SX    equ 0x4A000                    ; the second address space's page directory; also what its PTAB and PTV are further on
TSSB  equ 0x2E000
TSSA  equ 0x2E100
TSSC  equ 0x2E200
RIX   equ 0x24000
NPF   equ 0x24004
NTM   equ 0x24008
FHASH equ 0x24010
PDS   equ 0x24020
PERR  equ 0x24024
XCR2  equ 0x24028
XDS   equ 0x24030
XVEC  equ 0x24034
XERR  equ 0x24038
XEIP  equ 0x2403C
XCS   equ 0x24040
XFL   equ 0x24044
HDS   equ 0x24050
HEIP  equ 0x24054
HCS   equ 0x24058
HFL   equ 0x2405C
HESP  equ 0x24060
HSS   equ 0x24064
PRIV  equ 0x24068
GDSV  equ 0x24070
GEIP  equ 0x24074
GCS   equ 0x24078
GP1   equ 0x2407C
GP2   equ 0x24080
RING  equ 0x24100
    jmp strict near xgo
; No handler looks at the stack through ESP: the program's stack may be a 16-bit one. They take the frame off, work with DS = 10h and put it back.
hpfc: cli                            ; (through a trap gate: from here on alone)
hpf:                                 ; a page is asked for: it comes, the oldest of the last RCAP goes
    push ds
    push dword 0x10
    pop ds
    pop dword [PDS]
    pop dword [PERR]
    pushad
    inc dword [NPF]
    mov ebx, cr2
    mov ecx, ebx
    shr ebx, 12
    cmp ebx, 0x3FF
    ja strict near .plan
    mov edi, cr3
    mov eax, [PTV + edi + ebx * 4]
    test eax, eax
    jz strict near .plan
    mov edx, [PERR]
    test dl, 1
    jz .np
    test dl, 2                       ; it is there: a write to a page that is read-only for good, or level 3 at a page of level 0?
    jz .u
    test al, 2
    jz strict near .plan
.u: test dl, 4
    jz .np
    test al, 4
    jz strict near .plan
.np: test dl, 2                      ; a write asks for all, a read of some pages gets them read-only first
    jnz .w
    test eax, 0x200
    jz .w
    and eax, ~2
.w: mov edx, [PTAB + edi + ebx * 4]
    mov [PTAB + edi + ebx * 4], eax
    invlpg [ecx]
    test dl, 1
    jnz .x
    lea ebx, [PTAB + edi + ebx * 4]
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
    and dword [edx], ~1
    and edx, 0xFFF
    shl edx, 10
    invlpg [edx]
.x: popad
    push dword [PDS]
    pop ds
    iretd
.plan:
    mov [XCR2], ecx
    popad
    push dword [PERR]
    push dword 14
    push dword [PDS]
    pop ds
    jmp strict near hexc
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
hbt: push dword 0
    push dword 0x99
hbad:                                ; vector, error code, EIP, CR2, ESP: the end
    push dword 0x10
    pop ds
    pop dword [XVEC]
    pop dword [XERR]
    pop dword [XEIP]
hbad2:
    mov eax, 0xFB000000
    or eax, [XVEC]
    out DATA_PORT, eax
    mov eax, [XERR]
    out DATA_PORT, eax
    mov eax, [XEIP]
    out DATA_PORT, eax
    mov eax, cr2
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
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
hexc:                                ; a fault that the program wanted: what the processor pushed goes into the block's hash, on behind the instruction
    push ds
    push dword 0x10
    pop ds
    pop dword [XDS]
    pop dword [XVEC]
    pop dword [XERR]
    pop dword [XEIP]
    pop dword [XCS]
    pop dword [XFL]
    pushad
    mov eax, [XEIP]
    mov esi, CODE_BASE + fttab
    mov ecx, NFT
.l: cmp [esi], ax
    je .f
    add esi, 6
    dec ecx
    jnz .l
    popad
    jmp strict near hbad2
.f: mov edx, [FHASH]
    rol edx, 5
    add edx, [XVEC]
    rol edx, 5
    mov ebx, [XERR]
    test byte [esi + 4], 1
    jz .w
    and bl, ~2
.w: add edx, ebx
    rol edx, 5
    add edx, eax
    rol edx, 5
    movzx ebx, word [XCS]
    add edx, ebx
    rol edx, 5
    mov ebx, [XFL]
    and ebx, 0x00077600
    add edx, ebx
    cmp dword [XVEC], 14
    jne .c
    rol edx, 5
    add edx, [XCR2]
.c: mov [FHASH], edx
    mov ax, [esi + 2]
    mov [XEIP], eax
    popad
    push dword [XFL]
    push dword [XCS]
    push dword [XEIP]
    push dword [XDS]
    pop ds
    iretd
hnm:                                 ; device not available: CR0.TS (and EM) off, the x87 instruction again
    push eax
    push ds
    push dword 0x10
    pop ds
    mov eax, cr0
    rol dword [FHASH], 3
    add [FHASH], eax
    and al, 0xF3
    mov cr0, eax
    pop ds
    pop eax
    iretd
hmf:                                 ; an x87 error: its status into the hash, the waiting instruction again
    push eax
    push ds
    push dword 0x10
    pop ds
    xor eax, eax
    fnstsw ax
    and ax, 0x38FF
    rol dword [FHASH], 5
    add [FHASH], eax
    fnclex
    pop ds
    pop eax
    iretd
hdb:                                 ; the single step: all pages away
htm:                                 ; the interrupt: all pages away, the stack's pages neither accessed nor dirty
    pushad
    push ds
    push dword 0x10
    pop ds
    inc dword [NTM]
    xor esi, esi
.l: xor edx, edx
    xchg edx, [RING + esi * 4]
    test edx, edx
    jz .n
    and dword [edx], ~1
.n: inc esi
    cmp esi, RCAP
    jb .l
    mov edi, cr3
    mov esi, 19
.s: and dword [PTAB + edi + 0x5B8 + esi * 4], ~0x60
    dec esi
    jnz .s
    mov cr3, edi
    pop ds
    popad
    iretd
h49:                                 ; the end of a block: a hash of the registers, of the flags that the word behind INT 49 names, of ESP, the segments, CR0
    push ds
    push dword 0x10
    pop ds
    pop dword [HDS]
    pop dword [HEIP]
    pop dword [HCS]
    pop dword [HFL]
    mov [HESP], esp
    mov word [HSS], ss
    lss esp, [PRIV]
    pushad
    push es
    mov eax, [HCS]
    mov es, ax
    mov ebx, [HEIP]
    movzx ecx, word [es:ebx]
    or ecx, 0x47600
    add ebx, 2
    mov [HEIP], ebx
    mov esi, esp
    xor edx, edx
    add edx, [esi + 4]
    rol edx, 5
    add edx, [esi + 8]
    rol edx, 5
    add edx, [esi + 12]
    rol edx, 5
    add edx, [esi + 20]
    rol edx, 5
    add edx, [esi + 24]
    rol edx, 5
    add edx, [esi + 28]
    rol edx, 5
    add edx, [esi + 32]
    rol edx, 5
    mov ax, fs
    shl eax, 16
    mov ax, [esi]
    add edx, eax
    rol edx, 5
    mov ax, gs
    shl eax, 16
    mov ax, [HDS]
    add edx, eax
    rol edx, 5
    mov eax, [HFL]
    and eax, ecx
    add edx, eax
    rol edx, 5
    add edx, [HESP]
    rol edx, 5
    movzx eax, word [HSS]
    add edx, eax
    rol edx, 5
    movzx eax, word [HCS]
    add edx, eax
    rol edx, 5
    mov eax, cr0
    add edx, eax
    rol edx, 5
    add edx, [FHASH]
    mov dword [FHASH], 0
    mov eax, edx
    out DATA_PORT, eax
    pop es
    popad
    lss esp, [HESP]
    push dword [HFL]
    push dword [HCS]
    push dword [HEIP]
    push dword [HDS]
    pop ds
    iretd
h48:                                 ; the end of the program: sixteen hashes of the data, one of the constants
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
    mov esi, KPHY
    mov ecx, 1046
    xor edx, edx
.c: rol edx, 3
    add edx, [esi]
    add esi, 4
    dec ecx
    jnz .c
    mov eax, edx
    out DATA_PORT, eax
    jmp strict near xend
h54: push eax                        ; CR0.TS on (for level 3)
    mov eax, cr0
    or al, 8
    mov cr0, eax
    pop eax
    iretd
h58: push eax                        ; a helper task's word
    push ds
    push dword 0x10
    pop ds
    rol dword [FHASH], 3
    add [FHASH], eax
    pop ds
    pop eax
    iretd
cg0: push ds                         ; behind the gates: no parameter
    push dword 0x10
    pop ds
    add dword [FHASH], 0xC600
    pop ds
    retf
cgp:                                 ; two double words: the address of a double word and what is added to it
    push ds
    push dword 0x10
    pop ds
    pop dword [GDSV]
    pop dword [GEIP]
    pop dword [GCS]
    pop dword [GP1]
    pop dword [GP2]
    push dword [GP2]
    push dword [GP1]
    push dword [GCS]
    push dword [GEIP]
    push eax
    push ecx
    mov ecx, [GP1]
    mov eax, [GP2]
    add eax, [ecx]
    mov [ecx], eax
    rol eax, 7
    add [FHASH], eax
    pop ecx
    pop eax
    push dword [GDSV]
    pop ds
    retf 8
cgw:                                 ; a 16-bit gate, two words
    push ds
    push dword 0x10
    pop ds
    pop dword [GDSV]
    pop word [GEIP]
    pop word [GCS]
    pop word [GP1]
    pop word [GP2]
    push word [GP2]
    push word [GP1]
    push word [GCS]
    push word [GEIP]
    push eax
    movzx eax, word [GP1]
    add ax, [GP2]
    add [FHASH], eax
    pop eax
    push dword [GDSV]
    pop ds
    o16 retf 4
l0g: push eax                        ; behind a gate to the program's own code
    pop eax
    retf
l0h:                                 ; handlers of INT 50 to 52, INT3, INTO
    iretd
l0i: push eax
    push dword 0x12345678
    pop eax
    pop eax
    iretd
l0j: pushfd
    cli
    push ecx
    pop ecx
    popfd
    iretd
l0k: sti
    pushad
    popad
    iretd
BITS 16
l0w: iretw                           ; of INT 53, through a 16-bit gate
BITS 32
BITS 32
    times ((0x1000 - 21 - ($ - $$)) & 0xFFF) nop
s0:
    mov ebx, 0x158008
    mov eax, 0x1521C4
    mov esi, 0x158008
    sub edi, [ds:eax+24256]
    mov ebx, 0x15B3E2
    push edi
    pop edi
    mov esi, [ds:ebx-14749]
    mov esi, [ds:ebx-31101]
    mov eax, [ds:ebx-64026]
    mov ebx, [ds:ebx-82910]
    mov esi, [ds:0x15B000]
x1:
    mov eax, strict dword 0x14D769
x2:
    mov esi, strict dword 0x14629F
    ret
    times ((0x1000 - 10 - ($ - $$)) & 0xFFF) nop
s1:
    mov edx, 0x1457F0
    mov ebx, 0x14B4E8
    mov ebp, 0x1457F1
    mov edx, [ds:edx+7352]
    mov edx, [ds:ebx+64282]
    mov ebp, 0x145831
    mov ebx, 0x156DE9
    mov edi, [ds:ebp+24563]
    mov edi, [ds:ebp+1]
    push edx
    pop edi
    push edx
    pop edx
    mov ebx, [ds:ebx-71097]
x3:
    mov ebx, strict dword 0x15A002
x4:
    mov ebp, strict dword 0x14A1AB
    ret
    times ((0x1000 - 11 - ($ - $$)) & 0xFFF) nop
s2:
    mov edi, 0x147FF8
    mov ebp, 0x14807C
    mov edx, 0x147FFA
    mov ebp, [ds:ebp+76368]
    xor edi, [ds:edx-1]
    mov ebp, [ds:edx+6134]
    movzx edx, byte [ds:edx-20482]
    mov edi, [ds:0x143FFC]
    mov edi, [ds:0x14FFFF]
    mov eax, [ds:0x144008]
    mov eax, 0x14CFFC
    mov edi, 0x14CFFC
    mov edx, [ds:edi+0]
    mov edx, [ds:edi+0]
x5:
    mov ebp, strict dword 0x14C000
x6:
    mov edx, strict dword 0x14B002
    ret
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
hr0:
    pushad
    push ds
    push es
    push dword 0x10
    pop ds
    mov ebx, ds
    mov es, bx
    mov edi, 0x148004
    mov ecx, 0x155004
    mov ebp, 0x1477B8
    mov edi, [ecx+241692]
    cmp edi, ecx
    adc cx, [es:ecx+edi*2-2703122]
    add ebx, ebp
    movzx ebp, cl
    pop es
    pop ds
    popad
    iretd
    times ((((0x1000 - 51 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 51 - ($ - $$)) & 0xFFF) : 0) nop
hr1:
    pushad
    push ds
    push es
    push dword 0x58
    pop ds
    mov ebx, ds
    mov es, bx
    mov ebp, 0x153FF8
    mov esi, 0x154038
    mov ecx, 0x153FF8
    cmp cx, dx
    mov ecx, 2
    rcr eax, cl
    sbb [ecx+1343874], eax
    xor eax, -4096
    mov [1392634], eax
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    pop es
    pop ds
    popad
    iretd
    times ((((0x1000 - 47 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 47 - ($ - $$)) & 0xFFF) : 0) nop
hr2:
    pushad
    push ds
    push es
    push dword 0x10
    pop ds
    mov ebx, ds
    mov es, bx
    mov ecx, 0x145000
    mov edi, 0x14D12F
    mov esi, 0x145010
    mov ecx, [ecx+71708]
    test [edi+35997], ebp
    pop es
    pop ds
    popad
    iretd
    times ((((0x1000 - 16 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 16 - ($ - $$)) & 0xFFF) : 0) nop
hr3:
    pushad
    push ds
    push es
    push dword 0x58
    pop ds
    mov ebx, ds
    mov es, bx
    mov esi, 0x157FFE
    mov ebp, 0x141FF9
    mov edx, 0x141FFA
    cmp bp, bp
    sbb [1401971], eax
    and si, [1413112]
    mov ecx, [edx+319530]
    adc dword [ds:ebp*4-3944421], 1888117045
    mov [1375478], eax
    mov dword [ecx], -87
    mov [ds:esp-135136], bl
    pop es
    pop ds
    popad
    iretd
lstart:
BITS 32
b0:
    mov [esp-170320], ebx
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, 0x150F77
    mov edi, 0x152000
    mov ecx, 8
    rep movsb
    mov esi, 0x155FF7
    mov edi, 0x15B000
    mov ecx, 16
    rep stosb
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    and dl, [ds:esi*8-9842616]
    mov eax, eax
    int 49
    dw 0x8C5
    jmp strict near b1 + 131072
    times 14 db 0xCC
b1:
    sti
    mov si, [ss:edi*2-1488944]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    lmsw word [edi+233496]
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x7:
    int 0x2A
    times 13 db 0xCC
x8:
    add esp, [edi+233498]
    push esp
    pop ebp
    test ebp, edx
    mov ax, 174
    bound ax, [1646640]
    fld qword [ecx+1400824]
    fdivr dword [1425408]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
x9:
    push dword [edi+495600]
x10:
    mov [ds:edi*2-1421717], esi
    mov ecx, [ds:ebp*2-3123936]
    and ecx, 0x60
    int 49
    dw 0x8C5
    push dword 0x13C
    push dword b2
    retf
    times 11 db 0xCC
BITS 16
b2:
    sti
    mov ebp, [ebp-176172]
    push word 125
    mov edi, cr0
    xor edi, 0x10000
    mov cr0, edi
    inc word [ecx+1347488]
    fld dword [ecx+1404828]
    mov esi, cr3
    xor esi, 0x4A000
    mov cr3, esi
    mov [ecx+1428506], bh
    cli
    mov ax, 3
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    mov ah, 140
    sahf
    sti
    bts word [ecx+1392546], 11
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    and al, [esi+1034521]
    sbb si, bx
    int 49
    dw 0x8D5
    jmp strict near b3 + 0
b3:
    fld qword [ds:ecx+1322905]
    call strict near x11
    jmp strict near x12
x11:
x13:
    int 0x29
x14:
    pop si
    jmp si
x12:
    int 59
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0xD
    mov ds, cx
    mov si, 153
    bound si, [ds:ecx*2+1642468]
    int 49
    dw 0x8D5
    mov di, b4
    jmp di
    times 16 db 0xCC
    times ((((0x1000 - 37 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 37 - ($ - $$)) & 0xFFF) : 0) nop
b4:
    mov eax, 0x0
    mov cr3, eax
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    cmpxchg [ds:eax*8+1339391], si
    fcom qword [fs:ecx+1401740]
    fnstsw ax
    and ax, 0xFDFF
    sahf
    mov ecx, dr2
    push ax
    push dx
    call strict near x15
    jmp strict near x16
x15:
    movsx ebp, word [ecx+1417214]
    ret 4
x16:
    int 49
    dw 0x8D5
    jmp dword 0x50:b5 + 0x20000
BITS 32
b5:
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    push ecx
    mov eax, [ecx+1564702]
    mov ecx, cr0
    or ecx, 0x10000
    mov cr0, ecx
    times ((((0x1000 - 8 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 8 - ($ - $$)) & 0xFFF) : 0) nop
    dec byte [eax+1413118]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x34
    o16 pop es
    push edx
    mov esi, 0x153FFD
    push esi
    call word far [esp+77804]
    int 49
    dw 0x8D5
b6:
    sti
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    fld dword [esi]
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, dr3
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push dword 0x12C3
    push dword 0x154
    push dword x17 + 0x30000
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
x17:
    lea eax, [eax+1339394]
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 0x8F
    verr ax
    push dword 0x32C3
    push dword 0x50
    push dword x18 + 0x10000
    iretd
x18:
    mov eax, 39
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    mov [gs:eax+1351679], bl
    mov ecx, 0x14E7F0
    int 49
    dw 0x8D5
    push dword 0x2297
    push dword 0x138
    push dword b7
    iretd
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
BITS 16
b7:
    mov eax, 0xE667
    mov di, 189
    bound di, [es:esi-425384333]
    mov eax, cr3
    xor eax, 0x4A000
    mov cr3, eax
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0xA07
    push word 0x138
    push word x19
    iretw
x19:
    mov esp, [eax+1355788]
    push esp
    pop ecx
    times ((((0x1000 - 21 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 21 - ($ - $$)) & 0xFFF) : 0) nop
    mov esi, cr0
    and esi, 0xFFFEFFFF
    mov cr0, esi
    fcomp qword [ecx-190480]
    int 49
    dw 0x8C5
    push word 0xA0
    push word b8
    retf
    times 5 db 0xCC
b8:
    cmp [ds:eax*4+138425], bx
    mov dword [esp-1247480], 0x43003
    mov bx, [eax+1541966]
    add al, [ds:ecx*2-1267066]
    lgs dx, [esp+102416]
    lds eax, [ecx+102420]
    mov ebp, 0xC000
    mov dr6, ebp
    mov eax, dr6
    and eax, 0xE00F
    mov [ebp+139268], esp
    mov word [ebp+139272], ss
    mov edx, 0xEC03
    mov [esp+246060], edx
    mov ebp, 0x14C0000 + x20
    mov [dword 491816], ebp
    push dword 0x5B
    push dword 0x1A1FE0
    push dword 0x1242
    push dword 0x143
    push dword x21 + 0x0
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    iretd
    times 6 db 0xCC
BITS 32
x21:
    mov [ds:eax+28704], ebx
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    add edx, [ss:eax+1372152]
    mov cx, 0x97F0
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov bp, 148
    bound bp, [ecx-1189846]
    lss esp, [ecx-1206224]
    pushfd
    popfd
    push eax
    push ecx
    mov ebx, x22 + 0x30000
    call ebx
    jmp strict near x23
x22:
    sub [eax+65533], ebp
    sub [eax+61440], ebp
    ret 8
x23:
    push ebp
    call dword 0x6B:x24 + 0x0
    jmp strict near x25
x24:
    neg word [ecx-1447916]
    retf 4
x25:
    push edi
    push ecx
    push ecx
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    call dword 0x12F:0xF77C5755
BITS 16
x20:
    pop dword edx
    pop dword edx
    and edx, 0xFFFF
    add esp, 20
    mov di, 0x5B
    mov es, di
    int 49
    dw 0x8D5
    jmp word far [esp+86057]
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
b9:
    mov bh, [di+30882]
    push dword [ecx-1499136]
    pop dword [di-16411]
    mov di, [eax+307245]
    mov edi, 0x17B010
    xchg esp, edi
    add esp, -1
    dec word [di+64]
    push eax
    mov ax, 30
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    pop eax
    sti
    push si
    push ax
    call dword 0x100:x26 + 0x10000
    jmp strict near x27
BITS 32
x26:
    adc edx, eax
    mov eax, [edi-1216462]
    retf 4
BITS 16
x27:
    fnstenv [ds:bp+di-28828]
    fldenv [ds:bp+20324]
    mov edi, 0x144FF8
    mov ecx, 7
    mov eax, 0x4D5666B3
    a32 rep stosd
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    push ecx
    pop esi
    push dword [es:ecx+1413118]
    push dword 0x150FFD
    call dword 0x10D:0x614DAAD6
    cli
    push eax
    mov ax, 22
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    pop eax
    mov di, 0x10
    mov esi, 0x17A004
    times (((0x1000 - (($ - $$) & 0xFFF)) < 20) ? (0x1000 - (($ - $$) & 0xFFF)) : 0) nop
    mov ss, di
    mov esp, esi
    sti
    int 49
    dw 0x8D5
    mov bx, b10
    jmp bx
    times 13 db 0xCC
b10:
    sti
    mov ebx, 0x1D2BA
    a32 xlatb
    sti
    times ((((0x1000 - 5 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 5 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x2293
    push word 0xB0
    push word x28
    times ((((0x1000 - 2 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 2 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
x28:
    fnclex
    fldcw word [es:ebx+1547645]
    fldz
    fldz
    fdivp st1, st0
    mov ecx, 6
    rcl di, cl
    times ((((0x1000 - 20 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 20 - ($ - $$)) & 0xFFF) : 0) nop
    test [bx+si-3441], ch
    xadd [ds:bp-24725], si
    fstp qword [word 49151]
    fstp st0
    fnclex
    fldcw word [es:ebx+1539455]
    cli
    push eax
    mov ax, 25
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    pop eax
    push word 0x3AD2
    popfw
    times ((((0x1000 - 15 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 15 - ($ - $$)) & 0xFFF) : 0) nop
    mov ax, 5
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    and ax, 1
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    mov dword [ds:ebx*4-1479652], 0x40007
    add ebx, [ecx+531143]
    add cl, [ecx+ecx*4+529771]
    mov [dword 531211], edx
    fild word [esp+290812]
    call dword far [esp+118840]
    invlpg [ds:bp-9742]
    sbb bx, [ds:bp-21144]
    int 49
    dw 0x8D5
    jmp dword 0xA8:b11
b11:
    sti
    mov esi, cr3
    mov cr3, esi
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    mov bx, [ds:bp-24178]
    mov gs, word [esi+36930]
    mov si, 0xDFFE
    mov cx, 16
    mov dx, 0x336
    rep outsw
    int 62
    in ax, 0x4C
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 13 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 13 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 0
x29:
    idiv cx
    times 18 db 0xCC
x30:
    int 49
    dw 0x0
    jmp strict near b12 + 0
    times 3 db 0xCC
    times ((((0x1000 - 42 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 42 - ($ - $$)) & 0xFFF) : 0) nop
b12:
x31:
    db 0x8E, 0xC8
    times 2 db 0xCC
x32:
    mov cx, 1
x33:
    and si, bx
    mov edi, [ds:bp+24424]
    loop x33
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    and word [ds:bp+24432], -4
    mov bx, 0xBFF1
    mov di, 0x5000
    mov cx, 5
x34:
    add ax, [bx+4]
    xor [bx], ax
    mov [di+8], al
    add bx, 2
    add di, 4
    dec cx
    jnz strict near x34
    rol si, 10
    mov esi, dr2
    mov dword [esi-1122300], 0x177FFE
    mov word [esi-1122296], 0x10
    mov dword [fs:esi+164136], 0xA80000 + x35
    mov dword [esi+esi*8-1146580], 0xEC00
    push dword 0x17F
    push dword 0xCF37701E
    push dword 0x242
    push dword 0x143
    push dword x36 + 0x30000
    iretd
    times 6 db 0xCC
BITS 32
x36:
    and ch, [esi+esi*2+113443]
    jno strict near x37
    mov eax, [es:esi+1404936]
x37:
    push dword 0x5A
    pop fs
    mov [73728], ebp
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    test [esi+122888], cl
    push edi
    mov ebx, [esi+421882]
    sbb ecx, [esi+94208]
    call word 0x12C:0x7723
    times 2 db 0xCC
BITS 16
x35:
    pop dword ecx
    pop dword edi
    and edi, 0xFFFF
    add esp, 8
    les esi, [ds:esi*4+331844]
    int 49
    dw 0x8D5
    jmp word [esi-982694]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
b13:
    sti
    mov ebx, 0x2
x38:
    mov cr2, ebx
    mov edx, cr2
    cmp edx, ebx
    jne strict near x38
    lds bp, [fs:esi+319836]
    mov ebx, cr0
    xor ebx, 0x40000
    mov cr0, ebx
    fild dword [edx+1310719]
    fxtract
    fstp qword [edx+1315526]
    fstp dword [dword 1359871]
    mov dx, [esi-4]
    mov ecx, [esi-3823]
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    setnz bl
    movsx ecx, word [ds:esi+1]
    mov edx, 0xC002
    push eax
    mov ax, 8
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    pop eax
    lea ax, [dword 1339116]
    int 60
    int 49
    dw 0x8C5
    push word 0x2243
    push word 0x120
    push word b14
    iretw
b14:
    bswap ebx
    cmp [ds:esi*4-4017360], bp
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
    sub si, bp
    mov dword [es:esi-1001716], 0
    mov ecx, cr3
    mov cr3, ecx
    verr word [ds:edx*2+1544268]
    int 49
    dw 0x8D5
    jmp strict near b15 + 0
    times 15 db 0xCC
b15:
    sti
    mov ax, 0x4
    fldcw word [esp+127061]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    mov cx, 3
x39:
    test [ds:edx*2+1744891], dh
    inc bx
    and si, [esp+299011]
    loop x39
    times ((((0x1000 - 19 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 19 - ($ - $$)) & 0xFFF) : 0) nop
    mov ecx, cr3
    xor ecx, 0x4A000
    mov cr3, ecx
    times ((((0x1000 - 22 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 22 - ($ - $$)) & 0xFFF) : 0) nop
    cwd
    mov eax, [gs:edx+edx*8+1658965]
    int 49
    dw 0x8C5
    push word 0xA57
    push word 0x14C
    push word b16
    iretw
b16:
    fnstsw ax
    and ax, 0x38FF
    lea di, [ecx+edx*8+1310721]
    mov edx, 0x180004
    xchg esp, edx
    push word 0xAC6
    popfw
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    cmp [dword 1384448], ebp
    mov esi, 0x40003
    mov [ds:bp-22508], esi
    mov bx, [fs:esi+1583344]
    mov esi, [dword 1846251]
    mov [edx+305942], cx
    movzx edi, dx
    times ((((0x1000 - 17 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 17 - ($ - $$)) & 0xFFF) : 0) nop
    lea edi, [edx+edx*2-2772990]
    times ((((0x1000 - 3 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 3 - ($ - $$)) & 0xFFF) : 0) nop
    cli
    push eax
    mov ax, 2
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    pop eax
    times (((0x1000 - (($ - $$) & 0xFFF)) < 4) ? (0x1000 - (($ - $$) & 0xFFF)) : 0) nop
    sti
    hlt
    push bp
    mov bx, [edx+32772]
    pop bx
    int 53
    int 49
    dw 0x8D5
b17:
    sub ebx, -4096
    mov ebx, 0x48C00400
    mov dr7, ebx
    mov edi, dr7
    and edi, 0xFFFF03FF
    times ((((0x1000 - 18 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 18 - ($ - $$)) & 0xFFF) : 0) nop
    push word 0x3216
    push word 0x128
    push word x40
    times ((((0x1000 - 1 - ($ - $$)) & 0xFFF) < 300) ? ((0x1000 - 1 - ($ - $$)) & 0xFFF) : 0) nop
    iretw
    times 3 db 0xCC
x40:
    mov ebp, 0x180006
    db 0x66
    enter 32, 4
    lea si, [ecx+1417208]
    db 0x66
    leave
    int 49
    dw 0x8D5
    jmp dword 0x144:b18
b18:
    sti
    mov edx, 0x4A000
    mov cr3, edx
    mov esi, 0x0
    mov cr3, esi
    times ((((0x1000 - 23 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 23 - ($ - $$)) & 0xFFF) : 0) nop
    sub edx, [ds:esi*4+1316625]
    times ((((0x1000 - 12 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 12 - ($ - $$)) & 0xFFF) : 0) nop
    times ((((0x1000 - 10 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 10 - ($ - $$)) & 0xFFF) : 0) nop
    lahf
    wbinvd
    times ((((0x1000 - 9 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 9 - ($ - $$)) & 0xFFF) : 0) nop
    mov [es:dword 1908736], dl
    int 49
    dw 0x8D5
    mov cx, b19
    jmp cx
    times 21 db 0xCC
    times ((((0x1000 - 7 - ($ - $$)) & 0xFFF) < 900) ? ((0x1000 - 7 - ($ - $$)) & 0xFFF) : 0) nop
b19:
    dec word [ss:esi+1847294]
    push word 0x3202
    push word 0x10
    push word 0x5
x41:
    iretw
x42:
    add esp, 6
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
    or ax, ax
    mov si, 0x50
    times ((((0x1000 - 6 - ($ - $$)) & 0xFFF) < 500) ? ((0x1000 - 6 - ($ - $$)) & 0xFFF) : 0) nop
x43:
    ltr si
    times 11 db 0xCC
x44:
    times ((((0x1000 - 4 - ($ - $$)) & 0xFFF) < 100) ? ((0x1000 - 4 - ($ - $$)) & 0xFFF) : 0) nop
    sbb ch, dh
    int 49
    dw 0x8D5
    int 48
BITS 32
    align 4, db 0
gdtab:
    dq 0
    DESC 0x10000, 0xFFFFF, 0x9B, 0xC
    DESC 0x0, 0xFFFFF, 0x93, 0xC
    DESC 0x170000, 0xFFFF, 0x93, 0x0
    DESC 0x170FF0, 0xFFFF, 0x93, 0x0
    DESC 0x0, 0xFFFFF, 0x13, 0xC
    DESC 0x16C000, 0xFFFFF, 0x93, 0xC
    DESC 0x100000, 0xFFFFF, 0x1B, 0xC
    DESC 0x1B8000, 0x1FF, 0x82, 0x0
    DESC 0x100000, 0xFFFFF, 0x99, 0xC
    DESC 0x100000, 0xFFFFF, 0x9B, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x100000, 0xFFFFF, 0x9A, 0xC
    DESC 0x100000, 0xFFFFF, 0xFB, 0xC
    DESC 0x2E000, 0x67, 0x89, 0x0
    dq 0
    DESC 0x28000, 0x1FF, 0x82, 0x0
    dq 0
    dq 0
    DESC 0x28000, 0x1FF, 0x2, 0x0
    DESC 0x100000, 0xFFFF, 0x9B, 0x0
    DESC 0x110000, 0xFFFF, 0x9B, 0x0
    DESC 0x120000, 0xFFFF, 0x9B, 0x0
    DESC 0x130000, 0xFFFF, 0x9A, 0x0
    DESC 0x0, 0xFFFFF, 0x73, 0xC
    DESC 0x100000, 0xFFFFF, 0x7B, 0xC
    dw cg0, 0x8, 0xEC00, 0
    dw cgp, 0x8, 0xEC02, 0
    dw cgw, 0x8, 0xE402, 0
    dw l0g, 0x60, 0xEC00, 2
    DESC 0x100000, 0xFFFFF, 0x9E, 0xC
    DESC 0x0, 0xFFFFF, 0xF0, 0xC
    DESC 0x100000, 0xFFFFF, 0x9B, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x0, 0xFFFFF, 0x93, 0xC
    DESC 0x16FF00, 0xFFFF, 0x93, 0x0
    DESC 0x100000, 0xFFFF, 0x9B, 0x0
    DESC 0x110000, 0xFFFF, 0x9B, 0x0
    DESC 0x120000, 0xFFFF, 0x9A, 0x0
    DESC 0x130000, 0xFFFF, 0x9A, 0x0
    DESC 0x100000, 0xFFFFF, 0xFB, 0xC
    DESC 0x100000, 0xFFFF, 0xFB, 0x0
    DESC 0x110000, 0xFFFF, 0xFB, 0x0
    DESC 0x120000, 0xFFFF, 0xFA, 0x0
    DESC 0x130000, 0xFFFF, 0xFB, 0x0
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x1A0000, 0xFFFF, 0xF3, 0x0
    dq 0
    DESC 0x0, 0xFFFFF, 0x91, 0xC
    dq 0
idtab:
    dw hx0, 0x8, 0x8F00, 0
    dw hdb, 0x8, 0x8E00, 0
    dq 0
    dw l0k, 0x100, 0xEE00, 3
    dw l0i, 0x60, 0xEE00, 0
    dw hx5, 0x8, 0x8F00, 0
    dw hx6, 0x8, 0x8E00, 0
    dw hnm, 0x8, 0x8F00, 0
    dw hb8, 0x8, 0x8E00, 0
    dq 0
    dw hb10, 0x8, 0x8E00, 0
    dw hx11, 0x8, 0x8E00, 0
    dw hx12, 0x8, 0x8E00, 0
    dw hx13, 0x8, 0x8F00, 0
    dw hpf, 0x8, 0x8E00, 0
    dq 0
    dw hmf, 0x8, 0x8F00, 0
    dw hb17, 0x8, 0x8E00, 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dw htm, 0x8, 0x8E00, 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dw hbt, 0x8, 0xE00, 0
    dw hbt, 0x10, 0x8E00, 0
    dq 0
    dw hbt, 0x0, 0x8F00, 0
    dw hbt, 0x38, 0x8E00, 0
    dw hbt, 0x70, 0x8E00, 0
    dq 0
    dq 0
    dw h48, 0x8, 0x8E00, 0
    dw h49, 0x8, 0x8E00, 0
    dw l0h, 0x100, 0xEF00, 1
    dw l0h, 0x60, 0xEE00, 3
    dw l0i, 0x100, 0xEF00, 3
    dw l0w, 0x130, 0xE600, 0
    dw h54, 0x8, 0xEF00, 0
    dw h54, 0x8, 0x6E00, 0
    dq 0
    dq 0
    dw h58, 0x8, 0xEE00, 0
    dw hr0, 0x154, 0xEE00, 3
    dw hr1, 0x100, 0xEF00, 1
    dw hr2, 0x100, 0xEF00, 3
    dw hr3, 0x100, 0xEE00, 2
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
ldtab:
    dq 0
    DESC 0x0, 0xFFFFF, 0xF2, 0xC
    DESC 0x140000, 0xFFFFF, 0x93, 0xC
    DESC 0x140907, 0xFFFFF, 0xF2, 0xC
    DESC 0x0, 0xFFFFF, 0x92, 0xC
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x19742995, 0xFFFFF, 0x92, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0xF3, 0xC
    DESC 0x143E8A, 0xFFFFF, 0x93, 0xC
    DESC 0xA684DF6B, 0xFFFFF, 0xF2, 0xC
    DESC 0x152E1C, 0xFFFFF, 0x92, 0xC
    DESC 0x140000, 0xFFFFF, 0xF3, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0x93, 0xC
    DESC 0xF43EB95E, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FFC0, 0xFFFFF, 0x93, 0xC
    DESC 0x141CA3, 0xFFFFF, 0xF3, 0xC
    DESC 0x13FC59, 0xFFFFF, 0x92, 0xC
    DESC 0x80000000, 0xFFFFF, 0xF3, 0xC
    DESC 0x156784, 0xFFFFF, 0x93, 0xC
    DESC 0x141003, 0xFFFFF, 0xF3, 0xC
    DESC 0x141003, 0xFFFFF, 0x93, 0xC
    DESC 0x150000, 0xFFFF, 0xF3, 0x0
    DESC 0x140000, 0xFFFF, 0x93, 0x0
    DESC 0x140031, 0xFFFF, 0xF3, 0x0
    DESC 0x148000, 0xFFFF, 0x93, 0x0
    DESC 0x170000, 0xFFFF, 0x93, 0x0
    DESC 0x16FF00, 0xFFFF, 0x93, 0x0
    DESC 0x170010, 0xFFFF, 0x93, 0x0
    DESC 0x1719D6, 0xFFFF, 0x93, 0x0
    DESC 0x160000, 0xFFFFF, 0x93, 0xC
    DESC 0xFFFF0000, 0xFFFFF, 0x92, 0xC
    DESC 0x5AC0C37A, 0xFFFFF, 0x92, 0xC
    dw cg0, 0x8, 0xEC00, 0
    dw cgp, 0x8, 0xEC02, 0
    dw cgw, 0x8, 0xE402, 0
    dw l0g, 0x60, 0xEC00, 0
    dq 0
    dq 0
    DESC 0x100000, 0xFFFF, 0x9B, 0x0
    DESC 0x110000, 0xFFFF, 0x9B, 0x0
    DESC 0x120000, 0xFFFF, 0x9B, 0x0
    DESC 0x130000, 0xFFFF, 0x9B, 0x0
    DESC 0x100000, 0xFFFFF, 0x9A, 0xC
    DESC 0x100000, 0xFFFFF, 0xFB, 0xC
    dq 0
    dq 0
    DESC 0x0, 0xFFFFF, 0xF3, 0xC
    DESC 0x19FFE0, 0xFFFF, 0xF3, 0x0
    DESC 0x100000, 0xFFFF, 0xFB, 0x0
    DESC 0x110000, 0xFFFF, 0xFB, 0x0
    DESC 0x120000, 0xFFFF, 0xFB, 0x0
    DESC 0x130000, 0xFFFF, 0xFB, 0x0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
    dq 0
pvt:
    dd 0x10007, 0x11007, 0x12007, 0x13007, 0x14007, 0x15007, 0x16007, 0x17007
    dd 0x18007, 0x19007, 0x1A007, 0x1B007, 0x1C007, 0x1D007, 0x1E007, 0x1F007
    dd 0x10007, 0x11007, 0x12007, 0x13007, 0x14007, 0x15007, 0x16007, 0x17007
    dd 0x18007, 0x19007, 0x1A007, 0x1B007, 0x1C007, 0x1D007, 0x1E007, 0x1F007
    dd 0x10007, 0x11007, 0x12007, 0x13007, 0x14007, 0x15007, 0x16007, 0x17007
    dd 0x18007, 0x19007, 0x1A007, 0x1B007, 0x1C007, 0x1D007, 0x1E007, 0x1F007
    dd 0x10007, 0x11007, 0x12007, 0x13007, 0x14007, 0x15007, 0x16007, 0x17007
    dd 0x18007, 0x19007, 0x1A007, 0x1B007, 0x1C007, 0x1D007, 0x1E007, 0x1F007
    dd 0x40007, 0x41005, 0x42007, 0x43203, 0x40203, 0x41207, 0x42001, 0x43007
    dd 0x40203, 0x41005, 0x42007, 0x43007, 0x40007, 0x41007, 0x42007, 0x43003
    dd 0x40007, 0x41007, 0x42007, 0x43007, 0x40007, 0x41207, 0x42007, 0x43007
    dd 0x40007, 0x41007, 0x42007, 0x43007, 0x40207, 0x41007, 0x42007, 0x43007
    dd 0x40207, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x45803
    dd 0x44807, 0x45807, 0x44803, 0x45803, 0x44803, 0x45807, 0x44807, 0x45807
    dd 0x44803, 0x45807, 0x44803, 0x45807, 0x44803, 0x45807, 0x44803, 0x45807
    dd 0x44807, 0x45803, 0x0, 0x0, 0x46207, 0x0, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x2A005, 0x2B005, 0x2A005, 0x2B005, 0x2A005, 0x2B005, 0x2A005, 0x2B005
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x47007, 0x48007, 0x47007, 0x48007, 0x47007, 0x48007, 0x47007, 0x48007
    dd 0x47007, 0x48007, 0x47007, 0x48007, 0x47007, 0x48007, 0x47007, 0x48007
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x26803, 0x27003
    dd 0x28203, 0x0, 0x0, 0x0, 0x2C803, 0x2D203, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x10007, 0x11007, 0x12007, 0x13007, 0x14007, 0x15007, 0x16007, 0x17007
    dd 0x18007, 0x19007, 0x1A007, 0x1B007, 0x1C007, 0x1D007, 0x1E007, 0x1F007
    dd 0x10007, 0x11007, 0x12007, 0x13007, 0x14007, 0x15007, 0x16007, 0x17007
    dd 0x18007, 0x19007, 0x1A007, 0x1B007, 0x1C007, 0x1D007, 0x1E007, 0x1F007
    dd 0x10007, 0x11007, 0x12007, 0x13007, 0x14007, 0x15007, 0x16007, 0x17007
    dd 0x18007, 0x19007, 0x1A007, 0x1B007, 0x1C007, 0x1D007, 0x1E007, 0x1F007
    dd 0x10007, 0x11007, 0x12007, 0x13007, 0x14007, 0x15007, 0x16007, 0x17007
    dd 0x18007, 0x19007, 0x1A007, 0x1B007, 0x1C007, 0x1D007, 0x1E007, 0x1F007
    dd 0x42007, 0x42005, 0x43007, 0x41203, 0x41203, 0x40207, 0x41001, 0x41007
    dd 0x40203, 0x42005, 0x42007, 0x43007, 0x42007, 0x42007, 0x41007, 0x42003
    dd 0x43007, 0x42007, 0x43007, 0x40007, 0x40007, 0x42207, 0x43007, 0x40007
    dd 0x41007, 0x40007, 0x40007, 0x40007, 0x40207, 0x42007, 0x42007, 0x42007
    dd 0x42207, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x45803
    dd 0x44807, 0x45807, 0x44803, 0x45803, 0x44803, 0x45807, 0x44807, 0x45807
    dd 0x44803, 0x45807, 0x44803, 0x45807, 0x44803, 0x45807, 0x44803, 0x45807
    dd 0x44807, 0x45803, 0x0, 0x0, 0x46207, 0x0, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x2A005, 0x2B005, 0x2A005, 0x2B005, 0x2A005, 0x2B005, 0x2A005, 0x2B005
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x47007, 0x48007, 0x47007, 0x48007, 0x47007, 0x48007, 0x47007, 0x48007
    dd 0x47007, 0x48007, 0x47007, 0x48007, 0x47007, 0x48007, 0x47007, 0x48007
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x26803, 0x27003
    dd 0x28203, 0x0, 0x0, 0x0, 0x2C803, 0x2D203, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
    dd 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0
fttab:
    dw x7, x8, 0
    dw x9, x10, 0
    dw x13, x14, 0
    dw x29, x30, 0
    dw x31, x32, 0
    dw x41, x42, 0
    dw x43, x44, 0
    align 4, db 0
ktab:
    times 32 db 0
    dd 0x149F87
    dd 0x14FCF6
    dw 0xCFF3
    dd 0x6024
    times 2 db 0
    dw 100
    dw 199
    times 4042 db 0
    dw 100
    dw 199
    dw 0x931E
    dw 0xDA
    times 2 db 0
    dw 100
    dw 199
    dd 0x17C000
    dw 0x2004
    dw 0x54
    dd 0xF68B
    dw 0x5D
    dw 100
    dw 199
    times 2 db 0
    dd 0x1ADFFC
    dw 0x16B
    times 3 db 0
    dw b9
    dw 0x130
    dw 0xD020
    times 3 db 0
    dd 0x15A000
    times 1 db 0
    dw 0x37E
    dw 0x37F
    times 1 db 0
    dd 0x2B9E48A8
    dw 0xD1
    dw 0xF
    dd 0x146EF0
    dw 0x64
    dw b13
    dw 0x6EF4
    dw 0x10
    dw 0x103
    times 1 db 0
    dw 0xF7F
    dd 0x155008
    align 4, db 0
xgo:
    cld
    mov esi, CODE_BASE + gdtab
    mov edi, 0x2CF00
    mov ecx, 100
    rep movsd
    mov eax, cr0
    or eax, 0x10020
    mov cr0, eax
    mov edi, 0x24000
    mov ecx, 128
    xor eax, eax
    rep stosd
    mov word [0x24200], 0x18F
    mov dword [0x24202], NGDT
    lgdt [0x24200]
    mov esi, CODE_BASE + idtab
    mov edi, 0x26F00
    mov ecx, 200
    rep movsd
    mov word [0x24208], 0x31F
    mov dword [0x2420A], NIDT
    lidt [0x24208]
    mov edi, 0x2E000
    mov ecx, 26
    xor eax, eax
    rep stosd
    mov dword [TSSB + 4], 0x37000
    mov dword [TSSB + 8], 0x10
    mov dword [TSSB + 0x64], 0x00680000
    mov dword [PRIV], 0x37800
    mov dword [PRIV + 4], 0x10
    mov ax, 0x70
    ltr ax
    mov esi, CODE_BASE + ldtab
    mov edi, 0x28000
    mov ecx, 128
    rep movsd
    mov ax, 0x80
    lldt ax
    mov esi, CODE_BASE + ktab
    mov edi, 0x2A000
    mov ecx, 1047
    rep movsd
    mov edi, 0x40000
    mov ecx, 0x1000
    mov eax, 0x55C43F87
.d40000: imul eax, eax, 0x41C64E6D
    add eax, 0x3039
    mov [edi], eax
    add edi, 4
    dec ecx
    jnz .d40000
    mov edi, 0x44000
    mov ecx, 0x800
    mov eax, 0x8608EF13
.d44000: imul eax, eax, 0x41C64E6D
    add eax, 0x3039
    mov [edi], eax
    add edi, 4
    dec ecx
    jnz .d44000
    mov edi, 0x25000
    mov ecx, 1024
    xor eax, eax
    rep stosd
    mov edi, 0x6F000
    mov ecx, 1024
    xor eax, eax
    rep stosd
    mov edi, 0x4A000
    mov ecx, 1024
    xor eax, eax
    rep stosd
    mov ecx, 0x80
.u: and dword [PTAB + ecx * 4 - 4], ~4
    dec ecx
    jnz .u
    mov esi, PTAB
    mov edi, PTAB + SX
    mov ecx, 0x400
    rep movsd
    mov dword [SX], PTAB + SX + 7
    mov esi, CODE_BASE + pvt
    xor edi, edi
.s: mov ebx, 0x100
.p: mov eax, [esi]
    add esi, 4
    mov edx, eax
    test eax, 0x800
    jnz .a
    mov [PTV + edi + ebx * 4], eax
    and edx, ~1
.a: and edx, ~0x800
    mov [PTAB + edi + ebx * 4], edx
    inc ebx
    cmp ebx, 0x1E0
    jb .p
    add edi, SX
    cmp edi, SX
    je .s
    mov dword [PTV + 0x9C], 0x27003
    mov dword [PTAB + 0x9C], 0x27002
    mov dword [PTV + 0xA0], 0x28203
    mov dword [PTAB + 0xA0], 0x28202
    mov dword [PTV + 0xB4], 0x2D203
    mov dword [PTAB + 0xB4], 0x2D202
    mov dword [PTV + 0x4A09C], 0x27003
    mov dword [PTAB + 0x4A09C], 0x27002
    mov dword [PTV + 0x4A0A0], 0x28203
    mov dword [PTAB + 0x4A0A0], 0x28202
    mov dword [PTV + 0x4A0B4], 0x2D203
    mov dword [PTAB + 0x4A0B4], 0x2D202
    mov eax, cr3
    mov cr3, eax
    fninit
    mov al, 0x20
    out 0xF4, al
    mov esp, 0x178000
    push dword 0x3202
    push dword 0x50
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
