; p2i_ifpend: an interrupt gate that is refused, then the fault's own gate: IF in that handler follows the gate in use only (ifpend). The words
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
; a gate that is refused (its selector, its offset, not present), then the fault's own gate: IF in that handler follows the gate in use only
; words of a case: CA0000nn; FD/FB + the handler's own RF, TF, IF, DF; the error code; the same flags in the frame
%define IFT 0x2D000
    jmp ifgo
align 4
ifd: dw 0x40 * 8 - 1
    dd IFT
mkg:                                        ; EBX = vector, ECX = selector, EDX = offset, AH = access byte
    lea edi, [IFT + ebx * 8]
    mov [edi], dx
    mov [edi + 2], cx
    mov al, 0
    mov [edi + 4], ax
    push edx
    shr edx, 16
    mov [edi + 6], dx
    pop edx
    ret
ih13:
    pushfd
    pop eax
    and eax, 0x10700
    or eax, 0xFD000000
    jmp short ihc
ih11:
    pushfd
    pop eax
    and eax, 0x10700
    or eax, 0xFB000000
ihc:
    out DATA_PORT, eax
    mov eax, [esp]
    out DATA_PORT, eax
    mov eax, [esp + 12]
    and eax, 0x10700
    out DATA_PORT, eax
    mov esp, 0x38000
    jmp dword [ss:RESUME]
ihok:                                       ; a gate that is taken: the same three words, F0 in front
    pushfd
    pop eax
    and eax, 0x10700
    or eax, 0xF0000000
    out DATA_PORT, eax
    mov eax, [esp]
    sub eax, [ss:RESUME]
    out DATA_PORT, eax
    mov eax, [esp + 8]
    and eax, 0x10700
    out DATA_PORT, eax
    mov esp, 0x38000
    jmp dword [ss:RESUME]
%macro IFC 5                                ; access byte of gate 30h, its selector, its offset, access byte of gates 11 and 13, EFLAGS before
    BEGIN
    mov ebx, 0x30
    mov ecx, %2
    mov edx, %3
    mov ah, %1
    call mkg
    mov ebx, 13
    mov ecx, 8
    mov edx, ih13
    mov ah, %4
    call mkg
    mov ebx, 11
    mov edx, ih11
    mov ah, %4
    call mkg
    mov dword [ss:RESUME], %%n
    push dword %5
    popfd
    int 0x30
%%n:
    push dword 2
    popfd
%endmacro
ifgo:
    mov byte [CODE_BASE + gdt + 0x48 + 5], 0x19     ; 48 = code, not present
    mov word [CODE_BASE + gdt + 0x38], 0x0FFF       ; 38 = code, its limit FFFh
    mov byte [CODE_BASE + gdt + 0x38 + 5], 0x9B
    mov byte [CODE_BASE + gdt + 0x38 + 6], 0x40
    lgdt [CODE_BASE + gdt_desc]
    lidt [CODE_BASE + ifd]
%assign fl 0x202
%rep 2
%assign g2 0x8E
%rep 2
%assign g1 0x8E
%rep 2
    IFC g1, 0, ihok, g2, fl                 ; a null selector
    IFC g1, 0x10, ihok, g2, fl              ; a data segment
    IFC g1, 0x300, ihok, g2, fl             ; past the GDT's limit
    IFC g1, 0x48, ihok, g2, fl              ; not present
    IFC g1, 0x38, 0x2000, g2, fl            ; an offset past the code segment's limit
    IFC g1 - 0x80, 8, ihok, g2, fl          ; the gate itself not present
    IFC g1 - 8, 0, ihok, g2, fl             ; a 286 gate with a null selector
    IFC g1, 8, ihok, g2, fl                 ; a good one behind all these
%assign g1 g1 + 1
%endrep
%assign g2 g2 + 1
%endrep
%assign fl 2
%endrep
    lidt [CODE_BASE + idt_desc]

    mov al, 1
    out STATUS_PORT, al
    hlt
