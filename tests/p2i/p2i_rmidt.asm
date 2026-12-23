; p2i_rmidt: real mode, an interrupt whose vector lies beyond the IDT's limit: a double fault on a 486 (rmidt). The words demanded are ours; those of
; a real Intel processor (i5, /dev/kvm) differ in cases 3 5 6 7 8 9 b d (hexadecimal): a later processor raises vector 13 there, and vector 8 only
; when 13 lies beyond too.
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
; real mode: an interrupt whose vector lies past the IDT's limit (a 486: double fault, vector 8; a later processor: vector 13)
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF        ; 28: 16-bit code, this program
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B01
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF        ; 40: 16-bit data, base 0
    mov dword [CODE_BASE + gdt + 0x44], 0x00009300
    mov esi, cr0
    mov eax, [0]                            ; the page directory's first entry: the vectors' table overwrites it
    mov [0x7030], eax
    mov ax, 0x40
    mov ss, ax
    mov esp, 0x8000
    mov ds, ax
    mov es, ax
    jmp dword 0x28:dp16
BITS 16
dp16:
    mov eax, esi
    and eax, 0x7FFFFFFF
    mov cr0, eax
    and eax, 0xFFFFFFFE
    mov cr0, eax
    jmp 0x1000:drm
drm:
    xor ax, ax
    mov ss, ax
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov cx, 256                             ; every vector: the same handler behind a stub that says which
    xor di, di
    mov ax, rstubs
dv: mov [di], ax
    mov word [di + 2], 0x1000
    add ax, 4
    add di, 4
    loop dv
%assign rl 0
%macro RL 2+                                ; the IDT's limit, the instruction
%assign rl rl + 1
    mov eax, 0xCA000000 + rl
    out DATA_PORT, eax
    mov word [0x7010], %1
    mov dword [0x7012], 0
    lidt [0x7010]
    mov sp, 0x7E00
    mov word [0x7020], %%n
    push word 0x0AD7                        ; every flag but IF, TF
    popf
%%i:
    %2
%%n:
    mov eax, 0xFA0000AA
    out DATA_PORT, eax
%endmacro
    RL 0x3FF, int 0x20                      ; 1
    RL 0x7F, int 0x1F                       ; 2: the last byte within the limit
    RL 0x7F, int 0x20                       ; 3: beyond
    RL 0x83, int 0x20
    RL 0x82, int 0x20                       ; 5: its last byte beyond
    RL 0x81, int 0x20
    RL 0x80, int 0x20
    RL 0x82, int 0x21                       ; 8
    RL 0x37, int 0x10
    RL 0x5F, into                           ; A: vector 4, within
    RL 0x37, int 0xFF
    RL 0x37, db 0xCD, 0x03                  ; C: within
    RL 0x37, int 0x0E
    RL 0x37, int 0x0D                       ; E: the last one within
    RL 0x33, int 0x0D                       ; F
    RL 0x37, mov ax, [0xFFFF]               ; 10: vector 13, within
    RL 0x33, mov ax, [0xFFFF]               ; 11: vector 13 beyond, met as a fault
    RL 0x3FF, mov ax, [0xFFFF]
    RL 0x23, ud2                            ; 13: vector 6 within
    RL 0x23, mov ax, [0xFFFF]
    RL 0x23, int 0x09                       ; 15: vector 8 is the last one within
    RL 0x26, int 0x09
    RL 0x23, int 0x08                       ; 17
    RL 0x3FF, ud2
    mov eax, [0x7030]
    mov [0], eax
    lidt [cs:ridt3]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp dword 0x08:dback
ridt3: dw 0x3FF
    dd 0
align 4
rstubs:
%rep 256
    call near rcom
    nop
%endrep
rcom:                                       ; the vector, the frame: IP against the instruction's end, CS, flags, SP at the entry
    pop ax
    sub ax, rstubs + 3
    shr ax, 2
    movzx eax, ax
    or eax, 0xFA000000
    out DATA_PORT, eax
    movzx eax, sp
    out DATA_PORT, eax
    pop ax
    sub ax, [ss:0x7020]
    movzx eax, ax
    out DATA_PORT, eax
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    jmp near [ss:0x7020]
BITS 32
dback:
    mov cr0, esi
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, 0x38000
    lidt [CODE_BASE + idt_desc]

    mov al, 1
    out STATUS_PORT, al
    hlt
