; p2i_ivsrc: every microcode word that takes its address from another source: strings, far transfers, frames (ivsrc). The words demanded are a real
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
; lv12_i1 (lv12_geni.py)
    jmp near lbody
IVT equ 0x2E000
GN  equ 0x2C000
TK  equ 0x39F90
align 8
gn: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10
    DESC 0x48000, 0xFFFFF, 0x93, 0xC        ; 18
gne:
gnd: dw gne - gn - 1
    dd GN
ind: dw 0x41 * 8 - 1
    dd IVT
hint: inc dword [ss:TK]
    iretd
hflt: mov ax, 0x10
    mov ds, ax
    mov eax, 0xFA00F000
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    pop eax
    sub eax, [TK + 4]
    out DATA_PORT, eax
    mov esp, 0x37000
    sti
    jmp near lret
; a pattern in both places: AL..: the source 41000h, the destination 48800h, 512 bytes each, equal
fill: mov ax, 0x10
    mov ds, ax
    mov es, ax
    cld
    mov ecx, 128
    mov edi, 0x48800
    mov ebx, 0x48400
.a: mov eax, ecx
    imul eax, eax, 0x01234567
    mov [edi], eax
    mov [ebx], eax
    add edi, 4
    add ebx, 4
    dec ecx
    jnz .a
    ret
show: pushfd
    push eax
    push ecx
    push esi
    push edi
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    cld
    pop eax
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    pop eax
    and eax, 0xCD5
    out DATA_PORT, eax
    xor eax, eax
    mov esi, 0x487F0
    mov ecx, 0x88
.a: rol eax, 3
    add eax, [esi]
    add esi, 4
    dec ecx
    jnz .a
    out DATA_PORT, eax
    ret
lbody:
    cld
    mov esi, CODE_BASE + gn
    mov edi, GN
    mov ecx, (gne - gn) / 4
    rep movsd
    mov edi, IVT
    mov ecx, 0x41
