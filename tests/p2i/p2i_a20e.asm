; p2i_a20e: virtual-8086 mode, random memory instructions around 0, FFFFFh and 100000h while the A20 gate changes. The words demanded are a real Intel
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
; sa_v1: random accesses around the A20 gate; made by pm47/sw/A/mk_sa.py v86 12 330
    jmp near vm_start
BITS 16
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
BITS 32
stop:                                       ; a fault that is not expected: the skeleton's handler has shown it
    mov al, 0xFF
    out 0xE0, al
    hlt
vm_start:
    cli
    cld
    ; the page tables at 24000h: identity over 4 MB, the user may write; 100000h-10FFFFh -> frames 0x107 - 7 + ...
    mov dword [0x24000], 0x00025007
    mov edi, 0x24004
    xor eax, eax
    mov ecx, 1023
    rep stosd
    mov edi, 0x25000
    mov eax, 7
    mov ecx, 1024
.p: mov [edi], eax
    add edi, 4
    add eax, 0x1000
    dec ecx
    jnz .p
    mov edi, 0x25400                        ; the page of 100000h
    mov eax, (0x107 >> 8) * 0x100000 + 7
    mov ecx, 16
.q: mov [edi], eax
    add edi, 4
    add eax, 0x1000
    dec ecx
    jnz .q
    mov eax, 0x24000
    mov cr3, eax
    ; the task state segment at 28000h: the inner stack, the ports 0-FFh free
    mov edi, 0x28000
    xor eax, eax
    mov ecx, 0x40
    rep stosd
    mov dword [0x28004], 0x37000
    mov dword [0x28008], 0x10
    mov dword [0x28064], 0x00680000
    mov byte [0x28088], 0xFF
    mov dword [CODE_BASE + gdt + 0x28], 0x80000088
    mov dword [CODE_BASE + gdt + 0x2C], 0x00008902
    mov ax, 0x28
    ltr ax
    mov dword [ss:RESUME], stop
    fninit
    push dword 0xF000                       ; GS
    push dword 0xF800                       ; FS
    push dword 0                            ; DS
    push dword 0xFFFF                       ; ES
    push dword 0x3000
    push dword 0xFF00
    push dword 0x00023002                   ; VM, IOPL 3
    push dword 0x1000
    push dword vm_go
    iretd
BITS 16
vm_go:
    mov eax, 0xCA000000
    out 0xE4, eax
    mov eax, 0x797D76DE
    call ini
    mov ebx, 0x59
    mov esi, 0x2
    mov edi, 0x3DC
    mov ebp, 0x75
    mov edx, 0xB0CAAE1C
    mov ecx, 0xDD45AF1C
    mov eax, 0x99F916B1
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [es:bx+0xFFB3], al
    std
    mov di, 0x2D
    mov cx, 7
    repne scasd
    setz al
    xor edx, eax
    rol edx, 10
    xor edx, ecx
    rol edx, 9
    add edx, edi
    rol edx, 11
    cld
    mov dword [fs:bx+0x7FAE], 0x409BD305
    mov al, 0
    out 0x92, al
    fild qword [es:bx+0xFFD2]
    fistp qword [fs:0x7FF6]
    mov al, 2
    out 0x92, al
    sub byte [fs:si+0x8005], ah
    nop
    mov dword [es:ebx+0xFFFFFFB8], 0x3F5FCFF5
    call sum
    mov eax, 0xCA000001
    out 0xE4, eax
    mov eax, 0x9E7BD62F
    call ini
    mov ebx, 0x5C
    mov esi, 0x13D
    mov edi, 0x52
    mov ebp, 0x23C
    mov edx, 0xA3B0718F
    mov ecx, 0x1E3C492C
    mov eax, 0x3AC171B1
    std
    mov di, 0x4C
    mov cx, 15
    rep stosw
    xor edx, esi
    rol edx, 7
    add edx, edi
    rol edx, 4
    cld
    mov al, 0
    out 0x92, al
    jmp short $+2
    mov byte [es:di+0xFFD7], 0xFA
    fild word [es:bx+di+0xFF7F]
    fstp tword [es:edi+0xFFFFFFD8]
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    or word [es:di+0xFFE8], 0x61
    mov ax, [es:di+0xFFEE]
    add edx, eax
    rol edx, 1
    call sum
    mov eax, 0xCA000002
    out 0xE4, eax
    mov eax, 0xF6C0C134
    call ini
    mov ebx, 0x47
    mov esi, 0x375
    mov edi, 0x25
    mov ebp, 0x55
    mov edx, 0x298F8497
    mov ecx, 0x802E5B82
    mov eax, 0x76F2004C
    mov al, 0
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    mov [fs:bx+0x7FC2], ecx
    fild qword [es:si+0xFC95]
    mov al, 2
    out 0x92, al
    fbstp tword [es:edi+0xFFFFFFF3]
    mov di, 0x1
    mov cx, 20
    repe scasw
    setz al
    xor edx, eax
    rol edx, 14
    add edx, ecx
    rol edx, 12
    add edx, edi
    rol edx, 9
    mov al, 0
    out 0x92, al
    mov [es:bx+si+0xFC8F], ecx
    nop
    mov di, 0x18
    mov eax, [es:bp+di+0xFFAA]
    stosb
    mov al, 2
    out 0x92, al
    mov byte [es:ebx+0xFFFFFFBC], 0x96
    push word [es:0x15]
    pop cx
    add edx, ecx
    rol edx, 13
    call sum
    mov eax, 0xCA000003
    out 0xE4, eax
    mov eax, 0xC3E5EDBA
    call ini
    mov ebx, 0x5C
    mov esi, 0x1F
    mov edi, 0x117
    mov ebp, 0x3
    mov edx, 0x328E9931
    mov ecx, 0x3A810BD9
    mov eax, 0x1F8B62C2
    mov al, 0
    out 0x92, al
    shld [es:0x17], ecx, 5
    sub ecx, [fs:bx+di+0x7E99]
    add edx, ecx
    rol edx, 6
    mov si, 0x7FEF
    mov cx, 7
    rep fs lodsd
    sub edx, eax
    rol edx, 11
    std
    mov si, 0x8004
    mov di, 0x35
    mov cx, 9
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repe fs cmpsd
    setz al
    sub edx, eax
    rol edx, 4
    sub edx, ecx
    rol edx, 3
    xor edx, esi
    rol edx, 12
    xor edx, edi
    rol edx, 8
    cld
    mov al, 0
    out 0x92, al
    lock xor dword [fs:bp+0x7FF9], 0x33
    mov al, 2
    out 0x92, al
    mov [es:0x1A], ecx
    call sum
    mov eax, 0xCA000004
    out 0xE4, eax
    mov eax, 0xD4BAE0B6
    call ini
    mov ebx, 0xC
    mov esi, 0x4E
    mov edi, 0x35
    mov ebp, 0x61
    mov edx, 0x831CD4F2
    mov ecx, 0x7D82D872
    mov eax, 0x4EB625BB
    mov al, 249
    out 0x92, al
    xadd [bx+si+0xFFC7], eax
    xor edx, eax
    rol edx, 1
    mov ecx, 0x31
    btc [es:ebp+ebp*1+0xFFFFFF49], cx
    sbb eax, eax
    add edx, eax
    rol edx, 9
    push es
    les eax, [es:si+0xFFCB]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 6
    add edx, eax
    rol edx, 9
    mov [fs:bx+0x7FFE], cx
    call sum
    mov eax, 0xCA000005
    out 0xE4, eax
    mov eax, 0xA671EDBF
    call ini
    mov ebx, 0x24B
    mov esi, 0x1F
    mov edi, 0xEB
    mov ebp, 0x120
    mov edx, 0x10643788
    mov ecx, 0x9A528226
    mov eax, 0x267BCC69
    mov al, 249
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    rol word [fs:si+0x7FE2], 7
    mov [es:bp+di+0xFE20], ecx
    mov al, 0
    out 0x92, al
    mov [fs:0x7FF0], al
    mov dword [es:bx+si+0xFDA3], 0xBE33BE03
    mov ax, 0
    mov ss, ax
    mov sp, 0x40
    cmp eax, ecx
    pushfw
    pop cx
    push word [gs:si+0xFFD7]
    enter 4, 0
    mov eax, [bp+0]
    leave
    pop word [fs:bp+0x7EDA]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, [es:bp+0xFEED]
    xor edx, eax
    rol edx, 11
    mov [si+0x1B], ax
    call sum
    mov eax, 0xCA000006
    out 0xE4, eax
    mov eax, 0x8A9FC5ED
    call ini
    mov ebx, 0x298
    mov esi, 0x2B
    mov edi, 0x78
    mov ebp, 0x3E0
    mov edx, 0xBDD0D5F9
    mov ecx, 0xE3C22E25
    mov eax, 0x23CD7316
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    pushaw
    pushaw
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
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
    mov ah, [es:bx+0xFD71]
    xor edx, eax
    rol edx, 2
    add byte [es:bp+di+0xFBB9], 0x5C
    mov al, 2
    out 0x92, al
    mov si, 0x1E
    mov cx, 7
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep lodsd
    add edx, eax
    rol edx, 8
    cmpxchg [es:bp+0xFC25], ecx
    xor edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    mov word [es:bx+di+0xFD04], 0x2184
    call sum
    mov eax, 0xCA000007
    out 0xE4, eax
    mov eax, 0x1435EF31
    call ini
    mov ebx, 0x61
    mov esi, 0x76
    mov edi, 0x13
    mov ebp, 0x57
    mov edx, 0x548E2E7
    mov ecx, 0x1BA6E94C
    mov eax, 0x562BBBB8
    mov al, 0
    out 0x92, al
    mov dword [ds:bp+si+0xFF5A], 0xD2565BA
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
    enter 4, 0
    mov eax, [bp+0]
    leave
    enter 4, 0
    mov eax, [bp+0]
    leave
    push dword 0x71DFF7E4
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    movsx eax, byte [es:bx+di+0xFF8F]
    sub edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA000008
    out 0xE4, eax
    mov eax, 0xDD1AFB4A
    call ini
    mov ebx, 0x1F
    mov esi, 0x19
    mov edi, 0x7A
    mov ebp, 0x6C
    mov edx, 0xC7375341
    mov ecx, 0xD1F5A760
    mov eax, 0x947BC6EE
    mov al, 0
    out 0x92, al
    std
    mov si, 0x8032
    mov di, 0x30
    mov cx, 26
    rep fs movsb
    cld
    mov al, 254
    out 0x92, al
    or ecx, [es:bp+0xFFA3]
    xor edx, ecx
    rol edx, 11
    mov al, 0
    out 0x92, al
    mov si, 0x3
    mov di, 0x32
    mov cx, 2
    rep movsd
    mov si, 0x8009
    mov di, 0x3
    fs movsw
    mov al, 2
    out 0x92, al
    mov [gs:si+0x7FEF], ax
    nop
    nop
    nop
    call sum
    mov eax, 0xCA000009
    out 0xE4, eax
    mov eax, 0x25985642
    call ini
    mov ebx, 0x60
    mov esi, 0x62
    mov edi, 0x7F
    mov ebp, 0x6E
    mov edx, 0xE787C30
    mov ecx, 0xADC675D5
    mov eax, 0x38B455FA
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 2
    out 0x92, al
    mov ax, [es:ebp+0xFFFFFFB2]
    sub edx, eax
    rol edx, 5
    mov al, 0
    out 0x92, al
    fild qword [es:bx+0xFFB6]
    mov al, 2
    out 0x92, al
    fstp tword [es:bp+si+0xFF3B]
    mov ecx, [es:edi+ebp*4+0xFFFFFDE2]
    add edx, ecx
    rol edx, 2
    mov byte [fs:ebx+0x7FB2], 0xD5
    mov [es:bx+di+0xFF2A], eax
    mov ecx, [fs:0x7FFF]
    add edx, ecx
    rol edx, 14
    call sum
    mov eax, 0xCA00000A
    out 0xE4, eax
    mov eax, 0xE1D7BD8E
    call ini
    mov ebx, 0x195
    mov esi, 0x3A
    mov edi, 0x53
    mov ebp, 0x1E
    mov edx, 0x75A3CD5B
    mov ecx, 0x752E31A4
    mov eax, 0xFFBAAEBE
    mov di, 0x29
    mov cx, 2
    mov eax, [es:bx+0xFEA4]
    repe scasd
    setz al
    sub edx, eax
    rol edx, 11
    xor edx, ecx
    rol edx, 8
    add edx, edi
    rol edx, 6
    fild qword [es:bp+si+0xFFC1]
    mov al, 0
    out 0x92, al
    fstp qword [fs:si+0x7FC4]
    mov al, 2
    out 0x92, al
    mov ecx, 0x46
    btr [es:ebx+ebp*1+0xFFFFFE5B], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 3
    lock btc dword [fs:si+0x8001], 7
    sbb eax, eax
    sub edx, eax
    rol edx, 7
    mov si, 0x7FFE
    mov di, 0x5
    fs movsb
    xor edx, esi
    rol edx, 14
    sub edx, edi
    rol edx, 13
    call sum
    mov eax, 0xCA00000B
    out 0xE4, eax
    mov eax, 0x3A126772
    call ini
    mov ebx, 0x23A
    mov esi, 0x5
    mov edi, 0x1
    mov ebp, 0x2E3
    mov edx, 0x91CB927D
    mov ecx, 0x30197C89
    mov eax, 0x82A69DA8
    mov al, 0
    out 0x92, al
    mov al, 254
    out 0x92, al
    mov di, 0x10
    mov cx, 1
    mov eax, [fs:bp+0x7D24]
    repe scasw
    setz al
    xor edx, eax
    rol edx, 9
    xor edx, ecx
    rol edx, 10
    sub edx, edi
    rol edx, 14
    sub eax, [es:0x17]
    sub edx, eax
    rol edx, 5
    mov al, 0
    out 0x92, al
    mov di, 0x2C
    mov cx, 0
    rep stosb
    mov al, 2
    out 0x92, al
    push word [es:ebx+0xFFFFFDE1]
    pop word [es:bx+0xFDD8]
    mov al, 0
    out 0x92, al
    xadd [es:0x19], ecx
    sub edx, ecx
    rol edx, 9
    call sum
    mov eax, 0xCA00000C
    out 0xE4, eax
    mov eax, 0x7E936791
    call ini
    mov ebx, 0x14
    mov esi, 0x77
    mov edi, 0x4C
    mov ebp, 0x72
    mov edx, 0xC32A7B2D
    mov ecx, 0xFE35CA65
    mov eax, 0xBACE79
    mov [es:di+0xFFBC], cx
    dec dword [es:0x1]
    mov ax, [es:di+0xFFD0]
    add edx, eax
    rol edx, 3
    and ecx, [si+0xFFAC]
    sub edx, ecx
    rol edx, 4
    add word [es:ebp+edi*8+0xFFFFFD45], cx
    call sum
    mov eax, 0xCA00000D
    out 0xE4, eax
    mov eax, 0x8442963E
    call ini
    mov ebx, 0x21E
    mov esi, 0x12
    mov edi, 0x1B6
    mov ebp, 0x17E
    mov edx, 0xDF8916BA
    mov ecx, 0x8BCEAD3D
    mov eax, 0x52363A81
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [ds:bp+0xFEB6], eax
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x24
    mov al, 0
    out 0x92, al
    pushad
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    cmp eax, ecx
    pushfd
    push word [0x3C]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    fild dword [fs:0x7FFB]
    fiadd dword [gs:edi+esi*1+0xFE30]
    fistp qword [fs:edi+0x7E53]
    fild word [es:bx+0xFDE8]
    fistp qword [es:bp+di+0xFCD5]
    mov ecx, 0x47
    bts [gs:esi+0xFFE4], cx
    sbb eax, eax
    add edx, eax
    rol edx, 11
    push gs
    lgs eax, [gs:bx+si+0xFDC7]
    mov cx, gs
    pop gs
    movzx ecx, cx
    add edx, ecx
    rol edx, 9
    add edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA00000E
    out 0xE4, eax
    mov eax, 0x7FB3464A
    call ini
    mov ebx, 0xC
    mov esi, 0x32
    mov edi, 0x2F
    mov ebp, 0x1C
    mov edx, 0x2F845F0E
    mov ecx, 0xAFDA317C
    mov eax, 0xEDB2A015
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    xchg [es:0x1A], eax
    add edx, eax
    rol edx, 11
    movsx eax, word [fs:bx+0x7FE7]
    sub edx, eax
    rol edx, 12
    mov al, [ds:edi+0xFFFFFFF2]
    xor edx, eax
    rol edx, 12
    movsx ecx, word [gs:ebx+0xFFEE]
    sub edx, ecx
    rol edx, 12
    call sum
    mov eax, 0xCA00000F
    out 0xE4, eax
    mov eax, 0x37556AF3
    call ini
    mov ebx, 0x67
    mov esi, 0x48
    mov edi, 0x43
    mov ebp, 0x60
    mov edx, 0x2D0CF73B
    mov ecx, 0x5D38B01
    mov eax, 0x94EB97F6
    mov al, 0
    out 0x92, al
    mov ax, [0x39]
    sub edx, eax
    rol edx, 14
    mov [fs:di+0x7FBF], eax
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8009
    mov ax, 0xFF02
    out 0x92, ax
    push word 0x9476
    push ecx
    mov al, 0
    out 0x92, al
    pop ecx
    add edx, ecx
    rol edx, 2
    pop word [es:0xB]
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    push dword [es:di+0xFFD4]
    pop dword [es:bp+di+0xFF66]
    mov cx, [es:0xE]
    xor edx, ecx
    rol edx, 5
    mov ax, 0xFF02
    out 0x92, ax
    mov di, 0x9
    mov cx, 8
    rep stosd
    add edx, esi
    rol edx, 1
    sub edx, edi
    rol edx, 5
    mov al, 0
    out 0x92, al
    cmp ax, [fs:edi+0x7FD6]
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 2
    call sum
    mov eax, 0xCA000010
    out 0xE4, eax
    mov eax, 0xB2ADCCF3
    call ini
    mov ebx, 0x74
    mov esi, 0x38
    mov edi, 0x2A
    mov ebp, 0x67
    mov edx, 0x88B0E384
    mov ecx, 0xE353C05C
    mov eax, 0xD8E45FB7
    mov al, 0
    out 0x92, al
    fld dword [es:bp+si+0xFFAD]
    fistp qword [es:0xB]
    mov di, 0x3
    mov cx, 8
    mov eax, [ds:edi+ebx*2+0xFFFFFF4F]
    rep stosb
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2E
    pushad
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    push dword 0x53E9B79E
    call Lc2
    jmp short Lc2_
Lc2:
    ret
Lc2_:
    pushaw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    movsx eax, byte [es:bx+si+0xFF5D]
    sub edx, eax
    rol edx, 5
    call sum
    mov eax, 0xCA000011
    out 0xE4, eax
    mov eax, 0xDC2F9DB0
    call ini
    mov ebx, 0x337
    mov esi, 0xE
    mov edi, 0x3D
    mov ebp, 0x67
    mov edx, 0x3BD60D1
    mov ecx, 0x2955AD4D
    mov eax, 0xBD571255
    mov eax, [es:ebx+ebx*4+0xFFFFEFF6]
    sub edx, eax
    rol edx, 3
    push dword [fs:bx+si+0x7CB6]
    pop dword [es:bx+di+0xFCA6]
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFFA0], ecx
    mov [es:bp+di+0xFF61], eax
    call sum
    mov eax, 0xCA000012
    out 0xE4, eax
    mov eax, 0x52F54DF8
    call ini
    mov ebx, 0x3BD
    mov esi, 0x3F
    mov edi, 0x384
    mov ebp, 0x1C3
    mov edx, 0xFFDA1783
    mov ecx, 0xD4E8B9D3
    mov eax, 0x845EF4A7
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [fs:bx+di+0x78C3], ecx
    mov al, 0
    out 0x92, al
    mov [es:bx+di+0xF8DD], cx
    mov eax, [es:esi+0xFFFFFFDC]
    xor edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA000013
    out 0xE4, eax
    mov eax, 0xD65091C7
    call ini
    mov ebx, 0x49
    mov esi, 0xBD
    mov edi, 0x37
    mov ebp, 0x58
    mov edx, 0xC35E7CE3
    mov ecx, 0x498137FB
    mov eax, 0x923D5FC
    mov ecx, [fs:di+0x7FD6]
    and ecx, [es:si+0xFF4B]
    add edx, ecx
    rol edx, 1
    mov si, 0x8000
    mov di, 0x8
    mov cx, 4
    rep fs movsw
    sub edx, esi
    rol edx, 11
    xor edx, edi
    rol edx, 8
    call sum
    mov eax, 0xCA000014
    out 0xE4, eax
    mov eax, 0x24349FD3
    call ini
    mov ebx, 0x22
    mov esi, 0x47
    mov edi, 0xB
    mov ebp, 0x0
    mov edx, 0x7F5F1C90
    mov ecx, 0xB017631B
    mov eax, 0x154744CB
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [es:bx+si+0xFFCA], al
    mov byte [es:bx+si+0xFFAC], 0xC
    mov ax, 0xFF00
    out 0x92, ax
    mov ecx, [ds:edi+0x21]
    xor edx, ecx
    rol edx, 1
    call sum
    mov eax, 0xCA000015
    out 0xE4, eax
    mov eax, 0x434AB313
    call ini
    mov ebx, 0x65
    mov esi, 0x30
    mov edi, 0x73
    mov ebp, 0x7D
    mov edx, 0x1222E86B
    mov ecx, 0x178692A6
    mov eax, 0x33112F0A
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    mov di, 0x34
    mov cx, 17
    mov eax, [es:edi+esi*1+0xFFFFFFE2]
    repne scasb
    setz al
    xor edx, eax
    rol edx, 14
    add edx, ecx
    rol edx, 15
    xor edx, edi
    rol edx, 15
    xchg [es:si+0xFFE4], al
    add edx, eax
    rol edx, 15
    mov [es:bp+si+0xFF63], ax
    mov cx, [es:bp+si+0xFF73]
    xor edx, ecx
    rol edx, 3
    mov eax, [es:bx+si+0xFF8B]
    xor edx, eax
    rol edx, 8
    mov al, 2
    out 0x92, al
    fild word [es:bx+0xFFAE]
    fstp tword [bx+0xFFC1]
    cmp byte [fs:esi+0x7FC4], 0x96
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 13
    call sum
    mov eax, 0xCA000016
    out 0xE4, eax
    mov eax, 0x19B1D543
    call ini
    mov ebx, 0x27F
    mov esi, 0x190
    mov edi, 0xE
    mov ebp, 0x5F
    mov edx, 0x5166906
    mov ecx, 0xE684067C
    mov eax, 0x46811158
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    fild qword [es:edi+ebp*2+0xFFFFFF69]
    fistp qword [es:si+0xFE7B]
    mov al, 2
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x801C
    push word [es:0x1F]
    pop cx
    add edx, ecx
    rol edx, 3
    mov al, 0
    out 0x92, al
    push dword 0x34488069
    mov al, 2
    out 0x92, al
    push cx
    pop word [es:di+0x5]
    pop eax
    xor edx, eax
    rol edx, 5
    push dword 0x4A81BC84
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov si, 0x1A
    mov di, 0x15
    es movsd
    mov eax, [es:bp+si+0xFF94]
    add edx, eax
    rol edx, 3
    mov cx, [di+0x16]
    xor edx, ecx
    rol edx, 1
    call sum
    mov eax, 0xCA000017
    out 0xE4, eax
    mov eax, 0xBBBA4F45
    call ini
    mov ebx, 0x45
    mov esi, 0x8
    mov edi, 0x2B
    mov ebp, 0x35
    mov edx, 0xA2FD516A
    mov ecx, 0x3655B5DC
    mov eax, 0x4A01A885
    mov al, 0
    out 0x92, al
    mov ecx, 0x46
    bts [es:bx+0xFFEA], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 13
    mov al, 2
    out 0x92, al
    mov ax, [es:esi+esi*8+0xFFFFFFBF]
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x801A
    push dword 0xB025AA82
    pop eax
    sub edx, eax
    rol edx, 8
    push ax
    pop word [es:0x5]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    nop
    mov di, 0x16
    mov eax, [es:si+0x41]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    stosw
    call sum
    mov eax, 0xCA000018
    out 0xE4, eax
    mov eax, 0x59F2CC7D
    call ini
    mov ebx, 0x141
    mov esi, 0x52
    mov edi, 0x1D9
    mov ebp, 0x240
    mov edx, 0xD3A13194
    mov ecx, 0x6E54433F
    mov eax, 0x86B8B5E7
    mov al, 0
    out 0x92, al
    imul ecx, [es:0x15]
    add edx, ecx
    rol edx, 6
    mov ax, [es:0x1E]
    xor edx, eax
    rol edx, 1
    mov al, 2
    out 0x92, al
    xchg [es:ebx+ebp*2+0xFFFFFA57], cx
    add edx, ecx
    rol edx, 8
    mov al, 0
    out 0x92, al
    lock cmpxchg [fs:0x800A], cl
    add edx, eax
    rol edx, 2
    call sum
    mov eax, 0xCA000019
    out 0xE4, eax
    mov eax, 0xCECC5CA2
    call ini
    mov ebx, 0x59
    mov esi, 0x7D
    mov edi, 0x66
    mov ebp, 0xE
    mov edx, 0x61D42B2F
    mov ecx, 0x7C53AC4A
    mov eax, 0xFB8C157F
    mov al, 0
    out 0x92, al
    std
    mov di, 0x1
    scasb
    setz al
    xor edx, eax
    rol edx, 4
    cld
    add ecx, [gs:0xFFF1]
    add edx, ecx
    rol edx, 8
    sar dword [fs:bp+si+0x7F70], 1
    mov ax, [fs:esi+0x7F8D]
    fild dword [es:bx+0xFFC6]
    fiadd dword [es:di+0x8]
    fistp qword [es:edi+ebx*8+0xFFFFFD3B]
    xor eax, [es:0x4]
    xor edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA00001A
    out 0xE4, eax
    mov eax, 0xDA4B029E
    call ini
    mov ebx, 0x3A
    mov esi, 0x1D7
    mov edi, 0x1FB
    mov ebp, 0x65
    mov edx, 0x2601E7B1
    mov ecx, 0x10DE3A0B
    mov eax, 0xEF12BC8F
    mov al, 249
    out 0x92, al
    nop
    nop
    nop
    fild qword [fs:0x801C]
    mov al, 2
    out 0x92, al
    fbstp tword [es:bx+di+0xFDDF]
    mov al, 0
    out 0x92, al
    mov ecx, [fs:bx+si+0x7DF7]
    push word [es:bx+si+0xFDF8]
    pop cx
    sub edx, ecx
    rol edx, 12
    mov al, 2
    out 0x92, al
    push dword [fs:0x800E]
    pop dword [es:bp+0xFFAE]
    call sum
    mov eax, 0xCA00001B
    out 0xE4, eax
    mov eax, 0x1BC771C7
    call ini
    mov ebx, 0x69
    mov esi, 0x2A
    mov edi, 0x251
    mov ebp, 0x55
    mov edx, 0x54C7630A
    mov ecx, 0x1350EFC
    mov eax, 0x8415060E
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    fild dword [es:ebx+esi*8+0xFFFFFE53]
    fiadd dword [fs:bx+0x7F9E]
    fistp qword [fs:bx+0x7F9C]
    xor dword [gs:bp+di+0xFD4A], 0x58
    mov [fs:bp+di+0x7D60], cx
    mov [es:0xF], cx
    mov eax, [es:di+0xFDC5]
    sub edx, eax
    rol edx, 8
    mov al, 0
    out 0x92, al
    mov si, 0x7FFB
    mov di, 0x6
    fs movsw
    xor edx, esi
    rol edx, 13
    sub edx, edi
    rol edx, 8
    test [es:bp+si+0x7FC1], cx
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 13
    std
    mov di, 0x3D
    mov cx, 3
    rep stosb
    cld
    call sum
    mov eax, 0xCA00001C
    out 0xE4, eax
    mov eax, 0x20A511AC
    call ini
    mov ebx, 0x149
    mov esi, 0x79
    mov edi, 0x7
    mov ebp, 0x7
    mov edx, 0xCD610DEC
    mov ecx, 0x16D55032
    mov eax, 0xDE595109
    mov al, 0
    out 0x92, al
    mov [es:di+0xC], eax
    mov si, 0x3C
    mov di, 0xF
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    movsw
    push dword [fs:ebx+ebp*8+0x7E72]
    pop dword [gs:0xFFF7]
    call sum
    mov eax, 0xCA00001D
    out 0xE4, eax
    mov eax, 0x4E1C2419
    call ini
    mov ebx, 0x199
    mov esi, 0x1
    mov edi, 0x3D
    mov ebp, 0x3E
    mov edx, 0xB8D51DB9
    mov ecx, 0xB5E85666
    mov eax, 0x38B8AE97
    mov al, 0
    out 0x92, al
    push word [es:bx+0xFE6F]
    pop word [fs:bp+di+0x7FB7]
    std
    mov si, 0x4B
    mov di, 0x2A
    mov cx, 5
    repe es cmpsd
    setz al
    add edx, eax
    rol edx, 2
    sub edx, ecx
    rol edx, 14
    sub edx, esi
    rol edx, 13
    add edx, edi
    rol edx, 4
    cld
    mov al, 2
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x3F
    push eax
    push ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    bts word [fs:bp+0x7FD0], 14
    sbb eax, eax
    xor edx, eax
    rol edx, 1
    mov al, 0
    out 0x92, al
    mov cx, [fs:bp+0x7FBF]
    add edx, ecx
    rol edx, 5
    call sum
    mov eax, 0xCA00001E
    out 0xE4, eax
    mov eax, 0xD8C231D2
    call ini
    mov ebx, 0x0
    mov esi, 0x64
    mov edi, 0x17
    mov ebp, 0x3A
    mov edx, 0x6AE14BED
    mov ecx, 0xCF1603C3
    mov eax, 0xFE154772
    mov al, 0
    out 0x92, al
    mov [es:bx+di+0x7], ecx
    mov si, 0x7FEB
    mov di, 0xB
    mov cx, 13
    repe fs cmpsw
    setz al
    add edx, eax
    rol edx, 4
    sub edx, ecx
    rol edx, 8
    sub edx, esi
    rol edx, 3
    sub edx, edi
    rol edx, 13
    mov al, 2
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push dword 0xD24799B8
    pop eax
    add edx, eax
    rol edx, 9
    push eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    sub cx, [es:bp+0xFFDA]
    xor edx, ecx
    rol edx, 9
    mov al, 0
    out 0x92, al
    push word [es:bx+0xD]
    pop word [fs:bx+0x801E]
    mov al, 2
    out 0x92, al
    mov cl, [fs:bx+0x800D]
    sub edx, ecx
    rol edx, 13
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x800F
    pushad
    push dword [es:bp+0xFFD5]
    pop eax
    xor edx, eax
    rol edx, 5
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    call Lc3
    jmp short Lc3_
Lc3:
    mov eax, ecx
    ret
Lc3_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00001F
    out 0xE4, eax
    mov eax, 0xA811075C
    call ini
    mov ebx, 0x1DC
    mov esi, 0x240
    mov edi, 0x76
    mov ebp, 0x30B
    mov edx, 0x2EDCF6C3
    mov ecx, 0x6CD6C2EC
    mov eax, 0x3106328
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    jmp short $+2
    mov [es:ebp+edi*2+0xFFFFFC1A], ah
    mov al, 0
    out 0x92, al
    xchg [es:bx+si+0xFC00], eax
    xor edx, eax
    rol edx, 7
    cmp dword [es:bx+si+0xFBF3], 0x41760D2F
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 5
    mov al, 2
    out 0x92, al
    mov ecx, [es:esi+esi*2+0xFFFFF95F]
    mov al, 0
    out 0x92, al
    mov [0x13], eax
    mov [es:bp+si+0xFAC7], ax
    call sum
    mov eax, 0xCA000020
    out 0xE4, eax
    mov eax, 0x234DF1B6
    call ini
    mov ebx, 0x30
    mov esi, 0x1B
    mov edi, 0x62
    mov ebp, 0x8
    mov edx, 0x38735873
    mov ecx, 0x806B6F08
    mov eax, 0x31DE63CB
    mov [es:0xE], cx
    mov si, 0x32
    mov di, 0x0
    mov cx, 5
    rep movsb
    fild qword [es:edi+ebx*4+0xFFFFFF3C]
    fistp qword [es:edi+edi*1+0x1]
    btc word [es:bp+di+0xFFF3], 0
    sbb eax, eax
    add edx, eax
    rol edx, 11
    fild dword [es:bp+0xF]
    fiadd dword [fs:esi+ebx*8+0x7E4A]
    mov al, 2
    out 0x92, al
    fistp qword [es:si+0xFFF6]
    call sum
    mov eax, 0xCA000021
    out 0xE4, eax
    mov eax, 0xD5C23D68
    call ini
    mov ebx, 0x1DC
    mov esi, 0x22
    mov edi, 0x2E
    mov ebp, 0x29
    mov edx, 0xE99BDEA2
    mov ecx, 0x3B392739
    mov eax, 0x4064F884
    mov al, 0
    out 0x92, al
    mov cx, [gs:0xFFFA]
    xor edx, ecx
    rol edx, 5
    mov word [es:bx+di+0xFE0B], 0x1C94
    mov al, 2
    out 0x92, al
    mov eax, [es:si+0xFFEA]
    sub edx, eax
    rol edx, 9
    mov [fs:bx+di+0x7E07], eax
    mov [di+0xFFEC], ax
    mov al, 0
    out 0x92, al
    std
    mov di, 0x11
    stosb
    sub edx, esi
    rol edx, 15
    xor edx, edi
    rol edx, 4
    cld
    mov si, 0x6
    mov di, 0x2
    es cmpsd
    setz al
    sub edx, eax
    rol edx, 3
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push word [es:bx+0xFE2A]
    pop ax
    sub edx, eax
    rol edx, 8
    enter 4, 0
    mov eax, [bp+0]
    leave
    call Lc4
    jmp short Lc4_
Lc4:
    mov eax, ecx
    ret
Lc4_:
    push dword [es:0x15]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000022
    out 0xE4, eax
    mov eax, 0x46759C8A
    call ini
    mov ebx, 0x41
    mov esi, 0x248
    mov edi, 0x64
    mov ebp, 0x331
    mov edx, 0xC424934
    mov ecx, 0xF01AF7DC
    mov eax, 0x5CF7E8F1
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    mov [es:si+0xFDC9], ax
    xor eax, [es:0x1E]
    sub edx, eax
    rol edx, 13
    mov si, 0x26
    mov di, 0x4
    mov cx, 10
    repne cmpsb
    setz al
    xor edx, eax
    rol edx, 4
    xor edx, ecx
    rol edx, 7
    xor edx, esi
    rol edx, 11
    add edx, edi
    rol edx, 10
    call sum
    mov eax, 0xCA000023
    out 0xE4, eax
    mov eax, 0x20313CDF
    call ini
    mov ebx, 0x3F
    mov esi, 0x8
    mov edi, 0xCF
    mov ebp, 0x1B6
    mov edx, 0xCADF9C00
    mov ecx, 0xD41FF35D
    mov eax, 0x210F2A16
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    fild qword [es:ebp+ebp*2+0xFFFFFAFD]
    fistp qword [0x20]
    mov ax, [es:bp+0xFE8E]
    add edx, eax
    rol edx, 2
    push dword [0x1A]
    pop dword [es:di+0xFF4B]
    mov si, 0x7FF2
    mov di, 0x25
    mov cx, 27
    rep fs movsb
    fld dword [es:0x46]
    fbstp tword [es:bx+0xFFE5]
    mov al, 0
    out 0x92, al
    test [es:di+0xFFC4], ch
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 10
    mov al, 2
    out 0x92, al
    mov [ds:bp+di+0xFE40], ax
    call sum
    mov eax, 0xCA000024
    out 0xE4, eax
    mov eax, 0x26AA1F00
    call ini
    mov ebx, 0x4F
    mov esi, 0x57
    mov edi, 0x50
    mov ebp, 0x46
    mov edx, 0x6720B7BC
    mov ecx, 0xE85FC4F1
    mov eax, 0xFE2B44F8
    mov al, 0
    out 0x92, al
    fild qword [es:edi+0xFFFFFFBA]
    fstp dword [es:edi+0xFFFFFFB9]
    mov si, 0x33
    mov di, 0x25
    mov cx, 13
    rep es movsw
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x26
    push dword [es:bp+si+0xFF7A]
    call Lc5
    jmp short Lc5_
Lc5:
    nop
    ret
Lc5_:
    mov al, 2
    out 0x92, al
    pop dword [es:bx+0xFFBC]
    call Lc6
    jmp short Lc6_
Lc6:
    nop
    ret
Lc6_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov eax, [es:ebx+0xFFFFFFB5]
    xor edx, eax
    rol edx, 4
    mov di, 0xC
    scasd
    setz al
    xor edx, eax
    rol edx, 12
    call sum
    mov eax, 0xCA000025
    out 0xE4, eax
    mov eax, 0x0B864255
    call ini
    mov ebx, 0x17
    mov esi, 0x7F
    mov edi, 0x59
    mov ebp, 0x1AD
    mov edx, 0xB5CED32C
    mov ecx, 0xF729914D
    mov eax, 0xEEDC775A
    mov ax, 0xFF00
    out 0x92, ax
    push es
    les eax, [es:bp+di+0xFE14]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 13
    sub edx, eax
    rol edx, 8
    mov si, 0x801B
    mov di, 0x1B
    fs cmpsd
    setz al
    add edx, eax
    rol edx, 2
    mov [es:ebp+0xFFFFFE5F], cx
    xchg [es:di+0xFFE8], ah
    sub edx, eax
    rol edx, 3
    mov al, 2
    out 0x92, al
    neg word [fs:bx+di+0x7FCC]
    mov al, 2
    out 0x92, al
    xchg [fs:0x8024], ch
    sub edx, ecx
    rol edx, 8
    mov ecx, 0x15
    bts [es:bp+0xFE53], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 1
    call sum
    mov eax, 0xCA000026
    out 0xE4, eax
    mov eax, 0x17068C5F
    call ini
    mov ebx, 0x13
    mov esi, 0x76
    mov edi, 0x0
    mov ebp, 0x262
    mov edx, 0xC7CBF79F
    mov ecx, 0x29823D93
    mov eax, 0x7ADC07F2
    mov ax, 0xFF00
    out 0x92, ax
    fild qword [es:0x42]
    fstp tword [fs:si+0x7F8D]
    mov dword [es:ebp+edi*1+0xFFFFFDA8], 0x655C101B
    push word [es:bx+0xFFF6]
    pop cx
    sub edx, ecx
    rol edx, 9
    nop
    nop
    nop
    call sum
    mov eax, 0xCA000027
    out 0xE4, eax
    mov eax, 0x322D6F95
    call ini
    mov ebx, 0x38E
    mov esi, 0x3B8
    mov edi, 0x29
    mov ebp, 0x27
    mov edx, 0xB97C6B46
    mov ecx, 0xE3A7C517
    mov eax, 0x6B124541
    mov al, 0
    out 0x92, al
    mov ax, [es:0x5]
    add edx, eax
    rol edx, 4
    fnstcw word [fs:di+0x7FC9]
    and cx, [fs:bx+di+0x7C55]
    xor edx, ecx
    rol edx, 10
    call sum
    mov eax, 0xCA000028
    out 0xE4, eax
    mov eax, 0x7BE25812
    call ini
    mov ebx, 0x4
    mov esi, 0x2E1
    mov edi, 0x58
    mov ebp, 0x2F
    mov edx, 0xB71B694A
    mov ecx, 0x80A0157E
    mov eax, 0x24D46757
    mov [es:0x7], cx
    mov al, 0
    out 0x92, al
    mov eax, [fs:bx+di+0x7F99]
    mov al, 2
    out 0x92, al
    sub word [es:si+0xFD2B], cx
    mov di, 0x5
    stosw
    push word [es:0x1E]
    pop word [gs:0xFFF9]
    mov [es:bp+0xFFD5], eax
    push word [fs:bx+0x7FF2]
    pop ax
    xor edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA000029
    out 0xE4, eax
    mov eax, 0x6737BCC7
    call ini
    mov ebx, 0x168
    mov esi, 0x19
    mov edi, 0x1AE
    mov ebp, 0x74
    mov edx, 0x2A637120
    mov ecx, 0x47656F52
    mov eax, 0x3388E676
    nop
    nop
    lock cmpxchg [es:bp+0xFF8C], cx
    xor edx, eax
    rol edx, 2
    sub ecx, [es:bx+si+0xFE9B]
    xor edx, ecx
    rol edx, 7
    mov word [es:bp+di+0xFDEB], 0x52D
    mov al, 249
    out 0x92, al
    mov si, 0xFFF2
    mov di, 0xA
    mov cx, 1
    repne gs cmpsw
    setz al
    add edx, eax
    rol edx, 13
    add edx, ecx
    rol edx, 4
    sub edx, esi
    rol edx, 9
    xor edx, edi
    rol edx, 3
    push word [es:bx+0xFED5]
    pop word [bx+0xFED2]
    mov ax, [es:0x19]
    add edx, eax
    rol edx, 3
    mov al, 2
    out 0x92, al
    mov eax, [gs:bp+0xFF7E]
    sub edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA00002A
    out 0xE4, eax
    mov eax, 0x32B37ECD
    call ini
    mov ebx, 0x381
    mov esi, 0x5E
    mov edi, 0x4B
    mov ebp, 0x2B
    mov edx, 0x42C2AAD6
    mov ecx, 0x440CFC33
    mov eax, 0xC307FD1B
    mov al, 0
    out 0x92, al
    btc dword [es:bp+di+0xFFA4], 3
    sbb eax, eax
    xor edx, eax
    rol edx, 8
    mov al, 0
    out 0x92, al
    test [fs:edi+edi*1+0x7F77], al
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 5
    mov byte [es:bp+0xB], 0x58
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x800E
    push ecx
    pop dword [es:edi+esi*4+0xFFFFFE7C]
    call Lc7
    jmp short Lc7_
