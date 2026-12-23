; p2i_tsksv3: a page fault in the new TSS whose handler makes task switches of its own (tsksv). The words demanded are ours (the i5 was not asked).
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
; crC_sav: BEHIND A TASK SWITCH THAT A PAGE FAULT ENDED (the second page of the new TSS is not there), a switch that succeeds, from another place and with
; other registers: is the state of the task it leaves saved? (the harness of ca_tl2; the page fault itself shows nothing)
; the new task's state; then one thing wrong in the new TSS at a time: which fault, its code and its frame (KVM runs task switches in software)
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
TA  equ 0x2D000                             ; the old task
TB  equ 0x2D100                             ; a 386 task
TC  equ 0x2D200                             ; a 286 task
LD  equ 0x2D300
VR  equ 0x2F800
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data 0
    DESC TA, 0x67, 0x89, 0x0                ; 18
    DESC TB, 0x67, 0x89, 0x0                ; 20
    DESC TC, 0x2B, 0x81, 0x0                ; 28
    DESC LD, 0x1F, 0x82, 0x0                ; 30 LDT
    GATE 0x20, 0, 0xE5                      ; 38 task gate to B
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 40 code 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 48 data 3
    DESC 0, 0xFFFFF, 0x73, 0xC              ; 50 data 3, not present
    DESC TB, 0x66, 0x89, 0x0                ; 58 a TSS one byte short
    DESC CODE_BASE, 0xFFFFF, 0x7B, 0xC      ; 60 code 3, not present
    DESC 0, 0xFFFFF, 0xF1, 0xC              ; 68 data 3, read only
    DESC CODE_BASE, 0xFFFFF, 0xF9, 0xC      ; 70 code 3, execute only
    DESC CODE_BASE, 0xFFFFF, 0xFF, 0xC      ; 78 code, conforming, DPL 3
    DESC CODE_BASE, 0xFFFFF, 0x9F, 0xC      ; 80 code, conforming, DPL 0
    DESC LD, 0x1F, 0x02, 0x0                ; 88 LDT not present
    DESC CODE_BASE, 0x00FFF, 0xFB, 0x4      ; 90 code 3, limit FFFh
    DESC TC, 0x2A, 0x81, 0x0                ; 98 a 286 TSS one byte short
    DESC TB, 0x67, 0x09, 0x0                ; A0 TSS not present
    GATE 0x28, 0, 0xE5                      ; A8 task gate to C
    GATE 0x20, 0, 0x65                      ; B0 task gate, not present
    DESC CODE_BASE, 0x0FFFF, 0xFB, 0x0      ; B8 code 3, 16 bits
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
%rep 32
    %if (V == 8) || (V == 10) || (V == 11) || (V == 12) || (V == 13) || (V == 14) || (V == 17)
    HD V, 1
    %else
    HD V, 0
    %endif
    %assign V V + 1
%endrep
    HD 64, 0
hsh:                                        ; EDI = from, ECX = double words
    xor edx, edx
.l: rol edx, 5
    add edx, [edi]
    add edi, 4
    dec ecx
    jnz .l
    mov eax, edx
    out DATA_PORT, eax
    ret
show:                                       ; vector, error code, EIP, CS, flags, ESP, SS
    push ds
    push es
    push fs
    push gs
    pushad
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ebp, esp
    OUTR ebp                                ; the stack of the handler
    mov eax, [ebp + 48]
    or eax, 0xBB000000
    out DATA_PORT, eax                      ; 0 vector
    OUTR [ebp + 52]                         ; 1 error code
    OUTR [ebp + 56]                         ; 2 EIP
    OUTR [ebp + 60]                         ; 3 CS
    mov eax, [ebp + 64]
    and eax, 0x5FFFFF
    out DATA_PORT, eax                      ; 4 flags
    test byte [ebp + 60], 3
    jz .s
    OUTR [ebp + 68]                         ; 5 ESP
    OUTR [ebp + 72]                         ; 6 SS
