; p2i_modes8: random ways between the modes with loads of the segment registers, far transfers, strings and faults. The words demanded are a real
; Intel processor's (i5, /dev/kvm).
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
; ms_r003 (part S, made by pm47/ms/S/): random sequences across the modes, seed 3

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

r_sum:                                       ; the windows' words summed: a word a window (FS = any: saved)
    push ds
    push es
    push fs
    pushad
    cli
    mov eax, cr0
    mov [cs:r_cr0], eax
    push cs
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x18:r_s1
r_s1:
    mov ax, 0x10
    mov ds, ax
    mov esi, CODE_BASE + r_tab
r_s2:
    mov edi, [esi]
    add esi, 4
    test edi, edi
    jz short r_s4
    mov cx, 16
    xor edx, edx
r_s3:
    rol edx, 3
    add edx, [edi]
    add edi, 4
    loop r_s3
    mov eax, edx
    out DATA_PORT, eax
    jmp short r_s2
r_s4:
    jmp short r_s5
r_s5:
    ret
r_cr0:  dd 0
align 4
r_tab:  dd 0x40000, 0x40FE0, 0x41FE0, 0x42000, 0x48000, 0x4FFE0, 0x50000, 0x51000, 0x60000, 0x3FFE0, 0x6000, 0x6040, 0

lm_x: dw 0
lss_x: dd 0, 0

; ---- 01: random, seed 3, case 1
case_1:
BITS 16
    PR 0xCA000001
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_2
    xor ax, ax
    mov ds, ax
    call dual_put
align 16
    mov ebp, 0xFFFF0000 + (l1_1 - $$)
    mov al, [fs:dword 0x50009]
    mov [fs:dword 0x50009], dl
    out DATA_PORT, eax
l1_1:
    mov eax, cr3
    mov cr3, eax
    times 1 nop
    o32 lgdt [cs:gdtr_x]
    mov ebp, 0xFFFF0000 + (l1_2 - $$)
    mov ecx, 0xE6EA28D
    mov ebx, 0xC64995D4
    mov ax, [gs:ebx+ecx*4]
    mov [gs:ebx+ecx*4], dx
    out DATA_PORT, eax
l1_2:
    mov ebp, 0xFFFF0000 + (l1_3 - $$)
    mov esi, 0x50037
    xchg [fs:esi], ax
    out DATA_PORT, eax
l1_3:
    times 1 nop
    mov ebp, 0xFFFF0000 + (l1_4 - $$)
    mov ebx, 0xDDABC3A5
    mov esi, 0x9D994F52
    xchg [gs:ebx+esi+0x84BFED2D], eax
    out DATA_PORT, eax
l1_4:
    pusha
    mov dx, ax
    popa
    push dword 0x55AA4000
    o32 pop fs
    mov ebp, 0xFFFF0000 + (l1_5 - $$)
    mov bx, 0xFF87
    times 3 nop
    mov [fs:bx+0x7D], dl
l1_5:
    times 4 nop
    mov ebp, 0xFFFF0000 + (l1_6 - $$)
    cld
    mov esi, 0x600F
    mov edi, 0x42009
    mov ecx, 0x2
    a32 lodsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l1_6:
    imul edx, edx, 0x01000193
    aam
    mov dx, 0x0
    mov ss, dx
    mov esp, 0x7E00
    mov ebp, 0xFFFF0000 + (l1_7 - $$)
    mov esi, 0x5100D
    cmp ax, [es:esi]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l1_7:
    times 5 nop
    push word 0x3FF0
    push word 0x1234
    mov bx, sp
    lds bx, [ss:bx]
    pop edx
    mov dx, 0x0
    mov ss, dx
    mov esp, 0x7E00
align 16
    mov ebp, 0xFFFF0000 + (l1_8 - $$)
    cld
    mov esi, 0x2111
    mov edi, 0x41002
    mov ecx, 0x1
    a32 movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l1_8:
    times 5 nop
    push word 0x4000
    pop ds
    times 3 nop
    push dword 0x55AA0600
    o32 pop fs
    times 1 nop
    push eax
    push edx
    pop eax
    pop edx
align 16
    push ds
    pop dx
    mov ax, ds
    movzx eax, ax
    out DATA_PORT, eax
    mov dx, 0x0
    mov ss, dx
    mov esp, 0x7E00
    mov ebp, 0xFFFF0000 + (l1_9 - $$)
    mov bx, 0xFFD0
    mov ax, [ds:bx+0x42]
    out DATA_PORT, eax
l1_9:
    push dword 0x55AA4000
    o32 pop ds
    smsw ax
    or al, 1
    lmsw ax
    push dword 0x170
    push dword l1_10
    o32 retf
l1_10:
    mov ebp, 0xFFFF0000 + (l1_11 - $$)
    mov ebx, 0x41FAB
    mov eax, [es:ebx+0x5C]
    out DATA_PORT, eax
l1_11:
    times 6 nop
    mov ebp, 0xFFFF0000 + (l1_12 - $$)
    mov ebx, 0x50000
    mov al, [gs:ebx]
    out DATA_PORT, eax
l1_12:
    mov cx, 0xC8
    mov ds, cx
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_1
z_1:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 02: random, seed 3, case 2
case_2:
BITS 16
    PR 0xCA000002
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_3
    xor ax, ax
    mov ds, ax
    call dual_put
    times 6 nop
    push ax
    push dx
    pop ax
    pop dx
    times 4 nop
    mov ebp, 0xFFFF0000 + (l2_1 - $$)
    cld
    mov esi, 0x40005
    mov edi, 0x50000
    mov ecx, 0xC
    db 0x64
    a32 movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l2_1:
    mov ebp, 0xFFFF0000 + (l2_2 - $$)
    mov ecx, 0xDC2ECB4
    mov ebx, 0xC8F85D3F
    cmp al, [es:ebx+ecx*4]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l2_2:
align 16
    mov ebp, 0xFFFF0000 + (l2_3 - $$)
    mov ebx, 0x6A288902
    mov esi, 0x382AE4
    times 5 nop
    mov al, [ds:ebx+esi+0x95A44C21]
    out DATA_PORT, eax
l2_3:
    times 1 nop
    mov ebp, 0xFFFF0000 + (l2_4 - $$)
    cmp al, [es:dword 0x40043]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l2_4:
    mov ebx, cr0
    or ebx, 0x1
    mov cr0, ebx
    push ax
    push dx
    pop ax
    pop dx
    times 1 nop
    push word 0xB8
    pop gs
    times 1 nop
    push word 0xC8
    mov bx, sp
    mov fs, [ss:bx]
    pop bx
    mov edi, cr0
    and edi, 0x7FFFFFFE
    mov cr0, edi
    push dword 0x1000
    push dword l2_6
    o32 retf
l2_6:
align 16
    push word 0x37C4
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
align 16
    push word 0x3FF0
    mov bx, sp
    mov es, [ss:bx]
    pop bx
    mov word [cs:lm_x], 0x11
align 16
    lmsw [cs:lm_x]
    jmp dword 0x28:l2_7
l2_7:
    times 5 nop
    mov cx, 0x60
    times 5 nop
    mov es, cx
    times 5 nop
    push word 0xC0
    push word 0x1234
    mov bx, sp
    lgs bx, [ss:bx]
    pop edx
    times 4 nop
    mov edi, cr0
    and edi, 0x7FFFFFFE
    times 5 nop
    mov cr0, edi
    jmp dword 0x1000:l2_8
l2_8:
    smsw ax
    or al, 1
    lmsw ax
    jmp short l2_9
l2_9:
    imul edx, edx, 0x01000193
    aam
    o32 lgdt [cs:gdtr_x]
    times 5 nop
    mov dx, 0x58
    mov ss, dx
    mov esp, 0x7E00
    times 4 nop
    mov ebp, 0xFFFF0000 + (l2_10 - $$)
    mov ecx, 0x7F80A4B
    mov ebx, 0xE01FD6E2
align 16
    mov byte [gs:ebx+ecx*4], 0xC4
l2_10:
    mov ebp, 0xFFFF0000 + (l2_11 - $$)
    mov ebx, 0x5
    times 3 nop
    add [gs:ebx], dl
l2_11:
    times 4 nop
    mov ebp, 0xFFFF0000 + (l2_12 - $$)
    mov ecx, 0x3DBF636
    mov ebx, 0xF094A72A
    times 5 nop
    mov [ds:ebx+ecx*4], dl
    mov al, [ds:ebx+ecx*4]
    out DATA_PORT, eax
l2_12:
    mov ebp, 0xFFFF0000 + (l2_13 - $$)
    mov ebx, 0x75476CDF
    mov esi, 0xAC7DB4DC
    times 6 nop
    cmp ax, [fs:ebx+esi+0xDE3AFE42]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l2_13:
    mov ebp, 0xFFFF0000 + (l2_14 - $$)
    mov edi, 0xFFFC6049
    imul edx, edx, 0x01000193
    aam
    xchg [es:edi], eax
    out DATA_PORT, eax
l2_14:
    mov dx, 0x140
    mov ss, dx
    mov esp, 0x7E00
    mov ebp, 0xFFFF0000 + (l2_15 - $$)
    mov esi, 0x11
align 16
    add [gs:esi], edx
l2_15:
    mov ebp, 0xFFFF0000 + (l2_16 - $$)
    mov ebx, 0x42004
    times 2 nop
    mov byte [ds:ebx], 0xD8
l2_16:
    push word 0x58
    push dword 0x12345678
    o32 lfs ebx, [esp]
    pop edx
    pop dx
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_2
z_2:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 03: random, seed 3, case 3
case_3:
BITS 16
    PR 0xCA000003
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_4
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0xFFFF0000 + (l3_1 - $$)
    cld
    mov esi, 0x40057
    mov edi, 0x4004B
    mov ecx, 0x2
    times 5 nop
    a32 rep stosd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l3_1:
    mov cx, 0x4200
    times 1 nop
    mov ds, cx
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l3_2 - $$)
    cld
    mov esi, 0xF014
    mov edi, 0x40043
    mov ecx, 0x3
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l3_2:
    times 2 nop
    mov ebp, 0xFFFF0000 + (l3_3 - $$)
    mov ebx, 0x4C941FA6
    mov esi, 0x86CC3840
    times 6 nop
    mov al, [es:ebx+esi+0x2CA4A82D]
    out DATA_PORT, eax
l3_3:
    mov ebp, 0xFFFF0000 + (l3_4 - $$)
    mov esi, 0x41004
    imul edx, edx, 0x01000193
    aam
    mov ax, [gs:esi]
    mov [gs:esi], dx
    out DATA_PORT, eax
l3_4:
    times 7 nop
    mov ebp, 0xFFFF0000 + (l3_5 - $$)
    mov ebx, 0x6004
    add [gs:ebx], edx
l3_5:
    mov edi, cr0
    or edi, 0x80000001
    mov cr0, edi
    jmp short l3_6
l3_6:
    mov eax, cr3
    mov cr3, eax
    mov ebp, 0xFFFF0000 + (l3_7 - $$)
    mov edi, 0x41002
    movzx eax, word [gs:edi]
    out DATA_PORT, eax
l3_7:
    mov ebp, 0xFFFF0000 + (l3_8 - $$)
    cld
    mov esi, 0xE013
    mov edi, 0x4FFF3
    mov ecx, 0x5
    a32 movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l3_8:
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov dword [cs:l3_9_m], 0x10000000 + l3_9
    jmp far [cs:l3_9_m]
l3_9_m: dd 0
l3_9:
    mov ebp, 0xFFFF0000 + (l3_10 - $$)
    mov ebx, 0xD93375E1
    mov esi, 0x6B3905D4
    mov al, [es:ebx+esi+0xBB93E44C]
    out DATA_PORT, eax
l3_10:
    push ax
    push dx
    pop ax
    pop dx
    mov ebx, cr0
    or ebx, 0x1
    times 1 nop
    mov cr0, ebx
    pushf
    push word 0x18
    push word l3_11
    iret
l3_11:
    mov ebp, 0xFFFF0000 + (l3_12 - $$)
    cld
    mov esi, 0xE006
    mov edi, 0x50010
    mov ecx, 0xC
    a32 rep stosw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l3_12:
    push dword 0x55AA0040
    o32 pop fs
    imul edx, edx, 0x01000193
    aam
    mov dx, 0x20
    mov ss, dx
    mov esp, 0x7E00
    times 5 nop
    push word 0x50
    mov bx, sp
    mov gs, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l3_13 - $$)
    mov ebx, 0xDF9F
    mov al, [ds:ebx+0x71]
    out DATA_PORT, eax
l3_13:
    mov ebp, 0xFFFF0000 + (l3_14 - $$)
    mov ecx, 0xBEC0D25
    mov ebx, 0xD054DB80
    mov [es:ebx+ecx*4], dl
l3_14:
    times 2 nop
    mov ebp, 0xFFFF0000 + (l3_15 - $$)
    cld
    mov esi, 0xD
    mov edi, 0x4800F
    mov ecx, 0xC
    imul edx, edx, 0x01000193
    aam
    db 0x64
    a32 movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l3_15:
    o32 lidt [cs:dualr]
    push word 0x20
    push word 0x1234
    mov bx, sp
    lfs bx, [ss:bx]
    pop edx
    mov ebp, 0xFFFF0000 + (l3_16 - $$)
    mov ebx, 0xFCA
    cmp ax, [gs:ebx+0x45]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l3_16:
    mov ebp, 0xFFFF0000 + (l3_17 - $$)
    int 0x21
l3_17:
    times 3 nop
    mov ebp, 0xFFFF0000 + (l3_18 - $$)
    mov edi, 0xFFFC6005
    inc byte [gs:edi]
l3_18:
    mov ebp, 0xFFFF0000 + (l3_19 - $$)
    cld
    mov esi, 0xDFFC
    mov edi, 0x40FF3
    mov ecx, 0x5
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l3_19:
    times 1 nop
    mov ebp, 0xFFFF0000 + (l3_20 - $$)
    mov bx, 0xDF92
align 16
    mov al, [ds:bx+0x94]
    out DATA_PORT, eax
l3_20:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_3
z_3:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 04: random, seed 3, case 4
case_4:
BITS 16
    PR 0xCA000004
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_5
    xor ax, ax
    mov ds, ax
    call dual_put
    push word 0x4000
    push word 0x1234
    mov bx, sp
    lds bx, [ss:bx]
    pop edx
    mov edx, cr0
    or edx, 0x1
    mov cr0, edx
    call 0x18:l4_1
l4_1:
    pop edx
    mov ebp, 0xFFFF0000 + (l4_2 - $$)
    movzx eax, byte [ds:dword 0x10021]
    out DATA_PORT, eax
l4_2:
    mov ebp, 0xFFFF0000 + (l4_3 - $$)
    cld
    mov esi, 0x200B
    mov edi, 0x50004
    mov ecx, 0x9
    a32 rep stosb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l4_3:
    mov ebp, 0xFFFF0000 + (l4_4 - $$)
    cld
    mov esi, 0xFFFFFFFB
    mov edi, 0x41013
    mov ecx, 0x3
    a32 rep stosd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l4_4:
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    times 7 nop
    mov ebp, 0xFFFF0000 + (l4_5 - $$)
    mov ecx, 0x9A66FAA
    mov ebx, 0xD96A419A
    cmp al, [fs:ebx+ecx*4]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l4_5:
    mov ebp, 0xFFFF0000 + (l4_6 - $$)
    cld
    mov esi, 0x42
    mov edi, 0x40051
    mov ecx, 0x2
align 16
    a32 stosw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l4_6:
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    times 4 nop
    mov ebp, 0x1234
    enter 4, 0
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    smsw ax
    lmsw ax
    mov ebp, 0xFFFF0000 + (l4_7 - $$)
    cld
    mov esi, 0x100B
    mov edi, 0x51016
    mov ecx, 0x3
    a32 stosd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l4_7:
    push fs
    pop dx
    mov ax, fs
    movzx eax, ax
    out DATA_PORT, eax
    times 3 nop
    push word 0xD0
    pop es
    mov edi, cr0
    and edi, 0x7FFFFFFE
    times 6 nop
    mov cr0, edi
    jmp short l4_8
l4_8:
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    mov dx, 0x4000
    times 1 nop
    mov ss, dx
    mov esp, 0x7E00
    times 1 nop
    mov ebp, 0xFFFF0000 + (l4_9 - $$)
    mov edi, 0x41007
    mov eax, [fs:edi]
    out DATA_PORT, eax
l4_9:
    times 7 nop
    mov ebp, 0xFFFF0000 + (l4_10 - $$)
    mov ebx, 0x5922D9CB
    mov esi, 0x4A0582F3
    cmp eax, [gs:ebx+esi+0x5CDC2353]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l4_10:
    push eax
    push edx
    pop eax
    pop edx
    call l4_11
    jmp short l4_12
l4_11:
    add dx, 0x1111
    ret
l4_12:
    mov ebp, 0xFFFF0000 + (l4_13 - $$)
    int 0x21
l4_13:
    times 2 nop
    mov word [cs:lm_x], 0x11
    lmsw [cs:lm_x]
    jmp dword 0x18:l4_14
l4_14:
    mov ebp, 0xFFFF0000 + (l4_15 - $$)
    mov edi, 0x5000D
    mov [fs:edi], dx
l4_15:
    imul edx, edx, 0x01000193
    aam
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    mov cr0, ecx
    jmp 0x1000:l4_16
l4_16:
    mov ebp, 0xFFFF0000 + (l4_17 - $$)
    mov bx, 0xF8E
align 16
    xchg [es:bx+0x80], eax
    out DATA_PORT, eax
l4_17:
    mov ebp, 0xFFFF0000 + (l4_18 - $$)
    mov edi, 0x50007
    mov eax, [gs:edi]
    mov [gs:edi], edx
    out DATA_PORT, eax
l4_18:
    pusha
    mov dx, ax
    popa
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_4
z_4:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 05: random, seed 3, case 5
case_5:
BITS 16
    PR 0xCA000005
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_6
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0x1234
    enter 4, 0
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    times 6 nop
    smsw ax
    or al, 1
    lmsw ax
    pushfd
    push dword 0x18
    push dword l5_1
    o32 iret
l5_1:
    mov ebp, 0xFFFF0000 + (l5_2 - $$)
    mov ebx, 0x7435607B
    mov esi, 0x6709EE12
    imul edx, edx, 0x01000193
    aam
    mov [ds:ebx+esi+0x24C6B181], edx
l5_2:
    mov ebp, 0xFFFF0000 + (l5_3 - $$)
    mov ecx, 0xF6B7EE2
    mov ebx, 0xC257048D
    inc word [ds:ebx+ecx*4]
l5_3:
    mov edi, cr0
    and edi, 0x7FFFFFFE
align 16
    mov cr0, edi
    jmp dword 0x1000:l5_4
l5_4:
    push dword 0x55AA4000
    o32 pop gs
    times 6 nop
    mov ebp, 0xFFFF0000 + (l5_5 - $$)
    cld
    mov esi, 0x50037
    mov edi, 0x5000C
    mov ecx, 0x3
    times 7 nop
    a32 movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l5_5:
    mov ebx, cr0
    or ebx, 0x1
    mov cr0, ebx
    jmp dword 0x18:l5_6
l5_6:
    mov edx, cr0
    and edx, 0x7FFFFFFE
    xchg ebx, ebp
    xchg ebx, ebp
    mov cr0, edx
    pushfd
    push dword 0x1000
    push dword l5_7
    o32 iret
l5_7:
    mov ebp, 0xFFFF0000 + (l5_8 - $$)
    mov edi, 0x10027
    mov ax, [gs:edi]
    out DATA_PORT, eax
l5_8:
    mov eax, cr0
    mov cr0, eax
    smsw ax
    or al, 1
    times 4 nop
    lmsw ax
    call 0x1000:l5_9
l5_9:
    add sp, 4
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
align 16
    mov cx, 0x68
    mov gs, cx
    push ax
    push dx
    pop ax
    pop dx
align 16
    mov ebp, 0xFFFF0000 + (l5_10 - $$)
    mov byte [es:dword 0x42007], 0x7E
l5_10:
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp short l5_11
l5_11:
    call l5_12
    jmp short l5_13
