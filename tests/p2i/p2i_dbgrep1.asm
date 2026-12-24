; p2i_dbgrep1: a repeated string onto a watched place: where it stops, 1 of 2 (dbglast). The words demanded are ours; those of a real Intel processor
; (i5, /dev/kvm) differ in cases 174 176 (hexadecimal): how far a repeated string runs on behind its breakpoint: the real processor gives other words
; from run to run.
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
; lv13_e (gen_e.py 60 60 1 0,1,4,5,6,7 46,4,5,41,1,19): events in every clock around the last instruction of a page
HSH equ 0x23E00
H0_ equ 0x23E04
NBD equ 0x23E08
FBD equ 0x23E0C
HBD equ 0x23E10
DD_ equ 0x23E14
KND equ 0x23E18
XEV equ 0x23E1C
TEV equ 0x23E20
TAT equ 0x23E24
MOD equ 0x23E28
FLG equ 0x23E2C
EIS equ 0x23E30
NDP equ 0x23E34
EAV equ 0x23E38
FMK equ 0x23E3C
E41 equ 0x23E40
E26 equ 0x23E44
E25 equ 0x23E48
EDP equ 0x23E4C
SFL equ 0x23E50
RTA equ 0x23E54
LS0 equ 0x23E58
LS1 equ 0x23E5C
LS2 equ 0x23E60
LF1 equ 0x23E68
LF2 equ 0x23E6C
LL1 equ 0x23E70
LL2 equ 0x23E74
INE equ 0x23E78
LAT equ 0x23E7C
ATC equ 0x23E80
NOA equ 0x23E84
LTN equ 0x23E88
TPL equ 0x23A00
    jmp near estart
align 8
eidt: times 0x31 dq 0
eidte:
eidtd: dw eidte - eidt - 1
    dd CODE_BASE + eidt
%macro HADD 0
    rol dword [ss:HSH], 5
    add [ss:HSH], eax
%endmacro
hdb: push eax
    mov eax, [ss:esp + 4]
    HADD
    mov eax, dr6
    and eax, 0x4003
    test eax, 0x4001
    jz .c
    and eax, 0x4001
.c: HADD
    test eax, 2
    jz .q
    or dword [ss:esp + 12], 0x10000
.q: xor eax, eax
    mov dr6, eax
    pop eax
    iretd
hpf: push eax
    mov eax, [ss:esp + 4]
    add eax, 0xE0000
    HADD
    mov eax, [ss:esp + 8]
    HADD
    mov eax, cr2
    HADD
    mov eax, [ss:E41]
    mov [ss:PTAB + 0x41 * 4], eax
    mov eax, [ss:E26]
    mov [ss:PTAB + 0x26 * 4], eax
    pop eax
    add esp, 4
    iretd
hev: push eax
    mov eax, [ss:esp + 4]
    cmp eax, 0x31000
    jne .a
    inc dword [ss:TAT]
    inc dword [ss:ATC]
.a: cmp eax, 0x31000
    ja .b
    cmp dword [ss:INE], 0
    je .c
.b: mov dword [ss:LAT], 1
.c: inc dword [ss:XEV]
    inc dword [ss:TEV]
    pop eax
    iretd
hsw: push eax
    mov eax, [ss:esp + 4]
    add eax, 0x300000
    HADD
    pop eax
    iretd
hot: mov eax, 0xBAD
    HADD
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x37F00
    jmp near edone
eland:                                  ; stands at the start of the next page
    nop
    lea ecx, [ecx + 1]
    pushfd
    and dword [ss:esp], 0xFFFFFEFF
    popfd
    jmp dword [ss:EDP]
elande:
f46:   ; REP MOVSD onto [EBX]
    mov edi, ebx
    rep movsd
f46e:
f4:   ; REP MOVSD
    rep movsd
f4e:
f5:   ; REP STOSB
    rep stosb
f5e:
f41:   ; MOVSB
    movsb
f41e:
f1:   ; ADD [m], r
    add [ebx], edx
f1e:
f19:   ; LOOP
    db 0xE2, 0
