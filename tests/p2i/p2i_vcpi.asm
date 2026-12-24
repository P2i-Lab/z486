; p2i_vcpi: the VCPI switch and back: 16-bit and 32-bit client, stack and server, a busy TSS, JMP or RETF, far CALL or RETF. The words demanded are a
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
; ms_v02 (part V, v02.b )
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
%macro W 1
    mov eax, %1
    call wout
%endmacro
wout:
%if WHOLE
    out DATA_PORT, eax
%else
    rol dword [HW], 5
    add [HW], eax
%endif
    ret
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
    mov dword [HW], 0
    W [ebp + 56]                         ; error code
    W [ebp + 60]                         ; EIP
    W [ebp + 64]                         ; CS
    mov eax, [ebp + 68]
    and eax, 0x5FFFFF
    call wout                      ; flags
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
    call wout                      ; DS ES
    mov eax, [ebp + 92]
    shl eax, 16
    mov ax, [ebp + 88]
    call wout                      ; GS FS
.s: mov eax, [ebp + 12]
    shl eax, 16
    mov ax, [ebp + 8]
    call wout                      ; DS ES at the entry
    mov eax, [ebp]
    shl eax, 16
    mov ax, [ebp + 4]
    call wout                      ; GS FS at the entry
    mov eax, [HSTS]
    shl eax, 16
    mov ax, cs
    call wout                      ; SS CS at the entry
    mov eax, [HSTP]
    add eax, 60
    call wout                      ; the frame's place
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
    call wout                      ; the registers
    cmp dword [ebp + 52], 14
    jne .n
    mov eax, cr2
    call wout
.n: cmp dword [ebp + 52], 1
    jne .m
    mov eax, dr6
    call wout
    xor eax, eax
    mov dr6, eax
.m: cmp dword [ebp + 52], 0x41
    jne .y
    str eax
    shl eax, 16
    sldt ax
    call wout                               ; TR LDTR
    mov eax, cr3
    call wout
    sgdt [VV + 0x30]
    sidt [VV + 0x38]
    movzx eax, word [VV + 0x30]
    call wout
    W [VV + 0x32]
    movzx eax, word [VV + 0x38]
    call wout
    W [VV + 0x3A]
    mov eax, cr0
    call wout
.y:
%if WHOLE == 0
    OUTR [HW]
%endif
    jmp [POL]
goback:                                     ; back to what was interrupted, by the frame at EBP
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
; ms_v02: THE VCPI SWITCH: virtual-8086 code -> INT 67h (through a gate of level 0: 32-bit or 16-bit server code) -> CR3, GDTR, IDTR, LDTR, the busy bit, TR, far jump to the client
; (16 or 32 bits, a flat or a 16-bit stack whose ESP has a high half) -> its registers, a gate of its own, memory of its own page table -> far CALL of the server -> CR3, GDTR, IDTR,
; LDTR, TR, IRETD -> virtual-8086 code. INT 41h prints the frame, all registers, TR, LDTR, CR3, GDTR, IDTR.
GDC   equ 0x2B000                           ; the client's tables
TC    equ 0x2B400
LDC   equ 0x2B600
IDC   equ 0x2B800
PDC   equ 0x72000
PTC   equ 0x73000
PAR   equ 0x21800                           ; the structure of the switch (user page)
CSTK  equ 0x21840                           ; the client's stack (far pointer)
BSTK  equ 0x21848                           ; the entry of the server (far pointer)
WAY   equ VV + 0x80
align 8
gc: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 the server's code
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 the server's data
    DESC CODE_BASE, 0x0FFFF, 0x9B, 0x0      ; 18 the server's 16-bit code
    DESC CODE_BASE, 0xFFFFF, 0x9A, 0xC      ; 20 the client's code, 32 bits
    DESC 0, 0xFFFFF, 0x92, 0xC              ; 28 data
    DESC CODE_BASE, 0x0FFFF, 0x9A, 0x0      ; 30 code, 16 bits
    DESC 0x30000, 0x0FFFF, 0x92, 0x0        ; 38 stack, 16 bits
    DESC TC, 0x67, 0x89, 0x0                ; 40 TSS
    DESC LDC, 0x1F, 0x82, 0x0               ; 48 LDT
gce:
lc: dq 0
    DESC 0x21000, 0x00FFF, 0x92, 0x0        ; 0C data of 4 KB
    DESC 0x22000, 0x0FFFF, 0x92, 0x0        ; 14
    DESC 0x23000, 0x00FFF, 0x90, 0x0        ; 1C read only
gcd: dw gce - gc - 1
    dd GDC
icd: dw 0x3FF
    dd IDC
