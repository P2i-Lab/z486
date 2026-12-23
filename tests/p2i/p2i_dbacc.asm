; p2i_dbacc: a data breakpoint on every kind of access, in the middle of the code (dword2, repstep, armrmw). The words demanded are a real Intel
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
; a data breakpoint on every kind of access, in the middle of the code. which event comes first: single step, interrupt, breakpoints, a page fault of the next instruction's fetch; a fault behind MOV SS; single steps
; of repeated strings. Every handler shows its number, error code, EIP, EFLAGS (RF, IF, TF), DR6, then goes back.
EVN     equ 0x00020410          ; events left before the case ends
TFN     equ 0x00020414          ; #DB left before TF is taken away
WV      equ 0x00020700
WBUF    equ 0x00040000
PAGE    equ 0x00061000          ; the absent page
PTE     equ PTAB + 0x61 * 4
%macro SETG 4
    mov eax, %3
    mov [%1], ax
    mov word [%1 + 2], %2
    mov word [%1 + 4], (%4) << 8
    shr eax, 16
    mov [%1 + 6], ax
%endmacro
    jmp near go
hdb:push dword 0
    push dword 1
    jmp near evt
hbp:push dword 0
    push dword 3
    jmp near evt
hde:push dword 0
    push dword 0x20
    jmp near evt
hud:push dword 0
    push dword 6
    jmp near evt
hir:push dword 0
    push dword 0x2F
    jmp near evt
hgp:push dword 13
    jmp near evt
hpf:push dword 14
evt:push eax
    push edx
    mov eax, [esp + 8]
    or eax, 0xFA000000
    out DATA_PORT, eax
    mov eax, [esp + 12]
    out DATA_PORT, eax
    mov eax, [esp + 16]
    out DATA_PORT, eax
    mov eax, [esp + 24]
    and eax, 0x10300
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    cmp byte [esp + 8], 14
    jne .n
    mov eax, cr2
    and eax, ~15
    out DATA_PORT, eax
    or dword [PTE], 1
    invlpg [PAGE]
.n: dec dword [EVN]
    jns .k
    mov eax, [RESUME]
    mov [esp + 16], eax
    and dword [esp + 24], ~0x10300
    xor eax, eax
    mov dr7, eax
.k: cmp byte [esp + 8], 1
    jne .r
    dec dword [TFN]
    jns .r
    and dword [esp + 24], ~0x100
    xor eax, eax
    mov dr7, eax
.r: pop edx
    pop eax
    add esp, 8
    iretd
%macro CB 3                     ; a case: its end, events at most, #DB with TF at most
    BEGIN
    mov dword [EVN], %2
    mov dword [TFN], %3
    mov dword [RESUME], %%x
    mov dword [WV], 0x10
    mov dword [WV + 4], 0x10
    mov dword [WV + 8], 0x01020304
    xor eax, eax
    mov dr6, eax
    xor ebx, ebx
    jmp %%g
%%x:cli
    cld
    xor eax, eax
    mov dr7, eax
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x38000
    OUTR ebx
    or dword [PTE], 1
    invlpg [PAGE]
    jmp near %1
%%g:
%endmacro
%macro CE 0
    jmp dword [RESUME]
%endmacro
%macro SNIP 3                   ; code from %1 to %3 goes to the end of the page before PAGE, %2 is the first byte on the absent page; go there
    or dword [PTE], 1
    invlpg [PAGE]
    cld
    mov esi, CODE_BASE + %1
    mov edi, PAGE - (%2 - %1)
    mov ecx, %3 - %1
    rep movsb
    and dword [PTE], ~1
    invlpg [PAGE]
    mov eax, PAGE - (%2 - %1) - CODE_BASE
%endmacro
%macro IRQW 0                   ; an interrupt waits (IF = 0)
    push eax
    mov dx, 0xE8
    mov al, 1
    out dx, al
    mov ecx, 200
%%w:loop %%w
    pop eax