Lc7:
    nop
    ret
Lc7_:
    cmp eax, ecx
    pushfw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00002B
    out 0xE4, eax
    mov eax, 0xE01FCAB9
    call ini
    mov ebx, 0x7D
    mov esi, 0x67
    mov edi, 0x34
    mov ebp, 0x50
    mov edx, 0xFFB6B5D1
    mov ecx, 0xDB5670FC
    mov eax, 0xD166983E
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    nop
    nop
    mov al, 0
    out 0x92, al
    or eax, eax
    setnz byte [fs:bx+0x7F8D]
    mov [es:bx+di+0xFF6A], ax
    mov [es:0xC], eax
    call sum
    mov eax, 0xCA00002C
    out 0xE4, eax
    mov eax, 0x2BA3FE95
    call ini
    mov ebx, 0x73
    mov esi, 0x151
    mov edi, 0x223
    mov ebp, 0x227
    mov edx, 0xDCBB4187
    mov ecx, 0x1F6522C0
    mov eax, 0x6D71FADF
    nop
    test [es:bx+0xFFA2], ax
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 3
    mov al, 249
    out 0x92, al
    mov ecx, 0xFFFFFF8C
    bt [ds:ebp+0xFFFFFE08], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 13
    mov [es:0x1D], ax
    mov [gs:0xFFF5], cx
    mov al, 2
    out 0x92, al
    push gs
    lgs ax, [es:0x3A]
    mov cx, gs
    pop gs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 4
    sub edx, eax
    rol edx, 11
    call sum
    mov eax, 0xCA00002D
    out 0xE4, eax
    mov eax, 0xBEB960FF
    call ini
    mov ebx, 0x4C
    mov esi, 0x5D
    mov edi, 0x35
    mov ebp, 0x159
    mov edx, 0x37552E10
    mov ecx, 0xAEC74B07
    mov eax, 0xB23E284E
    mov al, 0
    out 0x92, al
    std
    mov si, 0x15
    mov di, 0x1F
    es movsw
    cld
    mov al, 2
    out 0x92, al
    fld dword [ds:edi+edi*4+0xFFFFFF7A]
    fistp qword [es:ebx+edi*2+0xFFFFFF83]
    mov al, 2
    out 0x92, al
    std
    mov si, 0x1E
    mov di, 0x1A
    es movsw
    cld
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    mov al, 0
    out 0x92, al
    enter 4, 0
    mov eax, [bp+0]
    leave
    pushaw
    cmp eax, ecx
    pushfd
    mov al, 2
    out 0x92, al
    push dword 0x3DFC08AD
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    lock xor word [es:edi+esi*2+0xFFFFFFC5], 0xF
    mov ax, 0
    mov ss, ax
    mov sp, 0x38
    push eax
    pop dword [es:bx+di+0xFFB8]
    push ecx
    pop dword [es:bx+0xFFBC]
    pushaw
    mov al, 0
    out 0x92, al
    cmp eax, ecx
    pushfw
    pop cx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00002E
    out 0xE4, eax
    mov eax, 0x67088B6D
    call ini
    mov ebx, 0x1C
    mov esi, 0x51
    mov edi, 0x2B
    mov ebp, 0x4F
    mov edx, 0x8087DBE3
    mov ecx, 0x23B489D1
    mov eax, 0x23BD313D
    mov al, 0
    out 0x92, al
    xor eax, [es:si+0xFFBC]
    xor edx, eax
    rol edx, 12
    mov si, 0x1E
    mov cx, 6
    rep es lodsw
    xor edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    mov eax, [0x31]
    xor edx, eax
    rol edx, 6
    mov al, 0
    out 0x92, al
    std
    mov si, 0x2B
    mov di, 0x10
    mov cx, 7
    rep movsw
    add edx, esi
    rol edx, 12
    sub edx, edi
    rol edx, 15
    cld
    xor ax, [es:ebx+0xFFFFFFFA]
    add edx, eax
    rol edx, 5
    call sum
    mov eax, 0xCA00002F
    out 0xE4, eax
    mov eax, 0xE3FFED11
    call ini
    mov ebx, 0x12
    mov esi, 0x56
    mov edi, 0x29
    mov ebp, 0x4A
    mov edx, 0xD126B402
    mov ecx, 0x3ECCC02F
    mov eax, 0xD474ADBB
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [bx+si+0xFFC2], eax
    xchg [fs:bp+0x7FAF], ch
    add edx, ecx
    rol edx, 14
    mov al, 0
    out 0x92, al
    mov cx, [ds:bp+di+0xFFB7]
    add edx, ecx
    rol edx, 4
    call sum
    mov eax, 0xCA000030
    out 0xE4, eax
    mov eax, 0xAFF720EE
    call ini
    mov ebx, 0x2AD
    mov esi, 0x131
    mov edi, 0x48
    mov ebp, 0x41
    mov edx, 0x38ADEDF3
    mov ecx, 0x6CACBBB0
    mov eax, 0x309C3BA7
    mov al, 249
    out 0x92, al
    mov ecx, 0x1D
    btc [ds:bp+si+0xFEAC], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 5
    mov ax, 0
    mov ss, ax
    mov sp, 0x3F
    push word 0xCD97
    push word [es:si+0xFEEB]
    pop cx
    sub edx, ecx
    rol edx, 15
    pop ax
    xor edx, eax
    rol edx, 14
    push ax
    pop word [gs:ebx+ebx*4+0xF295]
    mov ax, 0xFF02
    out 0x92, ax
    push ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 249
    out 0x92, al
    mov [es:di+0xFFD0], ecx
    mov al, 2
    out 0x92, al
    mov di, 0x3F
    mov eax, [bx+si+0xFC58]
    scasd
    setz al
    xor edx, eax
    rol edx, 7
    mov al, 0
    out 0x92, al
    std
    mov si, 0x8000
    mov di, 0x16
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    fs cmpsd
    setz al
    sub edx, eax
    rol edx, 3
    cld
    mov al, 0
    out 0x92, al
    mov ax, [ds:bp+si+0x7FF3]
    sub edx, eax
    rol edx, 12
    mov al, 254
    out 0x92, al
    mov si, 0x1B
    mov di, 0x9
    mov cx, 7
    rep es movsw
    xor edx, esi
    rol edx, 5
    sub edx, edi
    rol edx, 14
    mov cl, [es:di+0xFFFB]
    xor edx, ecx
    rol edx, 9
    call sum
    mov eax, 0xCA000031
    out 0xE4, eax
    mov eax, 0xBA76B78D
    call ini
    mov ebx, 0x6E
    mov esi, 0x278
    mov edi, 0x61
    mov ebp, 0x6A
    mov edx, 0x1DABB6F2
    mov ecx, 0x8BA106E
    mov eax, 0x1F039DB5
    nop
    nop
    nop
    mov ax, 0
    mov ss, ax
    mov sp, 0x3C
    enter 4, 0
    mov eax, [bp+0]
    leave
    pushaw
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pushad
    push word 0x9910
    pop word [es:0x14]
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov cx, [gs:bx+di+0xFF2F]
    sub edx, ecx
    rol edx, 9
    mov al, 0
    out 0x92, al
    sub dword [es:bx+di+0xFF51], 0x55
    mov ax, 0xFF02
    out 0x92, ax
    mov dword [0x11], 0xBFD7ABC5
    call sum
    mov eax, 0xCA000032
    out 0xE4, eax
    mov eax, 0xCEBB7F6C
    call ini
    mov ebx, 0x2FA
    mov esi, 0x58
    mov edi, 0xB
    mov ebp, 0x2AA
    mov edx, 0x4FAB3349
    mov ecx, 0xD8A6292
    mov eax, 0xF2CF26D7
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    and dword [es:bx+0xFD34], eax
    and eax, [fs:di+0x7FF3]
    sub edx, eax
    rol edx, 8
    push word [fs:0x800A]
    pop cx
    add edx, ecx
    rol edx, 13
    add ax, [es:di+0xFFFA]
    add edx, eax
    rol edx, 6
    call sum
    mov eax, 0xCA000033
    out 0xE4, eax
    mov eax, 0x2CDF8A68
    call ini
    mov ebx, 0x1A
    mov esi, 0x312
    mov edi, 0x59
    mov ebp, 0x74
    mov edx, 0x8A5059C7
    mov ecx, 0x1D48A75B
    mov eax, 0xDB55B1F1
    mov al, 0
    out 0x92, al
    lock inc dword [gs:bx+0xFFDA]
    mov di, 0x13
    mov cx, 26
    mov eax, [es:bp+0xFFB2]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosb
    mov al, 0
    out 0x92, al
    mov [es:bp+si+0xFC96], ecx
    call sum
    mov eax, 0xCA000034
    out 0xE4, eax
    mov eax, 0xD37300A0
    call ini
    mov ebx, 0x1D
    mov esi, 0x79
    mov edi, 0x75
    mov ebp, 0xDF
    mov edx, 0xEF5FFB89
    mov ecx, 0x21CDDD50
    mov eax, 0x3F4BEF88
    mov al, 0
    out 0x92, al
    nop
    nop
    mov [es:bp+si+0xFEC5], ecx
    sub ecx, [es:0x16]
    add edx, ecx
    rol edx, 6
    mov [fs:0x8033], ax
    mov ax, 0xFF02
    out 0x92, ax
    push word [di+0xFFBC]
    pop ax
    xor edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA000035
    out 0xE4, eax
    mov eax, 0xA68DBEC9
    call ini
    mov ebx, 0x2C
    mov esi, 0x7B
    mov edi, 0xA9
    mov ebp, 0x66
    mov edx, 0x32AFFE35
    mov ecx, 0x93450B44
    mov eax, 0x2C42FDB6
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 0
    out 0x92, al
    jmp short $+2
    mov al, 2
    out 0x92, al
    shrd [es:bx+si+0xFF71], ecx, 4
    fild word [di+0xFF7B]
    fistp qword [fs:0x7FF1]
    mov ax, [es:0x12]
    add edx, eax
    rol edx, 11
    and ecx, [es:ebp+0xFFFFFFA3]
    add edx, ecx
    rol edx, 8
    shrd [es:edi+0xFFFFFF5B], ecx, 7
    add byte [gs:edi+0xFF54], ah
    call sum
    mov eax, 0xCA000036
    out 0xE4, eax
    mov eax, 0x0EB53F7D
    call ini
    mov ebx, 0x13
    mov esi, 0x12
    mov edi, 0x2D
    mov ebp, 0x31C
    mov edx, 0x15B3BD8B
    mov ecx, 0x1459871
    mov eax, 0x4E175702
    mov ax, 0xFF00
    out 0x92, ax
    mov [es:0x11], eax
    mov al, 2
    out 0x92, al
    neg byte [fs:edi+0x7FDC]
    mov [es:bx+0xFFFA], cl
    mov ecx, [bx+0x27]
    sub edx, ecx
    rol edx, 1
    mov al, 0
    out 0x92, al
    mov [gs:bx+di+0xFFBE], cx
    fild dword [bx+0xFFF7]
    mov ax, 0xFF02
    out 0x92, ax
    fstp tword [es:bx+di+0xFFCA]
    call sum
    mov eax, 0xCA000037
    out 0xE4, eax
    mov eax, 0x41AF127A
    call ini
    mov ebx, 0x66
    mov esi, 0x1D
    mov edi, 0x1BA
    mov ebp, 0x1E
    mov edx, 0x1428E7B9
    mov ecx, 0xB1E28817
    mov eax, 0xB6304D53
    mov al, 249
    out 0x92, al
    mov [es:0x1F], eax
    mov dword [fs:bx+0x7F98], 0xA3138D3B
    mov al, 249
    out 0x92, al
    push word [fs:bx+si+0x7F78]
    pop cx
    sub edx, ecx
    rol edx, 14
    push word [fs:edi+esi*4+0x7DCA]
    pop cx
    add edx, ecx
    rol edx, 8
    mov al, 2
    out 0x92, al
    nop
    mov al, 0
    out 0x92, al
    test [fs:di+0x7E6B], al
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 2
    test [gs:bx+si+0xFF78], cx
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 11
    mov al, 2
    out 0x92, al
    imul ecx, [es:0x1F]
    xor edx, ecx
    rol edx, 9
    call sum
    mov eax, 0xCA000038
    out 0xE4, eax
    mov eax, 0x96C1FCEE
    call ini
    mov ebx, 0x339
    mov esi, 0x1B
    mov edi, 0x67
    mov ebp, 0x65
    mov edx, 0xE7797898
    mov ecx, 0x8E0AE000
    mov eax, 0xDAB4465A
    mov al, 0
    out 0x92, al
    add ah, [es:di+0xFFA1]
    add edx, eax
    rol edx, 10
    fnstcw word [es:0x1D]
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push word [es:0x5]
    enter 4, 0
    mov eax, [bp+0]
    leave
    pop ax
    sub edx, eax
    rol edx, 14
    push dword 0xD979E23
    cmp eax, ecx
    pushfd
    pop ecx
    mov al, 2
    out 0x92, al
    push ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, [ds:bp+di+0xFF37]
    add edx, eax
    rol edx, 9
    add word [di+0xFFA8], cx
    call sum
    mov eax, 0xCA000039
    out 0xE4, eax
    mov eax, 0x345335D2
    call ini
    mov ebx, 0x360
    mov esi, 0x38
    mov edi, 0x3E
    mov ebp, 0x64
    mov edx, 0x83C0D187
    mov ecx, 0xEC961C7D
    mov eax, 0xA84B5D8E
    mov al, 0
    out 0x92, al
    add word [es:bx+0xFCC8], 0x6E
    mov byte [es:bp+0xFFB0], 0x3E
    std
    mov si, 0x4A
    mov di, 0x26
    mov cx, 16
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsw
    cld
    mov al, 0
    out 0x92, al
    mov [fs:esi+esi*1+0x7FA4], ax
    call sum
    mov eax, 0xCA00003A
    out 0xE4, eax
    mov eax, 0x8567EF33
    call ini
    mov ebx, 0x71
    mov esi, 0x138
    mov edi, 0x75
    mov ebp, 0x6E
    mov edx, 0xB37216C2
    mov ecx, 0x7A80BF31
    mov eax, 0x293CA69E
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8016
    enter 4, 0
    mov eax, [bp+0]
    leave
    pushad
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    enter 4, 0
    mov eax, [bp+0]
    leave
    push ecx
    push ecx
    mov al, 2
    out 0x92, al
    push word 0x129F
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    or eax, eax
    setnz byte [fs:0x800D]
    std
    mov di, 0x1E
    mov eax, [es:edi+esi*4+0xFFFFFB02]
    stosb
    xor edx, esi
    rol edx, 15
    sub edx, edi
    rol edx, 14
    cld
    mov al, 0
    out 0x92, al
    mov ax, [si+0xFED3]
    sub edx, eax
    rol edx, 11
    call sum
    mov eax, 0xCA00003B
    out 0xE4, eax
    mov eax, 0x861A5733
    call ini
    mov ebx, 0x74
    mov esi, 0x77
    mov edi, 0x17
    mov ebp, 0x38
    mov edx, 0xAE151446
    mov ecx, 0x45E00F01
    mov eax, 0xDE2C87C4
    mov al, 0
    out 0x92, al
    mov al, 254
    out 0x92, al
    std
    mov si, 0x802B
    mov di, 0x4A
    mov cx, 26
    rep fs movsb
    cld
    mov si, 0x11
    mov di, 0x1D
    mov cx, 20
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repe cmpsw
    setz al
    sub edx, eax
    rol edx, 5
    add edx, ecx
    rol edx, 11
    xor edx, esi
    rol edx, 12
    sub edx, edi
    rol edx, 5
    mov ax, 0xFF02
    out 0x92, ax
    mov [bx+0xFFA1], ecx
    xor cx, [es:bp+0xFFDD]
    sub edx, ecx
    rol edx, 5
    push dword [bx+0xFFC7]
    pop ecx
    sub edx, ecx
    rol edx, 8
    mov [es:bp+0x13], ecx
    mov [es:bp+0xFFEF], ax
    push word [bx+0xFFBE]
    pop word [es:bp+0xFFDD]
    call sum
    mov eax, 0xCA00003C
    out 0xE4, eax
    mov eax, 0x2E4C2E4B
    call ini
    mov ebx, 0x36
    mov esi, 0x249
    mov edi, 0x52
    mov ebp, 0x3A
    mov edx, 0x932855F0
    mov ecx, 0x41ED9F71
    mov eax, 0xF1252689
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x26
    pushad
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    call Lc8
    jmp short Lc8_
Lc8:
    ret
Lc8_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    fild qword [es:bp+0xFFDA]
    mov al, 0
    out 0x92, al
    fstp dword [es:di+0xFFBB]
    mov al, 2
    out 0x92, al
    sub byte [es:bp+si+0xFDB6], ch
    mov ax, 0xFF00
    out 0x92, ax
    nop
    nop
    mov ax, 0xFF02
    out 0x92, ax
    xadd [es:di+0xFFC6], eax
    add edx, eax
    rol edx, 1
    shr word [es:bx+si+0xFD85], 1
    and cx, [es:bp+si+0xFD90]
    add edx, ecx
    rol edx, 4
    call sum
    mov eax, 0xCA00003D
    out 0xE4, eax
    mov eax, 0x02F4008E
    call ini
    mov ebx, 0x6A
    mov esi, 0x7D
    mov edi, 0x76
    mov ebp, 0x154
    mov edx, 0x65EC617B
    mov ecx, 0x9CDBBD12
    mov eax, 0xC5DAD4C5
    add cx, [fs:esi+ebp*4+0x7A4C]
    add edx, ecx
    rol edx, 9
    std
    mov si, 0xFFF5
    mov di, 0x13
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    gs movsb
    cld
    mov [fs:si+0x802E], ch
    push dword [si+0x2A]
    pop eax
    xor edx, eax
    rol edx, 14
    mov al, 2
    out 0x92, al
    mov cx, [fs:0x8001]
    add edx, ecx
    rol edx, 1
    push word [es:0x3]
    pop word [es:0x37]
    mov al, 254
    out 0x92, al
    mov [es:ebp+0xFFFFFEC8], ecx
    call sum
    mov eax, 0xCA00003E
    out 0xE4, eax
    mov eax, 0x6836492E
    call ini
    mov ebx, 0x43
    mov esi, 0x24
    mov edi, 0x37
    mov ebp, 0x22
    mov edx, 0xCA9C3304
    mov ecx, 0xDA66968B
    mov eax, 0xB7C736F5
    mov al, 0
    out 0x92, al
    fld dword [fs:bp+0x7FE2]
    mov al, 0
    out 0x92, al
    fistp qword [es:di+0xFFDC]
    push word [es:ebx+ebp*8+0xFFFFFEB7]
    pop ax
    add edx, eax
    rol edx, 12
    mov al, 2
    out 0x92, al
    or eax, [es:0x18]
    add edx, eax
    rol edx, 5
    call sum
    mov eax, 0xCA00003F
    out 0xE4, eax
    mov eax, 0xE8F2192A
    call ini
    mov ebx, 0x74
    mov esi, 0x21
    mov edi, 0x12
    mov ebp, 0x36A
    mov edx, 0x908A83BC
    mov ecx, 0x6376F211
    mov eax, 0xEB57F430
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    push ds
    lds eax, [fs:bx+si+0x7F5C]
    mov cx, ds
    pop ds
    movzx ecx, cx
    add edx, ecx
    rol edx, 14
    xor edx, eax
    rol edx, 4
    mov ecx, [es:bp+di+0xFCA4]
    xor edx, ecx
    rol edx, 6
    mov al, 0
    out 0x92, al
    push word [es:edi+ebx*2+0xFFFFFF10]
    pop word [es:0x1F]
    neg word [es:esi+esi*1+0xFFFFFFCA]
    call sum
    mov eax, 0xCA000040
    out 0xE4, eax
    mov eax, 0xE4E1C308
    call ini
    mov ebx, 0x64
    mov esi, 0x2A
    mov edi, 0x1C
    mov ebp, 0x72
    mov edx, 0x9B32E612
    mov ecx, 0x38610667
    mov eax, 0x5232AB11
    mov al, 0
    out 0x92, al
    add cl, [fs:bp+di+0x7F78]
    add edx, ecx
    rol edx, 13
    mov al, 2
    out 0x92, al
    mov [es:si+0xFFF4], eax
    mov ax, [fs:di+0x7FF4]
    add edx, eax
    rol edx, 11
    std
    mov di, 0x17
    mov cx, 12
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosw
    cld
    cmp eax, [es:bx+di+0xFFBC]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 15
    call sum
    mov eax, 0xCA000041
    out 0xE4, eax
    mov eax, 0x072ADAE0
    call ini
    mov ebx, 0x4C
    mov esi, 0x7C
    mov edi, 0x51
    mov ebp, 0x34
    mov edx, 0x63A7A27
    mov ecx, 0x8A1BCE6
    mov eax, 0x7B995F47
    mov al, 0
    out 0x92, al
    mov eax, [ds:bp+si+0xFF56]
    mov cx, [fs:bp+0x8003]
    add edx, ecx
    rol edx, 6
    mov ax, [fs:0x7FF1]
    sub edx, eax
    rol edx, 7
    fld qword [es:0x18]
    fstp tword [es:bp+0xFFE2]
    mov eax, [es:ebx+0xFFFFFFBD]
    add edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA000042
    out 0xE4, eax
    mov eax, 0x561A7153
    call ini
    mov ebx, 0x14
    mov esi, 0x3D
    mov edi, 0x24
    mov ebp, 0x12
    mov edx, 0xAD7DBE75
    mov ecx, 0x7B193AFF
    mov eax, 0x86BD9C32
    mov al, 2
    out 0x92, al
    or eax, eax
    sets byte [fs:bx+0x7FF2]
    movsx ecx, word [es:di+0xFFF4]
    xor edx, ecx
    rol edx, 2
    mov al, 0
    out 0x92, al
    mov ecx, 0xFFFFFFF7
    bt [fs:0x8018], cx
    sbb eax, eax
    add edx, eax
    rol edx, 2
    mov al, 2
    out 0x92, al
    and cl, [es:bp+0xFFFD]
    xor edx, ecx
    rol edx, 10
    mov al, 0
    out 0x92, al
    mov ecx, 0x87
    btc [es:si+0xFFD5], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA000043
    out 0xE4, eax
    mov eax, 0x0BFC8650
    call ini
    mov ebx, 0x1C
    mov esi, 0x252
    mov edi, 0x7E
    mov ebp, 0x66
    mov edx, 0xE84B4571
    mov ecx, 0x39E2B017
    mov eax, 0xFAB6053A
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFFE4], eax
    mov ecx, [es:edi+esi*2+0xFFFFFAFA]
    xor edx, ecx
    rol edx, 10
    mov al, 2
    out 0x92, al
    nop
    mov ax, [es:0x10]
    xor edx, eax
    rol edx, 14
    mov al, 0
    out 0x92, al
    fild qword [es:bp+si+0xFD65]
    fstp dword [es:bx+0xFFF3]
    mov al, 2
    out 0x92, al
    xor dword [es:bp+si+0xFD64], 0x2D
    call sum
    mov eax, 0xCA000044
    out 0xE4, eax
    mov eax, 0xC41D9E2B
    call ini
    mov ebx, 0xE
    mov esi, 0x304
    mov edi, 0x34
    mov ebp, 0x2EA
    mov edx, 0xCE2ECBEF
    mov ecx, 0x6EBD5061
    mov eax, 0x593B28CC
    mov [fs:bp+di+0x7D15], al
    push fs
    lfs ax, [es:0xB]
    mov cx, fs
    pop fs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 13
    xor edx, eax
    rol edx, 13
    mov ecx, [es:di+0xFFE7]
    mov [es:bx+di+0xFFE4], eax
    mov al, 0
    out 0x92, al
    shl word [fs:ebx+0x7FFD], 1
    mov ecx, 0x52
    btc [ds:ebp+edi*8+0xFFFFFB91], cx
    sbb eax, eax
    add edx, eax
    rol edx, 1
    push dword [fs:bp+si+0x7A16]
    pop dword [es:di+0xFFD1]
    call sum
    mov eax, 0xCA000045
    out 0xE4, eax
    mov eax, 0xFBFE7ED1
    call ini
    mov ebx, 0x127
    mov esi, 0x298
    mov edi, 0xDE
    mov ebp, 0x34A
    mov edx, 0xB582AF85
    mov ecx, 0x497E4FA9
    mov eax, 0x8C25AADA
    mov al, 0
    out 0x92, al
    mov eax, [es:bp+0xFCF3]
    xor edx, eax
    rol edx, 5
    push word [si+0xFD83]
    pop word [es:bx+0xFEF6]
    mov ax, 0
    mov ss, ax
    mov sp, 0x39
    cmp eax, ecx
    pushfw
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
    push word 0x9ED9
    pop cx
    xor edx, ecx
    rol edx, 5
    pop ax
    push word [fs:bx+0x7EDD]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, [es:bp+si+0xFA3B]
    sub edx, eax
    rol edx, 9
    xadd [es:ebp+0xFFFFFCC4], ecx
    xor edx, ecx
    rol edx, 12
    mov al, 0
    out 0x92, al
    mov eax, [ds:edi+edi*4+0xFFFFFBAD]
    call sum
    mov eax, 0xCA000046
    out 0xE4, eax
    mov eax, 0x6938574D
    call ini
    mov ebx, 0x6A
    mov esi, 0xF2
    mov edi, 0x6B
    mov ebp, 0x29
    mov edx, 0xA47A9774
    mov ecx, 0x212E81C1
    mov eax, 0x153747D1
    fild qword [ds:bp+di+0xFF70]
    fistp qword [si+0xFF1D]
    fild qword [es:di+0xFFB4]
    fistp qword [0x2C]
    imul ecx, [es:esi+0xFFFFFF15]
    add edx, ecx
    rol edx, 4
    call sum
    mov eax, 0xCA000047
    out 0xE4, eax
    mov eax, 0x2688E467
    call ini
    mov ebx, 0x74
    mov esi, 0x3A9
    mov edi, 0x77
    mov ebp, 0x289
    mov edx, 0xF49DF592
    mov ecx, 0xA1565B19
    mov eax, 0x427690BA
    mov al, 249
    out 0x92, al
    mov dword [es:0x30], 0x8E2E6E3D
    neg word [es:0xA]
    mov al, 2
    out 0x92, al
    nop
    nop
    jmp short $+2
    mov al, 0
    out 0x92, al
    mov ecx, 0x4F
    bt [es:ebp+0xFFFFFD87], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 12
    mov al, 2
    out 0x92, al
    mov ecx, [es:bx+0xFF95]
    add edx, ecx
    rol edx, 11
    and eax, [es:bp+0xFD82]
    add edx, eax
    rol edx, 12
    call sum
    mov eax, 0xCA000048
    out 0xE4, eax
    mov eax, 0x239A3E3D
    call ini
    mov ebx, 0x34A
    mov esi, 0x15E
    mov edi, 0x60
    mov ebp, 0x147
    mov edx, 0x79289A00
    mov ecx, 0xE949F63F
    mov eax, 0x62F10985
    mov al, 249
    out 0x92, al
    mov al, 0
    out 0x92, al
    shrd [es:0x1B], ecx, 12
    mov [es:bx+0xFCD5], ax
    mov al, 2
    out 0x92, al
    mov ah, [es:0x19]
    xor edx, eax
    rol edx, 6
    mov [es:si+0xFEA2], cx
    fild qword [es:bp+si+0xFD6A]
    fstp tword [es:bx+0xFCEA]
    mov al, 0
    out 0x92, al
    std
    mov si, 0x3D
    mov di, 0x34
    mov cx, 7
    rep es movsd
    cld
    mov al, 0
    out 0x92, al
    mov [es:bp+di+0xFEB0], ecx
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    pushad
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000049
    out 0xE4, eax
    mov eax, 0x321A2024
    call ini
    mov ebx, 0x2B
    mov esi, 0x28
    mov edi, 0x5A
    mov ebp, 0x36
    mov edx, 0x1F670E99
    mov ecx, 0x1AB39FF5
    mov eax, 0xB66C92FC
    mov al, 0
    out 0x92, al
    and dword [es:bx+di+0xFF95], ecx
    mov al, 0
    out 0x92, al
    or eax, eax
    sets byte [es:bp+0xFFD1]
    push ds
    lds ax, [gs:bx+0xFFCD]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 14
    add edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    fild qword [fs:bx+0x7FD9]
    mov al, 0
    out 0x92, al
    fstp qword [es:bx+di+0xFF95]
    dec byte [es:bx+0xFFF3]
    jmp short $+2
    test [es:bp+0xFFE1], ax
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 14
    call sum
    mov eax, 0xCA00004A
    out 0xE4, eax
    mov eax, 0xA3AF7738
    call ini
    mov ebx, 0x4
    mov esi, 0x29
    mov edi, 0xB
    mov ebp, 0xB2
    mov edx, 0x10F78B7
    mov ecx, 0xBDEC7F9B
    mov eax, 0x417FF1CB
    mov [es:bp+di+0xFF63], ax
    mov ecx, 0x40
    btr [0xF], cx
    sbb eax, eax
    add edx, eax
    rol edx, 2
    mov ax, 0xFF00
    out 0x92, ax
    fild word [es:0x11]
    fistp qword [es:bx+di+0xF]
    push dword [es:0x7]
    pop dword [0x21]
    and ecx, [es:si+0xFFEB]
    xor edx, ecx
    rol edx, 14
    xor ecx, [es:di+0x7]
    add edx, ecx
    rol edx, 12
    mov eax, [ds:bp+0xFF6D]
    add edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA00004B
    out 0xE4, eax
    mov eax, 0x2EF3184F
    call ini
    mov ebx, 0xB4
    mov esi, 0x44
    mov edi, 0x64
    mov ebp, 0x7B
    mov edx, 0x53DC98DC
    mov ecx, 0xBBDA6780
    mov eax, 0x2BDEBDAA
    mov al, 0
    out 0x92, al
    std
    mov di, 0x1D
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    stosd
    xor edx, esi
    rol edx, 8
    xor edx, edi
    rol edx, 6
    cld
    mov al, 0
    out 0x92, al
    mov ax, [si+0xFFC9]
    xor edx, eax
    rol edx, 8
    mov al, 0
    out 0x92, al
    or eax, eax
    setnz byte [es:bx+di+0xFF36]
    mov al, 2
    out 0x92, al
    mov ecx, 0x2C
    btr [es:bp+di+0xFF6F], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 12
    xadd [ds:esi+0xFFFFFFF4], eax
    xor edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA00004C
    out 0xE4, eax
    mov eax, 0x5E988213
    call ini
    mov ebx, 0x1B
    mov esi, 0x15
    mov edi, 0xF
    mov ebp, 0x19
    mov edx, 0x4989BAEA
    mov ecx, 0x5D45F545
    mov eax, 0xED123CB5
    mov al, 0
    out 0x92, al
    add dword [es:di+0xFFF3], 0x76
    mov al, 2
    out 0x92, al
    push word [fs:bx+si+0x7FD4]
    pop cx
    xor edx, ecx
    rol edx, 2
    mov [gs:ebp+0xFFE2], eax
    mov ecx, 0xCC
    btr [es:bp+si+0xFFE3], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 7
    mov cx, [fs:di+0x7FEC]
    neg byte [0x2]
    sub ecx, [fs:ebx+0x7FE9]
    sub edx, ecx
    rol edx, 3
    call sum
    mov eax, 0xCA00004D
    out 0xE4, eax
    mov eax, 0x39C73C58
    call ini
    mov ebx, 0x6E
    mov esi, 0x11
    mov edi, 0x49
    mov ebp, 0x23F
    mov edx, 0x91F8AD29
    mov ecx, 0x75F108A0
    mov eax, 0x204D927F
    mov al, 0
    out 0x92, al
    mov di, 0x29
    scasb
    setz al
    xor edx, eax
    rol edx, 12
    mov dword [es:0x6], 0x4FA4FB3D
    or eax, [es:di+0xE]
    sub edx, eax
    rol edx, 1
    sub dword [es:si+0xFFFC], eax
    mov al, 249
    out 0x92, al
    mov [es:0x4], cl
    nop
    xadd [es:di+0xFFEC], cl
    xor edx, ecx
    rol edx, 5
    call sum
    mov eax, 0xCA00004E
    out 0xE4, eax
    mov eax, 0x56C32F34
    call ini
    mov ebx, 0x38
    mov esi, 0x76
    mov edi, 0x33D
    mov ebp, 0x196
    mov edx, 0xFE58E664
    mov ecx, 0x998F8DAC
    mov eax, 0x523A3C6D
    mov al, 0
    out 0x92, al
    fild qword [gs:ebp+0xFE60]
    mov al, 2
    out 0x92, al
    fistp qword [es:0x19]
    imul ecx, [es:bp+di+0xFB42]
    sub edx, ecx
    rol edx, 11
    fild word [gs:bp+di+0xFB2A]
    fistp qword [es:0x11]
    sub ch, [fs:bp+0x7E70]
    add edx, ecx
    rol edx, 13
    mov ecx, 0x6D
    bts [es:edi+ebp*1+0xFFFFFB36], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 4
    mov al, 249
    out 0x92, al
    fld dword [es:bx+0xFFE8]
    fstp tword [es:bx+si+0xFF5C]
    cmp byte [es:bp+0xFE7E], 0x5B
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 9
    call sum
    mov eax, 0xCA00004F
    out 0xE4, eax
    mov eax, 0xB158D4D8
    call ini
    mov ebx, 0x58
    mov esi, 0xC3
    mov edi, 0x96
    mov ebp, 0x10
    mov edx, 0x34B1516D
    mov ecx, 0xE5FCF4FD
    mov eax, 0xFF1BC1A9
    mov al, 0
    out 0x92, al
    nop
    mov [fs:ebx+ebp*8+0x7F23], eax
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8012
    push word 0xBBC
    push ax
    push cx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    push dword [es:bx+si+0xFEF9]
    pop dword [es:si+0xFF4D]
    mov al, 2
    out 0x92, al
    fild dword [fs:0x8003]
    fiadd dword [bx+di+0xFF39]
    mov al, 0
    out 0x92, al
    fistp qword [es:0x1B]
    mov al, 0
    out 0x92, al
    mov word [ds:ebx+ebx*1+0xFFFFFF63], 0xFDDE
    mov di, 0xA
    mov cx, 7
    mov eax, [es:0x5]
    rep stosd
    mov word [es:bx+si+0xFEF1], 0xDBD0
    call sum
    mov eax, 0xCA000050
    out 0xE4, eax
    mov eax, 0xB7C539CD
    call ini
    mov ebx, 0xD2
    mov esi, 0x19
    mov edi, 0x173
    mov ebp, 0x3AA
    mov edx, 0xCE6DFBCE
    mov ecx, 0x4AB2399B
    mov eax, 0x5D9BE160
    mov al, 2
    out 0x92, al
    fild qword [fs:bp+di+0x7AFB]
    fistp qword [es:bp+0xFC64]
    lock add dword [es:0x1F], eax
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFC74], ax
    mov ax, [fs:0x7FFF]
    add edx, eax
    rol edx, 5
    mov dword [es:0x7], 0xD059C107
    call sum
    mov eax, 0xCA000051
    out 0xE4, eax
    mov eax, 0x6B17DB28
    call ini
    mov ebx, 0x1B
    mov esi, 0x1F
    mov edi, 0x1
    mov ebp, 0xD
    mov edx, 0xF4FCFD86
    mov ecx, 0xE9B7F7A7
    mov eax, 0x487E861
    mov al, 0
    out 0x92, al
    mov [fs:di+0x800D], ecx
    mov al, 0
    out 0x92, al
    mov si, 0xFFC3
    mov di, 0x10
    mov cx, 17
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep gs movsw
    mov [fs:0x7FF2], ecx
    call sum
    mov eax, 0xCA000052
    out 0xE4, eax
    mov eax, 0x08835123
    call ini
    mov ebx, 0x63
    mov esi, 0x7
    mov edi, 0x4C
    mov ebp, 0xFB
    mov edx, 0xF4161268
    mov ecx, 0x581374C
    mov eax, 0x90BF98C4
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 0
    out 0x92, al
    movzx eax, byte [fs:0x7FFE]
    add edx, eax
    rol edx, 15
    mov ecx, 0xD5
    bt [es:bp+0xFF0B], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 10
    mov al, 2
    out 0x92, al
    mov di, 0x1
    mov cx, 6
    mov eax, [ds:bp+di+0xFF29]
    rep stosd
    sub edx, esi
    rol edx, 1
    add edx, edi
    rol edx, 14
    mov [es:bx+di+0xFF9E], ecx
    mov ecx, 0x60
    bt [es:bx+di+0xFF8B], cx
    sbb eax, eax
    add edx, eax
    rol edx, 14
    shrd [fs:edi+0x801F], ecx, 5
    mov di, 0x12
    mov cx, 9
    mov eax, [es:bx+si+0xFFA9]
    rep stosd
    mov al, 0
    out 0x92, al
    call sum
    mov eax, 0xCA000053
    out 0xE4, eax
    mov eax, 0xA88505A8
    call ini
    mov ebx, 0x3AE
    mov esi, 0x22
    mov edi, 0x1E
    mov ebp, 0x1EC
    mov edx, 0xD7A98A28
    mov ecx, 0xF4729832
    mov eax, 0xE017F3D0
    mov al, 0
    out 0x92, al
    or eax, eax
    setnz byte [es:ebx+0xFFFFFC56]
    mov al, 2
    out 0x92, al
    mov al, [es:ebx+esi*8+0xFFFFFB55]
    add edx, eax
    rol edx, 7
    mov ax, 0xFF00
    out 0x92, ax
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8006
    push ecx
    pushaw
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pushaw
    push ecx
    cmp eax, ecx
    pushfw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000054
    out 0xE4, eax
    mov eax, 0x44512533
    call ini
    mov ebx, 0x20
    mov esi, 0xFD
    mov edi, 0x64
    mov ebp, 0x32E
    mov edx, 0x229BB6FE
    mov ecx, 0x5AC63A55
    mov eax, 0x882EF594
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x3F
    call Lc9
    jmp short Lc9_
