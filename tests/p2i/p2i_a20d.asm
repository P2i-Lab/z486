; p2i_a20d: real mode, random memory instructions around 0, FFFFFh and 100000h while the A20 gate changes. The words demanded are a real Intel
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
; sa_r1: random accesses around the A20 gate; made by pm47/sw/A/mk_sa.py real 11 330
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
    mov eax, 0xCA000000
    out 0xE4, eax
    mov eax, 0x73CF256D
    call ini
    mov ebx, 0x3B9
    mov esi, 0x30
    mov edi, 0x79
    mov ebp, 0x2F
    mov edx, 0x18187993
    mov ecx, 0x7253EDC6
    mov eax, 0x4DABB481
    mov al, 0
    out 0x92, al
    mov si, 0xC
    mov di, 0x4
    es movsw
    mov [es:di+0xC], ecx
    add eax, [es:di+0x8]
    xor edx, eax
    rol edx, 2
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    mov al, 2
    out 0x92, al
    call Lc1
    jmp short Lc1_
Lc1:
    ret
Lc1_:
    push ecx
    push ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ah, [fs:esi+ebp*1+0xFFFD2]
    add edx, eax
    rol edx, 1
    mov ax, 0xFF00
    out 0x92, ax
    or eax, eax
    setz byte [es:0x6]
    mov al, 2
    out 0x92, al
    mov [es:edi+ebp*2+0xFFFFFFA1], ecx
    mov eax, [fs:dword 0xFFFF9]
    sub edx, eax
    rol edx, 11
    call sum
    mov eax, 0xCA000001
    out 0xE4, eax
    mov eax, 0xF0BE600D
    call ini
    mov ebx, 0x63
    mov esi, 0xA0
    mov edi, 0x1A
    mov ebp, 0x41
    mov edx, 0x3D0840FB
    mov ecx, 0xBD65693B
    mov eax, 0xB45F51C3
    mov al, 0
    out 0x92, al
    push es
    les ax, [bx+0xFFA1]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 4
    add edx, eax
    rol edx, 12
    mov al, 2
    out 0x92, al
    mov ax, [gs:bx+si+0xFEF5]
    neg dword [di+0xFFE7]
    mov al, 2
    out 0x92, al
    fild qword [es:bp+si+0xFF3D]
    fstp qword [fs:ebx+ebx*4+0xFFE19]
    fild qword [fs:ebx+ebx*8+0xFFC7A]
    mov al, 0
    out 0x92, al
    fstp tword [es:bp+di+0xFFC4]
    mov al, 2
    out 0x92, al
    fnstcw word [es:di+0xFFF5]
    mov ax, 0xFF00
    out 0x92, ax
    mov [es:bx+0xFFB1], ax
    call sum
    mov eax, 0xCA000002
    out 0xE4, eax
    mov eax, 0xF33335B6
    call ini
    mov ebx, 0x15A
    mov esi, 0x78
    mov edi, 0x36
    mov ebp, 0x30F
    mov edx, 0xA0301309
    mov ecx, 0x851D1A33
    mov eax, 0x7E6E9DBE
    mov al, 0
    out 0x92, al
    and cl, [es:0x2]
    sub edx, ecx
    rol edx, 1
    add dword [es:di+0xFFDB], eax
    mov al, 2
    out 0x92, al
    mov ecx, [es:si+0xFF8A]
    sub edx, ecx
    rol edx, 15
    mov ax, 0xFF00
    out 0x92, ax
    rol word [fs:edi+esi*1+0xFFF4E], 1
    mov al, 254
    out 0x92, al
    mov [0x3B], eax
    mov al, 0
    out 0x92, al
    mov dword [bx+0xFEB3], 0x2C42EEAC
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2E
    enter 4, 0
    mov eax, [bp+0]
    leave
    push dword [es:di+0xFFDC]
    push dword [si+0xFFAA]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000003
    out 0xE4, eax
    mov eax, 0x693CC50D
    call ini
    mov ebx, 0x1
    mov esi, 0x7
    mov edi, 0xB
    mov ebp, 0x66
    mov edx, 0x8B435EF0
    mov ecx, 0xCD12D457
    mov eax, 0xFD496CA3
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    lock sub dword [es:ebp+0xFFFFFFB9], ecx
    mov al, 0
    out 0x92, al
    mov [es:bp+si+0xFFB2], ecx
    mov ax, 0xFF02
    out 0x92, ax
    mov si, 0x1D
    mov di, 0x20
    mov cx, 35
    rep es movsb
    add edx, esi
    rol edx, 3
    sub edx, edi
    rol edx, 2
    mov al, 2
    out 0x92, al
    fild word [es:edi+0xFFFFFFD3]
    fistp qword [es:ebp+esi*1+0xFFFFFF60]
    mov al, 249
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push ecx
    call Lc2
    jmp short Lc2_
Lc2:
    nop
    ret
Lc2_:
    mov al, 2
    out 0x92, al
    pop ecx
    sub edx, ecx
    rol edx, 6
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov dword [es:bp+si+0xFF7A], 0x8119101E
    xchg [es:bp+di+0xFF5E], ecx
    add edx, ecx
    rol edx, 7
    mov al, 2
    out 0x92, al
    mov cl, [0x6]
    add edx, ecx
    rol edx, 9
    call sum
    mov eax, 0xCA000004
    out 0xE4, eax
    mov eax, 0x13AB6410
    call ini
    mov ebx, 0x7F
    mov esi, 0x1E
    mov edi, 0x2E
    mov ebp, 0x1B
    mov edx, 0xBD21A956
    mov ecx, 0x3CAE11A6
    mov eax, 0x41B2BB99
    mov al, 0
    out 0x92, al
    cmp ch, [es:bx+0xFF92]
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 9
    mov ecx, [0x1A]
    sub edx, ecx
    rol edx, 5
    mov [es:si+0x4], ecx
    add byte [ds:bp+0x17], cl
    call sum
    mov eax, 0xCA000005
    out 0xE4, eax
    mov eax, 0x0BA18F33
    call ini
    mov ebx, 0x77
    mov esi, 0x3E
    mov edi, 0x1D
    mov ebp, 0x6A
    mov edx, 0x74A8039F
    mov ecx, 0x1E32F289
    mov eax, 0x3422DC67
    mov cx, [fs:dword 0x10000A]
    add edx, ecx
    rol edx, 5
    mov dword [es:0x13], 0x9C1C6A5E
    jmp short $+2
    mov al, 0
    out 0x92, al
    mov [bx+0xFFC3], ecx
    mov al, 0
    out 0x92, al
    nop
    call sum
    mov eax, 0xCA000006
    out 0xE4, eax
    mov eax, 0xE9B2EBF7
    call ini
    mov ebx, 0x3C
    mov esi, 0x5F
    mov edi, 0x5A
    mov ebp, 0x57
    mov edx, 0x7E91601B
    mov ecx, 0xBEACF87B
    mov eax, 0x22240B7C
    mov ecx, 0x4
    btr [es:di+0xFFB6], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 9
    mov ecx, [es:bp+0xFFAF]
    xor edx, ecx
    rol edx, 14
    mov byte [fs:dword 0xFFFFD], 0x4D
    call sum
    mov eax, 0xCA000007
    out 0xE4, eax
    mov eax, 0x7EA8AC6B
    call ini
    mov ebx, 0x29F
    mov esi, 0x24
    mov edi, 0x53
    mov ebp, 0x1E
    mov edx, 0x528BC4F9
    mov ecx, 0xB59309C7
    mov eax, 0x70E41C13
    mov al, 249
    out 0x92, al
    mov ecx, 0xF
    bt [es:bx+di+0xFD1C], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 7
    mov [es:ebp+0xFFFFFFFA], ecx
    mov [es:bp+0xFFEC], eax
    mov [es:bx+si+0xFD42], eax
    mov al, 2
    out 0x92, al
    fild qword [es:0x29]
    fstp dword [fs:ebp+0xFFFD6]
    cmpxchg [es:bp+di+0xFFAA], cl
    add edx, eax
    rol edx, 4
    mov di, 0x1
    mov cx, 11
    mov eax, [ds:bp+di+0xFFFA]
    rep stosw
    or byte [gs:bp+si+0xFFBC], ah
    call sum
    mov eax, 0xCA000008
    out 0xE4, eax
    mov eax, 0xDFC1CCAD
    call ini
    mov ebx, 0x5F
    mov esi, 0x3F
    mov edi, 0x142
    mov ebp, 0x52
    mov edx, 0x250D9D0A
    mov ecx, 0x42699143
    mov eax, 0xE8799892
    mov al, 0
    out 0x92, al
    push es
    les ax, [es:bx+si+0xFF6D]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 6
    xor edx, eax
    rol edx, 10
    cmp dword [es:bp+si+0xFF74], 0x9876038
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 14
    or eax, eax
    sets byte [es:bx+0xFFA5]
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8007
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 2
    out 0x92, al
    push word [es:bp+si+0xFF87]
    push ecx
    pop dword [es:ebx+esi*2+0xFFFFFF3B]
    mov al, 0
    out 0x92, al
    push ax
    call Lc3
    jmp short Lc3_
Lc3:
    mov eax, ecx
    ret
Lc3_:
    pop ax
    add edx, eax
    rol edx, 14
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    push dword [bx+si+0xFF89]
    pop dword [es:0x19]
    mov ecx, [es:si+0xFFE1]
    sub edx, ecx
    rol edx, 15
    mov al, 0
    out 0x92, al
    mov dword [bx+0xFFCE], 0xA08AA16D
    call sum
    mov eax, 0xCA000009
    out 0xE4, eax
    mov eax, 0xA8D13F0A
    call ini
    mov ebx, 0x15
    mov esi, 0x7A
    mov edi, 0x55
    mov ebp, 0x5C
    mov edx, 0x442392DF
    mov ecx, 0x76895A5F
    mov eax, 0xE20B315A
    mov al, 249
    out 0x92, al
    mov al, 2
    out 0x92, al
    cmp dword [bx+si+0xFF7B], 0x74505D46
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 14
    neg byte [es:si+0xFFA0]
    mov al, 0
    out 0x92, al
    xchg [gs:bp+0xFF96], ch
    xor edx, ecx
    rol edx, 7
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8012
    call Lc4
    jmp short Lc4_
Lc4:
    ret
Lc4_:
    call Lc5
    jmp short Lc5_
Lc5:
    mov eax, ecx
    ret
Lc5_:
    call Lc6
    jmp short Lc6_
Lc6:
    mov eax, ecx
    ret
Lc6_:
    push word [fs:ebp+0xFFFB3]
    pushad
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00000A
    out 0xE4, eax
    mov eax, 0xF0B3AEC7
    call ini
    mov ebx, 0x11
    mov esi, 0x2F3
    mov edi, 0x35F
    mov ebp, 0x2A
    mov edx, 0x38C68670
    mov ecx, 0xA6460C06
    mov eax, 0xBF22AABF
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    jmp short $+2
    mov [es:bp+0xFFE7], cx
    mov al, 0
    out 0x92, al
    mov [fs:dword 0x100004], ch
    call sum
    mov eax, 0xCA00000B
    out 0xE4, eax
    mov eax, 0xE0F471C5
    call ini
    mov ebx, 0x4B
    mov esi, 0x78
    mov edi, 0x5A
    mov ebp, 0x20
    mov edx, 0x2C00B050
    mov ecx, 0xA2A82435
    mov eax, 0xE1352B64
    mov al, 0
    out 0x92, al
    mov [es:bp+di+0xFF99], ah
    mov al, 2
    out 0x92, al
    and byte [es:di+0xFFB9], cl
    mov [ds:ebx+ebx*8+0xFFFFFD68], ax
    movzx ecx, byte [es:0x12]
    add edx, ecx
    rol edx, 4
    mov al, 0
    out 0x92, al
    mov ch, [es:edi+ebp*1+0xFFFFFF9E]
    sub edx, ecx
    rol edx, 14
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    enter 4, 0
    mov eax, [bp+0]
    leave
    push dword [fs:dword 0xFFFFE]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    mov ecx, 0x3F
    btc [fs:dword 0xFFFF1], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 14
    call sum
    mov eax, 0xCA00000C
    out 0xE4, eax
    mov eax, 0xCC6BC3D9
    call ini
    mov ebx, 0x1D
    mov esi, 0x1E7
    mov edi, 0xD
    mov ebp, 0xA
    mov edx, 0xB215EAB1
    mov ecx, 0x5079925D
    mov eax, 0xD1D48D61
    mov al, 0
    out 0x92, al
    push word [es:ebp+ebp*8+0xFFFFFFC6]
    pop word [es:bx+0xFFF3]
    mov al, 2
    out 0x92, al
    add ax, [es:si+0xFE4A]
    add edx, eax
    rol edx, 7
    push dword [0x2]
    pop eax
    xor edx, eax
    rol edx, 8
    mov al, 2
    out 0x92, al
    mov si, 0x19
    mov cx, 26
    rep lodsb
    add edx, eax
    rol edx, 13
    mov al, 0
    out 0x92, al
    fild qword [bx+di+0x1]
    fistp qword [es:di+0x4]
    call sum
    mov eax, 0xCA00000D
    out 0xE4, eax
    mov eax, 0x831AF572
    call ini
    mov ebx, 0x37
    mov esi, 0x5C
    mov edi, 0x5C
    mov ebp, 0x3D
    mov edx, 0xB934455F
    mov ecx, 0xD6DE581B
    mov eax, 0xE835CC8D
    mov al, 249
    out 0x92, al
    sub dword [es:esi+edi*8+0xFFFFFCC7], ecx
    nop
    nop
    nop
    lock sub word [0x35], cx
    mov al, 2
    out 0x92, al
    movzx ecx, byte [es:di+0xFFF1]
    sub edx, ecx
    rol edx, 2
    lock add word [fs:dword 0x100010], 0x31
    mov al, 0
    out 0x92, al
    xor word [es:bp+0xFFCD], 0x3D
    call sum
    mov eax, 0xCA00000E
    out 0xE4, eax
    mov eax, 0xB38D37F2
    call ini
    mov ebx, 0x277
    mov esi, 0x2F
    mov edi, 0xF6
    mov ebp, 0x10
    mov edx, 0xE9945E49
    mov ecx, 0x67844060
    mov eax, 0x45A1FC13
    mov al, 0
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    imul ecx, [gs:0xFFFB]
    xor edx, ecx
    rol edx, 15
    mov si, 0x4
    mov di, 0x1A
    es movsd
    sub byte [es:esi+edi*2+0xFFFFFFEE], ah
    xadd [es:0x1F], cl
    add edx, ecx
    rol edx, 6
    or eax, eax
    sets byte [fs:edi+edi*4+0xFFF7E]
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    push es
    les ax, [ds:ebp+0xFFFFFFF4]
    mov cx, es
    pop es
    movzx ecx, cx
    sub edx, ecx
    rol edx, 8
    add edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA00000F
    out 0xE4, eax
    mov eax, 0x9F1FC94C
    call ini
    mov ebx, 0x3DB
    mov esi, 0x40
    mov edi, 0x64
    mov ebp, 0x40
    mov edx, 0x5E229623
    mov ecx, 0xB739D06F
    mov eax, 0xAECE88C0
    mov al, 0
    out 0x92, al
    xor ecx, [0x29]
    sub edx, ecx
    rol edx, 11
    mov al, 254
    out 0x92, al
    push word [fs:esi+ebx*1+0xFFBE6]
    pop word [es:bx+0xFC3E]
    mov ecx, [fs:edi+ebp*2+0xFFFFFF26]
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x32
    mov al, 0
    out 0x92, al
    push ecx
    push eax
    cmp eax, ecx
    pushfw
    pushaw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000010
    out 0xE4, eax
    mov eax, 0x26D0387E
    call ini
    mov ebx, 0x4F
    mov esi, 0x1
    mov edi, 0x7B
    mov ebp, 0x33
    mov edx, 0xFDDC2ADB
    mov ecx, 0xDE042167
    mov eax, 0x689790D8
    mov al, 0
    out 0x92, al
    mov cx, [es:bp+si+0xFFDC]
    add edx, ecx
    rol edx, 3
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x21
    push eax
    mov al, 2
    out 0x92, al
    pop dword [fs:dword 0xFFFFF]
    push ecx
    pop dword [fs:dword 0xFFFF0]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    mov [es:edi+0xFFFFFFA1], cx
    mov al, 2
    out 0x92, al
    fild dword [es:edi+ebx*1+0xFFFFFF3C]
    mov al, 0
    out 0x92, al
    fstp qword [ds:bp+si+0xFFD9]
    mov eax, [fs:dword 0x1B]
    add edx, eax
    rol edx, 14
    mov al, 254
    out 0x92, al
    or eax, eax
    setnz byte [es:0x18]
    mov ecx, 0xBD
    btc [fs:dword 0xFFFF7], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA000011
    out 0xE4, eax
    mov eax, 0x3AE303F8
    call ini
    mov ebx, 0xA
    mov esi, 0x8
    mov edi, 0x73
    mov ebp, 0xB
    mov edx, 0x9835D8FA
    mov ecx, 0xDFA57CA
    mov eax, 0xEE7DFBC6
    mov al, 0
    out 0x92, al
    fld qword [fs:dword 0x100023]
    fstp tword [ds:esi+0xFFFFFFFF]
    push es
    les eax, [di+0xFF91]
    mov cx, es
    pop es
    movzx ecx, cx
    sub edx, ecx
    rol edx, 13
    xor edx, eax
    rol edx, 8
    mov al, 2
    out 0x92, al
    mov [gs:bx+di+0xFF79], eax
    wbinvd
    mov ax, 0xFF00
    out 0x92, ax
    test [es:bx+di+0xFF99], ah
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 9
    call sum
    mov eax, 0xCA000012
    out 0xE4, eax
    mov eax, 0xAB1C2E2E
    call ini
    mov ebx, 0x306
    mov esi, 0x56
    mov edi, 0x47
    mov ebp, 0x35
    mov edx, 0xB1E1F9D2
    mov ecx, 0x35A7426A
    mov eax, 0x2E409D87
    mov ecx, 0xFFFFFFEB
    btr [es:ebx+0xFFFFFD01], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 12
    mov [gs:0xFFF4], ecx
    mov al, 249
    out 0x92, al
    add dword [gs:0xFFF7], ecx
    mov si, 0x0
    mov di, 0x11
    mov cx, 5
    repe es cmpsb
    setz al
    sub edx, eax
    rol edx, 15
    xor edx, ecx
    rol edx, 7
    xor edx, esi
    rol edx, 5
    xor edx, edi
    rol edx, 2
    call sum
    mov eax, 0xCA000013
    out 0xE4, eax
    mov eax, 0xD20D654B
    call ini
    mov ebx, 0xD5
    mov esi, 0x19
    mov edi, 0x35
    mov ebp, 0x5D
    mov edx, 0x422ACD6
    mov ecx, 0x5FDE3F09
    mov eax, 0x7BF840C
    mov eax, [fs:ebp+0xFFFB1]
    add edx, eax
    rol edx, 1
    inc dword [es:bp+si+0xFFC3]
    std
    mov si, 0x27
    mov di, 0x19
    mov cx, 10
    rep es movsb
    xor edx, esi
    rol edx, 14
    add edx, edi
    rol edx, 2
    cld
    jmp short $+2
    mov ax, [di+0x15]
    add edx, eax
    rol edx, 4
    mov ecx, 0x15
    bt [fs:dword 0x25], cx
    sbb eax, eax
    add edx, eax
    rol edx, 13
    mov ax, [fs:esi+ebx*8+0xFFFFF95C]
    sub edx, eax
    rol edx, 10
    mov al, 254
    out 0x92, al
    jmp short $+2
    call sum
    mov eax, 0xCA000014
    out 0xE4, eax
    mov eax, 0xD900E5D3
    call ini
    mov ebx, 0x31E
    mov esi, 0x14
    mov edi, 0x1C
    mov ebp, 0x6B
    mov edx, 0x542B6037
    mov ecx, 0xE5492D6C
    mov eax, 0x7D2EAD5B
    mov al, 249
    out 0x92, al
    wbinvd
    xor ecx, [es:ebp+ebp*4+0xFFFFFDFA]
    xor edx, ecx
    rol edx, 2
    mov al, 2
    out 0x92, al
    push es
    les eax, [es:bx+0xFCFB]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 6
    xor edx, eax
    rol edx, 4
    push gs
    lgs eax, [es:edi+0xB]
    mov cx, gs
    pop gs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 10
    sub edx, eax
    rol edx, 6
    mov [fs:dword 0x100003], ecx
    mov al, 2
    out 0x92, al
    inc dword [fs:edi+edi*2+0xFFFAE]
    mov [es:di+0x3], eax
    call sum
    mov eax, 0xCA000015
    out 0xE4, eax
    mov eax, 0x9DF36FCA
    call ini
    mov ebx, 0x1B1
    mov esi, 0x1
    mov edi, 0x3D5
    mov ebp, 0x13
    mov edx, 0x2C27BBC5
    mov ecx, 0xC8098BB1
    mov eax, 0x155DBD75
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8007
    push cx
    pop ax
    xor edx, eax
    rol edx, 5
    push ax
    push cx
    mov al, 2
    out 0x92, al
    call Lc7
    jmp short Lc7_
Lc7:
    mov eax, ecx
    ret
Lc7_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8020
    push dword 0x33BE6F22
    cmp eax, ecx
    pushfd
    pop ecx
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 0
    out 0x92, al
    pop eax
    sub edx, eax
    rol edx, 8
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    mov [es:bx+0xFE7F], ah
    push es
    les eax, [es:bx+di+0xFA81]
    mov cx, es
    pop es
    movzx ecx, cx
    sub edx, ecx
    rol edx, 14
    add edx, eax
    rol edx, 1
    lock not word [es:esi+esi*4+0x10]
    mov al, 0
    out 0x92, al
    shl dword [es:0x12], 2
    call sum
    mov eax, 0xCA000016
    out 0xE4, eax
    mov eax, 0xAAF2F4F6
    call ini
    mov ebx, 0x40
    mov esi, 0x43
    mov edi, 0x45
    mov ebp, 0x47
    mov edx, 0xF184A922
    mov ecx, 0x825B4EC9
    mov eax, 0x26F4E796
    wbinvd
    wbinvd
    mov al, 0
    out 0x92, al
    mov di, 0x17
    mov cx, 1
    rep stosd
    sub edx, esi
    rol edx, 2
    sub edx, edi
    rol edx, 15
    cmp ax, [ds:bp+di+0xFFA4]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 12
    call sum
    mov eax, 0xCA000017
    out 0xE4, eax
    mov eax, 0x5AAF1343
    call ini
    mov ebx, 0x32
    mov esi, 0xD0
    mov edi, 0x7C
    mov ebp, 0x7C
    mov edx, 0x7902EA3
    mov ecx, 0x8EBD1A99
    mov eax, 0xF09FEEE3
    mov al, 0
    out 0x92, al
    or eax, eax
    sets byte [di+0xFF97]
    mov ecx, [es:bx+di+0xFF54]
    add edx, ecx
    rol edx, 12
    std
    mov si, 0x16
    mov di, 0x16
    es movsd
    add edx, esi
    rol edx, 10
    xor edx, edi
    rol edx, 9
    cld
    push gs
    lgs eax, [es:0xF]
    mov cx, gs
    pop gs
    movzx ecx, cx
    add edx, ecx
    rol edx, 5
    xor edx, eax
    rol edx, 8
    mov al, 2
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x3C
    push word [es:si+0x3]
    mov al, 0
    out 0x92, al
    push dword [es:0x1A]
    call Lc8
    jmp short Lc8_
Lc8:
    nop
    ret
Lc8_:
    call Lc9
    jmp short Lc9_
Lc9:
    nop
    ret
Lc9_:
    push cx
    call Lc10
    jmp short Lc10_
Lc10:
    ret
Lc10_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    mov [es:bx+si+0xFFC4], ax
    mov [di+0x18], eax
    call sum
    mov eax, 0xCA000018
    out 0xE4, eax
    mov eax, 0xF05A631F
    call ini
    mov ebx, 0x17A
    mov esi, 0x64
    mov edi, 0x52
    mov ebp, 0x1F
    mov edx, 0x461D479E
    mov ecx, 0x86E33C51
    mov eax, 0x85A01C24
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    or eax, eax
    sets byte [gs:bp+di+0xFF85]
    push dword [es:bp+0xFFEA]
    pop ecx
    add edx, ecx
    rol edx, 1
    mov al, 2
    out 0x92, al
    or al, [es:ebx+ebx*4+0xFFFFF8BD]
    xor edx, eax
    rol edx, 14
    xor dword [fs:dword 0x100004], 0x20
    push word [es:bp+si+0xFF87]
    pop cx
    add edx, ecx
    rol edx, 12
    mov [fs:dword 0xFFFF0], ecx
    mov si, 0x1C
    mov di, 0x2F
    mov cx, 16
    repne cmpsw
    setz al
    add edx, eax
    rol edx, 15
    sub edx, ecx
    rol edx, 9
    add edx, esi
    rol edx, 7
    xor edx, edi
    rol edx, 9
    call sum
    mov eax, 0xCA000019
    out 0xE4, eax
    mov eax, 0x0EE4CCEA
    call ini
    mov ebx, 0x3EB
    mov esi, 0x136
    mov edi, 0x57
    mov ebp, 0x1B8
    mov edx, 0xB089E417
    mov ecx, 0xD58AD1B1
    mov eax, 0x72334F14
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x21
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0xFF00
    out 0x92, ax
    cmp eax, ecx
    pushfd
    pop ecx
    push ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    cmp eax, [es:bp+0xFE58]
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 8
    mov [fs:dword 0xFFFF7], cx
    mov al, 2
    out 0x92, al
    cmp cx, [fs:edi+0xFFF9C]
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 2
    nop
    nop
    nop
    mov [0x17], cx
    mov al, 0
    out 0x92, al
    mov si, 0x20
    mov di, 0x2E
    mov cx, 7
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsd
    mov al, 2
    out 0x92, al
    std
    mov si, 0x6
    mov di, 0x2D
    es movsd
    cld
    call sum
    mov eax, 0xCA00001A
    out 0xE4, eax
    mov eax, 0x0E5BC3A6
    call ini
    mov ebx, 0x0
    mov esi, 0x70
    mov edi, 0x367
    mov ebp, 0x3E
    mov edx, 0x672C71E5
    mov ecx, 0xD09D19A0
    mov eax, 0xA64F6EE5
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 2
    out 0x92, al
    mov ecx, [gs:si+0xFF81]
    push dword [0x28]
    pop ecx
    sub edx, ecx
    rol edx, 7
    mov [gs:0xFFF5], cx
    mov al, 0
    out 0x92, al
    or ecx, [fs:ebp+0xFFFFFFE9]
    add edx, ecx
    rol edx, 12
    mov al, 2
    out 0x92, al
    mov si, 0x1A
    mov cx, 3
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep es lodsw
    sub edx, eax
    rol edx, 7
    xor edx, esi
    rol edx, 5
    add edx, edi
    rol edx, 12
    add ecx, [es:bp+0xFFCF]
    xor edx, ecx
    rol edx, 5
    call sum
    mov eax, 0xCA00001B
    out 0xE4, eax
    mov eax, 0xB48919DA
    call ini
    mov ebx, 0x68
    mov esi, 0x6
    mov edi, 0x53
    mov ebp, 0x2C
    mov edx, 0x4641C162
    mov ecx, 0xC1C13AB5
    mov eax, 0x9130E130
    mov al, 249
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    std
    mov si, 0x40
    mov di, 0x4D
    mov cx, 14
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep es movsw
    cld
    mov al, 2
    out 0x92, al
    fild qword [fs:dword 0xFFFF1]
    fistp qword [es:ebx+0xFFFFFFA7]
    mov eax, [es:bx+di+0xFF68]
    xor edx, eax
    rol edx, 13
    mov [es:di+0xFFE0], eax
    mov si, 0x1D
    mov di, 0x1A
    mov cx, 6
    rep es movsd
    xor edx, esi
    rol edx, 12
    sub edx, edi
    rol edx, 1
    call sum
    mov eax, 0xCA00001C
    out 0xE4, eax
    mov eax, 0xD9A11722
    call ini
    mov ebx, 0x10
    mov esi, 0x32
    mov edi, 0xB
    mov ebp, 0x7D
    mov edx, 0x99A062EA
    mov ecx, 0x88857D84
    mov eax, 0xDCBEC7FB
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [es:0x14], al
    add byte [es:0x12], ah
    mov al, 0
    out 0x92, al
    push ds
    lds ax, [es:bp+0xFF9F]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 9
    xor edx, eax
    rol edx, 8
    mov di, 0x12
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    stosd
    sub edx, esi
    rol edx, 11
    xor edx, edi
    rol edx, 12
    mov ecx, 0x36
    bt [es:0xE], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 9
    nop
    nop
    call sum
    mov eax, 0xCA00001D
    out 0xE4, eax
    mov eax, 0x844DA162
    call ini
    mov ebx, 0x13
    mov esi, 0x1C
    mov edi, 0x25
    mov ebp, 0xE2
    mov edx, 0x7299D089
    mov ecx, 0x8FF9F267
    mov eax, 0xFD58EBF9
    jmp short $+2
    or ah, [fs:ebx+esi*1+0xFFFD0]
    add edx, eax
    rol edx, 13
    mov al, 249
    out 0x92, al
    sub ax, [es:si+0xFFF2]
    add edx, eax
    rol edx, 11
    mov al, 2
    out 0x92, al
    mov [bx+0x1C], cx
    mov si, 0x18
    mov di, 0xB
    mov cx, 6
    rep es movsw
    lock add dword [fs:dword 0xFFFF3], 0x3
    call sum
    mov eax, 0xCA00001E
    out 0xE4, eax
    mov eax, 0xFB9DAB97
    call ini
    mov ebx, 0x54
    mov esi, 0x2E
    mov edi, 0x2
    mov ebp, 0x3D
    mov edx, 0x72CD165C
    mov ecx, 0x308DA7E2
    mov eax, 0x7C074E03
    mov cx, [fs:edi+0x10000B]
    add edx, ecx
    rol edx, 3
    mov ax, 0xFF00
    out 0x92, ax
    mov [es:bx+si+0xFF83], eax
    mov al, 0
    out 0x92, al
    mov ecx, [gs:ebx+ebp*4+0xFEAC]
    sub edx, ecx
    rol edx, 1
    call sum
    mov eax, 0xCA00001F
    out 0xE4, eax
    mov eax, 0x3180EF71
    call ini
    mov ebx, 0x13
    mov esi, 0x64
    mov edi, 0x49
    mov ebp, 0x10E
    mov edx, 0x2912D7E5
    mov ecx, 0x622838A7
    mov eax, 0xCCCF047F
    mov eax, [es:si+0xFFAE]
    xor edx, eax
    rol edx, 13
    mov al, 0
    out 0x92, al
    shrd [fs:dword 0x9], ecx, 2
    mov al, 2
    out 0x92, al
    mov di, 0x25
    mov cx, 6
    mov eax, [es:ebx+0x2]
    rep stosd
    or ah, [gs:bp+di+0xFEB3]
    xor edx, eax
    rol edx, 9
    mov [es:bx+si+0xFFB6], eax
    call sum
    mov eax, 0xCA000020
    out 0xE4, eax
    mov eax, 0xAF72E8C0
    call ini
    mov ebx, 0x69
    mov esi, 0x18E
    mov edi, 0x5B
    mov ebp, 0x77
    mov edx, 0x5E8415A4
    mov ecx, 0x192E10F7
    mov eax, 0xEEEFF228
    mov al, 0
    out 0x92, al
    nop
    nop
    mov eax, [es:bx+di+0xFF5A]
    sub edx, eax
    rol edx, 12
    cmpxchg [es:0x17], cl
    xor edx, eax
    rol edx, 11
    mov [es:bx+0xFFA7], ah
    lock and byte [fs:ebp+0xFFFFFFAE], 0x6D
    call sum
    mov eax, 0xCA000021
    out 0xE4, eax
    mov eax, 0x14A936D8
    call ini
    mov ebx, 0x5E
    mov esi, 0xA2
    mov edi, 0x134
    mov ebp, 0x6C
    mov edx, 0x191D6FF4
    mov ecx, 0x9A2151B9
    mov eax, 0x3AF1AD69
    mov [es:bp+si+0xFEFF], ax
    mov al, 0
    out 0x92, al
    sub ax, [es:0xB]
    add edx, eax
    rol edx, 7
    mov eax, [es:bx+di+0xFE83]
    xor edx, eax
    rol edx, 15
    mov si, 0x32
    mov cx, 11
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep lodsb
    sub edx, eax
    rol edx, 9
    mov word [es:bp+di+0xFE74], 0xDE62
    fild word [es:0xE]
    fstp tword [es:esi+0xFFFFFFCF]
    call sum
    mov eax, 0xCA000022
    out 0xE4, eax
    mov eax, 0x9B03E740
    call ini
    mov ebx, 0x17
    mov esi, 0x375
    mov edi, 0x5F
    mov ebp, 0x2ED
    mov edx, 0x1F919FCF
    mov ecx, 0xA5B3955E
    mov eax, 0x4012E931
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x22
    mov al, 2
    out 0x92, al
    push cx
    pop word [ds:bp+0xFD34]
    cmp eax, ecx
    pushfd
    pop ecx
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    push word [es:bp+0xFD2D]
    pop word [es:bp+0xFD13]
    mov ax, [es:bx+0xFFF0]
    add edx, eax
    rol edx, 7
    or eax, eax
    sets byte [es:bx+si+0xFC88]
    xchg [es:bp+0xFD1C], ecx
    add edx, ecx
    rol edx, 10
    call sum
    mov eax, 0xCA000023
    out 0xE4, eax
    mov eax, 0x92F84470
    call ini
    mov ebx, 0x54
    mov esi, 0x55
    mov edi, 0x2
    mov ebp, 0x60
    mov edx, 0x17D4C3BF
    mov ecx, 0xE7A3A986
    mov eax, 0xE24B3D97
    mov al, 0
    out 0x92, al
    std
    mov si, 0xFFEF
    mov di, 0x30
    mov cx, 6
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repne gs cmpsd
    setz al
    sub edx, eax
    rol edx, 4
    sub edx, ecx
    rol edx, 2
    xor edx, esi
    rol edx, 3
    xor edx, edi
    rol edx, 4
    cld
    test [gs:bp+0xFF98], al
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 12
    jmp short $+2
    mov al, 0
    out 0x92, al
    sub eax, [es:ebx+ebp*2+0xFFFFFF07]
    add edx, eax
    rol edx, 10
    std
    mov di, 0xF
    mov cx, 6
    mov eax, [es:di+0x4]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosw
    xor edx, esi
    rol edx, 15
    add edx, edi
    rol edx, 15
    cld
    mov al, 0
    out 0x92, al
    mov ax, [di+0x12]
    sub edx, eax
    rol edx, 11
    mov ax, 0xFF02
    out 0x92, ax
    push gs
    lgs ax, [fs:dword 0x100002]
    mov cx, gs
    pop gs
    movzx ecx, cx
    add edx, ecx
    rol edx, 10
    xor edx, eax
    rol edx, 2
    and dword [fs:dword 0x10000F], 0x33
    call sum
    mov eax, 0xCA000024
    out 0xE4, eax
    mov eax, 0x5E7EB2B8
    call ini
    mov ebx, 0xB
    mov esi, 0x7D
    mov edi, 0xBD
    mov ebp, 0xD
    mov edx, 0x1EF79E4
    mov ecx, 0x4BECA610
    mov eax, 0xC2214E8D
    mov al, 0
    out 0x92, al
    mov si, 0x1F
    mov di, 0x6
    mov cx, 2
    rep es movsb
    xor edx, esi
    rol edx, 13
    sub edx, edi
    rol edx, 15
    and eax, [gs:ebx+0xFFE8]
    add edx, eax
    rol edx, 15
    add ecx, [es:0x13]
    sub edx, ecx
    rol edx, 7
    call sum
    mov eax, 0xCA000025
    out 0xE4, eax
    mov eax, 0xE0FE8295
    call ini
    mov ebx, 0x46
    mov esi, 0x346
    mov edi, 0x7C
    mov ebp, 0x13
    mov edx, 0x894070C
    mov ecx, 0x712E5B65
    mov eax, 0x7AC2199F
    mov al, 0
    out 0x92, al
    mov ecx, 0xFFFFFFE3
    bts [es:0x18], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 8
    cmp eax, [es:ebp+0xFFFFFFEE]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 4
    mov ax, 0xFF00
    out 0x92, ax
    or eax, eax
    setz byte [es:bp+di+0xFFBD]
    mov ax, [es:bp+di+0xFF7E]
    add edx, eax
    rol edx, 15
    fld dword [fs:dword 0x100010]
    fstp dword [di+0xFF90]
    mov al, 2
    out 0x92, al
    lock xor dword [es:ebp+0xFFFFFFFA], eax
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    pushaw
    push eax
    pop ecx
    sub edx, ecx
    rol edx, 8
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    mov al, 0
    out 0x92, al
    push dword 0x5D045452
    cmp eax, ecx
    pushfd
    pop eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000026
    out 0xE4, eax
    mov eax, 0xC5B4EEA9
    call ini
    mov ebx, 0x35
    mov esi, 0x65
    mov edi, 0x29B
    mov ebp, 0x7C
    mov edx, 0xFE095FDD
    mov ecx, 0x91E2A4BD
    mov eax, 0x6517007D
    mov al, 0
    out 0x92, al
    fild word [es:bp+si+0xFF3A]
    fistp qword [fs:edi+edi*4+0xFF2FC]
    mov al, 2
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x23
    push word [es:bx+di+0xFD62]
    mov al, 249
    out 0x92, al
    pop cx
    add edx, ecx
    rol edx, 8
    mov al, 2
    out 0x92, al
    pushaw
    call Lc11
    jmp short Lc11_
Lc11:
    nop
    ret
Lc11_:
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    push eax
    push word [es:bp+di+0xFD01]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ecx, 0x27
    btr [es:di+0xFD65], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 13
    call sum
    mov eax, 0xCA000027
    out 0xE4, eax
    mov eax, 0xD74D704F
    call ini
    mov ebx, 0x69
    mov esi, 0x46
    mov edi, 0x258
    mov ebp, 0x65
    mov edx, 0x5DE89A0F
    mov ecx, 0x347117DB
    mov eax, 0x30B7DB8F
    fild dword [es:bp+di+0xFD61]
    fiadd dword [0x12]
    mov al, 0
    out 0x92, al
    fstp qword [es:bp+si+0xFF69]
    or byte [es:ebp+0xFFFFFFA3], 0x45
    mov al, 254
    out 0x92, al
    mov cx, [es:bx+si+0xFF53]
    call sum
    mov eax, 0xCA000028
    out 0xE4, eax
    mov eax, 0x3D26112B
    call ini
    mov ebx, 0x39
    mov esi, 0x4C
    mov edi, 0x71
    mov ebp, 0x43
    mov edx, 0x70B2256E
    mov ecx, 0xD28FA7DC
    mov eax, 0x1FF08BED
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    fild qword [es:di+0xFF9B]
    mov al, 0
    out 0x92, al
    fistp qword [ds:ebp+0xFFFFFFDE]
    mov word [es:bx+si+0xFF97], 0x7888
    mov al, 2
    out 0x92, al
    push dword [es:si+0xFFB4]
    pop ecx
    add edx, ecx
    rol edx, 7
    imul ecx, [fs:esi+esi*1+0xFFFFFF73]
    xor edx, ecx
    rol edx, 13
    mov ecx, 0x69
    bts [es:0x1B], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 2
    call sum
    mov eax, 0xCA000029
    out 0xE4, eax
    mov eax, 0xFCE0DD9F
    call ini
    mov ebx, 0x25
    mov esi, 0x10
    mov edi, 0x14
    mov ebp, 0x3D6
    mov edx, 0xD15F01A2
    mov ecx, 0x355D63A7
    mov eax, 0xBD484642
    mov al, 0
    out 0x92, al
    add ch, [es:ebx+0xFFFFFFF5]
    add edx, ecx
    rol edx, 3
    mov ax, 0xFF00
    out 0x92, ax
    jmp short $+2
    mov si, 0xFFF8
    mov di, 0x16
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    gs movsd
    xor edx, esi
    rol edx, 7
    sub edx, edi
    rol edx, 4
    mov byte [gs:ebx+edi*2+0xFF9C], 0x2F
    fild qword [es:si+0x10]
    fistp qword [0x25]
    mov [es:0x2], eax
    mov ax, 0xFF00
    out 0x92, ax
    mov ecx, 0x8B
    bts [es:di+0xFFE6], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA00002A
    out 0xE4, eax
    mov eax, 0x9AA0DCA2
    call ini
    mov ebx, 0x3F
    mov esi, 0x323
    mov edi, 0x1CC
    mov ebp, 0x3E
    mov edx, 0x5DEF1012
    mov ecx, 0x1E0B2548
    mov eax, 0x6F219727
    mov ax, 0xFF00
    out 0x92, ax
    mov di, 0x1C
    mov cx, 3
    mov eax, [fs:dword 0x10000D]
    rep stosd
    add edx, esi
    rol edx, 11
    xor edx, edi
    rol edx, 14
    mov al, 0
    out 0x92, al
    fild qword [es:0x2E]
    fstp dword [fs:edi+0xFFFCE]
    mov [es:0x1B], ax
    push dword [es:0x18]
    pop eax
    xor edx, eax
    rol edx, 12
    mov si, 0x26
    mov di, 0x1E
    mov cx, 9
    rep es movsd
    call sum
    mov eax, 0xCA00002B
    out 0xE4, eax
    mov eax, 0x61F857EB
    call ini
    mov ebx, 0x381
    mov esi, 0x6C
    mov edi, 0x6F
    mov ebp, 0x26
    mov edx, 0xBE2A0856
    mov ecx, 0x31B8053A
    mov eax, 0x17A479EF
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    xor ax, [ds:ebx+ebp*8+0xFFFFFB55]
    sub edx, eax
    rol edx, 11
    mov [es:di+0xFF93], ecx
    lock and dword [es:bx+0xFC8B], eax
    mov al, 0
    out 0x92, al
    sub eax, [ds:bp+si+0xFF7E]
    sub edx, eax
    rol edx, 11
    mov ax, 0xFF00
    out 0x92, ax
    mov cl, [fs:dword 0xFFFF1]
    sub edx, ecx
    rol edx, 14
    mov di, 0x13
    mov cx, 35
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repne scasb
    setz al
    add edx, eax
    rol edx, 13
    xor edx, ecx
    rol edx, 5
    sub edx, edi
    rol edx, 14
    mov al, 0
    out 0x92, al
    xchg [es:bp+0xFFF5], cl
    xor edx, ecx
    rol edx, 13
    call sum
    mov eax, 0xCA00002C
    out 0xE4, eax
    mov eax, 0x4C450199
    call ini
    mov ebx, 0x7A
    mov esi, 0x5A
    mov edi, 0x1E
    mov ebp, 0x20
    mov edx, 0xBFEFC09E
    mov ecx, 0x65990E1
    mov eax, 0x22F54791
    mov ecx, [es:bx+0xFF90]
    add edx, ecx
    rol edx, 8
    jmp short $+2
    mov cx, [gs:bp+0xFFDC]
    sub edx, ecx
    rol edx, 6
    mov eax, [si+0xFFC7]
    add edx, eax
    rol edx, 9
    or dword [ds:bp+0xFFEB], eax
    call sum
    mov eax, 0xCA00002D
    out 0xE4, eax
    mov eax, 0xC4887660
    call ini
    mov ebx, 0x68
    mov esi, 0x72
    mov edi, 0x48
    mov ebp, 0x44
    mov edx, 0x6AF7264F
    mov ecx, 0x3B891331
    mov eax, 0x8E90BD0C
    mov ax, [es:bx+si+0xFF2E]
    mov al, 0
    out 0x92, al
    mov di, 0x15
    mov eax, [fs:dword 0x100025]
    scasb
    setz al
    add edx, eax
    rol edx, 10
    or ecx, [es:bp+di+0xFFAA]
    add edx, ecx
    rol edx, 4
    push gs
    lgs ax, [si+0xFFB1]
    mov cx, gs
    pop gs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 1
    xor edx, eax
    rol edx, 9
    mov ecx, [gs:bx+di+0xFF79]
    xor edx, ecx
    rol edx, 11
    shl word [es:ebp+esi*4+0xFFFFFE0F], 3
    call sum
    mov eax, 0xCA00002E
    out 0xE4, eax
    mov eax, 0x3E3269E5
    call ini
    mov ebx, 0x66
    mov esi, 0x4A
    mov edi, 0x2D4
    mov ebp, 0x2D
    mov edx, 0x6D8CF776
    mov ecx, 0xEC5AE371
    mov eax, 0xF97CCF77
    mov al, 0
    out 0x92, al
    xor dword [es:0x1D], 0x0
    mov al, 2
    out 0x92, al
    mov eax, [fs:ebp+edi*4+0xFF487]
    add edx, eax
    rol edx, 1
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x25
    push ax
    call Lc12
    jmp short Lc12_
Lc12:
    mov eax, ecx
    ret
Lc12_:
    push word 0xEC03
    mov al, 0
    out 0x92, al
    pop cx
    xor edx, ecx
    rol edx, 13
    pushad
    call Lc13
    jmp short Lc13_
Lc13:
    mov eax, ecx
    ret
Lc13_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [fs:dword 0x100001], ecx
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    call Lc14
    jmp short Lc14_
Lc14:
    ret
Lc14_:
    pushad
    mov al, 2
    out 0x92, al
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x34
    push ecx
    pop ecx
    add edx, ecx
    rol edx, 9
    push dword 0xF82584C9
    pop dword [fs:dword 0x10002F]
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00002F
    out 0xE4, eax
    mov eax, 0x457FE898
    call ini
    mov ebx, 0x133
    mov esi, 0x3A5
    mov edi, 0xB
    mov ebp, 0x3EC
    mov edx, 0x49A6512B
    mov ecx, 0x82CDAEC4
    mov eax, 0xC7465A7
    mov al, 0
    out 0x92, al
    push word [es:bx+0xFF0A]
    pop word [es:si+0xFC94]
    push word [0x14]
    pop cx
    xor edx, ecx
    rol edx, 3
    std
    mov si, 0xFFE6
    mov di, 0x2C
    mov cx, 5
    rep gs movsd
    cld
    lock or dword [fs:ebx+0xFFECB], ecx
    call sum
    mov eax, 0xCA000030
    out 0xE4, eax
    mov eax, 0xBD3C8800
    call ini
    mov ebx, 0x39
    mov esi, 0x224
    mov edi, 0x75
    mov ebp, 0x20F
    mov edx, 0xE89BAB9B
    mov ecx, 0x1FEFF16A
    mov eax, 0x90E8789E
    mov si, 0x15
    mov di, 0xB
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    es cmpsd
    setz al
    xor edx, eax
    rol edx, 15
    mov cx, [es:bp+di+0xFDF0]
    xor edx, ecx
    rol edx, 1
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    pushad
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    push ecx
    push word [es:di+0x1]
    cmp eax, ecx
    pushfw
    pop cx
    pop word [0x32]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    sub ch, [es:0x18]
    add edx, ecx
    rol edx, 4
    mov al, 0
    out 0x92, al
    or eax, [0x18]
    add edx, eax
    rol edx, 11
    mov al, 254
    out 0x92, al
    xor ecx, [fs:dword 0xFFFF5]
    xor edx, ecx
    rol edx, 13
    mov al, 0
    out 0x92, al
    wbinvd
    call sum
    mov eax, 0xCA000031
    out 0xE4, eax
    mov eax, 0x98DADF01
    call ini
    mov ebx, 0x14
    mov esi, 0x66
    mov edi, 0xC
    mov ebp, 0x1D
    mov edx, 0x1EAFEA5C
    mov ecx, 0x1261AAB6
    mov eax, 0x1A6D5EDB
    mov al, 0
    out 0x92, al
    mov si, 0xC
    mov cx, 23
    rep lodsb
    xor edx, eax
    rol edx, 9
    push dword [es:edi+0xFFFFFFF7]
    pop dword [fs:dword 0x10000C]
    mov ecx, [es:bx+0xFFF7]
    add edx, ecx
    rol edx, 10
    mov ax, 0xFF02
    out 0x92, ax
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x23
    pushaw
    pushaw
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000032
    out 0xE4, eax
    mov eax, 0x7FE47AAC
    call ini
    mov ebx, 0x3A3
    mov esi, 0x57
    mov edi, 0x2D0
    mov ebp, 0x20
    mov edx, 0x59F1C097
    mov ecx, 0xCE995143
    mov eax, 0x2C53AF55
    mov al, 0
    out 0x92, al
    push word [gs:bp+0xFFD7]
    pop cx
    sub edx, ecx
    rol edx, 6
    mov [es:bp], ax
    mov al, 2
    out 0x92, al
    fild qword [fs:esi+0xFFFFFFAE]
    fbstp tword [ds:bp+si+0xFFA4]
    movzx eax, word [fs:ebx+ebx*4+0xFEDCF]
    add edx, eax
    rol edx, 10
    mov al, 0
    out 0x92, al
    mov [es:di+0xFD7E], cx
    mov al, 2
    out 0x92, al
    mov di, 0x20
    mov cx, 0
    mov eax, [es:di+0xFFE5]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosw
    call sum
    mov eax, 0xCA000033
    out 0xE4, eax
    mov eax, 0x81F2A6B0
    call ini
    mov ebx, 0x15
    mov esi, 0x131
    mov edi, 0x75
    mov ebp, 0x3D
    mov edx, 0x905C1F19
    mov ecx, 0x4B84CDB9
    mov eax, 0xA8E79598
    mov al, 0
    out 0x92, al
    fld qword [fs:esi+0xFFECA]
    mov al, 0
    out 0x92, al
    fstp dword [es:0x9]
    mov al, 254
    out 0x92, al
    mov eax, [es:0x39]
    add edx, eax
    rol edx, 2
    fild dword [fs:ebx+ebp*8+0xFFDF7]
    fiadd dword [es:bx+si+0xFED3]
    fistp qword [es:bp+0xFFCF]
    call sum
    mov eax, 0xCA000034
    out 0xE4, eax
    mov eax, 0x9DB99F45
    call ini
    mov ebx, 0x3C5
    mov esi, 0x41
    mov edi, 0x393
    mov ebp, 0xAC
    mov edx, 0xB89B6856
    mov ecx, 0x743E52EC
    mov eax, 0x35D5FEBC
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [bx+0xFC66], ax
    mov ax, 0xFF02
    out 0x92, ax
    mov cl, [es:0x15]
    add edx, ecx
    rol edx, 14
    lock and dword [es:bx+si+0xFC0F], 0x5E
    mov al, 0
    out 0x92, al
    fild qword [es:bx+si+0xFC19]
    fstp qword [es:bx+0xFC48]
    mov ax, 0
    mov ss, ax
    mov sp, 0x38
    push eax
    cmp eax, ecx
    pushfw
    pop cx
    pop ecx
    xor edx, ecx
    rol edx, 15
    push dword 0xD34DDB67
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000035
    out 0xE4, eax
    mov eax, 0x8E7FF58E
    call ini
    mov ebx, 0x68
    mov esi, 0x41
    mov edi, 0x14
    mov ebp, 0x218
    mov edx, 0x8B7F9D5E
    mov ecx, 0xFEAE1B3C
    mov eax, 0x2C53D495
    mov al, 0
    out 0x92, al
    mov al, 254
    out 0x92, al
    lock bts dword [es:bx+di+0xFF9B], 13
    sbb eax, eax
    add edx, eax
    rol edx, 1
    mov al, 2
    out 0x92, al
    lock sub dword [fs:edi+0x1E], ecx
    mov dword [es:bx+0xFFA5], 0xB9551F90
    push word [ds:esi+ebx*2+0xFFFFFEF8]
    pop word [es:bx+0xFFA7]
    call sum
    mov eax, 0xCA000036
    out 0xE4, eax
    mov eax, 0xB02B5272
    call ini
    mov ebx, 0x7E
    mov esi, 0x3F
    mov edi, 0xE
    mov ebp, 0x3A7
    mov edx, 0xCB464BA2
    mov ecx, 0xCB3768E2
    mov eax, 0x50B4DD81
    mov [es:di+0x8], eax
    mov si, 0x23
    mov di, 0x1
    mov cx, 6
    repne cmpsd
    setz al
    sub edx, eax
    rol edx, 7
    add edx, ecx
    rol edx, 7
    sub edx, esi
    rol edx, 11
    xor edx, edi
    rol edx, 11
    add ax, [es:bx+0xFF99]
    xor edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA000037
    out 0xE4, eax
    mov eax, 0xE9E7CEF2
    call ini
    mov ebx, 0x176
    mov esi, 0x12D
    mov edi, 0x258
    mov ebp, 0x5D
    mov edx, 0x996D2DD0
    mov ecx, 0xF7F4C9F9
    mov eax, 0xA7D124B9
    mov al, 0
    out 0x92, al
    neg dword [es:0x7]
    mov al, 2
    out 0x92, al
    and eax, [es:ebx+0xFFFFFE96]
    xor edx, eax
    rol edx, 2
    mov al, 0
    out 0x92, al
    nop
    call sum
    mov eax, 0xCA000038
    out 0xE4, eax
    mov eax, 0x01DFE2D9
    call ini
    mov ebx, 0x117
    mov esi, 0x0
    mov edi, 0x1F
    mov ebp, 0x39C
    mov edx, 0xA625B73B
    mov ecx, 0x64DE0D7F
    mov eax, 0xF6DC7D94
    mov byte [es:bp+0xFC9E], 0x92
    mov al, 2
    out 0x92, al
    mov eax, [es:edi+0xFFFFFFE6]
    cmpxchg [es:0x4D], cx
    sub edx, eax
    rol edx, 3
    std
    mov di, 0x18
    stosb
    cld
    mov al, 2
    out 0x92, al
    mov eax, [gs:bx+si+0xFEE3]
    sub edx, eax
    rol edx, 9
    cmp dword [es:ebx+ebp*1+0xFFFFFB5B], 0x8EA3ADF7
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 8
    mov al, 0
    out 0x92, al
    xor eax, [es:di+0x1]
    xor edx, eax
    rol edx, 13
    mov si, 0x16
    mov di, 0x20
    mov cx, 40
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repne es cmpsb
    setz al
    sub edx, eax
    rol edx, 15
    xor edx, ecx
    rol edx, 8
    sub edx, esi
    rol edx, 15
    xor edx, edi
    rol edx, 3
    call sum
    mov eax, 0xCA000039
    out 0xE4, eax
    mov eax, 0xBEB94E3D
    call ini
    mov ebx, 0x2D
    mov esi, 0x1A8
    mov edi, 0x34
    mov ebp, 0x38
    mov edx, 0x41993DD0
    mov ecx, 0x9024168C
    mov eax, 0xF62443EF
    mov [gs:ebp+ebp*8+0xFE00], cx
    and cx, [es:bx+0xFFED]
    add edx, ecx
    rol edx, 8
    mov si, 0x6
    mov cx, 35
    rep lodsb
    sub edx, eax
    rol edx, 9
    mov al, 0
    out 0x92, al
    mov si, 0x1E
    mov di, 0x21
    mov cx, 38
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsb
    mov al, 0
    out 0x92, al
    mov [es:si+0xFFD9], cx
    call sum
    mov eax, 0xCA00003A
    out 0xE4, eax
    mov eax, 0x65BE9F48
    call ini
    mov ebx, 0x16
    mov esi, 0xA
    mov edi, 0x85
    mov ebp, 0x39
    mov edx, 0xB2D234F2
    mov ecx, 0x21517EA3
    mov eax, 0xAD3AF3FF
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    push ds
    lds ax, [fs:dword 0x100008]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 2
    xor edx, eax
    rol edx, 2
    mov al, 0
    out 0x92, al
    std
    mov si, 0x1E
    mov cx, 15
    rep lodsw
    xor edx, eax
    rol edx, 4
    cld
    fild qword [ds:edi+ebp*2+0xFFFFFF20]
    mov al, 2
    out 0x92, al
    fistp qword [es:si+0x9]
    test [fs:dword 0x10000A], eax
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 12
    call sum
    mov eax, 0xCA00003B
    out 0xE4, eax
    mov eax, 0x7BE044C1
    call ini
    mov ebx, 0xE8
    mov esi, 0x3B
    mov edi, 0x5F
    mov ebp, 0x73
    mov edx, 0x7E94973D
    mov ecx, 0x4CF5C942
    mov eax, 0xDE9412C5
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    xchg [es:bx+si+0xFF0E], cx
    sub edx, ecx
    rol edx, 1
    mov al, 249
    out 0x92, al
    xchg [es:esi+0xFFFFFFE0], ecx
    xor edx, ecx
    rol edx, 5
    fild qword [fs:dword 0xFFFF0]
    fstp qword [es:0x8]
    mov cx, [es:edi+0xFFFFFFA5]
    sub edx, ecx
    rol edx, 11
    fld qword [es:di+0xFFB2]
    mov al, 0
    out 0x92, al
    fstp dword [ds:esi+0xFFFFFFC9]
    lock not dword [es:ebx+ebp*1+0xFFFFFEC4]
    mov byte [0x3D], 0xE3
    nop
    nop
    nop
    call sum
    mov eax, 0xCA00003C
    out 0xE4, eax
    mov eax, 0xF1333C56
    call ini
    mov ebx, 0x5D
    mov esi, 0x4
    mov edi, 0x71
    mov ebp, 0x9D
    mov edx, 0x435B9273
    mov ecx, 0x5D7F74D2
    mov eax, 0xACEF2324
    mov al, 0
    out 0x92, al
    mov [0x29], ax
    mov al, 2
    out 0x92, al
    and cx, [es:0x10]
    sub edx, ecx
    rol edx, 6
    movsx eax, word [fs:ebp+ebp*1+0xFFEBB]
    xor edx, eax
    rol edx, 1
    call sum
    mov eax, 0xCA00003D
    out 0xE4, eax
    mov eax, 0x60BFB7B7
    call ini
    mov ebx, 0x172
    mov esi, 0xDB
    mov edi, 0x132
    mov ebp, 0xDC
    mov edx, 0x6714C67B
    mov ecx, 0xE0C218E4
    mov eax, 0xF0434D92
    fld qword [es:bp+di+0xFDFF]
    mov al, 0
    out 0x92, al
    fbstp tword [ds:edi+ebx*2+0xFFFFFC17]
    or ecx, [es:di+0xFED5]
    sub edx, ecx
    rol edx, 13
    mov al, 254
    out 0x92, al
    push word [es:bp+si+0xFE4B]
    pop word [es:bx+di+0xFD63]
    push dword [fs:ebp+0xFFF20]
    pop ecx
    xor edx, ecx
    rol edx, 7
    call sum
    mov eax, 0xCA00003E
    out 0xE4, eax
    mov eax, 0x61AE0D43
    call ini
    mov ebx, 0x9
    mov esi, 0x69
    mov edi, 0x6C
    mov ebp, 0x71
    mov edx, 0xE1D03A9C
    mov ecx, 0xA4554A1C
    mov eax, 0xAEB67B5
    mov al, 0
    out 0x92, al
    mov [es:bx+di+0xFFA1], cx
    btr word [es:si+0xFFB3], 12
    sbb eax, eax
    add edx, eax
    rol edx, 8
    mov al, 2
    out 0x92, al
    fild word [fs:dword 0x100008]
    fstp dword [fs:dword 0x100004]
    mov al, 0
    out 0x92, al
    mov ecx, 0xFFFFFFFB
    btr [es:bp+0xFF9F], cx
    sbb eax, eax
    add edx, eax
    rol edx, 12
    mov eax, [es:bx+di+0xFFA7]
    mov [fs:dword 0x10000E], ecx
    call sum
    mov eax, 0xCA00003F
    out 0xE4, eax
    mov eax, 0x0FCE269B
    call ini
    mov ebx, 0x72
    mov esi, 0x24F
    mov edi, 0xB
    mov ebp, 0x61
    mov edx, 0xDE89444C
    mov ecx, 0x3A3ED92E
    mov eax, 0x67B4EC1F
    mov ax, 0xFF00
    out 0x92, ax
    fld qword [es:bp+si+0xFD78]
    fstp qword [es:bp+0xFFAF]
    mov al, 2
    out 0x92, al
    mov cx, [bx+0xFF98]
    sub edx, ecx
    rol edx, 3
    mov ax, 0
    mov ss, ax
    mov sp, 0x3F
    pushad
    push ecx
    cmp eax, ecx
    pushfd
    pop eax
    pop eax
    sub edx, eax
    rol edx, 10
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov eax, [es:edi+ebp*4+0xFFFFFE8B]
    add edx, eax
    rol edx, 3
    mov [fs:ebx+ebx*8+0xFFBF8], ax
    call sum
    mov eax, 0xCA000040
    out 0xE4, eax
    mov eax, 0xACBD020B
    call ini
    mov ebx, 0x25
    mov esi, 0x60
    mov edi, 0x62
    mov ebp, 0x4C
    mov edx, 0x214AD409
    mov ecx, 0x3B23E90D
    mov eax, 0xFFCCAEA0
    mov al, 0
    out 0x92, al
    mov ah, [es:0x9]
    xor edx, eax
    rol edx, 6
    mov al, 0
    out 0x92, al
    push word [fs:dword 0x100038]
    pop cx
    sub edx, ecx
    rol edx, 4
    sub word [fs:dword 0xFFFFC], cx
    mov al, 2
    out 0x92, al
    mov [es:si+0xFFC8], eax
    mov cx, [es:0x1E]
    xor edx, ecx
    rol edx, 4
    call sum
    mov eax, 0xCA000041
    out 0xE4, eax
    mov eax, 0xFA91D468
    call ini
    mov ebx, 0x7C
    mov esi, 0x8
    mov edi, 0x6C
    mov ebp, 0x27
    mov edx, 0x6552C92
    mov ecx, 0x2D4F5FC0
    mov eax, 0x9DBD37A
    mov al, 0
    out 0x92, al
    mov si, 0xFFFB
    mov di, 0x11
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    gs movsw
    mov ax, [es:bx+si+0xFF94]
    sub edx, eax
    rol edx, 15
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8001
    pushad
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    test [fs:edi+0xFFFEA], ecx
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 8
    mov al, 2
    out 0x92, al
    mov ax, [es:bp+0x1A]
    add edx, eax
    rol edx, 11
    xor cl, [es:si+0x3]
    xor edx, ecx
    rol edx, 11
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push word 0xA901
    mov al, 0
    out 0x92, al
    push ecx
    pop eax
    xor edx, eax
    rol edx, 12
    push dword [bx+0xFFB1]
    push word [es:0xD]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    or eax, [es:0x2]
    sub edx, eax
    rol edx, 2
    call sum
    mov eax, 0xCA000042
    out 0xE4, eax
    mov eax, 0x70230C05
    call ini
    mov ebx, 0x215
    mov esi, 0x4C
    mov edi, 0x70
    mov ebp, 0x79
    mov edx, 0x5A420061
    mov ecx, 0x6DBC6EAA
    mov eax, 0x3AB9E8C0
    or eax, eax
    setnz byte [fs:ebx+edi*8+0xFFA5F]
    mov [es:bx+di+0xFD86], eax
    mov di, 0x14
    mov cx, 2
    mov eax, [bx+0xFE07]
    rep stosd
    xor ecx, [fs:dword 0x4]
    add edx, ecx
    rol edx, 3
    call sum
    mov eax, 0xCA000043
    out 0xE4, eax
    mov eax, 0x109588DD
    call ini
    mov ebx, 0x59
    mov esi, 0x32
    mov edi, 0x128
    mov ebp, 0x76
    mov edx, 0x6AC5060
    mov ecx, 0x8015AD80
    mov eax, 0x16422F37
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8004
    push dword [fs:dword 0x100005]
    mov al, 2
    out 0x92, al
    cmp eax, ecx
    pushfd
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    test [fs:esi+0xFFFCF], eax
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 10
    push dword [es:0x11]
    pop eax
    add edx, eax
    rol edx, 13
    and ecx, [fs:ebx+0xFFFA9]
    xor edx, ecx
    rol edx, 8
    call sum
    mov eax, 0xCA000044
    out 0xE4, eax
    mov eax, 0xC9604C73
    call ini
    mov ebx, 0x5
    mov esi, 0x148
    mov edi, 0x5B
    mov ebp, 0x2E
    mov edx, 0x35E1D974
    mov ecx, 0xE17999FE
    mov eax, 0x352D7EC4
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov cx, [es:si+0xFEC0]
    add edx, ecx
    rol edx, 9
    mov [es:bp+0xFFD6], eax
    mov al, 0
    out 0x92, al
    mov [fs:dword 0x100009], cl
    mov ax, [fs:dword 0x10000E]
    add edx, eax
    rol edx, 11
    mov ax, 0
    mov ss, ax
    mov sp, 0x39
    call Lc15
    jmp short Lc15_
Lc15:
    mov eax, ecx
    ret
Lc15_:
    enter 4, 0
    mov eax, [bp+0]
    leave
    pushaw
    pushaw
    mov al, 2
    out 0x92, al
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ecx, 0xFFFFFF68
    btc [es:ebx+0x1B], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 6
    call sum
    mov eax, 0xCA000045
    out 0xE4, eax
    mov eax, 0xD62A59CB
    call ini
    mov ebx, 0x15
    mov esi, 0x79
    mov edi, 0x5E
    mov ebp, 0x6D
    mov edx, 0x2BF5293C
    mov ecx, 0xE6C09D29
    mov eax, 0xB156E751
    mov al, 0
    out 0x92, al
    sub eax, [fs:ebp+0xFFFBC]
    add edx, eax
    rol edx, 9
    push word [es:0x1C]
    pop word [es:0x14]
    mov al, 2
    out 0x92, al
    mov dword [es:bp+0xFFA5], 0xE3DE667
    mov eax, [ds:ebp+0xFFFFFFBA]
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    std
    mov di, 0x24
    mov cx, 8
    rep stosw
    cld
    call sum
    mov eax, 0xCA000046
    out 0xE4, eax
    mov eax, 0x13BE7AB4
    call ini
    mov ebx, 0x29D
    mov esi, 0x78
    mov edi, 0x32
    mov ebp, 0x70
    mov edx, 0x4E3D41FC
    mov ecx, 0x5ED1DEBA
    mov eax, 0x651616BD
    mov eax, [es:si+0xFFA0]
    xor edx, eax
    rol edx, 3
    shrd [fs:dword 0x100007], ecx, 7
    and eax, [fs:dword 0x100002]
    xor edx, eax
    rol edx, 14
    mov ecx, 0xFFFFFFA8
    btr [es:ebp+0xFFFFFFD3], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 14
    wbinvd
    mov al, 249
    out 0x92, al
    mov eax, [fs:edi+ebp*2+0xFFEEE]
    xor edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA000047
    out 0xE4, eax
    mov eax, 0xCC6FA74A
    call ini
    mov ebx, 0x32
    mov esi, 0x58
    mov edi, 0x20
    mov ebp, 0x1F4
    mov edx, 0xB3B59C34
    mov ecx, 0x14D2D8
    mov eax, 0xC2FE47E
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [fs:dword 0x100008], ecx
    mov al, 0
    out 0x92, al
    cmp ax, [es:0x7]
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 2
    mov di, 0x25
    mov cx, 16
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repe scasw
    setz al
    add edx, eax
    rol edx, 15
    sub edx, ecx
    rol edx, 11
    sub edx, edi
    rol edx, 14
    mov al, 0
    out 0x92, al
    movzx ecx, word [fs:dword 0x100009]
    sub edx, ecx
    rol edx, 14
    mov al, 0
    out 0x92, al
    mov di, 0x18
    mov cx, 7
    mov eax, [es:esi+ebx*1+0xFFFFFF95]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosd
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8023
    push word [fs:ebx+ebx*8+0xFFE32]
    enter 4, 0
    mov eax, [bp+0]
    leave
    enter 4, 0
    mov eax, [bp+0]
    leave
    pop ax
    xor edx, eax
    rol edx, 5
    mov al, 0
    out 0x92, al
    push word [es:0x17]
    pop word [es:0x38]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    xadd [es:bx+si+0xFF8C], ax
    add edx, eax
    rol edx, 14
    call sum
    mov eax, 0xCA000048
    out 0xE4, eax
    mov eax, 0xF104D264
    call ini
    mov ebx, 0xBE
    mov esi, 0x162
    mov edi, 0x3D7
    mov ebp, 0x332
    mov edx, 0x5E017456
    mov ecx, 0x69A7983A
    mov eax, 0xC775E6BF
    mov al, 249
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [es:bx+0xFF50], ecx
    mov si, 0x26
    mov di, 0x11
    mov cx, 10
    rep es movsd
    fild dword [fs:ebx+0xFFF3A]
    fistp qword [fs:dword 0x3]
    mov ax, 0
    mov ss, ax
    mov sp, 0x38
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 0
    out 0x92, al
    push word [fs:esi+ebx*2+0xFFE3D]
    pop word [es:di+0xFFDF]
    call Lc16
    jmp short Lc16_
Lc16:
    mov eax, ecx
    ret
Lc16_:
    push ecx
    pop ecx
    add edx, ecx
    rol edx, 9
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    lock bts dword [es:bx+0xFF56], 23
    sbb eax, eax
    sub edx, eax
    rol edx, 14
    push es
    les ax, [fs:esi+ebx*2+0xFFE42]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 14
    xor edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    mov [0x18], eax
    mov al, 0
    out 0x92, al
    mov [fs:dword 0x100001], ax
    call sum
    mov eax, 0xCA000049
    out 0xE4, eax
    mov eax, 0x4204A87D
    call ini
    mov ebx, 0x10
    mov esi, 0x30
    mov edi, 0x5E
    mov ebp, 0x27A
    mov edx, 0xEAFB36B3
    mov ecx, 0x1EA3FAE2
    mov eax, 0x77715897
    mov al, 0
    out 0x92, al
    mov dword [es:bp+si+0xFD70], 0x8B252C84
    push word [es:di+0xFFA6]
    pop word [es:di+0xFFCE]
    mov di, 0x27
    stosw
    mov ax, 0xFF02
    out 0x92, ax
    mov [es:bx+0xE], cl
    fild dword [es:edi+0xE]
    mov ax, 0xFF02
    out 0x92, ax
    fstp qword [es:edi+edi*4+0xFFFFFF47]
    mov [es:bx+si+0xFFD2], al
    call sum
    mov eax, 0xCA00004A
    out 0xE4, eax
    mov eax, 0xFFFC1217
    call ini
    mov ebx, 0x36
    mov esi, 0x71
    mov edi, 0xF
    mov ebp, 0x16D
    mov edx, 0x9B1D0F48
    mov ecx, 0xE85B7926
    mov eax, 0xE7F73D83
    mov al, 0
    out 0x92, al
    mov ax, [es:bx+0xFFF4]
    sub edx, eax
    rol edx, 8
    std
    mov si, 0x22
    mov di, 0x49
    mov cx, 0
    repe cmpsd
    setz al
    sub edx, eax
    rol edx, 2
    xor edx, ecx
    rol edx, 4
    sub edx, esi
    rol edx, 11
    xor edx, edi
    rol edx, 5
    cld
    fild qword [fs:dword 0x100026]
    fistp qword [es:0x2]
    call sum
    mov eax, 0xCA00004B
    out 0xE4, eax
    mov eax, 0x41F3B4A5
    call ini
    mov ebx, 0x54
    mov esi, 0x1D7
    mov edi, 0x50
    mov ebp, 0x69
    mov edx, 0x941AC79E
    mov ecx, 0xBEC15A68
    mov eax, 0x1B5E8138
    mov al, 0
    out 0x92, al
    cmpxchg [es:0x9], cx
    xor edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    imul eax, [0x0]
    xor edx, eax
    rol edx, 3
    jmp short $+2
    mov al, 249
    out 0x92, al
    mov ecx, [gs:bx+0xFF9D]
    sub edx, ecx
    rol edx, 1
    mov [fs:dword 0xFFFFE], ax
    mov al, 2
    out 0x92, al
    xchg [es:0x17], ecx
    xor edx, ecx
    rol edx, 8
    call sum
    mov eax, 0xCA00004C
    out 0xE4, eax
    mov eax, 0x22E66490
    call ini
    mov ebx, 0x4D
    mov esi, 0x26
    mov edi, 0x28D
    mov ebp, 0x254
    mov edx, 0x6E0AC4B2
    mov ecx, 0x7247D796
    mov eax, 0x2E263CCF
    mov al, 0
    out 0x92, al
    mov [gs:di+0xFD67], ax
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push dword [0x1F]
    push ecx
    cmp eax, ecx
    pushfd
    push ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:bp+si+0xFD8D], al
    mov al, 2
    out 0x92, al
    or byte [es:0x0], 0x5E
    mov al, 0
    out 0x92, al
    mov [es:0x1C], ecx
    mov ax, [gs:di+0xFD68]
    xor edx, eax
    rol edx, 6
    mov [es:si+0x12], cx
    call sum
    mov eax, 0xCA00004D
    out 0xE4, eax
    mov eax, 0xA63FC933
    call ini
    mov ebx, 0x398
    mov esi, 0x44
    mov edi, 0x28
    mov ebp, 0x1E
    mov edx, 0xEDE63539
    mov ecx, 0x361796E8
    mov eax, 0xA2F26DD4
    mov al, 0
    out 0x92, al
    cmp cx, [es:bx+si+0xFC44]
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 5
    cmp eax, [es:bx+si+0xFC3E]
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 13
    mov al, 2
    out 0x92, al
    mov cx, [ds:ebp+esi*1+0xFFFFFFDB]
    xor edx, ecx
    rol edx, 5
    mov al, 0
    out 0x92, al
    lock xadd [ds:bp+di+0xFFDD], ecx
    sub edx, ecx
    rol edx, 13
    mov ecx, [es:0xD]
    sub edx, ecx
    rol edx, 6
    mov [gs:di+0xFFD5], cx
    mov al, 0
    out 0x92, al
    mov word [es:bp+si+0xFFAB], 0xB811
    mov al, 2
    out 0x92, al
    fild dword [fs:dword 0x100005]
    mov al, 0
    out 0x92, al
    fistp qword [0x27]
    call sum
    mov eax, 0xCA00004E
    out 0xE4, eax
    mov eax, 0x5DB0C69A
    call ini
    mov ebx, 0x5C
    mov esi, 0x78
    mov edi, 0x58
    mov ebp, 0x7
    mov edx, 0x9BD27C7C
    mov ecx, 0xE85BB048
    mov eax, 0x4CDA2E37
    mov al, 0
    out 0x92, al
    mov al, 254
    out 0x92, al
    mov ah, [es:di+0xFFC4]
    add edx, eax
    rol edx, 6
    mov al, 0
    out 0x92, al
    sub dword [es:ebx+ebp*4+0xFFFFFFCC], 0x76
    mov al, 254
    out 0x92, al
    push ds
    lds eax, [fs:dword 0x19]
    mov cx, ds
    pop ds
    movzx ecx, cx
    sub edx, ecx
    rol edx, 3
    sub edx, eax
    rol edx, 6
    fld qword [es:esi+ebp*4+0xFFFFFF74]
    mov al, 0
    out 0x92, al
    fstp qword [es:bp+di+0xFFE7]
    mov ax, [es:bx+0xFFC3]
    sub edx, eax
    rol edx, 8
    mov ax, [fs:edi+esi*2+0xFFECD]
    mov cx, [es:edi+0xFFFFFFC7]
    add edx, ecx
    rol edx, 8
    call sum
    mov eax, 0xCA00004F
    out 0xE4, eax
    mov eax, 0x7813D03D
    call ini
    mov ebx, 0x6E
    mov esi, 0x3AA
    mov edi, 0x31
    mov ebp, 0x27
    mov edx, 0xE295C671
    mov ecx, 0xAAE9BE52
    mov eax, 0x155B7EE4
    mov al, 0
    out 0x92, al
    lock not dword [fs:ebp+ebp*8+0xFFEDC]
    add cl, [es:bx+di+0xFF69]
    sub edx, ecx
    rol edx, 10
    mov ecx, 0xFFFFFFCB
    btc [es:bx+si+0xFBFD], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 13
    mov eax, [fs:dword 0x100018]
    sub edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA000050
    out 0xE4, eax
    mov eax, 0x7D92A87A
    call ini
    mov ebx, 0x5F
    mov esi, 0x30
    mov edi, 0x3F
    mov ebp, 0x73
    mov edx, 0xC91F09D1
    mov ecx, 0xEE1ADA37
    mov eax, 0x8F8EB5B3
    mov al, 0
    out 0x92, al
    xor ch, [es:bx+si+0xFFA5]
    add edx, ecx
    rol edx, 4
    test [fs:dword 0xFFFFE], ax
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 4
    mov al, 2
    out 0x92, al
    mov ch, [gs:bp+di+0xFF3E]
    add edx, ecx
    rol edx, 4
    mov al, 2
    out 0x92, al
    xchg [es:si+0xFFDA], ax
    add edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA000051
    out 0xE4, eax
    mov eax, 0xC348C985
    call ini
    mov ebx, 0x16
    mov esi, 0x53
    mov edi, 0x52
    mov ebp, 0x44
    mov edx, 0x978CCD30
    mov ecx, 0x461D6663
    mov eax, 0xB5826D69
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    std
    mov si, 0x1F
    mov di, 0x1
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    es movsb
    add edx, esi
    rol edx, 11
    add edx, edi
    rol edx, 6
    cld
    mov al, 2
    out 0x92, al
    mov di, 0x11
    mov cx, 2
    repne scasd
    setz al
    sub edx, eax
    rol edx, 13
    sub edx, ecx
    rol edx, 8
    add edx, edi
    rol edx, 11
    mov [si+0xFFE6], eax
    mov al, 2
    out 0x92, al
    mov di, 0x4B
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    stosw
    mov al, 2
    out 0x92, al
    mov [es:bp+0xFFF0], ax
    mov si, 0xFFD8
    mov di, 0xE
    mov cx, 9
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep gs movsd
    mov al, 2
    out 0x92, al
    push gs
    lgs ax, [es:bp+0xFFC2]
    mov cx, gs
    pop gs
    movzx ecx, cx
    add edx, ecx
    rol edx, 10
    sub edx, eax
    rol edx, 10
    call sum
    mov eax, 0xCA000052
    out 0xE4, eax
    mov eax, 0x1278A770
    call ini
    mov ebx, 0x63
    mov esi, 0x5C
    mov edi, 0x85
    mov ebp, 0x24
    mov edx, 0xE01B9A25
    mov ecx, 0x3EB0B09C
    mov eax, 0xCC653C94
    mov al, 249
    out 0x92, al
    mov al, 254
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x39
    cmp eax, ecx
    pushfd
    push ax
    mov al, 0
    out 0x92, al
    call Lc17
    jmp short Lc17_
Lc17:
    nop
    ret
Lc17_:
    call Lc18
    jmp short Lc18_
Lc18:
    mov eax, ecx
    ret
Lc18_:
    mov al, 2
    out 0x92, al
    pop cx
    xor edx, ecx
    rol edx, 12
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [fs:dword 0xFFFF6], ch
    mov al, 0
    out 0x92, al
    mov ecx, 0xE
    bts [gs:0xFFF5], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 10
    mov ecx, 0x43
    btr [es:bp+si+0xFFAF], cx
    sbb eax, eax
    add edx, eax
    rol edx, 13
    lock not dword [gs:bp+0xFFCF]
    mov di, 0x1A
    stosw
    call sum
    mov eax, 0xCA000053
    out 0xE4, eax
    mov eax, 0x256CB6F2
    call ini
    mov ebx, 0xDF
    mov esi, 0x5C
    mov edi, 0x1F
    mov ebp, 0x17
    mov edx, 0x1C6B346A
    mov ecx, 0xE3979793
    mov eax, 0x8705CA6C
    add ecx, [gs:bp+si+0xFF7D]
    add edx, ecx
    rol edx, 6
    mov [es:bp+di+0xFFDA], cx
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    mov si, 0xC
    mov di, 0x2B
    mov cx, 22
    rep es movsb
    mov ecx, [fs:esi+edi*1+0xFFFA8]
    add edx, ecx
    rol edx, 4
    ror dword [es:bx+di+0xFEFF], 1
    call sum
    mov eax, 0xCA000054
    out 0xE4, eax
    mov eax, 0x1DEA62CC
    call ini
    mov ebx, 0x13
    mov esi, 0x192
    mov edi, 0x7E
    mov ebp, 0x3F
    mov edx, 0x1EEB4FA8
    mov ecx, 0xA9C3B228
    mov eax, 0x61B41797
    xor ecx, [es:0x19]
    xor edx, ecx
    rol edx, 1
    mov al, 0
    out 0x92, al
    mov si, 0x20
    mov di, 0x19
    es cmpsd
    setz al
    add edx, eax
    rol edx, 11
    mov al, 2
    out 0x92, al
    xor byte [fs:ebp+edi*8+0xFFED7], al
    cmp dword [es:0x12], 0x21D7EB64
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 8
    mov al, 2
    out 0x92, al
    movsx ecx, word [0x2B]
    sub edx, ecx
    rol edx, 8
    mov ecx, 0x48
    btr [fs:dword 0xFFFF6], cx
    sbb eax, eax
    add edx, eax
    rol edx, 4
    mov al, 0
    out 0x92, al
    add word [fs:dword 0x100008], 0x1A
    nop
    nop
    call sum
    mov eax, 0xCA000055
    out 0xE4, eax
    mov eax, 0xA931B777
    call ini
    mov ebx, 0xF3
    mov esi, 0x1B1
    mov edi, 0x75
    mov ebp, 0x35
    mov edx, 0x35934C03
    mov ecx, 0x37BF4EEA
    mov eax, 0x63924F15
    mov al, 0
    out 0x92, al
    fld dword [es:bx+si+0xFD75]
    fstp tword [fs:ebp+0xFFFCE]
    fld qword [fs:ebp+esi*1+0xFFE14]
    fistp qword [fs:ebp+ebp*2+0xFFF64]
    mov dword [es:si+0xFE6A], 0x15DF681E
    mov al, 2
    out 0x92, al
    mov [es:ebx+0xFFFFFF14], ax
    mov al, 0
    out 0x92, al
    mov ecx, 0x33
    btc [es:bp+0xFFE4], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 2
    mov al, 2
    out 0x92, al
    fld qword [es:ebx+edi*1+0xFFFFFEA5]
    fbstp tword [es:bp+si+0xFE3A]
    std
    mov si, 0xFFFE
    gs lodsw
    add edx, eax
    rol edx, 6
    cld
    mov ax, 0xFF00
    out 0x92, ax
    mov ax, [es:ebp+0xFFFFFFCB]
    add edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA000056
    out 0xE4, eax
    mov eax, 0xEC5A67C1
    call ini
    mov ebx, 0x149
    mov esi, 0x31F
    mov edi, 0x17
    mov ebp, 0x40
    mov edx, 0x5BB802DF
    mov ecx, 0x5C13B1B5
    mov eax, 0xD791378D
    std
    mov si, 0x11
    mov di, 0x27
    mov cx, 13
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repe es cmpsb
    setz al
    sub edx, eax
    rol edx, 13
    xor edx, ecx
    rol edx, 10
    sub edx, esi
    rol edx, 5
    add edx, edi
    rol edx, 5
    cld
    xor eax, [ds:bp+0xFFED]
    xor edx, eax
    rol edx, 11
    mov al, 0
    out 0x92, al
    mov di, 0x18
    mov eax, [es:bp+di+0xFFBE]
    stosd
    xor edx, esi
    rol edx, 12
    sub edx, edi
    rol edx, 15
    mov ecx, 0xFFFFFFCC
    btc [fs:dword 0xFFFFD], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 1
    mov ecx, [es:bp+0xFFC3]
    std
    mov si, 0xE
    mov di, 0x9
    es movsb
    cld
    add ax, [fs:esi+0xFFFFA]
    sub edx, eax
    rol edx, 6
    call sum
    mov eax, 0xCA000057
    out 0xE4, eax
    mov eax, 0xDAEF8805
    call ini
    mov ebx, 0x20
    mov esi, 0x36
    mov edi, 0x73
    mov ebp, 0x4C
    mov edx, 0xB6AC9D32
    mov ecx, 0xF009E418
    mov eax, 0xCE7D873
    mov al, 0
    out 0x92, al
    imul ecx, [es:0x6]
    add edx, ecx
    rol edx, 7
    fild qword [bx+si+0xFFD8]
    fstp dword [es:di+0xFF9A]
    mov di, 0x18
    mov cx, 5
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosw
    fld dword [es:bp+di+0xFFAA]
    fstp tword [es:ebp+ebp*2+0xFFFFFF22]
    call sum
    mov eax, 0xCA000058
    out 0xE4, eax
    mov eax, 0xF59E7A6A
    call ini
    mov ebx, 0x74
    mov esi, 0x2A
    mov edi, 0x11
    mov ebp, 0x2
    mov edx, 0x8398EEA0
    mov ecx, 0xF5D32C88
    mov eax, 0x99614DEA
    mov al, 0
    out 0x92, al
    mov al, 254
    out 0x92, al
    mov ecx, [si+0xFFEF]
    mov cx, [gs:bx+0xFF7C]
    sub edx, ecx
    rol edx, 15
    mov [fs:dword 0x100004], ax
    call sum
    mov eax, 0xCA000059
    out 0xE4, eax
    mov eax, 0x2D6B2A0A
    call ini
    mov ebx, 0x3B
    mov esi, 0x3E
    mov edi, 0x2B4
    mov ebp, 0x1D
    mov edx, 0x5DCF5850
    mov ecx, 0x835BB1E1
    mov eax, 0xE2F1DACD
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x801F
    mov al, 2
    out 0x92, al
    push eax
    enter 4, 0
    mov eax, [bp+0]
    leave
    push word [bx+si+0xFF92]
    mov al, 0
    out 0x92, al
    push word [es:ebp+edi*2+0xFFFFFA82]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    wbinvd
    mov eax, [es:si+0xFFD8]
    add edx, eax
    rol edx, 2
    mov al, 2
    out 0x92, al
    fld dword [es:0x1F]
    fistp qword [fs:dword 0xFFFFA]
    mov [fs:dword 0x100003], cx
    call sum
    mov eax, 0xCA00005A
    out 0xE4, eax
    mov eax, 0x5D00467A
    call ini
    mov ebx, 0x67
    mov esi, 0x55
    mov edi, 0x15
    mov ebp, 0x41
    mov edx, 0xF4D09AB0
    mov ecx, 0xCEFC49E2
    mov eax, 0xCEF09120
    fild word [es:bp+0xFFEF]
    fistp qword [es:bx+0xFFA0]
    mov al, 0
    out 0x92, al
    fld qword [es:ebp+ebp*8+0xFFFFFDD0]
    mov ax, 0xFF02
    out 0x92, ax
    fstp dword [fs:ebp+0xFFFC2]
    and eax, [bx+0xFFAE]
    xor edx, eax
    rol edx, 9
    push ds
    lds ax, [es:edi+0xFFFFFFFA]
    mov cx, ds
    pop ds
    movzx ecx, cx
    sub edx, ecx
    rol edx, 8
    xor edx, eax
    rol edx, 10
    mov al, 2
    out 0x92, al
    mov [es:bx+0xFFA2], eax
    mov ax, 0xFF00
    out 0x92, ax
    cmp word [es:ebx+0xFFFFFFD6], 0xBAC6
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 8
    call sum
    mov eax, 0xCA00005B
    out 0xE4, eax
    mov eax, 0x573B15F2
    call ini
    mov ebx, 0x7B
    mov esi, 0x1B
    mov edi, 0x35
    mov ebp, 0xB
    mov edx, 0xE4DC642F
    mov ecx, 0x626534B7
    mov eax, 0x22CF6132
    jmp short $+2
    mov al, 0
    out 0x92, al
    xchg [fs:dword 0x10000D], al
    add edx, eax
    rol edx, 11
    mov [es:bx+0xFF92], ch
    mov eax, [es:si+0xFFEB]
    cmpxchg [es:bp+si+0xFFE1], ecx
    add edx, eax
    rol edx, 4
    fild qword [es:si+0xFFFA]
    fistp qword [fs:ebp+esi*8+0xFFF10]
    mov ax, 0xFF02
    out 0x92, ax
    fild qword [es:0x4]
    mov al, 0
    out 0x92, al
    fbstp tword [ds:edi+esi*4+0xFFFFFF81]
    call sum
    mov eax, 0xCA00005C
    out 0xE4, eax
    mov eax, 0xED76749B
    call ini
    mov ebx, 0x73
    mov esi, 0x75
    mov edi, 0x3C
    mov ebp, 0x71
    mov edx, 0x6C12B0B9
    mov ecx, 0x4437DD89
    mov eax, 0xD0F0998E
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    cmp word [fs:esi+ebx*2+0xFFFFFED5], 0xD639
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 7
    mov si, 0x18
    mov di, 0x1C
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    movsd
    mov al, 2
    out 0x92, al
    or ax, [gs:0xFFFD]
    add edx, eax
    rol edx, 1
    call sum
    mov eax, 0xCA00005D
    out 0xE4, eax
    mov eax, 0xA21401C0
    call ini
    mov ebx, 0x25
    mov esi, 0x3DE
    mov edi, 0xE
    mov ebp, 0x36
    mov edx, 0xBFD82E8D
    mov ecx, 0x750B0759
    mov eax, 0xA6062A44
    mov al, 0
    out 0x92, al
    sub word [ds:edi+0x4], cx
    mov si, 0x26
    mov di, 0x23
    mov cx, 20
    rep es movsw
    xor edx, esi
    rol edx, 11
    xor edx, edi
    rol edx, 3
    push dword [di+0xFFC9]
    pop dword [es:di+0xFFBC]
    bts dword [fs:dword 0xFFFF3], 0
    sbb eax, eax
    xor edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA00005E
    out 0xE4, eax
    mov eax, 0x0A8087FE
    call ini
    mov ebx, 0x3B
    mov esi, 0x1D3
    mov edi, 0x33
    mov ebp, 0x1B
    mov edx, 0x34559BBB
    mov ecx, 0x2DA8426E
    mov eax, 0x631C6E6B
    mov al, 0
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    nop
    nop
    std
    mov si, 0xFFF6
    gs lodsw
    sub edx, eax
    rol edx, 11
    cld
    xor ecx, [es:bx+0xFFDC]
    xor edx, ecx
    rol edx, 3
    call sum
    mov eax, 0xCA00005F
    out 0xE4, eax
    mov eax, 0x4A24A7C3
    call ini
    mov ebx, 0x64
    mov esi, 0x2A
    mov edi, 0x183
    mov ebp, 0x40
    mov edx, 0x87E19D1E
    mov ecx, 0x8251875F
    mov eax, 0x390CFE94
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    add dword [fs:ebx+0xFFF90], 0x5F
    mov al, 0
    out 0x92, al
    push word [es:bx+si+0xFFA1]
    pop word [fs:dword 0x11]
    mov al, 0
    out 0x92, al
    or eax, [es:0x23]
    xor edx, eax
    rol edx, 6
    add ecx, [es:bp+0xFFCC]
    sub edx, ecx
    rol edx, 10
    mov di, 0x7
    mov eax, [es:0x20]
    stosd
    sub edx, esi
    rol edx, 1
    add edx, edi
    rol edx, 3
    sub ax, [es:bx+si+0xFF8C]
    sub edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA000060
    out 0xE4, eax
    mov eax, 0x3633FD20
    call ini
    mov ebx, 0x23
    mov esi, 0x16
    mov edi, 0x15
    mov ebp, 0x7B
    mov edx, 0x9CE1E14C
    mov ecx, 0x15483D2
    mov eax, 0xA5D35032
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov cx, [gs:bx+si+0xFFBF]
    add edx, ecx
    rol edx, 9
    mov al, 0
    out 0x92, al
    std
    mov si, 0xD
    mov di, 0x32
    es movsd
    cld
    mov al, 2
    out 0x92, al
    fild qword [es:0x1F]
    fbstp tword [es:0x3]
    mov al, 2
    out 0x92, al
    movsx eax, word [es:bx+di+0xFFBB]
    add edx, eax
    rol edx, 11
    mov eax, [es:bp+si+0xFF99]
    xor edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA000061
    out 0xE4, eax
    mov eax, 0x48DFCC63
    call ini
    mov ebx, 0x292
    mov esi, 0x7D
    mov edi, 0x3A9
    mov ebp, 0x2C
    mov edx, 0xC4B51041
    mov ecx, 0x3C80EE8F
    mov eax, 0xA04F42F
    mov al, 0
    out 0x92, al
    or eax, [fs:dword 0xFFFF6]
    sub edx, eax
    rol edx, 5
    mov cx, [es:bx+di+0xF9E5]
    xor edx, ecx
    rol edx, 8
    sub byte [ds:bp+si+0xFF58], 0x39
    mov al, 2
    out 0x92, al
    std
    mov si, 0x1A
    mov di, 0x48
    mov cx, 23
    rep movsb
    cld
    jmp short $+2
    mov al, 0
    out 0x92, al
    mov [gs:bp+0xFFCB], eax
    mov al, 2
    out 0x92, al
    and word [gs:ebx+ebx*2+0xF847], ax
    movzx ecx, byte [es:si+0x5]
    xor edx, ecx
    rol edx, 5
    call sum
    mov eax, 0xCA000062
    out 0xE4, eax
    mov eax, 0x6DB7FC3B
    call ini
    mov ebx, 0xBA
    mov esi, 0x42
    mov edi, 0x37
    mov ebp, 0x1A
    mov edx, 0xF095D1DA
    mov ecx, 0x3A359E29
    mov eax, 0x607F2FA6
    mov al, 0
    out 0x92, al
    mov al, 254
    out 0x92, al
    mov ecx, 0xFFFFFFFE
    btc [ds:ebx+0xFFFFFF61], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 3
    mov [ds:edi+0xFFFFFFE7], ax
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8020
    mov al, 0
    out 0x92, al
    push ecx
    pop ecx
    xor edx, ecx
    rol edx, 14
    cmp eax, ecx
    pushfw
    pop cx
    cmp eax, ecx
    pushfw
    pop ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    wbinvd
    mov al, 2
    out 0x92, al
    push ds
    lds ax, [es:bp+si+0xFFB5]
    mov cx, ds
    pop ds
    movzx ecx, cx
    sub edx, ecx
    rol edx, 5
    xor edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA000063
    out 0xE4, eax
    mov eax, 0x37639FF8
    call ini
    mov ebx, 0x223
    mov esi, 0x3F1
    mov edi, 0x21
    mov ebp, 0x2D7
    mov edx, 0xCCBDD275
    mov ecx, 0xDC4E93DA
    mov eax, 0xC89EBA27
    mov ax, 0xFF00
    out 0x92, ax
    fild word [fs:edi+edi*1+0xFFFFFFF4]
    fistp qword [fs:esi+0xFFC1F]
    imul eax, [es:0x1C]
    add edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    push ds
    lds eax, [ds:esi+0xFFFFFC20]
    mov cx, ds
    pop ds
    movzx ecx, cx
    sub edx, ecx
    rol edx, 11
    xor edx, eax
    rol edx, 10
    call sum
    mov eax, 0xCA000064
    out 0xE4, eax
    mov eax, 0xB00F67E5
    call ini
    mov ebx, 0x15
    mov esi, 0x2D4
    mov edi, 0x25
    mov ebp, 0x79
    mov edx, 0x9AE56340
    mov ecx, 0xA92A87D2
    mov eax, 0x316E1DB
    mov al, 0
    out 0x92, al
    fild dword [es:esi+0xFFFFFD38]
    fistp qword [fs:dword 0xFFFF8]
    mov al, 254
    out 0x92, al
    mov cx, [ds:ebx+ebp*2+0xFFFFFF26]
    sub edx, ecx
    rol edx, 7
    mov al, 2
    out 0x92, al
    shld [ds:esi+0xFFFFFD2E], ecx, 15
    mov ecx, 0x42
    btc [fs:dword 0x100005], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 14
    mov ah, [fs:ebp+ebx*2+0xFFF5C]
    xor edx, eax
    rol edx, 9
    mov al, 0
    out 0x92, al
    fld dword [es:0x11]
    mov al, 2
    out 0x92, al
    fstp tword [es:0x15]
    lock sub word [es:bp+0xFFA4], 0x3B
    mov al, 0
    out 0x92, al
    or dword [es:ebp+ebx*2+0xFFFFFF67], 0x76
    call sum
    mov eax, 0xCA000065
    out 0xE4, eax
    mov eax, 0x893129C9
    call ini
    mov ebx, 0x3C
    mov esi, 0x7E
    mov edi, 0xE3
    mov ebp, 0x31
    mov edx, 0xACC059CB
    mov ecx, 0xCAA25D5
    mov eax, 0x21118663
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov word [es:di+0xFF32], 0x76DF
    mov al, 0
    out 0x92, al
    or eax, eax
    setnz byte [fs:esi+0xFFF88]
    or dword [es:ebx+ebp*4+0xFFFFFF19], ecx
    mov al, 254
    out 0x92, al
    and word [fs:dword 0x100009], cx
    mov ecx, 0x46
    btc [fs:dword 0x10000E], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 14
    mov byte [es:0x1A], 0x47
    call sum
    mov eax, 0xCA000066
    out 0xE4, eax
    mov eax, 0xE714B414
    call ini
    mov ebx, 0x72
    mov esi, 0x5B
    mov edi, 0x26B
    mov ebp, 0x3A7
    mov edx, 0x1548773B
    mov ecx, 0xD7E8A33D
    mov eax, 0x823C894
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ecx, [ds:bp+di+0xFA28]
    sub edx, ecx
    rol edx, 2
    std
    mov di, 0x19
    mov cx, 0
    rep stosw
    cld
    mov cl, [es:ebx+ebx*8+0xFFFFFC18]
    sub edx, ecx
    rol edx, 12
    mov eax, [es:ebp+edi*1+0xFFFFFC45]
    xor edx, eax
    rol edx, 11
    mov al, 0
    out 0x92, al
    fld qword [es:ebp+0xFFFFFC5E]
    fistp qword [es:bx+si+0xFF4E]
    mov [es:di+0x2E], ecx
    jmp short $+2
    jmp short $+2
    call sum
    mov eax, 0xCA000067
    out 0xE4, eax
    mov eax, 0x0C599382
    call ini
    mov ebx, 0xC
    mov esi, 0x36
    mov edi, 0x322
    mov ebp, 0x21
    mov edx, 0x83ED021
    mov ecx, 0x12BE15B5
    mov eax, 0x70E231EF
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [es:ebp+0xFFFFFFEF], cx
    mov [es:si+0xFFE6], ecx
    mov al, 0
    out 0x92, al
    inc word [gs:edi+0xFCD1]
    mov ax, [es:0x35]
    mov [fs:dword 0xFFFFF], cx
    mov eax, [es:0x5]
    xor edx, eax
    rol edx, 13
    call sum
    mov eax, 0xCA000068
    out 0xE4, eax
    mov eax, 0xF4472A11
    call ini
    mov ebx, 0x8
    mov esi, 0x4E
    mov edi, 0x36
    mov ebp, 0x4A
    mov edx, 0x8F4FED90
    mov ecx, 0x77C11D70
    mov eax, 0xDB98F8EA
    mov al, 249
    out 0x92, al
    jmp short $+2
    mov al, 254
    out 0x92, al
    mov ecx, [es:ebp+0xFFFFFFD5]
    xor edx, ecx
    rol edx, 1
    mov al, 0
    out 0x92, al
    lock or word [gs:esi+ebx*1+0xFF9C], cx
    mov di, 0x1A
    mov cx, 2
    mov eax, [es:di+0x5]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repe scasd
    setz al
    add edx, eax
    rol edx, 15
    xor edx, ecx
    rol edx, 2
    add edx, edi
    rol edx, 15
    mov al, 0
    out 0x92, al
    mov [gs:0xFFFD], ax
    call sum
    mov eax, 0xCA000069
    out 0xE4, eax
    mov eax, 0xFB2F1235
    call ini
    mov ebx, 0x1F4
    mov esi, 0x28
    mov edi, 0x53
    mov ebp, 0x3CB
    mov edx, 0x2EB1E87D
    mov ecx, 0xFF89BFC8
    mov eax, 0x399FDC10
    mov al, 0
    out 0x92, al
    xor word [es:bp+si+0xFC1E], 0x77
    mov al, 0
    out 0x92, al
    jmp short $+2
    mov al, 254
    out 0x92, al
    shld [es:bx+si+0xFDFF], cx, 15
    mov al, 0
    out 0x92, al
    test [si+0xFFDD], cx
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 4
    call sum
    mov eax, 0xCA00006A
    out 0xE4, eax
    mov eax, 0x226DD194
    call ini
    mov ebx, 0x2C
    mov esi, 0x5B
    mov edi, 0x43
    mov ebp, 0x3C0
    mov edx, 0x3B70DD27
    mov ecx, 0xA5616DA
    mov eax, 0xF6828C33
    mov al, 2
    out 0x92, al
    mov [fs:dword 0x1F], ax
    push ds
    lds eax, [bx+0xFFEB]
    mov cx, ds
    pop ds
    movzx ecx, cx
    add edx, ecx
    rol edx, 2
    sub edx, eax
    rol edx, 14
    mov al, 0
    out 0x92, al
    lock or word [es:edi+esi*8+0xFFFFFCF1], ax
    call sum
    mov eax, 0xCA00006B
    out 0xE4, eax
    mov eax, 0x0C7702FA
    call ini
    mov ebx, 0x37C
    mov esi, 0x3E6
    mov edi, 0xC
    mov ebp, 0x29E
    mov edx, 0x4F0F6AB6
    mov ecx, 0xAC6BB66F
    mov eax, 0x76BD8BA6
    mov al, 0
    out 0x92, al
    fild qword [es:esi+esi*1+0xFFFFF83B]
    fistp qword [es:bx+di+0xFC7B]
    mov al, 2
    out 0x92, al
    mov si, 0x22
    mov di, 0x1C
    mov cx, 20
    rep es movsw
    fild word [es:bx+si+0xFC40]
    mov al, 0
    out 0x92, al
    fstp dword [es:si+0xFFC2]
    call sum
    mov eax, 0xCA00006C
    out 0xE4, eax
    mov eax, 0x23DC8924
    call ini
    mov ebx, 0x76
    mov esi, 0x5E
    mov edi, 0x3C9
    mov ebp, 0x2A0
    mov edx, 0xB25E8A67
    mov ecx, 0x26E2AFD
    mov eax, 0x9CB1E4D0
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x3C
    enter 4, 0
    mov eax, [bp+0]
    leave
    push eax
    call Lc19
    jmp short Lc19_
Lc19:
    nop
    ret
Lc19_:
    push ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ecx, [es:0x1F]
    sub edx, ecx
    rol edx, 7
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2A
    call Lc20
    jmp short Lc20_
Lc20:
    nop
    ret
Lc20_:
    push word 0x2A05
    pushaw
    call Lc21
    jmp short Lc21_
Lc21:
    mov eax, ecx
    ret
Lc21_:
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    push word [es:ebx+0xFFFFFF8D]
    pop ax
    sub edx, eax
    rol edx, 1
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00006D
    out 0xE4, eax
    mov eax, 0x03EEDD31
    call ini
    mov ebx, 0x37
    mov esi, 0x9
    mov edi, 0x33
    mov ebp, 0x2C
    mov edx, 0x1C92
    mov ecx, 0x8E623AD1
    mov eax, 0x413DB2FE
    mov word [es:bx+si+0xFFDB], 0xE48D
    xchg [es:di+0x19], ecx
    xor edx, ecx
    rol edx, 7
    mov al, 0
    out 0x92, al
    add ecx, [es:di+0x2]
    sub edx, ecx
    rol edx, 7
    mov al, 254
    out 0x92, al
    mov ah, [fs:dword 0x100005]
    xor edx, eax
    rol edx, 3
    mov al, 0
    out 0x92, al
    mov si, 0x2
    mov cx, 20
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es lodsw
    xor edx, eax
    rol edx, 4
    fild qword [gs:bp+0xFFCB]
    fstp tword [es:0x1A]
    call sum
    mov eax, 0xCA00006E
    out 0xE4, eax
    mov eax, 0x69FDAE70
    call ini
    mov ebx, 0x363
    mov esi, 0x71
    mov edi, 0x24
    mov ebp, 0x6
    mov edx, 0x2B2DB179
    mov ecx, 0x60722258
    mov eax, 0x985CB7D0
    mov [fs:dword 0x100009], cx
    mov al, 0
    out 0x92, al
    imul ecx, [es:bp+0x12]
    xor edx, ecx
    rol edx, 4
    mov al, 254
    out 0x92, al
    add dword [gs:ebx+0xFC8E], 0x54
    push gs
    lgs ax, [es:bx+0xFC9D]
    mov cx, gs
    pop gs
    movzx ecx, cx
    add edx, ecx
    rol edx, 13
    sub edx, eax
    rol edx, 3
    or al, [es:0x11]
    xor edx, eax
    rol edx, 1
    mov si, 0x15
    mov di, 0x32
    mov cx, 14
    repe es cmpsw
    setz al
    sub edx, eax
    rol edx, 5
    add edx, ecx
    rol edx, 5
    add edx, esi
    rol edx, 8
    xor edx, edi
    rol edx, 13
    call sum
    mov eax, 0xCA00006F
    out 0xE4, eax
    mov eax, 0x9C559AD7
    call ini
    mov ebx, 0x51
    mov esi, 0x18
    mov edi, 0x65
    mov ebp, 0x27
    mov edx, 0x2A727201
    mov ecx, 0xE1F85007
    mov eax, 0x8B37624E
    mov al, 0
    out 0x92, al
    std
    mov si, 0x4
    es lodsw
    sub edx, eax
    rol edx, 1
    xor edx, esi
    rol edx, 9
    add edx, edi
    rol edx, 4
    cld
    jmp short $+2
    mov ax, 0xFF02
    out 0x92, ax
    add eax, [ds:bp+di+0xFFAC]
    sub edx, eax
    rol edx, 2
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2A
    cmp eax, ecx
    pushfw
    pop ax
    mov al, 0
    out 0x92, al
    push ax
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    add eax, [es:0x1A]
    sub edx, eax
    rol edx, 6
    mov di, 0xD
    mov eax, [ds:ebx+esi*8+0xFFFFFFD7]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    stosb
    mov al, 2
    out 0x92, al
    mov dword [es:bp+0xFFDB], 0x6E9C366F
    call sum
    mov eax, 0xCA000070
    out 0xE4, eax
    mov eax, 0x7424EBEB
    call ini
    mov ebx, 0x12
    mov esi, 0x6A
    mov edi, 0x5C
    mov ebp, 0x5C
    mov edx, 0xCC6A489A
    mov ecx, 0xBF1DD75B
    mov eax, 0xDDC06D29
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ecx, 0x6B
    bts [es:bx+si+0xFF8F], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 3
    mov al, 0
    out 0x92, al
    mov [es:ebp+0xFFFFFFA7], ecx
    mov al, 2
    out 0x92, al
    xor dword [ds:bp+0xFFAF], 0xD
    mov al, 0
    out 0x92, al
    push ds
    lds ax, [es:ebp+0xFFFFFFAE]
    mov cx, ds
    pop ds
    movzx ecx, cx
    sub edx, ecx
    rol edx, 6
    xor edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA000071
    out 0xE4, eax
    mov eax, 0xC3D23733
    call ini
    mov ebx, 0x2A5
    mov esi, 0x30
    mov edi, 0x7F
    mov ebp, 0x61
    mov edx, 0xF05667B6
    mov ecx, 0x53755264
    mov eax, 0x72112ECF
    mov al, 249
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    mov [gs:bx+si+0xFD24], cx
    lock neg word [es:bx+0xFD7A]
    mov [ds:ebp+0xFFFFFFA2], eax
    mov [fs:esi+0xFFFD1], eax
    mov ax, 0xFF00
    out 0x92, ax
    fild qword [es:bx+0xFD76]
    mov al, 2
    out 0x92, al
    fstp qword [fs:edi+0xFFF83]
    mov al, 0
    out 0x92, al
    std
    mov si, 0x4B
    mov di, 0x3F
    mov cx, 10
    rep es movsd
    cld
    call sum
    mov eax, 0xCA000072
    out 0xE4, eax
    mov eax, 0x8EBCE759
    call ini
    mov ebx, 0x38
    mov esi, 0x7A
    mov edi, 0xC9
    mov ebp, 0x5D
    mov edx, 0x6396C45
    mov ecx, 0x6FC008F2
    mov eax, 0x2E51232
    mov dword [fs:dword 0x21], 0xA462837F
    mov dword [es:bp+0xFFB7], 0x4C78EF30
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x23
    push eax
    pop dword [es:di+0xFF4B]
    cmp eax, ecx
    pushfd
    push cx
    pop word [fs:dword 0x10000B]
    pop eax
    pushad
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    shl dword [ds:bp+di+0xFF15], 1
    mov si, 0x18
    mov cx, 19
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep es lodsb
    add edx, eax
    rol edx, 14
    xor edx, esi
    rol edx, 10
    add edx, edi
    rol edx, 5
    call sum
    mov eax, 0xCA000073
    out 0xE4, eax
    mov eax, 0x6722A209
    call ini
    mov ebx, 0x65
    mov esi, 0x1C
    mov edi, 0x4D
    mov ebp, 0x67
    mov edx, 0x801DEA64
    mov ecx, 0xBBA6BD41
    mov eax, 0x88DA60F6
    mov ecx, 0x47
    btc [es:di+0xFFCA], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 9
    push word [es:bx+0xFF9B]
    pop cx
    add edx, ecx
    rol edx, 11
    mov ecx, [es:ebx+ebp*2+0xFFFFFECF]
    xor edx, ecx
    rol edx, 7
    mov al, 0
    out 0x92, al
    or dword [es:bx+di+0xFF92], eax
    call sum
    mov eax, 0xCA000074
    out 0xE4, eax
    mov eax, 0x09CDE5ED
    call ini
    mov ebx, 0x330
    mov esi, 0x21B
    mov edi, 0x6E
    mov ebp, 0x6F
    mov edx, 0x2403CCC6
    mov ecx, 0x43480AA
    mov eax, 0x1445D3C2
    mov al, 0
    out 0x92, al
    shrd [es:0x1D], cx, 13
    mov ecx, 0xFFFFFFF8
    bt [bx+0xFCFF], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 3
    mov word [es:0x1A], 0x8B9
    sub word [es:bx+0xFCEB], 0x19
    mov al, 2
    out 0x92, al
    mov [es:bp+0xFFCC], ecx
    mov [fs:dword 0xB], ch
    jmp short $+2
    call sum
    mov eax, 0xCA000075
    out 0xE4, eax
    mov eax, 0xC8D14364
    call ini
    mov ebx, 0x44
    mov esi, 0x182
    mov edi, 0x3A
    mov ebp, 0x58
    mov edx, 0xDAD133CD
    mov ecx, 0xC253636F
    mov eax, 0x38EE5E40
    std
    mov si, 0x4C
    mov di, 0x4A
    mov cx, 20
    repe es cmpsw
    setz al
    add edx, eax
    rol edx, 13
    xor edx, ecx
    rol edx, 1
    add edx, esi
    rol edx, 4
    xor edx, edi
    rol edx, 4
    cld
    test [fs:ebp+ebx*8+0xFFDB0], eax
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 4
    mov [fs:ebp+ebp*2+0xFFF00], cx
    mov [0x5], eax
    mov al, [fs:dword 0xFFFF4]
    xor edx, eax
    rol edx, 2
    mov si, 0x1F
    mov cx, 2
    rep es lodsd
    add edx, eax
    rol edx, 9
    mov ax, 0xFF00
    out 0x92, ax
    std
    mov di, 0x13
    mov cx, 5
    mov eax, [fs:dword 0xFFFF3]
    rep stosd
    xor edx, esi
    rol edx, 10
    add edx, edi
    rol edx, 9
    cld
    call sum
    mov eax, 0xCA000076
    out 0xE4, eax
    mov eax, 0xC83771B4
    call ini
    mov ebx, 0x53
    mov esi, 0x28A
    mov edi, 0x6E
    mov ebp, 0x325
    mov edx, 0x39E85A8A
    mov ecx, 0xBE5824FD
    mov eax, 0xA89E840C
    mov al, 249
    out 0x92, al
    mov si, 0x1A
    mov cx, 1
    rep es lodsd
    add edx, eax
    rol edx, 15
    mov [gs:0xFFF2], al
    fild qword [es:ebx+esi*1+0xFFFFFFA1]
    fbstp tword [es:bx+si+0xFFC9]
    mov di, 0x12
    mov cx, 10
    mov eax, [fs:ebx+0xFFFFFFB8]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repe scasd
    setz al
    sub edx, eax
    rol edx, 15
    sub edx, ecx
    rol edx, 7
    xor edx, edi
    rol edx, 9
    mov ax, 0xFF00
    out 0x92, ax
    fild qword [fs:dword 0xFFFF3]
    fistp qword [es:bx+si+0xFF9A]
    mov al, 249
    out 0x92, al
    std
    mov di, 0x6
    mov eax, [es:bp+di+0xFCFE]
    stosd
    add edx, esi
    rol edx, 9
    add edx, edi
    rol edx, 3
    cld
    call sum
    mov eax, 0xCA000077
    out 0xE4, eax
    mov eax, 0x0B6232CA
    call ini
    mov ebx, 0x49
    mov esi, 0x340
    mov edi, 0x4F
    mov ebp, 0x5C
    mov edx, 0xD1BC5FAC
    mov ecx, 0xD3A5FA50
    mov eax, 0x6170DE5A
    sub cx, [es:bp+si+0xFC7E]
    sub edx, ecx
    rol edx, 12
    mov dword [es:bp+si+0xFC72], 0xA835930E
    mov [es:edi+0xFFFFFFC1], eax
    mov al, 0
    out 0x92, al
    mov [es:bp+di+0xFF98], ax
    call sum
    mov eax, 0xCA000078
    out 0xE4, eax
    mov eax, 0xC6179347
    call ini
    mov ebx, 0x98
    mov esi, 0x49
    mov edi, 0x74
    mov ebp, 0x4
    mov edx, 0x75FB2ED7
    mov ecx, 0xD40D2342
    mov eax, 0xE655627E
    mov al, 0
    out 0x92, al
    nop
    nop
    mov al, 2
    out 0x92, al
    mov ecx, [0xD]
    mov al, 0
    out 0x92, al
    mov di, 0x9
    mov cx, 7
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repne scasd
    setz al
    xor edx, eax
    rol edx, 11
    sub edx, ecx
    rol edx, 13
    sub edx, edi
    rol edx, 2
    mov al, 2
    out 0x92, al
    mov di, 0xE
    mov eax, [es:bp+di+0x15]
    stosd
    sub ecx, [es:si+0xFFC4]
    xor edx, ecx
    rol edx, 6
    mov al, 0
    out 0x92, al
    xor ecx, [fs:edi+0xFFFEF]
    add edx, ecx
    rol edx, 15
    mov al, 2
    out 0x92, al
    mov si, 0x14
    mov di, 0x1A
    es movsb
    sub edx, esi
    rol edx, 2
    sub edx, edi
    rol edx, 8
    push dword [fs:esi+ebx*1+0xFFF58]
    pop dword [fs:ebp+esi*8+0xFFF69]
    call sum
    mov eax, 0xCA000079
    out 0xE4, eax
    mov eax, 0x9BD7AEFF
    call ini
    mov ebx, 0x1B
    mov esi, 0x27
    mov edi, 0x69
    mov ebp, 0x16
    mov edx, 0x5A7E48BA
    mov ecx, 0xB200BDE6
    mov eax, 0xC040B592
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x25
    push ax
    push eax
    cmp eax, ecx
    pushfw
    cmp eax, ecx
    pushfd
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    push dword [fs:esi+ebx*1+0xFFFC0]
    pop dword [es:si+0xFFE2]
    sub ecx, [es:si+0xFFDE]
    sub edx, ecx
    rol edx, 12
    fild qword [es:bp+0x3]
    fstp tword [es:bx+di+0xFF96]
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push word 0x9D4F
    call Lc22
    jmp short Lc22_
Lc22:
    mov eax, ecx
    ret
Lc22_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:si+0xFFEB], eax
    mov ecx, [es:bx+si+0xFFDA]
    sub edx, ecx
    rol edx, 3
    mov dword [es:edi+0xFFFFFFB5], 0x337D3A32
    call sum
    mov eax, 0xCA00007A
    out 0xE4, eax
    mov eax, 0x21E441DF
    call ini
    mov ebx, 0x2B0
    mov esi, 0x5
    mov edi, 0x52
    mov ebp, 0x34
    mov edx, 0x1D03C189
    mov ecx, 0x4F584B80
    mov eax, 0xAABF816A
    fnstcw word [es:si+0xD]
    mov di, 0x12
    mov cx, 8
    rep stosd
    mov [ds:ebp+0xFFFFFFEF], eax
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2F
    push eax
    pop dword [ds:bp+0xFFD3]
    push dword 0x4AB248C8
    push dword 0xF140F9B3
    pushad
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00007B
    out 0xE4, eax
    mov eax, 0xA27EDD76
    call ini
    mov ebx, 0x65
    mov esi, 0x3E
    mov edi, 0x19
    mov ebp, 0xDD
    mov edx, 0x6F4F4805
    mov ecx, 0xC1C4E263
    mov eax, 0x90A4F54F
    mov al, 0
    out 0x92, al
    mov [ds:ebp+edi*4+0xFFFFFED4], ah
    mov [es:bp+di+0xFF1D], eax
    xchg [es:bx+0xFFAD], ch
    add edx, ecx
    rol edx, 15
    mov [fs:ebx+0xFFFFFFC6], cx
    mov [ds:ebx+ebp*1+0xFFFFFECE], eax
    call sum
    mov eax, 0xCA00007C
    out 0xE4, eax
    mov eax, 0xD58BA65F
    call ini
    mov ebx, 0x7
    mov esi, 0x50
    mov edi, 0x50
    mov ebp, 0x6D
    mov edx, 0x1488C3AA
    mov ecx, 0xA190E92
    mov eax, 0x78D84F8F
    mov al, 0
    out 0x92, al
    mov cl, [fs:dword 0x100001]
    xor edx, ecx
    rol edx, 6
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    cmp eax, ecx
    pushfw
    pop cx
    push ax
    push dword [es:bx+si+0xFFBB]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    fild word [bx+0x19]
    mov al, 2
    out 0x92, al
    fistp qword [es:esi+ebx*8+0xFFFFFF80]
    push es
    les eax, [es:ebp+0xFFFFFF95]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 6
    xor edx, eax
    rol edx, 7
    push gs
    lgs eax, [es:di+0xFFC1]
    mov cx, gs
    pop gs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 7
    add edx, eax
    rol edx, 7
    mov al, 0
    out 0x92, al
    or eax, eax
    sets byte [es:bx+0xFFFC]
    call sum
    mov eax, 0xCA00007D
    out 0xE4, eax
    mov eax, 0x9C80EF5B
    call ini
    mov ebx, 0x5F
    mov esi, 0x19B
    mov edi, 0x258
    mov ebp, 0x6E
    mov edx, 0xCE1D278A
    mov ecx, 0x45D8117C
    mov eax, 0x6AE04278
    mov [es:edi+ebp*1+0xFFFFFD55], ecx
    and dword [bx+0xFFC3], 0x78
    mov al, 0
    out 0x92, al
    mov [ds:bp+di+0xFD6C], ecx
    call sum
    mov eax, 0xCA00007E
    out 0xE4, eax
    mov eax, 0x9BCFB3F1
    call ini
    mov ebx, 0x2B
    mov esi, 0x52
    mov edi, 0x65
    mov ebp, 0x53
    mov edx, 0x23128282
    mov ecx, 0xC970F5E7
    mov eax, 0x68F3CE03
    mov al, 249
    out 0x92, al
    xor byte [es:bx+si+0xFF9F], cl
    or byte [es:bx+si+0xFFA6], ah
    mov ecx, 0xFFFFFFCB
    btr [es:di+0xFFA6], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 6
    or eax, eax
    setnz byte [0x6]
    std
    mov si, 0x29
    mov di, 0x1F
    mov cx, 4
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsb
    xor edx, esi
    rol edx, 14
    xor edx, edi
    rol edx, 9
    cld
    mov al, 0
    out 0x92, al
    mov [es:esi+0xFFFFFFF9], cl
    mov al, 254
    out 0x92, al
    test [es:bp+di+0xFFA6], ecx
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 2
    mov al, 249
    out 0x92, al
    mov eax, [fs:dword 0xC]
    sub edx, eax
    rol edx, 14
    call sum
    mov eax, 0xCA00007F
    out 0xE4, eax
    mov eax, 0x6C585A9F
    call ini
    mov ebx, 0x5D
    mov esi, 0x2A5
    mov edi, 0x3C
    mov ebp, 0x33
    mov edx, 0x3FEF7F05
    mov ecx, 0x8EC7D425
    mov eax, 0xCFA6C945
    std
    mov di, 0x1B
    mov eax, [es:esi+ebp*1+0xFFFFFD60]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    scasb
    setz al
    sub edx, eax
    rol edx, 15
    cld
    mov al, 2
    out 0x92, al
    mov ecx, 0xFFFFFFE8
    btr [fs:ebx+esi*1+0xFFD06], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 5
    mov al, 0
    out 0x92, al
    movzx ecx, byte [es:0xC]
    xor edx, ecx
    rol edx, 7
    mov ecx, [es:ebp+0xFFFFFFDB]
    add edx, ecx
    rol edx, 13
    mov ax, [es:si+0xFD6F]
    add edx, eax
    rol edx, 11
    mov [es:bp+di+0xFFC2], cx
    or dword [es:bx+si+0xFD12], 0x4B
    call sum
    mov eax, 0xCA000080
    out 0xE4, eax
    mov eax, 0xD6A17768
    call ini
    mov ebx, 0x64
    mov esi, 0x329
    mov edi, 0x3F
    mov ebp, 0x1C
    mov edx, 0x800F4A0A
    mov ecx, 0x5F69F1DC
    mov eax, 0xC7DB109A
    nop
    nop
    mov ah, [fs:dword 0x2]
    mov al, 0
    out 0x92, al
    fld dword [es:bx+di+0xFF6D]
    fistp qword [es:bx+si+0xFC7B]
    mov di, 0xF
    mov cx, 13
    repne scasw
    setz al
    add edx, eax
    rol edx, 15
    xor edx, ecx
    rol edx, 10
    add edx, edi
    rol edx, 15
    push es
    les ax, [es:0x1C]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 14
    sub edx, eax
    rol edx, 13
    mov [fs:esi+esi*1+0xFF99F], ecx
    mov si, 0xFFCC
    mov di, 0xE
    mov cx, 13
    repne gs cmpsw
    setz al
    sub edx, eax
    rol edx, 6
    add edx, ecx
    rol edx, 6
    add edx, esi
    rol edx, 10
    add edx, edi
    rol edx, 6
    mov al, 2
    out 0x92, al
    cmp word [ds:bp+0x8], 0x59C8
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 15
    call sum
    mov eax, 0xCA000081
    out 0xE4, eax
    mov eax, 0x325C49CD
    call ini
    mov ebx, 0x13
    mov esi, 0x3E2
    mov edi, 0x1AB
    mov ebp, 0xD3
    mov edx, 0x2D268BFB
    mov ecx, 0x6FDC04C3
    mov eax, 0x2EA1E291
    mov al, 0
    out 0x92, al
    mov ecx, 0x11
    bt [fs:dword 0xFFFF0], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 14
    mov al, 2
    out 0x92, al
    mov ax, [gs:edi+edi*4+0xF79B]
    sub edx, eax
    rol edx, 8
    fild word [es:edi+edi*2+0xFFFFFAFF]
    mov al, 0
    out 0x92, al
    fstp dword [es:0x14]
    imul eax, [gs:si+0xFC16]
    xor edx, eax
    rol edx, 12
    mov al, 2
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8001
    mov al, 0
    out 0x92, al
    enter 4, 0
    mov eax, [bp+0]
    leave
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 2
    out 0x92, al
    push ecx
    push word 0x66DA
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    shld [fs:dword 0x10001D], cx, 2
    mov al, 0
    out 0x92, al
    mov cx, [bx+0x2A]
    xor edx, ecx
    rol edx, 11
    call sum
    mov eax, 0xCA000082
    out 0xE4, eax
    mov eax, 0xA555A6EA
    call ini
    mov ebx, 0x301
    mov esi, 0x5E
    mov edi, 0x67
    mov ebp, 0x11
    mov edx, 0x6CE6967B
    mov ecx, 0xC92AB7FE
    mov eax, 0x81FF3BD1
    mov al, 0
    out 0x92, al
    jmp short $+2
    push dword [fs:dword 0x2C]
    pop ecx
    add edx, ecx
    rol edx, 15
    mov [es:bx+0xFD02], eax
    fild dword [es:bx+0xFD2B]
    mov al, 2
    out 0x92, al
    fistp qword [es:0x6]
    call sum
    mov eax, 0xCA000083
    out 0xE4, eax
    mov eax, 0x57142116
    call ini
    mov ebx, 0x27
    mov esi, 0x37
    mov edi, 0x14
    mov ebp, 0x45
    mov edx, 0xD60CEE40
    mov ecx, 0x38B1FF7C
    mov eax, 0x464AA1F6
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    add dword [fs:ebp+0xFFFC8], ecx
    mov di, 0x11
    mov eax, [fs:dword 0x100030]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    stosb
    sub edx, esi
    rol edx, 6
    add edx, edi
    rol edx, 2
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    sub dword [fs:dword 0xFFFFA], ecx
    call sum
    mov eax, 0xCA000084
    out 0xE4, eax
    mov eax, 0xF19143E0
    call ini
    mov ebx, 0x1B
    mov esi, 0x10
    mov edi, 0x78
    mov ebp, 0x11
    mov edx, 0x8FC26928
    mov ecx, 0x4FFD5202
    mov eax, 0x19A5427D
    mov al, 0
    out 0x92, al
    nop
    nop
    mov [es:edi+0xFFFFFF98], ah
    mov [ds:bp+0x22], eax
    sub ecx, [ds:bp+0x6]
    add edx, ecx
    rol edx, 11
    mov al, [es:ebx+0xFFFFFFF4]
    call sum
    mov eax, 0xCA000085
    out 0xE4, eax
    mov eax, 0x4468DCD6
    call ini
    mov ebx, 0xA
    mov esi, 0x66
    mov edi, 0x1B
    mov ebp, 0x6E
    mov edx, 0xA26F631
    mov ecx, 0x9CB9036C
    mov eax, 0x9F847A1B
    mov al, 0
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x3D
    push ax
    pop ax
    add edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    cmp eax, ecx
    pushfw
    mov al, 0
    out 0x92, al
    pop ax
    enter 4, 0
    mov eax, [bp+0]
    leave
    push cx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    std
    mov si, 0x20
    mov cx, 9
    rep lodsw
    add edx, eax
    rol edx, 11
    cld
    mov al, 2
    out 0x92, al
    mov si, 0x1C
    mov di, 0xE
    mov cx, 6
    repe es cmpsb
    setz al
    add edx, eax
    rol edx, 13
    add edx, ecx
    rol edx, 12
    xor edx, esi
    rol edx, 6
    sub edx, edi
    rol edx, 5
    fild qword [fs:dword 0x10000A]
    fistp qword [es:bx+0x5]
    push dword [es:bp+0xFF9F]
    pop dword [es:ebx+ebx*2+0xFFFFFFF1]
    mov al, 0
    out 0x92, al
    fld qword [es:ebx+ebx*1+0xFFFFFFFE]
    fistp qword [es:bx+0xD]
    nop
    call sum
    mov eax, 0xCA000086
    out 0xE4, eax
    mov eax, 0x1C6F538D
    call ini
    mov ebx, 0x37B
    mov esi, 0x249
    mov edi, 0x14
    mov ebp, 0xD
    mov edx, 0x6AB30DA2
    mov ecx, 0x876033A2
    mov eax, 0x7BFDA7F
    mov al, 249
    out 0x92, al
    mov [es:bx+si+0xFA4E], al
    mov al, 2
    out 0x92, al
    mov [es:bx+di+0xFCA8], eax
    mov ch, [fs:dword 0x10000B]
    add edx, ecx
    rol edx, 2
    mov al, 0
    out 0x92, al
    mov si, 0x1F
    mov di, 0xA
    mov cx, 4
    rep es movsd
    fild dword [es:di+0xFFF2]
    fiadd dword [es:di+0xFFEE]
    fstp qword [fs:dword 0xA]
    mov al, 254
    out 0x92, al
    push ds
    lds ax, [fs:dword 0xFFFFA]
    mov cx, ds
    pop ds
    movzx ecx, cx
    add edx, ecx
    rol edx, 1
    xor edx, eax
    rol edx, 1
    mov eax, [0x1]
    add edx, eax
    rol edx, 10
    fild word [es:si+0xFFDA]
    fstp tword [fs:esi+esi*8+0xFFE79]
    call sum
    mov eax, 0xCA000087
    out 0xE4, eax
    mov eax, 0xC1EAF5A6
    call ini
    mov ebx, 0x3CD
    mov esi, 0x6E
    mov edi, 0x62
    mov ebp, 0x39
    mov edx, 0x6E249886
    mov ecx, 0xA64CD1F4
    mov eax, 0x7AA690E4
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    xor ecx, [es:0x3]
    sub edx, ecx
    rol edx, 8
    add dword [es:bx+si+0xFBC6], 0x16
    mov di, 0xB
    mov cx, 9
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosd
    push dword [fs:dword 0x100007]
    pop dword [ds:bp+di+0xFFC8]
    call sum
    mov eax, 0xCA000088
    out 0xE4, eax
    mov eax, 0x14F29926
    call ini
    mov ebx, 0x65
    mov esi, 0x396
    mov edi, 0x45
    mov ebp, 0x6F
    mov edx, 0x323E7460
    mov ecx, 0x2FC2574E
    mov eax, 0xE6C9A520
    mov al, 0
    out 0x92, al
    mov dword [es:si+0xFC85], 0x365C933B
    fild dword [es:bx+0xFFAE]
    fistp qword [es:bp+0xFFA1]
    mov al, 254
    out 0x92, al
    xor word [es:bp+di+0xFF50], 0x79
    sub dword [gs:di+0xFFB5], 0xE
    sub byte [es:si+0xFC78], al
    mov ax, [fs:dword 0x100001]
    sub edx, eax
    rol edx, 9
    mov ax, 0xFF00
    out 0x92, ax
    push ds
    lds ax, [0x1]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 9
    add edx, eax
    rol edx, 6
    mov ax, 0xFF02
    out 0x92, ax
    mov ecx, [fs:ebp+0xFFF90]
    xor edx, ecx
    rol edx, 7
    call sum
    mov eax, 0xCA000089
    out 0xE4, eax
    mov eax, 0x576DCECA
    call ini
    mov ebx, 0x4A
    mov esi, 0x66
    mov edi, 0x45
    mov ebp, 0x53
    mov edx, 0x35D3E415
    mov ecx, 0x39E45BE
    mov eax, 0x4A8DE735
    mov al, 0
    out 0x92, al
    std
    mov si, 0xFFF8
    mov di, 0xB
    gs movsd
    cld
    mov al, 2
    out 0x92, al
    mov eax, [es:bx+si+0xFFC4]
    add edx, eax
    rol edx, 6
    push word [es:bx+0xFFC4]
    pop word [es:0x22]
    xor ax, [es:0x36]
    add edx, eax
    rol edx, 6
    mov al, 0
    out 0x92, al
    mov si, 0x2
    mov di, 0x19
    mov cx, 2
    rep es movsw
    mov ecx, [es:di+0xFFF2]
    xor edx, ecx
    rol edx, 7
    mov al, 2
    out 0x92, al
    mov ax, [ds:bp+si+0xFFAD]
    xor edx, eax
    rol edx, 15
    call sum
    mov eax, 0xCA00008A
    out 0xE4, eax
    mov eax, 0xD919B03E
    call ini
    mov ebx, 0x372
    mov esi, 0x18C
    mov edi, 0xE5
    mov ebp, 0x18
    mov edx, 0xF17A9E15
    mov ecx, 0x84BFC5F7
    mov eax, 0xC04723EE
    mov al, 0
    out 0x92, al
    push word [es:esi+0xFFFFFE7C]
    pop cx
    add edx, ecx
    rol edx, 6
    mov di, 0x33
    mov eax, [fs:edi+0xFFFEC]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    stosb
    mov [es:edi+0xFFFFFFD3], cx
    or eax, eax
    setz byte [fs:edi+0xFFFC0]
    mov [es:0x11], ah
    mov al, 0
    out 0x92, al
    mov cx, [fs:esi+0xFFFFFE81]
    mov ecx, 0x41
    btc [di+0x2], cx
    sbb eax, eax
    add edx, eax
    rol edx, 10
    mov al, 2
    out 0x92, al
    std
    mov si, 0x14
    mov di, 0x26
    mov cx, 3
    rep es movsd
    add edx, esi
    rol edx, 15
    add edx, edi
    rol edx, 7
    cld
    call sum
    mov eax, 0xCA00008B
    out 0xE4, eax
    mov eax, 0xF29FAAD7
    call ini
    mov ebx, 0x21
    mov esi, 0x6C
    mov edi, 0xE
    mov ebp, 0x1A1
    mov edx, 0x2EF9F2C3
    mov ecx, 0xB7C85D8E
    mov eax, 0xC3DB3FFB
    mov al, 0
    out 0x92, al
    jmp short $+2
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    fld qword [es:ebx+ebp*8+0xFFFFF2EE]
    fistp qword [es:ebx+edi*4+0xFFFFFFBE]
    fild dword [fs:edi+ebp*4+0xFF966]
    fstp tword [es:0x1C]
    or ax, [es:di+0x11]
    add edx, eax
    rol edx, 11
    mov eax, [es:di+0xE]
    sub edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA00008C
    out 0xE4, eax
    mov eax, 0x0039B8D7
    call ini
    mov ebx, 0x58
    mov esi, 0x36
    mov edi, 0x159
    mov ebp, 0x1
    mov edx, 0x76C30416
    mov ecx, 0x3BA20141
    mov eax, 0xE09720D4
    mov al, 0
    out 0x92, al
    mov [gs:bx+0xFF99], ecx
    mov si, 0x30
    mov di, 0x22
    mov cx, 7
    rep es movsd
    mov [es:0x4], ecx
    mov al, 254
    out 0x92, al
    std
    mov si, 0x4C
    mov di, 0x38
    mov cx, 10
    rep es movsd
    add edx, esi
    rol edx, 15
    add edx, edi
    rol edx, 6
    cld
    rol word [es:ebp+0x1A], 7
    push word [es:bp+0x6]
    pop cx
    xor edx, ecx
    rol edx, 12
    wbinvd
    call sum
    mov eax, 0xCA00008D
    out 0xE4, eax
    mov eax, 0x2A50C29B
    call ini
    mov ebx, 0x5D
    mov esi, 0x169
    mov edi, 0xC
    mov ebp, 0x51
    mov edx, 0xCE569234
    mov ecx, 0x6ECE5BD2
    mov eax, 0x571273E0
    mov al, 0
    out 0x92, al
    or eax, eax
    setnz byte [es:si+0xFE9E]
    mov al, 2
    out 0x92, al
    push gs
    lgs eax, [ds:bp+0xFFC4]
    mov cx, gs
    pop gs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 7
    sub edx, eax
    rol edx, 14
    mov ecx, [es:bx+0xFFA6]
    sub edx, ecx
    rol edx, 1
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    enter 4, 0
    mov eax, [bp+0]
    leave
    call Lc23
    jmp short Lc23_
Lc23:
    mov eax, ecx
    ret
Lc23_:
    mov al, 0
    out 0x92, al
    push ax
    cmp eax, ecx
    pushfw
    push ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00008E
    out 0xE4, eax
    mov eax, 0xDC0ADB51
    call ini
    mov ebx, 0xC
    mov esi, 0x12B
    mov edi, 0x74
    mov ebp, 0x273
    mov edx, 0x5E4B5707
    mov ecx, 0x33FF2F98
    mov eax, 0x1FE9C1B1
    mov di, 0x1A
    mov cx, 18
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosb
    fild dword [fs:dword 0x10000A]
    fstp tword [es:di+0xFFED]
    mov al, 254
    out 0x92, al
    xadd [es:0x9], eax
    add edx, eax
    rol edx, 12
    movzx eax, word [es:ebx+edi*4+0xFFFFFF8E]
    xor edx, eax
    rol edx, 12
    call sum
    mov eax, 0xCA00008F
    out 0xE4, eax
    mov eax, 0xDE13E32F
    call ini
    mov ebx, 0x24
    mov esi, 0x69
    mov edi, 0x1B9
    mov ebp, 0x3A
    mov edx, 0x2E65D338
    mov ecx, 0x78A0C3AD
    mov eax, 0xDEBCF0C4
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov eax, [es:si+0xFFA9]
    sub edx, eax
    rol edx, 11
    nop
    mov si, 0x5
    mov di, 0x38
    mov cx, 4
    rep es movsd
    mov eax, [es:bp+0xFFDF]
    mov al, 0
    out 0x92, al
    mov [0x17], cx
    call sum
    mov eax, 0xCA000090
    out 0xE4, eax
    mov eax, 0x764E88E4
    call ini
    mov ebx, 0x13
    mov esi, 0x69
    mov edi, 0x10
    mov ebp, 0x33
    mov edx, 0xC4CC406F
    mov ecx, 0xC2A93CFA
    mov eax, 0xEE963BEA
    mov al, 0
    out 0x92, al
    fild dword [es:bx+di+0xFFF6]
    fiadd dword [es:0xE]
    fistp qword [es:esi+ebp*8+0xFFFFFE0F]
    mov al, 2
    out 0x92, al
    push es
    les eax, [fs:ebp+0xFFFE7]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 11
    add edx, eax
    rol edx, 2
    mov ah, [fs:ebp+0xFFFD6]
    sub edx, eax
    rol edx, 5
    xor word [es:bx+di+0xFFF7], 0x3F
    ror word [fs:dword 0xD], 1
    call sum
    mov eax, 0xCA000091
    out 0xE4, eax
    mov eax, 0xF20B2F06
    call ini
    mov ebx, 0x73
    mov esi, 0x68
    mov edi, 0x84
    mov ebp, 0x47
    mov edx, 0xFCD3322E
    mov ecx, 0x4E3807B5
    mov eax, 0x40862155
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    shld [es:bx+si+0xFF2E], ecx, 6
    mov al, 2
    out 0x92, al
    shrd [gs:di+0xFF6E], cx, 2
    mov si, 0x24
    mov di, 0x1F
    mov cx, 5
    repne es cmpsd
    setz al
    add edx, eax
    rol edx, 13
    xor edx, ecx
    rol edx, 11
    sub edx, esi
    rol edx, 3
    sub edx, edi
    rol edx, 11
    push word [es:ebp+0xFFFFFFCB]
    pop word [es:bx+0xFFBA]
    mov al, 0
    out 0x92, al
    neg dword [fs:ebx+ebx*4+0xFFDBC]
    mov eax, [0x26]
    xor edx, eax
    rol edx, 14
    mov ecx, [es:bp+0xFFBB]
    xor edx, ecx
    rol edx, 2
    mov al, 254
    out 0x92, al
    mov ecx, [es:ebp+0xFFFFFFF1]
    sub edx, ecx
    rol edx, 10
    call sum
    mov eax, 0xCA000092
    out 0xE4, eax
    mov eax, 0xCCF26B65
    call ini
    mov ebx, 0x67
    mov esi, 0x62
    mov edi, 0x3B6
    mov ebp, 0x49
    mov edx, 0x9C5F63EA
    mov ecx, 0xCE48C092
    mov eax, 0x3EEC4A9C
    mov al, 0
    out 0x92, al
    sub dword [es:bx+di+0xFC2E], 0x7F
    mov al, 2
    out 0x92, al
    push dword [es:bx+si+0xFF40]
    pop dword [es:0x15]
    xor ecx, [es:ebx+0xFFFFFFB0]
    xor edx, ecx
    rol edx, 10
    call sum
    mov eax, 0xCA000093
    out 0xE4, eax
    mov eax, 0x7BC18B03
    call ini
    mov ebx, 0x3C3
    mov esi, 0x1
    mov edi, 0x2F2
    mov ebp, 0x2D
    mov edx, 0x2F539600
    mov ecx, 0xD24E38BB
    mov eax, 0x3A3725EE
    std
    mov si, 0x3
    mov cx, 0
    rep lodsd
    cld
    mov eax, [gs:si+0xFFF6]
    add edx, eax
    rol edx, 1
    sub eax, [es:bp+0xFFD9]
    add edx, eax
    rol edx, 7
    mov al, 249
    out 0x92, al
    and dword [fs:dword 0x11], 0x30
    mov al, 2
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    cmp eax, ecx
    pushfw
    call Lc24
    jmp short Lc24_
Lc24:
    ret
Lc24_:
    push word 0x8278
    pushaw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    std
    mov si, 0xFFF5
    mov di, 0x0
    gs movsd
    sub edx, esi
    rol edx, 2
    add edx, edi
    rol edx, 4
    cld
    mov al, 0
    out 0x92, al
    push dword [es:ebx+0xFFFFFC4C]
    pop eax
    sub edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA000094
    out 0xE4, eax
    mov eax, 0x66C5CFC9
    call ini
    mov ebx, 0x59
    mov esi, 0x33E
    mov edi, 0x7C
    mov ebp, 0x2A
    mov edx, 0x3F7DD5D8
    mov ecx, 0xA5E75F25
    mov eax, 0xDA5AB56E
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    mov [ds:bp+0xFFFB], ecx
    and dword [es:bx+0xFFBE], 0x72
    mov al, 2
    out 0x92, al
    push gs
    lgs ax, [fs:dword 0xFFFF2]
    mov cx, gs
    pop gs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 10
    sub edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA000095
    out 0xE4, eax
    mov eax, 0x95807A91
    call ini
    mov ebx, 0x74
    mov esi, 0x20
    mov edi, 0x183
    mov ebp, 0x39
    mov edx, 0x457A7B39
    mov ecx, 0xDFC7B4E3
    mov eax, 0x2F2306E7
    nop
    nop
    mov ax, 0xFF02
    out 0x92, ax
    or dword [es:edi+ebx*2+0xFFFFFDBA], eax
    mov al, 0
    out 0x92, al
    mov di, 0x10
    mov cx, 3
    rep stosd
    mov [es:bx+0xFFAC], ecx
    call sum
    mov eax, 0xCA000096
    out 0xE4, eax
    mov eax, 0xC625ABA5
    call ini
    mov ebx, 0x3CE
    mov esi, 0x3A8
    mov edi, 0x1A
    mov ebp, 0x62
    mov edx, 0x387019E7
    mov ecx, 0xF59F5782
    mov eax, 0xD85AD0E3
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    fld qword [es:0x12]
    mov al, 0
    out 0x92, al
    fistp qword [es:si+0xFC69]
    cmp word [gs:0xFFF2], 0xE38
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 3
    xor dword [ds:esi+esi*2+0xFFFFF51F], ecx
    call sum
    mov eax, 0xCA000097
    out 0xE4, eax
    mov eax, 0x2F216EDE
    call ini
    mov ebx, 0x55
    mov esi, 0x21
    mov edi, 0x72
    mov ebp, 0x6C
    mov edx, 0xF04DD024
    mov ecx, 0xE02405FF
    mov eax, 0xD1F42C48
    mov al, 0
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    mov eax, [fs:edi+0xFFF90]
    add edx, eax
    rol edx, 1
    mov al, 249
    out 0x92, al
    shrd [fs:edi+0xFFFFFFBA], cx, 10
    mov al, 2
    out 0x92, al
    push word [es:di+0xFFA2]
    pop word [es:bp+si+0xFF7C]
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8019
    cmp eax, ecx
    pushfw
    push dword 0x708ECA64
    pop ecx
    add edx, ecx
    rol edx, 4
    pop cx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ecx, [0x22]
    add edx, ecx
    rol edx, 6
    xor dword [es:si+0xFFE7], eax
    call sum
    mov eax, 0xCA000098
    out 0xE4, eax
    mov eax, 0x5731D31C
    call ini
    mov ebx, 0x18
    mov esi, 0x10
    mov edi, 0x74
    mov ebp, 0x260
    mov edx, 0x7DDCEB26
    mov ecx, 0xE51642B2
    mov eax, 0xF545924
    mov ax, 0xFF00
    out 0x92, ax
    mov si, 0x1
    mov di, 0x1E
    mov cx, 12
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsb
    mov al, 0
    out 0x92, al
    std
    mov si, 0x1C
    mov di, 0x28
    mov cx, 15
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repne es cmpsw
    setz al
    sub edx, eax
    rol edx, 14
    sub edx, ecx
    rol edx, 4
    sub edx, esi
    rol edx, 12
    sub edx, edi
    rol edx, 8
    cld
    mov ecx, 0xFFFFFFB4
    bt [fs:dword 0x100004], cx
    sbb eax, eax
    add edx, eax
    rol edx, 7
    mov ecx, [gs:ebp+ebp*2+0xF8DA]
    sub edx, ecx
    rol edx, 3
    mov ecx, [es:0x1C]
    xor edx, ecx
    rol edx, 6
    wbinvd
    push word [es:bx+0x2]
    pop ax
    sub edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA000099
    out 0xE4, eax
    mov eax, 0xD57DD55A
    call ini
    mov ebx, 0x3E0
    mov esi, 0x4B
    mov edi, 0x4C
    mov ebp, 0x5D
    mov edx, 0x7C37BBD1
    mov ecx, 0xCFDFC673
    mov eax, 0x992AB69B
    mov al, 2
    out 0x92, al
    fild qword [es:bx+0xFC2F]
    fistp qword [es:bp+si+0xFF71]
    std
    mov di, 0x14
    mov cx, 0
    mov eax, [es:0x10]
    repe scasd
    setz al
    xor edx, eax
    rol edx, 5
    xor edx, ecx
    rol edx, 10
    sub edx, edi
    rol edx, 9
    cld
    mov [fs:ebx+0xFFFFFC21], ecx
    mov si, 0x2F
    mov cx, 6
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep es lodsb
    sub edx, eax
    rol edx, 13
    lock cmpxchg [es:bp+0xFFE9], cx
    sub edx, eax
    rol edx, 2
    call sum
    mov eax, 0xCA00009A
    out 0xE4, eax
    mov eax, 0xA17EB521
    call ini
    mov ebx, 0x128
    mov esi, 0x14C
    mov edi, 0x11
    mov ebp, 0x5C
    mov edx, 0x6342C82A
    mov ecx, 0xE4F5C751
    mov eax, 0xF0638E08
    mov al, 249
    out 0x92, al
    fld dword [es:bx+si+0xFD94]
    fistp qword [es:ebx+0xFFFFFF06]
    mov [es:edi+0x0], eax
    mov eax, [es:bp+0xFFBA]
    add edx, eax
    rol edx, 15
    mov [fs:dword 0x10000C], ecx
    mov ax, [es:bp+0xFFA8]
    add edx, eax
    rol edx, 13
    call sum
    mov eax, 0xCA00009B
    out 0xE4, eax
    mov eax, 0xD8A1B227
    call ini
    mov ebx, 0x1A
    mov esi, 0x5F
    mov edi, 0x1D
    mov ebp, 0x64
    mov edx, 0x59CE3BF2
    mov ecx, 0xB479A01F
    mov eax, 0x25109F97
    mov al, 0
    out 0x92, al
    lock not byte [es:0x14]
    std
    mov di, 0xE
    mov cx, 3
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repe scasw
    setz al
    add edx, eax
    rol edx, 5
    add edx, ecx
    rol edx, 7
    sub edx, edi
    rol edx, 7
    cld
    mov di, 0x29
    mov cx, 18
    mov eax, [es:0xA]
    rep stosw
    mov ax, 0xFF02
    out 0x92, ax
    mov al, [fs:dword 0xFFFF8]
    add edx, eax
    rol edx, 4
    mov al, 0
    out 0x92, al
    fild dword [es:bx+si+0xFFAD]
    fbstp tword [es:bx+si+0xFF92]
    dec word [es:esi+ebp*1+0xFFFFFF4C]
    mov [fs:esi+0xFFFA6], eax
    call sum
    mov eax, 0xCA00009C
    out 0xE4, eax
    mov eax, 0x36E0C5A2
    call ini
    mov ebx, 0x33
    mov esi, 0x39C
    mov edi, 0x38
    mov ebp, 0x5
    mov edx, 0x7DBA7997
    mov ecx, 0xC5FC584D
    mov eax, 0x7570AD83
    mov al, 0
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    mov ax, 0
    mov ss, ax
    mov sp, 0x3D
    push ecx
    pop dword [es:bx+di+0xFFB2]
    mov al, 0
    out 0x92, al
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    or dword [es:di+0xFFCA], eax
    mov eax, [bx+0x9]
    xor edx, eax
    rol edx, 4
    nop
    nop
    nop
    call sum
    mov eax, 0xCA00009D
    out 0xE4, eax
    mov eax, 0x0216808C
    call ini
    mov ebx, 0x2EB
    mov esi, 0x15
    mov edi, 0x66
    mov ebp, 0x62
    mov edx, 0x538A111B
    mov ecx, 0xAF56CC52
    mov eax, 0x737380CB
    mov ecx, [gs:edi+edi*8+0xFC63]
    xor edx, ecx
    rol edx, 12
    sub cx, [es:0x18]
    sub edx, ecx
    rol edx, 3
    fld qword [es:edi+ebx*2+0xFFFFF9CB]
    fstp dword [0x2C]
    add dword [es:bp+0xFFA0], 0x69
    mov al, 249
    out 0x92, al
    and eax, [es:bx+0xFD2D]
    xor edx, eax
    rol edx, 2
    mov al, 2
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    enter 4, 0
    mov eax, [bp+0]
    leave
    call Lc25
    jmp short Lc25_
Lc25:
    mov eax, ecx
    ret
Lc25_:
    call Lc26
    jmp short Lc26_
Lc26:
    ret
Lc26_:
    call Lc27
    jmp short Lc27_
Lc27:
    ret
Lc27_:
    push eax
    mov al, 0
    out 0x92, al
    push word 0xE6F2
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ecx, [es:bp+si+0xFFA3]
    add edx, ecx
    rol edx, 6
    call sum
    mov eax, 0xCA00009E
    out 0xE4, eax
    mov eax, 0xCC8107BB
    call ini
    mov ebx, 0x65
    mov esi, 0x163
    mov edi, 0x1C
    mov ebp, 0x2C
    mov edx, 0x3EDF8A1E
    mov ecx, 0x8C3F030B
    mov eax, 0x1FEB1135
    mov al, 249
    out 0x92, al
    mov [fs:dword 0x100003], cl
    mov eax, [di+0x1]
    xor edx, eax
    rol edx, 12
    mov ax, 0xFF02
    out 0x92, ax
    std
    mov di, 0x14
    mov cx, 4
    rep stosw
    cld
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push eax
    mov al, 0
    out 0x92, al
    call Lc28
    jmp short Lc28_
Lc28:
    nop
    ret
Lc28_:
    pop ecx
    sub edx, ecx
    rol edx, 5
    cmp eax, ecx
    pushfd
    pushaw
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    push word [fs:dword 0x100030]
    pop word [es:bx+di+0xFFAB]
    or dword [es:si+0xFEB0], ecx
    call sum
    mov eax, 0xCA00009F
    out 0xE4, eax
    mov eax, 0x198A3087
    call ini
    mov ebx, 0x4D
    mov esi, 0x1A
    mov edi, 0x67
    mov ebp, 0x199
    mov edx, 0x63B6E57E
    mov ecx, 0x1F4D4E17
    mov eax, 0x4850611E
    wbinvd
    mov ax, [es:ebx+edi*4+0xFFFFFE54]
    xor edx, eax
    rol edx, 6
    mov al, 249
    out 0x92, al
    mov dword [es:bp+si+0xFE67], 0x25FCFAE1
    fild qword [gs:bx+di+0xFF3F]
    fistp qword [es:0x20]
    mov al, 2
    out 0x92, al
    mov [es:bx+0xFFC4], eax
    mov al, 0
    out 0x92, al
    xadd [fs:dword 0x10001C], ax
    add edx, eax
    rol edx, 12
    call sum
    mov eax, 0xCA0000A0
    out 0xE4, eax
    mov eax, 0xF77DA559
    call ini
    mov ebx, 0x14
    mov esi, 0x77
    mov edi, 0x49
    mov ebp, 0x7E
    mov edx, 0x93DBB270
    mov ecx, 0xC77593CC
    mov eax, 0xAAFA6199
    mov al, 0
    out 0x92, al
    fld qword [es:0x8]
    mov al, 2
    out 0x92, al
    fistp qword [fs:dword 0xFFFF8]
    push ds
    lds ax, [fs:esi+0xFFFFFFBF]
    mov cx, ds
    pop ds
    movzx ecx, cx
    add edx, ecx
    rol edx, 8
    add edx, eax
    rol edx, 11
    mov eax, [fs:ebp+ebp*2+0xFFE83]
    xor edx, eax
    rol edx, 15
    call sum
    mov eax, 0xCA0000A1
    out 0xE4, eax
    mov eax, 0x4F1D78AE
    call ini
    mov ebx, 0x6B
    mov esi, 0x0
    mov edi, 0x5B
    mov ebp, 0x70
    mov edx, 0x50042F89
    mov ecx, 0x4608C162
    mov eax, 0x8AE2FDC1
    mov al, 0
    out 0x92, al
    mov eax, [es:si+0x15]
    xor edx, eax
    rol edx, 14
    mov al, 2
    out 0x92, al
    fild dword [es:si+0x14]
    mov ax, 0xFF00
    out 0x92, ax
    fistp qword [es:ebx+0xFFFFFFB8]
    mov al, 0
    out 0x92, al
    std
    mov di, 0x37
    mov cx, 11
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repne scasw
    setz al
    sub edx, eax
    rol edx, 13
    add edx, ecx
    rol edx, 7
    xor edx, edi
    rol edx, 2
    cld
    call sum
    mov eax, 0xCA0000A2
    out 0xE4, eax
    mov eax, 0xECA47371
    call ini
    mov ebx, 0x184
    mov esi, 0x34A
    mov edi, 0x77
    mov ebp, 0x27
    mov edx, 0x5B9ED802
    mov ecx, 0x72F0558E
    mov eax, 0x92D2E971
    mov al, 0
    out 0x92, al
    mov al, 254
    out 0x92, al
    mov ecx, 0xFFFFFFFF
    btr [es:0x1D], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 8
    shr word [es:bx+0xFE7E], 4
    mov [fs:edi+ebp*1+0xFFF62], ax
    mov ax, 0xFF00
    out 0x92, ax
    mov ax, [fs:esi+0xFFCA8]
    sub edx, eax
    rol edx, 2
    mov al, 2
    out 0x92, al
    mov [es:esi+0xFFFFFCBA], eax
    mov al, 0
    out 0x92, al
    mov di, 0xB
    mov cx, 15
    mov eax, [ds:bp+si+0xFCBC]
    rep stosw
    call sum
    mov eax, 0xCA0000A3
    out 0xE4, eax
    mov eax, 0x05F8EEC7
    call ini
    mov ebx, 0xF
    mov esi, 0x5B
    mov edi, 0x136
    mov ebp, 0x69
    mov edx, 0xE2BC0E33
    mov ecx, 0x3E628922
    mov eax, 0xECFA5103
    mov ax, 0xFF02
    out 0x92, ax
    std
    mov si, 0xFFE7
    mov di, 0x4D
    mov cx, 38
    rep gs movsb
    add edx, esi
    rol edx, 2
    xor edx, edi
    rol edx, 10
    cld
    mov [es:0x7], ecx
    mov al, 249
    out 0x92, al
    mov ecx, 0x5
    btc [fs:edi+ebp*8+0xFFC97], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 4
    mov al, 2
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8013
    call Lc29
    jmp short Lc29_
Lc29:
    ret
Lc29_:
    push word [es:si+0x46]
    mov al, 0
    out 0x92, al
    push dword 0xC560F373
    mov al, 2
    out 0x92, al
    push word 0x61F4
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA0000A4
    out 0xE4, eax
    mov eax, 0x018472B3
    call ini
    mov ebx, 0x0
    mov esi, 0x38
    mov edi, 0x1A
    mov ebp, 0x4F
    mov edx, 0xC2F54EBE
    mov ecx, 0x91B3E277
    mov eax, 0x76DCAA91
    mov al, 249
    out 0x92, al
    nop
    fild qword [es:ebp+0xFFFFFFCC]
    mov al, 2
    out 0x92, al
    fistp qword [es:bp+0xFFB8]
    push es
    les eax, [es:edi+edi*1+0xFFFFFFDC]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 15
    sub edx, eax
    rol edx, 3
    mov ax, 0xFF00
    out 0x92, ax
    imul ecx, [es:edi+0xFFFFFFF2]
    xor edx, ecx
    rol edx, 5
    or eax, eax
    setnz byte [es:di+0x4]
    imul eax, [ds:esi+ebp*4+0xFFFFFEA8]
    xor edx, eax
    rol edx, 6
    rol byte [es:0x13], 1
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push ecx
    mov al, 2
    out 0x92, al
    pop ecx
    xor edx, ecx
    rol edx, 7
    push word [es:bx+di+0xFFEF]
    mov al, 0
    out 0x92, al
    pop ax
    xor edx, eax
    rol edx, 13
    push word 0x6457
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA0000A5
    out 0xE4, eax
    mov eax, 0x363BED0B
    call ini
    mov ebx, 0x20D
    mov esi, 0x61
    mov edi, 0x3CC
    mov ebp, 0x7D
    mov edx, 0x74E76F4E
    mov ecx, 0xC980E503
    mov eax, 0x6E1B80EF
    mov al, 0
    out 0x92, al
    fld qword [fs:ebp+0xFFF7F]
    mov al, 0
    out 0x92, al
    fistp qword [es:0x1A]
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push ecx
    pop eax
    add edx, eax
    rol edx, 1
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    nop
    mov al, 2
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8005
    push dword 0xE026FCE5
    pop ecx
    xor edx, ecx
    rol edx, 7
    push cx
    push word 0x1B4D
    pop ax
    add edx, eax
    rol edx, 4
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov di, 0x2
    mov cx, 5
    mov eax, [es:bp+0xFF92]
    rep stosd
    mov [es:si+0xFFAC], ax
    call sum
    mov eax, 0xCA0000A6
    out 0xE4, eax
    mov eax, 0x181D1F7D
    call ini
    mov ebx, 0x2D7
    mov esi, 0x3E
    mov edi, 0xE
    mov ebp, 0xDA
    mov edx, 0xE18BA01E
    mov ecx, 0x7630B921
    mov eax, 0xBB1070BA
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    lock and byte [ds:bp+di+0xFF4A], 0x76
    mov cl, [gs:bp+0xFF17]
    mov si, 0x12
    mov di, 0x1D
    mov cx, 7
    repe es cmpsd
    setz al
    add edx, eax
    rol edx, 8
    xor edx, ecx
    rol edx, 5
    xor edx, esi
    rol edx, 15
    add edx, edi
    rol edx, 5
    call sum
    mov eax, 0xCA0000A7
    out 0xE4, eax
    mov eax, 0xA67C1D32
    call ini
    mov ebx, 0x256
    mov esi, 0x54
    mov edi, 0x5A
    mov ebp, 0x30
    mov edx, 0xBDF10105
    mov ecx, 0x84E45F32
    mov eax, 0x30479D5B
    mov al, 0
    out 0x92, al
    mov [fs:dword 0x100009], al
    mov al, 2
    out 0x92, al
    mov [es:0x8], ax
    mov al, 0
    out 0x92, al
    and word [es:bx+si+0xFD60], ax
    mov al, 2
    out 0x92, al
    mov byte [ds:bp+0xFFEB], 0x66
    mov al, 254
    out 0x92, al
    mov eax, [es:si+0xFFCC]
    call sum
    mov eax, 0xCA0000A8
    out 0xE4, eax
    mov eax, 0xCC3B6799
    call ini
    mov ebx, 0x22D
    mov esi, 0x50
    mov edi, 0x5B
    mov ebp, 0x5B
    mov edx, 0xA1A98A54
    mov ecx, 0x51CB3C23
    mov eax, 0x4C6CDC18
    mov al, 0
    out 0x92, al
    mov ecx, 0xFFFFFFB8
    bts [es:si+0xFFFD], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 9
    sub ah, [fs:dword 0x100004]
    sub edx, eax
    rol edx, 3
    mov di, 0xD
    mov cx, 25
    mov eax, [fs:edi+0x10001B]
    repe scasb
    setz al
    sub edx, eax
    rol edx, 2
    xor edx, ecx
    rol edx, 13
    sub edx, edi
    rol edx, 14
    add word [fs:dword 0xFFFF4], ax
    call sum
    mov eax, 0xCA0000A9
    out 0xE4, eax
    mov eax, 0x461B4A8F
    call ini
    mov ebx, 0x26F
    mov esi, 0x27
    mov edi, 0x15
    mov ebp, 0x68
    mov edx, 0x49E7C1D0
    mov ecx, 0xC0001A6B
    mov eax, 0x22780C52
    mov al, 0
    out 0x92, al
    mov dword [es:bp+di+0xFFAD], 0x88362BC7
    sub ch, [es:bp+di+0xFF9D]
    sub edx, ecx
    rol edx, 4
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x30
    mov al, 2
    out 0x92, al
    call Lc30
    jmp short Lc30_
Lc30:
    ret
Lc30_:
    call Lc31
    jmp short Lc31_
Lc31:
    nop
    ret
Lc31_:
    pushaw
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    enter 4, 0
    mov eax, [bp+0]
    leave
    cmp eax, ecx
    pushfd
    pushaw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    fild qword [fs:dword 0x100009]
    fstp dword [es:bp+0xFFAB]
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    cmp eax, ecx
    pushfd
    pop eax
    push word 0x59E8
    mov al, 2
    out 0x92, al
    pop word [gs:bp+si+0xFF6E]
    push word [fs:dword 0xFFFFD]
    mov al, 0
    out 0x92, al
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    shld [es:di+0x5], ecx, 4
    call sum
    mov eax, 0xCA0000AA
    out 0xE4, eax
    mov eax, 0x174D2325
    call ini
    mov ebx, 0x1D2
    mov esi, 0x48
    mov edi, 0x3B
    mov ebp, 0x35
    mov edx, 0xE4DBB05D
    mov ecx, 0x59FB3A1D
    mov eax, 0xBC838E6D
    mov [es:0x11], eax
    mov al, 0
    out 0x92, al
    or eax, eax
    setz byte [es:si+0xFFD6]
    mov al, 2
    out 0x92, al
    fild qword [ds:ebp+0xFFFFFFE4]
    fistp qword [es:0xE]
    mov al, 0
    out 0x92, al
    xchg [es:si+0xFFF3], ax
    xor edx, eax
    rol edx, 10
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x22
    call Lc32
    jmp short Lc32_
Lc32:
    ret
Lc32_:
    pushad
    mov al, 2
    out 0x92, al
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov byte [fs:esi+ebx*1+0xFFE08], 0xCD
    mov ax, 0xFF00
    out 0x92, ax
    std
    mov si, 0x1C
    es lodsd
    sub edx, eax
    rol edx, 12
    xor edx, esi
    rol edx, 14
    xor edx, edi
    rol edx, 9
    cld
    call sum
    mov eax, 0xCA0000AB
    out 0xE4, eax
    mov eax, 0x5CCBDE25
    call ini
    mov ebx, 0x42
    mov esi, 0x5E
    mov edi, 0x70
    mov ebp, 0x22
    mov edx, 0x95015EAF
    mov ecx, 0xB7C18298
    mov eax, 0x72C7F336
    mov al, 249
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov eax, [es:bp+0xFFED]
    add edx, eax
    rol edx, 9
    fld qword [fs:ebp+edi*1+0xFFF76]
    fistp qword [es:si+0xFFB1]
    mov ax, [es:bp+si+0xFF95]
    sub edx, eax
    rol edx, 9
    std
    mov di, 0x49
    mov cx, 37
    rep stosb
    xor edx, esi
    rol edx, 6
    xor edx, edi
    rol edx, 12
    cld
    mov al, 0
    out 0x92, al
    mov ax, [fs:dword 0xFFFFB]
    sub edx, eax
    rol edx, 13
    call sum
    mov eax, 0xCA0000AC
    out 0xE4, eax
    mov eax, 0x268BFDF5
    call ini
    mov ebx, 0x1D
    mov esi, 0x4A
    mov edi, 0x2FF
    mov ebp, 0x40
    mov edx, 0xC790D7C8
    mov ecx, 0xA08B27D3
    mov eax, 0xFB2D9FD4
    mov al, 0
    out 0x92, al
    mov ecx, 0x2D
    btr [es:di+0xFD20], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 12
    mov al, 2
    out 0x92, al
    push dword [es:bp+di+0xFCCB]
    pop eax
    xor edx, eax
    rol edx, 14
    mov al, 0
    out 0x92, al
    lock neg dword [fs:dword 0xFFFF8]
    mov di, 0x22
    mov cx, 7
    rep stosd
    add edx, esi
    rol edx, 11
    xor edx, edi
    rol edx, 9
    call sum
    mov eax, 0xCA0000AD
    out 0xE4, eax
    mov eax, 0x22202EC5
    call ini
    mov ebx, 0x36
    mov esi, 0x60
    mov edi, 0x142
    mov ebp, 0x7D
    mov edx, 0x76F325D4
    mov ecx, 0x470272F9
    mov eax, 0x884D9A3D
    mov al, 0
    out 0x92, al
    xor eax, [fs:esi+0xFFFFFFD2]
    add edx, eax
    rol edx, 15
    mov al, 254
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x800E
    mov al, 0
    out 0x92, al
    call Lc33
    jmp short Lc33_
Lc33:
    nop
    ret
Lc33_:
    pushad
    pushad
    push dword [fs:ebp+esi*1+0xFFF32]
    mov al, 254
    out 0x92, al
    push dword [es:bx+0xFFDA]
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov eax, [es:bp+si+0xFF3C]
    xor edx, eax
    rol edx, 12
    call sum
    mov eax, 0xCA0000AE
    out 0xE4, eax
    mov eax, 0x6CB866A4
    call ini
    mov ebx, 0x1E7
    mov esi, 0x56
    mov edi, 0x37F
    mov ebp, 0x13
    mov edx, 0x26C2237D
    mov ecx, 0xCFB1C238
    mov eax, 0xF83559F2
    mov al, 0
    out 0x92, al
    mov ecx, 0x0
    bts [fs:ebp+0xFFFF1], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 3
    mov si, 0x29
    mov di, 0x14
    mov cx, 0
    rep movsb
    add edx, esi
    rol edx, 6
    sub edx, edi
    rol edx, 6
    lock and word [fs:dword 0xFFFFA], 0x63
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push word 0x26D3
    push cx
    cmp eax, ecx
    pushfd
    push word [fs:edi+ebx*2+0xFFC2E]
    pop word [es:bp+0xFFF9]
    mov al, 2
    out 0x92, al
    pop eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, 0xFF00
    out 0x92, ax
    mov ecx, [fs:esi+esi*8+0xFFE87]
    add edx, ecx
    rol edx, 13
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8005
    push ax
    cmp eax, ecx
    pushfd
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    push word [es:bx+di+0xFE0A]
    pop ax
    add edx, eax
    rol edx, 1
    call sum
    mov eax, 0xCA0000AF
    out 0xE4, eax
    mov eax, 0x15D2E1C9
    call ini
    mov ebx, 0x50
    mov esi, 0x4E
    mov edi, 0x178
    mov ebp, 0x7
    mov edx, 0x41FBC3DB
    mov ecx, 0xE7C47D1E
    mov eax, 0x4684CC6C
    mov [es:0x1E], al
    mov ax, 0xFF00
    out 0x92, ax
    mov [es:ebx+0xFFFFFFC5], ecx
    push dword [es:0x1C]
    pop ecx
    xor edx, ecx
    rol edx, 6
    mov word [es:0x1B], 0x8B1B
    xor eax, [gs:di+0xFE82]
    sub edx, eax
    rol edx, 10
    call sum
    mov eax, 0xCA0000B0
    out 0xE4, eax
    mov eax, 0x8DF60803
    call ini
    mov ebx, 0x2F
    mov esi, 0x3B0
    mov edi, 0x1C
    mov ebp, 0x52
    mov edx, 0x1503437B
    mov ecx, 0xCC573861
    mov eax, 0x82610406
    xchg [bx+di+0xFFDC], cx
    xor edx, ecx
    rol edx, 8
    mov al, 0
    out 0x92, al
    or ah, [es:bx+di+0xFFC5]
    add edx, eax
    rol edx, 5
    mov al, 254
    out 0x92, al
    mov eax, [es:0xD]
    add edx, eax
    rol edx, 9
    mov ecx, 0x4
    btr [es:si+0xFC5E], cx
    sbb eax, eax
    add edx, eax
    rol edx, 5
    mov al, 0
    out 0x92, al
    mov di, 0x20
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    stosd
    mov al, 0
    out 0x92, al
    std
    mov si, 0x2
    mov di, 0x14
    movsd
    cld
    mov al, 254
    out 0x92, al
    mov si, 0x36
    mov di, 0x1A
    mov cx, 2
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep movsw
    call sum
    mov eax, 0xCA0000B1
    out 0xE4, eax
    mov eax, 0xAFBE6837
    call ini
    mov ebx, 0x3A
    mov esi, 0x40
    mov edi, 0xDD
    mov ebp, 0x4C
    mov edx, 0xA88F5DE0
    mov ecx, 0x9BB6B03F
    mov eax, 0xB4CA3747
    mov ecx, 0xFFFFFFFD
    bts [es:si+0xFFD3], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 4
    mov al, 0
    out 0x92, al
    fild word [es:edi+0xFFFFFF40]
    fistp qword [es:bx+si+0xFF9E]
    cmp word [fs:esi+0xFFFFFFCC], 0xC20F
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 15
    push word [es:ebp+0xFFFFFFB8]
    pop word [es:0x1C]
    mov al, 0
    out 0x92, al
    mov eax, [ds:bp+di+0xFED9]
    xor edx, eax
    rol edx, 13
    call sum
    mov eax, 0xCA0000B2
    out 0xE4, eax
    mov eax, 0xB8C880CA
    call ini
    mov ebx, 0x1EC
    mov esi, 0x7F
    mov edi, 0x77
    mov ebp, 0x33
    mov edx, 0x7F631F31
    mov ecx, 0x20603ADB
    mov eax, 0x388AC0F9
    mov ax, 0xFF00
    out 0x92, ax
    std
    mov si, 0x45
    mov di, 0x3C
    mov cx, 6
    rep es movsd
    cld
    mov [es:0x16], ecx
    lock cmpxchg [es:0x1B], ecx
    add edx, eax
    rol edx, 6
    call sum
    mov eax, 0xCA0000B3
    out 0xE4, eax
    mov eax, 0x84D904DE
    call ini
    mov ebx, 0x3F
    mov esi, 0x3B5
    mov edi, 0x69
    mov ebp, 0xCC
    mov edx, 0x448E7654
    mov ecx, 0xF7EFD78B
    mov eax, 0xFCCCA95E
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    fild dword [es:si+0xFC7D]
    mov al, 249
    out 0x92, al
    fstp tword [es:0x1A]
    dec word [es:bp+di+0xFEDD]
    mov al, 254
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x21
    mov al, 0
    out 0x92, al
    push word 0xDE
    push ax
    push dword 0xF17FA6DE
    pop ecx
    xor edx, ecx
    rol edx, 12
    pop ax
    add edx, eax
    rol edx, 10
    pop cx
    sub edx, ecx
    rol edx, 12
    push ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    mov ecx, [es:bx+0xFFD6]
    xor edx, ecx
    rol edx, 11
    std
    mov di, 0x16
    mov cx, 5
    mov eax, [es:ebx+0xFFFFFFCB]
    rep stosw
    cld
    call sum
    mov eax, 0xCA0000B4
    out 0xE4, eax
    mov eax, 0xF1651E43
    call ini
    mov ebx, 0x1C
    mov esi, 0xA7
    mov edi, 0x6B
    mov ebp, 0x24E
    mov edx, 0xF072162A
    mov ecx, 0x73F8E415
    mov eax, 0x6B9656BB
    mov al, 0
    out 0x92, al
    neg dword [es:di+0xFF97]
    std
    mov di, 0x4E
    mov cx, 12
    rep stosw
    cld
    fnstcw word [fs:esi+ebp*1+0xFFD18]
    mov [fs:edi+edi*4+0xFFEEC], eax
    mov al, 2
    out 0x92, al
    mov [0x3C], ecx
    mov ecx, 0xFFFFFFAA
    bt [fs:dword 0x27], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 13
    fild qword [es:di+0xFFE5]
    fstp tword [es:ebp+ebp*4+0xFFFFF49B]
    mov al, 0
    out 0x92, al
    jmp short $+2
    call sum
    mov eax, 0xCA0000B5
    out 0xE4, eax
    mov eax, 0xEEC54C2A
    call ini
    mov ebx, 0x72
    mov esi, 0x55
    mov edi, 0x27
    mov ebp, 0x277
    mov edx, 0x79DCA67F
    mov ecx, 0xE46CF4D9
    mov eax, 0xB2E5BA7E
    mov al, 0
    out 0x92, al
    mov ecx, [es:0x1D]
    xor edx, ecx
    rol edx, 15
    xor eax, [es:0x7]
    add edx, eax
    rol edx, 10
    xchg [es:bp+0xFDA4], ah
    add edx, eax
    rol edx, 1
    mov al, 0
    out 0x92, al
    imul ecx, [es:ebx+0xFFFFFFA6]
    sub edx, ecx
    rol edx, 1
    mov ecx, 0xFFFFFFB8
    btc [fs:dword 0x100000], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 10
    push ds
    lds ax, [fs:dword 0xFFFF3]
    mov cx, ds
    pop ds
    movzx ecx, cx
    add edx, ecx
    rol edx, 12
    add edx, eax
    rol edx, 13
    mov si, 0x17
    mov di, 0x1C
    es cmpsb
    setz al
    add edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA0000B6
    out 0xE4, eax
    mov eax, 0xD835AF24
    call ini
    mov ebx, 0x34
    mov esi, 0x6B
    mov edi, 0x303
    mov ebp, 0x44
    mov edx, 0xDDB81CAB
    mov ecx, 0x860A96E9
    mov eax, 0x9DC10BD5
    mov al, 0
    out 0x92, al
    add cl, [0x1E]
    xor edx, ecx
    rol edx, 14
    cmp cx, [es:ebp+ebp*2+0xFFFFFF52]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 6
    push word [fs:dword 0x10000D]
    pop word [es:0x1]
    call sum
    mov eax, 0xCA0000B7
    out 0xE4, eax
    mov eax, 0xD47153C9
    call ini
    mov ebx, 0x1AB
    mov esi, 0x5F
    mov edi, 0x6B
    mov ebp, 0x7C
    mov edx, 0x1EE43D13
    mov ecx, 0xDDF0B37E
    mov eax, 0x27CF05EE
    mov [es:0xB], eax
    mov [es:si+0xFFB3], cl
    mov al, 0
    out 0x92, al
    mov cx, [ds:esi+0xFFFFFFB3]
    mov [es:di+0xFFAB], ax
    mov al, 2
    out 0x92, al
    push dword [fs:dword 0x100000]
    pop dword [fs:ebp+edi*8+0xFFC34]
    mov ecx, [ds:bp+0xFFB4]
    add edx, ecx
    rol edx, 3
    xchg [es:bp+0xFF99], cx
    add edx, ecx
    rol edx, 15
    call sum
    mov eax, 0xCA0000B8
    out 0xE4, eax
    mov eax, 0x80DC0012
    call ini
    mov ebx, 0x4F
    mov esi, 0xE7
    mov edi, 0x55
    mov ebp, 0x78
    mov edx, 0x200EF7A9
    mov ecx, 0x2CFBBFB8
    mov eax, 0x1716BF24
    mov al, 0
    out 0x92, al
    and dword [es:0x1A], eax
    mov al, 2
    out 0x92, al
    mov [gs:0xFFF2], ax
    mov ax, 0xFF00
    out 0x92, ax
    or eax, eax
    setnz byte [es:bp+0xFF9B]
    std
    mov si, 0xD
    mov di, 0x23
    mov cx, 4
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsw
    cld
    sub dword [gs:bp+0xFF78], 0xE
    or eax, eax
    sets byte [0xD]
    mov ecx, [es:si+0xC]
    xor edx, ecx
    rol edx, 14
    xor dword [es:esi+0x0], ecx
    call sum
    mov eax, 0xCA0000B9
    out 0xE4, eax
    mov eax, 0x5EEEB295
    call ini
    mov ebx, 0x64
    mov esi, 0x39
    mov edi, 0x22E
    mov ebp, 0x42
    mov edx, 0xF57B7DF4
    mov ecx, 0x94BB00BC
    mov eax, 0xA3B2F2F8
    mov ax, 0xFF00
    out 0x92, ax
    xor cl, [es:bp+di+0xFDA8]
    xor edx, ecx
    rol edx, 12
    mov al, 2
    out 0x92, al
    mov ah, [gs:0xFFF1]
    xor edx, eax
    rol edx, 3
    mov eax, [es:ebp+esi*2+0xFFFFFF62]
    sub edx, eax
    rol edx, 5
    mov al, 0
    out 0x92, al
    mov eax, [es:esi+0xFFFFFFD6]
    sub edx, eax
    rol edx, 3
    mov ecx, [di+0xFDF9]
    sub edx, ecx
    rol edx, 7
    call sum
    mov eax, 0xCA0000BA
    out 0xE4, eax
    mov eax, 0x02B966F0
    call ini
    mov ebx, 0x6C
    mov esi, 0x48
    mov edi, 0x127
    mov ebp, 0x218
    mov edx, 0x1CA92288
    mov ecx, 0xC4525C9C
    mov eax, 0xCB896ECF
    mov al, 249
    out 0x92, al
    mov al, 0
    out 0x92, al
    and dword [es:ebx+0xFFFFFFBF], 0x4F
    jmp short $+2
    mov al, 2
    out 0x92, al
    mov si, 0xFFFA
    mov di, 0xA
    mov cx, 0
    repne gs cmpsb
    setz al
    xor edx, eax
    rol edx, 4
    xor edx, ecx
    rol edx, 12
    add edx, esi
    rol edx, 15
    add edx, edi
    rol edx, 7
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x31
    pushad
    mov ax, 0xFF02
    out 0x92, ax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    call Lc34
    jmp short Lc34_
Lc34:
    mov eax, ecx
    ret
Lc34_:
    call Lc35
    jmp short Lc35_
Lc35:
    ret
Lc35_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    imul eax, [es:bp+0xFDFD]
    add edx, eax
    rol edx, 3
    push dword [fs:ebp+0xFFFFFE1A]
    pop eax
    add edx, eax
    rol edx, 6
    mov di, 0x1E
    mov cx, 18
    mov eax, [es:bp+di+0xFDD8]
    repe scasw
    setz al
    xor edx, eax
    rol edx, 15
    add edx, ecx
    rol edx, 10
    sub edx, edi
    rol edx, 9
    call sum
    mov eax, 0xCA0000BB
    out 0xE4, eax
    mov eax, 0x27A4A708
    call ini
    mov ebx, 0x190
    mov esi, 0x17
    mov edi, 0x28
    mov ebp, 0x3E5
    mov edx, 0x63FA15BB
    mov ecx, 0x31EA8EED
    mov eax, 0x357F4274
    mov dword [es:0x1], 0xBC9628A8
    mov al, 0
    out 0x92, al
    mov di, 0x1
    mov cx, 10
    mov eax, [es:0x14]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repne scasd
    setz al
    xor edx, eax
    rol edx, 15
    sub edx, ecx
    rol edx, 8
    add edx, edi
    rol edx, 4
    mov al, 0
    out 0x92, al
    inc dword [ds:ebp+0xFFFFFC53]
    mov [es:bx+0xFE89], al
    mov [es:ebp+0xFFFFFC35], ax
    mov al, 249
    out 0x92, al
    xchg [fs:ebx+ebp*2+0xFF697], ecx
    xor edx, ecx
    rol edx, 8
    mov [es:bp+0xFC2C], cx
    mov [es:0x16], cx
    call sum
    mov eax, 0xCA0000BC
    out 0xE4, eax
    mov eax, 0xB2C30113
    call ini
    mov ebx, 0x84
    mov esi, 0x21
    mov edi, 0xDE
    mov ebp, 0x14
    mov edx, 0x5799BD98
    mov ecx, 0x14E13B42
    mov eax, 0x1DAB008C
    mov al, 2
    out 0x92, al
    or byte [bx+si+0xFF86], 0x3
    mov al, 0
    out 0x92, al
    add eax, [es:0x41]
    sub edx, eax
    rol edx, 1
    or eax, eax
    sets byte [es:ebx+0xFFFFFF93]
    mov si, 0x1C
    mov di, 0x1C
    es movsw
    mov al, 2
    out 0x92, al
    mov [fs:dword 0xFFFF2], ax
    mov al, 0
    out 0x92, al
    test [fs:dword 0x100005], eax
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 10
    mov ecx, 0x8B
    bt [es:ebx+0xFFFFFF85], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA0000BD
    out 0xE4, eax
    mov eax, 0xB29FF981
    call ini
    mov ebx, 0x2FB
    mov esi, 0x14
    mov edi, 0x11
    mov ebp, 0x53
    mov edx, 0x956AA1E8
    mov ecx, 0xA03AA29
    mov eax, 0x5527D9C5
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    btc dword [es:si+0xFFED], 11
    sbb eax, eax
    add edx, eax
    rol edx, 3
    mov ax, [fs:esi+esi*8+0xFFF4F]
    add edx, eax
    rol edx, 14
    or eax, [fs:esi+edi*1+0xFFFD5]
    add edx, eax
    rol edx, 8
    mov al, 0
    out 0x92, al
    wbinvd
    mov ax, 0xFF02
    out 0x92, ax
    mov di, 0x11
    mov cx, 6
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosd
    sub edx, esi
    rol edx, 1
    xor edx, edi
    rol edx, 11
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2C
    call Lc36
    jmp short Lc36_
Lc36:
    ret
Lc36_:
    cmp eax, ecx
    pushfd
    pop eax
    mov al, 254
    out 0x92, al
    call Lc37
    jmp short Lc37_
Lc37:
    mov eax, ecx
    ret
Lc37_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA0000BE
    out 0xE4, eax
    mov eax, 0xDAC48E9A
    call ini
    mov ebx, 0x57
    mov esi, 0x18
    mov edi, 0xC
    mov ebp, 0x1B
    mov edx, 0x19DF1613
    mov ecx, 0x3C929183
    mov eax, 0x90BF0AE0
    mov ch, [es:bp+si+0xFFF4]
    xor edx, ecx
    rol edx, 7
    push es
    les eax, [es:ebp+0x0]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 15
    xor edx, eax
    rol edx, 12
    mov al, 0
    out 0x92, al
    mov [es:di+0x1], cx
    push es
    les eax, [fs:dword 0xFFFF7]
    mov cx, es
    pop es
    movzx ecx, cx
    sub edx, ecx
    rol edx, 10
    add edx, eax
    rol edx, 8
    call sum
    mov eax, 0xCA0000BF
    out 0xE4, eax
    mov eax, 0xBF578EC9
    call ini
    mov ebx, 0x7B
    mov esi, 0x6
    mov edi, 0x37
    mov ebp, 0x3
    mov edx, 0x50264FB8
    mov ecx, 0x8722C48
    mov eax, 0x9425A148
    mov al, 0
    out 0x92, al
    mov [bx+0xFFA4], eax
    mov word [fs:dword 0x100016], 0x5013
    xor ax, [es:0x1B]
    sub edx, eax
    rol edx, 14
    call sum
    mov eax, 0xCA0000C0
    out 0xE4, eax
    mov eax, 0xFC6D9C01
    call ini
    mov ebx, 0x2CD
    mov esi, 0x29C
    mov edi, 0x60
    mov ebp, 0x65
    mov edx, 0x6AEFE844
    mov ecx, 0xEF918B98
    mov eax, 0x448432DE
    mov eax, [ds:bp+si+0xFD04]
    mov [es:ebx+ebx*4+0xFFFFF21E], ah
    mov al, 0
    out 0x92, al
    mov eax, [es:bx+si+0xFADD]
    cmpxchg [bx+si+0xFAB2], ecx
    xor edx, eax
    rol edx, 5
    mov ax, 0xFF00
    out 0x92, ax
    push word [es:ebp+0xFFFFFFAF]
    pop word [es:0x14]
    mov ax, 0xFF02
    out 0x92, ax
    mov si, 0x1F
    mov di, 0x13
    mov cx, 4
    rep movsw
    call sum
    mov eax, 0xCA0000C1
    out 0xE4, eax
    mov eax, 0xD5439550
    call ini
    mov ebx, 0x51
    mov esi, 0x44
    mov edi, 0x7F
    mov ebp, 0x1A6
    mov edx, 0xE7EB04B6
    mov ecx, 0xF93B0847
    mov eax, 0xE4E6C3B5
    mov al, 0
    out 0x92, al
    fild qword [es:ebp+0xFFFFFE79]
    mov al, 254
    out 0x92, al
    fistp qword [es:ebp+ebp*4+0xFFFFF7C4]
    fild qword [es:0xD]
    fstp qword [es:bp+0xFE76]
    rol dword [fs:dword 0xFFFF1], 1
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8002
    call Lc38
    jmp short Lc38_
Lc38:
    nop
    ret
Lc38_:
    cmp eax, ecx
    pushfw
    pop ax
    call Lc39
    jmp short Lc39_
Lc39:
    ret
Lc39_:
    call Lc40
    jmp short Lc40_
Lc40:
    ret
Lc40_:
    push dword 0x133C13D
    mov al, 2
    out 0x92, al
    call Lc41
    jmp short Lc41_
Lc41:
    nop
    ret
Lc41_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov cl, [gs:bx+di+0xFF2E]
    sub edx, ecx
    rol edx, 4
    movsx eax, word [es:bx+0xFFDF]
    sub edx, eax
    rol edx, 1
    fild qword [gs:0xFFF3]
    fistp qword [es:edi+esi*8+0xFFFFFD72]
    call sum
    mov eax, 0xCA0000C2
    out 0xE4, eax
    mov eax, 0x9B2AE3EB
    call ini
    mov ebx, 0x22C
    mov esi, 0x71
    mov edi, 0x5A
    mov ebp, 0x7
    mov edx, 0x93F67D96
    mov ecx, 0x1899C215
    mov eax, 0x85334958
    mov al, 0
    out 0x92, al
    mov [bx+di+0xFDAE], ecx
    mov ax, [fs:ebp+0x100017]
    xor edx, eax
    rol edx, 10
    mov si, 0x13
    mov di, 0xB
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    es movsb
    fild qword [gs:bp+0xFFF0]
    mov al, 0
    out 0x92, al
    fistp qword [fs:edi+0xFFFE9]
    jmp short $+2
    lock xor dword [gs:0xFFF6], eax
    call sum
    mov eax, 0xCA0000C3
    out 0xE4, eax
    mov eax, 0x2956806E
    call ini
    mov ebx, 0x13E
    mov esi, 0x3F
    mov edi, 0x74
    mov ebp, 0x79
    mov edx, 0x62440262
    mov ecx, 0x9638CCC7
    mov eax, 0x9445AE
    mov al, 249
    out 0x92, al
    mov al, 2
    out 0x92, al
    cmp eax, [fs:dword 0xFFFF3]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 14
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x27
    push word 0x4F1B
    pop word [es:bx+di+0xFE5B]
    call Lc42
    jmp short Lc42_
Lc42:
    mov eax, ecx
    ret
Lc42_:
    push dword 0xDB4D924F
    push ax
    push word 0x1B49
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov di, 0xE
    mov cx, 6
    mov eax, [gs:0xFFF6]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosd
    mov al, 2
    out 0x92, al
    mov [fs:edi+0xFFFE1], eax
    call sum
    mov eax, 0xCA0000C4
    out 0xE4, eax
    mov eax, 0xC78D4B20
    call ini
    mov ebx, 0x3A
    mov esi, 0x38
    mov edi, 0x21
    mov ebp, 0x179
    mov edx, 0x42132333
    mov ecx, 0x1E452B36
    mov eax, 0xF89F58D6
    mov al, 0
    out 0x92, al
    mov ecx, 0xB9
    bt [es:si+0xFFE2], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 14
    xchg [es:0x48], cl
    xor edx, ecx
    rol edx, 12
    mov al, 2
    out 0x92, al
    jmp short $+2
    fild word [fs:ebp+edi*4+0xFFE13]
    fstp qword [fs:dword 0x27]
    add byte [es:edi+0xFFFFFFE0], 0x69
    mov ax, 0xFF02
    out 0x92, ax
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2C
    push dword 0x28FE095B
    pushad
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:ebx+esi*1+0xFFFFFF9D], ecx
    mov ax, 0xFF00
    out 0x92, ax
    mov [es:bp+di+0xFE69], cx
    call sum
    mov eax, 0xCA0000C5
    out 0xE4, eax
    mov eax, 0xD8F54063
    call ini
    mov ebx, 0x3DE
    mov esi, 0x55
    mov edi, 0x58
    mov ebp, 0x71
    mov edx, 0x9C4F3B0
    mov ecx, 0x6C839D85
    mov eax, 0x16119E6F
    push es
    les eax, [es:0x2]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 1
    sub edx, eax
    rol edx, 12
    mov al, 249
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x22
    push word [es:0x2E]
    pop cx
    xor edx, ecx
    rol edx, 11
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 2
    out 0x92, al
    cmp eax, ecx
    pushfd
    pop ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    push dword [fs:dword 0x10000B]
    pop ecx
    add edx, ecx
    rol edx, 2
    mov al, 2
    out 0x92, al
    mov eax, [fs:ebx+0xFFFFFC2E]
    xor edx, eax
    rol edx, 10
    mov al, 2
    out 0x92, al
    std
    mov di, 0x29
    mov cx, 8
    mov eax, [es:0x44]
    rep stosd
    cld
    call sum
    mov eax, 0xCA0000C6
    out 0xE4, eax
    mov eax, 0xE8AC2D71
    call ini
    mov ebx, 0x1E
    mov esi, 0x36
    mov edi, 0x6A
    mov ebp, 0x13F
    mov edx, 0x107D1EAE
    mov ecx, 0x916D8732
    mov eax, 0x6535C0DF
    mov al, 0
    out 0x92, al
    mov eax, [es:bp+0xFEE1]
    cmpxchg [es:bx+si+0xFFF3], cx
    add edx, eax
    rol edx, 11
    movsx ecx, byte [fs:dword 0xFFFF3]
    sub edx, ecx
    rol edx, 6
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    mov al, 2
    out 0x92, al
    cmp eax, ecx
    pushfw
    pop ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov cx, [es:0xF]
    sub edx, ecx
    rol edx, 8
    imul eax, [es:bx+0xFFED]
    xor edx, eax
    rol edx, 8
    mov [es:si+0xFFD3], cx
    jmp short $+2
    call sum
    mov eax, 0xCA0000C7
    out 0xE4, eax
    mov eax, 0xB10EDB93
    call ini
    mov ebx, 0x35C
    mov esi, 0x3
    mov edi, 0x38
    mov ebp, 0x346
    mov edx, 0xAA773922
    mov ecx, 0x8117063E
    mov eax, 0x6386196C
    xadd [es:bx+0xFCC3], eax
    sub edx, eax
    rol edx, 9
    mov al, 0
    out 0x92, al
    mov cl, [es:bp+di+0xFC8E]
    add edx, ecx
    rol edx, 8
    mov al, 0
    out 0x92, al
    push gs
    lgs eax, [es:bp+di+0xFCA1]
    mov cx, gs
    pop gs
    movzx ecx, cx
    add edx, ecx
    rol edx, 4
    xor edx, eax
    rol edx, 13
    mov al, 2
    out 0x92, al
    mov ecx, 0xFFFFFFCA
    btc [es:0xC], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 11
    mov al, 0
    out 0x92, al
    cmpxchg [fs:dword 0xFFFF9], cx
    xor edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA0000C8
    out 0xE4, eax
    mov eax, 0x12B99CD3
    call ini
    mov ebx, 0x24
    mov esi, 0x4E
    mov edi, 0x21
    mov ebp, 0x46
    mov edx, 0x4B46598A
    mov ecx, 0xF05BC257
    mov eax, 0xEA47B7FF
    mov al, 0
    out 0x92, al
    push ds
    lds ax, [es:0x36]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 7
    sub edx, eax
    rol edx, 9
    mov si, 0x37
    mov di, 0x3
    mov cx, 6
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsd
    mov al, 0
    out 0x92, al
    fld qword [fs:esi+0xFFFFFFC3]
    mov al, 0
    out 0x92, al
    fstp dword [fs:edi+0xFFFE5]
    fild qword [fs:dword 0xFFFF5]
    fistp qword [es:bp+si+0xFF81]
    push dword [fs:dword 0xFFFF3]
    pop dword [es:di+0xFFF2]
    xadd [es:bp+0xFFD5], cx
    add edx, ecx
    rol edx, 4
    call sum
    mov eax, 0xCA0000C9
    out 0xE4, eax
    mov eax, 0x3E0FFCF3
    call ini
    mov ebx, 0x10
    mov esi, 0x1A4
    mov edi, 0x10
    mov ebp, 0x3F
    mov edx, 0x11926602
    mov ecx, 0xB0B04F4E
    mov eax, 0x934E28E4
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    wbinvd
    push dword [bx+si+0xFE51]
    pop eax
    sub edx, eax
    rol edx, 13
    std
    mov di, 0x3B
    mov cx, 31
    rep stosb
    sub edx, esi
    rol edx, 5
    xor edx, edi
    rol edx, 7
    cld
    call sum
    mov eax, 0xCA0000CA
    out 0xE4, eax
    mov eax, 0xBE98DFFA
    call ini
    mov ebx, 0x307
    mov esi, 0x72
    mov edi, 0x5B
    mov ebp, 0x6C
    mov edx, 0xE27ABBBE
    mov ecx, 0x54DEDF57
    mov eax, 0x8E88B8E1
    mov al, 0
    out 0x92, al
    mov [es:ebp+esi*8+0xFFFFFC1A], ch
    mov al, 2
    out 0x92, al
    mov [es:0x18], ax
    movsx eax, word [fs:edi+0xFFFC8]
    xor edx, eax
    rol edx, 1
    mov [fs:dword 0x10003C], ax
    mov al, 0
    out 0x92, al
    fnstcw word [es:esi+ebx*1+0xFFFFFC8B]
    mov ecx, 0xFFFFFFF8
    bts [ds:bp+si+0xFF37], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 5
    call sum
    mov eax, 0xCA0000CB
    out 0xE4, eax
    mov eax, 0xBCE4BB75
    call ini
    mov ebx, 0x8
    mov esi, 0x28
    mov edi, 0x4A
    mov ebp, 0x99
    mov edx, 0xF3CFC0
    mov ecx, 0xA6604071
    mov eax, 0x2C8D0603
    mov al, 0
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x3C
    push word [es:ebp+0xFFFFFF6B]
    push word [fs:dword 0x100032]
    pushad
    push cx
    pop ax
    xor edx, eax
    rol edx, 7
    push ecx
    push ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    and byte [es:si+0xFFF8], 0x57
    mov si, 0x18
    mov di, 0x2A
    mov cx, 6
    rep es movsd
    mov al, 2
    out 0x92, al
    mov dword [fs:esi+0xFFFFFFE5], 0x3DEE44D8
    fild qword [fs:dword 0xFFFF3]
    fbstp tword [fs:dword 0x100030]
    mov al, 2
    out 0x92, al
    cmp ecx, [ds:bp+di+0xFF43]
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 4
    mov [gs:0xFFF5], cl
    call sum
    mov eax, 0xCA0000CC
    out 0xE4, eax
    mov eax, 0xE3B08F5C
    call ini
    mov ebx, 0xF
    mov esi, 0x7A
    mov edi, 0x5F
    mov ebp, 0x61
    mov edx, 0xDCF97480
    mov ecx, 0x20B10799
    mov eax, 0x70FCC75D
    mov al, 0
    out 0x92, al
    mov cx, [es:0x29]
    mov al, 2
    out 0x92, al
    xor eax, [es:bx+0xD]
    add edx, eax
    rol edx, 14
    mov al, 249
    out 0x92, al
    fld qword [es:bp+0xFFD6]
    fistp qword [fs:ebp+0xFFF91]
    mov ecx, [fs:dword 0xFFFFE]
    add edx, ecx
    rol edx, 4
    call sum
    mov eax, 0xCA0000CD
    out 0xE4, eax
    mov eax, 0x7944F5AF
    call ini
    mov ebx, 0x48
    mov esi, 0x3E5
    mov edi, 0x27
    mov ebp, 0x210
    mov edx, 0x5BB6CBAF
    mov ecx, 0x4C82AC55
    mov eax, 0x929B5AA9
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [es:0x32], ax
    mov ch, [fs:ebx+ebx*4+0xFFE97]
    add edx, ecx
    rol edx, 14
    mov al, 0
    out 0x92, al
    xor eax, [fs:esi+edi*8+0xFFFFFAF9]
    xor edx, eax
    rol edx, 11
    lock and dword [fs:edi+esi*8+0xFE0C1], 0x7
    mov al, 2
    out 0x92, al
    mov [es:bp+di+0xFDCF], cx
    call sum
    mov eax, 0xCA0000CE
    out 0xE4, eax
    mov eax, 0xCB77ABDF
    call ini
    mov ebx, 0x5E
    mov esi, 0x27D
    mov edi, 0x56
    mov ebp, 0x144
    mov edx, 0x20A17651
    mov ecx, 0xBE46E6EC
    mov eax, 0xC849B780
    mov si, 0x1F
    mov di, 0x11
    mov cx, 15
    rep movsw
    add edx, esi
    rol edx, 7
    add edx, edi
    rol edx, 13
    mov al, 249
    out 0x92, al
    mov [es:0x7], ax
    mov [es:bp+0xFEEC], ecx
    call sum
    mov eax, 0xCA0000CF
    out 0xE4, eax
    mov eax, 0xE2CBB6AB
    call ini
    mov ebx, 0x42
    mov esi, 0xB9
    mov edi, 0x62
    mov ebp, 0x7
    mov edx, 0x34FC31B
    mov ecx, 0x80AB9A8C
    mov eax, 0xB478674A
    mov al, 0
    out 0x92, al
    mov al, 254
    out 0x92, al
    push gs
    lgs ax, [es:bp+si+0xFF54]
    mov cx, gs
    pop gs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 12
    sub edx, eax
    rol edx, 2
    mov al, [bx+0xFFDA]
    add edx, eax
    rol edx, 14
    mov al, 2
    out 0x92, al
    mov [es:ebx+esi*2+0xFFFFFE5E], ecx
    mov al, 0
    out 0x92, al
    add cl, [fs:dword 0xFFFFB]
    xor edx, ecx
    rol edx, 3
    fild qword [es:di+0xFFA2]
    mov al, 2
    out 0x92, al
    fistp qword [es:si+0xFF4D]
    xadd [fs:dword 0x10000A], ecx
    add edx, ecx
    rol edx, 5
    call sum
    mov eax, 0xCA0000D0
    out 0xE4, eax
    mov eax, 0x9940B36E
    call ini
    mov ebx, 0x165
    mov esi, 0x12E
    mov edi, 0xA
    mov ebp, 0x216
    mov edx, 0x61535D12
    mov ecx, 0xD9703A9C
    mov eax, 0xA6E59BD5
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    fild word [es:bx+si+0xFD74]
    mov ax, 0xFF00
    out 0x92, ax
    fistp qword [ds:bp+si+0xFCF3]
    and word [fs:edi+0x100004], cx
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8017
    push word 0xFF66
    mov ax, 0xFF02
    out 0x92, ax
    pop cx
    xor edx, ecx
    rol edx, 13
    mov al, 0
    out 0x92, al
    cmp eax, ecx
    pushfd
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:si+0xFED8], cx
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8017
    push dword 0x2C919A3
    call Lc43
    jmp short Lc43_
Lc43:
    ret
Lc43_:
    enter 4, 0
    mov eax, [bp+0]
    leave
    call Lc44
    jmp short Lc44_
Lc44:
    ret
Lc44_:
    push ax
    pop cx
    add edx, ecx
    rol edx, 12
    pop dword [fs:edi+ebx*4+0xFFA5A]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    mov dword [fs:esi+0xFFECE], 0xE08AA256
    push dword [es:bx+di+0xFEA7]
    pop dword [es:bx+si+0xFD7D]
    call sum
    mov eax, 0xCA0000D1
    out 0xE4, eax
    mov eax, 0x5F962A34
    call ini
    mov ebx, 0x35
    mov esi, 0x33
    mov edi, 0x71
    mov ebp, 0x6C
    mov edx, 0xBEF674EC
    mov ecx, 0x98AD9E2E
    mov eax, 0xCA32C1B5
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 2
    out 0x92, al
    mov eax, [bx+si+0xFFAA]
    add edx, eax
    rol edx, 14
    mov ax, 0
    mov ss, ax
    mov sp, 0x38
    mov al, 0
    out 0x92, al
    cmp eax, ecx
    pushfd
    pop eax
    push word 0x574A
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [fs:dword 0x100039], ax
    call sum
    mov eax, 0xCA0000D2
    out 0xE4, eax
    mov eax, 0x33327745
    call ini
    mov ebx, 0x60
    mov esi, 0x383
    mov edi, 0x65
    mov ebp, 0x36
    mov edx, 0xA5BA9883
    mov ecx, 0x544D86B4
    mov eax, 0x6FB72A8
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    call Lc45
    jmp short Lc45_
Lc45:
    mov eax, ecx
    ret
Lc45_:
    pushad
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    add ecx, [es:bp+0xFFE1]
    xor edx, ecx
    rol edx, 9
    push dword [gs:bp+di+0xFF5D]
    pop eax
    xor edx, eax
    rol edx, 8
    push word [es:ebp+ebp*1+0xFFFFFFA8]
    pop word [es:bp+0xFFF5]
    mov di, 0xF
    mov cx, 1
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosw
    mov ecx, [es:bx+si+0xFC22]
    call sum
    mov eax, 0xCA0000D3
    out 0xE4, eax
    mov eax, 0x044072C9
    call ini
    mov ebx, 0x27
    mov esi, 0x92
    mov edi, 0x37
    mov ebp, 0x182
    mov edx, 0xC6DDAB3C
    mov ecx, 0xA63DE43A
    mov eax, 0x1A4DC683
    mov al, 0
    out 0x92, al
    mov ah, [0x8]
    xor edx, eax
    rol edx, 1
    jmp short $+2
    and eax, [es:edi+0xFFFFFFE3]
    xor edx, eax
    rol edx, 3
    fild word [bx+0xFFD9]
    mov al, 2
    out 0x92, al
    fistp qword [fs:dword 0x100000]
    call sum
    mov eax, 0xCA0000D4
    out 0xE4, eax
    mov eax, 0xCCE6D5AA
    call ini
    mov ebx, 0x37
    mov esi, 0x2DE
    mov edi, 0x61
    mov ebp, 0x37
    mov edx, 0x18CFDFC
    mov ecx, 0xC110229F
    mov eax, 0xC9A5CEC3
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x800B
    mov al, 0
    out 0x92, al
    push eax
    call Lc46
    jmp short Lc46_
Lc46:
    ret
Lc46_:
    pushad
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    push dword [fs:dword 0x10001A]
    mov al, 2
    out 0x92, al
    pop eax
    sub edx, eax
    rol edx, 15
    mov al, 249
    out 0x92, al
    pop dword [es:esi+ebp*1+0xFFFFFCF7]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov dword [0x2D], 0xD35D6994
    imul eax, [fs:ebx+0xFFFD9]
    xor edx, eax
    rol edx, 2
    call sum
    mov eax, 0xCA0000D5
    out 0xE4, eax
    mov eax, 0x0F3AC8B0
    call ini
    mov ebx, 0x1C8
    mov esi, 0x67
    mov edi, 0x71
    mov ebp, 0x5C
    mov edx, 0x1D3A75B2
    mov ecx, 0x8990C774
    mov eax, 0xDBB46050
    mov al, 0
    out 0x92, al
    mov si, 0x2D
    es lodsb
    sub edx, eax
    rol edx, 12
    mov al, 2
    out 0x92, al
    add word [es:bx+di+0xFDF7], cx
    fild word [es:ebx+ebp*4+0xFFFFFCD8]
    fistp qword [es:si+0xFFE5]
    or ax, [fs:dword 0x10000A]
    xor edx, eax
    rol edx, 10
    mov al, 0
    out 0x92, al
    mov ch, [fs:dword 0x10000D]
    add edx, ecx
    rol edx, 14
    mov di, 0x6
    mov cx, 15
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repne scasw
    setz al
    sub edx, eax
    rol edx, 6
    sub edx, ecx
    rol edx, 7
    sub edx, edi
    rol edx, 8
    call sum
    mov eax, 0xCA0000D6
    out 0xE4, eax
    mov eax, 0xD8816F64
    call ini
    mov ebx, 0x181
    mov esi, 0x77
    mov edi, 0x28
    mov ebp, 0x52
    mov edx, 0xC19E4C92
    mov ecx, 0x28AFF7B3
    mov eax, 0x1E7665D9
    mov al, 2
    out 0x92, al
    movsx ecx, byte [es:bp+0xFFCA]
    xor edx, ecx
    rol edx, 15
    fnstcw word [es:bp+0xFFCB]
    mov eax, [es:di+0xFFF3]
    sub edx, eax
    rol edx, 8
    call sum
    mov eax, 0xCA0000D7
    out 0xE4, eax
    mov eax, 0x256D205F
    call ini
    mov ebx, 0x105
    mov esi, 0x5B
    mov edi, 0x93
    mov ebp, 0x41
    mov edx, 0x5CA66141
    mov ecx, 0x966D6FDA
    mov eax, 0x639C8541
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [gs:bx+si+0xFE91], cx
    sub ecx, [es:bp+si+0xFF87]
    xor edx, ecx
    rol edx, 6
    std
    mov si, 0x14
    mov cx, 12
    rep es lodsb
    sub edx, eax
    rol edx, 6
    cld
    mov [es:edi+ebp*1+0xFFFFFF46], ecx
    mov al, [es:bp+0xFFD7]
    xor edx, eax
    rol edx, 3
    mov [0x34], ecx
    mov al, 0
    out 0x92, al
    shld [ds:edi+0xFFFFFF77], ecx, 2
    mov cx, [es:0xF]
    sub edx, ecx
    rol edx, 2
    call sum
    mov eax, 0xCA0000D8
    out 0xE4, eax
    mov eax, 0xE878E2EF
    call ini
    mov ebx, 0x74
    mov esi, 0x9
    mov edi, 0x193
    mov ebp, 0xF1
    mov edx, 0x344B8CED
    mov ecx, 0x9BD56924
    mov eax, 0x9EC288C9
    add ax, [es:0x0]
    xor edx, eax
    rol edx, 10
    mov eax, [ds:ebp+edi*4+0xFFFFF8EA]
    cmpxchg [fs:dword 0x100005], cl
    add edx, eax
    rol edx, 9
    mov al, 0
    out 0x92, al
    mov [es:ebp+0xFFFFFF0F], eax
    mov [es:ebx+ebp*2+0xFFFFFDBB], eax
    mov si, 0x2F
    mov di, 0x23
    mov cx, 13
    repe es cmpsw
    setz al
    sub edx, eax
    rol edx, 2
    xor edx, ecx
    rol edx, 12
    sub edx, esi
    rol edx, 6
    xor edx, edi
    rol edx, 5
    push ds
    lds eax, [es:bx+0xFF92]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 11
    sub edx, eax
    rol edx, 15
    mov al, 2
    out 0x92, al
    and cx, [es:bp+0xFF29]
    add edx, ecx
    rol edx, 5
    call sum
    mov eax, 0xCA0000D9
    out 0xE4, eax
    mov eax, 0xA4985C1E
    call ini
    mov ebx, 0x17
    mov esi, 0x281
    mov edi, 0x315
    mov ebp, 0x22
    mov edx, 0x75D96479
    mov ecx, 0x1910E3D5
    mov eax, 0xD76D8E46
    mov al, 0
    out 0x92, al
    mov eax, [es:0x18]
    cmpxchg [es:ebx+0x22], cx
    xor edx, eax
    rol edx, 14
    mov al, 2
    out 0x92, al
    mov word [es:esi+0xFFFFFD8B], 0x58B6
    mov ax, 0
    mov ss, ax
    mov sp, 0x3A
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    xor edx, eax
    rol edx, 1
    pushaw
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    push word [fs:dword 0x10000F]
    pop ax
    sub edx, eax
    rol edx, 6
    fild dword [es:esi+0xFFFFFDBD]
    fiadd dword [fs:ebx+esi*2+0xFFB08]
    mov al, 2
    out 0x92, al
    fbstp tword [gs:ebp+edi*2+0xF9AA]
    mov al, 0
    out 0x92, al
    mov ecx, [es:0x4A]
    sub edx, ecx
    rol edx, 6
    mov ecx, [ds:bp+0xFFEA]
    mov dword [fs:edi+0xFFFFFD16], 0x2C1D91CA
    call sum
    mov eax, 0xCA0000DA
    out 0xE4, eax
    mov eax, 0x883AA3EB
    call ini
    mov ebx, 0x14
    mov esi, 0x7C
    mov edi, 0x6F
    mov ebp, 0x23
    mov edx, 0xFEFC0814
    mov ecx, 0x9E7EDCE5
    mov eax, 0xA3889A4B
    mov al, 249
    out 0x92, al
    mov [es:bx+si+0xFFBC], ecx
    mov al, 2
    out 0x92, al
    push dword [es:bx+di+0xFF98]
    pop dword [es:ebx+0x4]
    mov al, 0
    out 0x92, al
    imul ecx, [es:esi+0xFFFFFF84]
    add edx, ecx
    rol edx, 6
    mov eax, [es:bp+0xFFF1]
    xor edx, eax
    rol edx, 1
    mov al, 2
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8005
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 0
    out 0x92, al
    push cx
    mov al, 2
    out 0x92, al
    call Lc47
    jmp short Lc47_
Lc47:
    nop
    ret
Lc47_:
    mov al, 0
    out 0x92, al
    pop word [fs:dword 0xFFFF8]
    enter 4, 0
    mov eax, [bp+0]
    leave
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    cmp eax, ecx
    pushfd
    pop eax
    push eax
    call Lc48
    jmp short Lc48_
Lc48:
    ret
Lc48_:
    pop ecx
    sub edx, ecx
    rol edx, 4
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x800E
    call Lc49
    jmp short Lc49_
Lc49:
    ret
Lc49_:
    push word 0x2DFE
    mov al, 2
    out 0x92, al
    pop cx
    sub edx, ecx
    rol edx, 7
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA0000DB
    out 0xE4, eax
    mov eax, 0x42E8C2FC
    call ini
    mov ebx, 0x25C
    mov esi, 0x10
    mov edi, 0x7A
    mov ebp, 0x64
    mov edx, 0xA66E1DCC
    mov ecx, 0x28960A39
    mov eax, 0x111064F7
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x801F
    call Lc50
    jmp short Lc50_
Lc50:
    ret
Lc50_:
    push word [es:si+0x10]
    pop word [fs:ebx+0xFFDB4]
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 2
    out 0x92, al
    pushad
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    mov al, 0
    out 0x92, al
    push dword [es:di+0xFFA1]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov di, 0x0
    mov eax, [fs:esi+0x10000A]
    stosd
    mov eax, [0x2A]
    mov al, 2
    out 0x92, al
    fnstcw word [es:bp+di+0xFFAE]
    mov cx, [es:0x23]
    add edx, ecx
    rol edx, 3
    sub cl, [es:bp+si+0xFF97]
    xor edx, ecx
    rol edx, 10
    call sum
    mov eax, 0xCA0000DC
    out 0xE4, eax
    mov eax, 0xEBA5719D
    call ini
    mov ebx, 0x31
    mov esi, 0xF8
    mov edi, 0x60
    mov ebp, 0x76
    mov edx, 0xF2DBEBB
    mov ecx, 0xA4915940
    mov eax, 0x23B96D50
    mov al, 0
    out 0x92, al
    ror word [es:bx+si+0xFEF0], 5
    jmp short $+2
    mov di, 0x3
    mov cx, 1
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosd
    push dword [gs:bp+0xFF7F]
    pop dword [es:bx+di+0xFFCD]
    fild word [es:edi+0xF]
    fistp qword [es:bx+di+0xFFD6]
    call sum
    mov eax, 0xCA0000DD
    out 0xE4, eax
    mov eax, 0xC63FCA63
    call ini
    mov ebx, 0x65
    mov esi, 0x35
    mov edi, 0x5C
    mov ebp, 0x61
    mov edx, 0xBC56AFE8
    mov ecx, 0x4A694C9
    mov eax, 0xF33356D3
    mov ax, 0xFF00
    out 0x92, ax
    mov cx, [es:0x1C]
    xor edx, ecx
    rol edx, 14
    add ecx, [es:0x23]
    xor edx, ecx
    rol edx, 12
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8022
    mov al, 2
    out 0x92, al
    push eax
    push word 0xF28B
    pop word [es:bx+0xFFAD]
    mov ax, 0xFF00
    out 0x92, ax
    pop dword [es:edi+0xFFFFFFC2]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    nop
    mov al, 2
    out 0x92, al
    xor eax, [fs:ebx+0xFFFBB]
    xor edx, eax
    rol edx, 8
    push es
    les ax, [es:0x1]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 4
    add edx, eax
    rol edx, 6
    call sum
    mov eax, 0xCA0000DE
    out 0xE4, eax
    mov eax, 0xCD884270
    call ini
    mov ebx, 0x1FD
    mov esi, 0x16
    mov edi, 0x30
    mov ebp, 0x1B
    mov edx, 0xDEA82B36
    mov ecx, 0x8D0DCE05
    mov eax, 0xE3E6AFD8
    push es
    les eax, [fs:esi+esi*2+0xFFFC0]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 2
    xor edx, eax
    rol edx, 14
    fld qword [es:0x1B]
    fbstp tword [es:bp+di+0xFFE3]
    mov ax, [es:bp+si+0xFFD2]
    mov [es:ebp+0x28], cx
    call sum
    mov eax, 0xCA0000DF
    out 0xE4, eax
    mov eax, 0xCF64F2DF
    call ini
    mov ebx, 0x201
    mov esi, 0x4B
    mov edi, 0x25B
    mov ebp, 0x15B
    mov edx, 0xC609EDE2
    mov ecx, 0xBA6542B8
    mov eax, 0xC088C9A1
    mov al, 0
    out 0x92, al
    nop
    mov si, 0x1D
    mov di, 0xC
    es cmpsd
    setz al
    xor edx, eax
    rol edx, 10
    mov al, 2
    out 0x92, al
    mov si, 0x1D
    mov di, 0x1C
    mov cx, 9
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repne es cmpsd
    setz al
    sub edx, eax
    rol edx, 1
    add edx, ecx
    rol edx, 1
    xor edx, esi
    rol edx, 11
    add edx, edi
    rol edx, 13
    push ds
    lds ax, [es:ebp+0xFFFFFEBB]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 11
    sub edx, eax
    rol edx, 13
    mov ax, [es:bx+0xFE17]
    add edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA0000E0
    out 0xE4, eax
    mov eax, 0xDABAC17A
    call ini
    mov ebx, 0x64
    mov esi, 0x5
    mov edi, 0xB
    mov ebp, 0x27A
    mov edx, 0xAFD588AA
    mov ecx, 0x1ED608
    mov eax, 0x3A544656
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    mov [fs:ebp+0xFFD93], al
    add ax, [fs:dword 0xFFFFA]
    xor edx, eax
    rol edx, 5
    mov al, 2
    out 0x92, al
    mov ecx, [es:bx+0xFFB7]
    xor edx, ecx
    rol edx, 12
    mov al, 2
    out 0x92, al
    mov si, 0x15
    es lodsb
    sub edx, eax
    rol edx, 14
    mov al, 0
    out 0x92, al
    mov cx, [es:0x4]
    call sum
    mov eax, 0xCA0000E1
    out 0xE4, eax
    mov eax, 0x3CB76A0F
    call ini
    mov ebx, 0x4D
    mov esi, 0x32
    mov edi, 0x17
    mov ebp, 0xEA
    mov edx, 0x7D3FF526
    mov ecx, 0x41DBD72D
    mov eax, 0x56CAC0E9
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ecx, 0x64
    btr [es:di+0x12], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 15
    xchg [es:bp+di+0xFF2E], cx
    sub edx, ecx
    rol edx, 12
    jmp short $+2
    mov al, 0
    out 0x92, al
    lock xadd [es:bp+si+0xFF04], ax
    sub edx, eax
    rol edx, 12
    wbinvd
    nop
    nop
    mov al, 2
    out 0x92, al
    neg word [es:0xA]
    push word [es:bp+di+0xFF3F]
    pop word [fs:edi+0x100016]
    call sum
    mov eax, 0xCA0000E2
    out 0xE4, eax
    mov eax, 0xD0D4C642
    call ini
    mov ebx, 0x1AC
    mov esi, 0x248
    mov edi, 0x1E
    mov ebp, 0x2A9
    mov edx, 0xD3DD1A2D
    mov ecx, 0x7B267B
    mov eax, 0xE633BD2B
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    or cx, [fs:esi+ebp*1+0xFFB3D]
    xor edx, ecx
    rol edx, 11
    mov al, 249
    out 0x92, al
    mov cx, [es:0x10]
    sub edx, ecx
    rol edx, 4
    mov ecx, 0x3
    bts [fs:ebp+0xFFD5C], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 6
    mov al, 2
    out 0x92, al
    mov si, 0xFFF9
    mov di, 0x18
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    gs movsd
    mov al, 2
    out 0x92, al
    jmp short $+2
    mov al, 2
    out 0x92, al
    movzx eax, word [es:bp+si+0xFD70]
    sub edx, eax
    rol edx, 3
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push dword 0x92811EC0
    mov ax, 0xFF00
    out 0x92, ax
    pop dword [ds:ebp+0xFFFFFD62]
    cmp eax, ecx
    pushfd
    pop ecx
    push dword 0x2631486B
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    and dword [es:bx+0xFE5B], eax
    call sum
    mov eax, 0xCA0000E3
    out 0xE4, eax
    mov eax, 0xE43BAB78
    call ini
    mov ebx, 0x1
    mov esi, 0x47
    mov edi, 0x14
    mov ebp, 0x27
    mov edx, 0xB4667F93
    mov ecx, 0x32D288E4
    mov eax, 0x4362E91F
    std
    mov di, 0x48
    mov cx, 11
    mov eax, [si+0xFFBE]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repe scasw
    setz al
    xor edx, eax
    rol edx, 3
    xor edx, ecx
    rol edx, 10
    sub edx, edi
    rol edx, 14
    cld
    mov al, 2
    out 0x92, al
    fld qword [es:bx+0xE]
    mov al, 0
    out 0x92, al
    fstp tword [gs:bp+si+0xFF86]
    cmp dword [fs:dword 0x10000E], 0xA306D9EA
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 8
    mov al, 2
    out 0x92, al
    or eax, eax
    sets byte [es:si+0xFFC4]
    add ecx, [es:si+0xFFC6]
    sub edx, ecx
    rol edx, 9
    call sum
    mov eax, 0xCA0000E4
    out 0xE4, eax
    mov eax, 0x3E58F8E2
    call ini
    mov ebx, 0x22
    mov esi, 0x59
    mov edi, 0x245
    mov ebp, 0x58
    mov edx, 0xF63D9F9D
    mov ecx, 0x69F831A7
    mov eax, 0x5C16E82D
    mov al, 0
    out 0x92, al
    mov di, 0x18
    mov cx, 3
    mov eax, [es:bp+0xFFC0]
    rep stosb
    add edx, esi
    rol edx, 4
    add edx, edi
    rol edx, 1
    mov [fs:ebx+esi*2+0xFFFFFF3A], ecx
    mov al, 2
    out 0x92, al
    mov [fs:ebp+0xFFFB2], ecx
    or eax, [ds:ebx+edi*1+0xFFFFFFEA]
    xor edx, eax
    rol edx, 5
    call sum
    mov eax, 0xCA0000E5
    out 0xE4, eax
    mov eax, 0xD57E3090
    call ini
    mov ebx, 0x19
    mov esi, 0x1A9
    mov edi, 0x6D
    mov ebp, 0x7
    mov edx, 0xFC8CBDC0
    mov ecx, 0x998D9A8E
    mov eax, 0xFF3E9A7D
    mov al, 0
    out 0x92, al
    mov eax, [0x39]
    add edx, eax
    rol edx, 11
    mov al, 2
    out 0x92, al
    mov [fs:ebx+0xFFFF7], ch
    movsx ecx, byte [fs:dword 0x10000A]
    sub edx, ecx
    rol edx, 3
    mov al, 0
    out 0x92, al
    xchg [fs:ebp+esi*1+0xFFE53], eax
    add edx, eax
    rol edx, 5
    call sum
    mov eax, 0xCA0000E6
    out 0xE4, eax
    mov eax, 0xDDA0805C
    call ini
    mov ebx, 0x35
    mov esi, 0xB
    mov edi, 0x26
    mov ebp, 0x18A
    mov edx, 0xD674D3A2
    mov ecx, 0xC9299875
    mov eax, 0x4418C90F
    mov ah, [bx+di+0xFFD6]
    mov al, 0
    out 0x92, al
    mov dword [0x0], 0x58A0D540
    lock and dword [es:di+0xFFDC], 0xF
    or dword [fs:dword 0x10000E], 0x63
    mov al, 254
    out 0x92, al
    mov ah, [es:0x9]
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8009
    call Lc51
    jmp short Lc51_
Lc51:
    mov eax, ecx
    ret
Lc51_:
    push dword [es:0x12]
    push word [fs:esi+ebx*4+0xFFF3D]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA0000E7
    out 0xE4, eax
    mov eax, 0xA31C92A7
    call ini
    mov ebx, 0x78
    mov esi, 0x61
    mov edi, 0x75
    mov ebp, 0x139
    mov edx, 0x49E6F114
    mov ecx, 0x26AB0C67
    mov eax, 0x7172C404
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    imul ecx, [fs:edi+0xFFF82]
    add edx, ecx
    rol edx, 12
    mov al, 2
    out 0x92, al
    push gs
    lgs ax, [es:0x1A]
    mov cx, gs
    pop gs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 2
    add edx, eax
    rol edx, 10
    mov al, 0
    out 0x92, al
    fild qword [es:bx+0xFF97]
    mov al, 2
    out 0x92, al
    fstp qword [es:bx+0xFF9E]
    cmp cx, [fs:dword 0x100000]
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 11
    mov al, 249
    out 0x92, al
    or ax, [es:ebx+0xFFFFFF8E]
    sub edx, eax
    rol edx, 11
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    mov [es:0x1], ch
    call sum
    mov eax, 0xCA0000E8
    out 0xE4, eax
    mov eax, 0xDA0EEAFA
    call ini
    mov ebx, 0x28
    mov esi, 0x6A
    mov edi, 0x2
    mov ebp, 0xD9
    mov edx, 0xF81E4B3A
    mov ecx, 0x509DFF7D
    mov eax, 0x44290627
    mov al, 0
    out 0x92, al
    mov eax, [es:bp+0xFF38]
    sub edx, eax
    rol edx, 15
    mov ax, 0xFF02
    out 0x92, ax
    mov ch, [0x26]
    add edx, ecx
    rol edx, 2
    lock xadd [ds:bp+0xFF33], eax
    xor edx, eax
    rol edx, 14
    mov al, 0
    out 0x92, al
    btc dword [es:bp+0xFF3F], 26
    sbb eax, eax
    sub edx, eax
    rol edx, 4
    mov al, 2
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x3D
    enter 4, 0
    mov eax, [bp+0]
    leave
    enter 4, 0
    mov eax, [bp+0]
    leave
    pushad
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pushaw
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    mov al, 249
    out 0x92, al
    push word 0x52DD
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov byte [es:0x1F], 0x16
    call sum
    mov eax, 0xCA0000E9
    out 0xE4, eax
    mov eax, 0x8196E958
    call ini
    mov ebx, 0x49
    mov esi, 0x3D6
    mov edi, 0x3C9
    mov ebp, 0x73
    mov edx, 0x72CA31AA
    mov ecx, 0x67B44994
    mov eax, 0x6F71BD5B
    mov al, 0
    out 0x92, al
    push gs
    lgs ax, [es:bx+si+0xFBFB]
    mov cx, gs
    pop gs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 7
    xor edx, eax
    rol edx, 11
    fild dword [bx+di+0xFBF0]
    fiadd dword [es:bx+0xFFBF]
    fstp dword [es:0xC]
    mov al, 2
    out 0x92, al
    mov si, 0x27
    mov di, 0x4
    mov cx, 10
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repne es cmpsd
    setz al
    add edx, eax
    rol edx, 14
    add edx, ecx
    rol edx, 12
    sub edx, esi
    rol edx, 15
    add edx, edi
    rol edx, 6
    mov al, 2
    out 0x92, al
    or eax, [es:bx+0xFFC8]
    add edx, eax
    rol edx, 11
    mov al, 249
    out 0x92, al
    mov di, 0x0
    stosd
    mov [es:0x29], eax
    call sum
    mov eax, 0xCA0000EA
    out 0xE4, eax
    mov eax, 0xCF60E474
    call ini
    mov ebx, 0xD
    mov esi, 0x2E
    mov edi, 0x25F
    mov ebp, 0x48
    mov edx, 0x50D10E43
    mov ecx, 0x3B6AA61F
    mov eax, 0x7B5C1E0A
    mov al, 0
    out 0x92, al
    shr byte [es:bx+0xFFF7], 6
    mov al, 254
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x21
    mov al, 0
    out 0x92, al
    pushaw
    mov al, 2
    out 0x92, al
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    cmp eax, ecx
    pushfd
    pop ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    fld qword [es:0x1E]
    fistp qword [es:bp+si+0xFFA9]
    xor byte [fs:ebx+0x27], al
    mov eax, [es:0x9]
    add edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA0000EB
    out 0xE4, eax
    mov eax, 0x1F65FDF5
    call ini
    mov ebx, 0x361
    mov esi, 0x3B
    mov edi, 0x3A
    mov ebp, 0xCC
    mov edx, 0x1A932B0A
    mov ecx, 0xE2BAF18B
    mov eax, 0xB19FA503
    mov al, 0
    out 0x92, al
    mov cx, [fs:edi+0xFFFD0]
    xor edx, ecx
    rol edx, 7
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x801A
    cmp eax, ecx
    pushfd
    pop ecx
    mov al, 2
    out 0x92, al
    push eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    imul ecx, [gs:bp+si+0xFEEF]
    xor edx, ecx
    rol edx, 7
    mov al, 0
    out 0x92, al
    mov byte [es:0x15], 0xF9
    mov di, 0xE
    mov cx, 4
    mov eax, [es:bp+0xFF74]
    repe scasd
    setz al
    sub edx, eax
    rol edx, 2
    sub edx, ecx
    rol edx, 10
    xor edx, edi
    rol edx, 14
    xor word [fs:dword 0x100039], ax
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push eax
    pop eax
    xor edx, eax
    rol edx, 13
    push dword 0xC1E8978B
    push eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    xor word [es:ebp+ebx*2+0xFFFFF879], ax
    call sum
    mov eax, 0xCA0000EC
    out 0xE4, eax
    mov eax, 0xF43A454D
    call ini
    mov ebx, 0x4A
    mov esi, 0x3F
    mov edi, 0x36B
    mov ebp, 0x22B
    mov edx, 0x1EEA71F0
    mov ecx, 0xB07F7ED6
    mov eax, 0x3933FB7A
    mov al, 0
    out 0x92, al
    xchg [ds:ebp+0xFFFFFDF5], al
    add edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    mov word [fs:dword 0x10000A], 0x458A
    mov al, 249
    out 0x92, al
    mov [es:edi+ebp*2+0xFFFFF851], cx
    mov al, 2
    out 0x92, al
    fild qword [es:di+0xFCB0]
    fstp tword [si+0xFFF4]
    mov ax, 0xFF00
    out 0x92, ax
    mov ecx, 0x3E
    btr [es:di+0xFC9E], cx
    sbb eax, eax
    add edx, eax
    rol edx, 12
    call sum
    mov eax, 0xCA0000ED
    out 0xE4, eax
    mov eax, 0x812693E7
    call ini
    mov ebx, 0xB
    mov esi, 0x72
    mov edi, 0x64
    mov ebp, 0x3F
    mov edx, 0x3F96560D
    mov ecx, 0xDE23C2A5
    mov eax, 0x72082631
    or eax, eax
    setnz byte [es:bx+si+0xFF91]
    cmp dword [fs:dword 0x100005], 0x2B2D1AB2
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 3
    mov ax, 0xFF00
    out 0x92, ax
    xchg [fs:edi+ebp*8+0xFFDA5], al
    add edx, eax
    rol edx, 5
    push word [ds:esi+0xFFFFFFA2]
    pop word [es:bx+0x15]
    call sum
    mov eax, 0xCA0000EE
    out 0xE4, eax
    mov eax, 0xEB89101A
    call ini
    mov ebx, 0x118
    mov esi, 0x64
    mov edi, 0x23
    mov ebp, 0x72
    mov edx, 0x15B5ECAA
    mov ecx, 0xE61880B
    mov eax, 0xA1638B67
    mov ax, 0xFF00
    out 0x92, ax
    xchg [0x1F], cl
    xor edx, ecx
    rol edx, 9
    push ds
    lds ax, [es:bp+0xFFA5]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 6
    add edx, eax
    rol edx, 12
    mov ax, [ds:edi+0x11]
    fld dword [es:bx+0xFF00]
    fistp qword [fs:dword 0xFFFF9]
    mov word [fs:ebx+esi*4+0xFFD65], 0xEBF1
    call sum
    mov eax, 0xCA0000EF
    out 0xE4, eax
    mov eax, 0x0303D6B3
    call ini
    mov ebx, 0x28F
    mov esi, 0x169
    mov edi, 0x34A
    mov ebp, 0x12
    mov edx, 0x79B4EB76
    mov ecx, 0xA151A9AE
    mov eax, 0x135F50A6
    mov al, 0
    out 0x92, al
    mov al, [es:si+0xFEA3]
    sub edx, eax
    rol edx, 3
    push dword [es:bp+di+0xFCB1]
    pop dword [si+0xFEA8]
    mov di, 0x16
    mov cx, 1
    repe scasb
    setz al
    sub edx, eax
    rol edx, 7
    add edx, ecx
    rol edx, 11
    sub edx, edi
    rol edx, 3
    mov ecx, [es:si+0xFEA9]
    sub edx, ecx
    rol edx, 12
    call sum
    mov eax, 0xCA0000F0
    out 0xE4, eax
    mov eax, 0x6A090654
    call ini
    mov ebx, 0x1EA
    mov esi, 0x7E
    mov edi, 0x54
    mov ebp, 0x2B
    mov edx, 0xAFC46AFB
    mov ecx, 0x2CB6E6D
    mov eax, 0x81E3441
    mov ax, 0xFF00
    out 0x92, ax
    mov al, [fs:dword 0x29]
    add edx, eax
    rol edx, 10
    mov ax, 0xFF02
    out 0x92, ax
    sub word [es:di+0xFFC1], 0x4A
    mov al, 0
    out 0x92, al
    or eax, eax
    setz byte [fs:esi+0xFFF7B]
    mov al, [es:esi+edi*2+0xFFFFFEFA]
    xor edx, eax
    rol edx, 7
    mov [es:0x17], ch
    mov al, 2
    out 0x92, al
    fld dword [es:ebp+0xFFFFFFEE]
    mov ax, 0xFF00
    out 0x92, ax
    fistp qword [fs:dword 0xFFFFB]
    std
    mov si, 0xFFF8
    mov di, 0x44
    mov cx, 16
    rep gs movsw
    cld
    mov ecx, 0x8F
    bt [es:si+0x2A], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 5
    call sum
    mov eax, 0xCA0000F1
    out 0xE4, eax
    mov eax, 0x6CA191DA
    call ini
    mov ebx, 0x28
    mov esi, 0x3C2
    mov edi, 0x346
    mov ebp, 0x26
    mov edx, 0x1369992C
    mov ecx, 0xFB245992
    mov eax, 0x38823102
    mov al, 0
    out 0x92, al
    nop
    nop
    mov [gs:bx+0xFFCA], ecx
    mov al, 2
    out 0x92, al
    fild dword [fs:ebx+0xFFFD8]
    fiadd dword [fs:esi+0xFFC44]
    fstp tword [es:si+0xFC7B]
    mov al, 0
    out 0x92, al
    push word [es:0x10]
    pop word [es:esi+ebp*8+0xFFFFFB19]
    std
    mov si, 0xFFFE
    mov di, 0x20
    gs movsw
    cld
    call sum
    mov eax, 0xCA0000F2
    out 0xE4, eax
    mov eax, 0xD955D7C2
    call ini
    mov ebx, 0x2E8
    mov esi, 0x6
    mov edi, 0x1D
    mov ebp, 0x77
    mov edx, 0x37B00CAB
    mov ecx, 0x5F3E51B4
    mov eax, 0xF6F254BE
    mov al, 0
    out 0x92, al
    fld qword [es:0x9]
    mov al, 2
    out 0x92, al
    fistp qword [es:di+0xFFE3]
    rol byte [es:si+0x17], 5
    mov al, 0
    out 0x92, al
    push dword [fs:edi+esi*2+0xFFFF8]
    pop dword [fs:esi+0x19]
    xadd [gs:ebp+esi*4+0xFF6B], ch
    xor edx, ecx
    rol edx, 6
    mov al, 2
    out 0x92, al
    mov [fs:dword 0x100002], al
    lock or word [fs:dword 0x100004], 0x6D
    xor ax, [0x1C]
    add edx, eax
    rol edx, 11
    fild qword [es:bx+si+0xFD24]
    mov al, 0
    out 0x92, al
    fstp dword [es:si+0x27]
    call sum
    mov eax, 0xCA0000F3
    out 0xE4, eax
    mov eax, 0x06D16960
    call ini
    mov ebx, 0x33
    mov esi, 0x4B
    mov edi, 0x60
    mov ebp, 0x1F
    mov edx, 0x3172AEDA
    mov ecx, 0xFF0F584E
    mov eax, 0xA2BF3081
    mov al, 0
    out 0x92, al
    xchg [bx+di+0xFF9C], ax
    sub edx, eax
    rol edx, 15
    mov cx, [es:bx+si+0xFF9C]
    xor edx, ecx
    rol edx, 9
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x34
    push dword 0x29F71060
    pushaw
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    call Lc52
    jmp short Lc52_
Lc52:
    ret
Lc52_:
    push dword [es:0x2]
    push dword 0xA9A33E5A
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA0000F4
    out 0xE4, eax
    mov eax, 0x19322C2B
    call ini
    mov ebx, 0xC
    mov esi, 0x63
    mov edi, 0x70
    mov ebp, 0x21
    mov edx, 0xB218CA18
    mov ecx, 0x8C0DF24
    mov eax, 0x7E85B3F7
    mov al, 0
    out 0x92, al
    mov [es:0x3], cx
    nop
    nop
    nop
    fild qword [es:bx+di+0xFF8E]
    mov al, 2
    out 0x92, al
    fistp qword [es:bp+0xFFE8]
    lock btc word [ds:bp+si+0xFF7C], 10
    sbb eax, eax
    sub edx, eax
    rol edx, 12
    mov al, 249
    out 0x92, al
    mov cl, [fs:dword 0x100018]
    xor edx, ecx
    rol edx, 2
    call sum
    mov eax, 0xCA0000F5
    out 0xE4, eax
    mov eax, 0xB1DD1081
    call ini
    mov ebx, 0x66
    mov esi, 0x27
    mov edi, 0x32
    mov ebp, 0x31
    mov edx, 0xA92826DB
    mov ecx, 0x21BCF346
    mov eax, 0xEF2B4218
    mov al, 0
    out 0x92, al
    fnstcw word [fs:dword 0x100006]
    sub byte [es:0x7], al
    xor eax, [es:bp+0x3]
    xor edx, eax
    rol edx, 15
    call sum
    mov eax, 0xCA0000F6
    out 0xE4, eax
    mov eax, 0x5FCCA4F9
    call ini
    mov ebx, 0x3B
    mov esi, 0x74
    mov edi, 0x239
    mov ebp, 0x3AA
    mov edx, 0xF666B58D
    mov ecx, 0x7539195
    mov eax, 0x238554F7
    mov di, 0xC
    mov cx, 1
    mov eax, [fs:edi+ebx*8+0xFFFFFE4E]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosw
    wbinvd
    mov al, 0
    out 0x92, al
    push dword [es:bx+0xFFE5]
    pop dword [es:esi+0xFFFFFFA4]
    mov al, 0
    out 0x92, al
    mov eax, [es:si+0xFFA0]
    mov al, 2
    out 0x92, al
    nop
    nop
    call sum
    mov eax, 0xCA0000F7
    out 0xE4, eax
    mov eax, 0x89E6E5EF
    call ini
    mov ebx, 0x1FD
    mov esi, 0x5B
    mov edi, 0x77
    mov ebp, 0x3A5
    mov edx, 0xBC278C3E
    mov ecx, 0x8DD4DD40
    mov eax, 0xC76798EC
    mov al, 0
    out 0x92, al
    mov si, 0x3
    mov di, 0x3
    mov cx, 4
    repne es cmpsd
    setz al
    add edx, eax
    rol edx, 10
    sub edx, ecx
    rol edx, 11
    xor edx, esi
    rol edx, 11
    add edx, edi
    rol edx, 5
    mov ax, [es:bx+0xFE13]
    sub edx, eax
    rol edx, 10
    mov ax, 0xFF02
    out 0x92, ax
    mov si, 0x18
    mov di, 0x3D
    mov cx, 1
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repe es cmpsb
    setz al
    sub edx, eax
    rol edx, 10
    add edx, ecx
    rol edx, 3
    xor edx, esi
    rol edx, 1
    add edx, edi
    rol edx, 5
    call sum
    mov eax, 0xCA0000F8
    out 0xE4, eax
    mov eax, 0x5CFE2483
    call ini
    mov ebx, 0x2DA
    mov esi, 0x59
    mov edi, 0x2
    mov ebp, 0x2B4
    mov edx, 0x4D3FC107
    mov ecx, 0x2D7C37FC
    mov eax, 0xC8E69E21
    mov al, 0
    out 0x92, al
    xor eax, [es:ebp+0xFFFFFD52]
    add edx, eax
    rol edx, 7
    mov al, 2
    out 0x92, al
    xor ecx, [es:bp+di+0xFD60]
    xor edx, ecx
    rol edx, 4
    mov [gs:bp+di+0xFD44], cx
    or eax, [es:bx+si+0xFCD5]
    sub edx, eax
    rol edx, 2
    mov byte [di+0x2A], 0x0
    call sum
    mov eax, 0xCA0000F9
    out 0xE4, eax
    mov eax, 0x24C85027
    call ini
    mov ebx, 0x24
    mov esi, 0x54
    mov edi, 0x3B1
    mov ebp, 0x16
    mov edx, 0x54A10505
    mov ecx, 0x3915D259
    mov eax, 0x49AF9BC3
    sub dword [fs:dword 0xFFFFC], eax
    lock add dword [es:di+0xFC7B], ecx
    mov al, 0
    out 0x92, al
    mov eax, [ds:bp+si+0xFF9C]
    sub edx, eax
    rol edx, 3
    mov si, 0x1E
    mov di, 0xE
    mov cx, 3
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsw
    xor edx, esi
    rol edx, 13
    add edx, edi
    rol edx, 7
    mov [es:si+0xFFF1], cx
    call sum
    mov eax, 0xCA0000FA
    out 0xE4, eax
    mov eax, 0xB283F74E
    call ini
    mov ebx, 0x58
    mov esi, 0xE
    mov edi, 0x49
    mov ebp, 0x29
    mov edx, 0xBCD2ABD4
    mov ecx, 0x18FF3F71
    mov eax, 0x92C9AEE5
    mov al, 0
    out 0x92, al
    mov di, 0x18
    mov cx, 12
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repe scasw
    setz al
    xor edx, eax
    rol edx, 1
    xor edx, ecx
    rol edx, 14
    xor edx, edi
    rol edx, 3
    sub ecx, [si+0x26]
    xor edx, ecx
    rol edx, 3
    push gs
    lgs eax, [fs:dword 0x100002]
    mov cx, gs
    pop gs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 10
    sub edx, eax
    rol edx, 14
    mov dword [bx+si+0xFFBF], 0x89D56C91
    nop
    nop
    mov di, 0xE
    mov cx, 0
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosb
    add edx, esi
    rol edx, 15
    sub edx, edi
    rol edx, 4
    mov al, 2
    out 0x92, al
    add eax, [es:bx+si+0xFFA3]
    sub edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA0000FB
    out 0xE4, eax
    mov eax, 0x16C89660
    call ini
    mov ebx, 0xF1
    mov esi, 0x2DB
    mov edi, 0x9
    mov ebp, 0x4C
    mov edx, 0x9EE0142F
    mov ecx, 0x10527BF5
    mov eax, 0xB1CAC453
    mov al, 0
    out 0x92, al
    std
    mov di, 0xB
    stosb
    sub edx, esi
    rol edx, 12
    sub edx, edi
    rol edx, 15
    cld
    mov [ds:bp+0xFFDC], ecx
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push dword 0x565EED9E
    call Lc53
    jmp short Lc53_
Lc53:
    nop
    ret
Lc53_:
    mov ax, 0xFF02
    out 0x92, ax
    pop dword [fs:esi+0xFFFFFD3B]
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov si, 0x17
    mov di, 0x13
    mov cx, 2
    rep es movsw
    sub byte [es:bp+di+0xFFAC], 0x2E
    mov al, 2
    out 0x92, al
    std
    mov di, 0x2D
    mov cx, 5
    mov eax, [es:bp+di+0xFF90]
    rep stosd
    cld
    mov al, 0
    out 0x92, al
    mov [fs:dword 0x10000A], eax
    mov al, 2
    out 0x92, al
    not dword [ds:bp+di+0xFFA6]
    call sum
    mov eax, 0xCA0000FC
    out 0xE4, eax
    mov eax, 0x99C47F5E
    call ini
    mov ebx, 0x49
    mov esi, 0x50
    mov edi, 0x18
    mov ebp, 0x3A
    mov edx, 0xEEA29F9
    mov ecx, 0x6C650822
    mov eax, 0xA6A5E776
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    mov ecx, 0xFFFFFFC4
    btc [es:0x17], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 4
    mov al, 2
    out 0x92, al
    mov ecx, 0x4B
    bt [es:0x14], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 12
    mov al, 2
    out 0x92, al
    fnstcw word [fs:esi+0xFFFFFFBD]
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    jmp short $+2
    mov al, 254
    out 0x92, al
    mov ecx, 0x18
    bts [fs:edi+ebx*4+0xFFFFFEE4], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 7
    mov al, 0
    out 0x92, al
    push dword [es:di+0x3]
    pop dword [fs:ebp+edi*4+0xFFF6A]
    call sum
    mov eax, 0xCA0000FD
    out 0xE4, eax
    mov eax, 0xD008D929
    call ini
    mov ebx, 0x381
    mov esi, 0x1D8
    mov edi, 0x11
    mov ebp, 0x74
    mov edx, 0x11560099
    mov ecx, 0x21226EBF
    mov eax, 0x478DD358
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    or eax, eax
    sets byte [es:bp+0xFFAC]
    mov al, 0
    out 0x92, al
    mov si, 0x1F
    mov di, 0x1B
    mov cx, 18
    repe es cmpsw
    setz al
    sub edx, eax
    rol edx, 2
    sub edx, ecx
    rol edx, 10
    xor edx, esi
    rol edx, 1
    xor edx, edi
    rol edx, 4
    nop
    nop
    call sum
    mov eax, 0xCA0000FE
    out 0xE4, eax
    mov eax, 0xDB9E7E34
    call ini
    mov ebx, 0x3D6
    mov esi, 0x29
    mov edi, 0xE2
    mov ebp, 0x0
    mov edx, 0x1408BDA5
    mov ecx, 0x4F9FB7C7
    mov eax, 0xD5C152A1
    fld qword [es:0x1]
    mov ax, 0xFF00
    out 0x92, ax
    fbstp tword [es:bp+0x12]
    mov al, 2
    out 0x92, al
    std
    mov di, 0x3F
    mov cx, 6
    repe scasb
    setz al
    xor edx, eax
    rol edx, 12
    add edx, ecx
    rol edx, 8
    sub edx, edi
    rol edx, 1
    cld
    mov si, 0x1
    mov di, 0x2
    mov cx, 3
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep movsd
    call sum
    mov eax, 0xCA0000FF
    out 0xE4, eax
    mov eax, 0x45185C58
    call ini
    mov ebx, 0x17E
    mov esi, 0x1ED
    mov edi, 0x10
    mov ebp, 0x5A
    mov edx, 0xCCED016A
    mov ecx, 0x8E8AD419
    mov eax, 0xBD1AC7A7
    push es
    les ax, [es:bp+di+0xFFA2]
    mov cx, es
    pop es
    movzx ecx, cx
    sub edx, ecx
    rol edx, 15
    sub edx, eax
    rol edx, 2
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFFC4], ax
    mov al, 2
    out 0x92, al
    push word [es:si+0xFE2A]
    pop ax
    sub edx, eax
    rol edx, 5
    push word [es:bx+0xFEC0]
    pop ax
    sub edx, eax
    rol edx, 9
    shrd [es:bx+si+0xFCA6], ecx, 9
    mov di, 0x36
    mov cx, 10
    mov eax, [es:di+0xFFCE]
    rep stosw
    xor edx, esi
    rol edx, 12
    sub edx, edi
    rol edx, 9
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8011
    enter 4, 0
    mov eax, [bp+0]
    leave
    push eax
    push cx
    pop cx
    sub edx, ecx
    rol edx, 15
    pop dword [gs:si+0xFE07]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000100
    out 0xE4, eax
    mov eax, 0x417C2345
    call ini
    mov ebx, 0x2CF
    mov esi, 0xC9
    mov edi, 0x4C
    mov ebp, 0x6E
    mov edx, 0x2E2C0328
    mov ecx, 0x7F3C13FB
    mov eax, 0x83EC528
    xchg [es:0x1C], cx
    add edx, ecx
    rol edx, 2
    mov al, 2
    out 0x92, al
    nop
    mov al, 254
    out 0x92, al
    xadd [es:0x28], ecx
    sub edx, ecx
    rol edx, 12
    mov al, 249
    out 0x92, al
    mov ch, [es:edi+edi*1+0xFFFFFF7D]
    sub edx, ecx
    rol edx, 5
    mov [es:0x6], ax
    mov ax, [es:di+0xFFD3]
    sub edx, eax
    rol edx, 10
    mov di, 0x13
    mov cx, 1
    mov eax, [es:0xD]
    repne scasb
    setz al
    xor edx, eax
    rol edx, 15
    xor edx, ecx
    rol edx, 3
    add edx, edi
    rol edx, 3
    mov ax, 0xFF02
    out 0x92, ax
    push word [es:ebx+0xFFFFFD3E]
    pop ax
    xor edx, eax
    rol edx, 2
    call sum
    mov eax, 0xCA000101
    out 0xE4, eax
    mov eax, 0xFFBEF4E1
    call ini
    mov ebx, 0x2A
    mov esi, 0x243
    mov edi, 0x1B1
    mov ebp, 0x1D
    mov edx, 0xC0641AD9
    mov ecx, 0x988FAA0D
    mov eax, 0xFA2491BB
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x26
    pushaw
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    cmp eax, ecx
    pushfd
    mov al, 0
    out 0x92, al
    pop ecx
    call Lc54
    jmp short Lc54_
Lc54:
    mov eax, ecx
    ret
Lc54_:
    call Lc55
    jmp short Lc55_
Lc55:
    nop
    ret
Lc55_:
    push word 0xC166
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:ebp+esi*8+0xFFFFEDD7], ecx
    wbinvd
    mov al, 2
    out 0x92, al
    fld qword [es:bx+si+0xFDD3]
    fstp qword [es:si+0xFDD8]
    neg byte [es:esi+0xFFFFFDD7]
    mov al, 0
    out 0x92, al
    push word [es:0xA]
    pop word [fs:dword 0xFFFFF]
    call sum
    mov eax, 0xCA000102
    out 0xE4, eax
    mov eax, 0x2CDD4FC7
    call ini
    mov ebx, 0x38
    mov esi, 0xB5
    mov edi, 0x63
    mov ebp, 0x22
    mov edx, 0xFB9F22CD
    mov ecx, 0x739A4C8A
    mov eax, 0xEEA9C6E8
    movsx ecx, word [es:bp+di+0xFF93]
    xor edx, ecx
    rol edx, 7
    mov al, 0
    out 0x92, al
    mov si, 0xFFF0
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    gs lodsd
    sub edx, eax
    rol edx, 4
    mov cx, [es:bp+0xFFF8]
    xor edx, ecx
    rol edx, 2
    std
    mov si, 0x4B
    mov di, 0x45
    mov cx, 16
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep es movsw
    xor edx, esi
    rol edx, 4
    sub edx, edi
    rol edx, 15
    cld
    mov [es:bx+di+0xFFBA], ecx
    mov [fs:ebx+0xFFFFFFCA], ecx
    mov ax, 0xFF02
    out 0x92, ax
    push word [es:bp+di+0xFFBD]
    pop cx
    xor edx, ecx
    rol edx, 2
    mov cx, [fs:dword 0x100039]
    sub edx, ecx
    rol edx, 1
    call sum
    mov eax, 0xCA000103
    out 0xE4, eax
    mov eax, 0x88AD10B0
    call ini
    mov ebx, 0x43
    mov esi, 0x111
    mov edi, 0x75
    mov ebp, 0x27
    mov edx, 0xE2C35B7
    mov ecx, 0x327BA36D
    mov eax, 0xCEBC06B2
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    push gs
    lgs eax, [fs:dword 0x10000B]
    mov cx, gs
    pop gs
    movzx ecx, cx
    add edx, ecx
    rol edx, 15
    add edx, eax
    rol edx, 6
    mov al, 2
    out 0x92, al
    fild word [fs:ebp+0xFFFCC]
    fbstp tword [es:bx+0xFFD0]
    xor ax, [fs:dword 0xFFFF4]
    xor edx, eax
    rol edx, 13
    fild qword [es:bp+di+0xFF86]
    fstp tword [fs:edi+esi*1+0xFFE7E]
    mov al, 249
    out 0x92, al
    and ecx, [es:edi+0xFFFFFFA2]
    xor edx, ecx
    rol edx, 11
    mov al, 2
    out 0x92, al
    xchg [es:bp+di+0xFF7D], ch
    xor edx, ecx
    rol edx, 6
    call sum
    mov eax, 0xCA000104
    out 0xE4, eax
    mov eax, 0xD7D09F77
    call ini
    mov ebx, 0x8
    mov esi, 0x31
    mov edi, 0x2B2
    mov ebp, 0x3C7
    mov edx, 0x5D903D60
    mov ecx, 0xD98AC835
    mov eax, 0x5BFFDD32
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    movsx ecx, word [es:0x10]
    sub edx, ecx
    rol edx, 4
    mov al, 2
    out 0x92, al
    fld dword [fs:ebx+0x10001D]
    fstp qword [es:di+0xFD6E]
    mov eax, [es:bp+0xFC42]
    xor edx, eax
    rol edx, 7
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    call Lc56
    jmp short Lc56_
Lc56:
    ret
Lc56_:
    cmp eax, ecx
    pushfw
    call Lc57
    jmp short Lc57_
Lc57:
    mov eax, ecx
    ret
Lc57_:
    pop ax
    mov al, 254
    out 0x92, al
    push word 0x8CE1
    pushaw
    mov al, 0
    out 0x92, al
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    xchg [es:si+0xFFE3], ch
    sub edx, ecx
    rol edx, 3
    mov [gs:bx+0xFFEC], ch
    call sum
    mov eax, 0xCA000105
    out 0xE4, eax
    mov eax, 0xC9342347
    call ini
    mov ebx, 0x1BC
    mov esi, 0x57
    mov edi, 0x13
    mov ebp, 0x15
    mov edx, 0xA3EB712A
    mov ecx, 0x5131D470
    mov eax, 0x2BEBBBFB
    mov al, 0
    out 0x92, al
    push word [es:0x5]
    pop word [fs:dword 0x100028]
    mov al, 0
    out 0x92, al
    mov [gs:bx+di+0xFE29], al
    mov al, 2
    out 0x92, al
    dec dword [es:0x8]
    mov al, 0
    out 0x92, al
    mov [di+0x18], ecx
    std
    mov di, 0x4B
    mov cx, 29
    mov eax, [fs:dword 0xFFFF6]
    rep stosb
    cld
    mov al, 2
    out 0x92, al
    mov al, [es:ebp+edi*4+0xFFFFFF53]
    sub edx, eax
    rol edx, 12
    fld qword [fs:ebx+ebx*1+0xFFC9E]
    mov al, 249
    out 0x92, al
    fistp qword [fs:esi+0xFFF9F]
    lock or word [es:bp+di+0xFFD8], cx
    call sum
    mov eax, 0xCA000106
    out 0xE4, eax
    mov eax, 0x53743D79
    call ini
    mov ebx, 0x28
    mov esi, 0x56
    mov edi, 0x119
    mov ebp, 0x2F
    mov edx, 0x752835D9
    mov ecx, 0x338795F7
    mov eax, 0xEB350636
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov si, 0x7
    mov cx, 7
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep es lodsd
    add edx, eax
    rol edx, 6
    sub edx, esi
    rol edx, 10
    sub edx, edi
    rol edx, 2
    mov [fs:esi+0xFFFE3], cx
    mov di, 0x18
    mov cx, 7
    repne scasd
    setz al
    xor edx, eax
    rol edx, 14
    sub edx, ecx
    rol edx, 1
    sub edx, edi
    rol edx, 2
    nop
    mov eax, [es:esi+0xFFFFFFE2]
    nop
    mov al, 2
    out 0x92, al
    mov ax, [es:bx+0xFFF2]
    mov ax, 0
    mov ss, ax
    mov sp, 0x38
    push ax
    push ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000107
    out 0xE4, eax
    mov eax, 0xA8970407
    call ini
    mov ebx, 0x1E0
    mov esi, 0x33
    mov edi, 0x3A7
    mov ebp, 0x6F
    mov edx, 0xD943BB9E
    mov ecx, 0x10928B79
    mov eax, 0x29589D4D
    mov al, 0
    out 0x92, al
    mov [fs:ebx+0xFFE13], eax
    fld qword [gs:bp+di+0xFBDF]
    fstp qword [fs:ebx+0xFFE12]
    mov ecx, 0xFFFFFFD2
    btr [es:bp+si+0xFF65], cx
    sbb eax, eax
    add edx, eax
    rol edx, 14
    mov [fs:ebp+0xFFF8B], ecx
    push es
    les eax, [fs:dword 0x16]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 5
    xor edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA000108
    out 0xE4, eax
    mov eax, 0xC103EA13
    call ini
    mov ebx, 0x60
    mov esi, 0x6
    mov edi, 0x3C7
    mov ebp, 0x36
    mov edx, 0x455093F1
    mov ecx, 0x553DE464
    mov eax, 0x1B5C9BC4
    mov al, 0
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    mov [es:bp+0xFFDF], cx
    mov al, 0
    out 0x92, al
    mov [es:di+0xFC46], ecx
    mov [si+0x18], cx
    mov [bx+0xFFCE], ecx
    mov al, 2
    out 0x92, al
    or ah, [fs:esi+0x100021]
    add edx, eax
    rol edx, 8
    fild dword [fs:dword 0xFFFF2]
    fistp qword [es:bx+0xFFB2]
    mov al, 0
    out 0x92, al
    mov ecx, 0xFFFFFFF2
    bt [es:bx+di+0xFBED], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 14
    call sum
    mov eax, 0xCA000109
    out 0xE4, eax
    mov eax, 0x4702E1E3
    call ini
    mov ebx, 0x4E
    mov esi, 0x79
    mov edi, 0x30
    mov ebp, 0x23
    mov edx, 0x4F9E7688
    mov ecx, 0xC0CBFE85
    mov eax, 0x47FDFC48
    jmp short $+2
    push dword [fs:ebx+esi*2+0xFFEB5]
    pop ecx
    add edx, ecx
    rol edx, 15
    bts dword [es:0x1F], 19
    sbb eax, eax
    add edx, eax
    rol edx, 2
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x801A
    mov al, 0
    out 0x92, al
    push ax
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 2
    out 0x92, al
    pushad
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    mov si, 0x1D
    mov di, 0x32
    mov cx, 20
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsb
    xor edx, esi
    rol edx, 6
    sub edx, edi
    rol edx, 12
    sub dword [es:bx+0xFFD1], eax
    call sum
    mov eax, 0xCA00010A
    out 0xE4, eax
    mov eax, 0xF2E432E9
    call ini
    mov ebx, 0x43
    mov esi, 0x14
    mov edi, 0x3F
    mov ebp, 0x17
    mov edx, 0xF92ED390
    mov ecx, 0xF4E3ED7
    mov eax, 0x8FBF4932
    mov al, 2
    out 0x92, al
    fild qword [es:ebp+0xFFFFFFF8]
    mov ax, 0xFF00
    out 0x92, ax
    fstp qword [es:0x1A]
    mov eax, [es:0x4]
    xor edx, eax
    rol edx, 8
    push word [ds:edi+ebx*4+0xFFFFFEC7]
    pop word [bx+0xFFE9]
    call sum
    mov eax, 0xCA00010B
    out 0xE4, eax
    mov eax, 0x59BB13A7
    call ini
    mov ebx, 0x103
    mov esi, 0x26E
    mov edi, 0x2A1
    mov ebp, 0x32
    mov edx, 0xB3E31206
    mov ecx, 0xB3D8AA6C
    mov eax, 0x45039BF8
    mov al, 0
    out 0x92, al
    mov [fs:esi+0xFFD97], eax
    mov ecx, [es:ebx+0xFFFFFF06]
    sub edx, ecx
    rol edx, 3
    std
    mov si, 0x1E
    mov di, 0x12
    mov cx, 11
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsb
    cld
    mov al, 0
    out 0x92, al
    or eax, eax
    setnz byte [es:ebx+ebp*8+0xFFFFFD7C]
    mov [es:bp+si+0xFFEA], ecx
    mov ax, [fs:dword 0xFFFF8]
    add edx, eax
    rol edx, 5
    push dword [gs:si+0xFFE6]
    pop eax
    sub edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA00010C
    out 0xE4, eax
    mov eax, 0x2995004A
    call ini
    mov ebx, 0x1E8
    mov esi, 0x3C
    mov edi, 0x63
    mov ebp, 0x3C
    mov edx, 0xEF7551FE
    mov ecx, 0x7FD23905
    mov eax, 0x3958D4C1
    mov si, 0x9
    mov cx, 0
    rep lodsb
    mov ecx, [es:bx+si+0xFE17]
    add edx, ecx
    rol edx, 13
    mov al, 0
    out 0x92, al
    mov eax, [es:si+0x2]
    mov al, 0
    out 0x92, al
    fild qword [fs:edi+0xFFFA3]
    mov al, 2
    out 0x92, al
    fistp qword [fs:ebx+0xFFE14]
    call sum
    mov eax, 0xCA00010D
    out 0xE4, eax
    mov eax, 0x50709A73
    call ini
    mov ebx, 0x56
    mov esi, 0x42
    mov edi, 0x7
    mov ebp, 0x4D
    mov edx, 0xB8F0A7E7
    mov ecx, 0x5D4F7506
    mov eax, 0x5138F195
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    xchg [fs:ebx+0xFFFB8], ecx
    sub edx, ecx
    rol edx, 13
    mov [es:bp+0xFFC4], eax
    mov [es:0x14], cx
    nop
    nop
    add ecx, [es:0x8]
    add edx, ecx
    rol edx, 2
    fild qword [es:bp+si+0xFF80]
    fstp qword [fs:esi+0xFFFCE]
    call sum
    mov eax, 0xCA00010E
    out 0xE4, eax
    mov eax, 0xF17C04E6
    call ini
    mov ebx, 0x209
    mov esi, 0x46
    mov edi, 0xC
    mov ebp, 0x20C
    mov edx, 0x529C7103
    mov ecx, 0x4B3871B3
    mov eax, 0xA191D525
    mov si, 0x0
    mov di, 0x22
    mov cx, 9
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep es movsw
    mov al, 2
    out 0x92, al
    not dword [es:bp+0xFE0A]
    nop
    nop
    call sum
    mov eax, 0xCA00010F
    out 0xE4, eax
    mov eax, 0x7FAE7926
    call ini
    mov ebx, 0x44
    mov esi, 0x7D
    mov edi, 0x1DF
    mov ebp, 0x7D
    mov edx, 0xC1D642
    mov ecx, 0x323ECA1C
    mov eax, 0x63225B55
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2A
    cmp eax, ecx
    pushfd
    cmp eax, ecx
    pushfw
    pop ax
    pop ecx
    call Lc58
    jmp short Lc58_
Lc58:
    ret
Lc58_:
    mov al, 0
    out 0x92, al
    push eax
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov eax, [fs:dword 0x10000E]
    xor edx, eax
    rol edx, 12
    neg dword [es:edi+0xFFFFFE21]
    call sum
    mov eax, 0xCA000110
    out 0xE4, eax
    mov eax, 0xD957A784
    call ini
    mov ebx, 0x200
    mov esi, 0x3B
    mov edi, 0x47
    mov ebp, 0xB
    mov edx, 0x97D74B65
    mov ecx, 0xED5A260C
    mov eax, 0x3FFE4A41
    mov al, 249
    out 0x92, al
    mov al, 2
    out 0x92, al
    imul ecx, [bx+di+0xFDCE]
    sub edx, ecx
    rol edx, 15
    mov al, 0
    out 0x92, al
    nop
    nop
    mov al, 2
    out 0x92, al
    nop
    nop
    mov [es:di+0xFFC2], eax
    call sum
    mov eax, 0xCA000111
    out 0xE4, eax
    mov eax, 0xAE9BB1A9
    call ini
    mov ebx, 0x7E
    mov esi, 0x4B
    mov edi, 0x73
    mov ebp, 0x43
    mov edx, 0x73E4001B
    mov ecx, 0xACD90020
    mov eax, 0x7D2BFF15
    mov al, 249
    out 0x92, al
    or dword [ds:esi+ebp*2+0xFFFFFF37], 0x11
    mov al, 2
    out 0x92, al
    mov eax, [es:si+0xFFCA]
    lock cmpxchg [es:si+0xFFB9], ecx
    xor edx, eax
    rol edx, 7
    mov al, 249
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    enter 4, 0
    mov eax, [bp+0]
    leave
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000112
    out 0xE4, eax
    mov eax, 0x4739D71F
    call ini
    mov ebx, 0x22
    mov esi, 0x7A
    mov edi, 0x39
    mov ebp, 0x48
    mov edx, 0x3256D447
    mov ecx, 0x635AC8DA
    mov eax, 0xFF5C4AC5
    mov al, 0
    out 0x92, al
    mov al, 249
    out 0x92, al
    fild word [es:0x17]
    fstp qword [es:ebx+ebx*1+0xFFFFFFDC]
    fld qword [si+0xFF96]
    fistp qword [es:bx+si+0xFFA0]
    std
    mov di, 0x38
    mov cx, 30
    mov eax, [es:ebp+0xFFFFFFCE]
    repe scasb
    setz al
    add edx, eax
    rol edx, 3
    sub edx, ecx
    rol edx, 6
    sub edx, edi
    rol edx, 10
    cld
    mov al, 2
    out 0x92, al
    fild qword [es:bp+0xFFB8]
    mov al, 0
    out 0x92, al
    fistp qword [es:esi+ebp*1+0xFFFFFF53]
    call sum
    mov eax, 0xCA000113
    out 0xE4, eax
    mov eax, 0xFF743D5E
    call ini
    mov ebx, 0x3F
    mov esi, 0x5C
    mov edi, 0x32
    mov ebp, 0x7
    mov edx, 0x7413BC04
    mov ecx, 0x3E379716
    mov eax, 0x2BC985EF
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    mov [si+0xFFAC], ax
    fild dword [es:0x7]
    fstp tword [es:ebx+0xFFFFFFD1]
    mov ax, 0xFF02
    out 0x92, ax
    mov eax, [es:bp+si+0xFFA1]
    cmpxchg [es:bx+si+0xFF79], ecx
    add edx, eax
    rol edx, 10
    mov al, 2
    out 0x92, al
    cmp ecx, [es:bp+0x8]
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 12
    mov al, 0
    out 0x92, al
    mov eax, [es:bx+0xFFDD]
    mov [fs:ebp+ebp*8+0xFFFC4], ax
    xchg [fs:ebx+0xFFFD0], cx
    add edx, ecx
    rol edx, 13
    fld qword [es:ebp+0xD]
    fistp qword [es:si+0xFFC9]
    call sum
    mov eax, 0xCA000114
    out 0xE4, eax
    mov eax, 0x0A8A9939
    call ini
    mov ebx, 0x134
    mov esi, 0x295
    mov edi, 0x71
    mov ebp, 0x40
    mov edx, 0xE4C74815
    mov ecx, 0xB21B80C
    mov eax, 0x41AD9734
    mov ecx, 0x9B
    btr [es:di+0xFF92], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 5
    or eax, eax
    setnz byte [es:0x1F]
    mov [es:edi+edi*2+0xFFFFFECD], cl
    mov si, 0x10
    mov di, 0x1D
    mov cx, 35
    rep es movsb
    xor edx, esi
    rol edx, 8
    add edx, edi
    rol edx, 9
    push word [fs:dword 0xFFFFA]
    pop cx
    sub edx, ecx
    rol edx, 5
    call sum
    mov eax, 0xCA000115
    out 0xE4, eax
    mov eax, 0xC40EFFC1
    call ini
    mov ebx, 0x24
    mov esi, 0x190
    mov edi, 0x28
    mov ebp, 0x28
    mov edx, 0x483AF2DA
    mov ecx, 0xDC05E91F
    mov eax, 0x5A5A9D08
    mov al, 0
    out 0x92, al
    add dword [es:esi+0xFFFFFE87], 0xF
    mov si, 0x26
    mov di, 0x24
    mov cx, 10
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsd
    mov al, 0
    out 0x92, al
    mov word [es:edi+0xFFFFFFB8], 0xA795
    mov [es:ebp+esi*8+0xFFFFFD88], cx
    call sum
    mov eax, 0xCA000116
    out 0xE4, eax
    mov eax, 0xE5C248B3
    call ini
    mov ebx, 0x54
    mov esi, 0x143
    mov edi, 0x7
    mov ebp, 0x69
    mov edx, 0x85EA9FC3
    mov ecx, 0xED25FC3D
    mov eax, 0xEF264D23
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ecx, 0xFFFFFFD2
    bts [fs:dword 0xFFFFA], cx
    sbb eax, eax
    add edx, eax
    rol edx, 6
    mov [es:si+0xFECD], ch
    mov al, 2
    out 0x92, al
    mov di, 0xB
    mov cx, 0
    mov eax, [fs:dword 0x100003]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosd
    lock or dword [es:0x18], eax
    fild dword [es:0x1C]
    fstp qword [es:ebx+esi*4+0xFFFFFABA]
    call sum
    mov eax, 0xCA000117
    out 0xE4, eax
    mov eax, 0x948D0D9F
    call ini
    mov ebx, 0x71
    mov esi, 0x7
    mov edi, 0x54
    mov ebp, 0x51
    mov edx, 0xC21D12C
    mov ecx, 0x74F97034
    mov eax, 0xEBE762AE
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFFC2], eax
    push dword [es:si+0x16]
    pop dword [fs:esi+ebx*8+0xFFC7F]
    sub cx, [es:edi+edi*2+0xFFFFFF1E]
    xor edx, ecx
    rol edx, 4
    cmp ax, [es:esi+0xFFFFFFFC]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 12
    mov [es:bp+di+0xFF7B], ah
    mov ecx, [es:di+0xFFC6]
    mov si, 0x38
    mov di, 0x23
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    es movsd
    add edx, esi
    rol edx, 6
    sub edx, edi
    rol edx, 1
    call sum
    mov eax, 0xCA000118
    out 0xE4, eax
    mov eax, 0x123FE6E1
    call ini
    mov ebx, 0x60
    mov esi, 0xA
    mov edi, 0x68
    mov ebp, 0x4A
    mov edx, 0x87795CED
    mov ecx, 0x9B7DD230
    mov eax, 0xBF85BD40
    mov al, 0
    out 0x92, al
    mov ecx, [fs:edi+ebx*8+0xFFC99]
    xor edx, ecx
    rol edx, 12
    or word [es:bp+0xFFBE], ax
    mov ax, 0
    mov ss, ax
    mov sp, 0x3C
    cmp eax, ecx
    pushfd
    pop ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000119
    out 0xE4, eax
    mov eax, 0x0F7A36D2
    call ini
    mov ebx, 0x7A
    mov esi, 0x2E
    mov edi, 0x2B2
    mov ebp, 0x1F9
    mov edx, 0xC18C012B
    mov ecx, 0x7A943EEF
    mov eax, 0x6F655F96
    fld dword [es:si+0xFFF0]
    fistp qword [ds:ebp+0xFFFFFE1F]
    push word [es:di+0xFD6B]
    pop word [es:0x49]
    nop
    mov eax, [es:0x13]
    sub edx, eax
    rol edx, 6
    call sum
    mov eax, 0xCA00011A
    out 0xE4, eax
    mov eax, 0x8D8736C1
    call ini
    mov ebx, 0x53
    mov esi, 0x78
    mov edi, 0x7B
    mov ebp, 0x43
    mov edx, 0x1BDC560C
    mov ecx, 0x740AC2FB
    mov eax, 0xA17436B5
    add word [es:bx+di+0xFF36], cx
    fild qword [bx+di+0xFF52]
    fbstp tword [es:0x14]
    mov al, [gs:ebx+0xFFAB]
    xor edx, eax
    rol edx, 13
    mov al, 0
    out 0x92, al
    mov [ds:bp+si+0xFF7C], eax
    mov cx, [es:bx+0xFFB5]
    sub edx, ecx
    rol edx, 5
    call sum
    mov eax, 0xCA00011B
    out 0xE4, eax
    mov eax, 0x35D00E43
    call ini
    mov ebx, 0x4A
    mov esi, 0x305
    mov edi, 0x8
    mov ebp, 0x64
    mov edx, 0xA2381DA3
    mov ecx, 0x9181CFD9
    mov eax, 0xAAED1394
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [es:ebp+0xFFFFFFBA], ecx
    jmp short $+2
    mov al, 0
    out 0x92, al
    mov ch, [es:bp+0xFFB5]
    add edx, ecx
    rol edx, 8
    mov ecx, 0x41
    btr [es:bp+di+0xFFB1], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 5
    xor ax, [es:di+0x13]
    add edx, eax
    rol edx, 10
    xchg [es:bp+si+0xFCAA], cx
    xor edx, ecx
    rol edx, 7
    mov eax, [fs:dword 0x10000E]
    cmpxchg [es:edi+edi*8+0xFFFFFFB8], ecx
    sub edx, eax
    rol edx, 1
    call sum
    mov eax, 0xCA00011C
    out 0xE4, eax
    mov eax, 0x770E8CB0
    call ini
    mov ebx, 0x70
    mov esi, 0x73
    mov edi, 0x2
    mov ebp, 0x27A
    mov edx, 0x28C08882
    mov ecx, 0x6E450FAB
    mov eax, 0x51C3E3AE
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    or eax, [ds:edi+ebx*8+0xFFFFFC88]
    xor edx, eax
    rol edx, 1
    fld dword [fs:esi+0xFFFFFFBF]
    mov al, 254
    out 0x92, al
    fistp qword [gs:bx+0xFF84]
    mov al, 0
    out 0x92, al
    and dword [fs:dword 0x1C], ecx
    mov al, 2
    out 0x92, al
    sub ecx, [es:si+0xFFA1]
    sub edx, ecx
    rol edx, 2
    mov al, 0
    out 0x92, al
    fld qword [es:bx+0xFF96]
    mov al, 2
    out 0x92, al
    fstp qword [es:ebx+0xFFFFFF9B]
    call sum
    mov eax, 0xCA00011D
    out 0xE4, eax
    mov eax, 0x6C83C0B2
    call ini
    mov ebx, 0x54
    mov esi, 0x2A
    mov edi, 0x7
    mov ebp, 0x8C
    mov edx, 0xB3C08C7E
    mov ecx, 0x90C241A3
    mov eax, 0xB032636F
    mov al, 0
    out 0x92, al
    mov [fs:edi+ebp*4+0xFFDC3], ecx
    mov si, 0x3B
    mov di, 0x29
    es movsd
    xor edx, esi
    rol edx, 5
    sub edx, edi
    rol edx, 10
    inc dword [es:0x3F]
    mov eax, [es:bp+di+0xFF61]
    add edx, eax
    rol edx, 14
    mov al, 2
    out 0x92, al
    mov [es:0x6], eax
    mov cx, [es:ebx+ebx*1+0xFFFFFF77]
    add edx, ecx
    rol edx, 11
    mov eax, [gs:bp+di+0xFF40]
    mov al, 0
    out 0x92, al
    mov [es:0x11], ax
    call sum
    mov eax, 0xCA00011E
    out 0xE4, eax
    mov eax, 0xE9D8F3E0
    call ini
    mov ebx, 0x2F
    mov esi, 0x13
    mov edi, 0x69
    mov ebp, 0x3C
    mov edx, 0xD04723F7
    mov ecx, 0xBCF35A65
    mov eax, 0xAD4FB682
    and ecx, [es:bp+0xFFE4]
    add edx, ecx
    rol edx, 2
    mov al, 249
    out 0x92, al
    mov word [es:di+0xFFA0], 0xAB70
    mov al, 254
    out 0x92, al
    mov eax, [es:bp+di+0xFF7D]
    add edx, eax
    rol edx, 9
    mov cx, [si+0xFFEE]
    nop
    nop
    nop
    std
    mov di, 0x3C
    mov cx, 11
    mov eax, [es:bp+si+0xFFBE]
    rep stosw
    cld
    mov [0x34], cl
    call sum
    mov eax, 0xCA00011F
    out 0xE4, eax
    mov eax, 0x6313EC9F
    call ini
    mov ebx, 0x36
    mov esi, 0x18
    mov edi, 0x4F
    mov ebp, 0x14
    mov edx, 0x8C53514B
    mov ecx, 0x399E8B1E
    mov eax, 0x3D3BC639
    mov al, 0
    out 0x92, al
    fnstcw word [es:bx+si+0xFFD2]
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8014
    mov al, 2
    out 0x92, al
    push ecx
    cmp eax, ecx
    pushfd
    mov al, 0
    out 0x92, al
    cmp eax, ecx
    pushfw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov eax, [es:esi+0x0]
    add edx, eax
    rol edx, 11
    call sum
    mov eax, 0xCA000120
    out 0xE4, eax
    mov eax, 0x5038AF6F
    call ini
    mov ebx, 0x156
    mov esi, 0x2DD
    mov edi, 0x311
    mov ebp, 0x3
    mov edx, 0x4CD2C1E9
    mov ecx, 0x75C296F5
    mov eax, 0x38895031
    cmp word [es:0xC], 0x19C2
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 8
    lock xor dword [es:0x24], 0x7D
    mov al, 0
    out 0x92, al
    push dword [es:bp+0xE]
    pop dword [es:ebp+esi*1+0xFFFFFD2D]
    mov al, 0
    out 0x92, al
    lock inc dword [es:0x12]
    mov al, 2
    out 0x92, al
    mov eax, [es:bx+0xFEAA]
    sub edx, eax
    rol edx, 11
    add eax, [fs:dword 0x100009]
    add edx, eax
    rol edx, 1
    mov [fs:esi+esi*8+0xFFFFE66F], ecx
    call sum
    mov eax, 0xCA000121
    out 0xE4, eax
    mov eax, 0xFA0AB8A8
    call ini
    mov ebx, 0x15B
    mov esi, 0x66
    mov edi, 0x50
    mov ebp, 0x1B7
    mov edx, 0xBE04F3
    mov ecx, 0x6CC41246
    mov eax, 0x59A60E7A
    mov al, 0
    out 0x92, al
    mov ecx, 0xFFFFFFBA
    bts [fs:dword 0xFFFFF], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 15
    xor ecx, [es:0x1D]
    add edx, ecx
    rol edx, 2
    mov [es:bp+0xFE7F], ax
    mov [es:bx+si+0xFE7B], eax
    mov di, 0x37
    stosd
    mov al, 2
    out 0x92, al
    mov ecx, [si+0xFFA7]
    add edx, ecx
    rol edx, 9
    mov [es:0x2], ah
    call sum
    mov eax, 0xCA000122
    out 0xE4, eax
    mov eax, 0x8BE224B1
    call ini
    mov ebx, 0x50
    mov esi, 0x11
    mov edi, 0x2D
    mov ebp, 0x75
    mov edx, 0xE03E2B06
    mov ecx, 0xB62CC337
    mov eax, 0x342E05E0
    mov al, 2
    out 0x92, al
    mov [es:si+0x7], cl
    mov ecx, 0xFFFFFFB3
    bt [0x3C], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 6
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    mov al, 0
    out 0x92, al
    push dword 0xD09BA76D
    pop eax
    add edx, eax
    rol edx, 9
    enter 4, 0
    mov eax, [bp+0]
    leave
    push dword [fs:dword 0x6]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    and dword [es:bp+si+0xFF99], 0x61
    mov [es:bp+0xFF9E], ah
    jmp short $+2
    mov ax, 0xFF00
    out 0x92, ax
    std
    mov si, 0x3E
    mov di, 0x45
    mov cx, 8
    rep es movsd
    sub edx, esi
    rol edx, 1
    xor edx, edi
    rol edx, 14
    cld
    call sum
    mov eax, 0xCA000123
    out 0xE4, eax
    mov eax, 0x7B5C749D
    call ini
    mov ebx, 0x44
    mov esi, 0x7C
    mov edi, 0xC9
    mov ebp, 0x77
    mov edx, 0x32B4F1F9
    mov ecx, 0x6E74B4DE
    mov eax, 0x195FDEB1
    mov si, 0x1
    mov di, 0x2D
    mov cx, 13
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repe es cmpsw
    setz al
    sub edx, eax
    rol edx, 1
    add edx, ecx
    rol edx, 4
    add edx, esi
    rol edx, 4
    add edx, edi
    rol edx, 6
    mov eax, [fs:dword 0xFFFFF]
    xor edx, eax
    rol edx, 8
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8005
    push word [es:bp+0xFFAE]
    pop ax
    add edx, eax
    rol edx, 7
    push cx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    and ecx, [fs:dword 0x34]
    sub edx, ecx
    rol edx, 2
    call sum
    mov eax, 0xCA000124
    out 0xE4, eax
    mov eax, 0x89F9E8BB
    call ini
    mov ebx, 0x77
    mov esi, 0x77
    mov edi, 0x285
    mov ebp, 0x28
    mov edx, 0xBF62198B
    mov ecx, 0xB900BC8
    mov eax, 0x8C894052
    mov al, 0
    out 0x92, al
    sub ah, [fs:edi+0xFFD78]
    xor edx, eax
    rol edx, 11
    mov al, 254
    out 0x92, al
    mov cl, [es:edi+0xFFFFFD96]
    xor edx, ecx
    rol edx, 15
    fild qword [es:bx+si+0xFF40]
    fstp dword [es:ebp+0x24]
    mov ecx, [es:0x1A]
    call sum
    mov eax, 0xCA000125
    out 0xE4, eax
    mov eax, 0x98155DC0
    call ini
    mov ebx, 0x2B4
    mov esi, 0x27
    mov edi, 0xB8
    mov ebp, 0x3A
    mov edx, 0x9A7D625C
    mov ecx, 0xD8FB6F57
    mov eax, 0x2EE29D7B
    mov al, 0
    out 0x92, al
    mov ax, [fs:ebp+edi*8+0xFFA41]
    xor edx, eax
    rol edx, 8
    wbinvd
    mov cx, [es:edi+ebx*8+0xFFFFE9A8]
    sub edx, ecx
    rol edx, 5
    mov [es:bp+0xFFDD], ah
    mov ax, [gs:bp+0xFFC1]
    sub edx, eax
    rol edx, 6
    mov ax, 0
    mov ss, ax
    mov sp, 0x40
    push word [es:0x12]
    push dword 0x8FC51A14
    pop dword [es:0x1F]
    pop ax
    xor edx, eax
    rol edx, 14
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 2
    out 0x92, al
    cmp eax, ecx
    pushfw
    push word 0x7D63
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    add ax, [es:ebp+0x10]
    add edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA000126
    out 0xE4, eax
    mov eax, 0xFB81D32A
    call ini
    mov ebx, 0x1
    mov esi, 0x8
    mov edi, 0x53
    mov ebp, 0x23B
    mov edx, 0x7D43CC33
    mov ecx, 0x360B78A9
    mov eax, 0x39CD169F
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov si, 0x20
    es lodsb
    sub edx, eax
    rol edx, 8
    cmp cx, [fs:ebx+ebx*2+0x100028]
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 12
    mov al, 0
    out 0x92, al
    fild word [es:bp+si+0xFDB4]
    fistp qword [es:ebp+ebx*4+0xFFFFFDD8]
    mov al, 2
    out 0x92, al
    bts word [es:0x5], 6
    sbb eax, eax
    add edx, eax
    rol edx, 14
    mov ax, 0xFF00
    out 0x92, ax
    inc byte [fs:ebx+edi*4+0xFFEB6]
    mov cl, [es:edi+ebp*2+0xFFFFFB38]
    call sum
    mov eax, 0xCA000127
    out 0xE4, eax
    mov eax, 0x8B191859
    call ini
    mov ebx, 0x4
    mov esi, 0x1C
    mov edi, 0x251
    mov ebp, 0x12
    mov edx, 0xB5EAF338
    mov ecx, 0xB16AA0F
    mov eax, 0x25C22BCE
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x100007], 0xAF9D22FE
    mov al, 0
    out 0x92, al
    or eax, eax
    setnz byte [es:bp]
    mov ch, [ds:ebx+0x36]
    add edx, ecx
    rol edx, 1
    add ecx, [es:bp+0x9]
    xor edx, ecx
    rol edx, 5
    mov al, 2
    out 0x92, al
    mov di, 0x31
    mov cx, 7
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosd
    mov al, 2
    out 0x92, al
    push dword [es:bx+0x47]
    pop eax
    add edx, eax
    rol edx, 6
    mov al, 0
    out 0x92, al
    mov di, 0x15
    mov cx, 0
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosb
    call sum
    mov eax, 0xCA000128
    out 0xE4, eax
    mov eax, 0x4600D451
    call ini
    mov ebx, 0x38
    mov esi, 0x11
    mov edi, 0x1AC
    mov ebp, 0x3
    mov edx, 0x6C0E4B10
    mov ecx, 0xB5592F5
    mov eax, 0x86EF9DA6
    mov al, 0
    out 0x92, al
    fild qword [es:ebx+edi*1+0xFFFFFE3C]
    fistp qword [es:di+0xFE63]
    ror dword [es:0xA], 5
    mov al, 2
    out 0x92, al
    and cl, [es:bx+0xFFDA]
    sub edx, ecx
    rol edx, 11
    mov ax, 0xFF02
    out 0x92, ax
    fld dword [es:bx+0xFFCB]
    mov al, 0
    out 0x92, al
    fstp tword [fs:dword 0x29]
    push word [fs:dword 0x10002C]
    pop cx
    add edx, ecx
    rol edx, 6
    call sum
    mov eax, 0xCA000129
    out 0xE4, eax
    mov eax, 0x57299D04
    call ini
    mov ebx, 0x4
    mov esi, 0x18
    mov edi, 0x4E
    mov ebp, 0xF
    mov edx, 0x2D836E2E
    mov ecx, 0x350069E6
    mov eax, 0xBC3559B8
    mov al, 0
    out 0x92, al
    mov di, 0x17
    mov eax, [fs:ebx+0x100008]
    stosb
    add edx, esi
    rol edx, 11
    sub edx, edi
    rol edx, 7
    mov ecx, 0xC1
    btc [fs:ebx+esi*1+0xFFFE0], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 13
    mov al, 2
    out 0x92, al
    std
    mov si, 0x21
    mov cx, 27
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep lodsb
    sub edx, eax
    rol edx, 5
    cld
    mov byte [es:bp+di+0xFFF5], 0x2B
    add dword [es:bx+0x9], 0x20
    mov al, 2
    out 0x92, al
    btr word [es:bx+si+0x2], 7
    sbb eax, eax
    xor edx, eax
    rol edx, 9
    mov di, 0x28
    mov cx, 10
    mov eax, [es:bx+0x5]
    repne scasd
    setz al
    sub edx, eax
    rol edx, 12
    xor edx, ecx
    rol edx, 1
    add edx, edi
    rol edx, 11
    call sum
    mov eax, 0xCA00012A
    out 0xE4, eax
    mov eax, 0xDFE691A1
    call ini
    mov ebx, 0x20
    mov esi, 0xE
    mov edi, 0x3B0
    mov ebp, 0x6C
    mov edx, 0x9B25C06E
    mov ecx, 0xD5303F20
    mov eax, 0x4B32EF14
    mov ecx, [es:bx+si+0xFFE3]
    add edx, ecx
    rol edx, 9
    or eax, [es:0x15]
    xor edx, eax
    rol edx, 12
    lock and dword [gs:di+0xFC45], eax
    mov al, 2
    out 0x92, al
    mov di, 0x28
    mov cx, 8
    repne scasd
    setz al
    add edx, eax
    rol edx, 12
    xor edx, ecx
    rol edx, 11
    add edx, edi
    rol edx, 10
    mov al, 0
    out 0x92, al
    push gs
    lgs ax, [es:bx+si+0xFFDF]
    mov cx, gs
    pop gs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 4
    add edx, eax
    rol edx, 1
    fnstcw word [fs:dword 0x100001]
    mov ax, 0
    mov ss, ax
    mov sp, 0x3F
    push ax
    call Lc59
    jmp short Lc59_
Lc59:
    nop
    ret
Lc59_:
    call Lc60
    jmp short Lc60_
Lc60:
    nop
    ret
Lc60_:
    push cx
    mov al, 2
    out 0x92, al
    pop ax
    add edx, eax
    rol edx, 1
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00012B
    out 0xE4, eax
    mov eax, 0xB86E3D73
    call ini
    mov ebx, 0x13
    mov esi, 0x4E
    mov edi, 0x81
    mov ebp, 0x28
    mov edx, 0x6B7AF825
    mov ecx, 0x8253DED8
    mov eax, 0x87B88044
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8008
    cmp eax, ecx
    pushfw
    pop cx
    call Lc61
    jmp short Lc61_
Lc61:
    nop
    ret
Lc61_:
    mov ax, 0xFF02
    out 0x92, ax
    call Lc62
    jmp short Lc62_
Lc62:
    nop
    ret
Lc62_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [gs:di+0xFF78], ecx
    mov al, 0
    out 0x92, al
    add eax, [es:bx+si+0xFFBF]
    xor edx, eax
    rol edx, 7
    mov [es:di+0xFFC3], eax
    push gs
    lgs eax, [es:0x8]
    mov cx, gs
    pop gs
    movzx ecx, cx
    add edx, ecx
    rol edx, 10
    xor edx, eax
    rol edx, 8
    mov al, 2
    out 0x92, al
    mov ecx, 0x3A
    btc [es:di+0xFFB8], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 2
    xadd [fs:dword 0x10002A], eax
    sub edx, eax
    rol edx, 15
    mov al, 249
    out 0x92, al
    dec dword [fs:dword 0x10000A]
    call sum
    mov eax, 0xCA00012C
    out 0xE4, eax
    mov eax, 0xC97A82A6
    call ini
    mov ebx, 0x70
    mov esi, 0x5F
    mov edi, 0x26
    mov ebp, 0x17E
    mov edx, 0x8B78F48
    mov ecx, 0xCF8CD572
    mov eax, 0x26465601
    mov al, 0
    out 0x92, al
    mov di, 0x36
    mov cx, 6
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosd
    mov ah, [es:bx+di+0xFF75]
    xor edx, eax
    rol edx, 10
    fld qword [0x22]
    fstp qword [fs:ebp+0xFFE8E]
    call sum
    mov eax, 0xCA00012D
    out 0xE4, eax
    mov eax, 0xDA92AB91
    call ini
    mov ebx, 0x6F
    mov esi, 0x26
    mov edi, 0x34
    mov ebp, 0x2CC
    mov edx, 0xBE1FEADB
    mov ecx, 0x7369C094
    mov eax, 0x767B758
    mov al, 0
    out 0x92, al
    mov si, 0x17
    mov di, 0xD
    mov cx, 4
    rep es movsw
    mov [es:di+0x7], eax
    mov si, 0xFFDD
    mov di, 0x27
    mov cx, 6
    repne gs cmpsd
    setz al
    xor edx, eax
    rol edx, 6
    add edx, ecx
    rol edx, 15
    add edx, esi
    rol edx, 8
    sub edx, edi
    rol edx, 3
    imul ecx, [es:ebp+0xFFFFFD44]
    add edx, ecx
    rol edx, 15
    mov [es:0x13], eax
    mov al, 2
    out 0x92, al
    mov [es:bp+0xFD39], al
    push ds
    lds eax, [fs:ebx+0xFFF92]
    mov cx, ds
    pop ds
    movzx ecx, cx
    sub edx, ecx
    rol edx, 9
    sub edx, eax
    rol edx, 6
    mov word [fs:ebp+0xFFD32], 0x8D99
    call sum
    mov eax, 0xCA00012E
    out 0xE4, eax
    mov eax, 0xE9A54524
    call ini
    mov ebx, 0x374
    mov esi, 0x34F
    mov edi, 0x77
    mov ebp, 0x2
    mov edx, 0x60E4C603
    mov ecx, 0xE2447E8A
    mov eax, 0x9848639C
    mov al, 0
    out 0x92, al
    movsx ecx, byte [es:0x40]
    add edx, ecx
    rol edx, 12
    mov di, 0x1D
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    scasb
    setz al
    xor edx, eax
    rol edx, 11
    fild word [es:di+0xFFEE]
    mov al, 0
    out 0x92, al
    fistp qword [ds:bp+si+0xFCC3]
    mov al, 2
    out 0x92, al
    fild dword [es:di+0xFFE5]
    fiadd dword [fs:esi+esi*2+0xFF613]
    fbstp tword [fs:esi+ebx*8+0xFE11B]
    xor eax, [es:0x20]
    sub edx, eax
    rol edx, 12
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push cx
    cmp eax, ecx
    pushfw
    pop ax
    pop ax
    xor edx, eax
    rol edx, 5
    cmp eax, ecx
    pushfw
    pop cx
    call Lc63
    jmp short Lc63_
Lc63:
    ret
Lc63_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    mov si, 0x7
    mov cx, 5
    rep es lodsd
    add edx, eax
    rol edx, 8
    mov [es:0x1E], ah
    call sum
    mov eax, 0xCA00012F
    out 0xE4, eax
    mov eax, 0xA0215A80
    call ini
    mov ebx, 0x52
    mov esi, 0x20
    mov edi, 0x4E
    mov ebp, 0x216
    mov edx, 0x31D08457
    mov ecx, 0xD5F2035A
    mov eax, 0xADF4DE38
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov di, 0x35
    mov cx, 5
    rep stosd
    mov si, 0x1B
    mov di, 0x28
    mov cx, 6
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep es movsd
    mov ecx, [di+0xFFEB]
    push dword [fs:dword 0x10002D]
    pop dword [es:ebx+ebp*1+0xFFFFFDB1]
    fild qword [es:bx+si+0xFFB4]
    mov al, 2
    out 0x92, al
    fistp qword [fs:dword 0xFFFF0]
    call sum
    mov eax, 0xCA000130
    out 0xE4, eax
    mov eax, 0xDA4663C1
    call ini
    mov ebx, 0x15
    mov esi, 0xF
    mov edi, 0x3BB
    mov ebp, 0x1C
    mov edx, 0x5C3F2439
    mov ecx, 0x36C47385
    mov eax, 0x6714855B
    mov al, 0
    out 0x92, al
    add cl, [es:bp+si+0xFFE8]
    sub edx, ecx
    rol edx, 7
    fild dword [bx+0xFFF4]
    fiadd dword [ds:bp+si+0xFFE5]
    fstp tword [es:ebx+edi*8+0xFFFFE213]
    mov al, 2
    out 0x92, al
    push gs
    lgs ax, [fs:dword 0xFFFF0]
    mov cx, gs
    pop gs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 4
    add edx, eax
    rol edx, 1
    add word [fs:edi+0xFFC6A], cx
    mov al, 0
    out 0x92, al
    neg dword [gs:edi+0xFC35]
    mov ecx, 0x6F
    bts [es:bp+di+0xFC38], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 4
    push es
    les eax, [es:di+0xFC54]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 10
    sub edx, eax
    rol edx, 10
    mov al, 2
    out 0x92, al
    shl dword [es:ebp+0xFFFFFFFE], 1
    call sum
    mov eax, 0xCA000131
    out 0xE4, eax
    mov eax, 0x04104960
    call ini
    mov ebx, 0x45
    mov esi, 0x59
    mov edi, 0x10
    mov ebp, 0x4B
    mov edx, 0xF545300E
    mov ecx, 0xAA6F4E41
    mov eax, 0xBF6A0D64
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [0xF], eax
    or ax, [es:di+0xFFFA]
    xor edx, eax
    rol edx, 3
    mov al, 0
    out 0x92, al
    xor eax, [es:si+0xFFAE]
    sub edx, eax
    rol edx, 1
    mov al, 2
    out 0x92, al
    mov [es:bx+di+0xFFB3], eax
    call sum
    mov eax, 0xCA000132
    out 0xE4, eax
    mov eax, 0x53467724
    call ini
    mov ebx, 0x47
    mov esi, 0x40
    mov edi, 0x15
    mov ebp, 0xB
    mov edx, 0x901161DA
    mov ecx, 0x6D69D8F5
    mov eax, 0x7588D418
    mov al, 249
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    push ds
    lds eax, [es:0x15]
    mov cx, ds
    pop ds
    movzx ecx, cx
    add edx, ecx
    rol edx, 15
    xor edx, eax
    rol edx, 13
    mov ax, 0
    mov ss, ax
    mov sp, 0x40
    pushad
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ecx, 0x4B
    bt [fs:dword 0x2B], cx
    sbb eax, eax
    add edx, eax
    rol edx, 14
    mov al, 0
    out 0x92, al
    push es
    les ax, [es:bp+di+0x9]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 10
    add edx, eax
    rol edx, 8
    mov ecx, 0xFFFFFFF4
    btc [es:0x1D], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 3
    mov al, 2
    out 0x92, al
    cmpxchg [es:ebx+edi*4+0xFFFFFF76], ecx
    add edx, eax
    rol edx, 3
    mov [es:ebp+ebx*8+0xFFFFFDD2], ah
    call sum
    mov eax, 0xCA000133
    out 0xE4, eax
    mov eax, 0x869BAEDB
    call ini
    mov ebx, 0x1E
    mov esi, 0x75
    mov edi, 0x26
    mov ebp, 0x196
    mov edx, 0xD1FE8796
    mov ecx, 0x713023F8
    mov eax, 0xE87168D1
    mov al, 0
    out 0x92, al
    or ecx, [es:esi+0xFFFFFF9B]
    xor edx, ecx
    rol edx, 1
    mov al, 254
    out 0x92, al
    mov eax, [es:ebx+0xFFFFFFEE]
    mov ax, 0
    mov ss, ax
    mov sp, 0x3B
    call Lc64
    jmp short Lc64_
Lc64:
    mov eax, ecx
    ret
Lc64_:
    push dword 0xEE7622A9
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ecx, 0x1C
    btc [es:edi+esi*2+0xFFFFFF06], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 12
    mov al, 0
    out 0x92, al
    or ecx, [es:0x18]
    xor edx, ecx
    rol edx, 4
    call sum
    mov eax, 0xCA000134
    out 0xE4, eax
    mov eax, 0x445D1486
    call ini
    mov ebx, 0x2
    mov esi, 0x3D3
    mov edi, 0x2F0
    mov ebp, 0x0
    mov edx, 0x7C75D859
    mov ecx, 0x43974C12
    mov eax, 0x8758FB7D
    mov al, 0
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    mov [es:ebp+ebp*2+0x2C], ecx
    add cx, [es:bp+0x2]
    sub edx, ecx
    rol edx, 1
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x31
    push ecx
    push ecx
    push dword [es:0x1D]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [ds:esi+ebp*4+0xFFFFFC39], ch
    fild qword [si+0xFC57]
    mov ax, 0xFF02
    out 0x92, ax
    fistp qword [gs:bx+0xFFF4]
    mov ax, [gs:bx+si+0xFC21]
    add edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA000135
    out 0xE4, eax
    mov eax, 0xA8E1AEE2
    call ini
    mov ebx, 0x3CC
    mov esi, 0x14
    mov edi, 0x2CA
    mov ebp, 0x68
    mov edx, 0xF9332BBF
    mov ecx, 0xC59837C2
    mov eax, 0xD1E4008A
    mov al, 0
    out 0x92, al
    mov ecx, [ds:bp+di+0xFCEB]
    sub edx, ecx
    rol edx, 6
    mov dword [si+0x8], 0xB14897AE
    mov al, 2
    out 0x92, al
    mov si, 0xFFF0
    mov di, 0xF
    gs movsd
    call sum
    mov eax, 0xCA000136
    out 0xE4, eax
    mov eax, 0x0B3F2765
    call ini
    mov ebx, 0x46
    mov esi, 0x56
    mov edi, 0xB2
    mov ebp, 0xD
    mov edx, 0xE949AF48
    mov ecx, 0x23A729C4
    mov eax, 0x61C0C5A
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 2
    out 0x92, al
    shld [es:bx+di+0xFF15], cx, 12
    mov ax, 0
    mov ss, ax
    mov sp, 0x39
    push word 0x60A8
    mov al, 0
    out 0x92, al
    pop word [es:0x49]
    call Lc65
    jmp short Lc65_
Lc65:
    ret
Lc65_:
    push ax
    pop word [es:ebx+0xFFFFFFCF]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    cmp word [es:di+0xFF8A], 0x68C9
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 9
    mov al, 0
    out 0x92, al
    fld dword [fs:dword 0xFFFF4]
    mov al, 0
    out 0x92, al
    fstp tword [es:0x1E]
    mov al, 2
    out 0x92, al
    mov eax, [fs:edi+0xFFF52]
    add edx, eax
    rol edx, 10
    mov [gs:0xFFFA], ecx
    mov al, 0
    out 0x92, al
    mov eax, [es:bx+di+0xFF0F]
    add edx, eax
    rol edx, 9
    fld dword [es:bp+si+0xFFBD]
    fbstp tword [bx+0xFFD4]
    call sum
    mov eax, 0xCA000137
    out 0xE4, eax
    mov eax, 0xBE1A82A3
    call ini
    mov ebx, 0x1AC
    mov esi, 0x3E
    mov edi, 0x68
    mov ebp, 0x4B
    mov edx, 0xD49181CD
    mov ecx, 0xEB63C495
    mov eax, 0xE6B6B2DF
    mov al, 0
    out 0x92, al
    std
    mov si, 0x30
    mov di, 0x2F
    mov cx, 8
    rep es movsd
    cld
    mov ax, [es:ebx+esi*8+0xFFFFFDE6]
    xor edx, eax
    rol edx, 13
    mov al, 2
    out 0x92, al
    mov cl, [fs:dword 0xFFFFF]
    add edx, ecx
    rol edx, 6
    btc dword [gs:bx+di+0xFE3C], 17
    sbb eax, eax
    xor edx, eax
    rol edx, 14
    imul eax, [es:bp+di+0xFFB8]
    xor edx, eax
    rol edx, 14
    xor ecx, [es:si+0x4]
    xor edx, ecx
    rol edx, 8
    call sum
    mov eax, 0xCA000138
    out 0xE4, eax
    mov eax, 0x4B4F31AE
    call ini
    mov ebx, 0x61
    mov esi, 0x75
    mov edi, 0x52
    mov ebp, 0x46
    mov edx, 0x9137B7BC
    mov ecx, 0x3EDBCFA0
    mov eax, 0xD095B459
    mov al, 249
    out 0x92, al
    fnstcw word [si+0xFFBA]
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    mov ecx, [es:bp+si+0xFF7A]
    add edx, ecx
    rol edx, 8
    push dword [es:ebx+ebx*2+0xFFFFFEFB]
    pop dword [es:esi+ebp*1+0xFFFFFF8C]
    call sum
    mov eax, 0xCA000139
    out 0xE4, eax
    mov eax, 0xE750E7D9
    call ini
    mov ebx, 0x314
    mov esi, 0x47
    mov edi, 0x2C
    mov ebp, 0x56
    mov edx, 0xD7399812
    mov ecx, 0x22D71F3A
    mov eax, 0x2581A39C
    mov al, 0
    out 0x92, al
    mov [es:bx+di+0xFCCE], ecx
    mov ax, 0xFF02
    out 0x92, ax
    mov si, 0xF
    mov di, 0x3E
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    es cmpsw
    setz al
    sub edx, eax
    rol edx, 5
    mov si, 0x39
    mov di, 0x3
    mov cx, 5
    rep es movsd
    add edx, esi
    rol edx, 10
    sub edx, edi
    rol edx, 4
    call sum
    mov eax, 0xCA00013A
    out 0xE4, eax
    mov eax, 0x8462A622
    call ini
    mov ebx, 0x33
    mov esi, 0x238
    mov edi, 0x255
    mov ebp, 0x5E
    mov edx, 0x328D0FB5
    mov ecx, 0x959E1789
    mov eax, 0xD15B37BF
    mov al, 0
    out 0x92, al
    mov [es:bp+di+0xFD69], ecx
    mov si, 0x48
    mov di, 0xC
    es movsb
    mov di, 0x1A
    mov cx, 11
    repe scasw
    setz al
    sub edx, eax
    rol edx, 7
    add edx, ecx
    rol edx, 6
    sub edx, edi
    rol edx, 11
    and byte [es:bx+si+0xFF93], 0x68
    mov [es:si+0xFFCA], cx
    not dword [es:ebp+ebx*1+0xFFFFFF70]
    call sum
    mov eax, 0xCA00013B
    out 0xE4, eax
    mov eax, 0x742E0D61
    call ini
    mov ebx, 0x55
    mov esi, 0x174
    mov edi, 0xC
    mov ebp, 0x29C
    mov edx, 0xB86D8AD4
    mov ecx, 0x3545B1C2
    mov eax, 0xC7BBDB1
    mov al, 0
    out 0x92, al
    std
    mov si, 0x40
    mov di, 0x47
    mov cx, 10
    rep es movsd
    add edx, esi
    rol edx, 9
    xor edx, edi
    rol edx, 2
    cld
    mov [es:0x39], eax
    mov al, 0
    out 0x92, al
    nop
    call sum
    mov eax, 0xCA00013C
    out 0xE4, eax
    mov eax, 0xE9DDE93B
    call ini
    mov ebx, 0x1F
    mov esi, 0x43
    mov edi, 0x1F7
    mov ebp, 0x13
    mov edx, 0xD207CB23
    mov ecx, 0x434C8DE8
    mov eax, 0x3D16448C
    mov ax, 0xFF00
    out 0x92, ax
    mov si, 0x26
    mov di, 0x9
    mov cx, 7
    rep es movsd
    mov al, 2
    out 0x92, al
    mov ax, [fs:dword 0x100001]
    sub edx, eax
    rol edx, 8
    and ecx, [es:bx+0xFFE7]
    xor edx, ecx
    rol edx, 12
    call sum
    mov eax, 0xCA00013D
    out 0xE4, eax
    mov eax, 0x50A59A4A
    call ini
    mov ebx, 0x40
    mov esi, 0x8
    mov edi, 0x59
    mov ebp, 0xE
    mov edx, 0x2EC4291A
    mov ecx, 0xA445C38A
    mov eax, 0x7CB929FD
    mov ax, 0xFF00
    out 0x92, ax
    xor cx, [fs:edi+0xFFFB5]
    sub edx, ecx
    rol edx, 8
    push word [fs:edi+0xFFFA5]
    pop word [es:si+0xA]
    std
    mov si, 0x1D
    es lodsw
    xor edx, eax
    rol edx, 14
    sub edx, esi
    rol edx, 1
    add edx, edi
    rol edx, 7
    cld
    mov ah, [fs:ebp+0xFFFF0]
    add edx, eax
    rol edx, 3
    mov al, 0
    out 0x92, al
    xor ah, [es:bx+di+0xFF82]
    add edx, eax
    rol edx, 2
    sar word [es:0x14], 1
    mov [es:bx+si+0xFFF2], cl
    fild qword [es:si]
    mov al, 254
    out 0x92, al
    fstp tword [gs:ebp+0xFFE4]
    call sum
    mov eax, 0xCA00013E
    out 0xE4, eax
    mov eax, 0x388A165E
    call ini
    mov ebx, 0x34
    mov esi, 0x18
    mov edi, 0x3F
    mov ebp, 0x2A
    mov edx, 0x528C755F
    mov ecx, 0xD34F2B27
    mov eax, 0x30A943EC
    mov al, 0
    out 0x92, al
    lock add dword [fs:ebp+0xFFFFF], eax
    mov cx, [es:bp+0xFFF5]
    add edx, ecx
    rol edx, 5
    mov byte [gs:ebp+0xFFC6], 0xA0
    mov byte [fs:ebp+0xFFFDB], 0xEB
    ror byte [fs:dword 0x24], 1
    nop
    nop
    nop
    call sum
    mov eax, 0xCA00013F
    out 0xE4, eax
    mov eax, 0x6C7EAA41
    call ini
    mov ebx, 0x15C
    mov esi, 0x7E
    mov edi, 0x31C
    mov ebp, 0x15E
    mov edx, 0xEC396F2C
    mov ecx, 0xAC32168F
    mov eax, 0xACAC0A67
    mov al, 0
    out 0x92, al
    sub eax, [fs:dword 0x37]
    sub edx, eax
    rol edx, 13
    movzx eax, byte [es:bx+0xFEBE]
    sub edx, eax
    rol edx, 6
    mov [bx+0xFEBA], cx
    mov al, 2
    out 0x92, al
    mov ah, [di+0xFCE9]
    xor edx, eax
    rol edx, 4
    and word [gs:ebp+esi*4+0xFCA5], 0x10
    mov si, 0x2C
    mov di, 0x1F
    mov cx, 28
    rep es movsb
    push es
    les ax, [es:di+0xFFE0]
    mov cx, es
    pop es
    movzx ecx, cx
    sub edx, ecx
    rol edx, 11
    sub edx, eax
    rol edx, 4
    push dword [es:0x3]
    pop dword [es:0x3]
    call sum
    mov eax, 0xCA000140
    out 0xE4, eax
    mov eax, 0xCF34AB6D
    call ini
    mov ebx, 0x53
    mov esi, 0x45
    mov edi, 0x3CE
    mov ebp, 0x27
    mov edx, 0x6ED03371
    mov ecx, 0x4EE7CD75
    mov eax, 0xDFEB1E4F
    mov al, 0
    out 0x92, al
    or eax, eax
    setz byte [fs:dword 0xFFFFB]
    mov al, 2
    out 0x92, al
    mov [fs:edi+esi*8+0xFFA17], ax
    mov eax, [es:ebp+esi*8+0xFFFFFDCB]
    add edx, eax
    rol edx, 15
    mov al, 0
    out 0x92, al
    std
    mov si, 0xFFF5
    mov di, 0x3F
    mov cx, 6
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep gs movsd
    cld
    mov al, 0
    out 0x92, al
    mov [es:ebx+ebp*4+0xFFFFFF24], ch
    jmp short $+2
    fld dword [es:di+0xFFEB]
    mov al, 2
    out 0x92, al
    fistp qword [es:di+0xFFEB]
    mov ecx, [fs:ebx+0xFFFC1]
    sub edx, ecx
    rol edx, 6
    call sum
    mov eax, 0xCA000141
    out 0xE4, eax
    mov eax, 0xFCF55899
    call ini
    mov ebx, 0x30
    mov esi, 0x353
    mov edi, 0xC4
    mov ebp, 0x1F
    mov edx, 0xCC7A7A95
    mov ecx, 0xA707F332
    mov eax, 0x408F8C71
    mov al, 249
    out 0x92, al
    mov dword [fs:ebp+edi*8+0xFF9BB], 0xD23C335C
    nop
    mov al, 2
    out 0x92, al
    nop
    nop
    mov al, 0
    out 0x92, al
    mov si, 0x18
    mov cx, 7
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es lodsb
    xor edx, eax
    rol edx, 14
    xor edx, esi
    rol edx, 10
    xor edx, edi
    rol edx, 5
    mov [fs:ebp+0xFFFE2], ch
    or dword [es:0xB], ecx
    call sum
    mov eax, 0xCA000142
    out 0xE4, eax
    mov eax, 0x9FBCFAE5
    call ini
    mov ebx, 0xF
    mov esi, 0x49
    mov edi, 0x48
    mov ebp, 0x2B
    mov edx, 0x3850D9B3
    mov ecx, 0xA4C78583
    mov eax, 0x728AD481
    mov [es:si+0xFFD4], cx
    mov al, 0
    out 0x92, al
    xor ax, [bx+0x25]
    sub edx, eax
    rol edx, 6
    and ax, [es:bx+0x3]
    sub edx, eax
    rol edx, 8
    mov al, 2
    out 0x92, al
    mov ecx, 0x6A
    bts [fs:dword 0x10000A], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 10
    jmp short $+2
    movzx eax, byte [es:bp+si+0xFF8D]
    sub edx, eax
    rol edx, 5
    call sum
    mov eax, 0xCA000143
    out 0xE4, eax
    mov eax, 0xF7BDDA5C
    call ini
    mov ebx, 0x48
    mov esi, 0x68
    mov edi, 0x34
    mov ebp, 0x78
    mov edx, 0xC613A2CE
    mov ecx, 0x8CC6FDF8
    mov eax, 0x4BE43A89
    mov al, 0
    out 0x92, al
    fild qword [fs:esi+0xFFF8D]
    mov al, 2
    out 0x92, al
    fistp qword [es:bx+0xFFD0]
    mov al, 0
    out 0x92, al
    mov cx, [es:esi+ebx*8+0xFFFFFD8E]
    sub edx, ecx
    rol edx, 6
    cmp eax, [fs:ebx+0xFFFC6]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 2
    call sum
    mov eax, 0xCA000144
    out 0xE4, eax
    mov eax, 0x9201D98F
    call ini
    mov ebx, 0x133
    mov esi, 0x6C
    mov edi, 0xD8
    mov ebp, 0x1C
    mov edx, 0xB45F7756
    mov ecx, 0x94709329
    mov eax, 0x4B128CB7
    fild dword [es:bp+0xFFFC]
    mov al, 0
    out 0x92, al
    fistp qword [es:0x35]
    mov al, 2
    out 0x92, al
    std
    mov si, 0x33
    mov di, 0x41
    mov cx, 36
    rep es movsb
    xor edx, esi
    rol edx, 12
    sub edx, edi
    rol edx, 12
    cld
    mov cx, [fs:dword 0xFFFFE]
    xor edx, ecx
    rol edx, 8
    fld qword [es:edi+0xFFFFFFEC]
    fstp dword [es:di+0x4]
    fld qword [es:0xD]
    fistp qword [es:0x1C]
    fild dword [es:ebp+0x4]
    mov al, 0
    out 0x92, al
    fstp tword [es:bp+0x4]
    fld dword [es:di+0xFFF8]
    fstp qword [fs:esi+0xFFFFE]
    mov ecx, [es:bx+di+0xFEC5]
    add edx, ecx
    rol edx, 7
    call sum
    mov eax, 0xCA000145
    out 0xE4, eax
    mov eax, 0xB863CFCA
    call ini
    mov ebx, 0x5E
    mov esi, 0x5A
    mov edi, 0x3A
    mov ebp, 0x0
    mov edx, 0xEDC3C0FB
    mov ecx, 0x91E90E80
    mov eax, 0xED99B568
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    cmp eax, ecx
    pushfw
    call Lc66
    jmp short Lc66_
Lc66:
    ret
Lc66_:
    pop ax
    call Lc67
    jmp short Lc67_
Lc67:
    nop
    ret
Lc67_:
    push dword [es:bp+si+0xFFAA]
    mov al, 0
    out 0x92, al
    pop ecx
    add edx, ecx
    rol edx, 9
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 254
    out 0x92, al
    mov di, 0x27
    mov cx, 8
    repe scasw
    setz al
    xor edx, eax
    rol edx, 15
    xor edx, ecx
    rol edx, 11
    add edx, edi
    rol edx, 9
    xor word [es:0x19], 0x7
    and dword [fs:dword 0x10000E], eax
    mov cx, [es:0x5]
    mov al, 0
    out 0x92, al
    mov ecx, [fs:dword 0xFFFF8]
    add edx, ecx
    rol edx, 12
    mov al, 2
    out 0x92, al
    mov eax, [bx+si+0xFF4C]
    call sum
    mov eax, 0xCA000146
    out 0xE4, eax
    mov eax, 0x89F654F5
    call ini
    mov ebx, 0x12
    mov esi, 0x23
    mov edi, 0x23
    mov ebp, 0x396
    mov edx, 0xEC60715F
    mov ecx, 0x80437D47
    mov eax, 0xBD14D37F
    mov al, 249
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [bx+0x4], ecx
    mov ax, [fs:dword 0x10001C]
    mov al, 0
    out 0x92, al
    std
    mov si, 0x28
    mov di, 0xC
    mov cx, 10
    rep es movsb
    cld
    call sum
    mov eax, 0xCA000147
    out 0xE4, eax
    mov eax, 0xAAB91FE0
    call ini
    mov ebx, 0x4A
    mov esi, 0xA
    mov edi, 0x35A
    mov ebp, 0xF7
    mov edx, 0x91477AF
    mov ecx, 0x6EC2E32A
    mov eax, 0x466FCDC1
    mov al, 0
    out 0x92, al
    and eax, [es:0x31]
    add edx, eax
    rol edx, 3
    mov al, 254
    out 0x92, al
    mov [gs:si+0xFFF4], ax
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push ax
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov di, 0xA
    mov cx, 1
    mov eax, [fs:ebx+0xFFFB4]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosd
    mov ecx, [es:di+0x5]
    xor edx, ecx
    rol edx, 13
    mov al, 0
    out 0x92, al
    mov di, 0xB
    mov cx, 3
    mov eax, [di+0x5]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosd
    add edx, esi
    rol edx, 8
    add edx, edi
    rol edx, 3
    call sum
    mov eax, 0xCA000148
    out 0xE4, eax
    mov eax, 0x5380A69E
    call ini
    mov ebx, 0x56
    mov esi, 0x7E
    mov edi, 0x15
    mov ebp, 0x68
    mov edx, 0x676B6F1A
    mov ecx, 0x9BC44A72
    mov eax, 0x7FC8AAF4
    mov al, 0
    out 0x92, al
    mov ecx, [es:bx+0xFFC0]
    sub edx, ecx
    rol edx, 2
    mov al, 2
    out 0x92, al
    sub cl, [es:di+0x7]
    sub edx, ecx
    rol edx, 15
    or eax, eax
    setnz byte [es:ebp+0xFFFFFFA9]
    nop
    nop
    mov ecx, [es:0x7]
    xor edx, ecx
    rol edx, 14
    lock or word [es:bx+di+0xFF9A], cx
    call sum
    mov eax, 0xCA000149
    out 0xE4, eax
    mov eax, 0x736C4106
    call ini
    mov ebx, 0xF1
    mov esi, 0x35
    mov edi, 0x4C
    mov ebp, 0x4
    mov edx, 0xC5B06597
    mov ecx, 0xCF5DE56E
    mov eax, 0xF960154A
    mov al, 249
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ah, [es:di+0xFFC7]
    xor word [es:bp+0xC], 0x13
    mov si, 0x3
    mov di, 0x26
    mov cx, 6
    rep es movsd
    mov si, 0x11
    mov di, 0x18
    mov cx, 5
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep es movsw
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8013
    enter 4, 0
    mov eax, [bp+0]
    leave
    push ecx
    mov al, 2
    out 0x92, al
    call Lc68
    jmp short Lc68_
Lc68:
    nop
    ret
Lc68_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum

    mov al, 1
    out 0xE0, al
    hlt

    mov al, 1
    out STATUS_PORT, al
    hlt
