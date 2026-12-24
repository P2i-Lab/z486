; p2i_modes3: single step over MOV CR0, LMSW, MOV SS, far transfers, INT and REP MOVS in both modes. The words demanded are a real Intel processor's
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
; ms_s15 (part S, made by pm47/ms/S/): single step across the ways between the modes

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
    dd 0x150, 0x0000EFFF, 0x00009B01      ; code16 EFFF
    dd 0x158, 0x0000EFFF, 0x00409B01      ; code32 EFFF
    dd 0x160, 0x0000FFFF, 0x00009901      ; code16 execute only
    dd 0x168, 0x0000FFFF, 0x00009D01      ; code16 conforming execute only
    dd 0x170, 0x0000FFFF, 0x00019B01      ; code16 128K
    dd 0x1000, 0x0000FFFF, 0x00009B01      ; code16 64K at the real mode selector
ms_gdttab_end:
gdtr_x: dw 0x1FFF
        dd GDTX
rmidtr: dw 0x3FF
        dd IVTX
pmidtr: dw 0x1FF
        dd IDTX
align 64
resv:   dw 0                                 ; not 0: a fault's handler goes on there, whatever (E)BP holds
align 64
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
    cmp ebp, 0xFFFF0000
    jae short rh16b
    cmp word [cs:resv], 0
    je short rh16b
    mov bp, [cs:resv]
rh16b:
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
    cmp ebp, 0xFFFF0000
    jb short .rs
    movzx ebp, bp
    jmp short .rv
.rs:
    cmp word [cs:resv], 0
    je short .rv
    movzx ebp, word [cs:resv]
.rv:
    test ebp, ebp
    jz near hr32
    push ecx
    push edx
    push ebp
    iretd
; ---- back to the clean real mode from 32-bit and from 16-bit code, whatever the mode
hr32:
    cli
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x18:hr_pm16
BITS 16
hr16:
    cli
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:hr_pm16
hr_pm16:
    o32 lgdt [cs:gdtr_x]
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
    mov bx, 0x1000
    mov ds, bx
    mov [resv], ax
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


DUAL equ 0x2F000
BITS 16
align 4
dualr: dw 0x3FF
       dd DUAL
stepstop: dw 0
bpend: dw 0
dbh16:
    push eax
    push ebp
    movzx ebp, sp
    mov eax, [bp + 8]
    out DATA_PORT, eax                       ; CS:IP
    movzx eax, word [bp + 12]
    or eax, 0x51000000
    out DATA_PORT, eax                       ; FLAGS
    mov eax, dr6
    and eax, 0xE00F
    or eax, 0xD6000000
    out DATA_PORT, eax                       ; DR6
    test al, 0x0F
    jz short dbh16a
    xor eax, eax
    mov dr7, eax
dbh16a:
    xor eax, eax
    mov dr6, eax
    mov ax, [bp + 8]
    cmp ax, [cs:stepstop]
    jne short dbh16b
    and word [bp + 12], 0xFEFF
dbh16b:
    mov word [bp + 10], 0x1000               ; (CS may still hold a protected mode selector)
    pop ebp
    pop eax
    iret
BITS 32
dbh32:
    push eax
    push ebp
    mov ebp, esp
    mov eax, [ss:ebp + 8]
    out DATA_PORT, eax                       ; EIP
    movzx eax, word [ss:ebp + 12]
    or eax, 0x32000000
    out DATA_PORT, eax                       ; CS
    mov eax, [ss:ebp + 16]
    out DATA_PORT, eax                       ; EFLAGS
    mov eax, dr6
    and eax, 0xE00F
    or eax, 0xD6000000
    out DATA_PORT, eax                       ; DR6
    test al, 0x0F
    jz short dbh32a
    xor eax, eax
    mov dr7, eax
dbh32a:
    xor eax, eax
    mov dr6, eax
    mov ax, [ss:ebp + 8]
    cmp ax, [cs:stepstop]
    jne short dbh32b
    and dword [ss:ebp + 16], 0xFFFFFEFF