Lc9:
    mov eax, ecx
    ret
Lc9_:
    push ecx
    cmp eax, ecx
    pushfw
    push cx
    pushaw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    movsx eax, byte [es:bp+di+0xFC73]
    sub edx, eax
    rol edx, 9
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push eax
    call Lc10
    jmp short Lc10_
Lc10:
    nop
    ret
Lc10_:
    pop eax
    sub edx, eax
    rol edx, 5
    mov al, 2
    out 0x92, al
    cmp eax, ecx
    pushfd
    pop eax
    call Lc11
    jmp short Lc11_
Lc11:
    ret
Lc11_:
    pushad
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000055
    out 0xE4, eax
    mov eax, 0x99B5DD6C
    call ini
    mov ebx, 0xBA
    mov esi, 0x6F
    mov edi, 0x73
    mov ebp, 0x5A
    mov edx, 0xC7645415
    mov ecx, 0x69132AA5
    mov eax, 0xEABEAFE3
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    and word [es:bp+0xFFC0], 0x0
    cmp ax, [di+0xFF90]
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 3
    std
    mov si, 0x8004
    mov di, 0x2D
    mov cx, 5
    rep fs movsb
    xor edx, esi
    rol edx, 2
    add edx, edi
    rol edx, 15
    cld
    test [es:0x5], ecx
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 11
    call sum
    mov eax, 0xCA000056
    out 0xE4, eax
    mov eax, 0xA54E82B9
    call ini
    mov ebx, 0x2A
    mov esi, 0x55
    mov edi, 0x5D
    mov ebp, 0x18
    mov edx, 0x2DCCEDA6
    mov ecx, 0xCF9FBC42
    mov eax, 0x88C80497
    mov al, 0
    out 0x92, al
    mov word [es:edi+ebx*8+0xFFFFFE69], 0x9E52
    mov al, 2
    out 0x92, al
    mov ecx, [es:0xA]
    add edx, ecx
    rol edx, 12
    mov ecx, 0xFFFFFFD4
    btc [fs:bp+si+0x7F8A], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 10
    mov cx, [es:0x19]
    add edx, ecx
    rol edx, 15
    mov al, 0
    out 0x92, al
    add word [gs:ebp+0xFFDD], 0x1C
    add eax, [fs:0x800C]
    add edx, eax
    rol edx, 1
    mov si, 0x4
    mov cx, 10
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es lodsd
    add edx, eax
    rol edx, 15
    mov ax, 0
    mov ss, ax
    mov sp, 0x3D
    push ecx
    pop eax
    xor edx, eax
    rol edx, 4
    push eax
    pop eax
    sub edx, eax
    rol edx, 14
    push eax
    push word [es:bp+si+0xFFBE]
    pop word [es:bx+si+0xFFAF]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000057
    out 0xE4, eax
    mov eax, 0x1F6A983F
    call ini
    mov ebx, 0x15
    mov esi, 0x56
    mov edi, 0x30B
    mov ebp, 0x38
    mov edx, 0x52F711E3
    mov ecx, 0x16C9ED97
    mov eax, 0x5F2E927E
    mov al, 0
    out 0x92, al
    add eax, [es:ebx+ebx*2+0xFFFFFFC3]
    add edx, eax
    rol edx, 7
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x800C
    push ax
    call Lc12
    jmp short Lc12_
Lc12:
    ret
Lc12_:
    pushaw
    push ecx
    push ax
    push ecx
    pop dword [es:bx+si+0xFFB2]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    sub ecx, [es:bx+0xFFEC]
    add edx, ecx
    rol edx, 15
    push fs
    lfs ax, [es:edi+esi*8+0xFFFFFA4C]
    mov cx, fs
    pop fs
    movzx ecx, cx
    add edx, ecx
    rol edx, 7
    sub edx, eax
    rol edx, 2
    call sum
    mov eax, 0xCA000058
    out 0xE4, eax
    mov eax, 0x68300E93
    call ini
    mov ebx, 0x0
    mov esi, 0x2E
    mov edi, 0x10
    mov ebp, 0x77
    mov edx, 0xEA5394D0
    mov ecx, 0xFBCECFD3
    mov eax, 0x3E385E9
    mov al, 0
    out 0x92, al
    mov byte [fs:bp+di+0x7F71], 0xB6
    mov al, 254
    out 0x92, al
    mov ecx, 0x23
    bts [es:0x7], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 15
    mov [es:bp+si+0xFF69], cl
    mov al, 0
    out 0x92, al
    mov ax, [es:0x40]
    add edx, eax
    rol edx, 9
    mov cl, [0x16]
    xor edx, ecx
    rol edx, 14
    call sum
    mov eax, 0xCA000059
    out 0xE4, eax
    mov eax, 0x93D89A1E
    call ini
    mov ebx, 0x5F
    mov esi, 0x13
    mov edi, 0x3AA
    mov ebp, 0x3E
    mov edx, 0x2A9EFF78
    mov ecx, 0x6F2311DE
    mov eax, 0x2B4632
    mov al, 0
    out 0x92, al
    fild qword [gs:bx+si+0xFF82]
    fistp qword [es:0x0]
    mov al, 254
    out 0x92, al
    std
    mov si, 0x1C
    mov di, 0x24
    mov cx, 2
    rep movsd
    cld
    mov ecx, [fs:edi+ebp*8+0x7DFD]
    push fs
    lfs ax, [0x21]
    mov cx, fs
    pop fs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 4
    xor edx, eax
    rol edx, 5
    mov eax, [fs:si+0x7FE6]
    xor edx, eax
    rol edx, 6
    mov di, 0x1F
    mov cx, 2
    rep stosd
    and ax, [es:0x7]
    sub edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA00005A
    out 0xE4, eax
    mov eax, 0x27374532
    call ini
    mov ebx, 0x1E
    mov esi, 0x266
    mov edi, 0x39
    mov ebp, 0x20F
    mov edx, 0xBE378255
    mov ecx, 0xFCD0D3CC
    mov eax, 0x672E89F6
    mov al, 0
    out 0x92, al
    mov [es:bx+di+0xFFB5], ax
    mov al, 2
    out 0x92, al
    ror word [fs:bp+0x7DEB], 5
    nop
    nop
    nop
    mov al, 0
    out 0x92, al
    or ecx, [es:bx+si+0xFD8A]
    sub edx, ecx
    rol edx, 14
    mov al, 2
    out 0x92, al
    sub ecx, [si+0xFDD3]
    sub edx, ecx
    rol edx, 12
    mov eax, [es:0xF]
    xor edx, eax
    rol edx, 3
    mov al, 0
    out 0x92, al
    mov [es:bp+di+0xFDD1], ah
    call sum
    mov eax, 0xCA00005B
    out 0xE4, eax
    mov eax, 0x2E8593EF
    call ini
    mov ebx, 0x5C
    mov esi, 0xF
    mov edi, 0x3FF
    mov ebp, 0x6A
    mov edx, 0xD9DD12B2
    mov ecx, 0xF4A24515
    mov eax, 0x3B101FBD
    mov al, 0
    out 0x92, al
    mov cx, [0xD]
    add edx, ecx
    rol edx, 5
    mov al, 2
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8017
    push cx
    push eax
    pop dword [fs:ebx+0x7F98]
    pop ax
    sub edx, eax
    rol edx, 6
    push dword [es:0xE]
    call Lc13
    jmp short Lc13_
Lc13:
    mov eax, ecx
    ret
Lc13_:
    push word [es:edi+0xFFFFFC20]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    xchg [fs:0x800A], ax
    sub edx, eax
    rol edx, 3
    mov [0x6], ecx
    mov ecx, 0x38
    btr [es:si+0xFFF4], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 15
    mov al, 0
    out 0x92, al
    or ecx, [es:si+0xFFF9]
    xor edx, ecx
    rol edx, 2
    call sum
    mov eax, 0xCA00005C
    out 0xE4, eax
    mov eax, 0xECE02EF1
    call ini
    mov ebx, 0x13
    mov esi, 0x4A
    mov edi, 0x35E
    mov ebp, 0x49
    mov edx, 0x72B64D36
    mov ecx, 0x711E5EFE
    mov eax, 0x6F346FC2
    mov ax, 0xFF00
    out 0x92, ax
    std
    mov si, 0x7FF3
    mov cx, 4
    rep fs lodsb
    xor edx, eax
    rol edx, 7
    add edx, esi
    rol edx, 11
    sub edx, edi
    rol edx, 9
    cld
    mov al, 2
    out 0x92, al
    mov [es:bx+0xFFFD], cx
    mov al, 0
    out 0x92, al
    xadd [es:ebx+0x3], ah
    sub edx, eax
    rol edx, 2
    push ds
    lds ax, [es:ebp+ebx*2+0xFFFFFF91]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 2
    sub edx, eax
    rol edx, 7
    mov cx, [0x16]
    xor edx, ecx
    rol edx, 12
    call sum
    mov eax, 0xCA00005D
    out 0xE4, eax
    mov eax, 0x413A9B24
    call ini
    mov ebx, 0x64
    mov esi, 0x6F
    mov edi, 0x1
    mov ebp, 0x3B
    mov edx, 0x532FA81E
    mov ecx, 0x7EE3D2F0
    mov eax, 0x12A76F8A
    mov al, 0
    out 0x92, al
    fild qword [fs:si+0x7F9B]
    mov al, 254
    out 0x92, al
    fstp qword [es:ebx+ebp*2+0xFFFFFF26]
    lock or byte [gs:bx+0xFF9A], ch
    mov si, 0x8001
    mov di, 0x4
    fs movsw
    mov al, 0
    out 0x92, al
    push gs
    lgs eax, [0x39]
    mov cx, gs
    pop gs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 8
    add edx, eax
    rol edx, 7
    mov al, 2
    out 0x92, al
    lock and word [fs:di+0x8004], 0x54
    mov al, 0
    out 0x92, al
    mov ecx, 0xFFFFFFE2
    btc [es:ebp+edi*4+0xFFFFFFE5], cx
    sbb eax, eax
    add edx, eax
    rol edx, 2
    call sum
    mov eax, 0xCA00005E
    out 0xE4, eax
    mov eax, 0x86EA0728
    call ini
    mov ebx, 0x2E
    mov esi, 0x27
    mov edi, 0x2F
    mov ebp, 0x6A
    mov edx, 0x64A0F9CD
    mov ecx, 0x4082EFC0
    mov eax, 0x9CDB742C
    mov al, 0
    out 0x92, al
    mov si, 0x800C
    mov di, 0x6
    fs cmpsb
    setz al
    add edx, eax
    rol edx, 14
    mov al, 2
    out 0x92, al
    fnstcw word [es:0x13]
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8011
    push cx
    mov al, 0
    out 0x92, al
    pop ax
    sub edx, eax
    rol edx, 6
    mov al, 2
    out 0x92, al
    push word [fs:ebp+esi*4+0xFFFE7F58]
    pop ax
    xor edx, eax
    rol edx, 11
    call Lc14
    jmp short Lc14_
Lc14:
    ret
Lc14_:
    push cx
    push word [es:edi+esi*8+0xFFFBFFA1]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    fnstcw word [fs:ebx+ebp*8+0x7C8A]
    mov al, 0
    out 0x92, al
    mov ax, [es:bp+si+0x7FA0]
    sub edx, eax
    rol edx, 2
    inc byte [es:0x1E]
    call sum
    mov eax, 0xCA00005F
    out 0xE4, eax
    mov eax, 0xFE39E165
    call ini
    mov ebx, 0x2C
    mov esi, 0x252
    mov edi, 0x14
    mov ebp, 0x5C
    mov edx, 0x7CE38DB5
    mov ecx, 0x769EF7A5
    mov eax, 0x3DBAC3E
    mov al, 0
    out 0x92, al
    mov ax, 0xFF00
    out 0x92, ax
    mov eax, [es:0x3]
    add edx, eax
    rol edx, 7
    push es
    les eax, [gs:bp+si+0xFD42]
    mov cx, es
    pop es
    movzx ecx, cx
    sub edx, ecx
    rol edx, 8
    sub edx, eax
    rol edx, 7
    mov al, 2
    out 0x92, al
    or eax, [es:0x7]
    xor edx, eax
    rol edx, 11
    or eax, eax
    sets byte [ds:bp+di+0xFFC4]
    call sum
    mov eax, 0xCA000060
    out 0xE4, eax
    mov eax, 0xE4773530
    call ini
    mov ebx, 0x7
    mov esi, 0x27
    mov edi, 0x5F
    mov ebp, 0x69
    mov edx, 0xCAEEC1A3
    mov ecx, 0x1B49CC98
    mov eax, 0xCC9EE2E7
    std
    mov di, 0x35
    mov cx, 12
    repne scasw
    setz al
    add edx, eax
    rol edx, 8
    add edx, ecx
    rol edx, 15
    add edx, edi
    rol edx, 8
    cld
    mov ax, [es:esi+0xE]
    sub edx, eax
    rol edx, 14
    mov al, 0
    out 0x92, al
    mov [es:si+0xFFF9], ax
    fnstcw word [es:ebx+ebx*1+0x33]
    mov al, 2
    out 0x92, al
    mov word [es:bx+0x6], 0x4FF7
    mov [ds:ebp+ebp*1+0xFFFFFF59], ecx
    call sum
    mov eax, 0xCA000061
    out 0xE4, eax
    mov eax, 0x426235C7
    call ini
    mov ebx, 0x3EC
    mov esi, 0x2C
    mov edi, 0x14
    mov ebp, 0x174
    mov edx, 0xB21D2B77
    mov ecx, 0x1AF0AC83
    mov eax, 0x75C3BC2
    mov al, 0
    out 0x92, al
    and ax, [bx+si+0xFBF9]
    add edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    cmp dword [ds:esi+edi*4+0xFFFFFF8B], 0xFB1EC6D6
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 2
    mov ax, 0xFF00
    out 0x92, ax
    and ecx, [bx+0xFC28]
    sub edx, ecx
    rol edx, 15
    mov al, 2
    out 0x92, al
    push dword [gs:di+0xFFDE]
    pop ecx
    add edx, ecx
    rol edx, 14
    sub cl, [gs:ebx+ebp*4+0xF63F]
    sub edx, ecx
    rol edx, 5
    lock xor word [es:0x1], cx
    call sum
    mov eax, 0xCA000062
    out 0xE4, eax
    mov eax, 0x33FE891E
    call ini
    mov ebx, 0x4A
    mov esi, 0x281
    mov edi, 0x2D
    mov ebp, 0x6
    mov edx, 0x1D5DEE33
    mov ecx, 0x58F0B82A
    mov eax, 0x4D0AB6AC
    mov al, 0
    out 0x92, al
    fild dword [es:bx+di+0xFFA3]
    mov al, 2
    out 0x92, al
    fstp qword [fs:edi+ebp*2+0x7FF7]
    mov dword [fs:bp+0x7FFC], 0xC6619962
    mov ecx, 0xFFFFFFFE
    btr [fs:0x8005], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    cmp word [ds:edi+ebp*2+0xFFFFFFF6], 0x312B
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 2
    mov byte [es:bp+si+0xFD95], 0x4B
    mov ecx, 0xFFFFFFB6
    bts [es:bx+si+0xFD48], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 14
    fild word [es:bp+di+0xFFDE]
    mov al, 0
    out 0x92, al
    fstp qword [es:0x20]
    call sum
    mov eax, 0xCA000063
    out 0xE4, eax
    mov eax, 0x86EEADDB
    call ini
    mov ebx, 0x59
    mov esi, 0x18
    mov edi, 0xFB
    mov ebp, 0x35
    mov edx, 0xAD23B341
    mov ecx, 0x452C6E20
    mov eax, 0xA4FEE637
    mov al, 0
    out 0x92, al
    nop
    mov al, 254
    out 0x92, al
    xor dword [fs:0x8009], eax
    sub ecx, [gs:bp+di+0xFEC0]
    add edx, ecx
    rol edx, 11
    mov dword [es:0xF], 0xCE425113
    call sum
    mov eax, 0xCA000064
    out 0xE4, eax
    mov eax, 0x3026700E
    call ini
    mov ebx, 0x73
    mov esi, 0x23F
    mov edi, 0x31
    mov ebp, 0x13E
    mov edx, 0xBC281935
    mov ecx, 0x192C60B8
    mov eax, 0xF0C26971
    mov al, 0
    out 0x92, al
    mov cx, [es:edi+ebx*4+0xFFFFFE1D]
    sub edx, ecx
    rol edx, 9
    mov al, 2
    out 0x92, al
    imul eax, [es:0x49]
    sub edx, eax
    rol edx, 11
    std
    mov si, 0x801F
    mov di, 0x35
    mov cx, 21
    rep fs movsb
    cld
    mov eax, [fs:bp+di+0x7E9F]
    xor edx, eax
    rol edx, 10
    fild dword [ds:bp+di+0xFECE]
    fistp qword [es:si+0x8031]
    call sum
    mov eax, 0xCA000065
    out 0xE4, eax
    mov eax, 0x250EAE3C
    call ini
    mov ebx, 0x58
    mov esi, 0xA
    mov edi, 0x25E
    mov ebp, 0x2D0
    mov edx, 0x52961C8
    mov ecx, 0x9CD5E2F6
    mov eax, 0x44C6FB12
    mov al, 0
    out 0x92, al
    and al, [es:bx+0xFFB7]
    sub edx, eax
    rol edx, 13
    xor cl, [es:bx+si+0xFF9F]
    add edx, ecx
    rol edx, 15
    mov ax, 0xFF02
    out 0x92, ax
    std
    mov si, 0x8001
    mov di, 0x31
    mov cx, 3
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep fs movsd
    sub edx, esi
    rol edx, 11
    sub edx, edi
    rol edx, 9
    cld
    call sum
    mov eax, 0xCA000066
    out 0xE4, eax
    mov eax, 0x5048428A
    call ini
    mov ebx, 0x69
    mov esi, 0x2A8
    mov edi, 0x13
    mov ebp, 0xCA
    mov edx, 0x9669F02B
    mov ecx, 0x94947702
    mov eax, 0x85D206CF
    mov al, 0
    out 0x92, al
    mov [es:di+0xFFF4], ecx
    mov [es:si+0xFD78], eax
    mov al, 2
    out 0x92, al
    mov [es:esi+0xFFFFFD6B], cx
    inc dword [gs:edi+0xFFDF]
    call sum
    mov eax, 0xCA000067
    out 0xE4, eax
    mov eax, 0x1403547C
    call ini
    mov ebx, 0x16
    mov esi, 0x7E
    mov edi, 0xF
    mov ebp, 0x45
    mov edx, 0x4BEA7033
    mov ecx, 0xF975BADF
    mov eax, 0x6D8030C6
    mov al, 0
    out 0x92, al
    imul eax, [fs:bx+di+0x7FE4]
    xor edx, eax
    rol edx, 15
    mov al, 254
    out 0x92, al
    add byte [es:0x15], ah
    mov al, 0
    out 0x92, al
    push word [fs:bx+si+0x7F98]
    pop cx
    add edx, ecx
    rol edx, 12
    mov al, 2
    out 0x92, al
    mov ecx, 0xFFFFFFA5
    bt [es:0x1F], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 9
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8018
    call Lc15
    jmp short Lc15_
Lc15:
    ret
Lc15_:
    push ax
    mov al, 0
    out 0x92, al
    pop word [0x3B]
    call Lc16
    jmp short Lc16_
Lc16:
    nop
    ret
Lc16_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov eax, [es:0x12]
    imul ecx, [es:0x1D]
    sub edx, ecx
    rol edx, 5
    mov al, 2
    out 0x92, al
    mov si, 0x1C
    mov cx, 13
    rep es lodsw
    add edx, eax
    rol edx, 11
    call sum
    mov eax, 0xCA000068
    out 0xE4, eax
    mov eax, 0x2EA5C0E3
    call ini
    mov ebx, 0x2D3
    mov esi, 0x73
    mov edi, 0x78
    mov ebp, 0x30F
    mov edx, 0xF4EAD889
    mov ecx, 0x7616FC5E
    mov eax, 0xF124DC24
    mov al, 0
    out 0x92, al
    mov [es:si+0xFFA9], eax
    sar dword [es:0x19], 5
    mov al, 2
    out 0x92, al
    mov ecx, [es:di+0xFF8C]
    add edx, ecx
    rol edx, 1
    mov al, 2
    out 0x92, al
    mov cx, [es:si+0xFFA0]
    sub edx, ecx
    rol edx, 13
    mov al, 0
    out 0x92, al
    sub byte [es:0x18], al
    mov ax, [es:si+0xFF90]
    sub edx, eax
    rol edx, 13
    call sum
    mov eax, 0xCA000069
    out 0xE4, eax
    mov eax, 0xD35864F8
    call ini
    mov ebx, 0x6A
    mov esi, 0x78
    mov edi, 0x23E
    mov ebp, 0x79
    mov edx, 0x974C4355
    mov ecx, 0x909AA09F
    mov eax, 0xEB66DADD
    mov al, 0
    out 0x92, al
    push dword [es:bx+0xFFA1]
    pop ecx
    sub edx, ecx
    rol edx, 1
    or dword [es:esi+0xFFFFFFA2], 0x2A
    mov si, 0x802F
    mov cx, 17
    rep fs lodsb
    xor edx, eax
    rol edx, 5
    add edx, esi
    rol edx, 6
    add edx, edi
    rol edx, 2
    lock or byte [fs:0x8029], 0x2B
    fild qword [bx+si+0x7F72]
    fistp qword [es:bp+0xFF99]
    mov al, 0
    out 0x92, al
    movzx eax, word [es:0x22]
    add edx, eax
    rol edx, 15
    fld qword [es:bx+di+0xFD5F]
    mov al, 2
    out 0x92, al
    fstp dword [gs:di+0xFDBB]
    call sum
    mov eax, 0xCA00006A
    out 0xE4, eax
    mov eax, 0x5BCAB625
    call ini
    mov ebx, 0x44
    mov esi, 0x71
    mov edi, 0x6A
    mov ebp, 0x63
    mov edx, 0xA17DBD38
    mov ecx, 0xB3A2FC68
    mov eax, 0x270C2870
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 2
    out 0x92, al
    nop
    nop
    dec byte [es:0x1F]
    mov al, 0
    out 0x92, al
    push dword [es:ebp+ebx*1+0xFFFFFF64]
    pop eax
    sub edx, eax
    rol edx, 2
    mov al, 0
    out 0x92, al
    mov [es:bx+0xFFC1], ax
    std
    mov di, 0x16
    mov cx, 1
    mov eax, [es:0x9]
    repe scasd
    setz al
    sub edx, eax
    rol edx, 2
    xor edx, ecx
    rol edx, 14
    add edx, edi
    rol edx, 2
    cld
    mov ecx, 0xFFFFFFF5
    btc [gs:bp+0xFF92], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 11
    call sum
    mov eax, 0xCA00006B
    out 0xE4, eax
    mov eax, 0x10F1D16B
    call ini
    mov ebx, 0x226
    mov esi, 0x42
    mov edi, 0x19
    mov ebp, 0x185
    mov edx, 0xE58083EB
    mov ecx, 0xB99F8B07
    mov eax, 0xF4AF69A3
    mov al, 0
    out 0x92, al
    jmp short $+2
    lock xor byte [es:bp+si+0xFE47], 0x53
    fld dword [es:bx+0xFE0C]
    fistp qword [fs:bx+0x7DE5]
    mov ax, 0xFF02
    out 0x92, ax
    fild dword [es:esi+0xFFFFFFDA]
    fistp qword [fs:bx+si+0x7DA4]
    mov ax, 0xFF02
    out 0x92, ax
    mov cx, [fs:0x800B]
    call sum
    mov eax, 0xCA00006C
    out 0xE4, eax
    mov eax, 0xA3D75A2E
    call ini
    mov ebx, 0x4C
    mov esi, 0x209
    mov edi, 0x47
    mov ebp, 0x1E
    mov edx, 0xD37D89ED
    mov ecx, 0x995E6763
    mov eax, 0xDA8896D6
    xor byte [es:ebx+0xFFFFFFBC], 0x6E
    fld dword [fs:bx+si+0x7DB2]
    fstp dword [es:0x11]
    mov al, 0
    out 0x92, al
    fild dword [es:edi+0xFFFFFFC9]
    fiadd dword [fs:di+0x7FC3]
    fstp qword [es:ebx+0xFFFFFFD2]
    call sum
    mov eax, 0xCA00006D
    out 0xE4, eax
    mov eax, 0xEC9782DF
    call ini
    mov ebx, 0x6E
    mov esi, 0x48
    mov edi, 0x63
    mov ebp, 0x30D
    mov edx, 0x22FBB9C2
    mov ecx, 0x760A4CBA
    mov eax, 0x422569C0
    mov al, 0
    out 0x92, al
    mov byte [es:bx+si+0xFF58], 0x35
    mov [es:0x1], ch
    mov al, 2
    out 0x92, al
    mov [fs:bx+di+0x7F39], cl
    fild qword [bx+0xFFAD]
    mov al, 0
    out 0x92, al
    fistp qword [fs:bp+0x7CE4]
    mov ecx, 0xC7
    btc [es:0x6], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 1
    call sum
    mov eax, 0xCA00006E
    out 0xE4, eax
    mov eax, 0x98D6E858
    call ini
    mov ebx, 0x24
    mov esi, 0x3D4
    mov edi, 0x128
    mov ebp, 0x17
    mov edx, 0x10D7A978
    mov ecx, 0x4A7B00FB
    mov eax, 0x53AB2B26
    mov al, 0
    out 0x92, al
    xor cx, [es:bp+0xFFEA]
    sub edx, ecx
    rol edx, 2
    fild qword [es:bp+si+0xFC2D]
    mov al, 2
    out 0x92, al
    fstp tword [es:ebp+0x1D]
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x27
    push eax
    call Lc17
    jmp short Lc17_
Lc17:
    nop
    ret
Lc17_:
    enter 4, 0
    mov eax, [bp+0]
    leave
    cmp eax, ecx
    pushfd
    mov al, 2
    out 0x92, al
    pushaw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, 0xFF00
    out 0x92, ax
    mov [es:bp+si+0xFC29], eax
    mov al, 2
    out 0x92, al
    nop
    mov di, 0xF
    mov cx, 20
    mov eax, [es:di+0x35]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repe scasw
    setz al
    add edx, eax
    rol edx, 3
    xor edx, ecx
    rol edx, 8
    sub edx, edi
    rol edx, 13
    and ah, [0x2C]
    sub edx, eax
    rol edx, 3
    mov al, 2
    out 0x92, al
    sub word [fs:si+0x7C3F], 0x3A
    call sum
    mov eax, 0xCA00006F
    out 0xE4, eax
    mov eax, 0x77F8E3D2
    call ini
    mov ebx, 0x1
    mov esi, 0x29
    mov edi, 0x2DC
    mov ebp, 0x33
    mov edx, 0x5970E3C1
    mov ecx, 0x152CF444
    mov eax, 0xFB659925
    mov al, 0
    out 0x92, al
    mov [gs:0xFFF2], al
    mov al, 2
    out 0x92, al
    fld qword [ds:esi+ebx*2+0xFFFFFFE7]
    mov al, 0
    out 0x92, al
    fstp tword [es:ebx+edi*4+0xFFFFF4A1]
    mov [es:0x11], ecx
    xor byte [gs:di+0xFD23], 0x63
    fild word [fs:di+0x7D15]
    fistp qword [es:di+0xFD35]
    lock and word [es:0x0], cx
    mov al, 2
    out 0x92, al
    test [ds:bp+si+0xFFDB], eax
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 12
    call sum
    mov eax, 0xCA000070
    out 0xE4, eax
    mov eax, 0x8792DDAE
    call ini
    mov ebx, 0x13
    mov esi, 0x23
    mov edi, 0x3E
    mov ebp, 0x44
    mov edx, 0x429BD217
    mov ecx, 0x40C24A1B
    mov eax, 0xA2F42AE6
    mov al, 0
    out 0x92, al
    mov si, 0x7FD0
    mov di, 0x18
    mov cx, 11
    rep fs movsw
    mov al, 2
    out 0x92, al
    mov dword [es:edi+0xFFFFFFE7], 0x33637CA
    push word [es:di+0xFFEC]
    pop word [es:0x2C]
    mov eax, [es:ebp+edi*8+0xFFFFFE82]
    sub edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA000071
    out 0xE4, eax
    mov eax, 0xDA46288D
    call ini
    mov ebx, 0x7B
    mov esi, 0xD
    mov edi, 0x21
    mov ebp, 0x76
    mov edx, 0x6595F88E
    mov ecx, 0xDD5A7927
    mov eax, 0xEE235D7C
    mov ax, [fs:0x800B]
    sub edx, eax
    rol edx, 13
    dec byte [es:0x40]
    btc dword [di+0x17], 0
    sbb eax, eax
    add edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA000072
    out 0xE4, eax
    mov eax, 0x089EB9C3
    call ini
    mov ebx, 0x6A
    mov esi, 0x0
    mov edi, 0x16
    mov ebp, 0x59
    mov edx, 0x9C8717D4
    mov ecx, 0x90D2581E
    mov eax, 0xA8FD436D
    mov al, 0
    out 0x92, al
    mov eax, [es:bp+si+0xFFC1]
    mov al, 2
    out 0x92, al
    and ecx, [es:bp+si+0xFFCB]
    sub edx, ecx
    rol edx, 11
    mov [es:bx+di+0xFFBF], ax
    mov al, 0
    out 0x92, al
    cmp cl, [es:ebx+0xFFFFFF9A]
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 4
    mov al, 2
    out 0x92, al
    xor ax, [fs:bx+si+0x7F89]
    add edx, eax
    rol edx, 6
    mov ecx, [fs:di+0x8008]
    mov eax, [fs:si+0x800A]
    add edx, eax
    rol edx, 2
    mov al, 0
    out 0x92, al
    jmp short $+2
    call sum
    mov eax, 0xCA000073
    out 0xE4, eax
    mov eax, 0xC2D3FD1C
    call ini
    mov ebx, 0x56
    mov esi, 0x3C
    mov edi, 0x7A
    mov ebp, 0x51
    mov edx, 0xF70C2A3
    mov ecx, 0x162126C3
    mov eax, 0x2F9F3335
    mov al, 0
    out 0x92, al
    std
    mov si, 0x1D
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    es lodsw
    add edx, eax
    rol edx, 3
    add edx, esi
    rol edx, 14
    sub edx, edi
    rol edx, 8
    cld
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    pushaw
    mov al, 2
    out 0x92, al
    cmp eax, ecx
    pushfd
    pop ecx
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
    movsx ecx, word [ds:bp+di+0xFF4E]
    xor edx, ecx
    rol edx, 4
    mov si, 0x8009
    mov di, 0x1A
    mov cx, 24
    rep fs movsb
    sub edx, esi
    rol edx, 9
    add edx, edi
    rol edx, 2
    mov al, 0
    out 0x92, al
    sub ecx, [fs:0x8003]
    xor edx, ecx
    rol edx, 1
    push word [fs:edi+0x7FED]
    pop word [fs:edi+0x7FC4]
    mov al, 2
    out 0x92, al
    sub dword [0x4], eax
    shrd [es:0xF], ecx, 9
    call sum
    mov eax, 0xCA000074
    out 0xE4, eax
    mov eax, 0xA1846B0D
    call ini
    mov ebx, 0x2C
    mov esi, 0x65
    mov edi, 0x3F
    mov ebp, 0x29A
    mov edx, 0x830526C5
    mov ecx, 0xD1F05F03
    mov eax, 0x599DA921
    mov al, 0
    out 0x92, al
    imul eax, [fs:bp+0x7D70]
    sub edx, eax
    rol edx, 3
    mov ecx, 0xFFFFFFA5
    btc [0x18], cx
    sbb eax, eax
    add edx, eax
    rol edx, 4
    mov ax, 0xFF00
    out 0x92, ax
    fild word [es:bx+si+0xFF85]
    fistp qword [ds:ebp+0xFFFFFD8A]
    call sum
    mov eax, 0xCA000075
    out 0xE4, eax
    mov eax, 0xE9EAF9F5
    call ini
    mov ebx, 0x36
    mov esi, 0x3B
    mov edi, 0x1BD
    mov ebp, 0x21
    mov edx, 0x57A57FA2
    mov ecx, 0xC962C962
    mov eax, 0xE7D51CD3
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov cx, [gs:bp+di+0xFE1B]
    xor edx, ecx
    rol edx, 1
    or byte [fs:bp+0x7FE8], al
    mov al, 0
    out 0x92, al
    lock inc word [es:0x1]
    mov ax, 0xFF02
    out 0x92, ax
    mov cl, [ds:bp+si+0xFFBD]
    add edx, ecx
    rol edx, 10
    mov al, 0
    out 0x92, al
    or eax, eax
    setnz byte [fs:bp+di+0x7E5E]
    call sum
    mov eax, 0xCA000076
    out 0xE4, eax
    mov eax, 0x14F571F0
    call ini
    mov ebx, 0x3C9
    mov esi, 0x24
    mov edi, 0x1C
    mov ebp, 0x250
    mov edx, 0xAEC66F7E
    mov ecx, 0x40B63BF6
    mov eax, 0x282B7449
    mov al, 0
    out 0x92, al
    sub ecx, [es:ebx+ebp*1+0xFFFFF9F7]
    add edx, ecx
    rol edx, 4
    mov ax, 0
    mov ss, ax
    mov sp, 0x3F
    pushad
    push word [es:0x14]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 254
    out 0x92, al
    cmp ecx, [es:bx+di+0xFC1C]
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 11
    mov word [es:bx+0xFC3C], 0x6F44
    call sum
    mov eax, 0xCA000077
    out 0xE4, eax
    mov eax, 0x47A8AA23
    call ini
    mov ebx, 0x56
    mov esi, 0x3C
    mov edi, 0x4A
    mov ebp, 0x28
    mov edx, 0x774A053
    mov ecx, 0x12C3B81D
    mov eax, 0xCE4B20DF
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 2
    out 0x92, al
    mov ecx, [es:bx+0xFFCA]
    add edx, ecx
    rol edx, 1
    mov al, 249
    out 0x92, al
    mov eax, [es:0x29]
    add edx, eax
    rol edx, 13
    mov ax, 0
    mov ss, ax
    mov sp, 0x38
    push word [gs:bp+si+0xFF92]
    push ax
    push ax
    pop cx
    xor edx, ecx
    rol edx, 10
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    imul eax, [si+0xFFFE]
    sub edx, eax
    rol edx, 10
    mov eax, [es:0x40]
    mov al, 2
    out 0x92, al
    mov al, [bx+di+0xFF94]
    add edx, eax
    rol edx, 15
    call sum
    mov eax, 0xCA000078
    out 0xE4, eax
    mov eax, 0x45A65E2E
    call ini
    mov ebx, 0x336
    mov esi, 0x27D
    mov edi, 0x3D
    mov ebp, 0x41
    mov edx, 0x793B7188
    mov ecx, 0xF199A2B5
    mov eax, 0x52B27D6B
    mov al, 0
    out 0x92, al
    or eax, eax
    sets byte [es:0x8]
    and eax, [es:ebx+0xFFFFFCF6]
    add edx, eax
    rol edx, 12
    mov ecx, [es:0x1A]
    xor edx, ecx
    rol edx, 14
    mov al, 2
    out 0x92, al
    xor cx, [es:bx+0xFCDE]
    add edx, ecx
    rol edx, 10
    mov cx, [ds:ebp+0xFFFFFFF2]
    sub edx, ecx
    rol edx, 5
    and dword [es:bx+si+0xFA5C], 0x7B
    push fs
    lfs ax, [ds:ebx+edi*8+0xFFFFFAF0]
    mov cx, fs
    pop fs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 9
    sub edx, eax
    rol edx, 9
    mov al, 254
    out 0x92, al
    fild word [es:bp+di+0xFFA0]
    fbstp tword [es:bx+si+0xFA68]
    call sum
    mov eax, 0xCA000079
    out 0xE4, eax
    mov eax, 0x50FCEFED
    call ini
    mov ebx, 0x69
    mov esi, 0x7F
    mov edi, 0x15
    mov ebp, 0x3F
    mov edx, 0xBC1E2F80
    mov ecx, 0xD5B0EB3
    mov eax, 0xF3D799C9
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    fild dword [es:di+0xFFF3]
    mov al, 249
    out 0x92, al
    fistp qword [es:ebx+0xFFFFFF98]
    mov [ds:bp+di+0xFFE2], cx
    call sum
    mov eax, 0xCA00007A
    out 0xE4, eax
    mov eax, 0xC01A5A1C
    call ini
    mov ebx, 0x22
    mov esi, 0x197
    mov edi, 0x3F
    mov ebp, 0x36F
    mov edx, 0x6F1B3E00
    mov ecx, 0x55EB1BCD
    mov eax, 0x87EF418D
    std
    mov si, 0x36
    mov cx, 16
    rep lodsw
    xor edx, eax
    rol edx, 13
    cld
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    mov al, 0
    out 0x92, al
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
    push dword [es:bp+di+0xFC55]
    push ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov cl, [es:0x14]
    mov ch, [fs:bx+0x7FE4]
    nop
    call sum
    mov eax, 0xCA00007B
    out 0xE4, eax
    mov eax, 0xB368029C
    call ini
    mov ebx, 0x79
    mov esi, 0x1F
    mov edi, 0x17
    mov ebp, 0x44
    mov edx, 0x85717222
    mov ecx, 0xD33E53E5
    mov eax, 0x9696680E
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 2
    out 0x92, al
    fild word [gs:0xFFFD]
    fbstp tword [fs:ebp+0x7FB2]
    mov al, 0
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x3E
    mov al, 2
    out 0x92, al
    push word 0x89
    push ax
    pop word [es:bp+si+0xFFBA]
    push ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    sub cx, [es:di+0xFFFE]
    sub edx, ecx
    rol edx, 11
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2F
    push word 0xC312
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
    mov eax, 0xCA00007C
    out 0xE4, eax
    mov eax, 0x6D9456B2
    call ini
    mov ebx, 0x1C
    mov esi, 0x20
    mov edi, 0x26
    mov ebp, 0x4
    mov edx, 0x394F163E
    mov ecx, 0x8144B1CF
    mov eax, 0xAAB5CCF4
    mov al, 0
    out 0x92, al
    mov ax, [es:bx+si+0xFFDD]
    and ch, [fs:edi+0x7FCD]
    add edx, ecx
    rol edx, 15
    shr dword [es:edi+ebx*2+0xFFFFFFBB], 3
    mov al, 2
    out 0x92, al
    mov [es:ebx+ebp*4+0xFFFFFFDC], cl
    mov [ds:bp+0x33], eax
    nop
    nop
    nop
    mov si, 0x1B
    mov di, 0x4
    mov cx, 11
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep es movsb
    or dword [es:bp+di+0xC], 0x5E
    call sum
    mov eax, 0xCA00007D
    out 0xE4, eax
    mov eax, 0xC09FB64E
    call ini
    mov ebx, 0x6C
    mov esi, 0x66
    mov edi, 0x55
    mov ebp, 0x40
    mov edx, 0x5D6AEFE0
    mov ecx, 0xF64C2BE3
    mov eax, 0x9954FFAF
    push fs
    lfs ax, [es:0x17]
    mov cx, fs
    pop fs
    movzx ecx, cx
    add edx, ecx
    rol edx, 13
    xor edx, eax
    rol edx, 4
    sub ah, [es:bx+0xFFAA]
    add edx, eax
    rol edx, 2
    mov [es:si+0xFFAD], ecx
    fild qword [es:bx+si+0xFF45]
    mov ax, 0xFF00
    out 0x92, ax
    fstp dword [es:0x3A]
    not word [bx+0xFFAD]
    mov ecx, [es:bp+di+0xFF70]
    xor edx, ecx
    rol edx, 6
    call sum
    mov eax, 0xCA00007E
    out 0xE4, eax
    mov eax, 0x8F9EF016
    call ini
    mov ebx, 0xF
    mov esi, 0x44
    mov edi, 0x1D
    mov ebp, 0x25
    mov edx, 0x3EE5A626
    mov ecx, 0xB5C20E7C
    mov eax, 0xDC55B9E
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFFF9], al
    mov [es:ebp+0xFFFFFFF8], ax
    push dword [fs:ebx+ebp*4+0x7F62]
    pop dword [es:bx+di+0x1F]
    sub ecx, [es:0xC]
    xor edx, ecx
    rol edx, 6
    mov al, 2
    out 0x92, al
    lock or byte [0x2E], al
    or ecx, [es:bx+0x9]
    add edx, ecx
    rol edx, 15
    call sum
    mov eax, 0xCA00007F
    out 0xE4, eax
    mov eax, 0xBF3DF5B8
    call ini
    mov ebx, 0xF5
    mov esi, 0x33D
    mov edi, 0x57
    mov ebp, 0x57
    mov edx, 0x9C5A4889
    mov ecx, 0xE8199CD1
    mov eax, 0xF88BDF56
    mov al, 0
    out 0x92, al
    shrd [fs:bx+di+0x7EAC], ecx, 13
    mov ecx, [es:di+0xFFBF]
    xor edx, ecx
    rol edx, 9
    mov dword [0x13], 0xE6F5C330
    mov [es:0xE], ax
    mov al, 2
    out 0x92, al
    mov cx, [ds:ebx+esi*1+0xFFFFFBEB]
    mov al, 0
    out 0x92, al
    or cx, [es:bp+di+0xFF68]
    xor edx, ecx
    rol edx, 15
    call sum
    mov eax, 0xCA000080
    out 0xE4, eax
    mov eax, 0x079C0532
    call ini
    mov ebx, 0x2D2
    mov esi, 0xE4
    mov edi, 0x1E
    mov ebp, 0x165
    mov edx, 0x73632E41
    mov ecx, 0x1BFE2543
    mov eax, 0xD9EA2597
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov si, 0x1A
    es lodsw
    xor edx, eax
    rol edx, 11
    mov al, 0
    out 0x92, al
    lock and byte [gs:bx+si+0xFD0B], ch
    fld dword [es:0x20]
    fstp tword [si+0x15]
    fild dword [es:ebx+0xFFFFFD4C]
    fistp qword [ds:bp+0xFEA3]
    mov al, 0
    out 0x92, al
    push word [es:ebx+0xFFFFFD4D]
    pop cx
    add edx, ecx
    rol edx, 9
    cmp ecx, [0x3B]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 12
    mov al, 2
    out 0x92, al
    mov [es:bx+di+0xFD34], cx
    call sum
    mov eax, 0xCA000081
    out 0xE4, eax
    mov eax, 0xCB54C7AA
    call ini
    mov ebx, 0x6E
    mov esi, 0x7B
    mov edi, 0x123
    mov ebp, 0x58
    mov edx, 0x8C291CE3
    mov ecx, 0x56562DA
    mov eax, 0xC58BCDDF
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 2
    out 0x92, al
    mov di, 0x2D
    mov cx, 20
    mov eax, [es:bp+0xFFC0]
    repne scasb
    setz al
    xor edx, eax
    rol edx, 13
    xor edx, ecx
    rol edx, 14
    sub edx, edi
    rol edx, 1
    mov al, 254
    out 0x92, al
    fild qword [si+0xFFA5]
    fistp qword [fs:bx+0x7F98]
    mov al, 0
    out 0x92, al
    mov [es:ebx+0xFFFFFFBB], ax
    mov eax, [es:si+0xFF91]
    sub edx, eax
    rol edx, 4
    mov ax, 0
    mov ss, ax
    mov sp, 0x38
    enter 4, 0
    mov eax, [bp+0]
    leave
    cmp eax, ecx
    pushfw
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    add cl, [es:0x12]
    add edx, ecx
    rol edx, 5
    mov al, 0
    out 0x92, al
    add eax, [fs:bp+si+0x7F29]
    sub edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA000082
    out 0xE4, eax
    mov eax, 0x2BC71E0A
    call ini
    mov ebx, 0x1F
    mov esi, 0x51
    mov edi, 0x36
    mov ebp, 0x2AC
    mov edx, 0xF164F792
    mov ecx, 0x4D0CDC96
    mov eax, 0xEBB113A7
    mov ax, 0xFF00
    out 0x92, ax
    mov [fs:ebx+esi*2+0x7F46], al
    mov [es:ebp+esi*1+0xFFFFFD1B], ah
    push dword [es:di+0xFFE0]
    pop dword [gs:bx+0xFFD4]
    fld dword [es:0x4]
    fistp qword [si+0xFFD0]
    mov si, 0x7FDB
    mov di, 0xE
    mov cx, 6
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repne fs cmpsd
    setz al
    sub edx, eax
    rol edx, 9
    sub edx, ecx
    rol edx, 1
    sub edx, esi
    rol edx, 9
    xor edx, edi
    rol edx, 12
    cmp dword [es:0xE], 0x3CFE9144
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 7
    call sum
    mov eax, 0xCA000083
    out 0xE4, eax
    mov eax, 0xEBA37CB4
    call ini
    mov ebx, 0xC7
    mov esi, 0x7B
    mov edi, 0x7D
    mov ebp, 0x39D
    mov edx, 0x7E5CE9AA
    mov ecx, 0x2C4817ED
    mov eax, 0x81E7F8FE
    mov ax, 0xFF00
    out 0x92, ax
    cmp byte [bx+di+0xFEF6], 0x64
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 7
    mov [0x1C], ax
    std
    mov si, 0x37
    mov di, 0x3D
    mov cx, 4
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsd
    cld
    mov al, 0
    out 0x92, al
    mov ax, [ds:bp+di+0xFC55]
    add edx, eax
    rol edx, 7
    mov word [es:0x1D], 0xA584
    mov al, 2
    out 0x92, al
    call sum
    mov eax, 0xCA000084
    out 0xE4, eax
    mov eax, 0x5F4DFF52
    call ini
    mov ebx, 0x11C
    mov esi, 0x11
    mov edi, 0x5
    mov ebp, 0x1
    mov edx, 0x7C62C9B8
    mov ecx, 0x4223C6D9
    mov eax, 0xB9F60EF2
    mov al, 0
    out 0x92, al
    mov cx, [es:di+0x3C]
    xor edx, ecx
    rol edx, 9
    mov al, 2
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x31
    mov al, 0
    out 0x92, al
    call Lc18
    jmp short Lc18_
