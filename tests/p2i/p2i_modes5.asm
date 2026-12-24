; p2i_modes5: a waiting interrupt let in by STI in front of each instruction of the ways between the modes. The words demanded are a real Intel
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
; ms_s17 (part S, made by pm47/ms/S/): an interrupt that waits, let in at each instruction of the ways between the modes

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

BITS 16
irq16:
    push eax
    push ebp
    movzx ebp, sp
    mov eax, [bp + 8]
    out DATA_PORT, eax
    movzx eax, word [bp + 12]
    or eax, 0x59000000
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    and word [bp + 12], 0xFDFF
    mov word [bp + 10], 0x1000
    pop ebp
    pop eax
    iret
BITS 32
irq32:
    push eax
    push ebp
    mov ebp, esp
    mov eax, [ss:ebp + 8]
    out DATA_PORT, eax
    movzx eax, word [ss:ebp + 12]
    or eax, 0x3A000000
    out DATA_PORT, eax
    mov eax, [ss:ebp + 16]
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    and dword [ss:ebp + 16], 0xFFFFFDFF
    pop ebp
    pop eax
    iretd
BITS 16
irq_put:
    push ds
    mov ax, 0x2F00
    mov ds, ax
    mov dword [0x28 * 4], 0x10000000 + irq16
    mov word [0x28 * 8], irq32
    mov word [0x28 * 8 + 2], 0x0008
    mov dword [0x28 * 8 + 4], 0x00008E00
    pop ds
    cli
    mov eax, 0x28
    out 0xF4, eax
    mov eax, 2
    out 0xEC, eax
    mov eax, 1
    out 0xE8, eax
    push cx
    mov cx, 40
irq_w:
    loop irq_w
    pop cx
    ret

; ---- 01: interrupt let in by STI in front of « mov cr0, eax »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    sti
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
    sti
    nop
    nop
    cli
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
; ---- 02: interrupt let in by STI in front of « jmp short L1 »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    sti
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
    sti
    nop
    nop
    cli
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
; ---- 03: interrupt let in by STI in front of « mov cx, 0x40 »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short L1_3
L1_3:
    sti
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
    sti
    nop
    nop
    cli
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
; ---- 04: interrupt let in by STI in front of « mov ds, cx »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short L1_4
L1_4:
    mov cx, 0x40
    sti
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
    sti
    nop
    nop
    cli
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
; ---- 05: interrupt let in by STI in front of « mov edx, [0x100] »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short L1_5
L1_5:
    mov cx, 0x40
    mov ds, cx
    sti
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short L2_5
L2_5:
    mov dx, cs
    mov ds, dx
    nop
    sti
    nop
    nop
    cli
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
; ---- 06: interrupt let in by STI in front of « mov eax, cr0 »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short L1_6
L1_6:
    mov cx, 0x40
    mov ds, cx
    mov edx, [0x100]
    sti
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short L2_6
L2_6:
    mov dx, cs
    mov ds, dx
    nop
    sti
    nop
    nop
    cli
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
; ---- 07: interrupt let in by STI in front of « and al, 0xFE »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short L1_7
L1_7:
    mov cx, 0x40
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    sti
    and al, 0xFE
    mov cr0, eax
    jmp short L2_7
L2_7:
    mov dx, cs
    mov ds, dx
    nop
    sti
    nop
    nop
    cli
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
; ---- 08: interrupt let in by STI in front of « mov cr0, eax »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short L1_8
L1_8:
    mov cx, 0x40
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    sti
    mov cr0, eax
    jmp short L2_8
