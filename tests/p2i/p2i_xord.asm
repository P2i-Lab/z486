; p2i_xord: loads from every double word of a line that is being filled: the memory gives the wanted one first and the others by exclusive or (xord).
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
; (xord) the dwords of a line that is being filled: dword F is missed, then dword S of the same line is wanted, by a load of each kind, a store, a read-modify-write or an
; x87 load, 0, 1, 2 or 4 instructions behind; also with stores to the line that still wait in the store queue. Every line is used once (cold), every piece of code runs twice.
; One word a case: a sum of all that was read, then the line as it stands in memory
LNS equ 0x40000
SCR equ 0x2A000
%macro MIX 1
    rol edi, 5
    xor edi, %1
%endmacro
%macro GAP 1
 %rep %1
    lea edx, [edx + 1]
 %endrep
%endmacro
%macro LINE 0                       ; the line as it stands now, from the memory's or the cache's side
    mov ecx, [esi]
    add ecx, [esi + 4]
    rol ecx, 7
    add ecx, [esi + 8]
    rol ecx, 7
    add ecx, [esi + 12]
    MIX ecx
    add esi, 16
%endmacro
%macro XC 3                         ; F, S, kind
    BEGIN
    mov ebp, 2
    xor edi, edi
    mov edx, 0x11111111
%%again:
 %assign g 0
 %rep 4
  %assign gg (g * (g + 1) / 2 + g + 1) / 2
  %if %3 == 0
    mov eax, [esi + 4 * %1]
    GAP gg
    mov ebx, [esi + 4 * %2]
  %elif %3 == 1
    mov [esi + 4 * %2], edx
    GAP gg
    mov eax, [esi + 4 * %1]
    mov ebx, [esi + 4 * %2]
  %elif %3 == 2
    mov [esi + 4 * %2 + 1], dl
    mov [esi + 4 * %1 + 2], dx
    GAP gg
    mov eax, [esi + 4 * %1]
    mov ebx, [esi + 4 * %2]
  %elif %3 == 3
    mov eax, [esi + 4 * %1]
    GAP gg
    mov [esi + 4 * %2], edx
    mov ebx, [esi + 4 * %2]
  %elif %3 == 4
    mov eax, [esi + 4 * %1]
    GAP gg
    movzx ebx, byte [esi + 4 * %2 + 3]
    movsx ecx, word [esi + 4 * (%2 ^ 1) + 2]
    add ebx, ecx
  %elif %3 == 5
    mov eax, [esi + 4 * %1]
    GAP gg
   %if %2 < 3
    mov ebx, [esi + 4 * %2 + 3]
   %else
    mov bx, [esi + 4 * %2 + 1]
   %endif
  %elif %3 == 6
    fild qword [esi + 8 * (%1 / 2)]
    GAP gg
    mov ebx, [esi + 4 * %2]
    fistp qword [SCR]
    mov eax, [SCR]
    add eax, [SCR + 4]
  %elif %3 == 7
    mov eax, [esi + 4 * %1]
    GAP gg
    add [esi + 4 * %2], edx
    mov ebx, [esi + 4 * %2]
  %elif %3 == 8
    mov eax, [esi + 4 * %1]
    mov ebx, [esi + 4 * %2]
    add eax, [esi + 4 * (%1 ^ 2)]
    GAP gg
    add ebx, [esi + 4 * (%2 ^ 3)]
  %elif %3 == 9
    fild dword [esi + 4 * %1]
    fiadd dword [esi + 4 * %2]
    GAP gg
    mov ebx, [esi + 4 * (%2 ^ 1)]
    fistp dword [SCR]
    mov eax, [SCR]
  %elif %3 == 10
    push esi
    lea esi, [esi + 4 * %1]
    lodsd
    pop esi
    GAP gg
    mov ebx, [esi + 4 * %2]
  %endif
    MIX eax
    MIX ebx
    LINE
  %assign g g + 1
 %endrep
    dec ebp
    jnz %%again
    OUTR edi
%endmacro
    fninit
    cld
    mov edi, LNS
    mov ecx, 0x4000
.fill:
    imul eax, edi, 0x01000193
    ror eax, 11
    xor eax, edi
    mov [edi], eax
    add edi, 4
    dec ecx
    jnz .fill
    mov esi, LNS
%assign k 0
%rep 11
 %assign f 0
 %rep 4
  %assign s 0
  %rep 4
    XC f, s, k
   %assign s s + 1
  %endrep
  %assign f f + 1
 %endrep
 %assign k k + 1
%endrep
    BEGIN
    OUTR esi
    OUTR edx

    mov al, 1
    out STATUS_PORT, al
    hlt
