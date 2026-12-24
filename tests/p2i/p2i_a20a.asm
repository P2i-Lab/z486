; p2i_a20a: the A20 gate by hand: HIMEM's test, CALL 5, EXEPACK's copy, the HMA stub, code in the HMA, vectors at the wrap. The words demanded are a
; real Intel processor's (i5, /dev/kvm).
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
; sa_d1: real mode, the A20 gate as DOS, HIMEM and old programs use it; made by pm47/sw/A/mk_dos.py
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
sq:                                         ; 0-FFh and 100000h-1000FFh and FFF00h-FFFFFh filled on from the windows of ini
    mov bx, 0x40
    mov eax, 0x5A17
.l: imul eax, eax, 0x41C64E6D
    add eax, 12345
    mov [bx], eax
    rol eax, 11
    mov [es:bx + 0x10], eax
    rol eax, 7
    mov [gs:bx + 0xFEC0], eax
    add bx, 4
    cmp bx, 0x100
    jb .l
    ret
sums: mov al, 2
    out 0x92, al
    cld
    xor bx, bx
    xor eax, eax
.a: rol eax, 5
    add eax, [bx]
    add bx, 4
    cmp bx, 0x100
    jb .a
    out 0xE4, eax
    xor bx, bx
    xor eax, eax
.b: rol eax, 5
    add eax, [es:bx + 0x10]
    add bx, 4
    cmp bx, 0x100
    jb .b
    out 0xE4, eax
    xor bx, bx
    xor eax, eax
.c: rol eax, 5
    add eax, [gs:bx + 0xFF00]
    add bx, 4
    cmp bx, 0x100
    jb .c
    out 0xE4, eax
    ret
hi0: mov ebx, 0x0170000
    iret
hi1: mov ebx, 0x0170111
    iret
align 4
hidt: dw 0x3FF
      dd 0xFFF80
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
    mov eax, 0x78DDE6E4
    call ini
    call sq
    push ds
    push es
    xor ax, ax
    mov ds, ax
    mov ax, 0xFFFF
    mov es, ax
    mov si, 0x80
    mov di, 0x90
    mov cx, 16
    cld
    mov al, 0
    out 0x92, al
    repe cmpsw
    setz bl
    movzx ebx, bl
    pop es
    pop ds
    mov eax, ebx
    out 0xE4, eax
    movzx ecx, cx
    mov eax, ecx
    out 0xE4, eax
    mov eax, 0xCA000001
    out 0xE4, eax
    mov eax, 0x1715609D
    call ini
    call sq
    mov al, 0
    out 0x92, al
    mov ax, [ds:0x20]
    not ax
    mov [ds:0x20], ax
    cmp ax, [es:0x30]
    setz bl
    not word [es:0x30]
    mov cx, [ds:0x20]
    xor ecx, eax
    movzx ecx, cx
    movzx ebx, bl
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    call sums
    mov eax, 0xCA000002
    out 0xE4, eax
    mov eax, 0xB54CDA56
    call ini
    call sq
    push ds
    push es
    xor ax, ax
    mov ds, ax
    mov ax, 0xFFFF
    mov es, ax
    mov si, 0x80
    mov di, 0x90
    mov cx, 16
    cld
    mov al, 0
    out 0x92, al
    nop
    repe cmpsw
    setz bl
    movzx ebx, bl
    pop es
    pop ds
    mov eax, ebx
    out 0xE4, eax
    movzx ecx, cx
    mov eax, ecx
    out 0xE4, eax
    mov eax, 0xCA000003
    out 0xE4, eax
    mov eax, 0x5384540F
    call ini
    call sq
    mov al, 0
    out 0x92, al
    nop
    mov ax, [ds:0x20]
    not ax
    mov [ds:0x20], ax
    cmp ax, [es:0x30]
    setz bl
    not word [es:0x30]
    mov cx, [ds:0x20]
    xor ecx, eax
    movzx ecx, cx
    movzx ebx, bl
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    call sums
    mov eax, 0xCA000004
    out 0xE4, eax
    mov eax, 0xF1BBCDC8
    call ini
    call sq
    push ds
    push es
    xor ax, ax
    mov ds, ax
    mov ax, 0xFFFF
    mov es, ax
    mov si, 0x80
    mov di, 0x90
    mov cx, 16
    cld
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    repe cmpsw
    setz bl
    movzx ebx, bl
    pop es
    pop ds
    mov eax, ebx
    out 0xE4, eax
    movzx ecx, cx
    mov eax, ecx
    out 0xE4, eax
    mov eax, 0xCA000005
    out 0xE4, eax
    mov eax, 0x8FF34781
    call ini
    call sq
    mov al, 0
    out 0x92, al
    nop
    nop
    nop
    mov ax, [ds:0x20]
    not ax
    mov [ds:0x20], ax
    cmp ax, [es:0x30]
    setz bl
    not word [es:0x30]
    mov cx, [ds:0x20]
    xor ecx, eax
    movzx ecx, cx
    movzx ebx, bl
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    call sums
    mov eax, 0xCA000006
    out 0xE4, eax
    mov eax, 0x2E2AC13A
    call ini
    call sq
    mov al, 0
    out 0x92, al
    mov byte [ds:0xC0], 0xEA
    mov word [ds:0xC1], D1_a
    mov word [ds:0xC3], 0x1000
    mov al, 2
    out 0x92, al
    mov byte [fs:dword 0x1000C0], 0xEA
    mov word [fs:dword 0x1000C1], D1_b
    mov word [fs:dword 0x1000C3], 0x1000
    mov al, 0
    out 0x92, al
    call 0xF01D:0xFEF0
    mov eax, ebx
    out 0xE4, eax
    jmp D1_c
