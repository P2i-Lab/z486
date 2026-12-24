; p2i_pfagain: MOV CR3, INVLPG and MOV CR0 near a page's end, the next page absent in the former tables only: no fault may come (pfagain). The words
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
; gk_pf3: level 0 code runs on into a page that the former tables refused and that the new ones have: no page fault may come (pfagain)
; A: MOV CR3 to tables where the next code page is absent, MOV CR3 back at once. B: the same with some loads between. C: the store of the present bit, nothing else.
; one word per distance D of the routine from the page's end: number of page faults << 28 | the last one's CR2
PD2   equ 0x4A000
PT2   equ 0x4B000
IDTX  equ 0x26000
CNT   equ 0x24000
LCR2  equ 0x24004
PGA   equ 0x140000                          ; linear = physical page of the routine; the next one has RET
    jmp near go
hpf: push eax
    mov eax, cr2
    mov [LCR2], eax
    inc dword [CNT]
    or dword [PTAB + 0x141 * 4], 1
    pop eax
    add esp, 4
    iretd
ra: mov cr3, ecx
    mov cr3, ebx
rae:
rb: mov cr3, ecx
    mov eax, [0x30000]
    mov eax, [0x31000]
    mov eax, [0x32000]
    mov eax, [0x33000]
    mov cr3, ebx
rbe:
rc: mov dword [PTAB + 0x141 * 4], 0x41003
rce:
go: xor ecx, ecx
.i: mov dword [IDTX + ecx * 8], 0x00080000 + (hpf - $$)
    mov dword [IDTX + ecx * 8 + 4], 0x00008E00
    inc ecx
    cmp ecx, 32
    jb .i
    mov word [0x24010], 0xFF
    mov dword [0x24012], IDTX
    lidt [0x24010]
    mov dword [PTAB + 0x140 * 4], 0x40003
    mov dword [PTAB + 0x141 * 4], 0x41003
    mov eax, cr3
    mov cr3, eax
    mov esi, PTAB                           ; the second tables: the first ones' copy, without page 141h
    mov edi, PT2
    mov ecx, 0x400
    rep movsd
    mov dword [PT2 + 0x141 * 4], 0
    mov edi, PD2
    mov ecx, 0x400
    xor eax, eax
    rep stosd
    mov dword [PD2], PT2 + 7
    mov edi, PGA + 0x1000
    mov ecx, 0x400
    mov eax, 0xC3C3C3C3
    rep stosd
%macro RUNPG 3
    mov ebp, 48
%%lp: mov edi, PGA
    mov ecx, 0x400
    mov eax, 0x90909090
    rep stosd
    mov edi, PGA + 0x1000
    sub edi, ebp
    mov esi, CODE_BASE + %1
    mov ecx, %2 - %1
    cmp ecx, ebp
    ja near %%fin
    rep movsb
    mov dword [CNT], 0
    mov dword [LCR2], 0
%if %3
    and dword [PTAB + 0x141 * 4], ~1
%endif
    mov ecx, PD2
    xor ebx, ebx
    mov cr3, ebx
    mov edx, PGA + 0x1000 - CODE_BASE
    sub edx, ebp
    call edx
    mov eax, [CNT]
    shl eax, 28
    or eax, [LCR2]
    out DATA_PORT, eax
    dec ebp
    jmp near %%lp
%%fin:
%endmacro
    RUNPG ra, rae, 0
    mov eax, 0xAAAAAAAA
    out DATA_PORT, eax
    RUNPG rb, rbe, 0
    mov eax, 0xBBBBBBBB
    out DATA_PORT, eax

    mov al, 1
    out STATUS_PORT, al
    hlt
