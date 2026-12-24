; p2i_a20b: page directory and tables moved by the A20 gate: walks, INVLPG, CR3, faults, code. The words demanded are a real Intel processor's (i5,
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
; sa_sy2: page directory and tables at 160000h and at 60000h, the A20 gate chooses the set; made by pm47/sw/A/mk_sys.py
    jmp near pm_start
ini:                                        ; EAX = the seed; the gate on, the windows filled
    push ebx
    mov ecx, eax
    mov al, 2
    out 0x92, al
    mov eax, ecx
    xor ebx, ebx
.l: mov [ebx], eax
    add eax, 0x9E3779B9
    rol eax, 3
    mov [ebx + 0x100000], eax
    add eax, 0x7F4A7C15
    rol eax, 5
    mov [ebx + 0xFFFC0], eax
    add eax, 0x01234567
    rol eax, 7
    mov [ebx + 0x1FFFC0], eax
    add eax, 0x3C6EF372
    add ebx, 4
    cmp ebx, 0x40
    jb .l
    pop ebx
    ret
sum:                                        ; the accumulator and the windows' sums; the gate on
    cld
    mov al, 2
    out 0x92, al
    mov eax, edx
    out 0xE4, eax
    xor ebx, ebx
    call .s
    mov ebx, 0x100000
    call .s
    mov ebx, 0xFFFC0
    call .s
    mov ebx, 0x1FFFC0
.s: xor eax, eax
    mov ecx, 16
.a: rol eax, 5
    add eax, [ebx]
    add ebx, 4
    dec ecx
    jnz .a
    out 0xE4, eax
    ret
stop:
    mov al, 0xFF
    out 0xE0, al
    hlt
pm_start:
    cli
    cld
    mov dword [ss:RESUME], stop
    mov dword [0x24000], 0x00025007         ; the page tables at 24000h: identity over 4 MB, then 16 pages by hand
    mov dword [0x24004], 0x00026007
    mov edi, 0x24008
    xor eax, eax
    mov ecx, 1022
    rep stosd
    mov edi, 0x25000
    mov eax, 7
    mov ecx, 1024
.p: mov [edi], eax
    add edi, 4
    add eax, 0x1000
    dec ecx
    jnz .p
    mov edi, 0x26000
    xor eax, eax
    mov ecx, 1024
    rep stosd

    mov eax, 0x24000
    mov cr3, eax
%if 0 = 0
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short $ + 2
%endif
    fninit
    jmp near py_go
bld:                                        ; EBX = the set (60000h or 160000h), EDX = 0 or 8: the frames' distance
    mov edi, ebx
    xor eax, eax
    mov ecx, 0x5000 / 4
    rep stosd
    mov dword [ebx], 0x161007
    mov dword [ebx + 4], 0x162007
    lea eax, [edx * 8]                      ; 0 or 40h
    shl eax, 6
    add eax, 0x163007
    mov [ebx + 8], eax
    mov eax, 7
    xor ecx, ecx
.a: mov [ebx + ecx * 4 + 0x1000], eax
    add eax, 0x1000
    inc ecx
    cmp ecx, 1024
    jb .a
    call res
    ret
res:                                        ; the entries of the two small tables, no A and D bits
    xor ecx, ecx
.b: lea eax, [ecx + edx + 0x40]
    shl eax, 12
    or eax, 7
    mov [ebx + ecx * 4 + 0x2000], eax
    lea eax, [ecx + 0x140]
    shl eax, 12
    or eax, 7
    mov [ebx + ecx * 4 + 0x2020], eax
    lea eax, [ecx + edx + 0x50]
    shl eax, 12
    or eax, 7
    mov [ebx + ecx * 4 + 0x3000], eax
    mov [ebx + ecx * 4 + 0x4000], eax
    inc ecx
    cmp ecx, 8
    jb .b
    mov dword [ebx + 0x2040], 0
    or edx, edx
    jz .c
    mov dword [ebx + 0x2040], 0x45007
.c: ret
both: mov ebx, 0x60000
    xor edx, edx
    call res
    mov ebx, 0x160000
    mov edx, 8
    call res
    ret
sums:                                       ; the tables of both sets (their A and D bits)
    mov ebx, 0x62000
    call .s
    mov ebx, 0x162000
    call .s
    mov ebx, 0x63000
    call .s
    mov ebx, 0x163000
    call .s
    mov ebx, 0x64000
    call .s
    mov ebx, 0x164000
