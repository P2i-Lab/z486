; p2i_nmihold: NMI behind MOV SS and POP SS: never at the boundary behind them, never lost (nmikeep). The words demanded are ours; those of a real
; Intel processor (i5, /dev/kvm) differ in cases 1 2 3 4 5 6 7 8 9 a b c d e f 10 11 12 13 14 15 16 17 18 19 1a 1b 1c 1d 1e 1f 20 21 22 23 24 25 26 27
; 28 29 2a 2b 2c 2d 2e 2f 30 31 32 33 34 35 36 (hexadecimal): KVM delivers an NMI at once, so every case differs: only ours count.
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
; NMI behind MOV SS and POP SS. The bench raises it N instructions behind the OUT (port F0). Its handler shows where it was taken.
;  A later Intel processor under KVM takes it at once, so only this processor's words count: never the instruction right behind the
;  first load of SS (Intel486 manual, MOV and POP: NMI is inhibited until after the next instruction).
WV      equ 0x00020700
%macro SETG 4
    mov eax, %3
    mov [%1], ax
    mov word [%1 + 2], %2
    mov word [%1 + 4], (%4) << 8
    shr eax, 16
    mov [%1 + 6], ax
%endmacro
    jmp near go
hnmi:
    push eax
    mov eax, [esp + 4]
    sub eax, [WV + 16]
    or eax, 0xFA020000
    out DATA_PORT, eax
    pop eax
    iretd
go: SETG CODE_BASE + idt + 2 * 8, 0x08, hnmi, 0x8E
    mov dword [WV], 0x10
%macro NM 3                     ; NOPs in front, instructions counted by the bench, the instruction
    BEGIN
    mov dword [WV + 16], %%i
    mov dx, 0xF0
    mov eax, %2
    out dx, ax
    mov dx, 0xE8
    mov al, 2
    push dword 0x10
    out dx, al
    times %1 nop
%%i:%3
    times 8 nop
    mov esp, 0x38000
%endmacro
    NM 0, 1, {mov ss, [WV]}
    NM 1, 1, {mov ss, [WV]}
    NM 2, 1, {mov ss, [WV]}
    NM 3, 1, {mov ss, [WV]}
    NM 4, 1, {mov ss, [WV]}
    NM 5, 1, {mov ss, [WV]}
    NM 0, 2, {mov ss, [WV]}
    NM 1, 2, {mov ss, [WV]}
    NM 2, 2, {mov ss, [WV]}
    NM 3, 2, {mov ss, [WV]}
    NM 4, 2, {mov ss, [WV]}
    NM 5, 2, {mov ss, [WV]}
    NM 0, 3, {mov ss, [WV]}
    NM 1, 3, {mov ss, [WV]}
    NM 2, 3, {mov ss, [WV]}
    NM 3, 3, {mov ss, [WV]}
    NM 4, 3, {mov ss, [WV]}
    NM 5, 3, {mov ss, [WV]}
    NM 0, 1, {pop ss}
    NM 1, 1, {pop ss}
    NM 2, 1, {pop ss}
    NM 3, 1, {pop ss}
    NM 4, 1, {pop ss}
    NM 5, 1, {pop ss}
    NM 0, 2, {pop ss}
    NM 1, 2, {pop ss}
    NM 2, 2, {pop ss}
    NM 3, 2, {pop ss}
    NM 4, 2, {pop ss}
    NM 5, 2, {pop ss}
    NM 0, 3, {pop ss}
    NM 1, 3, {pop ss}
    NM 2, 3, {pop ss}
    NM 3, 3, {pop ss}
    NM 4, 3, {pop ss}
    NM 5, 3, {pop ss}
    NM 0, 1, {pop ds}
    NM 1, 1, {pop ds}
    NM 2, 1, {pop ds}
    NM 3, 1, {pop ds}
    NM 4, 1, {pop ds}
    NM 5, 1, {pop ds}
    NM 0, 2, {pop ds}
    NM 1, 2, {pop ds}
    NM 2, 2, {pop ds}
    NM 3, 2, {pop ds}
    NM 4, 2, {pop ds}
    NM 5, 2, {pop ds}
    NM 0, 3, {pop ds}
    NM 1, 3, {pop ds}
    NM 2, 3, {pop ds}
    NM 3, 3, {pop ds}
    NM 4, 3, {pop ds}
    NM 5, 3, {pop ds}

    mov al, 1
    out STATUS_PORT, al
    hlt
