; p2i_ramin2: beyond the installed memory and in the frame buffer: x87 operands and images, page and descriptor tables, code (dinmem, ramin). The
; words demanded are ours (the i5 was not asked).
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
; h_ramin2: beyond the installed memory (64 MB) and in the frame buffer, what a hypervisor cannot carry out there: x87 operands of every size, images,
; a page table and a descriptor table that lie there. Every value read is all ones, every write is lost. Rounds: paging off, paging on.
VEND  equ 0x00070000
VLFB  equ 0x00072000
BUF   equ 0x00023000
%macro ONE 1
    %if ROUND == 0
      %ifidn %1, END
        mov esi, 0x04000000
      %else
        mov esi, 0x0F800000
      %endif
    %else
      %ifidn %1, END
        mov esi, VEND + 0x1000
      %else
        mov esi, VLFB
      %endif
    %endif
%endmacro
%macro OUTM 1                           ; %1 dwords of BUF
  %assign K 0
  %rep %1
    mov eax, [BUF + K * 4]
    out DATA_PORT, eax
    %assign K K + 1
  %endrep
%endmacro
%macro CLRB 0
    mov edi, BUF
    mov ecx, 32
    mov eax, 0x01010101
    rep stosd
%endmacro
%macro ROUNDS 0
%rep 2
%assign PLACE 0
%rep 2
    %if PLACE == 0
    ONE END
    %else
    ONE LFB
    %endif
    ; 1 loads of every size, each stored in RAM
    BEGIN
    CLRB
    fninit
    fld dword [esi]
    fstp dword [BUF]
    fld qword [esi + 8]
    fstp qword [BUF + 4]
    fld tword [esi + 16]
    fstp tword [BUF + 12]
    fild word [esi + 32]
    fistp dword [BUF + 24]
    fild dword [esi + 36]
    fistp dword [BUF + 28]
    fild qword [esi + 40]
    fistp qword [BUF + 32]
    fnstsw ax
    movzx eax, ax
    and eax, 0x3800
    out DATA_PORT, eax
    OUTM 10
    ; 2 stores there are lost
    BEGIN
    CLRB
    fninit
    fld1
    fst dword [esi + 64]
    fst qword [esi + 72]
    fstp tword [esi + 80]
    fnstcw [esi + 96]
    fld1
    fist word [esi + 98]
    fistp dword [esi + 100]
    fnstsw [esi + 104]
    mov eax, [esi + 64]
    out DATA_PORT, eax
    mov eax, [esi + 72]
    out DATA_PORT, eax
    mov eax, [esi + 76]
    out DATA_PORT, eax
    mov eax, [esi + 80]
    out DATA_PORT, eax
    movzx eax, word [esi + 88]
    out DATA_PORT, eax
    mov eax, [esi + 96]
    out DATA_PORT, eax
    mov eax, [esi + 100]
    out DATA_PORT, eax
    mov eax, [esi + 104]
    out DATA_PORT, eax
    ; 3 back to back: a store, then a load of the same place; arithmetic with it
    BEGIN
    CLRB
    fninit
    fld1
    fst dword [esi + 128]
    fld dword [esi + 128]
    fstp dword [BUF]
    fst qword [esi + 136]
    fld qword [esi + 136]
    fstp qword [BUF + 4]
    fadd dword [esi + 140]
    fstp dword [BUF + 12]
    fld1
    fiadd dword [esi + 144]
    fistp dword [BUF + 16]
    OUTM 5
    ; 4 images: the environment and the whole state written there are lost, the ones read from RAM right after are right
    BEGIN
    CLRB
    fninit
    fnstenv [esi + 0x100]
    mov eax, [esi + 0x100]
    out DATA_PORT, eax
    fnstenv [BUF]
    OUTM 3
    fld1
    fnsave [esi + 0x180]
    mov eax, [esi + 0x180]
    out DATA_PORT, eax
    mov eax, [esi + 0x180 + 104]
    out DATA_PORT, eax
    fninit
%assign PLACE PLACE + 1
%endrep
    ; 5 operands that begin in the RAM's last bytes
    BEGIN
    CLRB
    ONE END
    mov dword [esi - 4], 0x3F800000
    mov dword [esi - 8], 0x40000000
    fninit
    fld qword [esi - 4]
    fstp qword [BUF]
    fld dword [esi - 2]
    fstp dword [BUF + 8]
    fild qword [esi - 4]
    fistp qword [BUF + 12]
    fild qword [esi - 7]
    fistp qword [BUF + 20]
    fld1
    fst qword [esi - 4]
    fstp dword [esi - 8]
    fild dword [esi - 6]
    fistp dword [BUF + 28]
    OUTM 8
    mov eax, [esi - 4]
    out DATA_PORT, eax
    mov eax, [esi - 8]
    out DATA_PORT, eax
    mov eax, [esi]
    out DATA_PORT, eax
  %if ROUND == 0
    ; 6 a descriptor from a table that lies beyond the memory: all ones: present, DPL 3, type 1Fh (code, conforming, read), limit FFFFFh, G = 1
    BEGIN
    sgdt [BUF + 64]
    mov word [BUF + 72], 0xFFFF
    mov dword [BUF + 74], 0x04000000
    lgdt [BUF + 72]
    mov cx, 0x60 + 3
    lar eax, cx
    setz bl
    lsl edx, ecx
    setz bh
    movzx ebx, bx
    lgdt [BUF + 64]
    OUTR eax
    OUTR edx
    OUTR ebx
    mov dword [PTAB + (VEND >> 12) * 4], 0x03FFF000 + 7
    mov dword [PTAB + (VEND >> 12) * 4 + 4], 0x04000000 + 7
    mov dword [PTAB + (VLFB >> 12) * 4], 0x0F800000 + 7
    mov dword [8], 0x04000000 + 7       ; the page table of 00800000h-00BFFFFFh lies beyond the memory: its entries are all ones
    mov eax, cr3
    mov cr3, eax
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp short %%on
%%on:
  %else
    ; 7 through that page table: frame FFFFF000h, present, writable, user, accessed, dirty: nothing there either
    BEGIN
    TRY mov eax, [0x00801230]
    OUTR eax
    mov dword [0x00801230], 0x12121212
    TRY mov eax, [0x00801230]
    OUTR eax
    TRY mov eax, [0x00801232]
    OUTR eax
    mov eax, [8]
    OUTR eax
    mov eax, [PTAB + (VEND >> 12) * 4]
    OUTR eax
    mov eax, [PTAB + (VEND >> 12) * 4 + 4]
    OUTR eax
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
