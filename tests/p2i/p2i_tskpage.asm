; p2i_tskpage: page faults and refused writes inside a task switch: the T word and the CR3 word of the new TSS, the descriptor of the task that is
; left (tssdsc). The words demanded are ours (the i5 was not asked).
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
; page faults and refused writes inside a task switch: the T word of the new TSS, its CR3 word, the descriptor of the task that is left (not present, or read-only with CR0.WP = 1);
; by JMP, CALL, and by IRET (386 and 286 tasks, 32-bit and 16-bit IRET); RF = 1 in the task that is left. The page fault's frame, then what is found in memory. The handler ends the case.
; words: FA0000vv, error code, CR2, EIP, CS, EFLAGS, TR, CR3; then the two descriptors' high dwords, the TSS's flags of the first task, the link of the second
    jmp near body
GD  equ 0x2CFE8                             ; entries 18h.. on the next page: 2D000h
ID  equ 0x2E000
VR  equ 0x2F800                             ; 0 ESP, 4 way, 8 PTE's address, 12 its value
TA  equ 0x40000
TB  equ 0x42F9C                             ; its word 64h begins the next page
TC  equ 0x45000                             ; a 286 task
PT  equ 0x1000
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC TA, 0x10067, 0x89, 0x1             ; 18
    DESC TB, 0x10067, 0x89, 0x1             ; 20
    DESC TC, 0x1002B, 0x81, 0x1             ; 28
    DESC 0x46000, 0x1F, 0x82, 0x0           ; 30 LDT
g2e:
gd2: dw 0x0FFF
    dd GD
id2: dw 0x3FF
    dd ID
%macro SAYE 0
    out DATA_PORT, eax
%endmacro
%macro HX 2                                 ; label, mark
%1: mov eax, 0xFA000000 + %2
    jmp near hx
%endmacro
    HX h08, 0x08
    HX h0a, 0x0A
    HX h0b, 0x0B
    HX h0c, 0x0C
    HX h0d, 0x0D
    HX h0e, 0x0E
hx: SAYE
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ecx, 1
    pop eax
    SAYE
    mov eax, cr2
    SAYE
    pop eax                                 ; EIP
    cmp eax, sw_a - $$
    jb .n
    cmp eax, sw_e - $$
    jae .n
    mov eax, 0x51515151                     ; (inside the switching code: the place alone)
.n: SAYE
    pop eax
    SAYE
    pop eax
    SAYE
    str ax
    SAYE
    mov eax, cr3
    SAYE
    mov eax, [VR + 8]                       ; the page is there again
    mov ebx, [VR + 12]
    mov [eax], ebx
    mov eax, cr0
    and eax, 0xFFFEFFFF
    mov cr0, eax
    mov eax, cr3
    mov cr3, eax
fin: mov eax, [GD + 0x18 + 4]
    SAYE
    mov eax, [GD + 0x20 + 4]
    SAYE
    mov eax, [GD + 0x28 + 4]
    SAYE
    mov eax, [TA + 0x24]
    SAYE
    mov eax, [TB]
    SAYE
    mov esi, TC + 0x0E                      ; the 286 task's IP, flags; DS, LDT
    lodsd
    SAYE
    mov eax, [TC + 0x28]
    SAYE
; a fresh first task
    mov byte [GD + 0x18 + 5], 0x89
    mov dword [ID + 8], 0
    mov ax, 0x18
    ltr ax
    xor eax, eax
    lldt ax
    mov eax, 0x10
    mov ss, ax
    mov esp, [VR]
    push dword 2
    popfd
    clts
    ret
tb: mov eax, 0x600D0001                     ; the 386 task ran
    SAYE
    pushfd
    pop eax
    SAYE
    mov eax, cr3
    SAYE
    cmp dword [VR + 4], 0
    je near fin
    jmp near tback
tc: mov eax, 0x600D0002                     ; the 286 task ran
    SAYE
    pushfd
    pop eax
    SAYE
    cmp dword [VR + 4], 0
    je near fin
tback:
sw_a:
    cmp dword [VR + 4], 2
    je .w
    cmp dword [VR + 4], 3
    je .r
    iretd
.w: o16 iret
.r: pushfd                                  ; RF = 1, NT = 1, then IRETD
    or dword [esp], 0x10000
    push cs
    push dword .i - $$
    and dword [esp + 8], 0xFFFFBFFF
    pushfd
    and dword [esp], 0xFFFFBFFF
    popfd
    pushfd
    pop eax
    mov dword [esp + 8], 0x14002
    iretd