.s: xor eax, eax
    mov ecx, 17
.t: rol eax, 3
    add eax, [ebx]
    add ebx, 4
    dec ecx
    jnz .t
    out 0xE4, eax
    ret
fill:                                       ; frames 40h-5Fh and 140h-147h: the frame's number in each double word of the places used, and a routine at F00h
    mov edi, 0x40000
.f: mov eax, edi
    shr eax, 12
    or eax, 0xF0000000
    mov [edi], eax
    mov [edi + 4], eax
    mov [edi + 0xFFC], eax
    mov byte [edi + 0xF00], 0xB8            ; mov eax, imm32 / ret
    mov [edi + 0xF01], eax
    mov byte [edi + 0xF05], 0xC3
    add edi, 0x1000
    cmp edi, 0x60000
    jne .g
    mov edi, 0x140000
.g: cmp edi, 0x148000
    jb .f
    ret
py_go:
    mov al, 2
    out 0x92, al
    call fill
    mov ebx, 0x60000
    xor edx, edx
    call bld
    mov ebx, 0x160000
    mov edx, 8
    call bld
    mov eax, 0x160000
    mov cr3, eax
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp short $ + 2
    mov dword [ss:RESUME], stop
    mov eax, 0xCA000000
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x807000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x800000]
    add dword [ds:0x800004], 0x100
    mov ebx, [ds:0x800004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000001
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F5F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000002
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3FBF00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x40D000]
    mov esp, 0x40D008
    push dword 0x4CA27C1C
    pop ecx
    mov ebx, [ds:0x40D004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406FFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x406004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000003
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F4F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x40B000]
    mov ebx, [ds:0x40BFFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000004
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x40A000]
    mov esp, 0x40A008
    push dword 0x34548A9B
    pop ecx
    mov ebx, [ds:0x40A004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x408004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x408000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000005
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    invlpg [ds:0x804000]
    mov ebx, 0x7F4F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40C000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x409004], 0x100
    mov ebx, [ds:0x409004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000006
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x807004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x807004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62010], 0x48007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x404000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x40D000]
    mov ebx, 0x3FDF00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000007
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x805000]
    mov ebx, [ds:0x805004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x805000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162018], 0x4B007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x401FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x408000]
    mov ebx, 0x3F8F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000008
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F0F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x405000]
    mov esp, 0x405008
    push dword 0xCFB7780
    pop ecx
    mov ebx, [ds:0x405004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F6F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000009
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F3F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F7F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x40B000]
    mov ebx, 0x3FBF00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00000A
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x404000]
    mov ebx, [ds:0x404004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x6201C], 0x49007
    invlpg [ds:0x407000]
    mov ebx, [ds:0x407000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00000B
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x40A000]
    mov ebx, 0x3FAF00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00000C
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40C000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x405004], 0x100
    mov ebx, [ds:0x405004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x408004], 0x100
    mov ebx, [ds:0x408004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x403FFE]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00000D
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    invlpg [ds:0x40C000]
    mov ebx, [ds:0x40CFFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40C000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00000E
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162018], 0x4B007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x410000]
    mov dword [ss:RESUME], Q1
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q1:
    mov dword [ss:RESUME], stop
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40A004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00000F
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q2
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q2:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x806FFE]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x803FFF]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000010
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162004], 0x4C007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x401000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x807000]
    add dword [ds:0x807004], 0x100
    mov ebx, [ds:0x807004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x407FFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000011
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x40C008
    push dword 0x40CE9CCA
    pop ecx
    mov ebx, [ds:0x40C004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x410000]
    mov dword [ss:RESUME], Q3
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q3:
    mov dword [ss:RESUME], stop
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162000], 0x4F007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x400000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000012
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    invlpg [ds:0x407000]
    mov ebx, [ds:0x407000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x803000]
    mov ebx, [ds:0x803004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x803000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x409004], 0x100
    mov ebx, [ds:0x409004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000013
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162000], 0x41007
    invlpg [ds:0x400000]
    mov ebx, [ds:0x400000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x804FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q4
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q4:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F0F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000014
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x403FFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40F004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x162010], 0x44007
    invlpg [ds:0x404000]
    mov ebx, [ds:0x404000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000015
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x401FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x407000]
    add dword [ds:0x407004], 0x100
    mov ebx, [ds:0x407004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000016
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40F000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x400000]
    add dword [ds:0x400004], 0x100
    mov ebx, [ds:0x400004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000017
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x16201C], 0x48007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x407000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x40A008
    push dword 0x46F5F6FF
    pop ecx
    mov ebx, [ds:0x40A004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x401000]
    mov ebx, [ds:0x401000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x401004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000018
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40FFFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x40A000]
    add dword [ds:0x40A004], 0x100
    mov ebx, [ds:0x40A004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F4F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000019
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x406000]
    mov ebx, 0x3F6F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00001A
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x802004], 0x100
    mov ebx, [ds:0x802004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62010], 0x40007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x404000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00001B
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x806004], 0x100
    mov ebx, [ds:0x806004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00001C
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40B004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40B004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x408000]
    mov ebx, [ds:0x408FFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x408000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x40B008
    push dword 0x552C0308
    pop ecx
    mov ebx, [ds:0x40B004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00001D
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x62014], 0x45007
    invlpg [ds:0x405000]
    mov ebx, [ds:0x405000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162004], 0x43007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x401000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x403000]
    add dword [ds:0x403004], 0x100
    mov ebx, [ds:0x403004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x801000]
    add dword [ds:0x801004], 0x100
    mov ebx, [ds:0x801004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00001E
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x803000]
    add dword [ds:0x803004], 0x100
    mov ebx, [ds:0x803004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00001F
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q5
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q5:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F7F00
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x401000]
    add dword [ds:0x401004], 0x100
    mov ebx, [ds:0x401004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x806000]
    mov ebx, 0x7F6F00
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000020
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x40F004], 0x100
    mov ebx, [ds:0x40F004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x409FFE]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x803FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x800008
    push dword 0x274F87F3
    pop ecx
    mov ebx, [ds:0x800004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000021
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x804000]
    mov ebx, 0x7F4F00
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000022
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q6
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q6:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40EFFE]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x402004], 0x100
    mov ebx, [ds:0x402004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F9F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000023
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x409000]
    add dword [ds:0x409004], 0x100
    mov ebx, [ds:0x409004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x805000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x805000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F4F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000024
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x802000]
    add dword [ds:0x802004], 0x100
    mov ebx, [ds:0x802004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x807000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x807000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x62000], 0x47007
    invlpg [ds:0x400000]
    mov ebx, [ds:0x400000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40EFFE]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000025
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x40C004], 0x100
    mov ebx, [ds:0x40C004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000026
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x806004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40E004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40EFFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x806000]
    mov ebx, [ds:0x806FFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x806FFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x40D000]
    mov ebx, [ds:0x40D004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40D004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000027
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x406FFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q7
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q7:
    mov dword [ss:RESUME], stop
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x402FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000028
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x405FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x805FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000029
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40E000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40E004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162000], 0x47007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x400000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62008], 0x45007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x402000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00002A
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162014], 0x47007
    invlpg [ds:0x405000]
    mov ebx, [ds:0x405000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00002B
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x410000]
    mov dword [ss:RESUME], Q8
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q8:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F2F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3FFF00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3FDF00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00002C
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x806FFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x806000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x62008], 0x42007
    invlpg [ds:0x402000]
    mov ebx, [ds:0x402000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00002D
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x803008
    push dword 0x4AA925FE
    pop ecx
    mov ebx, [ds:0x803004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F5F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00002E
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x6200C], 0x4A007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x403000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x405FFF]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q9
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q9:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00002F
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F9F00
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x804008
    push dword 0x7C680BBC
    pop ecx
    mov ebx, [ds:0x804004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x62010], 0x44007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x404000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40E004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40EFFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000030
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40F000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40F004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000031
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x401008
    push dword 0x7B2E133E
    pop ecx
    mov ebx, [ds:0x401004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000032
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x408000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x408000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000033
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F5F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x401000]
    mov ebx, [ds:0x401FFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x401004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000034
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F6F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x804000]
    mov ebx, [ds:0x804000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000035
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F3F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000036
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x804004], 0x100
    mov ebx, [ds:0x804004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x162008], 0x4F007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x402000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62004], 0x48007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x401000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000037
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q10
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q10:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000038
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x401004], 0x100
    mov ebx, [ds:0x401004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000039
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62008], 0x40007
    invlpg [ds:0x402000]
    mov ebx, [ds:0x402000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00003A
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40A000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40A000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x800000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q11
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q11:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00003B
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x404008
    push dword 0x2665F9DB
    pop ecx
    mov ebx, [ds:0x404004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q12
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q12:
    mov dword [ss:RESUME], stop
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x802004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x62014], 0x42007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x405000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00003C
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x40B000]
    mov ebx, [ds:0x40BFFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x401000]
    add dword [ds:0x401004], 0x100
    mov ebx, [ds:0x401004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x800004], 0x100
    mov ebx, [ds:0x800004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x802FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00003D
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40AFFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40AFFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40C000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00003E
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x801000]
    add dword [ds:0x801004], 0x100
    mov ebx, [ds:0x801004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x404004], 0x100
    mov ebx, [ds:0x404004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q13
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q13:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3FCF00
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00003F
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x406000]
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x409FFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x409FFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000040
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F0F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F6F00
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3FFF00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x404000]
    add dword [ds:0x404004], 0x100
    mov ebx, [ds:0x404004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000041
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q14
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q14:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q15
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q15:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000042
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406FFF]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62000], 0x49007
    invlpg [ds:0x400000]
    mov ebx, [ds:0x400000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162018], 0x44007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F8F00
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000043
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62010], 0x4F007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x404000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000044
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    invlpg [ds:0x403000]
    mov ebx, [ds:0x403000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000045
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x40F008
    push dword 0x765FEE0B
    pop ecx
    mov ebx, [ds:0x40F004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x807000]
    add dword [ds:0x807004], 0x100
    mov ebx, [ds:0x807004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x410000]
    mov dword [ss:RESUME], Q16
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q16:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000046
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62004], 0x46007
    invlpg [ds:0x401000]
    mov ebx, [ds:0x401000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000047
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x802000]
    mov ebx, [ds:0x802000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x802000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x400004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000048
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x407FFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x407000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000049
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F8F00
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x407FFE]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x406000]
    mov ebx, 0x3F6F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00004A
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F1F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F1F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00004B
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x408004], 0x100
    mov ebx, [ds:0x408004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q17
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q17:
    mov dword [ss:RESUME], stop
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00004C
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x407FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x409000]
    mov ebx, 0x3F9F00
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x40D000]
    mov esp, 0x40D008
    push dword 0x312BAC3E
    pop ecx
    mov ebx, [ds:0x40D004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x407FFE]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00004D
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x40A008
    push dword 0x6647F345
    pop ecx
    mov ebx, [ds:0x40A004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x802000]
    add dword [ds:0x802004], 0x100
    mov ebx, [ds:0x802004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00004E
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x40F008
    push dword 0x33A4F400
    pop ecx
    mov ebx, [ds:0x40F004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x807000]
    mov ebx, 0x7F7F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x405004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x405FFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00004F
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x400008
    push dword 0xD500B3F
    pop ecx
    mov ebx, [ds:0x400004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x62018], 0x4C007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162000], 0x41007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x400000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000050
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x403000]
    add dword [ds:0x403004], 0x100
    mov ebx, [ds:0x403004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000051
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    invlpg [ds:0x410000]
    mov dword [ss:RESUME], Q18
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q18:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    invlpg [ds:0x404000]
    mov ebx, 0x3F4F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000052
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x801FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000053
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F6F00
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x62000], 0x41007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x400000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000054
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x807000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q19
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q19:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000055
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F6F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x409000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x400000]
    mov ebx, 0x3F0F00
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000056
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q20
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q20:
    mov dword [ss:RESUME], stop
    mov al, 0
    out 0x92, al
    invlpg [ds:0x401000]
    add dword [ds:0x401004], 0x100
    mov ebx, [ds:0x401004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000057
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40DFFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40DFFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3FCF00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x162010], 0x43007
    invlpg [ds:0x404000]
    mov ebx, [ds:0x404000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000058
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x401FFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x401004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x401004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x401000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x406000]
    mov ebx, 0x3F6F00
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F1F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000059
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x405000]
    mov esp, 0x405008
    push dword 0x1C18AA46
    pop ecx
    mov ebx, [ds:0x405004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x40A000]
    mov ebx, 0x3FAF00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F8F00
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x807004], 0x100
    mov ebx, [ds:0x807004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00005A
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F6F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62014], 0x43007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x405000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00005B
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov dword [ds:0x6200C], 0x48007
    invlpg [ds:0x403000]
    mov ebx, [ds:0x403000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00005C
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x402000]
    mov ebx, 0x3F2F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x401004], 0x100
    mov ebx, [ds:0x401004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q21
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q21:
    mov dword [ss:RESUME], stop
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q22
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q22:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00005D
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q23
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q23:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00005E
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x401000]
    mov ebx, 0x3F1F00
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x800004], 0x100
    mov ebx, [ds:0x800004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x800004], 0x100
    mov ebx, [ds:0x800004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA00005F
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40E000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40E000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40EFFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000060
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x162004], 0x41007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x401000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x410000]
    mov dword [ss:RESUME], Q24
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q24:
    mov dword [ss:RESUME], stop
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x403FFF]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x6200C], 0x4D007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x403000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000061
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x162018], 0x4D007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x408004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x408000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x804FFF]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x807000]
    mov esp, 0x807008
    push dword 0x49B28339
    pop ecx
    mov ebx, [ds:0x807004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000062
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162014], 0x41007
    invlpg [ds:0x405000]
    mov ebx, [ds:0x405000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x162010], 0x46007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x404000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x402FFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x402000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x402000]
    add dword [ds:0x402004], 0x100
    mov ebx, [ds:0x402004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000063
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x410000]
    mov dword [ss:RESUME], Q25
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q25:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    invlpg [ds:0x406000]
    add dword [ds:0x406004], 0x100
    mov ebx, [ds:0x406004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x806004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x806000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x407000]
    mov ebx, 0x3F7F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000064
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x802008
    push dword 0x2AEA7486
    pop ecx
    mov ebx, [ds:0x802004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x400000]
    add dword [ds:0x400004], 0x100
    mov ebx, [ds:0x400004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x407004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x407FFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62004], 0x4C007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x401000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    call fill
    mov eax, 0xCA000065
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x406000]
    mov ebx, 0x3F6F00
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62008], 0x4F007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x402000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x405FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x410000]
    mov dword [ss:RESUME], Q26
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q26:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000066
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x406000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x807000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x807000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x806004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x40F004], 0x100
    mov ebx, [ds:0x40F004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000067
    out 0xE4, eax
    wbinvd
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x804004], 0x100
    mov ebx, [ds:0x804004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x404000]
    mov ebx, 0x3F4F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x403004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000068
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x6201C], 0x46007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x407000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x801004], 0x100
    mov ebx, [ds:0x801004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:RESUME], Q27
    mov ebx, 0xDEAD
    mov ebx, [ds:0x410000]
    mov eax, ebx
    out 0xE4, eax
