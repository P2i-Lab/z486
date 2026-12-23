; p2i_sshold: what holds back the debug exceptions behind a load of SS; traps next to other events; DR7 behind task switches (sshold). The words
; demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 5 6 7 c (hexadecimal): KVM runs task switches and MOV SS under TF
; its own way.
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
; what holds back the debug exceptions behind a load of SS; traps next to other events; task switches and DR7; reads through high pages
INSN    equ 0x00020408
FLG     equ 0x0002040C          ; bit 0: set RF in the image, bit 2: keep TF
CNTR    equ 0x00020410
WV      equ 0x00020700
%macro SETG 4
    mov eax, %3
    mov [%1], ax
    mov word [%1 + 2], %2
    mov word [%1 + 4], (%4) << 8
    shr eax, 16
    mov [%1 + 6], ax
%endmacro
    jmp near ya_go
hdb:                            ; #DB: 1, DR6, EIP - INSN, RF and TF pushed
    push eax
    mov eax, 0xFA000001
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    mov eax, [esp + 4]
    sub eax, [INSN]
    out DATA_PORT, eax
    mov eax, [esp + 12]
    and eax, 0x10100
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    inc dword [CNTR]
    cmp dword [CNTR], 6
    jb .on
    mov dr7, eax
    and dword [esp + 12], ~0x100
.on:
    test byte [FLG], 4
    jnz .tf
    and dword [esp + 12], ~0x100
.tf:
    test byte [FLG], 1
    jz .x
    or dword [esp + 12], 0x10000
.x: pop eax
    iretd
hde:push dword 0                ; #DE, INT3: as the skeleton's handlers without an error code
    mov eax, 0xFA000000
    jmp near fault
hbp:push dword 0
    mov eax, 0xFA000003
    jmp near fault
%macro SC 2                     ; DR0, DR7: ready for a case
    BEGIN
    mov dword [FLG], 1
    mov dword [CNTR], 0
    mov dword [INSN], %%i
    mov dword [WV], 0x10
    mov dword [WV + 4], 0x38000 - 16
    mov dword [WV + 8], 0x10
    mov dword [WV + 12], 0x10
    mov ecx, %1
    mov dr0, ecx
    xor ecx, ecx
    mov dr6, ecx
    xor ebx, ebx
    mov ebp, esp
    mov edx, %2
    mov dr7, edx
%%i:
%endmacro
%macro SE 0
    xor ecx, ecx
    mov dr7, ecx
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x38000
    OUTR ebx
%endmacro
ya_go:
    SETG CODE_BASE + idt + 1 * 8, 0x08, hdb, 0x8E
    SETG CODE_BASE + idt + 0 * 8, 0x08, hde, 0x8E
    SETG CODE_BASE + idt + 3 * 8, 0x08, hbp, 0x8E
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF      ; 28h: a copy of the data segment
    mov dword [CODE_BASE + gdt + 0x2C], 0x00CF9300
    ; 1 POP SS from a watched stack slot (the push hits it first)
    SC 0x38000 - 4, 0x000F0402
    push dword 0x10
    pop ss
    nop
    inc ebx
    SE
    ; 2 LSS from a watched pointer (the first dword is the offset)
    SC WV + 8, 0x000F0402
    mov dword [WV + 8], 0x00037FF0
    mov dword [WV + 12], 0x10
    lss esp, [WV + 8]
    nop
    inc ebx
    SE
    ; 3 POP DS from a watched slot
    SC 0x38000 - 4, 0x000F0402
    push dword 0x10
    pop ds
    nop
    inc ebx
    SE
    ; 4 an instruction breakpoint behind POP SS
    SC CODE_BASE + b4, 0x00000402
    push dword 0x10
    pop ss
b4: nop
    inc ebx
    SE
    ; 5 an instruction breakpoint behind LSS
    SC CODE_BASE + b5, 0x00000402
    mov dword [WV + 8], 0x00037FF0
    mov dword [WV + 12], 0x10
    lss esp, [WV + 8]
b5: nop
    inc ebx
    SE
    ; 6 an instruction breakpoint two instructions behind MOV SS
    SC CODE_BASE + b6, 0x00000402
    mov ax, 0x10
    mov ss, ax
    nop
