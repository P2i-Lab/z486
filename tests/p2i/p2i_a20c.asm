; p2i_a20c: real mode code called and rewritten by every alias while the A20 gate changes. The words demanded are a real Intel processor's (i5,
; /dev/kvm).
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
; sa_cr1: code around the A20 gate; made by pm47/sw/A/mk_sc.py real 21 200
    jmp near rm_start
align 4
rmx:
%assign V 0
%rep 32
    db 0x6A, V                              ; push byte V
    db 0xEB, 124 - 4 * V                    ; jmp short rmxe
%assign V V + 1
%endrep
rmxe:
BITS 16
    pop ax
    pop bx
    pop cx
    movzx eax, al
    or eax, 0xFB000000
    out 0xE4, eax
    movzx eax, bx
    out 0xE4, eax
    mov al, 0xFF
    out 0xE0, al
    hlt
ini:                                        ; EAX = the seed; the gate on, the windows filled
    mov ecx, eax
    mov al, 2
    out 0x92, al
    mov eax, ecx
    xor bx, bx
.l: mov [bx], eax
    add eax, 0x9E3779B9
    rol eax, 3
    mov [es:bx + 0x10], eax
    add eax, 0x7F4A7C15
    rol eax, 5
    mov [gs:bx + 0xFFC0], eax
    add eax, 0x01234567
    add bx, 4
    cmp bx, 0x40
    jb .l
    ret
sum:                                        ; the accumulator and the windows' sums; the gate on
    cld
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    xor bx, bx
    xor eax, eax
.a: rol eax, 5
    add eax, [bx]
    add bx, 4
    cmp bx, 0x40
    jb .a
    out 0xE4, eax
    xor bx, bx
    xor eax, eax
.b: rol eax, 5
    add eax, [es:bx + 0x10]
    add bx, 4
    cmp bx, 0x40
    jb .b
    out 0xE4, eax
    xor bx, bx
    xor eax, eax
.c: rol eax, 5
    add eax, [gs:bx + 0xFFC0]
    add bx, 4
    cmp bx, 0x40
    jb .c
    out 0xE4, eax
    ret
align 4
rm_idtr: dw 0x3FF
         dd 0x2C000
BITS 32
rm_start:
    cli
    cld
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B01      ; 28: code 16, base 10000h
    mov dword [CODE_BASE + gdt + 0x38], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x3C], 0x008F9300      ; 38: data, base 0, 4 GB
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x44], 0x00009300      ; 40: data 64 KB
    mov edi, 0x2C000
    mov ecx, 32
    mov eax, 0x10000000 + (rmx - $$)
.v: mov [edi], eax
    add edi, 4
    add eax, 4
    dec ecx
    jnz .v
    jmp dword 0x28:rm_16
BITS 16
rm_16:
    mov ax, 0x40
    mov ds, ax
    mov es, ax
    mov gs, ax
    mov ss, ax
    mov ax, 0x38
    mov fs, ax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short $ + 2
    and eax, 0x7FFFFFD0
    mov cr0, eax
    jmp 0x1000:rm_go
rm_go:
    lidt [cs:rm_idtr]
    mov ax, 0x3000
    mov ss, ax
    mov esp, 0xFF00
    xor ax, ax
    mov ds, ax
    mov ax, 0xF000
    mov gs, ax
    mov ax, 0xFFFF
    mov es, ax
    fninit
    mov al, 2
    out 0x92, al
    jmp near CODEEND
align 16
A:
A.s0:
    add edx, strict dword 0x7580D0E0
    rol edx, 24
    mov cx, 3
.l0:
    lea edx, [edx + edx*2 + 0x3E]
    dec cx
    jnz .l0
    xor edx, 0x6B
    retf
    times 64 - ($ - A.s0) hlt
A.s1:
    nop
    add edx, strict dword 0x7EAF2F71
    rol edx, 27
    jmp A.s18
    xor edx, 0x17
    retf
    times 64 - ($ - A.s1) hlt
A.s2:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x4386B3CB
    rol edx, 9
    test dl, 1
    jz .z2
    xor edx, 0x2F7E753B
.z2:
    xor edx, 0x77
    retf
    times 64 - ($ - A.s2) hlt
A.s3:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x76CEF777
    rol edx, 4
    jmp short .j3
    times 8 hlt
.j3:
    xor edx, 0x75
    retf
    times 64 - ($ - A.s3) hlt
A.s4:
    nop
    add edx, strict dword 0x58D2527C
    rol edx, 3
    mov cx, 4
.l4:
    lea edx, [edx + edx*2 + 0x63]
    dec cx
    jnz .l4
    xor edx, 0x70
    retf
    times 64 - ($ - A.s4) hlt
A.s5:
    nop
    nop
    nop
    add edx, strict dword 0x4ED57C8C
    rol edx, 16
    jmp short .j5
    times 11 hlt
.j5:
    xor edx, 0x45
    retf
    times 64 - ($ - A.s5) hlt
A.s6:
    nop
    nop
    nop
    add edx, strict dword 0x58D2385B
    rol edx, 5
    call A.h
    xor edx, 0x78
    retf
    times 64 - ($ - A.s6) hlt
A.s7:
    nop
    nop
    add edx, strict dword 0x42F90255
    rol edx, 6
    test dl, 2
    jz .z7
    xor edx, 0xFFBF909
.z7:
    xor edx, 0x67
    retf
    times 64 - ($ - A.s7) hlt
A.s8:
    add edx, strict dword 0x7A0015C7
    rol edx, 7
    jmp A.s19
    xor edx, 0x33
    retf
    times 64 - ($ - A.s8) hlt
A.s9:
    nop
    nop
    nop
    add edx, strict dword 0x53572A77
    rol edx, 7
    call A.h
    xor edx, 0x3C
    retf
    times 64 - ($ - A.s9) hlt
A.s10:
    nop
    add edx, strict dword 0x498D41EE
    rol edx, 26
    jmp short .j10
    times 3 hlt
.j10:
    xor edx, 0xF
    retf
    times 64 - ($ - A.s10) hlt
A.s11:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x7CF83AF3
    rol edx, 19
    xor edx, 0x19
    retf
    times 64 - ($ - A.s11) hlt
A.s12:
    nop
    nop
    add edx, strict dword 0x762A59D9
    rol edx, 6
    xor edx, 0x34
    retf
    times 64 - ($ - A.s12) hlt
A.s13:
    nop
    nop
    add edx, strict dword 0x6EBF8BF5
    rol edx, 16
    jmp A.s24
    xor edx, 0x7F
    retf
    times 64 - ($ - A.s13) hlt
A.s14:
    nop
    nop
    nop
    add edx, strict dword 0x717BE37C
    rol edx, 10
    jmp short .j14
    times 3 hlt
.j14:
    xor edx, 0x14
    retf
    times 64 - ($ - A.s14) hlt
A.s15:
    nop
    nop
    nop
    nop
    nop
    add edx, strict dword 0x5BA5D23E
    rol edx, 17
    jmp short .j15
    times 3 hlt
.j15:
    xor edx, 0x46
    retf
    times 64 - ($ - A.s15) hlt
A.s16:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x5FC43B5A
    rol edx, 18
    jmp short .j16
    times 11 hlt
.j16:
    xor edx, 0x47
    retf
    times 64 - ($ - A.s16) hlt
A.s17:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x4E6D44F1
    rol edx, 7
    call A.h
    xor edx, 0x50
    retf
    times 64 - ($ - A.s17) hlt
A.s18:
    nop
    nop
    add edx, strict dword 0x6AB55329
    rol edx, 12
    mov cx, 4
.l18:
    lea edx, [edx + edx*2 + 0x78]
    dec cx
    jnz .l18
    xor edx, 0x27
    retf
    times 64 - ($ - A.s18) hlt
A.s19:
    nop
    add edx, strict dword 0x4D380EAD
    rol edx, 7
    jmp short .j19
    times 6 hlt
.j19:
    xor edx, 0x63
    retf
    times 64 - ($ - A.s19) hlt
A.s20:
    nop
    nop
    nop
    add edx, strict dword 0x6FFBEC14
    rol edx, 7
    call A.h
    xor edx, 0x56
    retf
    times 64 - ($ - A.s20) hlt
A.s21:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x73088629
    rol edx, 23
    xor edx, 0x34
    retf
    times 64 - ($ - A.s21) hlt
A.s22:
    nop
    add edx, strict dword 0x7B10216B
    rol edx, 25
    jmp A.s28
    xor edx, 0x3E
    retf
    times 64 - ($ - A.s22) hlt
A.s23:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x70125AD8
    rol edx, 23
    jmp short .j23
    times 8 hlt
.j23:
    xor edx, 0x14
    retf
    times 64 - ($ - A.s23) hlt
A.s24:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x48DFF96C
    rol edx, 16
    xor edx, 0x63
    retf
    times 64 - ($ - A.s24) hlt
A.s25:
    nop
    nop
    nop
    nop
    nop
    add edx, strict dword 0x7DD89C45
    rol edx, 3
    xor edx, 0x6
    retf
    times 64 - ($ - A.s25) hlt
A.s26:
    nop
    nop
    add edx, strict dword 0x54474FB0
    rol edx, 11
    jmp short .j26
    times 8 hlt
.j26:
    xor edx, 0x15
    retf
    times 64 - ($ - A.s26) hlt
A.s27:
    nop
    nop
    nop
    add edx, strict dword 0x48E3C76F
    rol edx, 29
    mov cx, 2
.l27:
    lea edx, [edx + edx*2 + 0x7E]
    dec cx
    jnz .l27
    xor edx, 0x13
    retf
    times 64 - ($ - A.s27) hlt
A.s28:
    nop
    nop
    nop
    nop
    nop
    add edx, strict dword 0x5D3E8D55
    rol edx, 17
    jmp short .j28
    times 5 hlt
.j28:
    xor edx, 0x7A
    retf
    times 64 - ($ - A.s28) hlt
A.s29:
    nop
    nop
    nop
    nop
    nop
    add edx, strict dword 0x4347C591
    rol edx, 25
    jmp A.s31
    xor edx, 0x73
    retf
    times 64 - ($ - A.s29) hlt
A.s30:
    push eax
    in al, 0x92
    xor al, 2
    out 0x92, al
    pop eax
    nop
    rol edx, 3
    add edx, 0x11
    retf
    times 64 - ($ - A.s30) nop
A.s31:
    not edx
    retf
A.h:
    add edx, 0x62E9E89E
    ror edx, 7
    ret
    times 64 - ($ - A.s31) hlt
B:
B.s0:
    add edx, strict dword 0x7E02BCA5
    rol edx, 20
    xor edx, 0x3D
    retf
    times 64 - ($ - B.s0) hlt
B.s1:
    nop
    nop
    add edx, strict dword 0x51C409A4
    rol edx, 19
    jmp B.s6
    xor edx, 0x62
    retf
    times 64 - ($ - B.s1) hlt
B.s2:
    nop
    nop
    nop
    nop
    nop
    add edx, strict dword 0x414F5546
    rol edx, 14
    call B.h
    xor edx, 0x7A
    retf
    times 64 - ($ - B.s2) hlt
B.s3:
    nop
    nop
    nop
    nop
    nop
    add edx, strict dword 0x430211D8
    rol edx, 10
    jmp B.s24
    xor edx, 0x1F
    retf
    times 64 - ($ - B.s3) hlt
B.s4:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x75E6982A
    rol edx, 10
    call B.h
    xor edx, 0x60
    retf
    times 64 - ($ - B.s4) hlt
B.s5:
    nop
    add edx, strict dword 0x5117C414
    rol edx, 6
    jmp short .j5
    times 4 hlt
.j5:
    xor edx, 0x17
    retf
    times 64 - ($ - B.s5) hlt
B.s6:
    add edx, strict dword 0x5224701E
    rol edx, 16
    test dl, 2
    jz .z6
    xor edx, 0x6F04DF17
.z6:
    xor edx, 0xF
    retf
    times 64 - ($ - B.s6) hlt
B.s7:
    nop
    nop
    nop
    nop
    nop
    add edx, strict dword 0x6402F191
    rol edx, 6
    mov cx, 3
.l7:
    lea edx, [edx + edx*2 + 0x33]
    dec cx
    jnz .l7
    xor edx, 0x3F
    retf
    times 64 - ($ - B.s7) hlt
B.s8:
    nop
    add edx, strict dword 0x4F8383FC
    rol edx, 7
    jmp short .j8
    times 13 hlt
.j8:
    xor edx, 0x19
    retf
    times 64 - ($ - B.s8) hlt
B.s9:
    nop
    nop
    nop
    nop
    nop
    add edx, strict dword 0x5F41E403
    rol edx, 19
    test dl, 1
    jz .z9
    xor edx, 0x65367E26
.z9:
    xor edx, 0x76
    retf
    times 64 - ($ - B.s9) hlt
B.s10:
    add edx, strict dword 0x719E7368
    rol edx, 16
    xor edx, 0x32
    retf
    times 64 - ($ - B.s10) hlt
B.s11:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x5670230F
    rol edx, 29
    call B.h
    xor edx, 0x20
    retf
    times 64 - ($ - B.s11) hlt
B.s12:
    nop
    nop
    nop
    nop
    nop
    add edx, strict dword 0x4D76C2BE
    rol edx, 12
    test dl, 8
    jz .z12
    xor edx, 0x31C68682
.z12:
    xor edx, 0x13
    retf
    times 64 - ($ - B.s12) hlt
B.s13:
    nop
    nop
    add edx, strict dword 0x5CF241E2
    rol edx, 30
    xor edx, 0x68
    retf
    times 64 - ($ - B.s13) hlt
B.s14:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x66CB1CFB
    rol edx, 19
    jmp B.s18
    xor edx, 0x45
    retf
    times 64 - ($ - B.s14) hlt
B.s15:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x47AFC0DA
    rol edx, 18
    jmp B.s21
    xor edx, 0x7B
    retf
    times 64 - ($ - B.s15) hlt
B.s16:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x67B33B37
    rol edx, 11
    call B.h
    xor edx, 0x43
    retf
    times 64 - ($ - B.s16) hlt
B.s17:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x584341B2
    rol edx, 4
    call B.h
    xor edx, 0x29
    retf
    times 64 - ($ - B.s17) hlt
B.s18:
    nop
    add edx, strict dword 0x6D780A7B
    rol edx, 4
    mov cx, 3
.l18:
    lea edx, [edx + edx*2 + 0xE]
    dec cx
    jnz .l18
    xor edx, 0x6F
    retf
    times 64 - ($ - B.s18) hlt
B.s19:
    add edx, strict dword 0x536B5464
    rol edx, 4
    call B.h
    xor edx, 0x67
    retf
    times 64 - ($ - B.s19) hlt
B.s20:
    nop
    nop
    nop
    add edx, strict dword 0x40A5421E
    rol edx, 21
    xor edx, 0x57
    retf
    times 64 - ($ - B.s20) hlt
B.s21:
    nop
    nop
    nop
    nop
    nop
    add edx, strict dword 0x5A52BFE3
    rol edx, 16
    jmp B.s31
    xor edx, 0x31
    retf
    times 64 - ($ - B.s21) hlt
B.s22:
    nop
    nop
    nop
    add edx, strict dword 0x49015DBF
    rol edx, 9
    jmp short .j22
    times 14 hlt
.j22:
    xor edx, 0x5
    retf
    times 64 - ($ - B.s22) hlt
B.s23:
    nop
    add edx, strict dword 0x63464852
    rol edx, 24
    jmp B.s27
    xor edx, 0x5C
    retf
    times 64 - ($ - B.s23) hlt
B.s24:
    nop
    nop
    nop
    add edx, strict dword 0x7A5DF357
    rol edx, 27
    jmp short .j24
    times 13 hlt
