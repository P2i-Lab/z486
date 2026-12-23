; p2i_dbacc2: the same, the next instruction on a page that is not there (fetchord). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; a data breakpoint on every kind of access, in front of an absent page. which event comes first: single step, interrupt, breakpoints, a page fault of the next instruction's fetch; a fault behind MOV SS; single steps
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
    SNIP sa1, sb1, sc1
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa1:
    mov [WV], edx
sb1:
    TAIL
sc1:
z1:
    ; 2 mov [WV + 3], dl (20700)
    CB z2, 6, 0
    SNIP sa2, sb2, sc2
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa2:
    mov [WV + 3], dl
sb2:
    TAIL
sc2:
z2:
    ; 3 mov [WV + 2], dx (20700)
    CB z3, 6, 0
    SNIP sa3, sb3, sc3
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa3:
    mov [WV + 2], dx
sb3:
    TAIL
sc3:
z3:
    ; 4 mov ecx, [WV] (20700)
    CB z4, 6, 0
    SNIP sa4, sb4, sc4
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa4:
    mov ecx, [WV]
sb4:
    TAIL
sc4:
z4:
    ; 5 movzx ecx, byte [WV + 3] (20700)
    CB z5, 6, 0
    SNIP sa5, sb5, sc5
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa5:
    movzx ecx, byte [WV + 3]
sb5:
    TAIL
sc5:
z5:
    ; 6 movsx ecx, word [WV + 2] (20700)
    CB z6, 6, 0
    SNIP sa6, sb6, sc6
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa6:
    movsx ecx, word [WV + 2]
sb6:
    TAIL
sc6:
z6:
    ; 7 add [WV], edx (20700)
    CB z7, 6, 0
    SNIP sa7, sb7, sc7
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa7:
    add [WV], edx
sb7:
    TAIL
sc7:
z7:
    ; 8 add byte [WV + 1], 5 (20700)
    CB z8, 6, 0
    SNIP sa8, sb8, sc8
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa8:
    add byte [WV + 1], 5
sb8:
    TAIL
sc8:
z8:
    ; 9 adc [WV], dx (20700)
    CB z9, 6, 0
    SNIP sa9, sb9, sc9
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa9:
    adc [WV], dx
sb9:
    TAIL
sc9:
z9:
    ; 10 sub dword [WV], 1 (20700)
    CB z10, 6, 0
    SNIP sa10, sb10, sc10
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa10:
    sub dword [WV], 1
sb10:
    TAIL
sc10:
z10:
    ; 11 inc dword [WV] (20700)
    CB z11, 6, 0
    SNIP sa11, sb11, sc11
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa11:
    inc dword [WV]
sb11:
    TAIL
sc11:
z11:
    ; 12 dec byte [WV + 2] (20700)
    CB z12, 6, 0
    SNIP sa12, sb12, sc12
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa12:
    dec byte [WV + 2]
sb12:
    TAIL
sc12:
z12:
    ; 13 not dword [WV] (20700)
    CB z13, 6, 0
    SNIP sa13, sb13, sc13
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa13:
    not dword [WV]
sb13:
    TAIL
sc13:
z13:
    ; 14 neg word [WV] (20700)
    CB z14, 6, 0
    SNIP sa14, sb14, sc14
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa14:
    neg word [WV]
sb14:
    TAIL
sc14:
z14:
    ; 15 shl dword [WV], 3 (20700)
    CB z15, 6, 0
    SNIP sa15, sb15, sc15
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa15:
    shl dword [WV], 3
sb15:
    TAIL
sc15:
z15:
    ; 16 rol byte [WV], 1 (20700)
    CB z16, 6, 0
    SNIP sa16, sb16, sc16
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa16:
    rol byte [WV], 1
sb16:
    TAIL
sc16:
z16:
    ; 17 xchg [WV], edx (20700)
    CB z17, 6, 0
    SNIP sa17, sb17, sc17
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa17:
    xchg [WV], edx
sb17:
    TAIL
sc17:
z17:
    ; 18 xchg dl, [WV + 1] (20700)
    CB z18, 6, 0
    SNIP sa18, sb18, sc18
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa18:
    xchg dl, [WV + 1]
sb18:
    TAIL
