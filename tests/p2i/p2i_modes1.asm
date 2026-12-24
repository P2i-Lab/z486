; p2i_modes1: MOV CR0, LMSW and SMSW from and to every register and memory form, refused CR0 values. The words demanded are a real Intel processor's
; (i5, /dev/kvm).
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
; ms_s02 (part S, made by pm47/ms/S/): forms of the entry and of the way back

GDTX  equ 0x3A000
IVTX  equ 0x2E000
IDTX  equ 0x2E800
RSTK  equ 0x7E00
%macro PR 1
    mov eax, %1
    out DATA_PORT, eax
%endmacro
    jmp near ms_start
align 8
ms_gdttab:
    dd 0x8, 0x0000FFFF, 0x00CF9B01      ; code32 4G
    dd 0x10, 0x0000FFFF, 0x00CF9300      ; flat data32
    dd 0x18, 0x0000FFFF, 0x00009B01      ; code16 64K
    dd 0x20, 0x0000FFFF, 0x00009300      ; data16 64K base 0
    dd 0x28, 0x0000FFFF, 0x008F9B01      ; code16 4G
    dd 0x30, 0x0000FFFF, 0x00409B01      ; code32 64K
    dd 0x40, 0x0000FFFF, 0x00009304      ; RW 64K
    dd 0x48, 0x0000FFFF, 0x00CF9304      ; RW 4G B
    dd 0x50, 0x0000FFFF, 0x008F9304      ; RW 4G
    dd 0x58, 0x0000FFFF, 0x00409304      ; RW 64K B
    dd 0x60, 0x00000FFF, 0x00009304      ; RW 4K
    dd 0x68, 0x00000000, 0x00009304      ; RW 1 byte
    dd 0x70, 0x0000FFFF, 0x00009104      ; RO 64K
    dd 0x78, 0x0000FFFF, 0x00CF9104      ; RO 4G B
    dd 0x80, 0x00000FFF, 0x00009704      ; RW down 4K
    dd 0x88, 0x00000FFF, 0x00409704      ; RW down 4K B
    dd 0x90, 0x00000000, 0x00C09704      ; RW down G B
    dd 0x98, 0x00000FFF, 0x00009504      ; RO down 4K
    dd 0xA0, 0x0000FFFF, 0x00009B04      ; code readable 64K
    dd 0xA8, 0x0000FFFF, 0x00CF9B04      ; code32 readable 4G
    dd 0xB0, 0x0000FFFF, 0x00009F04      ; conforming readable 64K
    dd 0xB8, 0x0000FFFF, 0x00009204      ; RW 64K not accessed
    dd 0xC0, 0x0000FFFF, 0x00019304      ; RW 128K
    dd 0xC8, 0x00000000, 0x00809304      ; RW 4K by G
    dd 0xD0, 0x0000FFFF, 0x0000F304      ; RW 64K DPL 3
    dd 0xD8, 0x0000FFFF, 0x00009904      ; code execute only
    dd 0xE0, 0x0000FFFF, 0x00001304      ; RW not present
    dd 0xE8, 0x0000FFFF, 0x000F9300      ; RW 1M base 0
    dd 0xF0, 0xA0001FFF, 0x00008203      ; LDT = the GDT
    dd 0xF8, 0xC0000067, 0x00008902      ; TSS32
    dd 0x100, 0x0000FFFF, 0x00CF9901      ; code32 execute only
    dd 0x108, 0x0000FFFF, 0x00CF9D01      ; code32 conforming execute only
    dd 0x110, 0x0000FFFF, 0x00009F01      ; code16 conforming
    dd 0x118, 0x0000FFFF, 0x00CF9A01      ; code32 not accessed
    dd 0x120, 0x0000FFFF, 0x00CF9301      ; alias of the code, data
    dd 0x128, 0x00007FFF, 0x00009300      ; data16 32K base 0
    dd 0x130, 0x00006FFF, 0x00009700      ; down 7000 base 0
    dd 0x138, 0x00006FFF, 0x00409700      ; down 7000 base 0 B
    dd 0x140, 0x0000FFFF, 0x00409300      ; data32 64K base 0
    dd 0x148, 0x0000FFFF, 0x008F9300      ; data16 4G base 0
    dd 0x1000, 0x0000FFFF, 0x00009B01      ; code16 64K at the real mode selector
ms_gdttab_end:
gdtr_x: dw 0x1FFF
        dd GDTX
rmidtr: dw 0x3FF
        dd IVTX
pmidtr: dw 0x1FF
        dd IDTX
align 4
; ---- real mode: a vector's stub finds out whether the code runs with 16 or 32 bits (TEST AX, 0 / JMP, or TEST EAX, imm32)
rs_0:
%assign v 0
%rep 64
    db 0xA9, 0x00, 0x00, 0xEB, 0x07
