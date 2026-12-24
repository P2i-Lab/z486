; p2i_modes7: SS loaded with 61 selectors by MOV, POP and LSS right behind MOV CR0 and behind a far jump. The words demanded are a real Intel
; processor's (i5, /dev/kvm).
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
; ms_s26 (part S, made by pm47/ms/S/): loads of SS with every kind of descriptor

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

sp_x: dw 0, 0

; ---- 01: SS <- 0008 (code32 4G) by mov right behind MOV CR0
case_1:
BITS 16
    PR 0xCA000001
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_2
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_1
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_1:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A00C]
    mov dword [es:dword 0x3A00C], 0xCF9B01
    jmp near hr16
; ---- 02: SS <- 0010 (flat data32) by mov right behind MOV CR0
case_2:
BITS 16
    PR 0xCA000002
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_3
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x10
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_2
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_2:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A014]
    mov dword [es:dword 0x3A014], 0xCF9300
    jmp near hr16
; ---- 03: SS <- 0018 (code16 64K) by mov right behind MOV CR0
case_3:
BITS 16
    PR 0xCA000003
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_4
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x18
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_3
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_3:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A01C]
    mov dword [es:dword 0x3A01C], 0x9B01
    jmp near hr16
; ---- 04: SS <- 0020 (data16 64K base 0) by mov right behind MOV CR0
case_4:
BITS 16
    PR 0xCA000004
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_5
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x20
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_4
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_4:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A024]
    mov dword [es:dword 0x3A024], 0x9300
    jmp near hr16
; ---- 05: SS <- 0028 (code16 4G) by mov right behind MOV CR0
case_5:
BITS 16
    PR 0xCA000005
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_6
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x28
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_5
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_5:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A02C]
    mov dword [es:dword 0x3A02C], 0x8F9B01
    jmp near hr16
; ---- 06: SS <- 0030 (code32 64K) by mov right behind MOV CR0
case_6:
BITS 16
    PR 0xCA000006
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_7
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x30
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_6
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_6:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A034]
    mov dword [es:dword 0x3A034], 0x409B01
    jmp near hr16
; ---- 07: SS <- 0040 (RW 64K) by mov right behind MOV CR0
case_7:
BITS 16
    PR 0xCA000007
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_8
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x40
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_7
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_7:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A044]
    mov dword [es:dword 0x3A044], 0x9304
    jmp near hr16
; ---- 08: SS <- 0048 (RW 4G B) by mov right behind MOV CR0
case_8:
BITS 16
    PR 0xCA000008
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_9
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x48
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_8
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_8:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A04C]
    mov dword [es:dword 0x3A04C], 0xCF9304
    jmp near hr16
; ---- 09: SS <- 0050 (RW 4G) by mov right behind MOV CR0
case_9:
BITS 16
    PR 0xCA000009
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_10
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x50
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_9
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_9:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A054]
    mov dword [es:dword 0x3A054], 0x8F9304
    jmp near hr16
; ---- 0a: SS <- 0058 (RW 64K B) by mov right behind MOV CR0
case_10:
BITS 16
    PR 0xCA00000A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_11
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x58
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_10
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_10:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A05C]
    mov dword [es:dword 0x3A05C], 0x409304
    jmp near hr16
; ---- 0b: SS <- 0060 (RW 4K) by mov right behind MOV CR0
case_11:
BITS 16
    PR 0xCA00000B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_12
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x60
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_11
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_11:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A064]
    mov dword [es:dword 0x3A064], 0x9304
    jmp near hr16
; ---- 0c: SS <- 0068 (RW 1 byte) by mov right behind MOV CR0
case_12:
BITS 16
    PR 0xCA00000C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_13
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x68
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_12
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_12:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A06C]
    mov dword [es:dword 0x3A06C], 0x9304
    jmp near hr16
; ---- 0d: SS <- 0070 (RO 64K) by mov right behind MOV CR0
case_13:
BITS 16
    PR 0xCA00000D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_14
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x70
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_13
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_13:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A074]
    mov dword [es:dword 0x3A074], 0x9104
    jmp near hr16
; ---- 0e: SS <- 0078 (RO 4G B) by mov right behind MOV CR0
case_14:
BITS 16
    PR 0xCA00000E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_15
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x78
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_14
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_14:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A07C]
    mov dword [es:dword 0x3A07C], 0xCF9104
    jmp near hr16
; ---- 0f: SS <- 0080 (RW down 4K) by mov right behind MOV CR0
case_15:
BITS 16
    PR 0xCA00000F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_16
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x80
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_15
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_15:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A084]
    mov dword [es:dword 0x3A084], 0x9704
    jmp near hr16