sc18:
z18:
    ; 19 xadd [WV], edx (20700)
    CB z19, 6, 0
    SNIP sa19, sb19, sc19
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa19:
    xadd [WV], edx
sb19:
    TAIL
sc19:
z19:
    ; 20 cmpxchg [WV], edx (20700)
    CB z20, 6, 0
    SNIP sa20, sb20, sc20
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa20:
    cmpxchg [WV], edx
sb20:
    TAIL
sc20:
z20:
    ; 21 bts dword [WV], 5 (20700)
    CB z21, 6, 0
    SNIP sa21, sb21, sc21
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa21:
    bts dword [WV], 5
sb21:
    TAIL
sc21:
z21:
    ; 22 btr [WV], edx (20700)
    CB z22, 6, 0
    SNIP sa22, sb22, sc22
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa22:
    btr [WV], edx
sb22:
    TAIL
sc22:
z22:
    ; 23 btc dword [WV], 1 (20700)
    CB z23, 6, 0
    SNIP sa23, sb23, sc23
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa23:
    btc dword [WV], 1
sb23:
    TAIL
sc23:
z23:
    ; 24 bt [WV], edx (20700)
    CB z24, 6, 0
    SNIP sa24, sb24, sc24
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa24:
    bt [WV], edx
sb24:
    TAIL
sc24:
z24:
    ; 25 shld [WV], edx, 4 (20700)
    CB z25, 6, 0
    SNIP sa25, sb25, sc25
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa25:
    shld [WV], edx, 4
sb25:
    TAIL
sc25:
z25:
    ; 26 shrd [WV], dx, 5 (20700)
    CB z26, 6, 0
    SNIP sa26, sb26, sc26
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa26:
    shrd [WV], dx, 5
sb26:
    TAIL
sc26:
z26:
    ; 27 cmp [WV], edx (20700)
    CB z27, 6, 0
    SNIP sa27, sb27, sc27
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa27:
    cmp [WV], edx
sb27:
    TAIL
sc27:
z27:
    ; 28 test [WV], edx (20700)
    CB z28, 6, 0
    SNIP sa28, sb28, sc28
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa28:
    test [WV], edx
sb28:
    TAIL
sc28:
z28:
    ; 29 cmp byte [WV], 4 (20700)
    CB z29, 6, 0
    SNIP sa29, sb29, sc29
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa29:
    cmp byte [WV], 4
sb29:
    TAIL
sc29:
z29:
    ; 30 add edx, [WV] (20700)
    CB z30, 6, 0
    SNIP sa30, sb30, sc30
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa30:
    add edx, [WV]
sb30:
    TAIL
sc30:
z30:
    ; 31 cmp edx, [WV] (20700)
    CB z31, 6, 0
    SNIP sa31, sb31, sc31
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa31:
    cmp edx, [WV]
sb31:
    TAIL
sc31:
z31:
    ; 32 or dl, [WV + 1] (20700)
    CB z32, 6, 0
    SNIP sa32, sb32, sc32
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa32:
    or dl, [WV + 1]
sb32:
    TAIL
sc32:
z32:
    ; 33 imul edx, [WV] (20700)
    CB z33, 6, 0
    SNIP sa33, sb33, sc33
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa33:
    imul edx, [WV]
sb33:
    TAIL
sc33:
z33:
    ; 34 imul edx, [WV], 7 (20700)
    CB z34, 6, 0
    SNIP sa34, sb34, sc34
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa34:
    imul edx, [WV], 7
sb34:
    TAIL
sc34:
z34:
    ; 35 setc byte [WV] (20700)
    CB z35, 6, 0
    SNIP sa35, sb35, sc35
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa35:
    setc byte [WV]
sb35:
    TAIL
sc35:
z35:
    ; 36 lea ecx, [WV] (20700)
    CB z36, 6, 0
    SNIP sa36, sb36, sc36
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa36:
    lea ecx, [WV]
sb36:
    TAIL
sc36:
z36:
    ; 37 mov [WV - 1], edx (20700)
    CB z37, 6, 0
    SNIP sa37, sb37, sc37
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa37:
    mov [WV - 1], edx
sb37:
    TAIL
sc37:
z37:
    ; 38 mov [WV + 3], edx (20700)
    CB z38, 6, 0
    SNIP sa38, sb38, sc38
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa38:
    mov [WV + 3], edx