D1_a:
    mov ebx, 0x0C5000
    retf
D1_b:
    mov ebx, 0x0C5111
    retf
D1_c:
    mov eax, 0xCA000007
    out 0xE4, eax
    mov eax, 0xCC623AF3
    call ini
    call sq
    mov al, 0
    out 0x92, al
    push ds
    push es
    std
    mov ax, 0xFFF0
    mov ds, ax
    mov es, ax
    mov si, 0x100 + 0x1F
    mov di, 0x100 + 0x5F
    mov cx, 0x40
    rep movsb
    mov al, 0xE5
    mov cx, 7
    rep stosb
    mov cx, 5
    rep movsw
    cld
    pop es
    pop ds
    movzx ebx, si
    mov eax, ebx
    out 0xE4, eax
    movzx ebx, di
    mov eax, ebx
    out 0xE4, eax
    call sums
    mov eax, 0xCA000008
    out 0xE4, eax
    mov eax, 0x6A99B4AC
    call ini
    call sq
    mov al, 0
    out 0x92, al
    push ds
    push es
    mov ax, 0xFFF8
    mov ds, ax
    mov ax, 0xFFFC
    mov es, ax
    mov si, 0x40
    mov di, 0x20
    mov cx, 12
    rep movsd
    mov si, 0x44
    mov di, 0x41
    mov cx, 40
    rep movsb
    pop es
    pop ds
    call sums
    mov eax, 0xCA000009
    out 0xE4, eax
    mov eax, 0x8D12E65
    call ini
    call sq
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x100060], 0x44556677
    mov dword [fs:dword 0x100070], 0x90909090
    mov al, 0
    out 0x92, al
    in al, 0x92
    mov ah, al
    or al, 2
    out 0x92, al
    mov ebx, [es:0x70]
    mov al, ah
    out 0x92, al
    mov ecx, [es:0x70]
    in al, 0x92
    movzx edx, al
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov eax, edx
    out 0xE4, eax
    call sums
    mov eax, 0xCA00000A
    out 0xE4, eax
    mov eax, 0xA708A81E
    call ini
    call sq
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x100040], 0x12345BB
    mov dword [ds:0x40], 0x6789ABB
    mov byte [fs:dword 0x100043], 0xCB
    mov byte [ds:0x43], 0xCB
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x50
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x50
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    call 0xF800:0x8040
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    call 0x0000:0x0040
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    mov word [es:0x51], 0x7777
    call 0xFFFF:0x50
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    call 0x0000:0x0040
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    call sums
    mov eax, 0xCA00000B
    out 0xE4, eax
    mov eax, 0x454021D7
    call ini
    call sq
    mov al, 0
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push dword 0x11112222
    push word 0x3333
    mov bp, sp
    mov ebx, [bp+0]
    enter 6, 0
    mov [bp-4], bx
    leave
    call D3
    jmp D3_