.s: mov eax, [ebp + 44]
    shl eax, 16
    mov ax, [ebp + 40]
    out DATA_PORT, eax                      ; 7 DS ES
    mov eax, [ebp + 36]
    shl eax, 16
    mov ax, [ebp + 32]
    out DATA_PORT, eax                      ; 8 FS GS
    xor edx, edx
%assign k 0
%rep 8
%if k != 3
    rol edx, 5
    add edx, [ebp + k * 4]
%endif
%assign k k + 1
%endrep
    mov eax, edx
    out DATA_PORT, eax                      ; 9 the registers
    str eax
    shl eax, 16
    sldt ax
    out DATA_PORT, eax                      ; A TR LDTR
    mov eax, cr0
    out DATA_PORT, eax                      ; B CR0
    mov al, [GD + 0x1D]
    shl eax, 8
    mov al, [GD + 0x25]
    shl eax, 8
    mov al, [GD + 0x2D]
    shl eax, 8
    mov al, [GD + 0x35]
    out DATA_PORT, eax                      ; C the types of A, B, C, LDT
    OUTR [TA + 0x28]                        ; the EAX saved in A
    OUTR [TP + 0x28]                        ; and that in B, its EIP
    OUTR [TP + 0x20]
    OUTR [TA]                               ; D back link of A
    OUTR [TA + 0x20]                        ; E EIP of A
    mov eax, [TA + 0x24]
    and eax, 0x5FFFFF
    out DATA_PORT, eax                      ; F flags of A
    and dword [TA + 0x24], 0
    OUTR [TA + 0x38]                        ; 10 ESP of A
    mov edi, TA + 0x28
    mov ecx, 16
    call hsh                                ; 11 the rest of A
    OUTR [TB]                               ; 12 back links of B and C
    OUTR [TC]                               ; 13
    mov edi, TB + 4
    mov ecx, 25
    call hsh                                ; 14
    mov edi, TC + 4
    mov ecx, 10
    call hsh                                ; 15
    mov esp, 0x38000
    clts
    push dword 2
    popfd
    jmp [RESUME]
ent3: int 0x40                              ; the task's entry
    nop
reset:                                      ; both TSSs, the descriptors, TR and LDTR
    mov ax, 0x10
    mov es, ax
    mov esi, CODE_BASE + g2
    mov edi, GD
    mov ecx, (g2e - g2) / 4
    cld
    rep movsd
    mov edi, TA
    mov ecx, 0x100
.f: mov eax, edi
    or eax, 0xA5000000
    stosd
    loop .f
    mov dword [TA], 0x5A5A0020              ; back links
    mov dword [TA + 4], 0x3A000
    mov dword [TA + 8], 0x10
    mov dword [TA + 0x64], 0x00680000
    mov dword [TA + 0x60], 0
    mov dword [TB], 0x5B5B0000
    mov dword [TB + 4], 0x39000
    mov dword [TB + 8], 0x10
    mov dword [TB + 0x1C], 0                ; CR3
    mov dword [TB + 0x20], ent3 - $$
    mov dword [TB + 0x24], 0xAD7            ; flags
    mov dword [TB + 0x38], 0x36000
    mov dword [TB + 0x48], 0x4B             ; ES CS SS DS FS GS LDT
    mov dword [TB + 0x4C], 0x43
    mov dword [TB + 0x50], 0x4B
    mov dword [TB + 0x54], 0x4B
    mov dword [TB + 0x58], 0x4B
    mov dword [TB + 0x5C], 0
    mov dword [TB + 0x60], 0x30
    mov dword [TB + 0x64], 0x00680000
    mov dword [TC], 0x90000000              ; SP0, back link
    mov dword [TC + 4], 0x00000010          ; SS0
    mov dword [TC + 0x0C], ((ent3 - $$) << 16) ; IP
    mov dword [TC + 0x10], 0x11110AD7       ; AX, flags
    mov dword [TC + 0x14], 0x33332222       ; DX CX
    mov dword [TC + 0x18], 0x60004444       ; SP BX
    mov dword [TC + 0x1C], 0x66665555       ; SI BP
    mov dword [TC + 0x20], 0x004B7777       ; ES DI
    mov dword [TC + 0x24], 0x004B0043       ; SS CS
    mov dword [TC + 0x28], 0x0030004B       ; LDT DS
    lgdt [cs:gd2]
    xor eax, eax
    lldt ax
    mov ax, 0x18
    ltr ax
    ret
