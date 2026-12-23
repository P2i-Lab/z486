; p2i_evorder: which event comes first at a boundary: single step, interrupt, breakpoints, a page fault of the next instruction's fetch; a fault
; behind MOV SS; single steps of repeated strings (evfix). The words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases
; 7 14 15 (hexadecimal): an instruction breakpoint's frame has RF = 1 here, as the 486's manual says (11.3.1.1), and a data breakpoint's trap is
; reported before the next instruction's breakpoint.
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
; which event comes first: single step, interrupt, breakpoints, a page fault of the next instruction's fetch; a fault behind MOV SS; single steps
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
    ; 1 single step on the last byte before an absent page
    CB z1, 6, 2
    SNIP sa1, sb1, sc1
    FLP 0x100
    jmp eax
sa1:
    popfd
    nop
sb1:
    TAIL
sc1:

z1:
    ; 2 POPFD that sets TF is the last byte
    CB z2, 6, 2
    SNIP sa2, sb2, sc2
    FLP 0x100
    jmp eax
sa2:
    popfd
sb2:
    TAIL
sc2:

z2:
    ; 3 an interrupt waits, STI and an instruction in front of the absent page
    CB z3, 6, 2
    SNIP sa3, sb3, sc3
    IRQW
    jmp eax
sa3:
    sti
    nop
sb3:
    TAIL
sc3:

z3:
    ; 4 STI is the last byte
    CB z4, 6, 2
    SNIP sa4, sb4, sc4
    IRQW
    jmp eax
sa4:
    sti
sb4:
    TAIL
sc4:

z4:
    ; 5 POPFD that sets IF is the last byte
    CB z5, 6, 2
    SNIP sa5, sb5, sc5
    IRQW
    FLP 0x200
    jmp eax
sa5:
    popfd
sb5:
    TAIL
sc5:

z5:
    ; 6 a data breakpoint on the last instruction
    CB z6, 6, 0
    SNIP sa6, sb6, sc6
    DR WV, 0x000F0402
    jmp eax
sa6:
    mov ecx, [WV]
sb6:
    TAIL
sc6:

z6:
    ; 7 an instruction breakpoint on the first byte of the absent page
    CB z7, 6, 0
    SNIP sa7, sb7, sc7
    DR PAGE, 0x00000402
    jmp eax
sa7:
    nop
sb7:
    TAIL
sc7:

z7:
    ; 8 a single step in front of an instruction over both pages
    CB z8, 6, 2
    SNIP sa8, sb8, sc8
    FLP 0x100
    jmp eax
sa8:
    popfd
    nop
    db 0xB9, 1
sb8:
    db 0, 0, 0
    TAIL
sc8:

z8:
    ; 9 an interrupt in front of an instruction over both pages
    CB z9, 6, 2
    SNIP sa9, sb9, sc9
    IRQW
    jmp eax
sa9:
    sti
    nop
    db 0xB9, 1
sb9:
    db 0, 0, 0
    TAIL
sc9:

z9:
    ; 10 POPFD sets TF and IF, an interrupt waits
    CB z10, 6, 2
    SNIP sa10, sb10, sc10
    IRQW
    FLP 0x300
    jmp eax
sa10:
    popfd
    nop
sb10:
    TAIL
sc10:

z10:
    ; 11 MOV SS from a watched word is the last instruction
    CB z11, 6, 0
    SNIP sa11, sb11, sc11
    DR WV, 0x000F0402
    jmp eax
sa11:
    mov ss, [WV]
sb11:
    TAIL
sc11:

z11:
    ; 12 MOV SS under TF is the last instruction
    CB z12, 6, 2
    SNIP sa12, sb12, sc12
    FLP 0x100
    jmp eax
sa12:
    popfd
    mov ss, [WV]
sb12:
    TAIL
sc12:

z12:
    ; 13 a data breakpoint and a single step on the last instruction
    CB z13, 6, 2
    SNIP sa13, sb13, sc13
    FLP 0x100
    DR WV, 0x000F0402
    jmp eax
sa13:
    popfd
    mov ecx, [WV]
sb13:
    TAIL
sc13:

