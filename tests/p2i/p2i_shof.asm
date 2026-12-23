; p2i_shof: OF behind shifts and rotates by more than one, read by JL, JLE, JG and PUSHF (shof). The words demanded are ours; those of a real Intel
; processor (i5, /dev/kvm) differ in cases 2 a b e (hexadecimal): OF is undefined there: ours is the 386's (its captures), a later processor's is that
; of a shift by one.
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
    jmp near fa_go
; EBX = flags (& 8D5h) | 10000h if JL, 20000h if JLE, 40000h if JG taken, from the flags on entry
fa_cond:
    pushfd
    pop ebx
    push ebx
    and ebx, 0x8D5
    popfd
    jnl .a
    lea ebx, [ebx + 0x10000]
.a: jnle .b
    lea ebx, [ebx + 0x20000]
.b: jng .c
    lea ebx, [ebx + 0x40000]
.c: ret
fa_go:
    BEGIN                           ; 1: fixed point, 3.0 * 2.0: IMUL one operand, SHRD 16, signed jump
    mov eax, 0x00030000
    mov ecx, 0x00020000
    imul ecx
    shrd eax, edx, 16
    call fa_cond
    OUTR ebx
    OUTR eax
    BEGIN                           ; 2: 3.0 * 1.0
    mov eax, 0x00030000
    mov ecx, 0x00010000
    imul ecx
    shrd eax, edx, 16
    call fa_cond
    OUTR ebx
    OUTR eax
    BEGIN                           ; 3: IMUL two operands with overflow (100h * 1234567h), SAR 16, signed jump
    mov eax, 0x01234567
    mov ecx, 0x00000100
    imul eax, ecx
    sar eax, 16
    call fa_cond
    OUTR ebx
    OUTR eax
    BEGIN                           ; 4: the same, SAR by CL
    mov eax, 0x01234567
    mov ecx, 0x00000110
    imul eax, ecx
    sar eax, cl
    call fa_cond
    OUTR ebx
    OUTR eax
    BEGIN                           ; 5: IMUL one operand, SAR EDX, 4
    mov eax, 0x7FFFFFFF
    mov ecx, 0x00001000
    imul ecx
    sar edx, 4
    call fa_cond
    OUTR ebx
    OUTR edx
    BEGIN                           ; 6: MUL (high half not zero: OF = 1), SHR EDX, 2
    mov eax, 0xFFFFFFFF
    mov ecx, 0x00001000
    mul ecx
    shr edx, 2
    call fa_cond
    OUTR ebx
    OUTR edx
    BEGIN                           ; 7: ADD with overflow, SAR 8
    mov eax, 0x7FFFFFFF
    add eax, 0x00010000
    sar eax, 8
    call fa_cond
    OUTR ebx
    OUTR eax
    BEGIN                           ; 8: MUL, SHL EAX, 2 of a small number
    mov eax, 0x80000000
    mov ecx, 2
    mul ecx
    mov eax, 5
    shl eax, 2
    call fa_cond
    OUTR ebx
    OUTR eax
    BEGIN                           ; 9: MUL, SHLD EDX, EAX, 16
    mov eax, 0x00030000
    mov ecx, 0x00020000
    mul ecx
    shld edx, eax, 16
    call fa_cond
    OUTR ebx
    OUTR edx
    BEGIN                           ; 10: CMP with overflow (80000000 - 1), SAR memory by 3
    mov dword [0x24100], 0x00001234
    mov eax, 0x80000000
    cmp eax, 1
    sar dword [0x24100], 3
    call fa_cond
    OUTR ebx
    OUTR dword [0x24100]
    BEGIN                           ; 11: the flags themselves: OF = 1 before SAR EAX, 5 / SHR / ROR / RCR / SHL / SHRD / SHLD, OF = 0 before SHL
%macro FAF 3
    mov eax, %2
    mov edx, 0
    push dword %3
    popfd
    %1
    pushfd
    pop ebx
    and ebx, 0x8D5
    OUTR ebx
%endmacro
    FAF {sar eax, 5}, 0x1234, 0x802
    FAF {shr eax, 5}, 0x1234, 0x802
    FAF {ror eax, 5}, 0x1240, 0x802
    FAF {rcr eax, 5}, 0x1240, 0x802
    FAF {shl eax, 5}, 0x1234, 0x802
    FAF {shrd eax, edx, 5}, 0x1234, 0x802
    FAF {shld eax, edx, 5}, 0x1234, 0x802
    FAF {shl eax, 5}, 0x02000000, 0x2
    FAF {rol eax, 5}, 0x1234, 0x802
    FAF {rcl eax, 5}, 0x1234, 0x802
    BEGIN                           ; 12: SAL (/6) by 1: OF must be CF ^ sign; D1 /6, C1 /6 01, D3 /6 with CL = 1, D0 /6; each with OF 0 and 1 before
    FAF {db 0xD1, 0xF0}, 0x40000000, 0x2
    FAF {db 0xD1, 0xF0}, 0x00000001, 0x802
    FAF {db 0xD1, 0xF0}, 0xC0000000, 0x802
    FAF {db 0xD1, 0xF0}, 0x80000000, 0x2
    FAF {db 0xC1, 0xF0, 1}, 0x40000000, 0x2
    FAF {db 0xC1, 0xF0, 1}, 0x00000001, 0x802
    mov ecx, 1
    FAF {db 0xD3, 0xF0}, 0x40000000, 0x2
    FAF {db 0xD0, 0xF0}, 0x00000040, 0x2
    FAF {db 0x66, 0xD1, 0xF0}, 0x00004000, 0x2
    FAF {shl eax, 1}, 0x40000000, 0x2
    BEGIN                           ; 13: SAL (/6) by 1 in memory
    mov dword [0x24100], 0x40000000
    push dword 2
    popfd
    db 0xD1, 0x35
    dd 0x24100
    pushfd
    pop ebx
    and ebx, 0x8D5
    OUTR ebx
    OUTR dword [0x24100]
    BEGIN                           ; 14: BSWAP with a 16-bit operand size
    mov ecx, 0x89ABCDEF
    db 0x66, 0x0F, 0xC9
    OUTR ecx
    mov ecx, 0x89ABCDEF
    bswap ecx
    OUTR ecx
    BEGIN                           ; 15: JO / SETO behind the shift at once: IMUL overflow, SAR 16, JO
    mov eax, 0x01234567
    mov ecx, 0x00000100
    imul eax, ecx
    sar eax, 16
    jo .o1
    mov ebx, 0
    jmp short .o2
.o1: mov ebx, 1
.o2: OUTR ebx
    mov eax, 0x01234567
    imul eax, ecx
    sar eax, 16
    jl .o3
    mov ebx, 0
    jmp short .o4
.o3: mov ebx, 1
.o4: OUTR ebx
    mov eax, 0x01234567
    imul eax, ecx
    sar eax, 16
    setl bl
    movzx ebx, bl
    OUTR ebx

    mov al, 1
    out STATUS_PORT, al
    hlt
