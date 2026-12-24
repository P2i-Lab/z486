; p2i_csrpl2: a real mode CS that is no multiple of 4 in protected mode without a far jump: every kind of refused return, call, jump, interrupt and
; task switch from there, and what the fault's frame shows (csrpl, cssis). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; lv16_e0 (part R of the ways between the modes): written by pm47/ms/R/gen.py; the cases in pm47/ms/R/lv16_e0.txt
SUPER equ 0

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
    jmp 0x1000:(c1x - 0)
c1x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    jmp 0x1000:c2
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
    jmp 0x1000:(c2x - 0)
c2x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    jmp 0x1000:c3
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
    jmp 0x1000:(c3x - 0)
c3x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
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
    mov dword [es:0], c4h
    jmp 0x1000:(c4x - 0)
c4x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
BITS 32
c4h:
    mov esp, 0x7E00
    jmp 0x28:c4b
BITS 16
c4b:
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, cs
    movzx eax, ax
    out DATA_PORT, eax
    push cs
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    jmp 0x1000:c5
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
    mov dword [es:0], c5h
    jmp 0x1000:(c5x - 0)
c5x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    ud2
BITS 32
c5h:
    mov esp, 0x7E00
    mov dword [CONT], back32
    mov dword [0x24028], 1
    jmp 0x28:c5b
BITS 16
c5b:
    mov ax, 0x40
    mov es, ax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, 0x2400
    mov es, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call lvl16
    ud2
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
    jmp 0x1000:(c6x - 0)
c6x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:c6h
BITS 32
c6h:
    call lvl32
    jmp 0x28:c6b
BITS 16
c6b:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:(c6y - 0)
c6y:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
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
    jmp 0x1000:(c7x - 0)
c7x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    ud2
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
    jmp 0x1000:(c8x - 0)
c8x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    xor cx, cx
    div cx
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
    jmp 0x1000:(c9x - 0)
c9x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0x2000
    mov fs, bx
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
    jmp 0x1000:(c10x - 0)
c10x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xA0
    mov gs, bx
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
    jmp 0x1000:(c11x - 0)
c11x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xA0
    mov ss, bx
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
    jmp 0x1000:(c12x - 0)
c12x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xFFFF
    mov ax, [es:bx]
c13:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00000D
    mov word [es:8], c14
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c13x - 0)
c13x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x37
c14:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00000E
    mov word [es:8], c15
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c14x - 0)
c14x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x50
c15:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00000F
    mov word [es:8], c16
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c15x - 0)
c15x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x34
c16:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000010
    mov word [es:8], c17
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c16x - 0)
c16x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
c17:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000011
    mov word [es:8], c18
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c17x - 0)
c17x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x33
c18:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000012
    mov word [es:8], c19
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c18x - 0)
c18x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x35
c19:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000013
    mov word [es:8], c20
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c19x - 0)
c19x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x36
c20:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000014
    mov word [es:8], c21
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c20x - 0)
c20x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int3
c21:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000015
    mov word [es:8], c22
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c21x - 0)
c21x:
    mov eax, cr0
    or eax, 1
    mov edx, eax
    pushf
    pop ax
    or ah, 1
    push ax
    popf
    mov cr0, edx
    nop
    nop
c22:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000016
    mov word [es:8], c23
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c22x - 0)
c22x:
    mov al, 0x21
    out 0xF4, al
    mov ax, 1
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    mov cx, 60
    loop $
    mov eax, cr0
    or al, 1
    mov cr0, eax
    sti
    nop
    nop
    nop
    nop
c23:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000017
    mov word [es:8], c24
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c23x - 0)
c23x:
    mov al, 0x21
    out 0xF4, al
    mov ax, 1
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    mov cx, 60
    loop $
    mov eax, cr0
    or eax, 1
    sti
    mov cr0, eax
    nop
    nop
c24:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000018
    mov word [es:8], c25
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c24x - 0)
c24x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:j32
c25:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000019
    mov word [es:8], c26
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c25x - 0)
c25x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x28:c25b
c25b:
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, cs
    movzx eax, ax
    out DATA_PORT, eax
    jmp 0x1000:c26
c26:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00001A
    mov word [es:8], c27
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40], j32
    mov word [es:0x44], 0x8
    jmp 0x1000:(c26x - 0)
c26x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword far [es:0x40]
c27:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00001B
    mov word [es:8], c28
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x40], c27b
    mov word [es:0x42], 0x28
    jmp 0x1000:(c27x - 0)
c27x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp far [es:0x40]
c27b:
    call lvl16
    jmp dword 0x08:back32
c28:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00001C
    mov word [es:8], c29
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c28x - 0)
c28x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x60:j32
c29:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00001D
    mov word [es:8], c30
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c29x - 0)
c29x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x63:j32
c30:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00001E
    mov word [es:8], c31
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c30x - 0)
c30x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x0B:j32
c31:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00001F
    mov word [es:8], c32
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c31x - 0)
c31x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x68:j32
c32:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000020
    mov word [es:8], c33
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c32x - 0)
c32x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x53:u32
c33:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000021
    mov word [es:8], c34
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x4088], j32
    jmp 0x1000:(c33x - 0)
c33x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x88:0
c34:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000022
    mov word [es:8], c35
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c34x - 0)
c34x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x08:cg32
c35:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000023
    mov word [es:8], c36
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c35x - 0)
c35x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x08:cg16
c36:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000024
    mov word [es:8], c37
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40], cg32
    mov word [es:0x44], 0x8
    jmp 0x1000:(c36x - 0)
c36x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword far [es:0x40]
c37:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000025
    mov word [es:8], c38
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x40], cg16
    mov word [es:0x42], 0x8
    jmp 0x1000:(c37x - 0)
c37x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call far [es:0x40]
c38:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000026
    mov word [es:8], c39
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c38x - 0)
c38x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x63:cg32
c39:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000027
    mov word [es:8], c40
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x4088], cg32
    jmp 0x1000:(c39x - 0)
c39x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x88:0
c40:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000028
    mov word [es:8], c41
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c40x - 0)
c40x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x90:0
c41:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000029
    mov word [es:8], c42
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c41x - 0)
c41x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x68:cg32
c42:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00002A
    mov word [es:8], c43
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0000FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    jmp 0x1000:(c42x - 0)
c42x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x08:cg32r
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c43:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00002B
    mov word [es:8], c44
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0000FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov word [es:0x4088], cg32r
    jmp 0x1000:(c43x - 0)
c43x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x88:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c44:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00002C
    mov word [es:8], c45
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0000FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], xiret
    jmp 0x1000:(c44x - 0)
