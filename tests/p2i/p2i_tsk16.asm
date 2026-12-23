; p2i_tsk16: 16-bit code of level 0 with every table, TSS, page directory and value above 64 KB (cr3sw). The words demanded are ours; those of a real
; Intel processor (i5, /dev/kvm) differ in cases 13 14 (hexadecimal): cases without an answer of the i5's side.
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
; 16-bit code of level 0 with every table, TSS, page directory and value above 64 KB: control and debug registers, LLDT, segment loads, INT and faults through
; 386 and 286 gates, task switches to a 386 and a 286 TSS and back. The same steps from 32-bit code first (cases 1-9, the 286 task 13), then from 16-bit
; code (A-12, 14). The hypervisor's own software does the task switches; it cannot come back from the 286 task (the real words end in case 13)
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
VR  equ 0x2F800                             ; 0 ESP, 4 the first CR3, 8 the resume address, 12 which code goes on
TA  equ 0x40000                             ; the first task
TB  equ 0x42000                             ; a 386 task
TC  equ 0x43000                             ; a 286 task
LD  equ 0x44000
PD2 equ 0x50000                             ; a page directory and its table: 60000h goes to 61000h
PT2 equ 0x51000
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
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x3FF
    dd ID
; the handlers: what is on the stack, in its order: two marks tell the gate's size. ESP is taken back from VR
%macro HX 2
%1: mov eax, 0xFA000000 + %2
    jmp short hx
%endmacro
    HX h01, 0x01
    HX h06, 0x06
    HX h0b, 0x0B
    HX h0c, 0x0C
    HX h0d, 0x0D
    HX h40, 0x40
    HX h41, 0x41
hx: out DATA_PORT, eax
    mov ax, 0x10
    mov ds, ax
    mov ecx, 5
.l: pop eax                                 ; error code, EIP, CS, flags (or halves of them), then what stood there before
    out DATA_PORT, eax
    dec ecx
    jnz .l
    mov eax, esp
    out DATA_PORT, eax
    mov eax, dr6
    out DATA_PORT, eax
    mov esp, [VR]
    cmp byte [VR + 12], 0
    jne .s
    jmp dword [cs:VR - CODE_BASE + 8]
.s: jmp far [cs:VR - CODE_BASE + 8]
; the tasks B and C: 32-bit code
tb: out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    mov eax, cr3
    out DATA_PORT, eax
    mov eax, [MK]
    out DATA_PORT, eax
    str ax
    sldt cx
    shl eax, 16
    mov ax, cx
    out DATA_PORT, eax
    mov ax, 0x0C
    mov es, ax
    mov eax, [es:0]                         ; through the LDT of the new task
    out DATA_PORT, eax
    jmp 0x18:0
    jmp short tb
tc: movzx eax, ax
    out DATA_PORT, eax
    movzx eax, sp
    out DATA_PORT, eax
    movzx eax, bp
    out DATA_PORT, eax
    mov eax, cr3
    out DATA_PORT, eax
    str ax
    sldt cx
    shl eax, 16
    mov ax, cx
    out DATA_PORT, eax
    jmp 0x18:0
    jmp short tc
%macro SAYE 0
    out DATA_PORT, eax
%endmacro
; a step that faults or runs INT: the handler comes back behind it
%macro ST16 1+
    mov dword [dword VR + 8], %%n - $$
    mov dword [dword VR], esp
    %1
%%n:
%endmacro
; ------ the steps: %1 = 32 or 16
%macro STEPS 1
    BEGIN                                   ; 1, A  CR2, all 32 bits
    mov eax, 0x89ABCDEF
    mov cr2, eax
    xor eax, eax
    mov eax, cr2
    SAYE
    mov ebx, 0x7FFF0123
    mov cr2, ebx
    mov esi, cr2
    mov eax, esi
    SAYE
    BEGIN                                   ; 2, B  CR3: another page directory above 64 KB
    mov eax, [dword MK]
    SAYE
    mov eax, PD2 + 0x18
    mov cr3, eax
    jmp short %%a
