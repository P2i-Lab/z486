; p2i_ralias: data 128 MB and more above a line that the cache holds (ramin). The words demanded are ours (the i5 was not asked).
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
; h_ralias: places 128 MB and more above a line of RAM that the data cache holds (its tags have 27 address bits): 08050000h + x and 50000h + x
; have the same tag. Reads there give all ones, stores there are lost, the RAM's line stays as it was. Round 0: paging off, round 1: paging on.
RAMP  equ 0x00050000
AL27  equ 0x08050000
VAL   equ 0x00071000
%macro FAR 0
    %if ROUND == 0
        mov esi, AL27
    %else
        mov esi, VAL
    %endif
%endmacro
%macro SHOW 0                           ; the RAM's 12 dwords as the cache holds them, then after the lines were pushed out of the cache
    %assign K 0
    %rep 12
      mov eax, [RAMP + K * 4]
      out DATA_PORT, eax
      %assign K K + 1
    %endrep
%endmacro
%macro FILLR 0                          ; the RAM's three lines: known values, then in the cache
    %assign K 0
    %rep 12
      mov dword [RAMP + K * 4], 0x10203040 + K
      %assign K K + 1
    %endrep
    mov eax, [RAMP]
    mov eax, [RAMP + 16]
    mov eax, [RAMP + 32]
%endmacro
%macro EVICT 0                          ; 64 KB of reads push every line out
    mov ecx, 0x4000
    mov edx, 0x60000
%%e: mov eax, [edx]
    add edx, 16
    cmp edx, 0x70000
    jb %%e
%endmacro
%macro ROUNDS 0
%rep 2
    ; 1 plain stores: dword, word, byte, misaligned, across a line
    BEGIN
    FAR
    FILLR
    mov dword [esi], 0xDEAD0001
    mov word [esi + 6], 0xBEEF
    mov byte [esi + 9], 0x5A
    mov dword [esi + 13], 0xDEAD0002
    mov ebx, [esi]
    mov ecx, [esi + 4]
    mov edx, [esi + 13]
    OUTR ebx
    OUTR ecx
    OUTR edx
    SHOW
    EVICT
    SHOW
    ; 2 read-modify-writes, xchg, bts
    BEGIN
    FILLR
    mov eax, 5
    add [esi], eax
    inc dword [esi + 4]
    not dword [esi + 8]
    xchg eax, [esi + 12]
    OUTR eax
    bts dword [esi + 16], 3
    shl dword [esi + 20], 1
    SHOW
    EVICT
    SHOW
    ; 3 strings
    BEGIN
    FILLR
    mov edi, esi
    mov eax, 0xABCDABCD
    mov ecx, 5
    rep stosd
    push esi
    mov esi, 0x52000
    mov dword [esi], 0x77777777
    mov dword [esi + 4], 0x66666666
    mov dword [esi + 8], 0x55555555
    mov dword [esi + 12], 0x44444444
    mov dword [esi + 16], 0x33333333
    mov ecx, 5
    rep movsd
    pop esi
    SHOW
    EVICT
    SHOW
    ; 4 the stack there
    BEGIN
    FILLR
    mov edi, esp
    lea esp, [esi + 48]
    push dword 0x11111111
    push dword 0x22222222
    pushad
    mov esp, edi
    SHOW
    EVICT
    SHOW
    ; 5 x87 stores
    BEGIN
    FILLR
    fninit
    fld1
    fst dword [esi]
    fst qword [esi + 8]
    fstp tword [esi + 16]
    fninit
    SHOW
    EVICT
    SHOW
    ; 6 a load there while the line of its alias is being filled, and the other way round
    BEGIN
    EVICT
    mov eax, [RAMP]
    mov ebx, [esi]
    mov ecx, [RAMP + 4]
    mov edx, [esi + 4]
    OUTR eax
    OUTR ebx
    OUTR ecx
    OUTR edx
    EVICT
    mov ebx, [esi + 16]
    mov eax, [RAMP + 16]
    mov edx, [esi + 20]
    mov ecx, [RAMP + 20]
    OUTR eax
    OUTR ebx
    OUTR ecx
    OUTR edx
  %if ROUND == 0
    mov dword [PTAB + (VAL >> 12) * 4], AL27 + 7
    mov eax, cr3
    mov cr3, eax
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp short %%on
%%on:
  %endif
%assign ROUND ROUND + 1
%endrep
%endmacro
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short pgoff
pgoff:
    cld
    mov ax, ds
    mov es, ax
%assign ROUND 0
    ROUNDS

    mov al, 1
    out STATUS_PORT, al
    hlt