.i: iretd
    nop
sw_e:
ta2: mov eax, 0x600D0003                    ; back in the first task
    SAYE
    pushfd
    pop eax
    SAYE
    jmp near fin
step:
    mov [VR], esp
    mov eax, 0x51
    ret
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
%macro IG 3                                 ; vector, handler, access byte
    mov dword [ID + %1 * 8], 0x80000 | (%2 - $$)
    mov dword [ID + %1 * 8 + 4], %3 << 8
%endmacro
    IG 8, h08, 0x8E
    IG 10, h0a, 0x8E
    IG 11, h0b, 0x8E
    IG 12, h0c, 0x8E
    IG 13, h0d, 0x8E
    IG 14, h0e, 0x8E
    lgdt [cs:gd2]
    lidt [cs:id2]
    mov ax, 0x18
    ltr ax
    mov esp, 0x38000
%macro ONE 7                                 ; the page that is away, its PTE, CR0.WP, way back (0 none, 1 IRETD, 2 IRET, 3 IRETD with RF), when (0 at once, 1 for the way back), selector, 0 JMP or 1 CALL
    BEGIN
    mov [VR], esp
    mov dword [VR + 4], %4
    mov dword [VR + 8], PT + (%1) * 4
    mov eax, [PT + (%1) * 4]
    mov [VR + 12], eax
    xor eax, eax
    mov edi, TA
    mov ecx, 0x20
    rep stosd
    mov edi, TB
    mov ecx, 0x20
    rep stosd
    mov edi, TC
    mov ecx, 0x10
    rep stosd
    mov cr3, eax
    mov [TA + 0x1C], eax
    or eax, 0x18                            ; (another CR3: PCD and PWT)
    mov [TB + 0x1C], eax
    mov dword [TB + 0x20], tb - $$
    mov dword [TB + 0x24], 0x3893
    mov dword [TB + 0x38], 0x36000
    mov dword [TB + 0x4C], 0x08
    mov eax, 0x10
    mov [TB + 0x48], eax
    mov [TB + 0x50], eax
    mov [TB + 0x54], eax
    mov [TB + 0x58], eax
    mov [TB + 0x5C], eax
    mov word [TC + 0x0E], tc - $$
    mov word [TC + 0x10], 0x3893
    mov word [TC + 0x1A], 0x7E00
    mov word [TC + 0x22], 0x10
    mov word [TC + 0x24], 0x08
    mov word [TC + 0x26], 0x10
    mov word [TC + 0x28], 0x10
    mov word [TC + 0x2A], 0x30
    mov byte [GD + 0x18 + 5], 0x8B
    mov byte [GD + 0x20 + 5], 0x89
    mov byte [GD + 0x28 + 5], 0x81
    mov dword [PT + (%1) * 4], %2
%if %3
    mov eax, cr0
    or eax, 0x10000
    mov cr0, eax
%endif
    mov eax, cr3
    mov cr3, eax
    push dword 0x0AD5
    popfd
    push dword %%b - $$
    mov [VR], esp
%if %7
    call (%6):0
%else
    jmp (%6):0
%endif
    jmp near ta2
%%b:
%endmacro
    ONE 0x47, 0x47007, 0, 0, 0, 0x20, 0     ; 1 JMP to the 386 task, nothing away
    ONE 0x43, 0x00000, 0, 0, 0, 0x20, 0     ; 2 its T word is away
    ONE 0x43, 0x00000, 0, 0, 0, 0x20, 1     ; 3 the same by CALL
    ONE 0x2D, 0x2D005, 1, 0, 0, 0x20, 0     ; 4 the GDT's page is read-only, WP = 1: the busy bit of the new task
    ONE 0x47, 0x47007, 0, 1, 0, 0x20, 1     ; 5 CALL and IRETD
    ONE 0x47, 0x47007, 0, 2, 0, 0x20, 1     ; 6 CALL and IRET, 16 bits
    ONE 0x47, 0x47007, 0, 3, 0, 0x20, 1     ; 7 CALL and IRETD with RF = 1
    ONE 0x47, 0x47007, 0, 0, 0, 0x28, 0     ; 8 JMP to the 286 task
    ONE 0x47, 0x47007, 0, 1, 0, 0x28, 1     ; 9 CALL and IRETD
    ONE 0x47, 0x47007, 0, 2, 0, 0x28, 1     ; A CALL and IRET, 16 bits

    mov al, 1
    out STATUS_PORT, al
    hlt
