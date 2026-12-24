; p2i_late4: every way to write a register, the flags or ESP late, then a fault, 4 of 4 (espst). The words demanded are ours; those of a real Intel
; processor (i5, /dev/kvm) differ in cases 10 38 5c 64 (hexadecimal): the overflow flag of SHRD, DIV, SHL and BSR, undefined.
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
; h_late4: a register, the flags, the stack pointer or a memory operand written late by one instruction, and a fault, a trap or a refused fetch in the very next one: the handler must find the
; first one's complete result and nothing of the second. Every writer W (about 105) stands in front of every kind of fault F (19); each pair runs four times: cold code, everything in the caches,
; the operand's and the stack's lines thrown out, the writer as the jump's target itself. A word = a hash over the registers, the frame, CR2 and the memory of the four runs; flags that
; Intel leaves undefined behind a writer are masked out. Case = the writer's number, position = the fault's.
%assign PART 4
%assign DET -1
MA    equ 0x22040                          ; the writers' operands, 16 dwords
MC    equ 0x22080                          ; constants
CSEL  equ MC
CPTR  equ MC + 4
CNP   equ MC + 12
CZERO equ MC + 16
CBND  equ MC + 20
CUR   equ 0x21000                          ; the pair's number
RND   equ 0x21004
HASH  equ 0x21008
PPTR  equ 0x2100C
FMSK  equ 0x21010
EMSK  equ 0x21014
IDTD  equ 0x21100
IDTN  equ 0x21800
%define NF 19
    jmp near body
; ---- the writers: a macro each, WMn = the flags that count behind it
%define ALLF 0xFFFFFFFF
%macro W1 0
    mov eax, [MA]
%endmacro
%macro W2 0
    add eax, [MA]
%endmacro
%macro W3 0
    adc ebx, [MA + 4]
%endmacro
%macro W4 0
    mov ax, [MA + 2]
%endmacro
%macro W5 0
    mov ah, [MA + 1]
%endmacro
%macro W6 0
    movzx ecx, byte [MA + 3]
%endmacro
%macro W7 0
    movsx edx, word [MA + 6]
%endmacro
%macro W8 0
    imul eax, [MA + 8]
%endmacro
%macro W9 0
    imul ecx, ecx
%endmacro
%macro W10 0
    shl eax, 1
%endmacro
%macro W11 0
    shl ebx, cl
%endmacro
%macro W12 0
    sar edx, 5
%endmacro
%macro W13 0
    rcl eax, 1
%endmacro
%macro W14 0
    rol eax, cl
%endmacro
%macro W15 0
    shld eax, ebx, 4
%endmacro
%macro W16 0
    shrd ebx, eax, cl
%endmacro
%macro W17 0
    pop eax
%endmacro
%macro W18 0
    pop dword [MA + 12]
%endmacro
%macro W19 0
    push eax
%endmacro
%macro W20 0
    xchg eax, [MA]
%endmacro
%macro W21 0
    inc dword [MA + 4]
%endmacro
%macro W22 0
    add [MA], eax
%endmacro
%macro W23 0
    add byte [MA + 5], 5
%endmacro
%macro W24 0
    bt eax, 3
%endmacro
%macro W25 0
    bts dword [MA], 5
%endmacro
%macro W26 0
    sete al
%endmacro
%macro W27 0
    mul ebx
%endmacro
%macro W28 0
    mul byte [MA + 1]
%endmacro
%macro W29 0
    neg ebx
%endmacro
%macro W30 0
    lahf
%endmacro
%macro W31 0
    sahf
%endmacro
%macro W32 0
    mov esp, 0x1BF00
    shl esp, 1
%endmacro
%macro W33 0
    mov esp, [MA + 16]
%endmacro
%macro W34 0
    add esp, [MA + 20]
%endmacro
%macro W35 0
    mov sp, [MA + 24]
%endmacro
%macro W36 0
    push dword 0x0CD5
    popfd
%endmacro
%macro W37 0
    std
%endmacro
%macro W38 0
    leave
%endmacro
%macro W39 0
    enter 8, 0
%endmacro
%macro W40 0
    xadd [MA], eax
%endmacro
%macro W41 0
    xadd eax, ebx
%endmacro
%macro W42 0
    cmpxchg [MA], ebx
%endmacro
%macro W43 0
    cmpxchg [MA + 28], ebx
%endmacro
%macro W44 0
    bswap ecx
%endmacro
%macro W45 0
    lodsd
%endmacro
%macro W46 0
    stosd