BITS 32
    db 0x6A, v
    jmp near rh32
BITS 16
    db 0x6A, v
    jmp near rh16
    times 3 db 0x90
%assign v v + 1
%endrep
BITS 16
rh16:                                        ; [vector][IP][CS][FLAGS]
    pop dx
    movzx eax, dx
    or eax, 0xF0000000
    out DATA_PORT, eax
    o32 pop eax
    out DATA_PORT, eax                       ; CS:IP
    mov edx, eax
    pop cx
    movzx eax, cx
    out DATA_PORT, eax                       ; FLAGS
    mov eax, esp
    out DATA_PORT, eax                       ; ESP as the fault found it
    and cx, 0xFEFF
    test bp, bp
    jz near hr16
    push cx

    push word 0x1000                         ; (CS may still hold a protected mode selector)
    push bp
    iret
BITS 32
rh32:                                        ; the handler runs as 32-bit code in real mode
    pop edx
    mov eax, edx
    or eax, 0xF1000000
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    o16 pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr32
; ---- protected mode
align 4
ps_0:
%assign v 0
%rep 64

%if (v == 8) || ((v >= 10) && (v <= 14)) || (v == 17)
    times 5 db 0x90
%else
    push dword 0xEEEE
%endif
    db 0x6A, v
    jmp near ph32
%assign v v + 1
%endrep
ph32:
    pop ebx
    mov eax, 0xFA000000
    or eax, ebx
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax                       ; error code
    pop eax
    out DATA_PORT, eax                       ; EIP
    pop edx
    movzx eax, dx
    out DATA_PORT, eax                       ; CS
    pop ecx
    mov eax, ecx
    out DATA_PORT, eax                       ; EFLAGS
    mov eax, esp
    out DATA_PORT, eax                       ; ESP
    cmp ebx, 14
    jne short .n14
    mov eax, cr2
    out DATA_PORT, eax
.n14:
    cmp ebx, 1
    jne short .n1
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
.n1:
    and ecx, 0xFFFFFEFF
    test ebp, ebp
    jz near hr32
    push ecx
    push edx
    push ebp
    iretd
; ---- back to the clean real mode from 32-bit and from 16-bit code, whatever the mode
hr32:
    cli
    lgdt [cs:gdtr_x]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x18:hr_pm16
BITS 16
hr16:
    cli
    o32 lgdt [cs:gdtr_x]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:hr_pm16
hr_pm16:
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, RSTK
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short $ + 2
    mov eax, 0x00000010
    mov cr0, eax
    jmp 0x1000:rm0
rm0:
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov cr2, eax
    mov ss, ax
    mov esp, RSTK
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov bx, 0x2D00
    mov ds, bx
    mov bx, [0]
    mov ds, ax
    o32 lidt [cs:rmidtr]
    push word 0x0002
    popf
    movzx ebx, bx
    mov ecx, 0x0C0C0C0C
    mov edx, 0x0D0D0D0D
    mov esi, 0x51515151
    mov edi, 0xD1D1D1D1
    xor ebp, ebp
    jmp bx
; ---- which size has the code? %1 = expected; another one ends the case
%macro DCHK 1
    db 0xA9, 0x00, 0x00, 0xEB, %%l16 - %%l32
%%l32:
BITS 32
%if %1 == 32
    PR 0xD0000032
    jmp short %%go
%else
    PR 0xD0BAD032
    jmp near hr32
%endif
%%l16:
BITS 16
%if %1 == 16
    PR 0xD0000016
%else
    PR 0xD0BAD016
    jmp near hr16
%endif
%%go:
BITS %1
%endmacro
; ---- one access: %1 segment, %2 address size, %3 bytes, %4 offset. On a fault the handler goes on behind it
%macro RD_ 4
    mov ebp, %%n
%if %2 == 16
    mov bx, (%4) & 0xFFFF
%define %%A bx
%else
    mov ebx, %4
%define %%A ebx
%endif
    xor eax, eax
%if %3 == 1
    mov al, [%1:%%A]
%elif %3 == 2
    mov ax, [%1:%%A]
%else
    mov eax, [%1:%%A]
%endif
    out DATA_PORT, eax
%%n:
%endmacro
; ---- a write (and read back, and as it was)
%macro WR_ 4
    mov ebp, %%n
%if %2 == 16
    mov bx, (%4) & 0xFFFF
%define %%A bx
%else
    mov ebx, %4
%define %%A ebx
%endif
    xor ecx, ecx
%if %3 == 1
    mov cl, [%1:%%A]
    mov byte [%1:%%A], 0xE7
    mov al, [%1:%%A]
    mov [%1:%%A], cl
    movzx eax, al
%elif %3 == 2
    mov cx, [%1:%%A]
    mov word [%1:%%A], 0xE7E6
    mov ax, [%1:%%A]
    mov [%1:%%A], cx
    movzx eax, ax
