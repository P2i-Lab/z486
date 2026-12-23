; p2i_ramin: beyond the installed memory and in the frame buffer: reads give all ones, writes are lost, nothing of it is kept (dinmem, ramin). The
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
; h_ramin: what lies beyond the installed memory (64 MB) and in the frame buffer (0F800000h): reads give all ones each time, writes are lost,
; nothing of it is kept; the same operations on the memory's last page beside it. Two rounds: paging off, and paging on with
; the pages of the RAM's end, of the empty place and of the frame buffer mapped.
; Only instructions that a hypervisor can carry out on a place without memory (no x87 there: h_ramin2).
VEND  equ 0x00070000                    ; linear page of the RAM's last page when paging is on; 71000h: the first page without memory
VLFB  equ 0x00072000                    ; the frame buffer's first page
%macro ONE 1                            ; the address of the round's place: %1 = END (the first byte without memory) or LFB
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
%macro DELAY 0
    mov ecx, 60
%%w1:
    dec ecx
    jnz %%w1
%endmacro
%macro ROUNDS 0
%rep 2
    ; the RAM's last bytes: known values
    ONE END
    mov dword [esi - 4], 0x11223344
    mov dword [esi - 8], 0x55667788
    mov dword [esi - 12], 0x99AABBCC
    mov dword [esi - 16], 0xDDEEFF00
%assign PLACE 0
%rep 2
    ; 1 read, write, read back (dword), and the next instruction's operand
    BEGIN
    %if PLACE == 0
    ONE END
    %else
    ONE LFB
    %endif
    TRY mov eax, [esi]
    lea ebx, [eax + 1]
    OUTR eax
    OUTR ebx
    mov dword [esi], 0x5A5A1234
    mov ecx, [esi]
    lea edx, [ecx + ecx]
    OUTR ecx
    OUTR edx
    DELAY
    mov ecx, [esi]
    OUTR ecx
    ; 2 write first, then read, another line; bytes and words
    BEGIN
    mov dword [esi + 32], 0xCAFE0001
    mov eax, [esi + 32]
    OUTR eax
    mov byte [esi + 49], 0x77
    mov word [esi + 50], 0x8899
    movzx eax, byte [esi + 49]
    movzx ebx, word [esi + 50]
    movsx ecx, word [esi + 48]
    mov edx, [esi + 48]
    OUTR eax
    OUTR ebx
    OUTR ecx
    OUTR edx
    mov al, [esi + 3]
    mov ah, [esi + 5]
    movzx eax, ax
    OUTR eax
    ; 3 the four dwords of a line and the next ones, one behind the other
    BEGIN
    mov eax, [esi + 64]
    mov ebx, [esi + 68]
    mov ecx, [esi + 72]
    mov edx, [esi + 76]
    add eax, ebx
    add eax, ecx
    add eax, edx
    add eax, [esi + 80]
    sub eax, [esi + 84]
    OUTR eax
    ; 4 misaligned
    BEGIN
    mov eax, [esi + 97]
    mov ebx, [esi + 111]
    movzx ecx, word [esi + 127]
    OUTR eax
    OUTR ebx
    OUTR ecx
    ; 5 strings: LODS, LODSW, LODSB, SCAS, CMPS, MOVS out of it and into it, STOS
    BEGIN
    push esi
    lodsd
    mov ebx, eax
    lodsw
    mov ecx, eax
    lodsb
    OUTR ebx
    OUTR ecx
    OUTR eax
    pop esi
    mov edi, esi
    mov eax, -1
    scasd
    pushfd
    pop ebx
    and ebx, 0x8D5
    OUTR ebx
    mov ecx, 9
    repe scasd
    pushfd
    pop ebx
    and ebx, 0x8D5
    OUTR ebx
    OUTR ecx
    mov edi, esi
    mov ecx, 8
    xor eax, eax
    repne scasd
    OUTR ecx
    mov edi, 0x23000
    mov ecx, 12
    push esi
    rep movsd
    pop esi
    mov eax, [0x23000]
    add eax, [0x23000 + 44]
    OUTR eax
    mov ecx, 5
    push esi
    rep movsw
    movsb
    pop esi
    mov eax, [0x23000 + 48]
    mov ebx, [0x23000 + 55]
    OUTR eax
    OUTR ebx
    BEGIN
    push esi
    mov edi, esi
    mov esi, 0x24000
    mov dword [esi], 0x01020304
    mov dword [esi + 4], 0x05060708
    mov ecx, 8
    rep movsd
    pop esi
    mov eax, [esi]
    mov ebx, [esi + 28]
    OUTR eax
    OUTR ebx
    mov edi, esi
    mov ecx, 9
    mov eax, 0x1234
    rep stosd
    mov eax, [esi + 4]
    OUTR eax
    mov edi, 0x23000
    push esi
    mov ecx, 6
    repe cmpsd
    pushfd
    pop ebx
    and ebx, 0x8D5
    pop esi
    OUTR ecx
    OUTR ebx
    ; 6 PUSH and POP of it, XCHG, read-modify-write
    BEGIN
    push dword [esi]
    pop eax
    OUTR eax
    push dword 0x13579BDF
    pop dword [esi + 8]
    mov eax, [esi + 8]
    OUTR eax
    mov eax, 0x24681357
    xchg eax, [esi + 12]
    OUTR eax
    mov eax, [esi + 12]
    OUTR eax
    mov eax, 5
    add [esi + 16], eax
    pushfd
    pop ebx
    and ebx, 0x8D5
    mov eax, [esi + 16]
    OUTR eax
    OUTR ebx
    inc dword [esi + 20]
    pushfd
    pop ebx
    and ebx, 0x8D5
    OUTR ebx
    and dword [esi + 24], 0x0F
    pushfd
    pop ebx
    and ebx, 0x8C5
    OUTR ebx
    test dword [esi + 24], 0x0F
    pushfd
    pop ebx
    and ebx, 0x8C5
    OUTR ebx
    cmp dword [esi + 28], -1
    pushfd
    pop ebx
    and ebx, 0x8D5
    OUTR ebx
    bts dword [esi + 28], 3
    setc al
    movzx eax, al
    OUTR eax
    bt dword [esi + 28], 40
    setc al
    movzx eax, al
    OUTR eax
    shl dword [esi + 32], 1
    setc al
    movzx eax, al
    OUTR eax
    mov eax, [esi + 32]
    OUTR eax
    ; 7 a load, then the RAM, then a load again; once more behind a write to each
    BEGIN
    mov dword [0x23100], 0x0BADF00D
    mov eax, [esi + 0x200]
    mov ebx, [0x23100]
    mov ecx, [esi + 0x204]
    mov edx, [0x23104]
    OUTR eax
    OUTR ebx
    OUTR ecx
    mov dword [esi + 0x200], 0
    mov dword [0x23100], 0x600DF00D
    mov eax, [esi + 0x200]
    mov ebx, [0x23100]
    OUTR eax
    OUTR ebx