Lc18:
    ret
Lc18_:
    call Lc19
    jmp short Lc19_
Lc19:
    ret
Lc19_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    sub ah, [es:esi+ebx*2+0xFFFFFDCF]
    sub edx, eax
    rol edx, 15
    mov si, 0x29
    mov di, 0x30
    mov cx, 8
    rep es movsd
    xor edx, esi
    rol edx, 10
    sub edx, edi
    rol edx, 11
    sub ecx, [es:bp+0x1B]
    add edx, ecx
    rol edx, 11
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x22
    push dword [fs:bp+si+0x7FB2]
    pop dword [fs:bx+0x7EE7]
    call Lc20
    jmp short Lc20_
Lc20:
    mov eax, ecx
    ret
Lc20_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000085
    out 0xE4, eax
    mov eax, 0x426A1A6B
    call ini
    mov ebx, 0x31
    mov esi, 0x337
    mov edi, 0x5
    mov ebp, 0x399
    mov edx, 0xAE5F4D22
    mov ecx, 0x2582EA0
    mov eax, 0x52CBC228
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    mov [ds:bp+0xFC73], ax
    mov ax, 0xFF02
    out 0x92, ax
    std
    mov si, 0x8011
    mov di, 0x39
    mov cx, 10
    repe fs cmpsd
    setz al
    xor edx, eax
    rol edx, 12
    sub edx, ecx
    rol edx, 10
    xor edx, esi
    rol edx, 4
    sub edx, edi
    rol edx, 1
    cld
    or eax, eax
    sets byte [es:ebp+0xFFFFFC70]
    mov [fs:ebx+ebp*1+0x7C45], ax
    or byte [bx+0xFFEC], 0x53
    lock inc dword [es:bx+0xFFD2]
    fild word [es:bx+0xFFEE]
    fistp qword [es:ebx+ebx*1+0xFFFFFFB2]
    call sum
    mov eax, 0xCA000086
    out 0xE4, eax
    mov eax, 0x6A6E4862
    call ini
    mov ebx, 0xF7
    mov esi, 0x10
    mov edi, 0x42
    mov ebp, 0x59
    mov edx, 0xF45D6EEB
    mov ecx, 0x51E08814
    mov eax, 0x20AE407E
    mov al, 0
    out 0x92, al
    jmp short $+2
    mov al, 2
    out 0x92, al
    std
    mov si, 0x8003
    mov di, 0x27
    mov cx, 2
    rep fs movsw
    cld
    mov al, 0
    out 0x92, al
    xor dword [es:0x2], 0x14
    push dword [es:bx+di+0xFF01]
    pop eax
    sub edx, eax
    rol edx, 4
    mov [es:0x3C], cl
    nop
    nop
    nop
    call sum
    mov eax, 0xCA000087
    out 0xE4, eax
    mov eax, 0xE9D7DB60
    call ini
    mov ebx, 0x2B
    mov esi, 0x17C
    mov edi, 0x6C
    mov ebp, 0x66
    mov edx, 0xB13CA286
    mov ecx, 0x54EF052C
    mov eax, 0xC79EBB35
    fild qword [es:bp+di+0xFF51]
    fbstp tword [es:bx+0xFFD7]
    mov ecx, 0x58
    bts [fs:bp+si+0x7E11], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 6
    mov [si+0xFEB9], ecx
    mov al, 2
    out 0x92, al
    mov ecx, 0xFFFFFFF6
    bt [es:bp+0xFFD6], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    mov [fs:0x8006], ecx
    push word [es:bx+si+0xFE7D]
    pop cx
    add edx, ecx
    rol edx, 4
    call sum
    mov eax, 0xCA000088
    out 0xE4, eax
    mov eax, 0x2053989C
    call ini
    mov ebx, 0x60
    mov esi, 0x28
    mov edi, 0x36
    mov ebp, 0x0
    mov edx, 0xC76A7586
    mov ecx, 0x2F88A73B
    mov eax, 0x31A0060D
    mov al, 249
    out 0x92, al
    mov ecx, 0xFFFFFFF9
    btr [fs:bx+0x7FC0], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 12
    push dword [fs:0x800A]
    pop eax
    add edx, eax
    rol edx, 1
    fild word [es:bx+0xFFC0]
    fstp qword [es:0x0]
    std
    mov si, 0x7FFD
    mov cx, 5
    rep fs lodsd
    xor edx, eax
    rol edx, 10
    cld
    mov [es:bx+si+0x7FBB], ah
    nop
    nop
    call sum
    mov eax, 0xCA000089
    out 0xE4, eax
    mov eax, 0xA70BB734
    call ini
    mov ebx, 0x72
    mov esi, 0x4B
    mov edi, 0x37
    mov ebp, 0x16
    mov edx, 0xF3B1B844
    mov ecx, 0xEF84513A
    mov eax, 0xDC3E85C6
    mov al, 0
    out 0x92, al
    push ds
    lds eax, [es:bx+di+0xFF59]
    mov cx, ds
    pop ds
    movzx ecx, cx
    sub edx, ecx
    rol edx, 7
    xor edx, eax
    rol edx, 3
    mov al, 254
    out 0x92, al
    movsx eax, word [es:bp+di+0xFFC2]
    sub edx, eax
    rol edx, 8
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x800E
    push dword [es:bp+di+0xFFB4]
    mov al, 2
    out 0x92, al
    push eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    mov si, 0x6
    mov di, 0x0
    mov cx, 11
    rep movsw
    sub edx, esi
    rol edx, 7
    add edx, edi
    rol edx, 15
    mov al, 249
    out 0x92, al
    fnstcw word [ds:bp+0xFFF7]
    add ecx, [es:bp+di+0xFFDB]
    xor edx, ecx
    rol edx, 13
    call sum
    mov eax, 0xCA00008A
    out 0xE4, eax
    mov eax, 0xB0118203
    call ini
    mov ebx, 0x37
    mov esi, 0x5B
    mov edi, 0x16
    mov ebp, 0x3EE
    mov edx, 0x8EE096A3
    mov ecx, 0xB03C3EA7
    mov eax, 0xDE63D992
    mov al, 249
    out 0x92, al
    cmp word [fs:bx+si+0x7F72], 0xF18F
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 6
    mov al, 2
    out 0x92, al
    mov si, 0x3E
    mov di, 0x47
    mov cx, 0
    repe es cmpsd
    setz al
    xor edx, eax
    rol edx, 10
    add edx, ecx
    rol edx, 11
    xor edx, esi
    rol edx, 10
    sub edx, edi
    rol edx, 13
    fnstcw word [es:bx+0xFFD9]
    mov al, 2
    out 0x92, al
    sub dword [es:ebp+0xFFFFFC2B], ecx
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFC30], eax
    mov ecx, [fs:bx+0x7FC7]
    mov al, 2
    out 0x92, al
    jmp short $+2
    mov ax, 0xFF00
    out 0x92, ax
    shrd [es:bx+0xFFD1], cx, 2
    call sum
    mov eax, 0xCA00008B
    out 0xE4, eax
    mov eax, 0x1F9BD451
    call ini
    mov ebx, 0x14
    mov esi, 0x7F
    mov edi, 0x8
    mov ebp, 0x3B4
    mov edx, 0xEF2CDC8
    mov ecx, 0x808FC01C
    mov eax, 0x59239F21
    mov al, 0
    out 0x92, al
    fld qword [es:bx+0x2]
    mov al, 2
    out 0x92, al
    fistp qword [es:0x5]
    push word [es:si+0xFF9C]
    pop word [fs:ebp+ebp*8+0x5EB2]
    std
    mov si, 0x8003
    mov di, 0x2E
    mov cx, 36
    repne fs cmpsb
    setz al
    xor edx, eax
    rol edx, 8
    sub edx, ecx
    rol edx, 1
    add edx, esi
    rol edx, 15
    xor edx, edi
    rol edx, 7
    cld
    mov al, 2
    out 0x92, al
    sub word [es:0x8], cx
    std
    mov si, 0x9
    mov di, 0xC
    mov cx, 2
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repne cmpsd
    setz al
    xor edx, eax
    rol edx, 2
    sub edx, ecx
    rol edx, 8
    sub edx, esi
    rol edx, 13
    sub edx, edi
    rol edx, 8
    cld
    mov [es:bp+0xFC52], cx
    cmpxchg [fs:bx+0x7FE2], ecx
    add edx, eax
    rol edx, 5
    call sum
    mov eax, 0xCA00008C
    out 0xE4, eax
    mov eax, 0x7D23D7FF
    call ini
    mov ebx, 0x381
    mov esi, 0x10D
    mov edi, 0x6C
    mov ebp, 0x355
    mov edx, 0x2E65CD8F
    mov ecx, 0x44E80294
    mov eax, 0x4791CB38
    mov al, 249
    out 0x92, al
    sub dword [es:0x35], 0x7D
    mov [es:0x1D], cx
    mov al, 2
    out 0x92, al
    mov ax, [es:bp+di+0xFC5E]
    add edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA00008D
    out 0xE4, eax
    mov eax, 0xCA552156
    call ini
    mov ebx, 0x51
    mov esi, 0x339
    mov edi, 0x43
    mov ebp, 0xC
    mov edx, 0x3241A385
    mov ecx, 0x6EF4A291
    mov eax, 0x5AFDB645
    xchg [es:bp+si+0xFCD3], eax
    add edx, eax
    rol edx, 14
    mov ax, 0xFF00
    out 0x92, ax
    mov [es:bx+0xFFAF], ax
    mov ecx, [es:bp+0xFFF8]
    add edx, ecx
    rol edx, 1
    push fs
    lfs ax, [es:si+0xFCE7]
    mov cx, fs
    pop fs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 1
    add edx, eax
    rol edx, 11
    mov al, 0
    out 0x92, al
    mov cx, [fs:bx+di+0x7F7B]
    sub edx, ecx
    rol edx, 4
    mov eax, [es:si+0xFCE6]
    add edx, eax
    rol edx, 4
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8023
    push dword 0xC698E0BE
    pop ecx
    add edx, ecx
    rol edx, 15
    pushad
    pushaw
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
    call sum
    mov eax, 0xCA00008E
    out 0xE4, eax
    mov eax, 0x05FDBEC8
    call ini
    mov ebx, 0x40
    mov esi, 0x115
    mov edi, 0x3B6
    mov ebp, 0x349
    mov edx, 0xD4AC5492
    mov ecx, 0x91156C8
    mov eax, 0xACC8A465
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x32
    push ax
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:di+0xFC4B], ax
    test [es:ebp+0xFFFFFCF7], eax
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 7
    mov ax, 0xFF02
    out 0x92, ax
    push es
    les eax, [ds:esi+ebp*4+0xFFFFF1C7]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 2
    add edx, eax
    rol edx, 15
    imul eax, [es:di+0xFC66]
    sub edx, eax
    rol edx, 10
    lock xor dword [bx+si+0xFECD], 0x77
    sub eax, [es:bx+si+0xFEC9]
    sub edx, eax
    rol edx, 1
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x27
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 0
    out 0x92, al
    push dword 0x414D4C45
    pop eax
    xor edx, eax
    rol edx, 1
    call Lc21
    jmp short Lc21_
Lc21:
    nop
    ret
Lc21_:
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00008F
    out 0xE4, eax
    mov eax, 0x04707423
    call ini
    mov ebx, 0x2F
    mov esi, 0x172
    mov edi, 0x5B
    mov ebp, 0x195
    mov edx, 0x448799FB
    mov ecx, 0x1D18C84
    mov eax, 0x3C3C12DF
    mov al, 0
    out 0x92, al
    or ecx, [gs:bp+si+0xFCF1]
    sub edx, ecx
    rol edx, 11
    std
    mov di, 0x20
    mov cx, 0
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repe scasd
    setz al
    xor edx, eax
    rol edx, 3
    xor edx, ecx
    rol edx, 12
    sub edx, edi
    rol edx, 3
    cld
    mov dword [es:bx+0xFFE9], 0xA5F75F8C
    nop
    std
    mov si, 0xFFF9
    mov di, 0x4
    mov cx, 0
    rep gs movsb
    sub edx, esi
    rol edx, 10
    xor edx, edi
    rol edx, 10
    cld
    mov dword [es:bp+0xFE96], 0x34C17EE7
    call sum
    mov eax, 0xCA000090
    out 0xE4, eax
    mov eax, 0x9C627A5E
    call ini
    mov ebx, 0xB
    mov esi, 0x78
    mov edi, 0x2D
    mov ebp, 0x40
    mov edx, 0xEFE81411
    mov ecx, 0x57CE553D
    mov eax, 0x736FD6D9
    mov al, 0
    out 0x92, al
    mov [si+0xFF88], cx
    mov al, 2
    out 0x92, al
    std
    mov si, 0x8004
    mov di, 0x5
    mov cx, 0
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repne fs cmpsw
    setz al
    sub edx, eax
    rol edx, 15
    xor edx, ecx
    rol edx, 15
    add edx, esi
    rol edx, 11
    add edx, edi
    rol edx, 6
    cld
    mov ax, 0xFF02
    out 0x92, ax
    mov [es:ebp+0xFFFFFFFF], eax
    push dword [0xC]
    pop ecx
    xor edx, ecx
    rol edx, 5
    mov di, 0x1
    mov cx, 9
    rep stosd
    call sum
    mov eax, 0xCA000091
    out 0xE4, eax
    mov eax, 0xB8961DC4
    call ini
    mov ebx, 0x72
    mov esi, 0x77
    mov edi, 0x20
    mov ebp, 0x5F
    mov edx, 0x406988AD
    mov ecx, 0xC1EDB971
    mov eax, 0x7D9BAB15
    mov ax, 0xFF00
    out 0x92, ax
    mov [es:bp+di+0xFF95], cx
    mov ax, 0
    mov ss, ax
    mov sp, 0x40
    push word [ds:bp+0xFFB2]
    push eax
    pushaw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    nop
    nop
    push word [es:si+0xFF8E]
    pop word [es:0x9]
    add byte [0x29], 0x7A
    call sum
    mov eax, 0xCA000092
    out 0xE4, eax
    mov eax, 0x762025F9
    call ini
    mov ebx, 0x2FB
    mov esi, 0x6C
    mov edi, 0x3E
    mov ebp, 0x42
    mov edx, 0xBB6522B3
    mov ecx, 0xC2FC94E0
    mov eax, 0x362AE4C6
    mov al, 0
    out 0x92, al
    add ecx, [es:0x15]
    xor edx, ecx
    rol edx, 13
    nop
    nop
    call sum
    mov eax, 0xCA000093
    out 0xE4, eax
    mov eax, 0xA8570C58
    call ini
    mov ebx, 0x16C
    mov esi, 0x309
    mov edi, 0x2D
    mov ebp, 0x47
    mov edx, 0x53B26A15
    mov ecx, 0x1A3149EE
    mov eax, 0xC72D863D
    mov al, 249
    out 0x92, al
    mov al, 249
    out 0x92, al
    sub al, [es:bp+di+0xFF93]
    add edx, eax
    rol edx, 5
    mov al, 2
    out 0x92, al
    mov dword [fs:bx+si+0x7B9B], 0x11078
    mov al, 0
    out 0x92, al
    mov ecx, 0xA5
    bt [ds:bp+si+0xFCD2], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 7
    mov al, 2
    out 0x92, al
    push es
    les ax, [es:bp+di+0xFFBE]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 11
    xor edx, eax
    rol edx, 12
    call sum
    mov eax, 0xCA000094
    out 0xE4, eax
    mov eax, 0x208E8189
    call ini
    mov ebx, 0x19A
    mov esi, 0x6B
    mov edi, 0x3A0
    mov ebp, 0x2BE
    mov edx, 0xAC3AA165
    mov ecx, 0x39864D63
    mov eax, 0xFA42FD6D
    mov al, 249
    out 0x92, al
    nop
    nop
    mov si, 0x12
    mov di, 0x20
    movsw
    sub ecx, [es:0x16]
    sub edx, ecx
    rol edx, 9
    mov word [bx+di+0xFE5B], 0xE5F5
    mov si, 0x801B
    mov di, 0xB
    mov cx, 32
    rep fs movsb
    sub edx, esi
    rol edx, 12
    add edx, edi
    rol edx, 14
    call sum
    mov eax, 0xCA000095
    out 0xE4, eax
    mov eax, 0xC8EBB8E7
    call ini
    mov ebx, 0xE
    mov esi, 0xAB
    mov edi, 0xF
    mov ebp, 0x51
    mov edx, 0x7494A5ED
    mov ecx, 0xD3CE28B2
    mov eax, 0x57B14D58
    mov al, 249
    out 0x92, al
    mov word [es:di+0x20], 0xBDB5
    mov al, 2
    out 0x92, al
    fld qword [es:bp+si+0xFF0B]
    mov al, 0
    out 0x92, al
    fstp tword [ds:bp+si+0xFF0D]
    mov ecx, 0x71
    btc [es:0x1], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 4
    mov al, 0
    out 0x92, al
    mov si, 0x32
    mov di, 0xC
    movsb
    xor edx, esi
    rol edx, 3
    sub edx, edi
    rol edx, 1
    mov ax, 0xFF02
    out 0x92, ax
    mov si, 0x800B
    mov di, 0x2B
    mov cx, 8
    rep fs movsd
    call sum
    mov eax, 0xCA000096
    out 0xE4, eax
    mov eax, 0xE29F1B75
    call ini
    mov ebx, 0x4B
    mov esi, 0x47
    mov edi, 0xA9
    mov ebp, 0x4
    mov edx, 0x8D084DB4
    mov ecx, 0x3349BAA2
    mov eax, 0xF59A6AF
    mov al, 0
    out 0x92, al
    mov di, 0xC
    mov cx, 0
    rep stosd
    lock sub byte [es:bp+si+0xFFCD], ah
    mov al, 2
    out 0x92, al
    mov [es:di+0x11], ah
    call sum
    mov eax, 0xCA000097
    out 0xE4, eax
    mov eax, 0xC9B01BAF
    call ini
    mov ebx, 0x7
    mov esi, 0x36E
    mov edi, 0x2B
    mov ebp, 0x3D1
    mov edx, 0xE947D61A
    mov ecx, 0xD2E282B
    mov eax, 0xB0AF1870
    mov al, 0
    out 0x92, al
    mov si, 0x25
    mov di, 0x17
    mov cx, 3
    rep es movsd
    mov al, 2
    out 0x92, al
    mov [0x19], cl
    mov eax, [fs:bp+si+0x7C07]
    xor edx, eax
    rol edx, 7
    nop
    mov ax, 0
    mov ss, ax
    mov sp, 0x3B
    push word 0x3251
    pop word [es:bx+si+0xFFD5]
    push ax
    push eax
    pop ecx
    add edx, ecx
    rol edx, 2
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    fild qword [bx+0xFFFE]
    fbstp tword [es:bp+0xFC4C]
    mov al, 249
    out 0x92, al
    fild qword [es:ebx+0x0]
    fistp qword [es:si+0xFFEA]
    call sum
    mov eax, 0xCA000098
    out 0xE4, eax
    mov eax, 0xEA553725
    call ini
    mov ebx, 0x3
    mov esi, 0x389
    mov edi, 0x1C
    mov ebp, 0x118
    mov edx, 0x7EBA7CA5
    mov ecx, 0x337CEA88
    mov eax, 0x6A0F9E0
    mov al, 0
    out 0x92, al
    xchg [es:0x18], eax
    add edx, eax
    rol edx, 12
    mov ax, 0xFF00
    out 0x92, ax
    mov si, 0xE
    mov di, 0x40
    mov cx, 8
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repe cmpsw
    setz al
    sub edx, eax
    rol edx, 3
    sub edx, ecx
    rol edx, 11
    add edx, esi
    rol edx, 10
    xor edx, edi
    rol edx, 14
    mov [es:bx+0x8], ax
    mov ecx, 0xFFFFFFC4
    btc [fs:0x7FFA], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 7
    mov al, 0
    out 0x92, al
    mov ax, [0x1C]
    add edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA000099
    out 0xE4, eax
    mov eax, 0x5AA50CE5
    call ini
    mov ebx, 0x4D
    mov esi, 0x192
    mov edi, 0xD
    mov ebp, 0x3B
    mov edx, 0xBE83CFF1
    mov ecx, 0x552C91F1
    mov eax, 0x209EF7E8
    mov al, 0
    out 0x92, al
    or eax, [es:bp+di+0xFFD8]
    add edx, eax
    rol edx, 12
    sub dword [fs:0x8005], 0x10
    mov al, 2
    out 0x92, al
    mov [es:ebx+ebp*1+0xFFFFFF96], al
    push dword [gs:0xFFF6]
    pop dword [es:bx+0xFFB3]
    call sum
    mov eax, 0xCA00009A
    out 0xE4, eax
    mov eax, 0x0131036E
    call ini
    mov ebx, 0x69
    mov esi, 0x10B
    mov edi, 0x73
    mov ebp, 0x4
    mov edx, 0xDE070FFB
    mov ecx, 0x8F287F9A
    mov eax, 0x7782B556
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x23
    cmp eax, ecx
    pushfd
    pop eax
    push word [es:ebp+0x1A]
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    std
    mov di, 0x12
    mov cx, 2
    mov eax, [es:bp+0xB]
    rep stosd
    xor edx, esi
    rol edx, 2
    sub edx, edi
    rol edx, 7
    cld
    xor word [fs:bx+si+0x7E92], ax
    mov al, 249
    out 0x92, al
    xadd [es:bx+0xFFA1], cx
    xor edx, ecx
    rol edx, 9
    mov di, 0x1A
    mov cx, 3
    mov eax, [es:bx+di+0xFF96]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repe scasd
    setz al
    sub edx, eax
    rol edx, 10
    sub edx, ecx
    rol edx, 12
    sub edx, edi
    rol edx, 13
    call sum
    mov eax, 0xCA00009B
    out 0xE4, eax
    mov eax, 0x0FD4E9F0
    call ini
    mov ebx, 0x2E
    mov esi, 0x69
    mov edi, 0xD
    mov ebp, 0x44
    mov edx, 0xD1B85AB0
    mov ecx, 0xDDDC1644
    mov eax, 0xD9A5E43E
    sub word [es:bx+si+0xFF78], 0x3C
    mov al, 0
    out 0x92, al
    push dword [es:bx+si+0xFF98]
    pop dword [es:0x1B]
    mov ax, 0xFF02
    out 0x92, ax
    mov eax, [gs:bp+di+0xFFA3]
    sub edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA00009C
    out 0xE4, eax
    mov eax, 0x2578DA98
    call ini
    mov ebx, 0xCF
    mov esi, 0x66
    mov edi, 0x3D0
    mov ebp, 0x5
    mov edx, 0x4C40D97C
    mov ecx, 0x7120ACBA
    mov eax, 0x807C4EA0
    xor dword [es:esi+edi*1+0xFFFFFBDF], ecx
    mov al, 0
    out 0x92, al
    xchg [es:bx+si+0xFECE], ch
    add edx, ecx
    rol edx, 13
    push es
    les eax, [es:ebx+ebx*2+0xFFFFFDA0]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 13
    add edx, eax
    rol edx, 15
    call sum
    mov eax, 0xCA00009D
    out 0xE4, eax
    mov eax, 0xDD696090
    call ini
    mov ebx, 0x21
    mov esi, 0x1CA
    mov edi, 0x66
    mov ebp, 0xD
    mov edx, 0x39CB366E
    mov ecx, 0x77FF7F87
    mov eax, 0x408483E4
    cmp byte [bx+di+0xFFAA], 0x6
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 3
    push es
    les ax, [ds:ebx+edi*4+0xFFFFFE6E]
    mov cx, es
    pop es
    movzx ecx, cx
    sub edx, ecx
    rol edx, 7
    xor edx, eax
    rol edx, 10
    mov ecx, [es:di+0xFFA6]
    mov al, 2
    out 0x92, al
    push dword [fs:bx+di+0x7F73]
    pop dword [es:0x1F]
    mov cx, [0x2A]
    sub edx, ecx
    rol edx, 13
    call sum
    mov eax, 0xCA00009E
    out 0xE4, eax
    mov eax, 0xA9CD1821
    call ini
    mov ebx, 0x74
    mov esi, 0x14C
    mov edi, 0x7
    mov ebp, 0x34
    mov edx, 0xDBFA75F7
    mov ecx, 0x1828AB27
    mov eax, 0x6BE8E0AA
    mov si, 0x8003
    mov di, 0x17
    mov cx, 0
    repe fs cmpsd
    setz al
    xor edx, eax
    rol edx, 15
    sub edx, ecx
    rol edx, 13
    xor edx, esi
    rol edx, 3
    add edx, edi
    rol edx, 8
    mov eax, [es:ebp+0xFFFFFFCD]
    add edx, eax
    rol edx, 1
    mov [bx+0xFF8D], cx
    mov al, 0
    out 0x92, al
    lock or word [es:0x5], cx
    xor eax, [es:ebx+0xFFFFFFAA]
    add edx, eax
    rol edx, 6
    mov al, 2
    out 0x92, al
    inc dword [es:bx+0xFFC3]
    call sum
    mov eax, 0xCA00009F
    out 0xE4, eax
    mov eax, 0xD3FC6D0C
    call ini
    mov ebx, 0x27E
    mov esi, 0x3E
    mov edi, 0x79
    mov ebp, 0x56
    mov edx, 0xAF5383BF
    mov ecx, 0x1F03E144
    mov eax, 0xC2539FB
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 2
    out 0x92, al
    push gs
    lgs eax, [fs:bx+0x7D87]
    mov cx, gs
    pop gs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 4
    xor edx, eax
    rol edx, 12
    mov al, 0
    out 0x92, al
    mov [es:bp+di+0xFF3B], ecx
    mov al, 0
    out 0x92, al
    add eax, [es:esi+0xFFFFFFD8]
    sub edx, eax
    rol edx, 1
    mov [es:esi+ebx*8+0xFFFFEBE3], eax
    mov al, 2
    out 0x92, al
    mov [es:si+0xFFCC], ecx
    mov ecx, 0x65
    btr [es:ebx+edi*8+0xFFFFF9D5], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 4
    add dword [es:ebp+0xFFFFFFEB], eax
    mov ecx, [es:bp+si+0xFF87]
    call sum
    mov eax, 0xCA0000A0
    out 0xE4, eax
    mov eax, 0xD2E226FB
    call ini
    mov ebx, 0x45
    mov esi, 0x3E5
    mov edi, 0x45
    mov ebp, 0x1B
    mov edx, 0xB6F3DEE2
    mov ecx, 0x36FEF387
    mov eax, 0xBB0950DF
    mov al, 0
    out 0x92, al
    mov [0x3B], ax
    push dword [es:bp+0xFFF0]
    pop dword [bx+0xFFC6]
    push ds
    lds eax, [es:ebp+0x24]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 11
    sub edx, eax
    rol edx, 15
    test [di+0xFFBB], ecx
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 1
    cmp al, [gs:esi+0xFC11]
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 1
    fild dword [ds:bp+di+0xFFBC]
    fistp qword [es:bp+si+0xFC47]
    std
    mov si, 0x7FFB
    fs lodsb
    add edx, eax
    rol edx, 11
    cld
    mov al, 0
    out 0x92, al
    or eax, [es:di+0xFFE3]
    add edx, eax
    rol edx, 2
    call sum
    mov eax, 0xCA0000A1
    out 0xE4, eax
    mov eax, 0xD6F8E75D
    call ini
    mov ebx, 0x57
    mov esi, 0x5F
    mov edi, 0x2DE
    mov ebp, 0x77
    mov edx, 0xD5A0CD84
    mov ecx, 0xE498B078
    mov eax, 0xD75A3CEA
    mov al, 0
    out 0x92, al
    mov di, 0x2E
    mov cx, 32
    mov eax, [es:bx+0xFFC6]
    repne scasb
    setz al
    add edx, eax
    rol edx, 2
    sub edx, ecx
    rol edx, 6
    xor edx, edi
    rol edx, 14
    mov [es:si+0xFFB8], eax
    mov ecx, 0x8A
    btr [es:si+0xFFA3], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 8
    add dword [fs:bx+si+0x7F78], 0x0
    mov al, 254
    out 0x92, al
    mov [ds:bp+0xFFA6], eax
    mov [gs:0xFFF5], cl
    mov ax, 0xFF00
    out 0x92, ax
    mov eax, [fs:ebp+ebp*8+0x7BDC]
    xor edx, eax
    rol edx, 10
    call sum
    mov eax, 0xCA0000A2
    out 0xE4, eax
    mov eax, 0x80115FC2
    call ini
    mov ebx, 0x0
    mov esi, 0x2
    mov edi, 0x32
    mov ebp, 0x65
    mov edx, 0xE6744518
    mov ecx, 0x54CFBC81
    mov eax, 0xD3DE1020
    mov al, 0
    out 0x92, al
    mov ecx, [es:esi+ebx*1+0x5]
    sub edx, ecx
    rol edx, 14
    mov al, 2
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8015
    enter 4, 0
    mov eax, [bp+0]
    leave
    pushaw
    cmp eax, ecx
    pushfd
    mov al, 0
    out 0x92, al
    pop ecx
    cmp eax, ecx
    pushfd
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov cx, [bx+si+0xA]
    add edx, ecx
    rol edx, 14
    call sum
    mov eax, 0xCA0000A3
    out 0xE4, eax
    mov eax, 0x6961D948
    call ini
    mov ebx, 0x42
    mov esi, 0x78
    mov edi, 0x200
    mov ebp, 0xFE
    mov edx, 0x87B1643E
    mov ecx, 0x4B59EDF0
    mov eax, 0xED709F6C
    mov al, 0
    out 0x92, al
    mov cl, [gs:bx+di+0xFDB7]
    sub edx, ecx
    rol edx, 11
    mov al, 2
    out 0x92, al
    xchg [es:esi+0xFFFFFF8C], ch
    add edx, ecx
    rol edx, 6
    mov al, 0
    out 0x92, al
    cmp ecx, [fs:esi+0x7F96]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 10
    fild qword [es:bx+si+0xFF5B]
    mov ax, 0xFF02
    out 0x92, ax
    fstp qword [es:ebp+0xFFFFFF1C]
    mov [ds:bp+di+0xFD07], eax
    add ecx, [fs:0x800D]
    xor edx, ecx
    rol edx, 8
    call sum
    mov eax, 0xCA0000A4
    out 0xE4, eax
    mov eax, 0x3639A425
    call ini
    mov ebx, 0x3B
    mov esi, 0x67
    mov edi, 0x5E
    mov ebp, 0x13
    mov edx, 0x3262EDF7
    mov ecx, 0x3B1A9FD1
    mov eax, 0xF82D36F6
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ax, [ds:edi+0xFFFFFFC3]
    add edx, eax
    rol edx, 9
    mov al, 0
    out 0x92, al
    push gs
    lgs ax, [gs:bp+di+0xFF88]
    mov cx, gs
    pop gs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 3
    sub edx, eax
    rol edx, 3
    xadd [es:0x2], ch
    sub edx, ecx
    rol edx, 1
    movzx eax, word [es:0x24]
    xor edx, eax
    rol edx, 8
    mov byte [es:bp+si+0xFFB9], 0xAE
    mov al, 2
    out 0x92, al
    jmp short $+2
    mov al, 2
    out 0x92, al
    lock xor word [es:bp+di+0xFFAB], ax
    call sum
    mov eax, 0xCA0000A5
    out 0xE4, eax
    mov eax, 0xB32F1D7A
    call ini
    mov ebx, 0x368
    mov esi, 0x26
    mov edi, 0x386
    mov ebp, 0x18
    mov edx, 0xBF3A4D5C
    mov ecx, 0xB718D757
    mov eax, 0xF0ECC8E3
    mov al, 0
    out 0x92, al
    mov al, 254
    out 0x92, al
    std
    mov si, 0x8039
    mov di, 0x1E
    mov cx, 8
    rep fs movsw
    cld
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x800F
    enter 4, 0
    mov eax, [bp+0]
    leave
    call Lc22
    jmp short Lc22_
