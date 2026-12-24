; p2i_shpair: two one-word shifts one right behind the other, every pair of sizes, the flags read at once and later (shplain, fvraw). The words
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
; lv11_a: two one-word shifts one right behind the other, every pair of sizes: a rotate behind a shift leaves the shift's ZF, SF and PF alone, a shift
; behind a shift writes its own; the flags read at once (Jcc), one and two instructions later. Words: a running sum for each first operation, size
SMEM equ 0x21000
    jmp near body
%macro HS 0
    lea esi, [esi*8 + esi + 0x1234567]
    xor esi, eax
    lea esi, [esi*2 + esi]
    xor esi, ebx
    lea esi, [esi*4 + esi]
    add esi, edx
%endmacro
; first: operation, register, count; second: operation, register, count
%macro PAIR 6
    mov eax, edi
    mov ebx, edi
    not ebx
    %1 %2, %3
    %4 %5, %6
    pushfd
    pop edx
    and edx, 0xC5
    HS
    mov eax, edi
    mov ebx, edi
    not ebx
    nop
    %1 %2, %3
    %4 %5, %6
    jz %%z
    add esi, 0x1111
%%z:
    js %%s
    add esi, 0x22220
%%s:
    jp %%p
    add esi, 0x3333300
%%p:
%endmacro
%macro ROW 3
    PAIR %1, %2, %3, ror, ebx, 1
    PAIR %1, %2, %3, rol, bl, 3
    PAIR %1, %2, %3, ror, bx, 5
    PAIR %1, %2, %3, rol, ah, 1
    PAIR %1, %2, %3, ror, eax, 9
    PAIR %1, %2, %3, shr, ebx, 7
    PAIR %1, %2, %3, sar, bx, 1
    PAIR %1, %2, %3, shl, bh, 2
%endmacro
%macro ONE 2
    BEGIN
    xor esi, esi
    ROW %1, %2, 1
    ROW %1, %2, 7
    ROW %1, %2, 8
    ROW %1, %2, 9
    ROW %1, %2, 15
    ROW %1, %2, 16
    ROW %1, %2, 17
    ROW %1, %2, 31
    OUTR esi
%endmacro
vals: dd 0x80000181, 0x7F3C8E95, 0xFFFF7FFE, 0x0001A500, 0x00FF0080, 0
body:
    mov dword [0x21010], vals + CODE_BASE
next:
    mov eax, [0x21010]
    mov edi, [eax]
    test edi, edi
    jz near fin
    mov dword [0x21014], 2                  ; each value twice: the second time from the cache
again:
    ONE shl, al
    ONE shr, al
    ONE sar, al
    ONE shl, ah
    ONE shl, ax
    ONE shr, ax
    ONE sar, ax
    ONE shl, eax
    ONE sar, eax
    dec dword [0x21014]
    jnz near again
    add dword [0x21010], 4
    jmp near next
fin:

    mov al, 1
    out STATUS_PORT, al
    hlt