sb38:
    TAIL
sc38:
z38:
    ; 39 mov ecx, [WV - 2] (20700)
    CB z39, 6, 0
    SNIP sa39, sb39, sc39
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa39:
    mov ecx, [WV - 2]
sb39:
    TAIL
sc39:
z39:
    ; 40 add [WV + 3], edx (20700)
    CB z40, 6, 0
    SNIP sa40, sb40, sc40
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa40:
    add [WV + 3], edx
sb40:
    TAIL
sc40:
z40:
    ; 41 mov dword [WV], 0x55 (20700)
    CB z41, 6, 0
    SNIP sa41, sb41, sc41
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa41:
    mov dword [WV], 0x55
sb41:
    TAIL
sc41:
z41:
    ; 42 mov byte [WV + 1], 0x55 (20700)
    CB z42, 6, 0
    SNIP sa42, sb42, sc42
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa42:
    mov byte [WV + 1], 0x55
sb42:
    TAIL
sc42:
z42:
    ; 43 mov [WV + 4], edx (20700)
    CB z43, 6, 0
    SNIP sa43, sb43, sc43
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa43:
    mov [WV + 4], edx
sb43:
    TAIL
sc43:
z43:
    ; 44 mov ecx, [WV - 4] (20700)
    CB z44, 6, 0
    SNIP sa44, sb44, sc44
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa44:
    mov ecx, [WV - 4]
sb44:
    TAIL
sc44:
z44:
    ; 45 lock add [WV], edx (20700)
    CB z45, 6, 0
    SNIP sa45, sb45, sc45
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa45:
    lock add [WV], edx
sb45:
    TAIL
sc45:
z45:
    ; 46 lock inc dword [WV] (20700)
    CB z46, 6, 0
    SNIP sa46, sb46, sc46
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa46:
    lock inc dword [WV]
sb46:
    TAIL
sc46:
z46:
    ; 47 sar word [WV], cl (20700)
    CB z47, 6, 0
    SNIP sa47, sb47, sc47
    mov edx, 0x00030005
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 3
    jmp eax
sa47:
    sar word [WV], cl
sb47:
    TAIL
sc47:
z47:
    ; 48 push dword [WV] (20700)
    CB z48, 6, 0
    SNIP sa48, sb48, sc48
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa48:
    push dword [WV]
sb48:
    TAIL
sc48:
z48:
    ; 49 pop dword [WV] (20700)
    CB z49, 6, 0
    SNIP sa49, sb49, sc49
    push dword 7
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa49:
    pop dword [WV]
sb49:
    TAIL
sc49:
z49:
    ; 50 push edx (37FFC)
    CB z50, 6, 0
    SNIP sa50, sb50, sc50
    mov edx, 0x00030005
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa50:
    push edx
sb50:
    TAIL
sc50:
z50:
    ; 51 push dword 5 (37FFC)
    CB z51, 6, 0
    SNIP sa51, sb51, sc51
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa51:
    push dword 5
sb51:
    TAIL
sc51:
z51:
    ; 52 push es (37FFC)
    CB z52, 6, 0
    SNIP sa52, sb52, sc52
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa52:
    push es
sb52:
    TAIL
sc52:
z52:
    ; 53 pop ecx (37FFC)
    CB z53, 6, 0
    SNIP sa53, sb53, sc53
    push dword 7
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa53:
    pop ecx
sb53:
    TAIL
sc53:
z53:
    ; 54 pop es (37FFC)
    CB z54, 6, 0
    SNIP sa54, sb54, sc54
    push dword 0x10
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa54:
    pop es
sb54:
    TAIL
sc54:
z54:
    ; 55 pushfd (37FFC)
    CB z55, 6, 0
    SNIP sa55, sb55, sc55
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa55:
    pushfd
sb55:
    TAIL
sc55:
z55:
    ; 56 popfd (37FFC)
    CB z56, 6, 0
    SNIP sa56, sb56, sc56
    pushfd
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa56:
    popfd
sb56:
    TAIL
sc56:
z56:
    ; 57 pusha (37FF0)
    CB z57, 6, 0
    SNIP sa57, sb57, sc57
    mov ebx, 7
    mov ecx, 0x37FF0
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa57:
    pusha
