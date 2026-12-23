; p2i_dbgtask: the debugger as a task of its own: an instruction breakpoint, a guarded move, F1, INT 1, a data breakpoint, without and with TF (dbtf,
; dbrf, tsksv). The words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 2 d 14 16 (hexadecimal): task switches of
; the i5's side are run by the hypervisor's software.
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
; the debugger as a task (vector 1 a task gate): an instruction breakpoint, a guarded move, F1, INT 1, a data breakpoint, without and with TF. The debugger
; task goes back with RF as it was saved in the old TSS, or sets it there. Every #DB: EIP in the old TSS, its flags (RF NT TF IF), DR6; at most four
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
T1  equ 0x26000
T2  equ 0x27000
LFT equ 0x2E900
MOD equ 0x2E904
WV  equ 0x2B018
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, level 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, level 0
    DESC T1, 0x67, 0x89, 0x0                ; 18 TSS of the program
    DESC T2, 0x67, 0x89, 0x0                ; 20 TSS of the debugger
g2e:
gd2: dw 0xFF
    dd GD
id2: dw 0x7FF
    dd ID
dbg:
    mov eax, 0x01000000
    or eax, [T1 + 0x20]
    out DATA_PORT, eax
    mov eax, [T1 + 0x24]
    and eax, 0x14300
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    dec dword [LFT]
    jnz .k
    mov dr7, eax
    and dword [T1 + 0x24], ~0x100
.k: cmp dword [MOD], 0
    je .o
    or dword [T1 + 0x24], 0x10000
.o: iretd
    jmp near dbg
%macro ONE 4+                               ; RF set by the debugger, DR7, flags, the code
    BEGIN
    mov dword [LFT], 4
    mov dword [MOD], %1
    xor eax, eax
    mov dr6, eax
    mov eax, %%t - $$ + CODE_BASE
    mov dr0, eax
    mov eax, WV
    mov dr1, eax
    mov esi, CODE_BASE + g2                 ; (both TSSs available again)
    mov edi, GD
    mov ecx, (g2e - g2) / 4
    rep movsd
    mov edi, T1
    mov ecx, 0x1A
    xor eax, eax
    rep stosd
    mov edi, T2
    mov ecx, 0x1A
    rep stosd
    mov ax, 0x18
    ltr ax
    mov eax, cr3
    mov [T1 + 0x1C], eax
    mov [T2 + 0x1C], eax
    mov dword [T2 + 0x20], dbg - $$
    mov dword [T2 + 0x24], 2
    mov dword [T2 + 0x38], 0x36000
    mov dword [T2 + 0x4C], 0x08
    mov dword [T2 + 0x48], 0x10
    mov dword [T2 + 0x50], 0x10
    mov dword [T2 + 0x54], 0x10
    mov dword [T2 + 0x58], 0x10
    mov dword [T2 + 0x5C], 0x10
    mov dword [T2 + 0x64], 0x00680000
    xor ebx, ebx
    push dword %3
    push cs
    push dword %%g - $$
    mov eax, %2
    mov dr7, eax
    iretd
%%g: nop
%%t: %4
    inc ebx
    nop
    nop
    xor eax, eax
    mov dr7, eax
    clts
    push dword 2
    popfd
    OUTR ebx
%endmacro
%macro ALL 1
    ONE %1, 0x3, 0x2, inc ebx               ; an instruction breakpoint
    ONE %1, 0x3, 0x102, inc ebx             ; with TF
    ONE %1, 0, 0x102, inc ebx               ; TF alone
    ONE %1, 0x00D0000C, 0x2, mov [WV], ebx  ; a data breakpoint
    ONE %1, 0x00D0000C, 0x102, mov [WV], ebx
    ONE %1, 0x2000, 0x2, mov eax, dr1       ; GD
    ONE %1, 0x2000, 0x102, mov eax, dr1
    ONE %1, 0, 0x2, db 0xCD, 0x01           ; INT 1
    ONE %1, 0, 0x102, db 0xCD, 0x01
    ONE %1, 0, 0x2, db 0xF1                 ; F1
    ONE %1, 0, 0x102, db 0xF1
%endmacro
body:
    lgdt [cs:gd2]
    mov edi, ID
    mov ecx, 0x200
    xor eax, eax
    rep stosd
    mov dword [ID + 8], 0x00200000
    mov dword [ID + 12], 0x8500
    lidt [cs:id2]
    ALL 0                                   ; 01-0B RF as saved
    ALL 1                                   ; 0C-16 RF set in the TSS

    mov al, 1
    out STATUS_PORT, al
    hlt
