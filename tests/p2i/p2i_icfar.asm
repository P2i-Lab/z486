; p2i_icfar: code beyond the installed memory whose address differs from the RAM's above bit 26 only (icfar). The words demanded are ours (the i5 was
; not asked).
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
; rv3_far (our core only, +mem_open): addresses beyond the RAM whose low 27 bits name a line that both caches hold: data, stores, code, with paging and without
    jmp near body
udh:                                        ; #UD: the code that was read is not the RAM's
    OUTR 0xFA000006
    mov esp, 0x38000
    jmp dword [ss:RESUME]
align 16
cod:                                        ; (copied to 40100h: runs there and tells it)
    mov eax, 0x600D0001
    ret
code:
    times 32 nop
align 4
ifd: dw 0x31 * 8 - 1
    dd 0x2D000
%macro MAPP 2                               ; page number of the first table, physical address
    mov dword [0x1000 + %1 * 4], (%2) | 3
    invlpg [%1 << 12]
%endmacro
%macro RDP 1                                ; the fast load, an ALU load, a string load, a byte, a crossing dword
    mov esi, %1
    mov eax, [esi]
    out DATA_PORT, eax
    xor eax, eax
    add eax, [esi + 4]
    out DATA_PORT, eax
    lodsd
    out DATA_PORT, eax
    xor eax, eax
    mov al, [esi + 5]
    out DATA_PORT, eax
    mov eax, [esi + 10]
    out DATA_PORT, eax
%endmacro
%macro FARC 1                               ; physical distance from the RAM's line
    BEGIN
    OUTR %1
    MAPP 0x71, (%1) + 0x40000
    mov ecx, 3
%%l:
    mov eax, [0x40000]                      ; the RAM's lines, held by the L1
    mov eax, [0x40010]
    dec ecx
    jnz %%l
    RDP 0x40000
    RDP 0x71000                             ; the same places beyond
    mov dword [0x71000], 0x0BAD0BAD         ; a store there does not reach the RAM's line
    mov byte [0x71005], 0x77
    add dword [0x71008], 5
    RDP 0x40000
    mov eax, 0x40100 - CODE_BASE
    call eax                                ; the RAM's code, held by the instruction cache
    out DATA_PORT, eax
    mov eax, 0x40100 - CODE_BASE
    call eax
    mov dword [ss:RESUME], %%n
    mov eax, 0x71100 - CODE_BASE
    call eax                                ; ...and beyond
    out DATA_PORT, eax
%%n:
    mov eax, 0x40100 - CODE_BASE
    call eax
    out DATA_PORT, eax
%endmacro
body:
    mov esi, CODE_BASE + idt
    mov edi, 0x2D000
    mov ecx, 0x31 * 2
    cld
    rep movsd
    mov eax, udh
    mov [0x2D030], ax
    mov word [0x2D032], 8
    mov word [0x2D034], 0x8E00
    shr eax, 16
    mov [0x2D036], ax
    lidt [cs:ifd]
    lgdt [cs:gdt_desc]
    mov esi, CODE_BASE + cod
    mov edi, 0x40100
    mov ecx, 8
    rep movsd
    mov edi, 0x40000
    mov eax, 0x13579BDF
    mov ecx, 32
.i: mov [edi], eax
    add eax, 0x9E3779B9
    add edi, 4
    dec ecx
    jnz .i
    ; code beyond is called through a flat selector: the skeleton's code segment has its base at 10000h
    FARC 0x08000000
    FARC 0x10000000
    FARC 0x04000000
    FARC 0x02000000
    FARC 0x01000000
    FARC 0x7FF80000
    FARC 0xF8000000
    ; paging off
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short .p
.p:
    BEGIN
    RDP 0x40000
    RDP 0x08040000
    RDP 0x10040000
    RDP 0xF8040000
    mov dword [0x08040000], 0x0BAD0BAD
    mov word [0xF8040004], 0x0BAD
    RDP 0x40000
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp short .q
.q:
    lidt [cs:idt_desc]

    mov al, 1
    out STATUS_PORT, al
    hlt