%else
    mov ecx, [%1:%%A]
    mov dword [%1:%%A], 0xE7E6E5E4
    mov eax, [%1:%%A]
    mov [%1:%%A], ecx
%endif
    out DATA_PORT, eax
%%n:
%endmacro
; ---- a register of 16 bits as a word
%macro PS 1
    mov ax, %1
    movzx eax, ax
    out DATA_PORT, eax
%endmacro
%macro PATW 1                                ; 200h bytes around %1: each double word holds its address x 9E3779B1h
    mov edi, (%1) - 0x100
    mov ecx, 0x80
%%l: imul eax, edi, 0x9E3779B1
    mov [edi], eax
    add edi, 4
    loop %%l
%endmacro
BITS 32
ms_start:
    cld
    xor eax, eax
    mov edi, GDTX
    mov ecx, 0x800
    rep stosd
    mov esi, CODE_BASE + ms_gdttab
ms_g:
    mov edi, [esi]
    mov eax, [esi + 4]
    mov [GDTX + edi], eax
    mov eax, [esi + 8]
    mov [GDTX + edi + 4], eax
    add esi, 12
    cmp esi, CODE_BASE + ms_gdttab_end
    jb ms_g
    mov edi, IVTX
    mov eax, 0x10000000 + (rs_0 - $$)
    mov ecx, 64
ms_i:
    stosd
    add eax, 20
    loop ms_i
    sub eax, 20
    mov ecx, 192
    rep stosd
    mov edi, IDTX
    mov edx, ps_0 - $$
    mov ecx, 64
ms_p:
    mov eax, edx
    and eax, 0xFFFF
    or eax, 0x00080000
    stosd
    mov eax, 0x00008E00
    stosd
    add edx, 12
    loop ms_p
    PATW 0x30100
    PATW 0x40000
    PATW 0x41000
    PATW 0x42000
    PATW 0x48000
    PATW 0x50000
    PATW 0x51000
    PATW 0x60000
    mov word [0x2D000], case_1
    lgdt [cs:gdtr_x]
    jmp dword 0x18:hr_pm16
BITS 16


; what protected mode shows: size of the code, CS, the machine status word, ESP
%macro PMST 1
    DCHK %1
    PS cs
    smsw ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
%endmacro
; what real mode shows: the same, INT's frame, a far call's return address, IRET's flags
%macro RMST 0
    DCHK 16
    PS cs
    smsw ax
    movzx eax, ax
    out DATA_PORT, eax
    o32 lidt [cs:rmidtr]
    mov bp, %%i
    int 0x21
%%i:
    push cs
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    call 0x1000:%%f
    jmp short %%g
%%f:
    pop eax
    out DATA_PORT, eax
    PS cs
    jmp 0x1000:%%g
%%g:
    mov eax, esp
    out DATA_PORT, eax
%endmacro

lm_a: dw 0x0011

; ---- 01: mov cr0, eax
case_1:
BITS 16
    PR 0xCA000001
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_2
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov eax, eax
    mov cr0, eax
    jmp 0x18:fa_1
fa_1:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_1
fb_1:
    RMST
    jmp near hr16
; ---- 02: mov cr0, ebx
case_2:
BITS 16
    PR 0xCA000002
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_3
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov ebx, eax
    mov cr0, ebx
    jmp 0x18:fa_2
fa_2:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_2
fb_2:
    RMST
    jmp near hr16
; ---- 03: mov cr0, ecx
case_3:
BITS 16
    PR 0xCA000003
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_4
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov ecx, eax
    mov cr0, ecx
    jmp 0x18:fa_3
fa_3:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_3
fb_3:
    RMST
    jmp near hr16
; ---- 04: mov cr0, edx
case_4:
BITS 16
    PR 0xCA000004
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_5
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov edx, eax
    mov cr0, edx
    jmp 0x18:fa_4
fa_4:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_4
fb_4:
    RMST
    jmp near hr16
; ---- 05: mov cr0, esi
case_5:
BITS 16
    PR 0xCA000005
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_6
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov esi, eax
    mov cr0, esi
    jmp 0x18:fa_5
fa_5:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_5
fb_5:
    RMST
    jmp near hr16
; ---- 06: mov cr0, edi
case_6:
BITS 16
    PR 0xCA000006
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_7
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov edi, eax
    mov cr0, edi
    jmp 0x18:fa_6
fa_6:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_6
fb_6:
    RMST
    jmp near hr16
; ---- 07: mov cr0, ebp
case_7:
BITS 16
    PR 0xCA000007
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_8
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov ebp, eax
    mov cr0, ebp
    jmp 0x18:fa_7
fa_7:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_7
fb_7:
    RMST
    jmp near hr16
