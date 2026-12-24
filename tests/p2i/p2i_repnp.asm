; p2i_repnp: an interrupt inside eight repeated string instructions whose own delivery faults, its gate not present: ECX, ESI and EDI of the elements
; done, and the rest of the string (repflt). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_repnp: a hardware interrupt comes inside a REP string instruction and its delivery faults (its gate is not present, or stands on an absent page): the
; handler must see ECX, ESI and EDI of the elements done, and the instruction must go on from there. Each case: count of events, count of wrong ones, the first wrong one.
; Last words: how many came inside the string instruction (0 < ECX < N): not the same on the real processor.
S0A   equ 0x24200
D0A   equ 0x25200
REFM  equ 0x28000
NIDT  equ 0x26F80                  ; entries 0-0F on page 26, the others on page 27
NEL   equ 40
WIN   equ D0A - 0xB0               ; the destination and what lies beside it
WLEN  equ 88
VSTEP equ 0x23000
VFLG  equ 0x23004
VRIP  equ 0x23008
VBODY equ 0x2300C
VDLY  equ 0x23010
VVARI equ 0x23014
VBAD  equ 0x23018
VNIN  equ 0x2301C
VEVS  equ 0x23020
VEVT  equ 0x23024
VXER  equ 0x23028
VPF   equ 0x2302C                   ; 1: the gate's page is absent, 0: the gate is not present
VIRQ  equ 0x23030
VEND  equ 0x23034                   ; ECX ESI EDI behind the instruction
VREF  equ 0x23044                   ; the same without an interrupt
VFST  equ 0x23060                   ; the first wrong one: reason, delay, error code, EIP, ECX, ESI, EDI, CR2
VINS  equ 0x23080                   ; "inside" of each case
VINP  equ 0x230FC
    jmp strict near rp_go
ev_irq:
    inc dword [VIRQ]
    iretd
ev_np:
    pushad
    mov ebp, esp
    inc dword [VEVS]
    mov edx, 1                      ; 1: the error code
    mov eax, [ebp + 32]
    cmp eax, [VXER]
    jne near .bad
    mov edx, 2                      ; 2: CR2
    cmp dword [VPF], 0
    je .nocr
    mov eax, cr2
    and eax, ~7
    cmp eax, NIDT + 0x21 * 8
    jne near .bad
.nocr:
    mov eax, [ebp + 36]
    cmp eax, [VRIP]
    jne near .fix                   ; in front of the string instruction or behind it
    mov edx, 3                      ; 3: ECX larger than the count
    mov ebx, NEL
    sub ebx, [ebp + 24]
    jb near .bad
    imul ebx, [VSTEP]
    mov edx, 4                      ; 4: ESI
    test dword [VFLG], 1
    jz .nosi
    lea eax, [ebx + S0A]
    cmp eax, [ebp + 4]
    jne .bad
.nosi:
    mov edx, 5                      ; 5: EDI
    test dword [VFLG], 2
    jz .nodi
    lea eax, [ebx + D0A]
    cmp eax, [ebp]
    jne .bad
.nodi:
    test ebx, ebx
    jz .fix
    cmp dword [ebp + 24], 0
    je .fix
    inc dword [VNIN]
    jmp short .fix
.bad:
    cmp dword [VBAD], 0
    jne .bad2
    mov [VFST], edx
    mov eax, [VDLY]
    mov [VFST + 4], eax
    mov eax, [ebp + 32]
    mov [VFST + 8], eax
    mov eax, [ebp + 36]
    sub eax, [VRIP]
    mov [VFST + 12], eax
    mov eax, [ebp + 24]
    mov [VFST + 16], eax
    mov eax, [ebp + 4]
    mov [VFST + 20], eax
    mov eax, [ebp]
    mov [VFST + 24], eax
    mov eax, cr2
    mov [VFST + 28], eax
.bad2:
    inc dword [VBAD]
.fix:
    or dword [PTAB + 0x27 * 4], 1
    invlpg [0x27000]
    mov byte [NIDT + 0x21 * 8 + 5], 0x8E
    popad
    add esp, 4
    iretd
fillsrc:
    cld
    mov edi, 0x24000                ; the source: every byte its own value, more or less
    mov ecx, 256
    mov eax, 0x03020100
.s: mov [edi], eax
    add eax, 0x04040404
    rol eax, 1
    add edi, 4
    dec ecx
    jnz .s
    ret
prep:
    cld
    mov edi, WIN
    mov ecx, WLEN
    mov eax, 0xEEEEEEEE
    rep stosd
    xor eax, eax
    mov [VEVS], eax
    mov cr2, eax
    mov byte [NIDT + 0x21 * 8 + 5], 0x8E
    cmp dword [VPF], 0
    jne .pf
    mov byte [NIDT + 0x21 * 8 + 5], 0x0E
    ret
.pf:
    and dword [PTAB + 0x27 * 4], ~1
    invlpg [0x27000]
    ret
wrong:                              ; EDX = the reason
    cmp dword [VBAD], 0
    jne .n
    mov [VFST], edx
    mov eax, [VDLY]
    mov [VFST + 4], eax
    mov eax, [VEVS]
    mov [VFST + 8], eax
    mov eax, [VIRQ]
    mov [VFST + 12], eax
    mov eax, [VEND]
    mov [VFST + 16], eax
    mov eax, [VEND + 4]
    mov [VFST + 20], eax
    mov eax, [VEND + 8]
    mov [VFST + 24], eax
    mov dword [VFST + 28], 0