c44x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c45:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00002D
    mov word [es:8], c46
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0000FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], c45h
    jmp 0x1000:(c45x - 0)
c45x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    ud2
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
BITS 32
c45h:
    add dword [ss:ebp + 40], 2
    jmp strict near xiret
BITS 16
c46:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00002E
    mov word [es:8], c47
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c46x - 0)
c46x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 8
    push dword j32
    retfd
c47:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00002F
    mov word [es:8], c48
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c47x - 0)
c47x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 8
    push dword j32
    retfd 8
c48:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000030
    mov word [es:8], c49
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c48x - 0)
c48x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x28
    push word c48b
    retf
c48b:
    call lvl16
    jmp dword 0x08:back32
c49:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000031
    mov word [es:8], c50
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1000:(c49x - 0)
c49x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c50:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000032
    mov word [es:8], c51
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1000:(c50x - 0)
c50x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c51:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000033
    mov word [es:8], c52
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1000:(c51x - 0)
c51x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    push dword 0xB1
    push dword u32
    retfd
c52:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000034
    mov word [es:8], c53
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1000:(c52x - 0)
c52x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    push dword 0x3002
    push dword 0xB1
    push dword u32
    iretd
c53:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000035
    mov word [es:8], c54
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1000:(c53x - 0)
c53x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    push dword 0xC2
    push dword u32
    retfd
c54:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000036
    mov word [es:8], c55
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1000:(c54x - 0)
c54x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    push dword 0x3002
    push dword 0xC2
    push dword u32
    iretd
c55:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000037
    mov word [es:8], c56
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c55x - 0)
c55x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xA3
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c56:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000038
    mov word [es:8], c57
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c56x - 0)
c56x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xA3
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c57:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000039
    mov word [es:8], c58
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c57x - 0)
c57x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c58:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00003A
    mov word [es:8], c59
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c58x - 0)
c58x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c59:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00003B
    mov word [es:8], c60
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c59x - 0)
c59x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x13
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c60:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00003C
    mov word [es:8], c61
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c60x - 0)
c60x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x13
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c61:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00003D
    mov word [es:8], c62
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c61x - 0)
c61x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x10
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c62:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00003E
    mov word [es:8], c63
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c62x - 0)
c62x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x10
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c63:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00003F
    mov word [es:8], c64
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c63x - 0)
c63x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xAB
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c64:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000040
    mov word [es:8], c65
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c64x - 0)
c64x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xAB
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c65:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000041
    mov word [es:8], c66
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c65x - 0)
c65x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x2003
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c66:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000042
    mov word [es:8], c67
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c66x - 0)
c66x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x2003
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c67:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000043
    mov word [es:8], c68
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c67x - 0)
c67x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x0B
    push dword u32
    retfd
c68:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000044
    mov word [es:8], c69
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c68x - 0)
c68x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x6B
    push dword u32
    retfd
c69:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000045
    mov word [es:8], c70
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c69x - 0)
c69x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3002
    push dword 8
    push dword j32
    iretd
c70:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000046
    mov word [es:8], c71
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c70x - 0)
c70x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x3002
    push word 0x28
    push word c70b
    iret
c70b:
    call lvl16
    jmp dword 0x08:back32
c71:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000047
    mov word [es:8], c72
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1000:(c71x - 0)
c71x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1000
    push dword v86 - 0
    iretd
c72:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000048
    mov word [es:8], c73
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1000:(c72x - 0)
c72x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1001
    push dword v86 - 16
    iretd
c73:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000049
    mov word [es:8], c74
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1000:(c73x - 0)
c73x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1002
    push dword v86 - 32
    iretd
c74:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00004A
    mov word [es:8], c75
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1000:(c74x - 0)
c74x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1003
    push dword v86 - 48
    iretd
c75:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00004B
    mov word [es:8], c76
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c75x - 0)
c75x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x78:0
c76:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00004C
    mov word [es:8], c77
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c76x - 0)
c76x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x78:0
c77:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00004D
    mov word [es:8], c78
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1000:(c77x - 0)
c77x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x32
c78:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00004E
    mov word [es:8], c79
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x28], 9
    mov eax, cr0
    or al, 8
    mov cr0, eax
    jmp 0x1000:(c78x - 0)
c78x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    fnop
c79:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00004F
    mov word [es:8], c80
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:0x407D], 0x8B
    mov word [es:0x7000], 0x78
    jmp 0x1000:(c79x - 0)
c79x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    pushf
    pop ax
    or ah, 0x40
    push ax
    popf
    iret
c80:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000050
    mov word [es:8], c81
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0000FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov dword [es:12], tbret
    mov dword [es:0x30], 0x10
    mov dword [es:0x34], ESPK
    jmp 0x1000:(c80x - 0)
c80x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x78:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c81:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000051
    mov word [es:8], c82
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0000FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov dword [es:12], tbret
    mov dword [es:0x30], 0x10
    mov dword [es:0x34], ESPK
    jmp 0x1000:(c81x - 0)
c81x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x32
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c82:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000052
    mov word [es:8], c83
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c82x - 16)
c82x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    jmp 0x1000:c83
c83:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000053
    mov word [es:8], c84
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c83x - 16)
c83x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    jmp 0x1000:c84
c84:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000054
    mov word [es:8], c85
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c84x - 16)
c84x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
c85:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000055
    mov word [es:8], c86
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0], c85h
    jmp 0x1001:(c85x - 16)
c85x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
BITS 32
c85h:
    mov esp, 0x7E00
    jmp 0x28:c85b
BITS 16
c85b:
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, cs
    movzx eax, ax
    out DATA_PORT, eax
    push cs
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    jmp 0x1000:c86
c86:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000056
    mov word [es:8], c87
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0], c86h
    jmp 0x1001:(c86x - 16)
c86x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    ud2
BITS 32
c86h:
    mov esp, 0x7E00
    mov dword [CONT], back32
    mov dword [0x24028], 1
    jmp 0x28:c86b
BITS 16
c86b:
    mov ax, 0x40
    mov es, ax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, 0x2400
    mov es, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call lvl16
    ud2
c87:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000057
    mov word [es:8], c88
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c87x - 16)
c87x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:c87h
BITS 32
c87h:
    call lvl32
    jmp 0x28:c87b
BITS 16
c87b:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1001:(c87y - 16)
c87y:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
c88:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000058
    mov word [es:8], c89
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c88x - 16)
c88x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    ud2
c89:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000059
    mov word [es:8], c90
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c89x - 16)
c89x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    xor cx, cx
    div cx
