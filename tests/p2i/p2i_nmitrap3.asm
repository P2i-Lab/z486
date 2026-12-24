; p2i_nmitrap3: a second NMI in the first one's handler, breakpoints on: both served (nmihold). The words demanded are a real Intel processor's (i5,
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
; lv23_c: the first NMI comes in a clock where every text serves it; its handler raises a SECOND one, DLY clocks behind its port's write: in the handler (it waits for IRETD) or behind it.
; "once" means here: both served, two runs of the handler; "twice": more than two.
; common part as lv23_a (checker 23): one event (NMI, or INTR 21h) DLY clocks behind a port's write, DLY = the mode's first one, then in the mode's steps, one run each. How often did the handler run?
; A case prints CA0000nn; four words "served exactly once" (bit 0 = the first DLY; runs that do not exist read as served once); four words "served twice or more"; the number of #DB of the first run; the runs with
; another number of #DB; the runs whose registers, flags or memory came out otherwise than the first run's. No word may depend on the clock of the event:
; the real processor (KVM raises the event at once, whatever DLY) must print the same words.
NEV  equ 0x23000                        ; events served in this run
NDB  equ 0x23004                        ; #DB in this run
HOFF equ 0x23008                        ; 1: the event's handler turns the breakpoints off
DLY  equ 0x2300C
KIND equ 0x23010                        ; 2 NMI, 1 INTR
VDR7 equ 0x23014
VDR1 equ 0x23018
VFLG equ 0x2301C
VBDY equ 0x23020
IDX  equ 0x23024
ONCE equ 0x23030                        ; 4 dwords
TWIC equ 0x23040                        ; 4 dwords
DB0  equ 0x23050
DBX  equ 0x23054
HS0  equ 0x23058
HSX  equ 0x2305C
HS   equ 0x23060
MEM  equ 0x24000                        ; DR0 = MEM + 10h, a write of 4 bytes
DF   equ 0x23068                        ; the first clock
NR   equ 0x2306C                        ; number of runs, up to 128
ST   equ 0x230D8                        ; clocks from one run to the next
%macro SETG 2                           ; vector, handler
    mov eax, %2
    mov [CODE_BASE + idt + (%1) * 8], ax
    mov word [CODE_BASE + idt + (%1) * 8 + 2], 8
    mov word [CODE_BASE + idt + (%1) * 8 + 4], 0x8E00
    shr eax, 16
    mov [CODE_BASE + idt + (%1) * 8 + 6], ax
%endmacro
    jmp near go
hdb: push eax
    inc dword [ss:NDB]
    mov eax, dr6
    test al, 2                          ; breakpoint 1, the instruction's: RF, so that it runs now
    jz .a
    or dword [ss:esp + 12], 0x10000
.a: xor eax, eax
    mov dr6, eax
    pop eax
    iretd
hev: inc dword [ss:NEV]
    cmp dword [ss:NEV], 1
    jne .q
    push eax
    mov eax, [ss:DLY]
    out 0xEC, eax
    mov al, 2
    out 0xE8, al
    pop eax
.q:
    cmp dword [ss:HOFF], 0
    je .r
    push eax
    xor eax, eax
    mov dr7, eax
    pop eax
.r: iretd
one:                                    ; one run
    xor eax, eax
    mov [NEV], eax
    mov [NDB], eax
    mov ecx, 16
.m: mov dword [MEM - 4 + ecx * 4], 0x01020304
    dec ecx
    jnz .m
    mov eax, 1
    out 0xEC, eax
    mov al, 0x21
    out 0xF4, al
    mov eax, MEM + 0x10
    mov dr0, eax
    mov eax, [VDR1]
    mov dr1, eax
    mov eax, [VDR7]
    mov dr7, eax
    mov ebx, MEM
    mov esi, MEM + 0x14
    mov edi, MEM + 0x24
    mov ebp, 0x55AA1234
    mov ecx, 0x00012345
    mov edx, 0x00000067
    mov esp, 0x37F00
    push dword [VFLG]
    push dword 8
    push dword [VBDY]
    mov eax, [KIND]
    iretd                               ; the body: OUT E8h first, JMP BEND last
bend: pushfd
    pushad
    push dword [ss:VFLG]
    and dword [ss:esp], ~0x100
    popfd
    mov ecx, 12                         ; what still comes comes here
.w: dec ecx
    jnz .w
    xor eax, eax
    mov dr7, eax
    mov ecx, 30
.x: dec ecx
    jnz .x
    cli
    mov dr6, eax
    mov ax, 0x10
    mov es, ax
    mov edx, 0x1234567
    mov ecx, 9
.h: pop eax
    rol edx, 5
    add edx, eax
    dec ecx
    jnz .h
    mov ecx, 16
.i: rol edx, 5
    add edx, [MEM - 4 + ecx * 4]
    dec ecx
    jnz .i
    mov [HS], edx
    mov esp, 0x38000
    jmp dword [RESUME]
case:                                   ; all runs of a mode
    mov dword [IDX], 0
    xor eax, eax
    mov ecx, 12
.z: mov [ONCE - 4 + ecx * 4], eax
    dec ecx
    jnz .z
.l: mov eax, [IDX]
    imul eax, [ST]
    add eax, [DF]
    mov [DLY], eax
    mov dword [RESUME], .b
    jmp near one
.b: cld
    mov eax, [IDX]
    cmp dword [NEV], 2
    jb .c
    ja .t
    bts [ONCE], eax
    jmp short .c
.t: bts [TWIC], eax
.c: mov ecx, [NDB]
    mov edx, [HS]
    test eax, eax
    jnz .d
    mov [DB0], ecx
    mov [HS0], edx
.d: cmp ecx, [DB0]
    je .e
    inc dword [DBX]
.e: cmp edx, [HS0]
    je .f
    inc dword [HSX]
.f: inc eax
    mov [IDX], eax
    cmp eax, [NR]
    jb .l
.o: cmp eax, 128                        ; the runs that do not exist
    jae .p
    bts [ONCE], eax
    inc eax
    jmp short .o
.p:
%assign K 0
%rep 4
    OUTR [ONCE + K * 4]
%assign K K + 1
%endrep
%assign K 0
%rep 4
    OUTR [TWIC + K * 4]
%assign K K + 1
%endrep
    OUTR [DB0]
    OUTR [DBX]
    OUTR [HSX]
    mov esp, 0x38000
    jmp dword [ENDC]
%macro MODE 9                           ; kind, flags, DR7, DR1's label, body, the handler turns the breakpoints off, first clock, runs, clocks a run
    BEGIN
    mov dword [KIND], %1
    mov dword [VFLG], %2
    mov dword [VDR7], %3
    mov dword [VDR1], CODE_BASE + %4
    mov dword [VBDY], %5
    mov dword [HOFF], %6
    mov dword [DF], %7
    mov dword [NR], %8
    mov dword [ST], %9
    mov dword [ENDC], %%n
    jmp near case
%%n:
%endmacro
ENDC equ 0x23064
bnv: nop                                ; an instruction that never runs
b_nop: out 0xE8, al
%rep 60
    nop
%endrep
    jmp near bend
b_nop8: out 0xE8, al
%rep 4
    nop
%endrep
    jmp near bend
%macro MIXP 0
    add [ebx], eax
    push edx
    pop ebp
    imul edx, ecx
    lea edx, [edx + ecx * 2 + 5]
    call %%s
%%s: add esp, 4
    shl edx, 3
    inc dword [ebx + 4]
    cmp edx, [ebx + 8]
    jb %%t
    nop
%%t: mov [ebx + 0x20], edx
    xchg edx, [ebx + 0x24]
%endmacro
b_mix: out 0xE8, al
%rep 3
    MIXP
%endrep
    jmp near bend
b_long: out 0xE8, al
    mov eax, 0x87654321
    div ecx
    imul eax, edx
    mov edx, 0x15
    div ecx
    mul ecx
    div ecx
    idiv dword [ebx + 0x28]
    nop
    jmp near bend
b_str: out 0xE8, al
    mov ecx, 6
    rep movsd
    mov ecx, 5
    lodsb
    jmp near bend
b_dat: out 0xE8, al
    mov [ebx + 0x10], ecx
    nop
    add [ebx + 0x10], edx
    imul edx, ecx
    mov [ebx + 0x12], dl
    mov eax, edx
    div dword [ebx + 0x14]
    mov [ebx + 0x10], edx
    jmp near bend
b_exe: out 0xE8, al
    nop
    imul edx, ecx
bpx: add edx, ecx
    nop
    mov eax, edx
    xor edx, edx
    div ecx
    nop
    jmp near bend
go: SETG 1, hdb
    SETG 2, hev
    SETG 0x21, hev
; kind flags   DR7         DR1  body    off first runs step
 MODE 2, 0x002, 0x00000400, bnv, b_mix, 0, 1, 64, 1      ; 1 nothing on
 MODE 2, 0x102, 0x00000400, bnv, b_nop8, 0, 1, 128, 3      ; 2 TF
 MODE 2, 0x002, 0x000d0405, bnv, b_mix, 0, 1, 96, 1      ; 3 breakpoints on, none met
 MODE 2, 0x002, 0x000d0405, bnv, b_mix, 1, 1, 96, 1      ; 4 the same, the handler turns the breakpoints off

    mov al, 1
    out STATUS_PORT, al
    hlt
