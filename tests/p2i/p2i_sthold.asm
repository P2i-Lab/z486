; p2i_sthold: stores while the data cache fills a line: into the line itself, beside it, into its victim, with loads of every size behind (sthold).
; The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_sthold: a store while a line is being filled. A load misses dword F of a cold line; 0 to 6 instructions behind it comes a store of each kind, then loads of the store's own
; bytes, of the line, of other lines (in the cache or not). Every line is used once (cold), every piece of code runs twice. Words: a sum of all that was read and of the
; lines written. Then stores into code behind a miss and a jump into it.
    jmp near body
LNS  equ 0x40000
NLINE equ 0x2A000                            ; three lines that are in the cache: NLINE, +10h, +20h
PTRV equ 0x2A080
BADP equ 0x7F010                            ; a page that is not there
SAVS equ 0x2A0A0
RETP equ 0x2A0C0
%macro MIX 1
    rol edi, 5
    xor edi, %1
%endmacro
%macro GAP 1
 %rep %1
    lea edx, [edx + 1]
 %endrep
%endmacro
; two lines from esi on, as they stand, and the three near ones
sumall:
    push ecx
    push ebx
    mov ebx, 8
.a: rol edi, 3
    add edi, [esi]
    add esi, 4
    dec ebx
    jnz .a
    mov ecx, NLINE
    mov ebx, 12
.b: rol edi, 3
    add edi, [ecx]
    add ecx, 4
    dec ebx
    jnz .b
    pop ebx
    pop ecx
    ret
near3:                                      ; the near lines in the cache, and nothing left to fill
    mov eax, [NLINE]
    mov eax, [NLINE + 0x10]
    mov eax, [NLINE + 0x20]
    mov ecx, 9
.n: dec ecx
    jnz .n
    ret
%macro HC 3                                 ; F, S - F - gap, kind
    BEGIN
    mov ebp, 2
    xor edi, edi
    mov edx, 0x21436587
%%again:
 %assign g 0
 %rep 7
  %assign s (%1 + %2 + g) & 3
    call near3
    mov dword [ss:RESUME], %%r %+ g
    mov ebx, 0x0B0B0B0B
    mov eax, [esi + 4 * %1]                 ; the miss
    GAP g
  %if %3 == 0
    mov [NLINE + 4 * s], edx
    mov ebx, [NLINE + 4 * s]
    mov ecx, [NLINE + 4 * (s ^ 1)]
  %elif %3 == 1
    mov [esi + 4 * s], edx                  ; the line itself
    mov ebx, [esi + 4 * s]
    mov ecx, [esi + 4 * (s ^ 3)]
  %elif %3 == 2
    mov [esi + 4 * s + 1], dl
    mov ebx, [esi + 4 * s]
    movzx ecx, byte [esi + 4 * s + 1]
  %elif %3 == 3
    mov [NLINE + 4 * s], edx
    mov [NLINE + 0x10 + 4 * s], ebx
    mov ebx, [NLINE + 0x10 + 4 * s]
    mov ecx, [NLINE + 4 * s]
  %elif %3 == 4
    mov [esi + 0x10 + 4 * s], edx           ; a line that is not in the cache, then read
    mov ebx, [esi + 0x10 + 4 * s]
    mov ecx, [esi + 0x10 + 4 * (s ^ 2)]
  %elif %3 == 5
    add [NLINE + 4 * s], edx
    mov ebx, [NLINE + 4 * s]
    add ecx, [NLINE + 0x20 + 4 * s]
  %elif %3 == 6
    fild dword [NLINE + 0x20]
    fistp dword [NLINE + 4 * s]
    mov ebx, [NLINE + 4 * s]
    mov ecx, [esi + 4 * s]
  %elif %3 == 7
    push edx
    push dword [NLINE + 4 * s]
    pop ebx
    pop ecx
  %elif %3 == 8
    mov [NLINE + 4 * s], edx
    mov ebx, [esi + 0x10 + 4 * s]           ; another miss behind the store
    mov [esi + 0x10 + 4 * (s ^ 1)], edx
    mov ecx, [NLINE + 4 * s]
  %elif %3 == 9
    mov [BADP], edx                         ; refused: nothing may be written
    mov ebx, 0x0BADBAD0
  %elif %3 == 10
    mov [NLINE + 4 * s + 3 - 4 * (s / 3)], edx     ; across two dwords
    mov ebx, [NLINE + 4 * s]
    mov ecx, [NLINE + 4 * (s ^ 1)]
  %elif %3 == 11
    mov [NLINE + 4 * s], dx
    mov al, [NLINE + 4 * s + 1]
    out DATA_PORT, eax
    movsx ecx, word [NLINE + 4 * s]
  %elif %3 == 12
    call %%f %+ g
    jmp short %%h %+ g
    align 4