%assign PLACE PLACE + 1
%endrep
    ; 8 accesses that begin in the RAM's last bytes and end where there is none
    BEGIN
    ONE END
    mov eax, [esi - 2]
    OUTR eax
    mov eax, [esi - 1]
    OUTR eax
    mov eax, [esi - 3]
    OUTR eax
    movzx eax, word [esi - 1]
    OUTR eax
    mov dword [esi - 2], 0xA1B2C3D4
    mov eax, [esi - 4]
    OUTR eax
    mov eax, [esi - 2]
    OUTR eax
    mov word [esi - 1], 0x6655
    mov eax, [esi - 4]
    OUTR eax
    mov eax, [esi - 1]
    OUTR eax
    BEGIN
    push esi
    lea esi, [esi - 6]
    lodsd
    mov ebx, eax
    lodsd
    OUTR ebx
    OUTR eax
    mov esi, [esp]
    lea esi, [esi - 10]
    mov edi, 0x23200
    mov ecx, 5
    rep movsd
    mov eax, [0x23200]
    mov ebx, [0x23204]
    mov ecx, [0x23208]
    mov edx, [0x23210]
    OUTR eax
    OUTR ebx
    OUTR ecx
    OUTR edx
    pop esi
    add dword [esi - 2], 0x00010001
    pushfd
    pop ebx
    and ebx, 0x8D5
    mov eax, [esi - 4]
    OUTR eax
    OUTR ebx
    mov eax, 0x0F0F0F0F
    xchg eax, [esi - 3]
    OUTR eax
    mov eax, [esi - 4]
    OUTR eax
    push dword [esi - 1]
    pop eax
    OUTR eax
    ; 9 the stack there: what is pushed is lost
    BEGIN
    mov edi, esp
    lea esp, [esi + 0x400]
    push dword 0x11112222
    pop eax
    mov esp, edi
    OUTR eax
    lea esp, [esi + 4]
    push dword 0x33334444
    push dword 0x55556666
    pop eax
    pop ebx
    mov esp, edi
    OUTR eax
    OUTR ebx
  %if ROUND == 0
    ; paging on, the three pages mapped (PTAB: identity, 128 pages)
    mov dword [PTAB + (VEND >> 12) * 4], 0x03FFF000 + 7
    mov dword [PTAB + (VEND >> 12) * 4 + 4], 0x04000000 + 7
    mov dword [PTAB + (VLFB >> 12) * 4], 0x0F800000 + 7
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
    ; paging off first (the bench starts with it on)
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short pgoff
pgoff:
    cld
%assign ROUND 0
    ROUNDS

    mov al, 1
    out STATUS_PORT, al
    hlt