c90:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00005A
    mov word [es:8], c91
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c90x - 16)
c90x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0x2000
    mov fs, bx
c91:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00005B
    mov word [es:8], c92
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c91x - 16)
c91x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xA0
    mov gs, bx
c92:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00005C
    mov word [es:8], c93
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c92x - 16)
c92x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xA0
    mov ss, bx
c93:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00005D
    mov word [es:8], c94
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c93x - 16)
c93x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xFFFF
    mov ax, [es:bx]
c94:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00005E
    mov word [es:8], c95
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c94x - 16)
c94x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x37
c95:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00005F
    mov word [es:8], c96
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c95x - 16)
c95x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x50
c96:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000060
    mov word [es:8], c97
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c96x - 16)
c96x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x34
c97:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000061
    mov word [es:8], c98
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c97x - 16)
c97x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
c98:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000062
    mov word [es:8], c99
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c98x - 16)
c98x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x33
c99:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000063
    mov word [es:8], c100
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c99x - 16)
c99x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x35
c100:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000064
    mov word [es:8], c101
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c100x - 16)
c100x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x36
c101:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000065
    mov word [es:8], c102
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c101x - 16)
c101x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int3
c102:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000066
    mov word [es:8], c103
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c102x - 16)
c102x:
    mov eax, cr0
    or eax, 1
    mov edx, eax
    pushf
    pop ax
    or ah, 1
    push ax
    popf
    mov cr0, edx
    nop
    nop
c103:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000067
    mov word [es:8], c104
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c103x - 16)
c103x:
    mov al, 0x21
    out 0xF4, al
    mov ax, 1
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    mov cx, 60
    loop $
    mov eax, cr0
    or al, 1
    mov cr0, eax
    sti
    nop
    nop
    nop
    nop
c104:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000068
    mov word [es:8], c105
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c104x - 16)
c104x:
    mov al, 0x21
    out 0xF4, al
    mov ax, 1
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    mov cx, 60
    loop $
    mov eax, cr0
    or eax, 1
    sti
    mov cr0, eax
    nop
    nop
c105:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000069
    mov word [es:8], c106
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c105x - 16)
c105x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:j32
c106:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00006A
    mov word [es:8], c107
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c106x - 16)
c106x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x28:c106b
c106b:
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, cs
    movzx eax, ax
    out DATA_PORT, eax
    jmp 0x1000:c107
c107:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00006B
    mov word [es:8], c108
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40], j32
    mov word [es:0x44], 0x8
    jmp 0x1001:(c107x - 16)
c107x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword far [es:0x40]
c108:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00006C
    mov word [es:8], c109
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x40], c108b
    mov word [es:0x42], 0x28
    jmp 0x1001:(c108x - 16)
c108x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp far [es:0x40]
c108b:
    call lvl16
    jmp dword 0x08:back32
c109:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00006D
    mov word [es:8], c110
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c109x - 16)
c109x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x60:j32
c110:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00006E
    mov word [es:8], c111
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c110x - 16)
c110x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x63:j32
c111:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00006F
    mov word [es:8], c112
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c111x - 16)
c111x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x0B:j32
c112:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000070
    mov word [es:8], c113
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c112x - 16)
c112x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x68:j32
c113:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000071
    mov word [es:8], c114
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c113x - 16)
c113x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x53:u32
c114:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000072
    mov word [es:8], c115
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x4088], j32
    jmp 0x1001:(c114x - 16)
c114x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x88:0
c115:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000073
    mov word [es:8], c116
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c115x - 16)
c115x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x08:cg32
c116:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000074
    mov word [es:8], c117
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c116x - 16)
c116x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x08:cg16
c117:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000075
    mov word [es:8], c118
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40], cg32
    mov word [es:0x44], 0x8
    jmp 0x1001:(c117x - 16)
c117x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword far [es:0x40]
c118:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000076
    mov word [es:8], c119
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x40], cg16
    mov word [es:0x42], 0x8
    jmp 0x1001:(c118x - 16)
c118x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call far [es:0x40]
c119:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000077
    mov word [es:8], c120
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c119x - 16)
c119x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x63:cg32
c120:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000078
    mov word [es:8], c121
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x4088], cg32
    jmp 0x1001:(c120x - 16)
c120x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x88:0
c121:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000079
    mov word [es:8], c122
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c121x - 16)
c121x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x90:0
c122:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00007A
    mov word [es:8], c123
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c122x - 16)
c122x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x68:cg32
c123:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00007B
    mov word [es:8], c124
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov byte [es:4], 1
    jmp 0x1001:(c123x - 16)
c123x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    call dword 0x08:cg32r
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c124:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00007C
    mov word [es:8], c125
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov word [es:0x4088], cg32r
    mov byte [es:4], 1
    jmp 0x1001:(c124x - 16)
c124x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    call dword 0x88:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c125:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00007D
    mov word [es:8], c126
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov dword [es:0], xiret
    jmp 0x1001:(c125x - 16)
c125x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    int 0x31
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c126:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00007E
    mov word [es:8], c127
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov dword [es:0], c126h
    jmp 0x1001:(c126x - 16)
c126x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    ud2
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
BITS 32
c126h:
    add dword [ss:ebp + 40], 2
    jmp strict near xiret
BITS 16
c127:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00007F
    mov word [es:8], c128
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    jmp 0x1001:(c127x - 16)
c127x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    call dword 0x08:cg32r
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c128:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000080
    mov word [es:8], c129
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov word [es:0x4088], cg32r
    jmp 0x1001:(c128x - 16)
c128x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    call dword 0x88:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c129:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000081
    mov word [es:8], c130
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], xiret
    jmp 0x1001:(c129x - 16)
c129x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    int 0x31
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c130:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000082
    mov word [es:8], c131
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], c130h
    jmp 0x1001:(c130x - 16)
c130x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    ud2
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
BITS 32
c130h:
    add dword [ss:ebp + 40], 2
    jmp strict near xiret
BITS 16
c131:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000083
    mov word [es:8], c132
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x0000DB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    jmp 0x1001:(c131x - 16)
c131x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    call dword 0x08:cg32r
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c132:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000084
    mov word [es:8], c133
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x0000DB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov word [es:0x4088], cg32r
    jmp 0x1001:(c132x - 16)
c132x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    call dword 0x88:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c133:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000085
    mov word [es:8], c134
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x0000DB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], xiret
    jmp 0x1001:(c133x - 16)
c133x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    int 0x31
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c134:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000086
    mov word [es:8], c135
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x0000DB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], c134h
    jmp 0x1001:(c134x - 16)