%endmacro
%macro W47 0
    movsd
%endmacro
%macro W48 0
    rep movsd
%endmacro
%macro W49 0
    rep stosb
%endmacro
%macro W50 0
    cmpsb
%endmacro
%macro W51 0
    scasd
%endmacro
%macro W52 0
    cdq
%endmacro
%macro W53 0
    cmc
%endmacro
%macro W54 0
    daa
%endmacro
%macro W55 0
    aam
%endmacro
%macro W56 0
    div ebx
%endmacro
%macro W57 0
    idiv byte [MA + 9]
%endmacro
%macro W58 0
    lea eax, [ebx + ecx * 4 + 5]
%endmacro
%macro W59 0
    mov es, [CSEL]
%endmacro
%macro W60 0
    les edx, [CPTR]
%endmacro
%macro W61 0
    call near %%n
%%n:
%endmacro
%macro W62 0
    push dword %%r
    ret
    ud2
%%r:
%endmacro
%macro W63 0
    jc short %%t
    ud2
%%t:
%endmacro
%macro W64 0
    fstp dword [MA + 32]
%endmacro
%macro W65 0
    fistp dword [MA + 36]
%endmacro
%macro W66 0
    fnstsw ax
%endmacro
%macro W67 0
    fnstcw [MA + 40]
%endmacro
%macro W68 0
    xlatb
%endmacro
%macro W69 0
    setc [MA + 44]
%endmacro
%macro W70 0
    pushad
%endmacro
%macro W71 0
    popad
%endmacro
%macro W72 0
    pushfd
%endmacro
%macro W73 0
    db 0x66, 0x0F, 0x01, 0xE0              ; smsw ax (as bytes: the two assemblers write it otherwise)
%endmacro
%macro W74 0
    lar eax, [CSEL]
%endmacro
%macro W75 0
    lsl edx, [CSEL]
%endmacro
%macro W76 0
    verr [CSEL]
%endmacro
%macro W77 0
    mov eax, cr0
%endmacro
%macro W78 0
    sti
%endmacro
%macro W79 0
    cwde
%endmacro
%macro W80 0
    lds esi, [CPTR]
%endmacro
%macro W81 0
    mov [MA + 48], eax
%endmacro
%macro W82 0
    mov [MA + 53], ax
%endmacro
%macro W83 0
    and [MA], ecx
%endmacro
%macro W84 0
    not dword [MA + 4]
%endmacro
%macro W85 0
    sbb ecx, [MA + 8]
%endmacro
%macro W86 0
    cmp eax, [MA]
%endmacro
%macro W87 0
    test [MA], ebx
%endmacro
%macro W88 0
    push dword [MA + 4]
%endmacro
%macro W89 0
    rep lodsb
%endmacro
%macro W90 0
    repe cmpsb
%endmacro
%macro W91 0
    repne scasb
%endmacro
%macro W92 0
    shl dword [MA], 3
%endmacro
%macro W93 0
    rcr word [MA + 4], 1
%endmacro
%macro W94 0
    lea esp, [esp - 8]
%endmacro
%macro W95 0
    mov esp, ebp
%endmacro
%macro W96 0
    xchg esp, [MA + 16]
%endmacro
%macro W97 0
    fadd dword [MA + 56]
%endmacro
%macro W98 0
    imul edx, [MA + 8], 7
%endmacro
%macro W99 0
    bsf eax, [MA]
%endmacro
%macro W100 0
    bsr eax, [MA]
%endmacro
%macro W101 0
    aad
%endmacro
%macro W102 0
    push dword 0x10
    pop es
%endmacro
%macro W103 0
    push es
%endmacro
%macro W104 0
    push dword 0x37C00
    pop esp
%endmacro
%macro W105 0
    push dword 0x55
    push dword %%r
    ret 4
    ud2
%%r:
%endmacro
%macro W106 0
    sub esp, 12
%endmacro
%macro W107 0
    pop word [MA + 14]
%endmacro
%macro W108 0
    mov [MA + 14], ebx
%endmacro
NW    equ 108
; the flags that count (undefined ones out)
align 4
wmask:
%assign w 1
%rep 108
%if (w = 8) || (w = 9) || (w = 27) || (w = 28) || (w = 98)
    dd ~0xD4
%elif (w = 10) || (w = 32) || (w = 83) || (w = 87)
    dd ~0x10
%elif (w = 11) || (w = 12) || (w = 15) || (w = 16) || (w = 92)
    dd ~0x810
%elif (w = 14) || (w = 54)
    dd ~0x800
