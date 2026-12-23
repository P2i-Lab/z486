; p2i_xferlim3: control transfers whose target lies beyond the code segment's limit, 16 and 32 bits (xferlim). The words demanded are a real Intel
; processor's (i5, /dev/kvm).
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
; control transfers whose target lies beyond the limit of the code segment
INSN    equ 0x00020408
STK     equ 0x00037000
TSSA    equ 0x0002E000
%macro SETG 4                   ; linear address, selector, offset, access byte
    mov eax, %3
    mov [%1], ax
    mov word [%1 + 2], %2
    mov word [%1 + 4], (%4) << 8
    shr eax, 16
    mov [%1 + 6], ax
%endmacro
%macro STUBH 2                  ; vector, has an error code
h%1:
%if %2 == 0
    push dword 0
%endif
    push dword %1
    jmp near hcommon
%endmacro
    jmp near ya_go
    STUBH 1, 0
    STUBH 6, 0
    STUBH 8, 1
    STUBH 10, 1
    STUBH 11, 1
    STUBH 12, 1
    STUBH 13, 1
    STUBH 14, 1
hcommon:                        ; [ebp] vector, error code, EIP, CS, EFLAGS
    mov ebp, esp
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov eax, [ebp]
    or eax, 0xFA000000
    out DATA_PORT, eax
    mov eax, [ebp + 4]
    out DATA_PORT, eax
    mov eax, [ebp + 8]
    sub eax, [INSN]
    out DATA_PORT, eax          ; EIP - the instruction
    movzx eax, word [ebp + 12]
    out DATA_PORT, eax          ; CS
    lea eax, [ebp + 20]
    sub eax, STK
    out DATA_PORT, eax          ; ESP when the fault was taken - STK
    mov eax, [STK - 4]
    out DATA_PORT, eax          ; the slot below STK
    mov esp, 0x38000
    jmp dword [RESUME]
%macro PRE 0
    BEGIN
    mov dword [RESUME], %%next
    mov esp, STK
    mov dword [STK - 4], 0x5A5A5A5A
    mov dword [STK - 8], 0x5A5A5A5A
    mov ecx, beyond
    mov edx, PTRS
    xor ebx, ebx
    %define NXT %%next
%endmacro
%macro LCASE 2                  ; setup, the instruction (in the segment 28h)
    PRE
    mov dword [INSN], %%ins
    jmp dword 0x28:%%in
%%in:
    %1
%%ins:
    %2
    mov eax, 0x0000600D
    out DATA_PORT, eax
    jmp dword 0x08:NXT
NXT:
%endmacro
%macro NONE 0
%endmacro
%macro FCASE 2                  ; the same from the flat segment
    PRE
    mov dword [INSN], %%ins
    %1
%%ins:
    %2
    mov eax, 0x0000600D
    out DATA_PORT, eax
NXT:
%endmacro
%macro ECASE 2                  ; an instruction at the end of the segment 28h
    PRE
    mov dword [INSN], %2
    %1
    jmp dword 0x28:%2
NXT:
%endmacro
%define PTRS 0x00020600
%macro P1 0
    push ecx
%endmacro
%macro P2 0
    push dword 0x28
    push ecx
%endmacro
%macro P3 0
    pushfd
    push dword 0x28
    push ecx
%endmacro
%macro P4 0                     ; an outer level
    push dword 0x43
    push dword 0x36000
    push dword 0x3B
    push ecx
%endmacro
%macro P5 0
    push dword 0x43
    push dword 0x36000
    push dword 2
    push dword 0x3B
    push ecx
%endmacro
%macro Z1 0
    xor eax, eax
%endmacro
%macro Z0 0
    xor eax, eax
    inc eax
%endmacro
%macro C1 0
    mov ecx, 2
%endmacro
%macro C0 0
    xor ecx, ecx
