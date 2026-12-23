; p2i_x87wait: an x87 exception that waits, then every kind of ESC opcode under CR0's TS, EM and MP: which exception comes. The words demanded are a
; real Intel processor's (i5, /dev/kvm).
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
; an x87 exception that waits, then an instruction: which exception comes (#UD 06, #MF 10, #NM 07)? Undefined ESC opcodes, the instructions
; that do not look at it (FN...), WAIT, with CR0's TS, EM and MP bits
    mov eax, 0x00080000 + (mf - $$)         ; gates 07 and 10h
    mov dword [CODE_BASE + idt + 0x10 * 8], eax
    mov dword [CODE_BASE + idt + 0x10 * 8 + 4], 0x00008E00
    mov eax, 0x00080000 + (nm - $$)
    mov dword [CODE_BASE + idt + 7 * 8], eax
    mov dword [CODE_BASE + idt + 7 * 8 + 4], 0x00008E00
    mov eax, cr0
    or eax, 0x20                            ; NE
    mov cr0, eax
    mov esi, eax
    jmp go
nm: push dword 0
    mov eax, 0xFA000007
    jmp fault
mf: push dword 0
    mov eax, 0xFA000010
    jmp fault
%macro PEND 2+                              ; CR0's bits, the instruction
    BEGIN
    mov eax, esi
    mov cr0, eax
    fninit
    mov word [0x23100], 0x0372              ; ZE and IE unmasked... (bits 2 and 0 clear)
    and word [0x23100], 0xFFFA
    fldcw [0x23100]
    fld1
    fldz
    fdivp st1, st0
    mov eax, esi
    or eax, %1
    mov cr0, eax
    mov ebx, 0x23200
    mov eax, 0x5A5A1234
    TRY %2
    mov ecx, eax
    mov cr0, esi
    out DATA_PORT, eax
    fnstsw ax
    movzx eax, ax
    out DATA_PORT, eax
    fnclex
%endmacro
%macro SET 1                                ; the set under CR0's bits %1
    PEND %1, db 0xD9, 0xD1                  ; undefined
    PEND %1, db 0xD9, 0xE2
    PEND %1, db 0xD9, 0xEF
    PEND %1, db 0xDB, 0xE5
    PEND %1, db 0xDB, 0xFF
    PEND %1, db 0xDB, 0x23                  ; DB /4 with memory
    PEND %1, db 0xD9, 0x0B                  ; D9 /1
    PEND %1, db 0xDD, 0x2B                  ; DD /5
    PEND %1, db 0xDF, 0xE1                  ; DF E1
    PEND %1, db 0xDE, 0xD8
    PEND %1, db 0xDB, 0x33                  ; DB /6
    PEND %1, fnop
    PEND %1, fwait
    PEND %1, fnstsw ax
    PEND %1, fnstcw [ebx]
    PEND %1, fnclex
    PEND %1, fninit
    PEND %1, fld1
    PEND %1, fst dword [ebx]
%endmacro
go:
    SET 0
    SET 8                                   ; TS
    SET 4                                   ; EM
    SET 2                                   ; MP
    SET 10                                  ; TS and MP
    mov cr0, esi

    mov al, 1
    out STATUS_PORT, al
    hlt