; ---- 08: mov cr0, esp
case_8:
BITS 16
    PR 0xCA000008
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_9
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov edi, esp
    mov eax, cr0
    or al, 1
    mov esp, eax
    mov cr0, esp
    mov esp, edi
    jmp 0x18:fa_8
fa_8:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_8
fb_8:
    RMST
    jmp near hr16
; ---- 09: lmsw ax
case_9:
BITS 16
    PR 0xCA000009
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_10
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    smsw ax
    or al, 1
    mov ax, ax
    lmsw ax
    jmp 0x18:fa_9
fa_9:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_9
fb_9:
    RMST
    jmp near hr16
; ---- 0a: lmsw bx
case_10:
BITS 16
    PR 0xCA00000A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_11
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    smsw ax
    or al, 1
    mov bx, ax
    lmsw bx
    jmp 0x18:fa_10
fa_10:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_10
fb_10:
    RMST
    jmp near hr16
; ---- 0b: lmsw cx
case_11:
BITS 16
    PR 0xCA00000B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_12
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    smsw ax
    or al, 1
    mov cx, ax
    lmsw cx
    jmp 0x18:fa_11
fa_11:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_11
fb_11:
    RMST
    jmp near hr16
; ---- 0c: lmsw dx
case_12:
BITS 16
    PR 0xCA00000C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_13
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    smsw ax
    or al, 1
    mov dx, ax
    lmsw dx
    jmp 0x18:fa_12
fa_12:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_12
fb_12:
    RMST
    jmp near hr16
; ---- 0d: lmsw si
case_13:
BITS 16
    PR 0xCA00000D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_14
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    smsw ax
    or al, 1
    mov si, ax
    lmsw si
    jmp 0x18:fa_13
fa_13:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_13
fb_13:
    RMST
    jmp near hr16
; ---- 0e: lmsw di
case_14:
BITS 16
    PR 0xCA00000E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_15
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    smsw ax
    or al, 1
    mov di, ax
    lmsw di
    jmp 0x18:fa_14
fa_14:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_14
fb_14:
    RMST
    jmp near hr16
; ---- 0f: lmsw bp
case_15:
BITS 16
    PR 0xCA00000F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_16
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    smsw ax
    or al, 1
    mov bp, ax
    lmsw bp
    jmp 0x18:fa_15
fa_15:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_15
fb_15:
    RMST
    jmp near hr16
; ---- 10: lmsw sp
case_16:
BITS 16
    PR 0xCA000010
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_17
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov edi, esp
    smsw ax
    or al, 1
    mov sp, ax
    lmsw sp
    mov esp, edi
    jmp 0x18:fa_16
fa_16:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_16
fb_16:
    RMST
    jmp near hr16
; ---- 11: back by mov cr0, eax
case_17:
BITS 16
    PR 0xCA000011
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_18
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_17
fa_17:

    PMST 16
    mov eax, cr0
    and al, 0xFE
    mov eax, eax
    mov cr0, eax
    jmp 0x1000:fb_17
fb_17:
    RMST
    jmp near hr16
; ---- 12: back by mov cr0, ebx
case_18:
BITS 16
    PR 0xCA000012
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_19
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_18
fa_18:

    PMST 16
    mov eax, cr0
    and al, 0xFE
    mov ebx, eax
    mov cr0, ebx
    jmp 0x1000:fb_18
fb_18:
    RMST
    jmp near hr16
; ---- 13: back by mov cr0, ecx
case_19:
BITS 16
    PR 0xCA000013
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_20
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_19
fa_19:

    PMST 16
    mov eax, cr0
    and al, 0xFE
    mov ecx, eax
    mov cr0, ecx
    jmp 0x1000:fb_19
fb_19:
    RMST
    jmp near hr16
; ---- 14: back by mov cr0, edx
case_20:
BITS 16
    PR 0xCA000014
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_21
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_20
fa_20:

    PMST 16
    mov eax, cr0
    and al, 0xFE
    mov edx, eax
    mov cr0, edx
    jmp 0x1000:fb_20
fb_20:
    RMST
    jmp near hr16
; ---- 15: back by mov cr0, esi
case_21:
BITS 16
    PR 0xCA000015
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_22
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_21
fa_21:

    PMST 16
    mov eax, cr0
    and al, 0xFE
    mov esi, eax
    mov cr0, esi
    jmp 0x1000:fb_21
fb_21:
    RMST
    jmp near hr16
; ---- 16: back by mov cr0, edi
case_22:
BITS 16
    PR 0xCA000016
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_23
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_22
fa_22:

    PMST 16
    mov eax, cr0
    and al, 0xFE
    mov edi, eax
    mov cr0, edi
    jmp 0x1000:fb_22
fb_22:
    RMST
    jmp near hr16
