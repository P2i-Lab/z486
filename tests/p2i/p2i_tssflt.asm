; p2i_tssflt: gates from level 3 to levels 1 and 2: the new stack's pointer in a TSS whose limit ends before, inside or behind it (tssflt). The words
; demanded are a real Intel processor's (i5, /dev/kvm).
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
; gates from level 3 to levels 1 and 2: the new stack's pointer in a TSS whose limit ends before, inside or behind it; 386 and 286 TSS
; port E4: CA0000nn (a TSS type, a limit), then for each gate (386 call, 286 call, INT 386, INT 286) ESP and a sum of SS and the frame,
; or FAvveeee and EIP
    jmp near body
GD  equ 0x2C000
TS  equ 0x2D000
ID  equ 0x2E000
V   equ 0x2B000                             ; +0 ESP0 at entry, +4 base of the inner stack, +8 its mask, +12 way back, +16 gate
T   equ 0x30010
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC 0x30000, 0xFFFFF, 0xFB, 0xC        ; 18 code, level 3, 32 bits
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 20 data, level 3
    DESC TS, 0x67, 0x89, 0x0                ; 28 task
    DESC 0x30000, 0xFFFF, 0xFB, 0x0         ; 30 code, level 3, 16 bits
    DESC 0x40000, 0xFFFF, 0xF3, 0x0         ; 38 stack, level 3, 16 bits
    DESC 0x50000, 0xFFFF, 0x93, 0x0         ; 40 stack, level 0, 16 bits
%macro CG 2                                 ; type, parameters
    dw gtr, 0x08
    db %2, %1
    dw 0
%endmacro
    CG 0xEC, 0                              ; 48 386 call gates
    CG 0xEC, 1                              ; 50
    CG 0xEC, 3                              ; 58
    CG 0xEC, 31                             ; 60
    CG 0xE4, 0                              ; 68 286 call gates
    CG 0xE4, 1                              ; 70
    CG 0xE4, 3                              ; 78
    CG 0xE4, 31                             ; 80
    DESC CODE_BASE, 0xFFFFF, 0x9F, 0xC      ; 88 code, level 0, conforming: the faults' handlers, no change of stack
    DESC CODE_BASE, 0xFFFFF, 0xBB, 0xC      ; 90 code, level 1
    DESC 0, 0xFFFFF, 0xB3, 0xC              ; 98 data, level 1
    DESC CODE_BASE, 0xFFFFF, 0xDB, 0xC      ; A0 code, level 2
    DESC 0, 0xFFFFF, 0xD3, 0xC              ; A8 data, level 2
%macro CG2 2                                ; type, selector
    dw gt1, %2
    db 0, %1
    dw 0
%endmacro
    CG2 0xEC, 0x91                          ; B0
    CG2 0xE4, 0x91                          ; B8
    CG2 0xEC, 0xA2                          ; C0
    CG2 0xE4, 0xA2                          ; C8
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x7FF
    dd ID
%macro HD 2
hh%1:
%if %2 == 0
    push dword 0
%endif
    push dword %1
    jmp near show
%endmacro
    HD 0, 0
    HD 1, 0
    HD 3, 0
    HD 5, 0
    HD 6, 0
    HD 8, 1
    HD 10, 1
    HD 11, 1
    HD 12, 1
    HD 13, 1
    HD 14, 1
show:                                       ; (CPL 3 mostly, IOPL 3): vector, code, EIP
    push eax
    mov ax, 0x23
    mov ds, ax
    mov es, ax
    mov ebp, esp
    mov eax, ss
    cmp al, 0x3B
    jnz .f
    movzx ebp, sp                           ; a 16-bit stack
.f: mov eax, [ebp + 4]
    shl eax, 16
    or eax, [ebp + 8]
    or eax, 0xFA000000
    out DATA_PORT, eax
    mov eax, [ebp + 12]
    out DATA_PORT, eax
    int 0x45
h45:
    mov ax, 0x10
    mov ss, ax
    mov ds, ax
    mov es, ax
    mov esp, 0x37FFC
    ret
gt1:                                        ; the gates' target at levels 1 and 2
    mov edx, ss
    mov eax, esp
    out DATA_PORT, eax
    mov ecx, 12
.l: rol edx, 3
    movzx ebx, word [eax]
    add edx, ebx
    add eax, 2
    dec ecx
    jnz .l
    mov eax, edx
    out DATA_PORT, eax
    int 0x45
