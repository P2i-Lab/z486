; p2i_tskdsc: what a task switch writes: the descriptors of both tasks and the whole TSS that was left (tssdsc, tssldt). The words demanded are ours;
; those of a real Intel processor (i5, /dev/kvm) differ in cases 1 2 3 4 5 6 7 8 9 a b c d e f 10 (hexadecimal): the i5's side writes the upper half
; of the back link too.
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
; what a task switch writes: the descriptors of both tasks (bits above the limit's 16: AVL, limit 19:16) and the whole TSS that was left, the link of the new one.
; By CALL and IRET, by JMP, from 32-bit and from 16-bit code (1-4), with the GDT at an odd address (5, 6), its first task's descriptor across a page (7, 8);
; then a 286 task by CALL and IRET, by JMP, left by INT (9-C), and the T bit with and without its reserved neighbours (D-10h): no real words there
    jmp near body
GD  equ 0x2C000
VR  equ 0x2F800                             ; 0: the way back, 4: the GDT
ID  equ 0x2F000
TA  equ 0x40000                             ; the first task
TB  equ 0x42000                             ; a 386 task
TC  equ 0x43000                             ; a 286 task
LD  equ 0x44000
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC TA, 0x10067, 0x89, 0x1             ; 18
    DESC TB, 0x20067, 0x89, 0x1             ; 20
    DESC TC, 0x2B, 0x81, 0x0                ; 28
    DESC LD, 0x1F, 0x82, 0x0                ; 30 LDT
    DESC CODE_BASE, 0x0FFFF, 0x9B, 0x0      ; 38 code, level 0, 16 bits
g2e:
gd2: dw g2e - g2 - 1
    dd GD
gd3: dw g2e - g2 - 1
    dd GD + 0x1001
gd4: dw g2e - g2 - 1
    dd GD + 0x1FE1
id2: dw 0x207
    dd ID
%macro SAYE 0
    out DATA_PORT, eax
%endmacro
gdd: push ebx
    mov ebx, [VR + 4]
%assign I 0x18
%rep 6
    mov eax, [ebx + I]
    SAYE
%assign I I + 4
%endrep
    pop ebx
    ret
dump:                                       ; ESI on, ECX double words
    lodsd
    SAYE
    dec ecx
    jnz dump
    ret
tb: str ax
    sldt cx
    shl eax, 16
    mov ax, cx
    SAYE
    call gdd
    mov esi, TA
    mov ecx, 26
    call dump
    mov eax, [TB]
    SAYE
    mov ax, 0xFFFF
    cmp dword [VR], 0
    jne short .j
    iretd
    jmp near tb
.j: jmp 0x18:0
    jmp near tb
; #DB (T bit) and the end of INT 40h from the 286 task: they say which, and go back
hdb: push eax
    mov eax, 0xFA000001
    SAYE
    mov eax, dr6
    SAYE
    xor eax, eax
    mov dr6, eax
    mov eax, [esp + 4]
    SAYE
    mov eax, [esp + 12]
    SAYE
    or dword [esp + 12], 0x4000             ; (NT, in case it was lost)
    pop eax
    iretd
tc: str ax
    sldt cx
    shl eax, 16
    mov ax, cx
    SAYE
    call gdd
    mov esi, TC
    mov ecx, 12
    call dump
    cmp dword [VR], 1
    je short .j
    cmp dword [VR], 2
    jne short .i
    mov dword [VR], 0
    int 0x40                                ; to B by a task gate, and back
    mov ax, 0xEEEE
    SAYE
    mov esi, TC
    mov ecx, 12
    call dump
    jmp short .j
.i: db 0x66
    iret                                    ; (32-bit code: IRET, 16 bits: the way back to a task does not mind)
    jmp near tc
.j: jmp 0x18:0
    jmp near tc
%macro TEST 1+
    BEGIN
    mov eax, 0xAAAA0001
    mov ebx, 0xBBBB0002
    mov ecx, 0xCCCC0003
    mov edx, 0xDDDD0004
    mov esi, 0x51510005
    mov edi, 0xD1D10006
    mov ebp, 0xB9B90007
    %1
%endmacro
body:
    mov ax, 0x10
    mov es, ax
    mov esi, CODE_BASE + g2
    mov edi, GD
    mov ecx, (g2e - g2) / 4
    rep movsd
    mov edi, TA                             ; TA, TB, TC, the LDT
    mov ecx, 0x1400
    mov eax, 0x77770000
.f: stosd
    inc eax
    dec ecx
    jnz .f
    mov edi, ID
    mov ecx, 0x82
    xor eax, eax
    rep stosd
    mov dword [ID + 8], 0x80000 | (hdb - $$)
    mov dword [ID + 12], 0x8E00
    mov dword [ID + 0x40 * 8], 0x200000
    mov dword [ID + 0x40 * 8 + 4], 0x8500
    lidt [cs:id2]
    mov dword [VR + 4], GD
    mov eax, cr3
    mov [TA + 0x1C], eax
    mov [TB + 0x1C], eax
    mov dword [TA + 0x60], 0x99990000
    mov dword [TB + 0x60], 0x99990030
    mov dword [TA + 0x64], 0x680000
    mov dword [TB + 0x64], 0x680000
    mov dword [TB + 0x20], tb - $$
    mov dword [TB + 0x24], 2
    mov dword [TB + 0x38], 0x36000
    mov dword [TB + 0x4C], 0x08
    mov dword [TB + 0x50], 0x10
    mov dword [TB + 0x54], 0x10
    mov dword [TB + 0x48], 0x10
    mov dword [TB + 0x58], 0
    mov dword [TB + 0x5C], 0
    mov word [TC + 0x0E], tc - $$
    mov word [TC + 0x10], 2
    mov word [TC + 0x1A], 0x7E00
    mov word [TC + 0x22], 0x10
    mov word [TC + 0x24], 0x08
    mov word [TC + 0x26], 0x10
    mov word [TC + 0x28], 0x10
    mov word [TC + 0x2A], 0x30
    lgdt [cs:gd2]
    mov ax, 0x18
    ltr ax
    mov ax, 0x10
    mov fs, ax
    mov gs, ax
    mov esp, 0x38000
    mov dword [VR], 0
    TEST call 0x20:0                        ; 1
    call gdd
    mov esi, TB
    mov ecx, 26
    call dump
    mov dword [VR], 1
    TEST jmp 0x20:0                         ; 2
    call gdd
    mov esi, TB
    mov ecx, 26
    call dump
    jmp 0x38:(low - $$)
BITS 16
low:
    mov dword [dword VR], 0
    TEST call 0x20:0                        ; 3
    call dword 0x08:(gdf - $$)
    mov dword [dword VR], 1
    TEST jmp 0x20:0                         ; 4
    call dword 0x08:(gdf - $$)
    jmp dword 0x08:(high - $$)
BITS 32
gdf: call gdd
    mov esi, TB
    mov ecx, 26
    call dump
    db 0xCB                                 ; RETF
%macro BOTH 0                                ; there and back by CALL, by JMP
    mov dword [VR], 0
    TEST call 0x20:0
    call gdd
    mov esi, TB
    mov ecx, 26
    call dump
    mov dword [VR], 1
    TEST jmp 0x20:0
    call gdd
    mov esi, TB
    mov ecx, 26
    call dump
%endmacro
%macro ONE286 2                             ; the way back, the way in
    mov dword [VR], %1
    TEST %2 0x28:0
    call gdd
    mov esi, TC
    mov ecx, 12
    call dump
%endmacro
move:                                       ; the GDT goes to EDI: the present one
    mov esi, [VR + 4]
    mov [VR + 4], edi
    mov ecx, (g2e - g2) / 4
    rep movsd
    ret
%macro TBIT 1
    mov word [TB + 0x64], %1
    mov dword [VR], 0
    TEST call 0x20:0
    mov eax, [TB + 0x64]
    SAYE
%endmacro
high:
    mov edi, GD + 0x1001
    call move
    lgdt [cs:gd3]
    BOTH                                    ; 5, 6
    mov edi, GD + 0x1FE1
    call move
    lgdt [cs:gd4]
    BOTH                                    ; 7, 8
    mov edi, GD
    call move
    lgdt [cs:gd2]
    ONE286 0, call                          ; 9
    ONE286 1, jmp                           ; A
    ONE286 2, jmp                           ; B
    ONE286 0, call                          ; C
    TBIT 0xFFFE                             ; D
    TBIT 1                                  ; E
    TBIT 0xFFFF                             ; F
    TBIT 0                                  ; 10

    mov al, 1
    out STATUS_PORT, al
    hlt