L2_8:
    mov dx, cs
    mov ds, dx
    nop
    sti
    nop
    nop
    cli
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
; ---- 09: interrupt let in by STI in front of « jmp short L2 »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short L1_9
L1_9:
    mov cx, 0x40
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    jmp short L2_9
L2_9:
    mov dx, cs
    mov ds, dx
    nop
    sti
    nop
    nop
    cli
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
; ---- 0a: interrupt let in by STI in front of « mov dx, cs »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short L1_10
L1_10:
    mov cx, 0x40
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short L2_10
L2_10:
    sti
    mov dx, cs
    mov ds, dx
    nop
    sti
    nop
    nop
    cli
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
; ---- 0b: interrupt let in by STI in front of « mov ds, dx »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short L1_11
L1_11:
    mov cx, 0x40
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short L2_11
L2_11:
    mov dx, cs
    sti
    mov ds, dx
    nop
    sti
    nop
    nop
    cli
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
; ---- 0c: interrupt let in by STI in front of « nop »: mov cr0, near, back near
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp short L1_12
L1_12:
    mov cx, 0x40
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp short L2_12
L2_12:
    mov dx, cs
    mov ds, dx
    sti
    nop
    sti
    nop
    nop
    cli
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
; ---- 0d: interrupt let in by STI in front of « mov cr0, eax »: mov cr0, nothing behind, back nothing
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

    call irq_put
    mov eax, cr0
    or al, 1
    sti
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    nop
    sti
    nop
    nop
    cli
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
; ---- 0e: interrupt let in by STI in front of « mov ds, cx »: mov cr0, nothing behind, back nothing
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    sti
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    nop
    sti
    nop
    nop
    cli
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
; ---- 0f: interrupt let in by STI in front of « mov edx, [0x100] »: mov cr0, nothing behind, back nothing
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ds, cx
    sti
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    nop
    sti
    nop
    nop
    cli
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
; ---- 10: interrupt let in by STI in front of « mov eax, cr0 »: mov cr0, nothing behind, back nothing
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    sti
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    nop
    sti
    nop
    nop
    cli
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
; ---- 11: interrupt let in by STI in front of « and al, 0xFE »: mov cr0, nothing behind, back nothing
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    sti
    and al, 0xFE
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    nop
    sti
    nop
    nop
    cli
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
; ---- 12: interrupt let in by STI in front of « mov cr0, eax »: mov cr0, nothing behind, back nothing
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    sti
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    nop
    sti
    nop
    nop
    cli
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
; ---- 13: interrupt let in by STI in front of « mov ds, cx »: mov cr0, nothing behind, back nothing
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    mov ds, cx
    mov edx, [0x100]
    nop
    sti
    nop
    nop
    cli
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
; ---- 14: interrupt let in by STI in front of « mov edx, [0x100] »: mov cr0, nothing behind, back nothing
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ds, cx
    sti
    mov edx, [0x100]
    nop
    sti
    nop
    nop
    cli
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
; ---- 15: interrupt let in by STI in front of « nop »: mov cr0, nothing behind, back nothing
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    mov ds, cx
    mov edx, [0x100]
    sti
    nop
    sti
    nop
    nop
    cli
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
; ---- 16: interrupt let in by STI in front of « mov cr0, eax »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    sti
    mov cr0, eax
    jmp 0x18:L1_22
L1_22:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_22
L2_22:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 17: interrupt let in by STI in front of « jmp 0x18:L1 »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    sti
    jmp 0x18:L1_23
L1_23:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_23
L2_23:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 18: interrupt let in by STI in front of « mov cx, 0x20 »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_24
L1_24:
    sti
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_24
L2_24:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 19: interrupt let in by STI in front of « mov ss, cx »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_25
L1_25:
    mov cx, 0x20
    sti
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_25
L2_25:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 1a: interrupt let in by STI in front of « mov sp, 0x7E00 »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_26
L1_26:
    mov cx, 0x20
    mov ss, cx
    sti
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_26
L2_26:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 1b: interrupt let in by STI in front of « push ax »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_27
L1_27:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    sti
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_27
L2_27:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 1c: interrupt let in by STI in front of « pop ax »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_28
L1_28:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    sti
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_28
L2_28:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 1d: interrupt let in by STI in front of « mov eax, cr0 »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_29
L1_29:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    sti
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_29
L2_29:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 1e: interrupt let in by STI in front of « and al, 0xFE »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_30
L1_30:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    sti
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_30
L2_30:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 1f: interrupt let in by STI in front of « mov cr0, eax »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_31
L1_31:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    sti
    mov cr0, eax
    jmp 0x1000:L2_31
L2_31:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 20: interrupt let in by STI in front of « jmp 0x1000:L2 »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_32
L1_32:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    jmp 0x1000:L2_32
L2_32:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 21: interrupt let in by STI in front of « xor ax, ax »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_33
L1_33:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_33
L2_33:
    sti
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 22: interrupt let in by STI in front of « mov ss, ax »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_34
L1_34:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_34
L2_34:
    xor ax, ax
    sti
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 23: interrupt let in by STI in front of « mov sp, 0x7E00 »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_35
L1_35:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_35
L2_35:
    xor ax, ax
    mov ss, ax
    sti
    mov sp, 0x7E00
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 24: interrupt let in by STI in front of « push ax »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_36
L1_36:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_36
L2_36:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    sti
    push ax
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 25: interrupt let in by STI in front of « pop ax »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_37
L1_37:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_37
L2_37:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    sti
    pop ax
    nop
    sti
    nop
    nop
    cli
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
; ---- 26: interrupt let in by STI in front of « nop »: mov cr0, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:L1_38
L1_38:
    mov cx, 0x20
    mov ss, cx
    mov sp, 0x7E00
    push ax
    pop ax
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_38
L2_38:
    xor ax, ax
    mov ss, ax
    mov sp, 0x7E00
    push ax
    pop ax
    sti
    nop
    sti
    nop
    nop
    cli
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
; ---- 27: interrupt let in by STI in front of « mov cr0, eax »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    sti
    mov cr0, eax
    jmp dword 0x08:L1_39