.j24:
    xor edx, 0x29
    retf
    times 64 - ($ - B.s24) hlt
B.s25:
    nop
    nop
    nop
    add edx, strict dword 0x5D28051A
    rol edx, 22
    xor edx, 0x53
    retf
    times 64 - ($ - B.s25) hlt
B.s26:
    add edx, strict dword 0x44CA8CE8
    rol edx, 17
    jmp short .j26
    times 12 hlt
.j26:
    xor edx, 0x5B
    retf
    times 64 - ($ - B.s26) hlt
B.s27:
    nop
    nop
    nop
    nop
    add edx, strict dword 0x71FB72B9
    rol edx, 8
    test dl, 16
    jz .z27
    xor edx, 0x1F6631E9
.z27:
    xor edx, 0x3D
    retf
    times 64 - ($ - B.s27) hlt
B.s28:
    nop
    nop
    nop
    add edx, strict dword 0x7166E50D
    rol edx, 11
    test dl, 1
    jz .z28
    xor edx, 0x14B832A7
.z28:
    xor edx, 0x28
    retf
    times 64 - ($ - B.s28) hlt
B.s29:
    nop
    add edx, strict dword 0x67E6DAD6
    rol edx, 30
    mov cx, 2
.l29:
    lea edx, [edx + edx*2 + 0xC]
    dec cx
    jnz .l29
    xor edx, 0x46
    retf
    times 64 - ($ - B.s29) hlt
B.s30:
    push eax
    in al, 0x92
    xor al, 2
    out 0x92, al
    pop eax
    nop
    rol edx, 3
    add edx, 0x11
    retf
    times 64 - ($ - B.s30) nop
B.s31:
    not edx
    retf
B.h:
    add edx, 0x3B2E4036
    ror edx, 7
    ret
    times 64 - ($ - B.s31) hlt
T:
    nop
    nop
    nop
    nop
    nop
    add edx, strict dword 0x5A5A5A5A
    rol edx, 5
    times 16 - ($ - T) nop
fptr: dd 0
CODEEND:
    push ds
    push es
    mov ax, 0x1000
    mov ds, ax
    xor ax, ax
    mov es, ax
    mov si, A
    xor di, di
    mov cx, 512
    rep movsd
    mov ax, 0xFFFF
    mov es, ax
    mov si, B
    mov di, 0x10
    mov cx, 512
    rep movsd
    mov si, T
    xor di, di
    mov cx, 4
    rep movsd
    pop es
    pop ds
    mov eax, 0xCA000000
    out 0xE4, eax
    mov edx, 0xA43E68DB
    mov al, 0
    out 0x92, al
    call 0x0000:0x0280
    call 0xF800:0x8740
    mov al, 2
    out 0x92, al
    mov word [fs:dword 0x100183], 0x598A
    call 0xF090:0xFCC0
    call 0xFF00:0x1240
    xor dword [0x345], 0x6AC987
    mov dword [cs:fptr], 0xF090F980
    call far [cs:fptr]
    xor dword [fs:dword 0x5C7], 0xF44EC
    call 0xF800:0x8540
    mov byte [0x6C6], 0x5C
    nop
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000001
    out 0xE4, eax
    mov edx, 0x95D4E316
    call 0xFFFF:0x0001
    call 0x0000:0x0080
    mov byte [fs:dword 0x285], 0xA6
    call 0x0000:0x00C0
    mov al, 2
    out 0x92, al
    call 0x0000:0x05C0
    call 0xF090:0xF9C0
    nop
    nop
    nop
    nop
    nop
    mov dword [cs:fptr], 0x00000580
    call far [cs:fptr]
    call 0xFF00:0x1580
    call 0xFFC0:0x0480
    call 0xFFC0:0x09C0
    call 0xF800:0x8580
    mov dword [es:0x596], 0x4B108204
    nop
    nop
    call 0x0000:0x0080
    xor dword [0x447], 0x6EF3B
    call 0xFF00:0x10C0
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000002
    out 0xE4, eax
    mov edx, 0xCAFCC2CE
    mov si, 3
LP2:
    call 0xFFFF:0x0002
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1180
    mov dword [cs:fptr], 0xFF001100
    call far [cs:fptr]
    call 0xF800:0x8180
    call 0xF800:0x8380
    mov dword [cs:fptr], 0xF8008180
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFC00800
    call far [cs:fptr]
    call 0xFFFF:0x0190
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0750
    mov al, 0
    out 0x92, al
    call 0xF800:0x8740
    mov al, 2
    out 0x92, al
    call 0xF090:0xFB00
    mov al, 0
    out 0x92, al
    call 0x0000:0x0740
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0110
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP2
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000003
    out 0xE4, eax
    mov edx, 0xB83EAF44
    mov si, 3
LP3:
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1080
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xFFFF:0x0005
    mov dword [cs:fptr], 0xFF001140
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0790
    mov al, 0
    out 0x92, al
    call 0x0000:0x02C0
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    dec si
    jnz LP3
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000004
    out 0xE4, eax
    mov edx, 0xE43489FC
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x000002C0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x09C0
    mov dword [0x2C7], 0x726113AF
    nop
    nop
    nop
    nop
    nop
    nop
    mov dword [cs:fptr], 0xFF001240
    call far [cs:fptr]
    mov dword [0x5C7], 0x7A282B26
    call 0xFFFF:0x0002
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF80085C0
    call far [cs:fptr]
    call 0xFFFF:0x0003
    mov dword [cs:fptr], 0x00000780
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x05D0
    call 0x0000:0x02C0
    mov dword [0x4C4], 0x5BCDB43D
    call 0xFFFF:0x0005
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0B80
    mov al, 2
    out 0x92, al
    mov word [es:0x5D6], 0x6DC5
    call 0x0000:0x05C0
    call 0x0000:0x0140
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000005
    out 0xE4, eax
    mov edx, 0xA1464D25
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1700
    mov al, 0
    out 0x92, al
    call 0xF800:0x8000
    mov dword [cs:fptr], 0xFFFF0050
    call far [cs:fptr]
    call 0x0000:0x0240
    mov al, 2
    out 0x92, al
    mov dword [es:0x258], 0x5F6AC867
    mov dword [cs:fptr], 0xFFFF0410
    call far [cs:fptr]
    call 0xFFFF:0x0005
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1040
    mov dword [cs:fptr], 0x00000240
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov word [0x5], 0xA235
    mov dword [cs:fptr], 0xFF001000
    call far [cs:fptr]
    call 0xF800:0x8000
    call 0xFFFF:0x0002
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000006
    out 0xE4, eax
    mov edx, 0xF4EFF9F5
    mov al, 0
    out 0x92, al
    call 0xF090:0xFB00
    call 0xFFFF:0x0000
    mov dword [cs:fptr], 0x00000540
    call far [cs:fptr]
    mov byte [fs:dword 0x40A], 0x0F
    call 0xFFFF:0x05D0
    mov byte [es:0xDA], 0xC5
    mov dword [cs:fptr], 0x00000280
    call far [cs:fptr]
    call 0xFFFF:0x00D0
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000007
    out 0xE4, eax
    mov edx, 0xA4F30541
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFC004C0
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFF001300
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0490
    call far [cs:fptr]
    call 0xF090:0xFC40
    mov byte [0x3CB], 0x1F
    call 0xF090:0xFE80
    call 0xFFFF:0x0790
    xor dword [es:0x693], 0xED6222
    call 0x0000:0x0680
    mov dword [es:0xD8], 0x6C2ED2D4
    call 0xFFFF:0x0710
    call 0xFFFF:0x0750
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0005
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x685], 0x72AA8603
    mov dword [cs:fptr], 0xFFFF00D0
    call far [cs:fptr]
    call 0xF800:0x8680
    mov dword [fs:dword 0x1003C7], 0x6B1EF8D9
    call 0xF090:0xFAC0
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000008
    out 0xE4, eax
    mov edx, 0xD464D1D8
    mov si, 3
LP8:
    call 0xFFFF:0x0790
    mov al, 0
    out 0x92, al
    call 0xF090:0xF940
    call 0xFF00:0x1440
    call 0xFFC0:0x0800
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xFF00:0x12C0
    call 0xFFFF:0x0790
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0x0000:0x0400
    mov dword [cs:fptr], 0xF80083C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP8
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000009
    out 0xE4, eax
    mov edx, 0xCEB2E17B
    call 0xF800:0x8280
    mov byte [0x286], 0xA4
    call 0xFFFF:0x0005
    call 0xFFC0:0x0A00
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0590
    mov al, 0
    out 0x92, al
    mov dword [fs:dword 0x246], 0x7EC950F5
    mov dword [cs:fptr], 0xFFC00980
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF090FD00
    call far [cs:fptr]
    call 0xF800:0x8100
    mov dword [cs:fptr], 0xFFFF0250
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00540
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xF800:0x8140
    mov byte [fs:dword 0x10060A], 0xA8
    call 0x0000:0x0600
    mov dword [0x246], 0x579F9418
    call 0xF090:0xF840
    mov al, 2
    out 0x92, al
    call 0x0000:0x0280
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00000A
    out 0xE4, eax
    mov edx, 0x7BEE82E6
    mov si, 4
LP10:
    call 0x0000:0x02C0
    call 0x0000:0x02C0
    call 0x0000:0x0500
    mov al, 2
    out 0x92, al
    call 0xF090:0xFCC0
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0002
    mov dword [cs:fptr], 0xF090FCC0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP10
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00000B
    out 0xE4, eax
    mov edx, 0xFE3C7B07
    mov dword [cs:fptr], 0xFFFF0590
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xF090:0xFDC0
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1000
    call 0x0000:0x0040
    mov al, 2
    out 0x92, al
    mov byte [fs:dword 0x585], 0x2D
    mov dword [cs:fptr], 0xFFFF06D0
    call far [cs:fptr]
    call 0xFFFF:0x06D0
    mov dword [cs:fptr], 0xFFFF06D0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00000C
    out 0xE4, eax
    mov edx, 0x1464CC3C
    mov si, 2
LP12:
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0005
    mov dword [cs:fptr], 0x00000640
    call far [cs:fptr]
    nop
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1640
    mov al, 2
    out 0x92, al
    dec si
    jnz LP12
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00000D
    out 0xE4, eax
    mov edx, 0x6457A4FC
    mov si, 3
LP13:
    call 0xF800:0x8380
    mov al, 0
    out 0x92, al
    call 0x0000:0x0680
    call 0x0000:0x0080
    call 0xF090:0xF800
    mov al, 2
    out 0x92, al
    call 0x0000:0x0680
    mov dword [cs:fptr], 0xFFC00780
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0x0000:0x0680
    mov al, 2
    out 0x92, al
    call 0xF090:0xF800
    call 0xFF00:0x1100
    mov al, 2
    out 0x92, al
    dec si
    jnz LP13
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00000E
    out 0xE4, eax
    mov edx, 0xBD474815
    mov al, 0
    out 0x92, al
    call 0x0000:0x0600
    mov al, 2
    out 0x92, al
    mov dword [es:0x2D7], 0x69EF0880
    call 0x0000:0x0040
    call 0xFFFF:0x0002
    call 0xFFFF:0x02D0
    mov al, 0
    out 0x92, al
    mov byte [es:0x2DA], 0xCB
    nop
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0050
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00000F
    out 0xE4, eax
    mov edx, 0x1045AC6F
    mov al, 0
    out 0x92, al
    call 0xF090:0xF980
    call 0xF800:0x8600
    mov word [es:0x457], 0x414C
    call 0xFFC0:0x0440
    call 0x0000:0x0300
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000010
    out 0xE4, eax
    mov edx, 0xA30534BE
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0005
    call 0x0000:0x0280
    call 0xFFFF:0x0002
    call 0x0000:0x01C0
    mov dword [fs:dword 0x2C7], 0x65AF9F78
    call 0x0000:0x0180
    mov al, 2
    out 0x92, al
    call 0xF800:0x8180
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF80082C0
    call far [cs:fptr]
    xor dword [0x284], 0xA06F00
    call 0x0000:0x02C0
    call 0xFFFF:0x0650
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000011
    out 0xE4, eax
    mov edx, 0xBB7AB65D
    mov dword [0x305], 0x75723F16
    call 0x0000:0x0480
    mov al, 2
    out 0x92, al
    call 0x0000:0x0440
    mov dword [cs:fptr], 0x00000300
    call far [cs:fptr]
    mov dword [cs:fptr], 0x00000300
    call far [cs:fptr]
    xor dword [0x87], 0xE0B9F9
    call 0xF800:0x8300
    mov dword [es:0x318], 0x54A93D9B
    mov dword [cs:fptr], 0xFFC00700
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000012
    out 0xE4, eax
    mov edx, 0x3E4E5410
    mov si, 4
LP18:
    mov dword [cs:fptr], 0xFFFF0450
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00400
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0x0000:0x0540
    call 0xF800:0x8680
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0090
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000080
    call far [cs:fptr]
    call 0x0000:0x0080
    mov al, 0
    out 0x92, al
    call 0x0000:0x0280
    mov dword [cs:fptr], 0xFFFF0010
    call far [cs:fptr]
    call 0x0000:0x0080
    mov al, 2
    out 0x92, al
    call 0xF800:0x81C0
    mov al, 2
    out 0x92, al
    dec si
    jnz LP18
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000013
    out 0xE4, eax
    mov edx, 0x56666F4B
    mov si, 3
LP19:
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0005
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xFF00:0x1380
    call 0xFFFF:0x0002
    call 0xFF00:0x1380
    mov al, 2
    out 0x92, al
    call 0x0000:0x0380
    call 0xFFFF:0x0710
    mov dword [cs:fptr], 0x00000700
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFC009C0
    call far [cs:fptr]
    call 0xF800:0x8540
    mov dword [cs:fptr], 0xF8008700
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP19
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000014
    out 0xE4, eax
    mov edx, 0xFAF90553
    mov si, 5
LP20:
    call 0x0000:0x03C0
    call 0xF090:0xFDC0
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF8008180
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0AC0
    call 0xFF00:0x1200
    call 0xFFFF:0x0210
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x05D0
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFF001340
    call far [cs:fptr]
    call 0xFF00:0x1180
    mov al, 0
    out 0x92, al
    call 0xF090:0xFDC0
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    dec si
    jnz LP20
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000015
    out 0xE4, eax
    mov edx, 0x14CC4B66
    mov al, 0
    out 0x92, al
    mov word [0x248], 0x03C8
    call 0xFFFF:0x0005
    mov al, 2
    out 0x92, al
    call 0xF090:0xFC00
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0x0000:0x0780
    mov al, 2
    out 0x92, al
    mov dword [0x2C7], 0x518619B7
    mov dword [cs:fptr], 0x00000780
    call far [cs:fptr]
    call 0xF800:0x8100
    nop
    nop
    mov dword [cs:fptr], 0xF090F940
    call far [cs:fptr]
    mov dword [0x607], 0x4E5701BE
    call 0xFFFF:0x0000
    call 0xF800:0x8100
    call 0xFFFF:0x0000
    call 0x0000:0x0540
    mov al, 2
    out 0x92, al
    call 0x0000:0x0280
    call 0xFF00:0x1100
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000016
    out 0xE4, eax
    mov edx, 0xD685CEA2
    mov byte [es:0x215], 0xA2
    call 0xF090:0xFDC0
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000500
    call far [cs:fptr]
    call 0xF090:0xFE40
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1200
    mov dword [es:0x214], 0x66874B70
    call 0xFFC0:0x0580
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0210
    mov dword [cs:fptr], 0x00000180
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0600
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000017
    out 0xE4, eax
    mov edx, 0xF3E8469C
    mov si, 4