D3:
    push bx
    pop cx
    ret
D3_:
    pusha
    popa
    pop dx
    pop ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    call sums
    mov eax, 0xCA00000C
    out 0xE4, eax
    mov eax, 0xE3779B90
    call ini
    call sq
    mov al, 0
    out 0x92, al
    mov dword [ds:0x23000 - 0x20000 + 0x1000], 0
    lidt [cs:hidt]
    mov al, 2
    out 0x92, al
    mov dword [ds:0], 0x10000000 + (hi0 - $$)
    mov dword [fs:dword 0x100000], 0x10000000 + (hi1 - $$)
    mov al, 0
    out 0x92, al
    int 0x20
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    int 0x20
    mov eax, ebx
    out 0xE4, eax
    lidt [cs:rm_idtr]
    mov al, 2
    out 0x92, al
    call sums
    mov eax, 0xCA00000D
    out 0xE4, eax
    mov eax, 0x81AF1549
    call ini
    call sq
    mov al, 0
    out 0x92, al
    mov eax, [ds:0]
    mov dword [fs:dword 0x100000], 0x5AA5F00F
    cmp eax, [ds:0]
    setz bl
    movzx ebx, bl
    mov [fs:dword 0x100000], eax
    mov eax, ebx
    out 0xE4, eax
    call sums
    mov eax, 0xCA00000E
    out 0xE4, eax
    mov eax, 0x1FE68F02
    call ini
    call sq
    mov al, 0
    out 0x92, al
    mov dword [fs:dword 0x300010], 0x3
    mov dword [fs:dword 0x200010], 0x2
    mov ebx, [fs:dword 0x300010]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov ebx, [fs:dword 0x300010]
    mov ecx, [fs:dword 0x200010]
    cmp ebx, 3
    setz bl
    movzx ebx, bl
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov eax, 0xCA00000F
    out 0xE4, eax
    mov eax, 0xBE1E08BB
    call ini
    call sq
    mov cx, 6
    xor edx, edx
D4:
    mov al, 0
    out 0x92, al
    add edx, [es:0x18]
    rol edx, 3
    mov al, 2
    out 0x92, al
    add edx, [es:0x18]
    rol edx, 5
    mov [es:0x1C], dx
    dec cx
    jnz D4
    mov eax, edx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    mov eax, 0xCA000010
    out 0xE4, eax
    mov eax, 0x5C558274
    call ini
    call sq
    mov cx, 36
    xor edx, edx