L1_39:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_39
BITS 16
L3_39:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_39
L2_39:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 28: interrupt let in by STI in front of « jmp dword 0x08:L1 »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    sti
    jmp dword 0x08:L1_40
L1_40:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_40
BITS 16
L3_40:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_40
L2_40:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 29: interrupt let in by STI in front of « mov cx, 0x10 »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:L1_41
L1_41:
BITS 32
    sti
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_41
BITS 16
L3_41:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_41
L2_41:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 2a: interrupt let in by STI in front of « mov ds, cx »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:L1_42
L1_42:
BITS 32
    mov cx, 0x10
    sti
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_42
BITS 16
L3_42:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_42
L2_42:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 2b: interrupt let in by STI in front of « mov edx, [0x40100] »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:L1_43
L1_43:
BITS 32
    mov cx, 0x10
    mov ds, cx
    sti
    mov edx, [0x40100]
    jmp word 0x18:L3_43
BITS 16
L3_43:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_43
L2_43:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 2c: interrupt let in by STI in front of « jmp word 0x18:L3 »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:L1_44
L1_44:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    sti
    jmp word 0x18:L3_44
BITS 16
L3_44:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_44
L2_44:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 2d: interrupt let in by STI in front of « mov eax, cr0 »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:L1_45
L1_45:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_45
BITS 16
L3_45:
    sti
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_45
L2_45:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 2e: interrupt let in by STI in front of « and al, 0xFE »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:L1_46
L1_46:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_46
BITS 16
L3_46:
    mov eax, cr0
    sti
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_46
L2_46:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 2f: interrupt let in by STI in front of « mov cr0, eax »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:L1_47
L1_47:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_47
BITS 16
L3_47:
    mov eax, cr0
    and al, 0xFE
    sti
    mov cr0, eax
    jmp 0x1000:L2_47
L2_47:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 30: interrupt let in by STI in front of « jmp 0x1000:L2 »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:L1_48
L1_48:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_48
BITS 16
L3_48:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    jmp 0x1000:L2_48
L2_48:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 31: interrupt let in by STI in front of « nop »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:L1_49
L1_49:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_49
BITS 16
L3_49:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_49
L2_49:
    sti
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 32: interrupt let in by STI in front of « nop »: mov cr0, far 32, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:L1_50
L1_50:
BITS 32
    mov cx, 0x10
    mov ds, cx
    mov edx, [0x40100]
    jmp word 0x18:L3_50
BITS 16
L3_50:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_50
L2_50:
    nop
    sti
    nop
    sti
    nop
    nop
    cli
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
; ---- 33: interrupt let in by STI in front of « lmsw ax »: lmsw, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    sti
    lmsw ax
    jmp 0x18:L1_51
L1_51:
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_51
L2_51:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 34: interrupt let in by STI in front of « jmp 0x18:L1 »: lmsw, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw ax
    sti
    jmp 0x18:L1_52
L1_52:
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_52
L2_52:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 35: interrupt let in by STI in front of « smsw cx »: lmsw, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw ax
    jmp 0x18:L1_53
L1_53:
    sti
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_53
L2_53:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 36: interrupt let in by STI in front of « mov eax, cr0 »: lmsw, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw ax
    jmp 0x18:L1_54
L1_54:
    smsw cx
    sti
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_54
L2_54:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 37: interrupt let in by STI in front of « and al, 0xFE »: lmsw, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw ax
    jmp 0x18:L1_55
L1_55:
    smsw cx
    mov eax, cr0
    sti
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_55
L2_55:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 38: interrupt let in by STI in front of « mov cr0, eax »: lmsw, far 16, back far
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

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw ax
    jmp 0x18:L1_56
L1_56:
    smsw cx
    mov eax, cr0
    and al, 0xFE
    sti
    mov cr0, eax
    jmp 0x1000:L2_56
L2_56:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 39: interrupt let in by STI in front of « jmp 0x1000:L2 »: lmsw, far 16, back far
case_57:
BITS 16
    PR 0xCA000039
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_58
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw ax
    jmp 0x18:L1_57
