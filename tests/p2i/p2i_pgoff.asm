; p2i_pgoff: MOV CR0 switches paging off near a page's end, the next page absent in the tables: no page fault may come behind it (cr3walk). The words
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
; lv17_pg4: a routine that starts D bytes in front of a page's end: N NOPs, MOV CR0 that switches paging OFF, J NOPs, a JC that does not jump, NOPs up to the page's end. The page behind it is
; absent in the tables, and is there without paging. No page fault may come. A line that is refused by the former tables one clock behind the switch is asked for again, and that answer takes the
; refusal back; but the target line of a branch in D2 can take the second request's place. (reader 17, 2026-12-24) One word per J and D: bit N = a page fault; at the end of each J the
; number of faults, the last one's CR2 and error code.
JFIRST equ 0
JLAST equ 2
IDTX  equ 0x26000
CNT   equ 0x24000
LCR2  equ 0x24004
LERR  equ 0x24008
ALLN  equ 0x2400C
JJ    equ 0x24020
PGA   equ 0x40000                           ; linear = physical, the routine's page; the next one has RET
TRN   equ 0x43000                           ; the branch predictor's training: a JC that jumps, at the same low address bits
    jmp near go
hpf: push eax
    mov eax, cr2
    mov [LCR2], eax
    mov eax, [esp + 4]
    mov [LERR], eax
    inc dword [CNT]
    inc dword [ALLN]
    or dword [PTAB + 0x41 * 4], 1
    pop eax
    add esp, 4
    iretd
go: xor ecx, ecx
.i: mov dword [IDTX + ecx * 8], 0x00080000 + (hpf - $$)
    mov dword [IDTX + ecx * 8 + 4], 0x00008E00
    inc ecx
    cmp ecx, 32
    jb .i
    mov word [0x24010], 0xFF
    mov dword [0x24012], IDTX
    lidt [0x24010]
    mov dword [PTAB + 0x40 * 4], 0x40003
    mov edi, PGA + 0x1000
    mov ecx, 0x400
    mov eax, 0xC3C3C3C3
    rep stosd
    mov edi, PGA
    mov ecx, 0x400
    mov eax, 0x90909090
    rep stosd
    mov edi, TRN
    mov ecx, 0x100
    mov eax, 0xC3C3C3C3
    rep stosd
    mov dword [JJ], JFIRST
.j: mov dword [ALLN], 0
    mov dword [LCR2], 0
    mov dword [LERR], 0
    mov ebp, 40                             ; D
.d: xor edx, edx                            ; the bits
    xor esi, esi                            ; N
.n: mov eax, [JJ]
    lea eax, [eax + esi + 5]
    cmp eax, ebp
    ja near .nd
    mov edi, PGA + 0x1000
    sub edi, ebp                            ; the start
    lea ebx, [edi + eax - 2]                ; the JC
    mov byte [edi + esi], 0x0F              ; MOV CR0, ECX
    mov word [edi + esi + 1], 0xC122
    mov word [ebx], 0x3072                  ; JC $+50
    mov dword [CNT], 0
    and dword [PTAB + 0x41 * 4], ~1
    push ebx                                ; the training
    and ebx, 0xFF
    mov word [TRN + ebx], 0x3072
    lea eax, [ebx + TRN - CODE_BASE]
    stc
    call eax
    stc
    call eax
    mov word [TRN + ebx], 0xC3C3
    sub edi, CODE_BASE
    mov eax, cr0
    mov ebx, eax
    mov ecx, eax
    and ecx, 0x7FFFFFFF
    xor eax, eax                            ; (CF = 0)
    mov cr3, eax                            ; the TLB is empty
    call edi
    mov cr0, ebx
    jmp short .on
.on: pop ebx
    mov word [ebx], 0x9090
    mov byte [edi + esi + CODE_BASE], 0x90
    mov word [edi + esi + CODE_BASE + 1], 0x9090
    cmp dword [CNT], 0
    je .ok
    bts edx, esi
.ok: inc esi
    cmp esi, 32
    jb near .n
.nd: mov eax, edx
    out DATA_PORT, eax
    dec ebp
    cmp ebp, 8
    jae near .d
    mov eax, [ALLN]
    out DATA_PORT, eax
    mov eax, [LCR2]
    out DATA_PORT, eax
    mov eax, [LERR]
    out DATA_PORT, eax
    inc dword [JJ]
    cmp dword [JJ], JLAST
    jbe near .j
    or dword [PTAB + 0x41 * 4], 1
    xor eax, eax
    mov cr3, eax

    mov al, 1
    out STATUS_PORT, al
    hlt