l5_12:
    add dx, 0x1111
    ret
l5_13:
    times 5 nop
    mov ebp, 0xFFFF0000 + (l5_14 - $$)
    int 0x21
l5_14:
    times 3 nop
    mov ebp, 0xFFFF0000 + (l5_15 - $$)
    mov esi, 0x4FFFF
    times 4 nop
    mov eax, [ds:esi]
    out DATA_PORT, eax
l5_15:
    times 2 nop
    push word 0x148
    push word 0x1234
    mov bx, sp
    les bx, [ss:bx]
    pop edx
    times 4 nop
    mov ebp, 0xFFFF0000 + (l5_16 - $$)
    int 0x21
l5_16:
    mov ebp, 0xFFFF0000 + (l5_17 - $$)
    cld
    mov esi, 0x50006
    mov edi, 0x50034
    mov ecx, 0xC
    imul edx, edx, 0x01000193
    aam
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l5_17:
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    mov cr0, ecx
    jmp short l5_18
l5_18:
    mov ebp, 0xFFFF0000 + (l5_19 - $$)
    mov edi, 0x42014
    inc word [fs:edi]
l5_19:
    times 1 nop
    mov ebp, 0xFFFF0000 + (l5_20 - $$)
    mov al, [gs:dword 0xC]
    mov [gs:dword 0xC], dl
    out DATA_PORT, eax
l5_20:
    times 2 nop
    mov esi, cr0
    or esi, 0x1
    times 2 nop
    mov cr0, esi
    jmp dword 0x30:l5_22
l5_22:
BITS 32
    mov ebp, 0xFFFF0000 + (l5_23 - $$)
    movzx eax, byte [ds:0x48000]
    out DATA_PORT, eax
l5_23:
    jmp word 0x28:l5_21
BITS 16
l5_21:
    push dword 0x55AA0048
    o32 pop fs
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_5
z_5:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 06: random, seed 3, case 6
case_6:
BITS 16
    PR 0xCA000006
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_7
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0xFFFF0000 + (l6_1 - $$)
    cld
    mov esi, 0x5000E
    mov edi, 0x50007
    mov ecx, 0xC
    db 0x64
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l6_1:
    mov esi, cr0
    or esi, 0x1
    mov cr0, esi
    push word 0xAA1E
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, 0x1234
    enter 0, 0
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    mov eax, esp
    out DATA_PORT, eax
    mov dx, 0x58
    mov ss, dx
    mov esp, 0x7E00
    nop
    mov edx, cr0
    and edx, 0x7FFFFFFE
    times 4 nop
    mov cr0, edx
    push dword 0x1000
    push dword l6_3
    o32 retf
l6_3:
    mov cx, 0x4000
align 16
    mov es, cx
    mov eax, cr0
    or eax, 0x80000001
align 16
    mov cr0, eax
    push dword 0x1000
    push dword l6_4
    o32 retf
l6_4:
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l6_5 - $$)
    mov [ds:dword 0x50008], dl
l6_5:
    mov ebp, 0xFFFF0000 + (l6_6 - $$)
    mov ebx, 0x41F8C
    mov eax, [gs:ebx+0x6D]
    out DATA_PORT, eax
l6_6:
align 16
    push ax
    push dx
    pop ax
    pop dx
    mov ebp, 0xFFFF0000 + (l6_7 - $$)
    mov ecx, 0x45F5F60
    mov ebx, 0xEE86828A
    mov eax, [fs:ebx+ecx*4]
    mov [fs:ebx+ecx*4], edx
    out DATA_PORT, eax
l6_7:
    times 5 nop
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:l6_8
l6_8:
    times 1 nop
    push dword 0x55AA4000
    o32 pop es
    mov ebp, 0xFFFF0000 + (l6_9 - $$)
    mov ecx, 0x8749048
    mov ebx, 0xDE31DEE8
    inc word [gs:ebx+ecx*4]
l6_9:
    push dword 0x55AA4800
    o32 pop gs
    push eax
    push edx
    pop eax
    pop edx
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0x1234
    enter 0, 1
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l6_10 - $$)
    mov ebx, 0x79B159CD
    mov esi, 0x82A9AF58
    mov ax, [es:ebx+esi+0x3A4F723]
    out DATA_PORT, eax
l6_10:
align 16
    mov ebp, 0xFFFF0000 + (l6_11 - $$)
    mov ebx, 0x42002
    times 6 nop
    mov eax, [fs:ebx]
    mov [fs:ebx], edx
    out DATA_PORT, eax
l6_11:
    times 6 nop
    mov ebp, 0xFFFF0000 + (l6_12 - $$)
    mov ecx, 0xD7BBC36
    mov ebx, 0xCA160F19
    mov [ds:ebx+ecx*4], edx
l6_12:
    o32 lidt [cs:dualr]
    push eax
    push edx
    pop eax
    pop edx
    mov ebp, 0xFFFF0000 + (l6_13 - $$)
    mov ebx, 0x4FFFF
    times 5 nop
    inc word [fs:ebx]
l6_13:
    push es
    pop dx
    mov ax, es
    movzx eax, ax
    out DATA_PORT, eax
    times 7 nop
    mov ebp, 0xFFFF0000 + (l6_14 - $$)
    cld
    mov esi, 0x41006
    mov edi, 0x1FFF
    mov ecx, 0x2
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l6_14:
    mov ebp, 0xFFFF0000 + (l6_15 - $$)
    mov ebx, 0x48004
    times 4 nop
    mov eax, [ds:ebx]
    out DATA_PORT, eax
l6_15:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_6
z_6:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 07: random, seed 3, case 7
case_7:
BITS 16
    PR 0xCA000007
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_8
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0xFFFF0000 + (l7_1 - $$)
    mov edi, 0x48002
    mov [gs:edi], dx
l7_1:
    times 3 nop
    mov ebp, 0xFFFF0000 + (l7_2 - $$)
    mov ecx, 0x48C1EC3
    mov ebx, 0xEDD48525
    movzx eax, byte [es:ebx+ecx*4]
    out DATA_PORT, eax
l7_2:
    times 5 nop
    mov cx, 0x5100
    mov ds, cx
    times 1 nop
    mov ebp, 0xFFFF0000 + (l7_3 - $$)
    mov edi, 0xFFFB5053
    mov al, [ds:edi]
    out DATA_PORT, eax
l7_3:
    mov edi, cr0
    or edi, 0x80000001
    times 7 nop
    mov cr0, edi
    jmp short l7_4
l7_4:
    times 3 nop
    mov ebp, 0xFFFF0000 + (l7_5 - $$)
    mov ebx, 0x91739483
    mov esi, 0xD38247CA
    mov ax, [fs:ebx+esi+0x9B0EA3B5]
    out DATA_PORT, eax
l7_5:
    push word 0xFA2F
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    times 5 nop
    mov cx, 0x40
    mov es, cx
    mov ebp, 0xFFFF0000 + (l7_6 - $$)
    mov ecx, 0x5F2CA18
    mov ebx, 0xE834F7A1
    mov al, [es:ebx+ecx*4]
    out DATA_PORT, eax
l7_6:
align 16
    mov ebp, 0xFFFF0000 + (l7_7 - $$)
    inc byte [fs:dword 0x6057]
l7_7:
    call l7_8
    jmp short l7_9
l7_8:
    add dx, 0x1111
    ret
l7_9:
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov ebx, cr0
    and ebx, 0x7FFFFFFE
    times 7 nop
    mov cr0, ebx
    push dword 0x1000
    push dword l7_10
    o32 retf
l7_10:
    times 6 nop
    mov dx, 0x0
    mov ss, dx
    mov esp, 0x7E00
    push word 0x4000
    push dword 0x12345678
    mov bx, sp
    o32 lds ebx, [ss:bx]
    pop edx
    pop dx
    times 5 nop
    mov ebp, 0xFFFF0000 + (l7_11 - $$)
    mov di, 0x10
    times 6 nop
    mov ax, [ds:di]
    mov [ds:di], dx
    out DATA_PORT, eax
l7_11:
    times 4 nop
    smsw ax
    lmsw ax
    mov ebp, 0xFFFF0000 + (l7_12 - $$)
    cld
    mov esi, 0x2000E
    mov edi, 0x20016
    mov ecx, 0x9
    imul edx, edx, 0x01000193
    aam
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l7_12:
    mov ebp, 0xFFFF0000 + (l7_13 - $$)
    mov ebx, 0x42006
    mov word [fs:ebx], 0x1D00
l7_13:
    push word 0x4000
    push dword 0x12345678
    mov bx, sp
    o32 lgs ebx, [ss:bx]
    pop edx
    pop dx
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l7_14 - $$)
    mov ebx, 0x60008
    mov ax, [fs:ebx]
    out DATA_PORT, eax
l7_14:
    mov cx, 0x4000
    mov es, cx
    mov dx, 0x0
align 16
    mov ss, dx
    mov esp, 0x7E00
    times 2 nop
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x4000
    lss esp, [cs:lss_x]
align 16
    mov ebp, 0xFFFF0000 + (l7_15 - $$)
    mov ebx, 0xDEBB1A4F
    mov esi, 0x8881D0D9
    cmp ax, [fs:ebx+esi+0x98C724D9]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l7_15:
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    times 6 nop
    mov cx, 0x600
    times 3 nop
    mov fs, cx
    times 1 nop
    mov ebp, 0xFFFF0000 + (l7_16 - $$)
    mov ebx, 0x13FFE48D
    mov esi, 0x5337845A
    mov al, [fs:ebx+esi+0x98CC471E]
    out DATA_PORT, eax
l7_16:
    times 3 nop
    mov ebp, 0xFFFF0000 + (l7_17 - $$)
    mov ecx, 0x1E57269
    mov ebx, 0xF86B365A
    times 7 nop
    movzx eax, byte [gs:ebx+ecx*4]
    out DATA_PORT, eax
l7_17:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_7
z_7:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 08: random, seed 3, case 8
case_8:
BITS 16
    PR 0xCA000008
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_9
    xor ax, ax
    mov ds, ax
    call dual_put
align 16
    mov esi, cr0
    or esi, 0x1
    mov cr0, esi
    pusha
    mov dx, ax
    popa
    push gs
    pop dx
    mov ax, gs
    movzx eax, ax
    out DATA_PORT, eax
    push eax
    push edx
    pop eax
    pop edx
    mov ebp, 0xFFFF0000 + (l8_2 - $$)
    cld
    mov esi, 0x51015
    mov edi, 0x4200F
    mov ecx, 0x5
    imul edx, edx, 0x01000193
    aam
    db 0x64
    a32 movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l8_2:
    times 1 nop
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    times 6 nop
    mov cr0, ecx
    jmp 0x1000:l8_3
l8_3:
    times 3 nop
    mov dx, 0x4000
    mov ss, dx
    mov esp, 0x7E00
    mov ebp, 0xFFFF0000 + (l8_4 - $$)
    cld
    mov esi, 0x50011
    mov edi, 0x604F
    mov ecx, 0xC
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l8_4:
    mov ebp, 0xFFFF0000 + (l8_5 - $$)
    mov esi, 0x50001
    mov [ds:esi], dx
l8_5:
    mov eax, cr0
    out DATA_PORT, eax
    pusha
    mov dx, ax
    popa
    times 1 nop
    push eax
    push edx
    pop eax
    pop edx
    times 1 nop
    mov ebp, 0xFFFF0000 + (l8_6 - $$)
    cld
    mov esi, 0x41006
    mov edi, 0x60011
    mov ecx, 0x2
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l8_6:
    times 2 nop
    mov ebp, 0xFFFF0000 + (l8_7 - $$)
    mov ebx, 0xAAA8CE80
    mov dword [gs:ebx+0x555B5184], 0xE24A3A12
l8_7:
    clts
    times 3 nop
    mov ebp, 0xFFFF0000 + (l8_8 - $$)
    mov ebx, 0x43F65681
    mov [es:ebx+0xBC0EA987], dx
l8_8:
    mov word [cs:lm_x], 0x11
    times 5 nop
    lmsw [cs:lm_x]
    push dword 0x1100000 + l8_9
    retf
    nop
l8_9:
    push word 0x148
    mov bx, sp
    mov fs, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l8_10 - $$)
    mov ebx, 0xD2FC5026
    mov esi, 0x6771F871
    times 6 nop
    mov [ds:ebx+esi+0xC595B76B], dl
l8_10:
    push dword 0x55AA0040
    o32 pop gs
    times 2 nop
    mov esi, cr0
    and esi, 0x7FFFFFFE
    mov cr0, esi
    times 2 nop
    mov cx, 0x5100
    times 3 nop
    mov fs, cx
    mov eax, cr0
    or eax, 0x1
    mov cr0, eax
    jmp short l8_12
l8_12:
align 16
    mov ebp, 0xFFFF0000 + (l8_13 - $$)
    mov ebx, 0x60003
    inc word [es:ebx]
l8_13:
    mov cx, 0x58
    mov es, cx
    imul edx, edx, 0x01000193
    aam
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    times 2 nop
    mov ebp, 0x1234
    enter 4, 0
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    times 6 nop
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_8
z_8:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 09: random, seed 3, case 9
case_9:
BITS 16
    PR 0xCA000009
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_10
    xor ax, ax
    mov ds, ax
    call dual_put
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x4000
    lss esp, [cs:lss_x]
    push ax
    push dx
    pop ax
    pop dx
align 16
    push word 0x3FF0
    push word 0x1234
    mov bx, sp
    lds bx, [ss:bx]
    pop edx
    times 4 nop
    mov ebp, 0xFFFF0000 + (l9_1 - $$)
    inc dword [es:word 0x6004]
l9_1:
    mov ebp, 0xFFFF0000 + (l9_2 - $$)
    cld
    mov esi, 0xFFFC610D
    mov edi, 0x40FF9
    mov ecx, 0x0
    a32 rep stosb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l9_2:
    imul edx, edx, 0x01000193
    aam
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x4000
    lss esp, [cs:lss_x]
    times 5 nop
    mov word [cs:lm_x], 0x11
    times 6 nop
    lmsw [cs:lm_x]
    call 0x110:l9_3
l9_3:
    pop edx
    push word 0x10
    pop ds
align 16
    mov ebp, 0xFFFF0000 + (l9_4 - $$)
    cld
    mov esi, 0x50007
    mov edi, 0x5000D
    mov ecx, 0x0
    times 3 nop
    db 0x64
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l9_4:
    push word 0xC0
    push word 0x1234
    mov bx, sp
    lfs bx, [ss:bx]
    pop edx
    mov ebp, 0xFFFF0000 + (l9_5 - $$)
    mov ebx, 0x7DF6541A
    mov esi, 0x7BB01C23
    movzx eax, word [fs:ebx+esi+0x6598FC6]
    out DATA_PORT, eax
l9_5:
    mov ebx, cr0
    and ebx, 0x7FFFFFFE
align 16
    mov cr0, ebx
    mov dword [cs:l9_6_m], 0x10000000 + l9_6
    jmp far [cs:l9_6_m]
l9_6_m: dd 0
l9_6:
    times 1 nop
    push word 0x4466
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l9_7 - $$)
    mov ebx, 0x50001
    times 7 nop
    mov eax, [es:ebx]
    mov [es:ebx], edx
    out DATA_PORT, eax
l9_7:
    mov ebp, 0xFFFF0000 + (l9_8 - $$)
    cld
    mov esi, 0x11007
    mov edi, 0x4800A
    mov ecx, 0x0
    db 0x64
    a32 rep lodsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l9_8:
    mov edx, cr0
    or edx, 0x1
    mov cr0, edx
    jmp dword 0x18:l9_9
l9_9:
    push word 0x140
    mov bx, sp
    mov ds, [ss:bx]
    pop bx
    mov cx, 0x140
    mov gs, cx
    push word 0x60
    mov bx, sp
    mov ds, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l9_10 - $$)
    mov ecx, 0x4E505A
    mov ebx, 0xFECABE90
    mov [gs:ebx+ecx*4], dx
l9_10:
    times 7 nop
    mov ebp, 0xFFFF0000 + (l9_11 - $$)
    mov di, 0xA
    mov ax, [ds:di]
    out DATA_PORT, eax
l9_11:
    mov dx, 0x58
    mov ss, dx
    mov esp, 0x7E00
    times 5 nop
    mov ebp, 0xFFFF0000 + (l9_12 - $$)
    mov ecx, 0x2A0E550
    mov ebx, 0xF580EAC6
    mov al, [es:ebx+ecx*4]
    mov [es:ebx+ecx*4], dl
    out DATA_PORT, eax
l9_12:
    mov ebp, 0xFFFF0000 + (l9_13 - $$)
    mov esi, 0x20016
    times 4 nop
    add [ds:esi], dl
l9_13:
    mov ebp, 0xFFFF0000 + (l9_14 - $$)
    mov ecx, 0x7818F7F
    mov ebx, 0xE1F9D208
    mov [ds:ebx+ecx*4], edx
l9_14:
    mov ebp, 0xFFFF0000 + (l9_15 - $$)
    cld
    mov esi, 0x45
    mov edi, 0x50002
    mov ecx, 0xC
    times 5 nop
    a32 movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l9_15:
align 16
    mov dx, 0x10
    mov ss, dx
    mov esp, 0x57E00
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_9
z_9:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 0a: random, seed 3, case 10
case_10:
BITS 16
    PR 0xCA00000A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_11
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0xFFFF0000 + (l10_1 - $$)
    mov ecx, 0xDB568EF
    mov ebx, 0xC92E5C88
    movzx eax, byte [fs:ebx+ecx*4]
    out DATA_PORT, eax
l10_1:
    mov ebp, 0xFFFF0000 + (l10_2 - $$)
    mov ecx, 0xCB11D63
    mov ebx, 0xCD408A66
align 16
    xchg [es:ebx+ecx*4], al
    out DATA_PORT, eax
l10_2:
    mov cx, 0x4000
    mov gs, cx
    push word 0x600
    pop es
    times 5 nop
    mov ebp, 0xFFFF0000 + (l10_3 - $$)
    mov ebx, 0x50006
    mov ax, [ds:ebx]
    mov [ds:ebx], dx
    out DATA_PORT, eax
l10_3:
align 16
    mov ebp, 0xFFFF0000 + (l10_4 - $$)
    cld
    mov esi, 0x40007
    mov edi, 0x3A009
    mov ecx, 0x1
    a32 rep lodsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l10_4:
    mov ebp, 0xFFFF0000 + (l10_5 - $$)
    mov ebx, 0x4A005
align 16
    add [es:ebx], edx
l10_5:
    times 4 nop
    mov ebp, 0xFFFF0000 + (l10_6 - $$)
    mov ebx, 0x7BEBD294
    mov word [es:ebx+0x8417CDB4], 0xF8D8
l10_6:
    mov cx, 0x5000
    mov fs, cx
    mov ebp, 0xFFFF0000 + (l10_7 - $$)
    mov ebx, 0xC5B77498
    times 3 nop
    mov ax, [ds:ebx+0x3A4D8B6D]
    mov [ds:ebx+0x3A4D8B6D], dx
    out DATA_PORT, eax
l10_7:
    mov ebp, 0xFFFF0000 + (l10_8 - $$)
    cld
    mov esi, 0x50024
    mov edi, 0x4A008
    mov ecx, 0xC
    times 1 nop
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l10_8:
    mov ebx, cr0
    or ebx, 0x80000001
align 16
    mov cr0, ebx
    jmp dword 0x8:l10_10
l10_10:
BITS 32
    jmp dword 0x110:l10_9
BITS 16
l10_9:
    times 7 nop
    mov ebp, 0xFFFF0000 + (l10_11 - $$)
    mov ax, [ds:dword 0x42004]
    out DATA_PORT, eax
l10_11:
    mov ebp, 0xFFFF0000 + (l10_12 - $$)
    mov ebx, 0xCBF018D5
    mov esi, 0xBC259681
align 16
    mov ax, [es:ebx+esi+0x77EE00A6]
    out DATA_PORT, eax
l10_12:
    times 4 nop
    mov ebp, 0xFFFF0000 + (l10_13 - $$)
    mov ebx, 0x4DDFA5F6
    mov esi, 0x8EE48D0D
    movzx eax, byte [ds:ebx+esi+0x2340CD0F]
    out DATA_PORT, eax
