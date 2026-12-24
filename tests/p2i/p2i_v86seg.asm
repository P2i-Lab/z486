; p2i_v86seg: segments held at level 0 or 3, then virtual-8086 mode with other selectors, and back. The words demanded are a real Intel processor's
; (i5, /dev/kvm).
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
; ms_v210 (part V, v21.b )
WHOLE equ 0
; (mv.tpl) the frame of the programs ms_v*: own GDT, IDT, TSS with I/O map, page directory (linear page 0 = the interrupt table of the virtual machine), level 0 stack;
; the monitor's tables, stacks and code lie on supervisor pages, the virtual-8086 code and data on user pages.
    jmp near body
GD    equ 0x2C000
ID    equ 0x2E000
TA    equ 0x2D000                           ; the task's TSS, its I/O map behind 68h
TB    equ 0x2D200
TH    equ 0x2D300
LD    equ 0x2D400
PD2   equ 0x70000
PT2   equ 0x71000
VIVT  equ 0x2A000                           ; the page behind linear page 0
STK0  equ 0x39000
STKM  equ 0x38000
VV    equ 0x2F800                           ; variables
POL   equ VV                                ; what happens behind an event's record
CN    equ VV + 4
SX    equ VV + 8
VX    equ VV + 12
ENDA  equ VV + 16
NEV   equ VV + 20
HSTP   equ VV + 24                           ; the handler's stack at the entry (offset, selector)
HSTS  equ VV + 28
HW    equ VV + 32                           ; the record's hash
%ifndef CR2M
%define CR2M 0xFFFFFFFF
%endif
SB    equ VV + 0x40                         ; the state for the entry: EAX EBX ECX EDX ESI EDI EBP EIP CS EFL ESP SS ES DS FS GS
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data 0
    DESC TA, 0xE8, 0x89, 0x0                ; 18 TSS
    DESC TB, 0x67, 0x89, 0x0                ; 20 TSS
    DESC TH, 0x67, 0x89, 0x0                ; 28 TSS
    DESC LD, 0x7F, 0x82, 0x0                ; 30 LDT
    DESC CODE_BASE, 0x0FFFF, 0x9B, 0x0      ; 38 code 0, 16 bits
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 40 code 3 (43h)
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 48 data 3 (4Bh)
    DESC CODE_BASE, 0x0FFFF, 0xFB, 0x0      ; 50 code 3, 16 bits (53h)
    DESC 0x22000, 0x0FFFF, 0xF3, 0x0        ; 58 data 3, 16 bits (5Bh): the virtual machine's stack
    DESC 0x30000, 0x0FFFF, 0x93, 0x0        ; 60 data 0, 16 bits: a level 0 stack with B = 0
    DESC CODE_BASE, 0xFFFFF, 0x9F, 0xC      ; 68 code, conforming, DPL 0
    DESC CODE_BASE, 0xFFFFF, 0xBB, 0xC      ; 70 code 1
    DESC 0, 0xFFFFF, 0xB3, 0xC              ; 78 data 1
    times 24 dq 0                           ; 80 .. 138 the programs' own
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x7FF
    dd ID
%macro HD 2
hh%1:
%if %2 == 0
    push dword 0
%endif
    push dword %1
    jmp near show
%endmacro
%assign V 0
%rep 0x60
    %if (V == 8) || (V == 10) || (V == 11) || (V == 12) || (V == 13) || (V == 14) || (V == 17)
    HD V, 1
    %else
    HD V, 0
    %endif
    %assign V V + 1
%endrep
%macro WO 0
%if WHOLE
    out DATA_PORT, eax
%else
    rol edi, 5
    add edi, eax
%endif
%endmacro
%macro W 1
    mov eax, %1
    WO
%endmacro
; the record of an event (frame of a 32-bit gate): bbVVffff (vector, flags at the entry), error code, EIP, CS, flags, ESP, SS, DS:ES and GS:FS of the frame (from
; virtual mode), DS:ES and GS:FS at the entry, SS:CS and ESP at the entry, the registers as a hash, CR2 (vector 14), DR6 (vector 1)
show:
    pushfd
    pushad
    push ds
    push es
    push fs
    push gs
    mov ebp, esp
    mov cx, ss
    mov ax, 0x10
    mov ds, ax
    movzx ecx, cx
    mov [ds:HSTS], ecx
    mov [ds:HSTP], ebp
    cmp cx, 0x10
    je .flat
    movzx ebp, bp                           ; a 16-bit stack (base 30000h): on with a flat one
    add ebp, 0x30000
    mov ss, ax
    mov esp, ebp
