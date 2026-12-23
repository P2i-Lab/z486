; p2i_evbp: breakpoints with a handler that sets RF itself (rfkeep). The words demanded are ours; those of a real Intel processor (i5, /dev/kvm)
; differ in cases 4 5 6 18 (hexadecimal): DR6 shows a breakpoint that is not enabled too (486 manual, 11.2.3), and a data breakpoint's trap does not
; show the next instruction's breakpoint. The frame of an instruction breakpoint holds RF = 0, as there (dbrf).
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
; the breakpoints of hw_breakpoints with a handler that sets RF itself, and more
INSN    equ 0x00020408
FLG     equ 0x0002040C          ; bit 0: set RF in the image, bit 1: DR7 off, bit 2: keep TF
CNTR    equ 0x00020410
WV      equ 0x00020700          ; watched
WBUF    equ 0x00020740
%macro SETG 4
    mov eax, %3
    mov [%1], ax
    mov word [%1 + 2], %2
    mov word [%1 + 4], (%4) << 8
    shr eax, 16
    mov [%1 + 6], ax
%endmacro
    jmp near ya_go
hdb:
    push eax
    mov eax, 0xFA000001
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    mov eax, [esp + 4]
    sub eax, [INSN]
    out DATA_PORT, eax
    mov eax, [esp + 12]
    and eax, 0x10100
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    inc dword [CNTR]
    cmp dword [CNTR], 8
    jae .off
    test byte [FLG], 2
    jz .on
.off:
    mov dr7, eax
.on:
    test byte [FLG], 4
    jnz .tf
    and dword [esp + 12], ~0x100
.tf:
    test byte [FLG], 1
    jz .x
    or dword [esp + 12], 0x10000
.x: pop eax
    iretd
%macro BP 2+                    ; flags, the instructions (DR0-3, DR7 set before by hand); %%ins the reference
    mov dword [FLG], %1
    mov dword [CNTR], 0
    mov dword [INSN], %%ins
    mov ecx, 0x11
    mov ebx, 0x22
    jmp short %%ins
    align 16
%%ins:
    %2
    nop
    nop
    mov eax, 0
    mov dr7, eax
    OUTR ebx
%endmacro
%macro DRS 3                    ; DR0, DR1, DR7
    BEGIN
    mov eax, %1
    mov dr0, eax
    mov eax, %2
    mov dr1, eax
    xor eax, eax
    mov dr2, eax
    mov dr3, eax
    mov dr6, eax
    mov eax, %3
    mov dr7, eax
%endmacro
ya_go:
    SETG CODE_BASE + idt + 1 * 8, 0x08, hdb, 0x8E
    mov dword [WV], 0x11223344
    mov dword [WV + 4], 0x55667788
    fninit
    fld1
    ; 1 instruction breakpoint: the handler sets RF
    BEGIN
    mov eax, CODE_BASE + i1
    mov dr0, eax
    mov eax, 0x00000401
    mov dr7, eax
    mov dword [FLG], 1
    mov dword [CNTR], 0
    mov dword [INSN], i1
    xor ebx, ebx
    nop
i1: inc ebx
    inc ebx
    xor eax, eax
    mov dr7, eax
    OUTR ebx
    ; 2 on an instruction with prefixes, its first byte, then its second byte
    BEGIN
    mov eax, CODE_BASE + i2
    mov dr0, eax
    mov eax, CODE_BASE + i2 + 1
    mov dr1, eax
    mov eax, 0x00000405
    mov dr7, eax
    mov dword [FLG], 1
    mov dword [CNTR], 0
    mov dword [INSN], i2
    nop
