; p2i_ferr3: an x87 error with IF = 0, then STI, MOV SS, prefixes, TF, EM, MP, TS, NE switched at run time. The words demanded are ours; those of a
; real Intel processor (i5, /dev/kvm) differ in cases 52 53 54 55 56 57 a8 a9 (hexadecimal): the interrupt that has waited since the error comes as
; soon as POPFD opens IF, in front of the MOV SS or POP SS there; the other processor's x87 fault can only come at the x87 instruction.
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
; sx_b: CR0.NE = 0, an unmasked zero divide pending with IF = 0, then: STI, MOV SS, POP SS, POPFD, prefixes, LOCK, TF = 1, EM / MP / TS, NE switched, in front of or on the waiting instruction.
; Bench: +ferr_irq13 (the error comes as vector 75h); the real processor (KVM keeps NE = 1) as #MF, vector 10h; one handler. Words of a case: the log of the events (F = the error, 7 = #NM, D = #DB, 6 = #UD;
; bits 23:16 the pushed TF and IF, 15:0 the return address against the tested place), then status word, control word, the double word stored.
    jmp near body
LOGP equ 0x2A000
VB   equ 0x2A004
VE   equ 0x2A008
VCNT equ 0x2A00C
VK   equ 0x2A010                            ; 0: the board's logic (+ferr_irq13), 1: the real processor, 2: our bench without the logic (its own interrupt, port E8h)
VSIL equ 0x2A014                            ; the case is over: a late interrupt is not reported
LOGB equ 0x2A040
DST  equ 0x2A100
IDT2 equ 0x2B000
align 16
%macro LOGIT 1                              ; (EAX, EDX saved by the caller; [esp + 8] = return address, [esp + 16] flags)
    mov eax, [esp + 8]
    sub eax, [VB]
    movzx eax, ax
    mov edx, [esp + 16]
    shl edx, 8
    and edx, 0x00030000
    lea eax, [eax + edx + %1]
    mov edx, [LOGP]
    mov [edx], eax
    add dword [LOGP], 4
    inc dword [VCNT]
    cmp dword [VCNT], 12
    jae near h_run
%endmacro
h_fp:
    push eax
    push edx
    cmp dword [VSIL], 0
    jne .q
    mov eax, [esp + 8]                      ; (behind the case)
    cmp eax, [VE]
    je .q
    LOGIT 0xF0000000
    xor eax, eax
    out 0xF0, al
    fnclex
    pop edx
    pop eax
    iretd
.q: xor eax, eax
    out 0xF0, al
    pop edx
    pop eax
    iretd
arm:
    cmp dword [VK], 2
    jne .r
    mov eax, 1
    out 0xE8, eax
.r: ret
h_nm:
    push eax
    push edx
    LOGIT 0x70000000
    mov eax, cr0
    and eax, 0xFFFFFFF3                     ; EM = TS = 0
    mov cr0, eax
    pop edx
    pop eax
    iretd
h_db:
    push eax
    push edx
    LOGIT 0xD0000000
    mov eax, dr6
    and eax, 0x0000400F
    mov edx, [LOGP]
    or [edx - 4], eax                       ; (BS)
    xor eax, eax
    mov dr6, eax
    cmp dword [VCNT], 6                     ; TF off behind the sixth event
    jb .g
    and dword [esp + 16], 0xFFFFFEFF
.g: pop edx
    pop eax
    iretd
h_ud:
    push eax
    push edx
    LOGIT 0x60000000
    mov eax, [VE]
    mov [esp + 8], eax
    pop edx
    pop eax
    iretd
h_run:
    mov eax, 0xDEAD0000
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
idt2d: dw 0x7F * 8 + 7
    dd IDT2
setg:
    mov [IDT2 + edi * 8], ax
    mov word [IDT2 + edi * 8 + 2], 8
    mov word [IDT2 + edi * 8 + 4], 0x8E00
    shr eax, 16
    mov [IDT2 + edi * 8 + 6], ax
    ret
align 4
c_f32: dd 0x40200000
c_cwz: dw 0x037B
c_cwm: dw 0x0F7F
prep:                                       ; a pending ZE, ST0 = 1.5, IF = 0
    cli
    mov dword [VSIL], 0
    mov dword [LOGP], LOGB
    mov dword [VCNT], 0
    mov dword [DST], 0x55555555
    mov dword [DST + 4], 0x66666666
    xor eax, eax
    mov dr6, eax
    fninit
    fld1
    fadd dword [CODE_BASE + c_f32]          ; 3.5
    fld1
    fldz
    fldcw [CODE_BASE + c_cwz]
    fdivp st1, st0
    fnstsw ax                               ; (the error is there)
    call near arm
    push ecx
    mov ecx, 12                             ; (and its interrupt)
.w: dec ecx
    jnz .w
    pop ecx
    ret
fin:
    cli
    mov esi, LOGB
.l: cmp esi, [LOGP]
    jae .e
    mov eax, [esi]
    out DATA_PORT, eax
    add esi, 4
    jmp short .l
.e: fnstcw [DST + 8]
    fnstsw [DST + 10]
    mov eax, [DST + 8]
    and eax, 0xBAFFFFFF
    out DATA_PORT, eax
    fnclex
    fninit
    mov dword [VSIL], 1
    sti                                     ; the board's request is taken away
    nop
    nop
    cli
    xor eax, eax
    out 0xF0, al
    OUTR [DST]
    ret
; one case: the preparation, the front (instructions with no x87), the tested place
%macro T 2+                                 ; {front}, tested instruction and more
    BEGIN
    mov dword [VB], %%x
    mov dword [VE], %%e
    mov dword [RESUME], %%e
    call near prep
    mov ebx, DST
    mov esi, DST
    %1
%%x: %2
    nop
    nop