c134x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    ud2
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
BITS 32
c134h:
    add dword [ss:ebp + 40], 2
    jmp strict near xiret
BITS 16
c135:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000087
    mov word [es:8], c136
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c135x - 16)
c135x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 8
    push dword j32
    retfd
c136:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000088
    mov word [es:8], c137
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c136x - 16)
c136x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 8
    push dword j32
    retfd 8
c137:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000089
    mov word [es:8], c138
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c137x - 16)
c137x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x28
    push word c137b
    retf
c137b:
    call lvl16
    jmp dword 0x08:back32
c138:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00008A
    mov word [es:8], c139
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1001:(c138x - 16)
c138x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c139:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00008B
    mov word [es:8], c140
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1001:(c139x - 16)
c139x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c140:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00008C
    mov word [es:8], c141
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1001:(c140x - 16)
c140x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    push dword 0xB1
    push dword u32
    retfd
c141:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00008D
    mov word [es:8], c142
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1001:(c141x - 16)
c141x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    push dword 0x3002
    push dword 0xB1
    push dword u32
    iretd
c142:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00008E
    mov word [es:8], c143
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1001:(c142x - 16)
c142x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    push dword 0xC2
    push dword u32
    retfd
c143:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00008F
    mov word [es:8], c144
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1001:(c143x - 16)
c143x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    push dword 0x3002
    push dword 0xC2
    push dword u32
    iretd
c144:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000090
    mov word [es:8], c145
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c144x - 16)
c144x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xA3
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c145:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000091
    mov word [es:8], c146
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c145x - 16)
c145x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xA3
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c146:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000092
    mov word [es:8], c147
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c146x - 16)
c146x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c147:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000093
    mov word [es:8], c148
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c147x - 16)
c147x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c148:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000094
    mov word [es:8], c149
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c148x - 16)
c148x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x13
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c149:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000095
    mov word [es:8], c150
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c149x - 16)
c149x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x13
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c150:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000096
    mov word [es:8], c151
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c150x - 16)
c150x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x10
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c151:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000097
    mov word [es:8], c152
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c151x - 16)
c151x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x10
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c152:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000098
    mov word [es:8], c153
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c152x - 16)
c152x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xAB
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c153:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000099
    mov word [es:8], c154
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c153x - 16)
c153x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xAB
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c154:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00009A
    mov word [es:8], c155
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c154x - 16)
c154x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x2003
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c155:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00009B
    mov word [es:8], c156
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c155x - 16)
c155x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x2003
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c156:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00009C
    mov word [es:8], c157
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c156x - 16)
c156x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x0B
    push dword u32
    retfd
c157:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00009D
    mov word [es:8], c158
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c157x - 16)
c157x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x6B
    push dword u32
    retfd
c158:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00009E
    mov word [es:8], c159
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c158x - 16)
c158x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3002
    push dword 8
    push dword j32
    iretd
c159:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00009F
    mov word [es:8], c160
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c159x - 16)
c159x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x3002
    push word 0x28
    push word c159b
    iret
c159b:
    call lvl16
    jmp dword 0x08:back32
c160:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000A0
    mov word [es:8], c161
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1001:(c160x - 16)
c160x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1000
    push dword v86 - 0
    iretd
c161:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000A1
    mov word [es:8], c162
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1001:(c161x - 16)
c161x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1001
    push dword v86 - 16
    iretd
c162:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000A2
    mov word [es:8], c163
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1001:(c162x - 16)
c162x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1002
    push dword v86 - 32
    iretd
c163:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000A3
    mov word [es:8], c164
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1001:(c163x - 16)
c163x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1003
    push dword v86 - 48
    iretd
c164:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000A4
    mov word [es:8], c165
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c164x - 16)
c164x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x78:0
c165:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000A5
    mov word [es:8], c166
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c165x - 16)
c165x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x78:0
c166:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000A6
    mov word [es:8], c167
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1001:(c166x - 16)
c166x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x32
c167:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000A7
    mov word [es:8], c168
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x28], 9
    mov eax, cr0
    or al, 8
    mov cr0, eax
    jmp 0x1001:(c167x - 16)
c167x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    fnop
c168:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000A8
    mov word [es:8], c169
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:0x407D], 0x8B
    mov word [es:0x7000], 0x78
    jmp 0x1001:(c168x - 16)
c168x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    pushf
    pop ax
    or ah, 0x40
    push ax
    popf
    iret
c169:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000A9
    mov word [es:8], c170
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 1
    mov dword [es:12], tbret
    mov dword [es:0x30], 0xB9
    mov dword [es:0x34], ESPK
    jmp 0x1001:(c169x - 16)
c169x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x78:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c170:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000AA
    mov word [es:8], c171
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0010FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 1
    mov dword [es:12], tbret
    mov dword [es:0x30], 0xB9
    mov dword [es:0x34], ESPK
    jmp 0x1001:(c170x - 16)
c170x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x32
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c171:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000AB
    mov word [es:8], c172
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c171x - 32)
c171x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    jmp 0x1000:c172
c172:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000AC
    mov word [es:8], c173
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c172x - 32)
c172x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    jmp 0x1000:c173
c173:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000AD
    mov word [es:8], c174
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c173x - 32)
c173x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
c174:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000AE
    mov word [es:8], c175
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0], c174h
    jmp 0x1002:(c174x - 32)
c174x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
BITS 32
c174h:
    mov esp, 0x7E00
    jmp 0x28:c174b
BITS 16
c174b:
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, cs
    movzx eax, ax
    out DATA_PORT, eax
    push cs
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    jmp 0x1000:c175
c175:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000AF
    mov word [es:8], c176
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0], c175h
    jmp 0x1002:(c175x - 32)
c175x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    ud2
BITS 32
c175h:
    mov esp, 0x7E00
    mov dword [CONT], back32
    mov dword [0x24028], 1
    jmp 0x28:c175b
BITS 16
c175b:
    mov ax, 0x40
    mov es, ax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, 0x2400
    mov es, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call lvl16
    ud2
c176:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000B0
    mov word [es:8], c177
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c176x - 32)
c176x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:c176h
BITS 32
c176h:
    call lvl32
    jmp 0x28:c176b
BITS 16
c176b:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1002:(c176y - 32)
c176y:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
c177:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000B1
    mov word [es:8], c178
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c177x - 32)
c177x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    ud2
c178:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000B2
    mov word [es:8], c179
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c178x - 32)
c178x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    xor cx, cx
    div cx
c179:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000B3
    mov word [es:8], c180
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c179x - 32)
c179x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0x2000
    mov fs, bx