%endmacro
%macro FLP 1                    ; EFLAGS with these bits on the stack
    pushfd
    or dword [esp], %1
%endmacro
%macro DR 2
    mov ecx, %1
    mov dr0, ecx
    mov ecx, %2
    mov dr7, ecx
%endmacro
go:
    SETG CODE_BASE + idt + 0 * 8, 0x08, hde, 0x8E
    SETG CODE_BASE + idt + 1 * 8, 0x08, hdb, 0x8E
    SETG CODE_BASE + idt + 3 * 8, 0x08, hbp, 0x8E
    SETG CODE_BASE + idt + 6 * 8, 0x08, hud, 0x8E
    SETG CODE_BASE + idt + 13 * 8, 0x08, hgp, 0x8E
    SETG CODE_BASE + idt + 14 * 8, 0x08, hpf, 0x8E
    SETG CODE_BASE + idt + 0x2F * 8, 0x08, hir, 0x8E
    mov ax, 0x10
    mov es, ax
    mov ds, ax
    mov dx, 0xF4
    mov al, 0x2F
    out dx, al
    mov dx, 0xF0
    xor eax, eax
    out dx, ax
    mov dx, 0xEC
    mov eax, 20
    out dx, ax
%macro TAIL 0
    nop
    inc ebx
    cli
    jmp dword [RESUME]
%endmacro
    ; 1 mov [WV], edx (20700)
    CB z1, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov [WV], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z1:
    ; 2 mov [WV + 3], dl (20700)
    CB z2, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov [WV + 3], dl
    nop
    nop
    nop
    jmp dword [RESUME]
z2:
    ; 3 mov [WV + 2], dx (20700)
    CB z3, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov [WV + 2], dx
    nop
    nop
    nop
    jmp dword [RESUME]
z3:
    ; 4 mov ecx, [WV] (20700)
    CB z4, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov ecx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z4:
    ; 5 movzx ecx, byte [WV + 3] (20700)
    CB z5, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    movzx ecx, byte [WV + 3]
    nop
    nop
    nop
    jmp dword [RESUME]
z5:
    ; 6 movsx ecx, word [WV + 2] (20700)
    CB z6, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    movsx ecx, word [WV + 2]
    nop
    nop
    nop
    jmp dword [RESUME]
z6:
    ; 7 add [WV], edx (20700)
    CB z7, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    add [WV], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z7:
    ; 8 add byte [WV + 1], 5 (20700)
    CB z8, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    add byte [WV + 1], 5
    nop
    nop
    nop
    jmp dword [RESUME]
z8:
    ; 9 adc [WV], dx (20700)
    CB z9, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    adc [WV], dx
    nop
    nop
    nop
    jmp dword [RESUME]
z9:
    ; 10 sub dword [WV], 1 (20700)
    CB z10, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    sub dword [WV], 1
    nop
    nop
    nop
    jmp dword [RESUME]
z10:
    ; 11 inc dword [WV] (20700)
    CB z11, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    inc dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z11:
    ; 12 dec byte [WV + 2] (20700)
    CB z12, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    dec byte [WV + 2]
    nop
    nop
    nop
    jmp dword [RESUME]