; ---- 10: SS <- 0088 (RW down 4K B) by mov right behind MOV CR0
case_16:
BITS 16
    PR 0xCA000010
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_17
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x88
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_16
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_16:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A08C]
    mov dword [es:dword 0x3A08C], 0x409704
    jmp near hr16
; ---- 11: SS <- 0090 (RW down G B) by mov right behind MOV CR0
case_17:
BITS 16
    PR 0xCA000011
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_18
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x90
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_17
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_17:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A094]
    mov dword [es:dword 0x3A094], 0xC09704
    jmp near hr16
; ---- 12: SS <- 0098 (RO down 4K) by mov right behind MOV CR0
case_18:
BITS 16
    PR 0xCA000012
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_19
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x98
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_18
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_18:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A09C]
    mov dword [es:dword 0x3A09C], 0x9504
    jmp near hr16
; ---- 13: SS <- 00a0 (code readable 64K) by mov right behind MOV CR0
case_19:
BITS 16
    PR 0xCA000013
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_20
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xA0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_19
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_19:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0A4]
    mov dword [es:dword 0x3A0A4], 0x9B04
    jmp near hr16
; ---- 14: SS <- 00a8 (code32 readable 4G) by mov right behind MOV CR0
case_20:
BITS 16
    PR 0xCA000014
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_21
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xA8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_20
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_20:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0AC]
    mov dword [es:dword 0x3A0AC], 0xCF9B04
    jmp near hr16
; ---- 15: SS <- 00b0 (conforming readable 64K) by mov right behind MOV CR0
case_21:
BITS 16
    PR 0xCA000015
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_22
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xB0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_21
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_21:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0B4]
    mov dword [es:dword 0x3A0B4], 0x9F04
    jmp near hr16
; ---- 16: SS <- 00b8 (RW 64K not accessed) by mov right behind MOV CR0
case_22:
BITS 16
    PR 0xCA000016
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_23
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xB8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_22
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_22:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0BC]
    mov dword [es:dword 0x3A0BC], 0x9204
    jmp near hr16
; ---- 17: SS <- 00c0 (RW 128K) by mov right behind MOV CR0
case_23:
BITS 16
    PR 0xCA000017
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_24
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xC0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_23
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_23:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0C4]
    mov dword [es:dword 0x3A0C4], 0x19304
    jmp near hr16
; ---- 18: SS <- 00c8 (RW 4K by G) by mov right behind MOV CR0
case_24:
BITS 16
    PR 0xCA000018
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_25
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xC8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_24
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_24:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0CC]
    mov dword [es:dword 0x3A0CC], 0x809304
    jmp near hr16
; ---- 19: SS <- 00d0 (RW 64K DPL 3) by mov right behind MOV CR0
case_25:
BITS 16
    PR 0xCA000019
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_26
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xD0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_25
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_25:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0D4]
    mov dword [es:dword 0x3A0D4], 0xF304
    jmp near hr16
; ---- 1a: SS <- 00d8 (code execute only) by mov right behind MOV CR0
case_26:
BITS 16
    PR 0xCA00001A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_27
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xD8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_26
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_26:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0DC]
    mov dword [es:dword 0x3A0DC], 0x9904
    jmp near hr16
; ---- 1b: SS <- 00e0 (RW not present) by mov right behind MOV CR0
case_27:
BITS 16
    PR 0xCA00001B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_28
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xE0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_27
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_27:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0E4]
    mov dword [es:dword 0x3A0E4], 0x1304
    jmp near hr16
; ---- 1c: SS <- 00e8 (RW 1M base 0) by mov right behind MOV CR0
case_28:
BITS 16
    PR 0xCA00001C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_29
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xE8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_28
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_28:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0EC]
    mov dword [es:dword 0x3A0EC], 0xF9300
    jmp near hr16
; ---- 1d: SS <- 00f0 (LDT = the GDT) by mov right behind MOV CR0
case_29:
BITS 16
    PR 0xCA00001D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_30
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xF0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_29
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_29:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0F4]
    mov dword [es:dword 0x3A0F4], 0x8203
    jmp near hr16
; ---- 1e: SS <- 00f8 (TSS32) by mov right behind MOV CR0
case_30:
BITS 16
    PR 0xCA00001E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_31
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xF8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_30
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_30:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0FC]
    mov dword [es:dword 0x3A0FC], 0x8902
    jmp near hr16