%elif (w = 24) || (w = 25)
    dd ~0x894
%elif (w = 55) || (w = 101)
    dd ~0x811
%elif (w = 56) || (w = 57)
    dd ~0x8D5
%elif (w = 99) || (w = 100)
    dd ~0x895
%else
    dd ALLF
%endif
%assign w w + 1
%endrep
; ---- the faults
%macro F1 0
    mov ecx, [0x7F000]
%endmacro
%macro F2 0
    mov [0x7F010], ecx
%endmacro
%macro F3 0
    add dword [0x7F020], 5
%endmacro
%macro F4 0
    mov ecx, [fs:0x2000]
%endmacro
%macro F5 0
    fld dword [0x7F030]
%endmacro
%macro F6 0
    fistp qword [0x7F040]
%endmacro
%macro F7 0
    div dword [ss:CZERO]
%endmacro
%macro F8 0
    int 0x30
%endmacro
%macro F9 0
    ud2
%endmacro
%macro F10 0
    pop dword [0x7F060]
%endmacro
%macro F11 0
    push dword [0x7F070]
%endmacro
%macro F12 0
    call dword [0x7F080]
%endmacro
%macro F13 0
    mov gs, [ss:CNP]
%endmacro
%macro F14 0
    jmp near (0x7F000 - CODE_BASE)
%endmacro
%macro F15 0
    bound ebp, [ss:CBND]
%endmacro
%macro F16 0
    mov ecx, [0x7EFFE]
%endmacro
%macro F17 0
    mov [0x7EFFE], ecx
%endmacro
%macro F18 0
    into
%endmacro
%macro F19 0
    xchg ecx, [0x7F050]
%endmacro
; ---- the pairs of this part
%assign w PART
%assign k 0
%rep 27
%assign ff 1
%rep NF
p%[k]:
    nop
    nop
    nop
    nop
    W%[w]
    F%[ff]
    jmp near nofault
%assign ff ff + 1
%assign k k + 1
%endrep
%assign w w + 4
%endrep
%assign NPAIRS k
align 4
ptab_:
%assign i 0
%rep k
    dd p%[i]
%assign i i + 1
%endrep
; ---- the handlers: one frame for every vector
align 16
stubs:
%assign v 0
%rep 49
    align 16
%if (v != 8) && (v != 10) && (v != 11) && (v != 12) && (v != 13) && (v != 14) && (v != 17)
    push dword 0
%endif
    push dword v
    jmp near hcom
%assign v v + 1
%endrep
nofault:
    pushfd
    push cs
    push dword 0
    push dword 0
    push dword 0xFF
    jmp near hcom
align 16
hcom:                                       ; EDI ESI EBP ESP EBX EDX ECX EAX | vector, code, EIP, CS, EFLAGS
    pushad
    cld
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ebp, esp
    mov ax, [ebp + 44]                      ; CS's upper half is no part of it
    movzx eax, ax
    mov [ebp + 44], eax
    mov eax, [FMSK]
    and [ebp + 48], eax
    mov eax, [EMSK]
    and [ebp + 36], eax
    xor ebx, ebx
    cmp dword [ebp + 32], 14
    jne .nocr2
    mov ebx, cr2
    and ebx, 0xFFFFFFF8
.nocr2:
    mov edx, [HASH]
    mov esi, ebp
    mov ecx, 13
.h1: mov eax, [esi]
%if DET >= 0
    call near detail
%endif
    rol edx, 5
    add edx, eax
    add esi, 4
    dec ecx
    jnz .h1
    mov eax, ebx
%if DET >= 0
    call near detail
%endif
    rol edx, 5
    add edx, eax
    mov ecx, 12                             ; what the first one left on the stack
.h2: cmp esi, 0x37E10
    jae .h3
    mov eax, [esi]
    add esi, 4
%if DET >= 0
    call near detail
%endif
    rol edx, 5
    add edx, eax
    dec ecx
    jnz .h2
.h3: mov esi, MA                            ; and in its operands
    mov ecx, 16
.h4: mov eax, [esi]
    add esi, 4
%if DET >= 0
    call near detail
%endif
    rol edx, 5
    add edx, eax
    dec ecx
    jnz .h4
    mov eax, [0x7EFFC]
    rol edx, 5
    add edx, eax
    mov eax, [0x2C000]
    rol edx, 5
    add edx, eax
    mov [HASH], edx
    mov esp, 0x38000
    jmp near back
%if DET >= 0
detail:
    push edx
    mov edx, [CUR]
    cmp edx, DET
    pop edx
    jne .no
    out DATA_PORT, eax