LP23:
    call 0xFFFF:0x0090
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0210
    call 0xF800:0x81C0
    nop
    mov dword [cs:fptr], 0xFFFF0150
    call far [cs:fptr]
    call 0xFFFF:0x0003
    call 0xF090:0xFAC0
    call 0xF090:0xF840
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    dec si
    jnz LP23
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000018
    out 0xE4, eax
    mov edx, 0x67E81206
    call 0xF090:0xFEC0
    mov dword [cs:fptr], 0xFFFF0550
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFF001100
    call far [cs:fptr]
    call 0xFFC0:0x06C0
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0550
    mov word [fs:dword 0x100146], 0x256D
    call 0xFFC0:0x0540
    mov dword [cs:fptr], 0xFF0012C0
    call far [cs:fptr]
    xor dword [es:0x114], 0x779D01
    call 0xF090:0xF840
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000019
    out 0xE4, eax
    mov edx, 0x450C7C45
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0001
    call 0x0000:0x0540
    call 0x0000:0x0340
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0004
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00001A
    out 0xE4, eax
    mov edx, 0xCDAEB706
    mov dword [cs:fptr], 0x00000700
    call far [cs:fptr]
    mov dword [cs:fptr], 0x00000780
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0690
    mov al, 2
    out 0x92, al
    call 0xF090:0xFDC0
    xor dword [fs:dword 0x607], 0x7EEDDC
    mov dword [cs:fptr], 0xFFFF0790
    call far [cs:fptr]
    mov dword [es:0x617], 0x56426CE1
    mov dword [cs:fptr], 0xFFC00800
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00001B
    out 0xE4, eax
    mov edx, 0x1F825541
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0900
    mov byte [fs:dword 0x100508], 0x5D
    nop
    nop
    nop
    nop
    call 0x0000:0x0640
    mov al, 0
    out 0x92, al
    nop
    nop
    mov dword [cs:fptr], 0x00000640
    call far [cs:fptr]
    call 0xFF00:0x11C0
    mov al, 2
    out 0x92, al
    mov word [es:0x56], 0x6CD9
    call 0xFFFF:0x0510
    mov dword [0x506], 0x6BC6BC35
    mov dword [cs:fptr], 0xFFFF07D0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xF090:0xF740
    call 0xFFFF:0x07D0
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0650
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00001C
    out 0xE4, eax
    mov edx, 0xB269DBFC
    call 0xFFC0:0x0B80
    call 0xF800:0x8300
    call 0x0000:0x0580
    mov dword [cs:fptr], 0xFFFF0210
    call far [cs:fptr]
    mov byte [es:0x755], 0x31
    call 0xF090:0xFA40
    call 0x0000:0x03C0
    mov byte [es:0x6D7], 0x23
    call 0xFFFF:0x0790
    mov al, 2
    out 0x92, al
    call 0x0000:0x0740
    call 0xFFFF:0x0310
    call 0xFFFF:0x0002
    call 0xFF00:0x16C0
    call 0xFFC0:0x0400
    call 0x0000:0x0780
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00001D
    out 0xE4, eax
    mov edx, 0x9F35765A
    mov al, 2
    out 0x92, al
    call 0xF090:0xFC00
    mov al, 0
    out 0x92, al
    mov dword [es:0x315], 0x74AD32D0
    mov dword [cs:fptr], 0x00000140
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF8008140
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF0310
    call far [cs:fptr]
    call 0xFFFF:0x0005
    call 0xFF00:0x1080
    nop
    call 0xFFFF:0x0001
    mov byte [es:0x55A], 0xD5
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0004
    mov dword [fs:dword 0x284], 0x64C91056
    call 0xFFFF:0x0000
    xor dword [es:0x516], 0x9C2E54
    mov dword [cs:fptr], 0xFFFF0150
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xF800:0x8240
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00001E
    out 0xE4, eax
    mov edx, 0xCF35C56E
    mov al, 2
    out 0x92, al
    call 0x0000:0x05C0
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0700
    mov al, 2
    out 0x92, al
    call 0xF090:0xFA00
    mov al, 0
    out 0x92, al
    call 0x0000:0x0380
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00001F
    out 0xE4, eax
    mov edx, 0x74956223
    mov si, 3
LP31:
    mov al, 2
    out 0x92, al
    call 0xF800:0x8580
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0003
    nop
    nop
    nop
    nop
    nop
    call 0xFFFF:0x0004
    mov dword [cs:fptr], 0xFFFF0790
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0005
    mov al, 2
    out 0x92, al
    call 0x0000:0x0300
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00600
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF090FC80
    call far [cs:fptr]
    call 0xFFFF:0x0210
    mov dword [cs:fptr], 0xFFC00740
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0310
    call 0xFFFF:0x0004
    mov al, 0
    out 0x92, al
    dec si
    jnz LP31
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000020
    out 0xE4, eax
    mov edx, 0x7C7BF3C0
    mov si, 5
LP32:
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0003
    call 0xFFFF:0x0550
    mov al, 0
    out 0x92, al
    call 0xF090:0xFB80
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0940
    mov al, 0
    out 0x92, al
    dec si
    jnz LP32
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000021
    out 0xE4, eax
    mov edx, 0x8C3FC5F4
    mov si, 2
LP33:
    mov dword [cs:fptr], 0x00000380
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xF800:0x8100
    call 0xFFFF:0x0050
    mov dword [cs:fptr], 0xFF001640
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF06D0
    call far [cs:fptr]
    call 0x0000:0x0480
    mov dword [cs:fptr], 0xFFC00880
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0x0000:0x0480
    call 0xFFFF:0x0001
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0050
    call 0xF800:0x8640
    mov al, 2
    out 0x92, al
    nop
    mov al, 0
    out 0x92, al
    dec si
    jnz LP33
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000022
    out 0xE4, eax
    mov edx, 0x9CFC1E9
    mov si, 2
LP34:
    call 0x0000:0x0440
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0450
    call 0x0000:0x0440
    call 0xFFFF:0x0002
    mov al, 0
    out 0x92, al
    dec si
    jnz LP34
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000023
    out 0xE4, eax
    mov edx, 0xAB632399
    mov si, 2
LP35:
    mov dword [cs:fptr], 0xFFFF0150
    call far [cs:fptr]
    call 0xF090:0xF9C0
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFC006C0
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF090FC80
    call far [cs:fptr]
    call 0xFF00:0x12C0
    call 0xF800:0x8580
    mov dword [cs:fptr], 0xFF0014C0
    call far [cs:fptr]
    call 0xFFFF:0x04D0
    mov al, 0
    out 0x92, al
    dec si
    jnz LP35
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000024
    out 0xE4, eax
    mov edx, 0x4B70C3F0
    mov si, 4
LP36:
    call 0x0000:0x0500
    call 0xFFC0:0x0900
    mov al, 2
    out 0x92, al
    call 0x0000:0x0500
    mov al, 0
    out 0x92, al
    call 0x0000:0x0500
    call 0xFFFF:0x0510
    nop
    mov al, 2
    out 0x92, al
    call 0x0000:0x0500
    mov al, 0
    out 0x92, al
    call 0xF800:0x8040
    mov al, 2
    out 0x92, al
    call 0xF800:0x8680
    mov al, 0
    out 0x92, al
    dec si
    jnz LP36
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000025
    out 0xE4, eax
    mov edx, 0xC1A2BC9C
    mov dword [cs:fptr], 0x00000500
    call far [cs:fptr]
    call 0xFFC0:0x0840
    mov byte [0x448], 0x26
    call 0xFFFF:0x0490
    mov word [0x485], 0x0250
    call 0xF800:0x8200
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000026
    out 0xE4, eax
    mov edx, 0xF201E57E
    mov si, 3
LP38:
    mov dword [cs:fptr], 0xFFC00640
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0x0000:0x0200
    mov dword [cs:fptr], 0xFFFF0210
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF090F900
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF0710
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0x0000:0x07C0
    mov al, 2
    out 0x92, al
    dec si
    jnz LP38
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000027
    out 0xE4, eax
    mov edx, 0x4B8CBFC0
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF8008680
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov byte [es:0x518], 0x4C
    call 0xFFC0:0x0980
    mov al, 0
    out 0x92, al
    call 0x0000:0x0180
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0490
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFF001500
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xF800:0x8580
    mov al, 2
    out 0x92, al
    call 0x0000:0x0500
    call 0xFF00:0x13C0
    mov dword [fs:dword 0x2C7], 0x7515EF65
    call 0xF090:0xF9C0
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0980
    call 0x0000:0x0500
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000028
    out 0xE4, eax
    mov edx, 0xE1D907ED
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00800
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov byte [es:0x55A], 0x65
    call 0xFFC0:0x0500
    mov dword [cs:fptr], 0x00000100
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF090F840
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0x0000:0x0600
    mov dword [cs:fptr], 0xFFFF0110
    call far [cs:fptr]
    call 0xF090:0xFD00
    mov al, 0
    out 0x92, al
    call 0xF800:0x8100
    mov word [es:0x557], 0x5F8F
    call 0xFFFF:0x0005
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000029
    out 0xE4, eax
    mov edx, 0xF865D02C
    call 0xF800:0x83C0
    xor dword [fs:dword 0x3C8], 0x3EF4C5
    nop
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x04D0
    xor dword [fs:dword 0x4C4], 0x29D4E7
    mov dword [cs:fptr], 0xFFC007C0
    call far [cs:fptr]
    mov word [fs:dword 0x4C5], 0x3223
    call 0x0000:0x0400
    mov dword [cs:fptr], 0xFF0014C0
    call far [cs:fptr]
    call 0xF800:0x83C0
    mov dword [cs:fptr], 0xFFFF04D0
    call far [cs:fptr]
    mov dword [es:0x4D4], 0x4F27E65E
    call 0x0000:0x01C0
    mov word [fs:dword 0x1003CA], 0x6084
    call 0xF800:0x8400
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0390
    call 0xFFC0:0x07C0
    mov dword [es:0x1D8], 0x6864DF7D
    call 0xF090:0xF9C0
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00002A
    out 0xE4, eax
    mov edx, 0x87008BE0
    mov al, 2
    out 0x92, al
    mov byte [fs:dword 0x100146], 0x3F
    call 0x0000:0x0740
    call 0x0000:0x03C0
    mov dword [cs:fptr], 0x00000400
    call far [cs:fptr]
    call 0x0000:0x0140
    mov dword [es:0x193], 0x4C48BD72
    call 0xFF00:0x1400
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00002B
    out 0xE4, eax
    mov edx, 0xE6BF439C
    mov si, 4
LP43:
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0000
    call 0xFFFF:0x0750
    call 0xFFFF:0x0001
    mov al, 0
    out 0x92, al
    dec si
    jnz LP43
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00002C
    out 0xE4, eax
    mov edx, 0x55CB7F09
    call 0xFFFF:0x0150
    call 0xFFFF:0x0001
    call 0xF800:0x8580
    call 0xF800:0x8400
    call 0xFFFF:0x0004
    mov dword [cs:fptr], 0xFF001580
    call far [cs:fptr]
    call 0xFFFF:0x0002
    xor dword [fs:dword 0x407], 0xE6A98B
    call 0xFFFF:0x0002
    mov word [fs:dword 0x409], 0x0711
    call 0xFF00:0x1540
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00002D
    out 0xE4, eax
    mov edx, 0x39AC400D
    mov si, 2
LP45:
    mov dword [cs:fptr], 0xF090FB00
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000080
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x07D0
    mov dword [cs:fptr], 0xFFFF07D0
    call far [cs:fptr]
    call 0xFF00:0x1080
    call 0xFFFF:0x0000
    mov dword [cs:fptr], 0xFFFF0090
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP45
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00002E
    out 0xE4, eax
    mov edx, 0xC092A819
    mov si, 2
LP46:
    mov al, 0
    out 0x92, al
    call 0x0000:0x0380
    mov al, 2
    out 0x92, al
    call 0x0000:0x0380
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1380
    mov dword [cs:fptr], 0xFFFF0710
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF8008380
    call far [cs:fptr]
    call 0xFF00:0x1700
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00B00
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP46
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00002F
    out 0xE4, eax
    mov edx, 0xFF31B8B0
    call 0xF800:0x8780
    mov dword [cs:fptr], 0xFFFF0790
    call far [cs:fptr]
    call 0xFFFF:0x0004
    mov dword [cs:fptr], 0xFFFF0790
    call far [cs:fptr]
    call 0xFFC0:0x0540
    call 0xF090:0xFE80
    xor dword [0x3], 0x8A0C0
    call 0x0000:0x0000
    mov al, 0
    out 0x92, al
    xor dword [fs:dword 0x44], 0x48E810
    call 0xFF00:0x1780
    mov al, 0
    out 0x92, al
    call 0x0000:0x0000
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0790
    call far [cs:fptr]
    xor dword [es:0x156], 0xF0CCED
    call 0xF800:0x80C0
    mov dword [cs:fptr], 0xFF001440
    call far [cs:fptr]
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000030
    out 0xE4, eax
    mov edx, 0xC64FC40D
    mov si, 2
LP48:
    call 0xFF00:0x1380
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0005
    call 0xFFFF:0x0002
    mov dword [cs:fptr], 0xFFC00880
    call far [cs:fptr]
    call 0xFFFF:0x0610
    mov al, 0
    out 0x92, al
    dec si
    jnz LP48
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000031
    out 0xE4, eax
    mov edx, 0x85D0D87D
    mov si, 4