sb57:
    TAIL
sc57:
z57:
    ; 58 pushad (37FFC)
    CB z58, 6, 0
    SNIP sa58, sb58, sc58
    mov ebx, 7
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa58:
    pushad
sb58:
    TAIL
sc58:
z58:
    ; 59 pushad (37FE0)
    CB z59, 6, 0
    SNIP sa59, sb59, sc59
    mov ebx, 7
    mov ecx, 0x37FE0
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa59:
    pushad
sb59:
    TAIL
sc59:
z59:
    ; 60 popad (37FFC)
    CB z60, 6, 0
    SNIP sa60, sb60, sc60
    pushad
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa60:
    popad
sb60:
    TAIL
sc60:
z60:
    ; 61 popad (37FE0)
    CB z61, 6, 0
    SNIP sa61, sb61, sc61
    pushad
    mov ecx, 0x37FE0
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa61:
    popad
sb61:
    TAIL
sc61:
z61:
    ; 62 enter 8, 0 (37FFC)
    CB z62, 6, 0
    SNIP sa62, sb62, sc62
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa62:
    enter 8, 0
sb62:
    TAIL
sc62:
z62:
    ; 63 enter 8, 2 (37FF8)
    CB z63, 6, 0
    SNIP sa63, sb63, sc63
    mov ebp, 0x37F00
    mov ecx, 0x37FF8
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa63:
    enter 8, 2
sb63:
    TAIL
sc63:
z63:
    ; 64 leave (20700)
    CB z64, 6, 0
    SNIP sa64, sb64, sc64
    mov ebp, WV
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa64:
    leave
sb64:
    TAIL
sc64:
z64:
    ; 65 mov [WV], ds (20700)
    CB z65, 6, 0
    SNIP sa65, sb65, sc65
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa65:
    mov [WV], ds
sb65:
    TAIL
sc65:
z65:
    ; 66 mov ecx, ds (20700)
    CB z66, 6, 0
    SNIP sa66, sb66, sc66
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa66:
    mov ecx, ds
sb66:
    TAIL
sc66:
z66:
    ; 67 mov es, [WV] (20700)
    CB z67, 6, 0
    SNIP sa67, sb67, sc67
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa67:
    mov es, [WV]
sb67:
    TAIL
sc67:
z67:
    ; 68 les ecx, [WV] (20700)
    CB z68, 6, 0
    SNIP sa68, sb68, sc68
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa68:
    les ecx, [WV]
sb68:
    TAIL
sc68:
z68:
    ; 69 les ecx, [WV] (20704)
    CB z69, 6, 0
    SNIP sa69, sb69, sc69
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa69:
    les ecx, [WV]
sb69:
    TAIL
sc69:
z69:
    ; 70 lds ecx, [WV] (20700)
    CB z70, 6, 0
    SNIP sa70, sb70, sc70
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa70:
    lds ecx, [WV]
sb70:
    TAIL
sc70:
z70:
    ; 71 lss esp, [WV + 0x100] (20804)
    CB z71, 6, 0
    SNIP sa71, sb71, sc71
    mov dword [WV + 0x100], 0x37F00
    mov dword [WV + 0x104], 0x10
    mov ecx, 0x20804
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa71:
    lss esp, [WV + 0x100]
sb71:
    TAIL
sc71:
z71:
    ; 72 lfs ecx, [WV] (20704)
    CB z72, 6, 0
    SNIP sa72, sb72, sc72
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa72:
    lfs ecx, [WV]
sb72:
    TAIL
sc72:
z72:
    ; 73 movsd (20700)
    CB z73, 6, 0
    SNIP sa73, sb73, sc73
    mov esi, WV
    mov edi, WV + 0x80
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa73:
    movsd
sb73:
    TAIL
sc73:
z73:
    ; 74 movsb (20700)
    CB z74, 6, 0
    SNIP sa74, sb74, sc74
    mov esi, WV + 0x80
    mov edi, WV + 1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa74:
    movsb
sb74:
    TAIL
sc74:
z74:
    ; 75 stosw (20700)
    CB z75, 6, 0
    SNIP sa75, sb75, sc75
    mov edi, WV + 2
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa75:
    stosw
sb75:
    TAIL
