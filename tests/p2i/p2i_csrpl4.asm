; p2i_csrpl4: a return to an outer level right behind the setting of PE that is refused in front of or behind its commit, the handler on an absent
; page: which CS the frames hold (cssis). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; lv19_b (reader 19): returns to an outer level behind the setting of PE, refused before the level is committed; faults behind them
SUPER equ 1

%macro PR 1
    mov eax, %1
    out DATA_PORT, eax
%endmacro
NGDT equ 0x28000
NIDT equ 0x2A000
TSSA equ 0x2B000
TSSB equ 0x2B100
IVT  equ 0x2E000
CONT equ 0x24000                        ; where the handlers go on (offset in 08)
OUTF equ 0x24004                        ; the frame holds SS:ESP
OUTG equ 0x24005                        ; the same for the frame behind xiret
TBC  equ 0x2400C                        ; where task B goes on
ESPK equ 0x35800
    jmp strict near rm_start
%macro VV 2
xv%1:
%if %2 = 0
    push dword 0
%endif
    push dword %1
    jmp strict near xcom
%endmacro
    VV 0, 0
    VV 1, 0
    VV 3, 0
    VV 6, 0
    VV 8, 1
    VV 10, 1
    VV 11, 1
    VV 12, 1
    VV 13, 1
    VV 14, 1
    VV 33, 0
    VV 49, 0
    VV 51, 0
xcom:                                   ; vector, error code, EIP, CS, EFLAGS (ESP, SS)
    pushad
    mov ebp, esp
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov eax, [ss:ebp + 32]
    or eax, 0xFA000000
    out DATA_PORT, eax
    mov eax, [ss:ebp + 36]
    out DATA_PORT, eax
    mov eax, [ss:ebp + 40]
    out DATA_PORT, eax
    movzx eax, word [ss:ebp + 44]
    out DATA_PORT, eax
    mov eax, [ss:ebp + 48]
    and eax, 0x37700
    out DATA_PORT, eax
    cmp byte [ss:ebp + 32], 14
    jne .m
    mov eax, cr2
    out DATA_PORT, eax
.m: cmp byte [OUTF], 0
    je .n
    mov eax, [ss:ebp + 52]
    out DATA_PORT, eax
    movzx eax, word [ss:ebp + 56]
    out DATA_PORT, eax
.n: mov ax, cs                          ; the handler's own CS and level
    call lvl32
    jmp dword [CONT]
xiret:                                  ; the handler returns; the next event goes to back32
    mov dword [CONT], back32
    mov al, [OUTG]
    mov [OUTF], al
    popad
    add esp, 8
    iretd
x16: ; a 286 interrupt gate's frame (0x35)
    mov eax, [ss:esp]
    out DATA_PORT, eax
    movzx eax, word [ss:esp + 4]
    and eax, 0x7700
    out DATA_PORT, eax
    call lvl32
    jmp strict near back32
cg32:                                   ; a 386 call gate's or a far CALL's frame
    mov eax, [ss:esp]
    out DATA_PORT, eax
    movzx eax, word [ss:esp + 4]
    out DATA_PORT, eax
    call lvl32
    jmp strict near back32
cg32r:                                  ; the same, then back by RETFD
    mov eax, [ss:esp]
    out DATA_PORT, eax
    movzx eax, word [ss:esp + 4]
    out DATA_PORT, eax
    call lvl32
    retfd
cg16:                                   ; a 286 call gate's frame
    mov eax, [ss:esp]
    out DATA_PORT, eax
    call lvl32
    jmp strict near back32
j32: call lvl32                         ; a far jump's or a return's target
    movzx eax, sp
    out DATA_PORT, eax
    jmp strict near back32
lvl32:                                  ; CS, and bits: data of level 0, 1, 2, 3 readable
    xor ecx, ecx
    mov ax, 0x10
    verr ax
    jnz .1
    or cl, 1
.1: mov ax, 0xB8
    verr ax
    jnz .2
    or cl, 2