; ---- 17: back by mov cr0, ebp
case_23:
BITS 16
    PR 0xCA000017
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_24
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_23
fa_23:

    PMST 16
    mov eax, cr0
    and al, 0xFE
    mov ebp, eax
    mov cr0, ebp
    jmp 0x1000:fb_23
fb_23:
    RMST
    jmp near hr16
; ---- 18: back by mov cr0, esp
case_24:
BITS 16
    PR 0xCA000018
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_25
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_24
fa_24:

    PMST 16
    mov edi, esp
    mov eax, cr0
    and al, 0xFE
    mov esp, eax
    mov cr0, esp
    mov esp, edi
    jmp 0x1000:fb_24
fb_24:
    RMST
    jmp near hr16
; ---- 19: lmsw [0x510]
case_25:
BITS 16
    PR 0xCA000019
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_26
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [0x510]
    jmp 0x18:fa_25
fa_25:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_25
fb_25:
    RMST
    jmp near hr16
; ---- 1a: lmsw [bx + 0x10]
case_26:
BITS 16
    PR 0xCA00001A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_27
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [bx + 0x10]
    jmp 0x18:fa_26
fa_26:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_26
fb_26:
    RMST
    jmp near hr16
; ---- 1b: lmsw [bx + si]
case_27:
BITS 16
    PR 0xCA00001B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_28
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [bx + si]
    jmp 0x18:fa_27
fa_27:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_27
fb_27:
    RMST
    jmp near hr16
; ---- 1c: lmsw [bp + 0x10]
case_28:
BITS 16
    PR 0xCA00001C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_29
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [bp + 0x10]
    jmp 0x18:fa_28
fa_28:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_28
fb_28:
    RMST
    jmp near hr16
; ---- 1d: lmsw [bp + si]
case_29:
BITS 16
    PR 0xCA00001D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_30
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [bp + si]
    jmp 0x18:fa_29
fa_29:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_29
fb_29:
    RMST
    jmp near hr16
; ---- 1e: lmsw [es:0x510]
case_30:
BITS 16
    PR 0xCA00001E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_31
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [es:0x510]
    jmp 0x18:fa_30
fa_30:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_30
fb_30:
    RMST
    jmp near hr16
; ---- 1f: lmsw [fs:si + 0x500]
case_31:
BITS 16
    PR 0xCA00001F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_32
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [fs:si + 0x500]
    jmp 0x18:fa_31
fa_31:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_31
fb_31:
    RMST
    jmp near hr16
; ---- 20: lmsw [gs:0x510]
case_32:
BITS 16
    PR 0xCA000020
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_33
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [gs:0x510]
    jmp 0x18:fa_32
fa_32:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_32
fb_32:
    RMST
    jmp near hr16
; ---- 21: lmsw [ss:0x510]
case_33:
BITS 16
    PR 0xCA000021
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_34
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [ss:0x510]
    jmp 0x18:fa_33
fa_33:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_33
fb_33:
    RMST
    jmp near hr16
; ---- 22: lmsw [ebx + 0x10]
case_34:
BITS 16
    PR 0xCA000022
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_35
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [ebx + 0x10]
    jmp 0x18:fa_34
fa_34:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_34
fb_34:
    RMST
    jmp near hr16
; ---- 23: lmsw [ebx + ecx * 4]
case_35:
BITS 16
    PR 0xCA000023
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_36
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [ebx + ecx * 4]
    jmp 0x18:fa_35
fa_35:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_35
fb_35:
    RMST
    jmp near hr16
; ---- 24: lmsw [dword 0x510]
case_36:
BITS 16
    PR 0xCA000024
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_37
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [dword 0x510]
    jmp 0x18:fa_36
fa_36:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_36
fb_36:
    RMST
    jmp near hr16
; ---- 25: lmsw [0x513]
case_37:
BITS 16
    PR 0xCA000025
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_38
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [0x513]
    jmp 0x18:fa_37
fa_37:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_37
fb_37:
    RMST
    jmp near hr16
; ---- 26: lmsw [esp + 0x510 - 0x7E00]
case_38:
BITS 16
    PR 0xCA000026
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_39
    xor ax, ax
    mov ds, ax
    mov word [0x510], 0x0011
    mov word [0x600], 0x11
    mov bx, 0x500
    mov si, 0x10
    mov bp, 0x500
    mov ebx, 0x500
    mov ecx, 4
    mov word [0x513], 0x0011
    o32 lidt [cs:pmidtr]
    lmsw [esp + 0x510 - 0x7E00]
    jmp 0x18:fa_38
fa_38:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_38
fb_38:
    RMST
    jmp near hr16
; ---- 27: lmsw [cs:x]
case_39:
BITS 16
    PR 0xCA000027
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_40
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    lmsw [cs:lm_a]
    jmp 0x18:fa_39
fa_39:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_39
fb_39:
    RMST
    jmp near hr16
