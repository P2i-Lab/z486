; p2i_tsknul: the null descriptor of the GDT at a switch to a task without an LDT, by JMP, CALL, IRET and INT: nothing may write it (7E6). The words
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
; the null descriptor (entry 0 of the GDT) before and after a task switch to a task without an LDT (selector 0), by JMP, CALL and IRET, INT; then with an LDT
; words: the two double words of the entry, before, in the new task, after the way back
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
VR  equ 0x2F800
TA  equ 0x40000
TB  equ 0x42000
align 8
g2: dd 0x11112222, 0x33334444               ; 00: free for data, a processor never reads it
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC TA, 0x67, 0x89, 0x0                ; 18
    DESC TB, 0x67, 0x89, 0x0                ; 20
    DESC 0x44000, 0x1F, 0x82, 0x0           ; 28 LDT
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x3FF
    dd ID
%macro SAYE 0
    out DATA_PORT, eax
%endmacro
show: mov eax, [dword GD]
    SAYE
    mov eax, [dword GD + 4]
    SAYE
    ret
tb: call show
    cmp dword [VR], 0
    jne .j
    iretd
    jmp short tb
.j: jmp 0x18:0
    jmp short tb
step:                                       ; EAX = the LDT of both
    mov [TA + 0x60], eax
    mov [TB + 0x60], eax
    lldt ax
    mov dword [GD], 0x11112222
    mov dword [GD + 4], 0x33334444
    jmp near show
body:
    mov ax, 0x10
    mov es, ax
    mov esi, CODE_BASE + g2
    mov edi, GD
    mov ecx, (g2e - g2) / 4
    rep movsd
    mov edi, ID
    mov ecx, 0x100
    xor eax, eax
    rep stosd
    mov dword [ID + 0x42 * 8], 0x200000
    mov dword [ID + 0x42 * 8 + 4], 0x8500
    mov edi, TA
    mov ecx, 0x1400
    rep stosd
    mov eax, cr3
    mov [TA + 0x1C], eax
    mov [TB + 0x1C], eax
    mov dword [TA + 0x64], 0x680000
    mov dword [TB + 0x64], 0x680000
    mov dword [TB + 0x20], tb - $$
    mov dword [TB + 0x24], 2
    mov dword [TB + 0x38], 0x36000
    mov dword [TB + 0x4C], 0x08
    mov eax, 0x10
    mov [TB + 0x48], eax
    mov [TB + 0x50], eax
    mov [TB + 0x54], eax
    mov [TB + 0x58], eax
    mov [TB + 0x5C], eax
    lgdt [cs:gd2]
    lidt [cs:id2]
    mov ax, 0x18
    ltr ax
    mov esp, 0x38000
%macro ONE 3+                                ; the LDT, the way back, the way in
    BEGIN
    mov eax, %1
    call step
    mov dword [VR], %2
    %3
    call show
%endmacro
    ONE 0, 1, jmp 0x20:0                    ; 1
    ONE 0, 0, call 0x20:0                   ; 2
    ONE 0, 0, int 0x42                      ; 3
    ONE 0x28, 1, jmp 0x20:0                 ; 4 with an LDT
    ONE 0x28, 0, call 0x20:0                ; 5
    BEGIN                                   ; 6 loads of a null selector
    mov eax, 0
    call step
    xor eax, eax
    mov es, ax
    mov fs, ax
    push eax
    pop gs
    lldt ax
    lar ebx, ax
    verr ax
    call show
    mov ax, 0x10
    mov es, ax

    mov al, 1
    out STATUS_PORT, al
    hlt