l10_13:
    mov eax, esp
    out DATA_PORT, eax
    mov cx, 0x40
    times 7 nop
    mov ds, cx
    times 2 nop
    push word 0x20
    push dword 0x12345678
    mov bx, sp
    o32 lgs ebx, [ss:bx]
    pop edx
    pop dx
    push word 0xC8
    push dword 0x12345678
    mov bx, sp
    o32 lfs ebx, [ss:bx]
    pop edx
    pop dx
    mov ebp, 0xFFFF0000 + (l10_14 - $$)
    mov esi, 0x10024
    mov [ds:esi], dl
l10_14:
    times 6 nop
    mov ebp, 0xFFFF0000 + (l10_15 - $$)
    xchg [es:dword 0x4A002], ax
    out DATA_PORT, eax
l10_15:
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    call 0x1000:l10_16
l10_16:
    pop dx
    pop cx
    mov ebp, 0xFFFF0000 + (l10_17 - $$)
    int 0x21
l10_17:
    times 7 nop
    push dword 0x55AA4FF0
    o32 pop gs
align 16
    mov ebp, 0xFFFF0000 + (l10_18 - $$)
    cld
    mov esi, 0x1003
    mov edi, 0x4A005
    mov ecx, 0x1
    db 0x64
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l10_18:
align 16
    mov ebp, 0xFFFF0000 + (l10_19 - $$)
    mov ebx, 0x1E3CF129
    mov esi, 0xE4B5FBC0
    times 1 nop
    mov ax, [es:ebx+esi+0xFD10B31C]
    out DATA_PORT, eax
l10_19:
    o32 lidt [cs:dualr]
    times 2 nop
    mov ebp, 0xFFFF0000 + (l10_20 - $$)
    cld
    mov esi, 0x8007
    mov edi, 0x4A00A
    mov ecx, 0x2
align 16
    a32 rep lodsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l10_20:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_10
z_10:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 0b: random, seed 3, case 11
case_11:
BITS 16
    PR 0xCA00000B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_12
    xor ax, ax
    mov ds, ax
    call dual_put
    times 6 nop
    mov ebp, 0xFFFF0000 + (l11_1 - $$)
    mov edi, 0x41FFA
    cmp eax, [es:edi]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l11_1:
    o32 lidt [cs:dualr]
    mov cx, 0x4800
    times 5 nop
    mov gs, cx
    mov ebp, 0xFFFF0000 + (l11_2 - $$)
    movzx eax, word [fs:dword 0x60014]
    out DATA_PORT, eax
l11_2:
    mov ebp, 0xFFFF0000 + (l11_3 - $$)
    cld
    mov esi, 0x4FFF0
    mov edi, 0x42000
    mov ecx, 0x1
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l11_3:
    smsw ax
    movzx eax, ax
    out DATA_PORT, eax
    smsw ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, 0x1234
    enter 0, 1
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
align 16
    mov ebp, 0xFFFF0000 + (l11_4 - $$)
    mov ebx, 0x51000
    times 7 nop
    add [fs:ebx+0x16], edx
l11_4:
    mov ebp, 0xFFFF0000 + (l11_5 - $$)
    mov ebx, 0xDC372665
    mov esi, 0x8D24FC38
    mov dword [ds:ebx+esi+0x96A7ED6E], 0x67FF5790
l11_5:
    mov cx, 0x4200
    times 4 nop
    mov es, cx
    mov ebp, 0xFFFF0000 + (l11_6 - $$)
    cmp eax, [fs:dword 0x60014]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l11_6:
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    times 1 nop
    mov ebp, 0xFFFF0000 + (l11_7 - $$)
    cld
    mov esi, 0x50002
    mov edi, 0xFFFFEFFA
    mov ecx, 0x1
    db 0x64
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l11_7:
    mov ebp, 0xFFFF0000 + (l11_8 - $$)
    mov ebx, 0x60006
    inc word [fs:ebx+0x5]
l11_8:
    mov ebx, cr0
    or ebx, 0x80000001
align 16
    mov cr0, ebx
    jmp dword 0x18:l11_9
l11_9:
align 16
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp dword 0x1000:l11_10
l11_10:
    times 3 nop
    smsw ax
    or al, 1
    times 2 nop
    lmsw ax
    call 0x1000:l11_11
l11_11:
    pop edx
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    pushfd
    push dword 0x1000
    push dword l11_12
    o32 iret
l11_12:
    mov ebp, 0xFFFF0000 + (l11_13 - $$)
align 16
    movzx eax, byte [ds:dword 0x40013]
    out DATA_PORT, eax
l11_13:
    mov ebp, 0xFFFF0000 + (l11_14 - $$)
    cld
    mov esi, 0x50025
    mov edi, 0xFFFC4000
    mov ecx, 0x0
    db 0x64
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l11_14:
    mov ebp, 0xFFFF0000 + (l11_15 - $$)
    mov edi, 0x40FFF
    xchg [ds:edi], ax
    out DATA_PORT, eax
l11_15:
    mov ebp, 0xFFFF0000 + (l11_16 - $$)
    mov edi, 0xE016
    times 5 nop
    mov [es:edi], dx
    mov ax, [es:edi]
    out DATA_PORT, eax
l11_16:
    times 1 nop
    push word 0x4000
    pop es
    push word 0xA097
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l11_17 - $$)
    mov ebx, 0x5181092D
    mov [fs:ebx+0xAE8406D8], edx
l11_17:
    times 2 nop
    mov ebp, 0xFFFF0000 + (l11_18 - $$)
    mov ecx, 0xD147E0B
    mov ebx, 0xCBB307DA
    times 6 nop
    mov [fs:ebx+ecx*4], edx
    mov eax, [fs:ebx+ecx*4]
    out DATA_PORT, eax
l11_18:
    mov ebp, 0xFFFF0000 + (l11_19 - $$)
    cld
    mov esi, 0x600F
    mov edi, 0x12
    mov ecx, 0x3
    times 3 nop
    db 0x64
    a32 movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l11_19:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_11
z_11:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 0c: random, seed 3, case 12
case_12:
BITS 16
    PR 0xCA00000C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_13
    xor ax, ax
    mov ds, ax
    call dual_put
align 16
    mov ebp, 0xFFFF0000 + (l12_1 - $$)
    cld
    mov esi, 0x41009
    mov edi, 0x50013
    mov ecx, 0xC
    a32 stosb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l12_1:
    mov eax, esp
    out DATA_PORT, eax
    times 7 nop
    push word 0x3FF0
    push dword 0x12345678
    mov bx, sp
    o32 lfs ebx, [ss:bx]
    pop edx
    pop dx
    mov ebp, 0xFFFF0000 + (l12_2 - $$)
    add [gs:word 0x600B], edx
l12_2:
    o32 lidt [cs:dualr]
    times 7 nop
    mov ebp, 0x1234
    enter 0, 0
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l12_3 - $$)
    mov ebx, 0x1339BEF2
    mov esi, 0xD476BF11
    mov [fs:ebx+esi+0x185082FB], dl
l12_3:
    pusha
    mov dx, ax
    popa
    times 3 nop
    call l12_4
    jmp short l12_5
l12_4:
    add dx, 0x1111
    ret
l12_5:
    mov ebp, 0xFFFF0000 + (l12_6 - $$)
    mov edi, 0x50015
    xchg [es:edi], eax
    out DATA_PORT, eax
l12_6:
    mov ebp, 0xFFFF0000 + (l12_7 - $$)
    mov edi, 0x40047
    xchg [es:edi], al
    out DATA_PORT, eax
l12_7:
    push fs
    pop dx
    mov ax, fs
    movzx eax, ax
    out DATA_PORT, eax
    push word 0x4800
    push dword 0x12345678
    mov bx, sp
    o32 lds ebx, [ss:bx]
    pop edx
    pop dx
    times 7 nop
    push word 0x4200
    pop fs
    push word 0x4000
    push dword 0x12345678
    mov bx, sp
    o32 lgs ebx, [ss:bx]
    pop edx
    pop dx
    times 6 nop
    mov ebp, 0xFFFF0000 + (l12_8 - $$)
    mov bx, 0xE
    mov al, [ds:bx]
    out DATA_PORT, eax
l12_8:
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l12_9 - $$)
    mov ebx, 0xD4C5547F
    mov ax, [es:ebx+0x2B3EBB97]
    out DATA_PORT, eax
l12_9:
    times 1 nop
    mov ebp, 0xFFFF0000 + (l12_10 - $$)
    mov bx, 0xFF5E
    mov [fs:bx+0xAA], dl
l12_10:
    mov ebp, 0xFFFF0000 + (l12_11 - $$)
    mov si, 0xE011
    mov [fs:si], dx
l12_11:
    mov cx, 0x4000
    times 1 nop
    mov ds, cx
align 16
    mov ebp, 0xFFFF0000 + (l12_12 - $$)
    mov ebx, 0x5CDB63C1
    mov esi, 0x7F5D2F3D
    times 6 nop
    mov [ds:ebx+esi+0x23C86D06], dl
l12_12:
    push dword 0x55AA4200
    o32 pop fs
align 16
    mov cx, 0x4200
    mov fs, cx
    mov ebp, 0xFFFF0000 + (l12_13 - $$)
    mov ebx, 0x57401C4B
    times 3 nop
    mov [ds:ebx+0xA8BFE3FE], edx
l12_13:
    mov ebp, 0xFFFF0000 + (l12_14 - $$)
    cld
    mov esi, 0x6014
    mov edi, 0x40002
    mov ecx, 0x3
    times 7 nop
    db 0x64
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l12_14:
    mov cx, 0x3FF0
    mov es, cx
    mov ebp, 0xFFFF0000 + (l12_15 - $$)
    cld
    mov esi, 0xE000
    mov edi, 0x10107
    mov ecx, 0x2
    db 0x64
    a32 lodsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l12_15:
    push word 0x4800
    pop gs
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_12
z_12:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 0d: random, seed 3, case 13
case_13:
BITS 16
    PR 0xCA00000D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_14
    xor ax, ax
    mov ds, ax
    call dual_put
    push ax
    push dx
    pop ax
    pop dx
    mov ebx, cr0
    or ebx, 0x80000001
    times 5 nop
    mov cr0, ebx
    jmp short l13_1
l13_1:
    mov ebp, 0xFFFF0000 + (l13_2 - $$)
    mov ebx, 0xFD8A7929
    mov esi, 0xF8F97E65
    times 3 nop
    mov [gs:ebx+esi+0x980287C], dl
l13_2:
    push word 0x148
    mov bx, sp
    mov es, [ss:bx]
    pop bx
    mov eax, cr0
    out DATA_PORT, eax
    mov ebx, cr0
    and ebx, 0x7FFFFFFE
    mov cr0, ebx
    push dword 0x1000
    push dword l13_3
    o32 retf
l13_3:
    times 3 nop
    mov cx, 0x40F0
    mov es, cx
    push word 0x4800
    push dword 0x12345678
    mov bx, sp
    o32 lds ebx, [ss:bx]
    pop edx
    pop dx
    mov ebp, 0xFFFF0000 + (l13_4 - $$)
    mov ebx, 0x2B88AF88
    mov esi, 0x89943E37
    times 2 nop
    mov ax, [ds:ebx+esi+0x4AE39239]
    out DATA_PORT, eax
l13_4:
    mov word [cs:lm_x], 0x11
    times 1 nop
    lmsw [cs:lm_x]
    jmp 0x18:l13_5
l13_5:
align 16
    mov cx, 0xB8
    mov es, cx
    mov ebp, 0xFFFF0000 + (l13_6 - $$)
    cld
    mov esi, 0x50033
    mov edi, 0x100F
    mov ecx, 0x0
    times 4 nop
    db 0x64
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l13_6:
    times 4 nop
    mov ebp, 0xFFFF0000 + (l13_7 - $$)
    times 2 nop
    add [es:dword 0x49], dx
l13_7:
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    times 2 nop
    mov cr0, ecx
    jmp dword 0x1000:l13_8
l13_8:
    push word 0x4000
    push dword 0x12345678
    mov bx, sp
    o32 lds ebx, [ss:bx]
    pop edx
    pop dx
    push word 0x5100
    pop gs
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l13_9 - $$)
    mov ebx, 0x20015
    times 1 nop
    mov [ds:ebx], edx
l13_9:
    mov eax, cr0
    mov cr0, eax
    smsw ax
    or al, 1
    lmsw ax
    mov ebp, 0x1234
    enter 0, 1
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    push word 0x48
    mov bx, sp
    mov es, [ss:bx]
    pop bx
    times 6 nop
    mov eax, cr0
    and eax, 0x7FFFFFFE
align 16
    mov cr0, eax
    mov dword [cs:l13_11_m], 0x10000000 + l13_11
    jmp far [cs:l13_11_m]
l13_11_m: dd 0
l13_11:
    times 2 nop
    mov word [cs:lm_x], 0x11
    times 6 nop
    lmsw [cs:lm_x]
    push dword 0x170
    push dword l13_12
    o32 retf
l13_12:
    mov ebp, 0xFFFF0000 + (l13_13 - $$)
    mov esi, 0x50005
    mov al, [fs:esi]
    mov [fs:esi], dl
    out DATA_PORT, eax
l13_13:
    push word 0x140
    push dword 0x12345678
    mov bx, sp
    o32 les ebx, [ss:bx]
    pop edx
    pop dx
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l13_14 - $$)
    mov esi, 0xFFFF7015
    mov eax, [gs:esi]
    out DATA_PORT, eax
l13_14:
    mov ebx, cr0
    and ebx, 0x7FFFFFFE
align 16
    mov cr0, ebx
    jmp 0x1000:l13_15
l13_15:
align 16
    mov edi, cr0
    or edi, 0x80000001
    times 3 nop
    mov cr0, edi
    jmp dword 0x170:l13_16
l13_16:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_13
z_13:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 0e: random, seed 3, case 14
case_14:
BITS 16
    PR 0xCA00000E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_15
    xor ax, ax
    mov ds, ax
    call dual_put
    times 5 nop
    push word 0x40F0
    push word 0x1234
    mov bx, sp
    lds bx, [ss:bx]
    pop edx
    mov ebx, cr0
    or ebx, 0x1
    times 7 nop
    mov cr0, ebx
    jmp dword 0x1000:l14_1
l14_1:
    mov eax, esp
    out DATA_PORT, eax
    push dword 0x55AA00C8
    o32 pop ds
    mov ebp, 0xFFFF0000 + (l14_2 - $$)
    cld
    mov esi, 0x10006
    mov edi, 0x51005
    mov ecx, 0x1
    a32 rep lodsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l14_2:
    mov ebp, 0xFFFF0000 + (l14_3 - $$)
    mov ecx, 0x3F67B9B
    mov ebx, 0xF02B118F
    movzx eax, byte [es:ebx+ecx*4]
    out DATA_PORT, eax
l14_3:
    times 1 nop
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp short l14_4
l14_4:
    pushad
    mov edx, eax
    popad
    mov eax, cr0
    out DATA_PORT, eax
    push word 0xCAD0
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    times 6 nop
    push word 0x5000
    push word 0x1234
    mov bx, sp
    lds bx, [ss:bx]
    pop edx
    mov cx, 0x3FF0
align 16
    mov gs, cx
    push word 0x5100
    pop es
    times 3 nop
    mov dx, 0x0
    mov ss, dx
    mov esp, 0x7E00
    mov cx, 0x3FF0
    times 3 nop
    mov fs, cx
    times 7 nop
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    times 4 nop
    smsw ax
    or al, 1
align 16
    lmsw ax
    jmp 0x1000:l14_5
l14_5:
    push word 0x58
    push word 0x1234
    mov bx, sp
    lds bx, [ss:bx]
    pop edx
align 16
    mov ebp, 0xFFFF0000 + (l14_6 - $$)
    mov di, 0x106
    times 1 nop
    mov [gs:di], edx
l14_6:
    push word 0xC8
    push dword 0x12345678
    mov bx, sp
    o32 lds ebx, [ss:bx]
    pop edx
    pop dx
    imul edx, edx, 0x01000193
    aam
    o32 lidt [cs:dualr]
    push fs
    pop dx
    mov ax, fs
    movzx eax, ax
    out DATA_PORT, eax
    mov ebx, cr0
    and ebx, 0x7FFFFFFE
    times 2 nop
    mov cr0, ebx
    jmp short l14_7
l14_7:
    imul edx, edx, 0x01000193
    aam
    mov cx, 0x600
    mov ds, cx
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    push dword 0x55AA4000
    o32 pop gs
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_14
z_14:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 0f: random, seed 3, case 15
case_15:
BITS 16
    PR 0xCA00000F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_16
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0xFFFF0000 + (l15_1 - $$)
    cld
    mov esi, 0x4004E
    mov edi, 0x5100F
    mov ecx, 0x3
    imul edx, edx, 0x01000193
    aam
    db 0x64
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l15_1:
align 16
    mov ebp, 0xFFFF0000 + (l15_2 - $$)
    mov ebx, 0x60012
    times 4 nop
    xchg [gs:ebx], al
    out DATA_PORT, eax
l15_2:
    mov ebp, 0xFFFF0000 + (l15_3 - $$)
    mov ebx, 0x50FB2
    inc dword [es:ebx+0x52]
l15_3:
    mov dx, 0x4000
    times 2 nop
    mov ss, dx
    mov esp, 0x7E00
    mov edx, cr0
    or edx, 0x80000001
    times 5 nop
    mov cr0, edx
    jmp 0x1000:l15_4
l15_4:
align 16
    push word 0x48
    push word 0x1234
    mov bx, sp
    les bx, [ss:bx]
    pop edx
    mov ebp, 0xFFFF0000 + (l15_5 - $$)
    xchg [fs:dword 0x41FFB], eax
    out DATA_PORT, eax
l15_5:
    mov ebp, 0xFFFF0000 + (l15_6 - $$)
    mov ebx, 0xCB1AE4EC
    xchg [gs:ebx+0x34EA2B26], eax
    out DATA_PORT, eax
l15_6:
    times 6 nop
    mov ebp, 0xFFFF0000 + (l15_7 - $$)
    mov ecx, 0xA7FBC18
    mov ebx, 0xD6050FB5
    cmp ax, [fs:ebx+ecx*4]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l15_7:
    mov eax, esp
    out DATA_PORT, eax
align 16
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov ebx, cr0
    and ebx, 0x7FFFFFFE
    times 4 nop
    mov cr0, ebx
    push word 0x1000
    push word l15_8
    retf
l15_8:
    times 6 nop
    mov edi, cr0
    or edi, 0x1
    times 1 nop
    mov cr0, edi
    jmp 0x18:l15_9
l15_9:
    mov ebp, 0xFFFF0000 + (l15_10 - $$)
    mov ebx, 0xA1DC5CCA
    mov [fs:ebx+0x5E28A340], dx
    mov ax, [fs:ebx+0x5E28A340]
    out DATA_PORT, eax
l15_10:
    times 6 nop
    mov ebp, 0xFFFF0000 + (l15_11 - $$)
    mov esi, 0x42004
    imul edx, edx, 0x01000193
    aam
    mov dword [ds:esi], 0x2AEF3875
l15_11:
    times 1 nop
    mov ebp, 0xFFFF0000 + (l15_12 - $$)
    cld
    mov esi, 0x42005
    mov edi, 0x3
    mov ecx, 0x9
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l15_12:
    times 6 nop
    mov ebp, 0xFFFF0000 + (l15_13 - $$)
    mov esi, 0x40FF2
    mov word [ds:esi], 0xD55F
l15_13:
    times 5 nop
    call l15_14
    jmp short l15_15
l15_14:
    add dx, 0x1111
    ret
l15_15:
align 16
    mov cx, 0xE8
    mov es, cx
    times 4 nop
    mov ebp, 0xFFFF0000 + (l15_16 - $$)
    cld
    mov esi, 0x4FFFE
    mov edi, 0x60006
    mov ecx, 0x0
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l15_16:
    push dword 0x55AA0068
    o32 pop gs
    push dword 0x55AA00E8
    o32 pop gs
    push word 0xD0
    push word 0x1234
    mov bx, sp
    lgs bx, [ss:bx]
    pop edx
    mov edi, cr0
    and edi, 0x7FFFFFFE
    mov cr0, edi
    jmp dword 0x1000:l15_17