f19e:
estart:
    mov edi, CODE_BASE + eidt
    xor ecx, ecx
.i: mov eax, hot
    cmp ecx, 1
    jne .a
    mov eax, hdb
.a: cmp ecx, 14
    jne .b
    mov eax, hpf
.b: cmp ecx, 0x30
    jne .c
    mov eax, hsw
.c: cmp ecx, 2
    je .d
    cmp ecx, 0x21
    jne .e
.d: mov eax, hev
.e: mov [edi], ax
    mov word [edi + 2], 8
    mov dword [edi + 4], 0x8E00
    add edi, 8
    inc ecx
    cmp ecx, 0x31
    jb .i
    lidt [cs:eidtd]
    cld
    mov eax, [PTAB + 0x41 * 4]
    mov [E41], eax
    mov eax, [PTAB + 0x26 * 4]
    mov [E26], eax
    mov dword [TEV], 0
    mov dword [TAT], 0
    mov dword [EDP], edone
    mov dword [NOA], 0
    xor ecx, ecx
    mov eax, 0x3F000000
.f: mov [TPL + ecx*4], eax
    add eax, 0x00110100
    inc ecx
    cmp ecx, 0x1C
    jb .f
    mov dword [TPL + 0x44], 7
    mov eax, 0x24000
    mov dr0, eax
    mov eax, 0x41000
    mov dr1, eax
    mov eax, 0x21
    out 0xF4, eax
    jmp near ecases
erun:                                   ; one run: comes back at [RESUME]
    mov esi, TPL
    mov edi, 0x24000
    mov ecx, 0x14
    rep movsd
    mov edi, 0x37FE0
    mov ecx, 8
    rep movsd
    mov dword [INE], 0
    mov dword [LAT], 0
    mov dword [0x26010], 0x100
    mov dword [0x25FFC], 0x200
    mov dword [0x26000], 0x300
    mov dword [HSH], 0x12345678
    mov dword [XEV], 0
    fninit
    fld1
    mov dword [0x37FE0], 0x31000
    mov dword [0x37FE4], 8
    mov eax, [FLG]
    or eax, 0x200
    mov [0x37FE8], eax
    test byte [MOD], 2
    jz .p
    mov dword [PTAB + 0x41 * 4], 0
    mov dword [PTAB + 0x26 * 4], 0
.p: mov eax, cr3
    mov cr3, eax
    test byte [MOD], 4
    jz .r
    mov eax, 0x000D0405                 ; DR0 a write of four bytes, DR1 an instruction
    mov dr7, eax
.r: mov esp, 0x37FE0
    push dword [FLG]
    push dword 8
    push dword [EIS]
    mov eax, [DD_]
    out 0xEC, eax
    mov ebx, 0x24000
    mov esi, 0x24040
    mov edi, 0x24030
    mov ebp, 0x26010
    mov ecx, 3
    mov edx, 0x01020304
    mov eax, [KND]
    out 0xE8, al
    mov eax, [EAV]
    iretd
edone:
    pushfd
    mov dword [ss:INE], 1
    push eax
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    pop eax
    pushad
    mov eax, [E41]
    mov [PTAB + 0x41 * 4], eax
    mov eax, [E26]
    mov [PTAB + 0x26 * 4], eax
    mov eax, cr3
    mov cr3, eax
    mov ecx, 8
.a: pop eax
    HADD
    dec ecx
    jnz .a
    pop eax
    and eax, [FMK]
    HADD
    fnstsw ax
    and eax, 0x7F7F
    HADD
.s: cmp esp, 0x37FF0
    jae .t
    pop eax
    HADD
    jmp short .s
.t: xor ecx, ecx
.b: mov eax, [0x24000 + ecx*4]
    HADD
    inc ecx
    cmp ecx, 0x14
    jb .b
    mov eax, [0x26010]
    HADD
    mov eax, [0x25FFC]
    HADD
    mov eax, [0x26000]
    HADD
    mov esp, 0x37F00
    sti                                 ; what waits comes now
    mov ecx, 32
