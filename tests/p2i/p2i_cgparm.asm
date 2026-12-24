; p2i_cgparm: call gates of 16 and 32 bits with 0 to 31 parameters, RETF n, which segment registers become null. The words demanded are a real Intel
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
; ms_v160 (part V, v16.b %define NORF 1)
WHOLE equ 0
%define NORF 1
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
; ms_v16: CALL GATES WITH PARAMETERS, as DPMI hosts and Windows use them: 286 and 386 gates, 0 to 31 parameters, a client of 16 or 32-bit code on a 16-bit stack (ESP with a high half) or a
; flat one, a level 0 routine in 16 or 32-bit code on a 32-bit stack or on a 16-bit one (ESP0 with a high half); back by RETF n of the gate's size; which segment registers become null.
NPR   equ VV + 0x80
WAY   equ VV + 0x84                         ; bit 0 a 386 gate, 1, 2 the client, 3 16-bit level 0 code, 4 the 16-bit level 0 stack
EMBAD equ pol_end
ptab: db 0, 1, 2, 3, 5, 8, 16, 31
stu1:   db 0xCA
sti1:  dw 0
stu2:   db 0x66, 0xCA
sti2:  dw 0
stu3:   db 0x66, 0xCA                         ; (in 16-bit code: 32 bits)
sti3:  dw 0
stu4:   db 0xCA
sti4:  dw 0
BITS 16
cg16: jmp dword 0x08:(cg32 - $$)
BITS 32
cg32:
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
    movzx ebp, bp
    add ebp, 0x30000
    mov ss, ax
    mov esp, ebp
.flat:
    mov es, ax
    cld
    xor edi, edi
    W [ebp + 48]                            ; the flags
    W [HSTP]
    W [HSTS]
    W [ebp + 12]
    W [ebp + 8]
    W [ebp + 4]
    W [ebp]
    mov ecx, [NPR]
    movzx ecx, byte [CODE_BASE + ptab + ecx]
    add ecx, 4
    lea esi, [ebp + 52]
    test byte [WAY], 1
    jz .w
.d: lodsd
    WO
    dec ecx
    jnz .d
    jmp short .o
.w: lodsw
    movzx eax, ax
    WO
    dec ecx
    jnz .w
.o: OUTR edi
    cmp dword [HSTS], 0x10                  ; back on the stack it came on
    je .f
    lss esp, [HSTP]
    jmp short .g
.f: mov esp, ebp
.g: add esp, 16
    popad
    popfd
    mov ax, 0x4B
    mov es, ax                              ; stays
    mov ax, 0x78
    mov fs, ax                              ; level 1: becomes null
    mov ax, 0x68
    mov gs, ax                              ; conforming code: stays
    mov eax, [ds:WAY]
    test al, 8
    jnz .s
    test al, 1
    jz near stu2
    jmp near stu1
.s: test al, 1
    jz .t
    jmp 0x38:(stu3 - $$)
.t: jmp 0x38:(stu4 - $$)
BITS 16
    align 4096, db 0x90
v86_first:
v_iret: iret
    align 16, nop
c16: call 0x83:0x5678
    int 0x41
    int 0x40
BITS 32
    align 16, nop
c32: call 0x83:0x12345678
    int 0x41
    int 0x40
v86_last:
    align 4096, db 0x90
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
    mov dword [RESUME], nxt - $$
    mov dword [POL], pol1 - $$
    mov dword [NPR], -1
    mov dword [WAY], 0
nxt:
    mov ax, 0x10
    mov ss, ax
    mov esp, STKM
    mov ds, ax
    mov es, ax
    push dword 2
    popfd
    inc dword [NPR]
    cmp dword [NPR], 8
    jb .c
    mov dword [NPR], 0
    inc dword [WAY]
    cmp dword [WAY], 32
    jae near fin
.c: mov eax, [WAY]
    shl eax, 4
    or eax, [NPR]
    CASEWORD eax
    mov dword [NEV], 6
    mov edi, 0x22F40
    mov ecx, 0x30
    call fillp
    mov ebx, [WAY]
    mov ecx, [NPR]
    movzx ecx, byte [CODE_BASE + ptab + ecx]
    mov eax, ecx                            ; the gate
    or eax, 0xE400
    test bl, 1
    jz .1
    or eax, 0x0800
.1: mov [GD + 0x84], eax
    mov eax, 0x80000 | (cg32 - $$)
    test bl, 8
    jz .2
    mov eax, 0x380000 | (cg16 - $$)
.2: mov [GD + 0x80], eax
    lea eax, [ecx + ecx]                    ; RETF n
    test bl, 1
    jz .3
    add eax, eax
.3: mov [CODE_BASE + sti1], ax
    mov [CODE_BASE + sti2], ax
    mov [CODE_BASE + sti3], ax
    mov [CODE_BASE + sti4], ax
    mov dword [TA + 4], STK0
    mov dword [TA + 8], 0x10
    test bl, 16
    jz .4
    mov dword [TA + 4], 0x43218F40
    mov dword [TA + 8], 0x60
.4: mov ecx, 0x4B                           ; the client
    mov edx, 0x22F40
    test bl, 2
    jz .5
    mov ecx, 0x5B
    mov edx, 0x44440F40
.5: push ecx
    push edx
    push dword 0x3246
    mov ecx, 0x43
    mov edx, c32
    test bl, 4
    jz .6
    mov ecx, 0x53
    mov edx, c16
.6: push ecx
    push edx
    mov ax, 0x4B
    mov es, ax
    mov ds, ax
    mov ax, 0x5B
    mov fs, ax
    mov gs, ax
    mov eax, 0xA1A21234
    mov ebx, 0xB1B20400
    mov ecx, 0xC1C25678
    mov edx, 0xD1D20300
    mov esi, 0x51520200
    mov edi, 0x61620700
    mov ebp, 0xE1E20800
    iretd
pol1:
    cmp dword [ebp + 52], 0x41
    jne near pol_end
    dec dword [NEV]
    jz near pol_end
    jmp near goback
fin:
    ENDBODY

    mov al, 1
    out STATUS_PORT, al
    hlt
