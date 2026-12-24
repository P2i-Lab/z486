; p2i_shall: every shift and rotate of a register, a register pair and memory, every size, counts 0 to 31: results and flags (shplain, shtmp). The
; words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases numbers 1 ... 27 (hexadecimal): the flags that Intel leaves
; undefined.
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
; h_shall: every shift and rotate, every size, every count from 0 to 31, by CL and by a constant, on a register, on AH..BH and in memory, with the
; conditional jump right behind it; SHLD and SHRD of both sizes with every count. Words: a running sum for each group (operation, size, form).
SMEM equ 0x21000
    jmp sh_go
; the running sum in ESI: the result (EAX) and the flags that the documentation defines (EDX) or all of them
%macro HSH 0
    lea esi, [esi*8 + esi + 0x1234567]
    xor esi, eax
    lea esi, [esi*2 + esi]
    add esi, edx
%endmacro
; by CL: operation, size in bits. EDI = the value, EBP counts 31..0
%macro SHCL 2
    BEGIN
    xor esi, esi
    mov ebp, 31
%%l:
    mov ecx, ebp
    mov eax, edi
%if %2 = 8
    %1 al, cl
%elif %2 = 16
    %1 ax, cl
%else
    %1 eax, cl
%endif
    pushfd
    pop edx
    and edx, 0xFFFFFFEF                 ; not AF
    HSH
    mov eax, edi
%if %2 = 8
    %1 ah, cl
%elif %2 = 16
    %1 ax, cl
%else
    %1 eax, cl
%endif
    setc dl
    sets dh
    HSH
    mov eax, edi
%if %2 = 8
    %1 al, cl
%elif %2 = 16
    %1 ax, cl
%else
    %1 eax, cl
%endif
    jz %%z
    add esi, 0x111
%%z:
    mov [SMEM], edi
%if %2 = 8
    %1 byte [SMEM + 1], cl
%elif %2 = 16
    %1 word [SMEM], cl
%else
    %1 dword [SMEM], cl
%endif
    setc dl
    setz dh
    mov eax, [SMEM]
    HSH
    dec ebp
    jns %%l
    OUTR esi
%endmacro
; by a constant: the same, one after the other
%macro SHIM 2
    BEGIN
    xor esi, esi
%assign %%k 0
%rep 32
    mov eax, edi
    mov ebx, edi
%if %2 = 8
    %1 al, %%k
%elif %2 = 16
    %1 ax, %%k
%else
    %1 eax, %%k
%endif
    pushfd
    pop edx
    and edx, 0xFFFFFFEF
    HSH
%if %2 = 8
    %1 bh, %%k
%elif %2 = 16
    %1 bx, %%k
%else
    %1 ebx, %%k
%endif
    mov eax, ebx
    setc dl
    setns dh
    HSH
%assign %%k %%k + 1
%endrep
    OUTR esi
%endmacro
; SHLD / SHRD: operation, size
%macro SHXD 2
    BEGIN
    xor esi, esi
    mov ebp, 31
%%l:
    mov ecx, ebp
    mov eax, edi
    mov ebx, 0x5A96C387
%if %2 = 16
    %1 ax, bx, cl
%else
    %1 eax, ebx, cl
%endif
    pushfd
    pop edx
    and edx, 0xFFFFFFEF
    HSH
    mov [SMEM], edi
%if %2 = 16
    %1 [SMEM], bx, cl
%else
    %1 [SMEM], ebx, cl
%endif
    setc dl
    sets dh
    mov eax, [SMEM]
    HSH
    dec ebp
    jns %%l
    OUTR esi
    xor esi, esi
%assign %%k 0
%rep 32
    mov eax, edi
%if %2 = 16
    %1 ax, bx, %%k
%else
    %1 eax, ebx, %%k
%endif
    setc dl
    setz dh
    HSH
%assign %%k %%k + 1
%endrep
    OUTR esi
%endmacro
%macro SHSET 0
%assign sz 8
%rep 3
    SHCL shl, sz
    SHCL shr, sz
    SHCL sar, sz
    SHCL rol, sz
    SHCL ror, sz
    SHCL rcl, sz
    SHCL rcr, sz
%assign sz sz * 2
%endrep
    SHXD shld, 16
    SHXD shrd, 16
    SHXD shld, 32
    SHXD shrd, 32
%endmacro
%macro SIMSET 0
%assign sz 8
%rep 3
    SHIM shl, sz
    SHIM shr, sz
    SHIM sar, sz
    SHIM rol, sz
    SHIM ror, sz
    SHIM rcl, sz
    SHIM rcr, sz
%assign sz sz * 2
%endrep
%endmacro
sh_vals: dd 0x80000181, 0x7F3C8E95, 0xFFFF7FFE, 0x0001A57B, 0
sh_go:
    mov dword [0x21010], sh_vals + CODE_BASE
sh_next:
    mov eax, [0x21010]
    mov edi, [eax]
    test edi, edi
    jz near sh_end
    add dword [0x21010], 4
    clc
    SHSET
    SIMSET
    jmp near sh_next
sh_end:

    mov al, 1
    out STATUS_PORT, al
    hlt
