; p2i_cr3front: 39 kinds of access right in front of MOV CR3 or INVLPG: the access belongs to the old tables. The words demanded are a real Intel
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
; gk_c31: level 0, an access to memory and right behind it MOV CR3 to tables where the page stands elsewhere (or another entry for the page and INVLPG), one read there, and back. The access
; belongs to the first tables, whatever it is: a store that waits, an x87 store beside the processor, a string, the second page of a crossing access. (part K, 2026-12-24)
; each case four times: the page touched before or not, its Dirty bit set or clear. A case's word: a hash of the four physical pages' places, of the registers, of the x87's stack, of the Dirty bits.
PD2   equ 0x4A000
PT2   equ 0x4B000
X     equ 0x146000                          ; first tables: 46000h, 48000h; second tables: 47000h, 49000h
SCR   equ 0x45000
FSV   equ 0x45800
VAR   equ 0x24000
REGS  equ 0x24010
E1    equ PTAB + 0x146 * 4
E2    equ PT2 + 0x146 * 4
    jmp near go
hbad: mov al, 0xFF
    out STATUS_PORT, al
    hlt
fill: ; EDI, EAX: the first 128 and the last 64 bytes of a page
    mov ecx, 32
    rep stosd
    add edi, 0x1000 - 192
    mov ecx, 16
    rep stosd
    ret
cprep: mov edi, 0x46000
    mov eax, 0x40214021
    call fill
    mov edi, 0x47000
    mov eax, 0x40314031
    call fill
    mov edi, 0x48000
    mov eax, 0x40414041
    call fill
    mov edi, 0x49000
    mov eax, 0x40514051
    call fill
    mov edi, SCR
    mov eax, 0x40614061
    call fill
    xor edx, edx
    test byte [VAR], 2
    jz .d
    mov edx, 0x40
.d: mov dword [E1], 0x46003
    or [E1], edx
    mov dword [E1 + 4], 0x48003
    or [E1 + 4], edx
    mov dword [E2], 0x47003
    or [E2], edx
    mov dword [E2 + 4], 0x49003
    or [E2 + 4], edx
    mov eax, cr3
    mov cr3, eax
    test byte [VAR], 1
    jz .c
    mov eax, [X + 0x200]
    mov eax, [X + 0x1200]
.c: fninit
    mov ebx, PD2
    xor ebp, ebp
    mov edi, SCR
    mov ecx, 3
    mov edx, 0x0BADF00D
    mov eax, 0x12345678
    ret
hashr: ; EAX: the hash; ESI: from; ECX: dwords
    rol eax, 7
    add eax, [esi]
    add esi, 4
    dec ecx
    jnz hashr
    ret
pagh: mov ecx, 32
    call hashr
    add esi, 0x1000 - 192
    mov ecx, 16
    call hashr
    ret
cout: mov [REGS], eax
    mov [REGS + 4], ecx
    mov [REGS + 8], edx
    mov [REGS + 12], esi
    mov [REGS + 16], edi
    fnsave [FSV]
    fwait
    mov ax, [FSV + 4]
    and eax, 0x3FFF                         ; without C3
    and eax, 0xFFFFB8FF
    mov [REGS + 20], eax
    movzx eax, word [FSV + 8]
    mov [REGS + 24], eax
    mov eax, [E1]
    and eax, 0xFFFFF040
    mov [REGS + 28], eax
    mov eax, [E1 + 4]
    and eax, 0xFFFFF040
    mov [REGS + 32], eax
    mov eax, [E2]
    and eax, 0xFFFFF040
    mov [REGS + 36], eax
    mov eax, [E2 + 4]
    and eax, 0xFFFFF040
    mov [REGS + 40], eax
    xor eax, eax
    mov esi, 0x46000
    call pagh
    mov esi, 0x47000
    call pagh
    mov esi, 0x48000
    call pagh
    mov esi, 0x49000
    call pagh
    mov esi, SCR
    call pagh
    mov esi, REGS
    mov ecx, 11
    call hashr
    mov esi, FSV + 28
    mov ecx, 20
    call hashr
    out DATA_PORT, eax
    ret
