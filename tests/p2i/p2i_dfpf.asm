; p2i_dfpf: a fault or an interrupt whose own delivery meets another fault: which pairs end in a double fault, the error codes, CR2 (dfcls). The words
; demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_dfpf: a page fault met while another fault is delivered. Intel's table (486 manual, "double fault detection classes"): contributory (#DE #TS #NP #SS #GP) then page
; fault = one after the other (the page fault is delivered, the instruction starts again and faults again); page fault then page fault or contributory = #DF; anything benign first =
; one after the other. A = the vector's gate lies on an absent page (gate 14 on the next one); B = gates 13 and 14 both absent, gate 8 present; C = the handler's code
; descriptor on an absent page of the GDT; D, E, F = empty gates. Each handler shows vector, code, EIP, CS, EFLAGS, ESP, CR2 (without its low bits: the descriptor's half that is
; read first differs); #PF makes the pages present and goes back.
    jmp near body
SV_A  equ 0x21000
SV_D  equ 0x21004
IDTA  equ 0x24F90                          ; gates 0..13 on page 24, 14.. on page 25
IDTB  equ 0x24F98                          ; gates 0..12 on page 24, 13.. on page 25
GDTN  equ 0x26FC0                          ; entries 0..7 on page 26, 8.. (40h) on page 27
IDTD  equ 0x21100
RETA  equ 0x21110
align 16
stubs:
%assign v 0
%rep 48
    align 16
%if (v != 8) && (v != 10) && (v != 11) && (v != 12) && (v != 13) && (v != 14) && (v != 17)
    push dword 0
%endif
    push dword v
    jmp near hcom
%assign v v + 1
%endrep
align 16
hcom:
    mov [ss:SV_A], eax
    mov [ss:SV_D], edx
    pop edx
    mov eax, 0xE0000000
    or eax, edx
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov eax, [esp]
    out DATA_PORT, eax
    mov eax, [esp + 4]
    and eax, 0xFFFF
    out DATA_PORT, eax
    mov eax, [esp + 8]
    out DATA_PORT, eax
    lea eax, [esp + 12]
    out DATA_PORT, eax
    mov eax, cr2
    and al, 0xF8
    out DATA_PORT, eax
    cmp edx, 14
    je .pf
.res:
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x38000
    mov ds, ax
    mov es, ax
    jmp dword [ss:RESUME]
.pf:
    mov eax, cr2
    cmp eax, 0x7F000
    jae .res
    or dword [ss:PTAB + 0x24 * 4], 1
    or dword [ss:PTAB + 0x25 * 4], 1
    or dword [ss:PTAB + 0x26 * 4], 1
    or dword [ss:PTAB + 0x27 * 4], 1
    mov eax, cr3
    mov cr3, eax
    mov eax, [ss:SV_A]
    mov edx, [ss:SV_D]
    iretd
align 8
gn: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10
    DESC 0, 0x3FFFF, 0x93, 0x4              ; 18 data up to 3FFFFh
    DESC CODE_BASE, (clim - $$) + 2, 0x9B, 0x4      ; 20 code that ends inside the instruction at clim
    DESC 0, 0xFFFFF, 0x13, 0xC              ; 28 data, not present
    dq 0
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 40 as 08
gne:
clim: mov eax, 0x12345678
    jmp near nofault
nofault:
    mov eax, 0xBAD0BAD0
    out DATA_PORT, eax
    jmp dword [ss:RESUME]
mkidt:                                      ; EDI = its base
    xor ecx, ecx
.l: mov eax, ecx
    shl eax, 4
    add eax, stubs
    or eax, 0x00080000
    mov [edi + ecx * 8], eax
    mov dword [edi + ecx * 8 + 4], 0x00008E00
    inc ecx
    cmp ecx, 48
    jb .l
    mov word [IDTD], 48 * 8 - 1
    mov [IDTD + 2], edi
    lidt [IDTD]
    ret
; one case: 1 = the pages to take away (a mask: 1 = 24h, 2 = 25h, 4 = 27h, 8 = none), 2 = the instruction
%macro CASEP 2+
    BEGIN
    mov dword [RESUME], %%next
    mov eax, 0x10
    mov ds, ax
    mov es, ax
    mov ax, 0x18
    mov fs, ax