L1_57:
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    jmp 0x1000:L2_57
L2_57:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 3a: interrupt let in by STI in front of « nop »: lmsw, far 16, back far
case_58:
BITS 16
    PR 0xCA00003A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_59
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw ax
    jmp 0x18:L1_58
L1_58:
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_58
L2_58:
    sti
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 3b: interrupt let in by STI in front of « nop »: lmsw, far 16, back far
case_59:
BITS 16
    PR 0xCA00003B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_60
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw ax
    jmp 0x18:L1_59
L1_59:
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp 0x1000:L2_59
L2_59:
    nop
    sti
    nop
    sti
    nop
    nop
    cli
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
; ---- 3c: interrupt let in by STI in front of « lmsw [0x510] »: lmsw [m], nothing
case_60:
BITS 16
    PR 0xCA00003C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_61
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    sti
    lmsw [0x510]
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    smsw cx
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 3d: interrupt let in by STI in front of « smsw cx »: lmsw [m], nothing
case_61:
BITS 16
    PR 0xCA00003D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_62
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw [0x510]
    sti
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    smsw cx
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 3e: interrupt let in by STI in front of « mov eax, cr0 »: lmsw [m], nothing
case_62:
BITS 16
    PR 0xCA00003E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_63
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw [0x510]
    smsw cx
    sti
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    smsw cx
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 3f: interrupt let in by STI in front of « and al, 0xFE »: lmsw [m], nothing
case_63:
BITS 16
    PR 0xCA00003F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_64
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw [0x510]
    smsw cx
    mov eax, cr0
    sti
    and al, 0xFE
    mov cr0, eax
    smsw cx
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 40: interrupt let in by STI in front of « mov cr0, eax »: lmsw [m], nothing
case_64:
BITS 16
    PR 0xCA000040
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_65
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw [0x510]
    smsw cx
    mov eax, cr0
    and al, 0xFE
    sti
    mov cr0, eax
    smsw cx
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 41: interrupt let in by STI in front of « smsw cx »: lmsw [m], nothing
case_65:
BITS 16
    PR 0xCA000041
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_66
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw [0x510]
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    smsw cx
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 42: interrupt let in by STI in front of « nop »: lmsw [m], nothing
case_66:
BITS 16
    PR 0xCA000042
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_67
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw [0x510]
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    smsw cx
    sti
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 43: interrupt let in by STI in front of « nop »: lmsw [m], nothing
case_67:
BITS 16
    PR 0xCA000043
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_68
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    lmsw [0x510]
    smsw cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    smsw cx
    nop
    sti
    nop
    sti
    nop
    nop
    cli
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
; ---- 44: interrupt let in by STI in front of « mov ss, si »: mov ss, mov cr0
case_68:
BITS 16
    PR 0xCA000044
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_69
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    sti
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
    sti
    nop
    nop
    cli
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
; ---- 45: interrupt let in by STI in front of « mov cr0, eax »: mov ss, mov cr0
case_69:
BITS 16
    PR 0xCA000045
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_70
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov ss, si
    sti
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
    sti
    nop
    nop
    cli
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
; ---- 46: interrupt let in by STI in front of « nop »: mov ss, mov cr0
case_70:
BITS 16
    PR 0xCA000046
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_71
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov ss, si
    mov cr0, eax
    sti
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
    sti
    nop
    nop
    cli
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
; ---- 47: interrupt let in by STI in front of « mov cx, 0x20 »: mov ss, mov cr0
case_71:
BITS 16
    PR 0xCA000047
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_72
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov ss, si
    mov cr0, eax
    nop
    sti
    mov cx, 0x20
    mov ss, cx
    mov eax, cr0
    and al, 0xFE
    mov ss, cx
    mov cr0, eax
    nop
    mov ss, si
    nop
    sti
    nop
    nop
    cli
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
; ---- 48: interrupt let in by STI in front of « mov ss, cx »: mov ss, mov cr0
case_72:
BITS 16
    PR 0xCA000048
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_73
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov ss, si
    mov cr0, eax
    nop
    mov cx, 0x20
    sti
    mov ss, cx
    mov eax, cr0
    and al, 0xFE
    mov ss, cx
    mov cr0, eax
    nop
    mov ss, si
    nop
    sti
    nop
    nop
    cli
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
; ---- 49: interrupt let in by STI in front of « mov eax, cr0 »: mov ss, mov cr0
case_73:
BITS 16
    PR 0xCA000049
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_74
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov ss, si
    mov cr0, eax
    nop
    mov cx, 0x20
    mov ss, cx
    sti
    mov eax, cr0
    and al, 0xFE
    mov ss, cx
    mov cr0, eax
    nop
    mov ss, si
    nop
    sti
    nop
    nop
    cli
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
; ---- 4a: interrupt let in by STI in front of « and al, 0xFE »: mov ss, mov cr0
case_74:
BITS 16
    PR 0xCA00004A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_75
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov ss, si
    mov cr0, eax
    nop
    mov cx, 0x20
    mov ss, cx
    mov eax, cr0
    sti
    and al, 0xFE
    mov ss, cx
    mov cr0, eax
    nop
    mov ss, si
    nop
    sti
    nop
    nop
    cli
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
; ---- 4b: interrupt let in by STI in front of « mov ss, cx »: mov ss, mov cr0
case_75:
BITS 16
    PR 0xCA00004B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_76
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov ss, si
    mov cr0, eax
    nop
    mov cx, 0x20
    mov ss, cx
    mov eax, cr0
    and al, 0xFE
    sti
    mov ss, cx
    mov cr0, eax
    nop
    mov ss, si
    nop
    sti
    nop
    nop
    cli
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
; ---- 4c: interrupt let in by STI in front of « mov cr0, eax »: mov ss, mov cr0
case_76:
BITS 16
    PR 0xCA00004C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_77
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov ss, si
    mov cr0, eax
    nop
    mov cx, 0x20
    mov ss, cx
    mov eax, cr0
    and al, 0xFE
    mov ss, cx
    sti
    mov cr0, eax
    nop
    mov ss, si
    nop
    sti
    nop
    nop
    cli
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
; ---- 4d: interrupt let in by STI in front of « nop »: mov ss, mov cr0
case_77:
BITS 16
    PR 0xCA00004D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_78
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov ss, si
    mov cr0, eax
    nop
    mov cx, 0x20
    mov ss, cx
    mov eax, cr0
    and al, 0xFE
    mov ss, cx
    mov cr0, eax
    sti
    nop
    mov ss, si
    nop
    sti
    nop
    nop
    cli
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
; ---- 4e: interrupt let in by STI in front of « mov ss, si »: mov ss, mov cr0
case_78:
BITS 16
    PR 0xCA00004E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_79
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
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
    sti
    mov ss, si
    nop
    sti
    nop
    nop
    cli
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
; ---- 4f: interrupt let in by STI in front of « nop »: mov ss, mov cr0
case_79:
BITS 16
    PR 0xCA00004F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_80
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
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
    sti
    nop
    sti
    nop
    nop
    cli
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
; ---- 50: interrupt let in by STI in front of « mov cr0, eax »: retf, iret
case_80:
BITS 16
    PR 0xCA000050
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_81
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    sti
    mov cr0, eax
    push word 0x18
    push word L1_80
    retf