%macro CC 3                                 ; what comes before, the place in the page, the instruction
%assign V 0
%rep 4
    mov dword [VAR], V
    call cprep
    mov esi, X + %2
    %1
    %3
    mov cr3, ebx
    mov edx, [X + 0x10]
    mov cr3, ebp
    call cout
%assign V V + 1
%endrep
%endmacro
%macro CI 3                                 ; the same with another entry and INVLPG
%assign V 0
%rep 4
    mov dword [VAR], V
    call cprep
    mov esi, X + %2
    mov ebx, 0x47003
    mov ebp, 0x46003
    %1
    %3
    mov [E1], ebx
    invlpg [X]
    mov edx, [X + 0x10]
    mov [E1], ebp
    invlpg [X]
    call cout
%assign V V + 1
%endrep
%endmacro
%macro ALLI 2                               ; CC or CI, the place
    %1 nop, %2, {mov [esi], eax}
    %1 nop, %2, {mov [esi], ax}
    %1 nop, %2, {mov dword [esi], 0x7654321}
    %1 nop, %2, {add [esi], eax}
    %1 nop, %2, {xchg [esi], eax}
    %1 nop, %2, {lock xadd [esi], eax}
    %1 nop, %2, {bts dword [esi], 9}
    %1 nop, %2, {shld [esi], eax, 5}
    %1 {xchg esi, edi}, %2, movsd
    %1 {xchg esi, edi}, %2, {rep movsd}
    %1 {xchg esi, edi}, %2, {rep stosd}
    %1 nop, %2, {rep movsd}
    %1 nop, %2, lodsd
    %1 nop, %2, {push dword [esi]}
    %1 nop, %2, {pop eax}
    %1 {push eax}, %2, {pop dword [esi]}
    %1 nop, %2, {mov eax, [esi]}
    %1 nop, %2, {movzx eax, word [esi]}
    %1 nop, %2, {cmpxchg [esi], ecx}
%endmacro
%macro FPIS 0
    fldpi
    fsqrt
%endmacro
%macro ALLF 2
    %1 fldpi, %2, {fst dword [esi]}
    %1 fldpi, %2, {fst qword [esi]}
    %1 fldpi, %2, {fstp tword [esi]}
    %1 fldpi, %2, {fist word [esi]}
    %1 fldpi, %2, {fistp dword [esi]}
    %1 fldpi, %2, {fistp qword [esi]}
    %1 fldpi, %2, {fbstp [esi]}
    %1 fldpi, %2, {fnstcw [esi]}
    %1 fldpi, %2, {fnstsw [esi]}
    %1 fninit, %2, {fnstenv [esi]}
    %1 fninit, %2, {fnsave [esi]}
    %1 fldpi, %2, {fld dword [esi]}
    %1 fldpi, %2, {fld qword [esi]}
    %1 fldpi, %2, {fld tword [esi]}
    %1 fldpi, %2, {fild word [esi]}
    %1 fldpi, %2, {fild qword [esi]}
    %1 fldpi, %2, {fbld [esi]}
    %1 fldpi, %2, {fadd qword [esi]}
    %1 fldpi, %2, {fdiv dword [esi]}
    %1 FPIS, %2, {fstp qword [esi]}
%endmacro
go: mov dword [PTAB + 0x146 * 4], 0x46003
    mov dword [PTAB + 0x147 * 4], 0x48003
    mov esi, PTAB                           ; the second tables: the first ones' copy, but for the two pages
    mov edi, PT2
    mov ecx, 0x400
    rep movsd
    mov edi, PD2
    mov ecx, 0x400
    xor eax, eax
    rep stosd
    mov dword [PD2], PT2 + 7
    mov eax, cr3
    mov cr3, eax
    ALLI CC, 0x10
    ALLF CC, 0x10
    mov eax, 0xAAAAAAAA
    out DATA_PORT, eax
    ALLI CC, 0xFFE
    ALLF CC, 0xFFD
    mov eax, 0xBBBBBBBB
    out DATA_PORT, eax
    ALLI CI, 0x10
    ALLF CI, 0x10
    mov al, 1
    out STATUS_PORT, al
    hlt

    mov al, 1
    out STATUS_PORT, al
    hlt