.2: mov ax, 0xC8
    verr ax
    jnz .3
    or cl, 4
.3: mov ax, 0x58
    verr ax
    jnz .4
    or cl, 8
.4: mov ax, cs
    shl eax, 16
    mov ax, cx
    out DATA_PORT, eax
    ret
taskb:                                  ; what the switch has saved of task A
    movzx eax, word [TSSA + 0x4C]
    out DATA_PORT, eax
    mov eax, [TSSA + 0x20]
    out DATA_PORT, eax
    mov eax, [TSSA + 0x24]
    and eax, 0x37700
    out DATA_PORT, eax
    mov eax, [TSSA + 0x38]
    out DATA_PORT, eax
    mov ax, [TSSA + 0x50]
    shl eax, 16
    mov ax, [TSSA + 0x48]
    out DATA_PORT, eax
    movzx eax, word [TSSB]
    out DATA_PORT, eax
    call lvl32
    jmp dword [TBC]
tbret:                                  ; back to task A (NT): its data segments are emptied, its stack is as the case wants it
    mov dword [TSSA + 0x48], 0
    mov dword [TSSA + 0x54], 0
    mov dword [TSSA + 0x58], 0
    mov dword [TSSA + 0x5C], 0
    mov eax, [0x24030]
    mov [TSSA + 0x50], eax
    mov eax, [0x24034]
    mov [TSSA + 0x38], eax
    mov dword [CONT], back32
    mov dword [TBC], back32
    iretd
back32:                                 ; level 0, CS = 08: everything as before, then real mode at 1000:[24008]
    cli
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x36000
    push dword 0x3002
    popfd
    clts
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short $ + 2
    mov dword [CONT], back32
    mov dword [TBC], back32
    mov byte [OUTF], 0
    mov byte [NGDT + 0x75], 0x89
    mov byte [NGDT + 0x7D], 0x89
    mov dword [TSSA], 0
    mov dword [NIDT + 14 * 8], 0x00080000 + xv14
    mov dword [NIDT + 14 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 13 * 8], 0x00080000 + xv13
    mov dword [NIDT + 13 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 0 * 8], 0x00080000 + xv0
    mov dword [NIDT + 0 * 8 + 4], 0x0000EE00
    mov dword [NGDT + 0x78], (TSSB & 0xFFFF) << 16 | 0x67
    mov dword [NGDT + 0x7C], 0x8902
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    lldt ax
    mov cr2, eax
    mov edi, TSSB
    mov ecx, 26
    xor eax, eax
    cld
    rep stosd
    mov dword [TSSB + 0x20], taskb
    mov dword [TSSB + 0x24], 0x3002
    mov dword [TSSB + 0x38], 0x34800
    mov dword [TSSB + 0x48], 0x10
    mov dword [TSSB + 0x4C], 0x08
    mov dword [TSSB + 0x50], 0x10
    mov dword [TSSB + 0x54], 0x10
    mov dword [TSSB + 0x58], 0x10
    mov dword [TSSB + 0x5C], 0x10
    mov dword [TSSB + 0x64], 0x00680000
    mov ax, 0x70
    ltr ax
    mov ax, 0x40
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, 0x7E00
    jmp 0x28:b16
BITS 16
b16:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:brm
brm:
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    mov ax, 0x2400
    mov es, ax
    jmp word [es:8]
lvl16:
    xor ecx, ecx
    mov ax, 0x10
    verr ax
    jnz .1
    or cl, 1
.1: mov ax, 0xB8
    verr ax
    jnz .2
    or cl, 2
.2: mov ax, 0xC8
    verr ax
    jnz .3
    or cl, 4
.3: mov ax, 0x58
    verr ax
    jnz .4
    or cl, 8
.4: mov ax, cs
    shl eax, 16
    mov ax, cx
    out DATA_PORT, eax
    ret
rm_int:                                 ; real mode: the frame of an INT
    push bp
    mov bp, sp
    mov eax, [bp + 2]
    out DATA_PORT, eax                  ; CS : IP
    pop bp
    iret