; ---- 1f: SS <- 0100 (code32 execute only) by mov right behind MOV CR0
case_31:
BITS 16
    PR 0xCA00001F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_32
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x100
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_31
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_31:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A104]
    mov dword [es:dword 0x3A104], 0xCF9901
    jmp near hr16
; ---- 20: SS <- 0108 (code32 conforming execute only) by mov right behind MOV CR0
case_32:
BITS 16
    PR 0xCA000020
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_33
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x108
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_32
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_32:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A10C]
    mov dword [es:dword 0x3A10C], 0xCF9D01
    jmp near hr16
; ---- 21: SS <- 0110 (code16 conforming) by mov right behind MOV CR0
case_33:
BITS 16
    PR 0xCA000021
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_34
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x110
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_33
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_33:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A114]
    mov dword [es:dword 0x3A114], 0x9F01
    jmp near hr16
; ---- 22: SS <- 0118 (code32 not accessed) by mov right behind MOV CR0
case_34:
BITS 16
    PR 0xCA000022
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_35
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x118
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_34
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_34:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A11C]
    mov dword [es:dword 0x3A11C], 0xCF9A01
    jmp near hr16
; ---- 23: SS <- 0120 (alias of the code, data) by mov right behind MOV CR0
case_35:
BITS 16
    PR 0xCA000023
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_36
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x120
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_35
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_35:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A124]
    mov dword [es:dword 0x3A124], 0xCF9301
    jmp near hr16
; ---- 24: SS <- 0128 (data16 32K base 0) by mov right behind MOV CR0
case_36:
BITS 16
    PR 0xCA000024
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_37
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x128
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_36
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_36:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A12C]
    mov dword [es:dword 0x3A12C], 0x9300
    jmp near hr16
; ---- 25: SS <- 0130 (down 7000 base 0) by mov right behind MOV CR0
case_37:
BITS 16
    PR 0xCA000025
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_38
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x130
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_37
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_37:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A134]
    mov dword [es:dword 0x3A134], 0x9700
    jmp near hr16
; ---- 26: SS <- 0138 (down 7000 base 0 B) by mov right behind MOV CR0
case_38:
BITS 16
    PR 0xCA000026
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_39
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x138
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_38
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_38:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A13C]
    mov dword [es:dword 0x3A13C], 0x409700
    jmp near hr16
; ---- 27: SS <- 0140 (data32 64K base 0) by mov right behind MOV CR0
case_39:
BITS 16
    PR 0xCA000027
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_40
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x140
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_39
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_39:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A144]
    mov dword [es:dword 0x3A144], 0x409300
    jmp near hr16
; ---- 28: SS <- 0148 (data16 4G base 0) by mov right behind MOV CR0
case_40:
BITS 16
    PR 0xCA000028
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_41
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x148
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_40
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_40:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A14C]
    mov dword [es:dword 0x3A14C], 0x8F9300
    jmp near hr16
; ---- 29: SS <- 0150 (code16 EFFF) by mov right behind MOV CR0
case_41:
BITS 16
    PR 0xCA000029
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_42
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x150
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_41
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_41:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A154]
    mov dword [es:dword 0x3A154], 0x9B01
    jmp near hr16
; ---- 2a: SS <- 0158 (code32 EFFF) by mov right behind MOV CR0
case_42:
BITS 16
    PR 0xCA00002A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_43
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x158
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_42
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_42:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A15C]
    mov dword [es:dword 0x3A15C], 0x409B01
    jmp near hr16
; ---- 2b: SS <- 0160 (code16 execute only) by mov right behind MOV CR0
case_43:
BITS 16
    PR 0xCA00002B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_44
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x160
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_43
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_43:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A164]
    mov dword [es:dword 0x3A164], 0x9901
    jmp near hr16
; ---- 2c: SS <- 0168 (code16 conforming execute only) by mov right behind MOV CR0
case_44:
BITS 16
    PR 0xCA00002C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_45
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x168
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_44
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_44:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A16C]
    mov dword [es:dword 0x3A16C], 0x9D01
    jmp near hr16
; ---- 2d: SS <- 0170 (code16 128K) by mov right behind MOV CR0
case_45:
BITS 16
    PR 0xCA00002D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_46
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x170
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_45
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_45:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A174]
    mov dword [es:dword 0x3A174], 0x19B01
    jmp near hr16
; ---- 2e: SS <- 0000 (-) by mov right behind MOV CR0
case_46:
BITS 16
    PR 0xCA00002E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_47
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_46
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_46:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A004]
    jmp near hr16