dbh32b:
    pop ebp
    pop eax
    iretd
BITS 16
dual_put:                                    ; the table: a copy of protected mode's, then the real mode vectors
    push ds
    push es
    mov ax, 0x2E80
    mov ds, ax
    mov ax, 0x2F00
    mov es, ax
    xor si, si
    xor di, di
    mov cx, 0x100
    cld
    rep movsw
    mov cx, 0x100
    xor ax, ax
    rep stosw
    mov ax, 0x2E00
    mov ds, ax
    mov eax, [6 * 4]
    mov [es:6 * 4], eax
    mov eax, [12 * 4]
    mov [es:12 * 4], eax
    mov eax, [13 * 4]
    mov [es:13 * 4], eax
    mov eax, [0x21 * 4]
    mov [es:0x21 * 4], eax
    mov dword [es:1 * 4], 0x10000000 + dbh16
    mov word [es:1 * 8], dbh32
    pop es
    pop ds
    o32 lidt [cs:dualr]
    ret
%macro TFON 0
    pushf
    pop bx
    or bx, 0x0100
    push bx
    popf
%endmacro

; ---- 01: single step: mov cr0, near, back near; place 0
case_1:
BITS 16
    PR 0xCA000001
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_2
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_1
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_1
stq_1:
    mov cr0, eax
    jmp short L1_1
L1_1:
    mov cx, 0x40
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short L2_1
L2_1:
    mov dx, cs
    mov ds, dx
    nop
stp_1:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 02: single step: mov cr0, near, back near; place 5
case_2:
BITS 16
    PR 0xCA000002
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_3
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_2
    mov eax, cr0
    or al, 1
    jmp short sts_2
align 16
    times 5 nop
sts_2:
    TFON
stq_2:
    mov cr0, eax
    jmp short L1_2
L1_2:
    mov cx, 0x40
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short L2_2
L2_2:
    mov dx, cs
    mov ds, dx
    nop
stp_2:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 03: single step: mov cr0, near, back near; place 11
case_3:
BITS 16
    PR 0xCA000003
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_4
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_3
    mov eax, cr0
    or al, 1
    jmp short sts_3
align 16
    times 11 nop
sts_3:
    TFON
stq_3:
    mov cr0, eax
    jmp short L1_3
L1_3:
    mov cx, 0x40
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short L2_3
L2_3:
    mov dx, cs
    mov ds, dx
    nop
stp_3:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 04: single step: mov cr0, near, back near; place 14
case_4:
BITS 16
    PR 0xCA000004
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_5
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_4
    mov eax, cr0
    or al, 1
    jmp short sts_4
align 16
    times 14 nop
sts_4:
    TFON
stq_4:
    mov cr0, eax
    jmp short L1_4
L1_4:
    mov cx, 0x40
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short L2_4
L2_4:
    mov dx, cs
    mov ds, dx
    nop
stp_4:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 05: single step: mov cr0, nothing behind, back nothing; place 0
case_5:
BITS 16
    PR 0xCA000005
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_6
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_5
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_5
stq_5:
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    nop
stp_5:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 06: single step: mov cr0, nothing behind, back nothing; place 5
case_6:
BITS 16
    PR 0xCA000006
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_7
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_6
    mov eax, cr0
    or al, 1
    jmp short sts_6
align 16
    times 5 nop
sts_6:
    TFON
stq_6:
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    nop
stp_6:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 07: single step: mov cr0, nothing behind, back nothing; place 11
case_7:
BITS 16
    PR 0xCA000007
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_8
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_7
    mov eax, cr0
    or al, 1
    jmp short sts_7
align 16
    times 11 nop
sts_7:
    TFON
stq_7:
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    nop
stp_7:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 08: single step: mov cr0, nothing behind, back nothing; place 14
case_8:
BITS 16
    PR 0xCA000008
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_9
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_8
    mov eax, cr0
    or al, 1
    jmp short sts_8
