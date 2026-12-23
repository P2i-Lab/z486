; p2i_x87opm: the x87's memory forms, with LOCK, with CR0.TS (escud). The words demanded are ours; those of a real Intel processor (i5, /dev/kvm)
; differ in case 282203ff (hexadecimal): FISTTP, of a later processor: #UD here.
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
; the x87's memory forms (D8-DF, /0-/7 with [EDI]): #UD or the status and tag words behind it
    jmp op_go
op_c: dd 0x3F400000                     ; 0.75
op_go:
    fninit
    fld1
    fldpi
    fld dword [CODE_BASE + op_c]
    fnsave [0x24000]
    and dword [0x24000], 0xFFFF
    and dword [0x24004], 0xFFFF
    and dword [0x24008], 0xFFFF
    mov dword [0x2400C], 0
    mov dword [0x24010], 0
    mov dword [0x24014], 0
    mov dword [0x24018], 0
    mov ebp, 0                          ; bits 5-3 the first byte, bits 2-0 /r
.l: mov esi, 0x24000
    mov edi, 0x22000
    mov ecx, 27
    cld
    rep movsd
    fninit
    fld1
    fldpi
    fld dword [CODE_BASE + op_c]
    mov eax, ebp                        ; the instruction and a RET at 21000h
    shr eax, 3
    add eax, 0xD8
    mov ecx, ebp
    and ecx, 7
    shl ecx, 3
    or ecx, 7
    mov ah, cl
    mov byte [0x21002], 0xC3
    mov [0x21000], ax
    mov ecx, cr0
    mov cr0, ecx
    mov dword [ss:RESUME], .bad
    mov edi, 0x22000
    mov edx, 0x21000 - CODE_BASE
    call edx
    fnstenv [0x23000]
    mov eax, [0x23004]
    shl eax, 16
    mov ax, [0x23008]
    out DATA_PORT, eax
    fnclex
    jmp .n
.bad:
    mov eax, 0xBAD00000
    or eax, ebp
    out DATA_PORT, eax
.n: inc ebp
    cmp ebp, 0x1E
    je .n
    cmp ebp, 0x40
    jb .l
    jmp op_e
op_e:
; the same with LOCK, and three undefined forms with CR0.TS set (which exception comes first)
    BEGIN
    TRY db 0xF0, 0xD9, 0xE8             ; LOCK FLD1
    BEGIN
    TRY db 0xF0, 0xD8, 0x05, 0x00, 0x00, 0x02, 0x00     ; LOCK FADD m32

    mov al, 1
    out STATUS_PORT, al
    hlt
