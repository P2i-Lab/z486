; p2i_tskflg: the flags in the frame of a fault, or of the T bit's trap, at the end of a task switch: the new task's (tssflg). The words demanded are
; ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 5 6 7 8 9 a b c d e f 10 11 12 13 14 15 16 17 18 (hexadecimal): the i5's side
; ends at the fifth case.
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
; the flags in the frame of a fault (or of the T bit's #DB) that ends a task switch: the new task's, with NT when the switch is a nested one.
; Ways in: JMP, CALL, INT by a task gate, INT from virtual-8086 mode; the new task: good, DS, ES, CS or GS not present, T bit. (SS or the LDT not present leave no stack for the handler)
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
VR  equ 0x2F800                             ; 0: ESP, 8: the way back
TA  equ 0x40000                             ; the first task
TB  equ 0x42000                             ; the task that is entered
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC TA, 0x67, 0x89, 0x0                ; 18
    DESC TB, 0x67, 0x89, 0x0                ; 20
    DESC 0, 0xFFFFF, 0x13, 0xC              ; 28 data, not present
    DESC CODE_BASE, 0xFFFFF, 0x1B, 0xC      ; 30 code, not present
    DESC 0x44000, 0x1F, 0x02, 0x0           ; 38 LDT, not present
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 40 data
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x3FF
    dd ID
%macro SAYE 0
    out DATA_PORT, eax
%endmacro
%macro HX 3                                 ; label, mark, words
%1: push eax
    push ds
    mov eax, 0xFA000000 + %2
    SAYE
    mov ax, 0x10
    mov ds, ax
    mov ecx, %3
    lea esi, [esp + 8]
    jmp near hx
%endmacro
    HX h01, 0x01, 3
    HX h06, 0x06, 3
    HX h0a, 0x0A, 4
    HX h0b, 0x0B, 4
    HX h0c, 0x0C, 4
    HX h0d, 0x0D, 4
    HX h0e, 0x0E, 4
hx: mov eax, [ss:esi]
    add esi, 4
    SAYE
    dec ecx
    jnz hx
    str ax
    SAYE
    pushfd
    pop eax
    and eax, 0xFFFFFF2A
    SAYE
out1:                                       ; back to the first task, whatever the flags say
    mov ax, 0x10
    mov ds, ax
    mov eax, [TB]
    SAYE
    mov eax, [VR]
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
    mov byte [GD + 0x18 + 5], 0x89
    jmp 0x18:0
; ------ the task B, when it starts
tb: pushfd
    pop eax
    SAYE
    mov eax, 0x600D600D
    SAYE
    jmp out1
align 4
wtab: dd w0, w1, w2, w3
ftab: dd f0, f1, f2, f3, f4, f5
f0: ret
f1: mov dword [TB + 0x54], 0x28             ; DS
    ret
f2: mov dword [TB + 0x48], 0x28             ; ES
    ret
f3: mov dword [TB + 0x4C], 0x30             ; CS
    ret
f4: mov dword [TB + 0x5C], 0x28             ; GS
    ret
f5: mov word [TB + 0x64], 1                 ; T
    ret
w0: xor eax, eax
    jmp 0x20:0
w1: xor eax, eax
    call 0x20:0
w2: xor eax, eax
    int 0x42
w3: push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x2000
    push dword 0x8000
    push dword 0x23046
    push dword CODE_BASE >> 4
    push dword sv - $$
    iretd
BITS 16
sv: int 0x42
BITS 32
step:                                       ; EBX = the way in, EDI = what is wrong
    mov dword [TB + 0x20], tb - $$
    mov dword [TB + 0x24], 0x3897           ; OF, IOPL 3, SF, AF, PF, CF
    mov dword [TB + 0x38], 0x36000
    mov dword [TB + 0x4C], 0x08
    mov dword [TB + 0x50], 0x40
    mov dword [TB + 0x54], 0x10
    mov dword [TB + 0x48], 0x10
    mov dword [TB + 0x5C], 0x10
    mov dword [TB + 0x60], 0
    mov word [TB + 0x64], 0
    mov byte [GD + 0x20 + 5], 0x89
    mov dword [VR], esp
    mov dword [VR + 8], back - $$
    call [cs:ftab + edi * 4]
    jmp [cs:wtab + ebx * 4]
back:
    str ax
    SAYE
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
    IG 1, h01, 0x8E
    IG 6, h06, 0x8E
    IG 10, h0a, 0x8E
    IG 11, h0b, 0x8E
    IG 12, h0c, 0x8E
    IG 13, h0d, 0x8E
    IG 14, h0e, 0x8E
    mov dword [ID + 0x42 * 8], 0x200000     ; INT 42h: a task gate, level 3
    mov dword [ID + 0x42 * 8 + 4], 0xE500
    mov edi, TA
    mov ecx, 0x1000
    xor eax, eax
    rep stosd
    mov eax, cr3
    mov [TA + 0x1C], eax
    mov [TB + 0x1C], eax
    mov word [TA + 0x66], 0x68
    mov word [TB + 0x66], 0x68
    mov dword [TA + 4], 0x3A000
    mov dword [TA + 8], 0x10
    lgdt [cs:gd2]
    lidt [cs:id2]
    mov ax, 0x18
    ltr ax
    mov esp, 0x38000
%assign F 0
%rep 6
%assign W 0
%rep 4
    BEGIN                                   ; good 1-4, DS 5-8, ES 9-C, CS D-10, GS 11-14, T 15-18: JMP, CALL, INT, INT from V86
    mov ebx, W
    mov edi, F
    call step
%assign W W + 1
%endrep
%assign F F + 1
%endrep

    mov al, 1
    out STATUS_PORT, al
    hlt