z13:
    ; 14 JMP to the absent page, single step
    CB z14, 6, 2
    SNIP sa14, sb14, sc14
    FLP 0x100
    popfd
    jmp eax
sa14:
sb14:
    TAIL
sc14:

z14:
    ; 15 CALL to the absent page, single step
    CB z15, 6, 2
    SNIP sa15, sb15, sc15
    FLP 0x100
    popfd
    call eax
sa15:
sb15:
    TAIL
sc15:

z15:
    ; 16 RET to the absent page, single step
    CB z16, 6, 2
    SNIP sa16, sb16, sc16
    push eax
    pushfd
    or dword [esp], 0x100
    popfd
    ret
sa16:
sb16:
    TAIL
sc16:

z16:
    ; 17 IRETD to the absent page, single step
    CB z17, 6, 2
    SNIP sa17, sb17, sc17
    pushfd
    push cs
    push eax
    pushfd
    or dword [esp], 0x100
    popfd
    iretd
sa17:
sb17:
    TAIL
sc17:

z17:
    ; 18 IRETD that sets IF to the absent page, an interrupt waits
    CB z18, 6, 2
    SNIP sa18, sb18, sc18
    IRQW
    FLP 0x200
    push cs
    push eax
    iretd
sa18:
sb18:
    TAIL
sc18:

z18:
    ; 19 MOV SS from a watched word, then UD2
    CB z19, 2, 0
    DR WV, 0x000F0402
    mov ss, [WV]
    ud2
    nop
    inc ebx
    CE

z19:
    ; 20 MOV SS from a watched word, then INT3
    CB z20, 2, 0
    DR WV, 0x000F0402
    mov ss, [WV]
    int3
    nop
    inc ebx
    CE

z20:
    ; 21 MOV SS from a watched word, then INT 2Fh
    CB z21, 2, 0
    DR WV, 0x000F0402
    mov ss, [WV]
    int 0x2F
    nop
    inc ebx
    CE

z21:
    ; 22 MOV SS from a watched word, then DIV by zero
    CB z22, 2, 0
    xor ecx, ecx
    xor edx, edx
    mov ecx, WV
    mov dr0, ecx
    mov ecx, 0x000F0402
    mov dr7, ecx
    xor ecx, ecx
    mov ss, [WV]
    div ecx
    nop
    inc ebx
    CE

z22:
    ; 23 MOV SS from a watched word, then a bad selector
    CB z23, 2, 0
    mov ebp, 0x90
    DR WV, 0x000F0402
    mov ss, [WV]
    mov es, bp
    nop
    inc ebx
    CE

z23:
    ; 24 MOV SS from a watched word, then a read of another watched word
    CB z24, 3, 0
    mov ecx, WV + 8
    mov dr1, ecx
    mov ecx, WV
    mov dr0, ecx
    mov ecx, 0x00FF040A
    mov dr7, ecx
    mov ss, [WV]
    mov ecx, [WV + 8]
    nop
    inc ebx
    CE

z24:
    ; 25 MOV SS from a watched word, then MOV SS, then NOP
    CB z25, 3, 0
    DR WV, 0x000F0402
    mov ss, [WV]
    mov ss, [WV + 4]
    nop
    nop
    inc ebx
    CE

z25:
    ; 26 MOV SS under TF, then UD2
    CB z26, 2, 2
    FLP 0x100
    popfd
    mov ss, [WV]
    ud2
    nop
    CE

z26:
    ; 27 MOV SS under TF, then MOV SS, then NOP
    CB z27, 4, 2
    FLP 0x100
    popfd
    mov ss, [WV]
    mov ss, [WV + 4]
    nop
    nop
    inc ebx
    CE

