; p2i_x87rg3: register forms of the x87 refused by the code segment's limit (rgiss). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; lv3_c: made by pm47/lv/3/gen_d.py (LIM, control word 37f, up to 4 older)
    jmp near body
IVT  equ 0x2E000
GDTD equ 0x2D000
STO  equ 0x45100
OPA  equ 0x45140
OPC  equ 0x45170
OPB  equ 0x45180
OPX  equ 0x44FFC
IMG  equ 0x45200
IMGR equ 0x45300
IMGE equ 0x45380
JNK  equ 0x45400
CBUF equ 0x45500
V    equ 0x45600
TP   equ V
KIND equ V + 4
SLED equ V + 8
PAR  equ V + 12
HT   equ V + 16
DR7V equ V + 20
CASN equ V + 24
ACC  equ V + 28
NO   equ V + 32
CWV  equ V + 36
FPT  equ V + 40
CC   equ 0x45700
align 8
ivd: dw 0x31 * 8 - 1
    dd IVT
gvd: dw 0xFF
    dd GDTD
%macro BAD 1
bad%1: mov eax, 0xFA000000 + %1
    out DATA_PORT, eax
    mov eax, [esp]
    out DATA_PORT, eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 8]
    out DATA_PORT, eax
    hlt
%endmacro
    BAD 0
    BAD 6
    BAD 8
    BAD 11
notref: mov eax, 0xFA0000AA
    out DATA_PORT, eax
    hlt

ha0:
    jmp near cmn
ha1:
    nop
    jmp near cmn
ha2:
    fst dword [STO]
    jmp near cmn
ha3:
    fst qword [STO]
    jmp near cmn
ha4:
    fstp qword [STO]
    jmp near cmn
ha5:
    fistp qword [STO]
    jmp near cmn
ha6:
    fxch st1
    jmp near cmn
ha7:
    faddp st1, st0
    jmp near cmn
ha8:
    fld st1
    jmp near cmn
ha9:
    fld qword [OPA]
    jmp near cmn
ha10:
    fnstsw ax
    mov [STO], ax
    jmp near cmn
ha11:
    fldcw [OPC]
    jmp near cmn
ha12:
    fst qword [OPX]
    jmp near cmn
ha13:
    fistp word [STO]
    jmp near cmn
align 4
hat: dd ha0, ha1, ha2, ha3, ha4, ha5, ha6, ha7, ha8, ha9, ha10, ha11, ha12, ha13, 0
hs0:
    jmp near cmn
hs1:
    nop
    jmp near cmn
hs2:
    fxch st1
    jmp near cmn
hs3:
    fst qword [STO]
    jmp near cmn
align 4
hst: dd hs0, hs1, hs2, hs3, 0
hn0:
    jmp near cmn
hn1:
    nop
    jmp near cmn
hn2:
    fnstsw ax
    mov [STO], ax
    jmp near cmn
hn3:
    fnclex
    jmp near cmn
hn4:
    fnclex
    fxch st1
    jmp near cmn
hn5:
    fnstenv [JNK]
    jmp near cmn
hn6:
    fnstcw [STO]
    jmp near cmn
hn7:
    fnstsw [STO]
    jmp near cmn
hn8:
    fnclex
    fld1
    jmp near cmn
hn9:
    fnclex
    fst qword [STO]
    jmp near cmn
hn10:
    fninit
    jmp near cmn
align 4
hnt: dd hn0, hn1, hn2, hn3, hn4, hn5, hn6, hn7, hn8, hn9, hn10, 0
hc0:
    clts
    jmp near cmn
hc1:
    clts
    nop
    jmp near cmn
hc2:
    clts
    fst dword [STO]
    jmp near cmn
hc3:
    clts
    fst qword [STO]
    jmp near cmn
hc4:
    clts
    fstp qword [STO]
    jmp near cmn
hc5:
    clts
    fistp qword [STO]
    jmp near cmn
hc6:
    clts
    fxch st1
    jmp near cmn
hc7:
    clts
    faddp st1, st0
    jmp near cmn
hc8:
    clts
    fld st1
    jmp near cmn
hc9:
    clts
    fld qword [OPA]
    jmp near cmn
hc10:
    clts
    fnstsw ax
    mov [STO], ax
    jmp near cmn
hc11:
    clts
    fldcw [OPC]
    jmp near cmn
hc12:
    clts
    fst qword [OPX]
    jmp near cmn
hc13:
    clts
    fistp word [STO]
    jmp near cmn