; ---- 2f: SS <- 0001 (-) by mov right behind MOV CR0
case_47:
BITS 16
    PR 0xCA00002F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_48
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x1
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_47
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_47:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A004]
    jmp near hr16
; ---- 30: SS <- 0003 (-) by mov right behind MOV CR0
case_48:
BITS 16
    PR 0xCA000030
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_49
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x3
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_48
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_48:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A004]
    jmp near hr16
; ---- 31: SS <- 0004 (-) by mov right behind MOV CR0
case_49:
BITS 16
    PR 0xCA000031
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_50
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x4
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_49
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_49:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A004]
    jmp near hr16
; ---- 32: SS <- 0024 (data16 64K base 0) by mov right behind MOV CR0
case_50:
BITS 16
    PR 0xCA000032
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_51
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x24
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_50
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_50:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A024]
    jmp near hr16
; ---- 33: SS <- 0021 (data16 64K base 0) by mov right behind MOV CR0
case_51:
BITS 16
    PR 0xCA000033
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_52
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x21
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_51
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_51:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A024]
    mov dword [es:dword 0x3A024], 0x9300
    jmp near hr16
; ---- 34: SS <- 0022 (data16 64K base 0) by mov right behind MOV CR0
case_52:
BITS 16
    PR 0xCA000034
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_53
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x22
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_52
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_52:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A024]
    mov dword [es:dword 0x3A024], 0x9300
    jmp near hr16
; ---- 35: SS <- 0023 (data16 64K base 0) by mov right behind MOV CR0
case_53:
BITS 16
    PR 0xCA000035
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_54
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x23
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_53
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_53:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A024]
    mov dword [es:dword 0x3A024], 0x9300
    jmp near hr16
; ---- 36: SS <- 00d3 (RW 64K DPL 3) by mov right behind MOV CR0
case_54:
BITS 16
    PR 0xCA000036
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_55
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xD3
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_54
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_54:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0D4]
    mov dword [es:dword 0x3A0D4], 0xF304
    jmp near hr16
; ---- 37: SS <- 00d1 (RW 64K DPL 3) by mov right behind MOV CR0
case_55:
BITS 16
    PR 0xCA000037
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_56
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xD1
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_55
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_55:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0D4]
    mov dword [es:dword 0x3A0D4], 0xF304
    jmp near hr16
; ---- 38: SS <- 0043 (RW 64K) by mov right behind MOV CR0
case_56:
BITS 16
    PR 0xCA000038
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_57
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x43
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_56
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_56:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A044]
    mov dword [es:dword 0x3A044], 0x9304
    jmp near hr16
; ---- 39: SS <- 0180 (-) by mov right behind MOV CR0
case_57:
BITS 16
    PR 0xCA000039
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_58
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x180
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_57
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_57:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A184]
    jmp near hr16
; ---- 3a: SS <- 1ff8 (-) by mov right behind MOV CR0
case_58:
BITS 16
    PR 0xCA00003A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_59
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x1FF8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_58
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_58:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3BFFC]
    jmp near hr16
; ---- 3b: SS <- 2000 (-) by mov right behind MOV CR0
case_59:
BITS 16
    PR 0xCA00003B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_60
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x2000
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_59
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_59:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A004]
    jmp near hr16
; ---- 3c: SS <- fffc (-) by mov right behind MOV CR0
case_60:
BITS 16
    PR 0xCA00003C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_61
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xFFFC
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_60
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_60:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3BFFC]
    jmp near hr16
; ---- 3d: SS <- 00e3 (RW not present) by mov right behind MOV CR0
case_61:
BITS 16
    PR 0xCA00003D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_62
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xE3
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_61
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_61:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0E4]
    mov dword [es:dword 0x3A0E4], 0x1304
    jmp near hr16
; ---- 3e: SS <- 0008 (code32 4G) by mov, behind a far jump
case_62:
BITS 16
    PR 0xCA00003E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_63
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_62
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_62
a_62:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_62:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A00C]
    mov dword [es:dword 0x3A00C], 0xCF9B01
    jmp near hr16
; ---- 3f: SS <- 0010 (flat data32) by mov, behind a far jump
case_63:
BITS 16
    PR 0xCA00003F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_64
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x10
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_63
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_63
a_63:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_63:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A014]
    mov dword [es:dword 0x3A014], 0xCF9300
    jmp near hr16
; ---- 40: SS <- 0018 (code16 64K) by mov, behind a far jump
case_64:
BITS 16
    PR 0xCA000040
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_65
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x18
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_64
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_64
a_64:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_64:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A01C]
    mov dword [es:dword 0x3A01C], 0x9B01
    jmp near hr16