.w: dec ecx
    jnz .w
    cli
    cmp dword [XEV], 1
    jbe .x
    inc dword [NDP]
.x: jmp dword [RESUME]
ecase:                                  ; ESI, ECX: the instruction; [MOD], [EAV], [SFL], [FMK]
    mov dword [NBD], 0
    mov dword [NDP], 0
    mov dword [FBD], 0
    mov dword [LS1], 0
    mov dword [LS2], 0
    mov dword [LF1], 0
    mov dword [LF2], 0
    mov dword [LL1], 0
    mov dword [LL2], 0
    mov dword [ATC], 0
    mov edi, 0x41000
    sub edi, ecx
    lea eax, [edi - CODE_BASE]
    mov [EIS], eax
    rep movsb
    mov esi, CODE_BASE + eland
    mov ecx, elande - eland
    rep movsb
    mov eax, [MOD]
    and eax, 1
    shl eax, 8
    or eax, [SFL]
    mov [FLG], eax
    mov dword [KND], 0
    mov dword [DD_], 0
    mov dword [RESUME], .r0
    jmp near erun
.r0: mov eax, [HSH]
    mov [H0_], eax
    mov dword [KND], 1
.k: mov dword [LTN], 0
    mov dword [DD_], 60
.l: mov dword [RESUME], .r1
    jmp near erun
.r1: cmp dword [XEV], 0
    jne .h
    mov ebx, [KND]
    mov eax, [DD_]
    cmp dword [LS0 + ebx*4], 0
    jne .g
    mov [LF1 - 4 + ebx*4], eax
.g: mov [LL1 - 4 + ebx*4], eax
    inc dword [LS0 + ebx*4]
.h: mov eax, [HSH]
    cmp eax, [H0_]
    je .ok
    cmp dword [NBD], 0
    jne .n
    mov [HBD], eax
    mov eax, [KND]
    shl eax, 16
    add eax, [DD_]
    mov [FBD], eax
.n: inc dword [NBD]
.ok: cmp dword [LAT], 0
    je .o2
    inc dword [LTN]
.o2: cmp dword [LTN], 3
    jae .o3
    mov eax, [DD_]
    add eax, 1
    mov [DD_], eax
    cmp eax, 60
    jbe .l
.o3: inc dword [KND]
    mov eax, 2
    test byte [MOD], 5
    jz .o4
    dec eax
.o4: cmp [KND], eax
    jbe .k
    mov eax, [H0_]
    out DATA_PORT, eax
    mov eax, [NBD]
    out DATA_PORT, eax
    mov eax, [NDP]
    out DATA_PORT, eax
    mov eax, [LS1]                      ; runs without their INTR, their first and last clock; the same of NMI
    shl eax, 8
    add eax, [LF1]
    shl eax, 8
    add eax, [LL1]
    out DATA_PORT, eax
    mov eax, [LS2]
    shl eax, 8
    add eax, [LF2]
    shl eax, 8
    add eax, [LL2]
    out DATA_PORT, eax
    cmp dword [NBD], 0
    je .z
    mov eax, [FBD]
    out DATA_PORT, eax
    mov eax, [HBD]
    out DATA_PORT, eax
    jmp short .z
.z: cmp dword [ATC], 0
    jne .z2
    inc dword [NOA]
.z2: jmp dword [RTA]
ecases:
    mov eax, 0xCA000000 + 368
    out DATA_PORT, eax
    mov dword [MOD], 0
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f46
    mov ecx, f46e - f46
    mov dword [RTA], g46_0
    jmp near ecase
g46_0:
    mov eax, 0xCA000000 + 369
    out DATA_PORT, eax
    mov dword [MOD], 1
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f46
    mov ecx, f46e - f46
    mov dword [RTA], g46_1
    jmp near ecase
g46_1:
    mov eax, 0xCA000000 + 372
    out DATA_PORT, eax
    mov dword [MOD], 4
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f46
    mov ecx, f46e - f46
    mov dword [RTA], g46_4
    jmp near ecase