D5:
    mov al, 0
    out 0x92, al
    add edx, [es:0x18]
    rol edx, 3
    mov al, 2
    out 0x92, al
    add edx, [es:0x18]
    rol edx, 5
    mov [es:0x1C], dx
    dec cx
    jnz D5
    mov eax, edx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    mov eax, 0xCA000011
    out 0xE4, eax
    mov eax, 0xFA8CFC2D
    call ini
    call sq
    push ds
    push es
    xor ax, ax
    mov ds, ax
    mov ax, 0xFFFF
    mov es, ax
    mov si, 0x80
    mov di, 0x90
    mov cx, 16
    cld
    mov al, 2
    out 0x92, al
    repe cmpsw
    setz bl
    movzx ebx, bl
    pop es
    pop ds
    mov eax, ebx
    out 0xE4, eax
    movzx ecx, cx
    mov eax, ecx
    out 0xE4, eax
    mov eax, 0xCA000012
    out 0xE4, eax
    mov eax, 0x98C475E6
    call ini
    call sq
    mov al, 2
    out 0x92, al
    mov ax, [ds:0x20]
    not ax
    mov [ds:0x20], ax
    cmp ax, [es:0x30]
    setz bl
    not word [es:0x30]
    mov cx, [ds:0x20]
    xor ecx, eax
    movzx ecx, cx
    movzx ebx, bl
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    call sums
    mov eax, 0xCA000013
    out 0xE4, eax
    mov eax, 0x36FBEF9F
    call ini
    call sq
    push ds
    push es
    xor ax, ax
    mov ds, ax
    mov ax, 0xFFFF
    mov es, ax
    mov si, 0x80
    mov di, 0x90
    mov cx, 16
    cld
    mov al, 2
    out 0x92, al
    nop
    repe cmpsw
    setz bl
    movzx ebx, bl
    pop es
    pop ds
    mov eax, ebx
    out 0xE4, eax
    movzx ecx, cx
    mov eax, ecx
    out 0xE4, eax
    mov eax, 0xCA000014
    out 0xE4, eax
    mov eax, 0xD5336958
    call ini
    call sq
    mov al, 2
    out 0x92, al
    nop
    mov ax, [ds:0x20]
    not ax
    mov [ds:0x20], ax
    cmp ax, [es:0x30]
    setz bl
    not word [es:0x30]
    mov cx, [ds:0x20]
    xor ecx, eax
    movzx ecx, cx
    movzx ebx, bl
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    call sums
    mov eax, 0xCA000015
    out 0xE4, eax
    mov eax, 0x736AE311
    call ini
    call sq
    push ds
    push es
    xor ax, ax
    mov ds, ax
    mov ax, 0xFFFF
    mov es, ax
    mov si, 0x80
    mov di, 0x90
    mov cx, 16
    cld
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    repe cmpsw
    setz bl
    movzx ebx, bl
    pop es
    pop ds
    mov eax, ebx
    out 0xE4, eax
    movzx ecx, cx
    mov eax, ecx
    out 0xE4, eax
    mov eax, 0xCA000016
    out 0xE4, eax
    mov eax, 0x11A25CCA
    call ini
    call sq
    mov al, 2
    out 0x92, al
    nop
    nop
    nop
    mov ax, [ds:0x20]
    not ax
    mov [ds:0x20], ax
    cmp ax, [es:0x30]
    setz bl
    not word [es:0x30]
    mov cx, [ds:0x20]
    xor ecx, eax
    movzx ecx, cx
    movzx ebx, bl
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    call sums
    mov eax, 0xCA000017
    out 0xE4, eax
    mov eax, 0xAFD9D683
    call ini
    call sq
    mov al, 2
    out 0x92, al
    mov byte [ds:0xC0], 0xEA
    mov word [ds:0xC1], D6_a
    mov word [ds:0xC3], 0x1000
    mov al, 2
    out 0x92, al
    mov byte [fs:dword 0x1000C0], 0xEA
    mov word [fs:dword 0x1000C1], D6_b
    mov word [fs:dword 0x1000C3], 0x1000
    mov al, 2
    out 0x92, al
    call 0xF01D:0xFEF0
    mov eax, ebx
    out 0xE4, eax
    jmp D6_c
D6_a:
    mov ebx, 0x0C5000
    retf
D6_b:
    mov ebx, 0x0C5111
    retf
D6_c:
    mov eax, 0xCA000018
    out 0xE4, eax
    mov eax, 0x4E11503C
    call ini
    call sq
    mov al, 2
    out 0x92, al
    push ds
    push es
    std
    mov ax, 0xFFF0
    mov ds, ax
    mov es, ax
    mov si, 0x100 + 0x1F
    mov di, 0x100 + 0x5F
    mov cx, 0x40
    rep movsb
    mov al, 0xE5
    mov cx, 7
    rep stosb
    mov cx, 5
    rep movsw
    cld
    pop es
    pop ds
    movzx ebx, si
    mov eax, ebx
    out 0xE4, eax
    movzx ebx, di
    mov eax, ebx
    out 0xE4, eax
    call sums
    mov eax, 0xCA000019
    out 0xE4, eax
    mov eax, 0xEC48C9F5
    call ini
    call sq
    mov al, 2
    out 0x92, al
    push ds
    push es
    mov ax, 0xFFF8
    mov ds, ax
    mov ax, 0xFFFC
    mov es, ax
    mov si, 0x40
    mov di, 0x20
    mov cx, 12
    rep movsd
    mov si, 0x44
    mov di, 0x41
    mov cx, 40
    rep movsb
    pop es
    pop ds
    call sums
    mov eax, 0xCA00001A
    out 0xE4, eax
    mov eax, 0x8A8043AE
    call ini
    call sq
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x100060], 0x44556677
    mov dword [fs:dword 0x100070], 0x90909090
    mov al, 2
    out 0x92, al
    in al, 0x92
    mov ah, al
    or al, 2
    out 0x92, al
    mov ebx, [es:0x70]
    mov al, ah
    out 0x92, al
    mov ecx, [es:0x70]
    in al, 0x92
    movzx edx, al
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov eax, edx
    out 0xE4, eax
    call sums
    mov eax, 0xCA00001B
    out 0xE4, eax
    mov eax, 0x28B7BD67
    call ini
    call sq
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x100040], 0x12345BB
    mov dword [ds:0x40], 0x6789ABB
    mov byte [fs:dword 0x100043], 0xCB
    mov byte [ds:0x43], 0xCB
    mov al, 2
    out 0x92, al
    call 0xFFFF:0x50
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    call 0xFFFF:0x50
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call 0xF800:0x8040
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    call 0x0000:0x0040
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    mov word [es:0x51], 0x7777
    call 0xFFFF:0x50
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    call 0x0000:0x0040
    movzx ebx, bx
    mov eax, ebx
    out 0xE4, eax
    call sums
    mov eax, 0xCA00001C
    out 0xE4, eax
    mov eax, 0xC6EF3720
    call ini
    call sq
    mov al, 2
    out 0x92, al
    mov ax, 0xFFFF
    mov ss, ax
    mov sp, 0x20
    push dword 0x11112222
    push word 0x3333
    mov bp, sp
    mov ebx, [bp+0]
    enter 6, 0
    mov [bp-4], bx
    leave
    call D8
    jmp D8_