align 16
    times 14 nop
sts_8:
    TFON
stq_8:
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    nop
stp_8:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 09: single step: mov cr0, far 16, back far; place 0
case_9:
BITS 16
    PR 0xCA000009
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_10
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_9
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_9
stq_9:
    mov cr0, eax
    jmp 0x18:L1_9
L1_9:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_9
L2_9:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
stp_9:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 0a: single step: mov cr0, far 16, back far; place 5
case_10:
BITS 16
    PR 0xCA00000A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_11
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_10
    mov eax, cr0
    or al, 1
    jmp short sts_10
align 16
    times 5 nop
sts_10:
    TFON
stq_10:
    mov cr0, eax
    jmp 0x18:L1_10
L1_10:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_10
L2_10:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
stp_10:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 0b: single step: mov cr0, far 16, back far; place 11
case_11:
BITS 16
    PR 0xCA00000B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_12
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_11
    mov eax, cr0
    or al, 1
    jmp short sts_11
align 16
    times 11 nop
sts_11:
    TFON
stq_11:
    mov cr0, eax
    jmp 0x18:L1_11
L1_11:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_11
L2_11:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
stp_11:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 0c: single step: mov cr0, far 16, back far; place 14
case_12:
BITS 16
    PR 0xCA00000C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_13
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_12
    mov eax, cr0
    or al, 1
    jmp short sts_12
align 16
    times 14 nop
sts_12:
    TFON
stq_12:
    mov cr0, eax
    jmp 0x18:L1_12
L1_12:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_12
L2_12:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
stp_12:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 0d: single step: mov cr0, far 32, far 16, back far; place 0
case_13:
BITS 16
    PR 0xCA00000D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_14
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_13
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_13
stq_13:
    mov cr0, eax
    jmp dword 0x08:L1_13
L1_13:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_13
BITS 16
L3_13:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_13
L2_13:
    nop
    nop
stp_13:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 0e: single step: mov cr0, far 32, far 16, back far; place 5
case_14:
BITS 16
    PR 0xCA00000E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_15
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_14
    mov eax, cr0
    or al, 1
    jmp short sts_14
align 16
    times 5 nop
sts_14:
    TFON
stq_14:
    mov cr0, eax
    jmp dword 0x08:L1_14
L1_14:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_14
BITS 16
L3_14:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_14
L2_14:
    nop
    nop
stp_14:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 0f: single step: mov cr0, far 32, far 16, back far; place 11
case_15:
BITS 16
    PR 0xCA00000F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_16
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_15
    mov eax, cr0
    or al, 1
    jmp short sts_15
align 16
    times 11 nop
sts_15:
    TFON
stq_15:
    mov cr0, eax
    jmp dword 0x08:L1_15
L1_15:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_15
BITS 16
L3_15:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_15
L2_15:
    nop
    nop
stp_15:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 10: single step: mov cr0, far 32, far 16, back far; place 14
case_16:
BITS 16
    PR 0xCA000010
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_17
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_16
    mov eax, cr0
    or al, 1
    jmp short sts_16
align 16
    times 14 nop
sts_16:
    TFON
stq_16:
    mov cr0, eax
    jmp dword 0x08:L1_16
L1_16:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_16
BITS 16
L3_16:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_16
L2_16:
    nop
    nop
stp_16:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 11: single step: lmsw, far 16, back far; place 0
case_17:
BITS 16
    PR 0xCA000011
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_18
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_17
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_17
stq_17:
    lmsw ax
    jmp 0x18:L1_17
L1_17:
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_17
L2_17:
    nop
    nop
stp_17:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 12: single step: lmsw, far 16, back far; place 5
case_18:
BITS 16
    PR 0xCA000012
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_19
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_18
    mov eax, cr0
    or al, 1
    jmp short sts_18
align 16
    times 5 nop
sts_18:
    TFON
