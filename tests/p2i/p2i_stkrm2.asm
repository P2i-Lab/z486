; p2i_stkrm2: stack sequences in real mode with a 32-bit descriptor left in SS (rmss). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; the sequences of p2i_stkfwd, their stack pointers printed one by one, in real mode with a 32-bit stack's descriptor left in SS
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF        ; 28: 16-bit code, this program
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B01
    mov dword [CODE_BASE + gdt + 0x38], 0x0000FFFF        ; 38: 32-bit stack of 4 GB, base 40000h
    mov dword [CODE_BASE + gdt + 0x3C], 0x00CF9304
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF        ; 40: 16-bit data, limit FFFFh, base 0
    mov dword [CODE_BASE + gdt + 0x44], 0x00009300
    mov ax, 0x38
    mov ss, ax
    mov esp, 0x10000
    jmp 0x28:xm16
BITS 16
xm16:
    mov ax, 0x40
    mov ds, ax
    mov es, ax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    and eax, 0xFFFFFFFE
    mov cr0, eax
    jmp 0x1000:xrm
xval:  dd 0
xscr:  dd 0, 0
xeight: dd 8
xrm:
    mov ax, 0x1000
    mov ds, ax
    mov es, ax
%macro P 1
    mov eax, %1
    out DATA_PORT, eax
%endmacro
%macro S0 0
    BEGIN
    mov ax, 0x4000
    mov ss, ax
    mov ecx, SVAL
    mov [xval], ecx
    mov eax, 0xA1A2A3A4
    mov ebx, 0x1B2B3B4B
    mov esi, 0x51525354
    mov edi, 0x61626364
    mov ebp, 0x00018000
    mov dword [xscr], 0
%endmacro
%macro SEQS 1
%define SVAL %1
    S0
    mov esp, ecx
    push eax
    P esp
    S0
    mov esp, ecx
    push ax
    push bx
    push ecx
    push si
    push edi
    P esp
    pop ebx
    pop dx
    pop ax
    pop edx
    mov edi, eax
    P edx
    P ebx
    P edi
    P esp
    S0
    mov esp, [xval]
    pop ebx
    P esp
    S0
    mov sp, [xval]
    push cx
    P esp
    S0
    mov esp, 0x00010020
    mov sp, cx
    push cx
    P esp
    S0
    mov esp, 0x00010020
    mov sp, cx
    pop bx
    P esp
    S0
    lea esp, [ecx]
    push cx
    lea esp, [esp + 4]
    push ecx
    P esp
    S0
    mov esp, 0x0001FFF0
    add sp, cx
    push ecx
    P esp
    S0
    mov esp, ecx
    push ecx
    pop esp
    push ax
    P esp
    S0
    mov esp, ecx
    push cx
    pop sp
    P esp
    S0
    mov esp, ecx
    call %%sub
    jmp %%over
%%sub:
    mov edi, esp
    push cx
    push ecx
    pop ebx
    pop dx
    ret
%%over:
    P esp
    P edi
    S0                                      ; a frame
    mov esp, ecx
    mov ebp, ecx
    enter 8, 0
    mov edi, esp
    mov esi, ebp
    push cx
    leave
    P esp
    P edi
    P esi
    P ebp
    S0
    mov esp, ecx
    pushf
    push es
    push ds
    P esp
    pop ds
    pop es
    popf
    P esp
    S0
    mov esp, ecx
    pushfd
    P esp
    popfd
    P esp
    S0
    mov esp, ecx
    push byte 5
    push word 0x1234
    push dword 0x12345678
    push word [xval]
    push dword [xval]
    P esp
    pop dword [xscr]
    pop word [xscr + 4]
    P esp
    P [xscr]
    S0
    mov esp, ecx
    pushaw
    mov edi, esp
    popaw
    P esp
    P edi
    S0
    mov esp, ecx
    pushad
    mov edi, esp
    popad
    P esp
    P edi
    S0
    mov esp, ecx
    inc esp
    push cx
    dec sp
    push ecx
    P esp
    S0
    movzx esp, cx
    add esp, 0x10000
    push ecx
    and sp, 0xFFFE
    push cx
    P esp
    S0
    mov esp, ecx
    add esp, [xeight]
    push ecx
    P esp
    S0                                      ; [bp], [ebp], [esp] themselves
    mov esp, ecx
    mov dword [ss:esp - 4], 0x11223344
    pop ebx
    mov esp, ecx
    push dword 0x55667788
    P [ss:esp]
    P esp
    S0
    mov esp, ecx
    push word 0x1000
    push word %%fr
    retf
%%fr:
    P esp
    S0
    mov esp, ecx
    pushf
    push word 0x1000
    push word %%ir
    iret
%%ir:
    P esp
    S0
    mov esp, ecx
    call 0x1000:%%cf
%%cf:
    P esp
%endmacro
    SEQS 0x00010000
    SEQS 0x0000FFFE
    ; the stack's memory: which of the two addresses did a push of SS with the B bit's descriptor use
    BEGIN
    mov ax, 0x4000
    mov ss, ax
    mov ax, 0x5000
    mov fs, ax
    mov dword [fs:0x0100], 0
    mov ax, 0x4000
    mov gs, ax
    mov dword [gs:0x0100], 0
    mov esp, 0x00010104
    push dword 0x77777777
    P [fs:0x0100]
    P [gs:0x0100]
    P esp
    mov eax, cr0                            ; back
    or eax, 1
    mov cr0, eax
    or eax, 0x80000000
    mov cr0, eax
    jmp dword 0x08:xback
BITS 32
xback:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000

    mov al, 1
    out STATUS_PORT, al
    hlt