.no: ret
%endif
align 4
mtab: dd 0x89ABCDEF, 0x00FF7F80, 0x00007F03, 0, 0x00037D00, 0xFFFFFF80, 0x00007C00, 0x11223344
      dd 0x3F800000, 0, 0, 0, 0, 0, 0x40490FDB, 0
ctab: dd 0x00000010, 0x12345678, 0x00000010, 0x00000040, 0, 0, 0
align 16
body:
    mov ebp, IDTN
    xor ecx, ecx
.i: mov eax, ecx
    shl eax, 4
    add eax, stubs
    or eax, 0x00080000
    mov [ebp + ecx * 8], eax
    mov dword [ebp + ecx * 8 + 4], 0x00008E00
    inc ecx
    cmp ecx, 49
    jb .i
    mov word [IDTD], 49 * 8 - 1
    mov dword [IDTD + 2], IDTN
    lidt [IDTD]
    mov dword [CODE_BASE + gdt + 0x28], 0x00000FFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00409300
    mov ax, 0x28
    mov fs, ax
    mov dword [PTAB + 0x7F * 4], 0
    mov eax, cr3
    mov cr3, eax
    mov esi, CODE_BASE + ctab
    mov edi, MC
    mov ecx, 7
    rep movsd
    mov edi, 0x2B000
    mov eax, 0x01020304
    mov ecx, 0x900
.f: mov [edi], eax
    add edi, 4
    add eax, 0x01010305
    dec ecx
    jnz .f
%if DET >= 0
    mov eax, DET
%else
    xor eax, eax
%endif
    mov [CUR], eax
    mov dword [0x7EFFC], 0x77665544
pair:
    mov eax, [CUR]
%if DET >= 0
    cmp eax, DET + 1
%else
    cmp eax, NPAIRS
%endif
    jae near done
    xor edx, edx
    mov ecx, NF
    div ecx                                 ; EAX = the writer's place in this part, EDX = the fault's number less one
    mov ebx, eax
    shl ebx, 2
    add ebx, PART                           ; the writer's number
    mov eax, 0xFFFFFFFF
    cmp edx, 2
    je .em
    cmp edx, 18
    jne .en
.em: mov eax, 0xFFFFFFFD                    ; a read-modify-write: which of its two accesses is refused first differs
.en: mov [EMSK], eax
    mov eax, [cs:wmask + ebx * 4 - 4]
    mov [FMSK], eax
    or edx, edx
    jnz .nb
    mov eax, 0xCA000000
    or eax, ebx
    out DATA_PORT, eax
.nb: xor eax, eax
    mov [HASH], eax
    mov [RND], eax
round:
    cld
    mov esi, CODE_BASE + mtab
    mov edi, MA
    mov ecx, 16
    rep movsd
    mov edi, 0x37DE0
    mov eax, 0x5A5A1234
.s: mov [edi], eax
    add eax, 0x00010004
    add edi, 4
    cmp edi, 0x37E30
    jb .s
    mov dword [0x37F00], 0x00037E80
    mov dword [0x2C000], 0x04030201
    mov ebx, [CUR]
    mov eax, [cs:ptab_ + ebx * 4]
    mov ebx, [RND]
    cmp ebx, 3
    jne .n3
    add eax, 4
.n3: mov [PPTR], eax
    cmp ebx, 2
    jne .n2
    mov esi, MA + 0x1000
    mov edi, 0x38E00
    mov ecx, 8
.e: mov eax, [esi]
    mov eax, [esi + 0x10]
    mov eax, [esi + 0x20]
    mov eax, [esi + 0x30]
    mov eax, [edi]
    mov eax, [edi - 0x10]
    mov eax, [edi + 0x10]
    mov eax, [edi + 0x100]
    add esi, 0x1000
    add edi, 0x1000
    dec ecx
    jnz .e
.n2: fninit
    fld1
    fldpi
    mov esp, 0x37E00
    push dword 0x8D7
    popfd
    mov eax, 0x11223344
    mov ebx, 0x2D010
    mov ecx, 3
    mov edx, 1
    mov esi, 0x2B000
    mov edi, 0x2C000
    mov ebp, 0x37F00
    jmp dword [PPTR]
back:
    inc dword [RND]
    cmp dword [RND], 4
    jb near round
    mov eax, [HASH]
    out DATA_PORT, eax
    inc dword [CUR]
    jmp near pair
done:

    mov al, 1
    out STATUS_PORT, al
    hlt