gtr:
    mov [ds:V], esp
    mov [V + 20], ss
    mov [V + 24], eax
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x3B000
    pushfd
    pushad
    mov ebp, [V + 8]
    mov eax, [V]
    out DATA_PORT, eax
    mov esi, eax
    pushfd
    pop edx
    and edx, 0x7702
    movzx eax, word [V + 20]
    rol edx, 7
    add edx, eax
    mov ecx, 40
.l: mov edi, esi                            ; 40 words of the stack from ESP on
    and edi, ebp
    add edi, [V + 4]
    movzx eax, word [edi]
    rol edx, 3
    add edx, eax
    add esi, 2
    dec ecx
    jnz .l
    mov eax, edx
    out DATA_PORT, eax
    popad
    popfd
    mov dword [TS + 4], 0x3A000
    mov dword [TS + 8], 0x10
    mov eax, [V + 24]
    mov ss, [V + 20]
    mov esp, [V]
    jmp near [V + 12]
b0: o32 retf
b1: o32 retf 4
b2: o32 retf 12
b3: o32 retf 124
b4: o16 retf
b5: o16 retf 2
b6: o16 retf 6
b7: o16 retf 62
b8: iretd
b9: o16 iret
h40:                                        ; back at level 3: INT 40h
    push eax
    push ebx
    mov eax, [esp + 12]
    shl eax, 16
    mov ax, [esp + 8]
    out DATA_PORT, eax
    mov eax, [esp + 16]
    out DATA_PORT, eax
    mov eax, [esp + 20]
    out DATA_PORT, eax
    pop ebx
    pop eax
%macro MX 1
    rol eax, 5
    add eax, %1
%endmacro
    MX ebx
    MX ecx
    MX edx
    MX ebp
    MX esi
    MX edi
    mov ebx, ds
    MX ebx
    mov ebx, es
    MX ebx
    mov ebx, fs
    MX ebx
    mov ebx, gs
    MX ebx
    MX [esp + 16]
    out DATA_PORT, eax
    jmp near h45
; the entries: 0-7 call gates 48h.., 8 INT 41h (386 interrupt gate), 9 INT 42h (286), 10 INT 43h (386 trap gate), 11 INT 44h (286)
wayb: dd b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b8, b9
outs: dd 0x23, 0x00048000
    dd 0x3B, 0x00068000
    dd 0x3B, 0x0006FFFA                     ; its parameters go on at 0
inns: dd 0x10, 0x0004A000, 0, 0xFFFFFFFF
    dd 0x40, 0x00078000, 0x50000, 0xFFFF
    dd 0x40, 0x0007000C, 0x50000, 0xFFFF    ; the pushes go below 0, no slot across it
%macro SG 3                                 ; TSS type, limit, level
    BEGIN
    mov dword [V + 16], 0
%%l:
    mov esp, 0x38000
    call fill
    mov byte [GD + 0x28], %2
    mov byte [GD + 0x2D], %1
    mov edi, TS
    mov ecx, 0x1A
    xor eax, eax
    rep stosd
%if (%1) & 8
    mov dword [TS + 4], 0x0003A000
    mov dword [TS + 8], 0x10
    mov dword [TS + 12], 0x0004A000
    mov dword [TS + 16], 0x99
    mov dword [TS + 20], 0x00049800
    mov dword [TS + 24], 0xAA
%else
    mov dword [TS + 0], 0xA0000000
    mov dword [TS + 4], 0xB0000010
    mov dword [TS + 8], 0xB8000099
    mov dword [TS + 12], 0x000000AA
%endif
    mov ax, 0x28
    ltr ax
    mov ecx, [V + 16]
    mov edi, T
    cmp ecx, 2
    jb %%c
    lea eax, [ecx * 2 + ecx + ((%3) - 1) * 2]
    lea eax, [ecx + 0x51 - 2 + ((%3) - 1) * 2]
    shl eax, 8
    mov al, 0xCD
    stosw
    jmp short %%e
%%c: mov al, 0x9A
    stosb
    xor eax, eax
    stosd
    lea eax, [ecx * 8 + 0xB3 + ((%3) - 1) * 16]
    stosw
%%e: mov eax, 0x45CD
    stosd
    mov ax, 0x23
    mov ds, ax
    mov es, ax
    mov dword [ss:0x37FFC], %%r
    push dword %%r
    push dword 0x23
    push dword 0x00048000
    push dword 0x3202
    push dword 0x1B
    push dword T - 0x30000
    iretd