; ---- 28: lmsw 0001 (then cr0 read)
case_40:
BITS 16
    PR 0xCA000028
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_41
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0001
    lmsw ax
    jmp 0x18:fa_40
fa_40:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_40
fb_40:
    RMST
    jmp near hr16
; ---- 29: lmsw 0001 (then cr0 read)
case_41:
BITS 16
    PR 0xCA000029
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_42
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0001
    lmsw ax
    jmp 0x18:fa_41
fa_41:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_41
fb_41:
    RMST
    jmp near hr16
; ---- 2a: lmsw 0003 (then cr0 read)
case_42:
BITS 16
    PR 0xCA00002A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_43
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0003
    lmsw ax
    jmp 0x18:fa_42
fa_42:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_42
fb_42:
    RMST
    jmp near hr16
; ---- 2b: lmsw 0003 (then cr0 read)
case_43:
BITS 16
    PR 0xCA00002B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_44
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0003
    lmsw ax
    jmp 0x18:fa_43
fa_43:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_43
fb_43:
    RMST
    jmp near hr16
; ---- 2c: lmsw 0005 (then cr0 read)
case_44:
BITS 16
    PR 0xCA00002C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_45
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0005
    lmsw ax
    jmp 0x18:fa_44
fa_44:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_44
fb_44:
    RMST
    jmp near hr16
; ---- 2d: lmsw 0005 (then cr0 read)
case_45:
BITS 16
    PR 0xCA00002D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_46
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0005
    lmsw ax
    jmp 0x18:fa_45
fa_45:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_45
fb_45:
    RMST
    jmp near hr16
; ---- 2e: lmsw 0007 (then cr0 read)
case_46:
BITS 16
    PR 0xCA00002E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_47
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0007
    lmsw ax
    jmp 0x18:fa_46
fa_46:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_46
fb_46:
    RMST
    jmp near hr16
; ---- 2f: lmsw 0007 (then cr0 read)
case_47:
BITS 16
    PR 0xCA00002F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_48
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0007
    lmsw ax
    jmp 0x18:fa_47
fa_47:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_47
fb_47:
    RMST
    jmp near hr16
; ---- 30: lmsw 0009 (then cr0 read)
case_48:
BITS 16
    PR 0xCA000030
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_49
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0009
    lmsw ax
    jmp 0x18:fa_48
fa_48:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_48
fb_48:
    RMST
    jmp near hr16
; ---- 31: lmsw 0009 (then cr0 read)
case_49:
BITS 16
    PR 0xCA000031
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_50
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0009
    lmsw ax
    jmp 0x18:fa_49
fa_49:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_49
fb_49:
    RMST
    jmp near hr16
; ---- 32: lmsw 000b (then cr0 read)
case_50:
BITS 16
    PR 0xCA000032
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_51
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x000B
    lmsw ax
    jmp 0x18:fa_50
fa_50:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_50
fb_50:
    RMST
    jmp near hr16
; ---- 33: lmsw 000b (then cr0 read)
case_51:
BITS 16
    PR 0xCA000033
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_52
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x000B
    lmsw ax
    jmp 0x18:fa_51
fa_51:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_51
fb_51:
    RMST
    jmp near hr16
; ---- 34: lmsw 000d (then cr0 read)
case_52:
BITS 16
    PR 0xCA000034
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_53
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x000D
    lmsw ax
    jmp 0x18:fa_52
fa_52:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_52
fb_52:
    RMST
    jmp near hr16
; ---- 35: lmsw 000d (then cr0 read)
case_53:
BITS 16
    PR 0xCA000035
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_54
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x000D
    lmsw ax
    jmp 0x18:fa_53
fa_53:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_53
fb_53:
    RMST
    jmp near hr16
; ---- 36: lmsw 000f (then cr0 read)
case_54:
BITS 16
    PR 0xCA000036
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_55
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x000F
    lmsw ax
    jmp 0x18:fa_54
fa_54:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_54
fb_54:
    RMST
    jmp near hr16
; ---- 37: lmsw 000f (then cr0 read)
case_55:
BITS 16
    PR 0xCA000037
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_56
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x000F
    lmsw ax
    jmp 0x18:fa_55
fa_55:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_55
fb_55:
    RMST
    jmp near hr16
; ---- 38: lmsw fff1
case_56:
BITS 16
    PR 0xCA000038
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_57
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0xFFF1
    lmsw ax
    jmp 0x18:fa_56
fa_56:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_56
fb_56:
    RMST
    jmp near hr16
; ---- 39: lmsw ffff
case_57:
BITS 16
    PR 0xCA000039
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_58
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0xFFFF
    lmsw ax
    jmp 0x18:fa_57
fa_57:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_57
fb_57:
    RMST
    jmp near hr16
