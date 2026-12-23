; p2i_dbhz: DR7 written while a kept breakpoint match waits, and byte shifts of the high bytes with the whole register read right behind (dbghit,
; hzmask). The words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in case 5 (hexadecimal): DR6 shows the match of a
; breakpoint that is not enabled on the i5.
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
; h_tm9: DR7 written while EIP or a kept match meets a breakpoint that this very write enables or disables; byte shifts of the high bytes with the
; whole register read right behind (the last two timing-only changes of 2026-12-23: dbghit, hzmask)
INSN    equ 0x00020408
CNTR    equ 0x00020410
WV      equ 0x00020700          ; watched
%macro SETG 4
    mov eax, %3
    mov [%1], ax
    mov word [%1 + 2], %2
    mov word [%1 + 4], (%4) << 8
    shr eax, 16
    mov [%1 + 6], ax
%endmacro
    jmp near h9_go
h9db:
    push eax
    mov eax, 0xFA000001
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    mov eax, [esp + 4]
    sub eax, [INSN]
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    inc dword [CNTR]
    cmp dword [CNTR], 6
    jb .on
    mov dr7, eax
.on: or dword [esp + 12], 0x10000        ; RF
    pop eax
    iretd
%macro OFF7 0
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
%endmacro
; the write of DR7 (value %1) stands at the address %2 of a breakpoint, instructions %3 behind it
%macro W7 3+
    BEGIN
    mov dword [CNTR], 0
    mov dword [INSN], %%at
    mov eax, CODE_BASE + %%at + %2
    mov dr0, eax
    mov eax, CODE_BASE + %%nx
    mov dr1, eax
    mov ebx, 0x22
    mov eax, %1
    jmp short %%at
    align 16
%%at: mov dr7, eax
%%nx: %3
    nop
    OFF7
    OUTR ebx
%endmacro
; a data breakpoint's access, then the write of DR7 right behind it
%macro D7 3+                    ; DR7 before, DR7 written, the access
    BEGIN
    mov dword [CNTR], 0
    mov dword [INSN], %%at
    mov eax, WV
    mov dr0, eax
    mov dr1, eax
    mov ecx, %2
    mov eax, %1
    mov dr7, eax
    mov ebx, 0x33
    jmp short %%at
    align 16
%%at: %3
    mov dr7, ecx
    inc ebx
    nop
    OFF7
    OUTR ebx
    mov eax, [WV]
    OUTR eax
%endmacro
; a byte shift %1 of register %2, then its whole register %3 read, as a source, an address, a store
%macro S8 3
    BEGIN
    mov ecx, 3
    mov %3, 0x00020781
    shl %2, 1
    %1
    mov esi, %3
    OUTR esi
    mov %3, 0x00020781
    %1
    lea esi, [%3 + 5]
    OUTR esi
    mov %3, 0x00020781
    %1
    mov [WV], %3
    mov esi, [WV]
    OUTR esi
    mov %3, 0x00020781
    %1
    add %3, 7
    OUTR %3
    mov esi, esp
    mov %3, 0x00020781
    %1
    push %3
    pop esi
    OUTR esi
%endmacro
h9_go:
    SETG CODE_BASE + idt + 1 * 8, 0x08, h9db, 0x8E
    mov dword [WV], 0x11223344
    W7 0x00000401, 0, inc ebx                    ; 1 enabled by the instruction that stands at it
    W7 0x00000404, 0, inc ebx                    ; 2 the next instruction's, by the same write
    W7 0x00000405, 0, inc ebx                    ; 3 both
    W7 0x00000404, 0, mov [WV], ebx              ; 4
    W7 0x00000401, 3, inc ebx                    ; 5 the next instruction's, DR0
    W7 0x00000404, 0, shl ebx, 3                 ; 6
    D7 0x00000400, 0x000D0401, mov [WV], ebx     ; 7 off at the write, on right behind
    D7 0x000D0401, 0x00000400, mov [WV], ebx     ; 8 on at the write, off right behind
    D7 0x000D0401, 0x000D0401, mov [WV], ebx     ; 9 on and on
    D7 0x000F0401, 0x00000400, mov edx, [WV]     ; a a read
    D7 0x000F0401, 0x00F00404, mov edx, [WV]     ; b another one enabled
    D7 0x00000400, 0x000F0401, mov edx, [WV]     ; c
    D7 0x000D0401, 0x00000400, push dword [WV]   ; d
    pop eax
    S8 {shl ah, 3}, ah, eax                      ; e
    S8 {shl bh, 3}, bh, ebx
    S8 {shl dh, cl}, dh, edx
    S8 {shr ah, cl}, ah, eax
    S8 {sar bh, cl}, bh, ebx
    S8 {rol dh, cl}, dh, edx
    S8 {ror ah, 2}, ah, eax
    S8 {rcl bh, 1}, bh, ebx
    S8 {shl al, cl}, al, eax
    S8 {shl bl, cl}, bl, ebx
    S8 {sar dl, 3}, dl, edx
    OFF7

    mov al, 1
    out STATUS_PORT, al
    hlt