Q27:
    mov dword [ss:RESUME], stop
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40BFFC]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40B004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA000069
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40B000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40BFFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov esp, 0x407008
    push dword 0x69E87115
    pop ecx
    mov ebx, [ds:0x407004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F4F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x40E004], 0x100
    mov ebx, [ds:0x40E004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00006A
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40BFFE]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov dword [ds:0x62014], 0x4D007
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x405000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00006B
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x405004], 0x100
    mov ebx, [ds:0x405004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    invlpg [ds:0x40A000]
    mov esp, 0x40A008
    push dword 0xD43ADB4
    pop ecx
    mov ebx, [ds:0x40A004]
    mov esp, 0x38000
    mov eax, ebx
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x801000]
    mov ebx, [ds:0x801000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x400004]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x400FFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00006C
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    invlpg [ds:0x800000]
    add dword [ds:0x800004], 0x100
    mov ebx, [ds:0x800004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x405FFD]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x3F7F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov dword [ds:0x62014], 0x41007
    invlpg [ds:0x405000]
    mov ebx, [ds:0x405000]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xCA00006D
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x806FFE]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, 0x7F2F00
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    call ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    mov ebx, [ds:0x40B000]
    mov eax, ebx
    out 0xE4, eax
    mov ebx, [ds:0x40BFFC]
    mov eax, ebx
    out 0xE4, eax
    mov al, 0
    out 0x92, al
    mov eax, cr3
    mov cr3, eax
    add dword [ds:0x407004], 0x100
    mov ebx, [ds:0x407004]
    mov eax, ebx
    out 0xE4, eax
    mov al, 2
    out 0x92, al
    call sums
    call both
    mov eax, cr3
    mov cr3, eax
    mov al, 2
    out 0x92, al

    mov al, 1
    out STATUS_PORT, al
    hlt