stq_18:
    lmsw ax
    jmp 0x18:L1_18
L1_18:
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_18
L2_18:
    nop
    nop
stp_18:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 13: single step: lmsw, far 16, back far; place 11
case_19:
BITS 16
    PR 0xCA000013
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_20
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_19
    mov eax, cr0
    or al, 1
    jmp short sts_19
align 16
    times 11 nop
sts_19:
    TFON
stq_19:
    lmsw ax
    jmp 0x18:L1_19
L1_19:
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_19
L2_19:
    nop
    nop
stp_19:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 14: single step: lmsw, far 16, back far; place 14
case_20:
BITS 16
    PR 0xCA000014
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_21
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_20
    mov eax, cr0
    or al, 1
    jmp short sts_20
align 16
    times 14 nop
sts_20:
    TFON
stq_20:
    lmsw ax
    jmp 0x18:L1_20
L1_20:
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_20
L2_20:
    nop
    nop
stp_20:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 15: single step: lmsw [m], nothing; place 0
case_21:
BITS 16
    PR 0xCA000015
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_22
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_21
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_21
stq_21:
    lmsw [0x510]
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    smsw cx
    nop
    nop
stp_21:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 16: single step: lmsw [m], nothing; place 5
case_22:
BITS 16
    PR 0xCA000016
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_23
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_22
    mov eax, cr0
    or al, 1
    jmp short sts_22
align 16
    times 5 nop
sts_22:
    TFON
stq_22:
    lmsw [0x510]
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    smsw cx
    nop
    nop
stp_22:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 17: single step: lmsw [m], nothing; place 11
case_23:
BITS 16
    PR 0xCA000017
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_24
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_23
    mov eax, cr0
    or al, 1
    jmp short sts_23
align 16
    times 11 nop
sts_23:
    TFON
stq_23:
    lmsw [0x510]
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    smsw cx
    nop
    nop
stp_23:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 18: single step: lmsw [m], nothing; place 14
case_24:
BITS 16
    PR 0xCA000018
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_25
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_24
    mov eax, cr0
    or al, 1
    jmp short sts_24
align 16
    times 14 nop
sts_24:
    TFON
stq_24:
    lmsw [0x510]
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    smsw cx
    nop
    nop
stp_24:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 19: single step: mov ss, mov cr0; place 0
case_25:
BITS 16
    PR 0xCA000019
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_26
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_25
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_25
stq_25:
    mov ss, si
    mov cr0, eax
    nop
    mov cx, 0x20
    mov ss, cx
    mov eax, cr0
    and al, 0xFE
    mov ss, cx
    mov cr0, eax
    nop
    mov ss, si
    nop
stp_25:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 1a: single step: mov ss, mov cr0; place 5
case_26:
BITS 16
    PR 0xCA00001A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_27
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_26
    mov eax, cr0
    or al, 1
    jmp short sts_26
align 16
    times 5 nop
sts_26:
    TFON
stq_26:
    mov ss, si
    mov cr0, eax
    nop
    mov cx, 0x20
    mov ss, cx
    mov eax, cr0
    and al, 0xFE
    mov ss, cx
    mov cr0, eax
    nop
    mov ss, si
    nop
stp_26:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 1b: single step: mov ss, mov cr0; place 11
case_27:
BITS 16
    PR 0xCA00001B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_28
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_27
    mov eax, cr0
    or al, 1
    jmp short sts_27
align 16
    times 11 nop
sts_27:
    TFON
stq_27:
    mov ss, si
    mov cr0, eax
    nop
    mov cx, 0x20
    mov ss, cx
    mov eax, cr0
    and al, 0xFE
    mov ss, cx
    mov cr0, eax
    nop
    mov ss, si
    nop
stp_27:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 1c: single step: mov ss, mov cr0; place 14
case_28:
BITS 16
    PR 0xCA00001C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_29
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_28
    mov eax, cr0
    or al, 1
    jmp short sts_28
align 16
    times 14 nop