z12:
    ; 13 not dword [WV] (20700)
    CB z13, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    not dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z13:
    ; 14 neg word [WV] (20700)
    CB z14, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    neg word [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z14:
    ; 15 shl dword [WV], 3 (20700)
    CB z15, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    shl dword [WV], 3
    nop
    nop
    nop
    jmp dword [RESUME]
z15:
    ; 16 rol byte [WV], 1 (20700)
    CB z16, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    rol byte [WV], 1
    nop
    nop
    nop
    jmp dword [RESUME]
z16:
    ; 17 xchg [WV], edx (20700)
    CB z17, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    xchg [WV], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z17:
    ; 18 xchg dl, [WV + 1] (20700)
    CB z18, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    xchg dl, [WV + 1]
    nop
    nop
    nop
    jmp dword [RESUME]
z18:
    ; 19 xadd [WV], edx (20700)
    CB z19, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    xadd [WV], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z19:
    ; 20 cmpxchg [WV], edx (20700)
    CB z20, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    cmpxchg [WV], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z20:
    ; 21 bts dword [WV], 5 (20700)
    CB z21, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    bts dword [WV], 5
    nop
    nop
    nop
    jmp dword [RESUME]
z21:
    ; 22 btr [WV], edx (20700)
    CB z22, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    btr [WV], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z22:
    ; 23 btc dword [WV], 1 (20700)
    CB z23, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    btc dword [WV], 1
    nop
    nop
    nop
    jmp dword [RESUME]
z23:
    ; 24 bt [WV], edx (20700)
    CB z24, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    bt [WV], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z24:
    ; 25 shld [WV], edx, 4 (20700)
    CB z25, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    shld [WV], edx, 4
    nop
    nop
    nop
    jmp dword [RESUME]
z25:
    ; 26 shrd [WV], dx, 5 (20700)
    CB z26, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    shrd [WV], dx, 5
    nop
    nop
    nop
    jmp dword [RESUME]
z26:
    ; 27 cmp [WV], edx (20700)
    CB z27, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    cmp [WV], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z27:
    ; 28 test [WV], edx (20700)
    CB z28, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    test [WV], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z28:
    ; 29 cmp byte [WV], 4 (20700)
    CB z29, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    cmp byte [WV], 4
    nop
    nop
    nop
    jmp dword [RESUME]
z29:
    ; 30 add edx, [WV] (20700)
    CB z30, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    add edx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z30:
    ; 31 cmp edx, [WV] (20700)
    CB z31, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    cmp edx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z31:
    ; 32 or dl, [WV + 1] (20700)
    CB z32, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    or dl, [WV + 1]
    nop
    nop
    nop
    jmp dword [RESUME]
z32:
    ; 33 imul edx, [WV] (20700)
    CB z33, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    imul edx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z33:
    ; 34 imul edx, [WV], 7 (20700)
    CB z34, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    imul edx, [WV], 7
    nop
    nop
    nop
    jmp dword [RESUME]
z34:
    ; 35 setc byte [WV] (20700)
    CB z35, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    setc byte [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z35:
    ; 36 lea ecx, [WV] (20700)
    CB z36, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lea ecx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z36:
    ; 37 mov [WV - 1], edx (20700)
    CB z37, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov [WV - 1], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z37:
    ; 38 mov [WV + 3], edx (20700)
    CB z38, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov [WV + 3], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z38:
    ; 39 mov ecx, [WV - 2] (20700)
    CB z39, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov ecx, [WV - 2]
    nop
    nop
    nop
    jmp dword [RESUME]
z39:
    ; 40 add [WV + 3], edx (20700)
    CB z40, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    add [WV + 3], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z40:
    ; 41 mov dword [WV], 0x55 (20700)
    CB z41, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov dword [WV], 0x55
    nop
    nop
    nop
    jmp dword [RESUME]
z41:
    ; 42 mov byte [WV + 1], 0x55 (20700)
    CB z42, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov byte [WV + 1], 0x55
    nop
    nop
    nop
    jmp dword [RESUME]
z42:
    ; 43 mov [WV + 4], edx (20700)
    CB z43, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov [WV + 4], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z43:
    ; 44 mov ecx, [WV - 4] (20700)
    CB z44, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov ecx, [WV - 4]
    nop
    nop
    nop
    jmp dword [RESUME]
z44:
    ; 45 lock add [WV], edx (20700)
    CB z45, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lock add [WV], edx
    nop
    nop
    nop
    jmp dword [RESUME]
z45:
    ; 46 lock inc dword [WV] (20700)
    CB z46, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lock inc dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z46:
    ; 47 sar word [WV], cl (20700)
    CB z47, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 3
    sar word [WV], cl
    nop
    nop
    nop
    jmp dword [RESUME]
z47:
    ; 48 push dword [WV] (20700)
    CB z48, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    push dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z48:
    ; 49 pop dword [WV] (20700)
    CB z49, 6, 0
    mov eax, 0x20710
    push dword 7
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    pop dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z49:
    ; 50 push edx (37FFC)
    CB z50, 6, 0
    mov eax, 0x20710
    mov edx, 0x00030005
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    push edx
    nop
    nop
    nop
    jmp dword [RESUME]
z50:
    ; 51 push dword 5 (37FFC)
    CB z51, 6, 0
    mov eax, 0x20710
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    push dword 5
    nop
    nop
    nop
    jmp dword [RESUME]
z51:
    ; 52 push es (37FFC)
    CB z52, 6, 0
    mov eax, 0x20710
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    push es
    nop
    nop
    nop
    jmp dword [RESUME]
z52:
    ; 53 pop ecx (37FFC)
    CB z53, 6, 0
    mov eax, 0x20710
    push dword 7
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    pop ecx
    nop
    nop
    nop
    jmp dword [RESUME]
z53:
    ; 54 pop es (37FFC)
    CB z54, 6, 0
    mov eax, 0x20710
    push dword 0x10
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    pop es
    nop
    nop
    nop
    jmp dword [RESUME]
z54:
    ; 55 pushfd (37FFC)
    CB z55, 6, 0
    mov eax, 0x20710
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    pushfd
    nop
    nop
    nop
    jmp dword [RESUME]
z55:
    ; 56 popfd (37FFC)
    CB z56, 6, 0
    mov eax, 0x20710
    pushfd
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    popfd
    nop
    nop
    nop
    jmp dword [RESUME]
z56:
    ; 57 pusha (37FF0)
    CB z57, 6, 0
    mov eax, 0x20710
    mov ebx, 7
    mov ecx, 0x37FF0
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    pusha
    nop
    nop
    nop
    jmp dword [RESUME]
z57:
    ; 58 pushad (37FFC)
    CB z58, 6, 0
    mov eax, 0x20710
    mov ebx, 7
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    pushad
    nop
    nop
    nop
    jmp dword [RESUME]
z58:
    ; 59 pushad (37FE0)
    CB z59, 6, 0
    mov eax, 0x20710
    mov ebx, 7
    mov ecx, 0x37FE0
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    pushad
    nop
    nop
    nop
    jmp dword [RESUME]
z59:
    ; 60 popad (37FFC)
    CB z60, 6, 0
    mov eax, 0x20710
    pushad
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    popad
    nop
    nop
    nop
    jmp dword [RESUME]
z60:
    ; 61 popad (37FE0)
    CB z61, 6, 0
    mov eax, 0x20710
    pushad
    mov ecx, 0x37FE0
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    popad
    nop
    nop
    nop
    jmp dword [RESUME]
z61:
    ; 62 enter 8, 0 (37FFC)
    CB z62, 6, 0
    mov eax, 0x20710
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    enter 8, 0
    nop
    nop
    nop
    jmp dword [RESUME]
z62:
    ; 63 enter 8, 2 (37FF8)
    CB z63, 6, 0
    mov eax, 0x20710
    mov ebp, 0x37F00
    mov ecx, 0x37FF8
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    enter 8, 2
    nop
    nop
    nop
    jmp dword [RESUME]
z63:
    ; 64 leave (20700)
    CB z64, 6, 0
    mov eax, 0x20710
    mov ebp, WV
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    leave
    nop
    nop
    nop
    jmp dword [RESUME]
z64:
    ; 65 mov [WV], ds (20700)
    CB z65, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov [WV], ds
    nop
    nop
    nop
    jmp dword [RESUME]
z65:
    ; 66 mov ecx, ds (20700)
    CB z66, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov ecx, ds
    nop
    nop
    nop
    jmp dword [RESUME]
z66:
    ; 67 mov es, [WV] (20700)
    CB z67, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mov es, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z67:
    ; 68 les ecx, [WV] (20700)
    CB z68, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    les ecx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z68:
    ; 69 les ecx, [WV] (20704)
    CB z69, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    les ecx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z69:
    ; 70 lds ecx, [WV] (20700)
    CB z70, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lds ecx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z70:
    ; 71 lss esp, [WV + 0x100] (20804)
    CB z71, 6, 0
    mov eax, 0x20710
    mov dword [WV + 0x100], 0x37F00
    mov dword [WV + 0x104], 0x10
    mov ecx, 0x20804
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lss esp, [WV + 0x100]
    nop
    nop
    nop
    jmp dword [RESUME]
z71:
    ; 72 lfs ecx, [WV] (20704)
    CB z72, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lfs ecx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z72:
    ; 73 movsd (20700)
    CB z73, 6, 0
    mov eax, 0x20710
    mov esi, WV
    mov edi, WV + 0x80
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    movsd
    nop
    nop
    nop
    jmp dword [RESUME]
z73:
    ; 74 movsb (20700)
    CB z74, 6, 0
    mov eax, 0x20710
    mov esi, WV + 0x80
    mov edi, WV + 1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    movsb
    nop
    nop
    nop
    jmp dword [RESUME]
z74:
    ; 75 stosw (20700)
    CB z75, 6, 0
    mov eax, 0x20710
    mov edi, WV + 2
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    stosw
    nop
    nop
    nop
    jmp dword [RESUME]
z75:
    ; 76 lodsd (20700)
    CB z76, 6, 0
    mov eax, 0x20710
    mov esi, WV
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lodsd
    nop
    nop
    nop
    jmp dword [RESUME]
z76:
    ; 77 cmpsd (20700)
    CB z77, 6, 0
    mov eax, 0x20710
    mov esi, WV
    mov edi, WV + 0x80
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    cmpsd
    nop
    nop
    nop
    jmp dword [RESUME]
z77:
    ; 78 cmpsb (20700)
    CB z78, 6, 0
    mov eax, 0x20710
    mov esi, WV + 0x80
    mov edi, WV
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    cmpsb
    nop
    nop
    nop
    jmp dword [RESUME]
z78:
    ; 79 scasd (20700)
    CB z79, 6, 0
    mov eax, 0x20710
    mov edi, WV
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    scasd
    nop
    nop
    nop
    jmp dword [RESUME]
z79:
    ; 80 rep movsb (20703)
    CB z80, 6, 0
    mov eax, 0x20710
    mov esi, WV + 0x80
    mov edi, WV
    mov ecx, 0x20703
    mov dr0, ecx
    mov ecx, 0x00030402
    mov dr7, ecx
    mov ecx, 4
    rep movsb
    nop
    nop
    nop
    jmp dword [RESUME]
z80:
    ; 81 rep stosd (20704)
    CB z81, 6, 0
    mov eax, 0x20710
    mov edi, WV
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 2
    rep stosd
    nop
    nop
    nop
    jmp dword [RESUME]
z81:
    ; 82 rep lodsb (20702)
    CB z82, 6, 0
    mov eax, 0x20710
    mov esi, WV
    mov ecx, 0x20702
    mov dr0, ecx
    mov ecx, 0x00030402
    mov dr7, ecx
    mov ecx, 3
    rep lodsb
    nop
    nop
    nop
    jmp dword [RESUME]
z82:
    ; 83 repe cmpsb (20702)
    CB z83, 6, 0
    mov eax, 0x20710
    mov esi, WV
    mov edi, WV
    mov ecx, 0x20702
    mov dr0, ecx
    mov ecx, 0x00030402
    mov dr7, ecx
    mov ecx, 3
    repe cmpsb
    nop
    nop
    nop
    jmp dword [RESUME]
z83:
    ; 84 repne scasb (2070B)
    CB z84, 6, 0
    mov eax, 0x20710
    mov edi, WV + 9
    mov ecx, 0x2070B
    mov dr0, ecx
    mov ecx, 0x00030402
    mov dr7, ecx
    mov ecx, 3
    repne scasb
    nop
    nop
    nop
    jmp dword [RESUME]
z84:
    ; 85 mul dword [WV] (20700)
    CB z85, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    mul dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z85:
    ; 86 div dword [WV] (20700)
    CB z86, 6, 0
    mov eax, 0x20710
    xor edx, edx
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    div dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z86:
    ; 87 idiv word [WV] (20700)
    CB z87, 6, 0
    mov eax, 0x20710
    xor edx, edx
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    idiv word [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z87:
    ; 88 bound ecx, [WV] (20700)
    CB z88, 6, 0
    mov eax, 0x20710
    mov dword [WV + 4], 0x20
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x10
    bound ecx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z88:
    ; 89 bound ecx, [WV] (20704)
    CB z89, 6, 0
    mov eax, 0x20710
    mov dword [WV + 4], 0x20
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x10
    bound ecx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z89:
    ; 90 sgdt [WV] (20700)
    CB z90, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    sgdt [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z90:
    ; 91 sgdt [WV] (20704)
    CB z91, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    sgdt [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z91:
    ; 92 sidt [WV] (20700)
    CB z92, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    sidt [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z92:
    ; 93 smsw [WV] (20700)
    CB z93, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    smsw [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z93:
    ; 94 sldt [WV] (20700)
    CB z94, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    sldt [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z94:
    ; 95 str [WV] (20700)
    CB z95, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    str [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z95:
    ; 96 lgdt [WV + 0x40] (20740)
    CB z96, 6, 0
    mov eax, 0x20710
    sgdt [WV + 0x40]
    mov ecx, 0x20740
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lgdt [WV + 0x40]
    nop
    nop
    nop
    jmp dword [RESUME]
z96:
    ; 97 lidt [WV + 0x40] (20744)
    CB z97, 6, 0
    mov eax, 0x20710
    sidt [WV + 0x40]
    mov ecx, 0x20744
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lidt [WV + 0x40]
    nop
    nop
    nop
    jmp dword [RESUME]
z97:
    ; 98 lmsw [WV] (20700)
    CB z98, 6, 0
    mov eax, 0x20710
    smsw [WV]
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lmsw [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z98:
    ; 99 lldt [WV] (20700)
    CB z99, 6, 0
    mov eax, 0x20710
    mov dword [WV], 0
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lldt [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z99:
    ; 100 lar ecx, [WV] (20700)
    CB z100, 6, 0
    mov eax, 0x20710
    mov dword [WV], 8
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lar ecx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z100:
    ; 101 lsl ecx, [WV] (20700)
    CB z101, 6, 0
    mov eax, 0x20710
    mov dword [WV], 8
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    lsl ecx, [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z101:
    ; 102 verr [WV] (20700)
    CB z102, 6, 0
    mov eax, 0x20710
    mov dword [WV], 8
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    verr [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z102:
    ; 103 arpl [WV], dx (20700)
    CB z103, 6, 0
    mov eax, 0x20710
    mov edx, 3
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    arpl [WV], dx
    nop
    nop
    nop
    jmp dword [RESUME]
z103:
    ; 104 fst dword [WV] (20700)
    CB z104, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fst dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z104:
    ; 105 fstp dword [WV] (20700)
    CB z105, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fstp dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z105:
    ; 106 fst qword [WV] (20700)
    CB z106, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fst qword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z106:
    ; 107 fstp qword [WV] (20700)
    CB z107, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fstp qword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z107:
    ; 108 fstp tword [WV] (20700)
    CB z108, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fstp tword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z108:
    ; 109 fist word [WV] (20700)
    CB z109, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fist word [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z109:
    ; 110 fistp word [WV] (20700)
    CB z110, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fistp word [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z110:
    ; 111 fist dword [WV] (20700)
    CB z111, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fist dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z111:
    ; 112 fistp dword [WV] (20700)
    CB z112, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fistp dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z112:
    ; 113 fistp qword [WV] (20700)
    CB z113, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fistp qword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z113:
    ; 114 fbstp [WV] (20700)
    CB z114, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fbstp [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z114:
    ; 115 fnstcw [WV] (20700)
    CB z115, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fnstcw [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z115:
    ; 116 fnstsw [WV] (20700)
    CB z116, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fnstsw [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z116:
    ; 117 fld dword [WV] (20700)
    CB z117, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fld dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z117:
    ; 118 fld qword [WV] (20700)
    CB z118, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov dword [WV + 4], 0x3FF00000
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fld qword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z118:
    ; 119 fld tword [WV] (20700)
    CB z119, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fld tword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z119:
    ; 120 fild word [WV] (20700)
    CB z120, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fild word [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z120:
    ; 121 fild dword [WV] (20700)
    CB z121, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fild dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z121:
    ; 122 fild qword [WV] (20700)
    CB z122, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fild qword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z122:
    ; 123 fadd dword [WV] (20700)
    CB z123, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fadd dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z123:
    ; 124 fmul qword [WV] (20700)
    CB z124, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov dword [WV + 4], 0x3FF00000
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fmul qword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z124:
    ; 125 fiadd dword [WV] (20700)
    CB z125, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fiadd dword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z125:
    ; 126 ficomp word [WV] (20700)
    CB z126, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    ficomp word [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z126:
    ; 127 fcomp qword [WV] (20700)
    CB z127, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov dword [WV + 4], 0x3FF00000
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fcomp qword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z127:
    ; 128 fldcw [WV] (20700)
    CB z128, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov word [WV], 0x37F
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fldcw [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z128:
    ; 129 fnstenv [WV] (20700)
    CB z129, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fnstenv [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z129:
    ; 130 fst qword [WV] (20704)
    CB z130, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fst qword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z130:
    ; 131 fstp tword [WV] (20704)
    CB z131, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fstp tword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z131:
    ; 132 fstp tword [WV] (20708)
    CB z132, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20708
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fstp tword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z132:
    ; 133 fld qword [WV] (20704)
    CB z133, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fld qword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z133:
    ; 134 fld tword [WV] (20708)
    CB z134, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20708
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fld tword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z134:
    ; 135 fistp qword [WV] (20704)
    CB z135, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fistp qword [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z135:
    ; 136 fnstenv [WV] (20718)
    CB z136, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20718
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fnstenv [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z136:
    ; 137 fnsave [WV] (20700)
    CB z137, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fnsave [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z137:
    ; 138 fnsave [WV] (20768)
    CB z138, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    mov ecx, 0x20768
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fnsave [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z138:
    ; 139 fldenv [WV] (20708)
    CB z139, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    fnstenv [WV]
    mov ecx, 0x20708
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    fldenv [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z139:
    ; 140 frstor [WV] (2071C)
    CB z140, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    fnsave [WV]
    mov ecx, 0x2071C
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    frstor [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z140:
    ; 141 frstor [WV] (20768)
    CB z141, 6, 0
    mov eax, 0x20710
    fninit
    fld1
    fnsave [WV]
    mov ecx, 0x20768
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    frstor [WV]
    nop
    nop
    nop
    jmp dword [RESUME]
z141:
    ; 142 call near @next (37FFC)
    CB z142, 6, 0
    mov eax, 0x20710
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    call near n142
n142:
    nop
    nop
    nop
    jmp dword [RESUME]
z142:
    ; 143 jmp near @next (20700)
    CB z143, 6, 0
    mov eax, 0x20710
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp near n143
n143:
    nop
    nop
    nop
    jmp dword [RESUME]
z143:
    ; 144 int3 (37FF4)
    CB z144, 6, 0
    mov eax, 0x20710
    mov ecx, 0x37FF4
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    int3
    nop
    nop
    nop
    jmp dword [RESUME]
z144:

    mov al, 1
    out STATUS_PORT, al
    hlt
