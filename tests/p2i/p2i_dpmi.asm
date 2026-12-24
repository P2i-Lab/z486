; p2i_dpmi: a DPMI host: 16-bit and 32-bit client, a stack with a high half in ESP, a 16-bit level 0 stack, IOPL 3, call gates. The words demanded are
; a real Intel processor's (i5, /dev/kvm).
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
; ms_v030 (part V, v03.b VFIRST equ 0 VCOUNT equ 64)
WHOLE equ 0
VFIRST equ 0
VCOUNT equ 64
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
; ms_v03: A DPMI HOST'S AND WINDOWS' SWITCHES: a level 3 client (LDT; 16 or 32-bit code, 16-bit stack with a high half in ESP, or 32 bits) <-> level 0 <-> virtual-8086 code by rewritten
; frames (in place or on another stack, IRETD or 16-bit IRET), a level 0 stack of 32 or 16 bits (ESP0 with a high half), IOPL 0 or 3; call gates of 32 and 16 bits with parameters, a gate to
; the same level, selectors of level 0 left in DS, ES, FS, GS at the IRET, an access through one that became null, INT at level 0 nested.
WAY   equ VV + 0x80
VSAV  equ VV + 0x90                         ; the virtual-8086 world's frame, 9 double words
CSAV  equ VV + 0xC0                         ; the client's: EIP CS EFL ESP SS DS ES FS GS
align 8
lt: DESC CODE_BASE, 0xFFFFF, 0xFA, 0xC      ; 07 code 3, 32 bits
    DESC CODE_BASE, 0x0FFFF, 0xFA, 0x0      ; 0F code 3, 16 bits
    DESC 0, 0xFFFFF, 0xF2, 0xC              ; 17 data 3
    DESC 0x22000, 0x0FFFF, 0xF2, 0x0        ; 1F stack 3, 16 bits
    DESC 0x22000, 0x0FFFF, 0xF2, 0x4        ; 27 stack 3, 32 bits
    DESC 0x21000, 0x00FFF, 0xF0, 0x0        ; 2F data 3, read only, 4 KB
    GATE 0x08, cg32, 0xEC                   ; 37
    GATE 0x08, cg16, 0xE4                   ; 3F
lte:
; ---- the host
leave0:                                     ; the end of a handler that kept DS ES FS GS and all registers: EBP = the image, see show
    jmp near goback
hsw:                                        ; INT 50h: to the other world; the general registers go through
    push dword 0
    push dword 0x50
    pushfd
    pushad
    push ds
    push es
    push fs
    push gs
    call hflat
    test dword [ebp + 68], 0x20000
    jz near .c
    lea esi, [ebp + 60]                     ; from virtual-8086 mode: its frame is kept
    mov edi, VSAV
    mov ecx, 9
    rep movsd
    test dword [WAY], 4
    jnz .n
    mov esi, CSAV                           ; in place: five double words over the nine
    lea edi, [ebp + 60]
    mov ecx, 5
    rep movsd
    mov eax, [CSAV + 20]                    ; DS ES FS GS of the client
    mov [ebp + 12], eax
    mov eax, [CSAV + 24]
    mov [ebp + 8], eax
    mov eax, [CSAV + 28]
    mov [ebp + 4], eax
    mov eax, [CSAV + 32]
    mov [ebp], eax
    jmp near goback
.n: mov ebx, ebp                            ; on another stack
    mov esp, 0x3A000
    push dword [CSAV + 16]
    push dword [CSAV + 12]
    push dword [CSAV + 8]
    push dword [CSAV + 4]
    push dword [CSAV]
    mov eax, [CSAV + 20]
    mov ecx, [CSAV + 24]
    mov fs, [CSAV + 28]
    mov gs, [CSAV + 32]
    push dword [ebx + 44]
    push dword [ebx + 40]
    push dword [ebx + 36]
    push dword [ebx + 32]
    push dword [ebx + 28]
    push dword [ebx + 24]
    push dword [ebx + 20]
    push dword [ebx + 16]
    mov es, cx
    mov ds, ax
    popad
    iretd
.c: lea esi, [ebp + 60]                     ; from the client
    mov edi, CSAV
    mov ecx, 5
    rep movsd
    mov eax, [ebp + 12]
    mov [CSAV + 20], eax
    mov eax, [ebp + 8]
    mov [CSAV + 24], eax
    mov eax, [ebp + 4]
    mov [CSAV + 28], eax
    mov eax, [ebp]
    mov [CSAV + 32], eax
    mov ebx, ebp
    mov esp, 0x3A000
    test dword [WAY], 4
    jz .i
    mov esp, 0x38F20