L1_80:
    pushf
    push word 0x1000
    push word L2_80
    iret
L2_80:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_80
    iret
L3_80:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 51: interrupt let in by STI in front of « push word 0x18 »: retf, iret
case_81:
BITS 16
    PR 0xCA000051
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_82
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    sti
    push word 0x18
    push word L1_81
    retf
L1_81:
    pushf
    push word 0x1000
    push word L2_81
    iret
L2_81:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_81
    iret
L3_81:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 52: interrupt let in by STI in front of « push word L1 »: retf, iret
case_82:
BITS 16
    PR 0xCA000052
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_83
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    sti
    push word L1_82
    retf
L1_82:
    pushf
    push word 0x1000
    push word L2_82
    iret
L2_82:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_82
    iret
L3_82:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 53: interrupt let in by STI in front of « retf »: retf, iret
case_83:
BITS 16
    PR 0xCA000053
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_84
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_83
    sti
    retf
L1_83:
    pushf
    push word 0x1000
    push word L2_83
    iret
L2_83:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_83
    iret
L3_83:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 54: interrupt let in by STI in front of « pushf »: retf, iret
case_84:
BITS 16
    PR 0xCA000054
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_85
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_84
    retf
L1_84:
    sti
    pushf
    push word 0x1000
    push word L2_84
    iret
L2_84:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_84
    iret
L3_84:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 55: interrupt let in by STI in front of « push word 0x1000 »: retf, iret
case_85:
BITS 16
    PR 0xCA000055
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_86
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_85
    retf
L1_85:
    pushf
    sti
    push word 0x1000
    push word L2_85
    iret