c180:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000B4
    mov word [es:8], c181
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c180x - 32)
c180x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xA0
    mov gs, bx
c181:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000B5
    mov word [es:8], c182
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c181x - 32)
c181x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xA0
    mov ss, bx
c182:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000B6
    mov word [es:8], c183
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c182x - 32)
c182x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xFFFF
    mov ax, [es:bx]
c183:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000B7
    mov word [es:8], c184
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c183x - 32)
c183x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x37
c184:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000B8
    mov word [es:8], c185
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c184x - 32)
c184x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x50
c185:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000B9
    mov word [es:8], c186
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c185x - 32)
c185x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x34
c186:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000BA
    mov word [es:8], c187
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c186x - 32)
c186x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
c187:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000BB
    mov word [es:8], c188
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c187x - 32)
c187x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x33
c188:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000BC
    mov word [es:8], c189
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c188x - 32)
c188x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x35
c189:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000BD
    mov word [es:8], c190
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c189x - 32)
c189x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x36
c190:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000BE
    mov word [es:8], c191
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c190x - 32)
c190x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int3
c191:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000BF
    mov word [es:8], c192
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c191x - 32)
c191x:
    mov eax, cr0
    or eax, 1
    mov edx, eax
    pushf
    pop ax
    or ah, 1
    push ax
    popf
    mov cr0, edx
    nop
    nop
c192:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000C0
    mov word [es:8], c193
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c192x - 32)
c192x:
    mov al, 0x21
    out 0xF4, al
    mov ax, 1
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    mov cx, 60
    loop $
    mov eax, cr0
    or al, 1
    mov cr0, eax
    sti
    nop
    nop
    nop
    nop
c193:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000C1
    mov word [es:8], c194
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c193x - 32)
c193x:
    mov al, 0x21
    out 0xF4, al
    mov ax, 1
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    mov cx, 60
    loop $
    mov eax, cr0
    or eax, 1
    sti
    mov cr0, eax
    nop
    nop
c194:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000C2
    mov word [es:8], c195
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c194x - 32)
c194x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:j32
c195:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000C3
    mov word [es:8], c196
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c195x - 32)
c195x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x28:c195b
c195b:
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, cs
    movzx eax, ax
    out DATA_PORT, eax
    jmp 0x1000:c196
c196:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000C4
    mov word [es:8], c197
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40], j32
    mov word [es:0x44], 0x8
    jmp 0x1002:(c196x - 32)
c196x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword far [es:0x40]
c197:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000C5
    mov word [es:8], c198
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x40], c197b
    mov word [es:0x42], 0x28
    jmp 0x1002:(c197x - 32)
c197x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp far [es:0x40]
c197b:
    call lvl16
    jmp dword 0x08:back32
c198:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000C6
    mov word [es:8], c199
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c198x - 32)
c198x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x60:j32
c199:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000C7
    mov word [es:8], c200
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c199x - 32)
c199x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x63:j32
c200:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000C8
    mov word [es:8], c201
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c200x - 32)
c200x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x0B:j32
c201:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000C9
    mov word [es:8], c202
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c201x - 32)
c201x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x68:j32
c202:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000CA
    mov word [es:8], c203
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c202x - 32)
c202x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x53:u32
c203:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000CB
    mov word [es:8], c204
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x4088], j32
    jmp 0x1002:(c203x - 32)
c203x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x88:0
c204:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000CC
    mov word [es:8], c205
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c204x - 32)
c204x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x08:cg32
c205:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000CD
    mov word [es:8], c206
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c205x - 32)
c205x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x08:cg16
c206:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000CE
    mov word [es:8], c207
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40], cg32
    mov word [es:0x44], 0x8
    jmp 0x1002:(c206x - 32)
c206x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword far [es:0x40]
c207:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000CF
    mov word [es:8], c208
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x40], cg16
    mov word [es:0x42], 0x8
    jmp 0x1002:(c207x - 32)
c207x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call far [es:0x40]
c208:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000D0
    mov word [es:8], c209
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c208x - 32)
c208x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x63:cg32
c209:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000D1
    mov word [es:8], c210
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x4088], cg32
    jmp 0x1002:(c209x - 32)
c209x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x88:0
c210:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000D2
    mov word [es:8], c211
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c210x - 32)
c210x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x90:0
c211:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000D3
    mov word [es:8], c212
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c211x - 32)
c211x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x68:cg32
c212:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000D4
    mov word [es:8], c213
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x0000DB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov byte [es:4], 1
    jmp 0x1002:(c212x - 32)
c212x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    call dword 0x08:cg32r
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c213:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000D5
    mov word [es:8], c214
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x0000DB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov word [es:0x4088], cg32r
    mov byte [es:4], 1
    jmp 0x1002:(c213x - 32)
c213x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    call dword 0x88:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c214:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000D6
    mov word [es:8], c215
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x0000DB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov dword [es:0], xiret
    jmp 0x1002:(c214x - 32)
c214x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    int 0x31
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c215:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000D7
    mov word [es:8], c216
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x0000DB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov dword [es:0], c215h
    jmp 0x1002:(c215x - 32)
c215x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    ud2
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
BITS 32
c215h:
    add dword [ss:ebp + 40], 2
    jmp strict near xiret
BITS 16
c216:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000D8
    mov word [es:8], c217
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    jmp 0x1002:(c216x - 32)
c216x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    call dword 0x08:cg32r
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c217:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000D9
    mov word [es:8], c218
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov word [es:0x4088], cg32r
    jmp 0x1002:(c217x - 32)
c217x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    call dword 0x88:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c218:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000DA
    mov word [es:8], c219
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], xiret
    jmp 0x1002:(c218x - 32)
c218x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    int 0x31
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c219:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000DB
    mov word [es:8], c220
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], c219h
    jmp 0x1002:(c219x - 32)
c219x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    ud2
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
BITS 32
c219h:
    add dword [ss:ebp + 40], 2
    jmp strict near xiret
BITS 16
c220:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000DC
    mov word [es:8], c221
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    jmp 0x1002:(c220x - 32)
c220x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    call dword 0x08:cg32r
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c221:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000DD
    mov word [es:8], c222
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov word [es:0x4088], cg32r
    jmp 0x1002:(c221x - 32)
c221x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    call dword 0x88:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c222:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000DE
    mov word [es:8], c223
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], xiret
    jmp 0x1002:(c222x - 32)
c222x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    int 0x31
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c223:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000DF
    mov word [es:8], c224
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], c223h
    jmp 0x1002:(c223x - 32)
c223x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    ud2
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
BITS 32
c223h:
    add dword [ss:ebp + 40], 2
    jmp strict near xiret