rm_far:                                 ; real mode: the frame of a far CALL
    push bp
    mov bp, sp
    mov eax, [bp + 2]
    out DATA_PORT, eax
    pop bp
    retf
rmcs:                                   ; real mode: CS as it is read, pushed by INT and by a far CALL, and behind their returns; ES = 2400
    mov ax, cs
    movzx eax, ax
    out DATA_PORT, eax
    push cs
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    o32 lidt [es:0x10]
    int 0x40
    mov ax, cs
    movzx eax, ax
    out DATA_PORT, eax
    call 0x1000:rm_far
    mov ax, cs
    movzx eax, ax
    out DATA_PORT, eax
    o32 lidt [es:0x18]
    ret
BITS 32
BITS 16
c1:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000001
    mov word [es:8], c2
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401

    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK

    push dword 0xD3
    push dword u32
    jmp 0x1001:(c1x - 16)
c1x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    retfd
c2:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000002
    mov word [es:8], c3
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401

    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK
    push dword 0x3002
    push dword 0xD3
    push dword u32
    jmp 0x1002:(c2x - 32)
c2x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    iretd
c3:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000003
    mov word [es:8], c4
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401

    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK

    push dword 0x5B
    push dword u32
    jmp 0x1001:(c3x - 16)
c3x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    retfd
c4:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000004
    mov word [es:8], c5
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401

    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK
    push dword 0x3002
    push dword 0xDB
    push dword u32
    jmp 0x1003:(c4x - 48)
c4x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    iretd
c5:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000005
    mov word [es:8], c6
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401

    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK

    push dword 0x6B
    push dword u32
    jmp 0x1001:(c5x - 16)
c5x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    retfd
c6:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000006
    mov word [es:8], c7
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401

    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK

    push dword 0x2003
    push dword u32
    jmp 0x1001:(c6x - 16)
c6x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    retfd
c7:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000007
    mov word [es:8], c8
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401

    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0xA3
    push dword ESPK

    push dword 0x53
    push dword u32
    jmp 0x1001:(c7x - 16)
c7x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    retfd
c8:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000008
    mov word [es:8], c9
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401

    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK

    push dword 0xD3
    push dword u32
    jmp 0x1000:(c8x - 0)
c8x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    retfd
c9:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000009
    mov word [es:8], c10
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401
    mov dword [es:0x6068], 0x0008D000       ; #GP and #NP at an absent page: the handler itself faults on its first fetch
    mov dword [es:0x606C], 0x0000EE00
    mov dword [es:0x6058], 0x0008D000
    mov dword [es:0x605C], 0x0000EE00
    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK

    push dword 0xD3
    push dword u32
    jmp 0x1001:(c9x - 16)
c9x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    retfd
c10:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00000A
    mov word [es:8], c11
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401
    mov dword [es:0x6068], 0x0008D000       ; #GP and #NP at an absent page: the handler itself faults on its first fetch
    mov dword [es:0x606C], 0x0000EE00
    mov dword [es:0x6058], 0x0008D000
    mov dword [es:0x605C], 0x0000EE00
    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK

    push dword 0x5B
    push dword u32
    jmp 0x1001:(c10x - 16)
c10x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    retfd
c11:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00000B
    mov word [es:8], c12
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401
    mov dword [es:0x6068], 0x0008D000       ; #GP and #NP at an absent page: the handler itself faults on its first fetch
    mov dword [es:0x606C], 0x0000EE00
    mov dword [es:0x6058], 0x0008D000
    mov dword [es:0x605C], 0x0000EE00
    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x10
    push dword ESPK

    push dword 0x53
    push dword u32
    jmp 0x1001:(c11x - 16)