sts_28:
    TFON
stq_28:
    mov ss, si
    mov cr0, eax
    nop
    mov cx, 0x20
    mov ss, cx
    mov eax, cr0
    and al, 0xFE
    mov ss, cx
    mov cr0, eax
    nop
    mov ss, si
    nop
stp_28:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 1d: single step: retf, iret; place 0
case_29:
BITS 16
    PR 0xCA00001D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_30
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_29
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_29
stq_29:
    mov cr0, eax
    push word 0x18
    push word L1_29
    retf
L1_29:
    pushf
    push word 0x1000
    push word L2_29
    iret
L2_29:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_29
    iret
L3_29:
    nop
    nop
stp_29:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 1e: single step: retf, iret; place 5
case_30:
BITS 16
    PR 0xCA00001E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_31
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_30
    mov eax, cr0
    or al, 1
    jmp short sts_30
align 16
    times 5 nop
sts_30:
    TFON
stq_30:
    mov cr0, eax
    push word 0x18
    push word L1_30
    retf
L1_30:
    pushf
    push word 0x1000
    push word L2_30
    iret
L2_30:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_30
    iret
L3_30:
    nop
    nop
stp_30:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 1f: single step: retf, iret; place 11
case_31:
BITS 16
    PR 0xCA00001F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_32
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_31
    mov eax, cr0
    or al, 1
    jmp short sts_31
align 16
    times 11 nop
sts_31:
    TFON
stq_31:
    mov cr0, eax
    push word 0x18
    push word L1_31
    retf
L1_31:
    pushf
    push word 0x1000
    push word L2_31
    iret
L2_31:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_31
    iret
L3_31:
    nop
    nop
stp_31:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 20: single step: retf, iret; place 14
case_32:
BITS 16
    PR 0xCA000020
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_33
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_32
    mov eax, cr0
    or al, 1
    jmp short sts_32
align 16
    times 14 nop
sts_32:
    TFON
stq_32:
    mov cr0, eax
    push word 0x18
    push word L1_32
    retf
L1_32:
    pushf
    push word 0x1000
    push word L2_32
    iret
L2_32:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_32
    iret
L3_32:
    nop
    nop
stp_32:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 21: single step: int 21 in protected mode and in real mode; place 0
case_33:
BITS 16
    PR 0xCA000021
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_34
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_33
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_33
stq_33:
    mov cr0, eax
    mov ebp, L1_33
    int 0x21
L1_33:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_33
    int 0x21
L2_33:
    nop
    nop
stp_33:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 22: single step: int 21 in protected mode and in real mode; place 5
case_34:
BITS 16
    PR 0xCA000022
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_35
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_34
    mov eax, cr0
    or al, 1
    jmp short sts_34
align 16
    times 5 nop
sts_34:
    TFON
stq_34:
    mov cr0, eax
    mov ebp, L1_34
    int 0x21
L1_34:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_34
    int 0x21
L2_34:
    nop
    nop
stp_34:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 23: single step: int 21 in protected mode and in real mode; place 11
case_35:
BITS 16
    PR 0xCA000023
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_36
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_35
    mov eax, cr0
    or al, 1
    jmp short sts_35
align 16
    times 11 nop
sts_35:
    TFON
stq_35:
    mov cr0, eax
    mov ebp, L1_35
    int 0x21
L1_35:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_35
    int 0x21
L2_35:
    nop
    nop
stp_35:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 24: single step: int 21 in protected mode and in real mode; place 14
case_36:
BITS 16
    PR 0xCA000024
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_37
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_36
    mov eax, cr0
    or al, 1
    jmp short sts_36
align 16
    times 14 nop
sts_36:
    TFON
stq_36:
    mov cr0, eax
    mov ebp, L1_36
    int 0x21
L1_36:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_36
    int 0x21
L2_36:
    nop
    nop