BITS 16
c224:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000E0
    mov word [es:8], c225
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c224x - 32)
c224x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 8
    push dword j32
    retfd
c225:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000E1
    mov word [es:8], c226
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c225x - 32)
c225x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 8
    push dword j32
    retfd 8
c226:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000E2
    mov word [es:8], c227
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c226x - 32)
c226x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x28
    push word c226b
    retf
c226b:
    call lvl16
    jmp dword 0x08:back32
c227:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000E3
    mov word [es:8], c228
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1002:(c227x - 32)
c227x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c228:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000E4
    mov word [es:8], c229
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1002:(c228x - 32)
c228x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c229:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000E5
    mov word [es:8], c230
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1002:(c229x - 32)
c229x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    push dword 0xB1
    push dword u32
    retfd
c230:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000E6
    mov word [es:8], c231
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1002:(c230x - 32)
c230x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    push dword 0x3002
    push dword 0xB1
    push dword u32
    iretd
c231:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000E7
    mov word [es:8], c232
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1002:(c231x - 32)
c231x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    push dword 0xC2
    push dword u32
    retfd
c232:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000E8
    mov word [es:8], c233
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1002:(c232x - 32)
c232x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    push dword 0x3002
    push dword 0xC2
    push dword u32
    iretd
c233:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000E9
    mov word [es:8], c234
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c233x - 32)
c233x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xA3
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c234:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000EA
    mov word [es:8], c235
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c234x - 32)
c234x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xA3
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c235:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000EB
    mov word [es:8], c236
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c235x - 32)
c235x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c236:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000EC
    mov word [es:8], c237
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c236x - 32)
c236x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c237:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000ED
    mov word [es:8], c238
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c237x - 32)
c237x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x13
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c238:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000EE
    mov word [es:8], c239
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c238x - 32)
c238x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x13
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c239:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000EF
    mov word [es:8], c240
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c239x - 32)
c239x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x10
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c240:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000F0
    mov word [es:8], c241
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c240x - 32)
c240x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x10
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c241:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000F1
    mov word [es:8], c242
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c241x - 32)
c241x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xAB
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c242:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000F2
    mov word [es:8], c243
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c242x - 32)
c242x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xAB
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c243:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000F3
    mov word [es:8], c244
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c243x - 32)
c243x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x2003
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c244:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000F4
    mov word [es:8], c245
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c244x - 32)
c244x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x2003
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c245:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000F5
    mov word [es:8], c246
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c245x - 32)
c245x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x0B
    push dword u32
    retfd
c246:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000F6
    mov word [es:8], c247
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c246x - 32)
c246x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x6B
    push dword u32
    retfd
c247:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000F7
    mov word [es:8], c248
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c247x - 32)
c247x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3002
    push dword 8
    push dword j32
    iretd
c248:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000F8
    mov word [es:8], c249
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c248x - 32)
c248x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x3002
    push word 0x28
    push word c248b
    iret
c248b:
    call lvl16
    jmp dword 0x08:back32
c249:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000F9
    mov word [es:8], c250
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1002:(c249x - 32)
c249x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1000
    push dword v86 - 0
    iretd
c250:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000FA
    mov word [es:8], c251
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1002:(c250x - 32)
c250x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1001
    push dword v86 - 16
    iretd
c251:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000FB
    mov word [es:8], c252
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1002:(c251x - 32)
c251x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1002
    push dword v86 - 32
    iretd
c252:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000FC
    mov word [es:8], c253
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1002:(c252x - 32)
c252x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1003
    push dword v86 - 48
    iretd
c253:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000FD
    mov word [es:8], c254
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c253x - 32)
c253x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x78:0
c254:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000FE
    mov word [es:8], c255
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c254x - 32)
c254x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x78:0
c255:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA0000FF
    mov word [es:8], c256
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1002:(c255x - 32)
c255x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x32
c256:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000100
    mov word [es:8], c257
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x28], 9
    mov eax, cr0
    or al, 8
    mov cr0, eax
    jmp 0x1002:(c256x - 32)
c256x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    fnop
c257:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000101
    mov word [es:8], c258
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:0x407D], 0x8B
    mov word [es:0x7000], 0x78
    jmp 0x1002:(c257x - 32)
c257x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    pushf
    pop ax
    or ah, 0x40
    push ax
    popf
    iret
c258:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000102
    mov word [es:8], c259
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x0000DB01
    mov byte [es:4], 1
    mov dword [es:12], tbret
    mov dword [es:0x30], 0xCA
    mov dword [es:0x34], ESPK
    jmp 0x1002:(c258x - 32)
c258x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x78:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c259:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000103
    mov word [es:8], c260
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0020FFFF
    mov dword [es:0x5004], 0x0000DB01
    mov byte [es:4], 1
    mov dword [es:12], tbret
    mov dword [es:0x30], 0xCA
    mov dword [es:0x34], ESPK
    jmp 0x1002:(c259x - 32)
c259x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x32
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c260:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000104
    mov word [es:8], c261
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c260x - 48)
c260x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    jmp 0x1000:c261
c261:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000105
    mov word [es:8], c262
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c261x - 48)
c261x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov [es:0x30], cs
    mov dx, cs
    push cs
    pop bx
    push cs
    o32 push cs
    pop edi
    pop bp
    mov esi, cs
    clts
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    movzx eax, dx
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    movzx eax, di
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    movzx eax, si
    out DATA_PORT, eax
    movzx eax, word [es:0x30]
    out DATA_PORT, eax
    call rmcs
    jmp 0x1000:c262
c262:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000106
    mov word [es:8], c263
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c262x - 48)
c262x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
c263:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000107
    mov word [es:8], c264
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0], c263h
    jmp 0x1003:(c263x - 48)
c263x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
BITS 32
c263h:
    mov esp, 0x7E00
    jmp 0x28:c263b
BITS 16
c263b:
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, cs
    movzx eax, ax
    out DATA_PORT, eax
    push cs
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    jmp 0x1000:c264
c264:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000108
    mov word [es:8], c265
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0], c264h
    jmp 0x1003:(c264x - 48)
c264x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    ud2
BITS 32
c264h:
    mov esp, 0x7E00
    mov dword [CONT], back32
    mov dword [0x24028], 1
    jmp 0x28:c264b
BITS 16
c264b:
    mov ax, 0x40
    mov es, ax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, 0x2400
    mov es, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call lvl16
    ud2
c265:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000109
    mov word [es:8], c266
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c265x - 48)
c265x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:c265h
BITS 32
c265h:
    call lvl32
    jmp 0x28:c265b