.flat:
    mov es, ax
    mov fs, ax
    mov gs, ax
    cld
    mov ecx, [ebp + 52]
    shl ecx, 16
    movzx eax, word [ebp + 48]
    or eax, ecx
    or eax, 0xBB000000
    out DATA_PORT, eax
    xor edi, edi
    W [ebp + 56]                         ; error code
    W [ebp + 60]                         ; EIP
    W [ebp + 64]                         ; CS
    mov eax, [ebp + 68]
    and eax, 0x5FFFFF
    WO                      ; flags
    test eax, 0x20000
    jnz .v
    test byte [ebp + 64], 3
    jz .s
    W [ebp + 72]                         ; ESP
    W [ebp + 76]                         ; SS
    jmp short .s
.v: W [ebp + 72]
    W [ebp + 76]
    mov eax, [ebp + 84]
    shl eax, 16
    mov ax, [ebp + 80]
    WO                      ; DS ES
    mov eax, [ebp + 92]
    shl eax, 16
    mov ax, [ebp + 88]
    WO                      ; GS FS
.s: mov eax, [ebp + 12]
    shl eax, 16
    mov ax, [ebp + 8]
    WO                      ; DS ES at the entry
    mov eax, [ebp]
    shl eax, 16
    mov ax, [ebp + 4]
    WO                      ; GS FS at the entry
    mov eax, [HSTS]
    shl eax, 16
    mov ax, cs
    WO                      ; SS CS at the entry
    mov eax, [HSTP]
    add eax, 60
    WO                      ; the frame's place
    xor edx, edx
%assign k 0
%rep 8
%if k != 3
    rol edx, 5
    add edx, [ebp + 16 + k * 4]
%endif
%assign k k + 1
%endrep
    mov eax, edx
    WO                      ; the registers
    cmp dword [ebp + 52], 14
    jne .n
    mov eax, cr2
    and eax, CR2M
    WO
.n: cmp dword [ebp + 52], 1
    jne .m
    mov eax, dr6
%ifdef BSONLY
    test eax, 0x4000                        ; (a single step trap in front of an instruction with a breakpoint: the later processor shows B0 too)
    jz .bs
    and eax, ~BSONLY
.bs:
%endif
    mov [HW], eax
    WO
    xor eax, eax
    mov dr6, eax
.m: cmp dword [ebp + 52], 0x41
    jne .y
    str eax
    shl eax, 16
    sldt ax
    WO                               ; TR LDTR
    mov eax, cr3
    WO
    sgdt [VV + 0x30]
    sidt [VV + 0x38]
    movzx eax, word [VV + 0x30]
    WO
    W [VV + 0x32]
    movzx eax, word [VV + 0x38]
    WO
    W [VV + 0x3A]
    mov eax, cr0
    WO
.y:
%if WHOLE == 0
    OUTR edi
%endif
    jmp [POL]
goback:                                     ; back to what was interrupted, by the frame at EBP
%ifdef NORF
    and dword [ebp + 68], ~0x10000          ; (RF = 0: an INT or INT3 run with RF = 1 pushes it here, not on the later processor)
%endif
    cmp dword [HSTS], 0x10
    je .f
    lss esp, [HSTP]
    jmp short .g
.f: mov esp, ebp
.g:
    pop gs
    pop fs
    pop es
    pop ds
    popad
    add esp, 12
    iretd
pol_end:
    jmp [RESUME]
enter:                                      ; to the state in SB
    mov esi, SB
%assign k 60
%rep 9
    push dword [esi + k]
%assign k k - 4
%endrep
    mov eax, [esi]
    mov ebx, [esi + 4]
    mov ecx, [esi + 8]
    mov edx, [esi + 12]
    mov edi, [esi + 20]
    mov ebp, [esi + 24]
    mov esi, [esi + 16]
    iretd
setup:                                      ; all tables; ESP = the caller's
    cld
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov esi, CODE_BASE + g2
    mov edi, GD
    mov ecx, (g2e - g2) / 4
    rep movsd
    lgdt [cs:gd2]
    mov edi, ID
    mov ecx, 0x200
    xor eax, eax
    rep stosd
%assign V 0
%rep 0x20
    mov dword [ID + V * 8], 0x80000 | (hh %+ V - $$)
    mov dword [ID + V * 8 + 4], 0x8E00
