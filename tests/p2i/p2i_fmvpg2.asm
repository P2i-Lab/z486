; p2i_fmvpg2: as p2i_fmvpg, onto the video memory; needs +mem_wrap_writes (fmvpg, fmvid). The words demanded are a real Intel processor's (i5,
; /dev/kvm).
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
; h_fmvpv: (as h_fmvpg, the destination is the video memory, physical B1000h) REP MOVSD to a page whose physical address is not its linear one, while the prefetcher walks the tables for the next code page. The instruction stands D bytes in front of a
; page's end, the page behind it is not in the TLB (CR3 is loaded before each run), N one-byte instructions run in front of it: so the end of the walk falls into every clock of the
; copy's first elements. Looked at after each run: the 12 double words copied, and the same place of the page whose PHYSICAL address is the destination's LINEAR one.
; Words: for each D, D * 65536 + the number of wrong double words of all N (0); then the number of runs.
    jmp near body
SRCP equ 0x40000
DSTL equ 0x45000                            ; linear, physical 51000h
CANL equ 0x46000                            ; linear, physical 45000h
CODP equ 0x48000                            ; two code pages, the first one full of NOPs
NDW  equ 12
; D in ebp, N in ebx: one run; edi = wrong double words are added to [ERRS]
ERRS equ 0x2A000
RUNS equ 0x2A004
VARD equ 0x2A008
VARN equ 0x2A00C
onerun:
    mov ecx, NDW                            ; what stands there before
    mov edi, DSTL + 0x100
    mov eax, 0xDDDDDDDD
.f1: mov [edi], eax
    mov dword [edi + CANL - DSTL], 0xCCCCCCCC
    add edi, 4
    dec ecx
    jnz .f1
    mov edx, CODP + 0x1000
    sub edx, [VARD]
    mov word [edx], 0xA5F3                  ; REP MOVSD
    sub edx, [VARN]
    mov eax, cr3
    mov cr3, eax
    mov eax, [SRCP + 0x100]                 ; the two data pages are in the TLB, the destination's with its Dirty bit
    mov eax, [SRCP + 0x120]
    mov eax, [DSTL + 0x100]
    mov [DSTL + 0x800], eax
    mov esi, SRCP + 0x100
    mov edi, DSTL + 0x100
    mov ecx, NDW
    sub edx, CODE_BASE                      ; (CS begins there)
    call edx
    mov edx, CODP + 0x1000
    sub edx, [VARD]
    mov word [edx], 0x9090
    mov ecx, NDW
    mov esi, SRCP + 0x100
.c1: mov eax, [esi]
    cmp eax, [esi + DSTL - SRCP]
    je .o1
    inc dword [ERRS]
.o1: cmp dword [esi + CANL - SRCP], 0xCCCCCCCC
    je .o2
    inc dword [ERRS]
.o2: add esi, 4
    dec ecx
    jnz .c1
    inc dword [RUNS]
    ret
body:
    cld
    mov dword [ss:RESUME], stop
    mov dword [PTAB + 0x45 * 4], 0xB1007
    mov dword [PTAB + 0x46 * 4], 0x45007
    mov eax, cr3
    mov cr3, eax
    mov edi, CODP                           ; the code pages
    mov ecx, 0x2000 / 4
    mov eax, 0x90909090
.n1: mov [edi], eax
    add edi, 4
    dec ecx
    jnz .n1
    mov byte [CODP + 0x1000 + 0x24], 0xC3   ; RET
    mov edi, SRCP
    mov ecx, 0x400
    mov eax, 0x13579BDF
.n2: mov [edi], eax
    add eax, 0x01234567
    add edi, 4
    dec ecx
    jnz .n2
    mov dword [RUNS], 0
    BEGIN
    mov dword [VARD], 2
.d: mov dword [ERRS], 0
    mov dword [VARN], 0
.n: call onerun
    inc dword [VARN]
    cmp dword [VARN], 16
    jb .n
    mov eax, [VARD]
    shl eax, 16
    add eax, [ERRS]
    out DATA_PORT, eax
    inc dword [VARD]
    cmp dword [VARD], 50
    jb .d
    mov eax, [RUNS]
    out DATA_PORT, eax
stop:

    mov al, 1
    out STATUS_PORT, al
    hlt