BITS 16
c265b:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1003:(c265y - 48)
c265y:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
c266:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00010A
    mov word [es:8], c267
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c266x - 48)
c266x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    ud2
c267:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00010B
    mov word [es:8], c268
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c267x - 48)
c267x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    xor cx, cx
    div cx
c268:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00010C
    mov word [es:8], c269
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c268x - 48)
c268x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0x2000
    mov fs, bx
c269:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00010D
    mov word [es:8], c270
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c269x - 48)
c269x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xA0
    mov gs, bx
c270:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00010E
    mov word [es:8], c271
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c270x - 48)
c270x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xA0
    mov ss, bx
c271:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00010F
    mov word [es:8], c272
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c271x - 48)
c271x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov bx, 0xFFFF
    mov ax, [es:bx]
c272:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000110
    mov word [es:8], c273
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c272x - 48)
c272x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x37
c273:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000111
    mov word [es:8], c274
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c273x - 48)
c273x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x50
c274:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000112
    mov word [es:8], c275
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c274x - 48)
c274x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x34
c275:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000113
    mov word [es:8], c276
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c275x - 48)
c275x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x31
c276:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000114
    mov word [es:8], c277
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c276x - 48)
c276x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x33
c277:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000115
    mov word [es:8], c278
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c277x - 48)
c277x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x35
c278:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000116
    mov word [es:8], c279
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c278x - 48)
c278x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x36
c279:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000117
    mov word [es:8], c280
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c279x - 48)
c279x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int3
c280:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000118
    mov word [es:8], c281
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c280x - 48)
c280x:
    mov eax, cr0
    or eax, 1
    mov edx, eax
    pushf
    pop ax
    or ah, 1
    push ax
    popf
    mov cr0, edx
    nop
    nop
c281:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000119
    mov word [es:8], c282
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c281x - 48)
c281x:
    mov al, 0x21
    out 0xF4, al
    mov ax, 1
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    mov cx, 60
    loop $
    mov eax, cr0
    or al, 1
    mov cr0, eax
    sti
    nop
    nop
    nop
    nop
c282:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00011A
    mov word [es:8], c283
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c282x - 48)
c282x:
    mov al, 0x21
    out 0xF4, al
    mov ax, 1
    out 0xEC, ax
    mov al, 1
    out 0xE8, al
    mov cx, 60
    loop $
    mov eax, cr0
    or eax, 1
    sti
    mov cr0, eax
    nop
    nop
c283:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00011B
    mov word [es:8], c284
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c283x - 48)
c283x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:j32
c284:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00011C
    mov word [es:8], c285
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c284x - 48)
c284x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x28:c284b
c284b:
    call lvl16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ax, cs
    movzx eax, ax
    out DATA_PORT, eax
    jmp 0x1000:c285
c285:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00011D
    mov word [es:8], c286
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40], j32
    mov word [es:0x44], 0x8
    jmp 0x1003:(c285x - 48)
c285x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword far [es:0x40]
c286:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00011E
    mov word [es:8], c287
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x40], c286b
    mov word [es:0x42], 0x28
    jmp 0x1003:(c286x - 48)
c286x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp far [es:0x40]
c286b:
    call lvl16
    jmp dword 0x08:back32
c287:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00011F
    mov word [es:8], c288
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c287x - 48)
c287x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x60:j32
c288:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000120
    mov word [es:8], c289
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c288x - 48)
c288x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x63:j32
c289:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000121
    mov word [es:8], c290
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c289x - 48)
c289x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x0B:j32
c290:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000122
    mov word [es:8], c291
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c290x - 48)
c290x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x68:j32
c291:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000123
    mov word [es:8], c292
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c291x - 48)
c291x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x53:u32
c292:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000124
    mov word [es:8], c293
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x4088], j32
    jmp 0x1003:(c292x - 48)
c292x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x88:0
c293:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000125
    mov word [es:8], c294
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c293x - 48)
c293x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x08:cg32
c294:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000126
    mov word [es:8], c295
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c294x - 48)
c294x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x08:cg16
c295:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000127
    mov word [es:8], c296
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x40], cg32
    mov word [es:0x44], 0x8
    jmp 0x1003:(c295x - 48)
c295x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword far [es:0x40]
c296:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000128
    mov word [es:8], c297
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x40], cg16
    mov word [es:0x42], 0x8
    jmp 0x1003:(c296x - 48)
c296x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call far [es:0x40]
c297:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000129
    mov word [es:8], c298
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c297x - 48)
c297x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x63:cg32
c298:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00012A
    mov word [es:8], c299
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x4088], cg32
    jmp 0x1003:(c298x - 48)
c298x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x88:0
c299:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00012B
    mov word [es:8], c300
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c299x - 48)
c299x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x90:0
c300:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00012C
    mov word [es:8], c301
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c300x - 48)
c300x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call dword 0x68:cg32
c301:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00012D
    mov word [es:8], c302
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x0000FB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov byte [es:4], 1
    jmp 0x1003:(c301x - 48)
c301x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    call dword 0x08:cg32r
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c302:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00012E
    mov word [es:8], c303
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x0000FB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov word [es:0x4088], cg32r
    mov byte [es:4], 1
    jmp 0x1003:(c302x - 48)
c302x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    call dword 0x88:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c303:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00012F
    mov word [es:8], c304
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x0000FB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov dword [es:0], xiret
    jmp 0x1003:(c303x - 48)
c303x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    int 0x31
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c304:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000130
    mov word [es:8], c305
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x0000FB01
    mov byte [es:4], 0
    mov byte [es:5], 1
    mov dword [es:0], c304h
    jmp 0x1003:(c304x - 48)
c304x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    ud2
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
BITS 32
c304h:
    add dword [ss:ebp + 40], 2
    jmp strict near xiret
BITS 16
c305:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000131
    mov word [es:8], c306
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    jmp 0x1003:(c305x - 48)
c305x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    call dword 0x08:cg32r
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c306:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000132
    mov word [es:8], c307
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov word [es:0x4088], cg32r
    jmp 0x1003:(c306x - 48)
c306x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    call dword 0x88:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c307:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000133
    mov word [es:8], c308
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], xiret
    jmp 0x1003:(c307x - 48)
c307x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    int 0x31
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c308:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000134
    mov word [es:8], c309
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x00009B01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], c308h
    jmp 0x1003:(c308x - 48)
c308x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    ud2
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
BITS 32
c308h:
    add dword [ss:ebp + 40], 2
    jmp strict near xiret
