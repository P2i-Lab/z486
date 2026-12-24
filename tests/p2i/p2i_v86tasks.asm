; p2i_v86tasks: virtual-8086 tasks: in by JMP, CALL, a task gate and IRETD with NT; #GP and #PF through task gates. The words demanded are a real
; Intel processor's (i5, /dev/kvm).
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
; ms_v090 (part V, v09.b )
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
; ms_v09: VIRTUAL-8086 TASKS AND TASK GATES: a monitor task enters a V86 task (JMP, CALL, a task gate, IRETD with NT); from there INT through a task gate to a helper task and back by its
; IRETD, a refused CLI (#GP with an error code) and a page fault through task gates (the helper changes the V86 task's TSS or its page and goes back), an interrupt through a task gate, the
; V86 task's level 0 code that jumps or calls to a second V86 task with its own CR3, I/O map and LDT and back. Behind each: the V86 tasks' TSSs, then the registers by INT 41h.
WAY   equ VV + 0x80
ACTN  equ VV + 0x84
TC    equ 0x2D500                           ; the second V86 task
TG    equ 0x2D600                           ; the helper for faults with an error code
TP    equ 0x2D700                           ; the one for page faults
PDC   equ 0x72000
PTC   equ 0x73000
HWB   equ VV + 0x90
EMBAD equ pol_end
tsum: ; the TSS at ESI into HWB: ESP0, EIP, flags, registers, selectors
    push eax
    push ecx
%assign k 0x20
%rep 10
    rol dword [HWB], 5
    mov eax, [esi + k]
%if k == 0x24
    and eax, 0x5EFFFF
%endif
    add [HWB], eax
%assign k k + 4
%endrep
%assign k 0x48
%rep 7
    rol dword [HWB], 5
    movzx eax, word [esi + k]
    add [HWB], eax
%assign k k + 4
%endrep
    rol dword [HWB], 5
    movzx eax, word [esi]
    add [HWB], eax
    pop ecx
    pop eax
    ret
tprint:                                     ; TR, the busy bits, both V86 TSSs, the flags, the stack
    pushad
    mov ax, 0x10
    mov ds, ax
    mov dword [HWB], 0
    mov esi, TB
    call tsum
    mov esi, TC
    call tsum
    str eax
    shl eax, 16
    sldt ax
    rol dword [HWB], 5
    add [HWB], eax
    movzx eax, byte [GD + 0x25]
    shl eax, 8
    mov al, [GD + 0x2D]
    shl eax, 8
    mov al, [GD + 0x85]
    rol dword [HWB], 5
    add [HWB], eax
    pushfd
    pop eax
    and eax, 0x5EFFFF
    rol dword [HWB], 5
    add [HWB], eax
    lea eax, [esp + 32]
    rol dword [HWB], 5
    add [HWB], eax
    mov eax, cr3
    rol dword [HWB], 5
    add [HWB], eax
    mov eax, cr0
    rol dword [HWB], 5
    add [HWB], eax
    OUTR [HWB]
    popad
    ret
thelp:                                      ; the helper: INT and interrupts without an error code
    call tprint
    iretd
    jmp near thelp
tfault:                                     ; the helper for #GP: error code on its stack; over the instruction, by the V86 task's TSS
    call tprint
    pop eax
    out DATA_PORT, eax
    mov ax, 0x10
    mov ds, ax
    movzx eax, word [TG]                    ; the back link: which task
    mov esi, TB
    cmp ax, 0x20
    je .c
    mov esi, TC
.c: movzx eax, word [esi + 0x4C]
    shl eax, 4
    mov ebx, [esi + 0x20]
    cmp ebx, [ENDA]
    je .z
    inc dword [esi + 0x20]
    cmp byte [eax + ebx], 0xCD
    jne .d
    inc dword [esi + 0x20]
.d: dec dword [NEV]
    jz .z
    iretd
    jmp near tfault
.z: jmp near pol_end
tpage:                                      ; for #PF
    call tprint
    pop eax
    out DATA_PORT, eax
    mov eax, cr2
    out DATA_PORT, eax
    mov ax, 0x10
    mov ds, ax
    mov dword [PT2 + 0x24 * 4], 0x24007
    invlpg [0x24000]
    iretd
    jmp near tpage
hj:                                         ; INT 44h: the V86 task's level 0 code jumps to the other V86 task
    push eax
    push ds
    mov ax, 0x10
    mov ds, ax
    str ax
    cmp ax, 0x20
    jne .o
    jmp 0x80:0
    jmp short .e
.o: jmp 0x20:0
.e: pop ds
    pop eax
    iretd
hc:                                         ; INT 45h: it calls the helper
    push eax
    call 0x28:0
    pop eax
    iretd
; ---- virtual-8086 code
BITS 16
    align 4096, db 0x90
v86_first:
v_iret: iret
%assign NS 0
%macro SNB 0
    times (16 - ($ - $$)) & 15 nop
sn%[NS]:
%endmacro
%macro SNE 0
en%[NS]: mov cx, [0x10]
    mov dx, [es:0x10]
    mov si, [fs:0x10]
    mov di, [gs:0x10]
    mov bp, [ss:0x10]
    int 0x40
    hlt
%assign NS NS + 1
%endmacro
    SNB
    int 0x43                                ; through a task gate
    int 0x41
    nop
    SNE
    SNB
    cli                                     ; refused at IOPL 0: #GP through a task gate
    nop
    int 0x41
    SNE
    SNB
    mov ax, 0x2400
    mov ds, ax
    mov bx, [0x20]                          ; an absent page: #PF through a task gate
    add [0x22], bx
    int 0x41
    SNE
    SNB
    int 0x44                                ; to the other virtual machine and back
    int 0x41
    SNE
    SNB
    int 0x45
    int 0x41
    int 0x43
    SNE
    SNB
    pushfd
    int 0x43
    pop eax
    int 0x44
    int 0x43
    mov dx, 0x300
    in al, dx
    int 0x44
    SNE
    SNB
    mov ax, 0xFFFF
    mov ss, ax
    int 0x43
    mov ax, 0x2200
    mov ss, ax
    int 0x43
    SNE
    SNB
    int 0x46                                ; a task gate for level 0 only
    nop
    nop
    int 0x41
    SNE
v_other:                                    ; the second virtual machine's code
    mov ax, [0x10]
    int 0x41
    int 0x44
    push ax
    mov dx, 0x300
    in al, dx                               ; its map refuses
    pop ax
    add ax, [0x12]
    int 0x43
    int 0x44
    int 0x41
    int 0x44
    int 0x44
    int 0x44
    hlt
v86_last:
BITS 32
    align 4096, db 0x90
    align 4
stab:
%assign KK 0
%rep NS
    dw sn%[KK], en%[KK]
%assign KK KK + 1
%endrep
fillp:
    mov eax, edi
    imul eax, eax, 0x41C64E6D
    add eax, 0x3039
    stosd
    dec ecx
    jnz fillp
    ret
%macro TINI 4                               ; a TSS: address, ESP0, CR3, map
    mov edi, %1
    mov ecx, 25
    xor eax, eax
    rep stosd
    mov dword [%1 + 4], %2
    mov dword [%1 + 8], 0x10
    mov dword [%1 + 0x1C], %3
    mov dword [%1 + 0x64], %4
%endmacro
%macro TPM 3                                ; a level 0 task: address, entry, ESP
    mov dword [%1 + 0x20], %2 - $$
    mov dword [%1 + 0x24], 2
    mov dword [%1 + 0x38], %3
    mov eax, 0x10
    mov [%1 + 0x48], eax
    mov [%1 + 0x50], eax
    mov [%1 + 0x54], eax
    mov dword [%1 + 0x4C], 8
%endmacro
tasks:
    TINI TB, 0x3A000, PD2, 0x00680000
    TINI TC, 0x3A800, PDC, 0x00680000
    TINI TH, 0x3B000, PD2, 0x00680000
    TINI TG, 0x3B800, PD2, 0x00680000
    TINI TP, 0x3B400, PD2, 0x00680000
    TPM TH, thelp, 0x3C000
    TPM TG, tfault, 0x3C800
    TPM TP, tpage, 0x3D000
    mov dword [GD + 0x90], 0x67 | ((TP & 0xFFFF) << 16)
    mov dword [GD + 0x94], 0x8900 | (TP >> 16)
    mov dword [GD + 0x20], 0x67 | ((TB & 0xFFFF) << 16)
    mov dword [GD + 0x24], 0x8900 | (TB >> 16)
    mov dword [GD + 0x28], 0x67 | ((TH & 0xFFFF) << 16)
    mov dword [GD + 0x2C], 0x8900 | (TH >> 16)
    mov dword [GD + 0x80], 0x67 | ((TC & 0xFFFF) << 16)
    mov dword [GD + 0x84], 0x8900 | (TC >> 16)
    mov dword [GD + 0x88], 0x67 | ((TG & 0xFFFF) << 16)
    mov dword [GD + 0x8C], 0x8900 | (TG >> 16)
    mov dword [TC + 0x20], v_other
    mov dword [TC + 0x24], 0x23202
    mov dword [TC + 0x38], 0x56780EE0
    mov dword [TC + 0x4C], 0x1000
    mov dword [TC + 0x48], 0x2301
    mov dword [TC + 0x50], 0x2201
    mov dword [TC + 0x54], 0x2700
    mov dword [TC + 0x58], 0x2402
    mov dword [TC + 0x5C], 0x2503
    mov dword [TC + 0x60], 0x30
    ret
%macro TGATE 3                              ; vector, TSS selector, type
    mov dword [ID + (%1) * 8], (%2) << 16
    mov dword [ID + (%1) * 8 + 4], %3
%endmacro
body:
    call setup
    mov edi, 0x21000
    mov ecx, 0x1C00
    call fillp
    mov edi, 0x46000
    mov ecx, 0x400
    call fillp
    mov esi, PD2
    mov edi, PDC
    mov ecx, 0x800
    rep movsd
    mov dword [PDC], PTC | 7
    mov dword [PTC + 0x27 * 4], 0x46007
    mov dword [ID + 0x44 * 8], 0x80000 | (hj - $$)
    mov dword [ID + 0x45 * 8], 0x80000 | (hc - $$)
    TGATE 0x43, 0x28, 0xE500
    TGATE 0x42, 0x20, 0xE500
    TGATE 0x46, 0x28, 0x8500
    mov dword [RESUME], nxt - $$
    mov dword [POL], pol1 - $$
    mov dword [ACTN], -1
    mov dword [WAY], 0
nxt:
    mov ax, 0x10
    mov ss, ax
    mov esp, STKM
    mov ds, ax
    mov es, ax
    push dword 2
    popfd
    clts
    RESTAB
    inc dword [ACTN]
    cmp dword [ACTN], NS
    jb .c
    mov dword [ACTN], 0
    inc dword [WAY]                         ; bits 0, 1 how the V86 task is entered; bit 2 IOPL 0; bit 3 #GP and #PF through task gates
    cmp dword [WAY], 16
    jae near fin
.c: mov eax, [WAY]
    shl eax, 4
    or eax, [ACTN]
    CASEWORD eax
    mov dword [NEV], 12
    mov dword [VCNT], 0
    mov dword [VIF], 0x200
    mov dword [CR0T], 0
    mov edi, 0x22F80
    mov ecx, 0x20
    call fillp
    mov edi, 0x24020
    mov ecx, 2
    call fillp
    call tasks
    mov ebx, [WAY]
    mov eax, [ACTN]
    movzx eax, word [CODE_BASE + stab + eax * 4]
    mov [TB + 0x20], eax
    mov eax, [ACTN]
    movzx eax, word [CODE_BASE + stab + eax * 4 + 2]
    add eax, 0x13                           ; the closing INT
    mov [ENDA], eax
    mov dword [TB + 0x24], 0x27246          ; NT, IOPL 3
    test bl, 4
    jz .1
    mov dword [TB + 0x24], 0x20246
.1: mov dword [TB + 0x28], 0xA1A21234
    mov dword [TB + 0x2C], 0xC1C25678
    mov dword [TB + 0x30], 0xD1D20300
    mov dword [TB + 0x34], 0xB1B20400
    mov dword [TB + 0x38], 0x89AB0FF0
    mov dword [TB + 0x3C], 0xE1E20800
    mov dword [TB + 0x40], 0x51520200
    mov dword [TB + 0x44], 0x61620700
    mov dword [TB + 0x48], 0x2341
    mov dword [TB + 0x4C], 0x1000
    mov dword [TB + 0x50], 0x2203
    mov dword [TB + 0x54], 0x2102
    mov dword [TB + 0x58], 0x2401
    mov dword [TB + 0x5C], 0x2503
    mov dword [ID + 13 * 8], 0x80000 | (hh13 - $$)
    mov dword [ID + 13 * 8 + 4], 0x8E00
    mov dword [ID + 14 * 8], 0x80000 | (hh14 - $$)
    mov dword [ID + 14 * 8 + 4], 0x8E00
    test bl, 8
    jz .2
    TGATE 13, 0x88, 0x8500
    TGATE 14, 0x90, 0x8500
.2: mov dword [PT2 + 0x24 * 4], 0x24006
    invlpg [0x24000]
    and ebx, 3
    mov eax, 0x0A0A0A0A
    mov ecx, 0x0C0C0C0C
    cmp ebx, 1
    jb .j
    je .k
    cmp ebx, 3
    jb .i
    mov word [TA], 0x20                     ; IRETD with NT
    mov byte [GD + 0x25], 0x8B
    pushfd
    or dword [esp], 0x4000
    popfd
    iretd
.j: jmp 0x20:0
.k: call 0x20:0
.i: int 0x42
    nop
pol1:
    cmp dword [ebp + 52], 0x40
    je near .e
    dec dword [NEV]
    jz near .e
    cmp dword [ebp + 52], 14
    jne .n
    mov dword [PT2 + 0x24 * 4], 0x24007
    invlpg [0x24000]
    jmp near goback
.n: cmp dword [ebp + 52], 13
    jne near goback
    test dword [ebp + 68], 0x20000
    jz near .e
    movzx eax, word [ebp + 60]
    cmp eax, [ENDA]
    je near .e
    movzx eax, word [ebp + 64]              ; an INT that IOPL 0 refused: over it
    shl eax, 4
    movzx ebx, word [ebp + 60]
    cmp byte [eax + ebx], 0xCD
    jne near emu
    add dword [ebp + 60], 2
    jmp near goback
.e: call tprint
    jmp near pol_end
CR0T  equ VV + 0x98
; (emu.tpl) the monitor's emulation of a refused instruction of virtual-8086 code; EBP = the frame's image; at the end back by goback, or EMBAD for what it does not know
VIF   equ VV + 0x30C
VCNT  equ VV + 0x310
emu:
    movzx esi, word [ebp + 64]
    shl esi, 4
    movzx edi, word [ebp + 60]
    add esi, edi
    xor edx, edx
.p: mov al, [esi]
    inc esi
    inc edi
    cmp al, 0x66
    jne .q
    or dl, 1
    jmp short .p
.q: movzx eax, al
    rol dword [VCNT], 3
    add [VCNT], eax
    movzx ebx, word [ebp + 72]              ; SP
    movzx ecx, word [ebp + 76]              ; SS
    shl ecx, 4
    cmp al, 0xFA
    je near .cli
    cmp al, 0xFB
    je near .sti
    cmp al, 0x9C
    je near .pushf
    cmp al, 0x9D
    je near .popf
    cmp al, 0xCD
    je near .int
    cmp al, 0xCF
    je near .iret
    cmp al, 0xF4
    je near .done
    cmp al, 0xE4
    je near .in
    cmp al, 0xE6
    je near .out
    cmp al, 0xEC
    je near .inx
    cmp al, 0xED
    je near .inx
    cmp al, 0xEE
    je near .outx
    cmp al, 0xEF
    je near .outx
    cmp al, 0x63
    je near .bop
    jmp near EMBAD
.cli: mov dword [VIF], 0
    jmp near .done
.sti: mov dword [VIF], 0x200
    jmp near .done
.img: mov eax, [ebp + 68]                   ; the virtual flags
    and eax, 0x4CD5
    or eax, 0x3002
    or eax, [VIF]
    ret
.set: push eax
    and eax, 0x200
    mov [VIF], eax
    pop eax
    and eax, 0x4CD5
    and dword [ebp + 68], ~0x4CD5
    or [ebp + 68], eax
    ret
.pushf: call .img
    test dl, 1
    jnz .pf4
    sub bx, 2
    mov [ecx + ebx], ax
    jmp near .sp
.pf4: sub bx, 4
    mov [ecx + ebx], eax
.sp: mov [ebp + 72], bx
    jmp near .done
.popf: test dl, 1
    jnz .po4
    movzx eax, word [ecx + ebx]
    add bx, 2
    call .set
    jmp short .sp
.po4: mov eax, [ecx + ebx]
    add bx, 4
    call .set
    jmp short .sp
.int: movzx eax, byte [esi]
    inc edi
    push eax
    call .img
    sub bx, 2
    mov [ecx + ebx], ax
    mov ax, [ebp + 64]
    sub bx, 2
    mov [ecx + ebx], ax
    sub bx, 2
    mov [ecx + ebx], di
    mov [ebp + 72], bx
    pop eax
    movzx edi, word [eax * 4]               ; the table at linear 0
    mov ax, [eax * 4 + 2]
    mov [ebp + 64], ax
    mov dword [VIF], 0
    jmp near .done
.iret: test dl, 1
    jnz .ir4
    movzx edi, word [ecx + ebx]
    mov ax, [ecx + ebx + 2]
    mov [ebp + 64], ax
    movzx eax, word [ecx + ebx + 4]
    add bx, 6
    jmp short .ir
.ir4: mov edi, [ecx + ebx]
    mov eax, [ecx + ebx + 4]
    mov [ebp + 64], ax
    mov eax, [ecx + ebx + 8]
    add bx, 12
.ir: call .set
    mov [ebp + 72], bx
    jmp short .done
.in: inc edi
.inx: mov byte [ebp + 16 + 28], 0x5A        ; AL
    jmp short .done
.out: inc edi
.outx:
    jmp short .done
.bop: inc edi
    inc dword [VCNT]
.done: movzx edi, di
    mov [ebp + 60], edi
    jmp near goback
fin:
    ENDBODY

    mov al, 1
    out STATUS_PORT, al
    hlt