%macro GO 1+
    mov eax, 0xA1A1A1A1
    mov ecx, 0xC1C1C1C1
    mov edx, 0xD1D1D1D1
    mov ebx, 0xB1B1B1B1
    mov ebp, 0xEBEBEBEB
    mov esi, 0x51515151
    mov edi, 0xD0D0D0D0
    stc
    %1
    nop
    mov eax, 0xBAD
    out DATA_PORT, eax
%endmacro
%macro T1 2+                                ; one change (or none), the switch
    BEGIN
    mov dword [RESUME], %%b - $$
    call reset
    %1
    GO %2
%%b:
%endmacro
%macro TB_ 3+                               ; TSS B: offset, value, the switch
    BEGIN
    mov dword [RESUME], %%b - $$
    call reset
    mov dword [TB + %1], %2
    GO %3
%%b:
%endmacro
%macro TI 3                                 ; IRETD with NT = 1: the back link, B's type, a change of B's flags
    BEGIN
    mov dword [RESUME], %%b - $$
    call reset
    mov word [TA], %1
    mov byte [GD + ((%1) & 0xF8) + 5], %2
    mov dword [TB + 0x24], %3
    pushfd
    or dword [esp], 0x4000
    popfd
    mov eax, 0xA1A1A1A1
    mov edi, 0xD0D0D0D0
    iretd
    nop
    mov eax, 0xBAD
    out DATA_PORT, eax
%%b:
%endmacro
body:
    mov edi, ID
    mov ecx, 0x200
    xor eax, eax
    rep stosd
%assign V 0
%rep 32
    mov dword [ID + V * 8], 0x80000 | (hh %+ V - $$)
    mov dword [ID + V * 8 + 4], 0x8E00
%assign V V + 1
%endrep
    mov dword [ID + 64 * 8], 0x80000 | (hh64 - $$)
    mov dword [ID + 64 * 8 + 4], 0xEE00
    mov dword [ID + 0x30 * 8], 0x200000     ; 30 a task gate to B
    mov dword [ID + 0x30 * 8 + 4], 0x8500
    mov dword [ID + 0x31 * 8], 0x280000     ; 31 a task gate to C
    mov dword [ID + 0x31 * 8 + 4], 0x8500
    lidt [cs:id2]
TP  equ 0x2FFA0                             ; the 386 task on two pages: 60h and what follows on the second one
PTE equ 0x1000 + 0x30 * 4
    jmp near bod2
hpf:                                        ; the page fault
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    clts
    push dword 2
    popfd
    jmp [RESUME]
%macro TS 3+                                ; the switch that fails; its registers are those of GO; EAX for the second one, the second one
    BEGIN
    mov dword [RESUME], %%b - $$
    call reset
    mov esi, TB
    mov edi, TP
    mov ecx, 0x1A
    rep movsd
    mov word [GD + 0x22], TP & 0xFFFF
    and byte [PTE], 0xFE
    mov eax, cr3
    mov cr3, eax
    mov eax, 0xA1A1A1A1
    mov ecx, 0xC1C1C1C1
    mov edx, 0xD1D1D1D1
    mov ebx, 0xB1B1B1B1
    mov ebp, 0xEBEBEBEB
    mov esi, 0x51515151
    mov edi, 0xD0D0D0D0
    stc
    %1 0x20:0
    jmp near %%b                            ; (KVM loses the page fault of a task switch)
