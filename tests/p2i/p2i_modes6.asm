; p2i_modes6: LGDT, LIDT, LLDT and LTR before, behind and kept, a moved real mode IDT, system instructions refused in real mode. The words demanded
; are a real Intel processor's (i5, /dev/kvm).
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
; ms_s20 (part S, made by pm47/ms/S/): tables and system instructions in both modes, loads of segment registers in real mode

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
    dd 0x1FC8, 0xFC80FFFF, 0x00009B01      ; code16 64K, base 1FC80h, as real mode has it
ms_gdttab_end:
gdtr_x: dw 0x1FFF
        dd GDTX
rmidtr: dw 0x3FF
        dd IVTX
pmidtr: dw 0x1FF
        dd IDTX
align 64
resv:   dw 0                                 ; not 0: a fault's handler goes on there, whatever (E)BP holds
rshow:  dw 0                                 ; not 0: a fault's handler shows ECX first (string instructions)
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
    cmp word [cs:rshow], 0
    je short rh16a
    push eax
    mov eax, ecx
    out DATA_PORT, eax
    pop eax
rh16a:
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
    cmp word [cs:rshow], 0
    je short ph32a
    push eax
    mov eax, ecx
    out DATA_PORT, eax
    pop eax
ph32a:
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
    jne short ph_n14
    mov eax, cr2
    out DATA_PORT, eax
ph_n14:
    cmp ebx, 1
    jne short ph_n1
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
ph_n1:
    and ecx, 0xFFFFFEFF
    cmp ebp, 0xFFFF0000
    jb short ph_rs
    movzx ebp, bp
    jmp short ph_rv
ph_rs:
    cmp word [cs:resv], 0
    je short ph_rv
    movzx ebp, word [cs:resv]
ph_rv:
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
    mov [rshow], ax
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


BITS 16
; a second GDT at 3E000h: 08 code32 4G base 10000, 10 flat, 18 code16 base 10000, 40 = base 41000h, 48 LDT (3F000h), 50 TSS (2C100h), 1000h as in the first
align 8
g2tab:  dd 0x08, 0x0000FFFF, 0x00CF9B01, 0x10, 0x0000FFFF, 0x00CF9300, 0x18, 0x0000FFFF, 0x00009B01, 0x20, 0x0000FFFF, 0x00009300, 0x40, 0x1000FFFF, 0x00009304
        dd 0x48, 0xF000007F, 0x00008203, 0x50, 0xC1000067, 0x00008902, 0x1000, 0x0000FFFF, 0x00009B01
g2end:
g2r:    dw 0x1FFF
        dd 0x3C000
g2hi:   dw 0x1FFF
        dd 0x0503C000
g2srt:  dw 0x1F
        dd 0x3C000
; an LDT at 3F000h: 04 data base 42000h 64K, 0C data base 48000h 4 GB, 14 code16 base 10000h
ldtab:  dd 0x04, 0x2000FFFF, 0x00009304, 0x0C, 0x8000FFFF, 0x008FF304, 0x14, 0x0000FFFF, 0x00009B01
ldend:
i2r:    dw 0x3FF
        dd 0x2F400
i2l0:   dw 0x87
        dd 0x2F400
i2l1:   dw 0x86
        dd 0x2F400
i2l2:   dw 0x83
        dd 0x2F400
i2hi:   dw 0x3FF
        dd 0x0302F400
tabs2:                                       ; the second tables put in place
    push ds
    push es
    xor ax, ax
    mov es, ax
    mov ax, cs
    mov ds, ax
    push word 0x3C00
    pop es
    xor di, di
    xor eax, eax
    mov cx, 0x800
    cld
    rep stosd
    mov si, g2tab
t2a:
    mov di, [si]
    mov eax, [si + 4]
    mov [es:di], eax
    mov eax, [si + 8]
    mov [es:di + 4], eax
    add si, 12
    cmp si, g2end
    jb t2a
    push word 0x3F00
    pop es
    xor di, di
    mov si, ldtab
t2b:
    mov di, [si]
    and di, 0xFFF8
    mov eax, [si + 4]
    mov [es:di], eax
    mov eax, [si + 8]
    mov [es:di + 4], eax
    add si, 12
    cmp si, ldend
    jb t2b
    push word 0x2F40
    pop es
    push word 0x2E00
    pop ds
    xor si, si
    xor di, di
    mov cx, 0x100
    rep movsd
    pop es
    pop ds
    ret
vec20b:                                      ; the second table's vector 20h
    push eax
    mov eax, 0x20B20B20
    out DATA_PORT, eax
    pop eax
    iret
%macro SHOWT 0
    o32 sgdt [cs:st_g]
    o32 sidt [cs:st_i]
    mov eax, [cs:st_g]
    out DATA_PORT, eax
    movzx eax, word [cs:st_g + 4]
    out DATA_PORT, eax
    mov eax, [cs:st_i]
    out DATA_PORT, eax
    movzx eax, word [cs:st_i + 4]
    out DATA_PORT, eax
%endmacro
align 8
st_g:   dd 0, 0
st_i:   dd 0, 0

; ---- 01: real mode: LGDT 16 bits of base 3C000h, SGDT 16 bits
case_1:
BITS 16
    PR 0xCA000001
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_2
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    lgdt [cs:g2r]
    sgdt [0]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lgdt [cs:gdtr_x]
    jmp near hr16
; ---- 02: real mode: LGDT 16 bits of base 3C000h, SGDT 32 bits
case_2:
BITS 16
    PR 0xCA000002
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_3
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    lgdt [cs:g2r]
    o32 sgdt [0]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lgdt [cs:gdtr_x]
    jmp near hr16
; ---- 03: real mode: LGDT 16 bits of base 0503C000h, SGDT 16 bits
case_3:
BITS 16
    PR 0xCA000003
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_4
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    lgdt [cs:g2hi]
    sgdt [0]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lgdt [cs:gdtr_x]
    jmp near hr16
; ---- 04: real mode: LGDT 16 bits of base 0503C000h, SGDT 32 bits
case_4:
BITS 16
    PR 0xCA000004
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_5
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    lgdt [cs:g2hi]
    o32 sgdt [0]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lgdt [cs:gdtr_x]
    jmp near hr16
; ---- 05: real mode: LIDT 16 bits of base 2F400h, SIDT 16 bits
case_5:
BITS 16
    PR 0xCA000005
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_6
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    lidt [cs:i2r]
    sidt [2]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lidt [cs:rmidtr]
    jmp near hr16
; ---- 06: real mode: LIDT 16 bits of base 2F400h, SIDT 32 bits
case_6:
BITS 16
    PR 0xCA000006
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_7
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    lidt [cs:i2r]
    o32 sidt [2]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lidt [cs:rmidtr]
    jmp near hr16
