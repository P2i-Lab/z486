; p2i_rmsh: real mode, an interrupt with the IDT's limit so low that vector 8 lies beyond it too: shutdown (rmidt). The words demanded are a real
; Intel processor's (i5, /dev/kvm).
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
; real mode, LIDT with a limit of 0 and INT 3: the double fault has no vector either: a shutdown (the way to reset a PC)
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
    mov eax, 0xCA000001
    out DATA_PORT, eax
    mov word [0x7010], 0x23                 ; the double fault's vector (8) is the last one within: vector 9 comes there
    mov dword [0x7012], 0
    lidt [0x7010]
    mov sp, 0x7E00
    mov word [0x7020], dfok
    int 0x09
dfok:
    mov eax, 0xCA000002
    out DATA_PORT, eax
    mov word [0x7010], 0                    ; no vector at all: the processor stops, the board resets it
    lidt [0x7010]
    int3
    mov eax, 0xBAD00000                     ; never
    out DATA_PORT, eax
    mov al, 2
    out STATUS_PORT, al
    hlt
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

    mov al, 1
    out STATUS_PORT, al
    hlt