l15_17:
    push word 0x4000
    pop es
    times 6 nop
    mov dx, 0x0
    mov ss, dx
    mov esp, 0x7E00
    times 3 nop
    push ax
    push dx
    pop ax
    pop dx
    push ss
    pop dx
    mov ax, ss
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l15_18 - $$)
    mov bx, 0x2EE2
    mov si, 0x3165
    mov byte [ds:bx+si], 0x8
l15_18:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_15
z_15:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 10: random, seed 3, case 16
case_16:
BITS 16
    PR 0xCA000010
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_17
    xor ax, ax
    mov ds, ax
    call dual_put
    mov cx, 0x4FF0
    mov ds, cx
    times 4 nop
    mov eax, cr0
    out DATA_PORT, eax
    mov dx, 0x4000
    times 4 nop
    mov ss, dx
    mov esp, 0x7E00
    times 4 nop
    mov cx, 0x5100
    mov es, cx
    times 2 nop
    mov ebp, 0xFFFF0000 + (l16_1 - $$)
    cld
    mov esi, 0xFFFF2102
    mov edi, 0xE
    mov ecx, 0x2
    times 2 nop
    a32 rep stosb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l16_1:
    mov ebp, 0xFFFF0000 + (l16_2 - $$)
    mov edi, 0x4000B
    movzx eax, byte [gs:edi]
    out DATA_PORT, eax
l16_2:
    times 2 nop
    o32 lgdt [cs:gdtr_x]
    times 7 nop
    mov ebp, 0xFFFF0000 + (l16_3 - $$)
    mov ebx, 0x1FE7812C
    mov esi, 0x5BD9CF6B
    mov ax, [ds:ebx+esi+0x843DB0B8]
    out DATA_PORT, eax
l16_3:
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    mov cx, 0x4200
    times 2 nop
    mov ds, cx
    push word 0x600
    mov bx, sp
    mov gs, [ss:bx]
    pop bx
    times 4 nop
    mov eax, cr0
    or eax, 0x80000001
align 16
    mov cr0, eax
    push word 0x18
    push word l16_4
    retf
l16_4:
    mov ebp, 0xFFFF0000 + (l16_5 - $$)
    cld
    mov esi, 0xFFFC4043
    mov edi, 0xFFFFF008
    mov ecx, 0x0
    times 5 nop
    a32 rep lodsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l16_5:
    mov ebx, cr0
    and ebx, 0x7FFFFFFE
    times 4 nop
    mov cr0, ebx
    pushfd
    push dword 0x1000
    push dword l16_6
    o32 iret
l16_6:
    push word 0x5100
    pop fs
    times 4 nop
    mov ebp, 0xFFFF0000 + (l16_7 - $$)
    mov esi, 0x3B002
    times 1 nop
    mov [gs:esi], dx
l16_7:
    times 2 nop
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    push word 0x4800
    push dword 0x12345678
    mov bx, sp
    o32 lds ebx, [ss:bx]
    pop edx
    pop dx
    push word 0x4800
    push word 0x1234
    mov bx, sp
    lds bx, [ss:bx]
    pop edx
    times 1 nop
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    imul edx, edx, 0x01000193
    aam
    push word 0x600
    push dword 0x12345678
    mov bx, sp
    o32 lds ebx, [ss:bx]
    pop edx
    pop dx
    mov ebp, 0xFFFF0000 + (l16_8 - $$)
    cld
    mov esi, 0x39FF8
    mov edi, 0xF000
    mov ecx, 0x1
    a32 movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l16_8:
    mov ebp, 0xFFFF0000 + (l16_9 - $$)
    mov esi, 0xFFFF0FFD
    times 5 nop
    mov al, [fs:esi]
    out DATA_PORT, eax
l16_9:
    imul edx, edx, 0x01000193
    aam
    push dword 0x55AA4800
    o32 pop gs
    pusha
    mov dx, ax
    popa
    times 3 nop
    mov ebp, 0xFFFF0000 + (l16_10 - $$)
align 16
    mov [es:dword 0xFFFF0017], dl
    mov al, [es:dword 0xFFFF0017]
    out DATA_PORT, eax
l16_10:
    pusha
    mov dx, ax
    popa
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_16
z_16:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 11: random, seed 3, case 17
case_17:
BITS 16
    PR 0xCA000011
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_18
    xor ax, ax
    mov ds, ax
    call dual_put
    mov word [cs:lm_x], 0x11
    lmsw [cs:lm_x]
    push dword 0x180000 + l17_1
    retf
    nop
l17_1:
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l17_2 - $$)
    mov edi, 0x5002B
    mov ax, [gs:edi]
    out DATA_PORT, eax
l17_2:
    mov ebp, 0xFFFF0000 + (l17_3 - $$)
    mov esi, 0x5000D
    add [ds:esi], dl
l17_3:
    push word 0x48
    mov bx, sp
    mov ds, [ss:bx]
    pop bx
    smsw ax
    lmsw ax
    times 2 nop
    mov ebp, 0xFFFF0000 + (l17_4 - $$)
    mov ebx, 0x50011
    mov al, [es:ebx]
    out DATA_PORT, eax
l17_4:
    mov ebp, 0xFFFF0000 + (l17_5 - $$)
align 16
    mov byte [gs:dword 0x4004F], 0xA6
l17_5:
    mov ebp, 0xFFFF0000 + (l17_6 - $$)
    mov bx, 0xFF09
    mov al, [ds:bx+0xF7]
    mov [ds:bx+0xF7], dl
    out DATA_PORT, eax
l17_6:
    mov ebp, 0xFFFF0000 + (l17_7 - $$)
    add [es:dword 0x51001], dl
l17_7:
    push dword 0x55AA0058
    o32 pop es
    push word 0xD0
    mov bx, sp
    mov es, [ss:bx]
    pop bx
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
align 16
    mov ebp, 0xFFFF0000 + (l17_8 - $$)
    mov ebx, 0xFFD5
    mov ax, [ds:ebx+0x5F]
    out DATA_PORT, eax
l17_8:
    times 6 nop
    mov cx, 0x140
    times 4 nop
    mov gs, cx
align 16
    mov ebp, 0xFFFF0000 + (l17_9 - $$)
    mov ebx, 0x1714711D
    mov esi, 0xF57E86E5
    mov [ds:ebx+esi+0xF36D17FD], dl
l17_9:
    mov ebp, 0xFFFF0000 + (l17_10 - $$)
    mov ebx, 0x10022
    mov [es:ebx], dl
l17_10:
    o32 lgdt [cs:gdtr_x]
    times 4 nop
    mov ebp, 0xFFFF0000 + (l17_11 - $$)
    int 0x21
l17_11:
align 16
    mov ebp, 0x1234
    enter 0, 0
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    times 1 nop
    mov ebp, 0xFFFF0000 + (l17_12 - $$)
    times 6 nop
    xchg [es:dword 0xFFFC6012], ax
    out DATA_PORT, eax
l17_12:
    times 6 nop
    mov ebp, 0xFFFF0000 + (l17_13 - $$)
    mov ebx, 0xAF55D7D4
    mov esi, 0xD1E3924C
    mov al, [ds:ebx+esi+0x7EC7A5EC]
    out DATA_PORT, eax
l17_13:
    mov ebp, 0xFFFF0000 + (l17_14 - $$)
    mov ebx, 0xF5FC6C58
    mov esi, 0x5EFFD8CD
    imul edx, edx, 0x01000193
    aam
    xchg [gs:ebx+esi+0xAB08BAEB], al
    out DATA_PORT, eax
l17_14:
align 16
    mov ebp, 0xFFFF0000 + (l17_15 - $$)
    times 7 nop
    mov ax, [ds:dword 0x2000E]
    mov [ds:dword 0x2000E], dx
    out DATA_PORT, eax
l17_15:
    mov edi, cr0
    and edi, 0x7FFFFFFE
    mov cr0, edi
    mov dword [cs:l17_16_m], 0x10000000 + l17_16
    jmp far [cs:l17_16_m]
l17_16_m: dd 0
l17_16:
    times 5 nop
    smsw ax
    or al, 1
    lmsw ax
    jmp dword 0x30:l17_18
l17_18:
BITS 32
    mov ebp, 0xFFFF0000 + (l17_19 - $$)
    movzx eax, byte [es:0x1004]
    out DATA_PORT, eax
l17_19:
    push eax
    pop edx
    mov ebp, 0xFFFF0000 + (l17_20 - $$)
    mov eax, [gs:0x4000E]
    out DATA_PORT, eax
l17_20:
    mov ebp, 0xFFFF0000 + (l17_21 - $$)
    movzx eax, byte [ds:0x1016]
    out DATA_PORT, eax
l17_21:
    push eax
    pop edx
    jmp dword 0x18:l17_17
BITS 16
l17_17:
    push dword 0x55AA00E8
    o32 pop ds
    imul edx, edx, 0x01000193
    aam
    mov esi, cr0
    and esi, 0x7FFFFFFE
    mov cr0, esi
    jmp dword 0x1000:l17_22
l17_22:
    times 7 nop
    push word 0x3FF0
    push word 0x1234
    mov bx, sp
    lgs bx, [ss:bx]
    pop edx
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_17
z_17:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 12: random, seed 3, case 18
case_18:
BITS 16
    PR 0xCA000012
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_19
    xor ax, ax
    mov ds, ax
    call dual_put
    mov cx, 0x4200
    times 2 nop
    mov ds, cx
    mov ebp, 0xFFFF0000 + (l18_1 - $$)
    mov ax, [gs:dword 0x41007]
    out DATA_PORT, eax
l18_1:
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    mov ebp, 0xFFFF0000 + (l18_2 - $$)
    mov ecx, 0x27D9048
    mov ebx, 0xF60A9F06
    mov ax, [ds:ebx+ecx*4]
    out DATA_PORT, eax
l18_2:
    push dword 0x55AA4FF0
    o32 pop ds
    mov ebp, 0xFFFF0000 + (l18_3 - $$)
    mov ebx, 0x11A35BC7
    mov esi, 0xDF45B4C1
    times 3 nop
    mov [fs:ebx+esi+0xF1BEF87], dl
l18_3:
    mov ebp, 0xFFFF0000 + (l18_4 - $$)
    mov edi, 0x51003
    times 2 nop
    inc dword [es:edi]
l18_4:
    mov ebp, 0xFFFF0000 + (l18_5 - $$)
    mov esi, 0x40FFF
    xchg [fs:esi], al
    out DATA_PORT, eax
l18_5:
    mov ebp, 0xFFFF0000 + (l18_6 - $$)
    times 1 nop
    mov al, [ds:dword 0x112]
    out DATA_PORT, eax
l18_6:
    times 2 nop
    mov ebp, 0xFFFF0000 + (l18_7 - $$)
    mov ebx, 0xFFFF10A3
    times 6 nop
    mov al, [ds:ebx+0x6E]
    out DATA_PORT, eax
l18_7:
    push word 0x600
    mov bx, sp
    mov ds, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l18_8 - $$)
    mov ebx, 0x4A007
    mov [ds:ebx], dx
    mov ax, [ds:ebx]
    out DATA_PORT, eax
l18_8:
    times 6 nop
    call l18_9
    jmp short l18_10
l18_9:
    add dx, 0x1111
    ret
l18_10:
    times 4 nop
    push word 0x600
    pop es
    mov ebp, 0xFFFF0000 + (l18_11 - $$)
    mov ebx, 0x5F626C1D
    mov esi, 0xB46E9EA9
    mov [es:ebx+esi+0xEC2EF540], edx
l18_11:
    mov cx, 0x600
    times 5 nop
    mov fs, cx
    push ax
    push dx
    pop ax
    pop dx
    push word 0x4000
    pop fs
    times 2 nop
    mov ebp, 0xFFFF0000 + (l18_12 - $$)
    mov di, 0x5
    mov [es:di], edx
    mov eax, [es:di]
    out DATA_PORT, eax
l18_12:
    mov ebp, 0xFFFF0000 + (l18_13 - $$)
    mov ebx, 0xFFFC6006
    mov al, [fs:ebx]
    out DATA_PORT, eax
l18_13:
    times 3 nop
    mov edi, cr0
    or edi, 0x80000001
    xchg ebx, ebp
    xchg ebx, ebp
    mov cr0, edi
    pushfd
    push dword 0x170
    push dword l18_14
    o32 iret
l18_14:
    times 3 nop
    mov cx, 0x50
    times 1 nop
    mov es, cx
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short l18_15
l18_15:
    times 5 nop
    mov eax, esp
    out DATA_PORT, eax
    mov ebx, cr0
    and ebx, 0x7FFFFFFE
    mov cr0, ebx
    jmp dword 0x1000:l18_16
l18_16:
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0x1234
    enter 0, 0
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    times 3 nop
    mov ebp, 0xFFFF0000 + (l18_17 - $$)
    inc dword [gs:dword 0x40005]
l18_17:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_18
z_18:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 13: random, seed 3, case 19
case_19:
BITS 16
    PR 0xCA000013
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_20
    xor ax, ax
    mov ds, ax
    call dual_put
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l19_1 - $$)
    cld
    mov esi, 0x3FFFA
    mov edi, 0x50001
    mov ecx, 0x9
    db 0x64
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l19_1:
    mov ebp, 0xFFFF0000 + (l19_2 - $$)
    mov esi, 0x40014
    inc dword [fs:esi]
l19_2:
    times 4 nop
    push word 0x5000
    push word 0x1234
    mov bx, sp
    lds bx, [ss:bx]
    pop edx
    mov ebp, 0xFFFF0000 + (l19_3 - $$)
    mov ebx, 0x40040
    imul edx, edx, 0x01000193
    aam
    add [fs:ebx+0x14], dl
l19_3:
    mov edi, cr0
    or edi, 0x1
align 16
    mov cr0, edi
    mov ebp, 0xFFFF0000 + (l19_5 - $$)
    mov ebx, 0x40037
    cmp al, [fs:ebx+0x1E]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l19_5:
    times 2 nop
    mov edi, cr0
    and edi, 0x7FFFFFFE
    times 5 nop
    mov cr0, edi
    call 0x1000:l19_6
l19_6:
    pop edx
align 16
    mov ebp, 0xFFFF0000 + (l19_7 - $$)
    mov ebx, 0xC636D8D5
    mov esi, 0x11837454
    mov [es:ebx+esi+0x2849B2E1], dx
l19_7:
    mov ebp, 0xFFFF0000 + (l19_8 - $$)
    mov esi, 0x4200A
    mov ax, [fs:esi]
    mov [fs:esi], dx
    out DATA_PORT, eax
l19_8:
    mov ebp, 0xFFFF0000 + (l19_9 - $$)
    mov esi, 0x40040
align 16
    mov al, [es:esi]
    mov [es:esi], dl
    out DATA_PORT, eax
l19_9:
    mov cx, 0x4000
    mov fs, cx
    push word 0x5100
    mov bx, sp
    mov ds, [ss:bx]
    pop bx
    o32 lidt [cs:dualr]
    times 1 nop
    push word 0x40F0
    mov bx, sp
    mov fs, [ss:bx]
    pop bx
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x4000
    lss esp, [cs:lss_x]
    times 1 nop
    mov ebp, 0xFFFF0000 + (l19_10 - $$)
    mov ecx, 0x9582F1
    mov ebx, 0xFDAEF44B
    movzx eax, word [es:ebx+ecx*4]
    out DATA_PORT, eax
l19_10:
    mov ebp, 0xFFFF0000 + (l19_11 - $$)
    mov ecx, 0xD957C8B
    mov ebx, 0xC9AAFEDE
    add [fs:ebx+ecx*4], dx
l19_11:
    times 5 nop
    mov ebp, 0xFFFF0000 + (l19_12 - $$)
    mov edi, 0x60004
    movzx eax, byte [gs:edi]
    out DATA_PORT, eax
l19_12:
    push word 0x5100
    push dword 0x12345678
    mov bx, sp
    o32 lgs ebx, [ss:bx]
    pop edx
    pop dx
    times 6 nop
    mov edi, cr0
    or edi, 0x1
    times 4 nop
    mov cr0, edi
    jmp short l19_13
l19_13:
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l19_14 - $$)
    cld
    mov esi, 0x7113
    mov edi, 0x51002
    mov ecx, 0x0
    imul edx, edx, 0x01000193
    aam
    db 0x64
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l19_14:
    mov ebp, 0xFFFF0000 + (l19_15 - $$)
align 16
    mov word [gs:dword 0xFFFF7011], 0xC85D
l19_15:
align 16
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
align 16
    mov ebp, 0xFFFF0000 + (l19_16 - $$)
    mov ebx, 0xFFFFF02E
    times 1 nop
    mov al, [ds:ebx]
    out DATA_PORT, eax
l19_16:
    mov cx, 0x128
    mov gs, cx
    mov cx, 0x48
    mov gs, cx
    times 1 nop
    mov ebp, 0xFFFF0000 + (l19_17 - $$)
    mov ebx, 0xB0F1701D
    mov esi, 0xE434D793
    mov [fs:ebx+esi+0x6AD9A958], edx
l19_17:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_19
z_19:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 14: random, seed 3, case 20
case_20:
BITS 16
    PR 0xCA000014
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_21
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0xFFFF0000 + (l20_1 - $$)
    mov ecx, 0x3233165
    mov ebx, 0xF3783A70
    times 2 nop
    xchg [es:ebx+ecx*4], ax
    out DATA_PORT, eax
l20_1:
align 16
    mov ebp, 0xFFFF0000 + (l20_2 - $$)
    cld
    mov esi, 0x42008
    mov edi, 0x42006
    mov ecx, 0x1
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l20_2:
    mov ebp, 0xFFFF0000 + (l20_3 - $$)
    int 0x21
l20_3:
    mov ebp, 0xFFFF0000 + (l20_4 - $$)
    mov ecx, 0x971EC6
    mov ebx, 0xFDA894EE
    mov [ds:ebx+ecx*4], dx
l20_4:
align 16
    mov ebp, 0xFFFF0000 + (l20_5 - $$)
    mov eax, [ds:dword 0x60003]
    out DATA_PORT, eax
l20_5:
    times 5 nop
    mov ebp, 0xFFFF0000 + (l20_6 - $$)
    cld
    mov esi, 0x50005
    mov edi, 0x51014
    mov ecx, 0x2
    times 5 nop
    a32 movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l20_6:
    mov ebp, 0xFFFF0000 + (l20_7 - $$)
    cld
    mov esi, 0x40043
    mov edi, 0x50006
    mov ecx, 0x1
    a32 movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l20_7:
    times 7 nop
    smsw ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l20_8 - $$)
    cld
    mov esi, 0x48006
    mov edi, 0x41002
    mov ecx, 0x9
    times 7 nop
    db 0x64
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l20_8:
    times 2 nop
    push dword 0x55AA40F0
    o32 pop fs
align 16
    mov ebp, 0xFFFF0000 + (l20_9 - $$)
    mov ebx, 0x42010
    imul edx, edx, 0x01000193
    aam
    mov al, [ds:ebx]
    out DATA_PORT, eax
l20_9:
align 16
    times 2 nop
    mov ebp, 0xFFFF0000 + (l20_10 - $$)
    mov bx, 0x103
    cmp al, [fs:bx]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l20_10:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    jmp dword 0x18:l20_11
l20_11:
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    mov cr0, ecx
    times 2 nop
    call l20_13
    jmp short l20_14
l20_13:
    add dx, 0x1111
    ret
l20_14:
    times 1 nop
    mov ebp, 0xFFFF0000 + (l20_15 - $$)
    add [es:dword 0x60000], dx
l20_15:
    times 5 nop
    smsw ax
    lmsw ax
    times 2 nop
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    mov ebx, cr0
    or ebx, 0x80000001
    mov cr0, ebx
    pushfd
    push dword 0x1000
    push dword l20_16
    o32 iret
l20_16:
    times 1 nop
    push dword 0x55AA00C8
    o32 pop gs
    times 7 nop
    mov ebp, 0xFFFF0000 + (l20_17 - $$)
    mov ebx, 0x78ED65F5
    mov esi, 0x4E637329
    times 3 nop
    mov [gs:ebx+esi+0x38B126E4], edx
    mov eax, [gs:ebx+esi+0x38B126E4]
    out DATA_PORT, eax