; ---- 07: real mode: LIDT 16 bits of base 0302F400h, SIDT 16 bits
case_7:
BITS 16
    PR 0xCA000007
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_8
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    lidt [cs:i2hi]
    sidt [2]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lidt [cs:rmidtr]
    jmp near hr16
; ---- 08: real mode: LIDT 16 bits of base 0302F400h, SIDT 32 bits
case_8:
BITS 16
    PR 0xCA000008
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_9
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    lidt [cs:i2hi]
    o32 sidt [2]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lidt [cs:rmidtr]
    jmp near hr16
; ---- 09: real mode: LGDT 32 bits of base 3C000h, SGDT 16 bits
case_9:
BITS 16
    PR 0xCA000009
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_10
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    o32 lgdt [cs:g2r]
    sgdt [0]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lgdt [cs:gdtr_x]
    jmp near hr16
; ---- 0a: real mode: LGDT 32 bits of base 3C000h, SGDT 32 bits
case_10:
BITS 16
    PR 0xCA00000A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_11
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    o32 lgdt [cs:g2r]
    o32 sgdt [0]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lgdt [cs:gdtr_x]
    jmp near hr16
; ---- 0b: real mode: LGDT 32 bits of base 0503C000h, SGDT 16 bits
case_11:
BITS 16
    PR 0xCA00000B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_12
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    o32 lgdt [cs:g2hi]
    sgdt [0]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lgdt [cs:gdtr_x]
    jmp near hr16
; ---- 0c: real mode: LGDT 32 bits of base 0503C000h, SGDT 32 bits
case_12:
BITS 16
    PR 0xCA00000C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_13
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    o32 lgdt [cs:g2hi]
    o32 sgdt [0]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lgdt [cs:gdtr_x]
    jmp near hr16
; ---- 0d: real mode: LIDT 32 bits of base 2F400h, SIDT 16 bits
case_13:
BITS 16
    PR 0xCA00000D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_14
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    o32 lidt [cs:i2r]
    sidt [2]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lidt [cs:rmidtr]
    jmp near hr16
; ---- 0e: real mode: LIDT 32 bits of base 2F400h, SIDT 32 bits
case_14:
BITS 16
    PR 0xCA00000E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_15
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    o32 lidt [cs:i2r]
    o32 sidt [2]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lidt [cs:rmidtr]
    jmp near hr16
; ---- 0f: real mode: LIDT 32 bits of base 0302F400h, SIDT 16 bits
case_15:
BITS 16
    PR 0xCA00000F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_16
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    o32 lidt [cs:i2hi]
    sidt [2]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lidt [cs:rmidtr]
    jmp near hr16
; ---- 10: real mode: LIDT 32 bits of base 0302F400h, SIDT 32 bits
case_16:
BITS 16
    PR 0xCA000010
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_17
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    o32 lidt [cs:i2hi]
    o32 sidt [2]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    o32 lidt [cs:rmidtr]
    jmp near hr16
; ---- 11: protected mode: LGDT 16 bits of g2r, SGDT 16 and 32 bits
case_17:
BITS 16
    PR 0xCA000011
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_18
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_17
a_17:
    lgdt [cs:g2r]
    sgdt [0]
    o32 sgdt [8]
    o32 lgdt [cs:gdtr_x]
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_17
b_17:
    o32 lidt [cs:rmidtr]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    jmp near hr16
; ---- 12: protected mode: LGDT 16 bits of g2hi, SGDT 16 and 32 bits
case_18:
BITS 16
    PR 0xCA000012
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_19
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_18
a_18:
    lgdt [cs:g2hi]
    sgdt [0]
    o32 sgdt [8]
    o32 lgdt [cs:gdtr_x]
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_18
b_18:
    o32 lidt [cs:rmidtr]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    jmp near hr16
; ---- 13: protected mode: LIDT 16 bits of pmidtr, SIDT 16 and 32 bits
case_19:
BITS 16
    PR 0xCA000013
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_20
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_19
a_19:
    lidt [cs:pmidtr]
    sidt [0]
    o32 sidt [8]
    o32 lgdt [cs:gdtr_x]
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_19
b_19:
    o32 lidt [cs:rmidtr]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    jmp near hr16
; ---- 14: protected mode: LIDT 16 bits of i2hi, SIDT 16 and 32 bits
case_20:
BITS 16
    PR 0xCA000014
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_21
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_20
a_20:
    lidt [cs:i2hi]
    sidt [0]
    o32 sidt [8]
    o32 lgdt [cs:gdtr_x]
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_20
b_20:
    o32 lidt [cs:rmidtr]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    jmp near hr16
; ---- 15: protected mode: LGDT 32 bits of g2r, SGDT 16 and 32 bits
case_21:
BITS 16
    PR 0xCA000015
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_22
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_21
a_21:
    o32 lgdt [cs:g2r]
    sgdt [0]
    o32 sgdt [8]
    o32 lgdt [cs:gdtr_x]
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_21
b_21:
    o32 lidt [cs:rmidtr]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    jmp near hr16
; ---- 16: protected mode: LGDT 32 bits of g2hi, SGDT 16 and 32 bits
case_22:
BITS 16
    PR 0xCA000016
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_23
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_22
a_22:
    o32 lgdt [cs:g2hi]
    sgdt [0]
    o32 sgdt [8]
    o32 lgdt [cs:gdtr_x]
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_22
b_22:
    o32 lidt [cs:rmidtr]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    jmp near hr16
; ---- 17: protected mode: LIDT 32 bits of pmidtr, SIDT 16 and 32 bits
case_23:
BITS 16
    PR 0xCA000017
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_24
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_23
a_23:
    o32 lidt [cs:pmidtr]
    sidt [0]
    o32 sidt [8]
    o32 lgdt [cs:gdtr_x]
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_23
b_23:
    o32 lidt [cs:rmidtr]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    jmp near hr16
; ---- 18: protected mode: LIDT 32 bits of i2hi, SIDT 16 and 32 bits
case_24:
BITS 16
    PR 0xCA000018
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_25
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2D40
    mov ds, ax
    mov eax, 0xEEEEEEEE
    mov [0], eax
    mov [4], eax
    mov [8], eax
    mov [12], eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_24
a_24:
    o32 lidt [cs:i2hi]
    sidt [0]
    o32 sidt [8]
    o32 lgdt [cs:gdtr_x]
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_24
b_24:
    o32 lidt [cs:rmidtr]
    PR [0]
    PR [4]
    PR [8]
    PR [12]
    jmp near hr16
; ---- 19: LGDT 16 bits in front of PE
case_25:
BITS 16
    PR 0xCA000019
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_26
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    lgdt [cs:g2r]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_25
a_25:
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    PR [0x44]
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_25
b_25:
    o32 lidt [cs:rmidtr]
    PR [0x48]
    mov ax, 0x4000
    mov ds, ax
    PR [0x40]
    jmp near hr16
; ---- 1a: LGDT 16 bits between PE and the far jump
case_26:
BITS 16
    PR 0xCA00001A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_27
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    lgdt [cs:g2r]
    jmp 0x18:a_26