; ---- 41: SS <- 0020 (data16 64K base 0) by mov, behind a far jump
case_65:
BITS 16
    PR 0xCA000041
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_66
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x20
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_65
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_65
a_65:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_65:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A024]
    mov dword [es:dword 0x3A024], 0x9300
    jmp near hr16
; ---- 42: SS <- 0028 (code16 4G) by mov, behind a far jump
case_66:
BITS 16
    PR 0xCA000042
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_67
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x28
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_66
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_66
a_66:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_66:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A02C]
    mov dword [es:dword 0x3A02C], 0x8F9B01
    jmp near hr16
; ---- 43: SS <- 0030 (code32 64K) by mov, behind a far jump
case_67:
BITS 16
    PR 0xCA000043
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_68
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x30
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_67
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_67
a_67:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_67:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A034]
    mov dword [es:dword 0x3A034], 0x409B01
    jmp near hr16
; ---- 44: SS <- 0040 (RW 64K) by mov, behind a far jump
case_68:
BITS 16
    PR 0xCA000044
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_69
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x40
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_68
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_68
a_68:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_68:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A044]
    mov dword [es:dword 0x3A044], 0x9304
    jmp near hr16
; ---- 45: SS <- 0048 (RW 4G B) by mov, behind a far jump
case_69:
BITS 16
    PR 0xCA000045
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_70
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x48
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_69
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_69
a_69:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_69:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A04C]
    mov dword [es:dword 0x3A04C], 0xCF9304
    jmp near hr16
; ---- 46: SS <- 0050 (RW 4G) by mov, behind a far jump
case_70:
BITS 16
    PR 0xCA000046
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_71
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x50
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_70
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_70
a_70:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_70:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A054]
    mov dword [es:dword 0x3A054], 0x8F9304
    jmp near hr16
; ---- 47: SS <- 0058 (RW 64K B) by mov, behind a far jump
case_71:
BITS 16
    PR 0xCA000047
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_72
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x58
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_71
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_71
a_71:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_71:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A05C]
    mov dword [es:dword 0x3A05C], 0x409304
    jmp near hr16
; ---- 48: SS <- 0060 (RW 4K) by mov, behind a far jump
case_72:
BITS 16
    PR 0xCA000048
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_73
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x60
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_72
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_72
a_72:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_72:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A064]
    mov dword [es:dword 0x3A064], 0x9304
    jmp near hr16
; ---- 49: SS <- 0068 (RW 1 byte) by mov, behind a far jump
case_73:
BITS 16
    PR 0xCA000049
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_74
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x68
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_73
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_73
a_73:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_73:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A06C]
    mov dword [es:dword 0x3A06C], 0x9304
    jmp near hr16
; ---- 4a: SS <- 0070 (RO 64K) by mov, behind a far jump
case_74:
BITS 16
    PR 0xCA00004A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_75
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x70
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_74
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_74
a_74:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_74:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A074]
    mov dword [es:dword 0x3A074], 0x9104
    jmp near hr16
; ---- 4b: SS <- 0078 (RO 4G B) by mov, behind a far jump
case_75:
BITS 16
    PR 0xCA00004B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_76
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x78
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_75
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_75
a_75:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_75:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A07C]
    mov dword [es:dword 0x3A07C], 0xCF9104
    jmp near hr16
; ---- 4c: SS <- 0080 (RW down 4K) by mov, behind a far jump
case_76:
BITS 16
    PR 0xCA00004C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_77
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x80
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_76
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_76
a_76:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_76:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A084]
    mov dword [es:dword 0x3A084], 0x9704
    jmp near hr16
; ---- 4d: SS <- 0088 (RW down 4K B) by mov, behind a far jump
case_77:
BITS 16
    PR 0xCA00004D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_78
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x88
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_77
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_77
a_77:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_77:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A08C]
    mov dword [es:dword 0x3A08C], 0x409704
    jmp near hr16
; ---- 4e: SS <- 0090 (RW down G B) by mov, behind a far jump
case_78:
BITS 16
    PR 0xCA00004E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_79
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x90
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_78
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_78
a_78:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_78:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A094]
    mov dword [es:dword 0x3A094], 0xC09704
    jmp near hr16
; ---- 4f: SS <- 0098 (RO down 4K) by mov, behind a far jump
case_79:
BITS 16
    PR 0xCA00004F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_80
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x98
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_79
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_79
a_79:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_79:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A09C]
    mov dword [es:dword 0x3A09C], 0x9504
    jmp near hr16