b6: nop
    inc ebx
    SE
    ; 7 an instruction breakpoint behind STI
    SC CODE_BASE + b7, 0x00000402
    sti
b7: nop
    cli
    inc ebx
    SE
    ; 8 a data breakpoint on the instruction behind MOV SS
    SC WV + 4, 0x000F0402
    mov ax, 0x10
    mov ss, ax
    mov esp, [WV + 4]
    nop
    inc ebx
    SE
    ; 9 MOV SS twice, the first one watched
    SC WV, 0x000F0402
    mov ss, [WV]
    mov ss, [WV + 8]
    nop
    inc ebx
    SE
    ; 10 MOV SS that faults (null) with a watched operand
    SC WV + 8, 0x000F0402
    mov dword [WV + 8], 0
    TRY {mov ss, [WV + 8]}
    inc ebx
    SE
    ; 11 a watched operand read by an instruction that faults afterwards (DIV by zero)
    SC WV + 8, 0x000F0402
    mov dword [WV + 8], 0
    mov eax, 5
    xor edx, edx
    xor ecx, ecx
    mov dr6, ecx
    TRY {div dword [WV + 8]}
    mov ecx, dr6
    and ecx, 15
    OUTR ecx
    SE
    ; 12 an instruction breakpoint on an instruction that faults
    SC CODE_BASE + b12, 0x00000402
    mov dword [RESUME], q12
b12:ud2
q12:
    inc ebx
    SE
    ; 13 a data breakpoint, INT 80h follows
    SC WV + 8, 0x000F0402
    mov dword [WV + 8], 3
    push dword [WV + 8]
    TRY {int3}
    SE
    ; 14 a word watch hit by a byte beside it, then by its second byte
    SC WV + 8, 0x00070402
    mov al, [WV + 10]
    mov al, [WV + 9]
    SE
    ; 15 a dword watch and an unaligned word that ends in it
    SC WV + 8, 0x000F0402
    mov ax, [WV + 7]
    nop
    SE
    ; 16 an unaligned word that crosses out of the dword
    SC WV + 12, 0x000F0402
    mov ax, [WV + 11]
    nop
    SE
    ; 17 two watched operands of one MOVSD
    SC WV + 8, 0x00DF040A
    mov eax, WV + 0x10
    mov dr1, eax
    mov esi, WV + 8
    mov edi, WV + 0x10
    movsd
    nop
    SE
    ; 18 a watched write only, read and written by ADD
    SC WV + 8, 0x000D0402
    mov eax, [WV + 8]
    add dword [WV + 8], 1
    nop
    SE
    ; 19 XCHG with a write watch
    SC WV + 8, 0x000D0402
    xchg eax, [WV + 8]
    nop
    SE
    ; 20 PUSHA over a watched slot
    SC 0x38000 - 16, 0x000D0402
    pushad
    nop
    add esp, 32
    SE
    ; 21 ENTER / LEAVE over a watched slot
    SC 0x38000 - 4, 0x000F0402
    enter 8, 0
    nop
    leave
    nop
    SE
    ; 22 a far call's pushed selector
    SC 0x38000 - 4, 0x000D0402
    call 0x08:f22
    SE
    jmp short e22
f22:inc ebx
    retf
e22:
    ; 23 a watched GDT entry read by a segment load
    SC CODE_BASE + gdt + 0x28, 0x000F0402
    mov ax, 0x28
    mov es, ax
    nop
    SE
    ; 24 the same entry, its accessed bit already set, LSL
    SC CODE_BASE + gdt + 0x2C, 0x000F0402
    mov ax, 0x28
    lsl ecx, ax
    nop
    SE
    ; 25 LES of a watched pointer's selector
    SC WV + 12, 0x000F0402
    mov dword [WV + 8], 0x1234
    mov dword [WV + 12], 0x10
    les ecx, [WV + 8]
    nop
    SE
    ; 26 LGDT's watched pointer
    SC WV + 8, 0x000F0402
    sgdt [WV + 8]
    nop
    SE
    mov ax, 0x10
    mov es, ax

    mov al, 1
    out STATUS_PORT, al
    hlt
