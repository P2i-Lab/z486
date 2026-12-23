; p2i_ldlimvm: random memory instructions in virtual-8086 mode (ldlim, selw). The words demanded are ours; those of a real Intel processor (i5,
; /dev/kvm) differ in cases 18 19 1a (hexadecimal): PUSHA's writes in front of its fault.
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
; random memory instructions at level 3 on small segments: a table row holds the state; the handler prints eight words:
; vector << 24 | error code, EIP - start, ESP, hash of the registers, EFLAGS, CR2 (page fault), hash of the three windows, selectors and page bits
%define NGDT 0x2C000
%define NIDT 0x2D000
%define TSSB 0x2E000
%define ROWP 0x24000
%define ROWN 0x24004
%define ROWSZ 136
%define ROWT 0x24008
    jmp xgo
%macro VV 2
xv%1:
%if %2 = 0
    push dword 0
%endif
    push dword %1
    jmp xcom
%endmacro
    VV 0, 0
    VV 1, 0
    VV 4, 0
    VV 5, 0
    VV 6, 0
    VV 7, 0
    VV 8, 1
    VV 10, 1
    VV 11, 1
    VV 12, 1
    VV 13, 1
    VV 14, 1
    VV 16, 0
    VV 17, 1
    VV 49, 0
xcom:                                       ; vector, error code, EIP, CS, EFLAGS, ESP, SS
    push dword 2
    popfd
    pushad
    push ds
    push es
    push fs
    push gs
    mov cx, 0x10
    mov ds, cx
    mov es, cx
    lea ebp, [esp + 16 + 32]
    mov ebx, [ROWP]
    mov esi, [ebx + 120]                    ; the pages' bits: accessed, dirty; the pages back
    mov ecx, [esi]
    and ecx, 0x60
    shl ecx, 9
    mov eax, ecx
    mov esi, [ebx + 128]
    mov ecx, [esi]
    and ecx, 0x60
    shl ecx, 11
    xor eax, ecx
    mov [ROWT], eax
    mov esi, [ebx + 120]                    ; (their identity: the table's address gives the page)
    lea eax, [esi - PTAB]
    shl eax, 10
    or eax, 7
    mov [esi], eax
    mov esi, [ebx + 128]
    lea eax, [esi - PTAB]
    shl eax, 10
    or eax, 7
    mov [esi], eax
    mov eax, cr3
    mov cr3, eax
    mov eax, [ebp]
    mov edi, eax
    shl eax, 24
    mov ecx, [ebp + 4]
    and ecx, 0xFFFFFF
    or eax, ecx
    out DATA_PORT, eax
    mov eax, [ebp + 8]
    sub eax, [ebx + 40]
    out DATA_PORT, eax
    mov eax, [ebp + 20]
    out DATA_PORT, eax
%ifdef VERBOSE
%assign k 0
%rep 8
    mov eax, [esp + 16 + k * 4]
    out DATA_PORT, eax
%assign k k + 1
%endrep
%else
    xor edx, edx
    lea esi, [esp + 16]
    mov ecx, 8
.h: rol edx, 5
    cmp ecx, 5
    je .i
    add edx, [esi]
.i: add esi, 4
    dec ecx
    jnz .h
    mov eax, edx
    out DATA_PORT, eax
%endif
    mov eax, [ebp + 16]
    and eax, 0x7FFD5
    out DATA_PORT, eax
    xor eax, eax
    cmp edi, 14
    jne .j
    mov eax, cr2
.j: out DATA_PORT, eax
    xor edx, edx                            ; the windows
%assign k 0
%rep 3
    mov esi, [ebx + 108 + k * 4]
%assign j 0
%rep 12
%ifdef VERBOSE
    mov eax, [esi + j * 4]
    out DATA_PORT, eax
%else
    rol edx, 3
    add edx, [esi + j * 4]
%endif
    mov dword [esi + j * 4], 0
%assign j j + 1
%endrep
%assign k k + 1
%endrep
%ifndef VERBOSE
    mov eax, edx
    out DATA_PORT, eax
%endif
    movzx eax, word [esp]                   ; GS, FS, ES, DS, SS
    rol eax, 6
    add ax, [esp + 4]
    rol eax, 6
    add ax, [esp + 8]
    rol eax, 6
    add ax, [esp + 12]
    rol eax, 6
    add ax, [ebp + 24]
    xor eax, [ROWT]
    out DATA_PORT, eax
    add dword [ROWP], ROWSZ
xnext:
    mov esp, 0x38000
    mov ebx, [ROWP]
    cmp ebx, CODE_BASE + rowe
    jae near xend
    mov eax, [ROWN]
    inc eax
    mov [ROWN], eax
    or eax, 0xCA000000
    out DATA_PORT, eax
    mov edx, eax                            ; the windows' contents
%assign k 0
%rep 3
    mov esi, [ebx + 108 + k * 4]
%assign j 0
%rep 12
    imul edx, edx, 0x01010105
    add edx, 0x3C6EF35F
    mov [esi + j * 4], edx
%assign j j + 1
%endrep
%assign k k + 1
%endrep
    mov ecx, 10                             ; the segments
    lea esi, [ebx + 68]
    mov edi, NGDT + 0x90
    rep movsd
    mov esi, [ebx + 120]                    ; the pages
    mov eax, [ebx + 124]
    mov [esi], eax
    mov esi, [ebx + 128]
    mov eax, [ebx + 132]
    mov [esi], eax
    mov eax, cr3
    mov cr3, eax
    push dword [ebx + 64]
    push dword [ebx + 60]
    push dword [ebx + 56]
    push dword [ebx + 52]
    push dword [ebx + 48]                   ; SS, ESP, EFLAGS, CS, EIP
    push dword [ebx + 32]
    push dword [ebx + 36]
    push dword [ebx + 44]
    push dword [ebx + 40]
    push dword 0x10
    mov esi, ebx                            ; the registers
%assign k 7
%rep 8
    push dword [ebx + k * 4]
%assign k k - 1
%endrep
    popad
    pop ds
    iretd
xgo:
    mov esi, CODE_BASE + gdt
    mov edi, NGDT
    mov ecx, 20
    cld
    rep movsd
    mov ecx, 60
    xor eax, eax
    rep stosd
    mov dword [NGDT + 0x50], 0x0000FFFF     ; 50 code, level 3, 32 bits, this program (53h)
    mov dword [NGDT + 0x54], 0x00CFFB01
    mov dword [NGDT + 0x58], 0x0000FFFF     ; 58 flat data, level 3 (5Bh)
    mov dword [NGDT + 0x5C], 0x00CFF300
    mov dword [NGDT + 0x70], 0x00000067 | ((TSSB & 0xFFFF) << 16) ; 70 the TSS
    mov dword [NGDT + 0x74], 0x00008900 | (TSSB >> 16)
    mov dword [NGDT + 0x78], 0x0000FFFF     ; 78 code, level 3, 16 bits, this program (7Bh)
    mov dword [NGDT + 0x7C], 0x0000FB01
    mov word [0x24200], 0xBF
    mov dword [0x24202], NGDT
    lgdt [0x24200]
    mov edi, NIDT
    mov ecx, 0x80
    xor eax, eax
    rep stosd
%macro GT 1
    mov eax, xv%1
    mov [NIDT + %1 * 8], ax
    mov word [NIDT + %1 * 8 + 2], 0x08
    mov dword [NIDT + %1 * 8 + 4], 0x0000EE00
%endmacro
    GT 0
    GT 1
    GT 4
    GT 5
    GT 6
    GT 7
    GT 8
    GT 10
    GT 11
    GT 12
    GT 13
    GT 14
    GT 16
    GT 17
    GT 49
    mov word [0x24208], 0x1FF
    mov dword [0x2420A], NIDT
    lidt [0x24208]
    mov edi, TSSB
    mov ecx, 26
    rep stosd
    mov dword [TSSB + 4], 0x37000
    mov dword [TSSB + 8], 0x10
    mov dword [TSSB + 0x64], 0x00680000
    mov ax, 0x70
    ltr ax
    mov ax, 0x10
    mov es, ax
    mov dword [ROWP], CODE_BASE + rows
    mov dword [ROWN], 0
    mov eax, cr0
    or eax, 0x00000000
    mov cr0, eax
    jmp xnext

BITS 16
q0:
    nop
    mov edx,[bx]
    nop
    int 0x31
    nop
BITS 16
q1:
    push eax
    mov edx,[bx]
    nop
    int 0x31
    nop
BITS 16
q2:
    push ax
    mov dx,[bx]
    nop
    int 0x31
    nop
BITS 16
q3:
    push ax
    sub dx,[bx]
    nop
    int 0x31
    nop
BITS 16
q4:
    mov [es:di],ax
    mov dx,[bx]
    nop
    int 0x31
    nop
BITS 16
q5:
    mov [es:di],ax
    cmp [bx],dx
    nop
    int 0x31
    nop
BITS 16
q6:
    push ax
    mov dx,[bp]
    nop
    int 0x31
    nop
BITS 16
q7:
    push ax
    nop
    mov dx,[bp]
    nop
    int 0x31
    nop
BITS 16
q8:
    push ax
    mov [bx],dx
    nop
    int 0x31
    nop
BITS 16
q9:
    push ax
    mov dx,[bx]
    nop
    int 0x31
    nop
BITS 16
q10:
    mov dword [bx],0x1234
    mov word [bx+4],0x5000
    nop
    les edi,[bx]
    nop
    int 0x31
    nop
BITS 16
q11:
    mov dword [bx],0x1234
    mov word [bx+4],0x5000
    nop
    les edi,[bx]
    nop
    int 0x31
    nop
BITS 16
q12:
    mov dword [bx],0x1234
    mov word [bx+4],0x5000
    nop
    les edi,[bx]
    nop
    int 0x31
    nop
BITS 16
q13:
    mov dword [bx],0x1234
    mov word [bx+4],0x5000
    nop
    lds esi,[bx]
    nop
    int 0x31
    nop
BITS 16
q14:
    mov dword [bx],0x1234
    mov word [bx+4],0x5000
    nop
    lfs esi,[bx]
    nop
    int 0x31
    nop
BITS 16
q15:
    mov word [bx],0x1234
    mov word [bx+2],0x5000
    nop
    les di,[bx]
    nop
    int 0x31
    nop
BITS 16
q16:
    mov word [bx],0x1234
    mov word [bx+2],0x5000
    nop
    lds si,[bx]
    nop
    int 0x31
    nop
BITS 16
q17:
    mov dword [bx],q17x
    mov word [bx+4],0x1000
    nop
    jmp dword far [bx]
    q17x: nop
    int 0x31
    nop
BITS 16
q18:
    mov dword [bx],q18x
    mov word [bx+4],0x1000
    nop
    call dword far [bx]
    q18x: nop
    int 0x31
    nop
BITS 16
q19:
    mov word [bx],q19x
    mov word [bx+2],0x1000
    nop
    jmp word far [bx]
    q19x: nop
    int 0x31
    nop
BITS 16
q20:
    mov word [bx],0x5000
    nop
    o32 pop es
    nop
    int 0x31
    nop
BITS 16
q21:
    mov word [bx],0x5000
    nop
    pop es
    nop
    int 0x31
    nop
BITS 16
q22:
    mov dword [bx-2],0xFFFFFFFF
    nop
    o32 push es
    nop
    int 0x31
    nop
BITS 16
q23:
    or byte [es:di],5
    mov dx,[bx]
    nop
    int 0x31
    nop
BITS 16
q24:
    adc word [es:di],3
    mov dx,[bx]
    nop
    int 0x31
    nop
BITS 16
q25:
    adc word [es:di],3
    nop
    nop
    int 0x31
    nop
BITS 32
align 4, db 0
rows:
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0xfffe, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q0, 0x1000
    dd 0x5000, 0x4000, 0x5000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x1c4, 0x71007
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0xfffe, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q1, 0x1000
    dd 0x5000, 0x4000, 0x5000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x1c4, 0x71007
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0xffff, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q2, 0x1000
    dd 0x5000, 0x4000, 0x5000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x1c4, 0x71007
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0xffff, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q3, 0x1000
    dd 0x5000, 0x4000, 0x5000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x1c4, 0x71007
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0xffff, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q4, 0x1000
    dd 0x5000, 0x4000, 0x5000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x1c4, 0x71007
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0xffff, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q5, 0x1000
    dd 0x5000, 0x4000, 0x5000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x1c4, 0x71007
    dd 0x4000, 0x3000, 0xffff, 0xbffc, 0xfffe, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q6, 0x1000
    dd 0x5000, 0x4000, 0x5000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x1c4, 0x71007
    dd 0x4000, 0x3000, 0xffff, 0xbffc, 0xfffe, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q7, 0x1000
    dd 0x5000, 0x4000, 0x5000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x1c4, 0x71007
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0xffff, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q8, 0x1000
    dd 0x5000, 0x4000, 0x5000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x1c4, 0x71007
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0xfffe, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q9, 0x1000
    dd 0x5000, 0x4000, 0x5000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x1c4, 0x71007
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0x5ffa, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q10, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0x5ff9, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q11, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0x5ff8, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q12, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0x5ffa, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q13, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0x5ffa, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q14, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0x5ffc, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q15, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0x5ffb, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q16, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0x5ffa, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q17, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0x5ffa, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q18, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0xbffc, 0x5ffc, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q19, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0x5ffe, 0x5ffe, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0x5ffe, 0x20896, q20, 0x1000
    dd 0x4000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0x5ffe, 0x5ffe, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0x5ffe, 0x20896, q21, 0x1000
    dd 0x4000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46006, PTAB + 0x148, 0x52005
    dd 0x4000, 0x3000, 0xfffe, 0x6000, 0x5ffe, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0x6000, 0x20896, q22, 0x1000
    dd 0x4000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x118, 0x46007, PTAB + 0x148, 0x52005
    dd 0x2006, 0x3000, 0xfffe, 0xbffc, 0xffff, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q23, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x148, 0x52005
    dd 0x2006, 0x3000, 0xfffe, 0xbffc, 0xffff, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q24, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x148, 0x52005
    dd 0x2006, 0x3000, 0xfffe, 0xbffc, 0xffff, 0x9cf6b2ee, 0x87959df9, 0x9bf2a2b7
    dd 0xbffc, 0x20896, q25, 0x1000
    dd 0x5000, 0x5000, 0x4000, 0x4000, 0x4000
    dd 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300, 0xFFFF, 0xCFF300
    dd 0x51FE8, 0x5D7F0, 0x45FF0
    dd PTAB + 0x1c0, 0x70007, PTAB + 0x148, 0x52005
rowe:
    align 4
xend:

    mov al, 1
    out STATUS_PORT, al
    hlt
