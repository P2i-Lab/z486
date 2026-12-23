; p2i_tskcr3: CR3 at nested task switches from 32-bit, 16-bit and virtual-8086 code (cr3sw). The words demanded are ours; those of a real Intel
; processor (i5, /dev/kvm) differ in cases 3d 3e (hexadecimal): cases without an answer of the i5's side.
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
; CR3 at a task switch (nested tasks: CALL, INT and #GP through a task gate, IRET back) from 32-bit code, 32-bit code with a 67h prefix, 16-bit code of level 0
; and 3, 32-bit code of level 3 and virtual-8086 mode. The new CR3: the same, 64 KB x 5 away, 54000h away, PCD and PWT only. IRET from 32-bit, then from 16-bit
; code. 39h-3Ch: a virtual-8086 task left and entered again as it was. Then (3Dh, 3Eh) the 286 task twice, with its TSS: the hypervisor cannot come back from there (no real words)
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
VR  equ 0x2F800                             ; 0 ESP, 4 the first CR3, 8 the resume address, 16 the IRET's code
TA  equ 0x40000                             ; the first task
TB  equ 0x42000                             ; a 386 task
TC  equ 0x43000                             ; a 286 task
LD  equ 0x44000
PD2 equ 0x50000                             ; page directories and their tables: 60000h goes to 61000h, 62000h
PT2 equ 0x51000
PD3 equ 0x54000
PT3 equ 0x55000
MK  equ 0x60000
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC TA, 0x67, 0x89, 0x0                ; 18
    DESC TB, 0x67, 0x89, 0x0                ; 20
    DESC TC, 0x2B, 0x81, 0x0                ; 28
    DESC LD, 0x1F, 0x82, 0x0                ; 30 LDT
    DESC CODE_BASE, 0x0FFFF, 0x9B, 0x0      ; 38 code, level 0, 16 bits
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 40 code, level 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 48 data, level 3
    DESC CODE_BASE, 0x0FFFF, 0xFB, 0x0      ; 50 code, level 3, 16 bits
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x3FF
    dd ID
%macro SAYE 0
    out DATA_PORT, eax
%endmacro
%macro HX 2
%1: mov eax, 0xFA000000 + %2
    jmp short hx
%endmacro
    HX h06, 0x06
    HX h0a, 0x0A
    HX h0b, 0x0B
    HX h0c, 0x0C
    HX h0d, 0x0D
    HX h0e, 0x0E
hx: SAYE
    mov ax, 0x10
    mov ds, ax
    pop eax
    SAYE
    pop eax
    SAYE
    mov esp, [VR]
    jmp dword [VR + 8]
align 4
ctab: dd 0, PD2, PD3, 0x18
ktab: dd way0, way1, way2, way3, way4, way5, way6, way7
; ------ the task B
tb: mov eax, esp
    SAYE
    cmp esp, 0x36000
    je short .n
    pop eax                                 ; the error code
    SAYE
.n: mov eax, cr3
    SAYE
    mov eax, [dword MK]
    SAYE
    mov eax, [dword TA + 0x24]              ; the state of the task that was left
    SAYE
    mov eax, [dword TA + 0x20]
    SAYE
    mov eax, [dword TA + 0x4C]
    shl eax, 16
    mov ax, [dword TA + 0x50]
    SAYE
    mov eax, [dword TA + 0x38]
    SAYE
    movzx eax, word [dword TB]              ; the link
    SAYE
    pushfd
    pop eax
    and eax, 0xFFFF7F2A
    SAYE
    cmp dword [VR + 20], 0
    jne near .v
    mov eax, [VR]                           ; it goes on in 32-bit code of level 0
    mov [dword TA + 0x38], eax
    mov eax, [VR + 8]
    mov [dword TA + 0x20], eax
    mov dword [dword TA + 0x24], 2
    mov dword [dword TA + 0x4C], 8
    mov eax, 0x10
    mov [dword TA + 0x48], eax
    mov [dword TA + 0x50], eax
    mov [dword TA + 0x54], eax
    mov [dword TA + 0x58], eax
    mov [dword TA + 0x5C], eax
.v: cmp dword [VR + 16], 0
    jne short .w
    iretd
    jmp near tb
.w: jmp 0x38:(tw - $$)
BITS 16
tw: iretd
    jmp dword 0x08:(tb - $$)
; ------ the ways into it
s1: call 0x20:0
s2: int 0x42
s3: hlt
s7: int 0x42                                ; to B and back, then to level 0
    mov eax, [0]
    int 0x44
BITS 32
h44: SAYE                                   ; what the virtual-8086 task read, its registers
    mov ax, 0x10
    mov ds, ax
    mov eax, [esp]
    SAYE
    mov eax, [esp + 8]
    SAYE
    mov eax, [esp + 12]
    SAYE
    mov eax, [esp + 24]
    SAYE
    mov eax, ebx
    SAYE
    mov esp, [VR]
    jmp back
s5: int 0x42
step:                                       ; EBX = the way in, ESI = the CR3, EDI = the way out
    mov eax, [cs:ctab + esi * 4]
    test eax, 0xFFFFF000
    jnz short .c
    add eax, [VR + 4]
.c: mov [dword TB + 0x1C], eax
    mov [VR + 16], edi
    mov eax, [dword MK]                     ; (into the TLB)
    mov [VR], esp
    mov dword [VR + 8], back - $$
    jmp dword [cs:ktab + ebx * 4]
way0: call 0x20:0
way6: db 0x67
    call 0x20:0
way1: jmp 0x38:(s1 - $$)
way3: mov dword [ID + 13 * 8], 0x200000       ; #GP: a task gate
    mov dword [ID + 13 * 8 + 4], 0x8500
    mov eax, s3 - $$
    jmp short v86
way7: push dword 0x1000
    push dword 0x1800
    push dword MK >> 4
    push dword 0x2100
    push dword 0x2000
    push dword 0x8000
    push dword 0x23093
    push dword CODE_BASE >> 4
    push dword s7 - $$
    iretd
way2: mov eax, s2 - $$
v86: push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x8000
    push dword 0x23002
    push dword CODE_BASE >> 4
    push eax
    iretd
way4: push dword 0x4B
    push dword 0x34000
    push dword 0x3002
    push dword 0x53
    push dword s2 - $$
    iretd
way5: push dword 0x4B
    push dword 0x34000
    push dword 0x3002
    push dword 0x43
    push dword s5 - $$
    iretd
back:
    mov eax, cr3
    SAYE
    mov eax, [dword MK]
    SAYE
    mov dword [ID + 13 * 8], 0x80000 | (h0d - $$)
    mov dword [ID + 13 * 8 + 4], 0x8E00
    ret
; ------ the 286 task
tc: movzx eax, ax
    SAYE
    movzx eax, sp
    SAYE
    mov eax, cr3
    SAYE
    str ax
    sldt cx
    shl eax, 16
    mov ax, cx
    SAYE
    jmp 0x18:0
    jmp short tc
dump:                                       ; its TSS from 0Ch on
    mov esi, TC + 0x0C
.l: lodsd
    SAYE
    cmp esi, TC + 0x30
    jb short .l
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
    IG 6, h06, 0x8E
    IG 10, h0a, 0x8E
    IG 11, h0b, 0x8E
    IG 12, h0c, 0x8E
    IG 13, h0d, 0x8E
    IG 14, h0e, 0x8E
    mov dword [ID + 0x42 * 8], 0x200000     ; INT 42h: a task gate, level 3
    mov dword [ID + 0x42 * 8 + 4], 0xE500
    IG 0x44, h44, 0xEE
    mov edi, TA                             ; TA, TB, TC, the LDT
    mov ecx, 0x1400
    xor eax, eax
    rep stosd
    mov edi, PD2                            ; the other directories
    mov ecx, 0x400
    rep stosd
    mov edi, PD3
    mov ecx, 0x400
    rep stosd
    mov eax, cr3
    mov [VR + 4], eax
    mov dword [PD2], PT2 + 7
    mov dword [PD3], PT3 + 7
    mov edi, PT2
    mov ecx, 0x400
    mov eax, 7
.p: mov [edi + PT3 - PT2], eax
    stosd
    add eax, 0x1000
    dec ecx
    jnz .p
    mov dword [PT2 + (MK >> 12) * 4], 0x61007
    mov dword [PT3 + (MK >> 12) * 4], 0x62007
    mov dword [MK], 0x0BD0BD00
    mov dword [MK + 0x1000], 0x1EE1EE00
    mov dword [MK + 0x2000], 0x2FF2FF00
    mov eax, [VR + 4]
    mov [TA + 0x1C], eax
    mov word [TA + 0x66], 0x68
    mov dword [TA + 4], 0x3A000
    mov dword [TA + 8], 0x10
    mov dword [TB + 0x20], tb - $$
    mov dword [TB + 0x24], 2
    mov dword [TB + 0x38], 0x36000
    mov dword [TB + 0x4C], 0x08
    mov dword [TB + 0x50], 0x10
    mov dword [TB + 0x54], 0x10
    mov dword [TB + 0x48], 0x10
    mov word [TB + 0x66], 0x68
    mov word [TC + 0x0E], tc - $$
    mov word [TC + 0x10], 2
    mov word [TC + 0x12], 0xC1DE
    mov word [TC + 0x1A], 0x7E00
    mov word [TC + 0x1C], 0xBBBB
    mov word [TC + 0x24], 0x08
    mov word [TC + 0x26], 0x10
    mov word [TC + 0x28], 0x10
    mov word [TC + 0x2A], 0x30
    lgdt [cs:gd2]
    lidt [cs:id2]
    mov ax, 0x18
    ltr ax
    mov esp, 0x38000
%assign R 0
%rep 2
%assign K 0
%rep 7
%assign C 0
%rep 4
    BEGIN                                   ; 1-38h
    mov ebx, K
    mov esi, C
    mov edi, R
    call step
%assign C C + 1
%endrep
%assign K K + 1
%endrep
%assign R R + 1
%endrep
    mov dword [VR + 20], 1
%assign R 0
%rep 2
%assign C 1
%rep 2
    BEGIN                                   ; 39h-3Ch
    mov ebx, 7
    mov esi, C
    mov edi, R
    call step
%assign C C + 1
%endrep
%assign R R + 1
%endrep
    mov dword [VR + 20], 0
    BEGIN                                   ; 3Dh the 286 task, its TSS
    jmp 0x28:0
    call dump
    BEGIN                                   ; 3Eh again
    jmp 0x28:0
    call dump

    mov al, 1
    out STATUS_PORT, al
    hlt