%if (%1) & 1
    and dword [PTAB + 0x24 * 4], ~1
%endif
%if (%1) & 2
    and dword [PTAB + 0x25 * 4], ~1
%endif
%if (%1) & 4
    and dword [PTAB + 0x27 * 4], ~1
%endif
    mov eax, cr3
    mov cr3, eax
    mov eax, 0x11223344
    mov edx, 0x00000001
    mov ebx, 0x400
    mov ecx, 0x28
    mov esi, 0x40000
    xor edi, edi
    cmp eax, edx
    %2
    nop
    jmp near nofault
%%next:
    or dword [PTAB + 0x24 * 4], 1
    or dword [PTAB + 0x25 * 4], 1
    or dword [PTAB + 0x27 * 4], 1
    mov eax, cr3
    mov cr3, eax
%endmacro
%macro SSLIM 0
    mov bx, 0x18
    mov ss, bx
    mov eax, [ss:esi]
%endmacro
%macro NMTS 0
    mov ebx, cr0
    or ebx, 8
    mov cr0, ebx
    fld1
%endmacro
; the same instructions under one condition
%macro SETI 1
    CASEP %1, mov eax, [fs:esi]             ; #GP(0) by a limit
    CASEP %1, mov [fs:esi], eax
    CASEP %1, add [fs:esi - 2], eax
    CASEP %1, div edi                       ; #DE
    CASEP %1, div dl                        ; #DE by its size
    CASEP %1, mov ds, bx                    ; #GP(400h) by the microcode
    CASEP %1, mov ds, cx                    ; #NP(28h)
    CASEP %1, jmp 0x400:0
    CASEP %1, jmp 0x20:clim                 ; #GP(0) by the code's limit
    CASEP %1, fld dword [fs:esi]
    CASEP %1, mov eax, [0x7F000]            ; #PF
    CASEP %1, mov [0x7F000], eax
    CASEP %1, int 13                        ; benign
    CASEP %1, int 14
    CASEP %1, ud2
%endmacro
all:
    mov edi, IDTA
    call near mkidt
    SETI 1                                  ; A
    ; #SS(0) by a limit, the stack itself inside it
    CASEP 1, SSLIM
    ; #NM and a step
    CASEP 1, NMTS
    clts
    SETI 8                                  ; the same, every page there
    SETI 2                                  ; gate 14 alone is absent: a benign or a contributory event does not need it; a page fault cannot be delivered: #DF
    mov edi, IDTB
    call near mkidt
    SETI 2                                  ; B
    ; C: the handlers' code selector is 40h
    mov edi, IDTA
    call near mkidt
%assign v 0
%rep 14
%if v != 8
    mov word [IDTA + v * 8 + 2], 0x40
%endif
%assign v v + 1
%endrep
    SETI 4
    ; F: the same, and gate 14 is empty: contributory, page fault, contributory = #DF
    mov dword [IDTA + 14 * 8], 0
    mov dword [IDTA + 14 * 8 + 4], 0
    SETI 4
    ; D: gate 14 empty, the others there
    SETI 8
    ; E: gate 13 empty
    mov edi, IDTA
    call near mkidt
    mov dword [IDTA + 13 * 8], 0
    mov dword [IDTA + 13 * 8 + 4], 0
    SETI 8
    jmp dword [RETA]
body:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    mov esi, CODE_BASE + gn                 ; the table in data memory
    mov edi, GDTN
    mov ecx, (gne - gn) / 4
    cld
    rep movsd
    mov word [IDTD], gne - gn - 1
    mov dword [IDTD + 2], GDTN
    lgdt [IDTD]
    mov dword [PTAB + 0x7F * 4], 0
    mov eax, cr3
    mov cr3, eax
    fninit
    mov dword [RETA], r1
    jmp near all
r1: mov dword [RETA], r2
    jmp near all
r2: mov esp, 0x38000
    mov edi, CODE_BASE + idt
    mov word [IDTD], 0x30 * 8 - 1
    mov [IDTD + 2], edi
    lidt [IDTD]

    mov al, 1
    out STATUS_PORT, al
    hlt
