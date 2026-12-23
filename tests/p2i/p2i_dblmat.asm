; p2i_dblmat: which second faults make a double fault: every first event with every way for its delivery to fail (dblde). The words demanded are ours;
; those of a real Intel processor (i5, /dev/kvm) differ in cases 5b 5c 5d 5e 5f 60 61 62 63 64 (hexadecimal): CR2 of a page fault on a gate or
; descriptor: the i5's is that of the lower double word.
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
; which second faults make a double fault: every first event (benign, contributory, page fault) with every way for its delivery to fail
; words of a case: CA0000nn, then vector, error code, EIP - start, EFLAGS (but the undefined ones), ESP before the frame, CR2 (page faults only)
%define NIDT  0x2D000                       ; the IDT of a case: entry v at NIDT + 8 v, or moved so that some entries lie on the page below, away
%define NGDT  0x25000
%define SV    0x24000                       ; +0 start of the case
%define PT(a) (0x1000 + ((a) >> 12) * 4)
    jmp dgo
%macro HV 2                                 ; vector, 1 = with an error code
hv%1:
%if %2 = 0
    push dword 0
%endif
    push dword %1
    jmp hcom
%endmacro
    HV 0, 0
    HV 1, 0
    HV 3, 0
    HV 4, 0
    HV 5, 0
    HV 6, 0
    HV 7, 0
    HV 8, 1
    HV 10, 1
    HV 11, 1
    HV 12, 1
    HV 13, 1
    HV 14, 1
    HV 32, 0
hcom:                                       ; vector, error code, EIP, CS, EFLAGS
    push eax
    or dword [ss:PT(0x2C000)], 1            ; the pages back
    or dword [ss:PT(0x25000)], 1
    or dword [ss:PT(0x23000)], 1
    mov eax, cr3
    mov cr3, eax
    mov eax, [ss:esp + 4]
    or eax, 0xFA000000
    out DATA_PORT, eax
    mov eax, [ss:esp + 8]
    out DATA_PORT, eax
    mov eax, [ss:esp + 12]
    sub eax, [ss:SV]
    out DATA_PORT, eax
    mov eax, [ss:esp + 20]
    and eax, 0x10700                        ; RF, TF, IF, DF
    out DATA_PORT, eax
    lea eax, [esp + 24]
    out DATA_PORT, eax
    cmp dword [ss:esp + 4], 14
    jne .n
    mov eax, cr2
    out DATA_PORT, eax
.n: mov esp, 0x38000
    push dword 2
    popfd
    mov eax, cr0
    and eax, ~8
    mov cr0, eax
    lidt [cs:dfull]
    lgdt [cs:gdt_desc]
    jmp dword [ss:RESUME]
align 4
dfull:
    dw 0x21 * 8 - 1
    dd NIDT
align 4
vtab:                                       ; the handlers of vectors 0-32
%assign v 0
%rep 33
%ifdef hv%[v]
    dd hv%[v]
%else
    dd 0
%endif
%assign v v + 1
%endrep
vlist: dd hv0, hv1, 0, hv3, hv4, hv5, hv6, hv7, hv8, 0, hv10, hv11, hv12, hv13, hv14
    times 17 dd 0
    dd hv32
mkidt:                                      ; EDI = where: the whole IDT, 386 interrupt gates
    push eax
    push ecx
    push esi
    mov esi, CODE_BASE + vlist
    mov ecx, 33
.l: lodsd
    test eax, eax
    jz .z
    mov [edi], ax
    mov word [edi + 2], 0x08
    mov dword [edi + 4], 0x00008E00
    jmp .y
.z: mov dword [edi], 0
    mov dword [edi + 4], 0
.y: add edi, 8
    dec ecx
    jnz .l
    pop esi
    pop ecx
    pop eax
    ret
; the first events; E_nn: %1 = its vector
%macro E_0 0
    mov eax, 0x123
    mov edx, 5
    mov ecx, 4
%%i:
    mov dword [ss:SV], %%s
%%s: div ecx
%endmacro
%macro E_1 0                                ; the opcode F1h
    mov dword [ss:SV], %%s
%%s: db 0xF1
%endmacro
%macro E_4 0
    mov eax, 0x7FFFFFFF
    mov dword [ss:SV], %%s
    inc eax
%%s: into
%endmacro
%macro E_5 0
    mov dword [0x24010], 0
    mov dword [0x24014], 1
    mov eax, 5
    mov dword [ss:SV], %%s
%%s: bound eax, [0x24010]
%endmacro
%macro E_6 0
    mov dword [ss:SV], %%s
%%s: ud2
%endmacro
%macro E_7 0
    mov eax, cr0
    or eax, 8
    mov cr0, eax
    mov dword [ss:SV], %%s
