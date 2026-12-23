; p2i_xferlim: near transfers whose target lies beyond the code segment's limit: the fault belongs to the transfer, which changes nothing (xferlim).
; The words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases a 1b 2e (hexadecimal): LOOP on itself leaves ECX
; decremented here.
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
; transfers whose target lies beyond the code segment's limit: the fault belongs to the transfer (nothing changed), not to the target
    jmp near body
G2  equ 0x24000
align 8
g2:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10
    dq 0                                    ; 18
    DESC CODE_BASE, 0x0FFFF, 0x9B, 0x4      ; 20 the limited one
    DESC CODE_BASE, 0x0FFFF, 0x9B, 0x0      ; 28 the same, 16-bit
g2_end:
g2d: dw g2_end - g2 - 1
    dd G2
gph:                                        ; error code, EIP, CS, EFLAGS
    push eax
    mov ax, 0x10
    mov ds, ax
    OUTR 0xFB00000D
    OUTR [esp + 4]                          ; the error code
    mov eax, [esp + 8]
    sub eax, [RESUME + 4]
    out DATA_PORT, eax                      ; EIP - the instruction
    movzx eax, word [esp + 12]
    out DATA_PORT, eax
    mov eax, [esp + 16]
    and eax, 0x4D5
    out DATA_PORT, eax
    lea eax, [esp + 20]
    sub eax, [RESUME + 8]                   ; ESP - the one before
    out DATA_PORT, eax
    OUTR ecx
    pop eax
    out DATA_PORT, eax
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x38000
    jmp dword [ss:RESUME]
%macro N 3+                                 ; selector, bytes behind the instruction still inside, the instruction (target: %%t)
    BEGIN
    mov dword [RESUME], %%n
    mov dword [RESUME + 4], %%i
    mov esp, 0x36000
    mov dword [G2 + %1], ((CODE_BASE & 0xFFFF) << 16) | ((%%e + %2 - 1 - $$) & 0xFFFF)
    mov dword [0x20000], %%e + 0x40
    mov dword [0x20004], 0x08
    mov dword [0x35FF8], 0x5A5A5A5A
    mov dword [0x35FFC], 0x5A5A5A5A
    mov ebx, %%e + 0x40
    mov ecx, 2
    mov eax, 0x1234
    cmp eax, eax
    push dword %1
    push dword %%i
    retf
%%i: %3
%%e: times 0x40 nop
    mov eax, 0xBAD
    out DATA_PORT, eax
%%n: OUTR [0x35FFC]
%endmacro
%macro PRE 4+                               ; the same with a stack prepared: %3 = its words' maker
    BEGIN
    mov dword [RESUME], %%n
    mov dword [RESUME + 4], %%i
    mov dword [G2 + %1], ((CODE_BASE & 0xFFFF) << 16) | ((%%e + %2 - 1 - $$) & 0xFFFF)
    mov esp, 0x36000
    mov ebx, %%e + 0x40
    %3
    mov [RESUME + 8], esp
    mov ecx, 2
    mov eax, 0x1234
    cmp eax, eax
    push dword %1
    push dword %%i
    retf
%%i: %4
%%e: times 0x40 nop
    mov eax, 0xBAD
    out DATA_PORT, eax
%%n:
%endmacro
body:
    mov esi, CODE_BASE + g2
    mov edi, G2
    mov ecx, (g2_end - g2) / 4
    rep movsd
    lgdt [cs:g2d]
    mov dword [CODE_BASE + idt + 0x68], 0x00080000 | (gph - $$)
    mov dword [CODE_BASE + idt + 0x6C], 0x00008E00
    mov dword [RESUME + 8], 0x36000
%assign L 0
%rep 2
    N 0x20, L, jmp near $ + 0x48
    N 0x20, L, jmp short $ + 0x42
    N 0x20, L, jmp ebx
    N 0x20, L, jmp dword [ds:0x20000]
    N 0x20, L, call $ + 0x48
    N 0x20, L, call ebx
    N 0x20, L, call dword [ds:0x20000]
    N 0x20, L, jz near $ + 0x48
    N 0x20, L, jz short $ + 0x42
    N 0x20, L, loop $ + 0x42
    N 0x20, L, a16 loop $ + 0x42
    N 0x20, L, loope $ + 0x42
    N 0x20, L, jmp 0x20:0xF000
    N 0x20, L, jmp far dword [ds:0x20000]
    N 0x20, L, call 0x20:0xF000
    PRE 0x20, L, push ebx, ret
    PRE 0x20, L, push ebx, ret 8
%assign L 1
%endrep
%macro P2 0
    push dword 0x20
    push ebx
%endmacro
%macro P3 0
    push dword 0x3002
    push dword 0x20
    push ebx
%endmacro
    PRE 0x20, 0, P2, retf
    PRE 0x20, 1, P2, retf 4
    PRE 0x20, 0, P3, iretd
    PRE 0x20, 1, P3, iretd
    ; 16-bit code
%macro N16 2+
    BEGIN
    mov dword [RESUME], %%n
    mov dword [RESUME + 4], %%i
    mov esp, 0x36000
    mov dword [RESUME + 8], 0x36000
    mov dword [G2 + 0x28], ((CODE_BASE & 0xFFFF) << 16) | ((%%e + %1 - 1 - $$) & 0xFFFF)
    mov dword [0x20000], %%e + 0x40
    mov ebx, %%e + 0x40
    mov ecx, 2
    cmp eax, eax
    push dword 0x28
    push dword %%i
    retf
BITS 16
%%i: %2
%%e: times 0x40 nop
BITS 32
    mov eax, 0xBAD
    out DATA_PORT, eax
%%n:
%endmacro
    N16 0, jmp near $ + 0x43
    N16 0, jmp short $ + 0x42
    N16 1, jmp bx
    N16 0, jmp ebx
    N16 1, call $ + 0x43
    N16 0, call bx
    N16 0, jz short $ + 0x42
    N16 1, loop $ + 0x42
    N16 0, jmp dword 0x28:0xF000
    N16 1, jmp 0x28:0xF000

    mov al, 1
    out STATUS_PORT, al
    hlt