.n: inc dword [VBAD]
    ret
post:                               ; registers and memory behind the instruction as without an interrupt
    mov edx, 6                      ; 6: not one event
    cmp dword [VEVS], 1
    jne wrong
    inc dword [VEVT]
    mov edx, 7                      ; 7: ECX, 8: ESI, 9: EDI
    mov ebx, 0
.r: mov eax, [VEND + ebx * 4]
    cmp eax, [VREF + ebx * 4]
    jne wrong
    inc edx
    inc ebx
    cmp ebx, 3
    jb .r
    mov esi, WIN                    ; 10: memory
    mov edi, REFM
    mov ecx, WLEN
.m: mov eax, [esi]
    cmp eax, [edi]
    jne wrong
    add esi, 4
    add edi, 4
    dec ecx
    jnz .m
    ret
kind:
    xor eax, eax
    mov [VBAD], eax
    mov [VNIN], eax
    mov [VEVT], eax
    mov [VIRQ], eax
    mov ecx, 8
    mov edi, VFST
    cld
    rep stosd
    mov dword [VXER], 0x10B
    cmp dword [VPF], 0
    je .e
    mov dword [VXER], 0
.e: mov dword [VVARI], 2            ; without an interrupt: what must come out
    mov dword [VDLY], 1
    call prep
    or dword [PTAB + 0x27 * 4], 1
    invlpg [0x27000]
    call dword [VBODY]
    mov ecx, 3
    mov esi, VEND
    mov edi, VREF
    rep movsd
    mov esi, WIN
    mov edi, REFM
    mov ecx, WLEN
    rep movsd
    mov dword [VVARI], 0
.d: call prep
    call dword [VBODY]
    mov ecx, 400
.w: cmp dword [VEVS], 0
    jne .g
    dec ecx
    jnz .w
.g: cli
    call post
    inc dword [VDLY]
    cmp dword [VVARI], 0
    jne .v
    cmp dword [VDLY], 110
    jb .d
    mov dword [VVARI], 1            ; and with STI in front of the instruction
    mov dword [VDLY], 1
    jmp .d
.v: cmp dword [VDLY], 9
    jb near .d
    mov eax, [VEVT]
    out DATA_PORT, eax
    mov eax, [VBAD]
    out DATA_PORT, eax
    mov esi, VFST
    mov ecx, 8
.p: lodsd
    out DATA_PORT, eax
    dec ecx
    jnz .p
    mov ebx, [VINP]
    mov eax, [VNIN]
    mov [VINS + ebx * 4], eax
    inc dword [VINP]
    ret
%macro KIND 4+                      ; step, 1 ESI | 2 EDI, 1 backwards; the instruction
    BEGIN
    mov dword [VSTEP], %1
    mov dword [VFLG], %2
    mov dword [VBODY], %%go
    call kind
    jmp strict near %%end
%%go:
    mov eax, [VDLY]
    out 0xEC, eax
    mov al, 0x21
    out 0xF4, al
    mov esi, S0A
    mov edi, D0A
    mov ecx, NEL
%if %3
    std
%else
    cld
%endif
    cmp dword [VVARI], 1
    ja %%v2
    je %%v1
    mov dword [VRIP], %%i0
    mov al, 1
    sti
    nop
    out 0xE8, al
    mov eax, 0x5A5A5A5A
%%i0:
    %4
    jmp %%a
%%v1:
    mov dword [VRIP], %%i1
    mov al, 1
    out 0xE8, al
    times 30 nop
    mov eax, 0x5A5A5A5A
    sti
%%i1:
    %4
    jmp %%a
%%v2:
    mov eax, 0x5A5A5A5A
    %4
%%a:
    cld
    mov [VEND], ecx
    mov [VEND + 4], esi
    mov [VEND + 8], edi
    ret
%%end:
%endmacro
stop:
    mov eax, 0xDEAD0000
    out DATA_PORT, eax
    jmp strict near rp_end
rp_go:
    mov dword [ss:RESUME], stop
    mov dword [VINP], 0
    mov esi, CODE_BASE + idt
    mov edi, NIDT
    mov ecx, 0x31 * 2
    cld
    rep movsd
    mov word [NIDT + 0x0B * 8], ev_np
    mov word [NIDT + 0x0E * 8], ev_np
    mov dword [NIDT + 0x21 * 8], 0x00080000 + ev_irq
    mov dword [NIDT + 0x21 * 8 + 4], 0x00008E00
    mov word [0x23100], 0x31 * 8 - 1
    mov dword [0x23102], NIDT
    lidt [0x23100]
%assign PFK 0
%rep 1
    call fillsrc
    mov dword [VPF], PFK
    KIND 4, 3, 0, rep movsd
    KIND 1, 3, 0, rep movsb
    KIND 2, 3, 0, rep movsw
    KIND -4, 3, 1, rep movsd
    KIND 4, 2, 0, rep stosd
    KIND 1, 2, 0, rep stosb
    KIND 4, 1, 0, rep lodsd
    KIND 4, 2, 0, repne scasd
%assign PFK PFK + 1
%endrep
rp_end:

    mov al, 1
    out STATUS_PORT, al
    hlt