; ---- 3a: lmsw 8001
case_58:
BITS 16
    PR 0xCA00003A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_59
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x8001
    lmsw ax
    jmp 0x18:fa_58
fa_58:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_58
fb_58:
    RMST
    jmp near hr16
; ---- 3b: lmsw 0021
case_59:
BITS 16
    PR 0xCA00003B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_60
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0021
    lmsw ax
    jmp 0x18:fa_59
fa_59:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_59
fb_59:
    RMST
    jmp near hr16
; ---- 3c: lmsw 0011
case_60:
BITS 16
    PR 0xCA00003C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_61
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ax, 0x0011
    lmsw ax
    jmp 0x18:fa_60
fa_60:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_60
fb_60:
    RMST
    jmp near hr16
; ---- 3d: PE, then lmsw 0000 in protected mode
case_61:
BITS 16
    PR 0xCA00003D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_62
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_61
fa_61:
    mov ax, 0x0000
    lmsw ax
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_61
fb_61:
    RMST
    jmp near hr16
; ---- 3e: PE, then lmsw 0002 in protected mode
case_62:
BITS 16
    PR 0xCA00003E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_63
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_62
fa_62:
    mov ax, 0x0002
    lmsw ax
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_62
fb_62:
    RMST
    jmp near hr16
; ---- 3f: PE, then lmsw 0008 in protected mode
case_63:
BITS 16
    PR 0xCA00003F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_64
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_63
fa_63:
    mov ax, 0x0008
    lmsw ax
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_63
fb_63:
    RMST
    jmp near hr16
; ---- 40: PE, then lmsw fff0 in protected mode
case_64:
BITS 16
    PR 0xCA000040
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_65
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_64
fa_64:
    mov ax, 0xFFF0
    lmsw ax
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_64
fb_64:
    RMST
    jmp near hr16
; ---- 41: PE, then lmsw 000e in protected mode
case_65:
BITS 16
    PR 0xCA000041
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_66
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_65
fa_65:
    mov ax, 0x000E
    lmsw ax
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_65
fb_65:
    RMST
    jmp near hr16
; ---- 42: real mode: mov cr0, 80000010
case_66:
BITS 16
    PR 0xCA000042
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_67
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ebp, fx_80000010
    o32 lidt [cs:rmidtr]
    mov eax, 0x80000010
    mov cr0, eax
    nop
fx_80000010:
    mov eax, cr0
    out DATA_PORT, eax
    o32 lidt [cs:pmidtr]
    mov eax, 0x11
    mov cr0, eax
    jmp 0x18:fa_66
fa_66:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_66
fb_66:
    RMST
    jmp near hr16
; ---- 43: protected mode: mov cr0, 80000010
case_67:
BITS 16
    PR 0xCA000043
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_68
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_67
fa_67:
    mov ebp, fy_80000010
    mov eax, 0x80000010
    mov cr0, eax
    nop
fy_80000010:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_67
fb_67:
    RMST
    jmp near hr16
; ---- 44: real mode: mov cr0, 20000010
case_68:
BITS 16
    PR 0xCA000044
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_69
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ebp, fx_20000010
    o32 lidt [cs:rmidtr]
    mov eax, 0x20000010
    mov cr0, eax
    nop
fx_20000010:
    mov eax, cr0
    out DATA_PORT, eax
    o32 lidt [cs:pmidtr]
    mov eax, 0x11
    mov cr0, eax
    jmp 0x18:fa_68
fa_68:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_68
fb_68:
    RMST
    jmp near hr16
; ---- 45: protected mode: mov cr0, 20000010
case_69:
BITS 16
    PR 0xCA000045
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_70
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_69
fa_69:
    mov ebp, fy_20000010
    mov eax, 0x20000010
    mov cr0, eax
    nop
fy_20000010:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_69
fb_69:
    RMST
    jmp near hr16
; ---- 46: real mode: mov cr0, 20000011
case_70:
BITS 16
    PR 0xCA000046
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_71
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ebp, fx_20000011
    o32 lidt [cs:rmidtr]
    mov eax, 0x20000011
    mov cr0, eax
    nop
fx_20000011:
    mov eax, cr0
    out DATA_PORT, eax
    o32 lidt [cs:pmidtr]
    mov eax, 0x11
    mov cr0, eax
    jmp 0x18:fa_70
fa_70:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_70
fb_70:
    RMST
    jmp near hr16
; ---- 47: real mode: mov cr0, a0000010
case_71:
BITS 16
    PR 0xCA000047
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_72
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov ebp, fx_a0000010
    o32 lidt [cs:rmidtr]
    mov eax, 0xA0000010
    mov cr0, eax
    nop
fx_a0000010:
    mov eax, cr0
    out DATA_PORT, eax
    o32 lidt [cs:pmidtr]
    mov eax, 0x11
    mov cr0, eax
    jmp 0x18:fa_71