align 4
hct: dd hc0, hc1, hc2, hc3, hc4, hc5, hc6, hc7, hc8, hc9, hc10, hc11, hc12, hc13, 0
he0:
    mov eax, 0x80010011
    mov cr0, eax
    jmp near cmn
he1:
    mov eax, 0x80010011
    mov cr0, eax
    nop
    jmp near cmn
he2:
    mov eax, 0x80010011
    mov cr0, eax
    fst dword [STO]
    jmp near cmn
he3:
    mov eax, 0x80010011
    mov cr0, eax
    fst qword [STO]
    jmp near cmn
he4:
    mov eax, 0x80010011
    mov cr0, eax
    fstp qword [STO]
    jmp near cmn
he5:
    mov eax, 0x80010011
    mov cr0, eax
    fistp qword [STO]
    jmp near cmn
he6:
    mov eax, 0x80010011
    mov cr0, eax
    fxch st1
    jmp near cmn
he7:
    mov eax, 0x80010011
    mov cr0, eax
    faddp st1, st0
    jmp near cmn
he8:
    mov eax, 0x80010011
    mov cr0, eax
    fld st1
    jmp near cmn
he9:
    mov eax, 0x80010011
    mov cr0, eax
    fld qword [OPA]
    jmp near cmn
he10:
    mov eax, 0x80010011
    mov cr0, eax
    fnstsw ax
    mov [STO], ax
    jmp near cmn
he11:
    mov eax, 0x80010011
    mov cr0, eax
    fldcw [OPC]
    jmp near cmn
he12:
    mov eax, 0x80010011
    mov cr0, eax
    fst qword [OPX]
    jmp near cmn
he13:
    mov eax, 0x80010011
    mov cr0, eax
    fistp word [STO]
    jmp near cmn
align 4
het: dd he0, he1, he2, he3, he4, he5, he6, he7, he8, he9, he10, he11, he12, he13, 0
t0:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t0_f:
    fld1
    fld1
    fxch st2
    fchs
    jmp near notref
t1:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t1_f:
    fld1
    fld1
    fxch st2
    fchs
    jmp near notref
t2:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t2_f:
    fxch st1
    fld1
    fxch st2
    fchs
    jmp near notref
t3:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t3_f:
    fxch st1
    fld1
    fxch st2
    fchs
    jmp near notref
t4:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t4_f:
    faddp st1, st0
    fld1
    fxch st2
    fchs
    jmp near notref
t5:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t5_f:
    faddp st1, st0
    fld1
    fxch st2
    fchs
    jmp near notref
t6:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t6_f:
    fdivr st0, st2
    fld1
    fxch st2
    fchs
    jmp near notref
t7:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t7_f:
    fdivr st0, st2
    fld1
    fxch st2
    fchs
    jmp near notref
t8:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t8_f:
    fchs
    fld1
    fxch st2
    fchs
    jmp near notref
t9:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t9_f:
    fchs
    fld1
    fxch st2
    fchs
    jmp near notref
t10:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t10_f:
    fld st3
    fld1
    fxch st2
    fchs
    jmp near notref
t11:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t11_f:
    fld st3
    fld1
    fxch st2
    fchs
    jmp near notref
t12:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t12_f:
    fstp st1
    fld1
    fxch st2
    fchs
    jmp near notref
t13:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t13_f:
    fstp st1
    fld1
    fxch st2
    fchs
    jmp near notref
t14:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t14_f:
    fcomp st1
    fld1
    fxch st2
    fchs
    jmp near notref
t15:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
t15_f:
    fcomp st1
    fld1
    fxch st2
    fchs
    jmp near notref
t16:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
    times 14 db 0x26
    fld1
    fld1
    fxch st2
    fchs
    jmp near notref
t17:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
    times 14 db 0x26
    fxch st1
    fld1
    fxch st2
    fchs
    jmp near notref
t18:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
    times 14 db 0x26
    faddp st1, st0
    fld1
    fxch st2
    fchs
    jmp near notref
t19:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
    times 14 db 0x26
    fdivr st0, st2
    fld1
    fxch st2
    fchs
    jmp near notref
t20:
    fdivr st0, st1
    fsub st0, st2
    fsqrt
    fabs
    times 14 db 0x26
    fchs
    fld1
    fxch st2
    fchs
    jmp near notref