a_26:
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    PR [0x44]
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_26
b_26:
    o32 lidt [cs:rmidtr]
    PR [0x48]
    mov ax, 0x4000
    mov ds, ax
    PR [0x40]
    jmp near hr16
; ---- 1b: LGDT 16 bits behind the far jump
case_27:
BITS 16
    PR 0xCA00001B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_28
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_27
a_27:
    lgdt [cs:g2r]
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    PR [0x44]
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_27
b_27:
    o32 lidt [cs:rmidtr]
    PR [0x48]
    mov ax, 0x4000
    mov ds, ax
    PR [0x40]
    jmp near hr16
; ---- 1c: LGDT 16 bits behind a load of DS
case_28:
BITS 16
    PR 0xCA00001C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_29
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_28
a_28:
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    lgdt [cs:g2r]
    PR [0x44]
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_28
b_28:
    o32 lidt [cs:rmidtr]
    PR [0x48]
    mov ax, 0x4000
    mov ds, ax
    PR [0x40]
    jmp near hr16
; ---- 1d: LIDT 16 bits in front of PE; back behind the far jump, INT 21 in both modes
case_29:
BITS 16
    PR 0xCA00001D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_30
    xor ax, ax
    mov ds, ax
    lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_29
a_29:
    mov ebp, c_29
    int 0x21
c_29:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_29
b_29:
    lidt [cs:rmidtr]
    mov ebp, d_29
    int 0x21
d_29:
    SHOWT
    jmp near hr16
; ---- 1e: LIDT 16 bits between PE and the far jump, INT 21 in both modes
case_30:
BITS 16
    PR 0xCA00001E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_31
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    lidt [cs:pmidtr]
    jmp 0x18:a_30
a_30:
    mov ebp, c_30
    int 0x21
c_30:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_30
b_30:
    lidt [cs:rmidtr]
    mov ebp, d_30
    int 0x21
d_30:
    SHOWT
    jmp near hr16
; ---- 1f: LIDT 16 bits behind the far jump; back in front of the far jump, INT 21 in both modes
case_31:
BITS 16
    PR 0xCA00001F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_32
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_31
a_31:
    lidt [cs:pmidtr]
    mov ebp, c_31
    int 0x21
c_31:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    lidt [cs:rmidtr]
    jmp 0x1000:b_31
b_31:
    mov ebp, d_31
    int 0x21
d_31:
    SHOWT
    jmp near hr16
; ---- 20: LIDT 16 bits back in protected mode, INT 21 in both modes
case_32:
BITS 16
    PR 0xCA000020
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_33
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_32
a_32:
    lidt [cs:pmidtr]
    mov ebp, c_32
    int 0x21
c_32:
    lidt [cs:rmidtr]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_32
b_32:
    mov ebp, d_32
    int 0x21
d_32:
    SHOWT
    jmp near hr16
; ---- 21: LGDT 32 bits in front of PE
case_33:
BITS 16
    PR 0xCA000021
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_34
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    o32 lgdt [cs:g2r]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_33
a_33:
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    PR [0x44]
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_33
b_33:
    o32 lidt [cs:rmidtr]
    PR [0x48]
    mov ax, 0x4000
    mov ds, ax
    PR [0x40]
    jmp near hr16
; ---- 22: LGDT 32 bits between PE and the far jump
case_34:
BITS 16
    PR 0xCA000022
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_35
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    o32 lgdt [cs:g2r]
    jmp 0x18:a_34
a_34:
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    PR [0x44]
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_34
b_34:
    o32 lidt [cs:rmidtr]
    PR [0x48]
    mov ax, 0x4000
    mov ds, ax
    PR [0x40]
    jmp near hr16
; ---- 23: LGDT 32 bits behind the far jump
case_35:
BITS 16
    PR 0xCA000023
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_36
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_35
a_35:
    o32 lgdt [cs:g2r]
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    PR [0x44]
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_35
b_35:
    o32 lidt [cs:rmidtr]
    PR [0x48]
    mov ax, 0x4000
    mov ds, ax
    PR [0x40]
    jmp near hr16
; ---- 24: LGDT 32 bits behind a load of DS
case_36:
BITS 16
    PR 0xCA000024
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_37
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_36
a_36:
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    o32 lgdt [cs:g2r]
    PR [0x44]
    mov ax, 0x40
    mov ds, ax
    PR [0x40]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_36
b_36:
    o32 lidt [cs:rmidtr]
    PR [0x48]
    mov ax, 0x4000
    mov ds, ax
    PR [0x40]
    jmp near hr16
; ---- 25: LIDT 32 bits in front of PE; back behind the far jump, INT 21 in both modes
case_37:
BITS 16
    PR 0xCA000025
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_38
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_37
a_37:
    mov ebp, c_37
    int 0x21
c_37:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_37
b_37:
    o32 lidt [cs:rmidtr]
    mov ebp, d_37
    int 0x21
d_37:
    SHOWT
    jmp near hr16
; ---- 26: LIDT 32 bits between PE and the far jump, INT 21 in both modes
case_38:
BITS 16
    PR 0xCA000026
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_39
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    o32 lidt [cs:pmidtr]
    jmp 0x18:a_38
a_38:
    mov ebp, c_38
    int 0x21
c_38:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_38
b_38:
    o32 lidt [cs:rmidtr]
    mov ebp, d_38
    int 0x21
d_38:
    SHOWT
    jmp near hr16
; ---- 27: LIDT 32 bits behind the far jump; back in front of the far jump, INT 21 in both modes
case_39:
BITS 16
    PR 0xCA000027
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_40
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_39
a_39:
    o32 lidt [cs:pmidtr]
    mov ebp, c_39
    int 0x21
c_39:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    o32 lidt [cs:rmidtr]
    jmp 0x1000:b_39
b_39:
    mov ebp, d_39
    int 0x21
d_39:
    SHOWT
    jmp near hr16
; ---- 28: LIDT 32 bits back in protected mode, INT 21 in both modes
case_40:
BITS 16
    PR 0xCA000028
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_41
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_40
a_40:
    o32 lidt [cs:pmidtr]
    mov ebp, c_40
    int 0x21
c_40:
    o32 lidt [cs:rmidtr]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_40
b_40:
    mov ebp, d_40
    int 0x21
d_40:
    SHOWT
    jmp near hr16
; ---- 29: GDT limit 1Fh: far jump to 18h, load of 20h refused, 18h as data
case_41:
BITS 16
    PR 0xCA000029
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_42
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    o32 lgdt [cs:g2srt]
    jmp 0x18:a_41
a_41:
    mov ebp, b_41
    mov ax, 0x20
    mov ds, ax
b_41:
    mov ebp, c_41
    mov ax, 0x18
    mov ds, ax
    PR [0x10]
c_41:
    o32 lgdt [cs:gdtr_x]
    jmp near hr16