l20_17:
    mov ebp, 0xFFFF0000 + (l20_18 - $$)
    mov ecx, 0xD4967F5
    mov ebx, 0xCADF6055
    cmp ax, [es:ebx+ecx*4]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l20_18:
    mov ebp, 0xFFFF0000 + (l20_19 - $$)
    cld
    mov esi, 0x50035
    mov edi, 0x4004B
    mov ecx, 0x2
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l20_19:
    push ax
    push dx
    pop ax
    pop dx
    mov ebp, 0xFFFF0000 + (l20_20 - $$)
    imul edx, edx, 0x01000193
    aam
    mov ax, [es:dword 0x50009]
    out DATA_PORT, eax
l20_20:
    push ax
    push dx
    pop ax
    pop dx
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_20
z_20:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 15: random, seed 3, case 21
case_21:
BITS 16
    PR 0xCA000015
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_22
    xor ax, ax
    mov ds, ax
    call dual_put
    push ax
    push dx
    pop ax
    pop dx
align 16
    push word 0x40F0
    pop fs
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    call 0x1000:l21_1
l21_1:
    pop dx
    pop cx
    mov ebp, 0xFFFF0000 + (l21_2 - $$)
    mov ebx, 0x41F96
    mov ax, [ds:ebx+0x6F]
    out DATA_PORT, eax
l21_2:
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    jmp 0x1000:l21_3
l21_3:
    push word 0x5100
    mov bx, sp
    mov gs, [ss:bx]
    pop bx
    mov cx, 0x5100
    mov ds, cx
    mov ebp, 0xFFFF0000 + (l21_4 - $$)
    mov esi, 0x10112
    mov eax, [fs:esi]
    out DATA_PORT, eax
l21_4:
    push es
    pop dx
    mov ax, es
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l21_5 - $$)
    mov ebx, 0xFFFEEFD3
    times 7 nop
    mov ax, [gs:ebx+0x6D]
    out DATA_PORT, eax
l21_5:
    times 3 nop
    mov ebp, 0xFFFF0000 + (l21_6 - $$)
    mov esi, 0x1010B
    mov eax, [fs:esi]
    out DATA_PORT, eax
l21_6:
    mov eax, esp
    out DATA_PORT, eax
    mov eax, cr0
    or eax, 0x1
    mov cr0, eax
    times 6 nop
    mov ebp, 0xFFFF0000 + (l21_8 - $$)
    add [fs:dword 0xFFFFF145], dx
l21_8:
    mov ebp, 0xFFFF0000 + (l21_9 - $$)
    mov ebx, 0xF10F
align 16
    mov ax, [fs:ebx]
    out DATA_PORT, eax
l21_9:
    mov ebp, 0xFFFF0000 + (l21_10 - $$)
    cld
    mov esi, 0xFFFFF102
    mov edi, 0x51008
    mov ecx, 0x1
    times 1 nop
    db 0x64
    a32 rep lodsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l21_10:
    times 7 nop
    mov ebp, 0xFFFF0000 + (l21_11 - $$)
    mov ebx, 0xFFFFEFD0
    movzx eax, byte [gs:ebx+0x43]
    out DATA_PORT, eax
l21_11:
    imul edx, edx, 0x01000193
    aam
    pusha
    mov dx, ax
    popa
    push dword 0x55AA00C8
    o32 pop gs
    times 1 nop
    mov dx, 0x48
    mov ss, dx
    mov esp, 0x7E00
    times 1 nop
    mov dx, 0x10
    mov ss, dx
    mov esp, 0x57E00
    mov eax, esp
    out DATA_PORT, eax
align 16
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov dword [cs:l21_12_m], 0x10000000 + l21_12
    jmp far [cs:l21_12_m]
l21_12_m: dd 0
l21_12:
    times 4 nop
    mov eax, cr0
    or eax, 0x1
    mov cr0, eax
    jmp short l21_13
l21_13:
    mov ebp, 0xFFFF0000 + (l21_14 - $$)
    mov ebx, 0xB0260D98
    mov esi, 0xA382B13C
align 16
    mov eax, [fs:ebx+esi+0xAC53923D]
    out DATA_PORT, eax
l21_14:
    push word 0x68
    push word 0x1234
    lgs bx, [esp]
    pop edx
    imul edx, edx, 0x01000193
    aam
    push word 0x50
    push dword 0x12345678
    o32 lfs ebx, [esp]
    pop edx
    pop dx
    mov ebp, 0xFFFF0000 + (l21_15 - $$)
    mov bx, 0xF135
    mov si, 0xED6
    times 3 nop
    mov [fs:bx+si], edx
l21_15:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_21
z_21:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 16: random, seed 3, case 22
case_22:
BITS 16
    PR 0xCA000016
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_23
    xor ax, ax
    mov ds, ax
    call dual_put
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    mov cx, 0x4FF0
    mov gs, cx
    mov ebp, 0xFFFF0000 + (l22_1 - $$)
    mov esi, 0xFFFF0109
    mov byte [gs:esi], 0x6B
l22_1:
    mov ebp, 0xFFFF0000 + (l22_2 - $$)
    mov edi, 0xFFFF8107
    movzx eax, byte [gs:edi]
    out DATA_PORT, eax
l22_2:
    times 5 nop
    mov cx, 0x3FF0
    mov gs, cx
    mov ebp, 0xFFFF0000 + (l22_3 - $$)
    cld
    mov esi, 0x40017
    mov edi, 0x604F
    mov ecx, 0xC
    imul edx, edx, 0x01000193
    aam
    db 0x64
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l22_3:
    mov ebp, 0xFFFF0000 + (l22_4 - $$)
    mov ebx, 0x47FA6
    mov eax, [es:ebx+0x71]
    mov [es:ebx+0x71], edx
    out DATA_PORT, eax
l22_4:
    pushad
    mov edx, eax
    popad
    times 1 nop
    mov ebp, 0xFFFF0000 + (l22_5 - $$)
    mov ecx, 0x1033776
    mov ebx, 0xFBF7A23D
    mov al, [es:ebx+ecx*4]
    out DATA_PORT, eax
l22_5:
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l22_6 - $$)
    mov edi, 0x40056
    add [ds:edi], dl
l22_6:
    times 6 nop
    mov ebp, 0xFFFF0000 + (l22_7 - $$)
    mov edi, 0x6043
    add [fs:edi], dx
l22_7:
    mov ebp, 0xFFFF0000 + (l22_8 - $$)
    mov ebx, 0x50026
    mov dword [fs:ebx], 0x7659073D
l22_8:
    smsw ax
    movzx eax, ax
    out DATA_PORT, eax
    smsw ax
    lmsw ax
    times 6 nop
    mov ebp, 0xFFFF0000 + (l22_9 - $$)
    times 3 nop
    inc byte [es:dword 0x4FFF0]
l22_9:
    call l22_10
    jmp short l22_11
l22_10:
    add dx, 0x1111
    ret
l22_11:
    mov ebp, 0xFFFF0000 + (l22_12 - $$)
    cld
    mov esi, 0x50010
    mov edi, 0x40FF2
    mov ecx, 0x2
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l22_12:
    o32 lgdt [cs:gdtr_x]
    times 3 nop
    mov ebx, cr0
    or ebx, 0x1
    times 3 nop
    mov cr0, ebx
    call 0x18:l22_13
l22_13:
    add sp, 4
align 16
    mov edx, cr0
    and edx, 0x7FFFFFFE
    mov cr0, edx
    push dword 0x1000
    push dword l22_14
    o32 retf
l22_14:
    push word 0x40F0
    mov bx, sp
    mov gs, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l22_15 - $$)
    cld
    mov esi, 0x41007
    mov edi, 0x51007
    mov ecx, 0xC
    times 4 nop
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l22_15:
align 16
    mov ebx, cr0
    or ebx, 0x80000001
    mov cr0, ebx
    jmp short l22_16
l22_16:
align 16
    mov ebp, 0xFFFF0000 + (l22_17 - $$)
    mov ecx, 0x99AEC5
    mov ebx, 0xFD9955E9
    cmp al, [gs:ebx+ecx*4]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l22_17:
    mov ebp, 0xFFFF0000 + (l22_18 - $$)
    mov esi, 0x42004
    times 7 nop
    xchg [es:esi], al
    out DATA_PORT, eax
l22_18:
    push word 0x68
    mov bx, sp
    mov es, [ss:bx]
    pop bx
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_22
z_22:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 17: random, seed 3, case 23
case_23:
BITS 16
    PR 0xCA000017
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_24
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0xFFFF0000 + (l23_1 - $$)
    mov edi, 0x60006
    mov al, [gs:edi]
    mov [gs:edi], dl
    out DATA_PORT, eax
l23_1:
    imul edx, edx, 0x01000193
    aam
    pusha
    mov dx, ax
    popa
    pusha
    mov dx, ax
    popa
    mov ebp, 0xFFFF0000 + (l23_2 - $$)
    mov ebx, 0x42009
    times 7 nop
    cmp ax, [es:ebx]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l23_2:
    mov dx, 0x0
    times 2 nop
    mov ss, dx
    mov esp, 0x7E00
    imul edx, edx, 0x01000193
    aam
    mov cx, 0x3FF0
align 16
    mov ds, cx
    times 2 nop
    mov cx, 0x4FF0
    times 3 nop
    mov ds, cx
    mov cx, 0x3FF0
    mov ds, cx
    mov ebp, 0xFFFF0000 + (l23_3 - $$)
    mov ebx, 0xB26BB959
    times 2 nop
    add [ds:ebx+0x4D9447A5], dx
l23_3:
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l23_4 - $$)
    imul edx, edx, 0x01000193
    aam
    add [fs:word 0x604E], edx
l23_4:
    times 7 nop
    mov ebp, 0xFFFF0000 + (l23_5 - $$)
    int 0x21
l23_5:
    mov ebp, 0xFFFF0000 + (l23_6 - $$)
    mov bx, 0x810D
    mov al, [ds:bx]
    out DATA_PORT, eax
l23_6:
    mov ebp, 0xFFFF0000 + (l23_7 - $$)
    mov ebx, 0x40034
    mov [fs:ebx+0xE], dl
l23_7:
    mov ebp, 0xFFFF0000 + (l23_8 - $$)
    mov ebx, 0x5B71ED15
    mov esi, 0xAE8294C8
    mov al, [es:ebx+esi+0xF6107E24]
    mov [es:ebx+esi+0xF6107E24], dl
    out DATA_PORT, eax
l23_8:
    times 6 nop
    mov esi, cr0
    or esi, 0x1
    mov cr0, esi
    jmp 0x170:l23_9
l23_9:
    mov cx, 0x58
    mov es, cx
    mov ebp, 0xFFFF0000 + (l23_10 - $$)
    mov ecx, 0xE0399CA
    mov ebx, 0xC7F1B9E3
    times 4 nop
    inc byte [ds:ebx+ecx*4]
l23_10:
    mov ebp, 0xFFFF0000 + (l23_11 - $$)
    cld
    mov esi, 0x3810D
    mov edi, 0x38012
    mov ecx, 0x70001
    rep stosb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l23_11:
    o32 lidt [cs:dualr]
    mov ebp, 0xFFFF0000 + (l23_12 - $$)
    int 0x21
l23_12:
    times 2 nop
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp dword 0x18:l23_13
l23_13:
    mov ebp, 0xFFFF0000 + (l23_14 - $$)
    mov ebx, 0x20004
    mov ax, [es:ebx]
    out DATA_PORT, eax
l23_14:
    times 4 nop
    mov ebp, 0xFFFF0000 + (l23_15 - $$)
    mov edi, 0x105
    mov eax, [ds:edi]
    out DATA_PORT, eax
l23_15:
    times 6 nop
    mov ebp, 0xFFFF0000 + (l23_16 - $$)
    mov edi, 0x60013
    movzx eax, word [gs:edi]
    out DATA_PORT, eax
l23_16:
    mov ebp, 0xFFFF0000 + (l23_17 - $$)
    mov esi, 0x1
    mov [es:esi], edx
l23_17:
    mov ebp, 0xFFFF0000 + (l23_18 - $$)
    mov esi, 0xFFFC6016
    times 1 nop
    mov eax, [es:esi]
    out DATA_PORT, eax
l23_18:
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov edi, cr0
    and edi, 0x7FFFFFFE
align 16
    mov cr0, edi
    jmp 0x1000:l23_19
l23_19:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_23
z_23:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 18: random, seed 3, case 24
case_24:
BITS 16
    PR 0xCA000018
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_25
    xor ax, ax
    mov ds, ax
    call dual_put
    times 1 nop
    push word 0x5100
    pop es
    push word 0x600
    push dword 0x12345678
    mov bx, sp
    o32 lgs ebx, [ss:bx]
    pop edx
    pop dx
    times 7 nop
    mov ebp, 0xFFFF0000 + (l24_1 - $$)
    mov ecx, 0x3344251
    mov ebx, 0xF332B6BC
    times 3 nop
    add [gs:ebx+ecx*4], dl
l24_1:
    push word 0x600
    mov bx, sp
    mov ds, [ss:bx]
    pop bx
    push word 0x5000
    mov bx, sp
    mov es, [ss:bx]
    pop bx
    mov cx, 0x4200
    mov es, cx
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    mov cx, 0x4000
    imul edx, edx, 0x01000193
    aam
    mov gs, cx
    imul edx, edx, 0x01000193
    aam
    mov dx, 0x4000
    mov ss, dx
    mov esp, 0x7E00
    mov eax, cr0
    or eax, 0x1
    mov cr0, eax
    jmp dword 0x8:l24_3
l24_3:
BITS 32
    mov ebp, 0xFFFF0000 + (l24_4 - $$)
    movzx eax, byte [es:0xE]
    out DATA_PORT, eax
l24_4:
    jmp word 0x28:l24_2
BITS 16
l24_2:
    clts
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l24_5 - $$)
    mov edi, 0xFFFFE010
    times 1 nop
    xchg [es:edi], al
    out DATA_PORT, eax
l24_5:
    mov edx, cr0
    and edx, 0x7FFFFFFE
align 16
    mov cr0, edx
    mov dword [cs:l24_6_m], 0x10000000 + l24_6
    jmp far [cs:l24_6_m]
l24_6_m: dd 0
l24_6:
    mov eax, cr0
    or eax, 0x1
    mov cr0, eax
    jmp dword 0x18:l24_7
l24_7:
    mov ebp, 0xFFFF0000 + (l24_8 - $$)
    mov ebx, 0x31CA588A
    mov esi, 0x6CF7B0FA
    mov al, [es:ebx+esi+0x613ED6A7]
    out DATA_PORT, eax
l24_8:
    times 4 nop
    push word 0x48
    mov bx, sp
    mov ds, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l24_9 - $$)
    mov edi, 0x40FF8
    movzx eax, word [fs:edi]
    out DATA_PORT, eax
l24_9:
    mov ebp, 0xFFFF0000 + (l24_10 - $$)
    mov ebx, 0x1FF9
    times 3 nop
    mov al, [ds:ebx]
    mov [ds:ebx], dl
    out DATA_PORT, eax
l24_10:
    mov ebp, 0xFFFF0000 + (l24_11 - $$)
    mov eax, [ds:word 0x1001]
    mov [ds:word 0x1001], edx
    out DATA_PORT, eax
l24_11:
    mov ebp, 0xFFFF0000 + (l24_12 - $$)
    mov bx, 0x1F19
    inc dword [ds:bx+0xE4]
l24_12:
    times 2 nop
    pushad
    mov edx, eax
    popad
    times 4 nop
    mov cx, 0x48
    mov fs, cx
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    mov cr0, ecx
    mov dword [cs:l24_13_m], 0x10000000 + l24_13
    jmp far [cs:l24_13_m]
l24_13_m: dd 0
l24_13:
align 16
    mov ebp, 0xFFFF0000 + (l24_14 - $$)
align 16
    movzx eax, byte [gs:dword 0x1000F]
    out DATA_PORT, eax
l24_14:
    times 7 nop
    mov word [cs:lm_x], 0x11
    times 6 nop
    lmsw [cs:lm_x]
    call 0x28:l24_15
l24_15:
    pop dx
    pop cx
    call l24_16
    jmp short l24_17
l24_16:
    add dx, 0x1111
    ret
l24_17:
    times 5 nop
    mov ebp, 0xFFFF0000 + (l24_18 - $$)
    mov esi, 0xFF0
    times 1 nop
    inc dword [ds:esi]
l24_18:
    times 4 nop
    mov ebp, 0xFFFF0000 + (l24_19 - $$)
    cld
    mov esi, 0x30016
    mov edi, 0xE020
    mov ecx, 0x5
    imul edx, edx, 0x01000193
    aam
    db 0x64
    rep lodsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l24_19:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_24
z_24:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 19: random, seed 3, case 25
case_25:
BITS 16
    PR 0xCA000019
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_26
    xor ax, ax
    mov ds, ax
    call dual_put
    times 7 nop
    push word 0x5100
    pop es
    mov ebp, 0xFFFF0000 + (l25_1 - $$)
    cld
    mov esi, 0x4004F
    mov edi, 0xFFFFF00B
    mov ecx, 0x0
    a32 stosw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l25_1:
    mov ebp, 0xFFFF0000 + (l25_2 - $$)
    mov edi, 0x41006
    mov al, [fs:edi]
    out DATA_PORT, eax
l25_2:
    mov cx, 0x4000
    times 2 nop
    mov gs, cx
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l25_3 - $$)
    mov esi, 0x4004B
    mov eax, [fs:esi]
    mov [fs:esi], edx
    out DATA_PORT, eax
l25_3:
align 16
    mov ebp, 0xFFFF0000 + (l25_4 - $$)
    mov bx, 0xF15
    mov dword [gs:bx+0xEB], 0x836754D4
l25_4:
align 16
    mov ebp, 0xFFFF0000 + (l25_5 - $$)
    cld
    mov esi, 0x4FFFA
    mov edi, 0xFFFFF00A
    mov ecx, 0x2
    db 0x64
    a32 rep lodsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l25_5:
    mov ebp, 0xFFFF0000 + (l25_6 - $$)
    mov edi, 0x4004D
    times 2 nop
    cmp ax, [fs:edi]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l25_6:
    times 7 nop
    push word 0x8496
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l25_7 - $$)
align 16
    mov word [fs:dword 0x48006], 0xA9DB
l25_7:
    mov esi, cr0
    or esi, 0x1
    mov cr0, esi
    jmp dword 0x1000:l25_8
l25_8:
    times 4 nop
    push word 0x50
    push dword 0x12345678
    mov bx, sp
    o32 lds ebx, [ss:bx]
    pop edx
    pop dx
    times 3 nop
    mov ebp, 0xFFFF0000 + (l25_9 - $$)
    cld
    mov esi, 0x48015
    mov edi, 0xFFFFEFF3
    mov ecx, 0xC
    db 0x64
    a32 rep lodsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l25_9:
    push word 0x140
    push word 0x1234
    mov bx, sp
    les bx, [ss:bx]
    pop edx
    call l25_10
    jmp short l25_11
l25_10:
    add dx, 0x1111
    ret
l25_11:
    push word 0xD0
    push dword 0x12345678
    mov bx, sp
    o32 lfs ebx, [ss:bx]
    pop edx
    pop dx
align 16
    mov ebp, 0xFFFF0000 + (l25_12 - $$)
    cld
    mov esi, 0xFFFC6047
    mov edi, 0x48001
    mov ecx, 0x2
align 16
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l25_12:
    mov ebp, 0xFFFF0000 + (l25_13 - $$)
    mov edi, 0xFF5
    mov eax, [fs:edi]
    out DATA_PORT, eax
l25_13:
    mov ebp, 0xFFFF0000 + (l25_14 - $$)
    mov ecx, 0xBC0A0A0
    mov ebx, 0xD1027D93
    inc byte [es:ebx+ecx*4]
l25_14:
    call l25_15
    jmp short l25_16
l25_15:
    add dx, 0x1111
    ret
l25_16:
    pusha
    mov dx, ax
    popa
    push word 0x20
    pop ds