align 4
ttab:
    dd t0, 0x9, t0_f, hat, 0x0
    dd t1, 0x9, t1_f - 1, hat, 0x0
    dd t2, 0x9, t2_f, hat, 0x0
    dd t3, 0x9, t3_f - 1, hat, 0x0
    dd t4, 0x9, t4_f, hat, 0x0
    dd t5, 0x9, t5_f - 1, hat, 0x0
    dd t6, 0x9, t6_f, hat, 0x0
    dd t7, 0x9, t7_f - 1, hat, 0x0
    dd t8, 0x9, t8_f, hat, 0x0
    dd t9, 0x9, t9_f - 1, hat, 0x0
    dd t10, 0x9, t10_f, hat, 0x0
    dd t11, 0x9, t11_f - 1, hat, 0x0
    dd t12, 0x9, t12_f, hat, 0x0
    dd t13, 0x9, t13_f - 1, hat, 0x0
    dd t14, 0x9, t14_f, hat, 0x0
    dd t15, 0x9, t15_f - 1, hat, 0x0
    dd t16, 0x1, 0, hat, 0x0
    dd t17, 0x1, 0, hat, 0x0
    dd t18, 0x1, 0, hat, 0x0
    dd t19, 0x1, 0, hat, 0x0
    dd t20, 0x1, 0, hat, 0x0
    dd 0
align 4
cdat: dq 2.718281828, 0.0, 1.732050807, 9.87654321
CW1: dd 0x37f
opad: dd 0x3FC00000, 0x40091EB8, 0xFFFF1234, 0x00000005, 0x3F9D70A4, 0x400051EB, 0, 0
opbd: db 0x35, 0xc2, 0x68, 0x21, 0xa2, 0xda, 0x0f, 0xc9, 0x00, 0x40
    times 6 db 0
    db 0x56, 0x34, 0x12, 0x90, 0x78, 0x56, 0x34, 0x12, 0x00, 0x80, 0, 0, 0, 0, 0, 0

cmn:
    fnsave [IMG]
    mov ebp, esp
    mov esp, 0x38000
    xor eax, eax
    mov dr7, eax
;DET
    mov dr6, eax
    mov edx, [ACC]
    mov ebx, [KIND]
    test bl, 1
    jz short .ne
    rol edx, 5
    add edx, [ebp]
    add ebp, 4
.ne: rol edx, 5
    mov eax, [ebp]
    sub eax, [SLED]
    add edx, eax
    test bl, 2
    jz short .nc
    mov eax, cr2
    rol edx, 5
    add edx, eax
.nc: mov eax, [IMG]
    shl eax, 16
    mov ax, [IMG + 4]
    rol edx, 5
    add edx, eax
    rol edx, 5
    movzx ecx, word [IMG + 8]
    add edx, ecx
    rol edx, 5
;FIP
    add edx, [IMG + 12]
;FIPE
    movzx ecx, word [IMG + 4]
    shr ecx, 11
    and ecx, 7
    movzx edi, word [IMG + 8]
    ror di, cl
    ror di, cl
    mov esi, IMG + 28
    mov ecx, 8
.r: mov eax, edi
    and eax, 3
    cmp eax, 3
    je short .e
    rol edx, 7
    add edx, [esi]
    rol edx, 7
    add edx, [esi + 4]
    movzx eax, word [esi + 8]
    rol edx, 7
    add edx, eax
.e: add esi, 10
    shr edi, 2
    dec ecx
    jnz .r
    test bl, 4
    jnz short .nm
    mov eax, [STO]
    rol edx, 5
    add edx, eax
    mov eax, [STO + 4]
    rol edx, 5
    add edx, eax
    mov eax, [STO + 8]
    rol edx, 5
    add edx, eax
    mov eax, [OPX - 0x3000 - 4]
    add edx, eax
    mov eax, [OPX - 0x3000]
    rol edx, 5
    add edx, eax
.nm: mov [ACC], edx
    mov dword [OPX - 0x3000 - 4], 0x51525354
    mov dword [OPX - 0x3000], 0x61626364
    sub dword [NO], 2
    jns near nl_
    mov eax, edx
    out DATA_PORT, eax
    add dword [HT], 4
    jmp near hl
body:
    mov esp, 0x38000
    cld
    mov edi, IVT
    mov ecx, 0x31 * 2
    xor eax, eax
    rep stosd
%macro IG 2
    mov dword [IVT + (%1) * 8], 0x00080000 + (%2)
    mov dword [IVT + (%1) * 8 + 4], 0x8E00