LP49:
    call 0xFFFF:0x02D0
    mov al, 2
    out 0x92, al
    call 0x0000:0x0040
    call 0x0000:0x0580
    mov al, 0
    out 0x92, al
    call 0xF800:0x82C0
    call 0x0000:0x02C0
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0050
    call far [cs:fptr]
    call 0x0000:0x0240
    call 0xFFFF:0x0002
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0001
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1200
    call 0x0000:0x0240
    call 0xF800:0x8580
    mov al, 0
    out 0x92, al
    dec si
    jnz LP49
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000032
    out 0xE4, eax
    mov edx, 0xBE209778
    call 0x0000:0x0000
    nop
    nop
    nop
    nop
    mov dword [cs:fptr], 0xF090F700
    call far [cs:fptr]
    mov byte [0x6C7], 0x04
    mov dword [cs:fptr], 0xFFFF03D0
    call far [cs:fptr]
    call 0xF800:0x8780
    call 0xFFFF:0x0005
    call 0xFFFF:0x0001
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000033
    out 0xE4, eax
    mov edx, 0xAD6285B6
    call 0xFFFF:0x00D0
    mov al, 2
    out 0x92, al
    call 0x0000:0x0180
    mov al, 0
    out 0x92, al
    mov dword [fs:dword 0x100648], 0x63D6A021
    call 0xFFFF:0x0290
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0600
    mov dword [cs:fptr], 0xFFFF0190
    call far [cs:fptr]
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov dword [0x547], 0x764B26F8
    call 0xFF00:0x10C0
    mov al, 2
    out 0x92, al
    mov word [es:0x693], 0x7B55
    call 0xFFFF:0x0002
    mov byte [0x685], 0x83
    call 0xF800:0x8080
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000034
    out 0xE4, eax
    mov edx, 0x2A757E32
    nop
    call 0xFFFF:0x00D0
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0440
    mov dword [0x3], 0x6DB896BD
    mov dword [cs:fptr], 0xFFFF00D0
    call far [cs:fptr]
    call 0xFFFF:0x0450
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF090F740
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1580
    mov al, 2
    out 0x92, al
    xor dword [0x44], 0x4D0A33
    call 0xF090:0xF7C0
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    call 0x0000:0x0300
    mov dword [0x584], 0x53399CF2
    mov dword [cs:fptr], 0x000006C0
    call far [cs:fptr]
    mov byte [fs:dword 0x10060A], 0xD5
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    mov byte [0xCA], 0xB0
    call 0xF090:0xFC80
    call 0xFFFF:0x0003
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000035
    out 0xE4, eax
    mov edx, 0x5BF6539F
    mov dword [fs:dword 0x305], 0x5188E1D5
    mov dword [cs:fptr], 0x00000780
    call far [cs:fptr]
    call 0xFFFF:0x0002
    mov dword [cs:fptr], 0x000006C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov byte [fs:dword 0x100308], 0x86
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    mov dword [es:0x318], 0x65A6A8EF
    call 0xFFFF:0x0000
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000036
    out 0xE4, eax
    mov edx, 0x641D39D6
    call 0xFFFF:0x0710
    nop
    nop
    nop
    mov dword [fs:dword 0x708], 0x597B398A
    call 0x0000:0x00C0
    xor dword [es:0xD7], 0x2FE180
    mov dword [cs:fptr], 0xF090FD00
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000540
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xF800:0x8640
    mov al, 2
    out 0x92, al
    call 0x0000:0x0600
    call 0xFFFF:0x0610
    call 0x0000:0x07C0
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0610
    mov al, 2
    out 0x92, al
    xor dword [0xC7], 0xE31F36
    call 0x0000:0x07C0
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000037
    out 0xE4, eax
    mov edx, 0x1B1AACEC
    mov al, 2
    out 0x92, al
    call 0xF800:0x8680
    mov dword [cs:fptr], 0xF090F800
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF0050
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0510
    call far [cs:fptr]
    call 0x0000:0x0100
    mov byte [0x509], 0xE8
    call 0xFFFF:0x0790
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0790
    mov dword [cs:fptr], 0xFFC00B80
    call far [cs:fptr]
    mov dword [0x44], 0x77D0DB49
    call 0xFFFF:0x0790
    call 0xFFFF:0x0150
    nop
    nop
    nop
    nop
    call 0x0000:0x0680
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000038
    out 0xE4, eax
    mov edx, 0xF0FDFC9F
    call 0xF800:0x8700
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0050
    call 0x0000:0x0100
    mov dword [cs:fptr], 0xFF001100
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000039
    out 0xE4, eax
    mov edx, 0x19D98DAB
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x100248], 0x6F51FF19
    call 0xF090:0xFC80
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF8008780
    call far [cs:fptr]
    call 0xFFC0:0x0B80
    call 0xFFFF:0x0000
    call 0xFFFF:0x0250
    mov al, 2
    out 0x92, al
    call 0xF090:0xFAC0
    mov dword [cs:fptr], 0xF090F940
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00003A
    out 0xE4, eax
    mov edx, 0xFA0FF48B
    call 0xFFFF:0x0002
    mov al, 0
    out 0x92, al
    nop
    nop
    mov dword [cs:fptr], 0xFF0014C0
    call far [cs:fptr]
    mov word [es:0x458], 0xBB04
    mov dword [cs:fptr], 0xFF0011C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00003B
    out 0xE4, eax
    mov edx, 0x442F3AB9
    mov byte [es:0x75B], 0x6D
    call 0xF090:0xF740
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x44], 0x6C1C7DC1
    mov dword [cs:fptr], 0xFFFF0690
    call far [cs:fptr]
    call 0x0000:0x07C0
    call 0xF800:0x8200
    call 0x0000:0x0680
    mov al, 0
    out 0x92, al
    xor dword [0x584], 0xEE93FD
    mov dword [cs:fptr], 0xF090F7C0
    call far [cs:fptr]
    mov dword [es:0x658], 0x4F15B5B6
    call 0xFFC0:0x0600
    call 0xF800:0x8580
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00003C
    out 0xE4, eax
    mov edx, 0x483E2B3E
    nop
    nop
    call 0xFFFF:0x0190
    mov dword [cs:fptr], 0xFFFF0650
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [es:0x4D3], 0x6C09FE84
    mov dword [cs:fptr], 0x00000140
    call far [cs:fptr]
    mov dword [fs:dword 0x100407], 0x63DE5B83
    call 0xFFFF:0x0002
    mov al, 0
    out 0x92, al
    call 0x0000:0x0180
    mov al, 2
    out 0x92, al
    call 0xF800:0x8400
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0410
    mov al, 0
    out 0x92, al
    call 0xF090:0xFE80
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFF001640
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF090FEC0
    call far [cs:fptr]
    mov dword [es:0x97], 0x507AC0CA
    call 0xFFFF:0x0150
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00003D
    out 0xE4, eax
    mov edx, 0x1C0E0EF2
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1300
    mov al, 0
    out 0x92, al
    mov word [0x305], 0x0C4F
    call 0xFFFF:0x0310
    call 0x0000:0x07C0
    mov word [0x4C4], 0xC666
    call 0xF090:0xFB80
    call 0xFF00:0x12C0
    mov dword [fs:dword 0x1001C5], 0x4F92F323
    call 0x0000:0x0480
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00003E
    out 0xE4, eax
    mov edx, 0xF2E859F3
    xor dword [es:0x616], 0x980247
    call 0xFFC0:0x0B80
    call 0x0000:0x0500
    call 0xFFFF:0x0610
    mov dword [cs:fptr], 0xFFC00B80
    call far [cs:fptr]
    mov dword [es:0xD8], 0x661A61C2
    call 0xF800:0x80C0
    mov al, 0
    out 0x92, al
    mov byte [fs:dword 0xCA], 0x19
    mov dword [cs:fptr], 0x000000C0
    call far [cs:fptr]
    mov dword [0xC7], 0x73B1D50D
    mov dword [cs:fptr], 0xF090FC80
    call far [cs:fptr]
    call 0xFFFF:0x0005
    mov dword [cs:fptr], 0xFF001780
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00003F
    out 0xE4, eax
    mov edx, 0x9A44DC84
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1780
    call 0xFFFF:0x0005
    call 0x0000:0x0340
    mov al, 0
    out 0x92, al
    call 0x0000:0x0300
    mov dword [cs:fptr], 0x000005C0
    call far [cs:fptr]
    mov dword [fs:dword 0x100345], 0x663EA29F
    call 0xF090:0xFA00
    mov dword [fs:dword 0x100305], 0x5625F802
    call 0xFFFF:0x0790
    mov dword [cs:fptr], 0xFF001200
    call far [cs:fptr]
    call 0xF800:0x8780
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000040
    out 0xE4, eax
    mov edx, 0x3E2936AC
    call 0xFF00:0x1740
    call 0xF800:0x8240
    call 0xFFFF:0x0450
    call 0xFFFF:0x0001
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000041
    out 0xE4, eax
    mov edx, 0xE5F87602
    mov si, 5
LP65:
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0700
    call 0x0000:0x0000
    mov al, 2
    out 0x92, al
    nop
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0590
    call 0xF800:0x8580
    mov al, 2
    out 0x92, al
    dec si
    jnz LP65
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000042
    out 0xE4, eax
    mov edx, 0x6CF2198F
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0310
    call far [cs:fptr]
    call 0x0000:0x0700
    call 0xFFC0:0x0680
    mov al, 2
    out 0x92, al
    mov dword [0x3], 0x7BFB1D02
    call 0xF090:0xF980
    call 0xF800:0x8000
    call 0xFF00:0x11C0
    mov word [es:0x295], 0x2EE9
    nop
    nop
    nop
    nop
    nop
    call 0x0000:0x0000
    call 0xFFC0:0x05C0
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000043
    out 0xE4, eax
    mov edx, 0x55BD3596
    mov byte [es:0x196], 0x10
    call 0xFFFF:0x0004
    mov dword [cs:fptr], 0x000003C0
    call far [cs:fptr]
    call 0xFFFF:0x0001
    nop
    nop
    nop
    xor dword [0x1C5], 0x37CDED
    call 0xFFFF:0x0001
    call 0x0000:0x0700
    call 0xF800:0x8700
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000044
    out 0xE4, eax
    mov edx, 0x5AE6163F
    mov dword [cs:fptr], 0x000003C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x07C0
    mov word [es:0x98], 0x13F7
    mov dword [cs:fptr], 0xF8008380
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000045
    out 0xE4, eax
    mov edx, 0x77891E31
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000000
    call far [cs:fptr]
    mov byte [es:0x256], 0x8F
    call 0x0000:0x0000
    mov byte [0x246], 0x06
    call 0xFFFF:0x0002
    call 0xFFFF:0x0210
    call 0xFF00:0x1500
    call 0x0000:0x0780
    mov al, 0
    out 0x92, al
    call 0xF800:0x8240
    mov al, 2
    out 0x92, al
    mov dword [0x506], 0x48CC5487
    call 0xFFFF:0x0003
    nop
    nop
    nop
    nop
    call 0xFFFF:0x0710
    mov dword [0x87], 0x69CE3B0C
    call 0xFF00:0x1080
    call 0x0000:0x0240
    mov byte [fs:dword 0x248], 0x66
    call 0xFFFF:0x0090
    call 0xFFFF:0x0250
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000046
    out 0xE4, eax
    mov edx, 0x1C4678EC
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF8008680
    call far [cs:fptr]
    call 0xF800:0x8540
    call 0xFFFF:0x0390
    call 0xFFFF:0x0550
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0410
    call 0x0000:0x01C0
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0940
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x345], 0x5FC2D48E
    call 0x0000:0x01C0
    mov dword [fs:dword 0x1006C7], 0x7A6F1037
    call 0xFFFF:0x0000
    mov dword [cs:fptr], 0xF8008080
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000047
    out 0xE4, eax
    mov edx, 0x2C15915E
    call 0xFFFF:0x0610
    call 0x0000:0x0340
    mov al, 0
    out 0x92, al
    mov word [es:0x3D9], 0x5346
    mov dword [cs:fptr], 0x00000480
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [es:0x98], 0x7164C252
    mov dword [cs:fptr], 0x00000080
    call far [cs:fptr]
    call 0x0000:0x0600
    mov al, 0
    out 0x92, al
    xor dword [fs:dword 0x1001C5], 0x7AB63E
    call 0xFFFF:0x05D0
    call 0xFFFF:0x03D0
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x07C0
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000048
    out 0xE4, eax
    mov edx, 0x24F12558
    mov si, 4
LP72:
    call 0x0000:0x0740
    call 0x0000:0x0140
    mov dword [cs:fptr], 0xFFC00540
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0x0000:0x0680
    call 0x0000:0x0680
    call 0xFFC0:0x0900
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0750
    mov al, 0
    out 0x92, al
    call 0x0000:0x01C0
    call 0xFFC0:0x0A80
    mov dword [cs:fptr], 0x00000740
    call far [cs:fptr]
    nop
    mov al, 2
    out 0x92, al
    dec si
    jnz LP72
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000049
    out 0xE4, eax
    mov edx, 0x38F22EFC
    mov si, 3
LP73:
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1780
    mov al, 0
    out 0x92, al
    call 0xF800:0x8240
    call 0xF090:0xF7C0
    mov dword [cs:fptr], 0xFF0011C0
    call far [cs:fptr]
    call 0xFF00:0x10C0
    call 0x0000:0x0240
    call 0xF800:0x8240
    call 0xFFFF:0x0002
    call 0x0000:0x0600
    call 0xF800:0x80C0
    call 0xFF00:0x11C0
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    dec si
    jnz LP73
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00004A
    out 0xE4, eax
    mov edx, 0xE3D85A24
    mov dword [cs:fptr], 0xF8008040
    call far [cs:fptr]
    mov dword [es:0x2D7], 0x6974C455
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0x0000:0x0440
    call 0xFFC0:0x0880
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000400
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000500
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0x0000:0x02C0
    mov dword [cs:fptr], 0x00000640
    call far [cs:fptr]
    call 0xFFC0:0x06C0
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0800
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00004B
    out 0xE4, eax
    mov edx, 0x81359B3B
    call 0xFFFF:0x00D0
    call 0xFFC0:0x0980
    mov al, 0
    out 0x92, al
    call 0xF090:0xFC40
    mov al, 2
    out 0x92, al
    call 0x0000:0x0540
    mov dword [cs:fptr], 0x00000180
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov word [es:0x516], 0xBA7A
    nop
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x1000C8], 0x6371DAA6
    call 0xF090:0xF800
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0000
    mov byte [es:0x558], 0xCD
    mov dword [cs:fptr], 0xFF001540
    call far [cs:fptr]
    call 0xFFFF:0x0000
    mov al, 2
    out 0x92, al
    xor dword [es:0x193], 0x3D7AA
    call 0x0000:0x0180
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x00D0
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00004C
    out 0xE4, eax
    mov edx, 0x68678D17
    mov al, 2
    out 0x92, al
    mov word [es:0x119], 0x71B2
    call 0xF800:0x81C0
    call 0xFFFF:0x0000
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0590
    call 0xF800:0x8000
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00004D
    out 0xE4, eax
    mov edx, 0x6D95E3A1
    mov si, 5
LP77:
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000100
    call far [cs:fptr]
    call 0xFFFF:0x02D0
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0110
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00500
    call far [cs:fptr]
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0x0000:0x0300
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0110
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP77
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00004E
    out 0xE4, eax
    mov edx, 0xE748E040
    mov si, 3
LP78:
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0A00
    call 0xF800:0x8240
    call 0xFFFF:0x0610
    call 0xFF00:0x1780
    mov dword [cs:fptr], 0xFFC00A00
    call far [cs:fptr]
    call 0xF090:0xFD80
    call 0xFF00:0x1480
    nop
    mov al, 2
    out 0x92, al
    dec si
    jnz LP78
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00004F
    out 0xE4, eax
    mov edx, 0x2693A81D
    mov si, 5
LP79:
    mov dword [cs:fptr], 0xFFFF00D0
    call far [cs:fptr]
    call 0xFFFF:0x0410
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0AC0
    mov dword [cs:fptr], 0x000006C0
    call far [cs:fptr]
    call 0xFFFF:0x0410
    call 0x0000:0x0640
    mov dword [cs:fptr], 0xFFC00AC0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP79
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000050
    out 0xE4, eax
    mov edx, 0x9AD6B6F4
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x01D0
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xFF00:0x15C0
    mov dword [cs:fptr], 0xFFC00A40
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0190
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFF00:0x13C0
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xF800:0x8640
    mov dword [fs:dword 0x100305], 0x589E3886
    mov dword [cs:fptr], 0xFF001140
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000051
    out 0xE4, eax
    mov edx, 0x8FB82CD
    mov al, 0
    out 0x92, al
    call 0xF090:0xFDC0
    call 0xF090:0xF7C0
    mov al, 2
    out 0x92, al
    nop
    mov word [0x5], 0x56C5
    mov dword [cs:fptr], 0xFFC00A80
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov byte [fs:dword 0x100584], 0x59
    nop
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0x0000:0x00C0
    mov al, 0
    out 0x92, al
    mov dword [fs:dword 0xC7], 0x53037C53
    call 0xFF00:0x1580
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov dword [0xC7], 0x7A4DE8DE
    call 0xFF00:0x1480
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000052
    out 0xE4, eax
    mov edx, 0x923BAE74
    call 0xFFFF:0x03D0
    call 0xFFC0:0x0940
    mov al, 0
    out 0x92, al
    call 0x0000:0x0480
    mov dword [fs:dword 0x100485], 0x689DC67D
    call 0xFFC0:0x07C0
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0840
    mov al, 0
    out 0x92, al
    mov dword [0x3C8], 0x6B9A4673
    call 0x0000:0x0380
    mov al, 2
    out 0x92, al
    mov word [fs:dword 0x386], 0xB30D
    call 0xF800:0x8440
    call 0xFFFF:0x03D0
    mov dword [cs:fptr], 0xF090FAC0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0490
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xF090:0xFAC0
    xor dword [0x447], 0x2E0A43
    nop
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x03D0
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000053
    out 0xE4, eax
    mov edx, 0x16925544
    mov al, 0
    out 0x92, al
    nop
    nop
    mov dword [cs:fptr], 0xF090FC80
    call far [cs:fptr]
    mov dword [es:0x1D5], 0x42244726
    nop
    nop
    mov dword [cs:fptr], 0xFFFF0610
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF090FE40
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    xor dword [0x5C7], 0xD87437
    call 0xFFFF:0x0000
    call 0xFFFF:0x05D0
    xor dword [0x305], 0x8F2222
    mov dword [cs:fptr], 0xF090FE40
    call far [cs:fptr]
    call 0x0000:0x0340
    mov dword [es:0x13], 0x701CFF25
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    xor dword [es:0x617], 0x7D85CB
    mov dword [cs:fptr], 0xF8008600
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000054
    out 0xE4, eax
    mov edx, 0xB305BA43
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000340
    call far [cs:fptr]
    call 0xFFFF:0x0001
    call 0xFF00:0x1340
    call 0xF090:0xFB40
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00A00
    call far [cs:fptr]
    call 0xFF00:0x1300
    call 0xFFC0:0x0A00
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000055
    out 0xE4, eax
    mov edx, 0xAAA56B9D
    call 0x0000:0x0580
    mov dword [cs:fptr], 0x00000580
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0x0000:0x0500
    mov dword [cs:fptr], 0xF090F800
    call far [cs:fptr]
    call 0xFFFF:0x0002
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000056
    out 0xE4, eax
    mov edx, 0x3EC4C03B
    mov si, 5