fa_71:

    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_71
fb_71:
    RMST
    jmp near hr16
; ---- 48: protected mode: mov cr0, a0000010
case_72:
BITS 16
    PR 0xCA000048
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_73
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:fa_72
fa_72:
    mov ebp, fy_a0000010
    mov eax, 0xA0000010
    mov cr0, eax
    nop
fy_a0000010:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_72
fb_72:
    RMST
    jmp near hr16
; ---- 49: mov cr0, 00000011
case_73:
BITS 16
    PR 0xCA000049
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_74
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x11
    mov cr0, eax
    jmp 0x18:fa_73
fa_73:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_73
fb_73:
    RMST
    jmp near hr16
; ---- 4a: mov cr0, 00000013
case_74:
BITS 16
    PR 0xCA00004A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_75
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x13
    mov cr0, eax
    jmp 0x18:fa_74
fa_74:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_74
fb_74:
    RMST
    jmp near hr16
; ---- 4b: mov cr0, 00000015
case_75:
BITS 16
    PR 0xCA00004B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_76
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x15
    mov cr0, eax
    jmp 0x18:fa_75
fa_75:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_75
fb_75:
    RMST
    jmp near hr16
; ---- 4c: mov cr0, 00000019
case_76:
BITS 16
    PR 0xCA00004C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_77
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x19
    mov cr0, eax
    jmp 0x18:fa_76
fa_76:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_76
fb_76:
    RMST
    jmp near hr16
; ---- 4d: mov cr0, 0000001f
case_77:
BITS 16
    PR 0xCA00004D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_78
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x1F
    mov cr0, eax
    jmp 0x18:fa_77
fa_77:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_77
fb_77:
    RMST
    jmp near hr16
; ---- 4e: mov cr0, 00000031
case_78:
BITS 16
    PR 0xCA00004E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_79
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x31
    mov cr0, eax
    jmp 0x18:fa_78
fa_78:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_78
fb_78:
    RMST
    jmp near hr16
; ---- 4f: mov cr0, 00010011
case_79:
BITS 16
    PR 0xCA00004F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_80
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x10011
    mov cr0, eax
    jmp 0x18:fa_79
fa_79:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_79
fb_79:
    RMST
    jmp near hr16
; ---- 50: mov cr0, 00040011
case_80:
BITS 16
    PR 0xCA000050
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_81
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x40011
    mov cr0, eax
    jmp 0x18:fa_80
fa_80:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_80
fb_80:
    RMST
    jmp near hr16
; ---- 51: mov cr0, 0005003f
case_81:
BITS 16
    PR 0xCA000051
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_82
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x5003F
    mov cr0, eax
    jmp 0x18:fa_81
fa_81:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_81
fb_81:
    RMST
    jmp near hr16
; ---- 52: mov cr0, 40000011
case_82:
BITS 16
    PR 0xCA000052
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_83
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x40000011
    mov cr0, eax
    jmp 0x18:fa_82
fa_82:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_82
fb_82:
    RMST
    jmp near hr16
; ---- 53: mov cr0, 60000011
case_83:
BITS 16
    PR 0xCA000053
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_84
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x60000011
    mov cr0, eax
    jmp 0x18:fa_83
fa_83:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_83
fb_83:
    RMST
    jmp near hr16
; ---- 54: mov cr0, e0000011
case_84:
BITS 16
    PR 0xCA000054
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_85
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0xE0000011
    mov cr0, eax
    jmp 0x18:fa_84
fa_84:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_84
fb_84:
    RMST
    jmp near hr16
; ---- 55: mov cr0, 80000011
case_85:
BITS 16
    PR 0xCA000055
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_86
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x80000011
    mov cr0, eax
    jmp 0x18:fa_85
fa_85:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_85
fb_85:
    RMST
    jmp near hr16
; ---- 56: mov cr0, 80010011
case_86:
BITS 16
    PR 0xCA000056
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_87
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x80010011
    mov cr0, eax
    jmp 0x18:fa_86
fa_86:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_86
fb_86:
    RMST
    jmp near hr16
; ---- 57: mov cr0, 00000001
case_87:
BITS 16
    PR 0xCA000057
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_88
    xor ax, ax
    mov ds, ax

    o32 lidt [cs:pmidtr]
    mov eax, 0x1
    mov cr0, eax
    jmp 0x18:fa_87
fa_87:
    mov eax, cr0
    out DATA_PORT, eax
    PMST 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:fb_87
fb_87:
    RMST
    jmp near hr16

case_88:
    PR 0xCA0000FF
    o32 lgdt [cs:gdtr_x]
    mov eax, 0x11
    mov cr0, eax
    jmp dword 0x08:ms_fin
BITS 32
ms_fin:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x30000


    mov al, 1
    out STATUS_PORT, al
    hlt