%assign V V + 1
%endrep
%rep 0x40
    mov dword [ID + V * 8], 0x80000 | (hh %+ V - $$)
    mov dword [ID + V * 8 + 4], 0xEE00
%assign V V + 1
%endrep
    mov dword [ID + 3 * 8 + 4], 0xEE00
    mov dword [ID + 4 * 8 + 4], 0xEE00
    mov dword [ID + 5 * 8 + 4], 0xEE00
    mov dword [ID + 0x42 * 8 + 4], 0x8E00   ; 42 only for level 0
    lidt [cs:id2]
    call tss_init
    mov edi, PD2
    mov ecx, 0x800
    xor eax, eax
    rep stosd
    mov dword [PD2], PT2 | 7
    mov edi, PT2                            ; 00000-7FFFF as they are, for the supervisor
    mov eax, 3
.p: stosd
    add eax, 0x1000
    cmp eax, 0x80000
    jb .p
    mov dword [PT2], VIVT | 7
%macro USERP 2                              ; linear pages first .. last: user pages, as they are
    mov ecx, %1
%%l:
    mov eax, ecx
    shl eax, 12
    or al, 7
    mov [PT2 + ecx * 4], eax
    inc ecx
    cmp ecx, %2
    jbe %%l
%endmacro
    USERP 0x21, 0x27
    USERP (CODE_BASE + v86_first - $$) >> 12, (CODE_BASE + v86_last - 1 - $$) >> 12
    mov ecx, 0xD0                           ; D0000-DFFFF = 40000-4FFFF, 100000-10FFFF = 50000-5FFFF
    mov eax, 0x40007
.q: mov [PT2 + ecx * 4], eax
    mov [PT2 + ecx * 4 + 0xC0], eax
    add dword [PT2 + ecx * 4 + 0xC0], 0x10000
    add eax, 0x1000
    inc ecx
    cmp ecx, 0xE0
    jb .q
    mov eax, PD2
    mov cr3, eax
    mov byte [GD + 0x1D], 0x89
    mov ax, 0x18
    ltr ax
    mov edi, VIVT                           ; the virtual machine's interrupt table
    mov ecx, 0x100
    mov eax, 0x10000000 + v_iret
    rep stosd
    ret
tss_init:                                   ; the TSS: level 0 stack, the map: ports 300h-37Fh free
    mov edi, TA
    mov ecx, 0x40
    xor eax, eax
    rep stosd
    mov dword [TA + 4], STK0
    mov dword [TA + 8], 0x10
    mov dword [TA + 0x1C], PD2
    mov dword [TA + 0x64], 0x00680000
    mov edi, TA + 0x68
    mov ecx, 33
    mov eax, 0xFFFFFFFF
    rep stosd
    mov edi, TA + 0x68 + 0x60
    mov ecx, 4
    xor eax, eax
    rep stosd
    ret
%macro CASEWORD 1                           ; ca00NNNN from a register
    mov eax, %1
    or eax, 0xCA000000
    out DATA_PORT, eax
%endmacro
%macro ENDBODY 0                            ; the program's end: back to the bench's tables is not needed
    mov dword [RESUME], stop - $$
    mov al, 1
    out STATUS_PORT, al
stop: hlt
    jmp short stop
%endmacro
%macro RESTAB 0                             ; the monitor's tables again, whatever a case left
    mov eax, PD2
    mov cr3, eax
    lgdt [cs:gd2]
    lidt [cs:id2]
    xor eax, eax
    lldt ax
    mov byte [GD + 0x1D], 0x89
    mov ax, 0x18
    ltr ax
%endmacro
; ms_v21: WHAT A SEGMENT REGISTER KEEPS OVER A SWITCH: level 0 or a level 3 client holds in ES, DS, FS, GS segments of every kind (null, read only, small, expand-down, code, not accessed),
; then IRETD to virtual-8086 mode with selectors 0 to 3 or D000h to D003h: reads, writes, the 64 KB limit through every register; and the way back: virtual mode -> level 0 -> level 3 with
; these segments: read, write, at the limit and behind it.
WAY   equ VV + 0x80                         ; 0 level 0 loads them, 1 a level 3 client, 2 the way back
KND   equ VV + 0x84
KSEL  equ VV + 0x88
KOFF  equ VV + 0x8C
XOF   equ VV + 0x90                         ; the places by register: ES SI, DS DI, FS BX, GS BP
EMBAD equ pol_end
BITS 16
    align 4096, db 0x90