%%r: inc dword [V + 16]
    cmp dword [V + 16], 4
    jb near %%l
%endmacro
fill:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov eax, 0x5C020901
%macro FL 2
    mov edi, %1
    mov ecx, %2
%%a: stosd
    add eax, 0x01020304
    dec ecx
    jnz %%a
%endmacro
    FL 0x47FC0, 56
    FL 0x40000, 40
    FL 0x4FFF0, 4
    FL 0x49F60, 44
    FL 0x57F60, 44
    FL 0x50000, 8
    FL 0x5FF60, 40
    ret
body:
    mov ax, 0x10
    mov es, ax
    mov esi, CODE_BASE + g2
    mov edi, GD
    mov ecx, (g2e - g2) / 4
    rep movsd
    mov edi, ID
    mov ecx, 0x200
    xor eax, eax
    rep stosd
%macro GT 4
    mov dword [ID + %1 * 8], (%2 << 16) | (%3 - $$)
    mov dword [ID + %1 * 8 + 4], %4
%endmacro
    GT 0, 0x88, hh0, 0x8E00
    GT 1, 0x88, hh1, 0x8E00
    GT 3, 0x88, hh3, 0xEE00
    GT 5, 0x88, hh5, 0x8E00
    GT 6, 0x88, hh6, 0x8E00
    GT 8, 0x88, hh8, 0x8E00
    GT 10, 0x88, hh10, 0x8E00
    GT 11, 0x88, hh11, 0x8E00
    GT 12, 0x88, hh12, 0x8E00
    GT 13, 0x88, hh13, 0x8E00
    GT 14, 0x88, hh14, 0x8E00
    GT 0x40, 0x08, h40, 0xEE00
    GT 0x41, 0x08, gtr, 0xEE00
    GT 0x42, 0x08, gtr, 0xE600
    GT 0x43, 0x08, gtr, 0xEF00
    GT 0x44, 0x08, gtr, 0xE700
    GT 0x45, 0x08, h45, 0xEE00
    GT 0x51, 0x91, gt1, 0xEE00
    GT 0x52, 0x91, gt1, 0xE600
    GT 0x53, 0xA2, gt1, 0xEE00
    GT 0x54, 0xA2, gt1, 0xE600
    mov edi, TS
    mov ecx, 0x1A
    rep stosd
    mov dword [TS + 4], 0x3A000
    mov dword [TS + 8], 0x10
    mov dword [TS + 0x64], 0x00680000
    lgdt [cs:gd2]
    lidt [cs:id2]
    mov ax, 0x28
    ltr ax
    mov eax, cr3                            ; user pages in the first 512 KB
    and eax, 0xFFFFF000
    or dword [eax], 7
    mov ecx, 128
    mov edi, PTAB
.u: or dword [edi], 6
    add edi, 4
    dec ecx
    jnz .u
    mov eax, cr3
    mov cr3, eax
    SG 0x89, 0x67, 1
    SG 0x89, 0xb, 1
    SG 0x89, 0xc, 1
    SG 0x89, 0xd, 1
    SG 0x89, 0xe, 1
    SG 0x89, 0xf, 1
    SG 0x89, 0x10, 1
    SG 0x89, 0x11, 1
    SG 0x89, 0x12, 1
    SG 0x89, 0x13, 1
    SG 0x89, 0x67, 2
    SG 0x89, 0x13, 2
    SG 0x89, 0x14, 2
    SG 0x89, 0x15, 2
    SG 0x89, 0x16, 2
    SG 0x89, 0x17, 2
    SG 0x89, 0x18, 2
    SG 0x89, 0x19, 2
    SG 0x89, 0x1a, 2
    SG 0x89, 0x1b, 2
    SG 0x81, 0x2b, 1
    SG 0x81, 0x5, 1
    SG 0x81, 0x6, 1
    SG 0x81, 0x7, 1
    SG 0x81, 0x8, 1
    SG 0x81, 0x9, 1
    SG 0x81, 0xa, 1
    SG 0x81, 0x2b, 2
    SG 0x81, 0x9, 2
    SG 0x81, 0xa, 2
    SG 0x81, 0xb, 2
    SG 0x81, 0xc, 2
    SG 0x81, 0xd, 2
    SG 0x81, 0xe, 2

    mov al, 1
    out STATUS_PORT, al
    hlt
