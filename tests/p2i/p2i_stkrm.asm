; p2i_stkrm: every stack instruction in real mode, with SS's descriptor left 16 or 32 bits wide (rmss). The words demanded are ours; those of a real
; Intel processor (i5, /dev/kvm) differ in cases 2f 30 (hexadecimal): ENTER on a 16-bit stack that goes below 0: EBP as the 386's microcode makes it.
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
; every stack instruction in real mode, with and without an address-size prefix, with SS's descriptor left 16 or 32 bits wide
; (the B bit has the stack's width; the prefix has no say in it): ESP behind the instruction and a sum of the stack's memory around it
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF        ; 28: 16-bit code, this program
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B01
    mov dword [CODE_BASE + gdt + 0x38], 0x0000FFFF        ; 38: 32-bit stack of 4 GB, base 40000h
    mov dword [CODE_BASE + gdt + 0x3C], 0x00CF9304
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF        ; 40: 16-bit data, limit FFFFh, base 0
    mov dword [CODE_BASE + gdt + 0x44], 0x00009300
%macro GOREAL 1                             ; SS's descriptor
    mov ax, %1
    mov ss, ax
    mov esp, 0x8000
    jmp 0x28:%%p16
BITS 16
%%p16:
    mov ax, 0x40
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    and eax, 0xFFFFFFFE
    mov cr0, eax
    jmp 0x1000:%%rm
%%rm:
    mov ax, 0x1000
    mov ds, ax
    mov ax, 0x4000
    mov ss, ax
    mov ax, 0x3FF0                          ; ES, FS: the stack's two ends: 3FF00h.., 4FF00h..
    mov es, ax
    mov ax, 0x4FF0
    mov fs, ax
    mov dword [vsav], 0
%endmacro
%macro GOPROT 0
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    or eax, 0x80000000
    mov cr0, eax
    jmp dword 0x08:%%back
BITS 32
%%back:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov ss, ax
    mov esp, 0x38000
%endmacro
%macro X1 2+                                ; ESP before, the instruction (with labels of its own)
    BEGIN
    mov dword [vsp], %1
    mov word [retv], %%n
    mov word [vret], %%i
    jmp near xpre
%%i:
    %2
%%n:
    mov [cs:vesp], esp
    mov esp, 0x8000
    call near xpost
%endmacro
    jmp near xgo
BITS 16
xpre:
    mov di, 0xF0                            ; both ends: a pattern that also reads back as return addresses into retp (offset 0x590), CS 1000h
    mov cx, 16
.f: mov dword [es:di], 0x10000590
    mov dword [fs:di], 0x10000590
    add di, 4
    loop .f
    mov eax, 0xA1A2A3A4
    mov ebx, 0xB1B2B3B4
    mov ecx, 0xC1C2C3C4
    mov edx, 0xD1D2D3D4
    mov esi, 0x51525354
    mov edi, 0x61626364
    mov ebp, [vsp]
    mov esp, [vsp]
    jmp [vret]
xpost:
    push dword 2
    popfd
    pushad
    mov ax, 0x1000
    mov ds, ax
    mov eax, [vesp]
    out DATA_PORT, eax
    mov ax, 0x3FF0
    mov es, ax
    mov ax, 0x4FF0
    mov fs, ax
    xor edx, edx                            ; the registers but ESP and EDI
    mov di, 0x8000 - 34
    mov cx, 8
.r: rol edx, 5
    cmp cx, 5
    je .k
    xor edx, [ss:di]
.k: add di, 4
    loop .r
    mov eax, edx
    out DATA_PORT, eax
    xor edx, edx
    mov di, 0xF0
    mov cx, 16
.m: rol edx, 3
    xor edx, [es:di]
    rol edx, 3
    xor edx, [fs:di]
    add di, 4
    loop .m
    mov eax, edx
    out DATA_PORT, eax
    popad
    ret
vsp: dd 0
vret: dw 0
vesp: dd 0
vsav: dd 0
vmem: dd 0x15263748, 0
retv: dw 0
xsub: ret
xsubn: retf
BITS 32
xgo:
%macro Q01 0
    push cx
    pop sp
%endmacro
%macro Q02 0
    push ecx
    pop esp
%endmacro
%macro Q03 0
    push word [retv]
    ret
%endmacro
%macro Q04 0
    push word [retv]
    a32 ret
%endmacro
%macro Q05 0
    push word [vsav]
    push word [retv]
    ret 2
%endmacro
%macro Q06 0
    push word [vsav]
    push word [retv]
    a32 ret 2
%endmacro
%macro Q07 0
    push cs
    push word [retv]
    retf
%endmacro
%macro Q08 0
    push cs
    push word [retv]
    a32 retf
%endmacro
%macro Q09 0
    push word [vsav]
    push cs
    push word [retv]
    retf 2
%endmacro
%macro Q10 0
    push word [vsav]
    push cs
    push word [retv]
    a32 retf 2
%endmacro
%macro Q11 0
    pushf
    push cs
    push word [retv]
    iret
%endmacro
%macro Q12 0
    pushf
    push cs
    push word [retv]
    a32 iret
%endmacro
%macro Q13 0
    pushfd
    push dword 0x1000
    push word [vsav]
    push word [retv]
    iretd
%endmacro
%macro Q14 0
    pushfd
    push dword 0x1000
    push word [vsav]
    push word [retv]
    a32 iretd
%endmacro
%macro ALLI 1                               ; ESP
    X1 %1, {push ax}
    X1 %1, {a32 push ax}
    X1 %1, {a32 push eax}
    X1 %1, {a32 push word 0x1234}
    X1 %1, {a32 push dword 0x12345678}
    X1 %1, {push word [vmem]}
    X1 %1, {push dword [vmem]}
    X1 %1, {pushf}
    X1 %1, {a32 pushf}
    X1 %1, {a32 pushfd}
    X1 %1, {pushaw}
    X1 %1, {a32 pushaw}
    X1 %1, {pushad}
    X1 %1, {a32 pushad}
    X1 %1, {push es}
    X1 %1, {a32 push es}
    X1 %1, {enter 4, 0}
    X1 %1, {a32 enter 4, 0}
    X1 %1, {o32 enter 4, 0}
    X1 %1, {a32 o32 enter 4, 0}
    X1 %1, {enter 4, 1}
    X1 %1, {a32 enter 4, 1}
    X1 %1, {enter 4, 2}
    X1 %1, {a32 enter 4, 2}
    X1 %1, {call xsub}
    X1 %1, {a32 call xsub}
    X1 %1, {call 0x1000:xsubn}
    X1 %1, {a32 call 0x1000:xsubn}
%endmacro
%macro ALLO 1                               ; ESP: the instructions that take off the stack
    X1 %1, {pop ax}
    X1 %1, {a32 pop ax}
    X1 %1, {a32 pop eax}
    X1 %1, {pop word [vmem + 4]}
    X1 %1, {pop dword [vmem + 4]}
    X1 %1, {popaw}
    X1 %1, {a32 popaw}
    X1 %1, {popad}
    X1 %1, {a32 popad}
    X1 %1, {pop es}
    X1 %1, {a32 pop es}
    X1 %1, {leave}
    X1 %1, {a32 leave}
    X1 %1, {o32 leave}
    X1 %1, {a32 o32 leave}
    X1 %1, Q01
    X1 %1, Q02
%endmacro
%macro RETS 1                               ; the returns: their frame pushed just in front
    X1 %1, Q03
    X1 %1, Q04
    X1 %1, Q05
    X1 %1, Q06
    X1 %1, Q07
    X1 %1, Q08
    X1 %1, Q09
    X1 %1, Q10
    X1 %1, Q11
    X1 %1, Q12
    X1 %1, Q13
    X1 %1, Q14
%endmacro
    GOREAL 0x40
    ALLI 0x00000004
    ALLI 0x00000000
    ALLI 0x00010004
    ALLO 0x0000FFF8
    ALLO 0x0000FFFC
    ALLO 0x0001FFFC
    RETS 0x00000004
    RETS 0x00010004
    RETS 0x00000000
    GOPROT
    GOREAL 0x38
    ALLI 0x00000004
    ALLI 0x00000000
    ALLI 0x00010002
    ALLO 0x0000FFF8
    ALLO 0x0000FFFC
    RETS 0x00000004
    RETS 0x00010002
    RETS 0x00010004
    RETS 0x00000000
    GOPROT

    mov al, 1
    out STATUS_PORT, al
    hlt