v86_first:
v_iret: iret
    align 16, nop
v1: add dword [es:si], 0x01010101
    add dword [ds:di], 0x02020202
    add dword [fs:bx], 0x03030303
    add dword [gs:bp], 0x04040404
    mov eax, [es:si]
    mov ecx, [ds:di]
    mov edx, [fs:bx]
    push dword [gs:bp]
    mov esi, [cs:v1]
    pop edi
    int 0x44
    int 0x40
    align 16, nop
v2: int 0x45                                ; the way back begins
    int 0x40
%macro VX 1
    align 16, nop
    mov eax, [%1:0xFFFD]
    int 0x40
%endmacro
    align 16, nop
vx0:
    VX es
    VX ds
    VX fs
    VX gs
    VX ss
    VX cs
    align 16, nop
    mov eax, [ss:0xFFFC]
    int 0x40
    align 16, nop
    mov [cs:v_scr], ax                      ; (code may be written there)
    int 0x40
    align 16, nop
v_scr: dw 0
BITS 32
    align 16, nop
l1: int 0x45                                ; the level 3 client goes to virtual mode
    int 0x40
%macro LX 1
    align 16, nop
    mov eax, [%1:edx]
    mov ebx, [%1:edx]
    mov [%1:edx], ecx
    int 0x40
%endmacro
    align 16, nop
lx0:
    LX es
    LX ds
    LX fs
    LX gs
v86_last:
    align 4096, db 0x90
    align 4
ktab: dw 0x4B, 0x100, 0x100,  0x00, 0x100, 0x100,  0x03, 0x100, 0x100,  0x83, 0x100, 0x100,  0x8B, 0x3C, 0x3D,  0x93, 0x800, 0x7FF,  0x9B, 0x800, 0xFFFD
      dw 0xA3, 0x3C, 0x3D,  0xAB, 0x3C, 0x3D,  0xB3, 0x100, 0x100,  0xBB, 0xFFC, 0xFFD
NK    equ 11
ds3:  DESC 0, 0xFFFFF, 0xF1, 0xC            ; 80 read only
      DESC 0x21000, 0x3F, 0xF3, 0x4         ; 88 small
      DESC 0x21000, 0x7FF, 0xF7, 0x4        ; 90 expand-down, 32 bits
      DESC 0x21000, 0x7FF, 0xF7, 0x0        ; 98 expand-down, 16 bits
      DESC 0x21000, 0x3F, 0xFB, 0x4         ; A0 code
      DESC 0x21000, 0x3F, 0xFF, 0x4         ; A8 conforming code
      DESC 0, 0xFFFFF, 0xF2, 0xC            ; B0 not accessed yet
      DESC 0x21000, 0, 0xF3, 0xC            ; B8 one page
vsel: dw 0, 1, 2, 3, 0xD000, 0xD001, 0xD002, 0xD003
hraw:                                       ; INT 45h: on to the other world; only SS is usable
    mov esp, STKM
    cmp dword [ss:WAY], 2
    je .l3
    push dword [ss:SB + 60]
    push dword [ss:SB + 56]
    push dword [ss:SB + 52]
    push dword [ss:SB + 48]
    push dword [ss:SB + 44]
    push dword [ss:SB + 40]
    push dword [ss:SB + 36]
    push dword [ss:SB + 32]
    push dword [ss:SB + 28]
    movzx esi, word [ss:XOF]
    movzx edi, word [ss:XOF + 2]
    movzx ebx, word [ss:XOF + 4]
    movzx ebp, word [ss:XOF + 6]
    mov eax, 0xA1A21234
    mov ecx, 0xC1C25678
    mov edx, 0xD1D20300
    iretd
.l3: push dword 0x4B
    push dword 0x22F80
    push dword 0x3002
    push dword 0x43
    mov eax, [ss:SX]
    and eax, 3
    shl eax, 4
    add eax, lx0 - $$
    push eax
    mov eax, [ss:KSEL]
    mov es, ax
    mov ds, ax
    mov fs, ax
    mov gs, ax
    mov edx, [ss:KOFF]
    mov eax, 0xA1A21234
    mov ebx, 0xB1B20400
    mov ecx, 0xC1C25678
    mov esi, 0x51520200
    mov edi, 0x61620700
    mov ebp, 0xE1E20800
    iretd
