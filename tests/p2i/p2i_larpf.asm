; p2i_larpf: LAR, LSL, VERR and VERW whose descriptor stands on an absent page, with a gate of the page fault that can be used and with one that
; cannot (repflt). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_larpf: LAR, LSL, VERR, VERW whose descriptor stands on an absent page while the page fault's own gate cannot be used: not present, on an absent page's vector or with a
; selector that is refused. The page fault's delivery then meets a fault of its own: a double fault, not a probe that fails (repflt).
; Then the same instructions with a good gate, and with a descriptor that is refused (ZF = 0).
VBACK equ 0x23000
NIDT  equ 0x26000
NGDT  equ 0x27000                    ; the table's first page; the second (28000h) holds the descriptors 200h to 3FFh
    jmp strict near li_go
lh_pf:
    push dword 0x0E
    jmp strict near lh_ev
lh_np:
    push dword 0x0B
    jmp strict near lh_ev
lh_gp:
    push dword 0x0D
    jmp strict near lh_ev
lh_df:
    push dword 0x08
    jmp strict near lh_ev
lh_db:
    push dword 0
    push dword 1
    jmp strict near lh_ev
lh_ev:                               ; vector, error code, EIP, CS, EFLAGS
    pushad
    mov ebp, esp
    mov eax, [ebp + 32]
    shl eax, 16
    mov ax, [ebp + 36]
    or eax, 0xE0000000
    out DATA_PORT, eax
    mov eax, [ebp + 40]
    sub eax, [VBACK + 4]             ; how far into the case
    out DATA_PORT, eax
    mov eax, [ebp + 24]              ; ECX
    out DATA_PORT, eax
    mov eax, [ebp + 48]
    and eax, 0x00FD7FD5
    out DATA_PORT, eax
    mov eax, cr2
    and eax, ~7
    out DATA_PORT, eax
    or dword [PTAB + 0x28 * 4], 1
    invlpg [NGDT + 0x1000]
    mov esp, 0x38000
    jmp dword [VBACK]
%macro GT 3                          ; vector, handler, bytes 4 and 5 of the gate
    mov dword [NIDT + %1 * 8], 0x00080000 + %2
    mov dword [NIDT + %1 * 8 + 4], %3
%endmacro
%macro PR 1+                         ; the instruction: absent page, gates bad in three ways, then good, then a descriptor that is refused
%assign KK 0
%rep 5
    BEGIN
    mov esp, 0x38000
    mov dword [VBACK], %%n %+ KK
    mov dword [VBACK + 4], %%i %+ KK
%if KK = 0
    GT 14, lh_pf, 0x00000E00
%elif KK = 1
    GT 14, lh_pf, 0x00008E00
    mov word [NIDT + 14 * 8 + 2], 0x0028     ; an empty descriptor
%elif KK = 2
    GT 14, lh_pf, 0x00008E00
    mov word [NIDT + 14 * 8 + 2], 0x0010     ; data
%else
    GT 14, lh_pf, 0x00008E00
%endif
%if KK < 4
    and dword [PTAB + 0x28 * 4], ~1
    invlpg [NGDT + 0x1000]
%else
    mov dword [NGDT + 0x1008 + 4], 0x00000000
%endif
    mov ebx, 0x1008
    mov ecx, 5
    cmp eax, eax
%%i %+ KK: %1
%%n %+ KK:
    pushfd
    pop edx
    and edx, 0x00FD7FD5
    OUTR edx
    OUTR ecx
    mov dword [NGDT + 0x1008 + 4], 0x00CF9300
%assign KK KK + 1
%endrep
%endmacro
li_go:
    mov dword [ss:RESUME], li_end
    mov esi, CODE_BASE + idt
    mov edi, NIDT
    mov ecx, 0x31 * 2
    cld
    rep movsd
    GT 1, lh_db, 0x00008E00
    GT 8, lh_df, 0x00008E00
    GT 11, lh_np, 0x00008E00
    GT 13, lh_gp, 0x00008E00
    sgdt [0x23200]                   ; the table again, longer
    mov esi, [0x23202]
    mov edi, NGDT
    movzx ecx, word [0x23200]
    inc ecx
    rep movsb
    mov edi, NGDT + 0x1000
    mov ecx, 0x100
.g: mov dword [edi], 0x0000FFFF
    mov dword [edi + 4], 0x00CF9300
    add edi, 8
    dec ecx
    jnz .g
    mov word [0x23200], 0x17FF
    mov dword [0x23202], NGDT
    lgdt [0x23200]
    mov word [0x23100], 0x31 * 8 - 1
    mov dword [0x23102], NIDT
    lidt [0x23100]
    PR lar ecx, bx
    PR lsl ecx, bx
    PR verr bx
    PR verw bx
li_end:

    mov al, 1
    out STATUS_PORT, al
    hlt