%%e: call near fin
%endmacro
%macro CR 1                                 ; CR0: MP EM TS NE = bits 1, 2, 3, 5
    mov eax, cr0
    and eax, 0xFFFFFFD1
    or eax, %1
    mov cr0, eax
%endmacro
%macro TFI 1                                ; flags image %1 and POPFD
    push dword %1
    popfd
%endmacro
body:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    mov esi, CODE_BASE + idt
    mov edi, IDT2
    mov ecx, 0x31 * 2
    rep movsd
%macro SG 2
    mov edi, %1
    mov eax, %2
    call near setg
%endmacro
    SG 0x01, h_db
    SG 0x06, h_ud
    SG 0x07, h_nm
    SG 0x10, h_fp
    SG 0x75, h_fp
    lidt [CODE_BASE + idt2d]
    xor ebx, ebx
    in eax, 0xF0
    cmp eax, 0xFFFFFFFF
    jne .o
    inc ebx
    in eax, 0xFC
    cmp eax, 0xFFFFFFFF
    je .o
    inc ebx
    mov eax, 0x75
    out 0xF4, eax
    mov eax, 1
    out 0xEC, eax
    dec eax
    out 0xF0, eax
.o: mov [VK], ebx
    CR 2
    ; ---- the shadows of STI, MOV SS, POP SS
%assign K 0
%macro WX 1                                 ; each front %1 before six waiting instructions
    T {%1}, fwait
    T {%1}, fld dword [CODE_BASE + c_f32]
    T {%1}, fst dword [DST]
    T {%1}, fadd dword [CODE_BASE + c_f32]
    T {%1}, fadd st0, st0
    T {%1}, fnop
%endmacro
%macro F_STI 0
    sti
%endmacro
%macro F_STISS 0
    mov ax, ss
    sti
    mov ss, ax
%endmacro
%macro F_STIPOP 0
    push ss
    sti
    pop ss
%endmacro
%macro F_POPF 0
    push dword 0x202
    popfd
%endmacro
%macro F_SSSTI 0
    mov ax, ss
    mov ss, ax
    sti
%endmacro
%macro F_STINOP 0
    sti
    nop
%endmacro
    WX F_STI
    WX F_STISS
    WX F_STIPOP
    WX F_POPF
    WX F_SSSTI
    ; ---- prefixes: the return address is the first one's
%macro WP 1
    T F_STI, db %1, 0x9B
    T F_STI, db %1, 0xD9, 0x06, 0xD9, 0x03  ; (FLD [ESI], FLD [EBX]; under 67h FLD [disp16]: see below)
    T F_STI, db %1, 0xD8, 0xC0
    T F_STI, db %1, 0xD9, 0x13              ; FST [EBX]
%endmacro
    WP 0x66
    WP 0x3E
    WP 0x36
    WP 0x2E
    WP {0x66, 0x3E}
    WP {0x3E, 0x3E, 0x3E, 0x66, 0x66}
    WP 0xF3
    WP 0xF2
    T F_STI, db 0xF0, 0x9B                  ; LOCK: #UD
    T F_STI, db 0xF0, 0xD9, 0x03
    T F_STI, db 0xF0, 0xD8, 0xC0
    T F_STI, db 0xF0, 0xDB, 0xE2
    T F_STI, db 0xF0, 0xDF, 0xE0
    T F_STI, db 0x67, 0x9B
    T F_STI, db 0x67, 0xD8, 0xC0
    ; ---- TF = 1
%macro F_TF 0
    push dword 0x302                        ; TF and IF
    popfd
%endmacro
%macro F_TFSTI 0
    push dword 0x102                        ; TF; IF behind it
    popfd
    sti
%endmacro
%macro F_TFSS 0
    mov ax, ss
    push dword 0x302
    popfd
    mov ss, ax
%endmacro
    WX F_TF
    WX F_TFSTI
    WX F_TFSS
    ; ---- EM, MP, TS in every combination: #NM first, or the error, or neither
%macro F_CR 1
    CR %1
    sti
%endmacro
%macro F_CRN 1
    CR %1
%endmacro
%macro F_NE2 1
    CR 0x22
    %1
%endmacro
%macro F_NE20 1
    CR 0x22
    CR 2
    %1
%endmacro
%assign C 0
%rep 8
%assign V (((C) & 1) << 1) | (((C) & 2) << 1) | (((C) & 4) << 1)
%macro WE 1
    T {F_CR %1}, fwait
    CR 2
    T {F_CR %1}, fld dword [CODE_BASE + c_f32]
    CR 2
    T {F_CR %1}, fst dword [DST]
    CR 2
    T {F_CR %1}, fldcw [CODE_BASE + c_cwm]
    CR 2
    T {F_CRN %1}, fnstsw [DST]
    CR 2
    T {F_CRN %1}, fnstsw ax
    CR 2
    T {F_CRN %1}, fnclex
    CR 2
    T {F_CRN %1}, fninit
    CR 2
    T {F_CRN %1}, fnstenv [DST + 32]
    CR 2
    T {F_CR %1}, fadd st0, st0
    CR 2
%endmacro
    WE V
%unmacro WE 1
%assign C C + 1
%endrep
    ; ---- NE switched while the error waits: vector 10h or 75h, one time
%macro WN 1
    T {F_NE2 %1}, fwait
    CR 2
    T {F_NE2 %1}, fld dword [CODE_BASE + c_f32]
    CR 2
    T {F_NE20 %1}, fwait
    CR 2
    T {F_NE20 %1}, fst dword [DST]
    CR 2
%endmacro
%macro NOPS 0
    nop
%endmacro
    WN F_STI
    CR 2
    lidt [cs:idt_desc]

    mov al, 1
    out STATUS_PORT, al
    hlt