sc75:
z75:
    ; 76 lodsd (20700)
    CB z76, 6, 0
    SNIP sa76, sb76, sc76
    mov esi, WV
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa76:
    lodsd
sb76:
    TAIL
sc76:
z76:
    ; 77 cmpsd (20700)
    CB z77, 6, 0
    SNIP sa77, sb77, sc77
    mov esi, WV
    mov edi, WV + 0x80
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa77:
    cmpsd
sb77:
    TAIL
sc77:
z77:
    ; 78 cmpsb (20700)
    CB z78, 6, 0
    SNIP sa78, sb78, sc78
    mov esi, WV + 0x80
    mov edi, WV
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa78:
    cmpsb
sb78:
    TAIL
sc78:
z78:
    ; 79 scasd (20700)
    CB z79, 6, 0
    SNIP sa79, sb79, sc79
    mov edi, WV
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa79:
    scasd
sb79:
    TAIL
sc79:
z79:
    ; 80 rep movsb (20703)
    CB z80, 6, 0
    SNIP sa80, sb80, sc80
    mov esi, WV + 0x80
    mov edi, WV
    mov ecx, 0x20703
    mov dr0, ecx
    mov ecx, 0x00030402
    mov dr7, ecx
    mov ecx, 4
    jmp eax
sa80:
    rep movsb
sb80:
    TAIL
sc80:
z80:
    ; 81 rep stosd (20704)
    CB z81, 6, 0
    SNIP sa81, sb81, sc81
    mov edi, WV
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 2
    jmp eax
sa81:
    rep stosd
sb81:
    TAIL
sc81:
z81:
    ; 82 rep lodsb (20702)
    CB z82, 6, 0
    SNIP sa82, sb82, sc82
    mov esi, WV
    mov ecx, 0x20702
    mov dr0, ecx
    mov ecx, 0x00030402
    mov dr7, ecx
    mov ecx, 3
    jmp eax
sa82:
    rep lodsb
sb82:
    TAIL
sc82:
z82:
    ; 83 repe cmpsb (20702)
    CB z83, 6, 0
    SNIP sa83, sb83, sc83
    mov esi, WV
    mov edi, WV
    mov ecx, 0x20702
    mov dr0, ecx
    mov ecx, 0x00030402
    mov dr7, ecx
    mov ecx, 3
    jmp eax
sa83:
    repe cmpsb
sb83:
    TAIL
sc83:
z83:
    ; 84 repne scasb (2070B)
    CB z84, 6, 0
    SNIP sa84, sb84, sc84
    mov edi, WV + 9
    mov ecx, 0x2070B
    mov dr0, ecx
    mov ecx, 0x00030402
    mov dr7, ecx
    mov ecx, 3
    jmp eax
sa84:
    repne scasb
sb84:
    TAIL
sc84:
z84:
    ; 85 mul dword [WV] (20700)
    CB z85, 6, 0
    SNIP sa85, sb85, sc85
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa85:
    mul dword [WV]
sb85:
    TAIL
sc85:
z85:
    ; 86 div dword [WV] (20700)
    CB z86, 6, 0
    SNIP sa86, sb86, sc86
    xor edx, edx
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa86:
    div dword [WV]
sb86:
    TAIL
sc86:
z86:
    ; 87 idiv word [WV] (20700)
    CB z87, 6, 0
    SNIP sa87, sb87, sc87
    xor edx, edx
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa87:
    idiv word [WV]
sb87:
    TAIL
sc87:
z87:
    ; 88 bound ecx, [WV] (20700)
    CB z88, 6, 0
    SNIP sa88, sb88, sc88
    mov dword [WV + 4], 0x20
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x10
    jmp eax
sa88:
    bound ecx, [WV]
sb88:
    TAIL
sc88:
z88:
    ; 89 bound ecx, [WV] (20704)
    CB z89, 6, 0
    SNIP sa89, sb89, sc89
    mov dword [WV + 4], 0x20
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x10
    jmp eax
sa89:
    bound ecx, [WV]
sb89:
    TAIL
sc89:
z89:
    ; 90 sgdt [WV] (20700)
    CB z90, 6, 0
    SNIP sa90, sb90, sc90
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa90:
    sgdt [WV]
sb90:
    TAIL