; ---- the server
srv32:                                      ; from virtual-8086 mode; ESI = the structure
    cli
    push ebx
    push edi
    mov ax, 0x10
    mov ds, ax
    mov eax, [esi]
    mov cr3, eax
    mov edi, [esi + 4]
    lgdt [edi]
    mov ebx, [edi + 2]
    mov edi, [esi + 8]
    lidt [edi]
    lldt [esi + 0x0C]
    movzx eax, word [esi + 0x0E]
    and byte [ebx + eax + 5], 0xFD
    ltr [esi + 0x0E]
    pop edi
    pop ebx
    test dword [WAY], 0x10
    jnz .r
    jmp far dword [esi + 0x10]
.r: push dword [esi + 0x14]
    push dword [esi + 0x10]
    retf
BITS 16
srv16:
    cli
    push ebx
    push edi
    mov ax, 0x10
    mov ds, ax
    mov eax, [esi]
    mov cr3, eax
    mov edi, [esi + 4]
    o32 lgdt [edi]
    mov ebx, [edi + 2]
    mov edi, [esi + 8]
    o32 lidt [edi]
    lldt [esi + 0x0C]
    movzx eax, word [esi + 0x0E]
    and byte [ebx + eax + 5], 0xFD
    ltr [esi + 0x0E]
    pop edi
    pop ebx
    jmp far dword [esi + 0x10]
bk16:                                       ; the client's way back, 16-bit code: SS:ESP = its frame
    cli
    mov eax, PD2
    mov cr3, eax
    o32 lgdt [cs:gd2]
    o32 lidt [cs:id2]
    xor ax, ax
    lldt ax
    mov ax, 0x10
    mov ds, ax
    and byte [dword GD + 0x1D], 0xFD
    mov ax, 0x18
    ltr ax
    add esp, 8
    test dword [dword WAY], 2
    jz .f
    mov bp, sp
    mov dword [bp + 8], 0x23246
    o32 iret
.f: mov dword [esp + 8], 0x23246
    o32 iret
BITS 32
bk32:
    cli
    mov eax, PD2
    mov cr3, eax
    lgdt [cs:gd2]
    lidt [cs:id2]
    xor eax, eax
    lldt ax
    mov ax, 0x10
    mov ds, ax
    and byte [GD + 0x1D], 0xFD
    mov ax, 0x18
    ltr ax
    lar eax, [ds:HW]                        ; (nothing: flags only)
    add esp, 8
    test dword [WAY], 2
    jz .f
    movzx eax, sp
    mov dword [ss:eax + 8], 0x23246
    iretd
.f: mov dword [esp + 8], 0x23246
    iretd