; ---- 50: SS <- 00a0 (code readable 64K) by mov, behind a far jump
case_80:
BITS 16
    PR 0xCA000050
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_81
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xA0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_80
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_80
a_80:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_80:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0A4]
    mov dword [es:dword 0x3A0A4], 0x9B04
    jmp near hr16
; ---- 51: SS <- 00a8 (code32 readable 4G) by mov, behind a far jump
case_81:
BITS 16
    PR 0xCA000051
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_82
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xA8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_81
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_81
a_81:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_81:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0AC]
    mov dword [es:dword 0x3A0AC], 0xCF9B04
    jmp near hr16
; ---- 52: SS <- 00b0 (conforming readable 64K) by mov, behind a far jump
case_82:
BITS 16
    PR 0xCA000052
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_83
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xB0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_82
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_82
a_82:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_82:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0B4]
    mov dword [es:dword 0x3A0B4], 0x9F04
    jmp near hr16
; ---- 53: SS <- 00b8 (RW 64K not accessed) by mov, behind a far jump
case_83:
BITS 16
    PR 0xCA000053
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_84
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xB8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_83
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_83
a_83:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_83:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0BC]
    mov dword [es:dword 0x3A0BC], 0x9204
    jmp near hr16
; ---- 54: SS <- 00c0 (RW 128K) by mov, behind a far jump
case_84:
BITS 16
    PR 0xCA000054
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_85
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xC0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_84
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_84
a_84:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_84:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0C4]
    mov dword [es:dword 0x3A0C4], 0x19304
    jmp near hr16
; ---- 55: SS <- 00c8 (RW 4K by G) by mov, behind a far jump
case_85:
BITS 16
    PR 0xCA000055
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_86
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xC8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_85
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_85
a_85:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_85:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0CC]
    mov dword [es:dword 0x3A0CC], 0x809304
    jmp near hr16
; ---- 56: SS <- 00d0 (RW 64K DPL 3) by mov, behind a far jump
case_86:
BITS 16
    PR 0xCA000056
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_87
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xD0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_86
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_86
a_86:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_86:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0D4]
    mov dword [es:dword 0x3A0D4], 0xF304
    jmp near hr16
; ---- 57: SS <- 00d8 (code execute only) by mov, behind a far jump
case_87:
BITS 16
    PR 0xCA000057
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_88
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xD8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_87
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_87
a_87:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_87:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0DC]
    mov dword [es:dword 0x3A0DC], 0x9904
    jmp near hr16
; ---- 58: SS <- 00e0 (RW not present) by mov, behind a far jump
case_88:
BITS 16
    PR 0xCA000058
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_89
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xE0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_88
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_88
a_88:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_88:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0E4]
    mov dword [es:dword 0x3A0E4], 0x1304
    jmp near hr16
; ---- 59: SS <- 00e8 (RW 1M base 0) by mov, behind a far jump
case_89:
BITS 16
    PR 0xCA000059
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_90
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xE8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_89
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_89
a_89:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_89:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0EC]
    mov dword [es:dword 0x3A0EC], 0xF9300
    jmp near hr16
; ---- 5a: SS <- 00f0 (LDT = the GDT) by mov, behind a far jump
case_90:
BITS 16
    PR 0xCA00005A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_91
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xF0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_90
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_90
a_90:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_90:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0F4]
    mov dword [es:dword 0x3A0F4], 0x8203
    jmp near hr16
; ---- 5b: SS <- 00f8 (TSS32) by mov, behind a far jump
case_91:
BITS 16
    PR 0xCA00005B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_92
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xF8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_91
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_91
a_91:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_91:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0FC]
    mov dword [es:dword 0x3A0FC], 0x8902
    jmp near hr16
; ---- 5c: SS <- 0100 (code32 execute only) by mov, behind a far jump
case_92:
BITS 16
    PR 0xCA00005C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_93
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x100
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_92
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_92
a_92:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_92:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A104]
    mov dword [es:dword 0x3A104], 0xCF9901
    jmp near hr16
; ---- 5d: SS <- 0108 (code32 conforming execute only) by mov, behind a far jump
case_93:
BITS 16
    PR 0xCA00005D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_94
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x108
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_93
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_93
a_93:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_93:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A10C]
    mov dword [es:dword 0x3A10C], 0xCF9D01
    jmp near hr16
; ---- 5e: SS <- 0110 (code16 conforming) by mov, behind a far jump
case_94:
BITS 16
    PR 0xCA00005E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_95
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x110
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_94
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_94
a_94:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_94:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A114]
    mov dword [es:dword 0x3A114], 0x9F01
    jmp near hr16