align 16
    mov ebp, 0xFFFF0000 + (l25_17 - $$)
    mov esi, 0x50007
    inc word [es:esi]
l25_17:
    mov ebp, 0xFFFF0000 + (l25_18 - $$)
    mov bx, 0x6017
    mov [ds:bx], dl
    mov al, [ds:bx]
    out DATA_PORT, eax
l25_18:
    times 3 nop
    push word 0x1304
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 0xD0
    push word 0x1234
    mov bx, sp
    les bx, [ss:bx]
    pop edx
    mov dx, 0x58
    mov ss, dx
    mov esp, 0x7E00
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_25
z_25:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 1a: random, seed 3, case 26
case_26:
BITS 16
    PR 0xCA00001A
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_27
    xor ax, ax
    mov ds, ax
    call dual_put
    pusha
    mov dx, ax
    popa
    mov ebp, 0xFFFF0000 + (l26_1 - $$)
    mov ebx, 0x40FF5
    times 1 nop
    cmp ax, [es:ebx]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l26_1:
    mov ebp, 0xFFFF0000 + (l26_2 - $$)
    mov esi, 0x41014
    movzx eax, word [fs:esi]
    out DATA_PORT, eax
l26_2:
    mov esi, cr0
    or esi, 0x80000001
    times 3 nop
    mov cr0, esi
    jmp short l26_3
l26_3:
    mov ebp, 0xFFFF0000 + (l26_4 - $$)
    mov ecx, 0x1DAC48D
    mov ebx, 0xF898EDD6
    mov [fs:ebx+ecx*4], edx
    mov eax, [fs:ebx+ecx*4]
    out DATA_PORT, eax
l26_4:
align 16
    mov ebp, 0xFFFF0000 + (l26_5 - $$)
    mov ebx, 0x4FFF3
    times 6 nop
    movzx eax, word [es:ebx+0x9]
    out DATA_PORT, eax
l26_5:
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l26_6 - $$)
    mov edi, 0x40FF3
    mov [gs:edi], dl
l26_6:
    times 4 nop
    mov cx, 0x50
    mov es, cx
    times 7 nop
    push eax
    push edx
    pop eax
    pop edx
    times 2 nop
    push word 0xD0
    pop fs
    mov ebp, 0xFFFF0000 + (l26_7 - $$)
    mov ebx, 0xB85725A3
    times 3 nop
    mov al, [fs:ebx+0x47A9DA64]
    out DATA_PORT, eax
l26_7:
align 16
    mov eax, cr0
    mov cr0, eax
    pusha
    mov dx, ax
    popa
    times 7 nop
    mov ebp, 0xFFFF0000 + (l26_8 - $$)
    mov ecx, 0x70AD33F
    mov ebx, 0xE3D11314
    mov ax, [fs:ebx+ecx*4]
    out DATA_PORT, eax
l26_8:
    mov ebp, 0xFFFF0000 + (l26_9 - $$)
    mov ebx, 0x69538F0D
    add [fs:ebx+0x96ACF0FF], dx
l26_9:
align 16
    push dword 0x55AA0060
    o32 pop ds
    push word 0xB8
    mov bx, sp
    mov es, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l26_10 - $$)
    mov ebx, 0x7E9CD4D5
    mov esi, 0xD0C05EBA
    times 7 nop
    mov eax, [ds:ebx+esi+0xB0A2CC74]
    out DATA_PORT, eax
l26_10:
    push word 0x1BBB
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 0x10
    push word 0x1234
    mov bx, sp
    lgs bx, [ss:bx]
    pop edx
    times 3 nop
    mov ebp, 0xFFFF0000 + (l26_11 - $$)
    cld
    mov esi, 0x11012
    mov edi, 0x1002B
    mov ecx, 0x2
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l26_11:
    times 1 nop
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ebp, 0xFFFF0000 + (l26_13 - $$)
    mov ebx, 0xA4BE7663
    cmp eax, [ds:ebx+0x5B41899F]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l26_13:
    times 2 nop
    mov cx, 0x4000
    mov fs, cx
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l26_14 - $$)
    mov bx, 0xCF8D
    mov si, 0x5080
    mov [fs:bx+si], edx
    mov eax, [fs:bx+si]
    out DATA_PORT, eax
l26_14:
align 16
    mov ebp, 0xFFFF0000 + (l26_15 - $$)
    mov ebx, 0xC68D2B66
    movzx eax, byte [gs:ebx+0x3978D4AF]
    out DATA_PORT, eax
l26_15:
    push word 0x4200
    pop gs
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_26
z_26:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 1b: random, seed 3, case 27
case_27:
BITS 16
    PR 0xCA00001B
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_28
    xor ax, ax
    mov ds, ax
    call dual_put
    times 7 nop
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    times 2 nop
    mov ebp, 0xFFFF0000 + (l27_1 - $$)
    mov al, [gs:dword 0x51017]
    mov [gs:dword 0x51017], dl
    out DATA_PORT, eax
l27_1:
    mov ebp, 0xFFFF0000 + (l27_2 - $$)
    mov edi, 0x41FF9
    inc dword [es:edi]
l27_2:
    imul edx, edx, 0x01000193
    aam
    push word 0x4000
    push word 0x1234
    mov bx, sp
    lds bx, [ss:bx]
    pop edx
    mov dx, 0x4000
    mov ss, dx
    mov esp, 0x7E00
    mov ebp, 0xFFFF0000 + (l27_3 - $$)
    mov ebx, 0x10002
    mov [ds:ebx], dx
l27_3:
    push word 0x40F0
    mov bx, sp
    mov fs, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l27_4 - $$)
    mov esi, 0x102
align 16
    inc dword [fs:esi]
l27_4:
    push word 0x600
    pop ds
    times 6 nop
    mov ebp, 0xFFFF0000 + (l27_5 - $$)
    mov edi, 0x40007
    inc byte [gs:edi]
l27_5:
    smsw ax
    or al, 1
    times 5 nop
    lmsw ax
    mov ebp, 0xFFFF0000 + (l27_7 - $$)
    mov ecx, 0x69BA65C
    mov ebx, 0xE59166D0
    movzx eax, byte [ds:ebx+ecx*4]
    out DATA_PORT, eax
l27_7:
    times 5 nop
    mov ebp, 0xFFFF0000 + (l27_8 - $$)
    mov ebx, 0x6055
    times 4 nop
    mov [gs:ebx], dx
    mov ax, [gs:ebx]
    out DATA_PORT, eax
l27_8:
    mov ebp, 0xFFFF0000 + (l27_9 - $$)
    mov esi, 0x50013
    add [es:esi], dx
l27_9:
    times 1 nop
    mov ebp, 0xFFFF0000 + (l27_10 - $$)
    cld
    mov esi, 0x3C009
    mov edi, 0x60002
    mov ecx, 0xC
    a32 rep lodsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l27_10:
    times 5 nop
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    xchg ebx, ebp
    xchg ebx, ebp
    mov cr0, ecx
    push dword 0x1000
    push dword l27_11
    o32 retf
l27_11:
    times 4 nop
    push word 0x40F0
    mov bx, sp
    mov gs, [ss:bx]
    pop bx
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l27_12 - $$)
    mov ebx, 0xFFFC5153
    times 3 nop
    mov [gs:ebx], dx
l27_12:
    mov ebp, 0xFFFF0000 + (l27_13 - $$)
    mov ecx, 0x25604E7
    mov ebx, 0xF6A43D6A
    times 7 nop
    mov al, [gs:ebx+ecx*4]
    out DATA_PORT, eax
l27_13:
    times 1 nop
    mov ebp, 0xFFFF0000 + (l27_14 - $$)
    cld
    mov esi, 0x3A00B
    mov edi, 0x4FFFC
    mov ecx, 0x2
    a32 stosb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l27_14:
align 16
    mov ebp, 0xFFFF0000 + (l27_15 - $$)
align 16
    mov eax, [ds:dword 0x4200F]
    out DATA_PORT, eax
l27_15:
    mov ebp, 0xFFFF0000 + (l27_16 - $$)
    mov dword [gs:dword 0xFFFFF103], 0xBDB2B95B
l27_16:
    times 7 nop
    mov ebp, 0xFFFF0000 + (l27_17 - $$)
    mov ecx, 0x1BC1E95
    mov ebx, 0xF91325EF
align 16
    mov al, [ds:ebx+ecx*4]
    mov [ds:ebx+ecx*4], dl
    out DATA_PORT, eax
l27_17:
    mov ebp, 0xFFFF0000 + (l27_18 - $$)
    cld
    mov esi, 0x4A012
    mov edi, 0x51007
    mov ecx, 0xC
    a32 rep stosw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l27_18:
    mov cx, 0x4200
    mov ds, cx
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_27
z_27:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 1c: random, seed 3, case 28
case_28:
BITS 16
    PR 0xCA00001C
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_29
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0xFFFF0000 + (l28_1 - $$)
    mov ebx, 0x23E56D20
    movzx eax, word [es:ebx+0xDC1FA2EA]
    out DATA_PORT, eax
l28_1:
    imul edx, edx, 0x01000193
    aam
    pusha
    mov dx, ax
    popa
    times 5 nop
    mov dx, 0x0
    mov ss, dx
    mov esp, 0x7E00
    times 3 nop
    mov ebp, 0xFFFF0000 + (l28_2 - $$)
    cld
    mov esi, 0x50002
    mov edi, 0x50003
    mov ecx, 0x3
    times 7 nop
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l28_2:
    mov ebx, cr0
    or ebx, 0x1
    times 4 nop
    mov cr0, ebx
    jmp short l28_3
l28_3:
    mov eax, esp
    out DATA_PORT, eax
    push word 0x60
    push dword 0x12345678
    mov bx, sp
    o32 lfs ebx, [ss:bx]
    pop edx
    pop dx
    mov ebp, 0xFFFF0000 + (l28_4 - $$)
    cld
    mov esi, 0x4004C
    mov edi, 0x51004
    mov ecx, 0x3
    a32 rep lodsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l28_4:
    mov cx, 0x58
    mov ds, cx
    smsw ax
    movzx eax, ax
    out DATA_PORT, eax
    push word 0x10
    push dword 0x12345678
    mov bx, sp
    o32 lfs ebx, [ss:bx]
    pop edx
    pop dx
    mov ebp, 0xFFFF0000 + (l28_5 - $$)
    mov ebx, 0x3FFCF
    mov byte [es:ebx+0x29], 0xEF
l28_5:
    mov eax, cr0
    out DATA_PORT, eax
    call l28_6
    jmp short l28_7
l28_6:
    add dx, 0x1111
    ret
l28_7:
    times 5 nop
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov ebp, 0xFFFF0000 + (l28_9 - $$)
    cld
    mov esi, 0x47
    mov edi, 0x41007
    mov ecx, 0x1
    times 6 nop
    a32 rep stosd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l28_9:
    push word 0x3FF0
    push dword 0x12345678
    mov bx, sp
    o32 les ebx, [ss:bx]
    pop edx
    pop dx
    push ax
    push dx
    pop ax
    pop dx
    mov ebp, 0xFFFF0000 + (l28_10 - $$)
    mov ecx, 0x47425A3
    mov ebx, 0xEE34697D
    times 3 nop
    mov [fs:ebx+ecx*4], edx
l28_10:
    mov ebp, 0xFFFF0000 + (l28_11 - $$)
    mov ebx, 0x9B01F71
    mov esi, 0xE0525A0E
    movzx eax, byte [es:ebx+esi+0x15FE87AB]
    out DATA_PORT, eax
l28_11:
    smsw ax
    or al, 1
    lmsw ax
    push word 0x1000
    push word l28_12
    retf
l28_12:
    push word 0x148
    mov bx, sp
    mov gs, [ss:bx]
    pop bx
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l28_13 - $$)
    mov di, 0x14E
    times 2 nop
    movzx eax, byte [es:di]
    out DATA_PORT, eax
l28_13:
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    mov ebp, 0xFFFF0000 + (l28_14 - $$)
    times 6 nop
    mov ax, [fs:word 0x6052]
    out DATA_PORT, eax
l28_14:
    mov ebp, 0xFFFF0000 + (l28_15 - $$)
    cld
    mov esi, 0x1FFF
    mov edi, 0x1010E
    mov ecx, 0x2
    a32 rep lodsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l28_15:
    mov ebp, 0xFFFF0000 + (l28_16 - $$)
    mov ecx, 0x97D1241
    mov ebx, 0xDA0BB705
    mov eax, [ds:ebx+ecx*4]
    out DATA_PORT, eax
l28_16:
    mov ebp, 0xFFFF0000 + (l28_17 - $$)
    mov bx, 0x6F2B
    mov si, 0x91DC
    mov [es:bx+si], dx
    mov ax, [es:bx+si]
    out DATA_PORT, eax
l28_17:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_28
z_28:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 1d: random, seed 3, case 29
case_29:
BITS 16
    PR 0xCA00001D
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_30
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0xFFFF0000 + (l29_1 - $$)
    cld
    mov esi, 0x604F
    mov edi, 0x4100C
    mov ecx, 0x2
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l29_1:
    times 1 nop
    smsw ax
    or al, 1
    lmsw ax
    push dword 0x180000 + l29_2
    retf
    nop
l29_2:
    mov ebp, 0xFFFF0000 + (l29_3 - $$)
    times 2 nop
    add [gs:dword 0x604C], dl
l29_3:
    times 1 nop
    mov ebp, 0xFFFF0000 + (l29_4 - $$)
    mov esi, 0x48016
    mov [ds:esi], dl
l29_4:
    mov ebp, 0xFFFF0000 + (l29_5 - $$)
    cld
    mov esi, 0x6013
    mov edi, 0x50017
    mov ecx, 0xC
    times 5 nop
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l29_5:
align 16
    mov dx, 0x58
    xchg ebx, ebp
    xchg ebx, ebp
    mov ss, dx
    mov esp, 0x7E00
    mov ebp, 0xFFFF0000 + (l29_6 - $$)
    cld
    mov esi, 0x60010
    mov edi, 0x40FF9
    mov ecx, 0x9
    times 6 nop
    a32 rep lodsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l29_6:
    times 6 nop
    push dword 0x55AA00C8
    o32 pop es
    push word 0x148
    pop gs
    push ds
    pop dx
    mov ax, ds
    movzx eax, ax
    out DATA_PORT, eax
align 16
    push word 0x48
    pop ds
    mov cx, 0x10
    mov fs, cx
    mov eax, cr0
    mov cr0, eax
    push word 0xC8
    pop gs
    mov ebx, cr0
    and ebx, 0x7FFFFFFE
    xchg ebx, ebp
    xchg ebx, ebp
    mov cr0, ebx
    push word 0x5100
    push word 0x1234
    lds bx, [esp]
    pop edx
    mov eax, cr0
    or eax, 0x1
    mov cr0, eax
    pushfd
    push dword 0x1000
    push dword l29_8
    o32 iret
l29_8:
    times 7 nop
    mov ebp, 0x1234
    enter 32, 0
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    imul edx, edx, 0x01000193
    aam
    pusha
    mov dx, ax
    popa
    mov ebp, 0xFFFF0000 + (l29_9 - $$)
    mov ebx, 0x6DBA85CC
    imul edx, edx, 0x01000193
    aam
    xchg [fs:ebx+0x92499A2D], al
    out DATA_PORT, eax
l29_9:
    mov ebp, 0xFFFF0000 + (l29_10 - $$)
    cld
    mov esi, 0xFFFF0003
    mov edi, 0x11012
    mov ecx, 0x5
    times 1 nop
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l29_10:
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    mov cr0, ecx
    push word 0x1000
    push word l29_11
    retf
l29_11:
align 16
    push word 0x3FF0
    pop fs
    times 1 nop
    mov dx, 0x4000
align 16
    mov ss, dx
    mov esp, 0x7E00
    mov word [cs:lm_x], 0x11
    imul edx, edx, 0x01000193
    aam
    lmsw [cs:lm_x]
    jmp short l29_12
l29_12:
    times 3 nop
    mov ebp, 0xFFFF0000 + (l29_13 - $$)
    int 0x21
l29_13:
    times 5 nop
    mov ebp, 0xFFFF0000 + (l29_14 - $$)
    cld
    mov esi, 0xF012
    mov edi, 0xFF2
    mov ecx, 0x2
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l29_14:
    times 1 nop
    mov ebp, 0xFFFF0000 + (l29_15 - $$)
    mov ebx, 0x10026
    mov [gs:ebx], dl
    mov al, [gs:ebx]
    out DATA_PORT, eax
l29_15:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_29
z_29:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 1e: random, seed 3, case 30
case_30:
BITS 16
    PR 0xCA00001E
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_31
    xor ax, ax
    mov ds, ax
    call dual_put
    times 7 nop
    push eax
    push edx
    pop eax
    pop edx
    times 4 nop
    imul edx, edx, 0x01000193
    aam
    clts
align 16
    mov cx, 0x5100
    times 4 nop
    mov fs, cx
    mov cx, 0x4000
    mov gs, cx
align 16
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    push word 0x3FF0
    pop fs
    times 3 nop
    mov ebp, 0xFFFF0000 + (l30_1 - $$)
    mov ebx, 0xB0B967CF
    mov esi, 0x871ACBC7
    mov byte [es:ebx+esi+0xC8304C6B], 0x51
l30_1:
    times 7 nop
    mov ebp, 0xFFFF0000 + (l30_2 - $$)
    mov ecx, 0x7296867
    mov ebx, 0xE35C5F7B
align 16
    cmp eax, [fs:ebx+ecx*4]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l30_2:
    mov ebp, 0xFFFF0000 + (l30_3 - $$)
    mov ebx, 0xFFFD
    xchg [gs:ebx+0x3A], ax
    out DATA_PORT, eax
l30_3:
    times 5 nop
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    mov eax, cr3
    mov cr3, eax
    mov ebp, 0xFFFF0000 + (l30_4 - $$)
    mov ebx, 0x1012C
    mov [fs:ebx], edx
l30_4:
    push word 0x4000
    push dword 0x12345678
    mov bx, sp
    o32 les ebx, [ss:bx]
    pop edx
    pop dx
    times 3 nop
    smsw ax
    movzx eax, ax
    out DATA_PORT, eax
    times 7 nop
    pusha
    mov dx, ax
    popa
    times 1 nop
    mov ebp, 0x1234
    enter 4, 1
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    push dword 0x55AA4FF0
    o32 pop ds
    times 5 nop
    mov ebp, 0xFFFF0000 + (l30_5 - $$)
    mov ebx, 0xFFFFFF9F
    times 3 nop
    add [gs:ebx+0x76], dl
l30_5:
    mov ebx, cr0
    or ebx, 0x1
    mov cr0, ebx
    call 0x1000:l30_6
l30_6:
    pop dx
    pop cx
    mov ebp, 0xFFFF0000 + (l30_7 - $$)
    cld
    mov esi, 0x1110
    mov edi, 0xFFFC6041
    mov ecx, 0x3
    a32 rep movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l30_7:
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    mov ebp, 0xFFFF0000 + (l30_8 - $$)
    mov ebx, 0x2EC00DF0
    mov esi, 0x7E0325FB
    mov [gs:ebx+esi+0x53392C24], dx
l30_8:
    mov dx, 0x148
    times 7 nop
    mov ss, dx
    mov esp, 0x57E00
    times 2 nop
    mov ebp, 0xFFFF0000 + (l30_9 - $$)
    cld
    mov esi, 0x108
    mov edi, 0x10026
    mov ecx, 0xC
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l30_9:
align 16
    mov dx, 0x148
    mov ss, dx
    mov esp, 0x7E00
    nop
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    mov dword [cs:l30_10_m], 0x10000000 + l30_10
    jmp far [cs:l30_10_m]
l30_10_m: dd 0
l30_10:
    times 7 nop
    pushad
    mov edx, eax
    popad
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_30
z_30:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 1f: random, seed 3, case 31
case_31:
BITS 16
    PR 0xCA00001F
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_32
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0xFFFF0000 + (l31_1 - $$)
    mov [gs:dword 0x40008], dl
l31_1:
    mov ebp, 0xFFFF0000 + (l31_2 - $$)
    mov esi, 0x40002
    cmp ax, [ds:esi]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l31_2:
    mov ebp, 0xFFFF0000 + (l31_3 - $$)
    times 3 nop
    movzx eax, byte [fs:dword 0x3FFFF]
    out DATA_PORT, eax