sc90:
z90:
    ; 91 sgdt [WV] (20704)
    CB z91, 6, 0
    SNIP sa91, sb91, sc91
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa91:
    sgdt [WV]
sb91:
    TAIL
sc91:
z91:
    ; 92 sidt [WV] (20700)
    CB z92, 6, 0
    SNIP sa92, sb92, sc92
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa92:
    sidt [WV]
sb92:
    TAIL
sc92:
z92:
    ; 93 smsw [WV] (20700)
    CB z93, 6, 0
    SNIP sa93, sb93, sc93
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa93:
    smsw [WV]
sb93:
    TAIL
sc93:
z93:
    ; 94 sldt [WV] (20700)
    CB z94, 6, 0
    SNIP sa94, sb94, sc94
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa94:
    sldt [WV]
sb94:
    TAIL
sc94:
z94:
    ; 95 str [WV] (20700)
    CB z95, 6, 0
    SNIP sa95, sb95, sc95
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa95:
    str [WV]
sb95:
    TAIL
sc95:
z95:
    ; 96 lgdt [WV + 0x40] (20740)
    CB z96, 6, 0
    SNIP sa96, sb96, sc96
    sgdt [WV + 0x40]
    mov ecx, 0x20740
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa96:
    lgdt [WV + 0x40]
sb96:
    TAIL
sc96:
z96:
    ; 97 lidt [WV + 0x40] (20744)
    CB z97, 6, 0
    SNIP sa97, sb97, sc97
    sidt [WV + 0x40]
    mov ecx, 0x20744
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa97:
    lidt [WV + 0x40]
sb97:
    TAIL
sc97:
z97:
    ; 98 lmsw [WV] (20700)
    CB z98, 6, 0
    SNIP sa98, sb98, sc98
    smsw [WV]
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa98:
    lmsw [WV]
sb98:
    TAIL
sc98:
z98:
    ; 99 lldt [WV] (20700)
    CB z99, 6, 0
    SNIP sa99, sb99, sc99
    mov dword [WV], 0
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa99:
    lldt [WV]
sb99:
    TAIL
sc99:
z99:
    ; 100 lar ecx, [WV] (20700)
    CB z100, 6, 0
    SNIP sa100, sb100, sc100
    mov dword [WV], 8
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa100:
    lar ecx, [WV]
sb100:
    TAIL
sc100:
z100:
    ; 101 lsl ecx, [WV] (20700)
    CB z101, 6, 0
    SNIP sa101, sb101, sc101
    mov dword [WV], 8
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa101:
    lsl ecx, [WV]
sb101:
    TAIL
sc101:
z101:
    ; 102 verr [WV] (20700)
    CB z102, 6, 0
    SNIP sa102, sb102, sc102
    mov dword [WV], 8
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa102:
    verr [WV]
sb102:
    TAIL
sc102:
z102:
    ; 103 arpl [WV], dx (20700)
    CB z103, 6, 0
    SNIP sa103, sb103, sc103
    mov edx, 3
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa103:
    arpl [WV], dx
sb103:
    TAIL
sc103:
z103:
    ; 104 fst dword [WV] (20700)
    CB z104, 6, 0
    SNIP sa104, sb104, sc104
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa104:
    fst dword [WV]
sb104:
    TAIL
sc104:
z104:
    ; 105 fstp dword [WV] (20700)
    CB z105, 6, 0
    SNIP sa105, sb105, sc105
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa105:
    fstp dword [WV]
sb105:
    TAIL
sc105:
z105:
    ; 106 fst qword [WV] (20700)
    CB z106, 6, 0
    SNIP sa106, sb106, sc106
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa106:
    fst qword [WV]
sb106:
    TAIL
sc106:
z106:
    ; 107 fstp qword [WV] (20700)
    CB z107, 6, 0
    SNIP sa107, sb107, sc107
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa107:
    fstp qword [WV]
sb107:
    TAIL
sc107:
z107:
    ; 108 fstp tword [WV] (20700)
    CB z108, 6, 0
    SNIP sa108, sb108, sc108
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa108:
    fstp tword [WV]
sb108:
    TAIL
sc108:
z108:
    ; 109 fist word [WV] (20700)
    CB z109, 6, 0
    SNIP sa109, sb109, sc109
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa109:
    fist word [WV]