; ---- 2a: LLDT, a selector of it; real mode; again protected mode: the LDT is still there; far jumps
case_42:
BITS 16
    PR 0xCA00002A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_43
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    o32 lgdt [cs:g2r]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_42
a_42:
    mov ax, 0x48
    lldt ax
    mov ax, 0x04
    mov ds, ax
    PR [0x40]
    mov ax, 0x0F
    mov es, ax
    mov ax, 0x0C
    mov fs, ax
    PR [fs:0x40]
    sldt ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_42
b_42:
    PR [0x44]
    PR [fs:0x44]
    mov ax, 0x4100
    mov ds, ax
    PR [0x48]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:c_42
c_42:
    PR [0x48]
    sldt ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x04
    mov gs, ax
    PR [gs:0x48]
    lar cx, ax
    movzx eax, cx
    out DATA_PORT, eax
    lsl ecx, ax
    mov eax, ecx
    out DATA_PORT, eax
    jmp 0x14:d_42
d_42:
    PS cs
    jmp 0x18:f_42
f_42:
    xor ax, ax
    lldt ax
    mov ax, 0x04
    mov ebp, e_42
    mov ds, ax
e_42:
    jmp near hr16
; ---- 2b: LTR, busy bit; real mode; STR again; LTR of the busy one refused; far jumps
case_43:
BITS 16
    PR 0xCA00002B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_44
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    o32 lgdt [cs:g2r]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_43
a_43:
    str ax
    mov ax, 0x50
    ltr ax
    str ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:b_43
b_43:
    o32 lidt [cs:rmidtr]
    push ds
    mov ax, 0x3C00
    mov ds, ax
    PR [0x54]
    pop ds
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:c_43
c_43:
    str ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, d_43
    mov ax, 0x50
    ltr ax
d_43:
    mov ebp, e_43
    mov ax, 0x48
    ltr ax
e_43:
    jmp near hr16
; ---- 2c: LLDT, a selector of it; real mode; again protected mode: the LDT is still there; no far jump
case_44:
BITS 16
    PR 0xCA00002C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_45
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    o32 lgdt [cs:g2r]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short $ + 2
    mov ax, 0x48
    lldt ax
    mov ax, 0x04
    mov ds, ax
    PR [0x40]
    mov ax, 0x0F
    mov es, ax
    mov ax, 0x0C
    mov fs, ax
    PR [fs:0x40]
    sldt ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short $ + 2
    PR [0x44]
    PR [fs:0x44]
    mov ax, 0x4100
    mov ds, ax
    PR [0x48]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short $ + 2
    PR [0x48]
    sldt ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x04
    mov gs, ax
    PR [gs:0x48]
    lar cx, ax
    movzx eax, cx
    out DATA_PORT, eax
    lsl ecx, ax
    mov eax, ecx
    out DATA_PORT, eax
    jmp 0x18:f_44
f_44:
    xor ax, ax
    lldt ax
    mov ax, 0x04
    mov ebp, e_44
    mov ds, ax
e_44:
    jmp near hr16