l31_3:
    times 1 nop
    push dword 0x55AA4000
    o32 pop ds
    times 5 nop
    mov ebp, 0xFFFF0000 + (l31_4 - $$)
    times 2 nop
    movzx eax, byte [ds:dword 0x2000E]
    out DATA_PORT, eax
l31_4:
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    call l31_6
    jmp short l31_7
l31_6:
    add dx, 0x1111
    ret
l31_7:
    imul edx, edx, 0x01000193
    aam
    push dword 0x55AA00D0
    o32 pop ds
align 16
    mov cx, 0xC0
    mov ds, cx
    times 4 nop
    mov ebp, 0xFFFF0000 + (l31_8 - $$)
    cld
    mov esi, 0x10006
    mov edi, 0x42001
    mov ecx, 0x2
    a32 stosw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l31_8:
    mov ebp, 0xFFFF0000 + (l31_9 - $$)
    mov si, 0x6046
    times 6 nop
    mov word [fs:si], 0xE25E
l31_9:
    times 4 nop
    mov ebp, 0xFFFF0000 + (l31_10 - $$)
    mov ebx, 0x40FFB
    mov [es:ebx], edx
l31_10:
    mov eax, esp
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp dword 0x1000:l31_11
l31_11:
    push word 0x48
    push word 0x1234
    mov bx, sp
    lfs bx, [ss:bx]
    pop edx
    mov ebp, 0xFFFF0000 + (l31_12 - $$)
    mov edi, 0xFFFC6011
align 16
    mov eax, [ds:edi]
    out DATA_PORT, eax
l31_12:
    mov cx, 0x68
    mov ds, cx
    mov ebp, 0xFFFF0000 + (l31_13 - $$)
    cld
    mov esi, 0xFFFC600C
    mov edi, 0x50022
    mov ecx, 0x1
    a32 rep lodsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l31_13:
    push word 0x58
    mov bx, sp
    mov gs, [ss:bx]
    pop bx
    mov dx, 0x140
    xchg ebx, ebp
    xchg ebx, ebp
    mov ss, dx
    mov esp, 0x7E00
    smsw ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l31_14 - $$)
    mov esi, 0x41006
    times 7 nop
    mov [es:esi], edx
l31_14:
align 16
    push fs
    pop dx
    mov ax, fs
    movzx eax, ax
    out DATA_PORT, eax
    mov edi, cr0
    and edi, 0x7FFFFFFE
    mov cr0, edi
    jmp 0x1000:l31_15
l31_15:
    times 2 nop
    mov dx, 0x4FF0
    mov gs, dx
    times 7 nop
    push dword 0x55AA0600
    o32 pop fs
    mov ecx, cr0
    or ecx, 0x1
    times 7 nop
    mov cr0, ecx
    jmp dword 0x8:l31_17
l31_17:
BITS 32
    mov ebp, 0xFFFF0000 + (l31_18 - $$)
    add eax, [ds:0x100F]
    out DATA_PORT, eax
l31_18:
    mov ebp, 0xFFFF0000 + (l31_19 - $$)
    movzx eax, byte [fs:0x3B004]
    out DATA_PORT, eax
l31_19:
    mov ebp, 0xFFFF0000 + (l31_20 - $$)
    mov eax, [ds:0x50]
    out DATA_PORT, eax
l31_20:
    push eax
    pop edx
    jmp dword 0x18:l31_16
BITS 16
l31_16:
    times 1 nop
    push dword 0x55AA0060
    o32 pop ds
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_31
z_31:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 20: random, seed 3, case 32
case_32:
BITS 16
    PR 0xCA000020
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_33
    xor ax, ax
    mov ds, ax
    call dual_put
    times 3 nop
    call l32_1
    jmp short l32_2
l32_1:
    add dx, 0x1111
    ret
l32_2:
    push word 0x5000
    push word 0x1234
    mov bx, sp
    lfs bx, [ss:bx]
    pop edx
    times 7 nop
    push word 0x40F0
    push dword 0x12345678
    mov bx, sp
    o32 lfs ebx, [ss:bx]
    pop edx
    pop dx
align 16
    smsw ax
    or al, 1
align 16
    lmsw ax
    push dword 0x1000
    push dword l32_3
    o32 retf
l32_3:
    mov ebp, 0xFFFF0000 + (l32_4 - $$)
    cld
    mov esi, 0xFFFC5114
    mov edi, 0x6013
    mov ecx, 0x5
    times 7 nop
    db 0x64
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l32_4:
    times 5 nop
    mov ebp, 0xFFFF0000 + (l32_5 - $$)
    cld
    mov esi, 0x6040
    mov edi, 0x4100D
    mov ecx, 0xC
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l32_5:
    times 6 nop
    mov eax, esp
    out DATA_PORT, eax
    mov cx, 0xE8
    mov ds, cx
    mov ebp, 0xFFFF0000 + (l32_6 - $$)
    cld
    mov esi, 0x4FFF1
    mov edi, 0x40012
    mov ecx, 0x0
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l32_6:
    mov ebp, 0xFFFF0000 + (l32_7 - $$)
    cld
    mov esi, 0xF10F
    mov edi, 0x50011
    mov ecx, 0xC
    times 7 nop
    db 0x64
    a32 lodsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l32_7:
    times 6 nop
    mov ebp, 0xFFFF0000 + (l32_8 - $$)
    mov ebx, 0x644FF879
    movzx eax, word [fs:ebx+0x9BB0188C]
    out DATA_PORT, eax
l32_8:
    mov ebp, 0xFFFF0000 + (l32_9 - $$)
    mov ecx, 0xF0E2A2C
    mov ebx, 0xC3CC5754
align 16
    movzx eax, byte [gs:ebx+ecx*4]
    out DATA_PORT, eax
l32_9:
    times 4 nop
    push word 0x40
    pop fs
    mov ebp, 0xFFFF0000 + (l32_10 - $$)
    mov edi, 0x40054
    mov [es:edi], dx
l32_10:
    mov dx, 0x140
    mov ss, dx
    mov esp, 0x7E00
    nop
    mov cx, 0x58
    mov es, cx
    mov ebp, 0xFFFF0000 + (l32_11 - $$)
    mov ecx, 0x3EA4C42
    mov ebx, 0xF05BCF24
    times 5 nop
    mov [ds:ebx+ecx*4], dx
    mov ax, [ds:ebx+ecx*4]
    out DATA_PORT, eax
l32_11:
    times 1 nop
    push word 0x803B
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    times 3 nop
    mov ebp, 0xFFFF0000 + (l32_12 - $$)
    cld
    mov esi, 0x50009
    mov edi, 0x2008
    mov ecx, 0x5
    times 5 nop
    a32 rep lodsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l32_12:
    mov dx, 0xC0
    mov ds, dx
    mov ebp, 0xFFFF0000 + (l32_13 - $$)
    mov ebx, 0x50F88
    mov al, [gs:ebx+0x7E]
    mov [gs:ebx+0x7E], dl
    out DATA_PORT, eax
l32_13:
align 16
    mov ebx, cr0
    and ebx, 0x7FFFFFFE
    times 5 nop
    mov cr0, ebx
    mov dx, 0x4000
    times 1 nop
    mov ss, dx
    mov esp, 0x7E00
    mov ebp, 0xFFFF0000 + (l32_15 - $$)
    mov ebx, 0x7AE09770
    mov esi, 0x47539325
    mov eax, [es:ebx+esi+0x3DC835BF]
    out DATA_PORT, eax
l32_15:
    mov ebp, 0xFFFF0000 + (l32_16 - $$)
    mov edi, 0x40015
    add [gs:edi], edx
l32_16:
    mov ebp, 0xFFFF0000 + (l32_17 - $$)
    mov esi, 0x10032
    times 5 nop
    mov [fs:esi], edx
l32_17:
    push word 0x4800
    push word 0x1234
    lds bx, [esp]
    pop edx
    mov ebp, 0xFFFF0000 + (l32_18 - $$)
    mov edi, 0x1100D
    xchg [es:edi], al
    out DATA_PORT, eax
l32_18:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_32
z_32:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 21: random, seed 3, case 33
case_33:
BITS 16
    PR 0xCA000021
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_34
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ebp, 0xFFFF0000 + (l33_1 - $$)
    mov al, [ds:dword 0x6000A]
    out DATA_PORT, eax
l33_1:
    smsw ax
    lmsw ax
    times 4 nop
    mov ebp, 0xFFFF0000 + (l33_2 - $$)
    mov ecx, 0xCA985BE
    mov ebx, 0xCD5EF916
    xchg [ds:ebx+ecx*4], al
    out DATA_PORT, eax
l33_2:
    mov ebp, 0xFFFF0000 + (l33_3 - $$)
    mov ebx, 0xD6940EBA
    imul edx, edx, 0x01000193
    aam
    mov [es:ebx+0x29700157], dl
    mov al, [es:ebx+0x29700157]
    out DATA_PORT, eax
l33_3:
    mov ebp, 0xFFFF0000 + (l33_4 - $$)
    mov ebx, 0xB9382BF
    times 4 nop
    mov [fs:ebx+0xF4709D54], dl
    mov al, [fs:ebx+0xF4709D54]
    out DATA_PORT, eax
l33_4:
    mov ebx, cr0
    or ebx, 0x80000001
    mov cr0, ebx
    jmp dword 0x18:l33_5
l33_5:
    pushad
    mov edx, eax
    popad
    mov ebp, 0xFFFF0000 + (l33_6 - $$)
    mov ecx, 0x55C9EE4
    mov ebx, 0xEA8DE478
    mov al, [gs:ebx+ecx*4]
    out DATA_PORT, eax
l33_6:
    mov ebp, 0xFFFF0000 + (l33_7 - $$)
    mov ebx, 0x50012
    inc dword [ds:ebx]
l33_7:
    mov ebp, 0xFFFF0000 + (l33_8 - $$)
    mov edi, 0x4000F
    imul edx, edx, 0x01000193
    aam
    mov eax, [fs:edi]
    out DATA_PORT, eax
l33_8:
    push word 0x60
    mov bx, sp
    mov ds, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l33_9 - $$)
    mov ecx, 0x867ED13
    mov ebx, 0xDE64CBBF
    movzx eax, word [gs:ebx+ecx*4]
    out DATA_PORT, eax
l33_9:
align 16
    mov ebp, 0xFFFF0000 + (l33_10 - $$)
    mov ebx, 0x60006
    times 4 nop
    mov al, [fs:ebx]
    out DATA_PORT, eax
l33_10:
    times 2 nop
    mov ebp, 0xFFFF0000 + (l33_11 - $$)
    cld
    mov esi, 0x50001
    mov edi, 0x3FFFE
    mov ecx, 0x5
    times 2 nop
    db 0x64
    a32 movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l33_11:
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l33_12 - $$)
    mov ecx, 0x7238F67
    mov ebx, 0xE371E271
    inc byte [ds:ebx+ecx*4]
l33_12:
    push word 0xE8
    mov bx, sp
    mov ds, [ss:bx]
    pop bx
    imul edx, edx, 0x01000193
    aam
    push word 0xD0
    mov bx, sp
    mov fs, [ss:bx]
    pop bx
    mov cx, 0x148
    mov gs, cx
align 16
    mov ebp, 0xFFFF0000 + (l33_13 - $$)
    cld
    mov esi, 0x4100C
    mov edi, 0x40001
    mov ecx, 0x5
    a32 rep stosw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l33_13:
    times 4 nop
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov esi, cr0
    and esi, 0x7FFFFFFE
    mov cr0, esi
    jmp dword 0x1000:l33_14
l33_14:
    mov ebp, 0xFFFF0000 + (l33_15 - $$)
    mov esi, 0x60009
    xchg [es:esi], al
    out DATA_PORT, eax
l33_15:
    mov ebp, 0xFFFF0000 + (l33_16 - $$)
    mov ebx, 0x6057
    mov [es:ebx], dl
    mov al, [es:ebx]
    out DATA_PORT, eax
l33_16:
    mov ebp, 0xFFFF0000 + (l33_17 - $$)
    mov ecx, 0x7479B4
    mov ebx, 0xFE33293A
    mov eax, [gs:ebx+ecx*4]
    out DATA_PORT, eax
l33_17:
    mov ebp, 0xFFFF0000 + (l33_18 - $$)
    times 1 nop
    mov eax, [gs:dword 0x50004]
    out DATA_PORT, eax
l33_18:
    mov cx, 0x4000
    mov es, cx
    mov ebp, 0xFFFF0000 + (l33_19 - $$)
    mov edi, 0x10007
    times 6 nop
    mov [es:edi], dl
l33_19:
align 16
    mov ebp, 0xFFFF0000 + (l33_20 - $$)
    mov ebx, 0x11000
    times 1 nop
    mov [fs:ebx], dx
l33_20:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_33
z_33:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 22: random, seed 3, case 34
case_34:
BITS 16
    PR 0xCA000022
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_35
    xor ax, ax
    mov ds, ax
    call dual_put
    mov eax, cr3
    mov cr3, eax
align 16
    mov dx, 0x0
    times 1 nop
    mov ss, dx
    mov esp, 0x7E00
    mov ebp, 0xFFFF0000 + (l34_1 - $$)
    cld
    mov esi, 0x40FF4
    mov edi, 0x48000
    mov ecx, 0x9
    a32 rep stosd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l34_1:
    mov ebp, 0xFFFF0000 + (l34_2 - $$)
    cld
    mov esi, 0x6014
    mov edi, 0x6000D
    mov ecx, 0x2
    a32 rep lodsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l34_2:
    times 2 nop
    mov ebp, 0xFFFF0000 + (l34_3 - $$)
    mov ecx, 0xF41B67E
    mov ebx, 0xC2FD361B
    xchg [fs:ebx+ecx*4], al
    out DATA_PORT, eax
l34_3:
    mov ebp, 0xFFFF0000 + (l34_4 - $$)
    mov edi, 0x5000D
    add [ds:edi], dx
l34_4:
    times 2 nop
    push ax
    push dx
    pop ax
    pop dx
    push word 0x600
    mov bx, sp
    mov gs, [ss:bx]
    pop bx
    push word 0x40F0
    mov bx, sp
    mov es, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l34_5 - $$)
    mov edi, 0x4B014
    mov ax, [gs:edi]
    out DATA_PORT, eax
l34_5:
    times 6 nop
    clts
    mov esi, cr0
    or esi, 0x1
    mov cr0, esi
    push dword 0x180000 + l34_6
    retf
    nop
l34_6:
    times 7 nop
    push dword 0x55AA0050
    o32 pop fs
    times 3 nop
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    times 2 nop
    call l34_7
    jmp short l34_8
l34_7:
    add dx, 0x1111
    ret
l34_8:
    push word 0xC0
    push dword 0x12345678
    mov bx, sp
    o32 lds ebx, [ss:bx]
    pop edx
    pop dx
    mov ebp, 0xFFFF0000 + (l34_9 - $$)
    times 1 nop
    cmp eax, [gs:dword 0x4A037]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l34_9:
    mov ebp, 0xFFFF0000 + (l34_10 - $$)
    mov edi, 0xFFFE
    times 1 nop
    mov [ds:edi], dl
    mov al, [ds:edi]
    out DATA_PORT, eax
l34_10:
    times 1 nop
    push dword 0x55AA00C8
    o32 pop gs
    mov ebp, 0xFFFF0000 + (l34_11 - $$)
    mov ecx, 0xCBC279F
    mov ebx, 0xCD106186
    mov [gs:ebx+ecx*4], dl
l34_11:
    mov ebp, 0xFFFF0000 + (l34_12 - $$)
    mov di, 0x1
    mov [ds:di], dx
    mov ax, [ds:di]
    out DATA_PORT, eax
l34_12:
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    mov cr0, ecx
    push word 0x1000
    push word l34_13
    retf
l34_13:
    mov ebp, 0xFFFF0000 + (l34_14 - $$)
    mov di, 0x8008
    times 2 nop
    mov [fs:di], dl
l34_14:
    mov ebp, 0xFFFF0000 + (l34_15 - $$)
    mov bx, 0x70D1
    times 3 nop
    mov ax, [es:bx+0x42]
    out DATA_PORT, eax
l34_15:
    mov ebp, 0x1234
    enter 4, 1
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    mov eax, cr0
    mov cr0, eax
    mov ebp, 0xFFFF0000 + (l34_16 - $$)
    mov ecx, 0x5B2E478
    mov ebx, 0xE9346F2D
    times 1 nop
    mov ax, [es:ebx+ecx*4]
    out DATA_PORT, eax
l34_16:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_34
z_34:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 23: random, seed 3, case 35
case_35:
BITS 16
    PR 0xCA000023
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_36
    xor ax, ax
    mov ds, ax
    call dual_put
    mov cx, 0x4FF0
    mov gs, cx
    times 3 nop
    mov ebp, 0xFFFF0000 + (l35_1 - $$)
    mov ebx, 0x5F63A1DA
    mov [gs:ebx+0xA09C5F2A], dl
l35_1:
    mov ebp, 0x1234
    enter 0, 1
    push dx
    leave
    mov eax, ebp
    out DATA_PORT, eax
    pusha
    mov dx, ax
    popa
    mov ebp, 0xFFFF0000 + (l35_2 - $$)
    mov al, [ds:dword 0x4FFFD]
    out DATA_PORT, eax
l35_2:
    push eax
    push edx
    pop eax
    pop edx
    times 4 nop
    push word 0x40F0
    mov bx, sp
    mov gs, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l35_3 - $$)
    mov esi, 0x51004
    add [es:esi], dx
l35_3:
    times 4 nop
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    times 5 nop
    clts
    mov ebp, 0xFFFF0000 + (l35_4 - $$)
    mov byte [ds:dword 0x6054], 0xE2
l35_4:
    mov ebp, 0xFFFF0000 + (l35_5 - $$)
    mov ecx, 0x6168E19
    mov ebx, 0xE7A9C7E0
    mov al, [fs:ebx+ecx*4]
    out DATA_PORT, eax
l35_5:
    mov ebp, 0xFFFF0000 + (l35_6 - $$)
    mov ebx, 0x42013
    mov eax, [ds:ebx]
    mov [ds:ebx], edx
    out DATA_PORT, eax
l35_6:
    times 4 nop
    mov ebp, 0xFFFF0000 + (l35_7 - $$)
    mov ecx, 0x7575E4A
    mov ebx, 0xE2A6A6D0
    xchg [es:ebx+ecx*4], al
    out DATA_PORT, eax
l35_7:
    mov ebp, 0xFFFF0000 + (l35_8 - $$)
    mov ebx, 0x41E4CAD4
    mov esi, 0xE14DC680
    mov [fs:ebx+esi+0xDCD26EBF], dx
l35_8:
    push word 0x4800
    pop es
    times 5 nop
    push word 0x3FF0
    pop ds
    push word 0x600
    push dword 0x12345678
    mov bx, sp
    o32 lgs ebx, [ss:bx]
    pop edx
    pop dx
    smsw ax
    lmsw ax
    mov edi, cr0
    or edi, 0x80000001
    times 4 nop
    mov cr0, edi
align 16
    mov eax, esp
    out DATA_PORT, eax
align 16
    mov ebp, 0xFFFF0000 + (l35_10 - $$)
    cld
    mov esi, 0x100F4
    mov edi, 0x8008
    mov ecx, 0x5
    a32 rep movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l35_10:
    mov eax, esp
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l35_11 - $$)
    mov edi, 0x40FF4
    mov [fs:edi], dx
l35_11:
    mov ebp, 0xFFFF0000 + (l35_12 - $$)
    mov ecx, 0x5F77FA0
    mov ebx, 0xE827017B
    times 1 nop
    add [fs:ebx+ecx*4], edx
l35_12:
    mov ebp, 0xFFFF0000 + (l35_13 - $$)
    mov ebx, 0x11101
    times 3 nop
    movzx eax, byte [ds:ebx]
    out DATA_PORT, eax
l35_13:
    mov ebp, 0xFFFF0000 + (l35_14 - $$)
    mov edi, 0x8014
    add [es:edi], dl