L2_85:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_85
    iret
L3_85:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 56: interrupt let in by STI in front of « push word L2 »: retf, iret
case_86:
BITS 16
    PR 0xCA000056
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_87
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_86
    retf
L1_86:
    pushf
    push word 0x1000
    sti
    push word L2_86
    iret
L2_86:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_86
    iret
L3_86:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 57: interrupt let in by STI in front of « iret »: retf, iret
case_87:
BITS 16
    PR 0xCA000057
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_88
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_87
    retf
L1_87:
    pushf
    push word 0x1000
    push word L2_87
    sti
    iret
L2_87:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_87
    iret
L3_87:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 58: interrupt let in by STI in front of « mov eax, cr0 »: retf, iret
case_88:
BITS 16
    PR 0xCA000058
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_89
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_88
    retf
L1_88:
    pushf
    push word 0x1000
    push word L2_88
    iret
L2_88:
    sti
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_88
    iret
L3_88:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 59: interrupt let in by STI in front of « and al, 0xFE »: retf, iret
case_89:
BITS 16
    PR 0xCA000059
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_90
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_89
    retf
L1_89:
    pushf
    push word 0x1000
    push word L2_89
    iret
L2_89:
    mov eax, cr0
    sti
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_89
    iret
L3_89:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 5a: interrupt let in by STI in front of « mov cr0, eax »: retf, iret
case_90:
BITS 16
    PR 0xCA00005A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_91
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_90
    retf
L1_90:
    pushf
    push word 0x1000
    push word L2_90
    iret
L2_90:
    mov eax, cr0
    and al, 0xFE
    sti
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_90
    iret
L3_90:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 5b: interrupt let in by STI in front of « pushf »: retf, iret
case_91:
BITS 16
    PR 0xCA00005B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_92
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_91
    retf
L1_91:
    pushf
    push word 0x1000
    push word L2_91
    iret
L2_91:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    pushf
    push word 0x1000
    push word L3_91
    iret
L3_91:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 5c: interrupt let in by STI in front of « push word 0x1000 »: retf, iret
case_92:
BITS 16
    PR 0xCA00005C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_93
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_92
    retf
L1_92:
    pushf
    push word 0x1000
    push word L2_92
    iret
L2_92:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    sti
    push word 0x1000
    push word L3_92
    iret
L3_92:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 5d: interrupt let in by STI in front of « push word L3 »: retf, iret
case_93:
BITS 16
    PR 0xCA00005D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_94
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_93
    retf
L1_93:
    pushf
    push word 0x1000
    push word L2_93
    iret
L2_93:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    sti
    push word L3_93
    iret
L3_93:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 5e: interrupt let in by STI in front of « iret »: retf, iret
case_94:
BITS 16
    PR 0xCA00005E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_95
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_94
    retf
L1_94:
    pushf
    push word 0x1000
    push word L2_94
    iret
L2_94:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_94
    sti
    iret
L3_94:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 5f: interrupt let in by STI in front of « nop »: retf, iret
case_95:
BITS 16
    PR 0xCA00005F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_96
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_95
    retf
L1_95:
    pushf
    push word 0x1000
    push word L2_95
    iret
L2_95:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_95
    iret
L3_95:
    sti
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 60: interrupt let in by STI in front of « nop »: retf, iret
case_96:
BITS 16
    PR 0xCA000060
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_97
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    push word 0x18
    push word L1_96
    retf
L1_96:
    pushf
    push word 0x1000
    push word L2_96
    iret
L2_96:
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    pushf
    push word 0x1000
    push word L3_96
    iret
L3_96:
    nop
    sti
    nop
    sti
    nop
    nop
    cli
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
; ---- 61: interrupt let in by STI in front of « mov cr0, eax »: int 21 in protected mode and in real mode
case_97:
BITS 16
    PR 0xCA000061
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_98
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    sti
    mov cr0, eax
    mov ebp, L1_97
    int 0x21
L1_97:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_97
    int 0x21
L2_97:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 62: interrupt let in by STI in front of « mov ebp, L1 »: int 21 in protected mode and in real mode
case_98:
BITS 16
    PR 0xCA000062
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_99
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    sti
    mov ebp, L1_98
    int 0x21
L1_98:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_98
    int 0x21
L2_98:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 63: interrupt let in by STI in front of « int 0x21 »: int 21 in protected mode and in real mode
case_99:
BITS 16
    PR 0xCA000063
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_100
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ebp, L1_99
    sti
    int 0x21
L1_99:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_99
    int 0x21