stp_36:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 25: single step: call far, a far call back; place 0
case_37:
BITS 16
    PR 0xCA000025
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_38
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_37
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_37
stq_37:
    mov cr0, eax
    call 0x18:L1_37
L1_37:
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_37
L2_37:
    pop dx
    pop cx
    nop
stp_37:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 26: single step: call far, a far call back; place 5
case_38:
BITS 16
    PR 0xCA000026
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_39
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_38
    mov eax, cr0
    or al, 1
    jmp short sts_38
align 16
    times 5 nop
sts_38:
    TFON
stq_38:
    mov cr0, eax
    call 0x18:L1_38
L1_38:
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_38
L2_38:
    pop dx
    pop cx
    nop
stp_38:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 27: single step: call far, a far call back; place 11
case_39:
BITS 16
    PR 0xCA000027
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_40
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_39
    mov eax, cr0
    or al, 1
    jmp short sts_39
align 16
    times 11 nop
sts_39:
    TFON
stq_39:
    mov cr0, eax
    call 0x18:L1_39
L1_39:
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_39
L2_39:
    pop dx
    pop cx
    nop
stp_39:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 28: single step: call far, a far call back; place 14
case_40:
BITS 16
    PR 0xCA000028
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_41
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_40
    mov eax, cr0
    or al, 1
    jmp short sts_40
align 16
    times 14 nop
sts_40:
    TFON
stq_40:
    mov cr0, eax
    call 0x18:L1_40
L1_40:
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_40
L2_40:
    pop dx
    pop cx
    nop
stp_40:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 29: single step: popf behind the switch; place 0
case_41:
BITS 16
    PR 0xCA000029
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_42
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_41
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_41
stq_41:
    mov cr0, eax
    pushf
    popf
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    popf
    nop
stp_41:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 2a: single step: popf behind the switch; place 5
case_42:
BITS 16
    PR 0xCA00002A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_43
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_42
    mov eax, cr0
    or al, 1
    jmp short sts_42
align 16
    times 5 nop
sts_42:
    TFON
stq_42:
    mov cr0, eax
    pushf
    popf
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    popf
    nop
stp_42:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 2b: single step: popf behind the switch; place 11
case_43:
BITS 16
    PR 0xCA00002B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_44
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_43
    mov eax, cr0
    or al, 1
    jmp short sts_43
align 16
    times 11 nop
sts_43:
    TFON
stq_43:
    mov cr0, eax
    pushf
    popf
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    popf
    nop
stp_43:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 2c: single step: popf behind the switch; place 14
case_44:
BITS 16
    PR 0xCA00002C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_45
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_44
    mov eax, cr0
    or al, 1
    jmp short sts_44
align 16
    times 14 nop
sts_44:
    TFON
stq_44:
    mov cr0, eax
    pushf
    popf
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    popf
    nop
stp_44:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 2d: single step: PE and PG at once, back at once; place 0
case_45:
BITS 16
    PR 0xCA00002D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_46
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_45
    mov eax, cr0
    or eax, 0x80000001
    TFON
    jmp short stq_45
stq_45:
    mov cr0, eax
    jmp 0x18:L1_45
L1_45:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:L2_45
L2_45:
    nop
    nop
stp_45:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 2e: single step: PE and PG at once, back at once; place 5
case_46:
BITS 16
    PR 0xCA00002E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_47
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_46
    mov eax, cr0
    or eax, 0x80000001
    jmp short sts_46
align 16
    times 5 nop
sts_46:
    TFON
stq_46:
    mov cr0, eax
    jmp 0x18:L1_46
L1_46:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:L2_46
L2_46:
    nop
    nop
stp_46:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 2f: single step: PE and PG at once, back at once; place 11
case_47:
BITS 16
    PR 0xCA00002F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_48
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_47
    mov eax, cr0
    or eax, 0x80000001
    jmp short sts_47
align 16
    times 11 nop
sts_47:
    TFON
stq_47:
    mov cr0, eax
    jmp 0x18:L1_47