.i: mov esi, VSAV + 32
    mov ecx, 9
.p: push dword [esi]
    sub esi, 4
    dec ecx
    jnz .p
    push dword [ebx + 44]
    push dword [ebx + 40]
    push dword [ebx + 36]
    push dword [ebx + 32]
    push dword [ebx + 28]
    push dword [ebx + 24]
    push dword [ebx + 20]
    push dword [ebx + 16]
    popad
    iretd
hflat:                                      ; EBP = the image through a flat stack (as show does)
    pop edx
    mov ebp, esp
    mov cx, ss
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    movzx ecx, cx
    mov [HSTS], ecx
    mov [HSTP], ebp
    cmp cx, 0x10
    je .f
    movzx ebp, bp
    add ebp, 0x30000
    mov ss, ax
    mov esp, ebp
.f: cld
    push edx
    ret
hsl:                                        ; INT 51h: back with level 0's selectors in DS, ES, FS, GS
    push eax
    mov ax, 0x10
    mov ds, ax                              ; DPL 0: becomes null
    mov ax, 0x4B
    mov es, ax                              ; DPL 3: stays
    mov ax, 0x68
    mov fs, ax                              ; conforming code: stays
    mov ax, 0x08
    mov gs, ax                              ; code of level 0: null
    pop eax
    iretd
hsn:                                        ; INT 52h: a nested INT at level 0, then back; for the 16-bit client by a 16-bit IRET
    push eax
    int 0x41
    pop eax
    push eax
    push ds
    mov ax, 0x10
    mov ds, ax
    test dword [WAY], 8
    jnz .w
    pop ds
    pop eax
    iretd
.w: pop ds
    pop eax
    push ebp                                ; the frame's five double words become five words
    push eax
    mov ax, ss
    cmp ax, 0x10
    je .f
    movzx ebp, sp
    jmp short .g
.f: mov ebp, esp
.g: mov ax, [ebp + 24]                      ; SS
    mov [ebp + 26], ax
    mov ax, [ebp + 20]
    mov [ebp + 24], ax                      ; SP
    mov ax, [ebp + 16]
    mov [ebp + 22], ax                      ; FLAGS
    mov ax, [ebp + 12]
    mov [ebp + 20], ax                      ; CS
    mov ax, [ebp + 8]
    mov [ebp + 18], ax                      ; IP
    pop eax
    pop ebp
    add esp, 10
    o16 iret
cg32:                                       ; a call gate of 32 bits, two double words
    push ebp
    push eax
    mov ax, ss
    cmp ax, 0x10
    je .f
    movzx ebp, sp
    jmp short .g
.f: mov ebp, esp
.g: mov eax, [ebp + 8]
    mov ebx, [ebp + 12]
    mov ecx, [ebp + 16]
    mov edx, [ebp + 20]
    mov esi, [ebp + 24]
    mov edi, [ebp + 28]
    int 0x41
    pop eax
    pop ebp
    retf 8
cg16:                                       ; of 16 bits, three words
    push ebp
    push eax
    mov ax, ss
    cmp ax, 0x10
    je .f
    movzx ebp, sp
    jmp short .g
.f: mov ebp, esp
.g: mov eax, [ebp + 8]                      ; CS:IP
    mov ebx, [ebp + 12]
    mov ecx, [ebp + 16]
    mov edx, [ebp + 20]
    int 0x41
    pop eax
    pop ebp
    o16 retf 6
; ---- the client and the virtual-8086 code, on user pages
    align 4096, db 0x90
v86_first:
%macro CLIENT 1                             ; 32 or 16
    int 0x41                                ; as it was entered
    push dword 0x11112222
    push dword 0x33334444
    call dword 0x37:0x12345678
    int 0x41
    push word 0x5555
    push word 0x6666
    push word 0x7777
    call word 0x3F:0x9ABC
    int 0x41
    int 0x53                                ; its own handler
    int 0x41
    int 0x52
    int 0x41
    int 0x51
    int 0x41
    mov ax, [ds:0x10]                       ; DS became null: #GP(0)
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    mov ax, 0x17
    mov ds, ax
    mov ax, 0x2F
    mov gs, ax
    mov ecx, 0xC1C20050
    int 0x50                                ; to the virtual machine
    int 0x41
    mov edx, [gs:0x20]
    int 0x50
    int 0x41
    int 0x40
%endmacro
c32: CLIENT 32
c3h: push eax                               ; its handler of INT 53h, 32 bits
    mov eax, 0x7777
    pop eax
    iretd
BITS 16
v_iret: iret
c16: CLIENT 16
c1h: push eax
    mov ax, ss
    pop eax
    iret
c1d: push ax
    pop ax
    iretd