c11x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    retfd
c12:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00000C
    mov word [es:8], c13
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401
    mov dword [es:0x6068], 0x0008D000       ; #GP and #NP at an absent page: the handler itself faults on its first fetch
    mov dword [es:0x606C], 0x0000EE00
    mov dword [es:0x6058], 0x0008D000
    mov dword [es:0x605C], 0x0000EE00
    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK
    push dword 0x3002
    push dword 0xD3
    push dword u32
    jmp 0x1001:(c12x - 16)
c12x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    iretd
c13:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00000D
    mov word [es:8], c14
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 1
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401

    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK

    push dword 0x53
    push dword 0xFFFFF000
    jmp 0x1001:(c13x - 16)
c13x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    retfd
c14:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00000E
    mov word [es:8], cend
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 1
    mov dword [es:12], back32
    mov dword [es:0x40D0], 0x0000FFFF       ; D0: code 3, not present
    mov dword [es:0x40D4], 0x00CF7B01
    mov dword [es:0x40D8], 0x0000FFFF       ; D8: a 286 call gate's type, not a segment
    mov dword [es:0x40DC], 0x0000E401

    mov ax, 0x7000
    mov ss, ax
    mov esp, 0xD800
    push dword 0x5B
    push dword ESPK

    push dword 0x53
    push dword 0xD000
    jmp 0x1001:(c14x - 16)
c14x:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    retfd
cend:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:rm_end

    times 0xE000 - ($ - $$) db 0x90
; the page that the outer levels may use
BITS 32
u32:                                    ; levels 1 to 3, 32 bits
    call u32l
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, fs
    out DATA_PORT, eax
    int 0x31
    ud2
u32l:
    xor ecx, ecx
    mov ax, 0x10
    verr ax
    jnz .1
    or cl, 1
.1: mov ax, 0xB8
    verr ax
    jnz .2
    or cl, 2
.2: mov ax, 0xC8
    verr ax
    jnz .3
    or cl, 4
.3: mov ax, 0x58
    verr ax
    jnz .4
    or cl, 8
.4: mov ax, cs
    shl eax, 16
    mov ax, cx
    out DATA_PORT, eax
    ret
BITS 16
v86:                                    ; virtual-8086 mode at any CS
    mov ax, cs
    shl eax, 16
    push cs
    pop ax
    out DATA_PORT, eax
    int 0x31
    ud2
    times 0xF000 - ($ - $$) db 0x90
BITS 32
rm_start:
    mov esi, CODE_BASE + gdt            ; the skeleton's entries (08, 10 ...), ours behind them
    mov edi, NGDT
    mov ecx, 20
    cld
    rep movsd
    xor eax, eax
    mov ecx, 1024 + 4 - 20
    rep stosd
%macro GD 4                             ; selector, base, limit, access and flags (bits 8-15, 20-23 of the high dword)
    mov dword [NGDT + %1], ((%3) & 0xFFFF) | (((%2) & 0xFFFF) << 16)
    mov dword [NGDT + %1 + 4], ((%2) & 0xFF000000) | (((%2) >> 16) & 0xFF) | ((%3) & 0xF0000) | (%4)
%endmacro
    GD 0x28, 0x10000, 0xFFFF, 0x9B00            ; code 0, 16 bits
    GD 0x40, 0, 0xFFFF, 0x9300                  ; data 0, 64 KB
    GD 0x50, 0x10000, 0xFFFFF, 0xC0FB00         ; code 3
    GD 0x58, 0, 0xFFFFF, 0xC0F300               ; data 3
    GD 0x60, 0x10000, 0xFFFFF, 0xC09F00         ; code 0, conforming
    GD 0x68, 0x10000, 0xFFFFF, 0xC01B00         ; code 0, not present
    GD 0x70, TSSA, 0x88, 0x8900
    GD 0x78, TSSB, 0x67, 0x8900
    mov dword [NGDT + 0x88], 0x00080000 + cg32  ; call gate, 386
    mov dword [NGDT + 0x8C], 0x0000EC00
    mov dword [NGDT + 0x90], 0x00080000 + cg16  ; call gate, 286
    mov dword [NGDT + 0x94], 0x0000E400
    GD 0xA0, 0, 0xFFFFF, 0xC07300               ; data 3, not present
    GD 0xA8, 0, 0xFFFFF, 0xC0F100               ; data 3, read only
    GD 0xB0, 0x10000, 0xFFFFF, 0xC0BB00         ; code 1
    GD 0xB8, 0, 0xFFFFF, 0xC0B300               ; data 1
    GD 0xC0, 0x10000, 0xFFFFF, 0xC0DB00         ; code 2
    GD 0xC8, 0, 0xFFFFF, 0xC0D300               ; data 2
    mov edi, NIDT
    mov ecx, 0x80
    xor eax, eax
    rep stosd