i2: db 0x3E, 0x66
    mov ebx, [WV]
    xor eax, eax
    mov dr7, eax
    OUTR ebx
    DRS WV, WV, 0x00DD0401              ; 3 dword write armed, DR1 the same off: a read, a write
    BP 0, mov eax, [WV]
    DRS WV, WV, 0x00DD0401              ; 4
    BP 0, mov dword [WV], 5
    DRS WV, WV, 0x00FF0401              ; 5 read or write: a read
    BP 0, mov eax, [WV]
    DRS WV + 1, WV, 0x000D0401 | 0x300000   ; 6 a byte beside
    BP 0, mov [WV], al
    DRS WV + 1, WV, 0x00030401          ; 7 a word covers it
    BP 0, mov [WV], ax
    DRS WV + 4, WV, 0x00030401          ; 8 a dword across
    BP 0, mov eax, [WV + 1]
    DRS WV + 4, WV, 0x00010401          ; 9 a write across
    BP 0, mov [WV + 3], eax
    DRS WV, WV + 4, 0x00DD0405          ; 10 read-modify-write; both halves of a misaligned one
    BP 0, add dword [WV], 1
    DRS WV, WV + 4, 0x00DD0405          ; 11
    BP 0, add dword [WV + 2], 1
    DRS WBUF + 8, WV, 0x00010401        ; 12 REP STOSB
    mov edi, WBUF
    BP 2, {rep stosb}
    OUTR edi
    DRS WBUF + 8, WV, 0x00010401        ; 13 without disarming
    mov edi, WBUF
    BP 0, {rep stosb}
    OUTR edi
    DRS WBUF + 8, WV, 0x000F0401        ; 14 REP MOVSD, the source
    mov edi, WV + 0x100
    mov esi, WBUF
    BP 0, {rep movsd}
    OUTR edi
    DRS WBUF + 0x44, WV, 0x000D0401     ; 15 the last iteration
    mov edi, WBUF
    BP 0, {rep stosd}
    OUTR edi
    DRS WV, WV, 0x000D0401              ; 16 TF and a data breakpoint together
    mov dword [FLG], 0
    mov dword [CNTR], 0
    mov dword [INSN], i16
    pushfd
    or dword [esp], 0x100
    popfd
i16: mov dword [WV], 6
    nop
    nop
    DRS 0x37000 - 4, WV, 0x000D0401     ; 17 PUSH
    mov esp, 0x37000
    BP 0, push ecx
    mov esp, 0x38000
    DRS 0x37000 - 4, WV, 0x000D0401     ; 18 CALL
    mov esp, 0x37000
    BP 0, call near rt1
    mov esp, 0x38000
    DRS WV, WV, 0x000F0401              ; 19 POP
    mov esp, WV
    BP 0, pop ecx
    mov esp, 0x38000
    DRS WV, WV, 0x000F0401              ; 20 x87 store and load
    BP 0, fst dword [WV]
    DRS WV, WV, 0x000F0401              ; 21
    BP 0, {fld dword [WV]}
    fstp st0
    DRS WV + 4, WV, 0x000F0401          ; 22
    BP 0, fst qword [WV]
    DRS WV, WV, 0x00030401              ; 23 MOV SS from the watched word, the trap waits for the next instruction
    mov word [WV], 0x10
    BP 0, {mov ss, [WV]}
    DRS WV, CODE_BASE + i24, 0x000F0405 ; 24 a data trap, then an instruction breakpoint on the next instruction
    mov dword [FLG], 0
    mov dword [CNTR], 0
    mov dword [INSN], i24
    xor ebx, ebx
    mov eax, [WV]
i24: inc ebx
    xor eax, eax
    mov dr7, eax
    OUTR ebx
    ; 25 an instruction breakpoint behind MOV SS
    BEGIN
    mov eax, CODE_BASE + i25
    mov dr0, eax
    mov eax, 0x00000401
    mov dr7, eax
    mov dword [FLG], 1
    mov dword [CNTR], 0
    mov dword [INSN], i25
    xor ebx, ebx
    mov ax, 0x10
    mov ss, ax
i25: inc ebx
    inc ebx
    xor eax, eax
    mov dr7, eax
    OUTR ebx
    ; 26 the general detect
    BEGIN
    mov dword [FLG], 0
    mov dword [CNTR], 0
    mov dword [INSN], i26
    mov eax, 0x00002400
    mov dr7, eax
i26: mov eax, dr0
    mov ebx, dr7
    OUTR ebx
    ; 27 ICEBP
    BEGIN
    mov dword [FLG], 0
    mov dword [CNTR], 0
    mov dword [INSN], i27
i27: db 0xF1
    nop
    ; 28 TF through MOV SS
    BEGIN
    mov dword [FLG], 4
    mov dword [CNTR], 0
    mov dword [INSN], i28
    mov dx, 0x10
    pushfd
    or dword [esp], 0x100
    popfd
i28: nop
    mov ss, dx
    nop
    nop
    pushfd
    and dword [esp], ~0x100
    popfd
    nop
    jmp near ya_end
rt1: ret
ya_end:

    mov al, 1
    out STATUS_PORT, al
    hlt