Lc22:
    mov eax, ecx
    ret
Lc22_:
    push word 0xDFFF
    push ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    fild dword [es:0xE]
    fiadd dword [gs:0xFFFC]
    fstp qword [es:di+0xFFF2]
    call sum
    mov eax, 0xCA0000A6
    out 0xE4, eax
    mov eax, 0x6C29C783
    call ini
    mov ebx, 0x7
    mov esi, 0x30
    mov edi, 0x60
    mov ebp, 0x43
    mov edx, 0x29ADC528
    mov ecx, 0xB2B59C9D
    mov eax, 0x8610195A
    mov al, 2
    out 0x92, al
    mov [bx+di+0xFFBC], cx
    mov ax, 0xFF00
    out 0x92, ax
    movsx ecx, byte [fs:bx+0x8004]
    sub edx, ecx
    rol edx, 5
    mov [fs:ebx+edi*8+0x7D0B], cx
    lock cmpxchg [fs:si+0x7FCE], ecx
    sub edx, eax
    rol edx, 12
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
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov si, 0xFFC7
    mov di, 0x18
    mov cx, 9
    rep gs movsd
    call sum
    mov eax, 0xCA0000A7
    out 0xE4, eax
    mov eax, 0x07584C18
    call ini
    mov ebx, 0x4D
    mov esi, 0x42
    mov edi, 0x30
    mov ebp, 0xF
    mov edx, 0xFC6F88B7
    mov ecx, 0xABAF4B05
    mov eax, 0xB1AF316C
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    and ax, [es:0xF]
    sub edx, eax
    rol edx, 7
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8003
    enter 4, 0
    mov eax, [bp+0]
    leave
    push dword [es:si+0x4]
    enter 4, 0
    mov eax, [bp+0]
    leave
    cmp eax, ecx
    pushfw
    pop ax
    pop ecx
    xor edx, ecx
    rol edx, 2
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    inc dword [es:bx+di+0xFFB0]
    mov ecx, 0x1A
    bt [fs:si+0x7FC4], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 10
    mov si, 0x7FEC
    mov di, 0x21
    mov cx, 8
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep fs movsd
    call sum
    mov eax, 0xCA0000A8
    out 0xE4, eax
    mov eax, 0x52B659F6
    call ini
    mov ebx, 0x99
    mov esi, 0x15
    mov edi, 0x7F
    mov ebp, 0x16E
    mov edx, 0xFCCE7D92
    mov ecx, 0x8D617ADA
    mov eax, 0x7132B543
    mov ax, 0xFF00
    out 0x92, ax
    xadd [es:ebx+0xFFFFFF76], ax
    add edx, eax
    rol edx, 2
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2E
    push cx
    pop word [es:0x20]
    push cx
    pop word [es:di+0xFF91]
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
    imul eax, [ds:bp+0xFE96]
    sub edx, eax
    rol edx, 1
    mov al, 0
    out 0x92, al
    mov ax, [es:si+0xFFFC]
    sub edx, eax
    rol edx, 13
    lock and dword [es:0x15], ecx
    call sum
    mov eax, 0xCA0000A9
    out 0xE4, eax
    mov eax, 0x0F1A2B1C
    call ini
    mov ebx, 0x6F
    mov esi, 0x6A
    mov edi, 0x4F
    mov ebp, 0x5B
    mov edx, 0x7C0F8AFF
    mov ecx, 0x3121ACA9
    mov eax, 0x8CB7FF14
    mov al, 0
    out 0x92, al
    mov al, 254
    out 0x92, al
    fild word [es:bp+0xFFC3]
    fstp dword [es:0x1A]
    mov al, 249
    out 0x92, al
    fild dword [es:si+0xFFA9]
    mov ax, 0xFF02
    out 0x92, ax
    fbstp tword [fs:bp+si+0x7F35]
    mov [es:di+0xFFB3], cx
    mov [es:0x1], ch
    shr byte [es:0x15], 1
    mov [fs:ebp+0x7FA3], ecx
    call sum
    mov eax, 0xCA0000AA
    out 0xE4, eax
    mov eax, 0x248DACD5
    call ini
    mov ebx, 0x10
    mov esi, 0x19A
    mov edi, 0x39B
    mov ebp, 0x69
    mov edx, 0x49C1AA13
    mov ecx, 0x4F6D9367
    mov eax, 0x29B64A1
    mov al, 0
    out 0x92, al
    or cl, [es:bx+di+0xFC62]
    add edx, ecx
    rol edx, 4
    std
    mov si, 0x8002
    mov di, 0x20
    fs cmpsw
    setz al
    sub edx, eax
    rol edx, 15
    cld
    push gs
    lgs ax, [es:bx+0x2F]
    mov cx, gs
    pop gs
    movzx ecx, cx
    add edx, ecx
    rol edx, 14
    xor edx, eax
    rol edx, 5
    push word [es:bx+di+0xFFEF]
    pop word [ds:bp+0xFFD5]
    imul eax, [es:edi+edi*1+0xFFFFFFC8]
    add edx, eax
    rol edx, 11
    mov [es:bp+0xFFA7], ax
    mov ax, [gs:bp+0xFF8F]
    add edx, eax
    rol edx, 5
    call sum
    mov eax, 0xCA0000AB
    out 0xE4, eax
    mov eax, 0x076078D2
    call ini
    mov ebx, 0x5A
    mov esi, 0x27
    mov edi, 0x26
    mov ebp, 0x10
    mov edx, 0xD0B1EDAD
    mov ecx, 0xFA59908
    mov eax, 0xB1D2AADD
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8024
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 2
    out 0x92, al
    call Lc23
    jmp short Lc23_
Lc23:
    ret
Lc23_:
    cmp eax, ecx
    pushfd
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    jmp short $+2
    shrd [ds:ebx+0xFFFFFFBF], ecx, 5
    mov al, 0
    out 0x92, al
    lock btr dword [es:bx+0xFFB9], 16
    sbb eax, eax
    xor edx, eax
    rol edx, 6
    fild qword [es:0x11]
    mov al, 2
    out 0x92, al
    fstp tword [es:bx+0xFFAA]
    call sum
    mov eax, 0xCA0000AC
    out 0xE4, eax
    mov eax, 0x7F1DA6BC
    call ini
    mov ebx, 0x5F
    mov esi, 0x7B
    mov edi, 0x11D
    mov ebp, 0x7F
    mov edx, 0xF1D73003
    mov ecx, 0xA16BE04C
    mov eax, 0x3D2DC944
    fild qword [fs:bp+0x7F85]
    fstp tword [es:bp+0xFFA4]
    or eax, eax
    setnz byte [es:si+0xFFA5]
    mov al, 0
    out 0x92, al
    mov si, 0x8004
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    fs lodsw
    add edx, eax
    rol edx, 1
    mov [es:0x6], ecx
    call sum
    mov eax, 0xCA0000AD
    out 0xE4, eax
    mov eax, 0x332D4309
    call ini
    mov ebx, 0x47
    mov esi, 0x94
    mov edi, 0x102
    mov ebp, 0x6D
    mov edx, 0xA5DFC25D
    mov ecx, 0xC5E19AE
    mov eax, 0xE1FFA7E0
    mov al, 0
    out 0x92, al
    push ds
    lds ax, [es:0x1D]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 12
    add edx, eax
    rol edx, 4
    not word [gs:bp+si+0xFEF3]
    cmpxchg [es:si+0xFF6F], ecx
    add edx, eax
    rol edx, 7
    mov al, 0
    out 0x92, al
    nop
    nop
    mov cx, [es:di+0xFF0D]
    xor edx, ecx
    rol edx, 7
    mov ecx, 0x4C
    bts [0x26], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 8
    call sum
    mov eax, 0xCA0000AE
    out 0xE4, eax
    mov eax, 0x0BE184A8
    call ini
    mov ebx, 0xA5
    mov esi, 0x16
    mov edi, 0x233
    mov ebp, 0x28
    mov edx, 0x6D029C94
    mov ecx, 0xCB53C33A
    mov eax, 0xBD696E7
    mov al, 0
    out 0x92, al
    mov [es:0x3], ecx
    mov al, 2
    out 0x92, al
    sub byte [es:bp+si+0xFFC3], cl
    mov dword [es:di+0xFDE8], 0xA0892376
    mov al, 0
    out 0x92, al
    xor eax, [es:0x1A]
    add edx, eax
    rol edx, 7
    shr dword [es:ebx+0xFFFFFF71], 6
    call sum
    mov eax, 0xCA0000AF
    out 0xE4, eax
    mov eax, 0x345E1DE6
    call ini
    mov ebx, 0x3D6
    mov esi, 0x5A
    mov edi, 0x8E
    mov ebp, 0x3
    mov edx, 0xC481B60D
    mov ecx, 0xBE15E6E5
    mov eax, 0x13F220B1
    mov ax, 0xFF00
    out 0x92, ax
    lock and dword [bx+si+0xFBF7], eax
    mov eax, [es:bp+0x9]
    add edx, eax
    rol edx, 15
    push dword [es:edi+esi*1+0xFFFFFF3C]
    pop ecx
    add edx, ecx
    rol edx, 9
    call sum
    mov eax, 0xCA0000B0
    out 0xE4, eax
    mov eax, 0xC8C724F9
    call ini
    mov ebx, 0x36D
    mov esi, 0x38
    mov edi, 0x5D
    mov ebp, 0x1B8
    mov edx, 0x9A2E372F
    mov ecx, 0x5559E40D
    mov eax, 0xADB8BEA7
    mov al, 0
    out 0x92, al
    cmp byte [es:bp+0xFE4C], 0x22
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 4
    mov di, 0x3
    mov cx, 3
    rep stosd
    mov al, 2
    out 0x92, al
    mov ecx, 0xFFFFFFD4
    btc [es:bx+0xFCC9], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 15
    mov ecx, 0xFFFFFFA1
    bts [es:bx+si+0xFC7B], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 5
    test [0x4], ch
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 4
    nop
    nop
    nop
    xchg [es:bp+0xFE5E], ecx
    xor edx, ecx
    rol edx, 8
    mov al, 0
    out 0x92, al
    lock and byte [gs:bx+0xFC90], 0x7E
    call sum
    mov eax, 0xCA0000B1
    out 0xE4, eax
    mov eax, 0xE137B9F4
    call ini
    mov ebx, 0x6E
    mov esi, 0x5
    mov edi, 0x18E
    mov ebp, 0x3F
    mov edx, 0x9052BB4B
    mov ecx, 0x18DC74EA
    mov eax, 0xD94A99E0
    mov ax, 0xFF00
    out 0x92, ax
    mov [gs:bp+0xFFB2], cx
    mov si, 0x3F
    mov di, 0xD
    mov cx, 4
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsd
    mov [es:ebp+0xFFFFFFD6], cx
    mov al, 0
    out 0x92, al
    lock not word [fs:bx+0x7F98]
    mov al, 2
    out 0x92, al
    mov si, 0x13
    mov di, 0x9
    mov cx, 24
    rep movsb
    call sum
    mov eax, 0xCA0000B2
    out 0xE4, eax
    mov eax, 0x8E8E21AB
    call ini
    mov ebx, 0x34
    mov esi, 0x1BF
    mov edi, 0x8D
    mov ebp, 0x299
    mov edx, 0x3DC7C597
    mov ecx, 0x80F61508
    mov eax, 0xCD695DB5
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x800B
    call Lc24
    jmp short Lc24_
Lc24:
    ret
Lc24_:
    call Lc25
    jmp short Lc25_
Lc25:
    mov eax, ecx
    ret
Lc25_:
    mov ax, 0xFF02
    out 0x92, ax
    enter 4, 0
    mov eax, [bp+0]
    leave
    cmp eax, ecx
    pushfw
    enter 4, 0
    mov eax, [bp+0]
    leave
    pop cx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, [es:bx+0xFFD0]
    xor edx, eax
    rol edx, 7
    mov ax, 0xFF00
    out 0x92, ax
    push word [es:si+0xFE48]
    pop word [es:si+0xFE56]
    call sum
    mov eax, 0xCA0000B3
    out 0xE4, eax
    mov eax, 0x1FD97B2C
    call ini
    mov ebx, 0x41
    mov esi, 0x25B
    mov edi, 0x32
    mov ebp, 0x30
    mov edx, 0xFFA5206F
    mov ecx, 0x8BD87354
    mov eax, 0x8AA6CCA2
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8001
    enter 4, 0
    mov eax, [bp+0]
    leave
    call Lc26
    jmp short Lc26_
Lc26:
    nop
    ret
Lc26_:
    call Lc27
    jmp short Lc27_
Lc27:
    ret
Lc27_:
    mov al, 0
    out 0x92, al
    push dword 0x6159F118
    pop dword [es:si+0xFDC3]
    push dword 0x91E2E130
    push dword 0x1FFEC842
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    sub byte [fs:bp+di+0x7FAC], 0x14
    mov al, 2
    out 0x92, al
    mov ecx, [es:bx+si+0xFD71]
    add edx, ecx
    rol edx, 4
    mov al, 0
    out 0x92, al
    add ecx, [ds:esi+0xFFFFFDDD]
    sub edx, ecx
    rol edx, 6
    or eax, [0x25]
    add edx, eax
    rol edx, 6
    call sum
    mov eax, 0xCA0000B4
    out 0xE4, eax
    mov eax, 0xF275D534
    call ini
    mov ebx, 0x35
    mov esi, 0x77
    mov edi, 0x68
    mov ebp, 0x7B
    mov edx, 0x7685AF91
    mov ecx, 0xC4EFDBF4
    mov eax, 0xD177D8DD
    btc dword [es:0xC], 11
    sbb eax, eax
    sub edx, eax
    rol edx, 7
    mov cx, [es:bp+si+0xFF1B]
    xor edx, ecx
    rol edx, 12
    mov al, 0
    out 0x92, al
    nop
    nop
    mov al, 2
    out 0x92, al
    or eax, [es:bx+di+0xFF65]
    sub edx, eax
    rol edx, 1
    call sum
    mov eax, 0xCA0000B5
    out 0xE4, eax
    mov eax, 0x1C22B189
    call ini
    mov ebx, 0x8
    mov esi, 0x1BE
    mov edi, 0x7C
    mov ebp, 0x15
    mov edx, 0x873DE36E
    mov ecx, 0x605930DF
    mov eax, 0x9DAAEEBE
    mov al, 0
    out 0x92, al
    mov [gs:si+0xFE33], eax
    mov [di+0xFFC0], cx
    sub ecx, [gs:bp+di+0xFF5F]
    xor edx, ecx
    rol edx, 15
    mov [gs:ebx+ebx*4+0xFFCC], cx
    mov si, 0x1B
    es lodsw
    sub edx, eax
    rol edx, 12
    sub edx, esi
    rol edx, 2
    add edx, edi
    rol edx, 15
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x32
    push eax
    push dword 0xDD43DD5B
    push eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    mov cx, [es:bx+di+0xFF81]
    mov al, 0
    out 0x92, al
    mov ax, [gs:bx+0xFFF0]
    sub edx, eax
    rol edx, 11
    call sum
    mov eax, 0xCA0000B6
    out 0xE4, eax
    mov eax, 0x432DEBA5
    call ini
    mov ebx, 0x43
    mov esi, 0x311
    mov edi, 0x56
    mov ebp, 0x2B
    mov edx, 0xDB4B2FD9
    mov ecx, 0xF6D6ADFC
    mov eax, 0x281FF76
    mov ecx, 0x60
    bts [es:di+0xFFC2], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 7
    mov ah, [es:bp+di+0xFF8C]
    xor edx, eax
    rol edx, 7
    push word [fs:bp+di+0x7F7D]
    pop cx
    xor edx, ecx
    rol edx, 2
    call sum
    mov eax, 0xCA0000B7
    out 0xE4, eax
    mov eax, 0x06C85272
    call ini
    mov ebx, 0x1
    mov esi, 0x15
    mov edi, 0x57
    mov ebp, 0x71
    mov edx, 0xBE9704F7
    mov ecx, 0x9615BC62
    mov eax, 0xEE18DEA9
    mov eax, [ds:bp+0xFFC6]
    add edx, eax
    rol edx, 7
    mov al, 0
    out 0x92, al
    mov eax, [fs:bx+di+0x7FAC]
    sub edx, eax
    rol edx, 1
    add eax, [fs:bp+0x7F99]
    sub edx, eax
    rol edx, 14
    shl word [es:ebx+0xF], 1
    mov al, 2
    out 0x92, al
    xor ch, [es:0x1D]
    sub edx, ecx
    rol edx, 12
    push dword [es:di+0xFFF2]
    pop ecx
    add edx, ecx
    rol edx, 15
    mov al, 2
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    call Lc28
    jmp short Lc28_
Lc28:
    ret
Lc28_:
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    fild dword [gs:bx+0xFFF0]
    fiadd dword [es:bp+si+0xFF89]
    mov al, 0
    out 0x92, al
    fistp qword [es:bp+di+0xFF4F]
    call sum
    mov eax, 0xCA0000B8
    out 0xE4, eax
    mov eax, 0xE15967BC
    call ini
    mov ebx, 0x52
    mov esi, 0xAC
    mov edi, 0x5A
    mov ebp, 0x16
    mov edx, 0x41B48027
    mov ecx, 0xCD36097D
    mov eax, 0x3FE2926C
    mov al, 0
    out 0x92, al
    cmpxchg [fs:bx+0x7FAA], cx
    add edx, eax
    rol edx, 5
    mov al, 2
    out 0x92, al
    mov [fs:ebx+0x7F9E], ah
    mov ax, 0xFF00
    out 0x92, ax
    lock and word [fs:bp+di+0x7F83], cx
    mov cx, [es:0x13]
    add edx, ecx
    rol edx, 1
    mov ecx, [ds:ebp+0xA]
    add edx, ecx
    rol edx, 10
    std
    mov si, 0x8032
    mov di, 0x1D
    mov cx, 29
    rep fs movsb
    cld
    mov al, 2
    out 0x92, al
    or eax, [bx+si+0x7FC9]
    add edx, eax
    rol edx, 12
    lock xor dword [es:0xF], ecx
    call sum
    mov eax, 0xCA0000B9
    out 0xE4, eax
    mov eax, 0x89D3B61C
    call ini
    mov ebx, 0x3A
    mov esi, 0x1F
    mov edi, 0x371
    mov ebp, 0x34
    mov edx, 0xB562397A
    mov ecx, 0xF46F0C5
    mov eax, 0x16E81F02
    mov al, 249
    out 0x92, al
    mov al, 0
    out 0x92, al
    shr dword [es:di+0xFCAB], 1
    push word [es:0x4]
    pop word [es:si+0xFFF3]
    mov al, 2
    out 0x92, al
    mov [gs:ebp+ebp*8+0xFE25], ch
    sub ecx, [es:si+0x2]
    sub edx, ecx
    rol edx, 7
    lock xadd [es:ebx+ebx*1+0xFFFFFFA1], eax
    add edx, eax
    rol edx, 4
    mov di, 0x11
    mov cx, 6
    mov eax, [0x10]
    rep stosd
    jmp short $+2
    mov [es:esi+ebp*4+0xFFFFFF2A], ax
    call sum
    mov eax, 0xCA0000BA
    out 0xE4, eax
    mov eax, 0x2564589C
    call ini
    mov ebx, 0x37
    mov esi, 0x1F
    mov edi, 0x217
    mov ebp, 0x36
    mov edx, 0x98D15E55
    mov ecx, 0x9A01F196
    mov eax, 0x3BC3B25
    mov al, 0
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    add dword [es:0xD], 0x37
    mov al, 0
    out 0x92, al
    mov eax, [es:ebp+ebp*2+0xFFFFFF73]
    xor edx, eax
    rol edx, 11
    push word [es:bp+di+0xFDF4]
    pop word [fs:bp+di+0x7DAA]
    xchg [es:bp+si+0xFFAB], ecx
    add edx, ecx
    rol edx, 10
    call sum
    mov eax, 0xCA0000BB
    out 0xE4, eax
    mov eax, 0x39A96E70
    call ini
    mov ebx, 0x5B
    mov esi, 0x125
    mov edi, 0x77
    mov ebp, 0x7
    mov edx, 0x9E723F07
    mov ecx, 0x26EBB79E
    mov eax, 0x835464C2
    mov al, 0
    out 0x92, al
    mov ecx, [es:ebp+0xE]
    sub edx, ecx
    rol edx, 15
    mov al, 2
    out 0x92, al
    mov ecx, 0xA
    bts [es:bp+0x31], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 4
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8017
    push dword 0x311392B5
    mov al, 0
    out 0x92, al
    cmp eax, ecx
    pushfd
    cmp eax, ecx
    pushfw
    push dword [es:ebp+esi*1+0xFFFFFEE6]
    pop eax
    xor edx, eax
    rol edx, 12
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push cx
    push word [es:bx+si+0xFE96]
    pop cx
    xor edx, ecx
    rol edx, 10
    enter 4, 0
    mov eax, [bp+0]
    leave
    pop word [fs:bp+si+0x7ECF]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov si, 0x2B
    mov di, 0x19
    mov cx, 15
    rep es movsw
    xor edx, esi
    rol edx, 13
    sub edx, edi
    rol edx, 1
    call sum
    mov eax, 0xCA0000BC
    out 0xE4, eax
    mov eax, 0x730C95CC
    call ini
    mov ebx, 0x51
    mov esi, 0x3B
    mov edi, 0x339
    mov ebp, 0x1A
    mov edx, 0x67F2EA23
    mov ecx, 0x2E628749
    mov eax, 0x16BE3197
    mov al, 0
    out 0x92, al
    sub cx, [es:bx+0xFFCE]
    xor edx, ecx
    rol edx, 14
    mov al, 2
    out 0x92, al
    push es
    les eax, [fs:0x7FF5]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 14
    xor edx, eax
    rol edx, 7
    fild word [ds:bp+si+0xFFCF]
    fstp tword [es:bx+0xFFC8]
    call sum
    mov eax, 0xCA0000BD
    out 0xE4, eax
    mov eax, 0x251770E0
    call ini
    mov ebx, 0x3C
    mov esi, 0x68
    mov edi, 0x2C
    mov ebp, 0x149
    mov edx, 0xE80ECC0
    mov ecx, 0x9BA22EEE
    mov eax, 0x75A823BE
    mov al, 0
    out 0x92, al
    std
    mov si, 0x8007
    mov cx, 9
    rep fs lodsd
    sub edx, eax
    rol edx, 6
    cld
    fild qword [es:0x11]
    fstp dword [fs:di+0x7FE0]
    mov eax, [es:bx+0xFFCB]
    sub edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA0000BE
    out 0xE4, eax
    mov eax, 0xF6C9951A
    call ini
    mov ebx, 0x2
    mov esi, 0x119
    mov edi, 0x70
    mov ebp, 0x4E
    mov edx, 0xCDEA9814
    mov ecx, 0x326AFB38
    mov eax, 0x49CD2281
    mov cx, [es:edi+edi*8+0xFFFFFC24]
    sub edx, ecx
    rol edx, 12
    mov di, 0x9
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    stosd
    jmp short $+2
    call sum
    mov eax, 0xCA0000BF
    out 0xE4, eax
    mov eax, 0xCEA3FBF4
    call ini
    mov ebx, 0x4C
    mov esi, 0x66
    mov edi, 0x5D
    mov ebp, 0x135
    mov edx, 0x71A14BB0
    mov ecx, 0xC779C49
    mov eax, 0x539C969D
    mov al, 0
    out 0x92, al
    fild qword [bx+di+0xFF58]
    mov al, 254
    out 0x92, al
    fistp qword [es:bx+di+0xFF74]
    jmp short $+2
    push word [fs:bx+di+0x7F94]
    pop word [fs:si+0x7FAB]
    fild dword [bx+di+0xFF6D]
    mov al, 0
    out 0x92, al
    fistp qword [es:bp+si+0xFE77]
    call sum
    mov eax, 0xCA0000C0
    out 0xE4, eax
    mov eax, 0xBAC1DD87
    call ini
    mov ebx, 0x58
    mov esi, 0x58
    mov edi, 0x37
    mov ebp, 0x7
    mov edx, 0x6AA9E7C4
    mov ecx, 0x199C7C34
    mov eax, 0x882B2BF1
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    mov ecx, [es:0x20]
    sub edx, ecx
    rol edx, 5
    and dword [fs:di+0x7FEF], 0x57
    mov si, 0x8003
    mov di, 0x1
    mov cx, 15
    rep fs movsb
    mov al, 2
    out 0x92, al
    or ecx, [es:ebx+ebx*1+0xFFFFFF67]
    add edx, ecx
    rol edx, 3
    mov al, 2
    out 0x92, al
    std
    mov si, 0x12
    mov di, 0x1F
    movsd
    cld
    push dword [es:si+0xA]
    pop eax
    sub edx, eax
    rol edx, 2
    mov al, 0
    out 0x92, al
    mov [ds:ebx+ebp*8+0xFFFFFF9A], ah
    mov al, 254
    out 0x92, al
    mov ecx, 0x2E
    btr [fs:bp+di+0x7FE6], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 2
    call sum
    mov eax, 0xCA0000C1
    out 0xE4, eax
    mov eax, 0xD4930406
    call ini
    mov ebx, 0x40
    mov esi, 0x29
    mov edi, 0x22C
    mov ebp, 0x16
    mov edx, 0x2B308DB2
    mov ecx, 0xCD647C59
    mov eax, 0x134A40D1
    fild qword [es:bx+0xFFD4]
    mov al, 0
    out 0x92, al
    fstp qword [es:ebp+0x3]
    mov al, 2
    out 0x92, al
    mov [es:0x1C], cx
    mov al, 0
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
    push eax
    pop ecx
    add edx, ecx
    rol edx, 7
    push ecx
    pop ecx
    sub edx, ecx
    rol edx, 10
    push word [es:0x15]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov eax, [es:esi+ebp*2+0xFFFFFFEA]
    xor edx, eax
    rol edx, 4
    mov [es:di+0xFDE9], eax
    movzx ecx, byte [fs:bx+0x7FB7]
    xor edx, ecx
    rol edx, 10
    mov [es:bx+0xFFDC], cx
    mov al, 2
    out 0x92, al
    dec byte [es:si+0x16]
    call sum
    mov eax, 0xCA0000C2
    out 0xE4, eax
    mov eax, 0xC311C8DA
    call ini
    mov ebx, 0xD
    mov esi, 0x24
    mov edi, 0x31
    mov ebp, 0x18
    mov edx, 0xECA18B5F
    mov ecx, 0x4F8DED72
    mov eax, 0xF1661345
    mov al, 0
    out 0x92, al
    cmp word [es:bp+di+0xFFC3], 0x6A42
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 12
    push word [es:si+0xFFEF]
    pop ax
    xor edx, eax
    rol edx, 13
    push ds
    lds eax, [0x14]
    mov cx, ds
    pop ds
    movzx ecx, cx
    sub edx, ecx
    rol edx, 14
    add edx, eax
    rol edx, 13
    add cl, [es:bx+0xD]
    xor edx, ecx
    rol edx, 12
    mov al, 254
    out 0x92, al
    shr byte [gs:0xFFFA], 1
    call sum
    mov eax, 0xCA0000C3
    out 0xE4, eax
    mov eax, 0x417C600E
    call ini
    mov ebx, 0x66
    mov esi, 0x60
    mov edi, 0x57
    mov ebp, 0x59
    mov edx, 0x912DDBB0
    mov ecx, 0x66A0D732
    mov eax, 0xA7F8D249
    mov al, 0
    out 0x92, al
    mov si, 0x801C
    mov cx, 28
    rep fs lodsb
    add edx, eax
    rol edx, 1
    jmp short $+2
    or eax, eax
    setnz byte [es:bx+si+0x7F77]
    std
    mov si, 0x8032
    mov di, 0x48
    mov cx, 10
    rep fs movsd
    cld
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    pushaw
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    mov al, 2
    out 0x92, al
    call Lc29
    jmp short Lc29_
Lc29:
    ret
Lc29_:
    mov al, 0
    out 0x92, al
    pushad
    mov al, 2
    out 0x92, al
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    push ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:bx+si+0x7FA7], cl
    test [fs:bx+di+0x7FA2], ax
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 14
    mov al, 0
    out 0x92, al
    mov ecx, 0xFFFFFFA6
    bt [fs:di+0x7FF9], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 13
    call sum
    mov eax, 0xCA0000C4
    out 0xE4, eax
    mov eax, 0x859A46BB
    call ini
    mov ebx, 0x159
    mov esi, 0x68
    mov edi, 0x306
    mov ebp, 0x134
    mov edx, 0x8B170916
    mov ecx, 0x36F03552
    mov eax, 0x22D55DF1
    mov al, 0
    out 0x92, al
    mov [gs:bx+si+0xFE36], ax
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8002
    call Lc30
    jmp short Lc30_
Lc30:
    mov eax, ecx
    ret
Lc30_:
    mov al, 2
    out 0x92, al
    push dword [bx+si+0xFE51]
    push word [fs:bx+di+0x7BA3]
    pop word [es:bx+di+0xFBB5]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    cmp word [es:ebx+0xFFFFFEB9], 0xC2F6
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 1
    movsx ecx, word [bx+si+0xFE4C]
    sub edx, ecx
    rol edx, 13
    mov ax, [es:edi+edi*8+0xFFFFE4E1]
    add edx, eax
    rol edx, 9
    push word [es:0x48]
    pop word [di+0xFD29]
    mov al, 0
    out 0x92, al
    fild qword [es:ebx+esi*2+0xFFFFFDDF]
    fistp qword [ds:bp+di+0xFBD7]
    call sum
    mov eax, 0xCA0000C5
    out 0xE4, eax
    mov eax, 0xCBDA5AE7
    call ini
    mov ebx, 0x5
    mov esi, 0x22E
    mov edi, 0x3A
    mov ebp, 0x12
    mov edx, 0xD1D7AF3B
    mov ecx, 0xA1F90825
    mov eax, 0x42B30089
    nop
    nop
    mov al, 0
    out 0x92, al
    sub ecx, [bx+di+0xFFC3]
    xor edx, ecx
    rol edx, 1
    fild dword [es:di+0xFFD8]
    fiadd dword [es:bx+0x18]
    fistp qword [es:si+0xFDDF]
    mov al, 2
    out 0x92, al
    lock or dword [fs:0x8009], ecx
    xchg [es:0x34], ah
    xor edx, eax
    rol edx, 14
    mov al, 0
    out 0x92, al
    mov dword [gs:0xFFF1], 0x4A412653
    call sum
    mov eax, 0xCA0000C6
    out 0xE4, eax
    mov eax, 0x0F85D670
    call ini
    mov ebx, 0x7D
    mov esi, 0xFF
    mov edi, 0x53
    mov ebp, 0x19
    mov edx, 0xF680F90
    mov ecx, 0x9D5A30BD
    mov eax, 0xC050636D
    mov al, 0
    out 0x92, al
    mov [fs:bp+si+0x7EF4], cl
    mov al, 2
    out 0x92, al
    test [ds:bp+di+0xFFAA], cx
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 14
    mov al, 249
    out 0x92, al
    mov word [es:bx+di+0xFF4D], 0x13AD
    call sum
    mov eax, 0xCA0000C7
    out 0xE4, eax
    mov eax, 0xEB030304
    call ini
    mov ebx, 0xB5
    mov esi, 0x7D
    mov edi, 0x1E
    mov ebp, 0x158
    mov edx, 0x3DB2127C
    mov ecx, 0xB2068B1F
    mov eax, 0x24D1BBD5
    mov al, 0
    out 0x92, al
    mov ecx, 0x19
    bts [bx+si+0xFEFB], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 1
    mov al, 2
    out 0x92, al
    mov al, [ds:bp+0xFEC6]
    xor edx, eax
    rol edx, 1
    mov si, 0xFFD0
    mov di, 0x1C
    mov cx, 33
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep gs movsb
    mov al, 2
    out 0x92, al
    or eax, eax
    setz byte [es:bp+di+0xFE82]
    mov al, 0
    out 0x92, al
    mov [es:0x15], eax
    mov ax, 0xFF02
    out 0x92, ax
    or ecx, [fs:bx+si+0x7F57]
    sub edx, ecx
    rol edx, 12
    mov [es:bx+0xFF65], eax
    call sum
    mov eax, 0xCA0000C8
    out 0xE4, eax
    mov eax, 0x68DBC3B3
    call ini
    mov ebx, 0x41
    mov esi, 0x63
    mov edi, 0x43
    mov ebp, 0x4B
    mov edx, 0x69914FB4
    mov ecx, 0xDCEB489C
    mov eax, 0x487D9CC
    mov al, 249
    out 0x92, al
    jmp short $+2
    std
    mov si, 0x7FFB
    mov di, 0x1B
    fs movsb
    cld
    mov al, 2
    out 0x92, al
    push dword [es:bx+0x2]
    pop ecx
    xor edx, ecx
    rol edx, 10
    call sum
    mov eax, 0xCA0000C9
    out 0xE4, eax
    mov eax, 0xE22A5DED
    call ini
    mov ebx, 0x41
    mov esi, 0x8
    mov edi, 0x55
    mov ebp, 0x18
    mov edx, 0x5F2D9203
    mov ecx, 0x7D456723
    mov eax, 0xD415C7C1
    mov al, 0
    out 0x92, al
    std
    mov di, 0x40
    mov eax, [es:ebp+ebp*1+0xFFFFFFED]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    stosd
    add edx, esi
    rol edx, 7
    xor edx, edi
    rol edx, 2
    cld
    sub dword [es:bp+0x34], eax
    mov al, 0
    out 0x92, al
    rol word [es:bp+0x8], 5
    mov al, 254
    out 0x92, al
    and ax, [es:bx+0xFFD1]
    add edx, eax
    rol edx, 14
    mov al, 249
    out 0x92, al
    mov [es:ebx+ebx*1+0xFFFFFF98], cl
    mov [es:bx+0xFFDB], ch
    fild dword [es:ebp+0x2]
    mov al, 2
    out 0x92, al
    fbstp tword [fs:ebp+ebx*4+0x7EDC]
    mov al, 0
    out 0x92, al
    mov ecx, 0xC8
    btc [es:si+0xFFF8], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 14
    call sum
    mov eax, 0xCA0000CA
    out 0xE4, eax
    mov eax, 0xCA31E3DD
    call ini
    mov ebx, 0x10
    mov esi, 0x5A
    mov edi, 0x16
    mov ebp, 0x33
    mov edx, 0xF4BE98B7
    mov ecx, 0xFC6942BD
    mov eax, 0x3B13773F
    fild word [fs:si+0x7FB3]
    mov al, 0
    out 0x92, al
    fistp qword [fs:edi+0x7FEB]
    mov al, 2
    out 0x92, al
    push fs
    lfs ax, [es:bx+di+0xFFE6]
    mov cx, fs
    pop fs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 5
    sub edx, eax
    rol edx, 5
    lock not word [gs:bp+di+0xFFB1]
    jmp short $+2
    mov al, 0
    out 0x92, al
    cmp dword [si+0xFFD1], 0x8F01FE58
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 14
    mov al, 2
    out 0x92, al
    mov si, 0xD
    mov di, 0x41
    es movsb
    call sum
    mov eax, 0xCA0000CB
    out 0xE4, eax
    mov eax, 0x85EFD3C6
    call ini
    mov ebx, 0x6D
    mov esi, 0x1D
    mov edi, 0x4A
    mov ebp, 0x9A
    mov edx, 0xF0595211
    mov ecx, 0x854D2BD0
    mov eax, 0xDE1F0920
    mov al, 0
    out 0x92, al
    mov si, 0x1A
    mov di, 0x2D
    mov cx, 10
    rep es movsw
    fild dword [es:edi+0xFFFFFFDB]
    fiadd dword [es:esi+ebx*1+0xFFFFFF76]
    fistp qword [es:si+0xFFEF]
    mov al, 0
    out 0x92, al
    nop
    nop
    mov al, 2
    out 0x92, al
    mov eax, [es:0x5]
    add edx, eax
    rol edx, 11
    mov al, 0
    out 0x92, al
    mov [es:ebp+0xFFFFFF69], ecx
    call sum
    mov eax, 0xCA0000CC
    out 0xE4, eax
    mov eax, 0x45E3896C
    call ini
    mov ebx, 0x19
    mov esi, 0xF
    mov edi, 0x39
    mov ebp, 0x52
    mov edx, 0x98BCC350
    mov ecx, 0x9B53D8A3
    mov eax, 0x64A23D52
    mov al, 0
    out 0x92, al
    mov di, 0x15
    mov cx, 20
    repe scasw
    setz al
    xor edx, eax
    rol edx, 6
    sub edx, ecx
    rol edx, 1
    xor edx, edi
    rol edx, 1
    mov ax, 0xFF02
    out 0x92, ax
    shld [0x26], ecx, 10
    add byte [si+0x2E], 0x50
    mov [gs:ebx+0xFFDF], ch
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    pushad
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA0000CD
    out 0xE4, eax
    mov eax, 0x2038895F
    call ini
    mov ebx, 0x68
    mov esi, 0x53
    mov edi, 0x5C
    mov ebp, 0x5A
    mov edx, 0xFDD15177
    mov ecx, 0xB8DD246D
    mov eax, 0x46932438
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov word [es:di+0xFFC1], 0x7408
    push dword [si+0xFFDE]
    pop dword [es:bx+si+0xFF53]
    mov al, 0
    out 0x92, al
    mov [es:ebx+0xFFFFFFD8], ecx
    push word [es:si+0xFFED]
    pop ax
    sub edx, eax
    rol edx, 1
    call sum
    mov eax, 0xCA0000CE
    out 0xE4, eax
    mov eax, 0x91A6923E
    call ini
    mov ebx, 0x1A5
    mov esi, 0x3C
    mov edi, 0x54
    mov ebp, 0x6B
    mov edx, 0xACF7A509
    mov ecx, 0x1F0FE46A
    mov eax, 0x1E359F18
    mov al, 0
    out 0x92, al
    sub eax, [ds:ebp+0xFFFFFFAF]
    sub edx, eax
    rol edx, 11
    mov ax, 0
    mov ss, ax
    mov sp, 0x3A
    push ax
    pop word [es:di+0xFFC7]
    call Lc31
    jmp short Lc31_
Lc31:
    nop
    ret