; ---- 5f: SS <- 0118 (code32 not accessed) by mov, behind a far jump
case_95:
BITS 16
    PR 0xCA00005F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_96
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x118
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_95
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_95
a_95:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_95:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A11C]
    mov dword [es:dword 0x3A11C], 0xCF9A01
    jmp near hr16
; ---- 60: SS <- 0120 (alias of the code, data) by mov, behind a far jump
case_96:
BITS 16
    PR 0xCA000060
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_97
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x120
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_96
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_96
a_96:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_96:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A124]
    mov dword [es:dword 0x3A124], 0xCF9301
    jmp near hr16
; ---- 61: SS <- 0128 (data16 32K base 0) by mov, behind a far jump
case_97:
BITS 16
    PR 0xCA000061
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_98
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x128
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_97
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_97
a_97:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_97:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A12C]
    mov dword [es:dword 0x3A12C], 0x9300
    jmp near hr16
; ---- 62: SS <- 0130 (down 7000 base 0) by mov, behind a far jump
case_98:
BITS 16
    PR 0xCA000062
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_99
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x130
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_98
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_98
a_98:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_98:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A134]
    mov dword [es:dword 0x3A134], 0x9700
    jmp near hr16
; ---- 63: SS <- 0138 (down 7000 base 0 B) by mov, behind a far jump
case_99:
BITS 16
    PR 0xCA000063
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_100
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x138
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_99
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_99
a_99:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_99:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A13C]
    mov dword [es:dword 0x3A13C], 0x409700
    jmp near hr16
; ---- 64: SS <- 0140 (data32 64K base 0) by mov, behind a far jump
case_100:
BITS 16
    PR 0xCA000064
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_101
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x140
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_100
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_100
a_100:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_100:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A144]
    mov dword [es:dword 0x3A144], 0x409300
    jmp near hr16
; ---- 65: SS <- 0148 (data16 4G base 0) by mov, behind a far jump
case_101:
BITS 16
    PR 0xCA000065
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_102
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x148
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_101
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_101
a_101:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_101:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A14C]
    mov dword [es:dword 0x3A14C], 0x8F9300
    jmp near hr16
; ---- 66: SS <- 0150 (code16 EFFF) by mov, behind a far jump
case_102:
BITS 16
    PR 0xCA000066
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_103
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x150
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_102
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_102
a_102:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_102:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A154]
    mov dword [es:dword 0x3A154], 0x9B01
    jmp near hr16
; ---- 67: SS <- 0158 (code32 EFFF) by mov, behind a far jump
case_103:
BITS 16
    PR 0xCA000067
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_104
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x158
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_103
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_103
a_103:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_103:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A15C]
    mov dword [es:dword 0x3A15C], 0x409B01
    jmp near hr16
; ---- 68: SS <- 0160 (code16 execute only) by mov, behind a far jump
case_104:
BITS 16
    PR 0xCA000068
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_105
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x160
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_104
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_104
a_104:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_104:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A164]
    mov dword [es:dword 0x3A164], 0x9901
    jmp near hr16
; ---- 69: SS <- 0168 (code16 conforming execute only) by mov, behind a far jump
case_105:
BITS 16
    PR 0xCA000069
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_106
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x168
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_105
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_105
a_105:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_105:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A16C]
    mov dword [es:dword 0x3A16C], 0x9D01
    jmp near hr16
; ---- 6a: SS <- 0170 (code16 128K) by mov, behind a far jump
case_106:
BITS 16
    PR 0xCA00006A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_107
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x170
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_106
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_106
a_106:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_106:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A174]
    mov dword [es:dword 0x3A174], 0x19B01
    jmp near hr16
; ---- 6b: SS <- 0000 (-) by mov, behind a far jump
case_107:
BITS 16
    PR 0xCA00006B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_108
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x0
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_107
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_107
a_107:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_107:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A004]
    jmp near hr16
; ---- 6c: SS <- 0001 (-) by mov, behind a far jump
case_108:
BITS 16
    PR 0xCA00006C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_109
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x1
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_108
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_108
a_108:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_108:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A004]
    jmp near hr16
; ---- 6d: SS <- 0003 (-) by mov, behind a far jump
case_109:
BITS 16
    PR 0xCA00006D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_110
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x3
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_109
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_109
a_109:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_109:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A004]
    jmp near hr16
