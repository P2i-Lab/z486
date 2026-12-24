; p2i_stkone: stack instructions behind everything that writes the stack pointer late (stkone). The words demanded are ours; those of a real Intel
; processor (i5, /dev/kvm) differ in cases ba bb 11f (hexadecimal): ENTER with 32-bit operands on a 16-bit stack that wraps (the upper half of EBP),
; and the write bit in the error code of a read-modify-write's page fault.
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
; lv12_s2 (lv12_gens.py w)
    jmp near lbody
GN equ 0x2C000
TS equ 0x2D000
IVT equ 0x2E000
WV equ 0x3A080
align 8
gn: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC
    DESC 0, 0xFFFFF, 0x93, 0xC
    DESC TS, 0x67, 0x89, 0x0
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC
    DESC 0, 0xFFFFF, 0xF3, 0xC
    DESC 0x31A5C, 0xFFFFF, 0xF3, 0xC
    DESC 0x38F30, 0xFFFF, 0xF3, 0x0
    DESC 0x3FFF0, 0xFFFFF, 0xF3, 0xC
    DESC 0x31A5C, 0xFFFFF, 0xF3, 0x8
    DESC 0xFFFFA5F4, 0xFFFFF, 0xF3, 0xC
    DESC 0x30000, 0xFFFF, 0xF3, 0x4
    DESC 0x4F000, 0xFFF, 0xF7, 0x4
    DESC 0x4F800, 0xFFF, 0xF7, 0x0
gne:
gnd: dw gne - gn - 1
    dd GN
ind: dw 0x31 * 8 - 1
    dd IVT
%macro HND 3
%1:
%if !%3
    push dword 0
%endif
    push dword %2
    jmp near hall
%endmacro
    HND v06, 0x06, 0
    HND v0b, 0x0B, 1
    HND v0c, 0x0C, 1
    HND v0d, 0x0D, 1
    HND v0e, 0x0E, 1
    HND v30, 0x30, 0
hall:
    pushad
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov eax, [esp + 32]
    shl eax, 16
    or eax, [esp + 36]
    out DATA_PORT, eax
    mov eax, [esp + 40]
    sub eax, [WV + 4]
    out DATA_PORT, eax
    mov eax, [esp + 52]
    out DATA_PORT, eax
    mov esi, esp
    mov ecx, 8
    xor eax, eax
.a: rol eax, 5
    add eax, [esi]
    add esi, 4
    dec ecx
    jnz .a
    out DATA_PORT, eax
    mov esi, [WV + 8]
    sub esi, 40
    mov ecx, 16
    xor eax, eax
.b: rol eax, 5
    add eax, [esi]
    add esi, 4
    dec ecx
    jnz .b
    out DATA_PORT, eax
    mov esp, 0x37000
    jmp near lnext
sub0: ret
sub4: ret 4
subf: retf
subf8: retf 8
sbi: iretd
align 4
lconf:
    dd 0x33, 0x1E5B0, 0x5000C
    dd 0x33, 0x2F5A8, 0x61004
    dd 0x3B, 0x7FE0, 0x40F10
    dd 0x3B, 0x0, 0x38F30
    dd 0x43, 0x4, 0x3FFF4
    dd 0x4B, 0x1E5A4, 0x40000
    dd 0x53, 0x4B010, 0x45604
lcone:
lbods:
    dd lb0
    dd lb1
    dd lb2
    dd lb3
    dd lb4
    dd lb5
    dd lb6
    dd lb7
    dd lb8
    dd lb9
    dd lb10
    dd lb11
    dd lb12
    dd lb13
    dd lb14
    dd lb15
    dd lb16
    dd lb17
    dd lb18
    dd lb19
    dd lb20
    dd lb21
    dd lb22
    dd lb23
    dd lb24
    dd lb25
    dd lb26
    dd lb27
    dd lb28
    dd lb29
    dd lb30
    dd lb31
    dd lb32
    dd lb33
    dd lb34
    dd lb35
    dd lb36
    dd lb37
    dd lb38
    dd lb39
    dd lb40
    dd lb41
    dd lb42
    dd lb43
    dd lb44
    dd lb45
    dd lb46
    dd lb47
    dd lb48
    dd lb49
    dd lb50
    dd lb51