v_code:                                     ; the virtual machine
    int 0x41
    push ds
    pop es
    push cs
    pop fs
    mov cx, [0x10]
    mov dx, [gs:0x10]
    int 0x50
    int 0x41
    push ss
    pop gs
    pushfd
    pop esi
    int 0x50
    int 0x40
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
%macro PMGATE 3                             ; vector, selector:offset, type
    mov dword [ID + %1 * 8], %2
    mov dword [ID + %1 * 8 + 4], %3
%endmacro
body:
    call setup
    mov edi, 0x21000
    mov ecx, 0x1C00
    call fillp
    mov esi, CODE_BASE + lt
    mov edi, LD
    mov ecx, (lte - lt) / 4
    rep movsd
    mov byte [LD + 0x34], 2                 ; the gates' parameters
    mov byte [LD + 0x3C], 3
    PMGATE 0x50, 0x80000 | (hsw - $$), 0xEE00
    PMGATE 0x51, 0x80000 | (hsl - $$), 0xEF00
    PMGATE 0x52, 0x80000 | (hsn - $$), 0xEE00
    mov dword [RESUME], nxt - $$
    mov dword [POL], pol1 - $$
    mov dword [CN], VFIRST - 1
nxt:
    mov ax, 0x10
    mov ss, ax
    mov esp, STKM
    mov ds, ax
    mov es, ax
    RESTAB
    mov ax, 0x30
    lldt ax
    push dword 2
    popfd
    inc dword [CN]
    cmp dword [CN], VFIRST + VCOUNT
    jae near fin
    CASEWORD [CN]
    mov eax, [CN]                           ; the ways: 1 client of 16 bits, 2 a 16-bit stack, 4 the host's way in, 8 a 16-bit IRET, 10h a 16-bit level 0 stack, 20h IOPL 3, 40h INT 53h through a 16-bit gate
    mov [WAY], eax
    mov dword [NEV], 24
    mov edi, 0x22F00
    mov ecx, 0x50
    call fillp
    mov ebx, eax
    mov ebx, [WAY]
    mov dword [TA + 4], STK0
    mov dword [TA + 8], 0x10
    test bl, 0x10
    jz .1
    mov dword [TA + 4], 0x43218F40
    mov dword [TA + 8], 0x60
.1: mov dword [CSAV], c32 - $$
    mov dword [CSAV + 4], 0x07
    PMGATE 0x53, 0x70000 | (c3h - $$), 0xEE00
    test bl, 1
    jz .2
    mov dword [CSAV], c16 - $$
    mov dword [CSAV + 4], 0x0F
    PMGATE 0x53, 0xF0000 | (c1d - $$), 0xEE00
.2: test bl, 0x40
    jz .3
    PMGATE 0x53, 0xF0000 | (c1h - $$), 0xE600
.3: mov dword [CSAV + 12], 0xFE0
    mov dword [CSAV + 16], 0x27
    test bl, 2
    jz .4
    mov dword [CSAV + 12], 0x7ABC0FE0
    mov dword [CSAV + 16], 0x1F
.4: mov dword [CSAV + 8], 0x202
    test bl, 0x20
    jz .5
    mov dword [CSAV + 8], 0x3202
.5: mov dword [CSAV + 20], 0x17
    mov dword [CSAV + 24], 0x2F
    mov dword [CSAV + 28], 0x4B
    mov dword [CSAV + 32], 0
    mov dword [SB], 0xA1A21234
    mov dword [SB + 4], 0xB1B20400
    mov dword [SB + 8], 0xC1C25678
    mov dword [SB + 12], 0xD1D20300
    mov dword [SB + 16], 0x51525354
    mov dword [SB + 20], 0x61620700
    mov dword [SB + 24], 0xE1E20800
    mov dword [SB + 28], v_code - 0x20
    mov dword [SB + 32], 0x1002
    mov dword [SB + 36], 0x23202
    mov dword [SB + 40], 0x89AB0F80
    mov dword [SB + 44], 0x2203
    mov dword [SB + 48], 0x2341
    mov dword [SB + 52], 0x2102
    mov dword [SB + 56], 0x2401
    mov dword [SB + 60], 0x2503
    jmp near enter
pol1:
    cmp dword [ebp + 52], 0x40
    je near pol_end
    dec dword [NEV]
    jz near pol_end
    cmp dword [ebp + 52], 0x41
    je near goback
    cmp dword [ebp + 52], 13
    jne near pol_end
    add dword [ebp + 60], 7                 ; over the refused access, into the NOPs behind it
    jmp near goback
fin:
    ENDBODY

    mov al, 1
    out STATUS_PORT, al
    hlt