%%f %+ g:
    mov [NLINE + 0x20 + 4 * s], edx
    mov ecx, [NLINE + 0x20 + 4 * s]
    ret
%%h %+ g:
    mov ebx, [esp - 4]
    mov ebx, [NLINE + 4 * s]
  %elif %3 == 13
    push esi
    push edi
    lea esi, [esi + 4 * %1]
    mov edi, NLINE
    mov ecx, 5
    cld
    rep movsd                               ; the source line is just being filled, then the next one
    pop edi
    pop esi
    mov ebx, [NLINE + 4 * s]
  %elif %3 == 14
    mov [NLINE + 4 * s], edx
    mov [NLINE + 4 * s + 2], al              ; into the same dword
    mov ebx, [NLINE + 4 * s]
    mov ecx, [esi + 0x10 + 4 * s]
    mov [NLINE + 0x10 + 4 * s], ecx
    mov ecx, [NLINE + 0x10 + 4 * s]
  %elif %3 == 15
    xchg [NLINE + 4 * s], edx
    mov ebx, [NLINE + 4 * s]
    bts dword [NLINE + 0x10], 5
    adc ecx, [NLINE + 0x10]
  %elif %3 == 16
    mov [NLINE + 4 * s], edx
    fld dword [NLINE + 4 * s]
    fstp dword [NLINE + 0x10 + 4 * s]
    mov ebx, [NLINE + 0x10 + 4 * s]
    mov ecx, [NLINE + 4 * s]
  %else
    mov [NLINE + 4 * s], edx                 ; then nothing but registers, and the store of the line again
    lea ebx, [edx + eax]
    lea ecx, [ebx + edx]
    mov [esi + 4 * s], ebx
    mov ebx, [esi + 4 * s]
  %endif
%%r %+ g:
    MIX eax
    MIX ebx
    MIX ecx
    call sumall
  %assign g g + 1
 %endrep
    dec ebp
    jnz near %%again
    OUTR edi
%endmacro
; a store into code behind a miss, then loads and a jump of each kind into the line that was written: gap, loads, kind of jump, the target's place in its line
%macro CASEB 4
    BEGIN
    mov dword [ss:RESUME], %%r
    mov ebp, 3
    xor edi, edi
    jmp near %%go
    align 16
    times %4 nop
%%t:
    mov ebx, 0x33221100 + %1
    jmp dword [RETP]
%%go:
  %if (%1 + %2) & 1
    mov dword [RETP], %%x                   ; the target was run before
    jmp near %%t
%%x:
  %endif
    mov dword [RETP], %%r
    call near3
    imul edx, ebp, 0x01020304
    add edx, 0x5A000000 + (%2) * 0x100 + (%1) * 0x10
    mov dword [PTRV], %%t
    mov ebx, %%t
    push dword %%t
    mov eax, [esi]                          ; the miss
    GAP %1
    mov [CODE_BASE + %%t + 1], dl
 %assign k 0
 %rep %2
  %if k & 1
    mov ecx, [NLINE + 4 * (k & 3)]
  %else
    mov eax, [NLINE + 0x10 + 4 * (k & 3)]
  %endif
  %assign k k + 1
 %endrep
  %if %3 == 0
    jmp near %%t
  %elif %3 == 1
    ret
  %elif %3 == 2
    jmp ebx
  %elif %3 == 3
    jmp dword [PTRV]
  %else
    cmp eax, eax
    jz near %%t
  %endif
%%r:
    mov esp, [SAVS]
    add esi, 0x20
    rol edi, 7
    add edi, ebx
    dec ebp
    jnz near %%go
    OUTR edi
%endmacro
body:
    mov [SAVS], esp
    fninit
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
    mov edi, NLINE
    mov ecx, 32
.fil2:
    imul eax, edi, 0x00010DCD
    mov [edi], eax
    add edi, 4
    dec ecx
    jnz .fil2
    mov esi, LNS
%assign kk 0
%rep 18
 %assign f 0
 %rep 4
    HC f, (kk + f) & 3, kk
  %assign f f + 1
 %endrep
 %assign kk kk + 1
%endrep
    BEGIN
    OUTR esi
    mov esi, LNS + 0x30000
%assign gg 0
%rep 6
 %assign ll 0
 %rep 4
    CASEB gg, ll, (gg + ll) % 5, (gg * 5 + ll * 3) & 15
    CASEB gg, ll, (gg + ll + 2) % 5, (gg * 3 + ll * 7 + 9) & 15
  %assign ll ll + 1
 %endrep
 %assign gg gg + 1
%endrep
    BEGIN
    OUTR esi
    mov eax, [NLINE]
    OUTR eax

    mov al, 1
    out STATUS_PORT, al
    hlt