%endmacro
    IG 0x00, bad0
    IG 0x01, bad0
    IG 0x06, bad6
    IG 0x07, bad0
    IG 0x08, bad8
    IG 0x0B, bad11
    IG 0x0C, bad0
    IG 0x0D, bad0
    IG 0x0E, bad0
    IG 0x10, bad0
    IG 0x11, bad0
    IG 0x30, bad0
    lidt [cs:ivd]
    sgdt [JNK]
    mov esi, [JNK + 2]
    mov edi, GDTD
    mov ecx, 0x50 / 4
    rep movsd
    ; 50h: the code segment with a limit; 58h: the data segment that ends at 41FFF
    mov dword [GDTD + 0x50], ((CODE_BASE & 0xFFFF) << 16) + 0xFFFF
    mov dword [GDTD + 0x54], 0x00409A00 + (CODE_BASE >> 16)
    mov dword [GDTD + 0x58], 0x00001FFF
    mov dword [GDTD + 0x5C], 0x00449200
    lgdt [cs:gvd]
    mov esi, CODE_BASE + cdat
    mov edi, CC + 48
    mov ecx, 8
    rep movsd
    mov esi, CODE_BASE + opad
    mov edi, OPA
    mov ecx, 8
    rep movsd
    mov esi, CODE_BASE + opbd
    mov edi, OPB
    mov ecx, 8
    rep movsd
    mov esi, CODE_BASE + opbd
    mov edi, CC + 0x11
    mov ecx, 3
    rep movsd
    mov dword [OPX], 0x33333333
    mov dword [OPX + 4], 0x40033333
    mov dword [OPX + 8], 0
    mov dword [OPC], 0x27F
    mov eax, [CODE_BASE + CW1]
    mov [CWV], eax
    mov dword [CC + 32], 0x1B               ; LMSW: TS, MP, PE (ET)
    mov dword [CC + 40], 0x37B
    mov dword [CC + 44], 0xF7F
    fninit
    fld qword [CC + 48]
    fld qword [CC + 64]
    fldpi
    fld1
    fnstenv [IMGE]
    fnsave [IMGR]
    mov eax, cr0
    or eax, 0x10020
    mov cr0, eax
    mov dword [CASN], 0xCA000000
    mov dword [TP], CODE_BASE + ttab

    mov dword [PTAB + 0x42 * 4], 0x42002
    mov eax, cr3
    mov cr3, eax
    jmp near tl
tl_next:
    add dword [TP], 20
tl: mov esi, [TP]
    mov eax, [esi]
    test eax, eax
    jz near fin
    mov [SLED], eax
    mov eax, [esi + 4]
    mov [KIND], eax
    mov eax, [esi + 8]
    mov [PAR], eax
    mov [GDTD + 0x50], ax
    mov eax, [esi + 12]
    mov [HT], eax
    mov eax, [esi + 16]
    mov [DR7V], eax
    mov eax, [CASN]
    out DATA_PORT, eax
    inc dword [CASN]
hl: mov esi, [HT]
    mov eax, [CODE_BASE + esi]
    test eax, eax
    jz near tl_next
    mov [IVT + 1 * 8], ax
    mov [IVT + 7 * 8], ax
    mov [IVT + 12 * 8], ax
    mov [IVT + 13 * 8], ax
    mov [IVT + 14 * 8], ax
    mov [IVT + 16 * 8], ax
    mov [IVT + 17 * 8], ax
    mov [IVT + 0x30 * 8], ax
    mov dword [ACC], 0
    mov dword [NO], 8
nl_:
    mov eax, 0x11111111
    mov [STO], eax
    mov [STO + 4], eax
    mov [STO + 8], eax
    test byte [KIND], 16
    jz short .nd
    mov eax, [PAR]
    mov dr0, eax
    mov eax, [DR7V]
    mov dr7, eax
.nd: fninit
    fldcw [CWV]
    fld qword [CC + 56]                     ; st3: zero
    fld qword [CC + 48]
    fld qword [CC + 64]
    fld qword [CC + 72]
    mov eax, 0x3FF
    mov edx, 0x80010015
    mov ecx, 0x80010019
    push dword 0x102
    mov ebx, [SLED]
    add ebx, [NO]
    test byte [KIND], 8
    jnz short .fr
    jmp ebx
.fr: mov [FPT], ebx
    mov word [FPT + 4], 0x50
    jmp far [FPT]
fin:
    mov ax, 0x10
    mov es, ax


    mov al, 1
    out STATUS_PORT, al
    hlt