%%a: mov eax, cr3
    SAYE
    mov eax, [dword MK]
    SAYE
    mov eax, [dword VR + 4]
    mov cr3, eax
    jmp short %%b
%%b: mov eax, [dword MK]
    SAYE
    BEGIN                                   ; 3, C  CR0: WP and AM, then back
    mov eax, cr0
    mov ebx, eax
    or eax, 0x00050000
    mov cr0, eax
    xor eax, eax
    mov eax, cr0
    SAYE
    db 0x0F, 0x01, 0xE0                  ; smsw eax (written out: the assemblers do not agree on the prefix)
    movzx eax, ax
    SAYE
    mov cr0, ebx
    mov eax, cr0
    SAYE
    BEGIN                                   ; 4, D  DR0-DR3, DR6, DR7: no breakpoint on
    mov eax, 0x12345678
    mov dr0, eax
    mov eax, 0x9ABC0001
    mov dr1, eax
    mov eax, 0xFFFF0002
    mov dr2, eax
    mov eax, 0x00018003
    mov dr3, eax
    mov eax, 0x89AB0400
    mov dr7, eax
    mov eax, dr0
    SAYE
    mov eax, dr1
    SAYE
    mov eax, dr2
    SAYE
    mov eax, dr3
    SAYE
    mov eax, dr7
    SAYE
    mov eax, 0xFFFF0FF0
    mov dr6, eax
    BEGIN                                   ; 5, E  DR7.GD: #DB
    mov eax, 0x00002400
    mov dr7, eax
    mov eax, 0x11111111
    ST16 mov dr3, eax
    mov eax, dr3
    SAYE
    mov eax, 0x00000400
    mov dr7, eax
    mov eax, 0xFFFF0FF0
    mov dr6, eax
    BEGIN                                   ; 6, F  LLDT and a segment from the LDT, bases above 64 KB
    mov ax, 0x30
    lldt ax
    mov ax, 0x0C
    mov es, ax
    mov eax, [es:dword 0]
    SAYE
    mov eax, 0x5AA50000 + %1
    mov [es:dword 0x10], eax
    mov eax, [dword MK + 0x10]
    SAYE
    lar eax, [cs:%%w - $$]
    SAYE
    lsl eax, [cs:%%w - $$]
    SAYE
    mov ax, 0x10                            ; (the first task's TSS names no LDT)
    mov es, ax
    jmp short %%c
%%w: dw 0x0C
%%c:
    BEGIN                                   ; 7, 10 INT and #GP(selector) through 386 gates
    mov dword [dword 0x37FF0], 0xEEEE0001
    mov dword [dword 0x37FF4], 0xEEEE0002
    mov dword [dword 0x37FF8], 0xEEEE0003
    mov dword [dword 0x37FFC], 0xEEEE0004
    ST16 int 0x40
    mov ax, 0xABCC
    ST16 mov gs, ax
    BEGIN                                   ; 8, 11 the same through 286 gates
    mov byte [dword ID + 13 * 8 + 5], 0x86
    ST16 int 0x41
    mov ax, 0xABCC
    ST16 mov gs, ax
    mov byte [dword ID + 13 * 8 + 5], 0x8E
    BEGIN                                   ; 9, 12 a 386 task and back
    mov eax, 0x13570000 + %1
    mov ebx, 0x24680000
    mov ecx, 0x36900001
    mov edx, 0x48C00002
    mov esi, 0x5AF00003
    mov edi, 0x6D200004
    mov ebp, 0x7F500005
    jmp 0x20:0
    pushfd
    add eax, ebx
    rol eax, 3
    add eax, ecx
    rol eax, 3
    add eax, edx
    rol eax, 3
    add eax, esi
    rol eax, 3
    add eax, edi
    rol eax, 3
    add eax, ebp
    SAYE
    pop eax
    and eax, 0xFFFFFF2A
    SAYE
    mov eax, esp
    SAYE
    mov eax, cr3
    SAYE
    mov eax, [dword MK]
    SAYE
    mov eax, [dword TB + 0x20]
    SAYE
    mov eax, [dword TA + 0x20]
    sub eax, %%back - $$
    SAYE
%%back:
%endmacro
%macro STEP286 0
    BEGIN                                   ; 13, 14 a 286 task and back
    mov ebp, 0x7F500005
    jmp 0x28:0
    mov eax, ebp
    SAYE
    mov eax, esp
    SAYE
    mov eax, cr3
    SAYE
    movzx eax, word [dword TC + 0x1A]
    SAYE
%endmacro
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
    IG 1, h01, 0x8E
    IG 6, h06, 0x8E
    IG 11, h0b, 0x8E
    IG 12, h0c, 0x8E
    IG 13, h0d, 0x8E
    IG 0x40, h40, 0x8E
    IG 0x41, h41, 0x86
    mov edi, TA                             ; TA, TB, TC, the LDT
    mov ecx, 0x1400
    xor eax, eax
    rep stosd
    mov edi, PD2                            ; the second directory
    mov ecx, 0x400
    rep stosd
    mov eax, cr3
    mov [VR + 4], eax
    mov dword [PD2], PT2 + 7
    mov edi, PT2
    mov ecx, 0x400
    mov eax, 7
.p: stosd
    add eax, 0x1000
    dec ecx
    jnz .p
    mov dword [PT2 + (MK >> 12) * 4], 0x61007
    mov dword [MK], 0x0BD0BD00
    mov dword [MK + 0x1000], 0x1EE1EE00
    mov eax, cr3
    mov [TA + 0x1C], eax
    mov word [TA + 0x66], 0x68
    mov dword [TA + 4], 0x3A000
    mov dword [TA + 8], 0x10
    mov dword [TB + 0x1C], PD2
    mov dword [TB + 0x24], 2
    mov dword [TB + 0x28], 0xC0DEC0DE
    mov dword [TB + 0x38], 0x36000
    mov dword [TB + 0x4C], 0x08
    mov dword [TB + 0x50], 0x10
    mov dword [TB + 0x54], 0x10
    mov dword [TB + 0x60], 0x30
    mov word [TB + 0x66], 0x68
    mov word [TC + 0x10], 2
    mov word [TC + 0x12], 0xC1DE
    mov word [TC + 0x1A], 0x7E00
    mov word [TC + 0x1C], 0xBBBB
    mov word [TC + 0x24], 0x08
    mov word [TC + 0x26], 0x10
    mov word [TC + 0x28], 0x10
    mov word [TC + 0x2A], 0x30
    mov dword [LD + 8], (MK << 16) | 0xFFFF ; LDT entry 0C: data at MK
    mov dword [LD + 12], 0x00009300 | (MK >> 16)
    lgdt [cs:gd2]
    lidt [cs:id2]
    mov ax, 0x18
    ltr ax
    mov esp, 0x38000
    mov dword [VR + 12], 0
    mov dword [TB + 0x20], tb - $$
    mov word [TC + 0x0E], tc - $$
    STEPS 32
    mov dword [VR + 12], 0x38               ; (hx: a far pointer to 16-bit code)
    mov dword [TB + 0x20], tb - $$
    mov word [TC + 0x0E], tc - $$
    mov esp, 0x38000
    jmp 0x38:(low - $$)
BITS 16
low:
    lgdt [cs:gd2 - $$]                      ; (24 bits of the base are enough here)
    lidt [cs:id2 - $$]
    STEPS 16
    jmp dword 0x08:(mid - $$)
BITS 32
mid:
    STEP286
    mov word [TC + 0x0E], tc - $$
    jmp 0x38:(low2 - $$)
BITS 16
low2:
    STEP286
    jmp dword 0x08:(high - $$)
BITS 32
high:

    mov al, 1
    out STATUS_PORT, al
    hlt