.i: mov dword [edi], 0x00080000 + hflt
    mov dword [edi + 4], 0x00008E00
    add edi, 8
    dec ecx
    jnz .i
    mov dword [IVT + 0x40 * 8], 0x00080000 + hint
    mov dword [IVT + 2 * 8], 0x00080000 + hint
    lgdt [cs:gnd]
    lidt [cs:ind]
    mov esp, 0x37000
    mov dword [TK], 0
    mov eax, 0x40
    out 0xF4, al
    mov dword [TK + 8], 0
    sti
    ; 1
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsb
    call show
    ; 2
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsb
    call show
    ; 3
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsb
    call show
    ; 4
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsb
    call show
    ; 5
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep movsb
    call show
    ; 6
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep movsb
    call show
    ; 7
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x15
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repne scasb
    call show
    ; 8
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep stosb
    call show
    ; 9
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep lodsb
    call show
    ; 10
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    movsb
    call show
    ; 11
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    cmpsb
    call show
    ; 12
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    scasb
    call show
    ; 13
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    stosb
    call show
    ; 14
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    lodsb
    call show
    ; 15
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x13
    mov byte [0x48409], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsb
    call show
    ; 16
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x1
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsb
    call show
    ; 17
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsw
    call show
    ; 18
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsw
    call show
    ; 19
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsw
    call show
    ; 20
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsw
    call show
    ; 21
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep movsw
    call show
    ; 22
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep movsw
    call show
    ; 23
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x15
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repne scasw
    call show
    ; 24
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep stosw
    call show
    ; 25
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep lodsw
    call show
    ; 26
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    movsw
    call show
    ; 27
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    cmpsw
    call show
    ; 28
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    scasw
    call show
    ; 29
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    stosw
    call show
    ; 30
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    lodsw
    call show
    ; 31
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x13
    mov byte [0x48412], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsw
    call show
    ; 32
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x1
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsw
    call show
    ; 33
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsd
    call show
    ; 34
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsd
    call show
    ; 35
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsd
    call show
    ; 36
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsd
    call show
    ; 37
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep movsd
    call show
    ; 38
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep movsd
    call show
    ; 39
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x15
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repne scasd
    call show
    ; 40
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep stosd
    call show
    ; 41
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    rep lodsd
    call show
    ; 42
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    movsd
    call show
    ; 43
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    cmpsd
    call show
    ; 44
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    scasd
    call show
    ; 45
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    stosd
    call show
    ; 46
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    lodsd
    call show
    ; 47
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x13
    mov byte [0x48424], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsd
    call show
    ; 48
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x1
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    repe cmpsd
    call show
    ; 49
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsb
    call show
    ; 50
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsb
    call show
    ; 51
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsb
    call show
    ; 52
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsb
    call show
    ; 53
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep movsb
    call show
    ; 54
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep movsb
    call show
    ; 55
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770015
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repne scasb
    call show
    ; 56
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep stosb
    call show
    ; 57
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep lodsb
    call show
    ; 58
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 movsb
    call show
    ; 59
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 cmpsb
    call show
    ; 60
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 scasb
    call show
    ; 61
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 stosb
    call show
    ; 62
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 lodsb
    call show
    ; 63
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770013
    mov byte [0x409], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsb
    call show
    ; 64
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770001
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsb
    call show
    ; 65
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsw
    call show
    ; 66
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsw
    call show
    ; 67
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsw
    call show
    ; 68
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsw
    call show
    ; 69
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep movsw
    call show
    ; 70
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep movsw
    call show
    ; 71
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770015
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repne scasw
    call show
    ; 72
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep stosw
    call show
    ; 73
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep lodsw
    call show
    ; 74
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 movsw
    call show
    ; 75
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 cmpsw
    call show
    ; 76
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 scasw
    call show
    ; 77
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 stosw
    call show
    ; 78
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 lodsw
    call show
    ; 79
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770013
    mov byte [0x412], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsw
    call show
    ; 80
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770001
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsw
    call show
    ; 81
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsd
    call show
    ; 82
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsd
    call show
    ; 83
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsd
    call show
    ; 84
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsd
    call show
    ; 85
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep movsd
    call show
    ; 86
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep movsd
    call show
    ; 87
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770015
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repne scasd
    call show
    ; 88
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep stosd
    call show
    ; 89
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 rep lodsd
    call show
    ; 90
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 movsd
    call show
    ; 91
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 cmpsd
    call show
    ; 92
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 scasd
    call show
    ; 93
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 stosd
    call show
    ; 94
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 lodsd
    call show
    ; 95
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770013
    mov byte [0x424], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsd
    call show
    ; 96
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770001
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    cld
    a16 repe cmpsd
    call show
    ; 97
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48416
    mov edi, 0x48816
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsb
    call show
    ; 98
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48416
    mov edi, 0x48816
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsb
    call show
    ; 99
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48416
    mov edi, 0x48816
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsb
    call show
    ; 100
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48416
    mov edi, 0x48816
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsb
    call show
    ; 101
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48416
    mov edi, 0x48816
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep movsb
    call show
    ; 102
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48416
    mov edi, 0x48816
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep movsb
    call show
    ; 103
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48414
    mov edi, 0x48814
    mov ecx, 0x15
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repne scasb
    call show
    ; 104
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48414
    mov edi, 0x48814
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep stosb
    call show
    ; 105
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48414
    mov edi, 0x48814
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep lodsb
    call show
    ; 106
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48404
    mov edi, 0x48804
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    movsb
    call show
    ; 107
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48404
    mov edi, 0x48804
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    cmpsb
    call show
    ; 108
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48404
    mov edi, 0x48804
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    scasb
    call show
    ; 109
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48404
    mov edi, 0x48804
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    stosb
    call show
    ; 110
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48404
    mov edi, 0x48804
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    lodsb
    call show
    ; 111
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48412
    mov edi, 0x48812
    mov ecx, 0x13
    mov byte [0x48409], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsb
    call show
    ; 112
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x1
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsb
    call show
    ; 113
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x4842C
    mov edi, 0x4882C
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsw
    call show
    ; 114
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x4842C
    mov edi, 0x4882C
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsw
    call show
    ; 115
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x4842C
    mov edi, 0x4882C
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsw
    call show
    ; 116
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x4842C
    mov edi, 0x4882C
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsw
    call show
    ; 117
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x4842C
    mov edi, 0x4882C
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep movsw
    call show
    ; 118
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x4842C
    mov edi, 0x4882C
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep movsw
    call show
    ; 119
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48428
    mov edi, 0x48828
    mov ecx, 0x15
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repne scasw
    call show
    ; 120
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48428
    mov edi, 0x48828
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep stosw
    call show
    ; 121
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48428
    mov edi, 0x48828
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep lodsw
    call show
    ; 122
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48408
    mov edi, 0x48808
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    movsw
    call show
    ; 123
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48408
    mov edi, 0x48808
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    cmpsw
    call show
    ; 124
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48408
    mov edi, 0x48808
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    scasw
    call show
    ; 125
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48408
    mov edi, 0x48808
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    stosw
    call show
    ; 126
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48408
    mov edi, 0x48808
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    lodsw
    call show
    ; 127
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48424
    mov edi, 0x48824
    mov ecx, 0x13
    mov byte [0x48412], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsw
    call show
    ; 128
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x1
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsw
    call show
    ; 129
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48458
    mov edi, 0x48858
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsd
    call show
    ; 130
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48458
    mov edi, 0x48858
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsd
    call show
    ; 131
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48458
    mov edi, 0x48858
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsd
    call show
    ; 132
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48458
    mov edi, 0x48858
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsd
    call show
    ; 133
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48458
    mov edi, 0x48858
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep movsd
    call show
    ; 134
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48458
    mov edi, 0x48858
    mov ecx, 0x17
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep movsd
    call show
    ; 135
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48450
    mov edi, 0x48850
    mov ecx, 0x15
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repne scasd
    call show
    ; 136
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48450
    mov edi, 0x48850
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep stosd
    call show
    ; 137
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48450
    mov edi, 0x48850
    mov ecx, 0x15
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    rep lodsd
    call show
    ; 138
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48410
    mov edi, 0x48810
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    movsd
    call show
    ; 139
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48410
    mov edi, 0x48810
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    cmpsd
    call show
    ; 140
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48410
    mov edi, 0x48810
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    scasd
    call show
    ; 141
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48410
    mov edi, 0x48810
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    stosd
    call show
    ; 142
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48410
    mov edi, 0x48810
    mov ecx, 0x5
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    lodsd
    call show
    ; 143
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48448
    mov edi, 0x48848
    mov ecx, 0x13
    mov byte [0x48424], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsd
    call show
    ; 144
    call fill
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov esi, 0x48400
    mov edi, 0x48800
    mov ecx, 0x1
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    repe cmpsd
    call show
    ; 145
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0416
    mov edi, 0x12340816
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsb
    call show
    ; 146
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0416
    mov edi, 0x12340816
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsb
    call show
    ; 147
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0416
    mov edi, 0x12340816
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsb
    call show
    ; 148
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0416
    mov edi, 0x12340816
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsb
    call show
    ; 149
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0416
    mov edi, 0x12340816
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep movsb
    call show
    ; 150
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0416
    mov edi, 0x12340816
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep movsb
    call show
    ; 151
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0414
    mov edi, 0x12340814
    mov ecx, 0x77770015
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repne scasb
    call show
    ; 152
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0414
    mov edi, 0x12340814
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep stosb
    call show
    ; 153
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0414
    mov edi, 0x12340814
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep lodsb
    call show
    ; 154
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0404
    mov edi, 0x12340804
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 movsb
    call show
    ; 155
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0404
    mov edi, 0x12340804
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 cmpsb
    call show
    ; 156
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0404
    mov edi, 0x12340804
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 scasb
    call show
    ; 157
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0404
    mov edi, 0x12340804
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 stosb
    call show
    ; 158
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0404
    mov edi, 0x12340804
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 lodsb
    call show
    ; 159
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0412
    mov edi, 0x12340812
    mov ecx, 0x77770013
    mov byte [0x409], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsb
    call show
    ; 160
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770001
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsb
    call show
    ; 161
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD042C
    mov edi, 0x1234082C
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsw
    call show
    ; 162
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD042C
    mov edi, 0x1234082C
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsw
    call show
    ; 163
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD042C
    mov edi, 0x1234082C
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsw
    call show
    ; 164
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD042C
    mov edi, 0x1234082C
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsw
    call show
    ; 165
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD042C
    mov edi, 0x1234082C
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep movsw
    call show
    ; 166
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD042C
    mov edi, 0x1234082C
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep movsw
    call show
    ; 167
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0428
    mov edi, 0x12340828
    mov ecx, 0x77770015
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repne scasw
    call show
    ; 168
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0428
    mov edi, 0x12340828
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep stosw
    call show
    ; 169
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0428
    mov edi, 0x12340828
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep lodsw
    call show
    ; 170
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0408
    mov edi, 0x12340808
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 movsw
    call show
    ; 171
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0408
    mov edi, 0x12340808
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 cmpsw
    call show
    ; 172
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0408
    mov edi, 0x12340808
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 scasw
    call show
    ; 173
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0408
    mov edi, 0x12340808
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 stosw
    call show
    ; 174
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0408
    mov edi, 0x12340808
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 lodsw
    call show
    ; 175
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0424
    mov edi, 0x12340824
    mov ecx, 0x77770013
    mov byte [0x412], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsw
    call show
    ; 176
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770001
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsw
    call show
    ; 177
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0458
    mov edi, 0x12340858
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 5
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsd
    call show
    ; 178
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0458
    mov edi, 0x12340858
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsd
    call show
    ; 179
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0458
    mov edi, 0x12340858
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 62
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsd
    call show
    ; 180
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0458
    mov edi, 0x12340858
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 93
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsd
    call show
    ; 181
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0458
    mov edi, 0x12340858
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 17
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep movsd
    call show
    ; 182
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0458
    mov edi, 0x12340858
    mov ecx, 0x77770017
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 53
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep movsd
    call show
    ; 183
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0450
    mov edi, 0x12340850
    mov ecx, 0x77770015
    mov eax, 0x5A5A5A5A
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 40
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repne scasd
    call show
    ; 184
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0450
    mov edi, 0x12340850
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 31
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep stosd
    call show
    ; 185
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0450
    mov edi, 0x12340850
    mov ecx, 0x77770015
    mov eax, 0x8899AABB
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 27
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 rep lodsd
    call show
    ; 186
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0410
    mov edi, 0x12340810
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 movsd
    call show
    ; 187
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0410
    mov edi, 0x12340810
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 cmpsd
    call show
    ; 188
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0410
    mov edi, 0x12340810
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 scasd
    call show
    ; 189
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0410
    mov edi, 0x12340810
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 stosd
    call show
    ; 190
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0410
    mov edi, 0x12340810
    mov ecx, 0x77770005
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 3
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 lodsd
    call show
    ; 191
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0448
    mov edi, 0x12340848
    mov ecx, 0x77770013
    mov byte [0x424], 0x3C
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 33
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsd
    call show
    ; 192
    call fill
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov esi, 0xABCD0400
    mov edi, 0x12340800
    mov ecx, 0x77770001
    mov dword [ss:TK + 4], CODE_BASE
    push eax
    mov eax, 6
    out 0xEC, eax
    mov al, 1
    out 0xE8, al
    pop eax
    std
    a16 repe cmpsd
    call show
    jmp near lout
lret:
lout: cli
    cld
    mov ax, 0x10
    mov ds, ax
    mov es, ax

    mov al, 1
    out STATUS_PORT, al
    hlt