sb109:
    TAIL
sc109:
z109:
    ; 110 fistp word [WV] (20700)
    CB z110, 6, 0
    SNIP sa110, sb110, sc110
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa110:
    fistp word [WV]
sb110:
    TAIL
sc110:
z110:
    ; 111 fist dword [WV] (20700)
    CB z111, 6, 0
    SNIP sa111, sb111, sc111
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa111:
    fist dword [WV]
sb111:
    TAIL
sc111:
z111:
    ; 112 fistp dword [WV] (20700)
    CB z112, 6, 0
    SNIP sa112, sb112, sc112
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa112:
    fistp dword [WV]
sb112:
    TAIL
sc112:
z112:
    ; 113 fistp qword [WV] (20700)
    CB z113, 6, 0
    SNIP sa113, sb113, sc113
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa113:
    fistp qword [WV]
sb113:
    TAIL
sc113:
z113:
    ; 114 fbstp [WV] (20700)
    CB z114, 6, 0
    SNIP sa114, sb114, sc114
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa114:
    fbstp [WV]
sb114:
    TAIL
sc114:
z114:
    ; 115 fnstcw [WV] (20700)
    CB z115, 6, 0
    SNIP sa115, sb115, sc115
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa115:
    fnstcw [WV]
sb115:
    TAIL
sc115:
z115:
    ; 116 fnstsw [WV] (20700)
    CB z116, 6, 0
    SNIP sa116, sb116, sc116
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa116:
    fnstsw [WV]
sb116:
    TAIL
sc116:
z116:
    ; 117 fld dword [WV] (20700)
    CB z117, 6, 0
    SNIP sa117, sb117, sc117
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa117:
    fld dword [WV]
sb117:
    TAIL
sc117:
z117:
    ; 118 fld qword [WV] (20700)
    CB z118, 6, 0
    SNIP sa118, sb118, sc118
    fninit
    fld1
    mov dword [WV + 4], 0x3FF00000
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa118:
    fld qword [WV]
sb118:
    TAIL
sc118:
z118:
    ; 119 fld tword [WV] (20700)
    CB z119, 6, 0
    SNIP sa119, sb119, sc119
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa119:
    fld tword [WV]
sb119:
    TAIL
sc119:
z119:
    ; 120 fild word [WV] (20700)
    CB z120, 6, 0
    SNIP sa120, sb120, sc120
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa120:
    fild word [WV]
sb120:
    TAIL
sc120:
z120:
    ; 121 fild dword [WV] (20700)
    CB z121, 6, 0
    SNIP sa121, sb121, sc121
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa121:
    fild dword [WV]
sb121:
    TAIL
sc121:
z121:
    ; 122 fild qword [WV] (20700)
    CB z122, 6, 0
    SNIP sa122, sb122, sc122
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa122:
    fild qword [WV]
sb122:
    TAIL
sc122:
z122:
    ; 123 fadd dword [WV] (20700)
    CB z123, 6, 0
    SNIP sa123, sb123, sc123
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa123:
    fadd dword [WV]
sb123:
    TAIL
sc123:
z123:
    ; 124 fmul qword [WV] (20700)
    CB z124, 6, 0
    SNIP sa124, sb124, sc124
    fninit
    fld1
    mov dword [WV + 4], 0x3FF00000
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa124:
    fmul qword [WV]
sb124:
    TAIL
sc124:
z124:
    ; 125 fiadd dword [WV] (20700)
    CB z125, 6, 0
    SNIP sa125, sb125, sc125
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa125:
    fiadd dword [WV]
sb125:
    TAIL
sc125:
z125:
    ; 126 ficomp word [WV] (20700)
    CB z126, 6, 0
    SNIP sa126, sb126, sc126
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa126:
    ficomp word [WV]
sb126:
    TAIL
sc126:
z126:
    ; 127 fcomp qword [WV] (20700)
    CB z127, 6, 0
    SNIP sa127, sb127, sc127
    fninit
    fld1
    mov dword [WV + 4], 0x3FF00000
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa127:
    fcomp qword [WV]
sb127:
    TAIL
sc127:
z127:
    ; 128 fldcw [WV] (20700)
    CB z128, 6, 0
    SNIP sa128, sb128, sc128
    fninit
    fld1
    mov word [WV], 0x37F
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa128:
    fldcw [WV]