%%s: fnop
%endmacro
%macro E_11 0
    mov eax, 0x40
    mov dword [ss:SV], %%s
%%s: mov es, ax
%endmacro
%macro E_12 0
    mov eax, 0x40
    mov dword [ss:SV], %%s
%%s: mov ss, ax
%endmacro
%macro E_13 0
    mov eax, 0x08
    mov dword [ss:SV], %%s
%%s: mov ss, ax
%endmacro
%macro E_14 0
    and dword [PT(0x23000)], ~1
    mov eax, cr3
    mov cr3, eax
    mov dword [ss:SV], %%s
%%s: mov eax, [0x23004]
%endmacro
%macro E_32 0
    mov dword [ss:SV], %%s
%%s: int 0x20
%endmacro
; the ways to fail
%macro W_ok 1                               ; none
%endmacro
%macro W_null 1                             ; an empty gate
    mov dword [NIDT + %1 * 8], 0
    mov dword [NIDT + %1 * 8 + 4], 0
%endmacro
%macro W_np 1                               ; not present
    mov byte [NIDT + %1 * 8 + 5], 0x0E
%endmacro
%macro W_typ 1                              ; not a gate
    mov byte [NIDT + %1 * 8 + 5], 0x82
%endmacro
%macro W_cs0 1                              ; its selector null
    mov word [NIDT + %1 * 8 + 2], 0
%endmacro
%macro W_csd 1                              ; a data segment
    mov word [NIDT + %1 * 8 + 2], 0x10
%endmacro
%macro W_csn 1                              ; a segment that is not present
    mov word [NIDT + %1 * 8 + 2], 0x40
%endmacro
%macro W_csl 1                              ; beyond the GDT's limit
    mov word [NIDT + %1 * 8 + 2], 0x100
%endmacro
%macro W_ofs 1                              ; the handler's offset beyond the segment's limit (28h: 32-bit code, limit FFFh)
    mov dword [CODE_BASE + gdt + 0x28], 0x00000FFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00409B01
    mov word [NIDT + %1 * 8 + 2], 0x28
    mov word [NIDT + %1 * 8], 0x2000
%endmacro
%macro W_lim 1                              ; past the IDT's limit (the entries above it too)
    mov word [0x24020], %1 * 8 - 1
    mov dword [0x24022], NIDT
    lidt [0x24020]
%endmacro
%macro W_gpg 1                              ; the gate's code segment has its descriptor on a page that is not there
    mov dword [NGDT + 0xFF8], 0x0000FFFF
    mov dword [NGDT + 0xFFC], 0x00CF9B01
    mov esi, CODE_BASE + gdt
    mov edi, NGDT + 0x1000
    mov ecx, (gdt_end - gdt) / 4
    cld
    rep movsd
    mov word [0x24020], 0x1FFF
    mov dword [0x24022], NGDT + 0x1000 - 0x1000
%endmacro
; %1 first event, %2 way
%macro C2 2
    BEGIN
    mov dword [RESUME], %%n
    mov edi, NIDT
    call mkidt
    lidt [cs:dfull]
    W_%2 %1
    E_%1
%%n:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
%endmacro
; %1 first event, %2 the first entry on the page that is there: those below it lie on a page that is not there
%macro CP 2
    BEGIN
    mov dword [RESUME], %%n
    mov edi, NIDT - (%2) * 8
    call mkidt
    mov word [0x24020], 0x21 * 8 - 1
    mov dword [0x24022], NIDT - (%2) * 8
    lidt [0x24020]
    and dword [PT(0x2C000)], ~1
    mov eax, cr3
    mov cr3, eax
    E_%1
%%n:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
%endmacro
dgo:
%macro ALLW 1
    C2 %1, ok
    C2 %1, null
    C2 %1, np
    C2 %1, typ
    C2 %1, cs0
    C2 %1, csd
    C2 %1, csn
    C2 %1, csl
    C2 %1, ofs
%endmacro
    ALLW 0
    ALLW 4
    ALLW 5
    ALLW 6
    ALLW 7
    ALLW 11
    ALLW 12
    ALLW 14
    ALLW 32
    C2 13, ok
    C2 13, null
    C2 13, np
    C2 13, typ
    C2 13, cs0
    C2 13, csd
    C2 13, csn
    C2 13, csl
    C2 13, ofs
    ; the first event's entry on a page that is not there: a page fault while it is delivered
    CP 0, 1
    CP 0, 8
    CP 4, 5
    CP 4, 8
    CP 5, 6
    CP 6, 7
    CP 7, 8
    CP 11, 12
    CP 12, 13
    CP 13, 14

    mov al, 1
    out STATUS_PORT, al
    hlt