%endmacro
ya_go:
    SETG CODE_BASE + idt + 1 * 8, 0x08, h1, 0x8E
    SETG CODE_BASE + idt + 6 * 8, 0x08, h6, 0x8E
    SETG CODE_BASE + idt + 8 * 8, 0x08, h8, 0x8E
    SETG CODE_BASE + idt + 10 * 8, 0x08, h10, 0x8E
    SETG CODE_BASE + idt + 11 * 8, 0x08, h11, 0x8E
    SETG CODE_BASE + idt + 12 * 8, 0x08, h12, 0x8E
    SETG CODE_BASE + idt + 13 * 8, 0x08, h13, 0x8E
    SETG CODE_BASE + idt + 14 * 8, 0x08, h14, 0x8E
    mov eax, limend - 1                     ; 28: ring-0 code, limit: up to limend
    mov [CODE_BASE + gdt + 0x28], ax
    mov dword [CODE_BASE + gdt + 0x2A], 0x9B010000
    shr eax, 16
    or al, 0x40
    mov ah, 0
    mov [CODE_BASE + gdt + 0x2E], ax
    mov eax, [CODE_BASE + gdt + 0x28]       ; 38: the same for ring 3
    mov edx, [CODE_BASE + gdt + 0x2C]
    or dh, 0x60
    mov [CODE_BASE + gdt + 0x38], eax
    mov [CODE_BASE + gdt + 0x3C], edx
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF      ; 40: flat data, ring 3
    mov dword [CODE_BASE + gdt + 0x44], 0x00CFF300
    mov dword [CODE_BASE + gdt + 0x48], ((TSSA & 0xFFFF) << 16) | 0x67
    mov dword [CODE_BASE + gdt + 0x4C], 0x00008900 | (TSSA >> 16)
    mov dword [TSSA + 4], 0x35000
    mov dword [TSSA + 8], 0x10
    mov ax, 0x48
    ltr ax
    mov dword [PTRS], beyond
    mov dword [PTRS + 4], 0x28
    LCASE NONE, {jmp near beyond}           ; 1
    ECASE NONE, e_jmps                      ; 2
    LCASE Z1, {jz near beyond}              ; 3
    LCASE Z0, {jz near beyond}              ; 4 not taken
    ECASE Z1, e_jz                          ; 5
    ECASE C1, e_loop                        ; 6
    ECASE C0, e_jecxz                       ; 7
    LCASE NONE, {jmp ecx}                   ; 8
    LCASE NONE, {jmp [edx]}                 ; 9
    LCASE NONE, {call near beyond}          ; 10
    LCASE NONE, {call ecx}                  ; 11
    LCASE NONE, {call [edx]}                ; 12
    LCASE P1, {ret}                         ; 13
    LCASE P1, {ret 8}                       ; 14
    LCASE NONE, {jmp dword 0x28:beyond}     ; 15
    LCASE NONE, {call dword 0x28:beyond}    ; 16
    FCASE NONE, {jmp dword 0x28:beyond}     ; 17
    FCASE NONE, {call dword 0x28:beyond}    ; 18
    FCASE NONE, {jmp far [edx]}             ; 19
    FCASE NONE, {call far [edx]}            ; 20
    FCASE P2, {retf}                        ; 21
    FCASE P2, {retf 8}                      ; 22
    FCASE P3, {iretd}                       ; 23
    FCASE P4, {retf}                        ; 24 to ring 3
    FCASE P5, {iretd}                       ; 25
    SETG CODE_BASE + gdt + 0x30, 0x28, beyond, 0x8C
    FCASE NONE, {call dword 0x30:0}         ; 26 call gate
    FCASE NONE, {jmp dword 0x30:0}          ; 27
    SETG CODE_BASE + idt + 0x30 * 8, 0x28, beyond, 0x8E
    FCASE NONE, {int 0x30}                  ; 28 INT n
    SETG CODE_BASE + idt + 6 * 8, 0x28, beyond, 0x8E
    FCASE NONE, {ud2}                       ; 29 an exception whose gate leads beyond
    SETG CODE_BASE + idt + 6 * 8, 0x08, h6, 0x8E
    ; the last byte of the segment, and an instruction that ends beyond it
    LCASE NONE, {jmp near e_last}           ; 30
    LCASE NONE, {jmp near word beyond}       ; 31
    LCASE NONE, {call near word beyond}      ; 32
    SETG CODE_BASE + gdt + 0x30, 0x50, 0, 0x8C
    FCASE NONE, {call dword 0x30:0}         ; 33 a gate to a selector past the GDT: the error code's EXT bit
    jmp near ya_end
e_jmps: jmp short beyond
e_jz:   jz short beyond
e_loop: loop beyond
e_jecxz: jecxz beyond
e_last: db 0xEB                             ; the first byte of a JMP: its second one is beyond the limit
limend:
beyond:
    db 0x00
    mov eax, 0xBAD0BAD0
    out DATA_PORT, eax
    hlt
ya_end:

    mov al, 1
    out STATUS_PORT, al
    hlt