BITS 16
c309:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000135
    mov word [es:8], c310
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    jmp 0x1003:(c309x - 48)
c309x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    call dword 0x08:cg32r
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c310:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000136
    mov word [es:8], c311
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov word [es:0x4088], cg32r
    jmp 0x1003:(c310x - 48)
c310x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    call dword 0x88:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c311:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000137
    mov word [es:8], c312
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], xiret
    jmp 0x1003:(c311x - 48)
c311x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    int 0x31
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c312:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000138
    mov word [es:8], c313
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x0000BB01
    mov byte [es:4], 0
    mov byte [es:5], 0
    mov dword [es:0], c312h
    jmp 0x1003:(c312x - 48)
c312x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    ud2
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
BITS 32
c312h:
    add dword [ss:ebp + 40], 2
    jmp strict near xiret
BITS 16
c313:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000139
    mov word [es:8], c314
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c313x - 48)
c313x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 8
    push dword j32
    retfd
c314:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00013A
    mov word [es:8], c315
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c314x - 48)
c314x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 8
    push dword j32
    retfd 8
c315:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00013B
    mov word [es:8], c316
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c315x - 48)
c315x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x28
    push word c315b
    retf
c315b:
    call lvl16
    jmp dword 0x08:back32
c316:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00013C
    mov word [es:8], c317
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1003:(c316x - 48)
c316x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c317:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00013D
    mov word [es:8], c318
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1003:(c317x - 48)
c317x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c318:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00013E
    mov word [es:8], c319
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1003:(c318x - 48)
c318x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    push dword 0xB1
    push dword u32
    retfd
c319:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00013F
    mov word [es:8], c320
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1003:(c319x - 48)
c319x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xB9
    push dword ESPK
    push dword 0x3002
    push dword 0xB1
    push dword u32
    iretd
c320:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000140
    mov word [es:8], c321
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1003:(c320x - 48)
c320x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    push dword 0xC2
    push dword u32
    retfd
c321:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000141
    mov word [es:8], c322
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1003:(c321x - 48)
c321x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xCA
    push dword ESPK
    push dword 0x3002
    push dword 0xC2
    push dword u32
    iretd
c322:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000142
    mov word [es:8], c323
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c322x - 48)
c322x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xA3
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c323:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000143
    mov word [es:8], c324
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c323x - 48)
c323x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xA3
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c324:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000144
    mov word [es:8], c325
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c324x - 48)
c324x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c325:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000145
    mov word [es:8], c326
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c325x - 48)
c325x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c326:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000146
    mov word [es:8], c327
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c326x - 48)
c326x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x13
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c327:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000147
    mov word [es:8], c328
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c327x - 48)
c327x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x13
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c328:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000148
    mov word [es:8], c329
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c328x - 48)
c328x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x10
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c329:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000149
    mov word [es:8], c330
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c329x - 48)
c329x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x10
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c330:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00014A
    mov word [es:8], c331
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c330x - 48)
c330x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xAB
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c331:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00014B
    mov word [es:8], c332
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c331x - 48)
c331x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0xAB
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c332:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00014C
    mov word [es:8], c333
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c332x - 48)
c332x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x2003
    push dword ESPK
    push dword 0x53
    push dword u32
    retfd
c333:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00014D
    mov word [es:8], c334
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c333x - 48)
c333x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x2003
    push dword ESPK
    push dword 0x3002
    push dword 0x53
    push dword u32
    iretd
c334:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00014E
    mov word [es:8], c335
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c334x - 48)
c334x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x0B
    push dword u32
    retfd
c335:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00014F
    mov word [es:8], c336
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c335x - 48)
c335x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x5B
    push dword ESPK
    push dword 0x6B
    push dword u32
    retfd
c336:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000150
    mov word [es:8], c337
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c336x - 48)
c336x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0x3002
    push dword 8
    push dword j32
    iretd
c337:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000151
    mov word [es:8], c338
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c337x - 48)
c337x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x3002
    push word 0x28
    push word c337b
    iret
c337b:
    call lvl16
    jmp dword 0x08:back32
c338:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000152
    mov word [es:8], c339
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1003:(c338x - 48)
c338x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1000
    push dword v86 - 0
    iretd
c339:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000153
    mov word [es:8], c340
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1003:(c339x - 48)
c339x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1001
    push dword v86 - 16
    iretd
c340:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000154
    mov word [es:8], c341
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1003:(c340x - 48)
c340x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1002
    push dword v86 - 32
    iretd
c341:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000155
    mov word [es:8], c342
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:4], 1
    jmp 0x1003:(c341x - 48)
c341x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push dword 0
    push dword 0
    push dword 0x1000
    push dword 0x2400
    push dword 0
    push dword 0x7D00
    push dword 0x23002
    push dword 0x1003
    push dword v86 - 48
    iretd
c342:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000156
    mov word [es:8], c343
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c342x - 48)
c342x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x78:0
c343:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000157
    mov word [es:8], c344
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c343x - 48)
c343x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x78:0
c344:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000158
    mov word [es:8], c345
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    jmp 0x1003:(c344x - 48)
c344x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x32
c345:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA000159
    mov word [es:8], c346
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov word [es:0x28], 9
    mov eax, cr0
    or al, 8
    mov cr0, eax
    jmp 0x1003:(c345x - 48)
c345x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    fnop
c346:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00015A
    mov word [es:8], c347
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov byte [es:0x407D], 0x8B
    mov word [es:0x7000], 0x78
    jmp 0x1003:(c346x - 48)
c346x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    pushf
    pop ax
    or ah, 0x40
    push ax
    popf
    iret
c347:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00015B
    mov word [es:8], c348
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x0000FB01
    mov byte [es:4], 1
    mov dword [es:12], tbret
    mov dword [es:0x30], 0x5B
    mov dword [es:0x34], ESPK
    jmp 0x1003:(c347x - 48)
c347x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x78:0
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c348:
    mov ax, 0x2400
    mov es, ax
    mov ax, 0x1000
    mov ds, ax
    PR 0xCA00015C
    mov word [es:8], c349
    mov word [es:0x28], 1
    mov dword [es:0], back32
    mov word [es:4], 0
    mov dword [es:12], back32
    mov dword [es:0x5000], 0x0030FFFF
    mov dword [es:0x5004], 0x0000FB01
    mov byte [es:4], 1
    mov dword [es:12], tbret
    mov dword [es:0x30], 0x5B
    mov dword [es:0x34], ESPK
    jmp 0x1003:(c348x - 48)
c348x:
    mov eax, cr0
    or al, 1
    mov cr0, eax
    int 0x32
    call lvl16
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    int 0x31
c349:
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