Lc31_:
    push eax
    pushad
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 0
    out 0x92, al
    mov [es:bp+si+0xFF6D], eax
    mov al, 2
    out 0x92, al
    shl byte [es:bp+si+0xFF65], 7
    mov al, 0
    out 0x92, al
    mov [es:di+0xFFC3], ecx
    lock cmpxchg [fs:0x7FF2], ecx
    xor edx, eax
    rol edx, 10
    call sum
    mov eax, 0xCA0000CF
    out 0xE4, eax
    mov eax, 0x39EC55EE
    call ini
    mov ebx, 0xD7
    mov esi, 0x6A
    mov edi, 0x6A
    mov ebp, 0x45
    mov edx, 0x439DA785
    mov ecx, 0x8E0AA609
    mov eax, 0x1AF1692F
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFFBF], ax
    mov [es:bx+si+0xFEDF], ax
    mov di, 0x19
    mov eax, [fs:0x7FF0]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    stosb
    sub edx, esi
    rol edx, 1
    add edx, edi
    rol edx, 15
    mov ax, 0xFF02
    out 0x92, ax
    fld qword [bx+di+0xFF21]
    mov al, 0
    out 0x92, al
    fstp qword [es:si+0xFFA1]
    mov ax, 0xFF02
    out 0x92, ax
    push word [fs:ebx+ebp*4+0x7E1B]
    pop cx
    sub edx, ecx
    rol edx, 6
    call sum
    mov eax, 0xCA0000D0
    out 0xE4, eax
    mov eax, 0x9E01FC89
    call ini
    mov ebx, 0x4B
    mov esi, 0x6B
    mov edi, 0x6
    mov ebp, 0x42
    mov edx, 0xB3A91A3C
    mov ecx, 0x4D8CED7
    mov eax, 0xCCF1D18D
    dec word [es:di+0x2C]
    fld dword [fs:bp+0x7FC7]
    fbstp tword [fs:0x8020]
    lock xor dword [fs:si+0x7F98], ecx
    mov al, 2
    out 0x92, al
    fld dword [es:bp+0xFFCD]
    mov al, 0
    out 0x92, al
    fistp qword [es:bp+0x4]
    mov al, 2
    out 0x92, al
    mov word [es:0x6], 0xD07A
    mov al, 0
    out 0x92, al
    xadd [es:ebx+0xFFFFFFD0], eax
    add edx, eax
    rol edx, 12
    mov al, 2
    out 0x92, al
    mov ch, [es:bp+di+0xFFB8]
    sub edx, ecx
    rol edx, 1
    call sum
    mov eax, 0xCA0000D1
    out 0xE4, eax
    mov eax, 0x1A1D4496
    call ini
    mov ebx, 0x10
    mov esi, 0x214
    mov edi, 0x6D
    mov ebp, 0x32
    mov edx, 0xCEA65224
    mov ecx, 0x4BB16AE6
    mov eax, 0x301F7E7E
    std
    mov si, 0x8021
    mov di, 0x49
    mov cx, 30
    rep fs movsb
    sub edx, esi
    rol edx, 6
    add edx, edi
    rol edx, 1
    cld
    fild word [es:bx+0x4]
    fstp dword [es:esi+0xFFFF8009]
    mov [fs:bp+di+0x7FC7], ax
    or eax, [es:bx+si+0x7FF4]
    add edx, eax
    rol edx, 4
    mov di, 0x3C
    mov cx, 3
    mov eax, [fs:bx+si+0x23]
    rep stosd
    sub edx, esi
    rol edx, 4
    sub edx, edi
    rol edx, 15
    call sum
    mov eax, 0xCA0000D2
    out 0xE4, eax
    mov eax, 0x21DF8FE9
    call ini
    mov ebx, 0x5F
    mov esi, 0x3C
    mov edi, 0x37
    mov ebp, 0x147
    mov edx, 0x2F0E3A5C
    mov ecx, 0xAAB1FF4
    mov eax, 0x70A55620
    mov al, 0
    out 0x92, al
    fild qword [fs:bx+di+0x7F9D]
    fistp qword [es:di+0xFFE0]
    mov al, 0
    out 0x92, al
    fild word [fs:si+0x7FCF]
    mov al, 2
    out 0x92, al
    fstp qword [es:0x16]
    mov al, 0
    out 0x92, al
    movzx ecx, byte [es:bp+0xFEC8]
    xor edx, ecx
    rol edx, 13
    mov al, 0
    out 0x92, al
    mov [bx+0xFFC4], cx
    mov [es:di+0xFFCF], cx
    call sum
    mov eax, 0xCA0000D3
    out 0xE4, eax
    mov eax, 0xCAD84B70
    call ini
    mov ebx, 0x3B
    mov esi, 0x15
    mov edi, 0x56
    mov ebp, 0x28
    mov edx, 0xF0AF2375
    mov ecx, 0x8D831A9D
    mov eax, 0xE6E1AEA2
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    call Lc32
    jmp short Lc32_
Lc32:
    mov eax, ecx
    ret
Lc32_:
    push dword [fs:bp+0x7FD5]
    pop eax
    sub edx, eax
    rol edx, 5
    call Lc33
    jmp short Lc33_
Lc33:
    mov eax, ecx
    ret
Lc33_:
    push word 0xF7C8
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:0x4], ax
    mov al, 2
    out 0x92, al
    push dword [es:bx+0xFFC8]
    pop dword [gs:edi+0xFFA3]
    mov [es:0xA], eax
    imul ecx, [es:bx+0xFFD7]
    xor edx, ecx
    rol edx, 12
    call sum
    mov eax, 0xCA0000D4
    out 0xE4, eax
    mov eax, 0x9CCACAAB
    call ini
    mov ebx, 0x313
    mov esi, 0x14
    mov edi, 0x19
    mov ebp, 0x6A
    mov edx, 0xE20EE443
    mov ecx, 0xA0C68D14
    mov eax, 0xA615465F
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    or eax, eax
    sets byte [es:bp+di+0xFF7F]
    mov di, 0x1B
    scasd
    setz al
    sub edx, eax
    rol edx, 14
    call sum
    mov eax, 0xCA0000D5
    out 0xE4, eax
    mov eax, 0x1293CE0E
    call ini
    mov ebx, 0x70
    mov esi, 0x1F
    mov edi, 0x2B
    mov ebp, 0x1A
    mov edx, 0x4EAFCC65
    mov ecx, 0xD4106D3D
    mov eax, 0x839F62E0
    mov al, 0
    out 0x92, al
    mov cl, [fs:bp+si+0x7FE9]
    add edx, ecx
    rol edx, 13
    push fs
    lfs ax, [es:bx+0xFF99]
    mov cx, fs
    pop fs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 14
    add edx, eax
    rol edx, 7
    mov [es:esi+ebp*2+0xFFFFFFC3], eax
    mov al, 2
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x3B
    enter 4, 0
    mov eax, [bp+0]
    leave
    push word [si+0xFFF9]
    push dword 0xC33BA034
    pop dword [0x32]
    push word 0x33
    push ecx
    cmp eax, ecx
    pushfw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA0000D6
    out 0xE4, eax
    mov eax, 0xA7F5B00E
    call ini
    mov ebx, 0x6D
    mov esi, 0x31
    mov edi, 0x32
    mov ebp, 0x45
    mov edx, 0x26037AE1
    mov ecx, 0x5C79B742
    mov eax, 0x9040EAE0
    mov al, 249
    out 0x92, al
    mov si, 0x8002
    mov di, 0x20
    mov cx, 3
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep fs movsd
    sub edx, esi
    rol edx, 2
    xor edx, edi
    rol edx, 13
    mov al, 0
    out 0x92, al
    mov si, 0x3B
    mov di, 0x16
    movsb
    mov [es:esi+0xFFFFFFE2], ecx
    mov al, 2
    out 0x92, al
    mov cx, [es:bx+si+0xFF60]
    xor edx, ecx
    rol edx, 14
    call sum
    mov eax, 0xCA0000D7
    out 0xE4, eax
    mov eax, 0xB9F63BCA
    call ini
    mov ebx, 0x2D7
    mov esi, 0x47
    mov edi, 0x26
    mov ebp, 0x76
    mov edx, 0x8177279
    mov ecx, 0x56964750
    mov eax, 0x4B6D8208
    mov al, 0
    out 0x92, al
    mov ecx, 0x2C
    bts [es:0x3], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 4
    mov [bx+0xFD4F], eax
    lock not dword [es:0x3]
    std
    mov di, 0xA
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    stosw
    cld
    not dword [es:di+0x2]
    mov [gs:0xFFF6], ecx
    call sum
    mov eax, 0xCA0000D8
    out 0xE4, eax
    mov eax, 0xBB021AC2
    call ini
    mov ebx, 0x1E
    mov esi, 0x2A
    mov edi, 0x245
    mov ebp, 0x105
    mov edx, 0x99B52523
    mov ecx, 0x73208AA4
    mov eax, 0x84E76844
    mov al, 0
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x38
    cmp eax, ecx
    pushfd
    pop eax
    pushaw
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    push es
    les eax, [es:bx+di+0xFDA3]
    mov cx, es
    pop es
    movzx ecx, cx
    sub edx, ecx
    rol edx, 14
    sub edx, eax
    rol edx, 7
    mov word [gs:bx+si+0xFFB0], 0x3EB4
    mov al, 2
    out 0x92, al
    mov si, 0x800D
    mov di, 0x1
    mov cx, 16
    rep fs movsb
    mov al, 0
    out 0x92, al
    push word [es:edi+ebp*1+0xFFFFFF23]
    pop ax
    xor edx, eax
    rol edx, 15
    std
    mov di, 0x3E
    mov cx, 6
    mov eax, [es:bx+0xFFFB]
    repe scasb
    setz al
    add edx, eax
    rol edx, 8
    xor edx, ecx
    rol edx, 6
    sub edx, edi
    rol edx, 9
    cld
    mov al, 254
    out 0x92, al
    mov di, 0x20
    mov cx, 34
    mov eax, [es:si+0x7FED]
    rep stosb
    call sum
    mov eax, 0xCA0000D9
    out 0xE4, eax
    mov eax, 0xB47F1F82
    call ini
    mov ebx, 0x4E
    mov esi, 0x3D5
    mov edi, 0x23
    mov ebp, 0x106
    mov edx, 0x1F1D04C8
    mov ecx, 0x3A9EB749
    mov eax, 0x30F25834
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    test [es:ebp+0xFFFFFF15], ch
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 8
    fild qword [es:bx+0xFFBC]
    fistp qword [es:0x0]
    mov al, 0
    out 0x92, al
    mov [gs:esi+0xFC1F], ax
    mov ecx, [es:si+0xFC34]
    add edx, ecx
    rol edx, 3
    jmp short $+2
    mov [es:bp+0xFF0E], ecx
    mov al, 2
    out 0x92, al
    fild qword [es:edi+0xFFFFFFE3]
    mov al, 0
    out 0x92, al
    fistp qword [es:ebx+ebx*1+0xFFFFFF70]
    mov al, 2
    out 0x92, al
    mov [es:di+0xFFF5], eax
    call sum
    mov eax, 0xCA0000DA
    out 0xE4, eax
    mov eax, 0xEF738AD4
    call ini
    mov ebx, 0x30
    mov esi, 0x3D7
    mov edi, 0x35
    mov ebp, 0x24
    mov edx, 0x97DB7134
    mov ecx, 0x920405FB
    mov eax, 0x585D28EA
    mov al, 0
    out 0x92, al
    push ds
    lds eax, [es:0x10]
    mov cx, ds
    pop ds
    movzx ecx, cx
    add edx, ecx
    rol edx, 11
    add edx, eax
    rol edx, 2
    mov al, 2
    out 0x92, al
    sub dword [fs:esi+0x7C28], eax
    test [si+0xFC38], cx
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 15
    mov ax, [si+0xFC4B]
    mov al, 0
    out 0x92, al
    fild qword [es:bp+si+0xFC0F]
    mov al, 2
    out 0x92, al
    fistp qword [es:bx+si+0xFC06]
    mov di, 0xA
    mov cx, 3
    repe scasd
    setz al
    add edx, eax
    rol edx, 3
    sub edx, ecx
    rol edx, 2
    xor edx, edi
    rol edx, 9
    mov al, 0
    out 0x92, al
    mov ecx, 0xD3
    bts [es:0x1], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA0000DB
    out 0xE4, eax
    mov eax, 0x4E4CC2AE
    call ini
    mov ebx, 0x32
    mov esi, 0x3A
    mov edi, 0x3D
    mov ebp, 0x8
    mov edx, 0x719CF175
    mov ecx, 0x545B56A6
    mov eax, 0xB94A7D2C
    mov al, 249
    out 0x92, al
    or ax, [gs:bx+si+0xFF84]
    add edx, eax
    rol edx, 14
    mov al, 2
    out 0x92, al
    fld qword [fs:si+0x7FC1]
    fistp qword [es:si+0xFFD9]
    std
    mov si, 0x1C
    mov cx, 1
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep es lodsw
    add edx, eax
    rol edx, 8
    cld
    mov al, 0
    out 0x92, al
    mov di, 0x1
    mov cx, 20
    mov eax, [es:bp+0xFFFA]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repne scasb
    setz al
    sub edx, eax
    rol edx, 2
    xor edx, ecx
    rol edx, 7
    add edx, edi
    rol edx, 15
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x29
    mov ax, 0xFF00
    out 0x92, ax
    push dword 0xAE39D839
    cmp eax, ecx
    pushfd
    push ax
    pop word [si+0xFFED]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA0000DC
    out 0xE4, eax
    mov eax, 0xBC728F49
    call ini
    mov ebx, 0x32
    mov esi, 0x54
    mov edi, 0x69
    mov ebp, 0x4E
    mov edx, 0xC90FBC94
    mov ecx, 0xBB05A28B
    mov eax, 0xE957202
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov [ds:bp+0xFFC4], ch
    xchg [bx+si+0xFFB2], ecx
    sub edx, ecx
    rol edx, 11
    mov [gs:esi+esi*8+0xFD06], ch
    mov al, 0
    out 0x92, al
    mov si, 0xFFFE
    mov di, 0x3E
    gs movsw
    mov al, 2
    out 0x92, al
    mov si, 0x800E
    mov di, 0x7
    mov cx, 3
    repne fs cmpsd
    setz al
    sub edx, eax
    rol edx, 2
    xor edx, ecx
    rol edx, 3
    xor edx, esi
    rol edx, 1
    add edx, edi
    rol edx, 13
    mov eax, [fs:bp+0x7FA2]
    add edx, eax
    rol edx, 1
    mov al, 0
    out 0x92, al
    mov [fs:0x8001], al
    call sum
    mov eax, 0xCA0000DD
    out 0xE4, eax
    mov eax, 0xCD145D70
    call ini
    mov ebx, 0x5
    mov esi, 0x13
    mov edi, 0x4
    mov ebp, 0x28
    mov edx, 0x2CE4842
    mov ecx, 0x6F1DAAFB
    mov eax, 0xF48450CF
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8000
    push dword 0x134BFB1C
    mov al, 0
    out 0x92, al
    push dword 0xB4B878E
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    fild dword [fs:bx+0x8001]
    fiadd dword [es:0xA]
    fistp qword [es:0x1D]
    and eax, [fs:bp+di+0x7FC7]
    sub edx, eax
    rol edx, 12
    sub eax, [es:bp+0xFFF4]
    sub edx, eax
    rol edx, 4
    mov [es:si+0x4], cx
    mov cx, [fs:si+0x7FF9]
    xor eax, [es:bx+si+0x6]
    add edx, eax
    rol edx, 5
    mov al, 2
    out 0x92, al
    lock or word [es:bx+di+0x22], cx
    call sum
    mov eax, 0xCA0000DE
    out 0xE4, eax
    mov eax, 0x5DA476CD
    call ini
    mov ebx, 0x389
    mov esi, 0x36
    mov edi, 0x49
    mov ebp, 0x1C9
    mov edx, 0x6642F5FF
    mov ecx, 0x554E0B80
    mov eax, 0x90CC1D2E
    add cx, [fs:bp+0x7E43]
    xor edx, ecx
    rol edx, 3
    mov al, 254
    out 0x92, al
    mov byte [gs:esi+0xFFC7], 0x30
    movsx eax, word [es:edi+0xFFFFFFC7]
    sub edx, eax
    rol edx, 2
    imul ecx, [fs:si+0x7FC7]
    add edx, ecx
    rol edx, 7
    mov [0x35], cx
    call sum
    mov eax, 0xCA0000DF
    out 0xE4, eax
    mov eax, 0x4C2036DA
    call ini
    mov ebx, 0x3A
    mov esi, 0x0
    mov edi, 0x5E
    mov ebp, 0x27
    mov edx, 0x9F16EEB5
    mov ecx, 0x71B07F61
    mov eax, 0x7EC65BC8
    mov al, 0
    out 0x92, al
    mov byte [es:0x2A], 0x49
    mov si, 0x13
    mov di, 0x1F
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    es movsw
    mov al, 0
    out 0x92, al
    mov [bx+0xFFD9], eax
    call sum
    mov eax, 0xCA0000E0
    out 0xE4, eax
    mov eax, 0xE2EB5F9F
    call ini
    mov ebx, 0xDD
    mov esi, 0x13D
    mov edi, 0x58
    mov ebp, 0x320
    mov edx, 0x439BD8C6
    mov ecx, 0x9556F5D1
    mov eax, 0x3A94A40C
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov dword [es:di+0xFFAB], 0x7498B4D6
    mov al, 0
    out 0x92, al
    mov cx, [es:bx+0xFF68]
    sub edx, ecx
    rol edx, 9
    mov [gs:bx+si+0xFDDB], ecx
    or eax, [bx+di+0xFF07]
    sub edx, eax
    rol edx, 2
    mov al, 2
    out 0x92, al
    mov [fs:bx+0x7F26], ecx
    mov [fs:bx+0x7F33], ecx
    mov al, 0
    out 0x92, al
    mov cl, [ds:bp+0xFD06]
    xor edx, ecx
    rol edx, 2
    call sum
    mov eax, 0xCA0000E1
    out 0xE4, eax
    mov eax, 0x23C57857
    call ini
    mov ebx, 0x276
    mov esi, 0x12
    mov edi, 0x17
    mov ebp, 0x30
    mov edx, 0xC434A53F
    mov ecx, 0xFC8AD3E1
    mov eax, 0x65F5E3AA
    mov al, 0
    out 0x92, al
    mov [es:edi+edi*2+0xFFFFFFC0], cx
    mov di, 0x23
    mov cx, 1
    mov eax, [es:bx+si+0xFD96]
    repne scasw
    setz al
    xor edx, eax
    rol edx, 3
    xor edx, ecx
    rol edx, 2
    xor edx, edi
    rol edx, 15
    mov al, 2
    out 0x92, al
    mov dword [gs:bp+si+0xFFB5], 0xE4FBC347
    and al, [gs:0xFFF1]
    sub edx, eax
    rol edx, 7
    mov ax, 0xFF00
    out 0x92, ax
    mov [fs:esi+ebp*2+0x7F8B], ax
    mov di, 0x36
    mov cx, 9
    mov eax, [es:bx+0xFD8F]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosw
    call sum
    mov eax, 0xCA0000E2
    out 0xE4, eax
    mov eax, 0xF4AD397D
    call ini
    mov ebx, 0x55
    mov esi, 0x58
    mov edi, 0x1FA
    mov ebp, 0x34
    mov edx, 0x2ABA046E
    mov ecx, 0x96A95DF6
    mov eax, 0xAA2DB6A9
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    and ecx, [es:di+0xFE09]
    sub edx, ecx
    rol edx, 3
    nop
    nop
    nop
    fild qword [es:di+0xFE2C]
    mov al, 0
    out 0x92, al
    fistp qword [ds:bp+si+0xFF95]
    mov al, 2
    out 0x92, al
    push word [0xC]
    pop cx
    xor edx, ecx
    rol edx, 15
    call sum
    mov eax, 0xCA0000E3
    out 0xE4, eax
    mov eax, 0xBDF83561
    call ini
    mov ebx, 0x2D
    mov esi, 0x6F
    mov edi, 0x303
    mov ebp, 0x319
    mov edx, 0x64AB0432
    mov ecx, 0xA3EF97FA
    mov eax, 0xFCCE2940
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    xadd [es:bx+0xFFFE], ax
    xor edx, eax
    rol edx, 14
    mov al, 0
    out 0x92, al
    mov ax, [fs:0x800E]
    add edx, eax
    rol edx, 6
    mov [es:bx+di+0xFCD0], ch
    mov ecx, 0xAD
    btr [es:bp+si+0xFC82], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 9
    fild word [fs:bp+0x7CE6]
    fstp dword [es:bp+di+0xF9EF]
    nop
    call sum
    mov eax, 0xCA0000E4
    out 0xE4, eax
    mov eax, 0xAB0561DB
    call ini
    mov ebx, 0x1A
    mov esi, 0x5F
    mov edi, 0x57
    mov ebp, 0x62
    mov edx, 0x42377DF
    mov ecx, 0xAC000E5D
    mov eax, 0x12F90CB3
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    sub byte [es:bx+0x3], 0x55
    lock add word [ds:ebx+0x11], cx
    fild dword [bx+di+0xFFC3]
    fiadd dword [fs:si+0x7FAF]
    fistp qword [es:si+0xFFAE]
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFFCA], eax
    mov al, 2
    out 0x92, al
    push es
    les eax, [ds:ebp+ebx*4+0xFFFFFF67]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 15
    xor edx, eax
    rol edx, 14
    mov al, 0
    out 0x92, al
    push gs
    lgs eax, [fs:0x7FFF]
    mov cx, gs
    pop gs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 11
    xor edx, eax
    rol edx, 1
    mov al, 0
    out 0x92, al
    mov ecx, 0x4B
    bt [ds:bp+si+0xFF5B], cx
    sbb eax, eax
    add edx, eax
    rol edx, 3
    mov ax, 0xFF00
    out 0x92, ax
    mov cx, [es:bx+si+0xFF91]
    xor edx, ecx
    rol edx, 12
    call sum
    mov eax, 0xCA0000E5
    out 0xE4, eax
    mov eax, 0x7DCF2E10
    call ini
    mov ebx, 0xAD
    mov esi, 0x3D
    mov edi, 0x46
    mov ebp, 0x71
    mov edx, 0x4C630745
    mov ecx, 0x60E6FAA3
    mov eax, 0x3DABBD24
    mov al, 0
    out 0x92, al
    shl byte [es:ebp+ebp*4+0xFFFFFDE2], 1
    mov al, 2
    out 0x92, al
    mov ecx, 0x72
    btc [es:bp+si+0xFF55], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 12
    mov al, 0
    out 0x92, al
    mov ecx, [es:0x0]
    xor edx, ecx
    rol edx, 8
    mov dword [es:bp+0xFF97], 0x78404B1B
    mov [es:di+0xFFD3], cx
    call sum
    mov eax, 0xCA0000E6
    out 0xE4, eax
    mov eax, 0x25175EAC
    call ini
    mov ebx, 0x66
    mov esi, 0x52
    mov edi, 0x6E
    mov ebp, 0x10
    mov edx, 0xF01A1B5A
    mov ecx, 0xA1584306
    mov eax, 0x8BEFA6A
    mov cx, [es:bx+si+0xFF5B]
    mov ecx, [es:ebx+ebx*4+0xFFFFFE09]
    xor edx, ecx
    rol edx, 7
    mov ch, [fs:ebp+0x7FEC]
    add edx, ecx
    rol edx, 13
    mov al, 0
    out 0x92, al
    inc dword [fs:ebx+0x7FA6]
    mov al, 2
    out 0x92, al
    or eax, eax
    setz byte [fs:bp+0x7FE0]
    mov ecx, [fs:edi+0x7F92]
    sub edx, ecx
    rol edx, 14
    call sum
    mov eax, 0xCA0000E7
    out 0xE4, eax
    mov eax, 0xF67918B4
    call ini
    mov ebx, 0x29B
    mov esi, 0x7C
    mov edi, 0x7
    mov ebp, 0x24
    mov edx, 0x5955CADA
    mov ecx, 0x2BB0CD5C
    mov eax, 0x54E8FDE2
    mov ax, 0xFF00
    out 0x92, ax
    mov ax, [ds:bp+di+0xFFFE]
    nop
    nop
    or ch, [es:bx+0xFD77]
    sub edx, ecx
    rol edx, 5
    sub dword [es:bx+di+0xFD78], ecx
    not word [es:di+0x1]
    call sum
    mov eax, 0xCA0000E8
    out 0xE4, eax
    mov eax, 0x2DEC8238
    call ini
    mov ebx, 0x9E
    mov esi, 0x28
    mov edi, 0x1C
    mov ebp, 0x19
    mov edx, 0x68E9DAC2
    mov ecx, 0xC1B4680A
    mov eax, 0xA1B89C25
    mov al, 0
    out 0x92, al
    mov si, 0x801D
    mov di, 0x8
    mov cx, 0
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repe fs cmpsw
    setz al
    xor edx, eax
    rol edx, 10
    add edx, ecx
    rol edx, 10
    add edx, esi
    rol edx, 7
    xor edx, edi
    rol edx, 1
    mov al, 0
    out 0x92, al
    add word [es:0x10], 0x57
    mov al, 2
    out 0x92, al
    add word [es:ebx+0xFFFFFF78], 0x6F
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x801B
    cmp eax, ecx
    pushfd
    push dword [fs:0x7FFB]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:bx+0xFF75], eax
    fld qword [es:bp+0xFFFF]
    mov al, 0
    out 0x92, al
    fistp qword [es:ebx+0xFFFFFF7A]
    std
    mov di, 0x4C
    mov cx, 1
    mov eax, [es:ebp+ebp*8+0xFFFFFF4D]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    repe scasd
    setz al
    sub edx, eax
    rol edx, 14
    xor edx, ecx
    rol edx, 3
    sub edx, edi
    rol edx, 15
    cld
    mov ax, [0xF]
    xor edx, eax
    rol edx, 10
    call sum
    mov eax, 0xCA0000E9
    out 0xE4, eax
    mov eax, 0x8543494B
    call ini
    mov ebx, 0x21
    mov esi, 0x5B
    mov edi, 0x28
    mov ebp, 0x17
    mov edx, 0x45478BA5
    mov ecx, 0xBE93CA99
    mov eax, 0xCFCB7B97
    cmp eax, [fs:bp+0x8005]
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 3
    jmp short $+2
    mov dword [es:bx+0xFFF9], 0x85AD1720
    fild word [fs:bp+si+0x7F86]
    mov al, 0
    out 0x92, al
    fistp qword [es:bp+0xFFFE]
    mov di, 0x2F
    mov cx, 10
    mov eax, [es:0x1C]
    rep stosw
    not word [es:0x3]
    call sum
    mov eax, 0xCA0000EA
    out 0xE4, eax
    mov eax, 0x0884BAD2
    call ini
    mov ebx, 0x55
    mov esi, 0x22
    mov edi, 0x2CD
    mov ebp, 0x19
    mov edx, 0xB17DE437
    mov ecx, 0x312B347F
    mov eax, 0x816B7212
    add dword [es:esi+edi*8+0xFFFFE992], eax
    mov dword [ds:bp+si+0xFFF2], 0x45FCC7C2
    mov al, 0
    out 0x92, al
    mov [es:0x1], cl
    push word [es:bx+0xFFB5]
    pop word [fs:ebx+0x7FC4]
    mov di, 0x15
    mov cx, 8
    rep stosw
    call sum
    mov eax, 0xCA0000EB
    out 0xE4, eax
    mov eax, 0xC6C2B3F1
    call ini
    mov ebx, 0x75
    mov esi, 0x25
    mov edi, 0x3F
    mov ebp, 0x28
    mov edx, 0xFA033115
    mov ecx, 0x9925CBD0
    mov eax, 0x452B3E42
    mov al, 0
    out 0x92, al
    sar dword [fs:bx+di+0x7F67], 3
    mov ax, [fs:bp+si+0x7FCA]
    xor edx, eax
    rol edx, 1
    mov ecx, 0xFFFFFFCA
    btc [es:bx+si+0xFFAB], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 3
    mov ecx, [gs:ebx+0xFF80]
    xor edx, ecx
    rol edx, 11
    mov al, 254
    out 0x92, al
    mov cx, [fs:bp+di+0x7FA5]
    add edx, ecx
    rol edx, 11
    push word [fs:esi+ebp*2+0x7F88]
    pop word [ds:edi+ebp*4+0xFFFFFF28]
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    enter 4, 0
    mov eax, [bp+0]
    leave
    enter 4, 0
    mov eax, [bp+0]
    leave
    push word 0x76DE
    mov al, 0
    out 0x92, al
    cmp eax, ecx
    pushfd
    pop eax
    call Lc34
    jmp short Lc34_
Lc34:
    nop
    ret
Lc34_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA0000EC
    out 0xE4, eax
    mov eax, 0x3A66B01E
    call ini
    mov ebx, 0x83
    mov esi, 0x13
    mov edi, 0x32
    mov ebp, 0x323
    mov edx, 0xAC5A622A
    mov ecx, 0x9CC1C60
    mov eax, 0xAF838F89
    mov al, 249
    out 0x92, al
    mov al, 2
    out 0x92, al
    sub eax, [es:ebp+0xFFFFFCF4]
    sub edx, eax
    rol edx, 13
    movsx eax, word [es:di+0xFFD0]
    xor edx, eax
    rol edx, 12
    mov ecx, [fs:di+0x7FDB]
    sub edx, ecx
    rol edx, 5
    mov al, 249
    out 0x92, al
    sub eax, [es:0x2]
    add edx, eax
    rol edx, 7
    inc dword [es:0x3]
    jmp short $+2
    call sum
    mov eax, 0xCA0000ED
    out 0xE4, eax
    mov eax, 0xDAA79BD9
    call ini
    mov ebx, 0x19A
    mov esi, 0x53
    mov edi, 0x52
    mov ebp, 0x3
    mov edx, 0x457D8531
    mov ecx, 0xA352C64C
    mov eax, 0x5E0054EB
    mov al, 0
    out 0x92, al
    fild word [es:bx+di+0xFE42]
    fistp qword [fs:ebx+0x7E6C]
    push es
    les ax, [es:bp+0x15]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 3
    add edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    mov si, 0xFFF4
    mov di, 0x1E
    gs cmpsd
    setz al
    sub edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA0000EE
    out 0xE4, eax
    mov eax, 0x2FB285A3
    call ini
    mov ebx, 0x3A
    mov esi, 0x1B
    mov edi, 0x2B
    mov ebp, 0x10
    mov edx, 0x4F3A7797
    mov ecx, 0x59E47929
    mov eax, 0x39C548AA
    dec byte [fs:0x8009]
    push fs
    lfs eax, [fs:di+0x7FF1]
    mov cx, fs
    pop fs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 8
    sub edx, eax
    rol edx, 10
    fild word [es:bx+0xFFDB]
    fstp dword [gs:bp+0xFFEA]
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    call sum
    mov eax, 0xCA0000EF
    out 0xE4, eax
    mov eax, 0x37738DDC
    call ini
    mov ebx, 0x46
    mov esi, 0xE
    mov edi, 0x272
    mov ebp, 0x7
    mov edx, 0x61D92A7D
    mov ecx, 0x28B927BE
    mov eax, 0x77916980
    mov al, 249
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8005
    pushaw
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    pop ax
    mov al, 2
    out 0x92, al
    pushad
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    push dword [ds:edi+0xFFFFFD99]
    pop ecx
    sub edx, ecx
    rol edx, 13
    mov eax, [es:bx+0xFFE1]
    xor edx, eax
    rol edx, 15
    mov ecx, 0x66
    btc [es:0x1C], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 3
    mov si, 0x7FF0
    mov di, 0x10
    fs movsb
    call sum
    mov eax, 0xCA0000F0
    out 0xE4, eax
    mov eax, 0xE9205240
    call ini
    mov ebx, 0x47
    mov esi, 0x362
    mov edi, 0x218
    mov ebp, 0x5
    mov edx, 0x4BE2F7E7
    mov ecx, 0x3520B851
    mov eax, 0x8CD50C11
    mov [fs:0x7FF6], ax
    cmp eax, [es:0x1C]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 15
    mov di, 0x1E
    mov cx, 8
    mov eax, [es:bp+di+0xFFDF]
    repe scasd
    setz al
    add edx, eax
    rol edx, 6
    add edx, ecx
    rol edx, 8
    add edx, edi
    rol edx, 11
    mov eax, [es:si+0xFCB0]
    call sum
    mov eax, 0xCA0000F1
    out 0xE4, eax
    mov eax, 0x5D32DF61
    call ini
    mov ebx, 0x7
    mov esi, 0x1D
    mov edi, 0x1C
    mov ebp, 0x39
    mov edx, 0x5D39BAD3
    mov ecx, 0xEA15E25B
    mov eax, 0xBB6D3224
    mov al, 0
    out 0x92, al
    mov al, [es:edi+0xFFFFFFE9]
    xor edx, eax
    rol edx, 1
    mov al, 2
    out 0x92, al
    or word [es:bx+0x37], cx
    mov al, 0
    out 0x92, al
    std
    mov si, 0x2F
    mov di, 0x38
    mov cx, 12
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsw
    cld
    mov al, 0
    out 0x92, al
    push gs
    lgs eax, [gs:di+0xFFD4]
    mov cx, gs
    pop gs
    movzx ecx, cx
    add edx, ecx
    rol edx, 15
    sub edx, eax
    rol edx, 9
    ror dword [es:di+0xFFE7], 1
    mov [es:0x1D], eax
    lock xor byte [gs:di+0xFFD0], 0x25
    call sum
    mov eax, 0xCA0000F2
    out 0xE4, eax
    mov eax, 0x996AE583
    call ini
    mov ebx, 0x5B
    mov esi, 0x113
    mov edi, 0x26
    mov ebp, 0xB
    mov edx, 0x1CFF68CA
    mov ecx, 0x58C60E12
    mov eax, 0x1FF7BDB1
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov eax, [fs:0x8002]
    xor edx, eax
    rol edx, 1
    neg word [0x36]
    mov dword [es:bp+0x3C], 0xA2AEEF6E
    mov al, 0
    out 0x92, al
    mov [es:ebp+0xFFFFFFF6], eax
    mov si, 0x7FF4
    mov di, 0x16
    mov cx, 1
    rep fs movsd
    sub edx, esi
    rol edx, 6
    add edx, edi
    rol edx, 2
    call sum
    mov eax, 0xCA0000F3
    out 0xE4, eax
    mov eax, 0x8EE99ADF
    call ini
    mov ebx, 0x7
    mov esi, 0x18
    mov edi, 0x7D
    mov ebp, 0x79
    mov edx, 0x198E4370
    mov ecx, 0xD7DDC31C
    mov eax, 0x1B67C160
    mov al, 2
    out 0x92, al
    mov cl, [es:bx+di+0xFF98]
    sub edx, ecx
    rol edx, 9
    mov ecx, [bx+si+0xE]
    sub edx, ecx
    rol edx, 12
    mov ax, 0xFF00
    out 0x92, ax
    and ecx, [es:bp+0xFF93]
    sub edx, ecx
    rol edx, 11
    fild qword [es:bx+si+0xFFF7]
    fstp tword [es:0x20]
    mov al, 2
    out 0x92, al
    fld qword [es:0x1A]
    fistp qword [es:bp+0xFF9D]
    call sum
    mov eax, 0xCA0000F4
    out 0xE4, eax
    mov eax, 0x67D02350
    call ini
    mov ebx, 0x1C
    mov esi, 0x39
    mov edi, 0x50
    mov ebp, 0x23
    mov edx, 0xFE27B5FF
    mov ecx, 0xF48B1DAE
    mov eax, 0xA6E5B989
    mov al, 0
    out 0x92, al
    xor byte [es:bx+0xFFF3], al
    mov al, 2
    out 0x92, al
    add ax, [es:di+0xFFC7]
    sub edx, eax
    rol edx, 1
    mov cx, [es:ebx+edi*4+0xFFFFFEC3]
    add edx, ecx
    rol edx, 11
    mov al, 0
    out 0x92, al
    fld dword [es:ebp+ebx*1+0xFFFFFFE0]
    mov al, 2
    out 0x92, al
    fstp dword [0x1A]
    movzx eax, byte [fs:bp+si+0x7FAF]
    add edx, eax
    rol edx, 8
    mov al, 0
    out 0x92, al
    mov cl, [fs:di+0x7FAF]
    sub edx, ecx
    rol edx, 13
    fild qword [es:si+0xFFD9]
    mov al, 2
    out 0x92, al
    fstp qword [es:ebp+esi*1+0xFFFFFFA4]
    fild word [es:bp+di+0xFF98]
    mov al, 249
    out 0x92, al
    fistp qword [es:esi+ebx*1+0xFFFFFFDF]
    call sum
    mov eax, 0xCA0000F5
    out 0xE4, eax
    mov eax, 0x0A15369D
    call ini
    mov ebx, 0x10
    mov esi, 0x1E
    mov edi, 0xF
    mov ebp, 0x1CB
    mov edx, 0xB1B8B5B9
    mov ecx, 0x8ADD6E61
    mov eax, 0x90590FCB
    push dword [fs:bp+0x7E3E]
    pop dword [es:bx+0x3]
    mov si, 0x800D
    mov cx, 15
    rep fs lodsb
    add edx, eax
    rol edx, 6
    or word [fs:0x8002], 0x7F
    mov eax, [es:0x1B]
    xor edx, eax
    rol edx, 15
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFE7D], ax
    mov al, 0
    out 0x92, al
    mov ah, [es:bx+di+0xFFE8]
    add edx, eax
    rol edx, 2
    mov al, 2
    out 0x92, al
    mov ax, [es:0x43]
    xor edx, eax
    rol edx, 12
    fild qword [es:bp+di+0xFE26]
    fistp qword [fs:bx+si+0xFFCA]
    call sum
    mov eax, 0xCA0000F6
    out 0xE4, eax
    mov eax, 0xE998FAB4
    call ini
    mov ebx, 0x7B
    mov esi, 0x64
    mov edi, 0x1B
    mov ebp, 0x0
    mov edx, 0xE03BB6B9
    mov ecx, 0x5FEF63D3
    mov eax, 0xF42AE730
    mov si, 0x0
    mov di, 0x10
    mov cx, 3
    rep es movsw
    mov al, 249
    out 0x92, al
    nop
    nop
    inc word [es:0x4]
    call sum
    mov eax, 0xCA0000F7
    out 0xE4, eax
    mov eax, 0x87F36EFC
    call ini
    mov ebx, 0x35
    mov esi, 0x67
    mov edi, 0x1A0
    mov ebp, 0x79
    mov edx, 0x76CC61E6
    mov ecx, 0xADA53C11
    mov eax, 0xB2BE1F66
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    neg byte [fs:bx+di+0x7E2C]
    mov ecx, [fs:si+0x7F8B]
    add edx, ecx
    rol edx, 8
    std
    mov di, 0x7
    mov eax, [es:bx+0xFFDD]
    scasd
    setz al
    sub edx, eax
    rol edx, 1
    cld
    call sum
    mov eax, 0xCA0000F8
    out 0xE4, eax
    mov eax, 0xEBB30337
    call ini
    mov ebx, 0x58
    mov esi, 0xB9
    mov edi, 0x8
    mov ebp, 0x73
    mov edx, 0xE7439B5E
    mov ecx, 0xC38A1273
    mov eax, 0xF6D3956
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 2
    out 0x92, al
    fld dword [0x22]
    fistp qword [ds:ebp+0xFFFFFFB9]
    mov al, 0
    out 0x92, al
    fnstcw word [fs:0x800B]
    nop
    nop
    mov al, 2
    out 0x92, al
    mov ax, [gs:ebx+esi*2+0xFE29]
    add edx, eax
    rol edx, 2
    mov si, 0x19
    mov di, 0x43
    es cmpsd
    setz al
    add edx, eax
    rol edx, 8
    mov al, 2
    out 0x92, al
    add dword [fs:bp+si+0x7F7B], eax
    mov si, 0x5
    mov di, 0x2B
    mov cx, 11
    rep movsw
    call sum
    mov eax, 0xCA0000F9
    out 0xE4, eax
    mov eax, 0x9263D231
    call ini
    mov ebx, 0x351
    mov esi, 0x119
    mov edi, 0x3A0
    mov ebp, 0x3CF
    mov edx, 0x1ED5F877
    mov ecx, 0x3FD080B6
    mov eax, 0x65D9F22F
    mov al, 249
    out 0x92, al
    mov [es:ebp+0xFFFFFC35], cx
    shr byte [es:ebp+ebx*1+0xFFFFF8E8], 1
    mov [fs:bp+si+0x7B0A], ecx
    mov cl, [gs:di+0xFC5E]
    add edx, ecx
    rol edx, 8
    mov al, 254
    out 0x92, al
    mov [es:0x18], ecx
    call sum
    mov eax, 0xCA0000FA
    out 0xE4, eax
    mov eax, 0x2E7D8E46
    call ini
    mov ebx, 0x1D
    mov esi, 0x3F
    mov edi, 0x47
    mov ebp, 0x171
    mov edx, 0x7C87BD0
    mov ecx, 0x57444567
    mov eax, 0xFF895889
    mov al, 0
    out 0x92, al
    mov ecx, 0x4B
    bt [es:bx+si+0xFFB9], cx
    sbb eax, eax
    add edx, eax
    rol edx, 10
    nop
    nop
    mov dword [es:0x14], 0x2BD8714B
    mov si, 0x8012
    mov cx, 8
    rep fs lodsd
    xor edx, eax
    rol edx, 15
    xor edx, esi
    rol edx, 12
    xor edx, edi
    rol edx, 8
    mov al, 254
    out 0x92, al
    mov [ds:bp+0xFE97], ecx
    push fs
    lfs eax, [es:bx+di+0xFFBC]
    mov cx, fs
    pop fs
    movzx ecx, cx
    add edx, ecx
    rol edx, 11
    sub edx, eax
    rol edx, 7
    call sum
    mov eax, 0xCA0000FB
    out 0xE4, eax
    mov eax, 0x5FCC9883
    call ini
    mov ebx, 0x7F
    mov esi, 0x283
    mov edi, 0x3B4
    mov ebp, 0x3D
    mov edx, 0x58975160
    mov ecx, 0xE06B9739
    mov eax, 0xDD2873DF
    mov al, 0
    out 0x92, al
    mov [gs:esi+edi*8+0xDFD1], ecx
    mov ax, 0xFF02
    out 0x92, ax
    mov ecx, [es:bp+0x8]
    sub edx, ecx
    rol edx, 5
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push ecx
    pop ecx
    xor edx, ecx
    rol edx, 7
    pushaw
    push word [fs:bx+0x7F83]
    pop ax
    sub edx, eax
    rol edx, 7
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov di, 0x33
    mov cx, 16
    rep stosb
    mov al, [fs:esi+0x7D84]
    xor edx, eax
    rol edx, 1
    mov ax, 0xFF00
    out 0x92, ax
    lock or dword [bx+si+0xFD25], ecx
    call sum
    mov eax, 0xCA0000FC
    out 0xE4, eax
    mov eax, 0xFEFE8CF7
    call ini
    mov ebx, 0xE
    mov esi, 0x29
    mov edi, 0x29C
    mov ebp, 0x315
    mov edx, 0x7D291D26
    mov ecx, 0xBB7F0AE6
    mov eax, 0x7C9A065C
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 249
    out 0x92, al
    mov eax, [0x29]
    add edx, eax
    rol edx, 14
    mov ecx, 0xF
    bts [ds:bp+si+0xFCD7], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 15
    push es
    les eax, [fs:0x800A]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 5
    sub edx, eax
    rol edx, 2
    std
    mov di, 0xD
    mov cx, 4
    mov eax, [es:bx+0x1A]
    repne scasw
    setz al
    sub edx, eax
    rol edx, 1
    sub edx, ecx
    rol edx, 7
    xor edx, edi
    rol edx, 4
    cld
    mov al, 2
    out 0x92, al
    mov [gs:bp+0xFCE2], eax
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push word 0x937E
    mov al, 0
    out 0x92, al
    push word [es:esi+esi*8+0xFFFFFE96]
    enter 4, 0
    mov eax, [bp+0]
    leave
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 2
    out 0x92, al
    pop word [es:si+0xFFE7]
    push eax
    pop ecx
    xor edx, ecx
    rol edx, 7
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    add eax, [es:si+0xFFE2]
    xor edx, eax
    rol edx, 8
    mov si, 0x7FDA
    mov di, 0x12
    mov cx, 40
    rep fs movsb
    call sum
    mov eax, 0xCA0000FD
    out 0xE4, eax
    mov eax, 0x74B5B9AD
    call ini
    mov ebx, 0x1D3
    mov esi, 0x1E
    mov edi, 0x12
    mov ebp, 0x3CD
    mov edx, 0x3ABBA82E
    mov ecx, 0x3C8E7C09
    mov eax, 0xEAD2EBCD
    mov al, 0
    out 0x92, al
    and ch, [di+0xFFFB]
    add edx, ecx
    rol edx, 3
    or word [fs:ebp+0x7C29], 0x31
    mov [0x30], cx
    mov ecx, [es:bp+0xFC3A]
    mov si, 0x17
    mov di, 0x16
    mov cx, 20
    repne cmpsw
    setz al
    xor edx, eax
    rol edx, 11
    add edx, ecx
    rol edx, 6
    xor edx, esi
    rol edx, 12
    xor edx, edi
    rol edx, 7
    mov al, 2
    out 0x92, al
    add byte [es:bx+0xFE49], 0x30
    add dword [es:0x2], 0x36
    and eax, [es:bx+0xFE30]
    add edx, eax
    rol edx, 12
    call sum
    mov eax, 0xCA0000FE
    out 0xE4, eax
    mov eax, 0x06BA7CDA
    call ini
    mov ebx, 0x36B
    mov esi, 0x35
    mov edi, 0x3A4
    mov ebp, 0x42
    mov edx, 0x42021323
    mov ecx, 0x6353605E
    mov eax, 0xF9EB2E92
    mov al, 0
    out 0x92, al
    mov ecx, [fs:bp+0x7FAF]
    mov [fs:di+0x7C62], ecx
    mov al, 2
    out 0x92, al
    and ax, [es:esi+ebx*8+0xFFFFE473]
    sub edx, eax
    rol edx, 6
    mov al, 0
    out 0x92, al
    mov di, 0x18
    mov cx, 28
    mov eax, [fs:bx+0x7C85]
    rep stosb
    add edx, esi
    rol edx, 13
    add edx, edi
    rol edx, 8
    call sum
    mov eax, 0xCA0000FF
    out 0xE4, eax
    mov eax, 0x51FF5C2B
    call ini
    mov ebx, 0x56
    mov esi, 0x5E
    mov edi, 0x2A0
    mov ebp, 0x17D
    mov edx, 0x8A28A4B0
    mov ecx, 0xD9EBE3FF
    mov eax, 0xDBB11286
    fild qword [es:bp+0xFE84]
    fbstp tword [es:si+0xFFE7]
    push ds
    lds ax, [es:di+0xFD74]
    mov cx, ds
    pop ds
    movzx ecx, cx
    sub edx, ecx
    rol edx, 1
    xor edx, eax
    rol edx, 14
    fild qword [gs:bp+di+0xFBDB]
    fstp qword [es:si+0xFFBC]
    fld qword [es:0x17]
    fstp tword [es:0x1F]
    mov ax, 0
    mov ss, ax
    mov sp, 0x3C
    pushaw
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
    push eax
    push ecx
    pop dword [es:0x13]
    push eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ah, [es:bx+0xFFBA]
    xor edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA000100
    out 0xE4, eax
    mov eax, 0xE38457D7
    call ini
    mov ebx, 0x14
    mov esi, 0x27
    mov edi, 0x18
    mov ebp, 0xE
    mov edx, 0xDBC8DDA3
    mov ecx, 0xABA59BD7
    mov eax, 0x8AF1F944
    mov al, 249
    out 0x92, al
    mov al, 2
    out 0x92, al
    sub word [es:si+0xFFF7], 0x1E
    lock sub dword [es:bx+0xFFFB], 0x66
    mov al, 0
    out 0x92, al
    mov si, 0x3
    mov di, 0x35
    mov cx, 20
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep es movsb
    sub edx, esi
    rol edx, 6
    add edx, edi
    rol edx, 12
    call sum
    mov eax, 0xCA000101
    out 0xE4, eax
    mov eax, 0xFFC291E8
    call ini
    mov ebx, 0x7D
    mov esi, 0x3BB
    mov edi, 0x2A9
    mov ebp, 0x67
    mov edx, 0x993F6188
    mov ecx, 0x387F8A3
    mov eax, 0xA6F5A340
    mov al, 0
    out 0x92, al
    mov byte [es:0x3D], 0x58
    nop
    nop
    nop
    mov al, 254
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push word [gs:ebp+esi*2+0xF81A]
    mov al, 0
    out 0x92, al
    pop word [0xD]
    call Lc35
    jmp short Lc35_