L1_47:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:L2_47
L2_47:
    nop
    nop
stp_47:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 30: single step: PE and PG at once, back at once; place 14
case_48:
BITS 16
    PR 0xCA000030
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_49
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_48
    mov eax, cr0
    or eax, 0x80000001
    jmp short sts_48
align 16
    times 14 nop
sts_48:
    TFON
stq_48:
    mov cr0, eax
    jmp 0x18:L1_48
L1_48:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:L2_48
L2_48:
    nop
    nop
stp_48:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 31: single step: rep movs behind the switch; place 0
case_49:
BITS 16
    PR 0xCA000031
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_50
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    mov cx, 3
    mov word [cs:stepstop], stp_49
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_49
stq_49:
    mov cr0, eax
    rep movsw
    mov cx, 3
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    rep movsw
    nop
    nop
stp_49:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 32: single step: rep movs behind the switch; place 5
case_50:
BITS 16
    PR 0xCA000032
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_51
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    mov cx, 3
    mov word [cs:stepstop], stp_50
    mov eax, cr0
    or al, 1
    jmp short sts_50
align 16
    times 5 nop
sts_50:
    TFON
stq_50:
    mov cr0, eax
    rep movsw
    mov cx, 3
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    rep movsw
    nop
    nop
stp_50:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 33: single step: rep movs behind the switch; place 11
case_51:
BITS 16
    PR 0xCA000033
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_52
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    mov cx, 3
    mov word [cs:stepstop], stp_51
    mov eax, cr0
    or al, 1
    jmp short sts_51
align 16
    times 11 nop
sts_51:
    TFON
stq_51:
    mov cr0, eax
    rep movsw
    mov cx, 3
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    rep movsw
    nop
    nop
stp_51:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 34: single step: rep movs behind the switch; place 14
case_52:
BITS 16
    PR 0xCA000034
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_53
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    mov cx, 3
    mov word [cs:stepstop], stp_52
    mov eax, cr0
    or al, 1
    jmp short sts_52
align 16
    times 14 nop
sts_52:
    TFON
stq_52:
    mov cr0, eax
    rep movsw
    mov cx, 3
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    rep movsw
    nop
    nop
stp_52:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 35: single step: cli sti lgdt; place 0
case_53:
BITS 16
    PR 0xCA000035
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_54
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_53
    mov eax, cr0
    or al, 1
    TFON
    jmp short stq_53
stq_53:
    mov cr0, eax
    sti
    cli
    o32 lgdt [cs:gdtr_x]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    cli
    nop
    nop
stp_53:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 36: single step: cli sti lgdt; place 5
case_54:
BITS 16
    PR 0xCA000036
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_55
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_54
    mov eax, cr0
    or al, 1
    jmp short sts_54
align 16
    times 5 nop
sts_54:
    TFON
stq_54:
    mov cr0, eax
    sti
    cli
    o32 lgdt [cs:gdtr_x]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    cli
    nop
    nop
stp_54:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 37: single step: cli sti lgdt; place 11
case_55:
BITS 16
    PR 0xCA000037
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_56
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_55
    mov eax, cr0
    or al, 1
    jmp short sts_55
align 16
    times 11 nop
sts_55:
    TFON
stq_55:
    mov cr0, eax
    sti
    cli
    o32 lgdt [cs:gdtr_x]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    cli
    nop
    nop
stp_55:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16
; ---- 38: single step: cli sti lgdt; place 14
case_56:
BITS 16
    PR 0xCA000038
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_57
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0


    mov word [cs:stepstop], stp_56
    mov eax, cr0
    or al, 1
    jmp short sts_56
align 16
    times 14 nop
sts_56:
    TFON
stq_56:
    mov cr0, eax
    sti
    cli
    o32 lgdt [cs:gdtr_x]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    cli
    nop
    nop
stp_56:
    nop
    PR 0x0E0E0E0E
    PS ds
    PS ss
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    jmp near hr16

case_57:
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