%%b:
    or byte [PTE], 1
    mov eax, cr3
    mov cr3, eax
    mov byte [GD + 0x25], 0x89              ; the 80386 has marked it busy
    mov byte [GD + 0x1D], 0x89              ; and changed TR's descriptor register
    mov ax, 0x18
    ltr ax
    mov dword [RESUME], %%c - $$
    mov eax, %2
    mov ecx, 0x34343434
    mov edx, 0x56565656
    mov ebx, 0x78787878
    mov ebp, 0x9A9A9A9A
    mov esi, 0xBCBCBCBC
    mov edi, 0xDEDEDEDE
    mov esp, 0x37F00
    %3
    nop
%%c:
%endmacro

hr:                                         ; the page fault's handler: both pages there again, B available, back to the instruction
    push eax
    inc dword [ss:VR]
    or byte [ss:PTE], 1
    or byte [ss:0x1000 + 0x2D * 4], 1
    mov eax, cr3
    mov cr3, eax
    and byte [ss:GD + 0x25], 0xFD
    pop eax
    add esp, 4
    iretd

%macro PREP 0
    call reset
    mov esi, TB
    mov edi, TP
    mov ecx, 0x1A
    rep movsd
    mov dword [TP + 0x28], 0xBBBBBBBB
    mov word [GD + 0x22], TP & 0xFFFF
    mov dword [VR], 0
    and byte [PTE], 0xFE
    mov eax, cr3
    mov cr3, eax
%endmacro
%macro REGS 0
    mov eax, 0xA1A1A1A1
    mov ecx, 0xC1C1C1C1
    mov edx, 0xD1D1D1D1
    mov ebx, 0xB1B1B1B1
    mov ebp, 0xEBEBEBEB
    mov esi, 0x51515151
    mov edi, 0xD0D0D0D0
%endmacro
%macro RT 1+                                ; the restart
    BEGIN
    mov dword [RESUME], %%b - $$
    PREP
    REGS
    %1
%%n: nop
    mov eax, 0xBAD                          ; behind the switch: B did not run
    out DATA_PORT, eax
    mov eax, %%n - $$
    out DATA_PORT, eax                      ; the address behind the switch
%%b:
    mov ax, 0x10
    mov ds, ax
    str eax
    out DATA_PORT, eax                      ; TR
    OUTR [TP + 0x20]                        ; EIP in B's TSS (ent3 is right)
    OUTR [TP + 0x28]                        ; EAX in B's TSS (BBBBBBBB is right)
    OUTR [TP + 0x4C]                        ; CS in B's TSS (43 is right)
    mov eax, ent3 - $$
    out DATA_PORT, eax
    OUTR [VR]
%endmacro
%macro SC 1+                                ; the handler goes to C
    BEGIN
    mov dword [RESUME], %%b - $$
    PREP
    REGS
    %1
    nop
    mov eax, 0xBAD
    out DATA_PORT, eax
%%b:
    mov ax, 0x10
    mov ds, ax
    or byte [PTE], 1
    mov eax, cr3
    mov cr3, eax
    OUTR [TP + 0x20]                        ; EIP in B's TSS (ent3 is right)
    OUTR [TP + 0x28]                        ; EAX in B's TSS (BBBBBBBB is right)
    OUTR [TP + 0x4C]                        ; CS in B's TSS (43 is right)
%endmacro
    jmp near bod2
align 16
hs:                                         ; the page fault's handler of a system that schedules another task meanwhile
    push eax
    or byte [ss:PTE], 1
    mov eax, cr3
    mov cr3, eax
    pop eax
    mov eax, 0x77777777
    jmp 0x28:0
    nop
bod2:
    mov dword [ID + 14 * 8], 0x80000 | (hr - $$)
    RT jmp 0x20:0                           ; 1
    RT call 0x20:0                          ; 2
    RT int 0x30                             ; 3
    mov dword [ID + 14 * 8], 0x80000 | (hs - $$)
    SC jmp 0x20:0                           ; 4
    SC call 0x20:0                          ; 5
    SC int 0x30                             ; 6

    mov al, 1
    out STATUS_PORT, al
    hlt