; ---- the client
cl32:
    int 0x41                                ; as it was entered (the server's stack)
    mov ax, 0x28
    mov ds, ax
    mov es, ax
    lss esp, [CSTK]
    mov ax, 0x0C
    mov fs, ax
    mov ax, 0x14
    mov gs, ax
    mov ebx, [0x27010]                      ; a page that this page table maps elsewhere
    add ecx, [fs:0x10]
    add edx, [gs:0x10]
    sti
    int 0x41
    cli
    push dword 0x2503                       ; GS FS DS ES
    push dword 0x2402
    push dword 0x2101
    push dword 0x2342
    push dword 0x2200                       ; SS ESP
    push dword 0x43210FF0
    push dword 0                            ; flags: the server's
    push dword 0x1002
    push dword v_back - 0x20
    mov ax, 0xDE0C
    test dword [WAY], 0x20
    jnz .p
    call far dword [BSTK]
.p: push dword 0                            ; the same by hand
    push dword 0
    push dword [BSTK + 4]
    push dword [BSTK]
    retf
BITS 16
cl16:
    int 0x41
    mov ax, 0x28
    mov ds, ax
    mov es, ax
    o32 lss esp, [dword CSTK]
    mov ax, 0x0C
    mov fs, ax
    mov ax, 0x14
    mov gs, ax
    mov ebx, [dword 0x27010]
    add ecx, [fs:0x10]
    add edx, [gs:0x10]
    sti
    int 0x41
    cli
    push dword 0x2503
    push dword 0x2402
    push dword 0x2101
    push dword 0x2342
    push dword 0x2200
    push dword 0x43210FF0
    push dword 0
    push dword 0x1002
    push dword v_back - 0x20
    mov ax, 0xDE0C
    test dword [dword WAY], 0x20
    jnz .p
    call dword far [dword BSTK]
.p: push dword 0
    push dword 0
    push dword [dword BSTK + 4]
    push dword [dword BSTK]
    o32 retf
; ---- virtual-8086 code
    align 4096, db 0x90
v86_first:
v_iret: iret
    times 0x40 nop
v_start:
    push ds
    mov ax, 0x2700
    mov ds, ax
    mov ebx, [0x10]                         ; the page as virtual-8086 mode sees it
    pop ds
    mov ax, 0xDE0C
    int 0x67
    hlt
v_back:
    mov cx, [0x10]
    mov dx, [es:0x10]
    mov si, [fs:0x10]
    mov di, [gs:0x10]
    mov bp, [ss:0x10]
    push ds
    mov bx, 0x2700
    mov ds, bx
    mov ebx, [0x10]
    pop ds
    int 0x40
    hlt
v86_last:
BITS 32
    align 4096, db 0x90
fillp:
    mov eax, edi
    imul eax, eax, 0x41C64E6D
    add eax, 0x3039
    stosd
    dec ecx
    jnz fillp
    ret
clients:                                    ; the client's tables
    mov esi, CODE_BASE + gc
    mov edi, GDC
    mov ecx, (gce - gc) / 4
    rep movsd
    mov esi, CODE_BASE + lc
    mov edi, LDC
    mov ecx, 8
    rep movsd
    mov esi, ID
    mov edi, IDC
    mov ecx, 0x100
    rep movsd
    mov edi, TC
    mov ecx, 26
    xor eax, eax
    rep stosd
    mov dword [TC + 4], 0x37000
    mov dword [TC + 8], 0x28
    mov dword [TC + 0x64], 0x00680000
    mov esi, PD2
    mov edi, PDC
    mov ecx, 0x800
    rep movsd
    mov dword [PDC], PTC | 7
    mov dword [PTC + 0x27 * 4], 0x46007
    ret
body:
    call setup
    mov edi, 0x21000
    mov ecx, 0x1C00
    call fillp
    mov edi, 0x46000
    mov ecx, 0x400
    call fillp
    call clients
    mov dword [RESUME], nxt - $$
    mov dword [POL], pol1 - $$
    mov dword [CN], -1
nxt:
    mov ax, 0x10
    mov ss, ax
    mov esp, STKM
    mov ds, ax
    mov es, ax
    RESTAB
    push dword 2
    popfd
    inc dword [CN]
    cmp dword [CN], 64
    jae near fin
    CASEWORD [CN]
    mov eax, [CN]
    imul eax, eax, 0x1B
    xor eax, [CN]
    and eax, 0x3F                           ; the ways: 1 client of 16 bits, 2 a 16-bit stack, 4 TSS busy, 8 server of 16 bits, 10h RETF instead of JMP, 20h RETF instead of CALL
    mov eax, [CN]
    mov [WAY], eax
    mov edi, 0x22F80
    mov ecx, 0x30
    call fillp
    ; the structure
    mov dword [PAR], PDC
    mov dword [PAR + 4], CODE_BASE + gcd
    mov dword [PAR + 8], CODE_BASE + icd
    mov dword [PAR + 0x0C], 0x00400048
    mov dword [PAR + 0x10], cl32 - $$
    mov dword [PAR + 0x14], 0x20
    mov dword [CSTK], 0x36F00
    mov dword [CSTK + 4], 0x28
    mov dword [BSTK], bk32 - $$
    mov dword [BSTK + 4], 0x08
    mov byte [GDC + 0x45], 0x89
    mov dword [ID + 0x67 * 8], 0x80000 | (srv32 - $$)
    mov dword [ID + 0x67 * 8 + 4], 0xEE00
    mov ebx, [WAY]
    test bl, 1
    jz .1
    mov dword [PAR + 0x10], cl16 - $$
    mov dword [PAR + 0x14], 0x30
.1: test bl, 2
    jz .2
    mov dword [CSTK], 0x65436F00
    mov dword [CSTK + 4], 0x38
.2: test bl, 4
    jz .3
    mov byte [GDC + 0x45], 0x8B
.3: test bl, 8
    jz .4
    mov dword [ID + 0x67 * 8], 0x380000 | (srv16 - $$)
    mov dword [BSTK], bk16 - $$
    mov dword [BSTK + 4], 0x18
.4:
    mov dword [SB], 0xA1A21234
    mov dword [SB + 4], 0xB1B20400
    mov dword [SB + 8], 0xC1C25678
    mov dword [SB + 12], 0xD1D20300
    mov dword [SB + 16], PAR
    mov dword [SB + 20], 0x61620700
    mov dword [SB + 24], 0xE1E20800
    mov dword [SB + 28], v_start - 0x10
    mov dword [SB + 32], 0x1001
    mov dword [SB + 36], 0x23202
    mov dword [SB + 40], 0x89AB0FF0
    mov dword [SB + 44], 0x2203
    mov dword [SB + 48], 0x2341
    mov dword [SB + 52], 0x2102
    mov dword [SB + 56], 0x2401
    mov dword [SB + 60], 0x2503
    jmp near enter
pol1:
    cmp dword [ebp + 52], 0x41
    je near goback
    jmp near pol_end
fin:
    ENDBODY

    mov al, 1
    out STATUS_PORT, al
    hlt
