; p2i_smcq: a store into the constants of a routine that ran just before, behind a miss, then at once a jump into the routine (sthold, spopen). The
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
; lv2_s (reader L2, 2026-12-24): a store into the constants of a small routine that ran just before, 0 to 5 instructions behind a miss (on another line, or on the routine's own line
; read as data), then at once a jump into the routine (a jump writes nothing: nothing holds it back while the store waits behind the fill). The constants lie in one line or over two.
    jmp near body
PG0  equ 0x40000
VI   equ 0x2A008
VC   equ 0x2A00C
%macro MIX 1
    rol edi, 5
    xor edi, %1
%endmacro
irqh:
    push eax
    push ecx
    mov eax, [VI]
    lea ecx, [eax + 0x20]
    and ecx, 0x7E0
    mov [VI], ecx
    mov eax, [0x2C000 + ecx]
    mov [0x2C004 + ecx], eax
    pop ecx
    pop eax
    iretd
%macro CC 4                                 ; gap, the store, the miss (0: another line, 1: the routine's own), the routine's place in its line
    BEGIN
    mov ebp, 2
    xor edi, edi
    jmp near %%go
    align 16
    times %4 nop
%%t:
    mov ebx, 0x33221100 + %1                ; 5 bytes
    mov ecx, 0x44332211                     ; 5 bytes
    lea eax, [ebx + ecx]
    jmp esi
    align 16
%%go:
    mov esi, %%b1
    jmp near %%t                            ; it runs: its line is in the code cache
%%b1:
    MIX eax
    add dword [VC], 0x14
    imul edx, ebp, 0x01020304
    add edx, 0x5A000000 + %1
    mov ebx, [VC]
    mov esi, %%b2
    mov ecx, 9
%%n: dec ecx
    jnz %%n
 %if %3 == 0
    mov eax, [ebx]                          ; the miss
 %else
    mov eax, [CODE_BASE + %%t]
 %endif
 %rep %1
    lea edx, [edx + 1]
 %endrep
 %if %2 == 0
    mov [CODE_BASE + %%t + 1], dl
 %elif %2 == 1
    mov [CODE_BASE + %%t + 6], edx
 %elif %2 == 2
    mov [CODE_BASE + %%t + 1], edx
    mov [CODE_BASE + %%t + 6], dl
 %else
    mov [CODE_BASE + %%t + 7], dx
 %endif
 %if (%1 + %2) & 1
    jmp near %%t
 %else
    cmp eax, eax
    jz near %%t
 %endif
%%b2:
    MIX eax
    MIX ebx
    MIX ecx
    dec ebp
    jnz near %%go
    OUTR edi
%endmacro
body:
    mov dword [CODE_BASE + idt + 0x20 * 8], 0x00080000 + irqh
    mov dword [CODE_BASE + idt + 0x20 * 8 + 4], 0x8E00
    mov dword [VI], 0
    mov dword [VC], PG0
    cld
    mov eax, 0x13579BDF
    mov edi, PG0
.f: mov [edi], eax
    add eax, 0x07654321
    add edi, 4
    cmp edi, PG0 + 0x2000
    jb .f
    sti
%assign mm 0
%rep 2
 %assign kk 0
 %rep 4
  %assign gg 0
  %rep 6
    CC gg, kk, mm, 0
    CC gg, kk, mm, 8
    CC gg, kk, mm, 11
   %assign gg gg + 1
  %endrep
  %assign kk kk + 1
 %endrep
 %assign mm mm + 1
%endrep
    cli
    BEGIN
    OUTR [VC]

    mov al, 1
    out STATUS_PORT, al
    hlt
