; p2i_sthold2: as p2i_sthold, more pairs; to be run with +mem_beat_gap=2 too (sthold). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_sthol2: a store into the code just ahead, taken while a data line is being filled, and the prefetch that reads that code line on its own while the store is still held.
; A row of code runs on into the line X; a load misses, a store behind it writes X's bytes; X was in the code cache. What the run-on gives is not looked at (a 486 may still run the
; old bytes until a jump); then a jump into X must give the new bytes. Swept: the row's place in its line, the distance of X, the instructions between the load and the store.
    jmp near body
LNS  equ 0x40000
SCR  equ 0x2A000                             ; a harmless place for the first runs' store
SAVS equ 0x2A0A0
%macro PAD 1
 %rep %1
    lea edx, [edx + 1]                       ; 3 bytes, 1 clock
 %endrep
%endmacro
; place (0-15), instructions between the load and the store, instructions behind the store, unit (0 a byte, 1 a word, 2 a double word)
%macro CASEC 4
    BEGIN
    xor edi, edi
    mov ebp, SCR + 1                        ; twice with the store elsewhere and the load's line in the cache: the row and X go into the code cache
    mov ebx, SCR
    mov ecx, 2
%%warm:
    call near %%row
    dec ecx
    jnz near %%warm
    mov ecx, 3
%%hot:
    mov ebp, CODE_BASE + %%x + 1                      ; now into X's immediate, behind a load that misses
    mov ebx, esi
    imul edx, ecx, 0x11213141
    push ecx
    mov ecx, 12
%%w:
    dec ecx                                 ; nothing left to fill, the queue full
    jnz %%w
    pop ecx
    call near %%row
    call near %%x                           ; the jump into X: the new bytes
    rol edi, 7
    add edi, eax
    call near %%x
    rol edi, 7
    add edi, eax
    add esi, 0x20
    dec ecx
    jnz near %%hot
    jmp near %%end
    align 16
    times %1 nop
%%row:
    mov eax, [ebx]                          ; the miss
    PAD %2
 %if %4 == 0
    mov [ebp], dl
 %elif %4 == 1
    mov [ebp], dx
 %else
    mov [ebp], edx
 %endif
    PAD %3
    align 16
%%x:
    mov eax, 0x33221100 + (%1) * 16 + (%2)
    xor eax, 0x01000000 + (%3)
    ret
%%end:
    OUTR edi
%endmacro
body:
    mov [SAVS], esp
    cld
    mov edi, LNS
    mov ecx, 0xF000
.fill:
    imul eax, edi, 0x01000193
    ror eax, 11
    xor eax, edi
    mov [edi], eax
    add edi, 4
    dec ecx
    jnz .fill
    mov eax, [SCR]
    mov esi, LNS
%assign pl 0
%rep 8
 %assign bh 6
 %rep 7
    CASEC pl, bh % 3, bh, (pl / 2 + bh) % 3
    %assign bh bh + 3
 %endrep
 %assign pl pl + 2
%endrep
%assign pl 1
%rep 8
 %assign bh 7
 %rep 7
    CASEC pl, (bh / 3) % 4, bh, (pl / 2 + bh) % 3
    %assign bh bh + 3
 %endrep
 %assign pl pl + 2
%endrep
    BEGIN
    OUTR esi

    mov al, 1
    out STATUS_PORT, al
    hlt