l35_14:
    imul edx, edx, 0x01000193
    aam
    mov cx, 0xC0
    mov gs, cx
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_35
z_35:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 24: random, seed 3, case 36
case_36:
BITS 16
    PR 0xCA000024
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_37
    xor ax, ax
    mov ds, ax
    call dual_put
    push eax
    push edx
    pop eax
    pop edx
    times 7 nop
    mov cx, 0x4000
    mov es, cx
    push word 0x4FF0
    push word 0x1234
    mov bx, sp
    lgs bx, [ss:bx]
    pop edx
    mov eax, esp
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l36_1 - $$)
    mov ebx, 0x88551908
    mov esi, 0x2C76F0B6
    mov [es:ebx+esi+0x4B34F656], dx
l36_1:
    mov ebp, 0xFFFF0000 + (l36_2 - $$)
    mov ebx, 0x16F0B2AA
    cmp al, [gs:ebx+0xE90E6E63]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l36_2:
    mov eax, cr3
    mov cr3, eax
    push word 0x4200
    pop ds
    times 6 nop
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l36_3 - $$)
    cld
    mov esi, 0xFFFFE005
    mov edi, 0x8007
    mov ecx, 0x5
    a32 rep lodsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l36_3:
    imul edx, edx, 0x01000193
    aam
    push word 0x5000
    mov bx, sp
    mov fs, [ss:bx]
    pop bx
    push word 0x40F0
    mov bx, sp
    mov es, [ss:bx]
    pop bx
    imul edx, edx, 0x01000193
    aam
    mov ebp, 0xFFFF0000 + (l36_4 - $$)
    cld
    mov esi, 0xFFFF0014
    mov edi, 0xFFFFF0FA
    mov ecx, 0x2
    db 0x64
    a32 movsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l36_4:
    mov ebp, 0xFFFF0000 + (l36_5 - $$)
    mov bx, 0x1112
    mov [es:bx], edx
l36_5:
    mov eax, cr0
    or eax, 0x1
    mov cr0, eax
    jmp 0x1000:l36_6
l36_6:
    push dword 0x55AA00E8
    o32 pop gs
    push gs
    pop dx
    mov ax, gs
    movzx eax, ax
    out DATA_PORT, eax
    mov edi, cr0
    and edi, 0x7FFFFFFE
    mov cr0, edi
    call l36_8
    jmp short l36_9
l36_8:
    add dx, 0x1111
    ret
l36_9:
    times 2 nop
    clts
align 16
    mov edi, cr0
    or edi, 0x80000001
    mov cr0, edi
    times 5 nop
    mov ebp, 0xFFFF0000 + (l36_11 - $$)
    mov bx, 0xDFF3
    times 4 nop
    add [ds:bx], dx
l36_11:
    mov ebp, 0xFFFF0000 + (l36_12 - $$)
    mov si, 0x7
    mov word [fs:si], 0x423F
l36_12:
    push word 0x10
    mov bx, sp
    mov gs, [ss:bx]
    pop bx
    times 1 nop
    push word 0x10
    mov bx, sp
    mov es, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l36_13 - $$)
    cld
    mov esi, 0x1004
    mov edi, 0x48002
    mov ecx, 0x0
align 16
    db 0x64
    a32 rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l36_13:
    times 2 nop
    push word 0x10
    pop es
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_36
z_36:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 25: random, seed 3, case 37
case_37:
BITS 16
    PR 0xCA000025
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_38
    xor ax, ax
    mov ds, ax
    call dual_put
    mov ecx, cr0
    or ecx, 0x80000001
    times 7 nop
    mov cr0, ecx
    imul edx, edx, 0x01000193
    aam
    push word 0xC0
    mov bx, sp
    mov gs, [ss:bx]
    pop bx
    times 4 nop
    mov cx, 0x140
    imul edx, edx, 0x01000193
    aam
    mov gs, cx
    mov ebp, 0xFFFF0000 + (l37_2 - $$)
    mov esi, 0x48008
    times 7 nop
    add [es:esi], dx
l37_2:
align 16
    mov ebp, 0xFFFF0000 + (l37_3 - $$)
    mov edi, 0x40013
    times 7 nop
    mov ax, [ds:edi]
    out DATA_PORT, eax
l37_3:
    pushad
    mov edx, eax
    popad
    imul edx, edx, 0x01000193
    aam
    smsw ax
    lmsw ax
    mov ebp, 0xFFFF0000 + (l37_4 - $$)
    mov esi, 0x40052
    times 6 nop
    mov [fs:esi], dl
    mov al, [fs:esi]
    out DATA_PORT, eax
l37_4:
    times 3 nop
    mov ebp, 0xFFFF0000 + (l37_5 - $$)
    mov esi, 0x4FFF5
    times 6 nop
    xchg [es:esi], ax
    out DATA_PORT, eax
l37_5:
    mov cx, 0x20
    times 7 nop
    mov gs, cx
    push dword 0x55AA0048
    o32 pop fs
    push dword 0x55AA0058
    o32 pop es
    times 5 nop
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    mov cr0, ecx
    jmp short l37_6
l37_6:
    o32 lidt [cs:dualr]
    times 3 nop
    mov ebp, 0xFFFF0000 + (l37_7 - $$)
    mov edi, 0x1000D
    times 7 nop
    mov ax, [es:edi]
    mov [es:edi], dx
    out DATA_PORT, eax
l37_7:
    mov ebp, 0xFFFF0000 + (l37_8 - $$)
    mov si, 0x6015
    mov ax, [gs:si]
    out DATA_PORT, eax
l37_8:
    times 7 nop
    mov cx, 0x4000
    times 5 nop
    mov es, cx
    mov ebp, 0xFFFF0000 + (l37_9 - $$)
    mov ax, [gs:dword 0x50015]
    mov [gs:dword 0x50015], dx
    out DATA_PORT, eax
l37_9:
    times 4 nop
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    times 7 nop
    mov edi, cr0
    or edi, 0x1
    mov cr0, edi
    times 6 nop
    push word 0x48
    pop ds
    times 1 nop
    mov ebp, 0xFFFF0000 + (l37_11 - $$)
    cld
    mov esi, 0x32015
    mov edi, 0x11FFE
    mov ecx, 0x2
    db 0x64
    movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l37_11:
    times 1 nop
    push word 0x48
    push word 0x1234
    mov bx, sp
    lds bx, [ss:bx]
    pop edx
    times 3 nop
    mov dx, 0x20
    mov ss, dx
    mov esp, 0x7E00
    imul edx, edx, 0x01000193
    aam
    mov dx, 0x48
    mov ss, dx
    mov esp, 0x7E00
    nop
    imul edx, edx, 0x01000193
    aam
    call l37_12
    jmp short l37_13
l37_12:
    add dx, 0x1111
    ret
l37_13:
    mov esi, cr0
    and esi, 0x7FFFFFFE
    mov cr0, esi
    call 0x1000:l37_14
l37_14:
    pop edx
    mov ebp, 0xFFFF0000 + (l37_15 - $$)
    mov ecx, 0xD1B8F92
    mov ebx, 0xCB9641C0
    xchg [gs:ebx+ecx*4], ax
    out DATA_PORT, eax
l37_15:
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_37
z_37:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 26: random, seed 3, case 38
case_38:
BITS 16
    PR 0xCA000026
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_39
    xor ax, ax
    mov ds, ax
    call dual_put
    times 5 nop
    mov ecx, cr0
    or ecx, 0x1
    times 7 nop
    mov cr0, ecx
    jmp dword 0x30:l38_2
l38_2:
BITS 32
    jmp dword 0x110:l38_1
BITS 16
l38_1:
    push word 0xC0
    mov bx, sp
    mov ds, [ss:bx]
    pop bx
    times 2 nop
    mov ebp, 0xFFFF0000 + (l38_3 - $$)
    mov ebx, 0x4FFFB
    times 6 nop
    add [gs:ebx], dx
l38_3:
    times 5 nop
    push word 0x140
    push word 0x1234
    mov bx, sp
    les bx, [ss:bx]
    pop edx
    times 2 nop
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp dword 0x110:l38_4
l38_4:
    times 1 nop
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    mov cr0, ecx
    mov dword [cs:l38_5_m], 0x10000000 + l38_5
    jmp far [cs:l38_5_m]
l38_5_m: dd 0
l38_5:
align 16
    push dword 0x55AA5100
    o32 pop es
    mov edx, cr0
    or edx, 0x1
    mov cr0, edx
    jmp short l38_6
l38_6:
    mov eax, esp
    out DATA_PORT, eax
    times 1 nop
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    push dword 0x1000
    push dword l38_7
    o32 retf
l38_7:
    push word 0xA6BB
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l38_8 - $$)
    mov ebx, 0x90C4712E
    mov esi, 0xF4A4D46F
    mov [fs:ebx+esi+0x7A9ABAB0], dl
    mov al, [fs:ebx+esi+0x7A9ABAB0]
    out DATA_PORT, eax
l38_8:
    mov ebp, 0xFFFF0000 + (l38_9 - $$)
    mov ebx, 0x78308D58
    mov esi, 0xF30FD3BC
    times 4 nop
    mov ax, [es:ebx+esi+0x94BAEF2F]
    out DATA_PORT, eax
l38_9:
    mov ebp, 0xFFFF0000 + (l38_10 - $$)
    movzx eax, word [ds:dword 0x20006]
    out DATA_PORT, eax
l38_10:
    imul edx, edx, 0x01000193
    aam
    push word 0x5100
    push word 0x1234
    mov bx, sp
    les bx, [ss:bx]
    pop edx
    mov ebp, 0xFFFF0000 + (l38_11 - $$)
    mov edi, 0x6008
    mov ax, [gs:edi]
    out DATA_PORT, eax
l38_11:
    mov ebp, 0xFFFF0000 + (l38_12 - $$)
    mov bx, 0xFF9A
    times 7 nop
    mov [ds:bx+0x6F], edx
l38_12:
    mov cx, 0x4200
align 16
    mov fs, cx
    times 5 nop
    mov dword [cs:lss_x], 0x7E00
    mov word [cs:lss_x + 4], 0x0
    lss esp, [cs:lss_x]
    mov ebp, 0xFFFF0000 + (l38_13 - $$)
    cld
    mov esi, 0x1100A
    mov edi, 0xFFFFF012
    mov ecx, 0x5
    a32 rep lodsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l38_13:
    times 4 nop
    push word 0x3FF0
    push dword 0x12345678
    mov bx, sp
    o32 lfs ebx, [ss:bx]
    pop edx
    pop dx
    push es
    pop dx
    mov ax, es
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l38_14 - $$)
    cld
    mov esi, 0x14A
    mov edi, 0xFFFF0001
    mov ecx, 0x0
    db 0x64
    a32 rep lodsb
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l38_14:
    times 5 nop
    push dword 0x55AA40F0
    o32 pop ds
    times 4 nop
    mov edx, cr0
    or edx, 0x1
    mov cr0, edx
    jmp 0x18:l38_15
l38_15:
    mov ebp, 0xFFFF0000 + (l38_16 - $$)
    cld
    mov esi, 0x10B
    mov edi, 0xFFFF700B
    mov ecx, 0x9
align 16
    a32 stosw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l38_16:
    push word 0x50
    push dword 0x12345678
    mov bx, sp
    o32 lfs ebx, [ss:bx]
    pop edx
    pop dx
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_38
z_38:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 27: random, seed 3, case 39
case_39:
BITS 16
    PR 0xCA000027
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_40
    xor ax, ax
    mov ds, ax
    call dual_put
    times 5 nop
    mov dx, 0x4000
    times 5 nop
    mov ss, dx
    mov esp, 0x7E00
    mov ebp, 0xFFFF0000 + (l39_1 - $$)
    cld
    mov esi, 0x6054
    mov edi, 0x5100A
    mov ecx, 0x3
    times 3 nop
    a32 movsd
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l39_1:
    mov esi, cr0
    or esi, 0x1
    mov cr0, esi
    mov ebp, 0xFFFF0000 + (l39_3 - $$)
    mov ecx, 0x78741F3
    mov ebx, 0xE1E70836
    add [ds:ebx+ecx*4], dx
l39_3:
    mov eax, cr0
    and eax, 0x7FFFFFFE
align 16
    mov cr0, eax
    jmp 0x1000:l39_4
l39_4:
    mov ebp, 0xFFFF0000 + (l39_5 - $$)
    mov ebx, 0x42010
    add [es:ebx], edx
l39_5:
    mov ebp, 0xFFFF0000 + (l39_6 - $$)
    mov ecx, 0x5CCD6CA
    mov ebx, 0xE8D0A4DB
    times 4 nop
    cmp ax, [ds:ebx+ecx*4]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l39_6:
    imul edx, edx, 0x01000193
    aam
    mov eax, cr0
    or eax, 0x1
align 16
    mov cr0, eax
    mov ebp, 0xFFFF0000 + (l39_8 - $$)
    cld
    mov esi, 0x42015
    mov edi, 0x51008
    mov ecx, 0x5
    times 7 nop
    a32 rep stosw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l39_8:
    mov ebp, 0xFFFF0000 + (l39_9 - $$)
    mov [gs:dword 0x6016], dx
l39_9:
    times 6 nop
    mov edi, cr0
    and edi, 0x7FFFFFFE
    mov cr0, edi
    mov eax, cr0
    or eax, 0x1
    times 6 nop
    mov cr0, eax
    mov ebp, 0xFFFF0000 + (l39_12 - $$)
    mov edi, 0x50029
    mov ax, [ds:edi]
    out DATA_PORT, eax
l39_12:
    times 3 nop
    mov ebp, 0xFFFF0000 + (l39_13 - $$)
    mov ebx, 0x5100F
    times 3 nop
    mov byte [ds:ebx], 0x46
l39_13:
    push word 0x148
    push dword 0x12345678
    mov bx, sp
    o32 lds ebx, [ss:bx]
    pop edx
    pop dx
    mov eax, cr0
    and eax, 0x7FFFFFFE
    mov cr0, eax
    call 0x1000:l39_14
l39_14:
    add sp, 4
    mov ebp, 0xFFFF0000 + (l39_15 - $$)
    mov ebx, 0x6017
    times 4 nop
    mov [gs:ebx], edx
l39_15:
    push word 0xC6C8
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov ebp, 0xFFFF0000 + (l39_16 - $$)
    mov ecx, 0x74A9FBB
    mov ebx, 0xE2D9810E
    times 7 nop
    mov ax, [ds:ebx+ecx*4]
    mov [ds:ebx+ecx*4], dx
    out DATA_PORT, eax
l39_16:
    push word 0x3FF0
    push dword 0x12345678
    mov bx, sp
    o32 lgs ebx, [ss:bx]
    pop edx
    pop dx
    mov ebp, 0xFFFF0000 + (l39_17 - $$)
    mov ebx, 0x3FFF4
    inc dword [ds:ebx+0x57]
l39_17:
    mov cx, 0x600
    mov gs, cx
    mov cx, 0x4800
    mov fs, cx
    push word 0x5100
    push dword 0x12345678
    mov bx, sp
    o32 les ebx, [ss:bx]
    pop edx
    pop dx
    mov word [cs:lm_x], 0x11
    lmsw [cs:lm_x]
    jmp dword 0x18:l39_18
l39_18:
    times 6 nop
    mov ebp, 0xFFFF0000 + (l39_19 - $$)
    times 3 nop
    movzx eax, word [fs:dword 0xFFFF800B]
    out DATA_PORT, eax
l39_19:
    times 7 nop
    mov ebp, 0xFFFF0000 + (l39_20 - $$)
    mov esi, 0xFFFFF016
    mov ax, [es:esi]
    out DATA_PORT, eax
l39_20:
    mov eax, cr3
    mov cr3, eax
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_39
z_39:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16
; ---- 28: random, seed 3, case 40
case_40:
BITS 16
    PR 0xCA000028
    mov ax, 0x2D00
    mov ds, ax
    mov word [0], case_41
    xor ax, ax
    mov ds, ax
    call dual_put
    smsw ax
    movzx eax, ax
    out DATA_PORT, eax
    mov cx, 0x4000
    times 1 nop
    mov ds, cx
    mov ebp, 0xFFFF0000 + (l40_1 - $$)
    mov ecx, 0xE988E7A
    mov ebx, 0xC5A1D62C
    mov byte [fs:ebx+ecx*4], 0xCF
l40_1:
    times 5 nop
    push eax
    push edx
    pop eax
    pop edx
    push word 0x3FF0
    mov bx, sp
    mov ds, [ss:bx]
    pop bx
    mov ebp, 0xFFFF0000 + (l40_2 - $$)
    mov bx, 0xFC65
    mov si, 0x63E7
    imul edx, edx, 0x01000193
    aam
    xchg [es:bx+si], ax
    out DATA_PORT, eax
l40_2:
    times 2 nop
    mov eax, cr0
    out DATA_PORT, eax
    times 4 nop
    mov edx, cr0
    or edx, 0x1
    times 2 nop
    mov cr0, edx
    jmp 0x1000:l40_3
l40_3:
    times 2 nop
    mov eax, esp
    out DATA_PORT, eax
    mov ecx, cr0
    and ecx, 0x7FFFFFFE
    times 6 nop
    mov cr0, ecx
    times 1 nop
    mov ecx, cr0
    or ecx, 0x80000001
    mov cr0, ecx
    mov ebp, 0xFFFF0000 + (l40_6 - $$)
    cld
    mov esi, 0xFFFC6153
    mov edi, 0x3FFF8
    mov ecx, 0x9
    a32 stosw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l40_6:
    add dx, 0x7FFF
    pushf
    add ax, dx
    popf
    setc al
    movzx eax, al
    out DATA_PORT, eax
    mov cx, 0x60
align 16
    mov gs, cx
    mov ebp, 0xFFFF0000 + (l40_7 - $$)
    cld
    mov esi, 0x18116
    mov edi, 0x36051
    mov ecx, 0x1
    rep movsw
    mov eax, esi
    add eax, edi
    add eax, ecx
    out DATA_PORT, eax
l40_7:
    mov ebp, 0xFFFF0000 + (l40_8 - $$)
    mov ebx, 0x50F92
align 16
    mov [fs:ebx+0x79], dx
l40_8:
    push ax
    push dx
    pop ax
    pop dx
    push word 0x148
    pop es
    mov ebp, 0xFFFF0000 + (l40_9 - $$)
    mov ebx, 0xD122231E
    mov esi, 0xF90B851D
    cmp ax, [es:ebx+esi+0x35D667BC]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l40_9:
    mov ebp, 0xFFFF0000 + (l40_10 - $$)
    mov ecx, 0xF2D307D
    mov ebx, 0xC34B3E53
    movzx eax, byte [gs:ebx+ecx*4]
    out DATA_PORT, eax
l40_10:
    mov ebp, 0xFFFF0000 + (l40_11 - $$)
    mov ebx, 0x5F95
    cmp ax, [fs:ebx+0x75]
    setc al
    movzx eax, al
    out DATA_PORT, eax
l40_11:
    mov ebp, 0xFFFF0000 + (l40_12 - $$)
    int 0x21
l40_12:
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    mov edx, cr0
    and edx, 0x7FFFFFFE
    times 7 nop
    mov cr0, edx
    jmp 0x1000:l40_13
l40_13:
    mov eax, cr0
    or eax, 0x1
    mov cr0, eax
    pushf
    push word 0x18
    push word l40_14
    iret
l40_14:
    mov edx, cr0
    and edx, 0x7FFFFFFE
    xchg ebx, ebp
    xchg ebx, ebp
    mov cr0, edx
    jmp dword 0x1000:l40_15
l40_15:
    mov dx, 0x0
    mov ss, dx
    mov esp, 0x7E00
    mov word [cs:lm_x], 0x11
    lmsw [cs:lm_x]
    push word 0x500A
    push eax
    pop cx
    pop dx
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    PS ds
    PS es
    PS fs
    PS gs
    PS ss
    PS cs
    mov eax, esp
    out DATA_PORT, eax
    pushf
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    or al, 1
    mov cr0, eax
    jmp 0x18:z_40
z_40:
    mov ax, 0x20
    mov ss, ax
    mov esp, 0x7E00
    mov word [ss:0x7DF0], 0
    call r_s1
    jmp near hr16

case_41:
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
