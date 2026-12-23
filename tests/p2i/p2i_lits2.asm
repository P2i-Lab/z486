; p2i_lits2: constants, far pointers, ENTER, returns and branch targets at the sixteen places of a line of the code cache (lits, pqen, fladd, wrown,
; protsrc, tgtsum). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; rv1_lit: every plan of literals, far pointers, ENTER, returns and branch targets, at the sixteen places of a line (reader R1, 2026-12-23;
; changes lits, pqen, fladd, wrown, protsrc for CS, tgtsum). Each case: EAX, ECX, two memory words, the carry
MA equ 0x9000
    jmp near lit_go
lprep:
    mov dword [MA], 0x80C1F2A3
    mov dword [MA + 4], 0x7F03E5D7
    mov dword [MA + 8], MA
    mov dword [MA - 4], 0x0FEDCBA9
    mov ebp, MA
    mov ebx, MA + 0x100
    mov edx, 0x0F0F1E2D
    mov ecx, 0x11223344
    mov eax, 0x55667788
    ret
lshow:
    pushfd
    pop esi
    and esi, 1
    mov edi, eax
    OUTR edi
    OUTR ecx
    mov eax, [MA]
    out DATA_PORT, eax
    mov eax, [MA + 4]
    out DATA_PORT, eax
    OUTR esi
    ret
%macro FB 1                     ; begin a case: the place of the instruction in its line
    BEGIN
    call lprep
    jmp short %%go
    align 16
    times %1 nop
%%go:
%endmacro
%macro FE 0
    call lshow
%endmacro
lit_go:
%assign AL 0
%rep 16
    FB AL                       ; disp32 + imm32
    mov dword [MA], 0x12345678
    FE
    FB AL                       ; disp8 + imm32
    mov dword [ebp + 4], 0x89ABCDEF
    FE
    FB AL                       ; disp32 + imm8, extended
    add dword [MA], byte -7
    FE
    FB AL                       ; disp8 + imm8, extended, both in the window
    adc dword [ebp + 4], byte -7
    FE
    FB AL                       ; disp32 (negative) + imm32
    xor dword [ebx - 0x100], strict dword 0x01020304
    FE
    FB AL                       ; disp8 + imm16, both in the window
    mov word [ebp + 4], 0x9234
    FE
    FB AL                       ; disp32 + imm16
    sub word [MA], 0x9876
    FE
    FB AL                       ; disp32 + imm8 of three operands
    imul eax, [MA + 4], byte -5
    FE
    FB AL                       ; disp8 + imm32 of three operands
    imul eax, [ebp + 4], strict dword 0x01000001
    FE
    FB AL                       ; no displacement, an immediate: registers
    imul eax, ecx, strict dword 0x7FFF1234
    FE
    FB AL                       ; no displacement, an immediate: memory without displacement
    and dword [ebx + ecx - 0x11223444], byte 0x3C
    FE
    FB AL
    shld [ebp + 4], ecx, 7
    FE
    FB AL
    bts dword [MA], 29
    FE
    FB AL
    push strict dword 0x93572468
    pop ecx
    push byte -9
    pop eax
    FE
    FB AL
    push word 0x8001
    pop cx
    FE
    FB AL                       ; an immediate alone behind the ModR/M byte, extended or not
    mov ebx, MA
    and dword [ebx], byte -0x3C
    add dword [ebx + 4], strict dword 0x80808081
    mov dword [ebx], 0xC0DEC0DE
    FE
    FB AL                       ; ENTER, level 0
    enter 0x8010, 0
    mov ecx, ebp
    sub ecx, esp
    leave
    FE
    FB AL                       ; ENTER, level 2
    enter 8, 2
    mov ecx, ebp
    sub ecx, esp
    mov eax, [ebp - 4]
    leave
    FE
    FB AL                       ; ENTER with 16-bit operands
    mov edi, esp
    db 0x66, 0xC8, 6, 0, 1
    mov ecx, esp
    sub ecx, edi
    mov esp, edi
    mov ebp, MA
    FE
    FB AL                       ; far jump, 32-bit offset
    jmp dword 0x08:la_%[AL]
    mov ecx, 0xBAD0001
la_%[AL]: jz near lb_%[AL]
    inc ecx
lb_%[AL]:
    FE
    FB AL                       ; far jump, 16-bit offset
    jmp word 0x08:lc_%[AL]
    mov ecx, 0xBAD0002
lc_%[AL]: jnz short ld_%[AL]
    dec ecx
ld_%[AL]:
    FE
    FB AL                       ; far calls
    call dword 0x08:le_%[AL]
    jmp short lf_%[AL]
le_%[AL]: mov ecx, [esp + 4]
    retf
lf_%[AL]: call word 0x08:lg_%[AL]
    jmp short lh_%[AL]
lg_%[AL]: movzx eax, word [esp + 2]
    retfw
lh_%[AL]:
    FE
    FB AL                       ; near returns, a branch at the place they come back to
    push eax
    push ecx
    call li_%[AL]
    jz lj_%[AL]
    mov ecx, 0xBAD0003
lj_%[AL]: jmp short lk_%[AL]
li_%[AL]: cmp eax, eax
    ret 8
lk_%[AL]:
    FE
    FB AL                       ; indirect jump and call, a branch at the target
    mov edx, ll_%[AL]
    jmp edx
    mov ecx, 0xBAD0004
ll_%[AL]: jmp strict near lm_%[AL]
    mov ecx, 0xBAD0005
lm_%[AL]: mov edx, ln_%[AL]
    call edx
    jmp short lo_%[AL]
ln_%[AL]: loop lp_%[AL]
    mov ecx, 0xBAD0006
lp_%[AL]: ret
lo_%[AL]:
    FE
    FB AL                       ; a call through memory
    mov dword [MA + 4], lq_%[AL]
    call dword [ebp + 4]
    jc short lr_%[AL]
lq_%[AL]: stc
    jc short ls_%[AL]
    mov ecx, 0xBAD0007
ls_%[AL]: ret
lr_%[AL]:
    mov dword [MA + 4], 0
    FE
    FB AL                       ; moffs, both address sizes; accumulator and immediate
    mov eax, [MA + 4]
    xor eax, 0x5A5AA5A5
    a16 mov [MA], ax
    a16 mov ecx, [MA]
    test eax, 0x80000001
    FE
    FB AL                       ; control registers (the immediate that D1 puts there)
    mov ecx, cr0
    mov cr0, ecx
    and ecx, 1
    mov eax, cr3
    mov cr3, eax
    xor eax, eax
    FE
    FB AL                       ; a 16-bit address with displacement and immediate
    mov edi, 0x6F00
    a16 mov dword [bx + di - 0x7000], 0x0BADF00D
    a16 add word [MA + 4], byte -2
    FE
%assign AL AL + 1
%endrep

    mov al, 1
    out STATUS_PORT, al
    hlt
