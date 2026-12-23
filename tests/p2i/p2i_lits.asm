; p2i_lits: every place of a constant and of a displacement in an instruction, of every size and sign, in cold code and from the cache (lits). The
; words demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_lits: every place of a constant and of a displacement in an instruction (2026-12-23, lits: the literals of the instruction in D2): each immediate's
; size and sign beside no displacement, one of 8, 16 and 32 bits, with and without SIB, 16- and 32-bit addresses; then the forms without a ModR/M byte:
; ENTER, far pointers, moffs, PUSH, RET n, near branches. All of it twice: cold code, then code in the cache. A word per instruction: registers and memory.
M    equ 0x00008000              ; the operands (below 64 KB for the 16-bit addresses)
SV   equ 0x00020700
PASS equ 0x00020704
    jmp near hl_go
hl_set:                          ; memory and registers as they are before each instruction
    cld
    mov edi, M - 0x20
    mov eax, 0x13579BDF
    mov ecx, 16
.a: stosd
    rol eax, 3
    add eax, 0x01020407
    loop .a
    mov dword [M + 0x100], 0x5A6B7C8D
    mov dword [M + 0x104], 0x0F1E2D3C
    mov eax, 0x8899AABB
    mov ebx, M
    mov ecx, 0x00C30003
    mov edx, 0x7E6D5C4B
    mov esi, 4
    mov edi, 8
    mov ebp, M + 0x10
    ret
hl_show:                         ; one word: the registers and the memory
    pushad
    xor eax, eax
    mov esi, esp
    mov ecx, 8
.r: rol eax, 5
    xor eax, [esi]
    add esi, 4
    loop .r
    mov esi, M - 0x20
    mov ecx, 16
.m: rol eax, 5
    xor eax, [esi]
    add esi, 4
    loop .m
    rol eax, 5
    xor eax, [M + 0x100]
    rol eax, 5
    xor eax, [M + 0x104]
    out DATA_PORT, eax
    popad
    ret
%macro T 1+
    call near hl_set
    %1
    call near hl_show
%endmacro
%macro ADDR 1+                   ; every kind of constant behind one address
    BEGIN
    T add byte [%1], 0x85
    T add word [%1], strict word 0x8765
    T add dword [%1], strict dword 0x87654321
    T add word [%1], strict byte -3
    T add dword [%1], strict byte -3
    T sub dword [%1], strict byte 0x71
    T mov byte [%1], 0xF1
    T mov word [%1], 0xF1E2
    T mov dword [%1], 0xF1E2D3C4
    T test dword [%1], 0x80000001
    T shl dword [%1], 5
    T rol word [%1], 9
    T imul eax, [%1], strict byte -7
    T imul eax, [%1], strict dword -70000
    T imul ax, [%1], strict byte -7
    T imul ax, [%1], strict word -700
    T shld dword [%1], edx, 7
    T shrd word [%1], dx, 3
    T bts dword [%1], 6
    T btc word [%1], 0x0B
    T inc dword [%1]
    T mov eax, [%1]
    T mov [%1], cx
    T movsx edx, byte [%1]
    T lea eax, [%1]
    T lea ax, [%1]
    T push dword [%1]
    pop eax
%endmacro
%macro REGS 0
    BEGIN
    T add cl, 0x85
    T add ch, 0x85
    T add cx, strict word 0x8765
    T add ecx, strict dword 0x87654321
    T add cx, strict byte -3
    T add ecx, strict byte -3
    T mov dh, 0xF1
    T mov dx, 0xF1E2
    T mov edx, 0xF1E2D3C4
    T add al, 0x85
    T add ax, 0x8765
    T add eax, strict dword 0x87654321
    T test al, 0x80
    T imul eax, edx, strict byte -7
    T imul eax, edx, strict dword -70000
    T imul ax, dx, strict byte -7
    T imul ax, dx, strict word -700
    T shld ecx, edx, 7
    T shrd cx, dx, 3
    T bts edx, 0x1E
    T aad 7
    T mov eax, cr0
    and eax, 0x8000001F
    T mov eax, cr3
    T db 0x0F, 0x01, 0xE1                ; smsw ecx
%endmacro
%macro PSH 1+                    ; what was pushed, and how far ESP went
    call near hl_set
    push dword 0x66554433
    push dword 0x22110099
    mov [SV], esp
    %1
    mov eax, [esp]
    mov ecx, esp
    sub ecx, [SV]
    mov esp, [SV]
    add esp, 8
    call near hl_show