g46_4:
    mov eax, 0xCA000000 + 373
    out DATA_PORT, eax
    mov dword [MOD], 5
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f46
    mov ecx, f46e - f46
    mov dword [RTA], g46_5
    jmp near ecase
g46_5:
    mov eax, 0xCA000000 + 374
    out DATA_PORT, eax
    mov dword [MOD], 6
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f46
    mov ecx, f46e - f46
    mov dword [RTA], g46_6
    jmp near ecase
g46_6:
    mov eax, 0xCA000000 + 375
    out DATA_PORT, eax
    mov dword [MOD], 7
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f46
    mov ecx, f46e - f46
    mov dword [RTA], g46_7
    jmp near ecase
g46_7:
    mov eax, 0xCA000000 + 32
    out DATA_PORT, eax
    mov dword [MOD], 0
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f4
    mov ecx, f4e - f4
    mov dword [RTA], g4_0
    jmp near ecase
g4_0:
    mov eax, 0xCA000000 + 33
    out DATA_PORT, eax
    mov dword [MOD], 1
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f4
    mov ecx, f4e - f4
    mov dword [RTA], g4_1
    jmp near ecase
g4_1:
    mov eax, 0xCA000000 + 36
    out DATA_PORT, eax
    mov dword [MOD], 4
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f4
    mov ecx, f4e - f4
    mov dword [RTA], g4_4
    jmp near ecase
g4_4:
    mov eax, 0xCA000000 + 37
    out DATA_PORT, eax
    mov dword [MOD], 5
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f4
    mov ecx, f4e - f4
    mov dword [RTA], g4_5
    jmp near ecase
g4_5:
    mov eax, 0xCA000000 + 38
    out DATA_PORT, eax
    mov dword [MOD], 6
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f4
    mov ecx, f4e - f4
    mov dword [RTA], g4_6
    jmp near ecase
g4_6:
    mov eax, 0xCA000000 + 39
    out DATA_PORT, eax
    mov dword [MOD], 7
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f4
    mov ecx, f4e - f4
    mov dword [RTA], g4_7
    jmp near ecase
g4_7:
    mov eax, 0xCA000000 + 40
    out DATA_PORT, eax
    mov dword [MOD], 0
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f5
    mov ecx, f5e - f5
    mov dword [RTA], g5_0
    jmp near ecase
g5_0:
    mov eax, 0xCA000000 + 41
    out DATA_PORT, eax
    mov dword [MOD], 1
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f5
    mov ecx, f5e - f5
    mov dword [RTA], g5_1
    jmp near ecase
g5_1:
    mov eax, 0xCA000000 + 44
    out DATA_PORT, eax
    mov dword [MOD], 4
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f5
    mov ecx, f5e - f5
    mov dword [RTA], g5_4
    jmp near ecase
g5_4:
    mov eax, 0xCA000000 + 45
    out DATA_PORT, eax
    mov dword [MOD], 5
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f5
    mov ecx, f5e - f5
    mov dword [RTA], g5_5
    jmp near ecase
g5_5:
    mov eax, 0xCA000000 + 46
    out DATA_PORT, eax
    mov dword [MOD], 6
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f5
    mov ecx, f5e - f5
    mov dword [RTA], g5_6
    jmp near ecase
g5_6:
    mov eax, 0xCA000000 + 47
    out DATA_PORT, eax
    mov dword [MOD], 7
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f5
    mov ecx, f5e - f5
    mov dword [RTA], g5_7
    jmp near ecase
g5_7:
    mov eax, 0xCA000000 + 328
    out DATA_PORT, eax
    mov dword [MOD], 0
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f41
    mov ecx, f41e - f41
    mov dword [RTA], g41_0
    jmp near ecase
g41_0:
    mov eax, 0xCA000000 + 329
    out DATA_PORT, eax
    mov dword [MOD], 1
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f41
    mov ecx, f41e - f41
    mov dword [RTA], g41_1
    jmp near ecase