fillp:
    mov eax, edi
    imul eax, eax, 0x41C64E6D
    add eax, 0x3039
    stosd
    dec ecx
    jnz fillp
    ret
body:
    call setup
    mov edi, 0x21000
    mov ecx, 0x1C00
    call fillp
    mov esi, CODE_BASE + ds3
    mov edi, GD + 0x80
    mov ecx, 16
    rep movsd
    mov dword [ID + 0x45 * 8], 0x80000 | (hraw - $$)
    mov dword [ID + 0x45 * 8 + 4], 0xEE00
    mov dword [RESUME], nxt - $$
    mov dword [POL], pol1 - $$
    mov dword [SX], -1
    mov dword [KND], 0
    mov dword [WAY], 0
nxt:
    mov ax, 0x10
    mov ss, ax
    mov esp, STKM
    mov ds, ax
    mov es, ax
    push dword 2
    popfd
    inc dword [SX]
    cmp dword [SX], 8
    jb .c
    mov dword [SX], 0
    inc dword [KND]
    cmp dword [KND], NK
    jb .c
    mov dword [KND], 0
    inc dword [WAY]
    cmp dword [WAY], 3
    jae near fin
.c: mov eax, [WAY]
    shl eax, 4
    or eax, [KND]
    shl eax, 4
    or eax, [SX]
    CASEWORD eax
    mov dword [NEV], 5
    mov byte [GD + 0xB5], 0xF2
    mov edi, VIVT + 0x40
    mov ecx, 0x10
    call fillp
    mov edi, 0xDFF80
    mov ecx, 0x10
    call fillp
    mov edi, 0x21038
    mov ecx, 4
    call fillp
    mov edi, 0x217F8
    mov ecx, 4
    call fillp
    mov edi, 0x21FF8
    mov ecx, 4
    call fillp
    mov ebx, [KND]
    lea ebx, [ebx + ebx * 2]
    lea ebx, [CODE_BASE + ktab + ebx * 2]
    movzx eax, word [ebx]
    mov [KSEL], eax
    movzx eax, word [ebx + 2]
    test byte [SX], 4
    jz .1
    movzx eax, word [ebx + 4]
.1: mov [KOFF], eax
%macro VSEL 3                               ; which register (its place in SB, in XOF), what is added to the case's number
    mov ecx, [SX]
    add ecx, %3
    and ecx, 7
    movzx eax, word [CODE_BASE + vsel + ecx * 2]
    mov [SB + %1], eax
    mov dx, 0x40
    cmp eax, 4
    jb %%a
    mov dx, 0xFF80
%%a: mov [XOF + %2], dx
%endmacro
    VSEL 48, 0, 0
    VSEL 52, 2, 1
    VSEL 56, 4, 3
    VSEL 60, 6, 6
    mov dword [SB + 28], v1
    cmp dword [WAY], 2
    jne .2
    mov dword [SB + 28], v2
.2: mov dword [SB + 32], 0x1000
    mov dword [SB + 36], 0x23002
    mov dword [SB + 40], 0x44440F80
    mov dword [SB + 44], 0x2200
    mov dword [SB], 0xA1A21234
    mov dword [SB + 4], 0xB1B20400
    mov dword [SB + 8], 0xC1C25678
    mov dword [SB + 12], 0xD1D20300
    mov dword [SB + 16], 0x51520200
    mov dword [SB + 20], 0x61620700
    mov dword [SB + 24], 0xE1E20800
    cmp dword [WAY], 2
    je near enter
    mov eax, [KSEL]
    cmp dword [WAY], 1
    je .3
    mov es, ax                              ; level 0 itself holds them
    mov ds, ax
    mov fs, ax
    mov gs, ax
    int 0x45                                ; (nested: the handler sets its own stack)
.3: push dword 0x4B
    push dword 0x22F40
    push dword 0x3002
    push dword 0x43
    push dword l1 - $$
    mov es, ax
    mov ds, ax
    mov fs, ax
    mov gs, ax
    iretd
pol1:
    dec dword [NEV]
    jz near pol_end
    cmp dword [ebp + 52], 0x44
    jne near pol_end
    mov eax, [SX]                           ; on with the segment's end
    shl eax, 4
    add eax, vx0
    mov [ebp + 60], eax
    jmp near goback
fin:
    ENDBODY

    mov al, 1
    out STATUS_PORT, al
    hlt