%endmacro
%macro ENT 1+                    ; ENTER: the frame, its copies, both pointers
    call near hl_set
    push dword 0x66554433
    push dword 0x22110099
    mov ebp, esp
    push dword 0x77777777
    push dword 0x88888888
    mov [SV], esp
    %1
    mov eax, ebp
    mov ecx, esp
    mov edx, [ebp]
    mov ebx, [ebp - 4]
    mov esi, [ebp - 8]
    mov esp, [SV]
    add esp, 16
    mov ebp, 0
    sub eax, esp
    sub ecx, esp
    call near hl_show
%endmacro
hl_f1: mov eax, [esp + 4]
    ret 8
hl_f2: movzx eax, word [esp + 2]
    o16 ret 6
hl_f3: mov eax, [esp + 8]
    retf 4
hl_f4: movzx eax, word [esp + 4]
    o16 retf 4
hl_go:
    mov dword [PASS], 2
hl_pass:
    ADDR ebx
    ADDR ebx + 8
    ADDR ebx - 8
    ADDR dword ebx + 0x100
    ADDR dword ebx + 0x0C
    ADDR dword M + 4
    ADDR ebx + esi
    ADDR ebx + esi * 4 + 4
    ADDR dword ebx + esi * 2 - 0x10
    ADDR dword esi * 4 + M
    ADDR nosplit edi * 1 + M - 4
    ADDR ebp - 0x14
    ADDR ebp + edi * 2 - 0x0C
    ADDR bx
    ADDR bx + 8
    ADDR bx - 8
    ADDR word bx + 0x100
    ADDR bx + si
    ADDR word bx + si + 0xFFF0
    ADDR bp + di - 0x0C
    ADDR word M + 4
    REGS
    BEGIN
    PSH push strict byte -5
    PSH push strict dword 0x89ABCDEF
    PSH o16 push strict byte -5
    PSH o16 push strict word 0x89AB
    PSH push dword 0x7F
    ENT enter 0x20, 0
    ENT enter 0x8C, 1
    ENT enter 0x10, 2
    ENT o16 enter 0x10, 2
    ENT o16 enter 0x34, 0
    BEGIN
    T mov al, [dword M + 9]
    T mov ax, [dword M + 9]
    T mov eax, [dword M + 9]
    T a16 mov al, [word M + 9]
    T a16 mov ax, [word M + 9]
    T a16 mov eax, [word M + 9]
    T mov [dword M + 9], al
    T mov [dword M + 9], ax
    T mov [dword M + 9], eax
    T a16 mov [word M + 9], al
    T a16 mov [word M + 9], ax
    T a16 mov [word M + 9], eax
    BEGIN
    call near hl_set
    push dword 0x5555AAAA
    push dword 0x3333CCCC
    call near hl_f1
    call near hl_show
    call near hl_set
    push word 0x5AA5
    push word 0x3CC3
    push word 0x1FF1
    call word hl_f2
    call near hl_show
    call near hl_set
    push dword 0x5555AAAA
    call dword 0x08:hl_f3
    call near hl_show
    call near hl_set
    push dword 0x5555AAAA
    call word 0x08:hl_f4
    call near hl_show
    call near hl_set
    jmp dword 0x08:hl_la
    inc eax
hl_la: call near hl_show
    call near hl_set
    jmp word 0x08:hl_lb
    inc eax
hl_lb: call near hl_show
    BEGIN
    call near hl_set
    stc
    jc short hl_lc
    inc eax
hl_lc: jc near hl_ld
    inc ebx
hl_ld: jnc short hl_le
    inc ecx
hl_le: jnc near hl_lf
    inc edx
hl_lf: jc near word hl_lg
    inc esi
hl_lg: jmp short hl_lh
    inc edi
hl_lh: jmp near hl_li
    inc ebp
hl_li: jmp near word hl_lj
    inc eax
hl_lj: mov ecx, 5
hl_lk: add eax, 0x100
    loop hl_lk
    mov cx, 3
hl_ll: add ebx, 0x101
    a16 loop hl_ll
    jecxz hl_lm
    inc edx
hl_lm: call near hl_show
    dec dword [PASS]
    jnz near hl_pass

    mov al, 1
    out STATUS_PORT, al
    hlt