LP86:
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000140
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFF001140
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000140
    call far [cs:fptr]
    call 0xFFFF:0x03D0
    call 0x0000:0x0200
    call 0xFFFF:0x0150
    mov al, 0
    out 0x92, al
    call 0x0000:0x01C0
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0002
    call 0xFFFF:0x0150
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF8008180
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP86
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000057
    out 0xE4, eax
    mov edx, 0x6A301156
    call 0xFFC0:0x0400
    mov dword [0x2C7], 0x627B43CB
    call 0xFFFF:0x0690
    mov dword [fs:dword 0x1002C7], 0x447441FD
    mov dword [cs:fptr], 0xFFFF0410
    call far [cs:fptr]
    xor dword [0x2C7], 0x582467
    call 0xF090:0xFA40
    call 0x0000:0x0400
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000058
    out 0xE4, eax
    mov edx, 0x7653FC9B
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000200
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0003
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    mov byte [0x407], 0x40
    call 0xFFFF:0x06D0
    mov dword [cs:fptr], 0xFF001540
    call far [cs:fptr]
    call 0xFFFF:0x0004
    mov dword [es:0x558], 0x772F273E
    call 0xFFC0:0x0580
    mov dword [cs:fptr], 0x00000200
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF8008400
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000059
    out 0xE4, eax
    mov edx, 0x863F4F56
    mov si, 5
LP89:
    mov al, 2
    out 0x92, al
    call 0xF090:0xFC40
    mov dword [cs:fptr], 0xF8008780
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0690
    mov dword [cs:fptr], 0xF090FC40
    call far [cs:fptr]
    call 0xFFC0:0x05C0
    call 0xF800:0x8780
    nop
    nop
    nop
    nop
    nop
    call 0x0000:0x0540
    nop
    call 0x0000:0x02C0
    mov dword [cs:fptr], 0xFF001680
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFF00:0x11C0
    mov al, 0
    out 0x92, al
    dec si
    jnz LP89
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00005A
    out 0xE4, eax
    mov edx, 0x9130699A
    call 0xFFFF:0x0210
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0002
    mov dword [0x2C7], 0x64310BA1
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xFFFF:0x0001
    call 0xFFFF:0x0350
    call 0xFFFF:0x0004
    xor dword [es:0x214], 0x6F7712
    call 0xFF00:0x1200
    mov al, 0
    out 0x92, al
    call 0xF800:0x8340
    call 0x0000:0x0280
    mov al, 2
    out 0x92, al
    call 0xF090:0xFC80
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x02D0
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00005B
    out 0xE4, eax
    mov edx, 0x933FCCB6
    mov dword [cs:fptr], 0xFF0012C0
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF8008400
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFF001400
    call far [cs:fptr]
    call 0xF090:0xFE40
    call 0xF090:0xFE40
    mov dword [cs:fptr], 0xFFC00A80
    call far [cs:fptr]
    call 0xFF00:0x1680
    call 0xFFC0:0x0940
    mov dword [cs:fptr], 0xFFC00B40
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF0690
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    mov dword [es:0x758], 0x4B255C53
    call 0xFFFF:0x0690
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00005C
    out 0xE4, eax
    mov edx, 0xFD6C8F84
    mov si, 4
LP92:
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00440
    call far [cs:fptr]
    mov dword [cs:fptr], 0x00000740
    call far [cs:fptr]
    call 0xFF00:0x1740
    call 0xFFC0:0x0B40
    mov al, 0
    out 0x92, al
    dec si
    jnz LP92
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00005D
    out 0xE4, eax
    mov edx, 0x354B1568
    mov si, 3
LP93:
    nop
    nop
    nop
    nop
    nop
    nop
    call 0x0000:0x0540
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0110
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000680
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF090FC40
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0000
    call 0xFF00:0x1340
    mov al, 0
    out 0x92, al
    dec si
    jnz LP93
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00005E
    out 0xE4, eax
    mov edx, 0x21A50E0
    mov dword [cs:fptr], 0xF8008400
    call far [cs:fptr]
    nop
    nop
    nop
    nop
    call 0xFFFF:0x03D0
    call 0xFFFF:0x03D0
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    mov dword [cs:fptr], 0x000007C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [0x407], 0x5C5EC661
    nop
    nop
    call 0xFF00:0x1640
    mov dword [cs:fptr], 0xFFC00A40
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0001
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00005F
    out 0xE4, eax
    mov edx, 0x99BDD82D
    mov si, 2
LP95:
    mov dword [cs:fptr], 0xF80084C0
    call far [cs:fptr]
    mov dword [cs:fptr], 0x000007C0
    call far [cs:fptr]
    call 0xFFFF:0x0490
    call 0xF090:0xFBC0
    mov al, 2
    out 0x92, al
    call 0xF800:0x87C0
    call 0xFFFF:0x0005
    mov al, 0
    out 0x92, al
    call 0x0000:0x04C0
    nop
    nop
    nop
    mov dword [cs:fptr], 0xF8008180
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0x0000:0x0180
    nop
    mov al, 0
    out 0x92, al
    call 0x0000:0x07C0
    mov al, 0
    out 0x92, al
    dec si
    jnz LP95
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000060
    out 0xE4, eax
    mov edx, 0x39771281
    mov dword [cs:fptr], 0xF8008540
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    nop
    nop
    xor dword [es:0x417], 0x64EA35
    call 0xFFFF:0x03D0
    call 0xFFFF:0x0510
    mov word [0x507], 0x6B5B
    call 0x0000:0x0600
    mov word [fs:dword 0x100608], 0x913E
    call 0x0000:0x03C0
    mov al, 0
    out 0x92, al
    mov word [0x609], 0x3E9F
    mov dword [cs:fptr], 0xFFC00900
    call far [cs:fptr]
    call 0xF090:0xFD00
    mov al, 2
    out 0x92, al
    mov dword [es:0x516], 0x75BA4617
    mov dword [cs:fptr], 0xF80081C0
    call far [cs:fptr]
    call 0xFFFF:0x00D0
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1500
    mov word [0x4], 0x4B1B
    mov dword [cs:fptr], 0xFFFF0510
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000061
    out 0xE4, eax
    mov edx, 0x7672780A
    nop
    nop
    nop
    nop
    nop
    xor dword [0x3], 0xB3F29F
    mov dword [cs:fptr], 0x00000240
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [es:0x594], 0x419450C1
    call 0x0000:0x0000
    mov dword [0x447], 0x7914F5FF
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xF090:0xFA00
    mov dword [cs:fptr], 0xF8008000
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [0x305], 0x6492C2D2
    call 0x0000:0x0240
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000062
    out 0xE4, eax
    mov edx, 0x40E2FCA2
    mov dword [cs:fptr], 0xFFFF04D0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xF800:0x8540
    call 0xFF00:0x1040
    call 0x0000:0x0540
    call 0xFFFF:0x0004
    call 0xFFFF:0x0150
    call 0x0000:0x0140
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000063
    out 0xE4, eax
    mov edx, 0xCF193C2B
    mov si, 5
LP99:
    call 0xFFC0:0x0B00
    mov dword [cs:fptr], 0x00000340
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00AC0
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF8008600
    call far [cs:fptr]
    call 0xFFFF:0x0004
    mov al, 0
    out 0x92, al
    dec si
    jnz LP99
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000064
    out 0xE4, eax
    mov edx, 0x2D705FF2
    mov dword [cs:fptr], 0xF090F840
    call far [cs:fptr]
    mov byte [es:0x659], 0x06
    nop
    call 0xFF00:0x1080
    call 0xFFFF:0x0590
    mov dword [cs:fptr], 0x00000600
    call far [cs:fptr]
    mov dword [0x1C5], 0x7D0DBDD0
    call 0xFFC0:0x0480
    call 0xFFFF:0x0610
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0005
    call 0x0000:0x0580
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1600
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000065
    out 0xE4, eax
    mov edx, 0xF3D027A2
    mov si, 2
LP101:
    mov al, 0
    out 0x92, al
    call 0xF800:0x8500
    call 0xFF00:0x13C0
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0510
    call 0xFFFF:0x0510
    nop
    call 0xFFC0:0x0540
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x000000C0
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF80080C0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0000
    mov al, 2
    out 0x92, al
    dec si
    jnz LP101
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000066
    out 0xE4, eax
    mov edx, 0x7737C1B3
    call 0xFFFF:0x05D0
    call 0xF800:0x82C0
    call 0xF800:0x80C0
    call 0x0000:0x0180
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x05D0
    mov byte [es:0xD8], 0x64
    call 0x0000:0x0180
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x146], 0x514FF76C
    nop
    mov dword [cs:fptr], 0xFFC00880
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [0x5C7], 0x42A65A07
    call 0xFF00:0x1340
    nop
    nop
    nop
    call 0xFFFF:0x00D0
    mov al, 2
    out 0x92, al
    call 0x0000:0x00C0
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000067
    out 0xE4, eax
    mov edx, 0xD6B99BEA
    nop
    nop
    nop
    nop
    nop
    mov dword [fs:dword 0xC7], 0x513C9096
    call 0xFFC0:0x0440
    call 0xFFFF:0x00D0
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF8008700
    call far [cs:fptr]
    mov byte [0x488], 0xA7
    call 0xFFFF:0x03D0
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000068
    out 0xE4, eax
    mov edx, 0x2082544C
    mov byte [fs:dword 0x6C7], 0x35
    call 0xFFFF:0x07D0
    call 0xFFFF:0x03D0
    call 0xFFFF:0x0005
    mov dword [cs:fptr], 0xFF0013C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    xor dword [0x3C8], 0x11CA47
    call 0xFFFF:0x03D0
    mov al, 2
    out 0x92, al
    call 0x0000:0x03C0
    call 0xFFFF:0x0001
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000069
    out 0xE4, eax
    mov edx, 0x57518DEB
    mov dword [cs:fptr], 0x00000600
    call far [cs:fptr]
    call 0x0000:0x0400
    mov al, 2
    out 0x92, al
    call 0x0000:0x0400
    mov al, 0
    out 0x92, al
    mov dword [es:0x417], 0x453739A0
    call 0x0000:0x0340
    mov al, 2
    out 0x92, al
    call 0xF800:0x8400
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0010
    mov al, 2
    out 0x92, al
    call 0x0000:0x0280
    call 0xFFC0:0x07C0
    call 0x0000:0x07C0
    mov dword [0x284], 0x79A203DA
    call 0x0000:0x0000
    call 0xFFFF:0x0410
    mov al, 0
    out 0x92, al
    nop
    nop
    mov byte [0x409], 0x18
    call 0xFFFF:0x03D0
    xor dword [0x284], 0x588F58
    call 0x0000:0x01C0
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00006A
    out 0xE4, eax
    mov edx, 0xDD076A7A
    mov word [fs:dword 0x586], 0x02CE
    call 0xF090:0xF800
    call 0x0000:0x0180
    mov dword [0x748], 0x693A1F7C
    mov dword [cs:fptr], 0xF090FE40
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [0x4C4], 0x5348E59F
    mov dword [cs:fptr], 0xFF001280
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    xor dword [fs:dword 0x100584], 0xF7DDCD
    call 0xFFFF:0x0290
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00006B
    out 0xE4, eax
    mov edx, 0xA350BF15
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x607], 0x4F607009
    call 0xFF00:0x1640
    mov al, 0
    out 0x92, al
    call 0x0000:0x0140
    call 0xFFFF:0x0000
    mov dword [0x1C5], 0x45AB2124
    call 0xFFFF:0x0003
    call 0xFFFF:0x0150
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    mov dword [cs:fptr], 0xF090F840
    call far [cs:fptr]
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0900
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00006C
    out 0xE4, eax
    mov edx, 0x7F5620A6
    mov si, 2
LP108:
    call 0xFFFF:0x0003
    call 0xFFC0:0x09C0
    call 0x0000:0x0480
    mov dword [cs:fptr], 0xFFFF0410
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF06D0
    call far [cs:fptr]
    call 0xF090:0xFC00
    mov dword [cs:fptr], 0xFFFF0610
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFF001700
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0x0000:0x0480
    call 0x0000:0x0480
    call 0xFFFF:0x0004
    mov al, 0
    out 0x92, al
    dec si
    jnz LP108
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00006D
    out 0xE4, eax
    mov edx, 0x47850634
    mov si, 5
LP109:
    mov al, 2
    out 0x92, al
    call 0x0000:0x0200
    call 0xFFFF:0x0490
    call 0xFFFF:0x00D0
    call 0xFFFF:0x0350
    call 0xFFFF:0x0210
    call 0xFFFF:0x0310
    call 0x0000:0x0480
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00600
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP109
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00006E
    out 0xE4, eax
    mov edx, 0x7F318519
    mov si, 4
LP110:
    call 0xF800:0x8500
    call 0xFFFF:0x06D0
    mov al, 2
    out 0x92, al
    call 0xF090:0xFE00
    call 0xFFC0:0x0B00
    call 0xFFFF:0x0390
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0350
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00B00
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFF001500
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1140
    nop
    nop
    nop
    nop
    call 0x0000:0x04C0
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00740
    call far [cs:fptr]
    nop
    nop
    nop
    call 0xF800:0x8140
    mov al, 0
    out 0x92, al
    dec si
    jnz LP110
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00006F
    out 0xE4, eax
    mov edx, 0xE97A5E47
    mov al, 2
    out 0x92, al
    call 0x0000:0x0180
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0610
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x100744], 0x47702EDB
    mov dword [cs:fptr], 0xF090FAC0
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF0110
    call far [cs:fptr]
    call 0xFFFF:0x0002
    call 0x0000:0x0740
    call 0x0000:0x0740
    call 0x0000:0x0640
    call 0xFFC0:0x0940
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0A40
    xor dword [0x3C8], 0x6B837D
    call 0xFF00:0x1640
    mov dword [es:0x516], 0x5B0C0F82
    mov dword [cs:fptr], 0xFFFF0650
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov byte [es:0x495], 0x1E
    call 0xFFC0:0x0A00
    mov dword [cs:fptr], 0xFFFF0610
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000070
    out 0xE4, eax
    mov edx, 0xFD089CD1
    mov si, 2