D8:
    push bx
    pop cx
    ret
D8_:
    pusha
    popa
    pop dx
    pop ecx
    mov ax, 0x3000
    mov ss, ax
    mov sp, 0xFF00
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    call sums
    mov eax, 0xCA00001D
    out 0xE4, eax
    mov eax, 0x6526B0D9
    call ini
    call sq
    mov al, 2
    out 0x92, al
    mov dword [ds:0x23000 - 0x20000 + 0x1000], 0
    lidt [cs:hidt]
    mov al, 2
    out 0x92, al
    mov dword [ds:0], 0x10000000 + (hi0 - $$)
    mov dword [fs:dword 0x100000], 0x10000000 + (hi1 - $$)
    mov al, 2
    out 0x92, al
    int 0x20
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    int 0x20
    mov eax, ebx
    out 0xE4, eax
    lidt [cs:rm_idtr]
    mov al, 2
    out 0x92, al
    call sums
    mov eax, 0xCA00001E
    out 0xE4, eax
    mov eax, 0x35E2A92
    call ini
    call sq
    mov al, 2
    out 0x92, al
    mov eax, [ds:0]
    mov dword [fs:dword 0x100000], 0x5AA5F00F
    cmp eax, [ds:0]
    setz bl
    movzx ebx, bl
    mov [fs:dword 0x100000], eax
    mov eax, ebx
    out 0xE4, eax
    call sums
    mov eax, 0xCA00001F
    out 0xE4, eax
    mov eax, 0xA195A44B
    call ini
    call sq
    mov al, 2
    out 0x92, al
    mov dword [fs:dword 0x300010], 0x3
    mov dword [fs:dword 0x200010], 0x2
    mov ebx, [fs:dword 0x300010]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov ebx, [fs:dword 0x300010]
    mov ecx, [fs:dword 0x200010]
    cmp ebx, 3
    setz bl
    movzx ebx, bl
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov eax, 0xCA000020
    out 0xE4, eax
    mov eax, 0x3FCD1E04
    call ini
    call sq
    mov cx, 6
    xor edx, edx
D9:
    mov al, 2
    out 0x92, al
    add edx, [es:0x18]
    rol edx, 3
    mov al, 0
    out 0x92, al
    add edx, [es:0x18]
    rol edx, 5
    mov [es:0x1C], dx
    dec cx
    jnz D9
    mov eax, edx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    mov eax, 0xCA000021
    out 0xE4, eax
    mov eax, 0xDE0497BD
    call ini
    call sq
    mov cx, 36
    xor edx, edx
D10:
    mov al, 2
    out 0x92, al
    add edx, [es:0x18]
    rol edx, 3
    mov al, 0
    out 0x92, al
    add edx, [es:0x18]
    rol edx, 5
    mov [es:0x1C], dx
    dec cx
    jnz D10
    mov eax, edx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    mov al, 2
    out 0x92, al
    mov al, 1
    out 0xE0, al
    hlt

    mov al, 1
    out STATUS_PORT, al
    hlt
