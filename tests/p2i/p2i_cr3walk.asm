; p2i_cr3walk: MOV CR3 near a page's end, the next page elsewhere in the second address space: reads through it right behind the load (cr3walk). The
; words demanded are a real Intel processor's (i5, /dev/kvm).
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
; gk_tlb2: the page behind the code stands elsewhere in the other address space. The prefetch looks it up (a page walk) while MOV CR3 changes the tables: the old translation must not
; stay in the TLB: a read of that page behind MOV CR3 has the new page's bytes. (part K, 2026-12-24) One word per distance from the page's end: wrong reads for 0 to 7 NOPs in front.
; A: MOV CR3 to the first tables, MOV CR3 to the second ones, the read. B: the first tables all the time, the page's entry changed, INVLPG, the read. C: as B with MOV CR3, EAX (reload).
PD2   equ 0x4A000
PT2   equ 0x4B000
IDTX  equ 0x26000
PGA   equ 0x140000
OLD   equ 0x41003
NEW   equ 0x42003
    jmp near go
hbad: mov eax, cr2
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
ra: mov cr3, ecx
    mov cr3, ebx
    mov eax, [PGA + 0x1800]
    ret
rae:
rb: mov dword [PTAB + 0x141 * 4], NEW
    invlpg [PGA + 0x1800]
    mov eax, [PGA + 0x1800]
    ret
rbe:
rc: mov dword [PTAB + 0x141 * 4], NEW
    mov cr3, ecx
    mov eax, [PGA + 0x1800]
    ret
rce:
go: xor ecx, ecx
.i: mov dword [IDTX + ecx * 8], 0x00080000 + (hbad - $$)
    mov dword [IDTX + ecx * 8 + 4], 0x00008E00
    inc ecx
    cmp ecx, 32
    jb .i
    mov word [0x24010], 0xFF
    mov dword [0x24012], IDTX
    lidt [0x24010]
    mov dword [PTAB + 0x140 * 4], 0x40003
    mov dword [PTAB + 0x141 * 4], OLD
    mov eax, cr3
    mov cr3, eax
    mov esi, PTAB
    mov edi, PT2
    mov ecx, 0x400
    rep movsd
    mov dword [PT2 + 0x141 * 4], NEW
    mov edi, PD2
    mov ecx, 0x400
    xor eax, eax
    rep stosd
    mov dword [PD2], PT2 + 7
    mov edi, 0x41000
    mov ecx, 0x400
    mov eax, 0x11111111
    rep stosd
    mov ecx, 0x400
    mov eax, 0x22222222
    rep stosd
%macro RUNPG 4                              ; routine, its end, ECX, EBX
    mov ebp, 48
%%lp: xor esi, esi                          ; wrong reads
    xor edx, edx                            ; NOPs
%%np: push esi
    mov edi, PGA + 0xF00
    mov ecx, 0x40
    mov eax, 0x90909090
    rep stosd
    mov edi, PGA + 0x1000
    sub edi, ebp
    add edi, edx
    mov esi, CODE_BASE + %1
    mov ecx, %2 - %1
    rep movsb
    mov dword [PTAB + 0x141 * 4], OLD
    mov ecx, %3
    mov ebx, %4
    xor eax, eax
    mov cr3, eax
    mov edi, PGA + 0x1000 - CODE_BASE
    sub edi, ebp
    call edi
    xor ecx, ecx
    mov cr3, ecx
    pop esi
    cmp eax, 0x22222222
    je %%ok
    inc esi
%%ok: inc edx
    cmp edx, 8
    jb near %%np
    mov eax, esi
    out DATA_PORT, eax
    dec ebp
    cmp ebp, %2 - %1 + 7
    jae near %%lp
%endmacro
    RUNPG ra, rae, 0, PD2
    mov eax, 0xAAAAAAAA
    out DATA_PORT, eax
    RUNPG rb, rbe, 0, 0
    mov eax, 0xBBBBBBBB
    out DATA_PORT, eax
    RUNPG rc, rce, 0, 0
    mov eax, 0xCCCCCCCC
    out DATA_PORT, eax

    mov al, 1
    out STATUS_PORT, al
    hlt