LP112:
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0840
    mov dword [cs:fptr], 0x00000400
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00440
    call far [cs:fptr]
    call 0xFFC0:0x0400
    mov dword [cs:fptr], 0xF090FB40
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0002
    call 0xFFFF:0x0010
    mov al, 2
    out 0x92, al
    dec si
    jnz LP112
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000071
    out 0xE4, eax
    mov edx, 0xE1C4FDE4
    call 0xFFFF:0x0410
    mov al, 0
    out 0x92, al
    xor dword [es:0x6D6], 0xF615CA
    call 0xFFFF:0x0001
    call 0xF800:0x8480
    call 0xFFFF:0x04D0
    mov al, 2
    out 0x92, al
    xor dword [fs:dword 0x1005C4], 0xD7CF9C
    call 0x0000:0x0140
    mov dword [0x203], 0x524CB56F
    call 0x0000:0x0140
    call 0xFF00:0x1140
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0250
    call far [cs:fptr]
    call 0xFFFF:0x0000
    mov byte [fs:dword 0x100246], 0xE7
    mov dword [cs:fptr], 0x00000000
    call far [cs:fptr]
    call 0xFF00:0x1480
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    mov dword [cs:fptr], 0x00000500
    call far [cs:fptr]
    mov byte [fs:dword 0x1005C7], 0xEE
    call 0xFFFF:0x0001
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000072
    out 0xE4, eax
    mov edx, 0x5F320E83
    mov al, 2
    out 0x92, al
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0790
    nop
    nop
    nop
    call 0xFF00:0x1140
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF090FD80
    call far [cs:fptr]
    call 0xFFFF:0x03D0
    call 0xFFFF:0x0150
    mov al, 2
    out 0x92, al
    call 0x0000:0x03C0
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000073
    out 0xE4, eax
    mov edx, 0x7780E7DF
    mov si, 2
LP115:
    call 0xFFFF:0x0510
    call 0x0000:0x0280
    mov dword [cs:fptr], 0xFF001180
    call far [cs:fptr]
    call 0x0000:0x0180
    mov dword [cs:fptr], 0x000000C0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0290
    call far [cs:fptr]
    call 0xF800:0x8280
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0690
    call far [cs:fptr]
    call 0xFFC0:0x0900
    call 0xFFFF:0x0000
    mov dword [cs:fptr], 0xF090F880
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP115
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000074
    out 0xE4, eax
    mov edx, 0x89A6AD99
    call 0xF800:0x8180
    mov dword [cs:fptr], 0xFFFF0090
    call far [cs:fptr]
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000100
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0650
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0002
    call 0xF090:0xFD40
    mov al, 0
    out 0x92, al
    call 0x0000:0x0100
    call 0xFF00:0x1240
    mov dword [cs:fptr], 0xFFC00400
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xF800:0x8100
    call 0xFF00:0x1680
    mov al, 0
    out 0x92, al
    mov dword [fs:dword 0x5C7], 0x403082D4
    call 0xFF00:0x1180
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000075
    out 0xE4, eax
    mov edx, 0xED0983AA
    mov si, 4
LP117:
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0110
    mov al, 2
    out 0x92, al
    call 0xF090:0xFE40
    call 0xF090:0xFAC0
    mov al, 0
    out 0x92, al
    call 0xF090:0xFE40
    call 0xFFFF:0x0090
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0001
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0480
    mov dword [cs:fptr], 0xF090F9C0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1580
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x00D0
    mov dword [cs:fptr], 0xFFFF0750
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP117
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000076
    out 0xE4, eax
    mov edx, 0x1CCFCDF
    mov si, 4
LP118:
    call 0x0000:0x0600
    call 0xFFC0:0x0740
    call 0xF800:0x8080
    nop
    nop
    nop
    nop
    call 0xFFFF:0x0150
    mov dword [cs:fptr], 0xFF001600
    call far [cs:fptr]
    call 0xFFFF:0x0003
    mov dword [cs:fptr], 0xFFFF0150
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000140
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0250
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP118
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000077
    out 0xE4, eax
    mov edx, 0xF6E1B949
    mov si, 5
LP119:
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0310
    mov dword [cs:fptr], 0xF8008680
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0x0000:0x0040
    nop
    nop
    call 0xFF00:0x1300
    call 0x0000:0x0140
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000680
    call far [cs:fptr]
    call 0xFFFF:0x0001
    mov dword [cs:fptr], 0xF8008040
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0x0000:0x0400
    mov al, 2
    out 0x92, al
    call 0x0000:0x0200
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0600
    call 0xFFFF:0x0390
    mov al, 0
    out 0x92, al
    dec si
    jnz LP119
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000078
    out 0xE4, eax
    mov edx, 0xD43F61D2
    mov si, 2
LP120:
    nop
    mov dword [cs:fptr], 0xFFC00480
    call far [cs:fptr]
    mov dword [cs:fptr], 0x000000C0
    call far [cs:fptr]
    call 0xFFFF:0x0001
    mov dword [cs:fptr], 0xFFFF0310
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000640
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF090F7C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1300
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF090F740
    call far [cs:fptr]
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFF001080
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP120
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000079
    out 0xE4, eax
    mov edx, 0x5CAB2F67
    mov dword [fs:dword 0x100284], 0x48940571
    call 0xFFFF:0x0005
    mov al, 2
    out 0x92, al
    call 0xF090:0xF7C0
    mov dword [cs:fptr], 0x00000280
    call far [cs:fptr]
    nop
    call 0xF090:0xF880
    mov dword [cs:fptr], 0xFF001280
    call far [cs:fptr]
    mov dword [es:0x214], 0x6E7E5C34
    call 0x0000:0x0280
    mov al, 0
    out 0x92, al
    mov byte [0x287], 0x74
    call 0x0000:0x0180
    call 0xF090:0xF8C0
    call 0xFFFF:0x0290
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00007A
    out 0xE4, eax
    mov edx, 0x81837BB8
    call 0xF800:0x8480
    call 0x0000:0x0000
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF090FC80
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0003
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000580
    call far [cs:fptr]
    mov dword [fs:dword 0x6C6], 0x51A86023
    call 0xFFC0:0x0400
    call 0x0000:0x0480
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00007B
    out 0xE4, eax
    mov edx, 0xC221B327
    mov al, 0
    out 0x92, al
    mov byte [0x607], 0xDF
    call 0xFF00:0x1100
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0090
    call far [cs:fptr]
    call 0xFFC0:0x0740
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x06D0
    call 0x0000:0x0400
    call 0xFFFF:0x0001
    mov al, 2
    out 0x92, al
    call 0xF800:0x8340
    mov al, 0
    out 0x92, al
    mov dword [0x607], 0x4954D19E
    call 0xFFFF:0x0110
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00007C
    out 0xE4, eax
    mov edx, 0xE999B048
    mov si, 3
LP124:
    mov al, 2
    out 0x92, al
    nop
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF80080C0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xF090:0xFD80
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0001
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0004
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1700
    mov al, 2
    out 0x92, al
    call 0xF090:0xFE00
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000380
    call far [cs:fptr]
    call 0xFFC0:0x0A80
    mov dword [cs:fptr], 0x00000680
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0B00
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0710
    mov dword [cs:fptr], 0x00000680
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP124
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00007D
    out 0xE4, eax
    mov edx, 0xD2D5A9B1
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000500
    call far [cs:fptr]
    xor dword [es:0x55], 0x5D3358
    mov dword [cs:fptr], 0xF8008040
    call far [cs:fptr]
    call 0xFFFF:0x0050
    call 0xFFC0:0x0A40
    call 0xFFFF:0x0510
    call 0xF090:0xFB40
    mov dword [0x648], 0x536E7073
    call 0xFFFF:0x0510
    nop
    nop
    nop
    nop
    nop
    call 0xF090:0xF740
    call 0x0000:0x0440
    call 0xFF00:0x17C0
    call 0xF800:0x8740
    call 0xF800:0x87C0
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000500
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00007E
    out 0xE4, eax
    mov edx, 0xF44285A9
    mov al, 0
    out 0x92, al
    mov byte [es:0x45A], 0xF5
    call 0x0000:0x0100
    call 0xF800:0x8340
    mov al, 2
    out 0x92, al
    mov byte [fs:dword 0x348], 0x59
    call 0xFFFF:0x0350
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000240
    call far [cs:fptr]
    call 0xFFFF:0x0003
    mov dword [cs:fptr], 0xFFFF0190
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    call 0x0000:0x0240
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0005
    call 0xFFFF:0x0004
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00007F
    out 0xE4, eax
    mov edx, 0xAB54EF90
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1780
    mov al, 2
    out 0x92, al
    call 0x0000:0x04C0
    call 0xFFC0:0x0600
    mov al, 0
    out 0x92, al
    call 0xF800:0x8200
    call 0xFFFF:0x0650
    call 0xFFFF:0x0210
    mov dword [fs:dword 0x203], 0x6D829438
    call 0xFFFF:0x0000
    mov word [es:0x596], 0xBA94
    mov dword [cs:fptr], 0x00000200
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF090FE80
    call far [cs:fptr]
    call 0xF090:0xF900
    mov al, 0
    out 0x92, al
    call 0xF800:0x8780
    mov al, 0
    out 0x92, al
    mov byte [0x204], 0x54
    mov dword [cs:fptr], 0xFFC00980
    call far [cs:fptr]
    mov dword [0x4C4], 0x69668654
    call 0x0000:0x0580
    mov dword [es:0x213], 0x6F426C7B
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000080
    out 0xE4, eax
    mov edx, 0xE7C106A8
    call 0xF800:0x8180
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000700
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0x0000:0x0280
    mov al, 2
    out 0x92, al
    mov dword [0x708], 0x57062C63
    call 0x0000:0x0180
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0003
    call 0xFFFF:0x0710
    mov dword [0x386], 0x730EC07D
    call 0xFF00:0x1300
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000081
    out 0xE4, eax
    mov edx, 0xCDBEFD9E
    call 0xFFFF:0x0003
    call 0xFFFF:0x0001
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1540
    call 0xFF00:0x1300
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000082
    out 0xE4, eax
    mov edx, 0xB94D55F
    mov si, 3
LP130:
    call 0xFF00:0x1080
    call 0x0000:0x0740
    call 0xFFFF:0x00D0
    call 0xFFFF:0x0002
    mov al, 2
    out 0x92, al
    call 0xF090:0xF780
    call 0xF800:0x82C0
    call 0xFFC0:0x0780
    call 0x0000:0x0100
    mov al, 0
    out 0x92, al
    dec si
    jnz LP130
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000083
    out 0xE4, eax
    mov edx, 0x27A1C20
    mov al, 2
    out 0x92, al
    mov word [0x685], 0x5474
    call 0xFFC0:0x05C0
    mov al, 0
    out 0x92, al
    call 0x0000:0x01C0
    mov dword [cs:fptr], 0xFFFF04D0
    call far [cs:fptr]
    call 0x0000:0x01C0
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000084
    out 0xE4, eax
    mov edx, 0x9CEC93AB
    call 0xF090:0xF880
    call 0x0000:0x07C0
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF80086C0
    call far [cs:fptr]
    call 0xF090:0xFDC0
    call 0xFFC0:0x0AC0
    call 0xFFFF:0x0190
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1180
    call 0xFF00:0x12C0
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000085
    out 0xE4, eax
    mov edx, 0x83E113C8
    mov si, 4
LP133:
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1140
    call 0xF800:0x8040
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0690
    mov al, 2
    out 0x92, al
    call 0xF090:0xF740
    call 0x0000:0x0040
    call 0xF090:0xF740
    call 0xFF00:0x1040
    mov dword [cs:fptr], 0xFFFF0250
    call far [cs:fptr]
    call 0xF800:0x8700
    call 0xFFFF:0x0210
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0003
    call 0xF800:0x8200
    mov al, 2
    out 0x92, al
    nop
    mov dword [cs:fptr], 0xF8008440
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP133
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000086
    out 0xE4, eax
    mov edx, 0xDED31334
    mov si, 3
LP134:
    call 0xFFFF:0x0610
    mov al, 2
    out 0x92, al
    call 0xF090:0xF940
    call 0xFFFF:0x0290
    call 0xFF00:0x1600
    call 0xF800:0x8240
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    nop
    call 0xF800:0x8240
    call 0xFFFF:0x0690
    call 0xFFFF:0x0000
    mov dword [cs:fptr], 0x00000600
    call far [cs:fptr]
    call 0xF090:0xFAC0
    call 0xFF00:0x1740
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0610
    mov al, 0
    out 0x92, al
    dec si
    jnz LP134
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000087
    out 0xE4, eax
    mov edx, 0xE3DD7C5A
    mov al, 2
    out 0x92, al
    nop
    nop
    mov dword [cs:fptr], 0xFFFF04D0
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF8008040
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF04D0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov word [es:0x458], 0x1677
    call 0xFFC0:0x0B80
    nop
    nop
    mov dword [cs:fptr], 0xFFFF0790
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000088
    out 0xE4, eax
    mov edx, 0xA43C4958
    call 0xF800:0x8380
    mov dword [cs:fptr], 0xF090F8C0
    call far [cs:fptr]
    mov dword [fs:dword 0x100386], 0x6713E145
    call 0xFFFF:0x0004
    mov al, 2
    out 0x92, al
    mov byte [0x607], 0x63
    call 0xFFC0:0x0780
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    call 0xFFC0:0x06C0
    mov al, 2
    out 0x92, al
    call 0x0000:0x0680
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000089
    out 0xE4, eax
    mov edx, 0x78A9442A
    call 0xFFFF:0x0290
    mov dword [cs:fptr], 0xF8008700
    call far [cs:fptr]
    call 0xFFC0:0x0BC0
    call 0xFFC0:0x07C0
    mov al, 0
    out 0x92, al
    mov dword [es:0x3D8], 0x677F6478
    call 0xFFFF:0x0000
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00008A
    out 0xE4, eax
    mov edx, 0xE0F265FE
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1340
    mov al, 0
    out 0x92, al
    call 0xF800:0x8240
    call 0xFFFF:0x0005
    call 0xFFFF:0x0000
    mov dword [0x284], 0x608C2925
    mov dword [cs:fptr], 0x00000280
    call far [cs:fptr]
    call 0xFFC0:0x0640
    mov dword [cs:fptr], 0xFFFF0750
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [es:0x258], 0x475DB5B9
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xF800:0x8340
    mov dword [cs:fptr], 0xFFC00440
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x05D0
    call 0x0000:0x0340
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00008B
    out 0xE4, eax
    mov edx, 0x74335ED0
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0004
    mov dword [es:0x315], 0x6BD156E0
    mov dword [cs:fptr], 0x00000000
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1380
    mov al, 0
    out 0x92, al
    mov dword [es:0x156], 0x421012EE
    call 0x0000:0x0000
    mov dword [cs:fptr], 0x00000000
    call far [cs:fptr]
    call 0xFFFF:0x0650
    mov word [0x5], 0x9F05
    call 0xFFC0:0x0A40
    mov al, 2
    out 0x92, al
    mov byte [0x387], 0x8A
    mov dword [cs:fptr], 0xF8008140
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF0390
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFC00540
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00008C
    out 0xE4, eax
    mov edx, 0xB3CC1DB6
    mov si, 5