%macro GT 1
    mov dword [NIDT + %1 * 8], 0x00080000 + xv%1
    mov dword [NIDT + %1 * 8 + 4], 0x0000EE00
%endmacro
    GT 0
    GT 1
    GT 3
    GT 6
    GT 8
    GT 10
    GT 11
    GT 12
    GT 13
    GT 14
    GT 33
    GT 49
    GT 51
    mov byte [NIDT + 51 * 8 + 5], 0xEF          ; 33h a trap gate
    mov dword [NIDT + 7 * 8], 0x00780000        ; #NM a task gate, and INT 32h
    mov dword [NIDT + 7 * 8 + 4], 0x0000E500
    mov dword [NIDT + 50 * 8], 0x00780000
    mov dword [NIDT + 50 * 8 + 4], 0x0000E500
    mov dword [NIDT + 52 * 8], 0x00680000       ; 34h a target that is not present
    mov dword [NIDT + 52 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 53 * 8], 0x00080000 + x16 ; 35h a 286 interrupt gate
    mov dword [NIDT + 53 * 8 + 4], 0x0000E600
    mov dword [NIDT + 54 * 8], 0x00600000 + xv49; 36h a conforming target
    mov dword [NIDT + 54 * 8 + 4], 0x0000EE00
    mov dword [NIDT + 55 * 8], 0x00080000 + xv49; 37h a gate that is not present
    mov dword [NIDT + 55 * 8 + 4], 0x00006E00
    mov edi, TSSA
    mov ecx, 34
    rep stosd
    mov byte [TSSA + 0x88], 0xFF
    mov dword [TSSA + 0x04], 0x36000
    mov dword [TSSA + 0x08], 0x10
    mov dword [TSSA + 0x0C], 0x35400
    mov dword [TSSA + 0x10], 0xB9
    mov dword [TSSA + 0x14], 0x35200
    mov dword [TSSA + 0x18], 0xCA
    mov dword [TSSA + 0x64], 0x00680000
    mov edi, IVT
    mov ecx, 0x100
    mov eax, 0x10000000 + (rm_int - $$)
    rep stosd
    mov edi, 0x24000
    mov ecx, 0x40
    xor eax, eax
    rep stosd
    mov word [0x24010], 0x3FF
    mov dword [0x24012], IVT
    mov word [0x24018], 0x1FF
    mov dword [0x2401A], NIDT
    mov word [0x24020], 0x100F
    mov dword [0x24022], NGDT
%if SUPER                               ; the system's pages for level 0 only; absent: 7E000, 7F000 (data) and 1D000 (code)
    mov ecx, 128
    mov edi, PTAB
.p: and dword [edi], ~4
    add edi, 4
    dec ecx
    jnz .p
    or dword [PTAB + 0x1E * 4], 4
    or dword [PTAB + 0x35 * 4], 4
    or dword [PTAB + 0x07 * 4], 4
    and dword [PTAB + 0x7F * 4], ~1
    and dword [PTAB + 0x7E * 4], ~1
    and dword [PTAB + 0x1D * 4], ~1
    mov eax, cr3
    mov cr3, eax
%endif
    lgdt [0x24020]
    lidt [0x24018]
    mov dword [0x24008], c1
    jmp 0x08:back32
rm_end:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x30000

    mov al, 1
    out STATUS_PORT, al
    hlt