sb128:
    TAIL
sc128:
z128:
    ; 129 fnstenv [WV] (20700)
    CB z129, 6, 0
    SNIP sa129, sb129, sc129
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa129:
    fnstenv [WV]
sb129:
    TAIL
sc129:
z129:
    ; 130 fst qword [WV] (20704)
    CB z130, 6, 0
    SNIP sa130, sb130, sc130
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa130:
    fst qword [WV]
sb130:
    TAIL
sc130:
z130:
    ; 131 fstp tword [WV] (20704)
    CB z131, 6, 0
    SNIP sa131, sb131, sc131
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa131:
    fstp tword [WV]
sb131:
    TAIL
sc131:
z131:
    ; 132 fstp tword [WV] (20708)
    CB z132, 6, 0
    SNIP sa132, sb132, sc132
    fninit
    fld1
    mov ecx, 0x20708
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa132:
    fstp tword [WV]
sb132:
    TAIL
sc132:
z132:
    ; 133 fld qword [WV] (20704)
    CB z133, 6, 0
    SNIP sa133, sb133, sc133
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa133:
    fld qword [WV]
sb133:
    TAIL
sc133:
z133:
    ; 134 fld tword [WV] (20708)
    CB z134, 6, 0
    SNIP sa134, sb134, sc134
    fninit
    fld1
    mov ecx, 0x20708
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa134:
    fld tword [WV]
sb134:
    TAIL
sc134:
z134:
    ; 135 fistp qword [WV] (20704)
    CB z135, 6, 0
    SNIP sa135, sb135, sc135
    fninit
    fld1
    mov ecx, 0x20704
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa135:
    fistp qword [WV]
sb135:
    TAIL
sc135:
z135:
    ; 136 fnstenv [WV] (20718)
    CB z136, 6, 0
    SNIP sa136, sb136, sc136
    fninit
    fld1
    mov ecx, 0x20718
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa136:
    fnstenv [WV]
sb136:
    TAIL
sc136:
z136:
    ; 137 fnsave [WV] (20700)
    CB z137, 6, 0
    SNIP sa137, sb137, sc137
    fninit
    fld1
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa137:
    fnsave [WV]
sb137:
    TAIL
sc137:
z137:
    ; 138 fnsave [WV] (20768)
    CB z138, 6, 0
    SNIP sa138, sb138, sc138
    fninit
    fld1
    mov ecx, 0x20768
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa138:
    fnsave [WV]
sb138:
    TAIL
sc138:
z138:
    ; 139 fldenv [WV] (20708)
    CB z139, 6, 0
    SNIP sa139, sb139, sc139
    fninit
    fld1
    fnstenv [WV]
    mov ecx, 0x20708
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa139:
    fldenv [WV]
sb139:
    TAIL
sc139:
z139:
    ; 140 frstor [WV] (2071C)
    CB z140, 6, 0
    SNIP sa140, sb140, sc140
    fninit
    fld1
    fnsave [WV]
    mov ecx, 0x2071C
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa140:
    frstor [WV]
sb140:
    TAIL
sc140:
z140:
    ; 141 frstor [WV] (20768)
    CB z141, 6, 0
    SNIP sa141, sb141, sc141
    fninit
    fld1
    fnsave [WV]
    mov ecx, 0x20768
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa141:
    frstor [WV]
sb141:
    TAIL
sc141:
z141:
    ; 142 call near @next (37FFC)
    CB z142, 6, 0
    SNIP sa142, sb142, sc142
    mov ecx, 0x37FFC
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa142:
    call near n142
n142:
sb142:
    TAIL
sc142:
z142:
    ; 143 jmp near @next (20700)
    CB z143, 6, 0
    SNIP sa143, sb143, sc143
    mov ecx, 0x20700
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa143:
    jmp near n143
n143:
sb143:
    TAIL
sc143:
z143:
    ; 144 int3 (37FF4)
    CB z144, 6, 0
    SNIP sa144, sb144, sc144
    mov ecx, 0x37FF4
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    mov ecx, 0x77
    jmp eax
sa144:
    int3
sb144:
    TAIL
sc144:
z144:

    mov al, 1
    out STATUS_PORT, al
    hlt