LP140:
    nop
    nop
    nop
    nop
    nop
    call 0xF800:0x8600
    call 0x0000:0x0540
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0002
    call 0xFF00:0x1240
    call 0xFFFF:0x0000
    call 0xFFFF:0x0550
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0250
    mov al, 0
    out 0x92, al
    call 0xF090:0xFA80
    call 0xFF00:0x1080
    call 0x0000:0x0540
    call 0xF090:0xFD00
    call 0xFFC0:0x0400
    mov dword [cs:fptr], 0xF090FC40
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP140
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00008D
    out 0xE4, eax
    mov edx, 0x464FD657
    mov dword [fs:dword 0x1003C7], 0x57DA81F3
    call 0xFFC0:0x0840
    call 0xFFFF:0x02D0
    xor dword [fs:dword 0x3C8], 0xDA4D20
    call 0xFFFF:0x0650
    mov dword [0x607], 0x629F00E5
    mov dword [cs:fptr], 0xFF0012C0
    call far [cs:fptr]
    call 0xF800:0x8700
    call 0x0000:0x0140
    mov al, 0
    out 0x92, al
    xor dword [es:0x718], 0x5A09A8
    call 0xFFC0:0x0B00
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00008E
    out 0xE4, eax
    mov edx, 0xA631BF1B
    mov si, 3
LP142:
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0AC0
    mov dword [cs:fptr], 0x00000780
    call far [cs:fptr]
    call 0x0000:0x06C0
    mov dword [cs:fptr], 0xFFFF06D0
    call far [cs:fptr]
    call 0xFFC0:0x0AC0
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF8008380
    call far [cs:fptr]
    call 0xF800:0x8400
    call 0x0000:0x0540
    mov al, 2
    out 0x92, al
    dec si
    jnz LP142
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00008F
    out 0xE4, eax
    mov edx, 0x6E36E622
    mov si, 2
LP143:
    mov dword [cs:fptr], 0xFFFF0650
    call far [cs:fptr]
    call 0xF800:0x8480
    call 0xFF00:0x1140
    mov dword [cs:fptr], 0xFFFF0510
    call far [cs:fptr]
    call 0xF090:0xF740
    mov dword [cs:fptr], 0x00000440
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0310
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x000002C0
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF8008140
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP143
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000090
    out 0xE4, eax
    mov edx, 0x844DBA3
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0x0000:0x0480
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0003
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xFFFF:0x0410
    mov dword [cs:fptr], 0xF090FC40
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    nop
    mov dword [cs:fptr], 0x00000540
    call far [cs:fptr]
    mov dword [fs:dword 0x485], 0x5A8AFC72
    call 0xFFFF:0x06D0
    mov dword [cs:fptr], 0xFFFF0550
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [es:0x2D7], 0x669BE600
    call 0xFFFF:0x0004
    mov dword [es:0x6D7], 0x41A499D2
    call 0xFFFF:0x0002
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000091
    out 0xE4, eax
    mov edx, 0x60D3482
    call 0x0000:0x0300
    mov dword [cs:fptr], 0x00000440
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF8008300
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0610
    call 0x0000:0x00C0
    call 0x0000:0x0440
    mov dword [fs:dword 0x100447], 0x7D8AD8BE
    call 0x0000:0x0340
    call 0xF800:0x8300
    mov dword [fs:dword 0x100607], 0x763AF0BE
    call 0xF800:0x8300
    call 0xFFFF:0x0790
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000092
    out 0xE4, eax
    mov edx, 0x4B880639
    call 0xF090:0xF740
    call 0x0000:0x0040
    call 0xF800:0x8040
    mov word [0x4], 0x64A9
    call 0x0000:0x0680
    call 0x0000:0x0040
    mov al, 2
    out 0x92, al
    mov byte [es:0x695], 0x5C
    call 0xFFFF:0x0003
    mov dword [cs:fptr], 0xF090F700
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000093
    out 0xE4, eax
    mov edx, 0x5CB6EB12
    mov si, 4
LP147:
    mov dword [cs:fptr], 0x00000380
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF0610
    call far [cs:fptr]
    call 0xFFFF:0x0550
    mov al, 2
    out 0x92, al
    call 0xF800:0x82C0
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0500
    mov al, 2
    out 0x92, al
    call 0xFF00:0x12C0
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0590
    mov dword [cs:fptr], 0xF8008300
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00940
    call far [cs:fptr]
    call 0x0000:0x0380
    call 0x0000:0x0240
    mov al, 0
    out 0x92, al
    dec si
    jnz LP147
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000094
    out 0xE4, eax
    mov edx, 0x524E09DE
    nop
    nop
    nop
    nop
    nop
    nop
    call 0x0000:0x0500
    call 0x0000:0x0340
    call 0xFFFF:0x0690
    mov al, 2
    out 0x92, al
    mov dword [es:0x355], 0x5ED4BB58
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0350
    mov al, 2
    out 0x92, al
    call 0x0000:0x0680
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0690
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000095
    out 0xE4, eax
    mov edx, 0x3F87B92
    mov si, 5
LP149:
    call 0xFFFF:0x04D0
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x03D0
    mov al, 2
    out 0x92, al
    call 0x0000:0x0680
    call 0xF090:0xFBC0
    mov dword [cs:fptr], 0xF80084C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000080
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xF800:0x84C0
    mov al, 0
    out 0x92, al
    call 0xF800:0x8340
    call 0xFF00:0x1340
    mov al, 2
    out 0x92, al
    dec si
    jnz LP149
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000096
    out 0xE4, eax
    mov edx, 0x7768CD7F
    mov al, 0
    out 0x92, al
    call 0x0000:0x0400
    mov dword [fs:dword 0x100386], 0x53B03670
    call 0x0000:0x05C0
    call 0xF800:0x8400
    xor dword [es:0x355], 0x5B428F
    call 0xF090:0xF900
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0390
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000097
    out 0xE4, eax
    mov edx, 0xC547725A
    mov dword [cs:fptr], 0xFF001340
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0005
    mov al, 0
    out 0x92, al
    call 0x0000:0x00C0
    mov byte [fs:dword 0x64A], 0xB3
    call 0xFFFF:0x0005
    call 0xFFFF:0x0004
    call 0xFFFF:0x0650
    mov dword [es:0x196], 0x41255BC1
    call 0x0000:0x0580
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0650
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xF800:0x8080
    call 0xFFFF:0x0001
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF8008340
    call far [cs:fptr]
    call 0x0000:0x0640
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000098
    out 0xE4, eax
    mov edx, 0xF17121BB
    mov si, 3
LP152:
    call 0xFFC0:0x0500
    call 0xFF00:0x1040
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00440
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP152
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA000099
    out 0xE4, eax
    mov edx, 0x45AB0C64
    mov si, 5
LP153:
    call 0xF800:0x8400
    call 0xFFFF:0x00D0
    call 0xFFFF:0x0410
    call 0x0000:0x0400
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1100
    call 0xFFFF:0x0001
    call 0xF090:0xFCC0
    mov dword [cs:fptr], 0xF090FB00
    call far [cs:fptr]
    mov dword [cs:fptr], 0x000005C0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0110
    call 0xFFC0:0x0800
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0410
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP153
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00009A
    out 0xE4, eax
    mov edx, 0xF0EB1A5A
    mov si, 4
LP154:
    mov dword [cs:fptr], 0xF8008740
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF0490
    call far [cs:fptr]
    call 0xFFC0:0x0A00
    mov dword [cs:fptr], 0x00000480
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0x0000:0x0600
    call 0xF090:0xFD00
    mov al, 2
    out 0x92, al
    dec si
    jnz LP154
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00009B
    out 0xE4, eax
    mov edx, 0x26DD8EE1
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0150
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0450
    mov dword [cs:fptr], 0xFFC00980
    call far [cs:fptr]
    call 0xFFFF:0x04D0
    mov dword [cs:fptr], 0x000005C0
    call far [cs:fptr]
    mov byte [0x488], 0xDB
    mov dword [cs:fptr], 0xFF0015C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0003
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0005
    call 0xF800:0x8440
    call 0xFFC0:0x0400
    mov dword [0x5C7], 0x5E5D46EE
    nop
    nop
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00009C
    out 0xE4, eax
    mov edx, 0xF936219C
    mov si, 3
LP156:
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0610
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF8008300
    call far [cs:fptr]
    call 0xFFFF:0x04D0
    mov dword [cs:fptr], 0xFFC005C0
    call far [cs:fptr]
    call 0xF800:0x81C0
    mov dword [cs:fptr], 0xF80084C0
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF0110
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF01D0
    call far [cs:fptr]
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xF090:0xFBC0
    call 0xFF00:0x1600
    mov al, 0
    out 0x92, al
    call 0x0000:0x0300
    mov al, 2
    out 0x92, al
    dec si
    jnz LP156
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00009D
    out 0xE4, eax
    mov edx, 0xAE0FF0E0
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0090
    mov al, 2
    out 0x92, al
    call 0xFF00:0x17C0
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0002
    mov al, 2
    out 0x92, al
    mov dword [es:0x693], 0x4A68BC3D
    call 0xFFFF:0x0090
    call 0x0000:0x0480
    call 0xFF00:0x1680
    mov byte [es:0x656], 0x25
    call 0x0000:0x0080
    mov al, 0
    out 0x92, al
    call 0xFF00:0x1080
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00009E
    out 0xE4, eax
    mov edx, 0xC4876E69
    mov dword [cs:fptr], 0xFF001080
    call far [cs:fptr]
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0xF090:0xFB40
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0500
    call 0xFFFF:0x0005
    call 0xFF00:0x1540
    mov byte [0x44A], 0x75
    mov dword [cs:fptr], 0xF8008100
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov word [fs:dword 0x104], 0xFCE9
    call 0xFF00:0x1080
    mov dword [0x104], 0x5521065B
    call 0xFFFF:0x0000
    call 0xF090:0xF780
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA00009F
    out 0xE4, eax
    mov edx, 0xC35A9538
    mov al, 0
    out 0x92, al
    call 0xF090:0xFA80
    mov dword [cs:fptr], 0xF090FA40
    call far [cs:fptr]
    call 0xF800:0x84C0
    mov dword [cs:fptr], 0xF80080C0
    call far [cs:fptr]
    mov word [fs:dword 0x4C6], 0x3285
    mov dword [cs:fptr], 0xFF0014C0
    call far [cs:fptr]
    call 0x0000:0x0340
    mov dword [es:0x718], 0x5D5D794C
    call 0xF800:0x8340
    call 0xF800:0x8040
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000A0
    out 0xE4, eax
    mov edx, 0xD9CD4E6
    call 0xFF00:0x1140
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0610
    call 0xFFFF:0x0004
    mov dword [cs:fptr], 0x00000340
    call far [cs:fptr]
    call 0xF090:0xFC00
    call 0xFFFF:0x0002
    call 0xF090:0xFC00
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0150
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000A1
    out 0xE4, eax
    mov edx, 0x808D182B
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0000
    mov dword [cs:fptr], 0xFFFF0010
    call far [cs:fptr]
    call 0xFFC0:0x0480
    call 0xFFFF:0x0005
    mov al, 2
    out 0x92, al
    call 0x0000:0x0500
    mov byte [0x506], 0x5B
    mov dword [cs:fptr], 0xFFFF0250
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0010
    call 0xF090:0xF740
    call 0xF800:0x8000
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFF001640
    call far [cs:fptr]
    call 0xFFC0:0x0900
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFF001240
    call far [cs:fptr]
    call 0xFFC0:0x08C0
    call 0xF800:0x8240
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000A2
    out 0xE4, eax
    mov edx, 0x5BF174B4
    mov al, 2
    out 0x92, al
    call 0xF800:0x8600
    mov dword [cs:fptr], 0xF090FB00
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF8008600
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0x0000:0x0680
    mov dword [cs:fptr], 0xFFC004C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000A3
    out 0xE4, eax
    mov edx, 0x38719272
    mov si, 4
LP163:
    mov dword [cs:fptr], 0xFFC00780
    call far [cs:fptr]
    nop
    call 0xFFFF:0x0650
    mov al, 2
    out 0x92, al
    call 0xF800:0x8740
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0AC0
    mov dword [cs:fptr], 0xF8008240
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xF800:0x86C0
    mov al, 0
    out 0x92, al
    dec si
    jnz LP163
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000A4
    out 0xE4, eax
    mov edx, 0xB6F535FC
    mov al, 2
    out 0x92, al
    call 0xF090:0xF900
    mov byte [es:0x754], 0x65
    call 0xF800:0x8180
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xF090:0xF880
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1440
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0004
    mov al, 2
    out 0x92, al
    call 0xF090:0xF780
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000A5
    out 0xE4, eax
    mov edx, 0x4E917617
    mov al, 2
    out 0x92, al
    nop
    nop
    xor dword [0x44], 0xC8A34
    call 0xFFFF:0x0001
    call 0xF090:0xF700
    mov byte [es:0x2D9], 0xBA
    call 0xF800:0x8040
    call 0xFFC0:0x0B00
    mov word [es:0x516], 0x3E13
    call 0xFF00:0x1540
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF8008040
    call far [cs:fptr]
    nop
    nop
    mov byte [fs:dword 0x2C7], 0x6B
    call 0xFFFF:0x02D0
    call 0xFFFF:0x0550
    mov al, 2
    out 0x92, al
    mov dword [0x506], 0x409C39EC
    call 0xFFFF:0x0050
    mov al, 0
    out 0x92, al
    xor dword [es:0x758], 0x49F40
    mov dword [cs:fptr], 0xF090F900
    call far [cs:fptr]
    mov dword [0x708], 0x53A9F101
    mov dword [cs:fptr], 0xF8008500
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000A6
    out 0xE4, eax
    mov edx, 0x6719BACE
    mov si, 3
LP166:
    mov dword [cs:fptr], 0xF090FB00
    call far [cs:fptr]
    mov dword [cs:fptr], 0x00000340
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF8008500
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF090FEC0
    call far [cs:fptr]
    call 0x0000:0x0400
    call 0x0000:0x0340
    mov al, 0
    out 0x92, al
    call 0xF800:0x8580
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFF001580
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP166
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000A7
    out 0xE4, eax
    mov edx, 0x4DA6A94C
    mov si, 3
LP167:
    call 0xFFFF:0x0003
    call 0xFFFF:0x0350
    call 0xF090:0xF7C0
    call 0xFFC0:0x0740
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF090F7C0
    call far [cs:fptr]
    call 0xFFFF:0x0005
    call 0x0000:0x0680
    mov dword [cs:fptr], 0xF090FE00
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP167
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000A8
    out 0xE4, eax
    mov edx, 0x5C1BB6B9
    mov si, 2
LP168:
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0001
    mov al, 0
    out 0x92, al
    call 0x0000:0x0200
    call 0xFF00:0x1040
    call 0xFFFF:0x03D0
    mov dword [cs:fptr], 0x00000000
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFFF0510
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP168
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000A9
    out 0xE4, eax
    mov edx, 0xCC287582
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF8008440
    call far [cs:fptr]
    xor dword [fs:dword 0x100447], 0x6DE02
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF090FDC0
    call far [cs:fptr]
    call 0x0000:0x06C0
    call 0x0000:0x03C0
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0940
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000AA
    out 0xE4, eax
    mov edx, 0x5BCF2331
    mov si, 4