; ---- 6e: SS <- 0004 (-) by mov, behind a far jump
case_110:
BITS 16
    PR 0xCA00006E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_111
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x4
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_110
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_110
a_110:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_110:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A004]
    jmp near hr16
; ---- 6f: SS <- 0024 (data16 64K base 0) by mov, behind a far jump
case_111:
BITS 16
    PR 0xCA00006F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_112
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x24
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_111
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_111
a_111:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_111:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A024]
    jmp near hr16
; ---- 70: SS <- 0021 (data16 64K base 0) by mov, behind a far jump
case_112:
BITS 16
    PR 0xCA000070
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_113
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x21
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_112
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_112
a_112:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_112:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A024]
    mov dword [es:dword 0x3A024], 0x9300
    jmp near hr16
; ---- 71: SS <- 0022 (data16 64K base 0) by mov, behind a far jump
case_113:
BITS 16
    PR 0xCA000071
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_114
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x22
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_113
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_113
a_113:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_113:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A024]
    mov dword [es:dword 0x3A024], 0x9300
    jmp near hr16
; ---- 72: SS <- 0023 (data16 64K base 0) by mov, behind a far jump
case_114:
BITS 16
    PR 0xCA000072
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_115
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x23
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_114
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_114
a_114:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_114:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A024]
    mov dword [es:dword 0x3A024], 0x9300
    jmp near hr16
; ---- 73: SS <- 00d3 (RW 64K DPL 3) by mov, behind a far jump
case_115:
BITS 16
    PR 0xCA000073
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_116
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xD3
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_115
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_115
a_115:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_115:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0D4]
    mov dword [es:dword 0x3A0D4], 0xF304
    jmp near hr16
; ---- 74: SS <- 00d1 (RW 64K DPL 3) by mov, behind a far jump
case_116:
BITS 16
    PR 0xCA000074
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_117
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xD1
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_116
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_116
a_116:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_116:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0D4]
    mov dword [es:dword 0x3A0D4], 0xF304
    jmp near hr16
; ---- 75: SS <- 0043 (RW 64K) by mov, behind a far jump
case_117:
BITS 16
    PR 0xCA000075
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_118
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x43
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_117
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_117
a_117:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_117:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A044]
    mov dword [es:dword 0x3A044], 0x9304
    jmp near hr16
; ---- 76: SS <- 0180 (-) by mov, behind a far jump
case_118:
BITS 16
    PR 0xCA000076
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_119
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x180
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_118
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_118
a_118:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_118:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A184]
    jmp near hr16
; ---- 77: SS <- 1ff8 (-) by mov, behind a far jump
case_119:
BITS 16
    PR 0xCA000077
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_120
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x1FF8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_119
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_119
a_119:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_119:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3BFFC]
    jmp near hr16
; ---- 78: SS <- 2000 (-) by mov, behind a far jump
case_120:
BITS 16
    PR 0xCA000078
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_121
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x2000
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_120
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_120
a_120:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_120:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A004]
    jmp near hr16
; ---- 79: SS <- fffc (-) by mov, behind a far jump
case_121:
BITS 16
    PR 0xCA000079
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_122
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xFFFC
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_121
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_121
a_121:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_121:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3BFFC]
    jmp near hr16
; ---- 7a: SS <- 00e3 (RW not present) by mov, behind a far jump
case_122:
BITS 16
    PR 0xCA00007A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_123
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0xE3
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    mov ebp, f_122
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:a_122
a_122:
    mov ss, bx
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_122:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A0E4]
    mov dword [es:dword 0x3A0E4], 0x1304
    jmp near hr16
; ---- 7b: SS <- 0008 (code32 4G) by pop right behind MOV CR0
case_123:
BITS 16
    PR 0xCA00007B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_124
    xor ax, ax
    mov ds, ax
    o32 lidt [cs:pmidtr]
    mov bx, 0x8
    mov si, 0x20
    mov ax, 0x1000
    mov ds, ax
    mov word [cs:sp_x], 0x7E00
    mov [cs:sp_x + 2], bx
    push bx
    mov ebp, f_123
    mov eax, cr0
    or al, 1
    mov cr0, eax
    pop ss
    mov cx, ss
    mov edx, esp
    mov ss, si
    mov esp, 0x7E00
    movzx eax, cx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    PR 0x600D55AA
f_123:
    mov si, 0x20
    mov ss, si
    mov esp, 0x7E00
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ax, 0x10
    mov es, ax
    PR [es:dword 0x3A00C]
    mov dword [es:dword 0x3A00C], 0xCF9B01
    jmp near hr16

case_124:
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