lbode:
lb0:
    push eax
    int 0x30
lb1:
    push bx
    int 0x30
lb2:
    pop ecx
    int 0x30
lb3:
    pop cx
    int 0x30
lb4:
    push eax
    push ebx
    pop ecx
    pop edx
    int 0x30
lb5:
    push ax
    push ebx
    push cx
    pop edx
    pop esi
    int 0x30
lb6:
    push dword 0x12345678
    push byte 0x55
    push word 0x9ABC
    int 0x30
lb7:
    push dword [ds:0x3A000]
    push word [ds:0x3A005]
    int 0x30
lb8:
    pop dword [ds:0x3A040]
    mov ecx, [ds:0x3A040]
    pop word [ds:0x3A042]
    mov edx, [ds:0x3A040]
    int 0x30
lb9:
    pop dword [esp + 4]
    pop dword [esp]
    int 0x30
lb10:
    pop dword [esp + esi * 4 - 0x51525354 * 4 + 8]
    int 0x30
lb11:
    push dword [esp + 4]
    push dword [esp]
    push word [esp + 2]
    int 0x30
lb12:
    push cs
    push ds
    push word 0x2B
    pop es
    push ss
    int 0x30
lb13:
    pushad
    int 0x30
lb14:
    pusha
    int 0x30
lb15:
    pushaw
    int 0x30
lb16:
    popad
    int 0x30
lb17:
    popaw
    int 0x30
lb18:
    pushad
    popad
    int 0x30
lb19:
    pushaw
    popaw
    push eax
    int 0x30
lb20:
    pushfd
    pushfw
    popfw
    popfd
    int 0x30
lb21:
    call sub0
    push eax
    int 0x30
lb22:
    push ebx
    call sub4
    push ecx
    int 0x30
lb23:
    call 0x23:subf
    push edx
    int 0x30
lb24:
    push eax
    push ebx
    call 0x23:subf8
    push edx
    int 0x30
lb25:
    mov eax, sub0
    call eax
    int 0x30
lb26:
    push dword sub0
    call [esp]
    pop eax
    int 0x30
lb27:
    enter 8, 0
    push eax
    leave
    int 0x30
lb28:
    enter 12, 1
    push eax
    leave
    push ebp
    int 0x30
lb29:
    enter 4, 3
    push ebp
    int 0x30
lb30:
    enter 4, 6
    int 0x30
lb31:
    db 0x66
    enter 4, 2
    push ax
    db 0x66
    leave
    int 0x30
lb32:
    mov ebp, esp
    sub ebp, 8
    leave
    pop ecx
    int 0x30
lb33:
    mov ebp, esp
    mov eax, [ebp - 4]
    mov ecx, [ebp + 4]
    mov [ebp + 1], bl
    mov edx, [esp]
    add [esp + 4], edx
    int 0x30
lb34:
    inc esp
    push eax
    pop ecx
    dec esp
    int 0x30
lb35:
    xchg [esp], eax
    push eax
    xchg eax, esp
    xchg eax, esp
    int 0x30
lb36:
    pop esp
    int 0x30
lb37:
    push esp
    pop ecx
    push eax
    int 0x30
lb38:
    push eax
    fld dword [esp]
    push ebx
    fstp dword [esp]
    pop ebx
    pop eax
    int 0x30
lb39:
    pushfd
    push cs
    call sbi
    int 0x30
lb40:
    push dword 0x2B
    push dword 0x4F000
    lss esp, [esp]
    push eax
    int 0x30
lb41:
    add esp, 4
    push eax
    sub esp, 8
    pop ecx
    int 0x30
lb42:
    mov sp, 0x3C40
    push eax
    int 0x30
lb43:
    push eax
    push ebx
    push ecx
    push edx
    pop ax
    pop eax
    pop bx
    pop edx
    int 0x30
