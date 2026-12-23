; p2i_pfgp: an instruction, or a transfer's target, beyond the code segment's limit right behind a store that still waits for its page (pfgp). The
; words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 11 27 3d 3e 53 69 ed (hexadecimal): LOOP leaves ECX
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
; an instruction, or a transfer's target, beyond the code segment's limit, right behind a store that still waits for its page
    jmp near body
G2  equ 0x24000
WP  equ 0x2A000
TGT equ 0x50
align 8
g2:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10
    dq 0                                    ; 18
    DESC CODE_BASE, 0x0FFFF, 0x9B, 0x4      ; 20 the limited one
g2_end:
g2d: dw g2_end - g2 - 1
    dd G2
gph: push dword 0xFB00000D
    jmp short fh
ssh: push dword 0xFB00000C
    jmp short fh
pfh: push dword 0xFB00000E
fh: push eax                                ; EAX, vector, error code, EIP, CS, EFLAGS, the stack before
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    OUTR [esp + 4]
    OUTR [esp + 8]
    mov eax, [esp + 12]
    sub eax, [RESUME + 4]
    out DATA_PORT, eax                      ; EIP - the store
    movzx eax, word [esp + 16]
    out DATA_PORT, eax
    mov eax, [esp + 20]
    and eax, 0x4D5
    out DATA_PORT, eax
    lea eax, [esp + 24]
    out DATA_PORT, eax
    cmp byte [esp + 4], 0x0E
    jne .k
    mov eax, cr2
    out DATA_PORT, eax
.k: pop eax
    jmp near wend
wpre:                                       ; EAX the store's address, EDX the limit, ECX the page's entry
    mov [RESUME + 4], eax
    mov word [G2 + 0x20], dx
    lea ebx, [edx + TGT]
    mov [0x20000], ebx
    mov dword [0x20004], 0x20
    mov dword [0x20010], 0x77777777
    mov edi, WP
    mov dword [edi], 0x11111111
    mov dword [edi + 4], 0x22222222
    mov dword [edi + 0xFC], 0x33333333
    mov dword [edi + 0xFFC], 0x44444444
    mov dword [edi + 0x1000], 0x55555555
    mov [PTAB + (WP >> 12) * 4], ecx
    mov dword [PTAB + (WP >> 12) * 4 + 4], (WP + 0x1000) | 7
    mov esp, 0x36000
    push dword 0
    push ebx                                ; (a target for RET)
    push dword 0x20
    push eax
    fninit
    fld1
    mov ecx, cr3
    mov cr3, ecx
    mov ecx, 2
    mov edx, 0x55AA0000
    mov eax, 0x1234
    cmp eax, eax
    retf
wend:
    mov dword [PTAB + (WP >> 12) * 4], WP | 7
    mov ebx, cr3
    mov cr3, ebx
    mov bx, 0x10
    mov ss, bx
    mov esp, 0x38000
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    OUTR ecx
    mov eax, [WP]
    out DATA_PORT, eax
    mov eax, [WP + 4]
    out DATA_PORT, eax
    mov eax, [WP + 0xFC]
    out DATA_PORT, eax
    mov eax, [WP + 0xFFC]
    out DATA_PORT, eax
    mov eax, [WP + 0x1000]
    out DATA_PORT, eax
    mov eax, [0x20010]
    out DATA_PORT, eax
    jmp dword [ss:RESUME]
%macro W 4+                                 ; bytes of the second instruction inside, the page's entry, the store, the second instruction
    BEGIN
    mov dword [RESUME], %%n
    mov eax, %%s
    mov edx, (%%i + %1 - 1 - $$)
    mov ecx, WP | %2
    jmp near wpre
%%s: %3
%%i: %4
%%e: times 0x60 nop
    mov eax, 0xBAD
    out DATA_PORT, eax
    jmp near wend
%%n:
%endmacro
%macro SPUSH 0
    mov esp, WP + 0x100
    push eax
%endmacro
%macro SPUSH2 0
    mov esp, WP + 2 + 0x1000
    push eax
%endmacro
%macro SECS 2+                              ; the page's entry, the store
    W 0, %1, {%2}, inc eax
    W 1, %1, {%2}, add edx, eax
    W 0, %1, {%2}, mov edx, [ds:0x20000]
    W 2, %1, {%2}, mov edx, [ds:0x20000]
    W 0, %1, {%2}, mov [ds:0x20010], edx
    W 3, %1, {%2}, add [ds:0x20010], eax
    W 0, %1, {%2}, push edx
    W 0, %1, {%2}, fst dword [ds:0x20010]
    W 5, %1, {%2}, jmp near $ + 0x58
    W 2, %1, {%2}, jmp short $ + 0x5A
    W 2, %1, {%2}, jmp ebx
    W 6, %1, {%2}, jmp dword [ds:0x20000]
    W 5, %1, {%2}, call $ + 0x58
    W 2, %1, {%2}, call ebx
    W 6, %1, {%2}, jz near $ + 0x58
    W 2, %1, {%2}, jz short $ + 0x5A
    W 2, %1, {%2}, loop $ + 0x5A
    W 1, %1, {%2}, ret
    W 7, %1, {%2}, jmp 0x20:0xF000
    W 6, %1, {%2}, jmp far dword [ds:0x20000]
    W 2, %1, {%2}, ud2
    W 2, %1, {%2}, int 0x30
%endmacro
body:
    mov esi, CODE_BASE + g2
    mov edi, G2
    mov ecx, (g2_end - g2) / 4
    rep movsd
    lgdt [cs:g2d]
    mov dword [CODE_BASE + idt + 0x60], 0x00080000 | (ssh - $$)
    mov dword [CODE_BASE + idt + 0x64], 0x00008E00
    mov dword [CODE_BASE + idt + 0x68], 0x00080000 | (gph - $$)
    mov dword [CODE_BASE + idt + 0x6C], 0x00008E00
    mov dword [CODE_BASE + idt + 0x70], 0x00080000 | (pfh - $$)
    mov dword [CODE_BASE + idt + 0x74], 0x00008E00
    mov eax, cr0
    or eax, 0x10000                         ; WP: level 0 may not write a read-only page
    mov cr0, eax
    SECS 0x07, mov [ds:WP], eax
    SECS 0x07, mov [ds:WP + 0x0FFE], eax
    SECS 0x07, SPUSH
    SECS 0x07, add [ds:WP], eax
    SECS 0x07, fst dword [ds:WP]
    SECS 0x05, mov [ds:WP], eax
    SECS 0x05, add [ds:WP], eax
    SECS 0x05, or dword [ds:WP], 0x55
    SECS 0x05, mov [ds:WP + 0x0FFE], eax
    SECS 0x06, mov [ds:WP + 1], eax
    SECS 0x67, mov [ds:WP + 1], eax
    lgdt [cs:gdt_desc]

    mov al, 1
    out STATUS_PORT, al
    hlt