L2_99:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 64: interrupt let in by STI in front of « nop »: int 21 in protected mode and in real mode
case_100:
BITS 16
    PR 0xCA000064
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_101
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ebp, L1_100
    int 0x21
L1_100:
    sti
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_100
    int 0x21
L2_100:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 65: interrupt let in by STI in front of « mov eax, cr0 »: int 21 in protected mode and in real mode
case_101:
BITS 16
    PR 0xCA000065
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_102
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ebp, L1_101
    int 0x21
L1_101:
    nop
    sti
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_101
    int 0x21
L2_101:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 66: interrupt let in by STI in front of « and al, 0xFE »: int 21 in protected mode and in real mode
case_102:
BITS 16
    PR 0xCA000066
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_103
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ebp, L1_102
    int 0x21
L1_102:
    nop
    mov eax, cr0
    sti
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_102
    int 0x21
L2_102:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 67: interrupt let in by STI in front of « mov cr0, eax »: int 21 in protected mode and in real mode
case_103:
BITS 16
    PR 0xCA000067
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_104
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ebp, L1_103
    int 0x21
L1_103:
    nop
    mov eax, cr0
    and al, 0xFE
    sti
    mov cr0, eax
    nop
    mov ebp, L2_103
    int 0x21
L2_103:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 68: interrupt let in by STI in front of « nop »: int 21 in protected mode and in real mode
case_104:
BITS 16
    PR 0xCA000068
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_105
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ebp, L1_104
    int 0x21
L1_104:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    nop
    mov ebp, L2_104
    int 0x21
L2_104:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 69: interrupt let in by STI in front of « mov ebp, L2 »: int 21 in protected mode and in real mode
case_105:
BITS 16
    PR 0xCA000069
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_106
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ebp, L1_105
    int 0x21
L1_105:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    sti
    mov ebp, L2_105
    int 0x21
L2_105:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 6a: interrupt let in by STI in front of « int 0x21 »: int 21 in protected mode and in real mode
case_106:
BITS 16
    PR 0xCA00006A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_107
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ebp, L1_106
    int 0x21
L1_106:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_106
    sti
    int 0x21
L2_106:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 6b: interrupt let in by STI in front of « nop »: int 21 in protected mode and in real mode
case_107:
BITS 16
    PR 0xCA00006B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_108
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ebp, L1_107
    int 0x21
L1_107:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_107
    int 0x21
L2_107:
    sti
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 6c: interrupt let in by STI in front of « nop »: int 21 in protected mode and in real mode
case_108:
BITS 16
    PR 0xCA00006C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_109
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    mov ebp, L1_108
    int 0x21
L1_108:
    nop
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    nop
    mov ebp, L2_108
    int 0x21
L2_108:
    nop
    sti
    nop
    sti
    nop
    nop
    cli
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
; ---- 6d: interrupt let in by STI in front of « mov cr0, eax »: call far, a far call back
case_109:
BITS 16
    PR 0xCA00006D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_110
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    sti
    mov cr0, eax
    call 0x18:L1_109
L1_109:
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_109
L2_109:
    pop dx
    pop cx
    nop
    sti
    nop
    nop
    cli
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
; ---- 6e: interrupt let in by STI in front of « call 0x18:L1 »: call far, a far call back
case_110:
BITS 16
    PR 0xCA00006E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_111
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    sti
    call 0x18:L1_110
L1_110:
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_110
L2_110:
    pop dx
    pop cx
    nop
    sti
    nop
    nop
    cli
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
; ---- 6f: interrupt let in by STI in front of « pop dx »: call far, a far call back
case_111:
BITS 16
    PR 0xCA00006F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_112
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x18:L1_111
L1_111:
    sti
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_111
L2_111:
    pop dx
    pop cx
    nop
    sti
    nop
    nop
    cli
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
; ---- 70: interrupt let in by STI in front of « pop cx »: call far, a far call back
case_112:
BITS 16
    PR 0xCA000070
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_113
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x18:L1_112
L1_112:
    pop dx
    sti
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_112
L2_112:
    pop dx
    pop cx
    nop
    sti
    nop
    nop
    cli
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
; ---- 71: interrupt let in by STI in front of « mov eax, cr0 »: call far, a far call back
case_113:
BITS 16
    PR 0xCA000071
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_114
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x18:L1_113
L1_113:
    pop dx
    pop cx
    sti
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_113
L2_113:
    pop dx
    pop cx
    nop
    sti
    nop
    nop
    cli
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
; ---- 72: interrupt let in by STI in front of « and al, 0xFE »: call far, a far call back
case_114:
BITS 16
    PR 0xCA000072
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_115
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x18:L1_114
L1_114:
    pop dx
    pop cx
    mov eax, cr0
    sti
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_114
L2_114:
    pop dx
    pop cx
    nop
    sti
    nop
    nop
    cli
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
; ---- 73: interrupt let in by STI in front of « mov cr0, eax »: call far, a far call back
case_115:
BITS 16
    PR 0xCA000073
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_116
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x18:L1_115
L1_115:
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    sti
    mov cr0, eax
    call 0x1000:L2_115