LP170:
    mov al, 0
    out 0x92, al
    call 0xF090:0xF9C0
    call 0xFFFF:0x0002
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0003
    mov al, 0
    out 0x92, al
    call 0x0000:0x0700
    call 0xFF00:0x14C0
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    mov dword [cs:fptr], 0xFFC005C0
    call far [cs:fptr]
    mov dword [cs:fptr], 0x00000680
    call far [cs:fptr]
    call 0xFFFF:0x0004
    mov dword [cs:fptr], 0xFF0014C0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP170
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000AB
    out 0xE4, eax
    mov edx, 0x8F733B46
    call 0xF800:0x8180
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0250
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00B00
    call far [cs:fptr]
    call 0xF090:0xFB40
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0002
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    call 0xFF00:0x15C0
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0004
    xor dword [fs:dword 0x87], 0x24F8CE
    mov dword [cs:fptr], 0xF8008440
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000AC
    out 0xE4, eax
    mov edx, 0xCEE90F94
    mov al, 0
    out 0x92, al
    call 0xF090:0xF8C0
    mov al, 2
    out 0x92, al
    xor dword [0x146], 0xC16C03
    call 0x0000:0x0700
    call 0xFFFF:0x0004
    xor dword [es:0x417], 0xCFD0EB
    call 0xFFFF:0x0050
    xor dword [fs:dword 0x100308], 0x1FA79A
    call 0xFFFF:0x0210
    call 0xF800:0x8380
    mov dword [cs:fptr], 0xFFFF0210
    call far [cs:fptr]
    call 0xFFFF:0x0410
    mov dword [0x3C8], 0x5E46046E
    call 0x0000:0x0200
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000AD
    out 0xE4, eax
    mov edx, 0xBDAB8A5B
    mov si, 5
LP173:
    mov al, 0
    out 0x92, al
    call 0x0000:0x0580
    mov dword [cs:fptr], 0xFF001040
    call far [cs:fptr]
    call 0xFFFF:0x0050
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF8008040
    call far [cs:fptr]
    nop
    nop
    nop
    nop
    nop
    nop
    mov dword [cs:fptr], 0xFFFF0590
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0980
    call 0xFFFF:0x0001
    call 0xF800:0x87C0
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x04D0
    mov al, 2
    out 0x92, al
    dec si
    jnz LP173
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000AE
    out 0xE4, eax
    mov edx, 0xC0501349
    mov dword [cs:fptr], 0xFFC00580
    call far [cs:fptr]
    mov dword [es:0x754], 0x5AA3B09B
    nop
    nop
    call 0xFFFF:0x0390
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0002
    mov al, 2
    out 0x92, al
    mov dword [es:0x4D3], 0x6DE46904
    call 0x0000:0x04C0
    mov dword [cs:fptr], 0xFFFF0390
    call far [cs:fptr]
    call 0xFFFF:0x04D0
    mov al, 0
    out 0x92, al
    mov word [es:0x458], 0x97F9
    call 0x0000:0x0080
    call 0xFFC0:0x05C0
    mov word [fs:dword 0x749], 0xFBC6
    call 0xFFFF:0x0000
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    call 0x0000:0x0400
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000AF
    out 0xE4, eax
    mov edx, 0xD76C15C4
    call 0xFF00:0x14C0
    call 0xFF00:0x1780
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0x0000:0x0780
    call 0xFFFF:0x0004
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x100387], 0x4D6313B2
    call 0xFFFF:0x0004
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFF0011C0
    call far [cs:fptr]
    call 0xFFC0:0x0600
    call 0xF090:0xF700
    mov dword [cs:fptr], 0xFF001780
    call far [cs:fptr]
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xF090:0xF8C0
    mov byte [fs:dword 0x100004], 0xD3
    call 0xF800:0x8200
    call 0xF800:0x8000
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000B0
    out 0xE4, eax
    mov edx, 0xBE4C2414
    mov si, 3
LP176:
    mov al, 0
    out 0x92, al
    call 0xF090:0xFCC0
    mov dword [cs:fptr], 0xF090FCC0
    call far [cs:fptr]
    call 0xFFFF:0x0005
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0410
    call 0xF090:0xF900
    call 0xF090:0xF900
    mov dword [cs:fptr], 0xFFC00800
    call far [cs:fptr]
    nop
    nop
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000180
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0840
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0580
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0800
    mov al, 2
    out 0x92, al
    dec si
    jnz LP176
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000B1
    out 0xE4, eax
    mov edx, 0x313EFC92
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF80086C0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    xor dword [fs:dword 0x100283], 0x5CA4D8
    nop
    nop
    nop
    nop
    nop
    call 0xFFFF:0x06D0
    mov al, 0
    out 0x92, al
    call 0xF800:0x86C0
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xFF00:0x1600
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000B2
    out 0xE4, eax
    mov edx, 0xC7777743
    mov si, 2
LP178:
    call 0x0000:0x0540
    mov al, 0
    out 0x92, al
    call 0xF090:0xFC80
    nop
    nop
    nop
    nop
    nop
    nop
    call 0x0000:0x0540
    call 0xFF00:0x1400
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0940
    mov al, 2
    out 0x92, al
    dec si
    jnz LP178
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000B3
    out 0xE4, eax
    mov edx, 0xCC26B942
    mov si, 2
LP179:
    mov dword [cs:fptr], 0x000006C0
    call far [cs:fptr]
    call 0xFFFF:0x0190
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0310
    mov dword [cs:fptr], 0xFF0017C0
    call far [cs:fptr]
    call 0xFFFF:0x0610
    call 0xFFFF:0x0005
    mov al, 2
    out 0x92, al
    call 0xF800:0x8700
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0580
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00BC0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x07D0
    mov al, 2
    out 0x92, al
    call 0xF800:0x8180
    mov dword [cs:fptr], 0xF8008180
    call far [cs:fptr]
    call 0x0000:0x0740
    call 0x0000:0x0740
    mov al, 2
    out 0x92, al
    dec si
    jnz LP179
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000B4
    out 0xE4, eax
    mov edx, 0x60DCA8F0
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x07D0
    mov al, 2
    out 0x92, al
    xor dword [es:0x3D7], 0xE406EC
    mov dword [cs:fptr], 0xFF001680
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov byte [fs:dword 0x187], 0x15
    mov dword [cs:fptr], 0x000005C0
    call far [cs:fptr]
    call 0xF090:0xFCC0
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF80085C0
    call far [cs:fptr]
    call 0x0000:0x03C0
    call 0xFFC0:0x07C0
    mov dword [cs:fptr], 0xFFC00BC0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000B5
    out 0xE4, eax
    mov edx, 0xDDEA763F
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0580
    mov dword [cs:fptr], 0xF090F780
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0000
    call 0xFFFF:0x0000
    call 0x0000:0x0040
    call 0x0000:0x0400
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000B6
    out 0xE4, eax
    mov edx, 0xFC25A69C
    mov si, 3
LP182:
    mov dword [cs:fptr], 0xFFC00480
    call far [cs:fptr]
    nop
    nop
    nop
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0x0000:0x0340
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0090
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    call 0x0000:0x0000
    call 0x0000:0x0180
    call 0x0000:0x0140
    call 0xFF00:0x1080
    call 0x0000:0x01C0
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF07D0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xF090:0xF880
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0190
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP182
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000B7
    out 0xE4, eax
    mov edx, 0x989AA602
    call 0x0000:0x0080
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1280
    call 0xF090:0xF980
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0540
    mov al, 2
    out 0x92, al
    call 0x0000:0x0480
    nop
    nop
    nop
    mov dword [0x284], 0x683A4F9C
    call 0xF800:0x8640
    call 0xFFC0:0x0480
    mov al, 0
    out 0x92, al
    call 0xF090:0xF980
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x485], 0x76B0E166
    call 0x0000:0x0680
    call 0xF090:0xF740
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000B8
    out 0xE4, eax
    mov edx, 0xE8414263
    mov si, 3
LP184:
    call 0xF800:0x8080
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0250
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000080
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFC00440
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xF8008240
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    dec si
    jnz LP184
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000B9
    out 0xE4, eax
    mov edx, 0x4C3A53B2
    call 0xFFC0:0x04C0
    call 0xFFC0:0x0780
    mov dword [es:0x13], 0x5FBA2037
    mov dword [cs:fptr], 0xFF001000
    call far [cs:fptr]
    mov dword [fs:dword 0x100204], 0x72107D6B
    call 0xFF00:0x1000
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000BA
    out 0xE4, eax
    mov edx, 0xA52DF805
    mov al, 2
    out 0x92, al
    call 0x0000:0x0400
    mov dword [cs:fptr], 0xFFFF0490
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov byte [es:0x296], 0x89
    call 0xFFC0:0x0800
    mov al, 2
    out 0x92, al
    call 0x0000:0x0680
    mov dword [cs:fptr], 0x00000140
    call far [cs:fptr]
    call 0x0000:0x0680
    call 0xFFFF:0x0005
    mov al, 0
    out 0x92, al
    call 0xF800:0x8400
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x01D0
    mov al, 0
    out 0x92, al
    call 0x0000:0x0400
    mov al, 2
    out 0x92, al
    mov dword [0x1C5], 0x4E02929B
    mov dword [cs:fptr], 0x00000480
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0x00000400
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFF0010C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000BB
    out 0xE4, eax
    mov edx, 0x6652C9B1
    call 0xFFC0:0x0540
    call 0xFFFF:0x0750
    call 0xFF00:0x1280
    call 0xFFFF:0x0002
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0x00000780
    call far [cs:fptr]
    mov dword [cs:fptr], 0xFFC00540
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFF001140
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0710
    call far [cs:fptr]
    nop
    call 0xF090:0xFD40
    mov al, 2
    out 0x92, al
    call 0x0000:0x0240
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0710
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000BC
    out 0xE4, eax
    mov edx, 0xDF32256A
    mov si, 4
LP188:
    mov dword [cs:fptr], 0xFFFF07D0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    call 0xF090:0xFCC0
    nop
    nop
    nop
    nop
    nop
    call 0xFFFF:0x0190
    call 0xFFFF:0x0450
    mov al, 0
    out 0x92, al
    dec si
    jnz LP188
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000BD
    out 0xE4, eax
    mov edx, 0x447DA70C
    mov dword [cs:fptr], 0x00000600
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0001
    call 0xFF00:0x15C0
    nop
    call 0xF800:0x81C0
    mov dword [es:0x5D4], 0x507D00F5
    call 0xFFFF:0x0001
    mov dword [cs:fptr], 0x000005C0
    call far [cs:fptr]
    mov byte [fs:dword 0x1C6], 0xE2
    call 0x0000:0x0240
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000BE
    out 0xE4, eax
    mov edx, 0x1B895EC9
    mov si, 5
LP190:
    call 0x0000:0x0500
    mov al, 2
    out 0x92, al
    call 0xFF00:0x1600
    nop
    nop
    nop
    call 0xFFFF:0x0510
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    nop
    mov dword [cs:fptr], 0x000003C0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP190
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000BF
    out 0xE4, eax
    mov edx, 0x60C4F667
    mov si, 2
LP191:
    mov dword [cs:fptr], 0xFF001640
    call far [cs:fptr]
    mov dword [cs:fptr], 0x00000680
    call far [cs:fptr]
    call 0x0000:0x0000
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0150
    mov dword [cs:fptr], 0xF090F840
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP191
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000C0
    out 0xE4, eax
    mov edx, 0x397D8D53
    mov si, 5
LP192:
    call 0xF090:0xFE40
    nop
    nop
    nop
    nop
    nop
    nop
    mov dword [cs:fptr], 0xFF0011C0
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF090FDC0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    dec si
    jnz LP192
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000C1
    out 0xE4, eax
    mov edx, 0x46E31C1A
    mov dword [cs:fptr], 0xFFC00940
    call far [cs:fptr]
    call 0xFFFF:0x0790
    call 0xFFFF:0x0790
    mov dword [fs:dword 0x146], 0x58AE67E5
    call 0xF800:0x8780
    mov byte [fs:dword 0x100485], 0x19
    call 0xFF00:0x1140
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xF090F840
    call far [cs:fptr]
    call 0xFFFF:0x0004
    mov al, 2
    out 0x92, al
    call 0xF090:0xFB80
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000C2
    out 0xE4, eax
    mov edx, 0x4248E26D
    mov si, 3
LP194:
    call 0xF800:0x8040
    call 0x0000:0x0180
    mov al, 2
    out 0x92, al
    call 0xF800:0x8540
    mov al, 0
    out 0x92, al
    call 0x0000:0x03C0
    call 0x0000:0x0080
    call 0xF800:0x8400
    mov al, 0
    out 0x92, al
    dec si
    jnz LP194
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000C3
    out 0xE4, eax
    mov edx, 0xD3423625
    call 0xFFFF:0x02D0
    mov al, 2
    out 0x92, al
    call 0xF800:0x85C0
    mov al, 0
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF01D0
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0002
    call 0xFF00:0x12C0
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0001
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000C4
    out 0xE4, eax
    mov edx, 0x8D986755
    mov dword [cs:fptr], 0xFFC00A80
    call far [cs:fptr]
    mov dword [cs:fptr], 0xF090FD80
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0510
    xor dword [0x648], 0xF07B05
    nop
    mov al, 2
    out 0x92, al
    mov dword [cs:fptr], 0xFFFF0410
    call far [cs:fptr]
    mov dword [0x685], 0x59D94BBF
    mov dword [cs:fptr], 0xFF001000
    call far [cs:fptr]
    call 0xFFFF:0x0010
    mov dword [cs:fptr], 0xFFFF0650
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    mov dword [fs:dword 0x100648], 0x4D788EA8
    call 0xFF00:0x1000
    call 0x0000:0x0580
    mov al, 2
    out 0x92, al
    call 0xFFC0:0x0400
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000C5
    out 0xE4, eax
    mov edx, 0x6E4C79A4
    mov dword [cs:fptr], 0xFFC00540
    call far [cs:fptr]
    call 0x0000:0x03C0
    call 0xFF00:0x1040
    mov al, 2
    out 0x92, al
    call 0x0000:0x0240
    nop
    mov al, 0
    out 0x92, al
    mov word [0x3CA], 0x00BD
    call 0x0000:0x0140
    mov al, 2
    out 0x92, al
    call 0xF800:0x8240
    call 0xFFFF:0x0001
    mov al, 0
    out 0x92, al
    mov dword [0x44], 0x44991FBE
    call 0xFF00:0x1240
    mov al, 2
    out 0x92, al
    mov byte [0x346], 0xA4
    mov dword [cs:fptr], 0xFFFF03D0
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xFFC0:0x0440
    call 0xFFC0:0x09C0
    mov al, 2
    out 0x92, al
    call 0x0000:0x0140
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000C6
    out 0xE4, eax
    mov edx, 0xA50EB77A
    mov al, 0
    out 0x92, al
    call 0xFF00:0x15C0
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    mov word [es:0x13], 0x4526
    call 0xFFFF:0x02D0
    mov al, 0
    out 0x92, al
    mov word [es:0x2D7], 0x9E16
    call 0xF800:0x87C0
    call 0x0000:0x02C0
    mov dword [0x305], 0x4771A3B7
    call 0xFFFF:0x0001
    nop
    nop
    nop
    nop
    nop
    nop
    call 0xFFC0:0x0BC0
    mov al, 2
    out 0x92, al
    call 0xFF00:0x15C0
    mov al, 0
    out 0x92, al
    call 0x0000:0x07C0
    mov al, 2
    out 0x92, al
    call 0xFF00:0x17C0
    mov al, 0
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    mov eax, 0xCA0000C7
    out 0xE4, eax
    mov edx, 0x4275FCE5
    mov si, 2
LP199:
    mov dword [cs:fptr], 0xF090FA00
    call far [cs:fptr]
    call 0xF090:0xF980
    call 0xFF00:0x1300
    call 0xF090:0xFC80
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0190
    call 0xFFFF:0x0002
    call 0xFFC0:0x0700
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x0004
    mov dword [cs:fptr], 0xFFFF0190
    call far [cs:fptr]
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x0310
    mov dword [cs:fptr], 0xFF001440
    call far [cs:fptr]
    mov al, 0
    out 0x92, al
    call 0xF090:0xFB40
    mov al, 0
    out 0x92, al
    dec si
    jnz LP199
    mov eax, edx
    out 0xE4, eax

    mov al, 2
    out 0x92, al
    mov al, 1
    out 0xE0, al
    hlt

    mov al, 1
    out STATUS_PORT, al
    hlt