; ---- 2d: LTR, busy bit; real mode; STR again; LTR of the busy one refused; no far jump
case_45:
BITS 16
    PR 0xCA00002D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_46
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:pmidtr]
    o32 lgdt [cs:g2r]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short $ + 2
    str ax
    mov ax, 0x50
    ltr ax
    str ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short $ + 2
    o32 lidt [cs:rmidtr]
    push ds
    mov ax, 0x3C00
    mov ds, ax
    PR [0x54]
    pop ds
    o32 lidt [cs:pmidtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short $ + 2
    str ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, d_45
    mov ax, 0x50
    ltr ax
d_45:
    mov ebp, e_45
    mov ax, 0x48
    ltr ax
e_45:
    jmp near hr16
; ---- 2e: real mode: sldt ax, and with LOCK
case_46:
BITS 16
    PR 0xCA00002E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_47
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_46
    sldt ax
    PR 0x600D0001
a_46:
    mov eax, 0x18
    mov ebp, b_46
    db 0xF0
    sldt ax
    PR 0x600D0002
b_46:
    jmp near hr16
; ---- 2f: real mode: sldt [0x510], and with LOCK
case_47:
BITS 16
    PR 0xCA00002F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_48
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_47
    sldt [0x510]
    PR 0x600D0001
a_47:
    mov eax, 0x18
    mov ebp, b_47
    db 0xF0
    sldt [0x510]
    PR 0x600D0002
b_47:
    jmp near hr16
; ---- 30: real mode: str ax, and with LOCK
case_48:
BITS 16
    PR 0xCA000030
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_49
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_48
    str ax
    PR 0x600D0001
a_48:
    mov eax, 0x18
    mov ebp, b_48
    db 0xF0
    str ax
    PR 0x600D0002
b_48:
    jmp near hr16
; ---- 31: real mode: lldt ax, and with LOCK
case_49:
BITS 16
    PR 0xCA000031
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_50
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_49
    lldt ax
    PR 0x600D0001
a_49:
    mov eax, 0x18
    mov ebp, b_49
    db 0xF0
    lldt ax
    PR 0x600D0002
b_49:
    jmp near hr16
; ---- 32: real mode: ltr ax, and with LOCK
case_50:
BITS 16
    PR 0xCA000032
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_51
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_50
    ltr ax
    PR 0x600D0001
a_50:
    mov eax, 0x18
    mov ebp, b_50
    db 0xF0
    ltr ax
    PR 0x600D0002
b_50:
    jmp near hr16
; ---- 33: real mode: verr ax, and with LOCK
case_51:
BITS 16
    PR 0xCA000033
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_52
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_51
    verr ax
    PR 0x600D0001
a_51:
    mov eax, 0x18
    mov ebp, b_51
    db 0xF0
    verr ax
    PR 0x600D0002
b_51:
    jmp near hr16
; ---- 34: real mode: verw ax, and with LOCK
case_52:
BITS 16
    PR 0xCA000034
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_53
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_52
    verw ax
    PR 0x600D0001
a_52:
    mov eax, 0x18
    mov ebp, b_52
    db 0xF0
    verw ax
    PR 0x600D0002
b_52:
    jmp near hr16
; ---- 35: real mode: lar cx, ax, and with LOCK
case_53:
BITS 16
    PR 0xCA000035
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_54
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_53
    lar cx, ax
    PR 0x600D0001
a_53:
    mov eax, 0x18
    mov ebp, b_53
    db 0xF0
    lar cx, ax
    PR 0x600D0002
b_53:
    jmp near hr16
; ---- 36: real mode: lsl ecx, ax, and with LOCK
case_54:
BITS 16
    PR 0xCA000036
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_55
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_54
    lsl ecx, ax
    PR 0x600D0001
a_54:
    mov eax, 0x18
    mov ebp, b_54
    db 0xF0
    lsl ecx, ax
    PR 0x600D0002
b_54:
    jmp near hr16
; ---- 37: real mode: arpl ax, cx, and with LOCK
case_55:
BITS 16
    PR 0xCA000037
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_56
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_55
    db 0x63, 0xC8
    PR 0x600D0001
a_55:
    mov eax, 0x18
    mov ebp, b_55
    db 0xF0
    db 0x63, 0xC8
    PR 0x600D0002
b_55:
    jmp near hr16
; ---- 38: real mode: arpl [0x510], ax, and with LOCK
case_56:
BITS 16
    PR 0xCA000038
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_57
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_56
    db 0x63, 0x06, 0x10, 0x05
    PR 0x600D0001
a_56:
    mov eax, 0x18
    mov ebp, b_56
    db 0xF0
    db 0x63, 0x06, 0x10, 0x05
    PR 0x600D0002
b_56:
    jmp near hr16
; ---- 39: real mode: mov cs, ax, and with LOCK
case_57:
BITS 16
    PR 0xCA000039
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_58
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_57
    db 0x8E, 0xC8
    PR 0x600D0001
a_57:
    mov eax, 0x18
    mov ebp, b_57
    db 0xF0
    db 0x8E, 0xC8
    PR 0x600D0002
b_57:
    jmp near hr16
; ---- 3a: real mode: mov cr1, eax, and with LOCK
case_58:
BITS 16
    PR 0xCA00003A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_59
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_58
    db 0x0F, 0x22, 0xC8
    PR 0x600D0001
a_58:
    mov eax, 0x18
    mov ebp, b_58
    db 0xF0
    db 0x0F, 0x22, 0xC8
    PR 0x600D0002
b_58:
    jmp near hr16
; ---- 3b: real mode: mov cr5, eax, and with LOCK
case_59:
BITS 16
    PR 0xCA00003B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_60
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_59
    db 0x0F, 0x22, 0xE8
    PR 0x600D0001
a_59:
    mov eax, 0x18
    mov ebp, b_59
    db 0xF0
    db 0x0F, 0x22, 0xE8
    PR 0x600D0002
b_59:
    jmp near hr16
; ---- 3c: real mode: lds ax, cx, and with LOCK
case_60:
BITS 16
    PR 0xCA00003C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_61
    xor ax, ax
    mov ds, ax
    mov eax, 0x18
    mov ebp, a_60
    db 0xC5, 0xC1
    PR 0x600D0001
a_60:
    mov eax, 0x18
    mov ebp, b_60
    db 0xF0
    db 0xC5, 0xC1
    PR 0x600D0002
b_60:
    jmp near hr16
; ---- 3d: real mode: CLTS, SMSW, INVD, WBINVD, INVLPG, MOV CR2, CR3, DR, HLT not
case_61:
BITS 16
    PR 0xCA00003D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_62
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 8
    mov cr0, eax
    clts
    smsw ax
    movzx eax, ax
    out DATA_PORT, eax
    wbinvd
    invlpg [0x1000]
    mov eax, 0x12345678
    mov cr2, eax
    mov ecx, cr2
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, 0x00012345
    mov dr1, eax
    mov ecx, dr1
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, cr3
    mov cr3, eax
    out DATA_PORT, eax
    jmp near hr16
; ---- 3e: real mode: POPF, POPFD, IRET of 7002; seen in protected mode
case_62:
BITS 16
    PR 0xCA00003E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_63
    xor ax, ax
    mov ds, ax
    push word 0x7002
    popf
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 2
    popf
    push dword 0x7002
    popfd
    pushfd
    pop eax
    out DATA_PORT, eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    pushfd
    pop eax
    out DATA_PORT, eax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push word 0x7002
    push word 0x1000
    push word a_62
    iret
a_62:
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 2
    popf
    jmp near hr16
; ---- 3f: real mode: POPF, POPFD, IRET of 3002; seen in protected mode
case_63:
BITS 16
    PR 0xCA00003F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_64
    xor ax, ax
    mov ds, ax
    push word 0x3002
    popf
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 2
    popf
    push dword 0x3002
    popfd
    pushfd
    pop eax
    out DATA_PORT, eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    pushfd
    pop eax
    out DATA_PORT, eax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push word 0x3002
    push word 0x1000
    push word a_63
    iret
a_63:
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 2
    popf
    jmp near hr16
; ---- 40: real mode: POPF, POPFD, IRET of 4002; seen in protected mode
case_64:
BITS 16
    PR 0xCA000040
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_65
    xor ax, ax
    mov ds, ax
    push word 0x4002
    popf
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 2
    popf
    push dword 0x4002
    popfd
    pushfd
    pop eax
    out DATA_PORT, eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    pushfd
    pop eax
    out DATA_PORT, eax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push word 0x4002
    push word 0x1000
    push word a_64
    iret
a_64:
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 2
    popf
    jmp near hr16
; ---- 41: real mode: POPF, POPFD, IRET of 0002; seen in protected mode
case_65:
BITS 16
    PR 0xCA000041
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_66
    xor ax, ax
    mov ds, ax
    push word 0x2
    popf
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 2
    popf
    push dword 0x2
    popfd
    pushfd
    pop eax
    out DATA_PORT, eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    pushfd
    pop eax
    out DATA_PORT, eax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push word 0x2
    push word 0x1000
    push word a_65
    iret
a_65:
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 2
    popf
    jmp near hr16
; ---- 42: real mode: POPF, POPFD, IRET of 5046; seen in protected mode
case_66:
BITS 16
    PR 0xCA000042
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_67
    xor ax, ax
    mov ds, ax
    push word 0x5046
    popf
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 2
    popf
    push dword 0x5046
    popfd
    pushfd
    pop eax
    out DATA_PORT, eax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    pushfd
    pop eax
    out DATA_PORT, eax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push word 0x5046
    push word 0x1000
    push word a_66
    iret
a_66:
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 2
    popf
    jmp near hr16
; ---- 43: real mode: the interrupt table moved to 2F400h (LIDT 16), INT 20h, INT 21h, #UD
case_67:
BITS 16
    PR 0xCA000043
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_68
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2F40
    mov ds, ax
    mov dword [0x20 * 4], 0x10000000 + vec20b
    lidt [cs:i2r]
    int 0x20
    mov ebp, a_67
    int 0x21
a_67:
    mov ebp, b_67
    db 0x0F, 0x0B
b_67:
    o32 lidt [cs:rmidtr]
    mov ebp, c_67
    int 0x20
c_67:
    jmp near hr16
; ---- 44: real mode: the interrupt table moved to 2F400h (LIDT 32), INT 20h, INT 21h, #UD
case_68:
BITS 16
    PR 0xCA000044
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_69
    xor ax, ax
    mov ds, ax
    call tabs2
    mov ax, 0x2F40
    mov ds, ax
    mov dword [0x20 * 4], 0x10000000 + vec20b
    o32 lidt [cs:i2r]
    int 0x20
    mov ebp, a_68
    int 0x21
a_68:
    mov ebp, b_68
    db 0x0F, 0x0B
b_68:
    o32 lidt [cs:rmidtr]
    mov ebp, c_68
    int 0x20
c_68:
    jmp near hr16
; ---- 45: real mode: interrupt table with the limit 87h, INT 21h (vector 21h just inside)
case_69:
BITS 16
    PR 0xCA000045
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_70
    xor ax, ax
    mov ds, ax
    call tabs2
    o32 lidt [cs:i2l0]
    mov ebp, a_69
    int 0x21
a_69:
    o32 lidt [cs:rmidtr]
    jmp near hr16
; ---- 46: real mode: mov ds, ax with the limit 4 GB kept
case_70:
BITS 16
    PR 0xCA000046
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_71
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x50
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ax, 0x4200
    mov ds, ax
    PS ds
    RD_ ds, 16, 4, 0x40
    RD_ ds, 32, 4, 0xE000
    RD_ ds, 16, 2, 0xFFE
    RD_ ds, 16, 2, 0xFFF
    RD_ ds, 32, 4, 0xF000
    RD_ ds, 16, 2, 0xFFFF
    jmp near hr16
; ---- 47: real mode: mov es, [m] with the limit 4 GB kept
case_71:
BITS 16
    PR 0xCA000047
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_72
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x50
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov word [cs:st_g], 0x4200
    mov es, [cs:st_g]
    PS es
    RD_ es, 16, 4, 0x40
    RD_ es, 32, 4, 0xE000
    RD_ es, 16, 2, 0xFFE
    RD_ es, 16, 2, 0xFFF
    RD_ es, 32, 4, 0xF000
    RD_ es, 16, 2, 0xFFFF
    jmp near hr16
; ---- 48: real mode: pop ds with the limit 4 GB kept
case_72:
BITS 16
    PR 0xCA000048
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_73
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x50
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push word 0x4200
    pop ds
    PS ds
    RD_ ds, 16, 4, 0x40
    RD_ ds, 32, 4, 0xE000
    RD_ ds, 16, 2, 0xFFE
    RD_ ds, 16, 2, 0xFFF
    RD_ ds, 32, 4, 0xF000
    RD_ ds, 16, 2, 0xFFFF
    jmp near hr16
; ---- 49: real mode: o32 pop es with the limit 4 GB kept
case_73:
BITS 16
    PR 0xCA000049
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_74
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x50
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push dword 0x4200
    o32 pop es
    PS es
    RD_ es, 16, 4, 0x40
    RD_ es, 32, 4, 0xE000
    RD_ es, 16, 2, 0xFFE
    RD_ es, 16, 2, 0xFFF
    RD_ es, 32, 4, 0xF000
    RD_ es, 16, 2, 0xFFFF
    jmp near hr16
; ---- 4a: real mode: pop fs with the limit 4 GB kept
case_74:
BITS 16
    PR 0xCA00004A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_75
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x50
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push word 0x4200
    pop fs
    PS fs
    RD_ fs, 16, 4, 0x40
    RD_ fs, 32, 4, 0xE000
    RD_ fs, 16, 2, 0xFFE
    RD_ fs, 16, 2, 0xFFF
    RD_ fs, 32, 4, 0xF000
    RD_ fs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 4b: real mode: o32 pop gs with the limit 4 GB kept
case_75:
BITS 16
    PR 0xCA00004B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_76
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x50
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push dword 0x77774200
    o32 pop gs
    PS gs
    RD_ gs, 16, 4, 0x40
    RD_ gs, 32, 4, 0xE000
    RD_ gs, 16, 2, 0xFFE
    RD_ gs, 16, 2, 0xFFF
    RD_ gs, 32, 4, 0xF000
    RD_ gs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 4c: real mode: lds bx with the limit 4 GB kept
case_76:
BITS 16
    PR 0xCA00004C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_77
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x50
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x42000030
    lds bx, [cs:st_g]
    PS ds
    RD_ ds, 16, 4, 0x40
    RD_ ds, 32, 4, 0xE000
    RD_ ds, 16, 2, 0xFFE
    RD_ ds, 16, 2, 0xFFF
    RD_ ds, 32, 4, 0xF000
    RD_ ds, 16, 2, 0xFFFF
    jmp near hr16
; ---- 4d: real mode: les ebx with the limit 4 GB kept
case_77:
BITS 16
    PR 0xCA00004D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_78
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x50
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x30
    mov word [cs:st_g + 4], 0x4200
    les ebx, [cs:st_g]
    PS es
    RD_ es, 16, 4, 0x40
    RD_ es, 32, 4, 0xE000
    RD_ es, 16, 2, 0xFFE
    RD_ es, 16, 2, 0xFFF
    RD_ es, 32, 4, 0xF000
    RD_ es, 16, 2, 0xFFFF
    jmp near hr16
; ---- 4e: real mode: lfs bx with the limit 4 GB kept
case_78:
BITS 16
    PR 0xCA00004E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_79
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x50
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x42000030
    lfs bx, [cs:st_g]
    PS fs
    RD_ fs, 16, 4, 0x40
    RD_ fs, 32, 4, 0xE000
    RD_ fs, 16, 2, 0xFFE
    RD_ fs, 16, 2, 0xFFF
    RD_ fs, 32, 4, 0xF000
    RD_ fs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 4f: real mode: lgs ebx with the limit 4 GB kept
case_79:
BITS 16
    PR 0xCA00004F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_80
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x50
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x30
    mov word [cs:st_g + 4], 0x4200
    lgs ebx, [cs:st_g]
    PS gs
    RD_ gs, 16, 4, 0x40
    RD_ gs, 32, 4, 0xE000
    RD_ gs, 16, 2, 0xFFE
    RD_ gs, 16, 2, 0xFFF
    RD_ gs, 32, 4, 0xF000
    RD_ gs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 50: real mode: mov ds, ax with the limit 4 KB kept
case_80:
BITS 16
    PR 0xCA000050
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_81
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x60
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ax, 0x4200
    mov ds, ax
    PS ds
    RD_ ds, 16, 4, 0x40
    RD_ ds, 32, 4, 0xE000
    RD_ ds, 16, 2, 0xFFE
    RD_ ds, 16, 2, 0xFFF
    RD_ ds, 32, 4, 0xF000
    RD_ ds, 16, 2, 0xFFFF
    jmp near hr16
; ---- 51: real mode: mov es, [m] with the limit 4 KB kept
case_81:
BITS 16
    PR 0xCA000051
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_82
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x60
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov word [cs:st_g], 0x4200
    mov es, [cs:st_g]
    PS es
    RD_ es, 16, 4, 0x40
    RD_ es, 32, 4, 0xE000
    RD_ es, 16, 2, 0xFFE
    RD_ es, 16, 2, 0xFFF
    RD_ es, 32, 4, 0xF000
    RD_ es, 16, 2, 0xFFFF
    jmp near hr16
; ---- 52: real mode: pop ds with the limit 4 KB kept
case_82:
BITS 16
    PR 0xCA000052
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_83
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x60
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push word 0x4200
    pop ds
    PS ds
    RD_ ds, 16, 4, 0x40
    RD_ ds, 32, 4, 0xE000
    RD_ ds, 16, 2, 0xFFE
    RD_ ds, 16, 2, 0xFFF
    RD_ ds, 32, 4, 0xF000
    RD_ ds, 16, 2, 0xFFFF
    jmp near hr16
; ---- 53: real mode: o32 pop es with the limit 4 KB kept
case_83:
BITS 16
    PR 0xCA000053
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_84
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x60
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push dword 0x4200
    o32 pop es
    PS es
    RD_ es, 16, 4, 0x40
    RD_ es, 32, 4, 0xE000
    RD_ es, 16, 2, 0xFFE
    RD_ es, 16, 2, 0xFFF
    RD_ es, 32, 4, 0xF000
    RD_ es, 16, 2, 0xFFFF
    jmp near hr16
; ---- 54: real mode: pop fs with the limit 4 KB kept
case_84:
BITS 16
    PR 0xCA000054
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_85
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x60
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push word 0x4200
    pop fs
    PS fs
    RD_ fs, 16, 4, 0x40
    RD_ fs, 32, 4, 0xE000
    RD_ fs, 16, 2, 0xFFE
    RD_ fs, 16, 2, 0xFFF
    RD_ fs, 32, 4, 0xF000
    RD_ fs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 55: real mode: o32 pop gs with the limit 4 KB kept
case_85:
BITS 16
    PR 0xCA000055
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_86
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x60
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push dword 0x77774200
    o32 pop gs
    PS gs
    RD_ gs, 16, 4, 0x40
    RD_ gs, 32, 4, 0xE000
    RD_ gs, 16, 2, 0xFFE
    RD_ gs, 16, 2, 0xFFF
    RD_ gs, 32, 4, 0xF000
    RD_ gs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 56: real mode: lds bx with the limit 4 KB kept
case_86:
BITS 16
    PR 0xCA000056
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_87
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x60
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x42000030
    lds bx, [cs:st_g]
    PS ds
    RD_ ds, 16, 4, 0x40
    RD_ ds, 32, 4, 0xE000
    RD_ ds, 16, 2, 0xFFE
    RD_ ds, 16, 2, 0xFFF
    RD_ ds, 32, 4, 0xF000
    RD_ ds, 16, 2, 0xFFFF
    jmp near hr16
; ---- 57: real mode: les ebx with the limit 4 KB kept
case_87:
BITS 16
    PR 0xCA000057
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_88
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x60
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x30
    mov word [cs:st_g + 4], 0x4200
    les ebx, [cs:st_g]
    PS es
    RD_ es, 16, 4, 0x40
    RD_ es, 32, 4, 0xE000
    RD_ es, 16, 2, 0xFFE
    RD_ es, 16, 2, 0xFFF
    RD_ es, 32, 4, 0xF000
    RD_ es, 16, 2, 0xFFFF
    jmp near hr16
; ---- 58: real mode: lfs bx with the limit 4 KB kept
case_88:
BITS 16
    PR 0xCA000058
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_89
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x60
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x42000030
    lfs bx, [cs:st_g]
    PS fs
    RD_ fs, 16, 4, 0x40
    RD_ fs, 32, 4, 0xE000
    RD_ fs, 16, 2, 0xFFE
    RD_ fs, 16, 2, 0xFFF
    RD_ fs, 32, 4, 0xF000
    RD_ fs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 59: real mode: lgs ebx with the limit 4 KB kept
case_89:
BITS 16
    PR 0xCA000059
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_90
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x60
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x30
    mov word [cs:st_g + 4], 0x4200
    lgs ebx, [cs:st_g]
    PS gs
    RD_ gs, 16, 4, 0x40
    RD_ gs, 32, 4, 0xE000
    RD_ gs, 16, 2, 0xFFE
    RD_ gs, 16, 2, 0xFFF
    RD_ gs, 32, 4, 0xF000
    RD_ gs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 5a: real mode: mov ds, ax with the limit 64 KB kept
case_90:
BITS 16
    PR 0xCA00005A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_91
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ax, 0x4200
    mov ds, ax
    PS ds
    RD_ ds, 16, 4, 0x40
    RD_ ds, 32, 4, 0xE000
    RD_ ds, 16, 2, 0xFFE
    RD_ ds, 16, 2, 0xFFF
    RD_ ds, 32, 4, 0xF000
    RD_ ds, 16, 2, 0xFFFF
    jmp near hr16
; ---- 5b: real mode: mov es, [m] with the limit 64 KB kept
case_91:
BITS 16
    PR 0xCA00005B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_92
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov word [cs:st_g], 0x4200
    mov es, [cs:st_g]
    PS es
    RD_ es, 16, 4, 0x40
    RD_ es, 32, 4, 0xE000
    RD_ es, 16, 2, 0xFFE
    RD_ es, 16, 2, 0xFFF
    RD_ es, 32, 4, 0xF000
    RD_ es, 16, 2, 0xFFFF
    jmp near hr16
; ---- 5c: real mode: pop ds with the limit 64 KB kept
case_92:
BITS 16
    PR 0xCA00005C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_93
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push word 0x4200
    pop ds
    PS ds
    RD_ ds, 16, 4, 0x40
    RD_ ds, 32, 4, 0xE000
    RD_ ds, 16, 2, 0xFFE
    RD_ ds, 16, 2, 0xFFF
    RD_ ds, 32, 4, 0xF000
    RD_ ds, 16, 2, 0xFFFF
    jmp near hr16
; ---- 5d: real mode: o32 pop es with the limit 64 KB kept
case_93:
BITS 16
    PR 0xCA00005D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_94
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push dword 0x4200
    o32 pop es
    PS es
    RD_ es, 16, 4, 0x40
    RD_ es, 32, 4, 0xE000
    RD_ es, 16, 2, 0xFFE
    RD_ es, 16, 2, 0xFFF
    RD_ es, 32, 4, 0xF000
    RD_ es, 16, 2, 0xFFFF
    jmp near hr16
; ---- 5e: real mode: pop fs with the limit 64 KB kept
case_94:
BITS 16
    PR 0xCA00005E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_95
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push word 0x4200
    pop fs
    PS fs
    RD_ fs, 16, 4, 0x40
    RD_ fs, 32, 4, 0xE000
    RD_ fs, 16, 2, 0xFFE
    RD_ fs, 16, 2, 0xFFF
    RD_ fs, 32, 4, 0xF000
    RD_ fs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 5f: real mode: o32 pop gs with the limit 64 KB kept
case_95:
BITS 16
    PR 0xCA00005F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_96
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    push dword 0x77774200
    o32 pop gs
    PS gs
    RD_ gs, 16, 4, 0x40
    RD_ gs, 32, 4, 0xE000
    RD_ gs, 16, 2, 0xFFE
    RD_ gs, 16, 2, 0xFFF
    RD_ gs, 32, 4, 0xF000
    RD_ gs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 60: real mode: lds bx with the limit 64 KB kept
case_96:
BITS 16
    PR 0xCA000060
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_97
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x42000030
    lds bx, [cs:st_g]
    PS ds
    RD_ ds, 16, 4, 0x40
    RD_ ds, 32, 4, 0xE000
    RD_ ds, 16, 2, 0xFFE
    RD_ ds, 16, 2, 0xFFF
    RD_ ds, 32, 4, 0xF000
    RD_ ds, 16, 2, 0xFFFF
    jmp near hr16
; ---- 61: real mode: les ebx with the limit 64 KB kept
case_97:
BITS 16
    PR 0xCA000061
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_98
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x30
    mov word [cs:st_g + 4], 0x4200
    les ebx, [cs:st_g]
    PS es
    RD_ es, 16, 4, 0x40
    RD_ es, 32, 4, 0xE000
    RD_ es, 16, 2, 0xFFE
    RD_ es, 16, 2, 0xFFF
    RD_ es, 32, 4, 0xF000
    RD_ es, 16, 2, 0xFFFF
    jmp near hr16
; ---- 62: real mode: lfs bx with the limit 64 KB kept
case_98:
BITS 16
    PR 0xCA000062
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_99
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x42000030
    lfs bx, [cs:st_g]
    PS fs
    RD_ fs, 16, 4, 0x40
    RD_ fs, 32, 4, 0xE000
    RD_ fs, 16, 2, 0xFFE
    RD_ fs, 16, 2, 0xFFF
    RD_ fs, 32, 4, 0xF000
    RD_ fs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 63: real mode: lgs ebx with the limit 64 KB kept
case_99:
BITS 16
    PR 0xCA000063
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_100
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov dword [cs:st_g], 0x30
    mov word [cs:st_g + 4], 0x4200
    lgs ebx, [cs:st_g]
    PS gs
    RD_ gs, 16, 4, 0x40
    RD_ gs, 32, 4, 0xE000
    RD_ gs, 16, 2, 0xFFE
    RD_ gs, 16, 2, 0xFFF
    RD_ gs, 32, 4, 0xF000
    RD_ gs, 16, 2, 0xFFFF
    jmp near hr16
; ---- 64: real mode: mov ss, the part of 10h kept (4 GB, B = 1)
case_100:
BITS 16
    PR 0xCA000064
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_101
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x10
    mov ss, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov esp, 0x7E00
    mov ax, 0x4100
    mov ss, ax
    PS ss
    mov eax, esp
    out DATA_PORT, eax
    mov esp, 0x100
    pop eax
    out DATA_PORT, eax
    mov esp, 0xF004
    pop eax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    PR [ss:dword 0xF100]
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    jmp near hr16
; ---- 65: real mode: mov ss, the part of 148h kept (4 GB, B = 0)
case_101:
BITS 16
    PR 0xCA000065
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_102
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x148
    mov ss, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov esp, 0x7E00
    mov ax, 0x4100
    mov ss, ax
    PS ss
    mov eax, esp
    out DATA_PORT, eax
    mov esp, 0x100
    pop eax
    out DATA_PORT, eax
    mov esp, 0xF004
    pop eax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    PR [ss:dword 0xF100]
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    jmp near hr16
; ---- 66: real mode: pop ss, the part of 10h kept (4 GB, B = 1)
case_102:
BITS 16
    PR 0xCA000066
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_103
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x10
    mov ss, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov esp, 0x7E00
    push word 0x4100
    pop ss
    PS ss
    mov eax, esp
    out DATA_PORT, eax
    mov esp, 0x100
    pop eax
    out DATA_PORT, eax
    mov esp, 0xF004
    pop eax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    PR [ss:dword 0xF100]
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    jmp near hr16
; ---- 67: real mode: pop ss, the part of 148h kept (4 GB, B = 0)
case_103:
BITS 16
    PR 0xCA000067
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_104
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x148
    mov ss, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov esp, 0x7E00
    push word 0x4100
    pop ss
    PS ss
    mov eax, esp
    out DATA_PORT, eax
    mov esp, 0x100
    pop eax
    out DATA_PORT, eax
    mov esp, 0xF004
    pop eax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    PR [ss:dword 0xF100]
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    jmp near hr16
; ---- 68: real mode: lss sp, the part of 10h kept (4 GB, B = 1)
case_104:
BITS 16
    PR 0xCA000068
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_105
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x10
    mov ss, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov esp, 0x7E00
    mov dword [cs:st_g], 0x41000100
    lss sp, [cs:st_g]
    PS ss
    mov eax, esp
    out DATA_PORT, eax
    mov esp, 0x100
    pop eax
    out DATA_PORT, eax
    mov esp, 0xF004
    pop eax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    PR [ss:dword 0xF100]
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    jmp near hr16
; ---- 69: real mode: lss sp, the part of 148h kept (4 GB, B = 0)
case_105:
BITS 16
    PR 0xCA000069
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_106
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x148
    mov ss, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov esp, 0x7E00
    mov dword [cs:st_g], 0x41000100
    lss sp, [cs:st_g]
    PS ss
    mov eax, esp
    out DATA_PORT, eax
    mov esp, 0x100
    pop eax
    out DATA_PORT, eax
    mov esp, 0xF004
    pop eax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    PR [ss:dword 0xF100]
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    jmp near hr16
; ---- 6a: real mode: lss esp, the part of 10h kept (4 GB, B = 1)
case_106:
BITS 16
    PR 0xCA00006A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_107
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x10
    mov ss, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov esp, 0x7E00
    mov dword [cs:st_g], 0x100
    mov word [cs:st_g + 4], 0x4100
    lss esp, [cs:st_g]
    PS ss
    mov eax, esp
    out DATA_PORT, eax
    mov esp, 0x100
    pop eax
    out DATA_PORT, eax
    mov esp, 0xF004
    pop eax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    PR [ss:dword 0xF100]
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    jmp near hr16
; ---- 6b: real mode: lss esp, the part of 148h kept (4 GB, B = 0)
case_107:
BITS 16
    PR 0xCA00006B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_108
    xor ax, ax
    mov ds, ax
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ax, 0x148
    mov ss, ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov esp, 0x7E00
    mov dword [cs:st_g], 0x100
    mov word [cs:st_g + 4], 0x4100
    lss esp, [cs:st_g]
    PS ss
    mov eax, esp
    out DATA_PORT, eax
    mov esp, 0x100
    pop eax
    out DATA_PORT, eax
    mov esp, 0xF004
    pop eax
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    PR [ss:dword 0xF100]
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    jmp near hr16

case_108:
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