L2_115:
    pop dx
    pop cx
    nop
    sti
    nop
    nop
    cli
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
; ---- 74: interrupt let in by STI in front of « call 0x1000:L2 »: call far, a far call back
case_116:
BITS 16
    PR 0xCA000074
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_117
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x18:L1_116
L1_116:
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    sti
    call 0x1000:L2_116
L2_116:
    pop dx
    pop cx
    nop
    sti
    nop
    nop
    cli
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
; ---- 75: interrupt let in by STI in front of « pop dx »: call far, a far call back
case_117:
BITS 16
    PR 0xCA000075
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_118
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x18:L1_117
L1_117:
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_117
L2_117:
    sti
    pop dx
    pop cx
    nop
    sti
    nop
    nop
    cli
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
; ---- 76: interrupt let in by STI in front of « pop cx »: call far, a far call back
case_118:
BITS 16
    PR 0xCA000076
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_119
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x18:L1_118
L1_118:
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_118
L2_118:
    pop dx
    sti
    pop cx
    nop
    sti
    nop
    nop
    cli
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
; ---- 77: interrupt let in by STI in front of « nop »: call far, a far call back
case_119:
BITS 16
    PR 0xCA000077
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_120
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or al, 1
    mov cr0, eax
    call 0x18:L1_119
L1_119:
    pop dx
    pop cx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    call 0x1000:L2_119
L2_119:
    pop dx
    pop cx
    sti
    nop
    sti
    nop
    nop
    cli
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
; ---- 78: interrupt let in by STI in front of « mov cr0, eax »: PE and PG at once, back at once
case_120:
BITS 16
    PR 0xCA000078
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_121
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or eax, 0x80000001
    sti
    mov cr0, eax
    jmp 0x18:L1_120
L1_120:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:L2_120
L2_120:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 79: interrupt let in by STI in front of « jmp 0x18:L1 »: PE and PG at once, back at once
case_121:
BITS 16
    PR 0xCA000079
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_122
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    sti
    jmp 0x18:L1_121
L1_121:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:L2_121
L2_121:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 7a: interrupt let in by STI in front of « mov eax, cr0 »: PE and PG at once, back at once
case_122:
BITS 16
    PR 0xCA00007A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_123
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    jmp 0x18:L1_122
L1_122:
    sti
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:L2_122
L2_122:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 7b: interrupt let in by STI in front of « and eax, 0x7FFFFFFE »: PE and PG at once, back at once
case_123:
BITS 16
    PR 0xCA00007B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_124
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    jmp 0x18:L1_123
L1_123:
    mov eax, cr0
    sti
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:L2_123
L2_123:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 7c: interrupt let in by STI in front of « mov cr0, eax »: PE and PG at once, back at once
case_124:
BITS 16
    PR 0xCA00007C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_125
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    jmp 0x18:L1_124
L1_124:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    sti
    mov cr0, eax
    jmp 0x1000:L2_124
L2_124:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 7d: interrupt let in by STI in front of « jmp 0x1000:L2 »: PE and PG at once, back at once
case_125:
BITS 16
    PR 0xCA00007D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_126
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    jmp 0x18:L1_125
L1_125:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    sti
    jmp 0x1000:L2_125
L2_125:
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 7e: interrupt let in by STI in front of « nop »: PE and PG at once, back at once
case_126:
BITS 16
    PR 0xCA00007E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_127
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    jmp 0x18:L1_126
L1_126:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:L2_126
L2_126:
    sti
    nop
    nop
    sti
    nop
    nop
    cli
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
; ---- 7f: interrupt let in by STI in front of « nop »: PE and PG at once, back at once
case_127:
BITS 16
    PR 0xCA00007F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_128
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [0x510], 0x0011
    mov cx, 0x40
    mov esi, 0
    mov edi, 0x600
    mov edx, 0

    call irq_put
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    jmp 0x18:L1_127
L1_127:
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:L2_127
L2_127:
    nop
    sti
    nop
    sti
    nop
    nop
    cli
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

case_128:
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