g41_1:
    mov eax, 0xCA000000 + 332
    out DATA_PORT, eax
    mov dword [MOD], 4
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f41
    mov ecx, f41e - f41
    mov dword [RTA], g41_4
    jmp near ecase
g41_4:
    mov eax, 0xCA000000 + 333
    out DATA_PORT, eax
    mov dword [MOD], 5
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f41
    mov ecx, f41e - f41
    mov dword [RTA], g41_5
    jmp near ecase
g41_5:
    mov eax, 0xCA000000 + 334
    out DATA_PORT, eax
    mov dword [MOD], 6
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f41
    mov ecx, f41e - f41
    mov dword [RTA], g41_6
    jmp near ecase
g41_6:
    mov eax, 0xCA000000 + 335
    out DATA_PORT, eax
    mov dword [MOD], 7
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f41
    mov ecx, f41e - f41
    mov dword [RTA], g41_7
    jmp near ecase
g41_7:
    mov eax, 0xCA000000 + 8
    out DATA_PORT, eax
    mov dword [MOD], 0
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f1
    mov ecx, f1e - f1
    mov dword [RTA], g1_0
    jmp near ecase
g1_0:
    mov eax, 0xCA000000 + 9
    out DATA_PORT, eax
    mov dword [MOD], 1
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f1
    mov ecx, f1e - f1
    mov dword [RTA], g1_1
    jmp near ecase
g1_1:
    mov eax, 0xCA000000 + 12
    out DATA_PORT, eax
    mov dword [MOD], 4
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f1
    mov ecx, f1e - f1
    mov dword [RTA], g1_4
    jmp near ecase
g1_4:
    mov eax, 0xCA000000 + 13
    out DATA_PORT, eax
    mov dword [MOD], 5
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f1
    mov ecx, f1e - f1
    mov dword [RTA], g1_5
    jmp near ecase
g1_5:
    mov eax, 0xCA000000 + 14
    out DATA_PORT, eax
    mov dword [MOD], 6
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f1
    mov ecx, f1e - f1
    mov dword [RTA], g1_6
    jmp near ecase
g1_6:
    mov eax, 0xCA000000 + 15
    out DATA_PORT, eax
    mov dword [MOD], 7
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f1
    mov ecx, f1e - f1
    mov dword [RTA], g1_7
    jmp near ecase
g1_7:
    mov eax, 0xCA000000 + 152
    out DATA_PORT, eax
    mov dword [MOD], 0
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f19
    mov ecx, f19e - f19
    mov dword [RTA], g19_0
    jmp near ecase
g19_0:
    mov eax, 0xCA000000 + 153
    out DATA_PORT, eax
    mov dword [MOD], 1
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f19
    mov ecx, f19e - f19
    mov dword [RTA], g19_1
    jmp near ecase
g19_1:
    mov eax, 0xCA000000 + 156
    out DATA_PORT, eax
    mov dword [MOD], 4
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f19
    mov ecx, f19e - f19
    mov dword [RTA], g19_4
    jmp near ecase
g19_4:
    mov eax, 0xCA000000 + 157
    out DATA_PORT, eax
    mov dword [MOD], 5
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f19
    mov ecx, f19e - f19
    mov dword [RTA], g19_5
    jmp near ecase
g19_5:
    mov eax, 0xCA000000 + 158
    out DATA_PORT, eax
    mov dword [MOD], 6
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f19
    mov ecx, f19e - f19
    mov dword [RTA], g19_6
    jmp near ecase
g19_6:
    mov eax, 0xCA000000 + 159
    out DATA_PORT, eax
    mov dword [MOD], 7
    mov dword [EAV], 0xF0F
    mov dword [SFL], 0x202
    mov dword [FMK], 0xED5
    mov esp, 0x38000
    mov esi, CODE_BASE + f19
    mov ecx, f19e - f19
    mov dword [RTA], g19_7
    jmp near ecase
g19_7:
    mov eax, 0xCAFFFFFF
    out DATA_PORT, eax
    ; (the bench's own counts of the events stood here: they depend on the clock)

    mov al, 1
    out STATUS_PORT, al
    hlt