lb44:
    push fs
    push gs
    pop ax
    pop cx
    int 0x30
lb45:
    push dword [ds:0x3A000]
    pop dword [ds:0x3A044]
    mov eax, [ds:0x3A044]
    int 0x30
lb46:
    mov eax, [esp]
    push eax
    mov [esp + 4], ebx
    pop ecx
    int 0x30
lb47:
    lea esp, [esp - 16]
    push eax
    mov ecx, [esp + 8]
    pop dword [esp + ecx * 1 - 0]
    int 0x30
lb48:
    mov ecx, 3
    lp48: push ecx
    dec ecx
    jnz lp48
    pop eax
    int 0x30
lb49:
    push dword lr49
    ret
lr49:
    push eax
    int 0x30
lb50:
    xor eax, eax
    push eax
    popfd
    pushfd
    pop eax
    int 0x30
lb51:
    push ebp
    mov ebp, esp
    sub esp, 12
    mov [ebp - 4], eax
    mov ecx, [ebp - 4]
    mov esp, ebp
    pop ebp
    int 0x30
lbody:
    cld
    mov esi, CODE_BASE + gn
    mov edi, GN
    mov ecx, (gne - gn) / 4
    rep movsd
    mov edi, TS
    mov ecx, 26
    xor eax, eax
    rep stosd
    mov dword [TS + 4], 0x37000
    mov dword [TS + 8], 0x10
    mov dword [TS + 0x64], 0x00680000
    mov edi, IVT
    mov ecx, 0x31 * 2
    rep stosd
%macro IG 3
    mov dword [IVT + (%1) * 8], 0x00080000 + (%2)
    mov dword [IVT + (%1) * 8 + 4], (%3) << 8
%endmacro
    IG 0x06, v06, 0x8E
    IG 0x0B, v0b, 0x8E
    IG 0x0C, v0c, 0x8E
    IG 0x0D, v0d, 0x8E
    IG 0x0E, v0e, 0x8E
    IG 0x30, v30, 0xEE
    lgdt [cs:gnd]
    lidt [cs:ind]
    mov esp, 0x37000
    mov ax, 0x18
    ltr ax
    fninit
    mov esi, 0x1000                         ; every page for level 3
    mov ecx, 128
lpg: or dword [esi], 7
    add esi, 4
    dec ecx
    jnz lpg
    mov eax, cr3
    mov cr3, eax
    mov dword [WV + 12], CODE_BASE + lconf
    mov dword [WV + 16], CODE_BASE + lbods - 4
    mov dword [WV + 20], 0xCA000000
    mov dword [0x3A000], 0x3E99999A
    mov dword [0x3A004], 0x81828384
lnext:
    inc dword [WV + 20]
    mov eax, [WV + 20]
    out DATA_PORT, eax
    mov ebx, [WV + 16]
    add ebx, 4
    cmp ebx, CODE_BASE + lbode
    jb .n
    mov ebx, CODE_BASE + lbods
    add dword [WV + 12], 12
    cmp dword [WV + 12], CODE_BASE + lcone
    jae near lend
.n: mov [WV + 16], ebx
    mov ebx, [ebx]
    mov [WV + 4], ebx
    mov esi, [WV + 12]
    mov edi, [esi + 8]
    mov [WV + 8], edi
    sub edi, 40
    mov ecx, 16
    mov eax, 0x5A5A0000
.p: mov [edi], eax
    inc eax
    add edi, 4
    dec ecx
    jnz .p
    push dword [esi]
    push dword [esi + 4]
    push dword 0x3202
    push dword 0x23
    push ebx
    mov ebp, [esi + 4]
    mov eax, 0xA1A2A3A4
    mov ebx, 0xB1B2B3B4
    mov ecx, 0xC1C2C3C4
    mov edx, 0xD1D2D3D4
    mov si, 0x2B
    mov ds, si
    mov es, si
    mov fs, si
    mov gs, si
    mov esi, 0x51525354
    mov edi, 0x71727374
    iretd
lend:

    mov al, 1
    out STATUS_PORT, al
    hlt
