; p2i_ptleft4: real mode: FNINIT across the end of the code segment, then interrupts (ptleft: the first one waited for ever). The words demanded are
; ours (the i5 was not asked).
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
; real mode: FNINIT that crosses the end of its 64 KB code segment (exception 13), then external interrupts, no division
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B01
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x44], 0x00009300
    mov edi, 0x2E000
    mov ecx, 0x100
    mov eax, 0x10000000 + (hnd - $$)
    rep stosd
    mov dword [0x2E000 + 0x20 * 4], 0x10000000 + (irq - $$)
    jmp 0x28:p16
BITS 16
p16:
    mov ax, 0x40
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    and eax, 0xFFFFFFDE
    mov cr0, eax
    jmp 0x1000:go
align 4
idr: dw 0x3FF
    dd 0x2E000
hnd:
    mov eax, 0xE0000001
    out DATA_PORT, eax
    mov ax, 0x1000
    mov ds, ax
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    sti
    mov cx, 3000                             ; time for an external interrupt (+fuzz_irq_period=300), no division anywhere
.w: dec cx
    jnz .w
    cli
    jmp near back
irq:
    push ax
    in al, 0x20
    pop ax
    iret
go: mov ax, 0x1000
    mov ds, ax
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    lidt [idr]
    fninit
    mov ax, 0x3F00
    mov es, ax
    mov dword [es:0x0FFC], 0xDB909090        ; NOP NOP NOP, FNINIT = DB E3: its second byte lies at 10000h
    mov dword [es:0x1000], 0x909090E3
    mov eax, 0xCA000001
    out DATA_PORT, eax
    jmp 0x3000:0xFFFC
back:
    mov eax, 0xCA000002
    out DATA_PORT, eax
    xor ax, ax
    mov ds, ax
    mov ss, ax
    mov esp, 0x7E00
    lidt [cs:ridt3]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp dword 0x08:dback
ridt3: dw 0x3FF
    dd 0
BITS 32
dback:
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x30000
    mov ds, ax
    mov es, ax

    mov al, 1
    out STATUS_PORT, al
    hlt