z27:
    ; 28 single steps through rep stosb, count 0
    CB z28, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 0
    FLP 0x100
    popfd
    rep stosb
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z28:
    ; 29 single steps through rep movsb, count 0
    CB z29, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 0
    FLP 0x100
    popfd
    rep movsb
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z29:
    ; 30 single steps through rep movsb, count 1
    CB z30, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 1
    FLP 0x100
    popfd
    rep movsb
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z30:
    ; 31 single steps through rep movsd, count 4
    CB z31, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 4
    FLP 0x100
    popfd
    rep movsd
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z31:
    ; 32 single steps through rep movsw, count 3
    CB z32, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 3
    FLP 0x100
    popfd
    rep movsw
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z32:
    ; 33 single steps through rep stosd, count 3
    CB z33, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 3
    FLP 0x100
    popfd
    rep stosd
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z33:
    ; 34 single steps through rep lodsd, count 3
    CB z34, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 3
    FLP 0x100
    popfd
    rep lodsd
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z34:
    ; 35 single steps through repne scasb, count 3
    CB z35, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 3
    FLP 0x100
    popfd
    repne scasb
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z35:
    ; 36 single steps through repe cmpsb, count 4
    CB z36, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 4
    mov dword [WBUF], 0x01FF0304
    FLP 0x100
    popfd
    repe cmpsb
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z36:
    ; 37 single steps through a16 rep stosb, count 3
    CB z37, 8, 6
    cld
    mov esi, 0x5100
    mov edi, 0x5200
    mov eax, 0x55AA55AA
    mov ecx, 0xABCD0003
    FLP 0x100
    popfd
    a16 rep stosb
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z37:
    ; 38 single steps through a16 rep movsb, count 3
    CB z38, 8, 6
    cld
    mov esi, 0x5100
    mov edi, 0x5200
    mov eax, 0x55AA55AA
    mov ecx, 0xABCD0003
    FLP 0x100
    popfd
    a16 rep movsb
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z38:
    ; 39 single steps through movsb, count 3
    CB z39, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 3
    FLP 0x100
    popfd
    movsb
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z39:
    ; 40 single steps through stosd, count 3
    CB z40, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 3
    FLP 0x100
    popfd
    stosd
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z40:
    ; 41 single steps through REP MOVSB whose second element meets an absent page
    CB z41, 9, 6
    and dword [PTE], ~1
    invlpg [PAGE]
    cld
    mov esi, WV + 8
    mov edi, PAGE - 1
    mov ecx, 3
    FLP 0x100
    popfd
    rep movsb
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z41:
    ; 42 single steps through REP STOSD whose first element meets an absent page
    CB z42, 9, 6
    and dword [PTE], ~1
    invlpg [PAGE]
    cld
    mov eax, 5
    mov edi, PAGE
    mov ecx, 3
    FLP 0x100
    popfd
    rep stosd
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z42:
    ; 43 single steps through x87 instructions
    CB z43, 9, 8
    fninit
    FLP 0x100
    popfd
    fld1
    fwait
    fld1
    faddp st1
    fistp dword [WBUF]
    fnstsw ax
    nop
    OUTR [WBUF]
    CE

z43:
    ; 44 single step through MOV DR7 that arms, then a watched read
    CB z44, 6, 3
    mov ecx, WV
    mov dr0, ecx
    mov ecx, 0x000F0402
    FLP 0x100
    popfd
    mov dr7, ecx
    mov ecx, [WV]
    nop
    inc ebx
    CE

z44:
    ; 45 single steps, an interrupt waits, REP STOSB
    CB z45, 8, 6
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, 3
    IRQW
    mov ecx, 3
    FLP 0x300
    popfd
    rep stosb
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z45:
    ; 46 a data breakpoint inside REP STOSB, two bytes watched one behind the other
    CB z46, 6, 3
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov ecx, WBUF + 1
    mov dr0, ecx
    mov ecx, WBUF + 2
    mov dr1, ecx
    mov ecx, 0x0011040A
    mov dr7, ecx
    mov ecx, 5
    rep stosb
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z46:
    ; 47 a data breakpoint inside REP MOVSD over two double words
    CB z47, 6, 3
    cld
    mov esi, WV + 8
    mov edi, WBUF
    mov eax, 0x55AA55AA
    mov edi, WBUF + 2
    mov ecx, WBUF + 8
    mov dr0, ecx
    mov ecx, 0x000D0402
    mov dr7, ecx
    mov ecx, 5
    rep movsd
    nop
    OUTR ecx
    mov eax, edi
    OUTR eax
    mov eax, esi
    OUTR eax
    CE

z47:

    mov al, 1
    out STATUS_PORT, al
    hlt