Lc35:
    nop
    ret
Lc35_:
    pushaw
    push dword 0xB93CB4B9
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA000102
    out 0xE4, eax
    mov eax, 0x024417B1
    call ini
    mov ebx, 0x22
    mov esi, 0x7E
    mov edi, 0x3C4
    mov ebp, 0x1D3
    mov edx, 0xBC6E751F
    mov ecx, 0x923E5F7F
    mov eax, 0xADA85D74
    mov al, 0
    out 0x92, al
    push es
    les eax, [es:bx+0xFFF9]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 10
    sub edx, eax
    rol edx, 5
    mov al, 2
    out 0x92, al
    mov ecx, 0x4B
    bts [fs:bp+si+0x7DA8], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 7
    mov al, 249
    out 0x92, al
    sub word [es:bx+di+0xFC50], 0x26
    call sum
    mov eax, 0xCA000103
    out 0xE4, eax
    mov eax, 0x123A1759
    call ini
    mov ebx, 0x3BD
    mov esi, 0x4B
    mov edi, 0x43
    mov ebp, 0x50
    mov edx, 0xB23F5E39
    mov ecx, 0x5E386640
    mov eax, 0x639CC7E1
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    fld qword [fs:bx+0x7C3A]
    fstp qword [es:si+0xFFBC]
    push ds
    lds ax, [bx+0xFC46]
    mov cx, ds
    pop ds
    movzx ecx, cx
    add edx, ecx
    rol edx, 12
    sub edx, eax
    rol edx, 11
    mov [fs:bp+di+0x7F72], ch
    mov [es:0x3], ecx
    mov ax, 0xFF02
    out 0x92, ax
    mov ecx, [es:bp+di+0xFF6F]
    sub edx, ecx
    rol edx, 13
    fild qword [fs:si+0x7FB7]
    mov al, 0
    out 0x92, al
    fistp qword [fs:bp+si+0x7F6D]
    call sum
    mov eax, 0xCA000104
    out 0xE4, eax
    mov eax, 0x99A600FF
    call ini
    mov ebx, 0x79
    mov esi, 0x2B1
    mov edi, 0x45
    mov ebp, 0x3D4
    mov edx, 0x7EEDCC71
    mov ecx, 0x3B12BD51
    mov eax, 0x90F5B3B9
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2F
    cmp eax, ecx
    pushfw
    pop ax
    pushad
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pushad
    call Lc36
    jmp short Lc36_
Lc36:
    ret
Lc36_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:ebp+ebp*8+0xFFFFDD8E], ecx
    mov al, 2
    out 0x92, al
    mov ecx, [es:bx+0xFFC2]
    xor edx, ecx
    rol edx, 5
    mov si, 0x800F
    mov di, 0x20
    fs movsd
    mov [es:bp+0xFC47], al
    push word [fs:ebp+0x7C3C]
    pop cx
    xor edx, ecx
    rol edx, 13
    call sum
    mov eax, 0xCA000105
    out 0xE4, eax
    mov eax, 0xEF3EBD1E
    call ini
    mov ebx, 0x7D
    mov esi, 0x2C1
    mov edi, 0x1F
    mov ebp, 0x216
    mov edx, 0x6780B8B2
    mov ecx, 0xC3E49D81
    mov eax, 0xB90BC608
    mov al, 0
    out 0x92, al
    mov byte [ds:bp+di+0xFDF4], 0x14
    imul eax, [fs:esi+esi*8+0x673F]
    xor edx, eax
    rol edx, 10
    xor cl, [gs:edi+0xFFD8]
    sub edx, ecx
    rol edx, 4
    mov al, 254
    out 0x92, al
    mov [es:bx+0xFF98], ax
    mov al, 2
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x3C
    enter 4, 0
    mov eax, [bp+0]
    leave
    push word [es:0x1C]
    pop cx
    xor edx, ecx
    rol edx, 3
    mov ax, 0xFF00
    out 0x92, ax
    push dword [gs:0xFFF6]
    enter 4, 0
    mov eax, [bp+0]
    leave
    call Lc37
    jmp short Lc37_
Lc37:
    ret
Lc37_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov si, 0x800C
    mov di, 0x1A
    fs cmpsb
    setz al
    xor edx, eax
    rol edx, 3
    mov al, 2
    out 0x92, al
    mov cx, [es:0x1E]
    xor edx, ecx
    rol edx, 7
    mov ecx, 0x50
    btr [es:di+0xFFF3], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 15
    call sum
    mov eax, 0xCA000106
    out 0xE4, eax
    mov eax, 0xD0DFE77C
    call ini
    mov ebx, 0x3CC
    mov esi, 0x38
    mov edi, 0x5E
    mov ebp, 0x79
    mov edx, 0x96F95E91
    mov ecx, 0xEA5F5841
    mov eax, 0xD1C00549
    add eax, [es:bp+di+0xFF44]
    xor edx, eax
    rol edx, 14
    push dword [fs:di+0x7FA6]
    pop eax
    xor edx, eax
    rol edx, 8
    mov al, 0
    out 0x92, al
    push fs
    lfs ax, [es:bp+si+0xFF6B]
    mov cx, fs
    pop fs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 12
    xor edx, eax
    rol edx, 7
    not word [es:0x1A]
    mov al, 0
    out 0x92, al
    mov ch, [gs:bp+si+0xFF4A]
    add edx, ecx
    rol edx, 3
    fild qword [es:0x1E]
    mov al, 2
    out 0x92, al
    fistp qword [es:si+0x1]
    mov di, 0x20
    mov cx, 12
    repne scasw
    setz al
    add edx, eax
    rol edx, 10
    xor edx, ecx
    rol edx, 8
    add edx, edi
    rol edx, 10
    call sum
    mov eax, 0xCA000107
    out 0xE4, eax
    mov eax, 0x29DC84B3
    call ini
    mov ebx, 0x70
    mov esi, 0x3B
    mov edi, 0x6
    mov ebp, 0x69
    mov edx, 0xA41E95D4
    mov ecx, 0x791CA6DB
    mov eax, 0x26221F7C
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    mov ch, [fs:0x8002]
    xor edx, ecx
    rol edx, 2
    mov ax, 0xFF00
    out 0x92, ax
    mov [di+0x20], al
    mov al, [es:bx+0xFFC0]
    sub edx, eax
    rol edx, 8
    mov al, 2
    out 0x92, al
    push word [fs:0x8019]
    pop cx
    add edx, ecx
    rol edx, 14
    add cl, [es:0x8]
    sub edx, ecx
    rol edx, 11
    call sum
    mov eax, 0xCA000108
    out 0xE4, eax
    mov eax, 0x9E9AB88B
    call ini
    mov ebx, 0x2A
    mov esi, 0x105
    mov edi, 0x1C9
    mov ebp, 0x79
    mov edx, 0x81C20FAE
    mov ecx, 0xD693C922
    mov eax, 0x341DBAC6
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    and ecx, [fs:bx+0x7FC8]
    xor edx, ecx
    rol edx, 13
    mov eax, [es:0x20]
    sub edx, eax
    rol edx, 2
    mov al, 0
    out 0x92, al
    fld qword [es:bp+0xFF99]
    fistp qword [gs:edi+0xFE2F]
    imul eax, [es:0x30]
    sub edx, eax
    rol edx, 15
    mov si, 0x31
    mov di, 0x10
    mov cx, 18
    rep es movsb
    call sum
    mov eax, 0xCA000109
    out 0xE4, eax
    mov eax, 0x84F23B4D
    call ini
    mov ebx, 0x3C
    mov esi, 0x37D
    mov edi, 0x5A
    mov ebp, 0x5C
    mov edx, 0x75428F32
    mov ecx, 0xA929F13C
    mov eax, 0xA1D7212
    mov al, 249
    out 0x92, al
    mov ecx, [fs:edi+edi*1+0x7F59]
    sub edx, ecx
    rol edx, 3
    mov al, 2
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x3E
    mov al, 0
    out 0x92, al
    cmp eax, ecx
    pushfd
    mov al, 2
    out 0x92, al
    enter 4, 0
    mov eax, [bp+0]
    leave
    call Lc38
    jmp short Lc38_
Lc38:
    mov eax, ecx
    ret
Lc38_:
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov si, 0x30
    mov di, 0x12
    mov cx, 0
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repne es cmpsb
    setz al
    add edx, eax
    rol edx, 1
    add edx, ecx
    rol edx, 10
    xor edx, esi
    rol edx, 14
    add edx, edi
    rol edx, 13
    lock dec dword [es:0x8]
    call sum
    mov eax, 0xCA00010A
    out 0xE4, eax
    mov eax, 0x3A76C0D9
    call ini
    mov ebx, 0x45
    mov esi, 0x13
    mov edi, 0x1
    mov ebp, 0x1
    mov edx, 0xD38B9F7F
    mov ecx, 0xF7FD6E92
    mov eax, 0xD035FD23
    mov al, 249
    out 0x92, al
    mov [es:bp+0x19], ecx
    xchg [es:bp+0x18], eax
    xor edx, eax
    rol edx, 3
    nop
    nop
    nop
    mov al, 2
    out 0x92, al
    mov eax, [es:ebp+edi*1+0xFFFFFFFE]
    xor edx, eax
    rol edx, 15
    call sum
    mov eax, 0xCA00010B
    out 0xE4, eax
    mov eax, 0xB2803476
    call ini
    mov ebx, 0x70
    mov esi, 0xD
    mov edi, 0x36F
    mov ebp, 0x235
    mov edx, 0xD3CE9844
    mov ecx, 0x53FC2D6E
    mov eax, 0x3765DC33
    mov al, 0
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x801E
    mov al, 2
    out 0x92, al
    pushad
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    pop eax
    push word [0x32]
    pop word [gs:ebx+ebx*8+0xFC0B]
    mov al, 0
    out 0x92, al
    call Lc39
    jmp short Lc39_
Lc39:
    nop
    ret
Lc39_:
    push word 0x70D9
    push ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    not dword [es:0x15]
    mov ecx, [es:bp+di+0xFA77]
    sub edx, ecx
    rol edx, 15
    call sum
    mov eax, 0xCA00010C
    out 0xE4, eax
    mov eax, 0x498B5CB4
    call ini
    mov ebx, 0x310
    mov esi, 0x74
    mov edi, 0x2B1
    mov ebp, 0x52
    mov edx, 0x8001D1B3
    mov ecx, 0x3FE83F07
    mov eax, 0x818DDE36
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    fild dword [es:bx+0xFD01]
    fstp dword [gs:bx+si+0xFC75]
    mov al, 0
    out 0x92, al
    mov si, 0x14
    mov di, 0x26
    mov cx, 5
    rep es movsw
    fld qword [es:0x2C]
    fistp qword [es:di+0xFFE5]
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x25
    mov al, 2
    out 0x92, al
    pushaw
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pushaw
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
    mov al, 0
    out 0x92, al
    mov ecx, 0x33
    btc [es:esi+ebx*8+0xFFFFE7A0], cx
    sbb eax, eax
    sub edx, eax
    rol edx, 10
    mov ax, 0
    mov ss, ax
    mov sp, 0x3C
    push word 0x6D34
    cmp eax, ecx
    pushfw
    enter 4, 0
    mov eax, [bp+0]
    leave
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov cl, [bx+si+0xFCFE]
    add edx, ecx
    rol edx, 11
    call sum
    mov eax, 0xCA00010D
    out 0xE4, eax
    mov eax, 0xD3F2C81B
    call ini
    mov ebx, 0x23
    mov esi, 0xF
    mov edi, 0x40
    mov ebp, 0x29
    mov edx, 0xEF37BDB2
    mov ecx, 0xDD5D05B0
    mov eax, 0x37981FD9
    mov al, 0
    out 0x92, al
    mov ecx, 0x39
    bt [fs:edi+0x7FD2], cx
    sbb eax, eax
    add edx, eax
    rol edx, 11
    mov al, 2
    out 0x92, al
    mov ecx, [es:bx+0xFFDF]
    xor edx, ecx
    rol edx, 14
    mov [es:0x20], eax
    mov eax, [es:bx+di+0xFFB2]
    call sum
    mov eax, 0xCA00010E
    out 0xE4, eax
    mov eax, 0xA9866698
    call ini
    mov ebx, 0x2E2
    mov esi, 0x2F
    mov edi, 0x67
    mov ebp, 0x1A2
    mov edx, 0x51234B5A
    mov ecx, 0x15B05A7C
    mov eax, 0x6A8348A1
    btc dword [fs:di+0x7F8E], 26
    sbb eax, eax
    xor edx, eax
    rol edx, 5
    std
    mov si, 0x7FFF
    mov di, 0x3F
    mov cx, 7
    rep fs movsd
    cld
    mov [es:bp+0xFE60], ch
    push gs
    lgs ax, [ds:bp+di+0xFE53]
    mov cx, gs
    pop gs
    movzx ecx, cx
    sub edx, ecx
    rol edx, 9
    sub edx, eax
    rol edx, 7
    mov ecx, 0xFFFFFFA4
    bts [es:bp+si+0x7E8C], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 15
    mov al, 0
    out 0x92, al
    fnstcw word [es:bx+si+0x7D59]
    call sum
    mov eax, 0xCA00010F
    out 0xE4, eax
    mov eax, 0x7265EABE
    call ini
    mov ebx, 0x18B
    mov esi, 0x26
    mov edi, 0x76
    mov ebp, 0x7D
    mov edx, 0x5F06BBBF
    mov ecx, 0xEDAB890A
    mov eax, 0xCB994DC9
    mov al, 0
    out 0x92, al
    fnstcw word [es:esi+0xFFFFFFE3]
    mov al, 2
    out 0x92, al
    mov si, 0x8015
    mov di, 0x25
    mov cx, 10
    rep fs movsd
    fild dword [0xC]
    fiadd dword [gs:bp+si+0x7F3C]
    fstp tword [es:di+0xFFB3]
    mov cx, [es:bx+di+0xFE37]
    xor edx, ecx
    rol edx, 6
    xchg [ds:ebx+0xFFFFFE95], ecx
    xor edx, ecx
    rol edx, 2
    call sum
    mov eax, 0xCA000110
    out 0xE4, eax
    mov eax, 0x70943B2E
    call ini
    mov ebx, 0x3EE
    mov esi, 0xC
    mov edi, 0x4E
    mov ebp, 0x42
    mov edx, 0x56B9D281
    mov ecx, 0xF0EA8B49
    mov eax, 0xFB19BB8E
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    cmp word [es:si+0x9], 0x65B3
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 14
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x800A
    push eax
    push eax
    mov ax, 0xFF00
    out 0x92, ax
    cmp eax, ecx
    pushfw
    call Lc40
    jmp short Lc40_
Lc40:
    nop
    ret
Lc40_:
    push word 0xCEB5
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:di+0xFFB4], eax
    mov al, 2
    out 0x92, al
    or eax, eax
    setnz byte [es:ebp+ebx*1+0xFFFFFBE4]
    imul eax, [es:edi+esi*4+0xFFFFFFC8]
    add edx, eax
    rol edx, 8
    call sum
    mov eax, 0xCA000111
    out 0xE4, eax
    mov eax, 0x024FABA0
    call ini
    mov ebx, 0x6F
    mov esi, 0x267
    mov edi, 0x59
    mov ebp, 0x2E7
    mov edx, 0xB30825B9
    mov ecx, 0xA16035EE
    mov eax, 0x6083BCDF
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8005
    enter 4, 0
    mov eax, [bp+0]
    leave
    call Lc41
    jmp short Lc41_
Lc41:
    mov eax, ecx
    ret
Lc41_:
    call Lc42
    jmp short Lc42_
Lc42:
    mov eax, ecx
    ret
Lc42_:
    push word [gs:bx+0xFF86]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    fild qword [gs:edi+0xFF9C]
    mov al, 0
    out 0x92, al
    fstp dword [gs:di+0xFFA3]
    mov al, 2
    out 0x92, al
    mov [es:0xA], ch
    sub eax, [es:0x1C]
    sub edx, eax
    rol edx, 1
    mov al, 0
    out 0x92, al
    mov [fs:bx+di+0x7F3C], cx
    push word [fs:bx+0x7F94]
    pop word [ds:bp+di+0xFCE4]
    mov al, 2
    out 0x92, al
    std
    mov si, 0x8037
    mov di, 0x49
    mov cx, 15
    rep fs movsw
    xor edx, esi
    rol edx, 6
    xor edx, edi
    rol edx, 7
    cld
    and dword [es:0x4A], ecx
    call sum
    mov eax, 0xCA000112
    out 0xE4, eax
    mov eax, 0x2D643913
    call ini
    mov ebx, 0x3BA
    mov esi, 0x7D
    mov edi, 0x21
    mov ebp, 0x293
    mov edx, 0x43171D50
    mov ecx, 0xA8EBE93
    mov eax, 0x53D48B6A
    mov [si+0xFF98], cx
    mov al, 0
    out 0x92, al
    push word [es:ebp+0xFFFFFDB7]
    pop cx
    sub edx, ecx
    rol edx, 5
    mov al, 2
    out 0x92, al
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8011
    push cx
    cmp eax, ecx
    pushfw
    pop ax
    mov al, 0
    out 0x92, al
    pop ax
    sub edx, eax
    rol edx, 6
    call Lc43
    jmp short Lc43_
Lc43:
    ret
Lc43_:
    mov al, 2
    out 0x92, al
    push word 0x48A7
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    nop
    call sum
    mov eax, 0xCA000113
    out 0xE4, eax
    mov eax, 0x408F00AF
    call ini
    mov ebx, 0x61
    mov esi, 0x19D
    mov edi, 0x3D
    mov ebp, 0x7
    mov edx, 0xD0771FE
    mov ecx, 0x65CF3360
    mov eax, 0x46E0C38D
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    fild word [bx+si+0xFE23]
    fistp qword [es:di+0xFFDB]
    mov al, 0
    out 0x92, al
    sar dword [es:esi+0xFFFFFE83], 5
    mov di, 0xE
    mov cx, 9
    mov eax, [fs:bx+di+0x7FA6]
    rep stosd
    mov cl, [es:bp+0xC]
    sub edx, ecx
    rol edx, 7
    and eax, [es:si+0xFE82]
    sub edx, eax
    rol edx, 12
    mov [es:ebx+esi*8+0xFFFFF2D5], ecx
    call sum
    mov eax, 0xCA000114
    out 0xE4, eax
    mov eax, 0xB5B49324
    call ini
    mov ebx, 0x55
    mov esi, 0x21
    mov edi, 0x44
    mov ebp, 0x9
    mov edx, 0x78B331E2
    mov ecx, 0x3CFF018E
    mov eax, 0xFD4FE095
    sub eax, [es:di+0xFFD6]
    sub edx, eax
    rol edx, 3
    mov [0x7], ecx
    mov al, 2
    out 0x92, al
    push word [fs:ebp+0x7FF7]
    pop word [es:bx+si+0xFF8C]
    call sum
    mov eax, 0xCA000115
    out 0xE4, eax
    mov eax, 0x1F1F6E76
    call ini
    mov ebx, 0x337
    mov esi, 0x2A
    mov edi, 0x3CC
    mov ebp, 0x7C
    mov edx, 0x4ADF35ED
    mov ecx, 0xB4B2F675
    mov eax, 0xBDF9BB
    mov al, 0
    out 0x92, al
    mov ecx, [bx+0xFCD2]
    add edx, ecx
    rol edx, 10
    mov si, 0x8000
    mov di, 0x20
    mov cx, 35
    repe fs cmpsb
    setz al
    add edx, eax
    rol edx, 15
    add edx, ecx
    rol edx, 5
    xor edx, esi
    rol edx, 3
    xor edx, edi
    rol edx, 6
    std
    mov si, 0xFFFC
    mov di, 0x19
    mov cx, 2
    rep gs movsw
    cld
    mov al, 2
    out 0x92, al
    test [es:ebp+0xFFFFFF9E], ecx
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 12
    lock xadd [es:bx+si+0xFCED], ax
    xor edx, eax
    rol edx, 7
    mov ecx, 0x23
    btc [es:si+0xF], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 4
    call sum
    mov eax, 0xCA000116
    out 0xE4, eax
    mov eax, 0xF96C6591
    call ini
    mov ebx, 0x25
    mov esi, 0x74
    mov edi, 0x348
    mov ebp, 0x9
    mov edx, 0x3FA64D66
    mov ecx, 0xBF90ACED
    mov eax, 0x9DD5495E
    push word [es:bx+si+0xFF71]
    pop word [es:esi+0xFFFFFF8F]
    mov al, 0
    out 0x92, al
    nop
    mov al, 2
    out 0x92, al
    add ch, [es:si+0xFF9A]
    xor edx, ecx
    rol edx, 1
    mov ax, [fs:bx+si+0x7F69]
    sub edx, eax
    rol edx, 2
    mov si, 0x26
    mov di, 0x2E
    movsd
    call sum
    mov eax, 0xCA000117
    out 0xE4, eax
    mov eax, 0x10A4B00D
    call ini
    mov ebx, 0x160
    mov esi, 0x6B
    mov edi, 0x43
    mov ebp, 0x48
    mov edx, 0xDEC368CC
    mov ecx, 0xD7F07AC0
    mov eax, 0x2AB71C42
    mov al, 0
    out 0x92, al
    mov ax, 0xFF00
    out 0x92, ax
    push word [es:0x2F]
    pop ax
    add edx, eax
    rol edx, 6
    fild qword [es:bx+di+0xFE74]
    fistp qword [es:di+0xFFDB]
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2E
    enter 4, 0
    mov eax, [bp+0]
    leave
    call Lc44
    jmp short Lc44_
Lc44:
    nop
    ret
Lc44_:
    push cx
    pop word [es:bp+si+0xFF4F]
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    std
    mov di, 0xB
    mov cx, 0
    rep stosd
    xor edx, esi
    rol edx, 1
    xor edx, edi
    rol edx, 11
    cld
    btr word [es:bp+di+0xFFBC], 9
    sbb eax, eax
    add edx, eax
    rol edx, 9
    mov al, 0
    out 0x92, al
    jmp short $+2
    fild word [es:ebp+0xFFFFFFC3]
    fistp qword [si+0xFFA7]
    cmp byte [bx+0xFED9], 0x7B
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 7
    call sum
    mov eax, 0xCA000118
    out 0xE4, eax
    mov eax, 0x1E3722AC
    call ini
    mov ebx, 0x2F
    mov esi, 0x7F
    mov edi, 0x25
    mov ebp, 0x154
    mov edx, 0xB5AB4FD6
    mov ecx, 0x971440C4
    mov eax, 0xE7402E14
    mov al, 0
    out 0x92, al
    push ds
    lds ax, [fs:0x7FF7]
    mov cx, ds
    pop ds
    movzx ecx, cx
    sub edx, ecx
    rol edx, 5
    sub edx, eax
    rol edx, 6
    rol dword [es:bx+si+0xFF75], 1
    mov al, 2
    out 0x92, al
    fld qword [fs:esi+ebp*2+0x7CCE]
    fistp qword [es:bp+di+0xFEB7]
    mov al, 0
    out 0x92, al
    mov ax, [es:bp+0xFEB8]
    xor edx, eax
    rol edx, 6
    mov [es:bx+0x11], ax
    call sum
    mov eax, 0xCA000119
    out 0xE4, eax
    mov eax, 0x8E1EDE3A
    call ini
    mov ebx, 0x36
    mov esi, 0x3AA
    mov edi, 0x75
    mov ebp, 0x7E
    mov edx, 0x18FB2BD0
    mov ecx, 0xF8196247
    mov eax, 0x71C7310E
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFF94], eax
    mov [0x20], cx
    mov al, 2
    out 0x92, al
    or ax, [es:ebx+esi*4+0xFFFFF16D]
    sub edx, eax
    rol edx, 14
    lock sub word [es:si+0xFC69], 0x63
    mov [ds:bp+si+0xFBF9], ch
    mov [bx+di+0xFF71], ecx
    call sum
    mov eax, 0xCA00011A
    out 0xE4, eax
    mov eax, 0x1FDD2D6D
    call ini
    mov ebx, 0x5D
    mov esi, 0x34
    mov edi, 0x2
    mov ebp, 0x38
    mov edx, 0xA2AB1CB1
    mov ecx, 0x5774F499
    mov eax, 0x188AF8A2
    mov al, 0
    out 0x92, al
    mov [es:0xB], cx
    mov si, 0x8025
    mov di, 0x10
    mov cx, 4
    repne fs cmpsd
    setz al
    add edx, eax
    rol edx, 1
    sub edx, ecx
    rol edx, 3
    xor edx, esi
    rol edx, 7
    add edx, edi
    rol edx, 4
    std
    mov di, 0x11
    mov cx, 3
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosb
    cld
    mov si, 0x13
    mov di, 0xF
    mov cx, 5
    rep movsd
    mov al, 2
    out 0x92, al
    push dword [es:bx+0xFFBD]
    pop dword [fs:bp+0x7FC8]
    call sum
    mov eax, 0xCA00011B
    out 0xE4, eax
    mov eax, 0x97AE1F66
    call ini
    mov ebx, 0x6D
    mov esi, 0x6A
    mov edi, 0x10
    mov ebp, 0x113
    mov edx, 0xE5F47683
    mov ecx, 0xC00E87BA
    mov eax, 0xD6ACB8E7
    mov al, 0
    out 0x92, al
    shld [es:esi+0xFFFFFFAA], cx, 15
    xor ecx, [es:0x1E]
    sub edx, ecx
    rol edx, 7
    push dword [es:0x3]
    pop dword [es:esi+edi*1+0xFFFFFF91]
    call sum
    mov eax, 0xCA00011C
    out 0xE4, eax
    mov eax, 0xA318DBA0
    call ini
    mov ebx, 0x31F
    mov esi, 0x15
    mov edi, 0x25D
    mov ebp, 0x27
    mov edx, 0x31FA48B9
    mov ecx, 0x27E61313
    mov eax, 0xA129D519
    mov al, 0
    out 0x92, al
    mov ecx, [fs:bp+si+0x7FC0]
    add edx, ecx
    rol edx, 8
    jmp short $+2
    fld qword [gs:bp+di+0xFD6D]
    mov al, 2
    out 0x92, al
    fistp qword [es:bx+0xFCED]
    call sum
    mov eax, 0xCA00011D
    out 0xE4, eax
    mov eax, 0x2C69FD9A
    call ini
    mov ebx, 0x4A
    mov esi, 0x25D
    mov edi, 0x6C
    mov ebp, 0x130
    mov edx, 0x6198E614
    mov ecx, 0x1EA91FB9
    mov eax, 0xE9E52029
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    std
    mov di, 0x2B
    mov cx, 7
    repne scasw
    setz al
    sub edx, eax
    rol edx, 13
    sub edx, ecx
    rol edx, 4
    add edx, edi
    rol edx, 15
    cld
    mov ecx, [es:bp+0xFEDB]
    add edx, ecx
    rol edx, 1
    sub eax, [gs:bx+si+0xFD4F]
    add edx, eax
    rol edx, 10
    xchg [es:bp+0xFEEC], eax
    add edx, eax
    rol edx, 3
    call sum
    mov eax, 0xCA00011E
    out 0xE4, eax
    mov eax, 0x4A945491
    call ini
    mov ebx, 0x1EA
    mov esi, 0x1E
    mov edi, 0x79
    mov ebp, 0x2E2
    mov edx, 0x165D40F2
    mov ecx, 0xEE3DABED
    mov eax, 0x951CB0B1
    mov al, 0
    out 0x92, al
    mov ah, [es:0x26]
    mov al, 254
    out 0x92, al
    xchg [es:si+0x24], ecx
    xor edx, ecx
    rol edx, 1
    mov al, 249
    out 0x92, al
    mov ecx, 0x46
    bts [ds:edi+esi*4+0xFFFFFF40], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 13
    mov ax, 0xFF02
    out 0x92, ax
    mov si, 0x12
    mov cx, 9
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep lodsd
    add edx, eax
    rol edx, 15
    mov al, 0
    out 0x92, al
    mov [bx+si+0xFE17], ah
    mov al, 2
    out 0x92, al
    mov [es:bp+0xFD3B], ax
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x801C
    enter 4, 0
    mov eax, [bp+0]
    leave
    push ax
    push dword 0x603E0CFC
    cmp eax, ecx
    pushfw
    push ax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00011F
    out 0xE4, eax
    mov eax, 0xD7769E1C
    call ini
    mov ebx, 0x39
    mov esi, 0x5F
    mov edi, 0x192
    mov ebp, 0x164
    mov edx, 0xC18BAA84
    mov ecx, 0x601C6724
    mov eax, 0x48780FF2
    mov al, 0
    out 0x92, al
    mov ax, [es:si+0xFFBC]
    sub edx, eax
    rol edx, 14
    fild qword [es:di+0xFE71]
    fistp qword [es:bp+0xFEA3]
    cmp ch, [fs:si+0x7FB0]
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 4
    mov si, 0xFFFC
    mov di, 0x9
    gs movsb
    fild qword [di+0x11]
    fbstp tword [es:si+0x16]
    call sum
    mov eax, 0xCA000120
    out 0xE4, eax
    mov eax, 0xA587889F
    call ini
    mov ebx, 0x7B
    mov esi, 0x367
    mov edi, 0x4
    mov ebp, 0x3F
    mov edx, 0x1535D68C
    mov ecx, 0x7519DDCF
    mov eax, 0x8A5434A9
    mov al, 0
    out 0x92, al
    mov di, 0x11
    mov cx, 8
    mov eax, [es:0x1E]
    rep stosb
    mov si, 0x11
    mov cx, 14
    rep es lodsb
    xor edx, eax
    rol edx, 6
    mov al, 2
    out 0x92, al
    mov [ds:bp+si+0xFFBC], eax
    inc byte [es:bx+si+0xFF80]
    mov al, 2
    out 0x92, al
    imul ecx, [0x27]
    sub edx, ecx
    rol edx, 9
    call sum
    mov eax, 0xCA000121
    out 0xE4, eax
    mov eax, 0xBE7FE785
    call ini
    mov ebx, 0xA4
    mov esi, 0x42
    mov edi, 0x4
    mov ebp, 0xE
    mov edx, 0xAF0636F
    mov ecx, 0x6E05FA76
    mov eax, 0x6905E372
    mov al, 0
    out 0x92, al
    cmp dword [ds:ebx+0xFFFFFF5D], 0xFB03204D
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 13
    mov al, 2
    out 0x92, al
    mov di, 0x10
    scasd
    setz al
    sub edx, eax
    rol edx, 3
    cmp dword [es:di+0xFFFC], 0x8D3AF68D
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 12
    mov [es:bx+si+0xFF2C], ecx
    mov al, 0
    out 0x92, al
    push word [ds:edi+0xFFFFFFF1]
    pop cx
    sub edx, ecx
    rol edx, 9
    mov al, 2
    out 0x92, al
    or eax, eax
    sets byte [es:bx+0xFF71]
    cmp ecx, [es:0x13]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 10
    call sum
    mov eax, 0xCA000122
    out 0xE4, eax
    mov eax, 0xA3C37B2F
    call ini
    mov ebx, 0x22
    mov esi, 0x3E
    mov edi, 0x301
    mov ebp, 0x44
    mov edx, 0xA1CD19DF
    mov ecx, 0x90EA48
    mov eax, 0xE90ED0BB
    mov al, 0
    out 0x92, al
    and ecx, [es:si+0xFFC9]
    add edx, ecx
    rol edx, 13
    mov al, 2
    out 0x92, al
    ror word [fs:0x7FFC], 1
    mov si, 0x7FD7
    mov di, 0x0
    mov cx, 25
    rep fs movsb
    mov ax, 0xFF00
    out 0x92, ax
    xchg [gs:0xFFF8], ecx
    add edx, ecx
    rol edx, 7
    call sum
    mov eax, 0xCA000123
    out 0xE4, eax
    mov eax, 0x52652513
    call ini
    mov ebx, 0xAF
    mov esi, 0x3C
    mov edi, 0x2C7
    mov ebp, 0x28
    mov edx, 0x48962FEA
    mov ecx, 0xBE736997
    mov eax, 0x130A0C7C
    mov al, 0
    out 0x92, al
    push word [fs:bx+di+0x7C96]
    pop word [es:0x1D]
    std
    mov si, 0x7FFE
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    fs lodsd
    add edx, eax
    rol edx, 5
    add edx, esi
    rol edx, 7
    xor edx, edi
    rol edx, 13
    cld
    mov al, 0
    out 0x92, al
    add dword [ds:esi+ebp*4+0xFFFF7F81], 0x3C
    fld qword [es:0x1F]
    fstp qword [fs:0x7FFC]
    mov al, 2
    out 0x92, al
    mov di, 0x24
    mov cx, 25
    mov eax, [fs:0x8039]
    repne scasb
    setz al
    xor edx, eax
    rol edx, 4
    add edx, ecx
    rol edx, 4
    add edx, edi
    rol edx, 10
    mov di, 0xF
    mov cx, 26
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosb
    call sum
    mov eax, 0xCA000124
    out 0xE4, eax
    mov eax, 0xD9B28D23
    call ini
    mov ebx, 0x43
    mov esi, 0x3FB
    mov edi, 0x13
    mov ebp, 0x0
    mov edx, 0x9C328CC9
    mov ecx, 0xC4D530DC
    mov eax, 0x62480822
    mov al, 0
    out 0x92, al
    mov [es:0x15], cx
    mov [es:si+0xFC16], eax
    mov al, 2
    out 0x92, al
    push fs
    lfs eax, [es:0x18]
    mov cx, fs
    pop fs
    movzx ecx, cx
    add edx, ecx
    rol edx, 2
    xor edx, eax
    rol edx, 6
    mov [fs:0x8003], ax
    mov al, 0
    out 0x92, al
    movzx eax, word [es:si+0xFC15]
    sub edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    pushaw
    mov al, 0
    out 0x92, al
    push ecx
    push ecx
    pop dword [es:ebp+0x9]
    cmp eax, ecx
    pushfw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov al, 2
    out 0x92, al
    jmp short $+2
    call sum
    mov eax, 0xCA000125
    out 0xE4, eax
    mov eax, 0xD9B0E905
    call ini
    mov ebx, 0x279
    mov esi, 0xD6
    mov edi, 0x2
    mov ebp, 0x4D
    mov edx, 0xA585FB41
    mov ecx, 0x16EB83C8
    mov eax, 0xE70CB577
    mov al, 0
    out 0x92, al
    mov al, 0
    out 0x92, al
    mov dword [fs:bp+0x7FC1], 0x580A2E7F
    jmp short $+2
    mov al, 2
    out 0x92, al
    sub eax, [es:di+0x17]
    sub edx, eax
    rol edx, 13
    call sum
    mov eax, 0xCA000126
    out 0xE4, eax
    mov eax, 0xA51D2E1B
    call ini
    mov ebx, 0x20
    mov esi, 0x314
    mov edi, 0x0
    mov ebp, 0x4E
    mov edx, 0x85F7C983
    mov ecx, 0xA85399D
    mov eax, 0x1DBDD9F7
    mov al, 0
    out 0x92, al
    std
    mov si, 0x8004
    mov di, 0x3F
    mov cx, 10
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep fs movsd
    cld
    nop
    dec dword [es:bp+0xFFB6]
    mov ecx, [fs:0x801A]
    sub edx, ecx
    rol edx, 14
    call sum
    mov eax, 0xCA000127
    out 0xE4, eax
    mov eax, 0x851A882E
    call ini
    mov ebx, 0x77
    mov esi, 0x69
    mov edi, 0x65
    mov ebp, 0x58
    mov edx, 0xDB72BC8E
    mov ecx, 0x8706D01E
    mov eax, 0xD175AFD2
    mov al, 0
    out 0x92, al
    mov [gs:0xFFF8], eax
    cmp byte [es:0xE], 0x47
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 6
    mov al, 2
    out 0x92, al
    or cx, [fs:bp+0x7FA6]
    xor edx, ecx
    rol edx, 14
    mov dword [gs:edi+esi*8+0xFC46], 0xF0FE3CA9
    mov al, 0
    out 0x92, al
    mov word [es:0x5], 0xC522
    xchg [si+0xFFC0], al
    xor edx, eax
    rol edx, 9
    call sum
    mov eax, 0xCA000128
    out 0xE4, eax
    mov eax, 0x148A39EF
    call ini
    mov ebx, 0x104
    mov esi, 0x23
    mov edi, 0x37C
    mov ebp, 0x79
    mov edx, 0x9EE07E1F
    mov ecx, 0xC63B3B50
    mov eax, 0xC05A11E5
    mov al, 0
    out 0x92, al
    imul ecx, [es:si+0xFFF4]
    add edx, ecx
    rol edx, 8
    mov [es:si+0xFFFA], ax
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x801E
    mov al, 2
    out 0x92, al
    call Lc45
    jmp short Lc45_
Lc45:
    nop
    ret
Lc45_:
    cmp eax, ecx
    pushfd
    mov al, 0
    out 0x92, al
    pop eax
    cmp eax, ecx
    pushfd
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    add byte [es:bx+0xFEFD], ch
    mov al, 0
    out 0x92, al
    or eax, [es:di+0xFC94]
    xor edx, eax
    rol edx, 11
    mov si, 0xFFC6
    mov di, 0x9
    mov cx, 9
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep gs movsd
    add edx, esi
    rol edx, 7
    sub edx, edi
    rol edx, 1
    mov ax, 0xFF00
    out 0x92, ax
    mov si, 0x7FC7
    mov di, 0xD
    mov cx, 6
    rep fs movsd
    fnstcw word [es:0x15]
    call sum
    mov eax, 0xCA000129
    out 0xE4, eax
    mov eax, 0x2359C35B
    call ini
    mov ebx, 0x5A
    mov esi, 0x108
    mov edi, 0x2E7
    mov ebp, 0x16
    mov edx, 0xF2EDA62E
    mov ecx, 0xFEC1ABDF
    mov eax, 0x2746894C
    mov al, 0
    out 0x92, al
    fild qword [es:bx+0xFFD2]
    fstp tword [es:bx+0xFFE1]
    fild qword [es:esi+edi*4+0xFFFFF371]
    fistp qword [es:bx+si+0xFEA6]
    mov ax, 0xFF02
    out 0x92, ax
    push word [es:ebx+ebx*4+0xFFFFFE47]
    pop word [es:esi+ebp*2+0xFFFFFEDB]
    mov al, 2
    out 0x92, al
    push es
    les ax, [es:ebx+edi*1+0xFFFFFCD2]
    mov cx, es
    pop es
    movzx ecx, cx
    add edx, ecx
    rol edx, 8
    xor edx, eax
    rol edx, 12
    mov al, 2
    out 0x92, al
    mov al, [es:esi+esi*4+0xFFFFFB05]
    xor edx, eax
    rol edx, 9
    cmp cx, [ds:bp+si+0xFF1E]
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 4
    mov al, 249
    out 0x92, al
    mov ecx, [gs:bx+si+0xFE90]
    xor edx, ecx
    rol edx, 7
    mov al, 254
    out 0x92, al
    mov di, 0x3
    mov cx, 2
    mov eax, [es:bp+di+0xFFE8]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    rep stosd
    call sum
    mov eax, 0xCA00012A
    out 0xE4, eax
    mov eax, 0xB0127239
    call ini
    mov ebx, 0xD8
    mov esi, 0x35
    mov edi, 0x10
    mov ebp, 0x69
    mov edx, 0x41F4AF9A
    mov ecx, 0x11FFA3A
    mov eax, 0x145DB767
    movzx eax, word [fs:bp+si+0x7F62]
    xor edx, eax
    rol edx, 14
    mov [fs:di+0x7FF0], eax
    mov al, 0
    out 0x92, al
    mov [es:bp+di+0xFF98], eax
    call sum
    mov eax, 0xCA00012B
    out 0xE4, eax
    mov eax, 0xAA0488D4
    call ini
    mov ebx, 0x2A
    mov esi, 0x2AC
    mov edi, 0x128
    mov ebp, 0x41
    mov edx, 0xB77C17E3
    mov ecx, 0x74C353F9
    mov eax, 0x758B60DA
    mov al, 0
    out 0x92, al
    or dword [fs:bp+0x7FCE], 0x47
    mov cx, [fs:bp+di+0x7ECF]
    sub edx, ecx
    rol edx, 8
    or eax, eax
    setnz byte [es:bp+si+0xFD28]
    mov ax, [es:edi+0xFFFFFEEA]
    mov [es:edi+ebx*2+0xFFFFFE8A], cx
    mov si, 0x22
    mov di, 0x1E
    mov cx, 23
    rep es movsb
    sub edx, esi
    rol edx, 5
    xor edx, edi
    rol edx, 5
    fild dword [ds:esi+edi*4+0xFFFFFF03]
    fiadd dword [es:esi+ebp*4+0xFFFFFEDD]
    mov al, 2
    out 0x92, al
    fbstp tword [es:bp+si+0xFF91]
    mov [es:si+0xFFCC], ax
    call sum
    mov eax, 0xCA00012C
    out 0xE4, eax
    mov eax, 0xE4BEC103
    call ini
    mov ebx, 0x78
    mov esi, 0x23
    mov edi, 0x54
    mov ebp, 0x3D
    mov edx, 0xC0079227
    mov ecx, 0x37E3E455
    mov eax, 0x25BB5001
    mov [fs:bp+si+0x7FAA], ax
    mov [es:esi+edi*1+0xFFFFFFA7], eax
    mov al, 0
    out 0x92, al
    fild dword [es:si+0xFFF4]
    mov al, 2
    out 0x92, al
    fistp qword [fs:bp+si+0x7FAA]
    mov ax, 0xFF00
    out 0x92, ax
    mov ecx, [fs:0x7FFE]
    xor edx, ecx
    rol edx, 9
    mov ax, 0xFF02
    out 0x92, ax
    mov [es:edi+0xFFFFFFC9], cx
    call sum
    mov eax, 0xCA00012D
    out 0xE4, eax
    mov eax, 0xF48A23B1
    call ini
    mov ebx, 0x6E
    mov esi, 0x12
    mov edi, 0x3A
    mov ebp, 0xBA
    mov edx, 0xC2F1FF73
    mov ecx, 0x6784D4E1
    mov eax, 0xBF67B09C
    mov ecx, 0x70
    bts [es:bp+si+0xFF3C], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 11
    mov al, 0
    out 0x92, al
    mov ecx, 0xB0
    bt [fs:0x7FF7], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 3
    neg byte [fs:bp+si+0x7F43]
    mov al, 2
    out 0x92, al
    push dword [bx+0xFFC3]
    pop ecx
    sub edx, ecx
    rol edx, 11
    call sum
    mov eax, 0xCA00012E
    out 0xE4, eax
    mov eax, 0xF472D516
    call ini
    mov ebx, 0x6F
    mov esi, 0x75
    mov edi, 0x2D
    mov ebp, 0x139
    mov edx, 0x518DEF66
    mov ecx, 0xA04C25E1
    mov eax, 0xE2C7B228
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    push dword [gs:bx+0xFF8A]
    pop ecx
    xor edx, ecx
    rol edx, 7
    mov al, 0
    out 0x92, al
    mov [es:0x15], eax
    test [es:bx+si+0xFF28], cx
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 12
    call sum
    mov eax, 0xCA00012F
    out 0xE4, eax
    mov eax, 0x2FE781CC
    call ini
    mov ebx, 0x3F
    mov esi, 0x2
    mov edi, 0x30B
    mov ebp, 0x44
    mov edx, 0x34B89521
    mov ecx, 0xC5F81E98
    mov eax, 0xC19DD9F6
    mov ax, 0xFF00
    out 0x92, ax
    mov al, 2
    out 0x92, al
    mov [es:bx+si+0xFFDF], eax
    mov al, 0
    out 0x92, al
    mov ax, [di+0xFD1C]
    xor edx, eax
    rol edx, 3
    mov ecx, [ds:ebx+0xFFFFFFFD]
    xor edx, ecx
    rol edx, 7
    call sum
    mov eax, 0xCA000130
    out 0xE4, eax
    mov eax, 0x0FDF9BD4
    call ini
    mov ebx, 0x44
    mov esi, 0x37
    mov edi, 0x7F
    mov ebp, 0x3B
    mov edx, 0x4EA7E16C
    mov ecx, 0xE900D51D
    mov eax, 0x4E6BDCA6
    mov ax, 0xFF00
    out 0x92, ax
    nop
    nop
    fild qword [es:di+0xFF8C]
    mov al, 2
    out 0x92, al
    fbstp tword [es:0x1D]
    mov ecx, [es:bx+di+0xFF5B]
    push ds
    lds ax, [es:bp+di+0xFF8C]
    mov cx, ds
    pop ds
    movzx ecx, cx
    xor edx, ecx
    rol edx, 3
    sub edx, eax
    rol edx, 2
    mov al, 0
    out 0x92, al
    movzx eax, word [si+0xFFE5]
    sub edx, eax
    rol edx, 11
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push ecx
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x800D
    pushad
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    pop ecx
    cmp eax, ecx
    pushfd
    mov al, 254
    out 0x92, al
    pop ecx
    enter 4, 0
    mov eax, [bp+0]
    leave
    mov al, 0
    out 0x92, al
    enter 4, 0
    mov eax, [bp+0]
    leave
    push word [0x1E]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    sub eax, [ds:bp+0xFFCB]
    xor edx, eax
    rol edx, 13
    call sum
    mov eax, 0xCA000131
    out 0xE4, eax
    mov eax, 0xB6042E15
    call ini
    mov ebx, 0x384
    mov esi, 0x6D
    mov edi, 0x6A
    mov ebp, 0x387
    mov edx, 0x62B43E89
    mov ecx, 0x44A2215F
    mov eax, 0x2BE94C1B
    mov ax, 0xFF00
    out 0x92, ax
    mov ecx, 0xFFFFFFD5
    bts [fs:0x7FFA], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 9
    lock and word [es:bp+si+0xFC0F], 0x43
    mov [gs:di+0xFF8C], al
    mov ax, 0
    mov ss, ax
    mov sp, 0x38
    push dword 0x8ABB475F
    push cx
    pop ax
    sub edx, eax
    rol edx, 1
    push cx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ecx, 0x58
    bt [es:0x18], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 10
    call sum
    mov eax, 0xCA000132
    out 0xE4, eax
    mov eax, 0x9613940A
    call ini
    mov ebx, 0x72
    mov esi, 0x107
    mov edi, 0x3E
    mov ebp, 0x7B
    mov edx, 0xEC735943
    mov ecx, 0x513FF3FB
    mov eax, 0x2B2B7095
    mov al, 2
    out 0x92, al
    movsx eax, word [ds:bp+0xFFA8]
    xor edx, eax
    rol edx, 5
    add ah, [es:bp+0xFFB1]
    xor edx, eax
    rol edx, 2
    mov ecx, 0x4E
    bts [fs:bx+0x7F93], ecx
    sbb eax, eax
    xor edx, eax
    rol edx, 3
    mov ax, 0xFF02
    out 0x92, ax
    fild qword [fs:bp+0x7F8D]
    fistp qword [es:bx+di+0xFF63]
    mov ax, 0xFF00
    out 0x92, ax
    mov cl, [si+0xFF23]
    xor edx, ecx
    rol edx, 7
    mov al, 254
    out 0x92, al
    lock add dword [ds:esi+0xFFFFFF1D], eax
    mov al, 2
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    pushaw
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    pop cx
    push word [es:di+0xFFE3]
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov ecx, [fs:di+0x7FB4]
    xor edx, ecx
    rol edx, 10
    call sum
    mov eax, 0xCA000133
    out 0xE4, eax
    mov eax, 0xF0B31AD6
    call ini
    mov ebx, 0x6E
    mov esi, 0x3
    mov edi, 0x251
    mov ebp, 0x22
    mov edx, 0x717C689A
    mov ecx, 0x37A3AA4C
    mov eax, 0xB45AF3ED
    mov ax, 0xFF00
    out 0x92, ax
    or dword [es:0x15], ecx
    mov ecx, [es:bx+si+0xFF95]
    sub edx, ecx
    rol edx, 6
    mov ax, 0xFF02
    out 0x92, ax
    mov [es:0x1A], eax
    mov ecx, 0x3E
    bts [es:bx+si+0xFF9B], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 11
    mov al, 254
    out 0x92, al
    mov di, 0x11
    mov cx, 3
    mov eax, [es:ebx+0xFFFFFFA6]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repe scasw
    setz al
    xor edx, eax
    rol edx, 15
    xor edx, ecx
    rol edx, 13
    xor edx, edi
    rol edx, 5
    nop
    nop
    cmp ah, [es:bp+0xFFF6]
    sbb ecx, ecx
    setz cl
    sub edx, ecx
    rol edx, 1
    imul ecx, [fs:0x8009]
    sub edx, ecx
    rol edx, 8
    call sum
    mov eax, 0xCA000134
    out 0xE4, eax
    mov eax, 0x9CDE8C68
    call ini
    mov ebx, 0x72
    mov esi, 0x62
    mov edi, 0xF
    mov ebp, 0x10
    mov edx, 0x2703B2A2
    mov ecx, 0x886C55F9
    mov eax, 0xC71F7FF7
    mov al, 0
    out 0x92, al
    fild qword [es:bx+0xFFAE]
    mov al, 2
    out 0x92, al
    fstp dword [fs:si+0x7F9E]
    fld qword [es:bp+si+0xFF9A]
    fistp qword [bx+0xFFC2]
    mov al, 0
    out 0x92, al
    mov [bx+di+0xFFA7], eax
    call sum
    mov eax, 0xCA000135
    out 0xE4, eax
    mov eax, 0x18D9248C
    call ini
    mov ebx, 0x3E6
    mov esi, 0x5B
    mov edi, 0x7B
    mov ebp, 0x3E
    mov edx, 0xD7865800
    mov ecx, 0x49AD8511
    mov eax, 0xDF3F8E4F
    mov [es:bx+si+0xFBDA], ecx
    xor ah, [es:di+0xFF97]
    add edx, eax
    rol edx, 6
    nop
    nop
    nop
    call sum
    mov eax, 0xCA000136
    out 0xE4, eax
    mov eax, 0xED76725E
    call ini
    mov ebx, 0xB
    mov esi, 0x74
    mov edi, 0x6D
    mov ebp, 0xD5
    mov edx, 0x9976777E
    mov ecx, 0x6C294491
    mov eax, 0xE3A2D71D
    mov ax, 0
    mov ss, ax
    mov sp, 0x40
    enter 4, 0
    mov eax, [bp+0]
    leave
    enter 4, 0
    mov eax, [bp+0]
    leave
    push dword 0x9FF3A946
    cmp eax, ecx
    pushfw
    push word [es:bx+di+0xFFA2]
    pop word [fs:ebp+edi*2+0x7E5F]
    push eax
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov si, 0xFFD7
    mov di, 0xF
    mov cx, 10
    rep gs movsd
    xor ecx, [es:ebx+ebx*1+0x9]
    sub edx, ecx
    rol edx, 5
    mov [bx+0xC], cl
    mov al, 0
    out 0x92, al
    imul eax, [es:bp+di+0xFF2A]
    xor edx, eax
    rol edx, 5
    push es
    les eax, [es:bp+0xFF58]
    mov cx, es
    pop es
    movzx ecx, cx
    xor edx, ecx
    rol edx, 11
    add edx, eax
    rol edx, 10
    mov eax, [es:bx+di+0xFFD7]
    cmpxchg [fs:0x8004], cl
    add edx, eax
    rol edx, 11
    mov si, 0x4
    mov di, 0x14
    es movsd
    call sum
    mov eax, 0xCA000137
    out 0xE4, eax
    mov eax, 0xEE127398
    call ini
    mov ebx, 0x79
    mov esi, 0x3D
    mov edi, 0x41
    mov ebp, 0x327
    mov edx, 0x22BE447B
    mov ecx, 0x6E296E87
    mov eax, 0xFBB4E697
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    fld qword [fs:esi+edi*8+0x7DC6]
    fstp tword [es:bx+0xFF97]
    mov ax, 0xFF00
    out 0x92, ax
    mov [0x1C], al
    mov al, 2
    out 0x92, al
    mov ecx, 0x19
    btc [es:bp+di+0xFCA4], cx
    sbb eax, eax
    add edx, eax
    rol edx, 4
    mov al, 0
    out 0x92, al
    mov di, 0xB
    mov cx, 9
    mov eax, [es:0x20]
    repe scasd
    setz al
    add edx, eax
    rol edx, 14
    sub edx, ecx
    rol edx, 12
    xor edx, edi
    rol edx, 11
    add word [es:0x6], 0x4C
    mov si, 0x14
    mov di, 0x4
    mov cx, 16
    rep movsw
    mov al, 0
    out 0x92, al
    xchg [fs:0x7FF7], al
    sub edx, eax
    rol edx, 14
    call sum
    mov eax, 0xCA000138
    out 0xE4, eax
    mov eax, 0x1EB2BBBB
    call ini
    mov ebx, 0x3F
    mov esi, 0x153
    mov edi, 0x1C
    mov ebp, 0x42
    mov edx, 0xC403386E
    mov ecx, 0xA67D2325
    mov eax, 0x645DE4CB
    mov al, 0
    out 0x92, al
    fild qword [es:bx+si+0xFEB2]
    fistp qword [es:esi+ebx*2+0xFFFFFE3B]
    mov al, 2
    out 0x92, al
    mov byte [es:bp+0xFFD5], 0x13
    sub ax, [es:bx+0xFFC6]
    add edx, eax
    rol edx, 8
    btr dword [es:bx+si+0xFE7A], 18
    sbb eax, eax
    xor edx, eax
    rol edx, 8
    fild qword [es:esi+0xFFFFFEB3]
    fstp dword [es:edi+esi*4+0xFFFFFAAB]
    call sum
    mov eax, 0xCA000139
    out 0xE4, eax
    mov eax, 0xAEFEC17C
    call ini
    mov ebx, 0x2F
    mov esi, 0x11
    mov edi, 0x185
    mov ebp, 0x1F
    mov edx, 0xCFBC9388
    mov ecx, 0xC3F0D315
    mov eax, 0xD58186F1
    mov al, 2
    out 0x92, al
    sub word [fs:0x8007], cx
    lock inc word [fs:ebp+0x7FF0]
    mov al, 0
    out 0x92, al
    test [es:bp+0xFFE6], ecx
    sbb ecx, ecx
    setz cl
    xor edx, ecx
    rol edx, 9
    mov al, 2
    out 0x92, al
    mov [es:si+0xFFFD], eax
    mov al, 0
    out 0x92, al
    mov ax, 0
    mov ss, ax
    mov sp, 0x40
    push word 0xC07
    pop ax
    xor edx, eax
    rol edx, 2
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    sub byte [fs:bx+di+0x7E51], 0x28
    call sum
    mov eax, 0xCA00013A
    out 0xE4, eax
    mov eax, 0x93BDBAAA
    call ini
    mov ebx, 0x3B
    mov esi, 0xD
    mov edi, 0x5
    mov ebp, 0x1F
    mov edx, 0x83AD6925
    mov ecx, 0x811A0168
    mov eax, 0x7D306B2
    mov al, 0
    out 0x92, al
    mov ax, 0xFF02
    out 0x92, ax
    std
    mov di, 0x26
    mov cx, 8
    mov eax, [ds:bp+0xFFEE]
    push eax
    mov al, 0
    out 0x92, al
    pop eax
    repne scasw
    setz al
    xor edx, eax
    rol edx, 10
    sub edx, ecx
    rol edx, 13
    sub edx, edi
    rol edx, 13
    cld
    std
    mov si, 0x3A
    mov di, 0x3D
    mov cx, 8
    rep es movsd
    cld
    mov ecx, [es:bx+0xFFDA]
    xor edx, ecx
    rol edx, 6
    lock or word [es:edi+edi*8+0xFFFFFF14], 0x3
    mov dword [es:0x1A], 0xF27A2BDD
    xor ecx, [es:0x18]
    add edx, ecx
    rol edx, 8
    add dword [es:bx+0xFFCD], eax
    call sum
    mov eax, 0xCA00013B
    out 0xE4, eax
    mov eax, 0x70268172
    call ini
    mov ebx, 0x202
    mov esi, 0x1A
    mov edi, 0x13C
    mov ebp, 0x7C
    mov edx, 0xF13ECC5E
    mov ecx, 0x8EDBB698
    mov eax, 0xE4D6876B
    mov ecx, 0xFFFFFFD8
    bts [gs:bp+di+0xFE42], ecx
    sbb eax, eax
    sub edx, eax
    rol edx, 14
    push dword [es:ebx+ebp*2+0xFFFFFD23]
    pop eax
    sub edx, eax
    rol edx, 13
    mov al, 249
    out 0x92, al
    lock xor dword [di+0xFEF7], eax
    mov al, [es:0x4]
    add edx, eax
    rol edx, 7
    fild qword [ds:bp+0xFFAE]
    fbstp tword [gs:0xFFF6]
    call sum
    mov eax, 0xCA00013C
    out 0xE4, eax
    mov eax, 0x827D58AB
    call ini
    mov ebx, 0x4E
    mov esi, 0x128
    mov edi, 0x6
    mov ebp, 0x1B2
    mov edx, 0xC8F7844
    mov ecx, 0x9BEF5E7F
    mov eax, 0x5D35B09
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x32
    cmp eax, ecx
    pushfd
    push ecx
    cmp eax, ecx
    pushfw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov [es:ebx+esi*1+0xFFFFFEBF], ax
    mov al, 254
    out 0x92, al
    add ax, [es:esi+0xFFFFFEF2]
    add edx, eax
    rol edx, 1
    mov cx, [fs:bx+si+0x7E7A]
    add edx, ecx
    rol edx, 1
    movsx ecx, byte [bx+0xFFD7]
    sub edx, ecx
    rol edx, 13
    call sum
    mov eax, 0xCA00013D
    out 0xE4, eax
    mov eax, 0xF6ADC7DB
    call ini
    mov ebx, 0x6B
    mov esi, 0x7F
    mov edi, 0x27
    mov ebp, 0x1B
    mov edx, 0x14BEA88F
    mov ecx, 0x1D296643
    mov eax, 0xBEA0E1AB
    bts dword [fs:bx+si+0x7F14], 12
    sbb eax, eax
    add edx, eax
    rol edx, 9
    or eax, eax
    setnz byte [bx+si+0xFF2B]
    mov ax, [es:0x3]
    sub edx, eax
    rol edx, 3
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x2D
    push cx
    push ax
    cmp eax, ecx
    pushfd
    push word [es:0x18]
    pushaw
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    call sum
    mov eax, 0xCA00013E
    out 0xE4, eax
    mov eax, 0x15431A41
    call ini
    mov ebx, 0x2D0
    mov esi, 0x12
    mov edi, 0x48
    mov ebp, 0x76
    mov edx, 0x8255CF45
    mov ecx, 0xDE98CC84
    mov eax, 0x34CB375B
    mov al, 249
    out 0x92, al
    rol byte [es:esi+0x1A], 1
    mov [fs:bx+di+0x7CF7], ecx
    mov [es:bp+0xFFA9], ecx
    lock and dword [es:bx+0xFD39], 0x3B
    mov ax, 0xFF02
    out 0x92, ax
    push ds
    lds ax, [fs:bp+si+0x7F6F]
    mov cx, ds
    pop ds
    movzx ecx, cx
    sub edx, ecx
    rol edx, 14
    add edx, eax
    rol edx, 3
    mov ax, [fs:bx+si+0x7D2C]
    sub edx, eax
    rol edx, 13
    call sum
    mov eax, 0xCA00013F
    out 0xE4, eax
    mov eax, 0xF4D8D4A4
    call ini
    mov ebx, 0x2BA
    mov esi, 0x67
    mov edi, 0x62
    mov ebp, 0x21
    mov edx, 0x612D7E97
    mov ecx, 0xA8BA24D5
    mov eax, 0xA41EBB80
    mov al, 249
    out 0x92, al
    dec byte [es:bp+0xFFFB]
    mov si, 0x17
    mov di, 0xE
    mov cx, 5
    rep es movsb
    mov eax, [ds:esi+ebp*4+0xFFFFFF61]
    xor edx, eax
    rol edx, 3
    mov di, 0x6
    mov cx, 2
    rep stosw
    xor edx, esi
    rol edx, 4
    add edx, edi
    rol edx, 9
    mov al, 2
    out 0x92, al
    fild dword [es:bp+0xFFE5]
    fiadd dword [fs:bp+0x7FED]
    fistp qword [fs:ebp+ebx*2+0x7A66]
    dec byte [es:di]
    mov eax, [fs:ebx+ebp*4+0x7CCB]
    cmpxchg [es:di+0xF], cx
    add edx, eax
    rol edx, 14
    fild word [es:bx+0xFD63]
    fstp tword [fs:bx+0x7D43]
    call sum
    mov eax, 0xCA000140
    out 0xE4, eax
    mov eax, 0x3E9DC5A2
    call ini
    mov ebx, 0x2C3
    mov esi, 0x109
    mov edi, 0x7C
    mov ebp, 0x72
    mov edx, 0x9BAEA069
    mov ecx, 0x4C07B063
    mov eax, 0x541FD4C3
    mov al, 0
    out 0x92, al
    mov [es:bp+0xFF8E], ecx
    mov [es:0x5], ecx
    mov al, 254
    out 0x92, al
    mov ecx, 0x2
    bt [es:bp+si+0xFEA5], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 14
    mov al, 0
    out 0x92, al
    push word [es:0x1E]
    pop cx
    xor edx, ecx
    rol edx, 14
    call sum
    mov eax, 0xCA000141
    out 0xE4, eax
    mov eax, 0xF393975C
    call ini
    mov ebx, 0x350
    mov esi, 0x10C
    mov edi, 0x29
    mov ebp, 0x3C4
    mov edx, 0x14855B2A
    mov ecx, 0xE6FD211B
    mov eax, 0x361065CC
    mov ax, 0xFF00
    out 0x92, ax
    xor ecx, [bx+di+0xFCA6]
    add edx, ecx
    rol edx, 14
    mov [es:si+0xFF05], ax
    push gs
    lgs eax, [es:0x42]
    mov cx, gs
    pop gs
    movzx ecx, cx
    xor edx, ecx
    rol edx, 14
    xor edx, eax
    rol edx, 7
    mov ax, [es:bx+0xFCCB]
    xor edx, eax
    rol edx, 9
    mov al, 2
    out 0x92, al
    add eax, [es:bp+si+0xFB49]
    xor edx, eax
    rol edx, 1
    call sum
    mov eax, 0xCA000142
    out 0xE4, eax
    mov eax, 0x9E626BC7
    call ini
    mov ebx, 0x4E
    mov esi, 0x206
    mov edi, 0x124
    mov ebp, 0x141
    mov edx, 0x9E173A47
    mov ecx, 0xAC07BD5
    mov eax, 0x9C0B4D42
    neg word [fs:bx+0x7FAF]
    mov al, 0
    out 0x92, al
    mov di, 0x22
    mov cx, 28
    mov eax, [es:ebp+0xFFFFFEF3]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep stosb
    mov [gs:si+0xFDEB], eax
    or eax, [gs:esi+ebx*4+0xFCB7]
    add edx, eax
    rol edx, 10
    mov al, 0
    out 0x92, al
    mov [es:edi+edi*4+0xFFFFFEE6], ecx
    mov ecx, 0xFFFFFF5F
    btr [es:0x3D], ecx
    sbb eax, eax
    add edx, eax
    rol edx, 11
    call sum
    mov eax, 0xCA000143
    out 0xE4, eax
    mov eax, 0x39E64BBB
    call ini
    mov ebx, 0x201
    mov esi, 0x382
    mov edi, 0x1C
    mov ebp, 0x55
    mov edx, 0xDEC4606F
    mov ecx, 0x20C38F16
    mov eax, 0xDB325A92
    mov ax, [es:bx+0xFE07]
    sub edx, eax
    rol edx, 5
    mov al, 0
    out 0x92, al
    add dword [es:esi+0xFFFFFC94], ecx
    mov ax, 0xFF02
    out 0x92, ax
    mov ah, [es:bp+si+0xFC29]
    call sum
    mov eax, 0xCA000144
    out 0xE4, eax
    mov eax, 0xBFB5E2B6
    call ini
    mov ebx, 0x14F
    mov esi, 0x4A
    mov edi, 0x74
    mov ebp, 0x40
    mov edx, 0x42C94868
    mov ecx, 0x403148B3
    mov eax, 0x9A5A5E5F
    mov al, 0
    out 0x92, al
    mov al, 2
    out 0x92, al
    test [fs:bp+0x7FCB], ecx
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 4
    mov al, 0
    out 0x92, al
    mov di, 0x7
    mov eax, [es:0x1D]
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    stosb
    add edx, esi
    rol edx, 15
    xor edx, edi
    rol edx, 5
    mov al, 2
    out 0x92, al
    mov si, 0x8009
    mov di, 0x21
    mov cx, 38
    rep fs movsb
    jmp short $+2
    lock add byte [es:ebx+0xFFFFFEC9], 0x26
    call sum
    mov eax, 0xCA000145
    out 0xE4, eax
    mov eax, 0xB3F0E3BF
    call ini
    mov ebx, 0xD
    mov esi, 0x28
    mov edi, 0x4A
    mov ebp, 0xD0
    mov edx, 0xE9492AFF
    mov ecx, 0x93DC8788
    mov eax, 0x58C91DEE
    mov al, 0
    out 0x92, al
    or eax, eax
    setnz byte [fs:bp+si+0x7F12]
    cmp dword [es:0xF], 0xADBCBDD
    sbb ecx, ecx
    setz cl
    add edx, ecx
    rol edx, 5
    mov [es:esi+0xFFFFFFE0], ax
    mov al, 2
    out 0x92, al
    movsx eax, word [es:bx+di+0xFFBB]
    sub edx, eax
    rol edx, 5
    mov ecx, 0xFFFFFFB7
    bts [es:bx+di+0xFFB3], cx
    sbb eax, eax
    xor edx, eax
    rol edx, 6
    jmp short $+2
    mov al, 0
    out 0x92, al
    mov cl, [fs:si+0x7FE4]
    mov al, 0
    out 0x92, al
    mov eax, [es:0x0]
    add edx, eax
    rol edx, 1
    call sum
    mov eax, 0xCA000146
    out 0xE4, eax
    mov eax, 0x045C2646
    call ini
    mov ebx, 0xB
    mov esi, 0x181
    mov edi, 0x340
    mov ebp, 0x1F1
    mov edx, 0x613E3FC8
    mov ecx, 0xD5FE1D9F
    mov eax, 0x9CDC1DFB
    mov al, 0
    out 0x92, al
    fild qword [es:bx+0xA]
    fstp tword [ds:bp+di+0xFAF4]
    std
    mov si, 0x800F
    mov di, 0x18
    mov cx, 1
    push eax
    mov al, 2
    out 0x92, al
    pop eax
    rep fs movsd
    cld
    mov al, 0
    out 0x92, al
    movsx eax, word [fs:0x800A]
    xor edx, eax
    rol edx, 6
    mov al, 2
    out 0x92, al
    xor eax, [es:ebx+edi*4+0xFFFFFFA6]
    xor edx, eax
    rol edx, 14
    bts dword [fs:bx+0x7FF0], 30
    sbb eax, eax
    add edx, eax
    rol edx, 6
    mov al, 0
    out 0x92, al
    and cx, [es:bx+si+0x7FED]
    add edx, ecx
    rol edx, 10
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push cx
    push cx
    cmp eax, ecx
    pushfd
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    and cx, [fs:bx+di+0x7FE9]
    xor edx, ecx
    rol edx, 15
    call sum
    mov eax, 0xCA000147
    out 0xE4, eax
    mov eax, 0xE4C84C78
    call ini
    mov ebx, 0x29
    mov esi, 0x5E
    mov edi, 0x25
    mov ebp, 0x3F
    mov edx, 0xF781EEB5
    mov ecx, 0x9A9E953C
    mov eax, 0xA8CC020E
    mov al, 0
    out 0x92, al
    mov word [gs:bp+0xFFB8], 0x632D
    mov eax, [fs:si+0x7FA9]
    cmpxchg [es:di+0xFFE2], ecx
    sub edx, eax
    rol edx, 3
    mov al, 2
    out 0x92, al
    shl dword [es:0x18], 6
    std
    mov di, 0x24
    mov cx, 3
    rep stosw
    cld
    mov al, 249
    out 0x92, al
    or eax, eax
    sets byte [ds:edi+ebx*2+0xFFFFFFC8]
    call sum
    mov eax, 0xCA000148
    out 0xE4, eax
    mov eax, 0x842131AB
    call ini
    mov ebx, 0x12
    mov esi, 0x4B
    mov edi, 0x1D
    mov ebp, 0x54
    mov edx, 0xECDC226E
    mov ecx, 0x8C97FD0C
    mov eax, 0x321A9A5F
    mov al, 0
    out 0x92, al
    rol dword [es:bx+si+0xFFC1], 6
    mov al, 2
    out 0x92, al
    mov si, 0xFFC7
    mov di, 0x20
    mov cx, 20
    rep gs movsw
    sub edx, esi
    rol edx, 3
    xor edx, edi
    rol edx, 5
    mov dword [es:0x14], 0x6A0AD15
    lock or byte [es:bx+0xC], 0x73
    or eax, eax
    setnz byte [fs:bx+di+0x7F9F]
    mov al, 0
    out 0x92, al
    mov al, [es:0xD]
    add edx, eax
    rol edx, 8
    mov [es:ebx+esi*8+0xFFF80076], ecx
    movzx ecx, word [es:0x5]
    xor edx, ecx
    rol edx, 1
    call sum
    mov eax, 0xCA000149
    out 0xE4, eax
    mov eax, 0x5E657A67
    call ini
    mov ebx, 0xA8
    mov esi, 0x14F
    mov edi, 0xE7
    mov ebp, 0x24
    mov edx, 0x30784691
    mov ecx, 0x8446559F
    mov eax, 0x9061BA03
    mov al, 0
    out 0x92, al
    mov di, 0xA
    mov cx, 3
    repne scasw
    setz al
    xor edx, eax
    rol edx, 2
    add edx, ecx
    rol edx, 2
    add edx, edi
    rol edx, 2
    xchg [es:bx+0xFF7B], ch
    xor edx, ecx
    rol edx, 3
    push dword [es:esi+esi*4+0xFFFFF986]
    pop ecx
    xor edx, ecx
    rol edx, 10
    mov ecx, 0x52
    bts [gs:bp+si+0xFE7F], cx
    sbb eax, eax
    add edx, eax
    rol edx, 9
    mov ax, 0xF800
    mov ss, ax
    mov sp, 0x8024
    push eax
    mov al, 2
    out 0x92, al
    pop ecx
    sub edx, ecx
    rol edx, 1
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
